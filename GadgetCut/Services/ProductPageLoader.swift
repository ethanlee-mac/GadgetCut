import Foundation
import WebKit

// MARK: - ProductPageLoader

/// Loads a product page in an off-screen `WKWebView` and returns everything
/// the extractor needs: the rendered HTML, the images with the size they were
/// actually displayed at, and the video sources.
@MainActor
final class ProductPageLoader: NSObject, WKNavigationDelegate {
    struct Page: Equatable {
        var html: String
        var images: [ProductPageExtractor.CandidateImage]
        var videos: [String]
    }

    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    /// Collects the rendered DOM and the media the page exposes.
    private static let collectScript = """
    (function () {
      var images = [];
      var nodes = document.querySelectorAll('img');
      for (var i = 0; i < nodes.length; i++) {
        var node = nodes[i];
        var url = node.currentSrc || node.getAttribute('data-src') || node.getAttribute('data-original') || node.src;
        if (!url || url.indexOf('data:') === 0) { continue; }
        images.push({ url: url, width: node.naturalWidth || 0 });
      }
      var videos = [];
      var videoNodes = document.querySelectorAll('video, video source');
      for (var j = 0; j < videoNodes.length; j++) {
        var video = videoNodes[j];
        var src = video.currentSrc || video.getAttribute('src') || video.src;
        if (src) { videos.push(src); }
      }
      var links = document.querySelectorAll('a[href]');
      for (var k = 0; k < links.length; k++) {
        var href = links[k].getAttribute('href') || '';
        if (/\\.mp4(\\?|$)/i.test(href)) { videos.push(href); }
      }
      return JSON.stringify({
        html: document.documentElement.outerHTML,
        images: images,
        videos: videos
      });
    })()
    """

    // MARK: Entry point

    static func load(url: URL, timeout: TimeInterval = 30) async throws -> Page {
        let loader = ProductPageLoader()
        return try await loader.run(url: url, timeout: timeout)
    }

    private func run(url: URL, timeout: TimeInterval) async throws -> Page {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        self.webView = webView

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.finish(with: .failure(AppError(.net, 3, messageKey: "error.net.timeout", detail: url.absoluteString)))
            }
            var request = URLRequest(url: url)
            request.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                forHTTPHeaderField: "User-Agent"
            )
            webView.load(request)
        }

        // Product pages lazy-load their gallery. Give the page a moment and
        // collect again if the first pass found nothing usable.
        var page = try await collect()
        if page.images.isEmpty {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            page = try await collect()
        }
        cleanup()
        return page
    }

    private func collect() async throws -> Page {
        guard let webView else {
            throw AppError(.net, 3, messageKey: "error.net.timeout", detail: "no web view")
        }
        let raw: String = try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(Self.collectScript) { result, error in
                if let error {
                    continuation.resume(throwing: AppError(.net, 4, messageKey: "error.net.extract", detail: error.localizedDescription))
                } else if let text = result as? String {
                    continuation.resume(returning: text)
                } else {
                    continuation.resume(throwing: AppError(.net, 4, messageKey: "error.net.extract", detail: "unexpected script result"))
                }
            }
        }
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError(.net, 4, messageKey: "error.net.extract", detail: "malformed page payload")
        }
        let html = object["html"] as? String ?? ""
        let images = (object["images"] as? [[String: Any]] ?? []).compactMap { entry -> ProductPageExtractor.CandidateImage? in
            guard let url = entry["url"] as? String else { return nil }
            let width = (entry["width"] as? NSNumber)?.intValue ?? 0
            return ProductPageExtractor.CandidateImage(url: url, width: width)
        }
        let videos = object["videos"] as? [String] ?? []
        return Page(html: html, images: images, videos: videos)
    }

    private func cleanup() {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
    }

    private func finish(with result: Result<Void, Error>) {
        guard let continuation = loadContinuation else { return }
        loadContinuation = nil
        switch result {
        case .success:
            continuation.resume(returning: ())
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(with: .success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(with: .failure(AppError(.net, 3, messageKey: "error.net.timeout", detail: error.localizedDescription)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(with: .failure(AppError(.net, 3, messageKey: "error.net.timeout", detail: error.localizedDescription)))
    }
}
