namespace kui_conflict_radar;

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
// ConflictRadar — Multi-branch coding-agent conflict matrix with horizontal
// PathBuilder overlap connectors + live pulse, interactive cell hover states,
// conflict file switcher tabs, resolution radio cards, and Merge/Reset flow.
// 1:1 port of upstream `registry/src/components/conflict_radar.rs`.
// ---------------------------------------------------------------------------

let RADAR_ICON_SVG: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"6.4\" stroke=\"currentColor\" stroke-width=\"1.3\" opacity=\"0.45\"></circle><circle cx=\"8\" cy=\"8\" r=\"3.3\" stroke=\"currentColor\" stroke-width=\"1.3\" opacity=\"0.7\"></circle><path d=\"M8 8 12.6 3.4\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\"></path><circle cx=\"11.2\" cy=\"10.6\" r=\"1.3\" fill=\"currentColor\"></circle>";

enum ConflictRadarEvent {
    Resolved,
    SelectedFile,
    MergeBranches,
    Reset,
}

enum RadarAgentStatus {
    Running,
    Done,
}

struct RadarAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    model: const u8[:] = "",
    seed: const u8[:] = "claude",
    status: RadarAgentStatus = RadarAgentStatus.Done,
}

struct RadarEdit {
    agent_idx: i64 = 0,
    line_start: i64 = 1,
    line_end: i64 = 1,
    summary: const u8[:] = "",
    summary_zh: const u8[:] = "",
}

struct RadarFile {
    dir_part: const u8[:] = "",
    file_part: const u8[:] = "",
    path: const u8[:] = "",
    edits: RadarEdit[..4] = [],
    has_conflict: bool = false,
    col_a: i64 = -1,
    col_b: i64 = -1,
}

struct ConflictRadar {
    id: const u8[:] = "conflict-radar",
    title: const u8[:] = "Parallel work",
    title_zh: const u8[:] = "多分支并行冲突雷达",
    agents: RadarAgent[..4] = [],
    files: RadarFile[..8] = [],
}

fn populate_default_radar(cr: ConflictRadar&) {
    cr.id = "conflict-radar";
    cr.title = "Parallel work";
    cr.title_zh = "多分支并行冲突雷达";
    cr.agents.clear();
    cr.agents.push(RadarAgent { id: "checkout", name: "Checkout", name_zh: "结账流", model: "Claude Sonnet · feat/checkout", seed: "claude", status: RadarAgentStatus.Done });
    cr.agents.push(RadarAgent { id: "stripe", name: "Stripe v2", name_zh: "Stripe v2", model: "GPT-6 Sol · feat/stripe-v2", seed: "gpt", status: RadarAgentStatus.Done });
    cr.agents.push(RadarAgent { id: "retries", name: "Retries", name_zh: "幂等重试", model: "Gemini 3.8 · feat/idempotent-retry", seed: "gemini", status: RadarAgentStatus.Done });

    cr.files.clear();

    // 0: src/checkout/payment.ts (conflict: Checkout L42-78 vs Stripe v2 L54-92)
    var f0 = RadarFile { dir_part: "src/checkout/", file_part: "payment.ts", path: "src/checkout/payment.ts", has_conflict: true, col_a: 0, col_b: 1 };
    f0.edits.push(RadarEdit {
        agent_idx: 0, line_start: 42, line_end: 78,
        summary: "Validates card intent client-side before confirming payment.",
        summary_zh: "在确认扣款前先于客户端校验支付意图状态与金额一致性。",
    });
    f0.edits.push(RadarEdit {
        agent_idx: 1, line_start: 54, line_end: 92,
        summary: "Delegates confirmation to Stripe PaymentElement and webhook callback.",
        summary_zh: "统一交由 Stripe PaymentElement 与服务端异步回调确认扣款。",
    });
    cr.files.push(f0);

    // 1: src/checkout/receipt.tsx (clean)
    var f1 = RadarFile { dir_part: "src/checkout/", file_part: "receipt.tsx", path: "src/checkout/receipt.tsx", has_conflict: false };
    f1.edits.push(RadarEdit { agent_idx: 0, line_start: 12, line_end: 46 });
    cr.files.push(f1);

    // 2: src/lib/stripe.ts (conflict: Stripe v2 L18-55 vs Retries L36-70)
    var f2 = RadarFile { dir_part: "src/lib/", file_part: "stripe.ts", path: "src/lib/stripe.ts", has_conflict: true, col_a: 1, col_b: 2 };
    f2.edits.push(RadarEdit {
        agent_idx: 1, line_start: 18, line_end: 55,
        summary: "Pins Stripe SDK API 2026-08 with typed idempotency headers.",
        summary_zh: "锁定 Stripe 2026-08 版协议并生成强类型幂等请求头。",
    });
    f2.edits.push(RadarEdit {
        agent_idx: 2, line_start: 36, line_end: 70,
        summary: "Wraps stripe.paymentIntents with jittered exponential backoff.",
        summary_zh: "为 paymentIntents 接口封装带随机抖动的指数退避重试层。",
    });
    cr.files.push(f2);

    // 3: tests/checkout.spec.ts (non-overlapping edits -> clean!)
    var f3 = RadarFile { dir_part: "tests/", file_part: "checkout.spec.ts", path: "tests/checkout.spec.ts", has_conflict: false };
    f3.edits.push(RadarEdit { agent_idx: 0, line_start: 10, line_end: 38 });
    f3.edits.push(RadarEdit { agent_idx: 2, line_start: 112, line_end: 154 });
    cr.files.push(f3);

    // 4: src/lib/retry.ts (clean)
    var f4 = RadarFile { dir_part: "src/lib/", file_part: "retry.ts", path: "src/lib/retry.ts", has_conflict: false };
    f4.edits.push(RadarEdit { agent_idx: 2, line_start: 1, line_end: 64 });
    cr.files.push(f4);

    // 5: package.json (clean)
    var f5 = RadarFile { dir_part: "", file_part: "package.json", path: "package.json", has_conflict: false };
    f5.edits.push(RadarEdit { agent_idx: 1, line_start: 14, line_end: 19 });
    cr.files.push(f5);
}

fn draw_conflict_connector(ui: kui_ui::Ui&, total_w: f32, col_w: f32, col_a: i64, col_b: i64, now: f32, line_c: kgpui::Hsla, glow_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let af: f32 = col_a;
    let bf: f32 = col_b;
    let x0 = (af + 0.5) * col_w;
    let x1 = (bf + 0.5) * col_w;
    let cy: f32 = 18.0;

    var base = kui_ui::PathBuilder { .. };
    base.move_to(kui_ui::point(x0, cy));
    base.line_to(kui_ui::point(x1, cy));
    base.stroke_into(dl, 1.8, line_c, false);

    let phase = 0.5 + 0.5 * sin(now * 2.2);
    let head = x0 + (x1 - x0) * phase;
    let gx0 = if head - 18.0 < x0 { x0 } else { head - 18.0 };
    let gx1 = if head + 18.0 > x1 { x1 } else { head + 18.0 };
    if gx1 > gx0 {
        var pulse_pb = kui_ui::PathBuilder { .. };
        pulse_pb.move_to(kui_ui::point(gx0, cy));
        pulse_pb.line_to(kui_ui::point(gx1, cy));
        pulse_pb.stroke_into(dl, 2.6, glow_c, false);
    }
    kui_ui::canvas_el(ui, total_w, 36.0, dl.vertices)
}

fn legend_pill(ui: kui_ui::Ui&, bg: kgpui::Hsla, edge: kgpui::Hsla, lbl: const u8[:], txt_c: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.5)
        .child(kui_ui::div(ui).w(11.0).h(6.0).rounded(3.0).bg(bg).border_1().border_color(edge))
        .child(kui_ui::text_el(ui, lbl).text_size(11.0).text_color(txt_c).whitespace_nowrap())
}

fn render(ui: kui_ui::Ui&, cr: ConflictRadar&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State bitfield:
    // bit 0: selected_conflict_slot (0 = file 0 payment.ts, 1 = file 2 stripe.ts)
    // bits 1..2: res_f0 (0=unresolved, 1=Checkout, 2=Stripe v2)
    // bits 3..4: res_f2 (0=unresolved, 1=Stripe v2, 2=Retries)
    // bit 5: merged
    let sid = kui_ui::eid_hash(str(cr.id, "_state"));
    var sel_slot: i64 = 0;
    var res_f0: i64 = 0;
    var res_f2: i64 = 0;
    var merged: bool = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        sel_slot = v & 1;
        res_f0 = (v >> 1) & 3;
        res_f2 = (v >> 3) & 3;
        merged = ((v >> 5) & 1) != 0;
    }

    let eid_merge = kui_ui::eid_hash(str(cr.id, "_merge"));
    let eid_reset = kui_ui::eid_hash(str(cr.id, "_reset"));
    let eid_ctab_0 = kui_ui::eid_hash(str(cr.id, "_ctab_0"));
    let eid_ctab_1 = kui_ui::eid_hash(str(cr.id, "_ctab_1"));
    let eid_frow_0 = kui_ui::eid_hash(str(cr.id, "_frow_0"));
    let eid_frow_2 = kui_ui::eid_hash(str(cr.id, "_frow_2"));
    let eid_way_a = kui_ui::eid_hash(str(cr.id, "_way_a"));
    let eid_way_b = kui_ui::eid_hash(str(cr.id, "_way_b"));

    var dirty = false;
    if ui.was_clicked(eid_ctab_0) || ui.was_clicked(eid_frow_0) { sel_slot = 0; dirty = true; }
    if ui.was_clicked(eid_ctab_1) || ui.was_clicked(eid_frow_2) { sel_slot = 1; dirty = true; }
    if ui.was_clicked(eid_way_a) {
        if sel_slot == 0 {
            res_f0 = 1;
            if res_f2 == 0 { sel_slot = 1; }
        } else {
            res_f2 = 1;
            if res_f0 == 0 { sel_slot = 0; }
        }
        merged = false;
        dirty = true;
    }
    if ui.was_clicked(eid_way_b) {
        if sel_slot == 0 {
            res_f0 = 2;
            if res_f2 == 0 { sel_slot = 1; }
        } else {
            res_f2 = 2;
            if res_f0 == 0 { sel_slot = 0; }
        }
        merged = false;
        dirty = true;
    }
    if ui.was_clicked(eid_merge) && res_f0 != 0 && res_f2 != 0 {
        merged = true;
        dirty = true;
    }
    if ui.was_clicked(eid_reset) {
        res_f0 = 0;
        res_f2 = 0;
        sel_slot = 0;
        merged = false;
        dirty = true;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (sel_slot & 1)
            | ((res_f0 & 3) << 1)
            | ((res_f2 & 3) << 3)
            | ((if merged { 1 } else { 0 }) << 5);
    }

    var unresolved_n: i64 = 0;
    if res_f0 == 0 { unresolved_n = unresolved_n + 1; }
    if res_f2 == 0 { unresolved_n = unresolved_n + 1; }
    let ready = !merged && unresolved_n == 0;

    // Header right action/status badge
    var action_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if merged {
        action_el = action_el
            .child(
                kui_ui::div(ui).h(26.0).px_pad(9.0).rounded(6.0).bg(p.green_soft).flex_row().items_center().gap(4.5)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Merged", "已合并分支")).text_size(11.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(eid_reset).h(26.0).px_pad(8.0).rounded(6.0).bg(p.chip).border_1().border_color(p.line).flex_row().items_center().gap(4.0).cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
    } else if ready {
        action_el = action_el.child(
            kui_ui::div(ui)
                .id_u64(eid_merge)
                .h(26.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(p.blue)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 11.5, kgpui::white()))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Merge branches", "合并分支")).text_size(11.5).font_medium().text_color(kgpui::white()).whitespace_nowrap())
        );
    } else {
        var rem_buf: u8[..32] = [];
        if is_zh {
            rem_buf.append(str("剩余 ", unresolved_n, " 处冲突待解"));
        } else if unresolved_n == 1 {
            rem_buf.append("1 conflict left");
        } else {
            rem_buf.append(str(unresolved_n, " conflicts left"));
        }
        action_el = action_el.child(
            kui_ui::div(ui).h(26.0).px_pad(9.0).rounded(6.0).bg(p.chip).border_1().border_color(p.line).flex_row().items_center()
                .child(kui_ui::text_el(ui, rem_buf).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }

    // Header
    let header = kui_ui::div(ui)
        .w_full()
        .h(50.0)
        .pl(15.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(9.0)
                .child(kui_ui::svg_el(ui, RADAR_ICON_SVG, 16.0, 16.0, p.accent_info))
                .child(kui_ui::text_el(ui, kui::tr(ui, cr.title, cr.title_zh)).text_size(13.5).font_semibold().text_color(p.strong))
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                .child(legend_pill(ui, p.blue.with_alpha(0.24), p.blue.with_alpha(0.55), kui::tr(ui, "Changed", "已改"), p.muted))
                .child(legend_pill(ui, p.orange.with_alpha(0.26), p.orange, kui::tr(ui, "Conflict", "冲突"), p.muted))
                .child(legend_pill(ui, p.green.with_alpha(0.24), p.green, kui::tr(ui, "Kept", "采纳"), p.muted))
                .child(action_el)
        );

    // Matrix Header Row
    let col_w: f32 = 104.0;
    let right_w: f32 = 312.0;

    var head_cols = kui_ui::div(ui).flex_none().w(right_w).h(34.0).flex_row();
    var ci: i64 = 0;
    while ci < cr.agents.len {
        let ag .= cr.agents[ci];
        head_cols = head_cols.child(
            kui_ui::div(ui)
                .w(col_w)
                .h(34.0)
                .border_l_1()
                .border_color(p.line)
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(5.5)
                .child(kui::pro_agent_avatar(ui, ag.seed, 17.0))
                .child(kui_ui::text_el(ui, kui::tr(ui, ag.name, ag.name_zh)).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
        );
        ci = ci + 1;
    }

    var matrix = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(34.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).px_pad(15.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "FILE", "变更文件")).text_size(10.5).font_semibold().text_color(p.muted))
                )
                .child(head_cols)
        );

    // Matrix File Rows
    var fi: i64 = 0;
    while fi < cr.files.len {
        let fl .= cr.files[fi];
        let chosen_code = if fi == 0 { res_f0 } else if fi == 2 { res_f2 } else { 0 };
        let kept_col: i64 = if fi == 0 {
            if chosen_code == 1 { 0 } else if chosen_code == 2 { 1 } else { -1 }
        } else if fi == 2 {
            if chosen_code == 1 { 1 } else if chosen_code == 2 { 2 } else { -1 }
        } else {
            -1
        };
        let is_open_conf = fl.has_conflict && chosen_code == 0;
        let is_settled = fl.has_conflict && chosen_code != 0;
        let is_selected = (fi == 0 && sel_slot == 0) || (fi == 2 && sel_slot == 1);

        var cells = kui_ui::div(ui).relative().flex_none().w(right_w).h(36.0).flex_row();
        if is_open_conf {
            cells = cells.child(
                kui_ui::div(ui).absolute().inset_0()
                    .child(draw_conflict_connector(ui, right_w, col_w, fl.col_a, fl.col_b, now, p.orange.with_alpha(0.62), p.amber_ink))
            );
        }

        var ag_i: i64 = 0;
        while ag_i < 3 {
            // Check if this agent edited this file
            var touched = false;
            var ei: i64 = 0;
            while ei < fl.edits.len {
                if fl.edits[ei].agent_idx == ag_i { touched = true; }
                ei = ei + 1;
            }
            let in_conf = fl.has_conflict && (ag_i == fl.col_a || ag_i == fl.col_b);

            var bw: f32 = 4.0;
            var bh: f32 = 4.0;
            var brad: f32 = 99.0;
            var bbg = p.chip_hover;
            var bedge = kgpui::transparent_black();

            if touched {
                bh = 8.0;
                brad = 4.0;
                if in_conf {
                    if kept_col < 0 {
                        bw = 32.0;
                        bbg = p.orange.with_alpha(0.24);
                        bedge = p.orange.with_alpha(0.70);
                    } else if kept_col == ag_i {
                        bw = 32.0;
                        bbg = p.green_soft;
                        bedge = p.green.with_alpha(0.60);
                    } else {
                        bw = 12.0;
                        bbg = p.chip_hover;
                    }
                } else {
                    bw = 32.0;
                    bbg = p.accent_soft;
                    bedge = p.blue.with_alpha(0.45);
                }
            }

            cells = cells.child(
                kui_ui::div(ui)
                    .w(col_w)
                    .h(36.0)
                    .border_l_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::div(ui).w(bw).h(bh).rounded(brad).bg(bbg).border_1().border_color(bedge))
            );
            ag_i = ag_i + 1;
        }

        let lead = if is_settled {
            kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.green)
        } else {
            kui_ui::div(ui).flex_none().size(6.0).rounded(999.0).bg(if is_open_conf { p.amber_ink } else { p.chip_hover })
        };

        var fname_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center();
        if fl.dir_part.len > 0 {
            fname_row = fname_row.child(kui_ui::text_el(ui, fl.dir_part).text_size(12.0).text_color(p.faint).whitespace_nowrap());
        }
        fname_row = fname_row.child(kui_ui::text_el(ui, fl.file_part).text_size(12.0).font_medium().text_color(if fl.has_conflict { p.strong } else { p.text }).whitespace_nowrap());

        let row_bg = if is_selected && is_open_conf {
            p.orange.with_alpha(if p.dark { 0.09 } else { 0.06 })
        } else if is_selected {
            p.select
        } else {
            kgpui::transparent_black()
        };

        var frow = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .border_t_1()
            .border_color(p.line)
            .bg(row_bg)
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).px_pad(15.0).flex_row().items_center().gap(8.0)
                    .child(lead)
                    .child(fname_row)
            )
            .child(cells);
        if fi == 0 { frow = frow.id_u64(eid_frow_0).cursor_pointer(); }
        if fi == 2 { frow = frow.id_u64(eid_frow_2).cursor_pointer(); }
        matrix = matrix.child(frow);
        fi = fi + 1;
    }

    // Bottom Resolution Picker
    let target_idx = if sel_slot == 0 { 0 } else { 2 };
    let tf .= cr.files[target_idx];
    let cur_choice = if sel_slot == 0 { res_f0 } else { res_f2 };
    let ed_a .= tf.edits[0];
    let ed_b .= tf.edits[1];
    let ag_a .= cr.agents[ed_a.agent_idx];
    let ag_b .= cr.agents[ed_b.agent_idx];

    let min_l = if ed_a.line_start < ed_b.line_start { ed_a.line_start } else { ed_b.line_start };
    let max_l = if ed_a.line_end > ed_b.line_end { ed_a.line_end } else { ed_b.line_end };
    var span_hdr: u8[..64] = [];
    span_hdr.append(str(tf.path, " · L", min_l, "–", max_l));

    var range_a: u8[..32] = [];
    range_a.append(str("L", ed_a.line_start, "–", ed_a.line_end, " (", ed_a.line_end - ed_a.line_start + 1, ")"));
    var range_b: u8[..32] = [];
    range_b.append(str("L", ed_b.line_start, "–", ed_b.line_end, " (", ed_b.line_end - ed_b.line_start + 1, ")"));

    let ctabs = kui_ui::div(ui)
        .flex_none()
        .p(2.0)
        .rounded(7.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(3.0)
        .child(
            kui_ui::div(ui).id_u64(eid_ctab_0).h(22.0).px_pad(7.5).rounded(5.5)
                .bg(if sel_slot == 0 { p.card } else { kgpui::transparent_black() })
                .border_1().border_color(if sel_slot == 0 { p.line_strong } else { kgpui::transparent_black() })
                .flex_row().items_center().gap(5.0).cursor_pointer()
                .child(if res_f0 != 0 { kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.green) } else { kui_ui::div(ui).size(5.5).rounded(999.0).bg(p.amber_ink) })
                .child(kui_ui::text_el(ui, "payment.ts").text_size(11.0).font_medium().text_color(if sel_slot == 0 { p.ink } else { p.muted }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(eid_ctab_1).h(22.0).px_pad(7.5).rounded(5.5)
                .bg(if sel_slot == 1 { p.card } else { kgpui::transparent_black() })
                .border_1().border_color(if sel_slot == 1 { p.line_strong } else { kgpui::transparent_black() })
                .flex_row().items_center().gap(5.0).cursor_pointer()
                .child(if res_f2 != 0 { kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.green) } else { kui_ui::div(ui).size(5.5).rounded(999.0).bg(p.amber_ink) })
                .child(kui_ui::text_el(ui, "stripe.ts").text_size(11.0).font_medium().text_color(if sel_slot == 1 { p.ink } else { p.muted }).whitespace_nowrap())
        );

    let kept_a = cur_choice == 1;
    let kept_b = cur_choice == 2;

    let way_a = kui_ui::div(ui)
        .id_u64(eid_way_a)
        .flex_1()
        .min_w(0.0)
        .p(11.0)
        .rounded(8.0)
        .bg(if kept_a { p.card } else { p.subtle })
        .border_1()
        .border_color(if kept_a { p.green.with_alpha(0.65) } else if ui.is_hovered(eid_way_a) { p.line_strong } else { p.line })
        .flex_col()
        .gap(6.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.5)
                        .child(kui::pro_agent_avatar(ui, ag_a.seed, 18.0))
                        .child(kui_ui::text_el(ui, kui::tr(ui, ag_a.name, ag_a.name_zh)).text_size(12.0).font_semibold().text_color(p.strong).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, range_a).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                        .child(if kept_a {
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.5).bg(p.green_soft).flex_row().items_center().gap(3.5)
                                .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.green))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Kept", "已选")).text_size(10.0).font_medium().text_color(p.green_ink).whitespace_nowrap())
                        } else {
                            kui_ui::div(ui).size(13.0).rounded(999.0).border_1().border_color(p.line_strong)
                        })
                )
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, ed_a.summary, ed_a.summary_zh)).text_size(11.5).text_color(p.text));

    let way_b = kui_ui::div(ui)
        .id_u64(eid_way_b)
        .flex_1()
        .min_w(0.0)
        .p(11.0)
        .rounded(8.0)
        .bg(if kept_b { p.card } else { p.subtle })
        .border_1()
        .border_color(if kept_b { p.green.with_alpha(0.65) } else if ui.is_hovered(eid_way_b) { p.line_strong } else { p.line })
        .flex_col()
        .gap(6.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.5)
                        .child(kui::pro_agent_avatar(ui, ag_b.seed, 18.0))
                        .child(kui_ui::text_el(ui, kui::tr(ui, ag_b.name, ag_b.name_zh)).text_size(12.0).font_semibold().text_color(p.strong).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, range_b).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                        .child(if kept_b {
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.5).bg(p.green_soft).flex_row().items_center().gap(3.5)
                                .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.green))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Kept", "已选")).text_size(10.0).font_medium().text_color(p.green_ink).whitespace_nowrap())
                        } else {
                            kui_ui::div(ui).size(13.0).rounded(999.0).border_1().border_color(p.line_strong)
                        })
                )
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, ed_b.summary, ed_b.summary_zh)).text_size(11.5).text_color(p.text));

    let picker = kui_ui::div(ui)
        .w_full()
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui).w_full().px_pad(15.0).pt(11.0).pb(8.0).flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Pick one implementation", "选择保留的修改方案")).text_size(12.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, span_hdr).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(ctabs)
        )
        .child(
            kui_ui::div(ui).w_full().px_pad(12.0).pb(12.0).flex_row().items_stretch().gap(8.0)
                .child(way_a)
                .child(way_b)
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(620.0)
        .rounded(11.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(matrix)
        .child(picker)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var cr = ConflictRadar { .. };
    populate_default_radar(cr);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, cr))
}
