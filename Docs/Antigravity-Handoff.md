# Handoff brief for Antigravity IDE

Paste everything below the line into Antigravity as the first message.

---

You are continuing work on **Link Manager**, an iOS 26 SwiftUI app (repo root: this folder, branch `feat/sync-core`). Read this whole brief before changing anything.

## What the app is
Save web links into categories, favorite them, search them. Core Data is the local store (`NSPersistentCloudKitContainer` with CloudKit **off**). App Group `group.com.hiren.LinkManager` is shared with a Share Extension. Default actor isolation is MainActor; pure logic types are `nonisolated`.

## What is done (do not redo)
1. **Sign-in (Phase 2)**: Sign in with Apple and Google via Firebase Auth.
   - `Link Manager/Account/`: `AccountSession` (observable state), `FirebaseAuthBackend`, `SignInSheet`, `OnboardingSignInView`, `AccountView`.
   - Google client ID is in `Info.plist` (`GIDClientID` + URL scheme). Apple capability is in `Link Manager.entitlements`.
2. **Firestore backend**: project `link-manager-hiren`, region asia-south1.
   - `firebase/firestore.rules`, `firebase/firestore.indexes.json`, 39 emulator tests in `firebase/tests/rules.test.js`. Deployed.
   - Run tests: `cd firebase && npm test` (needs Java 21: `/opt/homebrew/opt/openjdk@21/bin`).
3. **Personal sync (Phase 3, commit 3bda4d2)**, all in `Link Manager/Sync/`:
   - `SyncEngine`: the coordinator. `start(userID:)` fetches the account, merges with this iPhone (`SyncMerger`), sends what the account lacks, then listens. `localDidChange()`, `syncNow()`, `setAutoSync(_:)`, `connectionChanged(to:)`.
   - `SyncLedger`: fingerprints of the last synced state, per user, in UserDefaults; tells what is waiting to send.
   - `LocalSyncStore`: Core Data side (snapshot / apply / delete).
   - `FirestoreSyncStore`: `users/{uid}/links/{uuid}` and `users/{uid}/categories/{encodedKey}`. Deletes are tombstones `{deleted: true}`. The listener skips its first snapshot and pending writes.
   - `SyncTriggers`: view modifier; starts/stops on sign-in, debounces saves by 1 s, NWPathMonitor for online/offline.
   - `SyncStatus`: the text under "Sync automatically" on the Account screen.
   - **Firestore import**: use `import FirestoreKit` (local package `Packages/FirestoreKit`, which turns on the firebase-ios-sdk `Firestore` trait). Do not add FirebaseFirestore directly to the app target.
4. **Settings and account** (matches the design canvas row "Settings and account"):
   - A Settings button at the top right of Home, Categories and Favorites (`SettingsToolbarItem`) opens `Features/Settings/SettingsView.swift`: your account first (Sign in, or you → `AccountView`), Sync, General (Lock with Face ID, Save from other apps), About.
   - `AccountView`: Sign out asks first. Unsynced changes get a warning (Sync and sign out / Sign out anyway), then Keep my links here / Remove from this iPhone. `SyncEngine.signOut(keepingLinks:)` stops sync before removing, so removing never deletes from the account.
   - `App/AppLock.swift`: Lock with Face ID. Locks when the app goes to the background; a window above everything (sheets included) shows the lock screen.
5. **Tests**: Swift Testing, 169 passing. `Link ManagerTests/SyncEngineTests.swift` uses a `FakeRemote` and the in-memory `TestStore`; `AppLockTests` uses a `FakeAuthenticator`.
6. **Running on a real iPhone**: the team is a free Personal team, which can't use Sign in with Apple. Debug builds for a real iPhone use `Link Manager-DeviceDebug.entitlements` (no Sign in with Apple) and the `NO_APPLE_SIGN_IN` flag hides the Apple button. Simulator and Release keep it. Remove both `[sdk=iphoneos*]` settings once the paid Apple Developer Program team is set.

## Rules for you
- Run the tests after every change:
  `xcodebuild test -project "Link Manager.xcodeproj" -scheme "Link Manager" -destination "platform=iOS Simulator,name=iPhone 17" -only-testing:"Link ManagerTests"`
- Write the test first for any logic change (TDD), and keep pure logic out of views.
- Never commit `Link Manager/GoogleService-Info.plist`; it stays untracked.
- Never change `firebase/firestore.rules` without adding a test in `firebase/tests/rules.test.js` and running `npm test`.
- Deploy rules only with `cd firebase && npm run deploy` (it runs the tests first).
- Match the existing style: short doc comments in plain words, Apple Human Interface Guidelines, Liquid Glass button styles.
- In Core Data code, the link entity is called `Content`; in a `ViewModifier` write `Self.Content` for SwiftUI's type.

## What is left (in this order)
1. **Different account on this iPhone**: if a different user signs in than `AccountSession.lastUserID`, ask whether to merge this iPhone's links into the new account or start empty (canvas: "Links from another account").
2. **Per-field conflicts**: today this iPhone's unsent edit wins over an incoming change. `ConflictResolver.swift` (latest change per field wins) exists but isn't used yet.
3. **LinkGroups** are not synced yet.
4. **Shared folders**: the Firestore rules are ready (`sharedFolders`, `members`, `joinRequests`, `invites`). Invites, joining, the 500-link cap and the "No longer have access" screens (canvas) need Cloud Functions.
5. **"You were signed out" banner** in Settings (canvas option "Session expired") isn't built; the app doesn't detect expired sign-ins yet.
6. **Before App Store release**: join the paid Apple Developer Program, add Delete account (Apple requires it), and publish the Google OAuth consent screen (it's in Testing mode).

## How to check sync by hand
1. Run on the simulator, sign in, then tap the avatar at the top right of any tab to open Settings. Sync should say "Up to date".
2. Add a link. The status stays "Up to date".
3. In Firebase console → Firestore → Data, you'll see `users → <uid> → links → <uuid>`.
