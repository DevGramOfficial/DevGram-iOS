import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct DGAccount {
    let id: Int64
    let name: String
    let russian: Bool

    static func preview(russian: Bool) -> DGAccount {
        DGAccount(id: 0, name: "DevGram", russian: russian)
    }

    var isPreview: Bool { id == 0 }

    func label(_ ru: String, _ en: String) -> String { russian ? ru : en }
    func key(_ field: String) -> String { "devgram.ios.\(id).\(field)" }
}

struct DGPalette: Codable, Equatable {
    let start: Int
    let end: Int

    static let presets = [
        DGPalette(start: 0x7051ef, end: 0x342080),
        DGPalette(start: 0x2988ed, end: 0x0b376c),
        DGPalette(start: 0x008c80, end: 0x003e52),
        DGPalette(start: 0xb44987, end: 0x511e60),
        DGPalette(start: 0x414968, end: 0x161624)
    ]

    static func parse(_ text: String) -> Int? {
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.utf8.count == 6, digits.allSatisfy({ $0.isHexDigit }) else { return nil }
        return Int(digits, radix: 16)
    }
}

struct DGWork: Codable, Identifiable {
    struct Author: Codable {
        let name: String?
        let username: String?
    }
    struct Document: Codable {
        let bannerColor: Int?
        let bannerColor2: Int?
    }

    let id: Int64
    let title: String
    let description: String?
    let preview: String?
    let author: Author?
    let likes: Int?
    let installs: Int?
    let document: Document?

    var palette: DGPalette? {
        guard let start = document?.bannerColor else { return nil }
        return DGPalette(start: start & 0xffffff, end: (document?.bannerColor2 ?? start) & 0xffffff)
    }

    var previewURL: URL? {
        guard let value = preview, value.utf8.count <= 75,
              value.range(of: #"\Aasset:[a-f0-9]{64}\.(?:png|jpg|gif|webp)\z"#, options: .regularExpression) != nil else { return nil }
        return DGAPI.origin.appendingPathComponent("badges/studio/textures/" + value.dropFirst(6))
    }
}

struct DGPage: Decodable {
    let ok: Bool
    let works: [DGWork]
    let next: Int?
}

struct DGQuery: Equatable {
    enum Section: String, CaseIterable { case popular, new, rising, day }
    enum Scope: String, CaseIterable { case profile, channel, group, forum }
    var section: Section = .popular
    var scope: Scope = .profile
    var frames = false
    var text = ""

    func url(offset: Int) -> URL {
        var components = URLComponents(url: DGAPI.origin.appendingPathComponent("badges/studio/workshop.json"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "section", value: section.rawValue),
            URLQueryItem(name: "kind", value: frames ? "frame" : "profile"),
            URLQueryItem(name: "scope", value: scope.rawValue),
            URLQueryItem(name: "q", value: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))),
            URLQueryItem(name: "offset", value: String(min(max(offset, 0), 10000)))
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }
}

struct DGBadge: Equatable {
    let title: String
    let number: Int?

    static func lookup(_ data: Data, account: DGAccount) throws -> DGBadge? {
        if data == Data("null".utf8) { return nil }
        guard let entries = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        let raw = entries[String(account.id)]
        if let item = raw as? [String: Any] {
            let text = (item["t"] as? String ?? "").replacingOccurrences(of: "{name}", with: account.name)
            let number = item["i"] as? Int ?? 0
            return DGBadge(title: text.isEmpty ? account.label("Значок DevGram", "DevGram badge") : text, number: number > 0 ? number : nil)
        }
        guard let role = raw as? Int else { return nil }
        let names = [
            account.label("Команда DevGram", "DevGram team"),
            account.label("Поддержал DevGram", "DevGram supporter"),
            account.label("Официальный канал", "Official channel"),
            account.label("Канал DevGram", "DevGram channel")
        ]
        return names.indices.contains(role) ? DGBadge(title: names[role], number: nil) : nil
    }
}

enum DGAPI {
    static let origin = URL(string: "https://api.devgram.space")!
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        #if DEVGRAM_PREVIEW
        if CommandLine.arguments.contains("--fixture") {
            config.protocolClasses = [WorkshopFixture.self]
        }
        #endif
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 25
        config.httpMaximumConnectionsPerHost = 3
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    // At most one extra GET. Dismissing a screen cancels both the transfer and the delay.
    static func readWithRetry<T>(_ request: () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        do {
            return try await request()
        } catch let error as URLError {
            switch error.code {
            case .timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                try await Task.sleep(nanoseconds: 650_000_000)
                try Task.checkCancellation()
                return try await request()
            default:
                throw error
            }
        }
    }

    static func data(_ url: URL, maxBytes: Int = 4 * 1024 * 1024) async throws -> Data {
        guard url.scheme == "https", url.host == origin.host else { throw URLError(.badURL) }
        return try await readWithRetry { try await receive(url, maxBytes: maxBytes) }
    }

    private static func receive(_ url: URL, maxBytes: Int) async throws -> Data {
        #if canImport(FoundationNetworking)
        let (body, response) = try await session.data(from: url)
        guard body.count <= maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
        #else
        let (bytes, response) = try await session.bytes(from: url)
        #endif
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == origin.host, http.url?.scheme == "https",
              response.expectedContentLength <= maxBytes else { throw URLError(.badServerResponse) }
        #if !canImport(FoundationNetworking)
        var body = Data()
        body.reserveCapacity(max(0, Int(response.expectedContentLength)))
        for try await byte in bytes {
            guard body.count < maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
            body.append(byte)
        }
        #endif
        return body
    }

    // Receive large public previews in chunks. Check the actual file size before decoding.
    static func preview(_ url: URL) async throws -> Data {
        guard url.scheme == "https", url.host == origin.host,
              url.path.hasPrefix("/badges/studio/textures/") else { throw URLError(.badURL) }
        return try await readWithRetry { try await downloadPreview(url) }
    }

    private static func downloadPreview(_ url: URL) async throws -> Data {
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.mimeType?.hasPrefix("image/") == true else { throw URLError(.badServerResponse) }
        try Task.checkCancellation()
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= 8 * 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
        return try Data(contentsOf: file)
    }

    static func page(_ query: DGQuery, offset: Int) async throws -> DGPage {
        let body = try await data(query.url(offset: offset))
        let page = try JSONDecoder().decode(DGPage.self, from: body)
        guard page.ok else { throw URLError(.badServerResponse) }
        return page
    }

    static func badge(for account: DGAccount) async throws -> DGBadge? {
        let body = try await data(origin.appendingPathComponent("badges.json"))
        return try DGBadge.lookup(body, account: account)
    }
}
