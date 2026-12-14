import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.theme_switch;
import kui.components.theme_switch_eclipse;
import kui.components.theme_switch_split;
import kui.components.theme_switch_rise;

fn mode(i: i64) -> kui_theme_switch::ThemeTransition {
    match i {
        0 => kui_theme_switch::ThemeTransition.Reveal,
        1 => kui_theme_switch::ThemeTransition.Eclipse,
        2 => kui_theme_switch::ThemeTransition.Split,
        _ => kui_theme_switch::ThemeTransition.Rise,
    }
}

fn control(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, ts: kui_theme_switch::ThemeSwitch&) -> bool {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,220.0);
    let el,hit = ts.render(ui);
    let root = kui_ui::div(ui).flex_row().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
    hit
}

fn test_theme_control_reports_target_and_bounds_without_committing() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,2.0);
    for i in 0..4 {
        var ts = kui_theme_switch::new("theme").with_mode(mode(i));
        assert(!control(ui,dl,ts));
        let eid = kui_ui::eid_hash("theme");
        let b = ui.bounds_of(eid);
        assert(b.size.height == 36.0 && abs(b.origin.y-92.0) < 0.01);
        ui.set_focus(eid,true);
        kui_ui::press_key(ui,"Return");
        assert(control(ui,dl,ts) && ts.requested && ts.request.next == kui::ThemeMode.Dark);
        assert(ts.request.mode == mode(i) && ts.request.trigger.origin.x == b.origin.x && ts.request.trigger.size.width == b.size.width);
        assert(!ui.dark_mode && ui.is_focus_visible(eid));
        assert(kui_ui::click_eid(ui,eid) && control(ui,dl,ts));
        assert(!ui.dark_mode && !ui.is_focus_visible(eid) && ts.request.next == kui::ThemeMode.Dark);
    }
    var icon = kui_theme_switch::new("compact").with_icon_only(true).with_accessible_label("Appearance");
    assert(!control(ui,dl,icon));
    let eid = kui_ui::eid_hash("compact");
    let b = ui.bounds_of(eid);
    assert(b.size.height == 38.0 && b.size.width == 38.0 && !kui_ui::drawlist_has_text(dl,"Switch theme"));
    ui.theme_intent = "dark";
    assert(!control(ui,dl,icon));
    kui_ui::advance_test_clock(0.08);
    assert(!control(ui,dl,icon));
    let t,_ = ui.state_of(eid).primary_slide.value(false);
    assert(t > 0.0 && t < 1.0 && !ui.dark_mode);
    ui.theme_intent = "light";
    assert(!control(ui,dl,icon));
    let rev,_ = ui.state_of(eid).primary_slide.value(false);
    assert(abs(rev-t) < 0.01);
    kui_ui::advance_test_clock(1.0);
    assert(!control(ui,dl,icon));
    let final_t,_ = ui.state_of(eid).primary_slide.value(false);
    assert(final_t < 0.01);
    kui_ui::set_test_clock(false);
}

fn stage(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, i: i64) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,220.0);
    let el = match i {
        1 => kui_theme_switch_eclipse::demo(ui),
        2 => kui_theme_switch_split::demo(ui),
        3 => kui_theme_switch_rise::demo(ui),
        _ => kui_theme_switch::demo(ui),
    };
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}

fn test_all_theme_masks_durations_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    let ids: (const u8[:])[4] = ["theme-switch","theme-switch-eclipse","theme-switch-split","theme-switch-rise"];
    let seconds: f64[4] = [0.38,0.43,0.39,0.36];
    kui_ui::set_test_clock(true,7.0);
    for i in 0..4 {
        kui::reset_theme();
        kui::init(ui);
        kui::sync_theme_to_ui(ui);
        stage(ui,dl,i);
        assert(kui_ui::click_id(ui,ids[i]));
        stage(ui,dl,i);
        assert(ui.dark_mode && ui.needs_redraw);
        kui_ui::advance_test_clock(seconds[i]*0.1);
        stage(ui,dl,i);
        let f = kui_ui::standard_ease(0.1);
        if i == 1 {
            var x: f32 = 0.0;
            for v in dl.vertices { x = max(x,v.x); }
            assert(abs(x-(195.0+312.0*f)) < 2.0);
        } else {
            var found = false;
            for q in dl.quads {
                let b = q.rect;
                if i == 0 && abs(b.size.width-390.0*f)<0.5 && b.size.height == 220.0 { found = true; }
                if i == 2 && abs(b.size.height-220.0*f)<0.5 && abs(b.origin.y-110.0*(1.0-f))<0.5 { found = true; }
                if i == 3 && abs(b.size.height-220.0*f)<0.5 && abs(b.origin.y-220.0*(1.0-f))<0.5 { found = true; }
            }
            assert(found);
        }
        kui_ui::advance_test_clock(seconds[i]*0.9+0.002);
        stage(ui,dl,i);
        let sid = kui_ui::eid_hash(str("stage:",ids[i]));
        assert(ui.state_of(sid).clock.start_secs < 0.0);
        kui::theme_global_mut().reduced_motion = true;
        kui::sync_theme_to_ui(ui);
        assert(kui_ui::click_id(ui,ids[i]));
        stage(ui,dl,i);
        assert(!ui.dark_mode && !ui.needs_redraw);
        ui.theme_hosted = true;
        ui.theme_request = "";
        assert(kui_ui::click_id(ui,ids[i]));
        stage(ui,dl,i);
        assert(ui.theme_transition == kui_theme_switch::mode_name(mode(i)) && ui.theme_request == "dark" && !ui.dark_mode);
        ui.theme_hosted = false;
    }
    kui_ui::set_test_clock(false);
}
