// InlineDiff — Inline AI prose diff viewer with word-level accept/reject, active change bar, stepping, and undo.
// Direct pure-K port of upstream KUI `registry/src/components/inline_diff.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("inline-diff").

namespace kui_inline_diff;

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

let TWIN_SPARK_SVG: const u8[:] = "<path d=\"M8 1.75c.3 2.9 1.35 3.95 4.25 4.25-2.9.3-3.95 1.35-4.25 4.25C7.7 7.35 6.65 6.3 3.75 6 6.65 5.7 7.7 4.65 8 1.75Z\" fill=\"currentColor\"></path><path d=\"M12.5 10.25c.15 1.25.6 1.7 1.75 1.75-1.15.15-1.6.6-1.75 1.75-.15-1.15-.6-1.6-1.75-1.75 1.15-.05 1.6-.5 1.75-1.75Z\" fill=\"currentColor\" opacity=\"0.7\"></path>";
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let DEFAULT_ORIG: const u8[:] = "Hi everyone, the new dashboard is now available for all users. It loads a lot faster than before, and you can now export any report to CSV with just a single click. Let us know what you think!";
let DEFAULT_SUGG: const u8[:] = "Hi everyone, the new dashboard is now available for all users. It loads twice as fast, and you can now export any report to CSV in one click. Let us know what you think!";

enum DiffDecision {
    Pending,
    Accepted,
    Rejected,
}

enum DiffSegmentKind {
    Equal,
    Change,
}

struct DiffSegment {
    kind: DiffSegmentKind,
    text: u8[..96],
    remove: u8[..64],
    insert: u8[..64],
}

enum InlineDiffEvent {
    Decided,
    BulkDecided,
    Undone,
    Done,
    Reset,
}

struct ChangeSlot {
    remove: u8[..64],
    insert: u8[..64],
    decision: DiffDecision,
}

struct InlineDiff {
    label: u8[..64],
    active_change: i64,
    dec0: i64, // 0=Pending, 1=Accepted, 2=Rejected
    dec1: i64,
    prev_dec0: i64,
    prev_dec1: i64,
    has_undo: bool,
}

fn seg_equal(txt: const u8[:]) -> DiffSegment {
    var t: u8[..96] = []; t.append(txt);
    var r: u8[..64] = [];
    var ins: u8[..64] = [];
    DiffSegment { kind: DiffSegmentKind.Equal, text: t, remove: r, insert: ins }
}

fn seg_change(rem: const u8[:], ins_s: const u8[:]) -> DiffSegment {
    var t: u8[..96] = [];
    var r: u8[..64] = []; r.append(rem);
    var ins: u8[..64] = []; ins.append(ins_s);
    DiffSegment { kind: DiffSegmentKind.Change, text: t, remove: r, insert: ins }
}

fn default_segments() -> DiffSegment[..6] {
    // Exact word-level diff segments matching `diff_words(DEFAULT_ORIG, DEFAULT_SUGG)`
    var out: DiffSegment[..6] = [];
    out.push(seg_equal("Hi everyone, the new dashboard is now available for all users. It loads"));
    out.push(seg_change("a lot faster than before", "twice as fast"));
    out.push(seg_equal(", and you can now export any report to CSV"));
    out.push(seg_change("with just a single", "in one"));
    out.push(seg_equal("click. Let us know what you think!"));
    out
}

fn dec_from_i64(v: i64) -> DiffDecision {
    if v == 1 { return DiffDecision.Accepted; }
    if v == 2 { return DiffDecision.Rejected; }
    DiffDecision.Pending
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

fn append_words(ui: kui_ui::Ui&, flow: kui_ui::El, txt: const u8[:], col: kgpui::Hsla) -> kui_ui::El {
    var out = flow;
    var word: u8[..48] = [];
    for i in 0..txt.len {
        let ch = txt[i];
        if ch == ' ' {
            if word.len > 0 {
                out = out.child(kui_ui::text_el(ui, word).text_size(13.0).text_color(col).whitespace_nowrap());
                word.resize(0);
            }
        } else {
            word.push(ch);
        }
    }
    if word.len > 0 {
        out = out.child(kui_ui::text_el(ui, word).text_size(13.0).text_color(col).whitespace_nowrap());
    }
    out
}

fn render_inline_diff(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_st1 = kui_ui::eid_child(base, "idiff-st1");
    let eid_st2 = kui_ui::eid_child(base, "idiff-st2");
    let eid_chg0 = kui_ui::eid_child(base, "chg-pill-0");
    let eid_chg1 = kui_ui::eid_child(base, "chg-pill-1");
    let eid_pop_acc = kui_ui::eid_child(base, "pop-accept-btn");
    let eid_pop_rej = kui_ui::eid_child(base, "pop-reject-btn");
    let eid_prev = kui_ui::eid_child(base, "nav-prev");
    let eid_next = kui_ui::eid_child(base, "nav-next");
    let eid_rej_all = kui_ui::eid_child(base, "btn-reject-all");
    let eid_acc_all = kui_ui::eid_child(base, "btn-accept-all");
    let eid_undo = kui_ui::eid_child(base, "inline-undo-icon");
    let eid_done_undo = kui_ui::eid_child(base, "done-undo-btn");
    let eid_done_reset = kui_ui::eid_child(base, "done-reset-btn");

    // Retained state:
    // st1: int_val = packed decisions (dec0 + dec1*4), bool_val = has_undo, float_val = active_change (-1, 0, 1)
    // st2: int_val = packed prev_decisions (prev0 + prev1*4)
    var dec0: i64 = 0;
    var dec1: i64 = 0;
    var has_undo = false;
    var active_change: i64 = -1;
    var prev0: i64 = 0;
    var prev1: i64 = 0;
    {
        let s1 .= ui.state_of(eid_st1);
        if !s1.initialized {
            s1.initialized = true;
            s1.int_val = 0;
            s1.bool_val = false;
            s1.float_val = -1.0;
        }
        dec0 = s1.int_val % 4;
        dec1 = (s1.int_val / 4) % 4;
        has_undo = s1.bool_val;
        active_change = s1.float_val as i64;
    }
    {
        let s2 .= ui.state_of(eid_st2);
        if !s2.initialized {
            s2.initialized = true;
            s2.int_val = 0;
        }
        prev0 = s2.int_val % 4;
        prev1 = (s2.int_val / 4) % 4;
    }

    // Handle clicking a change pill: selects/focuses it (or accepts if already active!)
    if ui.was_clicked(eid_chg0) && dec0 == 0 {
        if active_change == 0 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec0 = 1;
            active_change = if dec1 == 0 { 1 } else { -1 };
        } else {
            active_change = 0;
        }
    }
    if ui.was_clicked(eid_chg1) && dec1 == 0 {
        if active_change == 1 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec1 = 1;
            active_change = if dec0 == 0 { 0 } else { -1 };
        } else {
            active_change = 1;
        }
    }

    // Per-change Accept / Reject action buttons
    if ui.was_clicked(eid_pop_acc) {
        let target = if active_change == 0 && dec0 == 0 { 0 } else if active_change == 1 && dec1 == 0 { 1 } else if dec0 == 0 { 0 } else if dec1 == 0 { 1 } else { -1 };
        if target == 0 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec0 = 1;
            active_change = if dec1 == 0 { 1 } else { -1 };
        } else if target == 1 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec1 = 1;
            active_change = if dec0 == 0 { 0 } else { -1 };
        }
    }
    if ui.was_clicked(eid_pop_rej) {
        let target = if active_change == 0 && dec0 == 0 { 0 } else if active_change == 1 && dec1 == 0 { 1 } else if dec0 == 0 { 0 } else if dec1 == 0 { 1 } else { -1 };
        if target == 0 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec0 = 2;
            active_change = if dec1 == 0 { 1 } else { -1 };
        } else if target == 1 {
            prev0 = dec0; prev1 = dec1; has_undo = true;
            dec1 = 2;
            active_change = if dec0 == 0 { 0 } else { -1 };
        }
    }

    // Stepping arrows
    if ui.was_clicked(eid_next) {
        if active_change == 0 && dec1 == 0 { active_change = 1; }
        else if active_change == 1 && dec0 == 0 { active_change = 0; }
        else if dec0 == 0 { active_change = 0; }
        else if dec1 == 0 { active_change = 1; }
        else { active_change = -1; }
    }
    if ui.was_clicked(eid_prev) {
        if active_change == 1 && dec0 == 0 { active_change = 0; }
        else if active_change == 0 && dec1 == 0 { active_change = 1; }
        else if dec1 == 0 { active_change = 1; }
        else if dec0 == 0 { active_change = 0; }
        else { active_change = -1; }
    }

    // Bulk Accept all / Reject all
    if ui.was_clicked(eid_acc_all) && (dec0 == 0 || dec1 == 0) {
        prev0 = dec0; prev1 = dec1; has_undo = true;
        if dec0 == 0 { dec0 = 1; }
        if dec1 == 0 { dec1 = 1; }
        active_change = -1;
    }
    if ui.was_clicked(eid_rej_all) && (dec0 == 0 || dec1 == 0) {
        prev0 = dec0; prev1 = dec1; has_undo = true;
        if dec0 == 0 { dec0 = 2; }
        if dec1 == 0 { dec1 = 2; }
        active_change = -1;
    }

    // Undo / Reset
    if (ui.was_clicked(eid_undo) || ui.was_clicked(eid_done_undo)) && has_undo {
        dec0 = prev0;
        dec1 = prev1;
        has_undo = false;
        active_change = -1;
    }
    if ui.was_clicked(eid_done_reset) {
        dec0 = 0;
        dec1 = 0;
        prev0 = 0;
        prev1 = 0;
        has_undo = false;
        active_change = -1;
    }

    // Save state
    {
        let s1 .= ui.state_of(eid_st1);
        s1.int_val = dec0 + dec1 * 4;
        s1.bool_val = has_undo;
        s1.float_val = active_change;
    }
    {
        let s2 .= ui.state_of(eid_st2);
        s2.int_val = prev0 + prev1 * 4;
    }

    let pending_cnt: i64 = (if dec0 == 0 { 1 } else { 0 }) + (if dec1 == 0 { 1 } else { 0 });
    let segments = default_segments();
    let decs: DiffDecision[2] = [dec_from_i64(dec0), dec_from_i64(dec1)];
    let chg_eids: u64[2] = [eid_chg0, eid_chg1];

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.card };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.075) };

    // Flowing paragraph with inline red deletions + green insertions
    var flow = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(4.0)
        .gap_y(4.0);

    var c_idx: i64 = 0;
    for si in 0..segments.len {
        let seg = segments[si];
        if seg.kind == DiffSegmentKind.Equal {
            flow = append_words(ui, flow, seg.text, p.ink);
        } else {
            let ci = c_idx;
            c_idx += 1;
            let dec = decs[ci];
            let ceid = chg_eids[ci];
            let is_active = dec == DiffDecision.Pending && (active_change == ci || ui.is_hovered(ceid));

            let del_bg = p.red.opacity(if is_active {
                if p.dark { 0.26 } else { 0.18 }
            } else if p.dark {
                0.16
            } else {
                0.10
            });
            let add_bg = p.green.opacity(if is_active {
                if p.dark { 0.26 } else { 0.20 }
            } else if p.dark {
                0.16
            } else {
                0.11
            });

            if dec == DiffDecision.Pending {
                var grp = kui_ui::div(ui)
                    .id_u64(ceid)
                    .cursor_pointer()
                    .rounded(4.5)
                    .when(active_change == ci) { it.border_1().border_color(p.focus.opacity(0.68)) }
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(3.0);

                if seg.remove.len > 0 {
                    grp = grp.child(
                        kui_ui::div(ui)
                            .px_pad(4.5)
                            .py_pad(1.0)
                            .rounded(4.0)
                            .bg(del_bg)
                            .child(kui_ui::text_el(ui, seg.remove).text_size(13.0).text_color(p.red_ink).whitespace_nowrap())
                    );
                }
                if seg.insert.len > 0 {
                    grp = grp.child(
                        kui_ui::div(ui)
                            .px_pad(4.5)
                            .py_pad(1.0)
                            .rounded(4.0)
                            .bg(add_bg)
                            .child(kui_ui::text_el(ui, seg.insert).text_size(13.0).font_medium().text_color(p.green_ink).whitespace_nowrap())
                    );
                }
                flow = flow.child(grp);
            } else if dec == DiffDecision.Accepted {
                flow = flow.child(
                    kui_ui::div(ui)
                        .px_pad(3.5)
                        .py_pad(0.5)
                        .rounded(4.0)
                        .bg(p.green_soft.opacity(0.55))
                        .flex_row()
                        .items_center()
                        .gap(3.0)
                        .child(kui::pro_svg(ui, SVG_CHECK, 11.5, 16.0, p.green_ink))
                        .child(kui_ui::text_el(ui, seg.insert).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                );
            } else {
                flow = append_words(ui, flow, seg.remove, p.ink);
            }
        }
    }

    // Inline active-hunk decision bar (opens cleanly when a pending change is selected via click or < / >)
    var body_col = kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, TWIN_SPARK_SVG, 14.0, 16.0, p.blue))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Suggested by AI · Make it shorter", "AI 改写建议 · 更精简"))
                        .text_size(12.0).text_color(p.muted).truncate()
                )
        )
        .child(flow);

    let show_hunk_bar = active_change >= 0 && pending_cnt > 0 && ((active_change == 0 && dec0 == 0) || (active_change == 1 && dec1 == 0));
    if show_hunk_bar {
        var hunk_lbl: u8[..32] = [];
        if ui.chinese {
            format(hunk_lbl, "修改建议 ", active_change + 1, " / 2");
        } else {
            format(hunk_lbl, "Suggestion ", active_change + 1, " of 2");
        }
        let acc_btn = kui_ui::div(ui)
            .id_u64(eid_pop_acc)
            .cursor_pointer()
            .h(25.0)
            .pl(8.0).pr(6.0)
            .rounded(6.0)
            .bg(p.primary)
            .hover_bg(p.primary.opacity(0.90))
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Accept", "接受")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
            .child(
                kui_ui::div(ui).h(15.0).px_pad(4.0).rounded(3.5).bg(kgpui::hsla(0.0, 0.0, 1.0, 0.20)).flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "Y").text_size(9.5).text_color(p.on_primary))
            );
        let rej_btn = kui_ui::div(ui)
            .id_u64(eid_pop_rej)
            .cursor_pointer()
            .h(25.0)
            .pl(8.0).pr(6.0)
            .rounded(6.0)
            .bg(if p.dark { kui_ui::rgb(0x28282c) } else { p.card })
            .hover_bg(p.chip_hover)
            .border_1().border_color(p.line_strong)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
            .child(
                kui_ui::div(ui).h(15.0).px_pad(4.0).rounded(3.5).bg(p.chip).flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "N").text_size(9.5).text_color(p.muted))
            );

        body_col = body_col.child(
            kui_ui::div(ui)
                .w_full()
                .mt(2.0)
                .px_pad(8.0)
                .py_pad(5.0)
                .rounded(8.0)
                .bg(if p.dark { kui_ui::rgb(0x222226) } else { p.subtle })
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, hunk_lbl).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(acc_btn)
                        .child(rej_btn)
                )
        );
    }

    // Footer bar: Pending toolbar vs "All changes reviewed"
    let anim_pend = (spring_val(ui, kui_ui::eid_child(base, "pend-n"), pending_cnt, 0.24, rm) + 0.5) as i64;
    var footer_inner = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0);

    if pending_cnt > 0 {
        var cnt_s: u8[..12] = [];
        format(cnt_s, anim_pend);
        let word_lbl: const u8[:] = if pending_cnt == 1 {
            kui::tr(ui, "suggestion", "处修改建议")
        } else {
            kui::tr(ui, "suggestions", "处修改建议")
        };

        var foot_left = kui_ui::div(ui).flex_row().items_center().gap(7.0)
            .child(
                kui_ui::div(ui).min_w(20.0).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip)
                    .flex_none().flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, cnt_s).text_size(12.0).font_medium().font_mono().text_color(p.ink))
            )
            .child(kui_ui::text_el(ui, word_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap());

        if has_undo {
            foot_left = foot_left.child(
                kui_ui::div(ui).id_u64(eid_undo).cursor_pointer().size(24.0).rounded(6.0).hover_bg(p.hover)
                    .flex_none().flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.5, p.muted))
            );
        }

        let nav_prev = kui_ui::div(ui).id_u64(eid_prev).cursor_pointer().size(24.0).rounded(6.0).hover_bg(p.hover)
            .flex_none().flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 12.5, p.muted));
        let nav_next = kui_ui::div(ui).id_u64(eid_next).cursor_pointer().size(24.0).rounded(6.0).hover_bg(p.hover)
            .flex_none().flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.5, p.muted));

        let rej_all = kui_ui::div(ui)
            .id_u64(eid_rej_all).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
            .bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
            .flex_none().flex_row().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Reject all", "全部拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

        let acc_all = kui_ui::div(ui)
            .id_u64(eid_acc_all).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
            .bg(p.primary).hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
            .flex_none().flex_row().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Accept all", "全部接受")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap());

        footer_inner = footer_inner
            .child(foot_left)
            .child(
                kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0).child(nav_prev).child(nav_next))
                    .child(rej_all)
                    .child(acc_all)
            );
    } else {
        var done_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if has_undo {
            done_right = done_right.child(
                kui_ui::div(ui)
                    .id_u64(eid_done_undo).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
                    .bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                    .flex_none().flex_row().items_center().gap(4.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.5, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        done_right = done_right.child(
            kui_ui::div(ui)
                .id_u64(eid_done_reset).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
                .hover_bg(p.hover).flex_none().flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
        );

        footer_inner = footer_inner
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(7.0)
                    .child(kui::pro_svg(ui, SVG_CHECK, 15.0, 16.0, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "All changes reviewed", "全部修改已审阅完成")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(done_right);
    }

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(504.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .flex_col()
        .child(body_col)
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_h(44.0)
                .pl(16.0).pr(10.0).py_pad(8.0)
                .border_t_1()
                .border_color(card_border)
                .flex_row()
                .items_center()
                .child(footer_inner)
        );

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_inline_diff(ui, "story-inline-diff")
}
