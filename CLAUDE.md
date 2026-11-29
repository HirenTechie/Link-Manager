# Link Manager — context for AI agents

Read this before you change anything. It describes how the app really works today (checked
2026-11-29 against `main`, commit `8ea73ae` plus the shared-folder removal). `README.md` and `SCREEN_GUIDE.md`
are **out of date** (they still describe Lottie, Kingfisher, groups and a splash screen). Trust
this file and the code over them.

---

## 1. What the product is

An iPhone app for saving web links into categories, then finding them again.

- **Save** from any app through the Share Extension, or with the glass **+** button (paste text,
  one or many links).
- **Organize** into user-managed categories (color + SF Symbol). A link with no category is
  **Unsorted** (`category == nil`, not a row). Favorites are separate from categories.
- **Find** with search, sort, day sections (Today / Yesterday / weekday this week "Thu" / then the date "27 May", year added
  for older years; `LinkDay.sections`).
- **Account (optional)**: Sign in with Apple or Google (Firebase Auth). Signed in, links and
  categories sync between the person's own devices through Firestore.
- **No shared folders.** They were built, then removed from the app on 2026-11-29 by the
  founder's decision (see §7). Don't add sharing back unless the founder asks.
- **AI category suggestion**: when one link is saved (Share sheet or New link), one of the person's
  own categories is picked for it: their habit for that site first (3+ saves, 80% the same), then
  Apple Intelligence on-device reading the title (Foundation Models, 1.5 s limit), else last used.
  A tap always wins; Settings › Saving › Suggest Categories turns it off. (canvas: `AISuggest*`)
- **Lock with Face ID**, appearance (System / Light / Dark), profile name + photo.

Founder rules that apply to every change:
1. **Design first.** The Claude Design canvas "Link Manager App Design"
   (https://claude.ai/artifact/81VtRqXfNhRjqj2xB9rgQh) is the spec. A screen, sheet or state that
   isn't on the canvas gets designed and approved there first. No screen is invented in code.
   Code comments name their board, e.g. `(canvas: Move to category)`.
2. **Apple-native.** System components, Apple HIG, Liquid Glass styles. Custom views only where
   SwiftUI has nothing (category chips, the save-status block, the photo cropper).
3. **Logic is tested.** Pure logic lives outside views and gets a Swift Testing test first.

## 2. Stack and project facts

| Item | Value |
|---|---|
| Platform | iOS **26.2** deployment target, Xcode 26, SwiftUI, Swift 5 language mode |
| Concurrency | `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (app target) and approachable concurrency. Pure value types/enums are marked `nonisolated` explicitly. |
| Local store | Core Data, App Group `group.com.hiren.LinkManager`, file `LinkManager.sqlite`. `NSPersistentCloudKitContainer` with CloudKit **off**. |
| Backend | Firebase project `link-manager-hiren` (Firestore in asia-south1, Auth). Free Spark plan, **no Cloud Functions**. |
| Packages | firebase-ios-sdk 13 (FirebaseAuth), GoogleSignIn-iOS, local package `Packages/FirestoreKit` |
| Targets | `Link Manager` (app), `ShareExtension`, `Link ManagerTests` |
| Bundle IDs | `com.hiren.LinkManager`, `com.hiren.LinkManager.ShareExtension`; team `2BSGF4F3MA` (free Personal team) |
| Project format | Xcode synchronized folders: a new file on disk joins the **app** target automatically. Files the Share Extension also needs are listed by hand in `project.pbxproj` (membership exceptions). |
| URL schemes | The Google sign-in reversed client ID only |

**Firestore import:** always `import FirestoreKit` (it turns on firebase-ios-sdk's `Firestore`
package trait and re-exports it). Never add `FirebaseFirestore` to the app target directly.

**Real iPhone builds:** the free team can't use Sign in with Apple, so Debug builds for
`iphoneos` use `Link Manager-DeviceDebug.entitlements` and the `NO_APPLE_SIGN_IN` flag hides the
Apple button. Simulator and Release keep it. Remove both `[sdk=iphoneos*]` settings once a paid
Apple Developer team is set.

**Secrets:** `Link Manager/GoogleService-Info.plist` stays untracked. Never commit it.

## 3. Commands

```bash
# Unit tests (Swift Testing, 250 tests in 34 suites, all passing on 2026-11-29). Run after every change.
xcodebuild test -project "Link Manager.xcodeproj" -scheme "Link Manager" \
  -destination "platform=iOS Simulator,name=iPhone 17" -only-testing:"Link ManagerTests"

# Build both targets
xcodebuild build -project "Link Manager.xcodeproj" -scheme "Link Manager" \
  -destination "platform=iOS Simulator,name=iPhone 17"

# Firestore rules tests (emulator, needs Java 21 at /opt/homebrew/opt/openjdk@21/bin; 39 passing)
cd firebase && npm test

# Deploy rules + indexes (runs the tests first). Only with the founder's go-ahead.
cd firebase && npm run deploy
```

Debug launch arguments (`DEBUG` builds only):
- `-seedSampleLinks` fills an empty library with the canvas sample links (`Data/SampleData.swift`).
- `-previewShare` shows the Share Extension sheet full screen inside the app
  (`App/SharePreviewHost.swift`); add `-previewShareLinks 3`, `-previewShareFail`,
  `-previewShareSaveFails`, `-previewShareSuggest Recipes` (fake suggestion; the Simulator only has
  Apple Intelligence when the Mac has it turned on).

## 4. Folder map

```
Link Manager/
  App/          LinkManagerApp (root, environment wiring), RootTabView + TabRouter,
                NewLinkAction (environment actions), AppLock, Appearance, SharePreviewHost
  Model/        Core Data classes (Content = link, Category, LinkGroup = legacy),
                CategoryColor / CategorySymbol / BuiltInCategory, CategoryChoice, Content+Display
  Data/         Persistence, LinkSaver (+ URLExtractor, URLKey), LinkStore, CategoryStore,
                LinkQuery (search/sort/category sections), LinkDay (+ LinkDaySection), LinkFormatting,
                MetadataService, ThumbnailStore, LastUsedCategory, LegacyStoreMigrator, SampleData,
                CategorySuggestion (CategorySuggester logic, settings, service; shared with the
                extension), AppleIntelligenceCategoryModel (Foundation Models)
  ViewModels/   LinkViewModel (legacy bridge: metadata backfill, refresh) + MetadataBackfill
  Features/
    Links/      LinksListView (Home, Favorites, category, unsorted), LinkRow, LinkDetailView,
                EditLinkSheet, NewLinkSheet, MoveToCategorySheet, CategoryChipPicker, CategoryChoiceList
    Categories/ CategoriesView (+ CategoriesTab stack), CategoryEditorSheet, DeleteCategoryDialog
    Settings/   SettingsView, SettingsToolbarItem, SyncSection
    Welcome/    WelcomeView, ShareHelpSheet
  Account/      AccountSession, FirebaseAuthBackend, SignInSheet, OnboardingSignInView,
                AccountView (SignOutSection, AccountAvatar), EditProfileSheet, UserProfile,
                OtherAccountLinksSheet
  Sync/         SyncEngine, SyncLedger, SyncMerger, LocalSyncStore, FirestoreSyncStore,
                SyncTriggers (+ ConnectionMonitor), SyncStatus, AccountFlow, ConflictResolver (unused)
  Share/        ShareModel, ShareRootView, ShareCategoryChips (compiled into the extension too)
  Components/   ThumbnailView (+ ThumbnailLoader cache), CategoryIcon, FlowLayout, HidesTabBar
ShareExtension/ ShareViewController (thin UIKit host → ShareRootView)
Link ManagerTests/  one file per area; TestSupport.swift has TestStore (in-memory store + isolated defaults)
firebase/       firestore.rules, firestore.indexes.json, tests/rules.test.js
Docs/           RedesignPlan, Antigravity-Handoff, Firebase-Setup, SignInSyncSharing-TestPlan (sharing parts are history)
graphify-out/   knowledge graph of the code (ignored by git; may be stale, check its commit)
```

## 5. Data layer

### Core Data model (`LinkManager 2.xcdatamodel` is current; v1 kept for migration)

| Entity | Fields that matter |
|---|---|
| `Content` (a link) | `id` UUID, `savedLinkUrl`, `title`, `subtitle` (= the person's **note**), `domainName`, `thumbIconUrl` (a **file name** in the App Group folder), `isFavorite`, `favoritedAt`, `creationDate`, `category` (to-one, nil = Unsorted). `domainIconUrl`, `groups` are legacy. |
| `Category` | `id`, `name`, `symbolName`, `colorName` (`CategoryColor` raw value), `sortOrder`, `builtInKey` (nil for custom), `createdAt`, `contents`. `thumbIcon` is legacy. |
| `LinkGroup` | Legacy v1 only. Not used, not synced. Planned removal in model v3. |

Naming trap: the link entity is called **`Content`**. Inside a `ViewModifier`, write
`Self.Content` for SwiftUI's type. In tests, `Category` is aliased to `Link_Manager.Category`.

### Who writes what

- **`LinkSaver`** is the only way to create links (app sheet, Share Extension). Same address (by `URLKey`) is never duplicated: the existing link moves to the top
  and takes the new category / note / favorite.
- **`LinkStore`**: favorite, move, delete, edit (singly or in bulk).
- **`CategoryStore`**: seeding built-ins once, create, edit, reorder (`onMove` contract), delete
  (keep links → Unsorted, or delete them), restore a built-in from Suggested.
- **`URLKey.make`** is the identity of a web address everywhere (http=https, no `www.`,
  host lowercase, no `#fragment`, no trailing `/`). Use it for any "same link?" check.
- **`URLExtractor`** finds http(s) links in pasted/shared text; bare `www.x.com` becomes https.
- **Metadata** (title, picture, resolved domain) is fetched by the app only, never the
  extension: `LinkViewModel.processPendingLinks` with `MetadataBackfill` runs on launch, on
  return to foreground and after every context save (debounced 0.5 s). Pictures are files per
  device and never sync; each device fetches its own.
- Built-in categories: `BuiltInCategory.all` (7 seeded, Entertainment and Health only in
  Suggested). Seeding is guarded by the `builtInCategoriesSeeded` flag so a deleted built-in
  never comes back on its own.
- App Group `UserDefaults` (`PersistenceController.sharedDefaults`) holds what the extension
  shares: last used category, seeding flag, sync settings, account last method/user.

Process boundary: the Share Extension writes to the same SQLite. The app calls
`context.refreshAllObjects()` when it becomes active (`LinkViewModel.refresh`) to see those links.

## 6. Sync (personal, signed-in)

Firestore layout: `users/{uid}/links/{linkUUID}`, `users/{uid}/categories/{encodedKey}`,
profile on `users/{uid}` (`displayName`, `photo` as a 150×150 JPEG blob). Only the owner can read
or write `users/{uid}/**`.

Moving parts:
- **`SyncTriggers`** (view modifier on the root): starts/stops `SyncEngine` when
  `account.user?.id` changes, calls `localDidChange()` 1 s after any Core Data save or on return
  to foreground, and feeds `NWPathMonitor` online/offline in.
- **`SyncEngine`** (`@Observable`): `start(userID:)` → `firstSync` (fetch all, merge, push what's
  missing, then listen) → `push()` loop while Sync automatically is on → `receive()` for other
  devices' changes. `syncNow()`, `setAutoSync(_:)`, `signOut(keepingLinks:)`.
- **`SyncLedger`**: per-user fingerprints of the last synced state in UserDefaults. "Pending
  changes" = current snapshot vs fingerprints. No sync fields were added to Core Data.
- **`LocalSyncStore`**: Core Data ↔ `SyncLink` / `SyncCategory` (snapshot, apply, delete, removeAll).
- **`SyncMerger`**: first sign-in merge. Same URL = one link (account's ID, older date, favorite
  if either). Categories match by key.
- Category key: `builtin:<builtInKey>` or `name:<lowercased trimmed name>` (`SyncCategory.key`).

Invariants (tests guard these; don't break them):
1. **A delete anywhere wins.** Deletes are tombstones `{deleted: true}`; an upsert never writes
   `deleted`, so a late edit can't undo a delete.
2. **This iPhone's unsent edit wins** over an incoming change until it is sent
   (`ConflictResolver`, per-field last-write-wins, exists but is not wired in).
3. **Another account's links never sync silently.** `sync.localOwner` remembers whose links
   are on the phone; a different user gets `otherAccountLinkCount` and the
   `OtherAccountLinksSheet` (add to account / start empty) before anything is sent.
4. **Sign-out stops sync before removing** anything, so "Remove from this iPhone" never deletes
   from the account. Unsynced changes get a warning first (`SignOutDecision`).
5. **Session counter**: `stop()` bumps `session`; async work checks it so results from a
   previous sign-in are dropped.
6. Links that arrive before their category are **parked** until the category arrives.
7. Listener skips its first snapshot and this device's pending writes.
8. Batches are chunked at 400 writes (Firestore limit 500).

`RemoteSyncStore`, `AuthBackend`, `ProfileStore`, `Authenticator` are
protocols with fakes in tests (`FakeRemote` in `SyncEngineTests.swift`). Keep new backend work
behind a protocol the same way.

## 7. Shared folders: removed

Removed from the app on 2026-11-29 at the founder's request. The founder keeps a zip of the
project from before the removal. If sharing comes back, it starts from that zip or a new design
on the canvas (`Easy*` boards), never from scratch in code.

What was taken out: `Sharing/` (FolderRules, URLSafety), `SharingLogicTests`, the share and join
sign-in routes in `AccountFlow`, and every "shared folders" line in the UI. The `feat/shared-folders`
branch was deleted on this Mac (it still exists on GitHub unless the founder deletes it).

Still on the server or in the repo: `firebase/firestore.rules` and the rules live on
`link-manager-hiren` still contain `sharedFolders` / `invites` blocks. Nothing in the app uses them.
The live project also has 3 old test folders. Remove these only with the founder's OK.

## 8. UI system — how screens are built

### Shell
- `LinkManagerApp` creates `AccountSession`, `SyncEngine`, `AppLock` as
  `@State` and injects them with `.environment(...)`. Root modifiers: `.syncTriggers()`,
  `.appLock(lock)`, `.appAppearance()`, `.onOpenURL` (Google sign-in callback).
- `RootTabView`: `TabView` with Home (`LinksListView(scope: .all)`), Categories
  (`CategoriesTab`, own `NavigationStack(path:)` with `CategoryRoute`), Favorites, and a 4th
  tab **"New link" with `role: .search`** — iOS 26 draws that as the separate glass + circle.
  Selecting it opens `NewLinkSheet` and `TabRouter` puts you back on the previous tab.
- `TabRouter` (`@Observable`) owns tab selection and the global sheets so switching tabs doesn't
  redraw every list. Any screen opens them with `@Environment(\.presentNewLink)` and
  `@Environment(\.presentSettings)`.
- `LinkViewModel` and `TabBarVisibility` are `ObservableObject`s passed with
  `.environmentObject`. **Sheets presented from `RootTabView` sit outside those calls, so pass
  them on again** (see the `NewLinkSheet` sheet).
- First launch: `fullScreenCover` → `OnboardingFlow` (Welcome → sign in or Not now), driven by
  `@AppStorage("hasSeenWelcome")`.
- Lock: `AppLock` shows `LockScreen` in its own `UIWindow` at `.alert + 1`, so it covers sheets.
- Appearance is applied to every `UIWindow.overrideUserInterfaceStyle`, not
  `preferredColorScheme`, so sheets, alerts and the lock window follow it.

### Patterns to copy
- **One list view, many scopes.** `LinksListView(scope:title:showsSettings:)` serves Home,
  Favorites, All links, Unsorted and a category. Add behavior there with a `LinkScope` check
  rather than a new list screen.
- **No scroll bars anywhere** (founder's call): every `List`, `Form` and `ScrollView` gets
  `.scrollIndicators(.hidden)` right after it; the app and extension roots set it too, but a sheet
  opened from another sheet doesn't inherit it, so add it on each new scroll view.
- `List(.insetGrouped)`, `.searchable`, `.refreshable` (refresh + `sync.syncNow()`, at least
  0.6 s so the spinner settles), `.listSectionTitle()` section headers (headline size; the founder found `.increased` too large),
  `ContentUnavailableView` for every empty state.
- **Row interactions (Menus board order):** leading full swipe = Favorite; trailing = Delete
  (destructive, last in reading order) + Move (blue); context menu = Open, Copy Link, Share |
  Favorite, Move to Category, Edit | Select | Delete, with `LinkPreviewCard` as preview.
- **Select mode:** `EditMode` on the list + `List(selection:)`; one toolbar builder for both
  modes so iOS morphs the buttons; Back is hidden (top bar = Select All, count, Done); bottom bar
  laid out like Link detail: Favorite icon circle | Move in plain glass with icon + text (no blue) |
  Delete icon circle tinted red, split by `ToolbarSpacer(.flexible)` (toolbars show a `Label` as its icon only); `.hidesTabBar(isSelecting)`.
  Row buttons get `.allowsHitTesting(!isSelecting)` so the list gets the tap.
- **Hiding the tab bar:** use `.hidesTabBar(_:)` (`Components/HidesTabBar.swift`). iOS 26 only
  honors hiding on a tab's root, so screens register with `TabBarVisibility` and the roots apply
  `.toolbarVisibility(...)`.
- **Toolbars:** Settings is always last in its own glass (`SettingsToolbarItem`); confirm
  buttons use `Button("Done", role: .confirm)`.
- **Buttons:** `.glassProminent` for the main action, `.glass` for secondary, `.bordered` +
  `.capsule` for empty-state actions, `.controlSize(.extraLarge/.large)` on big actions.
- **Sheets:** `NavigationStack { Form/List }` with toolbar Cancel/Save, `.presentationDetents`.
  Use `.sheet(item:)` with a small `Identifiable` request struct when a sheet needs data.
- **Destructive actions** always confirm with an `.alert` ("Delete this link?" / "This can't be
  undone."). Category delete uses `.deleteCategoryDialog` (keep links in Unsorted or delete them).
- **Errors:** on a failed save, `context.rollback()` and show a short alert
  ("Couldn't …" / "Try again in a moment.").
- **Images:** `ThumbnailView(stored:)` only; it downsamples off the main thread and caches 300
  decoded images. No remote image loading library.
- **Categories:** `CategoryIcon` (white symbol on a colored circle), `CategoryChipPicker` /
  `FlowLayout` chips, color dot + name in row subtitles; Unsorted shows "Unsorted · Choose a
  category" in `Color.unsortedText`.
- **Accessibility:** rows combine into one element with a full spoken label; decorative icons
  are `.accessibilityHidden(true)`; tiles get explicit labels.
- **Animation:** `.smooth(duration: 0.35)` for mode switches; Share sheet morphs between states
  without changing size.

### Copy and code style
- Plain, short, sentence-case words. "Couldn't save the link", not "An error occurred".
- Doc comments are short plain sentences saying *why*, and name the canvas board.
- No force unwraps outside established spots, no drive-by refactors, match nearby code.

## 9. Known debt and gotchas

- `LinkViewModel` is a leftover bridge (ObservableObject, `.standard` defaults). Don't grow it;
  new logic goes into a store or a pure type. `MetadataService.extractDomainName`,
  `deleteAllLinks`, `ConflictResolver` and `LinkGroup` are unused.
- Persistence prints errors instead of crashing if the store fails to load. Don't "fix" with
  `fatalError` without a plan.
- `LinkViewModel` uses `UserDefaults.standard`; sync/account use the
  App Group suite. Pick the App Group suite if the extension must read it.
- Firestore listener callbacks hop with `MainActor.assumeIsolated`; keep it that way.
- Changing the Core Data model needs a new model version. Fields-only changes migrate
  automatically; v1 stores go through `LegacyStoreMigrator` before the store loads.
- The extension must stay light: no metadata fetching, no packages beyond what it has.
- Left to do before App Store: paid Apple Developer team, Delete account (Apple requires it),
  publish the Google OAuth consent screen, App Check, "You were signed out" banner, Dark Mode /
  Dynamic Type AX5 / VoiceOver / small-iPhone pass (RedesignPlan P9).

## 10. Rules for agents

1. **Read the canvas board** for any screen you touch. No board → stop and ask; don't invent UI.
2. **Logic first, tested:** write the Swift Testing test (`@Test`, `#expect`, `TestStore`, fakes)
   before the code. Keep decisions in `nonisolated` enums/structs (see `SignInRouter`,
   `SignOutDecision`, `SyncStatus`, `LinkQuery`) so they test without UI or network.
3. **Run the unit tests after every change.** Report failures with the output; never claim green
   without running.
4. **Firestore rules:** never change `firebase/firestore.rules` without a test in
   `firebase/tests/rules.test.js` and `npm test`. Deploy only when the founder says so.
5. **Never commit** `GoogleService-Info.plist`. Commit or push only when asked; work on a branch.
6. **New file the Share Extension needs?** Add it to the extension's membership in
   `project.pbxproj`, then build both targets.
7. Don't type passwords or sign in for the founder; they sign in themselves on the simulator.
8. Keep this file current: if you change architecture, a flow or a rule here, update the
   matching section in the same change.

### Recipe: adding a feature
1. Find the board on the canvas; list its states (empty, loading, error, offline).
2. Put the decision logic in a pure type in `Data/`, `Sync/` or `Sharing/`; test it.
3. Put writes in the existing store (`LinkStore`, `CategoryStore`, `LinkSaver`) or a new store
   with the same shape (`@MainActor final class`, `context`, `save()` that only saves on changes).
4. Build the view in `Features/<Area>/` from system components and the patterns in §8.
5. If it syncs, add the field to `SyncLink`/`SyncCategory`, `SyncLedger.print`,
   `LocalSyncStore`, `FirestoreSyncStore.fields/read`, and sync tests (incl. `RealLifeSyncTests`).
6. Run unit tests; build both targets; check on the simulator in light and dark.
