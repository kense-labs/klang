// registry/src/components/search_field.rs selects FieldStyle::Search.
namespace kui_search_field;

import std;
import math;
import engine.style;
import engine.state;
import engine.element;
import primitives.control;
import primitives.field;
import primitives.editor;

struct SearchFieldStyle {}
struct SearchField { field: kui::Field = kui::Field {} }
enum FieldEvent { None, Changed, Submitted, Visibility, Blurred }

fn new(id: const u8[:] = "query", label: const u8[:] = "Search projects") -> SearchField {
    SearchField {field:kui::field_new(id,label,kui::InputMode.Search)}
}
fn with_description(s: SearchField, text: const u8[:]) -> SearchField {
    var out = s;
    out.field.description = text;
    out.field.note_height.reset(if text.len == 0 { 0.0 } else { 1.0 });
    out
}
fn with_placeholder(s: SearchField, text: const u8[:]) -> SearchField {
    var out = s;
    out.field.placeholder = text;
    out
}
fn with_value(s: SearchField, text: const u8[:]) -> SearchField {
    var out = s;
    out.field.set_value(text);
    out
}
fn value(s: const SearchField&) -> const u8[:] { s.field.value() }
fn set_value(s: SearchField&, text: const u8[:]) { s.field.set_value(text); }
fn set_description(s: SearchField&, text: const u8[:]) { s.field.set_description(text); }
fn set_error(s: SearchField&, text: const u8[:]) { s.field.set_error(text); }
fn set_disabled(s: SearchField&, disabled: bool) { s.field.set_disabled(disabled); }
fn render(s: SearchField&, ui: kui_ui::Ui&) -> kui_ui::El, FieldEvent {
    let el,event = s.field.render_control(ui);
    let result = match event {
        Changed => FieldEvent.Changed, Submitted => FieldEvent.Submitted,
        Visibility => FieldEvent.Visibility, Blurred => FieldEvent.Blurred, None => FieldEvent.None,
    };
    return el,result;
}

var previews: SearchField[24] = [SearchField {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let state .= previews[ui.preview_slot];
    if ui.begin_demo("demo:search_field",true) {
        state = new("query",kui::tr(ui,"Search projects","搜索项目"))
            .with_placeholder(kui::tr(ui,"Search by name","按名称搜索"));
    }
    let width = min(250.0,max(1.0,ui.viewport_w-32.0));
    let el,_ = state.field.render_control(ui,width,kui::FieldCheck.None);
    kui_ui::div(ui).w(width).flex_none().pb(32.0).flex_col().child(el)
}
