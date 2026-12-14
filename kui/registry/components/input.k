// registry/src/components/input.rs selects FieldStyle::Single.
namespace kui_input;

import std;
import math;
import engine.style;
import engine.state;
import engine.element;
import primitives.control;
import primitives.field;
import primitives.editor;

struct InputStyle {}
struct Input { field: kui::Field = kui::Field {} }
enum FieldEvent { None, Changed, Submitted, Visibility, Blurred }

fn new(id: const u8[:] = "project", label: const u8[:] = "Project name") -> Input {
    Input {field:kui::field_new(id,label,kui::InputMode.Single)}
}
fn with_description(s: Input, text: const u8[:]) -> Input {
    var out = s;
    out.field.description = text;
    out.field.note_height.reset(if text.len == 0 { 0.0 } else { 1.0 });
    out
}
fn with_placeholder(s: Input, text: const u8[:]) -> Input {
    var out = s;
    out.field.placeholder = text;
    out
}
fn with_value(s: Input, text: const u8[:]) -> Input {
    var out = s;
    out.field.set_value(text);
    out
}
fn value(s: const Input&) -> const u8[:] { s.field.value() }
fn set_value(s: Input&, text: const u8[:]) { s.field.set_value(text); }
fn set_description(s: Input&, text: const u8[:]) { s.field.set_description(text); }
fn set_error(s: Input&, text: const u8[:]) { s.field.set_error(text); }
fn set_disabled(s: Input&, disabled: bool) { s.field.set_disabled(disabled); }
fn render(s: Input&, ui: kui_ui::Ui&) -> kui_ui::El, FieldEvent {
    let el,event = s.field.render_control(ui);
    let result = match event {
        Changed => FieldEvent.Changed, Submitted => FieldEvent.Submitted,
        Visibility => FieldEvent.Visibility, Blurred => FieldEvent.Blurred, None => FieldEvent.None,
    };
    return el,result;
}

var previews: Input[24] = [Input {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let state .= previews[ui.preview_slot];
    if ui.begin_demo("demo:input",true) {
        state = new("project",kui::tr(ui,"Project name","项目名称"))
            .with_description(kui::tr(ui,"Use a short, descriptive name.","使用简短、清晰的名称。"))
            .with_value(kui::tr(ui,"KUI launch","KUI 发布"));
    }
    let width = min(min(538.0,ui.viewport_w*0.86),max(1.0,ui.viewport_w-32.0));
    let el,_ = state.field.render_control(ui,width,kui::FieldCheck.Project);
    kui_ui::div(ui).w(width).flex_none().pb(32.0).flex_col().child(el)
}
