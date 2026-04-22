import Cocoa
import StoreKit

/// Beautiful paywall UI for the lifetime purchase
final class PaywallViewController: NSViewController {
    
    // MARK: - UI Components
    
    private let scrollView = NSScrollView()
    private let contentView = NSView()
    private let iconImageView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let featuresStack = NSStackView()
    private let priceLabel = NSTextField(labelWithString: "")
    private let purchaseButton = NSButton()
    private let restoreButton = NSButton()
    private let loadingIndicator = NSProgressIndicator()
    
    private var isProcessing = false
    
    // MARK: - Lifecycle
    
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 700))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        
        Logger.log("PaywallViewController loadView called", category: Logger.general)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        Logger.log("PaywallViewController viewDidLoad called", category: Logger.general)
        
        setupUI()
        loadProducts()
        
        // Listen for purchase completion
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePurchaseCompleted),
            name: .purchaseCompleted,
            object: nil
        )
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
        Logger.log("PaywallViewController viewWillAppear called", category: Logger.general)
        
        // Ensure window is visible and on top
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.orderFrontRegardless()
    }
    
    // MARK: - UI Setup
    
    private func setupUI() {
        // Configure scroll view
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        view.addSubview(scrollView)
        
        // Configure content view
        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = contentView
        
        // App icon
        if let appIcon = NSImage(named: "AppIcon") {
            iconImageView.image = appIcon
        } else {
            iconImageView.image = NSImage(systemSymbolName: "clipboard.fill", accessibilityDescription: "Clipboard")
        }
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.contentTintColor = .controlAccentColor
        contentView.addSubview(iconImageView)
        
        // Title
        titleLabel.stringValue = "Unlock ClipShelf"
        titleLabel.font = .systemFont(ofSize: 32, weight: .bold)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        
        // Subtitle
        subtitleLabel.stringValue = "Your 7-day trial has ended"
        subtitleLabel.font = .systemFont(ofSize: 16, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(subtitleLabel)
        
        // Features
        featuresStack.orientation = .vertical
        featuresStack.spacing = 16
        featuresStack.alignment = .leading
        featuresStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(featuresStack)
        
        let features = [
            ("checkmark.circle.fill", "Unlimited clipboard history"),
            ("pin.fill", "Pin important items"),
            ("magnifyingglass", "Smart search"),
            ("photo", "Support for images, files, and rich text"),
            ("bolt.fill", "Lightning-fast access with shortcuts"),
            ("arrow.clockwise", "One-time payment, yours forever")
        ]
        
        for (icon, text) in features {
            let featureView = createFeatureRow(icon: icon, text: text)
            featuresStack.addArrangedSubview(featureView)
        }
        
        // Price label
        priceLabel.stringValue = "Loading..."
        priceLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        priceLabel.alignment = .center
        priceLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(priceLabel)
        
        // Purchase button
        purchaseButton.title = "Purchase"
        purchaseButton.bezelStyle = .rounded
        purchaseButton.controlSize = .large
        purchaseButton.target = self
        purchaseButton.action = #selector(purchaseButtonClicked)
        purchaseButton.translatesAutoresizingMaskIntoConstraints = false
        purchaseButton.contentTintColor = .controlAccentColor
        if #available(macOS 11.0, *) {
            purchaseButton.hasDestructiveAction = false
        }
        contentView.addSubview(purchaseButton)
        
        // Restore button
        restoreButton.title = "Restore Purchases"
        restoreButton.bezelStyle = .rounded
        restoreButton.controlSize = .regular
        restoreButton.target = self
        restoreButton.action = #selector(restoreButtonClicked)
        restoreButton.translatesAutoresizingMaskIntoConstraints = false
        restoreButton.contentTintColor = .secondaryLabelColor
        contentView.addSubview(restoreButton)
        
        // Loading indicator
        loadingIndicator.style = .spinning
        loadingIndicator.controlSize = .regular
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.isHidden = true
        contentView.addSubview(loadingIndicator)
        
        // Layout
        let contentWidth: CGFloat = 400
        
        NSLayoutConstraint.activate([
            // Scroll view
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            // Content view
            contentView.widthAnchor.constraint(equalToConstant: contentWidth + 80),
            contentView.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 40),
            contentView.bottomAnchor.constraint(greaterThanOrEqualTo: scrollView.bottomAnchor, constant: -40),
            
            // Icon
            iconImageView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            iconImageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 80),
            iconImageView.heightAnchor.constraint(equalToConstant: 80),
            
            // Title
            titleLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            titleLabel.topAnchor.constraint(equalTo: iconImageView.bottomAnchor, constant: 24),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 40),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -40),
            
            // Subtitle
            subtitleLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            subtitleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 40),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -40),
            
            // Features
            featuresStack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            featuresStack.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 40),
            featuresStack.widthAnchor.constraint(equalToConstant: contentWidth),
            
            // Price
            priceLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            priceLabel.topAnchor.constraint(equalTo: featuresStack.bottomAnchor, constant: 40),
            
            // Purchase button
            purchaseButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            purchaseButton.topAnchor.constraint(equalTo: priceLabel.bottomAnchor, constant: 16),
            purchaseButton.widthAnchor.constraint(equalToConstant: 200),
            purchaseButton.heightAnchor.constraint(equalToConstant: 44),
            
            // Restore button
            restoreButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            restoreButton.topAnchor.constraint(equalTo: purchaseButton.bottomAnchor, constant: 16),
            restoreButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
            
            // Loading indicator
            loadingIndicator.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: purchaseButton.centerYAnchor)
        ])
    }
    
    private func createFeatureRow(icon: String, text: String) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        
        let iconView = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: text) ?? NSImage())
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentTintColor = .controlAccentColor
        iconView.imageScaling = .scaleProportionallyDown
        container.addSubview(iconView)
        
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            iconView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),
            
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        return container
    }
    
    // MARK: - Product Loading
    
    private func loadProducts() {
        if #available(macOS 12.0, *) {
            Task { @MainActor in
                do {
                    _ = try await StoreManager.shared.fetchProducts()
                    updatePriceLabel()
                } catch {
                    showError(message: "Failed to load price: \(error.localizedDescription)")
                }
            }
        } else {
            priceLabel.stringValue = "€6.00"
            purchaseButton.title = "Purchase for €6.00"
        }
    }
    
    private func updatePriceLabel() {
        if #available(macOS 12.0, *) {
            if let price = StoreManager.shared.getFormattedPrice() {
                priceLabel.stringValue = "\(price)"
                purchaseButton.title = "Purchase for \(price)"
            } else {
                priceLabel.stringValue = "€6.00"
                purchaseButton.title = "Purchase"
            }
        }
    }
    
    // MARK: - Actions
    
    @objc private func purchaseButtonClicked() {
        guard !isProcessing else { return }
        
        guard #available(macOS 12.0, *) else {
            showError(message: "Purchases require macOS 12 or later")
            return
        }
        
        isProcessing = true
        showLoading(true)
        
        Task { @MainActor in
            do {
                _ = try await StoreManager.shared.purchaseLifetime()
                handlePurchaseSuccess()
            } catch let error as StoreError where error == .purchaseCancelled {
                // User cancelled, don't show error
            } catch {
                showError(message: "Purchase failed: \(error.localizedDescription)")
            }
            isProcessing = false
            showLoading(false)
        }
    }
    
    @objc private func restoreButtonClicked() {
        guard !isProcessing else { return }
        
        guard #available(macOS 12.0, *) else {
            showError(message: "Restore requires macOS 12 or later")
            return
        }
        
        isProcessing = true
        showLoading(true)
        
        Task { @MainActor in
            do {
                let restored = try await StoreManager.shared.restorePurchases()
                if restored {
                    handlePurchaseSuccess()
                } else {
                    showError(message: "No purchases found to restore")
                }
            } catch {
                showError(message: "Restore failed: \(error.localizedDescription)")
            }
            isProcessing = false
            showLoading(false)
        }
    }
    
    @objc private func handlePurchaseCompleted() {
        Task { @MainActor in
            handlePurchaseSuccess()
        }
    }
    
    private func handlePurchaseSuccess() {
        Logger.log("Purchase successful, closing paywall", category: Logger.general)
        TrialManager.shared.markAsPurchased()
        view.window?.close()
        
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            let alert = NSAlert()
            alert.messageText = "Welcome to ClipShelf!"
            alert.informativeText = "Thank you for your purchase. Enjoy unlimited clipboard management."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Start Using")
            alert.runModal()
        }
    }
    
    // MARK: - UI Helpers
    
    private func showLoading(_ show: Bool) {
        if show {
            loadingIndicator.isHidden = false
            loadingIndicator.startAnimation(nil)
            purchaseButton.isHidden = true
            restoreButton.isEnabled = false
        } else {
            loadingIndicator.isHidden = true
            loadingIndicator.stopAnimation(nil)
            purchaseButton.isHidden = false
            restoreButton.isEnabled = true
        }
    }
    
    private func showError(message: String) {
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
