import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.primitives.field;
import kui.components.input;
import kui.components.textarea;
import kui.components.search_field;
import kui.components.password_field;
import kui.components.password_strength;

fn test_field_grapheme_history() {
    var f = kui::field_new("q","Query");
    f.set_value("AB👩‍💻");
    var ed = kgpui::Editor { .. };
    var layout = kgpui::TextLayout { .. };
    var ui = kui_ui::Ui { .. };
    kui::restore_buffer(f.editor,ed);
    kui::field_shape(layout,ed,false,84.0,false);
    assert(ed.selection.cursor == 3);
    let ev = kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyDown,..};
    let change = kui::field_key(ed,layout,ui,ev,"Backspace",f.mode,f.editor.preferred);
    assert(change == kui::FieldEvent.Changed);
    kui::save_buffer(f.editor,ed);
    assert(f.value() == "AB");
    kui::restore_buffer(f.editor,ed);
    assert(ed.undo() && ed.text == "AB👩‍💻");
}
fn field_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, index: i64 = 0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(390.0,520.0);
    let el = if index == 4 { kui_password_strength::demo(ui) } else if index == 1 { kui_textarea::demo(ui) } else if index == 2 { kui_password_field::demo(ui) }
        else if index == 3 { kui_search_field::demo(ui) } else { kui_input::demo(ui) };
    let root = kui_ui::div(ui).flex_col().items_center().justify_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}
fn test_project_input_persists_cursor() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    field_frame(ui,dl);
    let id = kui_ui::eid_hash("project");
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(id,"editor")));
    field_frame(ui,dl);
    kui_ui::press_key(ui,"Home");
    field_frame(ui,dl);
    kui_ui::type_text(ui,"样例");
    field_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"样例KUI launch"));
}

fn test_input_mouse_word_selection_and_validation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,6.0);
    field_frame(ui,dl);
    let base = kui_ui::eid_hash("project");
    let box = ui.bounds_of(kui_ui::eid_child(base,"editor"));
    let x = box.origin.x+8.0;
    let y = box.origin.y+16.0;
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:x,y:y,button:1,clicks:2,..},"");
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:x,y:y,button:1,..},"");
    field_frame(ui,dl);
    kui_ui::press_key(ui,"c",false,true);
    field_frame(ui,dl);
    assert(ui.clipboard_buf == "KUI");
    kui_ui::type_text(ui,"新");
    field_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"新 launch"));
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui," ");
    field_frame(ui,dl);
    kui_ui::advance_test_clock(0.07);
    field_frame(ui,dl);
    let error = kui_ui::eid_child(base,"error");
    let h = ui.bounds_of(error).size.height;
    assert(h > 0.0 && h < 19.0);
    kui_ui::advance_test_clock(0.8);
    field_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Enter a project name.") && kui_ui::drawlist_has_text(dl,"Use a short"));
    kui_ui::press_key(ui,"z",false,true);
    field_frame(ui,dl);
    kui_ui::advance_test_clock(0.8);
    field_frame(ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"新 launch") && !kui_ui::drawlist_has_text(dl,"Enter a project name."));
    kui_ui::set_test_clock(false);
}

fn test_password_grapheme_visibility_selection_and_copy() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    field_frame(ui,dl,2);
    let base = kui_ui::eid_hash("access");
    let ed = kui_ui::eid_child(base,"editor");
    assert(!kui_ui::drawlist_has_text(dl,"kui-library-secret"));
    ui.set_focus(ed,true);
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"a👩‍💻b");
    field_frame(ui,dl,2);
    assert(kui_ui::drawlist_has_text(dl,"•••") && kui_ui::drawlist_has_text(dl,"Access key is too short."));
    kui_ui::press_key(ui,"Left",true);
    field_frame(ui,dl,2);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"trailing")));
    field_frame(ui,dl,2);
    assert(ui.is_focused(ed) && kui_ui::drawlist_has_text(dl,"a👩‍💻b"));
    kui_ui::press_key(ui,"x",false,true);
    field_frame(ui,dl,2);
    assert(!ui.clipboard_pending && kui_ui::drawlist_has_text(dl,"a👩‍💻b"));
    kui_ui::type_text(ui,"abcd");
    field_frame(ui,dl,2);
    assert(kui_ui::drawlist_has_text(dl,"a👩‍💻abcd") && !kui_ui::drawlist_has_text(dl,"Access key is too short."));
}

fn test_search_escape_clear_and_retain_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    field_frame(ui,dl,3);
    let base = kui_ui::eid_hash("query");
    let ed = kui_ui::eid_child(base,"editor");
    let initial = ui.bounds_of(ed);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"label")));
    field_frame(ui,dl,3);
    for i in 0..2 {
        ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.TextInput,..},"abc\r\ndef");
        field_frame(ui,dl,3);
        assert(kui_ui::drawlist_has_text(dl,"abc def") && initial.size.width == ui.bounds_of(ed).size.width);
        if i == 0 { kui_ui::press_key(ui,"Escape"); }
        else { assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"trailing"))); }
        field_frame(ui,dl,3);
        assert(ui.is_focused(ed) && kui_ui::drawlist_has_text(dl,"Search by name"));
    }
}

fn test_multiline_selection_vertical_keys_resize() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    field_frame(ui,dl,1);
    let base = kui_ui::eid_hash("note");
    let ed = kui_ui::eid_child(base,"editor");
    let shell = kui_ui::eid_child(base,"shell");
    ui.set_focus(ed,true);
    kui_ui::press_key(ui,"a",false,true);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.TextInput,..},"abc\r\ndef");
    field_frame(ui,dl,1);
    kui_ui::press_key(ui,"Up",true);
    field_frame(ui,dl,1);
    kui_ui::press_key(ui,"c",false,true);
    field_frame(ui,dl,1);
    assert(ui.clipboard_buf == "\ndef");
    let c = kui_ui::center(ui.bounds_of(kui_ui::eid_child(base,"resize")));
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:c.x,y:c.y,button:1,..},"");
    field_frame(ui,dl,1);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:c.x,y:c.y+80.0,..},"");
    field_frame(ui,dl,1);
    assert(ui.bounds_of(shell).size.height == 190.0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:c.x,y:c.y+900.0,..},"");
    field_frame(ui,dl,1);
    assert(ui.bounds_of(shell).size.height == 420.0);
}

fn custom_rule(index: i64, text: const u8[:]) -> bool { index == 1 && text.len >= 2 && text[0] == 'K' }

fn test_strength_policy_and_unicode() {
    let a = kui_password_strength::evaluate_strength("杭州项目Ａａ１２",8);
    assert(!a.too_short && a.level == 2 && a.met[1] && a.met[2] && !a.met[3]);
    let b = kui_password_strength::evaluate_strength("Ab1!",8);
    assert(b.too_short && b.level == 1 && b.met[3]);
    var ui = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    ui.begin_frame(390.0,520.0);
    let rules: kui_password_strength::PasswordRule[..16] = [
        kui_password_strength::PasswordRule {label_en:"Long",label_zh:"长度",kind:kui_password_strength::RuleKind.MinLength,minimum:7},
        kui_password_strength::PasswordRule {label_en:"Prefix",label_zh:"前缀",kind:kui_password_strength::RuleKind.Custom},
    ];
    var pw = kui_password_strength::new().with_policy(rules,4);
    pw.set_value("Kabcdef");
    let el,_ = pw.render_with(ui,custom_rule);
    assert(el.idx >= 0 && pw.strength().level == 4 && kui_password_strength::all_met(pw.strength()));
}

fn test_strength_submit_shake_segments_and_saved() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    field_frame(ui,dl,4);
    let shell = kui_ui::eid_child(kui_ui::eid_hash("password"),"shell");
    let x = ui.bounds_of(shell).origin.x;
    assert(kui_ui::click_id(ui,"pw-save"));
    field_frame(ui,dl,4);
    kui_ui::advance_test_clock(0.04);
    field_frame(ui,dl,4);
    assert(abs(ui.bounds_of(shell).origin.x-x)>0.5);
    kui_ui::advance_test_clock(0.5);
    field_frame(ui,dl,4);
    assert(kui_ui::drawlist_has_text(dl,"Enter a password first."));
    assert(kui_ui::click_id(ui,"pw-suggest"));
    field_frame(ui,dl,4);
    kui_ui::advance_test_clock(0.08);
    field_frame(ui,dl,4);
    let first,_ = kui_password_strength::previews[0].control.segments[0].value(false);
    let last,_ = kui_password_strength::previews[0].control.segments[3].value(false);
    assert(first > last && last > 0.0 && first < 1.0);
    kui_ui::advance_test_clock(0.7);
    field_frame(ui,dl,4);
    assert(kui_ui::drawlist_has_text(dl,"Strong") && !kui_ui::drawlist_has_text(dl,"Enter a password"));
    assert(kui_ui::click_id(ui,"pw-save"));
    field_frame(ui,dl,4);
    assert(kui_ui::drawlist_has_text(dl,"Saved"));
    ui.set_focus(kui_ui::eid_child(kui_ui::eid_hash("password"),"editor"),true);
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"Ab1!");
    field_frame(ui,dl,4);
    assert(!kui_ui::drawlist_has_text(dl,"Saved") && kui_ui::drawlist_has_text(dl,"Too short") && kui_ui::drawlist_has_text(dl,"8 more"));
    kui_ui::set_test_clock(false);
}

fn test_field_api_and_disabled_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var a = kui_input::new().with_description("Title").with_placeholder("Name").with_value("dev");
    var b = kui_textarea::new().with_value("line one\nline two");
    var c = kui_search_field::new().with_placeholder("Lookup");
    var d = kui_password_field::new().with_description("Private");
    a.set_error("Provide a name.");
    b.set_description("Two lines");
    d.set_value("abcdef");
    c.set_disabled(true);
    let id = kui_ui::eid_child(c.field.id,"editor");
    ui.set_focus(id,true);
    ui.begin_frame(390.0,640.0);
    let el1,_ = a.render(ui);
    let el2,_ = b.render(ui);
    let el3,_ = c.render(ui);
    let el4,_ = d.render(ui);
    let root = kui_ui::div(ui).flex_col().child(el1).child(el2).child(el3).child(el4);
    kui_ui::finish_frame(ui,dl,root.idx);
    assert(!ui.is_focused(id) && d.value() == "abcdef" && a.value() == "dev" && c.value().len == 0);
    assert(!kui_ui::drawlist_has_text(dl,"abcdef") && kui_ui::drawlist_has_text(dl,"Two lines"));
}
