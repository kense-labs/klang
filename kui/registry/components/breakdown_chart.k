// BreakdownChart — Interactive stacked breakdown bar chart with Measure / Slice / Segment pickers,
// floating hover tooltip, linked cross-highlighting matrix table, and toggleable legend.
// Source-to-source port of upstream KUI registry/src/components/breakdown_chart.rs.

namespace kui_breakdown_chart;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.motion;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.presentation;
import components.pro_chrome;

enum BreakdownTableMode {
    BySegment,
    BySlice,
}

struct SprintRec {
    status_idx: i64,
    prio_idx: i64,
    team_idx: i64,
    points: f32,
    hours: f32,
}

struct State {
    id_str: const u8[:],
    measure: i64 = 0,          // 0 = Task count, 1 = Story points, 2 = Cycle hours
    slice_dim: i64 = 0,        // 0 = Status, 1 = Priority, 2 = Team
    seg_dim: i64 = 1,          // 0 = Status, 1 = Priority, 2 = Team, 3 = None
    table_by_slice: bool = false,
    hidden_mask: i64 = 0,      // 6-bit mask for hidden segments
    pinned_slice: i64 = -1,
    pinned_seg: i64 = -1,
}

fn new(id: const u8[:] = "breakdown-chart") -> State {
    State {
        id_str: id,
        measure: 0,
        slice_dim: 0,
        seg_dim: 1,
        table_by_slice: false,
        hidden_mask: 0,
        pinned_slice: -1,
        pinned_seg: -1,
    }
}

fn bc_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn bc_nice_ceil(raw: f32) -> f32 {
    if raw <= 10.0 { return 10.0; }
    let exp: f32 = floor(log10(raw));
    let ten: f32 = 10.0;
    let mag = pow(ten, exp);
    let norm = raw / mag;
    let step: f32 = if norm <= 1.2 {
        1.2
    } else if norm <= 1.5 {
        1.5
    } else if norm <= 2.0 {
        2.0
    } else if norm <= 2.5 {
        2.5
    } else if norm <= 5.0 {
        5.0
    } else {
        10.0
    };
    ceil(step * mag)
}

fn bc_dim_len(dim: i64) -> i64 {
    if dim == 0 { 6 } else if dim == 1 { 5 } else if dim == 2 { 4 } else { 1 }
}

fn bc_dim_label(dim: i64, en: bool) -> const u8[:] {
    if dim == 0 {
        if en { "Status" } else { "状态" }
    } else if dim == 1 {
        if en { "Priority" } else { "优先级" }
    } else if dim == 2 {
        if en { "Team" } else { "团队" }
    } else {
        if en { "None" } else { "不拆分" }
    }
}

fn bc_val_label(dim: i64, idx: i64, en: bool, short_name: bool) -> const u8[:] {
    if dim == 0 {
        if en {
            if short_name {
                let s: const u8[:][6] = ["Backlog", "Todo", "Progress", "Review", "Done", "Canceled"];
                return s[idx];
            }
            let s: const u8[:][6] = ["Backlog", "Todo", "In progress", "In review", "Done", "Canceled"];
            return s[idx];
        }
        let z: const u8[:][6] = ["待规划", "待办", "进行中", "评审中", "已完成", "已取消"];
        return z[idx];
    } else if dim == 1 {
        if en {
            let s: const u8[:][5] = ["Urgent", "High", "Medium", "Low", "None"];
            return s[idx];
        }
        let z: const u8[:][5] = ["紧急", "高", "中", "低", "无"];
        return z[idx];
    } else if dim == 2 {
        if en {
            let s: const u8[:][4] = ["Core UI", "Runtime", "Platform", "Growth"];
            return s[idx];
        }
        let z: const u8[:][4] = ["核心界面", "运行时", "平台", "增长"];
        return z[idx];
    }
    if en { "All" } else { "全部" }
}

fn bc_seg_color(seg_dim: i64, idx: i64, dark: bool, p: kui::ProPalette) -> kgpui::Hsla {
    if seg_dim == 3 {
        return p.blue;
    }
    if seg_dim == 1 {
        let prio_c: kgpui::Hsla[5] = [
            kui_ui::rgb(0xf04438),
            kui_ui::rgb(0xe8b000),
            kui_ui::rgb(0x0190fe),
            kui_ui::rgb(0x6cbcf8),
            if dark { kui_ui::rgb(0x52525b) } else { kui_ui::rgb(0xd4d4d8) },
        ];
        return prio_c[idx % 5];
    }
    let fall: kgpui::Hsla[7] = [
        kui_ui::rgb(0xf04438),
        kui_ui::rgb(0xe8b000),
        p.blue,
        kui_ui::rgb(0x6cbcf8),
        if dark { kui_ui::rgb(0x52525b) } else { kui_ui::rgb(0xd4d4d8) },
        p.purple,
        p.teal,
    ];
    fall[idx % 7]
}

fn bc_rec_field(rec: SprintRec, dim: i64) -> i64 {
    if dim == 0 { rec.status_idx } else if dim == 1 { rec.prio_idx } else if dim == 2 { rec.team_idx } else { 0 }
}

fn bc_add_seg(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    r_top: f32,
    r_bot: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    var rt = r_top;
    var rb = r_bot;
    if rt > w * 0.45 { rt = w * 0.45; }
    if rt > h * 0.45 { rt = h * 0.45; }
    if rb > w * 0.45 { rb = w * 0.45; }
    if rb > h * 0.45 { rb = h * 0.45; }
    pb.reset();
    pb.move_to(kui_ui::point(x0 + rt, y0));
    pb.line_to(kui_ui::point(x1 - rt, y0));
    if rt > 0.2 { pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + rt)); }
    pb.line_to(kui_ui::point(x1, y1 - rb));
    if rb > 0.2 { pb.quad_to(kui_ui::point(x1, y1), kui_ui::point(x1 - rb, y1)); }
    pb.line_to(kui_ui::point(x0 + rb, y1));
    if rb > 0.2 { pb.quad_to(kui_ui::point(x0, y1), kui_ui::point(x0, y1 - rb)); }
    pb.line_to(kui_ui::point(x0, y0 + rt));
    if rt > 0.2 { pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + rt, y0)); }
    pb.close();
    pb.fill_into(dl, col);
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    // Measure switcher (0=Task count, 1=Story points, 2=Cycle hours).
    var mi: i64 = 0;
    while mi < 3 {
        let mid = kui_ui::eid_child(base, str("ms-", mi));
        if ui.was_clicked(mid) { st.measure = mi; }
        mi += 1;
    }

    // Slice picker (cycles Status -> Priority -> Team) and Segment picker (cycles Priority -> Team -> Status -> None).
    let slice_btn_id = kui_ui::eid_child(base, "slice-pick");
    let seg_btn_id = kui_ui::eid_child(base, "seg-pick");
    let tbl_seg_id = kui_ui::eid_child(base, "tbl-seg");
    let tbl_slc_id = kui_ui::eid_child(base, "tbl-slc");
    let reset_id = kui_ui::eid_child(base, "leg-reset");

    if ui.was_clicked(slice_btn_id) {
        st.slice_dim = (st.slice_dim + 1) % 3;
        if st.seg_dim == st.slice_dim {
            st.seg_dim = 3;
            st.hidden_mask = 0;
        }
        st.pinned_slice = -1;
        st.pinned_seg = -1;
    }
    if ui.was_clicked(seg_btn_id) {
        var next_seg = (st.seg_dim + 1) % 4;
        if next_seg == st.slice_dim {
            next_seg = (next_seg + 1) % 4;
        }
        st.seg_dim = next_seg;
        st.hidden_mask = 0;
        st.pinned_seg = -1;
    }
    if ui.was_clicked(tbl_seg_id) { st.table_by_slice = false; }
    if ui.was_clicked(tbl_slc_id) { st.table_by_slice = true; }
    if ui.was_clicked(reset_id) { st.hidden_mask = 0; }

    let slice_dim = ((st.slice_dim % 3) + 3) % 3;
    var seg_dim = ((st.seg_dim % 4) + 4) % 4;
    if seg_dim == slice_dim { seg_dim = 3; }
    let stacked = seg_dim != 3;

    let n_slices = bc_dim_len(slice_dim);
    let n_segs = bc_dim_len(seg_dim);

    // Legend visibility toggles & row/column/cell hover detection.
    var hov_seg: i64 = -1;
    var hov_slice: i64 = -1;

    var gi: i64 = 0;
    while gi < n_segs {
        let lid = kui_ui::eid_child(base, str("leg-", gi));
        let rid = kui_ui::eid_child(base, str("row-seg-", gi));
        if stacked && ui.was_clicked(lid) {
            let bit: i64 = 1 << gi;
            if (st.hidden_mask & bit) != 0 {
                st.hidden_mask = st.hidden_mask & (~bit);
            } else {
                st.hidden_mask = st.hidden_mask | bit;
            }
        }
        if stacked && ui.was_clicked(rid) {
            if st.pinned_seg == gi { st.pinned_seg = -1; } else { st.pinned_seg = gi; }
        }
        if stacked && (ui.is_hovered(lid) || ui.is_hovered(rid)) {
            hov_seg = gi;
        }
        gi += 1;
    }

    var si: i64 = 0;
    while si < n_slices {
        let bid = kui_ui::eid_child(base, str("bar-col-", si));
        let rid = kui_ui::eid_child(base, str("row-slc-", si));
        if ui.was_clicked(bid) || ui.was_clicked(rid) {
            if st.pinned_slice == si { st.pinned_slice = -1; } else { st.pinned_slice = si; }
        }
        if ui.is_hovered(bid) || ui.is_hovered(rid) {
            hov_slice = si;
        }
        si += 1;
    }

    // Per-cell hover detection in matrix table (cross-highlights slice + segment simultaneously!).
    si = 0;
    while si < n_slices {
        gi = 0;
        while gi < n_segs {
            let cid = kui_ui::eid_child(base, str("cell-", si, "-", gi));
            if ui.is_hovered(cid) {
                hov_slice = si;
                if stacked { hov_seg = gi; }
            }
            gi += 1;
        }
        si += 1;
    }

    let act_slice = if hov_slice >= 0 { hov_slice } else if st.pinned_slice >= 0 && st.pinned_slice < n_slices { st.pinned_slice } else { -1 };
    let act_seg = if stacked {
        if hov_seg >= 0 { hov_seg } else if st.pinned_seg >= 0 && st.pinned_seg < n_segs { st.pinned_seg } else { -1 }
    } else {
        -1
    };

    // Build exact 212-record Sprint 24 dataset (Status 6 x Priority 5 x Team 4) from breakdown_chart.rs.
    let counts: i64[30] = [
        3,  6,  6,  8,  3,   // Backlog     (26)
        1,  7, 12, 11,  5,   // Todo        (36)
        1,  9, 12,  7,  5,   // In progress (34)
        0,  1,  6,  4,  2,   // In review   (13)
        7, 14, 23, 25, 27,   // Done        (96)
        0,  1,  3,  1,  2,   // Canceled    (7)
    ];
    let pts_by_prio: f32[5] = [8.0, 5.0, 3.0, 2.0, 1.0];
    let hrs_by_prio: f32[5] = [14.0, 9.0, 6.0, 3.0, 2.0];

    var records: SprintRec[>..] = [];
    var seq: i64 = 0;
    var st_i: i64 = 0;
    while st_i < 6 {
        var pr_i: i64 = 0;
        while pr_i < 5 {
            let cnt = counts[st_i * 5 + pr_i];
            var k: i64 = 0;
            while k < cnt {
                let team_i = seq % 4;
                seq += 1;
                records.push(SprintRec {
                    status_idx: st_i,
                    prio_idx: pr_i,
                    team_idx: team_i,
                    points: pts_by_prio[pr_i],
                    hours: hrs_by_prio[pr_i],
                });
                k += 1;
            }
            pr_i += 1;
        }
        st_i += 1;
    }

    // Aggregate into [6 x 6] fixed matrix for current slice_dim x seg_dim & measure.
    var matrix: f32[36] = [0.0; 36];
    var ri: i64 = 0;
    while ri < records.len {
        let rec = records[ri];
        let s_idx = bc_rec_field(rec, slice_dim);
        let g_idx = if stacked { bc_rec_field(rec, seg_dim) } else { 0 };
        let val: f32 = if st.measure == 0 { 1.0 } else if st.measure == 1 { rec.points } else { rec.hours };
        matrix[s_idx * 6 + g_idx] = matrix[s_idx * 6 + g_idx] + val;
        ri += 1;
    }

    var slice_totals: f32[6] = [0.0; 6];
    var seg_totals: f32[6] = [0.0; 6];
    var grand_total: f32 = 0.0;
    var max_slice: f32 = 0.0;

    si = 0;
    while si < n_slices {
        var stot: f32 = 0.0;
        gi = 0;
        while gi < n_segs {
            let v = matrix[si * 6 + gi];
            let bit: i64 = 1 << gi;
            let visible = !stacked || ((st.hidden_mask & bit) == 0);
            if visible {
                stot = stot + v;
                seg_totals[gi] = seg_totals[gi] + v;
                grand_total = grand_total + v;
            }
            gi += 1;
        }
        slice_totals[si] = stot;
        if stot > max_slice { max_slice = stot; }
        si += 1;
    }

    let target_ceil = bc_nice_ceil(max_slice);
    let ceil_id = kui_ui::eid_child(base, "ceil-s");
    var anim_ceil: f32 = target_ceil;
    {
        let ceil_s .= ui.state_of(ceil_id);
        if !ceil_s.initialized {
            ceil_s.initialized = true;
            ceil_s.primary_slide = kui_ui::slide_new(target_ceil);
        }
        ceil_s.primary_slide.set(target_ceil, ui.reduced_motion);
        let c_val, c_act = ceil_s.primary_slide.value(ui.reduced_motion);
        anim_ceil = c_val;
        if c_act { ui.needs_redraw = true; }
    }

    // Spring-morph every bar column height ratio.
    var col_ratios: f32[6] = [0.0; 6];
    si = 0;
    while si < n_slices {
        let tgt_r = if anim_ceil > 0.0 { bc_clamp(slice_totals[si] / anim_ceil, 0.0, 1.0) } else { 0.0 };
        let bsid = kui_ui::eid_child(base, str("bs-", si));
        {
            let bs .= ui.state_of(bsid);
            if !bs.initialized {
                bs.initialized = true;
                bs.primary_slide = kui_ui::slide_new(tgt_r);
            }
            bs.primary_slide.set(tgt_r, ui.reduced_motion);
            let cr_val, cr_act = bs.primary_slide.value(ui.reduced_motion);
            col_ratios[si] = bc_clamp(cr_val, 0.0, 1.0);
            if cr_act { ui.needs_redraw = true; }
        }
        si += 1;
    }

    let card_bg = p.card;
    let grid_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let unit_lbl: const u8[:] = if st.measure == 0 {
        kui::tr(ui, "tasks", "项")
    } else if st.measure == 1 {
        kui::tr(ui, "pts", "点")
    } else {
        kui::tr(ui, "hrs", "小时")
    };

    // Dynamic header readout when hovering a slice, segment, or matrix cell.
    var shown_v: f32 = grand_total;
    var shown_ctx: u8[>..] = str(unit_lbl);
    if act_slice >= 0 && act_seg >= 0 {
        let bit: i64 = 1 << act_seg;
        shown_v = if (st.hidden_mask & bit) != 0 { 0.0 } else { matrix[act_slice * 6 + act_seg] };
        let sl = bc_val_label(slice_dim, act_slice, en, false);
        let sg = bc_val_label(seg_dim, act_seg, en, false);
        shown_ctx = str(sl, " · ", sg, " ", unit_lbl);
    } else if act_slice >= 0 {
        shown_v = slice_totals[act_slice];
        let sl = bc_val_label(slice_dim, act_slice, en, false);
        shown_ctx = str(sl, " · ", unit_lbl);
    } else if act_seg >= 0 {
        shown_v = seg_totals[act_seg];
        let sg = bc_val_label(seg_dim, act_seg, en, false);
        shown_ctx = str(sg, " · ", unit_lbl);
    }

    let header = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Sprint 24", "第 24 迭代工作量拆分")).text_size(15.0).font_semibold().text_color(p.ink))
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, str((shown_v + 0.5) as i64)).text_size(16.0).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink))
                .child(kui_ui::text_el(ui, shown_ctx).text_size(11.5).whitespace_nowrap().text_color(p.muted))
        );

    // Controls row: Measure switcher + Slice picker + Segment picker.
    let m_en: const u8[:][3] = ["Task count", "Story points", "Cycle hours"];
    let m_zh: const u8[:][3] = ["任务数量", "故事点数", "执行工时"];
    var m_strip = kui_ui::div(ui)
        .flex_none().p(2.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    mi = 0;
    while mi < 3 {
        let sel = st.measure == mi;
        let mid = kui_ui::eid_child(base, str("ms-", mi));
        let ml = if en { m_en[mi] } else { m_zh[mi] };
        m_strip = m_strip.child(
            kui_ui::div(ui)
                .id_u64(mid).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                .flex_none().h(24.0).px_pad(8.0).rounded(5.0)
                .bg(if sel { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, ml).text_size(11.0).font_medium().whitespace_nowrap().text_color(if sel { p.ink } else { p.muted }))
        );
        mi += 1;
    }

    let slice_pick = kui_ui::div(ui)
        .id_u64(slice_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .flex_none().h(26.0).px_pad(8.0).rounded(6.0)
        .bg(p.subtle).hover_bg(p.hover).border_1().border_color(p.line)
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Slice:", "分组:")).text_size(11.0).whitespace_nowrap().text_color(p.muted))
        .child(kui_ui::text_el(ui, bc_dim_label(slice_dim, en)).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink));

    let seg_pick = kui_ui::div(ui)
        .id_u64(seg_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .flex_none().h(26.0).px_pad(8.0).rounded(6.0)
        .bg(if stacked { p.blue.opacity(if dark { 0.18 } else { 0.10 }) } else { p.subtle })
        .border_1().border_color(if stacked { p.blue.opacity(0.32) } else { p.line })
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Segment:", "拆分:")).text_size(11.0).whitespace_nowrap().text_color(if stacked { p.blue } else { p.muted }))
        .child(kui_ui::text_el(ui, bc_dim_label(seg_dim, en)).text_size(11.0).font_medium().whitespace_nowrap().text_color(if stacked { p.blue } else { p.muted }));

    let controls_row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(m_strip)
        .child(kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0).child(slice_pick).child(seg_pick));

    // Vector GPU Stacked Vertical Bar Plot (responsive width).
    let plot_w: f32 = bc_clamp(ui.viewport_w - 88.0, 340.0, 520.0);
    let plot_h: f32 = 178.0;
    let pad_l: f32 = 34.0;
    let pad_r: f32 = 10.0;
    let pad_t: f32 = 22.0;
    let pad_b: f32 = 24.0;
    let chart_w = plot_w - pad_l - pad_r;
    let chart_h = plot_h - pad_t - pad_b;
    let base_y = pad_t + chart_h;
    let slot_w = chart_w / (n_slices as f32);
    let col_w: f32 = bc_clamp(slot_w * 0.56, 26.0, 48.0);

    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};

    // Horizontal dashed gridlines (0, 25%, 50%, 75%, 100%).
    var gline: i64 = 0;
    while gline <= 4 {
        let frac = (gline as f32) / 4.0;
        let gy = base_y - frac * chart_h;
        if gline == 0 {
            pb.reset();
            pb.move_to(kui_ui::point(pad_l, gy));
            pb.line_to(kui_ui::point(plot_w - pad_r, gy));
            pb.stroke_into(dl, 1.0, grid_c, false);
        } else {
            var dx = pad_l;
            while dx < plot_w - pad_r - 2.0 {
                let x_end = if dx + 4.0 < plot_w - pad_r { dx + 4.0 } else { plot_w - pad_r };
                pb.reset();
                pb.move_to(kui_ui::point(dx, gy));
                pb.line_to(kui_ui::point(x_end, gy));
                pb.stroke_into(dl, 1.0, grid_c, false);
                dx += 8.0;
            }
        }
        gline += 1;
    }

    // Draw stacked (or single-series) vertical columns.
    si = 0;
    while si < n_slices {
        let cx = pad_l + ((si as f32) + 0.5) * slot_w;
        let x0 = cx - col_w * 0.5;
        let x1 = cx + col_w * 0.5;
        let tot_h = col_ratios[si] * chart_h;
        let stot = slice_totals[si];
        let col_dim: f32 = if act_slice >= 0 && act_slice != si { 0.34 } else { 1.0 };

        if tot_h > 0.5 && stot > 0.0 {
            if !stacked {
                bc_add_seg(pb, dl, x0, base_y - tot_h, x1, base_y, 5.0, 2.0, p.blue.opacity(col_dim));
            } else {
                var top_gi: i64 = -1;
                var bot_gi: i64 = -1;
                gi = 0;
                while gi < n_segs {
                    let bit: i64 = 1 << gi;
                    if (st.hidden_mask & bit) == 0 && matrix[si * 6 + gi] > 0.0 {
                        if bot_gi < 0 { bot_gi = gi; }
                        top_gi = gi;
                    }
                    gi += 1;
                }
                var cur_y = base_y;
                gi = 0;
                while gi < n_segs {
                    let bit: i64 = 1 << gi;
                    let v = matrix[si * 6 + gi];
                    if (st.hidden_mask & bit) == 0 && v > 0.0 {
                        var sh = (v / stot) * tot_h;
                        if sh < 2.5 { sh = 2.5; }
                        let y1 = cur_y;
                        let y0 = cur_y - sh;
                        let seg_fade: f32 = if act_seg >= 0 && act_seg != gi { 0.24 } else { 1.0 };
                        let alpha: f32 = col_dim * seg_fade;
                        let scol = bc_seg_color(seg_dim, gi, dark, p);
                        bc_add_seg(
                            pb, dl, x0, y0, x1, y1 - (if gi == bot_gi { 0.0 } else { 1.0 }),
                            if gi == top_gi { 4.5 } else { 1.0 },
                            if gi == bot_gi { 2.0 } else { 1.0 },
                            scol.opacity(alpha),
                        );
                        cur_y = y0;
                    }
                    gi += 1;
                }
            }
        }
        si += 1;
    }

    var plot_box = kui_ui::div(ui)
        .w(plot_w).h(plot_h).relative()
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Y-axis tick labels.
    gline = 0;
    while gline <= 4 {
        if gline == 0 || gline == 2 || gline == 4 {
            let frac = (gline as f32) / 4.0;
            let gy = base_y - frac * chart_h - 6.0;
            let val_i = ((anim_ceil * frac) + 0.5) as i64;
            plot_box = plot_box.child(
                kui_ui::div(ui).absolute().left(0.0).top(gy).w(30.0).flex_row().justify_end()
                    .child(kui_ui::text_el(ui, str(val_i)).text_size(10.0).font_mono().whitespace_nowrap().text_color(p.muted))
            );
        }
        gline += 1;
    }

    // Slice totals on top of bars + x-axis labels + clickable bar hit slots.
    si = 0;
    while si < n_slices {
        let cx = pad_l + ((si as f32) + 0.5) * slot_w;
        let top_y = base_y - col_ratios[si] * chart_h - 15.0;
        let is_hot = act_slice == si;
        let bid = kui_ui::eid_child(base, str("bar-col-", si));
        let sl_short = bc_val_label(slice_dim, si, en, true);
        plot_box = plot_box
            .child(
                kui_ui::div(ui).absolute().left(cx - 24.0).top(top_y).w(48.0).flex_row().justify_center()
                    .child(
                        kui_ui::text_el(ui, str((slice_totals[si] + 0.5) as i64))
                            .text_size(10.5).font_mono().font_semibold().whitespace_nowrap()
                            .text_color(if is_hot { p.ink } else { p.muted })
                    )
            )
            .child(
                kui_ui::div(ui).absolute().left(cx - 34.0).top(base_y + 5.0).w(68.0).flex_row().justify_center()
                    .child(
                        kui_ui::text_el(ui, sl_short)
                            .text_size(10.5).font_medium().whitespace_nowrap()
                            .text_color(if is_hot { p.ink } else { p.muted })
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .absolute().left(pad_l + (si as f32) * slot_w).top(pad_t).w(slot_w).h(chart_h + 20.0)
            );
        si += 1;
    }

    // Floating hover tooltip over active slice column (matching upstream breakdown_chart.rs).
    if act_slice >= 0 && act_slice < n_slices {
        let cx = pad_l + ((act_slice as f32) + 0.5) * slot_w;
        let tip_w: f32 = 166.0;
        let tip_x = if cx > plot_w * 0.52 {
            max(pad_l, cx - col_w * 0.5 - tip_w - 8.0)
        } else {
            min(plot_w - tip_w - 4.0, cx + col_w * 0.5 + 8.0)
        };
        let sl_name = bc_val_label(slice_dim, act_slice, en, false);
        var tip = kui_ui::div(ui)
            .absolute().left(tip_x).top(8.0).w(tip_w).p(8.0).rounded(8.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .flex_col().gap(3.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                    .child(kui_ui::text_el(ui, sl_name).text_size(11.5).font_semibold().whitespace_nowrap().text_color(p.ink))
                    .child(kui_ui::text_el(ui, str((slice_totals[act_slice] + 0.5) as i64, " ", unit_lbl)).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
            );
        if stacked {
            gi = 0;
            while gi < n_segs {
                let bit: i64 = 1 << gi;
                let v = matrix[act_slice * 6 + gi];
                if (st.hidden_mask & bit) == 0 && v > 0.0 {
                    let scol = bc_seg_color(seg_dim, gi, dark, p);
                    let sg_l = bc_val_label(seg_dim, gi, en, false);
                    let row_hot = act_seg == gi;
                    tip = tip.child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                    .child(kui_ui::div(ui).size(6.5).flex_none().rounded(2.0).bg(scol))
                                    .child(kui_ui::text_el(ui, sg_l).text_size(10.5).whitespace_nowrap().text_color(if row_hot { p.ink } else { p.muted }))
                            )
                            .child(kui_ui::text_el(ui, str((v + 0.5) as i64)).text_size(10.5).font_mono().font_medium().whitespace_nowrap().text_color(p.ink))
                    );
                }
                gi += 1;
            }
        }
        plot_box = plot_box.child(tip);
    }

    // Table toolbar (`By segment` | `By slice`) + upstream cross-highlight hint.
    let table_toolbar = kui_ui::div(ui)
        .w_full().pt(8.0).border_t_1().border_color(p.line)
        .flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Hover any row or matrix cell to highlight across bars", "悬停任一表格行或单元格即可联动高亮柱状图"))
                .text_size(10.5).text_color(p.muted)
        )
        .child(
            kui_ui::div(ui).flex_none().p(2.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(tbl_seg_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .flex_none().h(20.0).px_pad(7.0).rounded(4.0)
                        .bg(if !st.table_by_slice { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "By segment", "按拆分项")).text_size(10.5).font_medium().whitespace_nowrap().text_color(if !st.table_by_slice { p.ink } else { p.muted }))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(tbl_slc_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                        .flex_none().h(20.0).px_pad(7.0).rounded(4.0)
                        .bg(if st.table_by_slice { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "By slice", "按分组列")).text_size(10.5).font_medium().whitespace_nowrap().text_color(if st.table_by_slice { p.ink } else { p.muted }))
                )
        );

    // Linked cross-highlighting matrix table.
    var tbl_el = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    let tot_hdr = kui::tr(ui, "Total", "合计");
    if !st.table_by_slice && stacked {
        // Rows = segments, Cols = slices + Total.
        var hdr = kui_ui::div(ui).w_full().h(22.0).px_pad(6.0).flex_row().items_center()
            .child(kui_ui::div(ui).w(76.0).flex_none().child(kui_ui::text_el(ui, bc_dim_label(seg_dim, en)).text_size(10.5).font_medium().whitespace_nowrap().text_color(p.muted)));
        si = 0;
        while si < n_slices {
            let sh = bc_val_label(slice_dim, si, en, true);
            hdr = hdr.child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().justify_end()
                    .child(kui_ui::text_el(ui, sh).text_size(10.0).font_medium().whitespace_nowrap().text_color(if act_slice == si { p.ink } else { p.muted }))
            );
            si += 1;
        }
        hdr = hdr.child(
            kui_ui::div(ui).w(46.0).flex_none().flex_row().justify_end()
                .child(kui_ui::text_el(ui, tot_hdr).text_size(10.0).font_semibold().whitespace_nowrap().text_color(p.muted))
        );
        tbl_el = tbl_el.child(hdr);

        gi = 0;
        while gi < n_segs {
            let bit: i64 = 1 << gi;
            let hidden = (st.hidden_mask & bit) != 0;
            let is_hot = act_seg == gi;
            let rid = kui_ui::eid_child(base, str("row-seg-", gi));
            let sg_lbl = bc_val_label(seg_dim, gi, en, false);
            let scol = bc_seg_color(seg_dim, gi, dark, p);
            var row = kui_ui::div(ui)
                .id_u64(rid).role(kgpui::Role.Row).tab_index(0).cursor_pointer()
                .w_full().h(24.0).px_pad(6.0).rounded(5.0)
                .bg(if is_hot { p.hover } else { kgpui::transparent_black() })
                .opacity(if hidden { 0.38 } else { 1.0 })
                .flex_row().items_center()
                .child(
                    kui_ui::div(ui).w(76.0).flex_none().flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(scol))
                        .child(kui_ui::text_el(ui, sg_lbl).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink))
                );
            si = 0;
            while si < n_slices {
                let v = ((matrix[si * 6 + gi]) + 0.5) as i64;
                let cell_hot = act_slice == si && act_seg == gi;
                let col_or_row = is_hot || act_slice == si;
                let cid = kui_ui::eid_child(base, str("cell-", si, "-", gi));
                row = row.child(
                    kui_ui::div(ui).id_u64(cid).flex_1().min_w(0.0).h(22.0).px_pad(3.0).rounded(4.0)
                        .bg(if cell_hot { p.select } else { kgpui::transparent_black() })
                        .flex_row().items_center().justify_end()
                        .child(kui_ui::text_el(ui, str(v)).text_size(11.0).font_mono().whitespace_nowrap().text_color(if col_or_row { p.ink } else { p.muted }))
                );
                si += 1;
            }
            let rt = ((seg_totals[gi]) + 0.5) as i64;
            row = row.child(
                kui_ui::div(ui).w(46.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, str(rt)).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
            );
            tbl_el = tbl_el.child(row);
            gi += 1;
        }
    } else {
        // Rows = slices, Cols = segments (if stacked) + Total.
        var hdr = kui_ui::div(ui).w_full().h(22.0).px_pad(6.0).flex_row().items_center()
            .child(kui_ui::div(ui).w(84.0).flex_none().child(kui_ui::text_el(ui, bc_dim_label(slice_dim, en)).text_size(10.5).font_medium().whitespace_nowrap().text_color(p.muted)));
        if stacked {
            gi = 0;
            while gi < n_segs {
                let sg_lbl = bc_val_label(seg_dim, gi, en, true);
                hdr = hdr.child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_row().justify_end()
                        .child(kui_ui::text_el(ui, sg_lbl).text_size(10.0).font_medium().whitespace_nowrap().text_color(if act_seg == gi { p.ink } else { p.muted }))
                );
                gi += 1;
            }
        }
        hdr = hdr.child(
            kui_ui::div(ui).w(48.0).flex_none().flex_row().justify_end()
                .child(kui_ui::text_el(ui, tot_hdr).text_size(10.0).font_semibold().whitespace_nowrap().text_color(p.muted))
        );
        tbl_el = tbl_el.child(hdr);

        si = 0;
        while si < n_slices {
            let is_hot = act_slice == si;
            let rid = kui_ui::eid_child(base, str("row-slc-", si));
            let sl_lbl = bc_val_label(slice_dim, si, en, false);
            var row = kui_ui::div(ui)
                .id_u64(rid).role(kgpui::Role.Row).tab_index(0).cursor_pointer()
                .w_full().h(24.0).px_pad(6.0).rounded(5.0)
                .bg(if is_hot { p.hover } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::div(ui).w(84.0).flex_none().child(kui_ui::text_el(ui, sl_lbl).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink)));
            if stacked {
                gi = 0;
                while gi < n_segs {
                    let bit: i64 = 1 << gi;
                    let hidden = (st.hidden_mask & bit) != 0;
                    let v = ((matrix[si * 6 + gi]) + 0.5) as i64;
                    let cell_hot = act_slice == si && act_seg == gi;
                    let cid = kui_ui::eid_child(base, str("cell-", si, "-", gi));
                    row = row.child(
                        kui_ui::div(ui).id_u64(cid).flex_1().min_w(0.0).h(22.0).px_pad(3.0).rounded(4.0)
                            .bg(if cell_hot { p.select } else { kgpui::transparent_black() })
                            .flex_row().items_center().justify_end().opacity(if hidden { 0.35 } else { 1.0 })
                            .child(kui_ui::text_el(ui, str(v)).text_size(11.0).font_mono().whitespace_nowrap().text_color(if is_hot || act_seg == gi { p.ink } else { p.muted }))
                    );
                    gi += 1;
                }
            }
            let rt = ((slice_totals[si]) + 0.5) as i64;
            row = row.child(
                kui_ui::div(ui).w(48.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, str(rt)).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
            );
            tbl_el = tbl_el.child(row);
            si += 1;
        }
    }

    // Interactive toggleable segment legend footer + Reset button.
    var leg_chips = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(5.0);
    gi = 0;
    while gi < n_segs {
        let bit: i64 = 1 << gi;
        let hidden = (st.hidden_mask & bit) != 0;
        let is_hot = act_seg == gi;
        let lid = kui_ui::eid_child(base, str("leg-", gi));
        let sg_lbl = bc_val_label(seg_dim, gi, en, false);
        let scol = bc_seg_color(seg_dim, gi, dark, p);
        leg_chips = leg_chips.child(
            kui_ui::div(ui)
                .id_u64(lid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_none().h(24.0).px_pad(8.0).rounded(6.0)
                .bg(if is_hot && !hidden { p.hover } else { p.subtle })
                .border_1().border_color(if is_hot && !hidden { scol.opacity(0.45) } else { p.line })
                .opacity(if hidden { 0.40 } else { 1.0 })
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(scol))
                .child(kui_ui::text_el(ui, sg_lbl).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink))
        );
        gi += 1;
    }

    var footer = kui_ui::div(ui)
        .w_full().pt(8.0).border_t_1().border_color(p.line)
        .flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(leg_chips);
    if st.hidden_mask != 0 {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(reset_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_none().h(24.0).px_pad(9.0).rounded(6.0).bg(p.blue.opacity(0.12)).hover_bg(p.blue.opacity(0.20))
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.0).font_semibold().whitespace_nowrap().text_color(p.blue))
        );
    }

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(580.0).p(16.0).flex_col().gap(10.0)
        .rounded(10.0).bg(card_bg).border_1().border_color(p.line).shadow_sm()
        .child(header)
        .child(controls_row)
        .child(plot_box)
        .child(table_toolbar)
        .child(tbl_el);

    if stacked {
        card = card.child(footer);
    }
    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:breakdown-chart");
    let m_id = kui_ui::eid_child(sid, "mask");
    let p_id = kui_ui::eid_child(sid, "pins");
    var packed: i64 = 0 | (0 << 2) | (1 << 4);
    {
        let r .= ui.state_of(sid);
        if !r.initialized { r.initialized = true; r.int_val = packed; }
        packed = r.int_val;
    }
    var table_by_slice_v: bool = false;
    var hidden_mask_v: i64 = 0;
    {
        let rm .= ui.state_of(m_id);
        table_by_slice_v = rm.bool_val;
        hidden_mask_v = rm.int_val;
    }
    var pinned_slice_v: i64 = -1;
    var pinned_seg_v: i64 = -1;
    {
        let rp .= ui.state_of(p_id);
        if !rp.initialized { rp.initialized = true; rp.int_val = -1; rp.float_val = -1.0; }
        pinned_slice_v = rp.int_val;
        pinned_seg_v = rp.float_val as i64;
    }
    var st = State {
        id_str: "breakdown-chart",
        measure: packed & 3,
        slice_dim: (packed >> 2) & 3,
        seg_dim: (packed >> 4) & 3,
        table_by_slice: table_by_slice_v,
        hidden_mask: hidden_mask_v,
        pinned_slice: pinned_slice_v,
        pinned_seg: pinned_seg_v,
    };
    let el = st.render(ui);
    {
        let r2 .= ui.state_of(sid);
        r2.int_val = (st.measure & 3) | ((st.slice_dim & 3) << 2) | ((st.seg_dim & 3) << 4);
    }
    {
        let rm2 .= ui.state_of(m_id);
        rm2.bool_val = st.table_by_slice;
        rm2.int_val = st.hidden_mask;
    }
    {
        let rp2 .= ui.state_of(p_id);
        rp2.int_val = st.pinned_slice;
        rp2.float_val = st.pinned_seg as f32;
    }
    el
}
