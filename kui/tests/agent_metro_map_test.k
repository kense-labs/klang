// Comprehensive unit, geometry, layout, motion, responsive, and interaction parity tests
// for KUI Pro `agent-metro-map` (`AgentMetroMap`):
//   1. Direct port of Rust `metro_diagonal_segments_preserve_exact_45_degree_slope` + kink vertices
//   2. Direct port of Rust `approving_waiting_signoff_station_advances_trains_cleanly` + reject, replay,
//      and complete `infer_provider_key` / `infer_provider_brand` / `metro_avatar_seed` coverage
//   3. Dynamic custom stations/lines (non-9x4 grid, 4 tools/station, custom line color, `with_duration`,
//      no clobbering on `advance_trains`, custom labels preserved in ZH mode)
//   4. Modal hit-testing & non-dismiss on blank dialog space (`station_dialog_eid`/`line_dialog_eid`),
//      scrim dismiss, Close dismiss, `Escape` dismiss + focus restore, same-frame Approve/Reject + toast
//      hover-pause/auto-dismiss, and unique EIDs across the rendered tree
//   5. Native keyboard activation (`Return`/`Space`/`Escape`), ARIA roles (`Region`/`Button`/`Dialog`),
//      `tab_index(0)`, focus rings, and hover spotlight dimming (lines, legend pills, stations)
//   6. Real `loading` skeleton, `empty` state (explicit + empty stations/lines, EN & ZH), RAF gating,
//      train slide motion, and reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
//   7. Responsive Desktop 1280x720 (light & dark) + Mobile 390x844 (zero 560px overflow, modal clamp)
//      and session-isolated `demo(ui)` (`previews[16]` + `kui_ui::begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_metro_map;

fn metro_frame(
    m: kui_agent_metro_map::AgentMetroMap&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = m.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn metro_boxed_frame(
    m: kui_agent_metro_map::AgentMetroMap&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = m.render(ui);
    let root = kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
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
    let el = kui_agent_metro_map::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, target: u64) {
    let b = ui.bounds_of(target);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, target: u64) {
    let b = ui.bounds_of(target);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn find_node_idx(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, target: u64) -> bool {
    find_node_idx(ui, target) >= 0
}

fn node_aria(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
}

fn assert_unique_eids(ui: const kui_ui::Ui&) {
    var i: i64 = 0;
    while i < ui.nodes.len {
        let a = ui.nodes[i].eid;
        if a != 0 {
            var j: i64 = i + 1;
            while j < ui.nodes.len {
                assert(ui.nodes[j].eid != a);
                j += 1;
            }
        }
        i += 1;
    }
}

// 1. Direct port of Rust `metro_diagonal_segments_preserve_exact_45_degree_slope` + kink vertex checks
fn test_metro_diagonal_segments_preserve_exact_45_degree_slope() {
    // Exact Rust test input: (111.0, 228.0) -> (188.0, 140.0)
    // dx = +77, dy = -88, diag = 77, vertical stub = (88 - 77) * 0.5 = 5.5
    let seg = kui_agent_metro_map::build_metro_45_segment(
        kui_ui::point(111.0, 228.0),
        kui_ui::point(188.0, 140.0),
    );
    assert(seg.pts.len >= 16);
    assert(seg.pts.len == 17); // p0, k1, 14 diagonal points ending at k2, p1

    // Verify exact kink vertices (p0, k1, k2, p1) are never rounded away
    assert(abs(seg.pts[0].x - 111.0) < 0.001 && abs(seg.pts[0].y - 228.0) < 0.001);
    assert(abs(seg.pts[1].x - 111.0) < 0.001 && abs(seg.pts[1].y - 222.5) < 0.001);
    assert(abs(seg.pts[15].x - 188.0) < 0.001 && abs(seg.pts[15].y - 145.5) < 0.001);
    assert(abs(seg.pts[16].x - 188.0) < 0.001 && abs(seg.pts[16].y - 140.0) < 0.001);

    // Middle diagonal segment must have exact unit slope |dy / dx| == 1.0
    let a = seg.pts[4];
    let b = seg.pts[10];
    let slope = abs((b.y - a.y) / (b.x - a.x));
    assert(abs(slope - 1.0) < 0.0001);

    // Horizontal-dominant diagonal: (0, 0) -> (120, 40) -> stub = (120 - 40) * 0.5 = 40
    let hseg = kui_agent_metro_map::build_metro_45_segment(
        kui_ui::point(0.0, 0.0),
        kui_ui::point(120.0, 40.0),
    );
    assert(hseg.pts.len == 17);
    assert(abs(hseg.pts[1].x - 40.0) < 0.001 && abs(hseg.pts[1].y - 0.0) < 0.001);
    assert(abs(hseg.pts[15].x - 80.0) < 0.001 && abs(hseg.pts[15].y - 40.0) < 0.001);
    let hslope = abs((hseg.pts[11].y - hseg.pts[3].y) / (hseg.pts[11].x - hseg.pts[3].x));
    assert(abs(hslope - 1.0) < 0.0001);

    // Pure 45-degree diagonal: (10, 10) -> (90, 90) -> no stubs, 15 points
    let pure = kui_agent_metro_map::build_metro_45_segment(
        kui_ui::point(10.0, 10.0),
        kui_ui::point(90.0, 90.0),
    );
    assert(pure.pts.len == 15);
    assert(abs(pure.pts[0].x - 10.0) < 0.001 && abs(pure.pts[14].x - 90.0) < 0.001);
    let pslope = abs((pure.pts[12].y - pure.pts[2].y) / (pure.pts[12].x - pure.pts[2].x));
    assert(abs(pslope - 1.0) < 0.0001);

    // Straight horizontal segment -> 17 evenly spaced collinear points
    let flat = kui_agent_metro_map::build_metro_45_segment(
        kui_ui::point(10.0, 50.0),
        kui_ui::point(210.0, 50.0),
    );
    assert(flat.pts.len == 17);
    assert(abs(flat.pts[8].x - 110.0) < 0.001 && abs(flat.pts[8].y - 50.0) < 0.001);
}

// 2. Direct port of Rust `approving_waiting_signoff_station_advances_trains_cleanly`
//    + rejection, replay, and complete provider brand / avatar seed resolution
fn test_approving_waiting_signoff_station_advances_trains_cleanly() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    let stations, lines = kui_agent_metro_map::default_metro_network();
    assert(stations.len == 21);
    assert(lines.len == 6);

    var m = kui_agent_metro_map::new("metro-test");
    m.advance_trains();

    // Sign-off is Waiting before approval; Planner & QA arrive at signoff and wait cleanly
    let signoff_idx = kui_agent_metro_map::find_station_idx(m.stations, "signoff");
    assert(signoff_idx >= 0);
    assert(m.stations[signoff_idx].status == kui_agent_metro_map::MetroStationStatus.Waiting);

    let planner_idx = kui_agent_metro_map::find_line_idx(m.lines, "planner");
    let writer_idx = kui_agent_metro_map::find_line_idx(m.lines, "writer");
    let qa_idx = kui_agent_metro_map::find_line_idx(m.lines, "qa");
    let support_idx = kui_agent_metro_map::find_line_idx(m.lines, "support");
    assert(planner_idx >= 0 && writer_idx >= 0 && qa_idx >= 0 && support_idx >= 0);

    assert(m.lines[planner_idx].at == "signoff");
    assert(m.lines[planner_idx].status == kui_agent_metro_map::MetroLineStatus.Running);
    assert(m.lines[writer_idx].at == "review");
    assert(m.lines[writer_idx].status == kui_agent_metro_map::MetroLineStatus.Done);
    assert(m.lines[qa_idx].at == "signoff");
    assert(m.lines[qa_idx].status == kui_agent_metro_map::MetroLineStatus.Running); // blocked at Waiting last stop!
    assert(m.lines[support_idx].at == "translate");

    // Second step: Planner & QA remain paused at Waiting signoff; Support finishes at publish
    m.advance_trains();
    assert(m.lines[planner_idx].at == "signoff");
    assert(m.lines[qa_idx].at == "signoff");
    assert(m.lines[support_idx].at == "publish");
    assert(m.lines[support_idx].status == kui_agent_metro_map::MetroLineStatus.Done);

    // Approve signoff -> signoff turns Normal, Planner advances to prod (Done), QA finishes (Done), event emitted!
    m.resolve_station("signoff", true);
    assert(m.stations[signoff_idx].status == kui_agent_metro_map::MetroStationStatus.Normal);
    assert(m.lines[planner_idx].at == "prod");
    assert(m.lines[planner_idx].status == kui_agent_metro_map::MetroLineStatus.Done);
    assert(m.lines[qa_idx].status == kui_agent_metro_map::MetroLineStatus.Done);
    assert(m.toast_active && m.toast_approved);
    assert(m.events().len == 1);
    match m.events()[0] {
        StationApproved ev => {
            assert(ev.station_id == "signoff");
            assert(ev.approved);
        },
        _ => { assert(false); },
    }

    // All trains Done -> next advance_trains resets default network for replay!
    m.advance_trains();
    assert(m.stations[signoff_idx].status == kui_agent_metro_map::MetroStationStatus.Waiting);
    assert(m.lines[planner_idx].at == "staging");
    assert(m.lines[planner_idx].status == kui_agent_metro_map::MetroLineStatus.Running);

    // Rejection path marks station Failed and does NOT advance waiting trains
    var m_rej = kui_agent_metro_map::new("metro-rej");
    m_rej.advance_trains();
    m_rej.resolve_station("signoff", false);
    assert(m_rej.stations[signoff_idx].status == kui_agent_metro_map::MetroStationStatus.Failed);
    assert(m_rej.lines[planner_idx].at == "signoff");
    assert(m_rej.lines[planner_idx].status == kui_agent_metro_map::MetroLineStatus.Running);
    assert(m_rej.toast_active && !m_rej.toast_approved);
    match m_rej.events()[0] {
        StationApproved ev => {
            assert(ev.station_id == "signoff");
            assert(!ev.approved);
        },
        _ => { assert(false); },
    }

    // Complete `infer_provider_brand` & `metro_avatar_seed` parity checks
    assert(kui_agent_metro_map::infer_provider_brand("Claude Haiku 4") == kui::BrandMark.Claude);
    assert(kui_agent_metro_map::infer_provider_brand("Anthropic Sonnet") == kui::BrandMark.Claude);
    assert(kui_agent_metro_map::infer_provider_brand("Gemini 3 Pro") == kui::BrandMark.Gemini);
    assert(kui_agent_metro_map::infer_provider_brand("DeepSeek-R1") == kui::BrandMark.DeepSeek);
    assert(kui_agent_metro_map::infer_provider_brand("Codestral 25") == kui::BrandMark.Mistral);
    assert(kui_agent_metro_map::infer_provider_brand("Mistral Large") == kui::BrandMark.Mistral);
    assert(kui_agent_metro_map::infer_provider_brand("Qwen 2.5 Coder") == kui::BrandMark.Qwen);
    assert(kui_agent_metro_map::infer_provider_brand("Llama 4 Maverick") == kui::BrandMark.Meta);
    assert(kui_agent_metro_map::infer_provider_brand("Grok 3") == kui::BrandMark.XAi);
    assert(kui_agent_metro_map::infer_provider_brand("GPT-5.5 Codex") == kui::BrandMark.OpenAi);

    assert(kui_agent_metro_map::metro_avatar_seed("Claude Haiku", "A", "a") == "claude");
    assert(kui_agent_metro_map::metro_avatar_seed("DeepSeek V3", "A", "a") == "deepseek");
    assert(kui_agent_metro_map::metro_avatar_seed("Codestral", "A", "a") == "mistral");
    assert(kui_agent_metro_map::metro_avatar_seed("Qwen-Max", "A", "a") == "qwen");
    assert(kui_agent_metro_map::metro_avatar_seed("Llama 4", "A", "a") == "llama");
    assert(kui_agent_metro_map::metro_avatar_seed("Grok 3", "A", "a") == "grok");
    assert(kui_agent_metro_map::metro_avatar_seed("CustomModel", "Research Lead", "x") == "claude");
    assert(kui_agent_metro_map::metro_avatar_seed("CustomModel", "Doc Reviewer", "x") == "gemini");
    assert(kui_agent_metro_map::metro_avatar_seed("CustomModel", "Ops Bot", "ops") == "gpt");
}

// 3. Dynamic custom stations & lines: non-9x4 grid (12 cols x 2 rows), 4 tools/station,
//    custom line color, `with_duration`, zero clobbering on `advance_trains`, custom labels preserved in ZH
fn test_custom_dynamic_data_preserved_without_clobber() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    let four_tools: (const u8[:])[4] = ["GitHub", "Linear", "Slack", "Figma"];
    var custom_stations: kui_agent_metro_map::MetroStation[..48] = [];
    custom_stations.push(
        kui_agent_metro_map::station_new("intake", "Intake", 0, 0)
            .label_above()
            .with_detail("Custom intake station with four tools.")
            .with_tools(four_tools)
            .with_duration("1m 40s"),
    );
    custom_stations.push(
        kui_agent_metro_map::station_new("gate", "Security Gate", 5, 1)
            .with_status(kui_agent_metro_map::MetroStationStatus.Waiting)
            .with_detail("Approve production key rotation."),
    );
    custom_stations.push(
        kui_agent_metro_map::station_new("live", "Global Live", 11, 0)
            .label_above()
            .with_detail("All 12 columns active."),
    );

    let stops_a: (const u8[:])[3] = ["intake", "gate", "live"];
    let stops_b: (const u8[:])[2] = ["intake", "live"];
    var custom_lines: kui_agent_metro_map::MetroLine[..16] = [];
    custom_lines.push(
        kui_agent_metro_map::line_new("sec", "SecOps", "DeepSeek R1", stops_a)
            .with_at("intake")
            .with_status(kui_agent_metro_map::MetroLineStatus.Running)
            .with_color(kui_ui::rgb(0x10b981)),
    );
    custom_lines.push(
        kui_agent_metro_map::line_new("rel", "Release", "Grok 3", stops_b)
            .with_status(kui_agent_metro_map::MetroLineStatus.Idle),
    );

    var m = kui_agent_metro_map::new("custom-metro")
        .with_title("Custom Pipeline")
        .with_stations(custom_stations)
        .with_lines(custom_lines);

    assert(m.custom_data);
    assert(m.stations.len == 3);
    assert(m.stations[0].tools.len == 4);
    assert(m.stations[0].has_duration && m.stations[0].duration == "1m 40s");
    assert(m.lines.len == 2);
    assert(m.lines[0].has_color);

    let base = kui_ui::eid_hash("custom-metro");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);

    // Dynamic stage height for max_row = 1 must be much smaller than 4-row default!
    let stage_b = ui.bounds_of(kui_agent_metro_map::stage_eid(base));
    assert(stage_b.size.height > 120.0 && stage_b.size.height < 210.0);

    // Verify custom labels survive even in ZH mode (custom_data == true)
    ui.chinese = true;
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Custom Pipeline"));
    assert(kui_ui::drawlist_has_text(dl, "Intake"));
    assert(kui_ui::drawlist_has_text(dl, "Security Gate"));
    assert(kui_ui::drawlist_has_text(dl, "Global Live"));
    ui.chinese = false;

    // Step 1: Idle `rel` starts at intake; Running `sec` advances to Waiting `gate`
    m.advance_trains();
    assert(m.lines[1].status == kui_agent_metro_map::MetroLineStatus.Running);
    assert(m.lines[1].at == "intake");
    assert(m.lines[0].at == "gate");

    // Step 2: `rel` advances to `live` (Done); `sec` stays blocked at `gate`
    m.advance_trains();
    assert(m.lines[1].status == kui_agent_metro_map::MetroLineStatus.Done);
    assert(m.lines[0].at == "gate");

    // Now no train covers `intake`: click `intake` -> verify all 4 tools render (no tool0/tool1 cap!)
    metro_frame(m, ui, dl, 1280.0, 720.0);
    click_eid(ui, kui_agent_metro_map::station_eid(base, "intake"));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Station);
    assert(kui_ui::drawlist_has_text(dl, "GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "Linear"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(kui_ui::drawlist_has_text(dl, "Figma"));
    press_key(ui, "Escape");
    metro_frame(m, ui, dl, 1280.0, 720.0);

    // Approve `gate` -> `sec` finishes at `live` (Done)
    m.resolve_station("gate", true);
    assert(m.lines[0].status == kui_agent_metro_map::MetroLineStatus.Done);
    assert(m.lines[0].at == "live");

    // Step after all custom trains are Done -> MUST NOT clobber custom data or reset to Ship v2.4!
    m.advance_trains();
    assert(m.stations.len == 3);
    assert(m.lines.len == 2);
    assert(m.stations[0].id == "intake");
    assert(m.lines[0].id == "sec");
}

// 4. Modal interaction: blank-space non-dismiss, scrim dismiss, Escape dismiss + focus restore,
//    same-frame Approve + toast hover-pause & auto-dismiss, and unique EIDs
fn test_modals_non_dismiss_scrim_escape_approve_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var m = kui_agent_metro_map::new("modal-metro");
    let base = kui_ui::eid_hash("modal-metro");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert_unique_eids(ui);

    // Click `signoff` station -> opens Station dialog on the VERY SAME frame and starts smooth enter spring!
    click_eid(ui, kui_agent_metro_map::station_eid(base, "signoff"));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert_unique_eids(ui);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Station);
    assert(m.modal_id == "signoff");
    assert(has_node_eid(ui, kui_agent_metro_map::station_dialog_eid(base)));
    assert(has_node_eid(ui, kui_agent_metro_map::scrim_eid(base)));
    assert(ui.needs_redraw);

    // Verify StationSelected event
    assert(m.events().len == 1);
    match m.events()[0] {
        StationSelected ev => { assert(ev.station_id == "signoff"); },
        _ => { assert(false); },
    }

    // Settle modal presence spring -> dialog paints cleanly at full opacity
    kui_ui::advance_test_clock(0.30);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Needs approval"));
    assert(kui_ui::drawlist_has_text(dl, "Interchange"));
    assert(kui_ui::drawlist_has_text(dl, "Approve"));
    assert(kui_ui::drawlist_has_text(dl, "Reject"));

    // CRITICAL AUDIT FIX: Clicking BLANK SPACE inside station dialog MUST NOT dismiss the modal!
    let sdlg_b = ui.bounds_of(kui_agent_metro_map::station_dialog_eid(base));
    assert(sdlg_b.size.width >= 300.0 && sdlg_b.size.height >= 120.0);
    click_point(ui, sdlg_b.origin.x + 12.0, sdlg_b.origin.y + sdlg_b.size.height - 16.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Station);
    assert(m.modal_id == "signoff");
    assert(has_node_eid(ui, kui_agent_metro_map::station_dialog_eid(base)));

    // Clicking backdrop scrim outside dialog DOES dismiss the modal!
    let card_b = ui.bounds_of(kui_agent_metro_map::card_eid(base));
    click_point(ui, card_b.origin.x + 10.0, card_b.origin.y + 10.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.None);
    assert(ui.is_focused(kui_agent_metro_map::card_eid(base)));

    // Settle exit animation
    kui_ui::advance_test_clock(0.25);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(!has_node_eid(ui, kui_agent_metro_map::station_dialog_eid(base)));

    // Click active train chip `planner` -> opens Line dialog on same frame!
    m.clear_events();
    click_eid(ui, kui_agent_metro_map::train_eid(base, "planner"));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Line);
    assert(m.modal_id == "planner");
    assert(has_node_eid(ui, kui_agent_metro_map::line_dialog_eid(base)));
    match m.events()[0] {
        LineSelected ev => { assert(ev.line_id == "planner"); },
        _ => { assert(false); },
    }
    kui_ui::advance_test_clock(0.30);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "Running"));
    assert(kui_ui::drawlist_has_text(dl, "Here"));

    // Clicking BLANK SPACE inside line dialog MUST NOT dismiss it!
    let ldlg_b = ui.bounds_of(kui_agent_metro_map::line_dialog_eid(base));
    assert(ldlg_b.size.width >= 280.0 && ldlg_b.size.height >= 120.0);
    click_point(ui, ldlg_b.origin.x + 12.0, ldlg_b.origin.y + ldlg_b.size.height - 10.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Line);
    assert(m.modal_id == "planner");

    // Pressing `Escape` dismisses modal and restores focus to `card_eid(base)`!
    press_key(ui, "Escape");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.None);
    assert(ui.is_focused(kui_agent_metro_map::card_eid(base)));

    kui_ui::advance_test_clock(0.25);
    metro_frame(m, ui, dl, 1280.0, 720.0);

    // Open `signoff` and click Approve -> updates station, advances trains, shows toast on SAME frame!
    click_eid(ui, kui_agent_metro_map::station_eid(base, "signoff"));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.30);
    metro_frame(m, ui, dl, 1280.0, 720.0);

    click_eid(ui, kui_agent_metro_map::approve_station_eid(base));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.None);
    let signoff_i = kui_agent_metro_map::find_station_idx(m.stations, "signoff");
    assert(m.stations[signoff_i].status == kui_agent_metro_map::MetroStationStatus.Normal);
    assert(m.toast_active);
    assert(has_node_eid(ui, kui_agent_metro_map::toast_eid(base)));
    kui_ui::advance_test_clock(0.15);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Approved Sign-off"));

    // Hover toast for 3.0s (past 2.60s raw clock) -> pause keeps toast alive on hover AND on un-hover!
    hover_eid(ui, kui_agent_metro_map::toast_eid(base));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(3.00);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.toast_active);
    assert(has_node_eid(ui, kui_agent_metro_map::toast_eid(base)));

    // Move mouse away -> toast MUST stay alive for remaining ~2.45s instead of dying immediately!
    move_mouse(ui, 4.0, 4.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.toast_active);
    assert(has_node_eid(ui, kui_agent_metro_map::toast_eid(base)));

    // Advance past remaining window -> toast auto-dismisses cleanly!
    kui_ui::advance_test_clock(2.60);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(!m.toast_active);
    assert(!has_node_eid(ui, kui_agent_metro_map::toast_eid(base)));
}

// 5. Native keyboard (`Return`/`Space`/`Escape`), ARIA roles, `tab_index(0)`, focus rings & hover spotlight
fn test_keyboard_aria_roles_and_hover_spotlight() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var m = kui_agent_metro_map::new("kb-metro");
    let base = kui_ui::eid_hash("kb-metro");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);

    // Check ARIA roles, labels, tab_index(0), and focus rings
    let card_idx = find_node_idx(ui, kui_agent_metro_map::card_eid(base));
    let step_idx = find_node_idx(ui, kui_agent_metro_map::step_btn_eid(base));
    let leg_idx = find_node_idx(ui, kui_agent_metro_map::legend_pill_eid(base, "planner"));
    let st_idx = find_node_idx(ui, kui_agent_metro_map::station_eid(base, "signoff"));
    let tr_idx = find_node_idx(ui, kui_agent_metro_map::train_eid(base, "planner"));
    assert(card_idx >= 0 && ui.nodes[card_idx].style.role == kgpui::Role.Region);
    assert(node_aria(ui, card_idx) == "Ship v2.4");
    assert(step_idx >= 0 && ui.nodes[step_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[step_idx].style.tab_index == 0 && ui.nodes[step_idx].style.has_focus_ring);
    assert(leg_idx >= 0 && ui.nodes[leg_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[leg_idx].style.tab_index == 0 && ui.nodes[leg_idx].style.has_focus_ring);
    assert(st_idx >= 0 && ui.nodes[st_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[st_idx].style.tab_index == 0 && ui.nodes[st_idx].style.has_focus_ring);
    assert(tr_idx >= 0 && ui.nodes[tr_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[tr_idx].style.tab_index == 0 && ui.nodes[tr_idx].style.has_focus_ring);

    // Focus `Step trains` button and press `Return` -> advances trains!
    let planner_i = kui_agent_metro_map::find_line_idx(m.lines, "planner");
    assert(m.lines[planner_i].at == "staging");
    ui.set_focus(kui_agent_metro_map::step_btn_eid(base), true);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    press_key(ui, "Return");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.lines[planner_i].at == "signoff");

    // Focus `signoff` station button and press `Space` -> opens Station dialog (`Role.Dialog`)!
    ui.set_focus(kui_agent_metro_map::station_eid(base, "signoff"), true);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    press_key(ui, "Space");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.Station);
    let sdlg_idx = find_node_idx(ui, kui_agent_metro_map::station_dialog_eid(base));
    assert(sdlg_idx >= 0 && ui.nodes[sdlg_idx].style.role == kgpui::Role.Dialog);
    assert(node_aria(ui, sdlg_idx) == "Sign-off");

    // Focus `Reject` button inside dialog and press `Return` -> rejects signoff & restores focus!
    ui.set_focus(kui_agent_metro_map::reject_station_eid(base), true);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    press_key(ui, "Return");
    metro_frame(m, ui, dl, 1280.0, 720.0);
    let signoff_i = kui_agent_metro_map::find_station_idx(m.stations, "signoff");
    assert(m.stations[signoff_i].status == kui_agent_metro_map::MetroStationStatus.Failed);
    assert(m.modal_kind == kui_agent_metro_map::MetroModalKind.None);
    assert(ui.is_focused(kui_agent_metro_map::card_eid(base)));

    // Settle exit animation
    kui_ui::advance_test_clock(0.30);
    metro_frame(m, ui, dl, 1280.0, 720.0);

    // Hover `coder` legend pill -> spotlight dims non-coder legend pills while keeping `coder` at 1.0!
    hover_eid(ui, kui_agent_metro_map::legend_pill_eid(base, "coder"));
    metro_frame(m, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.40);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    assert(m.hover_kind == kui_agent_metro_map::MetroHoverKind.Line);
    assert(m.hover_id == "coder");
    let coder_leg_idx = find_node_idx(ui, kui_agent_metro_map::legend_pill_eid(base, "coder"));
    let qa_leg_idx = find_node_idx(ui, kui_agent_metro_map::legend_pill_eid(base, "qa"));
    assert(coder_leg_idx >= 0 && qa_leg_idx >= 0);
    assert(ui.nodes[coder_leg_idx].style.opacity > 0.95);
    assert(ui.nodes[qa_leg_idx].style.opacity < 0.55);

    // Unhover -> springs return to full opacity
    move_mouse(ui, 4.0, 4.0);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.40);
    metro_frame(m, ui, dl, 1280.0, 720.0);
    let qa_leg_after = find_node_idx(ui, kui_agent_metro_map::legend_pill_eid(base, "qa"));
    assert(ui.nodes[qa_leg_after].style.opacity > 0.95);
}

// 6. Loading skeleton, Empty state (EN & ZH), RAF gating, train motion, and Reduced Motion
fn test_loading_empty_raf_motion_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // Loading skeleton requests RAF when motion enabled, stops under reduced motion
    var load_m = kui_agent_metro_map::new("load-metro").with_loading(true);
    let lbase = kui_ui::eid_hash("load-metro");
    assert(load_m.is_loading());
    metro_frame(load_m, ui, dl, 1280.0, 720.0);
    assert(has_node_eid(ui, kui_agent_metro_map::loading_eid(lbase)));
    let lcard_idx = find_node_idx(ui, kui_agent_metro_map::card_eid(lbase));
    assert(lcard_idx >= 0 && ui.nodes[lcard_idx].style.busy);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    metro_frame(load_m, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Runtime toggle `set_loading(false)` restores normal transit map
    load_m.set_loading(false);
    assert(!load_m.is_loading());
    metro_frame(load_m, ui, dl, 1280.0, 720.0);
    assert(has_node_eid(ui, kui_agent_metro_map::stage_eid(lbase)));

    // Empty state: explicit `with_empty(true)`, runtime `set_empty`, and empty stations/lines (EN + ZH, zero RAF!)
    ui.reduced_motion = false;
    var empty_m = kui_agent_metro_map::new("empty-metro").with_empty(true);
    let ebase = kui_ui::eid_hash("empty-metro");
    assert(empty_m.is_empty());
    metro_frame(empty_m, ui, dl, 1280.0, 720.0);
    assert(has_node_eid(ui, kui_agent_metro_map::empty_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No metro routes configured"));
    assert(!ui.needs_redraw);

    ui.chinese = true;
    metro_frame(empty_m, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "暂无地铁运行线路"));
    ui.chinese = false;

    let no_stations: kui_agent_metro_map::MetroStation[..1] = [];
    let auto_empty = kui_agent_metro_map::new("auto-empty").with_stations(no_stations);
    assert(auto_empty.is_empty());

    // Train slide motion & live RAF when running trains exist
    var mot_m = kui_agent_metro_map::new("mot-metro");
    let mbase = kui_ui::eid_hash("mot-metro");
    metro_frame(mot_m, ui, dl, 1280.0, 720.0);
    metro_frame(mot_m, ui, dl, 1280.0, 720.0);
    assert(ui.needs_redraw); // active running trains & waiting station request RAF!

    let x_before = ui.bounds_of(kui_agent_metro_map::train_eid(mbase, "planner")).origin.x;
    mot_m.advance_trains(); // Planner moves staging (col 6) -> signoff (col 8)
    kui_ui::advance_test_clock(0.12);
    metro_frame(mot_m, ui, dl, 1280.0, 720.0);
    let x_mid = ui.bounds_of(kui_agent_metro_map::train_eid(mbase, "planner")).origin.x;
    kui_ui::advance_test_clock(0.85);
    metro_frame(mot_m, ui, dl, 1280.0, 720.0);
    let x_end = ui.bounds_of(kui_agent_metro_map::train_eid(mbase, "planner")).origin.x;
    assert(x_mid > x_before + 5.0 && x_mid < x_end - 5.0);

    // Reduced motion via `ui.reduced_motion` halts ALL RAF (even with running trains, waiting station, and toast!)
    ui.reduced_motion = true;
    var rm_m = kui_agent_metro_map::new("rm-metro");
    let rbase = kui_ui::eid_hash("rm-metro");
    metro_frame(rm_m, ui, dl, 1280.0, 720.0);
    metro_frame(rm_m, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
    rm_m.resolve_station("signoff", true);
    metro_frame(rm_m, ui, dl, 1280.0, 720.0);
    assert(has_node_eid(ui, kui_agent_metro_map::toast_eid(rbase)));
    assert(!ui.needs_redraw);

    // Reduced motion via global `kui::disabled_motion()` (`theme_global_mut().reduced_motion`) ALSO halts ALL RAF!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    var dm_m = kui_agent_metro_map::new("dm-metro");
    metro_frame(dm_m, ui, dl, 1280.0, 720.0);
    metro_frame(dm_m, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
    kui::theme_global_mut().reduced_motion = false;

    // When ALL lines are Done and NO station is Waiting (even with motion enabled!), idle RAF stops!
    var done_m = kui_agent_metro_map::new("done-metro");
    done_m.advance_trains();
    done_m.advance_trains();
    done_m.resolve_station("signoff", true);
    metro_frame(done_m, ui, dl, 1280.0, 720.0);
    // Advance past train slide + toast 2.60s window
    kui_ui::advance_test_clock(3.00);
    metro_frame(done_m, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.30);
    metro_frame(done_m, ui, dl, 1280.0, 720.0);
    assert(!done_m.toast_active);
    assert(!ui.needs_redraw);
}

// 7. Responsive Desktop 1280x720 + Mobile 390x844 (zero 560px overflow!) & `demo()` session isolation
fn test_desktop_mobile_responsive_and_demo_session_isolation() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // --- Desktop 1280x720 (Light) ---
    var ui_desk = kui_ui::Ui { .. };
    var dl_desk = kui_ui::DrawList { .. };
    kui::init(ui_desk);
    var m_desk = kui_agent_metro_map::new("desk-metro");
    let dbase = kui_ui::eid_hash("desk-metro");
    metro_frame(m_desk, ui_desk, dl_desk, 1280.0, 720.0);
    metro_frame(m_desk, ui_desk, dl_desk, 1280.0, 720.0);

    let dcard_b = ui_desk.bounds_of(kui_agent_metro_map::card_eid(dbase));
    assert(abs(dcard_b.size.width - 960.0) < 1.5);
    assert(dcard_b.origin.x >= 150.0); // centered inside 1280px
    assert(dl_desk.shadows.len > 0);
    assert(dl_desk.vertices.len > 200); // 45-degree rails + SVG icons + check draws
    assert(kui_ui::drawlist_has_text(dl_desk, "Ship v2.4"));
    assert(kui_ui::drawlist_has_text(dl_desk, "Step trains"));
    assert(kui_ui::drawlist_has_text(dl_desk, "Planner"));
    assert(kui_ui::drawlist_has_text(dl_desk, "Sign-off"));
    assert(kui_ui::drawlist_has_text(dl_desk, "Production"));

    // --- Mobile 390x844 (Dark, boxed at 358px matching AffectProStage 16px side padding) ---
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var ui_mob = kui_ui::Ui { .. };
    var dl_mob = kui_ui::DrawList { .. };
    kui::init(ui_mob);
    ui_mob.reduced_motion = true;
    var m_mob = kui_agent_metro_map::new("mob-metro");
    let mbase = kui_ui::eid_hash("mob-metro");
    metro_boxed_frame(m_mob, ui_mob, dl_mob, 358.0, 390.0, 844.0);
    metro_boxed_frame(m_mob, ui_mob, dl_mob, 358.0, 390.0, 844.0);

    let mcard_b = ui_mob.bounds_of(kui_agent_metro_map::card_eid(mbase));
    assert(mcard_b.size.width > 300.0 && mcard_b.size.width <= 358.5);
    assert(mcard_b.origin.x + mcard_b.size.width <= 390.0); // ZERO 560px mobile overflow!
    // Legend pills wrap cleanly within mobile card width
    let sup_leg_b = ui_mob.bounds_of(kui_agent_metro_map::legend_pill_eid(mbase, "support"));
    assert(sup_leg_b.origin.x + sup_leg_b.size.width <= mcard_b.origin.x + mcard_b.size.width + 1.0);

    // Open Station dialog on 390px mobile -> dialog fits cleanly inside card!
    click_eid(ui_mob, kui_agent_metro_map::station_eid(mbase, "signoff"));
    metro_boxed_frame(m_mob, ui_mob, dl_mob, 358.0, 390.0, 844.0);
    let mob_sdlg_b = ui_mob.bounds_of(kui_agent_metro_map::station_dialog_eid(mbase));
    assert(mob_sdlg_b.size.width > 220.0 && mob_sdlg_b.size.width <= mcard_b.size.width - 28.0);
    assert(mob_sdlg_b.origin.x >= mcard_b.origin.x);
    assert(mob_sdlg_b.origin.x + mob_sdlg_b.size.width <= mcard_b.origin.x + mcard_b.size.width);

    // Full-width 390x844 (without outer stage box) ALSO fits <= 390px!
    metro_frame(m_mob, ui_mob, dl_mob, 390.0, 844.0);
    metro_frame(m_mob, ui_mob, dl_mob, 390.0, 844.0);
    let mcard_full = ui_mob.bounds_of(kui_agent_metro_map::card_eid(mbase));
    assert(mcard_full.size.width <= 390.5);

    // --- Session-isolated `demo(ui)` across `preview_slot` ---
    kui::reset_theme();
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    let base_a = kui_ui::eid_hash("agent-metro-map");
    let base_b = kui_ui::eid_hash("agent-metro-map-1");

    // Mutate session A: open `signoff` and approve it!
    click_eid(ui_a, kui_agent_metro_map::station_eid(base_a, "signoff"));
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    click_eid(ui_a, kui_agent_metro_map::approve_station_eid(base_a));
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Approved Sign-off"));

    // Session B must remain completely isolated (no toast, signoff still Waiting with Approve button)!
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl_b, "Approved Sign-off"));
    click_eid(ui_b, kui_agent_metro_map::station_eid(base_b, "signoff"));
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_b, "Needs approval"));
    assert(has_node_eid(ui_b, kui_agent_metro_map::approve_station_eid(base_b)));

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo` back to default Waiting signoff!
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Approved Sign-off"));
    click_eid(ui_fresh, kui_agent_metro_map::station_eid(base_a, "signoff"));
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Needs approval"));
}

fn main() {
    test_metro_diagonal_segments_preserve_exact_45_degree_slope();
    test_approving_waiting_signoff_station_advances_trains_cleanly();
    test_custom_dynamic_data_preserved_without_clobber();
    test_modals_non_dismiss_scrim_escape_approve_and_toast();
    test_keyboard_aria_roles_and_hover_spotlight();
    test_loading_empty_raf_motion_and_reduced_motion();
    test_desktop_mobile_responsive_and_demo_session_isolation();
    print("agent_metro_map_test: ALL 7 TESTS PASSED\n");
}
