import Combine
import SwiftUI

// The simulator check exercises the same SwiftUI views as SettingsUI without a Telegram session.
@main
struct DevGramPreview: App {
    private let account = DGAccount(id: 1000001, name: "Alex Morgan", russian: true)
    init() {
        // Check real account-scoped persistence without altering the UI used for screenshots.
        let suite = "org.devgram.preview.tests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let other = DGAccount(id: 1000002, name: "Sam", russian: false)
        let prefs = DGPreferences(account: account, defaults: defaults)
        let sample = DGWork(id: 333, title: "Test", description: nil, preview: nil, author: nil, likes: 0, installs: 0, document: nil)
        prefs.apply(DGPalette.presets[2])
        prefs.toggle(sample)
        let restored = DGPreferences(account: account, defaults: defaults)
        precondition(restored.palette == DGPalette.presets[2] && restored.saved.first?.id == sample.id)
        let separate = DGPreferences(account: other, defaults: defaults)
        precondition(separate.palette == DGPalette.presets[0] && separate.saved.isEmpty)
        let demo = DGPreferences(account: .preview(russian: true), defaults: defaults)
        precondition(demo.palette == DGPalette.presets[0] && demo.saved.isEmpty)
        demo.apply(DGPalette.presets[1])
        demo.toggle(sample)
        let reopened = DGPreferences(account: .preview(russian: false), defaults: defaults)
        precondition(reopened.palette == DGPalette.presets[1] && reopened.saved.count == 1)
        restored.toggle(sample)
        precondition(DGPreferences(account: account, defaults: defaults).saved.isEmpty)
        precondition(DGPreferences(account: account, defaults: defaults).palette == DGPalette.presets[2])
    }

    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("--close-workshop") {
                CloseWorkshopCheck(account: account)
            } else if CommandLine.arguments.contains("--editor") {
                NavigationView {
                    DGEditor(preferences: DGPreferences(account: account))
                }.navigationViewStyle(.stack)
            } else if CommandLine.arguments.contains("--workshop") {
                NavigationView {
                    DGWorkshop(preferences: DGPreferences(account: account))
                }.navigationViewStyle(.stack)
            } else {
                DGHome(account: account)
            }
        }
    }
}

// Drop the real Workshop view while the test protocol is still awaiting a reply.
private struct CloseWorkshopCheck: View {
    let account: DGAccount
    @State private var visible = true

    var body: some View {
        Group {
            if visible {
                NavigationView {
                    DGWorkshop(preferences: DGPreferences(account: account))
                }.navigationViewStyle(.stack)
            } else {
                DGHome(account: account)
            }
        }.onReceive(NotificationCenter.default.publisher(for: WorkshopFixture.requestStarted)) { _ in
            visible = false
        }
    }
}

// Offline data is confined to the simulator test app. Network runs use the normal public endpoint.
final class WorkshopFixture: URLProtocol {
    static let requestStarted = Notification.Name("DevGramWorkshopRequestStarted")

    private static func evidence(_ event: String) -> URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/qa-" + event)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.devgram.space"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let client else { return }
        let bytes: Data
        let type: String
        let marker: String
        if url.lastPathComponent == "workshop.json" {
            if CommandLine.arguments.contains("--close-workshop") {
                try? Data().write(to: Self.evidence("pending"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    NotificationCenter.default.post(name: WorkshopFixture.requestStarted, object: nil)
                }
                return
            }
            let titles = ["Ночное небо", "Тихий океан", "Северное сияние", "Вечерний город"]
            let works: [[String: Any]] = titles.enumerated().map { i, title in
                let digest = String(repeating: String(i + 1), count: 64)
                return ["id": i + 1, "title": title, "author": ["name": "DevGram"],
                        "preview": "asset:" + digest + ".png", "likes": 10 + i, "installs": 25 + i]
            }
            bytes = try! JSONSerialization.data(withJSONObject: ["ok": true, "works": works])
            type = "application/json"
            marker = "page"
        } else if url.path.contains("/textures/") {
            let digit = String(url.lastPathComponent.prefix(1))
            let timeout = Self.evidence("timeout")
            if digit == "2" && !FileManager.default.fileExists(atPath: timeout.path) {
                try? Data().write(to: timeout)
                client.urlProtocol(self, didFailWithError: URLError(.timedOut))
                return
            }
            guard let image = Bundle.main.url(forResource: "preview" + digit, withExtension: "png"),
                  let content = try? Data(contentsOf: image) else {
                client.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
                return
            }
            bytes = content
            type = "image/png"
            marker = "image-" + digit
        } else {
            client.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": type, "Content-Length": String(bytes.count)])!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: bytes)
        client.urlProtocolDidFinishLoading(self)
        try? Data().write(to: Self.evidence(marker))
    }

    override func stopLoading() {
        if CommandLine.arguments.contains("--close-workshop") {
            try? Data().write(to: Self.evidence("cancelled"))
        }
    }
}
