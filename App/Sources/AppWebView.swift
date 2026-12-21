import SwiftUI
import UIKit
import WebKit

/// Runs a generated app. Each app is served from its own origin
/// (`atelier-app://<project id>/`), so its localStorage and IndexedDB are
/// private to it and survive relaunches.
struct AppWebView: UIViewRepresentable {
    static let scheme = "atelier-app"

    let projectID: UUID
    let html: String
    /// Identifies the content; the page reloads when it changes.
    let contentKey: String
    var reloadToken: Int = 0
    var onError: ((String) -> Void)? = nil

    static func url(for projectID: UUID) -> URL {
        URL(string: "\(scheme)://\(projectID.uuidString.lowercased())/index.html")!
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.setURLSchemeHandler(coordinator.schemeHandler, forURLScheme: Self.scheme)

        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(coordinator, name: "atelier")
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        coordinator.onError = onError
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onError = onError
        let signature = "\(projectID.uuidString)|\(contentKey)|\(reloadToken)"
        guard coordinator.loadedSignature != signature else { return }
        coordinator.loadedSignature = signature
        coordinator.schemeHandler.html = html
        webView.load(URLRequest(url: Self.url(for: projectID)))
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "atelier")
    }

    /// Injected before the app's own scripts: the native bridge and error reporting.
    static let bridgeScript = """
    (function () {
      function post(message) {
        try { window.webkit.messageHandlers.atelier.postMessage(message); } catch (error) {}
      }
      window.Atelier = {
        version: 1,
        haptic: function (style) { post({ type: 'haptic', style: String(style || 'light') }); }
      };
      window.addEventListener('error', function (event) {
        if (event.target && event.target !== window && event.target.tagName) {
          if (event.target.tagName === 'SCRIPT' && event.target.src) {
            post({ type: 'error', message: 'Script introuvable : ' + event.target.src });
          }
          return;
        }
        var message = event.message || 'Erreur JavaScript';
        if (event.lineno) { message += ' (ligne ' + event.lineno + ')'; }
        post({ type: 'error', message: message });
      }, true);
      window.addEventListener('unhandledrejection', function (event) {
        var reason = event.reason;
        var text = reason && reason.message ? reason.message : String(reason);
        post({ type: 'error', message: 'Promesse rejetée : ' + text });
      });
    })();
    """

    final class SchemeHandler: NSObject, WKURLSchemeHandler {
        var html = ""

        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            guard let url = urlSchemeTask.request.url else {
                urlSchemeTask.didFailWithError(URLError(.badURL))
                return
            }
            let path = url.path
            guard path.isEmpty || path == "/" || path == "/index.html" else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let data = Data(html.utf8)
            let headers = [
                "Content-Type": "text/html; charset=utf-8",
                "Content-Length": "\(data.count)",
                "Cache-Control": "no-store",
            ]
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else {
                urlSchemeTask.didFailWithError(URLError(.badServerResponse))
                return
            }
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }

        func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let schemeHandler = SchemeHandler()
        var loadedSignature = ""
        var onError: ((String) -> Void)?

        // MARK: Bridge

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "haptic":
                Haptics.play(named: body["style"] as? String ?? "light")
            case "error":
                if let text = body["message"] as? String { onError?(String(text.prefix(400))) }
            default:
                break
            }
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
                decisionHandler(.allow)
                return
            }
            if scheme == AppWebView.scheme || scheme == "about" || scheme == "blob" || scheme == "data" {
                decisionHandler(.allow)
                return
            }
            if let frame = navigationAction.targetFrame, !frame.isMainFrame {
                decisionHandler(.allow)
                return
            }
            // Links leaving the app open in the system browser instead of replacing it.
            if ["http", "https", "mailto", "tel", "sms"].contains(scheme) {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto", "tel"].contains(scheme) {
                UIApplication.shared.open(url)
            }
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        // MARK: JavaScript dialogs

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            present(alert, fallback: completionHandler)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Annuler", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            present(alert) { completionHandler(false) }
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "Annuler", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                completionHandler(alert?.textFields?.first?.text ?? "")
            })
            present(alert) { completionHandler(nil) }
        }

        private func present(_ alert: UIAlertController, fallback: @escaping () -> Void) {
            guard let presenter = UIApplication.shared.topViewController else {
                fallback()
                return
            }
            presenter.present(alert, animated: true)
        }
    }
}

extension UIApplication {
    /// The view controller currently on top, used to present system dialogs.
    var topViewController: UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

/// A monospaced code viewer and editor backed by UITextView, which stays
/// responsive with documents of several thousand lines.
struct CodeEditor: UIViewRepresentable {
    @Binding var text: String
    var isEditable: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        view.backgroundColor = UIColor(Theme.codeBackground)
        view.textColor = UIColor(Theme.codeText)
        view.tintColor = UIColor(Theme.accent)
        view.autocapitalizationType = .none
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.textContainerInset = UIEdgeInsets(top: 14, left: 10, bottom: 14, right: 10)
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
        if view.isEditable != isEditable {
            view.isEditable = isEditable
            if !isEditable { view.resignFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        private let text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text
        }
    }
}

/// The system share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
