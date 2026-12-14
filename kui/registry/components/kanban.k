// Kanban — Priority-grouped issue board with List view, scope tabs, filters, sort menu,
// New task composer, and full inline Issue Detail (sub-issues, activity log, properties editor).
// Reference: registry/src/components/kanban.rs. Each card has a stable id independent of its order.

namespace kui_kanban;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.text;
import primitives.editor;
import primitives.clipboard;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const SVG_FUNNEL: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_SORT_AZ: const u8[:] = "<path d=\"M15.9367 2L16.417 2.45852C16.8461 2.8682 17.0606 3.07305 16.9851 3.2471C16.9096 3.42115 16.6062 3.42115 15.9993 3.42115H8.56617C5.49108 3.42115 2.88649 5.34451 2 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8.02139 22L7.58291 21.5792C7.15391 21.1674 6.93942 20.9616 7.01491 20.7866C7.0904 20.6117 7.39375 20.6117 8.00043 20.6117H15.432C18.5102 20.6117 21.1169 18.6739 22 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15 9.5H17.9474C18.5675 9.5 18.8775 9.5 18.9601 9.70009C19.0427 9.90019 18.8317 10.1402 18.4098 10.6203L15.9846 13.3797C15.5627 13.8598 15.3517 14.0998 15.4343 14.2999C15.5169 14.5 15.8269 14.5 16.447 14.5H19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 14.5L4.75464 10.5877C5.07987 9.86258 5.24249 9.5 5.5 9.5C5.75751 9.5 5.92013 9.86258 6.24536 10.5877L8 14.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 12H12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_STAR_FILLED: const u8[:] = "<path d=\"M13.7276 3.44418L15.4874 6.99288C15.7274 7.48687 16.3673 7.9607 16.9073 8.05143L20.0969 8.58575C22.1367 8.92853 22.6167 10.4206 21.1468 11.8925L18.6671 14.3927C18.2471 14.8161 18.0172 15.6327 18.1471 16.2175L18.8571 19.3125C19.417 21.7623 18.1271 22.71 15.9774 21.4296L12.9877 19.6452C12.4478 19.3226 11.5579 19.3226 11.0079 19.6452L8.01827 21.4296C5.8785 22.71 4.57865 21.7522 5.13859 19.3125L5.84851 16.2175C5.97849 15.6327 5.74852 14.8161 5.32856 14.3927L2.84884 11.8925C1.389 10.4206 1.85895 8.92853 3.89872 8.58575L7.08837 8.05143C7.61831 7.9607 8.25824 7.48687 8.49821 6.99288L10.258 3.44418C11.2179 1.51861 12.7777 1.51861 13.7276 3.44418Z\" fill=\"currentColor\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_COMMENT_BUBBLE: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.1257 12H12.0007M8.125 12H8M16.125 12H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.2\"></path>";
const SVG_PAPERCLIP_META: const u8[:] = "<path d=\"M5.82338 12L4.27922 10.4558C2.57359 8.75022 2.57359 5.98485 4.27922 4.27922C5.98485 2.57359 8.75022 2.57359 10.4558 4.27922L19.7208 13.5442C21.4264 15.2498 21.4264 18.0152 19.7208 19.7208C18.0152 21.4264 15.2498 21.4264 13.5442 19.7208L10.0698 16.2464C9.00379 15.1804 9.00379 13.4521 10.0698 12.386C11.1358 11.32 12.8642 11.32 13.9302 12.386L15.8604 14.3162\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_STATUS_REVIEW: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5.4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" opacity=\"0.3\"></circle><path d=\"M7 3.4A3.6 3.6 0 0 1 7 10.6Z\" fill=\"currentColor\"></path>";
const SVG_STATUS_PROGRESS: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5.4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" opacity=\"0.3\"></circle><path d=\"M7 3.4A3.6 3.6 0 0 1 10.6 7H7Z\" fill=\"currentColor\"></path>";
const SVG_STATUS_ATTENTION: const u8[:] = "<path d=\"M7 2.2 12.4 11.4H1.6Z\" fill=\"currentColor\" stroke=\"currentColor\" stroke-width=\"1.2\" stroke-linejoin=\"round\"></path>";
const SVG_STATUS_FIXED: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"3.5\" fill=\"currentColor\"></circle>";
const SVG_MARK_DONE: const u8[:] = "<path d=\"M3.5 8.5l3 3 6-7\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_CHECK_TICK: const u8[:] = "<path d=\"M5 13.5L9 17.5L19 6.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2.1\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_SUB_DONE: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"7\" fill=\"currentColor\"></circle><path d=\"M4.8 8.2l2.1 2.1 4.3-4.6\" fill=\"none\" stroke=\"#ffffff\" stroke-width=\"1.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum KanbanViewMode {
    Board,
    List,
}

enum KanbanScope {
    All,
    Open,
    Completed,
}

enum KanbanSort {
    Manual,
    Title,
    Comments,
    Status,
}

enum KanbanTone {
    Low,
    Medium,
    High,
    Done,
}

enum KanbanStatus {
    Review,
    Attention,
    Progress,
    Fixed,
}

fn assignee_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Alex Morgan",
        1 => "Maya Lin",
        2 => "Sam Rivera",
        3 => "Devon Park",
        _ => "Triage Agent",
    }
}

fn assignee_is_agent(idx: i64) -> bool {
    idx == 4
}

fn label_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Auth",
        1 => "Billing",
        2 => "Performance",
        3 => "Mobile",
        4 => "Infra",
        _ => "Settings",
    }
}

fn label_color(idx: i64) -> kgpui::Hsla {
    match idx {
        0 => kui_ui::rgb(0x4fb0fe),
        1 => kui_ui::rgb(0xf04438),
        2 => kui_ui::rgb(0xe8b000),
        3 => kui_ui::rgb(0xa651f0),
        4 => kui_ui::rgb(0x4fc3b4),
        _ => kui_ui::rgb(0x7dcf9f),
    }
}

fn project_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Overview",
        1 => "Authentication",
        2 => "Checkout v2",
        _ => "Analytics",
    }
}

fn status_from_i64(v: i64) -> KanbanStatus {
    match v & 3 {
        1 => KanbanStatus.Attention,
        2 => KanbanStatus.Progress,
        3 => KanbanStatus.Fixed,
        _ => KanbanStatus.Review,
    }
}

fn status_label(ui: kui_ui::Ui&, st: KanbanStatus) -> const u8[:] {
    match st {
        Review => kui::tr(ui, "Ready for review", "待评审"),
        Attention => kui::tr(ui, "Needs attention", "需关注"),
        Progress => kui::tr(ui, "In progress", "进行中"),
        Fixed => kui::tr(ui, "Fixed", "已修复"),
    }
}

fn status_color(st: KanbanStatus, p: kui::ProPalette) -> kgpui::Hsla {
    match st {
        Review => p.blue,
        Attention => p.amber,
        Progress => p.purple,
        Fixed => p.green_ink,
    }
}

fn status_svg(st: KanbanStatus) -> const u8[:] {
    match st {
        Review => SVG_STATUS_REVIEW,
        Attention => SVG_STATUS_ATTENTION,
        Progress => SVG_STATUS_PROGRESS,
        Fixed => SVG_STATUS_FIXED,
    }
}

fn status_urgency(v: i64) -> i64 {
    match v & 3 {
        1 => 4, // Attention
        2 => 3, // Progress
        0 => 2, // Review
        _ => 1, // Fixed
    }
}

fn render_priority_mark(ui: kui_ui::Ui&, tone: KanbanTone, p: kui::ProPalette) -> kui_ui::El {
    let is_done = match tone { Done => true, _ => false };
    if is_done {
        return kui_ui::div(ui)
            .w(16.0).h(16.0).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_svg(ui, SVG_MARK_DONE, 14.0, 16.0, p.green_ink));
    }
    let active: i64 = match tone {
        Low => 1,
        Medium => 2,
        High => 3,
        Done => 0,
    };
    let bar_col = match tone {
        Low => p.blue,
        Medium => p.amber,
        High => p.red,
        Done => p.green_ink,
    };
    let dim_col = p.line_strong;
    kui_ui::div(ui)
        .w(16.0).h(14.0).flex_none()
        .flex_row().items_end().justify_center().gap(2.0)
        .child(kui_ui::div(ui).w(2.5).h(5.0).rounded(1.0).bg(if active >= 1 { bar_col } else { dim_col }))
        .child(kui_ui::div(ui).w(2.5).h(8.0).rounded(1.0).bg(if active >= 2 { bar_col } else { dim_col }))
        .child(kui_ui::div(ui).w(2.5).h(11.0).rounded(1.0).bg(if active >= 3 { bar_col } else { dim_col }))
}

fn render_assignee_avatar(ui: kui_ui::Ui&, a_idx: i64, size_px: f32) -> kui_ui::El {
    let name = assignee_name(a_idx);
    if assignee_is_agent(a_idx) {
        return kui::pro_agent_avatar(ui, name, size_px);
    }
    kui::pro_person_avatar(ui, name, size_px)
}


fn seed(kb: KanbanScreen&) {
    kb.cards.push(KanbanCard { key: "NOR-142", title: "Reset password flow issue",
        desc: "Users who signed up with Google but later added a password can't reset it.",
        column: 0, status: KanbanStatus.Review, assignee: 0, label_mask: 1, comments: 32, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-143", title: "Avatar upload ignores crop",
        desc: "The cropped area is shown in the editor, but the full image is saved.",
        column: 0, status: KanbanStatus.Progress, assignee: 1, label_mask: 32, comments: 8, attachments: 2 });
    kb.cards.push(KanbanCard { key: "NOR-144", title: "Export settings to CSV",
        desc: "Admins want to download the workspace settings as a CSV for their audits.",
        column: 0, status: KanbanStatus.Progress, assignee: 2, label_mask: 32, comments: 6, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-145", title: "Session tokens expire too early",
        desc: "Sessions end after 20 minutes instead of the expected 24 hours, so people sign in again and again.",
        column: 1, status: KanbanStatus.Attention, assignee: 3, label_mask: 1, comments: 32, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-146", title: "Broken password reset link",
        desc: "Reset emails go out, but the magic link opens a 404 page.",
        column: 1, status: KanbanStatus.Review, assignee: 0, label_mask: 1, comments: 32, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-147", title: "Slow dashboard load",
        desc: "The analytics dashboard takes 6–8 seconds to render.",
        column: 1, status: KanbanStatus.Review, assignee: 4, label_mask: 4, comments: 14, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-148", title: "Checkout fails on Safari",
        desc: "Customers on Safari 17 can't complete a purchase in the checkout flow.",
        column: 2, status: KanbanStatus.Attention, assignee: 2, label_mask: 2, comments: 32, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-149", title: "Video calls drop after 10 minutes",
        desc: "Calls with more than four people end without a warning after about ten minutes.",
        column: 2, status: KanbanStatus.Attention, assignee: 3, label_mask: 16, comments: 18, attachments: 2 });
    kb.cards.push(KanbanCard { key: "NOR-150", title: "Webhook retries pile up",
        desc: "Failed deliveries retry every second instead of backing off, and the queue keeps growing.",
        column: 2, status: KanbanStatus.Review, assignee: 4, label_mask: 18, comments: 9, attachments: 1 });
    kb.cards.push(KanbanCard { key: "NOR-151", title: "WebSocket disconnects",
        desc: "Live updates stopped after the connection idled for a minute.",
        column: 3, status: KanbanStatus.Fixed, assignee: 1, label_mask: 16, comments: 32, attachments: 0 });
    kb.cards.push(KanbanCard { key: "NOR-152", title: "Mobile app crash on login",
        desc: "Order creation failed now and then, leaving people with lost carts.",
        column: 3, status: KanbanStatus.Fixed, assignee: 0, label_mask: 9, comments: 32, attachments: 0 });
    for i in 0..kb.cards.len { kb.order.push(i); kb.cards[i].id.append(str("c",i+1)); }
    kb.subs.push(KanbanSubIssue { card: 0, title: "Verify Google OAuth + password credential merge", done: true });
    kb.subs.push(KanbanSubIssue { card: 0, title: "Allow password reset token for hybrid accounts", done: true });
    kb.subs.push(KanbanSubIssue { card: 0, title: "Add integration test for reset confirmation", done: false });
    kb.activity.push(KanbanActivity { card: 0, actor: 4, body: "linked Sentry issue #4812", time: "2d ago" });
    kb.activity.push(KanbanActivity { card: 0, actor: 1,
        body: "Reproduced on staging — the identity lookup stops at the OAuth provider record before checking password_hash.",
        time: "3h ago", comment: true });
}

struct KanbanColumn {
    id: u8[..64],
    label: u8[..128],
    label_zh: u8[..128] = [],
    tone: KanbanTone,
}

struct KanbanCard {
    key: u8[..48],
    id: u8[..48] = [],
    title: u8[..256],
    desc: u8[..256] = [],
    column: i64 = 0,
    status: KanbanStatus = KanbanStatus.Review,
    assignee: i64 = 0,
    label_mask: i64 = 0,
    project: i64 = 0,
    comments: i64 = 0,
    attachments: i64 = 0,
    created: u8[..32] = "3d ago",
    updated: u8[..32] = "18m ago",
    removed: bool = false,
}

struct KanbanSubIssue {
    card: i64,
    title: u8[..256],
    done: bool = false,
}

struct KanbanActivity {
    card: i64,
    actor: i64 = 0,
    body: u8[..320],
    time: u8[..32] = "Just now",
    comment: bool = false,
}

enum KanbanEvent { Navigate, SelectCard, CloseCard, CreateCard, MoveCard, UpdateCard, CommentAdded, FavoriteChanged, DeleteCard }
struct Change {
    kind: KanbanEvent,
    card: i64 = -1,
    from_col: i64 = -1,
    to_col: i64 = -1,
}

enum Popup { Closed, Filter, Sort, Status, Priority, Assignee, Labels, Project }
struct Drag {
    index: i64 = -1,
    x: f32 = 0.0,
    y: f32 = 0.0,
    active: bool = false,
    column: i64 = -1,
    slot: i64 = -1,
}

struct KanbanScreen {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    shell: kui::AppShell = kui::AppShell { id_str: "kanban-shell", preset: kui::AppShellPreset.Issues, active_nav: 3, sidebar_width: 272.0, has_work_area: false, panel_open: false },
    user_name: const u8[:] = "Alex Morgan",
    user_email: const u8[:] = "alex@acme.ai",
    standalone: bool = false,
    active_nav: i64 = 3,
    sidebar_open: bool = true,
    view_mode: KanbanViewMode = KanbanViewMode.Board,
    scope: KanbanScope = KanbanScope.All,
    sort: KanbanSort = KanbanSort.Manual,
    starred: bool = false,
    loading: bool = false,
    empty: bool = false,
    filter_status_mask: i64 = 0,
    filter_label_mask: i64 = 0,
    filter_assignee: i64 = -1,
    search_open: bool = false,
    popup: Popup = Popup.Closed,
    composer_open: bool = false,
    composer_col: i64 = 0,
    composer_status: KanbanStatus = KanbanStatus.Review,
    composer_assignee: i64 = 0,
    composer_label: i64 = 1,
    composer_attachments: i64 = 0,
    create_more: bool = false,
    next_seq: i64 = 153,
    focused: i64 = 0,
    open_issue_idx: i64 = -1,
    sub_open: bool = false,
    drag: Drag = Drag {},
    search: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search },
    title: kui::Editor = kui::Editor { id: 0 },
    desc: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Multi },
    comment: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Multi },
    sub: kui::Editor = kui::Editor { id: 0 },
    draft: kui::Editor = kui::Editor { id: 0 },
    details: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Multi },
    columns: KanbanColumn[..24] = [],
    cards: KanbanCard[..128] = [],
    order: i64[..128] = [],
    subs: KanbanSubIssue[..192] = [],
    activity: KanbanActivity[..384] = [],
    events: Change[..32] = [],
}

fn new(id: const u8[:] = "kanban") -> KanbanScreen {
    var kb = KanbanScreen { id_str: id };
    let base = kui_ui::eid_hash(id);
    kb.search.id = kui_ui::eid_child(base,"search");
    kb.title.id = kui_ui::eid_child(base,"title");
    kb.desc.id = kui_ui::eid_child(base,"description");
    kb.comment.id = kui_ui::eid_child(base,"comment");
    kb.sub.id = kui_ui::eid_child(base,"sub-issue");
    kb.draft.id = kui_ui::eid_child(base,"modal-title");
    kb.details.id = kui_ui::eid_child(base,"modal-description");
    kb.columns.push(KanbanColumn { id: "low", label: "Low priority", label_zh: "低优先级", tone: KanbanTone.Low });
    kb.columns.push(KanbanColumn { id: "medium", label: "Medium priority", label_zh: "中优先级", tone: KanbanTone.Medium });
    kb.columns.push(KanbanColumn { id: "high", label: "High priority", label_zh: "高优先级", tone: KanbanTone.High });
    kb.columns.push(KanbanColumn { id: "done", label: "Completed", label_zh: "已完成", tone: KanbanTone.Done });
    kb.seed();
    kb
}

fn with_workspace(kb: KanbanScreen, name: const u8[:]) -> KanbanScreen {
    KanbanScreen { workspace: name, ..kb }
}

fn with_user(kb: KanbanScreen, name: const u8[:], email: const u8[:]) -> KanbanScreen {
    KanbanScreen { user_name: name, user_email: email, ..kb }
}

fn column_index(kb: const KanbanScreen&, id: const u8[:]) -> i64 {
    for j in 0..kb.columns.len { if kb.columns[j].id == id { return j; } }
    -1
}

fn with_columns(kb: KanbanScreen&, cols: const KanbanColumn[:]) -> bool {
    if cols.len == 0 || cols.len > 24 { return false; }
    for j in 0..cols.len {
        if cols[j].id.len == 0 { return false; }
        for k in 0..j { if cols[k].id == cols[j].id { return false; } }
    }
    // Rebinding a column by id keeps the original cards when the host
    // only changes the display order. Orphaned cards go to the first column.
    var mapping: i64[24] = [0;24];
    for i in 0..kb.columns.len {
        for j in 0..cols.len {
            if kb.columns[i].id == cols[j].id { mapping[i] = j; break; }
        }
    }
    for j in 0..kb.cards.len { kb.cards[j].column = mapping[kb.cards[j].column]; }
    kb.columns.clear();
    kb.columns.append(cols);
    kb.composer_col = 0;
    kb.drag = Drag {};
    kb.popup = Popup.Closed;
    true
}

fn done_column(kb: const KanbanScreen&, col: i64) -> bool {
    kb.columns[col].tone == KanbanTone.Done
}

fn col_title(kb: const KanbanScreen&, ui: const kui_ui::Ui&, col: i64) -> const u8[:] {
    if ui.chinese && kb.columns[col].label_zh.len > 0 { return kb.columns[col].label_zh; }
    kb.columns[col].label
}

fn uppercase(value: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    for ch in value { out.push(if ch >= 'a' && ch <= 'z' { ch-32 } else { ch }); }
    out
}

fn with_loading(kb: KanbanScreen, loading: bool) -> KanbanScreen { KanbanScreen { loading: loading, ..kb } }
fn with_empty(kb: KanbanScreen, empty: bool) -> KanbanScreen { KanbanScreen { empty: empty, ..kb } }
fn with_standalone(kb: KanbanScreen, value: bool) -> KanbanScreen { KanbanScreen { standalone: value, ..kb } }
fn with_view_mode(kb: KanbanScreen, mode: KanbanViewMode) -> KanbanScreen { KanbanScreen { view_mode: mode, ..kb } }
fn with_scope(kb: KanbanScreen, scope: KanbanScope) -> KanbanScreen { KanbanScreen { scope: scope, ..kb } }
fn set_loading(kb: KanbanScreen&, loading: bool) { kb.loading = loading; }
fn set_empty(kb: KanbanScreen&, empty: bool) { kb.empty = empty; }
fn set_view_mode(kb: KanbanScreen&, mode: KanbanViewMode) { kb.view_mode = mode; }
fn set_scope(kb: KanbanScreen&, scope: KanbanScope) { kb.scope = scope; }

fn emit(kb: KanbanScreen&, change: Change) {
    if kb.events.len == 32 { kb.events.clear(); }
    kb.events.push(change);
}

fn with_cards(kb: KanbanScreen&, cards: const KanbanCard[:]) -> bool {
    if cards.len > 128 { return false; }
    for c in cards { if c.column < 0 || c.column >= kb.columns.len { return false; } }
    kb.cards.clear(); kb.order.clear(); kb.subs.clear(); kb.activity.clear();
    for i in 0..cards.len {
        kb.cards.push(cards[i]);
        kb.order.push(i);
    }
    kb.focused = if cards.len > 0 { 0 } else { -1 };
    kb.open_issue_idx = -1;
    kb.empty = false;
    kb.next_seq = 142+cards.len;
    true
}

fn status_index(st: KanbanStatus) -> i64 {
    match st { Review => 0, Attention => 1, Progress => 2, Fixed => 3 }
}

fn trimmed(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi = s.len;
    while lo < hi && s[lo] <= 32 { lo += 1; }
    while hi > lo && s[hi-1] <= 32 { hi -= 1; }
    s[lo..hi]
}

fn matches_card(kb: const KanbanScreen&, c: const KanbanCard&) -> bool {
    if kb.empty || c.removed { return false; }
    if kb.filter_status_mask != 0 && (kb.filter_status_mask & (1 << status_index(c.status))) == 0 { return false; }
    if kb.filter_assignee >= 0 && kb.filter_assignee != c.assignee { return false; }
    if kb.filter_label_mask != 0 && (kb.filter_label_mask & c.label_mask) == 0 { return false; }
    let q = trimmed(kb.search.value);
    if q.len == 0 || kui::contains_ci(c.key,q) || kui::contains_ci(c.title,q) || kui::contains_ci(c.desc,q) { return true; }
    for i in 0..6 { if (c.label_mask & (1 << i)) != 0 && kui::contains_ci(label_name(i),q) { return true; } }
    false
}

fn scope_counts(kb: const KanbanScreen&) -> i64, i64, i64 {
    var opened: i64 = 0;
    var done: i64 = 0;
    for c in kb.cards {
        if kb.matches_card(c) { if kb.done_column(c.column) { done += 1; } else { opened += 1; } }
    }
    return opened+done,opened,done;
}

fn in_scope(kb: const KanbanScreen&, col: i64) -> bool {
    match kb.scope { All => true, Open => !kb.done_column(col), Completed => kb.done_column(col) }
}

fn filter_count(kb: const KanbanScreen&) -> i64 {
    var n: i64 = 0;
    for i in 0..4 { if (kb.filter_status_mask & (1 << i)) != 0 { n += 1; } }
    if kb.filter_assignee >= 0 { n += 1; }
    if kb.filter_label_mask != 0 { n += 1; }
    if trimmed(kb.search.value).len > 0 { n += 1; }
    n
}

fn clear_filters(kb: KanbanScreen&) {
    kb.filter_status_mask = 0;
    kb.filter_label_mask = 0;
    kb.filter_assignee = -1;
    kb.search.set_text("");
    kb.search_open = false;
    kb.popup = Popup.Closed;
}

fn before(kind: KanbanSort, a: const KanbanCard&, b: const KanbanCard&) -> bool {
    if kind == KanbanSort.Comments { return a.comments > b.comments; }
    if kind == KanbanSort.Status { return status_urgency(status_index(a.status)) > status_urgency(status_index(b.status)); }
    if kind == KanbanSort.Title {
        for i in 0..min(a.title.len,b.title.len) {
            if a.title[i] != b.title[i] { return a.title[i] < b.title[i]; }
        }
        return a.title.len < b.title.len;
    }
    false
}

// A separate sequence preserves stable ids, sub-issues and history when the order changes.
fn visible_card_indices(kb: const KanbanScreen&, col: i64) -> i64[>..] {
    var out: i64[>..] = [];
    for i in kb.order {
        if kb.cards[i].column != col || !kb.matches_card(kb.cards[i]) { continue; }
        var j = out.len;
        out.push(i);
        while j > 0 && before(kb.sort,kb.cards[i],kb.cards[out[j-1]]) {
            out[j] = out[j-1];
            j -= 1;
        }
        out[j] = i;
    }
    out
}

fn visible(kb: const KanbanScreen&) -> i64[>..] {
    var out: i64[>..] = [];
    for c in 0..kb.columns.len {
        if kb.in_scope(c) { let ids = kb.visible_card_indices(c); out.append(ids); }
    }
    out
}

fn record(kb: KanbanScreen&, i: i64, text: const u8[:], comment: bool = false) {
    var item = KanbanActivity { card: i, body: "", comment: comment };
    item.body.append(text[0..min(text.len,320)]);
    if kb.activity.len == 384 {
        for n in 1..384 { kb.activity[n-1] = kb.activity[n]; }
        kb.activity.resize(383);
    }
    kb.activity.push(item);
    kb.cards[i].updated = "Just now";
}

fn open_card(kb: KanbanScreen&, i: i64) {
    if i < 0 || i >= kb.cards.len || kb.cards[i].removed { return; }
    kb.focused = i;
    kb.open_issue_idx = i;
    kb.title.set_text(kb.cards[i].title);
    kb.desc.set_text(kb.cards[i].desc);
    kb.comment.set_text("");
    kb.sub.set_text("");
    kb.sub_open = false;
    kb.popup = Popup.Closed;
    kb.emit(Change { kind: KanbanEvent.SelectCard, card: i });
}

fn close_card(kb: KanbanScreen&) {
    kb.open_issue_idx = -1;
    kb.sub_open = false;
    kb.popup = Popup.Closed;
    kb.emit(Change { kind: KanbanEvent.CloseCard });
}

fn move_card(kb: KanbanScreen&, i: i64, col: i64, pos: i64 = -1) -> bool {
    if i < 0 || i >= kb.cards.len || kb.cards[i].removed || col < 0 || col >= kb.columns.len { return false; }
    let old = kb.cards[i].column;
    var order: i64[>..] = [];
    var insert: i64 = -1;
    var tail: i64 = -1;
    var n: i64 = 0;
    for index in kb.order {
        if index == i { continue; }
        if kb.cards[index].column == col {
            if pos == n { insert = order.len; }
            n += 1;
            tail = order.len+1;
        }
        order.push(index);
    }
    if insert < 0 { insert = if tail < 0 { order.len } else { tail }; }
    kb.order.clear();
    kb.order.append(order[0..insert]);
    kb.order.push(i);
    kb.order.append(order[insert..]);
    if old != col {
        kb.cards[i].column = col;
        if kb.done_column(col) { kb.cards[i].status = KanbanStatus.Fixed; }
        else if kb.cards[i].status == KanbanStatus.Fixed { kb.cards[i].status = KanbanStatus.Progress; }
        let message = str("moved this issue to ",kb.columns[col].label);
        kb.record(i,message);
    }
    kb.emit(Change { kind: KanbanEvent.MoveCard, card: i, from_col: old, to_col: col });
    true
}

fn create_issue(kb: KanbanScreen&, name: const u8[:], desc: const u8[:], column: i64, status: KanbanStatus) -> i64 {
    let title = trimmed(name);
    if title.len == 0 || title.len > 256 || desc.len > 256 { return -1; }
    var i = kb.cards.len;
    for idx in 0..kb.cards.len { if kb.cards[idx].removed { i = idx; break; } }
    if i >= 128 { return -1; }
    let col = if column >= 0 && column < kb.columns.len { column } else { 0 };
    var c = KanbanCard { key: "", title: "", column: col, status: if kb.done_column(col) { KanbanStatus.Fixed } else { status },
        assignee: kb.composer_assignee, label_mask: kb.composer_label, attachments: kb.composer_attachments,
        created: "Just now", updated: "Just now" };
    c.id.append(str("iss-",kb.next_seq));
    c.key.append(str("NOR-",kb.next_seq));
    c.title.append(title);
    c.desc.append(desc);
    if i == kb.cards.len { kb.cards.push(c); } else { kb.cards[i] = c; }
    kb.next_seq += 1;
    kb.empty = false;
    kb.focused = i;
    kb.order.push(i);
    var n = kb.order.len-1;
    while n > 0 { kb.order[n] = kb.order[n-1]; n -= 1; }
    kb.order[0] = i;
    kb.record(i,"created this issue");
    kb.emit(Change { kind: KanbanEvent.CreateCard, card: i });
    i
}

fn add_comment(kb: KanbanScreen&, i: i64, text: const u8[:]) -> bool {
    let body = trimmed(text);
    if i < 0 || i >= kb.cards.len || kb.cards[i].removed || body.len == 0 || body.len > 256 { return false; }
    kb.record(i,body,true);
    kb.cards[i].comments += 1;
    kb.emit(Change { kind: KanbanEvent.CommentAdded, card: i });
    true
}

fn add_sub(kb: KanbanScreen&, i: i64, text: const u8[:]) -> bool {
    let title = trimmed(text);
    if title.len == 0 || title.len > 256 || i < 0 || i >= kb.cards.len || kb.cards[i].removed { return false; }
    if kb.subs.len == 192 { return false; }
    var sub = KanbanSubIssue { card: i, title: "" };
    sub.title.append(title);
    kb.subs.push(sub);
    kb.cards[i].updated = "Just now";
    kb.emit(Change { kind: KanbanEvent.UpdateCard, card: i });
    true
}

fn remove_card(kb: KanbanScreen&, i: i64) {
    if i < 0 || i >= kb.cards.len || kb.cards[i].removed { return; }
    kb.cards[i].removed = true;
    var n: i64 = 0;
    for j in 0..kb.order.len {
        if kb.order[j] != i { kb.order[n] = kb.order[j]; n += 1; }
    }
    kb.order.resize(n);
    n = 0;
    for j in 0..kb.subs.len {
        if kb.subs[j].card != i { kb.subs[n] = kb.subs[j]; n += 1; }
    }
    kb.subs.resize(n);
    n = 0;
    for j in 0..kb.activity.len {
        if kb.activity[j].card != i { kb.activity[n] = kb.activity[j]; n += 1; }
    }
    kb.activity.resize(n);
    kb.emit(Change { kind: KanbanEvent.DeleteCard, card: i });
    kb.focused = -1;
    kb.close_card();
}

fn action(base: u64, name: const u8[:]) -> u64 { kui_ui::eid_child(base,name) }
fn hit(ui: const kui_ui::Ui&, base: u64, name: const u8[:]) -> bool { ui.was_clicked(action(base,name)) }
fn card_id(base: u64, i: i64) -> u64 { kui_ui::eid_index(action(base,"card"),i) }
fn column_id(base: u64, col: i64) -> u64 { kui_ui::eid_index(action(base,"column"),col) }
fn plus_id(base: u64, col: i64) -> u64 { kui_ui::eid_index(action(base,"new-in"),col) }

fn modal(kb: KanbanScreen&, ui: kui_ui::Ui&, col: i64 = -1) {
    if col >= 0 {
        kb.composer_col = col;
        kb.composer_status = if kb.done_column(col) { KanbanStatus.Fixed } else { KanbanStatus.Review };
    }
    kb.composer_open = true;
    kb.composer_attachments = 0;
    kb.draft.set_text("");
    kb.details.set_text("");
    kb.popup = Popup.Closed;
    ui.set_focus(kb.draft.id);
}

fn submit(kb: KanbanScreen&, ui: kui_ui::Ui&) {
    let title = kb.draft.value;
    let body = kb.details.value;
    if kb.create_issue(title,body,kb.composer_col,kb.composer_status) >= 0 {
        if kb.create_more { kb.modal(ui); }
        else { kb.composer_open = false; ui.clear_focus(); }
    }
}

fn step(kb: KanbanScreen&, ui: kui_ui::Ui&, delta: i64) {
    let ids = kb.visible();
    if ids.len == 0 { return; }
    var pos: i64 = 0;
    for j in 0..ids.len { if ids[j] == kb.focused { pos = j; break; } }
    let i = ids[max(0,min(ids.len-1,pos+delta))];
    if kb.open_issue_idx >= 0 {
        if i != kb.open_issue_idx { kb.open_card(i); ui.clear_focus(); }
    } else {
        kb.focused = i;
        ui.set_focus(card_id(kui_ui::eid_hash(kb.id_str),i),true);
    }
}

fn shift_column(kb: KanbanScreen&, delta: i64) {
    if kb.focused < 0 { return; }
    let col = kb.cards[kb.focused].column+delta;
    if col >= 0 && col < kb.columns.len { let _ = kb.move_card(kb.focused,col); }
}

fn nudge(kb: KanbanScreen&, delta: i64) {
    if kb.focused < 0 { return; }
    let col = kb.cards[kb.focused].column;
    var n: i64 = 0;
    var pos: i64 = -1;
    for i in kb.order {
        if kb.cards[i].column == col {
            if kb.focused == i { pos = n; }
            n += 1;
        }
    }
    if pos >= 0 && pos+delta >= 0 && pos+delta < n { let _ = kb.move_card(kb.focused,col,pos+delta); }
}

fn begin_search(kb: KanbanScreen&, ui: kui_ui::Ui&) {
    kb.search_open = true;
    kb.popup = Popup.Closed;
    ui.set_focus(kb.search.id,true);
}

fn key_input(kb: KanbanScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    let i = kb.open_issue_idx;
    let editing = ui.is_focused(kb.search.id) || ui.is_focused(kb.title.id) || ui.is_focused(kb.desc.id)
        || ui.is_focused(kb.comment.id) || ui.is_focused(kb.sub.id);
    for e in ui.events {
        // Printable keys arrive as UTF-8 text on the web. Editors take precedence.
        if e.kind != kui_ui::UiEventKind.KeyDown && e.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(e);
        let cmd = e.ctrl || e.meta;
        let enter = k == "Return" || k == "Enter";
        if k == "Escape" {
            if kb.popup != Popup.Closed { kb.popup = Popup.Closed; }
            else if kb.composer_open { kb.composer_open = false; ui.clear_focus(); }
            else if kb.sub_open { kb.sub_open = false; ui.clear_focus(); }
            else if i >= 0 { kb.close_card(); ui.clear_focus(); }
            else if kb.search_open { kb.search_open = false; kb.search.set_text(""); ui.clear_focus(); }
            return true;
        }
        if cmd && enter {
            if kb.composer_open { kb.submit(ui); return true; }
            if i >= 0 {
                let comment = kb.comment.value;
                if kb.add_comment(i,comment) { kb.comment.set_text(""); }
                return true;
            }
        }
        if editing || cmd || kb.composer_open || kb.popup != Popup.Closed { continue; }
        if k == "/" && i < 0 { kb.begin_search(ui); return true; }
        if (k == "c" || k == "n" || k == "N" || k == "C") && i < 0 { kb.modal(ui); return true; }
        if (k == "v" || k == "V") && i < 0 {
            kb.view_mode = if kb.view_mode == KanbanViewMode.Board { KanbanViewMode.List } else { KanbanViewMode.Board };
            return true;
        }
        if k == "j" || k == "k" || k == "Up" || k == "Down" {
            let delta: i64 = if k == "j" || k == "Down" { 1 } else { -1 };
            if e.alt && i < 0 { kb.nudge(delta); } else { kb.step(ui,delta); }
            return true;
        }
        if k == "[" || (e.alt && k == "Left") { kb.shift_column(-1); return true; }
        if k == "]" || (e.alt && k == "Right") { kb.shift_column(1); return true; }
        if enter && i < 0 && kb.focused >= 0 && (ui.focused_eid == 0 || ui.is_focused(card_id(base,kb.focused))) {
            kb.open_card(kb.focused);
            return true;
        }
    }
    false
}

fn update_drag(kb: KanbanScreen&, ui: kui_ui::Ui&, base: u64) {
    if kb.loading || kb.empty { return; }
    if kb.drag.index < 0 {
        for i in kb.visible() {
            let id = card_id(base,i);
            if ui.was_clicked(id) { kb.open_card(i); return; }
            if ui.is_focus_visible(id) { kb.focused = i; }
            if ui.is_pressed(id) && ui.mouse_down_left && kb.view_mode == KanbanViewMode.Board {
                kb.focused = i;
                kb.drag = Drag { index: i, x: ui.mouse_pos.x, y: ui.mouse_pos.y };
                break;
            }
        }
    }
    let i = kb.drag.index;
    if i < 0 { return; }
    let dx = ui.mouse_pos.x-kb.drag.x;
    let dy = ui.mouse_pos.y-kb.drag.y;
    if dx*dx+dy*dy > 25.0 { kb.drag.active = true; }
    if kb.drag.active {
        for c in 0..kb.columns.len {
            if !kb.in_scope(c) || !ui.bounds_of(column_id(base,c)).contains(ui.mouse_pos) { continue; }
            let ids = kb.visible_card_indices(c);
            kb.drag.column = c;
            kb.drag.slot = ids.len;
            for j in 0..ids.len {
                if ui.bounds_of(card_id(base,ids[j])).contains(ui.mouse_pos) {
                    kb.drag.slot = j;
                    break;
                }
            }
        }
    }
    if !ui.mouse_down_left {
        if kb.drag.active {
            if kb.drag.column >= 0 { let _ = kb.move_card(i,kb.drag.column,kb.drag.slot); }
        } else if ui.was_clicked(card_id(base,i)) { kb.open_card(i); }
        kb.drag = Drag {};
    }
}

fn kind_at(index: i64) -> Popup {
    match index { 0 => Popup.Status, 1 => Popup.Priority, 2 => Popup.Assignee, 3 => Popup.Labels, _ => Popup.Project }
}

fn apply_property(kb: KanbanScreen&, ui: kui_ui::Ui&, j: i64) {
    let prop = kb.popup;
    kb.popup = Popup.Closed;
    if kb.composer_open {
        if prop == Popup.Priority { kb.composer_col = j; }
        if prop == Popup.Status { kb.composer_status = status_from_i64(j); }
        if prop == Popup.Assignee { kb.composer_assignee = j; }
        if prop == Popup.Labels { kb.composer_label = 1 << j; }
        return;
    }
    let i = kb.open_issue_idx;
    if i < 0 { return; }
    if prop == Popup.Priority { let _ = kb.move_card(i,j); return; }
    if prop == Popup.Status {
        let st = status_from_i64(j);
        if kb.cards[i].status == st { return; }
        kb.cards[i].status = st;
        kb.record(i,str("changed status to ",status_label(ui,st)));
    } else if prop == Popup.Assignee {
        kb.cards[i].assignee = j;
        kb.record(i,str("assigned to ",assignee_name(j)));
    } else if prop == Popup.Labels {
        kb.cards[i].label_mask = kb.cards[i].label_mask ^ (1 << j);
        let added = (kb.cards[i].label_mask & (1 << j)) != 0;
        kb.record(i,str(if added { "added label " } else { "removed label " },label_name(j)));
        kb.popup = Popup.Labels;
    } else if prop == Popup.Project {
        kb.cards[i].project = j;
        kb.record(i,str("moved to project ",project_name(j)));
    }
    kb.emit(Change { kind: KanbanEvent.UpdateCard, card: i });
}

fn popup_input(kb: KanbanScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    for j in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(base,100+j)) {
            let kind = kind_at(j);
            kb.popup = if kb.popup == kind { Popup.Closed } else { kind };
            return true;
        }
    }
    if hit(ui,base,"filter-btn") || hit(ui,base,"sort-btn") {
        let kind = if hit(ui,base,"filter-btn") { Popup.Filter } else { Popup.Sort };
        kb.popup = if kb.popup == kind { Popup.Closed } else { kind };
        return true;
    }
    if kb.popup == Popup.Closed { return false; }
    if hit(ui,base,"find") { kb.begin_search(ui); return true; }
    if hit(ui,base,"reset") {
        kb.filter_status_mask = 0;
        kb.filter_assignee = -1;
        kb.filter_label_mask = 0;
        kb.popup = Popup.Closed;
        return true;
    }
    let options = if kb.popup == Popup.Priority { kb.columns.len } else { 8 };
    for j in 0..options {
        if !ui.was_clicked(kui_ui::eid_index(base,200+j)) { continue; }
        if kb.popup == Popup.Filter {
            if j < 4 { kb.filter_status_mask = kb.filter_status_mask ^ (1 << j); }
            else {
                let mask = 1 << (j-4);
                kb.filter_label_mask = if kb.filter_label_mask == mask { 0 } else { mask };
            }
        } else if kb.popup == Popup.Sort {
            kb.sort = match j { 0 => KanbanSort.Manual, 1 => KanbanSort.Status, 2 => KanbanSort.Comments, _ => KanbanSort.Title };
            kb.popup = Popup.Closed;
        } else { kb.apply_property(ui,j); }
        return true;
    }
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.MouseDown && !ui.bounds_of(action(base,"popup")).contains(ui.mouse_pos) {
            kb.popup = Popup.Closed;
            return true;
        }
    }
    false
}

fn detail_input(kb: KanbanScreen&, ui: kui_ui::Ui&, base: u64) {
    let i = kb.open_issue_idx;
    if hit(ui,base,"issue-close") || hit(ui,base,"crumb-board") { kb.close_card(); return; }
    if hit(ui,base,"issue-prev") { kb.step(ui,-1); return; }
    if hit(ui,base,"issue-next") { kb.step(ui,1); return; }
    if hit(ui,base,"left") { kb.shift_column(-1); }
    if hit(ui,base,"right") { kb.shift_column(1); }
    if hit(ui,base,"attach") {
        kb.cards[i].attachments += 1;
        kb.record(i,"attached trace-capture.har");
    }
    if hit(ui,base,"copy-id") { kui::clipboard_write(ui,kb.cards[i].id); }
    if hit(ui,base,"delete") { kb.remove_card(i); return; }
    let title_ev = kui::edit_input(kb.title,ui);
    let desc_ev = kui::edit_input(kb.desc,ui);
    if title_ev == kui::EditEvent.Changed || desc_ev == kui::EditEvent.Changed {
        if trimmed(kb.title.value).len > 0 { kb.cards[i].title = kb.title.value; }
        kb.cards[i].desc = kb.desc.value;
        kb.cards[i].updated = "Just now";
        kb.emit(Change { kind: KanbanEvent.UpdateCard, card: i });
    }
    if hit(ui,base,"new-sub") {
        kb.sub_open = true;
        kb.sub.set_text("");
        ui.set_focus(kb.sub.id);
    }
    if kb.sub_open {
        let ev = kui::edit_input(kb.sub,ui);
        if ev == kui::EditEvent.Submitted || hit(ui,base,"add-sub") {
            let title = kb.sub.value;
            if trimmed(title).len == 0 || kb.add_sub(i,title) {
                kb.sub_open = false;
                ui.clear_focus();
            }
        }
    }
    for j in 0..kb.subs.len {
        if kb.subs[j].card == i && ui.was_clicked(kui_ui::eid_index(action(base,"sub"),j)) {
            kb.subs[j].done = !kb.subs[j].done;
            kb.cards[i].updated = "Just now";
            kb.emit(Change { kind: KanbanEvent.UpdateCard, card: i });
        }
    }
    let ev = kui::edit_input(kb.comment,ui,false,true);
    if ev == kui::EditEvent.Submitted || hit(ui,base,"send") {
        let comment = kb.comment.value;
        if kb.add_comment(i,comment) { kb.comment.set_text(""); }
    }
}

fn update(kb: KanbanScreen&, ui: kui_ui::Ui&, base: u64) {
    kb.events.clear();
    if kb.key_input(ui,base) { return; }
    if kb.popup_input(ui,base) { return; }
    if kb.composer_open {
        if hit(ui,base,"cancel") || hit(ui,base,"modal-close") || hit(ui,base,"scrim") {
            kb.composer_open = false;
            ui.clear_focus();
            return;
        }
        let _ = kui::edit_input(kb.draft,ui);
        let _ = kui::edit_input(kb.details,ui,false,true);
        if hit(ui,base,"more") { kb.create_more = !kb.create_more; }
        if hit(ui,base,"modal-attach") { kb.composer_attachments += 1; }
        if hit(ui,base,"create") { kb.submit(ui); }
        return;
    }
    if kb.open_issue_idx >= 0 { kb.detail_input(ui,base); return; }
    if kb.search_open { let _ = kui::edit_input(kb.search,ui); }
    if hit(ui,base,"search-clear") { kb.search.set_text(""); kb.search_open = false; }
    if hit(ui,base,"clear-filter") { kb.clear_filters(); }
    if hit(ui,base,"clear-person") { kb.filter_assignee = -1; }
    if hit(ui,base,"clear-label") { kb.filter_label_mask = 0; }
    if hit(ui,base,"star-btn") {
        kb.starred = !kb.starred;
        kb.emit(Change { kind: KanbanEvent.FavoriteChanged });
    }
    if hit(ui,base,"view-board") { kb.view_mode = KanbanViewMode.Board; }
    if hit(ui,base,"view-list") { kb.view_mode = KanbanViewMode.List; }
    if hit(ui,base,"new-task-btn") || hit(ui,base,"empty-new") { kb.modal(ui); return; }
    for c in 0..kb.columns.len {
        if ui.was_clicked(plus_id(base,c)) { kb.modal(ui,c); return; }
    }
    for j in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base,50+j)) {
            kb.scope = match j { 0 => KanbanScope.All, 1 => KanbanScope.Open, _ => KanbanScope.Completed };
        }
    }
    kb.update_drag(ui,base);
}

fn text(ui: kui_ui::Ui&, s: const u8[:], size: f32, ink: kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,s).text_size(size).text_color(ink).whitespace_nowrap()
}

fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:], height: f32 = 28.0) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0).flex_none()
        .h(height).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().justify_center().gap(6.0)
}

fn icon_btn(ui: kui_ui::Ui&, id: u64, label: const u8[:], icon: kui::ProIcon, size: f32 = 28.0) -> kui_ui::El {
    button(ui,id,label,size).w(size).child(kui::pro_icon(ui,icon,14.0,kui::pro_palette().muted))
}

fn status_mark(ui: kui_ui::Ui&, st: KanbanStatus) -> kui_ui::El {
    kui::pro_svg(ui,status_svg(st),13.0,14.0,status_color(st,kui::pro_palette()))
}

fn count_badge(ui: kui_ui::Ui&, count: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).min_w(19.0).h(18.0).px_pad(4.5).rounded(6.0).bg(p.chip).flex_none()
        .flex_row().items_center().justify_center().child(text(ui,str(count),11.0,p.muted))
}

fn counts(ui: kui_ui::Ui&, c: const KanbanCard&) -> kui_ui::El {
    let p = kui::pro_palette();
    var line = kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0);
    if c.comments > 0 {
        line = line.child(kui::pro_svg(ui,SVG_COMMENT_BUBBLE,12.5,24.0,p.faint))
            .child(text(ui,str(c.comments),12.0,p.faint));
    }
    if c.attachments > 0 {
        if c.comments > 0 { line = line.child(kui_ui::div(ui).ml(1.5).mr(1.5).w(1.0).h(11.0).bg(p.line_strong)); }
        line = line.child(kui::pro_svg(ui,SVG_PAPERCLIP_META,12.5,24.0,p.faint))
            .child(text(ui,str(c.attachments),12.0,p.faint));
    }
    line
}

fn card_view(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, i: i64, tight: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c = kb.cards[i];
    let id = card_id(base,i);
    let dragging = kb.drag.active && kb.drag.index == i;
    let indent: f32 = if tight { 0.0 } else { 23.0 };
    let active = kb.focused == i || ui.is_hovered(id);
    var item = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(c.title).tab_index(0)
        .w_full().h(if tight { 110.0 } else { 113.0 }).flex_none().pt(if tight { 10.0 } else { 12.0 })
        .pb(if tight { 9.0 } else { 10.0 }).px_pad(if tight { 11.0 } else { 14.0 })
        .rounded(8.0).bg(p.card).border_1().border_color(if active { p.line_strong } else { p.line })
        .focus_ring(p.focus).overflow_hidden().cursor_pointer().flex_col().gap(6.0);
    if dragging { item = item.opacity(0.4).cursor_grab(); }
    let heading = kui_ui::div(ui).flex_row().h(19.0).flex_none().gap(if tight { 6.0 } else { 8.0 })
        .child(render_priority_mark(ui,kb.columns[c.column].tone,p).mt(2.0))
        .child(text(ui,c.title,if tight { 12.5 } else { 13.0 },p.ink).flex_1().min_w(0.0).truncate().line_height(19.0).font_medium());
    let desc = kui_ui::div(ui).ml(indent).flex_none().h(36.0).overflow_hidden().flex_col()
        .child(kui_ui::text_el(ui,if c.desc.len == 0 { kui::tr(ui,"No description","暂无描述") } else { c.desc })
            .w_full().flex_none().text_size(if tight { 12.0 } else { 12.5 }).line_height(18.0)
            .text_color(if c.desc.len == 0 { p.faint } else { p.muted }));
    let meta = kui_ui::div(ui).ml(indent).mt(2.0).h(20.0).flex_none().flex_row().items_center().gap(6.0)
        .child(kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(if tight { 5.0 } else { 7.0 })
            .child(status_mark(ui,c.status))
            .child(text(ui,status_label(ui,c.status),if tight { 11.5 } else { 12.5 },p.text).min_w(0.0).flex_1().truncate()))
        .child(counts(ui,c));
    item.child(heading).child(desc).child(meta)
}

fn list_row(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, i: i64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c = kb.cards[i];
    var row = button(ui,card_id(base,i),c.title,42.0).w_full().px_pad(12.0).gap(12.0).justify_start().overflow_hidden();
    if kb.focused == i { row = row.bg(p.chip); }
    row = row.child(text(ui,c.key,12.0,p.faint).w(56.0).flex_none())
        .child(render_priority_mark(ui,kb.columns[c.column].tone,p));
    var title = text(ui,c.title,13.0,p.ink).font_medium().min_w(0.0).truncate();
    if compact { title = title.flex_1(); } else { title = title.max_w(230.0); }
    row = row.child(title);
    if !compact {
        row = row.child(text(ui,c.desc,13.0,p.muted).flex_1().min_w(0.0).truncate())
            .child(render_assignee_avatar(ui,c.assignee,20.0));
    }
    var meta = kui_ui::div(ui).flex_row().items_center().justify_between().gap(12.0).flex_none()
        .child(kui_ui::div(ui).flex_row().items_center().gap(7.0)
            .child(status_mark(ui,c.status)).child(text(ui,status_label(ui,c.status),12.5,p.text)));
    if !compact { meta = meta.w(208.0).child(counts(ui,c)); }
    row.child(meta)
}

fn skeleton(ui: kui_ui::Ui&, col: i64, j: i64, list: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let phase = if rm { 0.35 } else { (kui_ui::now_secs() as f32)/1.1 };
    if !rm { ui.request_animation_frame(); }
    let a = 0.68+0.28*cos((phase+0.08*(col*3+j))*TAU);
    var el = kui_ui::div(ui).w_full().flex_none().rounded(8.0).p(11.0).bg(p.card).gap(8.0)
        .opacity(a).overflow_hidden().border_1().border_color(p.line);
    if list {
        return el.h(42.0).flex_row().items_center().child(kui::pro_skeleton_bar(ui,56.0))
            .child(kui::pro_skeleton_bar(ui,162.0)).child(kui::pro_skeleton_bar(ui,124.0));
    }
    el.flex_col().child(kui_ui::div(ui).flex_row().gap(8.0)
        .child(kui::pro_skeleton_bar(ui,14.0,14.0)).child(kui::pro_skeleton_bar(ui,104.0)))
        .child(kui::pro_skeleton_bar(ui,124.0,10.0)).child(kui::pro_skeleton_bar(ui,96.0,10.0))
        .child(kui::pro_skeleton_bar(ui,68.0,11.0))
}

fn board(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let compact = w < 620.0;
    let tight = w < 960.0;
    let list = kb.view_mode == KanbanViewMode.List;
    let frame = if p.dark { kui_ui::white().opacity(if list { 0.035 } else { 0.03 }) }
        else { kui_ui::black().opacity(if list { 0.025 } else { 0.02 }) };
    var count: i64 = 0;
    for col in 0..kb.columns.len { if kb.in_scope(col) { count += 1; } }
    count = max(1,count);
    let gutter: f32 = if compact { 8.0 } else if tight { 10.0 } else { 12.0 };
    let gap: f32 = if tight { 8.0 } else { 10.0 };
    let min_w: f32 = if count >= 4 && w >= 560.0 && w < 1020.0 { 146.0 } else if w < 780.0 { 176.0 } else { 236.0 };
    let max_w: f32 = if count == 1 { 460.0 } else { 340.0 };
    let cw = max(min_w,min(max_w,(w-2.0*gutter-gap*(count-1))/count));
    var surface = kui_ui::div(ui).w_full().flex_1().min_h(0.0);
    if list {
        surface = surface.id_u64(action(base,"list-scroll")).px_pad(if compact { 6.0 } else { 12.0 })
            .pb(16.0).flex_col().gap(14.0).overflow_y_scroll();
    } else {
        surface = surface.id_u64(action(base,"board-scroll")).px_pad(gutter).pb(if compact { 8.0 } else { 12.0 })
            .flex_row().gap(gap).overflow_x_scroll();
    }
    for col in 0..kb.columns.len {
        if !kb.in_scope(col) { continue; }
        let ids = kb.visible_card_indices(col);
        let n: i64 = if kb.loading { if kb.done_column(col) { 2 } else { 3 } } else { ids.len };
        let cid = column_id(base,col);
        let over = kb.drag.active && kb.drag.column == col;
        let add_id = plus_id(base,col);
        let add = icon_btn(ui,add_id,str("New task in ",kb.col_title(ui,col)),kui::ProIcon.Plus,26.0);
        if list {
            let head = kui_ui::div(ui).w_full().flex_row().items_center().h(34.0).mb(4.0).flex_none()
                .pl(12.0).pr(8.0).gap(8.0).bg(frame).rounded(8.0)
                .child(render_priority_mark(ui,kb.columns[col].tone,p))
                .child(text(ui,kb.col_title(ui,col),12.5,p.ink).font_medium()).child(count_badge(ui,n))
                .child(kui_ui::div(ui).flex_1()).child(add);
            var group = kui_ui::div(ui).id_u64(cid).w_full().flex_none().flex_col().gap(2.0).child(head);
            for j in 0..n {
                if kb.loading { group = group.child(skeleton(ui,col,j,true)); }
                else { group = group.child(kb.list_row(ui,base,ids[j],compact)); }
            }
            surface = surface.child(group);
            continue;
        }
        let heading = uppercase(kb.col_title(ui,col));
        let header = kui_ui::div(ui).w_full().flex_none().h(36.0).px_pad(if tight { 4.0 } else { 6.0 })
            .flex_row().items_center().gap(if tight { 4.0 } else { 6.0 })
            .child(render_priority_mark(ui,kb.columns[col].tone,p))
            .child(text(ui,heading,if tight { 10.5 } else { 11.0 },p.muted).font_medium().text_center().flex_1().min_w(0.0).truncate())
            .child(count_badge(ui,n));
        var cards = kui_ui::div(ui).id_u64(action(cid,"cards")).w_full().flex_1().min_h(0.0)
            .pb(6.0).flex_col().gap(6.0).overflow_y_scroll();
        for j in 0..n {
            if kb.loading { cards = cards.child(skeleton(ui,col,j,false)); continue; }
            if over && kb.drag.slot == j && kb.drag.index != ids[j] {
                cards = cards.child(kui_ui::div(ui).h(2.0).ml(6.0).mr(6.0).bg(p.blue).flex_none());
            }
            cards = cards.child(kb.card_view(ui,base,ids[j],tight));
        }
        if !kb.loading {
            if over && kb.drag.slot >= n { cards = cards.child(kui_ui::div(ui).h(2.0).ml(6.0).mr(6.0).bg(p.blue).flex_none()); }
            let show = compact || ui.bounds_of(cid).contains(ui.mouse_pos) || ui.is_focus_visible(add_id);
            cards = cards.child(add.w_full().opacity(if show { 1.0 } else { 0.0 }));
        }
        surface = surface.child(kui_ui::div(ui).id_u64(cid).w(cw).flex_none().min_h(0.0)
            .p(if tight { 3.5 } else { 4.0 }).rounded(8.0).bg(if over { p.chip } else { frame })
            .flex_col().child(header).child(cards));
    }
    surface
}

fn top_bar(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let compact = w < 620.0;
    let inset: f32 = if ui.viewport_w < 680.0 && !kb.standalone { 48.0 } else { 20.0 };
    var left = kui_ui::div(ui).min_w(0.0).flex_row().items_center().gap(8.0)
        .child(text(ui,kui::tr(ui,"Inbox","收件箱"),13.0,p.muted)).child(text(ui,"/",13.0,p.faint));
    if kb.open_issue_idx >= 0 {
        let ids = kb.visible();
        var pos: i64 = -1;
        for j in 0..ids.len { if ids[j] == kb.open_issue_idx { pos = j; } }
        let c = kb.cards[kb.open_issue_idx];
        let overview = kui::tr(ui,"Overview","总览");
        if w < 415.0 { left = kui_ui::div(ui).min_w(0.0).flex_row().items_center().gap(6.0); }
        left = left.flex_1().overflow_hidden().child(button(ui,action(base,"crumb-board"),overview)
            .child(text(ui,overview,13.0,p.muted))).child(text(ui,"/",13.0,p.faint))
            .child(text(ui,c.key,12.0,p.faint));
        if !compact { left = left.child(text(ui,c.title,13.0,p.ink).font_medium().flex_1().min_w(0.0).truncate()); }
        let right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
            .child(text(ui,str(pos+1," / ",ids.len),12.0,p.faint).mr(4.0))
            .child(icon_btn(ui,action(base,"issue-prev"),kui::tr(ui,"Previous issue","上一个问题"),kui::ProIcon.ChevronUp)
                .disabled(pos <= 0).opacity(if pos > 0 { 1.0 } else { 0.4 }))
            .child(icon_btn(ui,action(base,"issue-next"),kui::tr(ui,"Next issue","下一个问题"),kui::ProIcon.ChevronDown)
                .disabled(pos < 0 || pos+1 >= ids.len).opacity(if pos >= 0 && pos+1 < ids.len { 1.0 } else { 0.4 }))
            .child(icon_btn(ui,action(base,"issue-close"),kui::tr(ui,"Back to board","返回看板"),kui::ProIcon.Close));
        return kui_ui::div(ui).w_full().h(48.0).flex_none().pl(inset).pr(12.0).flex_row().items_center()
            .gap(8.0).border_b_1().border_color(p.line).child(left).child(right);
    }
    let fav = button(ui,action(base,"star-btn"),kui::tr(ui,"Add to favorites","添加到收藏"),26.0).w(26.0)
        .selected(kb.starred).child(if kb.starred { kui::pro_svg(ui,SVG_STAR_FILLED,16.0,24.0,p.amber) }
            else { kui::pro_icon(ui,kui::ProIcon.Star,16.0,p.muted) });
    left = left.child(text(ui,kui::tr(ui,"Overview","总览"),13.0,p.ink).font_medium()).child(fav);
    let n = kb.filter_count();
    let filter = kui::tr(ui,"Filter","筛选");
    let sort = kui::tr(ui,"Sort by","排序");
    let dense = w < 350.0;
    let tiny = w < 465.0 && kb.search_open;
    let fc = if n > 0 || kb.popup == Popup.Filter { p.ink } else { p.muted };
    let sc = if kb.sort != KanbanSort.Manual || kb.popup == Popup.Sort { p.ink } else { p.muted };
    var filter_btn = button(ui,action(base,"filter-btn"),filter,30.0).px_pad(if dense || tiny { 5.0 } else { 10.0 })
        .child(kui::pro_svg(ui,SVG_FUNNEL,15.0,24.0,fc));
    var sort_btn = button(ui,action(base,"sort-btn"),sort,30.0).px_pad(if dense || tiny { 5.0 } else { 10.0 })
        .child(kui::pro_svg(ui,SVG_SORT_AZ,15.0,24.0,sc));
    if !tiny && !dense {
        filter_btn = filter_btn.child(text(ui,filter,13.0,fc));
        sort_btn = sort_btn.child(text(ui,sort,13.0,sc)).child(kui::pro_icon(ui,kui::ProIcon.ChevronDown,12.0,sc));
    }
    if n > 0 { filter_btn = filter_btn.child(count_badge(ui,n)); }
    if kb.popup == Popup.Filter { filter_btn = filter_btn.bg(p.chip); }
    if kb.popup == Popup.Sort { sort_btn = sort_btn.bg(p.chip); }
    let surface = action(base,"view");
    let sel = if kb.view_mode == KanbanViewMode.Board { action(base,"view-board") } else { action(base,"view-list") };
    var views = kui_ui::div(ui).id_u64(surface).relative().p(3.0).bg(p.chip).rounded(8.0)
        .flex_none().flex_row().gap(2.0).child(kui::pro_pill_indicator(ui,surface,sel,8.0,p.panel,p.line,false));
    for i in 0..2 {
        let label = if i == 0 { kui::tr(ui,"Board","看板") } else { kui::tr(ui,"List","列表") };
        let id = if i == 0 { action(base,"view-board") } else { action(base,"view-list") };
        var tab = button(ui,id,label,26.0).role(kgpui::Role.Tab).selected(id == sel)
            .px_pad(if tiny || dense { 6.0 } else { 12.0 });
        if sel == id && ui.bounds_of(id).size.width < 1.0 { tab = tab.bg(p.panel); }
        views = views.child(tab.child(text(ui,label,13.0,if id == sel { p.ink } else { p.muted }).font_medium()));
    }
    var tools = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
    if kb.search_open {
        tools = tools.child(kui_ui::div(ui).w(if compact { min(128.0,w-190.0) } else { 172.0 })
            .h(28.0).bg(p.card).rounded(8.0).pl(8.0).flex_row().items_center().gap(6.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Search,13.0,p.faint))
            .child(kui::input_line(ui,kb.search,kui::tr(ui,"Search…","搜索…"),12.5,24.0,p.ink,p.faint,p.accent_soft))
            .child(icon_btn(ui,action(base,"search-clear"),kui::tr(ui,"Clear","清除"),kui::ProIcon.Close,22.0)));
    }
    tools = tools.child(filter_btn).child(sort_btn).child(views.ml(8.0));
    var top = kui_ui::div(ui).w_full().flex_none().pr(12.0);
    if w < 525.0 || (kb.search_open && w < 720.0) {
        top = top.flex_col().gap(8.0).py_pad(6.0).child(left.ml(inset))
            .child(kui_ui::div(ui).w_full().flex_row().justify_end().child(tools));
    } else {
        top = top.pl(inset).h(48.0).flex_row().items_center().justify_between().child(left).child(tools);
    }
    top
}

fn scope_toolbar(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let compact = w < 620.0;
    let n,a,b = kb.scope_counts();
    let totals: i64[3] = [n,a,b];
    let labels: (const u8[:])[3] = [kui::tr(ui,"All tasks","全部任务"),kui::tr(ui,"Open","未完成"),kui::tr(ui,"Completed","已完成")];
    let surface = action(base,"scope");
    let selected: i64 = match kb.scope { All => 0, Open => 1, Completed => 2 };
    var tabs = kui_ui::div(ui).id_u64(surface).relative().flex_row().items_center().gap(4.0).flex_none()
        .child(kui::pro_pill_indicator(ui,surface,kui_ui::eid_index(base,50+selected),8.0,p.chip,p.line,false));
    for i in 0..3 {
        let id = kui_ui::eid_index(base,50+i);
        var tab = button(ui,id,labels[i]).role(kgpui::Role.Tab).selected(i == selected)
            .px_pad(if w < 358.0 { 5.0 } else { 10.0 }).border_1()
            .border_color(if selected == i { kgpui::transparent_black() } else { p.line_strong });
        if selected == i && ui.bounds_of(id).size.width < 1.0 { tab = tab.bg(p.chip); }
        var label = text(ui,labels[i],13.0,if selected == i { p.ink } else { p.muted });
        if i == selected { label = label.font_medium(); }
        tab = tab.child(label);
        if !compact { tab = tab.child(text(ui,str(totals[i]),12.0,p.faint)); }
        tabs = tabs.child(tab);
    }
    var left = kui_ui::div(ui).min_w(0.0).flex_1().flex_row().items_center().gap(6.0).overflow_x_scroll().child(tabs);
    if kb.filter_label_mask != 0 {
        for i in 0..6 {
            if (kb.filter_label_mask & (1 << i)) != 0 {
                left = left.child(button(ui,action(base,"clear-label"),label_name(i),26.0).px_pad(8.0).bg(p.accent_soft)
                    .child(text(ui,label_name(i),12.0,p.blue)).child(kui::pro_icon(ui,kui::ProIcon.Close,11.0,p.blue)));
            }
        }
    }
    if kb.filter_assignee >= 0 {
        let who = assignee_name(kb.filter_assignee);
        left = left.child(button(ui,action(base,"clear-person"),who,26.0).px_pad(8.0).bg(p.accent_soft)
            .child(text(ui,who,12.0,p.blue)).child(kui::pro_icon(ui,kui::ProIcon.Close,11.0,p.blue)));
    }
    let label = kui::tr(ui,"New task","新建任务");
    var create = button(ui,action(base,"new-task-btn"),label).pl(10.0).pr(12.0)
        .bg(p.primary).hover_bg(p.primary.opacity(0.88)).child(kui::pro_icon(ui,kui::ProIcon.Plus,14.0,p.on_primary));
    if w >= 358.0 { create = create.child(text(ui,label,13.0,p.on_primary).font_medium()); }
    kui_ui::div(ui).w_full().pl(if compact { 8.0 } else { 14.0 }).pr(if compact { 8.0 } else { 12.0 })
        .pb(10.0).h(38.0).flex_none().flex_row().items_center().gap(12.0).child(left).child(create)
}

fn popup_row(ui: kui_ui::Ui&, id: u64, name: const u8[:], mark: kui_ui::El, on: bool, h: f32 = 30.0) -> kui_ui::El {
    let p = kui::pro_palette();
    var row = button(ui,id,name,h).role(kgpui::Role.MenuItem).px_pad(10.0).justify_start().gap(8.0)
        .w_full().child(mark).child(text(ui,name,13.0,if on { p.ink } else { p.text }).flex_1().min_w(0.0).truncate());
    if on { row = row.child(kui::pro_icon(ui,kui::ProIcon.Check,14.0,p.ink)); }
    row
}

fn label_dot(ui: kui_ui::Ui&, j: i64) -> kui_ui::El {
    kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(label_color(j))
}

fn popup_box(ui: kui_ui::Ui&, base: u64, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(action(base,"popup")).absolute().overlay().z_index(12).role(kgpui::Role.Menu)
        .w(width).p(5.0).rounded(8.0).border_1().border_color(p.line_strong).bg(p.card).shadow_md().flex_col()
}

fn menus(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, root: kui_ui::El, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var page = root;
    for k in 0..2 {
        let filtering = k == 0;
        let active = if filtering { kb.popup == Popup.Filter } else { kb.popup == Popup.Sort };
        let key = action(base,if filtering { "filter-btn" } else { "sort-btn" });
        let t = kui::pro_ease(kui::pro_phase(ui,action(key,"presence"),active,0.18,0.12));
        if t < 0.001 || (!active && kb.popup != Popup.Closed) { continue; }
        let origin = ui.bounds_of(base);
        let trigger = ui.bounds_of(key);
        let width: f32 = if filtering { 228.0 } else { 196.0 };
        let x = min(w-width-4.0,max(4.0,trigger.right()-origin.left()-width));
        var menu = popup_box(ui,base,width).left(x).top(trigger.top()-origin.top()+34.0-4.0*(1.0-t)).opacity(t);
        if filtering {
            menu = menu.child(button(ui,action(base,"find"),kui::tr(ui,"Search text…","文本搜索…"),30.0).justify_start().px_pad(10.0)
                .child(kui::pro_icon(ui,kui::ProIcon.Search,14.0,p.muted))
                .child(text(ui,kui::tr(ui,"Search text…","文本搜索…"),13.0,p.text).flex_1()).child(text(ui,"/",12.0,p.faint)));
            for j in 0..8 {
                if j == 0 || j == 4 {
                    menu = menu.child(kui_ui::div(ui).w_full().h(1.0).mt(3.0).mb(3.0).bg(p.line))
                        .child(text(ui,if j == 0 { kui::tr(ui,"Status","状态") } else { kui::tr(ui,"Label","标签") },11.5,p.muted)
                            .pl(10.0).h(26.0).line_height(26.0));
                }
                let id = kui_ui::eid_index(base,200+j);
                if j < 4 {
                    let st = status_from_i64(j);
                    menu = menu.child(popup_row(ui,id,status_label(ui,st),status_mark(ui,st),(kb.filter_status_mask & (1 << j)) != 0));
                } else {
                    let l = j-4;
                    menu = menu.child(popup_row(ui,id,label_name(l),label_dot(ui,l),kb.filter_label_mask == (1 << l),29.0));
                }
            }
            if kb.filter_status_mask != 0 || kb.filter_label_mask != 0 || kb.filter_assignee >= 0 {
                menu = menu.child(button(ui,action(base,"reset"),kui::tr(ui,"Clear filters","清除筛选"),30.0)
                    .child(text(ui,kui::tr(ui,"Clear filters","清除筛选"),13.0,p.blue)));
            }
        } else {
            let labels: (const u8[:])[4] = [kui::tr(ui,"Manual order","手动顺序"),kui::tr(ui,"Status urgency","按状态优先级"),
                kui::tr(ui,"Most comments","评论最多"),kui::tr(ui,"Title A–Z","标题字母序")];
            let selected: i64 = match kb.sort { Manual => 0, Status => 1, Comments => 2, Title => 3 };
            for j in 0..4 {
                menu = menu.child(popup_row(ui,kui_ui::eid_index(base,200+j),labels[j],kui_ui::div(ui),j == selected,32.0));
            }
        }
        page = page.child(menu);
    }
    page
}

fn edit_area(ui: kui_ui::Ui&, ed: const kui::Editor&, placeholder: const u8[:], fs: f32, h: f32,
             width: f32, title: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let focused = ui.is_focused(ed.id);
    let value: const u8[:] = if ed.value.len > 0 { ed.value } else { placeholder };
    let lh = fs*1.5;
    var field = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(placeholder).tab_index(0)
        .relative().cursor_text().w_full().min_h(h).flex_none().flex_col();
    let weight = if title { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular };
    if focused && ed.select_all { field = field.bg(p.accent_soft); }
    field = field.child(kui_ui::text_el(ui,value).w_full().flex_none().text_size(fs).font_weight(weight)
        .text_color(if ed.value.len > 0 { p.ink } else { p.muted }).line_height(lh));
    if focused && !ed.select_all {
        var x: f32 = 0.0;
        var y: f32 = 2.0;
        var at: i64 = 0;
        while at < min(ed.cursor,ed.value.len) {
            let cp,next = kui_ui::utf8_next(ed.value,at);
            let adv = kui_ui::char_advance_ratio(cp,kui_ui::FontFamily.Sans,weight)*fs;
            if cp == 10 || x+adv > width { x = 0.0; y += lh; }
            if cp != 10 { x += adv; }
            at = next;
        }
        field = field.child(kui_ui::div(ui).absolute().left(x).top(y).w(1.2).h(lh-4.0).bg(p.ink));
    }
    field
}

fn property_name(ui: kui_ui::Ui&, kind: Popup, modal: bool) -> const u8[:] {
    match kind {
        Status => kui::tr(ui,"Status","状态"),
        Priority => kui::tr(ui,"Priority","优先级"),
        Assignee => kui::tr(ui,"Assignee","负责人"),
        Labels => if modal { kui::tr(ui,"Label","标签") } else { kui::tr(ui,"Labels","标签") },
        _ => kui::tr(ui,"Project","项目"),
    }
}

fn prop_caption(kb: const KanbanScreen&, ui: kui_ui::Ui&, kind: Popup, index: i64) -> const u8[:] {
    match kind {
        Status => status_label(ui,status_from_i64(index)),
        Priority => kb.col_title(ui,index),
        Assignee => assignee_name(index),
        Labels => label_name(index),
        _ => project_name(index),
    }
}

fn prop_icon(kb: const KanbanScreen&, ui: kui_ui::Ui&, kind: Popup, index: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    match kind {
        Status => status_mark(ui,status_from_i64(index)),
        Priority => render_priority_mark(ui,kb.columns[index].tone,p),
        Assignee => render_assignee_avatar(ui,index,20.0),
        Labels => label_dot(ui,index),
        _ => kui::pro_icon(ui,kui::ProIcon.Folder,15.0,p.muted),
    }
}

fn properties(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, modal: bool, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let c = if modal { KanbanCard { key: "", title: "", column: kb.composer_col, status: kb.composer_status,
        assignee: kb.composer_assignee, label_mask: kb.composer_label } } else { kb.cards[kb.open_issue_idx] };
    var box = kui_ui::div(ui).flex_none().flex_col().gap(if modal { 4.0 } else { 2.0 });
    if narrow { box = box.w_full(); } else { box = box.w(if modal { 248.0 } else { 288.0 }); }
    if modal {
        box = box.p(14.0).bg(p.chip);
        if narrow { box = box.border_t_1().border_color(p.line); } else { box = box.border_l_1().border_color(p.line); }
    } else {
        box = box.px_pad(10.0).pt(14.0).pb(12.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong)
            .child(text(ui,kui::tr(ui,"Properties","属性"),12.0,p.muted).pl(8.0).font_medium().h(24.0));
    }
    let indices: i64[5] = [status_index(c.status),c.column,c.assignee,c.label_mask,c.project];
    let rows: i64 = if modal { 4 } else { 5 };
    for row in 0..rows {
        let j = if modal && row < 2 { 1-row } else { row };
        let kind = kind_at(j);
        let name = property_name(ui,kind,modal);
        let index = indices[j];
        let id = kui_ui::eid_index(base,100+j);
        let fs: f32 = if modal { 12.5 } else { 13.0 };
        var field = button(ui,id,name,if modal { 28.0 } else { 30.0 }).expanded(kb.popup == kind)
            .px_pad(8.0).gap(7.0).min_w(0.0);
        if kind == Popup.Labels {
            field = field.flex_wrap().gap(4.0).pr(2.0);
            if !modal {
                var lines: i64 = 1;
                var used: f32 = 0.0;
                let limit: f32 = if narrow { max(110.0,ui.viewport_w-164.0) } else { 189.0 };
                for l in 0..6 {
                    if (index & (1 << l)) == 0 { continue; }
                    let width = kui_ui::measure_text_width(label_name(l),12.0)+31.0;
                    if used > 0.0 && used+width > limit { lines += 1; used = 0.0; }
                    used += width;
                }
                if used+22.0 > limit { lines += 1; }
                field = field.max_w(limit+10.0).h(30.0+(lines-1)*26.0);
            }
            for l in 0..6 {
                if (index & (1 << l)) == 0 { continue; }
                var tag = kui_ui::div(ui).flex_row().items_center().gap(5.0).h(22.0).flex_none();
                if !modal { tag = tag.rounded(6.0).px_pad(7.0).bg(p.chip); }
                field = field.child(tag.child(label_dot(ui,l)).child(text(ui,label_name(l),12.0,p.text)));
            }
            if !modal { field = field.child(kui::pro_icon(ui,kui::ProIcon.Plus,14.0,p.muted)); }
        } else {
            field = field.child(kb.prop_icon(ui,kind,index)).child(text(ui,kb.prop_caption(ui,kind,index),fs,p.ink));
        }
        var line = kui_ui::div(ui).relative().min_h(34.0).w_full().flex_none().pl(if modal { 6.0 } else { 8.0 })
            .flex_row().items_center().justify_between().gap(8.0)
            .child(text(ui,name,fs,p.muted)).child(field);
        let phase = kui::pro_ease(kui::pro_phase(ui,action(id,"presence"),kb.popup == kind,0.18,0.12));
        if phase > 0.001 && (kb.popup == kind || kb.popup == Popup.Closed) {
            let n: i64 = if kind == Popup.Labels { 6 } else if kind == Popup.Assignee { 5 } else if kind == Popup.Priority { kb.columns.len } else { 4 };
            let owner = ui.bounds_of(id);
            let menu_h = min(n*30.0+12.0,max(88.0,min(252.0,ui.viewport_h*0.42)));
            let above = owner.bottom()+menu_h+4.0 > ui.viewport_h-12.0 && owner.top() > menu_h+8.0;
            var menu = popup_box(ui,base,if kind == Popup.Labels { 176.0 } else { 200.0 }).right(0.0)
                .max_h(menu_h).overflow_y_scroll().top((if above { -menu_h-4.0 } else { max(34.0,owner.size.height+4.0) })-4.0*(1.0-phase)).opacity(phase);
            for l in 0..n {
                let on = if kind == Popup.Labels { (index & (1 << l)) != 0 } else { l == index };
                menu = menu.child(popup_row(ui,kui_ui::eid_index(base,200+l),kb.prop_caption(ui,kind,l),kb.prop_icon(ui,kind,l),on));
            }
            line = line.child(menu);
        }
        box = box.child(line);
    }
    if !modal {
        let stamp = str(c.created," · ",c.updated);
        box = box.child(kui_ui::div(ui).mt(10.0).pt(10.0).px_pad(8.0).border_t_1().border_color(p.line)
            .w_full().flex_row().items_center().gap(6.0)
            .child(text(ui,stamp,11.5,p.faint).flex_1())
            .child(icon_btn(ui,action(base,"left"),kui::tr(ui,"Move left","左移"),kui::ProIcon.ArrowLeft,22.0)
                .disabled(c.column == 0).opacity(if c.column == 0 { 0.4 } else { 1.0 }))
            .child(icon_btn(ui,action(base,"right"),kui::tr(ui,"Move right","右移"),kui::ProIcon.ArrowRight,22.0)
                .disabled(c.column+1 == kb.columns.len).opacity(if c.column+1 == kb.columns.len { 0.4 } else { 1.0 })));
    }
    box
}

fn small_action(ui: kui_ui::Ui&, id: u64, label: const u8[:], mark: kui::ProIcon) -> kui_ui::El {
    let p = kui::pro_palette();
    button(ui,id,label).px_pad(6.0).gap(5.0).child(kui::pro_icon(ui,mark,13.0,p.muted))
        .child(text(ui,label,12.5,p.text).font_medium())
}

fn section(ui: kui_ui::Ui&) -> kui_ui::El {
    kui_ui::div(ui).w_full().flex_none().mt(26.0).pt(20.0).border_t_1().border_color(kui::pro_palette().line).flex_col()
}

fn subissues(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let i = kb.open_issue_idx;
    var total: i64 = 0;
    var done: i64 = 0;
    for sub in kb.subs {
        if sub.card != i { continue; }
        total += 1;
        if sub.done { done += 1; }
    }
    let name = kui::tr(ui,"Add sub-issue","添加子任务");
    var box = section(ui).gap(2.0).child(kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).mb(8.0)
        .child(text(ui,kui::tr(ui,"Sub-issues","子任务"),14.0,p.ink).font_medium())
        .child(text(ui,str(done,"/",total),12.5,p.faint)).child(kui_ui::div(ui).flex_1())
        .child(button(ui,action(base,"new-sub"),name).px_pad(8.0).child(text(ui,str("+ ",name),12.5,p.text))));
    if total > 0 {
        let frac = (done as f32)/total;
        let progress = kui::control_width(ui,action(card_id(base,i),"progress"),frac,0.32,kui::disabled_motion() || ui.reduced_motion);
        box = box.child(kui::pro_spring_bar(ui,progress,p.green_ink,5.0).mb(8.0));
    }
    for j in 0..kb.subs.len {
        let sub = kb.subs[j];
        if sub.card != i { continue; }
        let id = kui_ui::eid_index(action(base,"sub"),j);
        var mark = kui_ui::div(ui).size(15.0).flex_none().rounded_full().border_1().border_color(p.line_strong);
        if sub.done { mark = kui::pro_svg(ui,SVG_SUB_DONE,15.0,16.0,p.green_ink); }
        let length = min(width-32.0,kui_ui::measure_text_width(sub.title,13.5));
        var title = kui_ui::div(ui).relative().flex_1().min_w(0.0).overflow_hidden().flex_col()
            .child(text(ui,sub.title,13.5,if sub.done { p.muted } else { p.ink }).w_full().truncate());
        if sub.done { title = title.child(kui_ui::div(ui).absolute().left(0.0).top(9.5).w(length).h(1.0).bg(p.muted.opacity(0.7))); }
        box = box.child(button(ui,id,sub.title,34.0).w_full().pr(8.0).gap(10.0).justify_start().child(mark).child(title));
    }
    let t = kui::pro_phase(ui,action(base,"sub-presence"),kb.sub_open,0.18,0.12);
    if kb.sub_open || t > 0.001 {
        let add = kui::tr(ui,"Add","添加");
        box = box.child(kui_ui::div(ui).flex_row().items_center().h(34.0*t).gap(8.0).overflow_hidden().opacity(t)
            .child(kui::input_line(ui,kb.sub,kui::tr(ui,"Sub-issue title…","子任务标题…"),13.0,32.0,p.ink,p.muted,p.accent_soft))
            .child(button(ui,action(base,"add-sub"),add).px_pad(10.0).bg(p.chip).child(text(ui,add,12.5,p.ink))));
    }
    box
}

fn history(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var box = section(ui).gap(12.0).child(text(ui,kui::tr(ui,"Activity","动态记录"),14.0,p.ink).font_medium());
    for entry in kb.activity {
        if entry.card != kb.open_issue_idx { continue; }
        let who = if entry.actor == 0 { kb.user_name } else { assignee_name(entry.actor) };
        var line = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
            .child(render_assignee_avatar(ui,entry.actor,21.0))
            .child(text(ui,who,13.0,p.ink).font_medium());
        if entry.comment {
            line = line.child(text(ui,entry.time,12.0,p.faint));
            box = box.child(kui_ui::div(ui).w_full().flex_col().gap(6.0).px_pad(14.0).py_pad(12.0)
                .bg(p.card).border_1().border_color(p.line_strong).rounded(8.0).child(line)
                .child(kui_ui::text_el(ui,entry.body).ml(30.0).text_size(13.5).line_height(20.0).text_color(p.text)));
        } else {
            box = box.child(line.child(text(ui,entry.body,13.0,p.muted).min_w(0.0).truncate())
                .child(text(ui,str("· ",entry.time),12.0,p.faint).flex_none()));
        }
    }
    let can_send = trimmed(kb.comment.value).len > 0;
    let send = kui::tr(ui,"Send","发送");
    box.child(kui_ui::div(ui).w_full().flex_none().mt(4.0).pt(12.0).pb(8.0).pl(14.0).pr(10.0)
        .rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(8.0)
        .child(edit_area(ui,kb.comment,kui::tr(ui,"Leave a comment… (⌘↵ to send)","添加评论…（⌘↵ 发送）"),13.0,46.0,width-26.0))
        .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(8.0)
            .child(text(ui,"⌘↵",11.5,p.faint))
            .child(button(ui,action(base,"send"),send).w(28.0).rounded_full().disabled(!can_send)
                .bg(if can_send { p.primary } else { p.chip })
                .child(kui::pro_icon(ui,kui::ProIcon.ArrowUp,14.0,if can_send { p.on_primary } else { p.faint })))))
}

fn detail(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let i = kb.open_issue_idx;
    let c = kb.cards[i];
    let narrow = w < 860.0;
    let width = if narrow { w-40.0 } else { min(720.0,w-416.0) };
    let actions = kui_ui::div(ui).w_full().mt(10.0).ml(-6.0).flex_row().items_center().gap(4.0)
        .child(small_action(ui,action(base,"attach"),str(kui::tr(ui,"Attach","附件")," (",c.attachments,")"),kui::ProIcon.Paperclip))
        .child(small_action(ui,action(base,"copy-id"),c.key,kui::ProIcon.Copy))
        .child(small_action(ui,action(base,"delete"),kui::tr(ui,"Delete","删除"),kui::ProIcon.Trash));
    let body = kui_ui::div(ui).w(width).min_w(0.0).flex_none().flex_col()
        .child(edit_area(ui,kb.title,kui::tr(ui,"Issue title","问题标题"),22.0,34.0,width,true))
        .child(edit_area(ui,kb.desc,kui::tr(ui,"Add a description or reproduction steps…","添加描述或复现步骤…"),14.0,64.0,width).mt(10.0))
        .child(actions).child(kb.subissues(ui,base,width)).child(kb.history(ui,base,width));
    let props = kb.properties(ui,base,false,narrow);
    var layout = kui_ui::div(ui).id_u64(action(base,"issue-detail-scroll")).flex_1().min_h(0.0).w_full()
        .px_pad(if narrow { 20.0 } else { 44.0 }).pt(if narrow { 14.0 } else { 28.0 }).pb(40.0).overflow_y_scroll();
    if narrow { layout = layout.flex_col().gap(24.0).child(props).child(body); }
    else { layout = layout.flex_row().items_start().gap(40.0).child(body).child(props); }
    kui::pro_view_transition(ui,action(base,"kb-issue-vtx"),i,layout).flex_1().min_h(0.0)
}

fn dialog(kb: const KanbanScreen&, ui: kui_ui::Ui&, base: u64, page: kui_ui::El, w: f32) -> kui_ui::El {
    let t = kui::pro_ease(kui::pro_phase(ui,action(base,"new-modal-pres"),kb.composer_open,0.22,0.15));
    if !kb.composer_open && t < 0.001 { return page; }
    let p = kui::pro_palette();
    let narrow = w < 620.0;
    let width = min(720.0,w-32.0);
    let edit_w = width-(if narrow { 38.0 } else { 286.0 });
    let enabled = trimmed(kb.draft.value).len > 0 && kb.order.len < 128;
    let attach = kui::tr(ui,"Attach file","添加附件");
    let attached: u8[>..] = if kb.composer_attachments > 0 { str(attach," (",kb.composer_attachments,")") } else { str(attach) };
    let heading = kui_ui::div(ui).w_full().h(72.0).pl(18.0).pr(12.0).flex_none().flex_row()
        .items_center().gap(10.0).border_b_1().border_color(p.line)
        .child(kui_ui::div(ui).size(30.0).bg(p.chip).rounded(8.0).flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui,kui::ProIcon.Tasks,15.0,p.ink)))
        .child(kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
            .child(text(ui,kui::tr(ui,"New issue","新建问题"),14.0,p.ink).font_medium())
            .child(text(ui,str(kb.workspace," · ",kui::tr(ui,"Overview","总览")),12.0,p.muted)))
        .child(icon_btn(ui,action(base,"modal-close"),kui::tr(ui,"Close","关闭"),kui::ProIcon.Close));
    let fields = kui_ui::div(ui).w(edit_w+36.0).p(18.0).flex_none().flex_col().gap(14.0)
        .child(kui_ui::div(ui).w_full().h(34.0).px_pad(10.0).rounded(8.0).bg(p.panel).border_1()
            .border_color(if ui.is_focused(kb.draft.id) { p.line_strong } else { p.line }).flex_row().items_center()
            .child(kui::input_line(ui,kb.draft,kui::tr(ui,"Issue title","问题标题"),14.0,32.0,p.ink,p.muted,p.accent_soft)))
        .child(kui_ui::div(ui).w_full().min_h(96.0).p(10.0).rounded(8.0).bg(p.panel).border_1()
            .border_color(if ui.is_focused(kb.details.id) { p.line_strong } else { p.line }).flex_col()
            .child(edit_area(ui,kb.details,kui::tr(ui,"Add description…","添加详细描述…"),13.5,74.0,edit_w-22.0)))
        .child(small_action(ui,action(base,"modal-attach"),attached,kui::ProIcon.Paperclip));
    var body = kui_ui::div(ui).w_full().flex_none().flex_row();
    if narrow { body = body.flex_col(); }
    body = body.child(fields).child(kb.properties(ui,base,true,narrow));
    let more = kui::tr(ui,"Create more","继续创建");
    let amount = kui::control_width(ui,action(base,"toggle"),if kb.create_more { 1.0 } else { 0.0 },0.2,kui::disabled_motion() || ui.reduced_motion);
    let toggle = button(ui,action(base,"more"),more).role(kgpui::Role.Switch).checked(kb.create_more).gap(8.0)
        .child(kui_ui::div(ui).w(34.0).h(20.0).rounded_full().relative().bg(if kb.create_more { p.blue } else { p.line_strong })
            .child(kui_ui::div(ui).absolute().left(2.0+14.0*amount).top(2.0).size(16.0).rounded_full().bg(kui_ui::white())))
        .child(text(ui,more,12.5,p.muted));
    let cancel = kui::tr(ui,"Cancel","取消");
    let create = kui::tr(ui,"Create issue","创建问题");
    var primary = button(ui,action(base,"create"),create,32.0).px_pad(if width < 360.0 { 8.0 } else { 14.0 })
        .bg(p.primary).hover_bg(p.primary.opacity(0.9)).disabled(!enabled).opacity(if enabled { 1.0 } else { 0.45 })
        .child(text(ui,create,13.0,p.on_primary).font_medium());
    if width >= 380.0 { primary = primary.child(text(ui,"⌘↵",11.0,p.on_primary.opacity(0.65)).px_pad(5.0).rounded(5.0).bg(p.on_primary.opacity(0.08))); }
    var footer = kui_ui::div(ui).w_full().flex_none().pl(18.0).pr(14.0).h(if width < 305.0 { 88.0 } else { 57.0 })
        .border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(8.0);
    if width < 305.0 { footer = footer.flex_col().py_pad(8.0); }
    footer = footer.child(toggle).child(kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(button(ui,action(base,"cancel"),cancel,32.0).px_pad(8.0).child(text(ui,cancel,13.0,p.text)))
        .child(primary));
    let dialog = kui_ui::div(ui).id_u64(action(base,"dialog")).role(kgpui::Role.Dialog)
        .aria_label(kui::tr(ui,"New issue","新建问题")).relative().top(8.0*(1.0-t)).w(width)
        .max_h(max(160.0,ui.viewport_h-50.0)).flex_col().overflow_y_scroll().rounded(8.0).bg(p.card)
        .shadow_lg().opacity(t).border_1().border_color(p.line_strong).child(heading).child(body).child(footer);
    page.child(kui_ui::div(ui).absolute().overlay().inset_0().z_index(8).id_u64(action(base,"scrim"))
        .bg(kui_ui::black().opacity((if p.dark { 0.48 } else { 0.16 })*t))
        .flex_row().items_center().justify_center().child(dialog))
}

fn render(kb: KanbanScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(kb.id_str);
    let shell_id = action(base,"shell");
    if !kb.shell.cmd_open && !kb.shell.mobile_side_open { kb.update(ui,base); }
    else { kb.events.clear(); }
    if ui.key_pressed_named("Escape") { kb.shell.cmd_open = false; }
    let side = if kb.standalone { 0.0 } else { kb.shell.page_sidebar_width(ui,shell_id) };
    let w = if kb.standalone { ui.viewport_w } else { ui.viewport_w-side-(if side == 0.0 { 18.0 } else { 10.0 }) };
    var page = kui_ui::div(ui).id_u64(base).relative().w_full().flex_1().min_h(0.0).flex_col().bg(p.panel)
        .child(kb.top_bar(ui,base,w));
    if kb.open_issue_idx >= 0 {
        page = page.child(kb.detail(ui,base,w));
    } else {
        page = page.child(kb.scope_toolbar(ui,base,w));
        let count,_,_ = kb.scope_counts();
        let view: i64 = if kb.view_mode == KanbanViewMode.Board { 0 } else { 1 };
        let scope: i64 = match kb.scope { All => 0, Open => 2, Completed => 4 };
        var main = kui_ui::div(ui);
        if !kb.loading && count == 0 {
            let filtered = kb.filter_count() > 0 && !kb.empty;
            let label = if filtered { kui::tr(ui,"Clear filters","清除筛选") } else { kui::tr(ui,"New task","新建任务") };
            main = kui_ui::div(ui).flex_1().min_h(0.0).flex_col().items_center().justify_center().gap(12.0).px_pad(12.0)
                .child(kui::pro_empty_state(ui,if filtered { kui::ProIcon.Filter } else { kui::ProIcon.Tasks },
                    if filtered { kui::tr(ui,"No matching tasks","没有匹配的任务") } else { kui::tr(ui,"No tasks yet","暂无任务") },
                    if filtered { kui::tr(ui,"Try clearing one of your active filters or search terms.","清除筛选条件或搜索词后再试。") }
                    else { kui::tr(ui,"Issues and tasks you create for this workspace will show up here by priority.","在此工作区创建的问题与任务将按优先级分列展示。") }))
                .child(button(ui,action(base,if filtered { "clear-filter" } else { "empty-new" }),label)
                    .px_pad(12.0).bg(p.chip).child(text(ui,label,13.0,p.ink)));
        } else { main = kb.board(ui,base,w); }
        let key = view+scope+(if kb.loading { 8 } else { 0 })+(if kb.empty { 16 } else { 0 });
        page = page.child(kui::pro_view_transition(ui,action(base,"kb-main-vtx"),key,main).flex_1().min_h(0.0));
        page = kb.menus(ui,base,page,w);
    }
    page = kb.dialog(ui,base,page,w);
    if kb.standalone { return page; }
    let root = kb.shell.app_shell_page(ui,page,true,shell_id,kb.workspace,kb.user_name,kb.user_email);
    let nav = kb.shell.active_nav;
    kb.sidebar_open = !kb.shell.sidebar_collapsed;
    if kb.active_nav != nav || ui.was_clicked(kui_ui::eid_index(shell_id,100+nav)) {
        kb.active_nav = nav;
        if nav >= 5 && nav <= 7 { kb.filter_label_mask = 1 << (nav-5); }
        if nav == 3 { kb.filter_label_mask = 0; kb.filter_assignee = -1; }
        if nav == 2 { kb.filter_assignee = 0; }
        if nav == 2 || nav == 3 || nav >= 5 { kb.open_issue_idx = -1; }
        kb.emit(Change { kind: KanbanEvent.Navigate });
        ui.request_animation_frame();
    }
    root
}

var previews: KanbanScreen[24] = [KanbanScreen { id_str: "kanban-demo" };24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if ui.begin_demo("kanban:instance") { st = new("kanban-demo"); }
    st.render(ui)
}
