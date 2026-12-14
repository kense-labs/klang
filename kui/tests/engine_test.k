// Phase 1 Engine Unit Tests — color, geometry, motion, flexbox layout, SVG, hit-testing, focus policy, wasm JSON.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";

fn test_color_and_wcag_contrast() {
    let w = kgpui::white();
    let b = kgpui::black();
    assert(abs(kui_ui::contrast(w, b) - 21.0) < 0.05);
    assert(kui_ui::to_hex_rgb(kui_ui::rgb(0x245bc4)) == 0x245bc4);

    let parsed, ok = kui_ui::parse_hex("#b42318");
    assert(ok);
    assert(kui_ui::to_hex_rgb(parsed) == 0xb42318);

    let short_c, ok2 = kui_ui::parse_hex("#fff");
    assert(ok2);
    assert(kui_ui::to_hex_rgb(short_c) == 0xffffff);

    // Blend: 50% black over white = mid gray (official `kgpui::blend`)
    let mid = w.blend(b.opacity(0.5));
    let rg = kgpui::color_channels(mid);
    assert(abs(rg.r - 0.5) < 0.02 && abs(rg.a - 1.0) < 0.01);

    // Premultiplied mix_color
    let mx = kui_ui::mix_color(b, w, 0.25);
    assert(abs(kgpui::color_channels(mx).r - 0.25) < 0.02);
}

fn test_capsule_radius_clamping() {
    // DESIGN.md: Switch 42x24 track with radius.full (9999px) clamps to 12px.
    let c = kui_ui::clamp_radii(kui_ui::corners_all(9999.0), kui_ui::size2d(42.0, 24.0));
    assert(abs(c.top_left - 12.0) < 0.001);
    assert(abs(c.bottom_right - 12.0) < 0.001);

    // Standard 8px button keeps 8px on 100x44
    let b = kui_ui::clamp_radii(kui_ui::corners_all(8.0), kui_ui::size2d(100.0, 44.0));
    assert(abs(b.top_left - 8.0) < 0.001);
}

fn test_motion_springs_and_reduced_motion() {
    kui_ui::set_test_clock(true, 10.0);
    var s = kui_ui::slide_new(0.0);
    s.duration(1.0, 0.30, false);

    kui_ui::advance_test_clock(0.15);
    let mid, active = s.value(false);
    assert(active);
    assert(mid > 0.3 && mid < 0.99);

    kui_ui::advance_test_clock(1.0);
    let done_val, active2 = s.value(false);
    assert(!active2);
    assert(abs(done_val - 1.0) < 0.001);

    // Reduced motion snaps immediately
    s.duration(0.0, 0.30, true);
    let snapped, active3 = s.value(true);
    assert(!active3);
    assert(abs(snapped) < 0.001);

    // Sample inside the curves as well as at endpoints.
    assert(abs(kui_ui::standard_ease(0.25) - 0.76487) < 0.003);
    assert(abs(kui_ui::ease(0.25) - 0.82562) < 0.003);
    // pro_ease bounds
    assert(abs(kui_ui::pro_ease(0.0)) < 0.001);
    assert(abs(kui_ui::pro_ease(1.0) - 1.0) < 0.001);
    assert(kui_ui::pro_ease(0.5) > 0.7);
    kui_ui::set_test_clock(false, 0.0);
}

fn test_svg_parser_and_path_tessellation() {
    var dl = kui_ui::DrawList { .. };
    let svg = "<circle cx=\"12\" cy=\"12\" r=\"8\" fill=\"currentColor\"></circle><path d=\"M4 12 L20 12 M12 4 C16 8 16 16 12 20\" stroke=\"currentColor\" stroke-width=\"2\"></path>";
    kui_ui::render_svg_fragment(dl, svg, kui_ui::bounds(0.0, 0.0, 24.0, 24.0), 24.0, kgpui::black());
    assert(dl.vertices.len >= 30);
    assert(dl.tri_ranges.len >= 2);
}

fn test_flexbox_layout_and_focus_policy() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };

    fn build(u: kui_ui::Ui&) -> kui_ui::El {
        kui_ui::div(u)
            .size_full()
            .flex_col()
            .gap(16.0)
            .p(24.0)
            .bg(kgpui::white())
            .child(
                kui_ui::div(u)
                    .flex_row()
                    .gap(8.0)
                    .child(
                        kui_ui::div(u)
                            .id("btn-a")
                            .role(kgpui::Role.Button)
                            .aria_label("Save")
                            .tab_index(0)
                            .w(100.0)
                            .h(44.0)
                            .rounded(8.0)
                            .bg(kgpui::black())
                            .focus_ring(kgpui::black())
                            .text("Save")
                    )
                    .child(
                        kui_ui::div(u)
                            .id("btn-b")
                            .role(kgpui::Role.Button)
                            .aria_label("Cancel")
                            .tab_index(0)
                            .flex_1()
                            .h(44.0)
                            .rounded(8.0)
                            .border_1()
                            .border_color(kui_ui::rgb(0xe5e5e5))
                            .text("Cancel")
                    )
            )
    }

    // Frame 1: initial layout
    kui_ui::step_frame(ui, dl, 720.0, 420.0, build);
    let ba = ui.bounds_of(kui_ui::eid_hash("btn-a"));
    let bb = ui.bounds_of(kui_ui::eid_hash("btn-b"));
    assert(abs(ba.origin.x - 24.0) < 0.5);
    assert(abs(ba.origin.y - 24.0) < 0.5);
    assert(abs(ba.size.width - 100.0) < 0.5);
    assert(abs(ba.size.height - 44.0) < 0.5);
    // btn-b takes remaining width: 720 - 48 (padding) - 100 - 8 (gap) = 564
    assert(abs(bb.origin.x - 132.0) < 0.5);
    assert(abs(bb.size.width - 564.0) < 0.5);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Button) == 2);
    assert(kui_ui::drawlist_has_text(dl, "Save"));

    // Pointer click focuses btn-a WITHOUT drawing keyboard focus ring (DESIGN.md)
    assert(kui_ui::click_id(ui, "btn-a"));
    ui.begin_frame(720.0, 420.0, 1.0);
    let r2 = build(ui);
    kui_ui::finish_frame(ui, dl, r2.idx);
    assert(ui.was_clicked(kui_ui::eid_hash("btn-a")));
    assert(!ui.is_focus_visible(kui_ui::eid_hash("btn-a")));
    ui.clear_events();

    // Keyboard Tab moves focus to btn-b AND enables :focus-visible ring
    kui_ui::press_key(ui, "Tab");
    ui.begin_frame(720.0, 420.0, 1.0);
    let r3 = build(ui);
    kui_ui::finish_frame(ui, dl, r3.idx);
    assert(ui.is_focus_visible(kui_ui::eid_hash("btn-b")));
    ui.clear_events();

    // Verify WASM JSON export produces valid packet
    var jout: u8[>..] = [];
    kui_ui::drawlist_to_json(dl, jout);
    assert(find(jout, "\"Save\"") >= 0);
    assert(find(jout, "\"ops\":[") >= 0);

    // Verify official `kense-labs/KGPUI` Tree, Semantics, Scene & Spring integration
    assert(kui_ui::kg_tree.nodes.len >= 5);
    assert(kui_ui::kg_semantics.nodes.len >= 3);
    let sem_hit = kui_ui::semantic_hit(ui, 60.0, 44.0);
    assert(sem_hit.id == (kui_ui::eid_hash("btn-a") as i64));
    assert(kui_ui::paint_kgpui_scene(ui, 1.0));
    assert(kui_ui::kg_scene.commands.len >= 4);
}

fn test_official_kgpui_spring_and_unicode_wrap() {
    // Direct official `kgpui::Spring` physical step
    var m = kgpui::Motion { position: 0.0, velocity: 0.0 };
    assert(kui_ui::spring_step(220.0, 26.0, 1.0, m, 1.0, 0.12, false));
    assert(m.position > 0.3 && m.position < 1.2);

    // Multi-line paragraph wrap resolved by official `kgpui::Tree` + Unicode UAX #14 `line_breaks`
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    ui.begin_frame(200.0, 300.0, 1.0);
    let root = kui_ui::div(ui).w(200.0).h(300.0).flex_col().p(16.0)
        .child(kui_ui::text_el(ui, "Official kense-labs/KGPUI wraps long paragraphs automatically across multiple lines.").id("para").text_size(14.0).line_height(20.0));
    kui_ui::finish_frame(ui, dl, root.idx);
    let pb = ui.bounds_of(kui_ui::eid_hash("para"));
    assert(pb.size.height >= 60.0);
}

fn test_anonymous_scroll_panes_keep_independent_offsets() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    for pass in 0..3 {
        if pass == 1 {
            kui_ui::wheel_at(ui, 50.0, 30.0, -2.0);
            kui_ui::dispatch_events(ui);
        }
        ui.begin_frame(200.0, 100.0);
        let root = kui_ui::div(ui).id("panes").size_full().flex_row();
        for column in 0..2 {
            let pane = kui_ui::div(ui).w(100.0).h_full().flex_col().overflow_y_scroll();
            let body = kui_ui::div(ui).id(if column == 0 { "left" } else { "right" }).h(300.0).w_full().flex_none();
            if pass > 0 { let _ = body.child(kui_ui::div(ui).h(10.0)); }
            let _ = root.child(pane.child(body));
        }
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
        let expected: f32 = if pass == 0 { 0.0 } else { -64.0 };
        assert(ui.bounds_of(kui_ui::eid_hash("left")).origin.y == expected);
        assert(ui.bounds_of(kui_ui::eid_hash("right")).origin.y == 0.0);
    }
}

fn test_svg_inherits_opacity_for_fixed_and_current_colors() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    ui.begin_frame(100.0,100.0);
    let svg = "<rect x=\"1\" y=\"1\" width=\"8\" height=\"8\" fill=\"#ff0000\"/><rect x=\"12\" y=\"12\" width=\"8\" height=\"8\" fill=\"currentColor\"/>";
    let root = kui_ui::div(ui).size_full().opacity(0.4)
        .child(kui_ui::svg_el(ui,svg,24.0,24.0,kgpui::black().opacity(0.5)));
    kui_ui::finish_frame(ui,dl,root.idx);
    var red = false;
    var black = false;
    for v in dl.vertices {
        if v.r > 0.9 { assert(abs(v.a-0.4)<0.001); red = true; }
        else { assert(abs(v.a-0.2)<0.001); black = true; }
    }
    assert(red && black);
}
