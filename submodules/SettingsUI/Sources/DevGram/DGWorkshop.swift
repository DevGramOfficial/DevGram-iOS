import SwiftUI
import ImageIO

private enum DGThumbnail {
    static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    static func image(_ url: URL) async throws -> UIImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        let bytes = try await DGAPI.preview(url)
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: url as NSURL, cost: cg.height * cg.bytesPerRow)
        return image
    }
}

private struct DGArt: View {
    let work: DGWork
    var full = false
    @State private var image: UIImage?

    var body: some View {
        // A tall image must not change the proposed card size or paint into the next row.
        (work.palette ?? DGPalette.presets[0]).gradient
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: full ? .fit : .fill)
                } else {
                    Image(systemName: "photo")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.35), in: Circle())
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .task(id: work.previewURL) {
                guard let url = work.previewURL else {
                    image = nil
                    return
                }
                let result = try? await DGThumbnail.image(url)
                if !Task.isCancelled { image = result }
            }
            .accessibilityHidden(true)
    }
}

private struct DGRow: View {
    let work: DGWork
    var body: some View {
        HStack(spacing: 14) {
            DGArt(work: work).frame(width: 76, height: 86)
            VStack(alignment: .leading, spacing: 5) {
                Text(work.title).font(.headline).lineLimit(2)
                if let name = work.author?.name {
                    Text(name).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                }
                HStack(spacing: 14) {
                    Label("\(work.likes ?? 0)", systemImage: "heart.fill")
                    Label("\(work.installs ?? 0)", systemImage: "arrow.down.circle.fill")
                }.font(.caption).foregroundColor(.secondary)
            }
        }.padding(.vertical, 4)
    }
}

private struct DGDetail: View {
    let work: DGWork
    @ObservedObject var preferences: DGPreferences
    private var account: DGAccount { preferences.account }
    private var saved: Bool { preferences.saved.contains { $0.id == work.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DGArt(work: work, full: true).frame(maxWidth: .infinity).frame(height: 340)
                Text(work.title).font(.title.bold())
                if let name = work.author?.name { Text(name).foregroundColor(.secondary) }
                if let description = work.description, !description.isEmpty { Text(description) }
                if let palette = work.palette {
                    NavigationLink {
                        DGEditor(preferences: preferences, initial: palette)
                    } label: {
                        Label(account.label("Примерить цвета", "Try colors"), systemImage: "paintpalette.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                    }.buttonStyle(.borderedProminent)
                }
                Button {
                    preferences.toggle(work)
                } label: {
                    Label(saved ? account.label("Убрать из избранного", "Remove from saved") :
                            account.label("В избранное", "Save"), systemImage: saved ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                }.buttonStyle(.bordered)
            }.padding()
        }.navigationBarTitleDisplayMode(.inline)
    }
}

struct DGCollection: View {
    @ObservedObject var preferences: DGPreferences
    private var account: DGAccount { preferences.account }

    var body: some View {
        List {
            if preferences.saved.isEmpty {
                Text(account.label("Сохраняйте понравившиеся работы из мастерской.", "Save your favorite work from the workshop here."))
                    .foregroundColor(.secondary)
            }
            ForEach(preferences.saved) { work in
                NavigationLink {
                    DGDetail(work: work, preferences: preferences)
                } label: { DGRow(work: work) }
                .swipeActions {
                    Button(role: .destructive) { preferences.toggle(work) } label: {
                        Label(account.label("Удалить", "Remove"), systemImage: "trash")
                    }
                }
            }
        }.navigationTitle(account.label("Избранное", "Saved"))
    }
}

struct DGWorkshop: View {
    @ObservedObject var preferences: DGPreferences
    private var account: DGAccount { preferences.account }
    @State private var query = DGQuery()
    @State private var works: [DGWork] = []
    @State private var next: Int?
    @State private var loading = true
    @State private var failed = false
    @State private var request = UUID()
    @State private var offset = 0
    @State private var retry = 0
    @State private var loaded: Search?

    var body: some View {
        List {
            Section {
                Picker(account.label("Тип", "Type"), selection: $query.frames) {
                    Text(account.label("Профили", "Profiles")).tag(false)
                    Text(account.label("Рамки", "Frames")).tag(true)
                }.pickerStyle(.segmented)
                HStack {
                    Picker(account.label("Где", "Scope"), selection: $query.scope) {
                        Text(account.label("Личные", "Personal")).tag(DGQuery.Scope.profile)
                        Text(account.label("Каналы", "Channels")).tag(DGQuery.Scope.channel)
                        Text(account.label("Группы", "Groups")).tag(DGQuery.Scope.group)
                        Text(account.label("Форумы", "Forums")).tag(DGQuery.Scope.forum)
                    }.pickerStyle(.menu)
                    Spacer()
                    Picker(account.label("Сортировка", "Sort"), selection: $query.section) {
                        Text(account.label("Популярное", "Popular")).tag(DGQuery.Section.popular)
                        Text(account.label("Новое", "New")).tag(DGQuery.Section.new)
                        Text(account.label("Взлетают", "Rising")).tag(DGQuery.Section.rising)
                        Text(account.label("За день", "Today")).tag(DGQuery.Section.day)
                    }.pickerStyle(.menu)
                }.labelsHidden()
            }
            Section {
                ForEach(works) { work in
                    NavigationLink {
                        DGDetail(work: work, preferences: preferences)
                    } label: { DGRow(work: work) }
                }
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if failed {
                    Button(account.label("Ошибка загрузки. Повторить", "Load failed. Retry")) { retry += 1 }
                } else if works.isEmpty {
                    Text(account.label("Нет работ по этим условиям", "No matching work")).foregroundColor(.secondary)
                } else if let next {
                    Button(account.label("Показать ещё", "Show more")) { offset = next }
                }
            }
        }
        .navigationTitle(account.label("Мастерская", "Workshop"))
        .searchable(text: $query.text, prompt: Text(account.label("Название или автор", "Title or author")))
        .onChange(of: query) { _ in offset = 0 }
        .task(id: Search(query: query, offset: offset, retry: retry)) {
            guard loaded != Search(query: query, offset: offset, retry: retry) else { return }
            await load(offset, debounce: !query.text.isEmpty && offset == 0)
        }
        .refreshable {
            if offset == 0 { await load(0, debounce: false) } else { offset = 0 }
        }
    }

    private struct Search: Equatable {
        let query: DGQuery
        let offset: Int
        let retry: Int
    }

    @MainActor private func load(_ offset: Int, debounce: Bool) async {
        let id = UUID()
        let filter = query
        request = id
        loading = true
        failed = false
        loaded = nil
        if offset == 0 {
            works = []
            next = nil
        }
        defer { if request == id { loading = false } }
        do {
            if debounce { try await Task.sleep(nanoseconds: 350_000_000) }
            let page = try await DGAPI.page(filter, offset: offset)
            guard request == id, !Task.isCancelled, filter == query else { return }
            var known = Set(works.map(\.id))
            works += page.works.filter { known.insert($0.id).inserted }
            loaded = Search(query: filter, offset: offset, retry: retry)
            next = page.next.flatMap { $0 > offset && $0 <= 10000 ? $0 : nil }
        } catch {
            if request == id && !Task.isCancelled { failed = true }
        }
    }
}
