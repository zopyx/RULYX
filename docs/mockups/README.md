# RULYX — UX Overhaul Mockups

Concept mockups for a pure visual/UX polish pass. **No functional changes**: same tabs, same screens, same data, same actions. See `../UX_REDESIGN_PROPOSAL.md` for the rationale, tokens and implementation phases.

| File | Screen |
|------|--------|
| `01-moderation-home.png` | Moderation home — light |
| `02-moderation-home-dark.png` | Moderation home — dark |
| `03-list-detail.png` | List detail |
| `04-profile.png` | Profile |
| `05-timeline.png` | Timeline |
| `06-notifications.png` | Notifications |
| `07-chat.png` | Chat |
| `08-accounts.png` | Accounts |
| `09-settings.png` | Settings |
| `10-info.png` | Info |
| `00-overview.png` | Contact sheet of all screens |
| `index.html` | HTML gallery |

## Design pillars on these screens

- **One surface system** — canvas → card (radius 18, hairline border, soft shadow) → inset tile. Accent gradients are gone from content cards; only the account hero keeps a faint brand wash.
- **Calm hierarchy** — one hero per screen, one metric card (2×2 with hairline dividers), list rows as a single grouped card with 34 pt icon tiles and tabular count pills.
- **Accent = action** — brand blue is used for tappable affordances, selection and the FAB; semantic red/orange/green only on the matching metric or state.
- **Tab bar** — selected slot expands into a labelled capsule, unselected slots are icon-only (same seven destinations, same identifiers).
- **Liquid Glass only for floating chrome** — tab bar, new-posts pill and compose FAB.
