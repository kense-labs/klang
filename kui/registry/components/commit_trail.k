namespace kui_commit_trail;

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

// ---------------------------------------------------------------------------
// CommitTrail — Git commit feed on a vertical blue rail with live pending
// "Committing" spinning arc + upward spark, inline backtick file/branch
// ref chips, semantic kind pills, foldable S-curved PathBuilder merge wires,
// branch switcher popover, and expandable commit detail drawers.
// 1:1 port of upstream `registry/src/components/commit_trail.rs`.
// ---------------------------------------------------------------------------

let REF_FILE_SVG: const u8[:] = "<path d=\"M8 7L16 7M8 11L12 11M13 21.5V18C13 16.3431 14.3431 15 16 15H19.5M20 13.5V9C20 5.68629 18.3137 3 14 3H10C5.68629 3 4 5.68629 4 9V15C4 18.3137 5.68629 21 10 21H13.5\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let REF_BRANCH_SVG: const u8[:] = "<path d=\"M7 19H13C16.5 19 19 17.5 19 13V10M5 7V17\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"></path><circle cx=\"5\" cy=\"5\" r=\"2.2\" stroke=\"currentColor\" stroke-width=\"1.8\"></circle><circle cx=\"19\" cy=\"5\" r=\"2.2\" stroke=\"currentColor\" stroke-width=\"1.8\"></circle><circle cx=\"5\" cy=\"19\" r=\"2.2\" stroke=\"currentColor\" stroke-width=\"1.8\"></circle>";

enum CommitKind {
    None,
    Feat,
    Fix,
    Refactor,
    Test,
    Perf,
    Docs,
    Chore,
    Release,
    Merge,
}

struct CommitAuthor {
    name: const u8[:] = "",
    agent: bool = false,
}

struct TrailCommit {
    id: const u8[:] = "",
    prefix_en: const u8[:] = "",
    prefix_zh: const u8[:] = "",
    ref1: const u8[:] = "",
    ref1_is_file: bool = true,
    mid_en: const u8[:] = "",
    mid_zh: const u8[:] = "",
    ref2: const u8[:] = "",
    ref2_is_file: bool = false,
    author: CommitAuthor = CommitAuthor { .. },
    has_co_author: bool = false,
    co_author: CommitAuthor = CommitAuthor { .. },
    time: const u8[:] = "",
    full_date: const u8[:] = "",
    kind: CommitKind = CommitKind.None,
    files: i64 = 0,
    added: i64 = 0,
    removed: i64 = 0,
    body: const u8[:] = "",
    pending: bool = false,
    is_merge: bool = false,
    sub_start: i64 = 0,
    sub_count: i64 = 0,
}

enum MessageToken {
    Text,
    RefChip,
}

enum CommitTrailEvent {
    BranchChanged,
    OpenCommitChanged,
    ToggleMerge,
    CopiedHash,
}

struct CommitTrail {
    id: const u8[:] = "commit-trail",
    active_branch_idx: i64 = 0,
    commits: TrailCommit[..8] = [],
    sub_commits: TrailCommit[..8] = [],
    has_more: bool = true,
}

fn populate_branch_commits(ct: CommitTrail&, branch_idx: i64) {
    ct.id = "commit-trail";
    ct.active_branch_idx = branch_idx;
    ct.has_more = branch_idx == 0;
    ct.commits.clear();
    ct.sub_commits.clear();

    let claude = CommitAuthor { name: "Claude", agent: true };
    let mara = CommitAuthor { name: "Mara Lind", agent: false };
    let tomas = CommitAuthor { name: "Tomás Reyes", agent: false };
    let kai = CommitAuthor { name: "Kai Brandt", agent: false };
    let yuki = CommitAuthor { name: "Yuki Sato", agent: false };

    if branch_idx == 1 {
        // invoice-pdf
        ct.commits.push(TrailCommit {
            id: "d7a90c4e", prefix_en: "Render line items as a PDF table", prefix_zh: "将账单明细渲染为 PDF 表格",
            author: claude, time: "41m", full_date: "Today, 14:19 UTC", kind: CommitKind.Feat, files: 4, added: 286, removed: 22,
        });
        ct.commits.push(TrailCommit {
            id: "53f1b8a0", prefix_en: "Embed fonts in invoice exports", prefix_zh: "在发票导出文件中内嵌字体",
            author: tomas, has_co_author: true, co_author: claude, time: "43m", full_date: "Today, 14:17 UTC", kind: CommitKind.Perf, files: 2, added: 94, removed: 8,
        });
        ct.commits.push(TrailCommit {
            id: "8c4e12d9", prefix_en: "Add the PDF route in ", prefix_zh: "在 ", ref1: "routes.ts", ref1_is_file: true, mid_en: "", mid_zh: " 中新增 PDF 导出路由",
            author: claude, time: "46m", full_date: "Today, 14:14 UTC", kind: CommitKind.Feat, files: 3, added: 68, removed: 5,
        });
        return;
    }

    if branch_idx == 2 {
        // tax-rates
        ct.commits.push(TrailCommit {
            id: "7a11e02c", prefix_en: "Sync EU VAT rate table", prefix_zh: "同步欧盟增值税税率表",
            author: claude, time: "51m", full_date: "Today, 14:09 UTC", kind: CommitKind.Feat, files: 2, added: 112, removed: 19,
        });
        ct.commits.push(TrailCommit {
            id: "19c4b08e", prefix_en: "Add VAT regression tests", prefix_zh: "新增增值税计算回归测试",
            author: yuki, time: "55m", full_date: "Today, 14:05 UTC", kind: CommitKind.Test, files: 1, added: 64, removed: 0,
        });
        return;
    }

    // Default main branch (5 top-level + 5 merged sub-commits = 9 landed + 1 pending)
    ct.commits.push(TrailCommit {
        id: "f9c81a20",
        prefix_en: "Retry failed webhooks in ", prefix_zh: "在 ",
        ref1: "queue.ts", ref1_is_file: true,
        mid_en: "", mid_zh: " 中重试失败的 Webhook",
        author: claude, time: "now", pending: true,
    });
    ct.commits.push(TrailCommit {
        id: "a41c7e2b",
        prefix_en: "Bump version in ", prefix_zh: "在 ",
        ref1: "package.json", ref1_is_file: true,
        mid_en: "", mid_zh: " 中升级版本号",
        author: mara, time: "26m", full_date: "Today, 14:34 UTC",
        kind: CommitKind.Release, files: 2, added: 14, removed: 4,
        body: "Prepare 3.1 release artifacts and update lockfile metadata.",
    });
    ct.commits.push(TrailCommit {
        id: "9be20f11",
        prefix_en: "Merge ", prefix_zh: "将 ",
        ref1: "invoice-pdf", ref1_is_file: false,
        mid_en: " into ", mid_zh: " 合并至 ",
        ref2: "main", ref2_is_file: false,
        author: tomas, time: "38m", full_date: "Today, 14:22 UTC",
        is_merge: true, sub_start: 0, sub_count: 3,
    });
    ct.commits.push(TrailCommit {
        id: "e02c6d97",
        prefix_en: "Fix rounding in ", prefix_zh: "修复 ",
        ref1: "proration.ts", ref1_is_file: true,
        mid_en: "", mid_zh: " 中的按比例计费舍入误差",
        author: kai, has_co_author: true, co_author: claude,
        time: "44m", full_date: "Today, 14:16 UTC",
        kind: CommitKind.Fix, files: 2, added: 18, removed: 9,
        body: "Switch mid-cycle seat proration to banker's rounding.",
    });
    ct.commits.push(TrailCommit {
        id: "3b7d91f4",
        prefix_en: "Merge ", prefix_zh: "将 ",
        ref1: "tax-rates", ref1_is_file: false,
        mid_en: " into ", mid_zh: " 合并至 ",
        ref2: "main", ref2_is_file: false,
        author: yuki, time: "48m", full_date: "Today, 14:12 UTC",
        is_merge: true, sub_start: 3, sub_count: 2,
    });

    // Sub-commits for invoice-pdf (0..3) and tax-rates (3..5)
    ct.sub_commits.push(TrailCommit {
        id: "d7a90c4e", prefix_en: "Render line items as a PDF table", prefix_zh: "将账单明细渲染为 PDF 表格",
        author: claude, time: "41m", full_date: "Today, 14:19 UTC", files: 4, added: 286, removed: 22,
    });
    ct.sub_commits.push(TrailCommit {
        id: "53f1b8a0", prefix_en: "Embed fonts in invoice exports", prefix_zh: "在发票导出文件中内嵌字体",
        author: tomas, has_co_author: true, co_author: claude, time: "43m", full_date: "Today, 14:17 UTC", files: 2, added: 94, removed: 8,
    });
    ct.sub_commits.push(TrailCommit {
        id: "8c4e12d9", prefix_en: "Add the PDF route in ", prefix_zh: "在 ", ref1: "routes.ts", ref1_is_file: true, mid_en: "", mid_zh: " 中新增 PDF 导出路由",
        author: claude, time: "46m", full_date: "Today, 14:14 UTC", files: 3, added: 68, removed: 5,
    });
    ct.sub_commits.push(TrailCommit {
        id: "7a11e02c", prefix_en: "Sync EU VAT rate table", prefix_zh: "同步欧盟增值税税率表",
        author: claude, time: "51m", full_date: "Today, 14:09 UTC", kind: CommitKind.Feat, files: 2, added: 112, removed: 19,
    });
    ct.sub_commits.push(TrailCommit {
        id: "19c4b08e", prefix_en: "Add VAT regression tests", prefix_zh: "新增增值税计算回归测试",
        author: yuki, time: "55m", full_date: "Today, 14:05 UTC", kind: CommitKind.Test, files: 1, added: 64, removed: 0,
    });
}

fn kind_label(ui: kui_ui::Ui&, k: CommitKind) -> const u8[:] {
    match k {
        Feat => kui::tr(ui, "Feature", "功能"),
        Fix => kui::tr(ui, "Fix", "修复"),
        Refactor => kui::tr(ui, "Refactor", "重构"),
        Test => kui::tr(ui, "Tests", "测试"),
        Perf => kui::tr(ui, "Perf", "性能"),
        Docs => kui::tr(ui, "Docs", "文档"),
        Chore => kui::tr(ui, "Chore", "杂项"),
        Release => kui::tr(ui, "Release", "发布"),
        Merge => kui::tr(ui, "Merge", "合并"),
        None => "",
    }
}

fn kind_color(k: CommitKind, dark: bool) -> kgpui::Hsla {
    match k {
        Feat => if dark { kui_ui::rgb(0x3ccb7f) } else { kui_ui::rgb(0x12a150) },
        Fix => if dark { kui_ui::rgb(0xffa04d) } else { kui_ui::rgb(0xe8730c) },
        Refactor => if dark { kui_ui::rgb(0xa78bfa) } else { kui_ui::rgb(0x7c4dff) },
        Test => if dark { kui_ui::rgb(0xe3b341) } else { kui_ui::rgb(0xb8860b) },
        Perf => if dark { kui_ui::rgb(0x2dd4bf) } else { kui_ui::rgb(0x0e9f8e) },
        Docs => if dark { kui_ui::rgb(0x5aa9ff) } else { kui_ui::rgb(0x0a84ff) },
        Release => if dark { kui_ui::rgb(0xf472b6) } else { kui_ui::rgb(0xe0388f) },
        Merge => if dark { kui_ui::rgb(0x9b9bff) } else { kui_ui::rgb(0x5b5bd6) },
        _ => if dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.58) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.52) },
    }
}

fn render_ref_chip(ui: kui_ui::Ui&, name: const u8[:], is_file: bool, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_none()
        .h(18.0)
        .pl(4.0)
        .pr(5.0)
        .rounded(5.0)
        .bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(3.0)
        .child(kui_ui::svg_el(ui, if is_file { REF_FILE_SVG } else { REF_BRANCH_SVG }, 10.5, 24.0, p.faint))
        .child(kui_ui::text_el(ui, name).text_size(10.5).text_color(p.text).whitespace_nowrap())
}

fn render_commit_msg(ui: kui_ui::Ui&, cmt: const TrailCommit&, txt_c: kgpui::Hsla, fs: f32, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(3.0);
    let pre = kui::tr(ui, cmt.prefix_en, cmt.prefix_zh);
    if pre.len > 0 {
        row = row.child(kui_ui::text_el(ui, pre).text_size(fs).text_color(txt_c).whitespace_nowrap());
    }
    if cmt.ref1.len > 0 {
        row = row.child(render_ref_chip(ui, cmt.ref1, cmt.ref1_is_file, p));
    }
    let mid = kui::tr(ui, cmt.mid_en, cmt.mid_zh);
    if mid.len > 0 {
        row = row.child(kui_ui::text_el(ui, mid).text_size(fs).text_color(txt_c).whitespace_nowrap());
    }
    if cmt.ref2.len > 0 {
        row = row.child(render_ref_chip(ui, cmt.ref2, cmt.ref2_is_file, p));
    }
    row
}

fn draw_pending_head_spinner(ui: kui_ui::Ui&, accent: kgpui::Hsla, wash: kgpui::Hsla, now: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx: f32 = 8.0;
    let cy: f32 = 8.0;
    let r: f32 = 6.2;

    var track = kui_ui::PathBuilder { .. };
    track.add_circle(cx, cy, r, 20);
    track.stroke_into(dl, 1.5, wash, true);

    let spin = now * 6.4;
    var arc = kui_ui::PathBuilder { .. };
    var k: i64 = 0;
    while k <= 12 {
        let kf: f32 = k;
        let a = spin + (kf / 12.0) * 2.1;
        let px = cx + cos(a) * r;
        let py = cy + sin(a) * r;
        if k == 0 { arc.move_to(kui_ui::point(px, py)); } else { arc.line_to(kui_ui::point(px, py)); }
        k = k + 1;
    }
    arc.stroke_into(dl, 1.7, accent, false);

    // Arrival bloom ring synced to loop
    let phase = now * 0.42 - floor(now * 0.42);
    if phase >= 0.55 && phase <= 0.92 {
        let rt = (phase - 0.55) / 0.37;
        var ring = kui_ui::PathBuilder { .. };
        ring.add_circle(cx, cy, r + 2.6 * rt, 18);
        ring.stroke_into(dl, 1.2, accent.with_alpha((1.0 - rt) * 0.55), true);
    }
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn draw_merge_s_curve(ui: kui_ui::Ui&, n_subs: i64, accent: kgpui::Hsla) -> kui_ui::El {
    let row_h: f32 = 26.0;
    let nf: f32 = n_subs;
    let h = nf * row_h + 10.0;
    let w: f32 = 34.0;
    let x_main: f32 = 9.0;
    let x_sub: f32 = 23.0;

    var dl = kui_ui::DrawList { .. };
    // Continuous main trunk behind merge branch
    var trunk = kui_ui::PathBuilder { .. };
    trunk.move_to(kui_ui::point(x_main, 0.0));
    trunk.line_to(kui_ui::point(x_main, h));
    trunk.stroke_into(dl, 1.5, accent.with_alpha(0.35), false);

    // S-curve branching out to x_sub and merging back to x_main
    var wire = kui_ui::PathBuilder { .. };
    wire.move_to(kui_ui::point(x_main, 0.0));
    wire.cubic_to(kui_ui::point(x_main, 10.0), kui_ui::point(x_sub, 3.0), kui_ui::point(x_sub, 13.0));
    wire.line_to(kui_ui::point(x_sub, h - 13.0));
    wire.cubic_to(kui_ui::point(x_sub, h - 3.0), kui_ui::point(x_main, h - 10.0), kui_ui::point(x_main, h));
    wire.stroke_into(dl, 1.6, accent, false);

    var i: i64 = 0;
    while i < n_subs {
        let fi: f32 = i;
        let cy = (fi + 0.5) * row_h + 5.0;
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(x_sub, cy, 2.8, 12);
        dot.fill_into(dl, accent);
        i = i + 1;
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_author_inline(ui: kui_ui::Ui&, au: const CommitAuthor&, p: kui::ProPalette) -> kui_ui::El {
    let av = if au.agent {
        kui::pro_agent_avatar(ui, "claude", 17.0)
    } else {
        kui::pro_person_avatar(ui, au.name, 17.0, false, kui::ProPresence.Hidden)
    };
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(av)
        .child(kui_ui::text_el(ui, au.name).text_size(11.5).text_color(p.text).whitespace_nowrap())
}

fn render(ui: kui_ui::Ui&, ct: CommitTrail&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State bitfield:
    // bits 0..1: branch_idx (0=main, 1=invoice-pdf, 2=tax-rates)
    // bit 2: branch_menu_open
    // bits 3..4: merge_open_mask (bit3=merge0 default 1, bit4=merge1 default 0)
    // bits 5..8: open_commit_slot (0=none, 1..5=top commit, 6..10=sub commit)
    // bit 9: copied_flag
    let sid = kui_ui::eid_hash(str(ct.id, "_state"));
    var branch_idx: i64 = 0;
    var menu_open: bool = false;
    var merge_mask: i64 = 1;
    var open_slot: i64 = 0;
    var copied: bool = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 1 << 3; // merge0 unfolded by default
        }
        let v = r.int_val;
        branch_idx = v & 3;
        menu_open = ((v >> 2) & 1) != 0;
        merge_mask = (v >> 3) & 3;
        open_slot = (v >> 5) & 15;
        copied = ((v >> 9) & 1) != 0;
    }

    populate_branch_commits(ct, branch_idx);

    let eid_br_btn = kui_ui::eid_hash(str(ct.id, "_br_btn"));
    let eid_br_0 = kui_ui::eid_hash(str(ct.id, "_br_0"));
    let eid_br_1 = kui_ui::eid_hash(str(ct.id, "_br_1"));
    let eid_br_2 = kui_ui::eid_hash(str(ct.id, "_br_2"));
    let eid_copy = kui_ui::eid_hash(str(ct.id, "_copy_hash"));

    var dirty = false;
    if ui.was_clicked(eid_br_btn) { menu_open = !menu_open; dirty = true; }
    if ui.was_clicked(eid_br_0) { branch_idx = 0; menu_open = false; open_slot = 0; copied = false; dirty = true; }
    if ui.was_clicked(eid_br_1) { branch_idx = 1; menu_open = false; open_slot = 0; copied = false; dirty = true; }
    if ui.was_clicked(eid_br_2) { branch_idx = 2; menu_open = false; open_slot = 0; copied = false; dirty = true; }
    if ui.was_clicked(eid_copy) { copied = true; dirty = true; }

    var ci_c: i64 = 0;
    while ci_c < ct.commits.len {
        let reid = kui_ui::eid_hash(str(ct.id, "_row_", ci_c));
        if ui.was_clicked(reid) && !ct.commits[ci_c].pending {
            if ct.commits[ci_c].is_merge {
                let mbit = if ci_c == 2 { 1 } else { 2 };
                merge_mask = merge_mask ^ mbit;
            } else {
                let slot = ci_c + 1;
                open_slot = if open_slot == slot { 0 } else { slot };
                copied = false;
            }
            dirty = true;
        }
        ci_c = ci_c + 1;
    }
    var sci_c: i64 = 0;
    while sci_c < ct.sub_commits.len {
        let sreid = kui_ui::eid_hash(str(ct.id, "_sub_", sci_c));
        if ui.was_clicked(sreid) {
            let slot = 6 + sci_c;
            open_slot = if open_slot == slot { 0 } else { slot };
            copied = false;
            dirty = true;
        }
        sci_c = sci_c + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (branch_idx & 3)
            | ((if menu_open { 1 } else { 0 }) << 2)
            | ((merge_mask & 3) << 3)
            | ((open_slot & 15) << 5)
            | ((if copied { 1 } else { 0 }) << 9);
        populate_branch_commits(ct, branch_idx);
    }

    let accent = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let wash = accent.with_alpha(if p.dark { 0.18 } else { 0.12 });
    let pulse = 0.5 + 0.5 * sin(now * 3.8);

    // Count landed commits
    var landed_n: i64 = 0;
    var li: i64 = 0;
    while li < ct.commits.len {
        if !ct.commits[li].pending {
            landed_n = landed_n + 1 + ct.commits[li].sub_count;
        }
        li = li + 1;
    }

    let active_branch: const u8[:] = match branch_idx {
        1 => "invoice-pdf",
        2 => "tax-rates",
        _ => "main",
    };
    var cnt_buf: u8[..32] = [];
    if is_zh { cnt_buf.append(str(landed_n, " 次提交")); } else { cnt_buf.append(str(landed_n, " commits")); }

    // Header with branch switcher & landed count
    let header = kui_ui::div(ui)
        .w_full()
        .h(38.0)
        .px_pad(10.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_br_btn)
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(if menu_open { p.chip } else if ui.is_hovered(eid_br_btn) { p.hover } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, REF_BRANCH_SVG, 12.0, 24.0, accent))
                .child(kui_ui::text_el(ui, active_branch).text_size(12.5).font_semibold().text_color(p.strong).whitespace_nowrap())
                .child(kui::pro_icon(ui, if menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.faint))
        )
        .child(kui_ui::text_el(ui, cnt_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap());

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(476.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(header);

    // Branch switcher dropdown bar when open
    if menu_open {
        let br_bar = kui_ui::div(ui)
            .w_full()
            .px_pad(10.0)
            .py_pad(7.0)
            .border_b_1()
            .border_color(p.line)
            .bg(p.subtle)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui).id_u64(eid_br_0).flex_1().h(26.0).px_pad(8.0).rounded(6.0)
                    .bg(if branch_idx == 0 { p.card } else { kgpui::transparent_black() })
                    .border_1().border_color(if branch_idx == 0 { p.line_strong } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center().gap(4.0).cursor_pointer()
                    .child(kui_ui::text_el(ui, "main").text_size(11.5).font_medium().text_color(if branch_idx == 0 { accent } else { p.ink }).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(eid_br_1).flex_1().h(26.0).px_pad(8.0).rounded(6.0)
                    .bg(if branch_idx == 1 { p.card } else { kgpui::transparent_black() })
                    .border_1().border_color(if branch_idx == 1 { p.line_strong } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center().gap(4.0).cursor_pointer()
                    .child(kui_ui::text_el(ui, "invoice-pdf").text_size(11.5).font_medium().text_color(if branch_idx == 1 { accent } else { p.ink }).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(eid_br_2).flex_1().h(26.0).px_pad(8.0).rounded(6.0)
                    .bg(if branch_idx == 2 { p.card } else { kgpui::transparent_black() })
                    .border_1().border_color(if branch_idx == 2 { p.line_strong } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center().gap(4.0).cursor_pointer()
                    .child(kui_ui::text_el(ui, "tax-rates").text_size(11.5).font_medium().text_color(if branch_idx == 2 { accent } else { p.ink }).whitespace_nowrap())
            );
        card = card.child(br_bar);
    }

    // Commits list
    var list = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(8.0).flex_col().gap(0.0);
    var idx: i64 = 0;
    while idx < ct.commits.len {
        let cmt .= ct.commits[idx];
        let reid = kui_ui::eid_hash(str(ct.id, "_row_", idx));
        let is_last = idx == ct.commits.len - 1;
        let is_open = !cmt.is_merge && open_slot == idx + 1;
        let mbit = if idx == 2 { 1 } else { 2 };
        let merge_open = cmt.is_merge && ((merge_mask & mbit) != 0);

        let marker = if cmt.pending {
            draw_pending_head_spinner(ui, accent, wash, now)
        } else {
            kui_ui::div(ui)
                .flex_none()
                .size(16.0)
                .rounded(999.0)
                .bg(wash)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, accent))
        };

        var right_box = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
        if cmt.kind != CommitKind.None {
            let kc = kind_color(cmt.kind, p.dark);
            right_box = right_box.child(
                kui_ui::div(ui).flex_none().h(19.0).px_pad(6.5).rounded(5.5).bg(kc.with_alpha(0.13)).flex_row().items_center()
                    .child(kui_ui::text_el(ui, kind_label(ui, cmt.kind)).text_size(10.5).font_medium().text_color(kc).whitespace_nowrap())
            );
        }
        if cmt.pending {
            right_box = right_box.child(
                kui_ui::text_el(ui, kui::tr(ui, "Committing", "正在提交"))
                    .text_size(11.0)
                    .font_medium()
                    .text_color(kui::pro_mix_color(accent, p.muted, 0.35 * pulse))
                    .whitespace_nowrap()
            );
        } else {
            if cmt.is_merge {
                right_box = right_box.child(kui::pro_icon(ui, if merge_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 11.0, p.faint));
            }
            right_box = right_box.child(kui_ui::text_el(ui, cmt.time).text_size(11.0).text_color(p.faint).whitespace_nowrap());
        }

        let row = kui_ui::div(ui)
            .id_u64(reid)
            .w_full()
            .h(32.0)
            .px_pad(4.0)
            .rounded(6.0)
            .bg(if is_open || ui.is_hovered(reid) { p.hover } else { kgpui::transparent_black() })
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .child(marker)
            .child(render_commit_msg(ui, cmt, if cmt.pending || is_open { p.strong } else { p.ink }, 12.0, p))
            .child(right_box);
        list = list.child(row);

        // Expandable detail drawer for regular landed commits
        if is_open {
            var meta1 = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0).child(render_author_inline(ui, cmt.author, p));
            if cmt.has_co_author {
                meta1 = meta1
                    .child(kui_ui::text_el(ui, kui::tr(ui, "with", "协同")).text_size(11.0).text_color(p.faint))
                    .child(render_author_inline(ui, cmt.co_author, p));
            }
            meta1 = meta1.child(kui_ui::text_el(ui, str("· ", cmt.full_date)).text_size(11.0).text_color(p.muted));

            var stats_buf: u8[..32] = [];
            if is_zh { stats_buf.append(str("· ", cmt.files, " 个文件")); } else { stats_buf.append(str("· ", cmt.files, " files")); }
            var add_buf: u8[..16] = [];
            add_buf.append(str("+", cmt.added));
            var rem_buf: u8[..16] = [];
            rem_buf.append(str("−", cmt.removed));

            var det = kui_ui::div(ui)
                .w_full()
                .pl(28.0)
                .pr(8.0)
                .py_pad(6.0)
                .flex_col()
                .gap(4.0)
                .child(meta1)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, cmt.id).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui).id_u64(eid_copy).size(20.0).rounded(5.0).bg(p.chip).flex_row().items_center().justify_center().cursor_pointer()
                                .child(kui::pro_icon(ui, if copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 10.5, if copied { p.green } else { p.muted }))
                        )
                        .child(kui_ui::text_el(ui, stats_buf).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, add_buf).text_size(11.0).font_medium().text_color(p.green).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, rem_buf).text_size(11.0).font_medium().text_color(p.red).whitespace_nowrap())
                );
            if cmt.body.len > 0 {
                det = det.child(kui_ui::text_el(ui, cmt.body).text_size(11.5).text_color(p.muted));
            }
            list = list.child(det);
        }

        // Foldable S-curve merge sub-commits
        if merge_open && cmt.sub_count > 0 {
            var sub_col = kui_ui::div(ui).flex_1().min_w(0.0).py_pad(4.0).flex_col();
            var si: i64 = 0;
            while si < cmt.sub_count {
                let sidx = cmt.sub_start + si;
                let sc .= ct.sub_commits[sidx];
                let sreid = kui_ui::eid_hash(str(ct.id, "_sub_", sidx));
                let sopen = open_slot == 6 + sidx;
                sub_col = sub_col.child(
                    kui_ui::div(ui)
                        .id_u64(sreid)
                        .w_full()
                        .h(26.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .bg(if sopen || ui.is_hovered(sreid) { p.hover } else { kgpui::transparent_black() })
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(render_commit_msg(ui, sc, if sopen { p.strong } else { p.muted }, 11.5, p))
                        .child(kui_ui::text_el(ui, sc.time).text_size(10.5).text_color(p.faint).whitespace_nowrap())
                );
                si = si + 1;
            }
            list = list.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(3.0)
                    .flex_row()
                    .items_start()
                    .gap(2.0)
                    .child(draw_merge_s_curve(ui, cmt.sub_count, accent))
                    .child(sub_col)
            );
        } else if !is_last {
            // Vertical rail segment connecting consecutive commits
            let rail_c = if cmt.pending { p.line_strong } else { accent };
            list = list.child(
                kui_ui::div(ui).w_full().pl(11.0).child(kui_ui::div(ui).w(1.5).h(8.0).bg(rail_c))
            );
        }

        idx = idx + 1;
    }

    // Fading continuation tail below oldest commit (`has_more = true`)
    if ct.has_more {
        list = list.child(
            kui_ui::div(ui).w_full().pl(11.0).flex_col().gap(1.0)
                .child(kui_ui::div(ui).w(1.5).h(5.0).bg(accent.with_alpha(0.65)))
                .child(kui_ui::div(ui).w(1.5).h(5.0).bg(accent.with_alpha(0.32)))
                .child(kui_ui::div(ui).w(1.5).h(4.0).bg(accent.with_alpha(0.12)))
        );
    }

    card = card.child(list);
    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var ct = CommitTrail { .. };
    populate_branch_commits(ct, 0);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, ct))
}
