# AGENTS.md — Guidelines for Coding Agents Working on KUI (K Language)

## Core Rules

1. **Pure K Implementation**: All engine, foundation, primitive, component, CLI, catalog, story, and site generator logic lives in pure `.k` files compiled with `klang` (`k`).
2. **Preview = Source**: Never duplicate component code between `registry/` and `apps/story/` or `apps/web/`. After modifying any file under `registry/`, run:
   ```bash
   k run tools/registry-build/main.k -- build --root .
   k run tools/registry-build/main.k -- verify-preview --root .
   ```
3. **K Language Idioms (`klang >= 0.4.1`)**:
   - Avoid reserved words `pad` and `block` as identifiers.
   - Use flat single-level namespaces (`namespace kui_<snake>;` for components, `namespace kui;` for foundation/primitives/button, `namespace kui_ui;` for the KUI bridge to official `kense-labs/KGPUI`, `namespace kgpui;` reserved exclusively for official `vendor/kgpui/`).
   - Keep `registry/engine/gpu.k` isolated from `registry/kui.k` so headless tests, CLI tools, and web builds stay SDL-free and fast.
   - Avoid chaining multiple `.when(cond) { ... }` HOF blocks in a single expression; prefer plain `if cond { el = el...; }`.
   - Never hold resizable arrays (`T[>..]`) live across a recursive call inside a `recursive fn` (§7.8); wrap scratch buffers in an inner `{ ... }` block before recursing.
4. **Design Invariants**:
   - Keep default chrome pure `#ffffff` / `#000000`.
   - Keep `SURFACE_RADIUS = 8px` on rectangular controls and `radius.full` on `Switch`, `BillingToggle`, and `GlassSegmented`.
   - Never paint focus rings on pointer click; honor `Theme.reduced_motion`.
5. **Verification Gate**: Run `./scripts/verify-all.sh` before considering any task complete.
