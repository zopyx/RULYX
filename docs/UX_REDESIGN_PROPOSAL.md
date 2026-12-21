# RULYX — New UX Approach (Proposal, no code)

Status: proposal for discussion. No implementation implied.

---

## 1. Diagnosis: what is wrong with the current UX

RULYX today is organised around the Bluesky API surfaces, not around the
moderator's job. Consequences:

1. **Seven root destinations** (Moderation, Timeline, Notifications, Chat, Info,
   Settings, Accounts) sit in one tab bar. Settings and Accounts are
   configuration surfaces competing with daily-work surfaces; Timeline,
   Notifications and Chat are three separate feeds with no relationship to the
   moderation work they trigger.
2. **The moderation job is split across surfaces.** Dashboard stats, operation
   log, lists, members, comparisons, snapshots, search, auto-block rules and
   action presets are all reachable but never assembled into one flow. A
   moderator who sees a bad post has to: remember the handle, leave Timeline,
   open Moderation, find the right list, search the handle, add the member.
3. **Account context is invisible.** Writes use the active account, reads use
   the preferred search account, switching is a hidden double-tap on the
   account tab and a separate sheet. Users cannot see "who am I acting as" and
   "who am I searching as" while looking at data, which is the most common
   source of wrong-account mistakes.
4. **Bulk operations are immediate and opaque.** Each tap tends to fire a
   network mutation; there is no staging area, no preview of the exact
   per-account effect, and undo is rare or per-item.
5. **Modal stacking and duplicated controls.** Nested sheets (picker → search →
   confirm), list controls repeated in header sections, and different action
   affordances in list vs. profile vs. search results.

The proposal below keeps everything the app can do today, but changes the
organising principle from "API surfaces" to "moderation loop".

---

## 2. Guiding principle

**One loop, four verbs: Triage → Curate → Investigate → Configure.**

Every screen belongs to exactly one of these verbs. Features never appear in
two roots. Feeds (Timeline, Notifications, Chat) are not destinations; they
are signal sources that flow into Triage.

Success criterion: from *seeing* a problem to *acting* on it (block, mute, add
to list, report) in at most three taps, without leaving the item.

---

## 3. New information architecture

Four root tabs instead of seven. Same floating glass tab bar, same
`.toolbarTitleDisplayMode(.inline)` conventions, same accessibility rules.

| Tab | Verb | Contains | Absorbs |
|-----|------|----------|---------|
| **Triage** (default) | Act | Attention queue, review cards, operation log summary, undo bar | old Dashboard, Notifications feed signals, mentions of muted words, timeline quick actions |
| **Lists** | Curate | Lists as workspaces: members, staged diff, snapshots, bulk apply | old Moderation tab + ListDetail tabs |
| **Lookup** | Investigate | Search (handles, posts, media), profile dossiers, thread/timeline reading, chat reading | old Info tab, Timeline, Chat, CustomSearch, MentionsSearch, MediaBrowser |
| **Me** | Configure | Accounts + preferred search, action presets, auto-block rules, muted words, cache/data, about, diagnostics | old Settings, Accounts, HTTPDebug, AI model management |

Rationale:

- Triage is the only tab that produces destructive actions by default, so the
  home screen is the job, not a directory.
- Lists stays a peer of Triage because list building is a long-running
  planning activity, not a quick decision.
- Lookup is the single read-only surface; it never mutates without opening a
  confirmation sheet. Reading gets one predictable place regardless of whether
  the content came from a timeline, a mention, a DM or a search.
- "Me" removes two tabs (Settings, Accounts) that are visited rarely but
  occupied prime tab real estate.

---

## 4. Account lens: make context explicit everywhere

A persistent **account lens** replaces all hidden account logic:

- Top-leading toolbar chip on every root and every profile:
  avatar + colour ring of the **acting account** (writes).
- When the **search account** differs, the chip shows a second, muted avatar
  or a small badge: "Acting as @a · Reading as @b". Tapping opens one sheet
  with two rows — Acting as / Reading as — each a list of accounts.
- Switching the acting account goes through the existing single
  `AccountStore.switchAccount` path (state-reset contract unchanged). The
  proposal only changes *discoverability and visibility*, not the reset
  mechanism.
- Every action sheet header states "This will be performed as @handle" so the
  performing identity is visible at the moment of confirmation.
- The hidden double-tap quick-switch is removed from the UI (gesture can stay
  as a power-user shortcut, undocumented).

---

## 5. Triage — the new home

Triage is an inbox with an explicit queue and an explicit zero state.

### 5.1 Layout (top to bottom)

1. **Lens chip row** — acting/reading account, plus a scope filter:
   All · Mentions · Notifications · Timeline · Chat · Blocked-word hits.
   Scope is a segmented chip row, not a tab.
2. **Attention queue** — one card per item needing a decision, newest first,
   grouped by "Needs a decision" and "FYI". Each card:
   - author (avatar, handle, current relationship badges: blocked, muted,
     listed, follows-you)
   - the triggering content (post excerpt, mention, DM, notification text)
   - primary actions inline: Block, Mute, Add to list, Report, Open dossier
   - "Why am I seeing this?" line (e.g. "Matches muted word: …", "New
     follower", "Mentioned you")
3. **Decision mechanics**
   - Swipe right: dismiss (kept in "FYI"); swipe left: primary preset action.
   - Tap an action = immediate action + **undo toast for 5 seconds** with the
     exact effect ("@x.hbs blocked by @a"). Undo issues the inverse mutation
     and records both in the audit log.
   - Batch mode: long-press or "Select" to multi-select cards; a bottom tray
     shows "N items staged"; one apply button confirms the whole batch with a
     preview sheet listing every mutation per account.
4. **Today digest** — collapsed summary at the bottom: items processed,
   actions by type (the old Dashboard chart), recent operation log (last 10),
   top moderated accounts. Full audit log via a row.
5. **All clear state** — when the queue is empty, the screen shows the digest
   plus "All clear" and a refresh affordance; no blank `ContentUnavailableView`.

### 5.2 What feeds the queue

- Notifications, mentions, muted-word hits, chat messages from non-followed
  or flagged accounts, new followers (optional rule), and manual "send to
  triage" from a timeline post (long-press → Triage / Add to list).
- Each source is a toggle in Me → Behavior so users can silence noise.

---

## 6. Lists — plan first, apply once

Lists are worked on as workspaces with a two-layer model:

- **Live state**: what the server currently has.
- **Draft state (staging)**: local pending additions/removals.

Changes never fire one-by-one. Every add/remove mutates the draft, and a
persistent bottom bar shows "N staged · M removals". "Review & Apply" opens a
single confirmation sheet:

- grouped per account when multiple acting accounts are involved
- shows exactly which handles are added/removed and why (manual, bulk paste,
  import, snapshot restore, diff)
- applying runs through the existing ActionQueue with progress and failures
  listed per handle; successful items collapse, failures stay retryable.

Inside a list, the current Comparison / Members / Snapshot / Search sections
become four segments in one scrolling screen (same order), with:

- list header: name, member count, subscriber count, ownership badge, sync
  status
- one primary action per state: "Add members" (members segment), "Restore"
  (snapshot), "Apply changes" (diff)
- creating a list and adding the first members in one flow (name, description,
  paste handles, preview, create + add staged in one apply step), reachable
  from Lists root with a `+` button.

List templates, import and merge become rows inside a "List tools" group at
the bottom of the list detail, not top-level screens.

---

## 7. Lookup — one investigation surface

A single screen with a search field pinned at the top (the manual-field
pattern already used in `GIFPickerView`) and a segmented scope:

**People · Posts · Media · Threads · Chats**

- People results open a **profile dossier** (push navigation, not sheet):
  - Header: avatar, name, handle, badges, relationship row (Following /
    Follower / Blocked / Muted / Listed on N lists)
  - Sticky action bar: Block · Mute · Add to list · More (Report, Copy,
    Share) — the same component everywhere in the app
  - Sections in one scroll: Overview (bio, counts, labels, moderation),
    Lists (memberships + owned + subscribed), Posts, Media, Audit (handle
    history).
- Posts/Threads use a compact row: author, excerpt, age, one-tap "Triage"
  and "Add to list"; tapping opens the thread view.
- Media opens the existing grid/browser.
- Chats open conversations; a conversation row offers "Open dossier" for the
  peer.
- Timeline and Notifications browsing live here as feed scopes (or as pinned
  shortcuts on Lookup), keeping `.refreshable` pull-to-refresh.

Profile replacement everywhere: tapping a handle in Triage, Lists, Search or
Chat always pushes the same dossier. One profile screen, one action bar.

---

## 8. Me — configuration grouped by intent

Sections:

1. **Accounts** — account cards with avatar/colour, active and reading
   markers, add account, remove, set as reading account.
2. **Moderation behavior** — action presets (what swipe-left does), auto-block
   rules, blocked-word rules, triage sources toggles.
3. **Content** — muted words, language, appearance (density, colour scheme).
4. **Data & privacy** — cache sizes and clear buttons, audit log export,
   URL/HTTP debug summary.
5. **About & diagnostics** — version, build, privacy info, performance overlay
   toggle, request log, AI model management.

Everything currently in Settings, Accounts, Info and debug views is preserved
verbatim; only the entry points merge.

---

## 9. Interaction standards applied everywhere

- **Action model**: every destructive or remote mutation is either undoable
  for 5 s or staged in a batch preview. No silent one-tap mutations.
- **Confirmation sheets**: one shared anatomy — who is acting, what will
  change (exact counts and handles), primary confirm, cancel; never nested
  more than one sheet deep.
- **Navigation**: push for detail (profile, thread, list), sheets only for
  pickers and confirmations. Inline expansion replaces nested sheets.
- **Consistent components**: one list-picker sheet (with search + create
  list inline), one handle row, one profile action bar, one empty state, one
  undo toast.
- **Density**: comfortable / compact toggle in Me → Content; compact reduces
  row height and shows handles monospaced, for power moderators.
- **Feedback**: haptics on action success/failure, optimistic UI with
  rollback on error, toasts carry the account that acted.
- **Accessibility & i18n**: unchanged rules — dynamic type, VoiceOver labels
  on icon-only controls, RTL via localization manager, all strings in the 16
  bundles, no native `String(localized:)`.

---

## 10. Visual direction

Not a rewrite: keep sky-blue accent, liquid-glass floating tab bar, inset
grouped lists on iOS settings-like screens, card-based surfaces with 16 pt
corner radius and subtle separators.

Changes:
- Triage cards use semantic colour only for risk: neutral card, red left
  accent for block-level, orange for mute-level, grey for FYI.
- Badges become small outlined pills (Blocked, Muted, Listed, Follower).
- Account identity colour ring reused on avatars in lists and cards.
- Motion: card removal slide + haptic, staged-count badge bump, apply-sheet
  collapse on success. All motion respects Reduce Motion.

---

## 11. Migration & rollout

1. **Phase 0 — instrumentation**: log tab switches, actions per moderated
   item, time-to-action, draft-vs-immediate usage. Baseline.
2. **Phase 1 — shell**: new 4-tab shell behind a beta flag; old 7-tab
   structure available from Me → About → "Classic navigation" during the
   beta.
3. **Phase 2 — Triage**: attention queue with mentions/notifications/muted
   words first; timeline/chat sources after; undo + staging.
4. **Phase 3 — Lists**: draft/apply model on top of existing ActionQueue;
   list tools regrouped.
5. **Phase 4 — Lookup**: dossier + unified action bar; remove duplicate
   profile entry points; move timeline/chat/search under Lookup.
6. **Phase 5 — Me & cleanup**: merge Settings/Accounts/Info; remove flag and
   classic navigation.

Acceptance checks per phase: existing 16-language coverage passes,
translation validation passes, no regression in account-switch reset
contract, all destructive paths are undoable or staged, action reachable in
≤ 3 taps.

---

## 12. What this explicitly does NOT change

- Bluesky API usage, caching, account-switch reset contract, keychain
  storage, moderation rules engine.
- Localization architecture and key conventions.
- iPhone-only layout, floating glass tab bar style, navigation conventions
  from AGENTS.md (toolbar close button, inline title display).
- Feature set: every current feature has a home in the new IA.

---

## 13. Implementation status (branch `feature/ux-redesign`)

Shipped in the first implementation pass:

- Four-root shell — Triage, Lists, Lookup, Me — with persisted tab migration
  from the old seven-tab layout (`WorkspaceTab(storedValue:)`).
- Triage root with scope chips (All / Mentions / Activity / Followers),
  decision cards, inline Block · Mute · Add to list · More, five-second undo
  with inverse API calls, local dismiss, digest (today's handled count, queue
  size, latest operation) and empty / no-account states.
- Account lens: toolbar chip showing acting + reading account, lens sheet with
  "Acting as" (switch via `AccountStore.switchAccount`) and "Reading as"
  (`preferredSearchAccountID`), plus lens chip on all four roots.
- Lookup root: Search / Timeline / Chat scopes sharing one navigation stack
  (`CustomSearchView`, embedded `TimelineTab` and `ConversationListView`).
- Me root: accounts with Acting/Reading pills, manage accounts, action presets,
  moderation rules, settings and about pushed into one navigation stack.
- Preview client supplies deterministic Triage notifications and posts for
  previews and UI tests; push permission prompt skipped under `--uitesting`.
- Localization: 61 new keys in all 16 language bundles, xcstrings synced and
  validated. Unit + UI tests updated and extended (block + undo, lens sheet,
  Lookup scopes).

Still open (next phases of this proposal):

- Lists staging: draft add/remove with a staged bar and "Review & Apply"
  confirmation sheet (list detail still applies bulk actions immediately).
- Profile dossier consolidation: unified sticky action bar and section layout
  (current `BlueskyProfileView` is reused unchanged).
- Triage multi-select / batch staging tray, muted-word hits as a Triage source,
  and timeline "Send to Triage".
- Density switch and onboarding copy refresh for the new roots.
