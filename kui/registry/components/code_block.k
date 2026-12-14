// CodeBlock — A labelled source excerpt with clipboard copy feedback and optional fold toggle.
// Pure-K port of KUI registry/src/components/code_block.rs + family_story/navigation.rs.

namespace kui_code_block;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;

struct CodeBlock {
    id_str: const u8[:],
    filename: const u8[:],
    language: const u8[:],
    source: const u8[:],
    max_lines: i64 = 0,
    lines: i64 = 1,
    open: bool = false,
    fold: f32 = 0.0,
    copied_until: f64 = 0.0,
    last_time: f64 = 0.0,
}

fn count_lines(s: const u8[:]) -> i64 {
    var n: i64 = 1;
    for i in 0..s.len {
        if s[i] == '\n' { n += 1; }
    }
    n
}

fn new(
    id: const u8[:] = "code-block",
    filename: const u8[:] = "button.rs",
    language: const u8[:] = "Rust",
    source: const u8[:] = "Button::new(\"review\")\n    .label(\"Review changes\").secondary()",
    max_lines: i64 = 0,
) -> CodeBlock {
    CodeBlock {
        id_str: id,
        filename: filename,
        language: language,
        source: source,
        max_lines: max_lines,
        lines: count_lines(source),
        open: false,
        fold: 0.0,
        copied_until: 0.0,
        last_time: 0.0,
    }
}

fn render(cb: CodeBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let still = kui::disabled_motion();
    let base = kui_ui::eid_hash(cb.id_str);
    let now = kui_ui::now_secs();
    let dt: f32 = if cb.last_time > 0.0 {
        clamp((now - cb.last_time) as f32, 0.0, 0.05)
    } else {
        0.016
    };
    cb.last_time = now;

    let copy_id = kui_ui::eid_child(base, "copy");
    let fold_id = kui_ui::eid_child(base, "toggle-source");

    if ui.was_clicked(copy_id) {
        let _ = kui::clipboard_write(ui, cb.source);
        cb.copied_until = now + 1.8;
    }

    let foldable = cb.max_lines > 0 && cb.max_lines < cb.lines;
    if foldable && ui.was_clicked(fold_id) {
        cb.open = !cb.open;
    }

    let target_fold: f32 = if cb.open { 1.0 } else { 0.0 };
    if still {
        cb.fold = target_fold;
    } else {
        let step = clamp(dt / 0.20, 0.0, 1.0);
        cb.fold = cb.fold + (target_fold - cb.fold) * step;
    }

    let copied = now < cb.copied_until;
    let copy_lbl = if copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy code", "复制代码")
    };
    let fold_lbl = if cb.open {
        kui::tr(ui, "Show less", "收起")
    } else {
        kui::tr(ui, "Show all", "显示全部")
    };

    // Split source into display lines
    var src_box = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "source"))
        .tab_index(0)
        .w_full()
        .p(16.0)
        .border_t_1()
        .border_color(p.line)
        .bg(p.stage)
        .flex_col()
        .gap(2.0)
        .overflow_hidden();

    let max_vis: i64 = if foldable && !cb.open { cb.max_lines } else { cb.lines };
    var line_start: i64 = 0;
    var line_idx: i64 = 0;
    for i in 0..(cb.source.len + 1) {
        let at_end = i == cb.source.len;
        if at_end || cb.source[i] == '\n' {
            if line_idx < max_vis {
                let seg = cb.source[line_start..i];
                src_box = src_box.child(
                    kui_ui::text_el(ui, if seg.len == 0 { " " } else { seg })
                        .text_size(13.0)
                        .font_mono()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                );
            }
            line_start = i + 1;
            line_idx += 1;
        }
    }

    let fit_w: f32 = min(536.0, max(280.0, ui.viewport_w - 40.0));
    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .child(kui::glyph_icon(ui, kui::Glyph.FileText, 16.0, p.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, cb.filename)
                                .text_size(14.0)
                                .text_color(p.ink)
                                .truncate()
                        )
                )
                .child(
                    kui_ui::text_el(ui, cb.language)
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(copy_id)
                        .role(kgpui::Role.Button)
                        .aria_label(copy_lbl)
                        .tab_index(0)
                        .flex_none()
                        .h(28.0)
                        .px_pad(9.0)
                        .rounded(r)
                        .bg(if copied { p.hover } else { p.stage })
                        .border_1()
                        .border_color(if copied { p.success } else { p.line })
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(kui::glyph_icon(
                            ui,
                            if copied { kui::Glyph.Check } else { kui::Glyph.Copy },
                            13.0,
                            if copied { p.success } else { p.secondary }
                        ))
                        .child(
                            kui_ui::text_el(ui, copy_lbl)
                                .text_size(12.0)
                                .text_color(if copied { p.success } else { p.ink })
                                .whitespace_nowrap()
                        )
                )
        )
        .child(src_box);

    if foldable {
        root = root.child(
            kui_ui::div(ui)
                .id_u64(fold_id)
                .role(kgpui::Role.Button)
                .aria_label(fold_lbl)
                .tab_index(0)
                .w_full()
                .h(34.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, fold_lbl)
                        .text_size(12.5)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
                .child(kui::glyph_icon(
                    ui,
                    if cb.open { kui::Glyph.Up } else { kui::Glyph.Down },
                    14.0,
                    p.secondary
                ))
        );
    }

    root
}

var g_cb: CodeBlock = CodeBlock {
    id_str: "demo-code-block",
    filename: "button.rs",
    language: "Rust",
    source: "Button::new(\"review\")\n    .label(\"Review changes\").secondary()",
    max_lines: 0,
    lines: 2,
    open: false,
    fold: 0.0,
    copied_until: 0.0,
    last_time: 0.0,
};
var g_cb_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_cb_init {
        g_cb = new(
            "demo-code-block",
            "button.rs",
            "Rust",
            "Button::new(\"review\")\n    .label(\"Review changes\").secondary()",
            0
        );
        g_cb_init = true;
    }
    render(g_cb, ui)
}
