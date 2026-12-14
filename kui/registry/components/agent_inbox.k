// AgentInbox — Calm unified inbox of background agent tasks with filter counts, step timelines, and Board/List views.
// Based on KUI registry/src/components/agent_inbox.rs.

namespace kui_agent_inbox;

import std;
import kgpui;
import engine.motion;
import engine.text;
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

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"/><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"/>";
let BOARD_ICON_SVG: const u8[:] = "<rect x=\"1.8\" y=\"2.2\" width=\"3.2\" height=\"9.6\" rx=\"1\" stroke=\"currentColor\" stroke-width=\"1.25\" fill=\"none\"/><rect x=\"8.9\" y=\"2.2\" width=\"3.2\" height=\"6.4\" rx=\"1\" stroke=\"currentColor\" stroke-width=\"1.25\" fill=\"none\"/>";
let LIST_ICON_SVG: const u8[:] = "<path d=\"M2.2 3.6h9.6M2.2 7h9.6M2.2 10.4h9.6\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linecap=\"round\" fill=\"none\"/>";
let SPIN_RING_SVG: const u8[:] = "<circle cx=\"6\" cy=\"6\" r=\"4.5\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"1.6\" fill=\"none\"/><path d=\"M6 1.5A4.5 4.5 0 0 1 10.5 6\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linecap=\"round\" fill=\"none\"/>";
let WRENCH_TINY_SVG: const u8[:] = "<path d=\"M7.6 1.6a2.6 2.6 0 0 0-2.4 3.5L1.7 8.6a1.1 1.1 0 0 0 1.6 1.6l3.5-3.5a2.6 2.6 0 0 0 3.5-2.4l-1.5 1.1-1.5-.4-.4-1.5 1.1-1.5c-.1 0-.3-.4-.4-.4Z\" stroke=\"currentColor\" stroke-width=\"1.15\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SEARCH_TINY_SVG: const u8[:] = "<circle cx=\"5.2\" cy=\"5.2\" r=\"3.3\" stroke=\"currentColor\" stroke-width=\"1.15\" fill=\"none\"/><path d=\"m7.7 7.7 2.6 2.6\" stroke=\"currentColor\" stroke-width=\"1.15\" stroke-linecap=\"round\" fill=\"none\"/>";

enum AgentInboxFilter {
    All,
    NeedsYou,
    Running,
    Done,
}

enum AgentInboxView {
    List,
    Board,
}

enum AgentTaskStatus {
    Running,
    Waiting,
    Failed,
    Done,
}

enum AgentInboxEvent {
    None,
    FilterChanged,
    ViewChanged,
    ExpandedChanged,
    Approve,
    Reject,
    Retry,
    Open,
    HeaderAction,
}

struct AgentTaskStep {
    task_idx: i64 = 0,
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    time: const u8[:] = "",
    time_zh: const u8[:] = "",
}

struct AgentTask {
    id: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    description: const u8[:] = "",
    description_zh: const u8[:] = "",
    agent: const u8[:] = "",
    status: AgentTaskStatus = AgentTaskStatus.Running,
    elapsed_secs: i64 = 0,
    sources: i64 = 0,
    tools: i64 = 0,
    archived: bool = false,
    reset_at: f64 = -1.0,
    entering: f64 = -1.0,
    completed: f64 = -1.0,
    index_key: u8[..32] = [],
}


struct AgentInbox {
    id_str: const u8[:] = "background-agent-inbox",
    title: const u8[:] = "", header: const u8[:] = "",
    tasks: AgentTask[..64] = [], steps: AgentTaskStep[..512] = [],
    filter: AgentInboxFilter = AgentInboxFilter.All, view: AgentInboxView = AgentInboxView.Board,
    open_idx: i64 = 0, show_done: bool = true, spawned_count: i64 = 0,
    loading: bool = false, empty: bool = false, started: f64 = -1.0,
    timer: kui::ProToastTimer = kui::ProToastTimer {}, toast: u8[..1024] = [],
    event: AgentInboxEvent = AgentInboxEvent.None, target_idx: i64 = -1,
}
fn task_group(s: AgentTaskStatus) -> i64 {
    match s {
        Waiting => 0,
        Failed => 0,
        Running => 1,
        Done => 2,
    }
}

fn task_status_word(ui: const kui_ui::Ui&, s: AgentTaskStatus) -> const u8[:] {
    match s {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Waiting", "待确认"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

fn format_elapsed_clock(secs: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if secs < 60 {
        out.append(str(secs, "s"));
    } else if secs < 3600 {
        let m = secs / 60;
        let rem = secs % 60;
        out.append(str(m, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    } else {
        let h = secs / 3600;
        let m = (secs % 3600) / 60;
        out.append(str(h, "h "));
        if m < 10 { out.push('0'); }
        out.append(str(m, "m"));
    }
    out
}

fn populate_default_inbox(ai: AgentInbox&) {
    ai.tasks.resize(0);
    ai.steps.resize(0);

    // 0: migrate
    ai.tasks.push(AgentTask {
        id: "migrate", title: "Migrate users table", title_zh: "迁移用户核心表",
        description: "Split users into accounts and profiles on Postgres 17. The dry run on staging passed.",
        description_zh: "在 Postgres 17 上将 users 拆分为账户与档案表，预发环境演练已零错通过。",
        agent: "Claude Opus 4.6", status: AgentTaskStatus.Waiting,
        elapsed_secs: 359, sources: 9, tools: 14,
    });
    ai.steps.push(AgentTaskStep { task_idx: 0, label: "Backed up schema & foreign-key constraints", label_zh: "备份表结构与外键约束", time: "4m ago", time_zh: "4 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 0, label: "Dry run on staging – no errors across 48k rows", label_zh: "预发环境演练完成（4.8 万行零报错）", time: "2m ago", time_zh: "2 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 0, label: "Wants to run migration on production cluster", label_zh: "请求在生产集群执行正式迁移", time: "1m ago", time_zh: "1 分钟前" });

    // 1: crm
    ai.tasks.push(AgentTask {
        id: "crm", title: "Clean up CRM contacts", title_zh: "清理 CRM 重复联系人",
        description: "Matched 1,312 likely duplicates, then the merge hit the API rate limit.",
        description_zh: "已匹配 1,312 组疑似重复联系人，批量合并时触发 API 速率限制。",
        agent: "Claude Sonnet 4.6", status: AgentTaskStatus.Failed,
        elapsed_secs: 194, sources: 2, tools: 6,
    });
    ai.steps.push(AgentTaskStep { task_idx: 1, label: "Indexed 14,200 HubSpot contact records", label_zh: "扫描 14,200 条 HubSpot 联系人档案", time: "3m ago", time_zh: "3 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 1, label: "429 Too Many Requests on merge batch #4", label_zh: "第 4 批合并请求返回 HTTP 429 限流", time: "just now", time_zh: "刚刚" });

    // 2: webhooks
    ai.tasks.push(AgentTask {
        id: "webhooks", title: "Review billing webhooks", title_zh: "审查账单 Webhook",
        description: "Billing webhooks: reading the diff and the test run, writing inline PR comments.",
        description_zh: "正在阅读计费回调变更集与测试日志，并撰写行内审查建议。",
        agent: "Claude Sonnet 4.6", status: AgentTaskStatus.Running,
        elapsed_secs: 142, sources: 5, tools: 8,
    });
    ai.steps.push(AgentTaskStep { task_idx: 2, label: "Checked out PR #489 diff (9 files)", label_zh: "拉取 PR #489 变更（9 个文件）", time: "2m ago", time_zh: "2 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 2, label: "Writing idempotency comment on stripe_webhook.rs…", label_zh: "正在为 stripe_webhook.rs 补充幂等校验批注…", time: "now", time_zh: "当前" });

    // 3: notes
    ai.tasks.push(AgentTask {
        id: "notes", title: "Release notes v2.4", title_zh: "整理 v2.4 发布说明",
        description: "Grouping 23 merged pull requests into features and fixes.",
        description_zh: "正在将 23 个已合并拉取请求归类为新特性与问题修复。",
        agent: "GPT-5", status: AgentTaskStatus.Running,
        elapsed_secs: 84, sources: 23, tools: 4,
    });
    ai.steps.push(AgentTaskStep { task_idx: 3, label: "Fetched 23 merged PRs since v2.3.0", label_zh: "汇总自 v2.3.0 以来的 23 个 PR", time: "1m ago", time_zh: "1 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 3, label: "Drafting customer-facing highlights…", label_zh: "正在生成面向用户的更新摘要…", time: "now", time_zh: "当前" });

    // 4: digest
    ai.tasks.push(AgentTask {
        id: "digest", title: "Weekly metrics digest", title_zh: "生成周度核心指标简报",
        description: "Pulled numbers from three dashboards and posted the summary to #metrics.",
        description_zh: "已汇总三张业务看板指标并将周报发布至 #metrics 频道。",
        agent: "Claude Haiku 4.5", status: AgentTaskStatus.Done,
        elapsed_secs: 252, sources: 3, tools: 7,
    });
    ai.steps.push(AgentTaskStep { task_idx: 4, label: "Queried revenue, activation, and retention", label_zh: "拉取营收、激活与留存指标", time: "18m ago", time_zh: "18 分钟前" });
    ai.steps.push(AgentTaskStep { task_idx: 4, label: "Posted formatted summary to #metrics", label_zh: "已推送排版摘要至 #metrics", time: "14m ago", time_zh: "14 分钟前" });

}

fn new(id: const u8[:] = "background-agent-inbox") -> AgentInbox {
    var ai = AgentInbox {id_str:id};
    ai.populate_default_inbox();
    ai
}
fn with_title(ai: AgentInbox, title: const u8[:]) -> AgentInbox { AgentInbox {title:title,..ai} }
fn with_tasks(ai: AgentInbox, tasks: AgentTask[..64], steps: AgentTaskStep[..512] = []) -> AgentInbox {
    AgentInbox {tasks:tasks,steps:steps,open_idx:-1,spawned_count:0,..ai}
}
fn with_open_id(ai: AgentInbox, id: const u8[:]) -> AgentInbox {
    for i in 0..ai.tasks.len { if ai.tasks[i].id == id { return AgentInbox {open_idx:i,..ai}; } }
    AgentInbox {open_idx:-1,..ai}
}
fn with_header_action(ai: AgentInbox, title: const u8[:]) -> AgentInbox { AgentInbox {header:title,..ai} }
fn with_default_filter(ai: AgentInbox, f: AgentInboxFilter) -> AgentInbox { AgentInbox {filter:f,..ai} }
fn with_default_view(ai: AgentInbox, v: AgentInboxView) -> AgentInbox { AgentInbox {view:v,..ai} }
fn with_loading(ai: AgentInbox, on: bool) -> AgentInbox { AgentInbox {loading:on,..ai} }
fn with_empty(ai: AgentInbox, on: bool) -> AgentInbox { AgentInbox {empty:on,..ai} }
fn task_id(t: const AgentTask&) -> const u8[:] { if t.index_key.len > 0 {t.index_key[..]} else {t.id} }
fn step(ai: AgentInbox&, ti: i64, en: const u8[:], zh: const u8[:], now: bool = false) {
    if ai.steps.len == 512 {
        for i in 1..512 { ai.steps[i-1] = ai.steps[i]; }
        ai.steps.resize(511);
    }
    ai.steps.push(AgentTaskStep {task_idx:ti,label:en,label_zh:zh,time:if now {"now"} else {"just now"},time_zh:if now {"当前"} else {"刚刚"}});
}
fn notify(ai: AgentInbox&, message: const u8[:]) {
    ai.toast.resize(0);
    ai.toast.append(message[..min(message.len,1024)]);
    ai.timer = kui::ProToastTimer {started:kui_ui::now_secs()};
}
fn spawn_queued_task(ai: AgentInbox&, ui: kui_ui::Ui&) {
    if ai.tasks.len >= 64 { ai.notify(kui::tr(ui,"Queue full","队列已满")); return; }
    let preset = ai.spawned_count % 3;
    ai.spawned_count += 1;
    let now = kui_ui::now_secs();
    var t = if preset == 0 {
        AgentTask {
            title: "Audit dependency advisories", title_zh: "审计依赖安全通告",
            description: "Scanning Cargo.lock against RustSec advisory database and preparing patch diff.",
            description_zh: "正在对照 RustSec 通告库扫描 Cargo.lock 并生成最小升级补丁。",
            agent: "Claude Sonnet 4.6", status: AgentTaskStatus.Running,
            elapsed_secs: 1, sources: 3, tools: 2,
        }
    } else if preset == 1 {
        AgentTask {
            title: "Backfill search embeddings", title_zh: "回填知识库向量索引",
            description: "Batching 2,400 updated docs through embedding worker with rate-limit guard.",
            description_zh: "正在按限流配额分批为 2,400 篇更新文档生成向量索引。",
            agent: "GPT-5", status: AgentTaskStatus.Running,
            elapsed_secs: 1, sources: 3, tools: 2,
        }
    } else {
        AgentTask {
            title: "Verify staging smoke suite", title_zh: "验证预发冒烟测试集",
            description: "Running headless WASM & native parity checks before tagging release.",
            description_zh: "正在执行预发环境双端一致性回归检查。",
            agent: "Claude Opus 4.6", status: AgentTaskStatus.Running,
            elapsed_secs: 1, sources: 3, tools: 2,
        }

    };
    t.index_key.append(str("queued-",ai.spawned_count));
    t.entering = now;
    t.reset_at = now;
    let ti = ai.tasks.len;
    ai.tasks.push(t);
    ai.step(ti,"Initialized sandbox & fetched context","已初始化沙箱并拉取上下文",true);
    ai.notify(kui::tr(ui,"Queued background run","已加入后台运行队列"));
}
fn live_elapsed(ai: const AgentInbox&, ti: i64, reduced: bool) -> i64 {
    let t = ai.tasks[ti];
    if reduced || (t.status != AgentTaskStatus.Running && t.status != AgentTaskStatus.Waiting) { return t.elapsed_secs; }
    let start = if t.reset_at < 0.0 {ai.started} else {t.reset_at};
    t.elapsed_secs + (max(0.0,kui_ui::now_secs()-start) as i64)
}
fn expand(ai: AgentInbox&, i: i64) {
    ai.open_idx = i;
    ai.event = AgentInboxEvent.ExpandedChanged;
    ai.target_idx = i;
}
fn apply_action(ai: AgentInbox&, ui: kui_ui::Ui&, ti: i64, second: bool) {
    if ti < 0 || ti >= ai.tasks.len || ai.tasks[ti].archived { return; }
    let status = ai.tasks[ti].status;
    ai.target_idx = ti;
    if status == AgentTaskStatus.Waiting {
        if second {
            ai.tasks[ti].status = AgentTaskStatus.Running;
            ai.step(ti,"Approved — running on production","已批准 — 正在生产环境执行");
            ai.notify(kui::tr(ui,"Approved — moved to Running","已批准并移入运行中"));
            ai.event = AgentInboxEvent.Approve;
        } else {
            ai.tasks[ti].status = AgentTaskStatus.Failed;
            ai.step(ti,"Rejected by operator","已被操作员拒绝");
            ai.notify(kui::tr(ui,"Rejected task","已拒绝该任务"));
            ai.event = AgentInboxEvent.Reject;
        }
    } else if second && status == AgentTaskStatus.Failed {
        ai.tasks[ti].status = AgentTaskStatus.Running;
        ai.tasks[ti].elapsed_secs = 0;
        ai.tasks[ti].reset_at = kui_ui::now_secs();
        ai.step(ti,"Retrying with fresh token & backoff…","已刷新令牌并重新启动任务…",true);
        ai.notify(kui::tr(ui,"Retrying — moved to Running","已重试并移入运行中"));
        ai.event = AgentInboxEvent.Retry;
    } else if second && status == AgentTaskStatus.Running {
        ai.tasks[ti].status = AgentTaskStatus.Done;
        ai.tasks[ti].completed = kui_ui::now_secs();
        ai.step(ti,"Completed cleanly — checks passed","执行完成 — 全部检查已通过");
        ai.notify(kui::tr(ui,"Completed — moved to Done","已完成并归入已完成分组"));
    } else if !second && status == AgentTaskStatus.Done {
        ai.tasks[ti].archived = true;
        if ai.open_idx == ti { ai.expand(-1); }
        ai.notify(kui::tr(ui,"Archived completed task","已归档完成任务"));
    } else {
        ai.event = AgentInboxEvent.Open;
        let t = ai.tasks[ti];
        ai.notify(str(kui::tr(ui,"Opened run","已打开运行详情"),": ",kui::tr(ui,t.title,if t.title_zh.len>0 {t.title_zh} else {t.title})));
    }
}
fn task_key(ai: const AgentInbox&, ti: i64) -> u64 { kui_ui::eid_child(kui_ui::eid_hash(ai.id_str),ai.tasks[ti].task_id()) }
fn update(ai: AgentInbox&, ui: kui_ui::Ui&, base: u64) {
    ai.event = AgentInboxEvent.None;
    ai.target_idx = -1;
    if ai.loading { return; }
    if ui.key_pressed_named("Escape") && ai.open_idx >= 0 { ai.expand(-1); }
    let last = ai.view;
    if ui.was_clicked(kui_ui::eid_index(base,1)) { ai.view = AgentInboxView.Board; }
    if ui.was_clicked(kui_ui::eid_index(base,2)) { ai.view = AgentInboxView.List; }
    if ai.view != last { ai.event = AgentInboxEvent.ViewChanged; }
    if ui.was_clicked(kui_ui::eid_index(base,3)) {
        if ai.header.len > 0 { ai.event = AgentInboxEvent.HeaderAction; }
        else { ai.spawn_queued_task(ui); }
    }
    let restore = ui.was_clicked(kui_ui::eid_index(base,4));
    let filters: AgentInboxFilter[4] = [AgentInboxFilter.All,AgentInboxFilter.NeedsYou,AgentInboxFilter.Running,AgentInboxFilter.Done];
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,10+i)) && ai.filter != filters[i] {
            ai.filter = filters[i];
            ai.event = AgentInboxEvent.FilterChanged;
        }
    }
    for i in 0..ai.tasks.len {
        if ai.tasks[i].archived {
            if restore { ai.tasks[i].archived = false; ai.tasks[i].entering = kui_ui::now_secs(); }
            continue;
        }
        let key = ai.task_key(i);
        if ui.was_clicked(kui_ui::eid_child(key,"face")) { ai.expand(if ai.open_idx == i {-1} else {i}); }
        if ai.open_idx != i { continue; }
        if ui.was_clicked(kui_ui::eid_child(key,"secondary")) { ai.apply_action(ui,i,false); }
        else if ui.was_clicked(kui_ui::eid_child(key,"primary")) { ai.apply_action(ui,i,true); }
    }
}
fn rolling(ui: kui_ui::Ui&, id: u64, n: i64, c: kgpui::Hsla) -> kui_ui::El {
    let v,y = kui::pro_rolling_value(ui,id,n);
    kui_ui::text_el(ui,str((v+0.5) as i64)).relative().top(y).text_size(11.5).font_medium().text_color(c)
}
fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).role(kgpui::Role.Button).tab_index(0).aria_label(label).h(28.0).px_pad(10.0).rounded(8.0).focus_ring(p.focus)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.0);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}


// Measure the unshifted slot relative to the lanes. A change of group
// needs one layout pass before the new destination is known.
fn glide(ui: kui_ui::Ui&, base: u64, key: u64, group: i64, card: kui_ui::El) -> kui_ui::El {
    let id = kui_ui::eid_child(key,"slot");
    let origin = ui.bounds_of(kui_ui::eid_child(base,"lanes"));
    let rect = ui.bounds_of(id);
    let x = rect.origin.x-origin.origin.x;
    let y = rect.origin.y-origin.origin.y;
    let rm = ui.reduced_motion || kui::disabled_motion();
    let st .= ui.state_of(kui_ui::eid_child(key,"flip"));
    if st.initialized && st.int_val != group && !rm && rect.size.width > 0.0 {
        st.bool_val = true;
        st.float_val = x;
        st.float_val2 = y;
        ui.request_animation_frame();
    } else if st.bool_val {
        st.bool_val = false;
        st.float_val = clamp(st.float_val-x,-420.0,420.0);
        st.float_val2 = clamp(st.float_val2-y,-420.0,420.0);
        st.clock.restart(rm);
    }
    st.initialized = true;
    st.int_val = group;
    let age,moving = st.clock.time(0.32,rm);
    if moving { ui.request_animation_frame(); }
    let t = 1.0-kui::pro_ease(age/0.32);
    kui_ui::div(ui).id_u64(id).w_full().flex_none()
        .child(card.relative().left(st.float_val*t).top(st.float_val2*t))
}
fn render_task_card(ui: kui_ui::Ui&, ai: AgentInbox&, ti: i64, p: kui::ProPalette, base_eid: u64, width: f32) -> kui_ui::El {
    let key = ai.task_key(ti);
    let task = ai.tasks[ti];
    let zh = kui::tr(ui,"en","zh") == "zh";
    let card_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) };
    let is_open = ai.open_idx == ti;
    let card_btn_id = kui_ui::eid_child(key,"face");
    let rm = ui.reduced_motion || kui::disabled_motion();
    let checked = rm || task.completed < 0.0 || kui_ui::now_secs()-task.completed > 0.012;
    if !checked { ui.request_animation_frame(); }
    let tone_c = match task.status {
        Running => p.blue,
        Waiting => p.amber,
        Failed => p.red,
        Done => p.green,
    };
    let glyph = match task.status {
        Running => kui_ui::svg_el(ui, SPIN_RING_SVG, 11.5, 12.0, p.blue).flex_none(),
        Waiting => kui_ui::div(ui).size(7.5).rounded(3.75).bg(p.amber).flex_none(),
        Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.red).flex_none(),
        Done => kui::pro_check_draw(ui,kui_ui::eid_child(key,"check"),checked,13.5,false,p.green).flex_none(),
    };

    let live_secs = ai.live_elapsed(ti,rm);
    let disp_title = if zh && task.title_zh.len > 0 {task.title_zh} else {task.title};
    let disp_desc = if zh && task.description_zh.len > 0 {task.description_zh} else {task.description};
    let st_fg = if task.status == AgentTaskStatus.Failed {p.red_ink} else {p.text};
    let counters = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(3.5)
                .child(kui_ui::svg_el(ui, SEARCH_TINY_SVG, 11.0, 12.0, p.muted).flex_none())
                .child(kui_ui::text_el(ui, str(task.sources)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).pl(6.0).border_l_1().border_color(p.line).flex_row().items_center().gap(3.5)
                .child(kui_ui::svg_el(ui, WRENCH_TINY_SVG, 11.0, 12.0, p.muted).flex_none())
                .child(kui_ui::text_el(ui, str(task.tools)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );


    let tw = max(1.0,width-68.0);
    let title = if is_open {kui_ui::paragraph_el(ui,disp_title,tw,13.5,19.0,p.ink,kui_ui::FontWeight.Medium)}
        else {kui_ui::text_el(ui,disp_title).flex_1().min_w_0().text_size(13.5).line_height(19.0).font_medium().text_color(p.ink).truncate()};
    var card_face = kui_ui::div(ui).id_u64(card_btn_id).w_full().p(11.0).rounded(8.0)
        .role(kgpui::Role.Button).aria_label(disp_title).tab_index(0).focus_ring(p.focus).expanded(is_open)
        .hover_bg(p.hover.with_alpha(0.45)).cursor_pointer().flex_col().gap(5.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
            .child(kui_ui::div(ui).w(15.0).h(18.0).items_center().justify_center().flex_none()
                .child(kui_ui::svg_el(ui,SPARK_SVG,13.5,14.0,tone_c)))
            .child(title)
            .child(kui::pro_icon(ui,if is_open {kui::ProIcon.ChevronUp} else {kui::ProIcon.ChevronDown},12.5,p.muted).flex_none()));
    if disp_desc.len > 0 {
        var desc = kui_ui::paragraph_el(ui,disp_desc,max(1.0,width-47.0),12.5,18.0,p.text);
        if !is_open { desc = desc.max_h(36.0).overflow_hidden(); }
        card_face = card_face.child(desc.ml(23.0));
    }
    let seconds,y = kui::pro_rolling_value(ui,kui_ui::eid_child(key,"timer"),live_secs);
    card_face = card_face.child(kui_ui::div(ui).w_full().mt(2.0).pl(23.0).flex_row().flex_wrap().items_center().justify_between().gap(6.0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(5.5)
             .child(glyph)
             .child(kui_ui::text_el(ui,task_status_word(ui,task.status)).text_size(11.5).line_height(18.0).font_medium().text_color(st_fg).whitespace_nowrap())
             .child(kui_ui::text_el(ui,"·").text_size(11.5).text_color(p.faint))
             .child(kui_ui::text_el(ui,format_elapsed_clock(if live_secs < 60 {(seconds+0.5) as i64} else {live_secs}))
                 .relative().top(if live_secs<60 {y} else {0.0}).text_size(11.5).text_color(p.muted).whitespace_nowrap()))
        .child(counters));
    var card = kui_ui::div(ui).w_full().rounded(8.0).bg(card_bg).shadow_sm()
        .border_1().border_color(if is_open {p.line_strong} else {p.line}).flex_col().child(card_face);
    let t = kui::pro_phase(ui,kui_ui::eid_child(key,"open"),is_open,0.24,0.24);
    if is_open || t > 0.002 {
        let act_a = kui_ui::eid_child(key,"secondary");
        let act_b = kui_ui::eid_child(key,"primary");
        var timeline = kui_ui::div(ui).mt(6.0).flex_col().gap(5.0);
        var last = -1;
        for i in 0..ai.steps.len { if ai.steps[i].task_idx == ti { last = i; } }
        for i in 0..ai.steps.len {
            let st = ai.steps[i];
            if st.task_idx != ti { continue; }
            let slbl = if zh && st.label_zh.len > 0 {st.label_zh} else {st.label};
            let stm = if zh && st.time_zh.len > 0 {st.time_zh} else {st.time};
            let done = i != last || task.status == AgentTaskStatus.Done;
            let marker = if done {kui::pro_check_draw(ui,kui_ui::eid_index(key,1000+i),true,12.0,false,p.green).absolute().left(-2.0).top(2.5)}
                else {kui_ui::div(ui).absolute().left(0.0).top(4.0).size(8.0).rounded(4.0).bg(tone_c)};
            let tm = kui_ui::measure_text_width(stm,11.0,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Regular);
            var row = kui_ui::div(ui).relative().w_full().pl(15.0).flex_row().items_start().justify_between().gap(8.0).child(marker)
                .child(kui_ui::paragraph_el(ui,slbl,max(1.0,width-48.0-tm),12.0,17.0,p.text))
                .child(kui_ui::text_el(ui,stm).text_size(11.0).line_height(17.0).text_color(p.muted).whitespace_nowrap().flex_none());
            if i != last { row = row.child(kui_ui::div(ui).absolute().left(3.5).top(14.5).bottom(-4.5).w(1.0).bg(p.line)); }
            timeline = timeline.child(row);
        }
        let lbl_a: const u8[:] = match task.status {
            Waiting => kui::tr(ui, "Reject", "拒绝"),
            Failed => kui::tr(ui, "Open", "查看日志"),
            Running => kui::tr(ui, "Open", "打开详情"),
            Done => kui::tr(ui, "Archive", "归档"),
        };
        let lbl_b: const u8[:] = match task.status {
            Waiting => kui::tr(ui, "Approve", "批准"),
            Failed => kui::tr(ui, "Retry", "重试"),
            Running => kui::tr(ui, "Mark done", "标记完成"),
            Done => kui::tr(ui, "Open", "打开详情"),
        };

        let drawer = kui_ui::div(ui).ml(11.0).mr(11.0).pt(9.0).pb(11.0).border_t_1().border_color(p.line).flex_col()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::agent_avatar(ui,task.agent,16.0,tone_c,task.status == AgentTaskStatus.Running))
                    .child(kui_ui::text_el(ui, task.agent).text_size(11.5).text_color(p.muted))
            )
            .child(timeline)
            .child(
                kui_ui::div(ui).w_full().mt(9.0).flex_row().justify_end().gap(6.0)
                    .child(u64_btn(ui, act_a, lbl_a, false))
                    .child(u64_btn(ui, act_b, lbl_b, true))
            );

        card = card.child(kui::pro_fold(ui,kui_ui::eid_child(key,"drawer"),t,156.0,drawer));
    }
    glide(ui,base_eid,key,task_group(task.status),card)
}

fn render(ui: kui_ui::Ui&, ai: AgentInbox&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(ai.id_str);
    let now = kui_ui::now_secs();
    if ai.started < 0.0 { ai.started = now; }
    ai.update(ui,base_eid);
    let rm = ui.reduced_motion || kui::disabled_motion();
    let lane_bg = if p.dark { kui_ui::rgb(0x1a1a1d) } else { kui_ui::rgb(0xf4f4f6) };
    let lane_bdr = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.06) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.05) };
    let card_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) };


    let prev_w = ui.bounds_of(base_eid).size.width;
    let stage_w = if prev_w > 1.0 {prev_w} else {max(1.0,ui.viewport_w-(if ui.viewport_w < 520.0 {32.0} else {88.0}))};
    if prev_w < 1.0 { ui.request_animation_frame(); }
    if ai.loading {
        if !rm { ui.request_animation_frame(); }
        var skeleton = kui_ui::div(ui).w_full().flex_col().gap(12.0).child(kui::pro_skeleton_bar(ui,160.0,18.0));
        for i in 0..4 {
            let a: f32 = if rm {0.6} else {0.6+0.3*sin(((now-ai.started) as f32 / 1.4+i*0.08)*TAU)};
            skeleton = skeleton.child(kui_ui::div(ui).w_full().p(12.0).flex_col().gap(8.0).rounded(8.0).bg(card_bg).opacity(a)
                .child(kui::pro_skeleton_bar(ui,min(200.0,stage_w-24.0),15.0))
                .child(kui::pro_skeleton_bar(ui,min(320.0,stage_w-24.0),13.0)));
        }
        return skeleton;
    }
    let can_board = stage_w >= 620.0;
    let eff_view = if can_board { ai.view } else { AgentInboxView.List };
    let is_board_cols = eff_view == AgentInboxView.Board && ai.filter == AgentInboxFilter.All;

    // View switch & Filter tabs
    let vw_board_id = kui_ui::eid_index(base_eid, 1);
    let vw_list_id = kui_ui::eid_index(base_eid, 2);
    let new_task_id = kui_ui::eid_index(base_eid, 3);
    let restore_id = kui_ui::eid_index(base_eid, 4);
    let n = ai.tasks.len;
    var c_all: i64 = 0;
    var c_needs: i64 = 0;
    var c_run: i64 = 0;
    var c_done: i64 = 0;
    var archived_done: i64 = 0;
    for i in 0..n {
        let g = task_group(ai.tasks[i].status);
        if ai.tasks[i].archived {
            if g == 2 { archived_done += 1; }
            continue;
        }
        if !rm && (ai.tasks[i].status == AgentTaskStatus.Waiting || g == 1) { ui.request_animation_frame(); }
        c_all += 1;
        if g == 0 { c_needs += 1; }
        else if g == 1 { c_run += 1; }
        else { c_done += 1; }
    }


    var controls = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0).max_w(stage_w);
    if !is_board_cols {
        let strip_id = kui_ui::eid_index(base_eid,6);
        let sel = match ai.filter { All => 0, NeedsYou => 1, Running => 2, Done => 3 };
        let compact = stage_w < 380.0;
        var fstrip = kui_ui::div(ui).id_u64(strip_id).relative().p(3.0).rounded(8.0).bg(lane_bg).border_1().border_color(lane_bdr)
            .flex_row().items_center().gap(2.0)
            .child(kui::pro_pill_indicator(ui,strip_id,kui_ui::eid_index(base_eid,10+sel),8.0,card_bg,p.line,true));
        let f_counts: i64[4] = [c_all,c_needs,c_run,c_done];
        for fi in 0..4 {
            let fid = kui_ui::eid_index(base_eid,10+fi);
            let active = fi == sel;
            let flbl: const u8[:] = if fi == 0 { kui::tr(ui, "All", "全部") }
                else if fi == 1 { kui::tr(ui, "Needs you", "待处理") }
                else if fi == 2 { kui::tr(ui, "Running", "运行中") }
                else { kui::tr(ui, "Done", "已完成") };

            fstrip = fstrip.child(kui_ui::div(ui).id_u64(fid).h(26.0).px_pad(if compact {3.0} else {9.0}).rounded(8.0)
                .role(kgpui::Role.RadioButton).tab_index(0).checked(active).focus_ring(p.focus).aria_label(flbl)
                .hover_bg(if active {kgpui::transparent_black()} else {p.hover})
                .cursor_pointer().flex_none().flex_row().items_center().gap(if compact {2.0} else {6.0})
                .child(kui_ui::text_el(ui,flbl).text_size(if compact {11.5} else {12.5}).font_medium().text_color(if active {p.ink} else {p.muted}).whitespace_nowrap())
                .child(kui_ui::div(ui).h(17.0).min_w(18.0).px_pad(4.5).rounded(5.0).bg(p.chip)
                    .flex_row().items_center().justify_center().child(rolling(ui,kui_ui::eid_child(fid,"count"),f_counts[fi],p.text))));
        }
        controls = controls.child(fstrip);
        if ai.filter == AgentInboxFilter.All {
            let sw,_ = kui::pro_switch(ui,str(ai.id_str,"-show-done"),ai.show_done);
            if stage_w >= 500.0 { controls = controls.child(kui_ui::text_el(ui,kui::tr(ui,"Show done","显示已完成")).text_size(12.0).text_color(p.muted)); }
            controls = controls.child(sw.aria_label(kui::tr(ui,"Show completed tasks","显示已完成任务")));
        }
    }
    if can_board {
        let strip = kui_ui::eid_index(base_eid,7);
        let board = eff_view == AgentInboxView.Board;
        var views = kui_ui::div(ui).id_u64(strip).relative().p(3.0).rounded(8.0).bg(lane_bg).border_1().border_color(lane_bdr)
            .flex_row().items_center().gap(2.0)
            .child(kui::pro_pill_indicator(ui,strip,if board {vw_board_id} else {vw_list_id},8.0,card_bg,p.line,true));
        for i in 0..2 {
            let active = board == (i == 0);
            let fg = if active {p.ink} else {p.muted};
            let label = if i == 0 {kui::tr(ui,"Board","看板")} else {kui::tr(ui,"List","列表")};
            views = views.child(kui_ui::div(ui).id_u64(if i == 0 {vw_board_id} else {vw_list_id}).h(26.0).px_pad(9.0).rounded(8.0)
                .role(kgpui::Role.RadioButton).tab_index(0).checked(active).focus_ring(p.focus).aria_label(label)
                .hover_bg(if active {kgpui::transparent_black()} else {p.hover})
                .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                .child(kui_ui::svg_el(ui,if i == 0 {BOARD_ICON_SVG} else {LIST_ICON_SVG},12.5,14.0,fg).flex_none())
                .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(fg).whitespace_nowrap()));
        }
        controls = controls.child(views);
    }
    if ai.header.len > 0 {
        controls = controls.child(u64_btn(ui,new_task_id,ai.header,true));
    } else if !is_board_cols {
        controls = controls.child(kui_ui::div(ui).id_u64(new_task_id).size(28.0).rounded(8.0).hover_bg(p.chip_hover)
            .role(kgpui::Role.Button).aria_label(kui::tr(ui,"Queue background task","加入后台任务")).focus_ring(p.focus).tab_index(0)
            .cursor_pointer().flex_none().flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui,kui::ProIcon.Plus,13.5,p.ink)));
    }
    let title_str: const u8[:] = if ai.title.len > 0 { ai.title } else { kui::tr(ui, "Agent inbox", "智能体收件箱") };
    let top_bar = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agents", "智能体")).text_size(13.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(13.5).text_color(p.faint))
                .child(kui_ui::text_el(ui, title_str).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(controls);


    var root_el = kui_ui::div(ui).id_u64(base_eid).role(kgpui::Role.Group).aria_label(title_str).w_full().relative().flex_col().gap(12.0).child(top_bar);
    if ai.empty || n == 0 {
        return root_el.child(kui::pro_empty_state(ui,kui::ProIcon.Inbox,kui::tr(ui,"All clear in Agent inbox","智能体收件箱已清空"),
            kui::tr(ui,"Background migrations, reviews, and digests appear here when agents run.","后台智能体启动数据迁移、代码审查或简报汇总后将在此列出。")));
    }
    // Build 3 lanes (`NEEDS YOU`, `RUNNING`, `DONE`)
    var lanes_wrap = kui_ui::div(ui).id_u64(kui_ui::eid_child(base_eid,"lanes")).w_full().gap(8.0);
    if is_board_cols {
        lanes_wrap = lanes_wrap.flex_row().items_start();
    } else {
        lanes_wrap = lanes_wrap.flex_col();
    }

    for g in 0..3 {
        if ai.filter == AgentInboxFilter.NeedsYou && g != 0 { continue; }
        if ai.filter == AgentInboxFilter.Running && g != 1 { continue; }
        if ai.filter == AgentInboxFilter.Done && g != 2 { continue; }
        if g == 2 && !is_board_cols && ai.filter == AgentInboxFilter.All && !ai.show_done { continue; }

        let spark_c = if g == 0 { p.amber } else if g == 1 { p.blue } else { p.green };
        let g_title: const u8[:] = if g == 0 {
            kui::tr(ui, "NEEDS YOU", "待处理")
        } else if g == 1 {
            kui::tr(ui, "RUNNING", "运行中")
        } else {
            kui::tr(ui, "DONE", "已完成")
        };
        let live_cnt = if g == 0 { c_needs } else if g == 1 { c_run } else { c_done };

        var lhdr = kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).flex_row().items_center().gap(6.0)
            .child(kui_ui::svg_el(ui, SPARK_SVG, 12.5, 14.0, spark_c.with_alpha(0.85)).flex_none())
            .child(kui_ui::text_el(ui, g_title).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::div(ui).flex_1())
            .child(
                kui_ui::div(ui).h(18.0).min_w(20.0).px_pad(5.0).rounded(6.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(rolling(ui,kui_ui::eid_index(base_eid,30+g),live_cnt,p.text))
            );
        if g == 2 && archived_done > 0 {
            lhdr = lhdr.child(u64_btn(ui, restore_id, str(kui::tr(ui, "Restore", "恢复"), " (", archived_done, ")"), false));
        }

        var cards = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        var shown_in_lane: i64 = 0;

        let width = (if is_board_cols {(stage_w-16.0)/3.0} else {stage_w})-12.0;
        let hide = is_board_cols && g == 2 && !ai.show_done;
        for pos in 0..n {
            // Stable storage indices keep the timeline attached while new runs appear first.
            let ti = if pos < ai.spawned_count {n-1-pos} else {pos-ai.spawned_count};
            let task = ai.tasks[ti];
            if task_group(task.status) != g { continue; }
            let key = ai.task_key(ti);
            let visible = !task.archived && !hide;
            let entering = task.entering >= 0.0 && now-task.entering <= 0.012 && !rm;
            if entering { ui.request_animation_frame(); }
            let live = visible && !entering;
            let t = kui::pro_phase(ui,kui_ui::eid_child(key,"alive"),live,0.24,0.24);
            let rise = kui::pro_phase(ui,kui_ui::eid_child(key,"rise"),live,0.26,0.26);
            if !live && t < 0.002 { continue; }
            let card = render_task_card(ui,ai,ti,p,base_eid,width);
            let wrap = kui_ui::div(ui).relative().top(-5.0*(1.0-rise)).w_full().child(card);
            cards = cards.child(kui::pro_fold(ui,kui_ui::eid_child(key,"life"),t,108.0,wrap).mt(-6.0*(1.0-t)));
            shown_in_lane += 1;
        }
        if shown_in_lane == 0 {
            let msg = if hide {kui::tr(ui,"Completed tasks hidden","已隐藏完成任务")}
                else if g == 2 && archived_done > 0 {kui::tr(ui,"All completed tasks archived","已完成任务已全部归档")}
                else {kui::tr(ui,"No tasks in this group","该分组暂无任务")};
            cards = cards.child(kui_ui::div(ui).w_full().py_pad(18.0).flex_row().justify_center()
                .child(kui_ui::text_el(ui,msg).text_size(12.5).text_color(p.faint)));
        }
        var lane_box = kui_ui::div(ui).p(5.0).rounded(8.0).bg(lane_bg).border_1().border_color(lane_bdr)
            .flex_col().gap(4.0)
            .child(lhdr)
            .child(cards);
        if is_board_cols { lane_box = lane_box.flex_1().min_w(0.0); } else { lane_box = lane_box.w_full(); }
        lanes_wrap = lanes_wrap.child(lane_box);
    }


    root_el = root_el.child(lanes_wrap);
    if ai.toast.len > 0 {
        root_el = root_el.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base_eid,"toast"),ai.timer,ai.toast[..]).max_w(max(1.0,stage_w-32.0)).overflow_hidden());
    }
    root_el
}
var previews: AgentInbox[24] = [AgentInbox {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let ai .= previews[ui.preview_slot];
    if ui.begin_demo("agent-inbox:preview") { ai = new(); }
    render(ui,ai)
}
fn target(ai: const AgentInbox&) -> const u8[:] { if ai.target_idx >= 0 {ai.tasks[ai.target_idx].task_id()} else {""} }
