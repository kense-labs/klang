// MemoryPanel — Grouped, editable assistant memory panel with master switch, category filters, add composer, and Undo tray.
// Direct pure-K port of upstream KUI `registry/src/components/memory_panel.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("memory-panel").

namespace kui_memory_panel;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let EDIT_PENCIL_SVG: const u8[:] = "<path d=\"M14.5 4.5l5 5M4 20l1.2-5.5L15.8 3.9a2.1 2.1 0 0 1 3 0l1.3 1.3a2.1 2.1 0 0 1 0 3L9.5 18.8 4 20Z\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"9\" stroke=\"currentColor\" stroke-width=\"1.8\"/><path d=\"M12 11v5M12 7.8h.01\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\"/>";
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

struct MemoryEntry {
    orig_idx: i64,
    id: u8[..24],
    text: u8[..96],
    text_zh: u8[..96],
    cat_idx: i64, // 0=Preferences, 1=Work, 2=Projects, 3=People
    source: u8[..24],
    source_zh: u8[..24],
    date: u8[..16],
    date_zh: u8[..16],
    paused: bool,
}

enum MemoryPanelEvent {
    EnabledChanged,
    CategoryChanged,
    Added,
    Edited,
    Paused,
    Forgotten,
    Restored,
    Changed,
}

struct ForgottenRecord {
    orig_idx: i64,
    active: bool,
}

struct MemoryPanel {
    enabled: bool,
    selected_cat: i64, // -1=All, 0..3
    paused_mask: i64,
    forgotten_mask: i64,
    last_forgotten: i64,
    expanded_idx: i64,
    adding_new: bool,
    new_cat: i64,
    added_count: i64,
}

fn cat_label(ui: const kui_ui::Ui&, c: i64) -> const u8[:] {
    if c == 0 { return kui::tr(ui, "Preferences", "偏好"); }
    if c == 1 { return kui::tr(ui, "Work", "工作"); }
    if c == 2 { return kui::tr(ui, "Projects", "项目"); }
    kui::tr(ui, "People", "联系人")
}

fn cat_heading(ui: const kui_ui::Ui&, c: i64) -> const u8[:] {
    if c == 0 { return kui::tr(ui, "PREFERENCES", "偏好"); }
    if c == 1 { return kui::tr(ui, "WORK", "工作"); }
    if c == 2 { return kui::tr(ui, "PROJECTS", "项目"); }
    kui::tr(ui, "PEOPLE", "联系人")
}

fn make_entry(
    idx: i64,
    id: const u8[:],
    text: const u8[:],
    text_zh: const u8[:],
    cat_idx: i64,
    src: const u8[:],
    src_zh: const u8[:],
    date: const u8[:],
    date_zh: const u8[:],
    paused: bool,
) -> MemoryEntry {
    var b_id: u8[..24] = []; b_id.append(id);
    var b_tx: u8[..96] = []; b_tx.append(text);
    var b_tz: u8[..96] = []; b_tz.append(text_zh);
    var b_sr: u8[..24] = []; b_sr.append(src);
    var b_sz: u8[..24] = []; b_sz.append(src_zh);
    var b_dt: u8[..16] = []; b_dt.append(date);
    var b_dz: u8[..16] = []; b_dz.append(date_zh);
    MemoryEntry {
        orig_idx: idx, id: b_id, text: b_tx, text_zh: b_tz, cat_idx: cat_idx,
        source: b_sr, source_zh: b_sz, date: b_dt, date_zh: b_dz, paused: paused,
    }
}

fn build_all_entries(paused_mask: i64, forgotten_mask: i64, added_count: i64, new_cat: i64) -> MemoryEntry[..10] {
    var out: MemoryEntry[..10] = [];
    if added_count >= 1 && (forgotten_mask & (1 << 7)) == 0 {
        out.push(make_entry(
            7, "mem-new-1",
            "Always run typecheck before proposing a PR summary",
            "提交 PR 摘要前先运行类型检查",
            new_cat, "You added", "手动添加", "Today", "今天",
            (paused_mask & (1 << 7)) != 0,
        ));
    }
    if added_count >= 2 && (forgotten_mask & (1 << 8)) == 0 {
        out.push(make_entry(
            8, "mem-new-2",
            "Prefers concise bullet changelogs grouped by user impact",
            "偏好按用户影响分组的精简要点式更新日志",
            new_cat, "You added", "手动添加", "Today", "今天",
            (paused_mask & (1 << 8)) != 0,
        ));
    }

    if (forgotten_mask & 1) == 0 {
        out.push(make_entry(0, "short-answers", "Likes short answers first, details only when asked", "偏好先给简短结论，追问时再展开细节", 0, "You added", "手动添加", "Oct 2", "10月2日", (paused_mask & 1) != 0));
    }
    if (forgotten_mask & 2) == 0 {
        out.push(make_entry(1, "grid-inter", "Designs with Inter and a 4px spacing grid", "使用 Inter 字体与 4px 间距网格设计", 0, "From Figma", "来自 Figma", "Oct 7", "10月7日", (paused_mask & 2) != 0));
    }
    if (forgotten_mask & 4) == 0 {
        out.push(make_entry(2, "role-studio", "Product designer and front-end developer at a small studio", "在独立工作室担任产品设计师兼前端开发", 1, "From chat", "来自对话", "Sep 28", "9月28日", (paused_mask & 4) != 0));
    }
    if (forgotten_mask & 8) == 0 {
        out.push(make_entry(3, "stack-vercel", "Ships with React, Vite and Tailwind; deploys on Vercel", "使用 React、Vite 与 Tailwind 构建并部署在 Vercel", 1, "From chat", "来自对话", "Oct 3", "10月3日", (paused_mask & 8) != 0));
    }
    if (forgotten_mask & 16) == 0 {
        out.push(make_entry(4, "pr-morning", "Reviews pull requests in the morning before standup", "习惯每天早会前审阅团队的代码合并请求", 1, "From GitHub", "来自 GitHub", "Oct 9", "10月9日", (paused_mask & 16) != 0));
    }
    if (forgotten_mask & 32) == 0 {
        out.push(make_entry(5, "fintech-flow", "Redesigning a fintech onboarding flow, due Oct 24", "正在改版金融科技新用户引导流程，10 月 24 日截止", 2, "From chat", "来自对话", "Oct 11", "10月11日", (paused_mask & 32) != 0));
    }
    if (forgotten_mask & 64) == 0 {
        out.push(make_entry(6, "tokens-clean", "Migrating component tokens to clean neutral surfaces", "正在将组件设计变量迁移至极简黑白中性表面", 2, "From Linear", "来自 Linear", "Oct 14", "10月14日", (paused_mask & 64) != 0));
    }
    out
}

fn entry_by_orig(orig: i64, paused_mask: i64, new_cat: i64) -> MemoryEntry {
    let all = build_all_entries(paused_mask, 0, 2, new_cat);
    for i in 0..all.len {
        if all[i].orig_idx == orig { return all[i]; }
    }
    all[0]
}

fn render_memory_panel(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(id_name);
    let eid_s1 = kui_ui::eid_child(base, "mp-s1");
    let eid_s2 = kui_ui::eid_child(base, "mp-s2");
    let eid_chip_all = kui_ui::eid_child(base, "chip-all");
    let eid_chip_base = kui_ui::eid_child(base, "chip-cat");
    let eid_newcat_base = kui_ui::eid_child(base, "new-cat");
    let eid_add_trig = kui_ui::eid_child(base, "add-mem-btn");
    let eid_save_new = kui_ui::eid_child(base, "save-new");
    let eid_cancel_new = kui_ui::eid_child(base, "cancel-new");
    let eid_undo = kui_ui::eid_child(base, "undo-btn");
    let eid_hit_base = kui_ui::eid_child(base, "mrow-hit");
    let eid_pause_base = kui_ui::eid_child(base, "act-pa");
    let eid_forget_base = kui_ui::eid_child(base, "act-fg");

    // State 1: int_val = paused_mask + (forgotten_mask << 10), bool_val = enabled, float_val = selected_cat (-1..3), float_val2 = expanded_idx (-1..8)
    // State 2: int_val = last_forgotten (-1..8), bool_val = adding_new, float_val = new_cat (0..3), float_val2 = added_count (0..2)
    var paused_mask: i64 = 1; // short-answers starts paused
    var forgotten_mask: i64 = 0;
    var enabled = true;
    var selected_cat: i64 = -1;
    var expanded_idx: i64 = -1;
    var last_forgotten: i64 = -1;
    var adding_new = false;
    var new_cat: i64 = 0;
    var added_count: i64 = 0;

    {
        let s1 .= ui.state_of(eid_s1);
        if !s1.initialized {
            s1.initialized = true;
            s1.int_val = 1;
            s1.bool_val = true;
            s1.float_val = -1.0;
            s1.float_val2 = -1.0;
        }
        paused_mask = s1.int_val & 0x3ff;
        forgotten_mask = (s1.int_val >> 10) & 0x3ff;
        enabled = s1.bool_val;
        selected_cat = s1.float_val as i64;
        expanded_idx = s1.float_val2 as i64;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        if !s2.initialized {
            s2.initialized = true;
            s2.int_val = -1;
            s2.bool_val = false;
            s2.float_val = 0.0;
            s2.float_val2 = 0.0;
        }
        last_forgotten = s2.int_val;
        adding_new = s2.bool_val;
        new_cat = s2.float_val as i64;
        added_count = s2.float_val2 as i64;
    }

    // Master switch
    let master_sw_el, master_changed = kui::pro_switch(ui, "mp-master-sw", enabled, "");
    let _ = master_changed;

    // Category filter clicks
    if ui.was_clicked(eid_chip_all) { selected_cat = -1; }
    for ci in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(eid_chip_base, ci)) {
            selected_cat = ci;
            new_cat = ci;
        }
        if ui.was_clicked(kui_ui::eid_index(eid_newcat_base, ci)) {
            new_cat = ci;
        }
    }

    // Add memory composer controls
    if ui.was_clicked(eid_add_trig) { adding_new = true; }
    if ui.was_clicked(eid_cancel_new) { adding_new = false; }
    if ui.was_clicked(eid_save_new) {
        if added_count < 2 {
            added_count += 1;
        }
        adding_new = false;
    }

    // Row actions (expand / pause / forget) — sibling buttons, zero nesting
    for idx in 0..9 {
        if ui.was_clicked(kui_ui::eid_index(eid_hit_base, idx)) {
            expanded_idx = if expanded_idx == idx { -1 } else { idx };
        }
        if ui.was_clicked(kui_ui::eid_index(eid_pause_base, idx)) {
            paused_mask = paused_mask ^ (1 << idx);
        }
        if ui.was_clicked(kui_ui::eid_index(eid_forget_base, idx)) {
            forgotten_mask = forgotten_mask | (1 << idx);
            last_forgotten = idx;
            if expanded_idx == idx { expanded_idx = -1; }
        }
    }
    if ui.was_clicked(eid_undo) && last_forgotten >= 0 {
        forgotten_mask = forgotten_mask & (~(1 << last_forgotten));
        last_forgotten = -1;
    }

    // Save state
    {
        let s1 .= ui.state_of(eid_s1);
        s1.int_val = (paused_mask & 0x3ff) | ((forgotten_mask & 0x3ff) << 10);
        s1.bool_val = enabled;
        s1.float_val = selected_cat;
        s1.float_val2 = expanded_idx;
    }
    {
        let s2 .= ui.state_of(eid_s2);
        s2.int_val = last_forgotten;
        s2.bool_val = adding_new;
        s2.float_val = new_cat;
        s2.float_val2 = added_count;
    }

    let entries = build_all_entries(paused_mask, forgotten_mask, added_count, new_cat);
    var paused_cnt: i64 = 0;
    var cat_counts: i64[4] = [0, 0, 0, 0];
    for i in 0..entries.len {
        if entries[i].paused { paused_cnt += 1; }
        let ci = entries[i].cat_idx;
        if ci >= 0 && ci < 4 { cat_counts[ci] += 1; }
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let wash_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.03) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    var tot_s: u8[..12] = [];
    format(tot_s, entries.len);

    // 1. Header
    let header = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(14.0)
        .pb(4.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Memory", "记忆管理")).text_size(14.5).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).min_w(20.0).h(18.0).px_pad(5.0).rounded(5.0).bg(fill_bg).flex_none().flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, tot_s).text_size(11.0).font_medium().font_mono().text_color(p.text))
                )
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Use memory", "启用记忆")).text_size(12.5).text_color(p.text).whitespace_nowrap())
                .child(master_sw_el)
        );

    // 2. Category Filter Strip
    var strip = kui_ui::div(ui)
        .w_full()
        .p(3.0)
        .rounded(8.0)
        .bg(wash_bg)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(2.0);

    let all_sel = selected_cat == -1;
    strip = strip.child(
        kui_ui::div(ui)
            .id_u64(eid_chip_all).cursor_pointer().h(25.0).px_pad(8.0).rounded(6.0)
            .bg(if all_sel { card_bg } else { kgpui::transparent_black() })
            .hover_bg(if all_sel { card_bg } else { wash_bg })
            .when(all_sel) { it.border_1().border_color(p.line) }
            .flex_none().flex_row().items_center().gap(5.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "All", "全部")).text_size(12.0).font_medium().text_color(if all_sel { p.strong } else { p.text }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, tot_s).text_size(11.0).font_mono().text_color(if all_sel { p.text } else { p.muted }))
    );

    for ci in 0..4 {
        if cat_counts[ci] == 0 && selected_cat != ci { continue; }
        let ceid = kui_ui::eid_index(eid_chip_base, ci);
        let is_sel = selected_cat == ci;
        var cs: u8[..12] = [];
        format(cs, cat_counts[ci]);
        strip = strip.child(
            kui_ui::div(ui)
                .id_u64(ceid).cursor_pointer().h(25.0).px_pad(8.0).rounded(6.0)
                .bg(if is_sel { card_bg } else { kgpui::transparent_black() })
                .hover_bg(if is_sel { card_bg } else { wash_bg })
                .when(is_sel) { it.border_1().border_color(p.line) }
                .flex_none().flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, cat_label(ui, ci)).text_size(12.0).font_medium().text_color(if is_sel { p.strong } else { p.text }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, cs).text_size(11.0).font_mono().text_color(if is_sel { p.text } else { p.muted }))
        );
    }

    let filter_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(8.0)
        .border_b_1()
        .border_color(p.line)
        .opacity(if enabled { 1.0 } else { 0.55 })
        .child(strip);

    // 3. Grouped Memory Rows (sibling action icons, zero nested clickables!)
    var list_col = kui_ui::div(ui)
        .w_full()
        .max_h(260.0)
        .overflow_y_scroll()
        .px_pad(8.0)
        .py_pad(4.0)
        .opacity(if enabled { 1.0 } else { 0.50 })
        .flex_col()
        .gap(2.0);

    var visible_total: i64 = 0;
    for ci in 0..4 {
        if selected_cat >= 0 && selected_cat != ci { continue; }
        if cat_counts[ci] == 0 { continue; }

        list_col = list_col.child(
            kui_ui::div(ui).px_pad(8.0).pt(8.0).pb(3.0)
                .child(kui_ui::text_el(ui, cat_heading(ui, ci)).text_size(10.0).font_medium().text_color(p.muted))
        );

        for ei in 0..entries.len {
            let item = entries[ei];
            if item.cat_idx != ci { continue; }
            visible_total += 1;

            let hit_eid = kui_ui::eid_index(eid_hit_base, item.orig_idx);
            let pa_eid = kui_ui::eid_index(eid_pause_base, item.orig_idx);
            let fg_eid = kui_ui::eid_index(eid_forget_base, item.orig_idx);
            let is_exp = expanded_idx == item.orig_idx;

            let disp_txt: const u8[:] = if ui.chinese { item.text_zh } else { item.text };
            let src_txt: const u8[:] = if ui.chinese { item.source_zh } else { item.source };
            let date_txt: const u8[:] = if ui.chinese { item.date_zh } else { item.date };

            var meta_row = kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, src_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                .child(kui_ui::text_el(ui, date_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap());
            if item.paused {
                meta_row = meta_row.child(
                    kui_ui::div(ui).h(17.0).px_pad(5.5).rounded(4.5).bg(p.amber_soft).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停")).text_size(10.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                );
            }

            let left_hit = kui_ui::div(ui)
                .id_u64(hit_eid)
                .cursor_pointer()
                .flex_1()
                .min_w_0()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(7.0)
                .hover_bg(wash_bg)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, disp_txt).text_size(12.5).text_color(if item.paused { p.muted } else { p.ink }))
                .child(meta_row);

            let right_acts = kui_ui::div(ui)
                .flex_none()
                .pr(4.0)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui).id_u64(pa_eid).cursor_pointer().size(24.0).rounded(6.0).hover_bg(fill_bg)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, if item.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause }, 12.5, if item.paused { p.ink } else { p.muted }))
                )
                .child(
                    kui_ui::div(ui).id_u64(fg_eid).cursor_pointer().size(24.0).rounded(6.0).hover_bg(p.red_soft)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Trash, 12.5, p.muted))
                );

            var row_wrap = kui_ui::div(ui)
                .w_full()
                .rounded(8.0)
                .when(is_exp) { it.bg(wash_bg).border_1().border_color(p.line) }
                .flex_col()
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                        .child(left_hit)
                        .child(right_acts)
                );

            if is_exp {
                let st_word: const u8[:] = if item.paused {
                    kui::tr(ui, "Excluded from prompt", "当前对话已暂停注入")
                } else {
                    kui::tr(ui, "Active in system prompt", "已在系统上下文生效")
                };
                var exp_bar = kui_ui::div(ui)
                    .ml(8.0).mr(8.0).pt(5.0).pb(7.0).border_t_1().border_color(p.line)
                    .flex_row().items_center().justify_between().gap(6.0);
                var st_grp = kui_ui::div(ui).flex_row().items_center().gap(5.0);
                if !item.paused && enabled {
                    st_grp = st_grp.child(kui::pro_svg(ui, SVG_CHECK, 12.0, 16.0, p.green));
                }
                st_grp = st_grp.child(kui_ui::text_el(ui, st_word).text_size(11.0).font_medium().text_color(if item.paused { p.amber_ink } else { p.text }).whitespace_nowrap());
                exp_bar = exp_bar
                    .child(st_grp)
                    .child(
                        kui_ui::div(ui).px_pad(6.0).py_pad(1.5).rounded(4.0).bg(p.chip)
                            .child(kui_ui::text_el(ui, cat_label(ui, item.cat_idx)).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                    );
                row_wrap = row_wrap.child(exp_bar);
            }
            list_col = list_col.child(row_wrap);
        }
    }

    if visible_total == 0 {
        list_col = list_col.child(
            kui_ui::div(ui).py_pad(20.0).flex_row().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "No memories here", "当前分类下暂无记忆")).text_size(12.5).text_color(p.muted))
        );
    }

    // 4. "+ New memory" trigger OR inline composer
    var composer_sec = kui_ui::div(ui).w_full().border_t_1().border_color(p.line);
    if adding_new {
        var cat_pills = kui_ui::div(ui).p(2.5).rounded(7.0).bg(wash_bg).flex_row().flex_wrap().gap(2.0);
        for ci in 0..4 {
            let active = new_cat == ci;
            cat_pills = cat_pills.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(eid_newcat_base, ci)).cursor_pointer()
                    .px_pad(7.0).py_pad(3.0).rounded(5.0)
                    .bg(if active { card_bg } else { kgpui::transparent_black() })
                    .when(active) { it.border_1().border_color(p.line) }
                    .child(kui_ui::text_el(ui, cat_label(ui, ci)).text_size(11.5).font_medium().text_color(if active { p.ink } else { p.text }).whitespace_nowrap())
            );
        }
        composer_sec = composer_sec.child(
            kui_ui::div(ui).w_full().p(10.0).flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().px_pad(8.0).py_pad(7.0).rounded(7.0).bg(wash_bg).border_1().border_color(p.line_strong)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Always run typecheck before proposing a PR summary", "提交 PR 摘要前先运行类型检查")).text_size(12.0).text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                        .child(cat_pills)
                        .child(
                            kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                                .child(
                                    kui_ui::div(ui).id_u64(eid_cancel_new).cursor_pointer().h(25.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover)
                                        .flex_row().items_center()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(11.5).text_color(p.text).whitespace_nowrap())
                                )
                                .child(
                                    kui_ui::div(ui).id_u64(eid_save_new).cursor_pointer().h(25.0).px_pad(9.0).rounded(6.0).bg(p.primary)
                                        .flex_row().items_center().gap(4.0)
                                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.on_primary))
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Save", "保存")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                                )
                        )
                )
        );
    } else {
        composer_sec = composer_sec.child(
            kui_ui::div(ui).p(6.0).child(
                kui_ui::div(ui)
                    .id_u64(eid_add_trig).cursor_pointer().w_full().h(30.0).px_pad(10.0).rounded(6.5).hover_bg(wash_bg)
                    .flex_row().items_center().gap(7.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.5, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "New memory", "新建记忆")).text_size(12.5).text_color(p.text).whitespace_nowrap())
            )
        );
    }

    // 5. Bottom Status Tray or Undo Banner
    var tray = kui_ui::div(ui)
        .w_full()
        .min_h(40.0)
        .px_pad(14.0)
        .py_pad(6.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0);

    if last_forgotten >= 0 {
        let f_ent = entry_by_orig(last_forgotten, paused_mask, new_cat);
        let f_txt: const u8[:] = if ui.chinese { f_ent.text_zh } else { f_ent.text };
        tray = tray
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Forgot", "已遗忘")).text_size(11.5).text_color(p.muted).whitespace_nowrap().flex_none())
                    .child(kui_ui::text_el(ui, f_txt).text_size(11.5).font_medium().text_color(p.ink).truncate())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_undo).cursor_pointer().h(25.0).px_pad(8.0).rounded(6.0)
                    .bg(p.card).hover_bg(p.hover).border_1().border_color(p.line_strong)
                    .flex_none().flex_row().items_center().gap(4.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
    } else {
        var tray_s: u8[..48] = [];
        if ui.chinese {
            if paused_cnt > 0 {
                format(tray_s, entries.len, " 条记忆 · ", paused_cnt, " 条已暂停");
            } else {
                format(tray_s, entries.len, " 条记忆");
            }
        } else {
            let w_s: const u8[:] = if entries.len == 1 { " memory" } else { " memories" };
            if paused_cnt > 0 {
                format(tray_s, entries.len, w_s, " · ", paused_cnt, " paused");
            } else {
                format(tray_s, entries.len, w_s);
            }
        }
        tray = tray.child(kui_ui::text_el(ui, tray_s).text_size(12.0).text_color(p.muted));
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(420.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(header);

    if !enabled {
        card = card.child(
            kui_ui::div(ui).px_pad(14.0).pt(8.0)
                .child(
                    kui_ui::div(ui).px_pad(10.0).py_pad(7.0).rounded(8.0).bg(wash_bg).flex_row().items_start().gap(7.0)
                        .child(kui::pro_svg(ui, INFO_CIRCLE_SVG, 14.0, 24.0, p.muted))
                        .child(
                            kui_ui::text_el(ui, kui::tr(
                                ui,
                                "The assistant won't use or save memories in new chats. Nothing here is deleted.",
                                "助手不会在新对话中使用或保存记忆，此处已保存的条目不会被删除。",
                            )).text_size(11.5).text_color(p.text)
                        )
                )
        );
    }

    card = card
        .child(filter_bar)
        .child(list_col)
        .child(composer_sec)
        .child(tray);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_memory_panel(ui, "story-memory-panel")
}
