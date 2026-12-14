// SplitBar — Part-to-whole segmented bar with hover expansion, cubic leader lines for narrow slices, and toggleable legend.
// Source-to-source pure-K port of KUI registry/src/components/split_bar.rs & extra_story/charts.rs.

namespace kui_split_bar;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

struct SplitSegment {
    id: const u8[:],
    label: const u8[:],
    value: f32,
    color: kgpui::Hsla,
}

struct SplitBar {
    id_str: const u8[:],
    title: const u8[:],
    description: const u8[:] = "",
    unit: const u8[:] = "",
    period: i64 = 0,
    hidden_mask: i64 = 0,
    pinned: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:], desc: const u8[:] = "", unit: const u8[:] = "") -> SplitBar {
    SplitBar {
        id_str: id,
        title: title,
        description: desc,
        unit: unit,
        period: 0,
        hidden_mask: 0,
        pinned: -1,
    }
}

fn format_thousands(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded = round(max(0.0, v)) as i64;
    let digits = str(rounded);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

fn format_pct1(share: f32) -> u8[>..] {
    let d10 = round(max(0.0, share) * 1000.0) as i64;
    str(d10 / 10, ".", d10 % 10, "%")
}

fn render_split_bar(
    sb: SplitBar&,
    ui: kui_ui::Ui&,
    segments: const SplitSegment[:],
    period_labels: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(sb.id_str);
    let bar_id = kui_ui::eid_child(base, "bar");

    for pi in 0..period_labels.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "per"), pi);
        if ui.was_clicked(pid) {
            sb.period = pi;
            sb.pinned = -1;
        }
    }

    let n = segments.len;
    var hover_leg: i64 = -1;
    for i in 0..n {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "seg"), i);
        if ui.is_hovered(lid) && (sb.hidden_mask & (1 << i)) == 0 {
            hover_leg = i;
        }
        if ui.was_clicked(lid) {
            let bit: i64 = 1 << i;
            let is_off = (sb.hidden_mask & bit) != 0;
            if is_off {
                sb.hidden_mask = sb.hidden_mask & (~bit);
            } else {
                var vis_cnt: i64 = 0;
                for j in 0..n {
                    if (sb.hidden_mask & (1 << j)) == 0 { vis_cnt += 1; }
                }
                if vis_cnt > 1 {
                    sb.hidden_mask = sb.hidden_mask | bit;
                    if sb.pinned == i { sb.pinned = -1; }
                }
            }
        }
    }

    // Compute visible total and normalized base shares
    var total: f32 = 0.0;
    for i in 0..n {
        if (sb.hidden_mask & (1 << i)) == 0 {
            total += max(0.0, segments[i].value);
        }
    }
    var shares: f32[>..] = [];
    for i in 0..n {
        if (sb.hidden_mask & (1 << i)) == 0 && total > 0.0 {
            shares.push(max(0.0, segments[i].value) / total);
        } else {
            shares.push(0.0);
        }
    }

    // Hover/click hit test on the 44px bar
    let bar_w: f32 = 620.0;
    let bar_h: f32 = 44.0;
    var hover_bar: i64 = -1;
    let bb = ui.bounds_of(bar_id);
    if bb.size.width > 10.0 && (ui.is_hovered(bar_id) || ui.was_clicked(bar_id)) {
        let lx = ui.mouse_pos.x - bb.origin.x;
        let ly = ui.mouse_pos.y - bb.origin.y;
        if lx >= 0.0 && lx <= bb.size.width && ly >= 0.0 && ly <= bar_h {
            let frac = kui_ui::clamp01(lx / bb.size.width);
            var acc: f32 = 0.0;
            for i in 0..n {
                if shares[i] <= 0.0 { continue; }
                let nxt = acc + shares[i];
                if frac >= acc && frac <= nxt {
                    if ui.was_clicked(bar_id) {
                        sb.pinned = if sb.pinned == i { -1 } else { i };
                    } else {
                        hover_bar = i;
                    }
                    break;
                }
                acc = nxt;
            }
        }
    }
    if sb.pinned >= n || (sb.pinned >= 0 && shares[sb.pinned] <= 0.0) { sb.pinned = -1; }
    let active_idx = if hover_bar >= 0 { hover_bar } else if hover_leg >= 0 { hover_leg } else { sb.pinned };

    // Expanded shares when a segment is active (matches upstream expanded_shares)
    var draw_shares: f32[>..] = [];
    for s in shares { draw_shares.push(s); }
    if active_idx >= 0 && shares[active_idx] > 0.0 && shares[active_idx] < 0.999 {
        let base_s = shares[active_idx];
        let target = min(0.95, max(base_s + 0.045, 0.14));
        let scale = (1.0 - target) / max(0.001, 1.0 - base_s);
        for i in 0..n {
            if i == active_idx { draw_shares[i] = target; }
            else { draw_shares[i] = shares[i] * scale; }
        }
    }

    var lefts: f32[>..] = [];
    var rights: f32[>..] = [];
    var cur_l: f32 = 0.0;
    var first_vis: i64 = -1;
    var last_vis: i64 = -1;
    for i in 0..n {
        let r_end = min(1.0, cur_l + draw_shares[i]);
        lefts.push(cur_l);
        rights.push(r_end);
        if r_end > cur_l + 0.0001 {
            if first_vis < 0 { first_vis = i; }
            last_vis = i;
        }
        cur_l = r_end;
    }

    // Identify narrow segments needing outside leader callouts
    var is_outside: bool[>..] = [];
    var out_indices: i64[>..] = [];
    for i in 0..n {
        let pw = max(0.0, (rights[i] - lefts[i]) * bar_w - 2.0);
        let need_out = shares[i] > 0.0 && pw < 62.0;
        is_outside.push(need_out);
        if need_out { out_indices.push(i); }
    }
    let has_lane = out_indices.len > 0;
    let lane_h: f32 = if has_lane { 38.0 } else { 0.0 };
    let total_h = bar_h + lane_h;

    // Pack outside callout X positions so they never collide
    var out_x: f32[>..] = [];
    let callout_w: f32 = 104.0;
    let callout_gap: f32 = 10.0;
    for oi in 0..out_indices.len {
        let idx = out_indices[oi];
        let ctr = (lefts[idx] + rights[idx]) * 0.5 * bar_w;
        out_x.push(max(0.0, min(bar_w - callout_w, ctr - callout_w * 0.5)));
    }
    for oi in 1..out_x.len {
        let min_x = out_x[oi - 1] + callout_w + callout_gap;
        if out_x[oi] < min_x { out_x[oi] = min_x; }
    }
    if out_x.len > 0 {
        let overflow = (out_x[out_x.len - 1] + callout_w) - bar_w;
        if overflow > 0.0 {
            for oi in 0..out_x.len {
                out_x[oi] = max(0.0, out_x[oi] - overflow);
            }
        }
    }

    // Paint GPU vector bar + 3px color caps + cubic S-curve leaders
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let leader_col = p.ink.opacity(0.22);

    // Muted track behind segments
    pb.reset();
    pb.add_rounded_rect(0.0, 0.0, bar_w, bar_h, 12.0, 12.0);
    pb.fill_into(dl, p.stage);

    for i in 0..n {
        let pw = max(0.0, (rights[i] - lefts[i]) * bar_w - 2.0);
        if pw < 0.5 { continue; }
        let x0 = lefts[i] * bar_w;
        let dim: f32 = if active_idx < 0 || active_idx == i { 1.0 } else { 0.48 };
        let mix_t: f32 = if active_idx == i { 0.62 } else { 0.42 };
        let fill_c = kui_ui::mix_color(p.panel, segments[i].color, mix_t).opacity(dim);
        let rx: f32 = if i == first_vis || i == last_vis { 10.0 } else { 4.0 };
        pb.reset();
        pb.add_rounded_rect(x0, 0.0, pw, bar_h, min(rx, pw * 0.45), 6.0);
        pb.fill_into(dl, fill_c);

        // 3px vibrant edge cap on right boundary
        if i != last_vis && pw > 4.0 {
            pb.reset();
            pb.add_rect(x0 + pw - 3.0, 0.0, 3.0, bar_h);
            pb.fill_into(dl, segments[i].color.opacity(dim));
        }
    }

    // Cubic S-curve leaders for narrow outside labels
    for oi in 0..out_indices.len {
        let idx = out_indices[oi];
        let ctr = (lefts[idx] + rights[idx]) * 0.5 * bar_w;
        let end_x = out_x[oi] + callout_w * 0.5;
        let dim: f32 = if active_idx < 0 || active_idx == idx { 1.0 } else { 0.40 };
        pb.reset();
        pb.move_to(kui_ui::point(ctr, bar_h));
        pb.cubic_to(
            kui_ui::point(ctr, bar_h + 11.0),
            kui_ui::point(end_x, bar_h + 7.0),
            kui_ui::point(end_x, bar_h + 17.0),
        );
        pb.stroke_into(dl, 1.1, leader_col.opacity(dim), false);
    }

    var graph = kui_ui::div(ui)
        .id_u64(bar_id)
        .role(kgpui::Role.Group)
        .aria_label(sb.title)
        .tab_index(0)
        .relative()
        .w(bar_w)
        .h(total_h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, bar_w, total_h, dl.vertices));

    // Inside labels for segments wide enough
    for i in 0..n {
        let pw = max(0.0, (rights[i] - lefts[i]) * bar_w - 2.0);
        if pw < 62.0 || shares[i] <= 0.0 { continue; }
        let x0 = lefts[i] * bar_w;
        let dim: f32 = if active_idx < 0 || active_idx == i { 1.0 } else { 0.48 };
        let show_name = pw >= 134.0;
        var inner = kui_ui::div(ui)
            .absolute()
            .left(x0 + 8.0)
            .top(0.0)
            .w(max(20.0, pw - 16.0))
            .h(bar_h)
            .opacity(dim)
            .overflow_hidden()
            .flex_row()
            .items_center()
            .gap(6.0);
        if show_name {
            inner = inner.child(
                kui_ui::text_el(ui, segments[i].label)
                    .text_size(12.0)
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            );
        }
        inner = inner.child(
            kui_ui::text_el(ui, format_pct1(shares[i]))
                .text_size(12.0)
                .font_medium()
                .font_mono()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
        graph = graph.child(inner);
    }

    // Outside callout labels below narrow segments
    for oi in 0..out_indices.len {
        let idx = out_indices[oi];
        let dim: f32 = if active_idx < 0 || active_idx == idx { 1.0 } else { 0.45 };
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(out_x[oi])
                .top(bar_h + 19.0)
                .w(callout_w)
                .opacity(dim)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(4.0)
                .child(kui_ui::text_el(ui, segments[idx].label).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, format_pct1(shares[idx])).text_size(11.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
        );
    }

    // Readout on header right
    var readout = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0);
    if active_idx >= 0 && active_idx < n {
        let seg = segments[active_idx];
        readout = readout
            .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(seg.color).flex_none())
            .child(kui_ui::text_el(ui, seg.label).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
            .child(kui_ui::text_el(ui, format_pct1(shares[active_idx])).text_size(17.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(format_thousands(seg.value), " ", sb.unit)).text_size(12.5).font_mono().text_color(p.faint).whitespace_nowrap());
    } else {
        readout = readout
            .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "总计")).text_size(13.0).text_color(p.faint).whitespace_nowrap())
            .child(kui_ui::text_el(ui, format_thousands(total)).text_size(17.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, sb.unit).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    // Period segmented control
    var per_bar = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .flex_none()
        .p(3.0)
        .rounded(rad)
        .bg(p.tray)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for pi in 0..period_labels.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "per"), pi);
        let sel = sb.period == pi;
        per_bar = per_bar.child(
            kui_ui::div(ui)
                .id_u64(pid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(max(4.0, rad - 2.0))
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, period_labels[pi])
                        .text_size(12.5)
                        .font_medium()
                        .text_color(if sel { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    // Interactive toggleable legend row
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for i in 0..n {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "seg"), i);
        let off = (sb.hidden_mask & (1 << i)) != 0;
        let is_hi = active_idx == i;
        let sw_col = kui_ui::mix_color(p.panel, segments[i].color, 0.42);
        var sw = kui_ui::div(ui).relative().size(12.0).rounded(3.0).flex_none();
        if off {
            sw = sw.border_1().border_color(leader_col);
        } else {
            sw = sw.bg(sw_col).child(
                kui_ui::div(ui).absolute().right(0.0).top(0.0).bottom(0.0).w(3.0).bg(segments[i].color),
            );
        }
        let val_str: u8[>..] = if off {
            str(kui::tr(ui, "Off", "已隐藏"))
        } else {
            format_pct1(shares[i])
        };
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(30.0)
                .px_pad(9.0)
                .rounded(8.0)
                .bg(if is_hi { p.stage } else { kgpui::transparent_black() })
                .hover_bg(p.stage)
                .opacity(if off { 0.55 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(7.0)
                .cursor_pointer()
                .child(sw)
                .child(kui_ui::text_el(ui, segments[i].label).text_size(13.0).text_color(if off { p.faint } else { p.secondary }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, val_str).text_size(13.0).font_mono().text_color(if off { p.faint } else { p.ink }).whitespace_nowrap()),
        );
    }

    var heading = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, sb.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if sb.description.len > 0 {
        heading = heading.child(kui_ui::text_el(ui, sb.description).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(bar_w + 48.0)
        .p(20.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(per_bar),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_end()
                .justify_between()
                .gap(12.0)
                .child(heading)
                .child(readout),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .child(graph),
        )
        .child(legend)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:split-bar");
    var period: i64 = 0;
    var hidden_mask: i64 = 0;
    var pinned: i64 = -1;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(2, r.int_val & 3));
            hidden_mask = (r.int_val >> 2) & 63;
            pinned = ((r.int_val >> 8) & 15) - 1;
        }
    }

    let v0: f32[6] = [41300.0, 24600.0, 19000.0, 9800.0, 3100.0, 1500.0];
    let v1: f32[6] = [168400.0, 88900.0, 97300.0, 51200.0, 9700.0, 5600.0];
    let v2: f32[6] = [462900.0, 301400.0, 234800.0, 93700.0, 38200.0, 13130.0];
    let ids: (const u8[:])[6] = ["organic", "direct", "paid", "social", "referral", "other"];
    let labels: (const u8[:])[6] = [
        kui::tr(ui, "Organic search", "自然搜索"),
        kui::tr(ui, "Direct", "直接访问"),
        kui::tr(ui, "Paid search", "付费搜索"),
        kui::tr(ui, "Social", "社交"),
        kui::tr(ui, "Referral", "引荐"),
        kui::tr(ui, "Other", "其他"),
    ];
    let hexes: u32[6] = [0x55adff, 0x9c37be, 0xe66e00, 0x00a861, 0x8c8c8c, 0x484848];

    var segs: SplitSegment[>..] = [];
    for i in 0..6 {
        let val = if period == 1 { v1[i] } else if period == 2 { v2[i] } else { v0[i] };
        segs.push(SplitSegment { id: ids[i], label: labels[i], value: val, color: kui_ui::rgb(hexes[i]) });
    }

    let periods: (const u8[:])[3] = [
        kui::tr(ui, "7 days", "7 天"),
        kui::tr(ui, "30 days", "30 天"),
        kui::tr(ui, "90 days", "90 天"),
    ];
    var sb = new(
        "split-bar-demo",
        kui::tr(ui, "Traffic by source", "流量来源"),
        kui::tr(ui, "Sessions on northwind.shop", "northwind.shop 的访问会话"),
        kui::tr(ui, "sessions", "次会话"),
    );
    sb.period = period;
    sb.hidden_mask = hidden_mask;
    sb.pinned = pinned;

    let el = render_split_bar(sb, ui, segs, periods);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (sb.period & 3) | ((sb.hidden_mask & 63) << 2) | (((sb.pinned + 1) & 15) << 8);
    }
    el
}
