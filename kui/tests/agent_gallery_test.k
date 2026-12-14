// AgentGalleryBlock interaction, positioning and transition contracts.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_gallery;

fn draw_gallery(st: kui_agent_gallery::AgentGalleryBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width, 740.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_gallery_breakpoints_tabs_and_navigation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_agent_gallery::new();
    let base = kui_ui::eid_hash(st.id_str);
    let panels = kui_ui::eid_child(base, "panel");
    let picks = kui_ui::eid_child(base, "pick");
    draw_gallery(st, ui, dl);
    assert(st.items.len == 7 && st.active_index == 3 && st.items[3].id == "churn-watch");
    let panel = ui.bounds_of(kui_ui::eid_index(panels, 5));
    assert(abs(panel.origin.x - 199.0) < 0.2 && panel.origin.y == 137.0);
    assert(abs(panel.size.width - 496.17) < 0.1 && panel.size.height == 468.0);
    assert(ui.bounds_of(kui_ui::eid_index(panels, 4)).size.width == 62.0);
    assert(kui_ui::drawlist_has_text(dl, "3.3h") && kui_ui::drawlist_has_text(dl, "97%"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(picks, 6)));
    draw_gallery(st, ui, dl);
    assert(st.active_index == 4 && st.event == kui_agent_gallery::AgentGalleryEvent.Selected);
    assert(kui_ui::drawlist_has_text(dl, "Onboarding coach") && kui_ui::drawlist_has_text(dl, "2.9h"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 31)));
    draw_gallery(st, ui, dl, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Google Calendar") && st.event == kui_agent_gallery::AgentGalleryEvent.TabChanged);
    let medium = ui.bounds_of(kui_ui::eid_index(panels, 6));
    assert(medium.origin.x == 68.0 && medium.size.width == 624.0 && medium.size.height == 436.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 30)));
    draw_gallery(st, ui, dl, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Playbook steps") && kui_ui::drawlist_has_text(dl, "Check connector status"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 33)));
    draw_gallery(st, ui, dl, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Safety guardrail"));
    draw_gallery(st, ui, dl, 390.0);
    let mobile = ui.bounds_of(kui_ui::eid_index(panels, 6));
    assert(mobile.origin.x == 56.0 && mobile.origin.y == 111.0 && mobile.size.width == 278.0 && mobile.size.height == 356.0);
    assert(kui_ui::drawlist_has_text(dl, "94%") && !kui_ui::drawlist_has_text(dl, "TIME SAVED"));
    kui_ui::press_key(ui, "End");
    draw_gallery(st, ui, dl);
    assert(st.active_index == 6);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(picks, 9)));
    draw_gallery(st, ui, dl);
    assert(st.active_index == 0);
    kui_ui::press_key(ui, "Left");
    draw_gallery(st, ui, dl);
    assert(st.active_index == 6);
    assert(kui_ui::click_id(ui, "agent-gallery-next"));
    draw_gallery(st, ui, dl);
    assert(st.active_index == 0);
}

fn test_gallery_composer_focus_note_ownership_and_recovery() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_agent_gallery::new();
    let base = kui_ui::eid_hash(st.id_str);
    draw_gallery(st, ui, dl);
    assert(kui_ui::click_eid(ui, st.composer.id));
    draw_gallery(st, ui, dl);
    kui_ui::type_text(ui, "  测试  ");
    kui_ui::press_key(ui, "Left");
    draw_gallery(st, ui, dl);
    assert(st.active_index == 3 && st.composer.cursor == st.composer.value.len - 1);
    kui_ui::press_key(ui, "Return");
    draw_gallery(st, ui, dl);
    assert(st.event == kui_agent_gallery::AgentGalleryEvent.ContextAdded && st.notes.len == 1);
    assert(st.notes[0].agent == "churn-watch" && st.notes[0].text == "测试" && st.composer.value.len == 0);
    kui_ui::type_text(ui, "Second");
    draw_gallery(st, ui, dl);
    assert(kui_ui::click_id(ui, "agent-gallery-addctx"));
    draw_gallery(st, ui, dl);
    assert(st.notes.len == 2);
    kui_ui::wheel_at(ui, 405.0, 482.0, -9.0);
    draw_gallery(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Second") && kui_ui::drawlist_has_text(dl, "测试"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "switcher")));
    draw_gallery(st, ui, dl);
    assert(st.active_index == 4 && !kui_ui::drawlist_has_text(dl, "Second"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "new")));
    draw_gallery(st, ui, dl);
    assert(st.event == kui_agent_gallery::AgentGalleryEvent.NewAgentRequested);
    st.with_items([]);
    draw_gallery(st, ui, dl);
    assert(kui_ui::click_id(ui, "agent-gallery-restore"));
    draw_gallery(st, ui, dl);
    assert(st.items.len == 7 && st.active_index == 3);
    st.with_default_index(99);
    assert(st.active_index == 6);
}

fn test_gallery_interrupted_track_preserves_width_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    var st = kui_agent_gallery::new();
    let panels = kui_ui::eid_child(kui_ui::eid_hash(st.id_str), "panel");
    let a = kui_ui::eid_index(panels, 5);
    let b = kui_ui::eid_index(panels, 6);
    draw_gallery(st, ui, dl);
    st.select_next();
    kui_ui::advance_test_clock(0.15);
    draw_gallery(st, ui, dl);
    let leaving = ui.bounds_of(a);
    let entering = ui.bounds_of(b);
    assert(leaving.size.width > 100.0 && entering.size.width > 100.0);
    assert(abs(leaving.size.width + entering.size.width - 558.17) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Churn watch") && kui_ui::drawlist_has_text(dl, "Onboarding coach"));
    st.select_prev();
    draw_gallery(st, ui, dl);
    assert(abs(ui.bounds_of(a).origin.x - leaving.origin.x) < 0.5);
    assert(abs(ui.bounds_of(b).size.width - entering.size.width) < 0.5);
    kui_ui::advance_test_clock(1.6);
    draw_gallery(st, ui, dl);
    assert(abs(ui.bounds_of(a).origin.x - 198.915) < 0.5 && ui.bounds_of(b).size.width == 62.0);
    kui_ui::set_test_clock(false);
}
