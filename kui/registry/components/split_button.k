// SplitButton — A primary action and a keyboard-accessible alternatives menu.
// Source-to-source pure-K port of KUI registry/src/components/split_button.rs & family_story.rs.

namespace kui_split_button;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.strip;

struct SplitChoice {
    id: const u8[:],
    label: const u8[:],
    ack_label: const u8[:],
    icon: kui::Glyph,
    danger: bool = false,
    disabled: bool = false,
}

struct SplitButton {
    id_str: const u8[:],
    primary_label: const u8[:],
    primary_icon: kui::Glyph = kui::Glyph.Send,
    has_primary_icon: bool = true,
    primary_tone: bool = true,
    height_px: f32 = 44.0,
    open: bool = false,
    last_action: i64 = -1,
    runs: i64 = 0,
    ack_until: f32 = 0.0,
    disabled_primary: bool = false,
}

fn new(id: const u8[:], label: const u8[:] = "Deploy") -> SplitButton {
    SplitButton {
        id_str: id,
        primary_label: label,
        primary_icon: kui::Glyph.Send,
        has_primary_icon: true,
        primary_tone: true,
        height_px: 44.0,
        open: false,
        last_action: -1,
        runs: 0,
        ack_until: 0.0,
        disabled_primary: false,
    }
}

fn primary(sb: SplitButton) -> SplitButton {
    SplitButton { primary_tone: true, ..sb }
}

fn with_height(sb: SplitButton, h: f32) -> SplitButton {
    SplitButton { height_px: h, ..sb }
}

fn update_label(sb: SplitButton&, label: const u8[:]) {
    sb.primary_label = label;
}

fn set_disabled(sb: SplitButton&, disabled: bool) {
    sb.disabled_primary = disabled;
}

fn render_with_choices(sb: SplitButton&, ui: kui_ui::Ui&, choices: const SplitChoice[:], primary_ack: const u8[:]) -> kui_ui::El, bool, const u8[:] {
    let base = kui_ui::eid_hash(sb.id_str);
    let main_id = kui_ui::eid_child(base,"publish");
    let popup = kui_ui::eid_child(base,"popup");
    var menu: kui::StripOption[>..] = [];
    for ch in choices {
        menu.push(kui::StripOption { id: ch.id, label: ch.label, icon: ch.icon, disabled: ch.disabled, danger: ch.danger });
    }
    let items: kui::StripChoice[2] = [
        kui::StripChoice { id: "publish", label: sb.primary_label, icon: sb.primary_icon,
            has_icon: sb.has_primary_icon, disabled: sb.disabled_primary, reserve: sb.primary_label },
        kui::StripChoice { id: "options", label: kui::tr(ui,"Publish more actions","更多发布操作"),
            icon: kui::Glyph.Down, disabled: choices.len == 0, icon_only: true, width: 38.0, options: menu },
    ];
    ui.state_of(popup).int_val = if sb.open { 2 } else { 0 };
    let event = kui::strip_input(ui,base,items,kui::StripLayout.Split);
    sb.open = event.open >= 0;
    let triggered = event.clicked >= 0;
    if triggered {
        sb.runs += 1;
        sb.last_action = event.option+1;
        sb.ack_until = kui_ui::now_secs() as f32 + 1.8;
        kui::strip_ack(ui,main_id,if event.option < 0 { primary_ack } else { choices[event.option].ack_label });
    }
    let msg = if !kui::strip_confirmed(ui,main_id,false) { "" }
        else if sb.last_action == 0 { primary_ack }
        else if sb.last_action > 0 && sb.last_action <= choices.len { choices[sb.last_action-1].ack_label }
        else { "" };
    let bar = kui::strip_draw(ui,base,items,kui::StripLayout.Split,sb.height_px,sb.primary_tone,event);
    return bar,triggered,msg;
}

fn render(sb: SplitButton&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let choices: SplitChoice[3] = [
        SplitChoice {
            id: "notify",
            label: kui::tr(ui, "Publish and notify", "发布并通知"),
            ack_label: kui::tr(ui, "Published and notified", "已发布并通知"),
            icon: kui::Glyph.Send,
        },
        SplitChoice {
            id: "draft",
            label: kui::tr(ui, "Save as draft", "保存草稿"),
            ack_label: kui::tr(ui, "Draft saved", "草稿已保存"),
            icon: kui::Glyph.Save,
        },
        SplitChoice {
            id: "delete",
            label: kui::tr(ui, "Delete draft", "删除草稿"),
            ack_label: kui::tr(ui, "Deleted", "已删除"),
            icon: kui::Glyph.Trash,
            danger: true,
        },
    ];
    let el, trig, _ = sb.render_with_choices(ui, choices, kui::tr(ui, "Published", "已发布"));
    return el, trig;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:split-button");
    var sb = new("publishing", kui::tr(ui, "Publish", "发布"));
    {
        let r .= ui.state_of(sid);
        sb.open = r.bool_val;
        sb.last_action = if r.initialized { r.int_val } else { -1 };
        sb.ack_until = r.float_val;
        if !r.initialized { r.initialized = true; r.int_val = -1; }
    }
    let choices: SplitChoice[3] = [
        SplitChoice {
            id: "notify",
            label: kui::tr(ui, "Publish and notify", "发布并通知"),
            ack_label: kui::tr(ui, "Published and notified", "已发布并通知"),
            icon: kui::Glyph.Send,
        },
        SplitChoice {
            id: "draft",
            label: kui::tr(ui, "Save as draft", "保存草稿"),
            ack_label: kui::tr(ui, "Draft saved", "草稿已保存"),
            icon: kui::Glyph.Save,
        },
        SplitChoice {
            id: "delete",
            label: kui::tr(ui, "Delete draft", "删除草稿"),
            ack_label: kui::tr(ui, "Deleted", "已删除"),
            icon: kui::Glyph.Trash,
            danger: true,
        },
    ];
    let el, _, notice = sb.render_with_choices(ui, choices, kui::tr(ui, "Published", "已发布"));
    {
        let r2 .= ui.state_of(sid);
        r2.bool_val = sb.open;
        r2.int_val = sb.last_action;
        r2.float_val = sb.ack_until;
    }

    var root = kui_ui::div(ui).relative().flex_col().items_center().pb(34.0).child(el);
    if notice.len > 0 {
        let y = max(520.0,ui.viewport_h)*0.5-215.0+40.0;
        root = root.child(kui_ui::div(ui).absolute().top(y-17.0).w_full().flex_row().justify_center()
            .child(kui_ui::text_el(ui,notice).text_size(12.0).text_color(p.secondary).whitespace_nowrap()));
    }
    root
}
