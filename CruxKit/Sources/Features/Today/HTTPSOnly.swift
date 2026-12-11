import WebKit

/// Thin WebKit binding: the video page follows only links `VideoSheet.allows`.
struct HTTPSOnly: WebPage.NavigationDeciding {
    func decidePolicy(
        for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        VideoSheet.allows(action.request.url) ? .allow : .cancel
    }
}
