// InlineEdit — Edit a value in place with validation, optimistic async save,
// failure simulation toggle, and retry recovery.
// Source-to-source pure-K port of KUI registry/src/components/inline_edit.rs
// and apps/story/src/family_story/fields.rs.

namespace kui_inline_edit;

import std;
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

enum EditPhase {
    Idle,
    Editing,
    Saving,
    Saved,
    Failed,
}

struct SaveRequest {
    revision: u64 = 0,
    submitted: bool = false,
}

struct InlineEdit {
    id_str: const u8[:],
    label: const u8[:],
    multi: bool = false,
    require_non_empty: bool = false,
    empty_error: const u8[:] = "",
    fail_error: const u8[:] = "",
    phase: EditPhase = EditPhase.Idle,
    revision: u64 = 0,
    save_started_at: f32 = 0.0,
    saved_text: u8[..256] = [],
    draft_text: u8[..256] = [],
    editor: kui::Editor,
}

fn copy_buf(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn phase_to_i64(ph: EditPhase) -> i64 {
    match ph {
        Idle => 0,
        Editing => 1,
        Saving => 2,
        Saved => 3,
        Failed => 4,
    }
}

fn phase_from_i64(v: i64) -> EditPhase {
    if v == 1 { return EditPhase.Editing; }
    if v == 2 { return EditPhase.Saving; }
    if v == 3 { return EditPhase.Saved; }
    if v == 4 { return EditPhase.Failed; }
    EditPhase.Idle
}

fn new(id: const u8[:], label: const u8[:], initial: const u8[:], multi: bool = false) -> InlineEdit {
    let ed_id = str(id, "-ed");
    let mode = if multi { kui::InputMode.InlineMulti } else { kui::InputMode.InlineSingle };
    var ed = kui::editor_new(ed_id, mode, label);
    ed.set_text(initial);
    InlineEdit {
        id_str: id,
        label: label,
        multi: multi,
        require_non_empty: !multi,
        empty_error: "",
        fail_error: "",
        phase: EditPhase.Idle,
        revision: 0,
        save_started_at: 0.0,
        saved_text: copy_buf(initial),
        draft_text: copy_buf(initial),
        editor: ed,
    }
}

fn render(ie: InlineEdit&, ui: kui_ui::Ui&, fail_next: bool&, edited_notice: bool&) -> kui_ui::El, SaveRequest {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs() as f32;
    let base = kui_ui::eid_hash(ie.id_str);
    let edit_id = kui_ui::eid_child(base, "edit");
    let save_id = kui_ui::eid_child(base, "save");
    let cancel_id = kui_ui::eid_child(base, "cancel");
    let retry_id = kui_ui::eid_child(base, "retry");
    let clock_id = kui_ui::eid_child(base, "clock");

    var req = SaveRequest { revision: ie.revision, submitted: false };

    // Resolve simulated 450ms async save timer
    if ie.phase == EditPhase.Saving {
        ui.request_animation_frame();
        let elapsed = now - ie.save_started_at;
        if elapsed >= 0.45 || rm {
            var should_fail = false;
            {
                let cl .= ui.state_of(clock_id);
                should_fail = cl.bool_val;
                cl.bool_val = false;
                cl.clock.restart(rm);
            }
            if should_fail {
                ie.phase = EditPhase.Failed;
            } else {
                ie.saved_text = copy_buf(ie.draft_text);
                ie.phase = EditPhase.Saved;
                edited_notice = true;
            }
        }
    }

    var validation_err = false;

    if ie.phase != EditPhase.Editing && ie.phase != EditPhase.Saving && ui.was_clicked(edit_id) {
        let seed: const u8[:] = if ie.phase == EditPhase.Failed { ie.draft_text } else { ie.saved_text };
        ie.phase = EditPhase.Editing;
        ie.editor.set_text(seed);
        ie.editor.select_all = true;
        ui.set_focus(ie.editor.id, false);
    }

    if ie.phase == EditPhase.Failed && ui.was_clicked(retry_id) {
        let do_fail = fail_next;
        fail_next = false;
        ie.phase = EditPhase.Saving;
        ie.revision += 1;
        ie.save_started_at = now;
        {
            let cl .= ui.state_of(clock_id);
            cl.bool_val = do_fail;
            cl.clock.restart(rm);
        }
        req = SaveRequest { revision: ie.revision, submitted: true };
        ui.request_animation_frame();
    }

    if ie.phase == EditPhase.Editing {
        let ev = ie.editor.handle_input(ui);
        let save_hit = ui.was_clicked(save_id) || (!ie.multi && ev == kui::EditEvent.Submitted);
        let cancel_hit = ui.was_clicked(cancel_id) || ev == kui::EditEvent.Cancelled;
        if cancel_hit {
            ie.phase = EditPhase.Idle;
            ie.editor.set_text(ie.saved_text);
        } else if save_hit {
            let trimmed = trim(ie.editor.text_value());
            if ie.require_non_empty && trimmed.len == 0 {
                validation_err = true;
            } else {
                ie.draft_text = copy_buf(trimmed);
                if ie.draft_text == ie.saved_text {
                    ie.phase = EditPhase.Idle;
                } else {
                    let do_fail = fail_next;
                    fail_next = false;
                    ie.phase = EditPhase.Saving;
                    ie.revision += 1;
                    ie.save_started_at = now;
                    {
                        let cl .= ui.state_of(clock_id);
                        cl.bool_val = do_fail;
                        cl.clock.restart(rm);
                    }
                    req = SaveRequest { revision: ie.revision, submitted: true };
                    ui.request_animation_frame();
                }
            }
        }
    }

    var phase_age: f32 = 2.0;
    {
        let cl .= ui.state_of(clock_id);
        let lim: f32 = if ie.phase == EditPhase.Saving { 60.0 } else { 1.6 };
        let a, act = cl.clock.time(lim, rm);
        phase_age = a;
        if act { ui.request_animation_frame(); }
    }

    let is_title = !ie.multi;
    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full().min_w(0.0)
        .flex_col().gap(3.0);

    if ie.phase == EditPhase.Editing {
        let focused = ui.is_focused(ie.editor.id);
        let val = ie.editor.text_value();
        var ed_shell = kui_ui::div(ui)
            .id_u64(ie.editor.id)
            .role(kgpui::Role.TextInput)
            .aria_label(ie.label)
            .tab_index(0)
            .flex_1().min_w(0.0)
            .px_pad(7.0)
            .rounded(r)
            .bg(p.panel)
            .border_1().border_color(if validation_err { p.danger } else { p.ink })
            .cursor_text()
            .flex_row();

        if is_title {
            ed_shell = ed_shell.h(36.0).items_center();
            ed_shell = ed_shell.child(
                kui_ui::text_el(ui, val).text_size(22.0).font_semibold().text_color(p.ink).whitespace_nowrap()
            );
            if focused { ed_shell = ed_shell.child(kui_ui::div(ui).w(1.5).h(22.0).ml(1.0).bg(p.bright)); }
        } else {
            ed_shell = ed_shell.min_h(58.0).py_pad(6.0).items_start();
            ed_shell = ed_shell.child(
                kui_ui::text_el(ui, val).text_size(14.0).line_height(21.0).text_color(p.ink)
            );
            if focused { ed_shell = ed_shell.child(kui_ui::div(ui).w(1.5).h(17.0).ml(1.0).mt(2.0).bg(p.bright)); }
        }

        let save_btn = kui_ui::div(ui)
            .id_u64(save_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Save", "保存"))
            .tab_index(0)
            .mt(4.0).size(28.0).flex_none()
            .rounded(r).bg(p.bright).hover_bg(p.primary_hover(0.14))
            .border_1().border_color(p.bright)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.inverse));

        let cancel_btn = kui_ui::div(ui)
            .id_u64(cancel_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Cancel", "取消"))
            .tab_index(0)
            .mt(4.0).size(28.0).flex_none()
            .rounded(r).bg(p.panel).hover_bg(p.hover)
            .border_1().border_color(p.line)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary));

        root = root.child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(4.0)
                .child(ed_shell)
                .child(save_btn)
                .child(cancel_btn)
        );
    } else {
        let disp: const u8[:] = if ie.phase == EditPhase.Saving { ie.draft_text } else { ie.saved_text };
        let shown: const u8[:] = if disp.len == 0 { ie.label } else { disp };
        let hov = ui.is_hovered(edit_id);

        var text_el = kui_ui::text_el(ui, shown)
            .text_size(if is_title { 23.0 } else { 14.0 })
            .line_height(if is_title { 30.0 } else { 21.0 })
            .text_color(p.ink)
            .flex_1().min_w(0.0);
        if is_title { text_el = text_el.font_semibold(); }

        var row = kui_ui::div(ui)
            .id_u64(edit_id)
            .role(kgpui::Role.Button)
            .aria_label(ie.label)
            .tab_index(0)
            .w_full().px_pad(4.0).py_pad(2.0).rounded(r)
            .hover_bg(p.hover)
            .flex_row().items_center().gap(6.0)
            .cursor_pointer().focus_ring(p.focus)
            .child(text_el);

        if ie.phase == EditPhase.Saving {
            row = row.child(kui::glyph_spinner(ui, 14.0, (phase_age * 1.4) % 1.0, p.secondary));
        } else if ie.phase == EditPhase.Saved && phase_age < 1.6 {
            let check_a = min(1.0, phase_age / 0.2);
            row = row.child(
                kui_ui::div(ui).flex_none().opacity(check_a)
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.success))
            );
        } else {
            row = row.child(
                kui_ui::div(ui).flex_none().opacity(if hov { 1.0 } else { 0.45 })
                    .child(kui::glyph_icon(ui, kui::Glyph.Edit, 13.0, p.faint))
            );
        }
        root = root.child(row);
    }

    let err_txt: const u8[:] = if validation_err {
        ie.empty_error
    } else if ie.phase == EditPhase.Failed {
        ie.fail_error
    } else {
        ""
    };

    if err_txt.len > 0 {
        var msg_row = kui_ui::div(ui)
            .role(kgpui::Role.Alert)
            .flex_row().items_center().gap(8.0)
            .child(kui_ui::text_el(ui, err_txt).text_size(13.0).text_color(p.danger));
        if ie.phase == EditPhase.Failed {
            let retry_lbl = kui::tr(ui, "Retry", "重试");
            msg_row = msg_row.child(
                kui_ui::div(ui)
                    .id_u64(retry_id)
                    .role(kgpui::Role.Button)
                    .aria_label(retry_lbl)
                    .tab_index(0)
                    .h(24.0).px_pad(8.0).flex_none()
                    .rounded(r).hover_bg(p.hover)
                    .flex_row().items_center().justify_center()
                    .cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, retry_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        root = root.child(msg_row);
    }

    return root, req;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let sid = kui_ui::eid_hash("demo:inline-edit");
    let fail_id = kui_ui::eid_child(sid, "fail-switch");
    let name_sid = kui_ui::eid_child(sid, "name-state");
    let desc_sid = kui_ui::eid_child(sid, "desc-state");

    let lang_tag = if ui.chinese { "zh" } else { "en" };
    let name_saved_k = kui_ui::eid_child(name_sid, str("saved-", lang_tag));
    let name_draft_k = kui_ui::eid_child(name_sid, str("draft-", lang_tag));
    let desc_saved_k = kui_ui::eid_child(desc_sid, str("saved-", lang_tag));
    let desc_draft_k = kui_ui::eid_child(desc_sid, str("draft-", lang_tag));

    let def_name = kui::tr(ui, "Atlas web app", "Atlas 网页应用");
    let def_desc = kui::tr(
        ui,
        "Offline-first field notes for the Atlas survey team. Drafts sync the moment a connection returns.",
        "为 Atlas 调研团队提供离线优先的现场笔记。网络恢复后，草稿会立即同步。"
    );

    var fail_next = false;
    var edited_notice = false;
    {
        let rs .= ui.state_of(sid);
        fail_next = rs.bool_val;
        edited_notice = rs.int_val != 0;
    }

    if ui.was_clicked(fail_id) {
        fail_next = !fail_next;
    }

    var name_ie = new("name", kui::tr(ui, "Project name", "项目名称"), def_name, false);
    name_ie.empty_error = kui::tr(ui, "Give the project a name.", "请填写项目名称。");
    name_ie.fail_error = kui::tr(ui, "Couldn’t save changes.", "未能保存更改。");
    name_ie.saved_text = ui.read_text_state(name_saved_k, def_name);
    name_ie.draft_text = ui.read_text_state(name_draft_k, def_name);
    name_ie.editor.set_text(name_ie.draft_text);
    {
        let ns .= ui.state_of(name_sid);
        name_ie.phase = phase_from_i64(ns.int_val & 0xF);
        name_ie.revision = (ns.int_val >> 4) as u64;
        name_ie.save_started_at = ns.float_val;
    }

    var desc_ie = new("description", kui::tr(ui, "Description", "描述"), def_desc, true);
    desc_ie.fail_error = kui::tr(ui, "Couldn’t save changes.", "未能保存更改。");
    desc_ie.saved_text = ui.read_text_state(desc_saved_k, def_desc);
    desc_ie.draft_text = ui.read_text_state(desc_draft_k, def_desc);
    desc_ie.editor.set_text(desc_ie.draft_text);
    {
        let ds .= ui.state_of(desc_sid);
        desc_ie.phase = phase_from_i64(ds.int_val & 0xF);
        desc_ie.revision = (ds.int_val >> 4) as u64;
        desc_ie.save_started_at = ds.float_val;
    }

    let name_el, _ = name_ie.render(ui, fail_next, edited_notice);
    let desc_el, _ = desc_ie.render(ui, fail_next, edited_notice);

    // Persist both inline editors and switch state
    ui.write_text_state(name_saved_k, name_ie.saved_text);
    if name_ie.phase == EditPhase.Editing {
        ui.write_text_state(name_draft_k, name_ie.editor.text_value());
    } else {
        ui.write_text_state(name_draft_k, name_ie.draft_text);
    }
    {
        let ns .= ui.state_of(name_sid);
        ns.int_val = phase_to_i64(name_ie.phase) | ((name_ie.revision as i64) << 4);
        ns.float_val = name_ie.save_started_at;
    }

    ui.write_text_state(desc_saved_k, desc_ie.saved_text);
    if desc_ie.phase == EditPhase.Editing {
        ui.write_text_state(desc_draft_k, desc_ie.editor.text_value());
    } else {
        ui.write_text_state(desc_draft_k, desc_ie.draft_text);
    }
    {
        let ds .= ui.state_of(desc_sid);
        ds.int_val = phase_to_i64(desc_ie.phase) | ((desc_ie.revision as i64) << 4);
        ds.float_val = desc_ie.save_started_at;
    }

    var sw_t: f32 = if fail_next { 1.0 } else { 0.0 };
    var sw_act = false;
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = fail_next;
        rs.int_val = if edited_notice { 1 } else { 0 };
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(sw_t);
        }
        rs.primary_slide.set(if fail_next { 1.0 } else { 0.0 }, rm);
        let sv, sa = rs.primary_slide.value(rm);
        sw_t = kui_ui::clamp01(sv);
        sw_act = sa;
    }
    if sw_act { ui.request_animation_frame(); }

    let fail_lbl = kui::tr(ui, "Fail the next save", "下次保存失败");
    let switch_track = kui_ui::div(ui)
        .relative()
        .w(42.0).h(24.0).flex_none()
        .rounded_full()
        .bg(p.hover.blend(p.bright.opacity(sw_t)))
        .child(
            kui_ui::div(ui)
                .absolute().left(3.0 + 18.0 * sw_t).top(3.0)
                .size(18.0).rounded_full().shadow_sm()
                .bg(kgpui::white().blend(p.inverse.opacity(sw_t)))
        );

    let switch_row = kui_ui::div(ui)
        .id_u64(fail_id)
        .role(kgpui::Role.Switch)
        .aria_label(fail_lbl)
        .checked(fail_next)
        .tab_index(0)
        .mt(8.0).h(44.0).px_pad(4.0).rounded(r).hover_bg(p.hover)
        .flex_row().items_center().justify_start().gap(10.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(switch_track)
        .child(kui_ui::text_el(ui, fail_lbl).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let notice_txt = if edited_notice {
        kui::tr(ui, "Last edited by you just now", "你刚刚编辑过")
    } else {
        kui::tr(ui, "Last edited by Emma Collins on Mon 15 Sep", "上次编辑：Emma Collins，9 月 15 日星期一")
    };

    let w_cap = min(440.0, max(280.0, ui.viewport_w - 32.0));
    kui_ui::div(ui)
        .w(w_cap).max_w(440.0)
        .bg(p.panel).rounded(r).border_1().border_color(p.line)
        .p(24.0).pb(28.0)
        .flex_col().gap(18.0)
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Project name", "项目名称")).text_size(13.0).text_color(p.secondary))
                .child(name_el)
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Description", "描述")).text_size(13.0).text_color(p.secondary))
                .child(desc_el)
        )
        .child(
            kui_ui::div(ui).w_full().border_t_1().border_color(p.line).pt(12.0)
                .flex_col().gap(4.0)
                .child(switch_row)
                .child(kui_ui::text_el(ui, notice_txt).text_size(12.0).text_color(p.secondary))
        )
}
