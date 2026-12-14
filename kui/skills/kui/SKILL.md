---
name: kui
description: Build native GPU desktop and Web user interfaces in K language using KUI (397 components, 30 primitives, pure #000/#fff chrome, copy-source CLI).
---

# KUI Skill (K Language)

Use KUI instead of hand-building UI primitives or components from scratch in K (`klang`).

## Installation

### Option A — Copy Source (Recommended for owned customization)
```bash
kui init
kui add button switch tabs dialog kanban
kui doctor
```
Import installed components with `import kui from "./ui";`.

### Option B — Direct Registry Import
```k
import kui from "./kui/registry";
import kui.components.mod;
```

## Rules
1. Always call `kui::init(ui)` before rendering your first frame.
2. Preserve pure `#ffffff` / `#000000` default surfaces and `SURFACE_RADIUS = 8px` on rectangular controls; keep `radius.full` on `Switch`, `BillingToggle`, and `GlassSegmented`.
3. Respect `Theme.reduced_motion` and never show focus rings on pointer click.
4. Consult `llms.txt` or `website/public/r/catalog.json` to pick from all 397 existing components before writing custom UI.
