// RepoMap — Codebase treemap with live coding agents hopping across files,
// bottom-up diff fills, sweeping write sheen, dashed read outlines, blinking orange conflict alerts,
// agent isolation pills, and file hover/click inspector.
// Source-level 1:1 port of KUI registry/src/components/repo_map.rs.

namespace kui_repo_map;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let MAP_W: f32 = 740.0;
let MAP_H: f32 = 340.0;
let FOLDER_GAP: f32 = 4.0;
let TILE_GAP: f32 = 3.0;
let FOLDER_HEAD_H: f32 = 20.0;
let TAU: f32 = 6.28318530718;

enum RepoAction {
    Edit,
    Read,
}

struct RepoFile {
    path: const u8[:],
    base: const u8[:],
    folder_idx: i64,
    lines: i64,
    edit_agent: i64, // -1 none, 0..3 agent idx
    added: i64,
    removed: i64,
}

struct RepoAgent {
    id: const u8[:],
    brand_seed: const u8[:],
    name: const u8[:],
    name_zh: const u8[:],
    color_idx: i64,
    file_idx: i64,
    action: RepoAction,
    task: const u8[:],
    task_zh: const u8[:],
}

struct RectF {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

fn folder_name(fi: i64) -> const u8[:] {
    if fi == 0 { return "src/app"; }
    if fi == 1 { return "src/components"; }
    if fi == 2 { return "src/lib"; }
    if fi == 3 { return "tests"; }
    if fi == 4 { return "docs"; }
    "/"
}

fn default_files() -> RepoFile[..23] {
    var f: RepoFile[..23] = [];
    // 0: src/app (0..5)
    f.push(RepoFile { path: "src/app/layout.tsx", base: "layout.tsx", folder_idx: 0, lines: 140, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/app/page.tsx", base: "page.tsx", folder_idx: 0, lines: 220, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/app/login/page.tsx", base: "page.tsx", folder_idx: 0, lines: 180, edit_agent: 1, added: 19, removed: 7 });
    f.push(RepoFile { path: "src/app/settings/page.tsx", base: "page.tsx", folder_idx: 0, lines: 260, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/app/api/auth/route.ts", base: "route.ts", folder_idx: 0, lines: 120, edit_agent: -1, added: 0, removed: 0 });
    // 1: src/components (5..11)
    f.push(RepoFile { path: "src/components/LoginForm.tsx", base: "LoginForm.tsx", folder_idx: 1, lines: 210, edit_agent: 1, added: 36, removed: 14 });
    f.push(RepoFile { path: "src/components/Header.tsx", base: "Header.tsx", folder_idx: 1, lines: 150, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/components/Sidebar.tsx", base: "Sidebar.tsx", folder_idx: 1, lines: 190, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/components/Button.tsx", base: "Button.tsx", folder_idx: 1, lines: 90, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/components/Dialog.tsx", base: "Dialog.tsx", folder_idx: 1, lines: 170, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/components/Toast.tsx", base: "Toast.tsx", folder_idx: 1, lines: 80, edit_agent: 1, added: 12, removed: 0 });
    // 2: src/lib (11..16)
    f.push(RepoFile { path: "src/lib/auth.ts", base: "auth.ts", folder_idx: 2, lines: 320, edit_agent: 0, added: 64, removed: 12 });
    f.push(RepoFile { path: "src/lib/session.ts", base: "session.ts", folder_idx: 2, lines: 240, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/lib/api.ts", base: "api.ts", folder_idx: 2, lines: 280, edit_agent: 0, added: 28, removed: 6 });
    f.push(RepoFile { path: "src/lib/db.ts", base: "db.ts", folder_idx: 2, lines: 160, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "src/lib/utils.ts", base: "utils.ts", folder_idx: 2, lines: 110, edit_agent: -1, added: 0, removed: 0 });
    // 3: tests (16..19)
    f.push(RepoFile { path: "tests/auth.test.ts", base: "auth.test.ts", folder_idx: 3, lines: 230, edit_agent: 2, added: 58, removed: 3 });
    f.push(RepoFile { path: "tests/session.test.ts", base: "session.test.ts", folder_idx: 3, lines: 150, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "tests/login.spec.ts", base: "login.spec.ts", folder_idx: 3, lines: 170, edit_agent: -1, added: 0, removed: 0 });
    // 4: docs (19..21)
    f.push(RepoFile { path: "docs/auth.md", base: "auth.md", folder_idx: 4, lines: 130, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "docs/setup.md", base: "setup.md", folder_idx: 4, lines: 90, edit_agent: -1, added: 0, removed: 0 });
    // 5: / (21..23)
    f.push(RepoFile { path: "package.json", base: "package.json", folder_idx: 5, lines: 70, edit_agent: -1, added: 0, removed: 0 });
    f.push(RepoFile { path: "README.md", base: "README.md", folder_idx: 5, lines: 110, edit_agent: -1, added: 0, removed: 0 });
    f
}

fn default_agents(tick: i64) -> RepoAgent[..4] {
    let t = tick % 4;
    // Upstream hop routes across files
    let f0: i64 = if t == 0 { 12 } else if t == 1 { 14 } else if t == 2 { 4 } else { 15 };
    let a0 = if t == 3 { RepoAction.Read } else { RepoAction.Edit };

    let f1: i64 = if t == 0 { 12 } else if t == 1 { 6 } else if t == 2 { 9 } else { 3 };
    let a1 = RepoAction.Edit;

    let f2: i64 = if t == 0 { 17 } else if t == 1 { 19 } else if t == 2 { 18 } else { 14 };
    let a2 = if t == 1 { RepoAction.Read } else { RepoAction.Edit };

    let f3: i64 = if t == 0 { 19 } else if t == 1 { 20 } else if t == 2 { 12 } else { 19 };
    let a3 = RepoAction.Read;

    var list: RepoAgent[..4] = [];
    list.push(RepoAgent {
        id: "auth", brand_seed: "claude", name: "Auth agent", name_zh: "鉴权智能体",
        color_idx: 0, file_idx: f0, action: a0,
        task: "Adding refresh token rotation", task_zh: "实现刷新令牌轮换机制",
    });
    list.push(RepoAgent {
        id: "ui", brand_seed: "gpt", name: "UI agent", name_zh: "界面智能体",
        color_idx: 1, file_idx: f1, action: a1,
        task: "Reading session expiry hook", task_zh: "接入会话过期提醒钩子",
    });
    list.push(RepoAgent {
        id: "test", brand_seed: "gemini", name: "Test agent", name_zh: "测试智能体",
        color_idx: 2, file_idx: f2, action: a2,
        task: "Writing session renewal assertions", task_zh: "编写会话续期集成断言",
    });
    list.push(RepoAgent {
        id: "docs", brand_seed: "deepseek", name: "Docs agent", name_zh: "文档智能体",
        color_idx: 4, file_idx: f3, action: a3,
        task: "Checking OAuth token spec", task_zh: "核对 OAuth 令牌规范文档",
    });
    list
}

fn agent_accent(slot: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = slot % 5;
    if m == 0 { return p.purple; }
    if m == 1 { return p.cyan; }
    if m == 2 { return p.green; }
    if m == 3 { return p.pink; }
    p.teal
}

recursive fn split_treemap_range(weights: const f32[:], start: i64, end: i64, rect: RectF, gap: f32, out: RectF[:]) {
    let n = end - start;
    if n <= 0 { return; }
    if n == 1 || rect.w <= 2.0 || rect.h <= 2.0 {
        for i in start..end { out[i] = rect; }
        return;
    }
    var total: f32 = 0.0;
    for i in start..end {
        let w = if weights[i] > 1.0 { weights[i] } else { 1.0 };
        total += w;
    }
    let half = total * 0.5;
    var acc: f32 = 0.0;
    var split = start + 1;
    var best_diff: f32 = 99999999.0;
    for i in start..end - 1 {
        let w = if weights[i] > 1.0 { weights[i] } else { 1.0 };
        acc += w;
        var diff = acc - half;
        if diff < 0.0 { diff = -diff; }
        if diff < best_diff {
            best_diff = diff;
            split = i + 1;
        }
    }
    var left_sum: f32 = 0.0;
    for i in start..split {
        let w = if weights[i] > 1.0 { weights[i] } else { 1.0 };
        left_sum += w;
    }
    let denom = if total > 1.0 { total } else { 1.0 };
    var ratio = left_sum / denom;
    if ratio < 0.14 { ratio = 0.14; }
    if ratio > 0.86 { ratio = 0.86; }

    var usable_w = rect.w - gap;
    if usable_w < 2.0 { usable_w = 2.0; }
    let w_a_cand = usable_w * ratio;
    let w_b_cand = usable_w * (1.0 - ratio);
    let min_child_w = if w_a_cand < w_b_cand { w_a_cand } else { w_b_cand };
    let split_horiz = rect.w >= rect.h * 1.08 && !(min_child_w < 84.0 && rect.h >= 72.0);

    var r_a = rect;
    var r_b = rect;
    if split_horiz {
        let wa = usable_w * ratio;
        var wb = usable_w - wa;
        if wb < 1.0 { wb = 1.0; }
        r_a = RectF { x: rect.x, y: rect.y, w: wa, h: rect.h };
        r_b = RectF { x: rect.x + wa + gap, y: rect.y, w: wb, h: rect.h };
    } else {
        var usable_h = rect.h - gap;
        if usable_h < 2.0 { usable_h = 2.0; }
        let ha = usable_h * ratio;
        var hb = usable_h - ha;
        if hb < 1.0 { hb = 1.0; }
        r_a = RectF { x: rect.x, y: rect.y, w: rect.w, h: ha };
        r_b = RectF { x: rect.x, y: rect.y + ha + gap, w: rect.w, h: hb };
    }
    split_treemap_range(weights, start, split, r_a, gap, out);
    split_treemap_range(weights, split, end, r_b, gap, out);
}

fn draw_dashed_perimeter(dl: kui_ui::DrawList&, r: RectF, col: kgpui::Hsla) {
    let x0 = r.x + 1.0;
    let y0 = r.y + 1.0;
    let x1 = r.x + r.w - 1.0;
    let y1 = r.y + r.h - 1.0;
    var x = x0;
    while x < x1 {
        let ex = if x + 4.0 < x1 { x + 4.0 } else { x1 };
        var ts = kui_ui::PathBuilder { .. };
        ts.move_to(kui_ui::point(x, y0));
        ts.line_to(kui_ui::point(ex, y0));
        ts.stroke_into(dl, 1.2, col, false);

        var bs = kui_ui::PathBuilder { .. };
        bs.move_to(kui_ui::point(x, y1));
        bs.line_to(kui_ui::point(ex, y1));
        bs.stroke_into(dl, 1.2, col, false);
        x += 7.5;
    }
    var y = y0;
    while y < y1 {
        let ey = if y + 4.0 < y1 { y + 4.0 } else { y1 };
        var ls = kui_ui::PathBuilder { .. };
        ls.move_to(kui_ui::point(x0, y));
        ls.line_to(kui_ui::point(x0, ey));
        ls.stroke_into(dl, 1.2, col, false);

        var rs = kui_ui::PathBuilder { .. };
        rs.move_to(kui_ui::point(x1, y));
        rs.line_to(kui_ui::point(x1, ey));
        rs.stroke_into(dl, 1.2, col, false);
        y += 7.5;
    }
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    v
}

fn render_repo_map(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();

    // State layout:
    // st.int_val = hop_tick
    // st.float_val as i64 = isolated_agent (-1 = all, 0..3)
    // st.float_val2 as i64 = focused_file (-1 = none, 0..22)
    // st.clock.start_secs = hop_time
    var hop_tick: i64 = 0;
    var iso_agent: i64 = -1;
    var focused_file: i64 = -1;
    var hop_time: f64 = now_t;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.float_val = -1.0;
            st.float_val2 = -1.0;
            st.clock.start_secs = now_t;
        }
        hop_tick = st.int_val;
        iso_agent = st.float_val as i64;
        focused_file = st.float_val2 as i64;
        hop_time = st.clock.start_secs;
    }

    let step_eid = kui_ui::eid_child(base_eid, "hop-step");
    if ui.was_clicked(step_eid) {
        hop_tick += 1;
        hop_time = now_t;
    }
    for ai in 0..4 {
        let peid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ag-pill"), ai);
        if ui.was_clicked(peid) {
            iso_agent = if iso_agent == ai { -1 } else { ai };
        }
    }
    for fi in 0..23 {
        let teid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "tile"), fi);
        if ui.was_clicked(teid) {
            focused_file = if focused_file == fi { -1 } else { fi };
        }
    }

    if !rm { ui.request_animation_frame(); }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = hop_tick;
        st.float_val = iso_agent;
        st.float_val2 = focused_file;
        st.clock.start_secs = hop_time;
    }

    var files = default_files();
    let agents = default_agents(hop_tick);

    // Record simulated edits on files left behind after hopping
    if hop_tick >= 1 {
        files[12].edit_agent = 0;
        files[12].added = 24;
        files[12].removed = 5;
        files[17].edit_agent = 2;
        files[17].added = 18;
        files[17].removed = 2;
    }
    if hop_tick >= 2 {
        files[6].edit_agent = 1;
        files[6].added = 14;
        files[6].removed = 4;
        files[14].edit_agent = 0;
        files[14].added = 22;
        files[14].removed = 6;
    }

    // Count conflicts & changed files
    var conflict_n: i64 = 0;
    var changed_n: i64 = 0;
    for fi in 0..23 {
        var eds: i64 = 0;
        for ai in 0..4 {
            if agents[ai].file_idx == fi && agents[ai].action == RepoAction.Edit { eds += 1; }
        }
        if eds >= 2 { conflict_n += 1; }
        if files[fi].edit_agent >= 0 || eds > 0 { changed_n += 1; }
    }

    // Compute Treemap layout for 6 folders & 23 files
    let f_starts: i64[6] = [0, 5, 11, 16, 19, 21];
    let f_ends: i64[6] = [5, 11, 16, 19, 21, 23];
    var f_weights: f32[6] = [0.0; 6];
    for g in 0..6 {
        var sum: f32 = 0.0;
        for fi in f_starts[g]..f_ends[g] { sum += files[fi].lines; }
        f_weights[g] = sum;
    }
    var folder_rects: RectF[6] = [RectF { x: 0.0, y: 0.0, w: 0.0, h: 0.0 }; 6];
    let outer = RectF { x: 4.0, y: 4.0, w: MAP_W - 8.0, h: MAP_H - 8.0 };
    split_treemap_range(f_weights, 0, 6, outer, FOLDER_GAP, folder_rects);

    var tile_weights: f32[23] = [0.0; 23];
    for fi in 0..23 { tile_weights[fi] = files[fi].lines; }
    var tile_rects: RectF[23] = [RectF { x: 0.0, y: 0.0, w: 0.0, h: 0.0 }; 23];
    for g in 0..6 {
        let fr = folder_rects[g];
        let inner = RectF {
            x: fr.x + 3.5,
            y: fr.y + FOLDER_HEAD_H,
            w: if fr.w - 7.0 > 8.0 { fr.w - 7.0 } else { 8.0 },
            h: if fr.h - FOLDER_HEAD_H - 3.5 > 8.0 { fr.h - FOLDER_HEAD_H - 3.5 } else { 8.0 },
        };
        split_treemap_range(tile_weights, f_starts[g], f_ends[g], inner, TILE_GAP, tile_rects);
    }

    let panel_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.panel };
    let panel_border = if p.dark { kui_ui::rgba(0xffffff17) } else { kui_ui::rgba(0x00000010) };
    let pill_card_bg = if p.dark { kui_ui::rgb(0x232327) } else { p.card };
    let folder_bg = if p.dark { kui_ui::rgba(0xffffff07) } else { kui_ui::rgba(0x00000006) };
    let file_base_bg = if p.dark { kui_ui::rgba(0xffffff0d) } else { kui_ui::rgba(0x00000009) };
    let file_base_edge = if p.dark { kui_ui::rgba(0xffffff14) } else { kui_ui::rgba(0x00000011) };
    let add_c = if p.dark { kui_ui::rgb(0x6fd398) } else { kui_ui::rgb(0x0b7d3e) };
    let del_c = if p.dark { kui_ui::rgb(0xff8a7a) } else { kui_ui::rgb(0xc4320a) };

    // Top row 1: Repo title + branch + conflict badge + changed count
    var right_meta = kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0);
    if conflict_n > 0 {
        var c_lbl: u8[..24] = [];
        c_lbl.append(str(conflict_n));
        if ui.chinese {
            c_lbl.append(" 处冲突");
        } else if conflict_n == 1 {
            c_lbl.append(" conflict");
        } else {
            c_lbl.append(" conflicts");
        }
        right_meta = right_meta.child(
            kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(6.0).bg(p.amber_soft).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, c_lbl).text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        );
    }
    var chg_lbl: u8[..40] = [];
    chg_lbl.append(str(changed_n));
    chg_lbl.append(kui::tr(ui, " of 23 files changed", " / 23 个文件已变更"));
    right_meta = right_meta.child(kui_ui::text_el(ui, chg_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    let row_top = kui_ui::div(ui)
        .w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 15.0, p.blue))
                .child(kui_ui::text_el(ui, "acme/web").text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).flex_none()
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 11.5, p.muted))
                        .child(kui_ui::text_el(ui, "feat/token-refresh").text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                )
        )
        .child(right_meta);

    // Top row 2: Agent toggle pills + Step agents button
    var pills_row = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0);
    for ai in 0..4 {
        let ag = agents[ai];
        let ac = agent_accent(ag.color_idx, p);
        var touched: i64 = 0;
        for fi in 0..23 {
            if files[fi].edit_agent == ai || ag.file_idx == fi { touched += 1; }
        }
        let pressed = iso_agent == ai;
        let dimmed = iso_agent >= 0 && !pressed;
        let peid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ag-pill"), ai);

        let pill = kui_ui::div(ui)
            .id_u64(peid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(27.0).pl(6.0).pr(7.0).rounded(7.5)
            .bg(if pressed { kui::pro_mix_color(pill_card_bg, ac, if p.dark { 0.18 } else { 0.10 }) } else { pill_card_bg })
            .border_1().border_color(if pressed { ac.opacity(0.55) } else { panel_border })
            .opacity(if dimmed { 0.50 } else { 1.0 })
            .cursor_pointer().flex_none()
            .flex_row().items_center().gap(6.0)
            .child(kui::pro_agent_avatar(ui, ag.brand_seed, 16.0))
            .child(kui_ui::text_el(ui, kui::tr(ui, ag.name, ag.name_zh)).text_size(12.0).font_medium().text_color(if pressed || iso_agent < 0 { p.ink } else { p.text }).whitespace_nowrap())
            .child(
                kui_ui::div(ui).min_w(18.0).h(17.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, str(touched)).text_size(11.0).font_medium().text_color(p.text))
            );
        pills_row = pills_row.child(pill);
    }

    let step_btn = kui_ui::div(ui)
        .id_u64(step_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(27.0).px_pad(10.0).rounded(7.0)
        .bg(p.card).hover_bg(p.chip_hover)
        .border_1().border_color(p.line_strong)
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Step agents", "推进跳转")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let agent_strip = kui_ui::div(ui)
        .w_full().mt(8.0).mb(10.0)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(pills_row)
        .child(step_btn);

    // Draw all folder boxes, file tiles, bottom-up edit fills, writing sheens, conflict blinks, & dashed reads on one PathBuilder canvas!
    var map_dl = kui_ui::DrawList { .. };
    let hop_age = (now_t - hop_time) as f32;
    let fill_prog = if rm { 1.0 } else { kui::pro_ease(if hop_age / 0.78 > 1.0 { 1.0 } else if hop_age / 0.78 < 0.12 { 0.12 } else { hop_age / 0.78 }) };
    let blink_t: f32 = if rm { 1.0 } else { 0.5 + 0.5 * sin(((now_t as f32) / 1.45) * TAU) };

    for g in 0..6 {
        let fr = folder_rects[g];
        var flit = true;
        if iso_agent >= 0 {
            flit = false;
            for fi in f_starts[g]..f_ends[g] {
                if files[fi].edit_agent == iso_agent || agents[iso_agent].file_idx == fi { flit = true; break; }
            }
        }
        var fpb = kui_ui::PathBuilder { .. };
        fpb.add_rounded_rect(fr.x, fr.y, fr.w, fr.h, 8.0, 8.0);
        fpb.fill_into(map_dl, folder_bg.opacity(if flit { folder_bg.a } else { folder_bg.a * 0.35 }));
    }

    for fi in 0..23 {
        let f = files[fi];
        let r = tile_rects[fi];
        if r.w < 6.0 || r.h < 6.0 { continue; }

        var ed_cnt: i64 = 0;
        var active_ed: i64 = -1;
        var active_rd: i64 = -1;
        for ai in 0..4 {
            if agents[ai].file_idx == fi {
                if agents[ai].action == RepoAction.Edit {
                    ed_cnt += 1;
                    if active_ed < 0 { active_ed = ai; }
                } else {
                    if active_rd < 0 { active_rd = ai; }
                }
            }
        }
        let is_conflict = ed_cnt >= 2;
        let is_editing = active_ed >= 0 && !is_conflict;
        let is_insp = focused_file == fi;

        var tile_op: f32 = 1.0;
        if iso_agent >= 0 {
            let touched = f.edit_agent == iso_agent || agents[iso_agent].file_idx == fi;
            if !touched { tile_op = 0.28; }
        } else if focused_file >= 0 && !is_insp {
            tile_op = 0.58;
        }

        let rad = if r.w * 0.25 < 6.0 { r.w * 0.25 } else if r.h * 0.25 < 6.0 { r.h * 0.25 } else { 6.0 };
        let tint_agent = if active_ed >= 0 { active_ed } else { f.edit_agent };

        let base_bg = if is_conflict {
            kui::pro_mix_color(file_base_bg, p.orange.opacity(if p.dark { 0.30 } else { 0.24 }), blink_t)
        } else {
            file_base_bg
        };
        var edge_c = file_base_edge;
        if is_conflict {
            edge_c = p.orange.opacity(0.75);
        } else if tint_agent >= 0 {
            edge_c = agent_accent(agents[tint_agent].color_idx, p).opacity(if is_editing { 0.52 } else { 0.28 });
        }
        if is_insp { edge_c = p.focus; }

        var bpb = kui_ui::PathBuilder { .. };
        bpb.add_rounded_rect(r.x, r.y, r.w, r.h, rad, rad);
        bpb.fill_into(map_dl, base_bg.opacity(base_bg.a * tile_op));
        if !(active_rd >= 0 && tint_agent < 0 && !is_insp) {
            bpb.stroke_into(map_dl, if is_insp { 1.5 } else { 1.0 }, edge_c.opacity(edge_c.a * tile_op), true);
        }

        // Bottom-up agent tint fill
        if !is_conflict && tint_agent >= 0 {
            let tc = agent_accent(agents[tint_agent].color_idx, p);
            let fp = if active_ed >= 0 { fill_prog } else { 1.0 };
            let fh = r.h * fp;
            if fh > 1.0 {
                let al: f32 = if is_editing { if p.dark { 0.22 } else { 0.16 } } else { if p.dark { 0.14 } else { 0.11 } };
                var ffill = kui_ui::PathBuilder { .. };
                ffill.add_rounded_rect(r.x, r.y + r.h - fh, r.w, fh, rad, rad);
                ffill.fill_into(map_dl, tc.opacity(al * tile_op));
            }
        }

        // Sweeping sheen while actively edited
        if is_editing && !rm {
            let raw_sh = ((now_t as f32) + fi * 0.19) / 2.2;
            let sh_ph = raw_sh - (raw_sh as i64);
            var band = r.w * 0.45;
            if band < 14.0 { band = 14.0; }
            if band > 56.0 { band = 56.0; }
            let bx = -band + sh_ph * (r.w + band * 1.4);
            let cl_l = if bx > 0.0 { bx } else { 0.0 };
            let cl_r = if bx + band < r.w { bx + band } else { r.w };
            if cl_r > cl_l + 1.0 {
                let sc = if p.dark { kui_ui::rgba(0xffffff14) } else { kui_ui::rgba(0xffffff48) };
                var shpb = kui_ui::PathBuilder { .. };
                shpb.add_rounded_rect(r.x + cl_l, r.y, cl_r - cl_l, r.h, rad, rad);
                shpb.fill_into(map_dl, sc.opacity(sc.a * tile_op));
            }
        }

        // Dashed perimeter for Read-only agent
        if active_rd >= 0 && !is_conflict {
            let rc = agent_accent(agents[active_rd].color_idx, p);
            draw_dashed_perimeter(map_dl, r, rc.opacity(0.68 * tile_op));
        }
    }

    // Build treemap stage container with folder labels, clickable file tiles, and smoothly hopping agent pins!
    var map_stage = kui_ui::div(ui)
        .w(MAP_W).h(MAP_H).relative().rounded(12.0)
        .bg(panel_bg).border_1().border_color(panel_border)
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, MAP_W, MAP_H, map_dl.vertices));

    // Folder labels
    for g in 0..6 {
        let fr = folder_rects[g];
        map_stage = map_stage.child(
            kui_ui::div(ui).absolute().left(fr.x + 7.0).top(fr.y + 3.0).w(if fr.w - 14.0 > 12.0 { fr.w - 14.0 } else { 12.0 }).overflow_hidden()
                .child(kui_ui::text_el(ui, folder_name(g)).text_size(11.0).font_medium().text_color(p.muted).truncate())
        );
    }

    // Clickable file tile text overlays
    for fi in 0..23 {
        let f = files[fi];
        let r = tile_rects[fi];
        if r.w < 8.0 || r.h < 8.0 { continue; }

        var ed_cnt: i64 = 0;
        for ai in 0..4 {
            if agents[ai].file_idx == fi && agents[ai].action == RepoAction.Edit { ed_cnt += 1; }
        }
        let is_conflict = ed_cnt >= 2;
        var tile_op: f32 = 1.0;
        if iso_agent >= 0 {
            let touched = f.edit_agent == iso_agent || agents[iso_agent].file_idx == fi;
            if !touched { tile_op = 0.28; }
        } else if focused_file >= 0 && focused_file != fi {
            tile_op = 0.58;
        }

        let teid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "tile"), fi);
        let tight = r.w < 92.0;
        let show_name = r.w >= 42.0 && r.h >= 22.0;
        let show_sub = r.w >= 54.0 && r.h >= 38.0;

        var tile_btn = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .absolute().left(r.x).top(r.y).w(r.w).h(r.h)
            .px_pad(if tight { 5.0 } else { 7.0 }).pt(4.0)
            .opacity(tile_op)
            .overflow_hidden()
            .cursor_pointer()
            .flex_col().gap(1.0);

        if show_name {
            tile_btn = tile_btn.child(
                kui_ui::div(ui).w_full().min_w_0().overflow_hidden()
                    .child(kui_ui::text_el(ui, f.base).text_size(if tight { 10.5 } else { 11.5 }).font_medium().text_color(if is_conflict { p.amber_ink } else { p.ink }).truncate())
            );
        }
        if show_sub {
            if is_conflict {
                tile_btn = tile_btn.child(kui_ui::text_el(ui, kui::tr(ui, "Conflict", "编辑冲突")).text_size(10.5).font_medium().text_color(p.amber_ink).whitespace_nowrap());
            } else if f.added > 0 || f.removed > 0 {
                var a_s: u8[..12] = []; a_s.append("+"); a_s.append(str(f.added));
                var d_s: u8[..12] = []; d_s.append("−"); d_s.append(str(f.removed));
                tile_btn = tile_btn.child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, a_s).text_size(10.5).font_medium().text_color(add_c).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, d_s).text_size(10.5).font_medium().text_color(del_c).whitespace_nowrap())
                );
            } else {
                var loc_s: u8[..20] = [];
                loc_s.append(str(f.lines));
                loc_s.append(kui::tr(ui, " lines", " 行"));
                tile_btn = tile_btn.child(kui_ui::text_el(ui, loc_s).text_size(10.5).text_color(p.muted).whitespace_nowrap());
            }
        }
        map_stage = map_stage.child(tile_btn);
    }

    // Smoothly hopping Agent Avatar Pins
    var slot_cnt: i64[23] = [0; 23];
    for ai in 0..4 {
        let ag = agents[ai];
        let fi = ag.file_idx;
        let r = tile_rects[fi];
        let slot = slot_cnt[fi];
        slot_cnt[fi] += 1;

        var tx = r.x + 6.0 + slot * 24.0;
        if tx > r.x + r.w - 24.0 { tx = r.x + r.w - 24.0; }
        if tx < r.x + 2.0 { tx = r.x + 2.0; }
        var ty = r.y + r.h - 26.0;
        if ty < r.y + 4.0 { ty = r.y + 4.0; }

        let px_v = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "pinx"), ai), tx, 0.42, rm);
        let py_v = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "piny"), ai), ty, 0.42, rm);
        let pin_op: f32 = if iso_agent >= 0 && iso_agent != ai { 0.30 } else { 1.0 };

        map_stage = map_stage.child(
            kui_ui::div(ui).absolute().left(px_v).top(py_v).opacity(pin_op)
                .child(kui::pro_agent_avatar(ui, ag.brand_seed, 22.0))
        );
    }

    var root = kui_ui::div(ui)
        .w_full().max_w(MAP_W)
        .flex_col()
        .child(row_top)
        .child(agent_strip)
        .child(map_stage);

    // File Inspector Panel when a file tile is clicked
    if focused_file >= 0 && focused_file < 23 {
        let ff = files[focused_file];
        var loc_s: u8[..20] = [];
        loc_s.append(str(ff.lines));
        loc_s.append(" LOC");

        var insp = kui_ui::div(ui)
            .w_full().mt(8.0).px_pad(12.0).py_pad(10.0).rounded(10.0)
            .bg(if p.dark { kui_ui::rgb(0x232327) } else { p.card })
            .border_1().border_color(p.line_strong)
            .flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, ff.path).text_size(12.0).font_medium().text_color(p.strong).truncate())
                    .child(kui_ui::text_el(ui, loc_s).text_size(11.0).text_color(p.muted).whitespace_nowrap().flex_none())
            );

        var ed_here: i64 = 0;
        for ai in 0..4 {
            let ag = agents[ai];
            if ag.file_idx == focused_file {
                if ag.action == RepoAction.Edit { ed_here += 1; }
                let ac = agent_accent(ag.color_idx, p);
                var desc: u8[..96] = [];
                desc.append(kui::tr(ui, ag.name, ag.name_zh));
                desc.append(": ");
                desc.append(if ag.action == RepoAction.Edit { kui::tr(ui, "editing", "正在编辑") } else { kui::tr(ui, "reading", "正在读取") });
                desc.append(" · ");
                desc.append(kui::tr(ui, ag.task, ag.task_zh));
                insp = insp.child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                        .child(kui_ui::div(ui).size(6.0).rounded(99.0).bg(ac).flex_none())
                        .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, desc).text_size(11.5).text_color(p.ink).truncate()))
                );
            }
        }
        if ff.edit_agent >= 0 {
            let ea = agents[ff.edit_agent];
            var a_s: u8[..12] = []; a_s.append("+"); a_s.append(str(ff.added));
            var d_s: u8[..12] = []; d_s.append("−"); d_s.append(str(ff.removed));
            insp = insp.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                            .child(kui_ui::text_el(ui, kui::tr(ui, ea.name, ea.name_zh)).text_size(11.5).text_color(p.text))
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, a_s).text_size(11.5).font_medium().text_color(add_c))
                            .child(kui_ui::text_el(ui, d_s).text_size(11.5).font_medium().text_color(del_c))
                    )
            );
        }
        if ed_here >= 2 {
            insp = insp.child(
                kui_ui::text_el(ui, kui::tr(ui, "Write conflict — two agents editing this file simultaneously", "并发写入冲突 — 两个智能体正同时修改此文件"))
                    .text_size(11.5).font_medium().text_color(p.amber_ink)
            );
        }
        root = root.child(insp);
    }

    kui_ui::div(ui).w_full().flex_row().justify_center().child(root)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_repo_map(ui, "repo-map-demo")
}
