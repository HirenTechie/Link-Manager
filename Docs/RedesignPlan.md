# Link Manager — Apple-native redesign: implementation plan

**Date:** 2026-10-22 · **Status:** Approved 2026-10-22 · P0-P7 done (P8 cleanup partly done, P9 verify pending)
**Design source of truth:** Claude Design canvas "Link Manager App Design" — https://claude.ai/artifact/81VtRqXfNhRjqj2xB9rgQh (24 boards + Design language + Menus and actions)
**Repo:** this folder · all work on `main` (founder decision, 2026-10-22)

---

## 0. Ground rules for this work

1. **Design first, then code.** If a screen, state or sheet is needed that is not on the canvas, it is designed on the canvas first, the founder approves it, then it is built. No screen is invented in code.
2. **Canvas = spec.** Before building a screen, re-read its board on the canvas (it may have been edited). Spacing, copy, order of menu items and colors come from the board, the Design language board and the Menus board.
3. **System components only** (Design language principle 01). A custom view is allowed only where the board needs something SwiftUI does not ship (category color chips, the save-status block).
4. **Every phase ends buildable** on the iOS 26.2 simulator, both targets (app + ShareExtension), and is committed.
5. Work happens on `main`, one commit per phase, so any phase can be reverted on its own.

## 1. Facts about the current project (checked 2026-10-22)

| Item | Today |
|---|---|
| UI | SwiftUI, MVVM, iOS deployment target **26.2**, Xcode 26.2, Swift 5 mode |
| Storage | Core Data in App Group `group.com.hiren.LinkManager`, single **unversioned** model `LinkManager.xcdatamodel` |
| Entities | `Content` (link), `Category` (auto-made from domain, one per link), `LinkGroup` (user folders, many per link) |
| Dependencies | Kingfisher (image loading), Lottie (splash + save animations) |
| Share extension | UIKit `ShareViewController`, saves instantly with no category, Lottie success/fail overlay, multi-link selection view |
| Project format | Xcode 16+ synchronized folders: new files on disk join the app target automatically; extension membership is a list in `project.pbxproj` |
| App Review risk found | `ShareExtension/Info.plist` uses `NSExtensionActivationRule = TRUEPREDICATE`. Apple rejects this for shipping apps; it must be replaced with a real rule (phase 6) |
| Model bug found | v1's `Content.groups` / `LinkGroup.links` inverses point at the wrong entities. Effect: v1 stored at most **one group per link**, and Core Data's automatic upgrade **crashes** on any schema change ("Unsupported relationship migration"). Handled in P1 by `LegacyStoreMigrator` (copy, not automatic upgrade); v2 has correct inverses. |
| Other issues found | Thumbnails stored as absolute file URLs (breaks if container path changes); Google favicon service sends every domain to Google; Onboarding built but never shown; 2 s splash screen |

## 2. Decisions

**Already decided by founder (from design review):**
- 3 tabs: Home (recent links by day), Categories (Reminders style, name + count), Favorites; separate glass **+** button.
- Categories are **user-managed**: built-in set (Social media, News, Recipes, Learning, Travel, Shopping, Work, + Entertainment, Health in Suggested), custom categories with color + icon, reorder, delete (built-ins too, re-addable from Suggested).
- **No platform/domain auto-categories.** A link without a category is **Unsorted**.
- Groups concept is merged into Categories (one link → one category; Favorites is separate).
- Share extension: pick a category in the sheet (last used preselected), no "new category" inside the extension, same sheet morphs into Saved / Couldn't save.
- Apple-native look per Design language board; remove splash, Lottie, rounded fonts, custom shadows, uppercase pills, Google favicons.

**Decided 2026-10-22 (founder accepted all three recommendations):**
1. **Existing data on test devices.** **Chosen: (a)** migrate — groups become categories (a link in several groups goes to the first one), old domain categories are dropped so those links become Unsorted. (b) Wipe the store (only if the app was never given to anyone).
2. **Kingfisher.** **Chosen:** remove it; thumbnails are local files, a 60-line loader with `NSCache` is enough. Keep only if a remote image need appears.
3. **The + button.** **Chosen: (a)** keep today's trick (a 4th `Tab` with `role: .search` renders as the separate glass circle) and set its VoiceOver label to "New link"; verify on device. (b) Custom overlay button with `.glassEffect()` if (a) reads badly in VoiceOver.

## 3. Target architecture

```
Link Manager/
  App/            LinkManagerApp.swift (no splash; Welcome as fullScreenCover on first launch)
                  RootTabView.swift
  Model/          LinkManager.xcdatamodeld (v1 + v2), Content+, Category+, CategoryPalette.swift, SymbolCatalog.swift
  Data/           PersistenceController (shared), CategoryStore, LinkStore, LinkSaver (shared with extension),
                  MetadataService (LPMetadataProvider only), ThumbnailStore (filename-based), Migration v1→v2
  Features/
    Home/         HomeView, DaySectioning
    Categories/   CategoriesView, CategoryDetailView, CategoryEditorSheet (new + edit), CategoryMenu
    Favorites/    FavoritesView
    Links/        LinkDetailView, EditLinkSheet, MoveToCategorySheet, NewLinkSheet, MultiLinkPicker, SelectionBar
    Welcome/      WelcomeView
  Components/     LinkRow, CategoryIcon, CategoryChip, CategoryChipPicker, SaveStatusView, Thumbnail
ShareExtension/   ShareViewController (thin host) → ShareRootView (picking / multi / saving / saved / failed)
```

### Data model v2 (new model version, lightweight migration)

| Entity | Change |
|---|---|
| `Category` | add `symbolName` (SF Symbol), `colorName` (palette key), `sortOrder` (Int32), `builtInKey` (String, nil for custom), `createdAt`. Drop use of `thumbIcon`. |
| `Content` | keep fields; `subtitle` becomes the **note**; add `favoritedAt` (for "date favorited" sort); thumbnail fields store **file names**, not absolute URLs |
| `LinkGroup` | v1 groups are converted to categories by `LegacyStoreMigrator` (no groups are copied). The entity stays in v2 only so today's Groups screens still compile; it is removed with model v3 in P8. |
| Unsorted | not a row — it is `category == nil`. Deleting a category with "keep links" uses the existing Nullify rule. |

Shared state for the extension: last-used category id in `UserDefaults(suiteName: appGroup)`.

### Screen map (canvas board → SwiftUI)

| Canvas board | SwiftUI | Status |
|---|---|---|
| Home | `HomeView` + `LinkRow` — `List(.insetGrouped)`, sections Today / Yesterday / This week / Earlier, `.searchable` | rewrite of HomeView |
| Categories | `CategoriesView` — 2 tiles (All links, Unsorted) + "My categories" list | new (replaces GroupListView) |
| Favorites | `FavoritesView` — chips filter + list | rewrite |
| Category detail | `CategoryDetailView` — header icon, search, list, swipe Move/Delete | new (replaces GroupDetailView) |
| New link sheet | `NewLinkSheet` — paste, preview, `CategoryChipPicker`, note, favorite toggle | replaces AddLinkView |
| Edit categories | `CategoriesView` in edit mode (`.onMove`, `.onDelete`) + Suggested section | new |
| Link detail | `LinkDetailView` — image, title, category row, note, URL copy, Open/Share/Delete | rewrite |
| Edit link | `EditLinkSheet` | rewrite of EditLinkSheet |
| Move to category | `MoveToCategorySheet` (single and bulk) | replaces AddToGroupPickerSheet |
| Select links | selection mode in Home/Category/Favorites + `SelectionBar` (Favorite, Move, Delete) | rewrite |
| Favorite by swipe / Long-press menu | `.swipeActions` + `.contextMenu` on `LinkRow`, order from Menus board | rewrite |
| New category | `CategoryEditorSheet` — name, 12 colors, 18 symbols | new |
| Category menu | toolbar `Menu` in CategoryDetailView | new |
| Delete category | `.confirmationDialog` with keep / delete links | new |
| Welcome | `WelcomeView` (fullScreenCover, `@AppStorage("hasSeenWelcome")`) | replaces OnboardingView |
| Empty home | `ContentUnavailableView` | new |
| Share: sheet, save, several links, saved, couldn't save | `ShareRootView` states + `SaveStatusView` | rewrite of extension UI |

### Removed

`SplashScreenView`, Splash color assets, `OnboardingView`, `LottieView`, `AnimationManager`, `Lotties/`, `StatusAnimationView`, `ShimmerView` (use `.redacted(reason: .placeholder)`), all `Views/Groups/*`, `LinkGroupViewModel`, `LinkCardView`, `AddLinkView`, domain-category code in `LinkViewModel` (`getOrCreateCategory`, `sanitizeDomains`, `checkAndDeleteEmptyCategory`), Google favicon fallback, Lottie package, Kingfisher package (if decision 2 = remove).

## 4. Phases

Each phase: build both targets → run on simulator → founder can look → commit.

| # | Phase | Work | Done when |
|---|---|---|---|
| P0 | Setup | Convert model to `.xcdatamodeld` (v1 = today), folders per §3, no behavior change | App runs exactly as today |
| P1 ✅ | Data layer | Model v2, `LegacyStoreMigrator` (v1 → v2 by copying, run before the store opens, in app and extension), built-ins seeded once on launch, `CategoryStore`, `LinkStore`, `LinkSaver`, `URLExtractor`, `ThumbnailStore`, `LinkDay`, `MetadataService` without Google; old `LinkViewModel` no longer makes domain categories | 28 unit tests pass; simulator's v1 store upgraded with no crash |
| P2 ✅ | App shell | `RootTabView` with Home / Categories / Favorites + glass + (`role: .search` tab, labelled "New link"), splash and unused Onboarding removed, launch screen color `LaunchBackground` (= Home background), accent `#0071E3` / dark `#0A84FF` | Tabs switch; + opens New link from any tab and returns to that tab. Categories tab is a placeholder until P4 |
| P3 ✅ | Links | `LinkRow`, Home (day sections, search, sort), Link detail, Edit link, Move to, swipe + context menu (Menus board order), selection mode + bar, empty state | All row actions work from Home |
| P4 | Categories | Categories tab, Category detail + menu, edit mode (reorder/delete/Suggested), Category editor (new + edit), delete dialog | Create → reorder → delete (both ways) → re-add built-in works |
| P5 | New link + Favorites | `NewLinkSheet` (single + several links via `MultiLinkPicker`), Favorites tab with chips | Paste text with 3 links → choose → saved to chosen category |
| P6 | Share extension | `ShareRootView` (SwiftUI), category chips with last used, several-links flow, Saved / Couldn't save per Menus board timings + haptics, background context save, **real activation rule** (`NSExtensionActivationSupportsWebURLWithMaxCount = 20`, `NSExtensionActivationSupportsText`), drop Lottie from extension | Share from Safari, YouTube, Notes (text with links) on device; extension memory stays well under limit |
| P7 | First launch | `WelcomeView`, "How to save from other apps" help sheet (needs a canvas board first — rule 0.1) | Fresh install shows Welcome once |
| P8 | Cleanup | Delete everything in "Removed", remove packages, update README / SCREEN_GUIDE | No references left; both targets build with zero warnings added |
| P9 | Verify | Dark Mode, Dynamic Type up to AX5, VoiceOver labels, 1,000-link performance, rotation off/on, small iPhone (SE) and Pro Max, side-by-side with every canvas board | Founder walkthrough sign-off |

**Rough effort:** P0–P2 ≈ 1 week, P3–P5 ≈ 2 weeks, P6 ≈ 1 week, P7–P9 ≈ 1 week, at ~25 h/week. About 5 weeks.

## 5. Tests to add (new test target `Link ManagerTests`)

- `CategoryStore`: seeding is idempotent; reorder persists; delete-keep moves links to Unsorted; delete-with-links removes them; deleted built-in appears in Suggested and re-adds with the same key.
- Migration v1→v2 on a fixture store: groups → categories, domain categories → Unsorted, no link lost.
- URL extraction from shared text (0, 1, many, duplicates).
- Day sectioning (Today / Yesterday / This week / Earlier) across midnight and time zones.
- `LinkSaver` used by both app and extension writes the same record.

## 6. Risks

| Risk | Mitigation |
|---|---|
| Model migration loses links on a test phone | Fixture test in P1; back up the App Group container before first run of v2 |
| `role: .search` + button reads as "Search" in VoiceOver | Decision 3 fallback to custom glass button |
| Share extension memory / launch time | Keep extension UI small, no image decoding beyond the one preview, no packages |
| Instagram previews often come back empty | Show the placeholder thumbnail and the domain; never treat it as a save failure (Menus board rule) |
| Scope creep during build | Rule 0.1 — new screens go through the canvas first |

## 7. Next step

P0 and P1 done. Until P3/P4 replace the screens, the old UI runs on the new data: category chips show the built-in categories, the Groups tab starts empty, and new links go to Unsorted. Next: P4 categories (Categories tab, category detail + menu, edit mode with reorder/delete/Suggested, delete dialog). The New/Edit category sheet and the category picker were pulled forward into P3 because Move to needs them.

Status 2026-10-22: P4 categories, P5 New link + share extension (P6), P7 Welcome built and checked on the simulator against the canvas. Lottie, Kingfisher, splash, groups removed. 41 tests pass. Left: update README/SCREEN_GUIDE, model v3 (drop LinkGroup), P9 (Dark Mode, Dynamic Type, VoiceOver, real-device share test, small iPhone).
