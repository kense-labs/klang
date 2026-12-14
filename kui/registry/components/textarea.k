// registry/src/components/textarea.rs selects FieldStyle::Multi.
namespace kui_textarea;

import std;
import math;
import engine.style;
import engine.state;
import engine.element;
import primitives.control;
import primitives.field;
import primitives.editor;

struct TextareaStyle {}
struct Textarea { field: kui::Field = kui::Field {} }
enum FieldEvent { None, Changed, Submitted, Visibility, Blurred }

fn new(id: const u8[:] = "note", label: const u8[:] = "Project note") -> Textarea {
    Textarea {field:kui::field_new(id,label,kui::InputMode.Multi)}
}
fn with_description(s: Textarea, text: const u8[:]) -> Textarea {
    var out = s;
    out.field.description = text;
    out.field.note_height.reset(if text.len == 0 { 0.0 } else { 1.0 });
    out
}
fn with_placeholder(s: Textarea, text: const u8[:]) -> Textarea {
    var out = s;
    out.field.placeholder = text;
    out
}
fn with_value(s: Textarea, text: const u8[:]) -> Textarea {
    var out = s;
    out.field.set_value(text);
    out
}
fn value(s: const Textarea&) -> const u8[:] { s.field.value() }
fn set_value(s: Textarea&, text: const u8[:]) { s.field.set_value(text); }
fn set_description(s: Textarea&, text: const u8[:]) { s.field.set_description(text); }
fn set_error(s: Textarea&, text: const u8[:]) { s.field.set_error(text); }
fn set_disabled(s: Textarea&, disabled: bool) { s.field.set_disabled(disabled); }
fn render(s: Textarea&, ui: kui_ui::Ui&) -> kui_ui::El, FieldEvent {
    let el,event = s.field.render_control(ui);
    let result = match event {
        Changed => FieldEvent.Changed, Submitted => FieldEvent.Submitted,
        Visibility => FieldEvent.Visibility, Blurred => FieldEvent.Blurred, None => FieldEvent.None,
    };
    return el,result;
}

var previews: Textarea[24] = [Textarea {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let state .= previews[ui.preview_slot];
    if ui.begin_demo("demo:textarea",true) {
        state = new("note",kui::tr(ui,"Project note","项目备注"))
            .with_description(kui::tr(ui,"Visible to everyone on the project.","项目中的每个人都能看到。"))
            .with_value(kui::tr(ui,"Keep the final pass calm and focused.","最后一轮检查请专注于关键细节。"));
    }
    let width = min(min(538.0,ui.viewport_w*0.86),max(1.0,ui.viewport_w-32.0));
    let el,_ = state.field.render_control(ui,width,kui::FieldCheck.None);
    kui_ui::div(ui).w(width).flex_none().pb(32.0).flex_col().child(el)
}
