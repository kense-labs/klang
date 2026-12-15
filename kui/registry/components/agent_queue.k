// AgentQueue — Live job queue, worker pool slots, and PathBuilder backlog depth visualizer with rate-limit backpressure.
// 1:1 source-level, visual, animation, live simulation, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_queue.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_queue;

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

// --- Capacity Constants ---

const MAX_WORKERS: i64 = 8;
const MAX_JOBS: i64 = 64;
const MAX_DEPTH_SAMPLES: i64 = 48;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork & Preview Demo Keys (1:1 with agent_queue.rs) ---

let QUEUE_MARK_SVG: const u8[:] = "<path d=\"M18 18H6C4.9 18 4 17.1 4 16C4 14.9 4.9 14 6 14H18C19.1 14 20 14.9 20 16C20 17.1 19.1 18 18 18Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/><path d=\"M4 10H20M6 6H18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_queue:slot0",  "demo:agent_queue:slot1",
    "demo:agent_queue:slot2",  "demo:agent_queue:slot3",
    "demo:agent_queue:slot4",  "demo:agent_queue:slot5",
    "demo:agent_queue:slot6",  "demo:agent_queue:slot7",
    "demo:agent_queue:slot8",  "demo:agent_queue:slot9",
    "demo:agent_queue:slot10", "demo:agent_queue:slot11",
    "demo:agent_queue:slot12", "demo:agent_queue:slot13",
    "demo:agent_queue:slot14", "demo:agent_queue:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_queue.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card") }
fn status_lbl_eid(base: u64) -> u64 { eid_key(base, "q-status-lbl") }
fn rate_limit_btn_eid(base: u64) -> u64 { eid_key(base, "rate-limit-btn") }
fn rate_limit_lbl_eid(base: u64) -> u64 { eid_key(base, "rl-btn-lbl") }
fn pause_btn_eid(base: u64) -> u64 { eid_key(base, "pause-queue-btn") }
fn pause_lbl_eid(base: u64) -> u64 { eid_key(base, "pause-btn-lbl") }
fn workers_stepper_eid(base: u64) -> u64 { eid_key(base, "workers-stepper") }
fn worker_dec_eid(base: u64) -> u64 { eid_key(base, "worker-dec") }
fn worker_inc_eid(base: u64) -> u64 { eid_key(base, "worker-inc") }
fn conc_num_eid(base: u64) -> u64 { eid_key(base, "conc-num") }
fn loading_body_eid(base: u64) -> u64 { eid_key(base, "loading-body") }
fn empty_body_eid(base: u64) -> u64 { eid_key(base, "empty-body") }
fn seed_queue_btn_eid(base: u64) -> u64 { eid_key(base, "seed-queue") }
fn lane_tabs_eid(base: u64) -> u64 { eid_key(base, "lane-tabs") }
fn lane_tab_eid(base: u64, key: const u8[:]) -> u64 { eid_key(base, str("lane-tab-", key)) }
fn queue_col_eid(base: u64) -> u64 { eid_key(base, "queue-col") }
fn workers_col_eid(base: u64) -> u64 { eid_key(base, "workers-col") }
fn bins_col_eid(base: u64) -> u64 { eid_key(base, "bins-col") }
fn q_lane_alpha_eid(base: u64) -> u64 { eid_key(base, "q-lane-a") }
fn w_lane_alpha_eid(base: u64) -> u64 { eid_key(base, "w-lane-a") }
fn b_lane_alpha_eid(base: u64) -> u64 { eid_key(base, "b-lane-a") }
fn q_col_cnt_eid(base: u64) -> u64 { eid_key(base, "q-col-cnt") }
fn w_col_run_eid(base: u64) -> u64 { eid_key(base, "w-col-run") }
fn workers_util_bar_eid(base: u64) -> u64 { eid_key(base, "workers-util-bar") }
fn enqueue_high_btn_eid(base: u64) -> u64 { eid_key(base, "enqueue-high-btn") }
fn bin_done_card_eid(base: u64) -> u64 { eid_key(base, "bin-done-card") }
fn bin_failed_card_eid(base: u64) -> u64 { eid_key(base, "bin-failed-card") }
fn bin_done_chk_eid(base: u64) -> u64 { eid_key(base, "bin-done-chk") }
fn bin_done_num_eid(base: u64) -> u64 { eid_key(base, "bin-done") }
fn bin_failed_num_eid(base: u64) -> u64 { eid_key(base, "bin-failed") }
fn job_chip_eid(base: u64, job_id: const u8[:]) -> u64 { eid_key(base, str("job-", job_id)) }
fn job_prog_spring_eid(base: u64, job_id: const u8[:]) -> u64 { eid_key(base, str("jp-", job_id)) }
fn job_metric_eid(base: u64, job_id: const u8[:]) -> u64 { eid_key(base, str("jm-", job_id)) }
fn idle_slot_eid(base: u64, wid: const u8[:]) -> u64 { eid_key(base, str("idle-slot-", wid)) }
fn inspector_fold_eid(base: u64) -> u64 { eid_key(base, "job-inspector-fold") }
fn inspector_fold_phase_eid(base: u64) -> u64 { eid_key(base, "job-inspector-fold-phase") }
fn promote_job_btn_eid(base: u64) -> u64 { eid_key(base, "promote-job-btn") }
fn cancel_job_btn_eid(base: u64) -> u64 { eid_key(base, "cancel-job-btn") }
fn close_inspector_btn_eid(base: u64) -> u64 { eid_key(base, "close-inspector-btn") }
fn insp_prog_bar_eid(base: u64, job_id: const u8[:]) -> u64 { eid_key(base, str("insp-prog-", job_id)) }
fn depth_peak_num_eid(base: u64) -> u64 { eid_key(base, "depth-peak-num") }
fn depth_plot_eid(base: u64) -> u64 { eid_key(base, "depth-plot") }
fn depth_canvas_wrap_eid(base: u64) -> u64 { eid_key(base, "depth-canvas-wrap") }

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(src, 16);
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

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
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

// --- Public Enums & Data Types (1:1 Rust Parity) ---

enum QueueJobKind {
    Llm,
    Tool,
    Agent,
    Human,
}

enum QueueJobStatus {
    Queued,
    Running,
    Done,
    Failed,
}

enum QueuePriority {
    High,
    Normal,
    Low,
}

struct QueueWorker {
    id: u8[..32] = [],
    name: u8[..48] = [],
    has_provider: bool = false,
    provider: u8[..32] = [],
}

struct QueueJob {
    id: u8[..32] = [],
    name: u8[..64] = [],
    has_name_zh: bool = false,
    name_zh: u8[..64] = [],
    kind: QueueJobKind = QueueJobKind.Llm,
    status: QueueJobStatus = QueueJobStatus.Queued,
    priority: QueuePriority = QueuePriority.Normal,
    has_worker: bool = false,
    worker: u8[..32] = [],
    progress: f32 = 0.0,
    elapsed_secs: f32 = 0.4,
    attempt: i64 = 1,
    has_app: bool = false,
    app: u8[..32] = [],
    has_error: bool = false,
    error: u8[..96] = [],
}

struct DepthSample {
    depth: f32 = 0.0,
    limited: bool = false,
}

enum AgentQueueEvent {
    PausedChanged { paused: bool },
    RateLimitToggled { limited: bool },
    ConcurrencyChanged { concurrency: i64 },
    JobPromoted { job_id: u8[..32] },
    JobCancelled { job_id: u8[..32] },
    JobEnqueued { job: QueueJob },
    JobSelected { has_id: bool, job_id: u8[..32] },
}

// --- Kind Visual Helpers (1:1 with agent_queue.rs:60-94) ---

fn kind_bg(kind: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Llm => p.purple.opacity(if p.dark { 0.16 } else { 0.11 }),
        Tool => p.cyan.opacity(if p.dark { 0.14 } else { 0.10 }),
        Human => p.accent_soft,
        Agent => p.chip,
    }
}

fn kind_edge(kind: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Llm => p.purple.opacity(0.36),
        Tool => p.cyan.opacity(0.34),
        Human => p.blue.opacity(0.34),
        Agent => p.line_strong,
    }
}

fn kind_ink(kind: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Llm => p.purple,
        Tool => p.cyan,
        Human => p.accent_info,
        Agent => p.text,
    }
}

fn kind_label(ui: const kui_ui::Ui&, kind: QueueJobKind) -> const u8[:] {
    match kind {
        Llm => kui::tr(ui, "LLM call", "模型调用"),
        Tool => kui::tr(ui, "Tool call", "工具调用"),
        Agent => kui::tr(ui, "Sub-agent", "子智能体"),
        Human => kui::tr(ui, "Human check", "人工复核"),
    }
}

fn kind_fallback_icon(kind: QueueJobKind) -> kui::ProIcon {
    match kind {
        Llm => kui::ProIcon.Sparkles,
        Tool => kui::ProIcon.Database,
        Agent => kui::ProIcon.Bolt,
        Human => kui::ProIcon.User,
    }
}

// --- QueueWorker & QueueJob Constructors & Builders (1:1 Rust Parity) ---

fn worker_new(id: const u8[:], name: const u8[:]) -> QueueWorker {
    QueueWorker {
        id: buf32(id),
        name: buf48(name),
        has_provider: false,
        provider: [],
    }
}

fn with_provider(worker: QueueWorker, provider: const u8[:]) -> QueueWorker {
    var out = worker;
    out.has_provider = provider.len > 0;
    out.provider = buf32(provider);
    out
}

fn job_new(id: const u8[:], name: const u8[:], kind: QueueJobKind = QueueJobKind.Llm) -> QueueJob {
    QueueJob {
        id: buf32(id),
        name: buf64(name),
        has_name_zh: false,
        name_zh: [],
        kind: kind,
        status: QueueJobStatus.Queued,
        priority: QueuePriority.Normal,
        has_worker: false,
        worker: [],
        progress: 0.0,
        elapsed_secs: 0.4,
        attempt: 1,
        has_app: false,
        app: [],
        has_error: false,
        error: [],
    }
}

fn with_name_zh(job: QueueJob, name_zh: const u8[:]) -> QueueJob {
    var out = job;
    out.has_name_zh = name_zh.len > 0;
    out.name_zh = buf64(name_zh);
    out
}

fn with_status(job: QueueJob, status: QueueJobStatus) -> QueueJob {
    var out = job;
    out.status = status;
    out
}

fn with_priority(job: QueueJob, priority: QueuePriority) -> QueueJob {
    var out = job;
    out.priority = priority;
    out
}

fn with_running_on(job: QueueJob, worker_id: const u8[:], progress: f32) -> QueueJob {
    var out = job;
    out.status = QueueJobStatus.Running;
    out.has_worker = worker_id.len > 0;
    out.worker = buf32(worker_id);
    out.progress = kui_ui::clamp01(progress);
    out
}

fn with_elapsed_secs(job: QueueJob, secs: f32) -> QueueJob {
    var out = job;
    out.elapsed_secs = max(0.0, secs);
    out
}

fn with_attempt(job: QueueJob, attempt: i64) -> QueueJob {
    var out = job;
    out.attempt = max(1, attempt);
    out
}

fn with_app(job: QueueJob, app: const u8[:]) -> QueueJob {
    var out = job;
    out.has_app = app.len > 0;
    out.app = buf32(app);
    out
}

fn with_error(job: QueueJob, error: const u8[:]) -> QueueJob {
    var out = job;
    out.has_error = error.len > 0;
    out.error = buf96(error);
    out
}

fn display_name(job: const QueueJob&, zh: bool) -> const u8[:] {
    if zh && job.has_name_zh { return job.name_zh; }
    job.name
}

// --- Default Datasets & Sample Incoming Job Generator (1:1 with agent_queue.rs:2366-2476) ---

fn default_workers() -> QueueWorker[..8] {
    var out: QueueWorker[..8] = [];
    out.push(worker_new("w1", "Sonnet 5.5").with_provider("claude"));
    out.push(worker_new("w2", "GPT-6 Sol").with_provider("openai"));
    out.push(worker_new("w3", "Gemini 3.8 Flash").with_provider("gemini"));
    out.push(worker_new("w4", "Haiku 5").with_provider("claude"));
    out.push(worker_new("w5", "Codex Mini").with_provider("openai"));
    out.push(worker_new("w6", "Flash Lite").with_provider("gemini"));
    out
}

fn default_jobs() -> QueueJob[..64] {
    var out: QueueJob[..64] = [];
    out.push(
        job_new("j1", "Embed 240 docs · 4/5", QueueJobKind.Tool)
            .with_name_zh("向量化 240 篇文档 · 4/5")
            .with_app("notion")
            .with_running_on("w1", 0.78)
            .with_elapsed_secs(1.3),
    );
    out.push(
        job_new("j2", "Draft reply – Acme VIP", QueueJobKind.Llm)
            .with_name_zh("起草回复 – Acme VIP")
            .with_priority(QueuePriority.High)
            .with_running_on("w2", 0.42)
            .with_elapsed_secs(0.6),
    );
    out.push(
        job_new("j3", "Update roadmap page", QueueJobKind.Tool)
            .with_name_zh("同步产品路线图页面")
            .with_app("linear")
            .with_running_on("w3", 0.31)
            .with_elapsed_secs(0.4),
    );
    out.push(
        job_new("j4", "Triage release alerts", QueueJobKind.Agent)
            .with_name_zh("分流线上发布告警")
            .with_app("slack")
            .with_running_on("w4", 0.64)
            .with_elapsed_secs(1.1),
    );
    out.push(
        job_new("j5", "Open PR #500", QueueJobKind.Tool)
            .with_name_zh("创建合并请求 PR #500")
            .with_app("github")
            .with_elapsed_secs(1.6),
    );
    out.push(
        job_new("j6", "Score lead – Tailspin", QueueJobKind.Llm)
            .with_name_zh("线索评分 – Tailspin")
            .with_elapsed_secs(1.1),
    );
    out
}

fn default_depth_history() -> DepthSample[..48] {
    var out: DepthSample[..48] = [];
    let vals: f32[26] = [
        2.0, 3.0, 2.0, 4.0, 3.0, 5.0, 8.0, 11.0, 14.0, 12.0,
        9.0, 6.0, 4.0, 3.0, 2.0, 3.0, 2.0, 4.0, 6.0, 10.0,
        13.0, 9.0, 5.0, 3.0, 2.0, 2.0,
    ];
    let lims: bool[26] = [
        false, false, false, false, false, true, true, true, true, false,
        false, false, false, false, false, false, false, false, true, true,
        true, false, false, false, false, false,
    ];
    var idx: i64 = 0;
    while idx < 26 {
        out.push(DepthSample { depth: vals[idx], limited: lims[idx] });
        idx += 1;
    }
    out
}

fn sample_incoming_job(seq: i64) -> QueueJob {
    let rem = seq % 5;
    if rem == 0 {
        return job_new(str("job-", seq), str("Summarize ticket #", seq), QueueJobKind.Llm)
            .with_name_zh(str("提炼工单摘要 #", seq));
    }
    if rem == 1 {
        return job_new(str("job-", seq), str("Sync GitHub check #", seq), QueueJobKind.Tool)
            .with_name_zh(str("同步 GitHub 检查 #", seq))
            .with_app("github");
    }
    if rem == 2 {
        return job_new(str("job-", seq), str("Draft VIP follow-up #", seq), QueueJobKind.Llm)
            .with_name_zh(str("撰写 VIP 跟进邮件 #", seq))
            .with_priority(QueuePriority.High);
    }
    if rem == 3 {
        return job_new(str("job-", seq), str("Index Notion spec #", seq), QueueJobKind.Tool)
            .with_name_zh(str("索引 Notion 规范 #", seq))
            .with_app("notion");
    }
    job_new(str("job-", seq), str("Verify refund policy #", seq), QueueJobKind.Human)
        .with_name_zh(str("复核退款策略 #", seq))
}

// --- Main AgentQueue State Struct (1:1 with agent_queue.rs:281-307) ---

struct AgentQueue {
    id_buf: u8[..48] = [],
    title_buf: u8[..48] = [],
    queue_name_buf: u8[..48] = [],
    workers_catalog: QueueWorker[..8] = [],
    concurrency: i64 = 4,
    min_concurrency: i64 = 1,
    max_concurrency: i64 = 6,
    jobs: QueueJob[..64] = [],
    done_total: i64 = 131,
    failed_total: i64 = 3,
    throughput_per_min: i64 = 77,
    wait_p95_secs: i64 = 13,
    backpressure: i64 = 8,
    depth_history: DepthSample[..48] = [],
    paused: bool = false,
    rate_limit_ticks_left: i64 = 0,
    live_flow: bool = true,
    applied_ticks: i64 = 0,
    seq_counter: i64 = 502,
    lane_filter: u8[..16] = [],
    has_selected_job: bool = false,
    selected_job_buf: u8[..32] = [],
    has_last_inspected: bool = false,
    last_inspected_job: QueueJob = QueueJob {},
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    measured_w: f32 = 760.0,
    measured_plot_w: f32 = 696.0,
    event_log: AgentQueueEvent[..16] = [],
}

fn id_str(aq: const AgentQueue&) -> const u8[:] {
    if aq.id_buf.len > 0 { return aq.id_buf; }
    "ops-agent-queue"
}

fn title_str(aq: const AgentQueue&) -> const u8[:] {
    if aq.title_buf.len > 0 { return aq.title_buf; }
    "Queue"
}

fn queue_name_str(aq: const AgentQueue&) -> const u8[:] {
    if aq.queue_name_buf.len > 0 { return aq.queue_name_buf; }
    "agent-jobs"
}

fn lane_filter_str(aq: const AgentQueue&) -> const u8[:] {
    if aq.lane_filter.len > 0 { return aq.lane_filter; }
    "all"
}

fn push_event(aq: AgentQueue&, ev: AgentQueueEvent) {
    if aq.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < aq.event_log.len {
            aq.event_log[idx] = aq.event_log[idx + 1];
            idx += 1;
        }
        aq.event_log.resize(MAX_EVENTS - 1);
    }
    aq.event_log.push(ev);
}

// --- Constructors & Fluent Builders (1:1 Rust Parity) ---

fn queue_new(id: const u8[:] = "ops-agent-queue") -> AgentQueue {
    let clean_id = if id.len > 0 { id } else { "ops-agent-queue" };
    AgentQueue {
        id_buf: buf48(clean_id),
        title_buf: buf48("Queue"),
        queue_name_buf: buf48("agent-jobs"),
        workers_catalog: default_workers(),
        concurrency: 4,
        min_concurrency: 1,
        max_concurrency: 6,
        jobs: default_jobs(),
        done_total: 131,
        failed_total: 3,
        throughput_per_min: 77,
        wait_p95_secs: 13,
        backpressure: 8,
        depth_history: default_depth_history(),
        paused: false,
        rate_limit_ticks_left: 0,
        live_flow: true,
        applied_ticks: 0,
        seq_counter: 502,
        lane_filter: buf16("all"),
        has_selected_job: false,
        selected_job_buf: [],
        has_last_inspected: false,
        last_inspected_job: QueueJob {},
        loading: false,
        empty: false,
        started_at: kui_ui::now_secs(),
        measured_w: 760.0,
        measured_plot_w: 696.0,
        event_log: [],
    }
}

fn new(id: const u8[:] = "ops-agent-queue") -> AgentQueue {
    queue_new(id)
}

fn with_title(aq: AgentQueue, title: const u8[:], queue_name: const u8[:]) -> AgentQueue {
    var out = aq;
    out.title_buf = buf48(title);
    out.queue_name_buf = buf48(queue_name);
    out
}

fn with_workers(aq: AgentQueue, workers: const QueueWorker[:]) -> AgentQueue {
    var out = aq;
    let clamped_len = min(MAX_WORKERS, max(1, workers.len));
    out.workers_catalog.resize(0);
    var idx: i64 = 0;
    while idx < workers.len && idx < MAX_WORKERS {
        out.workers_catalog.push(workers[idx]);
        idx += 1;
    }
    if out.workers_catalog.len == 0 {
        out.workers_catalog.push(worker_new("w1", "Worker 1"));
    }
    out.concurrency = min(clamped_len, out.workers_catalog.len);
    out.max_concurrency = max(out.concurrency, out.max_concurrency);
    out
}

fn with_jobs(aq: AgentQueue, jobs: const QueueJob[:]) -> AgentQueue {
    var out = aq;
    out.jobs.resize(0);
    var idx: i64 = 0;
    while idx < jobs.len && idx < MAX_JOBS {
        out.jobs.push(jobs[idx]);
        idx += 1;
    }
    out.live_flow = false;
    out
}

fn with_backpressure(aq: AgentQueue, threshold: i64) -> AgentQueue {
    var out = aq;
    out.backpressure = max(1, threshold);
    out
}

fn with_totals(aq: AgentQueue, done: i64, failed: i64) -> AgentQueue {
    var out = aq;
    out.done_total = max(0, done);
    out.failed_total = max(0, failed);
    out
}

fn with_paused(aq: AgentQueue, paused: bool) -> AgentQueue {
    var out = aq;
    out.paused = paused;
    out
}

fn with_live_flow(aq: AgentQueue, live: bool) -> AgentQueue {
    var out = aq;
    out.live_flow = live;
    out
}

fn with_loading(aq: AgentQueue, loading: bool) -> AgentQueue {
    var out = aq;
    out.loading = loading;
    out
}

fn with_empty(aq: AgentQueue, empty: bool) -> AgentQueue {
    var out = aq;
    out.empty = empty;
    out
}

// --- Public Getters (1:1 Rust Parity) ---

fn concurrency(aq: const AgentQueue&) -> i64 {
    aq.concurrency
}

fn is_paused(aq: const AgentQueue&) -> bool {
    aq.paused
}

fn is_rate_limited(aq: const AgentQueue&) -> bool {
    aq.rate_limit_ticks_left > 0
}

fn jobs(aq: const AgentQueue&) -> const QueueJob[:] {
    aq.jobs
}

fn totals(aq: const AgentQueue&) -> i64, i64 {
    return aq.done_total, aq.failed_total;
}

fn events(aq: const AgentQueue&) -> const AgentQueueEvent[:] {
    aq.event_log
}

fn clear_events(aq: AgentQueue&) {
    aq.event_log.resize(0);
}

fn selected_job_id(aq: const AgentQueue&) -> const u8[:], bool {
    if aq.has_selected_job && aq.selected_job_buf.len > 0 {
        return aq.selected_job_buf, true;
    }
    return "", false;
}

fn depth_history_slice(aq: const AgentQueue&) -> const DepthSample[:] {
    aq.depth_history
}

// --- Internal Queue Scheduling & Collection Helpers (libtcc -O2 safe) ---

fn find_job_idx(list: const QueueJob[:], job_id: const u8[:]) -> i64 {
    if job_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < list.len {
        if bytes_eq(list[idx].id, job_id) { return idx; }
        idx += 1;
    }
    -1
}

fn remove_job_at(aq: AgentQueue&, pos: i64) -> QueueJob {
    let removed = aq.jobs[pos];
    var shift = pos;
    while shift + 1 < aq.jobs.len {
        aq.jobs[shift] = aq.jobs[shift + 1];
        shift += 1;
    }
    aq.jobs.resize(aq.jobs.len - 1);
    removed
}

fn insert_job_at_front(aq: AgentQueue&, job: QueueJob) {
    if aq.jobs.len >= MAX_JOBS {
        aq.jobs.resize(MAX_JOBS - 1);
    }
    let old_len = aq.jobs.len;
    aq.jobs.push(job);
    var pos = old_len;
    while pos > 0 {
        aq.jobs[pos] = aq.jobs[pos - 1];
        pos -= 1;
    }
    aq.jobs[0] = job;
}

fn worker_in_active_slice(workers: const QueueWorker[:], limit: i64, wid: const u8[:]) -> bool {
    let cap = min(limit, workers.len);
    var idx: i64 = 0;
    while idx < cap {
        if bytes_eq(workers[idx].id, wid) { return true; }
        idx += 1;
    }
    false
}

fn sort_queued_jobs(aq: AgentQueue&) {
    var running: QueueJob[..64] = [];
    var high: QueueJob[..64] = [];
    var rest: QueueJob[..64] = [];
    var idx: i64 = 0;
    while idx < aq.jobs.len {
        let cur = aq.jobs[idx];
        if cur.status != QueueJobStatus.Queued {
            if running.len < MAX_JOBS { running.push(cur); }
        } else if cur.priority == QueuePriority.High {
            if high.len < MAX_JOBS { high.push(cur); }
        } else {
            if rest.len < MAX_JOBS { rest.push(cur); }
        }
        idx += 1;
    }
    aq.jobs.resize(0);
    var ri: i64 = 0;
    while ri < running.len && aq.jobs.len < MAX_JOBS {
        aq.jobs.push(running[ri]);
        ri += 1;
    }
    var hi: i64 = 0;
    while hi < high.len && aq.jobs.len < MAX_JOBS {
        aq.jobs.push(high[hi]);
        hi += 1;
    }
    var oi: i64 = 0;
    while oi < rest.len && aq.jobs.len < MAX_JOBS {
        aq.jobs.push(rest[oi]);
        oi += 1;
    }
}

fn assign_free_workers(aq: AgentQueue&) {
    let active_n = min(aq.concurrency, aq.workers_catalog.len);
    var wi: i64 = 0;
    while wi < active_n {
        let wid = aq.workers_catalog[wi].id;
        var occupied = false;
        var ji: i64 = 0;
        while ji < aq.jobs.len {
            let j_item = aq.jobs[ji];
            if j_item.status == QueueJobStatus.Running && j_item.has_worker && bytes_eq(j_item.worker, wid) {
                occupied = true;
                break;
            }
            ji += 1;
        }
        if !occupied {
            var qi: i64 = 0;
            while qi < aq.jobs.len {
                if aq.jobs[qi].status == QueueJobStatus.Queued {
                    aq.jobs[qi].status = QueueJobStatus.Running;
                    aq.jobs[qi].has_worker = true;
                    aq.jobs[qi].worker = wid;
                    aq.jobs[qi].progress = 0.08;
                    aq.jobs[qi].elapsed_secs = 0.1;
                    break;
                }
                qi += 1;
            }
        }
        wi += 1;
    }
}

// --- Public Mutators & Live Simulation Engine (1:1 with agent_queue.rs:437-648) ---

fn set_paused(aq: AgentQueue&, paused: bool) {
    if aq.paused != paused {
        aq.paused = paused;
        push_event(aq, AgentQueueEvent.PausedChanged { paused: paused });
    }
}

fn toggle_rate_limit(aq: AgentQueue&) {
    if aq.rate_limit_ticks_left > 0 {
        aq.rate_limit_ticks_left = 0;
        push_event(aq, AgentQueueEvent.RateLimitToggled { limited: false });
    } else {
        aq.rate_limit_ticks_left = 10;
        push_event(aq, AgentQueueEvent.RateLimitToggled { limited: true });
    }
}

fn set_concurrency(aq: AgentQueue&, next: i64) {
    let cat_cap = max(1, aq.workers_catalog.len);
    let upper = min(aq.max_concurrency, cat_cap);
    let clamped = min(upper, max(aq.min_concurrency, next));
    if aq.concurrency != clamped {
        var ji: i64 = 0;
        while ji < aq.jobs.len {
            if aq.jobs[ji].status == QueueJobStatus.Running
                && aq.jobs[ji].has_worker
                && !worker_in_active_slice(aq.workers_catalog, clamped, aq.jobs[ji].worker)
            {
                aq.jobs[ji].status = QueueJobStatus.Queued;
                aq.jobs[ji].has_worker = false;
                aq.jobs[ji].worker.resize(0);
            }
            ji += 1;
        }
        aq.concurrency = clamped;
        assign_free_workers(aq);
        push_event(aq, AgentQueueEvent.ConcurrencyChanged { concurrency: clamped });
    }
}

fn enqueue_job(aq: AgentQueue&, job: QueueJob) {
    if aq.jobs.len < MAX_JOBS {
        aq.jobs.push(job);
    }
    sort_queued_jobs(aq);
    if !aq.paused && aq.rate_limit_ticks_left == 0 {
        assign_free_workers(aq);
    }
    push_event(aq, AgentQueueEvent.JobEnqueued { job: job });
}

fn promote_job(aq: AgentQueue&, job_id: const u8[:]) -> bool {
    var pos: i64 = -1;
    var idx: i64 = 0;
    while idx < aq.jobs.len {
        if bytes_eq(aq.jobs[idx].id, job_id) && aq.jobs[idx].status == QueueJobStatus.Queued {
            pos = idx;
            break;
        }
        idx += 1;
    }
    if pos < 0 { return false; }

    var job = remove_job_at(aq, pos);
    job.priority = QueuePriority.High;
    let emit_id = job.id;
    insert_job_at_front(aq, job);
    push_event(aq, AgentQueueEvent.JobPromoted { job_id: emit_id });
    true
}

fn cancel_job(aq: AgentQueue&, job_id: const u8[:]) -> bool {
    let pos = find_job_idx(aq.jobs, job_id);
    if pos < 0 { return false; }

    let removed = remove_job_at(aq, pos);
    if aq.has_selected_job && bytes_eq(aq.selected_job_buf, job_id) {
        aq.has_last_inspected = true;
        aq.last_inspected_job = removed;
        aq.has_selected_job = false;
        aq.selected_job_buf.resize(0);
    }
    if !aq.paused && aq.rate_limit_ticks_left == 0 {
        assign_free_workers(aq);
    }
    push_event(aq, AgentQueueEvent.JobCancelled { job_id: removed.id });
    true
}

fn select_job(aq: AgentQueue&, job_id: const u8[:]) {
    let idx = find_job_idx(aq.jobs, job_id);
    if idx >= 0 {
        aq.has_last_inspected = true;
        aq.last_inspected_job = aq.jobs[idx];
    }
    if aq.has_selected_job && bytes_eq(aq.selected_job_buf, job_id) {
        aq.has_selected_job = false;
        aq.selected_job_buf.resize(0);
        push_event(aq, AgentQueueEvent.JobSelected { has_id: false, job_id: [] });
    } else {
        aq.has_selected_job = true;
        aq.selected_job_buf = buf32(job_id);
        push_event(aq, AgentQueueEvent.JobSelected { has_id: true, job_id: aq.selected_job_buf });
    }
}

fn close_inspector(aq: AgentQueue&) {
    if !aq.has_selected_job { return; }
    let idx = find_job_idx(aq.jobs, aq.selected_job_buf);
    if idx >= 0 {
        aq.has_last_inspected = true;
        aq.last_inspected_job = aq.jobs[idx];
    }
    aq.has_selected_job = false;
    aq.selected_job_buf.resize(0);
    push_event(aq, AgentQueueEvent.JobSelected { has_id: false, job_id: [] });
}

fn set_lane_filter(aq: AgentQueue&, key: const u8[:]) {
    aq.lane_filter = buf16(key);
}

fn enqueue_urgent_job(aq: AgentQueue&) {
    aq.seq_counter += 1;
    let seq = aq.seq_counter;
    let urgent = job_new(str("urgent-", seq), str("VIP escalation #", seq), QueueJobKind.Llm)
        .with_name_zh(str("VIP 紧急工单 #", seq))
        .with_priority(QueuePriority.High);
    aq.enqueue_job(urgent);
}

fn step_simulation(aq: AgentQueue&) {
    aq.applied_ticks += 1;
    let tick = aq.applied_ticks;

    // Periodically trigger an automatic short rate limit at tick 14 if none was triggered manually
    if tick == 14 && aq.rate_limit_ticks_left == 0 && !aq.paused {
        aq.rate_limit_ticks_left = 7;
    }

    let limited = aq.rate_limit_ticks_left > 0;
    if limited && !aq.paused {
        aq.rate_limit_ticks_left = max(0, aq.rate_limit_ticks_left - 1);
    }

    // Increment wait time on queued jobs
    var qi: i64 = 0;
    while qi < aq.jobs.len {
        if aq.jobs[qi].status == QueueJobStatus.Queued {
            aq.jobs[qi].elapsed_secs += 0.5;
        }
        qi += 1;
    }

    if !aq.paused && !limited {
        // Advance running jobs
        var finished: i64[..64] = [];
        var ri: i64 = 0;
        while ri < aq.jobs.len {
            if aq.jobs[ri].status == QueueJobStatus.Running {
                aq.jobs[ri].elapsed_secs += 0.5;
                let delta: f32 = match aq.jobs[ri].kind {
                    Tool => 0.26,
                    Llm => 0.21,
                    Agent => 0.18,
                    Human => 0.24,
                };
                aq.jobs[ri].progress = min(1.0, aq.jobs[ri].progress + delta);
                if aq.jobs[ri].progress >= 0.999 {
                    if finished.len < MAX_JOBS { finished.push(ri); }
                }
            }
            ri += 1;
        }

        // Complete finished jobs from back to front
        var fi = finished.len - 1;
        while fi >= 0 {
            let rm_idx = finished[fi];
            let completed = remove_job_at(aq, rm_idx);
            if aq.has_selected_job && bytes_eq(aq.selected_job_buf, completed.id) {
                aq.has_last_inspected = true;
                aq.last_inspected_job = completed;
                aq.has_selected_job = false;
                aq.selected_job_buf.resize(0);
            }
            if (tick % 11) == 0 && completed.attempt == 1 {
                var retried = completed;
                retried.status = QueueJobStatus.Queued;
                retried.has_worker = false;
                retried.worker.resize(0);
                retried.progress = 0.0;
                retried.attempt = 2;
                retried.has_error = true;
                retried.error = buf96("Upstream timeout after 2.0s; retrying");
                if aq.jobs.len < MAX_JOBS {
                    aq.jobs.push(retried);
                }
            } else if (tick % 19) == 0 {
                aq.failed_total += 1;
            } else {
                aq.done_total += 1;
            }
            fi -= 1;
        }
    }

    // Spawn fresh incoming jobs (faster arrival during rate-limit spike so backlog visibly climbs)
    var waiting_now: i64 = 0;
    var wi: i64 = 0;
    while wi < aq.jobs.len {
        if aq.jobs[wi].status == QueueJobStatus.Queued { waiting_now += 1; }
        wi += 1;
    }

    let should_spawn = if limited {
        waiting_now < 14
    } else {
        !aq.paused && (waiting_now < 2 || (tick % 2) == 0) && waiting_now < 10
    };
    if should_spawn {
        let count: i64 = if limited { 2 } else { 1 };
        var si: i64 = 0;
        while si < count {
            aq.seq_counter += 1;
            let next_job = sample_incoming_job(aq.seq_counter);
            if aq.jobs.len < MAX_JOBS {
                aq.jobs.push(next_job);
            }
            si += 1;
        }
        sort_queued_jobs(aq);
    }

    if !aq.paused && aq.rate_limit_ticks_left == 0 {
        assign_free_workers(aq);
    }

    var q_depth_cnt: i64 = 0;
    var di: i64 = 0;
    while di < aq.jobs.len {
        if aq.jobs[di].status == QueueJobStatus.Queued { q_depth_cnt += 1; }
        di += 1;
    }
    let q_depth = q_depth_cnt as f32;

    aq.throughput_per_min = if aq.paused || limited {
        0
    } else {
        max(12, 18 * aq.concurrency + (tick % 7))
    };
    aq.wait_p95_secs = if limited {
        19 + aq.rate_limit_ticks_left
    } else {
        min(28, max(6, 8 + q_depth_cnt * 2))
    };

    if aq.depth_history.len >= MAX_DEPTH_SAMPLES {
        var shift: i64 = 0;
        while shift + 1 < aq.depth_history.len {
            aq.depth_history[shift] = aq.depth_history[shift + 1];
            shift += 1;
        }
        aq.depth_history.resize(MAX_DEPTH_SAMPLES - 1);
    }
    aq.depth_history.push(DepthSample { depth: q_depth, limited: limited });
}

// --- Shared Visual & Motion Helpers (1:1 with pro_chrome.rs) ---

fn format_one_dec_buf(val: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let tenths: i64 = max(0, floor(max(0.0, val) * 10.0 + 0.5) as i64);
    out.append(str(tenths / 10, ".", tenths % 10, "s"));
    out
}

fn render_rolling_int(
    ui: kui_ui::Ui&,
    eid: u64,
    val: f64,
    suffix: const u8[:],
    size: f32,
    semibold: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, val);
    let rounded: i64 = max(0, floor(shown + 0.5) as i64);
    var txt_buf: u8[..32] = [];
    txt_buf.append(str(rounded, suffix));
    var lbl = kui_ui::text_el(ui, txt_buf)
        .relative()
        .top(dy)
        .text_size(size)
        .text_color(color)
        .whitespace_nowrap();
    if semibold { lbl = lbl.font_semibold(); } else { lbl = lbl.font_medium(); }
    lbl
}

fn render_rolling_one_dec(
    ui: kui_ui::Ui&,
    eid: u64,
    val: f64,
    size: f32,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, val);
    let txt_buf = format_one_dec_buf(shown);
    kui_ui::text_el(ui, txt_buf)
        .relative()
        .top(dy)
        .text_size(size)
        .font_medium()
        .text_color(color)
        .whitespace_nowrap()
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
    full_w: bool,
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

    var inner = kui_ui::div(ui).relative().top(dy).flex_col().child(content);
    if full_w { inner = inner.w_full(); }

    var btn = kui_ui::div(ui)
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
        .child(inner);
    if full_w { btn = btn.w_full(); } else { btn = btn.flex_none(); }
    btn
}

fn build_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    height_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let small = height_px <= 29.0;
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.0 } else { 13.0 };
    let isz: f32 = if small { 12.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(6.5)
        .bg(bg_c)
        .hover_bg(hov_c)
        .when(bc.a > 0.001) { it.border_1().border_color(bc) }
        .cursor_pointer()
        .focus_ring(p.focus);
    if has_icon {
        el = el.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    el.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn build_icon_close_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    size_px: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(6.5)
        .bg(kgpui::transparent_black())
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
}

// --- Pre-Render Interaction & Keyboard Handling (Zero 1-Frame Stale State) ---

fn activated(ui: const kui_ui::Ui&, eid: u64, key_activate: bool) -> bool {
    ui.was_clicked(eid) || (key_activate && ui.is_focused(eid))
}

fn handle_interactions(aq: AgentQueue&, ui: kui_ui::Ui&, base: u64) {
    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named("space")
        || ui.key_pressed_named(" ");

    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");
    let key_left = ui.key_pressed_named("ArrowLeft") || ui.key_pressed_named("Left") || ui.key_pressed_named("left");
    let key_right = ui.key_pressed_named("ArrowRight") || ui.key_pressed_named("Right") || ui.key_pressed_named("right");

    // Header actions remain interactive across normal, loading, and empty states
    if activated(ui, rate_limit_btn_eid(base), key_activate) {
        aq.toggle_rate_limit();
    }
    if activated(ui, pause_btn_eid(base), key_activate) {
        aq.set_paused(!aq.paused);
    }
    if activated(ui, worker_dec_eid(base), key_activate) {
        aq.set_concurrency(aq.concurrency - 1);
    }
    if activated(ui, worker_inc_eid(base), key_activate) {
        aq.set_concurrency(aq.concurrency + 1);
    }

    // Empty state CTA ("Seed live workload")
    if aq.empty {
        if activated(ui, seed_queue_btn_eid(base), key_activate) {
            aq.empty = false;
            if aq.jobs.len == 0 {
                aq.jobs = default_jobs();
            }
        }
        return;
    }

    if aq.loading {
        return;
    }

    // Lane filter tabs (click, Return/Space, ArrowLeft/ArrowRight)
    let tab_keys: (const u8[:])[4] = ["all", "needs", "running", "done"];
    var focused_tab: i64 = -1;
    var ti: i64 = 0;
    while ti < 4 {
        let teid = lane_tab_eid(base, tab_keys[ti]);
        if ui.is_focused(teid) { focused_tab = ti; }
        if activated(ui, teid, key_activate) {
            aq.set_lane_filter(tab_keys[ti]);
        }
        ti += 1;
    }
    if focused_tab >= 0 && (key_left || key_right) {
        let next_t = if key_right { (focused_tab + 1) % 4 } else { (focused_tab + 3) % 4 };
        aq.set_lane_filter(tab_keys[next_t]);
        ui.set_focus(lane_tab_eid(base, tab_keys[next_t]), true);
    }

    // Urgent enqueue button (uncapped + sort_queued_jobs)
    if activated(ui, enqueue_high_btn_eid(base), key_activate) {
        aq.enqueue_urgent_job();
    }

    // DONE terminal bin toggles "done" / "all" lane filter
    if activated(ui, bin_done_card_eid(base), key_activate) {
        if bytes_eq(aq.lane_filter_str(), "done") {
            aq.set_lane_filter("all");
        } else {
            aq.set_lane_filter("done");
        }
    }

    // Inspector actions (check before job chips so closing/cancelling resolves cleanly)
    if aq.has_selected_job {
        if key_escape || activated(ui, close_inspector_btn_eid(base), key_activate) {
            aq.close_inspector();
        } else if activated(ui, promote_job_btn_eid(base), key_activate) {
            let sel_copy = aq.selected_job_buf;
            let _ = aq.promote_job(sel_copy);
        } else if activated(ui, cancel_job_btn_eid(base), key_activate) {
            let sel_copy = aq.selected_job_buf;
            let _ = aq.cancel_job(sel_copy);
        }
    }

    // Job chip selection clicks / keyboard activation
    var ji: i64 = 0;
    while ji < aq.jobs.len {
        let jid_copy = aq.jobs[ji].id;
        let chip_id = job_chip_eid(base, jid_copy);
        if activated(ui, chip_id, key_activate) {
            aq.select_job(jid_copy);
            break;
        }
        ji += 1;
    }
}

// --- Header, Loading, Empty, and KPI Builders ---

fn build_header(
    ui: kui_ui::Ui&,
    aq: const AgentQueue&,
    base: u64,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let limited = aq.rate_limit_ticks_left > 0;
    let status_bg = if aq.paused { p.chip } else if limited { p.amber_soft } else { p.accent_soft };
    let status_fg = if aq.paused { p.muted } else if limited { p.amber_ink } else { p.accent_info };
    var status_lbl: u8[..48] = [];
    if aq.paused {
        status_lbl.append(kui::tr(ui, "Paused", "已暂停"));
    } else if limited {
        let rem_s: i64 = max(1, ceil((aq.rate_limit_ticks_left as f32) * 0.55) as i64);
        status_lbl.append(str(kui::tr(ui, "Rate limited", "触发限流"), " · ", rem_s, "s"));
    } else {
        status_lbl.append(kui::tr(ui, "Live", "实时"));
    }

    let left_group = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::svg_el(ui, QUEUE_MARK_SVG, 16.0, 24.0, p.accent_info).flex_none())
        .child(
            kui_ui::text_el(ui, aq.title_str())
                .text_size(13.5)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, aq.queue_name_str())
                .text_size(13.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::div(ui)
                .role(kgpui::Role.Status)
                .aria_label(status_lbl)
                .h(20.0)
                .px_pad(7.0)
                .rounded(5.0)
                .bg(status_bg)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(status_fg).flex_none())
                .child(kui::pro_swap_label(ui, status_lbl_eid(base), status_lbl, 11.5, status_fg, true)),
        );

    let rl_inner = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 13.0, if limited { p.amber_ink } else { p.muted }))
        .child(kui::pro_swap_label(
            ui,
            rate_limit_lbl_eid(base),
            if limited { kui::tr(ui, "Clear limit", "解除限流") } else { kui::tr(ui, "Rate limit", "模拟限流") },
            12.0,
            if limited { p.amber_ink } else { p.ink },
            true,
        ));
    let rl_btn = build_tactile(
        ui,
        rate_limit_btn_eid(base),
        kui::tr(ui, "Simulate 429 rate limit", "模拟 429 速率限制"),
        6.0,
        if limited { p.amber_soft } else { card_bg },
        p.hover,
        if limited { p.amber.opacity(0.35) } else { p.line_strong },
        p.line_strong,
        limited,
        false,
        rl_inner,
        p,
        rm,
    );

    let pause_inner = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(
            ui,
            if aq.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause },
            13.0,
            if aq.paused { p.accent_info } else { p.muted },
        ))
        .child(kui::pro_swap_label(
            ui,
            pause_lbl_eid(base),
            if aq.paused { kui::tr(ui, "Resume", "恢复") } else { kui::tr(ui, "Pause", "暂停") },
            12.0,
            if aq.paused { p.accent_info } else { p.ink },
            true,
        ));
    let pause_btn = build_tactile(
        ui,
        pause_btn_eid(base),
        kui::tr(ui, "Pause the queue", "暂停任务队列"),
        6.0,
        card_bg,
        p.hover,
        p.line_strong,
        p.line_strong,
        aq.paused,
        false,
        pause_inner,
        p,
        rm,
    );

    let dec_inner = kui_ui::div(ui)
        .size(22.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Minus, 12.0, p.ink));
    let dec_btn = build_tactile(
        ui,
        worker_dec_eid(base),
        kui::tr(ui, "One worker less", "减少一个工作槽"),
        4.5,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        false,
        dec_inner,
        p,
        rm,
    )
        .size(22.0)
        .opacity(if aq.concurrency <= aq.min_concurrency { 0.35 } else { 1.0 });

    let max_eff = min(aq.max_concurrency, max(1, aq.workers_catalog.len));
    let inc_inner = kui_ui::div(ui)
        .size(22.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.0, p.ink));
    let inc_btn = build_tactile(
        ui,
        worker_inc_eid(base),
        kui::tr(ui, "One worker more", "增加一个工作槽"),
        4.5,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        false,
        inc_inner,
        p,
        rm,
    )
        .size(22.0)
        .opacity(if aq.concurrency >= max_eff { 0.35 } else { 1.0 });

    let stepper = kui_ui::div(ui)
        .id_u64(workers_stepper_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Workers concurrency", "并发工作槽数量"))
        .h(28.0)
        .pl(8.0)
        .pr(3.0)
        .rounded(6.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line_strong)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Workers", "并发"))
                .text_size(11.5)
                .text_color(p.muted)
                .mr(2.0)
                .whitespace_nowrap(),
        )
        .child(dec_btn)
        .child(
            kui_ui::div(ui)
                .min_w(18.0)
                .flex_row()
                .justify_center()
                .child(render_rolling_int(ui, conc_num_eid(base), aq.concurrency, "", 12.5, true, p.strong)),
        )
        .child(inc_btn);

    let right_group = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(7.0)
        .child(rl_btn)
        .child(pause_btn)
        .child(stepper);

    kui_ui::div(ui)
        .w_full()
        .min_h(52.0)
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(left_group)
        .child(right_group)
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_lbl: const u8[:],
    header: kui_ui::El,
    elapsed: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let raw_phase = elapsed * 0.9;
    let phase = raw_phase - floor(raw_phase);

    let bar1 = kui::pro_skeleton_bar_shimmer(ui, 680.0, 44.0, 8.0, phase).w_full().max_w(680.0);
    let bar2 = kui::pro_skeleton_bar_shimmer(ui, 680.0, 160.0, 8.0, phase + 0.2).w_full().max_w(680.0);
    let bar3 = kui::pro_skeleton_bar_shimmer(ui, 680.0, 110.0, 8.0, phase + 0.4).w_full().max_w(680.0);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(760.0)
        .min_w_0()
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .when(!p.dark) { it.shadow_sm() }
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_body_eid(base))
                .w_full()
                .p(18.0)
                .flex_col()
                .gap(12.0)
                .child(bar1)
                .child(bar2)
                .child(bar3),
        );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_lbl)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_lbl: const u8[:],
    header: kui_ui::El,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cta_btn = build_action_btn(
        ui,
        seed_queue_btn_eid(base),
        kui::tr(ui, "Seed live workload", "载入实时任务流"),
        false,
        kui::ProIcon.Plus,
        kui::ProBtnStyle.Secondary,
        28.0,
        p,
    );

    let empty_body = kui_ui::div(ui)
        .id_u64(empty_body_eid(base))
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
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Queue is idle", "任务队列为空"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Enqueue agent jobs to watch live worker saturation and backlog depth.",
                    "推入智能体任务即可观察并发工作槽负载与实时队列深度曲线。",
                ),
            )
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
        .max_w(760.0)
        .min_w_0()
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .when(!p.dark) { it.shadow_sm() }
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(empty_body);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_lbl)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_kpi_cell(
    ui: kui_ui::Ui&,
    base: u64,
    key: const u8[:],
    label: const u8[:],
    val: f64,
    suffix: const u8[:],
    val_col: kgpui::Hsla,
    left_bdr: bool,
    has_bar: bool,
    bar_ratio: f32,
    bar_col: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var val_row = kui_ui::div(ui)
        .flex_row()
        .items_end()
        .gap(3.0)
        .child(render_rolling_int(ui, eid_key(base, key), val, "", 16.0, false, val_col));
    if suffix.len > 0 {
        val_row = val_row.child(
            kui_ui::text_el(ui, suffix)
                .pb(1.0)
                .text_size(12.5)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }

    var cell = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .px_pad(16.0)
        .flex_col()
        .gap(3.0)
        .child(
            kui_ui::text_el(ui, label)
                .w_full()
                .min_w_0()
                .truncate()
                .text_size(10.5)
                .font_semibold()
                .text_color(p.muted),
        )
        .child(val_row);
    if left_bdr {
        cell = cell.border_l_1().border_color(p.line);
    }
    if has_bar {
        cell = cell.child(kui::pro_spring_bar_keyed(
            ui,
            eid_key(base, str(key, "-bar")),
            bar_ratio,
            bar_col,
            p.chip,
            3.5,
            2.0,
        ));
    }
    cell
}

// --- Job Chip Builder (1:1 with agent_queue.rs:1770-1938) ---

fn build_job_chip(
    ui: kui_ui::Ui&,
    job: const QueueJob&,
    in_worker: bool,
    limited: bool,
    selected: bool,
    base: u64,
    card_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let k_bg = if in_worker && limited { p.amber_soft } else { kind_bg(job.kind, p) };
    let k_edge = if in_worker && limited { p.amber.opacity(0.42) } else { kind_edge(job.kind, p) };
    let k_ink = if in_worker && limited { p.amber_ink } else { kind_ink(job.kind, p) };

    let prog = if in_worker {
        kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            job_prog_spring_eid(base, job.id),
            kui_ui::clamp01(job.progress),
            0.32,
        ))
    } else {
        1.0
    };

    let lead_icon = if job.has_app {
        kui::pro_app_tile(ui, job.app, 18.0)
    } else {
        kui_ui::div(ui)
            .size(18.0)
            .flex_none()
            .rounded(4.5)
            .bg(k_bg)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kind_fallback_icon(job.kind), 11.0, k_ink))
    };

    let title_s = display_name(job, zh);
    let pct_val = floor((prog * 100.0) + 0.5) as i64;
    let wait_buf = format_one_dec_buf(job.elapsed_secs);
    var aria_buf: u8[..128] = [];
    if in_worker {
        aria_buf.append(str(title_s, ", ", kind_label(ui, job.kind), ", ", pct_val, "%"));
    } else {
        aria_buf.append(str(title_s, ", ", kind_label(ui, job.kind), ", ", wait_buf));
    }

    var row = kui_ui::div(ui)
        .relative()
        .size_full()
        .px_pad(6.5)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(lead_icon)
        .child(
            kui_ui::text_el(ui, title_s)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(11.5)
                .text_color(p.ink),
        );

    if job.priority == QueuePriority.High {
        row = row.child(
            kui_ui::div(ui)
                .size(15.0)
                .flex_none()
                .rounded(4.0)
                .bg(p.amber_soft)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 9.5, p.amber_ink)),
        );
    }

    if job.attempt > 1 {
        row = row.child(
            kui_ui::div(ui)
                .h(15.0)
                .px_pad(4.0)
                .flex_none()
                .rounded(4.0)
                .bg(p.red_soft)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 9.0, p.red_ink))
                .child(
                    kui_ui::text_el(ui, str(job.attempt))
                        .text_size(9.5)
                        .font_semibold()
                        .text_color(p.red_ink)
                        .whitespace_nowrap(),
                ),
        );
    }

    let metric_el = if in_worker {
        render_rolling_int(
            ui,
            job_metric_eid(base, job.id),
            pct_val,
            "%",
            11.0,
            false,
            k_ink,
        )
    } else {
        render_rolling_one_dec(
            ui,
            job_metric_eid(base, job.id),
            job.elapsed_secs,
            11.0,
            p.muted,
        )
    };
    row = row.child(kui_ui::div(ui).flex_none().child(metric_el));

    var inner = kui_ui::div(ui)
        .w_full()
        .h(28.0)
        .relative()
        .overflow_hidden()
        .rounded(5.0);
    if in_worker {
        inner = inner.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .h_full()
                .w_pct(prog)
                .bg(k_bg),
        );
    }
    inner = inner.child(row);

    build_tactile(
        ui,
        job_chip_eid(base, job.id),
        aria_buf,
        6.0,
        card_bg,
        p.hover,
        if selected { k_ink } else { k_edge },
        k_ink,
        selected,
        true,
        inner,
        p,
        rm,
    )
        .expanded(selected)
}

// --- Loop-Bearing Lane Builders (libtcc -O2 safe: dynamic slices + while) ---

fn build_lane_tabs(
    ui: kui_ui::Ui&,
    base: u64,
    active_lane: const u8[:],
    needs_you_count: i64,
    running_count: i64,
    done_total: i64,
    wash_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let surf_id = lane_tabs_eid(base);
    let sel_tab_id = lane_tab_eid(base, active_lane);
    let pill_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kui_ui::rgb(0xffffff) };
    let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_tab_id).size.height >= 1.0;

    var strip = kui_ui::div(ui)
        .id_u64(surf_id)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Queue status lanes", "队列状态筛选"))
        .relative()
        .h(28.0)
        .p(2.5)
        .rounded(7.5)
        .bg(wash_bg)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_id, sel_tab_id, 5.5, pill_fill, p.line_strong, !p.dark));

    let keys: (const u8[:])[4] = ["all", "needs", "running", "done"];
    var idx: i64 = 0;
    while idx < 4 {
        let key = keys[idx];
        let teid = lane_tab_eid(base, key);
        let is_sel = bytes_eq(active_lane, key);
        let hov = ui.is_hovered(teid);
        var lbl: u8[..48] = [];
        if idx == 0 {
            lbl.append(kui::tr(ui, "All lanes", "全部泳道"));
        } else if idx == 1 {
            lbl.append(str(kui::tr(ui, "Needs you", "待关注"), " · ", needs_you_count));
        } else if idx == 2 {
            lbl.append(str(kui::tr(ui, "Running", "运行中"), " · ", running_count));
        } else {
            lbl.append(str(kui::tr(ui, "Done", "已完成"), " · ", done_total));
        }

        var t_txt = kui_ui::text_el(ui, lbl)
            .text_size(11.0)
            .text_color(if is_sel || hov { p.strong } else { p.muted })
            .whitespace_nowrap();
        if is_sel { t_txt = t_txt.font_semibold(); } else { t_txt = t_txt.font_medium(); }

        var tab_el = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.Tab)
            .aria_label(lbl)
            .selected(is_sel)
            .tab_index(0)
            .relative()
            .h(22.0)
            .px_pad(9.0)
            .rounded(5.5)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .child(t_txt);

        if is_sel && !pill_ready {
            tab_el = tab_el.bg(pill_fill).border_1().border_color(p.line_strong);
            if !p.dark { tab_el = tab_el.shadow_sm(); }
        }
        strip = strip.child(tab_el);
        idx += 1;
    }
    strip
}

fn build_queue_stack(
    ui: kui_ui::Ui&,
    jobs_slice: const QueueJob[:],
    active_lane: const u8[:],
    has_sel: bool,
    sel_id: const u8[:],
    limited: bool,
    base: u64,
    card_bg: kgpui::Hsla,
    wash_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, i64 {
    let only_needs = bytes_eq(active_lane, "needs");
    var stack = kui_ui::div(ui)
        .w_full()
        .min_h(148.0)
        .p(6.0)
        .rounded(8.0)
        .bg(wash_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(5.0);

    var vis_count: i64 = 0;
    var shown: i64 = 0;
    var idx: i64 = 0;
    while idx < jobs_slice.len {
        let j_item = jobs_slice[idx];
        if j_item.status == QueueJobStatus.Queued {
            let match_lane = !only_needs
                || j_item.kind == QueueJobKind.Human
                || j_item.priority == QueuePriority.High;
            if match_lane {
                vis_count += 1;
                if shown < 4 {
                    let is_sel = has_sel && bytes_eq(j_item.id, sel_id);
                    stack = stack.child(build_job_chip(
                        ui, j_item, false, limited, is_sel, base, card_bg, zh, p, rm,
                    ));
                    shown += 1;
                }
            }
        }
        idx += 1;
    }

    if vis_count == 0 {
        stack = stack.justify_center().items_center().child(
            kui_ui::text_el(ui, kui::tr(ui, "No jobs waiting", "无积压任务"))
                .text_size(11.5)
                .text_color(p.faint),
        );
    } else if vis_count > 4 {
        let extra = vis_count - 4;
        stack = stack.child(
            kui_ui::div(ui)
                .w_full()
                .h(22.0)
                .px_pad(8.0)
                .rounded(5.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, str("+", extra, " ", kui::tr(ui, "more waiting", "项排队中")))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
    }

    return stack, vis_count;
}

fn find_running_job_for_worker(jobs_slice: const QueueJob[:], wid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < jobs_slice.len {
        let j_item = jobs_slice[idx];
        if j_item.status == QueueJobStatus.Running && j_item.has_worker && bytes_eq(j_item.worker, wid) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn build_workers_slots(
    ui: kui_ui::Ui&,
    workers_slice: const QueueWorker[:],
    concurrency_n: i64,
    jobs_slice: const QueueJob[:],
    paused: bool,
    limited: bool,
    has_sel: bool,
    sel_id: const u8[:],
    base: u64,
    card_bg: kgpui::Hsla,
    wash_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var slots_stack = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    let active_n = min(concurrency_n, workers_slice.len);
    var wi: i64 = 0;
    while wi < active_n {
        let wk = workers_slice[wi];
        let mark = if wk.has_provider {
            kui::pro_app_tile(ui, wk.provider, 22.0)
        } else {
            kui::agent_avatar(ui, wk.id, 22.0, p.accent_info, !paused)
        };

        let rj_idx = find_running_job_for_worker(jobs_slice, wk.id);
        let slot_right = if rj_idx >= 0 {
            let rj = jobs_slice[rj_idx];
            let is_sel = has_sel && bytes_eq(rj.id, sel_id);
            build_job_chip(ui, rj, true, limited, is_sel, base, card_bg, zh, p, rm)
        } else {
            let idle_inner = kui_ui::div(ui)
                .w_full()
                .h(28.0)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Idle slot", "空闲槽位"))
                        .text_size(11.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                );
            build_tactile(
                ui,
                idle_slot_eid(base, wk.id),
                kui::tr(ui, "Idle worker slot", "空闲工作槽"),
                6.0,
                kgpui::transparent_black(),
                p.hover,
                p.line_soft,
                p.line_strong,
                false,
                true,
                idle_inner,
                p,
                rm,
            )
        };

        slots_stack = slots_stack.child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .px_pad(7.0)
                .rounded(8.0)
                .bg(wash_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w(114.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(6.5)
                        .child(mark)
                        .child(
                            kui_ui::text_el(ui, wk.name)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.strong),
                        ),
                )
                .child(kui_ui::div(ui).flex_1().min_w_0().child(slot_right)),
        );
        wi += 1;
    }
    slots_stack
}

fn build_terminal_bin(
    ui: kui_ui::Ui&,
    base: u64,
    is_done_bin: bool,
    label: const u8[:],
    count: i64,
    icon_bg: kgpui::Hsla,
    icon_fg: kgpui::Hsla,
    num_fg: kgpui::Hsla,
    wash_bg: kgpui::Hsla,
    active_done_filter: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let lead_badge = if is_done_bin {
        kui::pro_check_draw(ui, bin_done_chk_eid(base), count > 0, 16.0, true, icon_fg)
    } else {
        kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(icon_bg)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, icon_fg))
    };

    let num_eid = if is_done_bin { bin_done_num_eid(base) } else { bin_failed_num_eid(base) };
    let card_id = if is_done_bin { bin_done_card_eid(base) } else { bin_failed_card_eid(base) };

    let inner = kui_ui::div(ui)
        .w_full()
        .h(70.0)
        .p(10.0)
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(lead_badge)
                .child(
                    kui_ui::text_el(ui, label)
                        .text_size(10.5)
                        .font_semibold()
                        .text_color(icon_fg)
                        .whitespace_nowrap(),
                ),
        )
        .child(render_rolling_int(ui, num_eid, count, "", 19.0, false, num_fg));

    build_tactile(
        ui,
        card_id,
        label,
        8.0,
        wash_bg,
        p.hover,
        p.line,
        icon_fg.opacity(0.45),
        is_done_bin && active_done_filter,
        true,
        inner,
        p,
        rm,
    )
}

fn build_flow_lanes(
    ui: kui_ui::Ui&,
    aq: const AgentQueue&,
    base: u64,
    running_count: i64,
    needs_you_count: i64,
    util_ratio: f32,
    limited: bool,
    narrow: bool,
    card_bg: kgpui::Hsla,
    wash_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let active_lane = aq.lane_filter_str();
    let filter_strip = build_lane_tabs(
        ui, base, active_lane, needs_you_count, running_count, aq.done_total, wash_bg, p,
    );

    let q_target: f32 = if bytes_eq(active_lane, "all") || bytes_eq(active_lane, "needs") { 1.0 } else { 0.46 };
    let w_target: f32 = if bytes_eq(active_lane, "all") || bytes_eq(active_lane, "running") { 1.0 } else { 0.46 };
    let b_target: f32 = if bytes_eq(active_lane, "all") || bytes_eq(active_lane, "done") { 1.0 } else { 0.46 };
    let q_alpha = kui::pro_spring_f32(ui, q_lane_alpha_eid(base), q_target, 0.24);
    let w_alpha = kui::pro_spring_f32(ui, w_lane_alpha_eid(base), w_target, 0.24);
    let b_alpha = kui::pro_spring_f32(ui, b_lane_alpha_eid(base), b_target, 0.24);

    let queue_stack, vis_q_count = build_queue_stack(
        ui,
        aq.jobs,
        active_lane,
        aq.has_selected_job,
        aq.selected_job_buf,
        limited,
        base,
        card_bg,
        wash_bg,
        zh,
        p,
        rm,
    );

    let urg_inner = kui_ui::div(ui)
        .h(20.0)
        .px_pad(6.0)
        .flex_row()
        .items_center()
        .gap(3.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.5, p.muted))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Urgent", "高优"))
                .text_size(10.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    let urg_btn = build_tactile(
        ui,
        enqueue_high_btn_eid(base),
        kui::tr(ui, "Enqueue urgent job", "加入高优任务"),
        4.5,
        p.chip,
        p.chip_hover,
        kgpui::transparent_black(),
        p.line_strong,
        false,
        false,
        urg_inner,
        p,
        rm,
    );

    var queue_col = kui_ui::div(ui)
        .id_u64(queue_col_eid(base))
        .opacity(q_alpha)
        .flex_col()
        .gap(7.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "QUEUE", "待处理队列"))
                                .text_size(10.5)
                                .font_semibold()
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        )
                        .child(render_rolling_int(
                            ui, q_col_cnt_eid(base), vis_q_count, "", 12.0, false, p.ink,
                        )),
                )
                .child(urg_btn),
        )
        .child(queue_stack);
    if narrow {
        queue_col = queue_col.w_full();
    } else {
        queue_col = queue_col.w(214.0).flex_none();
    }

    let slots_stack = build_workers_slots(
        ui,
        aq.workers_catalog,
        aq.concurrency,
        aq.jobs,
        aq.paused,
        limited,
        aq.has_selected_job,
        aq.selected_job_buf,
        base,
        card_bg,
        wash_bg,
        zh,
        p,
        rm,
    );

    var workers_col = kui_ui::div(ui)
        .id_u64(workers_col_eid(base))
        .opacity(w_alpha)
        .min_w_0()
        .flex_col()
        .gap(7.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "WORKERS", "并发工作槽"))
                                .text_size(10.5)
                                .font_semibold()
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(2.0)
                                .child(render_rolling_int(
                                    ui, w_col_run_eid(base), running_count, "", 12.0, false, p.ink,
                                ))
                                .child(
                                    kui_ui::text_el(ui, str("/ ", aq.concurrency))
                                        .text_size(12.0)
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                ),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .w(72.0)
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            workers_util_bar_eid(base),
                            util_ratio,
                            if limited { p.amber } else { p.accent_info },
                            p.chip,
                            4.5,
                            2.5,
                        )),
                ),
        )
        .child(slots_stack);
    if narrow {
        workers_col = workers_col.w_full();
    } else {
        workers_col = workers_col.flex_1();
    }

    let is_done_active = bytes_eq(active_lane, "done");
    let done_bin = build_terminal_bin(
        ui, base, true, kui::tr(ui, "DONE", "已完成"), aq.done_total,
        p.green_soft, p.green_ink, p.strong, wash_bg, is_done_active, p, rm,
    );
    let failed_bin = build_terminal_bin(
        ui, base, false, kui::tr(ui, "FAILED", "已失败"), aq.failed_total,
        p.red_soft, p.red_ink, p.red_ink, wash_bg, false, p, rm,
    );

    let bins_col = if narrow {
        kui_ui::div(ui)
            .id_u64(bins_col_eid(base))
            .w_full()
            .opacity(b_alpha)
            .flex_row()
            .gap(8.0)
            .child(kui_ui::div(ui).flex_1().min_w_0().child(done_bin))
            .child(kui_ui::div(ui).flex_1().min_w_0().child(failed_bin))
    } else {
        kui_ui::div(ui)
            .id_u64(bins_col_eid(base))
            .w(108.0)
            .flex_none()
            .opacity(b_alpha)
            .pt(23.0)
            .flex_col()
            .gap(8.0)
            .child(done_bin)
            .child(failed_bin)
    };

    let lanes_row = if narrow {
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(12.0)
            .child(queue_col)
            .child(workers_col)
            .child(bins_col)
    } else {
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_start()
            .gap(12.0)
            .child(queue_col)
            .child(workers_col)
            .child(bins_col)
    };

    kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .border_b_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .overflow_hidden()
                .child(filter_strip),
        )
        .child(lanes_row)
}

// --- Smooth `pro_fold` Job Inspector (1:1 with agent_queue.rs:1940-2107) ---

fn build_job_inspector(
    ui: kui_ui::Ui&,
    aq: const AgentQueue&,
    base: u64,
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_idx = if aq.has_selected_job { find_job_idx(aq.jobs, aq.selected_job_buf) } else { -1 };
    let is_open = active_idx >= 0;
    let has_display = is_open || aq.has_last_inspected;
    let fold_amt = kui::pro_phase(ui, inspector_fold_phase_eid(base), is_open, 0.24, 0.24);

    if !has_display || (!is_open && fold_amt <= 0.003) {
        return kui_ui::div(ui).w_full().h(0.0).overflow_hidden();
    }

    let job = if is_open { aq.jobs[active_idx] } else { aq.last_inspected_job };
    let k_bg = kind_bg(job.kind, p);
    let k_ink = kind_ink(job.kind, p);
    let is_queued = job.status == QueueJobStatus.Queued;
    let is_running = job.status == QueueJobStatus.Running;
    let can_promote = is_queued && job.priority != QueuePriority.High;
    let title_s = display_name(job, zh);
    var subtitle_buf: u8[..96] = [];
    subtitle_buf.append(str(kind_label(ui, job.kind), " · ", kui::tr(ui, "Attempt", "尝试"), " #", job.attempt));

    var actions = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    if can_promote {
        actions = actions.child(build_action_btn(
            ui,
            promote_job_btn_eid(base),
            kui::tr(ui, "Move to front", "移至队首"),
            true,
            kui::ProIcon.ArrowUp,
            kui::ProBtnStyle.Secondary,
            26.0,
            p,
        ));
    }
    actions = actions
        .child(build_action_btn(
            ui,
            cancel_job_btn_eid(base),
            kui::tr(ui, "Cancel job", "取消任务"),
            true,
            kui::ProIcon.Close,
            kui::ProBtnStyle.Danger,
            26.0,
            p,
        ))
        .child(build_icon_close_btn(
            ui,
            close_inspector_btn_eid(base),
            kui::tr(ui, "Close job card", "关闭任务详情"),
            26.0,
            p,
        ));

    var left_meta = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .size(24.0)
                .flex_none()
                .rounded(6.0)
                .bg(k_bg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kind_fallback_icon(job.kind), 13.0, k_ink)),
        )
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, title_s)
                        .text_size(12.5)
                        .font_semibold()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(
                    kui_ui::text_el(ui, subtitle_buf)
                        .text_size(11.5)
                        .text_color(p.muted)
                        .truncate(),
                ),
        );

    if job.has_error {
        left_meta = left_meta.child(
            kui_ui::div(ui)
                .px_pad(7.5)
                .py_pad(3.0)
                .rounded(5.0)
                .bg(p.red_soft)
                .child(
                    kui_ui::text_el(ui, job.error)
                        .text_size(11.0)
                        .text_color(p.red_ink)
                        .truncate(),
                ),
        );
    }

    var card = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(p.line)
        .bg(p.subtle)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(left_meta)
                .child(actions),
        );

    if is_running {
        card = card.child(kui::pro_spring_bar_keyed(
            ui,
            insp_prog_bar_eid(base, job.id),
            kui_ui::clamp01(job.progress),
            k_ink,
            p.chip,
            4.0,
            2.0,
        ));
    }

    kui::pro_fold(ui, inspector_fold_eid(base), fold_amt, 64.0, card)
}

// --- Queue Depth Area Chart with True Vertical Gouraud Gradient (1:1 with agent_queue.rs:2109-2363) ---

fn dl_fill_rect(dl: kui_ui::DrawList&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_rect(x, y, w, h);
    pb.fill_into(dl, col);
}

fn paint_depth_area_gradient(
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    bot_y: f32,
    color: kgpui::Hsla,
    top_a: f32,
) {
    let count = min(xs.len, ys.len);
    if count < 2 || top_a <= 0.001 { return; }

    var min_y = ys[0];
    var idx: i64 = 1;
    while idx < count {
        if ys[idx] < min_y { min_y = ys[idx]; }
        idx += 1;
    }
    let y_span = max(1.0, bot_y - min_y);
    let ch = kgpui::color_channels(color);
    let start_v = dl.begin_tris();

    var seg: i64 = 0;
    while seg + 1 < count {
        let x0 = xs[seg];
        let y0 = ys[seg];
        let x1 = xs[seg + 1];
        let y1 = ys[seg + 1];
        let a0 = top_a * (1.0 - kui_ui::clamp01((y0 - min_y) / y_span));
        let a1 = top_a * (1.0 - kui_ui::clamp01((y1 - min_y) / y_span));

        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: ch.r, g: ch.g, b: ch.b, a: a1 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });

        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        dl.vertices.push(kui_ui::PathVertex { x: x0, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        seg += 1;
    }
    dl.end_tris(start_v);
}

fn paint_depth_chart_canvas(
    dl: kui_ui::DrawList&,
    samples: const DepthSample[:],
    plot_w: f32,
    plot_h: f32,
    y_max: f32,
    bp_ratio: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) {
    if plot_w <= 6.0 || plot_h <= 6.0 || samples.len < 2 {
        return;
    }

    let depth_stroke = p.purple;
    let warn_band = p.amber.opacity(if p.dark { 0.11 } else { 0.09 });
    let grid_line = p.line;
    let bp_line = p.faint;

    // Top & bottom baseline grid rules
    dl_fill_rect(dl, 0.0, 0.0, plot_w, 1.0, grid_line);
    dl_fill_rect(dl, 0.0, plot_h - 1.0, plot_w, 1.0, grid_line);

    let sn = samples.len;
    let step_w = plot_w / (sn - 1);

    // Amber rate-limit bands
    var band_start: i64 = -1;
    var bi: i64 = 0;
    while bi < sn {
        let lim = samples[bi].limited;
        if lim && band_start < 0 {
            band_start = bi;
        } else if !lim && band_start >= 0 {
            let x0 = band_start * step_w;
            let x1 = bi * step_w;
            dl_fill_rect(dl, x0, 0.0, max(3.0, x1 - x0), plot_h, warn_band);
            band_start = -1;
        }
        bi += 1;
    }
    if band_start >= 0 {
        let x0 = band_start * step_w;
        dl_fill_rect(dl, x0, 0.0, max(3.0, plot_w - x0), plot_h, warn_band);
    }

    // Dashed horizontal backpressure line (4px dash, 4px gap)
    let bp_y = plot_h - bp_ratio * plot_h;
    var dx: f32 = 0.0;
    while dx < plot_w {
        let dw = min(4.0, plot_w - dx);
        dl_fill_rect(dl, dx, bp_y, dw, 1.0, bp_line);
        dx += 8.0;
    }

    // Compute mapped polyline points
    var xs: f32[..48] = [];
    var ys: f32[..48] = [];
    var pi: i64 = 0;
    while pi < sn && pi < MAX_DEPTH_SAMPLES {
        let tx = (pi as f32) / (sn - 1);
        let ty = 1.0 - kui_ui::clamp01(samples[pi].depth / y_max);
        xs.push(tx * plot_w);
        ys.push(3.0 + ty * (plot_h - 6.0));
        pi += 1;
    }

    // True vertical linear gradient area fill (`0.24 -> 0.0`)
    paint_depth_area_gradient(dl, xs, ys, plot_h, depth_stroke, 0.24);

    // Crisp depth polyline (`1.75px` stroke)
    var line_pb = kui_ui::PathBuilder { .. };
    var li: i64 = 0;
    while li < xs.len {
        if li == 0 {
            line_pb.move_to(kui_ui::point(xs[li], ys[li]));
        } else {
            line_pb.line_to(kui_ui::point(xs[li], ys[li]));
        }
        li += 1;
    }
    line_pb.stroke_into(dl, 1.75, depth_stroke, true);

    // Live tip dot (`7x7` outer ring in `card_bg`, `depth_stroke` center)
    if xs.len > 0 {
        let last_x = xs[xs.len - 1];
        let last_y = ys[ys.len - 1];
        var dot_bg = kui_ui::PathBuilder { .. };
        dot_bg.add_circle(last_x, last_y, 3.5, 16);
        dot_bg.fill_into(dl, card_bg);
        var dot_fg = kui_ui::PathBuilder { .. };
        dot_fg.add_circle(last_x, last_y, 2.2, 16);
        dot_fg.fill_into(dl, depth_stroke);
    }
}

fn peak_depth(samples: const DepthSample[:], waiting_now: i64) -> f32 {
    var peak: f32 = waiting_now;
    var idx: i64 = 0;
    while idx < samples.len {
        if samples[idx].depth > peak { peak = samples[idx].depth; }
        idx += 1;
    }
    peak
}

fn build_depth_chart(
    ui: kui_ui::Ui&,
    aq: AgentQueue&,
    base: u64,
    waiting_now: i64,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let peak = peak_depth(aq.depth_history, waiting_now);
    let bp_f = aq.backpressure as f32;
    let y_max = max(16.0, ceil(max(peak, bp_f + 4.0) / 4.0) * 4.0);
    let bp_ratio = kui_ui::clampf(bp_f / y_max, 0.08, 0.92);
    let plot_h: f32 = 108.0;

    let wrap_id = depth_canvas_wrap_eid(base);
    let meas_pw = ui.bounds_of(wrap_id).size.width;
    var plot_w: f32 = aq.measured_plot_w;
    if meas_pw > 20.0 {
        if abs(aq.measured_plot_w - meas_pw) > 1.0 {
            aq.measured_plot_w = meas_pw;
            ui.request_animation_frame();
        }
        plot_w = meas_pw;
    } else {
        let est_card = if aq.measured_w > 40.0 { aq.measured_w } else { min(760.0, max(260.0, ui.viewport_w)) };
        plot_w = max(120.0, est_card - 64.0);
        aq.measured_plot_w = plot_w;
    }

    var dl = kui_ui::DrawList { .. };
    paint_depth_chart_canvas(dl, aq.depth_history, plot_w, plot_h, y_max, bp_ratio, card_bg, p);
    let peak_rounded: i64 = floor(peak + 0.5) as i64;
    let bp_bottom_px = kui_ui::clampf(bp_ratio * 108.0 - 8.0, 14.0, 88.0);

    var aria_buf: u8[..128] = [];
    aria_buf.append(str(
        kui::tr(ui, "Queue depth", "队列积压深度"),
        ": ",
        waiting_now,
        " waiting, peak ",
        peak_rounded,
        ", backpressure ",
        aq.backpressure,
    ));

    kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(12.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "QUEUE DEPTH", "队列积压深度"))
                        .text_size(10.5)
                        .font_semibold()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .flex_none()
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(3.5)
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, "Peak", "峰值"))
                                        .text_size(11.0)
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                )
                                .child(render_rolling_int(
                                    ui, depth_peak_num_eid(base), peak_rounded, "", 11.0, false, p.ink,
                                )),
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                str(kui::tr(ui, "Backpressure", "背压阈值"), " ", aq.backpressure),
                            )
                                .text_size(11.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(depth_plot_eid(base))
                .role(kgpui::Role.Image)
                .aria_label(aria_buf)
                .w_full()
                .flex_row()
                .items_stretch()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w(22.0)
                        .h(plot_h)
                        .relative()
                        .flex_none()
                        .child(
                            kui_ui::div(ui)
                                .absolute()
                                .top(-4.0)
                                .right(0.0)
                                .child(
                                    kui_ui::text_el(ui, str(y_max as i64))
                                        .text_size(11.0)
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .absolute()
                                .bottom(bp_bottom_px)
                                .right(0.0)
                                .child(
                                    kui_ui::text_el(ui, str(aq.backpressure))
                                        .text_size(11.0)
                                        .text_color(p.amber_ink)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .absolute()
                                .bottom(-4.0)
                                .right(0.0)
                                .child(
                                    kui_ui::text_el(ui, "0")
                                        .text_size(11.0)
                                        .text_color(p.muted)
                                        .whitespace_nowrap(),
                                ),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(wrap_id)
                        .flex_1()
                        .min_w_0()
                        .h(plot_h)
                        .overflow_hidden()
                        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .pl(30.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "96s ago", "96秒前"))
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "now", "现在"))
                        .text_size(11.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        )
}

// --- Count Helper (libtcc -O2 safe: dynamic slice + while) ---

fn count_job_metrics(jobs_slice: const QueueJob[:]) -> i64, i64, i64 {
    var running_cnt: i64 = 0;
    var waiting_cnt: i64 = 0;
    var needs_cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < jobs_slice.len {
        let j_item = jobs_slice[idx];
        if j_item.status == QueueJobStatus.Running {
            running_cnt += 1;
        } else if j_item.status == QueueJobStatus.Queued {
            waiting_cnt += 1;
            if j_item.kind == QueueJobKind.Human || j_item.priority == QueuePriority.High {
                needs_cnt += 1;
            }
        }
        idx += 1;
    }
    return running_cnt, waiting_cnt, needs_cnt;
}

// --- Main Render Entry Point (1:1 with agent_queue.rs:698-1172) ---

fn render(aq: AgentQueue&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(aq.id_str());

    // Handle pointer clicks & keyboard navigation BEFORE rendering so all visuals reflect same-frame updates
    handle_interactions(aq, ui, base);

    let now_s = kui_ui::now_secs();
    if aq.started_at <= 0.0 || now_s < aq.started_at {
        aq.started_at = now_s;
    }
    let elapsed: f32 = if rm { 0.0 } else { max(0.0, (now_s - aq.started_at) as f32) };

    if aq.live_flow && !rm && !aq.paused && !aq.loading && !aq.empty {
        let target_ticks: i64 = floor(elapsed / 0.55) as i64;
        var step_cap: i64 = 0;
        while aq.applied_ticks < target_ticks && step_cap < 120 {
            aq.step_simulation();
            step_cap += 1;
        }
        ui.request_animation_frame();
    } else if !rm && aq.loading {
        ui.request_animation_frame();
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let wash_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };

    // Responsive width measurement: exact `w_full().max_w(760.0)` with zero mobile overflow
    let measured = ui.bounds_of(card_eid(base)).size.width;
    var card_w: f32 = 760.0;
    if measured > 40.0 {
        if abs(aq.measured_w - measured) > 1.0 {
            aq.measured_w = measured;
            ui.request_animation_frame();
        }
        card_w = measured;
    } else {
        let est = if ui.viewport_w > 40.0 { min(760.0, ui.viewport_w) } else { 760.0 };
        aq.measured_w = est;
        card_w = est;
    }
    let narrow = card_w < 600.0;

    let header = build_header(ui, aq, base, card_bg, p, rm);

    if aq.loading {
        return build_loading_view(ui, base, aq.title_str(), header, elapsed, card_bg, p);
    }

    if aq.empty {
        return build_empty_view(ui, base, aq.title_str(), header, card_bg, p);
    }

    let running_count, waiting_count, needs_you_count = count_job_metrics(aq.jobs);
    let limited = aq.rate_limit_ticks_left > 0;
    let over_bp = waiting_count >= aq.backpressure;
    let util_ratio = kui_ui::clamp01((running_count as f32) / max(1, aq.concurrency));

    // 4-Column KPI Strip
    let stats_strip = kui_ui::div(ui)
        .w_full()
        .py_pad(11.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(build_kpi_cell(
            ui, base, "kpi-wait", kui::tr(ui, "WAITING", "排队等待"),
            waiting_count, "", if over_bp { p.amber_ink } else { p.strong },
            false, false, 0.0, p.accent_info, p,
        ))
        .child(build_kpi_cell(
            ui, base, "kpi-run", kui::tr(ui, "RUNNING", "正在执行"),
            running_count, str("/ ", aq.concurrency), p.strong,
            true, true, util_ratio, if limited { p.amber } else { p.accent_info }, p,
        ))
        .child(build_kpi_cell(
            ui, base, "kpi-tput", kui::tr(ui, "THROUGHPUT", "吞吐速率"),
            aq.throughput_per_min, kui::tr(ui, "/min", "/分钟"), p.strong,
            true, false, 0.0, p.accent_info, p,
        ))
        .child(build_kpi_cell(
            ui, base, "kpi-p95", kui::tr(ui, "WAIT P95", "P95 等待"),
            aq.wait_p95_secs, "s", if limited { p.amber_ink } else { p.strong },
            true, false, 0.0, p.accent_info, p,
        ));

    // 3-Stage Flow Area: status pill filter + QUEUE -> WORKERS -> DONE / FAILED
    let flow_area = build_flow_lanes(
        ui, aq, base, running_count, needs_you_count, util_ratio, limited, narrow,
        card_bg, wash_bg, zh, p, rm,
    );

    // Smooth `pro_fold` Job Inspector Disclosure
    let inspector = build_job_inspector(ui, aq, base, zh, p);

    // Bottom Queue Depth Area Chart (`PathBuilder` + vertical Gouraud gradient)
    let chart_area = build_depth_chart(ui, aq, base, waiting_count, card_bg, p);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(760.0)
        .min_w_0()
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .when(!p.dark) { it.shadow_sm() }
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(stats_strip)
        .child(flow_area)
        .child(inspector)
        .child(chart_area);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(aq.title_str())
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentQueue[16] = [AgentQueue {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-queue"); }
    buf48(str("agent-queue-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let aq .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        aq = queue_new(sid);
    }
    aq.render(ui)
}
