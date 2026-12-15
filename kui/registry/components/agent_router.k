// AgentRouter — Incoming request router sorting work across specialist agents and a human fallback.
// 1:1 source-level, visual, animation, live-flight routing, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_router.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_router;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.brand_mark;
import primitives.control;
import primitives.family;
import primitives.kense_mark;
import primitives.pro_icons;
import primitives.ops_surface;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_AGENTS: i64 = 16;
const MAX_REQUESTS: i64 = 32;
const MAX_SCORES: i64 = 16;
const MAX_TAGS: i64 = 3;
const MAX_GLOWS: i64 = 16;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork Constants (1:1 with agent_router.rs) ---

let CORNER_ARROW_SVG: const u8[:] = "<path d=\"M5 5V10.5C5 12.433 6.567 14 8.5 14H19M19 14L15 10M19 14L15 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";
let SPIN_ARC_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"2.5\" fill=\"none\"/><path d=\"M12 3.5A8.5 8.5 0 0 1 20.5 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"2.5\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_router:slot0",  "demo:agent_router:slot1",
    "demo:agent_router:slot2",  "demo:agent_router:slot3",
    "demo:agent_router:slot4",  "demo:agent_router:slot5",
    "demo:agent_router:slot6",  "demo:agent_router:slot7",
    "demo:agent_router:slot8",  "demo:agent_router:slot9",
    "demo:agent_router:slot10", "demo:agent_router:slot11",
    "demo:agent_router:slot12", "demo:agent_router:slot13",
    "demo:agent_router:slot14", "demo:agent_router:slot15",
];

// --- UTF-8 Safe Bounded Buffer & Comparison Helpers (libtcc -O2 Safe) ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf192(src: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(src, 192);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_router.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn flow_eid(base: u64) -> u64 { eid_key(base, "r-flow") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "r-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "r-empty") }
fn hdr_rtg_eid(base: u64) -> u64 { eid_key(base, "r-hdr-rtg") }
fn hdr_esc_eid(base: u64) -> u64 { eid_key(base, "r-hdr-esc") }
fn hdr_rtd_eid(base: u64) -> u64 { eid_key(base, "r-hdr-rtd") }
fn incoming_card_eid(base: u64) -> u64 { eid_key(base, "r-incoming-card") }
fn inc_chk_eid(base: u64) -> u64 { eid_key(base, "r-inc-chk") }
fn inc_st_eid(base: u64) -> u64 { eid_key(base, "r-inc-st") }
fn inc_conf_eid(base: u64) -> u64 { eid_key(base, "r-inc-conf") }
fn router_card_eid(base: u64) -> u64 { eid_key(base, "r-hub-card") }
fn hub_st_eid(base: u64) -> u64 { eid_key(base, "r-hub-st") }
fn router_act_shim_eid(base: u64) -> u64 { eid_key(base, "r-act-shim") }
fn conf_bar_eid(base: u64) -> u64 { eid_key(base, "r-conf-bar") }
fn hub_conf_eid(base: u64) -> u64 { eid_key(base, "r-hub-conf") }
fn human_op_eid(base: u64) -> u64 { eid_key(base, "r-human-op") }
fn human_tag_eid(base: u64) -> u64 { eid_key(base, "r-human-tag") }
fn human_cnt_eid(base: u64) -> u64 { eid_key(base, "r-hcnt") }
fn human_spot_eid(base: u64) -> u64 { eid_key(base, "r-human-spt") }
fn in_spot_eid(base: u64) -> u64 { eid_key(base, "r-in-spt") }
fn spec_card_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("rspec-", sid)) }
fn spec_op_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("rspec-op-", sid)) }
fn spec_spot_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("rspec-spt-", sid)) }
fn spec_st_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("rspec-st-", sid)) }
fn spec_load_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("sload-", sid)) }
fn spec_qcnt_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("sqcnt-", sid)) }
fn spec_qpill_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("sqpill-", sid)) }
fn qitem_eid(base: u64, rid: const u8[:]) -> u64 { eid_key(base, str("qitem-", rid)) }
fn modal_pres_eid(base: u64) -> u64 { eid_key(base, "r-modal-pres") }
fn modal_vtx_eid(base: u64) -> u64 { eid_key(base, "r-modal-vtx") }
fn modal_scrim_eid(base: u64) -> u64 { eid_key(base, "r-scrim") }
fn modal_dlg_eid(base: u64) -> u64 { eid_key(base, "r-score-dlg") }
fn modal_close_eid(base: u64) -> u64 { eid_key(base, "r-close-dlg") }
fn cand_eid(base: u64, ai: i64) -> u64 { eid_key(base, str("r-cand-", ai)) }
fn cand_pct_eid(base: u64, rid: const u8[:], ai: i64) -> u64 { eid_key(base, str("sc-pct-", rid, "-", ai)) }
fn cand_bar_eid(base: u64, rid: const u8[:], ai: i64) -> u64 { eid_key(base, str("sc-bar-", rid, "-", ai)) }
fn cand_chk_eid(base: u64, rid: const u8[:], ai: i64) -> u64 { eid_key(base, str("sc-chk-", rid, "-", ai)) }
fn cand_lbl_eid(base: u64, rid: const u8[:], ai: i64) -> u64 { eid_key(base, str("sc-lbl-", rid, "-", ai)) }
fn toast_eid(base: u64) -> u64 { eid_key(base, "r-toast") }
fn sr_status_eid(base: u64) -> u64 { eid_key(base, "sr-router") }

// --- Public API Types (1:1 Rust Parity with agent_router.rs) ---

// Source channel of an incoming `RouterRequest`.
enum RouterChannel {
    Email,
    Chat,
    Ticket,
    Slack,
}

fn channel_icon(ch: RouterChannel) -> kui::ProIcon {
    match ch {
        Email => kui::ProIcon.Mail,
        Chat => kui::ProIcon.Thread,
        Ticket => kui::ProIcon.ClipboardDoc,
        Slack => kui::ProIcon.Inbox,
    }
}

// Lifecycle state of a `RouterRequest` inside `AgentRouter`.
enum RouterRequestStatus {
    New,
    Routing,
    Routed,
    Escalated,
    Done,
}

fn status_label(ui: const kui_ui::Ui&, st: RouterRequestStatus) -> const u8[:] {
    match st {
        New => kui::tr(ui, "New", "新请求"),
        Routing => kui::tr(ui, "Routing", "路由判定中"),
        Routed => kui::tr(ui, "Routed", "已分发"),
        Escalated => kui::tr(ui, "Escalated", "已转交人工"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

// Per-target classification score `(agent_id, score)`.
struct RouterScore {
    agent_id: u8[..48] = [],
    score: f32 = 0.0,
}

fn router_score(agent_id: const u8[:], score: f32) -> RouterScore {
    let clamped: f32 = if is_finite(score) { kui_ui::clampf(score, 0.0, 1.0) } else { 0.0 };
    RouterScore {
        agent_id: buf48(agent_id),
        score: clamped,
    }
}

// Compact topic tag rendered in a specialist's task queue card.
struct RouterTag {
    buf: u8[..32] = [],
}

fn router_tag(text: const u8[:]) -> RouterTag {
    RouterTag { buf: buf32(text) }
}

// Router hub, specialist target, or human fallback endpoint in `AgentRouter`.
struct RouterAgent {
    id: u8[..48] = [],
    name: u8[..64] = [],
    model: u8[..64] = [],
    activity: u8[..160] = [],
    load: f32 = 0.25,
    human: bool = false,
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

// Construct a specialist or router `RouterAgent`.
fn agent_new(id: const u8[:], name: const u8[:], model: const u8[:]) -> RouterAgent {
    RouterAgent {
        id: buf48(id),
        name: buf64(name),
        model: buf64(model),
        activity: buf160("Waiting for work"),
        load: 0.25,
        human: false,
        has_color: false,
        color: kgpui::Hsla { .. },
    }
}

// Construct a `Human` fallback endpoint rendered off the right side of the router.
fn human_fallback(id: const u8[:], name: const u8[:]) -> RouterAgent {
    RouterAgent {
        id: buf48(id),
        name: buf64(name),
        model: buf64("Human"),
        activity: buf160("Escalation desk"),
        load: 0.0,
        human: true,
        has_color: false,
        color: kgpui::Hsla { .. },
    }
}

fn with_activity(ag: RouterAgent, activity: const u8[:]) -> RouterAgent {
    var out = ag;
    out.activity = buf160(activity);
    out
}

fn with_load(ag: RouterAgent, load: f32) -> RouterAgent {
    var out = ag;
    out.load = if is_finite(load) { kui_ui::clampf(load, 0.0, 1.0) } else { 0.0 };
    out
}

fn with_color(ag: RouterAgent, color: kgpui::Hsla) -> RouterAgent {
    var out = ag;
    out.has_color = true;
    out.color = color;
    out
}

// Incoming or queued customer request sorted by `AgentRouter`.
struct RouterRequest {
    id: u8[..48] = [],
    title: u8[..96] = [],
    from: u8[..64] = [],
    channel: RouterChannel = RouterChannel.Email,
    preview: u8[..192] = [],
    status: RouterRequestStatus = RouterRequestStatus.Routing,
    has_to: bool = false,
    to: u8[..48] = [],
    confidence: f32 = 0.90,
    scores: RouterScore[..16] = [],
    reason: u8[..192] = [],
    tags: RouterTag[..3] = [],
}

// Construct a `RouterRequest` with `id`, `title`, `from`, and `preview`.
fn request_new(
    id: const u8[:],
    title: const u8[:],
    from: const u8[:],
    preview: const u8[:],
) -> RouterRequest {
    RouterRequest {
        id: buf48(id),
        title: buf96(title),
        from: buf64(from),
        channel: RouterChannel.Email,
        preview: buf192(preview),
        status: RouterRequestStatus.Routing,
        has_to: false,
        to: [],
        confidence: 0.90,
        scores: [],
        reason: [],
        tags: [],
    }
}

fn with_channel(req: RouterRequest, ch: RouterChannel) -> RouterRequest {
    var out = req;
    out.channel = ch;
    out
}

fn with_routing(
    req: RouterRequest,
    status: RouterRequestStatus,
    to_id: const u8[:],
    confidence: f32,
) -> RouterRequest {
    var out = req;
    out.status = status;
    out.has_to = to_id.len > 0;
    out.to = buf48(to_id);
    out.confidence = if is_finite(confidence) { kui_ui::clampf(confidence, 0.0, 1.0) } else { 0.0 };
    out
}

fn with_scores(req: RouterRequest, scores: const RouterScore[:]) -> RouterRequest {
    var out = req;
    out.scores.resize(0);
    var idx: i64 = 0;
    while idx < scores.len && out.scores.len < MAX_SCORES {
        let item = scores[idx];
        out.scores.push(router_score(item.agent_id, item.score));
        idx += 1;
    }
    out
}

fn with_score(req: RouterRequest, agent_id: const u8[:], score: f32) -> RouterRequest {
    var out = req;
    if out.scores.len < MAX_SCORES {
        out.scores.push(router_score(agent_id, score));
    }
    out
}

fn with_reason(req: RouterRequest, reason: const u8[:]) -> RouterRequest {
    var out = req;
    out.reason = buf192(reason);
    out
}

fn with_tags(req: RouterRequest, tags: const (const u8[:])[:]) -> RouterRequest {
    var out = req;
    out.tags.resize(0);
    var idx: i64 = 0;
    while idx < tags.len && out.tags.len < MAX_TAGS {
        if tags[idx].len > 0 {
            out.tags.push(router_tag(tags[idx]));
        }
        idx += 1;
    }
    out
}

// Strongly typed events emitted by `AgentRouter` (1:1 with agent_router.rs).
enum AgentRouterEvent {
    RequestSelected {
        request_id: u8[..48],
    },
    RequestDispatched {
        request_id: u8[..48],
        target_id: u8[..48],
    },
    Rerouted {
        request_id: u8[..48],
        target_id: u8[..48],
    },
}

struct RoutingFlight {
    active: bool = false,
    req_id: u8[..48] = [],
    target_id: u8[..48] = [],
    two_stage: bool = true,
    started: f64 = 0.0,
}

struct ArrivalGlow {
    agent_id: u8[..48] = [],
    started: f64 = 0.0,
}

// Live request router sorting incoming items across specialist queues and a human fallback.
struct AgentRouter {
    id_buf: u8[..48] = [],
    has_title: bool = false,
    title_buf: u8[..96] = [],
    router: RouterAgent = RouterAgent {},
    agents: RouterAgent[..16] = [],
    requests: RouterRequest[..32] = [],
    custom_data: bool = false,
    has_active_incoming: bool = false,
    active_incoming_id: u8[..48] = [],
    flight: RoutingFlight = RoutingFlight {},
    arrival_glows: ArrivalGlow[..16] = [],
    has_filter_agent: bool = false,
    filter_agent_id: u8[..48] = [],
    has_hovered_agent: bool = false,
    hovered_agent_id: u8[..48] = [],
    has_hovered_req_target: bool = false,
    hovered_req_target: u8[..48] = [],
    has_inspect_req: bool = false,
    inspect_req_id: u8[..48] = [],
    has_last_inspect_req: bool = false,
    last_inspect_req_id: u8[..48] = [],
    sample_cursor: i64 = 0,
    sr_status: u8[..160] = [],
    has_toast: bool = false,
    toast_target_name: u8[..64] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_secs: f64 = 0.0,
    measured_width: f32 = 780.0,
    events_buf: AgentRouterEvent[..16] = [],
}

// --- Lookup & Event Helpers (libtcc -O2 Safe) ---

fn push_event(rt: AgentRouter&, ev: AgentRouterEvent) {
    if rt.events_buf.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < rt.events_buf.len {
            rt.events_buf[idx - 1] = rt.events_buf[idx];
            idx += 1;
        }
        rt.events_buf.resize(rt.events_buf.len - 1);
    }
    rt.events_buf.push(ev);
}

fn events(rt: const AgentRouter&) -> const AgentRouterEvent[:] {
    rt.events_buf
}

fn clear_events(rt: AgentRouter&) {
    rt.events_buf.resize(0);
}

fn id_str(rt: const AgentRouter&) -> const u8[:] {
    if rt.id_buf.len > 0 { return rt.id_buf; }
    "support-router"
}

fn sr_status_text(rt: const AgentRouter&) -> const u8[:] {
    rt.sr_status
}

fn find_agent_idx(agents: const RouterAgent[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < agents.len {
        if bytes_eq(agents[idx].id, target_id) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn find_human_idx(agents: const RouterAgent[:]) -> i64 {
    var idx: i64 = 0;
    while idx < agents.len {
        if agents[idx].human {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn find_request_idx(requests: const RouterRequest[:], req_id: const u8[:]) -> i64 {
    if req_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < requests.len {
        if bytes_eq(requests[idx].id, req_id) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn find_score_for_agent(req: const RouterRequest&, ag: const RouterAgent&) -> f32 {
    var idx: i64 = 0;
    while idx < req.scores.len {
        if bytes_eq(req.scores[idx].agent_id, ag.id) {
            return req.scores[idx].score;
        }
        idx += 1;
    }
    if req.has_to && bytes_eq(req.to, ag.id) {
        return req.confidence;
    }
    if ag.human {
        return kui_ui::clampf(1.0 - req.confidence, 0.05, 0.85);
    }
    0.08
}

fn upsert_arrival_glow(rt: AgentRouter&, agent_id: const u8[:], started: f64) {
    var idx: i64 = 0;
    while idx < rt.arrival_glows.len {
        if bytes_eq(rt.arrival_glows[idx].agent_id, agent_id) {
            rt.arrival_glows[idx].started = started;
            return;
        }
        idx += 1;
    }
    if rt.arrival_glows.len >= MAX_GLOWS {
        var j: i64 = 1;
        while j < rt.arrival_glows.len {
            rt.arrival_glows[j - 1] = rt.arrival_glows[j];
            j += 1;
        }
        rt.arrival_glows.resize(rt.arrival_glows.len - 1);
    }
    rt.arrival_glows.push(ArrivalGlow {
        agent_id: buf48(agent_id),
        started: started,
    });
}

fn find_arrival_glow(glows: const ArrivalGlow[:], agent_id: const u8[:]) -> f64, bool {
    var idx: i64 = 0;
    while idx < glows.len {
        if bytes_eq(glows[idx].agent_id, agent_id) {
            return glows[idx].started, true;
        }
        idx += 1;
    }
    return 0.0, false;
}

fn has_arrival_glow(rt: const AgentRouter&, agent_id: const u8[:]) -> bool {
    let _, found = find_arrival_glow(rt.arrival_glows, agent_id);
    found
}

fn is_flight_active(rt: const AgentRouter&) -> bool {
    rt.flight.active
}

fn infer_provider_brand(model: const u8[:]) -> kui::BrandMark {
    if kui::contains_ci(model, "claude")
        || kui::contains_ci(model, "haiku")
        || kui::contains_ci(model, "sonnet")
        || kui::contains_ci(model, "opus")
    {
        return kui::BrandMark.Claude;
    }
    if kui::contains_ci(model, "gemini") {
        return kui::BrandMark.Gemini;
    }
    kui::BrandMark.OpenAi
}

fn specialist_color(idx: i64, ag: const RouterAgent&, p: kui::ProPalette) -> kgpui::Hsla {
    if ag.has_color {
        return ag.color;
    }
    if ag.human {
        return p.orange;
    }
    let m = idx % 5;
    if m == 0 { return p.purple; }
    if m == 1 { return p.cyan; }
    if m == 2 { return p.green; }
    if m == 3 { return p.pink; }
    p.teal
}

// --- Default Dataset (1:1 with agent_router.rs `default_router_setup`) ---

fn populate_default_setup(rt: AgentRouter&) {
    rt.router = agent_new("router", "Router", "Claude Haiku")
        .with_activity("Reading “Refund for order #4821”");

    rt.agents.resize(0);
    rt.agents.push(
        agent_new("billing", "Billing", "Claude Sonnet")
            .with_activity("Issuing duplicate-charge credit")
            .with_load(0.38),
    );
    rt.agents.push(
        agent_new("tech", "Tech support", "GPT-5")
            .with_activity("Triaging SAML callback logs")
            .with_load(0.46),
    );
    rt.agents.push(
        agent_new("sales", "Sales", "Gemini 2.5 Flash")
            .with_activity("Preparing enterprise seat quote")
            .with_load(0.22),
    );
    rt.agents.push(human_fallback("human", "Support lead"));

    let tags_r1: (const u8[:])[2] = ["refund", "invoice"];
    let tags_r2: (const u8[:])[2] = ["vat", "receipt"];
    let tags_r3: (const u8[:])[2] = ["sso", "okta"];
    let tags_r4: (const u8[:])[2] = ["api", "v2"];
    let tags_r5: (const u8[:])[2] = ["enterprise", "baa"];

    rt.requests.resize(0);
    rt.requests.push(
        request_new(
            "r1",
            "Refund for order #4821",
            "maria@northwind.io",
            "I was charged twice for the same order – can you refund one?",
        )
        .with_channel(RouterChannel.Email)
        .with_routing(RouterRequestStatus.Routing, "billing", 0.94)
        .with_score("billing", 0.94)
        .with_score("tech", 0.12)
        .with_score("sales", 0.04)
        .with_reason("Double-charge mention on order #4821 — 94% match for Billing.")
        .with_tags(tags_r1),
    );
    rt.requests.push(
        request_new(
            "r2",
            "Update VAT number on October invoice",
            "finance@atelier.de",
            "Please add DE298410229 to our October receipt PDF.",
        )
        .with_channel(RouterChannel.Email)
        .with_routing(RouterRequestStatus.Routed, "billing", 0.91)
        .with_score("billing", 0.91)
        .with_score("sales", 0.18)
        .with_score("tech", 0.05)
        .with_reason("Tax ID & invoice amendment — handled by Billing.")
        .with_tags(tags_r2),
    );
    rt.requests.push(
        request_new(
            "r3",
            "SAML Okta redirect loop on Safari",
            "it@vanguard-bio.com",
            "Users bounce back to /login after Okta POST assertion.",
        )
        .with_channel(RouterChannel.Ticket)
        .with_routing(RouterRequestStatus.Routed, "tech", 0.96)
        .with_score("tech", 0.96)
        .with_score("billing", 0.06)
        .with_score("sales", 0.04)
        .with_reason("Okta SAML assertion loop — Tech support SSO playbook.")
        .with_tags(tags_r3),
    );
    rt.requests.push(
        request_new(
            "r4",
            "Rate limit headers missing on /v2/runs",
            "sdk@pulsemetrics.io",
            "X-RateLimit-Remaining stopped appearing in staging responses.",
        )
        .with_channel(RouterChannel.Slack)
        .with_routing(RouterRequestStatus.Routed, "tech", 0.89)
        .with_score("tech", 0.89)
        .with_score("sales", 0.09)
        .with_score("billing", 0.05)
        .with_reason("REST API header regression — routed to Tech support.")
        .with_tags(tags_r4),
    );
    rt.requests.push(
        request_new(
            "r5",
            "Annual quote for 80 seats + HIPAA BAA",
            "procurement@medcore.org",
            "Looking to move 80 seats onto an annual contract next quarter.",
        )
        .with_channel(RouterChannel.Chat)
        .with_routing(RouterRequestStatus.Routed, "sales", 0.93)
        .with_score("sales", 0.93)
        .with_score("billing", 0.24)
        .with_score("tech", 0.08)
        .with_reason("80-seat annual contract + BAA inquiry — routed to Sales.")
        .with_tags(tags_r5),
    );
}

// Create a live `AgentRouter` initialized with `"Support inbox"`, 3 specialist queues, and a `Human` fallback.
fn new(id: const u8[:] = "support-router") -> AgentRouter {
    let now = kui_ui::now_secs();
    var rt = AgentRouter {
        id_buf: buf48(id),
        sr_status: buf160("Routing Refund for order #4821 to Billing (94% sure)"),
        boot_secs: now,
        measured_width: 780.0,
        ..
    };
    populate_default_setup(rt);

    var incoming_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < rt.requests.len {
        if rt.requests[idx].status == RouterRequestStatus.Routing {
            incoming_idx = idx;
            break;
        }
        idx += 1;
    }
    if incoming_idx >= 0 {
        let rid = rt.requests[incoming_idx].id;
        rt.has_active_incoming = true;
        rt.active_incoming_id = rid;
        rt.flight = RoutingFlight {
            active: true,
            req_id: rid,
            target_id: buf48("billing"),
            two_stage: true,
            started: now,
        };
    }
    rt
}

// --- Builders & Runtime Mutators (1:1 Rust Parity) ---

fn with_title(rt: AgentRouter, title: const u8[:]) -> AgentRouter {
    var out = rt;
    out.has_title = title.len > 0;
    out.title_buf = buf96(title);
    out
}

fn with_router(rt: AgentRouter, router: RouterAgent) -> AgentRouter {
    var out = rt;
    out.router = router;
    out.custom_data = true;
    out
}

fn with_agents(rt: AgentRouter, agents: const RouterAgent[:]) -> AgentRouter {
    var out = rt;
    out.custom_data = true;
    out.agents.resize(0);
    if agents.len == 0 {
        out.empty = true;
    } else {
        var idx: i64 = 0;
        while idx < agents.len && out.agents.len < MAX_AGENTS {
            out.agents.push(agents[idx]);
            idx += 1;
        }
    }
    out.flight.active = false;
    out
}

fn with_requests(rt: AgentRouter, requests: const RouterRequest[:]) -> AgentRouter {
    var out = rt;
    out.custom_data = true;
    out.requests.resize(0);
    var idx: i64 = 0;
    while idx < requests.len && out.requests.len < MAX_REQUESTS {
        out.requests.push(requests[idx]);
        idx += 1;
    }
    var pick: i64 = -1;
    var fi: i64 = 0;
    while fi < out.requests.len {
        let st = out.requests[fi].status;
        if st == RouterRequestStatus.Routing || st == RouterRequestStatus.New {
            pick = fi;
            break;
        }
        fi += 1;
    }
    if pick < 0 && out.requests.len > 0 {
        pick = 0;
    }
    if pick >= 0 {
        out.has_active_incoming = true;
        out.active_incoming_id = out.requests[pick].id;
    } else {
        out.has_active_incoming = false;
        out.active_incoming_id.resize(0);
    }
    out.flight.active = false;
    out
}

fn with_loading(rt: AgentRouter, loading: bool) -> AgentRouter {
    var out = rt;
    out.loading = loading;
    out
}

fn with_empty(rt: AgentRouter, empty: bool) -> AgentRouter {
    var out = rt;
    out.empty = empty;
    out
}

fn set_loading(rt: AgentRouter&, loading: bool) {
    rt.loading = loading;
}

fn is_loading(rt: const AgentRouter&) -> bool {
    rt.loading
}

fn set_empty(rt: AgentRouter&, empty: bool) {
    rt.empty = empty;
}

fn is_empty(rt: const AgentRouter&) -> bool {
    rt.empty || rt.agents.len == 0
}

// Return how many requests are currently routed or escalated to `agent_id`.
fn queue_len(rt: const AgentRouter&, agent_id: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < rt.requests.len {
        let req = rt.requests[idx];
        let active_st = req.status == RouterRequestStatus.Routed || req.status == RouterRequestStatus.Escalated;
        if active_st && req.has_to && bytes_eq(req.to, agent_id) {
            cnt += 1;
        }
        idx += 1;
    }
    cnt
}

// Manually reroute `request_id` to `target_id` by stable request ID, triggering a fresh connector pulse & glow.
fn reroute_request(
    rt: AgentRouter&,
    request_id: const u8[:],
    target_id: const u8[:],
    reduced: bool = false,
    chinese: bool = false,
) {
    let now = kui_ui::now_secs();
    let tid = buf48(target_id);
    let rid = buf48(request_id);
    let ag_idx = find_agent_idx(rt.agents, tid);
    let is_human = ag_idx >= 0 && rt.agents[ag_idx].human;
    let target_name: u8[..64] = if ag_idx >= 0 { rt.agents[ag_idx].name } else { buf64(target_id) };

    let req_idx = find_request_idx(rt.requests, rid);
    if req_idx >= 0 {
        rt.requests[req_idx].has_to = true;
        rt.requests[req_idx].to = tid;
        rt.requests[req_idx].status = if is_human {
            RouterRequestStatus.Escalated
        } else {
            RouterRequestStatus.Routed
        };
    }

    rt.has_inspect_req = false;
    rt.inspect_req_id.resize(0);

    if !reduced {
        rt.flight = RoutingFlight {
            active: true,
            req_id: rid,
            target_id: tid,
            two_stage: false,
            started: now,
        };
        upsert_arrival_glow(rt, tid, now);
    }

    let prefix: const u8[:] = if chinese { "已改派至" } else { "Rerouted to" };
    rt.sr_status = buf160(str(prefix, " ", target_name));
    rt.has_toast = true;
    rt.toast_target_name = target_name;
    rt.toast_timer = kui::ProToastTimer {
        started: now,
        paused: 0.0,
        hover_start: -1.0,
    };

    push_event(rt, AgentRouterEvent.Rerouted {
        request_id: rid,
        target_id: tid,
    });
}

fn prepend_request(rt: AgentRouter&, req: RouterRequest) {
    if rt.requests.len < MAX_REQUESTS {
        rt.requests.push(req);
    }
    var idx = rt.requests.len - 1;
    while idx > 0 {
        rt.requests[idx] = rt.requests[idx - 1];
        idx -= 1;
    }
    rt.requests[0] = req;
}

// Inject the next realistic incoming request (cycling specialist & low-confidence human escalations).
fn simulate_incoming(rt: AgentRouter&, reduced: bool = false) {
    let idx = rt.sample_cursor;
    rt.sample_cursor += 1;
    let sim_id = buf48(str("sim-", idx));
    let kind = idx % 3;

    var next_req = RouterRequest {};
    if kind == 0 {
        let tgs: (const u8[:])[2] = ["legal", "enterprise"];
        next_req = request_new(
            sim_id,
            "Custom MSA & SOC2 redlines",
            "legal@acme-corp.io",
            "Can our counsel review clause 9.2 before we sign 120 annual seats?",
        )
        .with_channel(RouterChannel.Email)
        .with_routing(RouterRequestStatus.Routing, "human", 0.41)
        .with_score("sales", 0.41)
        .with_score("billing", 0.19)
        .with_score("tech", 0.08)
        .with_reason("Low confidence (41%): custom legal redlines require a human lead.")
        .with_tags(tgs);
    } else if kind == 1 {
        let tgs: (const u8[:])[2] = ["webhooks", "tls"];
        next_req = request_new(
            sim_id,
            "Webhook 502 on eu-central-1",
            "dev@LinearFlow.dev",
            "Events from invoice.paid started timing out after rotating TLS certs.",
        )
        .with_channel(RouterChannel.Slack)
        .with_routing(RouterRequestStatus.Routing, "tech", 0.96)
        .with_score("tech", 0.96)
        .with_score("billing", 0.14)
        .with_score("sales", 0.03)
        .with_reason("TLS webhook 502 error signature matches Tech support runbooks.")
        .with_tags(tgs);
    } else {
        let tgs: (const u8[:])[2] = ["expansion", "sso"];
        next_req = request_new(
            sim_id,
            "Upgrade 35 seats to Enterprise",
            "vp-eng@meridian.co",
            "We need SAML SSO and annual invoicing for 35 engineers starting Nov 1.",
        )
        .with_channel(RouterChannel.Chat)
        .with_routing(RouterRequestStatus.Routing, "sales", 0.92)
        .with_score("sales", 0.92)
        .with_score("billing", 0.31)
        .with_score("tech", 0.11)
        .with_reason("Seat expansion + SAML enterprise inquiry — routed to Sales.")
        .with_tags(tgs);
    }

    var fallback_target = buf48("billing");
    if rt.agents.len > 0 {
        fallback_target = rt.agents[0].id;
    }
    var target_id = fallback_target;
    if next_req.has_to && find_agent_idx(rt.agents, next_req.to) >= 0 {
        target_id = next_req.to;
    }
    next_req.has_to = true;
    next_req.to = target_id;

    let rid = next_req.id;
    rt.router.activity = buf160(str("Reading “", next_req.title, "”"));

    if reduced {
        let ag_idx = find_agent_idx(rt.agents, target_id);
        let is_human = ag_idx >= 0 && rt.agents[ag_idx].human;
        next_req.status = if is_human {
            RouterRequestStatus.Escalated
        } else {
            RouterRequestStatus.Routed
        };
        rt.has_active_incoming = true;
        rt.active_incoming_id = rid;
        prepend_request(rt, next_req);
        push_event(rt, AgentRouterEvent.RequestDispatched {
            request_id: rid,
            target_id: target_id,
        });
    } else {
        rt.has_active_incoming = true;
        rt.active_incoming_id = rid;
        prepend_request(rt, next_req);
        rt.flight = RoutingFlight {
            active: true,
            req_id: rid,
            target_id: target_id,
            two_stage: true,
            started: kui_ui::now_secs(),
        };
    }
}

// --- Live Flight State Machine (1:1 with agent_router.rs `advance_flight`) ---

fn advance_flight(rt: AgentRouter&, reduced: bool) -> bool {
    let now = kui_ui::now_secs();

    // Retain active arrival glows (< 0.95s)
    var kept: ArrivalGlow[..16] = [];
    var gi: i64 = 0;
    while gi < rt.arrival_glows.len {
        let age = max(0.0, (now - rt.arrival_glows[gi].started) as f32);
        if age < 0.95 && !reduced {
            kept.push(rt.arrival_glows[gi]);
        }
        gi += 1;
    }
    rt.arrival_glows = kept;

    var has_finished = false;
    var fin_rid: u8[..48] = [];
    var fin_tid: u8[..48] = [];

    if rt.flight.active {
        let dur: f32 = if rt.flight.two_stage { 1.45 } else { 0.72 };
        let elapsed = max(0.0, (now - rt.flight.started) as f32);
        if reduced || elapsed >= dur {
            has_finished = true;
            fin_rid = rt.flight.req_id;
            fin_tid = rt.flight.target_id;
        }
    }

    if has_finished {
        rt.flight.active = false;
        let ag_idx = find_agent_idx(rt.agents, fin_tid);
        let is_human = ag_idx >= 0 && rt.agents[ag_idx].human;
        let req_idx = find_request_idx(rt.requests, fin_rid);
        if req_idx >= 0 && rt.requests[req_idx].status == RouterRequestStatus.Routing {
            rt.requests[req_idx].status = if is_human {
                RouterRequestStatus.Escalated
            } else {
                RouterRequestStatus.Routed
            };
            if ag_idx >= 0 {
                rt.agents[ag_idx].activity = buf160(rt.requests[req_idx].title);
            }
            let conf_pct = floor(rt.requests[req_idx].confidence * 100.0 + 0.5) as i64;
            rt.router.activity = buf160(str("Routed “", rt.requests[req_idx].title, "” (", conf_pct, "%)"));
            rt.sr_status = rt.router.activity;
            if !reduced {
                upsert_arrival_glow(rt, fin_tid, now);
            }
            push_event(rt, AgentRouterEvent.RequestDispatched {
                request_id: fin_rid,
                target_id: fin_tid,
            });
        }
    }

    !reduced && (rt.flight.active || rt.arrival_glows.len > 0)
}

// --- Shared Visual Chrome Helpers (matching pro_chrome.rs) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_agent_avatar(
    ui: kui_ui::Ui&,
    seed: const u8[:],
    accent: kgpui::Hsla,
    size_px: f32,
    working: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var av = kui::agent_avatar(ui, seed, size_px, accent, working);
    if !p.dark && size_px >= 22.0 {
        av = av.shadow(kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 1.0), 2.0, 0.0));
    }
    av
}

fn build_tactile_el(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .w_full()
        .flex_col()
        .child(content);

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .child(inner)
}

fn build_tactile_pill(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(999.0)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(kui_ui::div(ui).relative().top(dy).flex_row().items_center().child(content))
}

fn build_close_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let icon_sz: f32 = if rm { 13.0 } else { 13.0 * (1.0 - 0.10 * prs) };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(24.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, icon_sz, fg_c))
}

// --- Vector Connector & Ring Dot Painting (1:1 with pro_chrome.rs & agent_router.rs) ---

fn paint_ring_dot(
    dl: kui_ui::DrawList&,
    cx: f32,
    cy: f32,
    r: f32,
    fill_color: kgpui::Hsla,
    stroke_color: kgpui::Hsla,
    stroke_w: f32,
) {
    let outer = r + stroke_w * 0.5;
    let inner = max(1.0, outer - stroke_w);
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, outer, 16);
    pb.fill_into(dl, stroke_color);
    pb.reset();
    pb.add_circle(cx, cy, inner, 14);
    pb.fill_into(dl, fill_color);
}

// 1:1 port of Rust `pro_chrome::pro_connector_pulse` supporting BOTH vertical_first S-bends
// (Incoming->Router, Router->Specialists) AND horizontal-first S-bends (Router->Human)
// with caller-specified `pulse_color` (blue for specialists, orange for human escalation).
fn paint_connector_pulse(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    radius: f32,
    vertical_first: bool,
    base_color: kgpui::Hsla,
    pulse_color: kgpui::Hsla,
    has_pulse: bool,
    prog_in: f32,
    stroke_w: f32,
) {
    var pts: kgpui::Point[..64] = [];
    let steps: i64 = 40;

    if vertical_first {
        let ym = (y0 + y1) * 0.5;
        let dx = x1 - x0;
        let dy1 = ym - y0;
        let dy2 = y1 - ym;
        let r = max(0.0, min(radius, min(abs(dx) * 0.5, min(abs(dy1), abs(dy2)))));
        if r < 1.0 || abs(dx) < 1.0 {
            var si: i64 = 0;
            while si <= steps {
                let t: f32 = (si as f32) / steps;
                pts.push(kui_ui::point(x0 + dx * t, y0 + (y1 - y0) * t));
                si += 1;
            }
        } else {
            let sx: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
            let sy1: f32 = if dy1 >= 0.0 { 1.0 } else { -1.0 };
            let sy2: f32 = if dy2 >= 0.0 { 1.0 } else { -1.0 };
            let bx = x0;
            let by = ym - sy1 * r;
            let c1x = x0;
            let c1y = ym;
            let dxp = x0 + sx * r;
            let dyp = ym;
            let exp = x1 - sx * r;
            let eyp = ym;
            let c2x = x1;
            let c2y = ym;
            let fx = x1;
            let fy = ym + sy2 * r;

            pts.push(kui_ui::point(x0, y0));
            pts.push(kui_ui::point(bx, by));
            var k1: i64 = 1;
            while k1 <= 8 {
                let u = (k1 as f32) / 8.0;
                let inv = 1.0 - u;
                pts.push(kui_ui::point(
                    inv * inv * bx + 2.0 * inv * u * c1x + u * u * dxp,
                    inv * inv * by + 2.0 * inv * u * c1y + u * u * dyp,
                ));
                k1 += 1;
            }
            var k2: i64 = 1;
            while k2 <= 10 {
                let u = (k2 as f32) / 10.0;
                pts.push(kui_ui::point(dxp + (exp - dxp) * u, ym));
                k2 += 1;
            }
            var k3: i64 = 1;
            while k3 <= 8 {
                let u = (k3 as f32) / 8.0;
                let inv = 1.0 - u;
                pts.push(kui_ui::point(
                    inv * inv * exp + 2.0 * inv * u * c2x + u * u * fx,
                    inv * inv * eyp + 2.0 * inv * u * c2y + u * u * fy,
                ));
                k3 += 1;
            }
            pts.push(kui_ui::point(x1, y1));
        }
    } else {
        let xm = (x0 + x1) * 0.5;
        let dy = y1 - y0;
        let dx1 = xm - x0;
        let dx2 = x1 - xm;
        let r = max(0.0, min(radius, min(abs(dy) * 0.5, min(abs(dx1), abs(dx2)))));
        if r < 1.0 || abs(dy) < 1.0 {
            var si: i64 = 0;
            while si <= steps {
                let t: f32 = (si as f32) / steps;
                pts.push(kui_ui::point(x0 + (x1 - x0) * t, y0 + dy * t));
                si += 1;
            }
        } else {
            let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };
            let sx1: f32 = if dx1 >= 0.0 { 1.0 } else { -1.0 };
            let sx2: f32 = if dx2 >= 0.0 { 1.0 } else { -1.0 };
            let bx = xm - sx1 * r;
            let by = y0;
            let c1x = xm;
            let c1y = y0;
            let dxp = xm;
            let dyp = y0 + sy * r;
            let exp = xm;
            let eyp = y1 - sy * r;
            let c2x = xm;
            let c2y = y1;
            let fx = xm + sx2 * r;
            let fy = y1;

            pts.push(kui_ui::point(x0, y0));
            pts.push(kui_ui::point(bx, by));
            var k1: i64 = 1;
            while k1 <= 8 {
                let u = (k1 as f32) / 8.0;
                let inv = 1.0 - u;
                pts.push(kui_ui::point(
                    inv * inv * bx + 2.0 * inv * u * c1x + u * u * dxp,
                    inv * inv * by + 2.0 * inv * u * c1y + u * u * dyp,
                ));
                k1 += 1;
            }
            var k2: i64 = 1;
            while k2 <= 10 {
                let u = (k2 as f32) / 10.0;
                pts.push(kui_ui::point(xm, dyp + (eyp - dyp) * u));
                k2 += 1;
            }
            var k3: i64 = 1;
            while k3 <= 8 {
                let u = (k3 as f32) / 8.0;
                let inv = 1.0 - u;
                pts.push(kui_ui::point(
                    inv * inv * exp + 2.0 * inv * u * c2x + u * u * fx,
                    inv * inv * eyp + 2.0 * inv * u * c2y + u * u * fy,
                ));
                k3 += 1;
            }
            pts.push(kui_ui::point(x1, y1));
        }
    }

    if pts.len < 2 {
        return;
    }

    var base_pb = kui_ui::PathBuilder { .. };
    base_pb.move_to(pts[0]);
    var bi: i64 = 1;
    while bi < pts.len {
        base_pb.line_to(pts[bi]);
        bi += 1;
    }
    base_pb.stroke_into(dl, stroke_w, base_color, false);

    if has_pulse {
        let prog = kui_ui::clamp01(prog_in);
        let total = (pts.len - 1) as f32;
        let head = prog * total;
        let span = max(3.0, total * 0.24);
        var seg = kui_ui::PathBuilder { .. };
        var pi: i64 = 0;
        while pi + 1 < pts.len {
            let mid = (pi as f32) + 0.5;
            let dist = abs(mid - head);
            if dist <= span {
                let falloff = kui_ui::clamp01(1.0 - dist / span);
                let alpha = falloff * falloff;
                seg.reset();
                seg.move_to(pts[pi]);
                seg.line_to(pts[pi + 1]);
                seg.stroke_into(dl, stroke_w + 0.6 * alpha, pulse_color.opacity(alpha), false);
            }
            pi += 1;
        }
    }
}

// --- Active Incoming Resolution ---

fn resolve_incoming_idx(rt: const AgentRouter&) -> i64 {
    if rt.has_active_incoming {
        let found = find_request_idx(rt.requests, rt.active_incoming_id);
        if found >= 0 { return found; }
    }
    if rt.requests.len > 0 { return 0; }
    -1
}

// --- Pre-Render Interaction Handling (Zero 1-Frame Lag) ---

fn handle_interactions(rt: AgentRouter&, ui: kui_ui::Ui&, base: u64, rm: bool, zh: bool) {
    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
        || ui.key_pressed_named("space");
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

    // 1. 2-step Escape key (1: close modal + restore focus to root; 2: clear specialist filter)
    var escape_consumed = false;
    if key_escape {
        if rt.has_inspect_req {
            rt.has_inspect_req = false;
            rt.inspect_req_id.resize(0);
            ui.set_focus(base, false);
            escape_consumed = true;
        } else if rt.has_filter_agent {
            rt.has_filter_agent = false;
            rt.filter_agent_id.resize(0);
            escape_consumed = true;
        }
    }

    // 2. Modal interactions when open (note: modal_dlg_eid absorbs empty-space clicks inside dialog!)
    if !escape_consumed && rt.has_inspect_req {
        let close_id = modal_close_eid(base);
        let scrim_id = modal_scrim_eid(base);
        if ui.was_clicked(close_id)
            || (ui.is_focused(close_id) && key_activate)
            || ui.was_clicked(scrim_id)
        {
            rt.has_inspect_req = false;
            rt.inspect_req_id.resize(0);
            ui.set_focus(base, false);
        } else {
            var ai: i64 = 0;
            while ai < rt.agents.len {
                let cid = cand_eid(base, ai);
                if ui.was_clicked(cid) || (ui.is_focused(cid) && key_activate) {
                    let req_copy = rt.inspect_req_id;
                    let target_copy = rt.agents[ai].id;
                    rt.reroute_request(req_copy, target_copy, rm, zh);
                    break;
                }
                ai += 1;
            }
        }
    } else if !escape_consumed {
        // 3. Stage card clicks & keyboard activation when modal is closed
        let inc_idx = resolve_incoming_idx(rt);
        if inc_idx >= 0 {
            let inc_eid = incoming_card_eid(base);
            if ui.was_clicked(inc_eid) || (ui.is_focused(inc_eid) && key_activate) {
                let rid = rt.requests[inc_idx].id;
                rt.has_inspect_req = true;
                rt.inspect_req_id = rid;
                rt.has_last_inspect_req = true;
                rt.last_inspect_req_id = rid;
                push_event(rt, AgentRouterEvent.RequestSelected { request_id: rid });
            }
        }

        if !rt.has_inspect_req {
            let h_idx = find_human_idx(rt.agents);
            if h_idx >= 0 {
                let h_eid = human_tag_eid(base);
                if ui.was_clicked(h_eid) || (ui.is_focused(h_eid) && key_activate) {
                    let hid = rt.agents[h_idx].id;
                    var ri: i64 = 0;
                    while ri < rt.requests.len {
                        if rt.requests[ri].has_to && bytes_eq(rt.requests[ri].to, hid) {
                            let erid = rt.requests[ri].id;
                            rt.has_inspect_req = true;
                            rt.inspect_req_id = erid;
                            rt.has_last_inspect_req = true;
                            rt.last_inspect_req_id = erid;
                            break;
                        }
                        ri += 1;
                    }
                }
            }
        }

        if !rt.has_inspect_req {
            var ai: i64 = 0;
            while ai < rt.agents.len {
                if !rt.agents[ai].human {
                    let sid = rt.agents[ai].id;
                    let s_eid = spec_card_eid(base, sid);
                    if ui.was_clicked(s_eid) || (ui.is_focused(s_eid) && key_activate) {
                        if rt.has_filter_agent && bytes_eq(rt.filter_agent_id, sid) {
                            rt.has_filter_agent = false;
                            rt.filter_agent_id.resize(0);
                        } else {
                            rt.has_filter_agent = true;
                            rt.filter_agent_id = sid;
                        }
                        break;
                    }
                }
                ai += 1;
            }
        }

        if !rt.has_inspect_req {
            var ri: i64 = 0;
            while ri < rt.requests.len {
                if rt.requests[ri].status == RouterRequestStatus.Routed {
                    let rid = rt.requests[ri].id;
                    let q_eid = qitem_eid(base, rid);
                    if ui.was_clicked(q_eid) || (ui.is_focused(q_eid) && key_activate) {
                        rt.has_inspect_req = true;
                        rt.inspect_req_id = rid;
                        rt.has_last_inspect_req = true;
                        rt.last_inspect_req_id = rid;
                        push_event(rt, AgentRouterEvent.RequestSelected { request_id: rid });
                        break;
                    }
                }
                ri += 1;
            }
        }
    }

    // 4. Two-way hover cross-highlighting (`hovered_agent_id` & `hovered_req_target`)
    var next_has_agent = false;
    var next_agent_id: u8[..48] = [];
    let h_idx = find_human_idx(rt.agents);
    if h_idx >= 0 && ui.is_hovered(human_tag_eid(base)) {
        next_has_agent = true;
        next_agent_id = rt.agents[h_idx].id;
    } else {
        var ai: i64 = 0;
        while ai < rt.agents.len {
            if !rt.agents[ai].human && ui.is_hovered(spec_card_eid(base, rt.agents[ai].id)) {
                next_has_agent = true;
                next_agent_id = rt.agents[ai].id;
                break;
            }
            ai += 1;
        }
    }
    rt.has_hovered_agent = next_has_agent;
    if next_has_agent {
        rt.hovered_agent_id = next_agent_id;
    } else {
        rt.hovered_agent_id.resize(0);
    }

    var next_has_req_tgt = false;
    var next_req_tgt: u8[..48] = [];
    let inc_idx2 = resolve_incoming_idx(rt);
    if inc_idx2 >= 0 && ui.is_hovered(incoming_card_eid(base)) && rt.requests[inc_idx2].has_to {
        next_has_req_tgt = true;
        next_req_tgt = rt.requests[inc_idx2].to;
    } else {
        var ri: i64 = 0;
        while ri < rt.requests.len {
            let r_item = rt.requests[ri];
            if r_item.status == RouterRequestStatus.Routed
                && r_item.has_to
                && ui.is_hovered(qitem_eid(base, r_item.id))
            {
                next_has_req_tgt = true;
                next_req_tgt = r_item.to;
                break;
            }
            ri += 1;
        }
    }
    rt.has_hovered_req_target = next_has_req_tgt;
    if next_has_req_tgt {
        rt.hovered_req_target = next_req_tgt;
    } else {
        rt.hovered_req_target.resize(0);
    }
}

// --- Modular UI Builders (libtcc -O2 Safe) ---

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    container_w: f32,
    wide: bool,
    boot_secs: f64,
    rm: bool,
) -> kui_ui::El {
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - boot_secs) as f32) * 1000.0;
    let raw_phase = elapsed_ms / 1200.0;
    let phase = raw_phase - floor(raw_phase);
    if !rm {
        ui.request_animation_frame();
    }
    let avail_w = max(220.0, container_w - 28.0);
    let mid_w = min(236.0, avail_w);
    let hdr_left_w = min(140.0, avail_w * 0.44);
    let hdr_right_w = min(160.0, avail_w * 0.48);

    var spec_skels = kui_ui::div(ui).w_full().gap(14.0);
    if wide {
        let col_w = min(236.0, max(120.0, (avail_w - 28.0) / 3.0));
        spec_skels = spec_skels
            .flex_row()
            .justify_center()
            .child(kui::pro_skeleton_bar_shimmer(ui, col_w, 240.0, 10.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, col_w, 240.0, 10.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, col_w, 240.0, 10.0, phase));
    } else {
        spec_skels = spec_skels
            .flex_col()
            .items_center()
            .child(kui::pro_skeleton_bar_shimmer(ui, avail_w, 160.0, 10.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, avail_w, 160.0, 10.0, phase));
    }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_between()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, hdr_left_w, 18.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, hdr_right_w, 16.0, 5.0, phase)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_center()
                .gap(28.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, mid_w, 92.0, 10.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, mid_w, 110.0, 10.0, phase)),
        )
        .child(spec_skels)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .child(
            kui::pro_empty_state(
                ui,
                kui::ProIcon.Inbox,
                kui::tr(ui, "No specialist routes configured", "未配置分流目标智能体"),
                kui::tr(
                    ui,
                    "Connect specialist agents and an optional Human fallback to sort incoming requests live.",
                    "配置专项处理智能体与人工兜底通道后，即可实时展示置信度评分与分流队列。",
                ),
            )
            .id_u64(empty_eid(base)),
        )
}

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    routing_cnt: i64,
    escalated_cnt: i64,
    routed_cnt: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var stats = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0);

    if routing_cnt > 0 {
        let shown_rtg, dy_rtg = kui::pro_rolling_value(ui, hdr_rtg_eid(base), routing_cnt);
        let rtg_int = max(0, floor(shown_rtg + 0.5) as i64);
        stats = stats.child(
            kui_ui::text_el(ui, str(rtg_int, " ", kui::tr(ui, "routing", "判定中")))
                .relative()
                .top(dy_rtg)
                .text_size(12.0)
                .font_medium()
                .text_color(p.blue)
                .whitespace_nowrap(),
        );
    }

    if escalated_cnt > 0 {
        let shown_esc, dy_esc = kui::pro_rolling_value(ui, hdr_esc_eid(base), escalated_cnt);
        let esc_int = max(0, floor(shown_esc + 0.5) as i64);
        stats = stats.child(
            kui_ui::text_el(ui, str(esc_int, " ", kui::tr(ui, "needs human", "人工待办")))
                .relative()
                .top(dy_esc)
                .text_size(12.0)
                .font_medium()
                .text_color(p.amber_ink)
                .whitespace_nowrap(),
        );
    }

    let shown_rtd, dy_rtd = kui::pro_rolling_value(ui, hdr_rtd_eid(base), routed_cnt);
    let rtd_int = max(0, floor(shown_rtd + 0.5) as i64);
    stats = stats.child(
        kui_ui::text_el(ui, str(rtd_int, " ", kui::tr(ui, "routed", "已分发")))
            .relative()
            .top(dy_rtd)
            .text_size(12.0)
            .text_color(p.muted)
            .whitespace_nowrap(),
    );

    kui_ui::div(ui)
        .w_full()
        .mb(16.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(13.5)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        )
        .child(stats)
}

fn build_incoming_card(
    ui: kui_ui::Ui&,
    base: u64,
    req: const RouterRequest&,
    is_inspecting: bool,
    wide: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let conf_pct = floor(req.confidence * 100.0 + 0.5) as i64;
    let sbg = match req.status {
        Escalated => p.amber_soft,
        Routed => p.green_soft,
        Done => p.green_soft,
        _ => p.accent_soft,
    };
    let sfg = match req.status {
        Escalated => p.amber_ink,
        Routed => p.green_ink,
        Done => p.green_ink,
        _ => p.blue,
    };
    let is_settled_ok = req.status == RouterRequestStatus.Routed || req.status == RouterRequestStatus.Done;

    var status_badge = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(4.0)
        .bg(sbg)
        .flex_row()
        .items_center()
        .gap(3.5);
    if req.status == RouterRequestStatus.Routing {
        status_badge = status_badge.child(kui_ui::svg_el(ui, SPIN_ARC_SVG, 11.0, 24.0, sfg).flex_none());
    } else if is_settled_ok {
        status_badge = status_badge.child(kui::pro_check_draw(ui, inc_chk_eid(base), true, 11.5, false, p.green));
    }
    status_badge = status_badge.child(kui::pro_swap_label(
        ui,
        inc_st_eid(base),
        status_label(ui, req.status),
        11.0,
        sfg,
        true,
    ));

    let shown_conf, dy_conf = kui::pro_rolling_value(ui, inc_conf_eid(base), conf_pct);
    let conf_int = max(0, floor(shown_conf + 0.5) as i64);

    let inner = kui_ui::div(ui)
        .w_full()
        .p(2.5)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .relative()
                .rounded(8.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .p(10.0)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .min_w_0()
                        .child(
                            kui_ui::div(ui)
                                .size(22.0)
                                .flex_none()
                                .rounded(6.0)
                                .bg(p.chip)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, channel_icon(req.channel), 12.5, p.ink)),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .child(
                                    kui_ui::text_el(ui, req.title)
                                        .w_full()
                                        .text_size(12.5)
                                        .font_medium()
                                        .text_color(p.strong)
                                        .truncate(),
                                )
                                .child(
                                    kui_ui::text_el(ui, req.from)
                                        .w_full()
                                        .text_size(11.0)
                                        .text_color(p.muted)
                                        .truncate(),
                                ),
                        )
                        .child(status_badge),
                )
                .child(
                    kui_ui::text_el(ui, req.preview)
                        .w_full()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.text)
                        .truncate(),
                )
                .child(
                    kui_ui::text_el(ui, str(conf_int, "% ", kui::tr(ui, "confidence", "置信度")))
                        .relative()
                        .top(dy_conf)
                        .text_size(11.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );

    var card = build_tactile_el(
        ui,
        incoming_card_eid(base),
        str(req.title, ": ", status_label(ui, req.status)),
        10.0,
        p.tray,
        kui::pro_mix_color(p.tray, p.chip_hover, 0.45),
        p.line_soft,
        p.line_strong,
        is_inspecting,
        inner,
        p,
        rm,
    )
    .shadow(pro_card_shadow_token(p.dark));

    if wide {
        card = card.w(286.0);
    } else {
        card = card.w_full();
    }
    card
}

fn build_router_card(
    ui: kui_ui::Ui&,
    base: u64,
    router: const RouterAgent&,
    router_busy: bool,
    has_inc: bool,
    inc_title: const u8[:],
    conf_val: f32,
    wide: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let conf_pct = floor(conf_val * 100.0 + 0.5) as i64;
    let conf_col = if conf_val < 0.65 { p.amber } else { p.blue };
    let router_seed = str(router.model, " ", router.id);

    let act_child = if router_busy && !rm {
        kui::pro_shimmer_text(ui, router_act_shim_eid(base), router.activity, p.text, p.strong, 12.0, 16.0)
    } else {
        kui_ui::text_el(ui, router.activity)
            .w_full()
            .text_size(12.0)
            .line_height(16.0)
            .text_color(p.text)
            .truncate()
    };

    let shown_conf, dy_conf = kui::pro_rolling_value(ui, hub_conf_eid(base), conf_pct);
    let conf_int = max(0, floor(shown_conf + 0.5) as i64);

    let inner_card = kui_ui::div(ui)
        .w_full()
        .relative()
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(10.0)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_w_0()
                .child(build_agent_avatar(ui, router_seed, p.blue, 24.0, router_busy, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, router.name)
                                .w_full()
                                .text_size(13.0)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .min_w_0()
                                .child(kui::brand_mark_el(ui, infer_provider_brand(router.model), 11.0, p.ink).flex_none())
                                .child(
                                    kui_ui::text_el(ui, router.model)
                                        .flex_1()
                                        .min_w_0()
                                        .text_size(11.0)
                                        .text_color(p.muted)
                                        .truncate(),
                                ),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(p.accent_soft)
                        .flex_row()
                        .items_center()
                        .child(kui::pro_swap_label(
                            ui,
                            hub_st_eid(base),
                            if router_busy { kui::tr(ui, "Routing", "分析中") } else { kui::tr(ui, "Ready", "监听中") },
                            11.0,
                            p.blue,
                            true,
                        )),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(16.0)
                .overflow_hidden()
                .flex_row()
                .items_center()
                .child(act_child),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(14.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(kui::pro_spring_bar_keyed(ui, conf_bar_eid(base), conf_val, conf_col, p.chip, 3.0, 2.0)),
                )
                .child(
                    kui_ui::text_el(ui, str(conf_int, "% ", kui::tr(ui, "sure", "确信")))
                        .relative()
                        .top(dy_conf)
                        .text_size(11.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                        .flex_none(),
                ),
        );

    var card = kui_ui::div(ui)
        .id_u64(router_card_eid(base))
        .rounded(10.0)
        .bg(p.tray)
        .border_1()
        .border_color(p.line_soft)
        .shadow(pro_card_shadow_token(p.dark))
        .p(2.5)
        .flex_col()
        .child(inner_card);

    if has_inc {
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .h(21.0)
                .px_pad(7.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .min_w_0()
                .child(kui_ui::svg_el(ui, CORNER_ARROW_SVG, 11.0, 24.0, p.muted).flex_none())
                .child(
                    kui_ui::text_el(ui, inc_title)
                        .flex_1()
                        .min_w_0()
                        .text_size(11.0)
                        .text_color(p.muted)
                        .truncate(),
                ),
        );
    }

    if wide {
        card = card.w(286.0);
    } else {
        card = card.w_full();
    }
    card
}

fn build_human_tag(
    ui: kui_ui::Ui&,
    base: u64,
    h_cnt: i64,
    glowing: bool,
    is_focused_target: bool,
    human_op: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let rest_bg = if glowing || h_cnt > 0 { p.amber_soft } else { p.card };
    let rest_bdr = if h_cnt > 0 { p.amber } else { p.line_strong };
    let hov_bdr = if h_cnt > 0 { p.amber } else { p.blue };

    let shown_h, dy_h = kui::pro_rolling_value(ui, human_cnt_eid(base), h_cnt);
    let h_int = max(0, floor(shown_h + 0.5) as i64);

    let inner = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .size(16.0)
                .rounded(4.0)
                .bg(p.primary)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.User, 10.0, p.on_primary)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Human", "人工坐席"))
                .text_size(11.5)
                .font_medium()
                .text_color(if h_cnt > 0 { p.amber_ink } else { p.ink })
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, str(h_int))
                .relative()
                .top(dy_h)
                .text_size(11.5)
                .font_semibold()
                .text_color(if h_cnt > 0 { p.amber_ink } else { p.muted })
                .whitespace_nowrap(),
        );

    build_tactile_pill(
        ui,
        human_tag_eid(base),
        str("Human fallback: ", h_cnt),
        rest_bg,
        kui::pro_mix_color(rest_bg, p.chip_hover, 0.50),
        rest_bdr,
        hov_bdr,
        is_focused_target,
        inner,
        p,
        rm,
    )
    .opacity(human_op)
}

fn build_tags_strip(ui: kui_ui::Ui&, tags: const RouterTag[:], p: kui::ProPalette) -> kui_ui::El {
    var strip = kui_ui::div(ui).flex_row().flex_wrap().gap(4.0);
    var ti: i64 = 0;
    while ti < tags.len {
        strip = strip.child(
            kui_ui::div(ui)
                .h(17.0)
                .px_pad(5.0)
                .rounded(4.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, tags[ti].buf)
                        .text_size(10.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
        ti += 1;
    }
    strip
}

fn build_queue_box(
    ui: kui_ui::Ui&,
    base: u64,
    sid: const u8[:],
    requests: const RouterRequest[:],
    q_cnt: i64,
    has_inspect: bool,
    inspect_id: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let shown_q, dy_q = kui::pro_rolling_value(ui, spec_qpill_eid(base, sid), q_cnt);
    let q_int = max(0, floor(shown_q + 0.5) as i64);

    var queue_box = kui_ui::div(ui)
        .w_full()
        .p(8.0)
        .rounded(10.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line_soft)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(2.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Task queue", "任务队列"))
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded(4.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, str(q_int))
                                .relative()
                                .top(dy_q)
                                .text_size(11.0)
                                .font_medium()
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        );

    if q_cnt == 0 {
        return queue_box.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(18.0)
                .rounded(7.0)
                .border_1()
                .border_color(p.line_soft)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No tasks yet", "暂无排队任务"))
                        .text_size(11.5)
                        .text_color(p.faint),
                ),
        );
    }

    var shown: i64 = 0;
    var ri: i64 = 0;
    while ri < requests.len && shown < 3 {
        let qreq = requests[ri];
        if qreq.status == RouterRequestStatus.Routed && qreq.has_to && bytes_eq(qreq.to, sid) {
            shown += 1;
            let qconf = floor(qreq.confidence * 100.0 + 0.5) as i64;
            let is_sel = has_inspect && bytes_eq(inspect_id, qreq.id);

            var inner = kui_ui::div(ui)
                .w_full()
                .p(9.0)
                .flex_col()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .justify_between()
                        .gap(8.0)
                        .min_w_0()
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .max_h(33.0)
                                .overflow_hidden()
                                .child(
                                    kui_ui::text_el(ui, qreq.title)
                                        .w_full()
                                        .text_size(12.0)
                                        .line_height(16.5)
                                        .font_medium()
                                        .text_color(p.strong),
                                ),
                        )
                        .child(
                            kui_ui::text_el(ui, str(qconf, "%"))
                                .flex_none()
                                .text_size(11.0)
                                .font_medium()
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .min_w_0()
                        .child(kui::pro_icon(ui, channel_icon(qreq.channel), 11.5, p.muted).flex_none())
                        .child(
                            kui_ui::text_el(ui, qreq.from)
                                .flex_1()
                                .min_w_0()
                                .text_size(11.0)
                                .text_color(p.muted)
                                .truncate(),
                        ),
                );

            if qreq.tags.len > 0 {
                inner = inner.child(build_tags_strip(ui, qreq.tags, p));
            }

            let qcard = build_tactile_el(
                ui,
                qitem_eid(base, qreq.id),
                str(qreq.title, " · ", qconf, "%"),
                7.0,
                p.card,
                kui::pro_mix_color(p.card, p.hover, 0.75),
                p.line,
                p.line_strong,
                is_sel,
                inner,
                p,
                rm,
            )
            .w_full()
            .shadow(pro_card_shadow_token(p.dark));

            queue_box = queue_box.child(qcard);
        }
        ri += 1;
    }

    queue_box
}

fn build_specialist_columns(
    ui: kui_ui::Ui&,
    base: u64,
    agents: const RouterAgent[:],
    requests: const RouterRequest[:],
    glows: const ArrivalGlow[:],
    has_focus_target: bool,
    focus_target: const u8[:],
    has_filter: bool,
    filter_id: const u8[:],
    has_inspect: bool,
    inspect_id: const u8[:],
    wide: bool,
    now_s: f64,
    p: kui::ProPalette,
    rm: bool,
    spec_vis_out: f32[>..]&,
    spec_spot_out: f32[>..]&,
) -> kui_ui::El {
    var spec_row = kui_ui::div(ui)
        .w_full()
        .mt(if wide { 36.0 } else { 18.0 });
    if wide {
        spec_row = spec_row.flex_row().items_start().gap(12.0);
    } else {
        spec_row = spec_row.flex_col().gap(14.0);
    }

    var ai: i64 = 0;
    while ai < agents.len {
        let spec = agents[ai];
        if !spec.human {
            let sid = spec.id;
            let acol = specialist_color(ai, spec, p);

            var q_cnt: i64 = 0;
            var ri: i64 = 0;
            while ri < requests.len {
                let rq = requests[ri];
                if rq.status == RouterRequestStatus.Routed && rq.has_to && bytes_eq(rq.to, sid) {
                    q_cnt += 1;
                }
                ri += 1;
            }

            let dimmed = has_focus_target && !bytes_eq(focus_target, sid);
            let spotlighted = has_focus_target && bytes_eq(focus_target, sid);
            let col_op = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                spec_op_eid(base, sid),
                if dimmed { 0.32 } else { 1.0 },
                0.22,
            ));
            let link_spot = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                spec_spot_eid(base, sid),
                if spotlighted { 1.0 } else { 0.0 },
                0.22,
            ));
            spec_vis_out.push(col_op);
            spec_spot_out.push(link_spot);

            let is_filtered = has_filter && bytes_eq(filter_id, sid);
            let spec_seed = str(spec.model, " ", sid);
            let load_val = kui_ui::clampf(spec.load + q_cnt * 0.14, 0.08, 0.96);

            let shown_q, dy_q = kui::pro_rolling_value(ui, spec_qcnt_eid(base, sid), q_cnt);
            let q_int = max(0, floor(shown_q + 0.5) as i64);

            var inner_box = kui_ui::div(ui)
                .w_full()
                .relative()
                .overflow_hidden()
                .rounded(8.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .p(10.0)
                .flex_col()
                .gap(6.0);

            // Arrival glow top gradient wash (`linear_gradient(180deg, acol(alpha) -> transparent)`)
            let glow_started, has_glow = find_arrival_glow(glows, sid);
            if has_glow && !rm {
                let age = kui_ui::clamp01(((now_s - glow_started) as f32) / 0.95);
                let g_alpha = (1.0 - kui::pro_ease(age)) * (if p.dark { 0.30 } else { 0.22 });
                if g_alpha > 0.003 {
                    inner_box = inner_box.child(
                        kui_ui::div(ui)
                            .absolute()
                            .inset_0()
                            .rounded(8.0)
                            .bg_gradient(acol.opacity(g_alpha), kgpui::transparent_black(), 1.5707963),
                    );
                }
            }

            inner_box = inner_box
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .min_w_0()
                        .child(build_agent_avatar(ui, spec_seed, acol, 24.0, q_cnt > 0, p))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .child(
                                    kui_ui::text_el(ui, spec.name)
                                        .w_full()
                                        .text_size(13.0)
                                        .font_medium()
                                        .text_color(p.strong)
                                        .truncate(),
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(4.0)
                                        .min_w_0()
                                        .child(kui::brand_mark_el(ui, infer_provider_brand(spec.model), 11.0, p.ink).flex_none())
                                        .child(
                                            kui_ui::text_el(ui, spec.model)
                                                .flex_1()
                                                .min_w_0()
                                                .text_size(11.0)
                                                .text_color(p.muted)
                                                .truncate(),
                                        ),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .h(18.0)
                                .px_pad(6.0)
                                .flex_none()
                                .rounded(4.0)
                                .bg(if q_cnt > 0 { p.accent_soft } else { p.chip })
                                .flex_row()
                                .items_center()
                                .child(kui::pro_swap_label(
                                    ui,
                                    spec_st_eid(base, sid),
                                    if q_cnt > 0 { kui::tr(ui, "Active", "处理中") } else { kui::tr(ui, "Idle", "空闲") },
                                    11.0,
                                    if q_cnt > 0 { p.blue } else { p.muted },
                                    true,
                                )),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, spec.activity)
                        .w_full()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.text)
                        .truncate(),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(14.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .child(kui::pro_spring_bar_keyed(ui, spec_load_eid(base, sid), load_val, acol, p.chip, 3.0, 2.0)),
                        )
                        .child(
                            kui_ui::text_el(ui, str(q_int, " ", kui::tr(ui, "in queue", "条排队")))
                                .relative()
                                .top(dy_q)
                                .text_size(11.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                                .flex_none(),
                        ),
                );

            let spec_card = build_tactile_el(
                ui,
                spec_card_eid(base, sid),
                str(spec.name, ", ", q_cnt, " in queue"),
                10.0,
                p.tray,
                kui::pro_mix_color(p.tray, p.chip_hover, 0.45),
                if is_filtered { acol } else { p.line_soft },
                acol,
                is_filtered,
                kui_ui::div(ui).w_full().p(2.5).flex_col().child(inner_box),
                p,
                rm,
            )
            .w_full()
            .shadow(pro_card_shadow_token(p.dark));

            let queue_box = build_queue_box(
                ui,
                base,
                sid,
                requests,
                q_cnt,
                has_inspect,
                inspect_id,
                p,
                rm,
            );

            var col_el = kui_ui::div(ui)
                .opacity(col_op)
                .flex_col()
                .gap(8.0)
                .child(spec_card)
                .child(queue_box);
            if wide {
                col_el = col_el.flex_1().min_w_0();
            } else {
                col_el = col_el.w_full();
            }
            spec_row = spec_row.child(col_el);
        }
        ai += 1;
    }

    spec_row
}

fn build_connectors_canvas(
    ui: kui_ui::Ui&,
    base: u64,
    agents: const RouterAgent[:],
    has_inc: bool,
    wide: bool,
    inner_w: f32,
    flight: RoutingFlight,
    human_op: f32,
    human_spot: f32,
    in_spot: f32,
    spec_vis: const f32[:],
    spec_spot: const f32[:],
    now_s: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    // Compute Stage 1 (Incoming -> Router) and Stage 2 (Router -> Target) flight pulse progress
    var has_in_prog = false;
    var in_prog: f32 = 0.0;
    var has_out_prog = false;
    var out_prog: f32 = 0.0;
    var out_target: u8[..48] = [];

    if flight.active && !rm {
        let el = max(0.0, (now_s - flight.started) as f32);
        if flight.two_stage {
            if el < 0.60 {
                has_in_prog = true;
                in_prog = kui::pro_ease(el / 0.60);
            } else {
                let t2 = kui_ui::clamp01((el - 0.60) / 0.85);
                has_out_prog = true;
                out_prog = kui::pro_ease(t2);
                out_target = flight.target_id;
            }
        } else {
            let t = kui_ui::clamp01(el / 0.72);
            has_out_prog = true;
            out_prog = kui::pro_ease(t);
            out_target = flight.target_id;
        }
    }

    let link_blue = if p.dark { p.blue.opacity(0.68) } else { kui_ui::rgb(0x83c7fe) };
    let pulse_blue = p.blue;
    let pulse_orange = p.orange;

    let flow_b = ui.bounds_of(flow_eid(base));
    let rtr_b = ui.bounds_of(router_card_eid(base));
    let use_measured = flow_b.size.width > 20.0
        && flow_b.size.height > 20.0
        && rtr_b.size.width > 20.0
        && abs(flow_b.size.width - inner_w) <= 6.0;

    if !use_measured && !rm {
        ui.request_animation_frame();
    }

    var cw = inner_w;
    var ch: f32 = 520.0;
    var dl = kui_ui::DrawList { .. };

    if use_measured {
        cw = flow_b.size.width;
        ch = flow_b.size.height;
        let ox = flow_b.origin.x;
        let oy = flow_b.origin.y;

        let r_left = rtr_b.origin.x - ox;
        let r_right = r_left + rtr_b.size.width;
        let r_top = rtr_b.origin.y - oy;
        let r_bottom = r_top + rtr_b.size.height;
        let r_cx = r_left + rtr_b.size.width * 0.5;
        let r_inner_cy = if has_inc {
            r_top + (rtr_b.size.height - 21.0) * 0.5
        } else {
            r_top + rtr_b.size.height * 0.5
        };

        // 1) Incoming -> Router vertical connector
        if has_inc {
            let inc_b = ui.bounds_of(incoming_card_eid(base));
            if inc_b.size.width > 10.0 {
                let ip0x = inc_b.origin.x - ox + inc_b.size.width * 0.5;
                let ip0y = inc_b.origin.y - oy + inc_b.size.height;
                let in_c = kui::pro_mix_color(link_blue, pulse_blue, in_spot * 0.60);
                paint_connector_pulse(
                    dl,
                    ip0x,
                    ip0y,
                    r_cx,
                    r_top,
                    6.0,
                    true,
                    in_c,
                    pulse_blue,
                    has_in_prog,
                    in_prog,
                    1.5 + 0.35 * in_spot,
                );
                paint_ring_dot(dl, ip0x, ip0y, 3.0, p.card, in_c, 1.5);
            }
        }

        // 2) Router -> Specialist bottom S-bends
        var spec_ord: i64 = 0;
        var ai: i64 = 0;
        while ai < agents.len {
            if !agents[ai].human {
                let sid = agents[ai].id;
                let sb = ui.bounds_of(spec_card_eid(base, sid));
                if sb.size.width > 10.0 {
                    let sp1x = sb.origin.x - ox + sb.size.width * 0.5;
                    let sp1y = sb.origin.y - oy;
                    let has_p = has_out_prog && bytes_eq(out_target, sid);
                    let vis = if spec_ord < spec_vis.len { spec_vis[spec_ord] } else { 1.0 };
                    let spot = if spec_ord < spec_spot.len { spec_spot[spec_ord] } else { 0.0 };
                    let base_alpha = if has_p {
                        0.85
                    } else {
                        kui_ui::clampf(0.45 * vis + 0.45 * spot, 0.14, 0.92)
                    };
                    paint_connector_pulse(
                        dl,
                        r_cx,
                        r_bottom,
                        sp1x,
                        sp1y,
                        8.0,
                        true,
                        link_blue.opacity(base_alpha),
                        pulse_blue,
                        has_p,
                        out_prog,
                        1.5 + 0.45 * spot,
                    );
                }
                spec_ord += 1;
            }
            ai += 1;
        }
        paint_ring_dot(dl, r_cx, r_bottom, 3.0, p.card, link_blue, 1.5);

        // 3) Router -> Human horizontal connector + ring dot + escalation pulse
        let h_idx = find_human_idx(agents);
        if h_idx >= 0 {
            let hb = ui.bounds_of(human_tag_eid(base));
            if hb.size.width > 10.0 {
                let h_left = hb.origin.x - ox;
                let h_cy = hb.origin.y - oy + hb.size.height * 0.5;
                if h_left > r_right + 8.0 {
                    let hp0x = r_right;
                    let hp0y = r_inner_cy;
                    let hp1x = h_left - 2.0;
                    let hp1y = h_cy;
                    let has_hp = has_out_prog && bytes_eq(out_target, agents[h_idx].id);
                    let h_alpha = kui_ui::clampf(0.38 * human_op + 0.50 * human_spot, 0.14, 0.90);
                    let h_base_c = kui::pro_mix_color(
                        link_blue.opacity(h_alpha),
                        pulse_orange.opacity(0.88),
                        human_spot * 0.70,
                    );
                    paint_connector_pulse(
                        dl,
                        hp0x,
                        hp0y,
                        hp1x,
                        hp1y,
                        6.0,
                        false,
                        h_base_c,
                        pulse_orange,
                        has_hp,
                        out_prog,
                        1.5 + 0.45 * human_spot,
                    );
                    paint_ring_dot(dl, hp0x, hp0y, 3.0, p.card, link_blue, 1.5);
                }
            }
        }
    } else {
        // First-frame analytic fallback so even frame-1 snapshots render accurate connectors.
        let r_cx = cw * 0.5;
        let inc_h: f32 = if has_inc { 96.0 } else { 0.0 };
        let r_top: f32 = inc_h + (if wide { 34.0 } else { 16.0 });
        let r_h: f32 = if has_inc { 120.0 } else { 99.0 };
        let r_bottom = r_top + r_h;
        let r_w: f32 = if wide { 286.0 } else { cw };
        let r_right = r_cx + r_w * 0.5;
        let r_inner_cy = if has_inc { r_top + (r_h - 21.0) * 0.5 } else { r_top + r_h * 0.5 };

        if has_inc {
            let in_c = kui::pro_mix_color(link_blue, pulse_blue, in_spot * 0.60);
            paint_connector_pulse(dl, r_cx, inc_h, r_cx, r_top, 6.0, true, in_c, pulse_blue, has_in_prog, in_prog, 1.5 + 0.35 * in_spot);
            paint_ring_dot(dl, r_cx, inc_h, 3.0, p.card, in_c, 1.5);
        }

        var spec_cnt: i64 = 0;
        var si: i64 = 0;
        while si < agents.len {
            if !agents[si].human { spec_cnt += 1; }
            si += 1;
        }
        let spec_top = r_bottom + (if wide { 36.0 } else { 56.0 });
        var ord: i64 = 0;
        var ai: i64 = 0;
        while ai < agents.len {
            if !agents[ai].human {
                let sid = agents[ai].id;
                let has_p = has_out_prog && bytes_eq(out_target, sid);
                let vis = if ord < spec_vis.len { spec_vis[ord] } else { 1.0 };
                let spot = if ord < spec_spot.len { spec_spot[ord] } else { 0.0 };
                let base_alpha = if has_p { 0.85 } else { kui_ui::clampf(0.45 * vis + 0.45 * spot, 0.14, 0.92) };
                let sp1x: f32 = if wide && spec_cnt > 0 {
                    let col_w = (cw - 12.0 * (spec_cnt - 1)) / spec_cnt;
                    ord * (col_w + 12.0) + col_w * 0.5
                } else {
                    r_cx
                };
                let sp1y: f32 = if wide { spec_top } else { spec_top + ord * 260.0 };
                paint_connector_pulse(dl, r_cx, r_bottom, sp1x, sp1y, 8.0, true, link_blue.opacity(base_alpha), pulse_blue, has_p, out_prog, 1.5 + 0.45 * spot);
                ord += 1;
            }
            ai += 1;
        }
        paint_ring_dot(dl, r_cx, r_bottom, 3.0, p.card, link_blue, 1.5);

        let h_idx = find_human_idx(agents);
        if wide && h_idx >= 0 {
            let h_left = cw - 12.0 - 94.0;
            if h_left > r_right + 8.0 {
                let has_hp = has_out_prog && bytes_eq(out_target, agents[h_idx].id);
                let h_alpha = kui_ui::clampf(0.38 * human_op + 0.50 * human_spot, 0.14, 0.90);
                let h_base_c = kui::pro_mix_color(link_blue.opacity(h_alpha), pulse_orange.opacity(0.88), human_spot * 0.70);
                paint_connector_pulse(dl, r_right, r_inner_cy, h_left - 2.0, r_top + r_h * 0.5, 6.0, false, h_base_c, pulse_orange, has_hp, out_prog, 1.5 + 0.45 * human_spot);
                paint_ring_dot(dl, r_right, r_inner_cy, 3.0, p.card, link_blue, 1.5);
            }
        }
    }

    kui_ui::canvas_el(ui, cw, ch, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

fn build_modal_candidates(
    ui: kui_ui::Ui&,
    base: u64,
    req: const RouterRequest&,
    agents: const RouterAgent[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var candidates = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .pb(8.0)
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0);

    var ai: i64 = 0;
    while ai < agents.len {
        let ag = agents[ai];
        let acol = specialist_color(ai, ag, p);
        let score = find_score_for_agent(req, ag);
        let sc_pct = floor(score * 100.0 + 0.5) as i64;
        let is_current = req.has_to && bytes_eq(req.to, ag.id);

        let av_el = if ag.human {
            kui_ui::div(ui)
                .size(22.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.primary)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.User, 12.0, p.on_primary))
        } else {
            let cand_seed = str(ag.model, " ", ag.id);
            build_agent_avatar(ui, cand_seed, acol, 22.0, false, p)
        };

        let shown_sc, dy_sc = kui::pro_rolling_value(ui, cand_pct_eid(base, req.id, ai), score * 100.0);
        let pct_int = max(0, floor(shown_sc + 0.5) as i64);

        var pill = kui_ui::div(ui)
            .h(22.0)
            .px_pad(7.0)
            .flex_none()
            .rounded(5.0)
            .bg(if is_current { p.chip } else { p.card })
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(4.0);
        if is_current {
            pill = pill.child(kui::pro_check_draw(ui, cand_chk_eid(base, req.id, ai), true, 12.0, false, p.green));
        }
        pill = pill.child(kui::pro_swap_label(
            ui,
            cand_lbl_eid(base, req.id, ai),
            if is_current { kui::tr(ui, "Assigned", "当前分配") } else { kui::tr(ui, "Reroute", "改派") },
            11.0,
            if is_current { p.muted } else { p.ink },
            true,
        ));

        let row_content = kui_ui::div(ui)
            .w_full()
            .p(7.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(av_el)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .gap(6.0)
                            .child(
                                kui_ui::text_el(ui, ag.name)
                                    .flex_1()
                                    .min_w_0()
                                    .text_size(12.5)
                                    .font_medium()
                                    .text_color(p.strong)
                                    .truncate(),
                            )
                            .child(
                                kui_ui::text_el(ui, str(pct_int, "%"))
                                    .relative()
                                    .top(dy_sc)
                                    .flex_none()
                                    .text_size(11.5)
                                    .font_medium()
                                    .text_color(if is_current { p.ink } else { p.muted })
                                    .whitespace_nowrap(),
                            ),
                    )
                    .child(kui::pro_spring_bar_keyed(
                        ui,
                        cand_bar_eid(base, req.id, ai),
                        score,
                        acol,
                        p.chip,
                        3.0,
                        2.0,
                    )),
            )
            .child(pill);

        candidates = candidates.child(
            build_tactile_el(
                ui,
                cand_eid(base, ai),
                str(ag.name, " ", sc_pct, "%"),
                7.0,
                if is_current { p.select } else { p.subtle },
                p.hover,
                if is_current { p.line_strong } else { kgpui::transparent_black() },
                p.line_strong,
                is_current,
                row_content,
                p,
                rm,
            )
            .w_full(),
        );
        ai += 1;
    }

    candidates
}

fn build_score_modal(
    ui: kui_ui::Ui&,
    base: u64,
    req: const RouterRequest&,
    agents: const RouterAgent[:],
    modal_open: bool,
    modal_amt: f32,
    container_w: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let conf_pct = floor(req.confidence * 100.0 + 0.5) as i64;
    let dlg_w = min(356.0, max(240.0, container_w - 32.0));
    let close_btn = build_close_icon_btn(
        ui,
        modal_close_eid(base),
        kui::tr(ui, "Close routing breakdown", "关闭路由评分详情"),
        p,
        rm,
    );
    let candidates = build_modal_candidates(ui, base, req, agents, p, rm);

    var dialog = kui_ui::div(ui)
        .id_u64(modal_dlg_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(req.title)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_w_0()
                .child(
                    kui_ui::div(ui)
                        .size(24.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, channel_icon(req.channel), 13.0, p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, req.title)
                                .w_full()
                                .text_size(13.5)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate(),
                        )
                        .child(
                            kui_ui::text_el(ui, str(req.from, " · ", conf_pct, "% ", kui::tr(ui, "sure", "置信度")))
                                .w_full()
                                .text_size(11.5)
                                .text_color(p.muted)
                                .truncate(),
                        ),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::text_el(ui, req.preview)
                .w_full()
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.text),
        );

    if req.reason.len > 0 {
        dialog = dialog.child(
            kui_ui::div(ui)
                .w_full()
                .p(7.0)
                .rounded(6.0)
                .bg(p.accent_soft)
                .child(
                    kui_ui::text_el(ui, req.reason)
                        .w_full()
                        .text_size(11.5)
                        .line_height(16.0)
                        .text_color(p.blue),
                ),
        );
    }
    dialog = dialog.child(candidates);

    let vtx_key = kui_ui::eid_hash(req.id) as! i64;
    let dialog_body = kui::pro_view_transition(ui, modal_vtx_eid(base), vtx_key, dialog);
    let scrim_a = (if p.dark { 0.46 } else { 0.20 }) * modal_amt;

    var scrim = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_a))
        .flex_row()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w(dlg_w)
                .relative()
                .top(8.0 * (1.0 - modal_amt))
                .opacity(modal_amt)
                .flex_col()
                .child(dialog_body),
        );
    if modal_open {
        scrim = scrim.id_u64(modal_scrim_eid(base));
    }
    scrim
}

// --- Main Render Entry Point ---

fn render(rt: AgentRouter&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(rt.id_str());

    if advance_flight(rt, rm) {
        ui.request_animation_frame();
    }

    let title_str: const u8[:] = if rt.has_title {
        rt.title_buf
    } else {
        kui::tr(ui, "Support inbox", "智能客服分流台")
    };

    // Measure actual laid-out root width (frameless w_full(), zero mobile overflow)
    let measured = ui.bounds_of(base).size.width;
    var container_w: f32 = rt.measured_width;
    if measured > 20.0 {
        let eff_w: f32 = if ui.viewport_w > 20.0 && measured > ui.viewport_w + 1.0 {
            ui.viewport_w
        } else {
            measured
        };
        if abs(rt.measured_width - eff_w) > 1.0 {
            rt.measured_width = eff_w;
            if !rm { ui.request_animation_frame(); }
        }
        container_w = eff_w;
    } else if ui.viewport_w > 20.0 {
        rt.measured_width = ui.viewport_w;
        container_w = ui.viewport_w;
    }
    let wide = container_w >= 700.0;

    if rt.loading {
        return build_loading_view(ui, base, title_str, container_w, wide, rt.boot_secs, rm);
    }

    if rt.empty || rt.agents.len == 0 {
        return build_empty_view(ui, base, title_str);
    }

    // Process clicks, Escape key, and live hover BEFORE rendering header/stage/modal (zero 1-frame lag)
    handle_interactions(rt, ui, base, rm, zh);

    // Header counts computed against post-interaction state
    var routing_cnt: i64 = 0;
    var escalated_cnt: i64 = 0;
    var routed_cnt: i64 = 0;
    var ci: i64 = 0;
    while ci < rt.requests.len {
        let st = rt.requests[ci].status;
        if st == RouterRequestStatus.Routing { routing_cnt += 1; }
        if st == RouterRequestStatus.Escalated { escalated_cnt += 1; }
        if st == RouterRequestStatus.Routed { routed_cnt += 1; }
        ci += 1;
    }

    let header = build_header(ui, base, title_str, routing_cnt, escalated_cnt, routed_cnt, p);

    // Focus target priority: hovered_agent -> hovered_req_target -> filter_agent
    var has_focus_target = false;
    var focus_target: u8[..48] = [];
    if rt.has_hovered_agent {
        has_focus_target = true;
        focus_target = rt.hovered_agent_id;
    } else if rt.has_hovered_req_target {
        has_focus_target = true;
        focus_target = rt.hovered_req_target;
    } else if rt.has_filter_agent {
        has_focus_target = true;
        focus_target = rt.filter_agent_id;
    }

    // Stage 1: Incoming Request Card (safe when `rt.requests` is empty!)
    let inc_idx = resolve_incoming_idx(rt);
    let has_inc = inc_idx >= 0;
    let inc_title: u8[..96] = if has_inc { rt.requests[inc_idx].title } else { [] };
    let conf_val: f32 = if has_inc { rt.requests[inc_idx].confidence } else { 0.92 };

    let incoming_el = if has_inc {
        let is_insp = rt.has_inspect_req && bytes_eq(rt.inspect_req_id, rt.requests[inc_idx].id);
        build_incoming_card(ui, base, rt.requests[inc_idx], is_insp, wide, p, rm)
    } else {
        kui_ui::div(ui)
    };

    // Stage 2: Router Card + Human Fallback Tag
    let router_busy = rt.flight.active;
    let router_card = build_router_card(
        ui,
        base,
        rt.router,
        router_busy,
        has_inc,
        inc_title,
        conf_val,
        wide,
        p,
        rm,
    );

    let h_idx = find_human_idx(rt.agents);
    let has_human = h_idx >= 0;
    let human_id: u8[..48] = if has_human { rt.agents[h_idx].id } else { [] };
    let human_dimmed = has_focus_target && has_human && !bytes_eq(focus_target, human_id);
    let human_is_focus = has_focus_target && has_human && bytes_eq(focus_target, human_id);
    let human_op = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        human_op_eid(base),
        if human_dimmed { 0.34 } else { 1.0 },
        0.22,
    ));
    let human_spot = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        human_spot_eid(base),
        if human_is_focus { 1.0 } else { 0.0 },
        0.22,
    ));
    let in_spot = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        in_spot_eid(base),
        if has_focus_target { 1.0 } else { 0.0 },
        0.22,
    ));

    var router_stage_row = kui_ui::div(ui).w_full();
    if wide {
        router_stage_row = router_stage_row
            .mt(34.0)
            .relative()
            .flex_row()
            .items_center()
            .justify_center()
            .child(router_card);
        if has_human {
            let h_cnt = rt.queue_len(human_id);
            let h_tag = build_human_tag(
                ui,
                base,
                h_cnt,
                rt.has_arrival_glow(human_id),
                human_is_focus,
                human_op,
                p,
                rm,
            );
            router_stage_row = router_stage_row.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(0.0)
                    .bottom(0.0)
                    .right(12.0)
                    .flex_row()
                    .items_center()
                    .child(h_tag),
            );
        }
    } else {
        router_stage_row = router_stage_row
            .mt(16.0)
            .flex_col()
            .gap(10.0)
            .child(router_card);
        if has_human {
            let h_cnt = rt.queue_len(human_id);
            let h_tag = build_human_tag(
                ui,
                base,
                h_cnt,
                rt.has_arrival_glow(human_id),
                human_is_focus,
                human_op,
                p,
                rm,
            );
            router_stage_row = router_stage_row.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .child(h_tag),
            );
        }
    }

    // Stage 3: Specialist Columns + Task Queues
    let now_s = kui_ui::now_secs();
    var spec_vis: f32[>..] = [];
    var spec_spot: f32[>..] = [];
    let spec_row = build_specialist_columns(
        ui,
        base,
        rt.agents,
        rt.requests,
        rt.arrival_glows,
        has_focus_target,
        focus_target,
        rt.has_filter_agent,
        rt.filter_agent_id,
        rt.has_inspect_req,
        rt.inspect_req_id,
        wide,
        now_s,
        p,
        rm,
        spec_vis,
        spec_spot,
    );

    // Vector Connectors Canvas (Incoming->Router, Router->Specialists, Router->Human)
    let inner_w = max(240.0, container_w - 24.0);
    let connectors_canvas = build_connectors_canvas(
        ui,
        base,
        rt.agents,
        has_inc,
        wide,
        inner_w,
        rt.flight,
        human_op,
        human_spot,
        in_spot,
        spec_vis,
        spec_spot,
        now_s,
        p,
        rm,
    );

    var flow_wrap = kui_ui::div(ui)
        .id_u64(flow_eid(base))
        .w_full()
        .relative()
        .flex_col();
    if wide {
        flow_wrap = flow_wrap.items_center();
    }
    flow_wrap = flow_wrap
        .child(connectors_canvas)
        .child(incoming_el)
        .child(router_stage_row)
        .child(spec_row);

    // Frameless transparent root (`w_full().p(12.0)`, matching agent_router.rs:2161-2162)
    var root_el = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .p(12.0)
        .relative()
        .flex_col()
        .child(header)
        .child(flow_wrap);

    // Animated Score Breakdown & Manual Reroute Modal (`pro_phase` 0.20/0.16 + `pro_view_transition`)
    let modal_amt = kui::pro_phase(ui, modal_pres_eid(base), rt.has_inspect_req, 0.20, 0.16);
    if rt.has_inspect_req || modal_amt > 0.003 {
        let shown_id: u8[..48] = if rt.has_inspect_req {
            rt.inspect_req_id
        } else if rt.has_last_inspect_req {
            rt.last_inspect_req_id
        } else {
            []
        };
        let modal_idx = find_request_idx(rt.requests, shown_id);
        if modal_idx >= 0 {
            root_el = root_el.child(build_score_modal(
                ui,
                base,
                rt.requests[modal_idx],
                rt.agents,
                rt.has_inspect_req,
                modal_amt,
                container_w,
                p,
                rm,
            ));
        }
    }

    // Floating timed toast banner (`pro_timed_toast`)
    if rt.has_toast {
        let t_eid = toast_eid(base);
        let msg = str(kui::tr(ui, "Rerouted to ", "已改派至 "), rt.toast_target_name);
        let toast_el = kui::pro_timed_toast(ui, t_eid, rt.toast_timer, msg);
        let eff_age = ((if ui.is_hovered(t_eid) && rt.toast_timer.hover_start >= 0.0 {
            rt.toast_timer.hover_start
        } else {
            now_s
        }) - rt.toast_timer.started - rt.toast_timer.paused) as f32;
        if eff_age >= 2.60 && !ui.is_hovered(t_eid) {
            rt.has_toast = false;
        }
        root_el = root_el.child(toast_el);
    }

    // Screen-reader live status region (`Role.Status`)
    root_el = root_el.child(
        kui_ui::div(ui)
            .id_u64(sr_status_eid(base))
            .role(kgpui::Role.Status)
            .aria_label(rt.sr_status)
            .absolute()
            .size(0.0),
    );

    root_el
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentRouter[16] = [AgentRouter {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-router"); }
    buf48(str("agent-router-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let rt .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        rt = new(sid);
    }
    rt.render(ui)
}
