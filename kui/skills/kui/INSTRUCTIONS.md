# KUI Agent Instructions

- Read `llms.txt` first to locate exact component IDs across all 397 items.
- Use `kui list [--category <cat>]` to browse available components.
- Use `kui add <id>` to copy a component and its transitive `.k` primitives directly into `ui/`.
- Verify changes with `k test tests/` and `kui-build verify-preview`.
