# 🎨 Rebranding: Clipboard → ClipShelf

## ✅ What's Been Updated

### App Files
- ✅ **Info.plist**: CFBundleName and CFBundleDisplayName set to "ClipShelf"
- ✅ **Info.plist**: Permission descriptions updated to say "ClipShelf"
- ✅ **privacy-policy.html**: Updated to say "ClipShelf for macOS"

### Documentation
- ✅ **XCODE_TO_APP_STORE_GUIDE.md**: All references updated
- ✅ **APP_STORE_SUBMISSION_GUIDE.md**: App name updated

### App Store Details
- ✅ App name: **ClipShelf**
- ✅ SKU: `clipshelf-macos-2024`
- ✅ Description: "ClipShelf - The Privacy-First Clipboard Manager"

---

## 📝 What Stays The Same

### Bundle Identifier
- ✅ **Jerome.Clipboard** - This is fine to keep! Bundle IDs are internal and don't need to match the display name
- Apple allows different display names from bundle identifiers
- Changing bundle ID would require recreating everything in App Store Connect

### GitHub Repos
- ✅ Your project folder can stay named "Clipboard"
- ✅ Privacy policy repo can stay as is (just update the HTML content)
- ✅ File structure doesn't need to change

---

## 🚨 Critical: Update Privacy Policy on GitHub

Before submitting to App Store, update your GitHub Pages site:

```bash
# 1. Navigate to your privacy policy repo
cd /path/to/clipboard-privacy

# 2. Copy the updated privacy policy
cp /Users/jeromeplanken/Documents/Clipboard/Clipboard/privacy-policy.html index.html

# 3. Commit and push
git add index.html
git commit -m "Rebrand to ClipShelf and update storage info (SQLite)"
git push origin main

# 4. Verify it's live (wait 1-2 minutes for GitHub Pages)
# Visit: https://jeromeop.github.io/clipboard-privacy/
```

**Changes in the HTML:**
- ✅ Title: "Privacy Policy - ClipShelf for macOS"
- ✅ Overview: "ClipShelf is a local clipboard manager..."
- ✅ Storage: Changed from "UserDefaults" to "SQLite database"
- ✅ Contact: Real email (jeromeplanken@gmail.com)
- ✅ Date: November 17, 2025

---

## 📱 App Store Connect Setup

When creating your app in App Store Connect, use:

**App Information:**
- **Name**: ClipShelf
- **Subtitle**: Privacy-First Clipboard History
- **Bundle ID**: Jerome.Clipboard *(already created)*
- **SKU**: clipshelf-macos-2024
- **Category**: Utilities (Primary), Productivity (Secondary)
- **Privacy Policy URL**: https://jeromeop.github.io/clipboard-privacy/

**App Description:**
```
ClipShelf - The Privacy-First Clipboard Manager for macOS

Store unlimited clipboard history locally on your Mac. No cloud, no tracking, no limits.

KEY FEATURES:
• 📋 Unlimited clipboard history - store thousands of items
• 🔒 100% local storage - your data never leaves your Mac
• 🔍 Instant search - find any copied item quickly
• 📌 Pin important items to keep them at the top
• 🖼️ Support for text and images
• ⌨️ Global hotkey (⌘⇧V) for quick access
• 🚫 No tracking, no analytics, no internet required

PRIVACY FIRST:
Your clipboard data is stored locally in a SQLite database on your Mac. We never collect, transmit, or share any data. No internet connection required or used. You have complete control over your data.

PERFECT FOR:
• Developers copying code snippets
• Writers managing research and quotes
• Designers working with multiple images
• Anyone who wants to never lose copied content

COMPLETELY LOCAL:
Unlike other clipboard managers that sync to the cloud, ClipShelf keeps everything on your device. No account required, no subscription fees, no privacy concerns.

INSTANT ACCESS:
Press ⌘⇧V (or customize your own shortcut) to instantly access your clipboard history from anywhere. Copy and paste like a pro.

SMART SEARCH:
Find any item in your history instantly. Search through thousands of copied items in milliseconds.

PIN YOUR FAVORITES:
Keep your most-used snippets at the top. Pin code snippets, email templates, addresses, or anything you use frequently.

This is a 100% local-only app. Your data stays on your Mac. Period.
```

**Keywords:**
```
clipboard,manager,history,copy,paste,productivity,utility,privacy,local,search
```

---

## 🎯 User-Facing Changes

When your app runs, users will see:
- ✅ App name in menu bar: **ClipShelf**
- ✅ App name in Applications folder: **ClipShelf**
- ✅ Permission dialogs: "ClipShelf needs access to..."
- ✅ App Store listing: **ClipShelf**

---

## 🧪 Testing the Rebrand

Build and run your app to verify:

```bash
# Clean and rebuild
cd /Users/jeromeplanken/Documents/Clipboard/Clipboard
rm -rf /Users/jeromeplanken/Library/Developer/Xcode/DerivedData/Clipboard-*
xcodebuild -project Clipboard.xcodeproj -scheme Clipboard -configuration Debug clean build
```

**What to check:**
1. Open the app - does it show "ClipShelf" in the menu bar?
2. Check Applications folder - is it named "ClipShelf.app"?
3. Trigger permissions - do they say "ClipShelf needs access..."?
4. Check About window (if you have one) - does it say "ClipShelf"?

---

## 📦 Ready for Upload

Your app is now branded as **ClipShelf** and ready for App Store submission!

**Final Checklist:**
- [ ] Privacy policy updated on GitHub (ClipShelf + SQLite)
- [ ] Xcode project builds successfully
- [ ] App displays "ClipShelf" in menu bar and permissions
- [ ] Screenshots still accurate (they already show "Clipboard History" title, which is fine)
- [ ] All documentation updated

**Bundle ID Note:**
Don't worry that your bundle ID says "Jerome.Clipboard" - this is perfectly fine! Many apps have different bundle IDs from their display names. Examples:
- Spotify bundle ID: com.spotify.client → Display: "Spotify"
- 1Password bundle ID: com.agilebits.onepassword7 → Display: "1Password"

---

## 🚀 Why "ClipShelf" is a Great Name

✅ **Memorable**: Easy to say and spell
✅ **Descriptive**: Clearly a clipboard tool
✅ **Unique**: Less likely to conflict with existing apps
✅ **Brandable**: Sounds professional and modern
✅ **Searchable**: Good SEO for "clipboard" + distinctive

---

**You're all set! Time to upload to the App Store! 🎉**

