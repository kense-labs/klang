# KUI Platforms Guide (K Language + Official `kense-labs/KGPUI`)

KUI runs from a single K codebase powered by official [`kense-labs/KGPUI`](https://github.com/kense-labs/KGPUI) (`v1.0.0`, `eb3455f`) across three backends:

## 1. Native Desktop GPU (`vendor/kgpui/desktop.k` + `registry/engine/gpu.k` + `gfx` / SDL3)
- Runs layout, focus/tab, hit-testing, scroll, cursor policy, and accessibility on official `kgpui::Tree`, `kgpui::Elements`, `kgpui::State`, `kgpui::Semantics`, and `kgpui.desktop` (`desktop::Host`, `desktop::Images`, `desktop::present`, `desktop::system_cursor`).
- Compiles 4 GLSL 450 shaders via `embed_shader`: SDF RoundedRect + Border + Gradient, Analytical Gaussian Shadow, Vector Path Mesh, and TrueType Glyph Atlas (`Inter`, `Fira Code`, CJK).
- Runs on Apple Metal (macOS), Vulkan (Linux/Windows), and D3D12 (Windows).
- Headless GPU PNG rendering via `kui_ui::render_headless_png` (`kui-story --screenshot <id> <out.png>`) and official `kgpui.desktop` scene mode via `kui_ui::render_kgpui_desktop_scene_png` (`kui-story --kgpui-scene <id> <out.png>`).
- Interactive windowed host via `kui_ui::run_native_window` (`kui-story --native [id]`).

## 2. Pure-CPU Headless Engine (`vendor/kgpui/kgpui.k` + `registry/engine/host.k`)
- Zero GPU / SDL dependency (`registry/kui.k` never imports `engine.gpu`).
- Powers `k test tests/`, CI smoke sweeps (`kui-story --all-smoke`), official `kgpui::Semantics` inspection (`kui_ui::semantic_hit`), and deterministic click/key/text interaction tests via `kui_ui::click_id`, `kui_ui::press_key`, `kui_ui::type_text`.

## 3. Web & Semantic HTML (`vendor/kgpui/browser.k` + `registry/engine/wasm_bridge.k` + `apps/web/` + `registry/html.k`)
- Supports both official `browser::present(kg_scene)` (`kui_ui::present_kgpui_browser`) and `kui_ui::drawlist_to_json` for browser Canvas2D rendering (`apps/web/www/preview.js`).
- `registry/html.k` renders accessible native `<button data-kui-control="button">` and `<input/textarea data-kui-control="field">` elements for static docs and SSR.

### Website previews

Run `k run apps/web/server.k -- --root . --port 4173` after building the site.
The browser forwards input to `POST /api/story` and draws the resulting KGPUI
frame. Keep component state and layout in K. Use the browser adapter for canvas
painting, device scale, system preferences, clipboard access and focus transfer.
The development server holds up to 24 preview sessions in memory.

On static hosting, the preview loads a snapshot from
`/stories/v/kui-k/frames/`. Each story ships English and Chinese frames for both
themes. The names in `mobile.txt` also have frames rendered at 390px. A snapshot
can show the initial state only. Test clicks, typing and motion on the K server.

### Comparing a preview with Rust GPUI

The reference used for the website controls was `kense-labs/KUI` at `1bc549e`.
Match the viewport, locale, theme and motion preference before comparing a story.

| Behavior | Rust source | K source |
| --- | --- | --- |
| Scene size, padding, picker anchors and full-screen layouts | `apps/story/src/family_story.rs`, `apps/story/src/extra_story/pro_screens.rs` | `apps/story/host.k` |
| Button sizing, pressed state and loading feedback | `registry/src/components/button/`, `apps/story/src/base_buttons.rs` | `registry/components/button/` |
| Switches, single-choice controls and tab stops | `registry/src/primitives/form_choices.rs`, `apps/story/src/family_story/workspace.rs` | `registry/primitives/form_choices.k`, `registry/components/switch.k` |
| Calendar focus, range drafts and date bounds | `registry/src/primitives/form_dates.rs`, `apps/story/src/family_story/forms.rs` | `registry/primitives/form_dates.k`, `registry/components/date_range_picker.k` |
| Usage panel and independent scrolling | `registry/src/components/agent_usage.rs` | `registry/components/agent_usage.k`, `registry/engine/layout.k` |

Run `k test tests/story_parity_test.k` for the interaction checks. The registry
hash check verifies that the packaged K sources match the preview sources.
It does not compare the appearance of two renderers.
