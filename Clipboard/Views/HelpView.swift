import SwiftUI
import WebKit

@available(macOS 12.0, *)
struct HelpView: View {
	var body: some View {
		Group {
			if let helpURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Clipboard.help/Contents/Resources/en.lproj") {
				HelpWebView(url: helpURL)
					.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
			} else {
				errorContent
			}
		}
	}

	private var errorContent: some View {
		VStack(spacing: 12) {
			Image(systemName: "exclamationmark.triangle")
				.font(.system(size: 48))
				.foregroundColor(.secondary)
			Text("Could not load the help documentation.")
				.multilineTextAlignment(.center)
			Text("Please ensure the help files are properly installed.")
				.font(.caption)
				.foregroundColor(.secondary)
				.multilineTextAlignment(.center)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.padding()
	}
}

@available(macOS 12.0, *)
private struct HelpWebView: NSViewRepresentable {
	let url: URL

	func makeNSView(context: Context) -> WKWebView {
		let config = WKWebViewConfiguration()
		let webView = WKWebView(frame: .zero, configuration: config)
		webView.navigationDelegate = context.coordinator

		let baseURL = url.deletingLastPathComponent().deletingLastPathComponent()
		webView.loadFileURL(url, allowingReadAccessTo: baseURL)

		return webView
	}

	func updateNSView(_ nsView: WKWebView, context: Context) {}

	func makeCoordinator() -> Coordinator {
		Coordinator()
	}

	class Coordinator: NSObject, WKNavigationDelegate {
		func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "Help WebView failed to load", category: Logger.ui)
		}

		func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "Help WebView failed provisional navigation", category: Logger.ui)
		}
	}
}
