// Comprehensive parity tests for KUI Pro `brand-regions` (BrandRegionsScreen):
//   - Port of Rust unit test 1: `world_map_geometry_and_hit_test_locate_key_countries`
//     (+ 175-country atlas, secondary island rings, South Africa hole, ray-casting, continent zoom)
//   - Port of Rust unit test 2: `rankings_sort_by_active_measure_and_scale_by_period`
//     (+ compact answers formatting, delta formatting, measure/period/zoom events)
//   - Interactive world map hover, pointer cursor, click-to-zoom, empty-ocean guard,
//     and centroid-anchored floating tooltip (flip, viewBox culling, spring glide)
//   - Measured-anchor floating popovers (`More`, `Tags`, `Topics`, `Platforms`, `ChartConfig`),
//     filter scaling & badge clear, shading/legend toggle, CSV toast auto-dismiss, scrim click-outside
//   - Keyboard navigation (`Left`/`Right` tabs/period/measure, `Down`/`Up`/`Home`/`End`/`Return` list, `Escape`)
//   - Loading skeleton, empty state, builders, full Northwind AppShell vs standalone/flat modes
//   - Responsive breakpoints (`<780`, `<540`, `<500` + `<680` mobile drawer), Dark + ZH i18n,
//     reduced motion snapping, and `preview_slot` session isolation in `demo(ui)`.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.brand_regions;

fn br_frame(
    s: kui_brand_regions::BrandRegionsScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_brand_regions::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

fn node_cursor_for_eid(ui: const kui_ui::Ui&, id: u64) -> kgpui::CursorStyle {
    for n in ui.nodes {
        if n.eid == id { return n.style.cursor; }
    }
    kgpui::CursorStyle.Inherit
}

// Project a world-atlas point (wx, wy) onto screen coordinates inside `map-stage`.
fn map_world_to_screen(
    s: const kui_brand_regions::BrandRegionsScreen&,
    ui: const kui_ui::Ui&,
    base: u64,
    wx: f32,
    wy: f32,
) -> kgpui::Point {
    let stage_id = kui_brand_regions::key(base, "map-stage");
    let sb = ui.bounds_of(stage_id);
    let pad_top: f32 = 4.0;
    let pad_bot: f32 = 20.0;
    let avail_w = max(80.0, sb.size.width - 8.0);
    let avail_h = max(80.0, sb.size.height - pad_top - pad_bot);
    let fit_scale = min(avail_w / max(1.0, s.last_vw), avail_h / max(1.0, s.last_vh));
    let drawn_w = s.last_vw * fit_scale;
    let drawn_h = s.last_vh * fit_scale;
    let map_left = (sb.size.width - drawn_w) * 0.5;
    let map_top = pad_top + (avail_h - drawn_h) * 0.5;
    kgpui::Point {
        x: sb.origin.x + map_left + (wx - s.last_vx) * fit_scale,
        y: sb.origin.y + map_top + (wy - s.last_vy) * fit_scale,
    }
}

// 1. Direct port of Rust `world_map_geometry_and_hit_test_locate_key_countries`
//    plus secondary island rings, direct SVG subpath ray-casting, and continent zoom mapping.
fn test_world_map_geometry_and_hit_test_locate_key_countries() {
    assert(kui_brand_regions::WORLD_COUNTRIES.len == 175);

    let us_idx = kui_brand_regions::world_country_find("840");
    assert(us_idx >= 0);
    let us = kui_brand_regions::WORLD_COUNTRIES[us_idx];

    let rows = kui_brand_regions::default_regions();
    assert(rows.len == 16);

    // US centroid hit-test returns "840"
    let hit_us = kui_brand_regions::hit_test_data_country(us.cx, us.cy, rows);
    assert(hit_us == "840");

    // Key data countries hit-test at their centroids (Mexico, Germany, China, Australia, UK, Brazil, Canada)
    let key_ids: (const u8[:])[7] = ["484", "276", "156", "036", "826", "076", "124"];
    for cid in key_ids {
        let c_idx = kui_brand_regions::world_country_find(cid);
        assert(c_idx >= 0);
        let c = kui_brand_regions::WORLD_COUNTRIES[c_idx];
        let h = kui_brand_regions::hit_test_data_country(c.cx, c.cy, rows);
        assert(h == cid);
    }

    // Secondary island rings: US Hawaii ring 1, Great Britain Northern Ireland ring 0 & mainland ring 1,
    // Japan Honshu ring 0, Hokkaido ring 1 & Shikoku/Kyushu ring 2
    assert(kui_brand_regions::hit_test_data_country(71.0, 172.8, rows) == "840");
    assert(kui_brand_regions::hit_test_data_country(484.1, 54.5, rows) == "826");
    assert(kui_brand_regions::hit_test_data_country(488.1, 47.5, rows) == "826");
    assert(kui_brand_regions::hit_test_data_country(838.6, 122.0, rows) == "392");
    assert(kui_brand_regions::hit_test_data_country(845.2, 83.4, rows) == "392");
    assert(kui_brand_regions::hit_test_data_country(846.5, 120.8, rows) == "392");

    // Ocean points miss cleanly
    let ocean = kui_brand_regions::hit_test_data_country(10.0, 10.0, rows);
    assert(ocean == "");
    let pacific = kui_brand_regions::hit_test_data_country(40.0, 360.0, rows);
    assert(pacific == "");

    // Direct `point_in_svg_subpaths` on a simple square + multi-ring path
    let square = "M10,10L30,10L30,30L10,30ZM50,50L70,50L70,70L50,70Z";
    assert(kui_brand_regions::point_in_svg_subpaths(20.0, 20.0, square));
    assert(kui_brand_regions::point_in_svg_subpaths(60.0, 60.0, square));
    assert(!kui_brand_regions::point_in_svg_subpaths(40.0, 40.0, square));

    // Even-odd hole check (outer square with inner hole)
    let donut = "M0,0L100,0L100,100L0,100ZM25,25L75,25L75,75L25,75Z";
    assert(kui_brand_regions::point_in_svg_subpaths(10.0, 10.0, donut));
    assert(!kui_brand_regions::point_in_svg_subpaths(50.0, 50.0, donut));

    // Continent zoom mapping
    assert(kui_brand_regions::country_continent_zoom("840") == kui_brand_regions::BrandMapZoom.Americas);
    assert(kui_brand_regions::country_continent_zoom("484") == kui_brand_regions::BrandMapZoom.Americas);
    assert(kui_brand_regions::country_continent_zoom("276") == kui_brand_regions::BrandMapZoom.Europe);
    assert(kui_brand_regions::country_continent_zoom("826") == kui_brand_regions::BrandMapZoom.Europe);
    assert(kui_brand_regions::country_continent_zoom("392") == kui_brand_regions::BrandMapZoom.Asia);
    assert(kui_brand_regions::country_continent_zoom("036") == kui_brand_regions::BrandMapZoom.Asia);
    assert(kui_brand_regions::country_continent_zoom("999") == kui_brand_regions::BrandMapZoom.World);
}

// 2. Direct port of Rust `rankings_sort_by_active_measure_and_scale_by_period`
//    plus formatting helpers and state-transition event emissions.
fn test_rankings_sort_by_active_measure_and_scale_by_period() {
    // Compact answers formatting (matches Rust `format_answers_count`)
    assert(kui_brand_regions::format_answers_count(5600) == "5.6k");
    assert(kui_brand_regions::format_answers_count(1000) == "1k");
    assert(kui_brand_regions::format_answers_count(999) == "999");
    assert(kui_brand_regions::format_answers_count(999950) == "1M");
    assert(kui_brand_regions::format_answers_count(1250000) == "1.3M");
    assert(kui_brand_regions::format_answers_count(0) == "0");

    // Percent & delta formatting (including typographic minus sign)
    assert(kui_brand_regions::format_pct(64.1) == "64.1%");
    assert(kui_brand_regions::format_delta_pct(14.5) == "+14.5%");
    assert(kui_brand_regions::format_delta_pct(-1.3) == "−1.3%");
    assert(kui_brand_regions::format_delta_pct(0.02) == "0.0%");

    var screen = kui_brand_regions::new("br-rank");
    assert(screen.period() == kui_brand_regions::BrandRegionsPeriod.Days7);
    assert(screen.measure() == kui_brand_regions::BrandRegionsMeasure.Visibility);
    assert(screen.zoom() == kui_brand_regions::BrandMapZoom.World);
    assert(screen.is_shading());
    assert(!screen.is_loading());
    assert(!screen.is_empty());

    // Default visibility top region is Mexico (64.1%)
    let vis_top = screen.ranked_regions();
    assert(vis_top.len == 16);
    assert(vis_top[0].id == "484");
    assert(vis_top[0].name == "Mexico");
    assert(abs(vis_top[0].visibility - 64.1) < 0.01);

    // Switching measure to Sentiment -> top region is Canada (73.1%)
    screen.set_measure(kui_brand_regions::BrandRegionsMeasure.Sentiment);
    let sent_top = screen.ranked_regions();
    assert(sent_top[0].id == "124");
    assert(sent_top[0].name == "Canada");
    assert(abs(sent_top[0].sentiment - 73.1) < 0.01);

    // Switching period to 30d scales Mexico's visibility down (64.1 * 0.90 = 57.69)
    screen.set_measure(kui_brand_regions::BrandRegionsMeasure.Visibility);
    screen.set_period(kui_brand_regions::BrandRegionsPeriod.Days30);
    let vis_30 = screen.ranked_regions();
    assert(vis_30[0].id == "484");
    assert(vis_30[0].visibility < 64.1 && vis_30[0].visibility > 50.0);

    // Toggle country zoom for Mexico ("484") -> Americas -> back to World
    screen.toggle_country_zoom("484");
    assert(screen.zoom() == kui_brand_regions::BrandMapZoom.Americas);
    screen.toggle_country_zoom("484");
    assert(screen.zoom() == kui_brand_regions::BrandMapZoom.World);

    // Verify exact emitted event sequence
    assert(screen.events.len == 5);
    let ev0 = match screen.events[0] { MeasureChanged m => m.measure == kui_brand_regions::BrandRegionsMeasure.Sentiment, _ => false };
    let ev1 = match screen.events[1] { MeasureChanged m => m.measure == kui_brand_regions::BrandRegionsMeasure.Visibility, _ => false };
    let ev2 = match screen.events[2] { PeriodChanged p => p.period == kui_brand_regions::BrandRegionsPeriod.Days30, _ => false };
    let ev3 = match screen.events[3] { ZoomChanged z => z.zoom == kui_brand_regions::BrandMapZoom.Americas, _ => false };
    let ev4 = match screen.events[4] { ZoomChanged z => z.zoom == kui_brand_regions::BrandMapZoom.World, _ => false };
    assert(ev0 && ev1 && ev2 && ev3 && ev4);
}

// 3. Interactive map hover, pointer cursor, click-to-zoom, empty-ocean guard, and centroid-anchored tooltip.
fn test_map_hover_cursor_click_zoom_and_centroid_tooltip() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_brand_regions::new("br-map");
    let base = kui_ui::eid_hash("br-map");
    let stage_id = kui_brand_regions::key(base, "map-stage");
    let tip_id = kui_brand_regions::key(base, "map-tooltip");

    // Frame 1 + 2 to settle stage bounds measurement
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.02);
    br_frame(s, ui, dl);

    let sb = ui.bounds_of(stage_id);
    assert(sb.size.width > 400.0 && sb.size.height > 260.0);
    assert(node_cursor_for_eid(ui, stage_id) == kgpui::CursorStyle.Inherit);
    assert(!has_node_eid(ui, tip_id));

    // Move mouse over United States centroid -> hover "840", cursor becomes Pointer, tooltip anchors right of US
    let us_idx = kui_brand_regions::world_country_find("840");
    let us = kui_brand_regions::WORLD_COUNTRIES[us_idx];
    let us_pt = map_world_to_screen(s, ui, base, us.cx, us.cy);
    move_mouse(ui, us_pt.x, us_pt.y);
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);

    assert(s.hovered_id == "840");
    assert(node_cursor_for_eid(ui, stage_id) == kgpui::CursorStyle.PointingHand);
    assert(has_node_eid(ui, tip_id));
    let tip_us_bounds = ui.bounds_of(tip_id);
    // US is on the left half of the world map, so tooltip sits to the RIGHT of US centroid (+16px)
    assert(tip_us_bounds.origin.x > us_pt.x);
    assert(tip_us_bounds.origin.x >= sb.origin.x + 7.0);
    assert(tip_us_bounds.origin.x + tip_us_bounds.size.width <= sb.origin.x + sb.size.width);
    assert(kui_ui::drawlist_has_text(dl, "United States"));
    assert(kui_ui::drawlist_has_text(dl, "Nov 23"));
    assert(kui_ui::drawlist_has_text(dl, "52.1%"));
    assert(kui_ui::drawlist_has_text(dl, "44.9%"));
    assert(kui_ui::drawlist_has_text(dl, "72.3%"));

    // Move mouse over China centroid -> tooltip flips to LEFT of China and smoothly glides via spring
    let cn_idx = kui_brand_regions::world_country_find("156");
    let cn = kui_brand_regions::WORLD_COUNTRIES[cn_idx];
    let cn_pt = map_world_to_screen(s, ui, base, cn.cx, cn.cy);
    move_mouse(ui, cn_pt.x, cn_pt.y);
    kui_ui::advance_test_clock(0.02);
    br_frame(s, ui, dl);
    assert(s.hovered_id == "156");
    // Step 0.05s into the 0.18s glide spring -> mid-flight between US and China
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    let tip_mid = ui.bounds_of(tip_id);
    // Advance past spring settle -> settled to the LEFT of China centroid
    kui_ui::advance_test_clock(0.35);
    br_frame(s, ui, dl);
    let tip_cn_bounds = ui.bounds_of(tip_id);
    assert(tip_cn_bounds.origin.x + tip_cn_bounds.size.width < cn_pt.x);
    assert(tip_mid.origin.x > tip_us_bounds.origin.x && tip_mid.origin.x < tip_cn_bounds.origin.x);
    assert(kui_ui::drawlist_has_text(dl, "China"));

    // Click US directly on the map canvas -> zooms to Americas & emits ZoomChanged
    s.clear_events();
    click_at(ui, us_pt.x, us_pt.y);
    kui_ui::advance_test_clock(0.02);
    br_frame(s, ui, dl);
    assert(s.zoom() == kui_brand_regions::BrandMapZoom.Americas);
    assert(s.events.len == 1);
    let zoomed_americas = match s.events[0] { ZoomChanged z => z.zoom == kui_brand_regions::BrandMapZoom.Americas, _ => false };
    assert(zoomed_americas);

    // Zoom to Europe while keeping US hovered -> centroid of US is outside Europe viewBox, so tooltip hides!
    s.set_zoom(kui_brand_regions::BrandMapZoom.Europe);
    s.hovered_id = kui_brand_regions::buf16("840");
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.80);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    br_frame(s, ui, dl);
    assert(!has_node_eid(ui, tip_id));

    // Reset to World, hover empty ocean -> clears hover & cursor returns to Default; clicking ocean does NOT change zoom
    s.set_zoom(kui_brand_regions::BrandMapZoom.World);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.80);
    br_frame(s, ui, dl);
    let ocean_pt = map_world_to_screen(s, ui, base, 40.0, 360.0);
    move_mouse(ui, ocean_pt.x, ocean_pt.y);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(s.hovered_id == "");
    assert(node_cursor_for_eid(ui, stage_id) == kgpui::CursorStyle.Inherit);

    s.clear_events();
    click_at(ui, ocean_pt.x, ocean_pt.y);
    kui_ui::advance_test_clock(0.02);
    br_frame(s, ui, dl);
    assert(s.zoom() == kui_brand_regions::BrandMapZoom.World);
    assert(s.events.len == 0);

    // Hovering a region row in the right list highlights the country and shows its centroid tooltip
    let de_row_id = kui_brand_regions::region_row_eid(base, "276");
    assert(kui_ui::hover_eid(ui, de_row_id));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(s.hovered_id == "276");
    assert(has_node_eid(ui, tip_id));
    assert(kui_ui::drawlist_has_text(dl, "Germany"));
}

// 4. Measured-anchor floating popovers (all 5), filter scaling, chart config, CSV toast, and outside-click scrim.
fn test_measured_anchor_popovers_filters_config_more_and_outside_click() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_brand_regions::new("br-pop");
    let base = kui_ui::eid_hash("br-pop");
    let pop_id = kui_brand_regions::key(base, "active-popover");
    let scrim_id = kui_brand_regions::key(base, "popover-scrim");
    let legend_id = kui_brand_regions::key(base, "map-legend");

    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.02);
    br_frame(s, ui, dl);
    assert(has_node_eid(ui, legend_id));

    // A. Tags popover: right-aligned below `flt-tags`, toggle option -> scales data & emits FiltersChanged, Clear resets
    let tags_btn = kui_brand_regions::key(base, "flt-tags");
    let tags_b = ui.bounds_of(tags_btn);
    assert(kui_ui::click_eid(ui, tags_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.Tags);
    assert(has_node_eid(ui, pop_id));
    assert(has_node_eid(ui, scrim_id));
    let tags_pop_b = ui.bounds_of(pop_id);
    // Top anchored directly under trigger (~+5px); right edge aligned with trigger's right edge
    assert(abs(tags_pop_b.origin.y - (tags_b.origin.y + tags_b.size.height + 5.0)) < 4.0);
    assert(abs((tags_pop_b.origin.x + tags_pop_b.size.width) - (tags_b.origin.x + tags_b.size.width)) < 4.0);

    let mx_before = s.ranked_regions()[0].visibility;
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "flt-opt-tags-0")));
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    assert(s.tags_mask == 1);
    assert(s.events.len == 1);
    let ev_filt = match s.events[0] { FiltersChanged f => f.tags_mask == 1 && f.topics_mask == 0 && f.platforms_mask == 0, _ => false };
    assert(ev_filt);
    // 1 active filter scales visibility by 0.96
    let mx_after = s.ranked_regions()[0].visibility;
    assert(abs(mx_after - mx_before * 0.96) < 0.02);
    assert(kui_ui::drawlist_has_text(dl, "Clear"));

    // Click Clear inside Tags popover
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "flt-clear")));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(s.tags_mask == 0);
    assert(s.open_popover == kui_brand_regions::OpenPopover.None);

    // Re-open Tags and click outside on scrim -> dismisses popover cleanly
    assert(kui_ui::click_eid(ui, tags_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.Tags);
    click_at(ui, 300.0, 620.0);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.None);
    assert(!has_node_eid(ui, pop_id));

    // B. Topics & Platforms popovers: verify measured anchor + selection
    let topics_btn = kui_brand_regions::key(base, "flt-topics");
    let topics_b = ui.bounds_of(topics_btn);
    assert(kui_ui::click_eid(ui, topics_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.Topics);
    let topics_pop_b = ui.bounds_of(pop_id);
    assert(abs(topics_pop_b.origin.y - (topics_b.origin.y + topics_b.size.height + 5.0)) < 4.0);
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "flt-opt-topics-1")));
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    assert(s.topics_mask == 2);

    let plat_btn = kui_brand_regions::key(base, "flt-platforms");
    let plat_b = ui.bounds_of(plat_btn);
    // First dismiss Topics via scrim, then open Platforms
    click_at(ui, 300.0, 620.0);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, plat_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.Platforms);
    let plat_pop_b = ui.bounds_of(pop_id);
    assert(abs(plat_pop_b.origin.y - (plat_b.origin.y + plat_b.size.height + 5.0)) < 4.0);
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "flt-opt-platforms-2")));
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    assert(s.platforms_mask == 4);
    click_at(ui, 300.0, 620.0);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);

    // C. ChartConfig popover: left-aligned to `chart-config-btn`, toggles zoom & shading (hides bottom-left legend)
    let cfg_btn = kui_brand_regions::key(base, "chart-config-btn");
    let cfg_b = ui.bounds_of(cfg_btn);
    assert(kui_ui::click_eid(ui, cfg_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.ChartConfig);
    let cfg_pop_b = ui.bounds_of(pop_id);
    assert(abs(cfg_pop_b.origin.y - (cfg_b.origin.y + cfg_b.size.height + 5.0)) < 4.0);
    assert(abs(cfg_pop_b.origin.x - cfg_b.origin.x) < 4.0);

    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_brand_regions::zoom_opt_eid(base, kui_brand_regions::BrandMapZoom.Europe)));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    br_frame(s, ui, dl);
    assert(s.zoom() == kui_brand_regions::BrandMapZoom.Europe);
    assert(s.open_popover == kui_brand_regions::OpenPopover.None);

    // Re-open ChartConfig and toggle shading off (closes popover & hides bottom-left map legend)
    assert(kui_ui::click_eid(ui, cfg_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "cfg-shading")));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    br_frame(s, ui, dl);
    assert(!s.is_shading());
    assert(!has_node_eid(ui, legend_id));
    let ev_shade = match s.events[1] { ShadingToggled v => !v.shading, _ => false };
    assert(ev_shade);

    // D. More popover: right-aligned to `more-anchor`, Export CSV emits ExportCsv & shows auto-dismissing toast
    let more_btn = kui_brand_regions::key(base, "more-btn");
    let more_b = ui.bounds_of(kui_brand_regions::key(base, "more-anchor"));
    assert(kui_ui::click_eid(ui, more_btn));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.More);
    let more_pop_b = ui.bounds_of(pop_id);
    assert(abs(more_pop_b.origin.y - (more_b.origin.y + more_b.size.height + 5.0)) < 4.0);
    assert(abs((more_pop_b.origin.x + more_pop_b.size.width) - (more_b.origin.x + more_b.size.width)) < 4.0);

    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "more-item-0")));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.None);
    let ev_csv = match s.events[0] { ExportCsv => true, _ => false };
    assert(ev_csv);
    assert(kui_ui::drawlist_has_text(dl, "regions.csv downloaded"));

    // Toast auto-dismisses after 2.6s + fade out
    kui_ui::advance_test_clock(2.8);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.3);
    br_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "regions.csv downloaded"));

    // E. Answers trigger button emits OpenAnswers + shows answers toast
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(base, "answers-btn")));
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    let ev_ans = match s.events[0] { OpenAnswers => true, _ => false };
    assert(ev_ans);
    assert(kui_ui::drawlist_has_text(dl, "The answers open here"));
}

// 5. Keyboard navigation: Left/Right on tabs/period/measure, Down/Up/Home/End/Return on list, Escape.
fn test_keyboard_navigation_tabs_period_measure_list_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_brand_regions::new("br-kbd");
    let base = kui_ui::eid_hash("br-kbd");
    br_frame(s, ui, dl);

    // Top tabs: focus Regions tab -> Right goes to Shopping, Left returns to Regions
    ui.set_focus(kui_brand_regions::tab_eid(base, kui_brand_regions::BrandRegionsTab.Regions), true);
    kui_ui::press_key(ui, "Right");
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.18);
    br_frame(s, ui, dl);
    assert(s.active_tab == kui_brand_regions::BrandRegionsTab.Shopping);
    assert(kui_ui::drawlist_has_text(dl, "Shopping opens here"));

    kui_ui::press_key(ui, "Left");
    kui_ui::advance_test_clock(0.05);
    br_frame(s, ui, dl);
    assert(s.active_tab == kui_brand_regions::BrandRegionsTab.Regions);

    // Period segmented control: focus Days7 -> Right -> Days15 -> Right -> Days30 -> Left -> Days15
    ui.set_focus(kui_brand_regions::period_eid(base, kui_brand_regions::BrandRegionsPeriod.Days7), true);
    kui_ui::press_key(ui, "Right");
    br_frame(s, ui, dl);
    assert(s.period() == kui_brand_regions::BrandRegionsPeriod.Days15);
    kui_ui::press_key(ui, "Right");
    br_frame(s, ui, dl);
    assert(s.period() == kui_brand_regions::BrandRegionsPeriod.Days30);
    kui_ui::press_key(ui, "Left");
    br_frame(s, ui, dl);
    assert(s.period() == kui_brand_regions::BrandRegionsPeriod.Days15);

    // Measure segmented control: focus Visibility -> Right -> ShareOfVoice -> Right -> Sentiment
    ui.set_focus(kui_brand_regions::measure_eid(base, kui_brand_regions::BrandRegionsMeasure.Visibility), true);
    kui_ui::press_key(ui, "Right");
    br_frame(s, ui, dl);
    assert(s.measure() == kui_brand_regions::BrandRegionsMeasure.ShareOfVoice);
    kui_ui::press_key(ui, "Right");
    br_frame(s, ui, dl);
    assert(s.measure() == kui_brand_regions::BrandRegionsMeasure.Sentiment);
    // Reset to Visibility for predictable row order (rank 0 = Mexico "484", rank 1 = United States "840")
    s.set_measure(kui_brand_regions::BrandRegionsMeasure.Visibility);
    br_frame(s, ui, dl);

    // Region list container focus: Down, End, Home, Up, Return
    let scroll_id = kui_brand_regions::key(base, "regions-scroll");
    ui.set_focus(scroll_id, true);
    kui_ui::press_key(ui, "Down");
    br_frame(s, ui, dl);
    assert(s.focused_row_idx == 1);
    assert(s.hovered_id == "840");

    kui_ui::press_key(ui, "End");
    br_frame(s, ui, dl);
    assert(s.focused_row_idx == 15);

    kui_ui::press_key(ui, "Home");
    br_frame(s, ui, dl);
    assert(s.focused_row_idx == 0);
    assert(s.hovered_id == "484");

    // Return on focused list container toggles country zoom for Mexico ("484") -> Americas (single toggle!)
    kui_ui::press_key(ui, "Return");
    br_frame(s, ui, dl);
    assert(s.zoom() == kui_brand_regions::BrandMapZoom.Americas);

    // Escape closes open popover first, then clears hovered_id on second press
    s.open_popover = kui_brand_regions::OpenPopover.More;
    s.last_popover = kui_brand_regions::OpenPopover.More;
    br_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    br_frame(s, ui, dl);
    assert(s.open_popover == kui_brand_regions::OpenPopover.None);
    assert(s.hovered_id == "484");

    kui_ui::press_key(ui, "Escape");
    br_frame(s, ui, dl);
    assert(s.hovered_id == "");
}

// 6. Loading skeleton, empty state, custom builders, full Northwind AppShell vs standalone/flat modes.
fn test_loading_empty_builders_and_app_shell_modes() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Default screen renders full Northwind AppShell frame with Answer Engine Insights active + side cards + user footer
    var s = kui_brand_regions::new("br-shell");
    let base = kui_ui::eid_hash("br-shell");
    let legend_id = kui_brand_regions::key(base, "map-legend");
    br_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Answer Engine Insights"));
    assert(kui_ui::drawlist_has_text(dl, "New in Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "13% done"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "5.6k answers"));
    assert(has_node_eid(ui, legend_id));

    // Clicking a sidebar nav item ("Overview", index 0) emits BrandRegionsEvent.Navigate("Overview")
    let shell_base = kui_brand_regions::key(base, "shell");
    let overview_nav = kui_ui::eid_index(shell_base, 100);
    s.clear_events();
    assert(kui_ui::click_eid(ui, overview_nav));
    br_frame(s, ui, dl);
    assert(s.events.len == 1);
    let nav_ok = match s.events[0] { Navigate n => n.label == "Overview", _ => false };
    assert(nav_ok);

    // Loading state renders "– answers", 10 skeleton rows, hides legend, and wins over empty
    s.set_empty(true);
    s.set_loading(true);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "– answers"));
    assert(!kui_ui::drawlist_has_text(dl, "No answers yet"));
    assert(!has_node_eid(ui, legend_id));
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 0);

    // Empty state (loading = false, empty = true) renders map overlay + list empty state + empty rankings
    s.set_loading(false);
    br_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.20);
    br_frame(s, ui, dl);
    assert(s.ranked_regions().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "No answers yet"));
    assert(kui_ui::drawlist_has_text(dl, "No regions yet"));
    assert(!has_node_eid(ui, legend_id));

    // Custom builders + standalone mode omits AppShell sidebar completely
    var custom_rows: kui_brand_regions::BrandRegionRow[..2] = [];
    custom_rows.push(kui_brand_regions::region_row_new("840", "United States", "us", 81.2, 54.0, 79.5, kui_brand_regions::deltas_new(5.4, 2.1, 3.0)));
    custom_rows.push(kui_brand_regions::region_row_new("392", "Japan", "jp", 62.5, 41.0, 74.0, kui_brand_regions::deltas_new(-1.2, 0.0, 1.5)));

    var st = kui_brand_regions::standalone("br-standalone")
        .with_brand("Contoso AI")
        .with_answers(1250000)
        .with_date_label("Dec 14")
        .with_regions(custom_rows)
        .with_period(kui_brand_regions::BrandRegionsPeriod.Days15)
        .with_measure(kui_brand_regions::BrandRegionsMeasure.ShareOfVoice)
        .with_zoom(kui_brand_regions::BrandMapZoom.Americas)
        .with_shading(true);

    br_frame(st, ui, dl);
    assert(st.ranked_regions().len == 2);
    assert(kui_ui::drawlist_has_text(dl, "Contoso AI"));
    assert(kui_ui::drawlist_has_text(dl, "1.3M answers"));
    assert(!kui_ui::drawlist_has_text(dl, "New in Northwind"));
    assert(!kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Custom workspace + user + Flat layout
    var flat = kui_brand_regions::new("br-flat")
        .with_workspace("Contoso")
        .with_user("Jordan Lee", "jordan@contoso.io")
        .with_layout(kui::AppShellLayout.Flat);
    br_frame(flat, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Contoso"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
}

// 7. Responsive breakpoints, Dark + ZH i18n, reduced motion, and demo() session isolation.
fn test_responsive_breakpoints_dark_zh_reduced_motion_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_brand_regions::new("br-resp");
    let base = kui_ui::eid_hash("br-resp");
    let legend_id = kui_brand_regions::key(base, "map-legend");
    let stage_id = kui_brand_regions::key(base, "map-stage");
    let scroll_id = kui_brand_regions::key(base, "regions-scroll");

    // Desktop 1280x760: split side-by-side (regions list sits to the right of map stage); legend at bottom-left of map
    br_frame(s, ui, dl, 1280.0, 760.0);
    br_frame(s, ui, dl, 1280.0, 760.0);
    let desk_stage = ui.bounds_of(stage_id);
    let desk_list = ui.bounds_of(scroll_id);
    let desk_leg = ui.bounds_of(legend_id);
    assert(desk_list.origin.x > desk_stage.origin.x + desk_stage.size.width * 0.5);
    assert(desk_leg.origin.x >= desk_stage.origin.x && desk_leg.origin.x < desk_stage.origin.x + 80.0);
    assert(desk_leg.origin.y > desk_stage.origin.y + desk_stage.size.height * 0.5);

    // Compact split (720x760 -> page_w < 780, >= 540 in standalone): still side-by-side
    var st = kui_brand_regions::standalone("br-compact");
    let st_base = kui_ui::eid_hash("br-compact");
    br_frame(st, ui, dl, 700.0, 760.0);
    let cmp_stage = ui.bounds_of(kui_brand_regions::key(st_base, "map-stage"));
    let cmp_list = ui.bounds_of(kui_brand_regions::key(st_base, "regions-scroll"));
    assert(cmp_list.origin.x > cmp_stage.origin.x + 100.0);

    // Stacked layout (<540px standalone): regions list stacks BELOW map stage
    br_frame(st, ui, dl, 480.0, 760.0);
    let stk_stage = ui.bounds_of(kui_brand_regions::key(st_base, "map-stage"));
    let stk_list = ui.bounds_of(kui_brand_regions::key(st_base, "regions-scroll"));
    assert(stk_stage.size.height >= 200.0);
    assert(stk_list.origin.y > stk_stage.origin.y + stk_stage.size.height - 2.0);

    // Mobile (390x760 with full AppShell): mobile drawer closed by default (<680px); opening reveals Northwind sidebar
    let resp_shell_base = kui_brand_regions::key(base, "shell");
    br_frame(s, ui, dl, 390.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Brand"));
    assert(kui_ui::drawlist_has_text(dl, "5.6k answers"));
    assert(kui_ui::drawlist_has_text(dl, "Chart config"));
    assert(!kui_ui::drawlist_has_text(dl, "New in Northwind"));
    assert(kui_ui::click_eid(ui, kui_brand_regions::key(resp_shell_base, "mobile-open")));
    br_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    br_frame(s, ui, dl, 390.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "New in Northwind"));
    // Close mobile drawer again before desktop/tablet checks
    s.shell().mobile_side_open = false;
    kui_ui::advance_test_clock(0.35);
    br_frame(s, ui, dl, 894.0, 680.0);

    // Dark mode + Chinese locale (894x680, matching Rust commercial_sdk_smoke)
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    br_frame(s, ui, dl, 894.0, 680.0);
    assert(kui_ui::drawlist_has_text(dl, "品牌洞察"));
    assert(kui_ui::drawlist_has_text(dl, "可见度"));
    assert(kui_ui::drawlist_has_text(dl, "地区"));
    assert(kui_ui::drawlist_has_text(dl, "地图配置"));
    assert(kui_ui::drawlist_has_text(dl, "自定义"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);
    ui.chinese = false;

    // Reduced motion: zoom viewBox snaps immediately on first frame
    ui.reduced_motion = true;
    var rm = kui_brand_regions::standalone("br-rm");
    br_frame(rm, ui, dl, 1000.0, 700.0);
    rm.set_zoom(kui_brand_regions::BrandMapZoom.Europe);
    kui_ui::advance_test_clock(0.016);
    br_frame(rm, ui, dl, 1000.0, 700.0);
    let eu_vb = kui_brand_regions::zoom_view_box(kui_brand_regions::BrandMapZoom.Europe);
    assert(abs(rm.last_vx - eu_vb[0]) < 0.01);
    assert(abs(rm.last_vw - eu_vb[2]) < 0.01);
    ui.reduced_motion = false;

    // Session isolation via `ui.preview_slot`: mutating slot 0 does NOT leak into slot 1
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    let dbase = kui_ui::eid_hash("brand-regions");
    assert(kui_ui::click_eid(ui0, kui_brand_regions::period_eid(dbase, kui_brand_regions::BrandRegionsPeriod.Days30)));
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    kui_ui::advance_test_clock(0.45);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    // Slot 0 switched to 30d (Mexico visibility drops below 60%); slot 1 remains at 7d (64.1%)
    assert(!kui_ui::drawlist_has_text(dl0, "64.1%"));
    assert(kui_ui::drawlist_has_text(dl1, "64.1%"));
}
