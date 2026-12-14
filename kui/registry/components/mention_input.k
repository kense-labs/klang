// MentionInput — Compose updates with keyboard-selectable people (@) and channel (#) mentions.
// Source-to-source pure-K translation of KUI registry/src/components/mention_input.rs and apps/story/src/family_story/forms.rs.

namespace kui_mention_input;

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

struct Mention {
    id: const u8[:],
    label: const u8[:],
    trigger: u8,
    detail_en: const u8[:] = "",
    detail_zh: const u8[:] = "",
}

enum MentionEvent {
    None,
    Picked,
    Submitted,
}

struct MentionToken {
    id: const u8[:],
    label: const u8[:],
    trigger: u8,
    start: i64,
    end: i64,
}

struct MentionValue {
    text: u8[..256] = [],
    mention_count: i64 = 0,
}

struct MentionInput {
    id_str: const u8[:],
    editor: kui::Editor = kui::Editor { id: 0, .. },
    items: Mention[..16] = [],
    tokens: MentionToken[..16] = [],
    matches: i64[..8] = [],
    span_active: bool = false,
    span_start: i64 = 0,
    span_end: i64 = 0,
    span_trigger: u8 = '@',
    active: i64 = 0,
    dismissed: bool = false,
    dismissed_start: i64 = -1,
    highlight: kui_ui::Slide = kui_ui::Slide {},
    posted: u8[..256][..6] = [],
}

fn lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn starts_with_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..needle.len {
        if lower_ascii(hay[i]) != lower_ascii(needle[i]) { return false; }
    }
    true
}

fn word_starts_with_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    var at_word = true;
    for i in 0..hay.len {
        if hay[i] == ' ' {
            at_word = true;
        } else if at_word {
            at_word = false;
            if i + needle.len <= hay.len && starts_with_ci(hay[i..hay.len], needle) {
                return true;
            }
        }
    }
    false
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn is_trigger_boundary(c: u8) -> bool {
    c == ' ' || c == '\n' || c == '\t' || c == '(' || c == '[' || c == '{' || c == '"' || c == '\''
}

fn avatar_el(ui: kui_ui::Ui&, i: i64) -> kui_ui::El {
    let starts: u32[6] = [0x7c57de, 0x48d9a1, 0x5de67c, 0x66bb60, 0x58b8d9, 0xe575b3];
    let ends: u32[6] = [0xecca56, 0xf560a3, 0xdb69dc, 0xab79ca, 0xe9c86e, 0x63c7cc];
    let idx = i % 6;
    kui_ui::div(ui)
        .size(28.0)
        .flex_none()
        .rounded_full()
        .bg_gradient(kui_ui::rgb(starts[idx]), kui_ui::rgb(ends[idx]), 0.61)
}

fn sync_matches(mi: MentionInput&, ui: const kui_ui::Ui&) {
    let txt = mi.editor.text_value();
    let pos = txt.len;
    mi.span_active = false;
    mi.matches.resize(0);

    // Scan backwards from caret for '@' or '#' without intervening whitespace
    var trig_idx: i64 = -1;
    var trig_ch: u8 = 0;
    var i = pos - 1;
    while i >= 0 {
        let ch = txt[i];
        if ch == ' ' || ch == '\n' || ch == '\t' { break; }
        if ch == '@' || ch == '#' {
            trig_idx = i;
            trig_ch = ch;
            break;
        }
        i -= 1;
    }

    if trig_idx >= 0 {
        let boundary_ok = trig_idx == 0 || is_trigger_boundary(txt[trig_idx - 1]);
        var inside_token = false;
        for t in 0..mi.tokens.len {
            if mi.tokens[t].start <= trig_idx && mi.tokens[t].end >= pos {
                inside_token = true;
                break;
            }
        }
        if boundary_ok && !inside_token {
            if mi.dismissed && mi.dismissed_start == trig_idx {
                return;
            }
            mi.dismissed = false;
            mi.span_active = true;
            mi.span_start = trig_idx;
            mi.span_end = pos;
            mi.span_trigger = trig_ch;
            let q = txt[(trig_idx + 1)..pos];

            // Collect matches ranked 0..3 like upstream
            for rank in 0..4 {
                for j in 0..mi.items.len {
                    if mi.matches.len >= 6 { break; }
                    let it = mi.items[j];
                    if it.trigger != trig_ch { continue; }
                    let detail = kui::tr(ui, it.detail_en, it.detail_zh);
                    var r_hit: i64 = -1;
                    if starts_with_ci(it.label, q) { r_hit = 0; }
                    else if word_starts_with_ci(it.label, q) || starts_with_ci(it.id, q) { r_hit = 1; }
                    else if contains_ci(it.label, q) || contains_ci(it.id, q) { r_hit = 2; }
                    else if contains_ci(detail, q) { r_hit = 3; }
                    if r_hit == rank {
                        mi.matches.push(j);
                    }
                }
            }
            if mi.active >= mi.matches.len { mi.active = 0; }
        }
    } else {
        mi.dismissed = false;
    }
}

fn pick_item(mi: MentionInput&, item_idx: i64, ui: kui_ui::Ui&) {
    if !mi.span_active || item_idx < 0 || item_idx >= mi.items.len { return; }
    let item = mi.items[item_idx];
    let cur = mi.editor.text_value();
    var next: u8[..256] = [];
    let prefix_len = min(mi.span_start, cur.len);
    if prefix_len > 0 { next.append(cur[0..prefix_len]); }
    let tok_start = next.len;
    if next.len < 256 { next.push(item.trigger); }
    let label_room = min(256 - next.len, item.label.len);
    if label_room > 0 { next.append(item.label[0..label_room]); }
    let tok_end = next.len;
    if next.len < 256 { next.push(' '); }
    if mi.span_end < cur.len {
        let rest_room = min(256 - next.len, cur.len - mi.span_end);
        if rest_room > 0 { next.append(cur[mi.span_end..(mi.span_end + rest_room)]); }
    }
    mi.editor.set_text(next);
    if mi.tokens.len < 16 {
        mi.tokens.push(MentionToken {
            id: item.id,
            label: item.label,
            trigger: item.trigger,
            start: tok_start,
            end: tok_end,
        });
    }
    mi.span_active = false;
    mi.matches.resize(0);
    mi.active = 0;
    ui.set_focus(mi.editor.id, false);
}

fn trigger_insert(mi: MentionInput&, kind: u8, ui: kui_ui::Ui&) {
    mi.dismissed = false;
    let cur = mi.editor.text_value();
    var next: u8[..256] = [];
    if cur.len > 0 { next.append(cur); }
    if next.len > 0 && !is_trigger_boundary(next[next.len - 1]) && next.len < 256 {
        next.push(' ');
    }
    if next.len < 256 { next.push(kind); }
    mi.editor.set_text(next);
    ui.set_focus(mi.editor.id, false);
    mi.sync_matches(ui);
}

fn post_update(mi: MentionInput&, ui: kui_ui::Ui&) -> bool {
    let cur = mi.editor.text_value();
    var has_nonspace = false;
    for b in cur {
        if b != ' ' && b != '\t' && b != '\n' { has_nonspace = true; break; }
    }
    if !has_nonspace { return false; }
    var msg: u8[..256] = [];
    msg.append(cur);
    if mi.posted.len >= 6 {
        for i in 0..5 { mi.posted[i] = mi.posted[i + 1]; }
        mi.posted[5] = msg;
    } else {
        mi.posted.push(msg);
    }
    mi.tokens.resize(0);
    mi.editor.set_text("");
    mi.span_active = false;
    mi.matches.resize(0);
    ui.set_focus(mi.editor.id, false);
    true
}

fn render_rich_composer_text(mi: const MentionInput&, ui: kui_ui::Ui&, p: kui::Paint, focused: bool) -> kui_ui::El {
    let txt = mi.editor.text_value();
    if txt.len == 0 {
        var row = kui_ui::div(ui).flex_row().items_center().w_full();
        if focused {
            row = row.child(kui_ui::div(ui).w(1.5).h(18.0).mr(2.0).bg(p.bright));
        }
        return row.child(
            kui_ui::text_el(ui, mi.editor.placeholder)
                .text_size(15.0)
                .text_color(p.faint)
        );
    }
    // Render inline text with highlighted mention pills where tokens exist
    var line = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(2.0);
    var cursor: i64 = 0;
    for t in 0..mi.tokens.len {
        let tok = mi.tokens[t];
        if tok.start < cursor || tok.end > txt.len { continue; }
        if tok.start > cursor {
            line = line.child(
                kui_ui::text_el(ui, txt[cursor..tok.start])
                    .text_size(15.0)
                    .text_color(p.ink)
            );
        }
        let pill_bg = p.ink.opacity(if tok.trigger == '@' { 0.12 } else { 0.07 });
        line = line.child(
            kui_ui::div(ui)
                .px_pad(5.0)
                .py_pad(1.0)
                .rounded(5.0)
                .bg(pill_bg)
                .child(
                    kui_ui::text_el(ui, txt[tok.start..tok.end])
                        .text_size(14.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );
        cursor = tok.end;
    }
    if cursor < txt.len {
        line = line.child(
            kui_ui::text_el(ui, txt[cursor..txt.len])
                .text_size(15.0)
                .text_color(p.ink)
        );
    }
    if focused {
        line = line.child(kui_ui::div(ui).w(1.5).h(18.0).bg(p.bright));
    }
    line
}

fn render(mi: MentionInput&, ui: kui_ui::Ui&) -> kui_ui::El, MentionEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(mi.id_str);
    let trig_at_id = kui_ui::eid_child(base, "trigger-at");
    let trig_hash_id = kui_ui::eid_child(base, "trigger-hash");
    let post_id = kui_ui::eid_child(base, "post");
    var out_ev = MentionEvent.None;

    mi.editor.placeholder = kui::tr(ui, "Share an update, @ to mention", "分享动态，输入 @ 提及成员");

    // Handle trigger toolbar clicks
    if ui.was_clicked(trig_at_id) {
        mi.trigger_insert('@', ui);
    }
    if ui.was_clicked(trig_hash_id) {
        mi.trigger_insert('#', ui);
    }

    // Handle keyboard navigation when suggestion list is open
    var consumed_key = false;
    if ui.is_focused(mi.editor.id) && mi.span_active && mi.matches.len > 0 {
        if ui.key_pressed_named("Up") {
            let n = mi.matches.len;
            mi.active = (mi.active + n - 1) % n;
            consumed_key = true;
        } else if ui.key_pressed_named("Down") {
            let n = mi.matches.len;
            mi.active = (mi.active + 1) % n;
            consumed_key = true;
        } else if ui.key_pressed_named("Tab") || ui.key_pressed_named("Return") {
            mi.pick_item(mi.matches[mi.active], ui);
            out_ev = MentionEvent.Picked;
            consumed_key = true;
        } else if ui.key_pressed_named("Escape") {
            mi.dismissed = true;
            mi.dismissed_start = mi.span_start;
            mi.span_active = false;
            mi.matches.resize(0);
            consumed_key = true;
        }
    }

    if !consumed_key {
        let ed_ev = mi.editor.handle_input(ui);
        if ed_ev == kui::EditEvent.Changed {
            // Reconcile tokens if text shrank past token end
            var kept: MentionToken[..16] = [];
            let cur_len = mi.editor.text_value().len;
            for t in 0..mi.tokens.len {
                if mi.tokens[t].end <= cur_len { kept.push(mi.tokens[t]); }
            }
            mi.tokens = kept;
            mi.sync_matches(ui);
        } else if ed_ev == kui::EditEvent.Submitted {
            if mi.post_update(ui) { out_ev = MentionEvent.Submitted; }
        } else if ed_ev == kui::EditEvent.Cancelled {
            mi.dismissed = true;
            mi.dismissed_start = mi.span_start;
            mi.span_active = false;
            mi.matches.resize(0);
        }
    }

    // Check clicks on suggestion rows
    if mi.span_active {
        for pos in 0..mi.matches.len {
            let item_idx = mi.matches[pos];
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "mention-opt"), item_idx);
            if ui.was_clicked(opt_id) {
                mi.pick_item(item_idx, ui);
                out_ev = MentionEvent.Picked;
                break;
            }
            if ui.is_hovered(opt_id) && mi.active != pos {
                mi.active = pos;
            }
        }
    }

    if ui.was_clicked(post_id) {
        if mi.post_update(ui) { out_ev = MentionEvent.Submitted; }
    }

    let focused = ui.is_focused(mi.editor.id);
    let txt = mi.editor.text_value();
    var blank = true;
    for b in txt {
        if b != ' ' && b != '\t' && b != '\n' { blank = false; break; }
    }

    let field_box = kui_ui::div(ui)
        .id_u64(mi.editor.id)
        .role(kgpui::Role.TextInput)
        .aria_label(kui::tr(ui, "Write an update", "撰写动态"))
        .tab_index(0)
        .w_full()
        .min_h(52.0)
        .px_pad(14.0)
        .py_pad(11.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if focused { p.faint } else { p.line })
        .cursor_text()
        .flex_row()
        .items_start()
        .child(mi.render_rich_composer_text(ui, p, focused));

    let at_lbl = kui::tr(ui, "Mention someone", "提及成员");
    let hash_lbl = kui::tr(ui, "Add a channel", "添加频道");
    let post_lbl = kui::tr(ui, "Post", "发布");

    let at_btn = kui_ui::div(ui)
        .id_u64(trig_at_id)
        .role(kgpui::Role.Button)
        .aria_label(at_lbl)
        .tab_index(0)
        .flex_none()
        .size(34.0)
        .rounded(r)
        .bg(if mi.span_active && mi.span_trigger == '@' { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, "@").text_size(17.0).text_color(p.secondary));

    let hash_btn = kui_ui::div(ui)
        .id_u64(trig_hash_id)
        .role(kgpui::Role.Button)
        .aria_label(hash_lbl)
        .tab_index(0)
        .flex_none()
        .size(34.0)
        .rounded(r)
        .bg(if mi.span_active && mi.span_trigger == '#' { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, "#").text_size(17.0).text_color(p.secondary));

    var post_btn = kui_ui::div(ui)
        .id_u64(post_id)
        .role(kgpui::Role.Button)
        .aria_label(post_lbl)
        .tab_index(if blank { -1 } else { 0 })
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .gap(6.0)
        .rounded(r)
        .bg(if blank { p.stage } else { p.bright })
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, post_lbl).text_size(13.0).font_medium().text_color(if blank { p.faint } else { p.inverse }).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "↑").text_size(15.0).text_color(if blank { p.faint } else { p.inverse }));
    if !blank { post_btn = post_btn.cursor_pointer().focus_ring(p.focus); }

    let bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(at_btn)
        .child(hash_btn)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .ml(6.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Enter to post", "回车发布"))
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        )
        .child(post_btn);

    let composer_card = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .gap(8.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(field_box)
        .child(bar);

    var out = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(522.0)
        .flex_col()
        .gap(8.0)
        .child(composer_card);

    // Mention suggestion popup panel
    if mi.span_active {
        mi.highlight.duration(mi.active, 0.24, rm);
        let hv, ha = mi.highlight.value(rm);
        if ha { ui.request_animation_frame(); }

        var list = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "mention-results"))
            .role(kgpui::Role.ListBox)
            .aria_label(kui::tr(ui, "Mention suggestions", "提及候选项"))
            .w(280.0)
            .max_w(320.0)
            .p(6.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .flex_col()
            .gap(2.0);

        if mi.matches.len == 0 {
            list = list.child(
                kui_ui::div(ui)
                    .p(10.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No matches", "没有匹配结果")).text_size(12.5).text_color(p.faint))
            );
        } else {
            let _ = hv;
            for pos in 0..mi.matches.len {
                let item_idx = mi.matches[pos];
                let item = mi.items[item_idx];
                let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "mention-opt"), item_idx);
                let is_act = mi.active == pos;
                let detail = kui::tr(ui, item.detail_en, item.detail_zh);

                let leading = if item.trigger == '@' {
                    avatar_el(ui, item_idx)
                } else {
                    kui_ui::div(ui)
                        .size(28.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.stage)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::text_el(ui, "#").text_size(16.0).font_semibold().text_color(p.secondary))
                };

                var info = kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(1.0)
                    .child(
                        kui_ui::text_el(ui, item.label)
                            .text_size(13.5)
                            .font_medium()
                            .text_color(p.ink)
                            .truncate()
                    );
                if detail.len > 0 {
                    info = info.child(
                        kui_ui::text_el(ui, detail)
                            .text_size(12.0)
                            .text_color(p.faint)
                            .truncate()
                    );
                }

                let opt = kui_ui::div(ui)
                    .id_u64(opt_id)
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(item.label)
                    .selected(is_act)
                    .tab_index(0)
                    .w_full()
                    .h(48.0)
                    .px_pad(9.0)
                    .gap(10.0)
                    .rounded(r)
                    .bg(if is_act { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(leading)
                    .child(info);
                list = list.child(opt);
            }
        }
        out = out.child(list);
    }

    // Recent posted updates
    if mi.posted.len > 0 {
        let start_p = if mi.posted.len > 3 { mi.posted.len - 3 } else { 0 };
        for i in start_p..mi.posted.len {
            out = out.child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(470.0)
                    .px_pad(14.0)
                    .py_pad(10.0)
                    .rounded(r)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .child(kui_ui::text_el(ui, mi.posted[i]).text_size(13.5).text_color(p.ink))
            );
        }
    }

    return out, out_ev;
}

var mi_demos: MentionInput[24] = [MentionInput { id_str: "mention-input", .. }; 24];

fn init_demo_roster(mi: MentionInput&) {
    mi.id_str = "mention-input";
    mi.editor = kui::editor_new("mention-input-ed", kui::InputMode.InlineMulti, "Share an update, @ to mention");
    mi.highlight = kui_ui::slide_snappy(0.0);
    mi.items.resize(0);
    mi.items.push(Mention { id: "emma", label: "Emma Collins", trigger: '@', detail_en: "Product designer", detail_zh: "产品设计师" });
    mi.items.push(Mention { id: "marcus", label: "Marcus Johnson", trigger: '@', detail_en: "Frontend engineer", detail_zh: "前端工程师" });
    mi.items.push(Mention { id: "jasmine", label: "Jasmine Brooks", trigger: '@', detail_en: "Design lead", detail_zh: "设计负责人" });
    mi.items.push(Mention { id: "olivia", label: "Olivia Bennett", trigger: '@', detail_en: "Platform engineer", detail_zh: "平台工程师" });
    mi.items.push(Mention { id: "sofia", label: "Sofia Ramirez", trigger: '@', detail_en: "Operations lead", detail_zh: "运营负责人" });
    mi.items.push(Mention { id: "ryan", label: "Ryan Sullivan", trigger: '@', detail_en: "Account executive", detail_zh: "客户经理" });
    mi.items.push(Mention { id: "launch", label: "launch", trigger: '#', detail_en: "Release planning", detail_zh: "发布计划" });
    mi.items.push(Mention { id: "design", label: "design", trigger: '#', detail_en: "Design reviews", detail_zh: "设计评审" });
    mi.items.push(Mention { id: "engineering", label: "engineering", trigger: '#', detail_en: "Engineering updates", detail_zh: "工程动态" });
    mi.items.push(Mention { id: "general", label: "general", trigger: '#', detail_en: "Workspace announcements", detail_zh: "工作区公告" });
    mi.editor.set_text("");
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_mi .= mi_demos[ui.preview_slot];
    let session .= ui.state_of(kui_ui::eid_hash("demo:mention_input:session"));
    if !session.initialized {
        session.initialized = true;
        g_mi = MentionInput { id_str: "mention-input", .. };
        init_demo_roster(g_mi);
        g_mi.sync_matches(ui);
    }
    let el, _ = g_mi.render(ui);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(el)
}
