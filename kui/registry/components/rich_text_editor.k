// RichTextEditor — Edit styled blocks directly; editable surface, Markdown and escaped HTML share one document.
// Source-to-source pure-K translation of KUI registry/src/components/rich_text_editor.rs and apps/story/src/family_story/forms.rs.

namespace kui_rich_text_editor;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.clipboard;
import primitives.editor;
import primitives.glyph;
import components.pro_chrome;

enum Mark {
    Bold,
    Italic,
    Code,
    Strike,
}

enum Kind {
    Paragraph,
    H1,
    H2,
    H3,
    List,
    Order,
    Quote,
    Code,
}

struct Inline {
    flags: u8 = 0,
    link: u8[..96] = [],
}

struct Block {
    kind: Kind = Kind.Paragraph,
    depth: i64 = 0,
    text: u8[..256] = [],
    flags: u8 = 0,
    link: u8[..96] = [],
}

struct RichDocument {
    markdown: u8[..1536] = [],
    html: u8[..2048] = [],
    word_count: i64 = 0,
    empty: bool = true,
}

struct Snapshot {
    blocks: Block[..12] = [],
    active: i64 = 0,
}

struct RichTextEditor {
    id_str: const u8[:],
    label: const u8[:] = "",
    blocks: Block[..12] = [],
    active: i64 = 0,
    html_mode: bool = false,
    slash_open: bool = false,
    slash_active: i64 = 0,
    link_open: bool = false,
    link_ed: kui::Editor = kui::Editor { id: 0, .. },
    line_ed: kui::Editor = kui::Editor { id: 0, .. },
    history: Snapshot[..12] = [],
    redo_stack: Snapshot[..12] = [],
    notice: const u8[:] = "",
    doc: RichDocument = RichDocument {},
    seeded_zh: bool = false,
}

fn mark_flag(m: Mark) -> u8 {
    match m {
        Bold => 1,
        Italic => 2,
        Code => 4,
        Strike => 8,
    }
}

fn kind_prefix(k: Kind) -> const u8[:] {
    match k {
        H1 => "# ",
        H2 => "## ",
        H3 => "### ",
        List => "- ",
        Order => "1. ",
        Quote => "> ",
        _ => "",
    }
}

fn kind_tag(k: Kind) -> const u8[:] {
    match k {
        H1 => "h1",
        H2 => "h2",
        H3 => "h3",
        List => "li",
        Order => "li",
        Quote => "blockquote",
        Code => "pre",
        Paragraph => "p",
    }
}

fn kind_size(k: Kind) -> f32 {
    match k {
        H1 => 22.0,
        H2 => 18.0,
        H3 => 16.0,
        _ => 14.0,
    }
}

fn kind_is_list(k: Kind) -> bool {
    k == Kind.List || k == Kind.Order
}

fn kind_is_heading(k: Kind) -> bool {
    k == Kind.H1 || k == Kind.H2 || k == Kind.H3
}

fn kind_at(i: i64) -> Kind {
    match i {
        0 => Kind.Paragraph,
        1 => Kind.H1,
        2 => Kind.H2,
        3 => Kind.H3,
        4 => Kind.List,
        5 => Kind.Order,
        6 => Kind.Quote,
        _ => Kind.Code,
    }
}

fn kind_label(ui: const kui_ui::Ui&, k: Kind) -> const u8[:] {
    match k {
        Paragraph => kui::tr(ui, "Paragraph", "正文"),
        H1 => kui::tr(ui, "Heading 1", "一级标题"),
        H2 => kui::tr(ui, "Heading 2", "二级标题"),
        H3 => kui::tr(ui, "Heading 3", "三级标题"),
        List => kui::tr(ui, "Bullet list", "无序列表"),
        Order => kui::tr(ui, "Numbered list", "有序列表"),
        Quote => kui::tr(ui, "Quote", "引用"),
        Code => kui::tr(ui, "Code block", "代码块"),
    }
}

fn append_capped(dst: u8[..2048]&, s: const u8[:]) {
    let room = min(2048 - dst.len, s.len);
    if room > 0 { dst.append(s[0..room]); }
}

fn append_md_capped(dst: u8[..1536]&, s: const u8[:]) {
    let room = min(1536 - dst.len, s.len);
    if room > 0 { dst.append(s[0..room]); }
}

fn append_html_escaped(dst: u8[..2048]&, s: const u8[:]) {
    for b in s {
        if b == '&' { append_capped(dst, "&amp;"); }
        else if b == '<' { append_capped(dst, "&lt;"); }
        else if b == '>' { append_capped(dst, "&gt;"); }
        else if b == '"' { append_capped(dst, "&quot;"); }
        else if dst.len < 2048 { dst.push(b); }
    }
}

fn safe_url(raw: const u8[:]) -> u8[..96], bool {
    var lo: i64 = 0;
    var hi = raw.len;
    while lo < hi && (raw[lo] == ' ' || raw[lo] == '\t') { lo += 1; }
    while hi > lo && (raw[hi - 1] == ' ' || raw[hi - 1] == '\t') { hi -= 1; }
    var out: u8[..96] = [];
    if hi <= lo { return out, false; }
    let u = raw[lo..hi];
    var has_dot = false;
    var has_colon = false;
    for b in u {
        if b < 32 || b == ' ' || b == '\\' { return out, false; }
        if b == '.' { has_dot = true; }
        if b == ':' { has_colon = true; }
    }
    if starts_with(u, "//") { return out, false; }
    if starts_with(u, "https://") || starts_with(u, "http://") || starts_with(u, "mailto:")
        || starts_with(u, "#") || starts_with(u, "/") || starts_with(u, "./") || starts_with(u, "../")
    {
        let n = min(96, u.len);
        out.append(u[0..n]);
        return out, true;
    }
    if !has_colon && has_dot {
        out.append("https://");
        let n = min(96 - out.len, u.len);
        out.append(u[0..n]);
        return out, true;
    }
    return out, false;
}

fn make_block(k: Kind, txt: const u8[:], flags: u8 = 0, link: const u8[:] = "") -> Block {
    var b = Block { kind: k, depth: 0, flags: flags, .. };
    let n = min(256, txt.len);
    if n > 0 { b.text.append(txt[0..n]); }
    let ln = min(96, link.len);
    if ln > 0 { b.link.append(link[0..ln]); }
    b
}

fn rebuild_document(ed: RichTextEditor&) {
    var doc = RichDocument {};
    var list_open: i64 = 0; // 0 none, 1 ul, 2 ol
    var words: i64 = 0;

    for i in 0..ed.blocks.len {
        let b = ed.blocks[i];
        // Count words in block text
        var in_word = false;
        for ch in b.text {
            let sp = ch == ' ' || ch == '\t' || ch == '\n';
            if sp {
                in_word = false;
            } else if !in_word {
                in_word = true;
                words += 1;
            }
        }

        let next_list: i64 = if b.kind == Kind.List { 1 } else if b.kind == Kind.Order { 2 } else { 0 };
        if next_list != list_open {
            if list_open == 1 { append_capped(doc.html, "</ul>\n"); }
            else if list_open == 2 { append_capped(doc.html, "</ol>\n"); }
            if next_list == 1 { append_capped(doc.html, "<ul>\n"); }
            else if next_list == 2 { append_capped(doc.html, "<ol>\n"); }
            list_open = next_list;
        }

        if i > 0 {
            if kind_is_list(b.kind) && ed.blocks[i - 1].kind == b.kind {
                append_md_capped(doc.markdown, "\n");
            } else {
                append_md_capped(doc.markdown, "\n\n");
            }
        }

        if b.kind == Kind.Code {
            append_md_capped(doc.markdown, "```\n");
            append_md_capped(doc.markdown, b.text);
            append_md_capped(doc.markdown, "\n```");
            append_capped(doc.html, "<pre><code>");
            append_html_escaped(doc.html, b.text);
            append_capped(doc.html, "</code></pre>\n");
        } else {
            if kind_is_list(b.kind) {
                for _ in 0..b.depth { append_md_capped(doc.markdown, "  "); }
            }
            append_md_capped(doc.markdown, kind_prefix(b.kind));

            if (b.flags & 1) != 0 { append_md_capped(doc.markdown, "**"); }
            if (b.flags & 2) != 0 { append_md_capped(doc.markdown, "_"); }
            if (b.flags & 8) != 0 { append_md_capped(doc.markdown, "~~"); }
            if (b.flags & 4) != 0 { append_md_capped(doc.markdown, "`"); }
            if b.link.len > 0 { append_md_capped(doc.markdown, "["); }
            append_md_capped(doc.markdown, b.text);
            if b.link.len > 0 {
                append_md_capped(doc.markdown, "](");
                append_md_capped(doc.markdown, b.link);
                append_md_capped(doc.markdown, ")");
            }
            if (b.flags & 4) != 0 { append_md_capped(doc.markdown, "`"); }
            if (b.flags & 8) != 0 { append_md_capped(doc.markdown, "~~"); }
            if (b.flags & 2) != 0 { append_md_capped(doc.markdown, "_"); }
            if (b.flags & 1) != 0 { append_md_capped(doc.markdown, "**"); }

            let tag = kind_tag(b.kind);
            append_capped(doc.html, "<");
            append_capped(doc.html, tag);
            append_capped(doc.html, ">");
            if b.link.len > 0 {
                append_capped(doc.html, "<a href=\"");
                append_html_escaped(doc.html, b.link);
                append_capped(doc.html, "\">");
            }
            if (b.flags & 8) != 0 { append_capped(doc.html, "<s>"); }
            if (b.flags & 1) != 0 { append_capped(doc.html, "<strong>"); }
            if (b.flags & 2) != 0 { append_capped(doc.html, "<em>"); }
            if (b.flags & 4) != 0 { append_capped(doc.html, "<code>"); }
            append_html_escaped(doc.html, b.text);
            if (b.flags & 4) != 0 { append_capped(doc.html, "</code>"); }
            if (b.flags & 2) != 0 { append_capped(doc.html, "</em>"); }
            if (b.flags & 1) != 0 { append_capped(doc.html, "</strong>"); }
            if (b.flags & 8) != 0 { append_capped(doc.html, "</s>"); }
            if b.link.len > 0 { append_capped(doc.html, "</a>"); }
            append_capped(doc.html, "</");
            append_capped(doc.html, tag);
            append_capped(doc.html, ">\n");
        }
    }
    if list_open == 1 { append_capped(doc.html, "</ul>"); }
    else if list_open == 2 { append_capped(doc.html, "</ol>"); }

    doc.word_count = words;
    doc.empty = words == 0;
    ed.doc = doc;
}

fn push_snapshot(ed: RichTextEditor&) {
    var snap = Snapshot { active: ed.active, .. };
    for i in 0..ed.blocks.len { snap.blocks.push(ed.blocks[i]); }
    if ed.history.len >= 12 {
        for i in 0..11 { ed.history[i] = ed.history[i + 1]; }
        ed.history[11] = snap;
    } else {
        ed.history.push(snap);
    }
    ed.redo_stack.resize(0);
}

fn perform_undo(ed: RichTextEditor&, redo: bool) {
    if !redo {
        if ed.history.len == 0 { return; }
        var cur = Snapshot { active: ed.active, .. };
        for i in 0..ed.blocks.len { cur.blocks.push(ed.blocks[i]); }
        if ed.redo_stack.len < 12 { ed.redo_stack.push(cur); }
        let snap = ed.history[ed.history.len - 1];
        ed.history.resize(ed.history.len - 1);
        ed.blocks = snap.blocks;
        ed.active = clamp(snap.active, 0, max(0, ed.blocks.len - 1));
    } else {
        if ed.redo_stack.len == 0 { return; }
        var cur = Snapshot { active: ed.active, .. };
        for i in 0..ed.blocks.len { cur.blocks.push(ed.blocks[i]); }
        if ed.history.len < 12 { ed.history.push(cur); }
        let snap = ed.redo_stack[ed.redo_stack.len - 1];
        ed.redo_stack.resize(ed.redo_stack.len - 1);
        ed.blocks = snap.blocks;
        ed.active = clamp(snap.active, 0, max(0, ed.blocks.len - 1));
    }
    if ed.blocks.len > 0 {
        ed.line_ed.set_text(ed.blocks[ed.active].text);
    }
    ed.rebuild_document();
}

fn seed_release_notes(ed: RichTextEditor&, zh: bool) {
    ed.blocks.resize(0);
    if zh {
        ed.blocks.push(make_block(Kind.H1, "版本说明"));
        ed.blocks.push(make_block(Kind.Paragraph, "2.4 版本将于周四发布。选择文本以更改格式，或在空行输入 / 插入内容块。", 1));
        ed.blocks.push(make_block(Kind.H2, "更新内容"));
        ed.blocks.push(make_block(Kind.List, "流式导出支持一百万行", 2));
        ed.blocks.push(make_block(Kind.List, "共享视图保留筛选条件"));
        ed.blocks.push(make_block(Kind.List, "支持在仪表盘评论", 0, "https://example.com/changelog"));
        ed.blocks.push(make_block(Kind.Quote, "请将公开说明控制在 120 字以内。"));
    } else {
        ed.blocks.push(make_block(Kind.H1, "Release notes"));
        ed.blocks.push(make_block(Kind.Paragraph, "Version 2.4 ships Thursday. Select text to format it, or use / on an empty line for blocks.", 1));
        ed.blocks.push(make_block(Kind.H2, "What changed"));
        ed.blocks.push(make_block(Kind.List, "Exports stream up to one million rows", 2));
        ed.blocks.push(make_block(Kind.List, "Shared views keep their filters"));
        ed.blocks.push(make_block(Kind.List, "Comments on dashboards", 0, "https://example.com/changelog"));
        ed.blocks.push(make_block(Kind.Quote, "Keep the public note under 120 words."));
    }
    ed.active = 1;
    ed.seeded_zh = zh;
    ed.line_ed.set_text(ed.blocks[ed.active].text);
    ed.rebuild_document();
}

fn render(ed: RichTextEditor&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(ed.id_str);
    let undo_id = kui_ui::eid_child(base, "undo");
    let redo_id = kui_ui::eid_child(base, "redo");
    let slash_btn_id = kui_ui::eid_child(base, "slash-btn");
    let link_btn_id = kui_ui::eid_child(base, "link-btn");
    let apply_link_id = kui_ui::eid_child(base, "apply-link");
    let cancel_link_id = kui_ui::eid_child(base, "cancel-link");
    let md_tab_id = kui_ui::eid_child(base, "fmt-md");
    let html_tab_id = kui_ui::eid_child(base, "fmt-html");
    let copy_id = kui_ui::eid_child(base, "copy");

    ed.line_ed.placeholder = kui::tr(ui, "Type / for blocks", "输入 / 选择内容块");
    ed.link_ed.placeholder = "https://";

    // Undo / Redo clicks
    if ui.was_clicked(undo_id) && ed.history.len > 0 {
        ed.perform_undo(false);
    }
    if ui.was_clicked(redo_id) && ed.redo_stack.len > 0 {
        ed.perform_undo(true);
    }

    // Inline formatting mark buttons
    let marks: Mark[4] = [Mark.Bold, Mark.Italic, Mark.Strike, Mark.Code];
    for j in 0..4 {
        let mid = kui_ui::eid_index(kui_ui::eid_child(base, "mark"), j);
        if ui.was_clicked(mid) && ed.active < ed.blocks.len {
            ed.push_snapshot();
            ed.blocks[ed.active].flags ^= mark_flag(marks[j]);
            ed.rebuild_document();
        }
    }

    // Slash block switcher toggle & selection
    if ui.was_clicked(slash_btn_id) {
        ed.slash_open = !ed.slash_open;
        ed.link_open = false;
    }
    if ed.slash_open {
        for j in 0..8 {
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "block-kind"), j);
            if ui.was_clicked(bid) && ed.active < ed.blocks.len {
                ed.push_snapshot();
                ed.blocks[ed.active].kind = kind_at(j);
                ed.slash_open = false;
                ed.rebuild_document();
                break;
            }
        }
    }

    // Link editor toggle & apply
    if ui.was_clicked(link_btn_id) && ed.active < ed.blocks.len {
        ed.link_open = !ed.link_open;
        ed.slash_open = false;
        if ed.link_open {
            ed.link_ed.set_text(ed.blocks[ed.active].link);
            ui.set_focus(ed.link_ed.id, false);
        }
    }
    if ed.link_open {
        let lev = ed.link_ed.handle_input(ui);
        let apply = ui.was_clicked(apply_link_id) || lev == kui::EditEvent.Submitted;
        if apply && ed.active < ed.blocks.len {
            let raw = ed.link_ed.text_value();
            if raw.len == 0 {
                ed.push_snapshot();
                ed.blocks[ed.active].link.resize(0);
                ed.notice = "";
                ed.link_open = false;
                ed.rebuild_document();
            } else {
                let valid_url, ok = safe_url(raw);
                if ok {
                    ed.push_snapshot();
                    ed.blocks[ed.active].link = valid_url;
                    ed.notice = "";
                    ed.link_open = false;
                    ed.rebuild_document();
                } else {
                    ed.notice = kui::tr(ui, "Enter a valid web address", "请输入有效网址");
                }
            }
        } else if ui.was_clicked(cancel_link_id) || lev == kui::EditEvent.Cancelled {
            ed.link_open = false;
            ed.notice = "";
        }
    }

    // Block clicks & inline line editor input
    for i in 0..ed.blocks.len {
        let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "blk-row"), i);
        if ui.was_clicked(row_id) && ed.active != i {
            ed.active = i;
            ed.line_ed.set_text(ed.blocks[i].text);
            ed.slash_open = false;
            ed.link_open = false;
            ui.set_focus(ed.line_ed.id, false);
        }
    }
    if !ed.link_open && ed.active < ed.blocks.len {
        let ev = ed.line_ed.handle_input(ui);
        if ev == kui::EditEvent.Changed {
            let txt = ed.line_ed.text_value();
            if txt == "/" {
                ed.slash_open = true;
            } else {
                ed.push_snapshot();
                ed.blocks[ed.active].text.resize(0);
                let n = min(256, txt.len);
                if n > 0 { ed.blocks[ed.active].text.append(txt[0..n]); }
                ed.rebuild_document();
            }
        } else if ev == kui::EditEvent.Submitted && ed.blocks.len < 12 {
            ed.push_snapshot();
            let cur_k = ed.blocks[ed.active].kind;
            let next_k = if kind_is_list(cur_k) || cur_k == Kind.Quote { cur_k } else { Kind.Paragraph };
            let insert_at = ed.active + 1;
            ed.blocks.push(make_block(next_k, ""));
            var k = ed.blocks.len - 1;
            while k > insert_at {
                ed.blocks[k] = ed.blocks[k - 1];
                k -= 1;
            }
            ed.blocks[insert_at] = make_block(next_k, "");
            ed.active = insert_at;
            ed.line_ed.set_text("");
            ed.rebuild_document();
        }
    }

    // Format tabs & Copy
    if ui.was_clicked(md_tab_id) { ed.html_mode = false; }
    if ui.was_clicked(html_tab_id) { ed.html_mode = true; }
    if ui.was_clicked(copy_id) {
        let ok = if ed.html_mode {
            kui::clipboard_write(ui, ed.doc.html)
        } else {
            kui::clipboard_write(ui, ed.doc.markdown)
        };
        ed.notice = if ok { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy failed", "复制失败") };
    }

    // Header: Undo / Redo + Formatting Toolbar + Word Count
    let can_undo = ed.history.len > 0;
    let can_redo = ed.redo_stack.len > 0;
    var undo_btn = kui_ui::div(ui)
        .id_u64(undo_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Undo", "撤销")).tab_index(if can_undo { 0 } else { -1 })
        .flex_none().size(28.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.ink));
    if !can_undo { undo_btn = undo_btn.opacity(0.35); }

    var redo_btn = kui_ui::div(ui)
        .id_u64(redo_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Redo", "重做")).tab_index(if can_redo { 0 } else { -1 })
        .flex_none().size(28.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui, kui::Glyph.Redo, 14.0, p.ink));
    if !can_redo { redo_btn = redo_btn.opacity(0.35); }

    let active_flags: u8 = if ed.active < ed.blocks.len { ed.blocks[ed.active].flags } else { 0 };
    let mark_syms: const u8[:][4] = ["B", "I", "S", "</>"];
    let mark_en: const u8[:][4] = ["Bold", "Italic", "Strikethrough", "Inline code"];
    let mark_zh: const u8[:][4] = ["粗体", "斜体", "删除线", "行内代码"];

    var toolbar = kui_ui::div(ui)
        .w_full()
        .pb(8.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(undo_btn)
        .child(redo_btn)
        .child(kui_ui::div(ui).w(1.0).h(16.0).bg(p.line).flex_none());

    for j in 0..4 {
        let mid = kui_ui::eid_index(kui_ui::eid_child(base, "mark"), j);
        let on = (active_flags & mark_flag(marks[j])) != 0;
        toolbar = toolbar.child(
            kui_ui::div(ui)
                .id_u64(mid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, mark_en[j], mark_zh[j]))
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .min_w(28.0)
                .px_pad(7.0)
                .rounded(6.0)
                .bg(if on { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, mark_syms[j]).text_size(12.0).font_semibold().text_color(if on { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }

    toolbar = toolbar
        .child(
            kui_ui::div(ui)
                .id_u64(link_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Edit link", "编辑链接"))
                .tab_index(0)
                .flex_none()
                .size(28.0)
                .rounded(6.0)
                .bg(if ed.link_open { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Link, 14.0, p.ink))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(slash_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Type / for blocks", "输入 / 选择内容块"))
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if ed.slash_open { p.hover } else { p.stage })
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui_ui::text_el(ui, "/").text_size(12.0).font_mono().font_semibold().text_color(p.secondary))
                .child(
                    kui_ui::text_el(ui, if ed.active < ed.blocks.len { kind_label(ui, ed.blocks[ed.active].kind) } else { kind_label(ui, Kind.Paragraph) })
                        .text_size(12.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        )
        .child(kui_ui::div(ui).flex_1().min_w(0.0))
        .child(
            kui_ui::text_el(ui, str(ed.doc.word_count, " ", kui::tr(ui, "words", "词")))
                .text_size(12.0)
                .text_color(p.faint)
                .flex_none()
                .whitespace_nowrap()
        );

    var shell = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "rich-document"))
        .w_full()
        .p(14.0)
        .gap(8.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(toolbar);

    // Optional inline link editor tray
    if ed.link_open {
        let ltxt = ed.link_ed.text_value();
        let l_empty = ltxt.len == 0;
        let link_tray = kui_ui::div(ui)
            .w_full()
            .p(6.0)
            .gap(6.0)
            .rounded(r)
            .bg(p.tray)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(ed.link_ed.id)
                    .role(kgpui::Role.TextInput)
                    .aria_label(kui::tr(ui, "Link URL", "链接地址"))
                    .tab_index(0)
                    .flex_1()
                    .min_w(0.0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .cursor_text()
                    .child(kui_ui::text_el(ui, if l_empty { "https://" } else { ltxt }).text_size(12.5).text_color(if l_empty { p.faint } else { p.ink }).truncate())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(apply_link_id).role(kgpui::Role.Button).tab_index(0)
                    .flex_none().h(28.0).px_pad(10.0).rounded(6.0).bg(p.bright).cursor_pointer()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Apply", "应用")).text_size(12.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(cancel_link_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Cancel", "取消")).tab_index(0)
                    .flex_none().size(28.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 13.0, p.secondary))
            );
        shell = shell.child(link_tray);
    }

    // Optional slash block menu
    if ed.slash_open {
        var menu = kui_ui::div(ui)
            .w_full()
            .p(6.0)
            .gap(4.0)
            .rounded(r)
            .bg(p.stage)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center();
        let cur_kind = if ed.active < ed.blocks.len { ed.blocks[ed.active].kind } else { Kind.Paragraph };
        for j in 0..8 {
            let k_opt = kind_at(j);
            let bid = kui_ui::eid_index(kui_ui::eid_child(base, "block-kind"), j);
            let sel = cur_kind == k_opt;
            menu = menu.child(
                kui_ui::div(ui)
                    .id_u64(bid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .flex_none()
                    .h(26.0)
                    .px_pad(9.0)
                    .rounded(6.0)
                    .bg(if sel { p.bright } else { p.panel })
                    .border_1()
                    .border_color(p.line)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kind_label(ui, k_opt)).text_size(12.0).font_medium().text_color(if sel { p.inverse } else { p.ink }).whitespace_nowrap())
            );
        }
        shell = shell.child(menu);
    }

    // Render editable document blocks
    var order_num: i64 = 0;
    for i in 0..ed.blocks.len {
        let b = ed.blocks[i];
        let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "blk-row"), i);
        let is_active = i == ed.active;
        let sz = kind_size(b.kind);

        if b.kind == Kind.Order { order_num += 1; } else { order_num = 0; }

        var row_el = kui_ui::div(ui)
            .id_u64(row_id)
            .w_full()
            .min_w(0.0)
            .px_pad(6.0)
            .py_pad(3.0)
            .gap(6.0)
            .rounded(6.0)
            .bg(if b.kind == Kind.Code { p.hover } else if is_active { p.stage } else { kgpui::transparent_black() })
            .cursor_text()
            .flex_row()
            .items_start();
        if b.kind == Kind.Quote {
            row_el = row_el.border_l_1().border_color(p.faint).pl(10.0);
        }
        if kind_is_list(b.kind) {
            let marker: u8[>..] = if b.kind == Kind.List { "•" } else { str(order_num, ".") };
            row_el = row_el.child(
                kui_ui::div(ui)
                    .w(16.0)
                    .flex_none()
                    .flex_row()
                    .justify_center()
                    .child(kui_ui::text_el(ui, marker).text_size(14.0).text_color(p.secondary))
            );
        }

        let txt_show = if b.text.len == 0 { ed.line_ed.placeholder } else { b.text };
        let txt_col = if b.text.len == 0 { p.faint }
            else if b.link.len > 0 { kui::pro_palette().blue }
            else if b.kind == Kind.Quote { p.secondary }
            else { p.ink };
        var txt_el = kui_ui::text_el(ui, txt_show)
            .text_size(sz)
            .text_color(txt_col);
        if kind_is_heading(b.kind) || (b.flags & 1) != 0 {
            txt_el = txt_el.font_semibold();
        }
        if b.kind == Kind.Code || (b.flags & 4) != 0 {
            txt_el = txt_el.font_mono();
        }

        var content_wrap = kui_ui::div(ui)
            .flex_1()
            .min_w(0.0)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0);
        if is_active {
            content_wrap = content_wrap.id_u64(ed.line_ed.id).role(kgpui::Role.TextInput).tab_index(0);
        }
        content_wrap = content_wrap.child(txt_el);
        if b.link.len > 0 {
            content_wrap = content_wrap.child(
                kui_ui::div(ui)
                    .px_pad(5.0)
                    .py_pad(1.0)
                    .rounded(4.0)
                    .bg(p.stage)
                    .child(kui_ui::text_el(ui, b.link).text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap())
            );
        }
        if is_active && ui.is_focused(ed.line_ed.id) {
            content_wrap = content_wrap.child(kui_ui::div(ui).w(1.5).h(sz).bg(p.bright));
        }

        row_el = row_el.child(content_wrap);
        shell = shell.child(row_el);
    }

    // Bottom Markdown / HTML switcher + Copy bar
    let fmt_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(md_tab_id).role(kgpui::Role.Tab).selected(!ed.html_mode).tab_index(0)
                .flex_none().h(28.0).px_pad(10.0).rounded(6.0)
                .bg(if !ed.html_mode { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                .child(kui_ui::text_el(ui, "Markdown").text_size(12.5).font_medium().text_color(if !ed.html_mode { p.ink } else { p.secondary }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(html_tab_id).role(kgpui::Role.Tab).selected(ed.html_mode).tab_index(0)
                .flex_none().h(28.0).px_pad(10.0).rounded(6.0)
                .bg(if ed.html_mode { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                .child(kui_ui::text_el(ui, "HTML").text_size(12.5).font_medium().text_color(if ed.html_mode { p.ink } else { p.secondary }).whitespace_nowrap())
        )
        .child(kui_ui::div(ui).flex_1().min_w(0.0))
        .child(
            kui_ui::div(ui)
                .id_u64(copy_id).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(28.0).px_pad(10.0).rounded(6.0).bg(p.panel).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Copy, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Copy", "复制")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    let src_box = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "source"))
        .role(kgpui::Role.Region)
        .aria_label(if ed.html_mode { "HTML" } else { "Markdown" })
        .w_full()
        .max_h(160.0)
        .overflow_y_scroll()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(r)
        .bg(p.tray)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::text_el(ui, if ed.html_mode { ed.doc.html } else { ed.doc.markdown })
                .text_size(11.5)
                .line_height(17.5)
                .font_mono()
                .text_color(p.secondary)
        );

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(540.0)
        .flex_col()
        .gap(8.0)
        .child(shell)
        .child(fmt_bar)
        .child(src_box);
    if ed.notice.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, ed.notice)
                .text_size(12.0)
                .text_color(p.faint)
        );
    }
    root
}

var preview_states: RichTextEditor[24] = [RichTextEditor { id_str: "rich-text-editor", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_rte .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:rich_text_editor:session") {
        g_rte = RichTextEditor { id_str: "rich-text-editor", .. };
        g_rte.link_ed = kui::editor_new("rte-link-ed", kui::InputMode.Single, "https://");
        g_rte.line_ed = kui::editor_new("rte-line-ed", kui::InputMode.InlineMulti, "Type / for blocks");
        g_rte.seed_release_notes(ui.chinese);
    } else if g_rte.seeded_zh != ui.chinese && g_rte.history.len == 0 {
        g_rte.seed_release_notes(ui.chinese);
    }
    g_rte.label = kui::tr(ui, "Release notes", "版本说明");

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_rte.render(ui))
}
