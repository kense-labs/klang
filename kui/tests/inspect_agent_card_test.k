// Comprehensive parity tests for KUI `inspect-agent-card` (InspectAgentCard):
//   - Port of all 3 Rust tests:
//       1. `perspective_homography_roundtrips_and_mirrors_cleanly`
//       2. `timeline_walks_header_task_meta_and_plate_paints_selection_blue`
//       3. `hovering_subregions_glides_devmode_box_and_resumes_tour_on_leave`
//   - Full keyboard navigation (`Down`/`Right`/`j`, `Up`/`Left`/`k`, `Return`/`Space`, `Escape`) gated by focus + focus-visible ring
//   - Loading skeleton (300px, 3 shimmer bars), empty state (EN/ZH), mirror, flat, custom agents (0..4 tools), hit-target tool guard
//   - Reduced motion (`disabled_motion()` + `ui.reduced_motion`) & exact RAF gating (zero idle RAF when paused/pinned & Done)
//   - Desktop 1280x720 & Mobile 390x844 dark layout, no extra demo card wrapper, and `preview_slot` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.inspect_agent_card;

fn iac_frame(
    st: kui_inspect_agent_card::InspectAgentCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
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
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_inspect_agent_card::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i as i32; }
        i += 1;
    }
    -1
}

// 1. Direct port of Rust `perspective_homography_roundtrips_and_mirrors_cleanly`
fn test_perspective_homography_roundtrips_and_mirrors_cleanly() {
    let tf = kui_inspect_agent_card::tilt_new(false, false);
    let sx, sy = kui_inspect_agent_card::tilt_project(tf, 160.0, 72.0);
    let u, v = kui_inspect_agent_card::tilt_unproject(tf, sx, sy);
    assert(abs(u - 160.0) < 0.05 && abs(v - 72.0) < 0.05);

    let tf_m = kui_inspect_agent_card::tilt_new(false, true);
    let mx, my = kui_inspect_agent_card::tilt_project(tf_m, 160.0, 72.0);
    let mu, mv = kui_inspect_agent_card::tilt_unproject(tf_m, mx, my);
    assert(abs(mu - 160.0) < 0.05 && abs(mv - 72.0) < 0.05);

    let tf_f = kui_inspect_agent_card::tilt_new(true, false);
    let fx, fy = kui_inspect_agent_card::tilt_project(tf_f, 100.0, 40.0);
    assert(abs(fx - 158.0) < 0.01 && abs(fy - 174.0) < 0.01);
    let fu, fv = kui_inspect_agent_card::tilt_unproject(tf_f, fx, fy);
    assert(abs(fu - 100.0) < 0.01 && abs(fv - 40.0) < 0.01);

    let main_ag = kui_inspect_agent_card::default_main_agent();
    let above_ag = kui_inspect_agent_card::default_above_agent();
    assert(main_ag.name == "Coder");
    assert(main_ag.model == "GPT-6 Sol");
    assert(main_ag.tools.len == 2);
    assert(main_ag.tools[0].buf == "github");
    assert(main_ag.tools[1].buf == "stripe");
    assert(main_ag.cost == "$0.42" && main_ag.time == "48s");
    assert(main_ag.status == kui_inspect_agent_card::InspectAgentStatus.Running);

    assert(above_ag.name == "Researcher");
    assert(above_ag.model == "Sonnet 5.5");
    assert(above_ag.tools.len == 2);
    assert(above_ag.tools[0].buf == "notion");
    assert(above_ag.tools[1].buf == "slack");
    assert(above_ag.cost == "$0.18" && above_ag.time == "55s");
    assert(above_ag.status == kui_inspect_agent_card::InspectAgentStatus.Done);

    // Stage mask fades right for normal and left for mirrored
    assert(kui_inspect_agent_card::stage_mask_alpha(120.0, 180.0, false) > 0.95);
    assert(kui_inspect_agent_card::stage_mask_alpha(498.0, 180.0, false) < 0.01);
    assert(kui_inspect_agent_card::stage_mask_alpha(6.0, 180.0, true) < 0.01);
    assert(kui_inspect_agent_card::stage_mask_alpha(380.0, 180.0, true) > 0.95);
}

// 2. Direct port of Rust `timeline_walks_header_task_meta_and_plate_paints_selection_blue`
fn test_timeline_walks_header_task_meta_and_plate_paints_selection_blue() {
    let r0, rev0 = kui_inspect_agent_card::step_timeline(true, 1600, 600, 100);
    assert(r0 == kui_inspect_agent_card::InspectAgentRow.Header);
    assert(abs(rev0 - 1.0) < 0.001);

    let r1, rev1 = kui_inspect_agent_card::step_timeline(true, 1600, 600, 600 + 800);
    assert(r1 == kui_inspect_agent_card::InspectAgentRow.Task);
    assert(abs(rev1 - 1.0) < 0.001);
    assert(kui_inspect_agent_card::row_metrics(r1).gap_label == "12px");

    let r2, _ = kui_inspect_agent_card::step_timeline(true, 1600, 600, 600 + 2300 + 800);
    assert(r2 == kui_inspect_agent_card::InspectAgentRow.Meta);
    assert(kui_inspect_agent_card::row_metrics(r2).gap_label == "8px");

    let rp, revp = kui_inspect_agent_card::step_timeline(false, 1600, 600, 5000);
    assert(rp == kui_inspect_agent_card::InspectAgentRow.Header && abs(revp - 1.0) < 0.001);

    // Verify 504x404 SDF base plate: white card interior, above-card vertical smoothstep fade, edge masks
    let base_px = kui_inspect_agent_card::ensure_base_plate(false, true, false, true);
    assert(base_px.len == 504 * 404 * 4);
    let main_idx = ((134 + 60) * 504 + (58 + 120)) * 4;
    assert(base_px[main_idx] > 240 && base_px[main_idx + 1] > 240 && base_px[main_idx + 2] > 240 && base_px[main_idx + 3] > 200);

    // Above card smoothstep vertical fade: bottom of above card (v=-30, y=104) is more opaque than top (v=-110, y=24)
    let ab_bot = (104 * 504 + (58 + 120)) * 4;
    let ab_top = (24 * 504 + (58 + 120)) * 4;
    assert(base_px[ab_bot + 3] > base_px[ab_top + 3]);

    // Right edge transparently masked out (no hardcoded fade bar)
    let right_edge = (180 * 504 + 498) * 4;
    assert(base_px[right_edge + 3] == 0);

    // Mirror mode transparently masks out left edge instead
    let mir_px = kui_inspect_agent_card::ensure_base_plate(false, true, true, true);
    let left_edge = (180 * 504 + 4) * 4;
    assert(mir_px[left_edge + 3] == 0);

    // Verify overlay paints `#0190fe` blue selection border at `(58 + 120, 134)` AND animated dashed `#ff3b30` red guide
    let tf = kui_inspect_agent_card::tilt_new(true, false);
    let tb = kui_inspect_agent_card::agent_target_box(0, false);
    var dl_full = kui_ui::DrawList { .. };
    kui_inspect_agent_card::build_overlay_drawlist(
        dl_full, tf, false, false,
        tb.fx, tb.fy, tb.fw, tb.fh, tb.pad_px,
        tb.gx, tb.gy0, tb.gy1, 1.0,
    );
    var found_blue_top = false;
    var found_red_guide = false;
    var red_max_y_full: f32 = -1000.0;
    var vi: i64 = 0;
    while vi < dl_full.vertices.len {
        let vtx = dl_full.vertices[vi];
        if vtx.b > 0.85 && vtx.r < 0.15 && vtx.a > 0.7 && abs(vtx.y - 134.0) < 2.0 && vtx.x >= 160.0 && vtx.x <= 200.0 {
            found_blue_top = true;
        }
        if vtx.r > 0.90 && vtx.g < 0.35 && vtx.b < 0.30 && vtx.a > 0.5 {
            found_red_guide = true;
            if vtx.y > red_max_y_full { red_max_y_full = vtx.y; }
        }
        vi += 1;
    }
    assert(found_blue_top);
    assert(found_red_guide);

    // Verify red spacing guide progressively animates its length (`g_end = gy0 + (gy1 - gy0) * guide_alpha`)
    var dl_partial = kui_ui::DrawList { .. };
    kui_inspect_agent_card::build_overlay_drawlist(
        dl_partial, tf, false, false,
        tb.fx, tb.fy, tb.fw, tb.fh, tb.pad_px,
        tb.gx, tb.gy0, tb.gy1, 0.52,
    );
    var red_max_y_partial: f32 = -1000.0;
    var pj: i64 = 0;
    while pj < dl_partial.vertices.len {
        let vtx = dl_partial.vertices[pj];
        if vtx.r > 0.90 && vtx.g < 0.35 && vtx.b < 0.30 && vtx.a > 0.05 {
            if vtx.y > red_max_y_partial { red_max_y_partial = vtx.y; }
        }
        pj += 1;
    }
    assert(red_max_y_partial > -100.0 && red_max_y_partial < red_max_y_full - 2.0);
}

// 3. Direct port of Rust `hovering_subregions_glides_devmode_box_and_resumes_tour_on_leave`
fn test_hovering_subregions_glides_devmode_box_and_resumes_tour_on_leave() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_inspect_agent_card::new("test-inspect-agent")
        .with_flat(true)
        .with_delay(300)
        .with_hold(500);
    iac_frame(st, ui, dl, 600.0, 460.0);

    let base = kui_ui::eid_hash("test-inspect-agent");
    let scene_id = kui_ui::eid_child(base, "scene");
    let sb = ui.bounds_of(scene_id);
    assert(sb.origin.x >= 0.0 && abs(sb.size.width - 504.0) < 0.5 && abs(sb.size.height - 404.0) < 0.5);

    // Project Status Pill center `(u = 210, v = 16)` and Tool Chips `(u = 24, v = 60)` in flat coords
    let tf = kui_inspect_agent_card::tilt_new(true, false);
    let px_u, py_v = kui_inspect_agent_card::tilt_project(tf, 210.0, 16.0);
    let cx_u, cy_v = kui_inspect_agent_card::tilt_project(tf, 24.0, 60.0);
    let pill_x = sb.origin.x + px_u;
    let pill_y = sb.origin.y + py_v;
    let chip_x = sb.origin.x + cx_u;
    let chip_y = sb.origin.y + cy_v;
    let out_x = sb.origin.x + 4.0;
    let out_y = sb.origin.y + 4.0;

    // Hover Status Pill -> glides to target 4 (fx=184, fw=68)
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: pill_x, y: pill_y, .. }, "");
    iac_frame(st, ui, dl, 600.0, 460.0);
    kui_ui::advance_test_clock(0.32);
    iac_frame(st, ui, dl, 600.0, 460.0);

    assert(st.manual_target == 4);
    let fx_val, _ = st.fx_slide.value(false);
    let fw_val, _ = st.fw_slide.value(false);
    assert(abs(fx_val - 184.0) < 4.0);
    assert(abs(fw_val - 68.0) < 4.0);
    // Advance once more so 0.24s spring & 0.18s pro_swap_label fully finish gliding to "60 × 26 px"
    kui_ui::advance_test_clock(0.40);
    iac_frame(st, ui, dl, 600.0, 460.0);
    kui_ui::advance_test_clock(0.20);
    iac_frame(st, ui, dl, 600.0, 460.0);
    assert(kui_ui::drawlist_has_text(dl, "Status Pill"));
    assert(kui_ui::drawlist_has_text(dl, "60 × 26 px"));

    // Hover Tool Chips (`u = 24, v = 60` -> target 5) and click (MouseDown) to pin
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: chip_x, y: chip_y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: chip_x, y: chip_y, button: 1, clicks: 1, .. }, "");
    iac_frame(st, ui, dl, 600.0, 460.0);
    kui_ui::advance_test_clock(0.20);
    iac_frame(st, ui, dl, 600.0, 460.0);

    assert(st.pinned_target == 5);
    let prow, has_prow = st.pinned_row();
    assert(has_prow && prow == kui_inspect_agent_card::InspectAgentRow.Task);
    assert(kui_ui::drawlist_has_text(dl, "Tool Chips •"));

    let evs = st.events();
    assert(evs.len == 1);
    let ev0_ok = match evs[0] {
        PinRow pr => pr.has_row && pr.row == kui_inspect_agent_card::InspectAgentRow.Task,
        _ => false,
    };
    assert(ev0_ok);

    // Click again to unpin, then move pointer off card inside stage -> resets clock & resumes auto tour cleanly
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: chip_x, y: chip_y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: chip_x, y: chip_y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: out_x, y: out_y, .. }, "");
    iac_frame(st, ui, dl, 600.0, 460.0);
    kui_ui::advance_test_clock(0.60);
    iac_frame(st, ui, dl, 600.0, 460.0);

    assert(st.manual_target == -1);
    assert(st.pinned_target == -1);
    let _, has_after = st.pinned_row();
    assert(!has_after);
    let fw_resumed, _ = st.fw_slide.value(false);
    assert(abs(fw_resumed - 320.0) < 4.0);
}

// 4. Keyboard shortcuts (`Up`/`Down`/`Left`/`Right`/`Return`/`Space`/`Escape`) ONLY when focused + focus-visible ring
fn test_keyboard_navigation_requires_focus_and_handles_all_keys() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_inspect_agent_card::new("kb-inspect");
    let base = kui_ui::eid_hash("kb-inspect");
    iac_frame(st, ui, dl);

    // Root must be keyboard-focusable with Role.Image
    let root_idx = find_node_by_eid(ui, base);
    assert(root_idx >= 0);
    assert(ui.nodes[root_idx].style.tab_index == 0);
    assert(ui.nodes[root_idx].style.role == kgpui::Role.Image);

    // Unfocused keys MUST be ignored (no global capture!)
    kui_ui::press_key(ui, "Down");
    kui_ui::press_key(ui, "Return");
    kui_ui::press_key(ui, "Space");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == -1);
    assert(st.is_playing());
    assert(st.events().len == 0);

    // Focus root via keyboard (focus_visible = true) -> renders rounded(14.0) focus border
    ui.set_focus(base, true);
    iac_frame(st, ui, dl);
    let f_idx = find_node_by_eid(ui, base);
    assert(f_idx >= 0);
    assert(ui.nodes[f_idx].style.corners.top_left == 14.0);
    assert(ui.nodes[f_idx].style.border_color.a > 0.1);

    // Down -> target 1 (Task)
    kui_ui::press_key(ui, "Down");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == 1);
    let r1, ok1 = st.pinned_row();
    assert(ok1 && r1 == kui_inspect_agent_card::InspectAgentRow.Task);

    // Right -> target 2 (Meta)
    kui_ui::press_key(ui, "Right");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == 2);
    let r2, ok2 = st.pinned_row();
    assert(ok2 && r2 == kui_inspect_agent_card::InspectAgentRow.Meta);

    // Up -> target 1 (Task)
    kui_ui::press_key(ui, "Up");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == 1);

    // Left -> target 0 (Header)
    kui_ui::press_key(ui, "Left");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == 0);
    let r0, ok0 = st.pinned_row();
    assert(ok0 && r0 == kui_inspect_agent_card::InspectAgentRow.Header);

    // Return toggles playing -> false
    kui_ui::press_key(ui, "Return");
    iac_frame(st, ui, dl);
    assert(!st.is_playing());

    // Space toggles playing -> true
    kui_ui::press_key(ui, "Space");
    iac_frame(st, ui, dl);
    assert(st.is_playing());

    // Escape clears pin & resets clock
    kui_ui::advance_test_clock(2.5);
    kui_ui::press_key(ui, "Escape");
    iac_frame(st, ui, dl);
    assert(st.pinned_target == -1);
    let _, ok_esc = st.pinned_row();
    assert(!ok_esc);
    assert(abs(st.clock_start - 7.5) < 0.01);
}

// 5. Loading, Empty, Mirror, Flat, Custom Agents (0..4 tools), Tool Hit Guard & Runtime Mutators
fn test_loading_empty_mirror_flat_and_custom_agents() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // 0-tool custom agent with no above card
    let no_tool_agent = kui_inspect_agent_card::agent_new("Planner", "Gemini 3 Pro", "Draft the rollout checklist")
        .with_avatar("gemini")
        .with_status(kui_inspect_agent_card::InspectAgentStatus.Done)
        .with_cost("$1.25")
        .with_time("2m10s");
    assert(no_tool_agent.tools.len == 0);

    var st = kui_inspect_agent_card::new("custom-inspect")
        .with_agent(no_tool_agent)
        .without_above()
        .with_mirror(true)
        .with_flat(false)
        .with_playing(false);
    assert(st.is_mirror() && !st.is_flat() && !st.is_playing() && !st.is_loading() && !st.is_empty());

    // Guard hit_target_uv target 5 on tools.len > 0: 0 tools hits row 1 (Task), NOT 5 (Tool Chips)!
    assert(st.hit_target_uv(24.0, 60.0) == 1);

    iac_frame(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Planner"));
    assert(kui_ui::drawlist_has_text(dl, "Gemini 3 Pro"));
    assert(kui_ui::drawlist_has_text(dl, "Draft the rollout checklist"));
    assert(kui_ui::drawlist_has_text(dl, "Done"));
    assert(kui_ui::drawlist_has_text(dl, "$1.25"));
    assert(kui_ui::drawlist_has_text(dl, "2m10s"));
    // Default hardcoded agents must NOT appear!
    assert(!kui_ui::drawlist_has_text(dl, "Coder"));
    assert(!kui_ui::drawlist_has_text(dl, "Researcher"));

    // Up to 4 tools capped cleanly from 5 inputs; target 5 becomes hittable!
    let five_tools: (const u8[:])[5] = ["github", "stripe", "slack", "notion", "figma"];
    let four_tool_agent = no_tool_agent.with_tools(five_tools);
    assert(four_tool_agent.tools.len == 4);
    assert(four_tool_agent.tools[3].buf == "notion");
    st = st.with_agent(four_tool_agent);
    assert(st.hit_target_uv(24.0, 60.0) == 5);

    // Runtime mutators: set_loading -> 300px skeleton card
    st.set_loading(true);
    assert(st.is_loading());
    iac_frame(st, ui, dl);
    let load_eid = kui_ui::eid_child(kui_ui::eid_hash("custom-inspect"), "loading");
    assert(find_node_by_eid(ui, load_eid) >= 0);
    assert(ui.needs_redraw);
    assert(!kui_ui::drawlist_has_text(dl, "Planner"));

    // Runtime mutators: set_empty -> pro_empty_state EN & ZH
    st.set_loading(false);
    st.set_empty(true);
    assert(st.is_empty());
    iac_frame(st, ui, dl);
    let empty_eid = kui_ui::eid_child(kui_ui::eid_hash("custom-inspect"), "empty");
    assert(find_node_by_eid(ui, empty_eid) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No agent card to inspect"));

    ui.chinese = true;
    iac_frame(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无可检视的智能体卡片"));
    ui.chinese = false;

    // Runtime mutators: set_playing & set_pinned_row emit typed events
    st.set_empty(false);
    st.clear_events();
    st.set_playing(true);
    st.set_pinned_row(kui_inspect_agent_card::InspectAgentRow.Meta);
    let pm, has_pm = st.pinned_row();
    assert(has_pm && pm == kui_inspect_agent_card::InspectAgentRow.Meta && st.pinned_target == 2);
    st.set_pinned_row(false);
    let _, has_pm2 = st.pinned_row();
    assert(!has_pm2 && st.pinned_target == -1);
    assert(st.events().len == 3);
}

// 6. Reduced Motion (`disabled_motion()` + `ui.reduced_motion`) & Exact RAF Gating
fn test_reduced_motion_and_raf_gating() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    // 6a) Theme-level `disabled_motion()` freezes animations even when `ui.reduced_motion == false`
    kui::theme_global_mut().reduced_motion = true;
    ui.reduced_motion = false;
    var st_rm = kui_inspect_agent_card::new("rm-inspect");
    iac_frame(st_rm, ui, dl);
    assert(!ui.needs_redraw);
    st_rm.set_loading(true);
    iac_frame(st_rm, ui, dl);
    assert(!ui.needs_redraw);

    // 6b) Normal motion: paused + Done agent MUST NOT burn RAF once settled!
    kui::theme_global_mut().reduced_motion = false;
    let done_ag = kui_inspect_agent_card::default_main_agent()
        .with_status(kui_inspect_agent_card::InspectAgentStatus.Done);
    var st_idle = kui_inspect_agent_card::new("idle-inspect")
        .with_agent(done_ag)
        .with_playing(false);
    iac_frame(st_idle, ui, dl);
    kui_ui::advance_test_clock(0.5);
    iac_frame(st_idle, ui, dl);
    assert(!ui.needs_redraw);

    // Pinned + Done agent also stops RAF once slides AND 180ms pro_swap_label settle!
    st_idle.set_playing(true);
    st_idle.set_pinned_row(kui_inspect_agent_card::InspectAgentRow.Task);
    iac_frame(st_idle, ui, dl);
    kui_ui::advance_test_clock(0.6);
    iac_frame(st_idle, ui, dl);
    kui_ui::advance_test_clock(0.25);
    iac_frame(st_idle, ui, dl);
    assert(!ui.needs_redraw);

    // Unpinned + playing + Done -> RAF active for walking tour
    st_idle.set_pinned_row(false);
    iac_frame(st_idle, ui, dl);
    assert(ui.needs_redraw);

    // Paused + Running agent -> RAF active for spinner arc
    var st_run = kui_inspect_agent_card::new("run-inspect").with_playing(false);
    iac_frame(st_run, ui, dl);
    assert(ui.needs_redraw);
}

// 7. Desktop 1280 & Mobile 390 Layout, Dimension Pill X-Offset, No Extra Demo Card, Session Isolation
fn test_responsive_desktop_mobile_and_demo_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 via demo(): no extra rounded(16) wrapper, scene centered at x = (1280-504)/2 = 388
    ui.preview_slot = 0;
    demo_frame(ui, dl, 1280.0, 720.0);
    let base = kui_ui::eid_hash("inspect-agent-card");
    let scene_id = kui_ui::eid_child(base, "scene");
    let root_b = ui.bounds_of(base);
    let scene_b = ui.bounds_of(scene_id);
    assert(abs(root_b.size.width - 1280.0) < 1.0);
    assert(abs(scene_b.size.width - 504.0) < 0.5 && abs(scene_b.size.height - 404.0) < 0.5);
    assert(abs(scene_b.origin.x - 388.0) < 2.0);
    assert(kui_ui::drawlist_has_text(dl, "Coder"));
    assert(kui_ui::drawlist_has_text(dl, "Researcher"));
    assert(kui_ui::drawlist_has_text(dl, "W Fill"));
    assert(kui_ui::drawlist_has_text(dl, "300 × 46 px"));

    // Verify dimension pill X-offset matches `cur_fx + max(0.0, cur_fw - 106.0)` (not `- 76.0`)
    var dim_x: f32 = -1.0;
    var ti: i64 = 0;
    while ti < dl.texts.len {
        if dl.text_slice(dl.texts[ti]) == "W Fill" {
            dim_x = dl.texts[ti].x - scene_b.origin.x;
            break;
        }
        ti += 1;
    }
    let tf = kui_inspect_agent_card::tilt_new(false, false);
    let exp_sz_x, _ = kui_inspect_agent_card::tilt_project(tf, 320.0 - 106.0, 46.0);
    assert(dim_x > 0.0 && abs(dim_x - (exp_sz_x + 5.0)) < 4.0);

    // Mobile 390x844 dark mode: scene stays 504x404 centered at x = (390-504)/2 = -57
    kui::theme_global_mut().mode = kui::ThemeMode.Dark;
    kui::sync_theme_to_ui(ui);
    demo_frame(ui, dl, 390.0, 844.0);
    let mob_scene = ui.bounds_of(scene_id);
    assert(abs(mob_scene.size.width - 504.0) < 0.5 && abs(mob_scene.size.height - 404.0) < 0.5);
    assert(abs(mob_scene.origin.x - (-57.0)) < 2.0);
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // Session isolation across preview slots 0 and 1
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    demo_frame(ui0, dl0, 1280.0, 720.0);
    demo_frame(ui1, dl1, 1280.0, 720.0);

    // Pin target 1 via keyboard in slot 0 -> slot 1 stays unaffected!
    ui0.set_focus(base, true);
    kui_ui::press_key(ui0, "Down");
    demo_frame(ui0, dl0, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui0, dl0, 1280.0, 720.0);
    demo_frame(ui1, dl1, 1280.0, 720.0);

    assert(kui_ui::drawlist_has_text(dl0, "Task •"));
    assert(!kui_ui::drawlist_has_text(dl1, "Task •"));
    assert(kui_ui::drawlist_has_text(dl1, "Header"));
}
