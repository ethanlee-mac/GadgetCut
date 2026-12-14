import Foundation

// MARK: - PickImportService

enum PickImportService {
    static func decode(_ data: Data) throws -> PickPayload {
        do {
            return try JSONDecoder().decode(PickPayload.self, from: data)
        } catch {
            DebugLogger.shared.error("Import", "JSON decode failed: \(error.localizedDescription)")
            throw AppError(.input, 1, messageKey: "error.input.decode", detail: error.localizedDescription)
        }
    }

    static func decode(text: String) throws -> PickPayload {
        guard let data = text.data(using: .utf8) else {
            throw AppError(.input, 1, messageKey: "error.input.decode", detail: "Not valid UTF-8")
        }
        return try decode(data)
    }

    static func validate(_ payload: PickPayload) -> ImportReport {
        var checks: [ImportCheck] = []

        if payload.v == 2 {
            checks.append(ImportCheck(severity: .ok, titleKey: "import.check.schema", detail: "v=2 · title · images[] / videos[]"))
        } else {
            checks.append(ImportCheck(
                severity: .error,
                titleKey: "import.check.schema",
                detail: "v=\(payload.v.map(String.init) ?? "nil") · expected v=2"
            ))
        }

        let title = payload.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if title.isEmpty {
            checks.append(ImportCheck(severity: .error, titleKey: "import.check.title", detail: "title is empty"))
        } else {
            let price = payload.priceText ?? "—"
            checks.append(ImportCheck(severity: .ok, titleKey: "import.check.titlePrice", detail: "\(title) · \(price)"))
        }

        let mediaCount = payload.images.count + payload.videos.count
        if mediaCount == 0 {
            checks.append(ImportCheck(severity: .error, titleKey: "import.check.media", detail: "images[] and videos[] are both empty"))
        } else {
            var detail = "\(payload.images.count) images · \(payload.videos.count) videos"
            if payload.videos.contains(where: { $0.lowercased().contains(".m3u8") }) {
                detail += " · m3u8 excluded"
                checks.append(ImportCheck(severity: .warning, titleKey: "import.check.videoFormat", detail: "m3u8 is not supported (mp4 only)"))
            }
            checks.append(ImportCheck(severity: .ok, titleKey: "import.check.media", detail: detail))
        }

        if payload.images.count != Set(payload.images).count {
            checks.append(ImportCheck(severity: .warning, titleKey: "import.check.duplicates", detail: "Duplicate image URLs detected"))
        }

        if payload.error?.isEmpty == false {
            checks.append(ImportCheck(severity: .warning, titleKey: "import.check.sourceError", detail: payload.error ?? ""))
        }

        if payload.images.isEmpty && !payload.videos.isEmpty {
            checks.append(ImportCheck(severity: .warning, titleKey: "import.check.imagesMissing", detail: "Video-only pick: subtitle cards will use a neutral background"))
        }

        if (payload.description?.isEmpty ?? true) && payload.aiSummary.isEmpty {
            checks.append(ImportCheck(severity: .warning, titleKey: "import.check.description", detail: "description is empty — the script will rely on features"))
        }

        let blocking = checks.first { $0.severity == .error } != nil
        let appError: AppError? = blocking
            ? AppError(.input, 1, messageKey: "error.input.pick", detail: checks.filter { $0.severity == .error }.map(\.detail).joined(separator: "\n"))
            : nil
        return ImportReport(checks: checks, blockingError: appError)
    }

    static func makeProduct(from payload: PickPayload) -> Product {
        var media: [MediaAsset] = []
        for (index, url) in payload.images.enumerated() {
            var asset = MediaAsset(remoteURL: url, kind: .image)
            asset.fileName = fileName(from: url, fallback: String(format: "%02d-image.jpg", index + 1))
            media.append(asset)
        }
        for (index, url) in payload.videos.enumerated() {
            var asset = MediaAsset(remoteURL: url, kind: .video)
            asset.fileName = fileName(from: url, fallback: String(format: "%02d-video.mp4", index + 1))
            media.append(asset)
        }
        return Product(source: payload, media: media)
    }

    static func fileName(from urlString: String, fallback: String) -> String {
        if let url = URL(string: urlString), !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" {
            return url.lastPathComponent
        }
        return fallback
    }

    static func makeProject(from product: Product) -> Project {
        var project = Project(title: product.source.resolvedTitle, products: [product], scenes: [])
        project.aspect = .landscape
        project.stylePresetID = StylePreset.pricePunch.id
        project.subtitle = SubtitleSettings()
        return project
    }

    /// Demo payload behind the empty state's `샘플 JSON으로 시작`.
    /// Kept identical to `docs/samples/pick-sample.json`; the import tests
    /// decode both and fail if they drift apart.
    static let sampleJSON = """
    {
      "v": 2,
      "originalUrl": "https://example.com/products/aurora-desk-lamp",
      "marketplace": "example",
      "title": "Aurora 데스크 램프",
      "brand": "Aurora",
      "priceText": "₩89,000",
      "currency": "KRW",
      "rating": "4.6",
      "description": "금속 바디에 3단계 밝기와 무단계 색온도를 지원하는 책상 조명입니다. USB-C로 노트북과 함께 쓰기 좋고, 베이스가 낮아 모니터 아래에도 들어갑니다.",
      "features": [
        "3단계 밝기 조절",
        "2700K–6500K 색온도",
        "USB-C 전원 · 18W 패스스루",
        "알루미늄 바디 780g"
      ],
      "images": [
        "https://picsum.photos/seed/gadgetcut-lamp-1/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-2/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-3/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-4/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-5/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-6/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-7/1200/1200",
        "https://picsum.photos/seed/gadgetcut-lamp-8/1200/1200"
      ],
      "videos": [
        "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4"
      ],
      "hasVideoTag": true
    }
    """
}
