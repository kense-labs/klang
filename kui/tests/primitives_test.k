// Phase 3 Primitives, ProChrome, AppShell, and Flagship Button Unit Tests.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";

fn test_icons_glyphs_brands_emojis_flags() {
    assert(kui::pro_icon_svg(kui::ProIcon.Search).len > 40);
    assert(kui::pro_icon_svg(kui::ProIcon.SidebarLeft).len > 40);
    assert(kui::glyph_svg(kui::Glyph.Check).len > 20);
    assert(kui::glyph_svg(kui::Glyph.Rocket).len > 20);
    assert(kui::brand_mark_svg(kui::BrandMark.Linear).len > 50);
    // Kense has a solid diagonal silhouette and blue tips above the stem.
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::init(ui);
    ui.begin_frame(100.0,100.0);
    let mark = kui::brand_mark_el(ui,kui::BrandMark.Kense,100.0,kgpui::white());
    kui_ui::finish_frame(ui,dl,mark.idx);
    var tip = false;
    var stem = false;
    for v in dl.vertices {
        if v.b > 0.9 && v.r < 0.5 && v.y < 22.0 && v.x > 37.0 { tip = true; }
        if v.r > 0.9 && v.x < 18.0 && v.y > 80.0 { stem = true; }
    }
    assert(tip && stem);

    // 1,870 bilingual emoji entries loaded from embedded TSV
    assert(kui::emoji_count() >= 1800);
    let hits = kui::search_emojis("Grinning", -1, 10);
    assert(hits.len >= 1);
    let zh_hits = kui::search_emojis("笑脸", -1, 10);
    assert(zh_hits.len >= 1);

    // 49 embedded country flag SVGs
    assert(kui::phone_flag_svg("US").len > 50);
    assert(kui::phone_flag_svg("CN").len > 50);
    assert(kui::phone_flag_svg("JP").len > 50);
}

fn test_oklab_currency_and_calendar_math() {
    let m = kui::oklab_mix(kgpui::black(), kgpui::white(), 0.5);
    assert(m.l > 0.25 && m.l < 0.75);

    assert(kui::format_money(1234.5, "USD", "en-US") == "$1,234.50");
    assert(kui::format_money(5000.0, "JPY", "ja-JP") == "¥5,000");

    assert(kui::is_leap_year(2024));
    assert(!kui::is_leap_year(2026));
    assert(kui::days_in_month(2024, 2) == 29);
    assert(kui::days_in_month(2026, 2) == 28);
    let d = kui::CivilDate { year: 2026, month: 11, day: 5 };
    assert(kui::format_iso_date(d) == "2026-11-05");
}

fn test_plot_monotone_cubic_spline_and_render() {
    let vals: f32[4] = [0.0, 10.0, 10.0, 20.0];
    // Monotone cubic must never overshoot the plateau [10, 10]
    let mid = kui::smooth_at(vals, 0.5);
    assert(abs(mid - 10.0) < 0.01);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    let samples: kui::Sample[4] = [
        kui::sample_new("Mon", 12.0),
        kui::sample_new("Tue", 18.0),
        kui::sample_new("Wed", 14.0),
        kui::sample_new("Thu", 24.0),
    ];
    ui.begin_frame(720.0, 420.0, 1.0);
    let root = kui_ui::div(ui).size_full().flex_col().gap(8.0)
        .child(kui::render_plot(ui, "p-bar", kui::PlotKind.Bar, "Bar", samples))
        .child(kui::render_plot(ui, "p-line", kui::PlotKind.Line, "Line", samples))
        .child(kui::render_plot(ui, "p-donut", kui::PlotKind.Donut, "Donut", samples));
    kui_ui::finish_frame(ui, dl, root.idx);
    assert(dl.vertices.len > 100);
    assert(kui_ui::drawlist_has_text(dl, "Bar"));
}

fn test_button_variants_sizes_and_inert_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var clicks: i64 = 0;
    var disabled_clicks: i64 = 0;
    var loading_clicks: i64 = 0;

    fn render_btns(u: kui_ui::Ui&) -> kui_ui::El {
        let b1, c1 = kui::button("save").primary().label("Save").render(u);
        if c1 { clicks += 1; }
        let b2, c2 = kui::button("del").danger().with_size(kui::Size.Sm).label("Delete").disabled(true).render(u);
        if c2 { disabled_clicks += 1; }
        let b3, c3 = kui::button("busy").secondary().with_size(kui::Size.Lg).label("Sync").loading(true).render(u);
        if c3 { loading_clicks += 1; }
        kui_ui::div(u).size_full().flex_row().items_start().gap(8.0).p(16.0).child(b1).child(b2).child(b3)
    }

    // Frame 1: measure layout heights (Sm=36, Md=44, Lg=50)
    kui_ui::step_frame(ui, dl, 720.0, 200.0, render_btns);
    assert(abs(ui.bounds_of(kui_ui::eid_hash("save")).size.height - 44.0) < 0.5);
    assert(abs(ui.bounds_of(kui_ui::eid_hash("del")).size.height - 36.0) < 0.5);
    assert(abs(ui.bounds_of(kui_ui::eid_hash("busy")).size.height - 50.0) < 0.5);
    // Rust Visual keeps the accessible name while the spinner replaces lettering.
    assert(!kui_ui::drawlist_has_text(dl, "Sync") && dl.vertices.len > 20);
    let busy = kui_ui::find_node_by_aria_label(ui, "Sync");
    assert(busy >= 0 && ui.nodes[busy].style.busy);

    // Click primary -> fires!
    assert(kui_ui::click_id(ui, "save"));
    kui_ui::step_frame(ui, dl, 720.0, 200.0, render_btns);
    assert(clicks == 1);

    // Click disabled -> stays inert!
    kui_ui::click_id(ui, "del");
    kui_ui::step_frame(ui, dl, 720.0, 200.0, render_btns);
    assert(disabled_clicks == 0);

    // Click loading -> stays inert!
    kui_ui::click_id(ui, "busy");
    kui_ui::step_frame(ui, dl, 720.0, 200.0, render_btns);
    assert(loading_clicks == 0);
}

fn test_editor_typing_and_backspace() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    var ed = kui::editor_new("name-input", kui::InputMode.Single, "Project name");

    ui.begin_frame(400.0, 100.0, 1.0);
    let e0, _ = ed.render_editor(ui);
    kui_ui::finish_frame(ui, dl, e0.idx);
    ui.clear_events();

    // Focus and type "KUI!" then backspace once -> "KUI"
    ui.set_focus(ed.id, false);
    kui_ui::type_text(ui, "KUI!");
    kui_ui::press_key(ui, "Backspace");
    ui.begin_frame(400.0, 100.0, 1.0);
    let e1, ev = ed.render_editor(ui);
    kui_ui::finish_frame(ui, dl, e1.idx);
    assert(ev == kui::EditEvent.Changed);
    assert(ed.text_value() == "KUI");
}
