// AgentQueue — Live job queue, worker pool slots, and PathBuilder backlog depth visualizer with rate-limit backpressure.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_queue.rs.

namespace kui_agent_queue;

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

let QUEUE_MARK_SVG: const u8[:] = "<path d=\"M18 18H6C4.9 18 4 17.1 4 16C4 14.9 4.9 14 6 14H18C19.1 14 20 14.9 20 16C20 17.1 19.1 18 18 18Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/><path d=\"M4 10H20M6 6H18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

enum AgentQueueEvent {
    PausedChanged,
    RateLimitToggled,
    ConcurrencyChanged,
    JobPromoted,
    JobCancelled,
    JobEnqueued,
    JobSelected,
}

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
    id: const u8[:] = "",
    name: const u8[:] = "",
    provider: const u8[:] = "",
}

struct QueueJob {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    kind: QueueJobKind = QueueJobKind.Llm,
    status: QueueJobStatus = QueueJobStatus.Queued,
    priority: QueuePriority = QueuePriority.Normal,
    worker_idx: i64 = -1,
    progress: f32 = 0.0,
    elapsed_secs: f32 = 0.4,
    attempt: i64 = 1,
    app: const u8[:] = "",
    error: const u8[:] = "",
}

struct DepthSample {
    depth: f32 = 0.0,
    limited: bool = false,
}

root struct AgentQueue {
    id_str: const u8[:] = "ops-agent-queue",
    title: const u8[:] = "Queue",
    queue_name: const u8[:] = "agent-jobs",
    workers_catalog: QueueWorker[>..] = [],
    concurrency: i64 = 4,
    min_concurrency: i64 = 1,
    max_concurrency: i64 = 6,
    jobs: QueueJob[>..] = [],
    done_total: i64 = 131,
    failed_total: i64 = 3,
    throughput_per_min: i64 = 77,
    wait_p95_secs: i64 = 13,
    backpressure: i64 = 8,
    depth_history: DepthSample[>..] = [],
    paused: bool = false,
    rate_limit_ticks: i64 = 0,
    lane_filter: i64 = 0,
    selected_idx: i64 = -1,
    urgent_added: i64 = 0,
    cancelled_mask: i64 = 0,
    promoted_mask: i64 = 0,
    loading: bool = false,
    empty: bool = false,
    started_at: f32 = 0.0,
}

fn kind_bg(k: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Llm => p.purple.with_alpha(if p.dark { 0.16 } else { 0.11 }),
        Tool => p.cyan.with_alpha(if p.dark { 0.14 } else { 0.10 }),
        Human => p.accent_soft,
        Agent => p.chip,
    }
}

fn kind_edge(k: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Llm => p.purple.with_alpha(0.36),
        Tool => p.cyan.with_alpha(0.34),
        Human => p.blue.with_alpha(0.34),
        Agent => p.line_strong,
    }
}

fn kind_ink(k: QueueJobKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Llm => p.purple,
        Tool => p.cyan,
        Human => p.accent_info,
        Agent => p.text,
    }
}

fn kind_label(ui: const kui_ui::Ui&, k: QueueJobKind) -> const u8[:] {
    match k {
        Llm => kui::tr(ui, "LLM call", "模型调用"),
        Tool => kui::tr(ui, "Tool call", "工具调用"),
        Agent => kui::tr(ui, "Sub-agent", "子智能体"),
        Human => kui::tr(ui, "Human check", "人工复核"),
    }
}

fn kind_icon(k: QueueJobKind) -> kui::ProIcon {
    match k {
        Llm => kui::ProIcon.Sparkles,
        Tool => kui::ProIcon.Database,
        Agent => kui::ProIcon.Bolt,
        Human => kui::ProIcon.User,
    }
}

fn format_one_dec(v: f32) -> u8[..24] {
    var out: u8[..24] = [];
    let tenths = (max(0.0, v) * 10.0 + 0.5) as i64;
    out.append(str(tenths / 10, ".", tenths % 10, "s"));
    out
}

fn bit_on(mask: i64, idx: i64) -> bool {
    if idx < 0 || idx >= 60 { return false; }
    ((mask >> idx) & 1) != 0
}

fn dl_fill_rect(dl: kui_ui::DrawList&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x, y));
    pb.line_to(kui_ui::point(x + w, y));
    pb.line_to(kui_ui::point(x + w, y + h));
    pb.line_to(kui_ui::point(x, y + h));
    pb.fill_into(dl, col);
}

fn populate_default_queue(aq: AgentQueue&, now_s: f32) {
    aq.workers_catalog.clear();
    aq.workers_catalog.push(QueueWorker { id: "w1", name: "Sonnet 5.5", provider: "claude" });
    aq.workers_catalog.push(QueueWorker { id: "w2", name: "GPT-6 Sol", provider: "openai" });
    aq.workers_catalog.push(QueueWorker { id: "w3", name: "Gemini 3.8 Flash", provider: "gemini" });
    aq.workers_catalog.push(QueueWorker { id: "w4", name: "Haiku 5", provider: "claude" });
    aq.workers_catalog.push(QueueWorker { id: "w5", name: "Codex Mini", provider: "openai" });
    aq.workers_catalog.push(QueueWorker { id: "w6", name: "Flash Lite", provider: "gemini" });

    let phase = if aq.paused || aq.rate_limit_ticks > 0 { 0.0 } else { max(0.0, now_s - aq.started_at) * 0.11 };
    let p0 = 0.25 + ((0.53 + phase) - floor(0.53 + phase)) * 0.72;
    let p1 = 0.18 + ((0.24 + phase * 0.85) - floor(0.24 + phase * 0.85)) * 0.78;
    let p2 = 0.15 + ((0.16 + phase * 1.15) - floor(0.16 + phase * 1.15)) * 0.80;
    let p3 = 0.22 + ((0.42 + phase * 0.92) - floor(0.42 + phase * 0.92)) * 0.75;

    aq.jobs.clear();
    aq.jobs.push(QueueJob {
        id: "j1", name: "Embed 240 docs · 4/5", name_zh: "向量化 240 篇文档 · 4/5",
        kind: QueueJobKind.Tool, status: QueueJobStatus.Running, priority: QueuePriority.Normal,
        worker_idx: 0, progress: p0, elapsed_secs: 1.3, attempt: 1, app: "notion", error: "",
    });
    aq.jobs.push(QueueJob {
        id: "j2", name: "Draft reply – Acme VIP", name_zh: "起草回复 – Acme VIP",
        kind: QueueJobKind.Llm, status: QueueJobStatus.Running, priority: QueuePriority.High,
        worker_idx: 1, progress: p1, elapsed_secs: 0.6, attempt: 1, app: "", error: "",
    });
    aq.jobs.push(QueueJob {
        id: "j3", name: "Update roadmap page", name_zh: "同步产品路线图页面",
        kind: QueueJobKind.Tool, status: QueueJobStatus.Running, priority: QueuePriority.Normal,
        worker_idx: 2, progress: p2, elapsed_secs: 0.4, attempt: 1, app: "linear", error: "",
    });
    aq.jobs.push(QueueJob {
        id: "j4", name: "Triage release alerts", name_zh: "分流线上发布告警",
        kind: QueueJobKind.Agent, status: QueueJobStatus.Running, priority: QueuePriority.Normal,
        worker_idx: 3, progress: p3, elapsed_secs: 1.1, attempt: 1, app: "slack", error: "",
    });
    aq.jobs.push(QueueJob {
        id: "j5", name: "Open PR #500", name_zh: "创建合并请求 PR #500",
        kind: QueueJobKind.Tool, status: QueueJobStatus.Queued, priority: QueuePriority.Normal,
        worker_idx: -1, progress: 0.0, elapsed_secs: 1.6, attempt: 1, app: "github", error: "",
    });
    aq.jobs.push(QueueJob {
        id: "j6", name: "Score lead – Tailspin", name_zh: "线索评分 – Tailspin",
        kind: QueueJobKind.Llm, status: QueueJobStatus.Queued, priority: QueuePriority.Normal,
        worker_idx: -1, progress: 0.0, elapsed_secs: 1.1, attempt: 2, app: "", error: "Upstream timeout after 2.0s; retrying",
    });
    aq.jobs.push(QueueJob {
        id: "j7", name: "Verify refund policy #503", name_zh: "复核退款策略 #503",
        kind: QueueJobKind.Human, status: QueueJobStatus.Queued, priority: QueuePriority.High,
        worker_idx: -1, progress: 0.0, elapsed_secs: 2.3, attempt: 1, app: "", error: "",
    });
    if aq.urgent_added >= 1 {
        aq.jobs.push(QueueJob {
            id: "urgent-504", name: "VIP escalation #504", name_zh: "VIP 紧急工单 #504",
            kind: QueueJobKind.Llm, status: QueueJobStatus.Queued, priority: QueuePriority.High,
            worker_idx: -1, progress: 0.0, elapsed_secs: 0.3, attempt: 1, app: "", error: "",
        });
    }
    if aq.urgent_added >= 2 {
        aq.jobs.push(QueueJob {
            id: "urgent-505", name: "VIP escalation #505", name_zh: "VIP 紧急工单 #505",
            kind: QueueJobKind.Llm, status: QueueJobStatus.Queued, priority: QueuePriority.High,
            worker_idx: -1, progress: 0.0, elapsed_secs: 0.1, attempt: 1, app: "", error: "",
        });
    }

    let n = aq.jobs.len;
    for i in 0..n {
        if bit_on(aq.promoted_mask, i) { aq.jobs[i].priority = QueuePriority.High; }
        if bit_on(aq.cancelled_mask, i) { aq.jobs[i].status = QueueJobStatus.Failed; aq.jobs[i].worker_idx = -1; }
    }
    for i in 0..n {
        if aq.jobs[i].status == QueueJobStatus.Running && aq.jobs[i].worker_idx >= aq.concurrency {
            aq.jobs[i].status = QueueJobStatus.Queued;
            aq.jobs[i].worker_idx = -1;
        }
    }
    if !aq.paused && aq.rate_limit_ticks == 0 {
        for w_i in 0..aq.concurrency {
            var occ = false;
            for j in 0..n {
                if aq.jobs[j].status == QueueJobStatus.Running && aq.jobs[j].worker_idx == w_i { occ = true; break; }
            }
            if !occ {
                for j in 0..n {
                    if aq.jobs[j].status == QueueJobStatus.Queued {
                        aq.jobs[j].status = QueueJobStatus.Running;
                        aq.jobs[j].worker_idx = w_i;
                        aq.jobs[j].progress = 0.28 + w_i * 0.08;
                        break;
                    }
                }
            }
        }
    }

    aq.depth_history.clear();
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
    for i in 0..26 {
        aq.depth_history.push(DepthSample { depth: vals[i], limited: lims[i] });
    }
    if aq.rate_limit_ticks > 0 {
        aq.depth_history.push(DepthSample { depth: 9.0, limited: true });
        aq.depth_history.push(DepthSample { depth: 12.0, limited: true });
    }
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

fn render_kpi_cell(ui: kui_ui::Ui&, label: const u8[:], val_str: const u8[:], suffix: const u8[:], val_col: kgpui::Hsla, left_bdr: bool, has_bar: bool, bar_frac: f32, bar_col: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    var cell = kui_ui::div(ui).flex_1().min_w(0.0).px_pad(14.0).flex_col().gap(3.0);
    if left_bdr { cell = cell.border_l_1().border_color(p.line); }
    var val_row = kui_ui::div(ui).flex_row().items_center().gap(3.0)
        .child(kui_ui::text_el(ui, val_str).text_size(16.0).font_medium().text_color(val_col).whitespace_nowrap());
    if suffix.len > 0 {
        val_row = val_row.child(kui_ui::text_el(ui, suffix).text_size(12.5).text_color(p.muted).whitespace_nowrap());
    }
    cell = cell
        .child(kui_ui::text_el(ui, label).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap())
        .child(val_row);
    if has_bar { cell = cell.child(kui::pro_spring_bar(ui, bar_frac, bar_col, 3.5)); }
    cell
}

fn render_job_chip(ui: kui_ui::Ui&, aq: AgentQueue&, job_idx: i64, in_worker: bool, limited: bool, base_eid: u64, card_bg: kgpui::Hsla, zh: bool, p: kui::ProPalette) -> kui_ui::El {
    let job = aq.jobs[job_idx];
    let chip_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "job"), job_idx);
    if ui.was_clicked(chip_eid) {
        if aq.selected_idx == job_idx { aq.selected_idx = -1; } else { aq.selected_idx = job_idx; }
    }
    let selected = aq.selected_idx == job_idx;
    let hov = ui.is_hovered(chip_eid);

    let k_bg = if in_worker && limited { p.amber_soft } else { kind_bg(job.kind, p) };
    let k_edge = if in_worker && limited { p.amber.with_alpha(0.42) } else { kind_edge(job.kind, p) };
    let k_ink = if in_worker && limited { p.amber_ink } else { kind_ink(job.kind, p) };

    let prog = if in_worker { clamp(job.progress, 0.0, 1.0) } else { 0.0 };
    let lead_icon = if job.app.len > 0 {
        kui::pro_app_tile(ui, job.app, 18.0)
    } else {
        kui_ui::div(ui).size(18.0).flex_none().rounded(4.5).bg(k_bg)
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kind_icon(job.kind), 11.0, k_ink))
    };

    let title_s: const u8[:] = if zh && job.name_zh.len > 0 { job.name_zh } else { job.name };
    let pct = (prog * 100.0 + 0.5) as i64;
    let wait_s = format_one_dec(job.elapsed_secs);

    var row = kui_ui::div(ui)
        .w_full().h(28.0).px_pad(6.5)
        .flex_row().items_center().gap(6.0)
        .child(lead_icon)
        .child(kui_ui::text_el(ui, title_s).flex_1().min_w(0.0).text_size(11.5).text_color(p.ink).truncate());

    if job.priority == QueuePriority.High {
        row = row.child(
            kui_ui::div(ui).size(15.0).flex_none().rounded(4.0).bg(p.amber_soft)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 9.5, p.amber_ink))
        );
    }
    if job.attempt > 1 {
        row = row.child(
            kui_ui::div(ui).h(15.0).px_pad(4.0).flex_none().rounded(4.0).bg(p.red_soft)
                .flex_row().items_center().gap(2.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 9.0, p.red_ink))
                .child(kui_ui::text_el(ui, str(job.attempt)).text_size(9.5).font_semibold().text_color(p.red_ink).whitespace_nowrap())
        );
    }
    if in_worker {
        row = row.child(kui_ui::text_el(ui, str(pct, "%")).text_size(11.0).font_medium().text_color(k_ink).whitespace_nowrap().flex_none());
    } else {
        row = row.child(kui_ui::text_el(ui, wait_s).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap().flex_none());
    }

    var box = kui_ui::div(ui)
        .id_u64(chip_eid)
        .w_full().h(28.0).relative().overflow_hidden().rounded(6.0)
        .bg(if hov { p.hover } else { card_bg })
        .border_1().border_color(if selected { k_ink } else { k_edge })
        .cursor_pointer();
    if in_worker {
        let fill_w = max(8.0, prog * 230.0);
        box = box.child(kui_ui::div(ui).absolute().left(0.0).top(0.0).w(fill_w).h(28.0).bg(k_bg));
    }
    box.child(row)
}

fn render(ui: kui_ui::Ui&, aq: AgentQueue&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(aq.id_str);
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let wash_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.03) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.022) };
    let wrap_w = clamp(ui.viewport_w - 40.0, 560.0, 760.0);
    let limited = aq.rate_limit_ticks > 0;

    let rl_eid = kui_ui::eid_child(base_eid, "rate-limit-btn");
    let pause_eid = kui_ui::eid_child(base_eid, "pause-queue-btn");
    let dec_eid = kui_ui::eid_child(base_eid, "worker-dec");
    let inc_eid = kui_ui::eid_child(base_eid, "worker-inc");

    if ui.was_clicked(rl_eid) {
        if aq.rate_limit_ticks > 0 { aq.rate_limit_ticks = 0; } else { aq.rate_limit_ticks = 10; }
    }
    if ui.was_clicked(pause_eid) { aq.paused = !aq.paused; }
    if ui.was_clicked(dec_eid) && aq.concurrency > aq.min_concurrency { aq.concurrency -= 1; }
    if ui.was_clicked(inc_eid) && aq.concurrency < aq.max_concurrency { aq.concurrency += 1; }

    let status_bg = if aq.paused { p.chip } else if limited { p.amber_soft } else { p.accent_soft };
    let status_fg = if aq.paused { p.muted } else if limited { p.amber_ink } else { p.accent_info };
    let status_lbl: const u8[:] = if aq.paused {
        kui::tr(ui, "Paused", "已暂停")
    } else if limited {
        kui::tr(ui, "Rate limited · 5s", "触发限流 · 5s")
    } else {
        kui::tr(ui, "Live", "实时")
    };

    let rl_hov = ui.is_hovered(rl_eid);
    let pause_hov = ui.is_hovered(pause_eid);
    let dec_hov = ui.is_hovered(dec_eid);
    let inc_hov = ui.is_hovered(inc_eid);

    let header = kui_ui::div(ui)
        .w_full().min_h(52.0).px_pad(16.0).py_pad(10.0)
        .border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, QUEUE_MARK_SVG, 16.0, 24.0, p.accent_info))
                .child(kui_ui::text_el(ui, aq.title).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, aq.queue_name).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(status_bg).flex_row().items_center().gap(5.0).flex_none()
                        .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(status_fg).flex_none())
                        .child(kui_ui::text_el(ui, status_lbl).text_size(11.5).font_medium().text_color(status_fg).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0).flex_none()
                .child(
                    kui_ui::div(ui)
                        .id_u64(rl_eid)
                        .h(28.0).px_pad(9.0).rounded(6.0)
                        .bg(if limited { p.amber_soft } else if rl_hov { p.hover } else { card_bg })
                        .border_1().border_color(if limited { p.amber.with_alpha(0.35) } else { p.line_strong })
                        .flex_row().items_center().gap(5.0).cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 13.0, if limited { p.amber_ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, if limited { kui::tr(ui, "Clear limit", "解除限流") } else { kui::tr(ui, "Rate limit", "模拟限流") }).text_size(12.0).font_medium().text_color(if limited { p.amber_ink } else { p.ink }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(pause_eid)
                        .h(28.0).px_pad(9.0).rounded(6.0)
                        .bg(if pause_hov { p.hover } else { card_bg })
                        .border_1().border_color(p.line_strong)
                        .flex_row().items_center().gap(5.0).cursor_pointer()
                        .child(kui::pro_icon(ui, if aq.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause }, 13.0, if aq.paused { p.accent_info } else { p.muted }))
                        .child(kui_ui::text_el(ui, if aq.paused { kui::tr(ui, "Resume", "恢复") } else { kui::tr(ui, "Pause", "暂停") }).text_size(12.0).font_medium().text_color(if aq.paused { p.accent_info } else { p.ink }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .h(28.0).pl(8.0).pr(3.0).rounded(6.0)
                        .bg(card_bg).border_1().border_color(p.line_strong)
                        .flex_row().items_center().gap(3.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workers", "并发")).text_size(11.5).text_color(p.muted).mr(2.0).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui).id_u64(dec_eid).size(22.0).rounded(4.5)
                                .bg(if dec_hov { p.hover } else { kgpui::transparent_black() })
                                .flex_row().items_center().justify_center().cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Minus, 12.0, if aq.concurrency <= aq.min_concurrency { p.faint } else { p.ink }))
                        )
                        .child(kui_ui::div(ui).min_w(18.0).flex_row().justify_center().child(kui_ui::text_el(ui, str(aq.concurrency)).text_size(12.5).font_semibold().text_color(p.strong)))
                        .child(
                            kui_ui::div(ui).id_u64(inc_eid).size(22.0).rounded(4.5)
                                .bg(if inc_hov { p.hover } else { kgpui::transparent_black() })
                                .flex_row().items_center().justify_center().cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.0, if aq.concurrency >= aq.max_concurrency { p.faint } else { p.ink }))
                        )
                )
        );

    var running_count: i64 = 0;
    var waiting_count: i64 = 0;
    var needs_you_count: i64 = 0;
    let jn = aq.jobs.len;
    for i in 0..jn {
        let j = aq.jobs[i];
        if j.status == QueueJobStatus.Running { running_count += 1; }
        else if j.status == QueueJobStatus.Queued {
            waiting_count += 1;
            if j.kind == QueueJobKind.Human || j.priority == QueuePriority.High { needs_you_count += 1; }
        }
    }
    let over_bp = waiting_count >= aq.backpressure;
    let run_f: f32 = running_count;
    let conc_f: f32 = max(1, aq.concurrency);
    let util_ratio: f32 = clamp(run_f / conc_f, 0.0, 1.0);
    let smooth_util = slide_f32(ui, kui_ui::eid_child(base_eid, "util"), util_ratio, 0.25);
    let tput = if aq.paused || limited { 0 } else { 18 * aq.concurrency + 5 };
    let wait_p95 = if limited { 26 } else { clamp(8 + waiting_count * 2, 6, 28) };

    let stats_strip = kui_ui::div(ui)
        .w_full().py_pad(11.0).border_b_1().border_color(p.line)
        .flex_row().items_center()
        .child(render_kpi_cell(ui, kui::tr(ui, "WAITING", "排队等待"), str(waiting_count), "", if over_bp { p.amber_ink } else { p.strong }, false, false, 0.0, p.accent_info, p))
        .child(render_kpi_cell(ui, kui::tr(ui, "RUNNING", "正在执行"), str(running_count), str("/ ", aq.concurrency), p.strong, true, true, smooth_util, if limited { p.amber } else { p.accent_info }, p))
        .child(render_kpi_cell(ui, kui::tr(ui, "THROUGHPUT", "吞吐速率"), str(tput), kui::tr(ui, "/min", "/分钟"), p.strong, true, false, 0.0, p.accent_info, p))
        .child(render_kpi_cell(ui, kui::tr(ui, "WAIT P95", "P95 等待"), str(wait_p95), "s", if limited { p.amber_ink } else { p.strong }, true, false, 0.0, p.accent_info, p));

    let pill_fill = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.11) } else { kui_ui::rgb(0xffffff) };
    var filter_strip = kui_ui::div(ui)
        .h(28.0).p(2.5).rounded(7.5)
        .bg(wash_bg).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0);
    for ti in 0..4 {
        let teid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ltab"), ti);
        if ui.was_clicked(teid) { aq.lane_filter = ti; }
        let is_sel = aq.lane_filter == ti;
        var tbuf: u8[..48] = [];
        if ti == 0 { tbuf.append(kui::tr(ui, "All lanes", "全部泳道")); }
        else if ti == 1 { tbuf.append(str(kui::tr(ui, "Needs you", "待关注"), " · ", needs_you_count)); }
        else if ti == 2 { tbuf.append(str(kui::tr(ui, "Running", "运行中"), " · ", running_count)); }
        else { tbuf.append(str(kui::tr(ui, "Done", "已完成"), " · ", aq.done_total)); }
        var t_txt = kui_ui::text_el(ui, tbuf).text_size(11.0).text_color(if is_sel { p.strong } else { p.muted }).whitespace_nowrap();
        if is_sel { t_txt = t_txt.font_semibold(); } else { t_txt = t_txt.font_medium(); }
        filter_strip = filter_strip.child(
            kui_ui::div(ui)
                .id_u64(teid)
                .h(22.0).px_pad(9.0).rounded(5.5)
                .bg(if is_sel { pill_fill } else { kgpui::transparent_black() })
                .border_1().border_color(if is_sel { p.line_strong } else { kgpui::transparent_black() })
                .flex_row().items_center().cursor_pointer()
                .child(t_txt)
        );
    }

    let urg_eid = kui_ui::eid_child(base_eid, "enqueue-high-btn");
    if ui.was_clicked(urg_eid) && aq.urgent_added < 2 { aq.urgent_added += 1; }
    let urg_hov = ui.is_hovered(urg_eid);

    var queue_stack = kui_ui::div(ui)
        .w_full().min_h(148.0).p(6.0).rounded(8.0)
        .bg(wash_bg).border_1().border_color(p.line)
        .flex_col().gap(5.0);
    var shown_q: i64 = 0;
    var total_vis_q: i64 = 0;
    for i in 0..jn {
        let j = aq.jobs[i];
        if j.status != QueueJobStatus.Queued { continue; }
        if aq.lane_filter == 1 && j.kind != QueueJobKind.Human && j.priority != QueuePriority.High { continue; }
        total_vis_q += 1;
        if shown_q < 4 {
            queue_stack = queue_stack.child(render_job_chip(ui, aq, i, false, limited, base_eid, card_bg, zh, p));
            shown_q += 1;
        }
    }
    if total_vis_q == 0 {
        queue_stack = queue_stack.justify_center().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "No jobs waiting", "无积压任务")).text_size(11.5).text_color(p.faint));
    } else if total_vis_q > 4 {
        queue_stack = queue_stack.child(
            kui_ui::div(ui).w_full().h(22.0).px_pad(8.0).rounded(5.0).bg(p.chip)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str("+", total_vis_q - 4, " ", kui::tr(ui, "more waiting", "项排队中"))).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }

    let q_col_w: f32 = if wrap_w < 680.0 { 184.0 } else { 220.0 };
    let queue_col = kui_ui::div(ui)
        .w(q_col_w).flex_none().flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "QUEUE", "待处理队列")).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(total_vis_q)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(urg_eid)
                        .h(20.0).px_pad(6.0).rounded(4.5).bg(if urg_hov { p.hover } else { p.chip })
                        .flex_row().items_center().gap(3.0).cursor_pointer().flex_none()
                        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Urgent", "高优")).text_size(10.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        )
        .child(queue_stack);

    var slots_stack = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    let wn = min(aq.concurrency, aq.workers_catalog.len);
    for wi in 0..wn {
        let wk = aq.workers_catalog[wi];
        let mark = if wk.provider.len > 0 {
            kui::pro_app_tile(ui, wk.provider, 22.0)
        } else {
            kui::pro_agent_avatar(ui, wk.id, 22.0)
        };
        var found_j: i64 = -1;
        for ji in 0..jn {
            if aq.jobs[ji].status == QueueJobStatus.Running && aq.jobs[ji].worker_idx == wi { found_j = ji; break; }
        }
        let slot_right = if found_j >= 0 {
            render_job_chip(ui, aq, found_j, true, limited, base_eid, card_bg, zh, p)
        } else {
            kui_ui::div(ui)
                .w_full().h(28.0).px_pad(10.0).rounded(6.0).border_1().border_color(p.line_soft)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Idle slot", "空闲槽位")).text_size(11.5).text_color(p.faint).whitespace_nowrap())
        };
        let w_name_w: f32 = if wrap_w < 680.0 { 108.0 } else { 136.0 };
        slots_stack = slots_stack.child(
            kui_ui::div(ui)
                .w_full().h(36.0).px_pad(7.0).rounded(8.0)
                .bg(wash_bg).border_1().border_color(p.line)
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).w(w_name_w).flex_none().flex_row().items_center().gap(6.0)
                        .child(mark)
                        .child(kui_ui::text_el(ui, wk.name).flex_1().min_w(0.0).text_size(12.0).font_medium().text_color(p.strong).truncate())
                )
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(slot_right))
        );
    }

    let workers_col = kui_ui::div(ui)
        .flex_1().min_w(0.0).flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "WORKERS", "并发工作槽")).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(running_count)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str("/ ", aq.concurrency)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(kui_ui::div(ui).w(68.0).flex_none().child(kui::pro_spring_bar(ui, smooth_util, if limited { p.amber } else { p.accent_info }, 4.5)))
        )
        .child(slots_stack);

    let done_bin_eid = kui_ui::eid_child(base_eid, "bin-done");
    if ui.was_clicked(done_bin_eid) {
        if aq.lane_filter == 3 { aq.lane_filter = 0; } else { aq.lane_filter = 3; }
    }
    let bins_col = kui_ui::div(ui)
        .w(98.0).flex_none().pt(23.0).flex_col().gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(done_bin_eid)
                .w_full().h(70.0).p(10.0).rounded(8.0)
                .bg(wash_bg).border_1().border_color(if aq.lane_filter == 3 { p.green_ink.with_alpha(0.50) } else { p.line })
                .flex_col().justify_between().cursor_pointer()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "DONE", "已完成")).text_size(10.5).font_semibold().text_color(p.green_ink).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, str(aq.done_total)).text_size(19.0).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .w_full().h(70.0).p(10.0).rounded(8.0)
                .bg(wash_bg).border_1().border_color(p.line)
                .flex_col().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(
                            kui_ui::div(ui).size(18.0).rounded(5.0).bg(p.red_soft).flex_none()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.5, p.red_ink))
                        )
                        .child(kui_ui::text_el(ui, kui::tr(ui, "FAILED", "已失败")).text_size(10.5).font_semibold().text_color(p.red_ink).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, str(aq.failed_total)).text_size(19.0).font_medium().text_color(p.red_ink).whitespace_nowrap())
        );

    let flow_area = kui_ui::div(ui)
        .w_full().p(16.0).border_b_1().border_color(p.line)
        .flex_col().gap(12.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().child(filter_strip))
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0)
                .child(queue_col)
                .child(workers_col)
                .child(bins_col)
        );

    var shell = kui_ui::div(ui)
        .w(wrap_w).rounded(12.0)
        .bg(card_bg).border_1().border_color(p.line).overflow_hidden()
        .flex_col()
        .child(header)
        .child(stats_strip)
        .child(flow_area);

    if aq.selected_idx >= 0 && aq.selected_idx < jn && aq.jobs[aq.selected_idx].status != QueueJobStatus.Failed {
        let sj = aq.jobs[aq.selected_idx];
        let k_bg = kind_bg(sj.kind, p);
        let k_ink = kind_ink(sj.kind, p);
        let sj_title: const u8[:] = if zh && sj.name_zh.len > 0 { sj.name_zh } else { sj.name };
        let prom_eid = kui_ui::eid_child(base_eid, "promote-job-btn");
        let canc_eid = kui_ui::eid_child(base_eid, "cancel-job-btn");
        let close_eid = kui_ui::eid_child(base_eid, "close-insp-btn");
        if ui.was_clicked(prom_eid) { aq.promoted_mask = aq.promoted_mask | (1 << aq.selected_idx); }
        if ui.was_clicked(canc_eid) { aq.cancelled_mask = aq.cancelled_mask | (1 << aq.selected_idx); aq.failed_total += 1; aq.selected_idx = -1; }
        if ui.was_clicked(close_eid) { aq.selected_idx = -1; }

        var acts = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
        if sj.status == QueueJobStatus.Queued && sj.priority != QueuePriority.High {
            acts = acts.child(
                kui_ui::div(ui).id_u64(prom_eid).h(26.0).px_pad(9.0).rounded(6.0)
                    .bg(card_bg).border_1().border_color(p.line_strong)
                    .flex_row().items_center().gap(4.0).cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 11.5, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Move to front", "移至队首")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        acts = acts
            .child(
                kui_ui::div(ui).id_u64(canc_eid).h(26.0).px_pad(9.0).rounded(6.0)
                    .bg(p.red_soft).border_1().border_color(p.red.with_alpha(0.32))
                    .flex_row().items_center().gap(4.0).cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, p.red_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel job", "取消任务")).text_size(11.5).font_medium().text_color(p.red_ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(close_eid).size(26.0).rounded(6.0)
                    .bg(if ui.is_hovered(close_eid) { p.hover } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center().cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
            );

        var left_meta = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
            .child(
                kui_ui::div(ui).size(24.0).rounded(6.0).bg(k_bg).flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kind_icon(sj.kind), 13.0, k_ink))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, sj_title).text_size(12.5).font_semibold().text_color(p.strong).truncate())
                    .child(kui_ui::text_el(ui, str(kind_label(ui, sj.kind), " · ", kui::tr(ui, "Attempt", "尝试"), " #", sj.attempt)).text_size(11.5).text_color(p.muted).truncate())
            );
        if sj.error.len > 0 {
            left_meta = left_meta.child(
                kui_ui::div(ui).max_w(220.0).px_pad(7.5).py_pad(3.0).rounded(5.0).bg(p.red_soft).overflow_hidden()
                    .child(kui_ui::text_el(ui, sj.error).text_size(11.0).text_color(p.red_ink).truncate())
            );
        }

        var insp = kui_ui::div(ui)
            .w_full().px_pad(16.0).py_pad(10.0)
            .border_b_1().border_color(p.line).bg(p.subtle)
            .flex_col().gap(8.0)
            .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0).child(left_meta).child(acts));
        if sj.status == QueueJobStatus.Running {
            insp = insp.child(kui::pro_spring_bar(ui, sj.progress, k_ink, 4.0));
        }
        shell = shell.child(insp);
    }

    // Bottom Queue Depth Area Chart (`PathBuilder`)
    var peak: f32 = waiting_count * 1.0;
    let sn = aq.depth_history.len;
    for i in 0..sn {
        if aq.depth_history[i].depth > peak { peak = aq.depth_history[i].depth; }
    }
    let y_max: f32 = max(16.0, ceil(max(peak, aq.backpressure + 4.0) / 4.0) * 4.0);
    let bp_ratio = clamp(aq.backpressure / y_max, 0.08, 0.92);
    let plot_w = max(200.0, wrap_w - 64.0);
    let plot_h: f32 = 108.0;

    let depth_stroke = p.purple;
    let depth_fill = p.purple.with_alpha(if p.dark { 0.18 } else { 0.14 });
    let warn_band = p.amber.with_alpha(if p.dark { 0.11 } else { 0.09 });
    let grid_line = p.line;
    let bp_line = p.faint;

    var dl = kui_ui::DrawList { .. };
    dl_fill_rect(dl, 0.0, 0.0, plot_w, 1.0, grid_line);
    dl_fill_rect(dl, 0.0, plot_h - 1.0, plot_w, 1.0, grid_line);

    if sn >= 2 {
        let step_w = plot_w / (sn - 1);
        var band_s: i64 = -1;
        for i in 0..sn {
            let lim = aq.depth_history[i].limited;
            if lim && band_s < 0 { band_s = i; }
            else if !lim && band_s >= 0 {
                let x0 = band_s * step_w;
                let x1 = i * step_w;
                dl_fill_rect(dl, x0, 0.0, max(3.0, x1 - x0), plot_h, warn_band);
                band_s = -1;
            }
        }
        if band_s >= 0 {
            let x0 = band_s * step_w;
            dl_fill_rect(dl, x0, 0.0, max(3.0, plot_w - x0), plot_h, warn_band);
        }

        let bp_y = plot_h - bp_ratio * plot_h;
        var dx: f32 = 0.0;
        while dx < plot_w {
            let dw = min(4.0, plot_w - dx);
            dl_fill_rect(dl, dx, bp_y, dw, 1.0, bp_line);
            dx += 8.0;
        }

        var area_pb = kui_ui::PathBuilder { .. };
        var line_pb = kui_ui::PathBuilder { .. };
        var last_x: f32 = 0.0;
        var last_y: f32 = plot_h;
        for i in 0..sn {
            let tx = i / (sn - 1.0);
            let ty = 1.0 - clamp(aq.depth_history[i].depth / y_max, 0.0, 1.0);
            let px_x = tx * plot_w;
            let px_y = 3.0 + ty * (plot_h - 6.0);
            last_x = px_x;
            last_y = px_y;
            if i == 0 {
                area_pb.move_to(kui_ui::point(px_x, plot_h));
                area_pb.line_to(kui_ui::point(px_x, px_y));
                line_pb.move_to(kui_ui::point(px_x, px_y));
            } else {
                area_pb.line_to(kui_ui::point(px_x, px_y));
                line_pb.line_to(kui_ui::point(px_x, px_y));
            }
            if i == sn - 1 {
                area_pb.line_to(kui_ui::point(px_x, plot_h));
                area_pb.line_to(kui_ui::point(0.0, plot_h));
            }
        }
        area_pb.fill_into(dl, depth_fill);
        line_pb.stroke_into(dl, 1.75, depth_stroke, true);

        var dot_bg = kui_ui::PathBuilder { .. };
        dot_bg.add_circle(last_x, last_y, 3.8, 16);
        dot_bg.fill_into(dl, card_bg);
        var dot_fg = kui_ui::PathBuilder { .. };
        dot_fg.add_circle(last_x, last_y, 2.5, 16);
        dot_fg.fill_into(dl, depth_stroke);
    }

    let bp_top_px = clamp(plot_h - bp_ratio * plot_h - 6.0, 14.0, plot_h - 18.0);
    let chart_area = kui_ui::div(ui)
        .w_full().px_pad(16.0).py_pad(12.0).flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "QUEUE DEPTH", "队列积压深度")).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(12.0).flex_none()
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(3.5)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Peak", "峰值")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, str((peak + 0.5) as i64)).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Backpressure", "背压阈值"), " ", aq.backpressure)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                .child(
                    kui_ui::div(ui).w(22.0).h(plot_h).relative().flex_none()
                        .child(kui_ui::div(ui).absolute().top(0.0).right(0.0).child(kui_ui::text_el(ui, str(y_max as i64)).text_size(11.0).text_color(p.muted).whitespace_nowrap()))
                        .child(kui_ui::div(ui).absolute().top(bp_top_px).right(0.0).child(kui_ui::text_el(ui, str(aq.backpressure)).text_size(11.0).text_color(p.amber_ink).whitespace_nowrap()))
                        .child(kui_ui::div(ui).absolute().top(plot_h - 13.0).right(0.0).child(kui_ui::text_el(ui, "0").text_size(11.0).text_color(p.muted).whitespace_nowrap()))
                )
                .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices))
        )
        .child(
            kui_ui::div(ui).w_full().pl(30.0).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "96s ago", "96秒前")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "now", "现在")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );

    shell = shell.child(chart_area);

    kui_ui::div(ui).id_u64(base_eid).w_full().flex_col().items_center().child(shell)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo_agent_queue_state");
    let sid2 = kui_ui::eid_hash("demo_agent_queue_state2");
    let now_s = kui_ui::now_secs() as f32;
    var conc: i64 = 4;
    var flags: i64 = 0;
    var sel_idx: i64 = -1;
    var canc_mask: i64 = 0;
    var prom_mask: i64 = 0;
    var started_at: f32 = 0.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 4;
            r.scroll_y = -1.0;
            r.scroll_x = 0.0;
            r.float_val = 0.0;
        }
        conc = r.int_val & 15;
        flags = (r.int_val >> 4) & 255;
        sel_idx = r.scroll_y as i64;
        canc_mask = r.scroll_x as i64;
        prom_mask = r.float_val as i64;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.float_val = now_s;
        }
        started_at = r2.float_val;
    }

    var aq = AgentQueue {
        id_str: "ops-agent-queue",
        title: "Queue",
        queue_name: "agent-jobs",
        concurrency: conc,
        done_total: 131,
        failed_total: 3,
        backpressure: 8,
        paused: (flags & 1) != 0,
        rate_limit_ticks: if (flags & 2) != 0 { 10 } else { 0 },
        lane_filter: (flags >> 2) & 3,
        urgent_added: (flags >> 4) & 3,
        selected_idx: sel_idx,
        cancelled_mask: canc_mask,
        promoted_mask: prom_mask,
        started_at: started_at,
        ..
    };
    populate_default_queue(aq, now_s);

    let el = render(ui, aq);

    {
        let r .= ui.state_of(sid);
        let next_flags = (if aq.paused { 1 } else { 0 })
            | (if aq.rate_limit_ticks > 0 { 2 } else { 0 })
            | ((aq.lane_filter & 3) << 2)
            | ((aq.urgent_added & 3) << 4);
        r.int_val = (aq.concurrency & 15) | (next_flags << 4);
        r.scroll_y = aq.selected_idx * 1.0;
        r.scroll_x = aq.cancelled_mask * 1.0;
        r.float_val = aq.promoted_mask * 1.0;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.float_val = aq.started_at;
    }

    el
}
