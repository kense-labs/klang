// Alert — Persistent inline feedback with animated severity transition and optional recovery action.
// Source-to-source pure-K port of KUI registry/src/components/alert.rs & family_story/insights.rs.

namespace kui_alert;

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

enum Severity {
    Info,
    Success,
    Warning,
    Error,
}

struct AlertAction {}

struct Alert {
    id_str: const u8[:],
    title: const u8[:],
    body: const u8[:],
    severity: Severity,
    action: const u8[:] = "",
}

fn new(id: const u8[:], title: const u8[:], body: const u8[:], severity: Severity) -> Alert {
    Alert {
        id_str: id,
        title: title,
        body: body,
        severity: severity,
        action: "",
    }
}

fn with_action(a: Alert, label: const u8[:]) -> Alert {
    Alert { action: label, ..a }
}

fn severity_code(s: Severity) -> i64 {
    match s {
        Info => 0,
        Success => 1,
        Warning => 2,
        Error => 3,
    }
}

fn code_to_severity(c: i64) -> Severity {
    if c == 1 { return Severity.Success; }
    if c == 2 { return Severity.Warning; }
    if c == 3 { return Severity.Error; }
    Severity.Info
}

fn severity_color(s: Severity, p: kui::Paint) -> kgpui::Hsla {
    match s {
        Success => p.success,
        Error => p.danger,
        Warning => kui_ui::rgb(0xc49343),
        Info => p.secondary,
    }
}

fn severity_glyph(s: Severity) -> kui::Glyph {
    match s {
        Success => kui::Glyph.Check,
        _ => kui::Glyph.Alert,
    }
}

fn render(a: Alert&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash(a.id_str);
    let card_id = kui_ui::eid_child(base, "alert");
    let act_id = kui_ui::eid_child(base, "action");
    let action_clicked = a.action.len > 0 && ui.was_clicked(act_id);

    let cur_code = severity_code(a.severity);
    var prev_code = cur_code;
    var enter_t: f32 = 1.0;
    var leave_t: f32 = 0.0;
    var anim = false;

    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.int_val = cur_code | (cur_code << 4);
            st.clock.stop();
        } else {
            let stored_cur = st.int_val & 7;
            if stored_cur != cur_code {
                prev_code = stored_cur;
                st.int_val = cur_code | (prev_code << 4);
                st.clock.restart(rm);
            } else {
                prev_code = (st.int_val >> 4) & 7;
            }
        }
        if prev_code != cur_code {
            let age, running = st.clock.time(0.32, rm);
            enter_t = kui_ui::ease(age / 0.26);
            leave_t = 1.0 - kui_ui::ease(age / 0.16);
            anim = running;
        }
    }
    if anim { ui.request_animation_frame(); }

    let prev_sev = code_to_severity(prev_code);
    let cur_col = severity_color(a.severity, p);
    let prev_col = severity_color(prev_sev, p);

    let icon_sz_in: f32 = 18.0 * (0.6 + 0.4 * enter_t);
    var icon_box = kui_ui::div(ui)
        .relative().flex_none().size(18.0)
        .flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui, severity_glyph(a.severity), icon_sz_in, cur_col.opacity(enter_t)));

    if enter_t < 1.0 && leave_t > 0.01 {
        let icon_sz_out: f32 = 18.0 * (0.6 + 0.4 * leave_t);
        icon_box = icon_box.child(
            kui_ui::div(ui)
                .absolute().inset_0()
                .flex_row().items_center().justify_center()
                .child(kui::glyph_icon(ui, severity_glyph(prev_sev), icon_sz_out, prev_col.opacity(leave_t)))
        );
    }

    let card = kui_ui::div(ui)
        .id_u64(card_id)
        .role(kgpui::Role.Alert)
        .w_full().max_w(520.0)
        .p(16.0).rounded(r)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_row().items_start().gap(12.0)
        .child(icon_box)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, a.title).text_size(15.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, a.body).text_size(12.0).line_height(17.5).text_color(p.secondary))
        );

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(520.0)
        .flex_col().items_start().gap(12.0)
        .child(card);

    if a.action.len > 0 {
        let btn = kui_ui::div(ui)
            .id_u64(act_id)
            .role(kgpui::Role.Button)
            .aria_label(a.action)
            .tab_index(0)
            .h(34.0).px_pad(14.0).rounded(r)
            .bg(p.panel).hover_bg(p.hover)
            .border_1().border_color(p.line)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui_ui::text_el(ui, a.action).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
        root = root.child(btn);
    }

    return root, action_clicked;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:alert");
    var online = false;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            online = r.bool_val;
        } else {
            r.initialized = true;
            r.bool_val = false;
        }
    }

    let title_txt: const u8[:] = if online {
        kui::tr(ui, "All changes synced", "所有更改已同步")
    } else {
        kui::tr(ui, "Sync paused", "同步已暂停")
    };
    let body_txt: const u8[:] = if online {
        kui::tr(
            ui,
            "Your 3 changes were uploaded to the shared workspace just now.",
            "3 项更改刚刚已上传到共享工作区。",
        )
    } else {
        kui::tr(
            ui,
            "3 changes are saved on this device. Reconnect to upload them.",
            "有 3 项更改保存在此设备。重新连接后即可上传。",
        )
    };
    let action_txt: const u8[:] = if online {
        kui::tr(ui, "Pause sync", "暂停同步")
    } else {
        kui::tr(ui, "Reconnect", "重新连接")
    };
    let sev = if online { Severity.Success } else { Severity.Warning };

    var alert = new("alert-demo", title_txt, body_txt, sev).with_action(action_txt);
    let el, clicked = alert.render(ui);

    if clicked {
        let rw .= ui.state_of(sid);
        rw.bool_val = !online;
    }

    el
}
