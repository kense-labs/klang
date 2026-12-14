// Phase 2 Foundation & Semantic HTML Unit Tests.
// Mirrors Rust tests in registry/src/foundation/tokens.rs, theme.rs, motion.rs, html.rs.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";

fn test_surface_radius_and_capsule_tokens() {
    let radius = kui::radius_tokens_default();
    assert(kui::SURFACE_RADIUS == 8.0);
    assert(radius.sm == 8.0 && radius.md == 8.0 && radius.lg == 8.0 && radius.panel == 8.0);
    assert(radius.full == 9999.0);
    assert(radius.full > radius.md);
    let space = kui::space_tokens_default();
    assert(space.one == 4.0 && space.two == 8.0 && space.three == 12.0 &&
           space.four == 16.0 && space.six == 24.0 && space.eight == 32.0);
}

fn test_light_and_dark_tokens_match_design_md() {
    let l = kui::color_tokens_light();
    assert(kui_ui::to_hex_rgb(l.background) == 0xffffff);
    assert(kui_ui::to_hex_rgb(l.foreground) == 0x000000);
    assert(kui_ui::to_hex_rgb(l.surface_muted) == 0xf5f5f5);
    assert(kui_ui::to_hex_rgb(l.text_secondary) == 0x525252);
    assert(kui_ui::to_hex_rgb(l.text_muted) == 0x737373);
    assert(kui_ui::to_hex_rgb(l.border) == 0xe5e5e5);
    assert(kui_ui::to_hex_rgb(l.border_strong) == 0xa3a3a3);
    assert(kui_ui::to_hex_rgb(l.accent) == 0x000000);
    assert(kui_ui::to_hex_rgb(l.accent_foreground) == 0xffffff);
    assert(kui_ui::to_hex_rgb(l.danger) == 0xb42318);
    assert(kui_ui::to_hex_rgb(l.success) == 0x16a34a);
    assert(kui_ui::to_hex_rgb(l.warning) == 0xd97706);

    let d = kui::color_tokens_dark();
    assert(kui_ui::to_hex_rgb(d.background) == 0x000000);
    assert(kui_ui::to_hex_rgb(d.foreground) == 0xffffff);
    assert(kui_ui::to_hex_rgb(d.surface_muted) == 0x1a1a1a);
    assert(kui_ui::to_hex_rgb(d.border) == 0x2a2a2a);
    assert(kui_ui::to_hex_rgb(d.accent) == 0xffffff);
    assert(kui_ui::to_hex_rgb(d.accent_foreground) == 0x000000);
    assert(kui_ui::to_hex_rgb(d.danger) == 0xf97066);
    assert(kui_ui::to_hex_rgb(d.success) == 0x4ade80);
    assert(kui_ui::to_hex_rgb(d.warning) == 0xfbbf24);
}

fn test_accent_follows_mode_and_resets() {
    let palette = kui::accent_blue();
    var theme = kui::theme_default();
    theme.tokens.radius.md = 12.0;
    theme.set_accent(palette);
    assert(kui_ui::hsla_eq(theme.tokens.colors.accent, palette.light));
    assert(theme.tokens.radius.md == 12.0);
    theme.toggle_mode();
    let dark = kui::color_tokens_dark();
    assert(kui_ui::hsla_eq(theme.tokens.colors.accent, palette.dark));
    assert(kui_ui::hsla_eq(theme.tokens.colors.focus_outline, palette.dark));
    assert(kui_ui::hsla_eq(theme.tokens.colors.danger, dark.danger));
    theme.set_accent(kui::accent_neutral());
    assert(kui_ui::hsla_eq(theme.tokens.colors.accent, dark.accent));
    assert(kui_ui::hsla_eq(theme.tokens.colors.accent_subtle, dark.accent_subtle));
    assert(kui_ui::hsla_eq(theme.tokens.colors.focus_outline, dark.focus_outline));
}

fn test_custom_accent_contrast_solver() {
    // Yellow custom accent (#ffea00) should pick black ink for legibility (> 4.5 contrast)
    var theme = kui::theme_default();
    theme.set_accent(kui::accent_custom(0xffea00));
    assert(kui_ui::to_hex_rgb(theme.tokens.colors.accent_foreground) == 0x000000);
    assert(kui_ui::contrast(theme.tokens.colors.focus_outline, theme.tokens.colors.surface_muted) >= 3.4);

    // Deep navy (#0f172a) should pick white ink
    theme.set_accent(kui::accent_custom(0x0f172a));
    assert(kui_ui::to_hex_rgb(theme.tokens.colors.accent_foreground) == 0xffffff);
}

fn test_motion_presets_and_reduced_motion() {
    let m = kui::motion_tokens();
    assert(m.instant.duration_ms == 80);
    assert(m.snappy.duration_ms == 120);
    assert(m.smooth.duration_ms == 220);
    assert(m.morph.duration_ms == 280);
    let eff = m.effective(m.morph, true);
    assert(eff.duration_ms == 0);
    assert(eff.ease == "linear");
}

fn test_semantic_html_backend() {
    let btn = kui::html_button(
        kui::HtmlButtonVariant.Primary,
        kui::HtmlSize.Md,
        false,
        false,
        "id=\"save\"",
        "Save",
    );
    assert(find(btn, "data-kui-control=\"button\"") >= 0);
    assert(find(btn, "data-variant=\"primary\"") >= 0);
    assert(find(btn, "--kui-height:44px;--kui-radius:8px") >= 0);
    assert(find(btn, ">Save</button>") >= 0);

    let loading_btn = kui::html_button(
        kui::HtmlButtonVariant.Secondary,
        kui::HtmlSize.Sm,
        false,
        true,
        "id=\"busy\"",
        "…",
    );
    assert(find(loading_btn, "aria-busy=\"true\" aria-disabled=\"true\"") >= 0);
    assert(find(loading_btn, "--kui-height:36px") >= 0);

    let search = kui::html_field(kui::HtmlInputMode.Search, "name=\"q\"");
    assert(find(search, "<input data-kui-control=\"field\" type=\"search\"") >= 0);

    let area = kui::html_field(kui::HtmlInputMode.Multi, "rows=\"4\"");
    assert(find(area, "<textarea data-kui-control=\"field\"") >= 0);
}
