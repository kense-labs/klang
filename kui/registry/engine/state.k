// KUI Engine — Frame Context & Retained State backed directly by official kense-labs/KGPUI (`kgpui`).
// `root struct Ui` owns official `kgpui::Tree`, `kgpui::Elements`, `kgpui::State`,
// `kgpui::Semantics`, and `kgpui::Scene` so every KUI frame executes real official KGPUI layout,
// focus/tab management, input dispatch, cursor resolution, and accessibility semantics.

namespace kui_ui;

import std;
import dictionary;
import kgpui;
import .color;
import .geom;
import .motion;
import .style;
import .draw;
import .path;
import .svg;
import .text;

// FNV-1a 53-bit positive hash so every ElementId is also a valid official `kgpui::Element.id` (1..2^53-1).
let EID_MASK: u64 = 0x001FFFFFFFFFFFFF;

fn eid_hash(s: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for b in s {
        h ^= b;
        h *= 1099511628211;
    }
    let id = (h & EID_MASK) | 1;
    // Reserve the upper 24-bit band (>= 0x001F000000000000) for anonymous auto-generated kgpui node IDs.
    if id >= 0x001F000000000000 { return (id & 0x000FFFFFFFFFFFFF) | 1; }
    id
}

fn eid_child(parent: u64, suffix: const u8[:]) -> u64 {
    var h: u64 = parent ^ 1099511628211;
    for b in suffix {
        h ^= b;
        h *= 1099511628211;
    }
    let id = (h & EID_MASK) | 1;
    if id >= 0x001F000000000000 { return (id & 0x000FFFFFFFFFFFFF) | 1; }
    id
}

fn eid_index(parent: u64, idx: i64) -> u64 {
    var h: u64 = parent ^ (idx as u64) * 1099511628211;
    h ^= h >> 33;
    h *= 14313749767032793493;
    let id = (h & EID_MASK) | 1;
    if id >= 0x001F000000000000 { return (id & 0x000FFFFFFFFFFFFF) | 1; }
    id
}

enum NodePayloadKind {
    Container,
    Text,
    Svg,
    Raster,
    CustomTris,
    RadialGlow,
}

// Single node in the per-frame UI element builder arena, mounted into official `kgpui::Tree`.
struct UiNode {
    eid: u64 = 0,
    kg_id: i64 = 0,
    tree_idx: i64 = -1,
    parent: i32 = -1,
    first_child: i32 = -1,
    last_child: i32 = -1,
    prev_sibling: i32 = -1,
    next_sibling: i32 = -1,
    child_count: i32 = 0,

    style: Style = Style {},
    hover_bg: kgpui::Hsla = kgpui::Hsla { .. },
    has_hover_bg: bool = false,
    active_bg: kgpui::Hsla = kgpui::Hsla { .. },
    has_active_bg: bool = false,

    payload: NodePayloadKind = NodePayloadKind.Container,
    data_offset: i32 = 0,
    data_len: i32 = 0,
    svg_viewbox: f32 = 24.0,
    svg_color: kgpui::Hsla = kgpui::Hsla { .. },
    has_svg_color: bool = false,
    raster_w: i32 = 0,
    raster_h: i32 = 0,
    tri_start: i32 = 0,
    tri_count: i32 = 0,

    aria_offset: i32 = 0,
    aria_len: i32 = 0,

    // Computed layout geometry mirrored from official `kgpui::Tree.nodes[tree_idx].bounds`
    layout_bounds: Bounds = Bounds {},
    content_size: kgpui::Size = kgpui::Size { .. },
    scroll_offset: kgpui::Point = kgpui::Point { .. },

    // Computed interaction states mirrored from official `kgpui::State`
    is_hovered: bool = false,
    is_pressed: bool = false,
    is_focused: bool = false,
    is_focus_visible: bool = false,
    clicked: bool = false,
    right_clicked: bool = false,
    double_clicked: bool = false,
    hover_t: f32 = 0.0,
    press_t: f32 = 0.0,
}

// Persistent per-ElementId state retained across frames.
struct RetainedState {
    bounds: Bounds = Bounds {},
    scroll_x: f32 = 0.0,
    scroll_y: f32 = 0.0,
    hover_slide: Slide = Slide {},
    press_slide: Slide = Slide {},
    bg_hover_slide: Slide = Slide {},
    bg_press_slide: Slide = Slide {},
    bg_anim_init: bool = false,
    primary_slide: Slide = Slide {},
    secondary_slide: Slide = Slide {},
    clock: PhaseClock = PhaseClock {},
    clock2: PhaseClock = PhaseClock {},
    bool_val: bool = false,
    int_val: i64 = 0,
    float_val: f32 = 0.0,
    float_val2: f32 = 0.0,
    initialized: bool = false,
}

// One input event injected into a frame.
enum UiEventKind {
    None,
    MouseMove,
    MouseDown,
    MouseUp,
    MouseWheel,
    KeyDown,
    KeyUp,
    TextInput,
}

struct UiEvent {
    kind: UiEventKind = UiEventKind.None,
    x: f32 = 0.0,
    y: f32 = 0.0,
    dx: f32 = 0.0,
    dy: f32 = 0.0,
    button: i32 = 1,
    clicks: i32 = 1,
    key_offset: i32 = 0,
    key_len: i32 = 0,
    codepoint: u32 = 0,
    time_ms: f32 = -1.0,
    cancelled: bool = false,
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    meta: bool = false,
}

// Official kense-labs/KGPUI engine root structures (owned at module scope per K root-struct rules).
var kg_tree: kgpui::Tree = kgpui::Tree { .. };
var kg_elements: kgpui::Elements = kgpui::Elements { .. };
var kg_semantics: kgpui::Semantics = kgpui::Semantics { .. };
var kg_scene: kgpui::Scene = kgpui::Scene { .. };
var kg_active_owner: i64 = 0;
var kg_next_session_id: i64 = 1;

// Main UI application context (`root struct`) paired with official `kense-labs/KGPUI` engine state.
root struct Ui {
    // === Official kense-labs/KGPUI per-instance state ===
    kg_state: kgpui::State = kgpui::State { .. },
    kg_mounted: bool = false,
    kg_session_id: i64 = 0,

    // Per-frame lookup from official `kgpui::Element.id` -> KUI node index
    kg_id_to_node: dictionary<i64, i32> = dictionary<i64, i32> {},

    // Viewport metrics
    viewport_w: f32 = 720.0,
    viewport_h: f32 = 420.0,
    scale_factor: f32 = 1.0,
    frame_index: i64 = 0,
    needs_redraw: bool = true,
    quit_requested: bool = false,

    // Global theme / motion / locale flags mirrored here so engine primitives can read them
    dark_mode: bool = false,
    reduced_motion: bool = false,
    chinese: bool = false,
    rtl: bool = false,

    // Per-frame element builder arena (mounted into `kg_elements` & `kg_tree` in `finish_frame`)
    nodes: UiNode[>..] = [],
    str_arena: u8[>..] = [],
    custom_verts: PathVertex[>..] = [],
    root_node: i32 = -1,

    // Retained element state map (keyed by ElementId u64)
    states: dictionary<u64, RetainedState> = dictionary<u64, RetainedState> {},
    // Keyed string store (e.g. text editor contents, labels)
    text_states: dictionary<u64, u8[..256]> = dictionary<u64, u8[..256]> {},

    // Pointer, focus, and keyboard state (synchronized with official `kg_state`)
    mouse_pos: kgpui::Point = kgpui::Point { x: -1000.0, y: -1000.0 },
    mouse_down_left: bool = false,
    mouse_down_right: bool = false,
    hovered_eid: u64 = 0,
    pressed_eid: u64 = 0,
    key_press_eid: u64 = 0,
    dragging_eid: u64 = 0,
    drag_start: kgpui::Point = kgpui::Point { .. },
    focused_eid: u64 = 0,
    focus_visible: bool = false,
    clicked_eid: u64 = 0,
    right_clicked_eid: u64 = 0,
    double_clicked_eid: u64 = 0,
    active_cursor: kgpui::CursorStyle = kgpui::CursorStyle.Arrow,

    // Tab-order list synchronized from official `kg_tree.tab_order`
    tab_stops: u64[>..] = [],
    // An open menu returns Tab traversal to its trigger before advancing.
    tab_anchor: u64 = 0,

    // Events queued for the current frame
    events: UiEvent[>..] = [],
    event_keys: u8[>..] = [],
    events_dispatched: bool = false,

    // Clipboard text (headless / fallback)
    clipboard_buf: u8[>..] = [],
    clipboard_pending: bool = false,
    clipboard_async: bool = false,
    // Bounded host slot for typed form demos, reset on a fresh UI state map.
    preview_slot: i64 = 0,
    system_dark: bool = false,
    account_compact: i64 = -1,
    account_appearance: i64 = -1,
    // Optional document theme bridge. The owner commits or reverses the intent.
    theme_hosted: bool = false,
    theme_intent: const u8[:] = "",
    theme_request: const u8[:] = "",
    theme_transition: const u8[:] = "",
    appearance_request: const u8[:] = "",
    clipboard_owner: u64 = 0,
    clipboard_result: i32 = 0,
    // Active tooltip text & anchor if hovered
    tooltip_text: u8[>..] = [],
    tooltip_pos: kgpui::Point = kgpui::Point { .. },
    has_tooltip: bool = false,
}

fn begin_frame(ui: Ui&, w: f32, h: f32, scale: f32 = 1.0) {
    if ui.kg_session_id == 0 {
        ui.kg_session_id = kg_next_session_id;
        kg_next_session_id += 1;
    }
    ui.viewport_w = w;
    ui.viewport_h = h;
    ui.scale_factor = scale;
    ui.frame_index += 1;
    ui.nodes.resize(0);
    ui.str_arena.resize(0);
    ui.custom_verts.resize(0);
    ui.tab_anchor = 0;
    // Keep the prior traversal order for controls closing a popup.
    // mount_into_kgpui replaces it once the new tree is complete.
    ui.root_node = -1;
    ui.has_tooltip = false;
    ui.tooltip_text.resize(0);
    ui.active_cursor = kgpui::CursorStyle.Arrow;
    ui.needs_redraw = false;
}

fn clear_events(ui: Ui&) {
    ui.clipboard_result = 0;
    ui.events.resize(0);
    ui.event_keys.resize(0);
    ui.events_dispatched = false;
    ui.clicked_eid = 0;
    ui.right_clicked_eid = 0;
    ui.double_clicked_eid = 0;
}

fn push_event_key(ui: Ui&, ev_in: UiEvent, key_name: const u8[:]) {
    var ev = ev_in;
    if key_name.len > 0 {
        ev.key_offset = ui.event_keys.len as i32;
        ev.key_len = key_name.len as i32;
        ui.event_keys.append(key_name);
    }
    ui.events.push(ev);
    ui.events_dispatched = false;
    ui.needs_redraw = true;
}

fn event_key_name(ui: const Ui&, ev: UiEvent) -> const u8[:] {
    if ev.key_len <= 0 { return ""; }
    let lo = ev.key_offset as i64;
    let hi = (ev.key_offset + ev.key_len) as i64;
    ui.event_keys[lo..hi]
}

fn intern_str(ui: Ui&, s: const u8[:]) -> i32, i32 {
    let off = ui.str_arena.len as i32;
    ui.str_arena.append(s);
    return off, s.len as i32;
}

fn node_str(ui: const Ui&, off: i32, len: i32) -> const u8[:] {
    if len <= 0 { return ""; }
    let lo = off as i64;
    let hi = (off + len) as i64;
    ui.str_arena[lo..hi]
}

fn state_of(ui: Ui&, id: u64) -> RetainedState& {
    let st .= ui.states.get_or_insert(id, RetainedState {
        hover_slide: slide_snappy(0.0),
        press_slide: slide_snappy(0.0),
        primary_slide: slide_new(0.0),
        secondary_slide: slide_new(0.0),
        clock: phase_clock_new(),
        ..
    });
    return st;
}

fn was_clicked(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.clicked_eid == id
}

fn was_right_clicked(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.right_clicked_eid == id
}

fn is_hovered(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.hovered_eid == id
}

fn is_pressed(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.pressed_eid == id
}

fn control_pressed(ui: const Ui&, id: u64) -> bool {
    (ui.is_pressed(id) && ui.is_hovered(id)) || (id != 0 && ui.key_press_eid == id && ui.is_focused(id))
}

fn is_focused(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.focused_eid == id
}

fn is_focus_visible(ui: const Ui&, id: u64) -> bool {
    id != 0 && ui.focused_eid == id && ui.focus_visible
}

fn set_focus(ui: Ui&, id: u64, keyboard: bool = false) {
    ui.focused_eid = id;
    ui.focus_visible = keyboard;
    ui.kg_state.focus = id as i64;
    ui.kg_state.keyboard = keyboard;
    ui.needs_redraw = true;
}

fn clear_focus(ui: Ui&) {
    ui.focused_eid = 0;
    ui.focus_visible = false;
    ui.kg_state.focus = 0;
    ui.kg_state.keyboard = false;
    ui.needs_redraw = true;
}

fn request_animation_frame(ui: Ui&) {
    ui.needs_redraw = true;
}

fn key_pressed_named(ui: const Ui&, name: const u8[:]) -> bool {
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                if ui.event_key_name(ev) == name { return true; }
            },
            _ => {},
        }
    }
    false
}

fn has_mouse_move(ui: const Ui&) -> bool {
    for ev in ui.events {
        if ev.kind == UiEventKind.MouseMove { return true; }
    }
    false
}

fn wheel_delta_y(ui: const Ui&) -> f32 {
    var total: f32 = 0.0;
    for ev in ui.events {
        match ev.kind {
            MouseWheel => { total += ev.dy; },
            _ => {},
        }
    }
    total
}

fn bounds_of(ui: Ui&, id: u64) -> Bounds {
    let st = ui.states.get(id);
    if st != null { return st.bounds; }
    Bounds {}
}

// Get or set small fixed-capacity text state keyed by ElementId.
fn get_text_state(ui: Ui&, id: u64, fallback: const u8[:]) -> u8[..256]& {
    var init_buf: u8[..256] = [];
    let copy_len = min(fallback.len, 256);
    if copy_len > 0 { init_buf.append(fallback[0..copy_len]); }
    let slot .= ui.text_states.get_or_insert(id, init_buf);
    return slot;
}

fn read_text_state(ui: Ui&, id: u64, fallback: const u8[:]) -> u8[..256] {
    let slot .= ui.get_text_state(id, fallback);
    var out: u8[..256] = [];
    out.append(slot);
    out
}

fn write_text_state(ui: Ui&, id: u64, val: const u8[:]) {
    var tmp: u8[..256] = [];
    let copy_len = min(val.len, 256);
    if copy_len > 0 { tmp.append(val[0..copy_len]); }
    let slot .= ui.get_text_state(id, "");
    slot = tmp;
}

// Reinitialize demo state on a new preview or replay. Demos with localized
// sample text can also request a fresh copy when the language changes.
// Theme and viewport changes keep the user's in-progress edits.
fn begin_demo(ui: Ui&, id: const u8[:], localized: bool = false) -> bool {
    let session .= ui.state_of(eid_hash(id));
    if session.initialized && (!localized || session.bool_val == ui.chinese) { return false; }
    session.initialized = true;
    session.bool_val = ui.chinese;
    true
}
