// Semantic color, spacing, radius, and typography tokens for KUI chrome.
// Exact 1:1 port of KUI registry/src/foundation/tokens.rs and DESIGN.md.

namespace kui;

import engine.color;

enum ThemeMode {
    Light,
    Dark,
}

fn toggle(m: ThemeMode) -> ThemeMode {
    match m {
        Light => ThemeMode.Dark,
        Dark => ThemeMode.Light,
    }
}

// Semantic color tokens. Default chrome is pure black/white (DESIGN.md).
struct ColorTokens {
    background: kgpui::Hsla,
    surface: kgpui::Hsla,
    surface_muted: kgpui::Hsla,
    foreground: kgpui::Hsla,
    text_secondary: kgpui::Hsla,
    text_muted: kgpui::Hsla,
    border: kgpui::Hsla,
    border_strong: kgpui::Hsla,
    accent: kgpui::Hsla,
    accent_foreground: kgpui::Hsla,
    accent_subtle: kgpui::Hsla,
    danger: kgpui::Hsla,
    danger_foreground: kgpui::Hsla,
    success: kgpui::Hsla,
    warning: kgpui::Hsla,
    focus_outline: kgpui::Hsla,
}

fn color_tokens_light() -> ColorTokens {
    ColorTokens {
        background: kui_ui::rgb(0xffffff),
        surface: kui_ui::rgb(0xffffff),
        surface_muted: kui_ui::rgb(0xf5f5f5),
        foreground: kui_ui::rgb(0x000000),
        text_secondary: kui_ui::rgb(0x525252),
        text_muted: kui_ui::rgb(0x737373),
        border: kui_ui::rgb(0xe5e5e5),
        border_strong: kui_ui::rgb(0xa3a3a3),
        accent: kui_ui::rgb(0x000000),
        accent_foreground: kui_ui::rgb(0xffffff),
        accent_subtle: kui_ui::rgb(0xf5f5f5),
        danger: kui_ui::rgb(0xb42318),
        danger_foreground: kui_ui::rgb(0xffffff),
        success: kui_ui::rgb(0x16a34a),
        warning: kui_ui::rgb(0xd97706),
        focus_outline: kui_ui::rgb(0x000000),
    }
}

fn color_tokens_dark() -> ColorTokens {
    ColorTokens {
        background: kui_ui::rgb(0x000000),
        surface: kui_ui::rgb(0x000000),
        surface_muted: kui_ui::rgb(0x1a1a1a),
        foreground: kui_ui::rgb(0xffffff),
        text_secondary: kui_ui::rgb(0xa3a3a3),
        text_muted: kui_ui::rgb(0x737373),
        border: kui_ui::rgb(0x2a2a2a),
        border_strong: kui_ui::rgb(0x525252),
        accent: kui_ui::rgb(0xffffff),
        accent_foreground: kui_ui::rgb(0x000000),
        accent_subtle: kui_ui::rgb(0x1a1a1a),
        danger: kui_ui::rgb(0xf97066),
        danger_foreground: kui_ui::rgb(0x000000),
        success: kui_ui::rgb(0x4ade80),
        warning: kui_ui::rgb(0xfbbf24),
        focus_outline: kui_ui::rgb(0xffffff),
    }
}

// Kense brand ink (logo lockup and brand moments ONLY, never default accent).
let KENSE_BRAND_HEX: u32 = 0x171717;
let KENSE_ON_BRAND_HEX: u32 = 0xffffff;

// Default corner radius of every rectangular KUI surface (8px).
// Capsule switches/toggles and circular artwork keep `radius.full` (9999px).
let SURFACE_RADIUS: f32 = 8.0;

struct RadiusTokens {
    sm: f32 = 8.0,
    md: f32 = 8.0,
    lg: f32 = 8.0,
    panel: f32 = 8.0,
    full: f32 = 9999.0,
}

fn radius_tokens_default() -> RadiusTokens {
    RadiusTokens { sm: SURFACE_RADIUS, md: SURFACE_RADIUS, lg: SURFACE_RADIUS, panel: SURFACE_RADIUS, full: 9999.0 }
}

struct SpaceTokens {
    one: f32 = 4.0,
    two: f32 = 8.0,
    three: f32 = 12.0,
    four: f32 = 16.0,
    six: f32 = 24.0,
    eight: f32 = 32.0,
}

fn space_tokens_default() -> SpaceTokens {
    SpaceTokens { one: 4.0, two: 8.0, three: 12.0, four: 16.0, six: 24.0, eight: 32.0 }
}

struct Tokens {
    colors: ColorTokens,
    radius: RadiusTokens,
    space: SpaceTokens,
}

fn tokens_for_mode(mode: ThemeMode) -> Tokens {
    Tokens {
        colors: match mode {
            Light => color_tokens_light(),
            Dark => color_tokens_dark(),
        },
        radius: radius_tokens_default(),
        space: space_tokens_default(),
    }
}
