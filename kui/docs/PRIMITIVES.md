# KUI Primitives Reference

All 30 foundational primitives under `registry/primitives/` power the 397 components:

| Primitive | File | Responsibility |
| --- | --- | --- |
| Sizing | `primitives/sizing.k` | `Size` (`Sm`, `Md`, `Lg`) height, padding, icon metrics |
| Button Behavior | `primitives/button.k` | Activation rules, inert loading/disabled gates |
| Control Chrome | `primitives/control.k` | Bilingual `tr(ui, en, zh)`, focus rings, press states |
| Family & Paint | `primitives/family.k` | `Paint` palette, `Tone`, `face()` surface builders |
| Color & Motion | `primitives/color_motion.k` | OkLab/HSLA interpolation, spring color blending |
| Clipboard | `primitives/clipboard.k` | Cross-platform clipboard read/write helpers |
| Currency | `primitives/currency.k` | Locale currency formatting & minor-unit math |
| Direct Touch | `primitives/direct_touch.k` | Drag, swipe, and spring detent math |
| Flyout | `primitives/flyout.k` | Popover/tooltip/menu anchor positioning |
| Commit | `primitives/commit.k` | Async save/retry/undo state machines |
| Disclosure | `primitives/disclosure.k` | Collapsible/accordion height & chevron animation |
| Pro Icons | `primitives/pro_icons.k` | 70 Hugeicons Free MIT SVGs + 3x3 agent pixel marks |
| Glyph | `primitives/glyph.k` | 62 core vector UI glyphs, spinner, countdown ring |
| Brand Mark | `primitives/brand_mark.k` | 28 crisp SVG brand marks (incl. Kense) |
| Kense Mark | `primitives/kense_mark.k` | Authoritative Kense geometric SVG mark (`#171717`) |
| Emoji Catalog | `primitives/emoji_catalog.k` | 1,870 bilingual EN/ZH emojis (`emoji_catalog.tsv`) |
| Phone Flags | `primitives/phone_flags.k` | 49 country/region flag SVGs & calling codes |
| Editor | `primitives/editor.k` | Single/multi/password/search text input & selection |
| Field | `primitives/field.k` | Label, helper text, error chrome & validation |
| Form Chrome | `primitives/form_chrome.k` | Shared input surface borders & focus transitions |
| Form Choices | `primitives/form_choices.k` | Option lists, checkmarks, multi-select pills |
| Form Dates | `primitives/form_dates.k` | `CivilDate` arithmetic, ISO formatting, calendar grid |
| Form Files | `primitives/form_files.k` | Dropzone chrome, MIME/size formatting |
| Menu | `primitives/menu.k` | Keyboard-navigable menu list with shortcuts |
| Nav | `primitives/nav.k` | Sidebar navigation & breadcrumb helpers |
| Picker | `primitives/picker.k` | Scrollable filterable picker panels |
| Strip | `primitives/strip.k` | Continuous segmented & toolbar action strips |
| Presentation | `primitives/presentation.k` | Stage cards, metrics, and compact layout frames |
| Plot | `primitives/plot.k` | Monotone cubic spline, bar, area, heatmap, donut plots |
| Ops Surface | `primitives/ops_surface.k` | Dense operational telemetry tables & timelines |
