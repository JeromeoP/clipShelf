import Cocoa
import SwiftUI
import Carbon
import StoreKit

@main
class AppDelegate: NSObject, NSApplicationDelegate {
	var clipboardManager: ClipboardManager?
	var keyEventManager: KeyEventManager?
	var preferencesWindow: NSWindowController?
	private var notificationObserver: Any?
	private var shortcutTipObserver: Any?
	private var onboardingCompletionObserver: Any?
	private var onboardingWindow: NSWindow?
	private var helpWindow: NSWindow?
	private var privacyWindow: NSWindow?
	private var statusItem: NSStatusItem?
	private var statusBarMenu: NSMenu?
	private var paywallWindow: NSWindow?
	
	func applicationDidFinishLaunching(_ aNotification: Notification) {
		// Set up crash reporting
		NSSetUncaughtExceptionHandler { exception in
			Logger.log("Uncaught exception: \(exception)", level: .fault, category: Logger.general)
			Logger.log("Stack trace: \(exception.callStackSymbols.joined(separator: "\n"))", level: .fault, category: Logger.general)
		}
		
		// Log app launch
		Logger.logAppLaunch()
		
		// Initialize StoreManager (starts listening for transactions) - requires macOS 12+
		if #available(macOS 12.0, *) {
			_ = StoreManager.shared
		}
		
		// Check trial status
		checkTrialAndPurchaseStatus()
		
		clipboardManager = ClipboardManager()
		if let clipboardManager {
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

		onboardingCompletionObserver = NotificationCenter.default.addObserver(
			forName: .onboardingCompleted,
			object: nil,
			queue: .main
		) { [weak self] _ in
			self?.handleOnboardingCompleted()
		}
		
		for window in NSApplication.shared.windows {
			if window.title == "Window" {
				window.close()
			}
		}

		setupMainMenu()
		setupMenuBar()
		
		Logger.log("Clipboard manager initialized", category: Logger.clipboard)
		
		if !UserDefaults.standard.hasCompletedOnboarding {
			Logger.log("Showing onboarding for first-time user", category: Logger.ui)
			Task { @MainActor [weak self] in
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
		if let observer = onboardingCompletionObserver {
			NotificationCenter.default.removeObserver(observer)
		}
		
		// Cleanup handled by KeyEventManager
	}
	
	func reregisterHotKey() {
		keyEventManager?.reregisterShortcut()
	}

	private func setupMainMenu() {
		let mainMenu = NSMenu()
		NSApp.mainMenu = mainMenu
		let appName = "ClipShelf"
		
		// Application Menu (ClipShelf)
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
		
		let showHistoryItem = NSMenuItem(title: "Show ClipShelf", action: #selector(toggleClipboardHistory), keyEquivalent: "v")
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
		let endTimer = Logger.startTiming("Open Settings", category: Logger.ui)
		if preferencesWindow == nil {
			preferencesWindow = PreferencesWindowController()
		}
		preferencesWindow?.showWindow(self)
		bringWindowToFront(preferencesWindow?.window)
		endTimer()
	}
	
	@objc func resetTips() {
		UserDefaults.standard.neverShowShortcutTip = false
		Logger.log("Reset shortcut tip preference", category: Logger.ui)
		showAlert(
			title: "Tips Reset",
			message: "All tip notifications have been reset and will show again.",
			style: .informational
		)
	}
	
	@objc func toggleClipboardHistory() {
		keyEventManager?.toggleClipboardWindow()
	}
	
	private func setupMenuBar() {
		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		
		guard let button = statusItem?.button else {
			Logger.log("Failed to create menu bar button", level: .error, category: Logger.ui)
			return
		}
		
		if let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "ClipShelf") {
			image.isTemplate = true
			button.image = image
		}
		
		button.target = self
		button.action = #selector(statusBarButtonClicked(_:))
		button.sendAction(on: [.leftMouseUp, .rightMouseUp])
		
		// Build menu (shown only on right-click, not assigned to statusItem)
		let menu = NSMenu()
		menu.addItem(withTitle: "Show ClipShelf", action: #selector(toggleClipboardHistory), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
		menu.addItem(withTitle: "Reset Tips", action: #selector(resetTips), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Show Welcome Screen", action: #selector(showOnboarding), keyEquivalent: "")
		menu.addItem(withTitle: "Help", action: #selector(showHelp(_:)), keyEquivalent: "")
		menu.addItem(withTitle: "Privacy Policy", action: #selector(showPrivacyPolicy(_:)), keyEquivalent: "")
		menu.addItem(NSMenuItem.separator())
		menu.addItem(withTitle: "Quit ClipShelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
		statusBarMenu = menu
		
		Logger.log("Menu bar icon configured", category: Logger.ui)
	}
	
	@objc private func statusBarButtonClicked(_ sender: NSStatusBarButton) {
		guard let event = NSApp.currentEvent else { return }
		
		if event.type == .rightMouseUp {
			// Right-click: show context menu
			if let menu = statusBarMenu, let button = statusItem?.button {
				statusItem?.menu = menu
				button.performClick(nil)
				// Remove immediately so left-click works next time
				statusItem?.menu = nil
			}
		} else {
			// Left-click: toggle clipboard window
			toggleClipboardHistory()
		}
	}
	
	@objc func showPrivacyPolicy(_ sender: Any) {
		Logger.log("Showing privacy policy", category: Logger.ui)
		
		if let existingWindow = privacyWindow {
			bringWindowToFront(existingWindow)
			return
		}
		
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
			styleMask: [.titled, .closable, .miniaturizable, .resizable],
			backing: .buffered,
			defer: false
		)
		window.title = "Privacy Policy"
		window.center()
		window.isReleasedWhenClosed = false
		
		if #available(macOS 12.0, *) {
			window.contentViewController = NSHostingController(rootView: PrivacyPolicyView())
		}
		
		LiquidGlass.applyTo(window: window)
		window.delegate = self
		privacyWindow = window
		bringWindowToFront(window)
	}

	@MainActor @objc func deleteAllData() {
		Logger.log("Initiating data deletion", category: Logger.general)
		
		let alert = NSAlert()
		alert.messageText = "Delete All Data"
		alert.informativeText = "Are you sure you want to delete all clipboard history and preferences? This action cannot be undone."
		alert.alertStyle = .warning
		alert.addButton(withTitle: "Delete")
		alert.addButton(withTitle: "Cancel")
		
		guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
			if alert.runModal() == .alertFirstButtonReturn {
				performDataDeletion()
			}
			return
		}
		
		alert.beginSheetModal(for: window) { [weak self] response in
			if response == .alertFirstButtonReturn {
				self?.performDataDeletion()
			} else {
				Logger.log("Data deletion cancelled by user", category: Logger.general)
			}
		}
	}
	
	@MainActor private func performDataDeletion() {
		do {
			try clipboardManager?.handlePrivacyDataDeletion()
			Logger.log("Data deletion completed successfully", category: Logger.general)
			showAlert(
				title: "Data Deleted",
				message: "All clipboard history and preferences have been deleted.",
				style: .informational
			)
		} catch {
			Logger.logError(error, message: "Failed to delete data", category: Logger.general)
			showAlert(
				title: "Error",
				message: "Failed to delete data: \(error.localizedDescription)",
				style: .critical
			)
		}
	}



	@objc func showOnboarding() {
		Logger.log("Showing onboarding screen", category: Logger.ui)
		
		if let existingWindow = onboardingWindow {
			bringWindowToFront(existingWindow)
			return
		}
		
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 700, height: 550),
			styleMask: [.titled, .closable, .fullSizeContentView],
			backing: .buffered,
			defer: false
		)
		window.title = "Welcome to ClipShelf"
		window.titlebarAppearsTransparent = true
		window.isReleasedWhenClosed = false
		window.level = .floating
		
		if let screen = NSScreen.main?.visibleFrame {
			let clipboardPanelWidth: CGFloat = 320
			let gap: CGFloat = 20
			let clipboardCenterX = screen.midX - clipboardPanelWidth / 2
			let onboardingX = max(screen.minX + 20, clipboardCenterX - window.frame.width - gap)
			let onboardingY = screen.midY - window.frame.height / 2
			window.setFrameOrigin(NSPoint(x: onboardingX, y: onboardingY))
		} else {
			window.center()
		}
		
		if #available(macOS 12.0, *) {
			window.contentViewController = NSHostingController(rootView: OnboardingView())
		}
		
		LiquidGlass.applyTo(window: window)
		window.delegate = self
		onboardingWindow = window
		bringWindowToFront(window)
	}

	private func handleOnboardingCompleted() {
		Logger.log("Onboarding completed", category: Logger.ui)
		onboardingWindow?.close()
		onboardingWindow = nil
	}
	
	/// Called after a user has made enough copies to indicate real usage.
	/// Trigger this from ClipboardManager after N successful copies.
	func requestReviewIfAppropriate() {
		guard !UserDefaults.standard.hasRequestedReviewAfterOnboarding else { return }
		guard UserDefaults.standard.hasCompletedOnboarding else { return }
		
		showPostOnboardingReviewPrompt()
	}

	private func showPostOnboardingReviewPrompt() {
		let alert = NSAlert()
		alert.messageText = "Welcome to ClipShelf"
		alert.informativeText = "If onboarding felt smooth, would you mind leaving a quick App Store review? It really helps independent apps grow."
		alert.alertStyle = .informational
		alert.addButton(withTitle: "Leave a Review")
		alert.addButton(withTitle: "Maybe Later")

		guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
			alert.runModal()
			return
		}
		
		alert.beginSheetModal(for: window) { response in
			guard response == .alertFirstButtonReturn else { return }
			SKStoreReviewController.requestReview()
			UserDefaults.standard.hasRequestedReviewAfterOnboarding = true
			Logger.log("Requested App Store review after onboarding", category: Logger.ui)
		}
	}
	
	private func showShortcutTip() {
		Logger.log("Showing keyboard shortcut tip", category: Logger.ui)
		
		let userShortcut = UserDefaults.standard.appShortcut
		
		let alert = NSAlert()
		alert.messageText = "Quick Tip"
		alert.informativeText = "I noticed you're copying and pasting frequently! Did you know you can press \(userShortcut) to quickly access your clipboard history and paste from previous items?"
		alert.alertStyle = .informational
		alert.addButton(withTitle: "Got it!")
		alert.addButton(withTitle: "Never show again")
		
		guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
			alert.runModal()
			return
		}
		
		alert.beginSheetModal(for: window) { response in
			if response == .alertSecondButtonReturn {
				UserDefaults.standard.neverShowShortcutTip = true
				Logger.log("User dismissed shortcut tip permanently", category: Logger.ui)
			}
		}
	}

	@IBAction func showHelp(_ sender: Any?) {
		Logger.log("Opening help documentation", category: Logger.ui)
		
		if let existingWindow = helpWindow {
			bringWindowToFront(existingWindow)
			return
		}
		
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
			styleMask: [.titled, .closable, .miniaturizable, .resizable],
			backing: .buffered,
			defer: false
		)
		window.title = "ClipShelf Help"
		window.center()
		window.isReleasedWhenClosed = false
		
		if #available(macOS 12.0, *) {
			window.contentViewController = NSHostingController(rootView: HelpView())
		}
		
		LiquidGlass.applyTo(window: window)
		window.delegate = self
		helpWindow = window
		bringWindowToFront(window)
	}
	
	// MARK: - Trial & Purchase Management
	
	@MainActor private func checkTrialAndPurchaseStatus() {
		let status = TrialManager.shared.getTrialStatus()
		Logger.log("Trial status: \(status.description)", category: Logger.general)
		
		switch status {
		case .active(let days):
			Logger.log("Trial active with \(days) days remaining", category: Logger.general)
			
		case .gracePeriod(let days):
			Logger.log("Grace period active with \(days) days remaining", category: Logger.general)
			showGracePeriodReminder(daysRemaining: days)
			
		case .expired:
			Logger.log("Trial expired - will show paywall", category: Logger.general)
			
		case .purchased:
			Logger.log("User has purchased lifetime access", category: Logger.general)
		}
		
		if #available(macOS 12.0, *) {
			Task {
				do {
					let products = try await StoreManager.shared.fetchProducts()
					Logger.log("Pre-fetched \(products.count) products", category: Logger.general)
				} catch {
					Logger.logError(error, message: "Failed to pre-fetch products", category: Logger.general)
				}
			}
		}
	}
	
	private func showGracePeriodReminder(daysRemaining: Int) {
		Task { @MainActor [weak self] in
			try? await Task.sleep(for: .seconds(2))
			let alert = NSAlert()
			alert.messageText = "Your Trial Has Ended"
			alert.informativeText = "You have \(daysRemaining) day\(daysRemaining == 1 ? "" : "s") remaining in your grace period. Purchase ClipShelf to continue using it after that."
			alert.alertStyle = .informational
			alert.addButton(withTitle: "Purchase Now")
			alert.addButton(withTitle: "Remind Me Later")
			
			guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
				let response = alert.runModal()
				if response == .alertFirstButtonReturn {
					self?.showPaywall()
				}
				return
			}
			
			alert.beginSheetModal(for: window) { [weak self] response in
				if response == .alertFirstButtonReturn {
					self?.showPaywall()
				}
			}
		}
	}
	
	@MainActor
	func showPaywall() {
		
		Logger.log("Showing paywall", category: Logger.general)
		
		// Close existing paywall if any
		if let existingPaywall = paywallWindow {
			existingPaywall.close()
			paywallWindow = nil
		}
		
		let paywallVC: NSViewController
		if #available(macOS 12.0, *) {
			paywallVC = NSHostingController(rootView: PaywallView())
		} else {
			paywallVC = PaywallViewController()
		}
		
		// Create window for paywall
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 500, height: 700),
			styleMask: [.titled, .closable],
			backing: .buffered,
			defer: false
		)
		window.title = "Unlock ClipShelf"
		window.contentViewController = paywallVC
		window.center()
		window.isReleasedWhenClosed = false // Keep reference
		window.delegate = self
		
		// Store strong reference
		paywallWindow = window
		
		// Make it modal-like by disabling other windows
		bringWindowToFront(window)
	}

	private func bringWindowToFront(_ window: NSWindow?) {
		guard let window = window else { return }
		NSApp.activate(ignoringOtherApps: true)
		window.makeKeyAndOrderFront(nil)
		window.orderFrontRegardless()
	}

	private func showAlert(title: String, message: String, style: NSAlert.Style) {
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = message
		alert.alertStyle = style
		alert.addButton(withTitle: "OK")
		alert.runModal()
	}
}

// MARK: - NSWindowDelegate
extension AppDelegate: NSWindowDelegate {
	func windowWillClose(_ notification: Notification) {
		guard let window = notification.object as? NSWindow else { return }
		if window == paywallWindow {
			paywallWindow = nil
		} else if window == helpWindow {
			helpWindow = nil
		} else if window == privacyWindow {
			privacyWindow = nil
		} else if window == onboardingWindow {
			onboardingWindow = nil
		}
	}
}