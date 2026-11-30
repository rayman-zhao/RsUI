import Foundation
import RsUI
import UWP
import WinUI

final class OverviewPage: RsUI.Page {
    var view: UIElement?
    var context: WindowContext?

    func windowContextDidChange(to context: WindowContext) {
        self.context = context
    }

    let url = URL(string: "rs://\(sampleModuleID)")!
    var title: String { tr("Overview") }

    var header: Any? {
        featurePageHeader(
            title: tr("Samples"),
            description: tr(
                "SampleApp demo module. Each item in the navigation pane focuses on one public RsUI surface. Tap a card below to jump straight to it."
            )
        )
    }

    var content: WinUI.UIElement? {
        let cards: [UIElement] = [
            makeJumpCard(
                glyph: "\u{E740}",
                header: tr("Tab Fullscreen"),
                description: tr("context.enterFullscreen / exitFullscreen, Esc to exit."),
                path: "/fullscreen"
            ),
            makeJumpCard(
                glyph: "\u{ECCD}",
                header: tr("NavigationOpenMode"),
                description: tr(".inplace, .newTab, .newTabNoFocus, .newWindow."),
                path: "/navigation"
            ),
            makeJumpCard(
                glyph: "\u{E700}",
                header: tr("Navigation Style"),
                description: tr("Pane on the left or on top; Back only or Back and Forward."),
                path: "/navigation-style"
            ),
            makeJumpCard(
                glyph: "\u{E8A7}",
                header: tr("Open or Focus"),
                description: tr(
                    "Focuses an existing tab if its URL matches, otherwise opens a new one."),
                path: "/openorfocus"
            ),
            makeJumpCard(
                glyph: "\u{E78B}",
                header: tr("New Window"),
                description: tr(
                    "AppContext.openNewWindow, with optional collapsed NavPane for viewer-style windows."
                ),
                path: "/new-window"
            ),
            makeJumpCard(
                glyph: "\u{E771}",
                header: tr("Appearance"),
                description: tr("Shows App.context.isThemeDark; toggles App.context.language."),
                path: "/appearance"
            ),
            makeJumpCard(
                glyph: "\u{E8B7}",
                header: tr("Picker"),
                description: tr("WindowContext.pickFolder / pickSaveFile, parented to this window."),
                path: "/picker"
            ),
        ]
        return featurePageContent(cards)
    }

    private func makeJumpCard(
        glyph: String,
        header: String,
        description: String,
        path: String
    ) -> SettingsCard {
        let targetURL = URL(string: "rs://\(sampleModuleID)\(path)")!
        return makeClickableCard(glyph: glyph, header: header, description: description) {
            [weak self] in
            guard let context = self?.context else { return }
            _ = context.open(targetURL, mode: .inplace)
        }
    }
}
