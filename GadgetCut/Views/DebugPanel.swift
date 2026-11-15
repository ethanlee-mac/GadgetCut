import AppKit
import SwiftUI

// MARK: - DebugPanel

struct DebugPanel: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var logger = DebugLogger.shared

    @State private var search = ""
    @State private var level: LogLevel?
    @State private var autoScroll = true
    @State private var memoryMB: Double = 0
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            diagnostics
            Divider()
            toolbar
            Divider()
            logList
            Divider()
            footer
        }
        .background(Theme.bg)
        .task {
            while !Task.isCancelled {
                memoryMB = Self.residentMemoryMB()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            AppLogo(size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.t("debug.title"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("GadgetCut v\(Bundle.main.shortVersion) · \(ProcessInfo.processInfo.operatingSystemVersionString)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.text3)
            }
            Spacer()
            if logger.errorCount > 0 {
                Badge(text: "\(logger.errorCount) ERR", color: Theme.danger)
            }
            Badge(text: "\(logger.entries.count) LOG", color: Theme.text2)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.surface)
    }

    // MARK: Diagnostics

    private var diagnostics: some View {
        let session = app.activeSession
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 4), spacing: 1) {
            metric("memory", value: String(format: "%.0f MB", memoryMB), color: memoryMB <= 300 ? Theme.success : Theme.warning)
            metric("windows", value: "\(app.openSessionCount)", color: Theme.accent)
            metric("step", value: session?.step.titleKey.replacingOccurrences(of: "step.", with: "").uppercased() ?? "—", color: Theme.accent)
            metric("scenes", value: session.map { "\($0.scenes.count) · \(String(format: "%.1fs", $0.timeline.totalDuration))" } ?? "—", color: Theme.text)
            metric("media", value: session.map { "\($0.product?.media.filter { $0.status == .ready }.count ?? 0)/\($0.product?.media.count ?? 0)" } ?? "—", color: Theme.cyan)
            metric("model", value: fileState(app.settingsStore.settings.ttsModelPath), color: fileColor(app.settingsStore.settings.ttsModelPath))
            metric("ref", value: fileState(app.settingsStore.settings.voiceRefPath), color: fileColor(app.settingsStore.settings.voiceRefPath))
            metric("preset", value: StylePreset.named(session?.project?.stylePresetID ?? app.settingsStore.settings.stylePresetID).id, color: Theme.text2)
        }
        .background(Color.white.opacity(0.06))
    }

    private func metric(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text3)
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(Theme.surface)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.text3)
                TextField(app.t("debug.search"), text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10))
                    .frame(width: 150)
            }
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))

            Picker("", selection: $level) {
                Text(app.t("debug.all")).tag(LogLevel?.none)
                ForEach(LogLevel.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(LogLevel?.some(item))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 86)

            Toggle(app.t("debug.autoScroll"), isOn: $autoScroll)
                .toggleStyle(.checkbox)
                .font(.system(size: 9))
                .foregroundStyle(Theme.text2)

            Spacer()

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(filtered.map(\.line).joined(separator: "\n"), forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    copied = false
                }
            } label: {
                Label(copied ? app.t("debug.copied") : app.t("debug.copy"), systemImage: "doc.on.doc")
                    .font(.system(size: 9))
            }
            .buttonStyle(.borderless)

            Button {
                saveLog()
            } label: {
                Label(app.t("debug.save"), systemImage: "square.and.arrow.down")
                    .font(.system(size: 9))
            }
            .buttonStyle(.borderless)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([DebugLogger.logFileURL])
            } label: {
                Label(app.t("debug.reveal"), systemImage: "folder")
                    .font(.system(size: 9))
            }
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                logger.clear()
            } label: {
                Label(app.t("debug.clear"), systemImage: "trash")
                    .font(.system(size: 9))
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Theme.surface)
    }

    // MARK: Log list

    private var filtered: [LogEntry] {
        logger.entries.filter { entry in
            if let level, entry.level != level { return false }
            guard !search.isEmpty else { return true }
            return entry.message.localizedCaseInsensitiveContains(search)
                || entry.tag.localizedCaseInsensitiveContains(search)
        }
    }

    private var logList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(filtered) { entry in
                        logRow(entry)
                            .id(entry.id)
                    }
                }
                .padding(.vertical, 2)
            }
            .onChange(of: logger.entries.count) { _, _ in
                guard autoScroll, let last = filtered.last else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }

    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(Self.timeFormatter.string(from: entry.date))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
                .frame(width: 62, alignment: .leading)
            Image(systemName: entry.level.symbol)
                .font(.system(size: 8))
                .foregroundStyle(levelColor(entry.level))
                .frame(width: 11)
            Text(entry.tag)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text2)
                .frame(width: 52, alignment: .leading)
            Text(entry.message)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(levelColor(entry.level).opacity(0.92))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .background(entry.level == .error ? Theme.danger.opacity(0.06) : .clear)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("\(filtered.count) / \(logger.entries.count)")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Theme.text3)
            if let level {
                Badge(text: level.rawValue, color: levelColor(level))
            }
            Spacer()
            Text(app.t("debug.logPath"))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.text3)
            Text(DebugLogger.logFileURL.path)
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(Theme.text3)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Theme.surface)
    }

    // MARK: Helpers

    private func levelColor(_ level: LogLevel) -> Color {
        switch level {
        case .info: return Theme.text2
        case .warn: return Theme.warning
        case .error: return Theme.danger
        case .perf: return Theme.cyan
        case .cache: return Theme.accent
        }
    }

    private func fileState(_ path: String) -> String {
        FileManager.default.fileExists(atPath: path) ? "FOUND" : "MISSING"
    }

    private func fileColor(_ path: String) -> Color {
        FileManager.default.fileExists(atPath: path) ? Theme.success : Theme.warning
    }

    private func saveLog() {
        let panel = NSSavePanel()
        panel.title = app.t("debug.save")
        panel.nameFieldStringValue = "GadgetCut-debug.log"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try logger.exportText().write(to: url, atomically: true, encoding: .utf8)
            app.logger.info("Debug", "log exported · \(url.lastPathComponent)")
        } catch {
            app.logger.error("Debug", "log export failed: \(error.localizedDescription)")
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static func residentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1_048_576
    }
}
