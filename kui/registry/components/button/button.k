// Interactive KUI Button builder with Primary/Secondary/Ghost/Danger variants,
// Sm/Md/Lg sizes, leading/trailing/icon-only glyphs, loading/disabled states,
// spring hover/press feedback, and keyboard Enter/Space activation.
// Exact 1:1 port of KUI registry/src/components/button/button.rs & DESIGN.md §5.

namespace kui;

import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import foundation.init;
import primitives.sizing;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;
import .style;

struct Button {
    id_str: const u8[:],
    label_str: const u8[:] = "",
    variant: ButtonVariant = ButtonVariant.Primary,
    sz: Size = Size.Md,
    icon_glyph: Glyph = Glyph.Check,
    has_icon: bool = false,
    trailing: bool = false,
    only_icon: bool = false,
    is_disabled: bool = false,
    is_loading: bool = false,
}

fn button(id: const u8[:]) -> Button {
    Button { id_str: id, .. }
}

fn label(b: Button, text: const u8[:]) -> Button { Button { label_str: text, ..b } }
fn primary(b: Button) -> Button { Button { variant: ButtonVariant.Primary, ..b } }
fn secondary(b: Button) -> Button { Button { variant: ButtonVariant.Secondary, ..b } }
fn ghost(b: Button) -> Button { Button { variant: ButtonVariant.Ghost, ..b } }
fn danger(b: Button) -> Button { Button { variant: ButtonVariant.Danger, ..b } }
fn with_size(b: Button, sz: Size) -> Button { Button { sz: sz, ..b } }
fn disabled(b: Button, d: bool) -> Button { Button { is_disabled: d, ..b } }
fn loading(b: Button, l: bool) -> Button { Button { is_loading: l, ..b } }
fn with_icon(b: Button, g: Glyph, trailing: bool = false) -> Button {
    Button { icon_glyph: g, has_icon: true, trailing: trailing, ..b }
}
fn icon_only(b: Button, g: Glyph) -> Button {
    Button { icon_glyph: g, has_icon: true, only_icon: true, ..b }
}

// Render Button with active KUI Theme. Returns (El, clicked: bool).
// Disabled and loading states stay inert and never fire activation.
fn render(b: Button, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let t = theme_global();
    let p = paint_get();
    let rm = t.reduced_motion || ui.reduced_motion;
    let inert = b.is_disabled || b.is_loading;
    let eid = kui_ui::eid_hash(b.id_str);
    var colors = t.tokens.colors;
    let defaults = if ui.dark_mode { color_tokens_dark() } else { color_tokens_light() };
    if kui_ui::hsla_eq(colors.surface, defaults.surface) { colors.surface = p.panel; }
    if kui_ui::hsla_eq(colors.foreground, defaults.foreground) { colors.foreground = p.ink; }
    if kui_ui::hsla_eq(colors.accent, defaults.accent) && t.accent.for_mode(t.mode).is_transparent() {
        colors.accent = p.bright;
        colors.accent_foreground = p.inverse;
    }
    if kui_ui::hsla_eq(colors.border, defaults.border) { colors.border = p.line; }
    let normal = button_chrome_with_radius(b.variant, b.sz, colors, t.tokens.radius.md);
    let look = if b.is_disabled { button_disabled_chrome(b.variant, t.tokens.colors, normal) } else { normal };
    let gap: f32 = if b.has_icon && !b.only_icon { 8.0 } else { 0.0 };
    let fixed = 2.0 * (look.pad_x + 1.0) + (if b.has_icon { 16.0 + gap } else { 0.0 });
    let target = if b.only_icon { look.min_h } else { fixed + label_advance(b.label_str, 14.0) };
    let wide = control_width(ui, eid, target, 0.0, rm);
    let old,previous,age = button_transition(ui,eid,b,rm);
    var hover: f32 = 0.0;
    var down: f32 = 0.0;
    var turn: f32 = 0.0;
    {
        let st .= ui.state_of(eid);
        if inert {
            st.press_slide.reset(0.0);
            st.hover_slide.reset(0.0);
        } else {
            st.hover_slide.set(if ui.is_hovered(eid) { 1.0 } else { 0.0 }, rm);
            st.press_slide.set(if ui.control_pressed(eid) { 1.0 } else { 0.0 }, rm);
        }
        let hv, ha = st.hover_slide.value(rm);
        let dv, da = st.press_slide.value(rm);
        hover = kui_ui::clamp01(hv);
        down = kui_ui::clamp01(dv);
        if st.bool_val != b.is_loading {
            st.bool_val = b.is_loading;
            st.clock.restart(rm);
        }
        if b.is_loading && !rm { turn = st.clock.age(false) / 0.8; }
        if ha || da || (b.is_loading && !rm) { ui.request_animation_frame(); }
    }
    let scale = 1.0 - down * (if b.only_icon { 0.04 } else if wide > 220.0 { 0.015 } else { 0.03 });
    let tint = if b.variant == ButtonVariant.Primary { t.accent.hover_tint(look.bg, look.fg, 0.065) } else { look.fg };
    let bg = look.bg.blend(tint.opacity(0.065 * hover));
    let check_ok = b.variant != ButtonVariant.Primary || !t.accent.is_shared_color() || kui_ui::contrast(colors.success, bg) >= 3.0;
    let ink = if b.icon_glyph == Glyph.Check && check_ok { colors.success } else { look.fg };
    var face = kui_ui::div(ui).flex_none().w(wide * scale).h(look.min_h * scale)
        .rounded(look.radius).border_1().border_color(look.border).bg(bg)
        .flex_row().items_center().justify_center().gap(gap * scale);
    if b.is_loading {
        face = face.child(glyph_spinner(ui, 16.0, turn, look.fg));
    } else {
        let side = 16.0*scale;
        if b.has_icon && !b.trailing { face = face.child(button_icon(ui,b.icon_glyph,previous,side,age,look.fg,ink)); }
        if !b.only_icon {
            face = face.child(control_lettering(ui,old,b.label_str,14.0*scale,look.fg,max(0.0,wide-fixed)*scale,age));
        }
        if b.has_icon && b.trailing { face = face.child(button_icon(ui,b.icon_glyph,previous,side,age,look.fg,ink)); }
    }
    var hit = kui_ui::div(ui).id_u64(eid).role(kgpui::Role.Button)
        .aria_label(if b.label_str.len > 0 { b.label_str } else { b.id_str })
        .tab_index(if b.is_disabled { -1 } else { 0 }).disabled(b.is_disabled).busy(b.is_loading)
        .w(wide).h(look.min_h).flex_none().flex_row().items_center().justify_center()
        .rounded(look.radius).focus_ring(colors.focus_outline).child(face);
    if b.is_disabled && b.variant == ButtonVariant.Primary { hit = hit.opacity(0.52); }
    if !inert { hit = hit.cursor_pointer(); }
    return hit, !inert && ui.was_clicked(eid);
}

fn feedback_button(ui: kui_ui::Ui&, id: const u8[:], copied: bool, only: bool) -> Button {
    let label: const u8[:] = if ui.chinese { "复制链接" } else { "Copy link" };
    let done: const u8[:] = if ui.chinese { "已复制" } else { "Copied" };
    var b = button(id).secondary().with_size(Size.Sm).with_icon(if copied { Glyph.Check } else { Glyph.Copy });
    b.only_icon = only;
    b.label_str = if copied { done } else { label };
    b
}

// BaseButtons, shared by the native and web hosts.
fn button_demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = paint_get();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash("demo:base-buttons");

    let s_copy0 = kui_ui::eid_index(base, 1);
    let s_copy1 = kui_ui::eid_index(base, 2);
    let s_busy  = kui_ui::eid_index(base, 3);
    let s_note  = kui_ui::eid_index(base, 4);

    // Completion timers are independent of the reduced-motion setting.
    let copied0 = ui.state_of(s_copy0).clock.age(false) < 1.8;
    let copied1 = ui.state_of(s_copy1).clock.age(false) < 1.8;
    let busy = ui.state_of(s_busy).clock.age(false) < 1.2;
    var note_idx = ui.state_of(s_note).int_val;
    if note_idx >= 9 && ui.state_of(s_note).clock.age(false) >= 1.8 { note_idx = 0; }
    if copied0 || copied1 || busy || note_idx >= 9 { ui.request_animation_frame(); }

    // Row 1: Variants
    let b_p, c_p = button("btn-save").primary().label(if en { "Save changes" } else { "保存更改" }).render(ui);
    let b_s, c_s = button("btn-sec").secondary().label(if en { "Secondary" } else { "次要按钮" }).render(ui);
    let b_g, c_g = button("btn-gho").ghost().label(if en { "Ghost" } else { "幽灵按钮" }).render(ui);
    let b_d, c_d = button("btn-del").danger().label(if en { "Delete" } else { "删除" }).render(ui);
    if c_p { note_idx = 1; }
    if c_s { note_idx = 2; }
    if c_g { note_idx = 3; }
    if c_d { note_idx = 4; }

    let styles_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(b_p).child(b_s).child(b_g).child(b_d);

    // Row 2: Icons & sizes
    let b_add, _ = button("btn-add").secondary().with_size(Size.Sm).with_icon(Glyph.Plus, false)
        .label(if en { "Add item" } else { "添加项目" }).render(ui);
    let b_cont, _ = button("btn-cont").primary().with_icon(Glyph.Arrow, true)
        .label(if en { "Continue" } else { "继续" }).render(ui);
    let b_more, _ = button("btn-more").ghost().with_size(Size.Sm).icon_only(Glyph.More)
        .label(if en { "More options" } else { "更多选项" }).render(ui);
    let b_lg, _ = button("btn-lg").secondary().with_size(Size.Lg)
        .label(if en { "Large" } else { "大按钮" }).render(ui);

    let icons_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(b_add).child(b_cont).child(b_more).child(b_lg);

    // Row 3: Interactive feedback (Copy, Copy Icon, Loading Upload, Disabled)
    let b_cp0, hit_cp0 = feedback_button(ui, "btn-cp0", copied0, false).render(ui);
    let b_cp1, hit_cp1 = feedback_button(ui, "btn-cp1", copied1, true).render(ui);
    let b_up, hit_up = button("btn-up").secondary().with_size(Size.Sm)
        .loading(busy)
        .label(if en { "Upload file" } else { "上传文件" })
        .render(ui);
    let b_dis, _ = button("btn-dis").secondary().with_size(Size.Sm)
        .disabled(true)
        .label(if en { "Disabled" } else { "已禁用" })
        .render(ui);

    let result0 = copy_feedback(ui, s_copy0, "kui add button", hit_cp0);
    let result1 = copy_feedback(ui, s_copy1, "kui add button", hit_cp1);
    if result0 != 0 || result1 != 0 {
        let ok = result0 > 0 || result1 > 0;
        let slot .= ui.state_of(if result0 != 0 { s_copy0 } else { s_copy1 });
        if ok { slot.clock.restart(false); } else { slot.clock.stop(); }
        note_idx = if ok { 9 } else { 10 };
        ui.state_of(s_note).clock.restart(false);
        ui.request_animation_frame();
    }
    if hit_up && !busy {
        ui.state_of(s_busy).clock.restart(false);
        ui.request_animation_frame();
    }

    let sn .= ui.state_of(s_note);
    sn.int_val = note_idx;

    let feedback_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(b_cp0).child(b_cp1).child(b_up).child(b_dis);

    let note_txt: const u8[:] = match note_idx {
        1 => if en { "Save changes" } else { "保存更改" },
        2 => if en { "Secondary" } else { "次要按钮" },
        3 => if en { "Ghost" } else { "幽灵按钮" },
        4 => if en { "Delete" } else { "删除" },
        9 => if en { "Link copied" } else { "链接已复制" },
        10 => if en { "Copy failed" } else { "复制失败" },
        _ => "",
    };

    var root = kui_ui::div(ui).relative().top(-17.0).w_full().max_w(580.0).flex_col().items_center().gap(20.0)
        .child(
            kui_ui::div(ui).flex_col().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, if en { "Styles" } else { "样式" }).text_size(12.0).line_height(19.0).text_color(p.secondary))
                .child(styles_row)
        )
        .child(
            kui_ui::div(ui).flex_col().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, if en { "Icons and sizes" } else { "图标与尺寸" }).text_size(12.0).line_height(19.0).text_color(p.secondary))
                .child(icons_row)
        )
        .child(
            kui_ui::div(ui).flex_col().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, if en { "Feedback and states" } else { "反馈与状态" }).text_size(12.0).line_height(19.0).text_color(p.secondary))
                .child(feedback_row)
        );
    if note_txt.len > 0 {
        root = root.child(
            kui_ui::div(ui).absolute().bottom(-27.0).h(19.0).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, note_txt).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }
    root
}

// The retained UI state stores indices. Keep the conversion local to the glyph layer.
let button_marks: Glyph[62] = [
    Glyph.More, Glyph.Arrow, Glyph.ArrowUp, Glyph.Send, Glyph.Down, Glyph.Up,
    Glyph.Check, Glyph.Close, Glyph.Menu, Glyph.Play, Glyph.Pause, Glyph.Plus,
    Glyph.Minus, Glyph.Copy, Glyph.Link, Glyph.Archive, Glyph.Undo, Glyph.Redo,
    Glyph.Comment, Glyph.Mic, Glyph.Search, Glyph.Slash, Glyph.ZoomIn, Glyph.ZoomOut,
    Glyph.Fit, Glyph.Lock, Glyph.Eye, Glyph.Pin, Glyph.Trash, Glyph.Clock,
    Glyph.Download, Glyph.Edit, Glyph.Globe, Glyph.Save, Glyph.Sun, Glyph.Moon,
    Glyph.Bell, Glyph.BellOff, Glyph.Heart, Glyph.User, Glyph.Folder, Glyph.FolderKanban,
    Glyph.ClosedFolder, Glyph.FolderCheck, Glyph.HelpCircle, Glyph.FileText, Glyph.SmilePlus, Glyph.Celebrate,
    Glyph.Like, Glyph.Bulb, Glyph.Curious, Glyph.Rocket, Glyph.Monitor, Glyph.Settings,
    Glyph.Card, Glyph.LogOut, Glyph.Spinner, Glyph.Alert, Glyph.Book, Glyph.Plane,
    Glyph.Wallet, Glyph.Bag,
];

fn button_transition(ui: kui_ui::Ui&, eid: u64, b: Button, rm: bool) -> u8[..256], i64, f32 {
    let label = if b.only_icon { "" } else { b.label_str };
    let key = kui_ui::eid_child(eid,"label");
    let prior = kui_ui::eid_child(eid,"old-label");
    var icon = -1;
    if b.has_icon {
        for i in 0..button_marks.len { if button_marks[i] == b.icon_glyph { icon = i; break; } }
    }
    let current = ui.read_text_state(key,label);
    let changed = current != label && label.len <= 256;
    var old_mark = -1;
    var age: f32 = 1.0;
    {
        let state .= ui.state_of(kui_ui::eid_child(eid,"content"));
        if !state.initialized {
            state.initialized = true;
            state.int_val = icon;
            state.float_val = icon;
        }
        if changed || state.int_val != icon {
            state.float_val = state.int_val;
            state.int_val = icon;
            state.clock.restart(rm);
        }
        old_mark = state.float_val as i64;
        let elapsed,moving = state.clock.time(0.30,rm);
        age = elapsed;
        if moving { ui.request_animation_frame(); }
    }
    if changed {
        ui.write_text_state(prior,current);
        ui.write_text_state(key,label);
    }
    let old = ui.read_text_state(prior,label);
    return old,old_mark,age;
}

fn button_icon(ui: kui_ui::Ui&, mark: Glyph, previous: i64, side: f32, age: f32, fg: kgpui::Hsla, ink: kgpui::Hsla) -> kui_ui::El {
    var slot = kui_ui::div(ui).relative().size(side).flex_none();
    if age >= 0.22 || (previous >= 0 && button_marks[previous] == mark) {
        return slot.child(glyph_icon(ui,mark,side,ink));
    }
    if previous >= 0 && age < 0.10 {
        slot = slot.child(kui_ui::div(ui).absolute().inset_0().opacity(1.0-kui_ui::ease(age/0.10))
            .child(glyph_icon(ui,button_marks[previous],side,fg)));
    }
    slot.child(glyph_reveal(ui,mark,side,ink.opacity(kui_ui::ease(age/0.16)),kui_ui::ease(age/0.22)))
}
