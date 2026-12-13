# StableRent — UI Design System (`design.md`)

**v2 (2026-12-13).** Rebased on measured Aave design tokens extracted from
<https://aave.com/> (tokensMeasured: true, extracted 2026-12-13, supplied with the
v2 brief). This document maps those measured values onto StableRent's own UI.

**Not copied:** Aave's proprietary fonts ("Aave Repro" family), logos/ghost mark,
illustrations, and copy. StableRent uses Inter Variable / system sans as the
visual substitute, its own wordmark, and its own text. Semantic colours and the
dApp-specific components (health-factor meter, tx stepper) are StableRent
extensions — the measured spec explicitly has no semantic ramp.

Implemented in `frontend/src/styles.css` as CSS variables (plain CSS, no Tailwind).

---

## 1. Visual theme

**Light-dominant canvas, purple accent, dark bands for rhythm** — financial
clarity, generous whitespace, typography-led hierarchy.

- Default app theme: **light** (`#FFFFFF` canvas, ink text).
- Dark sections (`#0F0F10`) punctuate the page deliberately: landing
  "how it works" band, footer. Never the whole app by default.
- Trust comes from whitespace + hairline borders/micro-shadows, not heavy shadows.

## 2. Colour tokens (measured → StableRent variables)

| Measured token | Value | StableRent variable | Use |
|---|---|---|---|
| `colors.primary` | `#978EFF` | `--srent-primary` | Primary CTA fill, active states, focus ring, gradient |
| `colors.canvas` | `#FFFFFF` | `--srent-bg`, `--srent-surface` | Page + card background |
| `colors.surface-alt` | `#0F0F10` | `--srent-surface-alt` | Dark bands (landing band, footer) |
| `colors.ink` | `#252228` | `--srent-text` | Headings/body text, secondary-button fill |
| `colors.body` | `#F6F7F4` | `--srent-surface-2` | Subtle alt surface (chips, inputs on white) |
| `colors.neutral-2` | `#858585` | `--srent-text-muted` | Muted/secondary text (measured value used as-is; see §9) |
| themes.light.border | `#E5E4E5` | `--srent-border` | Hairlines (used at reduced alpha over white) |
| themes.light.accent | `#847AFF` | `--srent-accent` | Links/emphasis on white (darker than primary for contrast) |

```css
:root {
  --srent-bg: #FFFFFF;
  --srent-surface: #FFFFFF;
  --srent-surface-2: #F6F7F4;
  --srent-surface-alt: #0F0F10;
  --srent-border: rgba(37, 34, 40, 0.08);   /* measured #E5E4E5 family */
  --srent-text: #252228;
  --srent-text-muted: #858585;              /* measured neutral-2, as-is (see §9) */
  --srent-primary: #978EFF;
  --srent-accent: #847AFF;
  --srent-gradient: linear-gradient(134deg, #E5E5FF 0%, #9391FE 49.47%, #E5E5FF 91.25%); /* measured section gradient, literal */
  --srent-accent-1: #0000EE;                /* measured decorative accent (hero highlight) */
}
```

### Semantic extensions (StableRent-only; darker shades chosen for AA on white)

| Role | Value | Use |
|---|---|---|
| `--srent-success` | `#15803D` | Healthy HF, success states, earned interest |
| `--srent-warning` | `#B45309` | HF 1.0–1.5, config/pause warnings, testnet banner text |
| `--srent-danger` | `#DC2626` | HF < 1.0, errors, destructive actions |
| `--srent-info` | `#2563EB` | Borrow badges/links |
| testnet banner | bg `#FEF3C7`, text `#92400E` | Persistent Sepolia notice on every page |

## 3. Typography

Measured family is proprietary; StableRent stack:
`"Inter Variable", "Inter", -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif`;
mono for amounts/addresses: `ui-monospace, "JetBrains Mono", Menlo, monospace` (tabular-nums).

| Role | Size | Weight→ | Line-height | Tracking |
|---|---|---|---|---|
| Display XL (hero) | 72px → 48px ≤1023px | 600 | 1.1 | **−3.6px @72px** (−0.05em) |
| Display MD | 40px | 500 | 1.2 | −1.2px |
| Heading LG / MD / SM | 32 / 24 / 20px | 500 | 1.35 | −0.64 / −0.72 / −0.2px |
| Body XL / LG / MD / SM | 20 / 17 / 16 / 14px | 400–500 | 1.36–1.5 | −0.16…−0.2px |
| Button | 17px (lg) · 14px (sm) | 500 | 1.35 | −0.33px |

Rules: negative tracking on display sizes is mandatory (a defining trait);
weight progression 400 body → 500 emphasis/headings → 600 display;
numbers right-aligned tabular, amount primary + USD muted beneath.

## 4. Components (measured archetypes)

| Component | Spec |
|---|---|
| **Primary button** (`button-text`) | Pill (`9999px`), h 48px, padding `0 24px 0 20px`, bg `--srent-primary` `#978EFF`, text **white**, 17px/500/−0.17px, hover opacity .92, active `scale(.99)` |
| **Soft button** (`button-primary`) | Pill, h 48px, padding `0 24px`, bg `rgba(151,142,255,.1)`, text `#8578FF` — StableRent's default `.btn` |
| **Secondary button** | Pill, h 48px (32px small), bg ink `#252228`, white text |
| **Filled/inverse button** | Pill, white bg, ink text, hairline shadow — on dark bands |
| **Ghost button** | Pill, transparent/`rgba(255,255,255,.1)` on dark; on light: transparent + hairline border |
| **Disabled** | Opacity 0.5–0.6 (never desaturate) |
| **Card** | White, radius **24px**, padding 32px, `1px solid rgba(37,34,40,.05)`, micro-shadow `0 0 0 1px rgba(37,34,40,.05)` |
| **Card large** | Radius **32px**, padding 48px, layered micro-shadow (spec `shadows.md`) |
| **Input** | Pill (`9999px`), h 48px, white/`#F6F7F4` bg, hairline border; focus = inset shadow `0 0 0 2px rgba(39,34,40,.15)`; focus-visible ring §6 |
| **Badge/pill** | Pill, h 26px, 14px text; semantic tints for Supply/Borrow/Paused (extension) |
| **Nav** | White, padding 16×20px, bottom elevation `0 1px 0 rgba(0,0,0,.05)`, links ink 14–16px/500, hover opacity .4–.6 |
| **HealthFactorMeter** *(extension)* | Gradient track danger→warning→success, marker + numeric label (never colour-only) |
| **TxStepper / ActionModal** *(extension)* | White card radius 32, approve→execute→confirm steps, Etherscan links |

### Dark-band card variant

On `#0F0F10` bands: cards `rgba(255,255,255,.06)` bg, text `#FBFAFF`
(measured dark-theme text), muted `#A1A0A5`, border `rgba(255,255,255,.12)`.

## 5. Layout, spacing, radius

- Spacing scale (4px base): `4 8 12 16 20 24 32 40 48(section) 56(band)`.
- Container max **1392px**; horizontal padding 8px <1024px, 24px ≥1024px.
  (App content width 1200px retained for data tables inside the container.)
- Vertical rhythm: 48px between sections; cards breathe with 32px padding.
- Radius: buttons/inputs/badges `9999px` · cards 24px · large cards/modals 32px · images 0.
- Elevation = layered micro-shadows only (hairline ring + ≤2px blur @3–5%);
  hierarchy primarily via white↔`#0F0F10` colour blocking, not drop shadows.

## 6. States & motion

- Hover: buttons opacity .8–.92; links opacity .4–.6; nav links darken.
- Active: `transform: scale(.99)`. Focus-visible: `2px solid #978EFF`, offset, radius 8px.
- Entrance: subtle fade+8px rise, 200ms ease-out; `prefers-reduced-motion` disables all.
- Touch targets ≥48px height for primary actions (mobile-safe).

## 7. Responsive

| Viewport | Heading | Section padding-x |
|---|---|---|
| 375px | 48px | 8px |
| 768px | 48px | 8px |
| ≥1024px | 72px | 24px |

Body stays 16px; tables become stacked cards <768px (data-labels, not colour-only).

## 8. Screens (unchanged IA)

`/` landing (hero → **dark "how it works" band** → risks card) · `/app` markets ·
`/app/dashboard` · `/app/rewards` · `/faucet` · `/help`. Dark band + dark footer
provide the measured light/dark rhythm inside an otherwise light app.

## 9. Pixel-fidelity notes (v2.1)

Measured values are applied **literally** (pixel-perfect pass, 2026-12-13):
button archetypes, card padding/radii/shadows, container widths, hero type
(72px/−3.6px desktop, 48px/−2.16px mobile), the 134° lavender gradient
(`#E5E5FF → #9391FE 49.47% → #E5E5FF`), spacing scale, and measured states
(hover/active/disabled/focus) all come straight from the extraction.

Known inherited limitations, kept deliberately for fidelity — flag before any
production/mainnet use:

1. Muted text `#858585` on white and white-on-`#978EFF` primary text sit below
   WCAG AA for small text (the extraction itself lists contrast failures).
   Headings/body ink `#252228` on white comfortably pass.
   **Senior-audit adjustments (2026-12-14, applied):** body paragraphs use
   `#5F5E63` (≈5.9:1; `#858585` retained only for ≤14px labels/subs), solid
   primary fill is `#7A70F5` (≈4.1:1 with white text, same lavender family),
   links/soft-button text `#6D64F0`. Layout/colour values otherwise literal.
2. Semantic colours (absent in the measured spec) remain StableRent extensions
   in darker shades; HF is always numeric + labelled, never colour alone, and
   the focus ring remains a visible 2px primary outline.
3. "Aave Repro" is proprietary — Inter Variable (Google Fonts, variable
   100–900) is loaded as the metric substitute so 450/550 weights render.

## 10. Implementation mapping

`frontend/src/styles.css` `:root` tokens above; classes `.btn` (soft/button-primary),
`.btn-primary` (solid/button-text), `.btn-soft`, `.btn-violet` (legacy alias for the
**secondary ink** button), `.btn-filled` (dark bands), `.card` (24px, 32px padding),
`.card-lg`/`.modal` (32px), `.band-dark`/`.card-dark` (dark band), `.input` (pill),
`.footer` (dark, 48px padding). No Aave fonts, assets, or copy in the codebase.
