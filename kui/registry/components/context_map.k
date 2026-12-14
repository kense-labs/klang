// ContextMap — Living 2D squarified treemap of an agent's context window with gliding Slide tiles and Before | After compaction.
// Direct pure-K port of upstream KUI `registry/src/components/context_map.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("context-map").

namespace kui_context_map;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let TREEMAP_MARK_SVG: const u8[:] = "<rect x=\"1.8\" y=\"1.8\" width=\"7\" height=\"12.4\" rx=\"1.6\" fill=\"currentColor\"></rect><rect x=\"10\" y=\"1.8\" width=\"4.2\" height=\"6\" rx=\"1.4\" fill=\"currentColor\" fill-opacity=\"0.6\"></rect><rect x=\"10\" y=\"9\" width=\"4.2\" height=\"5.2\" rx=\"1.4\" fill=\"currentColor\" fill-opacity=\"0.35\"></rect>";
let CHEV_DOWN_SVG: const u8[:] = "<path d=\"m3.5 4.75 2.5 2.5 2.5-2.5\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let CHECK_MARK_SVG: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let MAP_W: f32 = 668.0;
let MAP_H: f32 = 264.0;
let TILE_GAP: f32 = 3.0;

enum ContextMapEvent {
    TileSelected,
    AgentChanged,
    ViewChanged,
    TurnAdded,
    Compacted,
    Reset,
}

enum ContextBlockKind {
    System,
    Tools,
    Memory,
    File,
    Chat,
    Result,
    Summary,
    Free,
}

enum CompactionView {
    Before,
    After,
}

enum BlockFate {
    None,
    Kept,
    Summarized,
    Dropped,
    Summary,
}

struct BlockColors {
    bg: kgpui::Hsla,
    edge: kgpui::Hsla,
    ink: kgpui::Hsla,
}

fn kind_colors(kind: ContextBlockKind, p: kui::ProPalette) -> BlockColors {
    match kind {
        System => BlockColors {
            bg: if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) },
            edge: if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.15) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) },
            ink: p.text,
        },
        Tools => BlockColors {
            bg: p.cyan.opacity(if p.dark { 0.16 } else { 0.10 }),
            edge: p.cyan.opacity(0.36),
            ink: if p.dark { p.cyan } else { kui_ui::rgb(0x08658c) },
        },
        Memory => BlockColors {
            bg: p.purple.opacity(if p.dark { 0.18 } else { 0.11 }),
            edge: p.purple.opacity(0.38),
            ink: p.purple,
        },
        File => BlockColors {
            bg: p.accent_soft,
            edge: p.blue.opacity(0.34),
            ink: p.accent_info,
        },
        Chat => BlockColors {
            bg: p.pink.opacity(if p.dark { 0.15 } else { 0.09 }),
            edge: p.pink.opacity(0.34),
            ink: p.pink,
        },
        Result => BlockColors {
            bg: p.orange.opacity(if p.dark { 0.17 } else { 0.13 }),
            edge: p.orange.opacity(0.40),
            ink: p.amber_ink,
        },
        Summary => BlockColors {
            bg: p.green_soft,
            edge: p.green.opacity(0.40),
            ink: p.green_ink,
        },
        Free => BlockColors {
            bg: kgpui::transparent_black(),
            edge: p.line_strong,
            ink: p.muted,
        },
    }
}

fn kind_label(ui: const kui_ui::Ui&, kind: ContextBlockKind) -> const u8[:] {
    match kind {
        System => kui::tr(ui, "System", "系统提示"),
        Tools => kui::tr(ui, "Tools", "工具定义"),
        Memory => kui::tr(ui, "Memory", "记忆库"),
        File => kui::tr(ui, "File", "源码文件"),
        Chat => kui::tr(ui, "Chat", "对话轮次"),
        Result => kui::tr(ui, "Tool result", "执行结果"),
        Summary => kui::tr(ui, "Summary", "压缩摘要"),
        Free => kui::tr(ui, "Free space", "剩余可用"),
    }
}

struct ContextBlock {
    id: u8[..32],
    label: u8[..64],
    label_zh: u8[..64],
    has_zh: bool,
    kind: ContextBlockKind,
    tokens: i64,
    detail: u8[..128],
    detail_zh: u8[..128],
    has_detail: bool,
    items: u8[..24][..6],
}

fn block_new(
    id: const u8[:],
    label: const u8[:],
    label_zh: const u8[:],
    kind: ContextBlockKind,
    tokens: i64,
    detail: const u8[:],
    detail_zh: const u8[:],
) -> ContextBlock {
    var bid: u8[..32] = []; bid.append(id);
    var lbl: u8[..64] = []; lbl.append(label);
    var zh: u8[..64] = []; zh.append(label_zh);
    var det: u8[..128] = []; det.append(detail);
    var dzh: u8[..128] = []; dzh.append(detail_zh);
    var its: u8[..24][..6] = [];
    ContextBlock {
        id: bid,
        label: lbl,
        label_zh: zh,
        has_zh: label_zh.len > 0,
        kind: kind,
        tokens: tokens,
        detail: det,
        detail_zh: dzh,
        has_detail: detail.len > 0,
        items: its,
    }
}

fn block_display_label(b: const ContextBlock&, ui: const kui_ui::Ui&) -> const u8[:] {
    if b.has_zh && ui.chinese { return b.label_zh; }
    b.label
}

fn block_display_detail(b: const ContextBlock&, ui: const kui_ui::Ui&) -> const u8[:] {
    if !b.has_detail { return ""; }
    if b.detail_zh.len > 0 && ui.chinese { return b.detail_zh; }
    b.detail
}

struct ContextAgentProfile {
    id: u8[..32],
    name: u8[..48],
    name_zh: u8[..48],
    model: u8[..32],
    provider: u8[..24],
    limit: i64,
    blocks: ContextBlock[..14],
}

struct TreemapRect {
    id: u8[..32],
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

struct TileBoundsAnim {
    tx: f32,
    ty: f32,
    tw: f32,
    th: f32,
}

struct CompactionRecord {
    before_blocks: ContextBlock[..14],
    summarized_count: i64,
    dropped_count: i64,
    before_used: i64,
    after_used: i64,
    active: bool,
}

struct ContextMap {
    id_str: u8[..48],
    title: u8[..32],
    title_zh: u8[..48],
    active_profile_idx: i64,
    compacted_epoch: i64,
    view: CompactionView,
    menu_open: bool,
    pinned_idx: i64,
    turn_seq: i64,
}

fn new(id: const u8[:] = "context-map") -> ContextMap {
    var idb: u8[..48] = []; idb.append(id);
    var tb: u8[..32] = []; tb.append("Context");
    var tzh: u8[..48] = []; tzh.append("上下文面积树图");
    ContextMap {
        id_str: idb,
        title: tb,
        title_zh: tzh,
        active_profile_idx: 0,
        compacted_epoch: 0,
        view: CompactionView.After,
        menu_open: false,
        pinned_idx: -1,
        turn_seq: 0,
    }
}

fn fmt_tok(tokens: i64, lower_k: bool = false) -> u8[..24] {
    var out: u8[..24] = [];
    if tokens < 1000 {
        format(out, tokens);
        return out;
    }
    let k_sym: const u8[:] = if lower_k { "k" } else { "K" };
    let tenths = (tokens + 50) / 100;
    let whole = tenths / 10;
    let frac = tenths % 10;
    if frac == 0 {
        format(out, whole, k_sym);
    } else {
        format(out, whole, ".", frac, k_sym);
    }
    out
}

fn default_profiles() -> ContextAgentProfile[..4] {
    var profs: ContextAgentProfile[..4] = [];

    // Profile 0: Checkout fixer (Claude Opus 5.5 · 200k)
    var b0: ContextBlock[..14] = [];
    b0.push(block_new("system", "System prompt", "系统提示词", ContextBlockKind.System, 6400, "Core coding conventions & repo rules", "核心代码规范与仓库约束"));
    var tools0 = block_new("tools", "Tool definitions", "工具与插件定义", ContextBlockKind.Tools, 14800, "", "");
    var t0: u8[..24] = []; t0.append("bash"); tools0.items.push(t0);
    var t1: u8[..24] = []; t1.append("read_file"); tools0.items.push(t1);
    var t2: u8[..24] = []; t2.append("edit_file"); tools0.items.push(t2);
    var t3: u8[..24] = []; t3.append("github_pr"); tools0.items.push(t3);
    b0.push(tools0);
    b0.push(block_new("memory", "Project memory", "项目记忆", ContextBlockKind.Memory, 7600, "Pinned Stripe webhook invariants", "已固定的 Stripe 幂等不变量备忘"));
    b0.push(block_new("f-cart", "cart.ts", "", ContextBlockKind.File, 22400, "src/cart/cart.ts · Read at 0:04 · 418 lines", "src/cart/cart.ts · 0:04 读入 · 共 418 行"));
    b0.push(block_new("f-spec", "checkout.spec.ts", "", ContextBlockKind.File, 12200, "tests/checkout.spec.ts · Read at 0:09 · 210 lines", "tests/checkout.spec.ts · 0:09 读入 · 共 210 行"));
    b0.push(block_new("chat", "Chat · 14 turns", "多轮对话 · 14 轮", ContextBlockKind.Chat, 38000, "Debugging cent-rounding mismatch across tax tiers", "定位跨税率分币四舍五入偏差的对话记录"));
    b0.push(block_new("res-vitest", "Test run · 20×", "测试输出 · 20 组", ContextBlockKind.Result, 24600, "Vitest runner stdout & stack traces", "Vitest 标准输出与失败调用栈"));
    b0.push(block_new("res-grep", "rg rounding · 34 hits", "代码检索 · 34 处命中", ContextBlockKind.Result, 11200, "Matched currency helpers across src/", "检索 src/ 下全部金额计算辅助函数"));

    var p0_id: u8[..32] = []; p0_id.append("checkout-fixer");
    var p0_n: u8[..48] = []; p0_n.append("Checkout fixer");
    var p0_z: u8[..48] = []; p0_z.append("结账修复智能体");
    var p0_m: u8[..32] = []; p0_m.append("Claude Opus 5.5");
    var p0_pr: u8[..24] = []; p0_pr.append("claude");
    profs.push(ContextAgentProfile { id: p0_id, name: p0_n, name_zh: p0_z, model: p0_m, provider: p0_pr, limit: 200000, blocks: b0 });

    // Profile 1: Docs researcher (GPT-6 Sol · 128k)
    var b1: ContextBlock[..14] = [];
    b1.push(block_new("system", "System prompt", "系统提示词", ContextBlockKind.System, 4800, "Documentation extraction & citation guidelines", "文档检索与引用规范"));
    b1.push(block_new("tools", "Search & Notion MCP", "检索与 Notion 工具", ContextBlockKind.Tools, 11200, "Connected workspace doc search tools", "已接入工作区文档检索工具"));
    b1.push(block_new("f-api", "docs/API_V3.md", "", ContextBlockKind.File, 26000, "API v3 reference specification", "API v3 接口规范文档"));
    b1.push(block_new("chat", "Chat · 8 turns", "研究问答 · 8 轮", ContextBlockKind.Chat, 19500, "Synthesizing breaking schema changes", "梳理结构变更要点的对话轮次"));
    b1.push(block_new("res-crawl", "Fetched 12 spec pages", "抓取 12 篇规范文档", ContextBlockKind.Result, 18900, "Cached markdown extracts from docs portal", "已缓存 12 篇规范文档 Markdown 摘要"));

    var p1_id: u8[..32] = []; p1_id.append("docs-indexer");
    var p1_n: u8[..48] = []; p1_n.append("Docs researcher");
    var p1_z: u8[..48] = []; p1_z.append("文档研究智能体");
    var p1_m: u8[..32] = []; p1_m.append("GPT-6 Sol");
    var p1_pr: u8[..24] = []; p1_pr.append("openai");
    profs.push(ContextAgentProfile { id: p1_id, name: p1_n, name_zh: p1_z, model: p1_m, provider: p1_pr, limit: 128000, blocks: b1 });

    profs
}

fn append_turn_to_blocks(blocks: ContextBlock[..14]&, seq: i64) {
    let m = seq % 3;
    var bid: u8[..32] = [];
    var en: u8[..64] = [];
    var zh: u8[..64] = [];
    if m == 1 {
        format(bid, "res-turn-", seq);
        format(en, "Vitest run #", seq, " · 18 suites");
        format(zh, "Vitest 单测运行 #", seq);
        if blocks.len < 13 {
            blocks.push(block_new(bid, en, zh, ContextBlockKind.Result, 21400, "Captured stdout & failing diff", "捕获测试标准输出与断言差异"));
        }
        return;
    }
    if m == 2 {
        format(bid, "file-turn-", seq);
        format(en, "src/checkout/tax_", seq, ".ts");
        if blocks.len < 13 {
            blocks.push(block_new(bid, en, "", ContextBlockKind.File, 16800, "Read full module into context", "已将完整模块读入上下文"));
        }
        return;
    }
    for i in 0..blocks.len {
        if blocks[i].kind == ContextBlockKind.Chat {
            blocks[i].tokens += 14200;
            return;
        }
    }
    format(bid, "chat-turn-", seq);
    if blocks.len < 13 {
        blocks.push(block_new(bid, "Follow-up debugging turns", "后续调试对话轮次", ContextBlockKind.Chat, 18400, "Continued trace analysis", "持续追踪定位问题"));
    }
}

fn build_profile_state(
    prof: const ContextAgentProfile&,
    turn_seq: i64,
    compacted_epoch: i64,
) -> ContextBlock[..14], CompactionRecord {
    var blks = prof.blocks;
    var empty_rec = CompactionRecord {
        before_blocks: blks,
        summarized_count: 0,
        dropped_count: 0,
        before_used: 0,
        after_used: 0,
        active: false,
    };

    if compacted_epoch == 0 {
        for s in 1..(turn_seq + 1) {
            append_turn_to_blocks(blks, s);
        }
        return blks, empty_rec;
    }

    let turns_before = max(0, compacted_epoch - 1);
    for s in 1..(turns_before + 1) {
        append_turn_to_blocks(blks, s);
    }

    let before_blocks = blks;
    var before_used: i64 = 0;
    var condensed_tokens: i64 = 0;
    var sum_cnt: i64 = 0;
    var drop_cnt: i64 = 0;
    for i in 0..before_blocks.len {
        before_used += before_blocks[i].tokens;
        if before_blocks[i].kind == ContextBlockKind.Chat {
            sum_cnt += 1;
            condensed_tokens += before_blocks[i].tokens;
        } else if before_blocks[i].kind == ContextBlockKind.Result {
            if (i % 2) == 0 { sum_cnt += 1; } else { drop_cnt += 1; }
            condensed_tokens += before_blocks[i].tokens;
        }
    }

    var sum_tok: i64 = (condensed_tokens * 0.14 + 0.5) as i64;
    if sum_tok < 4200 { sum_tok = 4200; }
    if sum_tok > 12800 { sum_tok = 12800; }
    let tot_cond = sum_cnt + drop_cnt;
    let cond_s = fmt_tok(condensed_tokens);
    let sum_s = fmt_tok(sum_tok);
    var det_en: u8[..128] = [];
    format(det_en, "Condensed ", tot_cond, " chat & tool blocks from ", cond_s, " to ", sum_s);
    var det_zh: u8[..128] = [];
    format(det_zh, "将 ", tot_cond, " 个对话与工具结果块从 ", cond_s, " 浓缩至 ", sum_s);

    var next_blks: ContextBlock[..14] = [];
    var inserted = false;
    for i in 0..before_blocks.len {
        let b = before_blocks[i];
        if b.kind == ContextBlockKind.Chat || b.kind == ContextBlockKind.Result {
            if !inserted {
                inserted = true;
                next_blks.push(block_new("compacted-summary", "Compacted summary", "已压缩会话摘要", ContextBlockKind.Summary, sum_tok, det_en, det_zh));
            }
        } else {
            next_blks.push(b);
        }
    }

    var after_used: i64 = 0;
    for i in 0..next_blks.len { after_used += next_blks[i].tokens; }

    for s in (turns_before + 1)..(turn_seq + 1) {
        append_turn_to_blocks(next_blks, s);
    }

    let rec = CompactionRecord {
        before_blocks: before_blocks,
        summarized_count: sum_cnt,
        dropped_count: drop_cnt,
        before_used: before_used,
        after_used: after_used,
        active: true,
    };
    return next_blks, rec;
}

struct WeightedItem {
    id: u8[..32],
    area: f32,
}

fn worst_aspect(items: const WeightedItem[:], start: i64, end_idx: i64, sum: f32, side: f32) -> f32 {
    if end_idx <= start || sum <= 0.0001 || side <= 0.0001 {
        return 999999.0;
    }
    let s2 = sum * sum;
    let side2 = side * side;
    var worst: f32 = 0.0;
    for i in start..end_idx {
        let a = max(0.0001, items[i].area);
        let r1 = (side2 * a) / s2;
        let r2 = s2 / (side2 * a);
        let mx = max(r1, r2);
        if mx > worst { worst = mx; }
    }
    worst
}

// Order-preserving squarified treemap layout over (0, 0, width, height)
fn compute_squarified_treemap(items: const WeightedItem[:], width: f32, height: f32) -> TreemapRect[..16] {
    var out: TreemapRect[..16] = [];
    if items.len == 0 || width <= 1.0 || height <= 1.0 { return out; }

    var total_val: f32 = 0.0;
    for i in 0..items.len {
        if items[i].area > 0.0 { total_val += items[i].area; }
    }
    if total_val <= 0.0001 { return out; }

    let total_area = width * height;
    var scaled: WeightedItem[..16] = [];
    for i in 0..items.len {
        if items[i].area > 0.0 {
            scaled.push(WeightedItem { id: items[i].id, area: (items[i].area / total_val) * total_area });
        }
    }

    var x: f32 = 0.0;
    var y: f32 = 0.0;
    var w: f32 = width;
    var h: f32 = height;
    var idx: i64 = 0;

    while idx < scaled.len {
        if w <= 0.5 || h <= 0.5 {
            for k in idx..scaled.len {
                out.push(TreemapRect { id: scaled[k].id, x: x, y: y, w: max(0.0, w), h: max(0.0, h) });
            }
            break;
        }
        let short_side = max(1.0, min(w, h));
        var row_end = idx + 1;
        var row_sum = scaled[idx].area;
        var best_worst = worst_aspect(scaled, idx, row_end, row_sum, short_side);

        while row_end < scaled.len {
            let cand_sum = row_sum + scaled[row_end].area;
            let cand_worst = worst_aspect(scaled, idx, row_end + 1, cand_sum, short_side);
            if cand_worst <= best_worst {
                row_sum = cand_sum;
                best_worst = cand_worst;
                row_end += 1;
            } else {
                break;
            }
        }

        if w >= h {
            let strip_w = min(w, row_sum / max(1.0, h));
            var cur_y = y;
            for k in idx..row_end {
                let rem_h = max(0.0, y + h - cur_y);
                let tile_h = if k + 1 == row_end { rem_h } else { min(rem_h, scaled[k].area / max(1.0, strip_w)) };
                out.push(TreemapRect { id: scaled[k].id, x: x, y: cur_y, w: strip_w, h: tile_h });
                cur_y += tile_h;
            }
            x += strip_w;
            w = max(0.0, w - strip_w);
        } else {
            let strip_h = min(h, row_sum / max(1.0, w));
            var cur_x = x;
            for k in idx..row_end {
                let rem_w = max(0.0, x + w - cur_x);
                let tile_w = if k + 1 == row_end { rem_w } else { min(rem_w, scaled[k].area / max(1.0, strip_h)) };
                out.push(TreemapRect { id: scaled[k].id, x: cur_x, y: y, w: tile_w, h: strip_h });
                cur_x += tile_w;
            }
            y += strip_h;
            h = max(0.0, h - strip_h);
        }
        idx = row_end;
    }
    out
}

fn glide_bounds(ui: kui_ui::Ui&, tile_eid: u64, tx: f32, ty: f32, tw: f32, th: f32, rm: bool) -> TileBoundsAnim {
    let xy_eid = kui_ui::eid_child(tile_eid, "xy");
    let wh_eid = kui_ui::eid_child(tile_eid, "wh");
    var gx = tx;
    var gy = ty;
    var gw = tw;
    var gh = th;
    var active = false;
    {
        let s .= ui.state_of(xy_eid);
        if !s.initialized {
            s.initialized = true;
            s.primary_slide.reset(tx);
            s.secondary_slide.reset(ty);
        } else {
            s.primary_slide.duration(tx, 0.38, rm);
            s.secondary_slide.duration(ty, 0.38, rm);
        }
        let vx, ax = s.primary_slide.value(rm);
        let vy, ay = s.secondary_slide.value(rm);
        gx = vx; gy = vy;
        if ax || ay { active = true; }
    }
    {
        let s .= ui.state_of(wh_eid);
        if !s.initialized {
            s.initialized = true;
            s.primary_slide.reset(tw);
            s.secondary_slide.reset(th);
        } else {
            s.primary_slide.duration(tw, 0.38, rm);
            s.secondary_slide.duration(th, 0.38, rm);
        }
        let vw, aw = s.primary_slide.value(rm);
        let vh, ah = s.secondary_slide.value(rm);
        gw = max(0.0, vw); gh = max(0.0, vh);
        if aw || ah { active = true; }
    }
    if active { ui.request_animation_frame(); }
    TileBoundsAnim { tx: gx, ty: gy, tw: gw, th: gh }
}

fn spring_scalar(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    var out = target;
    var active = false;
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.primary_slide.reset(target);
        } else {
            s.primary_slide.duration(target, dur, rm);
        }
        let v, a = s.primary_slide.value(rm);
        out = v; active = a;
    }
    if active { ui.request_animation_frame(); }
    out
}

fn render_hatch_dashed_canvas(ui: kui_ui::Ui&, bw: f32, bh: f32, draw_hatch: bool, hatch_col: kgpui::Hsla, dash_col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if bw > 6.0 && bh > 6.0 {
        if draw_hatch {
            var d = -bh;
            while d < bw + bh {
                let x0 = max(0.0, min(bw, d));
                let y0 = max(0.0, min(bh, d - x0));
                let x1 = max(0.0, min(bw, d - bh));
                let y1 = max(0.0, min(bh, d - x1));
                pb.reset();
                pb.move_to(kui_ui::point(x0, y0));
                pb.line_to(kui_ui::point(x1, y1));
                pb.stroke_into(dl, 1.0, hatch_col, true);
                d += 10.0;
            }
        }
        let inset: f32 = 2.0;
        let rx0 = inset;
        let ry0 = inset;
        let rx1 = bw - inset;
        let ry1 = bh - inset;
        if rx1 > rx0 + 4.0 && ry1 > ry0 + 4.0 {
            let step: f32 = 5.0;
            let dash: f32 = 3.0;
            var x = rx0;
            while x < rx1 {
                let xe = min(rx1, x + dash);
                pb.reset(); pb.move_to(kui_ui::point(x, ry0)); pb.line_to(kui_ui::point(xe, ry0)); pb.stroke_into(dl, 1.2, dash_col, true);
                pb.reset(); pb.move_to(kui_ui::point(x, ry1)); pb.line_to(kui_ui::point(xe, ry1)); pb.stroke_into(dl, 1.2, dash_col, true);
                x += step;
            }
            var y = ry0;
            while y < ry1 {
                let ye = min(ry1, y + dash);
                pb.reset(); pb.move_to(kui_ui::point(rx0, y)); pb.line_to(kui_ui::point(rx0, ye)); pb.stroke_into(dl, 1.2, dash_col, true);
                pb.reset(); pb.move_to(kui_ui::point(rx1, y)); pb.line_to(kui_ui::point(rx1, ye)); pb.stroke_into(dl, 1.2, dash_col, true);
                y += step;
            }
        }
    }
    kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, max(1.0, bw), max(1.0, bh), dl.vertices))
}

fn render(st: ContextMap&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);
    let profiles = default_profiles();
    if st.active_profile_idx < 0 || st.active_profile_idx >= profiles.len {
        st.active_profile_idx = 0;
    }

    let eid_agent_btn = kui_ui::eid_child(base, "agent-dropdown-btn");
    let eid_before = kui_ui::eid_child(base, "view-before");
    let eid_after = kui_ui::eid_child(base, "view-after");
    let eid_turn = kui_ui::eid_child(base, "map-add-turn");
    let eid_compact = kui_ui::eid_child(base, "map-compact-btn");
    let eid_reset = kui_ui::eid_child(base, "map-reset-btn");
    let eid_free = kui_ui::eid_child(base, "tile-free");
    let eid_prof_base = kui_ui::eid_child(base, "prof-opt");
    let eid_tile_base = kui_ui::eid_child(base, "tile-item");

    // Process interactions
    if ui.was_clicked(eid_agent_btn) {
        st.menu_open = !st.menu_open;
    }
    for pi in 0..profiles.len {
        if ui.was_clicked(kui_ui::eid_index(eid_prof_base, pi)) {
            st.active_profile_idx = pi;
            st.compacted_epoch = 0;
            st.turn_seq = 0;
            st.view = CompactionView.After;
            st.menu_open = false;
            st.pinned_idx = -1;
        }
    }
    if ui.was_clicked(eid_before) { st.view = CompactionView.Before; st.pinned_idx = -1; }
    if ui.was_clicked(eid_after) { st.view = CompactionView.After; st.pinned_idx = -1; }
    if ui.was_clicked(eid_turn) {
        if st.turn_seq < 5 { st.turn_seq += 1; }
        st.view = CompactionView.After;
        st.menu_open = false;
    }
    if ui.was_clicked(eid_compact) {
        st.compacted_epoch = st.turn_seq + 1;
        st.view = CompactionView.After;
        st.pinned_idx = -1;
        st.menu_open = false;
    }
    if ui.was_clicked(eid_reset) {
        st.compacted_epoch = 0;
        st.turn_seq = 0;
        st.view = CompactionView.After;
        st.pinned_idx = -1;
        st.menu_open = false;
    }
    if ui.was_clicked(eid_free) {
        st.pinned_idx = -1;
        st.menu_open = false;
    }

    let prof = profiles[st.active_profile_idx];
    let after_blocks, comp_rec = build_profile_state(prof, st.turn_seq, st.compacted_epoch);

    let show_before = comp_rec.active && st.view == CompactionView.Before;
    let active_blocks = if show_before { comp_rec.before_blocks } else { after_blocks };

    for bi in 0..active_blocks.len {
        if ui.was_clicked(kui_ui::eid_index(eid_tile_base, bi)) {
            st.pinned_idx = if st.pinned_idx == bi { -1 } else { bi };
            st.menu_open = false;
        }
    }
    if st.pinned_idx >= active_blocks.len { st.pinned_idx = -1; }

    var used_tokens: i64 = 0;
    for bi in 0..active_blocks.len { used_tokens += active_blocks[bi].tokens; }
    let free_tokens = max(0, prof.limit - used_tokens);

    var can_compact = false;
    for bi in 0..after_blocks.len {
        if after_blocks[bi].kind == ContextBlockKind.Chat || after_blocks[bi].kind == ContextBlockKind.Result {
            can_compact = true; break;
        }
    }

    let anim_used = spring_scalar(ui, kui_ui::eid_child(base, "used-rn"), used_tokens, 0.34, rm);
    let pct_val = min(100.0, max(0.0, (used_tokens / max(1.0, prof.limit as f32)) * 100.0));
    let anim_pct = spring_scalar(ui, kui_ui::eid_child(base, "pct-rn"), pct_val, 0.34, rm);
    let pct_int: i64 = (anim_pct + 0.5) as i64;
    let pct_bg = if pct_val >= 90.0 { p.red_soft } else if pct_val >= 75.0 { p.amber_soft } else { p.chip };
    let pct_fg = if pct_val >= 90.0 { p.red_ink } else if pct_val >= 75.0 { p.amber_ink } else { p.text };

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let surface_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };
    let pill_fill = if p.dark { kui_ui::rgb(0x28282d) } else { kui_ui::rgb(0xffffff) };
    let hatch_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.038) };

    // Header
    let title_lbl: const u8[:] = if ui.chinese { st.title_zh } else { st.title };
    let prof_name: const u8[:] = if ui.chinese { prof.name_zh } else { prof.name };
    let lim_tag = fmt_tok(prof.limit, true);

    var header_left = kui_ui::div(ui)
        .flex_row().items_center().gap(7.0)
        .child(kui::pro_svg(ui, TREEMAP_MARK_SVG, 16.0, 16.0, p.accent_info))
        .child(kui_ui::text_el(ui, title_lbl).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .id_u64(eid_agent_btn).role(kgpui::Role.Button).aria_label(prof_name).expanded(st.menu_open).tab_index(0)
                .h(28.0).pl(6.0).pr(7.0).rounded(8.0)
                .bg(if st.menu_open { p.hover } else { card_bg }).hover_bg(p.hover)
                .border_1().border_color(p.line_strong).cursor_pointer().flex_none()
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_app_tile(ui, prof.provider, 18.0))
                .child(kui_ui::text_el(ui, prof_name).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(18.0).px_pad(5.5).rounded(4.5).bg(p.chip).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, lim_tag).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
                )
                .child(kui::pro_svg(ui, CHEV_DOWN_SVG, 12.0, 12.0, p.muted))
        );

    if comp_rec.active {
        let is_before = st.view == CompactionView.Before;
        header_left = header_left.child(
            kui_ui::div(ui)
                .p(2.0).rounded(7.0).bg(p.chip).flex_none().flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_before).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Before compaction", "压缩前")).tab_index(0)
                        .h(22.0).px_pad(8.0).rounded(5.0)
                        .bg(if is_before { pill_fill } else { kgpui::transparent_black() })
                        .when(is_before) { it.border_1().border_color(p.line_strong) }
                        .cursor_pointer().flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Before", "压缩前")).text_size(11.5).font_medium().text_color(if is_before { p.ink } else { p.muted }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_after).role(kgpui::Role.Button).aria_label(kui::tr(ui, "After compaction", "压缩后")).tab_index(0)
                        .h(22.0).px_pad(8.0).rounded(5.0)
                        .bg(if !is_before { pill_fill } else { kgpui::transparent_black() })
                        .when(!is_before) { it.border_1().border_color(p.line_strong) }
                        .cursor_pointer().flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "After", "压缩后")).text_size(11.5).font_medium().text_color(if !is_before { p.ink } else { p.muted }).whitespace_nowrap())
                )
        );
    }

    var header_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_turn).role(kgpui::Role.Button).aria_label(kui::tr(ui, "+ Turn", "+ 轮次")).tab_index(0)
                .h(27.0).px_pad(8.5).rounded(6.5).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                .cursor_pointer().flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "+ Turn", "+ 轮次")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    if can_compact {
        header_right = header_right.child(
            kui_ui::div(ui)
                .id_u64(eid_compact).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Compact", "压缩")).tab_index(0)
                .h(27.0).px_pad(9.5).rounded(6.5).bg(p.primary).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.5)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, p.on_primary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compact", "压缩")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );
    } else if comp_rec.active {
        header_right = header_right.child(
            kui_ui::div(ui)
                .id_u64(eid_reset).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reset", "还原")).tab_index(0)
                .h(27.0).px_pad(8.5).rounded(6.5).hover_bg(p.hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, p.text))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "还原")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }

    let used_s = fmt_tok((anim_used + 0.5) as i64, true);
    var div_lim: u8[..24] = [];
    format(div_lim, "/ ", lim_tag);
    var pct_s: u8[..12] = [];
    format(pct_s, pct_int, "%");

    header_right = header_right
        .child(
            kui_ui::div(ui).pl(2.0).flex_none().flex_row().items_center().gap(3.0)
                .child(kui_ui::text_el(ui, used_s).text_size(11.5).font_semibold().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, div_lim).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(pct_bg).flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, pct_s).text_size(11.0).font_medium().font_mono().text_color(pct_fg).whitespace_nowrap())
        );

    let header = kui_ui::div(ui)
        .w_full()
        .mb(8.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(header_left)
        .child(header_right);

    // Compute squarified treemap
    var weighted: WeightedItem[..16] = [];
    for bi in 0..active_blocks.len {
        let wv: f32 = max(800.0, active_blocks[bi].tokens as f32);
        weighted.push(WeightedItem { id: active_blocks[bi].id, area: wv });
    }
    if free_tokens > 0 {
        var fid: u8[..32] = []; fid.append("__free__");
        weighted.push(WeightedItem { id: fid, area: free_tokens });
    }
    let rects = compute_squarified_treemap(weighted, MAP_W, MAP_H);

    // Determine hovered block for spotlight dimming
    var hovered_idx: i64 = -1;
    for bi in 0..active_blocks.len {
        if ui.is_hovered(kui_ui::eid_index(eid_tile_base, bi)) {
            hovered_idx = bi;
        }
    }
    let inspect_idx = if st.pinned_idx >= 0 { st.pinned_idx } else { hovered_idx };

    var inner_stage = kui_ui::div(ui).relative().w(MAP_W).h(MAP_H);

    for ri in 0..rects.len {
        let r = rects[ri];
        let tx = r.x + TILE_GAP * 0.5;
        let ty = r.y + TILE_GAP * 0.5;
        let tw = max(0.0, r.w - TILE_GAP);
        let th = max(0.0, r.h - TILE_GAP);

        if r.id == "__free__" {
            let gb = glide_bounds(ui, eid_free, tx, ty, tw, th, rm);
            let fc = kind_colors(ContextBlockKind.Free, p);
            let rad = max(2.0, min(6.0, min(gb.tw * 0.25, gb.th * 0.25)));
            let f_tok_s = fmt_tok(free_tokens);
            let free_lbl = kui::tr(ui, "Free space", "剩余可用");

            var tile = kui_ui::div(ui)
                .id_u64(eid_free).role(kgpui::Role.ListBoxOption).aria_label(free_lbl).tab_index(0)
                .absolute().left(gb.tx).top(gb.ty).w(gb.tw).h(gb.th)
                .rounded(rad).bg(kgpui::transparent_black()).overflow_hidden()
                .opacity(if inspect_idx >= 0 { 0.34 } else { 1.0 })
                .cursor_pointer()
                .child(render_hatch_dashed_canvas(ui, gb.tw, gb.th, true, hatch_col, fc.edge));

            if gb.tw >= 64.0 && gb.th >= 28.0 {
                let tight = gb.tw < 118.0;
                var txt_col = kui_ui::div(ui).relative().px_pad(if tight { 6.5 } else { 9.0 }).pt(6.5).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, free_lbl).text_size(if tight { 11.0 } else { 12.0 }).font_medium().text_color(fc.ink).truncate());
                if gb.th >= 46.0 {
                    txt_col = txt_col.child(kui_ui::text_el(ui, f_tok_s).text_size(if tight { 10.5 } else { 11.5 }).font_mono().text_color(fc.ink.opacity(0.75)));
                }
                tile = tile.child(txt_col);
            }
            inner_stage = inner_stage.child(tile);
            continue;
        }

        // Find matching block
        var bi: i64 = -1;
        for k in 0..active_blocks.len {
            if active_blocks[k].id == r.id { bi = k; break; }
        }
        if bi < 0 { continue; }
        let blk = active_blocks[bi];
        let tile_eid = kui_ui::eid_index(eid_tile_base, bi);
        let gb = glide_bounds(ui, kui_ui::eid_child(base, blk.id), tx, ty, tw, th, rm);
        let bc = kind_colors(blk.kind, p);
        let is_pinned = st.pinned_idx == bi;
        let is_hot = inspect_idx == bi;
        let dimmed = inspect_idx >= 0 && !is_hot;

        var fate = BlockFate.None;
        if show_before {
            if blk.kind == ContextBlockKind.Chat {
                fate = BlockFate.Summarized;
            } else if blk.kind == ContextBlockKind.Result {
                fate = if (bi % 2) == 0 { BlockFate.Summarized } else { BlockFate.Dropped };
            } else {
                fate = BlockFate.Kept;
            }
        } else if blk.kind == ContextBlockKind.Summary {
            fate = BlockFate.Summary;
        }

        let is_sum_before = fate == BlockFate.Summarized;
        let is_drop_before = fate == BlockFate.Dropped;
        let target_op: f32 = if is_drop_before { 0.40 } else if dimmed { 0.34 } else { 1.0 };
        let spot_op = spring_scalar(ui, kui_ui::eid_child(tile_eid, "op"), target_op, 0.20, rm);
        let hot_t = spring_scalar(ui, kui_ui::eid_child(tile_eid, "hot"), if is_hot { 1.0 } else { 0.0 }, 0.18, rm);

        let edge_col = if is_pinned { bc.ink } else { kui::pro_mix_color(bc.edge, bc.ink.opacity(0.72), hot_t * 0.65) };
        let face_bg = kui::pro_mix_color(bc.bg, bc.ink.opacity(0.22), hot_t * 0.28);
        let rad = max(2.0, min(6.0, min(gb.tw * 0.25, gb.th * 0.25)));
        let b_lbl = block_display_label(blk, ui);
        let b_tok = fmt_tok(blk.tokens);

        var tile = kui_ui::div(ui)
            .id_u64(tile_eid)
            .role(kgpui::Role.ListBoxOption)
            .aria_label(b_lbl)
            .selected(is_pinned)
            .tab_index(0)
            .absolute()
            .left(gb.tx)
            .top(gb.ty)
            .w(gb.tw)
            .h(gb.th)
            .rounded(rad)
            .bg(face_bg)
            .opacity(spot_op)
            .cursor_pointer()
            .overflow_hidden();

        if !is_sum_before {
            tile = tile.border_1().border_color(edge_col);
        } else {
            tile = tile.child(render_hatch_dashed_canvas(ui, gb.tw, gb.th, false, hatch_col, bc.ink.opacity(0.55)));
        }

        if gb.tw >= 62.0 && gb.th >= 26.0 {
            let tight = gb.tw < 118.0;
            let name_fs: f32 = if tight { 11.0 } else { 12.0 };
            var name_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0).min_w(0.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, b_lbl).text_size(name_fs).font_medium().text_color(bc.ink).truncate()));
            if gb.tw >= 104.0 && (is_pinned || blk.kind == ContextBlockKind.Summary) {
                name_row = name_row.child(kui::pro_svg(ui, CHECK_MARK_SVG, 12.0, 16.0, bc.ink));
            }
            var content = kui_ui::div(ui).relative().w_full().px_pad(if tight { 6.5 } else { 9.0 }).pt(6.0).flex_col().gap(1.5)
                .child(name_row);
            if gb.th >= 44.0 {
                content = content.child(
                    kui_ui::text_el(ui, b_tok).text_size(if tight { 10.5 } else { 11.5 }).font_mono().text_color(bc.ink.opacity(0.78))
                );
            }
            tile = tile.child(content);
        }

        inner_stage = inner_stage.child(tile);
    }

    // Floating Tile Inspector Popover (only when hovered or pinned)
    if inspect_idx >= 0 && inspect_idx < active_blocks.len {
        let blk = active_blocks[inspect_idx];
        let bc = kind_colors(blk.kind, p);
        let share_pct = (blk.tokens / max(1.0, prof.limit as f32)) * 100.0;
        let share_t10: i64 = (share_pct * 10.0 + 0.5) as i64;
        let b_lbl = block_display_label(blk, ui);
        let b_det = block_display_detail(blk, ui);
        let b_tok = fmt_tok(blk.tokens);
        var meta_buf: u8[..96] = [];
        format(meta_buf, kind_label(ui, blk.kind), " · ", b_tok, " (", share_t10 / 10, ".", share_t10 % 10, "%)");

        var pop = kui_ui::div(ui)
            .w(268.0).p(10.5).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).size(9.0).rounded(2.5).bg(bc.bg).border_1().border_color(bc.edge).flex_none())
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, b_lbl).text_size(12.5).font_semibold().text_color(p.ink).truncate()))
                    .when(st.pinned_idx == inspect_idx) { it.child(kui::pro_svg(ui, CHECK_MARK_SVG, 12.0, 16.0, bc.ink)) }
            )
            .child(kui_ui::text_el(ui, meta_buf).text_size(11.5).text_color(p.muted))
            .child(kui::pro_spring_bar(ui, share_pct / 100.0, bc.ink, 4.0));

        if b_det.len > 0 {
            pop = pop.child(kui_ui::text_el(ui, b_det).text_size(11.5).text_color(p.text));
        }
        if blk.items.len > 0 {
            var chips = kui_ui::div(ui).pt(5.0).mt(2.0).border_t_1().border_color(p.line).flex_row().flex_wrap().gap(5.0);
            for ii in 0..blk.items.len {
                chips = chips.child(
                    kui_ui::div(ui).px_pad(6.0).py_pad(2.0).rounded(4.5).bg(p.subtle).flex_none()
                        .child(kui_ui::text_el(ui, blk.items[ii]).text_size(11.0).font_mono().text_color(p.text).whitespace_nowrap())
                );
            }
            pop = pop.child(chips);
        }

        inner_stage = inner_stage.child(
            kui_ui::div(ui).absolute().right(10.0).bottom(10.0).z_index(12).child(pop)
        );
    }

    let map_canvas = kui_ui::div(ui)
        .w(MAP_W + 12.0)
        .h(MAP_H + 12.0)
        .p(6.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(surface_bdr)
        .shadow_md()
        .relative()
        .child(inner_stage);

    // Bottom Compaction Fates Summary Line
    var fates_line = kui_ui::div(ui).w_full().mt(8.0);
    if !comp_rec.active {
        fates_line = fates_line.child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Not compacted yet – click Compact to squeeze old turns into a summary and compare Before | After.",
                    "尚未压缩 —— 点击“压缩”将历史对话与测试输出浓缩为摘要块，并对比压缩前后树图变化。",
                ),
            )
            .text_size(11.5)
            .text_color(p.faint)
        );
    } else {
        let saved = max(0, comp_rec.before_used - comp_rec.after_used);
        let saved_s = fmt_tok(saved);
        let bef_s = fmt_tok(comp_rec.before_used);
        let aft_s = fmt_tok(comp_rec.after_used);
        var sum_buf: u8[..48] = [];
        format(sum_buf, kui::tr(ui, "Summarized", "归入摘要"), ": ", comp_rec.summarized_count);
        var drop_buf: u8[..48] = [];
        format(drop_buf, kui::tr(ui, "Dropped logs", "丢弃冗余输出"), ": ", comp_rec.dropped_count);
        var sav_buf: u8[..64] = [];
        format(sav_buf, kui::tr(ui, "Saved", "共释放"), " ", saved_s, " (", bef_s, " → ", aft_s, ")");

        fates_line = fates_line.flex_row().flex_wrap().items_center().gap(14.0)
            .child(kui_ui::text_el(ui, sum_buf).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, drop_buf).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                    .child(kui::pro_svg(ui, CHECK_MARK_SVG, 12.0, 16.0, p.green))
                    .child(kui_ui::text_el(ui, sav_buf).text_size(12.0).font_semibold().text_color(p.green_ink).whitespace_nowrap())
            );
    }

    var wrapper = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Context window treemap", "上下文窗口面积树图"))
        .w(MAP_W + 12.0)
        .relative()
        .flex_col()
        .child(header)
        .child(map_canvas)
        .child(fates_line);

    // Agent Profile Dropdown Overlay
    if st.menu_open {
        var menu_box = kui_ui::div(ui)
            .w(248.0).p(4.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .flex_col().gap(2.0);
        for pi in 0..profiles.len {
            let pr = profiles[pi];
            let active = pi == st.active_profile_idx;
            let pname: const u8[:] = if ui.chinese { pr.name_zh } else { pr.name };
            let plim = fmt_tok(pr.limit, true);
            let peid = kui_ui::eid_index(eid_prof_base, pi);
            var row = kui_ui::div(ui)
                .id_u64(peid).role(kgpui::Role.MenuItem).aria_label(pname).tab_index(0)
                .w_full().px_pad(7.0).py_pad(6.0).rounded(7.0)
                .bg(if active { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(kui::pro_app_tile(ui, pr.provider, 22.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                        .child(kui_ui::text_el(ui, pname).text_size(12.5).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, pr.model).text_size(11.0).text_color(p.muted).truncate())
                );
            if active {
                row = row.child(kui::pro_svg(ui, CHECK_MARK_SVG, 12.0, 16.0, p.green));
            }
            row = row.child(
                kui_ui::div(ui).px_pad(5.5).h(18.0).rounded(4.5).bg(p.chip).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, plim).text_size(10.5).text_color(p.text).whitespace_nowrap())
            );
            menu_box = menu_box.child(row);
        }
        wrapper = wrapper.child(kui_ui::div(ui).absolute().top(34.0).left(74.0).z_index(20).child(menu_box));
    }

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .bg(p.page)
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(wrapper)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("context-map-demo-state");
    var st = new("context-map-demo");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        st.active_profile_idx = v & 3;
        st.compacted_epoch = (v >> 2) & 15;
        st.turn_seq = (v >> 6) & 7;
        st.view = if ((v >> 9) & 1) != 0 { CompactionView.Before } else { CompactionView.After };
        st.menu_open = ((v >> 10) & 1) != 0;
        st.pinned_idx = ((v >> 11) & 31) - 1;
    }
    let el = render(st, ui);
    {
        let w .= ui.state_of(sid);
        w.int_val = (st.active_profile_idx & 3)
            | ((st.compacted_epoch & 15) << 2)
            | ((st.turn_seq & 7) << 6)
            | (if st.view == CompactionView.Before { 1 << 9 } else { 0 })
            | (if st.menu_open { 1 << 10 } else { 0 })
            | (((st.pinned_idx + 1) & 31) << 11);
    }
    el
}
