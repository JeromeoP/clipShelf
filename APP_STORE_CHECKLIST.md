# App Store Submission Checklist

## ✅ Fixed Issues

### 1. **Entitlements (CRITICAL - FIXED)**
- ✅ **REMOVED**: Overly broad temporary exceptions (`/` and `/Library/Developer/`)
- ✅ **ADDED**: App Sandbox enabled (`com.apple.security.app-sandbox`)
- ✅ **ADDED**: User-selected file access for file operations
- ✅ **KEPT**: File bookmarks for proper sandboxing

### 2. **Privacy Policy (NEEDS UPDATE)**
- ⚠️ **CRITICAL**: Update GitHub hosted version (https://jeromeop.github.io/clipboard-privacy/)
- ⚠️ Must change "UserDefaults" to "SQLite database" 
- ⚠️ Must add real contact email (jeromeplanken@gmail.com)
- ⚠️ Must update date to November 17, 2025
- ✅ New version created at `privacy-policy.html` - copy to GitHub repo as `index.html`

### 3. **PrivacyInfo.plist (FIXED)**
- ✅ Added NSPasteboard API declaration (Reason: 5A8E.1 - User-initiated pasteboard access)
- ✅ All required API types declared with appropriate reasons

## ⚠️ Items to Verify Before Submission

### 4. **App Icon**
- ⚠️ `CFBundleIconFile` in Info.plist is empty
- **Action Required**: Ensure app icon is set in Xcode project settings
- **Verification**: Check that AppIcon.appiconset contains all required sizes

### 5. **Privacy Policy URL**
- ⚠️ Privacy Policy is bundled locally but needs public URL for App Store listing
- **Action Required**: Host PrivacyPolicy.md on a website (GitHub Pages, your website, etc.)
- **URL Format**: Should be accessible like `https://yourdomain.com/privacy-policy`
- **Note**: The in-app privacy policy will continue to work, but App Store requires a public URL

### 6. **App Sandbox Testing**
- ⚠️ App Sandbox is now enabled - test thoroughly:
  - Clipboard access still works
  - UserDefaults storage works
  - File operations (if any) work with user-selected files
  - No file system access issues

### 7. **Accessibility Permission**
- ✅ App uses Carbon Event Manager (RegisterEventHotKey) - does NOT require Accessibility permission
- ✅ App uses NSPasteboard - has proper usage description in Info.plist
- ✅ All permission usage descriptions are present

### 8. **Build Configuration**
- ✅ Encryption exemption declared (`ITSAppUsesNonExemptEncryption: false`)
- ✅ Minimum macOS version set
- ✅ Category set to Utilities
- ✅ Help book configured

## 📋 Pre-Submission Checklist

### Code & Build
- [ ] Test app with App Sandbox enabled (most critical!)
- [ ] Verify all functionality works in sandboxed environment
- [ ] Ensure app icon is properly configured
- [ ] Build archive for App Store distribution
- [ ] Verify no deprecated APIs or warnings

### App Store Connect
- [ ] Create app listing
- [ ] Upload screenshots (required: 1280x800, 1440x900, 2560x1600, 2880x1800)
- [ ] Write app description
- [ ] Set keywords
- [ ] Add privacy policy URL (public URL)
- [ ] Complete App Privacy section
- [ ] Set age rating (likely 4+)

### Privacy & Compliance
- [ ] Privacy Policy hosted at public URL
- [ ] PrivacyInfo.plist included in bundle
- [ ] All API usage reasons are accurate
- [ ] Data collection declared correctly (no tracking, local only)

### Testing
- [ ] Test on clean macOS installation
- [ ] Test permission requests work correctly
- [ ] Test all core functionality
- [ ] Test help documentation opens correctly
- [ ] Test onboarding flow

## 🚨 Common Rejection Reasons (Already Addressed)

1. ✅ **Entitlements too broad** - FIXED (removed temporary exceptions)
2. ✅ **Missing App Sandbox** - FIXED (enabled)
3. ✅ **Missing privacy API declarations** - FIXED (added Pasteboard)
4. ✅ **Outdated privacy policy** - FIXED (updated content)
5. ✅ **Missing usage descriptions** - Already present

## ⚠️ Potential Issues to Watch

1. **App Sandbox** - May require code changes if app accesses files outside sandbox
2. **File Operations** - If app reads/writes files, ensure they use user-selected files or proper entitlements
3. **Privacy Policy URL** - Must be publicly accessible before submission

## 📝 Notes

- The app uses Carbon Event Manager for global hotkeys - this is fine and doesn't require Accessibility permission
- Clipboard access is properly declared with usage description
- All data is stored locally - no network access required
- No analytics or tracking - fully compliant

## 🎯 Next Steps

1. **Update Privacy Policy on GitHub** - CRITICAL! Copy `privacy-policy.html` to your GitHub repo
2. **Test with SQLite Migration** - Test that existing users migrate smoothly from UserDefaults to SQLite
3. **Test with App Sandbox** - Most critical! Test all functionality works in sandboxed environment
4. **Take App Store Screenshots** - Required sizes: 1280x800, 1440x900, 2560x1600, 2880x1800
5. **Archive Build** - Create App Store distribution build in Xcode
6. **Submit** - Upload to App Store Connect

---

## 📸 Required App Store Assets

### Screenshots (Required)
You need to take screenshots in these sizes:
- 1280 x 800 px
- 1440 x 900 px  
- 2560 x 1600 px
- 2880 x 1800 px

Minimum: 1 screenshot per size (up to 10 total)

### What to Screenshot
Show off your best features:
1. Main clipboard history window with glassmorphic design
2. Search functionality in action
3. Image clipboard items
4. Three-dots menu expanded showing Delete/Settings/Close
5. Pinned items at top
6. Settings/Preferences panel

---

## ✅ What's Already Done

- ✅ App icons (all sizes present)
- ✅ Entitlements properly configured
- ✅ PrivacyInfo.plist updated
- ✅ Help documentation
- ✅ SQLite storage (scalable, no 4MB limit)
- ✅ Glassmorphic UI design
- ✅ Duplicate prevention
- ✅ Image compression
- ✅ Unlimited history storage
- ✅ Pin functionality
- ✅ Search functionality
- ✅ Global hotkey (⌘⇧V)
- ✅ No network access (100% local)
- ✅ No analytics/tracking

---

## ⚠️ Known Potential Review Issues

### 1. SQLite Database Location
**Status**: Should be fine
- Database is stored in Application Support folder (standard location)
- App Sandbox allows access to this location
- No user files are accessed

### 2. Global Hotkey Permission
**Status**: Good
- Uses Carbon Event Manager (doesn't require Accessibility permission)
- NSAppleEventsUsageDescription is present in Info.plist
- User grants permission on first launch

### 3. Clipboard Access
**Status**: Good
- NSPasteboardUsageDescription is present
- PrivacyInfo.plist declares Pasteboard API usage (5A8E.1)
- User-initiated access only

### 4. No Internet Connection
**Status**: Excellent
- App doesn't use network at all
- Privacy-focused (major selling point)
- No tracking or analytics
- Apple loves this!

---

## 📝 App Store Connect Preparation

### App Description Template
```
Clipboard - The Privacy-First Clipboard Manager for macOS

Store unlimited clipboard history locally on your Mac. No cloud, no tracking, no limits.

KEY FEATURES:
• 📋 Unlimited clipboard history - store thousands of items
• 🔒 100% local storage - your data never leaves your Mac
• 🔍 Instant search - find any copied item quickly
• 📌 Pin important items to keep them at the top
• 🖼️ Support for text and images
• ⌨️ Global hotkey (⌘⇧V) for quick access
• 🎨 Beautiful glassmorphic design
• 🚫 No tracking, no analytics, no internet required

PRIVACY FIRST:
Your clipboard data is stored locally in a SQLite database on your Mac. We never collect, transmit, or share any data. No internet connection required or used. You have complete control over your data.

PERFECT FOR:
• Developers copying code snippets
• Writers managing research and quotes
• Designers working with multiple images
• Anyone who wants to never lose copied content

This is a 100% local-only app. Your data stays on your Mac. Period.
```

### Keywords (max 100 characters)
```
clipboard,manager,history,copy,paste,productivity,utility,privacy,local,search
```

### Category
- Primary: Utilities
- Secondary: Productivity

### Age Rating
- 4+ (No objectionable content)

### Pricing
- Free or Paid (your choice)
- No in-app purchases currently

---

**Last Updated**: November 17, 2025

