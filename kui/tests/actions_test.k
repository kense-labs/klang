import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.action_button;
import kui.components.action_swap;
import kui.components.copy_button;
import kui.components.button.button;

fn draw_action(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, st: kui_action_button::ActionButton&) -> bool {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(500.0,160.0);
    let el,hit = st.render(ui);
    let root = kui_ui::div(ui).flex_row().items_start().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    hit
}

fn test_action_ticket_and_phase_widths() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    let id = kui_ui::eid_hash("save");
    var a = kui_action_button::new("save").with_phase_widths([150.0,110.0,90.0,145.0]);
    assert(!draw_action(ui,dl,a) && ui.bounds_of(id).size.width == 150.0);
    assert(kui_ui::click_eid(ui,id) && draw_action(ui,dl,a));
    let ticket = a.commit.ticket;
    assert(ticket == 1 && a.commit.next && ui.bounds_of(id).size.width == 110.0);
    kui_ui::advance_test_clock(2.5);
    assert(kui_ui::click_eid(ui,id) && !draw_action(ui,dl,a));
    assert(a.commit.ticket == ticket && a.commit.phase == kui::CommitPhase.Pending);
    assert(a.complete(ticket,false) && a.commit.phase == kui::CommitPhase.Idle);
    assert(!draw_action(ui,dl,a) && ui.bounds_of(id).size.width == 150.0);
    assert(kui_ui::click_eid(ui,id) && draw_action(ui,dl,a));
    assert(!a.complete(ticket,true));
    assert(a.complete(ticket+1,true));
    assert(!a.complete(ticket+1,false));
    assert(!draw_action(ui,dl,a) && ui.bounds_of(id).size.width == 90.0);
    kui_ui::advance_test_clock(2.39);
    assert(!draw_action(ui,dl,a) && kui_ui::drawlist_has_text(dl,"Saved"));
    kui_ui::advance_test_clock(0.02);
    assert(!draw_action(ui,dl,a) && kui_ui::drawlist_has_text(dl,"Save changes"));
    kui_ui::set_test_clock(false);
}

fn draw_swap(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, a: kui_action_swap::ActionSwap&) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(500.0,160.0);
    let el,_,_,_ = a.render_swap(ui);
    let root = kui_ui::div(ui).flex_row().items_start().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_swap_pending_and_undo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,8.0);
    var st = kui_action_swap::new("swap","Add to library","","Added","Retry");
    draw_swap(ui,dl,st);
    let id = kui_ui::eid_hash("swap");
    let wide = ui.bounds_of(id).size.width;
    assert(kui_ui::click_eid(ui,id));
    draw_swap(ui,dl,st);
    assert(st.complete(1,true));
    kui_ui::advance_test_clock(0.14);
    draw_swap(ui,dl,st);
    assert(ui.bounds_of(id).size.width > 36.0 && ui.bounds_of(id).size.width < wide);
    kui_ui::advance_test_clock(0.30);
    draw_swap(ui,dl,st);
    assert(st.commit.phase == kui::CommitPhase.Pending);
    kui_ui::advance_test_clock(0.02);
    draw_swap(ui,dl,st);
    assert(st.commit.selected && st.commit.phase == kui::CommitPhase.Succeeded);
    kui_ui::advance_test_clock(0.9);
    draw_swap(ui,dl,st);
    assert(kui_ui::drawlist_has_text(dl,"Added"));
    assert(kui_ui::click_eid(ui,id));
    draw_swap(ui,dl,st);
    assert(st.commit.phase == kui::CommitPhase.Pending && !st.commit.next);
    assert(!st.complete(1,true));
    kui_ui::advance_test_clock(0.5);
    assert(st.complete(2,true));
    assert(st.commit.phase == kui::CommitPhase.Idle && !st.commit.selected);
    kui_ui::set_test_clock(false);
}

fn draw_button(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, b: kui::Button) {
    ui.begin_frame(500.0,170.0);
    let el,_ = b.render(ui);
    let root = kui_ui::div(ui).flex_row().items_start().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_button_label_and_trailing_mark_change() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    kui_ui::set_test_clock(true,6.0);
    let before = kui::button("id").with_icon(kui::Glyph.Plus,true).label("Add to workspace");
    let after = kui::button("id").with_icon(kui::Glyph.Check,true).label("已加");
    let id = kui_ui::eid_hash("id");
    draw_button(ui,dl,before);
    let width = ui.bounds_of(id).size.width;
    draw_button(ui,dl,after);
    kui_ui::advance_test_clock(0.055);
    draw_button(ui,dl,after);
    assert(ui.needs_redraw && ui.bounds_of(id).size.width < width);
    assert(kui_ui::drawlist_has_text(dl,"Add to workspace") && kui_ui::drawlist_has_text(dl,"已加"));
    let middle = ui.bounds_of(id).size.width;
    kui_ui::advance_test_clock(1.1);
    draw_button(ui,dl,after);
    assert(!kui_ui::drawlist_has_text(dl,"Add to workspace") && ui.bounds_of(id).size.width < middle);
    kui::theme_global_mut().reduced_motion = true;
    draw_button(ui,dl,before);
    assert(!kui_ui::drawlist_has_text(dl,"已加") && ui.bounds_of(id).size.width == width);
    kui_ui::set_test_clock(false);
}

fn test_swap_error_snapshot_and_recovery() {
    kui_ui::set_test_clock(true,0.0);
    var a = kui_action_swap::new("invite").with_reset(1.9);
    a.commit.pending_secs = 1.1;
    a.commit.simulate_failure = true;
    a.commit.start(false);
    a.commit.simulate_failure = false;
    kui_ui::advance_test_clock(1.11);
    assert(a.commit.tick(true) && a.commit.phase == kui::CommitPhase.Failed);
    a.commit.start(false);
    kui_ui::advance_test_clock(1.11);
    assert(a.commit.tick(true) && a.commit.phase == kui::CommitPhase.Succeeded);
    kui_ui::advance_test_clock(1.91);
    assert(!a.commit.tick(true) && a.commit.phase == kui::CommitPhase.Idle);
    kui_ui::set_test_clock(false);
}

fn test_shared_glyphs_have_visible_strokes() {
    var dl = kui_ui::DrawList { .. };
    for mark in kui::button_marks {
        dl.clear_drawlist();
        kui_ui::render_svg_fragment(dl,kui::glyph_svg(mark),kui_ui::bounds(0.0,0.0,16.0,16.0),24.0,kui_ui::white());
        assert(dl.vertices.len > 0);
    }
}

fn draw_copy(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, button: kui_copy_button::CopyButton&) -> kui_copy_button::CopyOutcome {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,120.0);
    let el,result = button.render_result(ui);
    let root = kui_ui::div(ui).flex_row().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    result
}

fn test_copy_button_wait_retry_and_reset() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,40.0);
    ui.clipboard_async = true;
    var cb = kui_copy_button::new("copy-test","KUI-4821","Copy invite code");
    let idle = kui_copy_button::CopyOutcome.None;
    let id = kui_ui::eid_hash(cb.id_str);
    assert(draw_copy(ui,dl,cb) == idle);
    let width = ui.bounds_of(id).size.width;
    assert(kui_ui::click_eid(ui,id) && draw_copy(ui,dl,cb) == idle);
    assert(cb.busy && cb.epoch == 1 && kui::clipboard_read(ui) == "KUI-4821");
    ui.clipboard_pending = false;
    assert(kui_ui::click_eid(ui,id) && draw_copy(ui,dl,cb) == idle);
    assert(cb.epoch == 1 && !ui.clipboard_pending);
    ui.clipboard_result = -1;
    assert(draw_copy(ui,dl,cb) == kui_copy_button::CopyOutcome.Failed && !cb.busy);
    kui_ui::advance_test_clock(0.06);
    assert(draw_copy(ui,dl,cb) == idle && ui.bounds_of(id).size.width < width);
    assert(kui_ui::drawlist_has_text(dl,"Failed") && kui_ui::drawlist_has_text(dl,"Copy invite code"));
    assert(kui_ui::click_eid(ui,id) && draw_copy(ui,dl,cb) == idle);
    kui_ui::advance_test_clock(2.0);
    assert(draw_copy(ui,dl,cb) == idle && cb.busy && cb.result == kui_copy_button::CopyOutcome.Failed);
    ui.clipboard_result = 1;
    assert(draw_copy(ui,dl,cb) == kui_copy_button::CopyOutcome.Copied && cb.epoch == 2);
    kui_ui::advance_test_clock(1.89);
    assert(draw_copy(ui,dl,cb) == idle && kui_ui::drawlist_has_text(dl,"Copied"));
    kui_ui::advance_test_clock(0.02);
    assert(draw_copy(ui,dl,cb) == idle && cb.result == idle);
    kui_ui::set_test_clock(false);
}
