// ReasoningTree — Interactive Tree-of-Thoughts beam search visualizer with smooth S-curve
// connectors, adjustable beam width (1..3), stage replay/step playback, and collapsible branches.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/reasoning_tree.rs
// and apps/story/src/extra_story/reasoning_tree.rs.

namespace kui_reasoning_tree;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import components.pro_chrome;

struct Thought {
    id: u8[..24] = [],
    label_en: u8[..64] = [],
    label_zh: u8[..64] = [],
    detail_en: u8[..80] = [],
    detail_zh: u8[..80] = [],
    score: f32 = 0.5,
    parent_tpl: i64 = -1,
}

enum ReasoningTreeEvent {
    None,
    Answer,
    BeamWidth,
    Retry,
}

struct Node {
    thought_idx: i64 = 0,
    parent: i64 = -1,
    depth: i64 = 0,
    score: f32 = 0.5,
    kept: bool = false,
}

root struct ReasoningTree {
    initialized: bool = false,
    model: u8[..48] = [],
    thoughts: Thought[>..] = [],
    nodes: Node[>..] = [],
    stage_count: i64 = 0,
    answer_idx: i64 = -1,
    stage: i64 = 0,
    beam: i64 = 2,
    seed: u64 = 7,
    playing: bool = false,
    progress: f32 = 0.0,
    has_last_frame: bool = false,
    last_frame_secs: f64 = 0.0,
    collapsed_mask: i64 = 0,
    selected: i64 = 0,
    stage_motion: kui_ui::Slide[3] = [kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {}],
    last_event: ReasoningTreeEvent = ReasoningTreeEvent.None,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 64) { dst.push(s[i]); }
}

fn bit_for(idx: i64) -> i64 {
    var v: i64 = 1;
    for _ in 0..min(idx, 28) { v *= 2; }
    v
}

fn is_collapsed(mask: i64, idx: i64) -> bool {
    let b = bit_for(idx);
    ((mask / b) % 2) == 1
}

fn toggle_collapsed(mask: i64, idx: i64) -> i64 {
    let b = bit_for(idx);
    if ((mask / b) % 2) == 1 { mask - b } else { mask + b }
}

fn make_thought(id: const u8[:], en: const u8[:], zh: const u8[:], score: f32, parent_tpl: i64) -> Thought {
    var t = Thought { score: kui_ui::clampf(score, 0.0, 0.99), parent_tpl: parent_tpl, .. };
    set_u8_24(t.id, id);
    set_u8_64(t.label_en, en);
    set_u8_64(t.label_zh, zh);
    t
}

fn run_beam_search(st: ReasoningTree&) {
    st.nodes.resize(0);
    st.stage_count = 0;
    st.answer_idx = -1;

    var cand_tpl: i64[>..] = [];
    var cand_par: i64[>..] = [];
    for i in 0..st.thoughts.len {
        if st.thoughts[i].parent_tpl < 0 {
            cand_tpl.push(i);
            cand_par.push(-1);
        }
    }

    var last_stage_start: i64 = 0;
    var last_stage_end: i64 = 0;
    var best: i64 = -1;

    for depth in 0..3 {
        if cand_tpl.len == 0 { break; }
        var indices: i64[>..] = [];
        last_stage_start = st.nodes.len;
        for c in 0..cand_tpl.len {
            let ti = cand_tpl[c];
            let idx = st.nodes.len;
            indices.push(idx);
            st.nodes.push(Node {
                thought_idx: ti,
                parent: cand_par[c],
                depth: depth,
                score: st.thoughts[ti].score,
                kept: false,
            });
        }
        last_stage_end = st.nodes.len;
        st.stage_count += 1;

        // Sort indices by score descending (tie-break by index ascending)
        for a in 0..indices.len {
            for b in (a + 1)..indices.len {
                let sa = st.nodes[indices[a]].score;
                let sb = st.nodes[indices[b]].score;
                if sb > sa || (sb == sa && indices[b] < indices[a]) {
                    let tmp = indices[a];
                    indices[a] = indices[b];
                    indices[b] = tmp;
                }
            }
        }

        let keep_n = min(indices.len, max(1, min(3, st.beam)));
        for k in 0..keep_n {
            st.nodes[indices[k]].kept = true;
        }
        if keep_n > 0 { best = indices[0]; }

        // Next depth candidates from kept survivors
        cand_tpl.resize(0);
        cand_par.resize(0);
        for k in 0..keep_n {
            let surv_node = indices[k];
            let surv_tpl = st.nodes[surv_node].thought_idx;
            for ti in 0..st.thoughts.len {
                if st.thoughts[ti].parent_tpl == surv_tpl {
                    cand_tpl.push(ti);
                    cand_par.push(surv_node);
                }
            }
        }
    }

    if st.stage_count > 0 && best >= 0 {
        for i in last_stage_start..last_stage_end {
            st.nodes[i].kept = (i == best);
        }
    }
    st.answer_idx = best;
    st.stage = st.stage_count;
    st.playing = false;
    st.progress = 0.0;
    st.has_last_frame = false;
    st.selected = 0;
    st.collapsed_mask = 0;
    for i in 0..3 {
        st.stage_motion[i].reset(1.0);
    }
}

recursive fn tree_visit(idx: i64, nodes: const Node[:], rows: f32[>..]&, cursor: f32&) -> f32 {
    var children: i64[..16] = [];
    for i in 0..nodes.len {
        if nodes[i].parent == idx && children.len < 16 { children.push(i); }
    }
    var y: f32 = 0.0;
    if children.len == 0 {
        y = cursor;
        cursor += 1.0;
    } else {
        let first = tree_visit(children[0], nodes, rows, cursor);
        var last = first;
        for c in 1..children.len {
            last = tree_visit(children[c], nodes, rows, cursor);
        }
        y = (first + last) * 0.5;
    }
    rows[idx] = y;
    y
}

fn compute_tree_rows(nodes: const Node[:], rows: f32[>..]&) -> f32 {
    rows.resize(0);
    for _ in 0..nodes.len { rows.push(0.0); }
    var cursor: f32 = 0.0;
    for i in 0..nodes.len {
        if nodes[i].parent < 0 {
            let _ = tree_visit(i, nodes, rows, cursor);
        }
    }
    max(1.0, cursor)
}

recursive fn collect_visible(st: const ReasoningTree&, parent: i64, out: i64[>..]&) {
    for i in 0..st.nodes.len {
        let n = st.nodes[i];
        if n.parent != parent || n.depth >= st.stage { continue; }
        out.push(i);
        if !is_collapsed(st.collapsed_mask, n.thought_idx) {
            collect_visible(st, i, out);
        }
    }
}

fn format_score(v: f32) -> u8[..12] {
    let sc = ((kui_ui::clamp01(v) * 100.0) + 0.5) as i64;
    let whole = sc / 100;
    let frac = sc % 100;
    var out: u8[..12] = [];
    let s = if frac < 10 { str(whole, ".0", frac) } else { str(whole, ".", frac) };
    for i in 0..min(s.len, 12) { out.push(s[i]); }
    out
}

fn init_tree(st: ReasoningTree&) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_48(st.model, "Claude Opus 5.5");
    st.thoughts.resize(0);
    // Exact 7 thoughts from extra_story/reasoning_tree.rs
    // 0: small ("Cut scope to core")
    st.thoughts.push(make_thought("small", "Cut scope to core", "保留核心范围", 0.82, -1));
    // 1: scope ("Reduce scope") child of 0
    st.thoughts.push(make_thought("scope", "Reduce scope", "缩小范围", 0.72, 0));
    // 2: flags ("Use a feature flag") child of 0
    st.thoughts.push(make_thought("flags", "Use a feature flag", "使用功能开关", 0.93, 0));
    // 3: ship ("Ship the core on Friday") child of 2
    st.thoughts.push(make_thought("ship", "Ship the core on Friday", "周五发布核心功能", 0.96, 2));
    // 4: staff ("Add two engineers")
    st.thoughts.push(make_thought("staff", "Add two engineers", "增加两名工程师", 0.38, -1));
    // 5: delay ("Flag risky features")
    st.thoughts.push(make_thought("delay", "Flag risky features", "标记高风险功能", 0.74, -1));
    // 6: review ("Review dependencies") child of 5
    st.thoughts.push(make_thought("review", "Review dependencies", "检查依赖", 0.81, 5));

    st.beam = 2;
    for i in 0..3 { st.stage_motion[i] = kui_ui::slide_new(1.0); }
    run_beam_search(st);
}

fn tree_step(st: ReasoningTree&, rm: bool) {
    if st.stage >= st.stage_count { return; }
    if st.stage < 3 {
        st.stage_motion[st.stage].duration(1.0, 0.48, rm);
    }
    st.stage += 1;
    st.progress = 0.0;
    if st.stage >= st.stage_count {
        st.playing = false;
        st.last_event = ReasoningTreeEvent.Answer;
    }
}

fn tree_restart(st: ReasoningTree&) {
    st.stage = 0;
    st.playing = false;
    st.progress = 0.0;
    st.has_last_frame = false;
    st.selected = 0;
    st.collapsed_mask = 0;
    for i in 0..3 { st.stage_motion[i].reset(0.0); }
}

fn render(st: ReasoningTree&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash("reasoning-tree");

    // Handle control button clicks
    let play_id = kui_ui::eid_hash("tree-play");
    let step_id = kui_ui::eid_hash("tree-step");
    let restart_id = kui_ui::eid_hash("tree-restart");

    if ui.was_clicked(play_id) && st.stage < st.stage_count {
        st.playing = !st.playing;
        st.has_last_frame = false;
    }
    if ui.was_clicked(step_id) && st.stage < st.stage_count {
        st.playing = false;
        tree_step(st, rm);
    }
    if ui.was_clicked(restart_id) {
        tree_restart(st);
    }
    for bw in 1..4 {
        let b_id = kui_ui::eid_index(base, 80 + bw);
        if ui.was_clicked(b_id) && st.beam != bw {
            st.beam = bw;
            run_beam_search(st);
            st.last_event = ReasoningTreeEvent.BeamWidth;
        }
    }

    // Advance playback timer
    if st.playing {
        let now = kui_ui::now_secs();
        if st.has_last_frame {
            var dt = (now - st.last_frame_secs) as f32;
            if dt < 0.0 { dt = 0.0; }
            if dt > 0.1 { dt = 0.1; }
            st.progress += dt / 1.4;
        }
        st.last_frame_secs = now;
        st.has_last_frame = true;
        if st.progress >= 1.0 {
            tree_step(st, rm);
        }
        if st.playing {
            ui.request_animation_frame();
        }
    } else {
        st.has_last_frame = false;
    }

    // Visible nodes & click handlers
    var visible: i64[>..] = [];
    collect_visible(st, -1, visible);
    for pos in 0..visible.len {
        let idx = visible[pos];
        let nid = kui_ui::eid_index(base, 200 + idx);
        if ui.was_clicked(nid) {
            st.selected = pos;
            var has_ch = false;
            for k in 0..st.nodes.len {
                if st.nodes[k].parent == idx { has_ch = true; break; }
            }
            if has_ch {
                st.collapsed_mask = toggle_collapsed(st.collapsed_mask, st.nodes[idx].thought_idx);
            }
        }
    }
    // Re-collect visible in case a node just collapsed/expanded
    visible.resize(0);
    collect_visible(st, -1, visible);
    if visible.len > 0 && st.selected >= visible.len { st.selected = visible.len - 1; }

    var anims: f32[3] = [1.0, 1.0, 1.0];
    for i in 0..3 {
        let v, active = st.stage_motion[i].value(rm);
        if active { ui.request_animation_frame(); }
        anims[i] = kui_ui::clamp01(v);
    }

    let completed = st.stage_count > 0 && st.stage >= st.stage_count;
    let card_w = min(760.0, max(340.0, ui.viewport_w - 32.0));
    let graph_w = max(280.0, card_w - 42.0);
    let wide = card_w >= 520.0;
    let gap_x = kui_ui::clampf(max(12.0, (graph_w - 330.0) * 0.08), 12.0, 24.0);
    let node_w = kui_ui::clampf((graph_w - gap_x * 2.0) / 3.0, 108.0, 224.0);
    let col_step = node_w + gap_x;

    var rows_pos: f32[>..] = [];
    let total_rows = compute_tree_rows(st.nodes, rows_pos);

    // Answer path set
    var answer_mask: i64 = 0;
    if completed && st.answer_idx >= 0 {
        var cur = st.answer_idx;
        while cur >= 0 {
            answer_mask |= bit_for(cur);
            cur = st.nodes[cur].parent;
        }
    }

    // Build tree canvas + node cards
    var tree_el = kui_ui::div(ui)
        .id("thought-tree")
        .role(kgpui::Role.Tree)
        .aria_label(kui::tr(ui, "Thought candidates", "候选思路"))
        .w_full()
        .relative();

    if wide {
        let gh = total_rows * 56.0 + 12.0;
        var dl = kui_ui::DrawList { .. };
        var pb = kui_ui::PathBuilder { .. };
        for vi in 0..visible.len {
            let i = visible[vi];
            let node = st.nodes[i];
            if node.parent < 0 { continue; }
            var par_vis = false;
            for vj in 0..visible.len { if visible[vj] == node.parent { par_vis = true; break; } }
            if !par_vis { continue; }
            let par = st.nodes[node.parent];
            let x0 = par.depth * col_step + node_w;
            let y0 = rows_pos[node.parent] * 56.0 + 22.0;
            let x1 = node.depth * col_step;
            let y1 = rows_pos[i] * 56.0 + 22.0;
            let op = anims[min(2, node.depth)];
            let on_ans = ((answer_mask & bit_for(node.parent)) != 0) && ((answer_mask & bit_for(i)) != 0);
            pb.reset();
            pb.move_to(kui_ui::point(x0, y0));
            for step in 1..21 {
                let t = (step as f32) / 20.0;
                let k = t * t * (3.0 - 2.0 * t);
                pb.line_to(kui_ui::point(x0 + (x1 - x0) * t, y0 + (y1 - y0) * k));
            }
            let edge_col = if on_ans { p.bright.opacity(op * 0.78) } else { p.secondary.opacity(op * 0.48) };
            pb.stroke_into(dl, if on_ans { 1.5 } else { 1.25 }, edge_col, true);
        }
        tree_el = tree_el.h(gh).child(kui_ui::canvas_el(ui, graph_w, gh, dl.vertices));
    } else {
        tree_el = tree_el.flex_col().gap(6.0);
    }

    for pos in 0..visible.len {
        let idx = visible[pos];
        let node = st.nodes[idx];
        let th = st.thoughts[node.thought_idx];
        var has_ch = false;
        for k in 0..st.nodes.len { if st.nodes[k].parent == idx { has_ch = true; break; } }
        let folded = is_collapsed(st.collapsed_mask, node.thought_idx);
        let is_ans = completed && st.answer_idx == idx;
        let on_ans = (answer_mask & bit_for(idx)) != 0;
        let na = anims[min(2, node.depth)];
        let lbl = kui::tr(ui, th.label_en, th.label_zh);
        let sc_str = format_score(node.score * na);
        let nid = kui_ui::eid_index(base, 200 + idx);

        let lead_icon = if is_ans {
            kui::glyph_icon(ui, kui::Glyph.Check, 12.0, p.success)
        } else if has_ch {
            kui::glyph_icon(ui, if folded { kui::Glyph.Arrow } else { kui::Glyph.Down }, 11.0, p.secondary)
        } else {
            kui_ui::div(ui)
                .size(12.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::div(ui).size(3.5).rounded_full().bg(p.faint))
        };

        let bar_fill = kui_ui::clamp01(node.score * na);
        var entry = kui_ui::div(ui)
            .id_u64(nid)
            .role(kgpui::Role.TreeItem)
            .aria_label(lbl)
            .tab_index(0)
            .selected(pos == st.selected)
            .h(44.0)
            .flex_none()
            .rounded(radius)
            .border_1()
            .border_color(if on_ans { p.bright.opacity(0.55) } else { p.line })
            .bg(if pos == st.selected { p.hover } else { p.panel })
            .opacity(na * (if node.kept { 1.0 } else { 0.55 }))
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(lead_icon)
            .child(kui_ui::text_el(ui, lbl).flex_1().min_w(0.0).text_size(12.0).text_color(p.ink).truncate())
            .child(kui_ui::text_el(ui, sc_str).w(28.0).flex_none().text_right().text_size(11.0).text_color(p.secondary).whitespace_nowrap())
            .child(
                kui_ui::div(ui)
                    .w(24.0)
                    .h(3.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.line)
                    .overflow_hidden()
                    .child(kui_ui::div(ui).h_full().w_pct(bar_fill).rounded_full().bg(if node.kept { p.bright } else { p.secondary }))
            );

        if wide {
            entry = entry
                .absolute()
                .left(node.depth * col_step)
                .top(rows_pos[idx] * 56.0)
                .w(node_w);
        } else {
            entry = entry.ml(node.depth * 16.0);
        }
        tree_el = tree_el.child(entry);
    }

    // Header
    let status_txt = if completed {
        kui::tr(ui, "Answer ready", "结果已就绪")
    } else if st.playing {
        kui::tr(ui, "Searching", "搜索中")
    } else {
        kui::tr(ui, "Paused", "已暂停")
    };
    let bm, has_bm = kui::infer_app_brand(st.model);
    var hdr_left = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if has_bm {
        hdr_left = hdr_left.child(kui::brand_mark_el(ui, bm, 16.0, p.ink));
    }
    hdr_left = hdr_left
        .child(kui_ui::text_el(ui, st.model).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Tree of thoughts", "推理树")).text_size(13.0).text_color(p.secondary).whitespace_nowrap());

    // Controls footer
    var controls = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .border_t_1()
        .border_color(p.line)
        .pt(12.0);

    if !completed {
        let play_lbl = if st.playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") };
        controls = controls
            .child(
                kui_ui::div(ui)
                    .id_u64(play_id)
                    .role(kgpui::Role.Button)
                    .aria_label(play_lbl)
                    .tab_index(0)
                    .size(32.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, if st.playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 14.0, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(step_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Next step", "下一步"))
                    .tab_index(0)
                    .size(32.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 14.0, p.ink))
            );
    }

    controls = controls
        .child(
            kui_ui::div(ui)
                .id_u64(restart_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Restart", "重新开始"))
                .tab_index(0)
                .size(32.0)
                .flex_none()
                .rounded(8.0)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.ink))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Beam width", "束宽")).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

    for bw in 1..4 {
        let sel = st.beam == bw;
        let b_id = kui_ui::eid_index(base, 80 + bw);
        let blbl = str(bw);
        controls = controls.child(
            kui_ui::div(ui)
                .id_u64(b_id)
                .role(kgpui::Role.Button)
                .aria_label(blbl)
                .tab_index(0)
                .selected(sel)
                .h(32.0)
                .min_w(30.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(8.0)
                .bg(if sel { p.bright } else { p.panel })
                .border_1()
                .border_color(if sel { p.bright } else { p.line })
                .hover_bg(if sel { kui::primary_hover(p, 0.12) } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, blbl).text_size(12.5).font_medium().text_color(if sel { p.inverse } else { p.ink }).whitespace_nowrap())
        );
    }

    let question = kui::tr(ui, "Which release plan ships by Friday?", "哪套方案能在周五前发布？");

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Reasoning tree", "推理树"))
        .w_full()
        .max_w(760.0)
        .p(20.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(hdr_left)
                .child(kui_ui::text_el(ui, status_txt).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(12.0)
                .py_pad(10.0)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.tray)
                .child(kui_ui::text_el(ui, question).text_size(13.0).text_color(p.ink))
        )
        .child(tree_el)
        .child(controls)
}

var g_demo: ReasoningTree = ReasoningTree { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_tree(g_demo);
    kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(render(g_demo, ui))
}
