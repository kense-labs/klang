// KUI Engine — Deterministic Headless TestApp Runner & Official `kgpui::Semantics` Queries.

namespace kui_ui;

import std;
import kgpui;
import .color;
import .geom;
import .motion;
import .style;
import .draw;
import .state;
import .layout;
import .element;

// Helper to inject a mouse move + click at the center of an ElementId (by name or hash).
fn click_eid(ui: Ui&, id: u64) -> bool {
    let b = ui.bounds_of(id);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = center(b);
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseDown, x: c.x, y: c.y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseUp, x: c.x, y: c.y, button: 1, clicks: 1, .. }, "");
    true
}

fn click_id(ui: Ui&, name: const u8[:]) -> bool {
    click_eid(ui, eid_hash(name))
}

fn hover_eid(ui: Ui&, id: u64) -> bool {
    let b = ui.bounds_of(id);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = center(b);
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    true
}

fn hover_id(ui: Ui&, name: const u8[:]) -> bool {
    hover_eid(ui, eid_hash(name))
}

fn press_key(ui: Ui&, key: const u8[:], shift: bool = false, ctrl: bool = false, meta: bool = false) {
    ui.push_event_key(UiEvent { kind: UiEventKind.KeyDown, shift: shift, ctrl: ctrl, meta: meta, .. }, key);
    ui.push_event_key(UiEvent { kind: UiEventKind.KeyUp, shift: shift, ctrl: ctrl, meta: meta, .. }, key);
}

fn type_text(ui: Ui&, s: const u8[:]) {
    var i: i64 = 0;
    while i < s.len {
        let cp, nxt = utf8_next(s, i);
        i = nxt;
        ui.push_event_key(UiEvent { kind: UiEventKind.TextInput, codepoint: cp, .. }, "");
    }
}

fn wheel_at(ui: Ui&, x: f32, y: f32, dy: f32) {
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(UiEvent { kind: UiEventKind.MouseWheel, x: x, y: y, dy: dy, .. }, "");
}

// Find node index by ElementId string name.
fn find_node_by_id(ui: const Ui&, name: const u8[:]) -> i32 {
    let h = eid_hash(name);
    for i in 0..ui.nodes.len {
        if ui.nodes[i].eid == h { return i as i32; }
    }
    -1
}

// Find node index by exact aria_label.
fn find_node_by_aria_label(ui: const Ui&, label: const u8[:]) -> i32 {
    for i in 0..ui.nodes.len {
        if ui.nodes[i].aria_len > 0 {
            let s = ui.node_str(ui.nodes[i].aria_offset, ui.nodes[i].aria_len);
            if s == label { return i as i32; }
        }
    }
    -1
}

// Count nodes matching a given official `kgpui::Role`.
fn count_nodes_by_role(ui: const Ui&, target: kgpui::Role) -> i64 {
    var n: i64 = 0;
    for node in ui.nodes {
        if node.style.has_explicit_role && node.style.role == target { n += 1; }
    }
    n
}

// Query official `kgpui::Semantics` tree at viewport point `(x, y)`.
fn semantic_hit(ui: Ui&, x: f32, y: f32) -> kgpui::SemanticTarget {
    if kg_active_owner != ui.kg_session_id && ui.root_node >= 0 {
        let _ = mount_into_kgpui(ui, ui.root_node);
    }
    kg_semantics.semantic_hit(x, y)
}

// Check whether any rendered TextCmd in DrawList contains `needle`.
fn drawlist_has_text(dl: const DrawList&, needle: const u8[:]) -> bool {
    for cmd in dl.texts {
        let s = dl.text_slice(cmd);
        if find(s, needle) >= 0 { return true; }
    }
    false
}

// Step a single render function `R(ui) -> El` in headless TestApp mode.
fn step_frame<R>(ui: Ui&, dl: DrawList&, w: f32 = 720.0, h: f32 = 420.0) {
    if ui.kg_mounted && ui.events.len > 0 {
        dispatch_events(ui);
    }
    ui.begin_frame(w, h, 1.0);
    let root = R(ui);
    finish_frame(ui, dl, root.idx);
    ui.clear_events();
}
