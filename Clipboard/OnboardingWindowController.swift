import Cocoa

class OnboardingWindowController: NSWindowController {
    private let stackView = NSStackView()
    private var currentPage = 0
    private let pages: [(image: String, title: String, description: String, detail: String?)] = [
        (
            image: "sparkles",
            title: "Welcome to Clipboard",
            description: "Your clipboard, supercharged.",
            detail: "Never lose a copied item again. Access your entire clipboard history instantly."
        ),
        (
            image: "command.square",
            title: "Quick Access",
            description: "Press ⌘ ⇧ V to open your clipboard history.",
            detail: "Works from any app, anywhere. Your clipboard is always just a shortcut away."
        ),
        (
            image: "arrow.up.arrow.down.square",
            title: "Keyboard Navigation",
            description: "Navigate with ↑↓ and copy with Space.",
            detail: "Use arrow keys to move through items, then press Space to copy. It's that simple."
        ),
        (
            image: "magnifyingglass",
            title: "Lightning-Fast Search",
            description: "Find anything instantly.",
            detail: "Press ⌘F to search through your clipboard history. Works as fast as you type."
        )
    ]
    
    private var dotViews: [NSView] = []
    private let contentView = NSView()
    private let nextButton = NSButton(title: "Continue", target: nil, action: nil)
    private let skipButton = NSButton(title: "Skip", target: nil, action: nil)
    
    override init(window: NSWindow?) {
        let onboardingWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        super.init(window: onboardingWindow)
        
        setupWindow()
        setupUI()
        showPage(0)
        
        // Set accessibility
        onboardingWindow.setAccessibilityRole(.window)
        onboardingWindow.setAccessibilityLabel("Welcome to Clipboard")
        onboardingWindow.setAccessibilityHelp("Learn about the key features of Clipboard")
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupWindow() {
        guard let window = window else { return }
        
        window.title = "Welcome to Clipboard"
        window.titlebarAppearsTransparent = true
        window.center()
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.isOpaque = true
        
        // Make window appear above others during onboarding
        window.level = .floating
        
        if #available(macOS 11.0, *) {
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
        }
        
        LiquidGlass.applyTo(window: window)
    }
    
    private func setupUI() {
        guard let hostView = LiquidGlass.contentHost(in: window?.contentView) else { return }
        
        // Main container with better padding
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        hostView.addSubview(containerView)
        
        // Content view for pages
        contentView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(contentView)
        
        // Modern page indicator using dots (more Apple-like)
        let dotContainer = NSStackView()
        dotContainer.orientation = .horizontal
        dotContainer.spacing = 8
        dotContainer.alignment = .centerY
        dotContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(dotContainer)
        
        // Create dots for each page
        for i in 0..<pages.count {
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 4
            dot.layer?.backgroundColor = (i == 0 ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false
            dotContainer.addArrangedSubview(dot)
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 8),
                dot.heightAnchor.constraint(equalToConstant: 8)
            ])
        }
        
        // Button container with better spacing
        let buttonContainer = NSStackView()
        buttonContainer.translatesAutoresizingMaskIntoConstraints = false
        buttonContainer.orientation = .horizontal
        buttonContainer.spacing = 12
        buttonContainer.alignment = .centerY
        containerView.addSubview(buttonContainer)
        
        // Skip button - modern text button style
        skipButton.bezelStyle = .recessed
        skipButton.isBordered = false
        skipButton.target = self
        skipButton.action = #selector(finishOnboarding)
        skipButton.attributedTitle = NSAttributedString(
            string: "Skip",
            attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 14)
            ]
        )
        buttonContainer.addArrangedSubview(skipButton)
        
        // Next button - modern primary button
        nextButton.bezelStyle = .rounded
        nextButton.isBordered = true
        nextButton.target = self
        nextButton.action = #selector(nextPage)
        nextButton.keyEquivalent = "\r"
        nextButton.setButtonType(.momentaryPushIn)
        nextButton.font = .systemFont(ofSize: 14, weight: .medium)
        buttonContainer.addArrangedSubview(nextButton)
        
        // Set accessibility
        skipButton.setAccessibilityRole(.button)
        skipButton.setAccessibilityLabel("Skip onboarding")
        nextButton.setAccessibilityRole(.button)
        nextButton.setAccessibilityLabel("Continue")
        dotContainer.setAccessibilityRole(.group)
        dotContainer.setAccessibilityLabel("Onboarding progress")
        
        // Layout constraints with better spacing - ensure content doesn't overlap with dots
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: hostView.topAnchor, constant: 32),
            containerView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor, constant: 48),
            containerView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor, constant: -48),
            containerView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor, constant: -32),
            
            contentView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 60),
            contentView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            contentView.bottomAnchor.constraint(lessThanOrEqualTo: dotContainer.topAnchor, constant: -64), // Ensure spacing from dots
            
            dotContainer.topAnchor.constraint(greaterThanOrEqualTo: contentView.bottomAnchor, constant: 64), // Minimum spacing
            dotContainer.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            
            buttonContainer.topAnchor.constraint(equalTo: dotContainer.bottomAnchor, constant: 40),
            buttonContainer.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            buttonContainer.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -32)
        ])
    }
    
    private func showPage(_ index: Int) {
        // Clear existing content
        contentView.subviews.forEach { $0.removeFromSuperview() }
        
        let page = pages[index]
        currentPage = index
        
        // Stack view for content with better spacing
        let pageStack = NSStackView()
        pageStack.orientation = .vertical
        pageStack.alignment = .centerX
        pageStack.spacing = 32
        pageStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pageStack)
        
        // Image container with modern styling
        let imageContainer = NSView()
        imageContainer.wantsLayer = true
        imageContainer.layer?.cornerRadius = 40
        imageContainer.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        imageContainer.translatesAutoresizingMaskIntoConstraints = false
        pageStack.addArrangedSubview(imageContainer)
        
        // Image with better sizing
        if let image = NSImage(systemSymbolName: page.image, accessibilityDescription: page.title) {
            let imageView = NSImageView(image: image)
            imageView.contentTintColor = .controlAccentColor
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageContainer.addSubview(imageView)
            
            imageView.setAccessibilityRole(.image)
            imageView.setAccessibilityLabel(page.title)
            
            NSLayoutConstraint.activate([
                imageContainer.widthAnchor.constraint(equalToConstant: 140),
                imageContainer.heightAnchor.constraint(equalToConstant: 140),
                imageView.centerXAnchor.constraint(equalTo: imageContainer.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: imageContainer.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 72),
                imageView.heightAnchor.constraint(equalToConstant: 72)
            ])
        }
        
        // Title with better typography
        let titleLabel = NSTextField(labelWithString: page.title)
        titleLabel.font = .systemFont(ofSize: 32, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        pageStack.addArrangedSubview(titleLabel)
        titleLabel.setAccessibilityRole(.staticText)
        titleLabel.setAccessibilityLabel("Page title")
        
        // Description with better styling
        let descriptionLabel = NSTextField(labelWithString: page.description)
        descriptionLabel.font = .systemFont(ofSize: 18, weight: .medium)
        descriptionLabel.textColor = .labelColor
        descriptionLabel.alignment = .center
        descriptionLabel.preferredMaxLayoutWidth = 520
        descriptionLabel.lineBreakMode = .byWordWrapping
        pageStack.addArrangedSubview(descriptionLabel)
        descriptionLabel.setAccessibilityRole(.staticText)
        descriptionLabel.setAccessibilityLabel("Page description")
        
        // Detail text if available
        if let detail = page.detail {
            let detailLabel = NSTextField(wrappingLabelWithString: detail)
            detailLabel.font = .systemFont(ofSize: 15)
            detailLabel.textColor = .secondaryLabelColor
            detailLabel.alignment = .center
            detailLabel.preferredMaxLayoutWidth = 480
            detailLabel.lineBreakMode = .byWordWrapping
            pageStack.addArrangedSubview(detailLabel)
            detailLabel.setAccessibilityRole(.staticText)
            detailLabel.setAccessibilityLabel("Page detail")
        }
        
        // Update page indicator dots
        updatePageIndicator(index)
        
        // Update button
        nextButton.title = index == pages.count - 1 ? "Get Started" : "Continue"
        
        // Layout with better centering and height constraints
        let centerYConstraint = pageStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: -10)
        centerYConstraint.priority = .defaultLow
        
        NSLayoutConstraint.activate([
            pageStack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            pageStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor),
            pageStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
            pageStack.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 24),
            pageStack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -24),
            centerYConstraint
        ])
        
        // Smooth fade-in animation
        pageStack.alphaValue = 0
        pageStack.layer?.setAffineTransform(CGAffineTransform(translationX: 0, y: 10))
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            pageStack.animator().alphaValue = 1.0
            pageStack.layer?.setAffineTransform(CGAffineTransform.identity)
        })
    }
    
    private func updatePageIndicator(_ currentIndex: Int) {
        // Find dot container in view hierarchy
        guard let containerView = contentView.superview else { return }
        for subview in containerView.subviews {
            if let dotContainer = subview as? NSStackView, dotContainer.arrangedSubviews.count == pages.count {
                for (index, dot) in dotContainer.arrangedSubviews.enumerated() {
                    let isActive = index == currentIndex
                    dot.layer?.backgroundColor = (isActive ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).cgColor
                    
                    // Animate dot size for active state
                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.2
                        context.allowsImplicitAnimation = true
                        if isActive {
                            dot.layer?.setAffineTransform(CGAffineTransform(scaleX: 1.25, y: 1.25))
                        } else {
                            dot.layer?.setAffineTransform(CGAffineTransform.identity)
                        }
                    })
                }
                break
            }
        }
    }
    
    @objc private func nextPage() {
        if currentPage < pages.count - 1 {
            currentPage += 1
            // Animate page transition
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                showPage(currentPage)
            })
        } else {
            finishOnboarding()
        }
    }
    
    @objc private func finishOnboarding() {
        Logger.log("Finishing onboarding", category: Logger.ui)
        UserDefaults.standard.hasCompletedOnboarding = true
        close()
        NotificationCenter.default.post(name: .onboardingCompleted, object: nil)
    }
}

// Notification for onboarding completion
extension Notification.Name {
    static let onboardingCompleted = Notification.Name("onboardingCompleted")
} 