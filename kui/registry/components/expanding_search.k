// ExpandingSearch — An expandable search box with grouped Projects/Docs suggestions,
// spring width transition, ranked filtering, sliding row highlight, and keyboard navigation.
// Source-to-source pure-K port of KUI registry/src/components/expanding_search.rs
// and apps/story/src/family_story/fields.rs.

namespace kui_expanding_search;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;

struct SearchItem {
    id: const u8[:],
    title_en: const u8[:],
    title_zh: const u8[:],
    group_idx: i64 = 0, // 0 = Projects, 1 = Docs
    detail_en: const u8[:],
    detail_zh: const u8[:],
    keywords: const u8[:],
    icon: kui::Glyph = kui::Glyph.FileText,
}

enum SearchEvent {
    None,
    Expanded,
    Collapsed,
    Selected,
}

enum SearchAnchor {
    Start,
    Center,
    End,
}

struct ExpandingSearch {
    id_str: const u8[:],
    label: const u8[:],
    editor: kui::Editor,
    open: bool = false,
    width: f32 = 360.0,
    limit: i64 = 5,
    anchor: SearchAnchor = SearchAnchor.Center,
    active_row: i64 = -1,
    selected_idx: i64 = -1,
}

fn catalog_items() -> SearchItem[8] {
    [
        SearchItem {
            id: "billing",
            title_en: "Billing migration",
            title_zh: "计费迁移",
            group_idx: 0,
            detail_en: "Payments · Due Oct 14",
            detail_zh: "支付 · 10 月 14 日到期",
            keywords: "billing payments due oct",
            icon: kui::Glyph.FolderKanban,
        },
        SearchItem {
            id: "mobile",
            title_en: "Mobile onboarding",
            title_zh: "移动端入门",
            group_idx: 0,
            detail_en: "Growth · Due Nov 3",
            detail_zh: "增长 · 11 月 3 日到期",
            keywords: "mobile growth due nov",
            icon: kui::Glyph.FolderKanban,
        },
        SearchItem {
            id: "planning",
            title_en: "Q4 planning",
            title_zh: "第四季度计划",
            group_idx: 0,
            detail_en: "Leadership · 8 docs",
            detail_zh: "管理 · 8 份文档",
            keywords: "planning leadership docs",
            icon: kui::Glyph.FolderKanban,
        },
        SearchItem {
            id: "portal",
            title_en: "Customer portal",
            title_zh: "客户门户",
            group_idx: 0,
            detail_en: "Support · 5 open tasks",
            detail_zh: "支持 · 5 个待办任务",
            keywords: "portal support tasks",
            icon: kui::Glyph.FolderKanban,
        },
        SearchItem {
            id: "limits",
            title_en: "API rate limits",
            title_zh: "API 速率限制",
            group_idx: 1,
            detail_en: "Platform · Edited Sep 3",
            detail_zh: "平台 · 9 月 3 日更新",
            keywords: "limits platform api",
            icon: kui::Glyph.FileText,
        },
        SearchItem {
            id: "incident",
            title_en: "Incident response runbook",
            title_zh: "事件响应手册",
            group_idx: 1,
            detail_en: "Platform · Edited Sep 12",
            detail_zh: "平台 · 9 月 12 日更新",
            keywords: "incident platform runbook",
            icon: kui::Glyph.FileText,
        },
        SearchItem {
            id: "release",
            title_en: "Release checklist",
            title_zh: "发布清单",
            group_idx: 1,
            detail_en: "Engineering · Edited Sep 18",
            detail_zh: "工程 · 9 月 18 日更新",
            keywords: "release engineering checklist",
            icon: kui::Glyph.FileText,
        },
        SearchItem {
            id: "pricing",
            title_en: "Pricing page copy",
            title_zh: "定价页文案",
            group_idx: 1,
            detail_en: "Marketing · Edited Sep 20",
            detail_zh: "市场 · 9 月 20 日更新",
            keywords: "pricing marketing copy",
            icon: kui::Glyph.FileText,
        },
    ]
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn starts_with_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..needle.len {
        if ascii_lower(hay[i]) != ascii_lower(needle[i]) { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn new(id: const u8[:] = "find", label: const u8[:] = "Search projects and docs") -> ExpandingSearch {
    let ed_id = str(id, "-ed");
    let ed = kui::editor_new(ed_id, kui::InputMode.Search, label);
    ExpandingSearch {
        id_str: id,
        label: label,
        editor: ed,
        open: false,
        width: 360.0,
        limit: 5,
        anchor: SearchAnchor.Center,
        active_row: -1,
        selected_idx: -1,
    }
}

fn header_at(results: const i64[:], items: const SearchItem[:], empty: bool, row_i: i64) -> bool {
    if row_i == 0 { return true; }
    if empty { return false; }
    items[results[row_i]].group_idx != items[results[row_i - 1]].group_idx
}

fn row_y(results: const i64[:], items: const SearchItem[:], empty: bool, row_i: i64) -> f32 {
    var headers: i64 = 0;
    for k in 0..(row_i + 1) {
        if header_at(results, items, empty, k) { headers += 1; }
    }
    8.0 + row_i * 48.0 + headers * 30.0
}

fn render(es: ExpandingSearch&, ui: kui_ui::Ui&) -> kui_ui::El, SearchEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let items = catalog_items();
    let recent_order: i64[3] = [6, 0, 7]; // release, billing, pricing

    let base = kui_ui::eid_hash(es.id_str);
    let open_id = kui_ui::eid_child(base, "open");
    let clear_id = kui_ui::eid_child(base, "clear");
    let collapse_id = kui_ui::eid_child(base, "collapse");
    let results_id = kui_ui::eid_child(base, "results");
    let anim_id = kui_ui::eid_child(base, "anim");

    var out_ev = SearchEvent.None;

    if !es.open && ui.was_clicked(open_id) {
        es.open = true;
        es.selected_idx = -1;
        es.active_row = -1;
        es.editor.set_text("");
        ui.set_focus(es.editor.id, false);
        out_ev = SearchEvent.Expanded;
    } else if es.open && ui.was_clicked(collapse_id) {
        es.open = false;
        out_ev = SearchEvent.Collapsed;
    } else if es.open && ui.was_clicked(clear_id) {
        es.editor.set_text("");
        es.active_row = -1;
        ui.set_focus(es.editor.id, false);
    }

    var submitted = false;
    if es.open {
        let ed_ev = es.editor.handle_input(ui);
        if ed_ev == kui::EditEvent.Cancelled || ui.key_pressed_named("Escape") {
            es.open = false;
            out_ev = SearchEvent.Collapsed;
        } else if ed_ev == kui::EditEvent.Submitted {
            submitted = true;
        }
    }

    let query = trim(es.editor.text_value());
    let empty = query.len == 0;

    // Build ranked, group-ordered results (max `es.limit`)
    var results: i64[..8] = [];
    if empty {
        for idx in recent_order {
            if results.len < es.limit { results.push(idx); }
        }
    } else {
        var r_idx: i64[..8] = [];
        var r_rank: i64[..8] = [];
        for i in 0..8 {
            let it = items[i];
            let t_txt = kui::tr(ui, it.title_en, it.title_zh);
            let d_txt = kui::tr(ui, it.detail_en, it.detail_zh);
            var rank: i64 = -1;
            if starts_with_ci(t_txt, query) { rank = 0; }
            else if contains_ci(t_txt, query) { rank = 1; }
            else if contains_ci(it.keywords, query) || contains_ci(d_txt, query) || contains_ci(it.id, query) { rank = 2; }
            if rank >= 0 {
                r_idx.push(i);
                r_rank.push(rank);
            }
        }
        // Sort by (rank, index)
        for a in 0..r_idx.len {
            for b in (a + 1)..r_idx.len {
                if r_rank[b] < r_rank[a] || (r_rank[b] == r_rank[a] && r_idx[b] < r_idx[a]) {
                    let ti = r_idx[a]; r_idx[a] = r_idx[b]; r_idx[b] = ti;
                    let tr = r_rank[a]; r_rank[a] = r_rank[b]; r_rank[b] = tr;
                }
            }
        }
        let take_n = min(r_idx.len, es.limit);
        // Preserve catalog group order (Projects = 0 before Docs = 1)
        for grp in 0..2 {
            for k in 0..take_n {
                let idx = r_idx[k];
                if items[idx].group_idx == grp {
                    results.push(idx);
                }
            }
        }
        if results.len > 0 && (es.active_row < 0 || es.active_row >= results.len) {
            es.active_row = 0;
        }
    }

    if results.len == 0 {
        es.active_row = -1;
    } else if es.active_row >= results.len {
        es.active_row = results.len - 1;
    }

    // Keyboard Up/Down navigation & Return choose
    if es.open && results.len > 0 {
        if ui.key_pressed_named("Down") {
            es.active_row = if es.active_row < 0 { 0 } else { (es.active_row + 1) % results.len };
        } else if ui.key_pressed_named("Up") {
            es.active_row = if es.active_row < 0 { results.len - 1 } else { (es.active_row + results.len - 1) % results.len };
        }
        if submitted && es.active_row >= 0 && es.active_row < results.len {
            es.selected_idx = results[es.active_row];
            es.open = false;
            out_ev = SearchEvent.Selected;
        }
    }

    // Check row clicks & hovers
    if es.open {
        for row_i in 0..results.len {
            let idx = results[row_i];
            let row_id = kui_ui::eid_index(results_id, idx);
            if ui.is_hovered(row_id) && es.active_row != row_i {
                es.active_row = row_i;
            }
            if ui.was_clicked(row_id) {
                es.selected_idx = idx;
                es.open = false;
                out_ev = SearchEvent.Selected;
            }
        }
    }

    // Animate shell expansion & highlight row pill
    var progress: f32 = if es.open { 1.0 } else { 0.0 };
    var high_y: f32 = 38.0;
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(progress);
            rs.secondary_slide.reset(38.0);
        }
        rs.primary_slide.set(if es.open { 1.0 } else { 0.0 }, rm);
        let p_raw, pa = rs.primary_slide.value(rm);
        progress = kui_ui::clamp01(p_raw);
        if es.active_row >= 0 && es.active_row < results.len {
            let ty = row_y(results, items, empty, es.active_row);
            rs.secondary_slide.set(ty, rm);
        }
        let h_raw, ha = rs.secondary_slide.value(rm);
        high_y = h_raw;
        anim_active = pa || ha;
    }
    if anim_active { ui.request_animation_frame(); }

    let max_w = max(42.0, min(es.width, ui.viewport_w - 32.0));
    let cur_w = 42.0 + (max_w - 42.0) * progress;
    let focused = ui.is_focused(es.editor.id);

    var shell = kui_ui::div(ui)
        .relative()
        .w(cur_w).max_w(max_w).h(42.0).flex_none()
        .px_pad(10.0)
        .rounded(r).bg(p.panel)
        .border_1().border_color(if es.open { if focused { p.ink } else { p.faint } } else { p.line })
        .overflow_hidden()
        .flex_row().items_center().gap(6.0);

    if es.open {
        let icon_btn = kui_ui::div(ui)
            .id_u64(collapse_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Close search", "关闭搜索"))
            .tab_index(0)
            .size(22.0).flex_none().rounded(4.0).hover_bg(p.hover)
            .flex_row().items_center().justify_center().cursor_pointer()
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 17.0, p.secondary));

        var ed_el = kui_ui::div(ui)
            .id_u64(es.editor.id)
            .role(kgpui::Role.SearchInput)
            .aria_label(es.label)
            .tab_index(0)
            .flex_1().min_w(0.0).h_full().overflow_hidden()
            .flex_row().items_center().cursor_text()
            .child(
                kui_ui::text_el(ui, if empty { es.label } else { es.editor.text_value() })
                    .text_size(14.0)
                    .text_color(if empty { p.faint } else { p.ink })
                    .whitespace_nowrap()
            );
        if focused {
            ed_el = ed_el.child(kui_ui::div(ui).w(1.5).h(17.0).ml(1.0).bg(p.bright));
        }

        shell = shell.child(icon_btn).child(ed_el);
        if !empty {
            shell = shell.child(
                kui_ui::div(ui)
                    .id_u64(clear_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Clear search", "清除搜索"))
                    .tab_index(0)
                    .size(26.0).flex_none().rounded(r).hover_bg(p.hover)
                    .flex_row().items_center().justify_center().cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
            );
        }
    } else {
        shell = shell.child(
            kui_ui::div(ui)
                .id_u64(open_id)
                .role(kgpui::Role.Button)
                .aria_label(es.label)
                .expanded(false)
                .tab_index(0)
                .absolute().left(0.0).top(0.0)
                .size(40.0).rounded(r).hover_bg(p.hover)
                .flex_row().items_center().justify_center()
                .cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Search, 18.0, p.ink))
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w_full().max_w(es.width)
        .flex_col();
    if es.anchor == SearchAnchor.End { root = root.items_end(); }
    else if es.anchor == SearchAnchor.Center { root = root.items_center(); }
    else { root = root.items_start(); }

    root = root.child(shell);

    if es.open || progress > 0.03 {
        var panel = kui_ui::div(ui)
            .id_u64(results_id)
            .role(kgpui::Role.ListBox)
            .aria_label(es.label)
            .relative()
            .w(cur_w).max_w(max_w)
            .px_pad(6.0).py_pad(8.0)
            .rounded(r).bg(p.panel).border_1().border_color(p.line).shadow_md()
            .overflow_hidden()
            .opacity(progress)
            .flex_col();

        if es.active_row >= 0 && es.active_row < results.len {
            panel = panel.child(
                kui_ui::div(ui)
                    .absolute().left(6.0).right(6.0).top(high_y).h(48.0)
                    .rounded(r).bg(p.hover)
            );
        }

        for row_i in 0..results.len {
            let idx = results[row_i];
            let it = items[idx];
            if header_at(results, items, empty, row_i) {
                let grp_lbl = if empty {
                    kui::tr(ui, "Recent", "最近")
                } else if it.group_idx == 0 {
                    kui::tr(ui, "Projects", "项目")
                } else {
                    kui::tr(ui, "Docs", "文档")
                };
                panel = panel.child(
                    kui_ui::div(ui).h(30.0).px_pad(8.0).flex_row().items_center()
                        .child(kui_ui::text_el(ui, grp_lbl).text_size(11.0).text_color(p.secondary).whitespace_nowrap())
                );
            }

            let row_id = kui_ui::eid_index(results_id, idx);
            let is_act = es.active_row == row_i;
            let title_s = kui::tr(ui, it.title_en, it.title_zh);
            let detail_s = kui::tr(ui, it.detail_en, it.detail_zh);

            panel = panel.child(
                kui_ui::div(ui)
                    .id_u64(row_id)
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(title_s)
                    .selected(is_act)
                    .tab_index(0)
                    .w_full().h(48.0).px_pad(12.0).rounded(r)
                    .flex_row().items_center().gap(12.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui).w(18.0).flex_none().flex_row().items_center().justify_center()
                            .child(kui::glyph_icon(ui, it.icon, 16.0, if is_act { p.ink } else { p.faint }))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, title_s).text_size(14.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, detail_s).text_size(12.0).text_color(p.secondary).truncate())
                    )
            );
        }

        if results.len == 0 {
            panel = panel.child(
                kui_ui::div(ui).p(12.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No results", "没有结果")).text_size(13.0).text_color(p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Try a shorter word or check the spelling.", "试试更短的词，或检查拼写。")).text_size(13.0).text_color(p.secondary))
            );
        }

        let n = results.len;
        let cnt_txt: u8[>..] = if ui.chinese {
            if empty { str(n, " 项最近使用") } else { str(n, " 项结果") }
        } else {
            if empty { str(n, " recent items") }
            else if n == 1 { str("1 result") }
            else { str(n, " results") }
        };
        panel = panel.child(
            kui_ui::div(ui).px_pad(8.0).pt(4.0).role(kgpui::Role.Status)
                .child(kui_ui::text_el(ui, cnt_txt).text_size(11.0).text_color(p.secondary))
        );

        var overlay_wrap = kui_ui::div(ui)
            .overlay()
            .absolute().top(51.0)
            .child(panel);
        if es.anchor == SearchAnchor.End { overlay_wrap = overlay_wrap.right(0.0); }
        else if es.anchor == SearchAnchor.Start { overlay_wrap = overlay_wrap.left(0.0); }
        root = root.child(overlay_wrap);
    }

    return root, out_ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:expanding-search");
    let buf = ui.read_text_state(sid, "");
    var es = new("find", kui::tr(ui, "Search projects and docs", "搜索项目和文档"));
    es.editor.set_text(buf);

    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            es.open = rs.bool_val;
            es.active_row = (rs.int_val & 0xFF) - 1;
            es.selected_idx = ((rs.int_val >> 8) & 0xFF) - 1;
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 0;
        }
    }

    let search_el, _ = es.render(ui);
    ui.write_text_state(sid, es.editor.text_value());
    {
        let rs .= ui.state_of(sid);
        rs.bool_val = es.open;
        rs.int_val = ((es.active_row + 1) & 0xFF) | (((es.selected_idx + 1) & 0xFF) << 8);
    }

    let w_cap = min(360.0, max(240.0, ui.viewport_w - 32.0));
    var box = kui_ui::div(ui)
        .w(w_cap).max_w(360.0).h(268.0)
        .flex_col().items_center()
        .child(search_el);

    if es.selected_idx >= 0 && es.selected_idx < 8 {
        let items = catalog_items();
        let chosen = items[es.selected_idx];
        let notice = str(kui::tr(ui, "Selected: ", "已选择："), kui::tr(ui, chosen.title_en, chosen.title_zh));
        box = box.child(
            kui_ui::div(ui).mt(14.0).flex_row().justify_center()
                .child(kui_ui::text_el(ui, notice).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    box
}
