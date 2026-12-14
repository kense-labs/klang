// registry/src/components/password_field.rs selects FieldStyle::Password.
namespace kui_password_field;

import std;
import math;
import engine.style;
import engine.state;
import engine.element;
import primitives.control;
import primitives.field;
import primitives.editor;

struct PasswordFieldStyle {}
struct PasswordField { field: kui::Field = kui::Field {} }
enum FieldEvent { None, Changed, Submitted, Visibility, Blurred }

fn new(id: const u8[:] = "access", label: const u8[:] = "Access key") -> PasswordField {
    PasswordField {field:kui::field_new(id,label,kui::InputMode.Password)}
}
fn with_description(s: PasswordField, text: const u8[:]) -> PasswordField {
    var out = s;
    out.field.description = text;
    out.field.note_height.reset(if text.len == 0 { 0.0 } else { 1.0 });
    out
}
fn with_placeholder(s: PasswordField, text: const u8[:]) -> PasswordField {
    var out = s;
    out.field.placeholder = text;
    out
}
fn with_value(s: PasswordField, text: const u8[:]) -> PasswordField {
    var out = s;
    out.field.set_value(text);
    out
}
fn value(s: const PasswordField&) -> const u8[:] { s.field.value() }
fn set_value(s: PasswordField&, text: const u8[:]) { s.field.set_value(text); }
fn set_description(s: PasswordField&, text: const u8[:]) { s.field.set_description(text); }
fn set_error(s: PasswordField&, text: const u8[:]) { s.field.set_error(text); }
fn set_disabled(s: PasswordField&, disabled: bool) { s.field.set_disabled(disabled); }
fn render(s: PasswordField&, ui: kui_ui::Ui&) -> kui_ui::El, FieldEvent {
    let el,event = s.field.render_control(ui);
    let result = match event {
        Changed => FieldEvent.Changed, Submitted => FieldEvent.Submitted,
        Visibility => FieldEvent.Visibility, Blurred => FieldEvent.Blurred, None => FieldEvent.None,
    };
    return el,result;
}

var previews: PasswordField[24] = [PasswordField {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let state .= previews[ui.preview_slot];
    if ui.begin_demo("demo:password_field",true) {
        state = new("access",kui::tr(ui,"Access key","访问密钥"))
            .with_description(kui::tr(ui,"Use at least 8 characters.","至少输入 8 个字符。"))
            .with_value(kui::tr(ui,"kui-library-secret","kui-library-secret"));
    }
    let width = min(216.0,max(1.0,ui.viewport_w-32.0));
    let el,_ = state.field.render_control(ui,width,kui::FieldCheck.AccessKey);
    kui_ui::div(ui).w(width).flex_none().pb(32.0).flex_col().child(el)
}
