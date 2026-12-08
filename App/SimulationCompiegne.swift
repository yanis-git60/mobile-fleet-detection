import SwiftUI
import WebKit

struct SimulationCompiegne: UIViewRepresentable {
    private func fichier(_ nom: String, _ type: String) throws -> String {
        guard let url = Bundle.main.url(forResource: nom, withExtension: type) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func makeUIView(context: Context) -> WKWebView {
        let vue = WKWebView()
        do {
            let csv = try fichier("acquisition", "csv")
            let donnees = try JSONEncoder().encode(csv)
            let csvJS = String(decoding: donnees, as: UTF8.self)
            let page = try fichier("lecture", "html")
                .replacingOccurrences(of: "/*DETECTEUR*/", with: fichier("detection", "js"))
                .replacingOccurrences(of: "/*RESEAU*/", with: fichier("reseau", "json"))
                .replacingOccurrences(of: "/*ACQUISITION*/", with: csvJS)
            vue.loadHTMLString(page, baseURL: nil)
        } catch {
            vue.loadHTMLString("<p>Impossible de charger les fichiers de simulation.</p>", baseURL: nil)
        }
        return vue
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
