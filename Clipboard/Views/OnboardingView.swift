import SwiftUI

@available(macOS 12.0, *)
struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case welcome, shortcutSelection, copyItems, openApp, navigate, copyWithKeyboard, complete
    }
    
    @State private var currentStep: Step = .welcome
    @State private var selectedShortcut = UserDefaults.standard.appShortcut
    @State private var copiedItemsCount = 0
    @State private var hasOpenedClipboard = false
    @State private var hasNavigated = false
    @State private var hasCopiedWithKeyboard = false
    @State private var isRecordingShortcut = false
    @State private var shortcutMonitor: Any?
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            
            stepContent
                .frame(maxWidth: .infinity)
                .animation(.easeInOut(duration: AppDesign.Animation.smooth), value: currentStep)
            
            Spacer()
            
            progressDots
                .padding(.bottom, AppDesign.Spacing.xxxl)
            
            buttons
                .padding(.bottom, AppDesign.Spacing.xxl)
        }
        .padding(.horizontal, 48)
        .frame(width: 700, height: 550)
        .onReceive(NotificationCenter.default.publisher(for: .clipboardHistoryDidChange)) { _ in
            guard currentStep == .copyItems, copiedItemsCount < 2 else { return }
            copiedItemsCount = min(copiedItemsCount + 1, 2)
            if copiedItemsCount >= 2 {
                advanceAfterDelay()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleClipboardHistory)) { _ in
            guard currentStep == .openApp, !hasOpenedClipboard else { return }
            hasOpenedClipboard = true
            advanceAfterDelay()
        }
        .onReceive(NotificationCenter.default.publisher(for: .onboardingDidNavigateClipboard)) { _ in
            guard currentStep == .navigate, !hasNavigated else { return }
            hasNavigated = true
            advanceAfterDelay()
        }
        .onReceive(NotificationCenter.default.publisher(for: .onboardingDidCopyWithKeyboard)) { _ in
            guard currentStep == .copyWithKeyboard, !hasCopiedWithKeyboard else { return }
            hasCopiedWithKeyboard = true
            advanceAfterDelay()
        }
        .onDisappear {
            stopRecording()
        }
    }
    
    // MARK: - Step Content
    
    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .welcome:
            welcomeStep
        case .shortcutSelection:
            shortcutSelectionStep
        case .copyItems:
            copyItemsStep
        case .openApp:
            openAppStep
        case .navigate:
            navigateStep
        case .copyWithKeyboard:
            copyWithKeyboardStep
        case .complete:
            completeStep
        }
    }
    
    private var welcomeStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("sparkles")
            Text("Welcome to ClipShelf!")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Your clipboard history, supercharged")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            Text("Never lose a copied item again. Access your entire clipboard history instantly.")
                .font(.system(size: AppDesign.Font.callout))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 450)
        }
    }
    
    private var shortcutSelectionStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("command.square")
            Text("Choose Your Shortcut")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Pick the keyboard shortcut to open ClipShelf")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            HStack(spacing: AppDesign.Spacing.lg) {
                ForEach(KeyboardShortcut.presetShortcuts, id: \.self) { shortcut in
                    shortcutButton(shortcut)
                }
            }
            
            Button(isRecordingShortcut ? "Press your shortcut..." : "Record Custom Shortcut") {
                toggleRecording()
            }
            
            Text("Selected: \(selectedShortcut)")
                .font(.system(size: AppDesign.Font.callout, weight: .medium))
                .foregroundColor(.accentColor)
        }
    }
    
    private var copyItemsStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("doc.on.doc")
            Text("Let's Practice")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Copy 2 items from anywhere (text, images, etc.)")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            VStack(spacing: AppDesign.Spacing.md) {
                Text("Items copied: \(copiedItemsCount) / 2")
                    .font(.system(size: AppDesign.Font.headline, weight: .semibold))
                    .foregroundColor(copiedItemsCount >= 2 ? .green : .accentColor)
                    .padding(.horizontal, AppDesign.Spacing.xxl)
                    .padding(.vertical, AppDesign.Spacing.md)
                    .background(
                        (copiedItemsCount >= 2 ? Color.green : Color.accentColor).opacity(AppDesign.Opacity.medium),
                        in: .capsule
                    )
                
                if copiedItemsCount >= 2 {
                    Text("Perfect. You're ready for the next step.")
                        .font(.system(size: AppDesign.Font.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Try this: highlight the sample text below and press \u{2318}C")
                        .font(.system(size: AppDesign.Font.footnote))
                        .foregroundStyle(.tertiary)
                    
                    Text("ClipShelf sample text: copy me once.\nThen copy any other text to reach 2 / 2.")
                        .font(.system(size: AppDesign.Font.footnote))
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                        .padding(AppDesign.Spacing.md)
                        .frame(maxWidth: 360)
                        .background(Color(.textBackgroundColor).opacity(AppDesign.Opacity.prominent), in: .rect(cornerRadius: AppDesign.CornerRadius.md))
                        .overlay(RoundedRectangle(cornerRadius: AppDesign.CornerRadius.md).stroke(Color(.separatorColor).opacity(0.6)))
                }
            }
            .padding(AppDesign.Spacing.lg)
            .background(.regularMaterial, in: .rect(cornerRadius: AppDesign.CornerRadius.xl))
        }
    }
    
    private var openAppStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("keyboard")
            Text("Open ClipShelf")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Press \(selectedShortcut) to see your clipboard")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            Text(selectedShortcut)
                .font(.system(size: AppDesign.Font.display, weight: .bold))
                .foregroundColor(.accentColor)
                .padding(AppDesign.Spacing.xxl)
                .background(Color.accentColor.opacity(AppDesign.Opacity.light), in: .rect(cornerRadius: AppDesign.CornerRadius.xxl))
                .overlay(RoundedRectangle(cornerRadius: AppDesign.CornerRadius.xxl).stroke(Color.accentColor, lineWidth: 2))
            
            if hasOpenedClipboard {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }
    
    private var navigateStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("arrow.up.arrow.down")
            Text("Navigate & Close")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Use \u{2191} and \u{2193} arrow keys to select different items")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            HStack(spacing: AppDesign.Spacing.sm) {
                keyCapView("\u{2191}")
                keyCapView("\u{2193}")
            }
            
            Text(hasNavigated ? "Navigation detected. Nice work." : "Waiting for arrow-key navigation...")
                .font(.system(size: AppDesign.Font.footnote, weight: .medium))
                .foregroundColor(hasNavigated ? .green : Color(.tertiaryLabelColor))
            
            Text("Click anywhere outside the clipboard window to close it. Press \(selectedShortcut) to open it again!")
                .font(.system(size: AppDesign.Font.footnote, weight: .medium))
                .multilineTextAlignment(.center)
                .padding(AppDesign.Spacing.md)
                .frame(maxWidth: 450)
                .background(Color.accentColor.opacity(AppDesign.Opacity.light), in: .rect(cornerRadius: AppDesign.CornerRadius.sm))
        }
    }
    
    private var copyWithKeyboardStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            stepIcon("space")
            Text("Copy an Item")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Press Space to copy the selected item")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            keyCapView("Space", width: 200)
            
            Text("The window will close automatically after copying")
                .font(.system(size: AppDesign.Font.callout))
                .foregroundStyle(.secondary)
            
            Text(hasCopiedWithKeyboard ? "Keyboard copy detected. Perfect." : "Waiting for Space key copy...")
                .font(.system(size: AppDesign.Font.footnote, weight: .medium))
                .foregroundColor(hasCopiedWithKeyboard ? .green : Color(.tertiaryLabelColor))
        }
    }
    
    private var completeStep: some View {
        VStack(spacing: AppDesign.Spacing.xxl) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(.green)
            
            Text("You're All Set!")
                .font(.system(size: AppDesign.Font.title, weight: .bold))
            Text("Everything is set up and ready for daily use.")
                .font(.system(size: AppDesign.Font.headline))
                .foregroundStyle(.secondary)
            
            VStack(alignment: .leading, spacing: AppDesign.Spacing.sm) {
                Text("Your workflow is now fully configured")
                    .font(.system(size: AppDesign.Font.callout, weight: .semibold))
                Text("Open ClipShelf anytime with \(selectedShortcut)")
                    .font(.system(size: AppDesign.Font.footnote))
                    .foregroundStyle(.secondary)
                
                ForEach(["Search faster with \u{2318}F", "Pin important snippets with P", "Edit entries with E", "Clean up items with Delete"], id: \.self) { tip in
                    Text("• \(tip)")
                        .font(.system(size: AppDesign.Font.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(AppDesign.Spacing.lg)
            .frame(maxWidth: 500, alignment: .leading)
            .background(Color.accentColor.opacity(AppDesign.Opacity.subtle), in: .rect(cornerRadius: AppDesign.CornerRadius.xl))
            .overlay(RoundedRectangle(cornerRadius: AppDesign.CornerRadius.xl).stroke(Color.accentColor.opacity(0.18)))
        }
    }
    
    // MARK: - Shared Components
    
    private func stepIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 40))
            .foregroundColor(.accentColor)
            .frame(width: 100, height: 100)
            .background(Color.accentColor.opacity(AppDesign.Opacity.light), in: Circle())
    }
    
    private func keyCapView(_ text: String, width: CGFloat = 60) -> some View {
        Text(text)
            .font(.system(size: 18, weight: .medium))
            .frame(width: width, height: 50)
            .background(.regularMaterial, in: .rect(cornerRadius: AppDesign.CornerRadius.sm))
            .overlay(RoundedRectangle(cornerRadius: AppDesign.CornerRadius.sm).stroke(Color(.separatorColor)))
    }
    
    private func shortcutButton(_ shortcut: String) -> some View {
        let isSelected = shortcut == selectedShortcut
        return Button {
            selectedShortcut = shortcut
            UserDefaults.standard.appShortcut = shortcut
            (NSApp.delegate as? AppDelegate)?.reregisterHotKey()
        } label: {
            Text(shortcut)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(isSelected ? .accentColor : Color(.labelColor))
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(isSelected ? Color.accentColor.opacity(AppDesign.Opacity.light) : Color(.controlBackgroundColor), in: .rect(cornerRadius: AppDesign.CornerRadius.lg))
                .overlay(
                    RoundedRectangle(cornerRadius: AppDesign.CornerRadius.lg)
                        .stroke(isSelected ? Color.accentColor : Color(.separatorColor), lineWidth: isSelected ? 3 : 1)
                )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Progress & Navigation
    
    private var progressDots: some View {
        HStack(spacing: AppDesign.Spacing.sm) {
            ForEach(Step.allCases, id: \.rawValue) { step in
                Circle()
                    .fill(dotColor(for: step))
                    .frame(width: 8, height: 8)
                    .scaleEffect(step == currentStep ? 1.25 : 1.0)
                    .animation(.easeInOut, value: currentStep)
            }
        }
    }
    
    private func dotColor(for step: Step) -> Color {
        if step.rawValue < currentStep.rawValue { return .green }
        if step == currentStep { return .accentColor }
        return Color(.tertiaryLabelColor)
    }
    
    private var buttons: some View {
        HStack(spacing: AppDesign.Spacing.md) {
            if currentStep != .complete {
                Button("Skip Tutorial") { finish() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            
            Button(nextButtonTitle) { nextStep() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!canAdvance)
        }
    }
    
    private var nextButtonTitle: String {
        switch currentStep {
        case .welcome: "Let's Start"
        case .copyItems: copiedItemsCount >= 2 ? "Continue" : "Copy 2 items first"
        case .openApp: hasOpenedClipboard ? "Continue" : "Waiting for shortcut..."
        case .navigate: hasNavigated ? "Continue" : "Use arrow keys first"
        case .copyWithKeyboard: hasCopiedWithKeyboard ? "Continue" : "Press Space to continue"
        case .complete: "Get Started"
        default: "Continue"
        }
    }
    
    private var canAdvance: Bool {
        switch currentStep {
        case .welcome, .shortcutSelection, .complete: true
        case .copyItems: copiedItemsCount >= 2
        case .openApp: hasOpenedClipboard
        case .navigate: hasNavigated
        case .copyWithKeyboard: hasCopiedWithKeyboard
        }
    }
    
    // MARK: - Actions
    
    private func nextStep() {
        if let next = Step(rawValue: currentStep.rawValue + 1) {
            withAnimation { currentStep = next }
        } else {
            finish()
        }
    }
    
    private func advanceAfterDelay() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.8))
            nextStep()
        }
    }
    
    private func finish() {
        stopRecording()
        UserDefaults.standard.hasCompletedOnboarding = true
        UserDefaults.standard.appShortcut = selectedShortcut
        (NSApp.delegate as? AppDelegate)?.reregisterHotKey()
        NSApp.keyWindow?.close()
        NotificationCenter.default.post(name: .onboardingCompleted, object: nil)
    }
    
    // MARK: - Shortcut Recording
    
    private func toggleRecording() {
        if isRecordingShortcut {
            stopRecording()
        } else {
            startRecording()
        }
    }
    
    private func startRecording() {
        stopRecording()
        isRecordingShortcut = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let formatted = KeyboardShortcut.formatShortcut(from: event) {
                selectedShortcut = formatted
                UserDefaults.standard.appShortcut = formatted
                (NSApp.delegate as? AppDelegate)?.reregisterHotKey()
            } else {
                NSSound.beep()
            }
            stopRecording()
            return nil
        }
    }
    
    private func stopRecording() {
        isRecordingShortcut = false
        if let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
    }
}
