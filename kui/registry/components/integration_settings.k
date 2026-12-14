// IntegrationSettings — Connected SaaS integration settings card with API key masking,
// live domain validation, searchable timezone popover, and animated Discard / Save changes footer.
// Source-to-source pure-K port of KUI registry/src/components/integration_settings.rs.

namespace kui_integration_settings;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let SHOPIFY_BAG_SVG: const u8[:] = "<path d=\"M9.1 7.2V6.3C9.1 4.65 10.4 3.3 12.0 3.3C13.6 3.3 14.9 4.65 14.9 6.3V7.2\" stroke=\"#95BF47\" stroke-width=\"1.85\" stroke-linecap=\"round\" fill=\"none\"/><path d=\"M5.6 7.2L16.3 6.3L18.4 20.1L4.4 18.9L5.6 7.2Z\" fill=\"#95BF47\"/><path d=\"M16.3 6.3L19.6 7.4L18.4 20.1L16.3 6.3Z\" fill=\"#5E8E3E\"/><path d=\"M12.9 10.6C12.3 10.1 11.4 9.9 10.6 10.2C9.7 10.5 9.3 11.3 9.6 12.0C9.9 12.7 10.9 12.9 11.8 13.3C12.8 13.7 13.1 14.6 12.7 15.5C12.2 16.4 10.9 16.8 9.6 16.2C9.1 16.0 8.7 15.6 8.4 15.2\" stroke=\"#FFFFFF\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

let DEFAULT_TZ_COUNT: i64 = 9;

fn default_time_zone(idx: i64) -> const u8[:] {
    match idx {
        0 => "(GMT +00:00) UTC",
        1 => "(GMT +00:00) London",
        2 => "(GMT +01:00) Berlin",
        3 => "(GMT -05:00) New York",
        4 => "(GMT -08:00) San Francisco",
        5 => "(GMT +08:00) Shanghai",
        6 => "(GMT +08:00) Singapore",
        7 => "(GMT +09:00) Tokyo",
        _ => "(GMT +10:00) Sydney",
    }
}

fn buf_set(dst: u8[..128]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 128);
    for i in 0..n { dst.push(src[i]); }
}

fn buf_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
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

fn is_ascii_alpha(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

fn is_ascii_alnum(c: u8) -> bool {
    is_ascii_alpha(c) || (c >= '0' && c <= '9')
}

/// Validate a bare host/domain or path (`"lumen-studio.com"`, `"api.kense.dev/v1"`).
fn is_valid_site_address(raw: const u8[:]) -> bool {
    var s: i64 = 0;
    var e: i64 = raw.len;
    while s < e && (raw[s] == ' ' || raw[s] == '\t' || raw[s] == '\n') { s += 1; }
    while e > s && (raw[e - 1] == ' ' || raw[e - 1] == '\t' || raw[e - 1] == '\n') { e -= 1; }
    if e - s >= 8 && buf_eq(raw[s..(s + 8)], "https://") { s += 8; }
    else if e - s >= 7 && buf_eq(raw[s..(s + 7)], "http://") { s += 7; }
    while e > s && raw[e - 1] == '/' { e -= 1; }
    if s >= e { return false; }

    // Reject spaces anywhere and isolate host before first '/'
    var host_end = e;
    for i in s..e {
        if raw[i] == ' ' { return false; }
        if raw[i] == '/' && host_end == e { host_end = i; }
    }
    let hlen = host_end - s;
    if hlen < 4 { return false; }
    if raw[s] == '.' || raw[host_end - 1] == '.' { return false; }

    var label_count: i64 = 0;
    var lbl_start = s;
    var last_lbl_start = s;
    var last_lbl_end = s;
    var i = s;
    while i <= host_end {
        if i == host_end || raw[i] == '.' {
            let ll = i - lbl_start;
            if ll == 0 { return false; }
            if raw[lbl_start] == '-' || raw[i - 1] == '-' { return false; }
            for k in lbl_start..i {
                if !is_ascii_alnum(raw[k]) && raw[k] != '-' { return false; }
            }
            label_count += 1;
            last_lbl_start = lbl_start;
            last_lbl_end = i;
            lbl_start = i + 1;
        }
        i += 1;
    }
    if label_count < 2 { return false; }
    let tld_len = last_lbl_end - last_lbl_start;
    if tld_len < 2 { return false; }
    for k in last_lbl_start..last_lbl_end {
        if !is_ascii_alpha(raw[k]) { return false; }
    }
    true
}

/// Editable values managed inside `IntegrationSettings`.
struct IntegrationValues {
    enabled: bool = true,
    api_key: u8[..128] = [],
    site_url: u8[..128] = [],
    time_zone: u8[..128] = [],
}

fn integration_values_default(v: IntegrationValues&) {
    v.enabled = true;
    buf_set(v.api_key, "sk_demo_9f8a4c2d1e7b6035a9c4e210");
    buf_set(v.site_url, "lumen-studio.com");
    buf_set(v.time_zone, "(GMT +01:00) Berlin");
}

fn integration_values_copy(dst: IntegrationValues&, src: const IntegrationValues&) {
    dst.enabled = src.enabled;
    buf_set(dst.api_key, src.api_key);
    buf_set(dst.site_url, src.site_url);
    buf_set(dst.time_zone, src.time_zone);
}

fn integration_values_eq(a: const IntegrationValues&, b: const IntegrationValues&) -> bool {
    a.enabled == b.enabled
        && buf_eq(a.api_key, b.api_key)
        && buf_eq(a.site_url, b.site_url)
        && buf_eq(a.time_zone, b.time_zone)
}

/// Typed events emitted by `IntegrationSettings`.
enum IntegrationSettingsEvent {
    None,
    Toggled,
    KeyGenerated,
    KeyCopied,
    Saved,
    Discarded,
}

struct IntegrationSettings {
    initialized: bool = false,
    id_str: u8[..128] = [],
    provider: u8[..128] = [],
    name: u8[..128] = [],
    name_zh: u8[..128] = [],
    has_count: bool = true,
    count: i64 = 128,
    meta: u8[..128] = [],
    meta_zh: u8[..128] = [],
    site_hint: u8[..128] = [],
    site_hint_zh: u8[..128] = [],
    saved: IntegrationValues = IntegrationValues { .. },
    draft: IntegrationValues = IntegrationValues { .. },
    key_revealed: bool = false,
    key_just_generated: bool = false,
    copied_at: f64 = -10.0,
    regenerated_at: f64 = -10.0,
    gen_seq: u32 = 1,
    tz_open: bool = false,
    key_editor: kui::Editor = kui::Editor { .. },
    url_editor: kui::Editor = kui::Editor { .. },
    tz_search_editor: kui::Editor = kui::Editor { .. },
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..128] = [],
    toast_at: f64 = -10.0,
    last_event: IntegrationSettingsEvent = IntegrationSettingsEvent.None,
}

fn init_integration_settings(st: IntegrationSettings&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    buf_set(st.id_str, id);
    buf_set(st.provider, "shopify");
    buf_set(st.name, "Shopify store");
    buf_set(st.name_zh, "Shopify 店铺同步");
    st.has_count = true;
    st.count = 128;
    buf_set(st.meta, "Connected on March 4, 2026 at 09:12");
    buf_set(st.meta_zh, "已于 2026年3月4日 09:12 连接");
    buf_set(st.site_hint, "Your store's primary domain from Settings › Domains");
    buf_set(st.site_hint_zh, "请填写设置 › 域名管理中的主站点域名");
    integration_values_default(st.saved);
    integration_values_default(st.draft);
    st.key_revealed = false;
    st.key_just_generated = false;
    st.copied_at = -10.0;
    st.regenerated_at = -10.0;
    st.gen_seq = 1;
    st.tz_open = false;
    st.key_editor = kui::editor_new(str(id, "-key-ed"), kui::InputMode.Password, "sk_live_...");
    st.key_editor.set_text(st.draft.api_key);
    st.url_editor = kui::editor_new(str(id, "-url-ed"), kui::InputMode.Single, "example.com");
    st.url_editor.set_text(st.draft.site_url);
    st.tz_search_editor = kui::editor_new(str(id, "-tz-search-ed"), kui::InputMode.Search, "Filter time zones");
    st.loading = false;
    st.empty = false;
    st.toast_msg.resize(0);
    st.toast_at = -10.0;
    st.last_event = IntegrationSettingsEvent.None;
}

fn generate_next_key(seq: u32) -> u8[..128] {
    let hex_chars: const u8[:] = "0123456789abcdef";
    var out: u8[..128] = [];
    let prefix: const u8[:] = "sk_live_";
    for i in 0..prefix.len { out.push(prefix[i]); }
    var state: u64 = ((seq as u64) * 0x9e3779b97f4a7c15) ^ 0x4b1d7f2a9c63e801;
    for _ in 0..24 {
        state = state * 6364136223846793005 + 1442695040888963407;
        let nib = ((state >> 28) & 15) as i64;
        out.push(hex_chars[nib]);
    }
    out
}

fn render_inline_editor(
    ed: kui::Editor&,
    ui: kui_ui::Ui&,
    text_size: f32,
    ink: kgpui::Hsla,
    placeholder_c: kgpui::Hsla,
    mono: bool,
    force_mask: bool,
) -> kui_ui::El, kui::EditEvent {
    let ev = ed.handle_input(ui);
    let focused = ui.is_focused(ed.id);
    if ui.was_clicked(ed.id) {
        ui.set_focus(ed.id);
    }
    var disp: u8[..128] = [];
    var col = ink;
    if ed.value.len == 0 {
        buf_set(disp, ed.placeholder);
        col = placeholder_c;
    } else if force_mask || ed.masked {
        let dots = min(ed.value.len, 28);
        for _ in 0..dots {
            disp.push(0xE2);
            disp.push(0x80);
            disp.push(0xA2);
        }
    } else {
        buf_set(disp, ed.value);
    }
    var txt = kui_ui::text_el(ui, disp)
        .text_size(text_size)
        .text_color(col)
        .whitespace_nowrap();
    if mono { txt = txt.font_mono(); }

    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(22.0)
        .flex_row()
        .items_center()
        .overflow_hidden()
        .cursor_text()
        .child(txt);
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(ink));
    }
    return box, ev;
}

fn render_check_mark(ui: kui_ui::Ui&, size_px: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui::pro_icon(ui, kui::ProIcon.Check, size_px, color)
}

fn render(st: IntegrationSettings&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_integration_settings(st, "integration-settings");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 540.0;
    let base = kui_ui::eid_hash(st.id_str);
    let pad_x: f32 = if narrow { 12.0 } else { 16.0 };

    if ui.key_pressed_named("Escape") && st.tz_open {
        st.tz_open = false;
    }

    if st.loading {
        return kui_ui::div(ui)
            .w_full()
            .max_w(560.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .p(16.0)
            .flex_col()
            .gap(14.0)
            .child(kui::pro_skeleton_bar(ui, 220.0, 22.0))
            .child(kui::pro_skeleton_bar(ui, 440.0, 34.0))
            .child(kui::pro_skeleton_bar(ui, 440.0, 34.0))
            .child(kui::pro_skeleton_bar(ui, 300.0, 34.0));
    }

    if st.empty {
        let restore_btn, restore_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-empty-restore"),
            kui::tr(ui, "Connect integration", "连接集成服务"),
            kui::ProBtnStyle.Primary,
            30.0,
        );
        if restore_hit { st.empty = false; }
        return kui_ui::div(ui)
            .w_full()
            .max_w(560.0)
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Link,
                kui::tr(ui, "No integration connected", "尚未连接任何集成"),
                kui::tr(ui, "Connect a store or workspace to configure API keys and webhooks.", "连接外部店铺或工作区以配置 API 密钥与同步设置。"),
            ))
            .child(restore_btn);
    }

    // Master switch (pro_switch toggles st.draft.enabled internally on click!)
    let sw_el, sw_hit = kui::pro_switch(ui, str(st.id_str, "-master-sw"), st.draft.enabled, "");
    if sw_hit {
        if !st.draft.enabled { st.tz_open = false; }
        st.last_event = IntegrationSettingsEvent.Toggled;
    }

    // Header brand tile
    let is_shopify = buf_eq(st.provider, "shopify");
    let brand_tile = if is_shopify {
        kui_ui::div(ui)
            .size(34.0)
            .flex_none()
            .rounded(8.0)
            .bg(p.logo_tile)
            .border_1()
            .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) })
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, SHOPIFY_BAG_SVG, 22.0, 24.0, kgpui::white()))
    } else {
        kui::pro_app_tile(ui, st.provider, 34.0)
    };

    let title_str = if en { st.name } else { st.name_zh };
    let meta_str = if st.draft.enabled {
        if en { st.meta } else { st.meta_zh }
    } else {
        kui::tr(ui, "Sync paused — webhooks and scheduled imports are stopped", "同步已暂停 — Webhook 与定时导入已挂起")
    };

    var title_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(7.0)
        .min_w(0.0)
        .child(kui_ui::text_el(ui, title_str).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap());
    if st.has_count {
        title_row = title_row.child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .flex_none()
                .rounded(999.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, str(st.count)).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }

    let header = kui_ui::div(ui)
        .w_full()
        .px_pad(pad_x)
        .py_pad(14.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(11.0)
                .child(brand_tile)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(title_row)
                        .child(kui_ui::text_el(ui, meta_str).text_size(12.0).text_color(if st.draft.enabled { p.muted } else { p.amber_ink }))
                )
        )
        .child(sw_el);

    // Collapsible configuration body when enabled
    let url_valid = is_valid_site_address(st.draft.site_url);
    let recently_copied = (now - st.copied_at) < 1.8;
    let recently_regen = (now - st.regenerated_at) < 1.8;
    if recently_copied || recently_regen || (now - st.toast_at) < 2.2 {
        ui.request_animation_frame();
    }

    var body_el = kui_ui::div(ui).w_full();
    if st.draft.enabled {
        // 1) API key field
        st.key_editor.masked = !st.key_revealed;
        let key_ed_el, key_ev = render_inline_editor(
            st.key_editor,
            ui,
            12.5,
            p.ink,
            p.faint,
            true,
            !st.key_revealed,
        );
        if key_ev == kui::EditEvent.Changed {
            buf_set(st.draft.api_key, st.key_editor.text_value());
            st.key_just_generated = false;
        }

        let reveal_btn, reveal_hit = kui::pro_icon_btn(
            ui,
            str(st.id_str, "-key-reveal"),
            kui::ProIcon.Eye,
            if st.key_revealed { kui::tr(ui, "Hide API key", "隐藏 API 密钥") } else { kui::tr(ui, "Reveal API key", "显示 API 密钥") },
            26.0,
            st.key_revealed,
        );
        if reveal_hit { st.key_revealed = !st.key_revealed; }

        let copy_id = kui_ui::eid_index(base, 11);
        if ui.was_clicked(copy_id) {
            kui::clipboard_write(ui, st.draft.api_key);
            st.copied_at = now;
            buf_set(st.toast_msg, kui::tr(ui, "API key copied to clipboard", "API 密钥已复制"));
            st.toast_at = now;
            st.last_event = IntegrationSettingsEvent.KeyCopied;
        }
        let copy_lbl = if recently_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") };
        let copy_btn = kui_ui::div(ui)
            .id_u64(copy_id)
            .role(kgpui::Role.Button)
            .aria_label(copy_lbl)
            .tab_index(0)
            .h(32.0)
            .px_pad(10.0)
            .flex_none()
            .rounded(7.0)
            .bg(if recently_copied { p.green_soft } else { p.card })
            .hover_bg(if recently_copied { p.green_soft } else { p.hover })
            .border_1()
            .border_color(if recently_copied { p.green.opacity(0.40) } else { p.line_strong })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(if recently_copied { render_check_mark(ui, 13.0, p.green) } else { kui::pro_icon(ui, kui::ProIcon.Copy, 13.0, p.muted) })
            .child(kui_ui::text_el(ui, copy_lbl).text_size(12.0).font_medium().text_color(if recently_copied { p.green_ink } else { p.ink }).whitespace_nowrap());

        let regen_id = kui_ui::eid_index(base, 12);
        if ui.was_clicked(regen_id) {
            st.gen_seq += 1;
            let nk = generate_next_key(st.gen_seq);
            buf_set(st.draft.api_key, nk);
            st.key_editor.set_text(nk);
            st.key_revealed = true;
            st.key_just_generated = true;
            st.regenerated_at = now;
            buf_set(st.toast_msg, kui::tr(ui, "New API key generated", "已生成新的 API 密钥"));
            st.toast_at = now;
            st.last_event = IntegrationSettingsEvent.KeyGenerated;
        }
        let regen_lbl = if recently_regen { kui::tr(ui, "Regenerated", "已重新生成") } else { kui::tr(ui, "Regenerate", "重新生成") };
        let regen_btn = kui_ui::div(ui)
            .id_u64(regen_id)
            .role(kgpui::Role.Button)
            .aria_label(regen_lbl)
            .tab_index(0)
            .h(32.0)
            .px_pad(10.0)
            .flex_none()
            .rounded(7.0)
            .bg(p.card)
            .hover_bg(p.hover)
            .border_1()
            .border_color(p.line_strong)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.0, p.muted))
            .child(kui_ui::text_el(ui, regen_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

        var key_field = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "API key", "API 访问密钥")).text_size(12.0).font_medium().text_color(p.text))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .h(34.0)
                            .pl(10.0)
                            .pr(4.0)
                            .rounded(7.0)
                            .bg(if p.dark { p.subtle } else { p.card })
                            .border_1()
                            .border_color(if st.key_just_generated { p.green.opacity(0.45) } else { p.line_strong })
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.KeyLock, 13.5, p.muted))
                            .child(key_ed_el)
                            .child(reveal_btn)
                    )
                    .child(copy_btn)
                    .child(regen_btn)
            );
        if st.key_just_generated {
            key_field = key_field.child(
                kui_ui::text_el(
                    ui,
                    kui::tr(ui, "New key generated — copy it now and save changes to activate.", "已生成新密钥——请立即复制并点击下方保存以生效。"),
                )
                .text_size(11.5)
                .text_color(p.green_ink)
            );
        }

        // 2) Site address field
        let url_ed_el, url_ev = render_inline_editor(
            st.url_editor,
            ui,
            13.0,
            p.ink,
            p.faint,
            false,
            false,
        );
        if url_ev == kui::EditEvent.Changed {
            buf_set(st.draft.site_url, st.url_editor.text_value());
        }
        let url_badge = if url_valid {
            kui::pro_badge(ui, kui::tr(ui, "Verified format", "域名格式有效"), kui::ProTone.Green, true)
        } else {
            kui::pro_badge(ui, kui::tr(ui, "Invalid domain", "无效域名"), kui::ProTone.Red, true)
        };
        let url_hint = if url_valid {
            if en { st.site_hint } else { st.site_hint_zh }
        } else {
            kui::tr(ui, "Enter a valid domain such as lumen-studio.com", "请输入有效的域名，例如 lumen-studio.com")
        };
        let url_field = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Site address", "站点域名地址")).text_size(12.0).font_medium().text_color(p.text))
                    .child(url_badge)
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(34.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(if !url_valid { p.red_soft } else if p.dark { p.subtle } else { p.card })
                    .border_1()
                    .border_color(if !url_valid { p.red.opacity(0.55) } else { p.line_strong })
                    .flex_row()
                    .items_center()
                    .gap(3.0)
                    .child(kui_ui::text_el(ui, "https://").text_size(12.5).text_color(p.muted).flex_none().whitespace_nowrap())
                    .child(url_ed_el)
            )
            .child(kui_ui::text_el(ui, url_hint).text_size(11.5).text_color(if url_valid { p.muted } else { p.red_ink }));

        // 3) Time zone searchable popover field
        let tz_trig_id = kui_ui::eid_index(base, 20);
        if ui.was_clicked(tz_trig_id) {
            st.tz_open = !st.tz_open;
            if st.tz_open {
                st.tz_search_editor.set_text("");
                ui.set_focus(st.tz_search_editor.id);
            }
        }
        var tz_field = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Time zone", "同步时区")).text_size(12.0).font_medium().text_color(p.text))
            .child(
                kui_ui::div(ui)
                    .id_u64(tz_trig_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Select time zone", "选择同步时区"))
                    .tab_index(0)
                    .w_full()
                    .h(34.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(if p.dark { p.subtle } else { p.card })
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(if st.tz_open { p.focus } else { p.line_strong })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .items_center()
                            .gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.5, p.muted))
                            .child(kui_ui::text_el(ui, st.draft.time_zone).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    )
                    .child(kui::pro_icon(ui, if st.tz_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.5, p.muted))
            );

        if st.tz_open {
            let tz_ed_el, tz_ev = render_inline_editor(
                st.tz_search_editor,
                ui,
                12.0,
                p.ink,
                p.faint,
                false,
                false,
            );
            if tz_ev == kui::EditEvent.Cancelled { st.tz_open = false; }
            let query = st.tz_search_editor.text_value();
            var tz_list = kui_ui::div(ui)
                .w_full()
                .mt(4.0)
                .p(6.0)
                .rounded(8.0)
                .bg(p.panel)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(3.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(30.0)
                        .px_pad(8.0)
                        .mb(3.0)
                        .rounded(6.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Search, 12.5, p.muted))
                        .child(tz_ed_el)
                );

            var matched: i64 = 0;
            for i in 0..DEFAULT_TZ_COUNT {
                let tz = default_time_zone(i);
                if contains_ci(tz, query) {
                    matched += 1;
                    let is_sel = buf_eq(st.draft.time_zone, tz);
                    let row_id = kui_ui::eid_index(base, 40 + i);
                    if ui.was_clicked(row_id) {
                        buf_set(st.draft.time_zone, tz);
                        st.tz_open = false;
                    }
                    var row = kui_ui::div(ui)
                        .id_u64(row_id)
                        .role(kgpui::Role.Button)
                        .aria_label(tz)
                        .tab_index(0)
                        .w_full()
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .bg(if is_sel { p.select } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, tz).text_size(12.5).text_color(if is_sel { p.strong } else { p.text }).whitespace_nowrap());
                    if is_sel {
                        row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue));
                    }
                    tz_list = tz_list.child(row);
                }
            }
            if matched == 0 {
                tz_list = tz_list.child(
                    kui_ui::div(ui)
                        .w_full()
                        .py_pad(10.0)
                        .flex_row()
                        .justify_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "No matching time zones", "无匹配的时区")).text_size(12.0).text_color(p.muted))
                );
            }
            tz_field = tz_field.child(tz_list);
        }

        body_el = kui_ui::div(ui)
            .w_full()
            .px_pad(pad_x)
            .py_pad(14.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(14.0)
            .child(key_field)
            .child(url_field)
            .child(tz_field);
    }

    // Dirty footer bar
    let dirty = !integration_values_eq(st.draft, st.saved);
    let can_save = !st.draft.enabled || url_valid;

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .child(header)
        .child(body_el);

    if dirty {
        let dirty_note = if !can_save && st.draft.enabled {
            kui::tr(ui, "Fix invalid site address to save", "请先修正站点域名后再保存")
        } else {
            kui::tr(ui, "Unsaved changes", "有未保存的更改")
        };
        let note_col = if !can_save && st.draft.enabled { p.red_ink } else { p.text };

        let disc_btn, disc_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-dirty-discard"),
            kui::tr(ui, "Discard", "放弃"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if disc_hit {
            integration_values_copy(st.draft, st.saved);
            st.key_editor.set_text(st.draft.api_key);
            st.url_editor.set_text(st.draft.site_url);
            st.key_just_generated = false;
            st.tz_open = false;
            st.last_event = IntegrationSettingsEvent.Discarded;
        }

        var save_el = kui_ui::div(ui);
        if can_save {
            let sb, sh = kui::pro_btn(
                ui,
                str(st.id_str, "-dirty-save"),
                kui::tr(ui, "Save changes", "保存更改"),
                kui::ProBtnStyle.Primary,
                28.0,
            );
            if sh {
                integration_values_copy(st.saved, st.draft);
                st.key_just_generated = false;
                st.tz_open = false;
                buf_set(st.toast_msg, kui::tr(ui, "Integration settings saved", "集成设置已保存"));
                st.toast_at = now;
                st.last_event = IntegrationSettingsEvent.Saved;
            }
            save_el = sb;
        } else {
            save_el = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 99))
                .h(28.0)
                .px_pad(12.0)
                .rounded(7.0)
                .bg(p.primary)
                .opacity(0.40)
                .flex_none()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Save changes", "保存更改")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());
        }

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .h(48.0)
                .px_pad(pad_x)
                .border_t_1()
                .border_color(p.line)
                .bg(p.subtle)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(kui_ui::text_el(ui, dirty_note).text_size(12.5).text_color(note_col).flex_1().min_w(0.0))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(disc_btn)
                        .child(save_el)
                )
        );
    }

    var root_box = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(8.0)
        .child(card);

    if st.toast_msg.len > 0 && (now - st.toast_at) < 2.2 {
        root_box = root_box.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(kui::pro_toast_banner(ui, st.toast_msg, p.green))
        );
    }
    root_box
}

var preview_states: IntegrationSettings[24] = [IntegrationSettings { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:integration_settings:session") {
        g_demo = IntegrationSettings { .. };
    }
    init_integration_settings(g_demo, "story-integration-settings");
    render(g_demo, ui)
}
