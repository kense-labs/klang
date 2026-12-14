// VectorSearch — Isometric 2D embedding plane, HNSW links, cosine rays, 1536-dim projection & top-K matches.
// Direct pure-K port of upstream KUI `registry/src/components/vector_search.rs`
// and `apps/story/src/extra_story/charts.rs` ("vector-search").

namespace kui_vector_search;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.ops_surface;
import components.pro_chrome;

struct VectorDocument {
    id: const u8[:],
    title: const u8[:],
    topic: const u8[:],
    source: const u8[:],
    x: f32,
    y: f32,
    color: kgpui::Hsla,
}

struct VectorMatch {
    doc_idx: i64,
    score: f32,
}

enum VectorSearchStatus {
    Waiting,
    Searching,
    Ready,
    Failed,
}

struct VectorSearchSnapshot {
    query_x: f32,
    query_y: f32,
    dimensions: i64,
    status: VectorSearchStatus,
}

struct VectorStageChanged {
    stage: i64,
}

struct VectorPlaybackChanged {
    paused: bool,
}

struct VectorSearch {
    id_str: const u8[:],
    elapsed: f32 = 15.0,
    paused: bool = false,
    selected: i64 = -1,
    last_secs: f64 = -1.0,
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn fmt_2dp(v: f32) -> u8[..24] {
    var b: u8[..24] = [];
    let hundredths = ((v * 100.0) + 0.5) as i64;
    let whole = hundredths / 100;
    let frac = hundredths - whole * 100;
    let wb = int_to_str(whole);
    for ch in wb { b.push(ch); }
    b.push('.');
    let d1 = frac / 10;
    let d2 = frac - d1 * 10;
    b.push('0' + (d1 as u8));
    b.push('0' + (d2 as u8));
    b
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn new(id_str: const u8[:]) -> VectorSearch {
    VectorSearch {
        id_str: id_str,
        elapsed: 15.0,
        paused: false,
        selected: -1,
        last_secs: -1.0,
    }
}

// 9 exact upstream documents
fn doc_title(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Refund a charge", "退款"),
        1 => kui::tr(ui, "Update a card", "更新卡片"),
        2 => kui::tr(ui, "Download invoices", "下载发票"),
        3 => kui::tr(ui, "Rotate an API key", "轮换 API 密钥"),
        4 => kui::tr(ui, "Scope API tokens", "设置令牌范围"),
        5 => kui::tr(ui, "Revoke a session", "撤销会话"),
        6 => kui::tr(ui, "Roll back a deploy", "回滚部署"),
        7 => kui::tr(ui, "Preview environments", "预览环境"),
        _ => kui::tr(ui, "Add a domain", "添加域名"),
    }
}

fn doc_x(i: i64) -> f32 {
    let xs: f32[9] = [-0.75, -0.48, -0.55, 0.05, 0.30, 0.12, 0.58, 0.80, 0.46];
    xs[i]
}

fn doc_y(i: i64) -> f32 {
    let ys: f32[9] = [-0.45, -0.62, -0.25, 0.10, 0.18, 0.42, -0.64, -0.34, -0.28];
    ys[i]
}

fn doc_color(i: i64) -> kgpui::Hsla {
    if i < 3 { return kui_ui::rgb(0xe0a46b); }
    if i < 6 { return kui_ui::rgb(0x9b84d6); }
    kui_ui::rgb(0x62b5d0)
}

fn stage_label(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Embed", "嵌入"),
        1 => kui::tr(ui, "Index", "索引"),
        2 => kui::tr(ui, "Query", "查询"),
        _ => kui::tr(ui, "Rank", "排序"),
    }
}

fn stage_hint_text(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Each document becomes a point in the projected space.", "每个文档在投影空间中对应一个点。"),
        1 => kui::tr(ui, "The index links related document vectors.", "索引连接相关的文档向量。"),
        2 => kui::tr(ui, "The query enters the same space as the documents.", "查询进入与文档相同的空间。"),
        _ => kui::tr(ui, "The host supplies the nearest documents and their scores.", "宿主提供最相近的文档及其评分。"),
    }
}

fn iso_x(w: f32, x: f32, y: f32) -> f32 {
    w * (0.5 + (x - y) * 0.24)
}

fn iso_y(h: f32, x: f32, y: f32) -> f32 {
    h * (0.48 + (x + y) * 0.215)
}

fn plane_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    stage: i64,
    embedded: i64,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };

    // Drop slab shadow plane (+7px Y)
    var shadow = kui_ui::PathBuilder { .. };
    shadow.move_to(kgpui::Point { x: iso_x(w, -1.0, -1.0), y: iso_y(h, -1.0, -1.0) + 7.0 });
    shadow.line_to(kgpui::Point { x: iso_x(w, 1.0, -1.0), y: iso_y(h, 1.0, -1.0) + 7.0 });
    shadow.line_to(kgpui::Point { x: iso_x(w, 1.0, 1.0), y: iso_y(h, 1.0, 1.0) + 7.0 });
    shadow.line_to(kgpui::Point { x: iso_x(w, -1.0, 1.0), y: iso_y(h, -1.0, 1.0) + 7.0 });
    shadow.close();
    shadow.fill_into(dl, p.line);

    // Main plane surface
    var plane = kui_ui::PathBuilder { .. };
    plane.move_to(kgpui::Point { x: iso_x(w, -1.0, -1.0), y: iso_y(h, -1.0, -1.0) });
    plane.line_to(kgpui::Point { x: iso_x(w, 1.0, -1.0), y: iso_y(h, 1.0, -1.0) });
    plane.line_to(kgpui::Point { x: iso_x(w, 1.0, 1.0), y: iso_y(h, 1.0, 1.0) });
    plane.line_to(kgpui::Point { x: iso_x(w, -1.0, 1.0), y: iso_y(h, -1.0, 1.0) });
    plane.close();
    plane.fill_into(dl, p.panel);

    // 8x8 isometric grid
    for i in 0..9 {
        let v = i * 0.25 - 1.0;
        var g1 = kui_ui::PathBuilder { .. };
        g1.move_to(kgpui::Point { x: iso_x(w, v, -1.0), y: iso_y(h, v, -1.0) });
        g1.line_to(kgpui::Point { x: iso_x(w, v, 1.0), y: iso_y(h, v, 1.0) });
        g1.stroke_into(dl, 0.85, p.line.opacity(0.70), false);

        var g2 = kui_ui::PathBuilder { .. };
        g2.move_to(kgpui::Point { x: iso_x(w, -1.0, v), y: iso_y(h, -1.0, v) });
        g2.line_to(kgpui::Point { x: iso_x(w, 1.0, v), y: iso_y(h, 1.0, v) });
        g2.stroke_into(dl, 0.85, p.line.opacity(0.70), false);
    }

    // HNSW cluster links (stage >= 1)
    if stage >= 1 {
        let la: i64[6] = [0, 1, 3, 4, 6, 7];
        let lb: i64[6] = [1, 2, 4, 5, 7, 8];
        for li in 0..6 {
            let a = la[li];
            let b = lb[li];
            var lp = kui_ui::PathBuilder { .. };
            lp.move_to(kgpui::Point { x: iso_x(w, doc_x(a), doc_y(a)), y: iso_y(h, doc_x(a), doc_y(a)) });
            lp.line_to(kgpui::Point { x: iso_x(w, doc_x(b), doc_y(b)), y: iso_y(h, doc_x(b), doc_y(b)) });
            lp.stroke_into(dl, 1.15, p.faint.opacity(0.60), true);
        }
    }

    // Embedded document points
    let emb_c = if embedded > 9 { 9 } else if embedded < 0 { 0 } else { embedded };
    for i in 0..emb_c {
        let px = iso_x(w, doc_x(i), doc_y(i));
        let py = iso_y(h, doc_x(i), doc_y(i));
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(px, py, 4.2, 16);
        dot.fill_into(dl, doc_color(i));
    }

    // Query vector point (0.0, 0.3) at stage >= 2
    let qx = iso_x(w, 0.0, 0.3);
    let qy = iso_y(h, 0.0, 0.3);
    if stage >= 2 {
        var qhalo = kui_ui::PathBuilder { .. };
        qhalo.add_circle(qx, qy, 11.0, 18);
        qhalo.fill_into(dl, p.bright.opacity(0.18));
        var qdot = kui_ui::PathBuilder { .. };
        qdot.add_circle(qx, qy, 6.0, 18);
        qdot.fill_into(dl, p.bright);
    }

    // Ranked match rays & halos at stage >= 3 (access-1, access-2, access-3 = indices 3, 4, 5)
    if stage >= 3 {
        for m in 3..6 {
            let mx = iso_x(w, doc_x(m), doc_y(m));
            let my = iso_y(h, doc_x(m), doc_y(m));
            var ray = kui_ui::PathBuilder { .. };
            ray.move_to(kgpui::Point { x: qx, y: qy });
            ray.line_to(kgpui::Point { x: mx, y: my });
            ray.stroke_into(dl, 1.6, p.bright.opacity(0.55), true);

            var halo = kui_ui::PathBuilder { .. };
            halo.add_circle(mx, my, 11.0, 18);
            halo.fill_into(dl, p.bright.opacity(0.16));

            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(mx, my, 4.2, 16);
            dot.fill_into(dl, doc_color(m));
        }
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn build_metrics_strip(ui: kui_ui::Ui&, p: kui::Paint, emb_s: const u8[:], links_s: const u8[:], match_s: const u8[:]) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .py_pad(8.0)
                .px_pad(10.0)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::div(ui).text_size(11.5).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Embedded", "已嵌入"))))
                .child(kui_ui::div(ui).text_size(15.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, emb_s)))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .py_pad(8.0)
                .px_pad(10.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::div(ui).text_size(11.5).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Links", "连接"))))
                .child(kui_ui::div(ui).text_size(15.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, links_s)))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .py_pad(8.0)
                .px_pad(10.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::div(ui).text_size(11.5).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Matches", "匹配"))))
                .child(kui_ui::div(ui).text_size(15.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, match_s)))
        )
}

fn build_sample_section(ui: kui_ui::Ui&, p: kui::Paint, stage: i64, embedded: i64) -> kui_ui::El {
    let query_str = kui::tr(ui, "How do I rotate an API key?", "如何轮换 API 密钥？");
    let preview_title: const u8[:] = if stage < 2 && embedded > 0 {
        doc_title(ui, embedded - 1)
    } else {
        query_str
    };
    var sample_bars = kui_ui::div(ui)
        .relative()
        .h(26.0)
        .w_full()
        .flex_row()
        .gap(3.0)
        .child(kui_ui::div(ui).absolute().left(0.0).right(0.0).top(12.0).h(1.0).bg(p.line));
    var i: i64 = 0;
    while i < 9 {
        let val = if (i % 2) == 0 { doc_x(i) } else { doc_y(i) };
        let mag = if val < 0.0 { -val } else { val };
        var bh = mag * 12.0;
        if bh < 1.5 { bh = 1.5; }
        let top_y = if val < 0.0 { 13.0 } else { 13.0 - bh };
        let col = if stage > 0 || i < embedded { doc_color(i) } else { p.line };
        let bar_fill = kui_ui::div(ui)
            .absolute()
            .left(0.0)
            .right(0.0)
            .top(top_y)
            .h(bh)
            .rounded(1.5)
            .bg(col);
        let slot = kui_ui::div(ui)
            .relative()
            .flex_1()
            .min_w(0.0)
            .h_full()
            .child(bar_fill);
        sample_bars = sample_bars.child(slot);
        i = i + 1;
    }
    kui_ui::div(ui)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Projection sample", "投影样例")))
                .child(kui_ui::text_el(ui, kui::tr(ui, "1536 dimensions", "1536 维")))
        )
        .child(kui_ui::div(ui).text_size(13.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, preview_title)))
        .child(sample_bars)
}

fn build_results_panel(ui: kui_ui::Ui&, p: kui::Paint, stage: i64) -> kui_ui::El {
    var results_el = kui_ui::div(ui)
        .w_full()
        .pt(10.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, kui::tr(ui, "Nearest documents", "相关文档"))));

    if stage >= 3 {
        let m_scores: f32[3] = [0.90, 0.89, 0.82];
        for mi in 0..3 {
            let d_idx = 3 + mi;
            let num_b = int_to_str(mi + 1);
            let sc_b = fmt_2dp(m_scores[mi]);
            results_el = results_el.child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui_ui::div(ui).w(14.0).flex_none().text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, num_b)))
                            .child(kui_ui::div(ui).flex_1().min_w(0.0).text_size(13.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, doc_title(ui, d_idx))))
                            .child(kui_ui::div(ui).flex_none().text_size(12.0).font_medium().text_color(kui_ui::mix_color(p.ink, p.bright, 0.7)).child(kui_ui::text_el(ui, sc_b)))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .h(3.0)
                            .rounded_full()
                            .bg(p.line)
                            .child(kui_ui::div(ui).h_full().w_pct(m_scores[mi]).rounded_full().bg(p.bright))
                    )
            );
        }
    } else {
        results_el = results_el.child(
            kui_ui::div(ui)
                .text_size(12.5)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Searching", "检索中")))
        );
    }
    results_el
}

fn render(v: VectorSearch&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(v.id_str);
    let now = kui_ui::now_secs();
    let duration: f32 = 18.0;

    if !v.paused {
        if v.last_secs >= 0.0 {
            var dt = (now - v.last_secs) as f32;
            if dt < 0.0 { dt = 0.0; }
            if dt > 0.1 { dt = 0.1; }
            v.elapsed = v.elapsed + dt;
            if v.elapsed >= duration { v.elapsed = v.elapsed - duration; }
            v.selected = -1;
        }
        v.last_secs = now;
    } else {
        v.last_secs = now;
    }

    let play_id = kui_ui::eid_child(sid, "vector-play");
    if ui.was_clicked(play_id) {
        v.paused = !v.paused;
        if !v.paused { v.selected = -1; }
    }
    for i in 0..4 {
        let st_id = eid_ci(sid, "vector-stage", i);
        if ui.was_clicked(st_id) {
            v.selected = i;
            v.elapsed = (i + 0.75) * duration / 4.0;
            v.paused = true;
        }
    }

    let t = kui_ui::clamp01(v.elapsed / duration);
    var stage = if v.selected >= 0 { v.selected } else { (t * 4.0) as i64 };
    if stage > 3 { stage = 3; }

    var embedded: i64 = 9;
    if stage == 0 {
        embedded = ((t * 4.0 * 9.0) as i64) + 1;
        if embedded > 9 { embedded = 9; }
    }

    // Play button + 4-stage scrubber
    let play_btn = kui_ui::div(ui)
        .id_u64(play_id)
        .role(kgpui::Role.Button)
        .size(32.0)
        .flex_none()
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .hover_bg(p.tray)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::glyph_icon(ui, if v.paused { kui::Glyph.Play } else { kui::Glyph.Pause }, 15.0, p.secondary));

    var steps_row = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "vector-search-stages"))
        .role(kgpui::Role.Group)
        .flex_row()
        .flex_1()
        .min_w(0.0)
        .gap(6.0);
    for i in 0..4 {
        let cur = i == stage;
        steps_row = steps_row.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "vector-stage", i))
                .role(kgpui::Role.Button)
                .flex_1()
                .min_w(0.0)
                .h(38.0)
                .flex_col()
                .justify_center()
                .gap(5.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if cur { p.ink } else { p.faint })
                        .child(kui_ui::text_el(ui, stage_label(ui, i)))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(2.0)
                        .rounded_full()
                        .bg(if cur { p.faint } else { p.line })
                        .child(kui_ui::div(ui).h_full().w_pct(if i <= stage { 1.0 } else { 0.0 }).rounded_full().bg(p.bright))
                )
        );
    }

    // 3-column metrics strip
    let emb_b = int_to_str(embedded);
    var emb_s: u8[..16] = [];
    for ch in emb_b { emb_s.push(ch); }
    emb_s.push('/'); emb_s.push('9');
    let links_s = int_to_str(if stage >= 1 { 6 } else { 0 });
    let match_s = int_to_str(if stage == 3 { 3 } else { 0 });

    let metrics_strip = build_metrics_strip(ui, p, emb_s, links_s, match_s);
    let sample_sec = build_sample_section(ui, p, stage, embedded);
    let results_el = build_results_panel(ui, p, stage);

    kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "vector-search"))
        .role(kgpui::Role.Group)
        .w_full()
        .max_w(554.0)
        .rounded(rad)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .p(18.0)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .w_full()
                .child(play_btn)
                .child(steps_row)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "vector-search-plane"))
                .role(kgpui::Role.Image)
                .w_full()
                .flex_row()
                .justify_center()
                .child(plane_canvas(ui, 514.0, 270.0, stage, embedded, p))
        )
        .child(
            kui_ui::div(ui)
                .text_size(13.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, stage_hint_text(ui, stage)))
        )
        .child(metrics_strip)
        .child(sample_sec)
        .child(results_el)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("vector-search-demo");
    var v = new("vector-search-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 15.0; // elapsed (Rank stage so full plane + links + rays + top-3 matches show immediately)
            st.int_val = -1;     // selected stage
            st.bool_val = false; // paused
            st.clock.start_secs = -1.0;
        } else {
            v.elapsed = st.float_val;
            v.selected = st.int_val;
            v.paused = st.bool_val;
            v.last_secs = st.clock.start_secs;
        }
    }

    let out = render(v, ui);

    {
        let st .= ui.state_of(sid);
        st.float_val = v.elapsed;
        st.int_val = v.selected;
        st.bool_val = v.paused;
        st.clock.start_secs = v.last_secs;
    }

    out
}
