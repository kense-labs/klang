// Global KUI theme state, light/dark modes, 6 accent presets + custom color contrast solver.
// Exact 1:1 port of KUI registry/src/foundation/theme.rs and DESIGN.md §2.

namespace kui;

import std;
import engine.color;
import engine.state;
import .tokens;

// Accent tints over light and dark controls. Transparent tints preserve the authored palette.
struct AccentPalette {
    light: kgpui::Hsla = kgpui::Hsla { .. },
    dark: kgpui::Hsla = kgpui::Hsla { .. },
}

fn accent_neutral() -> AccentPalette { AccentPalette { light: kgpui::transparent_black(), dark: kgpui::transparent_black() } }
fn accent_blue() -> AccentPalette { AccentPalette { light: kui_ui::rgb(0x245bc4), dark: kui_ui::rgb(0x8bb4ff) } }
fn accent_violet() -> AccentPalette { AccentPalette { light: kui_ui::rgb(0x7142b6), dark: kui_ui::rgb(0xbc9cff) } }
fn accent_teal() -> AccentPalette { AccentPalette { light: kui_ui::rgb(0x08776d), dark: kui_ui::rgb(0x68d4c4) } }
fn accent_rose() -> AccentPalette { AccentPalette { light: kui_ui::rgb(0xb93c67), dark: kui_ui::rgb(0xff94b3) } }
fn accent_amber() -> AccentPalette { AccentPalette { light: kui_ui::rgb(0x955a08), dark: kui_ui::rgb(0xf4be69) } }
fn accent_custom(hex: u32) -> AccentPalette {
    let c = kui_ui::rgb(hex);
    AccentPalette { light: c, dark: c }
}

fn accent_by_name(name: const u8[:]) -> AccentPalette {
    if name == "blue" { return accent_blue(); }
    if name == "violet" { return accent_violet(); }
    if name == "teal" { return accent_teal(); }
    if name == "rose" { return accent_rose(); }
    if name == "amber" { return accent_amber(); }
    let parsed, ok = kui_ui::parse_hex(name);
    if ok { return AccentPalette { light: parsed, dark: parsed }; }
    accent_neutral()
}

fn for_mode(p: AccentPalette, mode: ThemeMode) -> kgpui::Hsla {
    match mode {
        Light => p.light,
        Dark => p.dark,
    }
}

fn is_shared_color(p: AccentPalette) -> bool {
    kui_ui::hsla_eq(p.light, p.dark) && !p.light.is_transparent()
}

fn most_legible_ink(fill: kgpui::Hsla) -> kgpui::Hsla {
    let lum = kui_ui::luminance(fill);
    if (lum + 0.05) / 0.05 >= 1.05 / (lum + 0.05) {
        return kgpui::black();
    }
    kgpui::white()
}

// Preserve authored ink for a theme pair; pick black or white for a shared fill.
fn on_fill(p: AccentPalette, fill: kgpui::Hsla, authored: kgpui::Hsla) -> kgpui::Hsla {
    if p.is_shared_color() || kui_ui::contrast(fill, authored) < 4.5 {
        return most_legible_ink(fill);
    }
    authored
}

// Keep the hue of a custom focus ring or selected label while making it visible on its surface.
fn visible_ink(p: AccentPalette, preferred: kgpui::Hsla, surface: kgpui::Hsla, minimum: f32) -> kgpui::Hsla {
    if !p.is_shared_color() || kui_ui::contrast(preferred, surface) >= minimum {
        return preferred;
    }
    let toward = most_legible_ink(surface);
    var low: f32 = 0.0;
    var high: f32 = 1.0;
    for _ in 9 {
        let mid = (low + high) * 0.5;
        if kui_ui::contrast(preferred.blend(toward.opacity(mid)), surface) >= minimum {
            high = mid;
        } else {
            low = mid;
        }
    }
    preferred.blend(toward.opacity(high))
}

// Tint the hover surface away from its text when tinting toward it would erase contrast.
fn hover_tint(p: AccentPalette, fill: kgpui::Hsla, ink: kgpui::Hsla, amount: f32) -> kgpui::Hsla {
    if p.is_shared_color() && kui_ui::contrast(fill.blend(ink.opacity(amount)), ink) < 4.5 {
        return most_legible_ink(ink);
    }
    ink
}

// Application-wide KUI theme. Installed by `kui::init()`.
struct Theme {
    mode: ThemeMode,
    tokens: Tokens,
    reduced_motion: bool,
    accent: AccentPalette,
}

fn theme_default() -> Theme {
    Theme {
        mode: ThemeMode.Light,
        tokens: tokens_for_mode(ThemeMode.Light),
        reduced_motion: false,
        accent: accent_neutral(),
    }
}

fn set_accent(t: Theme&, palette: AccentPalette) {
    t.accent = palette;
    let tint = palette.for_mode(t.mode);
    let base = match t.mode {
        Light => color_tokens_light(),
        Dark => color_tokens_dark(),
    };
    t.tokens.colors.accent = base.accent.blend(tint);
    t.tokens.colors.accent_foreground = palette.on_fill(t.tokens.colors.accent, base.accent_foreground);
    t.tokens.colors.focus_outline = palette.visible_ink(base.focus_outline.blend(tint), t.tokens.colors.surface_muted, 3.5);
    t.tokens.colors.accent_subtle = base.accent_subtle.blend(tint.opacity(0.16));
}

fn set_mode(t: Theme&, mode: ThemeMode) {
    t.mode = mode;
    t.tokens = tokens_for_mode(mode);
    t.set_accent(t.accent);
}

fn toggle_mode(t: Theme&) {
    t.set_mode(t.mode.toggle());
}

// Global active Theme instance (mirrors GPUI `Theme::global(cx)` / `Theme::global_mut(cx)`).
var g_theme: Theme = theme_default();
var g_theme_initialized: bool = false;

fn theme_global() -> const Theme& { g_theme }
fn theme_global_mut() -> Theme& { g_theme }

fn sync_theme_to_ui(ui: kui_ui::Ui&) {
    ui.dark_mode = g_theme.mode == ThemeMode.Dark;
    ui.reduced_motion = g_theme.reduced_motion;
}
