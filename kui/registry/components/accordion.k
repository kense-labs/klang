// Accordion — Collapsible sections with smooth spring height animation,
// single-open exclusion, rotating chevron, and keyboard navigation.
// Source-to-source pure-K port of KUI registry/src/components/accordion.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_accordion;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct AccordionItem {
    title: const u8[:],
    body: const u8[:],
}

struct AccordionChanged {
    index: i64 = -1,
    expanded: bool = false,
}

struct Accordion {
    id_str: const u8[:],
    open_idx: i64 = 0, // -1 = none open
    multiple: bool = false,
    open_mask: u64 = 1,
}

fn new(id: const u8[:] = "accordion", initial: i64 = 0) -> Accordion {
    Accordion {
        id_str: id,
        open_idx: initial,
        multiple: false,
        open_mask: if initial >= 0 { (1 << (initial as u64)) } else { 0 },
    }
}

fn render(acc: Accordion&, ui: kui_ui::Ui&, items: const AccordionItem[:]) -> kui_ui::El, AccordionChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(acc.id_str);

    var ev = AccordionChanged {};
    var anim_active = false;

    for i in 0..items.len {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "heading"), i);
        if ui.was_clicked(hid) {
            if acc.multiple {
                let bit: u64 = 1 << ((i % 63) as u64);
                acc.open_mask ^= bit;
                ev = AccordionChanged { index: i, expanded: (acc.open_mask & bit) != 0 };
            } else {
                if acc.open_idx == i {
                    acc.open_idx = -1;
                    ev = AccordionChanged { index: i, expanded: false };
                } else {
                    acc.open_idx = i;
                    ev = AccordionChanged { index: i, expanded: true };
                }
            }
        } else if ui.is_focused(hid) && items.len > 1 {
            if ui.key_pressed_named("Down") {
                let next_i = (i + 1) % items.len;
                ui.set_focus(kui_ui::eid_index(kui_ui::eid_child(base, "heading"), next_i), true);
            } else if ui.key_pressed_named("Up") {
                let prev_i = (i + items.len - 1) % items.len;
                ui.set_focus(kui_ui::eid_index(kui_ui::eid_child(base, "heading"), prev_i), true);
            }
        }
    }

    let w_cap = min(460.0, max(280.0, ui.viewport_w - 32.0));
    var col = kui_ui::div(ui)
        .id_u64(base)
        .w(w_cap).max_w(460.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .flex_col();

    for i in 0..items.len {
        let item = items[i];
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "heading"), i);
        let fid = kui_ui::eid_index(kui_ui::eid_child(base, "fold"), i);
        let is_open = if acc.multiple { ((acc.open_mask >> (i as u64)) & 1) != 0 } else { acc.open_idx == i };

        var frac: f32 = if is_open { 1.0 } else { 0.0 };
        {
            let fs .= ui.state_of(fid);
            if !fs.initialized {
                fs.initialized = true;
                fs.primary_slide.reset(frac);
            }
            fs.primary_slide.duration(if is_open { 1.0 } else { 0.0 }, if is_open { 0.28 } else { 0.20 }, rm);
            let f_raw, fa = fs.primary_slide.value(rm);
            frac = kui_ui::clamp01(f_raw);
            if fa { anim_active = true; }
        }

        let hdr = kui_ui::div(ui)
            .id_u64(hid)
            .role(kgpui::Role.Button)
            .aria_label(item.title)
            .expanded(is_open)
            .tab_index(0)
            .w_full().h(50.0).px_pad(16.0)
            .hover_bg(p.hover.opacity(0.55))
            .flex_row().items_center().justify_between().gap(12.0)
            .cursor_pointer().focus_ring(p.focus)
            .child(kui_ui::text_el(ui, item.title).text_size(14.0).font_medium().text_color(p.ink).flex_1().min_w(0.0))
            .child(kui::glyph_icon(ui, if frac > 0.5 { kui::Glyph.Up } else { kui::Glyph.Down }, 16.0, p.secondary));

        col = col.child(hdr);

        if frac > 0.01 {
            let content_h: f32 = if ui.viewport_w < 420.0 { 84.0 } else { 64.0 };
            let fold_box = kui_ui::div(ui)
                .w_full()
                .h(content_h * frac)
                .overflow_hidden()
                .opacity(kui_ui::clamp01((frac - 0.15) / 0.85))
                .child(
                    kui_ui::div(ui).w_full().px_pad(16.0).pb(16.0)
                        .child(kui_ui::text_el(ui, item.body).text_size(14.0).line_height(20.0).text_color(p.secondary))
                );
            col = col.child(fold_box);
        }

        if i + 1 < items.len {
            col = col.child(kui_ui::div(ui).w_full().h(1.0).bg(p.line));
        }
    }

    if anim_active { ui.request_animation_frame(); }
    return col, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:accordion");
    let items: AccordionItem[2] = [
        AccordionItem {
            title: kui::tr(ui, "What is included?", "包含哪些内容？"),
            body: kui::tr(
                ui,
                "Keyboard-accessible controls, responsive layouts, and animation that follows your motion preference.",
                "包含支持键盘操作的控件、自适应布局，以及遵循系统减少动效设置的动画。"
            ),
        },
        AccordionItem {
            title: kui::tr(ui, "Can I use this in a product?", "可以在产品中使用吗？"),
            body: kui::tr(
                ui,
                "Install the component in your workspace and connect it to your own data.",
                "将组件安装到工作区，再连接自己的业务数据。"
            ),
        },
    ];

    var acc = new("faq-accordion", 0);
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            acc.open_idx = rs.int_val - 1;
        } else {
            rs.initialized = true;
            rs.int_val = 1; // index 0 initially expanded
        }
    }

    let el, _ = acc.render(ui, items);
    {
        let rs .= ui.state_of(sid);
        rs.int_val = acc.open_idx + 1;
    }
    el
}
