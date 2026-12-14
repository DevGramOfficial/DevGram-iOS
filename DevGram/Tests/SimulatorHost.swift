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
        restored.toggle(sample)
        precondition(DGPreferences(account: account, defaults: defaults).saved.isEmpty)
    }

    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("--editor") {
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
