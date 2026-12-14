// AgentHandoff — Assistant-to-human handoff conversation with transfer states, collapsible summary, and inline composer.
// Source-to-source pure-K port of KUI `registry/src/components/agent_handoff.rs` & `extra_story/agent_handoff.rs`.

namespace kui_agent_handoff;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.editor;

enum HandoffStage {
    Assistant,
    Transferring,
    Connected,
    Unavailable,
    Resolved,
}

enum HandoffAuthor {
    Customer,
    Assistant,
    Agent,
}

struct HandoffMessage {
    id: u8[..24] = [],
    author: HandoffAuthor = HandoffAuthor.Customer,
    text_en: u8[..192] = [],
    text_zh: u8[..192] = [],
    custom_text: bool = false,
    time: u8[..16] = [],
    after_handoff: bool = false,
}

struct HandoffField {
    name_en: u8[..32] = [],
    name_zh: u8[..32] = [],
    val_en: u8[..48] = [],
    val_zh: u8[..48] = [],
}

struct HandoffSummary {
    issue_en: u8[..96] = [],
    issue_zh: u8[..96] = [],
    fields: HandoffField[..4] = [],
}

enum AgentHandoffEvent {
    Request,
    Cancel,
    Send,
    CancelSend,
}

struct RequestGate {
    serial: u64 = 0,
    has_active: bool = false,
    active: u64 = 0,
}

fn gate_begin(g: RequestGate&) -> u64 {
    g.serial += 1;
    g.has_active = true;
    g.active = g.serial;
    g.serial
}

fn gate_cancel(g: RequestGate&) -> bool {
    if !g.has_active { return false; }
    g.has_active = false;
    true
}

fn gate_settle(g: RequestGate&, ticket: u64) -> bool {
    if g.has_active && g.active == ticket {
        g.has_active = false;
        return true;
    }
    false
}

root struct AgentHandoff {
    initialized: bool = false,
    unavailable_scenario: bool = false,
    assistant_model: u8[..32] = [],
    summary: HandoffSummary = HandoffSummary {},
    messages: HandoffMessage[>..] = [],
    stage: HandoffStage = HandoffStage.Assistant,
    agent_en: u8[..24] = [],
    agent_zh: u8[..24] = [],
    has_error: bool = false,
    summary_open: bool = true,
    summary_motion: kui_ui::Slide = kui_ui::Slide {},
    transfer: RequestGate = RequestGate {},
    transfer_started_at: f64 = 0.0,
    sending: RequestGate = RequestGate {},
    has_send_error: bool = false,
    composer: kui::Editor = kui::Editor { id: 0, .. },
    msg_seq: i64 = 10,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 96) { dst.push(s[i]); }
}
fn set_u8_192(dst: u8[..192]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 192) { dst.push(s[i]); }
}

fn push_msg(st: AgentHandoff&, id: const u8[:], author: HandoffAuthor, en: const u8[:], zh: const u8[:], custom: bool, after: bool) {
    for i in 0..st.messages.len {
        if st.messages[i].id == id { return; }
    }
    var m = HandoffMessage { author: author, custom_text: custom, after_handoff: after };
    set_u8_24(m.id, id);
    set_u8_192(m.text_en, en);
    set_u8_192(m.text_zh, zh);
    st.messages.push(m);
}

fn reset_scenario(st: AgentHandoff&, unavailable: bool) {
    st.initialized = true;
    st.unavailable_scenario = unavailable;
    set_u8_32(st.assistant_model, "Claude Sonnet 5.5");
    set_u8_24(st.agent_en, "");
    set_u8_24(st.agent_zh, "");
    st.stage = HandoffStage.Assistant;
    st.has_error = false;
    st.has_send_error = false;
    st.summary_open = true;
    st.summary_motion.reset(1.0);
    st.transfer = RequestGate {};
    st.sending = RequestGate {};

    var sum = HandoffSummary {};
    set_u8_96(sum.issue_en, "A customer needs help with an order.");
    set_u8_96(sum.issue_zh, "客户需要订单方面的帮助。");
    var f0 = HandoffField {};
    set_u8_32(f0.name_en, "Request");
    set_u8_32(f0.name_zh, "请求");
    set_u8_48(f0.val_en, "Talk to support");
    set_u8_48(f0.val_zh, "联系支持");
    sum.fields.push(f0);
    st.summary = sum;

    st.messages.resize(0);
    push_msg(
        st, "one", HandoffAuthor.Customer,
        "My desk arrived with a cracked leg. What should I do?",
        "书桌送到时有一条腿裂了。我该怎么处理？",
        false, false
    );
    push_msg(
        st, "two", HandoffAuthor.Assistant,
        "I found your order. I can share the damage report with a support specialist so you won't have to repeat these details.",
        "我已找到订单。可以把损坏情况转交给客服，你无需重复说明。",
        false, false
    );
    st.composer = kui::editor_new("handoff-composer", kui::InputMode.Single, "Write a message…");
}

fn request_human(st: AgentHandoff&, now: f64) {
    if st.stage != HandoffStage.Assistant && st.stage != HandoffStage.Unavailable { return; }
    if st.transfer.has_active { return; }
    let _ = gate_begin(st.transfer);
    st.transfer_started_at = now;
    st.stage = HandoffStage.Transferring;
    st.has_error = false;
}

fn cancel_transfer(st: AgentHandoff&) {
    if gate_cancel(st.transfer) {
        st.stage = HandoffStage.Assistant;
    }
}

fn submit_message(st: AgentHandoff&) {
    if st.stage == HandoffStage.Resolved { return; }
    let raw = kui::text_value(st.composer);
    var start: i64 = 0;
    var end: i64 = raw.len;
    while start < end && (raw[start] == ' ' || raw[start] == '\t' || raw[start] == '\n') { start += 1; }
    while end > start && (raw[end - 1] == ' ' || raw[end - 1] == '\t' || raw[end - 1] == '\n') { end -= 1; }
    if end <= start { return; }
    let trimmed = raw[start..end];
    st.msg_seq += 1;
    let after = st.stage != HandoffStage.Assistant;
    push_msg(st, str("message-", st.msg_seq), HandoffAuthor.Customer, trimmed, trimmed, true, after);
    kui::set_text(st.composer, "");
    st.has_send_error = false;
}

fn render_message(ui: kui_ui::Ui&, m: const HandoffMessage&, st: const AgentHandoff&, p: kui::Paint, rad: f32) -> kui_ui::El {
    let own = m.author == HandoffAuthor.Customer;
    let author_name: const u8[:] = if m.author == HandoffAuthor.Customer {
        kui::tr(ui, "You", "你")
    } else if m.author == HandoffAuthor.Assistant {
        kui::tr(ui, "Assistant", "智能助手")
    } else {
        kui::tr(ui, st.agent_en, st.agent_zh)
    };

    var meta = kui_ui::div(ui).min_h(24.0).flex().items_center().gap(6.0);
    if m.author == HandoffAuthor.Assistant {
        meta = meta.child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 14.0, p.secondary));
        meta = meta.child(kui_ui::text_el(ui, str(author_name, " ", st.assistant_model)).text_size(12.0).text_color(p.secondary));
    } else {
        meta = meta.child(kui_ui::text_el(ui, author_name).text_size(12.0).text_color(p.secondary));
    }

    let body_text: const u8[:] = if m.custom_text {
        m.text_en
    } else {
        kui::tr(ui, m.text_en, m.text_zh)
    };

    var col = kui_ui::div(ui).w_full().flex().flex_col().gap(3.0);
    if own { col = col.items_end(); } else { col = col.items_start(); }
    col.child(meta)
        .child(
            kui_ui::div(ui).max_w(440.0).py_pad(8.0).px_pad(12.0).rounded(rad)
                .bg(if own { p.bright } else { p.tray })
                .child(kui_ui::text_el(ui, body_text).text_size(13.5).text_color(if own { p.inverse } else { p.ink }))
        )
}

fn render(st: AgentHandoff&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !st.initialized { reset_scenario(st, false); }

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();

    if st.stage == HandoffStage.Transferring && st.transfer.has_active {
        if now - st.transfer_started_at >= 1.2 {
            let ticket = st.transfer.active;
            if gate_settle(st.transfer, ticket) {
                if st.unavailable_scenario {
                    st.stage = HandoffStage.Unavailable;
                    st.has_error = true;
                } else {
                    set_u8_24(st.agent_en, "Maya");
                    set_u8_24(st.agent_zh, "小林");
                    st.stage = HandoffStage.Connected;
                    push_msg(
                        st, "agent-greeting", HandoffAuthor.Agent,
                        "I have the details. How can I help?",
                        "我已收到情况，有什么可以帮你？",
                        false, true
                    );
                }
            }
        } else {
            ui.request_animation_frame();
        }
    }

    let sum_val, _, sum_active = st.summary_motion.sample(now);
    if sum_active { ui.request_animation_frame(); }
    let summary_prog = kui_ui::clamp01(sum_val);

    var scen_bar = kui_ui::div(ui).flex().items_center().justify_center().gap(6.0).flex_wrap();
    for si in 0..2 {
        let is_unavail = si == 1;
        let active = st.unavailable_scenario == is_unavail;
        let sid = kui_ui::eid_hash(str("handoff-scenario-", si));
        if ui.was_clicked(sid) {
            reset_scenario(st, is_unavail);
        }
        let lbl = if si == 0 {
            kui::tr(ui, "Person joins", "人工接入")
        } else {
            kui::tr(ui, "No one available", "暂无客服")
        };
        scen_bar = scen_bar.child(
            kui_ui::div(ui).id_u64(sid).h(30.0).px_pad(11.0).rounded(rad)
                .bg(if active { p.bright } else { p.panel })
                .border_1().border_color(if active { p.bright } else { p.line })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, lbl).text_size(12.0).font_medium().text_color(if active { p.inverse } else { p.ink }).whitespace_nowrap())
        );
    }

    let stage_lbl = match st.stage {
        .Assistant => kui::tr(ui, "Assistant", "智能助手"),
        .Transferring => kui::tr(ui, "Connecting", "正在转接"),
        .Connected => kui::tr(ui, "Connected", "已接入"),
        .Unavailable => kui::tr(ui, "No one available", "暂时无人接入"),
        .Resolved => kui::tr(ui, "Resolved", "已解决"),
    };
    let dot_col = match st.stage {
        .Connected => p.success,
        .Resolved => p.success,
        .Unavailable => p.danger,
        .Transferring => p.bright,
        .Assistant => p.secondary,
    };

    let header = kui_ui::div(ui).w_full().min_h(60.0).py_pad(12.0).pl(20.0).pr(14.0)
        .border_b_1().border_color(p.line)
        .flex().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Order NW-48213", "订单 NW-48213")).text_size(14.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Kense support", "Kense 客服")).text_size(12.0).text_color(p.secondary))
        )
        .child(
            kui_ui::div(ui).h(30.0).px_pad(10.0).rounded(rad).bg(p.stage)
                .flex().items_center().gap(6.0).flex_none()
                .child(kui_ui::div(ui).w(6.0).h(6.0).rounded(3.0).bg(dot_col).flex_none())
                .child(kui_ui::text_el(ui, stage_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );

    var thread = kui_ui::div(ui).w_full().flex().flex_col().gap(12.0).px_pad(18.0).py_pad(14.0);
    for i in 0..st.messages.len {
        if !st.messages[i].after_handoff {
            thread = thread.child(render_message(ui, st.messages[i], st, p, rad));
        }
    }

    if st.stage == HandoffStage.Assistant {
        let req_id = kui_ui::eid_hash("handoff-request");
        if ui.was_clicked(req_id) { request_human(st, now); }
        thread = thread.child(
            kui_ui::div(ui).w_full().flex().justify_end()
                .child(
                    kui_ui::div(ui).id_u64(req_id).h(34.0).px_pad(14.0).rounded(8.0)
                        .bg(p.stage).border_1().border_color(p.line)
                        .flex().items_center().justify_center().cursor_pointer().flex_none()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Talk to a person", "联系人工")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );
    }

    if st.stage != HandoffStage.Assistant {
        let st_glyph = match st.stage {
            .Transferring => kui::Glyph.Clock,
            .Unavailable => kui::Glyph.Alert,
            .Resolved => kui::Glyph.Check,
            _ => kui::Glyph.User,
        };
        var hcard = kui_ui::div(ui).w_full().rounded(rad).border_1().border_color(p.line).bg(p.panel)
            .flex().flex_col().gap(6.0).py_pad(10.0)
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).flex().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(8.0).flex_1().min_w(0.0)
                            .child(
                                kui_ui::div(ui).w(28.0).h(28.0).rounded(rad).bg(p.stage)
                                    .flex().items_center().justify_center().flex_none()
                                    .child(kui::glyph_icon(ui, st_glyph, 15.0, p.secondary))
                            )
                            .child(kui_ui::text_el(ui, stage_lbl).text_size(13.5).font_medium().text_color(p.ink))
                    )
            );

        if st.stage == HandoffStage.Transferring {
            let cancel_id = kui_ui::eid_hash("handoff-cancel");
            if ui.was_clicked(cancel_id) { cancel_transfer(st); }
            hcard = hcard.child(
                kui_ui::div(ui).w_full().px_pad(14.0).flex().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Typical wait: 2 min", "预计等待：2 分钟")).text_size(12.0).text_color(p.secondary))
                    .child(
                        kui_ui::div(ui).id_u64(cancel_id).h(28.0).px_pad(10.0).rounded(7.0)
                            .bg(p.stage).border_1().border_color(p.line)
                            .flex().items_center().justify_center().cursor_pointer().flex_none()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    )
            );
        }

        if st.stage == HandoffStage.Unavailable {
            let retry_id = kui_ui::eid_hash("handoff-retry");
            if ui.was_clicked(retry_id) { request_human(st, now); }
            hcard = hcard
                .child(
                    kui_ui::div(ui).w_full().px_pad(14.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Everyone is busy right now. You can keep chatting or retry later.", "客服都在忙。可以继续聊天，或稍后重试。")).text_size(12.0).text_color(p.danger))
                )
                .child(
                    kui_ui::div(ui).w_full().px_pad(14.0).flex().justify_start()
                        .child(
                            kui_ui::div(ui).id_u64(retry_id).h(28.0).px_pad(10.0).rounded(7.0)
                                .bg(p.stage).border_1().border_color(p.line)
                                .flex().items_center().justify_center().cursor_pointer().flex_none()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Try again", "重试")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        )
                );
        }

        if st.stage == HandoffStage.Connected || st.stage == HandoffStage.Resolved {
            let res_id = kui_ui::eid_hash("handoff-resolve");
            if ui.was_clicked(res_id) {
                st.stage = if st.stage == HandoffStage.Resolved { HandoffStage.Connected } else { HandoffStage.Resolved };
            }
            hcard = hcard.child(
                kui_ui::div(ui).w_full().px_pad(14.0).flex().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, st.agent_en, st.agent_zh)).text_size(12.0).text_color(p.secondary))
                    .child(
                        kui_ui::div(ui).id_u64(res_id).h(26.0).px_pad(8.0).rounded(6.0)
                            .bg(p.stage).border_1().border_color(p.line)
                            .flex().items_center().justify_center().cursor_pointer().flex_none()
                            .child(kui_ui::text_el(ui, if st.stage == HandoffStage.Resolved { kui::tr(ui, "Reopen", "重新打开") } else { kui::tr(ui, "Resolve", "标记解决") }).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                    )
            );
        }

        let sum_id = kui_ui::eid_hash("handoff-summary-toggle");
        if ui.was_clicked(sum_id) {
            st.summary_open = !st.summary_open;
            st.summary_motion.duration(if st.summary_open { 1.0 } else { 0.0 }, 0.24, ui.reduced_motion);
        }
        hcard = hcard.child(
            kui_ui::div(ui).id_u64(sum_id).w_full().h(30.0).px_pad(14.0).border_t_1().border_color(p.line)
                .flex().items_center().justify_between().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Shared summary", "共享摘要")).text_size(12.0).font_medium().text_color(p.secondary))
                .child(kui::glyph_icon(ui, if st.summary_open { kui::Glyph.Up } else { kui::Glyph.Down }, 13.0, p.secondary))
        );

        if summary_prog > 0.02 {
            var sbody = kui_ui::div(ui).w_full().px_pad(14.0).pb(4.0).flex().flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, st.summary.issue_en, st.summary.issue_zh)).text_size(12.0).text_color(p.secondary));
            for fi in 0..st.summary.fields.len {
                let fnm = kui::tr(ui, st.summary.fields[fi].name_en, st.summary.fields[fi].name_zh);
                let fvl = kui::tr(ui, st.summary.fields[fi].val_en, st.summary.fields[fi].val_zh);
                sbody = sbody.child(kui_ui::text_el(ui, str(fnm, ": ", fvl)).text_size(12.0).text_color(p.secondary));
            }
            hcard = hcard.child(sbody);
        }
        thread = thread.child(hcard);
    }

    for i in 0..st.messages.len {
        if st.messages[i].after_handoff {
            thread = thread.child(render_message(ui, st.messages[i], st, p, rad));
        }
    }

    var card = kui_ui::div(ui).id("agent-handoff")
        .w_full().max_w(560.0).rounded(rad).border_1().border_color(p.line).bg(p.panel)
        .flex().flex_col()
        .child(header)
        .child(
            kui_ui::div(ui).w_full().px_pad(20.0).pt(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Order delivery", "订单配送")).text_size(12.0).text_color(p.secondary))
        )
        .child(thread);

    if st.stage != HandoffStage.Resolved {
        st.composer.placeholder = kui::tr(ui, "Write a message…", "输入消息…");
        let ed_el, ed_ev = kui::render_editor(st.composer, ui);
        if ed_ev == kui::EditEvent.Submitted {
            submit_message(st);
        }
        let send_id = kui_ui::eid_hash("handoff-send");
        if ui.was_clicked(send_id) {
            submit_message(st);
        }
        let composer_bar = kui_ui::div(ui).w_full().p(12.0).border_t_1().border_color(p.line)
            .flex().items_center().gap(8.0)
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
            .child(
                kui_ui::div(ui).id_u64(send_id).w(36.0).h(36.0).rounded(8.0)
                    .bg(p.stage).border_1().border_color(p.line)
                    .flex().items_center().justify_center().cursor_pointer().flex_none()
                    .child(kui::glyph_icon(ui, kui::Glyph.Send, 15.0, p.ink))
            );
        card = card.child(composer_bar);
    }

    kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(10.0).p(16.0).bg(p.stage).rounded(rad)
        .child(scen_bar)
        .child(card)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Simulated handoff — no messages are sent", "模拟转接，不会发送消息"))
                .text_size(12.0).text_color(p.secondary)
        )
}

var g_demo: AgentHandoff = AgentHandoff {};

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render(g_demo, ui)
}
