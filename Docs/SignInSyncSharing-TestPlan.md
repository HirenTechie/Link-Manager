# Test plan: sign-in, sync and shared folders

Covers the screens in the "Shared folders", "Sharing and invites", "Joining and access",
"Account", "One sign-in and sync" and "Onboarding" rows of the Link Manager App Design canvas.
The canvas board **Flow map** lists the same 8 flows used below.

How to use it:
- Every test has an ID. Write the test first (red), then the code (green), then tidy (refactor).
- Unit tests use Swift Testing (`@Test`, `#expect`), like `CategoryStoreTests`. No network.
- Firebase rules and functions are tested in the Firebase Emulator, never against the real project.
- UI flow tests use XCUITest with a fake backend, so they never depend on the internet.

---

## 1. What is tested where

| Layer | Tool | Speed | What it proves |
|---|---|---|---|
| Unit | Swift Testing | ms | Rules and decisions in plain Swift: merge, conflicts, roles, sync status, routing |
| Integration (app) | Swift Testing + in-memory Core Data + fake remote | < 1 s | Local store and sync engine work together; sign-in triggers sync |
| Integration (server) | Firebase Emulator + `@firebase/rules-unit-testing` | seconds | Security rules and Cloud Functions block every attack |
| UI flow | XCUITest + fake backend | minutes | The 8 flows on the Flow map work end to end |

Most tests are unit tests. Keep UI tests to one happy path per flow plus the riskiest branches.

---

## 2. Unit tests

### 2.1 Merge on sign-in — `SyncMerger`
| ID | Test | Expect |
|---|---|---|
| U-M1 | `emptyAccountTakesAllLocalLinks` | Account empty, phone has 62 → upload 62, download 0 |
| U-M2 | `emptyPhoneTakesAllAccountLinks` | Phone empty, account has 1,200 → download 1,200 |
| U-M3 | `sameURLBecomesOneLink` | Same URL on both → 1 link |
| U-M4 | `mergedLinkKeepsOlderDate` | Dates 1 Oct and 5 Oct → keeps 1 Oct |
| U-M5 | `mergedLinkIsFavoriteIfEitherWas` | Favorite on one side only → favorite |
| U-M6 | `urlsCompareAfterNormalising` | `https://Example.com/a/` equals `https://example.com/a` |
| U-M7 | `sameCategoryNameBecomesOneCategory` | "Recipes" on both → 1 category, links from both |
| U-M8 | `builtInsMatchByKeyNotName` | Renamed built-in still matches by `builtInKey` |
| U-M9 | `mergeIsIdempotent` | Merge twice → same result, no duplicates |
| U-M10 | `linkWithoutCategoryGoesToUnsorted` | Remote category missing → Unsorted |

```swift
@Test func sameURLBecomesOneLink() {
    let local = [Link.fixture(url: "https://a.com", savedAt: .oct(5))]
    let remote = [Link.fixture(url: "https://a.com", savedAt: .oct(1), isFavorite: true)]

    let merged = SyncMerger.merge(local: local, remote: remote)

    #expect(merged.count == 1)
    #expect(merged[0].savedAt == .oct(1))
    #expect(merged[0].isFavorite)
}
```

### 2.2 Conflicts between devices — `ConflictResolver`
| ID | Test | Expect |
|---|---|---|
| U-C1 | `latestEditWinsPerField` | iPhone edits title at 10:00, iPad at 10:05 → iPad title |
| U-C2 | `differentFieldsBothSurvive` | Title on iPhone, favorite on iPad → both kept |
| U-C3 | `deleteBeatsEdit` | Deleted on one, edited on other → deleted |
| U-C4 | `linkInDeletedCategoryMovesToUnsorted` | Category deleted, link added to it elsewhere → Unsorted |
| U-C5 | `clockSkewUsesServerTime` | Device clock 1 day ahead → server timestamp decides |

### 2.3 Sync status line — `SyncStatus`
Matches the status line under "Sync automatically" on the Account screen.

| ID | Auto sync | Connection | Pending | Expect text | Action |
|---|---|---|---|---|---|
| U-S1 | on | online | 0 | "Up to date · synced 2 min ago" | none |
| U-S2 | on | offline | 3 | "Waiting for internet…" | none |
| U-S3 | on | server error | 3 | "Couldn't sync…" | Try now |
| U-S4 | off | online | 5 | "5 changes not synced" | Sync now |
| U-S5 | off | online | 0 | "Synced just now" | none |
| U-S6 | off | offline, Sync now tapped | 5 | "You're offline. Try again when connected." | Try again |
| U-S7 | off → on | online | 5 | starts a sync immediately | — |
| U-S8 | any | — | 1 | `pending` is 1 change, not 1 link ("1 change") | — |

### 2.4 Sign-out decision — `SignOutDecision`
| ID | Test | Expect |
|---|---|---|
| U-O1 | `allSyncedShowsKeepOrRemove` | pending 0 → "Sign out?" alert with Keep / Remove |
| U-O2 | `unsyncedShowsWarningFirst` | pending 5 → "5 changes haven't synced" |
| U-O3 | `unsyncedOfflineHidesSyncButton` | pending 5, offline → no "Sync and sign out" |
| U-O4 | `signOutAnywayKeepsLinks` | "Sign out anyway" never deletes local links |
| U-O5 | `removeIsOnlyOfferedWhenSynced` | Remove never offered while pending > 0 |
| U-O6 | `signOutHidesSharedFolders` | After sign-out, shared folders hidden, own links stay (Keep) |

### 2.5 Sign-in routing — `SignInRouter`
| ID | From | Expect after sign-in |
|---|---|---|
| U-R1 | Onboarding | Getting your links → Home (Empty home if account is new) |
| U-R2 | Account | Syncing → Account (signed in) |
| U-R3 | Share a folder | Syncing → Share folder |
| U-R4 | Join a folder | Syncing → joined folder (or Join request sent) |
| U-R5 | Any, iPhone holds another account's links | "Links from another account" before Syncing |
| U-R6 | Any, same account as last time | No "another account" prompt |
| U-R7 | Cancelled Apple/Google sheet | Stay on the sign-in sheet, no error |
| U-R8 | Offline | "You're offline. Connect to the internet to sign in." |
| U-R9 | Returning user | "Last time you used Apple/Google" with that button highlighted |

### 2.6 Folder roles — `FolderPermissions`
One test per cell of the "Who can do what" table on the SharedSpec board.

| ID | Action | Owner | Admin | Can add links | View only |
|---|---|---|---|---|---|
| U-P1 | See approved links | ✓ | ✓ | ✓ | ✓ |
| U-P2 | Add link | ✓ approved | ✓ approved | ✓ pending | ✗ |
| U-P3 | Edit own title | ✓ | ✓ | ✓ | ✗ |
| U-P4 | Edit any title | ✓ | ✓ | ✗ | ✗ |
| U-P5 | Change URL | ✗ | ✗ | ✗ | ✗ |
| U-P6 | Approve / reject | ✓ | ✓ | ✗ | ✗ |
| U-P7 | Delete any link | ✓ | ✓ | ✗ | ✗ |
| U-P8 | Invite, let in | ✓ | ✓ | ✗ | ✗ |
| U-P9 | Change roles, remove | ✓ | ✓ (not owner) | ✗ | ✗ |
| U-P10 | Folder settings, stop sharing | ✓ | ✗ | ✗ | ✗ |
| U-P11 | Leave folder | hand over first | ✓ | ✓ | ✓ |

```swift
@Test(arguments: [Role.owner, .admin, .contributor, .viewer])
func onlyOwnerAndAdminCanApprove(role: Role) {
    #expect(FolderPermissions(role: role).canApprove == (role == .owner || role == .admin))
}
```

### 2.7 Link approval — `LinkApproval`
| ID | Test | Expect |
|---|---|---|
| U-A1 | `contributorLinkStartsPending` | approval on → pending |
| U-A2 | `ownerLinkStartsApproved` | owner/admin → approved |
| U-A3 | `approvalOffMeansApproved` | approval off → approved for everyone who can add |
| U-A4 | `pendingHiddenFromOthers` | Pending visible to author, owner, admins only |
| U-A5 | `rejectedVisibleOnlyToAuthor` | "Not approved" only for author |
| U-A6 | `noPreviewFetchWhilePending` | Metadata fetch not called for pending links |
| U-A7 | `approvedCannotGoBackToPending` | approved → pending is rejected |

### 2.8 Invites — `InviteValidator`
| ID | Test | Expect |
|---|---|---|
| U-I1 | `expiredInviteIsRejected` | Past `expiresAt` → "Invite can't be used" |
| U-I2 | `usedUpInviteIsRejected` | usedCount == maxUses → rejected |
| U-I3 | `turnedOffInviteIsRejected` | isActive false → rejected |
| U-I4 | `roleComesFromInviteNotFromApp` | Request says admin, invite says viewer → viewer |
| U-I5 | `ownerApprovalCreatesRequest` | Approve new people on → join request, not member |
| U-I6 | `alreadyMemberJustOpensFolder` | Member opens invite again → folder opens, count unchanged |

### 2.9 Link safety — `URLSafety`
| ID | Test | Expect |
|---|---|---|
| U-U1 | `onlyHttpAndHttpsAllowed` | `javascript:`, `tel:`, `file:` rejected |
| U-U2 | `lookalikeDomainShownAsPunycode` | `bооking.com` (Cyrillic) shows `xn--…` |
| U-U3 | `urlLongerThan2048Rejected` | 2,049 chars rejected |
| U-U4 | `newDomainInFolderGetsWarning` | First link from a domain → warning on approval card |

### 2.10 What goes online — `SharedLinkPayload`
| ID | Test | Expect |
|---|---|---|
| U-D1 | `payloadHasOnlyFiveFields` | Keys = url, title, addedById, status, createdAt |
| U-D2 | `favoriteIsNeverUploaded` | `isFavorite` stays on the phone |
| U-D3 | `thumbnailIsNeverUploaded` | No image data, no file name |

---

## 3. Integration tests

### 3.1 App: local store + sync engine (fake remote, in-memory Core Data)
| ID | Test | Expect |
|---|---|---|
| I-A1 | `signInStartsFirstSync` | Sign-in → sync runs → local and remote equal |
| I-A2 | `offlineChangesUploadWhenOnline` | 3 changes offline, go online → 3 uploads |
| I-A3 | `syncResumesAfterAppKill` | Kill mid-sync, relaunch → finishes, no duplicates |
| I-A4 | `autoSyncOffQueuesChanges` | Off → changes counted, nothing uploaded until Sync now |
| I-A5 | `sharedFoldersSyncEvenWhenAutoOff` | Auto off → shared folder link still uploads |
| I-A6 | `shareExtensionOutboxIsUploaded` | Extension saves to App Group → app uploads on launch |
| I-A7 | `largeFirstSyncKeepsAppUsable` | 5,000 links → UI thread never blocked > 100 ms |
| I-A8 | `expiredLoginSignsOutAndKeepsLinks` | Token revoked → signed-out state, links kept |
| I-A9 | `removedMemberCacheIsCleared` | Removed from folder → its links gone from this phone |
| I-A10 | `rejectedOfflineWriteRollsBack` | Write denied after reconnect → link removed, message shown |
| I-A11 | `v2StoreMigratesBeforeSync` | Old v2 store → migrates, then syncs without loss |

### 3.2 Server: security rules (Firebase Emulator)
Every one of these must **fail** (assertFails), except where marked.

| ID | Attempt | Expect |
|---|---|---|
| I-R1 | Stranger reads a folder | denied |
| I-R2 | Stranger lists all folders | denied |
| I-R3 | Contributor writes `roles` / `memberIds` | denied |
| I-R4 | Contributor creates link with `status: approved` | denied |
| I-R5 | Contributor updates own link to approved | denied |
| I-R6 | Anyone changes `savedLinkUrl` after create | denied |
| I-R7 | `addedById` set to someone else | denied |
| I-R8 | Viewer adds a link | denied |
| I-R9 | `javascript:` URL | denied |
| I-R10 | Title over 300 chars / extra fields | denied |
| I-R11 | Client writes `invites`, `members`, `joinRequests` | denied |
| I-R12 | Query without status filter by contributor | denied |
| I-R13 | Owner approves a pending link | **allowed** |
| I-R14 | Contributor adds a pending link | **allowed** |
| I-R15 | Member reads approved links | **allowed** |

### 3.3 Server: Cloud Functions (Firebase Emulator)
| ID | Test | Expect |
|---|---|---|
| I-F1 | `acceptInvite` without login | rejected |
| I-F2 | `acceptInvite` without App Check | rejected |
| I-F3 | 10 phones accept a 1-use invite at once | exactly 1 joins |
| I-F4 | `removeMember` by a contributor | rejected |
| I-F5 | `removeMember` by admin on the owner | rejected |
| I-F6 | `deleteAccount` with owned folder | ownership passes to oldest admin |
| I-F7 | 6 invite attempts in a minute | 6th rate-limited |

---

## 4. UI flow tests (XCUITest, fake backend)
One test per Flow map flow, plus the riskiest branch.

| ID | Flow | Steps | Expect |
|---|---|---|---|
| F-1 | First launch | Welcome → Continue with Apple → Getting your links → Start | Home shows synced links |
| F-1b | First launch, skip | Welcome → Not now | Empty home, Categories avatar shows signed out |
| F-2 | Sign in later | Categories avatar → Sign in → Continue with Google | Syncing → Account shows "Signed in with Google" |
| F-2b | Other account's links | Sign in as a different user | "Links from another account" before Syncing |
| F-3 | Share a folder | Category ⋯ → Share folder → Invite people → Share invite link | Share sheet opens with link |
| F-3b | Share while signed out | Category ⋯ → Share folder | Sign in sheet first, then Share folder |
| F-4 | Join | Open invite URL → Join folder | Folder appears under Shared with me |
| F-4b | Join, approval on | Open invite → Ask to join | Join request sent |
| F-4c | Join, old link | Open expired invite | Invite can't be used |
| F-5 | Approve | Member adds link → owner opens Waiting for approval → Approve | Link visible to all |
| F-6 | Remove member | People → Rahul → Remove | Rahul's app: No longer have access |
| F-6b | Leave | Member: People → Leave folder | Folder gone from Shared with me |
| F-7 | Sync off | Account → Sync automatically off → add link → Sync now | "Synced just now" |
| F-8 | Sign out | Account → Sign out → Keep my links here | Account (signed out), links still on Home |
| F-8b | Sign out unsynced | Sync off, add link → Sign out | Unsynced warning → Sign out anyway → links kept |

---

## 5. Edge cases (and the test that covers each)

| # | Situation | Expected behaviour | Test |
|---|---|---|---|
| E1 | Sign-in sheet cancelled | Nothing happens | U-R7 |
| E2 | No internet at sign-in | Offline message, retry | U-R8 |
| E3 | Apple before, Google now | Separate account; sheet shows "Last time you used Apple" | U-R9 |
| E4 | Different person signs in | Ask: add links or remove from this iPhone | U-R5, F-2b |
| E5 | Same URL on phone and account | One link | U-M3 |
| E6 | Same category name | One category | U-M7 |
| E7 | Edited on two devices | Latest edit per field | U-C1, U-C2 |
| E8 | Deleted on one, edited on other | Delete wins | U-C3 |
| E9 | Category deleted elsewhere | Link to Unsorted | U-C4, U-M10 |
| E10 | App killed while syncing | Resumes, no duplicates | I-A3 |
| E11 | Thousands of links on first sync | Background, app usable | I-A7 |
| E12 | Auto sync off | Changes counted, Sync now | U-S4, I-A4 |
| E13 | Auto sync off, shared folder | Still syncs | I-A5 |
| E14 | Sign out with unsynced changes | Warning; links never lost | U-O2–U-O5, F-8b |
| E15 | Login expired / app removed from Apple ID | Signed-out banner, links kept | I-A8 |
| E16 | Share Extension save | Outbox, uploaded later | I-A6 |
| E17 | Invite forwarded to strangers | Expiry, use limit, owner approval | U-I1–U-I5 |
| E18 | Same invite tapped on 10 phones | Only allowed uses join | I-F3 |
| E19 | Member removed while offline with new links | Write rejected, "couldn't be saved", Move to Unsorted | I-A10 |
| E20 | Removed member's cache | Cleared | I-A9 |
| E21 | Phishing or look-alike link | Domain first, punycode, new-domain warning | U-U1–U-U4 |
| E22 | Pending link from unknown site | No preview fetch (no IP leak) | U-A6 |
| E23 | Approved link URL swapped later | Impossible: URL can't change | U-P5, I-R6 |
| E24 | Viewer opens link detail | No Edit title | U-P3 |
| E25 | Owner leaves | Must hand over first | U-P11 |
| E26 | Member opens an invite again | Just opens folder | U-I6 |
| E27 | Device clock wrong | Server time decides | U-C5 |

---

## 6. TDD order (write these tests before the code)

| Phase | Build | Write first |
|---|---|---|
| 1 | URL rules, payload shape | U-U1–U-U3, U-D1–U-D3 |
| 2 | Roles and approval | U-P1–U-P11, U-A1–U-A7 |
| 3 | Security rules | I-R1–I-R15 (all fail before rules exist, then pass) |
| 4 | Merge and conflicts | U-M1–U-M10, U-C1–U-C5 |
| 5 | Sync engine + status | U-S1–U-S8, I-A1–I-A7 |
| 6 | Sign-in routing and sign-out | U-R1–U-R9, U-O1–U-O6, I-A8 |
| 7 | Invites and functions | U-I1–U-I6, I-F1–I-F7 |
| 8 | Screens | F-1 … F-8b |

Rule for every phase: a failing test exists before any production code for it, and the
rules tests (phase 3) run before every rules deploy.

---

## 7. Design review fixes (from the flow audit)

These were found by mapping every link on the canvas and are already fixed in the design:

1. Sharing had no entry point → **Category ⋯ → Share folder** added (opens the sign-in sheet first if signed out).
2. Members saw owner controls → new **People (as a member)** screen with **Leave folder**.
3. Signed-out Account went back to the signed-in Categories → now goes to **Categories (signed out)**.
4. Main Categories tab had no way to Account → avatar button added.
5. View-only members saw **Edit title** → hidden for View only.
6. "Ask to join" path missing → Join invite shows **Ask to join** when the owner approves new people.
7. Event-only screens had no explanation → titles now say when they appear.
8. Account screens split over two rows → one **Account** row; sign-in sheet and sync in the next row.
