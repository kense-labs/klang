// ContextCompaction — Live context-window segmented bar and shimmer-to-summary compaction visualizer.
// Direct pure-K port of upstream KUI `registry/src/components/context_compaction.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("context-compaction").

namespace kui_context_compaction;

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

let SHIMMER_PHASE_SECS: f32 = 0.78;
let SVG_CHECK_MARK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum ContextCompactionEvent {
    CompactStarted,
    Compacted,
    TurnAppended,
    Reset,
}

enum ContextEntryKind {
    System,
    Tools,
    User,
    Assistant,
    ToolResult,
    File,
    Summary,
}

fn slice_color(kind: ContextEntryKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        System => if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.40) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.30) },
        Tools => p.amber,
        User => p.pink,
        Assistant => p.blue,
        ToolResult => p.teal,
        File => p.purple,
        Summary => p.green,
    }
}

fn kind_name(ui: const kui_ui::Ui&, kind: ContextEntryKind) -> const u8[:] {
    match kind {
        System => kui::tr(ui, "System prompt", "系统提示词"),
        Tools => kui::tr(ui, "Tool definitions", "工具定义"),
        User => kui::tr(ui, "You", "用户"),
        Assistant => kui::tr(ui, "Agent", "智能体"),
        ToolResult => kui::tr(ui, "Tool result", "工具输出"),
        File => kui::tr(ui, "File", "文件"),
        Summary => kui::tr(ui, "Summary", "压缩摘要"),
    }
}

struct ArchivedItem {
    label: u8[..96],
    tokens: i64,
}

struct ContextEntry {
    id: u8[..32],
    kind: ContextEntryKind,
    label: u8[..96],
    label_zh: u8[..96],
    has_zh: bool,
    tokens: i64,
    has_before: bool,
    before_tokens: i64,
    archived: ArchivedItem[..12],
    apps: u8[..24][..4],
    extra_apps: i64,
}

fn entry_new(
    id: const u8[:],
    kind: ContextEntryKind,
    label: const u8[:],
    label_zh: const u8[:],
    tokens: i64,
) -> ContextEntry {
    var eid: u8[..32] = [];
    eid.append(id);
    var lbl: u8[..96] = [];
    lbl.append(label);
    var zh: u8[..96] = [];
    zh.append(label_zh);
    var arch: ArchivedItem[..12] = [];
    var apps: u8[..24][..4] = [];
    ContextEntry {
        id: eid,
        kind: kind,
        label: lbl,
        label_zh: zh,
        has_zh: label_zh.len > 0,
        tokens: tokens,
        has_before: false,
        before_tokens: 0,
        archived: arch,
        apps: apps,
        extra_apps: 0,
    }
}

fn display_label(entry: const ContextEntry&, ui: const kui_ui::Ui&) -> const u8[:] {
    if entry.has_zh && ui.chinese {
        return entry.label_zh;
    }
    entry.label
}

fn format_tokens_compact(tokens: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if tokens < 1000 {
        format(out, tokens);
        return out;
    }
    let tenths = (tokens + 50) / 100;
    let whole = tenths / 10;
    let frac = tenths % 10;
    if frac == 0 {
        format(out, whole, "K");
    } else {
        format(out, whole, ".", frac, "K");
    }
    out
}

fn format_tokens_k_f32(tok_f: f32) -> u8[..24] {
    let t: i64 = max(0, (tok_f + 0.5) as i64);
    format_tokens_compact(t)
}

fn default_entries() -> ContextEntry[..16] {
    var list: ContextEntry[..16] = [];
    list.push(entry_new("sys", ContextEntryKind.System, "System prompt", "系统提示词", 3200));

    var tools = entry_new("tools", ContextEntryKind.Tools, "14 tools", "14 项工具定义", 9800);
    var a0: u8[..24] = []; a0.append("github"); tools.apps.push(a0);
    var a1: u8[..24] = []; a1.append("linear"); tools.apps.push(a1);
    var a2: u8[..24] = []; a2.append("stripe"); tools.apps.push(a2);
    tools.extra_apps = 11;
    list.push(tools);

    list.push(entry_new(
        "u1",
        ContextEntryKind.User,
        "The cart total is off by a cent – can you fix it?",
        "购物车总价总是差一美分，能排查修复吗？",
        1400,
    ));
    list.push(entry_new(
        "a1",
        ContextEntryKind.Assistant,
        "Looking at how line items and tax rounding add up",
        "正在检查商品行小计与税率舍入累加逻辑",
        4600,
    ));
    list.push(entry_new(
        "tr1",
        ContextEntryKind.ToolResult,
        "search_code · cart total & tax rounding",
        "",
        48200,
    ));
    list.push(entry_new(
        "f-legacy",
        ContextEntryKind.File,
        "src/cart/pricing_legacy.ts",
        "",
        36400,
    ));
    list.push(entry_new(
        "tr2",
        ContextEntryKind.ToolResult,
        "run_tests · 48 vitest suites",
        "",
        42800,
    ));
    list.push(entry_new(
        "f-active",
        ContextEntryKind.File,
        "src/cart/cart.ts",
        "",
        18400,
    ));
    list
}

fn sample_turn_entry(seq: i64) -> ContextEntry {
    var id_buf: u8[..32] = [];
    var en_buf: u8[..96] = [];
    var zh_buf: u8[..96] = [];
    let m = seq % 3;
    if m == 1 {
        format(id_buf, "turn-tool-", seq);
        format(en_buf, "run_tests · checkout_rounding_", seq, ".spec.ts");
        format(zh_buf, "run_tests · 结账舍入单测 #", seq);
        return entry_new(id_buf, ContextEntryKind.ToolResult, en_buf, zh_buf, 24600);
    }
    if m == 2 {
        format(id_buf, "turn-file-", seq);
        format(en_buf, "src/cart/discounts_", seq, ".ts");
        return entry_new(id_buf, ContextEntryKind.File, en_buf, "", 19200);
    }
    format(id_buf, "turn-agent-", seq);
    entry_new(
        id_buf,
        ContextEntryKind.Assistant,
        "Patched integer cents accumulator and verified tax split",
        "已修复整数分累加器并核验税费拆分逻辑",
        6400,
    )
}

struct ContextCompaction {
    id_str: u8[..48],
    title: u8[..64],
    title_zh: u8[..64],
    model: u8[..32],
    limit: i64,
    threshold: f32,
    compacted_epoch: i64,
    compacting: bool,
    extra_turns: i64,
    selected_idx: i64,
    expanded_tools: bool,
    expanded_summary: bool,
    loading: bool,
    empty: bool,
}

fn new(id: const u8[:] = "context-compaction") -> ContextCompaction {
    var idb: u8[..48] = []; idb.append(id);
    var tb: u8[..64] = []; tb.append("Fix the cart total");
    var tzh: u8[..64] = []; tzh.append("修复购物车分币舍入误差");
    var mb: u8[..32] = []; mb.append("Claude Sonnet");
    ContextCompaction {
        id_str: idb,
        title: tb,
        title_zh: tzh,
        model: mb,
        limit: 200000,
        threshold: 0.80,
        compacted_epoch: 0,
        compacting: false,
        extra_turns: 0,
        selected_idx: -1,
        expanded_tools: false,
        expanded_summary: false,
        loading: false,
        empty: false,
    }
}

fn is_compactable(entries: const ContextEntry[:], idx: i64) -> bool {
    let e = entries[idx];
    if e.kind == ContextEntryKind.System || e.kind == ContextEntryKind.Tools || e.kind == ContextEntryKind.Summary {
        return false;
    }
    if e.kind == ContextEntryKind.File {
        // Keep newest File entry active
        var last_file: i64 = -1;
        for i in 0..entries.len {
            if entries[i].kind == ContextEntryKind.File { last_file = i; }
        }
        return idx != last_file;
    }
    true
}

fn build_live_entries(st: const ContextCompaction&) -> ContextEntry[..16], ContextEntry[..12] {
    var base_list = default_entries();
    // Append turns up to compacted_epoch first, compact if compacted_epoch > 0, then append remaining turns
    let total_turns = st.extra_turns;
    var retired: ContextEntry[..12] = [];

    if st.compacted_epoch == 0 {
        for t in 1..(total_turns + 1) {
            if base_list.len < 15 {
                base_list.push(sample_turn_entry(t));
            }
        }
        return base_list, retired;
    }

    // Reconstruct state at compaction moment: compacted_epoch == 1 means initial snapshot was compacted,
    // compacted_epoch == k means turns 1..(k-1) were present before compaction.
    let turns_before = max(0, st.compacted_epoch - 1);
    for t in 1..(turns_before + 1) {
        if base_list.len < 15 {
            base_list.push(sample_turn_entry(t));
        }
    }

    var before_tokens: i64 = 0;
    var archived: ArchivedItem[..12] = [];
    var next_entries: ContextEntry[..16] = [];
    var inserted = false;

    for i in 0..base_list.len {
        if is_compactable(base_list, i) {
            if !inserted {
                inserted = true;
                // Placeholder slot for Summary at first compacted position
                next_entries.push(entry_new("summary-1", ContextEntryKind.Summary, "", "", 0));
            }
            before_tokens += base_list[i].tokens;
            if archived.len < 12 {
                archived.push(ArchivedItem { label: base_list[i].label, tokens: base_list[i].tokens });
            }
            if retired.len < 12 {
                retired.push(base_list[i]);
            }
        } else {
            next_entries.push(base_list[i]);
        }
    }

    let count = archived.len;
    if count > 0 {
        var after_tokens: i64 = (before_tokens * 0.055 + 0.5) as i64;
        if after_tokens < 1200 { after_tokens = 1200; }
        if after_tokens > 9600 { after_tokens = 9600; }
        var sum_en: u8[..96] = [];
        format(sum_en, "Compacted summary · ", count, " entries");
        var sum_zh: u8[..96] = [];
        format(sum_zh, "已压缩摘要 · 合并 ", count, " 条记录");
        for i in 0..next_entries.len {
            if next_entries[i].kind == ContextEntryKind.Summary {
                next_entries[i].label = sum_en;
                next_entries[i].label_zh = sum_zh;
                next_entries[i].has_zh = true;
                next_entries[i].tokens = after_tokens;
                next_entries[i].has_before = true;
                next_entries[i].before_tokens = before_tokens;
                next_entries[i].archived = archived;
                break;
            }
        }
    }

    for t in (turns_before + 1)..(total_turns + 1) {
        if next_entries.len < 15 {
            next_entries.push(sample_turn_entry(t));
        }
    }
    return next_entries, retired;
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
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
        out = v;
        active = a;
    }
    if active { ui.request_animation_frame(); }
    out
}

fn swatch_key(ui: kui_ui::Ui&, p: kui::ProPalette, c: kgpui::Hsla, label: const u8[:]) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.5)
        .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(c).flex_none())
        .child(kui_ui::text_el(ui, label).text_size(11.5).text_color(p.muted).whitespace_nowrap())
}

fn render_entry_icon(ui: kui_ui::Ui&, p: kui::ProPalette, entry: const ContextEntry&, model: const u8[:]) -> kui_ui::El {
    let c = slice_color(entry.kind, p);
    match entry.kind {
        System => kui::pro_icon(ui, kui::ProIcon.Settings, 14.5, p.muted),
        Tools => kui::pro_icon(ui, kui::ProIcon.Sliders, 14.5, c),
        User => kui::pro_icon(ui, kui::ProIcon.User, 14.5, p.ink),
        Assistant => kui::pro_agent_avatar(ui, model, 16.0),
        ToolResult => {
            let is_term = kui::contains_ci(entry.label, "run_") || kui::contains_ci(entry.label, "test");
            kui::pro_icon(ui, if is_term { kui::ProIcon.Terminal } else { kui::ProIcon.Search }, 14.5, c)
        },
        File => kui_ui::div(ui)
            .w(16.0)
            .h(18.0)
            .flex_none()
            .rounded(3.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, "TS").text_size(7.5).font_bold().text_color(c)),
        Summary => kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.5, c),
    }
}

fn render_segmented_meter(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    base: u64,
    entries: const ContextEntry[:],
    retired: const ContextEntry[:],
    limit: i64,
    threshold: f32,
    active_idx: i64,
    rm: bool,
) -> kui_ui::El {
    let limit_f: f32 = max(1000.0, limit as f32);
    let meter_w: f32 = 458.0;
    let meter_h: f32 = 14.0;
    let bar_y: f32 = 3.0;
    let bar_h: f32 = 8.0;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Rounded background track
    pb.add_rounded_rect(0.0, bar_y, meter_w, bar_h, 3.5, 3.5);
    pb.fill_into(dl, p.chip);

    var cur_x: f32 = 0.0;
    let gap_px: f32 = 1.2;

    for i in 0..entries.len {
        let e = entries[i];
        let target_frac = max(0.008, min(1.0, e.tokens / limit_f));
        let slice_eid = kui_ui::eid_child(base, e.id);
        let frac = max(0.0, min(1.0, spring_val(ui, slice_eid, target_frac, 0.36, rm)));
        let is_hot = active_idx == i;
        let dimmed = active_idx >= 0 && !is_hot;
        let alpha_eid = kui_ui::eid_child(slice_eid, "a");
        let seg_alpha = spring_val(ui, alpha_eid, if dimmed { 0.35 } else { 1.0 }, 0.20, rm);

        let seg_w = max(2.5, frac * meter_w - gap_px);
        let draw_w = min(seg_w, max(0.0, meter_w - cur_x));
        if draw_w > 0.5 {
            let col = slice_color(e.kind, p).opacity(seg_alpha);
            pb.reset();
            pb.add_rounded_rect(cur_x, bar_y, draw_w, bar_h, 2.0, 2.0);
            pb.fill_into(dl, col);
        }
        cur_x += seg_w + gap_px;
    }

    // Squeezed retired entries smoothly collapsing to 0 width via Slide
    for ri in 0..retired.len {
        let ret = retired[ri];
        let ret_eid = kui_ui::eid_child(base, ret.id);
        let squeezed = max(0.0, min(1.0, spring_val(ui, ret_eid, 0.0, 0.34, rm)));
        if squeezed > 0.003 && cur_x < meter_w {
            let draw_w = min(squeezed * meter_w, max(0.0, meter_w - cur_x));
            if draw_w > 0.5 {
                pb.reset();
                pb.add_rect(cur_x, bar_y, draw_w, bar_h);
                pb.fill_into(dl, slice_color(ret.kind, p).opacity(0.55));
                cur_x += draw_w + 1.0;
            }
        }
    }

    // Dashed vertical amber auto-compact threshold mark at threshold * meter_w
    let tx = meter_w * max(0.1, min(0.98, threshold));
    var cy: f32 = 0.0;
    while cy < meter_h {
        let ey = min(cy + 3.0, meter_h);
        pb.reset();
        pb.move_to(kui_ui::point(tx, cy));
        pb.line_to(kui_ui::point(tx, ey));
        pb.stroke_into(dl, 1.35, p.amber, true);
        cy += 5.0;
    }

    kui_ui::div(ui)
        .w_full()
        .py_pad(3.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::canvas_el(ui, meter_w, meter_h, dl.vertices))
}

fn render(st: ContextCompaction&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);

    let eid_compact = kui_ui::eid_child(base, "compact-now-btn");
    let eid_turn = kui_ui::eid_child(base, "add-turn-btn");
    let eid_reset = kui_ui::eid_child(base, "reset-ctx-btn");
    let eid_clock = kui_ui::eid_child(base, "shim-clock");
    let eid_row_base = kui_ui::eid_child(base, "ctx-row");

    // Check active shimmer phase completion
    var shim_t: f32 = 0.0;
    if st.compacting {
        var elapsed: f32 = SHIMMER_PHASE_SECS;
        var still_running = false;
        {
            let cs .= ui.state_of(eid_clock);
            let dt, act = cs.clock.time(SHIMMER_PHASE_SECS, rm);
            elapsed = dt;
            still_running = act;
        }
        if !still_running || rm || elapsed >= SHIMMER_PHASE_SECS {
            st.compacting = false;
            st.compacted_epoch = st.extra_turns + 1;
            st.expanded_summary = true;
            st.selected_idx = -1;
        } else {
            shim_t = elapsed / SHIMMER_PHASE_SECS;
            ui.request_animation_frame();
        }
    }

    // Build pre-interaction entries to evaluate compactability and row clicks
    let pre_entries, _ = build_live_entries(st);

    var any_compactable = false;
    for i in 0..pre_entries.len {
        if is_compactable(pre_entries, i) { any_compactable = true; break; }
    }

    if ui.was_clicked(eid_compact) && !st.compacting && any_compactable {
        if rm {
            st.compacted_epoch = st.extra_turns + 1;
            st.expanded_summary = true;
            st.selected_idx = -1;
        } else {
            st.compacting = true;
            {
                let cs .= ui.state_of(eid_clock);
                cs.clock.restart(false);
            }
            ui.request_animation_frame();
        }
    }
    if ui.was_clicked(eid_turn) {
        if st.extra_turns < 6 {
            st.extra_turns += 1;
        }
    }
    if ui.was_clicked(eid_reset) {
        st.compacted_epoch = 0;
        st.compacting = false;
        st.extra_turns = 0;
        st.selected_idx = -1;
        st.expanded_tools = false;
        st.expanded_summary = false;
    }

    for i in 0..pre_entries.len {
        let rid = kui_ui::eid_index(eid_row_base, i);
        if ui.was_clicked(rid) {
            if pre_entries[i].kind == ContextEntryKind.Tools {
                st.expanded_tools = !st.expanded_tools;
            } else if pre_entries[i].kind == ContextEntryKind.Summary {
                st.expanded_summary = !st.expanded_summary;
            }
            st.selected_idx = if st.selected_idx == i { -1 } else { i };
        }
    }

    let entries, retired = build_live_entries(st);

    // Check hovered row for synchronized meter highlighting
    var active_idx = st.selected_idx;
    for i in 0..entries.len {
        if ui.is_hovered(kui_ui::eid_index(eid_row_base, i)) {
            active_idx = i;
        }
    }

    var used_tokens: i64 = 0;
    var saved_tokens: i64 = 0;
    var has_summary = false;
    var can_compact = false;
    for i in 0..entries.len {
        used_tokens += entries[i].tokens;
        if entries[i].has_before && entries[i].before_tokens > entries[i].tokens {
            saved_tokens += entries[i].before_tokens - entries[i].tokens;
        }
        if entries[i].kind == ContextEntryKind.Summary { has_summary = true; }
        if is_compactable(entries, i) { can_compact = true; }
    }
    can_compact = can_compact && !st.compacting;

    // Rolling animated token count and percentage via Slide
    let anim_used = spring_val(ui, kui_ui::eid_child(base, "used-rn"), used_tokens, 0.34, rm);
    let pct_target = min(100.0, max(0.0, (used_tokens / max(1.0, st.limit as f32)) * 100.0));
    let anim_pct = spring_val(ui, kui_ui::eid_child(base, "pct-rn"), pct_target, 0.34, rm);
    let pct_int: i64 = (anim_pct + 0.5) as i64;
    let over_threshold = (used_tokens / max(1.0, st.limit as f32)) >= st.threshold;

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };

    // 1. Header
    var hdr_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0);
    if st.compacting {
        hdr_right = hdr_right.child(
            kui_ui::div(ui)
                .h(20.0).px_pad(7.0).rounded(5.5).bg(p.accent_soft).flex_none()
                .flex_row().items_center().gap(5.0)
                .child(kui::pro_agent_avatar(ui, "compact", 14.0))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compacting", "压缩中")).text_size(11.5).font_medium().text_color(p.accent_info).whitespace_nowrap())
        );
    } else if over_threshold {
        hdr_right = hdr_right.child(
            kui_ui::div(ui)
                .h(20.0).px_pad(7.0).rounded(5.5).bg(p.amber_soft).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Near limit", "临近阈值")).text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        );
    }
    var pct_buf: u8[..16] = [];
    format(pct_buf, pct_int, "%");
    hdr_right = hdr_right.child(
        kui_ui::text_el(ui, pct_buf)
            .text_size(12.5).font_semibold().font_mono()
            .text_color(if over_threshold { p.amber_ink } else { p.ink })
            .whitespace_nowrap()
    );

    let title_lbl: const u8[:] = if ui.chinese { st.title_zh } else { st.title };
    let header = kui_ui::div(ui)
        .w_full()
        .mb(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1().min_w(0.0)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, title_lbl).text_size(13.5).font_medium().text_color(p.strong).truncate())
                .child(
                    kui_ui::div(ui)
                        .h(20.0).px_pad(6.5).rounded(5.5).bg(p.chip).flex_none()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, st.model).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                )
        )
        .child(hdr_right);

    // 2. Top Segmented Window Bar + Dashed Auto-Compact Threshold Mark
    let meter = render_segmented_meter(ui, p, base, entries, retired, st.limit, st.threshold, active_idx, rm);

    // 3. Metadata row
    let left_tokens = max(0, st.limit - used_tokens);
    let thresh_tokens: i64 = (st.limit * st.threshold + 0.5) as i64;
    let used_fmt = format_tokens_k_f32(anim_used);
    let lim_fmt = format_tokens_compact(st.limit);
    let left_fmt = format_tokens_compact(left_tokens);
    let saved_fmt = format_tokens_compact(saved_tokens);
    let thresh_fmt = format_tokens_compact(thresh_tokens);

    var of_buf: u8[..24] = [];
    format(of_buf, kui::tr(ui, "of", "/"), " ", lim_fmt);

    var right_meta: u8[..96] = [];
    if saved_tokens > 0 {
        if ui.chinese {
            format(right_meta, "剩余 ", left_fmt, " · 已节省 ", saved_fmt);
        } else {
            format(right_meta, left_fmt, " left · saved ", saved_fmt);
        }
    } else {
        if ui.chinese {
            format(right_meta, "剩余 ", left_fmt, " · ", thresh_fmt, " 自动压缩");
        } else {
            format(right_meta, left_fmt, " left · compacts at ", thresh_fmt);
        }
    }

    let meta_row = kui_ui::div(ui)
        .w_full()
        .mt(3.0)
        .mb(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, used_fmt).text_size(12.0).font_semibold().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, of_buf).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::text_el(ui, right_meta)
                .text_size(12.0)
                .text_color(if saved_tokens > 0 { p.green_ink } else { p.muted })
                .truncate()
        );

    // 4. Ordered Entry List
    var rows_col = kui_ui::div(ui).w_full().max_h(268.0).overflow_y_scroll().flex_col().gap(1.0);

    for i in 0..entries.len {
        let e = entries[i];
        let rid = kui_ui::eid_index(eid_row_base, i);
        let is_hot = active_idx == i;
        let hot_t = spring_val(ui, kui_ui::eid_child(rid, "hot"), if is_hot { 1.0 } else { 0.0 }, 0.18, rm);
        let is_shimmering = st.compacting && is_compactable(entries, i);
        let row_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hot_t);

        let lbl_text = display_label(e, ui);
        let tok_text = format_tokens_compact(e.tokens);
        let is_sys_or_tools = e.kind == ContextEntryKind.System || e.kind == ContextEntryKind.Tools;
        let lbl_col = if is_shimmering {
            let pulse = 0.5 + 0.5 * sin(shim_t * TAU * 1.5 + i * 0.7);
            kui::pro_mix_color(p.muted, p.accent_info, pulse)
        } else if is_sys_or_tools {
            p.text
        } else {
            p.ink
        };

        var row_left = kui_ui::div(ui)
            .flex_1().min_w(0.0)
            .flex_row().items_center().gap(8.0)
            .child(render_entry_icon(ui, p, e, st.model))
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, lbl_text)
                            .text_size(12.5)
                            .when(e.kind == ContextEntryKind.Summary) { it.font_medium() }
                            .text_color(lbl_col)
                            .truncate()
                    )
            );

        if e.kind == ContextEntryKind.Summary {
            row_left = row_left.child(kui::pro_svg(ui, SVG_CHECK_MARK, 13.0, 16.0, p.green));
        }

        if e.apps.len > 0 {
            var app_row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0);
            for ai in 0..e.apps.len {
                app_row = app_row.child(kui::pro_app_tile(ui, e.apps[ai], 17.0));
            }
            if e.extra_apps > 0 {
                var ex_buf: u8[..12] = [];
                format(ex_buf, "+", e.extra_apps);
                app_row = app_row.child(
                    kui_ui::text_el(ui, ex_buf).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap()
                );
            }
            row_left = row_left.child(app_row);
        }

        var row_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if e.has_before {
            let bef_fmt = format_tokens_compact(e.before_tokens);
            var was_buf: u8[..32] = [];
            format(was_buf, kui::tr(ui, "was", "原"), " ", bef_fmt);
            row_right = row_right.child(
                kui_ui::text_el(ui, was_buf).text_size(11.5).text_color(p.faint).whitespace_nowrap()
            );
        }
        row_right = row_right.child(
            kui_ui::text_el(ui, tok_text)
                .text_size(12.0).font_mono()
                .text_color(if e.kind == ContextEntryKind.Summary { p.green_ink } else { p.muted })
                .whitespace_nowrap()
        );

        let row_line = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.ListBoxOption)
            .aria_label(lbl_text)
            .selected(is_hot)
            .tab_index(0)
            .w_full()
            .h(28.0)
            .px_pad(8.0)
            .rounded(6.0)
            .bg(row_bg)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(row_left)
            .child(row_right);

        rows_col = rows_col.child(row_line);

        // Tools expandable drawer
        if e.kind == ContextEntryKind.Tools && st.expanded_tools {
            var chips = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
            for ai in 0..e.apps.len {
                chips = chips.child(
                    kui_ui::div(ui).px_pad(7.0).py_pad(2.5).rounded(5.0).border_1().border_color(p.line).flex_none()
                        .child(kui_ui::text_el(ui, e.apps[ai]).text_size(11.5).text_color(p.text).whitespace_nowrap())
                );
            }
            if e.extra_apps > 0 {
                var more_buf: u8[..48] = [];
                format(more_buf, "+", e.extra_apps, " ", kui::tr(ui, "built-in tools", "项内置工具"));
                chips = chips.child(kui_ui::text_el(ui, more_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap());
            }
            rows_col = rows_col.child(
                kui_ui::div(ui).w_full().px_pad(8.0).py_pad(3.0)
                    .child(
                        kui_ui::div(ui).w_full().p(8.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                            .child(chips)
                    )
            );
        }

        // Summary expandable archived turns drawer
        if e.kind == ContextEntryKind.Summary && e.archived.len > 0 && st.expanded_summary {
            let bef_s = format_tokens_compact(e.before_tokens);
            let aft_s = format_tokens_compact(e.tokens);
            var head_buf: u8[..80] = [];
            format(head_buf, kui::tr(ui, "Compacted turns", "已归档条目"), " (", bef_s, " → ", aft_s, ")");
            var drawer = kui_ui::div(ui)
                .w_full().p(9.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, head_buf).text_size(11.5).font_semibold().text_color(p.ink));
            for ai in 0..e.archived.len {
                let it = e.archived[ai];
                let it_tok = format_tokens_compact(it.tokens);
                drawer = drawer.child(
                    kui_ui::div(ui).w_full().h(19.0).flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, it.label).text_size(11.5).text_color(p.text).truncate()))
                        .child(kui_ui::text_el(ui, it_tok).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap())
                );
            }
            rows_col = rows_col.child(kui_ui::div(ui).w_full().px_pad(8.0).py_pad(3.0).child(drawer));
        }
    }

    // 5. Footer Legend + Action Controls
    var btns = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if has_summary || st.extra_turns > 0 {
        btns = btns.child(
            kui_ui::div(ui)
                .id_u64(eid_reset).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reset", "还原")).tab_index(0)
                .h(27.0).px_pad(8.0).rounded(6.5).hover_bg(p.hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.5, p.text))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "还原")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }
    btns = btns
        .child(
            kui_ui::div(ui)
                .id_u64(eid_turn).role(kgpui::Role.Button).aria_label(kui::tr(ui, "+ Turn", "+ 轮次")).tab_index(0)
                .h(27.0).px_pad(9.0).rounded(6.5).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                .cursor_pointer().flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "+ Turn", "+ 轮次")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(eid_compact).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Compact now", "立即压缩")).tab_index(0)
                .h(27.0).px_pad(10.0).rounded(6.5).bg(p.primary)
                .opacity(if can_compact { 1.0 } else { 0.45 })
                .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.5, p.on_primary))
                .child(
                    kui_ui::text_el(ui, if st.compacting { kui::tr(ui, "Compacting…", "压缩中…") } else { kui::tr(ui, "Compact now", "立即压缩") })
                        .text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap()
                )
        );

    let footer = kui_ui::div(ui)
        .w_full()
        .mt(6.0)
        .pt(9.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(9.0)
                .child(swatch_key(ui, p, p.pink, kui::tr(ui, "You", "用户")))
                .child(swatch_key(ui, p, p.blue, kui::tr(ui, "Agent", "智能体")))
                .child(swatch_key(ui, p, p.teal, kui::tr(ui, "Tools", "工具")))
                .child(swatch_key(ui, p, p.purple, kui::tr(ui, "Files", "文件")))
                .child(swatch_key(ui, p, p.green, kui::tr(ui, "Summary", "摘要")))
        )
        .child(btns);

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Context compaction", "上下文压缩"))
        .w_full()
        .max_w(496.0)
        .p(15.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_md()
        .flex_col()
        .child(header)
        .child(meter)
        .child(meta_row)
        .child(rows_col)
        .child(footer);

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .bg(p.page)
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("context-compaction-demo-state");
    var st = new("context-compaction-demo");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        st.compacted_epoch = v & 15;
        st.extra_turns = (v >> 4) & 7;
        st.compacting = ((v >> 7) & 1) != 0;
        st.expanded_tools = ((v >> 8) & 1) != 0;
        st.expanded_summary = ((v >> 9) & 1) != 0;
        st.selected_idx = ((v >> 10) & 31) - 1;
    }
    let el = render(st, ui);
    {
        let w .= ui.state_of(sid);
        w.int_val = (st.compacted_epoch & 15)
            | ((st.extra_turns & 7) << 4)
            | (if st.compacting { 1 << 7 } else { 0 })
            | (if st.expanded_tools { 1 << 8 } else { 0 })
            | (if st.expanded_summary { 1 << 9 } else { 0 })
            | (((st.selected_idx + 1) & 31) << 10);
    }
    el
}
