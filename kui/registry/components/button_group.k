// ButtonGroup — A segmented group with shared highlighting.
// Source-to-source pure-K port of KUI registry/src/components/button_group.rs & family_story.rs.

namespace kui_button_group;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.clipboard;
import primitives.family;
import primitives.glyph;
import primitives.strip;

struct Segment {
    id: const u8[:],
    label: const u8[:],
    icon: kui::Glyph = kui::Glyph.Check,
    has_icon: bool = false,
    icon_only: bool = false,
    min_w: f32 = 0.0,
    disabled: bool = false,
    acked: bool = false,
    reserve: const u8[:] = "",
    ack_label: const u8[:] = "",
    copy_text: const u8[:] = "",
    options: const kui::StripOption[:] = kui::strip_empty_options,
}

struct ButtonGroup {
    id_str: const u8[:],
    height_px: f32 = 42.0,
    primary_tone: bool = false,
}

fn new(id: const u8[:] = "button-group") -> ButtonGroup {
    ButtonGroup { id_str: id, height_px: 42.0, primary_tone: false }
}

fn with_height(g: ButtonGroup, h: f32) -> ButtonGroup {
    ButtonGroup { height_px: h, ..g }
}

fn primary(g: ButtonGroup) -> ButtonGroup {
    ButtonGroup { primary_tone: true, ..g }
}

fn render_actions(g: ButtonGroup, ui: kui_ui::Ui&, items: const Segment[:]) -> kui_ui::El, i64, i64 {
    let base = kui_ui::eid_hash(g.id_str);
    var row: kui::StripChoice[>..] = [];
    for it in items {
        row.push(kui::StripChoice { id: it.id, label: it.label,
            icon: if it.acked { kui::Glyph.Check } else { it.icon }, has_icon: it.has_icon || it.acked,
            disabled: it.disabled, icon_only: it.icon_only, width: it.min_w, reserve: it.reserve, options: it.options });
    }
    let layout = kui::StripLayout.Joined;
    let event = kui::strip_input(ui,base,row,layout);
    for i in 0..items.len {
        let it = items[i];
        let id = kui_ui::eid_child(base,it.id);
        let hit = event.clicked == i;
        if it.copy_text.len > 0 {
            let result = kui::copy_feedback(ui,id,it.copy_text,hit);
            if result != 0 {
                kui::strip_ack(ui,id,if result > 0 { it.ack_label } else { kui::tr(ui,"Failed","失败") },result > 0);
            }
        } else if hit && it.ack_label.len > 0 { kui::strip_ack(ui,id,it.ack_label); }
    }
    let el = kui::strip_draw(ui,base,row,layout,g.height_px,g.primary_tone,event);
    return el,event.clicked,event.option;
}

fn render_group(g: ButtonGroup, ui: kui_ui::Ui&, items: const Segment[:]) -> kui_ui::El, i64 {
    let el,hit,_ = g.render_actions(ui,items);
    return el,hit;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let archive = kui_ui::eid_child(kui_ui::eid_hash("group-0"),"archive");
    let preview = kui_ui::eid_child(kui_ui::eid_hash("group-2"),"preview");
    let zoom_id = kui_ui::eid_hash("group-1");
    let value = kui_ui::eid_child(zoom_id,"percentage");
    let archived = ui.state_of(archive).bool_val != ui.was_clicked(archive);
    let previewing = ui.state_of(preview).bool_val != ui.was_clicked(preview);
    ui.state_of(archive).bool_val = archived;
    ui.state_of(preview).bool_val = previewing;
    var zoom = ui.state_of(value).int_val;
    if zoom < 10 || ui.was_clicked(kui_ui::eid_child(zoom_id,"zoom")) { zoom = 100; }
    if ui.was_clicked(kui_ui::eid_child(zoom_id,"zoom-in")) { zoom = min(200,zoom+10); }
    if ui.was_clicked(kui_ui::eid_child(zoom_id,"zoom-out")) { zoom = max(10,zoom-10); }
    ui.state_of(value).int_val = zoom;
    let menu: kui::StripOption[3] = [
        kui::StripOption { id: "pin", label: kui::tr(ui,"Pin to sidebar","固定到侧栏"), icon: kui::Glyph.Pin },
        kui::StripOption { id: "final", label: kui::tr(ui,"Mark as final","标为最终版"), icon: kui::Glyph.Check },
        kui::StripOption { id: "delete", label: kui::tr(ui,"Delete copy","删除副本"), icon: kui::Glyph.Trash, disabled: true },
    ];
    let copied = kui::tr(ui,"Copied","已复制");
    let restored = kui::tr(ui,"Restore","还原");
    let row0: Segment[4] = [
        Segment { id: "share", label: kui::tr(ui,"Share","分享"), icon: kui::Glyph.Link, has_icon: true,
            reserve: copied, ack_label: copied, copy_text: "https://example.com/launch" },
        Segment { id: "duplicate", label: kui::tr(ui,"Duplicate","复制副本"), icon: kui::Glyph.Copy, has_icon: true,
            reserve: kui::tr(ui,"Duplicated","已复制"), ack_label: kui::tr(ui,"Duplicated","已创建副本") },
        Segment { id: "archive", label: if archived { restored } else { kui::tr(ui,"Archive","归档") },
            icon: kui::Glyph.Archive, has_icon: true, reserve: restored },
        Segment { id: "more", label: kui::tr(ui,"More actions","更多操作"), icon: kui::Glyph.Down,
            has_icon: true, icon_only: true, min_w: 38.0, options: menu },
    ];
    let first,_,_ = new("group-0").render_actions(ui,row0);
    let percent = str(zoom,"%");
    let row1: Segment[3] = [
        Segment { id: "zoom-out", label: kui::tr(ui,"Zoom out","缩小"), icon: kui::Glyph.Minus, has_icon: true, icon_only: true, min_w: 34.0 },
        Segment { id: "zoom", label: percent, min_w: 71.0 },
        Segment { id: "zoom-in", label: kui::tr(ui,"Zoom in","放大"), icon: kui::Glyph.Plus, has_icon: true, icon_only: true, min_w: 34.0 },
    ];
    let second,_ = new("group-1").with_height(34.0).render_group(ui,row1);
    let saved = kui::tr(ui,"Saved","已保存");
    let watch = kui::tr(ui,"Preview","预览");
    let row2: Segment[2] = [
        Segment { id: "save", label: kui::tr(ui,"Save","保存"), icon: kui::Glyph.Save, has_icon: true,
            reserve: saved, ack_label: saved },
        Segment { id: "preview", label: if previewing { kui::tr(ui,"Edit","编辑") } else { watch },
            icon: kui::Glyph.Eye, has_icon: true, reserve: watch },
    ];
    let third,_ = new("group-2").primary().render_group(ui,row2);
    kui_ui::div(ui).flex_col().items_center().gap(24.0).child(first).child(second).child(third)
}
