// ExpandingButtonGroup — An action strip that reveals the focused or hovered label.
// Source-to-source pure-K port of KUI registry/src/components/expanding_button_group.rs & family_story.rs.

namespace kui_expanding_button_group;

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
    ack_label: const u8[:],
    icon: kui::Glyph,
    expanded_w: f32 = 96.0,
    disabled: bool = false,
    reserve: const u8[:] = "",
    copy_text: const u8[:] = "",
}

struct ExpandingButtonGroup {
    id_str: const u8[:],
    height_px: f32 = 36.0,
    primary_tone: bool = false,
}

fn new(id: const u8[:] = "expanding-button-group") -> ExpandingButtonGroup {
    ExpandingButtonGroup { id_str: id, height_px: 36.0, primary_tone: false }
}

fn with_height(g: ExpandingButtonGroup, h: f32) -> ExpandingButtonGroup {
    ExpandingButtonGroup { height_px: h, ..g }
}

fn primary(g: ExpandingButtonGroup) -> ExpandingButtonGroup {
    ExpandingButtonGroup { primary_tone: true, ..g }
}

fn render_strip(g: ExpandingButtonGroup, ui: kui_ui::Ui&, items: const Segment[:]) -> kui_ui::El, i64 {
    let base = kui_ui::eid_hash(g.id_str);
    var row: kui::StripChoice[>..] = [];
    for it in items {
        row.push(kui::StripChoice { id: it.id, label: it.label, icon: it.icon,
            disabled: it.disabled, width: it.expanded_w, reserve: it.reserve });
    }
    let layout = kui::StripLayout.Expanding;
    var event = kui::strip_input(ui,base,row,layout);
    for i in 0..items.len {
        let it = items[i];
        let id = kui_ui::eid_child(base,it.id);
        let hit = event.clicked == i;
        if it.copy_text.len > 0 {
            let result = kui::copy_feedback(ui,id,it.copy_text,hit);
            if result != 0 {
                kui::strip_ack(ui,id,if result > 0 { it.ack_label } else { kui::tr(ui,"Failed","失败") },result > 0);
                event.selected = i;
                ui.state_of(base).int_val = i;
            }
        } else if hit && it.ack_label.len > 0 { kui::strip_ack(ui,id,it.ack_label); }
    }
    return kui::strip_draw(ui,base,row,layout,g.height_px,g.primary_tone,event),event.clicked;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let row0: Segment[5] = [
        Segment { id: "reply", label: kui::tr(ui, "Reply", "回复"), ack_label: kui::tr(ui, "Replied", "已回复"), icon: kui::Glyph.Undo, expanded_w: 96.0, reserve: kui::tr(ui, "Replied", "已回复") },
        Segment { id: "forward", label: kui::tr(ui, "Forward", "转发"), ack_label: kui::tr(ui, "Forwarded", "已转发"), icon: kui::Glyph.Redo, expanded_w: 106.0, reserve: kui::tr(ui, "Forwarded", "已转发") },
        Segment { id: "archive", label: kui::tr(ui, "Archive", "归档"), ack_label: kui::tr(ui, "Archived", "已归档"), icon: kui::Glyph.Archive, expanded_w: 103.0, reserve: kui::tr(ui, "Archived", "已归档") },
        Segment { id: "snooze", label: kui::tr(ui, "Snooze", "延后"), ack_label: kui::tr(ui, "Snoozed", "已延后"), icon: kui::Glyph.Clock, expanded_w: 101.0, reserve: kui::tr(ui, "Snoozed", "已延后") },
        Segment { id: "delete", label: kui::tr(ui, "Delete", "删除"), ack_label: kui::tr(ui, "Deleted", "已删除"), icon: kui::Glyph.Trash, expanded_w: 96.0, reserve: kui::tr(ui, "Deleted", "已删除") },
    ];
    let row1: Segment[3] = [
        Segment { id: "download", label: kui::tr(ui, "Download", "下载"), ack_label: kui::tr(ui, "Downloaded", "已下载"), icon: kui::Glyph.Download, expanded_w: 108.0, reserve: kui::tr(ui, "Downloaded", "已下载") },
        Segment { id: "copy-link", label: kui::tr(ui, "Copy link", "复制链接"), ack_label: kui::tr(ui, "Copied", "已复制"), icon: kui::Glyph.Link, expanded_w: 102.0, reserve: kui::tr(ui, "Copied", "已复制"), copy_text: "https://example.com/launch" },
        Segment { id: "rename", label: kui::tr(ui, "Rename", "重命名"), ack_label: kui::tr(ui, "Renamed", "已重命名"), icon: kui::Glyph.Edit, expanded_w: 94.0, reserve: kui::tr(ui, "Renamed", "已重命名") },
    ];
    let row2: Segment[4] = [
        Segment { id: "publish", label: kui::tr(ui, "Publish", "发布"), ack_label: kui::tr(ui, "Published", "已发布"), icon: kui::Glyph.Globe, expanded_w: 112.0, reserve: kui::tr(ui, "Published", "已发布") },
        Segment { id: "duplicate", label: kui::tr(ui, "Duplicate", "复制副本"), ack_label: kui::tr(ui, "Duplicated", "已创建副本"), icon: kui::Glyph.Copy, expanded_w: 118.0, reserve: kui::tr(ui, "Duplicated", "已复制") },
        Segment { id: "pin", label: kui::tr(ui, "Pin", "固定"), ack_label: kui::tr(ui, "Pinned", "已固定"), icon: kui::Glyph.Pin, expanded_w: 82.0, reserve: kui::tr(ui, "Pin", "固定") },
        Segment { id: "delete", label: kui::tr(ui, "Delete", "删除"), ack_label: kui::tr(ui, "Deleted", "已删除"), icon: kui::Glyph.Trash, expanded_w: 96.0, reserve: kui::tr(ui, "Deleted", "已删除") },
    ];

    let e0, _ = new("expand-0").with_height(36.0).render_strip(ui, row0);
    let e1, _ = new("expand-1").with_height(28.0).render_strip(ui, row1);
    let e2, _ = new("expand-2").with_height(36.0).render_strip(ui, row2);

    kui_ui::div(ui)
        .w(min(336.0,ui.viewport_w-16.0))
        .flex_col().items_start().gap(20.0)
        .child(e0)
        .child(e1)
        .child(e2)
}
