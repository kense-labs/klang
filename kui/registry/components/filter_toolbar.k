// FilterToolbar — Add, replace, or remove one filter per facet with
// two-level facet/value menu popover and Clear all action.
// Pure-K port of KUI registry/src/components/filter_toolbar.rs + family_story/navigation.rs.

namespace kui_filter_toolbar;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct Facet {
    name_en: const u8[:],
    name_zh: const u8[:],
    values_en: const u8[:][3],
    values_zh: const u8[:][3],
    value_count: i64 = 3,
}

struct FiltersChanged {
    active_count: i64 = 0,
}

struct FilterToolbar {
    id_str: const u8[:],
    facets: Facet[3],
    // -1 = unset, 0..2 = selected value index per facet
    active: i64[3],
    menu: bool = false,
    // -1 = choosing facet, 0..2 = choosing value within facet
    facet: i64 = -1,
    last_values: i64[3],
    chip_appear: f32[3],
    last_time: f64 = 0.0,
}

fn new(id: const u8[:] = "filter-toolbar") -> FilterToolbar {
    // Exact upstream family_story/navigation.rs facets & initial active [(0, 0), (1, 0)]
    FilterToolbar {
        id_str: id,
        facets: [
            Facet {
                name_en: "Status",
                name_zh: "状态",
                values_en: ["In review", "On track", "Done"],
                values_zh: ["审核中", "进度正常", "已完成"],
                value_count: 3,
            },
            Facet {
                name_en: "Owner",
                name_zh: "负责人",
                values_en: ["Emma Collins", "Marcus Johnson", "Ari Singh"],
                values_zh: ["Emma Collins", "Marcus Johnson", "Ari Singh"],
                value_count: 3,
            },
            Facet {
                name_en: "Priority",
                name_zh: "优先级",
                values_en: ["High", "Medium", "Low"],
                values_zh: ["高", "中", "低"],
                value_count: 3,
            },
        ],
        active: [0, 0, -1],
        menu: false,
        facet: -1,
        last_values: [0, 0, -1],
        chip_appear: [1.0, 1.0, 0.0],
        last_time: 0.0,
    }
}

fn set_filter(ft: FilterToolbar&, f: i64, v: i64) {
    if f < 0 || f >= 3 { return; }
    if v >= 0 && v < ft.facets[f].value_count {
        ft.active[f] = v;
        ft.last_values[f] = v;
    } else {
        ft.active[f] = -1;
    }
    ft.menu = false;
    ft.facet = -1;
}

fn render(ft: FilterToolbar&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let still = kui::disabled_motion();
    let base = kui_ui::eid_hash(ft.id_str);
    let now = kui_ui::now_secs();
    let dt: f32 = if ft.last_time > 0.0 {
        clamp((now - ft.last_time) as f32, 0.0, 0.05)
    } else {
        0.016
    };
    ft.last_time = now;

    // Chip edit & remove handlers
    for f in 0..3 {
        let edit_id = kui_ui::eid_index(kui_ui::eid_child(base, "edit"), f);
        let rem_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), f);
        if ui.was_clicked(edit_id) {
            ft.facet = f;
            ft.menu = true;
        }
        if ui.was_clicked(rem_id) {
            set_filter(ft, f, -1);
        }
    }

    let add_id = kui_ui::eid_child(base, "add");
    let clear_id = kui_ui::eid_child(base, "clear");
    let back_id = kui_ui::eid_child(base, "back-filter");

    if ui.was_clicked(add_id) {
        ft.menu = !ft.menu;
        ft.facet = -1;
    }
    if ui.was_clicked(clear_id) {
        for f in 0..3 { ft.active[f] = -1; }
        ft.menu = false;
        ft.facet = -1;
    }
    if ui.was_clicked(back_id) {
        if ft.facet >= 0 {
            ft.facet = -1;
        } else {
            ft.menu = false;
        }
    }

    if ft.menu {
        if ui.key_pressed_named("escape") {
            ft.menu = false;
            ft.facet = -1;
        } else if ft.facet < 0 {
            for f in 0..3 {
                let fid = kui_ui::eid_index(kui_ui::eid_child(base, "facet"), f);
                if ui.was_clicked(fid) {
                    ft.facet = f;
                }
            }
        } else {
            let f = ft.facet;
            for vi in 0..ft.facets[f].value_count {
                let vid = kui_ui::eid_index(kui_ui::eid_child(base, "val"), f * 8 + vi);
                if ui.was_clicked(vid) {
                    set_filter(ft, f, vi);
                }
            }
        }
    }

    // Build active filter chips row
    var line = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);

    var active_count: i64 = 0;
    for f in 0..3 {
        let live = ft.active[f];
        if live >= 0 {
            ft.last_values[f] = live;
            active_count += 1;
        }
        let target: f32 = if live >= 0 { 1.0 } else { 0.0 };
        if still {
            ft.chip_appear[f] = target;
        } else {
            let step = clamp(dt / 0.16, 0.0, 1.0);
            ft.chip_appear[f] = ft.chip_appear[f] + (target - ft.chip_appear[f]) * step;
        }
        let frac = clamp(ft.chip_appear[f], 0.0, 1.0);
        let v = ft.last_values[f];
        if v < 0 || (live < 0 && frac < 0.02) { continue; }

        let fname = kui::tr(ui, ft.facets[f].name_en, ft.facets[f].name_zh);
        let vname = kui::tr(ui, ft.facets[f].values_en[v], ft.facets[f].values_zh[v]);
        let chip_txt = str(fname, " · ", vname);
        let edit_id = kui_ui::eid_index(kui_ui::eid_child(base, "edit"), f);
        let rem_id = kui_ui::eid_index(kui_ui::eid_child(base, "remove"), f);
        let rem_lbl = kui::tr(ui, "Remove filter", "移除筛选");

        line = line.child(
            kui_ui::div(ui)
                .flex_none()
                .h(28.0)
                .rounded(r)
                .bg(p.stage)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .overflow_hidden()
                .opacity(frac)
                .child(
                    kui_ui::div(ui)
                        .id_u64(edit_id)
                        .role(kgpui::Role.Button)
                        .aria_label(chip_txt)
                        .tab_index(0)
                        .h_full()
                        .pl(9.0)
                        .pr(6.0)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(
                            kui_ui::text_el(ui, chip_txt)
                                .text_size(12.5)
                                .text_color(p.ink)
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(rem_id)
                        .role(kgpui::Role.Button)
                        .aria_label(rem_lbl)
                        .tab_index(0)
                        .size(25.0)
                        .flex_none()
                        .border_l_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 12.0, p.secondary))
                )
        );
    }

    let add_lbl = kui::tr(ui, "Add filter", "添加筛选");
    let clear_lbl = kui::tr(ui, "Clear all", "清除全部");

    line = line.child(
        kui_ui::div(ui)
            .id_u64(add_id)
            .role(kgpui::Role.Button)
            .aria_label(add_lbl)
            .tab_index(0)
            .flex_none()
            .h(28.0)
            .px_pad(9.0)
            .rounded(r)
            .bg(if ft.menu { p.hover } else { p.panel })
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Plus, 14.0, p.secondary))
            .child(
                kui_ui::text_el(ui, add_lbl)
                    .text_size(12.5)
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
    );

    if active_count > 0 {
        line = line.child(
            kui_ui::div(ui)
                .id_u64(clear_id)
                .role(kgpui::Role.Button)
                .aria_label(clear_lbl)
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(r)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, clear_lbl)
                        .text_size(12.5)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        );
    }

    let fit_w: f32 = min(520.0, max(280.0, ui.viewport_w - 40.0));
    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .p(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(8.0)
        .child(line);

    if ft.menu {
        let menu_w: f32 = min(238.0, fit_w - 24.0);
        let head_lbl = if ft.facet >= 0 {
            kui::tr(ui, ft.facets[ft.facet].name_en, ft.facets[ft.facet].name_zh)
        } else {
            add_lbl
        };

        var menu = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "filter-menu"))
            .role(kgpui::Role.Group)
            .w(menu_w)
            .p(5.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(back_id)
                    .role(kgpui::Role.Button)
                    .aria_label(head_lbl)
                    .tab_index(0)
                    .w_full()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(r)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(kui::glyph_icon(
                        ui,
                        if ft.facet >= 0 { kui::Glyph.Undo } else { kui::Glyph.Close },
                        12.0,
                        p.faint
                    ))
                    .child(
                        kui_ui::text_el(ui, head_lbl)
                            .text_size(12.5)
                            .font_medium()
                            .text_color(p.secondary)
                            .whitespace_nowrap()
                    )
            );

        if ft.facet >= 0 {
            let f = ft.facet;
            for vi in 0..ft.facets[f].value_count {
                let vid = kui_ui::eid_index(kui_ui::eid_child(base, "val"), f * 8 + vi);
                let vnm = kui::tr(ui, ft.facets[f].values_en[vi], ft.facets[f].values_zh[vi]);
                let is_cur = ft.active[f] == vi;
                var vrow = kui_ui::div(ui)
                    .id_u64(vid)
                    .role(kgpui::Role.Button)
                    .aria_label(vnm)
                    .tab_index(0)
                    .w_full()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(r)
                    .bg(if is_cur { p.stage } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .child(
                        kui_ui::text_el(ui, vnm)
                            .text_size(13.0)
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    );
                if is_cur {
                    vrow = vrow.child(kui::glyph_icon(ui, kui::Glyph.Check, 12.0, p.ink));
                }
                menu = menu.child(vrow);
            }
        } else {
            for f in 0..3 {
                let fid = kui_ui::eid_index(kui_ui::eid_child(base, "facet"), f);
                let fnm = kui::tr(ui, ft.facets[f].name_en, ft.facets[f].name_zh);
                menu = menu.child(
                    kui_ui::div(ui)
                        .id_u64(fid)
                        .role(kgpui::Role.Button)
                        .aria_label(fnm)
                        .tab_index(0)
                        .w_full()
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(r)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(
                            kui_ui::text_el(ui, fnm)
                                .text_size(13.0)
                                .text_color(p.ink)
                                .whitespace_nowrap()
                        )
                        .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 12.0, p.faint))
                );
            }
        }

        root = root.child(menu);
    }

    root
}

var g_ft: FilterToolbar = FilterToolbar {
    id_str: "demo-filter-toolbar",
    facets: [
        Facet { name_en: "", name_zh: "", values_en: ["", "", ""], values_zh: ["", "", ""], value_count: 0 },
        Facet { name_en: "", name_zh: "", values_en: ["", "", ""], values_zh: ["", "", ""], value_count: 0 },
        Facet { name_en: "", name_zh: "", values_en: ["", "", ""], values_zh: ["", "", ""], value_count: 0 },
    ],
    active: [-1, -1, -1],
    menu: false,
    facet: -1,
    last_values: [-1, -1, -1],
    chip_appear: [0.0, 0.0, 0.0],
    last_time: 0.0,
};
var g_ft_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_ft_init {
        g_ft = new("demo-filter-toolbar");
        g_ft_init = true;
    }
    render(g_ft, ui)
}
