// PasswordStrength — A new-password field with progressive 4-segment meter,
// spring-animated policy checklist, error shake, Suggest one, and Save validation.
// Source-to-source pure-K port of KUI registry/src/components/password_strength.rs
// and apps/story/src/family_story/fields.rs.

namespace kui_password_strength;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;
import kgpui;
import engine.text;
import primitives.field;
import primitives.char_class;

enum RuleKind {
    MinLength,
    UpperAndLower,
    HasDigit,
    HasSymbol,
    Custom,
}

struct PasswordRule {
    label_en: const u8[:],
    label_zh: const u8[:],
    kind: RuleKind,
    minimum: i64 = 0,
}

struct Strength {
    level: i64 = 0,
    too_short: bool = false,
    met: bool[..16] = [],
}

enum StrengthEvent {
    None,
    Changed,
    Submitted,
    Visibility,
}

struct PasswordStrength {
    field: kui::Field = kui::Field {},
    rules: PasswordRule[..16] = [],
    short_len: i64 = 8,
    score: Strength = Strength {},
    segments: kui_ui::Slide[4] = [kui_ui::Slide {omega:20.14};4],
    ticks: kui_ui::Slide[16] = [kui_ui::Slide {omega:20.14};16],
    word: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    shake: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn utf8_char_count(s: const u8[:]) -> i64 {
    var n: i64 = 0;
    for b in s {
        if (b & 0xC0) != 0x80 { n += 1; }
    }
    n
}

fn default_rules() -> PasswordRule[..16] {
    [
        PasswordRule { label_en: "At least 12 characters", label_zh: "至少 12 个字符", kind: RuleKind.MinLength, minimum: 12 },
        PasswordRule { label_en: "Upper and lowercase letters", label_zh: "同时包含大写和小写字母", kind: RuleKind.UpperAndLower, minimum: 0 },
        PasswordRule { label_en: "At least one number", label_zh: "至少包含一个数字", kind: RuleKind.HasDigit, minimum: 0 },
        PasswordRule { label_en: "At least one symbol", label_zh: "至少包含一个符号", kind: RuleKind.HasSymbol, minimum: 0 },
    ]
}

fn value(s: const PasswordStrength&) -> const u8[:] { s.field.value() }
fn strength(s: const PasswordStrength&) -> Strength { s.score }
fn all_met(score: Strength) -> bool {
    for ok in score.met { if !ok { return false; } }
    true
}

fn no_extra_rule(index: i64, text: const u8[:]) -> bool { false }

fn score_for<F>(rules: const PasswordRule[:], short_len: i64, text: const u8[:]) -> Strength {
    var flags: u32 = 0;
    var length: i64 = 0;
    var pos: i64 = 0;
    while pos < text.len {
        let cp,end = kui_ui::utf8_next(text,pos);
        flags |= kui::scalar_class(cp);
        length += 1;
        pos = end;
    }
    var score = Strength {too_short:length > 0 && length < short_len};
    var count: i64 = 0;
    for i in 0..rules.len {
        let rule = rules[i];
        let ok = match rule.kind {
            MinLength => length >= rule.minimum,
            UpperAndLower => (flags & 3) == 3,
            HasDigit => (flags & 4) != 0,
            HasSymbol => (flags & 8) != 0,
            Custom => F(i,text),
        };
        score.met.push(ok);
        if ok { count += 1; }
    }
    score.level = if length == 0 { 0 } else if score.too_short { 1 }
        else { max(1,min(4,round(4.0*count/max(1,rules.len)) as i64)) };
    score
}
fn evaluate_strength(text: const u8[:], short_len: i64) -> Strength {
    let rules = default_rules();
    score_for(rules,short_len,text,no_extra_rule)
}
fn rescore<F>(s: PasswordStrength&, rm: bool) {
    let result = score_for(s.rules,s.short_len,s.value(),F);
    if result.level != s.score.level || result.too_short != s.score.too_short { s.word.restart(rm); }
    for i in 0..s.rules.len { s.ticks[i].set(if result.met[i] { 1.0 } else { 0.0 },rm); }
    for i in 0..4 { s.segments[i].duration(if i < result.level { 1.0 } else { 0.0 },0.18+i*0.035,rm); }
    s.score = result;
}
fn new(id: const u8[:] = "password", label: const u8[:] = "New password") -> PasswordStrength {
    PasswordStrength {field:kui::field_new(id,label,kui::InputMode.Password),rules:default_rules(),
        score:Strength {met:[false,false,false,false]}}
}
fn with_policy(s: PasswordStrength, rules: PasswordRule[..16], short_length: i64) -> PasswordStrength {
    var out = PasswordStrength {rules:rules,short_len:max(0,short_length),ticks:[kui_ui::Slide {omega:20.14};16],..s};
    out.rescore(kui::disabled_motion(),no_extra_rule);
    out
}
fn set_value(s: PasswordStrength&, text: const u8[:]) {
    s.field.set_value(text);
    s.rescore(kui::disabled_motion(),no_extra_rule);
}
fn set_error(s: PasswordStrength&, text: const u8[:]) {
    if text.len > 0 && s.field.error != text { s.shake.restart(kui::disabled_motion()); }
    s.field.set_error(text);
}

fn paint_strength<F>(s: PasswordStrength&, ui: kui_ui::Ui&) -> i32, StrengthEvent {
    let p = kui::paint_get();
    let colors = kui::theme_global().tokens.colors;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let field,event = s.field.render_control(ui);
    let result = match event {
        Changed => StrengthEvent.Changed, Submitted => StrengthEvent.Submitted,
        Visibility => StrengthEvent.Visibility, _ => StrengthEvent.None,
    };
    s.rescore(rm,F);
    let level = s.score.level;
    let tone = if level == 0 { p.faint } else if level == 1 { colors.danger } else if level == 2 { colors.warning } else { colors.success };
    let word = if s.score.too_short { kui::tr(ui,"Too short","太短") } else if level == 1 { kui::tr(ui,"Weak","弱") }
        else if level == 2 { kui::tr(ui,"Fair","一般") } else if level == 3 { kui::tr(ui,"Good","良好") }
        else if level == 4 { kui::tr(ui,"Strong","强") } else { "" };
    let age,changing = s.word.time(0.19,rm);
    let shake,shaking = s.shake.time(0.28,rm);
    if changing || shaking { ui.request_animation_frame(); }
    let shift = if shaking { sin(shake*105.0)*4.0*(1.0-shake/0.28) } else { 0.0 };
    let t = kui_ui::ease(age/0.19);
    var meter = kui_ui::div(ui).id_u64(kui_ui::eid_child(s.field.id,"strength-meter")).role(kgpui::Role.Meter)
        .aria_label(str(kui::tr(ui,"Password strength","密码强度")," ",level,"/4 ",word))
        .flex_1().min_w_0().flex_row().items_center().gap(4.0);
    for i in 0..4 {
        let v,moving = s.segments[i].value(rm);
        if moving { ui.request_animation_frame(); }
        meter = meter.child(kui_ui::div(ui).flex_1().h(4.0).rounded_full().bg(p.line)
            .child(kui_ui::div(ui).w_pct(kui_ui::clamp01(v)).h_full().rounded_full().bg(tone)));
    }
    let line = kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0).child(meter)
        .child(kui_ui::text_el(ui,word).w(72.0).h(21.0).text_size(13.0).line_height(21.0).text_color(tone)
            .text_right().relative().top(3.0*(1.0-t)).opacity(0.5+0.5*t).whitespace_nowrap());
    var rules = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    let length = utf8_char_count(s.value());
    for i in 0..s.rules.len {
        let rule = s.rules[i];
        let ok = s.score.met[i];
        let v,moving = s.ticks[i].value(rm);
        if moving { ui.request_animation_frame(); }
        let tick = kui_ui::div(ui).size(16.0).flex_none().rounded_full().border_1()
            .bg(p.success.opacity(0.16*v)).border_color(p.faint.opacity(if ok { 0.0 } else { 0.55 }))
            .flex_row().items_center().justify_center().child(kui::glyph_icon(ui,kui::Glyph.Check,10.0,p.success).opacity(v));
        var row = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).child(tick)
            .child(kui_ui::text_el(ui,kui::tr(ui,rule.label_en,rule.label_zh)).flex_1().min_w_0()
                .text_size(13.0).line_height(21.0).text_color(if ok { p.ink } else { p.secondary }));
        if length > 0 && rule.minimum > length {
            let rem = rule.minimum-length;
            let remaining: u8[>..] = if ui.chinese { str("还差 ",rem," 个") } else { str(rem," more") };
            row = row.child(kui_ui::text_el(ui,remaining)
                .text_size(12.0).text_color(p.faint).whitespace_nowrap());
        }
        rules = rules.child(row);
    }
    let root = kui_ui::div(ui).w_full().flex_col().gap(15.0)
        .child(field.relative().left(shift)).child(line).child(rules);
    return root.idx,result;
}
fn render_with<F>(s: PasswordStrength&, ui: kui_ui::Ui&) -> kui_ui::El, StrengthEvent {
    let idx,event = s.paint_strength(ui,F);
    return kui_ui::El {idx:idx,ui:ui},event;
}
fn render(s: PasswordStrength&, ui: kui_ui::Ui&) -> kui_ui::El, StrengthEvent {
    let idx,event = s.paint_strength(ui,no_extra_rule);
    return kui_ui::El {idx:idx,ui:ui},event;
}

struct Preview {
    control: PasswordStrength = PasswordStrength {},
    saved: bool = false, next: i64 = 0,
}
var previews: Preview[24] = [Preview {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let preview .= previews[ui.preview_slot];
    if ui.begin_demo("demo:password-strength",true) { preview = Preview {control:new("password",kui::tr(ui,"New password","新密码"))}; }
    let ps .= preview.control;
    let suggest_id = kui_ui::eid_hash("pw-suggest");
    let save_id = kui_ui::eid_hash("pw-save");
    if ui.was_clicked(suggest_id) {
        let words: (const u8[:])[3] = ["Juniper!Lake24","Orbit-Forest73","Walnut!Cloud96"];
        ps.set_value(words[preview.next]);
        ps.set_error("");
        preview.next = (preview.next+1)%3;
        preview.saved = false;
    }
    let field_el,ev = ps.render(ui);
    if ev == StrengthEvent.Changed { preview.saved = false; }
    if ui.was_clicked(save_id) || ev == StrengthEvent.Submitted {
        let message = if ps.value().len == 0 { kui::tr(ui,"Enter a password first.","请先输入密码。") }
            else if !all_met(ps.score) { kui::tr(ui,"Meet all four requirements first.","请先满足全部四条要求。") } else { "" };
        ps.set_error(message);
        preview.saved = message.len == 0;
        ui.request_animation_frame();
    }
    let suggest_lbl = kui::tr(ui, "Suggest one", "生成示例");
    let save_lbl = if preview.saved { kui::tr(ui, "Saved", "已保存") } else { kui::tr(ui, "Save", "保存") };

    let suggest_btn = kui_ui::div(ui)
        .id_u64(suggest_id)
        .role(kgpui::Role.Button)
        .aria_label(suggest_lbl)
        .tab_index(0)
        .h(44.0).px_pad(16.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, suggest_lbl).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let save_btn = kui_ui::div(ui)
        .id_u64(save_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Save", "保存"))
        .tab_index(0)
        .h(44.0).min_w(99.0).px_pad(16.0).flex_none()
        .rounded(r).bg(p.bright).hover_bg(p.primary_hover(0.14))
        .flex_row().items_center().justify_center().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, save_lbl).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap())
        .child(kui::glyph_icon(ui, if preview.saved { kui::Glyph.Check } else { kui::Glyph.Arrow }, 14.0, p.inverse));

    let w_cap = min(360.0, max(1.0, ui.viewport_w - 32.0));
    kui_ui::div(ui)
        .w(w_cap).max_w(360.0)
        .flex_col().gap(18.0)
        .child(field_el)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                .child(suggest_btn)
                .child(save_btn)
        )
}
