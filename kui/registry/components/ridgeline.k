// Ridgeline: overlapping sampled Gaussian KDE distributions with hover inspection and city switcher.
// Source-to-source pure-K translation of upstream `registry/src/components/ridgeline.rs`
// and `apps/story/src/extra_story/charts.rs`.

namespace kui_ridgeline;

import std;
import kgpui;
import kui;

const GRID: i64 = 72;
const ROW_H: f32 = 30.0;
const OVERLAP: f32 = 2.4;
const LIFT: f32 = 6.0;
const AXIS_H: f32 = 28.0;
const TAU_F: f32 = 6.283185307179586;

struct RidgeSeries {
    id: const u8[:],
    label: const u8[:],
    color: kgpui::Hsla,
}

struct Ridgeline {
    id: const u8[:],
    title: const u8[:],
    active: i64,   // -1 = none
    city: i64,     // 0=Zurich, 1=Lisbon, 2=Denver
}

fn new(id: const u8[:], title: const u8[:]) -> Ridgeline {
    Ridgeline {
        id: id,
        title: title,
        active: -1,
        city: 0,
    }
}

fn sort_f32(arr: f32[>..]& ) {
    let n = arr.len;
    var i: i64 = 1;
    while i < n {
        let key = arr[i];
        var j = i - 1;
        while j >= 0 && arr[j] > key {
            arr[j + 1] = arr[j];
            j -= 1;
        }
        arr[j + 1] = key;
        i += 1;
    }
}

fn quantile(sorted: const f32[:], p: f32) -> f32 {
    if sorted.len == 0 { return 0.0; }
    let at = p * (sorted.len - 1);
    let i = max(0, min(sorted.len - 1, floor(at) as i64));
    let j = min(sorted.len - 1, i + 1);
    sorted[i] + (sorted[j] - sorted[i]) * (at - i)
}

fn nice_step(span: f32, count: i64) -> f32 {
    let raw = span / max(1, count);
    if !is_finite(raw) || raw <= 0.0 { return 1.0; }
    let exp_v: f32 = floor(log10(raw));
    let ten: f32 = 10.0;
    let power = pow(ten, exp_v);
    let unit = raw / power;
    let m: f32 = if unit >= 5.0 { 5.0 } else if unit >= 2.0 { 2.0 } else { 1.0 };
    m * power
}

fn silverman(sorted: const f32[:]) -> f32 {
    let n = sorted.len;
    if n < 2 { return 1.0; }
    var sum: f32 = 0.0;
    var i: i64 = 0;
    while i < n {
        sum += sorted[i];
        i += 1;
    }
    let mean = sum / n;
    var var_sum: f32 = 0.0;
    i = 0;
    while i < n {
        let d = sorted[i] - mean;
        var_sum += d * d;
        i += 1;
    }
    let sd = sqrt(var_sum / max(1, n - 1));
    let iqr = (quantile(sorted, 0.75) - quantile(sorted, 0.25)) / 1.34;
    let spread = if iqr > 0.0 { min(sd, iqr) } else { sd };
    let base_s = if spread > 0.0 { spread } else { 1.0 };
    let nf: f32 = n;
    let neg_fifth: f32 = -0.2;
    max(0.000001, 0.9 * base_s * pow(nf, neg_fifth))
}

fn fmt_val(v: f32) -> u8[>..] {
    let rounded = round(v * 10.0) / 10.0;
    let r_int = round(rounded);
    if abs(rounded - r_int) < 0.05 {
        return str(r_int as i64);
    }
    let scaled = round(rounded * 10.0) as i64;
    let sign = if scaled < 0 { "−" } else { "" };
    let mag = abs(scaled);
    str(sign, mag / 10, ".", mag % 10)
}

fn height_at(kde_flat: const f32[:], row_idx: i64, t: f32) -> f32 {
    if t <= 0.0 || t >= 1.0 { return 0.0; }
    let x = t * (GRID - 1);
    let i = max(0, min(GRID - 1, floor(x) as i64));
    let j = min(GRID - 1, i + 1);
    let base = row_idx * GRID;
    kde_flat[base + i] + (kde_flat[base + j] - kde_flat[base + i]) * (x - i)
}

fn render_ridgeline(
    rl: Ridgeline&,
    ui: kui_ui::Ui&,
    series: const RidgeSeries[:],
    samples_flat: const f32[:],
    samples_per: i64,
    city_labels: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(rl.id);
    let graph_id = kui_ui::eid_child(base, "graph");
    let n_series = series.len;

    // Precompute sorted samples, quantiles, bandwidths, shared domain
    var sorted_flat: f32[>..] = [];
    var q1s: f32[>..] = [];
    var meds: f32[>..] = [];
    var q3s: f32[>..] = [];
    var mins: f32[>..] = [];
    var maxs: f32[>..] = [];
    var bws: f32[>..] = [];

    var dom_lo: f32 = 1000000000.0;
    var dom_hi: f32 = -1000000000.0;

    var si: i64 = 0;
    while si < n_series {
        var row_s: f32[>..] = [];
        var k: i64 = 0;
        while k < samples_per {
            row_s.push(samples_flat[si * samples_per + k]);
            k += 1;
        }
        sort_f32(row_s);
        let bw = silverman(row_s);
        bws.push(bw);
        if row_s.len > 0 {
            let room = 2.5 * bw;
            if row_s[0] - room < dom_lo { dom_lo = row_s[0] - room; }
            if row_s[row_s.len - 1] + room > dom_hi { dom_hi = row_s[row_s.len - 1] + room; }
            mins.push(row_s[0]);
            maxs.push(row_s[row_s.len - 1]);
            q1s.push(quantile(row_s, 0.25));
            meds.push(quantile(row_s, 0.50));
            q3s.push(quantile(row_s, 0.75));
        } else {
            mins.push(0.0);
            maxs.push(0.0);
            q1s.push(0.0);
            meds.push(0.0);
            q3s.push(0.0);
        }
        k = 0;
        while k < row_s.len {
            sorted_flat.push(row_s[k]);
            k += 1;
        }
        si += 1;
    }

    if dom_lo >= dom_hi {
        dom_lo = 0.0;
        dom_hi = 1.0;
    } else {
        let step_d = nice_step(dom_hi - dom_lo, 5);
        dom_lo = floor(dom_lo / step_d) * step_d;
        dom_hi = ceil(dom_hi / step_d) * step_d;
    }
    let dom_span = max(0.001, dom_hi - dom_lo);

    // Compute normalized Gaussian KDE curves across all series
    var kde: f32[>..] = [];
    var peak: f32 = 0.000001;
    let sqrt_tau = sqrt(TAU_F);
    si = 0;
    while si < n_series {
        let bw = bws[si];
        let norm = 1.0 / (max(1, samples_per) * bw * sqrt_tau);
        let row_off = si * samples_per;
        var g: i64 = 0;
        while g < GRID {
            let x = dom_lo + dom_span * g / max(1, GRID - 1);
            var acc: f32 = 0.0;
            var k: i64 = 0;
            while k < samples_per {
                let u = (x - sorted_flat[row_off + k]) / bw;
                if u > -5.0 && u < 5.0 {
                    acc += exp(-0.5 * u * u);
                }
                k += 1;
            }
            let val = acc * norm;
            if val > peak { peak = val; }
            kde.push(val);
            g += 1;
        }
        si += 1;
    }
    var ki: i64 = 0;
    while ki < kde.len {
        kde[ki] = kde[ki] / peak;
        ki += 1;
    }

    let top_pad: f32 = ceil((OVERLAP - 1.0) * ROW_H) + LIFT + 8.0;
    let total_h: f32 = top_pad + max(1, n_series) * ROW_H + AXIS_H;

    let grect = ui.bounds_of(graph_id);
    let gw: f32 = if grect.size.width > 10.0 { grect.size.width } else { min(526.0, max(320.0, ui.viewport_w - 88.0)) };
    let gutter: f32 = if gw < 420.0 { 38.0 } else { 52.0 };
    let plot_w: f32 = max(40.0, gw - gutter - 4.0);

    var ptr_x: f32 = -1.0;
    var ptr_y: f32 = -1.0;
    var has_ptr = false;

    if (ui.is_hovered(graph_id) || ui.was_clicked(graph_id)) && grect.size.width > 10.0 && n_series > 0 {
        ptr_x = ui.mouse_pos.x - grect.origin.x;
        ptr_y = ui.mouse_pos.y - grect.origin.y;
        has_ptr = true;
        var best: i64 = -1;
        let t_x = kui_ui::clamp01((ptr_x - gutter) / plot_w);
        si = 0;
        while si < n_series {
            let base_y = top_pad + (si + 1) * ROW_H;
            let curve_top = base_y - height_at(kde, si, t_x) * ROW_H * OVERLAP;
            if ptr_y >= curve_top && ptr_y <= base_y {
                best = si;
            }
            si += 1;
        }
        if best < 0 {
            let band = floor((ptr_y - top_pad) / ROW_H) as i64;
            best = max(0, min(n_series - 1, band));
        }
        rl.active = best;
    } else if !ui.is_hovered(graph_id) {
        rl.active = -1;
    }

    let hue = if n_series > 0 { series[0].color } else { p.bright };
    var tones: kgpui::Hsla[>..] = [];
    si = 0;
    while si < n_series {
        let t = kui_ui::clamp01((meds[si] - dom_lo) / dom_span);
        tones.push(p.panel.blend(hue.opacity(0.38 + t * 0.62)));
        si += 1;
    }

    let step_x = nice_step(dom_span, max(2, floor(plot_w / 72.0) as i64));
    let first_k = ceil(dom_lo / step_x) as i64;
    let last_k = floor(dom_hi / step_x) as i64;
    let lift_h = ROW_H * OVERLAP;

    // Emit vector geometry into local DrawList
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Vertical axis grid lines
    var tk = first_k;
    while tk <= last_k {
        let tv = tk * step_x;
        let tx = gutter + ((tv - dom_lo) / dom_span) * plot_w;
        pb.reset();
        pb.move_to(kgpui::Point { x: tx, y: top_pad - ROW_H * 0.5 });
        pb.line_to(kgpui::Point { x: tx, y: total_h - AXIS_H + 8.0 });
        pb.stroke_into(dl, 1.0, p.line, false);
        tk += 1;
    }

    // Draw non-active ridges top-to-bottom, then active ridge on top
    var pass: i64 = 0;
    while pass < 2 {
        var idx: i64 = 0;
        while idx < n_series {
            let is_act = rl.active == idx;
            if (pass == 0 && !is_act) || (pass == 1 && is_act) {
                let lift_off: f32 = if is_act { LIFT } else { 0.0 };
                let base_y = top_pad + (idx + 1) * ROW_H - lift_off;
                let fade: f32 = if rl.active >= 0 && !is_act { 0.38 } else { 1.0 };
                let tone = tones[idx];
                let fill_str: f32 = if is_act { 0.18 } else { 0.34 };
                let row_off = idx * GRID;

                // Filled density curve
                pb.reset();
                pb.move_to(kgpui::Point { x: gutter, y: base_y });
                var g: i64 = 0;
                while g < GRID {
                    let gx = gutter + plot_w * g / max(1, GRID - 1);
                    let gy = base_y - kde[row_off + g] * lift_h;
                    pb.line_to(kgpui::Point { x: gx, y: gy });
                    g += 1;
                }
                pb.line_to(kgpui::Point { x: gutter + plot_w, y: base_y });
                pb.close();
                pb.fill_into(dl, p.panel.blend(tone.opacity(fill_str)).opacity(fade));

                // Active ridge IQR (Q1..Q3) middle half shading
                let qa = max(0, min(GRID - 1, round(((q1s[idx] - dom_lo) / dom_span) * (GRID - 1)) as i64));
                let qz = max(0, min(GRID - 1, round(((q3s[idx] - dom_lo) / dom_span) * (GRID - 1)) as i64));
                let qm = max(0, min(GRID - 1, round(((meds[idx] - dom_lo) / dom_span) * (GRID - 1)) as i64));
                if is_act && qz > qa {
                    pb.reset();
                    let ax0 = gutter + plot_w * qa / max(1, GRID - 1);
                    pb.move_to(kgpui::Point { x: ax0, y: base_y });
                    var j = qa;
                    while j <= qz {
                        let jx = gutter + plot_w * j / max(1, GRID - 1);
                        let jy = base_y - kde[row_off + j] * lift_h;
                        pb.line_to(kgpui::Point { x: jx, y: jy });
                        j += 1;
                    }
                    let ax1 = gutter + plot_w * qz / max(1, GRID - 1);
                    pb.line_to(kgpui::Point { x: ax1, y: base_y });
                    pb.close();
                    pb.fill_into(dl, tone.opacity(0.48));
                }

                // Median tick
                let mx = gutter + plot_w * qm / max(1, GRID - 1);
                let my = base_y - kde[row_off + qm] * lift_h;
                pb.reset();
                pb.move_to(kgpui::Point { x: mx, y: base_y });
                pb.line_to(kgpui::Point { x: mx, y: my });
                let mcol = if is_act { p.ink } else { p.panel.blend(tone.opacity(0.55)) };
                pb.stroke_into(dl, if is_act { 1.5 } else { 1.0 }, mcol.opacity(fade), false);

                // Top stroke outline
                pb.reset();
                g = 0;
                while g < GRID {
                    let gx = gutter + plot_w * g / max(1, GRID - 1);
                    let gy = base_y - kde[row_off + g] * lift_h;
                    if g == 0 { pb.move_to(kgpui::Point { x: gx, y: gy }); } else { pb.line_to(kgpui::Point { x: gx, y: gy }); }
                    g += 1;
                }
                pb.stroke_into(dl, if is_act { 2.25 } else { 1.5 }, tone.opacity(fade), true);
            }
            idx += 1;
        }
        pass += 1;
    }

    // Crosshair line at hovered pointer
    if rl.active >= 0 && has_ptr && ptr_x >= gutter && ptr_x <= gutter + plot_w {
        pb.reset();
        pb.move_to(kgpui::Point { x: ptr_x, y: top_pad - ROW_H * 0.5 });
        pb.line_to(kgpui::Point { x: ptr_x, y: total_h - AXIS_H });
        pb.stroke_into(dl, 1.0, p.ink.opacity(0.35), false);
    }

    var graph = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Figure)
        .aria_label(str(rl.title, ". ", kui::tr(ui, "Use up and down to inspect distributions", "使用上下方向键查看分布")))
        .tab_index(0)
        .relative()
        .w(gw)
        .h(total_h)
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, gw, total_h, dl.vertices));

    // Month labels in left gutter
    si = 0;
    while si < n_series {
        let is_act = rl.active == si;
        let lift_off: f32 = if is_act { LIFT } else { 0.0 };
        let ly = top_pad + (si + 1) * ROW_H - lift_off - 14.0;
        var lbl = kui_ui::text_el(ui, series[si].label)
            .text_size(12.0)
            .text_color(if is_act { p.ink } else { p.secondary })
            .whitespace_nowrap();
        if is_act {
            lbl = lbl.font_medium();
        }
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(ly)
                .child(lbl),
        );
        si += 1;
    }

    // Bottom X-axis tick labels
    tk = first_k;
    while tk <= last_k {
        let tv = tk * step_x;
        let tx = gutter + ((tv - dom_lo) / dom_span) * plot_w;
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(max(gutter - 8.0, min(max(gutter, gw - 28.0), tx - 12.0)))
                .top(total_h - 16.0)
                .child(kui_ui::text_el(ui, fmt_val(tv)).text_size(11.0).text_color(p.secondary).whitespace_nowrap()),
        );
        tk += 1;
    }

    // Floating tooltip when hovering a ridge
    if rl.active >= 0 && rl.active < n_series {
        let ai = rl.active;
        let read_v = dom_lo + kui_ui::clamp01((ptr_x - gutter) / plot_w) * dom_span;
        var below_cnt: i64 = 0;
        var k: i64 = 0;
        while k < samples_per {
            if sorted_flat[ai * samples_per + k] <= read_v {
                below_cnt += 1;
            }
            k += 1;
        }
        let pct_below = round((below_cnt * 100.0) / max(1, samples_per)) as i64;
        let tip_w: f32 = 176.0;
        let tip_h: f32 = 104.0;
        let tip_l = if ptr_x + 14.0 + tip_w > gw { max(0.0, ptr_x - 14.0 - tip_w) } else { ptr_x + 14.0 };
        let tip_t = if ptr_y < 14.0 + tip_h { ptr_y + 14.0 } else { max(0.0, ptr_y - 14.0 - tip_h) };
        let to_lbl = kui::tr(ui, " to ", " 至 ");

        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_l)
                .top(tip_t)
                .min_w(170.0)
                .px_pad(12.0)
                .py_pad(10.0)
                .flex_col()
                .gap(2.0)
                .rounded(rad)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .child(kui_ui::text_el(ui, series[ai].label).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(kui_ui::text_el(ui, fmt_val(meds[ai])).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Median", "中位数")).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(kui_ui::text_el(ui, str(fmt_val(q1s[ai]), to_lbl, fmt_val(q3s[ai]))).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Middle half", "中间一半")).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(kui_ui::text_el(ui, str(fmt_val(mins[ai]), to_lbl, fmt_val(maxs[ai]))).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Range", "范围")).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                )
                .child(
                    kui_ui::text_el(ui, str(pct_below, "% ", kui::tr(ui, "at or below", "及以下"), " ", fmt_val(read_v)))
                        .text_size(11.0)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );
    }

    // Stepped 5-swatch Median tint scale
    var swatches = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    var sw_i: i64 = 0;
    while sw_i < 5 {
        let t = sw_i * 0.25;
        swatches = swatches.child(
            kui_ui::div(ui)
                .w(18.0)
                .h(10.0)
                .rounded(3.0)
                .bg(p.panel.blend(hue.opacity(0.38 + t * 0.62))),
        );
        sw_i += 1;
    }

    let scale_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_end()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Median", "中位数")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, fmt_val(dom_lo)).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(swatches)
        .child(kui_ui::text_el(ui, fmt_val(dom_hi)).text_size(12.0).text_color(p.faint).whitespace_nowrap());

    // City selector header
    var city_bar = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.0)
        .p(3.0)
        .rounded(rad)
        .bg(p.stage);
    var ci: i64 = 0;
    while ci < city_labels.len {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "city"), ci);
        let sel = rl.city == ci;
        var pill = kui_ui::div(ui)
            .id_u64(cid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .rounded(rad)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer();
        if sel { pill = pill.bg(p.hover); } else { pill = pill.hover_bg(p.hover.opacity(0.6)); }
        pill = pill.child(
            kui_ui::text_el(ui, city_labels[ci])
                .text_size(12.0)
                .font_medium()
                .text_color(if sel { p.ink } else { p.secondary })
                .whitespace_nowrap(),
        );
        city_bar = city_bar.child(pill);
        ci += 1;
    }

    let detail = if rl.active >= 0 && rl.active < n_series {
        let ai = rl.active;
        str(
            series[ai].label,
            "  ·  ",
            kui::tr(ui, "Median", "中位数"),
            " ",
            fmt_val(meds[ai]),
            "  ·  ",
            kui::tr(ui, "Middle half", "中间一半"),
            " ",
            fmt_val(q1s[ai]),
            " / ",
            fmt_val(q3s[ai]),
            "  ·  n=",
            samples_per,
        )
    } else {
        str(kui::tr(ui, "Select a distribution", "选择分布查看"))
    };

    kui_ui::div(ui)
        .relative()
        .w_full()
        .max_w(560.0)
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
                .child(kui_ui::text_el(ui, rl.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(city_bar),
        )
        .child(graph)
        .child(scale_row)
        .child(kui_ui::text_el(ui, detail).text_size(12.0).text_color(p.faint).whitespace_nowrap())
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:ridgeline");
    let base = kui_ui::eid_hash("ridgeline-demo");

    var rl = new("ridgeline-demo", kui::tr(ui, "Daily highs", "每日最高"));
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            rl.city = r.int_val & 3;
            rl.active = ((r.int_val >> 2) & 31) - 1;
        }
    }

    var ci: i64 = 0;
    while ci < 3 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "city"), ci);
        if ui.was_clicked(cid) {
            rl.city = ci;
        }
        ci += 1;
    }

    let city_labels: (const u8[:])[3] = [
        kui::tr(ui, "Zurich", "苏黎世"),
        kui::tr(ui, "Lisbon", "里斯本"),
        kui::tr(ui, "Denver", "丹佛"),
    ];

    let month_labels: (const u8[:])[12] = [
        kui::tr(ui, "Jan", "一月"),
        kui::tr(ui, "Feb", "二月"),
        kui::tr(ui, "Mar", "三月"),
        kui::tr(ui, "Apr", "四月"),
        kui::tr(ui, "May", "五月"),
        kui::tr(ui, "Jun", "六月"),
        kui::tr(ui, "Jul", "七月"),
        kui::tr(ui, "Aug", "八月"),
        kui::tr(ui, "Sep", "九月"),
        kui::tr(ui, "Oct", "十月"),
        kui::tr(ui, "Nov", "十一月"),
        kui::tr(ui, "Dec", "十二月"),
    ];
    let ids: (const u8[:])[12] = ["m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9", "m10", "m11"];
    let hue = kui_ui::rgb(0x609cd8);

    var series: RidgeSeries[>..] = [];
    var samples_flat: f32[>..] = [];
    let per_month: i64 = 32;
    let step = rl.city;

    var mi: i64 = 0;
    while mi < 12 {
        series.push(RidgeSeries { id: ids[mi], label: month_labels[mi], color: hue });
        let season = sin((mi - 1) * TAU_F / 12.0);
        let center: f32 = 13.0 + season * 11.0 + step * 2.0;
        var n: i64 = 0;
        while n < per_month {
            let v: f32 = center + sin((n * 0.81 + mi * 0.4) as f32) * 5.0 + cos((n * 1.31) as f32) * 2.0;
            samples_flat.push(v);
            n += 1;
        }
        mi += 1;
    }

    let el = render_ridgeline(rl, ui, series, samples_flat, per_month, city_labels);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (rl.city & 3) | (((rl.active + 1) & 31) << 2);
    }
    el
}
