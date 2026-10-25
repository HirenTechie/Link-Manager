# Firebase setup checklist (do these once, about 15 minutes)

You do these steps yourself in the browser. Nobody needs your Google or Apple password.
When you're done, tell Claude "Firebase is ready" and where you put the plist (step 3).

App details you'll need:
- iOS bundle ID: `com.hiren.LinkManager`
- Share Extension bundle ID: `com.hiren.LinkManager.ShareExtension`
- Apple team ID: `2BSGF4F3MA`

## 1. Create the project
1. Open https://console.firebase.google.com and click **Create a project**.
2. Name: **Link Manager**.
3. Google Analytics: **off** (not needed, keeps the privacy label simple).

## 2. Add the iOS app
1. In the project, click the **iOS** icon (Add app).
2. Bundle ID: `com.hiren.LinkManager`. App nickname: Link Manager. App Store ID: leave empty.
3. Click **Register app**.

## 3. Download the config file
1. Download **GoogleService-Info.plist**.
2. Put it in the project folder, next to `README.md`:
   `Link Manager/GoogleService-Info.plist`
3. Skip the console's "Add Firebase SDK" and "Add initialization code" steps. Claude does those.

This file is not a secret (every iOS app ships it); security comes from the rules and App Check.

## 4. Turn on sign-in methods
Build → **Authentication** → Get started → **Sign-in method**:
1. **Apple** → Enable → Save. For an iPhone-only app, leave Services ID and keys empty.
2. **Google** → Enable → choose your support email → Save.

## 5. Create the database
Build → **Firestore Database** → Create database:
1. Location: **asia-south1 (Mumbai)**. This can't be changed later.
2. Start in **production mode** (everything locked). Claude adds the real rules with tests.

## 6. Apple Developer (Sign in with Apple)
Nothing to do in the browser. Claude adds the **Sign in with Apple** capability in Xcode,
and Xcode updates your App ID automatically when you build with your team.

## Later (not needed yet)
- **Blaze (pay as you go) plan**: needed only for Cloud Functions (invites, removing members),
  in a later phase. Set a budget alert of ₹500 when you switch.
- **App Check**: added in the security phase.

## What happens next (Phase 2)
Once steps 1–5 are done, Claude:
1. Adds the Firebase packages (FirebaseAuth, FirebaseFirestore, GoogleSignIn) to Xcode.
2. Adds Sign in with Apple and the Google URL scheme.
3. Builds the one sign-in sheet and the onboarding sign-in from the design.
4. Tests sign-in on the simulator with your test account. You sign in yourself; Claude never
   types passwords.
