// Source scenarios from AppDirectoryBlock and the independently built Rust Web gallery.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.app_directory;

fn draw_directory(st: kui_app_directory::AppDirectoryBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, 1600.0);
    let el = st.render(ui);
    kui_ui::finish_frame(ui, dl, el.idx);
    ui.clear_events();
}

fn test_directory_responsive_grid_and_menu() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_app_directory::new();
    let base = kui_ui::eid_hash(st.id_str);
    let cards = kui_ui::eid_child(base, "card");
    let slack = kui_ui::eid_child(cards, "slack");
    let notion = kui_ui::eid_child(cards, "notion");
    draw_directory(st, ui, dl);
    let first = ui.bounds_of(slack);
    assert(first.origin.x == 36.0 && first.origin.y == 239.0);
    assert(first.size.width == 405.0 && first.size.height == 164.0);
    assert(ui.bounds_of(notion).origin.x == 453.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 2)));
    draw_directory(st, ui, dl);
    let menu = ui.bounds_of(kui_ui::eid_child(base, "menu"));
    assert(st.filter_menu_open && menu.origin.y == 148.0 && menu.size.width == 188.0);
    assert(ui.bounds_of(slack).origin.y == first.origin.y);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 11)));
    draw_directory(st, ui, dl);
    assert(!st.filter_menu_open && st.event == kui_app_directory::AppDirectoryEvent.FilterChanged);
    assert(st.visible_app_indices(false).len == 1 && ui.bounds_of(slack).size.width == first.size.width);
    st.status_filter = kui_app_directory::AppStatusFilter.All;
    draw_directory(st, ui, dl, 390.0);
    let phone = ui.bounds_of(slack);
    assert(phone.origin.x == 16.0 && phone.origin.y == 273.0 && phone.size.width == 358.0);
    assert(ui.bounds_of(notion).origin.y == 449.0);
    draw_directory(st, ui, dl, 1120.0);
    let wide = ui.bounds_of(slack);
    assert(wide.origin.x == 252.0 && wide.origin.y == 199.0 && abs(wide.size.width - 269.33) < 0.1);
    assert(ui.bounds_of(kui_ui::eid_child(cards, "linear")).origin.y == wide.origin.y);
    draw_directory(st, ui, dl, 960.0);
    assert(ui.bounds_of(slack).origin.x == 36.0);
    draw_directory(st, ui, dl, 560.0);
    assert(ui.bounds_of(slack).origin.x == 16.0 && ui.bounds_of(notion).origin.y > ui.bounds_of(slack).origin.y);
}

fn test_directory_query_keyboard_localization_and_reset() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_app_directory::new();
    let base = kui_ui::eid_hash(st.id_str);
    draw_directory(st, ui, dl);
    assert(st.connected_count() == 1 && st.category_count(0) == 8 && st.category_count(1) == 18);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 24)));
    draw_directory(st, ui, dl);
    assert(st.active_cat_idx == 4 && st.visible_app_indices(false).len == 2);
    kui_ui::type_text(ui, "/");
    draw_directory(st, ui, dl);
    assert(ui.is_focused(st.search.id) && st.query().len == 0);
    kui_ui::type_text(ui, "  GOogle ");
    draw_directory(st, ui, dl);
    assert(st.query() == "GOogle" && st.visible_app_indices(false).len == 3);
    assert(kui_ui::drawlist_has_text(dl, "Gmail") && kui_ui::drawlist_has_text(dl, "Search results"));
    kui_ui::press_key(ui, "Escape");
    draw_directory(st, ui, dl);
    assert(st.query().len == 0 && st.visible_app_indices(false).len == 2);
    ui.chinese = true;
    kui_ui::type_text(ui, "工单");
    draw_directory(st, ui, dl);
    assert(st.visible_app_indices(true).len > 0 && st.visible_app_indices(false).len == 0);
    kui_ui::press_key(ui, "a", false, true);
    kui_ui::type_text(ui, "unknown-name");
    draw_directory(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "重置筛选"));
    assert(kui_ui::click_id(ui, "app-directory-rstf"));
    draw_directory(st, ui, dl);
    assert(st.active_cat_idx == 1 && st.query().len == 0 && st.visible_app_indices(true).len == 18);
    st.status_filter = kui_app_directory::AppStatusFilter.VerifiedOnly;
    assert(st.visible_app_indices(true).len == 17);
    st.with_apps([]);
    draw_directory(st, ui, dl);
    assert(kui_ui::click_id(ui, "app-directory-restore"));
    draw_directory(st, ui, dl);
    assert(st.apps.len == 18 && st.connected_count() == 1 && st.active_cat_idx == 0);
}

fn test_directory_modal_isolation_auth_switch_and_editing() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_app_directory::new();
    let base = kui_ui::eid_hash(st.id_str);
    let stripe = kui_ui::eid_index(base, 105);
    let slack = kui_ui::eid_index(base, 100);
    draw_directory(st, ui, dl);
    assert(kui_ui::click_eid(ui, stripe));
    draw_directory(st, ui, dl);
    assert(st.modal_app_idx == 5 && st.modal_auth == kui_app_directory::AppAuthKind.ApiKey);
    let modal = ui.bounds_of(kui_ui::eid_child(base, "dialog"));
    assert(modal.origin.x == 247.0 && modal.size.width == 400.0 && abs(modal.size.height - 273.0) < 2.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 150)));
    draw_directory(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Requested permissions") && kui_ui::drawlist_has_text(dl, "Authorize Stripe"));
    assert(kui_ui::click_eid(ui, slack));
    draw_directory(st, ui, dl);
    assert(st.modal_app_idx < 0 && st.connected_mask == 1);
    assert(kui_ui::click_eid(ui, stripe));
    draw_directory(st, ui, dl);
    assert(kui_ui::click_eid(ui, st.demo_key.id));
    draw_directory(st, ui, dl);
    kui_ui::type_text(ui, "DEMO");
    kui_ui::press_key(ui, "Backspace");
    draw_directory(st, ui, dl);
    assert(st.demo_key.value == "•••" && !kui_ui::drawlist_has_text(dl, "DEM"));
    kui_ui::press_key(ui, "Return");
    draw_directory(st, ui, dl);
    assert(st.connected_count() == 2 && st.modal_app_idx == -1 && st.demo_key.value.len == 0);
    assert(st.event == kui_app_directory::AppDirectoryEvent.Toggled && st.event_app_idx == 5);
    assert(kui_ui::hover_eid(ui, stripe));
    draw_directory(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Disconnect"));
    assert(kui_ui::click_eid(ui, stripe));
    draw_directory(st, ui, dl);
    assert(st.connected_mask == 1 && kui_ui::drawlist_has_text(dl, "Disconnected Stripe"));
}

fn test_directory_motion_and_toast_pause() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);
    var st = kui_app_directory::new();
    let base = kui_ui::eid_hash(st.id_str);
    let menu = kui_ui::eid_child(base, "menu");
    draw_directory(st, ui, dl);
    st.filter_menu_open = true;
    draw_directory(st, ui, dl);
    kui_ui::advance_test_clock(0.04);
    draw_directory(st, ui, dl);
    let during = ui.bounds_of(menu).origin.y;
    assert(during > 148.0 && during < 153.0);
    kui_ui::advance_test_clock(0.6);
    draw_directory(st, ui, dl);
    assert(ui.bounds_of(menu).origin.y == 148.0);
    kui_ui::press_key(ui, "Escape");
    draw_directory(st, ui, dl);
    assert(!st.filter_menu_open && kui_ui::drawlist_has_text(dl, "Verified"));
    st.toggle_app(1);
    kui_ui::advance_test_clock(0.6);
    draw_directory(st, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Verified") && kui_ui::drawlist_has_text(dl, "Connected Notion"));
    assert(kui_ui::hover_eid(ui, kui_ui::eid_child(base, "toast")));
    draw_directory(st, ui, dl);
    kui_ui::advance_test_clock(3.0);
    draw_directory(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Connected Notion"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 6.0, y: 8.0, .. }, "");
    draw_directory(st, ui, dl);
    kui_ui::advance_test_clock(2.1);
    draw_directory(st, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Connected Notion"));
    kui_ui::set_test_clock(false);
}
