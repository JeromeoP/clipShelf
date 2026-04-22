import Cocoa

enum ColorDetector {
    
    static func detectColor(in text: String) -> NSColor? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        
        if trimmed.hasPrefix("#") {
            return parseHex(trimmed)
        }
        if trimmed.lowercased().hasPrefix("rgb") {
            return parseRGB(trimmed)
        }
        if trimmed.lowercased().hasPrefix("hsl") {
            return parseHSL(trimmed)
        }
        return nil
    }
    
    // MARK: - Hex
    
    private static func parseHex(_ text: String) -> NSColor? {
        var hex = text
        if hex.hasPrefix("#") { hex = String(hex.dropFirst()) }
        
        // Only accept pure hex strings (no trailing junk)
        guard hex.allSatisfy(\.isHexDigit) else { return nil }
        
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1.0
        
        switch hex.count {
        case 3: // #RGB
            r = hexComponent(hex, start: 0, length: 1)
            g = hexComponent(hex, start: 1, length: 1)
            b = hexComponent(hex, start: 2, length: 1)
        case 6: // #RRGGBB
            r = hexComponent(hex, start: 0, length: 2)
            g = hexComponent(hex, start: 2, length: 2)
            b = hexComponent(hex, start: 4, length: 2)
        case 8: // #RRGGBBAA
            r = hexComponent(hex, start: 0, length: 2)
            g = hexComponent(hex, start: 2, length: 2)
            b = hexComponent(hex, start: 4, length: 2)
            a = hexComponent(hex, start: 6, length: 2)
        default:
            return nil
        }
        
        return NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
    }
    
    private static func hexComponent(_ hex: String, start: Int, length: Int) -> CGFloat {
        let startIndex = hex.index(hex.startIndex, offsetBy: start)
        let endIndex = hex.index(startIndex, offsetBy: length)
        var component = String(hex[startIndex..<endIndex])
        if length == 1 { component += component }
        guard let value = UInt64(component, radix: 16) else { return 0 }
        return CGFloat(value) / 255.0
    }
    
    // MARK: - RGB / RGBA
    
    private static func parseRGB(_ text: String) -> NSColor? {
        let lower = text.lowercased()
        let isRGBA = lower.hasPrefix("rgba(")
        guard lower.hasPrefix("rgb(") || isRGBA else { return nil }
        
        guard let openParen = text.firstIndex(of: "("),
              let closeParen = text.lastIndex(of: ")") else { return nil }
        
        let inner = text[text.index(after: openParen)..<closeParen]
        let parts = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        
        guard parts.count == 3 || parts.count == 4 else { return nil }
        
        guard let r = Double(parts[0]), let g = Double(parts[1]), let b = Double(parts[2]) else { return nil }
        
        let alpha: Double
        if parts.count == 4 {
            guard let a = Double(parts[3]) else { return nil }
            alpha = a
        } else {
            alpha = 1.0
        }
        
        return NSColor(
            calibratedRed: CGFloat(r / 255.0),
            green: CGFloat(g / 255.0),
            blue: CGFloat(b / 255.0),
            alpha: CGFloat(alpha)
        )
    }
    
    // MARK: - HSL / HSLA
    
    private static func parseHSL(_ text: String) -> NSColor? {
        let lower = text.lowercased()
        let isHSLA = lower.hasPrefix("hsla(")
        guard lower.hasPrefix("hsl(") || isHSLA else { return nil }
        
        guard let openParen = text.firstIndex(of: "("),
              let closeParen = text.lastIndex(of: ")") else { return nil }
        
        let inner = text[text.index(after: openParen)..<closeParen]
        let parts = inner.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces).replacing("%", with: "")
        }
        
        guard parts.count == 3 || parts.count == 4 else { return nil }
        
        guard let h = Double(parts[0]), let s = Double(parts[1]), let l = Double(parts[2]) else { return nil }
        
        let alpha: Double
        if parts.count == 4 {
            guard let a = Double(parts[3]) else { return nil }
            alpha = a
        } else {
            alpha = 1.0
        }
        
        let (r, g, b) = hslToRGB(h: h / 360.0, s: s / 100.0, l: l / 100.0)
        return NSColor(calibratedRed: r, green: g, blue: b, alpha: CGFloat(alpha))
    }
    
    private static func hslToRGB(h: Double, s: Double, l: Double) -> (CGFloat, CGFloat, CGFloat) {
        if s == 0 {
            let gray = CGFloat(l)
            return (gray, gray, gray)
        }
        
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        
        func hueToRGB(_ p: Double, _ q: Double, _ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0/6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0/2.0 { return q }
            if t < 2.0/3.0 { return p + (q - p) * (2.0/3.0 - t) * 6.0 }
            return p
        }
        
        return (
            CGFloat(hueToRGB(p, q, h + 1.0/3.0)),
            CGFloat(hueToRGB(p, q, h)),
            CGFloat(hueToRGB(p, q, h - 1.0/3.0))
        )
    }
}
