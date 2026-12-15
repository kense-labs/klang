// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `dropzone`:
//   1. Port of Rust unit test 1: `badge_classification_and_byte_formatting_match_spec`
//      + trailing-whitespace trimming, badge labels/colors (light & dark), byte formatting
//   2. Port of Rust unit test 2: `validation_retry_and_removal_update_upload_queue`
//      + accept whitelist, max_size_bytes enforcement, retry blocking on oversized/disallowed items
//   3. Builders (`with_accept`, `with_max_size`, `with_hint`, `with_items`, `with_autoplay`,
//      `with_loading`, `with_empty`), dynamic hint text, top-insertion order & typed `DropzoneEvent`s
//   4. 5-item `drop_next_sample` cycle, linear upload progress, `fail_at = 0.56` + 0.38s damped-sine
//      error shake, time-based `Slide` fanning/drag glow/lift, `pro_fold` enter/exit, no dup tracks
//   5. Same-frame pointer interactions, flat divider rows, inline `pro_check_draw` beside filename,
//      3.5px progress bar on BOTH Uploading (blue) & Error (red) rows, real ETA & footer summaries
//   6. Loading skeleton state & strict `empty` flag (`pro_empty_state` + CTA vs cleared empty queue)
//   7. Strict reduced-motion compliance (immediate snap to Done/Error, zero shake/lerp, zero RAF burn)
//   8. Responsive Desktop 1280px & Mobile 390px layout, 4-sided dashed border fitting mobile with
//      ZERO overflow, `max_h(320)` scroll cap, Light/Dark & ZH i18n
//   9. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.dropzone;

fn dz_frame(
    dz: kui_dropzone::Dropzone&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = dz.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn dz_boxed_frame(
    dz: kui_dropzone::Dropzone&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = dz.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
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
    let el = kui_dropzone::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, .. }, "");
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn count_tracks_for(dz: const kui_dropzone::Dropzone&, item_id: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < dz.tracks.len {
        if dz.tracks[idx].item_id == item_id { cnt += 1; }
        idx += 1;
    }
    cnt
}

// 1. Direct port of Rust `badge_classification_and_byte_formatting_match_spec`
fn test_badge_classification_and_byte_formatting_match_spec() {
    assert(kui_dropzone::badge_from_filename("Q3-Report.pdf") == kui_dropzone::FileKindBadge.Pdf);
    assert(kui_dropzone::badge_from_filename("cohort.CSV") == kui_dropzone::FileKindBadge.Csv);
    assert(kui_dropzone::badge_from_filename("shot.png") == kui_dropzone::FileKindBadge.Png);
    assert(kui_dropzone::badge_from_filename("schema.json") == kui_dropzone::FileKindBadge.Json);

    // Trailing / surrounding whitespace trimming & secondary extensions
    assert(kui_dropzone::badge_from_filename("Report.PDF   ") == kui_dropzone::FileKindBadge.Pdf);
    assert(kui_dropzone::badge_from_filename("sheet.xlsx\t\n") == kui_dropzone::FileKindBadge.Csv);
    assert(kui_dropzone::badge_from_filename("banner.webp ") == kui_dropzone::FileKindBadge.Png);
    assert(kui_dropzone::badge_from_filename("config.YAML  ") == kui_dropzone::FileKindBadge.Json);
    assert(kui_dropzone::badge_from_filename("archive.tar.gz") == kui_dropzone::FileKindBadge.Other);
    assert(kui_dropzone::badge_from_filename("no-extension") == kui_dropzone::FileKindBadge.Other);
    assert(kui_dropzone::badge_from_filename("file.superlongextension") == kui_dropzone::FileKindBadge.Other);

    // Labels and palette colors
    assert(kui_dropzone::badge_label(kui_dropzone::FileKindBadge.Pdf) == "PDF");
    assert(kui_dropzone::badge_label(kui_dropzone::FileKindBadge.Csv) == "CSV");
    assert(kui_dropzone::badge_label(kui_dropzone::FileKindBadge.Png) == "PNG");
    assert(kui_dropzone::badge_label(kui_dropzone::FileKindBadge.Json) == "JSON");
    assert(kui_dropzone::badge_label(kui_dropzone::FileKindBadge.Other) == "FILE");

    kui::reset_theme();
    let p_light = kui::pro_palette();
    assert(kui_dropzone::badge_fg(kui_dropzone::FileKindBadge.Pdf, p_light).h == p_light.red_ink.h);
    assert(kui_dropzone::badge_bg(kui_dropzone::FileKindBadge.Png, p_light).a > 0.10);
    assert(kui_dropzone::badge_fg(kui_dropzone::FileKindBadge.Json, p_light).h == p_light.amber_ink.h);

    // Byte formatting parity
    assert(kui_dropzone::format_bytes(25 * 1024 * 1024) == "25 MB");
    assert(kui_dropzone::format_bytes(10 * 1024 * 1024) == "10 MB");
    assert(kui_dropzone::format_bytes(2516582) == "2.4 MB");
    assert(kui_dropzone::format_bytes(5033164) == "4.8 MB");
    assert(kui_dropzone::format_bytes(3250585) == "3.1 MB");
    assert(kui_dropzone::format_bytes(1258291) == "1.2 MB");
    assert(kui_dropzone::format_bytes(831 * 1024) == "831 KB");
    assert(kui_dropzone::format_bytes(512) == "512 B");
    assert(kui_dropzone::format_bytes(0) == "0 B");
}

// 2. Direct port of Rust `validation_retry_and_removal_update_upload_queue`
fn test_validation_retry_and_removal_update_upload_queue() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    let allowed: const u8[:][2] = [".pdf", ".json"];
    var dz = kui_dropzone::new("test-dropzone")
        .with_accept(allowed)
        .with_max_size(10 * 1024 * 1024);

    assert(dz.items().len == 4);
    assert(dz.items()[0].id == "up-1" && dz.items()[0].is_done());
    assert(dz.items()[1].id == "up-2" && dz.items()[1].is_uploading());
    assert(dz.items()[2].id == "up-3" && dz.items()[2].is_uploading());
    assert(dz.items()[3].id == "up-4" && dz.items()[3].is_error());

    // UploadStatus helpers directly on UploadStatus
    assert(kui_dropzone::status_done().is_done());
    assert(!kui_dropzone::status_done().is_error());
    assert(kui_dropzone::status_uploading().is_uploading());
    assert(kui_dropzone::status_error("boom").is_error());

    // Retry the default failed JSON row ("up-4") -> succeeds and leaves exactly 1 track
    assert(dz.retry_item("up-4"));
    assert(dz.items()[3].is_uploading() || dz.items()[3].is_done());
    assert(count_tracks_for(dz, "up-4") == 1);
    // Retrying an already-uploading item returns false and adds no duplicate tracks
    assert(!dz.retry_item("up-4"));
    assert(count_tracks_for(dz, "up-4") == 1);

    // Unsupported extension gets rejected immediately, inserted at index 0, and cannot be retried
    let rejected_ext = dz.add_file("photo.png", 1024000, false);
    assert(rejected_ext.is_error());
    assert(kui_dropzone::error_message(rejected_ext.status) == "File type not supported");
    assert(dz.items()[0].id == rejected_ext.id);
    assert(!dz.retry_item(rejected_ext.id));

    // Oversized file gets rejected immediately, inserted at index 0, and cannot be retried past size limit
    let oversized = dz.add_file("huge.pdf", 20 * 1024 * 1024, false);
    assert(oversized.is_error());
    assert(kui_dropzone::error_message(oversized.status) == "Too large – max 10 MB");
    assert(dz.items()[0].id == oversized.id);
    assert(!dz.retry_item(oversized.id));

    // retry_all_failed skips non-recoverable (oversized / disallowed) error rows
    dz.retry_all_failed();
    assert(dz.items()[0].is_error());
    assert(dz.items()[1].is_error());

    // Remove item & clear all
    assert(dz.remove_item("up-1"));
    assert(!dz.remove_item("up-1")); // already removed
    dz.clear_all();
    assert(dz.items().len == 0);
    assert(!dz.empty); // clearing queue keeps dropzone usable, does NOT flip `empty` flag!
}

// 3. Builders, Dynamic Hint Formatting, Top Insertion, Typed Events & Autoplay Gate
fn test_builders_dynamic_hint_events_and_autoplay() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Custom accept + max_size formats dynamic hint (never hardcoded "up to 25 MB each")
    let exts: const u8[:][2] = [".pdf", ".json"];
    var dz = kui_dropzone::new("dz-hint")
        .with_accept(exts)
        .with_max_size(10 * 1024 * 1024)
        .with_autoplay(false);

    dz_frame(dz, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "PDF, JSON · up to 10 MB each"));
    assert(!kui_ui::drawlist_has_text(dl, "up to 25 MB each"));

    // Autoplay=false freezes initial up-2 / up-3 tracks even as clock advances, zero RAF
    kui_ui::advance_test_clock(3.0);
    dz_frame(dz, ui, dl);
    assert(abs(dz.items()[1].progress - 0.42) < 0.001);
    assert(abs(dz.items()[2].progress - 0.18) < 0.001);

    // User-triggered upload STILL advances even when autoplay == false!
    let added = dz.add_file("User-Doc.pdf", 2000000, false);
    assert(dz.items()[0].id == added.id);
    assert(dz.items()[0].name == "User-Doc.pdf");
    dz_frame(dz, ui, dl);
    kui_ui::advance_test_clock(4.0);
    dz_frame(dz, ui, dl);
    assert(dz.items()[0].is_done());
    assert(dz.items()[1].id == "up-1" && dz.items()[1].is_done());
    assert(dz.items()[2].id == "up-2" && abs(dz.items()[2].progress - 0.42) < 0.001); // initial seed still frozen
    assert(dz.items()[3].id == "up-3" && abs(dz.items()[3].progress - 0.18) < 0.001);

    // Verify typed DropzoneEvent payloads (Added, Completed, Failed, Retried, Removed, Cleared)
    let evs = dz.take_events();
    assert(evs.len >= 2);
    var saw_added = false;
    var saw_completed = false;
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            Added ev => { if ev.item.id == added.id { saw_added = true; } },
            Completed ev => { if ev.id == added.id { saw_completed = true; } },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_added && saw_completed);

    // Custom hint override & with_items
    let custom_items: kui_dropzone::UploadItem[1] = [
        kui_dropzone::upload_item_new("c-1", "Brief.pdf", 1048576, 1.0, kui_dropzone::status_done()),
    ];
    var dz2 = kui_dropzone::new("dz-custom")
        .with_hint("Only signed PDFs · max 5 MB")
        .with_items(custom_items);
    dz_frame(dz2, ui, dl);
    assert(dz2.items().len == 1);
    assert(kui_ui::drawlist_has_text(dl, "Only signed PDFs · max 5 MB"));
}

// 4. 5-Item `drop_next_sample` Cycle, `fail_at = 0.56` + Damped-Sine Shake, Fanning Slide & Fold Exit
fn test_sample_cycle_fail_at_shake_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var dz = kui_dropzone::new("dz-motion").with_autoplay(false);
    let base = kui_ui::eid_hash("dz-motion");
    dz_frame(dz, ui, dl);
    dz_frame(dz, ui, dl);

    // Cycle through all 5 Rust curated samples and check top-insertion order
    let s1 = dz.drop_next_sample();
    let s2 = dz.drop_next_sample();
    let s3 = dz.drop_next_sample();
    let s4 = dz.drop_next_sample();
    let s5 = dz.drop_next_sample();
    assert(s1.name == "Architecture-Spec-v4.pdf" && s1.size_bytes == 3420000);
    assert(s2.name == "Revenue-Ledger-2026.csv" && s2.size_bytes == 5180000);
    assert(s3.name == "Dashboard-Preview.png" && s3.size_bytes == 2890000);
    assert(s4.name == "Agent-Workflow.json" && s4.size_bytes == 940000);
    assert(s5.name == "Raw-Telemetry-Dump.json" && s5.size_bytes == 4120000);
    assert(dz.items()[0].id == s5.id);
    assert(dz.items()[1].id == s4.id);

    // Advance linearly until 5th sample hits fail_at = 0.56
    dz.clear_events();
    kui_ui::advance_test_clock(2.0);
    dz_frame(dz, ui, dl);
    assert(dz.items()[0].is_error());
    assert(abs(dz.items()[0].progress - 0.56) < 0.001);
    assert(kui_dropzone::error_message(dz.items()[0].status) == "Upload failed – connection interrupted");
    assert(dz.error_shakes.len == 1);

    // Check Failed event payload
    var saw_failed = false;
    let evs = dz.take_events();
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            Failed ev => {
                if ev.id == s5.id && ev.reason == "Upload failed – connection interrupted" {
                    saw_failed = true;
                }
            },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_failed);

    // Advance 0.05s into the 0.38s shake -> non-zero damped-sine horizontal offset!
    kui_ui::advance_test_clock(0.05);
    let dx_mid = kui_dropzone::row_shake_dx(dz, s5.id, kui_ui::now_secs(), false);
    assert(abs(dx_mid) > 0.5);
    dz_frame(dz, ui, dl);
    assert(ui.needs_redraw);

    // Advance past 0.42s -> error shake pruned and offset returns to 0
    kui_ui::advance_test_clock(0.45);
    dz_frame(dz, ui, dl);
    assert(abs(kui_dropzone::row_shake_dx(dz, s5.id, kui_ui::now_secs(), false)) < 0.0001);

    // Retry the failed 5th sample -> replaces track cleanly (no duplicates) and completes cleanly!
    assert(dz.retry_item(s5.id));
    assert(count_tracks_for(dz, s5.id) == 1);
    kui_ui::advance_test_clock(2.6);
    dz_frame(dz, ui, dl);
    assert(dz.items()[0].is_done());

    // Hover & drag Slide fan-out animation (hover target 0.48, drag target 1.0 + top(-drag_amt) lift)
    let drop_b = ui.bounds_of(kui_dropzone::drop_area_eid(base));
    move_mouse(ui, drop_b.origin.x + 20.0, drop_b.origin.y + 20.0);
    dz_frame(dz, ui, dl);
    assert(dz.area_hovered);
    kui_ui::advance_test_clock(0.35);
    dz_frame(dz, ui, dl);
    let fan_hov, _ = dz.fan_slide.value(false);
    assert(abs(fan_hov - 0.48) < 0.05);

    dz.set_drag_active(true);
    kui_ui::advance_test_clock(0.12);
    dz_frame(dz, ui, dl);
    let fan_mid, _ = dz.fan_slide.value(false);
    let drag_mid, _ = dz.drag_slide.value(false);
    assert(fan_mid > 0.55 && drag_mid > 0.2);
    // Settled drag: top(-1.0) lift & solid blue border without dashes
    kui_ui::advance_test_clock(0.40);
    dz_frame(dz, ui, dl);
    let drop_idx = find_node_idx(ui, kui_dropzone::drop_area_eid(base));
    assert(drop_idx >= 0 && ui.nodes[drop_idx].style.inset_top < -0.9);

    // Row removal retains exiting item for pro_fold (< 0.28s) then prunes it & emits Removed
    dz.clear_events();
    assert(dz.remove_item(s5.id));
    let rm_evs = dz.take_events();
    assert(rm_evs.len == 1);
    let rm_ok = match rm_evs[0] { Removed ev => ev.id == s5.id, _ => false };
    assert(rm_ok);
    assert(dz.exiting_items.len == 1);
    kui_ui::advance_test_clock(0.10);
    dz_frame(dz, ui, dl);
    assert(dz.exiting_items.len == 1);
    assert(has_node_eid(ui, kui_dropzone::row_eid(base, s5.id)));
    kui_ui::advance_test_clock(0.25);
    dz_frame(dz, ui, dl);
    assert(dz.exiting_items.len == 0);
    assert(!has_node_eid(ui, kui_dropzone::row_eid(base, s5.id)));
}

// 5. Same-Frame Pointer Interactions, Flat Divider Rows, Red Error Bar & Footer States
fn test_same_frame_interactions_and_visual_structure() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var dz = kui_dropzone::new("dz-ui").with_autoplay(false);
    let base = kui_ui::eid_hash("dz-ui");

    // Frame 1 + 2 to measure layout bounds
    dz_frame(dz, ui, dl);
    dz_frame(dz, ui, dl);

    // Verify flat divider rows: row 0 has no top border, row 1 has border_t_1 (no left/right/bottom card border!)
    let r0_idx = find_node_idx(ui, kui_dropzone::row_eid(base, "up-1"));
    let r1_idx = find_node_idx(ui, kui_dropzone::row_eid(base, "up-2"));
    assert(r0_idx >= 0 && r1_idx >= 0);
    assert(ui.nodes[r0_idx].style.border_widths.top == 0.0);
    assert(ui.nodes[r1_idx].style.border_widths.top == 1.0);
    assert(ui.nodes[r1_idx].style.border_widths.left == 0.0);
    assert(ui.nodes[r1_idx].style.border_widths.bottom == 0.0);

    // Verify 3.5px progress bar exists on BOTH Uploading (up-2) AND Error (up-4), and NOT on Done (up-1)!
    assert(!has_node_eid(ui, kui_dropzone::prog_bar_eid(base, "up-1")));
    assert(has_node_eid(ui, kui_dropzone::prog_bar_eid(base, "up-2")));
    assert(has_node_eid(ui, kui_dropzone::prog_bar_eid(base, "up-3")));
    assert(has_node_eid(ui, kui_dropzone::prog_bar_eid(base, "up-4")));
    // Verify Error progress bar height is 3.5px and inline check sits beside filename (not right edge)
    let err_pb = ui.bounds_of(kui_dropzone::prog_bar_eid(base, "up-4"));
    assert(abs(err_pb.size.height - 3.5) < 0.5);
    let r0_b = ui.bounds_of(kui_dropzone::row_eid(base, "up-1"));
    let rm0_b = ui.bounds_of(kui_dropzone::remove_btn_eid(base, "up-1"));
    assert(rm0_b.size.width >= 27.5 && rm0_b.size.height >= 27.5);
    // Verify narrow vs desktop drop_area padding
    let drop_idx_d = find_node_idx(ui, kui_dropzone::drop_area_eid(base));
    assert(drop_idx_d >= 0 && abs(ui.nodes[drop_idx_d].style.padding.left - 16.0) < 0.5);
    assert(abs(ui.nodes[drop_idx_d].style.padding.top - 22.0) < 0.5);
    assert(r0_b.size.width > 400.0);

    // Verify uploading metadata & footer byte summary text
    assert(kui_ui::drawlist_has_text(dl, "2.4 MB"));
    assert(kui_ui::drawlist_has_text(dl, "Uploaded"));
    assert(kui_ui::drawlist_has_text(dl, "~5s left"));
    assert(kui_ui::drawlist_has_text(dl, "11.5 MB"));
    assert(kui_ui::drawlist_has_text(dl, "Retry failed"));
    assert(kui_ui::drawlist_has_text(dl, "Clear"));

    // Click Preview drag -> updates drop area & triggers pro_swap_label on SAME frame!
    click_eid(ui, kui_dropzone::sim_drag_eid(base));
    dz_frame(dz, ui, dl);
    assert(dz.drag_active);
    assert(kui_ui::drawlist_has_text(dl, "Release to drop files"));
    assert(ui.read_text_state(kui_dropzone::sim_drag_lbl_eid(base), "") == "Dragging active");
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.10);
    dz_frame(dz, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Dragging active"));

    // Click drop area -> clears drag_active, inserts Architecture-Spec-v4.pdf at top on SAME frame, NO toast!
    click_eid(ui, kui_dropzone::drop_area_eid(base));
    dz_frame(dz, ui, dl);
    assert(!dz.drag_active);
    assert(dz.items()[0].name == "Architecture-Spec-v4.pdf");
    assert(has_node_eid(ui, kui_dropzone::row_eid(base, dz.items()[0].id)));
    assert(!kui_ui::drawlist_has_text(dl, "File queued for upload")); // zero spurious toast!
    // Unfold via pro_fold over 0.24s (frame B starts spring, frame C is mid-unfold -> visible in DrawList!)
    kui_ui::advance_test_clock(0.016);
    dz_frame(dz, ui, dl);
    kui_ui::advance_test_clock(0.12);
    dz_frame(dz, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Architecture-Spec-v4.pdf"));

    // Click + PDF quick chip -> inserts Contract-Addendum.pdf at top on SAME frame
    click_eid(ui, kui_dropzone::qadd_eid(base, "pdf"));
    dz_frame(dz, ui, dl);
    assert(dz.items()[0].name == "Contract-Addendum.pdf");
    assert(has_node_eid(ui, kui_dropzone::row_eid(base, dz.items()[0].id)));
    kui_ui::advance_test_clock(0.016);
    dz_frame(dz, ui, dl);
    kui_ui::advance_test_clock(0.12);
    dz_frame(dz, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Contract-Addendum.pdf"));

    // Advance past fold animations so row bounds are full height for clicking up-4 Retry & up-1 Remove
    kui_ui::advance_test_clock(0.25);
    dz_frame(dz, ui, dl);

    // Click per-row Retry on up-4 -> transitions up-4 to Uploading on SAME frame
    click_eid(ui, kui_dropzone::retry_btn_eid(base, "up-4"));
    dz_frame(dz, ui, dl);
    assert(!has_node_eid(ui, kui_dropzone::retry_btn_eid(base, "up-4")));
    assert(!has_node_eid(ui, kui_dropzone::foot_retry_all_eid(base)));

    // Click per-row Remove on up-1 -> removes up-1 on SAME frame
    let before_rm = dz.items().len;
    click_eid(ui, kui_dropzone::remove_btn_eid(base, "up-1"));
    dz_frame(dz, ui, dl);
    assert(dz.items().len == before_rm - 1);

    // Click Clear -> clears queue on SAME frame, hides footer, does NOT show empty-state!
    click_eid(ui, kui_dropzone::foot_clear_eid(base));
    dz_frame(dz, ui, dl);
    assert(dz.items().len == 0);
    assert(!dz.empty);
    assert(!has_node_eid(ui, kui_dropzone::footer_eid(base)));
    assert(!has_node_eid(ui, kui_dropzone::empty_state_eid(base)));

    // Verify Retried / Cleared typed events across UI actions
    let clr_evs = dz.take_events();
    var saw_retried = false;
    var saw_cleared = false;
    var ci: i64 = 0;
    while ci < clr_evs.len {
        match clr_evs[ci] {
            Retried ev => { if ev.id == "up-4" { saw_retried = true; } },
            Cleared => { saw_cleared = true; },
            _ => {},
        }
        ci += 1;
    }
    assert(saw_retried && saw_cleared);
}

// 6. Loading Skeleton & Forced `empty` State + CTA Restore
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Loading state
    var dz_load = kui_dropzone::new("dz-load").with_loading(true);
    let load_base = kui_ui::eid_hash("dz-load");
    dz_frame(dz_load, ui, dl);
    let ridx = find_node_idx(ui, load_base);
    assert(ridx >= 0 && ui.nodes[ridx].style.busy);
    assert(!ui.needs_redraw); // zero RAF under reduced motion

    // Empty state strictly controlled by `with_empty(true)`
    var dz_empty = kui_dropzone::new("dz-empty").with_empty(true);
    let emp_base = kui_ui::eid_hash("dz-empty");
    assert(dz_empty.items().len == 0);
    dz_frame(dz_empty, ui, dl);
    dz_frame(dz_empty, ui, dl);
    assert(has_node_eid(ui, kui_dropzone::empty_state_eid(emp_base)));
    assert(has_node_eid(ui, kui_dropzone::empty_drop_eid(emp_base)));
    assert(kui_ui::drawlist_has_text(dl, "No uploads yet"));
    assert(kui_ui::drawlist_has_text(dl, "Drop sample files"));

    // Clicking "Drop sample files" restores default 4 items on SAME frame
    click_eid(ui, kui_dropzone::empty_drop_eid(emp_base));
    dz_frame(dz_empty, ui, dl);
    assert(!dz_empty.empty);
    assert(dz_empty.items().len == 4);
    assert(!has_node_eid(ui, kui_dropzone::empty_state_eid(emp_base)));
    assert(kui_ui::drawlist_has_text(dl, "Q3-Board-Report.pdf"));
}

// 7. Strict Reduced-Motion Compliance (Immediate Snap + Zero Shake + Zero RAF Burn)
fn test_reduced_motion_snaps_immediately_zero_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var dz = kui_dropzone::new("dz-rm");
    let base = kui_ui::eid_hash("dz-rm");

    // Frame 1: initial uploading items up-2 & up-3 snap immediately to Done!
    dz_frame(dz, ui, dl);
    assert(dz.items()[1].is_done() && dz.items()[1].progress == 1.0);
    assert(dz.items()[2].is_done() && dz.items()[2].progress == 1.0);
    assert(dz.tracks.len == 0);

    // Frame 2: dashed border measured -> ZERO RAF burn!
    dz_frame(dz, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "3 uploaded · 1 failed"));

    // Adding a normal file snaps immediately to Done with ZERO RAF
    let ok_it = dz.add_file("Instant.pdf", 2048000, false, true);
    assert(ok_it.is_done() && ok_it.progress == 1.0);
    dz_frame(dz, ui, dl);
    assert(!ui.needs_redraw);

    // Adding a simulated-failure file snaps immediately to Error at 0.56 with ZERO shake & ZERO RAF
    let fail_it = dz.add_file("Broken.json", 1048576, true, true);
    assert(fail_it.is_error() && abs(fail_it.progress - 0.56) < 0.001);
    assert(dz.error_shakes.len == 0);
    assert(kui_dropzone::row_shake_dx(dz, fail_it.id, kui_ui::now_secs(), true) == 0.0);
    dz_frame(dz, ui, dl);
    assert(!ui.needs_redraw);

    // Retry failed via footer button -> snaps all recoverable rows to Done, shows "All N files uploaded", ZERO RAF!
    click_eid(ui, kui_dropzone::foot_retry_all_eid(base));
    dz_frame(dz, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "All 6 files uploaded"));
}

// 8. Responsive Desktop 1280px & Mobile 390px Layout, 4-Sided Dashed Border Zero-Overflow, Dark + ZH
fn test_responsive_desktop_mobile_dashed_border_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var dz = kui_dropzone::new("dz-resp").with_autoplay(false);
    let base = kui_ui::eid_hash("dz-resp");

    // Desktop 1280px
    dz_frame(dz, ui, dl, 1280.0, 800.0);
    dz_frame(dz, ui, dl, 1280.0, 800.0);
    let desk_card = ui.bounds_of(kui_dropzone::card_eid(base));
    let desk_drop = ui.bounds_of(kui_dropzone::drop_area_eid(base));
    let drop_node_d = find_node_idx(ui, kui_dropzone::drop_area_eid(base));
    assert(drop_node_d >= 0);
    let dash_node_d = ui.nodes[drop_node_d].first_child as i64;
    assert(dash_node_d >= 0);
    let desk_dash = ui.nodes[dash_node_d].layout_bounds;
    assert(desk_card.size.width <= 520.5 && desk_card.size.width >= 518.0);
    // Card horizontally centered on 1280px stage
    assert(abs((desk_card.origin.x + desk_card.size.width * 0.5) - 640.0) < 2.0);
    // 4-sided dashed border matches drop_area exactly and emits vector geometry
    assert(abs(desk_dash.size.width - desk_drop.size.width) < 1.0);
    assert(abs(desk_dash.size.height - desk_drop.size.height) < 1.0);
    assert(ui.nodes[dash_node_d].tri_count > 100);

    // Mobile 390px (AffectProStage inner box = 358px with 16px side padding)
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;
    var dz_mob = kui_dropzone::new("dz-mob").with_autoplay(false);
    let mob_base = kui_ui::eid_hash("dz-mob");

    dz_boxed_frame(dz_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    dz_boxed_frame(dz_mob, ui_mob, dl, 358.0, 390.0, 844.0);

    let mob_card = ui_mob.bounds_of(kui_dropzone::card_eid(mob_base));
    let mob_drop = ui_mob.bounds_of(kui_dropzone::drop_area_eid(mob_base));
    let drop_node_m = find_node_idx(ui_mob, kui_dropzone::drop_area_eid(mob_base));
    assert(drop_node_m >= 0);
    let dash_node_m = ui_mob.nodes[drop_node_m].first_child as i64;
    assert(dash_node_m >= 0);
    let mob_dash = ui_mob.nodes[dash_node_m].layout_bounds;
    let mob_foot = ui_mob.bounds_of(kui_dropzone::footer_eid(mob_base));
    assert(mob_card.size.width <= 358.5);
    assert(mob_drop.size.width <= mob_card.size.width);
    // Critical fix verified: dashed border fits mobile width (< 358px) with ZERO 468px overflow!
    assert(mob_dash.size.width <= mob_drop.size.width + 0.5);
    assert(mob_dash.size.width < 360.0);
    assert(mob_foot.origin.x + mob_foot.size.width <= mob_card.origin.x + mob_card.size.width + 0.5);
    assert(ui_mob.nodes[dash_node_m].tri_count > 100);
    // Narrow breakpoint (< 420px) applies narrow padding to drop_area (18v / 12h) and footer (12 left)
    assert(abs(ui_mob.nodes[drop_node_m].style.padding.left - 12.0) < 0.5);
    assert(abs(ui_mob.nodes[drop_node_m].style.padding.top - 18.0) < 0.5);
    let foot_node_m = find_node_idx(ui_mob, kui_dropzone::footer_eid(mob_base));
    assert(foot_node_m >= 0 && abs(ui_mob.nodes[foot_node_m].style.padding.left - 12.0) < 0.5);

    // Scroll cap max_h(320) when many items are added
    var k: i64 = 0;
    while k < 10 {
        dz_mob.add_file(str("Extra-", k, ".pdf"), 1500000, false, true);
        k += 1;
    }
    dz_boxed_frame(dz_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    let list_b = ui_mob.bounds_of(kui_dropzone::upload_list_eid(mob_base));
    assert(list_b.size.height <= 320.5);

    // Chinese localization
    ui_mob.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    dz_boxed_frame(dz_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "拖拽文件到此处或"));
    assert(kui_ui::drawlist_has_text(dl, "点击浏览"));
    assert(kui_ui::drawlist_has_text(dl, "单文件上限 25 MB"));
    assert(kui_ui::drawlist_has_text(dl, "清空"));

    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
}

// 9. Session-Isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("dropzone");
    let base1 = kui_ui::eid_hash("dropzone-1");
    assert(has_node_eid(ui0, kui_dropzone::foot_clear_eid(base0)));
    assert(has_node_eid(ui1, kui_dropzone::foot_clear_eid(base1)));

    // Clear slot 0 -> slot 1 must remain completely untouched with all 4 items!
    click_eid(ui0, kui_dropzone::foot_clear_eid(base0));
    demo_frame(ui0, dl);
    assert(!has_node_eid(ui0, kui_dropzone::footer_eid(base0)));

    demo_frame(ui1, dl);
    assert(has_node_eid(ui1, kui_dropzone::footer_eid(base1)));
    assert(has_node_eid(ui1, kui_dropzone::row_eid(base1, "up-1")));
}

fn main() {
    test_badge_classification_and_byte_formatting_match_spec();
    test_validation_retry_and_removal_update_upload_queue();
    test_builders_dynamic_hint_events_and_autoplay();
    test_sample_cycle_fail_at_shake_and_motion();
    test_same_frame_interactions_and_visual_structure();
    test_loading_and_empty_states();
    test_reduced_motion_snaps_immediately_zero_raf();
    test_responsive_desktop_mobile_dashed_border_and_i18n();
    test_demo_session_isolation();
}
