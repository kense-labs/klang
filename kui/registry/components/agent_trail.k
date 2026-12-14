namespace kui_agent_trail;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// ---------------------------------------------------------------------------
// AgentTrail — Compact live step trail with circular tool medallions,
// S-curved PathBuilder substep branch wire with traveling light pulse,
// collapsible substeps, and inline gated-step approval drawer.
// 1:1 port of upstream `registry/src/components/agent_trail.rs`.
// ---------------------------------------------------------------------------

let FAIL_MARK_SVG: const u8[:] = "<path d=\"M5.5 5.5L10.5 10.5M10.5 5.5L5.5 10.5\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\"></path>";
let PAUSE_MARK_SVG: const u8[:] = "<path d=\"M6.4 5.4V10.6M9.6 5.4V10.6\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\"></path>";
let DASH_MARK_SVG: const u8[:] = "<path d=\"M5.3 8H10.7\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\"></path>";

enum TrailStepState {
    Pending,
    Running,
    Done,
    Failed,
    Declined,
}

enum TrailSubstepState {
    Pending,
    Running,
    Done,
    Failed,
}

struct TrailSubstep {
    id: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    meta: const u8[:] = "",
    state: TrailSubstepState = TrailSubstepState.Pending,
}

struct TrailStep {
    id: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    app: const u8[:] = "github",
    state: TrailStepState = TrailStepState.Pending,
    status_lbl: const u8[:] = "",
    status_zh: const u8[:] = "",
    secs: i64 = 0,
    gate: bool = false,
    ask: const u8[:] = "",
    ask_zh: const u8[:] = "",
    substeps: TrailSubstep[..8] = [],
}

struct TrailAgent {
    id: const u8[:] = "claude",
    name: const u8[:] = "Claude Code",
}

enum AgentTrailEvent {
    StepToggled,
    GateApproved,
    GateDeclined,
    SubstepsFoldToggled,
}

struct VisibleSubstepItem {
    is_summary: bool = false,
    substep_idx: i64 = 0,
    hidden_count: i64 = 0,
}

struct AgentTrail {
    id: const u8[:] = "agent-trail",
    title: const u8[:] = "Fix the checkout crash",
    title_zh: const u8[:] = "修复结算页崩溃",
    agent: TrailAgent = TrailAgent { .. },
    steps: TrailStep[..8] = [],
    expanded_step_idx: i64 = 3,
    gate_drawer_open: bool = false,
    show_all_substeps: bool = false,
}

fn populate_default_trail(tr_st: AgentTrail&) {
    tr_st.id = "agent-trail";
    tr_st.title = "Fix the checkout crash";
    tr_st.title_zh = "修复结算页崩溃";
    tr_st.agent = TrailAgent { id: "claude", name: "Claude Code" };
    tr_st.expanded_step_idx = 3;
    tr_st.gate_drawer_open = false;
    tr_st.show_all_substeps = false;
    tr_st.steps.clear();

    tr_st.steps.push(TrailStep {
        id: "read",
        title: "Read the bug report",
        title_zh: "阅读缺陷报告",
        app: "linear",
        state: TrailStepState.Done,
        secs: 8,
    });
    tr_st.steps.push(TrailStep {
        id: "repro",
        title: "Reproduce the crash",
        title_zh: "复现结算页崩溃",
        app: "vercel",
        state: TrailStepState.Done,
        secs: 34,
    });
    tr_st.steps.push(TrailStep {
        id: "isolate",
        title: "Isolate null cart state",
        title_zh: "定位空购物车边界状态",
        app: "github",
        state: TrailStepState.Done,
        secs: 19,
    });

    var patch_step = TrailStep {
        id: "patch",
        title: "Patch the checkout form",
        title_zh: "修补结算表单逻辑",
        app: "github",
        state: TrailStepState.Running,
        status_lbl: "Testing",
        status_zh: "测试中",
        secs: 24,
    };
    patch_step.substeps.push(TrailSubstep {
        id: "sub1",
        title: "Found the empty-cart case",
        title_zh: "定位空购物车触发分支",
        meta: "cart.ts:142",
        state: TrailSubstepState.Done,
    });
    patch_step.substeps.push(TrailSubstep {
        id: "sub2",
        title: "Added a guard and 2 tests",
        title_zh: "补充空值守卫与 2 项测试",
        meta: "+18 −3",
        state: TrailSubstepState.Done,
    });
    patch_step.substeps.push(TrailSubstep {
        id: "sub3",
        title: "Running the test suite",
        title_zh: "运行回归测试套件",
        meta: "182/214",
        state: TrailSubstepState.Running,
    });
    tr_st.steps.push(patch_step);

    tr_st.steps.push(TrailStep {
        id: "pr",
        title: "Open a pull request",
        title_zh: "发起合并请求",
        app: "github",
        state: TrailStepState.Pending,
        gate: true,
        ask: "Open PR #482 against main – 3 files, 214 tests passing",
        ask_zh: "向 main 分支发起 PR #482 —— 涉及 3 个文件，214 项测试通过",
    });
}

fn draw_running_ring(ui: kui_ui::Ui&, size: f32, col: kgpui::Hsla, angle: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = size * 0.5;
    let cy = size * 0.5;
    let r = size * 0.42;

    var base = kui_ui::PathBuilder { .. };
    base.add_circle(cx, cy, r, 22);
    base.stroke_into(dl, 1.4, col.with_alpha(0.22), true);

    var arc = kui_ui::PathBuilder { .. };
    var i: i64 = 0;
    while i <= 16 {
        let fi: f32 = i;
        let a = angle + (fi / 16.0) * 3.5;
        let px = cx + cos(a) * r;
        let py = cy + sin(a) * r;
        if i == 0 { arc.move_to(kui_ui::point(px, py)); } else { arc.line_to(kui_ui::point(px, py)); }
        i = i + 1;
    }
    arc.stroke_into(dl, 1.8, col, false);
    kui_ui::canvas_el(ui, size, size, dl.vertices)
}

fn draw_amber_gate_ring(ui: kui_ui::Ui&, size: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = size * 0.5;
    let cy = size * 0.5;
    let r = size * 0.42;
    let two_pi: f32 = 6.2831853;
    var seg: i64 = 0;
    while seg < 8 {
        let sf: f32 = seg;
        let a0 = (sf / 8.0) * two_pi;
        let a1 = a0 + (two_pi / 8.0) * 0.56;
        var pb = kui_ui::PathBuilder { .. };
        var k: i64 = 0;
        while k <= 4 {
            let kf: f32 = k;
            let a = a0 + (kf / 4.0) * (a1 - a0);
            let px = cx + cos(a) * r;
            let py = cy + sin(a) * r;
            if k == 0 { pb.move_to(kui_ui::point(px, py)); } else { pb.line_to(kui_ui::point(px, py)); }
            k = k + 1;
        }
        pb.stroke_into(dl, 1.5, col, false);
        seg = seg + 1;
    }
    kui_ui::canvas_el(ui, size, size, dl.vertices)
}

fn draw_substep_branch_canvas(ui: kui_ui::Ui&, n_subs: i64, now: f32, rail_c: kgpui::Hsla, pulse_c: kgpui::Hsla, running_idx: i64) -> kui_ui::El {
    let row_h: f32 = 26.0;
    let nf: f32 = n_subs;
    let h = nf * row_h + 6.0;
    let w: f32 = 34.0;
    let main_x: f32 = 11.0;
    let sub_x: f32 = 24.0;

    var dl = kui_ui::DrawList { .. };

    // Faint continuous main spine passing behind substeps
    var spine = kui_ui::PathBuilder { .. };
    spine.move_to(kui_ui::point(main_x, 0.0));
    spine.line_to(kui_ui::point(main_x, h));
    spine.stroke_into(dl, 1.35, rail_c.with_alpha(0.45), false);

    // S-curved branch wire from main_x into sub_x, descending to last substep
    let last_y = (nf - 0.5) * row_h + 2.0;
    var branch = kui_ui::PathBuilder { .. };
    branch.move_to(kui_ui::point(main_x, 0.0));
    branch.cubic_to(
        kui_ui::point(main_x, 10.0),
        kui_ui::point(sub_x, 4.0),
        kui_ui::point(sub_x, 14.0),
    );
    branch.line_to(kui_ui::point(sub_x, last_y));
    branch.stroke_into(dl, 1.4, pulse_c.with_alpha(0.42), false);

    // Traveling fading light pulse along the substep rail toward running substep
    if running_idx >= 0 {
        let rf: f32 = running_idx;
        let target_y = (rf + 0.5) * row_h + 2.0;
        let phase = now * 0.72 - floor(now * 0.72);
        let py = 14.0 + (target_y - 14.0) * phase;

        var trail = kui_ui::PathBuilder { .. };
        trail.move_to(kui_ui::point(sub_x, if py - 14.0 < 14.0 { 14.0 } else { py - 14.0 }));
        trail.line_to(kui_ui::point(sub_x, py));
        trail.stroke_into(dl, 2.2, pulse_c.with_alpha(0.85 * (1.0 - 0.3 * phase)), false);

        // Arrival bloom ring at running substep
        let bloom = 0.5 + 0.5 * sin(now * 4.0);
        var ring = kui_ui::PathBuilder { .. };
        ring.add_circle(sub_x, target_y, 4.2 + 2.2 * bloom, 16);
        ring.stroke_into(dl, 1.2, pulse_c.with_alpha(0.35 * (1.0 - 0.5 * bloom)), true);
    }

    // Substep node dots on sub_x
    var i: i64 = 0;
    while i < n_subs {
        let fi: f32 = i;
        let cy = (fi + 0.5) * row_h + 2.0;
        let dot_c = if i < running_idx || running_idx < 0 { rail_c } else if i == running_idx { pulse_c } else { rail_c.with_alpha(0.5) };
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(sub_x, cy, if i == running_idx { 3.2 } else { 2.5 }, 14);
        dot.fill_into(dl, dot_c);
        i = i + 1;
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(ui: kui_ui::Ui&, tr_st: AgentTrail&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;

    // State bitfield:
    // bit 0: substeps_expanded (default 1)
    // bit 1: gate_drawer_open (default 1 so user immediately sees/can toggle it, or 0 until clicked)
    // bits 2..3: pr_gate_state (0=Pending/NeedsApproval, 1=Approved/Done, 2=Declined)
    let sid = kui_ui::eid_hash(str(tr_st.id, "_state"));
    let sid_clk = kui_ui::eid_hash(str(tr_st.id, "_clk"));

    var subs_open: bool = true;
    var gate_open: bool = true;
    var pr_decision: i64 = 0;
    var t0: f32 = now;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 1 | (1 << 1);
        }
        subs_open = (r.int_val & 1) != 0;
        gate_open = ((r.int_val >> 1) & 1) != 0;
        pr_decision = (r.int_val >> 2) & 3;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized {
            rc.initialized = true;
            rc.float_val = now;
        }
        t0 = rc.float_val;
    }

    let eid_toggle_subs = kui_ui::eid_hash(str(tr_st.id, "_toggle_subs"));
    let eid_toggle_gate = kui_ui::eid_hash(str(tr_st.id, "_toggle_gate"));
    let eid_approve = kui_ui::eid_hash(str(tr_st.id, "_approve"));
    let eid_decline = kui_ui::eid_hash(str(tr_st.id, "_decline"));
    let eid_reset = kui_ui::eid_hash(str(tr_st.id, "_reset"));

    var dirty = false;
    if ui.was_clicked(eid_toggle_subs) {
        subs_open = !subs_open;
        dirty = true;
    }
    if ui.was_clicked(eid_toggle_gate) {
        gate_open = !gate_open;
        dirty = true;
    }
    if ui.was_clicked(eid_approve) {
        pr_decision = 1;
        gate_open = false;
        dirty = true;
    }
    if ui.was_clicked(eid_decline) {
        pr_decision = 2;
        gate_open = false;
        dirty = true;
    }
    if ui.was_clicked(eid_reset) {
        pr_decision = 0;
        subs_open = true;
        gate_open = true;
        dirty = true;
    }
    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (if subs_open { 1 } else { 0 })
            | ((if gate_open { 1 } else { 0 }) << 1)
            | ((pr_decision & 3) << 2);
    }

    // Apply live state to PR gate step
    if pr_decision == 1 {
        tr_st.steps[4].state = TrailStepState.Done;
        tr_st.steps[4].secs = 3;
        tr_st.steps[3].state = TrailStepState.Done;
        tr_st.steps[3].substeps[2].state = TrailSubstepState.Done;
        tr_st.steps[3].substeps[2].meta = "214/214";
    } else if pr_decision == 2 {
        tr_st.steps[4].state = TrailStepState.Declined;
    }

    // Count done steps
    var done_count: i64 = 0;
    var ci: i64 = 0;
    while ci < tr_st.steps.len {
        if tr_st.steps[ci].state == TrailStepState.Done {
            done_count = done_count + 1;
        }
        ci = ci + 1;
    }
    let done_f: f32 = done_count;
    let total_f: f32 = tr_st.steps.len;
    let frac = if total_f > 0.0 { done_f / total_f } else { 0.0 };

    let live_patch_s: i64 = 24 + ((now - t0) as i64);
    let spin_angle = now * 4.2;

    var ratio_buf: u8[..24] = [];
    ratio_buf.append(str(done_count, "/", tr_st.steps.len));

    let hdr_bar_c = if pr_decision == 1 { p.green } else if pr_decision == 2 { p.muted } else { p.blue };

    // Header
    var hdr = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(13.0)
        .border_b_1()
        .border_color(p.line)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .child(kui_ui::div(ui).flex_none().child(kui::pro_agent_avatar(ui, tr_st.agent.id, 24.0)))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, tr_st.title, tr_st.title_zh)).text_size(13.5).font_semibold().text_color(p.strong))
                                .child(kui_ui::text_el(ui, tr_st.agent.name).text_size(11.0).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, ratio_buf).text_size(11.5).font_semibold().text_color(p.ink).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_reset)
                                .flex_none()
                                .size(24.0)
                                .rounded(6.0)
                                .bg(if ui.is_hovered(eid_reset) { p.hover } else { p.chip })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.muted))
                        )
                )
        )
        .child(kui::pro_spring_bar(ui, frac, hdr_bar_c, 4.0));

    // Steps body
    var body = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).flex_col().gap(0.0);

    var idx: i64 = 0;
    while idx < tr_st.steps.len {
        let step .= tr_st.steps[idx];
        let is_last = idx == tr_st.steps.len - 1;
        let is_done = step.state == TrailStepState.Done;
        let is_running = step.state == TrailStepState.Running;
        let is_declined = step.state == TrailStepState.Declined;
        let is_gated_pending = step.gate && step.state == TrailStepState.Pending;
        let has_subs = step.substeps.len > 0;

        // Medallion / status glyph (22x22)
        var medallion = kui_ui::div(ui)
            .relative()
            .flex_none()
            .size(22.0)
            .rounded(999.0)
            .bg(if is_done { p.green.with_alpha(0.14) } else if is_declined { p.chip } else if is_gated_pending { p.amber.with_alpha(0.12) } else { p.chip })
            .flex_row()
            .items_center()
            .justify_center();

        if is_running {
            medallion = medallion
                .child(kui::pro_app_tile(ui, step.app, 14.0))
                .child(kui_ui::div(ui).absolute().inset_0().child(draw_running_ring(ui, 22.0, p.blue, spin_angle)));
        } else if is_gated_pending {
            medallion = medallion
                .child(kui::pro_app_tile(ui, step.app, 13.0))
                .child(kui_ui::div(ui).absolute().inset_0().child(draw_amber_gate_ring(ui, 22.0, p.amber)));
        } else if is_done {
            medallion = medallion.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green));
        } else if is_declined {
            medallion = medallion.child(kui_ui::svg_el(ui, DASH_MARK_SVG, 14.0, 16.0, p.muted));
        } else {
            medallion = medallion.child(kui::pro_app_tile(ui, step.app, 14.0));
        }

        // Right metadata (duration / status pill / chevron)
        var right_meta = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if is_running {
            var live_s_buf: u8[..16] = [];
            live_s_buf.append(str(live_patch_s, "s"));
            right_meta = right_meta
                .child(
                    kui_ui::div(ui)
                        .px_pad(6.5)
                        .py_pad(1.5)
                        .rounded(999.0)
                        .bg(p.blue.with_alpha(0.13))
                        .child(kui_ui::text_el(ui, kui::tr(ui, step.status_lbl, step.status_zh)).text_size(10.0).font_medium().text_color(p.blue).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, live_s_buf).text_size(11.0).text_color(p.blue).whitespace_nowrap());
        } else if is_gated_pending {
            right_meta = right_meta.child(
                kui_ui::div(ui)
                    .px_pad(7.0)
                    .py_pad(2.0)
                    .rounded(999.0)
                    .bg(p.amber.with_alpha(0.15))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待您确认")).text_size(10.5).font_medium().text_color(p.amber).whitespace_nowrap())
            );
        } else if is_declined {
            right_meta = right_meta.child(
                kui_ui::div(ui)
                    .px_pad(7.0)
                    .py_pad(2.0)
                    .rounded(999.0)
                    .bg(p.chip)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Declined", "已拒绝")).text_size(10.5).text_color(p.muted).whitespace_nowrap())
            );
        } else if is_done {
            var s_buf: u8[..16] = [];
            s_buf.append(str(step.secs, "s"));
            right_meta = right_meta.child(kui_ui::text_el(ui, s_buf).text_size(11.0).text_color(p.faint).whitespace_nowrap());
        }

        if has_subs {
            right_meta = right_meta.child(kui::pro_icon(ui, if subs_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.muted));
        }

        var row_hdr = kui_ui::div(ui)
            .w_full()
            .py_pad(5.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_row()
                    .items_center()
                    .gap(9.0)
                    .child(medallion)
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, step.title, step.title_zh))
                            .text_size(12.5)
                            .font_medium()
                            .text_color(if is_running || is_gated_pending { p.strong } else if is_declined { p.muted } else { p.ink })
                    )
            )
            .child(right_meta);

        if has_subs {
            row_hdr = row_hdr.id_u64(eid_toggle_subs).cursor_pointer();
        } else if is_gated_pending {
            row_hdr = row_hdr.id_u64(eid_toggle_gate).cursor_pointer();
        }

        body = body.child(row_hdr);

        // Substeps S-curved branch block
        if has_subs && subs_open {
            var run_sub_idx: i64 = -1;
            var sbi: i64 = 0;
            while sbi < step.substeps.len {
                if step.substeps[sbi].state == TrailSubstepState.Running {
                    run_sub_idx = sbi;
                }
                sbi = sbi + 1;
            }
            var subs_list = kui_ui::div(ui).flex_1().min_w(0.0).flex_col();
            var j: i64 = 0;
            while j < step.substeps.len {
                let sub .= step.substeps[j];
                let sub_run = sub.state == TrailSubstepState.Running;
                subs_list = subs_list.child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(26.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, sub.title, sub.title_zh))
                                .text_size(11.5)
                                .text_color(if sub_run { p.strong } else { p.muted })
                        )
                        .child(
                            kui_ui::text_el(ui, sub.meta)
                                .text_size(10.5)
                                .text_color(if sub_run { p.blue } else { p.faint })
                                .whitespace_nowrap()
                        )
                );
                j = j + 1;
            }

            body = body.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_start()
                    .gap(4.0)
                    .child(draw_substep_branch_canvas(ui, step.substeps.len, now, p.green, p.blue, run_sub_idx))
                    .child(subs_list)
            );
        } else if !is_last {
            // Simple vertical rail connector between top-level steps
            let rc = if is_done { p.green.with_alpha(0.36) } else { p.line };
            body = body.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(10.0)
                    .child(kui_ui::div(ui).w(1.5).h(10.0).bg(rc))
            );
        }

        // Inline gate approval drawer
        if is_gated_pending && gate_open {
            let drawer = kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .p(11.0)
                .rounded(9.0)
                .bg(p.amber.with_alpha(0.08))
                .border_1()
                .border_color(p.amber.with_alpha(0.28))
                .flex_col()
                .gap(9.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Shield, 12.0, p.amber))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs your approval", "等待您的审批")).text_size(11.5).font_semibold().text_color(p.amber))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, step.ask, step.ask_zh)).text_size(12.0).text_color(p.ink))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_end()
                        .gap(7.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_decline)
                                .flex_none()
                                .px_pad(11.0)
                                .py_pad(5.0)
                                .rounded(7.0)
                                .bg(if ui.is_hovered(eid_decline) { p.hover } else { p.card })
                                .border_1()
                                .border_color(p.line)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Decline", "拒绝")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_approve)
                                .flex_none()
                                .px_pad(12.0)
                                .py_pad(5.0)
                                .rounded(7.0)
                                .bg(p.blue)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(11.5).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                        )
                );
            body = body.child(drawer);
        }

        idx = idx + 1;
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(420.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(hdr)
        .child(body)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var tr_st = AgentTrail { .. };
    populate_default_trail(tr_st);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, tr_st))
}
