import SwiftUI
import UIKit

@MainActor
final class DGPreferences: ObservableObject {
    let account: DGAccount
    let defaults: UserDefaults
    @Published private(set) var palette: DGPalette
    @Published private(set) var saved: [DGWork]

    init(account: DGAccount, defaults: UserDefaults = .standard) {
        self.account = account
        self.defaults = defaults
        self.palette = defaults.data(forKey: account.key("palette")).flatMap {
            try? JSONDecoder().decode(DGPalette.self, from: $0)
        } ?? DGPalette.presets[0]
        self.saved = defaults.data(forKey: account.key("saved")).flatMap {
            try? JSONDecoder().decode([DGWork].self, from: $0)
        } ?? []
    }

    func apply(_ value: DGPalette) {
        palette = value
        defaults.set(try? JSONEncoder().encode(value), forKey: account.key("palette"))
    }

    func toggle(_ work: DGWork) {
        if saved.contains(where: { $0.id == work.id }) {
            saved.removeAll { $0.id == work.id }
        } else {
            saved.insert(work, at: 0)
        }
        defaults.set(try? JSONEncoder().encode(saved), forKey: account.key("saved"))
    }
}

extension DGPalette {
    private static func color(_ rgb: Int) -> Color {
        let red = Double((rgb >> 16) & 0xff) / 255.0
        let green = Double((rgb >> 8) & 0xff) / 255.0
        let blue = Double(rgb & 0xff) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [Self.color(start), Self.color(end)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct DGHeader: View {
    let account: DGAccount
    let palette: DGPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("DEVGRAM").font(.caption.bold()).tracking(2)
                Spacer()
                Image(systemName: "paperplane.fill").font(.title2)
            }
            HStack(spacing: 14) {
                Text(String(account.name.prefix(1)).uppercased())
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .frame(width: 60, height: 60)
                    .background(.white.opacity(0.18), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.35)))
                VStack(alignment: .leading, spacing: 5) {
                    Text(account.name).font(.title2.bold()).lineLimit(2)
                    if account.isPreview {
                        Text(account.label("Предпросмотр без входа", "Preview without sign-in")).font(.subheadline)
                    } else {
                        Text(verbatim: "ID \(account.id)").font(.subheadline.monospacedDigit()).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundColor(.white)
        .padding(22)
        .background(
            ZStack {
                palette.gradient
                Circle().stroke(.white.opacity(0.13), lineWidth: 34).frame(width: 230, height: 230).offset(x: 125, y: -65)
                LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct DGHome: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var preferences: DGPreferences
    private var account: DGAccount { preferences.account }

    @MainActor init(account: DGAccount) {
        _preferences = StateObject(wrappedValue: DGPreferences(account: account))
    }

    var body: some View {
        NavigationView {
            List {
                DGHeader(account: account, palette: preferences.palette)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    NavigationLink {
                        DGEditor(preferences: preferences)
                    } label: {
                        row("paintpalette.fill", .indigo, account.label("Оформление", "Appearance"))
                    }
                    NavigationLink {
                        DGWorkshop(preferences: preferences)
                    } label: {
                        row("square.grid.2x2.fill", .blue, account.label("Мастерская", "Workshop"))
                    }
                    NavigationLink {
                        DGCollection(preferences: preferences)
                    } label: {
                        HStack {
                            row("bookmark.fill", .orange, account.label("Избранное", "Saved"))
                            Spacer()
                            Text("\(preferences.saved.count)").foregroundColor(.secondary)
                        }
                    }
                    if !account.isPreview {
                        NavigationLink {
                            DGBadgeScreen(account: account)
                        } label: {
                            row("checkmark.seal.fill", .teal, account.label("Мой значок", "My badge"))
                        }
                    }
                }
                Section {
                    Link(destination: URL(string: "https://t.me/DevGramNews")!) {
                        row("megaphone.fill", .purple, account.label("Новости DevGram", "DevGram news"))
                    }
                    Link(destination: URL(string: "https://t.me/DevGramForum")!) {
                        row("bubble.left.and.bubble.right.fill", .green, account.label("Форум", "Community"))
                    }
                }
            }
            .navigationTitle("DevGram").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(account.label("Готово", "Done")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String) -> some View {
        Label {
            Text(title).foregroundColor(.primary)
        } icon: {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundColor(.white)
                .frame(width: 30, height: 30).background(tint, in: RoundedRectangle(cornerRadius: 8))
        }.padding(.vertical, 3)
    }
}

struct DGEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var preferences: DGPreferences
    @State private var start: String
    @State private var end: String
    private var account: DGAccount { preferences.account }
    private var preview: DGPalette? {
        guard let a = DGPalette.parse(start), let b = DGPalette.parse(end) else { return nil }
        return DGPalette(start: a, end: b)
    }

    @MainActor init(preferences: DGPreferences, initial: DGPalette? = nil) {
        self.preferences = preferences
        let colors = initial ?? preferences.palette
        _start = State(initialValue: String(format: "%06X", colors.start))
        _end = State(initialValue: String(format: "%06X", colors.end))
    }

    var body: some View {
        Form {
            DGHeader(account: account, palette: preview ?? preferences.palette)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                    ForEach(DGPalette.presets.indices, id: \.self) { i in
                        let palette = DGPalette.presets[i]
                        Button {
                            start = String(format: "%06X", palette.start)
                            end = String(format: "%06X", palette.end)
                        } label: {
                            Circle().fill(palette.gradient).frame(width: 44, height: 44)
                                .overlay(Group {
                                    if palette == preview { Image(systemName: "checkmark").foregroundColor(.white) }
                                })
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(account.label("Цвет \(i + 1)", "Color \(i + 1)"))
                    }
                }
                colorField(account.label("Начало", "Start"), $start)
                colorField(account.label("Конец", "End"), $end)
            } header: {
                Text(account.label("Градиент", "Gradient"))
            } footer: {
                Text(preview == nil ? account.label("Введите шесть цифр HEX, например #7051EF.", "Use six HEX digits, e.g. #7051EF.") :
                    account.label("Цвета карточки в разделе DevGram сохраняются для этого аккаунта на устройстве.", "The DevGram card colors are stored on this device for this account."))
            }
            Button(account.label("Сбросить цвета", "Reset colors")) {
                start = String(format: "%06X", DGPalette.presets[0].start)
                end = String(format: "%06X", DGPalette.presets[0].end)
            }
        }
        .navigationTitle(account.label("Оформление", "Appearance"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(account.label("Сохранить", "Save")) {
                    if let preview { preferences.apply(preview) }
                    dismiss()
                }.disabled(preview == nil)
            }
        }
    }

    private func colorField(_ label: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(label)
            TextField("RRGGBB", text: binding).font(.body.monospaced()).multilineTextAlignment(.trailing)
                .autocorrectionDisabled().textInputAutocapitalization(.characters).keyboardType(.asciiCapable)
        }
    }
}

private struct DGBadgeScreen: View {
    let account: DGAccount
    @State private var badge: DGBadge?
    @State private var completed = false
    @State private var failed = false
    @State private var refresh = 0

    var body: some View {
        List {
            Section {
                if !completed {
                    ProgressView()
                } else if let badge {
                    Label(badge.title, systemImage: "checkmark.seal.fill").foregroundColor(.primary)
                    if let number = badge.number { Text(verbatim: "№ \(number)") }
                } else {
                    Text(failed ? account.label("Не удалось проверить значок", "Could not check badge") :
                        account.label("У аккаунта пока нет значка", "No badge for this account yet"))
                }
            } footer: {
                Text(account.label("Сверяем ID с публичным списком на устройстве. Ваш ID не отправляется.", "Your ID is checked against the public list on this device. Your ID is never sent."))
            }
            Button(account.label("Проверить ещё раз", "Check again")) { refresh += 1 }.disabled(!completed)
        }
        .navigationTitle(account.label("Мой значок", "My badge"))
        .task(id: refresh) {
            completed = false
            failed = false
            badge = nil
            do { badge = try await DGAPI.badge(for: account) }
            catch { failed = true }
            completed = true
        }
    }
}
