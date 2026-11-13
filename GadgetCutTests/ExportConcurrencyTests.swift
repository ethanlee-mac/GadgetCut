import AVFoundation
import XCTest
@testable import GadgetCut

/// Opt-in stress test for the macOS 26 CoreText race: preview rendering on the
/// main actor while the exporter renders frames on a background task.
///
/// Run with `GADGETCUT_STRESS=1`; the normal suite skips it because a 20-second
/// timeline takes roughly a minute to export in both aspects.
@MainActor
final class ExportConcurrencyTests: XCTestCase {
    func testExportWhilePreviewRenders() async throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["GADGETCUT_STRESS"] != "1",
            "set GADGETCUT_STRESS=1 to run the long export/preview stress test"
        )

        let heroURL = try XCTUnwrap(
            Bundle.main.url(forResource: "product-hero", withExtension: "jpg", subdirectory: "SampleMedia")
                ?? Bundle.main.url(forResource: "product-hero", withExtension: "jpg"),
            "bundled sample media missing"
        )
        var hero = MediaAsset(localPath: heroURL.path, kind: .image)
        hero.status = .ready
        hero.pixelWidth = 1200
        hero.pixelHeight = 1200
        hero.fileName = "product-hero.jpg"

        let product = Product(source: SampleLibrary.payload, media: [hero])
        let texts = [
            ("이게 46달러라고? 140와트 충전 스테이션이에요.", "46달러"),
            ("USB-C 케이블 네 개가 자동으로 감겨요.", "자동으로"),
            ("TFT 디스플레이로 충전 상태를 확인하세요.", "TFT"),
            ("맥북과 아이폰을 동시에 충전할 수 있어요.", "동시에")
        ]
        let scenes = texts.enumerated().map { index, item in
            Scene(
                productID: product.id,
                kind: index == 0 ? .hook : .feature,
                text: item.0,
                keyword: item.1,
                mediaID: hero.id,
                duration: 5
            )
        }
        var project = Project(title: "Concurrency stress", products: [product], scenes: scenes)

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GadgetCutConcurrencyTests", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        project.outputFolder = folder.path

        var settings = AppSettings()
        settings.outputFolder = folder.path
        settings.useIntroOutro = false
        settings.ttsFallbackEnabled = true
        settings.ttsVenvPath = folder.appendingPathComponent("missing-venv").path

        let exporter = ExportService()
        let task = Task {
            try await exporter.export(project: project, settings: settings, language: .ko) { _, _ in }
        }

        let renderer = PreviewRenderer()
        let scene = project.scenes[0]
        let deadline = Date().addingTimeInterval(20)
        var frames = 0
        while Date() < deadline {
            _ = renderer.image(
                project: project,
                scene: scene,
                aspect: .landscape,
                language: .ko,
                sceneIndex: 0,
                sceneCount: scenes.count,
                progress: Double(frames % 120) / 120.0
            )
            frames += 1
            await Task.yield()
        }

        let result = try await task.value
        print("CONCURRENCY_PREVIEW_FRAMES=\(frames) EXPORT_URLS=\(result.urls.count)")
        XCTAssertEqual(result.urls.count, 2)
        XCTAssertGreaterThan(frames, 10, "preview should keep rendering during export")
    }
}
