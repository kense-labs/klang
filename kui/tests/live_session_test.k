import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.live_session;

fn test_live_steer_updates_the_team() {
    var st = kui_live_session::new();
    assert(st.context.used_tokens() == 68400);
    assert(!st.send_steer_message(" \t"));
    st.mention_target_idx = 2;
    st.reply_msg_idx = 3;
    assert(st.send_steer_message("  定价 €20  "));
    let m .= st.messages[st.messages.len-1];
    assert(m.message_text() == "定价 €20" && m.to_idx == 2 && m.reply_idx == 3);
    assert(st.steps[2].status == kui_live_session::SessionStepStatus.Done && st.steps[2].note == m.message_text());
    for msg in st.messages { assert(!msg.needs_you); }
    assert(st.context.used_tokens() == 69600);
    assert(st.send_steer_message("second"));
    assert(st.steps[1].note == "second" && st.steps[2].note == "定价 €20");
    st.toggle_step(1);
    st.toggle_step(3);
    assert(st.status == kui_live_session::LiveSessionStatus.Done);
    st.toggle_step(0);
    assert(st.status == kui_live_session::LiveSessionStatus.Running);
}

fn draw_session(st: kui_live_session::LiveSessionBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1152.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,1500.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_live_actions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_live_session::new();
    draw_session(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"68.4k"));
    let id = kui_ui::eid_hash(st.id_str);
    let plan = kui_ui::eid_child(id,"plan");
    let ctx = kui_ui::eid_child(id,"context");
    let stream = kui_ui::eid_child(id,"stream");
    assert(ui.bounds_of(plan).origin.x == 820.0 && ui.bounds_of(plan).size.height == 237.0);
    assert(ui.bounds_of(ctx).origin.y == 269.0 && ui.bounds_of(ctx).size.height == 267.0);
    assert(ui.bounds_of(stream).origin.y == 54.0 && ui.bounds_of(stream).size.height == 392.0);
    assert(kui_ui::click_id(ui,"live-session-pause"));
    draw_session(st,ui,dl);
    assert(st.status == kui_live_session::LiveSessionStatus.Paused);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,501)));
    draw_session(st,ui,dl);
    assert(st.files_expanded && ui.bounds_of(ctx).size.height == 347.0);
    assert(kui_ui::click_id(ui,"live-session-remove-0"));
    draw_session(st,ui,dl);
    assert(st.context.files.len == 2 && st.context.used_tokens() == 59000);
    assert(kui_ui::click_id(ui,"live-session-compact"));
    draw_session(st,ui,dl);
    assert(st.context.used_tokens() == 44800);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,203)));
    draw_session(st,ui,dl);
    assert(st.preview_file_idx == 0 && kui_ui::drawlist_has_text(dl,"CSV · 4 rows"));
    kui_ui::press_key(ui,"Right");
    draw_session(st,ui,dl);
    assert(st.focus_agent_idx == -1);
    kui_ui::press_key(ui,"Escape");
    draw_session(st,ui,dl);
    assert(st.preview_file_idx == -1 && st.selected_msg_idx == 3);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,303)));
    draw_session(st,ui,dl);
    assert(st.reply_msg_idx == 3 && ui.is_focused(st.draft.id));
    kui_ui::type_text(ui,"定价24");
    draw_session(st,ui,dl);
    kui_ui::press_key(ui,"Left");
    draw_session(st,ui,dl);
    kui_ui::type_text(ui,"0");
    draw_session(st,ui,dl);
    assert(st.draft.text_value() == "定价204" && st.focus_agent_idx == -1);
    kui_ui::press_key(ui,"Return");
    draw_session(st,ui,dl);
    assert(st.event == kui_live_session::LiveSessionEvent.MessageSent);
    assert(st.messages[7].reply_idx == 3 && st.messages[7].to_idx == 2);
    assert(st.draft.value.len == 0 && st.context.used_tokens() == 46000);
    assert(kui_ui::drawlist_has_text(dl,"定价204"));
    kui_ui::type_text(ui,"@");
    draw_session(st,ui,dl);
    assert(st.mention_menu_open);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,23)));
    draw_session(st,ui,dl);
    assert(!st.mention_menu_open && st.mention_target_idx == 3);
    for i in 0..2 {
        kui_ui::press_key(ui,"Escape");
        draw_session(st,ui,dl);
    }
    assert(!ui.is_focused(st.draft.id) && st.selected_msg_idx == -1);
    kui_ui::press_key(ui,"Left");
    draw_session(st,ui,dl,390.0);
    assert(st.focus_agent_idx == 3 && ui.bounds_of(plan).origin.y == 555.0);
    assert(ui.bounds_of(ctx).origin.y == 816.0); // Pausing removes a line, the note adds 32px.
    for i in 0..8 { st.compact_context(); }
    assert(st.context.parts[0].tokens == 6400);
}

fn test_live_session_progress_and_reverse() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,11.0);
    var st = kui_live_session::new();
    let base = kui_ui::eid_hash(st.id_str);
    let context = kui_ui::eid_child(base,"context");
    draw_session(st,ui,dl);
    let height = ui.bounds_of(context).size.height;
    st.files_expanded = true;
    draw_session(st,ui,dl);
    kui_ui::set_test_clock(true,11.08);
    draw_session(st,ui,dl);
    let mid = ui.bounds_of(context).size.height;
    assert(ui.needs_redraw && mid > height && mid < height+80.0);
    st.files_expanded = false;
    draw_session(st,ui,dl);
    kui_ui::set_test_clock(true,11.7);
    draw_session(st,ui,dl);
    assert(ui.bounds_of(context).size.height == height);
    st.compact_context();
    draw_session(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"68.4k"));
    kui_ui::set_test_clock(true,11.79);
    draw_session(st,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"68.4k") && !kui_ui::drawlist_has_text(dl,"54.2k"));
    kui::theme_global_mut().reduced_motion = true;
    draw_session(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"54.2k"));
    kui_ui::set_test_clock(false);
}

fn test_live_scroll_is_per_preview() {
    var ui = kui_ui::Ui { .. };
    var other = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    kui::init(other);
    var st = kui_live_session::new();
    var fresh = kui_live_session::new();
    let stream = kui_ui::eid_child(kui_ui::eid_hash(st.id_str),"stream");
    draw_session(st,ui,dl);
    ui.state_of(stream).scroll_y = 9999.0;
    draw_session(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"pricing-copy.md"));
    draw_session(fresh,other,dl,390.0);
    assert(kui_ui::drawlist_has_text(dl,"14:02"));
    assert(ui.bounds_of(stream).size.width == 780.0 && other.bounds_of(stream).size.width == 362.0);
    assert(other.bounds_of(kui_ui::eid_child(kui_ui::eid_hash(st.id_str),"context")).origin.y == 804.0);
    draw_session(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"pricing-copy.md"));
}
