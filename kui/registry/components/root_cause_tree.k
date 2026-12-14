// RootCauseTree — Fault-tree diagnostic explorer stepping through hypotheses, ruling branches out
// onto dashed rails, lighting the confirmed OR/AND causal chain with animated upward pulses,
// and exposing Diff/Log evidence and Fix it / Retry from here remediation actions.
// Source-level 1:1 port of KUI registry/src/components/root_cause_tree.rs.

namespace kui_root_cause_tree;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let FAULT_TREE_MARK_SVG: const u8[:] = "<path d=\"M12 7.8v3.4M6 15.8v-2.9h12v2.9\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" opacity=\"0.5\"/><rect x=\"8.1\" y=\"2.4\" width=\"7.8\" height=\"5.4\" rx=\"1.8\" fill=\"currentColor\"/><circle cx=\"6\" cy=\"18.6\" r=\"2.8\" fill=\"currentColor\"/><circle cx=\"18\" cy=\"18.6\" r=\"2.8\" fill=\"currentColor\"/>";
let FILE_CHIP_SVG: const u8[:] = "<path d=\"M4.8 3.8c0-1.1.9-2 2-2h6.8l5.6 5.6v12.8c0 1.1-.9 2-2 2H6.8c-1.1 0-2-.9-2-2Z\" fill=\"currentColor\" opacity=\"0.45\"/><path d=\"M13.6 1.8v3.8c0 1 .8 1.8 1.8 1.8h3.8Z\" fill=\"currentColor\"/>";
let HOLLOW_RING_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"7\" stroke=\"currentColor\" stroke-width=\"2.4\"/>";
let RULED_OUT_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8\" stroke=\"currentColor\" stroke-width=\"2\"/><path d=\"M8.5 12h7\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\"/>";

let STAGE_W: f32 = 696.0;
let CARD_H: f32 = 82.0;
let LEVEL_GAP: f32 = 44.0;
let STAGE_H: f32 = 334.0;
let TAU: f32 = 6.28318530718;

enum CauseStatus {
    Open,
    Checking,
    RuledOut,
    Confirmed,
}

struct NodeInfo {
    id: const u8[:],
    title: const u8[:],
    title_zh: const u8[:],
    icon: kui::ProIcon,
    file_base: const u8[:],
    extra_files: i64,
    full_file: const u8[:],
    verdict: const u8[:],
    ev_kind: const u8[:],
    ev_src: const u8[:],
    ev_l0: const u8[:],
    ev_l1: const u8[:],
    ev_l2: const u8[:],
    is_leaf: bool,
    x: f32,
    y: f32,
    w: f32,
}

fn default_nodes() -> NodeInfo[..6] {
    // 4 leaves across 696px: hyp_w = 162, gap = 12, total = 684 -> start_x = 6.0
    // Leaf centers: slot0 = 87, slot1 = 261, slot2 = 435, slot3 = 609
    // coupon (children 0,1): cx = 174 -> x = 93
    // stripe-err (slot 2): cx = 435 -> x = 354
    // stale-fix (slot 3): cx = 609 -> x = 528
    // failure (children coupon=174, stale-fix=609): cx = 391.5 -> w = 212 -> x = 285.5
    let y0: f32 = 0.0;
    let y1: f32 = CARD_H + LEVEL_GAP;
    let y2: f32 = 2.0 * (CARD_H + LEVEL_GAP);

    var n: NodeInfo[..6] = [];
    // 0: failure (root)
    n.push(NodeInfo {
        id: "failure", title: "Checkout tests failing", title_zh: "结账测试套件失败",
        icon: kui::ProIcon.Terminal, file_base: "checkout.test.ts", extra_files: 0, full_file: "tests/checkout.test.ts",
        verdict: "4 percentage-coupon assertions failed because discounted totals were serialized as cents and overwritten by cart recomputation.",
        ev_kind: "LOG", ev_src: "tests/checkout.test.ts:84",
        ev_l0: "FAIL tests/checkout.test.ts > applies 20% annual promo code",
        ev_l1: "Expected: 7680",
        ev_l2: "Received: 9600",
        is_leaf: false, x: 285.0, y: y0, w: 212.0,
    });
    // 1: coupon (AND gate parent of 4 & 5)
    n.push(NodeInfo {
        id: "coupon", title: "Coupon ignored", title_zh: "优惠券未生效",
        icon: kui::ProIcon.CreditCard, file_base: "coupon.ts", extra_files: 1, full_file: "src/checkout/coupon.ts",
        verdict: "Both defects combined: coupon percent was mapped to amount_off AND cart recomputation discarded the discount.",
        ev_kind: "", ev_src: "", ev_l0: "", ev_l1: "", ev_l2: "",
        is_leaf: false, x: 93.0, y: y1, w: 162.0,
    });
    // 2: stripe-err (leaf)
    n.push(NodeInfo {
        id: "stripe-err", title: "Stripe errors", title_zh: "Stripe 接口报错",
        icon: kui::ProIcon.CreditCard, file_base: "stripe.log", extra_files: 0, full_file: "logs/stripe.log",
        verdict: "Every Stripe test-mode call returned 200 OK in under 190ms.",
        ev_kind: "LOG", ev_src: "logs/stripe.log",
        ev_l0: "POST /v1/checkout/sessions -> 200 OK (164ms)",
        ev_l1: "POST /v1/coupons -> 200 OK (118ms)",
        ev_l2: "",
        is_leaf: true, x: 354.0, y: y1, w: 162.0,
    });
    // 3: stale-fix (leaf)
    n.push(NodeInfo {
        id: "stale-fix", title: "Stale fixtures", title_zh: "测试夹具过期",
        icon: kui::ProIcon.GitBranch, file_base: "prices.json", extra_files: 0, full_file: "tests/fixtures/prices.json",
        verdict: "Fixture SHA matches staging price catalog; no schema drift.",
        ev_kind: "TOOL CALL", ev_src: "tests/fixtures/prices.json",
        ev_l0: "$ git diff HEAD~3 -- tests/fixtures/prices.json",
        ev_l1: "(0 lines changed)",
        ev_l2: "",
        is_leaf: true, x: 528.0, y: y1, w: 162.0,
    });
    // 4: sent-amount (leaf under coupon)
    n.push(NodeInfo {
        id: "sent-amount", title: "Sent as amount", title_zh: "折扣误传为固定金额",
        icon: kui::ProIcon.Code, file_base: "coupon.ts", extra_files: 0, full_file: "src/checkout/coupon.ts",
        verdict: "20% promo code was passed as amount_off: 20 instead of percent_off: 20.",
        ev_kind: "DIFF", ev_src: "src/checkout/coupon.ts:42",
        ev_l0: "- return { amount_off: promo.rate, currency: \"usd\" };",
        ev_l1: "+ return promo.kind === \"percent\"",
        ev_l2: "+   ? { percent_off: promo.rate } : { amount_off: promo.rate };",
        is_leaf: true, x: 6.0, y: y2, w: 162.0,
    });
    // 5: cart-drops (leaf under coupon)
    n.push(NodeInfo {
        id: "cart-drops", title: "Cart drops it", title_zh: "重算总价覆盖折扣",
        icon: kui::ProIcon.Database, file_base: "total.ts", extra_files: 1, full_file: "src/cart/total.ts",
        verdict: "recomputeTotal() ran after applyCoupon() and reset state.payable back to raw subtotal.",
        ev_kind: "DIFF", ev_src: "src/cart/total.ts:19",
        ev_l0: "- state.payable = sumLineItems(state.items);",
        ev_l1: "+ state.payable = applyActiveCoupon(sumLineItems(state.items), state.coupon);",
        ev_l2: "",
        is_leaf: true, x: 180.0, y: y2, w: 162.0,
    });
    n
}

fn draw_ortho_link(
    dl: kui_ui::DrawList&,
    px0: f32,
    py0: f32,
    px1: f32,
    py1: f32,
    dashed: bool,
    causal: bool,
    col: kgpui::Hsla,
    pulse_col: kgpui::Hsla,
    pulse_t: f32,
    show_pulse: bool,
) {
    let ym = (py0 + py1) * 0.5;
    if dashed {
        // Dashed vertical down -> horizontal -> vertical down
        var y = py0;
        while y < ym {
            let ey = if y + 2.8 < ym { y + 2.8 } else { ym };
            var s = kui_ui::PathBuilder { .. };
            s.move_to(kui_ui::point(px0, y));
            s.line_to(kui_ui::point(px0, ey));
            s.stroke_into(dl, 1.5, col, false);
            y += 6.5;
        }
        let xl = if px0 < px1 { px0 } else { px1 };
        let xr = if px0 > px1 { px0 } else { px1 };
        var x = xl;
        while x < xr {
            let ex = if x + 2.8 < xr { x + 2.8 } else { xr };
            var s = kui_ui::PathBuilder { .. };
            s.move_to(kui_ui::point(x, ym));
            s.line_to(kui_ui::point(ex, ym));
            s.stroke_into(dl, 1.5, col, false);
            x += 6.5;
        }
        y = ym;
        while y < py1 {
            let ey = if y + 2.8 < py1 { y + 2.8 } else { py1 };
            var s = kui_ui::PathBuilder { .. };
            s.move_to(kui_ui::point(px1, y));
            s.line_to(kui_ui::point(px1, ey));
            s.stroke_into(dl, 1.5, col, false);
            y += 6.5;
        }
        return;
    }

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(px0, py0));
    pb.line_to(kui_ui::point(px0, ym));
    pb.line_to(kui_ui::point(px1, ym));
    pb.line_to(kui_ui::point(px1, py1));
    pb.stroke_into(dl, if causal { 2.0 } else { 1.5 }, col, false);

    if causal && show_pulse {
        // Upward causal pulse from child (px1,py1) -> (px1,ym) -> (px0,ym) -> parent (px0,py0)
        var d0 = py1 - ym; if d0 < 0.0 { d0 = -d0; }
        var d1 = px0 - px1; if d1 < 0.0 { d1 = -d1; }
        var d2 = ym - py0; if d2 < 0.0 { d2 = -d2; }
        let tot = d0 + d1 + d2;
        if tot > 1.0 {
            let dist = pulse_t * tot;
            var cx = px1;
            var cy = py1;
            if dist <= d0 {
                cx = px1;
                cy = py1 - dist;
            } else if dist <= d0 + d1 {
                let f = if d1 > 0.1 { (dist - d0) / d1 } else { 0.0 };
                cx = px1 + (px0 - px1) * f;
                cy = ym;
            } else {
                cx = px0;
                cy = ym - (dist - d0 - d1);
            }
            var pd = kui_ui::PathBuilder { .. };
            pd.add_circle(cx, cy, 3.0, 12);
            pd.fill_into(dl, pulse_col);
        }
    }
}

fn spinning_dot_el(ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla, angle: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let c = side * 0.5;
    let r = c - 1.2;
    var trk = kui_ui::PathBuilder { .. };
    trk.add_circle(c, c, r, 16);
    trk.stroke_into(dl, 1.5, color.opacity(0.25), true);
    var arc = kui_ui::PathBuilder { .. };
    arc.add_arc(c, c, r, angle, angle + 1.57, 8);
    arc.stroke_into(dl, 1.5, color, false);
    kui_ui::canvas_el(ui, side, side, dl.vertices).flex_none()
}

fn render_root_cause_tree(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let nodes = default_nodes();

    // State layout:
    // st.int_val = demo_step (0..4)
    // st.float_val as i64 = selected_idx (-1 = follow active)
    // st.float_val2 as i64 = toast_kind (0=none, 1=fix, 2=retry)
    // st.bool_val = auto_live
    // st.clock.start_secs = step_started
    // st.clock2.start_secs = toast_at
    var demo_step: i64 = 4;
    var selected_idx: i64 = -1;
    var toast_kind: i64 = 0;
    var auto_live = true;
    var step_started: f64 = now_t;
    var toast_at: f64 = 0.0;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 4; // Start at confirmed step 4 so full causal chain is immediately visible, then auto-cycles!
            st.float_val = -1.0;
            st.float_val2 = 0.0;
            st.bool_val = true;
            st.clock.start_secs = now_t;
            st.clock2.start_secs = 0.0;
        }
        demo_step = st.int_val;
        selected_idx = st.float_val as i64;
        toast_kind = st.float_val2 as i64;
        auto_live = st.bool_val;
        step_started = st.clock.start_secs;
        toast_at = st.clock2.start_secs;
    }

    // Handle clicks
    for i in 0..6 {
        let neid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rcnode"), i);
        if ui.was_clicked(neid) {
            selected_idx = if selected_idx == i { -1 } else { i };
        }
    }
    let step_eid = kui_ui::eid_child(base_eid, "rc-step");
    let live_eid = kui_ui::eid_child(base_eid, "rc-live");
    let fix_eid = kui_ui::eid_child(base_eid, "rc-fix");
    let retry_eid = kui_ui::eid_child(base_eid, "rc-retry");

    if ui.was_clicked(step_eid) {
        auto_live = false;
        selected_idx = -1;
        demo_step = (demo_step + 1) % 5;
        step_started = now_t;
    }
    if ui.was_clicked(live_eid) {
        auto_live = !auto_live;
        selected_idx = -1;
        step_started = now_t;
    }
    if ui.was_clicked(fix_eid) { toast_kind = 1; toast_at = now_t; }
    if ui.was_clicked(retry_eid) { toast_kind = 2; toast_at = now_t; }

    // Auto advance
    if auto_live && !rm && selected_idx < 0 {
        let hold: f64 = if demo_step == 4 { 4.2 } else { 2.1 };
        if now_t - step_started >= hold {
            demo_step = (demo_step + 1) % 5;
            step_started = now_t;
        }
        ui.request_animation_frame();
    }
    if toast_kind != 0 && (now_t - toast_at) > 3.2 {
        toast_kind = 0;
    } else if toast_kind != 0 && !rm {
        ui.request_animation_frame();
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = demo_step;
        st.float_val = selected_idx;
        st.float_val2 = toast_kind;
        st.bool_val = auto_live;
        st.clock.start_secs = step_started;
        st.clock2.start_secs = toast_at;
    }

    // Derive node statuses for demo_step 0..4
    var st_arr: CauseStatus[6] = [
        CauseStatus.Open, CauseStatus.Open, CauseStatus.Open,
        CauseStatus.Open, CauseStatus.Open, CauseStatus.Open
    ];
    if demo_step == 0 {
        st_arr[2] = CauseStatus.Checking;
    } else if demo_step == 1 {
        st_arr[2] = CauseStatus.RuledOut;
        st_arr[3] = CauseStatus.Checking;
    } else if demo_step == 2 {
        st_arr[2] = CauseStatus.RuledOut;
        st_arr[3] = CauseStatus.RuledOut;
        st_arr[1] = CauseStatus.Checking;
        st_arr[4] = CauseStatus.Checking;
    } else if demo_step == 3 {
        st_arr[2] = CauseStatus.RuledOut;
        st_arr[3] = CauseStatus.RuledOut;
        st_arr[1] = CauseStatus.Checking;
        st_arr[4] = CauseStatus.Confirmed;
        st_arr[5] = CauseStatus.Checking;
    } else {
        st_arr[2] = CauseStatus.RuledOut;
        st_arr[3] = CauseStatus.RuledOut;
        st_arr[4] = CauseStatus.Confirmed;
        st_arr[5] = CauseStatus.Confirmed;
        st_arr[1] = CauseStatus.Confirmed;
        st_arr[0] = CauseStatus.Confirmed;
    }

    let root_found = st_arr[0] == CauseStatus.Confirmed;
    var ruled_out: i64 = 0;
    var any_checking = false;
    var active_auto: i64 = 0;
    for i in 1..6 {
        if st_arr[i] == CauseStatus.RuledOut { ruled_out += 1; }
        if st_arr[i] == CauseStatus.Checking { any_checking = true; }
    }
    if st_arr[2] == CauseStatus.Checking { active_auto = 2; }
    else if st_arr[3] == CauseStatus.Checking { active_auto = 3; }
    else if st_arr[4] == CauseStatus.Checking { active_auto = 4; }
    else if st_arr[5] == CauseStatus.Checking { active_auto = 5; }
    else if st_arr[4] == CauseStatus.Confirmed { active_auto = 4; }
    let active_idx = if selected_idx >= 0 && selected_idx < 6 { selected_idx } else { active_auto };

    if (any_checking || root_found) && !rm {
        ui.request_animation_frame();
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let fill_bg = if p.dark { kui_ui::rgba(0xffffff12) } else { kui_ui::rgba(0x0000000d) };
    let well_bg = if p.dark { kui_ui::rgba(0xffffff09) } else { kui_ui::rgba(0x00000006) };
    let rail_col = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xd9d9dc) };
    let path_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let brand_bg = if p.dark { kui_ui::rgba(0x0077ff3a) } else { kui_ui::rgba(0x008ff519) };
    let brand_fg = if p.dark { kui_ui::rgb(0x70b8ff) } else { kui_ui::rgb(0x006dcb) };

    let spin_ang: f32 = if rm { -1.57 } else { ((now_t as f32) / 0.85) * TAU };
    let raw_p = (now_t as f32) / 1.35;
    let pulse_t = raw_p - (raw_p as i64);

    // Header
    var hyp_s: u8[..48] = [];
    if ui.chinese {
        hyp_s.append("5 项假设 · 已排除 ");
        hyp_s.append(str(ruled_out));
        hyp_s.append(" 项");
    } else {
        hyp_s.append("5 hypotheses · ");
        hyp_s.append(str(ruled_out));
        hyp_s.append(" ruled out");
    }

    var hdr_right = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if any_checking {
        hdr_right = hdr_right.child(
            kui_ui::div(ui).h(18.0).pl(5.0).pr(6.0).rounded(4.0).bg(brand_bg).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(spinning_dot_el(ui, 10.0, brand_fg, spin_ang))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Investigating", "正在排查")).text_size(11.0).font_medium().text_color(brand_fg).whitespace_nowrap())
        );
    } else if root_found {
        hdr_right = hdr_right.child(
            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(brand_bg).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, brand_fg))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Root cause found", "已定位根因")).text_size(11.0).font_medium().text_color(brand_fg).whitespace_nowrap())
        );
    }
    hdr_right = hdr_right.child(kui_ui::text_el(ui, hyp_s).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    let head_bar = kui_ui::div(ui)
        .w_full().pb(10.0)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui::pro_svg(ui, FAULT_TREE_MARK_SVG, 16.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Root cause", "根因诊断树")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(hdr_right);

    // Draw Tree Connectors via PathBuilder
    var lk_dl = kui_ui::DrawList { .. };
    let par_edges_p: i64[5] = [0, 0, 0, 1, 1];
    let par_edges_c: i64[5] = [1, 2, 3, 4, 5];
    for ei in 0..5 {
        let pi = par_edges_p[ei];
        let ci = par_edges_c[ei];
        let pn = nodes[pi];
        let cn = nodes[ci];
        let px0 = pn.x + pn.w * 0.5;
        let py0 = pn.y + CARD_H;
        let px1 = cn.x + cn.w * 0.5;
        let py1 = cn.y;
        let is_ruled = st_arr[ci] == CauseStatus.RuledOut;
        let on_causal = root_found && (ci == 1 || ci == 4 || ci == 5);
        let lcol = if on_causal { path_blue } else { rail_col };
        draw_ortho_link(lk_dl, px0, py0, px1, py1, is_ruled, on_causal, lcol, kui_ui::rgb(0xb9e0ff), pulse_t, !rm);
    }

    var tree_stage = kui_ui::div(ui)
        .w(STAGE_W).h(STAGE_H).relative()
        .child(kui_ui::canvas_el(ui, STAGE_W, STAGE_H, lk_dl.vertices));

    // OR gate badge under failure (cx = 391, y = 82 + 22 = 104) & AND gate badge under coupon (cx = 174, y = 208 + 22 = 230)
    tree_stage = tree_stage
        .child(
            kui_ui::div(ui).absolute().left(378.0).top(CARD_H + LEVEL_GAP * 0.5 - 8.0).w(26.0).h(16.0).rounded(4.0)
                .bg(card_bg).border_1().border_color(if root_found { path_blue.opacity(0.55) } else { p.line_strong })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, "OR").text_size(9.5).font_semibold().text_color(if root_found { brand_fg } else { p.muted }))
        )
        .child(
            kui_ui::div(ui).absolute().left(157.0).top(CARD_H * 2.0 + LEVEL_GAP * 1.5 - 8.0).w(34.0).h(16.0).rounded(4.0)
                .bg(card_bg).border_1().border_color(if root_found { path_blue.opacity(0.55) } else { p.line_strong })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, "AND").text_size(9.5).font_semibold().text_color(if root_found { brand_fg } else { p.muted }))
        );

    // 6 Clickable Hypothesis Cards
    for i in 0..6 {
        let nd = nodes[i];
        let st_i = st_arr[i];
        let is_top = i == 0;
        let is_sel = i == active_idx;
        let is_ruled = st_i == CauseStatus.RuledOut;
        let is_leaf_root = nd.is_leaf && st_i == CauseStatus.Confirmed;
        let on_causal = root_found && (i == 0 || i == 1 || i == 4 || i == 5);

        let bdr = if is_sel {
            path_blue.opacity(0.68)
        } else if on_causal {
            path_blue.opacity(0.45)
        } else if is_leaf_root {
            p.red.opacity(0.48)
        } else {
            p.line
        };
        let nbg = if is_ruled { kgpui::transparent_black() } else { card_bg };
        let op: f32 = if is_ruled && !is_sel { 0.58 } else { 1.0 };

        // Bottom meta status row
        var bot_el = kui_ui::div(ui).h(18.0).flex_row().items_center().gap(5.0);
        if is_top {
            bot_el = bot_el
                .child(kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(p.red_soft).flex_none().flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(10.0).font_medium().text_color(p.red_ink).whitespace_nowrap()))
                .child(kui_ui::text_el(ui, kui::tr(ui, "4 of 12", "4/12")).text_size(10.5).text_color(p.muted).whitespace_nowrap());
            if root_found {
                bot_el = bot_el.child(
                    kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(brand_bg).flex_none().flex_row().items_center().gap(3.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, brand_fg))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Found", "已定位")).text_size(10.0).font_medium().text_color(brand_fg).whitespace_nowrap())
                );
            } else {
                bot_el = bot_el.child(kui_ui::text_el(ui, kui::tr(ui, "Investigating", "排查中")).text_size(10.5).text_color(p.muted).whitespace_nowrap());
            }
        } else if is_leaf_root {
            bot_el = bot_el
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.red_ink))
                .child(kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(p.red_soft).flex_none().flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Root cause", "根因确认")).text_size(10.0).font_medium().text_color(p.red_ink).whitespace_nowrap()));
        } else if st_i == CauseStatus.Checking {
            bot_el = bot_el
                .child(spinning_dot_el(ui, 10.0, brand_fg, spin_ang))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Checking", "验证中")).text_size(10.5).text_color(p.muted).whitespace_nowrap());
        } else if st_i == CauseStatus.RuledOut {
            bot_el = bot_el
                .child(kui::pro_svg(ui, RULED_OUT_SVG, 10.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ruled out", "已排除")).text_size(10.5).text_color(p.muted).whitespace_nowrap());
        } else if st_i == CauseStatus.Confirmed {
            bot_el = bot_el
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, brand_fg))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Confirmed", "已证实")).text_size(10.5).text_color(brand_fg).whitespace_nowrap());
        } else {
            bot_el = bot_el
                .child(kui::pro_svg(ui, HOLLOW_RING_SVG, 10.0, 24.0, p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Not checked", "待验证")).text_size(10.5).text_color(p.faint).whitespace_nowrap());
        }

        var f_row = kui_ui::div(ui).h(18.0).flex_row().items_center().gap(4.0).min_w_0()
            .child(
                kui_ui::div(ui).h(18.0).pl(5.0).pr(6.0).rounded(5.0).bg(fill_bg).min_w_0()
                    .flex_row().items_center().gap(4.0)
                    .child(kui::pro_svg(ui, FILE_CHIP_SVG, 10.5, 24.0, p.muted))
                    .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, nd.file_base).text_size(10.5).text_color(p.text).truncate()))
            );
        if nd.extra_files > 0 {
            var ex_s: u8[..8] = [];
            ex_s.append("+");
            ex_s.append(str(nd.extra_files));
            f_row = f_row.child(kui_ui::text_el(ui, ex_s).text_size(10.5).text_color(p.muted).whitespace_nowrap().flex_none());
        }

        let neid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rcnode"), i);
        let card = kui_ui::div(ui)
            .id_u64(neid).role(kgpui::Role.Button).tab_index(0)
            .absolute().left(nd.x).top(nd.y).w(nd.w).h(CARD_H)
            .p(9.0).rounded(10.0).bg(nbg).hover_bg(p.hover)
            .border_1().border_color(bdr).opacity(op).cursor_pointer()
            .flex_col().justify_between().gap(4.0)
            .child(
                kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(6.0)
                    .child(
                        kui_ui::div(ui).size(18.0).flex_none().rounded(5.0).bg(card_bg).border_1().border_color(p.line)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, nd.icon, 11.0, if is_ruled { p.muted } else { p.ink }))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                            .child(kui_ui::text_el(ui, kui::tr(ui, nd.title, nd.title_zh)).text_size(12.5).font_medium().text_color(if is_ruled { p.muted } else if is_top { p.strong } else { p.ink }).truncate())
                    )
            )
            .child(f_row)
            .child(bot_el);
        tree_stage = tree_stage.child(card);
    }

    // Bottom Evidence & Action Inspector Card
    let insp = nodes[active_idx];
    let insp_st = st_arr[active_idx];
    let insp_leaf_root = insp.is_leaf && insp_st == CauseStatus.Confirmed;

    let ev_st_txt: const u8[:] = if active_idx == 0 {
        if root_found { kui::tr(ui, "Root cause confirmed", "已确认根因链路") } else { kui::tr(ui, "Top failure symptom", "顶层故障现象") }
    } else if insp_leaf_root {
        kui::tr(ui, "Root cause", "已确认根因")
    } else if insp_st == CauseStatus.Checking {
        kui::tr(ui, "Checking", "正在验证")
    } else if insp_st == CauseStatus.RuledOut {
        kui::tr(ui, "Ruled out", "已排除")
    } else if insp_st == CauseStatus.Confirmed {
        kui::tr(ui, "Confirmed", "已证实")
    } else {
        kui::tr(ui, "Not checked yet", "尚未验证")
    };

    let verd_txt: const u8[:] = if insp_st == CauseStatus.Checking {
        kui::tr(ui, "Checking this hypothesis now…", "正在采集日志与代码证据验证该假设…")
    } else if insp_st == CauseStatus.Open && active_idx != 0 {
        kui::tr(ui, "Queued for verification.", "排队等待验证。")
    } else {
        insp.verdict
    };

    var ev_card = kui_ui::div(ui)
        .w_full().p(14.0).rounded(12.0).bg(card_bg).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).size(20.0).rounded(5.0).bg(card_bg).border_1().border_color(p.line).flex_none()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, insp.icon, 11.5, p.ink))
                        )
                        .child(kui_ui::text_el(ui, kui::tr(ui, insp.title, insp.title_zh)).text_size(13.0).font_medium().text_color(p.strong))
                )
                .child(kui_ui::text_el(ui, ev_st_txt).text_size(12.0).font_medium().text_color(if insp_leaf_root { p.red_ink } else { p.muted }).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, verd_txt).text_size(12.5).text_color(if insp_st == CauseStatus.Checking { p.muted } else { p.text }))
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).h(20.0).pl(6.0).pr(7.0).rounded(5.0).bg(fill_bg).flex_none()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_svg(ui, FILE_CHIP_SVG, 11.0, 24.0, p.muted))
                        .child(kui_ui::text_el(ui, insp.full_file).text_size(11.0).text_color(p.text))
                )
        );

    if insp_st != CauseStatus.Open && insp.ev_kind.len > 0 {
        var ev_lines = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        let lns: const u8[:][3] = [insp.ev_l0, insp.ev_l1, insp.ev_l2];
        for li in 0..3 {
            let ln = lns[li];
            if ln.len == 0 { continue; }
            let is_add = ln[0] == '+';
            let is_del = ln[0] == '-';
            let lbg = if is_add { p.green_soft } else if is_del { p.red_soft } else { kgpui::transparent_black() };
            let lfg = if is_add { p.green_ink } else if is_del { p.red_ink } else { p.ink };
            ev_lines = ev_lines.child(
                kui_ui::div(ui).w_full().px_pad(6.0).py_pad(2.0).rounded(4.0).bg(lbg).overflow_hidden()
                    .child(kui_ui::text_el(ui, ln).text_size(11.5).text_color(lfg).truncate())
            );
        }
        ev_card = ev_card.child(
            kui_ui::div(ui).w_full().p(8.0).rounded(8.0).bg(well_bg).border_1().border_color(p.line)
                .flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().px_pad(4.0).flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, insp.ev_kind).text_size(10.5).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, insp.ev_src).text_size(10.5).text_color(p.faint))
                )
                .child(ev_lines)
        );
    }

    // Bottom action row
    var act_row = kui_ui::div(ui).w_full().pt(2.0).flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).id_u64(step_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(9.0).rounded(7.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                        .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.5, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Step check", "单步验证")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(live_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(9.0).rounded(7.0).hover_bg(p.hover)
                        .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, if auto_live { kui::ProIcon.Pause } else { kui::ProIcon.Play }, 12.5, p.text))
                        .child(kui_ui::text_el(ui, if auto_live { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Auto", "自动排查") }).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                )
        );
    if insp_leaf_root {
        act_row = act_row.child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(9.0).rounded(7.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                        .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Retry from here", "从此处重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(fix_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary)
                        .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.5, p.on_primary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Fix it", "自动修复")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                )
        );
    }
    ev_card = ev_card.child(act_row);

    var wrap = kui_ui::div(ui)
        .w_full().max_w(STAGE_W)
        .flex_col().gap(12.0)
        .child(head_bar)
        .child(tree_stage)
        .child(ev_card);
    if toast_kind != 0 {
        let tmsg: const u8[:] = if toast_kind == 1 {
            kui::tr(ui, "Queued patch for root cause", "已为该根因生成修复补丁任务")
        } else {
            kui::tr(ui, "Re-running verification from node", "正在从该节点重新运行验证")
        };
        wrap = wrap.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    kui_ui::div(ui).w_full().flex_row().justify_center().child(wrap)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_root_cause_tree(ui, "root-cause-tree-demo")
}
