// AgentCursors — Multiplayer document & table canvas with gliding AI agent pointers, inline suggestions, image handles, and margin comments.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_cursors.rs.

namespace kui_agent_cursors;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let DOC_ICON_SVG: const u8[:] = "<path d=\"M14 2.5H7.5a2 2 0 0 0-2 2v15a2 2 0 0 0 2 2h9a2 2 0 0 0 2-2V7z\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"M14 2.5V7h4.5M9 12.5h6M9 16h4\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let PLAY_SOLID_SVG: const u8[:] = "<path d=\"M7.5 5.6c0-.88.96-1.42 1.72-.96l8.9 5.4c.72.44.72 1.48 0 1.92l-8.9 5.4c-.76.46-1.72-.08-1.72-.96V5.6Z\" fill=\"currentColor\"/>";

enum AgentCursorsEvent {
    AcceptSuggestion,
    RejectSuggestion,
    AcceptAll,
    ResolveComment,
    ReplyComment,
    FollowChanged,
    TabChanged,
    RowAdded,
}

enum DocBlockKind {
    Title,
    Heading,
    Paragraph,
    Item,
    Code,
    Image,
    Table,
}

enum ImageFloat {
    None,
    Left,
    Right,
}

enum CellTone {
    None,
    Gray,
    Blue,
    Green,
    Amber,
}

enum ImageAnchor {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
    Center,
}

struct CursorAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    provider: const u8[:] = "",
    color: kgpui::Hsla = kgpui::Hsla { .. },
    cost_cents: i64 = 0,
}

struct TableCell {
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    tone: CellTone = CellTone.None,
}

struct TableRow {
    c0: TableCell = TableCell {},
    c1: TableCell = TableCell {},
    c2: TableCell = TableCell {},
    c3: TableCell = TableCell {},
}

struct DocBlock {
    id: const u8[:] = "",
    kind: DocBlockKind = DocBlockKind.Paragraph,
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    width_ratio: f32 = 0.50,
    aspect_ratio: f32 = 3.45,
    float_mode: ImageFloat = ImageFloat.None,
    loading: bool = false,
}

struct LiveCursor {
    agent_id: const u8[:] = "",
    block_id: const u8[:] = "",
    at: i64 = 0,
    in_suggestion: const u8[:] = "",
    select_len: i64 = 0,
    has_point: bool = false,
    point_anchor: ImageAnchor = ImageAnchor.Center,
    doing: const u8[:] = "",
    doing_zh: const u8[:] = "",
    typing: bool = false,
    x_ratio: f32 = 0.25,
    y_px: f32 = 40.0,
}

struct DocSuggestion {
    id: const u8[:] = "",
    agent: const u8[:] = "",
    block_id: const u8[:] = "",
    at: i64 = 0,
    remove_str: const u8[:] = "",
    insert_str: const u8[:] = "",
    note: const u8[:] = "",
    note_zh: const u8[:] = "",
    state: i64 = 0, // 0=pending, 1=accepted, 2=rejected
}

struct DocComment {
    id: const u8[:] = "",
    agent: const u8[:] = "",
    block_id: const u8[:] = "",
    x: f32 = 0.02,
    y: f32 = 256.0,
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    open: bool = false,
    replied: bool = false,
    resolved: bool = false,
}

struct DocTab {
    id: const u8[:] = "",
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
}

struct GlidingPointerState {
    tx: f32 = 0.0,
    ty: f32 = 0.0,
    dimmed: bool = false,
}

struct GlidingPointer {
    eid: u64 = 0,
    target_x: f32 = 0.0,
    target_y: f32 = 0.0,
    dimmed: bool = false,
    typing: bool = false,
    free_handle: bool = false,
    caret_blink_on: bool = true,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    name: const u8[:] = "",
    cost_tag: const u8[:] = "",
    doing: const u8[:] = "",
}

root struct AgentCursors {
    id_str: const u8[:] = "agent-cursors",
    title: const u8[:] = "Product / Launches",
    title_zh: const u8[:] = "产品 / 发布简报",
    agents: CursorAgent[>..] = [],
    blocks: DocBlock[>..] = [],
    table_rows: TableRow[>..] = [],
    suggestions: DocSuggestion[>..] = [],
    comments: DocComment[>..] = [],
    cursors: LiveCursor[>..] = [],
    tabs: DocTab[>..] = [],
    active_tab: i64 = 0,      // 0=doc, 1=table
    following_idx: i64 = -1,  // -1=none, 0..3=agent
    open_sug_idx: i64 = -1,   // -1=none, 0..1=suggestion popover
    extra_rows: i64 = 0,
    live_demo: bool = true,
    toast_kind: i64 = 0,      // 0=none, 1=accepted, 2=all_accepted, 3=resolved
    toast_started: f32 = -10.0,
}

fn populate_default_cursors(ac: AgentCursors&, id: const u8[:], sug0_st: i64, sug1_st: i64, cmt_st: i64, extra_rows: i64) {
    ac.id_str = id;
    ac.extra_rows = extra_rows;

    ac.tabs.push(DocTab { id: "doc", label: "Doc", label_zh: "文档" });
    ac.tabs.push(DocTab { id: "table", label: "Table", label_zh: "表格" });

    ac.agents.push(CursorAgent { id: "writer", name: "Writer", name_zh: "撰稿智能体", provider: "claude", color: kui_ui::rgb(0xf28a2e), cost_cents: 11 });
    ac.agents.push(CursorAgent { id: "researcher", name: "Researcher", name_zh: "研究智能体", provider: "gemini", color: kui_ui::rgb(0x4fb0fe), cost_cents: 24 });
    ac.agents.push(CursorAgent { id: "designer", name: "Designer", name_zh: "设计智能体", provider: "mistral", color: kui_ui::rgb(0xa651f0), cost_cents: 17 });
    ac.agents.push(CursorAgent { id: "coder", name: "Coder", name_zh: "编码智能体", provider: "openai", color: kui_ui::rgb(0x13b3a0), cost_cents: 12 });

    ac.blocks.push(DocBlock { id: "title", kind: DocBlockKind.Title, text: "Pulse 2.0 – launch brief", text_zh: "Pulse 2.0 – 发布简报" });
    ac.blocks.push(DocBlock { id: "why", kind: DocBlockKind.Paragraph, text: "Teams lose about 40% of their week to status updates. Pulse turns that work into a short daily brief, so nobody has to write one." });
    ac.blocks.push(DocBlock { id: "hero", kind: DocBlockKind.Image, text: "Monday morning brief preview", width_ratio: 0.50, aspect_ratio: 3.45, float_mode: ImageFloat.Left, loading: true });
    ac.blocks.push(DocBlock { id: "hero-copy", kind: DocBlockKind.Paragraph, text: "The hero is the brief itself: one calm screen a team lead reads on Monday morning. Short, current and written from the work, so the week starts without a status meeting.", text_zh: "首屏即简报本身：团队负责人在周一清晨阅读的一屏清爽摘要，直接由项目进展生成，无需再开例会同步进度。" });
    ac.blocks.push(DocBlock { id: "rollout-head", kind: DocBlockKind.Heading, text: "Rollout", text_zh: "上线排期" });
    ac.blocks.push(DocBlock { id: "rollout-code", kind: DocBlockKind.Code, text: "const rollout = {\n  waitlist: \"Nov 3\",\n  everyone: \"second week of November\",\n};" });
    ac.blocks.push(DocBlock { id: "launch-week", kind: DocBlockKind.Paragraph, text: "Launch week: one short post, a demo video and an email to the waitlist.", text_zh: "发布周计划：一篇精炼公告、一段演示视频，以及面向候补名单的邮件推送。" });
    ac.blocks.push(DocBlock { id: "ships-head", kind: DocBlockKind.Heading, text: "What ships", text_zh: "本次交付" });
    ac.blocks.push(DocBlock { id: "ship-1", kind: DocBlockKind.Item, text: "Daily briefs for every project, written from the work itself", text_zh: "每个项目自动生成每日简报，直接提炼自真实研发进展" });
    ac.blocks.push(DocBlock { id: "ship-2", kind: DocBlockKind.Item, text: "Nudges when a task has been quiet for too long", text_zh: "当某项任务静默时间过长时自动发出温和提醒" });

    ac.suggestions.push(DocSuggestion {
        id: "s-num", agent: "researcher", block_id: "why", at: 11,
        remove_str: "about 40%", insert_str: "38%",
        note: "Verified against the Q3 survey across 140 engineering teams.",
        note_zh: "已与覆盖 140 支工程团队的 Q3 调研数据核对。",
        state: sug0_st,
    });
    ac.suggestions.push(DocSuggestion {
        id: "s-date", agent: "coder", block_id: "rollout-code", at: 52,
        remove_str: "second week of November", insert_str: "Nov 10",
        note: "Matches the launch calendar date format.",
        note_zh: "与发布日历中的日期格式保持一致。",
        state: sug1_st,
    });

    ac.comments.push(DocComment {
        id: "c-date", agent: "coder", block_id: "rollout-code", x: 0.02, y: 244.0,
        text: "Should waitlist and everyone share one date format? I'd use \"Nov 3\" everywhere.",
        text_zh: "waitlist 与 everyone 是否应统一日期格式？建议统一写成“Nov 3”风格。",
        open: cmt_st == 1 || cmt_st == 2,
        replied: cmt_st == 2,
        resolved: cmt_st == 3,
    });

    ac.cursors.push(LiveCursor { agent_id: "writer", block_id: "title", at: 19, select_len: 5, doing: "Renaming", doing_zh: "打磨简报标题", x_ratio: 0.38, y_px: 20.0 });
    ac.cursors.push(LiveCursor { agent_id: "researcher", block_id: "why", at: 11, select_len: 3, doing: "Fixing the number", doing_zh: "核准数据指标", x_ratio: 0.24, y_px: 72.0 });
    ac.cursors.push(LiveCursor { agent_id: "designer", block_id: "hero", has_point: true, point_anchor: ImageAnchor.Center, doing: "Looks right", doing_zh: "确认首屏预览", x_ratio: 0.26, y_px: 172.0 });
    ac.cursors.push(LiveCursor { agent_id: "coder", block_id: "rollout-code", in_suggestion: "s-date", typing: true, doing: "Fixing the date", doing_zh: "修正上线日期", x_ratio: 0.48, y_px: 294.0 });

    ac.table_rows.push(TableRow {
        c0: TableCell { text: "Deliverable", text_zh: "交付项" },
        c1: TableCell { text: "Owner", text_zh: "负责人" },
        c2: TableCell { text: "Status", text_zh: "状态" },
        c3: TableCell { text: "Target", text_zh: "目标日期" },
    });
    ac.table_rows.push(TableRow {
        c0: TableCell { text: "Daily project brief engine", text_zh: "项目每日简报引擎" },
        c1: TableCell { text: "Coder", text_zh: "编码智能体" },
        c2: TableCell { text: "Ready", text_zh: "已就绪", tone: CellTone.Green },
        c3: TableCell { text: "Nov 3", text_zh: "11月3日" },
    });
    ac.table_rows.push(TableRow {
        c0: TableCell { text: "Monday hero interactive preview", text_zh: "周一首屏交互预览" },
        c1: TableCell { text: "Designer", text_zh: "设计智能体" },
        c2: TableCell { text: "Resizing", text_zh: "调优尺寸", tone: CellTone.Blue },
        c3: TableCell { text: "Nov 3", text_zh: "11月3日" },
    });
    ac.table_rows.push(TableRow {
        c0: TableCell { text: "Waitlist & GA rollout post", text_zh: "候补名单与全量公告" },
        c1: TableCell { text: "Researcher", text_zh: "研究智能体" },
        c2: TableCell { text: "In review", text_zh: "审校中", tone: CellTone.Amber },
        c3: TableCell { text: "Nov 10", text_zh: "11月10日" },
    });

    let add_n = clamp(extra_rows, 0, 3);
    for r in 0..add_n {
        let lbl_en: const u8[:] = if r == 0 { "Launch checklist #4" } else if r == 1 { "Launch checklist #5" } else { "Launch checklist #6" };
        let lbl_zh: const u8[:] = if r == 0 { "发布核对项 #4" } else if r == 1 { "发布核对项 #5" } else { "发布核对项 #6" };
        ac.table_rows.push(TableRow {
            c0: TableCell { text: lbl_en, text_zh: lbl_zh },
            c1: TableCell { text: "Writer", text_zh: "撰稿智能体" },
            c2: TableCell { text: "Drafting", text_zh: "起草中", tone: CellTone.Blue },
            c3: TableCell { text: "Nov 10", text_zh: "11月10日" },
        });
    }
}

fn pointer_arrow_canvas(ui: kui_ui::Ui&, accent: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(2.5, 2.0));
    pb.line_to(kui_ui::point(13.5, 8.0));
    pb.line_to(kui_ui::point(8.6, 9.6));
    pb.line_to(kui_ui::point(6.8, 14.5));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x18181b));
    pb.stroke_into(dl, 1.4, kgpui::white(), true);
    pb.reset();
    pb.add_circle(8.2, 9.0, 1.3, 10);
    pb.fill_into(dl, accent);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn avatar_arc_canvas(ui: kui_ui::Ui&, col: kgpui::Hsla, spin_angle: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_arc(13.0, 13.0, 11.8, spin_angle, spin_angle + TAU * 0.72, 18);
    pb.stroke_into(dl, 1.5, col, true);
    kui_ui::canvas_el(ui, 26.0, 26.0, dl.vertices)
}

fn render_gliding_pointer(ui: kui_ui::Ui&, p: kui::ProPalette, gp: GlidingPointer) -> kui_ui::El {
    let flag_bg = if p.dark { kui_ui::rgb(0xeaeaef).opacity(0.95) } else { kui_ui::rgb(0x1c1c20).opacity(0.95) };
    let flag_ink = if p.dark { kui_ui::rgb(0x16161a) } else { kui_ui::rgb(0xf4f4f6) };
    let flag_muted = if p.dark { kui_ui::rgb(0x56565e) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.65) };
    let flag_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.55) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.12) };
    let caret_ink = if p.dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x18181b) };

    let arrow_top: f32 = if gp.free_handle { -1.0 } else { 11.0 };
    let flag_top: f32 = if gp.free_handle { 12.0 } else { 23.0 };
    let flag_left: f32 = if gp.free_handle { 10.0 } else { 12.0 };

    var pill_inner = kui_ui::div(ui).px_pad(8.0).py_pad(4.0).flex_col().gap(1.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between().gap(7.0)
                .child(kui_ui::text_el(ui, gp.name).text_size(11.0).font_semibold().text_color(flag_ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, gp.cost_tag).text_size(10.0).font_mono().font_medium().text_color(flag_muted).whitespace_nowrap())
        );
    if !gp.dimmed && gp.doing.len > 0 {
        pill_inner = pill_inner.child(kui_ui::text_el(ui, gp.doing).text_size(10.0).text_color(flag_muted).whitespace_nowrap());
    }

    let pill = kui_ui::div(ui).id_u64(gp.eid).role(kgpui::Role.Button).aria_label(gp.name).tab_index(0)
        .absolute().left(flag_left).top(flag_top).rounded(7.5).bg(flag_bg).border_1().border_color(flag_bdr).shadow_md().overflow_hidden()
        .cursor_pointer().flex_col()
        .child(pill_inner)
        .child(kui_ui::div(ui).w_full().h(2.0).bg_gradient(gp.color.opacity(0.85), p.blue.opacity(0.65), 1.57));

    var wrap = kui_ui::div(ui).absolute().left(gp.target_x).top(gp.target_y).w(150.0).h(58.0);
    if !gp.free_handle && (gp.typing || gp.caret_blink_on) {
        wrap = wrap.child(kui_ui::div(ui).absolute().left(0.0).top(0.0).w(1.8).h(16.0).rounded(1.0).bg(caret_ink.opacity(0.92)));
    }
    wrap = wrap
        .child(kui_ui::div(ui).absolute().left(-1.0).top(arrow_top).child(pointer_arrow_canvas(ui, gp.color)))
        .child(pill);
    if gp.dimmed { wrap = wrap.opacity(0.22); }
    wrap
}

fn agent_cost_str(cents: i64) -> u8[..16] {
    var out: u8[..16] = [];
    out.append(str("$", cents / 100, ".", if (cents % 100) < 10 { "0" } else { "" }, cents % 100));
    out
}

fn render(ac: AgentCursors&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(ac.id_str);
    let eid_tab_doc = kui_ui::eid_index(base, 1);
    let eid_tab_tbl = kui_ui::eid_index(base, 2);
    let eid_accept_all = kui_ui::eid_index(base, 3);
    let eid_sug0 = kui_ui::eid_index(base, 10);
    let eid_sug1 = kui_ui::eid_index(base, 11);
    let eid_pop_close = kui_ui::eid_index(base, 12);
    let eid_pop_rej = kui_ui::eid_index(base, 13);
    let eid_pop_acc = kui_ui::eid_index(base, 14);
    let eid_cmt_pin = kui_ui::eid_index(base, 15);
    let eid_cmt_fold = kui_ui::eid_index(base, 16);
    let eid_cmt_reply = kui_ui::eid_index(base, 17);
    let eid_cmt_res = kui_ui::eid_index(base, 18);
    let eid_add_row = kui_ui::eid_index(base, 19);

    let now_s = (kui_ui::now_secs() - floor(kui_ui::now_secs() / 3600.0) * 3600.0) as f32;
    if !rm && ac.live_demo { ui.request_animation_frame(); }

    if ui.was_clicked(eid_tab_doc) { ac.active_tab = 0; }
    if ui.was_clicked(eid_tab_tbl) { ac.active_tab = 1; }
    if ui.was_clicked(eid_accept_all) {
        for i in 0..ac.suggestions.len {
            if ac.suggestions[i].state == 0 { ac.suggestions[i].state = 1; }
        }
        ac.open_sug_idx = -1;
        ac.toast_kind = 2;
        ac.toast_started = now_s;
    }
    for ai in 0..ac.agents.len {
        let fid = kui_ui::eid_index(base, 30 + ai);
        if ui.was_clicked(fid) {
            ac.following_idx = if ac.following_idx == ai { -1 } else { ai };
        }
        let pid = kui_ui::eid_index(base, 40 + ai);
        if ui.was_clicked(pid) {
            if ai == 3 && !ac.comments[0].resolved {
                ac.comments[0].open = !ac.comments[0].open;
            } else if ai == 1 && ac.suggestions[0].state == 0 {
                ac.open_sug_idx = if ac.open_sug_idx == 0 { -1 } else { 0 };
            } else {
                ac.following_idx = if ac.following_idx == ai { -1 } else { ai };
            }
        }
    }
    if ui.was_clicked(eid_sug0) && ac.suggestions[0].state == 0 {
        ac.open_sug_idx = if ac.open_sug_idx == 0 { -1 } else { 0 };
    }
    if ui.was_clicked(eid_sug1) && ac.suggestions[1].state == 0 {
        ac.open_sug_idx = if ac.open_sug_idx == 1 { -1 } else { 1 };
    }
    if ui.was_clicked(eid_pop_close) || ui.key_pressed_named("Escape") {
        ac.open_sug_idx = -1;
    }
    if ui.was_clicked(eid_pop_acc) && ac.open_sug_idx >= 0 && ac.open_sug_idx < ac.suggestions.len {
        ac.suggestions[ac.open_sug_idx].state = 1;
        ac.open_sug_idx = -1;
        ac.toast_kind = 1;
        ac.toast_started = now_s;
    }
    if ui.was_clicked(eid_pop_rej) && ac.open_sug_idx >= 0 && ac.open_sug_idx < ac.suggestions.len {
        ac.suggestions[ac.open_sug_idx].state = 2;
        ac.open_sug_idx = -1;
    }
    if ui.was_clicked(eid_cmt_pin) { ac.comments[0].open = true; }
    if ui.was_clicked(eid_cmt_fold) { ac.comments[0].open = false; }
    if ui.was_clicked(eid_cmt_reply) { ac.comments[0].replied = true; }
    if ui.was_clicked(eid_cmt_res) {
        ac.comments[0].resolved = true;
        ac.comments[0].open = false;
        ac.toast_kind = 3;
        ac.toast_started = now_s;
    }
    if ui.was_clicked(eid_add_row) && ac.extra_rows < 3 {
        ac.extra_rows += 1;
    }

    var pending_sugs: i64 = 0;
    for s in ac.suggestions { if s.state == 0 { pending_sugs += 1; } }
    var total_cents: i64 = 0;
    for a in ac.agents { total_cents += a.cost_cents; }
    let cost_buf = agent_cost_str(total_cents);

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let sheet_w: f32 = clamp(ui.viewport_w - 40.0, 680.0, 720.0);

    // Top view switcher tabs (Doc / Table)
    let tabs_bar = kui_ui::div(ui).w(sheet_w).mb(6.0).flex_row().items_center()
        .child(
            kui_ui::div(ui).h(32.0).p(2.0).rounded(8.0).bg(p.chip).border_1().border_color(p.line_soft)
                .flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui).id_u64(eid_tab_doc).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Doc", "文档")).tab_index(0)
                        .h(26.0).px_pad(12.0).rounded(6.0).bg(if ac.active_tab == 0 { card_bg } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Doc", "文档")).text_size(12.5).font_medium().text_color(if ac.active_tab == 0 { p.ink } else { p.muted }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(eid_tab_tbl).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Table", "表格")).tab_index(0)
                        .h(26.0).px_pad(12.0).rounded(6.0).bg(if ac.active_tab == 1 { card_bg } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Table", "表格")).text_size(12.5).font_medium().text_color(if ac.active_tab == 1 { p.ink } else { p.muted }).whitespace_nowrap())
                )
        );

    // Header people avatar rings
    let spin_a = if rm { -(PI as f32) * 0.5 } else { (now_s / 0.85 - floor(now_s / 0.85)) * TAU };
    var people_row = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    for ai in 0..ac.agents.len {
        let ag = ac.agents[ai];
        let is_fol = ac.following_idx == ai;
        let ag_lbl = kui::tr(ui, ag.name, ag.name_zh);
        let bm, _ = kui::infer_app_brand(ag.provider);
        people_row = people_row.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 30 + ai)).role(kgpui::Role.Button).aria_label(ag_lbl).tab_index(0)
                .size(26.0).rounded_full().bg(if is_fol { ag.color.opacity(0.18) } else { card_bg })
                .border_1().border_color(if is_fol { ag.color } else { p.line }).cursor_pointer().relative()
                .flex_row().items_center().justify_center()
                .child(kui_ui::div(ui).absolute().inset_0().child(avatar_arc_canvas(ui, ag.color, spin_a)))
                .child(kui::brand_mark_el(ui, bm, 13.0, p.ink))
        );
    }

    var sug_lbl: u8[..40] = [];
    if pending_sugs == 0 {
        sug_lbl.append(kui::tr(ui, "All accepted", "已全部采纳"));
    } else if pending_sugs == 1 {
        sug_lbl.append(kui::tr(ui, "1 suggestion", "1 处建议"));
    } else {
        sug_lbl.append(str(pending_sugs, " ", kui::tr(ui, "suggestions", "处建议")));
    }

    var hdr = kui_ui::div(ui).w_full().h(44.0).px_pad(14.0).border_b_1().border_color(p.line)
        .flex_row().items_center().gap(8.0)
        .child(kui_ui::svg_el(ui, DOC_ICON_SVG, 15.5, 24.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, ac.title, ac.title_zh)).flex_1().min_w(0.0).text_size(12.5).font_medium().text_color(p.muted).truncate())
        .child(people_row)
        .child(kui_ui::text_el(ui, sug_lbl).flex_none().text_size(11.5).text_color(if pending_sugs == 0 { p.green_ink } else { p.muted }).whitespace_nowrap())
        .child(kui_ui::text_el(ui, cost_buf).flex_none().text_size(12.0).font_mono().font_semibold().text_color(p.strong).whitespace_nowrap());

    if pending_sugs > 0 {
        hdr = hdr.child(
            kui_ui::div(ui).id_u64(eid_accept_all).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Accept all", "全部采纳")).tab_index(0)
                .h(27.0).px_pad(10.0).rounded(6.5).bg(p.primary).cursor_pointer().flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Accept all", "全部采纳")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );
    }

    var body = kui_ui::div(ui).w_full().relative();
    if ac.active_tab == 1 {
        // Table view
        var tbl = kui_ui::div(ui).w_full().rounded(10.0).border_1().border_color(p.line).overflow_hidden().flex_col();
        for ri in 0..ac.table_rows.len {
            let r = ac.table_rows[ri];
            let is_h = ri == 0;
            var row_el = kui_ui::div(ui).w_full().h(38.0).px_pad(14.0).flex_row().items_center().gap(10.0);
            if ri > 0 { row_el = row_el.border_t_1().border_color(p.line); }
            if is_h { row_el = row_el.bg(p.subtle); }

            let s2_el = if is_h || r.c2.tone == CellTone.None {
                kui_ui::text_el(ui, kui::tr(ui, r.c2.text, r.c2.text_zh)).text_size(if is_h { 11.5 } else { 12.5 }).text_color(if is_h { p.muted } else { p.ink }).truncate()
            } else {
                let tn = match r.c2.tone { Green => kui::ProTone.Green, Blue => kui::ProTone.Blue, Amber => kui::ProTone.Amber, _ => kui::ProTone.Neutral };
                kui::pro_badge(ui, kui::tr(ui, r.c2.text, r.c2.text_zh), tn, false)
            };

            row_el = row_el
                .child(kui_ui::div(ui).w_pct(0.40).min_w(0.0).child(kui_ui::text_el(ui, kui::tr(ui, r.c0.text, r.c0.text_zh)).text_size(if is_h { 11.5 } else { 12.5 }).font_medium().text_color(if is_h { p.muted } else { p.ink }).truncate()))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, kui::tr(ui, r.c1.text, r.c1.text_zh)).text_size(if is_h { 11.5 } else { 12.5 }).text_color(if is_h { p.muted } else { p.ink }).truncate()))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().child(s2_el))
                .child(kui_ui::div(ui).w(84.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, r.c3.text, r.c3.text_zh)).text_size(if is_h { 11.5 } else { 12.5 }).text_color(p.muted).whitespace_nowrap()));
            tbl = tbl.child(row_el);
        }

        tbl = tbl.child(
            kui_ui::div(ui).w_full().h(38.0).px_pad(10.0).border_t_1().border_color(p.line).flex_row().items_center()
                .child(
                    kui_ui::div(ui).id_u64(eid_add_row).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Add deliverable", "添加交付项")).tab_index(0)
                        .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add deliverable", "添加交付项")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                )
        );

        let slot = if rm { 0 } else { ((now_s / 2.6) as i64) % 2 };
        body = kui_ui::div(ui).w_full().min_h(340.0).p(24.0).relative()
            .child(tbl)
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 41),
                target_x: if slot == 0 { 386.0 } else { 408.0 },
                target_y: if slot == 0 { 86.0 } else { 124.0 },
                dimmed: ac.following_idx >= 0 && ac.following_idx != 1,
                free_handle: true, color: ac.agents[1].color,
                name: kui::tr(ui, "Researcher", "研究智能体"), cost_tag: "$0.24",
                doing: kui::tr(ui, "Verifying owners", "核对负责人"),
            }))
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 43),
                target_x: if slot == 0 { 508.0 } else { 496.0 },
                target_y: if slot == 0 { 160.0 } else { 88.0 },
                dimmed: ac.following_idx >= 0 && ac.following_idx != 3,
                free_handle: true, color: ac.agents[3].color,
                name: kui::tr(ui, "Coder", "编码智能体"), cost_tag: "$0.12",
                doing: kui::tr(ui, "Syncing rollout dates", "同步上线排期"),
            }));
    } else {
        // Document view
        let phase_slot = if rm { 0 } else { ((now_s / 2.8) as i64) % 3 };
        let caret_on = rm || (((now_s * 1.8) as i64) % 2) == 0;
        let hero_wave: f32 = if rm { 0.5 } else { 0.5 + 0.5 * sin(now_s * 1.15) };
        let hero_w: f32 = 196.0 + 8.0 * hero_wave;
        let hero_h: f32 = 90.0;

        let s0 = ac.suggestions[0];
        let s1 = ac.suggestions[1];

        // Title line with Writer targeting trailing word
        let title_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Pulse 2.0 – launch", "Pulse 2.0 –")).text_size(19.0).font_semibold().text_color(p.strong))
            .child(
                kui_ui::div(ui).px_pad(4.0).rounded(4.0).bg(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.045) })
                    .child(kui_ui::text_el(ui, kui::tr(ui, "brief", "发布简报")).text_size(19.0).font_medium().text_color(p.muted))
            );

        // Paragraph 1 with Researcher suggestion ("about 40%" -> "38%")
        var p1_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap_x(4.0).gap_y(2.0)
            .child(kui_ui::text_el(ui, "Teams lose").text_size(13.0).text_color(p.text));
        if s0.state == 0 {
            p1_row = p1_row.child(
                kui_ui::div(ui).id_u64(eid_sug0).role(kgpui::Role.Button).aria_label("38%").tab_index(0)
                    .px_pad(3.0).rounded(4.0).bg(ac.agents[1].color.opacity(if ac.open_sug_idx == 0 { 0.22 } else { 0.10 }))
                    .border_b_1().border_color(ac.agents[1].color).cursor_pointer().flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, "about 40%").text_size(12.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "38%").text_size(13.0).font_semibold().text_color(p.strong))
            );
        } else {
            p1_row = p1_row.child(kui_ui::text_el(ui, if s0.state == 1 { "38%" } else { "about 40%" }).text_size(13.0).font_medium().text_color(p.ink));
        }
        p1_row = p1_row.child(kui_ui::text_el(ui, "of their week to status updates. Pulse turns that into a short daily brief.").text_size(13.0).text_color(p.text));

        // Left-floated hero media preview + beside copy
        let media_bg = if p.dark { kui_ui::rgb(0x252529) } else { kui_ui::rgb(0xebebee) };
        let hero_card = kui_ui::div(ui).w(hero_w).h(hero_h).flex_none().rounded(10.0).bg(media_bg).border_1().border_color(p.line).relative().overflow_hidden()
            .flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui, PLAY_SOLID_SVG, 16.0, 24.0, p.ink));
        let hero_row = kui_ui::div(ui).w_full().flex_row().items_start().gap(16.0)
            .child(hero_card)
            .child(kui_ui::text_el(ui, kui::tr(ui, ac.blocks[3].text, ac.blocks[3].text_zh)).flex_1().min_w(0.0).text_size(12.5).text_color(p.text));

        // Rollout code block with Coder suggestion ("second week of November" -> "Nov 10")
        let code_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.025) };
        var code_line3 = kui_ui::div(ui).pl(14.0).flex_row().items_center().gap(4.0)
            .child(kui_ui::text_el(ui, "everyone: \"").text_size(11.5).font_mono().text_color(p.ink));
        if s1.state == 0 {
            code_line3 = code_line3.child(
                kui_ui::div(ui).id_u64(eid_sug1).role(kgpui::Role.Button).aria_label("Nov 10").tab_index(0)
                    .px_pad(3.0).rounded(3.0).bg(ac.agents[3].color.opacity(if ac.open_sug_idx == 1 { 0.22 } else { 0.12 }))
                    .border_b_1().border_color(ac.agents[3].color).cursor_pointer().flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, "second week of November").text_size(11.0).font_mono().text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Nov 10").text_size(11.5).font_mono().font_semibold().text_color(p.strong))
            );
        } else {
            code_line3 = code_line3.child(kui_ui::text_el(ui, if s1.state == 1 { "Nov 10" } else { "second week of November" }).text_size(11.5).font_mono().text_color(p.ink));
        }
        code_line3 = code_line3.child(kui_ui::text_el(ui, "\",").text_size(11.5).font_mono().text_color(p.ink));

        let code_box = kui_ui::div(ui).w_full().px_pad(14.0).py_pad(10.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line).flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, "const rollout = {").text_size(11.5).font_mono().text_color(p.ink))
            .child(kui_ui::div(ui).pl(14.0).child(kui_ui::text_el(ui, "waitlist: \"Nov 3\",").text_size(11.5).font_mono().text_color(p.ink)))
            .child(code_line3)
            .child(kui_ui::text_el(ui, "};").text_size(11.5).font_mono().text_color(p.ink));

        let doc_col = kui_ui::div(ui).w_full().px_pad(36.0).pt(20.0).pb(26.0).flex_col().gap(11.0)
            .child(title_row)
            .child(p1_row)
            .child(hero_row)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Rollout", "上线排期")).text_size(14.0).font_semibold().text_color(p.strong))
            .child(code_box)
            .child(kui_ui::text_el(ui, kui::tr(ui, ac.blocks[6].text, ac.blocks[6].text_zh)).text_size(12.5).text_color(p.text))
            .child(kui_ui::text_el(ui, kui::tr(ui, "What ships", "本次交付")).text_size(14.0).font_semibold().text_color(p.strong))
            .child(
                kui_ui::div(ui).w_full().pl(6.0).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(kui_ui::div(ui).size(4.5).rounded_full().bg(p.faint).flex_none()).child(kui_ui::text_el(ui, kui::tr(ui, ac.blocks[8].text, ac.blocks[8].text_zh)).text_size(12.5).text_color(p.text)))
                    .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(kui_ui::div(ui).size(4.5).rounded_full().bg(p.faint).flex_none()).child(kui_ui::text_el(ui, kui::tr(ui, ac.blocks[9].text, ac.blocks[9].text_zh)).text_size(12.5).text_color(p.text)))
            );

        // 4 live gliding pointers (positioned cleanly across the document without colliding with prose lines)
        let wx: f32 = if phase_slot == 0 { 292.0 } else if phase_slot == 1 { 302.0 } else { 286.0 };
        let rx: f32 = if phase_slot == 0 { 92.0 } else if phase_slot == 1 { 100.0 } else { 86.0 };
        let dx: f32 = 36.0 + hero_w * (if phase_slot == 0 { 0.54 } else if phase_slot == 1 { 0.60 } else { 0.48 });
        let cx_p: f32 = 286.0 + phase_slot * 14.0;

        body = kui_ui::div(ui).w_full().relative()
            .child(doc_col)
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 40), target_x: wx, target_y: 16.0,
                dimmed: ac.following_idx >= 0 && ac.following_idx != 0,
                caret_blink_on: caret_on, color: ac.agents[0].color,
                name: kui::tr(ui, "Writer", "撰稿智能体"), cost_tag: "$0.11", doing: kui::tr(ui, "Renaming", "打磨简报标题"),
            }))
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 41), target_x: rx, target_y: 76.0,
                dimmed: ac.following_idx >= 0 && ac.following_idx != 1,
                caret_blink_on: caret_on, color: ac.agents[1].color,
                name: kui::tr(ui, "Researcher", "研究智能体"), cost_tag: "$0.24", doing: kui::tr(ui, "Fixing the number", "核准数据指标"),
            }))
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 42), target_x: dx, target_y: 158.0,
                dimmed: ac.following_idx >= 0 && ac.following_idx != 2,
                free_handle: true, color: ac.agents[2].color,
                name: kui::tr(ui, "Designer", "设计智能体"), cost_tag: "$0.17", doing: kui::tr(ui, "Looks right", "确认首屏预览"),
            }))
            .child(render_gliding_pointer(ui, p, GlidingPointer {
                eid: kui_ui::eid_index(base, 43), target_x: cx_p, target_y: 274.0,
                dimmed: ac.following_idx >= 0 && ac.following_idx != 3,
                typing: true, caret_blink_on: true, color: ac.agents[3].color,
                name: kui::tr(ui, "Coder", "编码智能体"), cost_tag: "$0.12", doing: kui::tr(ui, "Fixing the date", "修正上线日期"),
            }));

        // Margin comment pin or expanded comment card
        let cmt = ac.comments[0];
        if !cmt.resolved {
            let pin_bg = if p.dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x141416) };
            let pin_ink = if p.dark { kui_ui::rgb(0x141416) } else { kui_ui::rgb(0xffffff) };
            let pin_soft = if p.dark { kgpui::hsla(0.0, 0.0, 0.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.14) };
            if cmt.open {
                var ccard = kui_ui::div(ui).absolute().right(14.0).top(cmt.y).z_index(12)
                    .w(244.0).p(10.0).rounded(10.0).bg(pin_bg).border_1().border_color(pin_soft).shadow_lg().flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, pin_ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Coder", "编码智能体")).flex_1().min_w(0.0).text_size(12.0).font_semibold().text_color(pin_ink).truncate())
                            .child(kui_ui::text_el(ui, kui::tr(ui, "now", "刚刚")).text_size(10.5).text_color(pin_ink.opacity(0.55)))
                            .child(
                                kui_ui::div(ui).id_u64(eid_cmt_fold).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Collapse comment", "收起评论")).tab_index(0)
                                    .size(20.0).rounded(5.0).hover_bg(pin_soft).cursor_pointer().flex_row().items_center().justify_center()
                                    .child(kui::pro_icon(ui, kui::ProIcon.Minus, 11.0, pin_ink.opacity(0.75)))
                            )
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, cmt.text, cmt.text_zh)).text_size(12.0).text_color(pin_ink.opacity(0.88)));
                if cmt.replied {
                    ccard = ccard.child(
                        kui_ui::div(ui).px_pad(8.0).py_pad(4.0).rounded(6.0).bg(pin_soft)
                            .child(kui_ui::text_el(ui, str(kui::tr(ui, "You", "你"), ": ", kui::tr(ui, "Use \"Nov 3\" everywhere", "统一采用 \"Nov 3\" 格式"))).text_size(11.0).text_color(pin_ink.opacity(0.85)))
                    );
                }
                ccard = ccard.child(
                    kui_ui::div(ui).pt(2.0).flex_row().items_center().gap(6.0)
                        .child(
                            kui_ui::div(ui).id_u64(eid_cmt_reply).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reply to comment", "快速回复")).tab_index(0)
                                .flex_1().min_w(0.0).h(26.0).px_pad(8.0).rounded(6.0).bg(pin_soft).cursor_pointer().flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Reply “Use Nov 3”…", "回复“统一用 Nov 3”…")).text_size(11.0).text_color(pin_ink.opacity(0.82)).truncate())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(eid_cmt_res).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Resolve comment", "标记评论已解决")).tab_index(0)
                                .size(26.0).rounded(6.0).bg(pin_ink).cursor_pointer().flex_none().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green))
                        )
                );
                body = body.child(ccard);
            } else {
                body = body.child(
                    kui_ui::div(ui).id_u64(eid_cmt_pin).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Comment from Coder", "查看编码智能体评论")).tab_index(0)
                        .absolute().left(10.0).top(cmt.y).size(26.0).rounded_full().bg(pin_bg).border_1().border_color(pin_soft).shadow_md().cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 13.0, pin_ink))
                );
            }
        }

        // Open suggestion review popover
        if ac.open_sug_idx >= 0 && ac.open_sug_idx < ac.suggestions.len && ac.suggestions[ac.open_sug_idx].state == 0 {
            let sug = ac.suggestions[ac.open_sug_idx];
            let ag_i: i64 = if sug.agent == "coder" { 3 } else { 1 };
            let ag = ac.agents[ag_i];
            let bm, _ = kui::infer_app_brand(ag.provider);
            let top_y: f32 = if ac.open_sug_idx == 1 { 200.0 } else { 86.0 };
            body = body.child(
                kui_ui::div(ui).absolute().right(20.0).top(top_y).z_index(14)
                    .w(260.0).p(11.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(7.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                    .child(kui::brand_mark_el(ui, bm, 14.0, p.ink))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, ag.name, ag.name_zh)).text_size(12.0).font_semibold().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "suggests", "建议")).text_size(11.5).text_color(p.muted))
                            )
                            .child(
                                kui_ui::div(ui).id_u64(eid_pop_close).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close", "关闭")).tab_index(0)
                                    .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                            )
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, sug.note, sug.note_zh)).text_size(12.0).text_color(p.text))
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(6.0)
                            .child(
                                kui_ui::div(ui).id_u64(eid_pop_rej).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reject", "拒绝")).tab_index(0)
                                    .h(26.0).px_pad(9.0).rounded(6.0).bg(p.panel).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().justify_center()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).id_u64(eid_pop_acc).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Accept", "采纳")).tab_index(0)
                                    .h(26.0).px_pad(10.0).rounded(6.0).bg(p.primary).cursor_pointer()
                                    .flex_row().items_center().justify_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.on_primary))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Accept", "采纳")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                            )
                    )
            );
        }
    }

    let sheet = kui_ui::div(ui).w(sheet_w).rounded(12.0).bg(card_bg).border_1().border_color(p.line).shadow_md().overflow_hidden().flex_col()
        .child(hdr)
        .child(body);

    var root_el = kui_ui::div(ui).w_full().h_full().bg(p.page).p(14.0).relative().flex_col().items_center().justify_center()
        .child(tabs_bar)
        .child(sheet);

    if ac.toast_kind != 0 && (now_s - ac.toast_started) >= 0.0 && (now_s - ac.toast_started) < 3.5 {
        let msg = if ac.toast_kind == 1 {
            kui::tr(ui, "Suggestion accepted", "已采纳修改建议")
        } else if ac.toast_kind == 2 {
            kui::tr(ui, "2 suggestions accepted", "2 处建议已全部采纳")
        } else {
            kui::tr(ui, "Comment resolved", "评论已标记已解决")
        };
        root_el = root_el.child(
            kui_ui::div(ui).absolute().bottom(14.0).right(18.0).z_index(25)
                .child(kui::pro_toast_banner(ui, msg, p.green))
        );
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-cursors-demo-store");
    let s0_id = kui_ui::eid_index(st_base, 0);
    let s1_id = kui_ui::eid_index(st_base, 1);

    var tab: i64 = 0;
    var fol: i64 = -1;
    var sug0: i64 = 0;
    var sug1: i64 = 0;
    var open_s: i64 = -1;
    var cmt_st: i64 = 0;
    var ex_rows: i64 = 0;
    var tk: i64 = 0;
    var ts: f32 = -10.0;
    {
        let s0 .= ui.state_of(s0_id);
        if !s0.initialized {
            s0.initialized = true;
            s0.int_val = 0;
            s0.scroll_x = -1.0;
            s0.scroll_y = -1.0;
        }
        let packed = s0.int_val;
        tab = packed & 1;
        sug0 = (packed >> 1) & 3;
        sug1 = (packed >> 3) & 3;
        cmt_st = (packed >> 5) & 3;
        ex_rows = (packed >> 7) & 3;
        fol = s0.scroll_x as i64;
        open_s = s0.scroll_y as i64;
    }
    {
        let s1 .= ui.state_of(s1_id);
        tk = s1.int_val;
        ts = s1.float_val;
    }

    var ac = AgentCursors { .. };
    populate_default_cursors(ac, "agent-cursors-demo", sug0, sug1, cmt_st, ex_rows);
    ac.active_tab = tab;
    ac.following_idx = fol;
    ac.open_sug_idx = open_s;
    ac.toast_kind = tk;
    ac.toast_started = ts;

    let el = render(ac, ui);

    let new_cmt: i64 = if ac.comments[0].resolved { 3 } else if ac.comments[0].replied { 2 } else if ac.comments[0].open { 1 } else { 0 };
    let new_packed = (ac.active_tab & 1)
        | ((ac.suggestions[0].state & 3) << 1)
        | ((ac.suggestions[1].state & 3) << 3)
        | ((new_cmt & 3) << 5)
        | ((ac.extra_rows & 3) << 7);

    {
        let s0 .= ui.state_of(s0_id);
        s0.int_val = new_packed;
        s0.scroll_x = ac.following_idx;
        s0.scroll_y = ac.open_sug_idx;
    }
    {
        let s1 .= ui.state_of(s1_id);
        s1.int_val = ac.toast_kind;
        s1.float_val = ac.toast_started;
    }
    el
}
