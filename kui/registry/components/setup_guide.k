// SetupGuide — Collapsible onboarding setup guide with spring-driven progress bar,
// measured-height `pro_fold` body and group disclosures, progressive `pro_check_draw`
// check marks, smooth left-to-right strikethroughs, and per-step action buttons.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/setup_guide.rs
//   - apps/story/src/extra_story/affect_pro.rs ("setup-guide")

namespace kui_setup_guide;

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
import components.pro_chrome;

const MAX_GROUPS: i64 = 12;
const MAX_TASKS_PER_GROUP: i64 = 16;
const MAX_COMPLETED_IDS: i64 = 48;
const MAX_EVENTS: i64 = 12;

let ICON_MINIMIZE: const u8[:] = "<path d=\"M9.5 2.5v4h4M9.5 6.5l4.5-4.5M6.5 13.5v-4h-4M6.5 9.5 2 14\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_EXPAND: const u8[:] = "<path d=\"M10 2h4v4M14 2 9.2 6.8M6 14H2v-4M2 14l4.8-4.8\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:setup_guide:slot0",  "demo:setup_guide:slot1",
    "demo:setup_guide:slot2",  "demo:setup_guide:slot3",
    "demo:setup_guide:slot4",  "demo:setup_guide:slot5",
    "demo:setup_guide:slot6",  "demo:setup_guide:slot7",
    "demo:setup_guide:slot8",  "demo:setup_guide:slot9",
    "demo:setup_guide:slot10", "demo:setup_guide:slot11",
    "demo:setup_guide:slot12", "demo:setup_guide:slot13",
    "demo:setup_guide:slot14", "demo:setup_guide:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card-shell") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "loading-shell") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "empty-state") }
fn reopen_pill_eid(base: u64) -> u64 { eid_key(base, "reopen-pill") }
fn edit_btn_eid(base: u64) -> u64 { eid_key(base, "edit-btn") }
fn min_btn_eid(base: u64) -> u64 { eid_key(base, "min-btn") }
fn close_btn_eid(base: u64) -> u64 { eid_key(base, "close-btn") }
fn overall_bar_eid(base: u64) -> u64 { eid_key(base, "overall-bar") }
fn overall_cnt_lbl_eid(base: u64) -> u64 { eid_key(base, "overall-cnt-lbl") }
fn body_fold_phase_eid(base: u64) -> u64 { eid_key(base, "guide-body-fold-phase") }
fn body_fold_box_eid(base: u64) -> u64 { eid_key(base, "guide-body-fold") }
fn grp_head_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-head-", gid)) }
fn grp_lbl_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-lbl-", gid)) }
fn grp_ring_sp_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-ring-sp-", gid)) }
fn grp_cnt_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-cnt-", gid)) }
fn grp_fold_phase_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-fold-phase-", gid)) }
fn grp_fold_box_eid(base: u64, gid: const u8[:]) -> u64 { eid_key(base, str("grp-fold-", gid)) }
fn task_row_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("task-row-", tid)) }
fn task_chk_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("task-chk-", tid)) }
fn task_lbl_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("task-lbl-", tid)) }
fn task_act_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("task-act-", tid)) }
fn toast_eid(base: u64) -> u64 { eid_key(base, "sg-toast") }

// --- UTF-8 Bounded Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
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

// --- Public API Types (1:1 Rust Parity with setup_guide.rs) ---

// Single onboarding checklist task inside a `SetupGroup`.
struct SetupTask {
    id: u8[..48] = [],
    label: u8[..128] = [],
    has_action: bool = false,
    action_label: u8[..48] = [],
    done: bool = false,
}

// Construct an incomplete `SetupTask` with `id` and `label`.
fn task_new(id: const u8[:], label: const u8[:]) -> SetupTask {
    SetupTask {
        id: buf48(id),
        label: buf128(label),
        has_action: false,
        action_label: [],
        done: false,
    }
}

// 2-arg overload `new(id, label) -> SetupTask` matching `SetupTask::new`.
fn new(id: const u8[:], label: const u8[:]) -> SetupTask {
    task_new(id, label)
}

// Attach a per-step call-to-action button label (e.g. `"Connect"`, `"Verify"`).
fn with_action(task: SetupTask, action: const u8[:]) -> SetupTask {
    var out = task;
    out.has_action = action.len > 0;
    out.action_label = buf48(action);
    out
}

// Mark whether this task starts completed.
fn with_done(task: SetupTask, done: bool) -> SetupTask {
    var out = task;
    out.done = done;
    out
}

// Collapsible section of `SetupTask`s inside `SetupGuide`.
struct SetupGroup {
    id: u8[..48] = [],
    title: u8[..128] = [],
    tasks: SetupTask[..16] = [],
    open: bool = false,
}

// Construct a `SetupGroup` with `id`, `title`, and `tasks` (auto-sets `open = !all_done`).
fn group_new(id: const u8[:], title: const u8[:], tasks_in: const SetupTask[:]) -> SetupGroup {
    var items: SetupTask[..16] = [];
    let lim = min(tasks_in.len, MAX_TASKS_PER_GROUP);
    var idx: i64 = 0;
    var all_done = lim > 0;
    while idx < lim {
        let item = tasks_in[idx];
        if !item.done { all_done = false; }
        items.push(item);
        idx += 1;
    }
    SetupGroup {
        id: buf48(id),
        title: buf128(title),
        tasks: items,
        open: !all_done,
    }
}

// 3-arg overload `new(id, title, tasks) -> SetupGroup` matching `SetupGroup::new`.
fn new(id: const u8[:], title: const u8[:], tasks_in: const SetupTask[:]) -> SetupGroup {
    group_new(id, title, tasks_in)
}

// Explicitly set whether this group starts expanded.
fn with_open(grp: SetupGroup, open: bool) -> SetupGroup {
    var out = grp;
    out.open = open;
    out
}

// Return `true` when every task in this group is completed (false for empty groups).
fn is_complete(grp: const SetupGroup&) -> bool {
    if grp.tasks.len == 0 { return false; }
    var idx: i64 = 0;
    while idx < grp.tasks.len {
        if !grp.tasks[idx].done { return false; }
        idx += 1;
    }
    true
}

// Return `(completed_count, total_count)` for this group.
fn counts(grp: const SetupGroup&) -> i64, i64 {
    var done_n: i64 = 0;
    var idx: i64 = 0;
    while idx < grp.tasks.len {
        if grp.tasks[idx].done { done_n += 1; }
        idx += 1;
    }
    return done_n, grp.tasks.len;
}

// Typed events emitted by `SetupGuide`.
enum SetupGuideEvent {
    TaskToggled {
        task_id: u8[..48],
        done: bool,
        completed_ids: u8[..48][..48],
    },
    ActionTriggered {
        group_id: u8[..48],
        task_id: u8[..48],
        action: u8[..48],
    },
    GroupToggled {
        group_id: u8[..48],
        open: bool,
    },
    Minimized {
        minimized: bool,
    },
    EditRequested,
    Dismissed,
}

// Default 3-group, 7-step onboarding guide (`"3 of 7 completed"` initially).
fn default_setup_groups(zh: bool = false) -> SetupGroup[..12] {
    var out: SetupGroup[..12] = [];
    if zh {
        var t0: SetupTask[..16] = [];
        t0.push(task_new("ws-name", "设置工作区名称与标识").with_action("修改").with_done(true));
        t0.push(task_new("ws-invite", "邀请核心协作成员").with_action("邀请").with_done(true));
        out.push(group_new("workspace", "配置团队工作区", t0).with_open(false));

        var t1: SetupTask[..16] = [];
        t1.push(task_new("link-github", "关联 GitHub 代码仓库").with_action("管理").with_done(true));
        t1.push(task_new("link-slack", "连接 Slack 消息通知频道").with_action("连接"));
        t1.push(task_new("webhook-key", "生成 Webhook 签名密钥").with_action("生成"));
        out.push(group_new("integrations", "接入研发与沟通工具", t1).with_open(true));

        var t2: SetupTask[..16] = [];
        t2.push(task_new("custom-domain", "验证自定义访问域名").with_action("验证"));
        t2.push(task_new("first-check", "运行首次健康发布检查").with_action("运行"));
        out.push(group_new("verify", "验证并上线生产环境", t2).with_open(false));
    } else {
        var t0: SetupTask[..16] = [];
        t0.push(task_new("ws-name", "Choose a workspace name").with_action("Rename").with_done(true));
        t0.push(task_new("ws-invite", "Invite your teammates").with_action("Invite").with_done(true));
        out.push(group_new("workspace", "Set up your workspace", t0).with_open(false));

        var t1: SetupTask[..16] = [];
        t1.push(task_new("link-github", "Link GitHub repository").with_action("Manage").with_done(true));
        t1.push(task_new("link-slack", "Connect Slack notifications").with_action("Connect"));
        t1.push(task_new("webhook-key", "Generate webhook signing key").with_action("Generate"));
        out.push(group_new("integrations", "Connect your tools", t1).with_open(true));

        var t2: SetupTask[..16] = [];
        t2.push(task_new("custom-domain", "Verify custom domain").with_action("Verify"));
        t2.push(task_new("first-check", "Run first deployment check").with_action("Run check"));
        out.push(group_new("verify", "Verify & go live", t2).with_open(false));
    }
    out
}

// --- Main SetupGuide State Struct ---

struct SetupGuide {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..128] = [],
    group_items: SetupGroup[..12] = [],
    custom_groups: bool = false,
    groups_lang_zh: bool = false,
    minimized: bool = false,
    dismissed: bool = false,
    show_edit: bool = true,
    show_close: bool = true,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: SetupGuideEvent[..12] = [],
}

fn id_str(sg: const SetupGuide&) -> const u8[:] {
    if sg.id_buf.len > 0 { return sg.id_buf; }
    "setup-guide"
}

fn push_event(sg: SetupGuide&, ev: SetupGuideEvent) {
    if sg.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < sg.event_log.len {
            sg.event_log[idx] = sg.event_log[idx + 1];
            idx += 1;
        }
        sg.event_log.resize(MAX_EVENTS - 1);
    }
    sg.event_log.push(ev);
}

fn show_toast(sg: SetupGuide&, msg: const u8[:]) {
    sg.toast_msg = buf128(msg);
    sg.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

// Construct a `SetupGuide` with 3 groups and 7 onboarding tasks (`3 of 7 completed`).
fn new(id: const u8[:] = "setup-guide") -> SetupGuide {
    let clean_id = if id.len > 0 { id } else { "setup-guide" };
    let zh = kui::ui_language() == kui::UiLanguage.Chinese;
    SetupGuide {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        group_items: default_setup_groups(zh),
        custom_groups: false,
        groups_lang_zh: zh,
        minimized: false,
        dismissed: false,
        show_edit: true,
        show_close: true,
        started_at: kui_ui::now_secs(),
        loading: false,
        empty: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        event_log: [],
    }
}

// Override the panel heading above the progress bar.
fn with_title(sg: SetupGuide, title: const u8[:]) -> SetupGuide {
    var out = sg;
    out.has_custom_title = true;
    out.title_buf = buf128(title);
    out
}

// Replace the onboarding task groups.
fn with_groups(sg: SetupGuide, items: const SetupGroup[:]) -> SetupGuide {
    var out = sg;
    out.group_items.resize(0);
    let lim = min(items.len, MAX_GROUPS);
    var idx: i64 = 0;
    while idx < lim {
        out.group_items.push(items[idx]);
        idx += 1;
    }
    out.custom_groups = true;
    out
}

// Set whether the task list starts minimized into a compact progress header.
fn with_minimized(sg: SetupGuide, minimized: bool) -> SetupGuide {
    var out = sg;
    out.minimized = minimized;
    out
}

// Show or hide the header `"Edit"` button.
fn with_edit_button(sg: SetupGuide, show: bool) -> SetupGuide {
    var out = sg;
    out.show_edit = show;
    out
}

// Show or hide the header close (`×`) button.
fn with_close_button(sg: SetupGuide, show: bool) -> SetupGuide {
    var out = sg;
    out.show_close = show;
    out
}

// Enable or disable the loading skeleton state.
fn with_loading(sg: SetupGuide, loading: bool) -> SetupGuide {
    var out = sg;
    out.loading = loading;
    out
}

// Enable or disable the empty state override.
fn with_empty(sg: SetupGuide, empty: bool) -> SetupGuide {
    var out = sg;
    out.empty = empty;
    out
}

// --- Public Queries & Domain Methods (1:1 Rust Parity) ---

// Return `(completed_tasks, total_tasks)` across all groups.
fn progress_counts(sg: const SetupGuide&) -> i64, i64 {
    var done_n: i64 = 0;
    var total_n: i64 = 0;
    var gi: i64 = 0;
    while gi < sg.group_items.len {
        var ti: i64 = 0;
        while ti < sg.group_items[gi].tasks.len {
            total_n += 1;
            if sg.group_items[gi].tasks[ti].done {
                done_n += 1;
            }
            ti += 1;
        }
        gi += 1;
    }
    return done_n, total_n;
}

// Return the ids of all completed tasks in catalog order.
fn completed_ids(sg: const SetupGuide&) -> u8[..48][>..] {
    var out: u8[..48][>..] = [];
    var gi: i64 = 0;
    while gi < sg.group_items.len {
        var ti: i64 = 0;
        while ti < sg.group_items[gi].tasks.len {
            if sg.group_items[gi].tasks[ti].done {
                out.push(sg.group_items[gi].tasks[ti].id);
            }
            ti += 1;
        }
        gi += 1;
    }
    out
}

fn completed_ids_bounded(sg: const SetupGuide&) -> u8[..48][..48] {
    var out: u8[..48][..48] = [];
    var gi: i64 = 0;
    while gi < sg.group_items.len {
        var ti: i64 = 0;
        while ti < sg.group_items[gi].tasks.len {
            if sg.group_items[gi].tasks[ti].done && out.len < MAX_COMPLETED_IDS {
                out.push(sg.group_items[gi].tasks[ti].id);
            }
            ti += 1;
        }
        gi += 1;
    }
    out
}

// Return the current onboarding groups.
fn groups(sg: const SetupGuide&) -> const SetupGroup[:] {
    sg.group_items
}

// Return whether the body is minimized.
fn is_minimized(sg: const SetupGuide&) -> bool {
    sg.minimized
}

// Return whether the panel is dismissed to the reopen pill.
fn is_dismissed(sg: const SetupGuide&) -> bool {
    sg.dismissed
}

fn events(sg: const SetupGuide&) -> const SetupGuideEvent[:] {
    sg.event_log
}

fn clear_events(sg: SetupGuide&) {
    sg.event_log.resize(0);
}

// Toggle whether `group_id` is expanded.
fn toggle_group(sg: SetupGuide&, group_id: const u8[:]) {
    var gi: i64 = 0;
    while gi < sg.group_items.len {
        if bytes_eq(sg.group_items[gi].id, group_id) {
            sg.group_items[gi].open = !sg.group_items[gi].open;
            let open_now = sg.group_items[gi].open;
            let gid = sg.group_items[gi].id;
            push_event(sg, SetupGuideEvent.GroupToggled {
                group_id: gid,
                open: open_now,
            });
            return;
        }
        gi += 1;
    }
}

// Toggle completion of `(group_idx, task_idx)`; auto-folds completed group
// and cyclically opens the next incomplete group `(group_idx + offset) % total_groups`.
fn toggle_task(sg: SetupGuide&, group_idx: i64, task_idx: i64) {
    if group_idx < 0 || group_idx >= sg.group_items.len { return; }
    if task_idx < 0 || task_idx >= sg.group_items[group_idx].tasks.len { return; }

    let was_complete = sg.group_items[group_idx].is_complete();
    sg.group_items[group_idx].tasks[task_idx].done = !sg.group_items[group_idx].tasks[task_idx].done;
    let new_done = sg.group_items[group_idx].tasks[task_idx].done;
    let task_id = sg.group_items[group_idx].tasks[task_idx].id;
    let now_complete = sg.group_items[group_idx].is_complete();

    if !was_complete && now_complete {
        sg.group_items[group_idx].open = false;
        let total_groups = sg.group_items.len;
        var offset: i64 = 1;
        while offset < total_groups {
            let candidate = (group_idx + offset) % total_groups;
            if !sg.group_items[candidate].is_complete() {
                sg.group_items[candidate].open = true;
                break;
            }
            offset += 1;
        }
    }

    let cids = completed_ids_bounded(sg);
    push_event(sg, SetupGuideEvent.TaskToggled {
        task_id: task_id,
        done: new_done,
        completed_ids: cids,
    });
}

// Trigger the per-step action button. Emits `ActionTriggered`; only toggles completion
// (and runs auto-advance) if the task was NOT already done.
fn trigger_task_action(sg: SetupGuide&, group_idx: i64, task_idx: i64) {
    if group_idx < 0 || group_idx >= sg.group_items.len { return; }
    if task_idx < 0 || task_idx >= sg.group_items[group_idx].tasks.len { return; }
    if !sg.group_items[group_idx].tasks[task_idx].has_action { return; }

    let group_id = sg.group_items[group_idx].id;
    let task_id = sg.group_items[group_idx].tasks[task_idx].id;
    let action = sg.group_items[group_idx].tasks[task_idx].action_label;
    let already_done = sg.group_items[group_idx].tasks[task_idx].done;

    push_event(sg, SetupGuideEvent.ActionTriggered {
        group_id: group_id,
        task_id: task_id,
        action: action,
    });
    if !already_done {
        sg.toggle_task(group_idx, task_idx);
    }
}

fn toggle_minimized(sg: SetupGuide&) {
    sg.minimized = !sg.minimized;
    push_event(sg, SetupGuideEvent.Minimized { minimized: sg.minimized });
}

fn dismiss(sg: SetupGuide&) {
    sg.dismissed = true;
    push_event(sg, SetupGuideEvent.Dismissed);
}

fn reopen(sg: SetupGuide&) {
    sg.dismissed = false;
}

fn request_edit(sg: SetupGuide&, zh: bool) {
    push_event(sg, SetupGuideEvent.EditRequested);
    if zh {
        show_toast(sg, "正在编辑配置步骤");
    } else {
        show_toast(sg, "Editing setup steps");
    }
}

// Synchronize default bilingual group/task labels while preserving open and done flags.
struct SavedFlag {
    id: u8[..48] = [],
    flag: bool = false,
}

fn sync_language_defaults(sg: SetupGuide&, ui: const kui_ui::Ui&) {
    if sg.custom_groups { return; }
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if sg.groups_lang_zh == zh { return; }

    var open_saved: SavedFlag[..12] = [];
    var done_saved: SavedFlag[..48] = [];
    var gi: i64 = 0;
    while gi < sg.group_items.len {
        if open_saved.len < MAX_GROUPS {
            open_saved.push(SavedFlag {
                id: sg.group_items[gi].id,
                flag: sg.group_items[gi].open,
            });
        }
        var ti: i64 = 0;
        while ti < sg.group_items[gi].tasks.len {
            if done_saved.len < MAX_COMPLETED_IDS {
                done_saved.push(SavedFlag {
                    id: sg.group_items[gi].tasks[ti].id,
                    flag: sg.group_items[gi].tasks[ti].done,
                });
            }
            ti += 1;
        }
        gi += 1;
    }

    var next = default_setup_groups(zh);
    var ngi: i64 = 0;
    while ngi < next.len {
        var oi: i64 = 0;
        while oi < open_saved.len {
            if bytes_eq(open_saved[oi].id, next[ngi].id) {
                next[ngi].open = open_saved[oi].flag;
                break;
            }
            oi += 1;
        }
        var nti: i64 = 0;
        while nti < next[ngi].tasks.len {
            var di: i64 = 0;
            while di < done_saved.len {
                if bytes_eq(done_saved[di].id, next[ngi].tasks[nti].id) {
                    next[ngi].tasks[nti].done = done_saved[di].flag;
                    break;
                }
                di += 1;
            }
            nti += 1;
        }
        ngi += 1;
    }

    sg.group_items = next;
    sg.groups_lang_zh = zh;
}

// --- Shared Visual, Tactile & Motion Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn activated(ui: const kui_ui::Ui&, eid: u64) -> bool {
    if eid == 0 { return false; }
    if ui.was_clicked(eid) { return true; }
    if ui.clicked_eid == 0 && ui.is_focused(eid)
        && (ui.key_pressed_named("Return")
            || ui.key_pressed_named("Enter")
            || ui.key_pressed_named("Space")
            || ui.key_pressed_named(" "))
    {
        return true;
    }
    false
}

fn build_tactile_btn(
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
    let dy: f32 = if rm { 0.0 } else { 0.75 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    active: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let act = kui::pro_phase(ui, eid_key(eid, "act"), active, 0.18, 0.18);
    let base_bg = kui::pro_mix_color(kgpui::transparent_black(), p.chip, act);
    let face_bg = kui::pro_mix_color(base_bg, p.hover, hov * (1.0 - 0.35 * act));
    let fg = kui::pro_mix_color(kui::pro_mix_color(p.muted, p.ink, act), p.ink, hov * 0.75);
    let icon_base = kui_ui::clampf(round(side * 0.56), 12.0, 16.0);
    let shrink: f32 = if rm { 0.0 } else { 0.10 * prs };
    let icon_px = icon_base * (1.0 - shrink);
    let dy: f32 = if rm { 0.0 } else { 0.75 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, icon_px, fg)),
        )
}

// Render single-line text with an animated left-to-right strikethrough line (`0.0..=1.0`),
// exact `line_height(20.0)`, `top(10.0)`, and `.truncate()`.
fn render_strikethrough_label(
    ui: kui_ui::Ui&,
    seid: u64,
    label: const u8[:],
    struck: bool,
    font_size: f32,
    medium: bool,
    active_fg: kgpui::Hsla,
    done_fg: kgpui::Hsla,
) -> kui_ui::El {
    let strike_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        eid_key(seid, "strike"),
        if struck { 1.0 } else { 0.0 },
        0.30,
    ));
    let fg = if struck { done_fg } else { active_fg };

    var txt = kui_ui::text_el(ui, label)
        .min_w_0()
        .text_size(font_size)
        .line_height(20.0)
        .text_color(fg)
        .truncate();
    if medium {
        txt = txt.font_medium();
    }

    var inner = kui_ui::div(ui)
        .relative()
        .min_w_0()
        .flex_row()
        .items_center()
        .overflow_hidden()
        .child(txt);

    if strike_t > 0.005 {
        inner = inner.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(10.0)
                .h(1.0)
                .w_pct(strike_t)
                .bg(done_fg),
        );
    }

    kui_ui::div(ui)
        .relative()
        .w_full()
        .flex_row()
        .items_center()
        .min_w_0()
        .overflow_hidden()
        .child(inner)
}

// Exact port of `pro_progress_ring(ratio, 14., 1.8, color, track_bg)` with open progress arc.
fn build_group_ring(
    ui: kui_ui::Ui&,
    frac: f32,
    sz: f32,
    stroke: f32,
    fill_c: kgpui::Hsla,
    track_c: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = sz * 0.5;
    let cy = sz * 0.5;
    let rad = max(1.0, (sz - stroke) * 0.5);
    pb.reset();
    pb.add_circle(cx, cy, rad, 32);
    pb.stroke_into(dl, stroke, track_c, true);

    let f = kui_ui::clamp01(frac);
    if f > 0.005 {
        let a0: f32 = -(PI as f32) * 0.5;
        let a1: f32 = a0 + f * TAU;
        pb.reset();
        pb.add_arc(cx, cy, rad, a0, a1, 32);
        pb.stroke_into(dl, stroke, fill_c, false);
    }
    kui_ui::canvas_el(ui, sz, sz, dl.vertices)
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    started_at: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let elapsed = max(0.0, (kui_ui::now_secs() - started_at) as f32);
    let raw_cycle = elapsed / 1.4;
    let phase: f32 = if rm { 0.3 } else { raw_cycle - floor(raw_cycle) };
    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });

    let card = kui_ui::div(ui)
        .id_u64(loading_card_eid(base))
        .w_full()
        .max_w(368.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 16.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, 320.0, 5.0, 3.0, phase + 0.1).w_full().max_w(320.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 336.0, 34.0, 7.0, phase + 0.2).w_full().max_w(336.0))
        .child(kui::pro_skeleton_bar_shimmer(ui, 336.0, 96.0, 7.0, phase + 0.3).w_full().max_w(336.0));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading setup guide", "正在加载配置向导"))
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let empty_title = kui::tr(ui, "No setup steps", "暂无初始化任务");
    let empty_desc = kui::tr(
        ui,
        "All workspace onboarding milestones are configured.",
        "当前工作区已完成全部初始化配置。",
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
                .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, empty_title)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::text_el(ui, empty_desc)
                .w_full()
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(368.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(empty_inner);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_reopen_pill(
    ui: kui_ui::Ui&,
    base: u64,
    done_count: i64,
    total_count: i64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let reopen_lbl = kui::tr(ui, "Reopen setup guide", "重新打开配置向导");
    let reopen_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let count_str = str(done_count, "/", total_count);

    let pill_content = kui_ui::div(ui)
        .h(34.0)
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 14.0, p.blue))
        .child(
            kui_ui::text_el(ui, reopen_lbl)
                .text_size(12.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, count_str)
                .text_size(11.5)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    let pill = build_tactile_btn(
        ui,
        reopen_pill_eid(base),
        reopen_lbl,
        8.0,
        reopen_bg,
        p.hover,
        p.line_strong,
        p.line_strong,
        false,
        pill_content,
        p,
        rm,
    )
    .flex_none()
    .shadow(pro_card_shadow_token(p.dark));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .relative()
        .flex_row()
        .justify_center()
        .child(pill)
}

fn build_tasks_list(
    ui: kui_ui::Ui&,
    base: u64,
    g_idx: i64,
    task_slice: const SetupTask[:],
    first_inc_g: i64,
    first_inc_t: i64,
    accent_col: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var tasks_list = kui_ui::div(ui)
        .w_full()
        .px_pad(4.0)
        .pb(6.0)
        .flex_col()
        .gap(2.0);

    var t_idx: i64 = 0;
    while t_idx < task_slice.len {
        let task = task_slice[t_idx];
        let is_done = task.done;
        let is_next = first_inc_g == g_idx && first_inc_t == t_idx;

        let tr_eid = task_row_eid(base, task.id);
        let tc_eid = task_chk_eid(base, task.id);
        let tl_eid = task_lbl_eid(base, task.id);
        let ta_eid = task_act_eid(base, task.id);

        var chk_wrap = kui_ui::div(ui)
            .relative()
            .size(16.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_check_draw(ui, tc_eid, is_done, 16.0, false, accent_col));
        if is_next && !is_done {
            chk_wrap = chk_wrap
                .rounded_full()
                .border_1()
                .border_color(accent_col.opacity(0.45));
        }

        let title_el = render_strikethrough_label(
            ui,
            tl_eid,
            task.label,
            is_done,
            13.0,
            false,
            p.ink,
            p.muted,
        );

        let row_hov = ui.is_hovered(tr_eid) || (task.has_action && ui.is_hovered(ta_eid));
        let row_press_dy: f32 = if !rm && ui.control_pressed(tr_eid) { 0.75 } else { 0.0 };

        var trow = kui_ui::div(ui)
            .id_u64(tr_eid)
            .role(kgpui::Role.CheckBox)
            .aria_label(task.label)
            .checked(is_done)
            .tab_index(0)
            .w_full()
            .px_pad(8.0)
            .py_pad(6.0)
            .rounded(6.0)
            .bg(if row_hov { p.hover } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(chk_wrap)
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(title_el)),
            );

        if row_press_dy > 0.0 {
            trow = trow.relative().top(row_press_dy);
        }

        if task.has_action {
            let act_rest_bg = if is_done {
                kgpui::transparent_black()
            } else if is_next {
                p.card
            } else {
                p.chip
            };
            let act_rest_bdr = if is_next && !is_done {
                p.line_strong
            } else {
                p.line
            };
            let act_content = kui_ui::div(ui)
                .h(23.0)
                .px_pad(7.5)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, task.action_label)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(if is_done { p.muted } else { p.ink })
                        .whitespace_nowrap(),
                );
            let act_btn = build_tactile_btn(
                ui,
                ta_eid,
                task.action_label,
                5.0,
                act_rest_bg,
                p.chip_hover,
                act_rest_bdr,
                p.line_strong,
                false,
                act_content,
                p,
                rm,
            )
            .flex_none();
            trow = trow.child(act_btn);
        }

        tasks_list = tasks_list.child(trow);
        t_idx += 1;
    }

    tasks_list
}

fn build_groups_col(
    ui: kui_ui::Ui&,
    base: u64,
    group_slice: const SetupGroup[:],
    first_inc_g: i64,
    first_inc_t: i64,
    open_group_bg: kgpui::Hsla,
    track_bg: kgpui::Hsla,
    accent_col: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var groups_col = kui_ui::div(ui)
        .w_full()
        .px_pad(4.0)
        .py_pad(4.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(2.0);

    var g_idx: i64 = 0;
    while g_idx < group_slice.len {
        let grp = group_slice[g_idx];
        let g_complete = grp.is_complete();
        let g_done, g_total = grp.counts();
        let g_open = grp.open;

        let head_title = render_strikethrough_label(
            ui,
            grp_lbl_eid(base, grp.id),
            grp.title,
            g_complete,
            13.0,
            true,
            p.strong,
            p.muted,
        );

        let g_ratio_target: f32 = if g_total == 0 {
            0.0
        } else {
            (g_done as f32) / g_total
        };
        let g_ratio = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            grp_ring_sp_eid(base, grp.id),
            g_ratio_target,
            0.26,
        ));
        let g_ring = build_group_ring(
            ui,
            g_ratio,
            14.0,
            1.8,
            if g_complete { p.green } else { accent_col },
            track_bg,
        );

        let gh_eid = grp_head_eid(base, grp.id);
        let gh_hov = !g_open && ui.is_hovered(gh_eid);
        let gh_press_dy: f32 = if !rm && ui.control_pressed(gh_eid) { 0.75 } else { 0.0 };

        let grp_cnt_str = str(g_done, "/", g_total);

        var group_head = kui_ui::div(ui)
            .id_u64(gh_eid)
            .role(kgpui::Role.Button)
            .aria_label(grp.title)
            .expanded(g_open)
            .tab_index(0)
            .w_full()
            .pl(12.0)
            .pr(8.0)
            .py_pad(8.0)
            .rounded(8.0)
            .bg(if gh_hov { p.hover } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::div(ui).flex_1().min_w_0().child(head_title))
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(g_ring)
                    .child(kui::pro_swap_label(
                        ui,
                        grp_cnt_eid(base, grp.id),
                        grp_cnt_str,
                        11.5,
                        p.muted,
                        false,
                    ))
                    .child(kui::pro_icon(
                        ui,
                        if g_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                        15.0,
                        p.muted,
                    )),
            );

        if gh_press_dy > 0.0 {
            group_head = group_head.relative().top(gh_press_dy);
        }

        var grp_box = kui_ui::div(ui)
            .w_full()
            .rounded(8.0)
            .flex_col()
            .child(group_head);
        if g_open {
            grp_box = grp_box.bg(open_group_bg);
        }

        let g_fold_amt = kui::pro_phase(
            ui,
            grp_fold_phase_eid(base, grp.id),
            g_open,
            0.24,
            0.24,
        );
        if g_open || g_fold_amt > 0.002 {
            let est_h = (grp.tasks.len as f32) * 34.0 + 8.0;
            let tasks_list = build_tasks_list(
                ui,
                base,
                g_idx,
                grp.tasks,
                first_inc_g,
                first_inc_t,
                accent_col,
                p,
                rm,
            );
            let fold_panel = kui::pro_fold(
                ui,
                grp_fold_box_eid(base, grp.id),
                g_fold_amt,
                est_h,
                tasks_list,
            );
            grp_box = grp_box.child(fold_panel);
        }

        groups_col = groups_col.child(grp_box);
        g_idx += 1;
    }

    groups_col
}

// --- Pre-Render Pointer & Keyboard Interaction Pass ---

fn handle_interactions(
    sg: SetupGuide&,
    ui: kui_ui::Ui&,
    base: u64,
    zh: bool,
) {
    if sg.loading || sg.empty { return; }

    if sg.dismissed {
        if activated(ui, reopen_pill_eid(base)) {
            sg.reopen();
        }
        return;
    }

    if sg.show_edit && activated(ui, edit_btn_eid(base)) {
        request_edit(sg, zh);
        return;
    }

    if activated(ui, min_btn_eid(base)) {
        sg.toggle_minimized();
        return;
    }

    if sg.show_close && activated(ui, close_btn_eid(base)) {
        sg.dismiss();
        return;
    }

    var gi: i64 = 0;
    while gi < sg.group_items.len {
        let gid = sg.group_items[gi].id;
        if activated(ui, grp_head_eid(base, gid)) {
            sg.toggle_group(gid);
            return;
        }
        var ti: i64 = 0;
        while ti < sg.group_items[gi].tasks.len {
            let tid = sg.group_items[gi].tasks[ti].id;
            if sg.group_items[gi].tasks[ti].has_action && activated(ui, task_act_eid(base, tid)) {
                sg.trigger_task_action(gi, ti);
                return;
            }
            if activated(ui, task_row_eid(base, tid)) {
                sg.toggle_task(gi, ti);
                return;
            }
            ti += 1;
        }
        gi += 1;
    }
}

// --- Main Render Entry Point ---

fn render(sg: SetupGuide&, ui: kui_ui::Ui&) -> kui_ui::El {
    sync_language_defaults(sg, ui);
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(sg.id_str());

    if sg.loading {
        return build_loading_card(ui, base, sg.started_at, p, rm);
    }

    if sg.empty {
        return build_empty_card(ui, base, p);
    }

    // Process pointer & keyboard interactions BEFORE painting so updates land on the same frame.
    handle_interactions(sg, ui, base, zh);

    let done_count, total_count = sg.progress_counts();

    if sg.dismissed {
        var dismissed_root = build_reopen_pill(ui, base, done_count, total_count, p, rm);
        if sg.toast_msg.len > 0 && sg.toast_timer.started >= 0.0 {
            dismissed_root = dismissed_root.child(
                kui::pro_timed_toast(ui, toast_eid(base), sg.toast_timer, sg.toast_msg).overlay(),
            );
        }
        return dismissed_root;
    }

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1e } else { 0xffffff });
    let card_border = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.10)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.06)
    };
    let open_group_bg = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.03)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.025)
    };
    let track_bg = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.08)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.06)
    };
    let accent_col = if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgb(0x0060e2).opacity(196.0 / 255.0)
    };

    let title_str: const u8[:] = if sg.has_custom_title {
        sg.title_buf
    } else {
        kui::tr(ui, "Setup guide", "配置向导")
    };
    let ratio: f32 = if total_count == 0 {
        0.0
    } else {
        (done_count as f32) / total_count
    };
    let all_finished = total_count > 0 && done_count == total_count;
    let bar_fill = if all_finished { p.green } else { accent_col };

    let min_aria = if sg.minimized {
        kui::tr(ui, "Expand setup guide", "展开配置向导")
    } else {
        kui::tr(ui, "Minimize setup guide", "收起配置向导")
    };
    let edit_lbl = kui::tr(ui, "Edit", "编辑");
    let close_aria = kui::tr(ui, "Close setup guide", "关闭配置向导");

    var hdr_actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0);

    if sg.show_edit {
        let edit_content = kui_ui::div(ui)
            .h(28.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, edit_lbl)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.text)
                    .whitespace_nowrap(),
            );
        hdr_actions = hdr_actions.child(
            build_tactile_btn(
                ui,
                edit_btn_eid(base),
                edit_lbl,
                6.0,
                kgpui::transparent_black(),
                p.hover,
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                false,
                edit_content,
                p,
                rm,
            )
            .flex_none(),
        );
    }

    let min_content = kui_ui::div(ui)
        .size(28.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_svg(
            ui,
            if sg.minimized { ICON_EXPAND } else { ICON_MINIMIZE },
            15.0,
            16.0,
            p.muted,
        ));
    hdr_actions = hdr_actions.child(
        build_tactile_btn(
            ui,
            min_btn_eid(base),
            min_aria,
            6.0,
            kgpui::transparent_black(),
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            sg.minimized,
            min_content,
            p,
            rm,
        )
        .expanded(!sg.minimized)
        .flex_none(),
    );

    if sg.show_close {
        hdr_actions = hdr_actions.child(
            build_tactile_icon_btn(
                ui,
                close_btn_eid(base),
                close_aria,
                kui::ProIcon.Close,
                28.0,
                false,
                p,
                rm,
            )
            .flex_none(),
        );
    }

    let header = kui_ui::div(ui)
        .w_full()
        .pl(16.0)
        .pr(10.0)
        .pt(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::text_el(ui, title_str)
                .flex_1()
                .min_w_0()
                .text_size(15.0)
                .line_height(24.0)
                .font_medium()
                .text_color(p.strong)
                .truncate(),
        )
        .child(hdr_actions);

    let count_caption = if zh {
        str("已完成 ", done_count, " / ", total_count, " 项")
    } else {
        str(done_count, " of ", total_count, " completed")
    };

    let progress_row = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(8.0)
        .pb(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    overall_bar_eid(base),
                    ratio,
                    bar_fill,
                    track_bg,
                    4.0,
                    2.0,
                )),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .child(kui::pro_swap_label(
                    ui,
                    overall_cnt_lbl_eid(base),
                    count_caption,
                    12.0,
                    if all_finished { p.green_ink } else { p.muted },
                    false,
                )),
        );

    // Identify the very first incomplete task globally for its highlighted next ring.
    var first_inc_g: i64 = -1;
    var first_inc_t: i64 = -1;
    var fg_i: i64 = 0;
    while fg_i < sg.group_items.len && first_inc_g < 0 {
        var ft_i: i64 = 0;
        while ft_i < sg.group_items[fg_i].tasks.len {
            if !sg.group_items[fg_i].tasks[ft_i].done {
                first_inc_g = fg_i;
                first_inc_t = ft_i;
                break;
            }
            ft_i += 1;
        }
        fg_i += 1;
    }

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(368.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(progress_row);

    // Body minimize fold (`pro_fold`, est 240.0)
    let body_amt = kui::pro_phase(
        ui,
        body_fold_phase_eid(base),
        !sg.minimized,
        0.24,
        0.24,
    );
    if !sg.minimized || body_amt > 0.002 {
        let groups_col = build_groups_col(
            ui,
            base,
            sg.group_items,
            first_inc_g,
            first_inc_t,
            open_group_bg,
            track_bg,
            accent_col,
            p,
            rm,
        );
        let body_fold = kui::pro_fold(
            ui,
            body_fold_box_eid(base),
            body_amt,
            240.0,
            groups_col,
        );
        card = card.child(body_fold);
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .relative()
        .flex_row()
        .justify_center()
        .child(card);

    if sg.toast_msg.len > 0 && sg.toast_timer.started >= 0.0 {
        root = root.child(
            kui::pro_timed_toast(ui, toast_eid(base), sg.toast_timer, sg.toast_msg).overlay(),
        );
    }

    root
}

// --- Session-Isolated Preview Demo (`previews[16]` indexed by `ui.preview_slot` + `begin_demo`) ---

var previews: SetupGuide[16] = [SetupGuide {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("setup-guide"); }
    buf48(str("setup-guide-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let sg .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        sg = new(sid);
    }
    sg.render(ui)
}
