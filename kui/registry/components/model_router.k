// ModelRouter — LLM gateway traffic-splitting diagram with spring-width ribbons, blended cost readout, and deployable fallback policy.
// Direct pure-K port of upstream KUI `registry/src/components/model_router.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("model-router").

namespace kui_model_router;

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

let PI_F: f32 = 3.1415927;
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

struct RouterModel {
    id: u8[..16],
    name: u8[..24],
    provider: u8[..16],
    brand: u8[..16],
    p95_secs: f32,
    cost_per_1k: f32,
}

struct RouterStrategy {
    id: u8[..16],
    label: u8[..16],
    label_zh: u8[..16],
    shares: f32[4],
}

struct RouterFallbackRule {
    enabled: bool,
    from_idx: i64,
    to_idx: i64,
}

struct RouterPolicy {
    strategy_idx: i64,
    fallback: RouterFallbackRule,
}

enum OpenPicker {
    None,
    From,
    To,
}

enum ModelRouterEvent {
    PolicyEdited,
    Reverted,
    Deployed,
}

struct ModelRouter {
    version: i64,
    live_policy: RouterPolicy,
    draft_policy: RouterPolicy,
    open_picker: OpenPicker,
}

fn make_model(id: const u8[:], name: const u8[:], prov: const u8[:], brand: const u8[:], p95: f32, cost: f32) -> RouterModel {
    var b_id: u8[..16] = []; b_id.append(id);
    var b_nm: u8[..24] = []; b_nm.append(name);
    var b_pr: u8[..16] = []; b_pr.append(prov);
    var b_br: u8[..16] = []; b_br.append(brand);
    RouterModel { id: b_id, name: b_nm, provider: b_pr, brand: b_br, p95_secs: p95, cost_per_1k: cost }
}

fn default_models() -> RouterModel[..4] {
    var out: RouterModel[..4] = [];
    out.push(make_model("opus", "Claude Opus 5.5", "Anthropic", "claude", 2.16, 0.0126));
    out.push(make_model("gpt", "GPT-5.5", "OpenAI", "gpt", 1.34, 0.0048));
    out.push(make_model("flash", "Gemini 3 Flash", "Google", "gemini", 0.64, 0.0007));
    out.push(make_model("grok", "Grok 5 Fast", "xAI", "grok", 1.09, 0.0019));
    out
}

fn make_strategy(id: const u8[:], lbl: const u8[:], lbl_zh: const u8[:], s0: f32, s1: f32, s2: f32, s3: f32) -> RouterStrategy {
    var b_id: u8[..16] = []; b_id.append(id);
    var b_lb: u8[..16] = []; b_lb.append(lbl);
    var b_lz: u8[..16] = []; b_lz.append(lbl_zh);
    RouterStrategy { id: b_id, label: b_lb, label_zh: b_lz, shares: [s0, s1, s2, s3] }
}

fn default_strategies() -> RouterStrategy[..3] {
    var out: RouterStrategy[..3] = [];
    out.push(make_strategy("cost", "Cost", "成本优先", 4.0, 18.0, 58.0, 20.0));
    out.push(make_strategy("balanced", "Balanced", "均衡", 16.0, 46.0, 26.0, 12.0));
    out.push(make_strategy("quality", "Quality", "质量优先", 58.0, 28.0, 8.0, 6.0));
    out
}

fn model_route_color(idx: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = idx % 4;
    if m == 0 { return p.red; }
    if m == 1 { return p.amber; }
    if m == 2 { return p.green; }
    p.blue
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving {
        ui.request_animation_frame();
    }
    v
}

fn format_usd4(v: f32) -> u8[..16] {
    let n = (v * 10000.0 + 0.5) as i64;
    let d0 = n / 10000;
    let rem = n % 10000;
    let d1 = rem / 1000;
    let d2 = (rem / 100) % 10;
    let d3 = (rem / 10) % 10;
    let d4 = rem % 10;
    var out: u8[..16] = [];
    format(out, "$", d0, ".", d1, d2, d3, d4);
    out
}

fn format_secs2(v: f32) -> u8[..12] {
    let n = (v * 100.0 + 0.5) as i64;
    let whole = n / 100;
    let rem = n % 100;
    var out: u8[..12] = [];
    if rem < 10 {
        format(out, whole, ".0", rem, " s");
    } else {
        format(out, whole, ".", rem, " s");
    }
    out
}

struct Pt2 {
    x: f32,
    y: f32,
}

fn build_ribbon_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    sp_shares: const f32[:],
    hovered_m: i64,
    flow_w: f32,
    flow_h: f32,
    label_col_w: f32,
    card_bg: kgpui::Hsla,
    elapsed_s: f32,
    rm: bool,
) -> kui_ui::El {
    let row_pitch: f32 = 28.0;
    let end_x: f32 = max(90.0, flow_w - label_col_w - 10.0);
    let start_x: f32 = 8.0;
    let elbow_x: f32 = max(28.0, end_x * 0.27);
    let join_x: f32 = max(elbow_x + 24.0, end_x * 0.56);
    let mid_y: f32 = flow_h * 0.5;
    let top0: f32 = mid_y - (3.0 * row_pitch) * 0.5;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    for i in 0..4 {
        let y1 = top0 + i * row_pitch;
        let share = max(0.0, sp_shares[i]);
        let col = model_route_color(i, p);
        let is_hov = hovered_m == i;
        let fade: f32 = if hovered_m >= 0 && !is_hov { 0.30 } else { 1.0 };
        let hov_f: f32 = if is_hov { 1.0 } else { 0.0 };

        // Sample cubic S-bend route curve
        var pts: Pt2[..32] = [];
        for s in 0..5 {
            let u: f32 = s / 4.0;
            pts.push(Pt2 { x: start_x + (elbow_x - start_x) * u, y: mid_y });
        }
        let span = join_x - elbow_x;
        let c1x = elbow_x + span * 0.55;
        let c2x = elbow_x + span * 0.45;
        for s in 1..17 {
            let t: f32 = s / 16.0;
            let inv = 1.0 - t;
            let bx = inv * inv * inv * elbow_x + 3.0 * inv * inv * t * c1x + 3.0 * inv * t * t * c2x + t * t * t * join_x;
            let by = inv * inv * inv * mid_y + 3.0 * inv * inv * t * mid_y + 3.0 * inv * t * t * y1 + t * t * t * y1;
            pts.push(Pt2 { x: bx, y: by });
        }
        for s in 1..6 {
            let u: f32 = s / 5.0;
            pts.push(Pt2 { x: join_x + (end_x - join_x) * u, y: y1 });
        }

        let band_w = min(16.5, max(2.2, 2.2 + share * 0.21 + 1.2 * hov_f));

        // 1. Soft share-proportional ribbon band
        pb.reset();
        for k in 0..pts.len {
            if k == 0 { pb.move_to(kui_ui::point(pts[k].x, pts[k].y)); } else { pb.line_to(kui_ui::point(pts[k].x, pts[k].y)); }
        }
        pb.stroke_into(dl, band_w, col.opacity((0.16 + 0.08 * hov_f) * fade), false);

        // 2. Crisp centerline
        pb.reset();
        for k in 0..pts.len {
            if k == 0 { pb.move_to(kui_ui::point(pts[k].x, pts[k].y)); } else { pb.line_to(kui_ui::point(pts[k].x, pts[k].y)); }
        }
        pb.stroke_into(dl, 1.3 + 0.5 * hov_f, col.opacity((0.46 + 0.28 * hov_f) * fade), false);

        // 3. Traveling light streaks scaled by share %
        if !rm && share > 1.0 {
            let speed: f32 = 0.55 + (share / 100.0) * 0.65;
            let n_streaks: i64 = if share >= 35.0 { 2 } else { 1 };
            let total_segs: f32 = pts.len - 1;
            for si in 0..n_streaks {
                let raw = elapsed_s * speed + i * 0.23 + si * 0.5;
                let phase = raw - floor(raw);
                let head = phase * total_segs;
                let span_s: f32 = 5.0;
                let env = max(0.0, sin(phase * PI_F));
                for k in 0..(pts.len - 1) {
                    let dist = abs((k + 0.5) - head);
                    if dist <= span_s {
                        let fall = max(0.0, 1.0 - dist / span_s);
                        let a = fall * fall * env * fade;
                        pb.reset();
                        pb.move_to(kui_ui::point(pts[k].x, pts[k].y));
                        pb.line_to(kui_ui::point(pts[k + 1].x, pts[k + 1].y));
                        pb.stroke_into(dl, 2.3, col.opacity(0.88 * a), false);
                    }
                }
            }
        }

        // 4. Solid endpoint dot
        pb.reset();
        pb.add_circle(end_x, y1, 3.5, 12);
        pb.fill_into(dl, col.opacity(fade));
        pb.reset();
        pb.add_circle(end_x, y1, 3.5, 12);
        pb.stroke_into(dl, 1.4, card_bg, true);
    }

    // Gateway origin hollow port on left
    pb.reset();
    pb.add_circle(start_x, mid_y, 4.0, 12);
    pb.fill_into(dl, card_bg);
    pb.reset();
    pb.add_circle(start_x, mid_y, 4.0, 12);
    pb.stroke_into(dl, 1.5, p.muted, true);

    kui_ui::canvas_el(ui, flow_w, flow_h, dl.vertices)
}

fn render_model_router(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_s1 = kui_ui::eid_child(base, "mr-s1");
    let eid_s2 = kui_ui::eid_child(base, "mr-s2");
    let eid_stab_base = kui_ui::eid_child(base, "stab");
    let eid_row_base = kui_ui::eid_child(base, "rrow");
    let eid_flbl_base = kui_ui::eid_child(base, "flbl");
    let eid_pick_from = kui_ui::eid_child(base, "pick-from");
    let eid_pick_to = kui_ui::eid_child(base, "pick-to");
    let eid_opt_base = kui_ui::eid_child(base, "fb-opt");
    let eid_revert = kui_ui::eid_child(base, "revert-btn");
    let eid_deploy = kui_ui::eid_child(base, "deploy-btn");

    let models = default_models();
    let strategies = default_strategies();
    let now_t = kui_ui::now_secs();

    // State 1: int_val = packed (live_strat | draft_strat<<2 | live_from<<4 | live_to<<6 | draft_from<<8 | draft_to<<10 | live_fb<<12 | draft_fb<<13), float_val = version (14), float_val2 = open_picker (0=None,1=From,2=To)
    // State 2: bool_val = show_deployed_toast
    var live_strat: i64 = 1;
    var draft_strat: i64 = 1;
    var live_from: i64 = 0;
    var live_to: i64 = 1;
    var draft_from: i64 = 0;
    var draft_to: i64 = 1;
    var live_fb = true;
    var draft_fb = true;
    var version: i64 = 14;
    var open_picker: i64 = 0;
    var show_toast = false;

    {
        let s1 .= ui.state_of(eid_s1);
        if !s1.initialized {
            s1.initialized = true;
            // Balanced(1), from=0(opus), to=1(gpt), fb=true
            s1.int_val = 1 | (1 << 2) | (0 << 4) | (1 << 6) | (0 << 8) | (1 << 10) | (1 << 12) | (1 << 13);
            s1.float_val = 14.0;
            s1.float_val2 = 0.0;
        }
        let v = s1.int_val;
        live_strat = v & 3;
        draft_strat = (v >> 2) & 3;
        live_from = (v >> 4) & 3;
        live_to = (v >> 6) & 3;
        draft_from = (v >> 8) & 3;
        draft_to = (v >> 10) & 3;
        live_fb = ((v >> 12) & 1) != 0;
        draft_fb = ((v >> 13) & 1) != 0;
        version = s1.float_val as i64;
        open_picker = s1.float_val2 as i64;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        if !s2.initialized {
            s2.initialized = true;
            s2.bool_val = false;
        }
        show_toast = s2.bool_val;
    }

    // Strategy preset clicks
    for si in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(eid_stab_base, si)) {
            draft_strat = si;
            open_picker = 0;
            show_toast = false;
        }
    }

    // Fallback switch
    let fb_sw_el, fb_changed = kui::pro_switch(ui, "mr-fb-sw", draft_fb, "");
    if fb_changed {
        open_picker = 0;
        show_toast = false;
    }

    // Fallback From / To pickers
    if ui.was_clicked(eid_pick_from) {
        open_picker = if open_picker == 1 { 0 } else { 1 };
    }
    if ui.was_clicked(eid_pick_to) {
        open_picker = if open_picker == 2 { 0 } else { 2 };
    }
    if open_picker > 0 {
        for mi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(eid_opt_base, mi)) {
                if open_picker == 1 {
                    if mi == draft_to { draft_to = draft_from; }
                    draft_from = mi;
                } else {
                    if mi == draft_from { draft_from = draft_to; }
                    draft_to = mi;
                }
                open_picker = 0;
                show_toast = false;
            }
        }
    }

    let pre_dirty = draft_strat != live_strat || draft_from != live_from || draft_to != live_to || draft_fb != live_fb;
    if ui.was_clicked(eid_revert) && pre_dirty {
        draft_strat = live_strat;
        draft_from = live_from;
        draft_to = live_to;
        draft_fb = live_fb;
        open_picker = 0;
        show_toast = false;
    }
    if ui.was_clicked(eid_deploy) && pre_dirty {
        version += 1;
        live_strat = draft_strat;
        live_from = draft_from;
        live_to = draft_to;
        live_fb = draft_fb;
        open_picker = 0;
        show_toast = true;
    }

    // Persist state
    {
        let s1 .= ui.state_of(eid_s1);
        let lfb: i64 = if live_fb { 1 } else { 0 };
        let dfb: i64 = if draft_fb { 1 } else { 0 };
        s1.int_val = (live_strat & 3) | ((draft_strat & 3) << 2) | ((live_from & 3) << 4) | ((live_to & 3) << 6) | ((draft_from & 3) << 8) | ((draft_to & 3) << 10) | (lfb << 12) | (dfb << 13);
        s1.float_val = version;
        s1.float_val2 = open_picker;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        s2.bool_val = show_toast;
    }

    if !rm {
        ui.request_animation_frame();
    }

    let dirty = draft_strat != live_strat || draft_from != live_from || draft_to != live_to || draft_fb != live_fb;
    let draft_shares = strategies[draft_strat].shares;
    let live_shares = strategies[live_strat].shares;

    var draft_cost: f32 = 0.0;
    var live_cost: f32 = 0.0;
    for i in 0..4 {
        draft_cost += models[i].cost_per_1k * (draft_shares[i] / 100.0);
        live_cost += models[i].cost_per_1k * (live_shares[i] / 100.0);
    }
    let pct_delta: f32 = if live_cost > 0.000001 { ((draft_cost - live_cost) / live_cost) * 100.0 } else { 0.0 };

    // Spring-smoothed ribbon shares + blended cost
    var sp_shares: f32[4] = [0.0, 0.0, 0.0, 0.0];
    for i in 0..4 {
        sp_shares[i] = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base, "band-sp"), i), draft_shares[i], 0.36, rm);
    }
    let anim_cost = spring_val(ui, kui_ui::eid_child(base, "cost-sp"), draft_cost, 0.30, rm);

    // Check hovered model row or ribbon label
    var hovered_m: i64 = -1;
    for i in 0..4 {
        if ui.is_hovered(kui_ui::eid_index(eid_row_base, i)) || ui.is_hovered(kui_ui::eid_index(eid_flbl_base, i)) {
            hovered_m = i;
            break;
        }
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.03) };
    let strat_pill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { card_bg };

    // 1. Header Row
    let head_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Model router", "模型流量路由器")).text_size(13.0).font_medium().text_color(p.strong).truncate())
        .child(
            kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(6.0).bg(fill_bg).border_1().border_color(p.line).flex_none().flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.green))
                .child(kui_ui::text_el(ui, "chat-prod").text_size(11.5).font_mono().text_color(p.ink).whitespace_nowrap())
        );

    // 2. Blended Cost + Strategy Preset Tabs
    var delta_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0);
    if abs(pct_delta) < 0.5 {
        delta_el = delta_el
            .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Live policy", "当前线上策略")).text_size(11.5).text_color(p.muted).whitespace_nowrap());
    } else {
        let cheaper = pct_delta < 0.0;
        let abs_p = (abs(pct_delta) + 0.5) as i64;
        var dbuf: u8[..24] = [];
        format(dbuf, if pct_delta > 0.0 { "+" } else { "-" }, abs_p, kui::tr(ui, "% vs live", "% 对比线上"));
        delta_el = delta_el.child(
            kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(5.0).bg(if cheaper { p.green_soft } else { p.red_soft }).flex_row().items_center()
                .child(kui_ui::text_el(ui, dbuf).text_size(11.0).font_medium().text_color(if cheaper { p.green_ink } else { p.red_ink }).whitespace_nowrap())
        );
    }

    let cost_block = kui_ui::div(ui).flex_col().gap(2.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Blended cost", "混合推理成本")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(delta_el)
        )
        .child(
            kui_ui::div(ui).flex_row().items_end().gap(5.0)
                .child(kui_ui::text_el(ui, format_usd4(anim_cost)).text_size(20.0).font_semibold().font_mono().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "/ 1K tokens", "/ 千 Token")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );

    var strat_tabs = kui_ui::div(ui)
        .p(2.5)
        .rounded(8.0)
        .bg(fill_bg)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0);
    for si in 0..3 {
        let active = draft_strat == si;
        let slbl: const u8[:] = if ui.chinese { strategies[si].label_zh } else { strategies[si].label };
        strat_tabs = strat_tabs.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(eid_stab_base, si)).cursor_pointer()
                .h(25.0).px_pad(9.0).rounded(6.0)
                .bg(if active { strat_pill_bg } else { kgpui::transparent_black() })
                .when(active) { it.border_1().border_color(p.line) }
                .flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, slbl).text_size(12.0).font_medium().text_color(if active { p.strong } else { p.text }).whitespace_nowrap())
        );
    }

    let summary_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .justify_between()
        .gap(10.0)
        .child(cost_block)
        .child(strat_tabs);

    // 3. Gateway Traffic-Splitting Ribbon Diagram
    let flow_w: f32 = 468.0;
    let flow_h: f32 = 128.0;
    let label_col_w: f32 = 148.0;
    let row_pitch: f32 = 28.0;
    let top0_lbl: f32 = flow_h * 0.5 - (3.0 * row_pitch) * 0.5;

    var flow_stage = kui_ui::div(ui)
        .relative()
        .w(flow_w)
        .h(flow_h)
        .child(
            kui_ui::div(ui).absolute().inset_0()
                .child(build_ribbon_canvas(ui, p, sp_shares, hovered_m, flow_w, flow_h, label_col_w, card_bg, now_t as f32, rm))
        );

    for i in 0..4 {
        let y1 = top0_lbl + i * row_pitch;
        let op: f32 = if hovered_m >= 0 && hovered_m != i { 0.34 } else { 1.0 };
        flow_stage = flow_stage.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(eid_flbl_base, i))
                .absolute()
                .right(0.0)
                .top(y1 - 10.0)
                .w(label_col_w)
                .h(20.0)
                .opacity(op)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_app_tile(ui, models[i].brand, 16.0))
                .child(kui_ui::text_el(ui, models[i].name).text_size(12.0).text_color(p.ink).truncate())
        );
    }

    // 4. Routes Table
    var routes_table = kui_ui::div(ui).w_full().flex_col()
        .child(
            kui_ui::div(ui).w_full().h(26.0).border_b_1().border_color(p.line).flex_row().items_center()
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, "Routes", "路由分布")).text_size(12.5).font_medium().text_color(p.strong)))
                .child(kui_ui::div(ui).w(82.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "Share", "流量占比")).text_size(11.0).text_color(p.muted)))
                .child(kui_ui::div(ui).w(54.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, "p95").text_size(11.0).text_color(p.muted)))
                .child(kui_ui::div(ui).w(66.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, "$ / 1K").text_size(11.0).text_color(p.muted)))
        );

    for i in 0..4 {
        let m = models[i];
        let pct = sp_shares[i];
        let pct_i = (pct + 0.5) as i64;
        var pct_s: u8[..8] = [];
        format(pct_s, pct_i, "%");
        let col = model_route_color(i, p);
        let is_hov = hovered_m == i;
        let op: f32 = if hovered_m >= 0 && !is_hov { 0.36 } else { 1.0 };

        routes_table = routes_table.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(eid_row_base, i))
                .w_full()
                .h(29.0)
                .px_pad(4.0)
                .rounded(6.0)
                .bg(if is_hov { fill_bg } else { kgpui::transparent_black() })
                .opacity(op)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).size(7.0).rounded_full().bg(col).flex_none())
                        .child(kui::pro_app_tile(ui, m.brand, 16.0))
                        .child(kui_ui::text_el(ui, m.name).text_size(12.0).text_color(p.ink).truncate())
                )
                .child(
                    kui_ui::div(ui).w(82.0).flex_none().flex_row().items_center().justify_end().gap(6.0)
                        .child(kui_ui::div(ui).w(28.0).child(kui::pro_spring_bar(ui, pct / 100.0, col, 4.0)))
                        .child(kui_ui::div(ui).w(32.0).flex_row().justify_end().child(kui_ui::text_el(ui, pct_s).text_size(11.5).font_mono().text_color(p.ink)))
                )
                .child(kui_ui::div(ui).w(54.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, format_secs2(m.p95_secs)).text_size(11.5).font_mono().text_color(p.ink)))
                .child(kui_ui::div(ui).w(66.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, format_usd4(m.cost_per_1k)).text_size(11.5).font_mono().text_color(p.ink)))
        );
    }

    // 5. Fallback Rule Bar + Inline Model Picker
    let from_m = models[draft_from];
    let to_m = models[draft_to];

    let pick_from_btn = kui_ui::div(ui)
        .id_u64(eid_pick_from).cursor_pointer().h(25.0).px_pad(7.0).rounded(6.5)
        .bg(card_bg).hover_bg(p.hover).border_1().border_color(if open_picker == 1 { p.focus } else { p.line_strong })
        .flex_none().flex_row().items_center().gap(5.0)
        .child(kui::pro_app_tile(ui, from_m.brand, 15.0))
        .child(kui_ui::text_el(ui, from_m.name).text_size(11.5).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.5, p.muted));

    let pick_to_btn = kui_ui::div(ui)
        .id_u64(eid_pick_to).cursor_pointer().h(25.0).px_pad(7.0).rounded(6.5)
        .bg(card_bg).hover_bg(p.hover).border_1().border_color(if open_picker == 2 { p.focus } else { p.line_strong })
        .flex_none().flex_row().items_center().gap(5.0)
        .child(kui::pro_app_tile(ui, to_m.brand, 15.0))
        .child(kui_ui::text_el(ui, to_m.name).text_size(11.5).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.5, p.muted));

    var fallback_box = kui_ui::div(ui)
        .w_full()
        .px_pad(10.0)
        .py_pad(7.0)
        .rounded(9.0)
        .bg(fill_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
                        .child(fb_sw_el)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Fallback", "自动回退")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).opacity(if draft_fb { 1.0 } else { 0.42 }).flex_none().flex_row().items_center().gap(5.0)
                        .child(pick_from_btn)
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.0, p.muted))
                        .child(pick_to_btn)
                )
        );

    if open_picker > 0 {
        let cur_m = if open_picker == 1 { draft_from } else { draft_to };
        var opts_row = kui_ui::div(ui).w_full().pt(5.0).border_t_1().border_color(p.line).flex_row().flex_wrap().gap(5.0);
        for mi in 0..4 {
            let sel = mi == cur_m;
            opts_row = opts_row.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(eid_opt_base, mi)).cursor_pointer()
                    .h(25.0).px_pad(7.0).rounded(6.0)
                    .bg(if sel { p.select } else { card_bg }).hover_bg(p.hover)
                    .border_1().border_color(if sel { p.focus } else { p.line })
                    .flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_app_tile(ui, models[mi].brand, 14.0))
                    .child(kui_ui::text_el(ui, models[mi].name).text_size(11.0).text_color(p.ink).whitespace_nowrap())
                    .when(sel) { it.child(kui::pro_svg(ui, SVG_CHECK, 10.5, 16.0, p.ink)) }
            );
        }
        fallback_box = fallback_box.child(opts_row);
    }

    // 6. Footer Status + Revert / Deploy Policy
    var foot_txt: u8[..64] = [];
    if dirty {
        if ui.chinese {
            format(foot_txt, "有未发布更改 · 对比 v", version);
        } else {
            format(foot_txt, "Unsaved changes · Policy v", version);
        }
    } else if ui.chinese {
        format(foot_txt, "策略 v", version, " · 已在 chat-prod 生效");
    } else {
        format(foot_txt, "Policy v", version, " · Live on chat-prod");
    }

    var foot_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if dirty {
        foot_right = foot_right
            .child(
                kui_ui::div(ui).id_u64(eid_revert).cursor_pointer().h(26.0).px_pad(8.0).rounded(6.5).hover_bg(p.hover)
                    .flex_none().flex_row().items_center().gap(4.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.5, p.text))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Revert", "还原")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(eid_deploy).cursor_pointer().h(26.0).px_pad(10.0).rounded(6.5)
                    .bg(p.primary).hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                    .flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.on_primary))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Deploy policy", "发布策略")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
            );
    } else {
        foot_right = foot_right.child(
            kui_ui::div(ui).h(26.0).px_pad(10.0).rounded(6.5).bg(fill_bg).border_1().border_color(p.line).opacity(0.55)
                .flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Deploy policy", "发布策略")).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }

    let footer = kui_ui::div(ui)
        .w_full()
        .pt(2.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(if dirty { p.amber } else { p.green }).flex_none())
                .child(kui_ui::text_el(ui, foot_txt).text_size(11.5).text_color(p.muted).truncate())
        )
        .child(foot_right);

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(504.0)
        .p(16.0)
        .rounded(14.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(11.0)
        .child(head_row)
        .child(summary_row)
        .child(flow_stage)
        .child(routes_table)
        .child(fallback_box)
        .child(footer);

    if show_toast {
        var tmsg: u8[..64] = [];
        if ui.chinese {
            format(tmsg, "已发布策略 v", version, " 至 chat-prod");
        } else {
            format(tmsg, "Deployed Policy v", version, " to chat-prod");
        }
        card = card.child(kui::pro_toast_banner(ui, tmsg, p.green));
    }

    kui_ui::div(ui)
        .w_full()
        .max_h(488.0)
        .overflow_y_scroll()
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_model_router(ui, "story-model-router")
}
