import Cocoa

extension ClipboardWindowController {

    // MARK: - Menu Toggle

    @objc func toggleMenu() {
        isMenuExpanded.toggle()
        
        let buttonSize: CGFloat = 32
        let buttonSpacing: CGFloat = 8
        let expandedWidth = buttonSize * 3 + buttonSpacing * 2
        
        if prefersReducedMotion {
            if isMenuExpanded {
                menuButtonsContainer?.isHidden = false
                menuButton?.alphaValue = 0
                for button in [deleteButton, settingsButton, closeButton].compactMap({ $0 }) {
                    button.alphaValue = 1
                    button.layer?.transform = CATransform3DIdentity
                }
                searchFieldTrailingConstraint?.constant = -(expandedWidth + buttonSpacing)
            } else {
                menuButtonsContainer?.isHidden = true
                menuButton?.alphaValue = 1
                for button in [deleteButton, settingsButton, closeButton].compactMap({ $0 }) {
                    button.alphaValue = 0
                }
                searchFieldTrailingConstraint?.constant = -buttonSpacing
            }
            if !UserDefaults.standard.disableHapticFeedback {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
            }
            return
        }
        
        if isMenuExpanded {
            menuButtonsContainer?.isHidden = false
            
            for button in [deleteButton, settingsButton, closeButton].compactMap({ $0 }) {
                button.alphaValue = 0
                button.layer?.transform = CATransform3DMakeScale(0.3, 0.3, 1.0)
            }
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.menuButton?.animator().alphaValue = 0
            })
            
            let buttons = [deleteButton, settingsButton, closeButton].compactMap({ $0 })
            for (index, button) in buttons.enumerated() {
                let delay = 0.15 + Double(index) * 0.05
                
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(delay))
                    let spring = CASpringAnimation(keyPath: "transform")
                    spring.fromValue = CATransform3DMakeScale(0.3, 0.3, 1.0)
                    spring.toValue = CATransform3DIdentity
                    spring.damping = 12.0
                    spring.stiffness = 300.0
                    spring.mass = 0.6
                    spring.duration = spring.settlingDuration
                    spring.fillMode = .forwards
                    spring.isRemovedOnCompletion = true
                    button.layer?.add(spring, forKey: "emerge")
                    button.layer?.transform = CATransform3DIdentity
                    
                    await NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.25
                        button.animator().alphaValue = 1
                    })
                }
            }
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.5
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                context.allowsImplicitAnimation = true
                self.searchFieldTrailingConstraint?.animator().constant = -(expandedWidth + buttonSpacing)
            })
            
        } else {
            let buttons = [deleteButton, settingsButton, closeButton].compactMap({ $0 })
            for (index, button) in buttons.enumerated().reversed() {
                let delay = Double(2 - index) * 0.04
                
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(delay))
                    let spring = CASpringAnimation(keyPath: "transform")
                    spring.fromValue = CATransform3DIdentity
                    spring.toValue = CATransform3DMakeScale(0.3, 0.3, 1.0)
                    spring.damping = 14.0
                    spring.stiffness = 350.0
                    spring.mass = 0.5
                    spring.duration = spring.settlingDuration
                    spring.fillMode = .forwards
                    spring.isRemovedOnCompletion = true
                    button.layer?.add(spring, forKey: "collapse")
                    button.layer?.transform = CATransform3DMakeScale(0.3, 0.3, 1.0)
                    
                    await NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.15
                        button.animator().alphaValue = 0
                    })
                }
            }
            
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.15))
                self.menuButton?.layer?.transform = CATransform3DMakeScale(0.3, 0.3, 1.0)
                
                let spring = CASpringAnimation(keyPath: "transform")
                spring.fromValue = CATransform3DMakeScale(0.3, 0.3, 1.0)
                spring.toValue = CATransform3DIdentity
                spring.damping = 12.0
                spring.stiffness = 300.0
                spring.mass = 0.6
                spring.duration = spring.settlingDuration
                spring.fillMode = .forwards
                spring.isRemovedOnCompletion = true
                self.menuButton?.layer?.add(spring, forKey: "appear")
                self.menuButton?.layer?.transform = CATransform3DIdentity
                
                await NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.3
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.menuButton?.animator().alphaValue = 1
                })
            }
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.5
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
                context.allowsImplicitAnimation = true
                self.searchFieldTrailingConstraint?.animator().constant = -buttonSpacing
            })
            
            if let searchLayer = self.searchField?.layer {
                let scaleAnim = CASpringAnimation(keyPath: "transform.scale.x")
                scaleAnim.fromValue = 0.98
                scaleAnim.toValue = 1.0
                scaleAnim.damping = 10.0
                scaleAnim.stiffness = 180.0
                scaleAnim.mass = 0.6
                scaleAnim.duration = scaleAnim.settlingDuration
                scaleAnim.fillMode = .forwards
                scaleAnim.isRemovedOnCompletion = true
                searchLayer.add(scaleAnim, forKey: "searchExpand")
            }
            
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.5))
                self.menuButtonsContainer?.isHidden = true
                
                self.menuButton?.layer?.removeAllAnimations()
                self.menuButton?.alphaValue = 1
                self.menuButton?.layer?.transform = CATransform3DIdentity
                
                for button in [self.deleteButton, self.settingsButton, self.closeButton].compactMap({ $0 }) {
                    button.layer?.removeAllAnimations()
                    button.layer?.transform = CATransform3DIdentity
                }
            }
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }

    // MARK: - Menu Actions

    @objc func openSettings() {
        if isMenuExpanded {
            toggleMenu()
        }
        
        if let appDelegate = NSApplication.shared.delegate as? AppDelegate {
            appDelegate.openSettings()
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
        }
    }

    @objc func closeWindow() {
        if isMenuExpanded {
            toggleMenu()
        }
    }

    @objc func clearHistory() {
        Logger.log("Showing delete options dialog", category: Logger.ui)
        
        if isMenuExpanded {
            toggleMenu()
        }

        guard let window = window else { return }
        let imageCount = clipboardManager.getImageItemCount()

        let choiceAlert = NSAlert()
        choiceAlert.messageText = "Delete Clipboard Items"
        choiceAlert.informativeText = "Choose what you want to remove from history."
        choiceAlert.alertStyle = .warning
        choiceAlert.addButton(withTitle: "Delete All")
        choiceAlert.addButton(withTitle: "Delete Images")
        choiceAlert.addButton(withTitle: "Cancel")

        isShowingAlert = true
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)

        choiceAlert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self else { return }

            func finishAlertFlow() {
                self.isShowingAlert = false
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(self.closeOnFocusLoss),
                    name: NSApplication.didResignActiveNotification,
                    object: nil
                )
            }

            if response == .alertThirdButtonReturn {
                Logger.log("User cancelled delete options dialog", category: Logger.clipboard)
                finishAlertFlow()
                return
            }

            if response == .alertSecondButtonReturn {
                if imageCount == 0 {
                    Logger.log("User selected delete images but no images exist", category: Logger.clipboard)
                    let noImagesAlert = NSAlert()
                    noImagesAlert.messageText = "No Images Found"
                    noImagesAlert.informativeText = "There are currently no image items in your clipboard history."
                    noImagesAlert.alertStyle = .informational
                    noImagesAlert.addButton(withTitle: "OK")
                    noImagesAlert.beginSheetModal(for: window) { _ in
                        finishAlertFlow()
                    }
                    return
                }

                let confirmImagesAlert = NSAlert()
                confirmImagesAlert.messageText = "Delete All Images?"
                confirmImagesAlert.informativeText = "This will permanently delete \(imageCount) image item\(imageCount == 1 ? "" : "s") from your clipboard history."
                confirmImagesAlert.alertStyle = .warning
                confirmImagesAlert.addButton(withTitle: "Delete Images")
                confirmImagesAlert.addButton(withTitle: "Cancel")
                confirmImagesAlert.beginSheetModal(for: window) { imageResponse in
                    if imageResponse == .alertFirstButtonReturn {
                        self.clipboardManager.deleteAllImages { [weak self] deletedCount in
                            guard let self else { return }
                            Logger.log("Deleted \(deletedCount) image items from history", category: Logger.clipboard)
                            self.rebuildDataSource()
                            self.tableView?.reloadData()
                            if !UserDefaults.standard.disableHapticFeedback {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                            }
                        }
                    } else {
                        Logger.log("User cancelled deleting images from history", category: Logger.clipboard)
                    }
                    finishAlertFlow()
                }
                return
            }

            let confirmAllAlert = NSAlert()
            confirmAllAlert.messageText = "Delete All History?"
            confirmAllAlert.informativeText = "This will permanently delete all unpinned clipboard items."
            confirmAllAlert.alertStyle = .warning
            confirmAllAlert.addButton(withTitle: "Delete All")
            confirmAllAlert.addButton(withTitle: "Cancel")
            confirmAllAlert.beginSheetModal(for: window) { allResponse in
                if allResponse == .alertFirstButtonReturn {
                    Logger.log("User confirmed deleting all clipboard history", category: Logger.clipboard)
                    self.clipboardManager.clearHistory { [weak self] in
                        guard let self else { return }
                        self.rebuildDataSource()
                        self.tableView?.reloadData()
                        if !UserDefaults.standard.disableHapticFeedback {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                        }
                    }
                } else {
                    Logger.log("User cancelled deleting all clipboard history", category: Logger.clipboard)
                }
                finishAlertFlow()
            }
        }
    }
}
