// CookieConsent — Host-managed privacy consent banner, reopenable preferences panel, and browser preview.
// Source-to-source pure-K port of KUI registry/src/components/cookie_consent.rs & extra_story/inputs.rs.

namespace kui_cookie_consent;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import components.switch;

struct ConsentCategory {
    id: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    required: bool = false,
    default_enabled: bool = false,
}

fn category(
    id: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    required: bool = false,
    default_enabled: bool = false,
) -> ConsentCategory {
    ConsentCategory {
        id: id,
        label: label,
        description: description,
        required: required,
        default_enabled: default_enabled,
    }
}

enum ConsentPanel {
    Banner,
    Preferences,
    Closed,
}

struct CookieConsent {
    id_str: const u8[:],
    panel: ConsentPanel = ConsentPanel.Banner,
    decided: bool = false,
    analytics: bool = false,
    personalization: bool = false,
    saved_analytics: bool = false,
    saved_personalization: bool = false,
}

fn new(id: const u8[:] = "cookie-consent") -> CookieConsent {
    CookieConsent {
        id_str: id,
        panel: ConsentPanel.Banner,
        decided: false,
        analytics: false,
        personalization: false,
        saved_analytics: false,
        saved_personalization: false,
    }
}

fn reset(c: CookieConsent&) {
    c.panel = ConsentPanel.Banner;
    c.decided = false;
    c.analytics = false;
    c.personalization = false;
    c.saved_analytics = false;
    c.saved_personalization = false;
}

fn consent_button(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    primary: bool,
    outlined: bool,
    p: kui::Paint,
    r: f32,
) -> kui_ui::El {
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .flex_none().h(36.0).px_pad(12.0).rounded(r)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus);

    if primary {
        btn = btn.bg(p.bright).hover_bg(kui::primary_hover(p, 0.12));
    } else if outlined {
        btn = btn.bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line);
    } else {
        btn = btn.hover_bg(p.hover);
    }

    btn.child(
        kui_ui::text_el(ui, label)
            .text_size(13.0).font_medium()
            .text_color(if primary { p.inverse } else { p.ink })
            .whitespace_nowrap()
    )
}

fn render(c: CookieConsent&, ui: kui_ui::Ui&, categories: const ConsentCategory[:]) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(c.id_str);
    let btn_primary = kui_ui::eid_child(base, "primary");
    let btn_reject = kui_ui::eid_child(base, "reject");
    let btn_accept_all = kui_ui::eid_child(base, "accept-all");
    let btn_settings = kui_ui::eid_child(base, "settings");
    let btn_close = kui_ui::eid_child(base, "close");
    let btn_reopen = kui_ui::eid_child(base, "reopen");

    var changed = false;
    var reveal_reset = false;

    if c.panel == ConsentPanel.Closed {
        if ui.was_clicked(btn_reopen) {
            c.panel = ConsentPanel.Preferences;
            reveal_reset = true;
        }
    } else if c.panel == ConsentPanel.Banner {
        if ui.was_clicked(btn_primary) {
            c.analytics = true;
            c.personalization = true;
            c.saved_analytics = true;
            c.saved_personalization = true;
            c.decided = true;
            c.panel = ConsentPanel.Closed;
            changed = true;
        } else if ui.was_clicked(btn_reject) {
            c.analytics = false;
            c.personalization = false;
            c.saved_analytics = false;
            c.saved_personalization = false;
            c.decided = true;
            c.panel = ConsentPanel.Closed;
            changed = true;
        } else if ui.was_clicked(btn_settings) {
            c.panel = ConsentPanel.Preferences;
            reveal_reset = true;
        }
    } else {
        if ui.was_clicked(btn_close) {
            if c.decided {
                c.analytics = c.saved_analytics;
                c.personalization = c.saved_personalization;
                c.panel = ConsentPanel.Closed;
            } else {
                c.analytics = false;
                c.personalization = false;
                c.panel = ConsentPanel.Banner;
            }
        } else if ui.was_clicked(btn_primary) {
            c.saved_analytics = c.analytics;
            c.saved_personalization = c.personalization;
            c.decided = true;
            c.panel = ConsentPanel.Closed;
            changed = true;
        } else if ui.was_clicked(btn_reject) {
            c.analytics = false;
            c.personalization = false;
            c.saved_analytics = false;
            c.saved_personalization = false;
            c.decided = true;
            c.panel = ConsentPanel.Closed;
            changed = true;
        } else if ui.was_clicked(btn_accept_all) {
            c.analytics = true;
            c.personalization = true;
            c.saved_analytics = true;
            c.saved_personalization = true;
            c.decided = true;
            c.panel = ConsentPanel.Closed;
            changed = true;
        }
    }

    let is_prefs = c.panel == ConsentPanel.Preferences;
    let is_closed = c.panel == ConsentPanel.Closed;

    var shape_t: f32 = if is_prefs { 1.0 } else { 0.0 };
    var fold_t: f32 = if is_closed { 0.0 } else { 1.0 };
    var reveal_t: f32 = 1.0;
    var anim = false;

    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(shape_t);
            st.secondary_slide.reset(fold_t);
            st.hover_slide.reset(1.0);
        }
        if reveal_reset {
            st.hover_slide.reset(0.05);
        }
        st.primary_slide.duration(if is_prefs { 1.0 } else { 0.0 }, 0.44, rm);
        st.secondary_slide.duration(if is_closed { 0.0 } else { 1.0 }, 0.38, rm);
        st.hover_slide.duration(1.0, 0.22, rm);
        let sv, sa = st.primary_slide.value(rm);
        let fv, fa = st.secondary_slide.value(rm);
        let rv, ra = st.hover_slide.value(rm);
        shape_t = kui_ui::clamp01(sv);
        fold_t = kui_ui::clamp01(fv);
        reveal_t = kui_ui::clamp01(rv);
        if sa || fa || ra { anim = true; }
    }
    if anim && !rm { ui.request_animation_frame(); }

    if is_closed {
        let reopen_lbl = kui::tr(ui, "Cookie settings", "Cookie 设置");
        let reopen_btn = kui_ui::div(ui)
            .id_u64(btn_reopen)
            .role(kgpui::Role.Button)
            .aria_label(reopen_lbl)
            .tab_index(0)
            .size(44.0).rounded(22.0)
            .bg(p.panel).hover_bg(p.hover)
            .border_1().border_color(p.line)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Settings, 18.0, p.ink));
        return kui_ui::div(ui).id_u64(base).flex_none().child(reopen_btn), changed;
    }

    let heading: const u8[:] = if is_prefs {
        kui::tr(ui, "Cookie preferences", "Cookie 偏好设置")
    } else {
        kui::tr(ui, "Your privacy", "隐私设置")
    };
    let body = kui::tr(
        ui,
        "Choose how optional cookies are used. Essential cookies are always enabled.",
        "请选择可选 Cookie 的使用方式。必要 Cookie 始终启用。",
    );

    var header = kui_ui::div(ui)
        .w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui, heading).text_size(15.0).font_medium().text_color(p.ink));

    if is_prefs {
        let close_lbl = kui::tr(ui, "Close preferences", "关闭偏好设置");
        header = header.child(
            kui_ui::div(ui)
                .id_u64(btn_close)
                .role(kgpui::Role.Button)
                .aria_label(close_lbl)
                .tab_index(0)
                .flex_none().size(32.0).rounded(r).hover_bg(p.hover)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
        );
    }

    let pad_y: f32 = if is_prefs { 18.0 } else { 12.0 };
    let pad_r: f32 = if is_prefs { 18.0 } else { 14.0 };
    var card = kui_ui::div(ui)
        .w_full().flex_col().gap(if is_prefs { 12.0 } else { 14.0 })
        .pt(pad_y).pr(pad_r).pb(pad_y).pl(18.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .opacity(reveal_t)
        .child(header)
        .child(kui_ui::text_el(ui, body).text_size(13.0).line_height(19.0).text_color(p.secondary));

    if is_prefs {
        var list = kui_ui::div(ui).w_full().flex_col();
        for i in 0..categories.len {
            let cat = categories[i];
            var text_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, cat.label).text_size(14.0).font_medium().text_color(p.ink));
            if cat.description.len > 0 {
                text_col = text_col.child(
                    kui_ui::text_el(ui, cat.description).text_size(12.0).text_color(p.faint)
                );
            }

            var row = kui_ui::div(ui)
                .w_full().py_pad(10.0)
                .flex_row().items_center().justify_between().gap(16.0);
            if i > 0 {
                row = row.border_t_1().border_color(p.line);
            }
            row = row.child(text_col);

            if cat.required {
                row = row.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Always on", "始终启用"))
                        .text_size(12.0).text_color(p.faint).whitespace_nowrap()
                );
            } else {
                let checked_val = if i == 1 { c.analytics } else { c.personalization };
                let sw_id = str(c.id_str, ":cat:", i);
                var sw = kui_switch::new(sw_id, "", checked_val);
                let sw_el, sw_toggled = sw.render(ui);
                if sw_toggled {
                    if i == 1 { c.analytics = sw.is_checked(); }
                    else { c.personalization = sw.is_checked(); }
                }
                row = row.child(sw_el);
            }
            list = list.child(row);
        }
        card = card.child(list);
    }

    let primary_lbl: const u8[:] = if is_prefs {
        kui::tr(ui, "Save choices", "保存选择")
    } else {
        kui::tr(ui, "Accept all", "全部接受")
    };
    let reject_lbl = kui::tr(ui, "Reject optional", "拒绝可选项");

    var actions = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().gap(6.0);
    if is_prefs {
        actions = actions.pt(10.0).border_t_1().border_color(p.line);
    }
    actions = actions
        .child(consent_button(ui, btn_primary, primary_lbl, true, false, p, r))
        .child(consent_button(ui, btn_reject, reject_lbl, false, true, p, r));

    if is_prefs {
        actions = actions.child(
            consent_button(ui, btn_accept_all, kui::tr(ui, "Accept all", "全部接受"), false, true, p, r)
        );
    } else {
        actions = actions.child(
            consent_button(ui, btn_settings, kui::tr(ui, "Customize", "自定义"), false, false, p, r)
        );
    }

    card = card.child(actions);

    let target_w: f32 = 44.0 + (556.0 - shape_t * 176.0) * max(0.25, fold_t);
    let root = kui_ui::div(ui)
        .id_u64(base)
        .w(target_w).max_w(556.0)
        .child(card);

    return root, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:cookie-consent");
    let reset_id = kui_ui::eid_child(sid, "reset");

    var c = new("cookie-consent");
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            let pv = st.int_val & 3;
            c.panel = if pv == 1 { ConsentPanel.Preferences } else if pv == 2 { ConsentPanel.Closed } else { ConsentPanel.Banner };
            c.decided = ((st.int_val >> 2) & 1) != 0;
            c.analytics = ((st.int_val >> 3) & 1) != 0;
            c.personalization = ((st.int_val >> 4) & 1) != 0;
            c.saved_analytics = ((st.int_val >> 5) & 1) != 0;
            c.saved_personalization = ((st.int_val >> 6) & 1) != 0;
        } else {
            st.initialized = true;
            st.int_val = 0;
        }
    }

    if c.decided && ui.was_clicked(reset_id) {
        c.reset();
    }

    let cats: ConsentCategory[3] = [
        category(
            "essential",
            kui::tr(ui, "Essential", "必要"),
            kui::tr(ui, "Needed for basic site functions", "网站基础功能所需"),
            true,
            true,
        ),
        category(
            "analytics",
            kui::tr(ui, "Analytics", "分析"),
            kui::tr(ui, "Help improve the experience", "帮助改善使用体验"),
            false,
            false,
        ),
        category(
            "personalization",
            kui::tr(ui, "Personalization", "个性化"),
            "",
            false,
            false,
        ),
    ];

    let consent_el, _ = c.render(ui, cats);

    {
        let rw .= ui.state_of(sid);
        let pv: i64 = match c.panel {
            Banner => 0,
            Preferences => 1,
            Closed => 2,
        };
        rw.int_val = pv
            | (if c.decided { 1 << 2 } else { 0 })
            | (if c.analytics { 1 << 3 } else { 0 })
            | (if c.personalization { 1 << 4 } else { 0 })
            | (if c.saved_analytics { 1 << 5 } else { 0 })
            | (if c.saved_personalization { 1 << 6 } else { 0 });
    }

    var dots = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    for _ in 0..3 {
        dots = dots.child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.line));
    }

    let browser_bar = kui_ui::div(ui)
        .w_full().h(36.0).px_pad(14.0)
        .border_b_1().border_color(p.line).bg(p.panel)
        .flex_row().items_center().justify_between()
        .child(dots)
        .child(
            kui_ui::div(ui).px_pad(12.0).py_pad(2.0).rounded_full().bg(p.stage.opacity(0.75))
                .child(kui_ui::text_el(ui, "kense.dev").text_size(11.0).text_color(p.faint))
        )
        .child(kui_ui::div(ui).w(33.0));

    let page_skeleton = kui_ui::div(ui)
        .w_full().p(20.0).flex_col().gap(14.0)
        .child(kui_ui::div(ui).w(110.0).h(10.0).rounded(4.0).bg(p.ink.opacity(0.08)))
        .child(kui_ui::div(ui).w(280.0).max_w(420.0).h(18.0).rounded(4.0).bg(p.ink.opacity(0.12)))
        .child(kui_ui::div(ui).w(380.0).max_w(480.0).h(10.0).rounded(4.0).bg(p.ink.opacity(0.06)))
        .child(
            kui_ui::div(ui).pt(4.0).w_full().flex_row().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().h(68.0).rounded(r)
                        .border_1().border_color(p.line.opacity(0.7))
                        .bg(p.panel.opacity(0.65))
                )
                .child(
                    kui_ui::div(ui).flex_1().h(68.0).rounded(r)
                        .border_1().border_color(p.line.opacity(0.7))
                        .bg(p.panel.opacity(0.65))
                )
        );

    var dock = kui_ui::div(ui)
        .w_full().p(12.0)
        .flex_row().items_end().justify_between().gap(8.0)
        .child(consent_el);

    if c.decided {
        let reset_lbl = kui::tr(ui, "Reset banner", "重置横幅");
        dock = dock.child(
            kui_ui::div(ui)
                .id_u64(reset_id)
                .role(kgpui::Role.Button)
                .aria_label(reset_lbl)
                .tab_index(0)
                .flex_none().h(30.0).px_pad(10.0).rounded(r)
                .hover_bg(p.hover)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, reset_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full().max_w(580.0).min_h(400.0)
        .rounded(r).border_1().border_color(p.line)
        .bg(p.panel.blend(p.stage.opacity(0.45)))
        .overflow_hidden()
        .flex_col().justify_between()
        .child(kui_ui::div(ui).w_full().flex_col().child(browser_bar).child(page_skeleton))
        .child(dock)
}
