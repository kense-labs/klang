// MorphSelect — A compact selection surface that morphs in place into a grouped,
// searchable option list with spring highlight tracking and directional value swap.
// Source-to-source pure-K port of KUI registry/src/components/morph_select.rs
// and apps/story/src/extra_story/inputs.rs (MorphSelectExample).

namespace kui_morph_select;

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

let TRIGGER_HEIGHT: f32 = 44.0;
let OPTION_HEIGHT: f32 = 36.0;
let OPTION_GAP: f32 = 2.0;
let GROUP_LABEL_HEIGHT: f32 = 28.0;

struct MorphOption {
    value: const u8[:],
    label: const u8[:],
    detail: const u8[:] = "",
    group: const u8[:] = "",
    disabled: bool = false,
}

struct MorphSelectionChanged {
    value: const u8[:] = "",
    index: i64 = -1,
    changed: bool = false,
}

struct MorphSelect {
    id_str: const u8[:],
    label: const u8[:],
    placeholder: const u8[:],
    selected: i64 = 0,
    prev_selected: i64 = 0,
    active_row: i64 = 0,
    open: bool = false,
    searchable: bool = false,
    panel_width: f32 = 240.0,
    swap_dir: f32 = 1.0,
    editor: kui::Editor,
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn new(
    id: const u8[:],
    label: const u8[:],
    searchable: bool = false,
    panel_width: f32 = 240.0,
    search_ph: const u8[:] = "Search options",
) -> MorphSelect {
    let ed_id = str(id, "-ed");
    let ed = kui::editor_new(ed_id, kui::InputMode.Search, search_ph);
    MorphSelect {
        id_str: id,
        label: label,
        placeholder: "Select",
        selected: 0,
        prev_selected: 0,
        active_row: 0,
        open: false,
        searchable: searchable,
        panel_width: panel_width,
        swap_dir: 1.0,
        editor: ed,
    }
}

fn compute_offsets(visible: const i64[:], options: const MorphOption[:]) -> f32[..12], f32 {
    var offs: f32[..12] = [];
    var y: f32 = 0.0;
    var prev_idx: i64 = -1;
    for row in 0..visible.len {
        let cur_i = visible[row];
        let opt = options[cur_i];
        let group_changed = prev_idx < 0 || options[prev_idx].group != opt.group;
        if opt.group.len > 0 && group_changed {
            if prev_idx >= 0 { y += 4.0; }
            y += GROUP_LABEL_HEIGHT + OPTION_GAP;
        }
        prev_idx = cur_i;
        if offs.len < 12 { offs.push(y); }
        y += OPTION_HEIGHT;
        if row + 1 < visible.len { y += OPTION_GAP; }
    }
    return offs, max(OPTION_HEIGHT, y);
}

fn render(ms: MorphSelect&, ui: kui_ui::Ui&, options: const MorphOption[:]) -> kui_ui::El, MorphSelectionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ms.id_str);
    let trig_id = kui_ui::eid_child(base, "morph-trigger");
    let caret_id = kui_ui::eid_child(base, "morph-caret");
    let list_id = kui_ui::eid_child(base, "morph-options");
    let anim_id = kui_ui::eid_child(base, "anim");
    let hi_id = kui_ui::eid_child(base, "hi");

    var ev = MorphSelectionChanged {};

    if ms.open && ms.searchable && ui.was_clicked(caret_id) {
        ms.open = false;
        ms.editor.set_text("");
    } else if (!ms.open || !ms.searchable) && ui.was_clicked(trig_id) {
        ms.open = !ms.open;
        if ms.open {
            ms.editor.set_text("");
            ms.active_row = if ms.selected >= 0 { ms.selected } else { 0 };
            if ms.searchable { ui.set_focus(ms.editor.id, false); }
        }
    }

    var submitted = false;
    if ms.open && ms.searchable {
        let ed_ev = ms.editor.handle_input(ui);
        if ed_ev == kui::EditEvent.Cancelled { ms.open = false; }
        else if ed_ev == kui::EditEvent.Submitted { submitted = true; }
    }
    if ms.open && ui.key_pressed_named("Escape") {
        ms.open = false;
    }

    let query = trim(ms.editor.text_value());
    var visible: i64[..12] = [];
    for i in 0..options.len {
        let opt = options[i];
        if !ms.searchable || query.len == 0
            || contains_ci(opt.label, query)
            || contains_ci(opt.detail, query)
            || contains_ci(opt.group, query)
            || contains_ci(opt.value, query)
        {
            if visible.len < 12 { visible.push(i); }
        }
    }

    // Map active_row to visible row index
    var active_pos: i64 = -1;
    for row in 0..visible.len {
        if visible[row] == ms.active_row { active_pos = row; break; }
    }
    if active_pos < 0 && visible.len > 0 {
        active_pos = 0;
        ms.active_row = visible[0];
    }

    if ms.open && visible.len > 0 {
        if ui.key_pressed_named("Down") {
            let next_pos = (active_pos + 1) % visible.len;
            active_pos = next_pos;
            ms.active_row = visible[next_pos];
        } else if ui.key_pressed_named("Up") {
            let next_pos = (active_pos + visible.len - 1) % visible.len;
            active_pos = next_pos;
            ms.active_row = visible[next_pos];
        } else if (submitted || ui.key_pressed_named("Return")) && active_pos >= 0 {
            let pick = visible[active_pos];
            if !options[pick].disabled {
                if ms.selected != pick {
                    ms.swap_dir = if pick < ms.selected { -1.0 } else { 1.0 };
                    ms.prev_selected = ms.selected;
                    ms.selected = pick;
                    { let rs .= ui.state_of(anim_id); rs.clock.restart(rm); }
                    ev = MorphSelectionChanged { value: options[pick].value, index: pick, changed: true };
                }
                ms.open = false;
                ms.editor.set_text("");
            }
        }
        for row in 0..visible.len {
            let idx = visible[row];
            let oid = kui_ui::eid_index(list_id, idx);
            if !options[idx].disabled && ui.is_hovered(oid) {
                ms.active_row = idx;
                active_pos = row;
            }
            if !options[idx].disabled && ui.was_clicked(oid) {
                if ms.selected != idx {
                    ms.swap_dir = if idx < ms.selected { -1.0 } else { 1.0 };
                    ms.prev_selected = ms.selected;
                    ms.selected = idx;
                    { let rs .= ui.state_of(anim_id); rs.clock.restart(rm); }
                    ev = MorphSelectionChanged { value: options[idx].value, index: idx, changed: true };
                }
                ms.open = false;
                ms.editor.set_text("");
            }
        }
    }

    let offs, content_h = compute_offsets(visible, options);
    let caption: const u8[:] = if ms.selected >= 0 && ms.selected < options.len {
        options[ms.selected].label
    } else if ms.placeholder.len > 0 {
        ms.placeholder
    } else {
        kui::tr(ui, "Select", "选择一项")
    };
    let old_caption: const u8[:] = if ms.prev_selected >= 0 && ms.prev_selected < options.len {
        options[ms.prev_selected].label
    } else {
        caption
    };

    let closed_w = kui_ui::clampf(caption.len * 8.5 + 56.0, 118.0, 220.0);
    let target_w = if ms.open { max(ms.panel_width, closed_w) } else { closed_w };

    var progress: f32 = if ms.open { 1.0 } else { 0.0 };
    var cur_w: f32 = target_w;
    var hi_y: f32 = if active_pos >= 0 && active_pos < offs.len { offs[active_pos] } else { 0.0 };
    var swap_t: f32 = 1.0;
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(progress);
            rs.secondary_slide.reset(target_w);
        }
        rs.primary_slide.duration(if ms.open { 1.0 } else { 0.0 }, if ms.open { 0.34 } else { 0.26 }, rm);
        rs.secondary_slide.duration(target_w, 0.34, rm);
        let p_raw, pa = rs.primary_slide.value(rm);
        let w_raw, wa = rs.secondary_slide.value(rm);
        let age, ca = rs.clock.time(0.28, rm);
        progress = kui_ui::clamp01(p_raw);
        cur_w = w_raw;
        swap_t = if ca { kui_ui::ease(age / 0.28) } else { 1.0 };
        if pa || wa || ca { anim_active = true; }
    }
    {
        let hs .= ui.state_of(hi_id);
        let target_hi: f32 = if active_pos >= 0 && active_pos < offs.len { offs[active_pos] } else { 0.0 };
        if !hs.initialized {
            hs.initialized = true;
            hs.primary_slide.reset(target_hi);
        }
        hs.primary_slide.duration(target_hi, 0.24, rm);
        let h_raw, ha = hs.primary_slide.value(rm);
        hi_y = h_raw;
        if ha { anim_active = true; }
    }
    if anim_active { ui.request_animation_frame(); }

    let list_h = min(content_h + 12.0, 272.0);
    let box_h = TRIGGER_HEIGHT + progress * (list_h + 2.0);

    var label_slot = kui_ui::div(ui)
        .relative().flex_1().min_w(0.0).h(20.0).overflow_hidden()
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).relative().top((1.0 - swap_t) * 6.0 * ms.swap_dir).opacity(swap_t)
                .child(kui_ui::text_el(ui, caption).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    if swap_t < 0.99 {
        label_slot = label_slot.child(
            kui_ui::div(ui).absolute().left(0.0).top(-6.0 * swap_t * ms.swap_dir).opacity(1.0 - swap_t)
                .child(kui_ui::text_el(ui, old_caption).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    var header_left = label_slot;
    if ms.open && ms.searchable {
        let q_val = ms.editor.text_value();
        let focused = ui.is_focused(ms.editor.id);
        var ed_row = kui_ui::div(ui)
            .id_u64(ms.editor.id)
            .role(kgpui::Role.SearchInput)
            .aria_label(ms.label)
            .tab_index(0)
            .flex_1().min_w(0.0).h_full().overflow_hidden()
            .flex_row().items_center().gap(8.0).cursor_text()
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 14.0, p.faint))
            .child(
                kui_ui::text_el(ui, if q_val.len > 0 { q_val } else { ms.editor.placeholder })
                    .text_size(14.0).text_color(if q_val.len > 0 { p.ink } else { p.faint }).whitespace_nowrap()
            );
        if focused {
            ed_row = ed_row.child(kui_ui::div(ui).w(1.5).h(16.0).ml(1.0).bg(p.bright));
        }
        header_left = ed_row;
    }

    let caret = kui_ui::div(ui)
        .id_u64(caret_id)
        .size(20.0).flex_none().rounded(4.0)
        .flex_row().items_center().justify_center().cursor_pointer()
        .child(kui::glyph_icon(ui, if ms.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.faint));

    let header = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.ComboBox)
        .aria_label(ms.label)
        .expanded(ms.open)
        .tab_index(0)
        .w_full().h(TRIGGER_HEIGHT).pl(14.0).pr(12.0).flex_none()
        .flex_row().items_center().justify_between().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(header_left)
        .child(caret);

    var surface = kui_ui::div(ui)
        .id_u64(base)
        .w(cur_w).h(box_h)
        .rounded(r).bg(p.panel)
        .border_1().border_color(if ms.open { p.faint } else { p.line })
        .overflow_hidden()
        .flex_col()
        .child(header);
    if ms.open { surface = surface.shadow_md(); }

    if progress > 0.01 {
        var content = kui_ui::div(ui)
            .relative().w_full()
            .flex_col().gap(OPTION_GAP);

        if active_pos >= 0 && visible.len > 0 {
            content = content.child(
                kui_ui::div(ui)
                    .absolute().left(0.0).right(0.0).top(hi_y).h(OPTION_HEIGHT)
                    .rounded(r).bg(p.ink.opacity(0.065))
            );
        }

        if visible.len == 0 {
            content = content.child(
                kui_ui::div(ui).pt(12.0).px_pad(10.0).pb(14.0).flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No matches", "没有匹配项")).text_size(13.0).text_color(p.faint))
            );
        }

        var prev_idx: i64 = -1;
        for row in 0..visible.len {
            let idx = visible[row];
            let opt = options[idx];
            let grp_changed = prev_idx < 0 || options[prev_idx].group != opt.group;
            if opt.group.len > 0 && grp_changed {
                var grp_hdr = kui_ui::div(ui)
                    .h(GROUP_LABEL_HEIGHT).pt(8.0).pb(4.0).px_pad(10.0)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, opt.group).text_size(12.0).text_color(p.faint).whitespace_nowrap());
                if prev_idx >= 0 { grp_hdr = grp_hdr.mt(4.0); }
                content = content.child(grp_hdr);
            }
            prev_idx = idx;

            let is_sel = ms.selected == idx;
            let is_act = ms.active_row == idx;
            let oid = kui_ui::eid_index(list_id, idx);

            var trailing = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
            if opt.detail.len > 0 {
                trailing = trailing.child(
                    kui_ui::text_el(ui, opt.detail).text_size(12.0).text_color(p.faint).whitespace_nowrap()
                );
            }
            if is_sel {
                trailing = trailing.child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.ink));
            }

            let aria_lbl: u8[>..] = if opt.disabled {
                str(opt.label, " · ", kui::tr(ui, "Disabled", "不可用"))
            } else {
                str(opt.label)
            };
            var row_el = kui_ui::div(ui)
                .id_u64(oid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(aria_lbl)
                .selected(is_sel)
                .tab_index(if opt.disabled { -1 } else { 0 })
                .disabled(opt.disabled)
                .w_full().h(OPTION_HEIGHT).pl(8.0).pr(10.0)
                .flex_row().items_center().justify_between().gap(8.0)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, opt.label)
                        .text_size(14.0).font_medium()
                        .text_color(if is_act || is_sel { p.ink } else { p.secondary })
                        .flex_1().min_w(0.0).truncate()
                )
                .child(trailing);
            if opt.disabled { row_el = row_el.opacity(0.6); }
            content = content.child(row_el);
        }

        let list = kui_ui::div(ui)
            .id_u64(list_id)
            .role(kgpui::Role.ListBox)
            .aria_label(ms.label)
            .w_full().h(list_h).p(6.0)
            .overflow_y_scroll()
            .child(content);

        surface = surface.child(
            kui_ui::div(ui).w_full().opacity(progress)
                .flex_col()
                .child(kui_ui::div(ui).ml(12.0).mr(12.0).h(1.0).bg(p.line))
                .child(list)
        );
    }

    var anchor = kui_ui::div(ui)
        .relative()
        .w(closed_w).h(TRIGGER_HEIGHT);

    if ms.open || progress > 0.01 {
        anchor = anchor.child(
            kui_ui::div(ui).overlay().absolute().left(0.0).top(0.0).child(surface)
        );
    } else {
        anchor = anchor.child(surface);
    }

    return anchor, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:morph-select");
    let st_sid = kui_ui::eid_child(sid, "status");
    let as_sid = kui_ui::eid_child(sid, "assignee");
    let pr_sid = kui_ui::eid_child(sid, "priority");

    let g_open = kui::tr(ui, "Open", "开放");
    let g_closed = kui::tr(ui, "Closed", "已关闭");
    let status_opts: MorphOption[6] = [
        MorphOption { value: "backlog", label: kui::tr(ui, "Backlog", "待处理"), group: g_open },
        MorphOption { value: "todo", label: kui::tr(ui, "To do", "待办"), group: g_open },
        MorphOption { value: "progress", label: kui::tr(ui, "In progress", "进行中"), group: g_open },
        MorphOption { value: "review", label: kui::tr(ui, "In review", "审核中"), group: g_open },
        MorphOption { value: "done", label: kui::tr(ui, "Done", "已完成"), group: g_closed },
        MorphOption { value: "cancelled", label: kui::tr(ui, "Cancelled", "已取消"), group: g_closed },
    ];
    let assignee_opts: MorphOption[5] = [
        MorphOption { value: "jasmine", label: "Jasmine Brooks", detail: kui::tr(ui, "Design", "设计") },
        MorphOption { value: "marcus", label: "Marcus Johnson", detail: kui::tr(ui, "Frontend", "前端") },
        MorphOption { value: "emma", label: "Emma Collins", detail: kui::tr(ui, "Systems", "系统") },
        MorphOption { value: "daniel", label: "Daniel Kim", detail: kui::tr(ui, "Checkout", "结账") },
        MorphOption { value: "none", label: kui::tr(ui, "Unassigned", "未指派") },
    ];
    let priority_opts: MorphOption[4] = [
        MorphOption { value: "urgent", label: kui::tr(ui, "Urgent", "紧急") },
        MorphOption { value: "high", label: kui::tr(ui, "High", "高") },
        MorphOption { value: "medium", label: kui::tr(ui, "Medium", "中") },
        MorphOption { value: "low", label: kui::tr(ui, "Low", "低") },
    ];

    let search_ph = kui::tr(ui, "Search options", "搜索选项");
    var m_status = new("ms-status", kui::tr(ui, "Status", "状态"), true, 240.0, search_ph);
    var m_assignee = new("ms-assignee", kui::tr(ui, "Assignee", "负责人"), false, 240.0, search_ph);
    var m_priority = new("ms-priority", kui::tr(ui, "Priority", "优先级"), false, 220.0, search_ph);

    m_status.editor.set_text(ui.read_text_state(st_sid, ""));
    {
        let s1 .= ui.state_of(st_sid);
        if s1.initialized {
            m_status.open = s1.bool_val;
            m_status.selected = s1.int_val & 0xF;
            m_status.prev_selected = (s1.int_val >> 4) & 0xF;
            m_status.active_row = (s1.int_val >> 8) & 0xF;
            m_status.swap_dir = if s1.float_val < 0.0 { -1.0 } else { 1.0 };
        } else {
            s1.initialized = true;
            m_status.selected = 2; // In progress
            m_status.prev_selected = 2;
            m_status.active_row = 2;
        }
    }
    {
        let s2 .= ui.state_of(as_sid);
        if s2.initialized {
            m_assignee.open = s2.bool_val;
            m_assignee.selected = s2.int_val & 0xF;
            m_assignee.prev_selected = (s2.int_val >> 4) & 0xF;
            m_assignee.active_row = (s2.int_val >> 8) & 0xF;
            m_assignee.swap_dir = if s2.float_val < 0.0 { -1.0 } else { 1.0 };
        } else {
            s2.initialized = true;
            m_assignee.selected = 0; // Jasmine Brooks
            m_assignee.prev_selected = 0;
            m_assignee.active_row = 0;
        }
    }
    {
        let s3 .= ui.state_of(pr_sid);
        if s3.initialized {
            m_priority.open = s3.bool_val;
            m_priority.selected = s3.int_val & 0xF;
            m_priority.prev_selected = (s3.int_val >> 4) & 0xF;
            m_priority.active_row = (s3.int_val >> 8) & 0xF;
            m_priority.swap_dir = if s3.float_val < 0.0 { -1.0 } else { 1.0 };
        } else {
            s3.initialized = true;
            m_priority.selected = 1; // High
            m_priority.prev_selected = 1;
            m_priority.active_row = 1;
        }
    }

    let was_open_0 = m_status.open;
    let was_open_1 = m_assignee.open;
    let was_open_2 = m_priority.open;

    let el_status, _ = m_status.render(ui, status_opts);
    let el_assignee, _ = m_assignee.render(ui, assignee_opts);
    let el_priority, _ = m_priority.render(ui, priority_opts);

    // Ensure at most one morph select is open at a time
    if !was_open_0 && m_status.open { m_assignee.open = false; m_priority.open = false; }
    else if !was_open_1 && m_assignee.open { m_status.open = false; m_priority.open = false; }
    else if !was_open_2 && m_priority.open { m_status.open = false; m_assignee.open = false; }

    ui.write_text_state(st_sid, m_status.editor.text_value());
    {
        let s1 .= ui.state_of(st_sid);
        s1.bool_val = m_status.open;
        s1.int_val = (m_status.selected & 0xF) | ((m_status.prev_selected & 0xF) << 4) | ((m_status.active_row & 0xF) << 8);
        s1.float_val = m_status.swap_dir;
    }
    {
        let s2 .= ui.state_of(as_sid);
        s2.bool_val = m_assignee.open;
        s2.int_val = (m_assignee.selected & 0xF) | ((m_assignee.prev_selected & 0xF) << 4) | ((m_assignee.active_row & 0xF) << 8);
        s2.float_val = m_assignee.swap_dir;
    }
    {
        let s3 .= ui.state_of(pr_sid);
        s3.bool_val = m_priority.open;
        s3.int_val = (m_priority.selected & 0xF) | ((m_priority.prev_selected & 0xF) << 4) | ((m_priority.active_row & 0xF) << 8);
        s3.float_val = m_priority.swap_dir;
    }

    let row0 = kui_ui::div(ui).w_full().py_pad(10.0)
        .flex_row().items_center().gap(12.0)
        .child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).text_size(13.0).text_color(p.secondary).whitespace_nowrap()))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(el_status));

    let row1 = kui_ui::div(ui).w_full().py_pad(10.0).border_t_1().border_color(p.line)
        .flex_row().items_center().gap(12.0)
        .child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Assignee", "负责人")).text_size(13.0).text_color(p.secondary).whitespace_nowrap()))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(el_assignee));

    let row2 = kui_ui::div(ui).w_full().py_pad(10.0).border_t_1().border_color(p.line)
        .flex_row().items_center().gap(12.0)
        .child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Priority", "优先级")).text_size(13.0).text_color(p.secondary).whitespace_nowrap()))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(el_priority));

    let w_cap = min(500.0, max(300.0, ui.viewport_w - 32.0));
    kui_ui::div(ui)
        .w(w_cap).max_w(500.0).pb(56.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full().p(20.0)
                .rounded(r).bg(p.panel).border_1().border_color(p.line)
                .flex_col().gap(4.0)
                .child(
                    kui_ui::div(ui).w_full().pb(14.0).mb(4.0).border_b_1().border_color(p.line)
                        .flex_col().gap(5.0)
                        .child(kui_ui::text_el(ui, "KUI-418").text_size(11.5).font_mono().text_color(p.faint))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Checkout button stalls on Safari 17", "Safari 17 上结账按钮偶发卡顿"))
                                .text_size(16.0).font_semibold().text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Apple Pay sheet closes without resolving the payment promise when shipping address changes.",
                                    "修改收货地址后关闭 Apple Pay 面板时，支付状态未能及时恢复。"
                                )
                            ).text_size(13.0).line_height(19.0).text_color(p.secondary)
                        )
                )
                .child(row0)
                .child(row1)
                .child(row2)
        )
}
