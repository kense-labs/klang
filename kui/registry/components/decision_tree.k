// DecisionTree — Interactive branching decision tree with curved PathBuilder connectors, animated pulses, risk flags, and sub-choices.
// Direct pure-K port of upstream KUI `registry/src/components/decision_tree.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("decision-tree").

namespace kui_decision_tree;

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

let TREE_MARK_SVG: const u8[:] = "<circle cx=\"3.5\" cy=\"8\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.4\"></circle><circle cx=\"12.5\" cy=\"3.5\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.4\"></circle><circle cx=\"12.5\" cy=\"12.5\" r=\"2\" stroke=\"currentColor\" stroke-width=\"1.4\"></circle><path d=\"M5.5 8H7.5C8.3 8 8.5 7.6 8.5 6.8V5C8.5 4 9 3.5 10 3.5H10.5M8.5 8.2V11C8.5 12 9 12.5 10 12.5H10.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.4\"></path>";
let CHECK_MARK_SVG: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum DecisionTreeRisk {
    Low,
    Medium,
    High,
}

enum TreeChoice {
    Branch,
    Custom,
}

enum DecisionTreeEvent {
    Chosen,
    ActiveDecisionChanged,
    FlagNoteShown,
    Reset,
}

struct BranchConsequence {
    text: u8[..80],
    flagged: u8[..48],
    has_flagged: bool,
    flag_note: u8[..128],
    flag_source: u8[..32],
}

fn cons_plain(text: const u8[:]) -> BranchConsequence {
    var t: u8[..80] = []; t.append(text);
    var f: u8[..48] = [];
    var n: u8[..128] = [];
    var s: u8[..32] = [];
    BranchConsequence { text: t, flagged: f, has_flagged: false, flag_note: n, flag_source: s }
}

fn cons_flagged(prefix: const u8[:], flagged: const u8[:], note: const u8[:], source: const u8[:]) -> BranchConsequence {
    var t: u8[..80] = []; t.append(prefix);
    var f: u8[..48] = []; f.append(flagged);
    var n: u8[..128] = []; n.append(note);
    var s: u8[..32] = []; s.append(source);
    BranchConsequence { text: t, flagged: f, has_flagged: true, flag_note: n, flag_source: s }
}

struct DecisionSubOption {
    label: u8[..48],
    pick: bool,
    effect: BranchConsequence,
    apps: u8[..16][..3],
}

fn sub_new(label: const u8[:], pick: bool, effect: BranchConsequence, a0: const u8[:], a1: const u8[:]) -> DecisionSubOption {
    var l: u8[..48] = []; l.append(label);
    var apps: u8[..16][..3] = [];
    if a0.len > 0 { var x: u8[..16] = []; x.append(a0); apps.push(x); }
    if a1.len > 0 { var y: u8[..16] = []; y.append(a1); apps.push(y); }
    DecisionSubOption { label: l, pick: pick, effect: effect, apps: apps }
}

struct DecisionBranch {
    label: u8[..48],
    pick: bool,
    effects: BranchConsequence[..3],
    sub_question: u8[..48],
    has_sub: bool,
    sub_options: DecisionSubOption[..3],
    apps: u8[..16][..3],
}

fn branch_plain(label: const u8[:], pick: bool, e0: BranchConsequence, has_e1: bool, e1: BranchConsequence, a0: const u8[:], a1: const u8[:]) -> DecisionBranch {
    var l: u8[..48] = []; l.append(label);
    var effs: BranchConsequence[..3] = [];
    effs.push(e0);
    if has_e1 { effs.push(e1); }
    var sq: u8[..48] = [];
    var subs: DecisionSubOption[..3] = [];
    var apps: u8[..16][..3] = [];
    if a0.len > 0 { var x: u8[..16] = []; x.append(a0); apps.push(x); }
    if a1.len > 0 { var y: u8[..16] = []; y.append(a1); apps.push(y); }
    DecisionBranch { label: l, pick: pick, effects: effs, sub_question: sq, has_sub: false, sub_options: subs, apps: apps }
}

fn branch_with_subs(label: const u8[:], pick: bool, sub_q: const u8[:], s0: DecisionSubOption, s1: DecisionSubOption) -> DecisionBranch {
    var l: u8[..48] = []; l.append(label);
    var effs: BranchConsequence[..3] = [];
    var sq: u8[..48] = []; sq.append(sub_q);
    var subs: DecisionSubOption[..3] = [];
    subs.push(s0);
    subs.push(s1);
    var apps: u8[..16][..3] = [];
    DecisionBranch { label: l, pick: pick, effects: effs, sub_question: sq, has_sub: true, sub_options: subs, apps: apps }
}

struct TreeDecision {
    id: u8[..24],
    agent: u8[..32],
    model: u8[..24],
    risk: DecisionTreeRisk,
    question: u8[..96],
    context: u8[..96],
    branches: DecisionBranch[..4],
}

struct ConfirmedState {
    active: bool,
    branch_idx: i64,
    sub_idx: i64,
}

struct DecisionTree {
    id_str: u8[..48],
    resolved_mask: i64,
    cursor: i64,
    confirmed: ConfirmedState,
    other_open: bool,
    flag_open: bool,
}

fn new(id: const u8[:] = "decision-tree") -> DecisionTree {
    var idb: u8[..48] = []; idb.append(id);
    DecisionTree {
        id_str: idb,
        resolved_mask: 0,
        cursor: 0,
        confirmed: ConfirmedState { active: false, branch_idx: -1, sub_idx: -1 },
        other_open: false,
        flag_open: false,
    }
}

fn default_tree_decisions() -> TreeDecision[..4] {
    var list: TreeDecision[..4] = [];

    // 0: Incident agent
    var b0: DecisionBranch[..4] = [];
    b0.push(branch_with_subs(
        "Roll back to #481", true, "Tell customers about it?",
        sub_new("Post on the status page", true, cons_plain("Restores checkout in ~90s · $0 extra cost"), "vercel", "slack"),
        sub_new("Only tell the team", false, cons_plain("Posts revert summary to #incidents · ~45s"), "github", "slack"),
    ));
    b0.push(branch_with_subs(
        "Ship a hotfix", false, "Wait for the test run?",
        sub_new(
            "Ship right away", false,
            cons_flagged("Deploys in 2m · ", "skips 14m CI suite", "Deploy #482 also bypassed staging load checks before errors spiked.", "ci/deploy-482"),
            "github", "",
        ),
        sub_new("After the tests", false, cons_plain("14m wait · ~$750 orders exposed"), "github", ""),
    ));
    b0.push(branch_plain(
        "Turn the flag off", false,
        cons_plain("Disables new Stripe Elements · instant"), true,
        cons_plain("Keeps #482 live for non-checkout routes"),
        "stripe", "",
    ));
    var id0: u8[..24] = []; id0.append("incident");
    var ag0: u8[..32] = []; ag0.append("Incident agent");
    var md0: u8[..24] = []; md0.append("Opus 5.5");
    var q0: u8[..96] = []; q0.append("Checkout errors jumped to 18% after deploy #482 – what should I do?");
    var c0: u8[..96] = []; c0.append("2,140 errors in 12 minutes · about $3.2k in orders an hour at risk.");
    list.push(TreeDecision { id: id0, agent: ag0, model: md0, risk: DecisionTreeRisk.High, question: q0, context: c0, branches: b0 });

    // 1: Billing agent
    var b1: DecisionBranch[..4] = [];
    b1.push(branch_plain(
        "Cancel the newer ones", true,
        cons_plain("Cancels 3 subscriptions · reversible"), true,
        cons_plain("Sends 3 confirmation emails"),
        "stripe", "gmail",
    ));
    b1.push(branch_plain(
        "Refund the newer ones", false,
        cons_flagged("Refunds ", "$147 · not reversible", "One charge is two cycles old and Stripe processing fees are not returned.", "stripe/ch_3Q9k"), false,
        cons_plain(""),
        "stripe", "",
    ));
    b1.push(branch_plain(
        "Ask the customers", false,
        cons_plain("Sends 3 emails · waits ~24h for answers"), false,
        cons_plain(""),
        "gmail", "",
    ));
    var id1: u8[..24] = []; id1.append("dupes");
    var ag1: u8[..32] = []; ag1.append("Billing agent");
    var md1: u8[..24] = []; md1.append("Sonnet 5.5");
    var q1: u8[..96] = []; q1.append("3 customers have two active subscriptions – how should I proceed?");
    var c1: u8[..96] = []; c1.append("All three signed up twice during the checkout outage.");
    list.push(TreeDecision { id: id1, agent: ag1, model: md1, risk: DecisionTreeRisk.High, question: q1, context: c1, branches: b1 });

    // 2: Infra agent
    var b2: DecisionBranch[..4] = [];
    b2.push(branch_plain(
        "Shadow-replay live reads", true,
        cons_plain("Zero stale keys · +$14 egress · 6m warm-up"), false,
        cons_plain(""),
        "", "",
    ));
    b2.push(branch_plain(
        "Snapshot from us-east-1", false,
        cons_flagged("Ready in 45s · ", "up to 4m stale carts", "22 open checkouts in EU could see outdated cart totals.", "redis/eu-central-1"), false,
        cons_plain(""),
        "", "",
    ));
    b2.push(branch_plain(
        "Throttle EU traffic 30%", false,
        cons_plain("Caps p99 at 180ms · queues background webhooks"), false,
        cons_plain(""),
        "", "",
    ));
    var id2: u8[..24] = []; id2.append("cache");
    var ag2: u8[..32] = []; ag2.append("Infra agent");
    var md2: u8[..24] = []; md2.append("GPT-6 Sol");
    var q2: u8[..96] = []; q2.append("EU read latency hit 420ms – how should I warm the Frankfurt cache?");
    var c2: u8[..96] = []; c2.append("18,400 active sessions routed through eu-central-1.");
    list.push(TreeDecision { id: id2, agent: ag2, model: md2, risk: DecisionTreeRisk.Medium, question: q2, context: c2, branches: b2 });

    list
}

fn draw_connector_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    row_count: i64,
    pick_idx: i64,
    hot_idx: i64,
    confirmed_idx: i64,
    pulse_t: f32,
    w_px: f32,
    h_px: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let root_y = h_px * 0.45;
    let x0: f32 = 0.0;
    let x1: f32 = w_px;
    let cx = w_px * 0.52;

    for i in 0..row_count {
        let frac = (i + 0.5) / max(1.0, row_count as f32);
        let y1 = h_px * (0.10 + frac * 0.80);
        let is_pick = pick_idx == i;
        let is_chosen = confirmed_idx == i;
        let is_hot = hot_idx == i;
        let dim = (confirmed_idx >= 0 && !is_chosen) || (confirmed_idx < 0 && hot_idx >= 0 && !is_hot);

        let col = if is_chosen {
            p.green.opacity(0.85)
        } else if is_pick {
            p.blue.opacity(if dim { 0.22 } else if is_hot { 0.88 } else { 0.58 })
        } else {
            p.ink.opacity(if dim { 0.08 } else if is_hot { 0.52 } else { 0.20 })
        };
        let sw: f32 = if is_chosen || is_pick { 1.6 } else { 1.2 };

        pb.reset();
        pb.move_to(kui_ui::point(x0, root_y));
        pb.cubic_to(kui_ui::point(cx, root_y), kui_ui::point(cx, y1), kui_ui::point(x1, y1));
        pb.stroke_into(dl, sw, col, true);

        // Moving signal pulse dot along active / picked bezier curve
        if !dim && (is_chosen || is_pick || is_hot) {
            let t = pulse_t;
            let inv = 1.0 - t;
            let px_c = inv * inv * inv * x0 + 3.0 * inv * inv * t * cx + 3.0 * inv * t * t * cx + t * t * t * x1;
            let py_c = inv * inv * inv * root_y + 3.0 * inv * inv * t * root_y + 3.0 * inv * t * t * y1 + t * t * t * y1;
            let pcol = if is_chosen { p.green } else { p.blue };
            pb.reset();
            pb.add_circle(px_c, py_c, 3.0, 12);
            pb.fill_into(dl, pcol);
        }
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render_app_cluster(ui: kui_ui::Ui&, apps: const u8[..16][:], card_bg: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.5);
    for i in 0..apps.len {
        row = row.child(
            kui_ui::div(ui).size(18.0).rounded(5.0).bg(card_bg).border_1().border_color(p.line_strong)
                .flex_none().flex_row().items_center().justify_center()
                .child(kui::pro_app_tile(ui, apps[i], 14.0))
        );
    }
    row
}

fn render(st: DecisionTree&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);
    let all_decs = default_tree_decisions();

    let eid_prev = kui_ui::eid_child(base, "dt-prev");
    let eid_next = kui_ui::eid_child(base, "dt-next");
    let eid_adv = kui_ui::eid_child(base, "dt-advance");
    let eid_replay = kui_ui::eid_child(base, "dt-replay-all");
    let eid_other_btn = kui_ui::eid_child(base, "dt-other-btn");
    let eid_other_conf = kui_ui::eid_child(base, "dt-other-confirm");
    let eid_flag_toggle = kui_ui::eid_child(base, "dt-flag-toggle");
    let eid_br_base = kui_ui::eid_child(base, "dt-br");
    let eid_sub_base = kui_ui::eid_child(base, "dt-sub");

    var open_indices: i64[..4] = [];
    for i in 0..all_decs.len {
        if ((st.resolved_mask >> i) & 1) == 0 { open_indices.push(i); }
    }

    if ui.was_clicked(eid_replay) {
        st.resolved_mask = 0;
        st.cursor = 0;
        st.confirmed = ConfirmedState { active: false, branch_idx: -1, sub_idx: -1 };
        st.other_open = false;
        st.flag_open = false;
        open_indices.resize(0);
        for i in 0..all_decs.len { open_indices.push(i); }
    }

    if open_indices.len > 1 {
        if ui.was_clicked(eid_prev) {
            st.cursor = (st.cursor - 1 + open_indices.len) % open_indices.len;
            st.confirmed.active = false; st.other_open = false; st.flag_open = false;
        }
        if ui.was_clicked(eid_next) {
            st.cursor = (st.cursor + 1) % open_indices.len;
            st.confirmed.active = false; st.other_open = false; st.flag_open = false;
        }
    }

    if ui.was_clicked(eid_flag_toggle) {
        st.flag_open = !st.flag_open;
    }

    if open_indices.len > 0 {
        let cur_pos = max(0, min(open_indices.len - 1, st.cursor));
        let orig_idx = open_indices[cur_pos];
        let dec = all_decs[orig_idx];

        if ui.was_clicked(eid_adv) && st.confirmed.active {
            st.resolved_mask = st.resolved_mask | (1 << orig_idx);
            st.confirmed = ConfirmedState { active: false, branch_idx: -1, sub_idx: -1 };
            st.other_open = false;
            st.flag_open = false;
            open_indices.resize(0);
            for i in 0..all_decs.len {
                if ((st.resolved_mask >> i) & 1) == 0 { open_indices.push(i); }
            }
            if st.cursor >= open_indices.len && open_indices.len > 0 { st.cursor = open_indices.len - 1; }
        } else {
            for bi in 0..dec.branches.len {
                if ui.was_clicked(kui_ui::eid_index(eid_br_base, bi)) {
                    st.confirmed = ConfirmedState { active: true, branch_idx: bi, sub_idx: 0 };
                    st.other_open = false;
                }
                if dec.branches[bi].has_sub {
                    for si in 0..dec.branches[bi].sub_options.len {
                        if ui.was_clicked(kui_ui::eid_index(eid_sub_base, bi * 4 + si)) {
                            st.confirmed = ConfirmedState { active: true, branch_idx: bi, sub_idx: si };
                            st.other_open = false;
                        }
                    }
                }
            }
            if ui.was_clicked(eid_other_btn) {
                st.other_open = !st.other_open;
                st.confirmed.active = false;
            }
            if ui.was_clicked(eid_other_conf) {
                st.confirmed = ConfirmedState { active: true, branch_idx: dec.branches.len, sub_idx: 0 };
                st.other_open = false;
            }
        }
    }

    let open_len = open_indices.len;
    let cur_pos = if open_len == 0 { 0 } else { max(0, min(open_len - 1, st.cursor)) };
    let pulse_t: f32 = if rm || open_len == 0 {
        0.55
    } else {
        ui.request_animation_frame();
        let t = (kui_ui::now_secs() / 1.9) as f32;
        t - floor(t)
    };

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let leaf_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.018) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    // Top Header Bar
    var wait_buf: u8[..48] = [];
    if open_len == 0 {
        wait_buf.append(kui::tr(ui, "All clear", "已全部处理"));
    } else if ui.chinese {
        format(wait_buf, open_len, " 项等待你决策");
    } else {
        format(wait_buf, open_len, " waiting for you");
    }

    var hdr = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui::pro_svg(ui, TREE_MARK_SVG, 16.0, 16.0, p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Decisions", "智能体决策树")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, wait_buf).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    if open_len > 1 {
        var dots = kui_ui::div(ui).flex_row().items_center().gap(4.0);
        for di in 0..open_len {
            let act = di == cur_pos;
            dots = dots.child(kui_ui::div(ui).size(if act { 6.0 } else { 5.0 }).rounded(1.5).bg(if act { p.ink } else { p.line_strong }));
        }
        var pg_buf: u8[..16] = [];
        format(pg_buf, cur_pos + 1, " of ", open_len);
        hdr = hdr.child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
                .child(dots)
                .child(kui_ui::text_el(ui, pg_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_prev).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Previous decision", "上一项决策")).tab_index(0)
                                .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 12.0, p.muted))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_next).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Next decision", "下一项决策")).tab_index(0)
                                .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted))
                        )
                )
        );
    }

    var body = kui_ui::div(ui).w_full().flex_col().gap(8.0);

    if open_len == 0 {
        body = body.child(
            kui_ui::div(ui).w_full().py_pad(36.0).flex_col().items_center().justify_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(42.0).rounded(10.0).bg(p.green_soft).flex_row().items_center().justify_center()
                        .child(kui::pro_svg(ui, CHECK_MARK_SVG, 22.0, 16.0, p.green))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "All branching decisions resolved", "所有分支决策均已拍板")).text_size(14.5).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Incident, Billing, and Infra agents are executing your chosen paths.", "故障处理、账单与基础设施智能体正沿你选定的分支执行。")).text_size(12.5).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_replay).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Replay 3 decisions", "重新体验 3 组决策树")).tab_index(0)
                        .mt(6.0).h(30.0).px_pad(12.0).rounded(7.0).bg(card_bg).hover_bg(p.hover).border_1().border_color(p.line_strong)
                        .cursor_pointer().flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.0, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Replay 3 decisions", "重新体验 3 组决策树")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );
    } else {
        let dec = all_decs[open_indices[cur_pos]];
        let branch_len = dec.branches.len;
        let total_rows = branch_len + 1;
        var pick_idx: i64 = -1;
        for bi in 0..branch_len {
            if dec.branches[bi].pick { pick_idx = bi; break; }
        }
        var hovered_br: i64 = -1;
        for bi in 0..branch_len {
            if ui.is_hovered(kui_ui::eid_index(eid_br_base, bi)) { hovered_br = bi; }
        }
        let conf_idx = if st.confirmed.active { st.confirmed.branch_idx } else { -1 };
        let hot_idx = if conf_idx >= 0 { conf_idx } else if hovered_br >= 0 { hovered_br } else if st.other_open { branch_len } else { -1 };

        // Left Root Question Card
        let risk_badge = if dec.risk == DecisionTreeRisk.High {
            kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(p.red_soft).flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "High risk", "高风险")).text_size(11.0).font_medium().text_color(p.red_ink).whitespace_nowrap())
        } else {
            kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(p.amber_soft).flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Medium risk", "中风险")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        };

        let root_col = kui_ui::div(ui)
            .w(196.0).flex_none().flex_col().items_start().gap(6.0)
            .child(risk_badge)
            .child(
                kui_ui::div(ui)
                    .w_full().p(12.0).rounded(9.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_md()
                    .flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                            .child(kui::pro_agent_avatar(ui, dec.model, 26.0))
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                    .child(kui_ui::text_el(ui, dec.agent).text_size(12.5).font_medium().text_color(p.ink).truncate())
                                    .child(kui_ui::text_el(ui, dec.model).text_size(11.0).text_color(p.muted).truncate())
                            )
                    )
                    .child(kui_ui::text_el(ui, dec.question).text_size(12.5).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, dec.context).text_size(11.5).text_color(p.muted))
            );

        // Middle Connector Canvas
        let conn_col = kui_ui::div(ui).w(28.0).flex_none().flex_col().items_center().justify_center()
            .child(draw_connector_canvas(ui, p, total_rows, pick_idx, hot_idx, conf_idx, pulse_t, 28.0, 290.0));

        // Right Branches Column
        var branches_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(7.0);
        var active_flag_note: u8[..128] = [];
        var active_flag_src: u8[..32] = [];

        for bi in 0..branch_len {
            let br = dec.branches[bi];
            let is_chosen = conf_idx == bi;
            let row_dim = (conf_idx >= 0 && !is_chosen) || (conf_idx < 0 && hot_idx >= 0 && hot_idx != bi);
            let row_op: f32 = if row_dim { 0.36 } else { 1.0 };
            let br_eid = kui_ui::eid_index(eid_br_base, bi);
            var nbuf: u8[..4] = []; format(nbuf, bi + 1);

            let br_bdr = if is_chosen { p.green } else if br.pick { p.blue.opacity(0.60) } else { p.line_strong };
            var br_lbl_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, br.label).text_size(12.0).font_medium().text_color(p.ink).truncate());
            if br.pick {
                br_lbl_col = br_lbl_col.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Agent's pick", "智能体推荐")).text_size(10.5).text_color(p.blue).whitespace_nowrap()
                );
            }

            let opt_btn = kui_ui::div(ui)
                .id_u64(br_eid).role(kgpui::Role.Button).aria_label(br.label).tab_index(0)
                .w(168.0).flex_none().px_pad(9.0).py_pad(7.0).rounded(8.0)
                .bg(card_bg).hover_bg(p.hover).border_1().border_color(br_bdr).shadow_sm().cursor_pointer()
                .flex_row().items_start().gap(7.0)
                .child(
                    kui_ui::div(ui).size(17.0).flex_none().rounded(4.5).bg(fill_bg).flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, nbuf).text_size(10.0).font_medium().text_color(p.muted))
                )
                .child(br_lbl_col);

            // Right-hand Leaf / Sub-options / Confirmed Outcome
            var right_el = kui_ui::div(ui).flex_1().min_w(0.0);
            if is_chosen {
                let next_lbl = if open_len > 1 { kui::tr(ui, "Next decision →", "下一项决策 →") } else { kui::tr(ui, "Done", "完成") };
                right_el = right_el.child(
                    kui_ui::div(ui).w_full().px_pad(10.0).py_pad(8.0).rounded(8.0).bg(card_bg).border_1().border_color(p.green.opacity(0.55)).shadow_sm()
                        .flex_col().gap(4.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                .child(kui::pro_svg(ui, CHECK_MARK_SVG, 13.0, 16.0, p.green))
                                .child(kui_ui::text_el(ui, br.label).text_size(12.0).font_medium().text_color(p.green_ink).truncate())
                        )
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Approved · executing selected path now", "已确认路径 · 智能体正在沿所选分支执行")).text_size(11.5).text_color(p.text))
                        .child(
                            kui_ui::div(ui).mt(2.0).flex_row()
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(eid_adv).role(kgpui::Role.Button).aria_label(next_lbl).tab_index(0)
                                        .h(25.0).px_pad(9.0).rounded(6.0).bg(p.primary).cursor_pointer().flex_none().flex_row().items_center()
                                        .child(kui_ui::text_el(ui, next_lbl).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                                )
                        )
                );
            } else if br.has_sub {
                var sub_col = kui_ui::div(ui).w_full().flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, br.sub_question).text_size(11.0).font_medium().text_color(p.text));
                for si in 0..br.sub_options.len {
                    let so = br.sub_options[si];
                    if so.effect.has_flagged && active_flag_note.len == 0 {
                        active_flag_note = so.effect.flag_note;
                        active_flag_src = so.effect.flag_source;
                    }
                    let seid = kui_ui::eid_index(eid_sub_base, bi * 4 + si);
                    var snbuf: u8[..4] = []; format(snbuf, si + 1);
                    var eff_row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0);
                    var txt_part = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().flex_wrap().items_center().gap(3.0)
                        .child(kui_ui::text_el(ui, so.effect.text).text_size(11.0).text_color(p.text));
                    if so.effect.has_flagged {
                        txt_part = txt_part.child(
                            kui_ui::div(ui).px_pad(4.5).py_pad(1.0).rounded(4.0).bg(p.amber_soft).flex_none()
                                .child(kui_ui::text_el(ui, so.effect.flagged).text_size(10.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                        );
                    }
                    eff_row = eff_row.child(txt_part);
                    if so.apps.len > 0 { eff_row = eff_row.child(render_app_cluster(ui, so.apps, card_bg, p)); }

                    var sub_hdr = kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(
                            kui_ui::div(ui).size(15.0).flex_none().rounded(3.5).bg(fill_bg).flex_row().items_center().justify_center()
                                .child(kui_ui::text_el(ui, snbuf).text_size(9.5).font_medium().text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, so.label).text_size(11.5).font_medium().text_color(p.ink).truncate());
                    if so.pick {
                        sub_hdr = sub_hdr.child(kui_ui::text_el(ui, kui::tr(ui, "Agent's pick", "智能体推荐")).text_size(10.0).text_color(p.blue).whitespace_nowrap());
                    }

                    sub_col = sub_col.child(
                        kui_ui::div(ui)
                            .id_u64(seid).role(kgpui::Role.Button).aria_label(so.label).tab_index(0)
                            .w_full().px_pad(8.0).py_pad(5.0).rounded(7.0).bg(card_bg).hover_bg(p.hover)
                            .border_1().border_color(if so.pick { p.blue.opacity(0.45) } else { p.line }).cursor_pointer()
                            .flex_col().gap(2.0)
                            .child(sub_hdr)
                            .child(eff_row)
                    );
                }
                right_el = right_el.child(sub_col);
            } else {
                var lines = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0);
                for ei in 0..br.effects.len {
                    let eff = br.effects[ei];
                    if eff.has_flagged && active_flag_note.len == 0 {
                        active_flag_note = eff.flag_note;
                        active_flag_src = eff.flag_source;
                    }
                    if eff.has_flagged {
                        lines = lines.child(
                            kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(3.0)
                                .child(kui_ui::text_el(ui, eff.text).text_size(11.5).text_color(p.text))
                                .child(
                                    kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(4.0).bg(p.amber_soft).flex_none()
                                        .child(kui_ui::text_el(ui, eff.flagged).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                                )
                        );
                    } else {
                        lines = lines.child(kui_ui::text_el(ui, eff.text).text_size(11.5).text_color(p.text));
                    }
                }
                var leaf = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(6.5).rounded(8.0).bg(leaf_bg).border_1().border_color(p.line)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(lines);
                if br.apps.len > 0 { leaf = leaf.child(render_app_cluster(ui, br.apps, card_bg, p)); }
                right_el = right_el.child(leaf);
            }

            branches_col = branches_col.child(
                kui_ui::div(ui).w_full().opacity(row_op).flex_row().items_center().gap(10.0)
                    .child(opt_btn)
                    .child(right_el)
            );
        }

        // Branch N+1: "Other…" custom instruction branch
        let other_chosen = conf_idx == branch_len;
        var onbuf: u8[..4] = []; format(onbuf, branch_len + 1);
        var other_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
            .opacity(if conf_idx >= 0 && !other_chosen { 0.36 } else { 1.0 });

        if st.other_open {
            other_row = other_row.child(
                kui_ui::div(ui).w_full().p(8.0).rounded(8.0).bg(card_bg).border_1().border_color(p.focus)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Write your own path for the agent…", "输入自定义执行路径或指令…")).text_size(12.0).text_color(p.muted).truncate())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_other_conf).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Confirm", "确认发送")).tab_index(0)
                            .h(25.0).px_pad(9.0).rounded(6.0).bg(p.primary).cursor_pointer().flex_none().flex_row().items_center().gap(4.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Confirm", "确认发送")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );
        } else {
            other_row = other_row.child(
                kui_ui::div(ui)
                    .id_u64(eid_other_btn).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Other…", "其他路径…")).tab_index(0)
                    .w(168.0).flex_none().h(32.0).px_pad(9.0).rounded(8.0)
                    .bg(kgpui::transparent_black()).hover_bg(card_bg)
                    .border_1().border_color(if other_chosen { p.green } else { p.line_strong }).cursor_pointer()
                    .flex_row().items_center().gap(7.0)
                    .child(
                        kui_ui::div(ui).size(17.0).flex_none().rounded(4.5).bg(fill_bg).flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, onbuf).text_size(10.0).font_medium().text_color(p.muted))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Other…", "其他路径…")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
            if other_chosen {
                let next_lbl = if open_len > 1 { kui::tr(ui, "Next decision →", "下一项决策 →") } else { kui::tr(ui, "Done", "完成") };
                other_row = other_row.child(
                    kui_ui::div(ui).flex_1().min_w(0.0).px_pad(10.0).py_pad(7.0).rounded(8.0).bg(card_bg).border_1().border_color(p.green.opacity(0.55))
                        .flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Got it — adapting plan to your custom instruction.", "收到——正在按你的自定义指令调整执行路径。")).text_size(11.5).text_color(p.green_ink).truncate())
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_adv).role(kgpui::Role.Button).aria_label(next_lbl).tab_index(0)
                                .h(24.0).px_pad(8.0).rounded(6.0).bg(p.primary).cursor_pointer().flex_none().flex_row().items_center()
                                .child(kui_ui::text_el(ui, next_lbl).text_size(11.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                        )
                );
            }
        }
        branches_col = branches_col.child(other_row);

        body = body.child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                .child(root_col)
                .child(conn_col)
                .child(branches_col)
        );

        // Footer keyboard hints + interactive Flag note toggle
        var rng_buf: u8[..8] = [];
        format(rng_buf, "1–", total_rows);
        var hint_row = kui_ui::div(ui).w_full().pt(4.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Pick a branch", "按数字键选分支")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::div(ui).px_pad(5.0).h(16.0).rounded(4.0).bg(fill_bg).flex_row().items_center().child(kui_ui::text_el(ui, rng_buf).text_size(10.0).font_medium().text_color(p.ink)))
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.muted))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_flag_toggle).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Flag note", "查看风险注解")).tab_index(0)
                            .h(20.0).px_pad(6.0).rounded(5.0).bg(if st.flag_open { p.amber_soft } else { fill_bg }).hover_bg(p.amber_soft).cursor_pointer()
                            .flex_row().items_center().gap(4.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, p.amber_ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Flag note", "查看风险注解")).text_size(11.0).font_medium().text_color(if st.flag_open { p.amber_ink } else { p.text }).whitespace_nowrap())
                    )
            );
        body = body.child(hint_row);

        // Risk Flag Note Callout Banner
        if st.flag_open && active_flag_note.len > 0 {
            body = body.child(
                kui_ui::div(ui).w_full().p(9.0).rounded(8.0).bg(card_bg).border_1().border_color(p.amber.opacity(0.45)).shadow_sm()
                    .flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.5, p.amber_ink))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "AGENT RISK NOTE", "智能体风险注解")).text_size(10.0).font_semibold().text_color(p.amber_ink))
                            )
                            .child(kui_ui::text_el(ui, active_flag_note).text_size(12.0).text_color(p.ink))
                    )
                    .when(active_flag_src.len > 0) {
                        it.child(
                            kui_ui::div(ui).px_pad(6.0).py_pad(2.0).rounded(4.0).bg(fill_bg).flex_none()
                                .child(kui_ui::text_el(ui, active_flag_src).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap())
                        )
                    }
            );
        }
    }

    let container = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Interactive agent branching decision tree", "交互式智能体分支决策树"))
        .w_full()
        .max_w(772.0)
        .flex_col()
        .gap(8.0)
        .child(hdr)
        .child(body);

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .bg(p.page)
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(container)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("decision-tree-demo-state");
    var st = new("decision-tree-demo");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        st.resolved_mask = v & 7;
        st.cursor = (v >> 3) & 3;
        st.confirmed.active = ((v >> 5) & 1) != 0;
        st.confirmed.branch_idx = ((v >> 6) & 7) - 1;
        st.confirmed.sub_idx = (v >> 9) & 3;
        st.other_open = ((v >> 11) & 1) != 0;
        st.flag_open = ((v >> 12) & 1) != 0;
    }
    let el = render(st, ui);
    {
        let w .= ui.state_of(sid);
        w.int_val = (st.resolved_mask & 7)
            | ((st.cursor & 3) << 3)
            | (if st.confirmed.active { 1 << 5 } else { 0 })
            | (((st.confirmed.branch_idx + 1) & 7) << 6)
            | ((st.confirmed.sub_idx & 3) << 9)
            | (if st.other_open { 1 << 11 } else { 0 })
            | (if st.flag_open { 1 << 12 } else { 0 });
    }
    el
}
