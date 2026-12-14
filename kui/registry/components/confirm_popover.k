// ConfirmPopover — Destructive action confirmation with optional typed-phrase match bar,
// async Pending/Done/Failed states, error shake, and Retry recovery.
// Source-to-source pure-K port of KUI registry/src/components/confirm_popover.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_confirm_popover;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;

enum State {
    Closed,
    Confirm,
    Pending,
    Failed,
    Done,
}

struct ConfirmRequested {
    ticket: u64 = 0,
    fired: bool = false,
}

struct ConfirmPopover {
    id_str: const u8[:],
    label: const u8[:],
    description: const u8[:],
    phrase: const u8[:] = "",
    state: State = State.Closed,
    ticket: u64 = 0,
    phase_started_at: f32 = 0.0,
    will_fail: bool = false,
    editor: kui::Editor,
}

fn state_to_i64(st: State) -> i64 {
    match st {
        Closed => 0,
        Confirm => 1,
        Pending => 2,
        Failed => 3,
        Done => 4,
    }
}

fn state_from_i64(v: i64) -> State {
    if v == 1 { return State.Confirm; }
    if v == 2 { return State.Pending; }
    if v == 3 { return State.Failed; }
    if v == 4 { return State.Done; }
    State.Closed
}

fn prefix_match_ratio(typed: const u8[:], phrase: const u8[:]) -> f32 {
    if phrase.len == 0 { return 1.0; }
    var matched: i64 = 0;
    let lim = min(typed.len, phrase.len);
    for i in 0..lim {
        if typed[i] == phrase[i] { matched += 1; } else { break; }
    }
    let m_f: f32 = matched;
    let l_f: f32 = phrase.len;
    m_f / l_f
}

fn new(
    id: const u8[:],
    label: const u8[:],
    description: const u8[:],
    phrase: const u8[:] = "",
) -> ConfirmPopover {
    let ed_id = str(id, "-ed");
    let ed = kui::editor_new(ed_id, kui::InputMode.Single, phrase);
    ConfirmPopover {
        id_str: id,
        label: label,
        description: description,
        phrase: phrase,
        state: State.Closed,
        ticket: 0,
        phase_started_at: 0.0,
        will_fail: false,
        editor: ed,
    }
}

fn render(
    cp: ConfirmPopover&,
    ui: kui_ui::Ui&,
    fail_next: bool&,
    notice_code: i64&,
    row_removed: bool&,
) -> kui_ui::El, ConfirmRequested {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs() as f32;
    let base = kui_ui::eid_hash(cp.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let panel_id = kui_ui::eid_child(base, "confirm-panel");
    let cancel_id = kui_ui::eid_child(base, "cancel");
    let accept_id = kui_ui::eid_child(base, "accept");
    let anim_id = kui_ui::eid_child(base, "anim");
    let fill_id = kui_ui::eid_child(base, "fill");

    var req = ConfirmRequested {};

    // Advance timed Pending -> Done/Failed and Done -> Closed + remove row
    if cp.state == State.Pending {
        ui.request_animation_frame();
        if (now - cp.phase_started_at) >= 0.64 || rm {
            if cp.will_fail {
                cp.state = State.Failed;
                cp.phase_started_at = now;
                notice_code = 2;
            } else {
                cp.state = State.Done;
                cp.phase_started_at = now;
                notice_code = 1;
            }
        }
    } else if cp.state == State.Done {
        ui.request_animation_frame();
        if (now - cp.phase_started_at) >= 0.90 || rm {
            cp.state = State.Closed;
            row_removed = true;
        }
    }

    if cp.state == State.Closed && ui.was_clicked(trig_id) {
        cp.state = State.Confirm;
        cp.editor.set_text("");
        if cp.phrase.len > 0 { ui.set_focus(cp.editor.id, false); }
    }

    let has_phrase = cp.phrase.len > 0;
    cp.editor.disabled = cp.state == State.Pending || cp.state == State.Done;

    var submitted_ed = false;
    if cp.state == State.Confirm || cp.state == State.Failed {
        if has_phrase {
            let ed_ev = cp.editor.handle_input(ui);
            if ed_ev == kui::EditEvent.Submitted { submitted_ed = true; }
            else if ed_ev == kui::EditEvent.Cancelled { cp.state = State.Closed; }
        }
        if ui.key_pressed_named("Escape") || ui.was_clicked(cancel_id) {
            cp.state = State.Closed;
        }
    }

    let is_valid = !has_phrase || cp.editor.text_value() == cp.phrase;
    let can_accept = (cp.state == State.Confirm || cp.state == State.Failed) && is_valid;

    if can_accept && (ui.was_clicked(accept_id) || submitted_ed) {
        cp.ticket += 1;
        cp.will_fail = fail_next;
        fail_next = false;
        cp.state = State.Pending;
        cp.phase_started_at = now;
        req = ConfirmRequested { ticket: cp.ticket, fired: true };
        ui.request_animation_frame();
    }

    let is_open = cp.state != State.Closed;
    var pres_t: f32 = if is_open { 1.0 } else { 0.0 };
    var busy_t: f32 = if cp.state == State.Pending || cp.state == State.Done { 1.0 } else { 0.0 };
    var shade_t: f32 = 0.0;
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(pres_t);
            rs.secondary_slide.reset(busy_t);
        }
        rs.primary_slide.duration(if is_open { 1.0 } else { 0.0 }, if is_open { 0.24 } else { 0.16 }, rm);
        rs.secondary_slide.duration(if cp.state == State.Pending || cp.state == State.Done { 1.0 } else { 0.0 }, 0.20, rm);
        let p_raw, pa = rs.primary_slide.value(rm);
        let b_raw, ba = rs.secondary_slide.value(rm);
        pres_t = kui_ui::clamp01(p_raw);
        busy_t = kui_ui::clamp01(b_raw);
        if pa || ba { anim_active = true; }
    }
    let target_shade: f32 = if cp.state == State.Pending {
        0.0
    } else if cp.state == State.Done || cp.state == State.Failed {
        1.0
    } else if has_phrase {
        prefix_match_ratio(cp.editor.text_value(), cp.phrase)
    } else {
        1.0
    };
    {
        let fs .= ui.state_of(fill_id);
        if !fs.initialized {
            fs.initialized = true;
            fs.primary_slide.reset(target_shade);
        }
        fs.primary_slide.duration(target_shade, 0.20, rm);
        let f_raw, fa = fs.primary_slide.value(rm);
        shade_t = kui_ui::clamp01(f_raw);
        if fa { anim_active = true; }
    }
    if anim_active { ui.request_animation_frame(); }

    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(cp.label)
        .expanded(is_open)
        .tab_index(0)
        .h(34.0).px_pad(12.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, cp.label).text_size(13.0).font_medium().text_color(p.danger).whitespace_nowrap());

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative().flex_none()
        .child(trigger);

    if is_open || pres_t > 0.01 {
        let go_lbl = match cp.state {
            Pending => kui::tr(ui, "Working…", "处理中…"),
            Failed => kui::tr(ui, "Retry", "重试"),
            Done => kui::tr(ui, "Done", "已完成"),
            _ => kui::tr(ui, "Confirm", "确认"),
        };
        let cancel_lbl = kui::tr(ui, "Cancel", "取消");

        let shake_dx: f32 = if cp.state == State.Failed && !rm {
            let dt = now - cp.phase_started_at;
            if dt >= 0.0 && dt < 0.32 {
                ui.request_animation_frame();
                let u = dt / 0.32;
                (sin((u * 12.566) as f64) as f32) * (1.0 - u) * 4.0
            } else {
                0.0
            }
        } else {
            0.0
        };

        let panel_w = min(272.0, max(230.0, ui.viewport_w - 48.0));
        let row_w = panel_w - 24.0;
        let normal_w = min(88.0, row_w);
        let accept_w = normal_w + (row_w - normal_w) * busy_t;
        let tint = if cp.state == State.Done { p.success } else { p.danger };

        var card = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.Dialog)
            .aria_label(cp.label)
            .w(panel_w).p(12.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_lg()
            .opacity(pres_t)
            .flex_col().gap(8.0)
            .child(kui_ui::text_el(ui, cp.label).text_size(15.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, cp.description).text_size(13.0).line_height(18.0).text_color(p.secondary));

        if has_phrase {
            let prompt_lbl = str(kui::tr(ui, "Type", "输入"), " ", cp.phrase);
            let focused = ui.is_focused(cp.editor.id) && !cp.editor.disabled;
            let typed = cp.editor.text_value();
            var ph_box = kui_ui::div(ui)
                .id_u64(cp.editor.id)
                .role(kgpui::Role.TextInput)
                .aria_label(kui::tr(ui, "Confirmation text", "确认文字"))
                .tab_index(if cp.editor.disabled { -1 } else { 0 })
                .disabled(cp.editor.disabled)
                .w_full().h(32.0).px_pad(10.0)
                .rounded(r).bg(p.stage)
                .border_1().border_color(if focused { p.faint } else { p.line })
                .flex_row().items_center().cursor_text()
                .child(
                    kui_ui::text_el(ui, if typed.len > 0 { typed } else { cp.phrase })
                        .text_size(13.0)
                        .text_color(if typed.len > 0 { p.ink } else { p.faint })
                        .whitespace_nowrap()
                );
            if focused {
                ph_box = ph_box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(p.bright));
            }
            card = card
                .child(kui_ui::text_el(ui, prompt_lbl).text_size(12.0).text_color(p.secondary))
                .child(ph_box);
        }

        if cp.state == State.Failed {
            card = card.child(
                kui_ui::text_el(ui, kui::tr(ui, "The action failed. Try again.", "操作失败，请重试。"))
                    .text_size(12.0).text_color(p.danger)
            );
        }

        var accept_inner = kui_ui::div(ui)
            .relative().w(accept_w).h(32.0)
            .flex_row().items_center().justify_center().gap(5.0);
        if cp.state == State.Done {
            accept_inner = accept_inner.child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, if shade_t > 0.5 { kgpui::white() } else { tint }));
        }
        accept_inner = accept_inner.child(
            kui_ui::text_el(ui, go_lbl)
                .text_size(13.0).font_medium()
                .text_color(if shade_t > 0.5 { kgpui::white() } else { tint })
                .whitespace_nowrap()
        );

        var accept_btn = kui_ui::div(ui)
            .id_u64(accept_id)
            .role(kgpui::Role.Button)
            .aria_label(go_lbl)
            .tab_index(if can_accept { 0 } else { -1 })
            .disabled(!can_accept)
            .relative().w(accept_w).h(32.0).flex_none()
            .rounded(r).overflow_hidden()
            .bg(tint.opacity(0.12))
            .focus_ring(p.focus)
            .child(
                kui_ui::div(ui)
                    .absolute().left(0.0).top(0.0).bottom(0.0)
                    .w(accept_w * shade_t)
                    .rounded(r)
                    .bg(tint)
            )
            .child(accept_inner);
        if can_accept { accept_btn = accept_btn.cursor_pointer(); }
        else if cp.state == State.Confirm { accept_btn = accept_btn.opacity(0.70); }

        var actions = kui_ui::div(ui).w_full().pt(2.0).flex_row().items_center().justify_end().gap(8.0);
        if cp.state != State.Pending && cp.state != State.Done {
            actions = actions.child(
                kui_ui::div(ui)
                    .id_u64(cancel_id)
                    .role(kgpui::Role.Button)
                    .aria_label(cancel_lbl)
                    .tab_index(0)
                    .h(32.0).px_pad(12.0).flex_none()
                    .rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line)
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, cancel_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        actions = actions.child(accept_btn);
        card = card.child(actions);

        root = root.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().right(0.0 - shake_dx).top(40.0)
                .child(card)
        );
    }

    return root, req;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:confirm-popover");
    let cp0_sid = kui_ui::eid_child(sid, "cp0");
    let cp1_sid = kui_ui::eid_child(sid, "cp1");
    let opt_id = kui_ui::eid_child(sid, "failure");

    var fail_next = false;
    var rm0 = false;
    var rm1 = false;
    var notice_code: i64 = 0;
    {
        let rs .= ui.state_of(sid);
        fail_next = rs.bool_val;
        rm0 = (rs.int_val & 1) != 0;
        rm1 = (rs.int_val & 2) != 0;
        notice_code = (rs.int_val >> 4) & 0xF;
    }

    if ui.was_clicked(opt_id) {
        if rm0 || rm1 {
            rm0 = false;
            rm1 = false;
            notice_code = 0;
        } else {
            fail_next = !fail_next;
        }
    }

    var cp0 = new(
        "cp-remove",
        kui::tr(ui, "Remove", "移除"),
        kui::tr(ui, "Remove Jordan’s access to this workspace?", "移除乔丹访问此工作区的权限？"),
        "",
    );
    {
        let s0 .= ui.state_of(cp0_sid);
        cp0.state = state_from_i64(s0.int_val & 0xF);
        cp0.will_fail = s0.bool_val;
        cp0.phase_started_at = s0.float_val;
    }

    var cp1 = new(
        "cp-delete",
        kui::tr(ui, "Delete", "删除"),
        kui::tr(ui, "This will delete the project and its deployment history.", "这将删除项目及其部署记录。"),
        "Atlas",
    );
    cp1.editor.set_text(ui.read_text_state(cp1_sid, ""));
    {
        let s1 .= ui.state_of(cp1_sid);
        cp1.state = state_from_i64(s1.int_val & 0xF);
        cp1.will_fail = s1.bool_val;
        cp1.phase_started_at = s1.float_val;
    }

    let was0 = cp0.state != State.Closed;
    let was1 = cp1.state != State.Closed;

    let el0, _ = cp0.render(ui, fail_next, notice_code, rm0);
    let el1, _ = cp1.render(ui, fail_next, notice_code, rm1);

    if !was0 && cp0.state != State.Closed { cp1.state = State.Closed; }
    else if !was1 && cp1.state != State.Closed { cp0.state = State.Closed; }

    ui.write_text_state(cp1_sid, cp1.editor.text_value());
    {
        let s0 .= ui.state_of(cp0_sid);
        s0.int_val = state_to_i64(cp0.state);
        s0.bool_val = cp0.will_fail;
        s0.float_val = cp0.phase_started_at;
    }
    {
        let s1 .= ui.state_of(cp1_sid);
        s1.int_val = state_to_i64(cp1.state);
        s1.bool_val = cp1.will_fail;
        s1.float_val = cp1.phase_started_at;
    }
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = fail_next;
        rs.int_val = (if rm0 { 1 } else { 0 }) | (if rm1 { 2 } else { 0 }) | ((notice_code & 0xF) << 4);
    }

    let w_cap = min(480.0, max(300.0, ui.viewport_w - 32.0));
    var card = kui_ui::div(ui)
        .w(w_cap).max_w(480.0).p(16.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Atlas settings", "Atlas 设置")).text_size(16.0).font_medium().text_color(p.ink));

    if !rm0 {
        card = card.child(
            kui_ui::div(ui).w_full().py_pad(8.0)
                .flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).size(26.0).flex_none().rounded_full().bg(kui_ui::rgb(0xad666f))
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, "JR").text_size(10.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Jordan Reyes", "乔丹·雷耶斯")).text_size(14.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "Editor · jordan@example.com").text_size(12.0).text_color(p.secondary).truncate())
                )
                .child(el0)
        );
    }
    if !rm1 {
        var r1 = kui_ui::div(ui).w_full().py_pad(8.0)
            .flex_row().items_center().gap(10.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Delete project", "删除项目")).text_size(14.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "14 deployments and 3 environments", "14 次部署和 3 个环境")).text_size(12.0).text_color(p.secondary).truncate())
            )
            .child(el1);
        if !rm0 { r1 = r1.border_t_1().border_color(p.line); }
        card = card.child(r1);
    }

    let opt_lbl = if rm0 || rm1 {
        kui::tr(ui, "Reset example", "重置示例")
    } else {
        kui::tr(ui, "Fail the next attempt", "下次请求模拟失败")
    };
    let notice_txt = if notice_code == 1 {
        kui::tr(ui, "Changes saved", "已保存更改")
    } else if notice_code == 2 {
        kui::tr(ui, "Request failed. You can retry.", "请求失败，可以重试。")
    } else {
        kui::tr(ui, "Nothing has changed yet", "尚未发生更改")
    };

    let footer = kui_ui::div(ui)
        .w(w_cap).max_w(480.0)
        .flex_row().flex_wrap().items_center().gap(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(opt_id).role(kgpui::Role.Button).aria_label(opt_lbl).tab_index(0)
                .h(32.0).px_pad(10.0).flex_none().rounded(r).bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line)
                .flex_row().items_center().gap(6.0).cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, if rm0 || rm1 { "↺" } else if fail_next { "☑" } else { "□" }).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, opt_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, notice_txt).text_size(12.0).text_color(p.secondary));

    kui_ui::div(ui)
        .w(w_cap).max_w(480.0).h(320.0)
        .flex_col().items_center().justify_start().gap(12.0)
        .child(card)
        .child(footer)
}
