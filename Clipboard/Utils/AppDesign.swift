import Cocoa

enum AppDesign {
    
    // MARK: - Typography
    
    enum Font {
        static let caption: CGFloat = 11
        static let footnote: CGFloat = 12
        static let body: CGFloat = 13
        static let callout: CGFloat = 14
        static let subheadline: CGFloat = 15
        static let headline: CGFloat = 16
        static let title3: CGFloat = 20
        static let title2: CGFloat = 24
        static let title: CGFloat = 28
        static let largeTitle: CGFloat = 32
        static let display: CGFloat = 36
    }
    
    // MARK: - Spacing
    
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        static let section: CGFloat = 40
    }
    
    // MARK: - Corner Radius
    
    enum CornerRadius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 10
        static let lg: CGFloat = 12
        static let xl: CGFloat = 14
        static let xxl: CGFloat = 16
    }
    
    // MARK: - Animation
    
    enum Animation {
        static let fast: TimeInterval = 0.15
        static let normal: TimeInterval = 0.2
        static let smooth: TimeInterval = 0.3
        static let delayed: TimeInterval = 0.45
        static let slow: TimeInterval = 0.6
    }
    
    // MARK: - Opacity
    
    enum Opacity {
        static let subtle: CGFloat = 0.08
        static let light: CGFloat = 0.1
        static let medium: CGFloat = 0.16
        static let strong: CGFloat = 0.7
        static let prominent: CGFloat = 0.8
    }
}
