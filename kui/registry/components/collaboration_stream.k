namespace kui_collaboration_stream;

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
// CollaborationStream — Inter-agent collaboration feed with participant
// filter tabs, Live/Paused toggle, From -> To avatars, Handoff & Question
// badges, clickable file preview overlay (CSV table / JSON code / Markdown),
// collapsible structured payload cards, and @agent reply composer.
// 1:1 port of upstream `registry/src/components/collaboration_stream.rs`.
// ---------------------------------------------------------------------------

let FILE_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.35\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let FILE_CODE_SVG: const u8[:] = "<path d=\"M3.8 3.6 1.6 6l2.2 2.4M8.2 3.6 10.4 6 8.2 8.4\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.9 2.8 5.1 9.2\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" opacity=\"0.55\"></path>";
let FILE_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.35\"></path><path d=\"M4 6.2h4M4 8.2h2.8\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

enum StreamAgentTone {
    Blue,
    Cyan,
    Purple,
    Green,
    Amber,
}

struct StreamAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "",
    tone: StreamAgentTone = StreamAgentTone.Blue,
}

enum StreamMessageKind {
    Ask,
    Reply,
    Handoff,
    Share,
    Question,
    Spawn,
}

enum StreamAttachmentBody {
    Table,
    Code,
    Document,
}

struct StreamAttachment {
    label: const u8[:] = "",
    meta: const u8[:] = "",
    body_kind: StreamAttachmentBody = StreamAttachmentBody.Document,
    snippet: const u8[:] = "",
    snippet_zh: const u8[:] = "",
}

struct StreamPayloadItem {
    app: const u8[:] = "",
    label: const u8[:] = "",
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
}

struct StreamPayload {
    fact_k: const u8[:][..4] = [],
    fact_k_zh: const u8[:][..4] = [],
    fact_v: const u8[:][..4] = [],
    fact_v_zh: const u8[:][..4] = [],
    items: StreamPayloadItem[..4] = [],
}

struct StreamMessage {
    id: const u8[:] = "",
    from: const u8[:] = "",
    to: const u8[:] = "",
    kind: StreamMessageKind = StreamMessageKind.Share,
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    at: const u8[:] = "",
    reply_to_idx: i64 = -1,
    typing: bool = false,
    attachments: StreamAttachment[..3] = [],
    has_payload: bool = false,
    details: StreamPayload = StreamPayload { .. },
}

enum CollaborationStreamEvent {
    FocusAgentChanged,
    PayloadToggled,
    PreviewChanged,
    Send,
}

struct CollaborationStream {
    id: const u8[:] = "collaboration-stream",
    task: const u8[:] = "Launch the new pricing page",
    task_zh: const u8[:] = "上线新版定价页",
    agents: StreamAgent[..4] = [],
    messages: StreamMessage[..8] = [],
    focus_idx: i64 = 0,
    live: bool = true,
}

fn populate_default_stream(cs: CollaborationStream&) {
    cs.id = "collaboration-stream";
    cs.task = "Launch the new pricing page";
    cs.task_zh = "上线新版定价页";
    cs.focus_idx = 0;
    cs.live = true;
    cs.agents.clear();
    cs.agents.push(StreamAgent { id: "orch", name: "Orchestrator", model: "Claude Opus 4.6", tone: StreamAgentTone.Blue });
    cs.agents.push(StreamAgent { id: "research", name: "Researcher", model: "Gemini 2.5 Flash", tone: StreamAgentTone.Cyan });
    cs.agents.push(StreamAgent { id: "writer", name: "Writer", model: "Claude Sonnet 4.6", tone: StreamAgentTone.Purple });

    cs.messages.clear();
    cs.messages.push(StreamMessage {
        id: "m1",
        from: "you",
        to: "orch",
        kind: StreamMessageKind.Ask,
        text: "Launch the new pricing page by Friday — per-seat plans, keep a generous free tier.",
        text_zh: "周五前上线新版定价页：按席位计费，并保留慷慨的免费档。",
        at: "14:02",
    });
    cs.messages.push(StreamMessage {
        id: "m2",
        from: "orch",
        to: "research",
        kind: StreamMessageKind.Spawn,
        text: "Find out what Linear, Notion, and Figma charge per seat and what their free tiers allow.",
        text_zh: "调研 Linear、Notion 与 Figma 的席位单价及免费版额度。",
        at: "14:02",
    });

    var m3 = StreamMessage {
        id: "m3",
        from: "research",
        to: "writer",
        kind: StreamMessageKind.Handoff,
        text: "Linear $10, Notion $12, Figma $15 per seat. None cap members on free — Notion caps guests at 10 and Linear caps issues at 250.",
        text_zh: "Linear $10、Notion $12、Figma $15/席位。三家免费版均不限成员数（Notion 限制 10 名访客，Linear 限制 250 个 Issue）。",
        at: "14:04",
        has_payload: true,
    };
    m3.attachments.push(StreamAttachment {
        label: "pricing-table.csv",
        meta: "3 rows · CSV",
        body_kind: StreamAttachmentBody.Table,
    });
    m3.attachments.push(StreamAttachment {
        label: "sources.json",
        meta: "6 queries · JSON",
        body_kind: StreamAttachmentBody.Code,
        snippet: "{\"verified_at\":\"2026-10-30T14:04Z\",\"billing\":\"annual_per_seat\",\"sources\":[\"linear.app/pricing\",\"notion.so/pricing\",\"figma.com/pricing\"]}",
        snippet_zh: "{\"verified_at\":\"2026-10-30T14:04Z\",\"billing\":\"annual_per_seat\",\"sources\":[\"linear.app/pricing\",\"notion.so/pricing\",\"figma.com/pricing\"]}",
    });
    m3.details.fact_k.push("MODEL"); m3.details.fact_k_zh.push("模型"); m3.details.fact_v.push("Gemini 2.5 Flash"); m3.details.fact_v_zh.push("Gemini 2.5 Flash");
    m3.details.fact_k.push("TOOL CALLS"); m3.details.fact_k_zh.push("工具调用"); m3.details.fact_v.push("web_search × 6"); m3.details.fact_v_zh.push("web_search × 6");
    m3.details.fact_k.push("TOKENS"); m3.details.fact_k_zh.push("TOKEN"); m3.details.fact_v.push("4,820"); m3.details.fact_v_zh.push("4,820");
    m3.details.fact_k.push("DURATION"); m3.details.fact_k_zh.push("耗时"); m3.details.fact_v.push("2.1s"); m3.details.fact_v_zh.push("2.1s");
    m3.details.items.push(StreamPayloadItem { app: "linear", label: "Linear", detail: "$10 / seat · 250 issue free cap", detail_zh: "$10 / 席 · 250 Issue 上限" });
    m3.details.items.push(StreamPayloadItem { app: "notion", label: "Notion", detail: "$12 / seat · 10 guest free cap", detail_zh: "$12 / 席 · 10 访客上限" });
    m3.details.items.push(StreamPayloadItem { app: "figma", label: "Figma", detail: "$15 / seat · 3 starter files", detail_zh: "$15 / 席 · 3 初始文件" });
    cs.messages.push(m3);

    var m4 = StreamMessage {
        id: "m4",
        from: "writer",
        to: "you",
        kind: StreamMessageKind.Question,
        text: "Should the Enterprise tier display 'Custom annual' or a transparent '$49 / seat' anchor price?",
        text_zh: "企业版一栏应当显示“按年定制报价”，还是直接标出透明的“$49 / 席位”锚定价格？",
        at: "14:05",
        reply_to_idx: 0,
        has_payload: true,
    };
    m4.attachments.push(StreamAttachment {
        label: "copy-draft.md",
        meta: "Draft v1 · Markdown",
        body_kind: StreamAttachmentBody.Document,
        snippet: "• Free — Unlimited seats, up to 3 active workflows.\n• Pro ($12 / seat) — Unlimited runs, Handoff Swimlanes & Agent Ledger.\n• Enterprise — SSO, custom retention, dedicated cluster.",
        snippet_zh: "• 免费版 — 不限成员席位，支持 3 条活跃工作流。\n• 专业版（$12 / 席位）— 不限运行次数，解锁交接泳道与审计账本。\n• 企业版 — SSO 单点登录、专属集群与合规留存。",
    });
    m4.details.fact_k.push("MODEL"); m4.details.fact_k_zh.push("模型"); m4.details.fact_v.push("Claude Sonnet 4.6"); m4.details.fact_v_zh.push("Claude Sonnet 4.6");
    m4.details.fact_k.push("BLOCKED ON"); m4.details.fact_k_zh.push("等待决策"); m4.details.fact_v.push("Enterprise price display"); m4.details.fact_v_zh.push("企业版价格展示方式");
    cs.messages.push(m4);

    cs.messages.push(StreamMessage {
        id: "m5",
        from: "orch",
        to: "research",
        kind: StreamMessageKind.Share,
        text: "Cross-checking annual discount percentages while Writer waits on your answer…",
        text_zh: "等待你确认企业版定价期间，正在交叉核验年付折扣比例…",
        at: "14:06",
        typing: true,
    });
}

fn participant_name(ui: kui_ui::Ui&, id: const u8[:]) -> const u8[:] {
    if id == "you" { return kui::tr(ui, "You", "你"); }
    if id == "orch" { return "Orchestrator"; }
    if id == "research" { return "Researcher"; }
    if id == "writer" { return "Writer"; }
    kui::tr(ui, "Everyone", "全员")
}

fn participant_avatar(ui: kui_ui::Ui&, id: const u8[:], size: f32) -> kui_ui::El {
    if id == "you" {
        return kui::pro_person_avatar(ui, "You", size, true, kui::ProPresence.Hidden);
    }
    if id == "research" {
        return kui::pro_agent_avatar(ui, "gemini researcher", size);
    }
    if id == "writer" {
        return kui::pro_agent_avatar(ui, "gpt writer", size);
    }
    kui::pro_agent_avatar(ui, "claude orchestrator", size)
}

fn att_svg(k: StreamAttachmentBody) -> const u8[:] {
    match k {
        Table => FILE_SHEET_SVG,
        Code => FILE_CODE_SVG,
        Document => FILE_DOC_SVG,
    }
}

fn render(ui: kui_ui::Ui&, cs: CollaborationStream&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;

    // State bitfield:
    // bits 0..2: focus_tab (0=Everyone, 1=You, 2=orch, 3=research, 4=writer)
    // bit 3: live (default 1)
    // bits 4..5: payload_open_mask (bit4=m3, bit5=m4)
    // bits 6..7: preview_id (0=none, 1=pricing-table.csv, 2=sources.json, 3=copy-draft.md)
    // bit 8: mention_open
    // bits 9..10: target_mention_idx (0=all, 1=orch, 2=research, 3=writer)
    // bit 11: answered_q4
    // bit 12: replying_q4
    let sid = kui_ui::eid_hash(str(cs.id, "_state"));
    var focus_tab: i64 = 0;
    var live: bool = true;
    var payload_mask: i64 = 0;
    var preview_id: i64 = 0;
    var mention_open: bool = false;
    var mention_target: i64 = 0;
    var answered_q4: bool = false;
    var replying_q4: bool = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 1 << 3; // live=true
        }
        let v = r.int_val;
        focus_tab = v & 7;
        live = ((v >> 3) & 1) != 0;
        payload_mask = (v >> 4) & 3;
        preview_id = (v >> 6) & 3;
        mention_open = ((v >> 8) & 1) != 0;
        mention_target = (v >> 9) & 3;
        answered_q4 = ((v >> 11) & 1) != 0;
        replying_q4 = ((v >> 12) & 1) != 0;
    }

    let eid_live = kui_ui::eid_hash(str(cs.id, "_live"));
    let eid_close_prev = kui_ui::eid_hash(str(cs.id, "_close_prev"));
    let eid_at_btn = kui_ui::eid_hash(str(cs.id, "_at_btn"));
    let eid_send = kui_ui::eid_hash(str(cs.id, "_send"));
    let eid_clear_reply = kui_ui::eid_hash(str(cs.id, "_clear_rpl"));
    let eid_pld_2 = kui_ui::eid_hash(str(cs.id, "_pld_2"));
    let eid_pld_3 = kui_ui::eid_hash(str(cs.id, "_pld_3"));
    let eid_ans_3 = kui_ui::eid_hash(str(cs.id, "_ans_3"));
    let eid_att_1 = kui_ui::eid_hash(str(cs.id, "_att_1"));
    let eid_att_2 = kui_ui::eid_hash(str(cs.id, "_att_2"));
    let eid_att_3 = kui_ui::eid_hash(str(cs.id, "_att_3"));

    var dirty = false;
    var ti: i64 = 0;
    while ti < 5 {
        let teid = kui_ui::eid_hash(str(cs.id, "_tab_", ti));
        if ui.was_clicked(teid) { focus_tab = ti; dirty = true; }
        ti = ti + 1;
    }
    if ui.was_clicked(eid_live) { live = !live; dirty = true; }
    if ui.was_clicked(eid_pld_2) { payload_mask = payload_mask ^ 1; dirty = true; }
    if ui.was_clicked(eid_pld_3) { payload_mask = payload_mask ^ 2; dirty = true; }
    if ui.was_clicked(eid_att_1) { preview_id = if preview_id == 1 { 0 } else { 1 }; dirty = true; }
    if ui.was_clicked(eid_att_2) { preview_id = if preview_id == 2 { 0 } else { 2 }; dirty = true; }
    if ui.was_clicked(eid_att_3) { preview_id = if preview_id == 3 { 0 } else { 3 }; dirty = true; }
    if ui.was_clicked(eid_close_prev) { preview_id = 0; dirty = true; }
    if ui.was_clicked(eid_at_btn) { mention_open = !mention_open; dirty = true; }
    if ui.was_clicked(eid_ans_3) { replying_q4 = true; mention_target = 3; dirty = true; }
    if ui.was_clicked(eid_clear_reply) { replying_q4 = false; dirty = true; }
    if ui.was_clicked(eid_send) {
        answered_q4 = true;
        replying_q4 = false;
        mention_open = false;
        dirty = true;
    }

    var mi_c: i64 = 0;
    while mi_c < 3 {
        let meid = kui_ui::eid_hash(str(cs.id, "_mopt_", mi_c));
        if ui.was_clicked(meid) {
            mention_target = mi_c + 1;
            mention_open = false;
            dirty = true;
        }
        mi_c = mi_c + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (focus_tab & 7)
            | ((if live { 1 } else { 0 }) << 3)
            | ((payload_mask & 3) << 4)
            | ((preview_id & 3) << 6)
            | ((if mention_open { 1 } else { 0 }) << 8)
            | ((mention_target & 3) << 9)
            | ((if answered_q4 { 1 } else { 0 }) << 11)
            | ((if replying_q4 { 1 } else { 0 }) << 12);
    }

    if answered_q4 {
        cs.messages.push(StreamMessage {
            id: "u1",
            from: "you",
            to: "writer",
            kind: StreamMessageKind.Reply,
            text: "@Writer Show 'Custom annual' with a 'Talk to sales' CTA so Enterprise stays anchored on seat volume.",
            text_zh: "@Writer 企业版展示“按年定制报价”并配“联系销售”按钮，按席位规模定制。",
            at: kui::tr(ui, "now", "刚刚"),
            reply_to_idx: 3,
        });
    }

    let pulse = 0.5 + 0.5 * sin(now * 3.8);
    let focus_id: const u8[:] = match focus_tab {
        1 => "you",
        2 => "orch",
        3 => "research",
        4 => "writer",
        _ => "",
    };

    // Top participant filter tabs + Live toggle
    var tabs = kui_ui::div(ui)
        .p(2.5)
        .rounded(9.0)
        .bg(p.subtle)
        .flex_row()
        .items_center()
        .gap(2.0);

    var tb_i: i64 = 0;
    while tb_i < 5 {
        let teid = kui_ui::eid_hash(str(cs.id, "_tab_", tb_i));
        let sel = focus_tab == tb_i;
        let tlbl: const u8[:] = match tb_i {
            0 => kui::tr(ui, "Everyone", "全员"),
            1 => kui::tr(ui, "You", "你"),
            2 => "Orchestrator",
            3 => "Researcher",
            _ => "Writer",
        };
        var tab_btn = kui_ui::div(ui)
            .id_u64(teid)
            .flex_none()
            .h(26.0)
            .px_pad(8.0)
            .rounded(7.0)
            .bg(if sel { p.card } else { kgpui::transparent_black() })
            .border_1()
            .border_color(if sel { p.line } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer();
        if tb_i == 1 { tab_btn = tab_btn.child(participant_avatar(ui, "you", 15.0)); }
        if tb_i == 2 { tab_btn = tab_btn.child(participant_avatar(ui, "orch", 15.0)); }
        if tb_i == 3 { tab_btn = tab_btn.child(participant_avatar(ui, "research", 15.0)); }
        if tb_i == 4 { tab_btn = tab_btn.child(participant_avatar(ui, "writer", 15.0)); }
        tab_btn = tab_btn.child(kui_ui::text_el(ui, tlbl).text_size(11.5).font_medium().text_color(if sel { p.strong } else { p.muted }).whitespace_nowrap());
        tabs = tabs.child(tab_btn);
        tb_i = tb_i + 1;
    }

    let top_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(tabs)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_live)
                .flex_none()
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(eid_live) { p.hover } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .gap(5.5)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(if live { p.blue.with_alpha(0.45 + 0.55 * pulse) } else { p.faint }))
                .child(kui_ui::text_el(ui, if live { kui::tr(ui, "Live", "实时") } else { kui::tr(ui, "Paused", "已暂停") }).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );

    // Messages Feed
    var feed = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    var mi: i64 = 0;
    while mi < cs.messages.len {
        let msg .= cs.messages[mi];
        let matches = focus_id.len == 0 || msg.from == focus_id || msg.to == focus_id;
        let from_lbl = participant_name(ui, msg.from);
        let to_lbl = participant_name(ui, msg.to);

        if msg.kind == StreamMessageKind.Spawn {
            feed = feed.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(30.0)
                    .py_pad(2.0)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, str(from_lbl, " ", kui::tr(ui, "started", "启动了"), " ", to_lbl, " — ")).text_size(11.5).font_medium().text_color(if matches { p.muted } else { p.faint }).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, kui::tr(ui, msg.text, msg.text_zh)).text_size(11.5).text_color(if matches { p.muted } else { p.faint }))
            );
            mi = mi + 1;
            continue;
        }

        let is_you = msg.from == "you";
        let is_q = msg.kind == StreamMessageKind.Question;
        let is_unans_q = is_q && !answered_q4;
        let is_ans_q = is_q && answered_q4;
        let pld_open = (mi == 2 && (payload_mask & 1) != 0) || (mi == 3 && (payload_mask & 2) != 0);

        var hdr_left = kui_ui::div(ui)
            .flex_1()
            .min_w(0.0)
            .flex_row()
            .items_center()
            .gap(5.5)
            .child(kui_ui::text_el(ui, from_lbl).text_size(12.5).font_semibold().text_color(if matches { p.ink } else { p.faint }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, "→").text_size(11.5).text_color(p.faint).whitespace_nowrap())
            .child(participant_avatar(ui, msg.to, 15.0))
            .child(kui_ui::text_el(ui, to_lbl).text_size(12.0).font_medium().text_color(if matches { p.text } else { p.faint }).whitespace_nowrap());

        if msg.kind == StreamMessageKind.Handoff {
            hdr_left = hdr_left.child(
                kui_ui::div(ui).flex_none().px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.accent_soft)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Handoff", "任务移交")).text_size(10.5).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        } else if is_unans_q {
            hdr_left = hdr_left.child(
                kui_ui::div(ui).flex_none().px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.amber_soft)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Question for you", "向你提问")).text_size(10.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
            );
        } else if is_ans_q {
            hdr_left = hdr_left.child(
                kui_ui::div(ui).flex_none().px_pad(6.0).py_pad(1.5).rounded(5.0).bg(p.green_soft).flex_row().items_center().gap(3.5)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Answered", "已回答")).text_size(10.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
            );
        }

        var hdr_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0);
        if msg.has_payload {
            let peid = if mi == 2 { eid_pld_2 } else { eid_pld_3 };
            hdr_right = hdr_right.child(
                kui_ui::div(ui)
                    .id_u64(peid)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(if pld_open { p.select } else if ui.is_hovered(peid) { p.chip } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .gap(3.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Details", "结构化负载")).text_size(10.5).font_medium().text_color(if pld_open { p.ink } else { p.muted }).whitespace_nowrap())
                    .child(kui::pro_icon(ui, if pld_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 10.0, p.muted))
            );
        }
        if is_unans_q {
            hdr_right = hdr_right.child(
                kui_ui::div(ui)
                    .id_u64(eid_ans_3)
                    .px_pad(6.5)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.amber_soft)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Answer", "回答")).text_size(10.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
            );
        }
        hdr_right = hdr_right.child(kui_ui::text_el(ui, msg.at).text_size(11.0).text_color(p.faint).whitespace_nowrap());

        var bubble = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .py_pad(9.5)
            .rounded(11.0)
            .bg(if is_you { p.subtle } else { p.card })
            .border_1()
            .border_color(if is_unans_q { p.amber.with_alpha(0.48) } else { p.line })
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(hdr_left)
                    .child(hdr_right)
            );

        // Message body (shimmer tint when actively typing)
        let txt_col = if msg.typing {
            kui::pro_mix_color(p.muted, p.strong, pulse)
        } else if matches {
            p.ink
        } else {
            p.faint
        };
        bubble = bubble.child(kui_ui::text_el(ui, kui::tr(ui, msg.text, msg.text_zh)).text_size(12.5).text_color(txt_col));

        // Clickable file attachment chips
        if msg.attachments.len > 0 {
            var arow = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
            var ai: i64 = 0;
            while ai < msg.attachments.len {
                let att .= msg.attachments[ai];
                let aeid = if mi == 2 && ai == 0 { eid_att_1 } else if mi == 2 && ai == 1 { eid_att_2 } else { eid_att_3 };
                let is_open_att = (mi == 2 && ai == 0 && preview_id == 1) || (mi == 2 && ai == 1 && preview_id == 2) || (mi == 3 && preview_id == 3);
                arow = arow.child(
                    kui_ui::div(ui)
                        .id_u64(aeid)
                        .flex_none()
                        .h(24.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .bg(if is_open_att { p.accent_soft } else if ui.is_hovered(aeid) { p.chip_hover } else { p.subtle })
                        .border_1()
                        .border_color(if is_open_att { p.blue } else { p.line })
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui_ui::svg_el(ui, att_svg(att.body_kind), 12.0, 12.0, if is_open_att { p.blue } else { p.muted }))
                        .child(kui_ui::text_el(ui, att.label).text_size(11.5).text_color(if is_open_att { p.blue } else { p.ink }).whitespace_nowrap())
                );
                ai = ai + 1;
            }
            bubble = bubble.child(arow);
        }

        // Expandable structured payload card below bubble
        var col_wrap = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(5.0).child(bubble);
        if pld_open && msg.has_payload {
            var facts_r = kui_ui::div(ui).w_full().flex_row().items_center().gap(16.0);
            var fi: i64 = 0;
            while fi < msg.details.fact_k.len {
                facts_r = facts_r.child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, msg.details.fact_k[fi], msg.details.fact_k_zh[fi])).text_size(9.5).font_semibold().text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, msg.details.fact_v[fi], msg.details.fact_v_zh[fi])).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                );
                fi = fi + 1;
            }
            var pcard = kui_ui::div(ui)
                .w_full()
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(7.0)
                .child(facts_r);

            if msg.details.items.len > 0 {
                var items_col = kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_col().gap(4.0);
                var iti: i64 = 0;
                while iti < msg.details.items.len {
                    let pit .= msg.details.items[iti];
                    items_col = items_col.child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                            .child(kui::pro_app_tile(ui, pit.app, 18.0))
                            .child(kui_ui::text_el(ui, pit.label).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, kui::tr(ui, pit.detail, pit.detail_zh)).text_size(11.5).text_color(p.muted))
                    );
                    iti = iti + 1;
                }
                pcard = pcard.child(items_col);
            }
            col_wrap = col_wrap.child(pcard);
        }

        if is_you {
            feed = feed.child(kui_ui::div(ui).w_full().pl(28.0).child(col_wrap));
        } else {
            feed = feed.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(9.0)
                    .child(kui_ui::div(ui).flex_none().pt(5.0).child(participant_avatar(ui, msg.from, 22.0)))
                    .child(col_wrap)
            );
        }

        mi = mi + 1;
    }

    var root = kui_ui::div(ui)
        .w_full()
        .max_w(640.0)
        .flex_col()
        .gap(10.0)
        .child(top_bar)
        .child(feed);

    // Inline File Preview Panel when an attachment chip is clicked
    if preview_id != 0 {
        let p_title: const u8[:] = if preview_id == 1 { "pricing-table.csv" } else if preview_id == 2 { "sources.json" } else { "copy-draft.md" };
        let p_meta: const u8[:] = if preview_id == 1 { "Researcher · 3 rows · CSV" } else if preview_id == 2 { "Researcher · 6 queries · JSON" } else { "Writer · Draft v1 · Markdown" };
        let p_svg: const u8[:] = if preview_id == 1 { FILE_SHEET_SVG } else if preview_id == 2 { FILE_CODE_SVG } else { FILE_DOC_SVG };

        var p_body = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        if preview_id == 1 {
            p_body = p_body
                .child(
                    kui_ui::div(ui).w_full().pb(5.0).border_b_1().border_color(p.line).flex_row().gap(10.0)
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, kui::tr(ui, "Product", "产品")).text_size(11.0).font_semibold().text_color(p.muted)))
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, kui::tr(ui, "Pro / seat", "专业版单价")).text_size(11.0).font_semibold().text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, kui::tr(ui, "Free tier cap", "免费版上限")).text_size(11.0).font_semibold().text_color(p.muted)))
                )
                .child(
                    kui_ui::div(ui).w_full().py_pad(4.0).border_b_1().border_color(p.line_soft).flex_row().gap(10.0)
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "Linear").text_size(12.0).font_medium().text_color(p.ink)))
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "$10 / mo").text_size(12.0).text_color(p.text)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Unlimited members · 250 issues").text_size(12.0).text_color(p.muted)))
                )
                .child(
                    kui_ui::div(ui).w_full().py_pad(4.0).border_b_1().border_color(p.line_soft).flex_row().gap(10.0)
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "Notion").text_size(12.0).font_medium().text_color(p.ink)))
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "$12 / mo").text_size(12.0).text_color(p.text)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Unlimited blocks · 10 guests").text_size(12.0).text_color(p.muted)))
                )
                .child(
                    kui_ui::div(ui).w_full().py_pad(4.0).flex_row().gap(10.0)
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "Figma").text_size(12.0).font_medium().text_color(p.ink)))
                        .child(kui_ui::div(ui).w(90.0).child(kui_ui::text_el(ui, "$15 / mo").text_size(12.0).text_color(p.text)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Unlimited viewers · 3 files").text_size(12.0).text_color(p.muted)))
                );
        } else if preview_id == 2 {
            p_body = p_body.child(
                kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                    .child(kui_ui::text_el(ui, cs.messages[2].attachments[1].snippet).text_size(11.5).text_color(p.ink))
            );
        } else {
            p_body = p_body
                .child(kui_ui::text_el(ui, kui::tr(ui, "Kense Pricing Tiers (Draft v1)", "Kense 套餐方案草稿 v1")).text_size(13.0).font_semibold().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, cs.messages[3].attachments[0].snippet, cs.messages[3].attachments[0].snippet_zh)).text_size(12.0).text_color(p.text));
        }

        let prev_card = kui_ui::div(ui)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.blue.with_alpha(0.45))
            .flex_col()
            .overflow_hidden()
            .child(
                kui_ui::div(ui).w_full().px_pad(13.0).py_pad(9.0).border_b_1().border_color(p.line).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui_ui::div(ui).size(24.0).rounded(6.0).bg(p.chip).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, p_svg, 13.0, 12.0, p.blue)))
                            .child(
                                kui_ui::div(ui).flex_col()
                                    .child(kui_ui::text_el(ui, p_title).text_size(12.5).font_semibold().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, p_meta).text_size(11.0).text_color(p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui).id_u64(eid_close_prev).size(24.0).rounded(6.0).bg(p.chip).flex_row().items_center().justify_center().cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                    )
            )
            .child(kui_ui::div(ui).w_full().p(12.0).child(p_body));
        root = root.child(prev_card);
    }

    // Mention menu popover above composer if toggled
    if mention_open {
        var mmenu = kui_ui::div(ui)
            .w_full()
            .max_w(300.0)
            .p(5.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(2.0);
        var mi_opt: i64 = 0;
        while mi_opt < cs.agents.len {
            let ag .= cs.agents[mi_opt];
            let meid = kui_ui::eid_hash(str(cs.id, "_mopt_", mi_opt));
            mmenu = mmenu.child(
                kui_ui::div(ui)
                    .id_u64(meid)
                    .w_full()
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .bg(if ui.is_hovered(meid) { p.hover } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(participant_avatar(ui, ag.id, 16.0))
                            .child(kui_ui::text_el(ui, str("@", ag.name)).text_size(12.0).font_medium().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, ag.model).text_size(10.5).text_color(p.muted).whitespace_nowrap())
            );
            mi_opt = mi_opt + 1;
        }
        root = root.child(mmenu);
    }

    // Composer card with reply banner, @mention picker, recipient summary, and send button
    let to_summary: const u8[:] = match mention_target {
        1 => kui::tr(ui, "to Orchestrator", "发送给 Orchestrator"),
        2 => kui::tr(ui, "to Researcher", "发送给 Researcher"),
        3 => kui::tr(ui, "to Writer", "发送给 Writer"),
        _ => kui::tr(ui, "to everyone", "发送给全员"),
    };

    var comp = kui_ui::div(ui)
        .w_full()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .gap(8.0);

    if replying_q4 {
        comp = comp.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(9.0)
                .py_pad(5.0)
                .rounded(8.0)
                .bg(p.amber_soft)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Answering Writer: Should Enterprise display 'Custom annual' or '$49 / seat'?", "正在回答 Writer：企业版应显示“按年定制报价”还是“$49 / 席位”？")).text_size(11.5).text_color(p.amber_ink))
                .child(
                    kui_ui::div(ui).id_u64(eid_clear_reply).size(20.0).rounded(5.0).flex_row().items_center().justify_center().cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.5, p.amber_ink))
                )
        );
    }

    comp = comp
        .child(kui_ui::text_el(ui, kui::tr(ui, "Message the agents — type @ to mention or answer a question…", "向智能体发送指令 — 输入 @ 点名特定智能体或直接回答提问…")).text_size(12.5).text_color(p.faint))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_at_btn)
                                .size(26.0)
                                .rounded(999.0)
                                .bg(if mention_open { p.select } else { p.chip })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, "@").text_size(13.0).font_semibold().text_color(p.ink))
                        )
                        .child(kui_ui::text_el(ui, to_summary).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_send)
                        .flex_none()
                        .size(28.0)
                        .rounded(999.0)
                        .bg(p.primary)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.0, p.on_primary))
                )
        );

    root = root.child(comp);
    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var cs = CollaborationStream { .. };
    populate_default_stream(cs);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, cs))
}
