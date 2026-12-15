// AgentCrew — Persistent multi-agent crew tree with live handoff pulses and steering controls.
// 1:1 source-level, layout, motion, editor, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_crew.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_crew;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.editor;
import components.pro_chrome;

const MAX_TOOLS: i64 = 8;
const MAX_DESCENDANTS: i64 = 16;
const MAX_PROJECTS: i64 = 8;
const MAX_NODES: i64 = 48;
const MAX_SEEN_HANDOFFS: i64 = 64;
const MAX_FLIGHT_HOPS: i64 = 16;
const MAX_GLOWS: i64 = 16;
const MAX_EVENTS: i64 = 16;

let CORNER_HANDOFF_SVG: const u8[:] = "<path d=\"M5 5V10.5C5 12.433 6.567 14 8.5 14H19M19 14L15 10M19 14L15 18\" fill=\"none\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\"/>";
let SPIN_ARC_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" fill=\"none\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"2.5\"/><path d=\"M12 3.5A8.5 8.5 0 0 1 20.5 12\" fill=\"none\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"2.5\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_crew:slot0",  "demo:agent_crew:slot1",
    "demo:agent_crew:slot2",  "demo:agent_crew:slot3",
    "demo:agent_crew:slot4",  "demo:agent_crew:slot5",
    "demo:agent_crew:slot6",  "demo:agent_crew:slot7",
    "demo:agent_crew:slot8",  "demo:agent_crew:slot9",
    "demo:agent_crew:slot10", "demo:agent_crew:slot11",
    "demo:agent_crew:slot12", "demo:agent_crew:slot13",
    "demo:agent_crew:slot14", "demo:agent_crew:slot15",
];

// --- Deterministic ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn crew_tree_eid(base: u64) -> u64 { eid_key(base, "crew-tree") }
fn proj_vtx_eid(base: u64) -> u64 { eid_key(base, "proj-vtx") }
fn proj_btn_eid(base: u64) -> u64 { eid_key(base, "proj-btn") }
fn proj_menu_eid(base: u64) -> u64 { eid_key(base, "proj-menu") }
fn proj_menu_phase_eid(base: u64) -> u64 { eid_key(base, "proj-menu-pop") }
fn proj_opt_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("proj-opt-", pi)) }
fn proj_chk_eid(base: u64, pi: i64) -> u64 { eid_key(base, str("proj-chk-", pi)) }
fn handoff_btn_eid(base: u64) -> u64 { eid_key(base, "handoff-btn") }
fn hdr_working_eid(base: u64) -> u64 { eid_key(base, "hdr-working") }
fn hdr_cost_eid(base: u64) -> u64 { eid_key(base, "hdr-cost") }
fn any_spot_eid(base: u64) -> u64 { eid_key(base, "any-spot") }
fn steer_scrim_eid(base: u64) -> u64 { eid_key(base, "steer-scrim") }
fn steer_modal_eid(base: u64) -> u64 { eid_key(base, "steer-modal") }
fn steer_dialog_eid(base: u64) -> u64 { eid_key(base, "steer-dialog") }
fn steer_close_eid(base: u64) -> u64 { eid_key(base, "close-steer") }
fn steer_details_toggle_eid(base: u64) -> u64 { eid_key(base, "steer-details-toggle") }
fn steer_pause_eid(base: u64) -> u64 { eid_key(base, "steer-pause") }
fn steer_stop_eid(base: u64) -> u64 { eid_key(base, "steer-stop") }
fn steer_resume_eid(base: u64) -> u64 { eid_key(base, "steer-resume") }
fn steer_restart_eid(base: u64) -> u64 { eid_key(base, "steer-retry-idle") }
fn steer_approve_eid(base: u64) -> u64 { eid_key(base, "steer-approve") }
fn steer_decline_eid(base: u64) -> u64 { eid_key(base, "steer-decline") }
fn steer_retry_eid(base: u64) -> u64 { eid_key(base, "steer-retry") }
fn steer_stop_fail_eid(base: u64) -> u64 { eid_key(base, "steer-stop-fail") }
fn steer_editor_eid(base: u64) -> u64 { eid_key(base, "steer-editor") }
fn steer_send_eid(base: u64) -> u64 { eid_key(base, "steer-send") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "crew-toast") }
fn sr_live_eid(base: u64) -> u64 { eid_key(base, "sr-live") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "crew-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "crew-empty") }

fn agent_card_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("node-", aid)) }
fn done_chk_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("done-chk-", aid)) }
fn status_lbl_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("st-lbl-", aid)) }
fn shimmer_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("shim-", aid)) }
fn ctx_bar_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ctx-", aid)) }
fn ctx_num_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ctx-num-", aid)) }
fn edge_spot_eid(base: u64, from_id: const u8[:], to_id: const u8[:]) -> u64 {
    eid_key(base, str("edge-spot-", from_id, "-", to_id))
}
fn steer_done_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-done-", aid)) }
fn steer_cost_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-cost-", aid)) }
fn steer_ctx_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-ctx-", aid)) }
fn steer_bar_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-bar-", aid)) }
fn steer_fold_phase_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-fold-ph-", aid)) }
fn steer_fold_box_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("steer-fold-", aid)) }

// --- UTF-8 Buffer, String & Key Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
    if n > 0 { out.append(src[0..n]); }
    out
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

fn buf80(src: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(src, 80);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf200(src: const u8[:]) -> u8[..200] {
    var out: u8[..200] = [];
    let n = utf8_clip(src, 200);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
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

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let lim = hay.len - needle.len;
    var idx: i64 = 0;
    while idx <= lim {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            var ca = hay[idx + j];
            var cb = needle[j];
            if ca >= 'A' && ca <= 'Z' { ca += 32; }
            if cb >= 'A' && cb <= 'Z' { cb += 32; }
            if ca != cb {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        idx += 1;
    }
    false
}

fn key_is_escape(kn: const u8[:]) -> bool { kn == "Escape" || kn == "escape" }
fn key_is_return(kn: const u8[:]) -> bool { kn == "Return" || kn == "Enter" || kn == "return" || kn == "enter" }
fn key_is_space(kn: const u8[:]) -> bool { kn == "Space" || kn == " " || kn == "space" }
fn key_is_up(kn: const u8[:]) -> bool { kn == "Up" || kn == "ArrowUp" || kn == "up" }
fn key_is_down(kn: const u8[:]) -> bool { kn == "Down" || kn == "ArrowDown" || kn == "down" }
fn key_is_left(kn: const u8[:]) -> bool { kn == "Left" || kn == "ArrowLeft" || kn == "left" }
fn key_is_right(kn: const u8[:]) -> bool { kn == "Right" || kn == "ArrowRight" || kn == "right" }
fn key_is_home(kn: const u8[:]) -> bool { kn == "Home" || kn == "home" }
fn key_is_end(kn: const u8[:]) -> bool { kn == "End" || kn == "end" }

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Runtime lifecycle state of an agent inside `AgentCrew`.
enum CrewStatus {
    Active,
    Idle,
    Paused,
    Waiting,
    Done,
    Failed,
}

fn crew_status_label(ui: const kui_ui::Ui&, status: CrewStatus) -> const u8[:] {
    match status {
        Active => kui::tr(ui, "Working", "工作中"),
        Idle => kui::tr(ui, "Idle", "空闲"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

// Operator steering action triggered from an `AgentCrew` inspector dialog.
enum CrewSteerAction {
    Pause,
    Resume,
    Stop,
    Approve,
    Decline,
    Retry,
    Message,
}

// Most recent instruction or artifact handed to a `CrewAgent`.
struct CrewLastHandoff {
    from: u8[..48] = [],
    text: u8[..128] = [],
}

fn crew_last_handoff_new(from: const u8[:], text: const u8[:]) -> CrewLastHandoff {
    CrewLastHandoff {
        from: buf48(from),
        text: buf128(text),
    }
}

// Directed work handoff animated across `AgentCrew` connectors.
struct CrewHandoff {
    id: u8[..48] = [],
    from: u8[..48] = [],
    to: u8[..48] = [],
    has_label: bool = false,
    label: u8[..128] = [],
}

fn crew_handoff_new(
    id: const u8[:],
    from: const u8[:],
    to: const u8[:],
    label: const u8[:] = "",
) -> CrewHandoff {
    CrewHandoff {
        id: buf48(id),
        from: buf48(from),
        to: buf48(to),
        has_label: label.len > 0,
        label: buf128(label),
    }
}

// One directed edge hop `(from, to)` returned by `build_hop_chain`.
struct CrewHop {
    from: u8[..48] = [],
    to: u8[..48] = [],
}

// Typed events emitted by `AgentCrew`.
enum AgentCrewEvent {
    Selected { agent_id: u8[..48] },
    ProjectChanged { project_id: u8[..48] },
    HandoffTriggered { handoff: CrewHandoff },
    Steered {
        agent_id: u8[..48],
        action: CrewSteerAction,
        has_message: bool,
        message: u8[..256],
    },
}

enum GlowSide {
    Top,
    Left,
}

// Flat tree node record backing both hierarchical `CrewAgent` trees and `AgentCrew`'s project storage.
struct CrewAgentNode {
    id: u8[..48] = [],
    name: u8[..64] = [],
    model: u8[..48] = [],
    status: CrewStatus = CrewStatus.Idle,
    activity: u8[..128] = [],
    context: f32 = 0.18,
    context_limit: i64 = 200000,
    tools: u8[..24][..8] = [],
    has_last: bool = false,
    last: CrewLastHandoff = CrewLastHandoff {},
    task: u8[..200] = [],
    cost: f64 = 0.12,
    elapsed_secs: i64 = 140,
    parent_idx: i64 = -1,
}

// One node in the persistent `AgentCrew` hierarchy, carrying its subtree in `descendants`.
struct CrewAgent {
    id: u8[..48] = [],
    name: u8[..64] = [],
    model: u8[..48] = [],
    status: CrewStatus = CrewStatus.Idle,
    activity: u8[..128] = [],
    context: f32 = 0.18,
    context_limit: i64 = 200000,
    tools: u8[..24][..8] = [],
    has_last: bool = false,
    last: CrewLastHandoff = CrewLastHandoff {},
    task: u8[..200] = [],
    cost: f64 = 0.12,
    elapsed_secs: i64 = 140,
    descendants: CrewAgentNode[..16] = [],
}

// Defensive ratio clamping (`NaN`/`Inf` -> `0.0`, clamped to `0.0..=1.0`).
fn sanitize_ratio(v: f32) -> f32 {
    if !is_finite(v) { return 0.0; }
    kui_ui::clamp01(v)
}

// Defensive USD formatting (`NaN`/negative -> `""`, `0 < v < 0.01` -> `"<$0.01"`, else `"$X.XX"`).
fn format_usd(amount: f64) -> u8[..32] {
    var out: u8[..32] = [];
    if !is_finite(amount) || amount < 0.0 {
        return out;
    }
    if amount > 0.0 && amount < 0.01 {
        out.append("<$0.01");
        return out;
    }
    let total_cents = floor(amount * 100.0 + 0.5) as i64;
    let dollars = total_cents / 100;
    let rem = total_cents % 100;
    out.append(str("$", dollars, "."));
    if rem < 10 { out.push('0'); }
    out.append(str(rem));
    out
}

// Human-friendly runtime duration formatting (`d h`, `h mm`, `m ss`, `s`).
fn format_duration_secs(secs_in: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let secs = max(0, secs_in);
    if secs >= 86400 {
        let days = secs / 86400;
        let hrs = (secs % 86400) / 3600;
        out.append(str(days, "d ", hrs, "h"));
    } else if secs >= 3600 {
        let hrs = secs / 3600;
        let mins = (secs % 3600) / 60;
        out.append(str(hrs, "h "));
        if mins < 10 { out.push('0'); }
        out.append(str(mins, "m"));
    } else if secs >= 60 {
        let mins = secs / 60;
        let rem = secs % 60;
        out.append(str(mins, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    } else {
        out.append(str(secs, "s"));
    }
    out
}

fn infer_provider_key(model: const u8[:]) -> const u8[:] {
    if contains_ci(model, "claude")
        || contains_ci(model, "opus")
        || contains_ci(model, "sonnet")
        || contains_ci(model, "haiku")
    {
        return "claude";
    }
    if contains_ci(model, "gemini") { return "gemini"; }
    if contains_ci(model, "deepseek") { return "deepseek"; }
    if contains_ci(model, "mistral") { return "mistral"; }
    if contains_ci(model, "qwen") { return "qwen"; }
    if contains_ci(model, "llama") || contains_ci(model, "meta") { return "meta"; }
    if contains_ci(model, "grok") || contains_ci(model, "xai") { return "xai"; }
    "openai"
}

fn provider_brand_for_key(key: const u8[:]) -> kui::BrandMark {
    if key == "claude" { return kui::BrandMark.Claude; }
    if key == "gemini" { return kui::BrandMark.Gemini; }
    if key == "deepseek" { return kui::BrandMark.DeepSeek; }
    if key == "mistral" { return kui::BrandMark.Mistral; }
    if key == "qwen" { return kui::BrandMark.Qwen; }
    if key == "meta" { return kui::BrandMark.Meta; }
    if key == "xai" { return kui::BrandMark.XAi; }
    kui::BrandMark.OpenAi
}

fn crew_avatar_seed_parts(model: const u8[:], name: const u8[:], aid: const u8[:]) -> const u8[:] {
    if contains_ci(model, "claude")
        || contains_ci(model, "opus")
        || contains_ci(model, "sonnet")
        || contains_ci(model, "haiku")
    {
        return "claude";
    }
    if contains_ci(model, "gpt") || contains_ci(model, "openai") || contains_ci(model, "codex") {
        return "gpt";
    }
    if contains_ci(model, "gemini") { return "gemini"; }
    if contains_ci(model, "deepseek") { return "deepseek"; }
    if contains_ci(model, "mistral") { return "mistral"; }
    if contains_ci(model, "qwen") { return "qwen"; }
    if contains_ci(model, "llama") || contains_ci(model, "meta") { return "llama"; }
    if contains_ci(model, "grok") || contains_ci(model, "xai") { return "grok"; }
    if contains_ci(name, "gemini") || contains_ci(aid, "gemini")
        || contains_ci(name, "seo") || contains_ci(aid, "seo")
        || contains_ci(name, "audit") || contains_ci(aid, "audit")
        || contains_ci(name, "search") || contains_ci(aid, "search")
    {
        return "gemini";
    }
    if contains_ci(name, "gpt") || contains_ci(aid, "gpt")
        || contains_ci(name, "lint") || contains_ci(aid, "lint")
        || contains_ci(name, "test") || contains_ci(aid, "test")
        || contains_ci(name, "code") || contains_ci(aid, "code")
    {
        return "gpt";
    }
    "claude"
}

fn crew_avatar_seed(agent: const CrewAgent&) -> const u8[:] {
    crew_avatar_seed_parts(agent.model, agent.name, agent.id)
}

fn crew_avatar_seed(node: const CrewAgentNode&) -> const u8[:] {
    crew_avatar_seed_parts(node.model, node.name, node.id)
}

fn crew_avatar_seed(model: const u8[:], name: const u8[:] = "", aid: const u8[:] = "") -> const u8[:] {
    crew_avatar_seed_parts(model, name, aid)
}

// Construct a `CrewAgent` with `id`, `name`, `status`, and `activity`.
fn crew_agent_new(
    id: const u8[:],
    name: const u8[:],
    status: CrewStatus,
    activity: const u8[:],
) -> CrewAgent {
    CrewAgent {
        id: buf48(id),
        name: buf64(name),
        model: buf48("Claude Sonnet"),
        status: status,
        activity: buf128(activity),
        context: 0.18,
        context_limit: 200000,
        tools: [],
        has_last: false,
        last: CrewLastHandoff {},
        task: [],
        cost: 0.12,
        elapsed_secs: 140,
        descendants: [],
    }
}

fn with_model(ag: CrewAgent, model: const u8[:]) -> CrewAgent {
    var out = ag;
    out.model = buf48(model);
    out
}

fn with_context(ag: CrewAgent, ratio: f32, limit: i64) -> CrewAgent {
    var out = ag;
    out.context = sanitize_ratio(ratio);
    out.context_limit = max(1000, limit);
    out
}

fn with_tools(ag: CrewAgent, tools: const u8[:][:]) -> CrewAgent {
    var out = ag;
    out.tools.resize(0);
    var idx: i64 = 0;
    while idx < tools.len && out.tools.len < MAX_TOOLS {
        if tools[idx].len > 0 {
            out.tools.push(buf24(tools[idx]));
        }
        idx += 1;
    }
    out
}

fn with_tool(ag: CrewAgent, tool: const u8[:]) -> CrewAgent {
    var out = ag;
    if tool.len > 0 && out.tools.len < MAX_TOOLS {
        out.tools.push(buf24(tool));
    }
    out
}

fn with_last(ag: CrewAgent, from: const u8[:], text: const u8[:]) -> CrewAgent {
    var out = ag;
    out.has_last = true;
    out.last = crew_last_handoff_new(from, text);
    out
}

fn with_task(ag: CrewAgent, task: const u8[:]) -> CrewAgent {
    var out = ag;
    out.task = buf200(task);
    out
}

fn with_usage(ag: CrewAgent, cost: f64, elapsed_secs: i64) -> CrewAgent {
    var out = ag;
    out.cost = cost;
    out.elapsed_secs = max(0, elapsed_secs);
    out
}

fn agent_to_node(ag: const CrewAgent&, parent_idx: i64) -> CrewAgentNode {
    CrewAgentNode {
        id: ag.id,
        name: ag.name,
        model: ag.model,
        status: ag.status,
        activity: ag.activity,
        context: ag.context,
        context_limit: ag.context_limit,
        tools: ag.tools,
        has_last: ag.has_last,
        last: ag.last,
        task: ag.task,
        cost: ag.cost,
        elapsed_secs: ag.elapsed_secs,
        parent_idx: parent_idx,
    }
}

fn append_child_into(out: CrewAgent&, kid: const CrewAgent&) {
    if out.descendants.len >= MAX_DESCENDANTS { return; }
    let kid_slot = out.descendants.len;
    out.descendants.push(agent_to_node(kid, -1));
    var di: i64 = 0;
    while di < kid.descendants.len && out.descendants.len < MAX_DESCENDANTS {
        var dn = kid.descendants[di];
        dn.parent_idx = if dn.parent_idx < 0 { kid_slot } else { kid_slot + 1 + dn.parent_idx };
        out.descendants.push(dn);
        di += 1;
    }
}

fn with_child(ag: CrewAgent, kid: CrewAgent) -> CrewAgent {
    var out = ag;
    append_child_into(out, kid);
    out
}

fn with_children(ag: CrewAgent, kids: const CrewAgent[:]) -> CrewAgent {
    var out = ag;
    out.descendants.resize(0);
    var ki: i64 = 0;
    while ki < kids.len {
        append_child_into(out, kids[ki]);
        ki += 1;
    }
    out
}

// Project entry selectable from the top-left crew switcher.
struct CrewProject {
    id: u8[..48] = [],
    name: u8[..80] = [],
    root: CrewAgent = CrewAgent {},
}

fn crew_project_new(id: const u8[:], name: const u8[:], root: CrewAgent) -> CrewProject {
    CrewProject {
        id: buf48(id),
        name: buf80(name),
        root: root,
    }
}

// --- Tree Topology & LCA Multi-Hop Path Helpers ---

fn unpack_agent_tree(root: const CrewAgent&) -> CrewAgentNode[>..] {
    var out: CrewAgentNode[>..] = [];
    out.push(agent_to_node(root, -1));
    var di: i64 = 0;
    while di < root.descendants.len {
        var dn = root.descendants[di];
        dn.parent_idx = if dn.parent_idx < 0 { 0 } else { dn.parent_idx + 1 };
        out.push(dn);
        di += 1;
    }
    out
}

fn count_tree_all(root: const CrewAgent&) -> i64 {
    1 + root.descendants.len
}

fn sum_tree_cost_nodes(nodes: const CrewAgentNode[:]) -> f64 {
    var total: f64 = 0.0;
    var idx: i64 = 0;
    while idx < nodes.len {
        let c = nodes[idx].cost;
        if is_finite(c) && c >= 0.0 {
            total += c;
        }
        idx += 1;
    }
    total
}

fn sum_tree_cost(root: const CrewAgent&) -> f64 {
    let nodes = unpack_agent_tree(root);
    sum_tree_cost_nodes(nodes)
}

fn find_node_by_id(nodes: const CrewAgentNode[:], target: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < nodes.len {
        if bytes_eq(nodes[idx].id, target) { return idx; }
        idx += 1;
    }
    -1
}

fn path_indices_from_root(nodes: const CrewAgentNode[:], target_idx: i64) -> i64[>..] {
    var rev: i64[>..] = [];
    var cur = target_idx;
    var steps: i64 = 0;
    while cur >= 0 && cur < nodes.len && steps <= nodes.len {
        rev.push(cur);
        cur = nodes[cur].parent_idx;
        steps += 1;
    }
    var out: i64[>..] = [];
    var i = rev.len - 1;
    while i >= 0 {
        out.push(rev[i]);
        i -= 1;
    }
    out
}

// Compute LCA multi-hop edge chain from `from` to `to` over a flat project node slice.
fn build_hop_chain_nodes(nodes: const CrewAgentNode[:], from: const u8[:], to: const u8[:]) -> CrewHop[>..] {
    var hops: CrewHop[>..] = [];
    let fi = find_node_by_id(nodes, from);
    let ti = find_node_by_id(nodes, to);
    if fi < 0 || ti < 0 { return hops; }
    let p_from = path_indices_from_root(nodes, fi);
    let p_to = path_indices_from_root(nodes, ti);
    if p_from.len == 0 || p_to.len == 0 { return hops; }

    var common: i64 = 0;
    while common < p_from.len && common < p_to.len && p_from[common] == p_to[common] {
        common += 1;
    }
    let lca = max(0, common - 1);

    var chain: i64[>..] = [];
    var idx = p_from.len - 1;
    while idx >= lca {
        chain.push(p_from[idx]);
        idx -= 1;
    }
    var j = lca + 1;
    while j < p_to.len {
        chain.push(p_to[j]);
        j += 1;
    }
    var k: i64 = 0;
    while k + 1 < chain.len {
        hops.push(CrewHop {
            from: nodes[chain[k]].id,
            to: nodes[chain[k + 1]].id,
        });
        k += 1;
    }
    hops
}

// Public LCA multi-hop chain builder over a hierarchical `CrewAgent` root (1:1 Rust `build_hop_chain`).
fn build_hop_chain(root: const CrewAgent&, from: const u8[:], to: const u8[:]) -> CrewHop[>..] {
    let nodes = unpack_agent_tree(root);
    build_hop_chain_nodes(nodes, from, to)
}

fn node_depth(nodes: const CrewAgentNode[:], idx: i64) -> i64 {
    var d: i64 = 0;
    var cur = idx;
    var steps: i64 = 0;
    while cur >= 0 && cur < nodes.len && nodes[cur].parent_idx >= 0 && steps <= nodes.len {
        d += 1;
        cur = nodes[cur].parent_idx;
        steps += 1;
    }
    d
}

fn glow_side_for_nodes(nodes: const CrewAgentNode[:], target: const u8[:]) -> GlowSide {
    let idx = find_node_by_id(nodes, target);
    if idx <= 0 { return GlowSide.Top; }
    if node_depth(nodes, idx) >= 2 { return GlowSide.Left; }
    GlowSide.Top
}

// Preorder DFS flattening matching Rust `flatten_agent_ids` order.
recursive fn collect_preorder_indices(nodes: const CrewAgentNode[:], parent: i64, out: i64[>..]&) {
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx == parent {
            out.push(idx);
            collect_preorder_indices(nodes, idx, out);
        }
        idx += 1;
    }
}

fn flatten_agent_ids(root: const CrewAgent&) -> u8[..48][>..] {
    let nodes = unpack_agent_tree(root);
    var order: i64[>..] = [];
    if nodes.len > 0 {
        order.push(0);
        collect_preorder_indices(nodes, 0, order);
    }
    var out: u8[..48][>..] = [];
    var i: i64 = 0;
    while i < order.len {
        out.push(nodes[order[i]].id);
        i += 1;
    }
    out
}

// --- Bilingual Localization Helpers (1:1 Rust Parity) ---

fn tr_project_name(ui: const kui_ui::Ui&, pid: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if pid == "checkout-crash" { return kui::tr(ui, "Fix the checkout crash", "修复结账崩溃故障"); }
    if pid == "pricing-rollout" { return kui::tr(ui, "Q4 pricing rollout", "Q4 定价页上线"); }
    if pid == "auth-migration" { return kui::tr(ui, "Auth token migration", "鉴权令牌迁移"); }
    fallback
}

fn tr_agent_name(ui: const kui_ui::Ui&, aid: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if aid == "lead" || aid == "p-lead" || aid == "a-lead" || aid == "Lead" {
        return kui::tr(ui, "Lead", "主控智能体");
    }
    if aid == "research" || aid == "Researcher" { return kui::tr(ui, "Researcher", "调研员"); }
    if aid == "web-search" || aid == "Web search" { return kui::tr(ui, "Web search", "网页检索"); }
    if aid == "coder" || aid == "Coder" { return kui::tr(ui, "Coder", "编码员"); }
    if aid == "linter" || aid == "Linter" { return kui::tr(ui, "Linter", "静态检查"); }
    if aid == "test-runner" || aid == "Test runner" { return kui::tr(ui, "Test runner", "测试执行"); }
    if aid == "reviewer" || aid == "Reviewer" { return kui::tr(ui, "Reviewer", "代码审查"); }
    if aid == "docs-writer" || aid == "Docs writer" { return kui::tr(ui, "Docs writer", "文档撰写"); }
    if aid == "p-billing" { return kui::tr(ui, "Billing sync", "计费同步"); }
    if aid == "p-copy" { return kui::tr(ui, "Copywriter", "文案撰写"); }
    if aid == "p-seo" { return kui::tr(ui, "SEO auditor", "SEO 审计"); }
    if aid == "p-qa" { return kui::tr(ui, "Stage verifier", "预发验证"); }
    if aid == "a-rotator" { return kui::tr(ui, "Key rotator", "密钥轮换"); }
    if aid == "a-audit" { return kui::tr(ui, "Audit logger", "审计记录"); }
    fallback
}

fn tr_activity(ui: const kui_ui::Ui&, en: const u8[:]) -> const u8[:] {
    if en == "Delegating" { return kui::tr(ui, "Delegating", "正在分发任务"); }
    if en == "Tracing cart.ts" { return kui::tr(ui, "Tracing cart.ts", "正在追踪 cart.ts"); }
    if en == "Searching docs" { return kui::tr(ui, "Searching docs", "正在检索文档"); }
    if en == "Waiting for work" { return kui::tr(ui, "Waiting for work", "等待分配任务"); }
    if en == "Idle" { return kui::tr(ui, "Idle", "空闲待命"); }
    if en == "Guard empty carts" { return kui::tr(ui, "Guard empty carts", "拦截空购物车边界"); }
    if en == "Approve Stripe live publish?" {
        return kui::tr(ui, "Approve Stripe live publish?", "确认发布至 Stripe 生产环境？");
    }
    if en == "Syncing annual tiers" { return kui::tr(ui, "Syncing annual tiers", "正在同步年付档位"); }
    if en == "Drafted FAQ table" { return kui::tr(ui, "Drafted FAQ table", "已完成常见问答表格"); }
    if en == "Checking canonical tags" { return kui::tr(ui, "Checking canonical tags", "正在校验规范链接标签"); }
    if en == "Legacy JWT signature mismatch" {
        return kui::tr(ui, "Legacy JWT signature mismatch", "旧版 JWT 签名校验失败");
    }
    en
}

fn tr_zh(zh: bool, en: const u8[:], zh_s: const u8[:]) -> const u8[:] {
    if zh { zh_s } else { en }
}

// --- Default 3 Switchable Multi-Agent Projects (Exact Rust 8 / 5 / 3 Topology) ---

fn default_crew_projects() -> CrewProject[>..] {
    var out: CrewProject[>..] = [];

    // Project 0: Fix the checkout crash (8 agents, 3 working, $1.17)
    let web_search = crew_agent_new("web-search", "Web search", CrewStatus.Active, "Searching docs")
        .with_model("Claude Haiku")
        .with_context(0.22, 200000)
        .with_tool("Slack")
        .with_last("Researcher", "Known empty-session issues?")
        .with_usage(0.06, 98);

    let researcher = crew_agent_new("research", "Researcher", CrewStatus.Active, "Tracing cart.ts")
        .with_model("Claude Sonnet")
        .with_context(0.31, 200000)
        .with_tool("GitHub")
        .with_tool("Notion")
        .with_last("Lead", "Trace null session in cart.ts")
        .with_task("Locate where guest checkout drops session.cart before coupon calculation.")
        .with_usage(0.24, 245)
        .with_child(web_search);

    let linter = crew_agent_new("linter", "Linter", CrewStatus.Idle, "Idle")
        .with_model("GPT-5 Mini")
        .with_context(0.03, 200000)
        .with_tool("GitHub")
        .with_usage(0.02, 42);

    let test_runner = crew_agent_new("test-runner", "Test runner", CrewStatus.Idle, "Idle")
        .with_model("GPT-5 Mini")
        .with_context(0.05, 200000)
        .with_tool("GitHub")
        .with_usage(0.04, 65);

    let coder = crew_agent_new("coder", "Coder", CrewStatus.Idle, "Waiting for work")
        .with_model("Claude Sonnet")
        .with_context(0.06, 200000)
        .with_tool("GitHub")
        .with_tool("Linear")
        .with_task("Implement early empty-cart guard in cart.ts and preserve guest promo state.")
        .with_usage(0.19, 180)
        .with_child(linter)
        .with_child(test_runner);

    let docs_writer = crew_agent_new("docs-writer", "Docs writer", CrewStatus.Idle, "Idle")
        .with_model("Claude Haiku")
        .with_context(0.05, 200000)
        .with_tool("Notion")
        .with_usage(0.03, 54);

    let reviewer = crew_agent_new("reviewer", "Reviewer", CrewStatus.Idle, "Waiting for work")
        .with_model("Claude Opus")
        .with_context(0.03, 200000)
        .with_tool("GitHub")
        .with_task("Audit diff safety, edge cases, and backwards compatibility before merge.")
        .with_usage(0.11, 90)
        .with_child(docs_writer);

    let checkout_root = crew_agent_new("lead", "Lead", CrewStatus.Active, "Delegating")
        .with_model("Claude Opus")
        .with_context(0.22, 200000)
        .with_tool("Linear")
        .with_tool("GitHub")
        .with_task("Investigate the empty-session checkout TypeError and coordinate the patch, tests, and release notes.")
        .with_usage(0.48, 312)
        .with_child(researcher)
        .with_child(coder)
        .with_child(reviewer);

    out.push(crew_project_new("checkout-crash", "Fix the checkout crash", checkout_root));

    // Project 1: Q4 pricing rollout (5 agents, 2 working, 1 needs you, $1.33)
    let p_billing = crew_agent_new("p-billing", "Billing sync", CrewStatus.Waiting, "Approve Stripe live publish?")
        .with_model("Claude Sonnet")
        .with_context(0.84, 200000)
        .with_tool("Stripe")
        .with_tool("GitHub")
        .with_last("Lead", "Stage annual coupon IDs")
        .with_task("Create live annual Stripe prices ($24/mo billed yearly) after operator approval.")
        .with_usage(0.34, 410);

    let p_seo = crew_agent_new("p-seo", "SEO auditor", CrewStatus.Active, "Checking canonical tags")
        .with_model("Gemini 2.5 Pro")
        .with_context(0.32, 200000)
        .with_tool("Google Drive")
        .with_usage(0.08, 115);

    let p_copy = crew_agent_new("p-copy", "Copywriter", CrewStatus.Done, "Drafted FAQ table")
        .with_model("GPT-5")
        .with_context(0.58, 128000)
        .with_tool("Notion")
        .with_tool("Figma")
        .with_usage(0.22, 290)
        .with_child(p_seo);

    let p_qa = crew_agent_new("p-qa", "Stage verifier", CrewStatus.Idle, "Waiting for work")
        .with_model("Claude Haiku")
        .with_context(0.14, 200000)
        .with_tool("GitHub")
        .with_tool("Slack")
        .with_usage(0.05, 70);

    let pricing_root = crew_agent_new("p-lead", "Lead", CrewStatus.Active, "Syncing annual tiers")
        .with_model("Claude Opus")
        .with_context(0.46, 200000)
        .with_tool("Stripe")
        .with_tool("Figma")
        .with_tool("Slack")
        .with_task("Coordinate Q4 self-serve & enterprise pricing rollout across Stripe and marketing pages.")
        .with_usage(0.64, 520)
        .with_child(p_billing)
        .with_child(p_copy)
        .with_child(p_qa);

    out.push(crew_project_new("pricing-rollout", "Q4 pricing rollout", pricing_root));

    // Project 2: Auth token migration (3 agents, 2 working, 1 failed, $1.28)
    let a_rotator = crew_agent_new("a-rotator", "Key rotator", CrewStatus.Failed, "Legacy JWT signature mismatch")
        .with_model("Claude Sonnet")
        .with_context(0.96, 200000)
        .with_tool("GitHub")
        .with_tool("Linear")
        .with_last("Lead", "Verify dual-key window")
        .with_task("Validate dual JWKS verification against v1 mobile refresh tokens.")
        .with_usage(0.41, 495);

    let a_audit = crew_agent_new("a-audit", "Audit logger", CrewStatus.Active, "Tracing cart.ts")
        .with_model("Gemini 2.5 Pro")
        .with_context(0.29, 200000)
        .with_tool("Notion")
        .with_tool("Slack")
        .with_usage(0.16, 210);

    let auth_root = crew_agent_new("a-lead", "Lead", CrewStatus.Active, "Delegating")
        .with_model("Claude Opus")
        .with_context(0.62, 200000)
        .with_tool("GitHub")
        .with_tool("Slack")
        .with_task("Rotate signing keys for session tokens with zero downtime across edge workers.")
        .with_usage(0.71, 680)
        .with_child(a_rotator)
        .with_child(a_audit);

    out.push(crew_project_new("auth-migration", "Auth token migration", auth_root));
    out
}

// --- AgentCrew Persistent State Struct ---

struct ProjectSlot {
    id: u8[..48] = [],
    name: u8[..80] = [],
    node_start: i64 = 0,
    node_count: i64 = 0,
}

struct ActiveFlight {
    active: bool = false,
    hops: CrewHop[..16] = [],
    to_id: u8[..48] = [],
    from_name: u8[..64] = [],
    has_label: bool = false,
    label: u8[..128] = [],
    started: f64 = 0.0,
    hop_secs: f32 = 0.58,
    applied: bool = false,
}

struct CardGlowEntry {
    agent_id: u8[..48] = [],
    started: f64 = 0.0,
    side: GlowSide = GlowSide.Top,
}

struct AgentCrew {
    id_buf: u8[..64] = [],
    has_title: bool = false,
    title_buf: u8[..80] = [],
    projects: ProjectSlot[..8] = [],
    nodes: CrewAgentNode[..48] = [],
    custom_data: bool = false,
    active_project_idx: i64 = 0,
    project_menu_open: bool = false,
    focused_card_idx: i64 = 0,
    has_hovered_agent: bool = false,
    hovered_agent_id: u8[..48] = [],
    has_open_agent: bool = false,
    open_agent_id: u8[..48] = [],
    inspector_details_open: bool = true,
    seen_handoffs: u8[..48][..64] = [],
    active_flight: ActiveFlight = ActiveFlight {},
    card_glows: CardGlowEntry[..16] = [],
    auto_handoffs: bool = true,
    demo_step: i64 = 1,
    next_demo_at: f64 = 0.0,
    steer_editor: kui::Editor = kui::Editor { id: 0, .. },
    sr_status: u8[..160] = [],
    has_toast: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot: f64 = 0.0,
    measured_width: f32 = 820.0,
    last_vp_w: f32 = 0.0,
    event_log: AgentCrewEvent[..16] = [],
}

fn id_str(ac: const AgentCrew&) -> const u8[:] {
    if ac.id_buf.len > 0 { return ac.id_buf; }
    "agent-crew"
}

fn push_event(ac: AgentCrew&, ev: AgentCrewEvent) {
    if ac.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < ac.event_log.len {
            ac.event_log[idx] = ac.event_log[idx + 1];
            idx += 1;
        }
        ac.event_log.resize(MAX_EVENTS - 1);
    }
    ac.event_log.push(ev);
}

fn show_toast(ac: AgentCrew&, msg: const u8[:]) {
    ac.has_toast = true;
    ac.toast_msg = buf128(msg);
    ac.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn load_projects_into(ac: AgentCrew&, projs: const CrewProject[:]) {
    ac.projects.resize(0);
    ac.nodes.resize(0);
    var pi: i64 = 0;
    while pi < projs.len && ac.projects.len < MAX_PROJECTS {
        let start = ac.nodes.len;
        let unpacked = unpack_agent_tree(projs[pi].root);
        var ni: i64 = 0;
        while ni < unpacked.len && ac.nodes.len < MAX_NODES {
            ac.nodes.push(unpacked[ni]);
            ni += 1;
        }
        let count = ac.nodes.len - start;
        ac.projects.push(ProjectSlot {
            id: projs[pi].id,
            name: projs[pi].name,
            node_start: start,
            node_count: count,
        });
        pi += 1;
    }
}

fn project_range(ac: const AgentCrew&, pidx: i64) -> i64, i64 {
    if pidx < 0 || pidx >= ac.projects.len { return 0, 0; }
    let sl = ac.projects[pidx];
    let lo = max(0, min(sl.node_start, ac.nodes.len));
    let hi = max(lo, min(sl.node_start + sl.node_count, ac.nodes.len));
    return lo, hi;
}

fn active_range(ac: const AgentCrew&) -> i64, i64 {
    project_range(ac, ac.active_project_idx)
}

fn record_card_glow(ac: AgentCrew&, agent_id: const u8[:], now: f64, side: GlowSide) {
    var idx: i64 = 0;
    while idx < ac.card_glows.len {
        if bytes_eq(ac.card_glows[idx].agent_id, agent_id) {
            ac.card_glows[idx].started = now;
            ac.card_glows[idx].side = side;
            return;
        }
        idx += 1;
    }
    if ac.card_glows.len >= MAX_GLOWS {
        var k: i64 = 0;
        while k + 1 < ac.card_glows.len {
            ac.card_glows[k] = ac.card_glows[k + 1];
            k += 1;
        }
        ac.card_glows.resize(MAX_GLOWS - 1);
    }
    ac.card_glows.push(CardGlowEntry {
        agent_id: buf48(agent_id),
        started: now,
        side: side,
    });
}

fn has_seen_handoff(ac: const AgentCrew&, hid: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ac.seen_handoffs.len {
        if bytes_eq(ac.seen_handoffs[idx], hid) { return true; }
        idx += 1;
    }
    false
}

fn mark_seen_handoff(ac: AgentCrew&, hid: const u8[:]) {
    if has_seen_handoff(ac, hid) { return; }
    if ac.seen_handoffs.len >= MAX_SEEN_HANDOFFS {
        var idx: i64 = 0;
        while idx + 1 < ac.seen_handoffs.len {
            ac.seen_handoffs[idx] = ac.seen_handoffs[idx + 1];
            idx += 1;
        }
        ac.seen_handoffs.resize(MAX_SEEN_HANDOFFS - 1);
    }
    ac.seen_handoffs.push(buf48(hid));
}

fn start_handoff_internal(ac: AgentCrew&, handoff: const CrewHandoff&, immediate: bool) {
    let lo, hi = active_range(ac);
    if hi <= lo { return; }
    let local_nodes = ac.nodes[lo..hi];
    let from_local = find_node_by_id(local_nodes, handoff.from);
    let to_local = find_node_by_id(local_nodes, handoff.to);
    let from_name_buf = if from_local >= 0 { buf64(local_nodes[from_local].name) } else { buf64(handoff.from) };
    let to_name_buf = if to_local >= 0 { buf64(local_nodes[to_local].name) } else { buf64(handoff.to) };
    let hops = build_hop_chain_nodes(local_nodes, handoff.from, handoff.to);

    if handoff.has_label {
        ac.sr_status = buf160(str(from_name_buf, " handed to ", to_name_buf, ": ", handoff.label));
    } else {
        ac.sr_status = buf160(str(from_name_buf, " handed work to ", to_name_buf));
    }

    if immediate || hops.len == 0 {
        if to_local >= 0 {
            let gidx = lo + to_local;
            if handoff.has_label {
                ac.nodes[gidx].has_last = true;
                ac.nodes[gidx].last = crew_last_handoff_new(from_name_buf, handoff.label);
            }
            if ac.nodes[gidx].status == CrewStatus.Idle {
                ac.nodes[gidx].status = CrewStatus.Active;
                if handoff.has_label {
                    ac.nodes[gidx].activity = handoff.label;
                }
            }
        }
        ac.active_flight = ActiveFlight {};
    } else {
        var hop_arr: CrewHop[..16] = [];
        var hi_idx: i64 = 0;
        while hi_idx < hops.len && hop_arr.len < MAX_FLIGHT_HOPS {
            hop_arr.push(hops[hi_idx]);
            hi_idx += 1;
        }
        ac.active_flight = ActiveFlight {
            active: true,
            hops: hop_arr,
            to_id: handoff.to,
            from_name: from_name_buf,
            has_label: handoff.has_label,
            label: handoff.label,
            started: kui_ui::now_secs(),
            hop_secs: 0.58,
            applied: false,
        };
    }
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn init_agent_crew(ac: AgentCrew&, id: const u8[:] = "agent-crew") {
    let clean_id = if id.len > 0 { id } else { "agent-crew" };
    let base = kui_ui::eid_hash(clean_id);
    let now = kui_ui::now_secs();

    ac.id_buf = buf64(clean_id);
    ac.has_title = false;
    ac.title_buf.resize(0);
    ac.custom_data = false;
    ac.active_project_idx = 0;
    ac.project_menu_open = false;
    ac.focused_card_idx = 0;
    ac.has_hovered_agent = false;
    ac.hovered_agent_id.resize(0);
    ac.has_open_agent = false;
    ac.open_agent_id.resize(0);
    ac.inspector_details_open = true;
    ac.seen_handoffs.resize(0);
    ac.card_glows.resize(0);
    ac.auto_handoffs = true;
    ac.demo_step = 1;
    ac.next_demo_at = now;
    ac.steer_editor = kui::Editor {
        id: steer_editor_eid(base),
        mode: kui::InputMode.Single,
        ..
    };
    ac.sr_status = buf160("Researcher handed to Web search: Known empty-session issues?");
    ac.has_toast = false;
    ac.toast_msg.resize(0);
    ac.toast_timer = kui::ProToastTimer {};
    ac.loading = false;
    ac.empty = false;
    ac.boot = now;
    ac.measured_width = 820.0;
    ac.last_vp_w = 0.0;
    ac.event_log.resize(0);

    let defaults = default_crew_projects();
    load_projects_into(ac, defaults);

    var boot_hops: CrewHop[..16] = [];
    boot_hops.push(CrewHop { from: buf48("lead"), to: buf48("research") });
    boot_hops.push(CrewHop { from: buf48("research"), to: buf48("web-search") });
    ac.active_flight = ActiveFlight {
        active: true,
        hops: boot_hops,
        to_id: buf48("web-search"),
        from_name: buf64("Researcher"),
        has_label: true,
        label: buf128("Known empty-session issues?"),
        started: now,
        hop_secs: 0.62,
        applied: false,
    };
}

// --- Public Constructor, Builders, Queries & Mutations (1:1 Rust Parity) ---

// Create a live `AgentCrew` initialized with three switchable multi-agent projects.
fn new(id: const u8[:] = "agent-crew") -> AgentCrew {
    var out = AgentCrew {};
    init_agent_crew(out, id);
    out
}

// Override the single-project header title (truncates to 1 project unless `with_projects` is called).
fn with_title(ac: AgentCrew, title: const u8[:]) -> AgentCrew {
    var out = ac;
    out.has_title = true;
    out.title_buf = buf80(title);
    if !out.custom_data && out.projects.len > 0 {
        out.projects[0].name = buf80(title);
        let keep_nodes = out.projects[0].node_start + out.projects[0].node_count;
        out.projects.resize(1);
        if keep_nodes < out.nodes.len {
            out.nodes.resize(keep_nodes);
        }
        out.active_project_idx = 0;
    }
    out
}

// Replace the crew hierarchy with a single custom root `CrewAgent`.
fn with_root(ac: AgentCrew, root: CrewAgent) -> AgentCrew {
    var out = ac;
    let name: const u8[:] = if out.has_title { out.title_buf } else { "Agent crew" };
    let proj = crew_project_new("default", name, root);
    let arr: CrewProject[1] = [proj];
    load_projects_into(out, arr);
    out.active_project_idx = 0;
    out.custom_data = true;
    out.empty = false;
    out.active_flight = ActiveFlight {};
    out.auto_handoffs = false;
    out
}

// Provide multiple switchable `CrewProject` trees for the header dropdown.
fn with_projects(ac: AgentCrew, projs: const CrewProject[:]) -> AgentCrew {
    var out = ac;
    if projs.len == 0 {
        out.projects.resize(0);
        out.nodes.resize(0);
        out.empty = true;
        out.active_project_idx = 0;
    } else {
        load_projects_into(out, projs);
        out.active_project_idx = min(out.active_project_idx, max(0, out.projects.len - 1));
        out.empty = false;
    }
    out.custom_data = true;
    out.active_flight = ActiveFlight {};
    out
}

// Select which project starts active by its `id`.
fn with_active_project(ac: AgentCrew, project_id: const u8[:]) -> AgentCrew {
    var out = ac;
    var pi: i64 = 0;
    while pi < out.projects.len {
        if bytes_eq(out.projects[pi].id, project_id) {
            out.active_project_idx = pi;
            break;
        }
        pi += 1;
    }
    out
}

// Seed initial handoffs; the final new handoff launches across the connectors.
fn with_handoffs(ac: AgentCrew, handoffs: const CrewHandoff[:]) -> AgentCrew {
    var out = ac;
    out.active_flight = ActiveFlight {};
    var idx: i64 = 0;
    while idx < handoffs.len {
        let h = handoffs[idx];
        if !has_seen_handoff(out, h.id) {
            mark_seen_handoff(out, h.id);
            start_handoff_internal(out, h, false);
        }
        idx += 1;
    }
    out
}

// Enable or disable periodic background demo handoffs.
fn with_auto_handoffs(ac: AgentCrew, enabled: bool) -> AgentCrew {
    var out = ac;
    out.auto_handoffs = enabled;
    if !enabled {
        out.active_flight = ActiveFlight {};
    }
    out
}

// Render loading skeleton placeholders when `loading` is `true`.
fn with_loading(ac: AgentCrew, loading: bool) -> AgentCrew {
    var out = ac;
    out.loading = loading;
    out
}

// Force the empty crew placeholder state when `empty` is `true`.
fn with_empty(ac: AgentCrew, empty: bool) -> AgentCrew {
    var out = ac;
    out.empty = empty;
    out
}

// Return the currently selected project identifier (empty if none).
fn active_project_id(ac: const AgentCrew&) -> const u8[:] {
    if ac.active_project_idx < 0 || ac.active_project_idx >= ac.projects.len { return ""; }
    ac.projects[ac.active_project_idx].id
}

// Return the agent identifier whose steering dialog is currently open (empty if none).
fn selected_agent_id(ac: const AgentCrew&) -> const u8[:] {
    if !ac.has_open_agent { return ""; }
    ac.open_agent_id
}

// Count total agents in the active project tree.
fn agent_count(ac: const AgentCrew&) -> i64 {
    let lo, hi = active_range(ac);
    hi - lo
}

// Count actively working agents in the active project tree.
fn working_count(ac: const AgentCrew&) -> i64 {
    let lo, hi = active_range(ac);
    var cnt: i64 = 0;
    var idx = lo;
    while idx < hi {
        if ac.nodes[idx].status == CrewStatus.Active { cnt += 1; }
        idx += 1;
    }
    cnt
}

// Count waiting ("Needs you") agents in the active project tree.
fn waiting_count(ac: const AgentCrew&) -> i64 {
    let lo, hi = active_range(ac);
    var cnt: i64 = 0;
    var idx = lo;
    while idx < hi {
        if ac.nodes[idx].status == CrewStatus.Waiting { cnt += 1; }
        idx += 1;
    }
    cnt
}

// Return summed finite non-negative USD cost of the active project tree.
fn total_cost(ac: const AgentCrew&) -> f64 {
    let lo, hi = active_range(ac);
    if hi <= lo { return 0.0; }
    sum_tree_cost_nodes(ac.nodes[lo..hi])
}

fn is_loading(ac: const AgentCrew&) -> bool { ac.loading }

fn is_empty(ac: const AgentCrew&) -> bool { ac.empty || ac.projects.len == 0 }

fn set_loading(ac: AgentCrew&, loading: bool) {
    ac.loading = loading;
}

fn set_empty(ac: AgentCrew&, empty: bool) {
    ac.empty = empty;
}

fn events(ac: const AgentCrew&) -> const AgentCrewEvent[:] {
    ac.event_log
}

fn clear_events(ac: AgentCrew&) {
    ac.event_log.resize(0);
}

// Return global index into `ac.nodes` for `agent_id` in the active project (or `-1`).
fn find_active_agent(ac: const AgentCrew&, agent_id: const u8[:]) -> i64 {
    let lo, hi = active_range(ac);
    var idx = lo;
    while idx < hi {
        if bytes_eq(ac.nodes[idx].id, agent_id) { return idx; }
        idx += 1;
    }
    -1
}

// Switch to the project matching `project_id`.
fn select_project(ac: AgentCrew&, project_id: const u8[:]) {
    var pi: i64 = 0;
    while pi < ac.projects.len {
        if bytes_eq(ac.projects[pi].id, project_id) {
            ac.project_menu_open = false;
            if ac.active_project_idx != pi {
                ac.active_project_idx = pi;
                ac.focused_card_idx = 0;
                ac.has_hovered_agent = false;
                ac.hovered_agent_id.resize(0);
                ac.has_open_agent = false;
                ac.open_agent_id.resize(0);
                ac.active_flight = ActiveFlight {};
                ac.card_glows.resize(0);
                ac.next_demo_at = kui_ui::now_secs();
                push_event(ac, AgentCrewEvent.ProjectChanged { project_id: buf48(project_id) });
            }
            return;
        }
        pi += 1;
    }
}

// Trigger a new `CrewHandoff` along the connectors if its `id` has not run yet.
fn push_handoff(ac: AgentCrew&, handoff: CrewHandoff, reduced: bool = false) {
    if has_seen_handoff(ac, handoff.id) { return; }
    mark_seen_handoff(ac, handoff.id);
    let eff_reduced = reduced || kui::disabled_motion();
    start_handoff_internal(ac, handoff, eff_reduced);
    push_event(ac, AgentCrewEvent.HandoffTriggered { handoff: handoff });
}

fn push_handoff(ac: AgentCrew&, handoff: CrewHandoff, ui: const kui_ui::Ui&) {
    push_handoff(ac, handoff, kui::disabled_motion() || ui.reduced_motion);
}

struct SamplePair {
    from: const u8[:],
    to: const u8[:],
    text: const u8[:],
}

fn sample_handoff_for_project(pidx: i64, step: i64) -> SamplePair {
    if pidx == 0 {
        let m = step % 6;
        if m == 0 { return SamplePair { from: "lead", to: "coder", text: "Guard empty carts before coupon calc" }; }
        if m == 1 { return SamplePair { from: "coder", to: "linter", text: "Check strict null types on cart.ts" }; }
        if m == 2 { return SamplePair { from: "coder", to: "test-runner", text: "Run checkout empty-session suite" }; }
        if m == 3 { return SamplePair { from: "lead", to: "reviewer", text: "Verify regression diff & release note" }; }
        if m == 4 { return SamplePair { from: "reviewer", to: "docs-writer", text: "Document session fallback behavior" }; }
        return SamplePair { from: "lead", to: "research", text: "Confirm session store TTL edge cases" };
    }
    if pidx == 1 {
        let m = step % 3;
        if m == 0 { return SamplePair { from: "p-lead", to: "p-billing", text: "Sync annual Stripe price IDs" }; }
        if m == 1 { return SamplePair { from: "p-lead", to: "p-copy", text: "Polish enterprise FAQ comparison" }; }
        return SamplePair { from: "p-copy", to: "p-seo", text: "Validate canonical metadata tags" };
    }
    let m = step % 2;
    if m == 0 { return SamplePair { from: "a-lead", to: "a-rotator", text: "Re-run legacy JWT verifier check" }; }
    SamplePair { from: "a-lead", to: "a-audit", text: "Export token rotation audit trail" }
}

fn auto_sample_for_project(pidx: i64, step: i64) -> SamplePair {
    if pidx == 0 {
        let m = step % 4;
        if m == 0 { return SamplePair { from: "lead", to: "coder", text: "Guard empty carts" }; }
        if m == 1 { return SamplePair { from: "coder", to: "linter", text: "Check cart.ts types" }; }
        if m == 2 { return SamplePair { from: "lead", to: "research", text: "Verify session null check" }; }
        return SamplePair { from: "research", to: "web-search", text: "Known empty-session issues?" };
    }
    if pidx == 1 {
        let m = step % 2;
        if m == 0 { return SamplePair { from: "p-lead", to: "p-billing", text: "Verify Stripe annual coupons" }; }
        return SamplePair { from: "p-copy", to: "p-seo", text: "Audit pricing meta descriptions" };
    }
    SamplePair { from: "a-lead", to: "a-audit", text: "Capture rotation diff summary" }
}

// Trigger the next sample handoff across the current project tree (works on ALL projects!).
fn trigger_sample_handoff(ac: AgentCrew&, reduced: bool = false) {
    let lo, hi = active_range(ac);
    let cnt = hi - lo;
    if cnt < 2 { return; }
    let local_nodes = ac.nodes[lo..hi];
    var order: i64[>..] = [];
    order.push(0);
    collect_preorder_indices(local_nodes, 0, order);
    if order.len < 2 { return; }

    let pick = sample_handoff_for_project(ac.active_project_idx, ac.demo_step);
    ac.demo_step += 1;

    let has_from = find_node_by_id(local_nodes, pick.from) >= 0;
    let has_to = find_node_by_id(local_nodes, pick.to) >= 0;
    let from_id = if has_from && has_to { buf48(pick.from) } else { local_nodes[order[0]].id };
    let to_id = if has_from && has_to { buf48(pick.to) } else { local_nodes[order[1 % order.len]].id };
    let msg_txt: const u8[:] = if has_from && has_to { pick.text } else { "Sync latest subtask context" };

    let hid = buf48(str("hof-", ac.demo_step, "-", ac.seen_handoffs.len));
    push_handoff(ac, crew_handoff_new(hid, from_id, to_id, msg_txt), reduced);
}

fn trigger_sample_handoff(ac: AgentCrew&, ui: const kui_ui::Ui&) {
    trigger_sample_handoff(ac, kui::disabled_motion() || ui.reduced_motion);
}

// Apply a `CrewSteerAction` to `agent_id` in-place (independent per agent) and emit `AgentCrewEvent.Steered`.
fn steer_agent(
    ac: AgentCrew&,
    agent_id: const u8[:],
    action: CrewSteerAction,
    message: const u8[:] = "",
    zh: bool = false,
    reduced: bool = false,
) {
    let lo, hi = active_range(ac);
    var agent_name_buf = buf64(agent_id);
    let gidx = find_active_agent(ac, agent_id);
    if gidx >= 0 {
        agent_name_buf = ac.nodes[gidx].name;
        match action {
            Pause => {
                ac.nodes[gidx].status = CrewStatus.Paused;
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Paused by you", "已由你暂停"));
            },
            Resume => {
                ac.nodes[gidx].status = CrewStatus.Active;
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Resuming assigned task", "正在恢复任务"));
            },
            Stop => {
                ac.nodes[gidx].status = CrewStatus.Idle;
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Stopped", "已停止"));
            },
            Approve => {
                ac.nodes[gidx].status = CrewStatus.Active;
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Approved — applying changes", "已批准，正在执行"));
            },
            Decline => {
                ac.nodes[gidx].status = CrewStatus.Paused;
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Declined — awaiting guidance", "已拒绝，等待新指令"));
            },
            Retry => {
                ac.nodes[gidx].status = CrewStatus.Active;
                ac.nodes[gidx].context = kui_ui::clampf(ac.nodes[gidx].context * 0.65, 0.12, 0.72);
                ac.nodes[gidx].activity = buf128(tr_zh(zh, "Retrying clean run", "正在重新执行"));
            },
            Message => {
                if message.len > 0 {
                    ac.nodes[gidx].has_last = true;
                    ac.nodes[gidx].last = crew_last_handoff_new(tr_zh(zh, "You", "你"), message);
                    if ac.nodes[gidx].status == CrewStatus.Idle
                        || ac.nodes[gidx].status == CrewStatus.Paused
                        || ac.nodes[gidx].status == CrewStatus.Waiting
                    {
                        ac.nodes[gidx].status = CrewStatus.Active;
                    }
                    ac.nodes[gidx].activity = buf128(message);
                }
            },
        }
    }

    let eff_reduced = reduced || kui::disabled_motion();
    if !eff_reduced && hi > lo {
        let side = glow_side_for_nodes(ac.nodes[lo..hi], agent_id);
        record_card_glow(ac, agent_id, kui_ui::now_secs(), side);
    }

    let verb: const u8[:] = match action {
        Pause => tr_zh(zh, "Paused", "已暂停"),
        Resume => tr_zh(zh, "Resumed", "已恢复"),
        Stop => tr_zh(zh, "Stopped", "已停止"),
        Approve => tr_zh(zh, "Approved", "已批准"),
        Decline => tr_zh(zh, "Declined", "已拒绝"),
        Retry => tr_zh(zh, "Retried", "已重试"),
        Message => tr_zh(zh, "Sent instruction to", "已发送指令至"),
    };
    let summary = buf128(str(verb, " ", agent_name_buf));
    ac.sr_status = buf160(summary);
    show_toast(ac, summary);

    let has_msg = message.len > 0;
    push_event(ac, AgentCrewEvent.Steered {
        agent_id: buf48(agent_id),
        action: action,
        has_message: has_msg,
        message: buf256(message),
    });
}

fn steer_agent(
    ac: AgentCrew&,
    agent_id: const u8[:],
    action: CrewSteerAction,
    message: const u8[:],
    ui: const kui_ui::Ui&,
) {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    steer_agent(ac, agent_id, action, message, zh, rm);
}

fn submit_steer_editor(ac: AgentCrew&, ui: const kui_ui::Ui&) -> bool {
    if !ac.has_open_agent { return false; }
    let trimmed = trim_ws(ac.steer_editor.value);
    if trimmed.len == 0 { return false; }
    let msg_copy = buf256(trimmed);
    let target_copy = ac.open_agent_id;
    kui::set_text(ac.steer_editor, "");
    steer_agent(ac, target_copy, CrewSteerAction.Message, msg_copy, ui);
    true
}

// --- Animation Stepping ---

fn advance_animations(ac: AgentCrew&, reduced: bool) -> bool {
    var needs_frame = false;
    let now = kui_ui::now_secs();
    let lo, hi = active_range(ac);

    if ac.active_flight.active {
        let hop_cnt = max(1, ac.active_flight.hops.len);
        let total_dur = ac.active_flight.hop_secs * hop_cnt;
        let elapsed = (now - ac.active_flight.started) as f32;
        if elapsed >= total_dur {
            if !ac.active_flight.applied {
                ac.active_flight.applied = true;
                let to_id = ac.active_flight.to_id;
                let from_name = ac.active_flight.from_name;
                let has_lbl = ac.active_flight.has_label;
                let lbl = ac.active_flight.label;
                let gidx = find_active_agent(ac, to_id);
                if gidx >= 0 && has_lbl {
                    ac.nodes[gidx].has_last = true;
                    ac.nodes[gidx].last = crew_last_handoff_new(from_name, lbl);
                    if ac.nodes[gidx].status == CrewStatus.Idle {
                        ac.nodes[gidx].status = CrewStatus.Active;
                        ac.nodes[gidx].activity = lbl;
                    }
                }
                if !reduced && hi > lo {
                    let side = glow_side_for_nodes(ac.nodes[lo..hi], to_id);
                    record_card_glow(ac, to_id, now, side);
                    needs_frame = true;
                }
            }
            ac.active_flight = ActiveFlight {};
            ac.next_demo_at = now;
        } else if !reduced {
            needs_frame = true;
        }
    } else if ac.auto_handoffs
        && !reduced
        && !ac.has_open_agent
        && (now - ac.next_demo_at) >= 4.2
        && hi - lo >= 2
    {
        let local_nodes = ac.nodes[lo..hi];
        let pick = auto_sample_for_project(ac.active_project_idx, ac.demo_step);
        ac.demo_step += 1;
        if find_node_by_id(local_nodes, pick.from) >= 0 && find_node_by_id(local_nodes, pick.to) >= 0 {
            let h = crew_handoff_new(str("auto-", ac.demo_step), pick.from, pick.to, pick.text);
            start_handoff_internal(ac, h, false);
            needs_frame = true;
        } else {
            ac.next_demo_at = now;
        }
    }

    // Retain directional glows younger than 0.95s
    var write_i: i64 = 0;
    var read_i: i64 = 0;
    while read_i < ac.card_glows.len {
        let age = (now - ac.card_glows[read_i].started) as f32;
        if age >= 0.0 && age < 0.95 {
            if write_i != read_i {
                ac.card_glows[write_i] = ac.card_glows[read_i];
            }
            write_i += 1;
        }
        read_i += 1;
    }
    ac.card_glows.resize(write_i);

    if ac.card_glows.len > 0 && !reduced {
        needs_frame = true;
    }
    if ac.working_count() > 0 && !reduced {
        needs_frame = true;
    }
    needs_frame
}

// --- Visual, Shadow, Tactile & Connector Primitives ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn branch_color_at(bi: i64, p: kui::ProPalette) -> kgpui::Hsla {
    if bi < 0 { return p.blue; }
    let m = bi % 6;
    if m == 0 { return p.purple; }
    if m == 1 { return p.cyan; }
    if m == 2 { return p.green; }
    if m == 3 { return p.orange; }
    if m == 4 { return p.pink; }
    p.teal
}

fn build_tactile_box(
    ui: kui_ui::Ui&,
    eid: u64,
    role_v: kgpui::Role,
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

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(role_v)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .child(kui_ui::div(ui).relative().top(dy).w_full().flex_col().child(content));
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_pro_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    full_w: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_rest = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let bg_hov = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_rest = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let fg_cur = if style_kind == kui::ProBtnStyle.Ghost {
        kui::pro_mix_color(fg_rest, p.ink, hov * 0.85)
    } else {
        fg_rest
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let face_bg = kui::pro_mix_color(bg_rest, bg_hov, hov);
    let dy: f32 = if rm { 0.0 } else { 0.75 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, icon, 13.0, fg_cur).flex_none());
    }
    inner = inner.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_cur)
            .whitespace_nowrap()
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if full_w {
        btn = btn.w_full();
    } else {
        btn = btn.flex_none();
    }
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    btn
}

fn build_rolling_text(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    size_px: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe_v: f64 = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_v);
    var txt: u8[..64] = [];
    if prefix.len > 0 { txt.append(prefix); }
    if decimals <= 0 {
        let iv = floor(shown + 0.5) as i64;
        txt.append(str(iv));
    } else {
        let cents = floor(max(0.0, shown) * 100.0 + 0.5) as i64;
        let whole = cents / 100;
        let rem = cents % 100;
        txt.append(str(whole, "."));
        if rem < 10 { txt.push('0'); }
        txt.append(str(rem));
    }
    if suffix.len > 0 { txt.append(suffix); }
    var el = kui_ui::text_el(ui, txt)
        .relative()
        .top(dy)
        .text_size(size_px)
        .text_color(color)
        .whitespace_nowrap();
    if medium { el = el.font_medium(); }
    el
}

fn paint_l_elbow(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    radius: f32,
    base_color: kgpui::Hsla,
    pulse_color: kgpui::Hsla,
    pulse: f32,
    stroke_w: f32,
) {
    let dy = y1 - y0;
    let dx = x1 - x0;
    let r = max(0.0, min(radius, min(abs(dy) * 0.5, abs(dx) * 0.5)));
    var pts: kgpui::Point[>..] = [];
    if r < 1.0 {
        var k: i64 = 0;
        while k <= 10 {
            let u = (k as f32) / 10.0;
            pts.push(kui_ui::point(x0, y0 + dy * u));
            k += 1;
        }
        var j: i64 = 1;
        while j <= 6 {
            let u = (j as f32) / 6.0;
            pts.push(kui_ui::point(x0 + dx * u, y1));
            j += 1;
        }
    } else {
        let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };
        let sx: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
        let bx = x0;
        let by = y1 - sy * r;
        let cx = x0;
        let cy = y1;
        let dx_p = x0 + sx * r;
        let dy_p = y1;
        var k: i64 = 0;
        while k <= 8 {
            let u = (k as f32) / 8.0;
            pts.push(kui_ui::point(x0, y0 + (by - y0) * u));
            k += 1;
        }
        var q: i64 = 1;
        while q <= 6 {
            let u = (q as f32) / 6.0;
            let inv = 1.0 - u;
            pts.push(kui_ui::point(
                inv * inv * bx + 2.0 * inv * u * cx + u * u * dx_p,
                inv * inv * by + 2.0 * inv * u * cy + u * u * dy_p,
            ));
            q += 1;
        }
        var m: i64 = 1;
        while m <= 6 {
            let u = (m as f32) / 6.0;
            pts.push(kui_ui::point(dx_p + (x1 - dx_p) * u, y1));
            m += 1;
        }
    }

    if pts.len < 2 { return; }
    var base_pb = kui_ui::PathBuilder { .. };
    var idx: i64 = 0;
    while idx < pts.len {
        if idx == 0 { base_pb.move_to(pts[idx]); } else { base_pb.line_to(pts[idx]); }
        idx += 1;
    }
    base_pb.stroke_into(dl, stroke_w, base_color, false);

    if pulse >= 0.0 {
        let prog = kui_ui::clamp01(pulse);
        let seg_cnt = pts.len - 1;
        let total = seg_cnt as f32;
        if total > 0.5 {
            let head = prog * total;
            let span = max(2.5, total * 0.30);
            var seg_pb = kui_ui::PathBuilder { .. };
            var si: i64 = 0;
            while si < seg_cnt {
                let mid = (si as f32) + 0.5;
                let dist = abs(mid - head);
                if dist <= span {
                    let falloff = kui_ui::clamp01(1.0 - dist / span);
                    let alpha = falloff * falloff;
                    seg_pb.reset();
                    seg_pb.move_to(pts[si]);
                    seg_pb.line_to(pts[si + 1]);
                    seg_pb.stroke_into(dl, stroke_w + 0.7 * alpha, pulse_color.opacity(alpha), false);
                }
                si += 1;
            }
        }
    }
}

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
    pb.add_circle(cx, cy, outer, 14);
    pb.fill_into(dl, stroke_color);
    pb.reset();
    pb.add_circle(cx, cy, inner, 12);
    pb.fill_into(dl, fill_color);
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 Safe) ---

struct EdgeSpec {
    from_local: i64,
    to_local: i64,
    from_id: u8[..48],
    to_id: u8[..48],
    color: kgpui::Hsla,
    s_bend_vertical: bool,
    rest: bool,
    spot: f32,
}

struct AnchorDot {
    x: f32,
    y: f32,
    color: kgpui::Hsla,
    spot: f32,
}

fn build_links_canvas(
    ui: kui_ui::Ui&,
    tree_bounds: kui_ui::Bounds,
    edges: const EdgeSpec[:],
    card_eids: const u64[:],
    any_spot: f32,
    has_hop: bool,
    hop_from: const u8[:],
    hop_to: const u8[:],
    hop_prog: f32,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var anchors: AnchorDot[>..] = [];
    var missing = tree_bounds.size.width < 1.0 || tree_bounds.size.height < 1.0;

    if !missing {
        let tx = tree_bounds.origin.x;
        let ty = tree_bounds.origin.y;
        var idx: i64 = 0;
        while idx < edges.len {
            let edge = edges[idx];
            let b0 = ui.bounds_of(card_eids[edge.from_local]);
            let b1 = ui.bounds_of(card_eids[edge.to_local]);
            if b0.size.width < 1.0 || b1.size.width < 1.0 {
                missing = true;
                idx += 1;
                continue;
            }
            var pulse_v: f32 = -1.0;
            if has_hop {
                if bytes_eq(hop_from, edge.from_id) && bytes_eq(hop_to, edge.to_id) {
                    pulse_v = hop_prog;
                } else if bytes_eq(hop_from, edge.to_id) && bytes_eq(hop_to, edge.from_id) {
                    pulse_v = 1.0 - hop_prog;
                }
            }
            let rest_alpha: f32 = if pulse_v >= 0.0 {
                0.72
            } else if edge.rest {
                0.32
            } else {
                0.56
            };
            let dim_factor = 1.0 - 0.36 * any_spot * (1.0 - edge.spot);
            let base_alpha = kui_ui::clampf(
                rest_alpha * dim_factor + (0.94 - rest_alpha * dim_factor) * edge.spot,
                0.14,
                0.96,
            );
            let stroke_w = 1.5 + 0.80 * edge.spot;
            let base_c = edge.color.opacity(base_alpha);

            if edge.s_bend_vertical {
                let x0 = (b0.origin.x + b0.size.width * 0.5) - tx;
                let y0 = (b0.origin.y + b0.size.height) - ty;
                let x1 = (b1.origin.x + b1.size.width * 0.5) - tx;
                let y1 = b1.origin.y - ty;
                kui::pro_connector_pulse(dl, x0, y0, x1, y1, pulse_v, base_c, 8.0, stroke_w);
                anchors.push(AnchorDot { x: x0, y: y0, color: edge.color, spot: edge.spot });
            } else {
                let x0 = (b0.origin.x + 16.5) - tx;
                let y0 = (b0.origin.y + b0.size.height) - ty;
                let x1 = b1.origin.x - tx;
                let y1 = (b1.origin.y + b1.size.height * 0.5) - ty;
                paint_l_elbow(dl, x0, y0, x1, y1, 5.0, base_c, edge.color, pulse_v, stroke_w);
                anchors.push(AnchorDot { x: x0, y: y0, color: edge.color, spot: edge.spot });
            }
            idx += 1;
        }

        var ai: i64 = 0;
        while ai < anchors.len {
            let dot = anchors[ai];
            paint_ring_dot(
                dl,
                dot.x,
                dot.y,
                3.0 + 0.6 * dot.spot,
                card_bg,
                dot.color.opacity(kui_ui::clamp01(0.82 + 0.16 * dot.spot)),
                1.5 + 0.4 * dot.spot,
            );
            ai += 1;
        }
    }

    if missing && edges.len > 0 {
        ui.request_animation_frame();
    }

    kui_ui::canvas_el(ui, max(1.0, tree_bounds.size.width), max(1.0, tree_bounds.size.height), dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

fn build_tools_strip(ui: kui_ui::Ui&, tools: const u8[..24][:], p: kui::ProPalette) -> kui_ui::El {
    let shown = if tools.len > 4 { 3 } else { tools.len };
    var row = kui_ui::div(ui).flex_none().flex_row().items_center();
    var idx: i64 = 0;
    while idx < shown {
        var wrap = kui_ui::div(ui).flex_none().child(kui::pro_app_tile(ui, tools[idx], 16.0));
        if idx > 0 { wrap = wrap.ml(-4.0); }
        row = row.child(wrap);
        idx += 1;
    }
    if tools.len > shown {
        row = row.child(
            kui_ui::div(ui)
                .ml(-3.0)
                .h(16.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, str("+", tools.len - shown))
                        .text_size(9.5)
                        .font_semibold()
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }
    row
}

fn build_modal_tools_wrap(ui: kui_ui::Ui&, tools: const u8[..24][:], p: kui::ProPalette) -> kui_ui::El {
    var wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    var idx: i64 = 0;
    while idx < tools.len {
        wrap = wrap.child(
            kui_ui::div(ui)
                .h(22.0)
                .pl(4.0)
                .pr(7.0)
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_app_tile(ui, tools[idx], 14.0))
                .child(
                    kui_ui::text_el(ui, tools[idx])
                        .text_size(11.5)
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        );
        idx += 1;
    }
    wrap
}

fn find_glow_for_agent(glows: const CardGlowEntry[:], aid: const u8[:]) -> bool, f64, GlowSide {
    var idx: i64 = 0;
    while idx < glows.len {
        if bytes_eq(glows[idx].agent_id, aid) {
            return true, glows[idx].started, glows[idx].side;
        }
        idx += 1;
    }
    return false, 0.0, GlowSide.Top;
}

fn build_active_spinner(ui: kui_ui::Ui&, elapsed_ms: f32, color: kgpui::Hsla, rm: bool) -> kui_ui::El {
    if rm {
        return kui_ui::svg_el(ui, SPIN_ARC_SVG, 11.5, 24.0, color).flex_none();
    }
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 5.75;
    let cy: f32 = 5.75;
    let r: f32 = 4.08;
    pb.add_circle(cx, cy, r, 16);
    pb.stroke_into(dl, 1.25, color.opacity(0.25), false);
    pb.reset();
    let frac = (elapsed_ms / 900.0) - floor(elapsed_ms / 900.0);
    let a0 = -((PI * 0.5) as f32) + frac * TAU;
    pb.add_arc(cx, cy, r, a0, a0 + ((PI * 0.5) as f32), 10);
    pb.stroke_into(dl, 1.35, color, false);
    kui_ui::canvas_el(ui, 11.5, 11.5, dl.vertices).flex_none()
}

fn build_crew_card(
    ui: kui_ui::Ui&,
    base: u64,
    ag: const CrewAgentNode&,
    branch_color: kgpui::Hsla,
    compact: bool,
    full_width: bool,
    is_open: bool,
    custom_data: bool,
    glows: const CardGlowEntry[:],
    elapsed_ms: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let disp_name: const u8[:] = if custom_data { ag.name } else { tr_agent_name(ui, ag.id, ag.name) };
    let disp_act: const u8[:] = if custom_data { ag.activity } else { tr_activity(ui, ag.activity) };
    let ratio = sanitize_ratio(ag.context);
    let pct_int = floor(ratio * 100.0 + 0.5) as i64;
    let used_k = floor((ratio * ag.context_limit) / 1000.0 + 0.5) as i64;
    let lim_k = max(1, ag.context_limit / 1000);

    let bar_color = if ratio >= 0.95 {
        p.red
    } else if ratio >= 0.80 {
        p.orange
    } else {
        branch_color
    };
    let ctx_num_color = if ratio >= 0.95 {
        p.red_ink
    } else if ratio >= 0.80 {
        p.amber_ink
    } else {
        p.muted
    };

    let st_bg = match ag.status {
        Active => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let st_fg = match ag.status {
        Active => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.text,
    };

    var st_pill = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(4.0)
        .bg(st_bg)
        .flex_row()
        .items_center()
        .gap(4.0);
    if ag.status == CrewStatus.Active {
        st_pill = st_pill.child(build_active_spinner(ui, elapsed_ms, st_fg, rm));
    } else if ag.status == CrewStatus.Waiting {
        st_pill = st_pill.child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.amber).flex_none());
    } else if ag.status == CrewStatus.Done {
        st_pill = st_pill.child(kui::pro_check_draw(ui, done_chk_eid(base, ag.id), true, 12.0, false, p.green));
    } else if ag.status == CrewStatus.Failed {
        st_pill = st_pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, st_fg).flex_none());
    } else if ag.status == CrewStatus.Paused {
        st_pill = st_pill.child(kui::pro_icon(ui, kui::ProIcon.Pause, 10.5, st_fg).flex_none());
    }
    st_pill = st_pill.child(
        kui::pro_swap_label(ui, status_lbl_eid(base, ag.id), crew_status_label(ui, ag.status), 11.0, st_fg, true)
    );

    let act_color = match ag.status {
        Waiting => p.amber_ink,
        Failed => p.red_ink,
        _ => p.text,
    };
    let act_el = if ag.status == CrewStatus.Active {
        kui::pro_shimmer_text(ui, shimmer_eid(base, ag.id), disp_act, p.text, p.strong, 12.0, 16.0)
    } else {
        kui_ui::text_el(ui, disp_act)
            .text_size(12.0)
            .line_height(16.0)
            .text_color(act_color)
            .truncate()
    };

    var name_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(
            kui_ui::text_el(ui, disp_name)
                .text_size(12.5)
                .line_height(16.0)
                .font_medium()
                .text_color(p.strong)
                .truncate()
        );
    if !compact && ag.model.len > 0 {
        name_col = name_col.child(
            kui_ui::text_el(ui, ag.model)
                .text_size(11.0)
                .line_height(14.0)
                .text_color(p.muted)
                .truncate()
        );
    }

    var card_inner = kui_ui::div(ui)
        .w_full()
        .relative()
        .overflow_hidden()
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(if is_open { p.line_strong } else { p.line })
        .p(if compact { 8.5 } else { 10.0 })
        .flex_col()
        .gap(if compact { 5.0 } else { 6.0 });

    // Directional arrival gradient glow overlay (0.95s ease-out)
    let has_glow, glow_started, glow_side = find_glow_for_agent(glows, ag.id);
    if has_glow && !rm {
        let age = kui_ui::clamp01(((kui_ui::now_secs() - glow_started) as f32) / 0.95);
        let alpha = (1.0 - kui::pro_ease(age)) * (if p.dark { 0.30 } else { 0.22 });
        if alpha > 0.004 {
            let ang: f32 = match glow_side {
                Top => (PI * 0.5) as f32,
                Left => 0.0,
            };
            card_inner = card_inner.child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .rounded(8.0)
                    .bg_gradient(branch_color.opacity(alpha), kgpui::transparent_black(), ang, false)
            );
        }
    }

    card_inner = card_inner
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(7.0)
                .min_w_0()
                .child(kui::agent_avatar(ui, crew_avatar_seed(ag), 22.0, branch_color, ag.status == CrewStatus.Active))
                .child(name_col)
                .child(st_pill)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(16.0)
                .min_w_0()
                .overflow_hidden()
                .child(act_el)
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
                        .child(kui::pro_spring_bar_keyed(ui, ctx_bar_eid(base, ag.id), ratio, bar_color, p.chip, 3.0, 2.0))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .child(build_rolling_text(
                            ui,
                            ctx_num_eid(base, ag.id),
                            used_k,
                            0,
                            "",
                            str("k / ", lim_k, "k"),
                            11.0,
                            false,
                            ctx_num_color,
                        ))
                )
        );

    var tray_body = kui_ui::div(ui).w_full().p(2.5).flex_col().child(card_inner);
    let has_foot = ag.tools.len > 0 || ag.has_last;
    if has_foot {
        var foot = kui_ui::div(ui)
            .w_full()
            .h(21.0)
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .min_w_0();
        if ag.tools.len > 0 {
            foot = foot.child(build_tools_strip(ui, ag.tools, p));
        }
        if ag.has_last {
            let from_txt: const u8[:] = if custom_data {
                ag.last.from
            } else {
                tr_agent_name(ui, ag.last.from, ag.last.from)
            };
            foot = foot.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(kui_ui::svg_el(ui, CORNER_HANDOFF_SVG, 11.0, 24.0, p.muted).flex_none())
                    .child(
                        kui_ui::text_el(ui, from_txt)
                            .flex_none()
                            .text_size(11.0)
                            .line_height(14.0)
                            .font_medium()
                            .text_color(p.text)
                            .whitespace_nowrap()
                    )
                    .child(
                        kui_ui::text_el(ui, ag.last.text)
                            .flex_1()
                            .min_w_0()
                            .text_size(11.0)
                            .line_height(14.0)
                            .text_color(p.muted)
                            .truncate()
                    )
            );
        }
        tray_body = tray_body.child(foot);
    }

    let aria_txt = buf200(str(
        disp_name, ": ", crew_status_label(ui, ag.status), ", ", disp_act, ", ",
        kui::tr(ui, "context", "上下文"), " ", pct_int, "%",
    ));
    var card_box = build_tactile_box(
        ui,
        agent_card_eid(base, ag.id),
        kgpui::Role.TreeItem,
        aria_txt,
        10.0,
        p.tray,
        p.chip_hover,
        if is_open { p.line_strong } else { p.line_soft },
        branch_color.opacity(0.60),
        is_open,
        tray_body,
        p,
        rm,
    )
    .shadow(pro_card_shadow_token(p.dark));

    if full_width {
        card_box = card_box.w_full();
    } else {
        card_box = card_box.w(220.0).flex_none();
    }
    card_box
}

recursive fn build_descendant_stack(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const CrewAgentNode[:],
    parent_local: i64,
    branch_color: kgpui::Hsla,
    full_width: bool,
    open_id: const u8[:],
    has_open: bool,
    custom_data: bool,
    glows: const CardGlowEntry[:],
    elapsed_ms: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, i64 {
    var stack = kui_ui::div(ui).w_full().pl(24.0).flex_col().gap(10.0);
    var cnt: i64 = 0;
    var idx: i64 = 1;
    while idx < nodes.len {
        if nodes[idx].parent_idx == parent_local {
            let is_open = has_open && bytes_eq(nodes[idx].id, open_id);
            let card = build_crew_card(
                ui, base, nodes[idx], branch_color, true, full_width,
                is_open, custom_data, glows, elapsed_ms, p, rm,
            );
            let sub_stack, sub_cnt = build_descendant_stack(
                ui, base, nodes, idx, branch_color, full_width,
                open_id, has_open, custom_data, glows, elapsed_ms, p, rm,
            );
            if sub_cnt > 0 {
                stack = stack.child(kui_ui::div(ui).w_full().flex_col().gap(10.0).child(card).child(sub_stack));
            } else {
                stack = stack.child(card);
            }
            cnt += 1;
        }
        idx += 1;
    }
    return stack, cnt;
}

fn build_l1_section(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const CrewAgentNode[:],
    l1_indices: const i64[:],
    wide: bool,
    open_id: const u8[:],
    has_open: bool,
    custom_data: bool,
    glows: const CardGlowEntry[:],
    elapsed_ms: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full();
    if wide {
        row = row.mt(38.0).flex_row().items_start().justify_center().gap(10.0);
    } else {
        row = row.mt(12.0).pl(28.0).flex_col().gap(12.0);
    }

    var bi: i64 = 0;
    while bi < l1_indices.len {
        let l1_idx = l1_indices[bi];
        let bcol = branch_color_at(bi, p);
        let is_open = has_open && bytes_eq(nodes[l1_idx].id, open_id);
        let c1 = build_crew_card(
            ui, base, nodes[l1_idx], bcol, false, !wide,
            is_open, custom_data, glows, elapsed_ms, p, rm,
        );
        let below, child_cnt = build_descendant_stack(
            ui, base, nodes, l1_idx, bcol, !wide,
            open_id, has_open, custom_data, glows, elapsed_ms, p, rm,
        );
        let col_w: f32 = if child_cnt == 0 { 220.0 } else { 244.0 };
        var hang = kui_ui::div(ui).flex_col().gap(12.0).child(c1);
        if wide {
            hang = hang.w(col_w).flex_none();
        } else {
            hang = hang.w_full();
        }
        if child_cnt > 0 {
            hang = hang.child(below);
        }
        row = row.child(hang);
        bi += 1;
    }
    row
}

fn build_proj_menu_items(
    ui: kui_ui::Ui&,
    base: u64,
    projs: const ProjectSlot[:],
    all_nodes: const CrewAgentNode[:],
    active_idx: i64,
    custom_data: bool,
    container_w: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(proj_menu_eid(base))
        .role(kgpui::Role.ListBox)
        .aria_label(kui::tr(ui, "Select project crew", "切换项目协作组"))
        .w(300.0)
        .max_w(max(220.0, container_w - 24.0))
        .p(4.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(2.0);

    var pi: i64 = 0;
    while pi < projs.len {
        let sl = projs[pi];
        let sel = pi == active_idx;
        let pname: const u8[:] = if custom_data { sl.name } else { tr_project_name(ui, sl.id, sl.name) };
        let lo = max(0, min(sl.node_start, all_nodes.len));
        let hi = max(lo, min(sl.node_start + sl.node_count, all_nodes.len));
        var w_cnt: i64 = 0;
        var u_cnt: i64 = 0;
        var ni = lo;
        while ni < hi {
            if all_nodes[ni].status == CrewStatus.Active { w_cnt += 1; }
            if all_nodes[ni].status == CrewStatus.Waiting { u_cnt += 1; }
            ni += 1;
        }

        var row_inner = kui_ui::div(ui)
            .w_full()
            .h(32.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, pname)
                    .flex_1()
                    .min_w_0()
                    .text_size(12.5)
                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(p.strong)
                    .truncate()
            );
        if u_cnt > 0 {
            row_inner = row_inner.child(
                kui_ui::text_el(ui, str(u_cnt, " ", kui::tr(ui, "needs you", "待确认")))
                    .flex_none()
                    .text_size(11.0)
                    .text_color(p.amber_ink)
                    .whitespace_nowrap()
            );
        } else if w_cnt > 0 {
            row_inner = row_inner.child(
                kui_ui::text_el(ui, str(w_cnt, " ", kui::tr(ui, "working", "工作中")))
                    .flex_none()
                    .text_size(11.0)
                    .text_color(p.blue)
                    .whitespace_nowrap()
            );
        }
        if sel {
            row_inner = row_inner.child(
                kui::pro_check_draw(ui, proj_chk_eid(base, pi), true, 14.0, false, p.primary)
            );
        }

        let opt = build_tactile_box(
            ui,
            proj_opt_eid(base, pi),
            kgpui::Role.ListBoxOption,
            pname,
            7.0,
            if sel { p.select } else { kgpui::transparent_black() },
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            sel,
            row_inner,
            p,
            rm,
        )
        .w_full();
        list = list.child(opt);
        pi += 1;
    }
    list
}

fn build_usage_cell(ui: kui_ui::Ui&, label: const u8[:], value_el: kui_ui::El, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(2.0)
        .child(
            kui_ui::text_el(ui, label)
                .text_size(11.0)
                .line_height(14.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .h(16.0)
                .flex_row()
                .items_center()
                .child(value_el)
        )
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    elapsed_ms: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let raw = elapsed_ms / 1200.0;
    let phase: f32 = if rm { 0.3 } else { raw - floor(raw) };
    if !rm { ui.request_animation_frame(); }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading agent crew", "正在加载智能体协作组"))
        .busy(true)
        .w_full()
        .p(16.0)
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .justify_between()
                .items_center()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 180.0, 20.0, 6.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 120.0, 16.0, 5.0, phase + 0.12))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(kui::pro_skeleton_bar_shimmer(ui, 214.0, 114.0, 10.0, phase + 0.22))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_center()
                .gap(16.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 214.0, 114.0, 10.0, phase + 0.30))
                .child(kui::pro_skeleton_bar_shimmer(ui, 214.0, 114.0, 10.0, phase + 0.38))
                .child(kui::pro_skeleton_bar_shimmer(ui, 214.0, 114.0, 10.0, phase + 0.46))
        )
}

fn build_steering_modal(
    ui: kui_ui::Ui&,
    base: u64,
    ag: const CrewAgentNode&,
    branch_color: kgpui::Hsla,
    custom_data: bool,
    details_open: bool,
    steer_ed: const kui::Editor&,
    elapsed_ms: f32,
    container_w: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let disp_name: const u8[:] = if custom_data { ag.name } else { tr_agent_name(ui, ag.id, ag.name) };
    let disp_act: const u8[:] = if custom_data { ag.activity } else { tr_activity(ui, ag.activity) };
    let live_secs: i64 = if ag.status == CrewStatus.Active {
        ag.elapsed_secs + (max(0.0, elapsed_ms / 1000.0) as i64)
    } else {
        ag.elapsed_secs
    };
    let ratio = sanitize_ratio(ag.context);
    let used_k = floor((ratio * ag.context_limit) / 1000.0 + 0.5) as i64;
    let lim_k = max(1, ag.context_limit / 1000);
    let cost_str = format_usd(ag.cost);
    let provider_key = infer_provider_key(ag.model);
    let task_text: const u8[:] = if ag.task.len > 0 { ag.task } else { disp_act };

    // Animated modal entrance (`220ms` scrim fade + `8px` dialog settle, keyed by open agent id)
    let modal_eid = steer_modal_eid(base);
    let aid_key = kui_ui::eid_hash(ag.id) as i64;
    var modal_t: f32 = 1.0;
    {
        let st .= ui.state_of(modal_eid);
        if !st.initialized || st.int_val != aid_key {
            st.initialized = true;
            st.int_val = aid_key;
            st.clock.restart(rm);
        }
        let age, moving = st.clock.time(0.22, rm);
        if moving { ui.request_animation_frame(); }
        modal_t = if rm { 1.0 } else { kui::pro_ease(kui_ui::clamp01(age / 0.22)) };
    }

    // Header name + optional Done checkmark
    var name_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, disp_name)
                .text_size(13.5)
                .font_medium()
                .text_color(p.strong)
                .truncate()
        );
    if ag.status == CrewStatus.Done {
        name_row = name_row.child(
            kui::pro_check_draw(ui, steer_done_eid(base, ag.id), true, 14.0, false, p.green)
        );
    }

    let close_btn = build_tactile_box(
        ui,
        steer_close_eid(base),
        kgpui::Role.Button,
        kui::tr(ui, "Close inspector", "关闭详情面板"),
        6.0,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        kui_ui::div(ui)
            .size(24.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted)),
        p,
        rm,
    )
    .size(24.0)
    .flex_none();

    let hdr = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui::agent_avatar(ui, crew_avatar_seed(ag), 26.0, branch_color, ag.status == CrewStatus.Active))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(name_row)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .min_w_0()
                        .child(kui::brand_mark_el(ui, provider_brand_for_key(provider_key), 12.0, p.muted).flex_none())
                        .child(
                            kui_ui::text_el(ui, ag.model)
                                .text_size(11.5)
                                .text_color(p.muted)
                                .truncate()
                        )
                )
        )
        .child(close_btn);

    let time_val = kui_ui::text_el(ui, format_duration_secs(live_secs))
        .text_size(12.5)
        .line_height(16.0)
        .font_medium()
        .text_color(p.ink)
        .truncate();
    let cost_val = if is_finite(ag.cost) && ag.cost >= 0.01 {
        build_rolling_text(ui, steer_cost_eid(base, ag.id), ag.cost, 2, "$", "", 12.5, true, p.ink)
    } else {
        kui_ui::text_el(ui, cost_str)
            .text_size(12.5)
            .line_height(16.0)
            .font_medium()
            .text_color(p.ink)
            .truncate()
    };
    let ctx_val = build_rolling_text(
        ui,
        steer_ctx_eid(base, ag.id),
        used_k,
        0,
        "",
        str("k / ", lim_k, "k"),
        12.5,
        true,
        p.ink,
    );

    var metrics_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(build_usage_cell(ui, kui::tr(ui, "Time", "耗时"), time_val, p));
    if cost_str.len > 0 {
        metrics_row = metrics_row.child(build_usage_cell(ui, kui::tr(ui, "Cost", "花费"), cost_val, p));
    }
    metrics_row = metrics_row.child(build_usage_cell(ui, kui::tr(ui, "Context", "上下文"), ctx_val, p));

    let metrics_strip = kui_ui::div(ui)
        .w_full()
        .py_pad(8.0)
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .flex_col()
        .gap(7.0)
        .child(metrics_row)
        .child(kui::pro_spring_bar_keyed(ui, steer_bar_eid(base, ag.id), ratio, branch_color, p.chip, 4.0, 2.0));

    // Steering action buttons row (equal flex_1 widths, exact icons & Ghost Stop style)
    var actions_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
    match ag.status {
        Active => {
            actions_row = actions_row
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_pause_eid(base), kui::tr(ui, "Pause", "暂停"),
                    true, kui::ProIcon.Pause, kui::ProBtnStyle.Secondary, true, p, rm,
                )))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_stop_eid(base), kui::tr(ui, "Stop", "停止"),
                    false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true, p, rm,
                )));
        },
        Waiting => {
            actions_row = actions_row
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_approve_eid(base), kui::tr(ui, "Approve", "批准"),
                    true, kui::ProIcon.Check, kui::ProBtnStyle.Primary, true, p, rm,
                )))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_decline_eid(base), kui::tr(ui, "Decline", "拒绝"),
                    true, kui::ProIcon.Close, kui::ProBtnStyle.Secondary, true, p, rm,
                )));
        },
        Failed => {
            actions_row = actions_row
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_retry_eid(base), kui::tr(ui, "Retry", "重试"),
                    true, kui::ProIcon.Refresh, kui::ProBtnStyle.Primary, true, p, rm,
                )))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_stop_fail_eid(base), kui::tr(ui, "Stop", "停止"),
                    false, kui::ProIcon.Close, kui::ProBtnStyle.Secondary, true, p, rm,
                )));
        },
        _ => {
            actions_row = actions_row
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_resume_eid(base), kui::tr(ui, "Resume", "恢复运行"),
                    true, kui::ProIcon.Play, kui::ProBtnStyle.Primary, true, p, rm,
                )))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(build_pro_action_btn(
                    ui, steer_restart_eid(base), kui::tr(ui, "Restart", "重新开始"),
                    true, kui::ProIcon.Refresh, kui::ProBtnStyle.Secondary, true, p, rm,
                )));
        },
    }

    // Real persistent Editor input_line + Send CTA
    let ph = buf96(str(kui::tr(ui, "Message", "发送指令给"), " ", disp_name, "…"));
    let ed_focused = ui.is_focused(steer_ed.id);
    let editor_box = kui_ui::div(ui)
        .w_full()
        .pt(2.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(p.chip)
                .border_1()
                .border_color(if ed_focused { p.focus } else { p.line_strong })
                .flex_row()
                .items_center()
                .child(kui::input_line(ui, steer_ed, ph, 12.0, 22.0, p.ink, p.muted, p.accent_soft))
        )
        .child(build_pro_action_btn(
            ui, steer_send_eid(base), kui::tr(ui, "Send", "发送"),
            true, kui::ProIcon.ArrowUp, kui::ProBtnStyle.Primary, false, p, rm,
        ));

    var dialog = kui_ui::div(ui)
        .id_u64(steer_dialog_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(disp_name)
        .w(340.0)
        .max_w(max(240.0, container_w - 32.0))
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(10.0)
        .child(hdr)
        .child(
            kui_ui::text_el(ui, task_text)
                .text_size(12.5)
                .line_height(18.0)
                .text_color(p.text)
        )
        .child(metrics_strip);

    // Collapsible Tools & handoff via pro_fold
    let has_details = ag.tools.len > 0 || ag.has_last;
    if has_details {
        let toggle = build_tactile_box(
            ui,
            steer_details_toggle_eid(base),
            kgpui::Role.Button,
            kui::tr(ui, "Context and handoff details", "上下文与交接详情"),
            6.0,
            p.subtle,
            p.chip_hover,
            p.line_soft,
            p.line,
            details_open,
            kui_ui::div(ui)
                .w_full()
                .h(24.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Tools & handoff", "连接工具与交接"))
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.text)
                )
                .child(kui::pro_icon(
                    ui,
                    if details_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    12.0,
                    p.muted,
                )),
            p,
            rm,
        )
        .w_full()
        .expanded(details_open);
        dialog = dialog.child(toggle);

        let fold_amt = kui::pro_phase(ui, steer_fold_phase_eid(base, ag.id), details_open, 0.24, 0.24);
        if details_open || fold_amt > 0.002 {
            var fold_inner = kui_ui::div(ui).w_full().pt(2.0).flex_col().gap(8.0);
            if ag.tools.len > 0 {
                fold_inner = fold_inner.child(build_modal_tools_wrap(ui, ag.tools, p));
            }
            if ag.has_last {
                fold_inner = fold_inner.child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(5.0)
                        .child(kui_ui::svg_el(ui, CORNER_HANDOFF_SVG, 12.0, 24.0, p.muted).flex_none())
                        .child(
                            kui_ui::text_el(ui, str(ag.last.from, ":"))
                                .flex_none()
                                .text_size(11.5)
                                .line_height(16.0)
                                .font_medium()
                                .text_color(p.text)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::text_el(ui, ag.last.text)
                                .flex_1()
                                .min_w_0()
                                .text_size(11.5)
                                .line_height(16.0)
                                .text_color(p.muted)
                        )
                );
            }
            let folded = kui::pro_fold(ui, steer_fold_box_eid(base, ag.id), fold_amt, 64.0, fold_inner)
                .mt(-4.0 * (1.0 - fold_amt));
            dialog = dialog.child(folded);
        }
    }

    dialog = dialog.child(actions_row).child(editor_box);

    let scrim_alpha = (if p.dark { 0.48 } else { 0.22 }) * modal_t;
    kui_ui::div(ui)
        .id_u64(steer_scrim_eid(base))
        .absolute()
        .inset_0()
        .overlay()
        .bg(kui_ui::hsla(0.0, 0.0, 0.0, scrim_alpha))
        .flex_row()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .relative()
                .top(8.0 * (1.0 - modal_t))
                .opacity(modal_t)
                .child(dialog)
        )
}

// --- Pre-Render Interaction & Keyboard Dispatch (Zero 1-Frame Lag) ---

fn handle_pre_render_events(ac: AgentCrew&, ui: kui_ui::Ui&, base: u64, rm: bool) {
    if ac.loading || ac.empty || ac.projects.len == 0 { return; }

    let lo, hi = active_range(ac);
    if hi <= lo { return; }

    // 1. Steering modal active: route Editor typing, buttons, close, scrim, and Escape
    if ac.has_open_agent {
        let open_id_copy = ac.open_agent_id;
        let ed_ev = kui::edit_input(ac.steer_editor, ui);
        if ed_ev == kui::EditEvent.Submitted || ui.was_clicked(steer_send_eid(base)) {
            let _ = submit_steer_editor(ac, ui);
            return;
        }
        if ed_ev == kui::EditEvent.Cancelled {
            ac.has_open_agent = false;
            ac.open_agent_id.resize(0);
            ui.set_focus(base, true);
            return;
        }
        if ui.was_clicked(steer_close_eid(base)) || ui.was_clicked(steer_scrim_eid(base)) {
            ac.has_open_agent = false;
            ac.open_agent_id.resize(0);
            ui.set_focus(base, false);
            return;
        }
        if ui.was_clicked(steer_details_toggle_eid(base)) {
            ac.inspector_details_open = !ac.inspector_details_open;
            return;
        }
        if ui.was_clicked(steer_pause_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Pause, "", ui);
            return;
        }
        if ui.was_clicked(steer_stop_eid(base)) || ui.was_clicked(steer_stop_fail_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Stop, "", ui);
            return;
        }
        if ui.was_clicked(steer_resume_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Resume, "", ui);
            return;
        }
        if ui.was_clicked(steer_restart_eid(base)) || ui.was_clicked(steer_retry_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Retry, "", ui);
            return;
        }
        if ui.was_clicked(steer_approve_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Approve, "", ui);
            return;
        }
        if ui.was_clicked(steer_decline_eid(base)) {
            steer_agent(ac, open_id_copy, CrewSteerAction.Decline, "", ui);
            return;
        }
        // Escape closes modal even when focus is on dialog/buttons rather than editor
        var ei: i64 = 0;
        while ei < ui.events.len {
            let ev = ui.events[ei];
            if ev.kind == kui_ui::UiEventKind.KeyDown && key_is_escape(ui.event_key_name(ev)) {
                ac.has_open_agent = false;
                ac.open_agent_id.resize(0);
                ui.set_focus(base, true);
                return;
            }
            ei += 1;
        }
        // Blank dialog clicks (`ui.clicked_eid == steer_dialog_eid(base)`) are intentionally ignored.
        return;
    }

    // 2. Modal closed: handle header controls, project dropdown options, cards, and canvas clicks
    var click_consumed = false;

    if ui.was_clicked(handoff_btn_eid(base)) {
        ac.project_menu_open = false;
        trigger_sample_handoff(ac, rm);
        click_consumed = true;
    } else if ac.projects.len > 1 && ui.was_clicked(proj_btn_eid(base)) {
        ac.project_menu_open = !ac.project_menu_open;
        click_consumed = true;
    }

    if !click_consumed && ac.project_menu_open {
        var pi: i64 = 0;
        while pi < ac.projects.len {
            if ui.was_clicked(proj_opt_eid(base, pi)) {
                let target_pid = ac.projects[pi].id;
                select_project(ac, target_pid);
                click_consumed = true;
                break;
            }
            pi += 1;
        }
    }

    // Agent card clicks
    if !click_consumed {
        var ni = lo;
        while ni < hi {
            let cid = agent_card_eid(base, ac.nodes[ni].id);
            if ui.was_clicked(cid) {
                let target_aid = ac.nodes[ni].id;
                ac.project_menu_open = false;
                ac.has_open_agent = true;
                ac.open_agent_id = target_aid;
                push_event(ac, AgentCrewEvent.Selected { agent_id: target_aid });
                click_consumed = true;
                break;
            }
            ni += 1;
        }
    }

    // Clicking anywhere on canvas outside project switcher closes the dropdown
    if !click_consumed && ac.project_menu_open && ui.clicked_eid != 0 {
        if ui.clicked_eid != proj_menu_eid(base) && ui.clicked_eid != proj_btn_eid(base) {
            ac.project_menu_open = false;
        }
    }

    // 3. Keyboard navigation across crew tree (Up/Down/Left/Right/Home/End/Return/Space/Escape)
    let lo2, hi2 = active_range(ac);
    if hi2 <= lo2 { return; }
    let local_nodes = ac.nodes[lo2..hi2];
    var order: i64[>..] = [];
    order.push(0);
    collect_preorder_indices(local_nodes, 0, order);
    if order.len == 0 { return; }

    // Sync focused_card_idx if focus currently rests on a specific card
    var oi: i64 = 0;
    while oi < order.len {
        let aid_check = local_nodes[order[oi]].id;
        if ui.is_focused(agent_card_eid(base, aid_check)) {
            ac.focused_card_idx = oi;
            break;
        }
        oi += 1;
    }

    var ki: i64 = 0;
    while ki < ui.events.len {
        let ev = ui.events[ki];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let kn = ui.event_key_name(ev);
            if key_is_escape(kn) {
                if ac.project_menu_open {
                    ac.project_menu_open = false;
                }
            } else if key_is_right(kn) || key_is_down(kn) {
                ac.focused_card_idx = (ac.focused_card_idx + 1) % order.len;
                let aid_next = local_nodes[order[ac.focused_card_idx]].id;
                ui.set_focus(agent_card_eid(base, aid_next), true);
            } else if key_is_left(kn) || key_is_up(kn) {
                ac.focused_card_idx = if ac.focused_card_idx <= 0 { order.len - 1 } else { ac.focused_card_idx - 1 };
                let aid_prev = local_nodes[order[ac.focused_card_idx]].id;
                ui.set_focus(agent_card_eid(base, aid_prev), true);
            } else if key_is_home(kn) {
                ac.focused_card_idx = 0;
                let aid_first = local_nodes[order[0]].id;
                ui.set_focus(agent_card_eid(base, aid_first), true);
            } else if key_is_end(kn) {
                ac.focused_card_idx = order.len - 1;
                let aid_last = local_nodes[order[ac.focused_card_idx]].id;
                ui.set_focus(agent_card_eid(base, aid_last), true);
            } else if !click_consumed && (key_is_return(kn) || key_is_space(kn)) {
                let fidx = max(0, min(ac.focused_card_idx, order.len - 1));
                let target_aid = local_nodes[order[fidx]].id;
                ac.project_menu_open = false;
                ac.has_open_agent = true;
                ac.open_agent_id = target_aid;
                push_event(ac, AgentCrewEvent.Selected { agent_id: target_aid });
            }
        }
        ki += 1;
    }
}

fn update_hovered_agent(ac: AgentCrew&, ui: const kui_ui::Ui&, base: u64) {
    let lo, hi = active_range(ac);
    var idx = lo;
    while idx < hi {
        let cid = agent_card_eid(base, ac.nodes[idx].id);
        if ui.is_hovered(cid) {
            ac.has_hovered_agent = true;
            ac.hovered_agent_id = ac.nodes[idx].id;
            return;
        }
        idx += 1;
    }
    ac.has_hovered_agent = false;
    ac.hovered_agent_id.resize(0);
}

// Collect edges & per-node branch colors for active project (supports arbitrary depth).
fn collect_tree_edges(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const CrewAgentNode[:],
    wide: bool,
    has_focus: bool,
    focus_id: const u8[:],
    p: kui::ProPalette,
    edges_out: EdgeSpec[>..]&,
    colors_out: kgpui::Hsla[>..]&,
) {
    colors_out.resize(0);
    var init_i: i64 = 0;
    while init_i < nodes.len {
        colors_out.push(p.blue);
        init_i += 1;
    }
    if nodes.len == 0 { return; }

    // Assign branch colors to L1 children and propagate to all descendants
    var branch_of: i64[>..] = [];
    var bi_init: i64 = 0;
    while bi_init < nodes.len {
        branch_of.push(-1);
        bi_init += 1;
    }
    var l1_rank: i64 = 0;
    var i1: i64 = 1;
    while i1 < nodes.len {
        if nodes[i1].parent_idx == 0 {
            branch_of[i1] = l1_rank;
            colors_out[i1] = branch_color_at(l1_rank, p);
            l1_rank += 1;
        }
        i1 += 1;
    }
    var pass: i64 = 0;
    while pass < 4 {
        var k: i64 = 1;
        while k < nodes.len {
            let par = nodes[k].parent_idx;
            if par > 0 && par < nodes.len && branch_of[k] < 0 && branch_of[par] >= 0 {
                branch_of[k] = branch_of[par];
                colors_out[k] = colors_out[par];
            }
            k += 1;
        }
        pass += 1;
    }

    // Emit directed parent -> child edges with spring spotlight
    var ni: i64 = 1;
    while ni < nodes.len {
        let par = nodes[ni].parent_idx;
        if par >= 0 && par < nodes.len {
            let from_id = nodes[par].id;
            let to_id = nodes[ni].id;
            let is_top_edge = par == 0;
            let edge_col = if is_top_edge { p.blue } else { colors_out[ni] };
            let rest = nodes[ni].status != CrewStatus.Active && nodes[ni].status != CrewStatus.Waiting;
            let lit = has_focus && (bytes_eq(focus_id, from_id) || bytes_eq(focus_id, to_id));
            let spot = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                edge_spot_eid(base, from_id, to_id),
                if lit { 1.0 } else { 0.0 },
                0.22,
            ));
            edges_out.push(EdgeSpec {
                from_local: par,
                to_local: ni,
                from_id: from_id,
                to_id: to_id,
                color: edge_col,
                s_bend_vertical: is_top_edge && wide,
                rest: rest,
                spot: spot,
            });
        }
        ni += 1;
    }
}

// --- Main Render Entry Point ---

fn render(ac: AgentCrew&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(ac.id_str());
    let rm = kui::disabled_motion() || ui.reduced_motion;

    // Ensure steer_editor ID stays pinned to this instance's base
    let want_ed_id = steer_editor_eid(base);
    if ac.steer_editor.id != want_ed_id {
        ac.steer_editor.id = want_ed_id;
    }

    // Measure responsive container width with immediate viewport-change sync
    let measured = ui.bounds_of(base).size.width;
    if abs(ui.viewport_w - ac.last_vp_w) > 0.5 {
        ac.last_vp_w = ui.viewport_w;
        ac.measured_width = if measured > 20.0 && measured <= ui.viewport_w + 1.0 {
            measured
        } else {
            max(200.0, ui.viewport_w)
        };
    } else if measured > 20.0 {
        ac.measured_width = measured;
    } else if ac.measured_width <= 20.0 {
        ac.measured_width = max(200.0, ui.viewport_w);
    }

    let elapsed_ms = max(0.0, ((kui_ui::now_secs() - ac.boot) * 1000.0) as f32);

    // 1. Loading skeleton state
    if ac.loading {
        return build_loading_view(ui, base, elapsed_ms, p, rm);
    }

    // 2. Empty state
    if ac.empty || ac.projects.len == 0 {
        return kui_ui::div(ui)
            .id_u64(base)
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "No active agent crew", "暂无活跃的智能体协作组"))
            .w_full()
            .child(
                kui_ui::div(ui)
                    .id_u64(empty_eid(base))
                    .w_full()
                    .child(kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Users,
                        kui::tr(ui, "No active agent crew", "暂无活跃的智能体协作组"),
                        kui::tr(
                            ui,
                            "Assign a lead agent and sub-agents to monitor live handoffs and context windows.",
                            "配置主控智能体与子智能体后，即可在此实时查看上下文用量与交接脉动。",
                        ),
                    ))
            );
    }

    // 3. Pre-render interaction & animation advance (zero 1-frame lag!)
    handle_pre_render_events(ac, ui, base, rm);
    update_hovered_agent(ac, ui, base);
    if advance_animations(ac, rm) {
        ui.request_animation_frame();
    }

    // Clamp active project index and slice active project's nodes
    let pidx = max(0, min(ac.active_project_idx, ac.projects.len - 1));
    ac.active_project_idx = pidx;
    let lo, hi = project_range(ac, pidx);
    if hi <= lo {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Users,
                kui::tr(ui, "No active agent crew", "暂无活跃的智能体协作组"),
                kui::tr(
                    ui,
                    "Assign a lead agent and sub-agents to monitor live handoffs and context windows.",
                    "配置主控智能体与子智能体后，即可在此实时查看上下文用量与交接脉动。",
                ),
            ));
    }

    let local_nodes = ac.nodes[lo..hi];
    var l1_indices: i64[>..] = [];
    var scan_i: i64 = 1;
    while scan_i < local_nodes.len {
        if local_nodes[scan_i].parent_idx == 0 {
            l1_indices.push(scan_i);
        }
        scan_i += 1;
    }

    let container_w = ac.measured_width;
    let wide = container_w >= 720.0 && l1_indices.len <= 3;

    let total_agents = local_nodes.len;
    let working_agents = ac.working_count();
    let waiting_agents = ac.waiting_count();
    let total_cost_v = sum_tree_cost_nodes(local_nodes);

    let active_slot = ac.projects[pidx];
    let proj_title: const u8[:] = if ac.custom_data {
        active_slot.name
    } else {
        tr_project_name(ui, active_slot.id, active_slot.name)
    };

    // 4. Header bar
    let header_left = if ac.projects.len > 1 {
        let menu_open = ac.project_menu_open;
        build_tactile_box(
            ui,
            proj_btn_eid(base),
            kgpui::Role.Button,
            proj_title,
            6.0,
            if menu_open { p.chip } else { kgpui::transparent_black() },
            p.chip_hover,
            kgpui::transparent_black(),
            p.line,
            menu_open,
            kui_ui::div(ui)
                .h(28.0)
                .pl(8.0)
                .pr(7.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.muted).flex_none())
                .child(
                    kui_ui::text_el(ui, proj_title)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate()
                )
                .child(kui::pro_icon(
                    ui,
                    if menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    12.0,
                    p.muted,
                ).flex_none()),
            p,
            rm,
        )
        .flex_none()
        .expanded(menu_open)
    } else {
        kui_ui::text_el(ui, proj_title)
            .text_size(13.5)
            .font_medium()
            .text_color(p.strong)
            .truncate()
    };

    var hdr_right = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0)
        .child(build_pro_action_btn(
            ui,
            handoff_btn_eid(base),
            kui::tr(ui, "Send handoff", "模拟交接"),
            true,
            kui::ProIcon.Bolt,
            kui::ProBtnStyle.Secondary,
            false,
            p,
            rm,
        ));
    if working_agents > 0 {
        hdr_right = hdr_right.child(build_rolling_text(
            ui,
            hdr_working_eid(base),
            working_agents,
            0,
            "",
            str(" ", kui::tr(ui, "working", "工作中")),
            12.0,
            true,
            p.blue,
        ));
    }
    if waiting_agents > 0 {
        hdr_right = hdr_right.child(
            kui_ui::text_el(ui, str(waiting_agents, " ", kui::tr(ui, "needs you", "待确认")))
                .text_size(12.0)
                .font_medium()
                .text_color(p.amber_ink)
                .whitespace_nowrap()
        );
    }
    if total_cost_v >= 0.01 {
        hdr_right = hdr_right.child(build_rolling_text(
            ui,
            hdr_cost_eid(base),
            total_cost_v,
            2,
            "$",
            "",
            12.0,
            true,
            p.ink,
        ));
    }
    hdr_right = hdr_right.child(
        kui_ui::text_el(ui, str(total_agents, " ", kui::tr(ui, "agents", "个智能体")))
            .text_size(12.0)
            .text_color(p.muted)
            .whitespace_nowrap()
    );

    let header = kui_ui::div(ui)
        .w_full()
        .mb(16.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(header_left)
        .child(hdr_right);

    // 5. Spotlight, edges & active multi-hop flight progress
    let has_focus = ac.has_hovered_agent || ac.has_open_agent;
    let focus_id: const u8[:] = if ac.has_hovered_agent { ac.hovered_agent_id } else { ac.open_agent_id };
    let any_spot = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        any_spot_eid(base),
        if has_focus { 1.0 } else { 0.0 },
        0.22,
    ));

    var edges: EdgeSpec[>..] = [];
    var node_colors: kgpui::Hsla[>..] = [];
    collect_tree_edges(ui, base, local_nodes, wide, has_focus, focus_id, p, edges, node_colors);

    var card_eids: u64[>..] = [];
    var ci: i64 = 0;
    while ci < local_nodes.len {
        card_eids.push(agent_card_eid(base, local_nodes[ci].id));
        ci += 1;
    }

    var has_hop = false;
    var hop_from: u8[..48] = [];
    var hop_to: u8[..48] = [];
    var hop_prog: f32 = 0.0;
    if ac.active_flight.active && !rm && ac.active_flight.hops.len > 0 {
        let elapsed_fl = max(0.0, (kui_ui::now_secs() - ac.active_flight.started) as f32);
        let hop_i = floor(elapsed_fl / ac.active_flight.hop_secs) as i64;
        if hop_i >= 0 && hop_i < ac.active_flight.hops.len {
            let local_t = kui_ui::clamp01((elapsed_fl - hop_i * ac.active_flight.hop_secs) / ac.active_flight.hop_secs);
            has_hop = true;
            hop_from = ac.active_flight.hops[hop_i].from;
            hop_to = ac.active_flight.hops[hop_i].to;
            hop_prog = kui::pro_ease(local_t);
        }
    }

    // 6. Tree cards + bounds-measured connector overlay canvas
    let tree_id = crew_tree_eid(base);
    let tree_bounds = ui.bounds_of(tree_id);
    let links_canvas = build_links_canvas(
        ui, tree_bounds, edges, card_eids, any_spot,
        has_hop, hop_from, hop_to, hop_prog, p.card,
    );

    let lead_open = ac.has_open_agent && bytes_eq(local_nodes[0].id, ac.open_agent_id);
    let lead_card = build_crew_card(
        ui, base, local_nodes[0], p.blue, false, !wide,
        lead_open, ac.custom_data, ac.card_glows, elapsed_ms, p, rm,
    );
    var lead_wrap = kui_ui::div(ui).child(lead_card);
    if wide {
        lead_wrap = lead_wrap.mr(28.0);
    } else {
        lead_wrap = lead_wrap.w_full();
    }

    var tree_div = kui_ui::div(ui)
        .id_u64(tree_id)
        .role(kgpui::Role.Tree)
        .aria_label(proj_title)
        .w_full()
        .relative()
        .flex_col();
    if wide {
        tree_div = tree_div.items_center();
    }
    tree_div = tree_div.child(links_canvas).child(lead_wrap);

    if l1_indices.len > 0 {
        let l1_section = build_l1_section(
            ui, base, local_nodes, l1_indices, wide,
            ac.open_agent_id, ac.has_open_agent, ac.custom_data,
            ac.card_glows, elapsed_ms, p, rm,
        );
        tree_div = tree_div.child(l1_section);
    }

    let proj_vtx_key = kui_ui::eid_hash(active_slot.id) as i64;
    let tree_body = kui::pro_view_transition(ui, proj_vtx_eid(base), proj_vtx_key, tree_div);

    // 7. Assemble transparent root (matches Rust `w_full().p(12.)`, zero 560px box overflow!)
    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(proj_title)
        .w_full()
        .p(12.0)
        .relative()
        .flex_col()
        .child(header)
        .child(tree_body);

    // 8. Project switcher dropdown popover with bidirectional spring presence (0.20s / 0.15s)
    if ac.projects.len > 1 {
        let pop_amt = kui::pro_phase(ui, proj_menu_phase_eid(base), ac.project_menu_open, 0.20, 0.15);
        if ac.project_menu_open || pop_amt > 0.003 {
            let menu_el = build_proj_menu_items(
                ui, base, ac.projects, ac.nodes, pidx, ac.custom_data, container_w, p, rm,
            );
            root = root.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(40.0 + 5.0 * (1.0 - pop_amt))
                    .left(12.0)
                    .overlay()
                    .opacity(pop_amt)
                    .child(menu_el)
            );
        }
    }

    // 9. Steering modal with real persistent Editor
    if ac.has_open_agent {
        let open_local = find_node_by_id(local_nodes, ac.open_agent_id);
        if open_local >= 0 {
            let col = if open_local < node_colors.len { node_colors[open_local] } else { p.blue };
            let modal = build_steering_modal(
                ui, base, local_nodes[open_local], col, ac.custom_data,
                ac.inspector_details_open, ac.steer_editor, elapsed_ms, container_w, p, rm,
            );
            root = root.child(modal);
        }
    }

    // 10. Floating timed toast banner
    if ac.has_toast && ac.toast_msg.len > 0 && ac.toast_timer.started >= 0.0 {
        let toast_age = max(0.0, (kui_ui::now_secs() - ac.toast_timer.started - ac.toast_timer.paused) as f32);
        if toast_age >= 2.60 {
            ac.has_toast = false;
        } else {
            root = root.child(kui::pro_timed_toast(ui, toast_eid(base), ac.toast_timer, ac.toast_msg).overlay());
        }
    }

    // 11. Screen-reader live status region
    root = root.child(
        kui_ui::div(ui)
            .id_u64(sr_live_eid(base))
            .role(kgpui::Role.Status)
            .aria_label(ac.sr_status)
            .absolute()
            .size(0.0)
    );

    root
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo + per-slot unique Editor ID) ---

var previews: AgentCrew[16] = [AgentCrew {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-crew"); }
    buf48(str("agent-crew-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let crew .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_agent_crew(crew, sid);
    }
    crew.render(ui)
}
