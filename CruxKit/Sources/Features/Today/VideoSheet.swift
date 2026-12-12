import SwiftUI
import WebKit

/// A researched demo video, in-app. Nothing is kept: the page has its own non-persistent data store, so no cookies or
/// history from the video site outlive the sheet. It only ever navigates over https.
struct VideoSheet: View {
    let url: URL?
    @State var page = Self.page()

    var body: some View {
        WebView(page).ignoresSafeArea(edges: .bottom).onAppear(perform: load)
            .presentationDragIndicator(.visible)
    }

    func load() {
        _ = page.load(url)
    }

    static func page() -> WebPage {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        return WebPage(configuration: configuration, navigationDecider: HTTPSOnly())
    }

    /// Embedded `about:` frames are the page's own; everything else must be https.
    static func allows(_ url: URL?) -> Bool {
        ["https", "about"].contains(url?.scheme)
    }
}
