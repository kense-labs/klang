// Treemap — Squarified zoomable treemap with region drill-down breadcrumbs, metric & shading switches, and color scale legend.
// Source-to-source pure-K port of KUI registry/src/components/treemap.rs & extra_story/charts.rs.

namespace kui_treemap;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

let BRANCH_HEX: u32[4] = [0x55adff, 0x9c37be, 0xe66e00, 0x00a861];
let STEPS: i64 = 5;

struct Rect {
    x: f32 = 0.0,
    y: f32 = 0.0,
    w: f32 = 0.0,
    h: f32 = 0.0,
}

struct TreeLeaf {
    region_idx: i64,
    sub_idx: i64,
    label: const u8[:],
    revenue: f32,
    customers: f32,
    growth: f32,
    retention: f32,
}

struct Treemap {
    id_str: const u8[:],
    title: const u8[:],
    center_region: i64 = -1, // -1 = root (all 4 regions), 0..3 = drilled into region
    metric: i64 = 0,         // 0 = Revenue, 1 = Customers
    shade: i64 = 0,          // 0 = Growth, 1 = Retention
    active_leaf: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:]) -> Treemap {
    Treemap { id_str: id, title: title, center_region: -1, metric: 0, shade: 0, active_leaf: -1 }
}

fn format_grouped(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let d10 = round(max(0.0, v) * 10.0) as i64;
    let whole = d10 / 10;
    let frac = d10 % 10;
    let digits = str(whole);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    if frac > 0 { format(out, ".", frac); }
    out
}

fn format_pct(v: f32) -> u8[>..] {
    let d10 = round(max(0.0, v) * 1000.0) as i64;
    if d10 % 10 == 0 { return str(d10 / 10, "%"); }
    str(d10 / 10, ".", d10 % 10, "%")
}

// Greedy Bruls-Huizing-van Wijk squarification into rect (exact port of treemap.rs `squarify`).
fn squarify(values: const f32[:], bounds: Rect) -> Rect[>..] {
    let n = values.len;
    var out: Rect[>..] = [];
    for _ in 0..n { out.push(Rect {}); }

    var order: i64[>..] = [];
    var total: f32 = 0.0;
    for i in 0..n {
        if values[i] > 0.0 {
            order.push(i);
            total += values[i];
        }
    }
    if total <= 0.0 || bounds.w <= 0.0 || bounds.h <= 0.0 { return out; }

    // Sort descending
    for a in 0..order.len {
        for b in (a + 1)..order.len {
            if values[order[b]] > values[order[a]] {
                let tmp = order[a];
                order[a] = order[b];
                order[b] = tmp;
            }
        }
    }

    let scale = (bounds.w * bounds.h) / total;
    var rx = bounds.x;
    var ry = bounds.y;
    var rw = bounds.w;
    var rh = bounds.h;
    var i: i64 = 0;

    while i < order.len {
        let side = min(rw, rh);
        let side2 = max(0.001, side * side);
        var row_sum: f32 = values[order[i]] * scale;
        var row_max: f32 = row_sum;
        var row_min: f32 = row_sum;
        var best_w = max((side2 * row_max) / max(0.001, row_sum * row_sum), (row_sum * row_sum) / max(0.001, side2 * row_min));
        var j = i + 1;
        while j < order.len {
            let nxt = values[order[j]] * scale;
            let ns = row_sum + nxt;
            let nmax = max(row_max, nxt);
            let nmin = min(row_min, nxt);
            let nw = max((side2 * nmax) / max(0.001, ns * ns), (ns * ns) / max(0.001, side2 * nmin));
            if nw > best_w { break; }
            row_sum = ns;
            row_max = nmax;
            row_min = nmin;
            best_w = nw;
            j += 1;
        }

        if rw >= rh {
            let cw = row_sum / max(0.001, rh);
            var cy = ry;
            for k in i..j {
                let area = values[order[k]] * scale;
                let th = area / max(0.001, cw);
                out[order[k]] = Rect { x: rx, y: cy, w: cw, h: th };
                cy += th;
            }
            rx += cw;
            rw = max(0.0, rw - cw);
        } else {
            let rh_strip = row_sum / max(0.001, rw);
            var cx = rx;
            for k in i..j {
                let area = values[order[k]] * scale;
                let tw = area / max(0.001, rh_strip);
                out[order[k]] = Rect { x: cx, y: ry, w: tw, h: rh_strip };
                cx += tw;
            }
            ry += rh_strip;
            rh = max(0.0, rh - rh_strip);
        }
        i = j;
    }
    out
}

fn render_treemap(
    tm: Treemap&,
    ui: kui_ui::Ui&,
    region_labels: const (const u8[:])[:],
    leaves: const TreeLeaf[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(tm.id_str);
    let crumb_root = kui_ui::eid_child(base, "crumb-root");

    let m0 = kui_ui::eid_index(kui_ui::eid_child(base, "met"), 0);
    let m1 = kui_ui::eid_index(kui_ui::eid_child(base, "met"), 1);
    let s0 = kui_ui::eid_index(kui_ui::eid_child(base, "shd"), 0);
    let s1 = kui_ui::eid_index(kui_ui::eid_child(base, "shd"), 1);
    if ui.was_clicked(m0) { tm.metric = 0; }
    if ui.was_clicked(m1) { tm.metric = 1; }
    if ui.was_clicked(s0) { tm.shade = 0; }
    if ui.was_clicked(s1) { tm.shade = 1; }
    if ui.was_clicked(crumb_root) { tm.center_region = -1; tm.active_leaf = -1; }

    let stage_w: f32 = 540.0;
    let stage_h: f32 = 340.0;
    let shade_lo: f32 = if tm.shade == 0 { 0.0 } else { 70.0 };
    let shade_hi: f32 = if tm.shade == 0 { 20.0 } else { 100.0 };
    let shade_name = if tm.shade == 0 { kui::tr(ui, "Growth", "增长") } else { kui::tr(ui, "Retention", "留存") };

    // Aggregate per-region metrics & detect clicks
    var reg_totals: f32[>..] = [];
    var grand_total: f32 = 0.0;
    for r in 0..4 {
        var rt: f32 = 0.0;
        for lf in leaves {
            if lf.region_idx == r {
                rt += if tm.metric == 0 { lf.revenue } else { lf.customers };
            }
        }
        reg_totals.push(rt);
        grand_total += rt;
    }

    var hover_leaf: i64 = -1;
    for li in 0..leaves.len {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leaf"), li);
        if ui.is_hovered(lid) { hover_leaf = li; }
        if ui.was_clicked(lid) {
            if tm.center_region < 0 {
                // Click any region tile from root -> drill into that region!
                tm.center_region = leaves[li].region_idx;
                tm.active_leaf = -1;
            } else {
                tm.active_leaf = if tm.active_leaf == li { -1 } else { li };
            }
        }
    }
    for r in 0..4 {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "reg"), r);
        if ui.was_clicked(rid) {
            tm.center_region = r;
            tm.active_leaf = -1;
        }
    }
    let inspect_leaf = if hover_leaf >= 0 { hover_leaf } else { tm.active_leaf };

    // Build squarified stage
    var stage = kui_ui::div(ui)
        .relative()
        .w(stage_w)
        .h(stage_h)
        .rounded(10.0)
        .overflow_hidden()
        .bg(p.stage);

    if tm.center_region < 0 {
        // Root view: 4 top-level region frames containing 3 nested leaf tiles each
        let reg_rects = squarify(reg_totals, Rect { x: 0.0, y: 0.0, w: stage_w, h: stage_h });
        for r in 0..4 {
            let rr = reg_rects[r];
            let gx = rr.x + 2.0;
            let gy = rr.y + 2.0;
            let gw = max(0.0, rr.w - 4.0);
            let gh = max(0.0, rr.h - 4.0);
            let hue = kui_ui::rgb(BRANCH_HEX[r]);
            let rid = kui_ui::eid_index(kui_ui::eid_child(base, "reg"), r);

            // Region container header
            stage = stage.child(
                kui_ui::div(ui)
                    .id_u64(rid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .absolute()
                    .left(gx)
                    .top(gy)
                    .w(gw)
                    .h(gh)
                    .rounded(8.0)
                    .bg(p.panel.blend(hue.opacity(0.10)))
                    .border_1()
                    .border_color(hue.opacity(0.28))
                    .overflow_hidden()
                    .cursor_pointer()
                    .px_pad(8.0)
                    .pt(4.0)
                    .flex_row()
                    .items_start()
                    .justify_between()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, region_labels[r]).flex_1().min_w(0.0).text_size(12.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, format_grouped(reg_totals[r])).flex_none().text_size(11.5).font_mono().text_color(p.secondary).whitespace_nowrap()),
            );

            // Child leaves squarified inside region rect below 24px header
            var sub_vals: f32[>..] = [];
            var sub_idx_list: i64[>..] = [];
            for li in 0..leaves.len {
                if leaves[li].region_idx == r {
                    sub_vals.push(if tm.metric == 0 { leaves[li].revenue } else { leaves[li].customers });
                    sub_idx_list.push(li);
                }
            }
            let inner_rect = Rect { x: gx + 4.0, y: gy + 24.0, w: max(0.0, gw - 8.0), h: max(0.0, gh - 28.0) };
            let child_rects = squarify(sub_vals, inner_rect);
            for ci in 0..sub_idx_list.len {
                let li = sub_idx_list[ci];
                let cr = child_rects[ci];
                let tw = max(0.0, cr.w - 3.0);
                let th = max(0.0, cr.h - 3.0);
                if tw < 4.0 || th < 4.0 { continue; }
                let sh_val = if tm.shade == 0 { leaves[li].growth } else { leaves[li].retention };
                let t_sh = kui_ui::clamp01((sh_val - shade_lo) / max(0.001, shade_hi - shade_lo));
                let q_step = round(t_sh * (STEPS - 1)) / (STEPS - 1);
                let fill_op = (14.0 + q_step * 44.0) / 100.0;
                let fill_c = p.panel.blend(hue.opacity(fill_op));
                let is_act = inspect_leaf == li;
                let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leaf"), li);

                var tile = kui_ui::div(ui)
                    .id_u64(lid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .absolute()
                    .left(cr.x + 1.5)
                    .top(cr.y + 1.5)
                    .w(tw)
                    .h(th)
                    .rounded(6.0)
                    .bg(fill_c)
                    .border(if is_act { 2.0 } else { 1.0 })
                    .border_color(if is_act { p.ink } else { p.panel.opacity(0.45) })
                    .overflow_hidden()
                    .px_pad(6.0)
                    .py_pad(5.0)
                    .flex_col()
                    .gap(1.0)
                    .cursor_pointer();
                if tw >= 48.0 && th >= 24.0 {
                    tile = tile.child(kui_ui::text_el(ui, leaves[li].label).w_full().min_w(0.0).text_size(11.5).font_medium().text_color(p.ink).truncate());
                }
                if tw >= 52.0 && th >= 42.0 {
                    tile = tile.child(kui_ui::text_el(ui, format_grouped(sub_vals[ci])).w_full().min_w(0.0).text_size(11.0).font_mono().text_color(p.ink.opacity(0.75)).truncate());
                }
                stage = stage.child(tile);
            }
        }
    } else {
        // Drilled-down region view: region's 3 leaves fill the entire stage
        let r = tm.center_region;
        let hue = kui_ui::rgb(BRANCH_HEX[r]);
        var sub_vals: f32[>..] = [];
        var sub_idx_list: i64[>..] = [];
        for li in 0..leaves.len {
            if leaves[li].region_idx == r {
                sub_vals.push(if tm.metric == 0 { leaves[li].revenue } else { leaves[li].customers });
                sub_idx_list.push(li);
            }
        }
        let child_rects = squarify(sub_vals, Rect { x: 0.0, y: 0.0, w: stage_w, h: stage_h });
        for ci in 0..sub_idx_list.len {
            let li = sub_idx_list[ci];
            let cr = child_rects[ci];
            let tw = max(0.0, cr.w - 4.0);
            let th = max(0.0, cr.h - 4.0);
            let sh_val = if tm.shade == 0 { leaves[li].growth } else { leaves[li].retention };
            let t_sh = kui_ui::clamp01((sh_val - shade_lo) / max(0.001, shade_hi - shade_lo));
            let q_step = round(t_sh * (STEPS - 1)) / (STEPS - 1);
            let fill_op = (14.0 + q_step * 44.0) / 100.0;
            let fill_c = p.panel.blend(hue.opacity(fill_op));
            let is_act = inspect_leaf == li;
            let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leaf"), li);

            let tile = kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .absolute()
                .left(cr.x + 2.0)
                .top(cr.y + 2.0)
                .w(tw)
                .h(th)
                .rounded(8.0)
                .bg(fill_c)
                .border(if is_act { 2.0 } else { 1.0 })
                .border_color(if is_act { p.ink } else { hue.opacity(0.35) })
                .overflow_hidden()
                .p(12.0)
                .flex_col()
                .gap(3.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, leaves[li].label).w_full().min_w(0.0).text_size(14.0).font_medium().text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, format_grouped(sub_vals[ci])).w_full().min_w(0.0).text_size(13.0).font_mono().text_color(p.ink.opacity(0.78)).truncate())
                .child(kui_ui::text_el(ui, str(shade_name, " ", format_grouped(sh_val), "%")).w_full().min_w(0.0).text_size(11.5).text_color(p.secondary).truncate());
            stage = stage.child(tile);
        }
    }

    // Floating inspection tooltip
    if inspect_leaf >= 0 && inspect_leaf < leaves.len {
        let lf = leaves[inspect_leaf];
        let val = if tm.metric == 0 { lf.revenue } else { lf.customers };
        let par_tot = max(0.001, reg_totals[lf.region_idx]);
        let sh_val = if tm.shade == 0 { lf.growth } else { lf.retention };
        stage = stage.child(
            kui_ui::div(ui)
                .absolute()
                .right(12.0)
                .bottom(12.0)
                .w(196.0)
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(12.0)
                .bg(p.tray)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, region_labels[lf.region_idx]).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, lf.label).text_size(13.5).text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, format_grouped(val)).text_size(13.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                )
                .child(kui_ui::text_el(ui, str(format_pct(val / par_tot), " ", kui::tr(ui, "of ", "占 "), region_labels[lf.region_idx])).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(shade_name, " ", format_grouped(sh_val), "%")).text_size(11.5).text_color(p.faint).whitespace_nowrap()),
        );
    }

    // Metric & Shade switcher controls
    let met_bar = kui_ui::div(ui)
        .flex_none()
        .p(3.0)
        .rounded(rad)
        .bg(p.stage)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui).id_u64(m0).role(kgpui::Role.Button).tab_index(0).h(26.0).px_pad(9.0).rounded(max(4.0, rad - 2.0))
                .bg(if tm.metric == 0 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue", "收入")).text_size(12.0).font_medium().text_color(if tm.metric == 0 { p.ink } else { p.secondary }).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui).id_u64(m1).role(kgpui::Role.Button).tab_index(0).h(26.0).px_pad(9.0).rounded(max(4.0, rad - 2.0))
                .bg(if tm.metric == 1 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Customers", "客户数")).text_size(12.0).font_medium().text_color(if tm.metric == 1 { p.ink } else { p.secondary }).whitespace_nowrap()),
        );

    let shd_bar = kui_ui::div(ui)
        .flex_none()
        .p(3.0)
        .rounded(rad)
        .bg(p.stage)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui).id_u64(s0).role(kgpui::Role.Button).tab_index(0).h(26.0).px_pad(9.0).rounded(max(4.0, rad - 2.0))
                .bg(if tm.shade == 0 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Growth", "增长")).text_size(12.0).font_medium().text_color(if tm.shade == 0 { p.ink } else { p.secondary }).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui).id_u64(s1).role(kgpui::Role.Button).tab_index(0).h(26.0).px_pad(9.0).rounded(max(4.0, rad - 2.0))
                .bg(if tm.shade == 1 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Retention", "留存")).text_size(12.0).font_medium().text_color(if tm.shade == 1 { p.ink } else { p.secondary }).whitespace_nowrap()),
        );

    // Breadcrumb trail + current total
    var crumbs = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if tm.center_region < 0 {
        crumbs = crumbs.child(kui_ui::text_el(ui, tm.title).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    } else {
        crumbs = crumbs
            .child(
                kui_ui::div(ui)
                    .id_u64(crumb_root)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(6.0)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, tm.title).text_size(13.0).text_color(p.secondary).whitespace_nowrap()),
            )
            .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint).whitespace_nowrap())
            .child(kui_ui::text_el(ui, region_labels[tm.center_region]).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    }
    let view_total = if tm.center_region < 0 { grand_total } else { reg_totals[tm.center_region] };

    // 5-step color scale footer
    let step_hue = if tm.center_region < 0 { p.ink } else { kui_ui::rgb(BRANCH_HEX[tm.center_region]) };
    var scale_bar = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for st_i in 0..STEPS {
        let op = (14.0 + (st_i as f32) / (STEPS - 1) * 44.0) / 100.0;
        scale_bar = scale_bar.child(kui_ui::div(ui).w(18.0).h(10.0).rounded(3.0).bg(p.panel.blend(step_hue.opacity(op))).flex_none());
    }
    let footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, shade_name).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        .child(kui_ui::text_el(ui, str(format_grouped(shade_lo), "%")).text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap())
        .child(scale_bar)
        .child(kui_ui::text_el(ui, str(format_grouped(shade_hi), "%")).text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .max_w(stage_w + 36.0)
        .p(16.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, tm.title).text_size(15.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::div(ui).flex_row().flex_wrap().gap(6.0).child(met_bar).child(shd_bar)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(crumbs)
                .child(kui_ui::text_el(ui, format_grouped(view_total)).text_size(13.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .child(stage),
        )
        .child(footer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:treemap");
    var tm = new("treemap-demo", kui::tr(ui, "Business by region", "各地区业务"));
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            tm.center_region = (r.int_val & 7) - 1;
            tm.metric = (r.int_val >> 3) & 1;
            tm.shade = (r.int_val >> 4) & 1;
            tm.active_leaf = ((r.int_val >> 5) & 31) - 1;
        }
    }

    let regions: (const u8[:])[4] = [
        kui::tr(ui, "North", "北区"),
        kui::tr(ui, "South", "南区"),
        kui::tr(ui, "West", "西区"),
        kui::tr(ui, "East", "东区"),
    ];
    let sub_labels: (const u8[:])[3] = [
        kui::tr(ui, "Basic", "基础"),
        kui::tr(ui, "Team", "团队"),
        kui::tr(ui, "Enterprise", "企业"),
    ];
    let parts: f32[3] = [0.40, 0.35, 0.25];
    let ret_base: f32[4] = [70.0, 74.0, 89.0, 96.5];

    var leaves: TreeLeaf[>..] = [];
    for r in 0..4 {
        for s in 0..3 {
            let rev = (400.0 - r * 55.0) * parts[s];
            let cust = rev * (1.2 + r * 0.3);
            let growth = 4.0 + r * 3.0 + parts[s] * 6.0;
            let ret = ret_base[r] + parts[s] * 2.0;
            leaves.push(TreeLeaf {
                region_idx: r,
                sub_idx: s,
                label: sub_labels[s],
                revenue: rev,
                customers: cust,
                growth: growth,
                retention: ret,
            });
        }
    }

    let el = render_treemap(tm, ui, regions, leaves);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = ((tm.center_region + 1) & 7)
            | ((tm.metric & 1) << 3)
            | ((tm.shade & 1) << 4)
            | (((tm.active_leaf + 1) & 31) << 5);
    }
    el
}
