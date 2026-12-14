// KUI Button presentation helpers.
// Exact 1:1 port of KUI registry/src/components/button/style.rs & DESIGN.md §5.

namespace kui;

import engine.color;
import foundation.tokens;
import primitives.sizing;

enum ButtonVariant {
    Primary,
    Secondary,
    Ghost,
    Danger,
}

struct ButtonChrome {
    pad_x: f32,
    min_h: f32,
    text: f32,
    line_height: f32,
    radius: f32,
    bg: kgpui::Hsla,
    fg: kgpui::Hsla,
    border: kgpui::Hsla,
}

fn button_chrome_with_radius(variant: ButtonVariant, sz: Size, colors: const ColorTokens&, radius: f32) -> ButtonChrome {
    let pad_x: f32 = match sz {
        Sm => 12.0,
        Md => 16.0,
        Lg => 20.0,
    };
    let min_h: f32 = match sz {
        Sm => 36.0,
        Md => 44.0,
        Lg => 50.0,
    };
    let bg = match variant {
        Primary => colors.accent,
        Secondary => colors.surface,
        Ghost => colors.background.opacity(0.0),
        Danger => colors.surface,
    };
    let fg = match variant {
        Primary => colors.accent_foreground,
        Secondary => colors.foreground,
        Ghost => colors.text_secondary,
        Danger => colors.danger,
    };
    let border = match variant {
        Primary => colors.accent,
        Secondary => colors.border,
        Ghost => colors.background.opacity(0.0),
        Danger => colors.border,
    };
    ButtonChrome {
        pad_x: pad_x,
        min_h: min_h,
        text: 14.0,
        line_height: 20.0,
        radius: radius,
        bg: bg,
        fg: fg,
        border: border,
    }
}

fn button_chrome(variant: ButtonVariant, sz: Size, colors: const ColorTokens&) -> ButtonChrome {
    button_chrome_with_radius(variant, sz, colors, SURFACE_RADIUS)
}

fn clone_with(look: ButtonChrome, bg: kgpui::Hsla, fg: kgpui::Hsla, border: kgpui::Hsla) -> ButtonChrome {
    ButtonChrome {
        pad_x: look.pad_x,
        min_h: look.min_h,
        text: look.text,
        line_height: look.line_height,
        radius: look.radius,
        bg: bg,
        fg: fg,
        border: border,
    }
}

fn button_disabled_chrome(variant: ButtonVariant, colors: const ColorTokens&, look: ButtonChrome) -> ButtonChrome {
    match variant {
        Primary => look.clone_with(look.bg, look.fg, look.border),
        Secondary => look.clone_with(colors.surface_muted, colors.text_muted, colors.border),
        Danger => look.clone_with(colors.surface_muted, colors.text_muted, colors.border),
        Ghost => look.clone_with(look.bg, colors.text_muted, look.border),
    }
}
