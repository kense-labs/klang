// TagInput — Token entry with composition-safe input, animated chips, and explicit two-step Backspace removal.
// Source-to-source pure-K translation of KUI registry/src/components/tag_input.rs and apps/story/src/family_story/forms.rs.

namespace kui_tag_input;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.form_chrome;
import primitives.glyph;

struct ChipMotion {
    label: u8[..48] = [],
    presence: kui_ui::Slide = kui_ui::Slide {},
    present: bool = true,
}

struct TagsChanged {
    count: i64 = 0,
}

struct TagInput {
    id_str: const u8[:],
    label: const u8[:] = "",
    values: u8[..48][..24] = [],
    visible: ChipMotion[..32] = [],
    draft: kui::Editor = kui::Editor { id: 0, .. },
    armed: bool = false,
    error: const u8[:] = "",
    max_tags: i64 = 20,
}

fn chip_motion_new(s: const u8[:], present: bool) -> ChipMotion {
    var cm = ChipMotion {
        presence: kui_ui::slide_snappy(if present { 1.0 } else { 0.0 }),
        present: present,
        ..
    };
    let n = min(s.len, 48);
    if n > 0 { cm.label.append(s[0..n]); }
    cm
}

fn eq_ignore_ascii_case(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

fn has_tag_ci(ti: const TagInput&, s: const u8[:]) -> bool {
    for i in 0..ti.values.len {
        if eq_ignore_ascii_case(ti.values[i], s) { return true; }
    }
    false
}

fn find_tag_exact(ti: const TagInput&, s: const u8[:]) -> i64 {
    for i in 0..ti.values.len {
        if ti.values[i] == s { return i; }
    }
    -1
}

fn new(id_str: const u8[:], label: const u8[:]) -> TagInput {
    TagInput {
        id_str: id_str,
        label: label,
        draft: kui::editor_new(str(id_str, "-draft"), kui::InputMode.Single, "Add a tag…"),
        max_tags: 20,
        ..
    }
}

fn push_tag_raw(ti: TagInput&, s: const u8[:], animate: bool = false) {
    if ti.values.len >= ti.max_tags { return; }
    var buf: u8[..48] = [];
    let n = min(s.len, 48);
    if n > 0 { buf.append(s[0..n]); }
    ti.values.push(buf);
    var found = false;
    for i in 0..ti.visible.len {
        if ti.visible[i].label == buf {
            ti.visible[i].present = true;
            found = true;
            break;
        }
    }
    if !found && ti.visible.len < 32 {
        ti.visible.push(chip_motion_new(buf, !animate));
    }
}

fn with_tags(ti: TagInput, tags: const u8[:][:]) -> TagInput {
    var out = ti;
    for t in tags {
        out.push_tag_raw(t, false);
    }
    out
}

fn remove_at(ti: TagInput&, idx: i64) -> bool {
    if idx < 0 || idx >= ti.values.len { return false; }
    for i in idx..(ti.values.len - 1) {
        ti.values[i] = ti.values[i + 1];
    }
    ti.values.resize(ti.values.len - 1);
    ti.armed = false;
    ti.error = "";
    true
}

fn add_from_draft(ti: TagInput&, ui: const kui_ui::Ui&) -> bool {
    let raw = ti.draft.text_value();
    var changed = false;
    ti.error = "";
    var start: i64 = 0;
    var i: i64 = 0;
    while i <= raw.len {
        let is_ascii_comma = i < raw.len && raw[i] == ',';
        let is_cjk_comma = i + 2 < raw.len && raw[i] == 0xEF && raw[i + 1] == 0xBC && raw[i + 2] == 0x8C;
        if i == raw.len || is_ascii_comma || is_cjk_comma {
            var lo = start;
            var hi = i;
            while lo < hi && (raw[lo] == ' ' || raw[lo] == '\t') { lo += 1; }
            while hi > lo && (raw[hi - 1] == ' ' || raw[hi - 1] == '\t') { hi -= 1; }
            if hi > lo {
                let seg = raw[lo..hi];
                if ti.has_tag_ci(seg) {
                    ti.error = kui::tr(ui, "Tag already exists", "标签已存在");
                } else if ti.values.len >= ti.max_tags {
                    ti.error = kui::tr(ui, "Tag limit reached", "已达到标签上限");
                    break;
                } else {
                    ti.push_tag_raw(seg, true);
                    changed = true;
                }
            }
            if is_cjk_comma {
                i += 3;
                start = i;
            } else {
                i += 1;
                start = i;
            }
        } else {
            i += 1;
        }
    }
    if changed {
        ti.draft.set_text("");
    }
    changed
}

fn ends_with_comma(s: const u8[:]) -> bool {
    if s.len >= 1 && s[s.len - 1] == ',' { return true; }
    if s.len >= 3 && s[s.len - 3] == 0xEF && s[s.len - 2] == 0xBC && s[s.len - 1] == 0x8C { return true; }
    false
}

fn render(ti: TagInput&, ui: kui_ui::Ui&) -> kui_ui::El, TagsChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ti.id_str);
    ti.draft.placeholder = kui::tr(ui, "Add a tag…", "添加标签…");

    // Two-step Backspace removal when draft is empty
    let draft_focused = ui.is_focused(ti.draft.id);
    if draft_focused && ti.draft.text_value().len == 0 && ti.values.len > 0 && ui.key_pressed_named("Backspace") {
        if ti.armed {
            ti.remove_at(ti.values.len - 1);
        } else {
            ti.armed = true;
        }
    } else {
        let ev = ti.draft.handle_input(ui);
        if ev == kui::EditEvent.Submitted {
            ti.add_from_draft(ui);
        } else if ev == kui::EditEvent.Changed {
            if ends_with_comma(ti.draft.text_value()) {
                ti.add_from_draft(ui);
            }
            ti.armed = false;
        }
    }

    // Check remove clicks on chips
    for idx in 0..ti.visible.len {
        let rm_id = kui_ui::eid_child(base, str("rm-", ti.visible[idx].label));
        if ui.was_clicked(rm_id) {
            let pos = ti.find_tag_exact(ti.visible[idx].label);
            if pos >= 0 { ti.remove_at(pos); }
        }
    }

    // Update chip presence animations and prune hidden chips
    var anim = false;
    var keep: ChipMotion[..32] = [];
    for idx in 0..ti.visible.len {
        var cm = ti.visible[idx];
        let is_present = ti.find_tag_exact(cm.label) >= 0;
        cm.present = is_present;
        cm.presence.duration(if is_present { 1.0 } else { 0.0 }, 0.30, rm);
        let pv, pa = cm.presence.value(rm);
        if pa { anim = true; }
        if is_present || pv > 0.01 {
            keep.push(cm);
        }
    }
    ti.visible = keep;
    if anim { ui.request_animation_frame(); }

    var line = kui_ui::div(ui)
        .w_full()
        .min_h(44.0)
        .p(5.0)
        .gap(4.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if draft_focused { p.faint } else { p.line })
        .flex_row()
        .flex_wrap()
        .items_center();

    let rm_prefix = kui::tr(ui, "Remove", "移除");
    for idx in 0..ti.visible.len {
        let pv, _ = ti.visible[idx].presence.value(rm);
        let amount = kui_ui::clamp01(pv);
        let pos = ti.find_tag_exact(ti.visible[idx].label);
        let is_armed_last = ti.armed && pos >= 0 && pos == ti.values.len - 1;
        let chip_bg = if is_armed_last { p.bright } else { p.hover };
        let chip_fg = if is_armed_last { p.inverse } else { p.ink };
        let rm_id = kui_ui::eid_child(base, str("rm-", ti.visible[idx].label));
        let rm_aria = str(rm_prefix, " ", ti.visible[idx].label);

        let chip = kui_ui::div(ui)
            .flex_none()
            .h(24.0)
            .pl(8.0)
            .pr(2.0)
            .gap(2.0)
            .rounded(r)
            .bg(chip_bg)
            .opacity(amount)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, ti.visible[idx].label)
                    .text_size(13.0)
                    .text_color(chip_fg)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(rm_id)
                    .role(kgpui::Role.Button)
                    .aria_label(rm_aria)
                    .tab_index(0)
                    .size(23.0)
                    .rounded(kui::surface_radius())
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, chip_fg))
            );
        line = line.child(chip);
    }

    let draft_txt = ti.draft.text_value();
    let draft_empty = draft_txt.len == 0;
    var draft_el = kui_ui::div(ui)
        .id_u64(ti.draft.id)
        .role(kgpui::Role.TextInput)
        .aria_label(ti.label)
        .tab_index(0)
        .h(30.0)
        .min_w(100.0)
        .flex_1()
        .px_pad(6.0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, if draft_empty { ti.draft.placeholder } else { draft_txt })
                .text_size(14.0)
                .text_color(if draft_empty { p.faint } else { p.ink })
                .whitespace_nowrap()
        );
    if draft_focused {
        draft_el = draft_el.child(kui_ui::div(ui).w(1.5).h(16.0).ml(1.0).bg(p.bright));
    }
    line = line.child(draft_el);

    let hint_txt = if ti.error.len > 0 {
        ti.error
    } else {
        kui::tr(
            ui,
            "Enter adds a tag. Backspace twice removes the last tag.",
            "回车添加标签，连按两次退格删除最后一个标签。",
        )
    };
    let hint_col = if ti.error.len > 0 { p.danger } else { p.faint };

    let root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(420.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, ti.label)
                .text_size(14.0).line_height(20.0)
                .text_color(p.ink)
        )
        .child(line)
        .child(
            kui_ui::text_el(ui, hint_txt)
                .text_size(12.0).line_height(17.0)
                .text_color(hint_col)
        );
    return root, TagsChanged { count: ti.values.len };
}

var tag_input_demos: TagInput[24] = [TagInput { id_str: "tag-input", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_tag_input .= tag_input_demos[ui.preview_slot];
    let session .= ui.state_of(kui_ui::eid_hash("demo:tag_input:session"));
    if !session.initialized {
        session.initialized = true;
        g_tag_input = new("tag-input", "Project tags");
        g_tag_input.push_tag_raw("release", false);
        g_tag_input.push_tag_raw("web", false);
    }
    g_tag_input.label = kui::tr(ui, "Project tags", "项目标签");
    let el, _ = g_tag_input.render(ui);

    el
}
