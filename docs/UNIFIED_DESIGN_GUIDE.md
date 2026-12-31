# RULYX — Unified Design Guide

Status: active design guide for the unified redesign (branch `ux/unified-redesign`).
Visual reference: `RULYX-UX-Redesign-Proposal.pdf` (62 screen mockups, 41 pages from the
2026-12-31 proposal).
Companion documents: `docs/UX_REDESIGN_PROPOSAL.md` (earlier visual-polish pass, seven tabs),
`AGENTS.md` (navigation, i18n, accessibility and state-reset contracts).

This guide defines the **target look, density and interaction rules** for every screen. It is
the source of truth while the redesign lands in phases; code types referenced here live in
`Sources/Shared/Theme/UnifiedDesignSystem.swift` and `RulyxDesign.swift`.

---

## 0. Implementation status (branch `ux/unified-redesign`)

| Phase | Status |
|-------|--------|
| 1 · Tokens & components | Implemented in `UnifiedDesignSystem.swift` (`RulyxSpacing`, `RulyxRadius`, `RulyxMotion`, `RulyxHeroStrip`, `RulyxBanner`, `RulyxListRow`, `rulyxPrimary`/`rulyxSecondary`/`rulyxDanger` button styles) |
| 2 · Shell & navigation | Implemented: 5-tab bar (Moderation · Timeline · Chat · Alerts · More), `MoreHubView` with Accounts/Settings/Info/AI/automation/tools/diagnostics, iPad sidebar updated; legacy `WorkspaceTab` cases (`.info`, `.settings`, `.account`) remain routable |
| 3 · Screen batches | Implemented across Moderation, Profile/Relationships/Search, Timeline/Chat/Notifications/Compose/Media, System/Accounts/AI/Tools/Diagnostics screens (dense cards, rows, banners, hero strips, token spacing/radii) |
| 4 · Polish | Close-button audit (plain `xmark` in `ToolbarCloseButton`, media viewers, single-ring remove buttons), Reduce Motion/Transparency branches preserved, UI tests updated for 5-tab shell and passing |

Verification: SwiftFormat 0/335, SwiftLint 0 serious, translations valid, simulator build-for-testing
green, unit tests 588 (only the 7 documented credential/token suites fail), 6 targeted UI tests
(onboarding, settings, accounts, fresh-account bootstrap, info, tab persistence) pass.

---

## 1. Goals

| Goal | Measurable outcome |
|------|--------------------|
| Professional, dense, scannable | Standard rows 40–48 pt (was 60–90 pt); 3–4 more rows visible per screen |
| One product, one system | One surface stack (canvas → card → inset), one accent family, one row pattern per job |
| Fast feels polished | Skeleton rows instead of spinners, optimistic toggles, non-blocking batch progress, undo bar on bulk actions |
| Visible actions | Swipe actions are shortcuts; every action is also reachable from a flat menu |
| Shiny, restrained | Gradients only on hero strips, primary buttons and active states; no decoration on data rows |
| Platform respect | iPhone information architecture, true iPad sidebar; iOS 26 Liquid Glass for system chrome only |

Non-goals for this guide: no data or API changes, no new account semantics (read operations use
`preferredSearchAccount`, mutations use `activeAccount` — see `AGENTS.md`), no removal of
accessibility identifiers or localization keys, no macOS/iPad-only layouts beyond the sidebar.

---

## 2. Information architecture

Seven tabs collapse into **five destinations**:

| Tab | Contains | Root view |
|-----|----------|-----------|
| Moderation | Dashboard, lists, list detail, rules, presets, templates, auto block back, reports, trends, pending actions | `ModerationSplitView` |
| Timeline | Feed, feed picker, thread, reply composer | `TimelineTab` |
| Chat | Conversation list, conversation detail, new conversation | `ChatTab` |
| Alerts | Notifications feed (All · Mentions · Follows) | `NotificationTab` |
| More | Account card, Accounts, Settings, AI features, Tools (profile tools, automation, reports, diagnostics), Info & help | New `MoreHubView` |

- Global search (`⌕`) stays available from every tab as a sheet.
- Account switching stays reachable from the More hub account card, the fast switcher sheet and
  the double-tap shortcut.
- iPad regular width uses `NavigationSplitView`: 106 pt sidebar with the five destinations and a
  quick account list; content keeps the compact iPhone layout and is never stretched.
- Backwards compatibility: `WorkspaceTab` keeps its cases (including `.info`, `.settings`,
  `.account`) internally; the five-tab bar maps More to the last selected hub destination and
  the legacy cases remain routable for deep links.

---

## 3. Design tokens

Tokens are semantic (`Color.rulyx*`, `RulyxSpacing`, `RulyxRadius`, `RulyxMotion`), never raw
literals inside views. Both color schemes must render correctly; dark mode is the primary
showcase.

### 3.1 Colour

| Role | Token | Dark | Light |
|------|-------|------|-------|
| Canvas | `Color.rulyxCanvas` | `#0A0B0E` | `#F2F2F7` |
| Card | `Color.rulyxCard` | `#15171C` | `#FFFFFF` |
| Inset | `Color.rulyxInset` | `#1C1F26` | `#F4F5F8` |
| Border | `Color.rulyxCardBorder` | white 7% | black 8% |
| Accent | `Color.skyPrimary` | `#66C7FF` | `#1287FA` |
| Accent secondary | `Color.skyAccent` | cyan-teal | cyan-teal |
| Success | `Color.successGreen` | green | green |
| Warning | `Color.warningOrange` | amber | orange |
| Danger | `Color.errorRed` | red | red |

Usage ratio **70 / 20 / 10**: neutral surfaces dominate, brand accent marks hierarchy and active
controls, semantic colours encode state only. Brand gradient (`LinearGradient.skyPrimaryGradient`)
is reserved for hero strips and primary buttons; it never sits behind body text.

### 3.2 Spacing & radii

| Token | Value | Use |
|-------|-------|-----|
| `RulyxSpacing.xxs` | 4 pt | Icon-to-label gap |
| `RulyxSpacing.xs` | 6 pt | Inside chips, row-internal gaps |
| `RulyxSpacing.sm` | 8 pt | Stack gap inside a card, hero internal spacing |
| `RulyxSpacing.md` | 12 pt | Screen horizontal padding, card padding |
| `RulyxSpacing.lg` | 16 pt | Section separation |
| `RulyxSpacing.xl` | 24 pt | Bottom scroll padding under tab bar |
| `RulyxRadius.card` | 12 pt | Cards, list containers |
| `RulyxRadius.button` | 10 pt | Buttons, fields, segmented controls |
| `RulyxRadius.hero` | 14 pt | Hero strips |
| `RulyxRadius.chip` | 999 pt | Capsule pills, chips |

Minimum hit target 44 pt everywhere; rows are at least 40 pt tall plus padding.

### 3.3 Typography

System font (SF Pro), tabular numerals (`monospacedDigit()`) for every count, badge and timer.

| Role | Style |
|------|-------|
| Screen title | `.headline` (17 pt / 600–700), inline toolbar title |
| Hero number | `.system(size: 22, weight: .heavy, design: .rounded)` |
| Row title | `.subheadline.weight(.semibold)` / 10.5–13 pt equivalent |
| Row subtitle | `.caption` secondary, one line max |
| Chip / badge | `.caption2.weight(.semibold)` |
| Section header | `.footnote.weight(.semibold)` secondary, sentence case |
| Hero label | `.caption2` secondary / white 80% on gradient |

Three lines per row maximum: title, one metadata line, optional trailing caption.

### 3.4 Motion

| Token | Value | Use |
|-------|-------|-----|
| `RulyxMotion.press` | 120 ms ease-out | Button and card press |
| `RulyxMotion.standard` | 220 ms ease-in-out | Sheets, segment changes, undo bar |
| `RulyxMotion.spring` | spring(response: 0.28, dampingFraction: 0.72) | Undo bar entrance only |

Reduce Motion turns all non-essential motion off; Reduce Transparency replaces gradient washes
with flat tints.

---

## 4. Component rules

### 4.1 Surfaces
- One canvas per screen, cards inside, inset tiles only for secondary blocks (icons, previews).
- Cards: fill `rulyxCard`, 1 pt `rulyxCardBorder`, radius 12, no shadow on scrolling content.
- Glass (`ultraThinMaterial` / iOS 26 glass) is reserved for floating chrome (tab bar, toolbars,
  sheets), never for scrolling cards.

### 4.2 Rows
- **Dense actor row** (`CompactActorRow`): 26–30 pt avatar, name, `@handle` + inline state chips.
- **List card row** (`RulyxListRow`): icon tile or monogram, title, owner subtitle, trailing count
  pill + relative time.
- **Navigation/settings row**: title, subtitle, optional trailing value, system chevron.
- A row never mixes more than one accent-filled element. Swipe actions are destructive only when
  the current user can perform them (e.g. member removal requires list ownership).

### 4.3 Hero strip (`RulyxHeroStrip`)
- One per screen, at most 92 pt tall.
- Gradient background (`skyPrimaryGradient`), white text, leading glyph tile (30–38 pt) and a
  large rounded number; optional progress text while loading.
- Never contains interactive controls; taps belong to rows below or the toolbar.

### 4.4 Buttons
- **Primary**: gradient fill, dark-on-accent text (`#05111C` dark / white-equivalent light), radius
  10. One per screen or sheet footer.
- **Secondary**: `rulyxInset` fill, hairline border, primary text.
- **Destructive**: `errorRed` 12% wash, `errorRed` text/border.
- **Small**: `.caption` weight semibold, 4×8 pt padding, for inline row actions.
- **Bottom action bar** appears in selection mode: count + actions (presets, block, mute, add to
  list), replaces the tab bar.

### 4.5 Chips, badges, segments
- `RulyxPill` tones: accent, neutral, red, orange, green, purple.
- `RulyxCountPill` for member/list counts; monospaced digits.
- Active segment uses accent fill with dark text; inactive segments secondary text.
- Filter chips: one horizontally scrolling row above lists; never wrap.

### 4.6 Sheets & menus
- Half-sheet: grabber, title row with **one** close button (plain `✕` inside system glass),
  scrollable body, pinned footer with primary action.
- Overflow menus are **flat** dropdowns grouped by intent (List / Data / Danger). No nested
  sub-menus; mute durations are inline rows under a section header, not a submenu.
- Destructive actions show scope (count + sample) and offer undo.

### 4.7 Feedback & states
- **Banners** (`RulyxBanner`): info, success, warning, error — inline, one line, optional trailing
  action; stack below the nav bar, never modal.
- **Progress**: linear bar with label + count caption; batch progress lives in a dismissible card or
  bottom sheet, never blocks navigation.
- **Undo bar**: 10 s window for removals/bulk actions, bottom above tab bar.
- **Skeletons** for list loading; spinners only inside buttons/rows.
- **Empty state**: icon tile + title + one-sentence description + primary action.

### 4.8 Close buttons & toolbars
- Toolbar dismiss/close uses `ToolbarCloseButton` — plain `xmark` glyph, because iOS 26 already
  wraps toolbar items in a circular glass background. Never `xmark.circle.fill` inside a toolbar
  or a circular background.
- Top-right holds either one overflow `⋯` or one primary text action; top-leading holds back or
  search.

---

## 5. Screen patterns

| Screen family | Pattern |
|---------------|---------|
| Dashboards (Moderation, Alerts, Chat list) | Hero strip + segmented filter + search + dense rows/cards |
| List detail | Compact header card + tab strip (Members · Search & bulk · Compare · Insights) + dense member rows |
| Profile | Compact header card + action row + 4-cell metric strip + list sections + post/thread rows |
| Relationships / search results | Segmented mode switch + filter chips + dense rows; selection mode with bottom bar |
| Settings / More hub | Grouped dense rows, switches/subtitles inline, destructive block last |
| Compose / reply | Avatar + text area + media strip with single-ring remove buttons + pinned bottom bar |
| Chat | Dense bubbles, flat overflow menu, attachment row, pinned composer bar |
| Diagnostics | Segmented filter chips + dense request rows with status badges + detail sheet |

---

## 6. Accessibility & i18n

- Every string through `loc("key")`; new keys require all 16 language JSONs + `make translations-sync`.
- VoiceOver: rows combine children (`accessibilityElement(children: .combine)`), icon-only buttons
  carry labels, progress rows announce counts.
- Dynamic Type: compact rows scale capped (avatars 1.0–1.5×, icon tiles 1.0–1.4×); at
  accessibility sizes rows relax to taller layouts with wrapped titles.
- RTL: chevrons use `flipsForRightToLeftLayoutDirection(true)`; layout direction follows the
  localization manager.
- Contrast: secondary text ≥ 4.5:1 on card surfaces; never use `skyPrimary` as text background.

---

## 7. Implementation phases

| Phase | Scope | Exit criteria |
|-------|-------|---------------|
| 1 · Tokens & components | `UnifiedDesignSystem.swift`: spacing/radius/motion tokens, hero strip, banner, status badge, primary/secondary button styles, compact metric tile | Components compiled, formatted, lint clean; adopted by new/migrated screens only — no visual regression in untouched screens |
| 2 · Shell & navigation | Five-tab bar (Moderation, Timeline, Chat, Alerts, More), `MoreHubView`, iPad sidebar update, global search entry | All destinations reachable; deep links and `WorkspaceTab` legacy cases still resolve; UI tests for tab navigation pass |
| 3 · Screen batches | Moderation → Profile/Relationships → Timeline/Chat → More/Tools/AI/Diagnostics, one PR per batch | Each migrated screen matches the proposal mockups; localization keys unchanged or synchronized |
| 4 · Polish | Motion timing, haptics, VoiceOver labels, Dynamic Type at compact sizes, close-button audit | Accessibility audit green; no double-encircled icons; Reduce Motion paths verified |

Migration rule: a screen is migrated completely (spacing, typography, states) in one commit; do
not mix old and new row styles inside one screen.
