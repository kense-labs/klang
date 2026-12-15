// Comprehensive unit, raster/overlay visual, motion, keyboard/focus, layout,
// and interaction parity tests for KUI `inspect-composer` (InspectComposer).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.inspect_composer;

fn ic_frame(
    st: kui_inspect_composer::InspectComposer&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.kg_mounted && ui.events.len > 0 {
        kui_ui::dispatch_events(ui);
    }
    ui.begin_frame(w, h);
    let el = st.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.kg_mounted && ui.events.len > 0 {
        kui_ui::dispatch_events(ui);
    }
    ui.begin_frame(w, h);
    let el = kui_inspect_composer::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_exact_text(dl: const kui_ui::DrawList&, needle: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < dl.texts.len {
        if dl.text_slice(dl.texts[i]) == needle { return true; }
        i += 1;
    }
    false
}

fn has_substr_text(dl: const kui_ui::DrawList&, needle: const u8[:]) -> bool {
    kui_ui::drawlist_has_text(dl, needle)
}

fn find_node_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i as i32; }
        i += 1;
    }
    -1
}

// 1. Direct port of Rust `mirrored_composer_homography_roundtrips_and_cycles_all_four_regions`
//    plus non-mirror, flat, and all 9 `hit_target_uv` regions.
fn test_mirrored_composer_homography_roundtrips_and_cycles_all_four_regions() {
    let tf = kui_inspect_composer::ctilt_new(false, true);
    let sx, sy = kui_inspect_composer::ctilt_project(tf, 210.0, 82.0);
    let u, v = kui_inspect_composer::ctilt_unproject(tf, sx, sy);
    assert(abs(u - 210.0) < 0.05 && abs(v - 82.0) < 0.05);

    // Non-mirror 3D tilt roundtrip
    let tf_nm = kui_inspect_composer::ctilt_new(false, false);
    let sx2, sy2 = kui_inspect_composer::ctilt_project(tf_nm, 120.0, 95.0);
    let u2, v2 = kui_inspect_composer::ctilt_unproject(tf_nm, sx2, sy2);
    assert(abs(u2 - 120.0) < 0.05 && abs(v2 - 95.0) < 0.05);

    // Flat roundtrip & scale
    let tf_flat = kui_inspect_composer::ctilt_new(true, false);
    assert(abs(kui_inspect_composer::ctilt_scale(tf_flat) - 1.0) < 0.001);
    assert(abs(kui_inspect_composer::ctilt_scale(tf) - 1.15) < 0.001);
    let sx3, sy3 = kui_inspect_composer::ctilt_project(tf_flat, 44.0, 77.0);
    let u3, v3 = kui_inspect_composer::ctilt_unproject(tf_flat, sx3, sy3);
    assert(abs(u3 - 44.0) < 0.001 && abs(v3 - 77.0) < 0.001);

    // Timeline cycles through all 4 regions
    let r0, rev0 = kui_inspect_composer::step_composer_timeline(true, 1600, 600, 200);
    assert(r0 == kui_inspect_composer::InspectComposerRegion.Message && abs(rev0 - 1.0) < 0.001);

    let r1, _ = kui_inspect_composer::step_composer_timeline(true, 1600, 600, 600 + 800);
    assert(r1 == kui_inspect_composer::InspectComposerRegion.Toolbar);

    let r2, _ = kui_inspect_composer::step_composer_timeline(true, 1600, 600, 600 + 2300 + 800);
    assert(r2 == kui_inspect_composer::InspectComposerRegion.Selector);

    let r3, _ = kui_inspect_composer::step_composer_timeline(true, 1600, 600, 600 + 4600 + 800);
    assert(r3 == kui_inspect_composer::InspectComposerRegion.SendFooter);

    let r_paused, rev_paused = kui_inspect_composer::step_composer_timeline(false, 1600, 600, 5000);
    assert(r_paused == kui_inspect_composer::InspectComposerRegion.Message && abs(rev_paused - 1.0) < 0.001);

    // All 9 hit_target_uv targets + out-of-bounds
    assert(kui_inspect_composer::hit_target_uv(-5.0, 20.0) == -1);
    assert(kui_inspect_composer::hit_target_uv(330.0, 20.0) == -1);
    assert(kui_inspect_composer::hit_target_uv(100.0, 150.0) == -1);
    assert(kui_inspect_composer::hit_target_uv(100.0, 30.0) == 0);   // Message
    assert(kui_inspect_composer::hit_target_uv(190.0, 80.0) == 1);   // Toolbar open space
    assert(kui_inspect_composer::hit_target_uv(90.0, 80.0) == 2);    // Selector
    assert(kui_inspect_composer::hit_target_uv(148.0, 120.0) == 3);  // SendFooter gap
    assert(kui_inspect_composer::hit_target_uv(20.0, 80.0) == 4);    // Attach +
    assert(kui_inspect_composer::hit_target_uv(260.0, 80.0) == 5);   // Voice Mic
    assert(kui_inspect_composer::hit_target_uv(295.0, 80.0) == 6);   // Send Button
    assert(kui_inspect_composer::hit_target_uv(80.0, 120.0) == 7);   // Folder Scope
    assert(kui_inspect_composer::hit_target_uv(220.0, 120.0) == 8);  // Connect Apps
}

// 2. Port of Rust `composer_plate_paints_selection_frame_and_red_spacing_guide`
//    verifying BOTH the cached 504x404 RGBA8 SDF base plate AND the masked overlay tris.
fn test_composer_plate_paints_selection_frame_and_red_spacing_guide() {
    // 2a. Cached 504x404 RGBA8 SDF base plate (has_above=true vs has_above=false, mirror=true vs false)
    var px_with_above: u8[>..] = [];
    kui_inspect_composer::rasterize_base_plate(true, true, false, true, px_with_above);
    assert(px_with_above.len == 504 * 404 * 4);

    // Foreground write card center (flat, mirror=false: ox=58, oy=150 -> u=160, v=50 -> sx=218, sy=200)
    let fg_idx = (200 * 504 + 218) * 4;
    assert(px_with_above[fg_idx + 3] > 200);
    // Dark mode card fill is rgb(28, 28, 31)
    assert(px_with_above[fg_idx] >= 24 && px_with_above[fg_idx] <= 34);
    assert(px_with_above[fg_idx + 2] >= 27 && px_with_above[fg_idx + 2] <= 37);

    // Predecessor composer shell pixel above foreground (av=115 -> v = 115 - 162 = -47 -> sy = 103, sx = 200)
    let ab_idx = (103 * 504 + 200) * 4;
    assert(px_with_above[ab_idx + 3] > 20);

    // Without above predecessor (`has_above = false`), that exact pixel is transparent
    var px_no_above: u8[>..] = [];
    kui_inspect_composer::rasterize_base_plate(true, false, false, true, px_no_above);
    assert(px_no_above[ab_idx + 3] == 0);

    // True `stage_mask_alpha` edge fade:
    // For mirror=false, right edge (x=500, y=200) fades to alpha 0
    assert(px_with_above[(200 * 504 + 500) * 4 + 3] == 0);
    // For mirror=true, left edge (x=4, y=200) fades to alpha 0
    var px_mirror: u8[>..] = [];
    kui_inspect_composer::rasterize_base_plate(false, true, true, false, px_mirror);
    assert(px_mirror[(200 * 504 + 4) * 4 + 3] == 0);

    // 2b. Overlay geometry for Toolbar (`flat=true, mirror=false, dark=true, reveal=1.0`)
    let rb = kui_inspect_composer::region_box(kui_inspect_composer::InspectComposerRegion.Toolbar, false);
    let tf = kui_inspect_composer::ctilt_new(true, false);
    var dl = kui_ui::DrawList { .. };
    kui_inspect_composer::build_overlay_tris(
        dl, tf, true, false,
        rb.fx, rb.fy, rb.fw, rb.fh, rb.pad_px,
        rb.guide_x, rb.guide_y0, rb.guide_y1, 1.0,
    );
    assert(dl.vertices.len > 100);

    // Blue selection line near x = 58 + 180 = 238, y = 150 + 58 = 208
    var found_blue_top = false;
    // Red spacing guide top T-cap near x = 58 + 14 = 72, y = 150 + 54 = 204
    var found_red_cap = false;
    // Red dashed stem & bottom T-cap near x = 72, y = 150 + 68 = 218
    var found_red_bot = false;
    // Ensure NO 0.08 low-alpha solid blue fill tint quads exist
    var min_blue_strip_alpha: f32 = 1.0;

    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let vt = dl.vertices[vi];
        if vt.b - vt.r > 0.35 && vt.a > 0.05 {
            if abs(vt.x - 238.0) < 14.0 && abs(vt.y - 208.0) < 2.0 && vt.a > 0.6 {
                found_blue_top = true;
            }
            if abs(vt.x - 180.0) < 40.0 && vt.y > 209.0 && vt.y < 217.0 {
                if vt.a < min_blue_strip_alpha { min_blue_strip_alpha = vt.a; }
            }
        }
        if vt.r - vt.b > 0.5 && vt.a > 0.5 {
            if abs(vt.x - 72.0) <= 4.0 && abs(vt.y - 204.0) < 1.5 {
                found_red_cap = true;
            }
            if abs(vt.x - 72.0) <= 4.0 && abs(vt.y - 218.0) < 1.5 {
                found_red_bot = true;
            }
        }
        vi += 1;
    }
    assert(found_blue_top);
    assert(found_red_cap);
    assert(found_red_bot);
    // Diagonal hatch in dark mode has alpha ~0.30 (well above old 0.08 solid tint!)
    assert(min_blue_strip_alpha > 0.20);

    // 2c. Progressive red guide animation:
    //     at reveal = 0.40 (below 0.42 threshold), zero red vertices;
    //     at reveal = 0.50, guide_alpha is intermediate so max red Y is strictly between 205 and 216.
    var dl_early = kui_ui::DrawList { .. };
    kui_inspect_composer::build_overlay_tris(
        dl_early, tf, true, false,
        rb.fx, rb.fy, rb.fw, rb.fh, rb.pad_px,
        rb.guide_x, rb.guide_y0, rb.guide_y1, 0.40,
    );
    var early_red: i64 = 0;
    var evi: i64 = 0;
    while evi < dl_early.vertices.len {
        let vt = dl_early.vertices[evi];
        if vt.r - vt.b > 0.5 && vt.a > 0.05 { early_red += 1; }
        evi += 1;
    }
    assert(early_red == 0);

    var dl_partial = kui_ui::DrawList { .. };
    kui_inspect_composer::build_overlay_tris(
        dl_partial, tf, true, false,
        rb.fx, rb.fy, rb.fw, rb.fh, rb.pad_px,
        rb.guide_x, rb.guide_y0, rb.guide_y1, 0.50,
    );
    var max_red_y: f32 = 0.0;
    var pvi: i64 = 0;
    while pvi < dl_partial.vertices.len {
        let vt = dl_partial.vertices[pvi];
        if vt.r - vt.b > 0.5 && vt.a > 0.05 {
            if vt.y > max_red_y { max_red_y = vt.y; }
        }
        pvi += 1;
    }
    assert(max_red_y > 205.0 && max_red_y < 216.0);
}

// 3. Direct port of Rust `hovering_toolbar_and_footer_subregions_glides_inspector_and_resumes_tour`
fn test_hovering_toolbar_and_footer_subregions_glides_inspector_and_resumes_tour() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var comp = kui_inspect_composer::new("test-inspect-composer")
        .with_flat(true)
        .with_mirror(false)
        .with_delay(300)
        .with_hold(500);

    ic_frame(comp, ui, dl, 600.0, 480.0);

    let base = kui_ui::eid_hash("test-inspect-composer");
    let scene_id = kui_ui::eid_child(base, "scene");
    let hb = ui.bounds_of(scene_id);
    assert(abs(hb.size.width - 504.0) < 0.5);
    assert(abs(hb.size.height - 404.0) < 0.5);

    let tf = kui_inspect_composer::ctilt_new(true, false);
    let send_sx, send_sy = kui_inspect_composer::ctilt_project(tf, 295.0, 80.0);
    let apps_sx, apps_sy = kui_inspect_composer::ctilt_project(tf, 220.0, 120.0);
    let send_x = hb.origin.x + send_sx;
    let send_y = hb.origin.y + send_sy;
    let apps_x = hb.origin.x + apps_sx;
    let apps_y = hb.origin.y + apps_sy;
    let out_x = hb.origin.x + 4.0;
    let out_y = hb.origin.y + 4.0;

    // Hover over circular Send button (`u = 295, v = 80` -> target 6)
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: send_x, y: send_y, .. }, "");
    ic_frame(comp, ui, dl, 600.0, 480.0);

    kui_ui::advance_test_clock(0.32);
    ic_frame(comp, ui, dl, 600.0, 480.0);

    assert(comp.manual_target == 6);
    let fx_val, _ = comp.fx_slide.value(false);
    let fw_val, _ = comp.fw_slide.value(false);
    assert(abs(fx_val - 278.0) < 4.0);
    assert(abs(fw_val - 34.0) < 4.0);
    assert(has_exact_text(dl, "Send Button"));

    // Click on Connect Apps chip (`u = 220, v = 120` -> target 8) to pin
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: apps_x, y: apps_y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: apps_x, y: apps_y, button: 1, clicks: 1, .. }, "");
    ic_frame(comp, ui, dl, 600.0, 480.0);

    assert(comp.pinned_target == 8);
    let preg, has_preg = comp.pinned_region();
    assert(has_preg && preg == kui_inspect_composer::InspectComposerRegion.SendFooter);
    // pro_swap_label starts its 180ms glide transition on label change
    assert(ui.needs_redraw);

    // Verify press_slide moved toward 1.0 with 0.08s duration and swapped label glided in
    kui_ui::advance_test_clock(0.05);
    ic_frame(comp, ui, dl, 600.0, 480.0);
    assert(has_exact_text(dl, "Connect Apps •"));
    let p_down, _ = comp.press_slide.value(false);
    assert(p_down > 0.5);

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: apps_x, y: apps_y, button: 1, clicks: 1, .. }, "");
    ic_frame(comp, ui, dl, 600.0, 480.0);
    kui_ui::advance_test_clock(0.20);
    ic_frame(comp, ui, dl, 600.0, 480.0);
    let p_up, _ = comp.press_slide.value(false);
    assert(p_up < 0.08);

    // Click again to unpin and move off composer to empty stage space -> resets clock & resumes tour
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: apps_x, y: apps_y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: out_x, y: out_y, .. }, "");
    ic_frame(comp, ui, dl, 600.0, 480.0);

    assert(comp.manual_target == -1);
    assert(comp.pinned_target == -1);
    let _, has_preg2 = comp.pinned_region();
    assert(!has_preg2);
    // Clock was reset on unpin / hover-off-composer
    assert(abs(comp.clock_start - kui_ui::now_secs()) < 0.001);

    kui_ui::advance_test_clock(0.60);
    ic_frame(comp, ui, dl, 600.0, 480.0);
    let fw_resumed, _ = comp.fw_slide.value(false);
    assert(abs(fw_resumed - 320.0) < 4.0);

    // Check emitted PinRegion events (pin then unpin)
    let evs = comp.events();
    assert(evs.len == 2);
    let ev0_ok = match evs[0] {
        PinRegion pr => pr.has_region && pr.region == kui_inspect_composer::InspectComposerRegion.SendFooter,
        _ => false,
    };
    let ev1_ok = match evs[1] {
        PinRegion pr => !pr.has_region,
        _ => false,
    };
    assert(ev0_ok && ev1_ok);
}

// 4. Keyboard navigation (`Down`/`Right`/`Up`/`Left`/`Return`/`Space`/`Escape`) gated by focus + focus-visible ring
fn test_keyboard_navigation_and_focus_gating() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var comp = kui_inspect_composer::new("kb-composer");
    ic_frame(comp, ui, dl, 1280.0, 800.0);

    let base = kui_ui::eid_hash("kb-composer");
    // Root must be tab-focusable with Role.Image
    let root_idx = find_node_eid(ui, base);
    assert(root_idx >= 0);
    assert(ui.nodes[root_idx].style.tab_index == 0);
    assert(ui.nodes[root_idx].style.role == kgpui::Role.Image);

    // UNFOCUSED: all keyboard keys MUST be ignored
    assert(!ui.is_focused(base));
    kui_ui::press_key(ui, "Down");
    kui_ui::press_key(ui, "Right");
    kui_ui::press_key(ui, "Return");
    kui_ui::press_key(ui, "Space");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == -1);
    assert(comp.is_playing());
    assert(comp.events().len == 0);

    // Focus via Tab -> focus-visible border (`rounded(14.0)` + `p.focus`) appears
    kui_ui::press_key(ui, "Tab");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(ui.is_focused(base));
    assert(ui.is_focus_visible(base));
    let root_idx2 = find_node_eid(ui, base);
    assert(abs(ui.nodes[root_idx2].style.corners.top_left - 14.0) < 0.01);
    assert(!ui.nodes[root_idx2].style.border_color.is_transparent());

    // Down -> pins target 1 (Toolbar)
    kui_ui::press_key(ui, "Down");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == 1);
    let r_dn, has_dn = comp.pinned_region();
    assert(has_dn && r_dn == kui_inspect_composer::InspectComposerRegion.Toolbar);

    // Right -> pins target 2 (Selector)
    kui_ui::press_key(ui, "Right");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == 2);
    let r_rt, _ = comp.pinned_region();
    assert(r_rt == kui_inspect_composer::InspectComposerRegion.Selector);

    // Up -> pins target 1 (Toolbar)
    kui_ui::press_key(ui, "Up");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == 1);

    // Left -> pins target 0 (Message)
    kui_ui::press_key(ui, "Left");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == 0);

    // Left from 0 wraps to target 8 (Connect Apps / SendFooter)
    kui_ui::press_key(ui, "Left");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == 8);

    // Return toggles playing -> false
    kui_ui::advance_test_clock(1.0);
    kui_ui::press_key(ui, "Return");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(!comp.is_playing());
    assert(abs(comp.clock_start - kui_ui::now_secs()) < 0.001);

    // Space toggles playing -> true
    kui_ui::advance_test_clock(0.5);
    kui_ui::press_key(ui, "Space");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.is_playing());

    // Escape unpins & resets clock
    kui_ui::advance_test_clock(0.5);
    kui_ui::press_key(ui, "Escape");
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(comp.pinned_target == -1);
    let _, has_esc = comp.pinned_region();
    assert(!has_esc);
    assert(abs(comp.clock_start - kui_ui::now_secs()) < 0.001);

    // Verify events recorded (5 PinRegion + 2 PlayingChanged + 1 unpin PinRegion = 8)
    let evs = comp.events();
    assert(evs.len == 8);
    let p_ev_ok = match evs[5] {
        PlayingChanged pc => !pc.playing,
        _ => false,
    };
    let p_ev2_ok = match evs[6] {
        PlayingChanged pc => pc.playing,
        _ => false,
    };
    assert(p_ev_ok && p_ev2_ok);
}

// 5. Builders, runtime methods, custom message/above/mode, loading, empty, mirror, flat, dark, Chinese
fn test_states_builders_custom_copy_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var comp = kui_inspect_composer::new("custom-comp")
        .with_message("Draft the Q4 launch memo")
        .with_above("Collect customer quotes")
        .with_mode("Review")
        .with_playing(false)
        .with_hold(200)
        .with_delay(150)
        .with_mirror(false)
        .with_flat(false);

    assert(!comp.is_playing());
    assert(comp.hold_ms == 400);
    assert(comp.delay_ms == 150);
    assert(!comp.is_mirror());
    assert(!comp.is_flat());
    assert(!comp.is_loading());
    assert(!comp.is_empty());

    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(has_exact_text(dl, "Draft the Q4 launch memo"));
    assert(has_exact_text(dl, "Collect customer quotes"));
    assert(has_exact_text(dl, "Review"));
    assert(!has_exact_text(dl, "Ask the agents to ship the new pricing page"));
    assert(!has_exact_text(dl, "Auto"));

    // Verify with_flat(true) builder
    var flat_comp = kui_inspect_composer::new("flat-comp")
        .with_message("Flat prompt copy")
        .with_flat(true);
    assert(flat_comp.is_flat());
    ic_frame(flat_comp, ui, dl, 1280.0, 800.0);
    assert(has_exact_text(dl, "Flat prompt copy"));

    // Clear above message (`with_above(false)`) -> predecessor text is NOT rendered
    var no_above = kui_inspect_composer::new("no-above-comp")
        .with_message("Only foreground prompt")
        .with_above(false);
    ic_frame(no_above, ui, dl, 1280.0, 800.0);
    assert(has_exact_text(dl, "Only foreground prompt"));
    assert(!has_substr_text(dl, "Summarize the pricing research"));

    // Runtime setters & events
    comp.clear_events();
    comp.set_playing(true);
    assert(comp.is_playing());
    comp.set_pinned_region(kui_inspect_composer::InspectComposerRegion.Selector);
    let r_set, has_set = comp.pinned_region();
    assert(has_set && r_set == kui_inspect_composer::InspectComposerRegion.Selector);
    comp.set_pinned_region(false);
    let _, has_cleared = comp.pinned_region();
    assert(!has_cleared);
    assert(comp.events().len == 3);

    // Loading state: 300px rounded(16) card with 3 shimmer skeleton bars + RAF
    comp.set_loading(true);
    assert(comp.is_loading());
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    let load_id = kui_ui::eid_child(kui_ui::eid_hash("custom-comp"), "loading");
    let load_idx = find_node_eid(ui, load_id);
    assert(load_idx >= 0);
    assert(abs(ui.bounds_of(load_id).size.height - 404.0) < 0.5);
    assert(ui.needs_redraw);
    assert(!has_exact_text(dl, "Draft the Q4 launch memo"));

    // Empty state: ProIcon.NewChat + localized copy
    comp.set_loading(false);
    comp.set_empty(true);
    assert(comp.is_empty());
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    let empty_id = kui_ui::eid_child(kui_ui::eid_hash("custom-comp"), "empty");
    assert(find_node_eid(ui, empty_id) >= 0);
    assert(has_exact_text(dl, "No composer to inspect"));
    assert(has_exact_text(dl, "Provide a prompt message to render the composer inspection scene."));

    // Chinese i18n (empty + default scene)
    ui.chinese = true;
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(has_exact_text(dl, "暂无可检视的输入框"));

    var zh_comp = kui_inspect_composer::new("zh-comp").with_playing(false);
    ic_frame(zh_comp, ui, dl, 1280.0, 800.0);
    assert(has_exact_text(dl, "让智能体团队构建并上线全新定价页面"));
    assert(has_exact_text(dl, "自动"));
    assert(has_exact_text(dl, "在文件夹中协作"));
    assert(has_exact_text(dl, "连接应用"));
    assert(has_exact_text(dl, "输入框"));

    // Dark mode renders cleanly
    ui.chinese = false;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ic_frame(zh_comp, ui, dl, 1280.0, 800.0);
    assert(dl.rasters.len == 1);
    assert(dl.vertices.len > 50);
    kui::reset_theme();
}

// 6. Reduced motion (`kui::disabled_motion()` AND `ui.reduced_motion`)
fn test_reduced_motion_honors_both_theme_and_ui_flags() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // 6a. Theme global `reduced_motion = true` (`kui::disabled_motion()`) even when `ui.reduced_motion == false`
    kui::theme_global_mut().reduced_motion = true;
    ui.reduced_motion = false;

    var comp = kui_inspect_composer::new("rm-theme");
    kui_ui::advance_test_clock(3.0);
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(!ui.needs_redraw);
    assert(has_exact_text(dl, "Message"));

    // Loading state under `disabled_motion()` also does not burn RAF
    comp.set_loading(true);
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(!ui.needs_redraw);

    // 6b. `ui.reduced_motion = true` with theme `reduced_motion = false`
    kui::theme_global_mut().reduced_motion = false;
    ui.reduced_motion = true;
    comp.set_loading(false);
    kui_ui::advance_test_clock(2.0);
    ic_frame(comp, ui, dl, 1280.0, 800.0);
    assert(!ui.needs_redraw);
    assert(has_exact_text(dl, "Message"));

    kui::reset_theme();
}

// 7. Desktop 1280 & mobile 390 layout + demo session isolation (`previews[16]`)
fn test_desktop_mobile_layout_and_demo_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // Session 0 (Desktop 1280x800)
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    kui::init(ui0);
    demo_frame(ui0, dl0, 1280.0, 800.0);

    let base = kui_ui::eid_hash("inspect-composer");
    let scene_id = kui_ui::eid_child(base, "scene");
    let rb_desk = ui0.bounds_of(base);
    let sb_desk = ui0.bounds_of(scene_id);
    assert(abs(rb_desk.size.width - 1280.0) < 0.5);
    assert(rb_desk.size.height >= 404.0);
    assert(abs(sb_desk.size.width - 504.0) < 0.5);
    assert(abs(sb_desk.size.height - 404.0) < 0.5);
    assert(abs(sb_desk.origin.x - (1280.0 - 504.0) * 0.5) < 1.5);
    // Confirm demo() has NO extra rounded(16) outer card wrapper (root is `base`)
    let base_node = find_node_eid(ui0, base);
    assert(base_node >= 0);
    assert(ui0.nodes[base_node].parent == ui0.root_node);
    assert(dl0.rasters.len == 1);

    // Pin target in session 0 via keyboard
    ui0.set_focus(base, true);
    kui_ui::press_key(ui0, "Down");
    demo_frame(ui0, dl0, 1280.0, 800.0);
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui0, dl0, 1280.0, 800.0);
    assert(has_exact_text(dl0, "Toolbar •"));

    // Session 1 (Mobile 390x844, preview_slot = 1) must be completely isolated from session 0
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui1.preview_slot = 1;
    kui::init(ui1);
    demo_frame(ui1, dl1, 390.0, 844.0);

    let rb_mob = ui1.bounds_of(base);
    let sb_mob = ui1.bounds_of(scene_id);
    assert(abs(rb_mob.size.width - 390.0) < 0.5);
    assert(abs(sb_mob.size.width - 504.0) < 0.5);
    assert(abs(sb_mob.size.height - 404.0) < 0.5);
    // Session 1 starts unpinned on Message (not Toolbar • from session 0!)
    assert(has_exact_text(dl1, "Message"));
    assert(!has_exact_text(dl1, "Toolbar •"));
}

fn main() {
    test_mirrored_composer_homography_roundtrips_and_cycles_all_four_regions();
    test_composer_plate_paints_selection_frame_and_red_spacing_guide();
    test_hovering_toolbar_and_footer_subregions_glides_inspector_and_resumes_tour();
    test_keyboard_navigation_and_focus_gating();
    test_states_builders_custom_copy_and_i18n();
    test_reduced_motion_honors_both_theme_and_ui_flags();
    test_desktop_mobile_layout_and_demo_session_isolation();
    print("ALL inspect_composer parity tests passed!\n");
}
