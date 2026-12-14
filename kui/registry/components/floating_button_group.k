// FloatingButtonGroup — A spaced action tray with horizontal or vertical orientation.
// Source-to-source pure-K port of KUI registry/src/components/floating_button_group.rs & family_story.rs.

namespace kui_floating_button_group;

import std;
import engine.color;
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
    icon: kui::Glyph,
    icon_only: bool = true,
    min_w: f32 = 36.0,
    disabled: bool = false,
    divider_before: bool = false,
    toggled: bool = false,
    toggle: bool = false,
    reserve: const u8[:] = "",
}

struct FloatingButtonGroup {
    id_str: const u8[:],
    height_px: f32 = 36.0,
    is_vertical: bool = false,
    primary_tone: bool = false,
}

fn new(id: const u8[:] = "floating-button-group") -> FloatingButtonGroup {
    FloatingButtonGroup { id_str: id, height_px: 36.0, is_vertical: false, primary_tone: false }
}

fn vertical(f: FloatingButtonGroup) -> FloatingButtonGroup {
    FloatingButtonGroup { is_vertical: true, ..f }
}

fn with_height(f: FloatingButtonGroup, h: f32) -> FloatingButtonGroup {
    FloatingButtonGroup { height_px: h, ..f }
}

fn primary(f: FloatingButtonGroup) -> FloatingButtonGroup {
    FloatingButtonGroup { primary_tone: true, ..f }
}

fn render_tray(f: FloatingButtonGroup, ui: kui_ui::Ui&, items: const Segment[:]) -> kui_ui::El, i64 {
    let base = kui_ui::eid_hash(f.id_str);
    let layout = if f.is_vertical { kui::StripLayout.Vertical } else { kui::StripLayout.Floating };
    var row: kui::StripChoice[>..] = [];
    for it in items {
        row.push(kui::StripChoice { id: it.id, label: it.label, icon: it.icon,
            active: it.toggled, disabled: it.disabled, icon_only: it.icon_only,
            divider: it.divider_before, toggle: it.toggle, width: it.min_w, reserve: it.reserve });
    }
    let event = kui::strip_input(ui,base,row,layout);
    return kui::strip_draw(ui,base,row,layout,f.height_px,f.primary_tone,event),event.clicked;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:floating-button-group");
    let undo_disabled = ui.state_of(sid).bool_val;
    let redo_disabled = !undo_disabled;
    var zoom = ui.state_of(sid).int_val;
    if zoom < 10 { zoom = 100; }
    let t0_items: Segment[5] = [
        Segment { id: "undo", label: kui::tr(ui, "Undo", "撤销"), icon: kui::Glyph.Undo, icon_only: true, disabled: undo_disabled },
        Segment { id: "redo", label: kui::tr(ui, "Redo", "重做"), icon: kui::Glyph.Redo, icon_only: true, disabled: redo_disabled },
        Segment { id: "comment", label: kui::tr(ui, "Comment", "评论"), icon: kui::Glyph.Comment, icon_only: true, divider_before: true },
        Segment { id: "share", label: kui::tr(ui, "Share", "分享"), icon: kui::Glyph.Link, icon_only: false, min_w: 91.0, reserve: kui::tr(ui,"Copied","已复制") },
        Segment { id: "present", label: kui::tr(ui, "Present", "演示"), icon: kui::Glyph.Play, icon_only: false, min_w: 94.0, divider_before: true, reserve: kui::tr(ui,"Present","演示") },
    ];
    let tray0, hit0 = new("tray-0").render_tray(ui, t0_items);
    let t1_items: Segment[5] = [
        Segment { id: "zoom-in", label: kui::tr(ui, "Zoom in", "放大"), icon: kui::Glyph.ZoomIn, icon_only: true },
        Segment { id: "zoom-out", label: kui::tr(ui, "Zoom out", "缩小"), icon: kui::Glyph.ZoomOut, icon_only: true },
        Segment { id: "fit", label: kui::tr(ui, "Zoom to fit", "适应窗口"), icon: kui::Glyph.Fit, icon_only: true, disabled: true },
        Segment { id: "lock", label: kui::tr(ui, "Lock layer", "锁定图层"), icon: kui::Glyph.Lock, icon_only: true, divider_before: true, toggle: true },
        Segment { id: "hide", label: kui::tr(ui, "Hide layer", "隐藏图层"), icon: kui::Glyph.Eye, icon_only: true, toggle: true },
    ];
    let tray1, hit1 = new("tray-1").vertical().render_tray(ui, t1_items);
    let t2_items: Segment[4] = [
        Segment { id: "copy-text", label: kui::tr(ui, "Copy text", "复制文字"), icon: kui::Glyph.Copy, icon_only: true, min_w: 30.0 },
        Segment { id: "pin", label: kui::tr(ui, "Pin message", "固定消息"), icon: kui::Glyph.Pin, icon_only: true, min_w: 30.0, toggle: true },
        Segment { id: "archive", label: kui::tr(ui, "Archive", "归档"), icon: kui::Glyph.Archive, icon_only: true, min_w: 30.0 },
        Segment { id: "delete", label: kui::tr(ui, "Delete", "删除"), icon: kui::Glyph.Trash, icon_only: true, min_w: 30.0, disabled: true, divider_before: true },
    ];
    let tray2, hit2 = new("tray-2").with_height(30.0).render_tray(ui, t2_items);
    if hit0 == 0 || hit0 == 1 {
        ui.state_of(sid).bool_val = hit0 == 0;
        ui.request_animation_frame();
    }
    if hit0 == 3 || hit2 == 0 { kui::clipboard_write(ui,"https://example.com/launch"); }
    if hit1 == 0 { zoom = min(200,zoom+10); }
    if hit1 == 1 { zoom = max(10,zoom-10); }
    ui.state_of(sid).int_val = zoom;
    kui_ui::div(ui).flex_col().items_center().gap(32.0).child(tray0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(32.0).child(tray1).child(tray2))
}
