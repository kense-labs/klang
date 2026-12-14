// CompactBreakdown — Compact ranked breakdown card with period switcher, spring-morphing bar, and position-trading rows.
// Source-to-source port of upstream KUI registry/src/components/compact_breakdown.rs.

namespace kui_compact_breakdown;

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

struct CompactPeriodOption {
    key: const u8[:],
    label: const u8[:],
    delta_pct: f32,
}

struct CompactPart {
    key: const u8[:],
    label_en: const u8[:],
    label_zh: const u8[:],
    value: f32,
}

struct State {
    id_str: const u8[:],
    period: i64 = 0,        // 0 = 7d, 1 = 30d, 2 = 90d
    selected: i64 = -1,     // -1 = none, 0..4 = canonical channel index
}

fn new(id: const u8[:] = "compact-breakdown") -> State {
    State { id_str: id, period: 0, selected: -1 }
}

fn cb_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn cb_fmt_dollars(val: f32) -> u8[>..] {
    let n = (val + 0.5) as i64;
    if n >= 1000 {
        let hi = n / 1000;
        let lo = n % 1000;
        if lo < 10 {
            str("$", hi, ",00", lo)
        } else if lo < 100 {
            str("$", hi, ",0", lo)
        } else {
            str("$", hi, ",", lo)
        }
    } else {
        str("$", n)
    }
}

fn cb_fmt_pct1(v: f32) -> u8[>..] {
    let av = if v < 0.0 { -v } else { v };
    let t = ((av * 10.0) + 0.5) as i64;
    str(t / 10, ".", t % 10, "%")
}

fn cb_add_capsule(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    rad: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    var r = rad;
    if r > w * 0.45 { r = w * 0.45; }
    if r > h * 0.48 { r = h * 0.48; }
    pb.reset();
    pb.move_to(kui_ui::point(x0 + r, y0));
    pb.line_to(kui_ui::point(x1 - r, y0));
    pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + r));
    pb.line_to(kui_ui::point(x1, y1 - r));
    pb.quad_to(kui_ui::point(x1, y1), kui_ui::point(x1 - r, y1));
    pb.line_to(kui_ui::point(x0 + r, y1));
    pb.quad_to(kui_ui::point(x0, y1), kui_ui::point(x0, y1 - r));
    pb.line_to(kui_ui::point(x0, y0 + r));
    pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + r, y0));
    pb.close();
    pb.fill_into(dl, col);
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    // Period switcher (`7d`, `30d`, `90d`).
    var pi: i64 = 0;
    while pi < 3 {
        let pid = kui_ui::eid_child(base, str("per-", pi));
        if ui.was_clicked(pid) { st.period = pi; }
        pi += 1;
    }

    // Hover & click detection on the 5 canonical channel rows and bar segments.
    // Canonical order: 0=direct, 1=organic, 2=referrals, 3=social, 4=email.
    var hovered_ch: i64 = -1;
    var ci: i64 = 0;
    while ci < 5 {
        let rid = kui_ui::eid_child(base, str("row-", ci));
        let bid = kui_ui::eid_child(base, str("seg-", ci));
        if ui.was_clicked(rid) || ui.was_clicked(bid) {
            if st.selected == ci { st.selected = -1; } else { st.selected = ci; }
        }
        if ui.is_hovered(rid) || ui.is_hovered(bid) {
            hovered_ch = ci;
        }
        ci += 1;
    }
    let focus_ch = if hovered_ch >= 0 { hovered_ch } else { st.selected };

    // Exact 3-period channel revenue datasets from compact_breakdown.rs.
    let periods: CompactPeriodOption[3] = [
        CompactPeriodOption { key: "7d", label: "7d", delta_pct: 8.1 },
        CompactPeriodOption { key: "30d", label: "30d", delta_pct: 12.4 },
        CompactPeriodOption { key: "90d", label: "90d", delta_pct: -2.6 },
    ];
    let ch_en: const u8[:][5] = ["Direct", "Organic search", "Referrals", "Social", "Email"];
    let ch_zh: const u8[:][5] = ["直接访问", "自然搜索", "外部引荐", "社媒引流", "邮件触达"];
    let vals_7d: f32[5]  = [ 16900.0,  21400.0,   6400.0,  8900.0,  4000.0]; // total $57,600  (+8.1%)
    let vals_30d: f32[5] = [ 74200.0,  61800.0,  31500.0, 22400.0, 14900.0]; // total $204,800 (+12.4%)
    let vals_90d: f32[5] = [136000.0, 198000.0, 142500.0, 44300.0, 58200.0]; // total $579,000 (-2.6%)

    var vals: f32[5] = [0.0; 5];
    var total: f32 = 0.0;
    ci = 0;
    while ci < 5 {
        let v = if st.period == 0 { vals_7d[ci] } else if st.period == 1 { vals_30d[ci] } else { vals_90d[ci] };
        vals[ci] = v;
        total += v;
        ci += 1;
    }

    // Compute rank index (0..4, descending by value) so rows smoothly trade vertical slots on period switch!
    var ranks: i64[5] = [0; 5];
    var top_ch: i64 = 0;
    ci = 0;
    while ci < 5 {
        var rk: i64 = 0;
        var cj: i64 = 0;
        while cj < 5 {
            if cj != ci {
                if vals[cj] > vals[ci] || (vals[cj] == vals[ci] && cj < ci) {
                    rk += 1;
                }
            }
            cj += 1;
        }
        ranks[ci] = rk;
        if rk == 0 { top_ch = ci; }
        ci += 1;
    }

    // Progressive blue ramp keyed by canonical channel slot (matching compact_breakdown.rs).
    let ch_colors: kgpui::Hsla[5] = [
        if dark { p.blue } else { kui_ui::rgb(0x0068dc) },
        if dark { p.blue.opacity(0.68) } else { kui_ui::rgb(0x0060e2).opacity(0.62) },
        if dark { p.blue.opacity(0.45) } else { kui_ui::rgb(0x0060e2).opacity(0.40) },
        if dark { p.blue.opacity(0.26) } else { kui_ui::rgb(0x0060e2).opacity(0.22) },
        if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) },
    ];

    // Spring-morph headline value, per-channel bar share, row Y position, and spotlight height/alpha.
    let head_target = if focus_ch >= 0 { vals[focus_ch] } else { total };
    let hsid = kui_ui::eid_child(base, "head-num");
    var anim_head: f32 = head_target;
    {
        let hs .= ui.state_of(hsid);
        if !hs.initialized {
            hs.initialized = true;
            hs.primary_slide = kui_ui::slide_new(head_target);
        }
        hs.primary_slide.set(head_target, ui.reduced_motion);
        let h_v, h_act = hs.primary_slide.value(ui.reduced_motion);
        anim_head = h_v;
        if h_act { ui.needs_redraw = true; }
    }

    let row_h: f32 = 34.0;
    var anim_shares: f32[5] = [0.0; 5];
    var anim_ys: f32[5] = [0.0; 5];
    var anim_alphas: f32[5] = [1.0; 5];
    var anim_hs: f32[5] = [7.0; 5];

    ci = 0;
    while ci < 5 {
        let tgt_share = if total > 0.0 { vals[ci] / total } else { 0.2 };
        let tgt_y = (ranks[ci] as f32) * row_h;
        let is_spot = focus_ch == ci;
        let dimmed = focus_ch >= 0 && !is_spot;
        let tgt_a: f32 = if dimmed { 0.26 } else { 1.0 };
        let tgt_h: f32 = if is_spot { 11.0 } else { 7.0 };

        let sh_id = kui_ui::eid_child(base, str("sh-", ci));
        {
            let sh_s .= ui.state_of(sh_id);
            if !sh_s.initialized {
                sh_s.initialized = true;
                sh_s.primary_slide = kui_ui::slide_new(tgt_share);
                sh_s.secondary_slide = kui_ui::slide_new(tgt_y);
                sh_s.hover_slide = kui_ui::slide_snappy(tgt_a);
                sh_s.press_slide = kui_ui::slide_snappy(tgt_h);
            }
            sh_s.primary_slide.set(tgt_share, ui.reduced_motion);
            sh_s.secondary_slide.set(tgt_y, ui.reduced_motion);
            sh_s.hover_slide.set(tgt_a, ui.reduced_motion);
            sh_s.press_slide.set(tgt_h, ui.reduced_motion);
            let sh_v, sh_act = sh_s.primary_slide.value(ui.reduced_motion);
            let y_v, y_act = sh_s.secondary_slide.value(ui.reduced_motion);
            let a_v, a_act = sh_s.hover_slide.value(ui.reduced_motion);
            let h_v, ht_act = sh_s.press_slide.value(ui.reduced_motion);
            anim_shares[ci] = cb_clamp(sh_v, 0.01, 1.0);
            anim_ys[ci] = y_v;
            anim_alphas[ci] = cb_clamp(a_v, 0.20, 1.0);
            anim_hs[ci] = cb_clamp(h_v, 6.0, 12.0);
            if sh_act || y_act || a_act || ht_act {
                ui.needs_redraw = true;
            }
        }
        ci += 1;
    }

    // Header row: title + `7d | 30d | 90d` period pill switcher.
    var p_strip = kui_ui::div(ui)
        .flex_none().p(2.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    pi = 0;
    while pi < 3 {
        let sel = st.period == pi;
        let pid = kui_ui::eid_child(base, str("per-", pi));
        p_strip = p_strip.child(
            kui_ui::div(ui)
                .id_u64(pid).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                .flex_none().h(22.0).px_pad(8.0).rounded(5.0)
                .bg(if sel { if dark { kui_ui::rgb(0x2c2c31) } else { kui_ui::rgb(0xffffff) } } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, periods[pi].label).text_size(11.5).font_medium().whitespace_nowrap().text_color(if sel { p.ink } else { p.muted }))
        );
        pi += 1;
    }

    let head_row = kui_ui::div(ui)
        .w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue by channel", "各渠道收入构成")).text_size(15.0).font_semibold().whitespace_nowrap().text_color(p.ink))
        .child(p_strip);

    // Big rolling figure + delta pill + caption.
    let big_str = cb_fmt_dollars(anim_head);
    var cap_str: u8[>..] = str(kui::tr(ui, "Total revenue", "总计收入"));
    if focus_ch >= 0 {
        let pct = if total > 0.0 { (vals[focus_ch] / total) * 100.0 } else { 0.0 };
        let cl = if en { ch_en[focus_ch] } else { ch_zh[focus_ch] };
        if st.selected == focus_ch && hovered_ch < 0 {
            let sel_w = kui::tr(ui, "Selected · ", "已选 · ");
            cap_str = str(sel_w, cl, " · ", cb_fmt_pct1(pct));
        } else {
            cap_str = str(cl, " · ", cb_fmt_pct1(pct));
        }
    }

    var fig_top = kui_ui::div(ui)
        .flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, big_str).text_size(24.0).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink));

    if focus_ch < 0 {
        let dp = periods[st.period].delta_pct;
        let is_up = dp >= 0.0;
        let d_bg = if is_up { p.green_soft } else { p.red_soft };
        let d_fg = if is_up { p.green_ink } else { p.red_ink };
        let d_txt: u8[>..] = if is_up {
            str("↑ ", cb_fmt_pct1(dp))
        } else {
            str("↓ ", cb_fmt_pct1(dp))
        };
        fig_top = fig_top.child(
            kui_ui::div(ui).flex_none().h(20.0).px_pad(6.0).rounded(5.0).bg(d_bg)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, d_txt).text_size(11.0).font_semibold().whitespace_nowrap().text_color(d_fg))
        );
    }

    let figure_block = kui_ui::div(ui)
        .w_full().flex_col().gap(2.0)
        .child(fig_top)
        .child(kui_ui::text_el(ui, cap_str).text_size(12.0).whitespace_nowrap().text_color(p.muted));

    // Vector GPU Multi-Segment Proportional Bar (responsive width up to 368px).
    let bar_w: f32 = cb_clamp(ui.viewport_w - 76.0, 260.0, 368.0);
    let bar_h: f32 = 16.0;
    let gap_px: f32 = 2.5;
    let avail_w = bar_w - gap_px * 4.0;
    var share_sum: f32 = 0.0;
    ci = 0;
    while ci < 5 { share_sum += anim_shares[ci]; ci += 1; }
    if share_sum <= 0.001 { share_sum = 1.0; }

    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};
    var seg_x0: f32[5] = [0.0; 5];
    var seg_w: f32[5] = [0.0; 5];
    var cur_x: f32 = 0.0;
    ci = 0;
    while ci < 5 {
        let sw = avail_w * (anim_shares[ci] / share_sum);
        seg_x0[ci] = cur_x;
        seg_w[ci] = sw;
        let sh = anim_hs[ci];
        let y0 = (bar_h - sh) * 0.5;
        cb_add_capsule(pb, dl, cur_x, y0, cur_x + sw, y0 + sh, 3.0, ch_colors[ci].opacity(anim_alphas[ci]));
        cur_x += sw + gap_px;
        ci += 1;
    }

    var bar_box = kui_ui::div(ui)
        .w(bar_w).h(bar_h).relative()
        .child(kui_ui::canvas_el(ui, bar_w, bar_h, dl.vertices));
    ci = 0;
    while ci < 5 {
        let bid = kui_ui::eid_child(base, str("seg-", ci));
        bar_box = bar_box.child(
            kui_ui::div(ui)
                .id_u64(bid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .absolute().left(seg_x0[ci]).top(0.0).w(seg_w[ci]).h(bar_h)
        );
        ci += 1;
    }

    // Ranked Rows Stage (5 * 34px = 170px) where rows glide vertically as ranks swap.
    var rows_stage = kui_ui::div(ui).w_full().h(5.0 * row_h).relative();
    ci = 0;
    while ci < 5 {
        let rid = kui_ui::eid_child(base, str("row-", ci));
        let is_sel = st.selected == ci;
        let is_spot = focus_ch == ci;
        let row_a = cb_clamp(0.42 + 0.58 * anim_alphas[ci], 0.42, 1.0);
        let pct_i = if total > 0.0 { ((vals[ci] / total) * 100.0 + 0.5) as i64 } else { 0 };
        let cl = if en { ch_en[ci] } else { ch_zh[ci] };
        let rk_lbl = str("#", ranks[ci] + 1);

        rows_stage = rows_stage.child(
            kui_ui::div(ui)
                .id_u64(rid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .absolute().left(0.0).right(0.0).top(anim_ys[ci]).h(row_h - 2.0)
                .px_pad(8.0).rounded(6.0)
                .bg(if is_sel { p.blue.opacity(if dark { 0.16 } else { 0.09 }) } else if is_spot { p.hover } else { kgpui::transparent_black() })
                .border_1().border_color(if is_sel { p.blue.opacity(0.35) } else { kgpui::transparent_black() })
                .opacity(row_a)
                .flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0)
                        .child(kui_ui::text_el(ui, rk_lbl).text_size(10.5).font_mono().whitespace_nowrap().text_color(p.muted))
                        .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.5).bg(ch_colors[ci]))
                        .child(kui_ui::text_el(ui, cl).text_size(12.5).font_medium().whitespace_nowrap().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                        .child(kui_ui::text_el(ui, cb_fmt_dollars(vals[ci])).text_size(12.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
                        .child(
                            kui_ui::div(ui).w(34.0).flex_none().flex_row().justify_end()
                                .child(kui_ui::text_el(ui, str(pct_i, "%")).text_size(11.5).font_mono().whitespace_nowrap().text_color(p.muted))
                        )
                )
        );
        ci += 1;
    }

    // Footer tray matching upstream compact_breakdown.rs (`Largest:` / `最大占比:`).
    let f_ch = if st.selected >= 0 { st.selected } else { top_ch };
    let f_pct = if total > 0.0 { (vals[f_ch] / total) * 100.0 } else { 0.0 };
    let f_name = if en { ch_en[f_ch] } else { ch_zh[f_ch] };
    let f_pre = if st.selected >= 0 {
        kui::tr(ui, "Selected: ", "已选中: ")
    } else {
        kui::tr(ui, "Largest: ", "最大占比: ")
    };
    let f_hint = if st.selected >= 0 {
        kui::tr(ui, "Click row to clear", "再次点击取消")
    } else {
        kui::tr(ui, "Click any row to pin", "点击任意行固定查看")
    };
    let footer = kui_ui::div(ui)
        .w_full().pt(9.0).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(ch_colors[f_ch]))
                .child(kui_ui::text_el(ui, str(f_pre, f_name, " (", cb_fmt_pct1(f_pct), ")")).text_size(11.5).font_medium().whitespace_nowrap().text_color(p.ink))
        )
        .child(kui_ui::text_el(ui, f_hint).text_size(10.5).whitespace_nowrap().text_color(p.muted));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(402.0).p(16.0).flex_col().gap(12.0)
        .rounded(10.0).bg(p.card).border_1().border_color(p.line).shadow_sm()
        .child(head_row)
        .child(figure_block)
        .child(bar_box)
        .child(rows_stage)
        .child(footer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:compact-breakdown");
    let sel_id = kui_ui::eid_child(sid, "sel");
    var period_v: i64 = 0;
    {
        period_v = ui.state_of(sid).int_val;
    }
    var sel_v: i64 = -1;
    {
        let rs .= ui.state_of(sel_id);
        if !rs.initialized { rs.initialized = true; rs.int_val = -1; }
        sel_v = rs.int_val;
    }
    var st = State { id_str: "compact-breakdown", period: period_v, selected: sel_v };
    let el = st.render(ui);
    ui.state_of(sid).int_val = st.period;
    ui.state_of(sel_id).int_val = st.selected;
    el
}
