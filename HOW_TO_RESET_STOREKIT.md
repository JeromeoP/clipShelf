# How to Reset StoreKit Configuration for Testing

When testing with **StoreKit Configuration** (local testing), transactions persist even after "Clear All Data". Here's how to completely reset:

---

## Method 1: Clear Transactions in Xcode (Recommended)

### Steps:

1. **Stop the app** (if running)

2. **In Xcode, go to menu bar:**
   ```
   Debug → StoreKit → Manage Transactions
   ```

3. **A window will open showing all test transactions**

4. **Select all transactions** (Cmd+A)

5. **Press Delete** or right-click → "Delete Transaction"

6. **Restart the app**

7. ✅ **Now you have a clean slate!**

---

## Method 2: Disable StoreKit Configuration Temporarily

If you want to test with **real sandbox** (not local):

1. **In Xcode, select your scheme** (top toolbar, next to stop button)

2. **Click "Edit Scheme..."**

3. **Run → Options → StoreKit Configuration**

4. **Change from "Configuration.storekit" to "None"**

5. **Run the app**

6. Now it will use **App Store Sandbox** instead of local testing
   - You'll need to sign in with your sandbox tester
   - Real Apple payment sheets will appear
   - More realistic production testing

---

## Method 3: Delete StoreKit Database (Nuclear Option)

If transactions persist:

```bash
# Stop Xcode and your app
# Delete the StoreKit database
rm -rf ~/Library/Developer/Xcode/UserData/IAPDevelopment/
```

Then restart Xcode and rebuild.

---

## Quick Reference

| Scenario | Solution |
|----------|----------|
| Testing purchase flow again | Debug → StoreKit → Manage Transactions → Delete All |
| Want real Apple payment sheet | Edit Scheme → StoreKit Config → None → Use Sandbox |
| Transactions won't clear | Delete `~/Library/Developer/Xcode/UserData/IAPDevelopment/` |

---

## Current Issue You're Experiencing:

You're seeing "Thank you for your purchase" immediately because:
- StoreKit Configuration still has your previous purchase stored
- When you click "Purchase", it sees you already own it → instant success

**Fix:** Use **Method 1** above to delete transactions in Xcode.

