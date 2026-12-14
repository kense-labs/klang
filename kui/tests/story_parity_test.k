// Regression cases for Rust FamilyStory, WorkspaceStory and EmbeddedStory.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.mod;
import kui_story from "../apps/story";
import kui_story.host;

fn frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, id: const u8[:], w: f32, h: f32) {
    var host = kui_story::story_host_new(id);
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let root = host.render_story(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_story_geometry_and_switch() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let h, y = kui_story::story_geometry("date-picker", 531.0);
    assert(h == 539.0 && y == 17.0);
    let h2, y2 = kui_story::story_geometry("date-picker", 532.0);
    assert(h2 == 583.0 && y2 == 33.0);
    assert(kui_story::is_fullbleed_story("kanban") && kui_story::is_fullbleed_story("agent-chat"));
    assert(!kui_story::is_fullbleed_story("approval-card"));
    frame(ui, dl, "switch", 760.0, 520.0);
    assert(kui_ui::hsla_eq(dl.clear_color, kui::paint_get().stage));
    let box = ui.bounds_of(kui_ui::eid_hash("digest"));
    assert(box.size.height == 44.0 && abs(box.origin.y - 221.0) < 0.1);
    let track = dl.quads[2];
    assert(track.rect.size.width == 42.0 && track.rect.size.height == 24.0);
    assert(track.corners.top_left == 12.0);
    assert(abs(dl.texts[0].x - track.rect.origin.x - 54.0) < 0.1);
    assert(kui_ui::click_id(ui, "digest"));
    frame(ui, dl, "switch", 760.0, 520.0);
    assert(!ui.focus_visible && !ui.nodes[kui_ui::find_node_by_id(ui, "digest")].style.checked);
}

fn test_theme_links_and_picker_anchors() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.chinese = true;
    frame(ui, dl, "theme-switch:split", 390.0, 220.0);
    assert(kui_ui::drawlist_has_text(dl, "切换主题"));
    assert(kui_ui::click_id(ui, "theme-switch-split"));
    frame(ui, dl, "theme-switch:split", 390.0, 220.0);
    assert(ui.dark_mode);
    frame(ui, dl, "date-picker", 390.0, 539.0);
    assert(kui_ui::drawlist_has_text(dl, "发布日期"));
    assert(abs(dl.texts[0].y - 17.0) < 0.1);
    frame(ui, dl, "date-range-picker", 760.0, 567.0);
    assert(dl.texts.len == 1);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_ui::eid_hash("kui-date-range-picker"), "trigger")));
    frame(ui, dl, "date-range-picker", 760.0, 567.0);
    assert(kui_ui::drawlist_has_text(dl, "近 7 天"));
    kui_ui::press_key(ui, "Escape");
    frame(ui, dl, "date-range-picker", 760.0, 567.0);
    assert(dl.texts.len == 1);
}

fn test_single_choice_keyboard_and_indicator() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let choices: (const u8[:])[2] = ["segmented-control", "radio-group"];
    for id in choices {
        frame(ui, dl, id, 390.0, 520.0);
        let base = kui_ui::eid_hash(id);
        let first = kui_ui::eid_index(base, 0);
        let last = kui_ui::eid_index(base, 2);
        assert(ui.tab_stops.len == 1 && ui.tab_stops[0] == first);
        if id == "segmented-control" {
            assert(ui.bounds_of(base).size.width == 222.0);
            assert(ui.bounds_of(first).size.height == 36.0);
            assert(!kui_ui::drawlist_has_text(dl, "Project view"));
        } else {
            assert(ui.bounds_of(first).size.height == 60.0);
            assert(ui.bounds_of(last).origin.y - ui.bounds_of(first).origin.y == 128.0);
        }
        ui.set_focus(first, true);
        kui_ui::press_key(ui, "Left");
        frame(ui, dl, id, 390.0, 520.0);
        assert(ui.is_focus_visible(last) && ui.tab_stops[0] == last);
        kui_ui::press_key(ui, "Down");
        frame(ui, dl, id, 390.0, 520.0);
        assert(ui.is_focus_visible(first) && ui.tab_stops[0] == first);
    }
}

fn test_button_feedback_preserves_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    frame(ui, dl, "button", 390.0, 520.0);
    let y = ui.bounds_of(kui_ui::eid_hash("btn-save")).origin.y;
    ui.clipboard_async = true;
    assert(kui_ui::click_id(ui, "btn-cp0"));
    frame(ui, dl, "button", 390.0, 520.0);
    assert(ui.clipboard_pending && ui.clipboard_buf[..] == "kui add button");
    assert(!kui_ui::drawlist_has_text(dl, "Link copied"));
    ui.clipboard_result = -1;
    frame(ui, dl, "button", 390.0, 520.0);
    assert(kui_ui::drawlist_has_text(dl, "Copy failed"));
    assert(ui.bounds_of(kui_ui::eid_hash("btn-save")).origin.y == y);
    kui_ui::advance_test_clock(1.81);
    frame(ui, dl, "button", 390.0, 520.0);
    assert(!kui_ui::drawlist_has_text(dl, "Copy failed"));
    assert(kui_ui::click_id(ui, "btn-up"));
    frame(ui, dl, "button", 390.0, 520.0);
    frame(ui, dl, "button", 390.0, 520.0);
    assert(!kui_ui::drawlist_has_text(dl, "Upload file"));
    kui_ui::advance_test_clock(1.21);
    frame(ui, dl, "button", 390.0, 520.0);
    assert(kui_ui::drawlist_has_text(dl, "Upload file"));
    kui_ui::set_test_clock(false);
}

fn test_usage_scroll_keeps_header_and_inspector_fixed() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let base = kui_ui::eid_hash("agent-usage");
    let main_id = kui_ui::eid_child(base, "usage-scroll");
    let inspector_id = kui_ui::eid_child(base, "inspector-scroll");
    frame(ui, dl, "agent-usage", 1152.0, 760.0);
    let before = ui.bounds_of(main_id);
    assert(before.origin.y > 0.0 && ui.bounds_of(inspector_id).origin.x > 800.0);
    kui_ui::wheel_at(ui, 430.0, 510.0, -6.0);
    frame(ui, dl, "agent-usage", 1152.0, 760.0);
    assert(ui.state_of(main_id).scroll_y > 100.0 && ui.state_of(inspector_id).scroll_y == 0.0);
    assert(ui.bounds_of(main_id).origin.y == before.origin.y);
    assert(kui_ui::drawlist_has_text(dl, "Open"));
    kui_ui::wheel_at(ui, 430.0, 510.0, 6.0);
    frame(ui, dl, "agent-usage", 1152.0, 760.0);
    assert(ui.state_of(main_id).scroll_y == 0.0);
}

fn test_date_grid_navigation_and_range_reopening() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    let id = "date-range-picker";
    let base = kui_ui::eid_hash("kui-date-range-picker");
    let trigger = kui_ui::eid_child(base, "trigger");
    let grid = kui_ui::eid_child(base, "grid");
    let val = kui_ui::eid_child(base, "val");
    let draft = kui_ui::eid_child(base, "draft");
    frame(ui, dl, id, 760.0, 567.0);
    let original = ui.state_of(val).int_val;
    frame(ui, dl, id, 390.0, 571.0);
    assert(kui_ui::click_eid(ui, trigger));
    frame(ui, dl, id, 390.0, 571.0);
    let end = kui::civil_from_serial(original + 6);
    assert(ui.is_focused(grid) && ui.state_of(val).float_val2 == end.year * 12 + end.month);
    kui_ui::press_key(ui, "Left");
    frame(ui, dl, id, 390.0, 571.0);
    assert(ui.state_of(grid).int_val == original + 5);
    kui_ui::press_key(ui, "Return");
    frame(ui, dl, id, 390.0, 571.0);
    kui_ui::press_key(ui, "Up");
    frame(ui, dl, id, 390.0, 571.0);
    assert(ui.state_of(draft).int_val == original - 2 && ui.state_of(draft).float_val == 7.0);
    assert(ui.state_of(val).int_val == original);
    kui_ui::press_key(ui, "Escape");
    frame(ui, dl, id, 390.0, 571.0);
    assert(ui.is_focused(trigger) && !ui.state_of(val).bool_val);
    let single = kui_ui::eid_hash("kui-date-picker-demo");
    frame(ui, dl, "date-picker", 390.0, 539.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(single, "trigger")));
    frame(ui, dl, "date-picker", 390.0, 539.0);
    let picker = kui_ui::eid_hash("demo:date-picker:state");
    let day = ui.state_of(picker).int_val;
    kui_ui::press_key(ui, "Right");
    frame(ui, dl, "date-picker", 390.0, 539.0);
    assert(ui.state_of(picker).int_val == day);
    kui_ui::press_key(ui, "Return");
    frame(ui, dl, "date-picker", 390.0, 539.0);
    assert(!ui.state_of(picker).bool_val && ui.state_of(picker).int_val == day + 1);
}

fn test_preview_sessions_keep_localized_link_drafts_separate() {
    var a = kui_ui::Ui { .. };
    var b = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(a);
    kui::init(b);
    a.preview_slot = 1;
    b.preview_slot = 2;
    b.chinese = true;
    let id = "link-unfurl";
    frame(a, dl, id, 760.0, 520.0);
    let en = "Found a place for the offsite, take a look\nhttps://airbnb.com/rooms/482139";
    let zh = "找到了一处团建场地，来看看\nhttps://airbnb.com/rooms/482139";
    assert(kui_ui::drawlist_has_text(dl, en));
    frame(b, dl, id, 760.0, 520.0);
    assert(kui_ui::drawlist_has_text(dl, zh));
    frame(a, dl, id, 760.0, 520.0);
    assert(kui_ui::drawlist_has_text(dl, en));
    a.chinese = true;
    frame(a, dl, id, 760.0, 520.0);
    assert(kui_ui::drawlist_has_text(dl, zh));
}
