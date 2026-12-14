import SwiftUI

// The simulator check exercises the same SwiftUI views as SettingsUI without a Telegram session.
@main
struct DevGramPreview: App {
    private let account = DGAccount(id: 1000001, name: "Alex Morgan", russian: true)
    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("--editor") {
                NavigationView {
                    DGEditor(preferences: DGPreferences(account: account))
                }.navigationViewStyle(.stack)
            } else {
                DGHome(account: account)
            }
        }
    }
}
