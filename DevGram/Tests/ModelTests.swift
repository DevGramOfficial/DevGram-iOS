import Foundation

@main
struct ModelTests {
    private static func verifyRetries() async throws {
        var attempts = 0
        let value: Int = try await DGAPI.readWithRetry {
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return 42
        }
        precondition(attempts == 2 && value == 42)
        for error in [URLError.Code.networkConnectionLost, .cancelled, .badURL,
                      .notConnectedToInternet, .badServerResponse, .dataLengthExceedsMaximum] {
            attempts = 0
            do {
                try await DGAPI.readWithRetry {
                    attempts += 1
                    throw URLError(error)
                }
                preconditionFailure("An exhausted or permanent error must propagate")
            } catch let failure as URLError {
                precondition(failure.code == error)
                precondition(attempts == (error == .networkConnectionLost ? 2 : 1))
            }
        }
        try await Task {
            var requests = 0
            do {
                try await DGAPI.readWithRetry {
                    requests += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw URLError(.timedOut)
                }
                preconditionFailure("The cancelled request must stop")
            } catch is CancellationError {
                precondition(requests == 1)
            }
        }.value
    }

    static func main() async throws {
        try await verifyRetries()
        let account = DGAccount(id: 101, name: "Alex", russian: false)
        let other = DGAccount(id: 202, name: "Sam", russian: true)
        let demo = DGAccount.preview(russian: true)
        precondition(demo.isPreview && !account.isPreview && !other.isPreview)
        precondition(demo.label("Тест", "Test") == "Тест")
        for field in ["palette", "saved"] {
            precondition(demo.key(field) != account.key(field))
            precondition(demo.key(field) == DGAccount.preview(russian: false).key(field))
        }
        precondition(account.key("palette") != other.key("palette"))
        precondition(DGPalette.parse("FFa001") == 0xffa001)
        precondition(DGPalette.parse("#000001") == 1)
        precondition(DGPalette.parse("1234567") == nil && DGPalette.parse("x12abc") == nil)
        let badges = Data(#"{"101":{"t":"Hi {name}","i":42},"202":1}"#.utf8)
        let badge = try DGBadge.lookup(badges, account: account)
        let legacy = try DGBadge.lookup(badges, account: other)
        let missing = try DGBadge.lookup(Data("{}".utf8), account: account)
        let empty = try DGBadge.lookup(Data("null".utf8), account: account)
        let unrecognized = try DGBadge.lookup(Data(#"{"101":99}"#.utf8), account: account)
        precondition(badge == DGBadge(title: "Hi Alex", number: 42))
        precondition(legacy?.title == "Поддержал DevGram" && missing == nil)
        precondition(empty == nil && unrecognized == nil)
        var query = DGQuery()
        query.text = "A&B + Я"
        let url = query.url(offset: -5)
        let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        precondition(fields.first { $0.name == "q" }?.value == query.text)
        precondition(fields.first { $0.name == "offset" }?.value == "0")
        precondition(url.absoluteString.contains("%2B"))
        for scope in DGQuery.Scope.allCases {
            for section in DGQuery.Section.allCases {
                for isFrame in [false, true] {
                    let name = String(repeating: "Я", count: 80)
                    let search = DGQuery(section: section, scope: scope, frames: isFrame, text: "  " + name + "a ")
                    let link = search.url(offset: 10001)
                    let parts = URLComponents(url: link, resolvingAgainstBaseURL: false)!
                    let params = Dictionary(uniqueKeysWithValues: parts.queryItems!.map { ($0.name, $0.value ?? "") })
                    precondition(parts.host == "api.devgram.space" && parts.scheme == "https")
                    precondition(params == [
                        "q": name, "offset": "10000", "section": section.rawValue,
                        "scope": scope.rawValue, "kind": isFrame ? "frame" : "profile"
                    ])
                }
            }
        }
        let digest = String(repeating: "a", count: 64)
        func work(_ reference: String) throws -> DGWork {
            let item = #"{"id":1234567890123,"title":"Blue","preview":"\#(reference)","document":{"bannerColor":-1}}"#
            return try JSONDecoder().decode(DGWork.self, from: Data(item.utf8))
        }
        let good = try work("asset:\(digest).png")
        precondition(good.previewURL?.absoluteString == "https://api.devgram.space/badges/studio/textures/\(digest).png")
        precondition(good.palette == DGPalette(start: 0xffffff, end: 0xffffff))
        for bad in ["asset:../\(digest).jpg", "asset:\(digest).svg", "https://example.com/a.png", "asset:\(digest).jpg?x"] {
            let item = try work(bad)
            precondition(item.previewURL == nil)
        }
        let advanced = settingsSections(SettingsFacts()).first { $0.section == .advanced }!.rows
        precondition(advanced.filter { $0 == .devGram }.count == 1)
        precondition(advanced.firstIndex(of: .devGram)! + 1 == advanced.firstIndex(of: .appearance)!)
        print("DevGram model tests passed")
        if CommandLine.arguments.contains("--live") {
            for frames in [false, true] {
                let page = try await DGAPI.page(DGQuery(frames: frames), offset: 0)
                print("Public workshop, frames=\(frames), count=\(page.works.count)")
                if let url = page.works.compactMap(\.previewURL).first {
                    let bytes = try await DGAPI.preview(url)
                    precondition(!bytes.isEmpty)
                }
            }
        }
    }
}
