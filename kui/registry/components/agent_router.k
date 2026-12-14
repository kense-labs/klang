// AgentRouter — Incoming request router sorting work across specialist agents and a human fallback.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_router.rs.

namespace kui_agent_router;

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

let CORNER_ARROW_SVG: const u8[:] = "<path d=\"M5 5V10.5C5 12.433 6.567 14 8.5 14H19M19 14L15 10M19 14L15 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

enum RouterChannel {
    Email,
    Chat,
    Ticket,
    Slack,
}

enum RouterRequestStatus {
    New,
    Routing,
    Routed,
    Escalated,
    Done,
}

enum AgentRouterEvent {
    RequestSelected,
    RequestDispatched,
    Rerouted,
}

struct RouterAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "",
    activity: const u8[:] = "",
    load: f32 = 0.25,
    human: bool = false,
}

struct RouterRequest {
    id: const u8[:] = "",
    title: const u8[:] = "",
    from: const u8[:] = "",
    channel: RouterChannel = RouterChannel.Email,
    preview: const u8[:] = "",
    status: RouterRequestStatus = RouterRequestStatus.Routing,
    to_idx: i64 = 0, // 0=billing, 1=tech, 2=sales, 3=human
    confidence: f32 = 0.90,
    score0: f32 = 0.0,
    score1: f32 = 0.0,
    score2: f32 = 0.0,
    score3: f32 = 0.0,
    reason: const u8[:] = "",
    tag0: const u8[:] = "",
    tag1: const u8[:] = "",
}

struct RoutingFlight {
    req_idx: i64 = 0,
    target_idx: i64 = 0,
    two_stage: bool = true,
    started: f32 = 0.0,
}

root struct AgentRouter {
    id_str: const u8[:] = "support-router",
    title: const u8[:] = "",
    router: RouterAgent = RouterAgent { .. },
    agents: RouterAgent[>..] = [],
    requests: RouterRequest[>..] = [],
    active_incoming_idx: i64 = 0,
    flight: RoutingFlight = RoutingFlight { .. },
    filter_agent_idx: i64 = -1,
    inspect_req_idx: i64 = -1,
    sample_cursor: i64 = 0,
    reroute_packed: i64 = 0, // packed overrides (2 bits per request 0..7)
    toast_target: i64 = -1,
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn channel_icon(ch: RouterChannel) -> kui::ProIcon {
    match ch {
        Email => kui::ProIcon.Mail,
        Chat => kui::ProIcon.Thread,
        Ticket => kui::ProIcon.ClipboardDoc,
        Slack => kui::ProIcon.Inbox,
    }
}

fn req_status_label(ui: const kui_ui::Ui&, st: RouterRequestStatus) -> const u8[:] {
    match st {
        New => kui::tr(ui, "New", "新请求"),
        Routing => kui::tr(ui, "Routing", "路由判定中"),
        Routed => kui::tr(ui, "Routed", "已分发"),
        Escalated => kui::tr(ui, "Escalated", "已转交人工"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

fn infer_brand(model: const u8[:]) -> kui::BrandMark {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "haiku") || kui::contains_ci(model, "sonnet") {
        return kui::BrandMark.Claude;
    }
    if kui::contains_ci(model, "gemini") { return kui::BrandMark.Gemini; }
    kui::BrandMark.OpenAi
}

fn specialist_color(idx: i64, human: bool, p: kui::ProPalette) -> kgpui::Hsla {
    if human { return p.orange; }
    let m = idx % 5;
    if m == 0 { return p.purple; }
    if m == 1 { return p.cyan; }
    if m == 2 { return p.green; }
    if m == 3 { return p.pink; }
    p.teal
}

fn unpack_override(packed: i64, idx: i64) -> i64 {
    if idx < 0 || idx > 7 { return -1; }
    let shift = idx * 3;
    let val = (packed >> shift) & 7;
    if val == 0 { -1 } else { val - 1 }
}

fn pack_override(packed: i64, idx: i64, target: i64) -> i64 {
    if idx < 0 || idx > 7 { return packed; }
    let shift = idx * 3;
    let clear_mask = ~(7 << shift);
    (packed & clear_mask) | (((target + 1) & 7) << shift)
}

fn populate_default_router(rt: AgentRouter&) {
    rt.agents.clear();
    rt.requests.clear();

    rt.router = RouterAgent {
        id: "router", name: "Router", model: "Claude Haiku",
        activity: "Reading “Refund for order #4821”", load: 0.35, human: false,
    };

    rt.agents.push(RouterAgent {
        id: "billing", name: "Billing", model: "Claude Sonnet",
        activity: "Issuing duplicate-charge credit", load: 0.38, human: false,
    });
    rt.agents.push(RouterAgent {
        id: "tech", name: "Tech support", model: "GPT-5",
        activity: "Triaging SAML callback logs", load: 0.46, human: false,
    });
    rt.agents.push(RouterAgent {
        id: "sales", name: "Sales", model: "Gemini 2.5 Flash",
        activity: "Preparing enterprise seat quote", load: 0.22, human: false,
    });
    rt.agents.push(RouterAgent {
        id: "human", name: "Support lead", model: "Human",
        activity: "Escalation desk", load: 0.0, human: true,
    });

    // Optional simulated incoming requests at head
    let sc = min(rt.sample_cursor, 3);
    if sc >= 1 {
        rt.requests.push(RouterRequest {
            id: "sim-0", title: "Custom MSA & SOC2 redlines", from: "legal@acme-corp.io",
            channel: RouterChannel.Email,
            preview: "Can our counsel review clause 9.2 before we sign 120 annual seats?",
            status: RouterRequestStatus.Escalated, to_idx: 3, confidence: 0.41,
            score0: 0.19, score1: 0.08, score2: 0.41, score3: 0.59,
            reason: "Low confidence (41%): custom legal redlines require a human lead.",
            tag0: "legal", tag1: "enterprise",
        });
    }
    if sc >= 2 {
        rt.requests.push(RouterRequest {
            id: "sim-1", title: "Webhook 502 on eu-central-1", from: "dev@LinearFlow.dev",
            channel: RouterChannel.Slack,
            preview: "Events from invoice.paid started timing out after rotating TLS certs.",
            status: RouterRequestStatus.Routed, to_idx: 1, confidence: 0.96,
            score0: 0.14, score1: 0.96, score2: 0.03, score3: 0.05,
            reason: "TLS webhook 502 error signature matches Tech support runbooks.",
            tag0: "webhooks", tag1: "tls",
        });
    }
    if sc >= 3 {
        rt.requests.push(RouterRequest {
            id: "sim-2", title: "Upgrade 35 seats to Enterprise", from: "vp-eng@meridian.co",
            channel: RouterChannel.Chat,
            preview: "We need SAML SSO and annual invoicing for 35 engineers starting Nov 1.",
            status: RouterRequestStatus.Routed, to_idx: 2, confidence: 0.92,
            score0: 0.31, score1: 0.11, score2: 0.92, score3: 0.08,
            reason: "Seat expansion + SAML enterprise inquiry — routed to Sales.",
            tag0: "expansion", tag1: "sso",
        });
    }

    // 5 baseline requests (r1..r5)
    rt.requests.push(RouterRequest {
        id: "r1", title: "Refund for order #4821", from: "maria@northwind.io",
        channel: RouterChannel.Email,
        preview: "I was charged twice for the same order – can you refund one?",
        status: RouterRequestStatus.Routing, to_idx: 0, confidence: 0.94,
        score0: 0.94, score1: 0.12, score2: 0.04, score3: 0.06,
        reason: "Double-charge mention on order #4821 — 94% match for Billing.",
        tag0: "refund", tag1: "invoice",
    });
    rt.requests.push(RouterRequest {
        id: "r2", title: "Update VAT number on October invoice", from: "finance@atelier.de",
        channel: RouterChannel.Email,
        preview: "Please add DE298410229 to our October receipt PDF.",
        status: RouterRequestStatus.Routed, to_idx: 0, confidence: 0.91,
        score0: 0.91, score1: 0.05, score2: 0.18, score3: 0.09,
        reason: "Tax ID & invoice amendment — handled by Billing.",
        tag0: "vat", tag1: "receipt",
    });
    rt.requests.push(RouterRequest {
        id: "r3", title: "SAML Okta redirect loop on Safari", from: "it@vanguard-bio.com",
        channel: RouterChannel.Ticket,
        preview: "Users bounce back to /login after Okta POST assertion.",
        status: RouterRequestStatus.Routed, to_idx: 1, confidence: 0.96,
        score0: 0.06, score1: 0.96, score2: 0.04, score3: 0.05,
        reason: "Okta SAML assertion loop — Tech support SSO playbook.",
        tag0: "sso", tag1: "okta",
    });
    rt.requests.push(RouterRequest {
        id: "r4", title: "Rate limit headers missing on /v2/runs", from: "sdk@pulsemetrics.io",
        channel: RouterChannel.Slack,
        preview: "X-RateLimit-Remaining stopped appearing in staging responses.",
        status: RouterRequestStatus.Routed, to_idx: 1, confidence: 0.89,
        score0: 0.05, score1: 0.89, score2: 0.09, score3: 0.11,
        reason: "REST API header regression — routed to Tech support.",
        tag0: "api", tag1: "v2",
    });
    rt.requests.push(RouterRequest {
        id: "r5", title: "Annual quote for 80 seats + HIPAA BAA", from: "procurement@medcore.org",
        channel: RouterChannel.Chat,
        preview: "Looking to move 80 seats onto an annual contract next quarter.",
        status: RouterRequestStatus.Routed, to_idx: 2, confidence: 0.93,
        score0: 0.24, score1: 0.08, score2: 0.93, score3: 0.07,
        reason: "80-seat annual contract + BAA inquiry — routed to Sales.",
        tag0: "enterprise", tag1: "baa",
    });

    // Apply any user manual reroute overrides
    let rn = rt.requests.len;
    for i in 0..rn {
        let ov = unpack_override(rt.reroute_packed, i);
        if ov >= 0 && ov < 4 {
            rt.requests[i].to_idx = ov;
            rt.requests[i].status = if ov == 3 { RouterRequestStatus.Escalated } else { RouterRequestStatus.Routed };
        }
    }

    // Active incoming is index 0 (newest simulated or r1)
    rt.active_incoming_idx = if sc > 0 { sc - 1 } else { 0 };
    if sc > 0 {
        rt.router.activity = if sc == 1 {
            "Escalated “Custom MSA & SOC2 redlines” (41%)"
        } else if sc == 2 {
            "Routed “Webhook 502 on eu-central-1” (96%)"
        } else {
            "Routed “Upgrade 35 seats to Enterprise” (92%)"
        };
    }
}

fn queue_len(rt: const AgentRouter&, agent_idx: i64) -> i64 {
    var cnt: i64 = 0;
    let rn = rt.requests.len;
    for i in 0..rn {
        let r = rt.requests[i];
        if (r.status == RouterRequestStatus.Routed || r.status == RouterRequestStatus.Escalated) && r.to_idx == agent_idx {
            cnt += 1;
        }
    }
    cnt
}

fn paint_ring_dot(dl: kui_ui::DrawList&, cx: f32, cy: f32, r: f32, fill_c: kgpui::Hsla, stroke_c: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, r + 0.75, 14);
    pb.fill_into(dl, stroke_c);
    pb.reset();
    pb.add_circle(cx, cy, max(1.2, r - 0.75), 12);
    pb.fill_into(dl, fill_c);
}

fn render_connector_band(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    p: kui::ProPalette,
    active_target: i64,
    pulse_phase: f32,
    is_top: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let link_blue = if p.dark { p.blue.with_alpha(0.68) } else { kui_ui::rgb(0x83c7fe) };
    let cx = w * 0.5;

    if is_top {
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(cx, 2.0));
        pb.line_to(kui_ui::point(cx, h - 2.0));
        pb.stroke_into(dl, 1.6, link_blue, true);

        let py = 2.0 + (h - 4.0) * kui::pro_ease(pulse_phase);
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(cx, py, 3.0, 12);
        dot.fill_into(dl, p.blue);
        paint_ring_dot(dl, cx, 3.0, 2.6, p.card, link_blue);
    } else {
        // Fan out from center top to 3 specialist columns
        let col_xs: f32[3] = [w * 0.165, w * 0.5, w * 0.835];
        let mid_y = h * 0.5;
        for i in 0..3 {
            let tx = col_xs[i];
            let hot = active_target == i || active_target < 0;
            let col = if active_target == i { p.blue } else { link_blue.with_alpha(if hot { 0.85 } else { 0.30 }) };
            let sw: f32 = if active_target == i { 1.9 } else { 1.45 };
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(cx, 2.0));
            if abs(tx - cx) < 2.0 {
                pb.line_to(kui_ui::point(tx, h - 2.0));
            } else {
                let sx: f32 = if tx > cx { 1.0 } else { -1.0 };
                let r: f32 = 8.0;
                pb.line_to(kui_ui::point(cx, mid_y - r));
                pb.quad_to(kui_ui::point(cx, mid_y), kui_ui::point(cx + sx * r, mid_y));
                pb.line_to(kui_ui::point(tx - sx * r, mid_y));
                pb.quad_to(kui_ui::point(tx, mid_y), kui_ui::point(tx, mid_y + r));
                pb.line_to(kui_ui::point(tx, h - 2.0));
            }
            pb.stroke_into(dl, sw, col, true);

            if active_target == i || (active_target < 0 && i == 0) {
                let t = kui::pro_ease(pulse_phase);
                var px: f32 = cx;
                var py: f32 = 2.0;
                if t < 0.35 {
                    let u = t / 0.35;
                    py = 2.0 + (mid_y - 2.0) * u;
                } else if t < 0.65 {
                    let u = (t - 0.35) / 0.30;
                    px = cx + (tx - cx) * u;
                    py = mid_y;
                } else {
                    let u = (t - 0.65) / 0.35;
                    px = tx;
                    py = mid_y + (h - 2.0 - mid_y) * u;
                }
                var dot = kui_ui::PathBuilder { .. };
                dot.add_circle(px, py, 2.8, 12);
                dot.fill_into(dl, p.blue);
            }
        }
        paint_ring_dot(dl, cx, 3.0, 2.8, p.card, link_blue);
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices).flex_none()
}

fn slide_f32(ui: kui_ui::Ui&, id: u64, target: f32, dur: f32) -> f32 {
    let r .= ui.state_of(id);
    if !r.initialized {
        r.initialized = true;
        r.primary_slide = kui_ui::slide_new(target);
        return target;
    }
    r.primary_slide.duration(target, dur, false);
    let v, _, _ = r.primary_slide.sample(kui_ui::now_secs());
    v
}

fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_btn_icon(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui::pro_icon(ui, icon, 12.0, fg_c).flex_none())
     .child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_icon_btn(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, sz: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(eid).size(sz).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, icon, max(12.0, sz * 0.54), p.muted))
}

fn render(ui: kui_ui::Ui&, rt: AgentRouter&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(rt.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let stage_w = clamp(ui.viewport_w - 40.0, 560.0, 920.0);
    let wide = stage_w >= 680.0;

    if rt.empty || rt.agents.len == 0 {
        return kui::pro_empty_state(
            ui,
            kui::ProIcon.Inbox,
            kui::tr(ui, "No specialist routes configured", "未配置分流目标智能体"),
            kui::tr(ui, "Connect specialist agents and an optional Human fallback to sort incoming requests live.", "配置专项处理智能体与人工兜底通道后，即可实时展示置信度评分与分流队列。"),
        );
    }

    let rn = rt.requests.len;
    var routing_cnt: i64 = 0;
    var escalated_cnt: i64 = 0;
    var routed_cnt: i64 = 0;
    for i in 0..rn {
        let st = rt.requests[i].status;
        if st == RouterRequestStatus.Routing { routing_cnt += 1; }
        if st == RouterRequestStatus.Escalated { escalated_cnt += 1; }
        if st == RouterRequestStatus.Routed { routed_cnt += 1; }
    }

    let sim_btn_id = kui_ui::eid_index(base_eid, 1);
    if ui.was_clicked(sim_btn_id) {
        rt.sample_cursor = (rt.sample_cursor + 1) % 4;
        populate_default_router(rt);
    }

    let title_str: const u8[:] = if rt.title.len > 0 { rt.title } else { kui::tr(ui, "Support inbox", "智能客服分流台") };
    var hdr_stats = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(10.0);
    if routing_cnt > 0 {
        hdr_stats = hdr_stats.child(
            kui_ui::text_el(ui, str(routing_cnt, " ", kui::tr(ui, "routing", "判定中")))
                .text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap()
        );
    }
    if escalated_cnt > 0 {
        hdr_stats = hdr_stats.child(
            kui_ui::text_el(ui, str(escalated_cnt, " ", kui::tr(ui, "needs human", "人工待办")))
                .text_size(12.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()
        );
    }
    hdr_stats = hdr_stats
        .child(kui_ui::text_el(ui, str(routed_cnt, " ", kui::tr(ui, "routed", "已分发"))).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(u64_btn_icon(ui, sim_btn_id, kui::ProIcon.Plus, kui::tr(ui, "Simulate incoming", "模拟新请求"), false));

    let header = kui_ui::div(ui).w_full().mb(12.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui, title_str).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(hdr_stats);

    // Stage 1: Incoming Request Card
    let inc_idx = max(0, min(rt.active_incoming_idx, rn - 1));
    let inc = rt.requests[inc_idx];
    let inc_id = kui_ui::eid_index(base_eid, 10);
    if ui.was_clicked(inc_id) {
        rt.inspect_req_idx = inc_idx;
    }
    let inc_conf = (inc.confidence * 100.0 + 0.5) as i64;
    let inc_sbg = match inc.status {
        Escalated => p.amber_soft,
        Routed => p.green_soft,
        Done => p.green_soft,
        _ => p.accent_soft,
    };
    let inc_sfg = match inc.status {
        Escalated => p.amber_ink,
        Routed => p.green_ink,
        Done => p.green_ink,
        _ => p.blue,
    };

    var inc_badge = kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(inc_sbg).flex_none()
        .flex_row().items_center().gap(3.5);
    if inc.status == RouterRequestStatus.Routed || inc.status == RouterRequestStatus.Done {
        inc_badge = inc_badge.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.green).flex_none());
    }
    inc_badge = inc_badge.child(kui_ui::text_el(ui, req_status_label(ui, inc.status)).text_size(10.5).font_medium().text_color(inc_sfg).whitespace_nowrap());

    let incoming_card = kui_ui::div(ui).id_u64(inc_id).w(if wide { 300.0 } else { stage_w - 28.0 })
        .p(2.5).rounded(10.0).bg(p.tray).border_1().border_color(p.line_soft).cursor_pointer()
        .child(
            kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.card).hover_bg(p.subtle)
                .border_1().border_color(p.line).flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                        .child(
                            kui_ui::div(ui).size(22.0).rounded(6.0).bg(p.chip).flex_none()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, channel_icon(inc.channel), 12.5, p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                .child(kui_ui::text_el(ui, inc.title).text_size(12.5).font_medium().text_color(p.strong))
                                .child(kui_ui::text_el(ui, inc.from).text_size(11.0).text_color(p.muted))
                        )
                        .child(inc_badge)
                )
                .child(kui_ui::text_el(ui, inc.preview).text_size(11.5).line_height(16.0).text_color(p.text))
                .child(kui_ui::text_el(ui, str(inc_conf, "% ", kui::tr(ui, "confidence", "置信度"))).text_size(11.0).text_color(p.muted))
        );

    // Stage 2: Router Card + Human Fallback pill
    let conf_col = if inc.confidence < 0.65 { p.amber } else { p.blue };
    let router_busy = inc.status == RouterRequestStatus.Routing;
    let router_card = kui_ui::div(ui).w(if wide { 300.0 } else { stage_w - 28.0 })
        .p(2.5).rounded(10.0).bg(p.tray).border_1().border_color(p.line_soft).flex_col()
        .child(
            kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
                .flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                        .child(kui::pro_agent_avatar(ui, "claude", 24.0))
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                .child(kui_ui::text_el(ui, rt.router.name).text_size(13.0).font_medium().text_color(p.strong))
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                        .child(kui::brand_mark_el(ui, infer_brand(rt.router.model), 11.0, p.ink))
                                        .child(kui_ui::text_el(ui, rt.router.model).text_size(11.0).text_color(p.muted))
                                )
                        )
                        .child(
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(p.accent_soft).flex_none()
                                .flex_row().items_center()
                                .child(
                                    kui_ui::text_el(ui, if router_busy { kui::tr(ui, "Routing", "分析中") } else { kui::tr(ui, "Ready", "监听中") })
                                        .text_size(10.5).font_medium().text_color(p.blue).whitespace_nowrap()
                                )
                        )
                )
                .child(kui_ui::text_el(ui, rt.router.activity).text_size(12.0).text_color(p.text))
                .child(
                    kui_ui::div(ui).w_full().h(14.0).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0)
                                .child(kui::pro_spring_bar(ui, inc.confidence, conf_col, 3.0))
                        )
                        .child(kui_ui::text_el(ui, str(inc_conf, "% ", kui::tr(ui, "sure", "确信"))).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui).w_full().h(22.0).px_pad(7.0).flex_row().items_center().gap(5.0)
                .child(kui_ui::svg_el(ui, CORNER_ARROW_SVG, 11.0, 24.0, p.muted).flex_none())
                .child(kui_ui::text_el(ui, inc.title).text_size(11.0).text_color(p.muted))
        );

    let h_cnt = queue_len(rt, 3);
    let human_id = kui_ui::eid_index(base_eid, 15);
    if ui.was_clicked(human_id) {
        for i in 0..rn {
            if rt.requests[i].to_idx == 3 {
                rt.inspect_req_idx = i;
                break;
            }
        }
    }
    let human_tag = kui_ui::div(ui).id_u64(human_id).h(28.0).px_pad(9.0).rounded(14.0)
        .bg(if h_cnt > 0 { p.amber_soft } else { p.card })
        .border_1().border_color(if h_cnt > 0 { p.amber } else { p.line_strong })
        .cursor_pointer().flex_none().flex_row().items_center().gap(6.0)
        .child(
            kui_ui::div(ui).size(16.0).rounded(4.0).bg(p.primary).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.User, 10.0, p.on_primary))
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Human", "人工坐席")).text_size(11.5).font_medium().text_color(if h_cnt > 0 { p.amber_ink } else { p.ink }).whitespace_nowrap())
        .child(kui_ui::text_el(ui, str(h_cnt)).text_size(11.5).font_semibold().text_color(if h_cnt > 0 { p.amber_ink } else { p.muted }).whitespace_nowrap());

    let router_stage = if wide {
        kui_ui::div(ui).w_full().relative().flex_row().items_center().justify_center()
            .child(router_card)
            .child(kui_ui::div(ui).absolute().right(8.0).child(human_tag))
    } else {
        kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(router_card)
            .child(kui_ui::div(ui).w_full().flex_row().justify_end().child(human_tag))
    };

    // Stage 3: 3 Specialist Columns + Task Queues
    var spec_row = kui_ui::div(ui).w_full();
    if wide {
        spec_row = spec_row.flex_row().items_start().gap(10.0);
    } else {
        spec_row = spec_row.flex_col().gap(12.0);
    }

    for ai in 0..3 {
        let spec = rt.agents[ai];
        let acol = specialist_color(ai, false, p);
        let q_cnt = queue_len(rt, ai);
        let spec_id = kui_ui::eid_index(base_eid, 30 + ai);
        if ui.was_clicked(spec_id) {
            if rt.filter_agent_idx == ai { rt.filter_agent_idx = -1; } else { rt.filter_agent_idx = ai; }
        }
        let is_filtered = rt.filter_agent_idx == ai;
        let dimmed = rt.filter_agent_idx >= 0 && rt.filter_agent_idx != ai;
        let col_op = slide_f32(ui, kui_ui::eid_index(base_eid, 40 + ai), if dimmed { 0.34 } else { 1.0 }, 0.22);

        let load_ratio = clamp(spec.load + q_cnt * 0.14, 0.08, 0.96);
        let av_seed: const u8[:] = if ai == 0 { "claude" } else if ai == 1 { "gpt" } else { "gemini" };

        let spec_card = kui_ui::div(ui).id_u64(spec_id).w_full().p(2.5).rounded(10.0)
            .bg(p.tray).border_1().border_color(if is_filtered { acol } else { p.line_soft })
            .cursor_pointer()
            .child(
                kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.card).hover_bg(p.subtle)
                    .border_1().border_color(p.line).flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                            .child(kui::pro_agent_avatar(ui, av_seed, 22.0))
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                    .child(kui_ui::text_el(ui, spec.name).text_size(12.5).font_medium().text_color(p.strong))
                                    .child(
                                        kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                            .child(kui::brand_mark_el(ui, infer_brand(spec.model), 10.5, p.ink))
                                            .child(kui_ui::text_el(ui, spec.model).text_size(10.5).text_color(p.muted))
                                    )
                            )
                            .child(
                                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0)
                                    .bg(if q_cnt > 0 { p.accent_soft } else { p.chip }).flex_none()
                                    .flex_row().items_center()
                                    .child(
                                        kui_ui::text_el(ui, if q_cnt > 0 { kui::tr(ui, "Active", "处理中") } else { kui::tr(ui, "Idle", "空闲") })
                                            .text_size(10.5).font_medium().text_color(if q_cnt > 0 { p.blue } else { p.muted }).whitespace_nowrap()
                                    )
                            )
                    )
                    .child(kui_ui::text_el(ui, spec.activity).text_size(11.5).text_color(p.text))
                    .child(
                        kui_ui::div(ui).w_full().h(14.0).flex_row().items_center().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0)
                                    .child(kui::pro_spring_bar(ui, load_ratio, acol, 3.0))
                            )
                            .child(kui_ui::text_el(ui, str(q_cnt, " ", kui::tr(ui, "in queue", "条排队"))).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                    )
            );

        var queue_box = kui_ui::div(ui).w_full().p(8.0).rounded(10.0).bg(p.subtle)
            .border_1().border_color(p.line_soft).flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().px_pad(2.0).flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Task queue", "任务队列")).text_size(11.5).font_medium().text_color(p.muted))
                    .child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                            .child(kui_ui::text_el(ui, str(q_cnt)).text_size(10.5).font_medium().text_color(p.muted))
                    )
            );

        if q_cnt == 0 {
            queue_box = queue_box.child(
                kui_ui::div(ui).w_full().py_pad(16.0).rounded(7.0).border_1().border_color(p.line_soft)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No tasks yet", "暂无排队任务")).text_size(11.5).text_color(p.faint))
            );
        } else {
            var shown: i64 = 0;
            for ri in 0..rn {
                let qreq = rt.requests[ri];
                if qreq.status != RouterRequestStatus.Routed || qreq.to_idx != ai { continue; }
                if shown >= 3 { break; }
                shown += 1;
                let q_id = kui_ui::eid_index(base_eid, 100 + ri * 4 + ai);
                if ui.was_clicked(q_id) {
                    rt.inspect_req_idx = ri;
                }
                let qconf = (qreq.confidence * 100.0 + 0.5) as i64;
                var qcard = kui_ui::div(ui).id_u64(q_id).w_full().p(8.0).rounded(7.0)
                    .bg(p.card).hover_bg(p.hover).border_1().border_color(p.line)
                    .cursor_pointer().flex_col().gap(4.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_start().justify_between().gap(6.0).min_w(0.0)
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0)
                                    .child(kui_ui::text_el(ui, qreq.title).text_size(11.5).line_height(15.5).font_medium().text_color(p.strong))
                            )
                            .child(kui_ui::text_el(ui, str(qconf, "%")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap().flex_none())
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0).min_w(0.0)
                            .child(kui::pro_icon(ui, channel_icon(qreq.channel), 11.0, p.muted).flex_none())
                            .child(kui_ui::text_el(ui, qreq.from).text_size(10.5).text_color(p.muted))
                    );
                if qreq.tag0.len > 0 {
                    var tstrip = kui_ui::div(ui).flex_row().flex_wrap().gap(4.0)
                        .child(
                            kui_ui::div(ui).h(17.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                                .child(kui_ui::text_el(ui, qreq.tag0).text_size(10.0).text_color(p.muted).whitespace_nowrap())
                        );
                    if qreq.tag1.len > 0 {
                        tstrip = tstrip.child(
                            kui_ui::div(ui).h(17.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_row().items_center()
                                .child(kui_ui::text_el(ui, qreq.tag1).text_size(10.0).text_color(p.muted).whitespace_nowrap())
                        );
                    }
                    qcard = qcard.child(tstrip);
                }
                queue_box = queue_box.child(qcard);
            }
        }

        var col_el = kui_ui::div(ui).opacity(col_op).flex_col().gap(8.0)
            .child(spec_card)
            .child(queue_box);
        if wide {
            col_el = col_el.flex_1().min_w(0.0);
        } else {
            col_el = col_el.w_full();
        }
        spec_row = spec_row.child(col_el);
    }

    let pulse_p = fract(now_s * 0.72);
    let band_w = max(460.0, stage_w - 28.0);
    let active_link = if rt.filter_agent_idx >= 0 { rt.filter_agent_idx } else { inc.to_idx };

    var flow_body = kui_ui::div(ui).w_full().flex_col().items_center()
        .child(incoming_card);
    if wide {
        flow_body = flow_body.child(render_connector_band(ui, band_w, 26.0, p, active_link, pulse_p, true));
    } else {
        flow_body = flow_body.child(kui_ui::div(ui).h(10.0));
    }
    flow_body = flow_body.child(router_stage);
    if wide {
        flow_body = flow_body.child(render_connector_band(ui, band_w, 34.0, p, active_link, pulse_p, false));
    } else {
        flow_body = flow_body.child(kui_ui::div(ui).h(12.0));
    }
    flow_body = flow_body.child(spec_row);

    var root_el = kui_ui::div(ui).w(stage_w).p(14.0).rounded(14.0)
        .bg(p.panel).border_1().border_color(p.line).relative().overflow_hidden().flex_col()
        .child(header)
        .child(flow_body);

    // Score Breakdown & Manual Reroute Modal
    if rt.inspect_req_idx >= 0 && rt.inspect_req_idx < rn {
        let ri = rt.inspect_req_idx;
        let req = rt.requests[ri];
        let conf_pct = (req.confidence * 100.0 + 0.5) as i64;
        let close_id = kui_ui::eid_index(base_eid, 300);
        let scrim_id = kui_ui::eid_index(base_eid, 301);
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            rt.inspect_req_idx = -1;
        }

        var cands = kui_ui::div(ui).w_full().py_pad(8.0).border_t_1().border_b_1().border_color(p.line).flex_col().gap(6.0);
        for ai in 0..4 {
            let ag = rt.agents[ai];
            let acol = specialist_color(ai, ag.human, p);
            let sc_val: f32 = if ai == 0 { req.score0 } else if ai == 1 { req.score1 } else if ai == 2 { req.score2 } else { req.score3 };
            let sc_pct = (sc_val * 100.0 + 0.5) as i64;
            let is_cur = req.to_idx == ai;
            let cand_id = kui_ui::eid_index(base_eid, 310 + ai);
            if ui.was_clicked(cand_id) {
                rt.reroute_packed = pack_override(rt.reroute_packed, ri, ai);
                rt.inspect_req_idx = -1;
                rt.toast_target = ai;
                rt.toast_started = now_s;
            }
            let av_el = if ag.human {
                kui_ui::div(ui).size(22.0).rounded(6.0).bg(p.primary).flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.User, 12.0, p.on_primary))
            } else {
                let sseed: const u8[:] = if ai == 0 { "claude" } else if ai == 1 { "gpt" } else { "gemini" };
                kui::pro_agent_avatar(ui, sseed, 22.0)
            };
            var action_pill = kui_ui::div(ui).h(22.0).px_pad(7.0).rounded(5.0)
                .bg(if is_cur { p.chip } else { p.card }).border_1().border_color(p.line).flex_none()
                .flex_row().items_center().gap(4.0);
            if is_cur {
                action_pill = action_pill.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green).flex_none());
            }
            action_pill = action_pill.child(
                kui_ui::text_el(ui, if is_cur { kui::tr(ui, "Assigned", "当前分配") } else { kui::tr(ui, "Reroute", "改派") })
                    .text_size(11.0).font_medium().text_color(if is_cur { p.muted } else { p.ink }).whitespace_nowrap()
            );

            cands = cands.child(
                kui_ui::div(ui).id_u64(cand_id).w_full().p(7.0).rounded(7.0)
                    .bg(if is_cur { p.select } else { p.subtle }).hover_bg(p.hover)
                    .border_1().border_color(if is_cur { p.line_strong } else { p.line_soft })
                    .cursor_pointer().flex_row().items_center().gap(8.0)
                    .child(av_el)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                                    .child(kui_ui::text_el(ui, ag.name).text_size(12.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, str(sc_pct, "%")).text_size(11.5).font_medium().text_color(if is_cur { p.ink } else { p.muted }).whitespace_nowrap())
                            )
                            .child(kui::pro_spring_bar(ui, sc_val, acol, 3.0))
                    )
                    .child(action_pill)
            );
        }

        var dlg = kui_ui::div(ui).w(356.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
            .p(12.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).size(24.0).rounded(6.0).bg(p.chip).flex_none()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, channel_icon(req.channel), 13.0, p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                            .child(kui_ui::text_el(ui, req.title).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, str(req.from, " · ", conf_pct, "% ", kui::tr(ui, "sure", "置信度"))).text_size(11.0).text_color(p.muted))
                    )
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 24.0))
            )
            .child(kui_ui::text_el(ui, req.preview).text_size(12.0).line_height(17.0).text_color(p.text));

        if req.reason.len > 0 {
            dlg = dlg.child(
                kui_ui::div(ui).p(7.0).rounded(6.0).bg(p.accent_soft)
                    .child(kui_ui::text_el(ui, req.reason).text_size(11.5).line_height(16.0).text_color(p.blue))
            );
        }
        dlg = dlg.child(cands);

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_el = root_el.child(scrim);
    }

    let toast_age = now_s - rt.toast_started;
    if rt.toast_target >= 0 && rt.toast_target < 4 && toast_age >= 0.0 && toast_age < 2.6 {
        let tname = rt.agents[rt.toast_target].name;
        root_el = root_el.child(kui::pro_toast_banner(ui, str(kui::tr(ui, "Rerouted to ", "已改派至 "), tname), p.blue));
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-router-st");
    let st0 = kui_ui::eid_index(st_base, 0);
    let st1 = kui_ui::eid_index(st_base, 1);

    var rt = AgentRouter { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            rt.sample_cursor = r0.int_val;
            rt.filter_agent_idx = (r0.scroll_x as i64) - 1;
            rt.inspect_req_idx = (r0.scroll_y as i64) - 1;
        }
    }
    {
        let r1 .= ui.state_of(st1);
        if r1.initialized {
            rt.reroute_packed = r1.int_val;
            rt.toast_target = (r1.scroll_x as i64) - 1;
            rt.toast_started = r1.float_val;
        }
    }

    populate_default_router(rt);
    let el = render(ui, rt);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = rt.sample_cursor;
        r0.scroll_x = rt.filter_agent_idx + 1;
        r0.scroll_y = rt.inspect_req_idx + 1;
    }
    {
        let r1 .= ui.state_of(st1);
        r1.initialized = true;
        r1.int_val = rt.reroute_packed;
        r1.scroll_x = rt.toast_target + 1;
        r1.float_val = rt.toast_started;
    }
    el
}
