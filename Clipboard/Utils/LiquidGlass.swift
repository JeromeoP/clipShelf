import Cocoa

// Dynamic view that adapts its appearance based on system theme
// Optimized for 2025 liquid glass aesthetic with perfect translucency balance
private class DynamicDimView: NSView {
	override func viewDidChangeEffectiveAppearance() {
		super.viewDidChangeEffectiveAppearance()
		updateAppearance()
	}
	
	func updateAppearance() {
		let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
		let base = isDark ? NSColor.black : NSColor.white
		// Refined alpha values for optimal liquid glass effect
		// Dark mode: slightly more opacity for readability
		// Light mode: more transparent for elegance and depth
		let alpha: CGFloat = isDark ? 0.10 : 0.05
		layer?.backgroundColor = base.withAlphaComponent(alpha).cgColor
	}
}

// Provides a reusable Liquid Glass background wrapper with 2025 design language
// Uses advanced materials for depth, translucency, and fluid responsiveness
final class LiquidGlass {
	private static let hostIdentifier = NSUserInterfaceItemIdentifier("LiquidGlassContentHost")
	
	static func makeBackgroundWrappedContent(content: NSView?, allowsVibrancy: Bool = true) -> NSView {
		let container = NSView()
		container.translatesAutoresizingMaskIntoConstraints = false

		let backgroundView: NSVisualEffectView = {
			let v = NSVisualEffectView()
			v.translatesAutoresizingMaskIntoConstraints = false
			v.blendingMode = .behindWindow
			v.state = .active
			
			if #available(macOS 15.0, *) {
				// Use the latest liquid glass material for 2025 design
				// .sidebar provides optimal translucency with beautiful depth
				v.material = .sidebar
			} else {
				v.material = .hudWindow
			}
			v.isEmphasized = true
			v.wantsLayer = true
			
			// Enhanced corner radius for modern Apple aesthetic (12pt is standard)
			v.layer?.cornerRadius = 12
			v.layer?.masksToBounds = true
			
			// Subtle shadow for depth and separation
			v.shadow = NSShadow()
			v.shadow?.shadowBlurRadius = 20
			v.shadow?.shadowColor = NSColor.black.withAlphaComponent(0.15)
			v.shadow?.shadowOffset = NSSize(width: 0, height: -2)
			
			return v
		}()

		// Enhanced dimming overlay with dynamic adaptation
		// Provides optimal contrast while maintaining glass-like translucency
		let dimOverlay: NSView = {
			let view = DynamicDimView()
			view.translatesAutoresizingMaskIntoConstraints = false
			view.wantsLayer = true
			view.layer?.cornerRadius = 12
			view.layer?.masksToBounds = true
			view.updateAppearance()
			return view
		}()

		// Foreground content host which callers should target
		let contentHost: NSView = {
			let v = NSView()
			v.translatesAutoresizingMaskIntoConstraints = false
			v.identifier = hostIdentifier
			return v
		}()

		container.addSubview(backgroundView)
		backgroundView.addSubview(dimOverlay)
		backgroundView.addSubview(contentHost)
		
		if let existing = content {
			existing.translatesAutoresizingMaskIntoConstraints = false
			contentHost.addSubview(existing)
			NSLayoutConstraint.activate([
				existing.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
				existing.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
				existing.topAnchor.constraint(equalTo: contentHost.topAnchor),
				existing.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor)
			])
		}

		NSLayoutConstraint.activate([
			backgroundView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			backgroundView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			backgroundView.topAnchor.constraint(equalTo: container.topAnchor),
			backgroundView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

			dimOverlay.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
			dimOverlay.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
			dimOverlay.topAnchor.constraint(equalTo: backgroundView.topAnchor),
			dimOverlay.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),

			contentHost.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
			contentHost.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
			contentHost.topAnchor.constraint(equalTo: backgroundView.topAnchor),
			contentHost.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor)
		])

		if allowsVibrancy {
			// Adopt the window's appearance dynamically so colors (e.g., .labelColor)
			// update correctly when switching between light and dark modes.
			contentHost.appearance = nil
		}

		return container
	}

	static func applyTo(window: NSWindow) {
		if let contentView = window.contentView, contentView.superview != nil {
			let old = contentView
			let wrapped = makeBackgroundWrappedContent(content: old)
			window.contentView = wrapped
			window.isOpaque = false
			
			// Enhanced shadow for beautiful depth and separation
			window.hasShadow = true
			window.backgroundColor = .clear
			
			// Refined shadow properties for 2025 design
			if let shadow = window.contentView?.shadow {
				shadow.shadowBlurRadius = 30
				shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
				shadow.shadowOffset = NSSize(width: 0, height: -4)
			}

			// Full-size content and unified titlebar for modern macOS aesthetic
			var style = window.styleMask
			style.insert(.fullSizeContentView)
			style.insert(.titled)
			style.insert(.unifiedTitleAndToolbar)
			window.styleMask = style
		}
	}
	
	static func contentHost(in view: NSView?) -> NSView? {
		guard let view = view else { return nil }
		if view.identifier == hostIdentifier { return view }
		for sub in view.subviews {
			if let found = contentHost(in: sub) { return found }
		}
		return nil
	}
}
