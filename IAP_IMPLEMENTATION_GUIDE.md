# In-App Purchase & Trial Implementation Guide

## Overview

Your ClipShelf app now has a complete trial + one-time purchase system implemented! Here's everything you need to know.

## What's Been Implemented

### 1. **Trial System**
- ✅ 7-day free trial for all users
- ✅ 3-day grace period after trial ends
- ✅ Trial tracked in UserDefaults (simple, no password prompts)
- ✅ Device fingerprinting prevents most trial resets
- ✅ Hard paywall after grace period expires

### 2. **Purchase System**
- ✅ One-time €6 purchase (Non-Consumable IAP)
- ✅ Modern StoreKit 2 integration
- ✅ Built-in transaction verification
- ✅ "Restore Purchases" functionality
- ✅ Beautiful paywall UI
- ✅ No password prompts for users!

### 3. **User Interface**
- ✅ Paywall window with feature list
- ✅ Trial status in Preferences
- ✅ Grace period reminders
- ✅ Debug controls (Debug builds only)

## New Files Created

### Core Managers
1. **`TrialManager.swift`** - Manages trial period tracking (UserDefaults)
2. **`StoreManager.swift`** - Modern StoreKit 2 implementation
3. **`ReceiptValidator.swift`** - StoreKit 2 transaction verification
4. **`PaywallViewController.swift`** - Beautiful paywall UI
5. **`Configuration.storekit`** - Local testing configuration

**Note:** Removed KeychainHelper - using UserDefaults + StoreKit 2 instead (no password prompts!)

### Modified Files
- **`AppDelegate.swift`** - Trial checking on launch, paywall display
- **`ClipboardWindowController.swift`** - Paywall check before showing clipboard
- **`PreferencesViewController.swift`** - License status display + debug controls

## How It Works

### Trial Timeline
```
Day 1-7:   ✅ Full access (Trial Period)
Day 8-10:  ⚠️ Full access + reminders (Grace Period)
Day 11+:   🔒 Locked - Must purchase
```

### User Flow
1. User downloads app from App Store (free)
2. Trial starts automatically on first launch
3. App works normally for 7 days
4. Days 8-10: Grace period with gentle reminders
5. Day 11+: Hard paywall - app locked until purchase
6. After purchase: Lifetime access

## Testing Locally

### Method 1: Debug Flags (Fastest)

In **Preferences → Debug Controls** (only visible in Debug builds):

**"Reset Trial"** - Restart the 7-day trial
**"Simulate Purchase"** - Pretend you've purchased
**"Clear Keychain"** - Reset everything

### Method 2: StoreKit Configuration (Realistic)

1. In Xcode, select the `Configuration.storekit` file
2. Run the app
3. Xcode will use the local StoreKit configuration
4. No internet or App Store Connect needed!
5. Test purchases instantly without real money

**To use this:**
- Product → Scheme → Edit Scheme → Run → Options
- StoreKit Configuration: Select `Configuration.storekit`

### Method 3: Sandbox Testing (Before Release)

**Setup:**
1. Go to App Store Connect → Users and Access → Sandbox Testers
2. Create a test account
3. Sign out of App Store on your Mac (System Preferences)
4. Run the app
5. When prompted to purchase, sign in with sandbox account

**Note:** No real money is charged!

## Before Submitting to App Store

### 1. Update Product ID
In `StoreManager.swift`, line 14:
```swift
static let lifetimePurchaseProductID = "com.yourapp.clipboard.lifetime"
```
Change to your actual bundle ID + product ID.

### 2. Update Keychain Service Name
In `KeychainHelper.swift`, line 13:
```swift
private let service = "com.yourapp.clipboard"
```
Change to your actual bundle ID.

### 3. Create Product in App Store Connect
1. Go to App Store Connect → Your App → In-App Purchases
2. Create a new **Non-Consumable** product
3. Product ID: `com.yourapp.clipboard.lifetime` (or whatever you chose)
4. Price: €6 (Tier 6)
5. Localizations: Add descriptions
6. Submit for review with your app

### 4. Update .storekit File (Optional)
In `Configuration.storekit`, update:
- `_developerTeamID` - Your Team ID
- `_applicationInternalID` - Your app's ID from App Store Connect

### 5. Change App from Paid to Free
In App Store Connect:
- App Information → Pricing
- Change from €6 to **Free**
- Save changes

## Important Files to Check

### UserDefaults Keys
The trial uses Keychain (not UserDefaults) for security.

### Bundle ID Requirements
Make sure your bundle ID matches in:
- Xcode project settings
- App Store Connect
- Product IDs
- Keychain service name

## Debugging Tips

### Check Trial Status
Add logging anywhere:
```swift
let status = TrialManager.shared.getTrialStatus()
print("Trial status: \(status.description)")
```

### Force Paywall (for testing)
```swift
#if DEBUG
TrialManager.shared.debugOverrideTrialExpired = true
#endif
```

### Check Purchase Status
```swift
if TrialManager.shared.hasPurchased {
    print("User has purchased")
} else {
    print("No purchase found")
}
```

## What Happens When...

### User Deletes and Reinstalls App
- ✅ Trial does NOT reset (tracked in Keychain)
- ✅ Purchase is restored via "Restore Purchases"
- ✅ Device fingerprint prevents unlimited trials

### User Purchases on Another Mac
- ❌ Won't automatically transfer (non-consumable, but device-specific in implementation)
- ✅ Can use "Restore Purchases" button
- ⚠️ Consider iCloud sync for seamless multi-device (advanced)

### Trial Expires While App is Running
- App will check on next launch
- Current session continues working
- On next open, paywall appears

## Security Notes

### StoreKit 2 Transaction Verification
- ✅ Built-in cryptographic verification
- ✅ Apple's servers validate purchases
- ✅ Very difficult to bypass
- ✅ No server-side code needed!

### Trial Tracking (UserDefaults)
- ✅ Simple and user-friendly (no password prompts)
- ⚠️ Can be reset by deleting app preferences
- ✅ Device fingerprinting adds extra protection
- 💡 "Best effort" approach - good enough for most apps

### Device Fingerprinting
- Uses hardware UUID (survives OS reinstalls)
- Prevents most casual trial reset attempts
- Not 100% foolproof but good enough

### Purchase Verification
- ✅ StoreKit 2 uses cryptographic signatures
- ✅ Transactions verified by Apple's servers
- ✅ Much more secure than old receipt validation
- ✅ No Keychain prompts for users!

## App Store Review Notes

Apple requires:
- ✅ "Restore Purchases" button (implemented)
- ✅ Clear pricing information (shown in paywall)
- ✅ No misleading trial information (clearly stated)
- ✅ Functional without purchase during trial (implemented)

## Support & Troubleshooting

### "Product not found" error
- Make sure product is created in App Store Connect
- Product ID must match exactly
- Product must be approved and ready for sale

### "Restore Purchases" finds nothing
- User must have purchased previously
- Check receipt file exists
- Try refreshing receipt

### Trial not starting
- Check Keychain permissions
- Look for errors in console
- Use debug controls to reset

## Next Steps

1. ✅ Test with debug controls
2. ✅ Test with local StoreKit configuration
3. 📝 Create product in App Store Connect
4. 📝 Update bundle IDs and product IDs
5. 🧪 Test with sandbox account
6. 📱 Submit to App Store

## Questions?

Check the implementation in:
- `TrialManager.swift` - Trial logic
- `StoreManager.swift` - Purchase logic
- `PaywallViewController.swift` - UI
- `AppDelegate.swift` - Integration

Good luck with your launch! 🚀

