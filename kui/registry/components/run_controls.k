// RunControls — Unified agent composer and live run-control deck with streamed turn log,
// mid-answer steer pills, Stop / Resume / Retry / Dismiss controls, queued follow-up tray,
// Chat vs Act mode toggle, permission posture popover, and context-window fill ring.
// Source-level 1:1 port of KUI registry/src/components/run_controls.rs.

namespace kui_run_controls;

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

let STEER_CORNER_SVG: const u8[:] = "<path d=\"M4 3v2.1c0 2 0 3 .15 3.84.8 4.6 4.76 8.22 9.8 8.95.92.11 2.85.11 5.05.11m-2 3c.6-.59 3-2.16 3-3s-2.4-2.41-3-3\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let QUEUE_LINES_SVG: const u8[:] = "<path d=\"M18 18H6c-.94 0-1.41 0-1.71-.29C4 17.41 4 16.94 4 16s0-1.41.29-1.71C4.59 14 5.06 14 6 14h12c.94 0 1.41 0 1.71.29.29.3.29.77.29 1.71s0 1.41-.29 1.71c-.3.29-.77.29-1.71.29ZM4 10h16M4 6h16\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let STOP_SQUARE_SVG: const u8[:] = "<rect x=\"6\" y=\"6\" width=\"12\" height=\"12\" rx=\"3\" fill=\"currentColor\"></rect>";
let TAU: f32 = 6.28318530718;

fn perm_label(ui: kui_ui::Ui&, pm: i64) -> const u8[:] {
    if pm == 0 { return kui::tr(ui, "Ask first", "每次询问"); }
    if pm == 1 { return kui::tr(ui, "Auto-edit", "自动编辑"); }
    kui::tr(ui, "Full access", "完全权限")
}

fn perm_desc(ui: kui_ui::Ui&, pm: i64) -> const u8[:] {
    if pm == 0 {
        return kui::tr(ui, "Confirm before running commands or external tools", "执行命令或外部工具前均需确认");
    }
    if pm == 1 {
        return kui::tr(ui, "Apply file edits automatically; ask before network actions", "自动写入文件修改，网络与外部操作前询问");
    }
    kui::tr(ui, "Run commands, edits, and integrations without asking", "无需询问直接执行命令、编辑与外部集成")
}

fn build_words() -> const u8[:][..104] {
    var w: const u8[:][..104] = [];
    // Para 1 (35 words -> steer at 35)
    w.push("Day"); w.push("1"); w.push("–"); w.push("Alfama"); w.push("and"); w.push("Graça.");
    w.push("Start"); w.push("at"); w.push("the"); w.push("Miradouro"); w.push("da"); w.push("Senhora");
    w.push("do"); w.push("Monte"); w.push("before"); w.push("the"); w.push("crowds,"); w.push("then");
    w.push("walk"); w.push("down"); w.push("through"); w.push("Graça"); w.push("to"); w.push("a");
    w.push("late"); w.push("lunch"); w.push("at"); w.push("a"); w.push("tasca"); w.push("near");
    w.push("the"); w.push("Feira"); w.push("da"); w.push("Ladra."); w.push("\n");
    // Para 2 (12 words)
    w.push("Three"); w.push("days"); w.push("it"); w.push("is"); w.push("–"); w.push("the");
    w.push("market"); w.push("moves"); w.push("to"); w.push("Day"); w.push("1's"); w.push("afternoon."); w.push("\n");
    // Para 3 (27 words)
    w.push("Day"); w.push("2"); w.push("–"); w.push("Day"); w.push("trip"); w.push("to"); w.push("Setúbal.");
    w.push("Grilled"); w.push("cuttlefish"); w.push("by"); w.push("the"); w.push("harbour,"); w.push("a");
    w.push("boat"); w.push("out"); w.push("to"); w.push("the"); w.push("Arrábida"); w.push("coves,");
    w.push("and"); w.push("Moscatel"); w.push("tasting"); w.push("in"); w.push("Azeitão"); w.push("on");
    w.push("the"); w.push("way"); w.push("back."); w.push("\n");
    // Para 4 (23 words)
    w.push("Day"); w.push("3"); w.push("–"); w.push("Príncipe"); w.push("Real"); w.push("and"); w.push("Estrela.");
    w.push("Pastries"); w.push("at"); w.push("morning"); w.push("opening,"); w.push("independent"); w.push("bookshops,");
    w.push("a"); w.push("quiet"); w.push("garden"); w.push("stroll,"); w.push("and"); w.push("seafood");
    w.push("rice"); w.push("tucked"); w.push("off"); w.push("Rua"); w.push("das"); w.push("Flores.");
    w
}

fn queue_item_text(qi: i64) -> const u8[:] {
    if qi == 0 { return "Add a packing list for March weather"; }
    "Include transit times from Baixa"
}

fn render_run_controls(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let words = build_words();
    let total_words = words.len;

    // State layout:
    // st.int_val = packed: status (bits 0..3: 0=Running,1=Stopped,2=Error,3=Done,4=Idle),
    //              mode (bit 3: 0=Chat, 1=Act), perm (bits 4..6: 0..2), perm_open (bit 6),
    //              q_mask (bits 7..9: bit0=q1, bit1=q2), extra_steer (bit 9)
    // st.float_val = cursor_f
    // st.float_val2 = context_used (0.44..0.99)
    // st.clock.start_secs = last_frame_t
    var status: i64 = 0;
    var act_mode = true;
    var perm: i64 = 0;
    var perm_open = false;
    var q_mask: i64 = 1;
    var extra_steer = false;
    var cursor_f: f32 = 52.0;
    var ctx_used: f32 = 0.44;
    var last_t: f64 = now_t;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0 | (1 << 3) | (1 << 7); // Running, Act, AskFirst, q1 queued
            st.float_val = 52.0;
            st.float_val2 = 0.44;
            st.clock.start_secs = now_t;
        }
        let pk = st.int_val;
        status = pk & 7;
        act_mode = ((pk >> 3) & 1) != 0;
        perm = (pk >> 4) & 3;
        perm_open = ((pk >> 6) & 1) != 0;
        q_mask = (pk >> 7) & 3;
        extra_steer = ((pk >> 9) & 1) != 0;
        cursor_f = st.float_val;
        ctx_used = st.float_val2;
        last_t = st.clock.start_secs;
    }

    // Handle interactions
    let stop_eid = kui_ui::eid_child(base_eid, "round-stop");
    let resume_eid = kui_ui::eid_child(base_eid, "act-resume");
    let retry_eid = kui_ui::eid_child(base_eid, "act-retry");
    let dismiss_eid = kui_ui::eid_child(base_eid, "act-dismiss");
    let run_next_eid = kui_ui::eid_child(base_eid, "act-run-next");
    let chat_eid = kui_ui::eid_child(base_eid, "mode-chat");
    let act_eid = kui_ui::eid_child(base_eid, "mode-act");
    let perm_trig_eid = kui_ui::eid_child(base_eid, "perm-trig");
    let qsteer_eid = kui_ui::eid_child(base_eid, "quick-steer");
    let qadd_eid = kui_ui::eid_child(base_eid, "quick-queue");
    let sim_err_eid = kui_ui::eid_child(base_eid, "sim-err");

    if ui.was_clicked(stop_eid) && status == 0 { status = 1; }
    if ui.was_clicked(resume_eid) && (status == 1 || status == 2) {
        if (cursor_f as i64) >= total_words { cursor_f = 8.0; }
        status = 0;
        last_t = now_t;
    }
    if ui.was_clicked(retry_eid) {
        if status != 2 { cursor_f = 4.0; }
        status = 0;
        last_t = now_t;
    }
    if ui.was_clicked(dismiss_eid) {
        status = 4;
        cursor_f = 0.0;
    }
    if ui.was_clicked(sim_err_eid) {
        status = 2;
        if (cursor_f as i64) >= total_words { cursor_f = 56.0; }
    }
    if ui.was_clicked(run_next_eid) && q_mask != 0 {
        if (q_mask & 1) != 0 { q_mask -= 1; } else if (q_mask & 2) != 0 { q_mask -= 2; }
        status = 0;
        cursor_f = 6.0;
        ctx_used += 0.06;
        if ctx_used > 0.98 { ctx_used = 0.98; }
        last_t = now_t;
    }
    if ui.was_clicked(qsteer_eid) {
        extra_steer = true;
        ctx_used += 0.05;
        if ctx_used > 0.98 { ctx_used = 0.98; }
        if status != 0 { status = 0; last_t = now_t; }
    }
    if ui.was_clicked(qadd_eid) {
        q_mask = q_mask | 2;
    }
    for qi in 0..2 {
        let uqeid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "unq"), qi);
        if ui.was_clicked(uqeid) {
            let bit = 1 << qi;
            if (q_mask & bit) != 0 { q_mask -= bit; }
        }
    }
    if ui.was_clicked(chat_eid) { act_mode = false; perm_open = false; }
    if ui.was_clicked(act_eid) { act_mode = true; }
    if ui.was_clicked(perm_trig_eid) && act_mode { perm_open = !perm_open; }
    for pm in 0..3 {
        let peid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "perm-opt"), pm);
        if ui.was_clicked(peid) {
            perm = pm;
            perm_open = false;
        }
    }

    // Advance live word streaming
    if status == 0 && !rm {
        var dt = (now_t - last_t) as f32;
        if dt < 0.0 { dt = 0.0; }
        if dt > 0.10 { dt = 0.10; }
        cursor_f += dt * 7.5;
        if cursor_f >= total_words {
            cursor_f = total_words;
            status = 3; // Done
        } else {
            ui.request_animation_frame();
        }
    }
    last_t = now_t;

    {
        let st .= ui.state_of(base_eid);
        let m_bit = if act_mode { 1 } else { 0 };
        let po_bit = if perm_open { 1 } else { 0 };
        let es_bit = if extra_steer { 1 } else { 0 };
        st.int_val = (status & 7) | (m_bit << 3) | ((perm & 3) << 4) | (po_bit << 6) | ((q_mask & 3) << 7) | (es_bit << 9);
        st.float_val = cursor_f;
        st.float_val2 = ctx_used;
        st.clock.start_secs = last_t;
    }

    var shown_limit = cursor_f as i64;
    if shown_limit < 0 { shown_limit = 0; }
    if shown_limit > total_words { shown_limit = total_words; }
    let is_running = status == 0;

    // Conversation Log Body
    var log_box = kui_ui::div(ui).w_full().min_h(268.0).p(16.0).flex_col();
    if status == 4 {
        var idle_col = kui_ui::div(ui).w_full().min_h(230.0).px_pad(20.0)
            .flex_col().items_center().justify_center().gap(8.0)
            .child(kui::pro_agent_avatar(ui, "claude-travel", 24.0))
            .child(kui_ui::text_el(ui, "Trip planner").text_size(13.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Send a prompt below—or try one of your queued messages.", "在下方输入任务提示词，或直接运行排队中的下一条消息。")).text_size(12.5).text_color(p.muted));
        if q_mask != 0 {
            idle_col = idle_col.child(
                kui_ui::div(ui).id_u64(run_next_eid).role(kgpui::Role.Button).tab_index(0)
                    .mt(4.0).h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).cursor_pointer()
                    .flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.on_primary))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Run queued message", "运行排队消息")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
            );
        }
        log_box = log_box.child(idle_col);
    } else {
        // User prompt bubble
        log_box = log_box.child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).max_w(430.0).px_pad(12.0).py_pad(7.0).rounded(12.0)
                        .bg(p.subtle).border_1().border_color(p.line)
                        .child(kui_ui::text_el(ui, "Plan four days in Lisbon in March – good food, one day trip, nothing too touristy.").text_size(13.0).text_color(p.ink))
                )
        );

        // Agent header row
        var state_txt: u8[..48] = [];
        if status == 0 {
            state_txt.append(kui::tr(ui, "Writing · steered", "正在输出 · 已纠偏"));
        } else if status == 1 {
            state_txt.append(kui::tr(ui, "Stopped at ", "已停在第 "));
            state_txt.append(str(shown_limit));
            state_txt.append(kui::tr(ui, " words", " 词"));
        } else if status == 2 {
            state_txt.append(kui::tr(ui, "Connection dropped", "连接中断"));
        } else {
            state_txt.append(kui::tr(ui, "Done in 0:14", "完成耗时 0:14"));
        }

        let av_or_chk = if status == 3 {
            kui::pro_icon(ui, kui::ProIcon.Check, 16.0, p.green)
        } else {
            kui::pro_agent_avatar(ui, "claude-travel", 20.0)
        };
        log_box = log_box.child(
            kui_ui::div(ui).w_full().mt(12.0).flex_row().items_center().gap(8.0)
                .child(av_or_chk)
                .child(kui_ui::text_el(ui, "Trip planner").text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, state_txt).text_size(12.0).text_color(if status == 2 { p.red_ink } else { p.muted }).whitespace_nowrap())
        );

        // Streamed paragraphs + inline steer pill(s)
        var body = kui_ui::div(ui).w_full().pl(28.0).mt(6.0).flex_col().gap(6.0);
        var p_buf: u8[..280] = [];
        for wi in 0..shown_limit {
            if wi == 35 {
                if p_buf.len > 0 {
                    body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                    p_buf.resize(0);
                }
                body = body.child(
                    kui_ui::div(ui).flex_row()
                        .child(
                            kui_ui::div(ui).h(21.0).pl(6.0).pr(8.0).rounded(99.0).bg(p.accent_soft).flex_none()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_svg(ui, STEER_CORNER_SVG, 12.0, 24.0, p.blue))
                                .child(kui_ui::text_el(ui, "Keep it to three days").text_size(12.0).text_color(p.blue).whitespace_nowrap())
                        )
                );
            }
            if extra_steer && wi == 62 {
                if p_buf.len > 0 {
                    body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                    p_buf.resize(0);
                }
                body = body.child(
                    kui_ui::div(ui).flex_row()
                        .child(
                            kui_ui::div(ui).h(21.0).pl(6.0).pr(8.0).rounded(99.0).bg(p.accent_soft).flex_none()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_svg(ui, STEER_CORNER_SVG, 12.0, 24.0, p.blue))
                                .child(kui_ui::text_el(ui, "Prioritize seafood tascas").text_size(12.0).text_color(p.blue).whitespace_nowrap())
                        )
                );
            }
            let tok = words[wi];
            if tok.len == 1 && tok[0] == '\n' {
                if p_buf.len > 0 {
                    body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
                    p_buf.resize(0);
                }
            } else {
                if p_buf.len > 0 { p_buf.append(" "); }
                p_buf.append(tok);
            }
        }

        if p_buf.len > 0 || is_running {
            if is_running {
                var ca: f32 = 0.90;
                if !rm {
                    var cv = cos((now_t as f32) * TAU);
                    if cv < 0.0 { cv = -cv; }
                    ca = 0.45 + 0.50 * cv;
                }
                body = body.child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink)))
                        .child(kui_ui::div(ui).w(7.0).h(14.0).rounded(2.0).bg(p.ink.opacity(ca)).flex_none())
                );
            } else {
                body = body.child(kui_ui::text_el(ui, p_buf).text_size(13.0).text_color(p.ink));
            }
        }
        log_box = log_box.child(body);

        // After-row lifecycle recovery strip
        var after = kui_ui::div(ui).w_full().pl(28.0).mt(10.0).min_h(26.0).flex_row().items_center().justify_between().gap(8.0);
        if status == 0 {
            after = after
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(4.0).bg(p.subtle).border_1().border_color(p.line_strong).child(kui_ui::text_el(ui, "Esc").text_size(11.0).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "to stop", "停止输出")).text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).id_u64(sim_err_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(22.0).px_pad(7.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_none()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Simulate drop", "模拟中断")).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                );
        } else if status == 1 {
            after = after
                .child(kui_ui::text_el(ui, kui::tr(ui, "Paused mid-sentence—resume from the exact word", "已在词位暂停，可从当前词无缝续写")).text_size(12.0).text_color(p.muted).truncate())
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                        .child(
                            kui_ui::div(ui).id_u64(resume_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(9.0).rounded(6.0).bg(p.primary).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Play, 11.5, p.on_primary))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Resume", "继续")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(11.5).text_color(p.text).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(dismiss_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "忽略")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        )
                );
        } else if status == 2 {
            after = after
                .child(kui_ui::text_el(ui, "Stream connection dropped while generating Day 2").text_size(12.0).text_color(p.red_ink).truncate())
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                        .child(
                            kui_ui::div(ui).id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(9.0).rounded(6.0).bg(p.primary).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.on_primary))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry from here", "从断点重试")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(dismiss_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "关闭")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        )
                );
        } else {
            var wc_s: u8[..24] = [];
            wc_s.append(str(total_words));
            wc_s.append(kui::tr(ui, " words", " 词"));
            var d_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
            if q_mask != 0 {
                d_right = d_right.child(
                    kui_ui::div(ui).id_u64(run_next_eid).role(kgpui::Role.Button).tab_index(0)
                        .h(26.0).px_pad(9.0).rounded(6.0).bg(p.card).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Send Next queued", "发送排队消息")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                );
            }
            d_right = d_right.child(
                kui_ui::div(ui).id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
                    .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(4.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重新生成")).text_size(11.5).text_color(p.text).whitespace_nowrap())
            );
            after = after
                .child(kui_ui::text_el(ui, wc_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(d_right);
        }
        log_box = log_box.child(after);
    }

    // Composer Tray: Queued follow-up rows + Write card
    var tray = kui_ui::div(ui)
        .w_full().p(5.0).bg(p.tray).border_t_1().border_color(p.line)
        .flex_col().gap(4.0);

    if q_mask != 0 {
        var q_col = kui_ui::div(ui).w_full().px_pad(4.0).flex_col().gap(2.0);
        var q_num: i64 = 0;
        for qi in 0..2 {
            if (q_mask & (1 << qi)) == 0 { continue; }
            q_num += 1;
            let uqeid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "unq"), qi);
            let pos_s: const u8[:] = if q_num == 1 { kui::tr(ui, "Next", "下一条") } else { "#2" };
            q_col = q_col.child(
                kui_ui::div(ui).w_full().h(28.0).pl(6.0).pr(2.0).flex_row().items_center().gap(8.0)
                    .child(kui::pro_svg(ui, QUEUE_LINES_SVG, 13.0, 24.0, p.muted))
                    .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, queue_item_text(qi)).text_size(12.5).text_color(p.ink).truncate()))
                    .child(kui_ui::text_el(ui, pos_s).text_size(11.0).text_color(p.faint).whitespace_nowrap().flex_none())
                    .child(
                        kui_ui::div(ui).id_u64(uqeid).role(kgpui::Role.Button).tab_index(0)
                            .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_none()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, p.muted))
                    )
            );
        }
        tray = tray.child(q_col);
    }

    // Optional Permission Popover Menu (above footer controls)
    if perm_open && act_mode {
        var pm_col = kui_ui::div(ui)
            .w_full().p(4.0).rounded(9.0)
            .bg(if p.dark { kui_ui::rgb(0x1f1f23) } else { p.card })
            .border_1().border_color(p.line_strong)
            .flex_col().gap(2.0);
        for pm in 0..3 {
            let chk = perm == pm;
            let danger = pm == 2;
            let peid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "perm-opt"), pm);
            let ic = if danger { kui::ProIcon.Bolt } else if pm == 1 { kui::ProIcon.Sparkles } else { kui::ProIcon.Shield };
            let ic_col = if danger { p.red_ink } else { p.muted };
            var opt = kui_ui::div(ui)
                .id_u64(peid).role(kgpui::Role.Button).tab_index(0)
                .w_full().px_pad(8.0).py_pad(6.0).rounded(6.0)
                .bg(if chk { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(9.0)
                .child(kui::pro_icon(ui, ic, 14.0, ic_col))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, perm_label(ui, pm)).text_size(12.5).font_medium().text_color(if danger { p.red_ink } else { p.ink }))
                        .child(kui_ui::text_el(ui, perm_desc(ui, pm)).text_size(11.0).text_color(p.muted))
                );
            if chk {
                opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.5, if danger { p.red } else { p.primary }));
            }
            pm_col = pm_col.child(opt);
        }
        tray = tray.child(pm_col);
    }

    // Mode toggle (Chat | Act)
    var chat_tab = kui_ui::div(ui)
        .id_u64(chat_eid).role(kgpui::Role.Button).tab_index(0)
        .h(24.0).px_pad(10.0).rounded(5.0).cursor_pointer()
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Chat", "对话")).text_size(12.0).font_medium().text_color(if !act_mode { p.ink } else { p.muted }).whitespace_nowrap());
    if !act_mode { chat_tab = chat_tab.bg(p.card).border_1().border_color(p.line); }

    var act_tab = kui_ui::div(ui)
        .id_u64(act_eid).role(kgpui::Role.Button).tab_index(0)
        .h(24.0).px_pad(10.0).rounded(5.0).cursor_pointer()
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Act", "执行")).text_size(12.0).font_medium().text_color(if act_mode { p.ink } else { p.muted }).whitespace_nowrap());
    if act_mode { act_tab = act_tab.bg(p.card).border_1().border_color(p.line); }

    let mode_strip = kui_ui::div(ui)
        .p(2.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line).flex_none()
        .flex_row().items_center().gap(2.0)
        .child(chat_tab)
        .child(act_tab);

    // Permission button
    let is_full = act_mode && perm == 2;
    let p_fg = if is_full { p.red_ink } else { p.muted };
    let perm_btn = kui_ui::div(ui)
        .id_u64(perm_trig_eid).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(8.0).rounded(7.0)
        .hover_bg(if is_full { p.red_soft } else { p.hover })
        .opacity(if act_mode { 1.0 } else { 0.45 })
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, if perm == 2 { kui::ProIcon.Bolt } else { kui::ProIcon.Shield }, 13.5, p_fg))
        .child(kui_ui::text_el(ui, perm_label(ui, perm)).text_size(12.0).text_color(p_fg).whitespace_nowrap())
        .child(kui::pro_icon(ui, if perm_open && act_mode { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p_fg));

    // Context ring + round Stop/Send button
    let ctx_pct = (ctx_used * 100.0 + 0.5) as i64;
    let ctx_warn = ctx_used >= 0.80;
    let ring_col = if ctx_warn { p.orange } else { p.muted };
    var ctx_s: u8[..8] = [];
    ctx_s.append(str(ctx_pct));
    ctx_s.append("%");

    let round_btn = if is_running {
        kui_ui::div(ui)
            .id_u64(stop_eid).role(kgpui::Role.Button).tab_index(0)
            .size(28.0).rounded(99.0).bg(p.primary).cursor_pointer().flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_svg(ui, STOP_SQUARE_SVG, 13.0, 24.0, p.on_primary))
    } else {
        kui_ui::div(ui)
            .id_u64(retry_eid).role(kgpui::Role.Button).tab_index(0)
            .size(28.0).rounded(99.0).bg(p.primary).cursor_pointer().flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, p.on_primary))
    };

    let write_card = kui_ui::div(ui)
        .w_full().p(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
        .flex_col().gap(9.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::text_el(ui, if is_running {
                        kui::tr(ui, "Steer the agent, or queue what's next…", "中途引导当前回答，或排队下一条提问…")
                    } else {
                        kui::tr(ui, "Ask a follow-up or start a new turn…", "继续追问或发起新一轮任务…")
                    }).text_size(12.5).text_color(p.faint).truncate()
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                        .child(
                            kui_ui::div(ui).id_u64(qsteer_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(22.0).px_pad(7.0).rounded(5.0).bg(p.accent_soft).cursor_pointer().flex_none()
                                .flex_row().items_center().gap(3.0)
                                .child(kui::pro_svg(ui, STEER_CORNER_SVG, 11.0, 24.0, p.blue))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Steer", "纠偏")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(qadd_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(22.0).px_pad(7.0).rounded(5.0).bg(p.subtle).hover_bg(p.chip_hover).border_1().border_color(p.line).cursor_pointer().flex_none()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Queue ⌥↵", "排队 ⌥↵")).text_size(11.0).text_color(p.text).whitespace_nowrap())
                        )
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(mode_strip)
                        .child(perm_btn)
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                .child(kui::pro_progress_ring(ui, ctx_used, 16.0, ring_col))
                                .child(kui_ui::text_el(ui, ctx_s).text_size(11.5).text_color(if ctx_warn { p.orange } else { p.muted }).whitespace_nowrap())
                        )
                        .child(round_btn)
                )
        );
    tray = tray.child(write_card);

    let outer = kui_ui::div(ui)
        .w_full().max_w(530.0).rounded(11.0)
        .bg(p.card).border_1().border_color(p.line)
        .overflow_hidden().flex_col()
        .child(log_box)
        .child(tray);

    kui_ui::div(ui).w_full().flex_row().justify_center().child(outer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_run_controls(ui, "run-controls-demo")
}
