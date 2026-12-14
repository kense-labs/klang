# KUI (K Language Edition)

> Native GPU UI for Desktop (Metal / Vulkan / D3D12) and Web, written 100% in the [K programming language (`klang`)](https://github.com/kense-labs/klang). From **Kense**.

**KUI** is a complete 1-to-1 K-language reconstruction of [kense-labs/KUI](https://github.com/kense-labs/KUI), built directly on the **official Kense Labs pure-K GUI engine [`kense-labs/KGPUI`](https://github.com/kense-labs/KGPUI)** (`kgpui` `v1.0.0`, rev `eb3455f`), providing the KUI design foundation, 30 shared primitives, **397 finished components** across 37 categories, copy-source CLI (`kui`), deterministic registry builder (`kui-build`), native Metal/Vulkan/D3D12 story host (`kui-story`), Web preview host (`kui-web`), and bilingual EN/ZH static documentation site generator (`kui-site`).

## Highlights

- **Official `kense-labs/KGPUI` Engine (`vendor/kgpui/` + `registry/engine/`)**: Formal-verified Flexbox/Grid/Position/Scroll layout (`kgpui::Tree`), declarative element pipeline (`kgpui::Elements`), hit-testing & focus/tab traversal (`kgpui::State`, `kgpui::dispatch`), W3C ARIA / macOS Accessibility semantics (`kgpui::Semantics`), critically damped spring motion (`kgpui::Slide`, `kgpui::Spring`), desktop & browser adapters (`kgpui.desktop`, `kgpui.browser`), plus high-speed Metal/Vulkan/D3D12 SDF/Shadow/Vector/TrueType GPU shaders (`Inter`, `Fira Code`, CJK) and pure-CPU headless `TestApp`.
- **Exact Design Fidelity (`DESIGN.md`)**: Pure `#ffffff` / `#000000` default chrome, `#171717` reserved for Kense brand moments, 6 accent presets (`Neutral`, `Blue`, `Violet`, `Teal`, `Rose`, `Amber`) + custom color WCAG `>= 4.5:1` contrast solver, `8px` unified surface radius with the capsule (`radius.full`) exception preserved on `Switch`, `BillingToggle`, and `GlassSegmented`, plus full `Theme.reduced_motion` support.
- **30 Primitives + 397 Components**: All 70 Hugeicons SVGs, 62 vector glyphs, 28 brand marks, 1,870 bilingual emoji catalog entries, 49 country flags, monotone cubic spline plots, full Pro screens (`Kanban`, `AgentChat`, `AppShell`), and all 397 catalog items.
- **Two Consumption Modes — Preview = Source**:
  - **Library import**: `import kgpui from "./kui/vendor/kgpui"; import kui from "./kui/registry";`
  - **Owned copy-source**: `kui init && kui add button switch tabs kanban` installs official `vendor/kgpui/` and copies editable `.k` source directly into `ui/`.

## Quick Start

```bash
# Run all headless unit, foundation, primitive, and all-397 component tests
k test tests/

# Build & verify the 397-item registry JSONs + SHA-256 preview=source hashes
k run tools/registry-build/main.k -- build --root .
k run tools/registry-build/main.k -- verify-preview --root .

# Copy-source CLI workflow
k run tools/cli/main.k -- init --path ./my-app --registry ./registry
k run tools/cli/main.k -- add button switch tabs kanban --path ./my-app
k run tools/cli/main.k -- doctor --path ./my-app

# Launch native Metal/Vulkan desktop story window (or export @2x PNG screenshot)
k run apps/story/main.k -- --native gallery
k run apps/story/main.k -- --screenshot kanban /tmp/kanban.png --dark

# Build the bilingual DrawList frames and documentation site
./scripts/build-web.sh
./scripts/build-site.sh
k run tools/site-check/main.k -- website/dist

# Open http://127.0.0.1:4173/kui/components/button/ for live interactions
k run apps/web/server.k -- --root . --port 4173
```

The K server renders each preview through the same StoryHost and registry source as
the desktop app. Restart it after changing K code. On a static host without
`POST /api/story`, the browser displays the exported frame for the selected
language, color scheme and viewport. Rebuild both the frames and site to refresh
these snapshots. The mobile stories listed in `apps/web/www/frames/mobile.txt`
have separate 390px layouts.

## Repository Layout

- `vendor/kgpui/` — Verbatim official [`kense-labs/KGPUI`](https://github.com/kense-labs/KGPUI) (`v1.0.0`, `eb3455f`) pure-K GUI engine
- `registry/` — `kui_ui` bridge to official `kgpui`, `foundation/`, `primitives/` (30), `components/` (397), and semantic `html.k`
- `tools/` — Pure-K `catalog/`, `cli/` (`kui`), and `registry-build/` (`kui-build` with pure-K SHA-256)
- `apps/story/` — `ButtonGallery`, `StoryHost` for all 397 stories, native desktop window & GPU PNG screenshots
- `apps/web/` — Web/Canvas2D DrawList preview host sharing the exact `registry/` source
- `website/` — Pure-K syntax highlighter (`syntax.k`), bilingual EN/ZH static site generator (`site/main.k`), client runtime (`client/site.js`)
- `docs/` — Platform, primitive, brand mark, publishing guides, and all 397 `docs/items/<id>.md` pages
- `templates/app/` — Minimal starter KUI application template
- `skills/kui/` — Agent skill instructions for AI coding assistants
- `tests/` — Headless verification suites covering engine, foundation, primitives, and all 397x2 component renders

## License

MIT — Kense.
