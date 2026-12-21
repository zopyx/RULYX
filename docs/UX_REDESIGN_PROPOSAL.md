# RULYX — UX Overhaul Concept (Visual Polish Only)

Status: proposal, no app code changed.
Scope: **visual and interaction polish only**. Same seven tabs, same screens, same data,
same actions, same localization keys, same accessibility identifiers. Nothing here adds,
removes, moves or renames a feature.

Mockups: `docs/mockups/` — `00-overview.png` (contact sheet), `01`–`10` screen PNGs,
`index.html` gallery, `README.md` legend.

---

## 1. Why this pass

The app already has a solid feature surface and a small design vocabulary — `Color+RULYX`,
`GlassSupport`, `AppStyling`, `AccountSummaryCard`, `FloatingGlassToolbar`, `StatePanels`.
What it does not have is a **single visual system applied consistently**. The polish gap is
visible in the source, not a matter of taste:

| Area | Today in the code | Effect on screen |
|------|-------------------|------------------|
| Surface languages | `InfoView` builds `.ultraThinMaterial` cards on a background gradient, `ListsView` uses an inset-grouped `List` with gradient cards inside list rows, `AccountTabView` / `SettingsView` are plain default list rows, `ListDetailView` mixes cards and list sections | Four card idioms side by side; the eye has to re-learn the hierarchy on every tab |
| Brand gradient inflation | `AccountSummaryCard` (`.cardAccentGradient`) + four `relationshipRow` tiles (`.cardSurfaceGradient`, blue border, blue chevron) all stacked at the top of Moderation home | Five blue-tinted surfaces compete above the fold; the account identity no longer reads as the anchor |
| Colored text as hierarchy | `ListRowView` renders list names in `Color.skyPrimary`; relationship counts are blue; chat bubbles use a third blue (`chatBubbleOutgoing`) | Accent loses its meaning ("tappable") because it is also used for static labels and numbers |
| Typography | Mix of `appFont(.heading/.statistic)`, ad-hoc `.font(.subheadline.weight(.semibold))`, hard-coded `.font(.system(size: 48))` in empty/error stacks (`ConversationListView`), `size: 20` tab icons | Inconsistent weights and sizes for the same roles; counts not tabular; dynamic type coverage uneven |
| States | `ContentUnavailableView`, hand-built `VStack` empty/error blocks with 48 pt symbols, `LoadingPanel` spinner, skeletons only in timeline/notifications | Three different visual languages for the same three states |
| Floating chrome | `FloatingGlassToolbar` shows icon **and** caption in every slot (seven slots, captions at `.caption2` with `minimumScaleFactor(0.7)`), `TimelineComposeFAB` is a flat blue circle with a hard shadow, `new posts` banner is styled separately | The bar is dense and the labels read as tiny next to the glass capsule; the FAB looks detached from the glass language |
| Detail screens | `ListDetailView`, `BlueskyProfileView` open on raw content; `ListDetailHeaderSection` has no visual anchor card; profile header is functional, not elevated | Detail screens feel like lists, not destinations |

The proposal fixes these without touching behaviour.

---

## 2. Non-goals (hard constraints)

- No new tabs, screens, actions, buttons, settings or data fields.
- No information-architecture change: 7 destinations stay 7, navigation stacks and sheets unchanged.
- No renamed or removed localization keys. No new keys required (optional: only if a screen shows a
  visual section label that already exists in `en.json`).
- No change to account semantics: read operations use `preferredSearchAccount`, mutations use
  `activeAccount` (see AGENTS.md), and no account-switch reset contract is touched.
- No behavior change in caching, polling, or request code.
- Keep every `accessibilityIdentifier` (`tab-*`, `account-add-first`, `list-row-*`, `Close`, …),
  every VoiceOver label/hint and every Reduce Motion / Reduce Transparency branch.
- iPhone only, iOS 17+ with iOS 26 Liquid Glass where available (existing `#available(iOS 26, *)`
  gates stay).

---

## 3. Pillars of the new look

### 3.1 One surface system: canvas → card → tile

Every screen sits on the grouped canvas (`#F2F2F7` / dark `#0A0B0E`). Content lives in
**cards**: white (`#FFFFFF` / dark `#15171C`), radius 18, 1 px hairline border
(`rgba(60,60,67,.08)` light / `rgba(255,255,255,.07)` dark) and two-layer soft shadow
(`0 1px 2px` + `0 10px 24px`). Inside a card, **inset tiles** (`#F4F5F8` / `#1C1F26`) hold
secondary information (icons, counts, related-post previews).

- Replace the `.ultraThinMaterial` cards in `InfoView` with real cards on the canvas.
- Replace `AppCardStyle`'s flat fill with this card recipe (extend the existing modifier rather
  than introduce a competing one) and use it for every grouped container.
- Material / glass is **no longer used for content**; it is reserved for floating chrome
  (3.5). This also removes a blur layer per card — a small scroll win on older devices.

### 3.2 Calm hierarchy: one hero, one metric block, grouped rows

- **Hero per screen.** The account identity (`AccountSummaryCard`) keeps a faint brand wash
  (radial accent 12 % → transparent) and a 54 pt avatar with a tint ring; everything else is
  neutral. `relationshipRow` tiles stop being four separate gradient cards and become one
  **2×2 metric card** with hairline dividers, 26 pt icons, secondary labels and large tabular
  numbers. Same labels, same counts, same taps — only the container changes.
- **Lists become grouped rows inside one card**: 34 pt rounded icon tile (moderation lists red
  shield, regular lists blue list, internal lists purple folder), primary-weight title in
  `label` (not blue), truncated secondary description, tabular count pill, chevron.
- **Section headers** become one shared component: 13 pt semibold, secondary color, optional
  info button (`HelpInfoButton`), optional count pill, optional plus button pinned right. Same
  `H`/`Spacer` arrangement the screens already use, restyled.
- **Metrics use `.monospacedDigit()`** everywhere a count changes; numbers align when they tick.

### 3.3 Accent = action, semantics = meaning

- Brand accent (`#1187FA` / `#66C7FF`) is used only for tappable affordances, selection and
  the compose FAB. Static titles and numbers use `.primary` / `.secondary`.
- Semantic colors stay reserved for their meaning: red = block/blocking, orange = mute/blocked-by,
  green = success/active, purple = internal lists, gray = neutral tools. They appear as icon-tile
  tint, pill text or the matching metric number — never as a whole-card gradient.
- Chat keeps its own darker bubble color (`chatBubbleOutgoing`) — that is a contrast requirement,
  not a palette inconsistency.

### 3.4 Components: one visual per role

| Role | New component | Replaces |
|------|---------------|----------|
| Card container | `AppCardStyle` recipe (existing modifier, updated) | ad-hoc gradients + materials |
| Section header | `RulyxSectionHeader(title, count:help:action:)` | 8 hand-built `HStack` headers |
| Icon tile | `RulyxIconTile(systemImage:tint:size:)` | inline `HStack` images, colored dots |
| Pill / chip | `RulyxPill(text:tone:)` | `StatusChip` variants, inline capsules |
| Statistic | `RulyxStatTile` (icon, label, value, chevron) | `relationshipRow` gradient card |
| Empty / error / loading | `StatePanels` (`EmptyStatePanel`, `ErrorRetryBanner`, skeleton rows) | `ContentUnavailableView`, hand-built 48 pt stacks, `LoadingPanel` spinners |
| Primary / secondary button | existing `glassProminentButton()` / `glassBorderedButton()` | mixed `.borderedProminent` usages |

All new components live in `Sources/Shared/Theme/` (tokens + card/typography) and
`Sources/Shared/Components/` (visual components), take semantic colors, respect Dynamic Type
(font styles, `@ScaledMetric`), and accept a `tint` so account tints continue to work.

### 3.5 Liquid Glass, used sparsely

- **Tab bar** (`FloatingGlassToolbar`): the selected slot expands into a labelled capsule
  (icon + caption); unselected slots are icon-only. Seven destinations still fit on a 390 pt
  screen, caps sit comfortably on the 62 pt bar, and the selected label is legible at `.caption`
  instead of every caption being squeezed to `.caption2` with `minimumScaleFactor(0.7)`.
  At accessibility text sizes the current icon-only fallback stays exactly as it is.
  Identifiers (`tab-moderation`, …, `tab-accounts`) and the tap / long-press / cycle behaviour
  of the account slot are unchanged. The bar moves 4 pt higher (bottom inset) so the home
  indicator no longer grazes the capsule.
- **New-posts pill**: the existing banner becomes a glass capsule floating under the navigation
  bar — same text, same tap target.
- **Compose FAB**: same 56 pt circle and action, restyled with a soft accent glow and an inset
  top highlight instead of a flat drop shadow. No shape/position change.
- Sheet toolbars keep the iOS 26 glass automatically; no extra nesting of `glassEffect`
  inside content cards (already documented in `RootView.selectionIndicator`).

### 3.6 Motion & feedback

- One press vocabulary: subtle scale (0.97) + opacity on cards/rows, spring
  `response: 0.3, dampingFraction: 0.8` via the existing `Animation.appSpring`, skipped when
  Reduce Motion is on.
- Symbol transitions use `.contentTransition(.symbolEffect(.replace))` for state icons
  (mute/unmute, bookmark, subscribe) instead of swapping system images.
- Existing haptics (`Haptics.impact`, `.selection`) stay; new press feedback never adds a new
  haptic type.
- No new animations on scroll-driven content beyond the existing `appScrollTransition`.

### 3.7 Dark mode done deliberately

Dark mode keeps the same structure with a dark elevation ramp: canvas `#0A0B0E`, card `#15171C`,
inset `#1C1F26`, separator `#252932`, accent `#66C7FF`, semantic tints at ~13–16 % opacity.
Borders become `rgba(255,255,255,.07)` and shadows deepen instead of disappearing. Verified in
`02-moderation-home-dark.png`: secondary text ≥ 7:1 on card, hairline borders visible, tab bar
capsule legible on canvas.

---

## 4. Token sheet (matches existing brand, extends it)

| Token | Light | Dark |
|-------|-------|------|
| Canvas | `#F2F2F7` | `#0A0B0E` |
| Card | `#FFFFFF` | `#15171C` |
| Inset / tile fill | `#F4F5F8` | `#1C1F26` |
| Card border | `rgba(60,60,67,.08)` | `rgba(255,255,255,.07)` |
| Separator | `#E7E8EC` | `#252932` |
| Label / secondary / tertiary | `#0B0D12` / `#6C6C72` / `#A3A3A9` | `#F4F5F7` / `#9BA1AC` / `#6B717C` |
| Accent / accent-strong | `#1187FA` / `#0A6CD6` | `#66C7FF` / `#9ADBFF` |
| Accent soft (selection, pills) | `rgba(17,135,250,.12)` | `rgba(102,199,255,.16)` |
| Block red / mute orange / success green | `#FF3B30` / `#FF9500` / `#34C759` | same, slightly lifted |
| Card radius / tile radius / pill radius | 18 / 11 / 999 | — |
| Card padding / screen gutter / section gap | 14–16 / 16 / 18 | — |
| Icon tile | 34×34 (list rows), 26×26 (inline) | — |

Typography ramp (all semantic, all Dynamic Type):

| Role | Style |
|------|-------|
| Screen title | `.headline` (inline navigation title, existing `.pageTitle`) |
| Hero title | `.title2.bold()` |
| Row title | `.subheadline.weight(.semibold)` |
| Row subtitle / body detail | `.subheadline` secondary |
| Section header | `.footnote.weight(.semibold)` secondary |
| Count / metric | `.title3.weight(.bold)` + `.monospacedDigit()` |
| Caption / time | `.caption` secondary |

---

## 5. Screen-by-screen

| # | Screen (mockup) | Source today | Polish change (no behavior change) |
|---|-----------------|--------------|------------------------------------|
| 01/02 | Moderation home — light / dark (`01`, `02`) | `ListsView.swift`, `AccountSummaryCard.swift`, `ListRowView.swift` | Hero account card with faint accent wash; four gradient relationship tiles → one 2×2 metric card with semantic icons; lists as grouped cards with icon tiles, neutral titles and tabular count pills; consistent section headers with count pill, help and plus |
| 03 | List detail (`03`) | `ListDetailView.swift`, `ListDetailHeaderSection.swift` | List identity hero (type pill, name, description, member count, subscribed pill); members search field + rows inside one card with compact block/mute affordances; snapshots and compare as neutral tool rows |
| 04 | Profile (`04`) | `BlueskyProfileView.swift` | Brand banner over a card with overlapping 82 pt avatar; Blocked / Muted as semantic pills; 3-column stats strip; action row (Block red-tinted, Mute orange-tinted, more neutral); memberships / created lists / Clearsky as grouped cards |
| 05 | Timeline (`05`) | `FeedTimelineView.swift`, `PostRow*`, `TimelineComposeFAB.swift` | Posts as individual cards on canvas (same content/widgets); glass new-posts pill under the navbar; FAB restyled in the glass/accent language; action counts tabular |
| 06 | Notifications (`06`) | `NotificationTab.swift`, `NotificationRow.swift` | Notification cards with 3 pt accent bar + dot for unread, reason icon tile (heart / repost / follow / reply / mention) tinted semantically, related post as inset tile |
| 07 | Chat (`07`) | `ConversationListView.swift` | Search field as canvas-level card; conversation rows in one grouped card; unread count pill in accent; snippet bold when unread |
| 08 | Accounts (`08`) | `AccountTabView.swift`, `AccountRowView.swift` | Active account hero with Active pill; saved accounts with tint ring avatars, label pills and a "Needs login" warning pill; preferred search account card with Change pill; Export / Import as two secondary card buttons |
| 09 | Settings (`09`) | `SettingsView.swift` | iOS-Settings-style colored icon tiles per row; grouped cards on canvas; toggles keep system styling; Appearance / Language become value + chevron rows (same pickers) |
| 10 | Info (`10`) | `InfoView.swift` | Hero card with logo, name, tagline, version pill; 2×2 claims grid as cards with icon tiles; Project and About link cards; no material cards |

Sheets (create list, import, reports, reauthentication) inherit the same card recipe and button
styles; no layout or flow change.

---

## 6. Implementation plan

| Phase | Work | Files (primary) | Risk |
|-------|------|-----------------|------|
| 0 | Design tokens + components: card recipe, section header, icon tile, pill, stat tile, press style | `Sources/Shared/Theme/Color+RULYX.swift`, new `Sources/Shared/Theme/RulyxDesign.swift`, `AppStyling.swift` | Low — additive, no call sites yet |
| 1 | Moderation home + list rows + list detail header | `ListsView.swift`, `AccountSummaryCard.swift`, `ListRowView.swift`, `ListDetailHeaderSection.swift`, `ListDetailView*.swift` | Medium — most visible screen; verify UI tests `list-row-*` |
| 2 | Floating chrome: tab bar selected capsule, new-posts pill, FAB | `RootView.swift`, `FloatingGlassToolbar.swift`, `TimelineComposeFAB.swift` | Medium — must keep identifiers, tap/long-press cycle, Dynamic Type fallback, `matchedGeometryEffect` |
| 3 | Timeline, notifications, chat rows | `FeedTimelineView.swift`, `NotificationRow.swift`, `NotificationTab.swift`, `ConversationListView.swift`, `Posts/*` | Medium — row performance rules apply (see §7) |
| 4 | Profile, accounts, settings, info | `BlueskyProfileView.swift`, `AccountTabView.swift`, `AccountRowView.swift`, `SettingsView.swift`, `InfoView.swift` | Medium — large view bodies; change styling only |
| 5 | States + sheets: skeleton rows, empty/error panels, sheet chrome, haptic/press polish | `StatePanels.swift`, `SkeletonRow.swift`, `ConversationListView.swift`, `FeedTimelineView.swift`, sheet views | Low–medium |
| 6 | Verification pass: light/dark screenshots of every tab, Dynamic Type XXL + AX sizes, RTL, Reduce Motion/Transparency, UI test suite | — (screenshots in scratch) | — |

Every phase ends with the repo gates: `make generate` if files were added, `make build`,
`swiftformat Sources Tests`, `swiftformat --lint .`, `swiftlint`, and the touched unit/UI tests
(`-only-testing:RULYXTests/<Class>` / `RULYXUITests/RULYXUITests/<method>`). No localization
changes expected; if any key is added anyway it goes into all 16 bundles and through
`make translations-sync` + `make translations-validate`.

---

## 7. Guardrails

- **Accessibility:** semantic text styles only (no new fixed font sizes); 44 pt minimum rows;
  contrast ≥ 4.5:1 for text in both modes; never color alone (icons + labels accompany every
  semantic tint); Reduce Motion and Reduce Transparency branches preserved; VoiceOver labels
  and identifiers untouched.
- **Dynamic Type:** count pills and metric grid reflow to a single column at accessibility sizes;
  tab bar falls back to icons (existing behaviour).
- **RTL:** keep `flipsForRightToLeftLayoutDirection(true)` / `DirectionalSymbol` on chevrons and
  directional icons; icon tiles stay in logical order.
- **Performance:** card shadows are cheap (no blur); content cards stop using
  `.ultraThinMaterial`, which removes blur layers. Keep `FreshAvatarImage`, compiled regexes,
  `.monospacedDigit()`. No synchronous cache IO added in views. Do not make `RootView` observe
  additional stores.
- **No behavior drift:** all actions, sheets, navigation destinations and toolbar items stay
  exactly where they are; the tab bar changes only its visual expansion of the selected slot.

---

## 8. How to review the concept

```bash
open /Users/ajung/src/RULYX/docs/mockups/00-overview.png
open /Users/ajung/src/RULYX/docs/mockups/index.html
```

Screen list: `01-moderation-home.png`, `02-moderation-home-dark.png`, `03-list-detail.png`,
`04-profile.png`, `05-timeline.png`, `06-notifications.png`, `07-chat.png`,
`08-accounts.png`, `09-settings.png`, `10-info.png`.

The generator script lives in the scratch directory
(`~/.hermes/cache/scratch/ux_mockups/gen_polish.py`), not in the repo; only HTML-free PNGs,
`index.html` and `README.md` are deliverables under `docs/mockups/`.
