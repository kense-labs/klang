// WaffleChart — 10x10 proportional unit-grid waffle chart with segmented tabs, cursor ring, tooltip, and interactive legend.
// Source-to-source pure-K port of KUI registry/src/components/waffle_chart.rs & extra_story/charts.rs.

namespace kui_waffle_chart;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

struct WaffleCategory {
    id: const u8[:],
    label: const u8[:],
    value: f32,
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

fn category_new(id: const u8[:], label: const u8[:], value: f32) -> WaffleCategory {
    WaffleCategory {
        id: id,
        label: label,
        value: if is_finite(value) && value > 0.0 { value } else { 0.0 },
        has_color: false,
        color: kgpui::Hsla { .. },
    }
}

struct WaffleChart {
    id_str: const u8[:],
    title: const u8[:] = "",
    subtitle: const u8[:] = "",
    unit: const u8[:] = "",
    tab: i64 = 0,
    pinned: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:], subtitle: const u8[:], unit: const u8[:]) -> WaffleChart {
    WaffleChart { id_str: id, title: title, subtitle: subtitle, unit: unit, tab: 0, pinned: -1 }
}

fn category_color(cat_idx: i64, item: WaffleCategory, p: kui::Paint) -> kgpui::Hsla {
    if item.has_color { return item.color; }
    if cat_idx == 0 { return kui_ui::rgb(0x55adff); }
    if cat_idx == 1 { return kui_ui::rgb(0x9c37be); }
    if cat_idx == 2 { return kui_ui::rgb(0xe66e00); }
    if cat_idx == 3 { return kui_ui::rgb(0x00a861); }
    if cat_idx == 4 { return kui_ui::mix_color(p.panel, p.ink, 0.40); }
    if cat_idx == 5 { return kui_ui::mix_color(p.panel, p.ink, 0.20); }
    kui_ui::mix_color(p.panel, p.ink, 0.10)
}

fn format_thousands(value: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded = round(value) as i64;
    if rounded < 0 { out.push('-'); }
    let mag: i64 = if rounded < 0 { -rounded } else { rounded };
    let digits = str(mag);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

// Cumulative boundary rounding so categories always tile 100 cells exactly
// (e.g. Germany: 43/4/1/15/26/11).
fn compute_counts(cats: const WaffleCategory[:]) -> i64[>..] {
    var out: i64[>..] = [];
    var total: f32 = 0.0;
    for c in cats { total += max(0.0, c.value); }
    if total <= 0.0 {
        for _ in cats { out.push(0); }
        return out;
    }
    var boundary: i64 = 0;
    var cum: f32 = 0.0;
    for c in cats {
        cum += (max(0.0, c.value) / total) * 100.0;
        let next = max(0, min(100, round(cum) as i64));
        let cnt = max(0, next - boundary);
        out.push(cnt);
        boundary = next;
    }
    out
}

fn render_waffle(
    w: WaffleChart&,
    ui: kui_ui::Ui&,
    cats: const WaffleCategory[:],
    tabs: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let base = kui_ui::eid_hash(w.id_str);
    let grid_id = kui_ui::eid_child(base, "grid");

    for i in 0..tabs.len {
        let tid = kui_ui::eid_index(kui_ui::eid_child(base, "tab"), i);
        if ui.was_clicked(tid) {
            w.tab = i;
            w.pinned = -1;
        }
    }

    var preview_cat: i64 = -1;
    for i in 0..cats.len {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        if ui.is_hovered(lid) { preview_cat = i; }
        if ui.was_clicked(lid) {
            w.pinned = if w.pinned == i { -1 } else { i };
        }
    }

    let counts = compute_counts(cats);
    var cat_colors: kgpui::Hsla[>..] = [];
    for ci in 0..cats.len {
        cat_colors.push(category_color(ci, cats[ci], p));
    }
    var assignment: i64[>..] = [];
    for ci in 0..counts.len {
        for _ in 0..counts[ci] {
            assignment.push(ci);
        }
    }

    let board: f32 = 232.0;
    let cell: f32 = 20.5;
    let pitch: f32 = 23.5;

    var hover_slot: i64 = -1;
    let gb = ui.bounds_of(grid_id);
    if gb.size.width > 10.0 && gb.size.height > 10.0 && (ui.is_hovered(grid_id) || ui.was_clicked(grid_id)) {
        let lx = ui.mouse_pos.x - gb.origin.x;
        let ly = ui.mouse_pos.y - gb.origin.y;
        let col = floor(lx / pitch) as i64;
        let row = floor(ly / pitch) as i64;
        if lx >= 0.0 && ly >= 0.0 && col >= 0 && col < 10 && row >= 0 && row < 10 {
            let in_cell_x = lx < col * pitch + cell;
            let in_cell_y = ly < row * pitch + cell;
            if in_cell_x && in_cell_y {
                let slot = col * 10 + (9 - row);
                if slot >= 0 && slot < assignment.len {
                    hover_slot = slot;
                    if ui.was_clicked(grid_id) {
                        let cat_i = assignment[slot];
                        w.pinned = if w.pinned == cat_i { -1 } else { cat_i };
                    }
                }
            }
        }
    }

    // Resolve active slot & focused category
    var active_slot: i64 = hover_slot;
    if active_slot < 0 {
        let target_cat = if preview_cat >= 0 { preview_cat } else { w.pinned };
        if target_cat >= 0 {
            for s in 0..assignment.len {
                if assignment[s] == target_cat {
                    active_slot = s;
                    break;
                }
            }
        }
    }
    let focus_cat: i64 = if active_slot >= 0 && active_slot < assignment.len {
        assignment[active_slot]
    } else {
        -1
    };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let corner_r = cell * 0.22;

    for slot in 0..assignment.len {
        let ci = assignment[slot];
        let col_i = slot / 10;
        let row_i = 9 - (slot % 10);
        let ox = col_i * pitch;
        let oy = row_i * pitch;
        let dim: f32 = if focus_cat < 0 || focus_cat == ci { 1.0 } else { 0.26 };
        let c_fill = cat_colors[ci].opacity(dim);

        if active_slot == slot {
            // Cursor focus ring: 3.5px ink outline + 2px panel gap
            pb.reset();
            pb.add_rounded_rect(ox - 3.5, oy - 3.5, cell + 7.0, cell + 7.0, corner_r + 3.5, corner_r + 3.5);
            pb.fill_into(dl, p.ink.opacity(0.55));
            pb.reset();
            pb.add_rounded_rect(ox - 2.0, oy - 2.0, cell + 4.0, cell + 4.0, corner_r + 2.0, corner_r + 2.0);
            pb.fill_into(dl, p.panel);
        }

        pb.reset();
        pb.add_rounded_rect(ox, oy, cell, cell, corner_r, corner_r);
        pb.fill_into(dl, c_fill);
    }

    var grid_box = kui_ui::div(ui)
        .id_u64(grid_id)
        .role(kgpui::Role.Group)
        .aria_label(w.title)
        .tab_index(0)
        .relative()
        .flex_none()
        .w(board)
        .h(board)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, board, board, dl.vertices));

    // Floating tooltip when inspecting a cell/category
    if active_slot >= 0 && focus_cat >= 0 && focus_cat < cats.len {
        let item = cats[focus_cat];
        let share = counts[focus_cat];
        let col_i = active_slot / 10;
        let cell_row = 9 - (active_slot % 10);
        let center_x = col_i * pitch + cell * 0.5;
        let cell_top = cell_row * pitch;
        let tip_w: f32 = 176.0;
        let tip_h: f32 = 54.0;
        let tip_left = max(0.0, min(board - tip_w, center_x - tip_w * 0.5));
        let above = cell_top - tip_h - 10.0;
        let tip_top = if above >= 0.0 { above } else { min(board - tip_h, cell_top + cell + 10.0) };
        let meta_txt: u8[>..] = if w.unit.len > 0 {
            str(format_thousands(item.value), " ", w.unit)
        } else {
            format_thousands(item.value)
        };
        grid_box = grid_box.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_left)
                .top(tip_top)
                .w(tip_w)
                .px_pad(12.0)
                .py_pad(8.0)
                .rounded(12.0)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::div(ui).size(10.0).rounded(3.0).bg(cat_colors[focus_cat]).flex_none())
                        .child(kui_ui::text_el(ui, item.label).flex_1().min_w(0.0).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(share, "%")).flex_none().text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                )
                .child(
                    kui_ui::text_el(ui, meta_txt)
                        .ml(18.0)
                        .text_size(11.5)
                        .font_mono()
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );
    }

    var legend_col = kui_ui::div(ui).flex_1().min_w(180.0).flex_col().gap(3.0);
    for i in 0..cats.len {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        let on = focus_cat == i;
        let dim = focus_cat >= 0 && !on;
        let swatch = cat_colors[i];
        legend_col = legend_col.child(
            kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .h(34.0)
                .pl(10.0)
                .pr(6.0)
                .rounded(10.0)
                .bg(if on { p.ink.opacity(0.06) } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .opacity(if dim { 0.48 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(10.0).rounded(3.0).bg(swatch).flex_none())
                .child(
                    kui_ui::text_el(ui, cats[i].label)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.5)
                        .text_color(if on { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, str(counts[i], "%"))
                        .flex_none()
                        .w(44.0)
                        .text_right()
                        .text_size(15.0)
                        .font_medium()
                        .font_mono()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        );
    }

    let track_bg = if dark { p.tray } else { p.stage };
    let active_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { p.line.opacity(0.85) };
    var tab_bar = kui_ui::div(ui)
        .role(kgpui::Role.TabList)
        .flex_none()
        .p(3.0)
        .rounded_full()
        .bg(track_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for i in 0..tabs.len {
        let tid = kui_ui::eid_index(kui_ui::eid_child(base, "tab"), i);
        let sel = w.tab == i;
        var tab_btn = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .flex_none()
            .h(28.0)
            .px_pad(10.0)
            .rounded_full()
            .bg(if sel { p.panel } else { kgpui::transparent_black() })
            .hover_bg(if sel { p.panel } else { p.hover })
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, tabs[i])
                    .text_size(12.5)
                    .font_medium()
                    .text_color(if sel { p.ink } else { p.secondary })
                    .whitespace_nowrap(),
            );
        if sel {
            tab_btn = tab_btn.border_1().border_color(active_border);
        }
        tab_bar = tab_bar.child(tab_btn);
    }

    var heading = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(2.0)
        .child(
            kui_ui::text_el(ui, w.title)
                .text_size(16.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if w.subtitle.len > 0 {
        heading = heading.child(
            kui_ui::text_el(ui, w.subtitle)
                .text_size(13.5)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(620.0)
        .p(22.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(22.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_start()
                .justify_between()
                .gap(12.0)
                .child(heading)
                .child(tab_bar),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(24.0)
                .child(grid_box)
                .child(legend_col),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:waffle-chart");
    var tab: i64 = 0;
    var pinned: i64 = -1;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            tab = max(0, min(3, r.int_val & 7));
            pinned = ((r.int_val >> 3) & 15) - 1;
        }
    }

    let unit = kui::tr(ui, "TWh", "太瓦时");
    let subtitle: u8[>..] = match tab {
        1 => str(kui::tr(ui, "France", "法国"), ", 494 ", unit),
        2 => str(kui::tr(ui, "United Kingdom", "英国"), ", 285 ", unit),
        3 => str(kui::tr(ui, "United States", "美国"), ", 4,178 ", unit),
        _ => str(kui::tr(ui, "Germany", "德国"), ", 507 ", unit),
    };

    let vals_de: f32[6] = [218.0, 20.0, 5.0, 76.0, 132.0, 56.0];
    let vals_fr: f32[6] = [69.0, 59.0, 321.0, 30.0, 5.0, 10.0];
    let vals_uk: f32[6] = [97.0, 6.0, 40.0, 100.0, 3.0, 39.0];
    let vals_us: f32[6] = [585.0, 251.0, 794.0, 1796.0, 668.0, 84.0];

    let ids: (const u8[:])[6] = ["wind-solar", "hydro", "nuclear", "gas", "coal", "other"];
    let labels: (const u8[:])[6] = [
        kui::tr(ui, "Wind and solar", "风能与太阳能"),
        kui::tr(ui, "Hydro", "水电"),
        kui::tr(ui, "Nuclear", "核电"),
        kui::tr(ui, "Gas", "燃气"),
        kui::tr(ui, "Coal", "煤电"),
        kui::tr(ui, "Other", "其他"),
    ];
    var cats: WaffleCategory[>..] = [];
    for i in 0..6 {
        let v = if tab == 1 { vals_fr[i] } else if tab == 2 { vals_uk[i] } else if tab == 3 { vals_us[i] } else { vals_de[i] };
        cats.push(category_new(ids[i], labels[i], v));
    }

    let tabs: (const u8[:])[4] = ["DE", "FR", "UK", "US"];
    var wc = new("waffle-chart-demo", kui::tr(ui, "Electricity generation, 2023", "2023 年发电量"), subtitle, unit);
    wc.tab = tab;
    wc.pinned = pinned;

    let el = render_waffle(wc, ui, cats, tabs);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (wc.tab & 7) | (((wc.pinned + 1) & 15) << 3);
    }
    el
}
