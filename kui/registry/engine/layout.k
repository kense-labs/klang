// KUI Engine — Official kense-labs/KGPUI (`kgpui`) Layout, Hit-Testing, Focus/Tab,
// Scroll, Accessibility Semantics, and Scene/DrawList Pipeline.
// Replaces custom layout/hit-testing completely with official `kgpui::Elements`,
// `kgpui::Tree`, `kgpui::State`, `kgpui::Semantics`, `kgpui::Scene`, and `kgpui::dispatch`.

namespace kui_ui;

import std;
import math;
import dictionary;
import kgpui;
import .color;
import .geom;
import .style;
import .draw;
import .path;
import .svg;
import .text;
import .state;

fn safe_dim(v: f32) -> f32 {
    if !is_finite(v) || v < 0.0 { return 0.0; }
    if v > 999999.0 { return 999999.0; }
    v
}

fn safe_margin(v: f32) -> f32 {
    if !is_finite(v) { return 0.0; }
    if v < -999999.0 { return -999999.0; }
    if v > 999999.0 { return 999999.0; }
    v
}

// Inherit text color, size, weight, family, and nowrap/truncate from parent when not explicitly overridden.
recursive fn inherit_styles(
    ui: Ui&,
    idx: i32,
    p_color: kgpui::Hsla,
    p_size: f32,
    p_lh: f32,
    p_weight: FontWeight,
    p_family: FontFamily,
    p_nowrap: bool,
    p_truncate: bool,
) {
    if !ui.nodes[idx].style.has_text_color { ui.nodes[idx].style.text_color = p_color; }
    if !ui.nodes[idx].style.has_text_size { ui.nodes[idx].style.text_size = p_size; }
    if !ui.nodes[idx].style.has_line_height {
        if ui.nodes[idx].style.has_text_size {
            ui.nodes[idx].style.line_height = ui.nodes[idx].style.text_size * 1.4;
        } else {
            ui.nodes[idx].style.line_height = p_lh;
        }
    }
    if !ui.nodes[idx].style.has_font_weight { ui.nodes[idx].style.font_weight = p_weight; }
    if !ui.nodes[idx].style.has_font_family { ui.nodes[idx].style.font_family = p_family; }
    if p_nowrap { ui.nodes[idx].style.whitespace_nowrap = true; }
    if p_truncate {
        ui.nodes[idx].style.truncate = true;
        ui.nodes[idx].style.whitespace_nowrap = true;
    }

    let c = ui.nodes[idx].style.text_color;
    let sz = ui.nodes[idx].style.text_size;
    let lh = ui.nodes[idx].style.line_height;
    let wt = ui.nodes[idx].style.font_weight;
    let fm = ui.nodes[idx].style.font_family;
    let nw = ui.nodes[idx].style.whitespace_nowrap;
    let tr = ui.nodes[idx].style.truncate;

    var child = ui.nodes[idx].first_child;
    while child >= 0 {
        let next = ui.nodes[child].next_sibling;
        inherit_styles(ui, child, c, sz, lh, wt, fm, nw, tr);
        child = next;
    }
}

// Keep unnamed scroll panes stable when unrelated siblings allocate new nodes.
// Scope the path to the nearest explicit ID without changing hit/focus targets.
fn scroll_state_key(ui: const Ui&, idx: i64) -> u64 {
    if ui.nodes[idx].eid != 0 { return ui.nodes[idx].eid; }
    var key = eid_hash("kui:scroll");
    var n = idx;
    while n >= 0 {
        if ui.nodes[n].eid != 0 { return eid_index(key, ui.nodes[n].eid as i64); }
        var rank: i64 = 0;
        var sibling = ui.nodes[n].prev_sibling;
        while sibling >= 0 {
            rank += 1;
            sibling = ui.nodes[sibling].prev_sibling;
        }
        key = eid_index(key, rank);
        n = ui.nodes[n].parent;
    }
    key
}

// Allocate a unique official `kgpui::Element.id` (in 1..2^53-1) for a KUI node.
fn assign_kg_id(ui: Ui&, idx: i32) -> i64 {
    let eid = ui.nodes[idx].eid;
    if eid != 0 {
        let cand = eid as i64;
        if cand > 0 && cand <= 9007199254740991 && ui.kg_id_to_node.get(cand) == null {
            let _ = ui.kg_id_to_node.insert(cand, idx);
            ui.nodes[idx].kg_id = cand;
            return cand;
        }
    }
    let auto_id: i64 = 0x001F000000000000 + (idx as i64) + 1;
    let _ = ui.kg_id_to_node.insert(auto_id, idx);
    ui.nodes[idx].kg_id = auto_id;
    auto_id
}

// Translate one KUI UiNode into a genuine official `kgpui::Element`.
fn build_kgpui_element(
    ui: const Ui&,
    idx: i32,
    parent_is_flex: bool,
    parent_is_col: bool,
    parent_has_definite_main: bool,
    kid: i64,
) -> kgpui::Element {
    let node = ui.nodes[idx];
    let st = node.style;
    var e = kgpui::div(kid);

    if st.display == Display.None {
        e.hidden = true;
    }

    // Container flow direction & wrap
    match st.display {
        Flex => {
            match st.flex_dir {
                Row => { e = e.flex_row(); },
                RowReverse => { e = e.flex_row_reverse(); },
                Column => { e = e.flex_col(); },
                ColumnReverse => { e = e.flex_col_reverse(); },
            }
            if st.flex_wrap {
                e = e.flex_wrap().content_start();
            }
        },
        _ => {
            e = e.flex_col();
        },
    }

    // Flex item grow/shrink/basis (CSS Flexbox §9.2.3.B & min-height: auto semantics)
    if parent_is_flex {
        var shrink_v = safe_dim(st.flex_shrink);
        if parent_is_col {
            // Preserve CSS `min-height: auto`: don't crush cards/rows vertically unless explicitly shrinkable or scrollable.
            let allow_v_shrink = st.flex_grow > 0.0 || st.has_min_h || st.has_explicit_shrink || st.overflow_y == Overflow.Scroll;
            if !allow_v_shrink { shrink_v = 0.0; }
        } else {
            // In a row, nowrap non-truncating text keeps natural width unless explicitly shrinkable.
            if node.payload == NodePayloadKind.Text && st.whitespace_nowrap && !st.truncate && !st.has_min_w && !st.has_explicit_shrink {
                shrink_v = 0.0;
            }
        }
        e = e.flex_grow(safe_dim(st.flex_grow)).flex_shrink(shrink_v);
        match st.flex_basis {
            Px p => {
                // CSS Flexbox §9.2.3.B: zero flex-basis (from flex_1) only collapses to 0 inside definite containers.
                if p.val > 0.0 || parent_has_definite_main {
                    e = e.flex_basis(kgpui::px(safe_dim(p.val)));
                }
            },
            Percent pc => {
                if pc.frac > 0.0 || parent_has_definite_main {
                    e = e.flex_basis(kgpui::percent(safe_dim(pc.frac)));
                }
            },
            Auto => {},
        }
    } else {
        e = e.flex_grow(0.0).flex_shrink(0.0);
    }

    // Cross & main alignment
    match st.align_items {
        Start => { e = e.items_start(); },
        Center => { e = e.items_center(); },
        End => { e = e.items_end(); },
        Stretch => { e = e.items_stretch(); },
        Baseline => { e = e.items_baseline(); },
    }
    if st.has_align_self {
        match st.align_self {
            Start => { e = e.self_start(); },
            Center => { e = e.self_center(); },
            End => { e = e.self_end(); },
            Stretch => { e = e.self_stretch(); },
            Baseline => { e = e.self_baseline(); },
        }
    }
    match st.justify_content {
        Start => { e = e.justify_start(); },
        Center => { e = e.justify_center(); },
        End => { e = e.justify_end(); },
        Between => { e = e.justify_between(); },
        Around => { e = e.justify_around(); },
        Evenly => { e = e.justify_evenly(); },
    }

    // Positioning
    if st.position == Position.Absolute { e = e.absolute(); }
    // Relative offsets move the painted box and its hit target together, without
    // changing the space reserved by flex layout.
    if st.has_top { e = e.top(safe_margin(st.inset_top)); }
    if st.has_right { e = e.right(safe_margin(st.inset_right)); }
    if st.has_bottom { e = e.bottom(safe_margin(st.inset_bottom)); }
    if st.has_left { e = e.left(safe_margin(st.inset_left)); }

    // Sizing & min/max constraints
    match st.width {
        Px p => { e = e.w(safe_dim(p.val)); },
        Percent pc => { e = e.w(kgpui::percent(safe_dim(pc.frac))); },
        Auto => {},
    }
    match st.height {
        Px p => { e = e.h(safe_dim(p.val)); },
        Percent pc => { e = e.h(kgpui::percent(safe_dim(pc.frac))); },
        Auto => {},
    }
    let mn_w = safe_dim(st.min_width);
    let mn_h = safe_dim(st.min_height);
    if mn_w > 0.0 { e = e.min_w(mn_w); }
    if mn_h > 0.0 { e = e.min_h(mn_h); }
    if st.max_width < 999999.0 {
        e = e.max_w(max(mn_w, safe_dim(st.max_width)));
    }
    if st.max_height < 999999.0 {
        e = e.max_h(max(mn_h, safe_dim(st.max_height)));
    }

    // Padding (exact symmetric inset + clamped bias so abs(bias) <= inset holds unconditionally)
    let pl = safe_dim(st.padding.left);
    let pr = safe_dim(st.padding.right);
    let pt = safe_dim(st.padding.top);
    let pb = safe_dim(st.padding.bottom);
    e.style.inset_x = (pl + pr) * 0.5;
    e.style.bias_x = clampf((pl - pr) * 0.5, -e.style.inset_x, e.style.inset_x);
    e.style.inset_y = (pt + pb) * 0.5;
    e.style.bias_y = clampf((pt - pb) * 0.5, -e.style.inset_y, e.style.inset_y);

    // Margins
    e = e.mt(safe_margin(st.margin.top))
         .mr(safe_margin(st.margin.right))
         .mb(safe_margin(st.margin.bottom))
         .ml(safe_margin(st.margin.left));

    // Gap
    let gx = safe_dim(st.gap_x);
    let gy = safe_dim(st.gap_y);
    if gx == gy {
        e = e.gap(gx);
    } else {
        e = e.gap_x(gx).gap_y(gy);
    }

    // Overflow & Scroll (plus safe centering on full-height vertical flex containers so overflowing headers never shift off-screen)
    let has_scroll = st.overflow_x == Overflow.Scroll || st.overflow_y == Overflow.Scroll;
    let has_clip = st.overflow_x == Overflow.Hidden || st.overflow_y == Overflow.Hidden;
    let is_col_flow = match st.display {
        Flex => match st.flex_dir { Column => true, ColumnReverse => true, _ => false },
        _ => true,
    };
    let is_full_h = match st.height { Percent pc => pc.frac >= 0.99, _ => false };
    let safe_center_page = is_col_flow && st.justify_content == Justify.Center && is_full_h;
    if has_scroll || (has_clip && safe_center_page) {
        e = e.overflow_hidden().track_scroll();
    } else if has_clip {
        e = e.overflow_hidden();
    } else if safe_center_page {
        e = e.track_scroll();
    }

    // Decoration (fill / linear gradient, borders, corners, shadows, opacity, focus ring)
    if st.has_gradient {
        let deg = st.bg_gradient_angle * 57.2957795 + 90.0;
        e = e.bg(kgpui::linear_gradient(deg, st.bg.to_rgb(), st.bg_gradient_end.to_rgb()));
    } else if !st.bg.is_transparent() {
        e = e.bg(st.bg);
    }
    if node.eid != 0 && node.has_hover_bg { e = e.hover(node.hover_bg.to_rgb()); }
    if node.eid != 0 && node.has_active_bg { e = e.pressed(node.active_bg.to_rgb()); }

    let bw = kgpui::BorderWidths {
        top: safe_dim(st.border_widths.top),
        right: safe_dim(st.border_widths.right),
        bottom: safe_dim(st.border_widths.bottom),
        left: safe_dim(st.border_widths.left),
    };
    if bw.top > 0.0 || bw.right > 0.0 || bw.bottom > 0.0 || bw.left > 0.0 {
        e = e.border_widths(bw).border_color(st.border_color);
    }

    e.corners = kgpui::CornerRadii {
        top_left: safe_dim(st.corners.top_left),
        top_right: safe_dim(st.corners.top_right),
        bottom_right: safe_dim(st.corners.bottom_right),
        bottom_left: safe_dim(st.corners.bottom_left),
    };

    if st.has_shadow && st.shadow.valid_shadow() {
        e = e.shadow(st.shadow);
    }

    e = e.opacity(clamp01(st.opacity));

    if st.has_focus_ring && !st.focus_ring_color.is_transparent() {
        e = e.focus_ring(st.focus_ring_color.to_rgb().ink, 2.0);
    }

    // Typography & Leaf Content
    let wt: i64 = match st.font_weight { Regular => 400, Medium => 500, SemiBold => 600, Bold => 700 };
    e = e.text_size(clampf(st.text_size, 1.0, 512.0))
         .line_height(clampf(st.line_height, 1.0, 10000.0))
         .font_weight(wt)
         .text_color(st.text_color);
    match st.text_align {
        Left => { e = e.text_left(); },
        Center => { e = e.text_center(); },
        Right => { e = e.text_right(); },
    }

    match node.payload {
        Text => {
            if st.truncate {
                e = e.truncate();
            } else if st.whitespace_nowrap {
                e = e.whitespace_nowrap();
            } else {
                e = e.whitespace_normal();
            }
            if node.data_len <= 0 {
                e.content = kgpui::Size { width: 0.0, height: clampf(st.line_height, 1.0, 10000.0) };
            }
        },
        Svg => {
            let vb = safe_dim(node.svg_viewbox);
            e.content = kgpui::Size { width: vb, height: vb };
        },
        _ => {},
    }

    // Official `kgpui::Role` accessibility & pointer/focus/tab tracking
    if st.has_explicit_role { e = e.role(st.role); }
    if st.has_checked { e = e.aria_toggled(st.checked); }
    if st.selected { e = e.aria_selected(true); }
    if st.expanded { e = e.aria_expanded(true); }
    e.disabled = st.disabled;
    e.busy = st.busy;
    e.cursor = st.cursor;

    if st.tab_index >= 0 && !st.disabled {
        e = e.tab_index(st.tab_index);
    } else if node.eid != 0 && !st.disabled {
        e = e.track_focus().tab_stop(false);
    } else if node.eid != 0 {
        e = e.track_pointer();
    }

    e
}

fn has_definite_size(spec: SizeSpec, parent_def: bool) -> bool {
    match spec {
        Px _ => true,
        Percent _ => parent_def,
        Auto => false,
    }
}

// Recursively emit KUI nodes into an official `kgpui::Elements` draft.
recursive fn emit_draft_node(
    ui: Ui&,
    draft: kgpui::Elements&,
    idx: i32,
    parent_tree_idx: i64,
    parent_is_flex: bool,
    parent_is_col: bool,
    parent_def_w: bool,
    parent_def_h: bool,
    parent_stretch_cross: bool,
) {
    let kid = assign_kg_id(ui, idx);
    let parent_def_main = if parent_is_col { parent_def_h } else { parent_def_w };
    let elem = build_kgpui_element(ui, idx, parent_is_flex, parent_is_col, parent_def_main, kid);
    let is_text = ui.nodes[idx].payload == NodePayloadKind.Text;
    let raw_txt: const u8[:] = if is_text { ui.node_str(ui.nodes[idx].data_offset, ui.nodes[idx].data_len) } else { "" };
    let txt: const u8[:] = if raw_txt.len > 0 && kgpui::valid_utf8(raw_txt) { raw_txt } else { "" };
    let raw_aria: const u8[:] = if ui.nodes[idx].aria_len > 0 { ui.node_str(ui.nodes[idx].aria_offset, ui.nodes[idx].aria_len) } else { "" };
    let aria: const u8[:] = if raw_aria.len > 0 && kgpui::valid_utf8(raw_aria) { raw_aria } else { "" };

    let tree_idx = draft.child(parent_tree_idx, elem, txt, aria);
    ui.nodes[idx].tree_idx = tree_idx;
    if tree_idx < 0 { return; }

    // Official `kgpui::Tree` forbids children on wrapped paragraph leaves; KUI Text nodes are leaves.
    if is_text { return; }

    let st = ui.nodes[idx].style;
    let self_is_flex = st.display == Display.Flex;
    let self_is_col = match st.display {
        Flex => match st.flex_dir { Column => true, ColumnReverse => true, _ => false },
        _ => true,
    };
    let is_root = parent_tree_idx < 0;
    let stretched_self = if st.has_align_self { st.align_self == Align.Stretch } else { parent_stretch_cross };
    let def_w = is_root
        || has_definite_size(st.width, parent_def_w)
        || (parent_is_flex && !parent_is_col && st.flex_grow > 0.0 && parent_def_w)
        || (parent_is_col && parent_def_w && stretched_self);
    let def_h = is_root
        || has_definite_size(st.height, parent_def_h)
        || (parent_is_flex && parent_is_col && st.flex_grow > 0.0 && parent_def_h);
    let self_stretch = st.align_items == Align.Stretch;

    var c = ui.nodes[idx].first_child;
    while c >= 0 {
        let next = ui.nodes[c].next_sibling;
        emit_draft_node(ui, draft, c, tree_idx, self_is_flex, self_is_col, def_w, def_h, self_stretch);
        c = next;
    }
}

// Lift overlay target bounds in `kg_tree.targets` so floating menus/popovers receive hits above base content.
fn promote_overlay_targets(ui: Ui&, viewport: kgpui::Rect) {
    var has_overlay = false;
    for node in ui.nodes {
        if node.style.overlay_layer { has_overlay = true; break; }
    }
    if !has_overlay { return; }

    var normal: kgpui::Target[>..<] = [];
    var overlays: kgpui::Target[>..<] = [];
    // The nearest overlay's preorder index is its deferred paint order.
    // Keep a dialog's normal children behind its own popover, including
    // controls after the trigger in the tree.
    var layers: i64[>..] = [];
    for t in kg_tree.targets {
        let found = ui.kg_id_to_node.get(t.id);
        var layer: i64 = -1;
        var ni: i32 = -1;
        if found != null {
            ni = found;
            var cur = ni;
            while cur >= 0 {
                if ui.nodes[cur].style.overlay_layer { layer = ui.nodes[cur].tree_idx; break; }
                cur = ui.nodes[cur].parent;
            }
        }
        if layer >= 0 && ni >= 0 && ui.nodes[ni].tree_idx >= 0 {
            var ov_t = t;
            ov_t.bounds = kgpui::intersection(kg_tree.nodes[ui.nodes[ni].tree_idx].bounds, viewport);
            var pos = layers.len;
            overlays.push(ov_t);
            layers.push(layer);
            while pos > 0 && layers[pos-1] > layer {
                overlays[pos] = overlays[pos-1];
                layers[pos] = layers[pos-1];
                pos -= 1;
            }
            overlays[pos] = ov_t;
            layers[pos] = layer;
        } else {
            normal.push(t);
        }
    }
    kg_tree.targets.clear();
    for t in normal { kg_tree.targets.push(t); }
    for t in overlays { kg_tree.targets.push(t); }
    // Promotion changes hit-test indices. Keep node links and explicit tab
    // ranks attached to the same element after reordering.
    for i in 0..kg_tree.targets.len {
        let target = kg_tree.targets[i];
        let found = ui.kg_id_to_node.get(target.id);
        if found != null {
            let ti = ui.nodes[found].tree_idx;
            if ti >= 0 { kg_tree.nodes[ti].target = i; }
        }
        if target.tab_rank >= 0 && target.tab_rank < kg_tree.tab_order.len {
            kg_tree.tab_order[target.tab_rank] = i;
        }
    }
}

// Mount the KUI node arena into official `kgpui::Elements` + `kgpui::Tree` and solve layout!
fn mount_into_kgpui(ui: Ui&, root_idx: i32) -> bool {
    if ui.kg_session_id == 0 {
        ui.kg_session_id = kg_next_session_id;
        kg_next_session_id += 1;
    }
    ui.kg_id_to_node.clear();
    let viewport = kgpui::Rect { x: 0.0, y: 0.0, w: max(1.0, ui.viewport_w), h: max(1.0, ui.viewport_h) };

    // Keep official `kg_state.focus` synchronized with any programmatic `ui.set_focus(...)`
    if ui.focused_eid != 0 {
        ui.kg_state.focus = ui.focused_eid as i64;
        ui.kg_state.keyboard = ui.focus_visible;
    }

    let ok = kg_elements.render_elements(kg_tree, ui.kg_state, viewport) { draft =>
        emit_draft_node(ui, draft, root_idx, -1, false, true, true, true, true);
        let measured = draft.measure_runs() { chunk, elem, widths =>
            let found = ui.kg_id_to_node.get(elem.id);
            var fam = FontFamily.Sans;
            var wt = FontWeight.Regular;
            var sz = if elem.font_size > 0.0 { elem.font_size } else { 14.0 };
            var lh = if elem.leading > 0.0 { elem.leading } else { sz * 1.4 };
            if found != null {
                let st = ui.nodes[found].style;
                fam = st.font_family;
                wt = st.font_weight;
                sz = st.text_size;
                lh = if st.line_height > 0.0 { st.line_height } else { sz * 1.4 };
            }
            let wrap = match elem.space { Normal => true, _ => false };
            var sum_w: f32 = 0.0;
            if wrap {
                var at: i64 = 0;
                while at < chunk.len {
                    let end = kgpui::next_grapheme(chunk, at);
                    let gw = measure_text_width(chunk[at..end], sz, fam, wt);
                    widths.push(gw);
                    sum_w += gw;
                    at = end;
                }
            } else {
                sum_w = measure_text_width(chunk, sz, fam, wt);
            }
            let out_w: f32 = if wrap && sum_w > 0.0 { sum_w + 0.002 } else { sum_w };
            kgpui::Size { width: out_w, height: lh }
        };
    };

    ui.kg_mounted = ok;
    if !ok { return false; }
    kg_active_owner = ui.kg_session_id;

    // Apply persisted scroll offsets into official `kgpui::Tree` via `kgpui::ScrollHandle`
    var any_scroll = false;
    for idx in 0..ui.nodes.len {
        let node = ui.nodes[idx];
        let ti = node.tree_idx;
        let is_scroll = node.style.overflow_x == Overflow.Scroll
            || node.style.overflow_y == Overflow.Scroll
            || (ti >= 0 && ti < kg_tree.nodes.len && kg_tree.nodes[ti].style.scroll);
        if is_scroll && node.kg_id > 0 {
            let rst .= ui.state_of(scroll_state_key(ui, idx));
            // The shared tree can retain an offset from another preview with
            // the same element ID. Zero is also a deliberate scroll position.
            let retained = ti >= 0 && ti < kg_tree.nodes.len && kg_tree.nodes[ti].offset != 0.0;
            if retained || rst.scroll_x != 0.0 || rst.scroll_y != 0.0 {
                let h = kgpui::scroll_handle(node.kg_id);
                let _ = h.set_offset(kg_tree, kgpui::Point { x: -rst.scroll_x, y: -rst.scroll_y });
                any_scroll = true;
            }
        }
    }
    if any_scroll {
        let _ = kg_tree.flush_scroll();
    }

    // Mirror official `kgpui::Tree` layout geometry & tab order back into KUI nodes and RetainedState
    for idx in 0..ui.nodes.len {
        let ti = ui.nodes[idx].tree_idx;
        if ti >= 0 && ti < kg_tree.nodes.len {
            let kn = kg_tree.nodes[ti];
            let rect = from_rect(kn.bounds);
            ui.nodes[idx].layout_bounds = rect;
            ui.nodes[idx].content_size = kn.intrinsic;
            let eid = ui.nodes[idx].eid;
            if eid != 0 {
                let rst .= ui.state_of(eid);
                rst.bounds = rect;
                ui.nodes[idx].scroll_offset = kgpui::Point { x: rst.scroll_x, y: rst.scroll_y };
            }
        }
    }

    promote_overlay_targets(ui, viewport);

    ui.tab_stops.resize(0);
    // KGPUI only builds a permutation for custom tab indices or groups.
    // Otherwise traversal follows the targets directly (adjacent_tab).
    if kg_tree.tab_order.len == 0 {
        for t in kg_tree.targets {
            if t.is_tab_stop() && t.id > 0 { ui.tab_stops.push(t.id as u64); }
        }
    } else {
        for t_idx in kg_tree.tab_order {
            let t = kg_tree.targets[t_idx];
            if t.is_tab_stop() && t.id > 0 { ui.tab_stops.push(t.id as u64); }
        }
    }

    // Build official W3C ARIA / macOS Accessibility semantics snapshot
    let _ = kg_elements.describe_elements(kg_tree, ui.kg_state, kg_semantics);
    true
}

// Resolve an official `kgpui` target ID back to the node's KUI `eid` (bubbling up through anonymous children cleanly).
fn resolve_kg_eid(ui: const Ui&, kg_id: i64) -> u64 {
    if kg_id <= 0 { return 0; }
    let found = ui.kg_id_to_node.get(kg_id);
    if found != null {
        var cur = found;
        while cur >= 0 && cur < (ui.nodes.len as i32) {
            if ui.nodes[cur].eid != 0 {
                return ui.nodes[cur].eid;
            }
            cur = ui.nodes[cur].parent;
        }
    }
    if kg_id >= 0x001F000000000000 { return 0; }
    kg_id as u64
}

// Process queued input events directly through official `kgpui::Tree`, `kgpui::State`, and `kgpui::dispatch`.
fn dispatch_events(ui: Ui&) {
    if ui.events_dispatched { return; }
    ui.clicked_eid = 0;
    ui.right_clicked_eid = 0;
    ui.double_clicked_eid = 0;
    if ui.root_node < 0 || ui.root_node >= (ui.nodes.len as i32) { return; }
    if kg_active_owner != ui.kg_session_id || !ui.kg_mounted || kg_tree.nodes.len == 0 {
        if !mount_into_kgpui(ui, ui.root_node) { return; }
    }
    ui.events_dispatched = true;

    for ev_i in 0..ui.events.len {
        let ev = ui.events[ev_i];
        match ev.kind {
            MouseMove => {
                ui.mouse_pos = kgpui::Point { x: ev.x, y: ev.y };
                let _ = kgpui::dispatch(
                    ui.kg_state, kg_tree.targets,
                    kgpui::Input { x: ev.x, y: ev.y, .. },
                    kg_tree.tab_order,
                );
            },
            MouseDown => {
                ui.key_press_eid = 0;
                ui.mouse_pos = kgpui::Point { x: ev.x, y: ev.y };
                if ev.button == 1 {
                    ui.mouse_down_left = true;
                    let _ = kgpui::dispatch(
                        ui.kg_state, kg_tree.targets,
                        kgpui::Input { x: ev.x, y: ev.y, down: true, .. },
                        kg_tree.tab_order,
                    );
                    ui.dragging_eid = resolve_kg_eid(ui, ui.kg_state.capture);
                    ui.drag_start = ui.mouse_pos;
                } else if ev.button == 3 {
                    ui.mouse_down_right = true;
                    let hit = kg_tree.hit_target(ui.mouse_pos);
                    ui.right_clicked_eid = resolve_kg_eid(ui, hit);
                }
            },
            MouseUp => {
                ui.mouse_pos = kgpui::Point { x: ev.x, y: ev.y };
                if ev.button == 1 {
                    ui.mouse_down_left = false;
                    let activated = kgpui::dispatch(
                        ui.kg_state, kg_tree.targets,
                        kgpui::Input { x: ev.x, y: ev.y, up: true, .. },
                        kg_tree.tab_order,
                    );
                    let act_eid = resolve_kg_eid(ui, activated);
                    if act_eid != 0 {
                        ui.clicked_eid = act_eid;
                        if ev.clicks >= 2 { ui.double_clicked_eid = act_eid; }
                    }
                    ui.dragging_eid = 0;
                } else if ev.button == 3 {
                    ui.mouse_down_right = false;
                }
            },
            MouseWheel => {
                let scrolled = kg_tree.pan_at(ui.mouse_pos.x, ui.mouse_pos.y, -ev.dx * 32.0, -ev.dy * 32.0);
                if scrolled {
                    for idx in 0..ui.nodes.len {
                        let node = ui.nodes[idx];
                        let ti = node.tree_idx;
                        let is_scroll = node.style.overflow_x == Overflow.Scroll
                            || node.style.overflow_y == Overflow.Scroll
                            || (ti >= 0 && ti < kg_tree.nodes.len && kg_tree.nodes[ti].style.scroll);
                        if is_scroll && ti >= 0 && ti < kg_tree.nodes.len {
                            let kn = kg_tree.nodes[ti];
                            let rst .= ui.state_of(scroll_state_key(ui, idx));
                            if node.style.overflow_x == Overflow.Scroll && node.style.overflow_y != Overflow.Scroll {
                                rst.scroll_x = kn.offset;
                            } else {
                                rst.scroll_y = kn.offset;
                            }
                        }
                    }
                }
            },
            KeyUp => { ui.key_press_eid = 0; },
            KeyDown => {
                let kname = ui.event_key_name(ev);
                if kname == "Tab" {
                    let _ = kgpui::dispatch(
                        ui.kg_state, kg_tree.targets,
                        kgpui::Input { x: ui.mouse_pos.x, y: ui.mouse_pos.y, tab: true, reverse: ev.shift, .. },
                        kg_tree.tab_order,
                    );
                } else if kname == "Return" || kname == "Enter" || kname == "Space" || kname == " " {
                    let activated = kgpui::dispatch(
                        ui.kg_state, kg_tree.targets,
                        kgpui::Input { x: ui.mouse_pos.x, y: ui.mouse_pos.y, activate: true, .. },
                        kg_tree.tab_order,
                    );
                    let act_eid = resolve_kg_eid(ui, activated);
                    if act_eid != 0 {
                        ui.key_press_eid = act_eid;
                        ui.clicked_eid = act_eid;
                    }
                } else if kname == "Escape" {
                    ui.kg_state.keyboard = false;
                }
            },
            _ => {},
        }
    }

    // Refresh live hover + official cursor style via `kgpui::Tree.cursor_at`
    let _ = kgpui::dispatch(
        ui.kg_state, kg_tree.targets,
        kgpui::Input { x: ui.mouse_pos.x, y: ui.mouse_pos.y, .. },
        kg_tree.tab_order,
    );
    ui.hovered_eid = resolve_kg_eid(ui, ui.kg_state.hover);
    ui.pressed_eid = resolve_kg_eid(ui, ui.kg_state.capture);
    ui.focused_eid = resolve_kg_eid(ui, ui.kg_state.focus);
    if ui.focused_eid != ui.key_press_eid { ui.key_press_eid = 0; }
    ui.focus_visible = ui.kg_state.keyboard && ui.kg_state.focus > 0;
    ui.active_cursor = kg_tree.cursor_at(ui.mouse_pos.x, ui.mouse_pos.y);

    stamp_node_flags(ui);
}

fn stamp_node_flags(ui: Ui&) {
    for idx in 0..ui.nodes.len {
        let eid = ui.nodes[idx].eid;
        if eid != 0 {
            let hov = ui.hovered_eid == eid;
            let prs = ui.pressed_eid == eid;
            ui.nodes[idx].is_hovered = hov;
            ui.nodes[idx].is_pressed = prs;
            ui.nodes[idx].is_focused = ui.focused_eid == eid;
            ui.nodes[idx].is_focus_visible = ui.focused_eid == eid && ui.focus_visible;
            ui.nodes[idx].clicked = ui.clicked_eid == eid;
            ui.nodes[idx].right_clicked = ui.right_clicked_eid == eid;
            ui.nodes[idx].double_clicked = ui.double_clicked_eid == eid;
            if ui.nodes[idx].has_hover_bg || ui.nodes[idx].has_active_bg {
                var ht: f32 = if hov { 1.0 } else { 0.0 };
                var pt: f32 = if prs { 1.0 } else { 0.0 };
                var anim = false;
                {
                    let rst .= ui.state_of(eid);
                    if !rst.bg_anim_init {
                        rst.bg_anim_init = true;
                        rst.bg_hover_slide.reset(ht);
                        rst.bg_press_slide.reset(pt);
                    }
                    if ui.nodes[idx].has_hover_bg {
                        rst.bg_hover_slide.duration(if hov { 1.0 } else { 0.0 }, 0.14, ui.reduced_motion);
                        let hv, ha = rst.bg_hover_slide.value(ui.reduced_motion);
                        ht = clamp01(hv);
                        if ha { anim = true; }
                    }
                    if ui.nodes[idx].has_active_bg {
                        rst.bg_press_slide.duration(if prs { 1.0 } else { 0.0 }, 0.09, ui.reduced_motion);
                        let pv, pa = rst.bg_press_slide.value(ui.reduced_motion);
                        pt = clamp01(pv);
                        if pa { anim = true; }
                    }
                }
                ui.nodes[idx].hover_t = ht;
                ui.nodes[idx].press_t = pt;
                if anim { ui.needs_redraw = true; }
            }
        }
    }
}

// Paint laid-out official `kgpui::Tree` geometry in exact Z-order into GPU/Web DrawList.
recursive fn paint_node(
    ui: const Ui&,
    dl: DrawList&,
    idx: i32,
    parent_alpha: f32,
    pass_overlay: bool,
    has_clip: bool = false,
    cx0: f32 = 0.0,
    cy0: f32 = 0.0,
    cx1: f32 = 0.0,
    cy1: f32 = 0.0,
) {
    let node = ui.nodes[idx];
    let st = node.style;
    if st.display == Display.None { return; }

    if st.overlay_layer && !pass_overlay { return; }

    let eff_alpha = clamp01(parent_alpha * st.opacity);
    if eff_alpha <= 0.001 { return; }

    let rect = node.layout_bounds;
    let rx0 = rect.origin.x;
    let ry0 = rect.origin.y;
    let rx1 = rx0 + rect.size.width;
    let ry1 = ry0 + rect.size.height;
    let outside_clip = has_clip && (rx1 <= cx0 + 0.5 || rx0 >= cx1 - 0.5 || ry1 <= cy0 + 0.5 || ry0 >= cy1 - 0.5);
    let clips = st.overflow_x != Overflow.Visible || st.overflow_y != Overflow.Visible;
    // Scissor-cull any clipped subtree or non-container leaf completely outside the active clip rect
    if outside_clip && (clips || node.first_child < 0) { return; }

    let radii = clamp_radii(st.corners, rect.size);

    // 1. Box shadow (from official `kgpui::BoxShadow`)
    if !outside_clip && st.has_shadow && st.shadow.opacity > 0.001 {
        dl.push_shadow(ShadowCmd {
            rect: rect,
            corners: radii,
            shadow: st.shadow,
            opacity: eff_alpha,
        });
    }

    // 2. Background & Border Quad (spring-blended hover/active transitions)
    var bg = st.bg;
    if node.has_hover_bg && node.hover_t > 0.005 {
        bg = mix_color(bg, node.hover_bg, node.hover_t);
    }
    if node.has_active_bg && node.press_t > 0.005 {
        bg = mix_color(bg, node.active_bg, node.press_t);
    }

    let has_border = (st.border_widths.top > 0.0 || st.border_widths.right > 0.0 ||
                      st.border_widths.bottom > 0.0 || st.border_widths.left > 0.0) &&
                     !st.border_color.is_transparent();
    if !outside_clip && (!bg.is_transparent() || has_border || st.has_gradient) {
        dl.push_quad(QuadCmd {
            rect: rect,
            corners: radii,
            fill: bg,
            fill_end: st.bg_gradient_end,
            gradient_angle: st.bg_gradient_angle,
            has_gradient: st.has_gradient,
            smooth_gradient: st.smooth_gradient,
            border_widths: st.border_widths,
            border_color: st.border_color,
            opacity: eff_alpha,
        });
    }

    // 3. Keyboard-only focus outline (:focus-visible driven by official `kgpui::State.keyboard`)
    if !outside_clip && node.is_focus_visible && st.has_focus_ring && !st.focus_ring_color.is_transparent() {
        let ring_rect = bounds(rect.origin.x - 2.0, rect.origin.y - 2.0, rect.size.width + 4.0, rect.size.height + 4.0);
        let ring_r = clamp_radii(kgpui::CornerRadii {
            top_left: radii.top_left + 2.0,
            top_right: radii.top_right + 2.0,
            bottom_right: radii.bottom_right + 2.0,
            bottom_left: radii.bottom_left + 2.0,
        }, ring_rect.size);
        dl.push_quad(QuadCmd {
            rect: ring_rect,
            corners: ring_r,
            fill: kgpui::transparent_black(),
            border_widths: edges_all(2.0),
            border_color: st.focus_ring_color,
            opacity: eff_alpha,
        });
    }

    // 4. Overflow clip (intersected with ancestor clip & viewport for clean rounded-card clipping)
    var next_has_clip = has_clip;
    var ncx0 = cx0;
    var ncy0 = cy0;
    var ncx1 = cx1;
    var ncy1 = cy1;
    if clips {
        if next_has_clip {
            ncx0 = max(ncx0, rx0);
            ncy0 = max(ncy0, ry0);
            ncx1 = min(ncx1, rx1);
            ncy1 = min(ncy1, ry1);
        } else {
            next_has_clip = true;
            ncx0 = rx0;
            ncy0 = ry0;
            ncx1 = rx1;
            ncy1 = ry1;
        }
        let clipped_rect = bounds(ncx0, ncy0, max(0.0, ncx1 - ncx0), max(0.0, ncy1 - ncy0));
        let clipped_radii = clamp_radii(radii, clipped_rect.size);
        dl.push_clip_rounded(clipped_rect, clipped_radii);
    }

    // 5. Payload (Text, SVG, Custom vector triangles, Analytical Radial Glow)
    if !outside_clip {
    match node.payload {
        Text => {
            let txt = ui.node_str(node.data_offset, node.data_len);
            let tx = rect.origin.x + st.padding.left + st.border_widths.left;
            let ty = rect.origin.y + st.padding.top + st.border_widths.top;
            let mw = max(0.0, rect.size.width - st.padding.left - st.padding.right - st.border_widths.left - st.border_widths.right);
            let mh = max(0.0, rect.size.height - st.padding.top - st.padding.bottom - st.border_widths.top - st.border_widths.bottom);
            let eff_lh = if st.line_height > 0.0 { st.line_height } else { st.text_size * 1.4 };
            // Skip text whose line is clipped out vertically or horizontally by an ancestor clip rect
            let txt_clipped_out = next_has_clip && (ty + eff_lh * 0.5 >= ncy1 || ty + eff_lh * 0.5 <= ncy0 || tx >= ncx1 || tx + mw <= ncx0);
            if !txt_clipped_out {
                let single_line = st.whitespace_nowrap || st.truncate || (mh < eff_lh * 1.45);
                var eff_align = st.text_align;
                if eff_align == TextAlign.Left && single_line && node.parent >= 0 {
                    let pst = ui.nodes[node.parent].style;
                    if (pst.flex_dir == FlexDir.Row && pst.justify_content == Justify.Center)
                        || (pst.flex_dir == FlexDir.Column && pst.align_items == Align.Center)
                    {
                        eff_align = TextAlign.Center;
                    }
                }
                dl.push_text(
                    tx, ty, mw, txt,
                    st.text_color.opacity(eff_alpha),
                    st.text_size,
                    st.line_height,
                    st.font_weight,
                    st.font_family,
                    eff_align,
                    st.truncate,
                    single_line,
                );
            }
        },
        Svg => {
            let frag = ui.node_str(node.data_offset, node.data_len);
            let col = if node.has_svg_color { node.svg_color } else { st.text_color };
            // Apply inherited opacity to all SVG paints, including fixed
            // brand colors. currentColor already carries its own alpha.
            let start = dl.vertices.len;
            render_svg_fragment(dl, frag, rect, node.svg_viewbox, col);
            if eff_alpha < 1.0 {
                for i in start..dl.vertices.len { dl.vertices[i].a *= eff_alpha; }
            }
        },
        Raster => {
            dl.ops.push(DrawOp {kind:DrawOpKind.Raster,index:dl.rasters.len as i32,..});
            dl.rasters.push(RasterCmd {rect:rect,width:node.raster_w,height:node.raster_h,
                offset:dl.pixels.len,opacity:eff_alpha});
            dl.pixels.append(ui.node_str(node.data_offset,node.data_len));
        },
        CustomTris => {
            if node.tri_count > 0 {
                let start_v = dl.begin_tris();
                let base_x = rect.origin.x;
                let base_y = rect.origin.y;
                for k in 0..node.tri_count {
                    let v = ui.custom_verts[(node.tri_start + k) as i64];
                    dl.vertices.push(PathVertex {
                        x: base_x + v.x,
                        y: base_y + v.y,
                        r: v.r, g: v.g, b: v.b, a: v.a * eff_alpha,
                    });
                }
                dl.end_tris(start_v);
            }
        },
        RadialGlow => {
            dl.push_radial_glow(RadialGlowCmd {
                cx: rect.origin.x + rect.size.width * 0.5,
                cy: rect.origin.y + rect.size.height * 0.5,
                rx: max(1.0, rect.size.width * 0.5),
                ry: max(1.0, rect.size.height * 0.5),
                compact_falloff: st.smooth_gradient,
                color: node.svg_color,
                opacity: eff_alpha,
            });
        },
        _ => {},
    }
    }

    // 6. Children
    var c = node.first_child;
    while c >= 0 {
        paint_node(ui, dl, c, eff_alpha, false, next_has_clip, ncx0, ncy0, ncx1, ncy1);
        c = ui.nodes[c].next_sibling;
    }

    if clips { dl.pop_clip(); }
}

// Paint any deferred overlay layers (menus, popovers, dialogs, tooltips) on top of normal content.
recursive fn paint_overlays(ui: const Ui&, dl: DrawList&, idx: i32, parent_alpha: f32) {
    let node = ui.nodes[idx];
    let st = node.style;
    if st.display == Display.None { return; }
    let eff_alpha = clamp01(parent_alpha * st.opacity);
    if st.overlay_layer {
        paint_node(ui, dl, idx, parent_alpha, true, true, 0.0, 0.0, ui.viewport_w, ui.viewport_h);
        // paint_node skips nested overlays. Visit them separately after
        // the parent has popped its clip and finished all its children.
    }
    var c = node.first_child;
    while c >= 0 {
        paint_overlays(ui, dl, c, eff_alpha);
        c = ui.nodes[c].next_sibling;
    }
}

// Populate official `kgpui::Scene` via `kgpui::Elements.paint_elements` (for `desktop::present` & `browser::present`).
fn paint_kgpui_scene(ui: Ui&, scale: f32 = 1.0) -> bool {
    if !ui.kg_mounted || kg_active_owner != ui.kg_session_id { return false; }
    kg_elements.paint_elements(kg_tree, ui.kg_state, kg_scene, scale)
}

// Run complete frame pipeline on official `kense-labs/KGPUI`:
//   inherit styles -> official kgpui::Elements + kgpui::Tree layout -> official kgpui::dispatch ->
//   official kgpui::Semantics snapshot -> Z-order DrawList emission.
fn finish_frame(ui: Ui&, dl: DrawList&, root_idx: i32) {
    ui.root_node = root_idx;
    if root_idx < 0 || root_idx >= (ui.nodes.len as i32) { return; }

    let default_fg = if ui.dark_mode { kgpui::white() } else { kgpui::black() };
    let default_bg = if ui.dark_mode { kgpui::black() } else { kgpui::white() };
    inherit_styles(ui, root_idx, default_fg, 14.0, 20.0, FontWeight.Regular, FontFamily.Sans, false, false);

    let mounted = mount_into_kgpui(ui, root_idx);
    assert(mounted);

    dispatch_events(ui);
    let _ = kg_elements.describe_elements(kg_tree, ui.kg_state, kg_semantics);
    stamp_node_flags(ui);

    dl.clear_drawlist();
    dl.viewport_w = ui.viewport_w;
    dl.viewport_h = ui.viewport_h;
    dl.clear_color = if !ui.nodes[root_idx].style.bg.is_transparent() {
        ui.nodes[root_idx].style.bg
    } else {
        default_bg
    };

    paint_node(ui, dl, root_idx, 1.0, false, true, 0.0, 0.0, ui.viewport_w, ui.viewport_h);
    paint_overlays(ui, dl, root_idx, 1.0);
}
