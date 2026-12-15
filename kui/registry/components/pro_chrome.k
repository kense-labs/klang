// Shared visual tokens, spring-driven controls, and motion primitives for KUI Pro screens.
// Exact 1:1 port of KUI registry/src/components/pro_chrome.rs & DESIGN.md §6.

namespace kui;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.text;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;

enum ProBtnStyle {
    Primary,
    Secondary,
    Ghost,
    Danger,
    Subtle,
}

enum ProPresence {
    Hidden,
    Online,
    Away,
    Busy,
}

enum ProTone {
    Neutral,
    Blue,
    Green,
    Amber,
    Red,
    Purple,
}

struct ProPalette {
    dark: bool,
    page: kgpui::Hsla,
    side_tint: kgpui::Hsla,
    panel: kgpui::Hsla,
    card: kgpui::Hsla,
    tray: kgpui::Hsla,
    subtle: kgpui::Hsla,
    chip: kgpui::Hsla,
    chip_hover: kgpui::Hsla,
    hover: kgpui::Hsla,
    select: kgpui::Hsla,
    line: kgpui::Hsla,
    line_soft: kgpui::Hsla,
    line_strong: kgpui::Hsla,
    strong: kgpui::Hsla,
    ink: kgpui::Hsla,
    text: kgpui::Hsla,
    muted: kgpui::Hsla,
    faint: kgpui::Hsla,
    primary: kgpui::Hsla,
    on_primary: kgpui::Hsla,
    focus: kgpui::Hsla,
    accent_info: kgpui::Hsla,
    accent_soft: kgpui::Hsla,
    blue: kgpui::Hsla,
    green: kgpui::Hsla,
    green_ink: kgpui::Hsla,
    green_soft: kgpui::Hsla,
    amber: kgpui::Hsla,
    amber_ink: kgpui::Hsla,
    amber_soft: kgpui::Hsla,
    orange: kgpui::Hsla,
    red: kgpui::Hsla,
    red_ink: kgpui::Hsla,
    red_soft: kgpui::Hsla,
    purple: kgpui::Hsla,
    pink: kgpui::Hsla,
    teal: kgpui::Hsla,
    cyan: kgpui::Hsla,
    logo_tile: kgpui::Hsla,
}

// Evaluate cubic-bezier(0.22, 1.0, 0.36, 1.0) on t in [0, 1] (matches pro_chrome.rs `pro_ease`).
fn pro_ease(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    if t <= 0.0 || t >= 1.0 { return t; }
    var u = t;
    for _ in 0..6 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * 0.22 + 3.0 * inv * u * u * 0.36 + u * u * u;
        let dx = 3.0 * inv * inv * 0.22 + 6.0 * inv * u * (0.36 - 0.22) + 3.0 * u * u * (1.0 - 0.36);
        if abs(dx) < 0.00001 { break; }
        u = kui_ui::clamp01(u - (x - t) / dx);
    }
    let inv = 1.0 - u;
    3.0 * inv * inv * u + 3.0 * inv * u * u + u * u * u
}

// Premultiplied RGBA color interpolation without HSL hue-wrap artifacts (matches `pro_mix_color`).
fn pro_mix_color(from: kgpui::Hsla, to: kgpui::Hsla, t_in: f32) -> kgpui::Hsla {
    kui_ui::mix_color(from, to, t_in)
}

fn pro_palette() -> ProPalette {
    let t = theme_global();
    let dark = t.mode == ThemeMode.Dark;
    let c = t.tokens.colors;
    if dark {
        return ProPalette {
            dark: true,
            page: kui_ui::rgb(0x0e0e10),
            side_tint: kui_ui::rgb(0x111113),
            panel: kui_ui::rgb(0x141416),
            card: kui_ui::rgb(0x1b1b1e),
            tray: kui_ui::rgb(0x1d1d20),
            subtle: kui_ui::rgb(0x18181b),
            chip: kgpui::hsla(0.0, 0.0, 1.0, 0.06),
            chip_hover: kgpui::hsla(0.0, 0.0, 1.0, 0.09),
            hover: kgpui::hsla(0.0, 0.0, 1.0, 0.05),
            select: kgpui::hsla(0.0, 0.0, 1.0, 0.08),
            line: kgpui::hsla(0.0, 0.0, 1.0, 0.08),
            line_soft: kgpui::hsla(0.0, 0.0, 1.0, 0.05),
            line_strong: kgpui::hsla(0.0, 0.0, 1.0, 0.14),
            strong: kui_ui::rgb(0xffffff),
            ink: kgpui::hsla(0.0, 0.0, 1.0, 0.90),
            text: kgpui::hsla(0.0, 0.0, 1.0, 0.62),
            muted: kgpui::hsla(0.0, 0.0, 1.0, 0.45),
            faint: kgpui::hsla(0.0, 0.0, 1.0, 0.28),
            primary: c.accent,
            on_primary: c.accent_foreground,
            focus: c.focus_outline,
            accent_info: kui_ui::rgb(0x4fb0fe),
            accent_soft: kgpui::hsla(207.0 / 360.0, 0.99, 0.65, 0.16),
            blue: kui_ui::rgb(0x4fb0fe),
            green: kui_ui::rgb(0x7dcf9f),
            green_ink: kui_ui::rgb(0x7dcf9f),
            green_soft: kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.14),
            amber: kui_ui::rgb(0xe6c24d),
            amber_ink: kui_ui::rgb(0xffb35c),
            amber_soft: kgpui::hsla(46.0 / 360.0, 0.75, 0.60, 0.15),
            orange: kui_ui::rgb(0xf2a15c),
            red: kui_ui::rgb(0xff6b5f),
            red_ink: kui_ui::rgb(0xff8a7a),
            red_soft: kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.14),
            purple: kui_ui::rgb(0xb98af0),
            pink: kui_ui::rgb(0xf06db5),
            teal: kui_ui::rgb(0x4fc3b4),
            cyan: kui_ui::rgb(0x5cc6ee),
            logo_tile: kui_ui::rgb(0x27272b),
        };
    }
    ProPalette {
        dark: false,
        page: kui_ui::rgb(0xf8f8f8),
        side_tint: kui_ui::rgb(0xfcfcfc),
        panel: kui_ui::rgb(0xffffff),
        card: kui_ui::rgb(0xffffff),
        tray: kui_ui::rgb(0xf4f4f4),
        subtle: kui_ui::rgb(0xfafafa),
        chip: kgpui::hsla(0.0, 0.0, 0.0, 0.04),
        chip_hover: kgpui::hsla(0.0, 0.0, 0.0, 0.065),
        hover: kgpui::hsla(0.0, 0.0, 0.0, 0.032),
        select: kgpui::hsla(0.0, 0.0, 0.0, 0.055),
        line: kgpui::hsla(0.0, 0.0, 0.0, 0.07),
        line_soft: kgpui::hsla(0.0, 0.0, 0.0, 0.045),
        line_strong: kgpui::hsla(0.0, 0.0, 0.0, 0.12),
        strong: kui_ui::rgb(0x000000),
        ink: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        text: kgpui::hsla(0.0, 0.0, 0.0, 0.61),
        muted: kgpui::hsla(0.0, 0.0, 0.0, 0.45),
        faint: kgpui::hsla(0.0, 0.0, 0.0, 0.28),
        primary: c.accent,
        on_primary: c.accent_foreground,
        focus: c.focus_outline,
        accent_info: kui_ui::rgb(0x0070d6),
        accent_soft: kgpui::hsla(209.0 / 360.0, 1.0, 0.44, 0.09),
        blue: kui_ui::rgb(0x0190fe),
        green: kui_ui::rgb(0x5fc88a),
        green_ink: kui_ui::rgb(0x1e8a4f),
        green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
        amber: kui_ui::rgb(0xe8b000),
        amber_ink: kui_ui::rgb(0xb25e00),
        amber_soft: kgpui::hsla(45.0 / 360.0, 1.0, 0.45, 0.13),
        orange: kui_ui::rgb(0xf28a2e),
        red: kui_ui::rgb(0xf04438),
        red_ink: kui_ui::rgb(0xc4320a),
        red_soft: kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10),
        purple: kui_ui::rgb(0xa651f0),
        pink: kui_ui::rgb(0xee3e9e),
        teal: kui_ui::rgb(0x13b3a0),
        cyan: kui_ui::rgb(0x14b3f0),
        logo_tile: kui_ui::rgb(0xffffff),
    }
}

fn pro_btn(
    ui: kui_ui::Ui&,
    id_name: const u8[:],
    label: const u8[:],
    style_kind: ProBtnStyle = ProBtnStyle.Secondary,
    height_px: f32 = 32.0,
) -> kui_ui::El, bool {
    let p = pro_palette();
    let eid = kui_ui::eid_hash(id_name);
    let small = height_px <= 29.0;
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .when(bc.a > 0.001) { it.border_1().border_color(bc) }
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    return el, ui.was_clicked(eid);
}

fn pro_btn_icon(
    ui: kui_ui::Ui&,
    id_name: const u8[:],
    icon: ProIcon,
    label: const u8[:],
    style_kind: ProBtnStyle = ProBtnStyle.Secondary,
    height_px: f32 = 32.0,
) -> kui_ui::El, bool {
    let p = pro_palette();
    let eid = kui_ui::eid_hash(id_name);
    let small = height_px <= 29.0;
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
    let isz = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .when(bc.a > 0.001) { it.border_1().border_color(bc) }
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(pro_icon(ui, icon, isz, fg_c))
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    return el, ui.was_clicked(eid);
}

fn pro_icon_btn(ui: kui_ui::Ui&, id_name: const u8[:], icon: ProIcon, label: const u8[:], size_px: f32 = 28.0, active: bool = false) -> kui_ui::El, bool {
    let p = pro_palette();
    let eid = kui_ui::eid_hash(id_name);
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }));
    return el, ui.was_clicked(eid);
}

// Capsule switch (DESIGN.md capsule rule: 34x20px pro_switch with KUI spring thumb travel).
fn pro_switch(ui: kui_ui::Ui&, id_name: const u8[:], checked: bool&, label: const u8[:] = "") -> kui_ui::El, bool {
    let p = pro_palette();
    let rm = disabled_motion();
    let eid = kui_ui::eid_hash(id_name);
    var toggled = false;
    if ui.was_clicked(eid) {
        checked = !checked;
        toggled = true;
    }
    let pos = pro_phase(ui, kui_ui::eid_child(eid, "position"), checked, 0.28, 0.28);
    let tint = pro_phase(ui, kui_ui::eid_child(eid, "tint"), checked, 0.22, 0.22);
    let hov = pro_snappy(ui, kui_ui::eid_child(eid, "hover"), ui.is_hovered(eid));
    let pressed = ui.control_pressed(eid) && ui.is_hovered(eid);
    let extra = if rm { 0.0 } else { 3.5 * pro_snappy(ui, kui_ui::eid_child(eid, "stretch"), pressed) };
    let off_track = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xe2e2e2) };
    let off_hover = pro_mix_color(off_track, p.ink, 0.08 * hov);
    let track_bg = pro_mix_color(off_hover, p.primary, tint);
    let thumb_bg = pro_mix_color(kgpui::white(), p.on_primary, tint);
    let thumb_x = 2.0 + pos * (14.0 - extra);

    let track = kui_ui::div(ui)
        .relative()
        .flex_none()
        .w(34.0)
        .h(20.0)
        .rounded_full()
        .bg(track_bg)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(thumb_x)
                .top(2.0)
                .w(16.0 + extra)
                .h(16.0)
                .rounded_full()
                .bg(thumb_bg)
                .when(!p.dark) { it.shadow_sm() }
        );
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Switch)
        .aria_label(if label.len > 0 { label } else { id_name })
        .tab_index(0)
        .checked(checked)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(track)
        .when(label.len > 0) {
            it.child(kui_ui::text_el(ui, label).text_size(13.0).font_medium().text_color(p.ink))
        };
    return el, toggled;
}

// Compact status badge (20px height) with optional leading dot (matches pro_chrome.rs `pro_badge`).
fn pro_badge(ui: kui_ui::Ui&, label: const u8[:], tone: ProTone = ProTone.Neutral, dot: bool = false) -> kui_ui::El {
    let p = pro_palette();
    let bg_c = match tone {
        Neutral => p.chip,
        Blue => p.accent_soft,
        Green => p.green_soft,
        Amber => p.amber_soft,
        Red => p.red_soft,
        Purple => p.purple.opacity(0.14),
    };
    let fg_c = match tone {
        Neutral => p.muted,
        Blue => p.blue,
        Green => p.green_ink,
        Amber => p.amber_ink,
        Red => p.red_ink,
        Purple => p.purple,
    };
    let dot_c = match tone {
        Neutral => p.muted,
        Blue => p.blue,
        Green => p.green,
        Amber => p.amber,
        Red => p.red,
        Purple => p.purple,
    };
    var row = kui_ui::div(ui)
        .h(20.0)
        .px_pad(7.0)
        .flex_none()
        .rounded(6.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if dot {
        row = row.child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot_c));
    }
    row.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn infer_app_brand(name: const u8[:]) -> BrandMark, bool {
    if contains_ci(name, "claude") || contains_ci(name, "opus") || contains_ci(name, "sonnet") || contains_ci(name, "haiku") || contains_ci(name, "anthropic") { return BrandMark.Claude, true; }
    if contains_ci(name, "openai") || contains_ci(name, "gpt") || contains_ci(name, "codex") { return BrandMark.OpenAi, true; }
    if contains_ci(name, "gemini") { return BrandMark.Gemini, true; }
    if contains_ci(name, "deepseek") { return BrandMark.DeepSeek, true; }
    if contains_ci(name, "mistral") { return BrandMark.Mistral, true; }
    if contains_ci(name, "qwen") { return BrandMark.Qwen, true; }
    if contains_ci(name, "llama") || contains_ci(name, "meta") { return BrandMark.Meta, true; }
    if contains_ci(name, "grok") || contains_ci(name, "xai") { return BrandMark.XAi, true; }
    if contains_ci(name, "github") { return BrandMark.GitHub, true; }
    if contains_ci(name, "linear") { return BrandMark.Linear, true; }
    if contains_ci(name, "postgres") { return BrandMark.Postgres, true; }
    if contains_ci(name, "meet") { return BrandMark.Meet, true; }
    if contains_ci(name, "zoom") { return BrandMark.Zoom, true; }
    if contains_ci(name, "slack") { return BrandMark.Slack, true; }
    if contains_ci(name, "notion") { return BrandMark.Notion, true; }
    if contains_ci(name, "figma") { return BrandMark.Figma, true; }
    if contains_ci(name, "vercel") { return BrandMark.Vercel, true; }
    if contains_ci(name, "stripe") { return BrandMark.Stripe, true; }
    if contains_ci(name, "supabase") { return BrandMark.Supabase, true; }
    if contains_ci(name, "raycast") { return BrandMark.Raycast, true; }
    if contains_ci(name, "jira") { return BrandMark.Jira, true; }
    if contains_ci(name, "aws") { return BrandMark.Aws, true; }
    if contains_ci(name, "gmail") { return BrandMark.Gmail, true; }
    if contains_ci(name, "drive") { return BrandMark.Drive, true; }
    if contains_ci(name, "retool") { return BrandMark.Retool, true; }
    if contains_ci(name, "intercom") { return BrandMark.Intercom, true; }
    if contains_ci(name, "zendesk") { return BrandMark.Zendesk, true; }
    if contains_ci(name, "hubspot") { return BrandMark.HubSpot, true; }
    if contains_ci(name, "kense") { return BrandMark.Kense, true; }
    return BrandMark.Kense, false;
}

fn infer_agent_brand(seed: const u8[:]) -> BrandMark, bool {
    let bm, ok = infer_app_brand(seed);
    if ok { return bm, true; }
    if contains_ci(seed, "orchestrat") || contains_ci(seed, "writer") || contains_ci(seed, "research") || contains_ci(seed, "lead") || contains_ci(seed, "launch") || contains_ci(seed, "support") || contains_ci(seed, "planner") || contains_ci(seed, "review") || contains_ci(seed, "editor") || contains_ci(seed, "design") || contains_ci(seed, "copy") {
        return BrandMark.Claude, true;
    }
    if contains_ci(seed, "coder") || contains_ci(seed, "code") || contains_ci(seed, "release") || contains_ci(seed, "inspect") || contains_ci(seed, "engineer") || contains_ci(seed, "build") || contains_ci(seed, "test") || contains_ci(seed, "commit") || contains_ci(seed, "migrat") || contains_ci(seed, "patch") || contains_ci(seed, "deploy") {
        return BrandMark.OpenAi, true;
    }
    if contains_ci(seed, "ops") || contains_ci(seed, "analyst") || contains_ci(seed, "search") || contains_ci(seed, "data") || contains_ci(seed, "triage") || contains_ci(seed, "router") || contains_ci(seed, "monitor") || contains_ci(seed, "audit") {
        return BrandMark.Gemini, true;
    }
    return BrandMark.Kense, false;
}

// Rounded square tile showing an app or provider mark, with neutral fallback (matches `pro_app_tile`).
fn pro_app_tile(ui: kui_ui::Ui&, app: const u8[:], size_px: f32 = 28.0) -> kui_ui::El {
    let p = pro_palette();
    let r = max(5.0, min(8.0, size_px * 0.25));
    let bm, has_bm = infer_app_brand(app);
    let artwork = pro_app_artwork(app);
    if artwork.len > 0 && contains_ci(app, "stripe") {
        return kui_ui::div(ui).size(size_px).rounded(r).overflow_hidden().flex_none()
            .child(kui_ui::svg_el(ui, artwork, size_px, 24.0, p.ink));
    }
    let side = round(size_px * 0.58);
    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let content = if artwork.len > 0 {
        kui_ui::svg_el(ui, artwork, side, 24.0, p.ink)
    } else if has_bm {
        brand_mark_el(ui, bm, side, p.ink)
    } else {
        let inits = person_initials(app);
        kui_ui::text_el(ui, inits).text_size(max(9.0, size_px * 0.40)).font_semibold().text_color(p.ink)
    };
    var tile = kui_ui::div(ui)
        .size(size_px)
        .flex_none()
        .rounded(r)
        .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kgpui::white() })
        .border_1()
        .border_color(bdr)
        .flex_row()
        .items_center()
        .justify_center()
        .child(content);
    if !p.dark && size_px >= 24.0 { tile = tile.shadow_sm(); }
    tile
}

// Deterministic pastel person or workspace avatar with optional square corners & presence dot.
fn pro_person_avatar(
    ui: kui_ui::Ui&,
    name: const u8[:],
    size_px: f32 = 28.0,
    square: bool = false,
    status: ProPresence = ProPresence.Hidden,
) -> kui_ui::El {
    let p = pro_palette();
    let hues: f32[8] = [214.0, 152.0, 40.0, 22.0, 330.0, 268.0, 174.0, 196.0];
    let h = hues[person_hue_index(name)] / 360.0;
    let bg_c = if p.dark { kgpui::hsla(h, 0.28, 0.24, 1.0) } else { kgpui::hsla(h, 0.70, 0.92, 1.0) };
    let fg_c = if p.dark { kgpui::hsla(h, 0.60, 0.80, 1.0) } else { kgpui::hsla(h, 0.48, 0.36, 1.0) };
    let rad = if square { size_px * 0.30 } else { 999.0 };
    let fs = max(8.5, min(14.0, size_px * 0.38));
    let inits = person_initials(name);
    var wrap = kui_ui::div(ui)
        .relative()
        .size(size_px)
        .flex_none()
        .child(
            kui_ui::div(ui)
                .size_full()
                .rounded(rad)
                .bg(bg_c)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, inits).text_size(fs).font_semibold().text_color(fg_c))
        );
    if status != ProPresence.Hidden {
        let dot_s = max(6.0, min(10.0, size_px * 0.28));
        let dot_c = match status {
            Online => p.green,
            Away => p.amber,
            Busy => p.red,
            Hidden => kgpui::transparent_black(),
        };
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .right(if square { -1.5 } else { 0.0 })
                .bottom(if square { -1.5 } else { 0.0 })
                .size(dot_s)
                .rounded_full()
                .bg(dot_c)
                .border_1()
                .border_color(p.panel)
        );
    }
    wrap
}

// Render AI model/agent mark tile (resolves provider SVG mark when recognizable, else 3x3 pixel grid).
fn pro_agent_avatar(ui: kui_ui::Ui&, seed: const u8[:], size_px: f32 = 28.0) -> kui_ui::El {
    agent_avatar(ui,seed,size_px,pro_palette().blue,false)
}

fn agent_avatar(ui: kui_ui::Ui&, seed: const u8[:], size_px: f32, ink: kgpui::Hsla, working: bool) -> kui_ui::El {
    let p = pro_palette();
    let animate = working && !ui.reduced_motion && !disabled_motion();
    let ms = (kui_ui::now_ms() % 13200) as f32;
    if animate { ui.request_animation_frame(); }
    let rad = max(5.0, min(9.0, size_px * 0.28));
    let tile_bg = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xffffff) };
    let pulse = 0.23+0.07*sin(ms*6.283185/1100.0);
    let bdr = if animate { pro_mix_color(p.line,ink,pulse*2.2) } else if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let bm, has_bm = infer_agent_brand(seed);
    if has_bm {
        return kui_ui::div(ui)
            .size(size_px)
            .flex_none()
            .rounded(rad)
            .bg(tile_bg)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(brand_mark_el(ui, bm, max(11.0, size_px * 0.58), p.ink));
    }
    let cells = agent_pixel_cells(seed);
    let sq: f32 = if size_px <= 20.0 { 3.0 } else if size_px <= 26.0 { 3.5 } else if size_px <= 34.0 { 4.0 } else { 5.0 };
    let gap: f32 = if size_px <= 20.0 { 1.0 } else if size_px <= 26.0 { 1.5 } else { 2.0 };
    var grid = kui_ui::div(ui).flex_none().flex_col().gap(gap);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_none().flex_row().gap(gap);
        for c in 0..3 {
            let i = r*3+c;
            var alpha: f32 = if cells[i] { 1.0 } else { 0.0 };
            if animate {
                let wave = 0.60+0.40*cos((ms+AGENT_WAVE_MS[i])*6.283185/1200.0);
                alpha = if cells[i] { wave } else { 0.16*wave };
            }
            row = row.child(kui_ui::div(ui).size(sq).flex_none().rounded(max(0.8,sq*0.25)).bg(ink.opacity(alpha)));
        }
        grid = grid.child(row);
    }
    kui_ui::div(ui).size(size_px).rounded(round(rad)).bg(tile_bg).border_1().border_color(bdr).flex_none()
        .flex_row().items_center().justify_center().child(grid)
}

fn pro_spring_bar(ui: kui_ui::Ui&, frac: f32, fill_color: kgpui::Hsla, height_px: f32 = 6.0) -> kui_ui::El {
    let p = pro_palette();
    let f = kui_ui::clamp01(frac);
    kui_ui::div(ui)
        .w_full()
        .h(height_px)
        .rounded_full()
        .bg(p.tray)
        .overflow_hidden()
        .child(kui_ui::div(ui).w_pct(f).h_full().rounded_full().bg(fill_color))
}

fn pro_progress_ring(ui: kui_ui::Ui&, frac: f32, size_px: f32 = 36.0, fill_color: kgpui::Hsla = kui_ui::rgb(0x2563eb), stroke: f32 = 0.0) -> kui_ui::El {
    let p = pro_palette();
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = size_px * 0.5;
    let cy = size_px * 0.5;
    let r = size_px * 0.38;
    let sw = if stroke > 0.0 { stroke } else { max(2.5, size_px * 0.11) };
    pb.add_circle(cx, cy, r, 24);
    pb.stroke_into(dl, sw, p.line_strong, true);
    let f = kui_ui::clamp01(frac);
    if f > 0.005 {
        pb.reset();
        let a0 = -(PI as f32) * 0.5;
        pb.add_arc(cx, cy, r, a0, a0 + f * TAU, 24);
        pb.stroke_into(dl, sw, fill_color, true);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn pro_trend_canvas(ui: kui_ui::Ui&, series: const f32[:], w_px: f32, h_px: f32, stroke_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if series.len >= 2 {
        var mx: f32 = 1.0;
        for v in series { if v > mx { mx = v; } }
        let margin_px: f32 = 4.0;
        let pw = max(4.0, w_px - margin_px * 2.0);
        let ph = max(4.0, h_px - margin_px * 2.0);
        for i in 0..series.len {
            let x = margin_px + (i as f32) / (series.len - 1) * pw;
            let y = margin_px + ph - (series[i] / mx) * ph;
            if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        }
        pb.stroke_into(dl, 2.0, stroke_c, true);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn pro_skeleton_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32 = 12.0) -> kui_ui::El {
    let p = pro_palette();
    kui_ui::div(ui).w(w_px).h(h_px).rounded(6.0).bg(p.chip)
}

// Skeleton placeholder bar with synchronized sweep opacity (matches pro_chrome.rs `pro_skeleton_bar`).
fn pro_skeleton_bar_shimmer(ui: kui_ui::Ui&, w_px: f32, h_px: f32, radius: f32, phase: f32) -> kui_ui::El {
    let p = pro_palette();
    let pulse: f32 = if disabled_motion() || ui.reduced_motion {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    kui_ui::div(ui).w(w_px).h(h_px).rounded(radius).bg(p.chip_hover.opacity(pulse))
}

fn pro_empty_state(ui: kui_ui::Ui&, icon: ProIcon, title: const u8[:], desc: const u8[:]) -> kui_ui::El {
    let p = pro_palette();
    kui_ui::div(ui)
        .w_full()
        .p(28.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .rounded(surface_radius())
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .size(40.0).rounded(surface_radius()).bg(p.subtle)
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, icon, 20.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).text_size(13.0).text_color(p.muted).text_center())
}

fn pro_toast_banner(ui: kui_ui::Ui&, message: const u8[:], tone_color: kgpui::Hsla) -> kui_ui::El {
    let p = pro_palette();
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .px_pad(14.0)
        .py_pad(10.0)
        .rounded(surface_radius())
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .child(kui_ui::div(ui).size(8.0).rounded_full().bg(tone_color))
        .child(kui_ui::text_el(ui, message).text_size(13.0).font_medium().text_color(p.ink))
}

// Keyed Slide and PhaseClock counterparts of pro_chrome.rs. Keep a reversible
// slide alive during exit, including when the user toggles midway through entry.
fn pro_phase(ui: kui_ui::Ui&, id: u64, show: bool, enter: f32, leave: f32) -> f32 {
    let value: f32 = if show { 1.0 } else { 0.0 };
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(value);
    }
    st.primary_slide.duration(value, if show { enter } else { leave }, rm);
    let f, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    kui_ui::clamp01(f)
}

fn pro_snappy(ui: kui_ui::Ui&, id: u64, on: bool) -> f32 {
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_snappy(0.0);
    }
    st.primary_slide.set(if on { 1.0 } else { 0.0 }, rm);
    let f, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    kui_ui::clamp01(f)
}

fn pro_fold(ui: kui_ui::Ui&, id: u64, amount: f32, estimate: f32, content: kui_ui::El) -> kui_ui::El {
    let measured = ui.bounds_of(id).size.height;
    let h = if measured > 0.0 { measured } else { estimate };
    var wrap = kui_ui::div(ui).w_full().flex_none().flex_col().opacity(amount);
    if amount < 0.998 { wrap = wrap.h(h * amount).overflow_hidden(); }
    wrap.child(content.id_u64(id).flex_none())
}

fn pro_view_transition(ui: kui_ui::Ui&, id: u64, key: i64, content: kui_ui::El) -> kui_ui::El {
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if st.initialized && st.int_val != key { st.clock.restart(rm); }
    st.initialized = true;
    st.int_val = key;
    let elapsed, moving = st.clock.time(0.20, rm);
    if moving { ui.request_animation_frame(); }
    let t = pro_ease(elapsed / 0.20);
    kui_ui::div(ui).relative().w_full().flex_col().top(5.0 * (1.0 - t)).opacity(0.42 + 0.58 * t).child(content)
}

fn pro_spring_f32(ui: kui_ui::Ui&, id: u64, target: f32, seconds: f32 = 0.24, bypass: bool = false) -> f32 {
    let rm = bypass || disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, seconds, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    v
}

fn pro_spring_bar_keyed(
    ui: kui_ui::Ui&,
    id: u64,
    frac: f32,
    fill_color: kgpui::Hsla,
    track_color: kgpui::Hsla,
    height_px: f32 = 6.0,
    radius: f32 = 999.0,
) -> kui_ui::El {
    let f = kui_ui::clamp01(pro_spring_f32(ui, id, kui_ui::clamp01(frac), 0.34));
    kui_ui::div(ui)
        .w_full()
        .h(height_px)
        .rounded(radius)
        .bg(track_color)
        .overflow_hidden()
        .child(kui_ui::div(ui).w_pct(f).h_full().rounded(radius).bg(fill_color))
}

fn pro_step_transition(ui: kui_ui::Ui&, id: u64, step: i64, content: kui_ui::El) -> kui_ui::El {
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if st.initialized && st.int_val != step {
        st.float_val = if step > st.int_val { 1.0 } else { -1.0 };
        st.clock.restart(rm);
    }
    st.initialized = true;
    st.int_val = step;
    let elapsed, moving = st.clock.time(0.22, rm);
    if moving { ui.request_animation_frame(); }
    let t = pro_ease(elapsed / 0.22);
    let dx = st.float_val * 8.0 * (1.0 - t);
    kui_ui::div(ui).relative().w_full().flex_col().left(dx).opacity(0.35 + 0.65 * t).child(content)
}

fn pro_switch_aria(
    ui: kui_ui::Ui&,
    id_str: const u8[:],
    checked: bool,
    aria: const u8[:],
    w_px: f32 = 30.0,
    h_px: f32 = 18.0,
    use_blue: bool = true,
) -> kui_ui::El, bool {
    let p = pro_palette();
    let eid = kui_ui::eid_hash(id_str);
    let clicked = ui.was_clicked(eid);
    let next_val = if clicked { !checked } else { checked };
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(if next_val { 1.0 } else { 0.0 });
    }
    st.primary_slide.duration(if next_val { 1.0 } else { 0.0 }, 0.16, rm);
    let f, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    let on_bg = if use_blue { p.blue } else { p.primary };
    let track_bg = pro_mix_color(p.line_strong, on_bg, f);
    let knob = max(10.0, h_px - 4.0);
    let travel = max(0.0, w_px - knob - 4.0);
    let knob_col = if use_blue { kgpui::white() } else if p.dark && next_val { kui_ui::rgb(0x111113) } else { kgpui::white() };
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Switch)
        .aria_label(aria)
        .checked(next_val)
        .tab_index(0)
        .relative()
        .w(w_px)
        .h(h_px)
        .rounded_full()
        .bg(track_bg)
        .flex_none()
        .focus_ring(p.focus)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(2.0)
                .left(2.0 + travel * f)
                .size(knob)
                .rounded_full()
                .bg(knob_col)
                .shadow_sm()
        );
    return el, next_val;
}

// Match ProSwapLabel's 180ms glide. Only the incoming label participates in layout.
fn pro_swap_label(ui: kui_ui::Ui&, id: u64, text: const u8[:], size: f32, color: kgpui::Hsla, medium: bool = false) -> kui_ui::El {
    let old = ui.read_text_state(id, text);
    let previous = kui_ui::eid_child(id, "previous");
    let rm = disabled_motion() || ui.reduced_motion;
    if old != text {
        ui.write_text_state(previous, old);
        ui.write_text_state(id, text);
        ui.state_of(id).clock.restart(rm);
    }
    let age, moving = ui.state_of(id).clock.time(0.18, rm);
    var label = kui_ui::text_el(ui, text).text_size(size).text_color(color).whitespace_nowrap();
    if medium { label = label.font_medium(); }
    if !moving { return label; }
    ui.request_animation_frame();
    let t = age / 0.18;
    let enter = pro_ease(t);
    let leave = kui_ui::clamp01(1.0 - t / 0.65);
    var row = kui_ui::div(ui).relative().flex_row().items_center()
        .child(label.relative().top(2.8 * (1.0 - enter)).opacity(enter));
    if leave > 0.0 {
        var outgoing = kui_ui::text_el(ui, ui.read_text_state(previous, "")).text_size(size).text_color(color).whitespace_nowrap()
            .absolute().left(0.0).top(-2.8 * (1.0 - leave)).opacity(leave);
        if medium { outgoing = outgoing.font_medium(); }
        row = row.child(outgoing);
    }
    row
}

// Keep both edges of each axis in local coordinates. On selection the leading
// edge travels faster, while idle reflow follows the layout without a detour.
fn pro_indicator_axis(ui: kui_ui::Ui&, id: u64, selected: u64, start: f32, end: f32) -> f32, f32 {
    let rm = disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if !st.initialized || rm {
        st.primary_slide.reset(start);
        st.secondary_slide.reset(end);
        st.initialized = true;
    } else {
        let a, _ = st.primary_slide.value(rm);
        let b, _ = st.secondary_slide.value(rm);
        if st.int_val != selected as i64 {
            let forward = start >= a - 0.5;
            st.primary_slide.duration(start, if forward { 0.33 } else { 0.205 }, rm);
            st.secondary_slide.duration(end, if forward { 0.205 } else { 0.33 }, rm);
        } else if abs(st.float_val - start) > 0.5 || abs(st.float_val2 - end) > 0.5 {
            if abs(a - st.float_val) > 0.35 || abs(b - st.float_val2) > 0.35 {
                st.primary_slide.duration(start, 0.25, rm);
                st.secondary_slide.duration(end, 0.25, rm);
            } else {
                st.primary_slide.reset(start);
                st.secondary_slide.reset(end);
            }
        }
    }
    st.int_val = selected as i64;
    st.float_val = start;
    st.float_val2 = end;
    let a, ma = st.primary_slide.value(rm);
    let b, mb = st.secondary_slide.value(rm);
    if ma || mb { ui.request_animation_frame(); }
    return a, max(0.0, b - a);
}

fn pro_pill_indicator(ui: kui_ui::Ui&, surface: u64, selected: u64, radius: f32, fill: kgpui::Hsla, border: kgpui::Hsla, shadow: bool) -> kui_ui::El {
    let parent = ui.bounds_of(surface);
    let rect = ui.bounds_of(selected);
    if parent.size.width < 1.0 || rect.size.height < 1.0 {
        ui.request_animation_frame();
        return kui_ui::div(ui).absolute();
    }
    let dx = rect.origin.x - parent.origin.x;
    let dy = rect.origin.y - parent.origin.y;
    let x, w = pro_indicator_axis(ui, kui_ui::eid_child(surface, "pill-x"), selected, dx, dx + rect.size.width);
    let y, h = pro_indicator_axis(ui, kui_ui::eid_child(surface, "pill-y"), selected, dy, dy + rect.size.height);
    var pill = kui_ui::div(ui).absolute().left(x).top(y).w(w).h(h).rounded(radius).bg(fill).border_1().border_color(border);
    if shadow { pill = pill.shadow_sm(); }
    pill
}

// Sliding bottom underline indicator placed as Child 0 of a `.relative()` tab strip (matches pro_chrome.rs `pro_underline_indicator`).
fn pro_underline_indicator(ui: kui_ui::Ui&, surface: u64, selected: u64, thickness: f32, color: kgpui::Hsla) -> kui_ui::El {
    let parent = ui.bounds_of(surface);
    let rect = ui.bounds_of(selected);
    if parent.size.width < 1.0 || rect.size.width < 1.0 || rect.size.height < 1.0 {
        ui.request_animation_frame();
        return kui_ui::div(ui).absolute();
    }
    let dx = rect.origin.x - parent.origin.x;
    let x, w = pro_indicator_axis(ui, kui_ui::eid_child(surface, "uline-x"), selected, dx, dx + rect.size.width);
    if w <= 0.5 { return kui_ui::div(ui).absolute(); }
    kui_ui::div(ui)
        .absolute()
        .left(x)
        .bottom(0.0)
        .w(w)
        .h(thickness)
        .rounded(thickness * 0.5)
        .bg(color)
}

// ProRollingNumber samples the displayed value before retargeting. Reversing
// billing mid-roll should continue from the current number.
fn pro_rolling_value(ui: kui_ui::Ui&, id: u64, value: f64) -> f64, f32 {
    let rm = disabled_motion() || ui.reduced_motion;
    let state .= ui.state_of(id);
    let goal = value as f32;
    if !state.initialized || rm {
        state.initialized = true;
        state.float_val = goal;
        state.float_val2 = goal;
        state.clock.stop();
        return value, 0.0;
    }
    if abs(state.float_val2 - goal) > 0.000001 {
        let now = pro_ease(state.clock.age(rm) / 0.28);
        state.float_val += (state.float_val2 - state.float_val) * now;
        state.bool_val = goal >= state.float_val2;
        state.float_val2 = goal;
        state.clock.restart(rm);
    }
    let age, active = state.clock.time(0.28, rm);
    if !active { return value, 0.0; }
    ui.request_animation_frame();
    let t = pro_ease(age / 0.28);
    let direction: f32 = if state.bool_val { 1.0 } else { -1.0 };
    let shown: f64 = state.float_val + (value - state.float_val) * t;
    return shown, 2.5 * direction * (1.0 - t);
}

// ProCheckDraw first compresses the disc and then reveals both legs by path length.
fn pro_check_draw(ui: kui_ui::Ui&, id: u64, checked: bool, size: f32, square: bool, accent: kgpui::Hsla) -> kui_ui::El {
    let p = pro_palette();
    let t = pro_phase(ui, id, checked, 0.25, 0.25);
    let side = max(12.0, size);
    let scale = 1.0 - 0.40 * t * (1.0 - t);
    let r = if square { max(3.5, min(6.0, side * 0.28)) } else { side * 0.5 };
    var wrap = kui_ui::div(ui).relative().size(side).flex_none().flex_row().items_center().justify_center()
        .child(kui_ui::div(ui).size(side * scale).rounded(r * scale).bg(accent.opacity(t))
            .border(if t < 0.96 { 1.25 } else { 0.0 }).border_color(pro_mix_color(p.line_strong, accent, t)));
    let drawn = kui_ui::clamp01((t - 0.14) / 0.86);
    if drawn > 0.005 {
        let unit = side / 18.0;
        let pivot = sqrt(2.5*2.5 + 2.3*2.3) as f32;
        let tail = sqrt(4.7*4.7 + 5.0*5.0) as f32;
        let dist = (pivot + tail) * drawn;
        let first = min(1.0, dist / pivot);
        var path = kui_ui::PathBuilder { .. };
        var dl = kui_ui::DrawList { .. };
        path.move_to(kgpui::Point { x: 5.5 * unit, y: 9.3 * unit });
        path.line_to(kgpui::Point { x: (5.5 + 2.5 * first) * unit, y: (9.3 + 2.3 * first) * unit });
        if dist > pivot {
            let second = (dist - pivot) / tail;
            path.line_to(kgpui::Point { x: (8.0 + 4.7 * second) * unit, y: (11.6 - 5.0 * second) * unit });
        }
        let ink = if p.dark { kui_ui::rgb(0x111113) } else { kgpui::white() };
        path.stroke_into(dl, min(2.2, max(1.35, 1.65 * unit)), ink.opacity(min(1.0, 1.35 * t)), false);
        wrap = wrap.child(kui_ui::canvas_el(ui, side, side, dl.vertices).absolute().top(0.0).left(0.0));
    }
    wrap
}

struct ProToastTimer {
    started: f64 = -10.0,
    paused: f64 = 0.0,
    hover_start: f64 = -1.0,
}

fn pro_timed_toast(ui: kui_ui::Ui&, id: u64, timer: ProToastTimer&, message: const u8[:]) -> kui_ui::El {
    let now = kui_ui::now_secs();
    let hover = ui.is_hovered(id);
    if hover && timer.hover_start < 0.0 { timer.hover_start = now; }
    if !hover && timer.hover_start >= 0.0 {
        timer.paused += now - timer.hover_start;
        timer.hover_start = -1.0;
    }
    let age = max(0.0, ((if hover { timer.hover_start } else { now }) - timer.started - timer.paused) as f32);
    if age >= 2.60 { return kui_ui::div(ui).absolute(); }
    if !hover { ui.request_animation_frame(); }
    let p = pro_palette();
    let t = if disabled_motion() || ui.reduced_motion { 1.0 } else if age < 0.22 { pro_ease(age / 0.22) }
        else if age > 2.32 { 1.0 - pro_ease((age - 2.32) / 0.28) } else { 1.0 };
    kui_ui::div(ui).id_u64(id).absolute().bottom(8.0 + 8.0 * t).right(16.0).opacity(t).h(34.0)
        .px_pad(12.0).rounded(8.0).bg(kui_ui::rgb(if p.dark { 0x232327 } else { 0x18181b }))
        .border_1().border_color(if p.dark { p.line_strong } else { kgpui::white().opacity(0.12) })
        .shadow_md().flex_row().items_center().gap(7.0)
        .child(pro_check_draw(ui, kui_ui::eid_child(id, "check"), true, 15.0, false, p.green))
        .child(pro_swap_label(ui, kui_ui::eid_child(id, "message"), message, 12.5, kgpui::white(), true))
}

// Keep Latin words together while allowing a line break between CJK glyphs.
// Each codepoint samples the same 1.65s moving highlight as ProShimmerText.
fn pro_shimmer_text(ui: kui_ui::Ui&, key: u64, text: const u8[:], ink: kgpui::Hsla, accent: kgpui::Hsla, size: f32, height: f32) -> kui_ui::El {
    if ui.reduced_motion || disabled_motion() {
        return kui_ui::text_el(ui,text).text_size(size).line_height(height).font_medium().text_color(ink);
    }
    let state .= ui.state_of(key);
    if !state.initialized { state.initialized = true; state.clock.restart(false); }
    ui.request_animation_frame();
    let cycles = state.clock.age(false)/1.65;
    let center = -0.25+(cycles-floor(cycles))*1.50;
    var count = 0;
    for ch in text { if (ch & 192) != 128 { count += 1; } }
    var row = kui_ui::div(ui).flex_row().flex_wrap().items_center().min_w_0();
    var pos = 0;
    var idx = 0;
    while pos < text.len {
        let ch,next = kui_ui::utf8_next(text,pos);
        if ch == ' ' {
            row = row.child(kui_ui::div(ui).w(size*0.27).h(size).flex_none());
            pos = next;
            idx += 1;
            continue;
        }
        var word = kui_ui::div(ui).flex_row().items_center().flex_none();
        while pos < text.len {
            let cp,end = kui_ui::utf8_next(text,pos);
            if cp == ' ' || (cp > 0x2e7f && ch <= 0x2e7f) { break; }
            let f = kui_ui::clamp01(1.0-abs((idx*1.0/max(1,count)-center)/0.22));
            let color = pro_mix_color(ink,accent,f*f*(3.0-2.0*f));
            word = word.child(kui_ui::text_el(ui,text[pos..end]).text_size(size).line_height(height).font_medium().text_color(color));
            pos = end;
            idx += 1;
            if cp > 0x2e7f { break; }
        }
        row = row.child(word);
    }
    row
}

fn pro_connector_pulse(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, pulse: f32, color: kgpui::Hsla, radius: f32, stroke: f32) {
    let p = pro_palette();
    var path = kui_ui::PathBuilder { .. };
    let xm = (y0+y1)*0.5;
    let dx = x1-x0;
    let dy = y1-y0;
    let r = min(radius,min(abs(dx),abs(dy))*0.5);
    path.move_to(kui_ui::point(x0,y0));
    if r < 1.0 {
        for j in 1..41 { path.line_to(kui_ui::point(x0+dx*j/40.0,y0+dy*j/40.0)); }
    } else {
        let sx = if dx >= 0.0 { r } else { -r };
        let sy = if dy >= 0.0 { r } else { -r };
        path.line_to(kui_ui::point(x0,xm-sy));
        for j in 1..9 {
            let t = j/8.0;
            path.line_to(kui_ui::point(x0+sx*t*t,xm-sy*(1.0-t)*(1.0-t)));
        }
        for j in 1..11 { path.line_to(kui_ui::point(x0+sx+(dx-2.0*sx)*j/10.0,xm)); }
        for j in 1..9 {
            let t = j/8.0;
            path.line_to(kui_ui::point(x1-sx*(1.0-t)*(1.0-t),xm+sy*t*t));
        }
        path.line_to(kui_ui::point(x1,y1));
    }
    path.stroke_into(dl,stroke,color,false);
    if pulse < 0.0 { return; }
    let n = path.pts.len-1;
    let head = pulse*n;
    let span = max(3.0,n*0.24);
    var seg = kui_ui::PathBuilder { .. };
    for j in 0..n {
        let amount = max(0.0,1.0-abs(j+0.5-head)/span);
        if amount <= 0.0 { continue; }
        let alpha = (amount*amount) as f32;
        seg.reset();
        seg.move_to(path.pts[j]);
        seg.line_to(path.pts[j+1]);
        seg.stroke_into(dl,stroke+0.6*alpha,p.blue.opacity(alpha),false);
    }
}

