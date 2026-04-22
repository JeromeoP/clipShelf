import SwiftUI
import WebKit

@available(macOS 12.0, *)
struct PrivacyPolicyView: View {
	var body: some View {
		Group {
			if let htmlContent = loadPrivacyPolicyHTML() {
				PrivacyPolicyWebView(htmlContent: htmlContent)
					.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
			} else {
				errorContent
			}
		}
	}

	private func loadPrivacyPolicyHTML() -> String? {
		guard let policyPath = Bundle.main.path(forResource: "PrivacyPolicy", ofType: "md"),
			  let policyContent = try? String(contentsOfFile: policyPath, encoding: .utf8) else {
			return nil
		}

		let bodyHTML = MarkdownConverter.toHTML(policyContent)

		return """
		<!DOCTYPE html>
		<html>
		<head>
			<meta charset="UTF-8">
			<style>
				body {
					font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
					line-height: 1.6;
					color: #333;
					max-width: 800px;
					margin: 0 auto;
					padding: 20px;
				}
				h1, h2, h3 {
					color: #000;
				}
				h1 {
					font-size: 28px;
					border-bottom: 2px solid #eee;
					padding-bottom: 10px;
				}
				h2 {
					font-size: 24px;
					margin-top: 30px;
					border-bottom: 1px solid #eee;
					padding-bottom: 8px;
				}
				h3 {
					font-size: 20px;
					margin-top: 25px;
				}
				ul {
					padding-left: 20px;
				}
				p {
					margin: 16px 0;
				}
				@media (prefers-color-scheme: dark) {
					body {
						background-color: #1e1e1e;
						color: #ddd;
					}
					h1, h2, h3 {
						color: #fff;
					}
					h1 {
						border-bottom-color: #333;
					}
					h2 {
						border-bottom-color: #333;
					}
				}
			</style>
		</head>
		<body>
			\(bodyHTML)
		</body>
		</html>
		"""
	}

	private var errorContent: some View {
		VStack(spacing: 12) {
			Image(systemName: "exclamationmark.triangle")
				.font(.system(size: 48))
				.foregroundColor(.secondary)
			Text("Could not load the privacy policy.")
				.multilineTextAlignment(.center)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.padding()
	}
}

@available(macOS 12.0, *)
private struct PrivacyPolicyWebView: NSViewRepresentable {
	let htmlContent: String

	func makeNSView(context: Context) -> WKWebView {
		let config = WKWebViewConfiguration()
		let webView = WKWebView(frame: .zero, configuration: config)
		webView.navigationDelegate = context.coordinator

		webView.loadHTMLString(htmlContent, baseURL: nil)

		return webView
	}

	func updateNSView(_ nsView: WKWebView, context: Context) {}

	func makeCoordinator() -> Coordinator {
		Coordinator()
	}

	class Coordinator: NSObject, WKNavigationDelegate {
		func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "Privacy policy WebView failed to load", category: Logger.ui)
		}

		func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "Privacy policy WebView failed provisional navigation", category: Logger.ui)
		}
	}
}
