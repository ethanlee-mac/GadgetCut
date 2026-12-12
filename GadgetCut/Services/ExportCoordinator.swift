import Foundation

// MARK: - ExportCoordinator

/// The app-wide export queue.
///
/// Exports run one at a time on purpose: the local voice model needs several
/// gigabytes, so two parallel exports would fight for memory. The queue lives
/// outside the document windows, so a window can keep editing while its
/// project is being rendered.
@MainActor
final class ExportCoordinator: ObservableObject {
    struct Job: Identifiable, Equatable {
        enum State: Equatable {
            case queued
            case running
            case done
            case failed
            case cancelled

            var isFinished: Bool {
                self == .done || self == .failed || self == .cancelled
            }
        }

        let id: UUID
        let projectID: UUID
        let title: String
        let projectURL: URL?
        var project: Project
        let aspects: [Aspect]
        let settings: AppSettings
        let language: AppLanguage
        /// `H1C2` for a batch copy; nil for a normal single export. Two jobs for
        /// the same project are allowed when the label differs.
        var variantLabel: String?
        var state: State = .queued
        var progress: Double = 0
        var message: String = ""
        var outputs: [URL] = []
        var usedFallbackVoice = false
        var totalDuration: Double = 0
        var startedAt: Date?
        var finishedAt: Date?
        var error: String?

        var isFinished: Bool {
            state.isFinished
        }
    }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var runningJobID: UUID?

    /// Runs one project and reports progress. Tests replace it to avoid a real
    /// render; the app uses `ExportService`.
    typealias ExportAction = (
        _ project: Project,
        _ settings: AppSettings,
        _ language: AppLanguage,
        _ aspects: [Aspect],
        _ progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> ExportService.Result

    var exportAction: ExportAction

    /// Called when the queue goes idle. The export window and tests use it.
    var onFinished: (() -> Void)?
    /// Tests queue jobs without running them so the order can be checked.
    var autoStart = true

    private var runner: Task<Void, Never>?
    private var cancelledJobIDs: Set<UUID> = []
    private var jobTasks: [UUID: Task<ExportService.Result, Error>] = [:]

    init(tts: TTSService = TTSService()) {
        // Share the app's single voice service. A second engine would load a
        // multi-gigabyte model twice (preview + export). The service stays warm
        // after the job, so export must not shut it down.
        self.exportAction = { project, settings, language, aspects, progress in
            try await ExportService(tts: tts, shutsDownTTS: false).export(
                project: project,
                settings: settings,
                language: language,
                aspects: aspects,
                progress: progress
            )
        }
    }

    // MARK: Queue

    /// Adds a project to the queue and starts the runner.
    @discardableResult
    func enqueue(
        project: Project,
        projectURL: URL?,
        aspects: [Aspect],
        settings: AppSettings,
        language: AppLanguage,
        variantLabel: String? = nil
    ) -> Job {
        // One project should not occupy two queue slots: two renders would run
        // back to back for no reason and the document would show two progress
        // strips. Variant batches are the exception: H1C1 and H1C2 are
        // different cuts and must both render.
        if let existing = jobs.first(where: {
            $0.projectID == project.id && $0.variantLabel == variantLabel && !$0.isFinished
        }) {
            return existing
        }
        let job = Job(
            id: UUID(),
            projectID: project.id,
            title: (project.title.isEmpty ? "Untitled" : project.title)
                + (variantLabel.map { " · \($0)" } ?? ""),
            projectURL: projectURL,
            project: project,
            aspects: aspects,
            settings: settings,
            language: language,
            variantLabel: variantLabel
        )
        jobs.append(job)
        if autoStart { start() }
        return job
    }

    /// Adds saved packages to the queue. Broken packages are marked failed
    /// instead of stopping the queue.
    ///
    /// `aspects` is nil for the "current ratio" choice: each package then
    /// renders its own saved ratio instead of both.
    @discardableResult
    func enqueue(
        packages: [URL],
        aspects: [Aspect]?,
        settings: AppSettings,
        language: AppLanguage
    ) -> Int {
        var added = 0
        for url in packages {
            guard !jobs.contains(where: { $0.projectURL == url && !$0.isFinished }) else { continue }
            do {
                let project = try ProjectStore().load(from: url)
                let resolved = aspects ?? [project.aspect]
                enqueue(project: project, projectURL: url, aspects: resolved, settings: settings, language: language)
                added += 1
            } catch {
                var job = Job(
                    id: UUID(),
                    projectID: UUID(),
                    title: url.deletingPathExtension().lastPathComponent,
                    projectURL: url,
                    project: Project(title: url.deletingPathExtension().lastPathComponent, products: [], scenes: []),
                    aspects: aspects ?? [.landscape],
                    settings: settings,
                    language: language
                )
                job.state = .failed
                job.error = error.localizedDescription
                job.finishedAt = Date()
                jobs.append(job)
            }
        }
        if autoStart { start() }
        return added
    }

    func cancel(_ id: UUID) {
        cancelledJobIDs.insert(id)
        // Only this job stops; the queue continues with the next one.
        jobTasks[id]?.cancel()
        if let index = jobs.firstIndex(where: { $0.id == id }), jobs[index].state == .queued {
            jobs[index].state = .cancelled
            jobs[index].finishedAt = Date()
        }
        if runningJobID == id, jobTasks[id] == nil {
            markCancelled(id)
        }
    }

    func remove(_ id: UUID) {
        if let job = jobs.first(where: { $0.id == id }), !job.isFinished {
            // Removing a queued/running job is a cancellation, not just a list
            // edit. Otherwise the render would keep using the voice model after
            // the user removed it from the queue.
            cancel(id)
        }
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll { $0.isFinished }
    }

    /// Puts every failed job back in the queue. Packages are read again, so a
    /// project that was broken when it was queued can succeed on a retry.
    func retryFailed() {
        let failed = jobs.filter { $0.state == .failed }
        guard !failed.isEmpty else { return }
        for job in failed {
            guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { continue }
            jobs[index].state = .queued
            jobs[index].error = nil
            jobs[index].progress = 0
            jobs[index].message = ""
            if let url = job.projectURL, let reloaded = try? ProjectStore().load(from: url) {
                jobs[index].project = reloaded
            }
        }
        // A retry is an explicit user action, so it starts even when the test
        // flag suppressed the automatic start on enqueue.
        start()
    }

    // MARK: Queries

    func job(forProject projectID: UUID) -> Job? {
        jobs.last { $0.projectID == projectID }
    }

    func isExporting(projectID: UUID) -> Bool {
        job(forProject: projectID).map { $0.state == .queued || $0.state == .running } ?? false
    }

    var doneCount: Int {
        jobs.filter { $0.state == .done }.count
    }

    var failedCount: Int {
        jobs.filter { $0.state == .failed }.count
    }

    var currentJob: Job? {
        guard let runningJobID else { return nil }
        return jobs.first { $0.id == runningJobID }
    }

    var isRunning: Bool { runner != nil }

    // MARK: Runner

    /// Starts the queue from the first queued job.
    func start() {
        guard runner == nil else { return }
        let coordinator = self
        runner = Task {
            while true {
                guard let next = coordinator.nextQueuedJob() else { break }
                await coordinator.run(next)
                if Task.isCancelled { break }
            }
            coordinator.finishRunner()
        }
    }

    private func nextQueuedJob() -> Job? {
        while let index = jobs.firstIndex(where: { $0.state == .queued }) {
            if cancelledJobIDs.contains(jobs[index].id) {
                jobs[index].state = .cancelled
                jobs[index].finishedAt = Date()
                continue
            }
            jobs[index].state = .running
            jobs[index].startedAt = Date()
            jobs[index].progress = 0
            runningJobID = jobs[index].id
            return jobs[index]
        }
        return nil
    }

    private func run(_ job: Job) async {
        let action = exportAction
        let task = Task {
            try await action(
                job.project,
                job.settings,
                job.language,
                job.aspects
            ) { fraction, message in
                Task { @MainActor in
                    guard let index = self.jobs.firstIndex(where: { $0.id == job.id }) else { return }
                    self.jobs[index].progress = fraction
                    self.jobs[index].message = message
                }
            }
        }
        jobTasks[job.id] = task
        defer { jobTasks[job.id] = nil }
        do {
            let result = try await task.value
            guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
            jobs[index].state = cancelledJobIDs.contains(job.id) ? .cancelled : .done
            jobs[index].progress = 1
            jobs[index].outputs = result.urls + result.sidecars
            jobs[index].usedFallbackVoice = result.usedFallbackVoice
            jobs[index].totalDuration = result.totalDuration
            jobs[index].message = "export.stage.done"
            jobs[index].finishedAt = Date()
        } catch is CancellationError {
            markCancelled(job.id)
        } catch {
            guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
            jobs[index].state = .failed
            jobs[index].error = (error as? AppError)?.detail ?? error.localizedDescription
            jobs[index].finishedAt = Date()
            DebugLogger.shared.error("Export", "job failed: \(jobs[index].error ?? "")")
        }
    }

    private func markCancelled(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].state = .cancelled
        jobs[index].finishedAt = Date()
    }

    private func finishRunner() {
        runningJobID = nil
        runner = nil
        cancelledJobIDs.removeAll()
        onFinished?()
    }
}
