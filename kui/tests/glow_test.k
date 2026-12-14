import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.glow_keyboard;

fn test_timeline() {
    let s = kui_glow_keyboard::new();
    let t = s.timeline(false,480);
    assert(t.text[..] == "P" && t.shift && t.key == "p");
}

fn frame_glow(st: kui_glow_keyboard::GlowKeyboard&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 960.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,580.0);
    let root = kui_ui::div(ui).flex_col().child(st.render(ui));
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_ime_and_correction() {
    let s = kui_glow_keyboard::new();
    assert(s.timeline(false,479).text.len == 0);
    let typo = s.timeline(false,1416);
    assert(typo.text[..] == "Plan a 3-o" && typo.key == "o" && typo.hold_ms == 82);
    let fix = s.timeline(false,1606);
    assert(fix.text[..] == "Plan a 3-" && fix.key == "backspace");
    let sent = s.timeline(false,6115);
    assert(sent.key == "enter" && sent.hold_ms == 95 && sent.text[..] == kui_glow_keyboard::default_glow_prompt(false,0));
    assert(s.timeline(false,6335).text.len == 0);
    assert(s.timeline(false,sent.total+480).text[..] == "P");
    assert(s.timeline(true,921).text[..] == "guihua");
    let phrase = s.timeline(true,922);
    assert(phrase.text[..] == "规划" && phrase.key == "space");
    let custom = kui_glow_keyboard::new().with_prompts(["帮我","Q!"]);
    assert(custom.timeline(false,480).text[..] == "b");
}

fn test_glow_gesture_and_idle() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,3.0);
    defer kui_ui::set_test_clock(false);
    var s = kui_glow_keyboard::new();
    let root = kui_ui::eid_hash(s.id_str);
    let composer = kui_ui::eid_child(root,"composer");
    frame_glow(s,ui,dl);
    assert(s.keys.len == 78 && dl.rasters.len == 2);
    let bounds = ui.bounds_of(composer);
    assert(abs(bounds.origin.x-251.782)<0.1 && abs(bounds.origin.y-97.745)<0.1);
    let ids: const u8[:][4] = ["shift-l","q","shift-r","1"];
    for id in ids {
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(root,100+s.find_key_idx(id))));
        frame_glow(s,ui,dl);
    }
    assert(s.value() == "Q!" && ui.is_focused(root) && !ui.is_focus_visible(root));
    kui_ui::advance_test_clock(0.08);
    frame_glow(s,ui,dl);
    let gx,_ = s.glow_x.value(false);
    let gy,_ = s.glow_y.value(false);
    assert(gx < 1050.0 && gy < 757.0 && s.pulses.len == 4);
    kui_ui::press_key(ui,"Backspace");
    frame_glow(s,ui,dl);
    assert(s.value() == "Q");
    kui_ui::press_key(ui,"Return");
    frame_glow(s,ui,dl);
    assert(s.submitted[..] == "Q" && s.value() == "" && s.events.len == 2);
    assert(s.events[0] == kui_glow_keyboard::GlowKeyboardEvent.Submit && s.events[1] == kui_glow_keyboard::GlowKeyboardEvent.Change);
    kui_ui::advance_test_clock(4.499);
    frame_glow(s,ui,dl);
    assert(s.manual_mode && s.pulses.len == 0);
    kui_ui::advance_test_clock(0.0011);
    frame_glow(s,ui,dl);
    assert(!s.manual_mode);
    kui_ui::advance_test_clock(0.480);
    frame_glow(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"P"));
    kui_ui::advance_test_clock(5.635);
    frame_glow(s,ui,dl);
    assert(s.events.len == 1 && s.events[0] == kui_glow_keyboard::GlowKeyboardEvent.Submit);
    frame_glow(s,ui,dl);
    assert(s.events.len == 0);
}

fn test_glow_graphemes_and_modifiers() {
    var s = kui_glow_keyboard::new();
    s.ensure_init(1.0,false);
    s.set_value("Hi 山峰 é 👨‍👩‍👧");
    let expected: const u8[:][6] = ["Hi 山峰 é ","Hi 山峰 é","Hi 山峰 ","Hi 山峰","Hi 山","Hi "];
    for after in expected {
        s.manual_key("backspace",0,false,false,1.0,true);
        assert(s.value() == after && kgpui::valid_utf8(s.value()));
    }
    s.set_value("　");
    s.manual_key("capslock",0,false,false,1.0,true);
    s.manual_key("q",0,false,false,1.0,true);
    s.manual_key("shift-l",0,false,false,1.0,true);
    s.manual_key("a",0,false,false,1.0,true);
    s.manual_key("/",0,true,false,1.0,true);
    s.manual_key("space",0,false,false,1.0,true);
    s.manual_key("enter",0,false,false,1.0,true);
    assert(s.submitted[..] == "Qa?" && s.pulses.len == 0);
    s.events.resize(0);
    s.manual_key("enter",0,false,false,1.0,true);
    assert(s.events.len == 1 && s.events[0] == kui_glow_keyboard::GlowKeyboardEvent.Change);
}

fn test_glow_focus_hold_and_alternate_states() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,2.0);
    defer kui_ui::set_test_clock(false);
    var s = kui_glow_keyboard::new("local").with_placeholder("Type here").with_label("Keys");
    let root = kui_ui::eid_hash(s.id_str);
    frame_glow(s,ui,dl,390.0);
    assert(abs(ui.bounds_of(root).size.height-213.0)<0.1);
    assert(kui_ui::drawlist_has_text(dl,"Type here"));
    kui_ui::type_text(ui,"outside");
    frame_glow(s,ui,dl,390.0);
    assert(!s.manual_mode);
    ui.set_focus(root,true);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyDown,..},"Shift");
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.TextInput,codepoint:81,..},"Q");
    frame_glow(s,ui,dl,390.0);
    let q = s.find_key_idx("q");
    kui_ui::advance_test_clock(0.2);
    frame_glow(s,ui,dl,390.0);
    assert(s.value() == "Q" && s.key_anims[q].held && s.key_anims[q].press.to == 1.0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyUp,..},"Q");
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyUp,..},"Shift");
    frame_glow(s,ui,dl,390.0);
    assert(!s.key_anims[q].held && s.key_anims[q].press.to == 0.0);
    s.set_paused(true);
    kui_ui::advance_test_clock(5.0);
    frame_glow(s,ui,dl,390.0);
    assert(s.manual_mode && s.is_paused());
    kui_ui::press_key(ui,"Escape");
    frame_glow(s,ui,dl,390.0);
    assert(!s.is_paused() && !s.manual_mode);
    s.set_value("固定");
    kui_ui::advance_test_clock(7.0);
    frame_glow(s,ui,dl,390.0);
    assert(s.value() == "固定");
    s.set_loading(true);
    frame_glow(s,ui,dl);
    assert(dl.rasters.len == 0);
    s.set_loading(false);
    s.set_empty(true);
    frame_glow(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"No prompts configured"));
}

fn test_glow_two_layer_blur() {
    var s = kui_glow_keyboard::new();
    let bg = kui_ui::rgb(0x111113);
    var rest: u8[>..] = [];
    var pulse: u8[>..] = [];
    s.rasterize_floor(true,bg,0.2,0.2975,rest);
    s.pulses.push(kui_glow_keyboard::WavePulse {u_x:1100.0,born:0.0});
    s.rasterize_floor(true,bg,0.2,0.2975,pulse);
    let i = ((92*58/100)*160+80)*4;
    var delta: i64 = 0;
    for c in 0..3 { delta += (pulse[i+c] as i64)-(rest[i+c] as i64); }
    assert(delta > 35 && pulse.len == 160*92*4);
}
