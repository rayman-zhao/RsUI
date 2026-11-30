import Foundation
import RsUI
import UWP
import WinUI

final class NavigationStylePage: RsUI.Page {
    var view: UIElement?
    var context: WindowContext?

    func windowContextDidChange(to context: WindowContext) {
        self.context = context
    }

    let url = URL(string: "rs://\(sampleModuleID)/navigation-style")!
    var title: String { tr("Navigation Style") }

    var header: Any? {
        featurePageHeader(
            title: tr("Navigation Style"),
            description: tr(
                "Sets context.navigationStyle on this window. Nothing is persisted; the style is per window."
            )
        )
    }

    var content: WinUI.UIElement? {
        let cards: [UIElement] = [
            makeClickableCard(
                glyph: "\u{E70D}",
                header: tr("Top pane"),
                description: tr("Menu items are laid out horizontally above the content.")
            ) { [weak self] in
                self?.context?.navigationStyle.orientation = .top
            },
            makeClickableCard(
                glyph: "\u{E700}",
                header: tr("Left pane"),
                description: tr("The pane returns to the left; the saved window layout is kept.")
            ) { [weak self] in
                self?.context?.navigationStyle.orientation = .left
            },
            makeClickableCard(
                glyph: "\u{E72B}",
                header: tr("Back only"),
                description: tr(
                    "Uses the title bar's own back button; it shows only when there is a page to go back to."
                )
            ) { [weak self] in
                self?.context?.navigationStyle.buttons = .back
            },
            makeClickableCard(
                glyph: "\u{E72A}",
                header: tr("Back and Forward"),
                description: tr("Shows the shell's own Back and Forward buttons in the title bar.")
            ) { [weak self] in
                self?.context?.navigationStyle.buttons = .backAndForward
            },
        ]

        return featurePageContent(cards)
    }
}
