// AgentSequence — Interactive UML sequence diagram of an autonomous multi-agent run.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_sequence.rs.

namespace kui_agent_sequence;

import std;
import math;
import engine.color;
import engine.geom;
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

let GUTTER_W: f32 = 42.0;
let MSG_ROW_H: f32 = 38.0;
let SELF_ROW_H: f32 = 44.0;
let FRAME_TOP_PAD: f32 = 18.0;
let FRAME_BOT_PAD: f32 = 6.0;

enum SeqParticipantKind {
    Person,
    Agent,
    Tool,
}

struct SeqParticipant {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    kind: SeqParticipantKind = SeqParticipantKind.Agent,
    logo: const u8[:] = "",
    model: const u8[:] = "",
    description: const u8[:] = "",
    description_zh: const u8[:] = "",
}

enum SeqMessageKind {
    Call,
    Reply,
}

enum SeqMessageStatus {
    Ok,
    Failed,
    Waiting,
}

struct SeqMessage {
    id: const u8[:] = "",
    from_idx: i64 = 0,
    to_idx: i64 = 0,
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    kind: SeqMessageKind = SeqMessageKind.Call,
    reply_to_idx: i64 = -1,
    status: SeqMessageStatus = SeqMessageStatus.Ok,
    at_ms: i64 = 0,
    frame: const u8[:] = "",
    detail: const u8[:] = "",
}

enum SequenceSelection {
    None,
    Participant,
    Message,
}

enum AgentSequenceEvent {
    SelectionChanged,
    ReplayStarted,
}

struct ComputedSeqRow {
    msg_idx: i64 = 0,
    from_col: i64 = 0,
    to_col: i64 = 0,
    top_y: f32 = 0.0,
    height: f32 = 38.0,
    arrow_y: f32 = 24.5,
}

struct ComputedSeqFrame {
    label: const u8[:] = "",
    min_col: i64 = 0,
    max_col: i64 = 0,
    top_y: f32 = 0.0,
    height: f32 = 0.0,
}

struct ComputedActivationBar {
    col: i64 = 0,
    top_y: f32 = 0.0,
    bottom_y: f32 = 0.0,
    open: bool = false,
}

root struct ComputedSequenceLayout {
    rows: ComputedSeqRow[>..] = [],
    frames: ComputedSeqFrame[>..] = [],
    activations: ComputedActivationBar[>..] = [],
    total_h: f32 = 96.0,
}

root struct AgentSequence {
    id_str: const u8[:] = "checkout-sequence",
    title: const u8[:] = "Fix the checkout crash",
    participants: SeqParticipant[>..] = [],
    messages: SeqMessage[>..] = [],
    running: bool = true,
    show_times: bool = true,
    replay_mode: bool = false,
    sel_kind: SequenceSelection = SequenceSelection.None,
    sel_idx: i64 = -1,
    started_at: f32 = 0.0,
    loading: bool = false,
    empty: bool = false,
}

fn dl_fill_rect(dl: kui_ui::DrawList&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x, y));
    pb.line_to(kui_ui::point(x + w, y));
    pb.line_to(kui_ui::point(x + w, y + h));
    pb.line_to(kui_ui::point(x, y + h));
    pb.fill_into(dl, col);
}

fn dl_stroke_rect(dl: kui_ui::DrawList&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla, sw: f32) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x, y));
    pb.line_to(kui_ui::point(x + w, y));
    pb.line_to(kui_ui::point(x + w, y + h));
    pb.line_to(kui_ui::point(x, y + h));
    pb.line_to(kui_ui::point(x, y));
    pb.stroke_into(dl, sw, col, true);
}

fn populate_default_sequence(asq: AgentSequence&) {
    asq.participants.clear();
    asq.participants.push(SeqParticipant {
        id: "you", name: "You", name_zh: "您", kind: SeqParticipantKind.Person,
        description: "Prompt author & final reviewer", description_zh: "发起修复请求并进行最终确认",
    });
    asq.participants.push(SeqParticipant {
        id: "lead", name: "Lead", name_zh: "主控", kind: SeqParticipantKind.Agent, model: "Claude Opus",
        description: "Coordinates root-cause lookup, patch, and preview", description_zh: "统筹根因排查、分支补丁与预览部署",
    });
    asq.participants.push(SeqParticipant {
        id: "research", name: "Researcher", name_zh: "检索", kind: SeqParticipantKind.Agent, model: "Claude Sonnet",
        description: "Searches repository symbols and stack traces", description_zh: "检索代码符号引用与崩溃调用栈",
    });
    asq.participants.push(SeqParticipant {
        id: "coder", name: "Coder", name_zh: "编码", kind: SeqParticipantKind.Agent, model: "GPT-6 Sol",
        description: "Applies empty-cart guard and triggers preview deploys", description_zh: "编写空购物车守卫代码并触发预览部署",
    });
    asq.participants.push(SeqParticipant {
        id: "github", name: "GitHub", name_zh: "GitHub", kind: SeqParticipantKind.Tool, logo: "github",
        description: "Code search & pull request API", description_zh: "代码检索与合并请求接口",
    });
    asq.participants.push(SeqParticipant {
        id: "vercel", name: "Vercel", name_zh: "Vercel", kind: SeqParticipantKind.Tool, logo: "vercel",
        description: "Ephemeral branch preview builder", description_zh: "分支预览环境自动构建服务",
    });

    asq.messages.clear();
    asq.messages.push(SeqMessage {
        id: "m1", from_idx: 0, to_idx: 1, label: "Fix the checkout crash", label_zh: "修复结算页崩溃",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 0, frame: "",
        detail: "POST /runs  {\"issue\": \"TypeError: null.subtotal on /checkout\"}",
    });
    asq.messages.push(SeqMessage {
        id: "m2", from_idx: 1, to_idx: 1, label: "Plan: find, patch, preview", label_zh: "规划：定位、修补、预览",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 2000, frame: "",
        detail: "1. Locate unguarded cart subtotal  2. Patch & test  3. Deploy preview",
    });
    asq.messages.push(SeqMessage {
        id: "m3", from_idx: 1, to_idx: 2, label: "Find the cause", label_zh: "定位崩溃根因",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 3000, frame: "PAR",
        detail: "delegated_task(target=\"checkout/cart.ts\")",
    });
    asq.messages.push(SeqMessage {
        id: "m4", from_idx: 1, to_idx: 3, label: "Prepare hotfix branch", label_zh: "准备热修复分支",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 3400, frame: "PAR",
        detail: "git checkout -b fix/empty-cart-crash",
    });
    asq.messages.push(SeqMessage {
        id: "m5", from_idx: 2, to_idx: 4, label: "search_code(\"emptyCart\")", label_zh: "search_code(\"emptyCart\")",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 5000, frame: "PAR",
        detail: "GET /search/code?q=emptyCart+repo:acme/storefront",
    });
    asq.messages.push(SeqMessage {
        id: "m6", from_idx: 4, to_idx: 2, label: "3 matches in cart.ts", label_zh: "cart.ts 中匹配 3 处",
        kind: SeqMessageKind.Reply, reply_to_idx: 4, status: SeqMessageStatus.Ok, at_ms: 6400, frame: "PAR",
        detail: "src/checkout/cart.ts:42, :142, :209",
    });
    asq.messages.push(SeqMessage {
        id: "m7", from_idx: 2, to_idx: 1, label: "Null total at cart.ts:142", label_zh: "cart.ts:142 存在空指针",
        kind: SeqMessageKind.Reply, reply_to_idx: 2, status: SeqMessageStatus.Ok, at_ms: 9600, frame: "",
        detail: "cart.items.reduce(...) called when cart === null",
    });
    asq.messages.push(SeqMessage {
        id: "m8", from_idx: 3, to_idx: 5, label: "deploy_preview(\"fix/cart\")", label_zh: "deploy_preview(\"fix/cart\")",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Failed, at_ms: 13000, frame: "RETRY",
        detail: "Error 422: Missing STRIPE_WEBHOOK_SECRET in preview target",
    });
    asq.messages.push(SeqMessage {
        id: "m9", from_idx: 3, to_idx: 5, label: "deploy_preview(\"fix/cart\", --env)", label_zh: "deploy_preview(\"fix/cart\", --env)",
        kind: SeqMessageKind.Call, reply_to_idx: -1, status: SeqMessageStatus.Ok, at_ms: 16000, frame: "RETRY",
        detail: "POST /v13/deployments (with preview secret bindings)",
    });
}

fn compute_sequence_layout(layout: ComputedSequenceLayout&, msgs: const SeqMessage[:], visible_count: i64) {
    layout.rows.clear();
    layout.frames.clear();
    layout.activations.clear();

    let count = min(visible_count, msgs.len);
    var y: f32 = 8.0;
    var idx: i64 = 0;
    while idx < count {
        let ftag = msgs[idx].frame;
        if ftag.len > 0 {
            let f_start_y = y;
            y += FRAME_TOP_PAD;
            var min_c = min(msgs[idx].from_idx, msgs[idx].to_idx);
            var max_c = max(msgs[idx].from_idx, msgs[idx].to_idx);
            while idx < count && msgs[idx].frame == ftag {
                let m = msgs[idx];
                min_c = min(min_c, min(m.from_idx, m.to_idx));
                max_c = max(max_c, max(m.from_idx, m.to_idx));
                let is_self = m.from_idx == m.to_idx;
                let rh = if is_self { SELF_ROW_H } else { MSG_ROW_H };
                let ay = y + (if is_self { 16.0 } else { 24.5 });
                layout.rows.push(ComputedSeqRow { msg_idx: idx, from_col: m.from_idx, to_col: m.to_idx, top_y: y, height: rh, arrow_y: ay });
                y += rh;
                idx += 1;
            }
            y += FRAME_BOT_PAD;
            layout.frames.push(ComputedSeqFrame { label: ftag, min_col: min_c, max_col: max_c, top_y: f_start_y, height: y - f_start_y });
            y += 6.0;
        } else {
            let m = msgs[idx];
            let is_self = m.from_idx == m.to_idx;
            let rh = if is_self { SELF_ROW_H } else { MSG_ROW_H };
            let ay = y + (if is_self { 16.0 } else { 24.5 });
            layout.rows.push(ComputedSeqRow { msg_idx: idx, from_col: m.from_idx, to_col: m.to_idx, top_y: y, height: rh, arrow_y: ay });
            y += rh;
            idx += 1;
        }
    }
    layout.total_h = max(96.0, y + 10.0);

    let rn = layout.rows.len;
    for i in 0..rn {
        let r = layout.rows[i];
        let m = msgs[r.msg_idx];
        if m.kind == SeqMessageKind.Call && r.from_col != r.to_col && m.status != SeqMessageStatus.Failed {
            var end_y: f32 = layout.total_h - 6.0;
            var is_open = true;
            for j in (i + 1)..rn {
                let r2 = layout.rows[j];
                let m2 = msgs[r2.msg_idx];
                if m2.kind == SeqMessageKind.Reply && m2.reply_to_idx == r.msg_idx {
                    end_y = max(r.arrow_y + 10.0, r2.arrow_y);
                    is_open = false;
                    break;
                }
            }
            var merged = false;
            let an = layout.activations.len;
            for k in 0..an {
                if layout.activations[k].col == r.to_col && r.arrow_y <= layout.activations[k].bottom_y + 2.0 {
                    layout.activations[k].bottom_y = max(layout.activations[k].bottom_y, end_y);
                    if is_open { layout.activations[k].open = true; }
                    merged = true;
                    break;
                }
            }
            if !merged {
                layout.activations.push(ComputedActivationBar { col: r.to_col, top_y: r.arrow_y, bottom_y: max(r.arrow_y + 14.0, end_y), open: is_open });
            }
        }
    }
}

fn format_seq_ms(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let total_s = ms / 1000;
    let m = total_s / 60;
    let s = total_s % 60;
    if s < 10 { out.append(str(m, ":0", s)); } else { out.append(str(m, ":", s)); }
    out
}

fn format_lat_s(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let t = (ms + 50) / 100;
    out.append(str(t / 10, ".", t % 10, "s"));
    out
}

fn participant_color(col_idx: i64, pt: SeqParticipant, p: kui::ProPalette) -> kgpui::Hsla {
    if pt.kind == SeqParticipantKind.Person { return p.ink; }
    if pt.kind == SeqParticipantKind.Tool { return p.muted; }
    if col_idx == 1 { return p.blue; }
    if col_idx == 2 { return p.purple; }
    if col_idx == 3 { return p.cyan; }
    p.green
}

fn render_pixel_mark(ui: kui_ui::Ui&, pt: SeqParticipant, col: kgpui::Hsla, busy: bool, now_s: f32) -> kui_ui::El {
    if pt.kind == SeqParticipantKind.Tool && pt.logo.len > 0 {
        return kui::pro_app_tile(ui, pt.logo, 16.0);
    }
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    let seed: i64 = if pt.kind == SeqParticipantKind.Person { 511 } else if pt.id == "lead" { 495 } else if pt.id == "research" { 365 } else { 442 };
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let bit = r * 3 + c;
            let on = ((seed >> bit) & 1) != 0;
            var alpha: f32 = if on { 1.0 } else { 0.0 };
            if busy && pt.kind == SeqParticipantKind.Agent {
                let wv = 0.55 + 0.45 * cos(now_s * 5.2 + bit * 0.7);
                alpha = if on { wv } else { 0.16 * wv };
            }
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.8).bg(col.with_alpha(alpha)));
        }
        grid = grid.child(row);
    }
    grid
}

fn render(ui: kui_ui::Ui&, asq: AgentSequence&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(asq.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_bdr = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.09) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.065) };
    let life_c = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.16) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.14) };
    let amber_c = if p.dark { kui_ui::rgb(0xffb35c) } else { kui_ui::rgb(0xe08a00) };
    let red_c = p.red;
    let blue_fg = if p.dark { kui_ui::rgb(0x6cbcff) } else { kui_ui::rgb(0x006dcb) };
    let frame_bdr = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.14) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.12) };

    let total_msgs = asq.messages.len;
    let elapsed_s = max(0.0, now_s - asq.started_at);

    var visible_msgs = total_msgs;
    var latest_prog: f32 = 1.0;
    if asq.replay_mode && total_msgs > 0 {
        let raw = elapsed_s / 0.55;
        let cnt = clamp((floor(raw) as i64) + 1, 1, total_msgs);
        let frac = raw - floor(raw);
        if cnt >= total_msgs && frac >= 0.92 {
            asq.replay_mode = false;
            visible_msgs = total_msgs;
            latest_prog = 1.0;
        } else {
            visible_msgs = cnt;
            latest_prog = clamp(frac / 0.78, 0.08, 1.0);
        }
    } else if elapsed_s < 0.72 && total_msgs > 0 {
        latest_prog = clamp(elapsed_s / 0.65, 0.10, 1.0);
    }

    var layout = ComputedSequenceLayout { .. };
    compute_sequence_layout(layout, asq.messages, visible_msgs);

    var working_cols: i64 = 0;
    let n_cols = asq.participants.len;
    for c in 0..n_cols {
        var open_here = false;
        for a in 0..layout.activations.len {
            if layout.activations[a].col == c && layout.activations[a].open { open_here = true; break; }
        }
        if asq.running && open_here { working_cols += 1; }
    }
    var failed_cnt: i64 = 0;
    var max_at_ms: i64 = 0;
    for i in 0..visible_msgs {
        if asq.messages[i].status == SeqMessageStatus.Failed { failed_cnt += 1; }
        if asq.messages[i].at_ms > max_at_ms { max_at_ms = asq.messages[i].at_ms; }
    }

    let replay_eid = kui_ui::eid_child(base_eid, "asq-replay");
    if ui.was_clicked(replay_eid) {
        asq.replay_mode = true;
        asq.sel_kind = SequenceSelection.None;
        asq.sel_idx = -1;
        asq.started_at = now_s;
    }

    let title_str: const u8[:] = if asq.title == "Fix the checkout crash" {
        kui::tr(ui, "Fix the checkout crash", "修复结算页崩溃")
    } else {
        asq.title
    };
    let msg_sfx: const u8[:] = if zh { " 条消息" } else { " messages" };

    var hdr_right = kui_ui::div(ui).flex_row().items_center().gap(10.0).flex_none();
    if working_cols > 0 {
        hdr_right = hdr_right.child(kui_ui::text_el(ui, str(working_cols, kui::tr(ui, " working", " 个执行中"))).text_size(12.0).text_color(blue_fg).whitespace_nowrap());
    }
    if failed_cnt > 0 {
        hdr_right = hdr_right.child(kui_ui::text_el(ui, str(failed_cnt, kui::tr(ui, " failed", " 次失败"))).text_size(12.0).text_color(red_c).whitespace_nowrap());
    }
    hdr_right = hdr_right
        .child(kui_ui::text_el(ui, str(layout.rows.len, msg_sfx)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, format_seq_ms(max_at_ms)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .id_u64(replay_eid)
                .size(22.0).rounded(5.0)
                .bg(if ui.is_hovered(replay_eid) { p.hover } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, p.muted))
        );

    let header = kui_ui::div(ui)
        .w_full().mb(14.0).flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, title_str).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap()))
        .child(hdr_right);

    var hov_part: i64 = -1;
    var hov_msg: i64 = -1;
    for c in 0..n_cols {
        let heid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "head"), c);
        if ui.is_hovered(heid) { hov_part = c; }
        if ui.was_clicked(heid) {
            if asq.sel_kind == SequenceSelection.Participant && asq.sel_idx == c {
                asq.sel_kind = SequenceSelection.None;
                asq.sel_idx = -1;
            } else {
                asq.sel_kind = SequenceSelection.Participant;
                asq.sel_idx = c;
            }
        }
    }
    let rn = layout.rows.len;
    for ri in 0..rn {
        let meid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "mtag"), ri);
        if ui.is_hovered(meid) { hov_msg = layout.rows[ri].msg_idx; }
        if ui.was_clicked(meid) {
            let mi = layout.rows[ri].msg_idx;
            if asq.sel_kind == SequenceSelection.Message && asq.sel_idx == mi {
                asq.sel_kind = SequenceSelection.None;
                asq.sel_idx = -1;
            } else {
                asq.sel_kind = SequenceSelection.Message;
                asq.sel_idx = mi;
            }
        }
    }

    var lit_parts_mask: i64 = 0;
    var lit_msgs_mask: i64 = 0;
    var has_spot = false;
    let f_msg = if hov_msg >= 0 { hov_msg } else if asq.sel_kind == SequenceSelection.Message { asq.sel_idx } else { -1 };
    let f_part = if hov_part >= 0 { hov_part } else if asq.sel_kind == SequenceSelection.Participant { asq.sel_idx } else { -1 };
    if f_msg >= 0 && f_msg < total_msgs {
        has_spot = true;
        let fm = asq.messages[f_msg];
        lit_msgs_mask = lit_msgs_mask | (1 << f_msg);
        lit_parts_mask = lit_parts_mask | (1 << fm.from_idx) | (1 << fm.to_idx);
        if fm.reply_to_idx >= 0 { lit_msgs_mask = lit_msgs_mask | (1 << fm.reply_to_idx); }
        for i in 0..visible_msgs {
            if asq.messages[i].reply_to_idx == f_msg { lit_msgs_mask = lit_msgs_mask | (1 << i); }
            if fm.frame == "RETRY" && asq.messages[i].frame == "RETRY" { lit_msgs_mask = lit_msgs_mask | (1 << i); }
        }
    } else if f_part >= 0 && f_part < n_cols {
        has_spot = true;
        lit_parts_mask = 1 << f_part;
        for i in 0..visible_msgs {
            let m = asq.messages[i];
            if m.from_idx == f_part || m.to_idx == f_part {
                lit_msgs_mask = lit_msgs_mask | (1 << i);
                lit_parts_mask = lit_parts_mask | (1 << m.from_idx) | (1 << m.to_idx);
            }
        }
    }

    let wrap_w = clamp(ui.viewport_w - 40.0, 560.0, 760.0);
    let inner_w = wrap_w - 34.0;
    let gutter: f32 = if asq.show_times { GUTTER_W } else { 8.0 };
    let plot_w = max(200.0, inner_w - gutter);
    let n_cols_f: f32 = max(1, n_cols);
    let col_w: f32 = plot_w / n_cols_f;

    var heads_row = kui_ui::div(ui).w(inner_w).pl(gutter).h(28.0).mb(8.0).flex_row().items_center();
    for c in 0..n_cols {
        let pt = asq.participants[c];
        let heid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "head"), c);
        let pcol = participant_color(c, pt, p);
        var is_busy = false;
        for a in 0..layout.activations.len {
            if layout.activations[a].col == c && layout.activations[a].open { is_busy = true; break; }
        }
        let is_sel = asq.sel_kind == SequenceSelection.Participant && asq.sel_idx == c;
        let dimmed = has_spot && (((lit_parts_mask >> c) & 1) == 0);
        let pname: const u8[:] = if zh && pt.name_zh.len > 0 { pt.name_zh } else { pt.name };
        let hov = ui.is_hovered(heid);
        heads_row = heads_row.child(
            kui_ui::div(ui).w(col_w).flex_none().flex_row().items_center().justify_center()
                .child(
                    kui_ui::div(ui)
                        .id_u64(heid)
                        .h(28.0).pl(6.0).pr(9.0).rounded(7.0)
                        .bg(if hov { p.hover } else { card_bg })
                        .border_1().border_color(if is_sel { p.focus } else { p.line_strong })
                        .flex_row().items_center().gap(5.0).cursor_pointer()
                        .child(render_pixel_mark(ui, pt, pcol, asq.running && is_busy, now_s))
                        .child(kui_ui::text_el(ui, pname).text_size(12.0).font_medium().text_color(if dimmed { p.muted } else { p.ink }).whitespace_nowrap())
                )
        );
    }

    // Build vector diagram into DrawList
    let sweep_phase = (elapsed_s / 1.40) - floor(elapsed_s / 1.40);
    let diag_h = layout.total_h;
    var dl = kui_ui::DrawList { .. };

    // 1) Combined fragment frames (`PAR`, `RETRY`)
    for fi in 0..layout.frames.len {
        let fr = layout.frames[fi];
        let fx0 = max(gutter + 2.0, gutter + (fr.min_col + 0.5) * col_w - col_w * 0.36);
        let fx1 = min(gutter + plot_w - 2.0, gutter + (fr.max_col + 0.5) * col_w + col_w * 0.36);
        let fw = max(24.0, fx1 - fx0);
        dl_fill_rect(dl, fx0, fr.top_y, fw, fr.height, card_bg);
        dl_stroke_rect(dl, fx0, fr.top_y, fw, fr.height, frame_bdr, 1.0);
    }

    // 2) Vertical dashed lifelines
    let nd = max(1, (diag_h / 7.0) as i64);
    for c in 0..n_cols {
        let lx = gutter + (c + 0.5) * col_w;
        for d in 0..nd {
            let y0 = d * 7.0;
            let dh = min(3.0, diag_h - y0);
            if dh > 0.0 { dl_fill_rect(dl, lx - 0.5, y0, 1.0, dh, life_c); }
        }
    }

    // 3) Lifeline activation bars (6px wide + shimmer sweep)
    for ai in 0..layout.activations.len {
        let act = layout.activations[ai];
        let cx_bar = gutter + (act.col + 0.5) * col_w;
        let c_col = participant_color(act.col, asq.participants[act.col], p);
        let bar_h = max(8.0, act.bottom_y - act.top_y);
        dl_fill_rect(dl, cx_bar - 3.0, act.top_y, 6.0, bar_h, kui::pro_mix_color(card_bg, c_col, 0.16));
        dl_stroke_rect(dl, cx_bar - 3.0, act.top_y, 6.0, bar_h, c_col.with_alpha(0.55), 1.0);
        if act.open && asq.running {
            let glint_y = act.top_y + sweep_phase * max(0.0, bar_h - 14.0);
            let glint_h = min(14.0, bar_h);
            dl_fill_rect(dl, cx_bar - 2.0, glint_y, 4.0, glint_h, c_col.with_alpha(0.45));
        }
    }

    // 4) Message arrows, self-loops, arrowheads, failed X, tip light, landing ripple
    for ri in 0..rn {
        let row = layout.rows[ri];
        let msg = asq.messages[row.msg_idx];
        let is_last = ri == rn - 1;
        let draw_p = if is_last { kui::pro_ease(latest_prog) } else { 1.0 };
        let dim_mul: f32 = if has_spot && (((lit_msgs_mask >> row.msg_idx) & 1) == 0) { 0.25 } else { 1.0 };

        let base_col = if msg.status == SeqMessageStatus.Failed {
            red_c
        } else if msg.status == SeqMessageStatus.Waiting {
            amber_c
        } else {
            participant_color(row.from_col, asq.participants[row.from_col], p)
        };

        if row.from_col == row.to_col {
            let lx = gutter + (row.from_col + 0.5) * col_w;
            let ds: f32 = if row.from_col + 1 == n_cols && n_cols > 1 { -1.0 } else { 1.0 };
            let x_s = lx + ds * 3.5;
            let x_l = lx + ds * 19.0;
            let y_t = row.arrow_y;
            let y_b = y_t + 15.0;
            var lp = kui_ui::PathBuilder { .. };
            lp.move_to(kui_ui::point(x_s, y_t));
            lp.line_to(kui_ui::point(x_l, y_t));
            lp.line_to(kui_ui::point(x_l, y_b));
            lp.line_to(kui_ui::point(x_s, y_b));
            lp.stroke_into(dl, 1.3, base_col.with_alpha(0.80 * dim_mul), true);

            var hd = kui_ui::PathBuilder { .. };
            hd.move_to(kui_ui::point(x_s, y_b));
            hd.line_to(kui_ui::point(x_s + ds * 5.0, y_b - 3.0));
            hd.line_to(kui_ui::point(x_s + ds * 5.0, y_b + 3.0));
            hd.fill_into(dl, base_col.with_alpha(0.85 * dim_mul));
        } else {
            let xf = gutter + (row.from_col + 0.5) * col_w;
            let xt = gutter + (row.to_col + 0.5) * col_w;
            let dir: f32 = if xt >= xf { 1.0 } else { -1.0 };
            let x0 = xf + dir * 4.0;
            let is_fail = msg.status == SeqMessageStatus.Failed;
            let x1_t = xt - dir * (if is_fail { 11.0 } else { 4.5 });
            let x_cur = x0 + (x1_t - x0) * draw_p;
            let ay = row.arrow_y;

            for s in 0..18 {
                if msg.kind == SeqMessageKind.Reply && (s % 2) == 1 { continue; }
                let u0 = s / 18.0;
                let u1 = (s + 1) / 18.0;
                let sx0 = x0 + (x_cur - x0) * u0;
                let sx1 = x0 + (x_cur - x0) * u1;
                let ga = (0.22 + 0.72 * u1) * dim_mul;
                var sp = kui_ui::PathBuilder { .. };
                sp.move_to(kui_ui::point(sx0, ay));
                sp.line_to(kui_ui::point(sx1, ay));
                sp.stroke_into(dl, 1.35, base_col.with_alpha(ga), true);
            }

            if is_last && latest_prog < 0.98 {
                let tip_w = min(24.0, abs(x_cur - x0));
                let tx_l = if dir > 0.0 { x_cur - tip_w } else { x_cur };
                dl_fill_rect(dl, tx_l, ay - 2.0, max(2.0, tip_w), 4.0, base_col.with_alpha(0.55));
            }

            if draw_p >= 0.85 {
                if is_fail {
                    let cxc = xt - dir * 6.5;
                    var x1p = kui_ui::PathBuilder { .. };
                    x1p.move_to(kui_ui::point(cxc - 3.2, ay - 3.2));
                    x1p.line_to(kui_ui::point(cxc + 3.2, ay + 3.2));
                    x1p.stroke_into(dl, 1.5, red_c.with_alpha(dim_mul), true);
                    var x2p = kui_ui::PathBuilder { .. };
                    x2p.move_to(kui_ui::point(cxc + 3.2, ay - 3.2));
                    x2p.line_to(kui_ui::point(cxc - 3.2, ay + 3.2));
                    x2p.stroke_into(dl, 1.5, red_c.with_alpha(dim_mul), true);
                } else if msg.kind == SeqMessageKind.Reply {
                    var ch = kui_ui::PathBuilder { .. };
                    ch.move_to(kui_ui::point(x1_t - dir * 5.2, ay - 3.2));
                    ch.line_to(kui_ui::point(x1_t, ay));
                    ch.line_to(kui_ui::point(x1_t - dir * 5.2, ay + 3.2));
                    ch.stroke_into(dl, 1.35, base_col.with_alpha(0.90 * dim_mul), true);
                } else {
                    var tri = kui_ui::PathBuilder { .. };
                    tri.move_to(kui_ui::point(x1_t, ay));
                    tri.line_to(kui_ui::point(x1_t - dir * 5.8, ay - 3.3));
                    tri.line_to(kui_ui::point(x1_t - dir * 5.8, ay + 3.3));
                    tri.fill_into(dl, base_col.with_alpha(0.92 * dim_mul));
                }
            }

            if is_last && latest_prog > 0.70 && latest_prog < 0.99 {
                let rt = (latest_prog - 0.70) / 0.30;
                let rr = 2.5 + 7.5 * kui::pro_ease(rt);
                let ra = (1.0 - rt) * 0.45;
                var rp = kui_ui::PathBuilder { .. };
                rp.add_circle(x1_t, ay, rr, 18);
                rp.stroke_into(dl, 1.3, base_col.with_alpha(ra), true);
            }
        }
    }

    var body_box = kui_ui::div(ui)
        .w(inner_w).h(diag_h).relative()
        .child(kui_ui::canvas_el(ui, inner_w, diag_h, dl.vertices).absolute().top(0.0).left(0.0));

    for fi in 0..layout.frames.len {
        let fr = layout.frames[fi];
        let fx0 = max(gutter + 4.0, gutter + (fr.min_col + 0.5) * col_w - col_w * 0.36 + 6.0);
        body_box = body_box.child(
            kui_ui::div(ui)
                .absolute().left(fx0).top(fr.top_y + 4.0)
                .h(15.0).px_pad(5.0).rounded(4.0)
                .bg(card_bg).border_1().border_color(frame_bdr)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, fr.label).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }

    for ri in 0..rn {
        let row = layout.rows[ri];
        let msg = asq.messages[row.msg_idx];
        let meid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "mtag"), ri);
        let is_open = asq.sel_kind == SequenceSelection.Message && asq.sel_idx == row.msg_idx;
        let is_self = row.from_col == row.to_col;
        let dimmed = has_spot && (((lit_msgs_mask >> row.msg_idx) & 1) == 0);

        var answered = msg.status == SeqMessageStatus.Ok && msg.kind == SeqMessageKind.Reply;
        if !answered && msg.status == SeqMessageStatus.Ok {
            for k in 0..visible_msgs {
                if asq.messages[k].kind == SeqMessageKind.Reply && asq.messages[k].reply_to_idx == row.msg_idx { answered = true; break; }
            }
        }

        let tag_tint = if msg.status == SeqMessageStatus.Failed {
            red_c
        } else if msg.status == SeqMessageStatus.Waiting {
            amber_c
        } else {
            participant_color(row.from_col, asq.participants[row.from_col], p)
        };
        let hov = ui.is_hovered(meid);
        let tag_bg = kui::pro_mix_color(card_bg, tag_tint, if hov { 0.22 } else if p.dark { 0.16 } else { 0.12 });
        let tag_fg = kui::pro_mix_color(tag_tint, p.strong, 0.22);
        let lbl_s: const u8[:] = if zh && msg.label_zh.len > 0 { msg.label_zh } else { msg.label };

        if asq.show_times {
            body_box = body_box.child(
                kui_ui::div(ui)
                    .absolute().left(0.0).top(row.top_y + (if is_self { 12.0 } else { 15.0 }))
                    .w(gutter - 8.0).flex_row().justify_end()
                    .child(kui_ui::text_el(ui, format_seq_ms(msg.at_ms)).text_size(11.0).text_color(if dimmed { p.line_strong } else { p.faint }).whitespace_nowrap())
            );
        }

        var tag_pill = kui_ui::div(ui)
            .id_u64(meid)
            .h(19.0).px_pad(6.0).rounded(5.0)
            .bg(tag_bg).border_1().border_color(if is_open { tag_tint.with_alpha(0.55) } else { kgpui::transparent_black() })
            .flex_row().items_center().gap(4.0).cursor_pointer();
        if answered {
            tag_pill = tag_pill.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, tag_fg));
        }
        tag_pill = tag_pill.child(kui_ui::text_el(ui, lbl_s).text_size(11.5).font_medium().text_color(if dimmed { p.muted } else { tag_fg }).whitespace_nowrap());
        if msg.status == SeqMessageStatus.Failed {
            tag_pill = tag_pill.child(kui_ui::text_el(ui, str("· ", kui::tr(ui, "Failed", "失败"))).text_size(10.5).text_color(red_c).whitespace_nowrap());
        }

        if is_self {
            let anchor_x = gutter + (row.from_col + 0.5) * col_w + 22.0;
            body_box = body_box.child(kui_ui::div(ui).absolute().left(anchor_x).top(row.top_y + 11.0).child(tag_pill));
        } else {
            let c_min = min(row.from_col, row.to_col);
            let c_max = max(row.from_col, row.to_col);
            let x_l = gutter + (c_min + 0.5) * col_w;
            let span_w = max(col_w, (c_max - c_min) * col_w);
            body_box = body_box.child(
                kui_ui::div(ui)
                    .absolute().left(x_l).top(row.top_y + 2.0).w(span_w)
                    .flex_row().justify_center()
                    .child(tag_pill)
            );
        }
    }

    let close_pop_eid = kui_ui::eid_child(base_eid, "pop-close");
    if ui.was_clicked(close_pop_eid) { asq.sel_kind = SequenceSelection.None; asq.sel_idx = -1; }

    if asq.sel_kind == SequenceSelection.Participant && asq.sel_idx >= 0 && asq.sel_idx < n_cols {
        let pt = asq.participants[asq.sel_idx];
        let pname: const u8[:] = if zh && pt.name_zh.len > 0 { pt.name_zh } else { pt.name };
        let pdesc: const u8[:] = if zh && pt.description_zh.len > 0 { pt.description_zh } else { pt.description };
        var sent_n: i64 = 0;
        var recv_n: i64 = 0;
        for i in 0..visible_msgs {
            let m = asq.messages[i];
            if m.from_idx == asq.sel_idx && m.from_idx != m.to_idx { sent_n += 1; }
            if m.to_idx == asq.sel_idx && m.from_idx != m.to_idx { recv_n += 1; }
        }
        var is_busy = false;
        for a in 0..layout.activations.len {
            if layout.activations[a].col == asq.sel_idx && layout.activations[a].open { is_busy = true; break; }
        }
        let kind_tag: const u8[:] = match pt.kind {
            Person => kui::tr(ui, "Person", "用户"),
            Agent => kui::tr(ui, "Agent", "智能体"),
            Tool => kui::tr(ui, "Tool", "工具"),
        };
        var chips = kui_ui::div(ui).flex_row().items_center().gap(4.0)
            .child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, kind_tag).text_size(11.0).text_color(p.text).whitespace_nowrap()));
        if pt.model.len > 0 {
            chips = chips.child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, pt.model).text_size(11.0).text_color(p.text).whitespace_nowrap()));
        }
        if asq.running && is_busy {
            chips = chips.child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(blue_fg.with_alpha(0.14)).child(kui_ui::text_el(ui, kui::tr(ui, "Working", "执行中")).text_size(11.0).text_color(blue_fg).whitespace_nowrap()));
        }

        let pop_x = clamp(gutter + (asq.sel_idx + 0.5) * col_w - 122.0, 8.0, max(8.0, inner_w - 252.0));
        body_box = body_box.child(
            kui_ui::div(ui)
                .absolute().left(pop_x).top(4.0).w(244.0).p(10.0).rounded(9.0)
                .bg(card_bg).border_1().border_color(p.line_strong).flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                        .child(kui_ui::text_el(ui, pname).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::div(ui).id_u64(close_pop_eid).size(22.0).rounded(5.0).flex_row().items_center().justify_center().cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted)))
                )
                .child(chips)
                .child(kui_ui::text_el(ui, pdesc).text_size(12.0).text_color(p.text))
                .child(
                    kui_ui::div(ui).w_full().pt(7.0).border_t_1().border_color(p.line).flex_row().items_center().gap(18.0)
                        .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "Sent", "发送")).text_size(11.0).text_color(p.muted)).child(kui_ui::text_el(ui, str(sent_n)).text_size(12.5).font_medium().text_color(p.ink)))
                        .child(kui_ui::div(ui).flex_col().child(kui_ui::text_el(ui, kui::tr(ui, "Received", "接收")).text_size(11.0).text_color(p.muted)).child(kui_ui::text_el(ui, str(recv_n)).text_size(12.5).font_medium().text_color(p.ink)))
                )
        );
    } else if asq.sel_kind == SequenceSelection.Message && asq.sel_idx >= 0 && asq.sel_idx < total_msgs {
        let msg = asq.messages[asq.sel_idx];
        let fp = asq.participants[msg.from_idx];
        let tp = asq.participants[msg.to_idx];
        let fname: const u8[:] = if zh && fp.name_zh.len > 0 { fp.name_zh } else { fp.name };
        let tname: const u8[:] = if zh && tp.name_zh.len > 0 { tp.name_zh } else { tp.name };
        let lbl_s: const u8[:] = if zh && msg.label_zh.len > 0 { msg.label_zh } else { msg.label };
        let tint = if msg.status == SeqMessageStatus.Failed { red_c } else if msg.status == SeqMessageStatus.Waiting { amber_c } else { participant_color(msg.from_idx, fp, p) };
        let kind_s: const u8[:] = if msg.kind == SeqMessageKind.Call { kui::tr(ui, "Call", "调用") } else { kui::tr(ui, "Reply", "返回") };

        var lat_ms: i64 = -1;
        if msg.kind == SeqMessageKind.Call {
            for k in 0..visible_msgs {
                if asq.messages[k].reply_to_idx == asq.sel_idx { lat_ms = max(0, asq.messages[k].at_ms - msg.at_ms); break; }
            }
        } else if msg.reply_to_idx >= 0 {
            lat_ms = max(0, msg.at_ms - asq.messages[msg.reply_to_idx].at_ms);
        }

        var row_top: f32 = 24.0;
        for ri in 0..rn {
            if layout.rows[ri].msg_idx == asq.sel_idx { row_top = layout.rows[ri].top_y + 24.0; break; }
        }
        let pop_y = clamp(row_top, 6.0, max(6.0, diag_h - 148.0));
        let pop_x = if (msg.from_idx + msg.to_idx) >= n_cols { max(8.0, inner_w - 266.0) } else { gutter + 8.0 };

        var mchips = kui_ui::div(ui).flex_row().items_center().gap(4.0)
            .child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(tint.with_alpha(0.13)).child(kui_ui::text_el(ui, kind_s).text_size(11.0).text_color(tint).whitespace_nowrap()));
        if msg.frame.len > 0 {
            mchips = mchips.child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, msg.frame).text_size(10.0).font_medium().text_color(p.text).whitespace_nowrap()));
        }
        if msg.status == SeqMessageStatus.Failed {
            mchips = mchips.child(kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(5.0).bg(red_c.with_alpha(0.14)).child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(11.0).font_medium().text_color(red_c).whitespace_nowrap()));
        }

        var route_buf: u8[..96] = [];
        if msg.from_idx == msg.to_idx {
            route_buf.append(fname);
        } else {
            route_buf.append(str(fname, " → ", tname));
        }

        var mcard = kui_ui::div(ui)
            .absolute().left(pop_x).top(pop_y).w(258.0).p(10.0).rounded(9.0)
            .bg(card_bg).border_1().border_color(p.line_strong).flex_col().gap(7.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                    .child(kui_ui::text_el(ui, route_buf).text_size(12.0).font_medium().text_color(p.ink))
                    .child(kui_ui::div(ui).id_u64(close_pop_eid).size(22.0).rounded(5.0).flex_row().items_center().justify_center().cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted)))
            )
            .child(kui_ui::text_el(ui, lbl_s).text_size(12.5).font_medium().text_color(kui::pro_mix_color(tint, p.strong, 0.25)))
            .child(mchips);
        if msg.detail.len > 0 {
            mcard = mcard.child(kui_ui::div(ui).w_full().px_pad(8.0).py_pad(6.0).rounded(6.0).bg(p.hover).child(kui_ui::text_el(ui, msg.detail).text_size(10.5).text_color(p.ink)));
        }
        var meta_buf: u8[..64] = [];
        meta_buf.append(str(kui::tr(ui, "Sent", "发送于"), " ", format_seq_ms(msg.at_ms)));
        if lat_ms >= 0 { meta_buf.append(str(" · ", kui::tr(ui, "Took", "耗时"), " ", format_lat_s(lat_ms))); }
        mcard = mcard.child(kui_ui::text_el(ui, meta_buf).text_size(11.5).text_color(p.muted));
        body_box = body_box.child(mcard);
    }

    let card = kui_ui::div(ui)
        .w(wrap_w).p(16.0).rounded(12.0)
        .bg(card_bg).border_1().border_color(card_bdr)
        .flex_col()
        .child(header)
        .child(heads_row)
        .child(body_box);

    kui_ui::div(ui).id_u64(base_eid).w_full().flex_col().items_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo_agent_sequence_state");
    let now_s = kui_ui::now_secs() as f32;
    var sk_i: i64 = 0;
    var s_idx: i64 = -1;
    var rep: bool = false;
    var started_at: f32 = 0.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.bool_val = false;
            r.float_val = now_s;
        }
        sk_i = r.int_val & 3;
        s_idx = ((r.int_val >> 2) & 255) - 1;
        rep = r.bool_val;
        started_at = r.float_val;
    }

    let sk = if sk_i == 1 { SequenceSelection.Participant } else if sk_i == 2 { SequenceSelection.Message } else { SequenceSelection.None };
    var asq = AgentSequence {
        id_str: "checkout-sequence",
        title: "Fix the checkout crash",
        running: true,
        show_times: true,
        replay_mode: rep,
        sel_kind: sk,
        sel_idx: s_idx,
        started_at: started_at,
        ..
    };
    populate_default_sequence(asq);

    let el = render(ui, asq);

    {
        let r .= ui.state_of(sid);
        let next_sk: i64 = if asq.sel_kind == SequenceSelection.Participant { 1 } else if asq.sel_kind == SequenceSelection.Message { 2 } else { 0 };
        r.int_val = (next_sk & 3) | (((asq.sel_idx + 1) & 255) << 2);
        r.bool_val = asq.replay_mode;
        r.float_val = asq.started_at;
    }

    el
}
