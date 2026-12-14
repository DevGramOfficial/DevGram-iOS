import AccountContext
import SwiftUI
import TelegramCore
import TelegramPresentationData
import UIKit

@MainActor
public func makeDevGramPreview(russian: Bool) -> UIViewController {
    let host = UIHostingController(rootView: DGHome(account: .preview(russian: russian)))
    host.modalPresentationStyle = .formSheet
    return host
}

@MainActor
public func presentDevGramSettings(from controller: UIViewController, context: AccountContext, name: String?) {
    let presentation = context.sharedContext.currentPresentationData.with { $0 }
    let account = DGAccount(
        id: context.account.peerId.id._internalGetInt64Value(),
        name: name ?? "DevGram",
        russian: presentation.strings.primaryComponent.languageCode.lowercased().hasPrefix("ru")
    )
    let host = UIHostingController(rootView: DGHome(account: account))
    host.overrideUserInterfaceStyle = presentation.theme.overallDarkAppearance ? .dark : .light
    host.modalPresentationStyle = .formSheet
    controller.present(host, animated: true)
}
