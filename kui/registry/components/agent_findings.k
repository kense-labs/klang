// AgentFindings — Parallel audit and verification swarm card with per-agent progress bars
// and a live sliding findings feed.
// 1:1 source-level, layout, live-ticking, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_findings.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_findings;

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
import components.pro_chrome;

const MAX_AGENTS: i64 = 12;
const MAX_FINDINGS: i64 = 24;
const MAX_STAGED: i64 = 12;
const MAX_EVENTS: i64 = 16;

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";
let CRIT_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"></rect><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"></rect><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"></rect><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"></rect>";
let WARN_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"></rect><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"></rect><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"></rect><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"></rect>";
let NOTE_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"></rect><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"></rect><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"></rect><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"></rect>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_findings:slot0",  "demo:agent_findings:slot1",
    "demo:agent_findings:slot2",  "demo:agent_findings:slot3",
    "demo:agent_findings:slot4",  "demo:agent_findings:slot5",
    "demo:agent_findings:slot6",  "demo:agent_findings:slot7",
    "demo:agent_findings:slot8",  "demo:agent_findings:slot9",
    "demo:agent_findings:slot10", "demo:agent_findings:slot11",
    "demo:agent_findings:slot12", "demo:agent_findings:slot13",
    "demo:agent_findings:slot14", "demo:agent_findings:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card-shell") }
fn loading_skel_eid(base: u64) -> u64 { eid_key(base, "loading-skel") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "empty-state") }
fn start_swarm_eid(base: u64) -> u64 { eid_key(base, "start-swarm") }
fn tot_crit_eid(base: u64) -> u64 { eid_key(base, "tot-crit") }
fn tot_warn_eid(base: u64) -> u64 { eid_key(base, "tot-warn") }
fn replay_btn_eid(base: u64) -> u64 { eid_key(base, "replay-btn") }
fn agents_list_eid(base: u64) -> u64 { eid_key(base, "agents-list") }
fn agent_row_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("agent-", aid)) }
fn agent_dim_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ag-dim-", aid)) }
fn agent_chk_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ag-chk-", aid)) }
fn agent_step_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ag-step-", aid)) }
fn agent_bar_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("bar-", aid)) }
fn clear_filter_chip_eid(base: u64) -> u64 { eid_key(base, "clear-filter-chip") }
fn filter_chip_pres_eid(base: u64) -> u64 { eid_key(base, "flt-chip-pres") }
fn filter_chip_lbl_eid(base: u64) -> u64 { eid_key(base, "flt-chip-lbl") }
fn step_next_btn_eid(base: u64) -> u64 { eid_key(base, "step-next-btn") }
fn next_btn_pres_eid(base: u64) -> u64 { eid_key(base, "next-btn-pres") }
fn feed_h_eid(base: u64) -> u64 { eid_key(base, "feed-h") }
fn feed_empty_eid(base: u64) -> u64 { eid_key(base, "feed-empty") }
fn findings_feed_eid(base: u64) -> u64 { eid_key(base, "findings-feed") }
fn finding_row_eid(base: u64, fid: const u8[:]) -> u64 { eid_key(base, str("finding-", fid)) }
fn finding_slot_eid(base: u64, fid: const u8[:]) -> u64 { eid_key(base, str("slot-", fid)) }
fn finding_detail_phase_eid(base: u64, fid: const u8[:]) -> u64 { eid_key(base, str("fdet-phase-", fid)) }
fn finding_detail_box_eid(base: u64, fid: const u8[:]) -> u64 { eid_key(base, str("fdet-", fid)) }

// --- UTF-8 Bounded Buffer & ASCII String Helpers ---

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

fn ascii_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

fn trim_ascii(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn ascii_eq_ci(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if ascii_lower(lhs[idx]) != ascii_lower(rhs[idx]) { return false; }
        idx += 1;
    }
    true
}

fn contains_ci_local(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    var i: i64 = 0;
    while i < limit {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        i += 1;
    }
    false
}

// --- Public API Types (1:1 Rust Parity with agent_findings.rs) ---

// Severity classification of an uncovered `Finding`.
enum FindingSeverity {
    Critical,
    Warning,
    Note,
}

fn severity_svg(sev: FindingSeverity) -> const u8[:] {
    match sev {
        Critical => CRIT_GRID_SVG,
        Warning => WARN_GRID_SVG,
        Note => NOTE_GRID_SVG,
    }
}

fn severity_color(sev: FindingSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        Critical => p.red_ink,
        Warning => p.amber_ink,
        Note => p.accent_info,
    }
}

fn severity_label(ui: const kui_ui::Ui&, sev: FindingSeverity) -> const u8[:] {
    match sev {
        Critical => kui::tr(ui, "Critical", "严重"),
        Warning => kui::tr(ui, "Warning", "警告"),
        Note => kui::tr(ui, "Note", "提示"),
    }
}

// Execution state of a `FindingAgent`.
enum FindingAgentStatus {
    Running,
    Done,
    Failed,
}

// One auditing or verification agent row in `AgentFindings`.
struct FindingAgent {
    id: u8[..48] = [],
    name: u8[..64] = [],
    has_name_zh: bool = false,
    name_zh: u8[..64] = [],
    has_brand: bool = false,
    brand: u8[..32] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    step: u8[..96] = [],
    has_step_zh: bool = false,
    step_zh: u8[..96] = [],
    done: i64 = 0,
    total: i64 = 1,
    has_status: bool = false,
    status: FindingAgentStatus = FindingAgentStatus.Running,
}

// Create a `FindingAgent` with `id`, `name`, `done`, and `total`.
fn agent_new(id: const u8[:], name: const u8[:], done: i64, total: i64) -> FindingAgent {
    FindingAgent {
        id: buf48(id),
        name: buf64(name),
        has_name_zh: false,
        name_zh: [],
        has_brand: false,
        brand: [],
        has_color: false,
        color: kgpui::Hsla { .. },
        step: [],
        has_step_zh: false,
        step_zh: [],
        done: max(0, done),
        total: max(1, total),
        has_status: false,
        status: FindingAgentStatus.Running,
    }
}

fn with_name_zh(ag: FindingAgent, name_zh: const u8[:]) -> FindingAgent {
    var out = ag;
    out.has_name_zh = name_zh.len > 0;
    out.name_zh = buf64(name_zh);
    out
}

fn with_brand(ag: FindingAgent, brand: const u8[:]) -> FindingAgent {
    var out = ag;
    out.has_brand = brand.len > 0;
    out.brand = buf32(brand);
    out
}

fn with_color(ag: FindingAgent, color: kgpui::Hsla) -> FindingAgent {
    var out = ag;
    out.has_color = true;
    out.color = color;
    out
}

fn with_step(ag: FindingAgent, step: const u8[:], step_zh: const u8[:] = "") -> FindingAgent {
    var out = ag;
    out.step = buf96(step);
    out.has_step_zh = step_zh.len > 0;
    out.step_zh = buf96(step_zh);
    out
}

fn with_status(ag: FindingAgent, st_val: FindingAgentStatus) -> FindingAgent {
    var out = ag;
    out.has_status = true;
    out.status = st_val;
    out
}

// Resolve effective execution status (`Running` until `done >= total` unless explicitly overridden).
fn resolved_status(ag: const FindingAgent&) -> FindingAgentStatus {
    if ag.has_status { return ag.status; }
    if ag.done >= ag.total { return FindingAgentStatus.Done; }
    FindingAgentStatus.Running
}

fn display_name(ag: const FindingAgent&, ui: const kui_ui::Ui&) -> const u8[:] {
    if ag.has_name_zh { return kui::tr(ui, ag.name, ag.name_zh); }
    ag.name
}

fn display_step(ag: const FindingAgent&, ui: const kui_ui::Ui&) -> const u8[:] {
    if ag.has_step_zh { return kui::tr(ui, ag.step, ag.step_zh); }
    ag.step
}

// One discovered issue or observation surfaced in the bottom feed of `AgentFindings`.
struct Finding {
    id: u8[..48] = [],
    agent_id: u8[..48] = [],
    title: u8[..96] = [],
    has_title_zh: bool = false,
    title_zh: u8[..96] = [],
    severity: FindingSeverity = FindingSeverity.Note,
    has_location: bool = false,
    location: u8[..48] = [],
    age_secs: i64 = 0,
    has_detail: bool = false,
    detail: u8[..192] = [],
    has_detail_zh: bool = false,
    detail_zh: u8[..192] = [],
}

// Create a `Finding` reported by `agent_id`.
fn finding_new(
    id: const u8[:],
    agent_id: const u8[:],
    severity: FindingSeverity,
    title: const u8[:],
) -> Finding {
    Finding {
        id: buf48(id),
        agent_id: buf48(agent_id),
        title: buf96(title),
        has_title_zh: false,
        title_zh: [],
        severity: severity,
        has_location: false,
        location: [],
        age_secs: 0,
        has_detail: false,
        detail: [],
        has_detail_zh: false,
        detail_zh: [],
    }
}

fn with_title_zh(item: Finding, title_zh: const u8[:]) -> Finding {
    var out = item;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf96(title_zh);
    out
}

fn with_location(item: Finding, location: const u8[:]) -> Finding {
    var out = item;
    out.has_location = location.len > 0;
    out.location = buf48(location);
    out
}

fn with_age_secs(item: Finding, age_secs: i64) -> Finding {
    var out = item;
    out.age_secs = max(0, age_secs);
    out
}

fn with_detail(item: Finding, detail: const u8[:], detail_zh: const u8[:] = "") -> Finding {
    var out = item;
    out.has_detail = detail.len > 0;
    out.detail = buf192(detail);
    out.has_detail_zh = detail_zh.len > 0;
    out.detail_zh = buf192(detail_zh);
    out
}

fn display_title(item: const Finding&, ui: const kui_ui::Ui&) -> const u8[:] {
    if item.has_title_zh { return kui::tr(ui, item.title, item.title_zh); }
    item.title
}

fn display_detail(item: const Finding&, ui: const kui_ui::Ui&) -> const u8[:], bool {
    if !item.has_detail { return "", false; }
    if item.has_detail_zh { return kui::tr(ui, item.detail, item.detail_zh), true; }
    return item.detail, true;
}

// Staged finding scheduled to appear at `at_tick`.
struct StagedFinding {
    at_tick: i64 = 0,
    finding: Finding = Finding {},
}

// Typed events emitted by `AgentFindings` (1:1 Rust parity).
enum AgentFindingsEvent {
    OpenFinding { finding: Finding },
    FilterAgent { has_agent: bool, agent_id: u8[..48] },
    FindingDiscovered { finding: Finding },
    ResetRun,
}

// Format relative elapsed seconds into compact feed timestamps (`"now"`, `"43s"`, `"2m"`, `"1h"`).
fn format_relative_age(secs: i64, zh: bool) -> u8[..24] {
    var out: u8[..24] = [];
    let safe = max(0, secs);
    if safe < 4 {
        out.append(if zh { "刚刚" } else { "now" });
    } else if safe < 60 {
        out.append(str(safe, "s"));
    } else if safe < 3600 {
        out.append(str(safe / 60, "m"));
    } else {
        out.append(str(safe / 3600, "h"));
    }
    out
}

// --- Brand / Avatar Seed Helpers (1:1 Rust Parity) ---

fn finding_brand_is_model(brand: const u8[:]) -> bool {
    let trimmed = trim_ascii(brand);
    ascii_eq_ci(trimmed, "claude")
        || ascii_eq_ci(trimmed, "anthropic")
        || ascii_eq_ci(trimmed, "openai")
        || ascii_eq_ci(trimmed, "gpt")
        || ascii_eq_ci(trimmed, "codex")
        || ascii_eq_ci(trimmed, "gemini")
        || ascii_eq_ci(trimmed, "deepseek")
        || ascii_eq_ci(trimmed, "mistral")
        || ascii_eq_ci(trimmed, "qwen")
        || ascii_eq_ci(trimmed, "meta")
        || ascii_eq_ci(trimmed, "llama")
        || ascii_eq_ci(trimmed, "xai")
        || ascii_eq_ci(trimmed, "grok")
}

fn finding_avatar_seed(ag: FindingAgent) -> const u8[:] {
    let combined = str(ag.id, " ", ag.name);
    if contains_ci_local(combined, "claude")
        || contains_ci_local(combined, "opus")
        || contains_ci_local(combined, "sonnet")
        || contains_ci_local(combined, "gas")
        || contains_ci_local(combined, "review")
    {
        return "claude";
    }
    if contains_ci_local(combined, "gpt")
        || contains_ci_local(combined, "openai")
        || contains_ci_local(combined, "fuzz")
        || contains_ci_local(combined, "test")
        || contains_ci_local(combined, "lint")
    {
        return "gpt";
    }
    if contains_ci_local(combined, "gemini")
        || contains_ci_local(combined, "prov")
        || contains_ci_local(combined, "formal")
        || contains_ci_local(combined, "invar")
    {
        return "gemini";
    }
    if contains_ci_local(combined, "deepseek") { return "deepseek"; }
    if contains_ci_local(combined, "mistral") { return "mistral"; }
    if contains_ci_local(combined, "qwen") { return "qwen"; }
    "claude"
}

// --- Default 4-Agent Smart-Contract Security Audit Data (1:1 Rust Parity) ---

fn default_agents() -> FindingAgent[..12] {
    var out: FindingAgent[..12] = [];
    out.push(
        agent_new("auditor", "Auditor", 6, 24)
            .with_name_zh("合约审计器")
            .with_brand("claude")
            .with_color(kui_ui::rgb(0xd97757))
            .with_step("Tracing calls in Vault.withdraw", "追踪 Vault.withdraw 外部调用链"),
    );
    out.push(
        agent_new("fuzzer", "Fuzzer", 5, 18)
            .with_name_zh("模糊测试器")
            .with_brand("openai")
            .with_color(kui_ui::rgb(0x0190fe))
            .with_step("Fuzzing transfer with 10k inputs", "注入 10,000 组边界输入测试 transfer"),
    );
    out.push(
        agent_new("prover", "Prover", 4, 12)
            .with_name_zh("形式化证明器")
            .with_brand("gemini")
            .with_color(kui_ui::rgb(0xa651f0))
            .with_step("Proving totalSupply invariant", "形式化验证 totalSupply 守恒不变量"),
    );
    out.push(
        agent_new("gas", "Gas review", 3, 10)
            .with_name_zh("Gas 审查器")
            .with_brand("claude")
            .with_color(kui_ui::rgb(0x13b3a0))
            .with_step("Profiling storage reads", "分析循环中的存储槽读取开销"),
    );
    out
}

fn default_initial_findings() -> Finding[..24] {
    var out: Finding[..24] = [];
    out.push(
        finding_new("f-reentrancy", "auditor", FindingSeverity.Critical, "Reentrancy in withdraw()")
            .with_title_zh("withdraw() 存在外部回调重入风险")
            .with_location("Vault.sol:142")
            .with_age_secs(0)
            .with_detail(
                "External ETH transfer executes before balances[msg.sender] is zeroed; apply checks-effects-interactions or nonReentrant.",
                "外部转账发生在扣减 balances[msg.sender] 之前，请调整状态写入顺序或增加重入锁。",
            ),
    );
    out.push(
        finding_new("f-immutable", "gas", FindingSeverity.Note, "Constant could be immutable")
            .with_title_zh("构造期常量可声明为 immutable")
            .with_location("Pool.sol:12")
            .with_age_secs(43)
            .with_detail(
                "feeRecipient is assigned once in the constructor and read on every swap, saving ~2,100 gas per call as immutable.",
                "feeRecipient 仅在构造函数中赋值，改为 immutable 后每次交易可节省约 2,100 Gas。",
            ),
    );
    out
}

fn default_staged_findings() -> StagedFinding[..12] {
    var out: StagedFinding[..12] = [];
    out.push(StagedFinding {
        at_tick: 2,
        finding: finding_new("f-unchecked", "fuzzer", FindingSeverity.Warning, "Unchecked return on external transfer")
            .with_title_zh("未检查非标代币 transfer 返回值")
            .with_location("Router.sol:88")
            .with_age_secs(0)
            .with_detail(
                "Non-standard ERC-20 tokens return false instead of reverting; wrap transfers with SafeERC20.",
                "部分非标准代币在失败时返回 false 而非回滚，建议通过安全封装检查返回值。",
            ),
    });
    out.push(StagedFinding {
        at_tick: 4,
        finding: finding_new("f-rounding", "prover", FindingSeverity.Warning, "Share rounding favors first depositor")
            .with_title_zh("份额向下取整存在首笔存款通胀边界")
            .with_location("Vault.sol:97")
            .with_age_secs(0)
            .with_detail(
                "Counterexample found when totalAssets == 1 and donation inflates share price; mint virtual dead shares.",
                "当 totalAssets 极小时外部捐赠会放大单份净值，建议引入虚拟锚定份额抵御通胀攻击。",
            ),
    });
    out.push(StagedFinding {
        at_tick: 6,
        finding: finding_new("f-sload", "gas", FindingSeverity.Note, "Redundant SLOAD inside reward loop")
            .with_title_zh("奖励结算循环内重复读取存储变量")
            .with_location("Staking.sol:204")
            .with_age_secs(0)
            .with_detail(
                "Cache rewardRate in a stack local before iterating over pool checkpoints.",
                "在遍历检查点前将 rewardRate 缓存到局部变量即可消除重复 SLOAD。",
            ),
    });
    out
}

// --- Main AgentFindings State Struct ---

struct AgentFindings {
    id_buf: u8[..64] = [],
    title: u8[..96] = [],
    has_title_zh: bool = true,
    title_zh: u8[..96] = [],
    agent_items: FindingAgent[..12] = [],
    initial_agents: FindingAgent[..12] = [],
    finding_items: Finding[..24] = [],
    initial_findings: Finding[..24] = [],
    pending_findings: StagedFinding[..12] = [],
    max_rows: i64 = 4,
    has_filter_agent: bool = false,
    filter_agent_buf: u8[..48] = [],
    has_selected_finding: bool = false,
    selected_finding_buf: u8[..48] = [],
    live_swarm: bool = true,
    applied_ticks: i64 = 0,
    run_gen: i64 = 0,
    loading: bool = false,
    empty: bool = false,
    clock_ready: bool = false,
    started_at: f64 = 0.0,
    event_log: AgentFindingsEvent[..16] = [],
}

fn id_str(af: const AgentFindings&) -> const u8[:] {
    if af.id_buf.len > 0 { return af.id_buf; }
    "agent-findings"
}

fn push_event(af: AgentFindings&, ev: AgentFindingsEvent) {
    if af.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < af.event_log.len {
            af.event_log[idx] = af.event_log[idx + 1];
            idx += 1;
        }
        af.event_log.resize(MAX_EVENTS - 1);
    }
    af.event_log.push(ev);
}

fn insert_finding_front(list: Finding[..24]&, item: Finding) {
    var keep = list.len;
    if keep >= MAX_FINDINGS {
        keep = MAX_FINDINGS - 1;
        list.resize(keep);
    }
    list.push(item);
    var idx = keep;
    while idx > 0 {
        list[idx] = list[idx - 1];
        idx -= 1;
    }
    list[0] = item;
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

// Create an `AgentFindings` swarm card preloaded with a 4-agent smart-contract security audit.
fn new(id: const u8[:] = "agent-findings") -> AgentFindings {
    let clean_id = if id.len > 0 { id } else { "agent-findings" };
    let init_agents = default_agents();
    let init_findings = default_initial_findings();
    AgentFindings {
        id_buf: buf64(clean_id),
        title: buf96("Verification"),
        has_title_zh: true,
        title_zh: buf96("并行安全核验"),
        agent_items: init_agents,
        initial_agents: init_agents,
        finding_items: init_findings,
        initial_findings: init_findings,
        pending_findings: default_staged_findings(),
        max_rows: 4,
        has_filter_agent: false,
        filter_agent_buf: [],
        has_selected_finding: false,
        selected_finding_buf: [],
        live_swarm: true,
        applied_ticks: 0,
        run_gen: 0,
        loading: false,
        empty: false,
        clock_ready: true,
        started_at: kui_ui::now_secs(),
        event_log: [],
    }
}

// Set the card header heading (`"Verification"` by default) and clear default Chinese override.
fn with_title(af: AgentFindings, title: const u8[:]) -> AgentFindings {
    var out = af;
    out.title = buf96(title);
    out.has_title_zh = false;
    out.title_zh = [];
    out
}

// Set localized Chinese header heading.
fn with_title_zh(af: AgentFindings, title_zh: const u8[:]) -> AgentFindings {
    var out = af;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf96(title_zh);
    out
}

// Supply custom auditing agents, disabling automatic default swarm staging.
fn with_agents(af: AgentFindings, agents_in: const FindingAgent[:]) -> AgentFindings {
    var out = af;
    out.agent_items.resize(0);
    out.initial_agents.resize(0);
    var idx: i64 = 0;
    while idx < agents_in.len && out.agent_items.len < MAX_AGENTS {
        var copy_ag = agents_in[idx];
        copy_ag.total = max(1, copy_ag.total);
        copy_ag.done = max(0, copy_ag.done);
        out.agent_items.push(copy_ag);
        out.initial_agents.push(copy_ag);
        idx += 1;
    }
    out.live_swarm = false;
    out
}

// Supply findings (ordered newest-first), disabling automatic staged discoveries.
fn with_findings(af: AgentFindings, findings_in: const Finding[:]) -> AgentFindings {
    var out = af;
    out.finding_items.resize(0);
    out.initial_findings.resize(0);
    var idx: i64 = 0;
    while idx < findings_in.len && out.finding_items.len < MAX_FINDINGS {
        out.finding_items.push(findings_in[idx]);
        out.initial_findings.push(findings_in[idx]);
        idx += 1;
    }
    out.pending_findings.resize(0);
    out
}

// Set maximum visible finding rows in the bottom feed (`4` by default, clamped to `1..=10`).
fn with_rows(af: AgentFindings, rows: i64) -> AgentFindings {
    var out = af;
    out.max_rows = max(1, min(10, rows));
    out
}

// Pre-filter the findings feed to a single agent id (empty string clears filter).
fn with_filter_agent(af: AgentFindings, agent_id: const u8[:]) -> AgentFindings {
    var out = af;
    out.has_filter_agent = agent_id.len > 0;
    out.filter_agent_buf = buf48(agent_id);
    out
}

// Enable or disable live swarm progression and automatic finding discovery.
fn with_live_swarm(af: AgentFindings, live: bool) -> AgentFindings {
    var out = af;
    out.live_swarm = live;
    out
}

// Show skeleton placeholder state.
fn with_loading(af: AgentFindings, loading: bool) -> AgentFindings {
    var out = af;
    out.loading = loading;
    out
}

// Show empty state when no verification agents are configured.
fn with_empty(af: AgentFindings, empty: bool) -> AgentFindings {
    var out = af;
    out.empty = empty;
    out
}

// --- Public Queries & Mutations (1:1 Rust Parity) ---

fn agents(af: const AgentFindings&) -> const FindingAgent[:] {
    af.agent_items
}

fn findings(af: const AgentFindings&) -> const Finding[:] {
    af.finding_items
}

// Return `(agent_id, has_filter)` matching Rust `Option<&str>`.
fn filter_agent(af: const AgentFindings&) -> const u8[:], bool {
    if af.has_filter_agent { return af.filter_agent_buf, true; }
    return "", false;
}

// Return `(finding_id, has_selected)`.
fn selected_finding(af: const AgentFindings&) -> const u8[:], bool {
    if af.has_selected_finding { return af.selected_finding_buf, true; }
    return "", false;
}

fn events(af: const AgentFindings&) -> const AgentFindingsEvent[:] {
    af.event_log
}

fn clear_events(af: AgentFindings&) {
    af.event_log.resize(0);
}

// Toggle filtering the bottom feed by `agent_id`.
fn toggle_filter(af: AgentFindings&, agent_id: const u8[:]) {
    if af.has_filter_agent && bytes_eq(af.filter_agent_buf, agent_id) {
        af.has_filter_agent = false;
        af.filter_agent_buf.resize(0);
    } else if agent_id.len > 0 {
        af.has_filter_agent = true;
        af.filter_agent_buf = buf48(agent_id);
    } else {
        af.has_filter_agent = false;
        af.filter_agent_buf.resize(0);
    }
    push_event(af, AgentFindingsEvent.FilterAgent {
        has_agent: af.has_filter_agent,
        agent_id: af.filter_agent_buf,
    });
}

// Clear active agent filter and emit `FilterAgent { has_agent: false }`.
fn clear_filter(af: AgentFindings&) {
    af.has_filter_agent = false;
    af.filter_agent_buf.resize(0);
    push_event(af, AgentFindingsEvent.FilterAgent {
        has_agent: false,
        agent_id: [],
    });
}

// Toggle the expanded finding detail by stable `finding.id` and emit `OpenFinding`.
fn toggle_finding(af: AgentFindings&, finding_id: const u8[:]) {
    var found_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < af.finding_items.len {
        if bytes_eq(af.finding_items[idx].id, finding_id) {
            found_idx = idx;
            break;
        }
        idx += 1;
    }
    if found_idx < 0 { return; }
    let clicked = af.finding_items[found_idx];
    if af.has_selected_finding && bytes_eq(af.selected_finding_buf, finding_id) {
        af.has_selected_finding = false;
        af.selected_finding_buf.resize(0);
    } else {
        af.has_selected_finding = true;
        af.selected_finding_buf = buf48(finding_id);
    }
    push_event(af, AgentFindingsEvent.OpenFinding { finding: clicked });
}

// Push a newly uncovered `Finding` to the top of the feed (incrementing existing ages by 8s).
fn push_finding(af: AgentFindings&, finding: Finding) {
    var idx: i64 = 0;
    while idx < af.finding_items.len {
        af.finding_items[idx].age_secs += 8;
        idx += 1;
    }
    insert_finding_front(af.finding_items, finding);
    push_event(af, AgentFindingsEvent.FindingDiscovered { finding: finding });
}

// Advance one swarm verification tick, incrementing running checks and surfacing staged findings.
fn step_swarm(af: AgentFindings&) -> bool {
    var changed = false;
    af.applied_ticks += 1;
    let increments: i64[4] = [2, 2, 1, 1];
    var ai: i64 = 0;
    while ai < af.agent_items.len {
        let st_val = af.agent_items[ai].resolved_status();
        if st_val == FindingAgentStatus.Running && af.agent_items[ai].done < af.agent_items[ai].total {
            let inc = increments[ai % 4];
            af.agent_items[ai].done = min(af.agent_items[ai].total, af.agent_items[ai].done + inc);
            changed = true;
        }
        ai += 1;
    }

    let tick = af.applied_ticks;
    var ready: Finding[..12] = [];
    var remain: StagedFinding[..12] = [];
    var pi: i64 = 0;
    while pi < af.pending_findings.len {
        let staged = af.pending_findings[pi];
        if staged.at_tick <= tick {
            ready.push(staged.finding);
        } else {
            remain.push(staged);
        }
        pi += 1;
    }
    af.pending_findings = remain;

    var ri: i64 = 0;
    while ri < ready.len {
        var fi: i64 = 0;
        while fi < af.finding_items.len {
            af.finding_items[fi].age_secs += 9;
            fi += 1;
        }
        let discovered = ready[ri];
        insert_finding_front(af.finding_items, discovered);
        push_event(af, AgentFindingsEvent.FindingDiscovered { finding: discovered });
        changed = true;
        ri += 1;
    }
    changed
}

// Reset swarm checks and findings back to the initial run snapshot (preserves `filter_agent`!).
fn reset_run(af: AgentFindings&) {
    af.agent_items = af.initial_agents;
    af.finding_items = af.initial_findings;
    af.pending_findings = default_staged_findings();
    af.applied_ticks = 0;
    af.run_gen += 1;
    af.has_selected_finding = false;
    af.selected_finding_buf.resize(0);
    af.clock_ready = true;
    af.started_at = kui_ui::now_secs();
    push_event(af, AgentFindingsEvent.ResetRun);
}

// --- Shared Visual, Shadow & Motion Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    full_width: bool,
    has_expanded: bool,
    is_expanded: bool,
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

    var face = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .rounded(radius)
        .bg(bg_c);
    if bdr_c.a > 0.001 {
        face = face.border_1().border_color(bdr_c);
    }

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);
    if full_width {
        inner = inner.w_full();
    }

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .rounded(radius)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(face)
        .child(inner);
    if full_width {
        btn = btn.w_full();
    } else {
        btn = btn.flex_none();
    }
    if has_expanded {
        btn = btn.expanded(is_expanded);
    }
    btn
}

fn build_replay_icon_btn(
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
    let icon_px: f32 = 13.0 * (1.0 - (if rm { 0.0 } else { 0.10 * prs }));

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
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, icon_px, fg_c))
}

// Real `SlidingFindingRow`: vertical `-10px -> 0px` slide + `0.22 -> 1.0` fade over `0.34s`
// on first mount of each finding slot (instant `t = 1.0` under reduced motion).
fn sliding_finding_row(
    ui: kui_ui::Ui&,
    slot_eid: u64,
    run_gen: i64,
    content: kui_ui::El,
    rm: bool,
) -> kui_ui::El {
    let slide_id = eid_key(slot_eid, str("fslide-", run_gen));
    let st .= ui.state_of(slide_id);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(if rm { 1.0 } else { 0.0 });
        st.primary_slide.duration(1.0, 0.34, rm);
    } else if rm {
        st.primary_slide.reset(1.0);
    }
    var frac: f32 = 1.0;
    if !rm {
        let sampled, moving = st.primary_slide.value(false);
        if moving { ui.request_animation_frame(); }
        frac = kui_ui::clamp01(sampled);
    }
    let dy = -10.0 * (1.0 - frac);
    kui_ui::div(ui)
        .id_u64(slot_eid)
        .w_full()
        .relative()
        .top(dy)
        .opacity(0.22 + 0.78 * frac)
        .flex_col()
        .child(content)
}

fn agent_found_pill(
    ui: kui_ui::Ui&,
    svg_frag: const u8[:],
    count: i64,
    active_col: kgpui::Hsla,
    zero_icon: kgpui::Hsla,
    zero_num: kgpui::Hsla,
) -> kui_ui::El {
    let is_zero = count == 0;
    let icon_c = if is_zero { zero_icon } else { active_col };
    let num_c = if is_zero { zero_num } else { active_col };
    kui_ui::div(ui)
        .min_w(22.0)
        .opacity(if is_zero { 0.34 } else { 1.0 })
        .flex_row()
        .items_center()
        .gap(4.0)
        .flex_none()
        .child(kui_ui::svg_el(ui, svg_frag, 10.0, 10.0, icon_c).flex_none())
        .child(
            kui_ui::text_el(ui, str(count))
                .text_size(12.0)
                .font_medium()
                .text_color(num_c)
                .whitespace_nowrap(),
        )
}

// --- Pure Slice Aggregation & Lookup Helpers (libtcc -O2 safe) ---

fn count_agent_stats(agents_slice: const FindingAgent[:]) -> i64, i64, bool {
    var done_sum: i64 = 0;
    var total_sum: i64 = 0;
    var any_running = false;
    var idx: i64 = 0;
    while idx < agents_slice.len {
        let ag = agents_slice[idx];
        done_sum += min(ag.done, ag.total);
        total_sum += ag.total;
        if ag.resolved_status() == FindingAgentStatus.Running {
            any_running = true;
        }
        idx += 1;
    }
    return done_sum, total_sum, any_running;
}

fn count_finding_severities(findings_slice: const Finding[:]) -> i64, i64 {
    var crit_cnt: i64 = 0;
    var warn_cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < findings_slice.len {
        if findings_slice[idx].severity == FindingSeverity.Critical { crit_cnt += 1; }
        else if findings_slice[idx].severity == FindingSeverity.Warning { warn_cnt += 1; }
        idx += 1;
    }
    return crit_cnt, warn_cnt;
}

fn count_agent_findings(findings_slice: const Finding[:], aid: const u8[:]) -> i64, i64 {
    var crit_cnt: i64 = 0;
    var warn_cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < findings_slice.len {
        if bytes_eq(findings_slice[idx].agent_id, aid) {
            if findings_slice[idx].severity == FindingSeverity.Critical { crit_cnt += 1; }
            else if findings_slice[idx].severity == FindingSeverity.Warning { warn_cnt += 1; }
        }
        idx += 1;
    }
    return crit_cnt, warn_cnt;
}

fn lookup_agent_display_name(
    agents_slice: const FindingAgent[:],
    ui: const kui_ui::Ui&,
    aid: const u8[:],
) -> u8[..64], bool {
    var idx: i64 = 0;
    while idx < agents_slice.len {
        if bytes_eq(agents_slice[idx].id, aid) {
            return buf64(agents_slice[idx].display_name(ui)), true;
        }
        idx += 1;
    }
    return buf64(aid), false;
}

fn collect_visible_findings(
    findings_slice: const Finding[:],
    has_filter: bool,
    filter_id: const u8[:],
    max_rows: i64,
) -> Finding[..24] {
    var out: Finding[..24] = [];
    var idx: i64 = 0;
    while idx < findings_slice.len && out.len < max_rows {
        let item = findings_slice[idx];
        if !has_filter || bytes_eq(item.agent_id, filter_id) {
            out.push(item);
        }
        idx += 1;
    }
    out
}

fn visible_has_open_detail(
    visible_slice: const Finding[:],
    has_selected: bool,
    selected_id: const u8[:],
) -> bool {
    if !has_selected { return false; }
    var idx: i64 = 0;
    while idx < visible_slice.len {
        if bytes_eq(visible_slice[idx].id, selected_id) { return true; }
        idx += 1;
    }
    false
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    done_checks: i64,
    total_checks: i64,
    crit_total: i64,
    warn_total: i64,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let progress_str = if zh {
        str("已完成 ", done_checks, " / ", total_checks, " 项检查")
    } else {
        str(done_checks, " of ", total_checks, " checks")
    };
    let crit_col = if crit_total > 0 { p.red_ink } else { p.faint };
    let warn_col = if warn_total > 0 { p.amber_ink } else { p.faint };

    let shown_crit, crit_dy = kui::pro_rolling_value(ui, tot_crit_eid(base), crit_total);
    let shown_crit_i = max(0, floor(shown_crit + 0.5) as i64);
    let shown_warn, warn_dy = kui::pro_rolling_value(ui, tot_warn_eid(base), warn_total);
    let shown_warn_i = max(0, floor(shown_warn + 0.5) as i64);

    let crit_group = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(crit_col).flex_none())
        .child(
            kui_ui::div(ui)
                .relative()
                .top(crit_dy)
                .flex_none()
                .child(
                    kui_ui::text_el(ui, str(shown_crit_i))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(crit_col)
                        .whitespace_nowrap(),
                ),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "critical", "严重"))
                .text_size(12.0)
                .text_color(crit_col)
                .whitespace_nowrap(),
        );

    let warn_group = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(warn_col).flex_none())
        .child(
            kui_ui::div(ui)
                .relative()
                .top(warn_dy)
                .flex_none()
                .child(
                    kui_ui::text_el(ui, str(shown_warn_i))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(warn_col)
                        .whitespace_nowrap(),
                ),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "warnings", "警告"))
                .text_size(12.0)
                .text_color(warn_col)
                .whitespace_nowrap(),
        );

    let replay_btn = build_replay_icon_btn(
        ui,
        replay_btn_eid(base),
        kui::tr(ui, "Replay verification swarm", "重放并行核验"),
        p,
        rm,
    );

    kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(13.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui_ui::svg_el(ui, SPARK_SVG, 14.0, 14.0, p.accent_info).flex_none())
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap()
                .flex_none(),
        )
        .child(
            kui_ui::text_el(ui, progress_str)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(12.0)
                .text_color(p.muted),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(crit_group)
                .child(warn_group)
                .child(replay_btn),
        )
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    elapsed_secs: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let raw = elapsed_secs * 0.9;
    let phase: f32 = if rm { 0.0 } else { raw - floor(raw) };

    let skel = kui_ui::div(ui)
        .id_u64(loading_skel_eid(base))
        .w_full()
        .p(16.0)
        .flex_col()
        .gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 560.0, 38.0, 8.0, phase).w_full().max_w(560.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 560.0, 38.0, 8.0, phase + 0.15).w_full().max_w(560.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 560.0, 38.0, 8.0, phase + 0.30).w_full().max_w(560.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 480.0, 32.0, 8.0, phase + 0.45).w_full().max_w(480.0));

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(640.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(skel);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading verification swarm", "正在加载并行安全核验"))
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let title_txt = kui::tr(ui, "No active verification agents", "暂无运行中的核验智能体");
    let caption_txt = kui::tr(
        ui,
        "Start an audit swarm to stream checks and severity-ranked findings.",
        "启动并行核验集群即可实时追踪检查进度与分级问题流。",
    );
    let cta_lbl = kui::tr(ui, "Start verification", "启动并行核验");
    let cta_btn = build_tactile(
        ui,
        start_swarm_eid(base),
        cta_lbl,
        7.0,
        p.card,
        p.chip_hover,
        p.line_strong,
        p.line_strong,
        false,
        false,
        false,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .px_pad(9.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, cta_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            ),
        p,
        rm,
    );

    let empty_inner = kui_ui::div(ui)
        .id_u64(empty_state_eid(base))
        .w_full()
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .flex_none()
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Shield, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, title_txt)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::text_el(ui, caption_txt)
                .w_full()
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn));

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(640.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(empty_inner);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_agents_list(
    ui: kui_ui::Ui&,
    base: u64,
    agents_slice: const FindingAgent[:],
    findings_slice: const Finding[:],
    has_filter: bool,
    filter_id: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(agents_list_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Agents", "核验智能体列表"))
        .w_full()
        .px_pad(6.0)
        .pt(6.0)
        .pb(2.0)
        .flex_col()
        .gap(2.0);

    var idx: i64 = 0;
    while idx < agents_slice.len {
        let ag = agents_slice[idx];
        let status = ag.resolved_status();
        let is_running = status == FindingAgentStatus.Running;
        let is_done = status == FindingAgentStatus.Done;
        let selected = has_filter && bytes_eq(filter_id, ag.id);
        let dimmed = has_filter && !selected;

        let avatar_col = if ag.has_color { ag.color } else { p.accent_info };
        let avatar = if ag.has_brand {
            if finding_brand_is_model(ag.brand) {
                kui::agent_avatar(ui, ag.brand, 24.0, avatar_col, is_running)
            } else {
                kui::pro_app_tile(ui, ag.brand, 24.0)
            }
        } else {
            kui::agent_avatar(ui, finding_avatar_seed(ag), 24.0, avatar_col, is_running)
        };

        let ag_crit, ag_warn = count_agent_findings(findings_slice, ag.id);
        let ratio = kui_ui::clamp01((ag.done as f32) / max(1, ag.total));
        let fill_col = match status {
            Running => p.blue,
            Done => p.green,
            Failed => p.red,
        };

        let name_txt = ag.display_name(ui);
        let step_txt = if is_done {
            kui::tr(ui, "All checks passed", "全部检查已完成")
        } else {
            ag.display_step(ui)
        };

        let dim_alpha = kui::pro_spring_f32(
            ui,
            agent_dim_eid(base, ag.id),
            if dimmed { 0.50 } else { 1.0 },
            0.22,
        );

        let chk_eid = agent_chk_eid(base, ag.id);
        var name_row = kui_ui::div(ui)
            .w_full()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, name_txt)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink),
            );
        if is_done {
            name_row = name_row.child(kui::pro_check_draw(ui, chk_eid, true, 13.5, false, p.green));
        } else {
            // Prime check-draw phase at 0.0 while running so completion smoothly draws 0 -> 1.
            let _ = kui::pro_phase(ui, chk_eid, false, 0.25, 0.25);
        }

        let step_col = if is_done { p.green_ink } else { p.muted };
        let step_row = kui_ui::div(ui)
            .w_full()
            .min_w_0()
            .truncate()
            .child(
                kui::pro_swap_label(ui, agent_step_eid(base, ag.id), step_txt, 12.0, step_col, false)
                    .truncate(),
            );

        let bar_wrap = kui_ui::div(ui)
            .w(124.0)
            .flex_none()
            .child(kui::pro_spring_bar_keyed(
                ui,
                agent_bar_eid(base, ag.id),
                ratio,
                fill_col,
                p.chip_hover,
                6.0,
                3.0,
            ));

        let counts_el = kui_ui::div(ui)
            .w(46.0)
            .flex_none()
            .flex_row()
            .justify_end()
            .child(
                kui_ui::text_el(ui, str(ag.done, " / ", ag.total))
                    .text_size(12.0)
                    .text_color(p.muted)
                    .text_right()
                    .whitespace_nowrap(),
            );

        let pills_el = kui_ui::div(ui)
            .w(62.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(9.0)
            .child(agent_found_pill(ui, CRIT_GRID_SVG, ag_crit, p.red_ink, p.faint, p.muted))
            .child(agent_found_pill(ui, WARN_GRID_SVG, ag_warn, p.amber_ink, p.faint, p.muted));

        let row_inner = kui_ui::div(ui)
            .w_full()
            .h(48.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(avatar)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(1.5)
                    .child(name_row)
                    .child(step_row),
            )
            .child(bar_wrap)
            .child(counts_el)
            .child(pills_el);

        let row_btn = build_tactile(
            ui,
            agent_row_eid(base, ag.id),
            str(name_txt, " – ", step_txt),
            8.0,
            if selected { p.select } else { kgpui::transparent_black() },
            p.hover,
            if selected { p.line_strong } else { kgpui::transparent_black() },
            p.line_strong,
            selected,
            true,
            false,
            false,
            row_inner,
            p,
            rm,
        );

        list = list.child(kui_ui::div(ui).w_full().opacity(dim_alpha).child(row_btn));
        idx += 1;
    }
    list
}

fn build_findings_feed(
    ui: kui_ui::Ui&,
    base: u64,
    visible_slice: const Finding[:],
    agents_slice: const FindingAgent[:],
    has_selected: bool,
    selected_id: const u8[:],
    run_gen: i64,
    animated_h: f32,
    has_open_detail: bool,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(findings_feed_eid(base))
        .role(kgpui::Role.Status)
        .w_full()
        .px_pad(6.0)
        .pb(8.0)
        .flex_col();
    if !has_open_detail {
        list = list.min_h(animated_h);
    }

    var idx: i64 = 0;
    while idx < visible_slice.len {
        let item = visible_slice[idx];
        let is_open = has_selected && bytes_eq(selected_id, item.id);
        let sev_col = severity_color(item.severity, p);
        let sev_lbl = severity_label(ui, item.severity);
        let f_title = item.display_title(ui);
        let ag_name, _ = lookup_agent_display_name(agents_slice, ui, item.agent_id);
        let time_lbl = format_relative_age(item.age_secs, zh);
        let detail_txt, has_det = item.display_detail(ui);

        var meta = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, ag_name)
                    .min_w_0()
                    .truncate()
                    .text_size(12.0)
                    .text_color(p.muted),
            );
        if item.has_location {
            meta = meta
                .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint).flex_none())
                .child(
                    kui_ui::text_el(ui, item.location)
                        .min_w_0()
                        .truncate()
                        .text_size(11.5)
                        .text_color(p.muted),
                );
        }

        let row_inner = kui_ui::div(ui)
            .w_full()
            .h(40.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(kui_ui::svg_el(ui, severity_svg(item.severity), 10.0, 10.0, sev_col).flex_none())
            .child(
                kui_ui::text_el(ui, f_title)
                    .flex_shrink(1.0)
                    .min_w_0()
                    .max_w(270.0)
                    .truncate()
                    .text_size(13.0)
                    .text_color(p.ink),
            )
            .child(meta)
            .child(
                kui_ui::div(ui)
                    .w(34.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, time_lbl)
                            .text_size(12.0)
                            .text_color(p.faint)
                            .text_right()
                            .whitespace_nowrap(),
                    ),
            );

        let row_btn = build_tactile(
            ui,
            finding_row_eid(base, item.id),
            str(sev_lbl, ": ", f_title, " (", ag_name, ")"),
            8.0,
            if is_open { p.select } else { kgpui::transparent_black() },
            p.hover,
            if is_open { p.line_strong } else { kgpui::transparent_black() },
            p.line,
            is_open,
            true,
            true,
            is_open,
            row_inner,
            p,
            rm,
        );

        let det_open = is_open && has_det;
        let det_amt = kui::pro_phase(ui, finding_detail_phase_eid(base, item.id), det_open, 0.24, 0.24);

        var slot_col = kui_ui::div(ui).w_full().flex_col().child(row_btn);
        if det_open || det_amt > 0.002 {
            var det_head = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, sev_lbl)
                        .text_size(11.0)
                        .font_semibold()
                        .text_color(sev_col)
                        .whitespace_nowrap(),
                );
            if item.has_location {
                det_head = det_head.child(
                    kui_ui::text_el(ui, item.location)
                        .text_size(11.0)
                        .text_color(p.muted)
                        .truncate(),
                );
            }
            let det_box = kui_ui::div(ui)
                .w_full()
                .px_pad(11.0)
                .py_pad(8.0)
                .rounded(7.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(3.0)
                .child(det_head)
                .child(
                    kui_ui::text_el(ui, detail_txt)
                        .w_full()
                        .text_size(12.0)
                        .line_height(17.5)
                        .text_color(p.text),
                );
            let det_wrap = kui_ui::div(ui)
                .w_full()
                .px_pad(10.0)
                .pb(6.0)
                .flex_col()
                .child(det_box);
            let det_fold = kui::pro_fold(
                ui,
                finding_detail_box_eid(base, item.id),
                det_amt,
                48.0,
                det_wrap,
            );
            slot_col = slot_col.child(det_fold);
        }

        let slid = sliding_finding_row(ui, finding_slot_eid(base, item.id), run_gen, slot_col, rm);
        list = list.child(slid);
        idx += 1;
    }

    list
}

// --- Pre-Render Interaction Pass (Zero Stale Frames!) ---

fn handle_interactions(af: AgentFindings&, ui: kui_ui::Ui&, base: u64) {
    if ui.was_clicked(replay_btn_eid(base)) {
        af.reset_run();
    }

    if ui.was_clicked(start_swarm_eid(base)) {
        af.empty = false;
        if af.agent_items.len == 0 {
            let def_ag = default_agents();
            let def_fn = default_initial_findings();
            af.agent_items = def_ag;
            af.initial_agents = def_ag;
            af.finding_items = def_fn;
            af.initial_findings = def_fn;
            af.pending_findings = default_staged_findings();
            af.applied_ticks = 0;
        }
        af.clock_ready = true;
        af.started_at = kui_ui::now_secs();
    }

    if ui.was_clicked(clear_filter_chip_eid(base)) {
        af.clear_filter();
    }

    if ui.was_clicked(step_next_btn_eid(base)) {
        let _ = af.step_swarm();
    }

    // Check agent row clicks before rendering so rows 0..i-1 never render stale!
    var clicked_agent_id: u8[..48] = [];
    var has_clicked_agent = false;
    var ai: i64 = 0;
    while ai < af.agent_items.len {
        if ui.was_clicked(agent_row_eid(base, af.agent_items[ai].id)) {
            clicked_agent_id = af.agent_items[ai].id;
            has_clicked_agent = true;
            break;
        }
        ai += 1;
    }
    if has_clicked_agent {
        af.toggle_filter(clicked_agent_id);
    }

    // Check finding row clicks before rendering (stable finding.id selection!)
    var clicked_finding_id: u8[..48] = [];
    var has_clicked_finding = false;
    var fi: i64 = 0;
    while fi < af.finding_items.len {
        if ui.was_clicked(finding_row_eid(base, af.finding_items[fi].id)) {
            clicked_finding_id = af.finding_items[fi].id;
            has_clicked_finding = true;
            break;
        }
        fi += 1;
    }
    if has_clicked_finding {
        af.toggle_finding(clicked_finding_id);
    }

    // Escape cascade: first collapse expanded detail, then clear active agent filter
    if !af.loading && !af.empty && af.agent_items.len > 0 && ui.key_pressed_named("Escape") {
        if af.has_selected_finding {
            af.has_selected_finding = false;
            af.selected_finding_buf.resize(0);
        } else if af.has_filter_agent {
            af.clear_filter();
        }
    }
}

// --- Main Render Entrypoint ---

fn render(af: AgentFindings&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !af.clock_ready {
        af.clock_ready = true;
        af.started_at = kui_ui::now_secs();
    }

    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(af.id_str());
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    // 1. Pre-render interaction handling (clicks + Return/Space activation + Escape)
    handle_interactions(af, ui, base);

    // 2. Live 2.2s swarm auto-ticking (up to 14 ticks when live_swarm && !reduced && any_running)
    let elapsed_secs: f32 = if rm {
        0.0
    } else {
        max(0.0, (kui_ui::now_secs() - af.started_at) as f32)
    };

    let _, _, pre_running = count_agent_stats(af.agent_items);
    if af.live_swarm && !rm && !af.loading && !af.empty && pre_running {
        let target_ticks = min(14, floor(elapsed_secs / 2.2) as i64);
        while af.applied_ticks < target_ticks {
            if !af.step_swarm() { break; }
        }
    }

    // Recompute stats AFTER live ticks so the current frame reflects every advancement!
    let done_checks, total_checks, any_running = count_agent_stats(af.agent_items);
    if af.live_swarm && !rm && !af.loading && !af.empty && any_running {
        ui.request_animation_frame();
    }

    let crit_total, warn_total = count_finding_severities(af.finding_items);
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let title_str = if af.has_title_zh {
        kui::tr(ui, af.title, af.title_zh)
    } else if af.title.len > 0 {
        af.title
    } else {
        kui::tr(ui, "Verification", "并行安全核验")
    };

    let header = build_header(
        ui,
        base,
        title_str,
        done_checks,
        total_checks,
        crit_total,
        warn_total,
        zh,
        p,
        rm,
    );

    // 3. Loading skeleton branch
    if af.loading {
        return build_loading_view(ui, base, header, elapsed_secs, card_bg, p, rm);
    }

    // 4. Empty state branch
    if af.empty || af.agent_items.len == 0 {
        return build_empty_view(ui, base, header, card_bg, p, rm);
    }

    // 5. Upper agents list
    let agents_list = build_agents_list(
        ui,
        base,
        af.agent_items,
        af.finding_items,
        af.has_filter_agent,
        af.filter_agent_buf,
        p,
        rm,
    );

    // 6. Feed header bar (`LATEST FINDINGS` + presence filter chip + presence `Next check`)
    var active_filter_name: u8[..64] = [];
    var has_filter_chip = false;
    if af.has_filter_agent {
        let fname, found = lookup_agent_display_name(af.agent_items, ui, af.filter_agent_buf);
        if found {
            active_filter_name = fname;
            has_filter_chip = true;
            ui.write_text_state(filter_chip_lbl_eid(base), active_filter_name);
        }
    }
    let flt_amt = kui::pro_phase(ui, filter_chip_pres_eid(base), has_filter_chip, 0.18, 0.14);

    var feed_left = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "LATEST FINDINGS", "最新发现"))
                .text_size(10.5)
                .font_semibold()
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    if has_filter_chip || flt_amt > 0.003 {
        let chip_name = if has_filter_chip {
            active_filter_name
        } else {
            buf64(ui.read_text_state(filter_chip_lbl_eid(base), ""))
        };
        let clear_aria = str(kui::tr(ui, "Clear filter", "清除筛选"), " ", chip_name);
        let clear_chip = build_tactile(
            ui,
            clear_filter_chip_eid(base),
            clear_aria,
            6.0,
            p.chip,
            p.chip_hover,
            kgpui::transparent_black(),
            p.line,
            false,
            false,
            false,
            false,
            kui_ui::div(ui)
                .h(20.0)
                .pl(8.0)
                .pr(6.0)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, chip_name)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted).flex_none()),
            p,
            rm,
        );
        feed_left = feed_left.child(kui_ui::div(ui).flex_none().opacity(flt_amt).child(clear_chip));
    }

    let show_next_btn = any_running && af.pending_findings.len > 0;
    let next_amt = kui::pro_phase(ui, next_btn_pres_eid(base), show_next_btn, 0.18, 0.14);

    var feed_head = kui_ui::div(ui)
        .w_full()
        .h(40.0)
        .mt(4.0)
        .px_pad(16.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(feed_left);
    if show_next_btn || next_amt > 0.003 {
        let next_btn = build_tactile(
            ui,
            step_next_btn_eid(base),
            kui::tr(ui, "Advance check", "推进检查"),
            5.0,
            p.chip,
            p.chip_hover,
            kgpui::transparent_black(),
            p.line,
            false,
            false,
            false,
            false,
            kui_ui::div(ui)
                .h(22.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 11.5, p.accent_info).flex_none())
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Next check", "下一步"))
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        feed_head = feed_head.child(kui_ui::div(ui).flex_none().opacity(next_amt).child(next_btn));
    }

    // 7. Filtered live findings feed
    let visible = collect_visible_findings(
        af.finding_items,
        af.has_filter_agent,
        af.filter_agent_buf,
        af.max_rows,
    );

    let feed_body = if visible.len == 0 {
        kui_ui::div(ui)
            .id_u64(feed_empty_eid(base))
            .w_full()
            .h(44.0)
            .px_pad(16.0)
            .pb(8.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(ui, "No findings reported for this filter yet.", "当前筛选条件下暂未发现问题。"),
                )
                .text_size(12.0)
                .text_color(p.muted),
            )
    } else {
        let target_h: f32 = visible.len * 40.0 + 8.0;
        let animated_h = kui::pro_spring_f32(ui, feed_h_eid(base), target_h, 0.34);
        let has_open_detail = visible_has_open_detail(
            visible,
            af.has_selected_finding,
            af.selected_finding_buf,
        );
        build_findings_feed(
            ui,
            base,
            visible,
            af.agent_items,
            af.has_selected_finding,
            af.selected_finding_buf,
            af.run_gen,
            animated_h,
            has_open_detail,
            zh,
            p,
            rm,
        )
    };

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(640.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(agents_list)
        .child(feed_head)
        .child(feed_body);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: AgentFindings[16] = [AgentFindings {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-findings"); }
    buf48(str("agent-findings-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let af .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        af = new(sid);
    }
    af.render(ui)
}
