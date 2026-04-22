import Cocoa

class OnboardingWindowController: NSWindowController {
    private let contentView = NSView()
    private let nextButton = NSButton(title: "Continue", target: nil, action: nil)
    private let skipButton = NSButton(title: "Skip Tutorial", target: nil, action: nil)
    private let recordShortcutButton = NSButton()
    
    private var currentStep = 0
    private var selectedShortcut = UserDefaults.standard.appShortcut
    private var copiedItemsCount = 0
    private var hasOpenedClipboard = false
    private var hasNavigated = false
    private var hasCopiedWithKeyboard = false
    private var shortcutKeyMonitor: Any?
    private var isRecordingShortcut = false
    private var isTransitioningAfterStepCompletion = false
    
    private let steps: [(type: StepType, title: String, description: String)] = [
        (.welcome, "Welcome to ClipShelf!", "Your clipboard history, supercharged"),
        (.shortcutSelection, "Choose Your Shortcut", "Pick the keyboard shortcut to open ClipShelf"),
        (.copyItems, "Let's Practice", "Copy 2 items from anywhere (text, images, etc.)"),
        (.openApp, "Open ClipShelf", "Press your shortcut to see your clipboard history"),
        (.navigate, "Navigate & Close", "Use arrows to navigate. Click outside to close."),
        (.copyWithKeyboard, "Copy an Item", "Press Space to copy the selected item"),
        (.complete, "You're All Set!", "You're now a ClipShelf pro")
    ]
    
    enum StepType {
        case welcome
        case shortcutSelection
        case copyItems
        case openApp
        case navigate
        case copyWithKeyboard
        case complete
    }
    
    private var dotViews: [NSView] = []
    
    override init(window: NSWindow?) {
        let onboardingWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 550),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        super.init(window: onboardingWindow)
        
        setupWindow()
        setupUI()
        setupObservers()
        showStep(0)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupWindow() {
        guard let window = window else { return }
        
        window.title = "Welcome to ClipShelf"
        window.titlebarAppearsTransparent = true
        window.center()
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.isOpaque = true
        window.level = .floating
        
        if #available(macOS 11.0, *) {
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
        }
        
        LiquidGlass.applyTo(window: window)
    }
    
    private func setupUI() {
        guard let hostView = LiquidGlass.contentHost(in: window?.contentView) else { return }
        
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        hostView.addSubview(containerView)
        
        contentView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(contentView)
        
        // Progress dots
        let dotContainer = NSStackView()
        dotContainer.orientation = .horizontal
        dotContainer.spacing = 8
        dotContainer.alignment = .centerY
        dotContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(dotContainer)
        
        for i in 0..<steps.count {
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 4
            dot.layer?.backgroundColor = (i == 0 ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false
            dotContainer.addArrangedSubview(dot)
            dotViews.append(dot)
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 8),
                dot.heightAnchor.constraint(equalToConstant: 8)
            ])
        }
        
        // Button container
        let buttonContainer = NSStackView()
        buttonContainer.translatesAutoresizingMaskIntoConstraints = false
        buttonContainer.orientation = .horizontal
        buttonContainer.spacing = 12
        buttonContainer.alignment = .centerY
        containerView.addSubview(buttonContainer)
        
        skipButton.bezelStyle = .recessed
        skipButton.isBordered = false
        skipButton.target = self
        skipButton.action = #selector(finishOnboarding)
        skipButton.attributedTitle = NSAttributedString(
            string: "Skip Tutorial",
            attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 14)
            ]
        )
        buttonContainer.addArrangedSubview(skipButton)
        
        nextButton.bezelStyle = .rounded
        nextButton.target = self
        nextButton.action = #selector(nextStep)
        nextButton.keyEquivalent = "\r"
        nextButton.font = .systemFont(ofSize: 14, weight: .medium)
        buttonContainer.addArrangedSubview(nextButton)
        
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: hostView.topAnchor, constant: 32),
            containerView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor, constant: 48),
            containerView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor, constant: -48),
            containerView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor, constant: -32),
            
            contentView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 40),
            contentView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            contentView.bottomAnchor.constraint(lessThanOrEqualTo: dotContainer.topAnchor, constant: -40),
            
            dotContainer.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            
            buttonContainer.topAnchor.constraint(equalTo: dotContainer.bottomAnchor, constant: 32),
            buttonContainer.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            buttonContainer.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -24)
        ])
    }
    
    private func setupObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardHistoryDidChange),
            name: .clipboardHistoryDidChange,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardWindowOpened),
            name: .toggleClipboardHistory,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardDidNavigate),
            name: .onboardingDidNavigateClipboard,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardDidCopyWithKeyboard),
            name: .onboardingDidCopyWithKeyboard,
            object: nil
        )
    }
    
    @objc private func clipboardHistoryDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.currentStep == 2 { // Copy items step
                guard self.copiedItemsCount < 2 else { return }
                self.copiedItemsCount = min(self.copiedItemsCount + 1, 2)
                self.showStep(self.currentStep) // Refresh to update count
                if self.copiedItemsCount >= 2 {
                    self.animateStepCompletionAndAdvance(expectedStep: 2)
                }
            }
        }
    }
    
    @objc private func clipboardWindowOpened() {
        handleStepEvent(step: 3, flag: \.hasOpenedClipboard, shouldRefreshCurrentStep: false, shouldAnimateCompletion: false, shouldAutoAdvance: true)
    }

    @objc private func clipboardDidNavigate() {
        handleStepEvent(step: 4, flag: \.hasNavigated, shouldRefreshCurrentStep: true, shouldAnimateCompletion: true, shouldAutoAdvance: false)
    }

    @objc private func clipboardDidCopyWithKeyboard() {
        handleStepEvent(step: 5, flag: \.hasCopiedWithKeyboard, shouldRefreshCurrentStep: true, shouldAnimateCompletion: true, shouldAutoAdvance: false)
    }

    private func handleStepEvent(
        step: Int,
        flag: ReferenceWritableKeyPath<OnboardingWindowController, Bool>,
        shouldRefreshCurrentStep: Bool,
        shouldAnimateCompletion: Bool,
        shouldAutoAdvance: Bool
    ) {
        guard currentStep == step else { return }
        guard !self[keyPath: flag] else { return }

        self[keyPath: flag] = true

        if shouldRefreshCurrentStep {
            showStep(step)
        }

        if shouldAnimateCompletion {
            animateStepCompletionAndAdvance(expectedStep: step)
            return
        }

        if shouldAutoAdvance {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.autoAdvanceToNext()
            }
        }
    }

    private func animateStepCompletionAndAdvance(expectedStep: Int) {
        guard !isTransitioningAfterStepCompletion else { return }
        isTransitioningAfterStepCompletion = true

        // Quick micro-interaction to communicate success before transitioning.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            contentView.animator().alphaValue = 0.92
        } completionHandler: { [weak self] in
            guard let self = self else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.contentView.animator().alphaValue = 1.0
            }, completionHandler: {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self = self else { return }
                    guard self.currentStep == expectedStep else {
                        self.isTransitioningAfterStepCompletion = false
                        return
                    }
                    self.isTransitioningAfterStepCompletion = false
                    self.autoAdvanceToNext()
                }
            })
        }
    }
    
    private func showStep(_ index: Int) {
        // Ensure we're on main thread with proper QoS
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.showStep(index)
            }
            return
        }
        
        contentView.subviews.forEach { $0.removeFromSuperview() }
        
        let step = steps[index]
        currentStep = index

        if step.type != .shortcutSelection && isRecordingShortcut {
            stopShortcutRecording()
        }
        
        let pageStack = NSStackView()
        pageStack.orientation = .vertical
        pageStack.alignment = .centerX
        pageStack.spacing = 24
        pageStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pageStack)
        
        switch step.type {
        case .welcome:
            createWelcomeStep(in: pageStack, step: step)
        case .shortcutSelection:
            createShortcutSelectionStep(in: pageStack, step: step)
        case .copyItems:
            createCopyItemsStep(in: pageStack, step: step)
        case .openApp:
            createOpenAppStep(in: pageStack, step: step)
        case .navigate:
            createNavigateStep(in: pageStack, step: step)
        case .copyWithKeyboard:
            createCopyWithKeyboardStep(in: pageStack, step: step)
        case .complete:
            createCompleteStep(in: pageStack, step: step)
        }
        
        updateProgressDots(index)
        updateNextButton()
        
        let centerYConstraint = pageStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        centerYConstraint.priority = .defaultLow
        
        NSLayoutConstraint.activate([
            pageStack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            pageStack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor),
            pageStack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
            pageStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            pageStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            centerYConstraint
        ])
        
        // Animate
        pageStack.alphaValue = 0
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            pageStack.animator().alphaValue = 1.0
        })
    }
    
    private func createWelcomeStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("sparkles", size: 100, to: stack)
        addTitle(step.title, to: stack)
        addDescription(step.description, to: stack)
        addDetail("Never lose a copied item again. Access your entire clipboard history instantly.", to: stack)
    }
    
    private func createShortcutSelectionStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("command.square", size: 80, to: stack)
        addTitle(step.title, to: stack)
        addDescription(step.description, to: stack)
        
        let label = NSTextField(labelWithString: "Choose the shortcut that feels right:")
        label.font = .systemFont(ofSize: 14)
        label.textColor = .secondaryLabelColor
        stack.addArrangedSubview(label)
        
        // Preset shortcuts
        let buttonStack = NSStackView()
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 16
        buttonStack.distribution = .fillEqually
        
        let shortcuts = KeyboardShortcut.presetShortcuts
        for shortcut in shortcuts {
            let isSelected = (shortcut == selectedShortcut)
            
            // Container for button with custom styling
            let buttonContainer = NSView()
            buttonContainer.wantsLayer = true
            buttonContainer.layer?.cornerRadius = 12
            buttonContainer.layer?.borderWidth = isSelected ? 3 : 1
            buttonContainer.layer?.borderColor = isSelected ? NSColor.controlAccentColor.cgColor : NSColor.separatorColor.cgColor
            buttonContainer.layer?.backgroundColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor : NSColor.controlBackgroundColor.cgColor
            buttonContainer.translatesAutoresizingMaskIntoConstraints = false
            
            let button = NSButton()
            button.title = shortcut
            button.bezelStyle = .shadowlessSquare
            button.isBordered = false
            button.font = .systemFont(ofSize: 20, weight: .semibold)
            button.contentTintColor = isSelected ? .controlAccentColor : .labelColor
            button.target = self
            button.action = #selector(selectShortcut(_:))
            button.tag = shortcuts.firstIndex(of: shortcut) ?? 0
            button.translatesAutoresizingMaskIntoConstraints = false
            buttonContainer.addSubview(button)
            
            // Checkmark for selected button
            if isSelected {
                if let checkImage = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Selected") {
                    let checkmark = NSImageView(image: checkImage)
                    checkmark.contentTintColor = .controlAccentColor
                    checkmark.translatesAutoresizingMaskIntoConstraints = false
                    buttonContainer.addSubview(checkmark)
                    
                    NSLayoutConstraint.activate([
                        checkmark.trailingAnchor.constraint(equalTo: buttonContainer.trailingAnchor, constant: -12),
                        checkmark.topAnchor.constraint(equalTo: buttonContainer.topAnchor, constant: 8),
                        checkmark.widthAnchor.constraint(equalToConstant: 20),
                        checkmark.heightAnchor.constraint(equalToConstant: 20)
                    ])
                }
            }
            
            NSLayoutConstraint.activate([
                buttonContainer.heightAnchor.constraint(equalToConstant: 60),
                button.centerXAnchor.constraint(equalTo: buttonContainer.centerXAnchor),
                button.centerYAnchor.constraint(equalTo: buttonContainer.centerYAnchor),
                button.leadingAnchor.constraint(equalTo: buttonContainer.leadingAnchor, constant: 8),
                button.trailingAnchor.constraint(equalTo: buttonContainer.trailingAnchor, constant: -8)
            ])
            
            buttonStack.addArrangedSubview(buttonContainer)
        }
        
        stack.addArrangedSubview(buttonStack)
        buttonStack.widthAnchor.constraint(equalToConstant: 550).isActive = true

        let customLabel = NSTextField(labelWithString: "Or record your own:")
        customLabel.font = .systemFont(ofSize: 13)
        customLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(customLabel)

        recordShortcutButton.title = isRecordingShortcut ? "Press your shortcut..." : "Record Custom Shortcut"
        recordShortcutButton.bezelStyle = .rounded
        recordShortcutButton.target = self
        recordShortcutButton.action = #selector(toggleShortcutRecording)
        stack.addArrangedSubview(recordShortcutButton)
        
        // Selected shortcut confirmation
        let confirmLabel = NSTextField(labelWithString: "Selected: \(selectedShortcut)")
        confirmLabel.font = .systemFont(ofSize: 14, weight: .medium)
        confirmLabel.textColor = .controlAccentColor
        confirmLabel.alignment = .center
        stack.addArrangedSubview(confirmLabel)
    }
    
    private func createCopyItemsStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("doc.on.doc", size: 80, to: stack)
        addTitle(step.title, to: stack)
        addDescription(step.description, to: stack)

        let progressCard = NSView()
        progressCard.wantsLayer = true
        progressCard.layer?.cornerRadius = 14
        progressCard.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.8).cgColor
        progressCard.layer?.borderWidth = 1
        progressCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.7).cgColor
        progressCard.translatesAutoresizingMaskIntoConstraints = false

        let cardStack = NSStackView()
        cardStack.orientation = .vertical
        cardStack.spacing = 10
        cardStack.alignment = .centerX
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        progressCard.addSubview(cardStack)

        let progressPill = NSView()
        progressPill.wantsLayer = true
        progressPill.layer?.cornerRadius = 12
        progressPill.layer?.backgroundColor = copiedItemsCount >= 2
            ? NSColor.systemGreen.withAlphaComponent(0.16).cgColor
            : NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
        progressPill.translatesAutoresizingMaskIntoConstraints = false

        let progressLabel = NSTextField(labelWithString: "Items copied: \(copiedItemsCount) / 2")
        progressLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        progressLabel.textColor = copiedItemsCount >= 2 ? .systemGreen : .controlAccentColor
        progressLabel.alignment = .center
        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        progressPill.addSubview(progressLabel)
        cardStack.addArrangedSubview(progressPill)

        if copiedItemsCount >= 2 {
            let successLabel = NSTextField(labelWithString: "Perfect. You're ready for the next step.")
            successLabel.font = .systemFont(ofSize: 13, weight: .medium)
            successLabel.textColor = .secondaryLabelColor
            successLabel.alignment = .center
            cardStack.addArrangedSubview(successLabel)
        } else {
            let hintLabel = NSTextField(wrappingLabelWithString: "Try this: highlight the sample text below and press ⌘C")
            hintLabel.font = .systemFont(ofSize: 12)
            hintLabel.textColor = .tertiaryLabelColor
            hintLabel.alignment = .center
            hintLabel.preferredMaxLayoutWidth = 360
            cardStack.addArrangedSubview(hintLabel)

            let sampleContainer = NSView()
            sampleContainer.wantsLayer = true
            sampleContainer.layer?.cornerRadius = 10
            sampleContainer.layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.75).cgColor
            sampleContainer.layer?.borderWidth = 1
            sampleContainer.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
            sampleContainer.translatesAutoresizingMaskIntoConstraints = false

            let sampleTextView = NSTextView()
            sampleTextView.isEditable = false
            sampleTextView.isSelectable = true
            sampleTextView.drawsBackground = false
            sampleTextView.textContainerInset = NSSize(width: 8, height: 6)
            sampleTextView.alignment = .center
            sampleTextView.font = .systemFont(ofSize: 12)
            sampleTextView.textColor = .labelColor
            sampleTextView.string = "ClipShelf sample text: copy me once.\nThen copy any other text to reach 2 / 2."
            sampleTextView.isVerticallyResizable = false
            sampleTextView.isHorizontallyResizable = false
            sampleTextView.translatesAutoresizingMaskIntoConstraints = false
            sampleTextView.textContainer?.lineFragmentPadding = 0
            sampleTextView.textContainer?.widthTracksTextView = true
            sampleTextView.textContainer?.heightTracksTextView = true

            sampleContainer.addSubview(sampleTextView)
            cardStack.addArrangedSubview(sampleContainer)

            NSLayoutConstraint.activate([
                sampleContainer.widthAnchor.constraint(equalToConstant: 360),
                sampleContainer.heightAnchor.constraint(equalToConstant: 60),
                sampleTextView.topAnchor.constraint(equalTo: sampleContainer.topAnchor, constant: 2),
                sampleTextView.leadingAnchor.constraint(equalTo: sampleContainer.leadingAnchor, constant: 6),
                sampleTextView.trailingAnchor.constraint(equalTo: sampleContainer.trailingAnchor, constant: -6),
                sampleTextView.bottomAnchor.constraint(equalTo: sampleContainer.bottomAnchor, constant: -2)
            ])
        }

        stack.addArrangedSubview(progressCard)

        NSLayoutConstraint.activate([
            progressCard.widthAnchor.constraint(equalToConstant: 420),
            cardStack.topAnchor.constraint(equalTo: progressCard.topAnchor, constant: 16),
            cardStack.leadingAnchor.constraint(equalTo: progressCard.leadingAnchor, constant: 16),
            cardStack.trailingAnchor.constraint(equalTo: progressCard.trailingAnchor, constant: -16),
            cardStack.bottomAnchor.constraint(equalTo: progressCard.bottomAnchor, constant: -16),
            progressPill.widthAnchor.constraint(equalToConstant: 210),
            progressPill.heightAnchor.constraint(equalToConstant: 40),
            progressLabel.centerXAnchor.constraint(equalTo: progressPill.centerXAnchor),
            progressLabel.centerYAnchor.constraint(equalTo: progressPill.centerYAnchor)
        ])
    }
    
    private func createOpenAppStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("keyboard", size: 80, to: stack)
        addTitle(step.title, to: stack)
        addDescription("Press \(selectedShortcut) to open your clipboard", to: stack)
        
        // Big animated shortcut display
        let shortcutBox = NSView()
        shortcutBox.wantsLayer = true
        shortcutBox.layer?.cornerRadius = 16
        shortcutBox.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        shortcutBox.layer?.borderWidth = 2
        shortcutBox.layer?.borderColor = NSColor.controlAccentColor.cgColor
        shortcutBox.translatesAutoresizingMaskIntoConstraints = false
        
        let shortcutLabel = NSTextField(labelWithString: selectedShortcut)
        shortcutLabel.font = .systemFont(ofSize: 36, weight: .bold)
        shortcutLabel.textColor = .controlAccentColor
        shortcutLabel.alignment = .center
        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutBox.addSubview(shortcutLabel)
        
        stack.addArrangedSubview(shortcutBox)
        
        NSLayoutConstraint.activate([
            shortcutBox.widthAnchor.constraint(equalToConstant: 200),
            shortcutBox.heightAnchor.constraint(equalToConstant: 80),
            shortcutLabel.centerXAnchor.constraint(equalTo: shortcutBox.centerXAnchor),
            shortcutLabel.centerYAnchor.constraint(equalTo: shortcutBox.centerYAnchor)
        ])
        
        // Pulse animation
        let animation = CABasicAnimation(keyPath: "transform.scale")
        animation.fromValue = 1.0
        animation.toValue = 1.05
        animation.duration = 0.8
        animation.autoreverses = true
        animation.repeatCount = .infinity
        shortcutBox.layer?.add(animation, forKey: "pulse")
        
        if hasOpenedClipboard {
            let checkmark = createCheckmark()
            stack.addArrangedSubview(checkmark)
            
            let tipLabel = NSTextField(wrappingLabelWithString: "Great! You can click outside to close it anytime.")
            tipLabel.font = .systemFont(ofSize: 13)
            tipLabel.textColor = .secondaryLabelColor
            tipLabel.alignment = .center
            stack.addArrangedSubview(tipLabel)
        }
    }
    
    private func createNavigateStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("arrow.up.arrow.down", size: 80, to: stack)
        addTitle(step.title, to: stack)
        addDescription("Use ↑ and ↓ arrow keys to select different items", to: stack)
        
        // Visual arrow keys
        let arrowStack = NSStackView()
        arrowStack.orientation = .vertical
        arrowStack.spacing = 8
        arrowStack.alignment = .centerX
        
        let upArrow = createKeyButton("↑")
        arrowStack.addArrangedSubview(upArrow)
        
        let downArrow = createKeyButton("↓")
        arrowStack.addArrangedSubview(downArrow)
        
        stack.addArrangedSubview(arrowStack)
        
        let hintLabel = NSTextField(labelWithString: "Try it now in your clipboard window!")
        hintLabel.font = .systemFont(ofSize: 14)
        hintLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hintLabel)

        let statusLabel = NSTextField(labelWithString: hasNavigated ? "Navigation detected. Nice work." : "Waiting for arrow-key navigation...")
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = hasNavigated ? .systemGreen : .tertiaryLabelColor
        stack.addArrangedSubview(statusLabel)
        
        // Add tip about closing
        let tipContainer = NSView()
        tipContainer.wantsLayer = true
        tipContainer.layer?.cornerRadius = 8
        tipContainer.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        tipContainer.translatesAutoresizingMaskIntoConstraints = false
        
        let tipLabel = NSTextField(wrappingLabelWithString: "💡 Click anywhere outside the clipboard window to close it. Press \(selectedShortcut) to open it again!")
        tipLabel.font = .systemFont(ofSize: 13, weight: .medium)
        tipLabel.textColor = .labelColor
        tipLabel.alignment = .center
        tipLabel.preferredMaxLayoutWidth = 400
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        tipContainer.addSubview(tipLabel)
        
        stack.addArrangedSubview(tipContainer)
        
        NSLayoutConstraint.activate([
            tipContainer.widthAnchor.constraint(equalToConstant: 450),
            tipLabel.topAnchor.constraint(equalTo: tipContainer.topAnchor, constant: 12),
            tipLabel.leadingAnchor.constraint(equalTo: tipContainer.leadingAnchor, constant: 16),
            tipLabel.trailingAnchor.constraint(equalTo: tipContainer.trailingAnchor, constant: -16),
            tipLabel.bottomAnchor.constraint(equalTo: tipContainer.bottomAnchor, constant: -12)
        ])
    }
    
    private func createCopyWithKeyboardStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("space", size: 80, to: stack)
        addTitle(step.title, to: stack)
        addDescription("Press Space to copy the selected item", to: stack)
        
        let spaceKey = createKeyButton("Space", width: 200)
        stack.addArrangedSubview(spaceKey)
        
        let hintLabel = NSTextField(labelWithString: "The window will close automatically after copying")
        hintLabel.font = .systemFont(ofSize: 14)
        hintLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hintLabel)

        let statusLabel = NSTextField(labelWithString: hasCopiedWithKeyboard ? "Keyboard copy detected. Perfect." : "Waiting for Space key copy...")
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = hasCopiedWithKeyboard ? .systemGreen : .tertiaryLabelColor
        stack.addArrangedSubview(statusLabel)
    }
    
    private func createCompleteStep(in stack: NSStackView, step: (type: StepType, title: String, description: String)) {
        addIcon("checkmark.circle.fill", size: 100, to: stack)
        addTitle(step.title, to: stack)
        addDescription("Everything is set up and ready for daily use.", to: stack)

        let premiumCard = NSView()
        premiumCard.wantsLayer = true
        premiumCard.layer?.cornerRadius = 14
        premiumCard.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        premiumCard.layer?.borderWidth = 1
        premiumCard.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        premiumCard.translatesAutoresizingMaskIntoConstraints = false

        let cardStack = NSStackView()
        cardStack.orientation = .vertical
        cardStack.spacing = 10
        cardStack.alignment = .leading
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        premiumCard.addSubview(cardStack)

        let readyLabel = NSTextField(labelWithString: "Your workflow is now fully configured")
        readyLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        readyLabel.textColor = .labelColor
        cardStack.addArrangedSubview(readyLabel)

        let shortcutLabel = NSTextField(labelWithString: "Open ClipShelf anytime with \(selectedShortcut)")
        shortcutLabel.font = .systemFont(ofSize: 13)
        shortcutLabel.textColor = .secondaryLabelColor
        cardStack.addArrangedSubview(shortcutLabel)

        let tipLines = [
            "Search faster with ⌘F",
            "Pin important snippets with P",
            "Edit entries with E",
            "Clean up items with Delete"
        ]

        for tip in tipLines {
            let tipLabel = NSTextField(labelWithString: "• \(tip)")
            tipLabel.font = .systemFont(ofSize: 12)
            tipLabel.textColor = .secondaryLabelColor
            cardStack.addArrangedSubview(tipLabel)
        }

        stack.addArrangedSubview(premiumCard)
        NSLayoutConstraint.activate([
            premiumCard.widthAnchor.constraint(equalToConstant: 500),
            cardStack.topAnchor.constraint(equalTo: premiumCard.topAnchor, constant: 14),
            cardStack.leadingAnchor.constraint(equalTo: premiumCard.leadingAnchor, constant: 16),
            cardStack.trailingAnchor.constraint(equalTo: premiumCard.trailingAnchor, constant: -16),
            cardStack.bottomAnchor.constraint(equalTo: premiumCard.bottomAnchor, constant: -14)
        ])
    }
    
    // MARK: - Helper Methods
    
    private func addIcon(_ name: String, size: CGFloat, to stack: NSStackView) {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = size / 2
        container.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
        container.translatesAutoresizingMaskIntoConstraints = false
        
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: name) {
            let imageView = NSImageView(image: image)
            imageView.contentTintColor = .controlAccentColor
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(imageView)
            
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: size * 0.5),
                imageView.heightAnchor.constraint(equalToConstant: size * 0.5)
            ])
        }
        
        stack.addArrangedSubview(container)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: size),
            container.heightAnchor.constraint(equalToConstant: size)
        ])
    }
    
    private func addTitle(_ text: String, to stack: NSStackView) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 28, weight: .bold)
        label.textColor = .labelColor
        label.alignment = .center
        stack.addArrangedSubview(label)
    }
    
    private func addDescription(_ text: String, to stack: NSStackView) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 16)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.preferredMaxLayoutWidth = 500
        label.lineBreakMode = .byWordWrapping
        stack.addArrangedSubview(label)
    }
    
    private func addDetail(_ text: String, to stack: NSStackView) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 14)
        label.textColor = .tertiaryLabelColor
        label.alignment = .center
        label.preferredMaxLayoutWidth = 450
        stack.addArrangedSubview(label)
    }
    
    private func createKeyButton(_ text: String, width: CGFloat = 60) -> NSView {
        let button = NSView()
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        button.layer?.borderWidth = 1
        button.layer?.borderColor = NSColor.separatorColor.cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 18, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(label)
        
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: width),
            button.heightAnchor.constraint(equalToConstant: 50),
            label.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor)
        ])
        
        return button
    }
    
    private func createCheckmark() -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 30
        container.layer?.backgroundColor = NSColor.systemGreen.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false
        
        if let image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Completed") {
            let imageView = NSImageView(image: image)
            imageView.contentTintColor = .white
            imageView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(imageView)
            
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 30),
                imageView.heightAnchor.constraint(equalToConstant: 30)
            ])
        }
        
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 60),
            container.heightAnchor.constraint(equalToConstant: 60)
        ])
        
        return container
    }
    
    private func updateProgressDots(_ currentIndex: Int) {
        for (index, dot) in dotViews.enumerated() {
            let isActive = index == currentIndex
            let isCompleted = index < currentIndex
            
            if isCompleted {
                dot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            } else if isActive {
                dot.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            } else {
                dot.layer?.backgroundColor = NSColor.tertiaryLabelColor.cgColor
            }
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                if isActive {
                    dot.layer?.setAffineTransform(CGAffineTransform(scaleX: 1.25, y: 1.25))
                } else {
                    dot.layer?.setAffineTransform(CGAffineTransform.identity)
                }
            })
        }
    }
    
    private func updateNextButton() {
        let step = steps[currentStep]
        
        switch step.type {
        case .welcome:
            nextButton.title = "Let's Start"
            nextButton.isEnabled = true
        case .shortcutSelection:
            nextButton.title = "Continue"
            nextButton.isEnabled = true
        case .copyItems:
            nextButton.title = copiedItemsCount >= 2 ? "Continue" : "Copy 2 items first"
            nextButton.isEnabled = copiedItemsCount >= 2
        case .openApp:
            nextButton.title = hasOpenedClipboard ? "Continue" : "Waiting for shortcut..."
            nextButton.isEnabled = hasOpenedClipboard
        case .navigate:
            nextButton.title = hasNavigated ? "Continue" : "Use arrow keys first"
            nextButton.isEnabled = hasNavigated
        case .copyWithKeyboard:
            nextButton.title = hasCopiedWithKeyboard ? "Continue" : "Press Space to continue"
            nextButton.isEnabled = hasCopiedWithKeyboard
        case .complete:
            nextButton.title = "Get Started"
            nextButton.isEnabled = true
            skipButton.isHidden = true
        }
    }
    
    @objc private func selectShortcut(_ sender: NSButton) {
        let shortcuts = KeyboardShortcut.presetShortcuts
        selectedShortcut = shortcuts[sender.tag]
        
        // Save the selected shortcut
        UserDefaults.standard.appShortcut = selectedShortcut
        
        Logger.log("User selected shortcut: \(selectedShortcut)", category: Logger.ui)
        
        // Re-register the hotkey immediately
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.reregisterHotKey()
        }
        
        // Visual feedback (deferred to avoid layout recursion)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.showStep(self.currentStep)
        }
    }

    @objc private func toggleShortcutRecording() {
        if isRecordingShortcut {
            stopShortcutRecording()
        } else {
            startShortcutRecording()
        }
    }

    private func startShortcutRecording() {
        stopShortcutRecording()
        isRecordingShortcut = true
        recordShortcutButton.title = "Press your shortcut..."

        shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }

            if let formattedShortcut = KeyboardShortcut.formatShortcut(from: event) {
                self.selectedShortcut = formattedShortcut
                UserDefaults.standard.appShortcut = formattedShortcut
                Logger.log("User recorded onboarding shortcut: \(formattedShortcut)", category: Logger.ui)

                if let appDelegate = NSApp.delegate as? AppDelegate {
                    appDelegate.reregisterHotKey()
                }
            } else {
                NSSound.beep()
            }

            self.stopShortcutRecording()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.showStep(self.currentStep)
            }
            return nil
        }
    }

    private func stopShortcutRecording() {
        isRecordingShortcut = false
        recordShortcutButton.title = "Record Custom Shortcut"

        if let monitor = shortcutKeyMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutKeyMonitor = nil
        }
    }
    
    @objc private func nextStep() {
        if currentStep < steps.count - 1 {
            currentStep += 1
            showStep(currentStep)
        } else {
            finishOnboarding()
        }
    }
    
    private func autoAdvanceToNext() {
        if currentStep < steps.count - 1 {
            nextStep()
        }
    }
    
    @objc private func finishOnboarding() {
        Logger.log("Finishing onboarding", category: Logger.ui)
        UserDefaults.standard.hasCompletedOnboarding = true
        stopShortcutRecording()
        
        // Ensure the selected shortcut is saved and applied
        UserDefaults.standard.appShortcut = selectedShortcut
        
        // Re-register hotkey one final time to ensure it's active
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.reregisterHotKey()
        }
        
        close()
        NotificationCenter.default.post(name: .onboardingCompleted, object: nil)
    }
    
    deinit {
        stopShortcutRecording()
        NotificationCenter.default.removeObserver(self)
    }
}
