# KUI Brand Marks

KUI ships **28 crisp SVG brand marks** in `registry/primitives/brand_mark.k` plus the standalone geometric **Kense** lockup in `registry/primitives/kense_mark.k`.

- **Kense Mark (`KENSE_MARK_SVG`)**: Uses `#171717` brand ink in light mode (or `currentColor` in dark monochrome lockups) exclusively on company headers and hero brand moments.
- **Third-Party Marks (`BrandMark` enum)**: Includes `Kense`, `GitHub`, `Linear`, `Slack`, `Discord`, `Notion`, `Figma`, `Vercel`, `Stripe`, `OpenAI`, `Anthropic`, `Google`, `Apple`, `Microsoft`, `AWS`, `Cloudflare`, `Docker`, `Postgres`, `Redis`, `Supabase`, `Rust`, `TypeScript`, `Python`, `Go`, `Swift`, `WebAssembly`, `Linux`, `X`.
- All marks are embedded as resolution-independent vector SVG paths rendered natively by `kui_ui::svg_el` on official `kgpui` GPU and Canvas2D.
