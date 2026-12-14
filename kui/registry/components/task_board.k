// Engineering Kanban task board block with label chips, compact switch, quick-add, and detail inspector.
// Reference: registry/src/components/task_board.rs and pro_chrome.rs.

namespace kui_task_board;

import std;
import math;
import engine.motion;
import engine.text;
import primitives.editor;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_STAR_FILLED: const u8[:] = "<path d=\"M13.7276 3.44418L15.4874 6.99288C15.7274 7.48687 16.3673 7.9607 16.9073 8.05143L20.0969 8.58575C22.1367 8.92853 22.6167 10.4206 21.1468 11.8925L18.6671 14.3927C18.2471 14.8161 18.0172 15.6327 18.1471 16.2175L18.8571 19.3125C19.417 21.7623 18.1271 22.71 15.9774 21.4296L12.9877 19.6452C12.4478 19.3226 11.5579 19.3226 11.0079 19.6452L8.01827 21.4296C5.8785 22.71 4.57865 21.7522 5.13859 19.3125L5.84851 16.2175C5.97849 15.6327 5.74852 14.8161 5.32856 14.3927L2.84884 11.8925C1.389 10.4206 1.85895 8.92853 3.89872 8.58575L7.08837 8.05143C7.61831 7.9607 8.25824 7.48687 8.49821 6.99288L10.258 3.44418C11.2179 1.51861 12.7777 1.51861 13.7276 3.44418Z\" fill=\"currentColor\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\"/>";
let SVG_BACKLOG_DASH: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"7.8\" stroke=\"currentColor\" stroke-width=\"2\" stroke-dasharray=\"3.5 3.5\" fill=\"none\"/>";
let SVG_TODO_SQ: const u8[:] = "<rect x=\"4.2\" y=\"4.2\" width=\"15.6\" height=\"15.6\" rx=\"3.8\" stroke=\"currentColor\" stroke-width=\"2\" fill=\"none\"/>";
let SVG_PROGRESS_CLOCK: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8\" stroke=\"currentColor\" stroke-width=\"2\" fill=\"none\"/><path d=\"M12 7.5v4.5l3 2.2\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SVG_DONE_BOX: const u8[:] = "<rect x=\"3.6\" y=\"3.6\" width=\"16.8\" height=\"16.8\" rx=\"4.2\" fill=\"currentColor\"/><path d=\"m8 12.2 2.7 2.7 5.3-5.6\" stroke=\"#ffffff\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

enum TaskPriority {
    None,
    Low,
    Medium,
    High,
    Urgent,
}

enum TaskStatusIcon {
    Backlog,
    Todo,
    InReview,
    InProgress,
    Done,
}

struct TaskColumnStatus {
    id: u8[..64],
    label_en: u8[..64],
    label_zh: u8[..64],
    icon: TaskStatusIcon,
}

struct TaskBoardLabel {
    id: u8[..64],
    label: u8[..64],
    color_rgb: u32,
}

struct TaskBoardPerson {
    id: u8[..64],
    name: u8[..64],
}

struct TaskSubtask {
    title: u8[..160],
    done: bool,
}

struct BoardTask {
    key: u8[..32],
    title_en: u8[..256],
    title_zh: u8[..256],
    col_idx: i64,
    priority: TaskPriority,
    estimate: u8[..8],
    label_mask: i64,
    assignee_idx: i64,
    due_in_days: i64, // -999 = none
    sub_done: i64,
    sub_total: i64,
    pull_request: i64, // 0 = none
    created: u8[..32],
    done_bits: i64 = 0,
    label_order: i64[..32] = [],
}

enum TaskBoardEvent {
    None,
    TasksChanged,
    TaskMoved,
    TaskAdded,
    TaskDeleted,
    InspectorChanged,
    CompactChanged,
    StarredChanged,
}

fn prio_from_i64(v: i64) -> TaskPriority {
    if v == 0 { TaskPriority.None }
    else if v == 1 { TaskPriority.Low }
    else if v == 2 { TaskPriority.Medium }
    else if v == 3 { TaskPriority.High }
    else { TaskPriority.Urgent }
}

fn prio_active_bars(pr: TaskPriority) -> i64 {
    match pr {
        None => 0,
        Low => 1,
        Medium => 2,
        High => 3,
        Urgent => 3,
    }
}

fn prio_short_label(ui: const kui_ui::Ui&, pr: TaskPriority) -> const u8[:] {
    match pr {
        None => kui::tr(ui, "None", "无"),
        Low => kui::tr(ui, "Low", "低"),
        Medium => kui::tr(ui, "Med", "中"),
        High => kui::tr(ui, "High", "高"),
        Urgent => kui::tr(ui, "High", "高"),
    }
}

fn default_statuses() -> TaskColumnStatus[>..] {
    [
        TaskColumnStatus { id: "backlog", label_en: "Backlog", label_zh: "待规划", icon: TaskStatusIcon.Backlog },
        TaskColumnStatus { id: "todo", label_en: "Todo", label_zh: "待处理", icon: TaskStatusIcon.Todo },
        TaskColumnStatus { id: "in_progress", label_en: "In progress", label_zh: "进行中", icon: TaskStatusIcon.InProgress },
        TaskColumnStatus { id: "done", label_en: "Done", label_zh: "已完成", icon: TaskStatusIcon.Done },
    ]
}

fn default_labels() -> TaskBoardLabel[>..] {
    [
        TaskBoardLabel { id: "website", label: "Website", color_rgb: 0x3898ff },
        TaskBoardLabel { id: "feature", label: "Feature", color_rgb: 0x8bb8e8 },
        TaskBoardLabel { id: "billing", label: "Billing", color_rgb: 0x9b66f2 },
        TaskBoardLabel { id: "bug", label: "Bug", color_rgb: 0xf0487e },
        TaskBoardLabel { id: "mobile", label: "Mobile", color_rgb: 0x1fc2a7 },
        TaskBoardLabel { id: "infra", label: "Infra", color_rgb: 0xe8b000 },
    ]
}

fn default_people() -> TaskBoardPerson[>..] {
    [
        TaskBoardPerson { id: "alex", name: "Alex Morgan" },
        TaskBoardPerson { id: "maya", name: "Maya Lin" },
        TaskBoardPerson { id: "sam", name: "Sam Rivera" },
        TaskBoardPerson { id: "devon", name: "Devon Park" },
    ]
}

// Label bits: 1=website, 2=feature, 4=billing, 8=bug, 16=mobile, 32=infra
fn default_tasks() -> BoardTask[>..] {
    [
        BoardTask {
            key: "NW-224", title_en: "Audit webhook retry backoff for Stripe events", title_zh: "排查 Stripe 事件 Webhook 重试退避策略",
            col_idx: 0, priority: TaskPriority.Medium, estimate: "M", label_mask: 4 | 32, assignee_idx: 1,
            due_in_days: -999, sub_done: 2, sub_total: 3, pull_request: 0, created: "Oct 3",
        },
        BoardTask {
            key: "NW-218", title_en: "Add keyboard shortcuts to command menu", title_zh: "为命令面板补充全局键盘快捷键",
            col_idx: 0, priority: TaskPriority.Low, estimate: "S", label_mask: 1 | 2, assignee_idx: 2,
            due_in_days: -999, sub_done: 0, sub_total: 0, pull_request: 0, created: "Oct 1",
        },
        BoardTask {
            key: "NW-214", title_en: "Add the launch banner to the marketing site", title_zh: "在官网首页上线版本发布横幅",
            col_idx: 1, priority: TaskPriority.Medium, estimate: "M", label_mask: 1 | 2, assignee_idx: 0,
            due_in_days: -999, sub_done: 1, sub_total: 2, pull_request: 0, created: "Oct 1",
        },
        BoardTask {
            key: "NW-209", title_en: "Currency rounding in annual invoices", title_zh: "修复年度账单币种四舍五入精度问题",
            col_idx: 1, priority: TaskPriority.High, estimate: "", label_mask: 4 | 8, assignee_idx: 3,
            due_in_days: 2, sub_done: 0, sub_total: 0, pull_request: 0, created: "Sep 28",
        },
        BoardTask {
            key: "NW-197", title_en: "Follow up with the beta customers about pricing", title_zh: "跟进内测客户对新版定价方案的反馈",
            col_idx: 1, priority: TaskPriority.Low, estimate: "", label_mask: 0, assignee_idx: 1,
            due_in_days: -999, sub_done: 2, sub_total: 4, pull_request: 0, created: "Sep 24",
        },
        BoardTask {
            key: "NW-230", title_en: "Export guide for the help center", title_zh: "编写帮助中心的数据导出操作指南",
            col_idx: 2, priority: TaskPriority.Medium, estimate: "", label_mask: 1, assignee_idx: 2,
            due_in_days: 1, sub_done: 0, sub_total: 0, pull_request: 0, created: "Sep 30",
        },
        BoardTask {
            key: "NW-201", title_en: "Proration when teams add seats mid-month", title_zh: "支持团队月中增购席位按比例折算计费",
            col_idx: 2, priority: TaskPriority.High, estimate: "L", label_mask: 4, assignee_idx: 3,
            due_in_days: 4, sub_done: 0, sub_total: 0, pull_request: 412, created: "Sep 23",
        },
        BoardTask {
            key: "NW-176", title_en: "Offline mode for the task list", title_zh: "支持移动端任务列表离线缓存模式",
            col_idx: 2, priority: TaskPriority.Medium, estimate: "XL", label_mask: 16 | 2, assignee_idx: 0,
            due_in_days: -999, sub_done: 0, sub_total: 0, pull_request: 398, created: "Sep 19", label_order: [4, 1],
        },
        BoardTask {
            key: "NW-160", title_en: "Dark mode for the dashboard", title_zh: "完成数据看板深色模式主题适配",
            col_idx: 3, priority: TaskPriority.Medium, estimate: "", label_mask: 1 | 2, assignee_idx: 2,
            due_in_days: -999, sub_done: 0, sub_total: 0, pull_request: 0, created: "Sep 12",
        },
        BoardTask {
            key: "NW-171", title_en: "Fix crash when uploading large avatars", title_zh: "修复上传超大尺寸头像时的崩溃缺陷",
            col_idx: 3, priority: TaskPriority.High, estimate: "", label_mask: 16 | 8, assignee_idx: 3,
            due_in_days: -999, sub_done: 0, sub_total: 0, pull_request: 0, created: "Sep 15", label_order: [4, 3],
        },
    ]
}

fn render_priority_bars(ui: kui_ui::Ui&, pr: TaskPriority) -> kui_ui::El {
    let p = kui::pro_palette();
    let on_n = prio_active_bars(pr);
    let act_c = match pr {
        None => p.faint,
        Low => p.blue,
        Medium => p.amber,
        High => p.red,
        Urgent => p.red,
    };
    let hs: f32[3] = [4.0, 7.0, 10.0];
    var row = kui_ui::div(ui).w(14.0).h(14.0).flex_none().flex_row().items_end().justify_center().gap(1.5).pb(1.5);
    for bi in 0..3 {
        let on = on_n >= (bi + 1);
        row = row.child(
            kui_ui::div(ui).w(2.6).h(hs[bi]).rounded(1.0).bg(if on { act_c } else { p.faint.opacity(0.35) })
        );
    }
    row
}

fn render_status_glyph(ui: kui_ui::Ui&, icon: TaskStatusIcon, side: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let svg_str = match icon {
        Backlog => SVG_BACKLOG_DASH,
        Todo => SVG_TODO_SQ,
        InReview => SVG_PROGRESS_CLOCK,
        InProgress => SVG_PROGRESS_CLOCK,
        Done => SVG_DONE_BOX,
    };
    kui_ui::svg_el(ui, svg_str, side, 24.0, p.muted)
}

// Identity follows the issue key through reordering. The inspector and drag
// session use indices only within the current ordered snapshot.
struct DragSession {
    index: i64 = -1,
    start_x: f32 = 0.0,
    start_y: f32 = 0.0,
    active: bool = false,
    column: i64 = -1,
    slot: i64 = -1,
}

struct TaskBoardBlock {
    id_str: const u8[:],
    path: u8[..64][..8] = ["Northwind", "Launch", "Sprint 12"],
    statuses: TaskColumnStatus[..12] = [],
    labels: TaskBoardLabel[..32] = [],
    people: TaskBoardPerson[..32] = [],
    tasks: BoardTask[..128] = [],
    next_seq: i64 = 235,
    compact: bool = false,
    starred: bool = false,
    loading: bool = false,
    empty: bool = false,
    filter_open: bool = false,
    active_labels: i64[..32] = [],
    open_task_idx: i64 = -1,
    last_open: i64 = -1,
    quick_add_col: i64 = -1,
    quick_add_prio: i64 = 2,
    search: kui::Editor = kui::Editor { id: 0, .. },
    quick: kui::Editor = kui::Editor { id: 0, .. },
    title: kui::Editor = kui::Editor { id: 0, .. },
    drag: DragSession = DragSession {},
    toast: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    boot_at: f64 = 0.0,
    events: TaskBoardEvent[..16] = [],
    changed_key: u8[..32] = [],
}

fn task_key(t: const BoardTask&) -> const u8[:] {
    t.key
}

fn task_title(t: const BoardTask&, zh: bool = false) -> const u8[:] {
    if zh && t.title_zh.len > 0 { return t.title_zh; }
    t.title_en
}

fn with_tasks(st: TaskBoardBlock&, tasks: const BoardTask[:]) {
    st.tasks.clear();
    for task in tasks {
        var t = task;
        if t.done_bits == 0 && t.sub_done > 0 { t.done_bits = (1 << t.sub_done) - 1; }
        if t.label_order.len == 0 {
            for j in 0..st.labels.len {
                if (t.label_mask & (1 << j)) != 0 { t.label_order.push(j); }
            }
        }
        st.tasks.push(t);
    }
    st.open_task_idx = -1;
    st.last_open = -1;
    st.drag = DragSession {};
}

fn new(id: const u8[:] = "task-board") -> TaskBoardBlock {
    var st = TaskBoardBlock { id_str: id };
    st.statuses.append(default_statuses());
    st.labels.append(default_labels());
    st.people.append(default_people());
    st.with_tasks(default_tasks());
    st.search = kui::editor_new(str(id, "-search"), kui::InputMode.Search);
    st.quick = kui::editor_new(str(id, "-quick"));
    st.title = kui::editor_new(str(id, "-title"));
    st.boot_at = kui_ui::now_secs();
    st
}

fn with_loading(st: TaskBoardBlock&, value: bool) { st.loading = value; }
fn with_empty(st: TaskBoardBlock&, value: bool) { st.empty = value; }
fn with_compact(st: TaskBoardBlock&, value: bool) { st.compact = value; }
fn with_starred(st: TaskBoardBlock&, value: bool) { st.starred = value; }
fn with_path(st: TaskBoardBlock&, items: const (const u8[:])[:]) { st.path.clear(); for item in items { var v: u8[..64] = []; v.append(item); st.path.push(v); } }
fn with_people(st: TaskBoardBlock&, items: const TaskBoardPerson[:]) { st.people.clear(); st.people.append(items); }
fn with_statuses(st: TaskBoardBlock&, items: const TaskColumnStatus[:]) {
    if items.len > 0 { st.statuses.clear(); st.statuses.append(items); }
}
fn with_labels(st: TaskBoardBlock&, items: const TaskBoardLabel[:]) {
    st.labels.clear();
    st.labels.append(items);
    st.active_labels.clear();
}

fn emit(st: TaskBoardBlock&, ev: TaskBoardEvent) {
    if st.events.len >= 16 { for i in 1..16 { st.events[i - 1] = st.events[i]; } st.events.pop(); }
    st.events.push(ev);
}

fn changed(st: TaskBoardBlock&, i: i64) {
    st.changed_key.clear();
    st.changed_key.append(task_key(st.tasks[i]));
    st.emit(TaskBoardEvent.TasksChanged);
}

fn inspect_task(st: TaskBoardBlock&, index: i64) {
    st.open_task_idx = index;
    if index >= 0 {
        st.last_open = index;
        st.title.set_text(task_title(st.tasks[index]));
    }
    st.emit(TaskBoardEvent.InspectorChanged);
}

fn move_task(st: TaskBoardBlock&, index: i64, column: i64, slot: i64 = -1) -> bool {
    if index < 0 || index >= st.tasks.len || column < 0 || column >= st.statuses.len { return false; }
    var card = st.tasks[index];
    card.col_idx = column;
    st.remove_at(index);
    var dest = st.tasks.len;
    var seen: i64 = 0;
    for j in 0..st.tasks.len {
        if st.tasks[j].col_idx == column {
            if seen == slot { dest = j; break; }
            seen += 1;
        }
    }
    st.insert_at(dest, card);
    if st.open_task_idx == index { st.open_task_idx = dest; }
    else if st.open_task_idx >= 0 {
        if st.open_task_idx > index { st.open_task_idx -= 1; }
        if st.open_task_idx >= dest { st.open_task_idx += 1; }
    }
    st.last_open = st.open_task_idx;
    st.emit(TaskBoardEvent.TaskMoved);
    st.changed(dest);
    true
}

fn shift_task_column(st: TaskBoardBlock&, index: i64, delta: i64) -> bool {
    if index < 0 || index >= st.tasks.len { return false; }
    st.move_task(index, st.tasks[index].col_idx + delta)
}

fn trimmed(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi = s.len;
    while lo < hi && s[lo] <= 32 { lo += 1; }
    while hi > lo && s[hi - 1] <= 32 { hi -= 1; }
    s[lo..hi]
}

fn add_task(st: TaskBoardBlock&, col: i64, text: const u8[:], priority: TaskPriority, zh: bool = false) -> bool {
    let title = trimmed(text);
    if title.len == 0 || title.len > 256 || col < 0 || col >= st.statuses.len || st.tasks.len == 128 { return false; }
    var mask: i64 = 0;
    for i in 0..min(2, st.active_labels.len) { mask |= 1 << st.active_labels[i]; }
    var t = BoardTask {
        key: "", title_en: "", title_zh: "", col_idx: col, priority: priority, estimate: "M",
        label_mask: mask, assignee_idx: if st.people.len > 0 { 0 } else { -1 },
        due_in_days: -999, sub_done: 0, sub_total: 0, pull_request: 0, created: "Just now",
    };
    for i in 0..min(2, st.active_labels.len) { t.label_order.push(st.active_labels[i]); }
    t.key.append(str("NW-", st.next_seq));
    t.title_en.append(title);
    st.next_seq += 1;
    st.insert_at(0, t);
    st.empty = false;
    if st.open_task_idx >= 0 { st.open_task_idx += 1; }
    st.last_open = st.open_task_idx;
    st.toast.clear();
    st.toast.append(str(if zh { "已新建 " } else { "Added " }, t.key));
    st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
    st.emit(TaskBoardEvent.TaskAdded);
    st.changed(0);
    true
}

fn delete_task(st: TaskBoardBlock&, index: i64, zh: bool = false) -> bool {
    if index < 0 || index >= st.tasks.len { return false; }
    st.changed_key.clear();
    st.changed_key.append(task_key(st.tasks[index]));
    if st.open_task_idx == index { st.inspect_task(-1); }
    else if st.open_task_idx > index { st.open_task_idx -= 1; }
    st.last_open = st.open_task_idx;
    st.remove_at(index);
    st.toast.clear();
    st.toast.append(str(if zh { "已删除 " } else { "Deleted " }, st.changed_key));
    st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
    st.emit(TaskBoardEvent.TaskDeleted);
    st.emit(TaskBoardEvent.TasksChanged);
    true
}

fn toggle_label_filter(st: TaskBoardBlock&, index: i64) {
    for j in 0..st.active_labels.len {
        if st.active_labels[j] == index { for i in (j + 1)..st.active_labels.len { st.active_labels[i - 1] = st.active_labels[i]; } st.active_labels.pop(); return; }
    }
    st.active_labels.push(index);
}

fn label_mask(st: const TaskBoardBlock&) -> i64 {
    var mask: i64 = 0;
    for i in st.active_labels { mask |= 1 << i; }
    mask
}

fn matches_filters(st: const TaskBoardBlock&, t: const BoardTask&) -> bool {
    if st.active_labels.len > 0 && (t.label_mask & st.label_mask()) == 0 { return false; }
    let q = trimmed(st.search.value);
    if q.len == 0 || kui::contains_ci(task_key(t), q) || kui::contains_ci(task_title(t), q) { return true; }
    for i in 0..st.labels.len {
        if (t.label_mask & (1 << i)) != 0 && kui::contains_ci(st.labels[i].id, q) { return true; }
    }
    false
}

fn task_id(base: u64, t: const BoardTask&) -> u64 {
    kui_ui::eid_child(base, task_key(t))
}

fn update_drag(st: TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) {
    let d .= st.drag;
    if d.index < 0 {
        for ti in 0..st.tasks.len {
            let cid = task_id(base, st.tasks[ti]);
            if ui.was_clicked(cid) { st.inspect_task(ti); return; }
            if ui.is_pressed(cid) && ui.mouse_down_left {
                d.index = ti;
                d.start_x = ui.mouse_pos.x;
                d.start_y = ui.mouse_pos.y;
                break;
            }
        }
    }
    if d.index < 0 { return; }
    let dx = ui.mouse_pos.x - d.start_x;
    let dy = ui.mouse_pos.y - d.start_y;
    if dx * dx + dy * dy > 25.0 { d.active = true; }
    if d.active {
        for ci in 0..st.statuses.len {
            let b = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "column"), ci));
            if b.size.width <= 8.0 || ui.mouse_pos.x < b.origin.x || ui.mouse_pos.x > b.origin.x + b.size.width { continue; }
            d.column = ci;
            d.slot = 0;
            for ti in 0..st.tasks.len {
                let t .= st.tasks[ti];
                if t.col_idx == ci && st.matches_filters(t) {
                    let rect = ui.bounds_of(task_id(base, t));
                    if rect.size.height > 4.0 && ui.mouse_pos.y > rect.origin.y + 0.5 * rect.size.height { d.slot += 1; }
                }
            }
            break;
        }
    }
    if !ui.mouse_down_left {
        let drag = st.drag;
        st.drag = DragSession {};
        if drag.active { let _ = st.move_task(drag.index, drag.column, drag.slot); }
        else { st.inspect_task(drag.index); }
    }
}

fn remove_at(st: TaskBoardBlock&, index: i64) {
    for i in (index + 1)..st.tasks.len { st.tasks[i - 1] = st.tasks[i]; }
    st.tasks.pop();
}

fn insert_at(st: TaskBoardBlock&, index: i64, task: BoardTask) {
    var i = st.tasks.len;
    st.tasks.push(task);
    while i > index {
        st.tasks[i] = st.tasks[i - 1];
        i -= 1;
    }
    st.tasks[index] = task;
}

fn update_inspector(st: TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) {
    let i = st.open_task_idx;
    if ui.was_clicked(kui_ui::eid_child(base, "close")) || ui.was_clicked(kui_ui::eid_child(base, "scrim")) {
        st.inspect_task(-1);
        return;
    }
    if ui.was_clicked(kui_ui::eid_child(base, "delete")) { let _ = st.delete_task(i, ui.chinese); return; }
    var delta: i64 = 0;
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.KeyDown && e.alt {
            if ui.event_key_name(e) == "Left" { delta = -1; }
            if ui.event_key_name(e) == "Right" { delta = 1; }
        }
    }
    if ui.was_clicked(kui_ui::eid_child(base, "prev")) { delta = -1; }
    if ui.was_clicked(kui_ui::eid_child(base, "next")) { delta = 1; }
    if delta != 0 { let _ = st.shift_task_column(i, delta); return; }
    for ci in 0..st.statuses.len {
        if ui.was_clicked(kui_ui::eid_index(base, 200 + ci)) { let _ = st.move_task(i, ci); return; }
    }
    var edited = false;
    let edit = kui::edit_input(st.title, ui);
    let title = trimmed(st.title.value);
    if (edit == kui::EditEvent.Changed || edit == kui::EditEvent.Submitted) && title.len > 0 && title != task_title(st.tasks[i]) {
        st.tasks[i].title_zh.clear();
        st.tasks[i].title_en.clear();
        st.tasks[i].title_en.append(title);
        edited = true;
    }
    let sizes: (const u8[:])[4] = ["S", "M", "L", "XL"];
    for j in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 300 + j)) {
            st.tasks[i].priority = prio_from_i64(j);
            edited = true;
        }
        if ui.was_clicked(kui_ui::eid_index(base, 310 + j)) {
            let clear = st.tasks[i].estimate == sizes[j];
            st.tasks[i].estimate.clear();
            if !clear { st.tasks[i].estimate.append(sizes[j]); }
            edited = true;
        }
    }
    for j in 0..st.people.len {
        if ui.was_clicked(kui_ui::eid_index(base, 320 + j)) { st.tasks[i].assignee_idx = j; edited = true; }
    }
    for j in 0..st.labels.len {
        if ui.was_clicked(kui_ui::eid_index(base, 360 + j)) {
            let t .= st.tasks[i];
            t.label_mask ^= 1 << j;
            if (t.label_mask & (1 << j)) != 0 { t.label_order.push(j); }
            else {
                var n: i64 = 0;
                for a in 0..t.label_order.len {
                    if t.label_order[a] != j { t.label_order[n] = t.label_order[a]; n += 1; }
                }
                t.label_order.resize(n);
            }
            edited = true;
        }
    }
    for j in 0..st.tasks[i].sub_total {
        if ui.was_clicked(kui_ui::eid_index(base, 400 + j)) {
            st.tasks[i].done_bits ^= 1 << j;
            st.tasks[i].sub_done += if (st.tasks[i].done_bits & (1 << j)) != 0 { 1 } else { -1 };
            edited = true;
        }
    }
    if edited { st.changed(i); }
}

fn update_board(st: TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) {
    st.events.clear();
    if ui.key_pressed_named("Escape") {
        if st.open_task_idx >= 0 { st.inspect_task(-1); }
        else if st.quick_add_col >= 0 { st.quick_add_col = -1; st.quick.set_text(""); }
        else if ui.is_focused(st.search.id) && st.search.value.len > 0 { st.search.set_text(""); }
        else { st.active_labels.clear(); }
        st.drag = DragSession {};
        return;
    }
    if st.open_task_idx >= 0 { st.update_inspector(ui, base); return; }
    let _ = kui::edit_input(st.search, ui);
    if ui.was_clicked(kui_ui::eid_index(base, 1)) { st.starred = !st.starred; st.emit(TaskBoardEvent.StarredChanged); }
    if ui.was_clicked(kui_ui::eid_index(base, 2)) {
        st.filter_open = !st.filter_open;
        if !st.filter_open { st.active_labels.clear(); }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 3)) { st.active_labels.clear(); }
    for li in 0..st.labels.len {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "filter"), li)) { st.toggle_label_filter(li); }
    }
    if st.loading { return; }
    if st.empty {
        if ui.was_clicked(kui_ui::eid_child(base, "restore")) {
            if st.tasks.len == 0 { st.with_tasks(default_tasks()); }
            st.empty = false;
        }
        return;
    }
    let q = st.quick_add_col;
    if q >= 0 {
        let edit = kui::edit_input(st.quick, ui);
        if ui.was_clicked(kui_ui::eid_index(base, 50 + q)) {
            st.quick_add_prio = if st.quick_add_prio >= 3 { 1 } else { st.quick_add_prio + 1 };
        }
        if ui.was_clicked(kui_ui::eid_index(base, 80 + q)) {
            st.quick.set_text("");
            st.quick_add_col = -1;
        } else if edit == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_index(base, 65 + q)) {
            let draft = st.quick.value;
            if st.add_task(q, draft, prio_from_i64(st.quick_add_prio), ui.chinese) {
                st.quick.set_text("");
                st.quick_add_col = -1;
                ui.clear_focus();
            }
        }
    }
    for ci in 0..st.statuses.len {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + ci)) {
            st.quick_add_col = ci;
            st.quick.set_text("");
            ui.set_focus(st.quick.id);
            return;
        }
    }
    for ti in 0..st.tasks.len {
        let cid = task_id(base, st.tasks[ti]);
        if ui.was_clicked(kui_ui::eid_child(cid, "left")) { let _ = st.shift_task_column(ti, -1); return; }
        if ui.was_clicked(kui_ui::eid_child(cid, "right")) { let _ = st.shift_task_column(ti, 1); return; }
    }
    st.update_drag(ui, base);
}

fn render(st: TaskBoardBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 620.0;
    let p = kui::pro_palette();
    st.update_board(ui, base);
    var count: i64 = 0;
    for i in 0..st.tasks.len { if st.matches_filters(st.tasks[i]) { count += 1; } }
    let head = st.render_header(ui, base, count);
    let mode: i64 = if st.loading { 3 } else if st.empty { 2 } else if st.compact { 1 } else { 0 };
    var panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "panel")).relative().w_full().rounded(8.0)
        .bg(p.panel).border_1().border_color(p.line).shadow_sm().overflow_hidden().flex_col()
        .child(head)
        .child(st.render_filters(ui, base))
        .child(kui::pro_view_transition(ui, kui_ui::eid_child(base, "mode"), mode, st.board_body(ui, base)));
    panel = st.with_detail_drawer(ui, base, panel);
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().min_w_0().flex_none().flex_col()
        .px_pad(if narrow { 12.0 } else { 18.0 }).py_pad(if narrow { 14.0 } else { 18.0 }).child(panel);
    if st.toast.len > 0 && kui_ui::now_secs() - st.toast_timer.started < 2.45 {
        root = root.child(kui::pro_timed_toast(ui, kui_ui::eid_child(base, "toast"), st.toast_timer, st.toast));
    }
    root
}

var boards: TaskBoardBlock[24] = [TaskBoardBlock { id_str: "task-board" }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= boards[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:task-board:session") { st = new(); }
    st.render(ui)
}

fn plain_button(ui: kui_ui::Ui&, id: u64, label: const u8[:], height: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(label)
        .h(height).rounded(7.0).flex_row().items_center().justify_center().cursor_pointer()
        .flex_none().hover_bg(p.hover).focus_ring(p.focus)
}

fn render_header(st: TaskBoardBlock&, ui: kui_ui::Ui&, base: u64, count: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let small = ui.viewport_w < 440.0;
    let narrow = ui.viewport_w < 620.0;
    let start = if small { max(0, st.path.len - 2) } else { 0 };
    var crumbs = kui_ui::div(ui).min_w_0().flex_row().items_center().gap(6.0);
    for i in start..st.path.len {
        if i > start { crumbs = crumbs.child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint)); }
        let last = i == st.path.len - 1;
        var part = kui_ui::text_el(ui, st.path[i]).text_size(13.0).whitespace_nowrap().text_color(if last { p.ink } else { p.muted });
        if last { part = part.font_medium(); }
        crumbs = crumbs.child(part);
    }
    let star = plain_button(ui, kui_ui::eid_index(base, 1), kui::tr(ui, "Add to favorites", "添加到收藏"), 26.0)
        .w(26.0).child(if st.starred { kui_ui::svg_el(ui, SVG_STAR_FILLED, 14.0, 24.0, p.amber) } else { kui::pro_icon(ui, kui::ProIcon.Star, 14.0, p.muted) });
    crumbs = crumbs.child(star);

    let on = st.filter_open || st.active_labels.len > 0;
    let filter_label = kui::tr(ui, "Filter", "筛选");
    var filter = plain_button(ui, kui_ui::eid_index(base, 2), filter_label, 26.0).px_pad(8.0).gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Filter, 12.5, if on { p.ink } else { p.muted }))
        .child(kui_ui::text_el(ui, filter_label).text_size(12.0).text_color(if on { p.ink } else { p.muted }).whitespace_nowrap());
    if on { filter = filter.bg(p.chip).border_1().border_color(p.line); }
    if st.active_labels.len > 0 {
        filter = filter.child(kui_ui::div(ui).min_w(16.0).h(16.0).px_pad(4.0).rounded(4.0).bg(p.accent_soft).flex_row().justify_center().items_center()
            .child(kui_ui::text_el(ui, str(st.active_labels.len)).text_size(10.5).font_medium().text_color(p.blue)));
    }
    var tools = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0);
    if !small {
        tools = tools.child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "visible"), str(count, " ", kui::tr(ui, "tasks", "项任务")), 11.5, p.faint));
    }
    let compact_sw, toggled = kui::pro_switch(ui, str(st.id_str, "-compact"), st.compact);
    if toggled { st.emit(TaskBoardEvent.CompactChanged); }
    tools = tools.child(kui_ui::div(ui).w(if small { 120.0 } else { 144.0 }).h(26.0).flex_none().px_pad(8.0).rounded(7.0)
            .bg(p.subtle).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 12.0, p.muted))
            .child(kui::input_line(ui, st.search, kui::tr(ui, "Search", "搜索任务…"), 12.5, 19.0, p.ink, p.muted, p.accent_soft)))
        .child(filter)
        .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_none()
            .child(compact_sw)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Compact", "紧凑")).text_size(12.0).text_color(if st.compact { p.ink } else { p.muted }).whitespace_nowrap()));
    kui_ui::div(ui).w_full().px_pad(if narrow { 10.0 } else { 14.0 }).pt(9.0).pb(8.0)
        .flex_row().flex_wrap().items_center().justify_between().gap(8.0).child(crumbs).child(tools)
}

fn render_filters(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let mask = st.label_mask();
    let fold = kui::pro_phase(ui, kui_ui::eid_child(base, "filter-fold"), st.filter_open || mask != 0, 0.24, 0.24);
    if fold <= 0.002 { return kui_ui::div(ui); }
    var strip = kui_ui::div(ui).w_full().px_pad(if ui.viewport_w < 620.0 { 10.0 } else { 14.0 })
        .pb(8.0).flex_row().flex_wrap().items_center().gap(5.0);
    let anchor = if st.active_labels.len == 0 { kui_ui::eid_index(base, 3) }
        else { kui_ui::eid_index(kui_ui::eid_child(base, "filter"), st.active_labels[st.active_labels.len - 1]) };
    let strip_id = kui_ui::eid_child(base, "label-strip");
    strip = strip.relative().child(kui::pro_pill_indicator(ui, strip_id, anchor, 999.0,
        if mask == 0 { p.select } else { p.accent_soft }, if mask == 0 { p.line_strong } else { p.blue.opacity(0.45) }, false));
    let all = kui::tr(ui, "All labels", "全部标签");
    strip = strip.child(plain_button(ui, kui_ui::eid_index(base, 3), all, 23.0).px_pad(8.5).rounded_full()
        .bg(if mask == 0 { kgpui::transparent_black() } else { p.chip }).border_1().border_color(if mask == 0 { kgpui::transparent_black() } else { p.line_soft })
        .child(kui_ui::text_el(ui, all).text_size(11.5).text_color(if mask == 0 { p.strong } else { p.muted }).whitespace_nowrap()));
    for li in 0..st.labels.len {
        let label = st.labels[li];
        let on = (mask & (1 << li)) != 0;
        let id = kui_ui::eid_index(kui_ui::eid_child(base, "filter"), li);
        let t = kui::pro_phase(ui, kui_ui::eid_child(id, "tint"), on, 0.18, 0.18);
        strip = strip.child(plain_button(ui, id, label.label, 23.0).selected(on).px_pad(8.5).rounded_full().gap(5.0)
            .bg(if id == anchor { kgpui::transparent_black() } else { kui::pro_mix_color(p.chip, p.accent_soft, t) }).border_1()
            .border_color(if id == anchor { kgpui::transparent_black() } else { kui::pro_mix_color(p.line_soft, p.blue.opacity(0.45), t) })
            .child(kui_ui::div(ui).size(6.5).rounded_full().bg(kui_ui::rgb(label.color_rgb)))
            .child(kui_ui::text_el(ui, label.label).text_size(11.5).text_color(if on { p.blue } else { p.text }).whitespace_nowrap()));
    }
    kui::pro_fold(ui, kui_ui::eid_child(base, "label-strip"), fold, 34.0, strip)
}

fn shift_button(ui: kui_ui::Ui&, id: u64, left: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let hover = kui::pro_snappy(ui, kui_ui::eid_child(id, "hov"), ui.is_hovered(id));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(id, "down"), ui.control_pressed(id));
    plain_button(ui, id, if left { kui::tr(ui, "Move left", "左移一列") } else { kui::tr(ui, "Move right", "右移一列") }, 18.0)
        .w(18.0).rounded(5.0).tab_index(-1).hover_bg(p.chip_hover)
        .child(kui::pro_icon(ui, if left { kui::ProIcon.ArrowLeft } else { kui::ProIcon.ArrowRight },
            10.5 * (1.0 - 0.12 * down), kui::pro_mix_color(p.faint, p.strong, hover)))
}

fn render_task_card(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64, ti: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= st.tasks[ti];
    let cid = task_id(base, t);
    let left = kui_ui::eid_child(cid, "left");
    let right = kui_ui::eid_child(cid, "right");
    let hover = ui.is_hovered(cid) || ui.is_hovered(left) || ui.is_hovered(right);
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(cid, "hover"), hover);
    let drag = kui::pro_snappy(ui, kui_ui::eid_child(cid, "drag"), st.drag.active && st.drag.index == ti);
    let bcol = if st.open_task_idx == ti { p.blue } else { kui::pro_mix_color(p.line, p.line_strong, hov) };
    var card = kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Button).tab_index(0)
        .aria_label(str(t.key, " ", t.title_en)).relative().top(-2.2 * drag - 0.6 * hov * (1.0 - drag))
        .w_full().flex_none().rounded(8.0).border_1().border_color(kui::pro_mix_color(bcol, p.blue.opacity(0.65), drag))
        .bg(kui::pro_mix_color(p.card, p.subtle, drag * 0.35)).shadow_sm().opacity(1.0 - 0.56 * drag)
        .cursor_pointer().focus_ring(p.focus);
    let assigned = t.assignee_idx >= 0 && t.assignee_idx < st.people.len;
    if st.compact {
        card = card.px_pad(9.0).py_pad(7.0).flex_row().items_center().gap(6.0)
            .child(render_priority_bars(ui, t.priority))
            .child(kui_ui::text_el(ui, t.key).text_size(11.0).text_color(p.muted).flex_none())
            .child(kui_ui::text_el(ui, t.title_en).flex_1().min_w_0().truncate().text_size(12.0).font_medium().text_color(p.ink));
        var dots = kui_ui::div(ui).flex_none().flex_row().gap(3.0);
        for li in t.label_order {
            if li < st.labels.len {
                dots = dots.child(kui_ui::div(ui).size(6.0).rounded_full().bg(kui_ui::rgb(st.labels[li].color_rgb)));
            }
        }
        if t.label_mask != 0 { card = card.child(dots); }
        if assigned { card = card.child(kui::pro_person_avatar(ui, st.people[t.assignee_idx].name, 16.0, false, kui::ProPresence.Hidden)); }
        return card;
    }
    var meta: u8[>..] = [];
    meta.append(t.key);
    if t.estimate.len > 0 { meta.append(str(" · ", kui::tr(ui, "Estimate", "预估"), " ", t.estimate)); }
    meta.append(str(" · ", kui::tr(ui, "Created", "创建于"), " ", t.created));
    var tags = kui_ui::div(ui).min_h(19.8).flex_row().flex_wrap().items_center().gap(8.0);
    var n: i64 = 0;
    for li in t.label_order {
        if li >= st.labels.len { continue; }
        n += 1;
        if n <= 3 {
            tags = tags.child(kui_ui::div(ui).flex_row().items_center().gap(4.5)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(kui_ui::rgb(st.labels[li].color_rgb)))
                .child(kui_ui::text_el(ui, st.labels[li].label).text_size(11.5).text_color(p.muted).whitespace_nowrap()));
        }
    }
    if n == 0 { tags = tags.child(kui_ui::text_el(ui, kui::tr(ui, "No labels", "无标签")).text_size(11.5).text_color(p.faint)); }
    if n > 3 { tags = tags.child(kui_ui::text_el(ui, str("+", n - 3)).text_size(11.5).text_color(p.faint)); }
    var right_meta = kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0);
    if t.due_in_days != -999 {
        let days = t.due_in_days;
        let fg = if days < 0 { p.red_ink } else if days <= 2 { p.amber_ink } else { p.faint };
        right_meta = right_meta.child(kui_ui::div(ui).h(17.0).px_pad(5.0).rounded(4.5).flex_row().items_center().gap(3.0)
            .bg(if days < 0 { p.red_soft } else if days <= 2 { p.amber_soft } else { kgpui::transparent_black() })
            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, fg))
            .child(kui_ui::text_el(ui, str(if days < 0 { -days } else { days }, "d")).text_size(11.0).text_color(fg)));
    }
    if t.sub_total > 0 {
        right_meta = right_meta.child(kui_ui::div(ui).flex_row().items_center().gap(3.5)
            .child(kui::pro_progress_ring(ui, (t.sub_done as f32) / t.sub_total, 11.0, p.muted, 1.8))
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(cid, "sub-count"), str(t.sub_done, "/", t.sub_total), 11.0, p.faint)));
    }
    if t.pull_request > 0 {
        right_meta = right_meta.child(kui_ui::div(ui).flex_row().items_center().gap(3.0)
            .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 10.5, p.faint))
            .child(kui_ui::text_el(ui, str("#", t.pull_request)).text_size(11.0).text_color(p.faint)));
    }
    if assigned { right_meta = right_meta.child(kui::pro_person_avatar(ui, st.people[t.assignee_idx].name, 18.0, false, kui::ProPresence.Hidden)); }
    let status = st.statuses[t.col_idx];
    card = card.px_pad(10.0).pt(9.0).pb(8.0).flex_col().gap(4.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_start().gap(6.0)
            .child(kui_ui::div(ui).flex_none().mt(1.5).child(render_priority_bars(ui, t.priority)))
            .child(kui_ui::text_el(ui, task_title(t, ui.chinese)).flex_1().min_w_0().text_size(12.2).line_height(16.8).font_medium().text_color(p.ink)))
        .child(kui_ui::div(ui).w_full().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, meta).w_full().truncate().text_size(11.2).line_height(15.5).text_color(p.muted))
            .child(tags))
        .child(kui_ui::div(ui).pt(2.0).w_full().flex_row().items_center().justify_between().gap(5.0)
            .child(kui_ui::div(ui).min_w_0().flex_row().items_center().gap(4.5)
                .child(render_status_glyph(ui, status.icon, 11.5))
                .child(kui_ui::text_el(ui, kui::tr(ui, status.label_en, status.label_zh)).text_size(11.5).text_color(p.muted).whitespace_nowrap()))
            .child(right_meta));
    if hover {
        var shifts = kui_ui::div(ui).absolute().top(6.0).right(6.0).px_pad(2.0).py_pad(1.0).rounded(5.0)
            .border_1().border_color(p.line).bg(p.card).flex_row().items_center().gap(1.0);
        if t.col_idx > 0 { shifts = shifts.child(shift_button(ui, left, true)); }
        if t.col_idx + 1 < st.statuses.len { shifts = shifts.child(shift_button(ui, right, false)); }
        card = card.child(shifts);
    }
    card
}

fn drop_slot(ui: kui_ui::Ui&, id: u64, active: bool, tail: bool) -> kui_ui::El {
    let amt = kui::pro_snappy(ui, id, active);
    if amt < 0.01 { return kui_ui::div(ui); }
    kui_ui::div(ui).w_full().flex_none().mt(if tail { 2.0 * amt } else { 0.0 })
        .mb(if tail { 0.0 } else { 6.0 * amt }).h(3.5 * amt).flex_row().justify_center().opacity(amt)
        .child(kui_ui::div(ui).w_pct(0.72 + 0.28 * amt).h_full().rounded_full().bg(kui::pro_palette().blue))
}

fn quick_row(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64, ci: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let open = st.quick_add_col == ci;
    let id = kui_ui::eid_index(base, 20 + ci);
    let amount = kui::pro_phase(ui, kui_ui::eid_child(id, "fold"), open, 0.24, 0.24);
    let trigger = kui::pro_phase(ui, kui_ui::eid_child(id, "trigger"), !open, 0.20, 0.15);
    var root = kui_ui::div(ui).w_full().flex_col().flex_none();
    if open || amount > 0.002 {
        let pr = prio_from_i64(st.quick_add_prio);
        let add = kui::tr(ui, "Add", "添加");
        let content = kui_ui::div(ui).mt(4.0).w_full().p(9.0).rounded(8.0).bg(p.card)
            .border_1().border_color(p.blue.opacity(0.45)).flex_col().gap(8.0)
            .child(kui_ui::div(ui).w_full().h(24.0).flex_row().items_center()
                .child(kui::input_line(ui, st.quick, kui::tr(ui, "New task title…", "输入新任务标题…"), 12.5, 24.0, p.ink, p.muted, p.accent_soft)))
            .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(plain_button(ui, kui_ui::eid_index(base, 50 + ci), kui::tr(ui, "Priority", "优先级"), 24.0)
                    .px_pad(7.0).rounded(5.0).gap(4.0).bg(p.chip)
                    .child(render_priority_bars(ui, pr))
                    .child(kui_ui::text_el(ui, prio_short_label(ui, pr)).text_size(11.0).text_color(p.muted)))
                .child(kui_ui::div(ui).flex_row().items_center().gap(4.0)
                    .child(plain_button(ui, kui_ui::eid_index(base, 80 + ci), kui::tr(ui, "Cancel", "取消"), 24.0)
                        .w(24.0).child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted)))
                    .child(plain_button(ui, kui_ui::eid_index(base, 65 + ci), add, 28.0)
                        .px_pad(10.0).bg(p.primary).hover_bg(p.primary.opacity(0.90))
                        .child(kui_ui::text_el(ui, add).text_size(12.0).font_medium().text_color(p.on_primary)))));
        root = root.child(kui::pro_fold(ui, kui_ui::eid_child(id, "measure"), amount, 82.0, content));
    }
    if !open || trigger > 0.003 {
        root = root.child(plain_button(ui, id, str(kui::tr(ui, "Add task to ", "添加任务到 "), st.statuses[ci].label_en), 24.0)
            .w_full().mt(1.0).opacity(trigger).child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.5, p.muted)));
    }
    root
}

fn render_columns(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let narrow = ui.viewport_w < 620.0;
    let bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.032) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.024) };
    var cols = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "columns")).w_full().px_pad(10.0).pb(10.0)
        .overflow_x_scroll().flex_row().items_start().gap(7.0);
    for ci in 0..st.statuses.len {
        let column = st.statuses[ci];
        let id = kui_ui::eid_index(kui_ui::eid_child(base, "column"), ci);
        let over = st.drag.active && st.drag.column == ci;
        let amt = kui::pro_phase(ui, kui_ui::eid_child(id, "target"), over, 0.18, 0.18);
        var col = kui_ui::div(ui).id_u64(id).relative().min_h(210.0).p(4.0).rounded(8.0)
            .bg(kui::pro_mix_color(bg, p.accent_soft, amt)).border_1()
            .border_color(kui::pro_mix_color(kgpui::transparent_black(), p.blue.opacity(0.45), amt)).flex_col();
        if narrow { col = col.w(232.0).flex_none(); }
        else { col = col.flex_1().min_w(184.0); }
        var cards = kui_ui::div(ui).w_full().flex_col().gap(5.0).pt(1.0);
        var count: i64 = 0;
        for ti in 0..st.tasks.len {
            let t .= st.tasks[ti];
            if t.col_idx != ci || !st.matches_filters(t) { continue; }
            let slot = kui_ui::eid_index(kui_ui::eid_child(id, "slot"), count);
            cards = cards.child(kui_ui::div(ui).w_full().flex_none().flex_col()
                .child(drop_slot(ui, slot, over && st.drag.slot == count, false))
                .child(st.render_task_card(ui, base, ti)));
            count += 1;
        }
        cards = cards.child(kui_ui::div(ui).w_full().flex_col().flex_none()
            .child(drop_slot(ui, kui_ui::eid_child(id, "tail"), over && st.drag.slot >= count, true))
            .child(st.quick_row(ui, base, ci)));
        var heading: u8[..64] = [];
        if ui.chinese { heading.append(column.label_zh); }
        else { for ch in column.label_en { heading.push(kui::ascii_upper(ch)); } }
        col = col.child(kui_ui::div(ui).h(28.0).w_full().px_pad(6.0).flex_row().items_center().gap(5.0)
            .child(render_status_glyph(ui, column.icon, 12.5))
            .child(kui_ui::text_el(ui, heading).flex_1().min_w_0().text_center().truncate().font_medium().text_size(10.5).text_color(p.muted))
            .child(kui_ui::div(ui).min_w(18.0).h(16.0).px_pad(4.5).rounded(5.0).bg(p.chip).flex_none().flex_row().items_center().justify_center()
                .child(kui::pro_swap_label(ui, kui_ui::eid_child(id, "count"), str(count), 10.5, p.muted, true))))
            .child(cards);
        cols = cols.child(col);
    }
    cols
}

fn board_body(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    if st.loading {
        let phase = if ui.reduced_motion { 0.0 } else { ((kui_ui::now_secs() - st.boot_at) / 1.4) as f32 };
        if !ui.reduced_motion { ui.request_animation_frame(); }
        var row = kui_ui::div(ui).w_full().px_pad(12.0).pb(12.0).flex_row().gap(10.0).overflow_x_scroll().id_u64(kui_ui::eid_child(base, "loading"));
        for i in 0..4 {
            row = row.child(kui_ui::div(ui).flex_1().min_w(196.0).p(8.0).rounded(8.0).bg(p.subtle).flex_col().gap(8.0)
                .opacity(0.8 + 0.2 * cos((phase + i * 0.1) * 6.2831853))
                .child(kui::pro_skeleton_bar(ui, 96.0, 12.0))
                .child(kui::pro_skeleton_bar(ui, 180.0, 92.0))
                .child(kui::pro_skeleton_bar(ui, 180.0, 92.0)));
        }
        return row;
    }
    if st.empty {
        let restore = kui::tr(ui, "Load Sprint 12 tasks", "载入示例迭代任务");
        return kui::pro_empty_state(ui, kui::ProIcon.Tasks, kui::tr(ui, "No tasks in this sprint", "当前迭代暂无任务"),
            kui::tr(ui, "Add tasks in any workflow column or restore the sample Sprint 12 backlog.", "可在任意状态列内快速新建卡片，或载入示例迭代数据。"))
            .child(plain_button(ui, kui_ui::eid_child(base, "restore"), restore, 30.0).px_pad(10.0).bg(p.chip)
                .child(kui_ui::text_el(ui, restore).text_size(12.0).text_color(p.ink)));
    }
    st.render_columns(ui, base)
}

fn section(ui: kui_ui::Ui&, name: const u8[:], content: kui_ui::El) -> kui_ui::El {
    kui_ui::div(ui).w_full().flex_none().flex_col().gap(6.0)
        .child(kui_ui::text_el(ui, name).text_size(11.0).line_height(18.0).font_medium().text_color(kui::pro_palette().muted))
        .child(content)
}

fn chip(ui: kui_ui::Ui&, id: u64, label: const u8[:], on: bool, height: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let t = kui::pro_phase(ui, kui_ui::eid_child(id, "active"), on, 0.16, 0.16);
    plain_button(ui, id, label, height).selected(on).px_pad(8.0).rounded(6.0).gap(5.0)
        .bg(kui::pro_mix_color(p.chip, p.select, t)).hover_bg(if on { p.select } else { p.chip_hover })
        .border_1().border_color(kui::pro_mix_color(p.line_soft, p.line_strong, t))
}

fn chip_text(ui: kui_ui::Ui&, text: const u8[:], on: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var label = kui_ui::text_el(ui, text).whitespace_nowrap().text_size(11.5).text_color(if on { p.strong } else { p.text });
    if on { label = label.font_medium(); }
    label
}

fn subtask_name(key: const u8[:], index: i64) -> const u8[:] {
    let retry: (const u8[:])[3] = ["Inspect idempotency keys", "Cap exponential jitter at 60s", "Replay dead-letter queue fixture"];
    let banner: (const u8[:])[2] = ["Desktop & mobile hero bar", "Persist dismiss cookie"];
    let survey: (const u8[:])[4] = ["Send annual discount survey", "Book 4 founder calls", "Synthesize seat tier feedback", "Share notes in #launch"];
    if key == "NW-224" && index < 3 { return retry[index]; }
    if key == "NW-214" && index < 2 { return banner[index]; }
    if key == "NW-197" && index < 4 { return survey[index]; }
    "Subtask"
}

fn render_subtasks(t: const BoardTask&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let ratio = (t.sub_done as f32) / t.sub_total;
    let id = task_id(base, t);
    var amount = ratio;
    {
        let bar .= ui.state_of(kui_ui::eid_child(id, "progress"));
        if !bar.initialized {
            bar.initialized = true;
            bar.primary_slide = kui_ui::slide_new(ratio);
        }
        bar.primary_slide.duration(ratio, 0.32, ui.reduced_motion);
        let a, moving = bar.primary_slide.value(ui.reduced_motion);
        amount = a;
        if moving { ui.request_animation_frame(); }
    }
    var list = kui_ui::div(ui).w_full().flex_none().pt(6.0).border_t_1().border_color(p.line).flex_col().gap(4.0)
        .child(kui_ui::div(ui).w_full().flex_row().justify_between().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Subtasks", "子任务清单")).text_size(11.0).font_medium().text_color(p.muted))
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(id, "sub-count-drawer"), str(t.sub_done, "/", t.sub_total), 11.0, p.muted, true)))
        .child(kui::pro_spring_bar(ui, amount, if t.sub_done == t.sub_total { p.green } else { p.blue }, 3.5));
    for i in 0..t.sub_total {
        let checked = (t.done_bits & (1 << i)) != 0;
        let label = subtask_name(t.key, i);
        let progress = kui::pro_phase(ui, kui_ui::eid_index(kui_ui::eid_child(id, "checks"), i), checked, 0.18, 0.12);
        let box = kui_ui::div(ui).size(14.0).flex_none().rounded(4.0).flex_row().justify_center().items_center()
            .border_1().border_color(kui::pro_mix_color(p.line_strong, p.blue, progress))
            .bg(kui::pro_mix_color(p.subtle, p.blue, progress))
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.on_primary).opacity(progress));
        list = list.child(plain_button(ui, kui_ui::eid_index(base, 400 + i), label, 29.0).checked(checked)
            .w_full().px_pad(8.0).justify_start().gap(8.0).child(box)
            .child(kui_ui::text_el(ui, label).text_size(12.0).text_color(if checked { p.muted } else { p.ink })));
    }
    list
}

fn task_details(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let t .= st.tasks[st.last_open];
    let p = kui::pro_palette();
    let keys: (const u8[:])[4] = ["prev", "next", "delete", "close"];
    let icons: kui::ProIcon[4] = [kui::ProIcon.ArrowLeft, kui::ProIcon.ArrowRight, kui::ProIcon.Trash, kui::ProIcon.Close];
    let aria: (const u8[:])[4] = [kui::tr(ui, "Previous status", "移至前一状态"), kui::tr(ui, "Next status", "移至下一状态"),
        kui::tr(ui, "Delete task", "删除任务"), kui::tr(ui, "Close details", "关闭详情")];
    var controls = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for j in 0..4 {
        let available = !((j == 0 && t.col_idx == 0) || (j == 1 && t.col_idx + 1 == st.statuses.len));
        controls = controls.child(plain_button(ui, kui_ui::eid_child(base, keys[j]), aria[j], 26.0)
            .disabled(!available).opacity(if available { 1.0 } else { 0.35 }).w(26.0)
            .child(kui::pro_icon(ui, icons[j], 15.0, p.muted)));
    }
    var body = kui_ui::div(ui).w_full().flex_none().flex_col().gap(14.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
            .child(kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, t.key).text_size(12.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, str("·  ", t.created)).text_size(12.0).text_color(p.muted)))
            .child(controls))
        .child(kui_ui::div(ui).w_full().h(34.0).px_pad(8.0).py_pad(5.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
            .flex_row().items_center().child(kui::input_line(ui, st.title, kui::tr(ui, "Task title", "任务标题"), 14.0, 22.0, p.ink, p.muted, p.accent_soft)));
    let strip_id = kui_ui::eid_child(base, "status-strip");
    let thumb = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kgpui::white() };
    var states = kui_ui::div(ui).id_u64(strip_id).relative().w_full().p(2.0).rounded(8.0).bg(p.chip).flex_row().flex_wrap().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui, strip_id, kui_ui::eid_index(base, 200 + t.col_idx), 6.0, thumb, p.line, true));
    for j in 0..st.statuses.len {
        let on = t.col_idx == j;
        let status = st.statuses[j];
        let id = kui_ui::eid_index(base, 200 + j);
        states = states.child(plain_button(ui, id, status.label_en, 24.0).selected(on).px_pad(7.0).gap(4.5)
            .hover_bg(if on { kgpui::transparent_black() } else { p.hover })
            .child(render_status_glyph(ui, status.icon, 11.0))
            .child(chip_text(ui, status.label_en, on)));
    }
    body = body.child(section(ui, kui::tr(ui, "Status", "状态"), states));
    var priorities = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    var estimates = kui_ui::div(ui).w_full().flex_row().gap(5.0);
    let sizes: (const u8[:])[4] = ["S", "M", "L", "XL"];
    for j in 0..4 {
        let pr = prio_from_i64(j);
        let on = t.priority == pr || (pr == TaskPriority.High && t.priority == TaskPriority.Urgent);
        let label = prio_short_label(ui, pr);
        priorities = priorities.child(chip(ui, kui_ui::eid_index(base, 300 + j), label, on, 26.0)
            .child(render_priority_bars(ui, pr)).child(chip_text(ui, label, on)));
        let sel = t.estimate == sizes[j];
        estimates = estimates.child(chip(ui, kui_ui::eid_index(base, 310 + j), sizes[j], sel, 24.0)
            .child(chip_text(ui, sizes[j], sel)));
    }
    body = body.child(section(ui, kui::tr(ui, "Priority", "优先级"), priorities))
        .child(section(ui, kui::tr(ui, "Estimate", "工作量预估"), estimates));
    var people = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    for j in 0..st.people.len {
        let name = st.people[j].name;
        let selected = j == t.assignee_idx;
        people = people.child(chip(ui, kui_ui::eid_index(base, 320 + j), name, selected, 26.0).rounded_full().pl(4.0).pr(8.0)
            .child(kui::pro_person_avatar(ui, name, 16.0, false, kui::ProPresence.Hidden))
            .child(chip_text(ui, name, selected)));
    }
    body = body.child(section(ui, kui::tr(ui, "Assignee", "负责人"), people));
    var labels = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    for j in 0..st.labels.len {
        let lbl = st.labels[j];
        let on = (t.label_mask & (1 << j)) != 0;
        labels = labels.child(chip(ui, kui_ui::eid_index(base, 360 + j), lbl.label, on, 24.0).rounded_full()
            .child(kui_ui::div(ui).size(6.5).rounded_full().bg(kui_ui::rgb(lbl.color_rgb)))
            .child(chip_text(ui, lbl.label, on)));
    }
    body = body.child(section(ui, kui::tr(ui, "Labels", "标签"), labels));
    if t.sub_total > 0 { body = body.child(render_subtasks(t, ui, base)); }
    body
}

fn with_detail_drawer(st: const TaskBoardBlock&, ui: kui_ui::Ui&, base: u64, panel: kui_ui::El) -> kui_ui::El {
    let open = st.open_task_idx >= 0;
    let amt = kui::pro_phase(ui, kui_ui::eid_child(base, "drawer-presence"), open, 0.22, 0.16);
    if st.last_open < 0 || (!open && amt <= 0.003) { return panel; }
    let p = kui::pro_palette();
    let e = kui::pro_ease(amt);
    let key = task_id(base, st.tasks[st.last_open]);
    let width = min(if ui.viewport_w < 620.0 { 320.0 } else { 336.0 }, ui.viewport_w - 42.0);
    let sheet = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "sheet")).role(kgpui::Role.Dialog)
        .aria_label(kui::tr(ui, "Task details", "任务详情")).relative().left(36.0 * (1.0 - e)).opacity(e)
        .w(width).flex_none().h_full().p(16.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong)
        .shadow_lg().overflow_y_scroll().flex_col()
        .child(kui::pro_view_transition(ui, kui_ui::eid_child(base, "drawer-body"), key as i64, st.task_details(ui, base)).flex_none());
    let scrim = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "scrim")).absolute().inset_0()
        .bg(kgpui::hsla(0.0, 0.0, 0.0, (if p.dark { 0.36 } else { 0.14 }) * e))
        .p(8.0).flex_row().justify_end().child(sheet);
    panel.child(scrim)
}
