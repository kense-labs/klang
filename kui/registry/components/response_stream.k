// ResponseStream — Live streamed agent response through every lifecycle state (Streaming, Stopped, Failed, Done)
// with steer/queued chips, fenced TypeScript code block, inline steer-bend divider, breathing blue caret,
// exact-word Continue/Retry recovery, and Copy/Regenerate completion footer.
// Source-level 1:1 port of KUI registry/src/components/response_stream.rs.

namespace kui_response_stream;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let STOP_ROUND_RECT_SVG: const u8[:] = "<path d=\"M5 9.5c0-2.12 0-3.18.66-3.84C6.32 5 7.38 5 9.5 5h5c2.12 0 3.18 0 3.84.66.66.66.66 1.72.66 3.84v5c0 2.12 0 3.18-.66 3.84-.66.66-1.72.66-3.84.66h-5c-2.12 0-3.18 0-3.84-.66C5 17.68 5 16.62 5 14.5v-5Z\" fill=\"currentColor\"></path>";
let BEND_ARROW_SVG: const u8[:] = "<path d=\"M4 3v3.5A4.5 4.5 0 0 0 8.5 11H18m-2.5-2.5L18 11l-2.5 2.5\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TAU: f32 = 6.28318530718;

// 0=Streaming, 1=Stopped, 2=Failed, 3=Done, 4=Dismissed
fn status_label(ui: kui_ui::Ui&, st: i64) -> const u8[:] {
    if st == 0 { return kui::tr(ui, "Streaming", "流式输出"); }
    if st == 1 { return kui::tr(ui, "Stopped", "手动暂停"); }
    if st == 2 { return kui::tr(ui, "Failed", "异常中断"); }
    kui::tr(ui, "Done", "已完成")
}

// Segment kinds: 0=word, 1=paragraph break, 2=code fence
struct SegItem {
    kind: i64,
    text: const u8[:],
}

fn build_segments() -> SegItem[..72] {
    var s: SegItem[..72] = [];
    // Para 1 (31 words)
    s.push(SegItem { kind: 0, text: "Roll" });
    s.push(SegItem { kind: 0, text: "the" });
    s.push(SegItem { kind: 0, text: "new" });
    s.push(SegItem { kind: 0, text: "billing" });
    s.push(SegItem { kind: 0, text: "page" });
    s.push(SegItem { kind: 0, text: "out" });
    s.push(SegItem { kind: 0, text: "in" });
    s.push(SegItem { kind: 0, text: "three" });
    s.push(SegItem { kind: 0, text: "steps." });
    s.push(SegItem { kind: 0, text: "First," });
    s.push(SegItem { kind: 0, text: "ship" });
    s.push(SegItem { kind: 0, text: "it" });
    s.push(SegItem { kind: 0, text: "behind" });
    s.push(SegItem { kind: 0, text: "a" });
    s.push(SegItem { kind: 0, text: "flag" });
    s.push(SegItem { kind: 0, text: "to" });
    s.push(SegItem { kind: 0, text: "the" });
    s.push(SegItem { kind: 0, text: "internal" });
    s.push(SegItem { kind: 0, text: "team" });
    s.push(SegItem { kind: 0, text: "for" });
    s.push(SegItem { kind: 0, text: "a" });
    s.push(SegItem { kind: 0, text: "week" });
    s.push(SegItem { kind: 0, text: "and" });
    s.push(SegItem { kind: 0, text: "watch" });
    s.push(SegItem { kind: 0, text: "the" });
    s.push(SegItem { kind: 0, text: "error" });
    s.push(SegItem { kind: 0, text: "rate" });
    s.push(SegItem { kind: 0, text: "and" });
    s.push(SegItem { kind: 0, text: "the" });
    s.push(SegItem { kind: 0, text: "time" });
    s.push(SegItem { kind: 0, text: "to" });
    s.push(SegItem { kind: 0, text: "first" });
    s.push(SegItem { kind: 0, text: "payment." });
    // Code fence (idx 33)
    s.push(SegItem { kind: 2, text: "const enabled = flags.check(\"billing_v2\", { orgId, cohort: \"canary_10\" });" });
    // Para 2 (15 words)
    s.push(SegItem { kind: 0, text: "Second," });
    s.push(SegItem { kind: 0, text: "ramp" });
    s.push(SegItem { kind: 0, text: "10%" });
    s.push(SegItem { kind: 0, text: "of" });
    s.push(SegItem { kind: 0, text: "self-serve" });
    s.push(SegItem { kind: 0, text: "workspaces" });
    s.push(SegItem { kind: 0, text: "while" });
    s.push(SegItem { kind: 0, text: "keeping" });
    s.push(SegItem { kind: 0, text: "one-click" });
    s.push(SegItem { kind: 0, text: "fallback" });
    s.push(SegItem { kind: 0, text: "to" });
    s.push(SegItem { kind: 0, text: "the" });
    s.push(SegItem { kind: 0, text: "legacy" });
    s.push(SegItem { kind: 0, text: "checkout" });
    s.push(SegItem { kind: 0, text: "route." });
    s.push(SegItem { kind: 1, text: "" });
    // Para 3 (15 words)
    s.push(SegItem { kind: 0, text: "Third," });
    s.push(SegItem { kind: 0, text: "promote" });
    s.push(SegItem { kind: 0, text: "to" });
    s.push(SegItem { kind: 0, text: "100%" });
    s.push(SegItem { kind: 0, text: "once" });
    s.push(SegItem { kind: 0, text: "48" });
    s.push(SegItem { kind: 0, text: "hours" });
    s.push(SegItem { kind: 0, text: "of" });
    s.push(SegItem { kind: 0, text: "renewal" });
    s.push(SegItem { kind: 0, text: "runs" });
    s.push(SegItem { kind: 0, text: "finish" });
    s.push(SegItem { kind: 0, text: "with" });
    s.push(SegItem { kind: 0, text: "zero" });
    s.push(SegItem { kind: 0, text: "failed" });
    s.push(SegItem { kind: 0, text: "charges." });
    s
}

fn chip_text(idx: i64) -> const u8[:] {
    if idx == 0 { return "Keep rollout behind flag billing_v2"; }
    if idx == 1 { return "Draft the customer migration email next"; }
    if idx == 2 { return "Include 5% canary error-budget threshold"; }
    "Keep rollback command to a single CLI line"
}

fn render_response_stream(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let segs = build_segments();
    let seg_len = segs.len;

    // State layout:
    // st.int_val = packed: status (bits 0..3: 0=Streaming,1=Stopped,2=Failed,3=Done,4=Dismissed),
    //              chip_mask (bits 3..7), steer_seq (bits 7..10), bend_pos (bits 10..17)
    // st.float_val = word_cursor_f (smooth advancing float!)
    // st.clock.start_secs = last_frame_secs
    // st.clock2.start_secs = copied_at_secs
    // st.bool_val = has_copied
    var status: i64 = 0;
    var chip_mask: i64 = 3; // default chips c1 (Steer) & c2 (Queued) visible
    var steer_seq: i64 = 0;
    var bend_pos: i64 = 0;
    var cursor_f: f32 = 31.0;
    var last_t: f64 = now_t;
    var copied_t: f64 = 0.0;
    var has_copied = false;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0 | (3 << 3); // Streaming + initial 2 chips
            st.float_val = 31.0;
            st.clock.start_secs = now_t;
            st.clock2.start_secs = 0.0;
            st.bool_val = false;
        }
        let pk = st.int_val;
        status = pk & 7;
        chip_mask = (pk >> 3) & 15;
        steer_seq = (pk >> 7) & 7;
        bend_pos = (pk >> 10) & 127;
        cursor_f = st.float_val;
        last_t = st.clock.start_secs;
        copied_t = st.clock2.start_secs;
        has_copied = st.bool_val;
    }

    // Lifecycle tabs
    for s in 0..4 {
        let teid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "st-tab"), s);
        if ui.was_clicked(teid) {
            status = s;
            if s == 0 {
                if (cursor_f as i64) >= seg_len { cursor_f = 8.0; }
                last_t = now_t;
            } else if s == 1 {
                if (cursor_f as i64) >= seg_len || (cursor_f as i64) == 0 { cursor_f = 32.0; }
            } else if s == 2 {
                if (cursor_f as i64) >= seg_len { cursor_f = 40.0; }
            } else if s == 3 {
                cursor_f = seg_len;
            }
        }
    }

    // Inject steer button
    let add_steer_eid = kui_ui::eid_child(base_eid, "add-steer");
    if ui.was_clicked(add_steer_eid) {
        let slot = 2 + (steer_seq % 2);
        steer_seq = (steer_seq + 1) % 4;
        chip_mask = chip_mask | (1 << slot);
        var bp = cursor_f as i64;
        if bp < 4 { bp = 4; }
        if bp > seg_len - 1 { bp = seg_len - 1; }
        bend_pos = bp;
    }

    // Remove chips
    for ci in 0..4 {
        let rceid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rm-chip"), ci);
        if ui.was_clicked(rceid) {
            let bit = 1 << ci;
            if (chip_mask & bit) != 0 { chip_mask -= bit; }
        }
    }

    // Footer buttons
    let stop_eid = kui_ui::eid_child(base_eid, "stop-btn");
    let cont_eid = kui_ui::eid_child(base_eid, "cont-btn");
    let retry_eid = kui_ui::eid_child(base_eid, "retry-btn");
    let dismiss_eid = kui_ui::eid_child(base_eid, "dismiss-btn");
    let restore_eid = kui_ui::eid_child(base_eid, "restore-btn");
    let copy_eid = kui_ui::eid_child(base_eid, "copy-btn");
    let regen_eid = kui_ui::eid_child(base_eid, "regen-btn");

    if ui.was_clicked(stop_eid) { status = 1; }
    if ui.was_clicked(cont_eid) {
        if (cursor_f as i64) >= seg_len { cursor_f = 28.0; }
        status = 0;
        last_t = now_t;
    }
    if ui.was_clicked(retry_eid) {
        if (cursor_f as i64) >= seg_len { cursor_f = 4.0; }
        status = 0;
        last_t = now_t;
    }
    if ui.was_clicked(dismiss_eid) { status = 4; }
    if ui.was_clicked(restore_eid) || ui.was_clicked(regen_eid) {
        status = 0;
        cursor_f = 3.0;
        last_t = now_t;
    }
    if ui.was_clicked(copy_eid) {
        has_copied = true;
        copied_t = now_t;
    }

    // Advance live streaming cursor
    if status == 0 && !rm {
        var dt = (now_t - last_t) as f32;
        if dt < 0.0 { dt = 0.0; }
        if dt > 0.10 { dt = 0.10; }
        cursor_f += dt * 8.5;
        if cursor_f >= seg_len {
            cursor_f = seg_len;
            status = 3; // Done
        } else {
            ui.request_animation_frame();
        }
    }
    last_t = now_t;

    let copy_fresh = has_copied && (now_t - copied_t) < 2.2;
    if copy_fresh && !rm { ui.request_animation_frame(); }
    if has_copied && !copy_fresh { has_copied = false; }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = (status & 7) | ((chip_mask & 15) << 3) | ((steer_seq & 7) << 7) | ((bend_pos & 127) << 10);
        st.float_val = cursor_f;
        st.clock.start_secs = last_t;
        st.clock2.start_secs = copied_t;
        st.bool_val = has_copied;
    }

    var limit = cursor_f as i64;
    if limit < 1 { limit = 1; }
    if limit > seg_len { limit = seg_len; }
    let is_streaming = status == 0;

    // Lifecycle controls bar
    var seg_strip = kui_ui::div(ui)
        .p(2.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    for s in 0..4 {
        let sel = status == s;
        let teid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "st-tab"), s);
        var tab = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(25.0).px_pad(9.0).rounded(6.0).cursor_pointer()
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, status_label(ui, s)).text_size(12.0).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap());
        if sel { tab = tab.bg(p.card).border_1().border_color(p.line); }
        seg_strip = seg_strip.child(tab);
    }

    let inject_btn = kui_ui::div(ui)
        .id_u64(add_steer_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0).px_pad(9.0).rounded(7.0)
        .bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.5, p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Inject steer", "插入引导胶囊")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let controls_bar = kui_ui::div(ui)
        .w_full().mb(12.0)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(seg_strip)
        .child(inject_btn);

    // User Prompt Bubble
    let prompt_row = kui_ui::div(ui)
        .w_full().mb(12.0).flex_row().justify_end()
        .child(
            kui_ui::div(ui).max_w(450.0).px_pad(12.0).py_pad(8.0)
                .rounded(12.0).bg(p.card).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, "How should we roll out the new billing page?").text_size(13.0).text_color(p.ink))
        );

    var main_col = kui_ui::div(ui)
        .w_full().max_w(548.0).flex_col()
        .child(controls_bar)
        .child(prompt_row);

    if status == 4 {
        let restore_btn = kui_ui::div(ui)
            .id_u64(restore_eid).role(kgpui::Role.Button).tab_index(0)
            .h(28.0).px_pad(10.0).rounded(7.0)
            .bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
            .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, p.ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Stream again", "重新流式生成")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        main_col = main_col.child(
            kui_ui::div(ui).w_full().p(16.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Partial response dismissed.", "已移除未完成的流式回答。")).text_size(12.5).text_color(p.muted))
                .child(restore_btn)
        );
        return kui_ui::div(ui).w_full().py_pad(14.0).flex_row().justify_center().child(main_col);
    }

    // Steer & Queued Chips above answer
    var card = kui_ui::div(ui)
        .w_full().p(18.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col();

    if chip_mask != 0 {
        var chips_col = kui_ui::div(ui).w_full().mb(12.0).flex_col().gap(4.0);
        for ci in 0..4 {
            if (chip_mask & (1 << ci)) == 0 { continue; }
            let is_queued = ci == 1;
            let b_txt: const u8[:] = if is_queued { kui::tr(ui, "Next", "下一条") } else { kui::tr(ui, "Steer", "实时引导") };
            let b_bg = if is_queued { p.chip } else { p.accent_soft };
            let b_fg = if is_queued { p.text } else { p.blue };
            let rceid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rm-chip"), ci);

            chips_col = chips_col.child(
                kui_ui::div(ui).w_full().h(28.0).pl(6.0).pr(4.0).rounded(7.0)
                    .bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(b_bg).flex_none()
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, b_txt).text_size(11.5).font_medium().text_color(b_fg).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                            .child(kui_ui::text_el(ui, chip_text(ci)).text_size(12.5).text_color(p.text).truncate())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(rceid).role(kgpui::Role.Button).tab_index(0)
                            .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_none()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, p.muted))
                    )
            );
        }
        card = card.child(chips_col);
    }

    // Header: avatar + Atlas + state label
    let state_lbl: const u8[:] = if status == 0 {
        kui::tr(ui, "Writing", "正在输出")
    } else if status == 1 {
        kui::tr(ui, "Stopped", "已暂停")
    } else if status == 2 {
        kui::tr(ui, "Failed", "输出中断")
    } else {
        ""
    };
    let state_col = if status == 2 { p.red_ink } else { p.muted };

    var head = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(8.0)
        .child(kui::pro_agent_avatar(ui, "claude-atlas", 20.0))
        .child(kui_ui::text_el(ui, "Atlas").text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap());
    if state_lbl.len > 0 {
        head = head.child(kui_ui::text_el(ui, state_lbl).text_size(12.0).text_color(state_col).whitespace_nowrap());
    }
    card = card.child(head);

    // Body: streamed paragraphs + optional steer bend + code fence + breathing caret
    var body = kui_ui::div(ui).w_full().pl(28.0).mt(8.0).flex_col().gap(8.0);
    var p_buf: u8[..320] = [];
    for idx in 0..limit {
        if bend_pos > 0 && idx == bend_pos {
            if p_buf.len > 0 {
                body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                p_buf.resize(0);
            }
            let b_note = chip_text(2 + ((steer_seq + 1) % 2));
            body = body.child(
                kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().gap(6.0)
                    .child(kui::pro_svg(ui, BEND_ARROW_SVG, 12.0, 24.0, p.blue))
                    .child(kui_ui::text_el(ui, b_note).text_size(11.5).text_color(p.muted).truncate())
                    .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line_strong))
            );
        }
        let seg = segs[idx];
        if seg.kind == 0 {
            if p_buf.len > 0 { p_buf.append(" "); }
            p_buf.append(seg.text);
        } else if seg.kind == 1 {
            if p_buf.len > 0 {
                body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                p_buf.resize(0);
            }
        } else if seg.kind == 2 {
            if p_buf.len > 0 {
                body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                p_buf.resize(0);
            }
            body = body.child(
                kui_ui::div(ui).w_full().px_pad(12.0).py_pad(9.0).rounded(8.0)
                    .bg(p.subtle).border_1().border_color(p.line)
                    .flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, "ts").text_size(11.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, seg.text).text_size(12.0).text_color(p.ink))
            );
        }
    }

    if p_buf.len > 0 || is_streaming {
        if is_streaming {
            var breathe: f32 = 0.90;
            if !rm {
                var cv = cos(((now_t as f32) / 1.1) * TAU);
                if cv < 0.0 { cv = -cv; }
                breathe = 0.38 + 0.57 * cv;
            }
            body = body.child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink)))
                    .child(kui_ui::div(ui).w(2.0).h(15.0).rounded(1.0).bg(p.blue.opacity(breathe)).flex_none())
            );
        } else {
            body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
        }
    }

    // Cut line for Stopped or Failed
    if status == 1 {
        var cut_s: u8[..48] = [];
        cut_s.append(kui::tr(ui, "Stopped at ", "已暂停于第 "));
        cut_s.append(str(limit));
        cut_s.append(kui::tr(ui, " words", " 词"));
        body = body.child(
            kui_ui::div(ui).w_full().h(16.0).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, cut_s).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line))
        );
    } else if status == 2 {
        var cut_s: u8[..48] = [];
        cut_s.append(kui::tr(ui, "Interrupted at ", "异常中断于第 "));
        cut_s.append(str(limit));
        cut_s.append(kui::tr(ui, " words", " 词"));
        body = body
            .child(
                kui_ui::div(ui).w_full().h(16.0).flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, cut_s).text_size(11.5).text_color(p.red_ink).whitespace_nowrap())
                    .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.red.opacity(0.28)))
            )
            .child(kui_ui::text_el(ui, "Upstream model stream dropped (HTTP 502) — partial output preserved.").text_size(12.0).text_color(p.text));
    }
    card = card.child(body);

    // Footer action row
    let btn_surf = if p.dark { kui_ui::rgb(0x2c2c2f) } else { p.card };
    var foot = kui_ui::div(ui).w_full().pl(28.0).mt(10.0).min_h(28.0).flex_row().items_center().gap(6.0);
    if status == 0 {
        foot = foot.child(
            kui_ui::div(ui)
                .id_u64(stop_eid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(6.0)
                .bg(btn_surf).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                .cursor_pointer().flex_none()
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_svg(ui, STOP_ROUND_RECT_SVG, 13.0, 24.0, p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(18.0).px_pad(5.0).rounded(4.0).bg(p.subtle).border_1().border_color(p.line).flex_none()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, "Esc").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
        );
    } else if status == 1 {
        foot = foot
            .child(
                kui_ui::div(ui).id_u64(cont_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Continue", "从断点继续")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(dismiss_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(9.0).rounded(7.0).hover_bg(p.hover)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "移除")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
            );
    } else if status == 2 {
        foot = foot
            .child(
                kui_ui::div(ui).id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "从断点重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(dismiss_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(9.0).rounded(7.0).hover_bg(p.hover)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "移除")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
            );
    } else {
        foot = foot
            .child(
                kui_ui::div(ui).id_u64(copy_eid).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, if copy_fresh { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 14.0, if copy_fresh { p.green_ink } else { p.muted }))
            )
            .child(
                kui_ui::div(ui).id_u64(regen_eid).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 14.0, p.muted))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "6.4s · 182 tokens", "6.4s · 182 Tokens")).text_size(12.0).text_color(p.muted).ml(6.0).whitespace_nowrap());
    }
    card = card.child(foot);
    main_col = main_col.child(card);

    if copy_fresh {
        main_col = main_col.child(
            kui_ui::div(ui).mt(8.0).child(kui::pro_toast_banner(ui, kui::tr(ui, "Copied answer to clipboard", "已复制回答至剪贴板"), p.green))
        );
    }

    kui_ui::div(ui).w_full().py_pad(14.0).flex_row().justify_center().child(main_col)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_response_stream(ui, "response-stream-demo")
}
