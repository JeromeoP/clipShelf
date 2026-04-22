# Testing Checklist for IAP Implementation

## Quick Start Testing (5 minutes)

### 1. Enable StoreKit Configuration
- ✅ Xcode → Product → Scheme → Edit Scheme
- ✅ Run tab → Options
- ✅ StoreKit Configuration: Select `Configuration.storekit`
- ✅ Click "Close"

### 2. Run the App (Debug Build)
```bash
# In Xcode, press Cmd+R to run
```

### 3. Open Preferences
- Click menu bar icon → Settings
- OR press Cmd+, (standard shortcut)

### 4. Check License Section
You should see:
- **License** section at the top
- Current status (e.g., "Trial: 7 days remaining")
- Purchase button (if trial/grace period)

### 5. Test Debug Controls
Scroll down to **Debug Controls** section:

**Test 1: Reset Trial**
1. Click "Reset Trial"
2. Restart app
3. Check status shows "Trial: 7 days remaining"

**Test 2: Expire Trial** ⚡ NEW - Fastest way to test paywall!
1. Click "Expire Trial"
2. Close Preferences
3. Try opening clipboard (Cmd+Shift+V)
4. Paywall should appear instantly!

**Test 3: Simulate Purchase**
1. Click "Simulate Purchase"
2. Check status shows "Lifetime License"
3. Try opening clipboard - should work!

**Test 4: Clear All Data**
1. Click "Clear All Data"
2. Restart app
3. Trial should start fresh

### 6. Test Paywall Flow

**Quick Method (Using Debug Button):** ⚡ Recommended!
1. Open Preferences (Cmd+,)
2. Scroll to "Debug Controls"
3. Click "Expire Trial"
4. Close Preferences
5. Try to open clipboard (Cmd+Shift+V)
6. Paywall should appear instantly!
7. Click "Purchase Now"
8. Complete "purchase" (it's fake in StoreKit config)
9. Paywall should close
10. App should work normally

**Alternative Method (Code):**
```swift
// In TrialManager.swift, temporarily add this to getTrialStatus():
#if DEBUG
if true { return .expired }  // Force expired
#endif
```

## Detailed Test Scenarios

### Scenario 1: Fresh Install
1. Clear Keychain (Debug Controls)
2. Restart app
3. ✅ Trial starts automatically
4. ✅ Can use app fully
5. ✅ Preferences show "Trial: 7 days remaining"

### Scenario 2: Trial Expiry Warning
1. Modify trial start date in Keychain to 6 days ago
2. Restart app
3. ✅ Should see "Trial: 1 day remaining"
4. ✅ Warning message in Preferences

### Scenario 3: Grace Period
1. Set trial start to 8 days ago
2. Restart app
3. ✅ Should see "Grace Period: 2 days remaining"
4. ✅ App still works
5. ✅ Reminder popup appears

### Scenario 4: Trial Expired
1. Set trial start to 11 days ago
2. Restart app
3. ✅ Try opening clipboard
4. ✅ Paywall appears instead
5. ✅ Cannot use app until purchase

### Scenario 5: Purchase Flow
1. Force expired state
2. Click "Purchase Now"
3. ✅ See price (from StoreKit config: €6.00)
4. ✅ See feature list
5. ✅ Complete purchase
6. ✅ Success message
7. ✅ App works normally
8. ✅ Preferences show "Lifetime License"

### Scenario 6: Restore Purchases
1. Clear Keychain
2. Open Preferences
3. ✅ Status shows trial
4. Click "Restore Purchases" (in paywall)
5. ✅ If previous purchase, restores
6. ✅ If no purchase, shows message

## Console Logging

Watch for these logs:
```
Trial started: [date]
Trial status: Trial: X days remaining
Trial status: Grace Period: X days remaining
Trial status: Trial Expired
User marked as purchased
Fetching products from App Store
Received 1 product(s) from App Store
Purchase successful: com.yourapp.clipboard.lifetime
```

## Common Issues & Solutions

### Issue: "No products found"
**Solution:** Make sure StoreKit Configuration is selected in scheme

### Issue: Debug controls not visible
**Solution:** You're running a Release build. Switch to Debug.

### Issue: Trial doesn't reset
**Solution:**
1. Use "Clear All Data" button in Debug Controls
2. OR delete app preferences: `defaults delete com.yourapp.clipboard`
3. OR delete the app completely

### Issue: Purchase button doesn't work
**Solution:**
1. Check console for errors
2. Verify StoreKit configuration
3. Make sure product ID matches

### Issue: Paywall doesn't appear
**Solution:**
1. Check `TrialManager.shouldShowPaywall()` returns true
2. Add logging to `showWindow()` in ClipboardWindowController
3. Verify trial dates

## Testing Matrix

| Scenario | Expected Behavior | Status |
|----------|------------------|--------|
| Fresh install | Trial starts, 7 days remaining | ⬜ |
| Day 1-7 | Full access | ⬜ |
| Day 8-10 | Full access + reminders | ⬜ |
| Day 11+ | Paywall appears | ⬜ |
| Purchase (local) | Success + lifetime access | ⬜ |
| Purchase (sandbox) | Success + lifetime access | ⬜ |
| Restore (with purchase) | Restores successfully | ⬜ |
| Restore (no purchase) | Shows "not found" message | ⬜ |
| Reinstall (trial) | Trial does NOT reset | ⬜ |
| Reinstall (purchased) | Can restore purchase | ⬜ |
| Debug: Reset Trial | Trial resets to 7 days | ⬜ |
| Debug: Expire Trial | Paywall appears immediately | ⬜ |
| Debug: Simulate Purchase | Shows as purchased | ⬜ |
| Debug: Clear All Data | All data cleared | ⬜ |

## Before App Store Submission

- [ ] Tested with local StoreKit config
- [ ] Tested with sandbox account
- [ ] Tested restore purchases
- [ ] Updated product ID in code
- [ ] Updated bundle ID references
- [ ] Created product in App Store Connect
- [ ] Removed/disabled debug logging
- [ ] Debug controls only in DEBUG builds
- [ ] Tested on clean install
- [ ] Verified paywall can't be dismissed without purchase
- [ ] Checked all UI strings for typos
- [ ] Tested with poor network (for sandbox)

## Sandbox Testing Steps

1. **Create Sandbox User:**
   - App Store Connect → Users and Access → Sandbox Testers
   - Click + to add new tester
   - Use a real but unique email (e.g., test+clipboard1@yourdomain.com)

2. **Sign Out of App Store:**
   - System Preferences → App Store
   - Click "Sign Out"

3. **Run App:**
   - Build and run from Xcode
   - DO NOT sign in to App Store yet

4. **Trigger Purchase:**
   - Let trial expire (or force it)
   - Click "Purchase Now"
   - Sign in with sandbox account when prompted
   - Complete purchase

5. **Verify:**
   - Purchase completes successfully
   - Receipt is saved
   - App unlocks
   - Preference shows "Lifetime License"

6. **Test Restore:**
   - Clear Keychain (debug controls)
   - Restart app
   - In paywall, click "Restore Purchases"
   - Sign in with same sandbox account
   - Purchase should restore

## Final Check

Before considering the feature complete:

✅ Trial system works
✅ Grace period works  
✅ Paywall blocks access after expiry
✅ Purchase flow works (StoreKit config)
✅ Restore purchases works
✅ Preferences show correct status
✅ Debug controls work (Debug builds only)
✅ No compiler warnings
✅ No linter errors
✅ App doesn't crash
✅ Logs are clear and helpful

---

**Ready to ship!** 🎉

