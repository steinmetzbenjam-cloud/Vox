import UIKit
import UniformTypeIdentifiers
import WebKit

/// Relie iOS à la page : lui remet les fichiers reçus, et renvoie vers iOS
/// ce qui n'est pas Vox (JW Library, jw.org, téléchargements).
@Observable
final class Pont: NSObject {
    private(set) var injoignable = false
    var fichierIllisible = false

    @ObservationIgnored let vue: WKWebView
    /// La page a fini de démarrer et sait recevoir des fichiers.
    @ObservationIgnored private var prete = false
    @ObservationIgnored private var enAttente: [[String: String]] = []
    @ObservationIgnored private var telechargements: [ObjectIdentifier: URL] = [:]

    private static let adresse: URL = {
        #if DEBUG
        // Pour essayer une version locale : argument de lancement
        // `-adresse http://localhost:8000/`.
        if let locale = UserDefaults.standard.string(forKey: "adresse"), let url = URL(string: locale) {
            return url
        }
        #endif
        return URL(string: "https://steinmetzbenjam-cloud.github.io/Vox/")!
    }()

    override init() {
        let reglages = WKWebViewConfiguration()
        // Nécessaire au service worker, donc au fonctionnement hors ligne.
        reglages.limitsNavigationsToAppBoundDomains = true
        reglages.allowsInlineMediaPlayback = true
        vue = WKWebView(frame: .zero, configuration: reglages)
        super.init()

        reglages.userContentController.add(self, name: "vox")
        vue.navigationDelegate = self
        vue.uiDelegate = self
        vue.isOpaque = false
        vue.backgroundColor = UIColor(named: "Fond")
        // La page gère elle-même l'encoche et la barre du bas.
        vue.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        vue.isInspectable = true
        #endif
        charger()
    }

    func charger() {
        injoignable = false
        prete = false
        vue.load(URLRequest(url: Self.adresse))
    }

    // MARK: Fichiers reçus

    func recevoir(_ url: URL) {
        guard url.isFileURL else { return }
        let protege = url.startAccessingSecurityScopedResource()
        defer { if protege { url.stopAccessingSecurityScopedResource() } }
        guard let donnees = try? Data(contentsOf: url) else {
            fichierIllisible = true
            return
        }
        enAttente = [[
            "nom": url.lastPathComponent,
            "type": UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "",
            "base64": donnees.base64EncodedString()
        ]]
        // iOS dépose une copie dans Documents/Inbox : elle ne sert plus.
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
            try? FileManager.default.removeItem(at: url)
        }
        remettre()
    }

    private func remettre() {
        guard prete, !enAttente.isEmpty else { return }
        let fichiers = enAttente
        enAttente = []
        Task {
            do {
                _ = try await vue.callAsyncJavaScript(
                    "await Reception.deposer(fichiers)",
                    arguments: ["fichiers": fichiers], contentWorld: .page)
            } catch {
                fichierIllisible = true
            }
        }
    }

    private func ouvrirAilleurs(_ url: URL) {
        UIApplication.shared.open(url)
    }
}

extension Pont: WKScriptMessageHandler {
    func userContentController(_ controleur: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.body as? String == "prete" else { return }
        prete = true
        remettre()
    }
}

extension Pont: WKNavigationDelegate, WKUIDelegate {
    func webView(_ vue: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        guard let url = action.request.url else { return .cancel }
        // Une vidéo intégrée charge ce qu'elle veut dans son cadre.
        if let cadre = action.targetFrame, !cadre.isMainFrame { return .allow }
        // `_blank` : la suite se passe dans createWebViewWith.
        if action.targetFrame == nil { return .allow }
        if url.host() == Self.adresse.host() { return .allow }
        ouvrirAilleurs(url)
        return .cancel
    }

    func webView(_ vue: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { ouvrirAilleurs(url) }
        return nil
    }

    func webView(_ vue: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError erreur: Error) {
        // Une navigation annulée ou changée en téléchargement n'est pas une panne.
        guard (erreur as NSError).domain == NSURLErrorDomain,
              (erreur as NSError).code != NSURLErrorCancelled else { return }
        injoignable = true
    }

    func webViewWebContentProcessDidTerminate(_ vue: WKWebView) {
        prete = false
        vue.reload()
    }

    func webView(_ vue: WKWebView, navigationAction: WKNavigationAction, didBecome telechargement: WKDownload) {
        telechargement.delegate = self
    }
}

extension Pont: WKDownloadDelegate {
    func download(_ telechargement: WKDownload, decideDestinationUsing reponse: URLResponse,
                  suggestedFilename nom: String) async -> URL? {
        let dossier = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let destination = dossier.appending(path: nom)
        telechargements[ObjectIdentifier(telechargement)] = destination
        return destination
    }

    func downloadDidFinish(_ telechargement: WKDownload) {
        guard let fichier = telechargements.removeValue(forKey: ObjectIdentifier(telechargement)) else { return }
        let feuille = UIActivityViewController(activityItems: [fichier], applicationActivities: nil)
        feuille.popoverPresentationController?.sourceView = vue
        feuille.popoverPresentationController?.sourceRect = CGRect(x: vue.bounds.midX, y: vue.bounds.midY, width: 0, height: 0)
        vue.window?.rootViewController?.present(feuille, animated: true)
    }
}
