// PromptLibrary — Saved prompt template library with inline {variable} chips and live assembled preview.
// Source-to-source pure-K port of KUI registry/src/components/prompt_library.rs.

namespace kui_prompt_library;

import std;
import math;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

/// Color tone for a template category pill in `PromptLibrary`.
enum PromptCategoryTone {
    Blue,
    Violet,
    Amber,
    Green,
    Red,
    Gray,
}

fn tone_bg(tone: PromptCategoryTone, p: kui::ProPalette) -> kgpui::Hsla {
    match tone {
        Blue => p.accent_soft,
        Violet => p.purple.opacity(0.15),
        Amber => p.amber_soft,
        Green => p.green_soft,
        Red => p.red_soft,
        Gray => p.chip,
    }
}

fn tone_fg(tone: PromptCategoryTone, p: kui::ProPalette) -> kgpui::Hsla {
    match tone {
        Blue => p.blue,
        Violet => p.purple,
        Amber => p.amber_ink,
        Green => p.green_ink,
        Red => p.red_ink,
        Gray => p.text,
    }
}

/// Optional metadata and default value for one `{variable}` inside a `PromptTemplate`.
struct PromptVariableSpec {
    name: u8[..48] = [],
    default_value: u8[..96] = [],
    has_default: bool = false,
}

/// Saved prompt template containing `{variable}` placeholders in `body`.
struct PromptTemplate {
    id: u8[..32] = [],
    title: u8[..96] = [],
    title_zh: u8[..96] = [],
    category: u8[..32] = [],
    category_zh: u8[..32] = [],
    tone: PromptCategoryTone = PromptCategoryTone.Blue,
    body: u8[..256] = [],
    var_count: i64 = 0,
    var_specs: PromptVariableSpec[6] = [PromptVariableSpec { .. }; 6],
}

/// Parsed segment of a `PromptTemplate` body.
enum PromptSegmentKind {
    Literal,
    Variable,
}

struct PromptSegment {
    kind: PromptSegmentKind = PromptSegmentKind.Literal,
    text: u8[..160] = [],
}

/// Typed events emitted by `PromptLibrary`.
enum PromptLibraryEvent {
    None,
    Selected,
    VariableChanged,
    Copied,
    Used,
}

struct VarEditorEntry {
    tpl_idx: i64 = 0,
    var_name: u8[..48] = [],
    value: u8[..96] = [],
    editor: kui::Editor = kui::Editor { .. },
}

fn set_u8_32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 32);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_48(dst: u8[..48]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 48);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 96);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_160(dst: u8[..160]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 160);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_256(dst: u8[..256]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 256);
    for i in 0..n { dst.push(src[i]); }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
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

fn is_var_char(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
}

fn is_trimmed_nonempty(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] != ' ' && s[i] != '\t' && s[i] != '\n' { return true; }
    }
    false
}

fn sample_for_variable(name: const u8[:]) -> const u8[:] {
    if bytes_eq(name, "product") { return "KUI"; }
    if bytes_eq(name, "version") { return "v2.4"; }
    if bytes_eq(name, "audience") { return "design engineers"; }
    if bytes_eq(name, "tone") { return "clear and concise"; }
    if bytes_eq(name, "length") { return "150 words"; }
    if bytes_eq(name, "team") { return "platform team"; }
    if bytes_eq(name, "language") { return "Rust"; }
    if bytes_eq(name, "error") { return "borrowed value does not live long enough"; }
    if bytes_eq(name, "recipient_role") { return "VP of Engineering"; }
    if bytes_eq(name, "company") { return "Lumen Studio"; }
    if bytes_eq(name, "problem") { return "manual release handoffs"; }
    "example"
}

fn parse_prompt_segments(body: const u8[:], out: PromptSegment[16]&) -> i64 {
    var count: i64 = 0;
    var lit: u8[..160] = [];
    var i: i64 = 0;
    while i < body.len {
        if body[i] == '{' {
            var close_idx: i64 = -1;
            for j in (i + 1)..body.len {
                if body[j] == '}' { close_idx = j; break; }
            }
            if close_idx > i + 1 {
                var valid = true;
                for j in (i + 1)..close_idx {
                    if !is_var_char(body[j]) { valid = false; break; }
                }
                if valid && count < 15 {
                    if lit.len > 0 {
                        out[count].kind = PromptSegmentKind.Literal;
                        set_u8_160(out[count].text, lit);
                        count += 1;
                        lit.resize(0);
                    }
                    out[count].kind = PromptSegmentKind.Variable;
                    set_u8_160(out[count].text, body[(i + 1)..close_idx]);
                    count += 1;
                    i = close_idx + 1;
                    continue;
                }
            }
        }
        if lit.len < 160 { lit.push(body[i]); }
        i += 1;
    }
    if lit.len > 0 && count < 16 {
        out[count].kind = PromptSegmentKind.Literal;
        set_u8_160(out[count].text, lit);
        count += 1;
    }
    count
}

fn add_template_var(tpl: PromptTemplate&, name: const u8[:], def_val: const u8[:], has_def: bool) {
    if tpl.var_count >= 6 { return; }
    let idx = tpl.var_count;
    set_u8_48(tpl.var_specs[idx].name, name);
    set_u8_96(tpl.var_specs[idx].default_value, def_val);
    tpl.var_specs[idx].has_default = has_def;
    tpl.var_count += 1;
}

root struct PromptLibrary {
    initialized: bool = false,
    id_str: u8[..96] = [],
    templates: PromptTemplate[>..] = [],
    active_idx: i64 = 0,
    var_editors: VarEditorEntry[>..] = [],
    search_editor: kui::Editor = kui::Editor { .. },
    copied_at: f64 = -10.0,
    flash_var_idx: i64 = -1,
    flash_at: f64 = -10.0,
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_at: f64 = -10.0,
    last_event: PromptLibraryEvent = PromptLibraryEvent.None,
}

fn seed_default_templates(st: PromptLibrary&, id: const u8[:]) {
    st.templates.resize(0);
    st.var_editors.resize(0);

    // 1. release
    var t0 = PromptTemplate { .. };
    set_u8_32(t0.id, "release");
    set_u8_96(t0.title, "Write release notes");
    set_u8_96(t0.title_zh, "撰写版本发布说明");
    set_u8_32(t0.category, "Product");
    set_u8_32(t0.category_zh, "产品");
    t0.tone = PromptCategoryTone.Violet;
    set_u8_256(t0.body, "Write release notes for {product} {version} for {audience}. Keep the tone {tone} and group the changes into New, Improved and Fixed.");
    add_template_var(t0, "product", "", false);
    add_template_var(t0, "version", "v2.4", true);
    add_template_var(t0, "audience", "", false);
    add_template_var(t0, "tone", "clear and concise", true);
    st.templates.push(t0);

    // 2. meeting
    var t1 = PromptTemplate { .. };
    set_u8_32(t1.id, "meeting");
    set_u8_96(t1.title, "Summarize a meeting");
    set_u8_96(t1.title_zh, "总结会议纪要");
    set_u8_32(t1.category, "Notes");
    set_u8_32(t1.category_zh, "纪要");
    t1.tone = PromptCategoryTone.Blue;
    set_u8_256(t1.body, "Summarize the meeting transcript for {audience} in under {length}, ending with owned action items for {team}.");
    add_template_var(t1, "audience", "", false);
    add_template_var(t1, "length", "150 words", true);
    add_template_var(t1, "team", "", false);
    st.templates.push(t1);

    // 3. error
    var t2 = PromptTemplate { .. };
    set_u8_32(t2.id, "error");
    set_u8_96(t2.title, "Explain an error");
    set_u8_96(t2.title_zh, "解析报错原因");
    set_u8_32(t2.category, "Debug");
    set_u8_32(t2.category_zh, "调试");
    t2.tone = PromptCategoryTone.Amber;
    set_u8_256(t2.body, "Explain this {language} compiler or runtime error in plain words: {error}. Suggest the smallest safe patch.");
    add_template_var(t2, "language", "Rust", true);
    add_template_var(t2, "error", "", false);
    st.templates.push(t2);

    // 4. outreach
    var t3 = PromptTemplate { .. };
    set_u8_32(t3.id, "outreach");
    set_u8_96(t3.title, "Draft a cold email");
    set_u8_96(t3.title_zh, "起草客户触达邮件");
    set_u8_32(t3.category, "Sales");
    set_u8_32(t3.category_zh, "商务");
    t3.tone = PromptCategoryTone.Green;
    set_u8_256(t3.body, "Write a short email to {recipient_role} at {company} about {problem}, finishing with one low-friction question.");
    add_template_var(t3, "recipient_role", "", false);
    add_template_var(t3, "company", "", false);
    add_template_var(t3, "problem", "", false);
    st.templates.push(t3);

    // Seed VarEditorEntry for every variable in every template
    for ti in 0..st.templates.len {
        let vc = st.templates[ti].var_count;
        for vi in 0..vc {
            var entry = VarEditorEntry { .. };
            entry.tpl_idx = ti;
            set_u8_48(entry.var_name, st.templates[ti].var_specs[vi].name);
            if st.templates[ti].var_specs[vi].has_default {
                set_u8_96(entry.value, st.templates[ti].var_specs[vi].default_value);
            }
            entry.editor = kui::editor_new(
                str(id, "-v-", ti, "-", vi),
                kui::InputMode.InlineSingle,
                "",
            );
            entry.editor.set_text(entry.value);
            st.var_editors.push(entry);
        }
    }
}

fn init_prompt_library(st: PromptLibrary&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_96(st.id_str, id);
    st.active_idx = 0;
    st.search_editor = kui::editor_new(str(id, "-search"), kui::InputMode.Search, "Search templates");
    st.copied_at = -10.0;
    st.flash_var_idx = -1;
    st.flash_at = -10.0;
    st.loading = false;
    st.empty = false;
    st.toast_msg.resize(0);
    st.toast_at = -10.0;
    st.last_event = PromptLibraryEvent.None;
    seed_default_templates(st, id);
}

fn find_var_entry(st: const PromptLibrary&, tpl_idx: i64, var_name: const u8[:]) -> i64 {
    for i in 0..st.var_editors.len {
        if st.var_editors[i].tpl_idx == tpl_idx && bytes_eq(st.var_editors[i].var_name, var_name) {
            return i;
        }
    }
    -1
}

fn assemble_prompt(st: const PromptLibrary&, tpl_idx: i64, segs: const PromptSegment[16]&, seg_count: i64) -> u8[..512] {
    var out: u8[..512] = [];
    for i in 0..seg_count {
        if segs[i].kind == PromptSegmentKind.Literal {
            for k in 0..segs[i].text.len {
                if out.len < 512 { out.push(segs[i].text[k]); }
            }
        } else {
            let vi = find_var_entry(st, tpl_idx, segs[i].text);
            if vi >= 0 && is_trimmed_nonempty(st.var_editors[vi].value) {
                for k in 0..st.var_editors[vi].value.len {
                    if out.len < 512 { out.push(st.var_editors[vi].value[k]); }
                }
            } else {
                if out.len < 512 { out.push('{'); }
                for k in 0..segs[i].text.len {
                    if out.len < 512 { out.push(segs[i].text[k]); }
                }
                if out.len < 512 { out.push('}'); }
            }
        }
    }
    out
}

fn render_inline_ed(
    ed: kui::Editor&,
    ui: kui_ui::Ui&,
    text_size: f32,
    ink: kgpui::Hsla,
    placeholder_c: kgpui::Hsla,
    fallback_ph: const u8[:],
) -> kui_ui::El, kui::EditEvent {
    let ev = ed.handle_input(ui);
    let focused = ui.is_focused(ed.id);
    if ui.was_clicked(ed.id) { ui.set_focus(ed.id); }
    let has_val = ed.value.len > 0;
    let disp = if has_val { ed.value } else if ed.placeholder.len > 0 { ed.placeholder } else { fallback_ph };
    let col = if has_val { ink } else { placeholder_c };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .tab_index(0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(kui_ui::text_el(ui, disp).text_size(text_size).font_medium().text_color(col).whitespace_nowrap());
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(13.0).ml(1.0).bg(ink));
    }
    return box, ev;
}

fn render(st: PromptLibrary&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_prompt_library(st, "prompt-library");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 580.0;
    let base = kui_ui::eid_hash(st.id_str);

    if st.loading {
        return kui_ui::div(ui)
            .w_full()
            .max_w(640.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .p(16.0)
            .flex_col()
            .gap(12.0)
            .child(kui::pro_skeleton_bar(ui, 180.0, 20.0))
            .child(kui::pro_skeleton_bar(ui, 480.0, 56.0))
            .child(kui::pro_skeleton_bar(ui, 480.0, 68.0));
    }

    if st.empty || st.templates.len == 0 {
        let rest_btn, rest_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-empty-load"),
            kui::tr(ui, "Load starter prompts", "加载示例模板"),
            kui::ProBtnStyle.Primary,
            30.0,
        );
        if rest_hit {
            st.empty = false;
            if st.templates.len == 0 { seed_default_templates(st, st.id_str); }
        }
        return kui_ui::div(ui)
            .w_full()
            .max_w(640.0)
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Sparkles,
                kui::tr(ui, "No prompt templates yet", "暂无提示词模板"),
                kui::tr(ui, "Save reusable prompts with {variable} slots for your team.", "创建带有 {变量} 占位符的团队常用提示词模板。"),
            ))
            .child(rest_btn);
    }

    let side_bg = p.side_tint;
    let split_border = p.line;

    // Sidebar search editor
    st.search_editor.placeholder = kui::tr(ui, "Search templates", "搜索模板");
    let search_ed_el, _ = render_inline_ed(st.search_editor, ui, 12.0, p.ink, p.faint, "");
    let sq = st.search_editor.text_value();

    var side_list = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(3.0);

    var visible_tpls: i64 = 0;
    for ti in 0..st.templates.len {
        let t_en = st.templates[ti].title;
        let t_zh = st.templates[ti].title_zh;
        let c_en = st.templates[ti].category;
        let c_zh = st.templates[ti].category_zh;
        let matches_q = contains_ci(t_en, sq) || contains_ci(t_zh, sq) || contains_ci(c_en, sq) || contains_ci(c_zh, sq);
        if !matches_q { continue; }
        visible_tpls += 1;

        let is_active = ti == st.active_idx;
        let row_id = kui_ui::eid_index(base, 10 + ti);
        if ui.was_clicked(row_id) {
            st.active_idx = ti;
            st.last_event = PromptLibraryEvent.Selected;
        }
        let cat_bg = tone_bg(st.templates[ti].tone, p);
        let cat_fg = tone_fg(st.templates[ti].tone, p);

        // Count filled vars for this template
        var t_filled: i64 = 0;
        let t_total = st.templates[ti].var_count;
        for vi in 0..t_total {
            let ei = find_var_entry(st, ti, st.templates[ti].var_specs[vi].name);
            if ei >= 0 && is_trimmed_nonempty(st.var_editors[ei].value) {
                t_filled += 1;
            }
        }

        side_list = side_list.child(
            kui_ui::div(ui)
                .id_u64(row_id)
                .role(kgpui::Role.Button)
                .aria_label(if en { t_en } else { t_zh })
                .tab_index(0)
                .w_full()
                .px_pad(8.0)
                .py_pad(7.0)
                .rounded(7.0)
                .bg(if is_active { p.card } else { kgpui::transparent_black() })
                .hover_bg(if is_active { p.card } else { p.hover })
                .border_1()
                .border_color(if is_active { p.line } else { kgpui::transparent_black() })
                .cursor_pointer()
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, if en { t_en } else { t_zh })
                        .text_size(12.5)
                        .font_medium()
                        .text_color(if is_active { p.strong } else { p.text })
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .h(17.0)
                                .px_pad(5.0)
                                .rounded(4.0)
                                .bg(cat_bg)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .child(kui_ui::text_el(ui, if en { c_en } else { c_zh }).text_size(10.5).font_medium().text_color(cat_fg).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::text_el(ui, str(t_filled, "/", t_total))
                                .text_size(10.5)
                                .font_mono()
                                .text_color(if t_filled == t_total { p.green_ink } else { p.faint })
                                .whitespace_nowrap()
                        )
                )
        );
    }

    if visible_tpls == 0 {
        side_list = side_list.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(16.0)
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "No matching prompts", "无匹配的提示词")).text_size(12.0).text_color(p.muted))
        );
    }

    var sidebar = kui_ui::div(ui)
        .bg(side_bg)
        .p(10.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(4.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Prompts", "提示词模板库")).text_size(12.0).font_semibold().text_color(p.strong))
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded(999.0)
                        .bg(p.chip)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, str(st.templates.len)).text_size(10.5).font_medium().text_color(p.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 12.0, p.muted))
                .child(search_ed_el)
        )
        .child(side_list);

    if narrow {
        sidebar = sidebar.w_full().border_b_1().border_color(split_border);
    } else {
        sidebar = sidebar.w(192.0).flex_none().border_r_1().border_color(split_border);
    }

    // Active template panel
    let ti = if st.active_idx >= 0 && st.active_idx < st.templates.len { st.active_idx } else { 0 };
    var segs: PromptSegment[16] = [PromptSegment { .. }; 16];
    let seg_count = parse_prompt_segments(st.templates[ti].body, segs);

    // Count filled vs total variables in active template
    let total_vars = st.templates[ti].var_count;
    var filled_vars: i64 = 0;
    for vi in 0..total_vars {
        let ei = find_var_entry(st, ti, st.templates[ti].var_specs[vi].name);
        if ei >= 0 && is_trimmed_nonempty(st.var_editors[ei].value) {
            filled_vars += 1;
        }
    }
    let missing_vars = total_vars - filled_vars;
    let all_ready = missing_vars == 0;

    // Progress indicator squares
    var prog_squares = kui_ui::div(ui).flex_row().items_center().gap(3.0);
    for vi in 0..total_vars {
        let ei = find_var_entry(st, ti, st.templates[ti].var_specs[vi].name);
        let is_f = ei >= 0 && is_trimmed_nonempty(st.var_editors[ei].value);
        prog_squares = prog_squares.child(
            kui_ui::div(ui)
                .size(7.0)
                .rounded(2.0)
                .bg(if is_f { p.blue } else { p.line_strong })
        );
    }

    let filled_lbl = if en {
        str(filled_vars, " of ", total_vars, " filled")
    } else {
        str("已填 ", filled_vars, " / ", total_vars)
    };

    let main_header = kui_ui::div(ui)
        .w_full()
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
                .child(
                    kui_ui::text_el(ui, if en { st.templates[ti].title } else { st.templates[ti].title_zh })
                        .text_size(14.5)
                        .font_semibold()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .flex_none()
                        .rounded(5.0)
                        .bg(tone_bg(st.templates[ti].tone, p))
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, if en { st.templates[ti].category } else { st.templates[ti].category_zh })
                                .text_size(11.0)
                                .font_medium()
                                .text_color(tone_fg(st.templates[ti].tone, p))
                                .whitespace_nowrap()
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(prog_squares)
                .child(kui_ui::text_el(ui, filled_lbl).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );

    // Quick-fill {{var}} pills bar
    var quick_pills = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    for vi in 0..total_vars {
        let vname = st.templates[ti].var_specs[vi].name;
        let ei = find_var_entry(st, ti, vname);
        let is_f = ei >= 0 && is_trimmed_nonempty(st.var_editors[ei].value);
        let pill_id = kui_ui::eid_index(base, 100 + ti * 10 + vi);
        if ui.was_clicked(pill_id) && ei >= 0 {
            if !is_f {
                let sample = sample_for_variable(vname);
                set_u8_96(st.var_editors[ei].value, sample);
                st.var_editors[ei].editor.set_text(sample);
                st.flash_var_idx = ei;
                st.flash_at = now;
                st.last_event = PromptLibraryEvent.VariableChanged;
            }
            ui.set_focus(st.var_editors[ei].editor.id);
        }
        quick_pills = quick_pills.child(
            kui_ui::div(ui)
                .id_u64(pill_id)
                .role(kgpui::Role.Button)
                .aria_label(str("Fill ", vname))
                .tab_index(0)
                .h(22.0)
                .px_pad(7.0)
                .flex_none()
                .rounded(5.0)
                .bg(if is_f { p.accent_soft } else { p.chip })
                .hover_bg(if is_f { p.accent_soft } else { p.chip_hover })
                .border_1()
                .border_color(if is_f { p.blue.opacity(0.32) } else { p.line })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, str("{{", vname, "}}"))
                        .text_size(11.0)
                        .font_mono()
                        .font_medium()
                        .text_color(if is_f { p.blue } else { p.muted })
                        .whitespace_nowrap()
                )
        );
    }

    // Inline sentence flow with embedded editable {variable} chips
    var sentence_flow = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .rounded(8.0)
        .bg(if p.dark { p.subtle } else { p.card })
        .border_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);

    for si in 0..seg_count {
        if segs[si].kind == PromptSegmentKind.Literal {
            sentence_flow = sentence_flow.child(
                kui_ui::text_el(ui, segs[si].text)
                    .text_size(13.0)
                    .text_color(p.ink)
            );
        } else {
            let ei = find_var_entry(st, ti, segs[si].text);
            if ei >= 0 {
                let is_f = is_trimmed_nonempty(st.var_editors[ei].value);
                let flashing = st.flash_var_idx == ei && (now - st.flash_at) < 0.7;
                if flashing { ui.request_animation_frame(); }
                let ed_el, ed_ev = render_inline_ed(
                    st.var_editors[ei].editor,
                    ui,
                    12.5,
                    p.blue,
                    p.muted,
                    st.var_editors[ei].var_name,
                );
                if ed_ev == kui::EditEvent.Changed {
                    set_u8_96(st.var_editors[ei].value, st.var_editors[ei].editor.text_value());
                    st.last_event = PromptLibraryEvent.VariableChanged;
                }
                let chip_bg = if flashing { p.green_soft } else if is_f { p.accent_soft } else { p.chip };
                let chip_bdr = if flashing { p.green.opacity(0.45) } else if is_f { p.blue.opacity(0.38) } else { p.line_strong };
                sentence_flow = sentence_flow.child(
                    kui_ui::div(ui)
                        .h(24.0)
                        .px_pad(7.0)
                        .rounded(6.0)
                        .bg(chip_bg)
                        .border_1()
                        .border_color(chip_bdr)
                        .flex_row()
                        .items_center()
                        .child(ed_el)
                );
            }
        }
    }

    // Live PREVIEW box highlighting filled accent pills vs unfilled {{var}} chips
    var preview_flow = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0);

    for si in 0..seg_count {
        if segs[si].kind == PromptSegmentKind.Literal {
            preview_flow = preview_flow.child(
                kui_ui::text_el(ui, segs[si].text)
                    .text_size(12.5)
                    .text_color(p.text)
            );
        } else {
            let ei = find_var_entry(st, ti, segs[si].text);
            let is_f = ei >= 0 && is_trimmed_nonempty(st.var_editors[ei].value);
            if is_f {
                preview_flow = preview_flow.child(
                    kui_ui::div(ui)
                        .px_pad(5.0)
                        .py_pad(1.0)
                        .rounded(4.0)
                        .bg(p.accent_soft)
                        .child(kui_ui::text_el(ui, st.var_editors[ei].value).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap())
                );
            } else {
                preview_flow = preview_flow.child(
                    kui_ui::div(ui)
                        .px_pad(5.0)
                        .py_pad(1.0)
                        .rounded(4.0)
                        .bg(p.amber_soft)
                        .child(kui_ui::text_el(ui, str("{{", segs[si].text, "}}")).text_size(11.5).font_mono().text_color(p.amber_ink).whitespace_nowrap())
                );
            }
        }
    }

    let preview_box = kui_ui::div(ui)
        .w_full()
        .p(11.0)
        .rounded(8.0)
        .bg(side_bg)
        .border_1()
        .border_color(split_border)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "PREVIEW", "实时预览"))
                .text_size(10.5)
                .font_semibold()
                .text_color(p.muted)
        )
        .child(preview_flow);

    let main_panel = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(main_header)
        .child(quick_pills)
        .child(sentence_flow)
        .child(preview_box);

    // Footer: token estimate + variable readiness + Copy + Use prompt
    let assembled = assemble_prompt(st, ti, segs, seg_count);
    let est_tokens = max(1, (assembled.len + 3) / 4);
    let tok_text = str("~ ", est_tokens, " tokens");
    let status_text: u8[>..] = if all_ready {
        kui::tr(ui, "All variables filled", "变量已全部填妥")
    } else if en {
        if missing_vars == 1 { "1 variable missing" } else { str(missing_vars, " variables missing") }
    } else {
        str("还差 ", missing_vars, " 个变量待填写")
    };

    let recently_copied = (now - st.copied_at) < 1.8;
    if recently_copied || (now - st.toast_at) < 2.2 {
        ui.request_animation_frame();
    }

    let copy_id = kui_ui::eid_index(base, 200);
    if ui.was_clicked(copy_id) {
        kui::clipboard_write(ui, assembled);
        st.copied_at = now;
        set_u8_96(st.toast_msg, kui::tr(ui, "Prompt copied to clipboard", "提示词已复制到剪贴板"));
        st.toast_at = now;
        st.last_event = PromptLibraryEvent.Copied;
    }
    let copy_lbl = if recently_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") };
    let copy_btn = kui_ui::div(ui)
        .id_u64(copy_id)
        .role(kgpui::Role.Button)
        .aria_label(copy_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(if recently_copied { p.green_soft } else { p.card })
        .hover_bg(if recently_copied { p.green_soft } else { p.hover })
        .border_1()
        .border_color(if recently_copied { p.green.opacity(0.40) } else { p.line_strong })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, if recently_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.0, if recently_copied { p.green } else { p.muted }))
        .child(kui_ui::text_el(ui, copy_lbl).text_size(12.0).font_medium().text_color(if recently_copied { p.green_ink } else { p.ink }).whitespace_nowrap());

    let use_id = kui_ui::eid_index(base, 201);
    if ui.was_clicked(use_id) && all_ready {
        set_u8_96(st.toast_msg, kui::tr(ui, "Prompt ready and sent", "提示词已填充并发送"));
        st.toast_at = now;
        st.last_event = PromptLibraryEvent.Used;
    }
    let use_lbl = kui::tr(ui, "Use prompt", "使用提示词");
    let use_btn = kui_ui::div(ui)
        .id_u64(use_id)
        .role(kgpui::Role.Button)
        .aria_label(use_lbl)
        .tab_index(if all_ready { 0 } else { -1 })
        .h(28.0)
        .px_pad(11.0)
        .flex_none()
        .rounded(6.0)
        .bg(if all_ready { p.primary } else { p.chip })
        .hover_bg(if all_ready { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::text_el(ui, use_lbl).text_size(12.5).font_medium().text_color(if all_ready { p.on_primary } else { p.muted }).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, if all_ready { p.on_primary } else { p.muted }));

    let footer = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .pl(16.0)
        .pr(10.0)
        .bg(side_bg)
        .border_t_1()
        .border_color(split_border)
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
                .gap(6.0)
                .child(kui_ui::text_el(ui, tok_text).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, status_text).text_size(12.0).text_color(if all_ready { p.green_ink } else { p.amber_ink }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(copy_btn)
                .child(use_btn)
        );

    var split = kui_ui::div(ui).w_full();
    if narrow {
        split = split.flex_col().child(sidebar).child(main_panel);
    } else {
        split = split.flex_row().child(sidebar).child(main_panel);
    }

    var root_box = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(640.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .shadow_sm()
                .overflow_hidden()
                .flex_col()
                .child(split)
                .child(footer)
        );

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

var g_demo: PromptLibrary = PromptLibrary { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_prompt_library(g_demo, "story-prompt-library");
    render(g_demo, ui)
}
