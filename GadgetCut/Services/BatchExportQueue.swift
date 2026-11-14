import Foundation

// MARK: - BatchExportQueue

/// Runs several saved projects through the export pipeline, one after another.
///
/// A failing project never stops the queue: it is marked as failed and the
/// next one starts, so a broken package cannot block a whole batch.
@MainActor
final class BatchExportQueue: ObservableObject {
    struct Item: Identifiable, Equatable {
        enum State: Equatable {
            case queued
            case running
            case done
            case failed
        }

        let id: UUID
        var url: URL
        var title: String
        var state: State = .queued
        var progress: Double = 0
        var message: String = ""
        var outputs: [URL] = []

        var folder: URL { url.deletingLastPathComponent() }
    }

    /// Runs one project and reports progress. Tests replace it to avoid a real
    /// render; the app uses `ExportService`.
    typealias Exporter = (
        _ project: Project,
        _ settings: AppSettings,
        _ language: AppLanguage,
        _ aspects: [Aspect],
        _ progress: @escaping (Double, String) -> Void
    ) async throws -> ExportService.Result

    @Published private(set) var items: [Item] = []
    @Published private(set) var isRunning = false
    @Published private(set) var runningTitle: String = ""

    var exportAction: Exporter = { project, settings, language, aspects, progress in
        try await ExportService().export(
            project: project,
            settings: settings,
            language: language,
            aspects: aspects,
            progress: progress
        )
    }

    /// Called when the queue finished (or was cancelled). Used by the window
    /// and by tests that wait for the batch to settle.
    var onFinished: (() -> Void)?

    private var task: Task<Void, Never>?
    private let projectStore = ProjectStore()

    // MARK: Queue

    func add(projects urls: [URL]) {
        for url in urls {
            guard !items.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { continue }
            let title = (try? projectStore.load(from: url).title) ?? url.lastPathComponent
            items.append(Item(id: UUID(), url: url, title: title))
        }
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Updates one queue entry. Used by the runner and by tests.
    func update(_ id: UUID, _ mutate: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        mutate(&items[index])
    }

    func clearFinished() {
        items.removeAll { $0.state == .done }
    }

    var failedCount: Int {
        items.filter { $0.state == .failed }.count
    }

    var doneCount: Int {
        items.filter { $0.state == .done }.count
    }

    /// All produced files, grouped by project folder.
    var outputFolders: [URL] {
        var seen = Set<String>()
        var folders: [URL] = []
        for item in items where item.state == .done {
            let path = item.folder.standardizedFileURL.path
            if seen.insert(path).inserted {
                folders.append(item.folder)
            }
        }
        return folders
    }

    // MARK: Run

    func run(settings: AppSettings, language: AppLanguage, aspects: [Aspect], retryFailedOnly: Bool = false) {
        guard !isRunning else { return }
        let targets = retryFailedOnly ? items.filter { $0.state == .failed } : items
        guard !targets.isEmpty else {
            onFinished?()
            return
        }
        isRunning = true
        task = Task { @MainActor in
            for target in targets {
                if Task.isCancelled { break }
                await runOne(target, settings: settings, language: language, aspects: aspects)
            }
            isRunning = false
            runningTitle = ""
            onFinished?()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
        runningTitle = ""
    }

    private func runOne(_ target: Item, settings: AppSettings, language: AppLanguage, aspects: [Aspect]) async {
        guard let index = items.firstIndex(where: { $0.id == target.id }) else { return }
        items[index].state = .running
        items[index].progress = 0
        items[index].message = ""
        items[index].outputs = []
        runningTitle = items[index].title

        do {
            let project = try projectStore.load(from: items[index].url)
            let result = try await exportAction(
                project,
                settings,
                language,
                aspects
            ) { [weak self] progress, _ in
                Task { @MainActor in
                    guard let self,
                          let current = self.items.firstIndex(where: { $0.id == target.id }) else { return }
                    self.items[current].progress = progress
                }
            }
            guard let current = items.firstIndex(where: { $0.id == target.id }) else { return }
            items[current].state = .done
            items[current].progress = 1
            items[current].outputs = result.urls + result.sidecars
            items[current].message = String(format: "%.1fs · %d files", result.totalDuration, result.urls.count + result.sidecars.count)
        } catch {
            guard let current = items.firstIndex(where: { $0.id == target.id }) else { return }
            items[current].state = .failed
            items[current].message = (error as? AppError)?.detail ?? error.localizedDescription
        }
    }
}
