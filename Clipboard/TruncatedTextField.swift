import Cocoa

class TruncatedTextField: NSTextField {
    private var fullText: String = "" // Store the full text for tooltip and copying

    override var stringValue: String {
        get {
            return fullText
        }
        set {
            fullText = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            
            // Remove newlines from the string
            fullText = fullText.replacingOccurrences(of: "\n", with: " ")
            
            // Let NSTextField handle truncation naturally with proper ellipsis
            // The lineBreakMode and maximumNumberOfLines properties will handle truncation
            super.stringValue = fullText
            
            // Set tooltip to show full text on hover
            self.toolTip = fullText
        }
    }
    
    // Prevent text from expanding when clicked - keep it truncated
    override func mouseDown(with event: NSEvent) {
        // Don't call super to prevent text expansion behavior
        // This keeps the text truncated even when clicked
        // Users can still see full text via tooltip on hover
    }
    
    // Prevent text selection that might cause expansion
    override func becomeFirstResponder() -> Bool {
        // Don't become first responder to prevent text expansion
        return false
    }
}
