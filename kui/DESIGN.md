# KUI Design System Specification (K Language Edition)

> Authoritative design contract shared by `registry/`, `apps/story/`, `apps/web/`, and `website/`.

## 1. Brand & Naming

- **Kense** is the company. Its ink `#171717` and geometric `KenseMark` appear only on brand lockups and key moments.
- **KUI** (CLI / library: `kui`) is the UI product. License: MIT.

## 2. Color & Contrast System

- **Default Light Mode**: Pure `#ffffff` background, `#000000` primary ink & primary fill, `#ffffff` inverse ink, `#f5f5f5` subtle surface, `#e5e5e5` borders.
- **Default Dark Mode**: Pure `#000000` background, `#ffffff` primary ink & primary fill, `#000000` inverse ink, `#191919` / `#242424` elevated surfaces, `#2b2b2b` borders.
- **6 Accent Presets** (`registry/foundation/theme.k`):
  - `Neutral` (default monochrome `#000000` / `#ffffff`)
  - `Blue` (`#245bc4` light / `#8bb4ff` dark)
  - `Violet` (`#7142b6` light / `#bc9cff` dark)
  - `Teal` (`#08776d` light / `#68d4c4` dark)
  - `Rose` (`#b93c67` light / `#ff94b3` dark)
  - `Amber` (`#955a08` light / `#f4be69` dark)
- **Custom Accent WCAG Solver**: Any arbitrary `#RRGGBB` color automatically selects pure black or white foreground ink via relative luminance (`>= 4.5:1`), binary-searches focus outline legibility (`>= 3.5:1`), and adjusts hover tint polarity so contrast never collapses.

## 3. Geometry & Surface Radius

- **Unified Surface Radius**: `SURFACE_RADIUS = 8.0` (`tokens.radius.md`) across rectangular buttons, cards, inputs, dialogs, dropdown menus, tabs, and segmented controls.
- **Capsule Exception (`radius.full = 9999.0`)**: Preserved intentionally for `Switch` (42x24 track + circular thumb), `BillingToggle`, and `GlassSegmented`, as well as circular `Avatar`, `RadioGroup` indicators, and status dots.

## 4. Motion & Focus Policy

- **Timing Presets (`registry/foundation/motion.k`)**:
  - `MOTION_INSTANT` = `80ms`
  - `MOTION_SNAPPY` = `120ms`
  - `MOTION_CALM` = `220ms`
  - `MOTION_RELAXED` = `280ms`
- **Reduced Motion**: When `Theme.reduced_motion == true`, all spring and transition durations collapse to `0ms` and snap immediately to target state.
- **Focus-Visible Policy**: Pointer clicks NEVER paint focus rings; keyboard `Tab` / `Shift+Tab` activates focus-visible mode and renders the `colors.focus_outline` ring.

## 5. Website & Preview Toolbar

- **Preview = Source**: Every live preview runs from the exact same `registry/` K code that `kui add` installs, verified via SHA-256 hashes in `website/public/r/_preview_hashes.json`.
- **Preview Viewport Modes**: `Fit` (full container), `Mobile` (390px phone frame with 46px corner radius), and `Fullscreen` (Escape exits).
- **Accent Popover**: Supports live draft preview while editing custom HEX/color picker, explicit `Apply`, `Cancel`, and `Escape` revert.
