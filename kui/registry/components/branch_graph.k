// BranchGraph — Interactive Git commit DAG and merge-strategy previews (Before / Merge / Rebase / Squash)
// with GPU Bezier multi-lane branch rail canvas, animated segmented switcher, and clickable commit detail card.
// Direct pure-K port of upstream KUI `registry/src/components/branch_graph.rs`
// and `apps/story/src/extra_story/branch_graph.rs`.

namespace kui_branch_graph;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.pro_icons;
import components.pro_chrome;

const ROW_H: f32 = 42.0;
const BOARD_PAD: f32 = 6.0;

enum BranchStrategy {
    Open,
    Merge,
    Rebase,
    Squash,
}

struct BranchAuthor {
    name: const u8[:],
}

struct BranchCommit {
    id: const u8[:],
    hash: const u8[:],
    message_en: const u8[:],
    message_zh: const u8[:],
    body_en: const u8[:],
    body_zh: const u8[:],
    lane: i64,
    parent0: i64,
    parent1: i64,
    author: BranchAuthor,
    date_en: const u8[:],
    date_zh: const u8[:],
    additions: i64,
    deletions: i64,
    files: i64,
    tag0: const u8[:],
    tag1: const u8[:],
}

struct BranchLane {
    name: const u8[:],
}

struct BranchPullRequest {
    number: i64 = 482,
    title_en: const u8[:] = "Checkout redesign",
    title_zh: const u8[:] = "结账流程改版",
    branch: const u8[:] = "feat/checkout",
}

struct BranchGraphOptions {
    pull_request: BranchPullRequest = BranchPullRequest {},
    default_strategy: BranchStrategy = BranchStrategy.Open,
    ahead: i64 = 3,
    behind: i64 = 3,
}

struct BranchStrategyChange {
    strategy: BranchStrategy,
}

struct BranchGraph {
    id_str: const u8[:],
    options: BranchGraphOptions,
    strategy: BranchStrategy = BranchStrategy.Open,
    selected_row: i64 = -1,
}

fn new(id: const u8[:]) -> BranchGraph {
    BranchGraph {
        id_str: id,
        options: BranchGraphOptions {},
        strategy: BranchStrategy.Open,
        selected_row: -1,
    }
}

fn strategy_idx(s: BranchStrategy) -> i64 {
    match s {
        .Open => 0,
        .Merge => 1,
        .Rebase => 2,
        .Squash => 3,
    }
}

fn strategy_from_idx(i: i64) -> BranchStrategy {
    if i == 1 { return BranchStrategy.Merge; }
    if i == 2 { return BranchStrategy.Rebase; }
    if i == 3 { return BranchStrategy.Squash; }
    BranchStrategy.Open
}

fn strategy_name(ui: kui_ui::Ui&, s: BranchStrategy) -> const u8[:] {
    match s {
        .Open => kui::tr(ui, "Before", "合并前"),
        .Merge => kui::tr(ui, "Merge", "合并"),
        .Rebase => kui::tr(ui, "Rebase", "变基"),
        .Squash => kui::tr(ui, "Squash", "压缩"),
    }
}

fn lane_color(ui: kui_ui::Ui&, lane: i64) -> kgpui::Hsla {
    let _ = ui;
    let is_dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    if is_dark {
        if lane == 0 { return kui_ui::rgb(0x55adff); }
        if lane == 1 { return kui_ui::rgb(0x9c37be); }
        return kui_ui::rgb(0x00a861);
    }
    if lane == 0 { return kui_ui::rgb(0x1f7dcf); }
    if lane == 1 { return kui_ui::rgb(0x7128a5); }
    kui_ui::rgb(0x009e84)
}

fn tag_lane_color(ui: kui_ui::Ui&, tag_name: const u8[:]) -> kgpui::Hsla {
    if tag_name.len == 4 { return lane_color(ui, 0); } // "main"
    if tag_name.len == 13 { return lane_color(ui, 1); } // "feat/checkout"
    lane_color(ui, 2)
}

fn lane_x(lane: i64) -> f32 {
    22.0 + lane * 18.0
}

fn branch_mark_el(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var p1 = kui_ui::PathBuilder { .. };
    p1.move_to(kgpui::Point { x: 3.9, y: 10.6 });
    p1.line_to(kgpui::Point { x: 3.9, y: 2.2 });
    p1.stroke_into(dl, 1.2, color, true);

    var p2 = kui_ui::PathBuilder { .. };
    p2.move_to(kgpui::Point { x: 3.9, y: 8.3 });
    p2.quad_to(kgpui::Point { x: 4.2, y: 4.9 }, kgpui::Point { x: 10.1, y: 4.2 });
    p2.stroke_into(dl, 1.2, color, true);

    var d1 = kui_ui::PathBuilder { .. };
    d1.add_circle(3.9, 10.6, 2.0, 12);
    d1.fill_into(dl, color);

    var d2 = kui_ui::PathBuilder { .. };
    d2.add_circle(10.1, 4.2, 2.0, 12);
    d2.fill_into(dl, color);
    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices)
}

fn build_rows(s: BranchStrategy) -> BranchCommit[..12] {
    var rows: BranchCommit[..12] = [];
    let chloe = BranchAuthor { name: "Chloe Nguyen" };
    let daniel = BranchAuthor { name: "Daniel Kim" };
    let sofia = BranchAuthor { name: "Sofia Ramirez" };
    let marcus = BranchAuthor { name: "Marcus Johnson" };

    match s {
        .Open => {
            // Indices: 0=f3, 1=m4, 2=f2, 3=m3, 4=x1, 5=f1, 6=m2, 7=m1
            rows.push(BranchCommit {
                id: "f3", hash: "9f2c1ab",
                message_en: "Save cards for returning customers",
                message_zh: "为回访顾客保留付款卡",
                body_en: "Keeps a customer reference on the first order so saved cards appear next time.",
                body_zh: "在首次下单时保存顾客编号，以便下次结账显示已存的付款卡。",
                lane: 1, parent0: 2, parent1: -1, author: chloe,
                date_en: "2 hours ago", date_zh: "2 小时前",
                additions: 184, deletions: 32, files: 6,
                tag0: "feat/checkout", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m4", hash: "4e81d07",
                message_en: "Bump stripe-js to 4.2",
                message_zh: "升级结账 SDK 至 4.2",
                body_en: "Updates the checkout SDK and refreshes the lockfile.",
                body_zh: "更新结账 SDK 和依赖锁定文件。",
                lane: 0, parent0: 3, parent1: -1, author: daniel,
                date_en: "5 hours ago", date_zh: "5 小时前",
                additions: 12, deletions: 12, files: 2,
                tag0: "main", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f2", hash: "c7a3e52",
                message_en: "Add Apple Pay button",
                message_zh: "添加 Apple Pay 按钮",
                body_en: "Shows Apple Pay where supported and falls back to the card form.",
                body_zh: "浏览器支持时显示 Apple Pay，否则回到银行卡表单。",
                lane: 1, parent0: 5, parent1: -1, author: chloe,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 96, deletions: 8, files: 4,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m3", hash: "2d9b6f4",
                message_en: "Merge branch fix/rounding",
                message_zh: "合并金额取整修复",
                body_en: "Brings the tax calculation fix into checkout.",
                body_zh: "把税费取整修复纳入结账流程。",
                lane: 0, parent0: 6, parent1: 4, author: sofia,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "x1", hash: "a15e3c9",
                message_en: "Round tax per line item",
                message_zh: "逐条计算税费后取整",
                body_en: "Rounds each line before calculating the order total.",
                body_zh: "先对每个商品行的税费取整，再汇总订单金额。",
                lane: 2, parent0: 6, parent1: -1, author: sofia,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f1", hash: "6b04d8e",
                message_en: "Move payment into its own step",
                message_zh: "将支付移到独立步骤",
                body_en: "Separates payment selection from order review.",
                body_zh: "将支付方式选择与订单确认分开。",
                lane: 1, parent0: 6, parent1: -1, author: chloe,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 241, deletions: 117, files: 9,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m2", hash: "e3c72a0",
                message_en: "Add order summary",
                message_zh: "新增订单摘要",
                body_en: "Shows the subtotal, delivery cost and tax before paying.",
                body_zh: "付款前显示小计、配送费和税费。",
                lane: 0, parent0: 7, parent1: -1, author: marcus,
                date_en: "3 days ago", date_zh: "3 天前",
                additions: 132, deletions: 14, files: 5,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m1", hash: "0f5d9b3",
                message_en: "Ship checkout v1",
                message_zh: "发布结账流程初版",
                body_en: "Adds the first complete checkout flow.",
                body_zh: "接通第一版完整结账流程。",
                lane: 0, parent0: -1, parent1: -1, author: marcus,
                date_en: "4 days ago", date_zh: "4 天前",
                additions: 410, deletions: 0, files: 12,
                tag0: "", tag1: "",
            });
        },
        .Merge => {
            // Indices: 0=merge482, 1=f3, 2=m4, 3=f2, 4=m3, 5=x1, 6=f1, 7=m2, 8=m1
            rows.push(BranchCommit {
                id: "preview-merge-482", hash: "7a4e19c",
                message_en: "Merge pull request #482 from feat/checkout",
                message_zh: "合并来自 feat/checkout 的请求 #482",
                body_en: "Preserves both main and feat/checkout commit histories via a two-parent merge commit.",
                body_zh: "通过双父合并提交将 feat/checkout 纳入 main，同时保留两条分支历史。",
                lane: 0, parent0: 2, parent1: 1, author: chloe,
                date_en: "Just now", date_zh: "刚刚",
                additions: 521, deletions: 157, files: 19,
                tag0: "main", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f3", hash: "9f2c1ab",
                message_en: "Save cards for returning customers",
                message_zh: "为回访顾客保留付款卡",
                body_en: "Keeps a customer reference on the first order so saved cards appear next time.",
                body_zh: "在首次下单时保存顾客编号，以便下次结账显示已存的付款卡。",
                lane: 1, parent0: 3, parent1: -1, author: chloe,
                date_en: "2 hours ago", date_zh: "2 小时前",
                additions: 184, deletions: 32, files: 6,
                tag0: "feat/checkout", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m4", hash: "4e81d07",
                message_en: "Bump stripe-js to 4.2",
                message_zh: "升级结账 SDK 至 4.2",
                body_en: "Updates the checkout SDK and refreshes the lockfile.",
                body_zh: "更新结账 SDK 和依赖锁定文件。",
                lane: 0, parent0: 4, parent1: -1, author: daniel,
                date_en: "5 hours ago", date_zh: "5 小时前",
                additions: 12, deletions: 12, files: 2,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f2", hash: "c7a3e52",
                message_en: "Add Apple Pay button",
                message_zh: "添加 Apple Pay 按钮",
                body_en: "Shows Apple Pay where supported and falls back to the card form.",
                body_zh: "浏览器支持时显示 Apple Pay，否则回到银行卡表单。",
                lane: 1, parent0: 6, parent1: -1, author: chloe,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 96, deletions: 8, files: 4,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m3", hash: "2d9b6f4",
                message_en: "Merge branch fix/rounding",
                message_zh: "合并金额取整修复",
                body_en: "Brings the tax calculation fix into checkout.",
                body_zh: "把税费取整修复纳入结账流程。",
                lane: 0, parent0: 7, parent1: 5, author: sofia,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "x1", hash: "a15e3c9",
                message_en: "Round tax per line item",
                message_zh: "逐条计算税费后取整",
                body_en: "Rounds each line before calculating the order total.",
                body_zh: "先对每个商品行的税费取整，再汇总订单金额。",
                lane: 2, parent0: 7, parent1: -1, author: sofia,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f1", hash: "6b04d8e",
                message_en: "Move payment into its own step",
                message_zh: "将支付移到独立步骤",
                body_en: "Separates payment selection from order review.",
                body_zh: "将支付方式选择与订单确认分开。",
                lane: 1, parent0: 7, parent1: -1, author: chloe,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 241, deletions: 117, files: 9,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m2", hash: "e3c72a0",
                message_en: "Add order summary",
                message_zh: "新增订单摘要",
                body_en: "Shows the subtotal, delivery cost and tax before paying.",
                body_zh: "付款前显示小计、配送费和税费。",
                lane: 0, parent0: 8, parent1: -1, author: marcus,
                date_en: "3 days ago", date_zh: "3 天前",
                additions: 132, deletions: 14, files: 5,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m1", hash: "0f5d9b3",
                message_en: "Ship checkout v1",
                message_zh: "发布结账流程初版",
                body_en: "Adds the first complete checkout flow.",
                body_zh: "接通第一版完整结账流程。",
                lane: 0, parent0: -1, parent1: -1, author: marcus,
                date_en: "4 days ago", date_zh: "4 天前",
                additions: 410, deletions: 0, files: 12,
                tag0: "", tag1: "",
            });
        },
        .Rebase => {
            // Indices: 0=f3', 1=f2', 2=f1', 3=m4, 4=m3, 5=x1, 6=m2, 7=m1
            rows.push(BranchCommit {
                id: "f3", hash: "b8d21e4",
                message_en: "Save cards for returning customers",
                message_zh: "为回访顾客保留付款卡",
                body_en: "Keeps a customer reference on the first order so saved cards appear next time.",
                body_zh: "在首次下单时保存顾客编号，以便下次结账显示已存的付款卡。",
                lane: 0, parent0: 1, parent1: -1, author: chloe,
                date_en: "2 hours ago", date_zh: "2 小时前",
                additions: 184, deletions: 32, files: 6,
                tag0: "main", tag1: "feat/checkout",
            });
            rows.push(BranchCommit {
                id: "f2", hash: "5c94a1f",
                message_en: "Add Apple Pay button",
                message_zh: "添加 Apple Pay 按钮",
                body_en: "Shows Apple Pay where supported and falls back to the card form.",
                body_zh: "浏览器支持时显示 Apple Pay，否则回到银行卡表单。",
                lane: 0, parent0: 2, parent1: -1, author: chloe,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 96, deletions: 8, files: 4,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "f1", hash: "3f18c6a",
                message_en: "Move payment into its own step",
                message_zh: "将支付移到独立步骤",
                body_en: "Separates payment selection from order review.",
                body_zh: "将支付方式选择与订单确认分开。",
                lane: 0, parent0: 3, parent1: -1, author: chloe,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 241, deletions: 117, files: 9,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m4", hash: "4e81d07",
                message_en: "Bump stripe-js to 4.2",
                message_zh: "升级结账 SDK 至 4.2",
                body_en: "Updates the checkout SDK and refreshes the lockfile.",
                body_zh: "更新结账 SDK 和依赖锁定文件。",
                lane: 0, parent0: 4, parent1: -1, author: daniel,
                date_en: "5 hours ago", date_zh: "5 小时前",
                additions: 12, deletions: 12, files: 2,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m3", hash: "2d9b6f4",
                message_en: "Merge branch fix/rounding",
                message_zh: "合并金额取整修复",
                body_en: "Brings the tax calculation fix into checkout.",
                body_zh: "把税费取整修复纳入结账流程。",
                lane: 0, parent0: 6, parent1: 5, author: sofia,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "x1", hash: "a15e3c9",
                message_en: "Round tax per line item",
                message_zh: "逐条计算税费后取整",
                body_en: "Rounds each line before calculating the order total.",
                body_zh: "先对每个商品行的税费取整，再汇总订单金额。",
                lane: 2, parent0: 6, parent1: -1, author: sofia,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m2", hash: "e3c72a0",
                message_en: "Add order summary",
                message_zh: "新增订单摘要",
                body_en: "Shows the subtotal, delivery cost and tax before paying.",
                body_zh: "付款前显示小计、配送费和税费。",
                lane: 0, parent0: 7, parent1: -1, author: marcus,
                date_en: "3 days ago", date_zh: "3 天前",
                additions: 132, deletions: 14, files: 5,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m1", hash: "0f5d9b3",
                message_en: "Ship checkout v1",
                message_zh: "发布结账流程初版",
                body_en: "Adds the first complete checkout flow.",
                body_zh: "接通第一版完整结账流程。",
                lane: 0, parent0: -1, parent1: -1, author: marcus,
                date_en: "4 days ago", date_zh: "4 天前",
                additions: 410, deletions: 0, files: 12,
                tag0: "", tag1: "",
            });
        },
        .Squash => {
            // Indices: 0=squash482, 1=m4, 2=m3, 3=x1, 4=m2, 5=m1
            rows.push(BranchCommit {
                id: "preview-squash-482", hash: "8c20f3d",
                message_en: "Checkout redesign (#482)",
                message_zh: "结账流程改版 (#482)",
                body_en: "Combines all 3 commits from feat/checkout into a single linear commit on main.",
                body_zh: "将 feat/checkout 的 3 次提交压缩为 main 上的单次线性提交。",
                lane: 0, parent0: 1, parent1: -1, author: chloe,
                date_en: "Just now", date_zh: "刚刚",
                additions: 521, deletions: 157, files: 19,
                tag0: "main", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m4", hash: "4e81d07",
                message_en: "Bump stripe-js to 4.2",
                message_zh: "升级结账 SDK 至 4.2",
                body_en: "Updates the checkout SDK and refreshes the lockfile.",
                body_zh: "更新结账 SDK 和依赖锁定文件。",
                lane: 0, parent0: 2, parent1: -1, author: daniel,
                date_en: "5 hours ago", date_zh: "5 小时前",
                additions: 12, deletions: 12, files: 2,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m3", hash: "2d9b6f4",
                message_en: "Merge branch fix/rounding",
                message_zh: "合并金额取整修复",
                body_en: "Brings the tax calculation fix into checkout.",
                body_zh: "把税费取整修复纳入结账流程。",
                lane: 0, parent0: 4, parent1: 3, author: sofia,
                date_en: "Yesterday", date_zh: "昨天",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "x1", hash: "a15e3c9",
                message_en: "Round tax per line item",
                message_zh: "逐条计算税费后取整",
                body_en: "Rounds each line before calculating the order total.",
                body_zh: "先对每个商品行的税费取整，再汇总订单金额。",
                lane: 2, parent0: 4, parent1: -1, author: sofia,
                date_en: "2 days ago", date_zh: "2 天前",
                additions: 18, deletions: 6, files: 3,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m2", hash: "e3c72a0",
                message_en: "Add order summary",
                message_zh: "新增订单摘要",
                body_en: "Shows the subtotal, delivery cost and tax before paying.",
                body_zh: "付款前显示小计、配送费和税费。",
                lane: 0, parent0: 5, parent1: -1, author: marcus,
                date_en: "3 days ago", date_zh: "3 天前",
                additions: 132, deletions: 14, files: 5,
                tag0: "", tag1: "",
            });
            rows.push(BranchCommit {
                id: "m1", hash: "0f5d9b3",
                message_en: "Ship checkout v1",
                message_zh: "发布结账流程初版",
                body_en: "Adds the first complete checkout flow.",
                body_zh: "接通第一版完整结账流程。",
                lane: 0, parent0: -1, parent1: -1, author: marcus,
                date_en: "4 days ago", date_zh: "4 天前",
                additions: 410, deletions: 0, files: 12,
                tag0: "", tag1: "",
            });
        }
    }
    rows
}

fn draw_edge_curve(
    dl: kui_ui::DrawList&,
    ax: f32, ay: f32,
    zx: f32, zy: f32,
    secondary: bool,
    color: kgpui::Hsla
) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kgpui::Point { x: ax, y: ay });
    if abs(ax - zx) < 0.1 {
        pb.line_to(kgpui::Point { x: zx, y: zy });
    } else {
        let delta = zy - ay;
        let dx = abs(zx - ax);
        let span = min(13.2 + dx * (11.44 / 18.0), abs(delta));
        let rise = if delta < 0.0 { -span } else { span };
        let start_y = if secondary { zy - rise } else { ay };
        let end_y = if secondary { zy } else { ay + rise };
        pb.line_to(kgpui::Point { x: ax, y: start_y });
        pb.cubic_to(
            kgpui::Point { x: ax, y: start_y + rise * 0.56 },
            kgpui::Point { x: zx, y: end_y - rise * 0.56 },
            kgpui::Point { x: zx, y: end_y }
        );
        pb.line_to(kgpui::Point { x: zx, y: zy });
    }
    pb.stroke_into(dl, 2.0, color, true);
}

fn fmt_signed_int(buf: u8[..24]&, sign: const u8[:], v: i64) {
    var i: i64 = 0;
    while i < sign.len { buf.push(sign[i]); i = i + 1; }
    if v >= 1000 {
        buf.push('0' + ((v / 1000) % 10) as u8);
        buf.push('0' + ((v / 100) % 10) as u8);
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else if v >= 100 {
        buf.push('0' + ((v / 100) % 10) as u8);
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else if v >= 10 {
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else {
        buf.push('0' + (v % 10) as u8);
    }
}

fn fmt_files(buf: u8[..24]&, v: i64, zh: bool) {
    if v >= 100 {
        buf.push('0' + ((v / 100) % 10) as u8);
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else if v >= 10 {
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else {
        buf.push('0' + (v % 10) as u8);
    }
    let suf: const u8[:] = if zh { " 个文件" } else { " files" };
    var i: i64 = 0;
    while i < suf.len { buf.push(suf[i]); i = i + 1; }
}

fn summary_text(ui: kui_ui::Ui&, s: BranchStrategy) -> const u8[:] {
    match s {
        .Open => kui::tr(
            ui,
            "feat/checkout is 3 commits ahead of main and 3 behind.",
            "feat/checkout 比 main 领先 3 次提交，落后 3 次。"
        ),
        .Merge => kui::tr(
            ui,
            "A merge commit brings 3 commits into main and keeps both lines of history.",
            "3 次提交经合并纳入 main，两条历史都保留。"
        ),
        .Rebase => kui::tr(
            ui,
            "3 commits replayed on top of main with new hashes.",
            "3 次提交在 main 上重新应用，并生成新哈希。"
        ),
        .Squash => kui::tr(
            ui,
            "3 commits squashed into one commit on main.",
            "3 次提交在 main 上压缩为一次提交。"
        ),
    }
}

fn render(bg: BranchGraph&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = 10.0;
    let root_id = kui_ui::eid_hash(bg.id_str);
    let now = kui_ui::now_secs();

    // Persistent strategy + selected commit row + animated segmented thumb slide.
    let sel_state_id = kui_ui::eid_child(root_id, "sel_row");
    var strat_i = strategy_idx(bg.strategy);
    var sel_row = bg.selected_row;
    var thumb_pos: f32 = 0.0;
    {
        let st .= ui.state_of(root_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = strat_i;
            st.primary_slide = kui_ui::slide_snappy(strat_i);
        } else {
            strat_i = st.int_val;
        }
        let pos, _, _ = st.primary_slide.sample(now);
        thumb_pos = pos;
    }
    {
        let ss .= ui.state_of(sel_state_id);
        if !ss.initialized {
            ss.initialized = true;
            ss.int_val = -1;
        }
        sel_row = ss.int_val;
    }

    let strat = strategy_from_idx(strat_i);
    bg.strategy = strat;
    bg.selected_row = sel_row;

    let rows = build_rows(strat);
    let n_rows = rows.len;
    if sel_row >= n_rows { sel_row = -1; }

    let selected_lane: i64 = if sel_row >= 0 { rows[sel_row].lane } else { -1 };

    // Header: PR title + #482 + animated 4-strategy segmented switcher.
    let seg_w: f32 = 280.0;
    let btn_w: f32 = (seg_w - 6.0) / 4.0;
    var clicked_strat: i64 = -1;

    var seg = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .relative().w(seg_w).h(36.0).flex_none()
        .p(3.0).rounded(radius).bg(p.stage)
        .flex().items_center()
        .child(
            kui_ui::div(ui)
                .absolute().top(3.0).left(3.0 + thumb_pos * btn_w)
                .w(btn_w).h(30.0)
                .rounded(8.0).bg(p.panel)
                .border_1().border_color(p.line)
        );

    var si: i64 = 0;
    while si < 4 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(root_id, "strat"), si);
        if ui.was_clicked(sid) { clicked_strat = si; }
        let is_on = si == strat_i;
        seg = seg.child(
            kui_ui::div(ui)
                .id_u64(sid).role(kgpui::Role.RadioButton).cursor_pointer()
                .w(btn_w).h(30.0).flex_none()
                .flex().items_center().justify_center()
                .text_size(12.5).whitespace_nowrap()
                .font_weight(if is_on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if is_on { p.ink } else { p.secondary })
                .text(strategy_name(ui, strategy_from_idx(si)))
        );
        si = si + 1;
    }

    let pr_title: const u8[:] = kui::tr(ui, bg.options.pull_request.title_en, bg.options.pull_request.title_zh);
    var pr_num_buf: u8[..24] = [];
    fmt_signed_int(pr_num_buf, "#", bg.options.pull_request.number);

    let header = kui_ui::div(ui)
        .w_full().min_h(44.0).px_pad(6.0)
        .flex().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().items_center().gap(7.0)
                .child(branch_mark_el(ui, p.secondary))
                .child(
                    kui_ui::div(ui).min_w(0.0).truncate()
                        .text_size(15.0).font_medium().text_color(p.ink)
                        .text(pr_title)
                )
                .child(
                    kui_ui::div(ui).flex_none().whitespace_nowrap()
                        .text_size(13.0).font_mono().text_color(p.secondary)
                        .text(pr_num_buf)
                )
        )
        .child(seg);

    // Build GPU DAG rail canvas on left inset column (width = 76px, height = board_h).
    let board_h = max(8, n_rows) * ROW_H + 2.0 * BOARD_PAD;
    let rail_w: f32 = 76.0;
    var dl = kui_ui::DrawList { .. };

    // 1. Draw parent edges (primary & secondary merge curves).
    var ri: i64 = 0;
    while ri < n_rows {
        let row = rows[ri];
        let cy = BOARD_PAD + ROW_H * (ri + 0.5);
        let cx = lane_x(row.lane);

        if row.parent0 >= 0 && row.parent0 < n_rows {
            let par = rows[row.parent0];
            let py = BOARD_PAD + ROW_H * (row.parent0 + 0.5);
            let px_x = lane_x(par.lane);
            let dim_a: f32 = if selected_lane < 0 || selected_lane == row.lane { 1.0 } else { 0.34 };
            draw_edge_curve(dl, px_x, py, cx, cy, false, lane_color(ui, row.lane).opacity(dim_a));
        }
        if row.parent1 >= 0 && row.parent1 < n_rows {
            let par2 = rows[row.parent1];
            let py2 = BOARD_PAD + ROW_H * (row.parent1 + 0.5);
            let px2 = lane_x(par2.lane);
            let dim_b: f32 = if selected_lane < 0 || selected_lane == par2.lane { 1.0 } else { 0.34 };
            draw_edge_curve(dl, px2, py2, cx, cy, true, lane_color(ui, par2.lane).opacity(dim_b));
        }
        ri = ri + 1;
    }

    // 2. Draw commit dots (selection halo, panel mask ring, colored dot, hollow center for merge commits).
    var di: i64 = 0;
    while di < n_rows {
        let row = rows[di];
        let cy = BOARD_PAD + ROW_H * (di + 0.5);
        let cx = lane_x(row.lane);
        let dim_a: f32 = if selected_lane < 0 || selected_lane == row.lane { 1.0 } else { 0.34 };
        let col = lane_color(ui, row.lane).opacity(dim_a);

        if sel_row == di {
            var halo = kui_ui::PathBuilder { .. };
            halo.add_circle(cx, cy, 9.5, 18);
            halo.fill_into(dl, col.opacity(0.20));
        }
        var mask = kui_ui::PathBuilder { .. };
        mask.add_circle(cx, cy, 7.6, 16);
        mask.fill_into(dl, p.panel);

        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(cx, cy, 4.8, 16);
        dot.fill_into(dl, col);

        if row.parent1 >= 0 {
            var inner = kui_ui::PathBuilder { .. };
            inner.add_circle(cx, cy, 2.8, 14);
            inner.fill_into(dl, p.panel);
        }
        di = di + 1;
    }

    // Commit list rows layered next to/over the rail canvas.
    var clicked_row: i64 = -1;
    var board = kui_ui::div(ui)
        .relative().w_full().h(board_h).flex_none()
        .rounded(radius).border_1().border_color(p.line)
        .overflow_hidden();

    var ci: i64 = 0;
    while ci < n_rows {
        let row = rows[ci];
        let rid = kui_ui::eid_index(kui_ui::eid_child(root_id, "commit"), ci);
        if ui.was_clicked(rid) { clicked_row = ci; }
        let is_sel = sel_row == ci;
        let is_dim = selected_lane >= 0 && selected_lane != row.lane;
        let top_y = BOARD_PAD + ci * ROW_H;

        let msg_txt: const u8[:] = kui::tr(ui, row.message_en, row.message_zh);
        let dt_txt: const u8[:] = kui::tr(ui, row.date_en, row.date_zh);

        var msg_wrap = kui_ui::div(ui)
            .flex_1().min_w(0.0)
            .flex().items_center().gap(6.0);
        if row.parent1 >= 0 {
            msg_wrap = msg_wrap.child(branch_mark_el(ui, p.secondary));
        }
        msg_wrap = msg_wrap.child(
            kui_ui::div(ui)
                .min_w(0.0).truncate()
                .text_size(13.5)
                .font_weight(if is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if is_dim { p.ink.opacity(0.48) } else { p.ink })
                .text(msg_txt)
        );
        if row.tag0.len > 0 {
            let tc0 = tag_lane_color(ui, row.tag0);
            msg_wrap = msg_wrap.child(
                kui_ui::div(ui)
                    .flex_none().px_pad(6.0).h(18.0)
                    .rounded(5.0).bg(tc0.opacity(0.14))
                    .flex().items_center().gap(4.0)
                    .child(kui_ui::div(ui).w(5.0).h(5.0).flex_none().rounded(999.0).bg(tc0))
                    .child(
                        kui_ui::div(ui)
                            .text_size(10.5).whitespace_nowrap().text_color(p.ink)
                            .text(row.tag0)
                    )
            );
        }
        if row.tag1.len > 0 {
            let tc1 = tag_lane_color(ui, row.tag1);
            msg_wrap = msg_wrap.child(
                kui_ui::div(ui)
                    .flex_none().px_pad(6.0).h(18.0)
                    .rounded(5.0).bg(tc1.opacity(0.14))
                    .flex().items_center().gap(4.0)
                    .child(kui_ui::div(ui).w(5.0).h(5.0).flex_none().rounded(999.0).bg(tc1))
                    .child(
                        kui_ui::div(ui)
                            .text_size(10.5).whitespace_nowrap().text_color(p.ink)
                            .text(row.tag1)
                    )
            );
        }

        board = board.child(
            kui_ui::div(ui)
                .id_u64(rid).role(kgpui::Role.ListItem).cursor_pointer()
                .absolute().top(top_y).left(4.0).right(4.0).h(ROW_H)
                .pl(rail_w).pr(12.0)
                .flex().items_center().gap(10.0)
                .rounded(8.0)
                .bg(if is_sel { p.hover } else { p.panel.opacity(0.0) })
                .child(msg_wrap)
                .child(kui::pro_person_avatar(ui, row.author.name, 20.0, false, kui::ProPresence.Hidden))
                .child(
                    kui_ui::div(ui)
                        .w(60.0).flex_none()
                        .text_size(11.5).font_mono()
                        .text_color(if is_dim { p.secondary.opacity(0.5) } else { p.secondary })
                        .text(row.hash)
                )
                .child(
                    kui_ui::div(ui)
                        .w(78.0).flex_none().text_right().whitespace_nowrap()
                        .text_size(11.5)
                        .text_color(if is_dim { p.secondary.opacity(0.5) } else { p.secondary })
                        .text(dt_txt)
                )
        );
        ci = ci + 1;
    }

    // Paint the DAG canvas over the left rail strip so dots sit cleanly inside the row band.
    board = board.child(
        kui_ui::div(ui).absolute().left(0.0).top(0.0)
            .child(kui_ui::canvas_el(ui, rail_w, board_h, dl.vertices))
    );

    // Floating commit detail card when a row is selected (matching upstream BranchGraph::detail).
    if sel_row >= 0 && sel_row < n_rows {
        let crow = rows[sel_row];
        let row_y = BOARD_PAD + ROW_H * (sel_row + 0.5);
        let pop_top = if row_y + 150.0 < board_h { row_y + 16.0 } else { max(6.0, row_y - 154.0) };

        var add_buf: u8[..24] = [];
        fmt_signed_int(add_buf, "+", crow.additions);
        var del_buf: u8[..24] = [];
        fmt_signed_int(del_buf, "−", crow.deletions);
        var file_buf: u8[..24] = [];
        fmt_files(file_buf, crow.files, ui.chinese);

        let total_chg = crow.additions + crow.deletions;
        let green_cnt: i64 = if total_chg > 0 {
            floor((crow.additions * 5.0) / total_chg + 0.5) as i64
        } else { 0 };

        var meter = kui_ui::div(ui).flex().items_center().gap(2.0).flex_none();
        var mi: i64 = 0;
        while mi < 5 {
            meter = meter.child(
                kui_ui::div(ui).w(6.0).h(6.0).rounded(1.5)
                    .bg(if mi < green_cnt { p.success } else { p.danger })
            );
            mi = mi + 1;
        }

        let close_id = kui_ui::eid_child(root_id, "close_detail");
        if ui.was_clicked(close_id) { clicked_row = sel_row; }

        board = board.child(
            kui_ui::div(ui)
                .absolute().left(rail_w - 4.0).top(pop_top)
                .w(340.0).p(12.0)
                .rounded(radius).border_1().border_color(p.line)
                .bg(p.panel)
                .flex().flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).truncate()
                                .text_size(13.0).font_medium().text_color(p.ink)
                                .text(kui::tr(ui, crow.message_en, crow.message_zh))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(close_id).role(kgpui::Role.Button).cursor_pointer()
                                .w(20.0).h(20.0).flex_none()
                                .flex().items_center().justify_center()
                                .rounded(5.0).bg(p.hover)
                                .child(kui::glyph_icon(ui, kui::Glyph.Close, 11.0, p.secondary))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0).line_height(16.0).text_color(p.secondary)
                        .text(kui::tr(ui, crow.body_en, crow.body_zh))
                )
                .child(
                    kui_ui::div(ui)
                        .flex().items_center().gap(5.0)
                        .text_size(11.0).text_color(p.secondary)
                        .child(kui::pro_person_avatar(ui, crow.author.name, 16.0, false, kui::ProPresence.Hidden))
                        .child(kui_ui::div(ui).text(crow.author.name))
                        .child(kui_ui::div(ui).text("·"))
                        .child(kui_ui::div(ui).text(kui::tr(ui, crow.date_en, crow.date_zh)))
                )
                .child(
                    kui_ui::div(ui)
                        .pt(6.0).border_t_1().border_color(p.line)
                        .w_full().flex().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex().items_center().gap(6.0)
                                .child(kui::glyph_icon(ui, kui::Glyph.Link, 11.0, p.faint))
                                .child(kui_ui::div(ui).text_size(11.0).font_mono().text_color(p.secondary).text(crow.hash))
                                .child(kui_ui::div(ui).text_size(11.0).font_mono().text_color(p.success).text(add_buf))
                                .child(kui_ui::div(ui).text_size(11.0).font_mono().text_color(p.danger).text(del_buf))
                                .child(meter)
                        )
                        .child(
                            kui_ui::div(ui).flex_none().whitespace_nowrap()
                                .text_size(11.0).text_color(p.secondary)
                                .text(file_buf)
                        )
                )
        );
    }

    // Apply interactions after layout reads.
    var reset_sel = false;
    {
        let st .= ui.state_of(root_id);
        if clicked_strat >= 0 && clicked_strat != st.int_val {
            st.int_val = clicked_strat;
            st.primary_slide.duration(clicked_strat, 0.22, false);
            reset_sel = true;
        }
    }
    {
        let ss .= ui.state_of(sel_state_id);
        if reset_sel {
            ss.int_val = -1;
        } else if clicked_row >= 0 {
            if ss.int_val == clicked_row {
                ss.int_val = -1;
            } else {
                ss.int_val = clicked_row;
            }
        }
    }

    // Footer strategy summary line.
    let footer = kui_ui::div(ui)
        .w_full().min_h(30.0).px_pad(6.0)
        .flex().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1().min_w(0.0)
                .text_size(12.5).line_height(17.0).text_color(p.secondary)
                .text(summary_text(ui, strat))
        )
        .child(
            kui_ui::div(ui).flex_none().whitespace_nowrap()
                .text_size(11.0).text_color(p.faint)
                .text(kui::tr(ui, "Click commit for diff", "点击提交查看变更"))
        );

    kui_ui::div(ui)
        .id_u64(root_id).role(kgpui::Role.Group)
        .w(720.0).flex_none().p(8.0)
        .rounded(radius).border_1().border_color(p.line)
        .bg(p.panel)
        .flex().flex_col().gap(8.0)
        .child(header)
        .child(board)
        .child(footer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var bg = new("branch_graph_demo");
    kui_ui::div(ui)
        .w_full().py_pad(14.0).px_pad(12.0)
        .flex().items_center().justify_center()
        .child(render(bg, ui))
}
