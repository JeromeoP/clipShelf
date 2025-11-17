import Cocoa
import WebKit
import Carbon

// Static callback function
private func hotKeyHandler(_ nextHandler: EventHandlerCallRef?, _ theEvent: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
	guard let theEvent = theEvent else { return noErr }
	
	var hotKeyID = EventHotKeyID()
	let err = GetEventParameter(
		theEvent,
		EventParamName(kEventParamDirectObject),
		EventParamType(typeEventHotKeyID),
		nil,
		MemoryLayout<EventHotKeyID>.size,
		nil,
		&hotKeyID
	)
	
	if err == noErr && hotKeyID.id == 1 {
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .toggleClipboardHistory, object: nil)
		}
	}
	
	return noErr
}

@main
class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
	var clipboardManager: ClipboardManager?
	var keyEventManager: KeyEventManager?
	var preferencesWindow: NSWindowController?
	private var eventHandler: EventHandlerRef?
	private var notificationObserver: Any?
	private var shortcutTipObserver: Any?
	private var hotKey: EventHotKeyRef?
	private var privacyWindow: NSWindow?
	private var privacyWebViewDelegate: PrivacyWebViewDelegate?
	private var privacyWindowDelegate: PrivacyWindowDelegate?
	private var onboardingWindow: OnboardingWindowController?
	private var helpWindow: NSWindow?
	private var helpWebView: WKWebView?
	private var helpWindowDelegate: HelpWindowDelegate?
	private var statusItem: NSStatusItem?
	
	deinit {
		if let hotKey = hotKey {
			UnregisterEventHotKey(hotKey)
		}
		if let handler = eventHandler {
			RemoveEventHandler(handler)
		}
	}

	func applicationDidFinishLaunching(_ aNotification: Notification) {
		// Set up crash reporting
		NSSetUncaughtExceptionHandler { exception in
			Logger.log("Uncaught exception: \(exception)", level: .fault, category: Logger.general)
			Logger.log("Stack trace: \(exception.callStackSymbols.joined(separator: "\n"))", level: .fault, category: Logger.general)
		}
		
		// Log app launch
		Logger.logAppLaunch()
		
		clipboardManager = ClipboardManager()
		if let clipboardManager = clipboardManager {
			keyEventManager = KeyEventManager(clipboardManager: clipboardManager)
		}
		
		// Setup notification observer for hot key events
		notificationObserver = NotificationCenter.default.addObserver(
			forName: .toggleClipboardHistory,
			object: nil,
			queue: .main
		) { [weak self] _ in
			self?.keyEventManager?.toggleClipboardWindow()
		}
		
		// Setup observer for shortcut tip
		shortcutTipObserver = NotificationCenter.default.addObserver(
			forName: .shouldShowShortcutTip,
			object: nil,
			queue: .main
		) { [weak self] _ in
			self?.showShortcutTip()
		}
		
		for window in NSApplication.shared.windows {
			if window.title == "Window" {
				window.close()
			}
		}

		setupHotKey()
		setupMainMenu()
		setupMenuBar()
		
		Logger.log("Clipboard manager initialized", category: Logger.clipboard)
		
		// Show onboarding for first-time users
		if !UserDefaults.standard.hasCompletedOnboarding {
			Logger.log("Showing onboarding for first-time user", category: Logger.ui)
			DispatchQueue.main.async { [weak self] in
				self?.showOnboarding()
			}
		}
	}
	
	func applicationWillTerminate(_ notification: Notification) {
		Logger.log("Application will terminate", category: Logger.general)
		// Remove notification observers
		if let observer = notificationObserver {
			NotificationCenter.default.removeObserver(observer)
		}
		if let observer = shortcutTipObserver {
			NotificationCenter.default.removeObserver(observer)
		}
		
		// Clean up the hot key
		if let hotKey = hotKey {
			UnregisterEventHotKey(hotKey)
			self.hotKey = nil
		}
		
		// Clean up the event handler
		if let handler = eventHandler {
			RemoveEventHandler(handler)
			eventHandler = nil
		}
	}
	
	private func setupHotKey() {
		var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
		
		// Install event handler using the static callback
		let status = InstallEventHandler(
			GetApplicationEventTarget(),
			hotKeyHandler,
			1,
			&eventSpec,
			nil,
			&eventHandler
		)
		
		if status == noErr {
			// Register the hot key (Command + Shift + V)
            let hotKeyID = EventHotKeyID(signature: OSType(0x4B485348), id: 1)  // KHSH
			var hotKeyRef: EventHotKeyRef?
			
			let registerStatus = RegisterEventHotKey(
				UInt32(kVK_ANSI_V),
				UInt32(cmdKey | shiftKey),
				hotKeyID,
				GetApplicationEventTarget(),
				0,
				&hotKeyRef
			)
			
			if registerStatus == noErr {
				hotKey = hotKeyRef
				Logger.log("Hot key registered successfully", category: Logger.general)
			} else {
				Logger.log("Failed to register hot key", level: .error, category: Logger.general)
			}
		} else {
			Logger.log("Failed to install event handler", level: .error, category: Logger.general)
		}
	}

	private func setupMainMenu() {
		let mainMenu = NSMenu()
		NSApp.mainMenu = mainMenu
		let appName = "Clipboard"
		
		// Application Menu (Clipboard)
		let appMenu = NSMenu()
		let appMenuItem = NSMenuItem(title: appName, action: nil, keyEquivalent: "")
		appMenuItem.submenu = appMenu
		mainMenu.addItem(appMenuItem)

	appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
	appMenu.addItem(NSMenuItem.separator())
	appMenu.addItem(withTitle: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
	appMenu.addItem(withTitle: "Show Welcome Screen", action: #selector(showOnboarding), keyEquivalent: "")
	appMenu.addItem(withTitle: "Reset Tips", action: #selector(resetTips), keyEquivalent: "")
	appMenu.addItem(NSMenuItem.separator())
		let servicesMenu = NSMenu()
		let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
		servicesItem.submenu = servicesMenu
		appMenu.addItem(servicesItem)
		NSApp.servicesMenu = servicesMenu
		appMenu.addItem(NSMenuItem.separator())
		appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
		let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
		hideOthersItem.keyEquivalentModifierMask = [.command, .option]
		appMenu.addItem(hideOthersItem)
		appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
		appMenu.addItem(NSMenuItem.separator())
		appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

		// File Menu
		let fileMenu = NSMenu(title: "File")
		let fileMenuItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
		fileMenuItem.submenu = fileMenu
		mainMenu.addItem(fileMenuItem)
		
		fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
		fileMenu.addItem(NSMenuItem.separator())
		fileMenu.addItem(withTitle: "Delete All Data", action: #selector(deleteAllData), keyEquivalent: "")

		// Edit Menu
		let editMenu = NSMenu(title: "Edit")
		let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
		editMenuItem.submenu = editMenu
		mainMenu.addItem(editMenuItem)

		editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
		editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
		editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

		// View Menu
		let viewMenu = NSMenu(title: "View")
		let viewMenuItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
		viewMenuItem.submenu = viewMenu
		mainMenu.addItem(viewMenuItem)
		
		let showHistoryItem = NSMenuItem(title: "Show Clipboard History", action: #selector(toggleClipboardHistory), keyEquivalent: "v")
		showHistoryItem.keyEquivalentModifierMask = [.command, .shift]
		showHistoryItem.target = self
		viewMenu.addItem(showHistoryItem)

		// Window Menu
		let windowMenu = NSMenu(title: "Window")
		let windowMenuItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
		windowMenuItem.submenu = windowMenu
		mainMenu.addItem(windowMenuItem)
		
		windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
		windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
		windowMenu.addItem(NSMenuItem.separator())
		windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
		
		NSApp.windowsMenu = windowMenu

		// Help Menu
		let helpMenu = NSMenu(title: "Help")
		let helpMenuItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
		helpMenuItem.submenu = helpMenu
		mainMenu.addItem(helpMenuItem)

		let helpBookItem = NSMenuItem(title: "\(appName) Help", action: #selector(showHelp(_:)), keyEquivalent: "?")
		helpBookItem.target = self
		helpMenu.addItem(helpBookItem)
		helpMenu.addItem(NSMenuItem.separator())
		helpMenu.addItem(withTitle: "Privacy Policy", action: #selector(showPrivacyPolicy(_:)), keyEquivalent: "")
		
		NSApp.helpMenu = helpMenu
	}
	
	@objc func openSettings() {
		if preferencesWindow == nil {
			preferencesWindow = PreferencesWindowController()
		}
		preferencesWindow?.showWindow(self)
	}
	
	@objc func resetTips() {
		UserDefaults.standard.neverShowShortcutTip = false
		Logger.log("Reset shortcut tip preference", category: Logger.ui)
		
		let alert = NSAlert()
		alert.messageText = "Tips Reset"
		alert.informativeText = "All tip notifications have been reset and will show again."
		alert.alertStyle = .informational
		alert.addButton(withTitle: "OK")
		alert.runModal()
	}
	
	@objc func toggleClipboardHistory() {
		keyEventManager?.toggleClipboardWindow()
	}
	
	private func setupMenuBar() {
		// Create status item in menu bar
		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		
		guard let button = statusItem?.button else {
			Logger.log("Failed to create menu bar button", level: .error, category: Logger.ui)
			return
		}
		
		// Set icon - use SF Symbol
		if let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Clipboard") {
			image.isTemplate = true // This makes it adapt to menu bar theme
			button.image = image
		}
		
		button.action = #selector(toggleClipboardHistory)
		button.sendAction(on: [.leftMouseUp, .rightMouseUp])
		
		// Create menu for right-click
		let menu = NSMenu()
		menu.addItem(withTitle: "Show Clipboard History", action: #selector(toggleClipboardHistory), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
		menu.addItem(withTitle: "Reset Tips", action: #selector(resetTips), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Show Welcome Screen", action: #selector(showOnboarding), keyEquivalent: "")
		menu.addItem(withTitle: "Help", action: #selector(showHelp(_:)), keyEquivalent: "")
		menu.addItem(withTitle: "Privacy Policy", action: #selector(showPrivacyPolicy(_:)), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Quit Clipboard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
		
		// Set menu for right-click
		button.target = self
		statusItem?.menu = menu
		
		Logger.log("Menu bar icon configured", category: Logger.ui)
	}
	
	@objc func showPrivacyPolicy(_ sender: Any) {
		Logger.log("Showing privacy policy", category: Logger.ui)
		
		if let existingWindow = privacyWindow {
			existingWindow.makeKeyAndOrderFront(nil)
			return
		}
		
		guard let policyPath = Bundle.main.path(forResource: "PrivacyPolicy", ofType: "md"),
				let policyContent = try? String(contentsOfFile: policyPath, encoding: .utf8) else {
			Logger.log("Privacy policy file not found", level: .error, category: Logger.ui)
			let alert = NSAlert()
			alert.messageText = "Error"
			alert.informativeText = "Could not load privacy policy."
			alert.alertStyle = .critical
			alert.addButton(withTitle: "OK")
			alert.runModal()
			return
		}
		
		// Create window
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
			styleMask: [.titled, .closable, .miniaturizable, .resizable],
			backing: .buffered,
			defer: false
		)
		
		// Set accessibility for window
		window.setAccessibilityRole(.window)
		window.setAccessibilityLabel("Privacy Policy")
		window.setAccessibilityHelp("View the application's privacy policy")
		
		// Create web view with configuration
		let config = WKWebViewConfiguration()
		let webView = WKWebView(frame: .zero, configuration: config)
		let navDelegate = PrivacyWebViewDelegate()
		self.privacyWebViewDelegate = navDelegate
		webView.navigationDelegate = navDelegate
		webView.translatesAutoresizingMaskIntoConstraints = false
		window.contentView = webView
		
		// Set accessibility for web view
		webView.setAccessibilityRole(.browser)
		webView.setAccessibilityLabel("Privacy Policy content")
		webView.setAccessibilityHelp("Read the privacy policy")
		
		// Add constraints
		if let contentView = window.contentView {
			NSLayoutConstraint.activate([
				webView.topAnchor.constraint(equalTo: contentView.topAnchor),
				webView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
				webView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
				webView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
			])
		}
		
		// Set up window
		window.title = "Privacy Policy"
		window.center()
		window.isReleasedWhenClosed = false
		window.backgroundColor = .clear
		window.isOpaque = false
		if #available(macOS 11.0, *) {
			window.titlebarSeparatorStyle = .none
			window.toolbarStyle = .unified
		}
		
		// Set up window delegate to handle closing
		let delegate = PrivacyWindowDelegate()
		delegate.onClose = { [weak self] in
			self?.privacyWindow = nil
			self?.privacyWebViewDelegate = nil
			self?.privacyWindowDelegate = nil
		}
		self.privacyWindowDelegate = delegate
		window.delegate = delegate
		
		// Keep strong reference
		privacyWindow = window
		
		// Convert markdown to HTML and add styling
		let htmlContent = """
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
			\(convertMarkdownToHTML(policyContent))
		</body>
		</html>
		"""
		
		webView.loadHTMLString(htmlContent, baseURL: nil)
		
		// Apply Liquid Glass now that content is attached
		LiquidGlass.applyTo(window: window)
		
		window.makeKeyAndOrderFront(nil)
		
		Logger.log("Privacy policy window created and displayed", category: Logger.ui)
	}

	private func convertMarkdownToHTML(_ markdown: String) -> String {
		var html = ""
		let lines = markdown.components(separatedBy: .newlines)
		var inList = false
		
		for line in lines {
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			
			if trimmed.isEmpty {
				html += "<br>"
				if inList {
					html += "</ul>"
					inList = false
				}
				continue
			}
			
			if trimmed.hasPrefix("# ") {
				let text = String(trimmed.dropFirst(2))
				html += "<h1>\(text)</h1>"
			} else if trimmed.hasPrefix("## ") {
				let text = String(trimmed.dropFirst(3))
				html += "<h2>\(text)</h2>"
			} else if trimmed.hasPrefix("### ") {
				let text = String(trimmed.dropFirst(4))
				html += "<h3>\(text)</h3>"
			} else if trimmed.hasPrefix("- ") {
				if !inList {
					html += "<ul>"
					inList = true
				}
				let text = String(trimmed.dropFirst(2))
				html += "<li>\(text)</li>"
			} else {
				if inList {
					html += "</ul>"
					inList = false
				}
				html += "<p>\(trimmed)</p>"
			}
		}
		
		if inList {
			html += "</ul>"
		}
		
		return html
	}
	
	// WebView delegate for privacy policy window
	private class PrivacyWebViewDelegate: NSObject, WKNavigationDelegate {
		func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
			Logger.log("Privacy policy WebView finished loading", category: Logger.ui)
		}
		
		func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "WebView failed to load", category: Logger.ui)
		}
		
		func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
			Logger.logError(error, message: "WebView failed provisional navigation", category: Logger.ui)
		}
	}

	@objc func deleteAllData() {
		Logger.log("Initiating data deletion", category: Logger.general)
		
		let alert = NSAlert()
		alert.messageText = "Delete All Data"
		alert.informativeText = "Are you sure you want to delete all clipboard history and preferences? This action cannot be undone."
		alert.alertStyle = .warning
		alert.addButton(withTitle: "Delete")
		alert.addButton(withTitle: "Cancel")
		
		if alert.runModal() == .alertFirstButtonReturn {
			do {
				try clipboardManager?.handlePrivacyDataDeletion()
				Logger.log("Data deletion completed successfully", category: Logger.general)
				
				let confirmAlert = NSAlert()
				confirmAlert.messageText = "Data Deleted"
				confirmAlert.informativeText = "All clipboard history and preferences have been deleted."
				confirmAlert.alertStyle = .informational
				confirmAlert.addButton(withTitle: "OK")
				confirmAlert.runModal()
			} catch {
				Logger.logError(error, message: "Failed to delete data", category: Logger.general)
				
				let errorAlert = NSAlert()
				errorAlert.messageText = "Error"
				errorAlert.informativeText = "Failed to delete data: \(error.localizedDescription)"
				errorAlert.alertStyle = .critical
				errorAlert.addButton(withTitle: "OK")
				errorAlert.runModal()
			}
		} else {
			Logger.log("Data deletion cancelled by user", category: Logger.general)
		}
	}

	// Window delegate class to handle privacy window closing
	private class PrivacyWindowDelegate: NSObject, NSWindowDelegate {
		var onClose: (() -> Void)?
		
		func windowWillClose(_ notification: Notification) {
			onClose?()
		}
	}

	@objc func showOnboarding() {
		Logger.log("Showing onboarding screen", category: Logger.ui)
		onboardingWindow = OnboardingWindowController()
		onboardingWindow?.showWindow(nil)
	}
	
	private func showShortcutTip() {
		Logger.log("Showing keyboard shortcut tip", category: Logger.ui)
		
		// Get the user's configured shortcut
		let userShortcut = UserDefaults.standard.appShortcut
		
		let alert = NSAlert()
		alert.messageText = "💡 Quick Tip"
		alert.informativeText = "I noticed you're copying and pasting frequently! Did you know you can press \(userShortcut) to quickly access your clipboard history and paste from previous items?"
		alert.alertStyle = .informational
		
		// Add "Got it!" button
		alert.addButton(withTitle: "Got it!")
		
		// Add "Never show again" button
		alert.addButton(withTitle: "Never show again")
		
		// Show alert
		let response = alert.runModal()
		
		if response == .alertSecondButtonReturn {
			// User clicked "Never show again"
			UserDefaults.standard.neverShowShortcutTip = true
			Logger.log("User dismissed shortcut tip permanently", category: Logger.ui)
		} else {
			Logger.log("User acknowledged shortcut tip", category: Logger.ui)
		}
	}

	@IBAction func showHelp(_ sender: Any?) {
		Logger.log("Opening help documentation", category: Logger.ui)
		
		// Show custom help window
		if let existingWindow = helpWindow {
			existingWindow.makeKeyAndOrderFront(nil)
			return
		}
		
		// Create window
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
			styleMask: [.titled, .closable, .miniaturizable, .resizable],
			backing: .buffered,
			defer: false
		)
		window.title = "Clipboard Help"
		window.center()
		window.isReleasedWhenClosed = false
		window.backgroundColor = .clear
		window.isOpaque = false
		if #available(macOS 11.0, *) {
			window.titlebarSeparatorStyle = .none
			window.toolbarStyle = .unified
		}
		
		// Create web view with configuration
		let config = WKWebViewConfiguration()
		let webView = WKWebView(frame: window.contentView?.bounds ?? .zero, configuration: config)
		webView.autoresizingMask = [.width, .height]
		webView.navigationDelegate = self
		window.contentView?.addSubview(webView)
		
		// Keep strong reference to webView
		helpWebView = webView
		
		// Set up window delegate
		helpWindowDelegate = HelpWindowDelegate()
		helpWindowDelegate?.onClose = { [weak self] in
			self?.cleanupHelpWindow()
		}
		window.delegate = helpWindowDelegate
		
		// Keep strong reference to window
		helpWindow = window
		
		// Try to find help file
		if let helpURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Clipboard.help/Contents/Resources/en.lproj") {
			Logger.log("Loading help file", category: Logger.ui)
			
			// Load the help content
			let request = URLRequest(url: helpURL)
			webView.load(request)
			
			// Apply Liquid Glass
			LiquidGlass.applyTo(window: window)
			
			window.makeKeyAndOrderFront(nil)
		} else {
			cleanupHelpWindow()
			
			let alert = NSAlert()
			alert.messageText = "Error Loading Help"
			alert.informativeText = "Could not load the help documentation. Please ensure the help files are properly installed."
			alert.alertStyle = .warning
			alert.addButton(withTitle: "OK")
			alert.runModal()
		}
	}
	
	private func cleanupHelpWindow() {
		// Clean up web view first
		helpWebView?.navigationDelegate = nil
		helpWebView?.stopLoading()
		helpWebView = nil
		
		// Clean up window and delegate
		helpWindow?.delegate = nil
		helpWindow?.close()
		helpWindow = nil
		helpWindowDelegate = nil
		
		Logger.log("Help window cleaned up", category: Logger.ui)
	}

	// MARK: - Window Delegate Classes
	
	private class HelpWindowDelegate: NSObject, NSWindowDelegate {
		var onClose: (() -> Void)?
		private var isClosing = false
		
		func windowWillClose(_ notification: Notification) {
			guard !isClosing else { return }
			isClosing = true
			
			DispatchQueue.main.async { [weak self] in
				self?.onClose?()
			}
		}
	}

	// MARK: - WKNavigationDelegate
	
	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
		Logger.log("Help documentation loaded successfully", category: Logger.ui)
	}
	
	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
		Logger.logError(error, message: "Failed to load help documentation", category: Logger.ui)
		
		let alert = NSAlert()
		alert.messageText = "Error Loading Help"
		alert.informativeText = "Failed to load the help documentation: \(error.localizedDescription)"
		alert.alertStyle = .warning
		alert.addButton(withTitle: "OK")
		alert.runModal()
	}
	
	func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
		Logger.logError(error, message: "Failed to load help documentation (provisional)", category: Logger.ui)
	}
}
