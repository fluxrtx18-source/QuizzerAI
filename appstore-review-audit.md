# QuizzerAI — App Store Review Guidelines Audit

**Date**: 2026-04-08
**App version**: 1.0 (Build 1)
**Platform**: iOS (Swift / SwiftUI / SwiftData)
**Audited by**: App Store Review skill against Apple's published guidelines

---

## Risk Summary

| Severity | Count | Status |
|----------|-------|--------|
| 🔴 Critical | 1 | Requires action before submission |
| 🟠 High | 1 | Likely rejection |
| 🟡 Medium | 3 | Common rejection points |
| 🔵 Low | 3 | Best practice / polish |
| ✅ Clear | 40+ | All other guideline points |

---

## 🔴 Critical Issues (Instant Rejection)

### C1 — Privacy policy not confirmed in App Store Connect (§5.1.1.i)

**Guideline**: Every app must include a link to its privacy policy in App Store Connect metadata AND make it accessible within the app.

**In-app status**: The privacy policy URL (`https://fluxrtx18-source.github.io/QuizzerAI/privacy`) is correctly linked from both `PaywallView.footnote` and `ProfileView.legalSection`. ✅

**App Store Connect status**: Cannot be verified from code alone — **you must confirm the privacy policy link is entered in App Store Connect under App Information → Privacy Policy URL before submitting.** If this field is empty, the submission will be automatically rejected.

**Checklist**:
- [ ] Privacy policy URL entered in App Store Connect → App Information → Privacy Policy URL
- [ ] Privacy policy is live and accessible at the URL (not a 404)
- [ ] Privacy policy identifies: data collected, how it's used, data retention, deletion process
- [ ] Privacy policy addresses local-only data (SwiftData flashcards/decks) and Keychain storage

---

## 🟠 High Issues (Likely Rejection)

### H1 — iPad orientation configuration mismatch (§2.4.1 + §4, practical review)

**File**: `QuizzerAI/Resources/Info.plist`, `QuizzerAI/QuizzerAIApp.swift`

`Info.plist` declares all four interface orientations (portrait, landscape left, landscape right, portrait upside down). However, `AppDelegate.supportedInterfaceOrientationsFor` returns `.portrait`, enforcing portrait-only at runtime. The app has no `UIDeviceFamily` restriction, meaning Apple's reviewers will test it on iPad.

When tested on iPad, the app will be locked to portrait mode despite iPad typically requiring landscape support. Apple reviewers frequently test iPhone apps on iPads and will flag apps that don't function correctly in that context.

**Current Info.plist**:
```xml
<key>UISupportedInterfaceOrientations</key>
<array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
    <string>UIInterfaceOrientationPortraitUpsideDown</string>
</array>
```

**Options to resolve** (choose one):

**Option A — Restrict to iPhone only** (simpler, avoids iPad layout work):
Add `UIDeviceFamily` to Info.plist restricting to iPhone:
```xml
<key>UIDeviceFamily</key>
<array>
    <integer>1</integer>  <!-- 1 = iPhone only -->
</array>
```
This removes the app from iPad App Store listings and eliminates the iPad review path.

**Option B — Add `UISupportedInterfaceOrientations~ipad`** (supports iPad):
Add a separate iPad-specific orientation key that only allows portrait, and ensure the app's SwiftUI layouts work at iPad screen sizes:
```xml
<key>UISupportedInterfaceOrientations~ipad</key>
<array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationPortraitUpsideDown</string>
</array>
```
Then verify iPad layout (larger screen sizes, split-view safe areas, NavigationSplitView considerations).

The comment in `QuizzerAIApp.swift` notes that declaring all orientations is "required by iOS 26 after UIRequiresFullScreen deprecation." This is correct for iOS 26 compatibility — but it also makes iPad layout testing mandatory. Option B is the safer iOS 26-compliant path.

---

## 🟡 Medium Issues (Common Rejection Points)

### M1 — Purchase CTA button doesn't display price (§3.1.2.c)

**File**: `QuizzerAI/Paywall/PaywallView.swift:279`

**Guideline 3.1.2(c)**: Before asking a customer to subscribe, you must "clearly describe what the user will get for the price."

The "Unlock QuizzerAI Pro" CTA button shows no price. While the plan card above the button shows pricing, Apple reviewers frequently require the price to be on or immediately adjacent to the primary purchase button. This is one of the most common subscription rejection reasons.

**Current CTA**:
```swift
Text("Unlock QuizzerAI Pro")
    .font(.system(size: 17, weight: .bold))
```

**Recommended**:
```swift
VStack(spacing: 2) {
    Text("Unlock QuizzerAI Pro")
        .font(.system(size: 17, weight: .bold))
    Text(store.displayPrice(for: selectedPlan) + " · Cancel anytime")
        .font(.system(size: 12))
        .foregroundStyle(Color.white.opacity(0.8))
}
```

The price string should update reactively as the user switches between yearly and weekly plan cards.

---

### M2 — Subscription auto-renewal disclosure placement (§3.1.2.c)

**File**: `QuizzerAI/Paywall/PaywallView.swift:313`

The auto-renewal terms are in the footnote section below the CTA button:

> "Subscription auto-renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in Settings › Apple ID › Subscriptions."

This text is well-written and legally correct. However, it is placed *below* the purchase button — after the action the user is asked to take. Apple's guideline 3.1.2(c) requires terms to be presented *before* asking the user to subscribe. The price in the footnote area is fine, but the critical auto-renewal disclosure should be visible before or near the CTA, not after.

**Current order**: Plan cards → CTA button → Auto-renewal footnote (hidden below scroll)

**Recommended order**: Plan cards → Auto-renewal notice → CTA button

Alternatively, move the footnote above the CTA button, or make it a fixed sticky footer so it's always visible without scrolling.

---

### M3 — `NSPhotoLibraryUsageDescription` purpose string could be more specific (§5.1.1.ii)

**File**: `QuizzerAI/Resources/Info.plist:30`

**Current string**: `"QuizzerAI accesses your photo library to import images as flashcards."`

This is acceptable but the guideline prefers strings that explain the *benefit to the user*, not just what happens technically. Apple reviewers compare purpose strings against actual usage.

**Improved version**: `"Choose photos from your library to scan as flashcards using QuizzerAI's AI extraction."`

Note: The `NSCameraUsageDescription` (`"QuizzerAI uses your camera to scan textbook pages and handwritten notes into flashcards."`) is well-written and specific — keep as-is. ✅

---

## 🔵 Low Issues (Best Practice)

### L1 — Support contact not in Profile (§1.5)

**Guideline 1.5**: Apps must provide an easy way to contact the developer.

The support email (`support@quizzerai.app`) is accessible via a button in `ScanHomeView.cameraControls` but is absent from `ProfileView.supportSection`. A user who isn't on the Scan tab has no obvious way to reach support. The profile's Support section has FAQ and Rate QuizzerAI rows but no "Contact Support" row.

**Recommended addition** to `ProfileView.supportSection`:
```swift
profileRow(
    icon: "envelope.fill",
    iconColor: .blue,
    label: "Contact Support"
) {
    if let url = URL(string: "mailto:support@quizzerai.app") {
        openURL(url)
    }
}
```

Ensure `support@quizzerai.app` is a monitored mailbox before submission.

---

### L2 — App Privacy labels in App Store Connect (§5.1.2)

Apple requires the "App Privacy" section in App Store Connect to be filled out before submission. This is separate from the privacy policy link. Based on the codebase audit, QuizzerAI collects and uses:

| Data Type | Collection | Use |
|-----------|-----------|-----|
| Photos/Camera content | Yes — on device only | Core functionality (flashcard creation) |
| User content (flashcards, decks) | Yes — local SwiftData only | Core functionality |
| Purchase history | Yes — via StoreKit 2 | Core functionality |
| Identifiers (free-card counter) | Yes — Keychain | App functionality |

**Important**: The app does NOT use third-party analytics, advertising networks, location, contacts, or IDFA. All AI processing (Vision OCR + Foundation Models) is on-device. This is a strong privacy story that should be highlighted.

**Before submitting**, complete App Store Connect → App Privacy → Data Types and verify:
- [ ] No "Data Used to Track You" entries (correct — no tracking)
- [ ] "Camera" data linked to "App Functionality"
- [ ] "User Content" linked to "App Functionality"
- [ ] Purchases linked to "App Functionality"

---

### L3 — Missing `NSFaceIDUsageDescription` guard (§5.1.1.ii)

The app does not use Face ID, but if a future version adds biometric authentication (a natural next step given the sensitive nature of personal study materials), `NSFaceIDUsageDescription` will be required in Info.plist before any `LAContext.evaluatePolicy` call. Add this proactively to avoid a submission-time scramble:

```xml
<key>NSFaceIDUsageDescription</key>
<string>Use Face ID to quickly unlock QuizzerAI and access your flashcards.</string>
```

This can be omitted if biometric auth is not planned.

---

## ✅ Guideline Areas — CLEAR

The following areas were checked and found compliant:

**Section 1 — Safety**
- No objectionable, discriminatory, or violent content — all user-facing strings are educational and neutral.
- No UGC features (flashcards are private, user-only content, not shared) — §1.2 does not apply.
- Not a Kids Category app — §1.3 does not apply.
- No medical measurement claims — OCR + AI extracts text from any page, no health diagnostic claims made.
- No substance promotion, DUI encouragement, or harmful challenges.
- Support contact accessible (`support@quizzerai.app`) from the camera view — §1.5 partially met (see L1 above).
- Sensitive data secured in Keychain (free-card counter) and SwiftData local store — §1.6 met.

**Section 2 — Performance**
- No placeholder content (`Lorem ipsum`, `TODO`, `Coming soon`) in user-facing strings.
- No `print()` or `NSLog()` statements — `os.Logger` used throughout with `privacy: .public` for sensitive fields.
- No private API usage — only public frameworks: SwiftUI, SwiftData, StoreKit, Vision, FoundationModels, BackgroundTasks, AVFoundation.
- Background mode: `processing` (BGProcessingTask) — legitimately used for overnight flashcard processing. `requiresExternalPower = true` is appropriately conservative. `BGTaskSchedulerPermittedIdentifiers` in Info.plist matches runtime identifier. — §2.5.4 met.
- No hardcoded IP addresses — all URLs use hostnames.
- No crypto mining, no aggressive polling, no excessive disk writes.
- No deprecated `ScrollView(showsIndicators:)` or other deprecated APIs in production code paths.
- No WebView — app is fully native.
- `ITSAppUsesNonExemptEncryption = false` is correct (Keychain uses Apple's hardware encryption, not a custom encryption scheme).

**Section 3 — Business**
- All digital purchases go through StoreKit 2 — no external payment links for digital goods.
- `Transaction.updates` listener is started before `loadProducts()` so no transaction events are missed.
- All transactions (verified and unverified) are finished with `tx.finish()` — prevents StoreKit replay accumulation.
- `AppStore.sync()` used for restore — correct StoreKit 2 equivalent of `SKPaymentQueue.restoreCompletedTransactions()`.
- "Restore Purchases" button present and functional in `PaywallView.footnote`.
- Subscription auto-renewal text present (see M2 for placement concern).
- Terms of Use and Privacy Policy linked from both paywall and profile.
- No loot boxes, cryptocurrency, NFTs, or randomized purchases.
- No forced rating prompts — `AppStore.requestReview(in:)` triggered by optional user tap on "Rate QuizzerAI" row.
- No reward tokens, alternate currencies, or expiring credits.

**Section 4 — Design**
- Original app — not a copycat or web wrapper. Substantial native functionality: Vision OCR, Foundation Models, SwiftData persistence, StoreKit, BGProcessingTask, VNDocumentCameraViewController integration.
- No social login (Google, Facebook, Twitter) — §4.8 Sign in with Apple requirement does not apply.
- No extensions, keyboards, or widgets.
- No in-app advertising — §2.5.18 does not apply.
- No artificial rating/review manipulation — system-managed `requestReview` used.

**Section 5 — Legal**
- No third-party analytics SDKs, advertising networks, or IDFA usage — ATT prompt not required.
- No account creation — §5.1.1.v account deletion requirement does not apply.
- No user tracking across apps — §5.1.2.i ATT APIs not needed.
- All AI processing on-device (Vision + FoundationModels) — no user content sent to external servers.
- No intellectual property concerns — all assets are SF Symbols and developer-created content.
- Not a gambling, VPN, cannabis, crypto exchange, or financial services app.
- `support@quizzerai.app` contact address present in app.

---

## Pre-Submission Checklist

### Before you submit:

**Critical (blocker)**
- [ ] Add Privacy Policy URL in App Store Connect → App Information → Privacy Policy URL
- [ ] Verify privacy policy is live at `https://fluxrtx18-source.github.io/QuizzerAI/privacy`
- [ ] Resolve H1: add `UIDeviceFamily` (iPhone-only) OR add `UISupportedInterfaceOrientations~ipad` with iPad layout testing

**Important (common rejection)**
- [ ] Add price near/on the CTA button in PaywallView (M1)
- [ ] Move auto-renewal disclosure above the CTA button or make it always-visible (M2)
- [ ] Update `NSPhotoLibraryUsageDescription` to be more benefit-focused (M3)

**Good practice**
- [ ] Add "Contact Support" row to ProfileView's Support section (L1)
- [ ] Complete App Privacy section in App Store Connect (L2)
- [ ] Add demo account credentials in App Review Notes if needed (the app works without login, so likely not required)
- [ ] Write descriptive "What's New" text for version 1.0

**App Store Connect metadata**
- [ ] Screenshots show real app in use (not splash screen or login page)
- [ ] Age rating questionnaire answered honestly (educational app, no mature content = 4+)
- [ ] App category: Education
- [ ] Keywords don't include trademarked terms you don't own
- [ ] Support URL accessible (FAQ at `https://fluxrtx18-source.github.io/QuizzerAI/faq`)

**Testing**
- [ ] Test IAP flow end-to-end in Sandbox (purchase, restore, pending state)
- [ ] Test on physical iPhone (not just Simulator) for camera and Vision OCR
- [ ] Test on iPad or iPad Simulator for layout correctness (especially if not restricting to iPhone-only)
- [ ] Test BGProcessingTask scheduling (use `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.quizzerai.process-flashcards"]` in Xcode debugger)
- [ ] Verify FoundationModels availability check gracefully handles `.unavailable` state on older/simulator devices
