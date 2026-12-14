// KUI Engine — Fluent Declarative Element Builder (`El` / `div(ui)`)
// backed by official kense-labs/KGPUI (`kgpui::Element`, `kgpui::Tree`, `kgpui::Role`, `kgpui::CursorStyle`).

namespace kui_ui;

import std;
import kgpui;
import .color;
import .geom;
import .motion;
import .style;
import .draw;
import .path;
import .svg;
import .state;
import .text;

// Lightweight handle to a UiNode in the active frame arena (mounted into official `kgpui::Elements`).
struct El {
    idx: i32,
    ui: Ui&,
}

fn div(ui: Ui&) -> El {
    let idx = ui.nodes.len as i32;
    ui.nodes.push(UiNode { .. });
    El { idx: idx, ui: ui }
}

fn text_el(ui: Ui&, content: const u8[:]) -> El {
    let idx = ui.nodes.len as i32;
    let off, len = ui.intern_str(content);
    ui.nodes.push(UiNode {
        payload: NodePayloadKind.Text,
        data_offset: off,
        data_len: len,
        ..
    });
    El { idx: idx, ui: ui }
}

fn svg_el(ui: Ui&, fragment: const u8[:], size_px: f32, viewbox: f32, color: kgpui::Hsla) -> El {
    let idx = ui.nodes.len as i32;
    let off, len = ui.intern_str(fragment);
    var st = default_style();
    st.width = SizeSpec.Px { val: size_px };
    st.height = SizeSpec.Px { val: size_px };
    st.flex_shrink = 0.0;
    ui.nodes.push(UiNode {
        style: st,
        payload: NodePayloadKind.Svg,
        data_offset: off,
        data_len: len,
        svg_viewbox: viewbox,
        svg_color: color,
        has_svg_color: true,
        ..
    });
    El { idx: idx, ui: ui }
}

// A frame-owned RGBA8 image. Display dimensions are independent of the sampling grid.
fn raster_el(ui: Ui&, w: f32, h: f32, cols: i32, rows: i32, pixels: const u8[:]) -> El {
    let el = div(ui).w(w).h(h).flex_none();
    if cols <= 0 || rows <= 0 || pixels.len != (cols as i64)*rows*4 { return el; }
    let off, count = ui.intern_str(pixels);
    let n .= ui.nodes[el.idx];
    n.payload = NodePayloadKind.Raster;
    n.raster_w = cols;
    n.raster_h = rows;
    n.data_offset = off;
    n.data_len = count;
    el
}

// Create a custom vector-drawing element whose DrawList triangles are positioned in local (0,0)-based coordinates.
fn canvas_el(ui: Ui&, w: f32, h: f32, verts: const PathVertex[:]) -> El {
    let idx = ui.nodes.len as i32;
    let start = ui.custom_verts.len as i32;
    for v in verts { ui.custom_verts.push(v); }
    var st = default_style();
    st.width = SizeSpec.Px { val: w };
    st.height = SizeSpec.Px { val: h };
    st.flex_shrink = 0.0;
    ui.nodes.push(UiNode {
        style: st,
        payload: NodePayloadKind.CustomTris,
        tri_start: start,
        tri_count: verts.len as i32,
        ..
    });
    El { idx: idx, ui: ui }
}

// Create a smooth analytical Gaussian elliptical radial glow element (zero banding on Metal & WebKit).
fn radial_glow_el(ui: Ui&, w: f32, h: f32, color: kgpui::Hsla, compact_falloff: bool = false) -> El {
    let idx = ui.nodes.len as i32;
    var st = default_style();
    st.width = SizeSpec.Px { val: w };
    st.height = SizeSpec.Px { val: h };
    st.flex_shrink = 0.0;
    st.smooth_gradient = compact_falloff;
    ui.nodes.push(UiNode {
        style: st,
        payload: NodePayloadKind.RadialGlow,
        svg_color: color,
        has_svg_color: true,
        ..
    });
    El { idx: idx, ui: ui }
}

// --- Identity & Official `kgpui::Role` Accessibility ---

fn id(e: El, name: const u8[:]) -> El {
    e.ui.nodes[e.idx].eid = eid_hash(name);
    e
}

fn id_u64(e: El, h: u64) -> El {
    e.ui.nodes[e.idx].eid = h;
    e
}

fn role(e: El, r: kgpui::Role) -> El {
    e.ui.nodes[e.idx].style.role = r;
    e.ui.nodes[e.idx].style.has_explicit_role = true;
    e
}

fn aria_label(e: El, label: const u8[:]) -> El {
    let off, len = e.ui.intern_str(label);
    e.ui.nodes[e.idx].aria_offset = off;
    e.ui.nodes[e.idx].aria_len = len;
    e
}

fn tab_index(e: El, idx: i32) -> El {
    e.ui.nodes[e.idx].style.tab_index = idx;
    e
}

fn disabled(e: El, d: bool) -> El {
    e.ui.nodes[e.idx].style.disabled = d;
    e
}

fn busy(e: El, b: bool) -> El {
    e.ui.nodes[e.idx].style.busy = b;
    e
}

fn checked(e: El, c: bool) -> El {
    e.ui.nodes[e.idx].style.checked = c;
    e.ui.nodes[e.idx].style.has_checked = true;
    e
}

fn selected(e: El, s: bool) -> El {
    e.ui.nodes[e.idx].style.selected = s;
    e
}

fn expanded(e: El, ex: bool) -> El {
    e.ui.nodes[e.idx].style.expanded = ex;
    e
}

// --- Layout / Flexbox (resolved by official `kgpui::Tree`) ---

fn flex(e: El) -> El { e.ui.nodes[e.idx].style.display = Display.Flex; e }
fn display_block(e: El) -> El { e.ui.nodes[e.idx].style.display = Display.Block; e }
fn hidden(e: El) -> El { e.ui.nodes[e.idx].style.display = Display.None; e }
fn flex_row(e: El) -> El {
    e.ui.nodes[e.idx].style.display = Display.Flex;
    e.ui.nodes[e.idx].style.flex_dir = FlexDir.Row;
    e
}
fn flex_col(e: El) -> El {
    e.ui.nodes[e.idx].style.display = Display.Flex;
    e.ui.nodes[e.idx].style.flex_dir = FlexDir.Column;
    e
}
fn flex_wrap(e: El) -> El { e.ui.nodes[e.idx].style.flex_wrap = true; e }
fn flex_none(e: El) -> El {
    e.ui.nodes[e.idx].style.flex_grow = 0.0;
    e.ui.nodes[e.idx].style.flex_shrink = 0.0;
    e.ui.nodes[e.idx].style.has_explicit_shrink = true;
    e
}
fn flex_1(e: El) -> El {
    e.ui.nodes[e.idx].style.flex_grow = 1.0;
    e.ui.nodes[e.idx].style.flex_shrink = 1.0;
    e.ui.nodes[e.idx].style.has_explicit_shrink = true;
    e.ui.nodes[e.idx].style.flex_basis = SizeSpec.Px { val: 0.0 };
    e
}
fn flex_grow(e: El, v: f32 = 1.0) -> El {
    e.ui.nodes[e.idx].style.flex_grow = v;
    if v > 0.0 {
        e.ui.nodes[e.idx].style.flex_shrink = 1.0;
        e.ui.nodes[e.idx].style.has_explicit_shrink = true;
        e.ui.nodes[e.idx].style.flex_basis = SizeSpec.Px { val: 0.0 };
    }
    e
}
fn flex_shrink(e: El, v: f32 = 1.0) -> El {
    e.ui.nodes[e.idx].style.flex_shrink = v;
    e.ui.nodes[e.idx].style.has_explicit_shrink = true;
    e
}
fn flex_shrink_0(e: El) -> El {
    e.ui.nodes[e.idx].style.flex_shrink = 0.0;
    e.ui.nodes[e.idx].style.has_explicit_shrink = true;
    e
}

fn items_start(e: El) -> El { e.ui.nodes[e.idx].style.align_items = Align.Start; e }
fn items_center(e: El) -> El { e.ui.nodes[e.idx].style.align_items = Align.Center; e }
fn items_end(e: El) -> El { e.ui.nodes[e.idx].style.align_items = Align.End; e }
fn items_stretch(e: El) -> El { e.ui.nodes[e.idx].style.align_items = Align.Stretch; e }

fn justify_start(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.Start; e }
fn justify_center(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.Center; e }
fn justify_end(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.End; e }
fn justify_between(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.Between; e }
fn justify_around(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.Around; e }
fn justify_evenly(e: El) -> El { e.ui.nodes[e.idx].style.justify_content = Justify.Evenly; e }

// --- Positioning ---

fn relative(e: El) -> El { e.ui.nodes[e.idx].style.position = Position.Relative; e }
fn absolute(e: El) -> El { e.ui.nodes[e.idx].style.position = Position.Absolute; e }
fn overlay(e: El) -> El { e.ui.nodes[e.idx].style.overlay_layer = true; e }
fn z_index(e: El, z: i32) -> El { e.ui.nodes[e.idx].style.z_index = z; e }

fn top(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.inset_top = v; e.ui.nodes[e.idx].style.has_top = true; e }
fn right(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.inset_right = v; e.ui.nodes[e.idx].style.has_right = true; e }
fn bottom(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.inset_bottom = v; e.ui.nodes[e.idx].style.has_bottom = true; e }
fn left(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.inset_left = v; e.ui.nodes[e.idx].style.has_left = true; e }
fn inset_0(e: El) -> El { e.top(0.0).right(0.0).bottom(0.0).left(0.0) }

// --- Sizing ---

fn w(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.width = SizeSpec.Px { val: v }; e }
fn h(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.height = SizeSpec.Px { val: v }; e }
fn size(e: El, v: f32) -> El { e.w(v).h(v) }
fn w_full(e: El) -> El { e.ui.nodes[e.idx].style.width = SizeSpec.Percent { frac: 1.0 }; e }
fn h_full(e: El) -> El { e.ui.nodes[e.idx].style.height = SizeSpec.Percent { frac: 1.0 }; e }
fn w_pct(e: El, frac: f32) -> El { e.ui.nodes[e.idx].style.width = SizeSpec.Percent { frac: frac }; e }
fn h_pct(e: El, frac: f32) -> El { e.ui.nodes[e.idx].style.height = SizeSpec.Percent { frac: frac }; e }
fn size_full(e: El) -> El { e.w_full().h_full() }
fn min_w(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.min_width = v; e.ui.nodes[e.idx].style.has_min_w = true; e }
fn min_h(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.min_height = v; e.ui.nodes[e.idx].style.has_min_h = true; e }
fn min_w_0(e: El) -> El { e.min_w(0.0) }
fn min_h_0(e: El) -> El { e.min_h(0.0) }
fn max_w(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.max_width = v; e }
fn max_h(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.max_height = v; e }

// --- Spacing (Padding, Margin, Gap) ---

fn p(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.padding = edges_all(v); e }
fn px_pad(e: El, v: f32) -> El {
    e.ui.nodes[e.idx].style.padding.left = v;
    e.ui.nodes[e.idx].style.padding.right = v;
    e
}
fn py_pad(e: El, v: f32) -> El {
    e.ui.nodes[e.idx].style.padding.top = v;
    e.ui.nodes[e.idx].style.padding.bottom = v;
    e
}
fn pt(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.padding.top = v; e }
fn pr(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.padding.right = v; e }
fn pb(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.padding.bottom = v; e }
fn pl(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.padding.left = v; e }
fn p_1(e: El) -> El { e.p(4.0) }
fn p_2(e: El) -> El { e.p(8.0) }
fn p_3(e: El) -> El { e.p(12.0) }
fn p_4(e: El) -> El { e.p(16.0) }
fn p_6(e: El) -> El { e.p(24.0) }
fn p_8(e: El) -> El { e.p(32.0) }

fn m(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.margin = edges_all(v); e }
fn mt(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.margin.top = v; e }
fn mr(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.margin.right = v; e }
fn mb(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.margin.bottom = v; e }
fn ml(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.margin.left = v; e }

fn gap(e: El, v: f32) -> El {
    e.ui.nodes[e.idx].style.gap_x = v;
    e.ui.nodes[e.idx].style.gap_y = v;
    e
}
fn gap_x(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.gap_x = v; e }
fn gap_y(e: El, v: f32) -> El { e.ui.nodes[e.idx].style.gap_y = v; e }
fn gap_1(e: El) -> El { e.gap(4.0) }
fn gap_2(e: El) -> El { e.gap(8.0) }
fn gap_3(e: El) -> El { e.gap(12.0) }
fn gap_4(e: El) -> El { e.gap(16.0) }
fn gap_6(e: El) -> El { e.gap(24.0) }

// --- Overflow ---

fn overflow_hidden(e: El) -> El {
    e.ui.nodes[e.idx].style.overflow_x = Overflow.Hidden;
    e.ui.nodes[e.idx].style.overflow_y = Overflow.Hidden;
    e
}
fn overflow_y_scroll(e: El) -> El {
    e.ui.nodes[e.idx].style.overflow_y = Overflow.Scroll;
    e
}
fn overflow_x_scroll(e: El) -> El {
    e.ui.nodes[e.idx].style.overflow_x = Overflow.Scroll;
    e
}

// --- Visual Chrome (Background, Border, Radius, Shadow, Opacity) ---

fn bg(e: El, c: kgpui::Hsla) -> El { e.ui.nodes[e.idx].style.bg = c; e }
fn hover_bg(e: El, c: kgpui::Hsla) -> El {
    e.ui.nodes[e.idx].hover_bg = c;
    e.ui.nodes[e.idx].has_hover_bg = true;
    e
}
fn active_bg(e: El, c: kgpui::Hsla) -> El {
    e.ui.nodes[e.idx].active_bg = c;
    e.ui.nodes[e.idx].has_active_bg = true;
    e
}
fn bg_gradient(e: El, start: kgpui::Hsla, end: kgpui::Hsla, angle_rad: f32 = 0.0, smooth: bool = false) -> El {
    e.ui.nodes[e.idx].style.bg = start;
    e.ui.nodes[e.idx].style.bg_gradient_end = end;
    e.ui.nodes[e.idx].style.bg_gradient_angle = angle_rad;
    e.ui.nodes[e.idx].style.has_gradient = true;
    e.ui.nodes[e.idx].style.smooth_gradient = smooth;
    e
}

fn border(e: El, w: f32) -> El { e.ui.nodes[e.idx].style.border_widths = edges_all(w); e }
fn border_1(e: El) -> El { e.border(1.0) }
fn border_2(e: El) -> El { e.border(2.0) }
fn border_t_1(e: El) -> El { e.ui.nodes[e.idx].style.border_widths.top = 1.0; e }
fn border_b_1(e: El) -> El { e.ui.nodes[e.idx].style.border_widths.bottom = 1.0; e }
fn border_l_1(e: El) -> El { e.ui.nodes[e.idx].style.border_widths.left = 1.0; e }
fn border_r_1(e: El) -> El { e.ui.nodes[e.idx].style.border_widths.right = 1.0; e }
fn border_color(e: El, c: kgpui::Hsla) -> El { e.ui.nodes[e.idx].style.border_color = c; e }

fn rounded(e: El, r: f32) -> El { e.ui.nodes[e.idx].style.corners = corners_all(r); e }
fn rounded_full(e: El) -> El { e.rounded(9999.0) }
fn rounded_tl(e: El, r: f32) -> El { e.ui.nodes[e.idx].style.corners.top_left = r; e }
fn rounded_tr(e: El, r: f32) -> El { e.ui.nodes[e.idx].style.corners.top_right = r; e }
fn rounded_br(e: El, r: f32) -> El { e.ui.nodes[e.idx].style.corners.bottom_right = r; e }
fn rounded_bl(e: El, r: f32) -> El { e.ui.nodes[e.idx].style.corners.bottom_left = r; e }

fn shadow(e: El, s: kgpui::BoxShadow) -> El {
    e.ui.nodes[e.idx].style.shadow = s;
    e.ui.nodes[e.idx].style.has_shadow = true;
    e
}
fn shadow_sm(e: El) -> El { e.shadow(shadow_sm_token(e.ui.dark_mode)) }
fn shadow_md(e: El) -> El { e.shadow(shadow_md_token(e.ui.dark_mode)) }
fn shadow_lg(e: El) -> El { e.shadow(shadow_lg_token(e.ui.dark_mode)) }

fn opacity(e: El, a: f32) -> El { e.ui.nodes[e.idx].style.opacity = clamp01(a); e }
fn focus_ring(e: El, c: kgpui::Hsla) -> El {
    e.ui.nodes[e.idx].style.focus_ring_color = c;
    e.ui.nodes[e.idx].style.has_focus_ring = true;
    e
}

// --- Typography ---

fn text_color(e: El, c: kgpui::Hsla) -> El {
    e.ui.nodes[e.idx].style.text_color = c;
    e.ui.nodes[e.idx].style.has_text_color = true;
    e
}
fn text_size(e: El, sz: f32) -> El {
    e.ui.nodes[e.idx].style.text_size = sz;
    e.ui.nodes[e.idx].style.has_text_size = true;
    if !e.ui.nodes[e.idx].style.has_line_height {
        e.ui.nodes[e.idx].style.line_height = sz * 1.4;
    }
    e
}
fn line_height(e: El, lh: f32) -> El {
    e.ui.nodes[e.idx].style.line_height = lh;
    e.ui.nodes[e.idx].style.has_line_height = true;
    e
}
fn font_weight(e: El, w: FontWeight) -> El {
    e.ui.nodes[e.idx].style.font_weight = w;
    e.ui.nodes[e.idx].style.has_font_weight = true;
    e
}
fn font_medium(e: El) -> El { e.font_weight(FontWeight.Medium) }
fn font_semibold(e: El) -> El { e.font_weight(FontWeight.SemiBold) }
fn font_bold(e: El) -> El { e.font_weight(FontWeight.Bold) }
fn font_mono(e: El) -> El {
    e.ui.nodes[e.idx].style.font_family = FontFamily.Mono;
    e.ui.nodes[e.idx].style.has_font_family = true;
    e
}
fn text_center(e: El) -> El { e.ui.nodes[e.idx].style.text_align = TextAlign.Center; e }
fn text_right(e: El) -> El { e.ui.nodes[e.idx].style.text_align = TextAlign.Right; e }
fn whitespace_nowrap(e: El) -> El { e.ui.nodes[e.idx].style.whitespace_nowrap = true; e }
fn truncate(e: El) -> El { e.ui.nodes[e.idx].style.truncate = true; e.overflow_hidden() }

// --- Official `kgpui::CursorStyle` ---

fn cursor(e: El, c: kgpui::CursorStyle) -> El { e.ui.nodes[e.idx].style.cursor = c; e }
fn cursor_pointer(e: El) -> El { e.cursor(kgpui::CursorStyle.PointingHand) }
fn cursor_text(e: El) -> El { e.cursor(kgpui::CursorStyle.IBeam) }
fn cursor_not_allowed(e: El) -> El { e.cursor(kgpui::CursorStyle.OperationNotAllowed) }
fn cursor_ew_resize(e: El) -> El { e.cursor(kgpui::CursorStyle.ResizeLeftRight) }
fn cursor_grab(e: El) -> El { e.cursor(kgpui::CursorStyle.OpenHand) }

// --- Tree Composition ---

fn child(parent: El, c: El) -> El {
    if c.idx < 0 || c.idx == parent.idx { return parent; }
    parent.ui.nodes[c.idx].parent = parent.idx;
    parent.ui.nodes[c.idx].next_sibling = -1;
    let last = parent.ui.nodes[parent.idx].last_child;
    parent.ui.nodes[c.idx].prev_sibling = last;
    if last < 0 {
        parent.ui.nodes[parent.idx].first_child = c.idx;
        parent.ui.nodes[parent.idx].last_child = c.idx;
    } else {
        parent.ui.nodes[last].next_sibling = c.idx;
        parent.ui.nodes[parent.idx].last_child = c.idx;
    }
    parent.ui.nodes[parent.idx].child_count += 1;
    parent
}

fn text(parent: El, content: const u8[:]) -> El {
    let t = text_el(parent.ui, content);
    parent.child(t)
}

fn when<F>(e: El, cond: bool) -> El {
    if cond { return F(e); }
    e
}

// Use the same grapheme metrics and Unicode break opportunities for layout
// and paint when the host already knows the paragraph's available width.
fn paragraph_el(ui: Ui&, text: const u8[:], width: f32, size: f32, leading: f32, color: kgpui::Hsla, weight: FontWeight = FontWeight.Regular, family: FontFamily = FontFamily.Sans) -> El {
    var editor = kgpui::Editor { .. };
    var rows: kgpui::TextLine[>..<] = [];
    var edges: f32[>..<] = [];
    if editor.load_text(text) {
        for i in 1..editor.boundaries.len {
            let cluster = text[editor.boundaries[i-1]..editor.boundaries[i]];
            edges.push(0.0);
            edges.push(measure_text_width(cluster,size,family,weight));
        }
        if editor.plan_rows(edges,max(1.0,width),rows) {
            var paragraph = div(ui).flex_col().w(width).flex_none();
            for row in rows {
                let start = editor.boundaries[row.start];
                var end = editor.boundaries[row.end];
                while end > start && text[end-1] == ' ' { end -= 1; }
                var line = text_el(ui,text[start..end]).w_full().h(leading).flex_none()
                    .text_size(size).font_weight(weight).line_height(leading).text_color(color).whitespace_nowrap();
                if family == FontFamily.Mono { line = line.font_mono(); }
                paragraph = paragraph.child(line);
            }
            return paragraph;
        }
    }
    text_el(ui,text).w(width).text_size(size).font_weight(weight).line_height(leading).text_color(color)
}
