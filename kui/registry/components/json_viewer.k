// JsonViewer — Browse a typed JSON tree, find matching rows, paginate large arrays,
// and copy values or JavaScript/RFC 6901 paths.
// Pure-K port of KUI registry/src/components/json_viewer.rs + family_story/navigation.rs.

namespace kui_json_viewer;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;

const ROW_H: f32 = 30.0;
const PAGE_SIZE: i64 = 50;
const VISIBLE_CAP: i64 = 12;

struct JsonCopied {
    pointer: u8[..64],
    success: bool = true,
}

enum Kind {
    Object,
    Array,
    String,
    Number,
    Boolean,
    Null,
}

fn kind_is_branch(k: Kind) -> bool {
    match k {
        Object => true,
        Array => true,
        _ => false,
    }
}

fn kind_name(k: Kind) -> const u8[:] {
    match k {
        Object => "object",
        Array => "array",
        String => "string",
        Number => "number",
        Boolean => "boolean",
        Null => "null",
    }
}

struct Node {
    key: u8[..32],
    path: u8[..64],
    pointer: u8[..48],
    value: u8[..64],
    raw_value: u8[..64],
    kind: Kind = Kind.Null,
    parent: i64 = -1,
    position: i64 = 0,
    depth: i64 = 0,
    first_child: i64 = -1,
    last_child: i64 = -1,
    next_sibling: i64 = -1,
    child_count: i64 = 0,
}

struct Row {
    is_more: bool = false,
    node_id: i64 = 0,
}

root struct JsonViewer {
    id_str: const u8[:],
    nodes: Node[>..],
    open: bool[>..],
    pages: i64[>..],
    search_pages: i64[>..],
    search_closed: bool[>..],
    query: kui::Editor,
    needle: u8[..64],
    matches: i64[>..],
    match_index: i64 = 0,
    selected: Row,
    visible: Row[>..],
    scroll_top: i64 = 0,
    copied_id: i64 = -1,
    copied_path: bool = false,
    copied_ok: bool = true,
    copied_until: f64 = 0.0,
    max_height: f32 = 380.0,
}

fn copy32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    for i in 0..min(s.len, 32) { out.push(s[i]); }
    out
}

fn copy48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    for i in 0..min(s.len, 48) { out.push(s[i]); }
    out
}

fn copy64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    for i in 0..min(s.len, 64) { out.push(s[i]); }
    out
}

fn clone_str(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..s.len { out.push(s[i]); }
    out
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn to_lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn contains_ci(hay: const u8[:], needle_lower: const u8[:]) -> bool {
    if needle_lower.len == 0 { return true; }
    if hay.len < needle_lower.len { return false; }
    for i in 0..(hay.len - needle_lower.len + 1) {
        var ok = true;
        for j in 0..needle_lower.len {
            if to_lower_ascii(hay[i + j]) != needle_lower[j] {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn trim_lower(s: const u8[:]) -> u8[>..] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t') { hi -= 1; }
    var out: u8[>..] = [];
    for i in lo..hi { out.push(to_lower_ascii(s[i])); }
    out
}

fn is_js_ident(s: const u8[:]) -> bool {
    if s.len == 0 { return false; }
    let c0 = s[0];
    let ok0 = c0 == '_' || c0 == '$' || (c0 >= 'a' && c0 <= 'z') || (c0 >= 'A' && c0 <= 'Z');
    if !ok0 { return false; }
    for i in 1..s.len {
        let c = s[i];
        let ok = c == '_' || c == '$' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
        if !ok { return false; }
    }
    true
}

fn make_child_path(parent_path: const u8[:], key: const u8[:], is_array: bool) -> u8[>..] {
    if is_array {
        return str(parent_path, "[", key, "]");
    }
    if is_js_ident(key) {
        return str(parent_path, ".", key);
    }
    str(parent_path, "[\"", key, "\"]")
}

fn make_pointer(parent_ptr: const u8[:], key: const u8[:]) -> u8[>..] {
    var out: u8[>..] = clone_str(parent_ptr);
    out.push('/');
    for i in 0..key.len {
        let c = key[i];
        if c == '~' {
            out.push('~');
            out.push('0');
        } else if c == '/' {
            out.push('~');
            out.push('1');
        } else {
            out.push(c);
        }
    }
    out
}

fn add_node(
    jv: JsonViewer&,
    parent: i64,
    key: const u8[:],
    kind: Kind,
    val: const u8[:],
    raw: const u8[:],
) -> i64 {
    let id = jv.nodes.len;
    var path: u8[..64] = [];
    var ptr: u8[..48] = [];
    var depth: i64 = 0;
    var pos: i64 = 0;
    if parent < 0 {
        path = copy64(key);
    } else {
        let is_arr = match jv.nodes[parent].kind { Array => true, _ => false };
        let cp = make_child_path(jv.nodes[parent].path[..], key, is_arr);
        let pt = make_pointer(jv.nodes[parent].pointer[..], key);
        path = copy64(cp[..]);
        ptr = copy48(pt[..]);
        depth = jv.nodes[parent].depth + 1;
        pos = jv.nodes[parent].child_count;
    }
    jv.nodes.push(Node {
        key: copy32(key),
        path: path,
        pointer: ptr,
        value: copy64(val),
        raw_value: copy64(raw),
        kind: kind,
        parent: parent,
        position: pos,
        depth: depth,
        first_child: -1,
        last_child: -1,
        next_sibling: -1,
        child_count: 0,
    });
    if parent >= 0 {
        if jv.nodes[parent].first_child < 0 {
            jv.nodes[parent].first_child = id;
            jv.nodes[parent].last_child = id;
        } else {
            let last = jv.nodes[parent].last_child;
            jv.nodes[last].next_sibling = id;
            jv.nodes[parent].last_child = id;
        }
        jv.nodes[parent].child_count += 1;
    }
    jv.open.push(id == 0);
    jv.pages.push(PAGE_SIZE);
    jv.search_pages.push(0);
    jv.search_closed.push(false);
    id
}

fn pad2(n: i64) -> u8[>..] {
    if n < 10 { str("0", n) } else { str(n) }
}

fn pad4(n: i64) -> u8[>..] {
    if n < 10 { str("000", n) }
    else if n < 100 { str("00", n) }
    else if n < 1000 { str("0", n) }
    else { str(n) }
}

fn build_sample_order(jv: JsonViewer&) {
    // Exact upstream sample_order() from family_story/navigation.rs
    let root = add_node(jv, -1, "order", Kind.Object, "{ amount_total, created, currency, … }", "{}");
    let _ = add_node(jv, root, "id", Kind.String, "\"ord_8Kd2Q7\"", "ord_8Kd2Q7");
    let _ = add_node(jv, root, "object", Kind.String, "\"order\"", "order");
    let _ = add_node(jv, root, "status", Kind.String, "\"fulfilled\"", "fulfilled");
    let _ = add_node(jv, root, "livemode", Kind.Boolean, "false", "false");
    let _ = add_node(jv, root, "created", Kind.Number, "1757851200", "1757851200");
    let _ = add_node(jv, root, "currency", Kind.String, "\"usd\"", "usd");
    let _ = add_node(jv, root, "amount_total", Kind.Number, "48600", "48600");

    let cust = add_node(jv, root, "customer", Kind.Object, "{ address, email, id, … }", "{}");
    let _ = add_node(jv, cust, "id", Kind.String, "\"cus_70\"", "cus_70");
    let _ = add_node(jv, cust, "name", Kind.String, "\"Sam Reyes\"", "Sam Reyes");
    let _ = add_node(jv, cust, "email", Kind.String, "\"sam@example.com\"", "sam@example.com");
    let addr = add_node(jv, cust, "address", Kind.Object, "{ city, country }", "{}");
    let _ = add_node(jv, addr, "city", Kind.String, "\"Seattle\"", "Seattle");
    let _ = add_node(jv, addr, "country", Kind.String, "\"US\"", "US");
    let _ = add_node(jv, cust, "language", Kind.String, "\"en\"", "en");

    let items = add_node(jv, root, "items", Kind.Array, "[…]", "[]");
    let skus: const u8[:][3] = ["linen", "stone", "oak"];
    let qtys: const u8[:][3] = ["2", "1", "3"];
    for i in 0..3 {
        let idx_s = str(i);
        let item_n = add_node(jv, items, idx_s[..], Kind.Object, "{ quantity, sku }", "{}");
        let sku_q = str("\"", skus[i], "\"");
        let _ = add_node(jv, item_n, "sku", Kind.String, sku_q[..], skus[i]);
        let _ = add_node(jv, item_n, "quantity", Kind.Number, qtys[i], qtys[i]);
    }

    let ship = add_node(jv, root, "shipping", Kind.Object, "{ carrier, delivered, service, … }", "{}");
    let _ = add_node(jv, ship, "carrier", Kind.String, "\"Ground\"", "Ground");
    let _ = add_node(jv, ship, "service", Kind.String, "\"tracked\"", "tracked");
    let _ = add_node(jv, ship, "tracking", Kind.String, "\"0004472\"", "0004472");
    let _ = add_node(jv, ship, "delivered", Kind.Boolean, "true", "true");

    let _ = add_node(jv, root, "discount", Kind.Null, "null", "null");

    let meta = add_node(jv, root, "metadata", Kind.Object, "{ campaign id, gift wrap }", "{}");
    let _ = add_node(jv, meta, "campaign id", Kind.String, "\"spring\"", "spring");
    let _ = add_node(jv, meta, "gift wrap", Kind.Boolean, "false", "false");

    let events = add_node(jv, root, "events", Kind.Array, "[…]", "[]");
    let ev_types: const u8[:][3] = ["order_read", "cart_updated", "email_opened"];
    let agents: const u8[:][3] = ["Desktop", "Mobile", "Tablet"];
    for i in 0..180 {
        let idx_s = str(i);
        let ev_preview = if i == 131 { "{ agent, at, id, … }" } else { "{ agent, at, id, … }" };
        let ev_n = add_node(jv, events, idx_s[..], Kind.Object, ev_preview, "{}");
        let eid_raw = str("evt_", pad4(i));
        let eid_q = str("\"", eid_raw[..], "\"");
        let _ = add_node(jv, ev_n, "id", Kind.String, eid_q[..], eid_raw[..]);
        let et_raw = if i % 5 == 3 { "payment_authorized" } else { ev_types[i % 3] };
        let et_q = str("\"", et_raw, "\"");
        let _ = add_node(jv, ev_n, "type", Kind.String, et_q[..], et_raw);
        let hh = pad2((i / 6) % 24);
        let mm = pad2((i * 7) % 60);
        let at_raw = str("2026-09-14T", hh[..], ":", mm[..], ":00Z");
        let at_q = str("\"", at_raw[..], "\"");
        let _ = add_node(jv, ev_n, "at", Kind.String, at_q[..], at_raw[..]);
        let ag_raw = agents[i % 3];
        let ag_q = str("\"", ag_raw, "\"");
        let _ = add_node(jv, ev_n, "agent", Kind.String, ag_q[..], ag_raw);
        if i == 131 {
            let _ = add_node(
                jv,
                ev_n,
                "note",
                Kind.String,
                "\"Refund requested for a damaged item\"",
                "Refund requested for a damaged item"
            );
        }
    }
}

fn is_open(jv: JsonViewer&, id: i64) -> bool {
    !jv.search_closed[id] && (jv.open[id] || jv.search_pages[id] > 0)
}

fn node_limit(jv: JsonViewer&, id: i64) -> i64 {
    max(jv.pages[id], jv.search_pages[id])
}

fn row_eq(a: Row, b: Row) -> bool {
    a.is_more == b.is_more && a.node_id == b.node_id
}

fn nth_child(jv: JsonViewer&, parent_id: i64, idx: i64) -> i64 {
    var cur = jv.nodes[parent_id].first_child;
    var k: i64 = 0;
    while cur >= 0 && k < idx {
        cur = jv.nodes[cur].next_sibling;
        k += 1;
    }
    cur
}

fn rebuild(jv: JsonViewer&) {
    jv.visible.clear();
    var stack: Row[>..] = [Row { is_more: false, node_id: 0 }];
    while stack.len > 0 {
        let r = stack[stack.len - 1];
        stack.pop();
        jv.visible.push(r);
        if !r.is_more && is_open(jv, r.node_id) {
            let cnt = jv.nodes[r.node_id].child_count;
            let lim = min(node_limit(jv, r.node_id), cnt);
            if lim < cnt {
                stack.push(Row { is_more: true, node_id: r.node_id });
            }
            var tmp_c: i64[>..] = [];
            var cur = jv.nodes[r.node_id].first_child;
            var k: i64 = 0;
            while cur >= 0 && k < lim {
                tmp_c.push(cur);
                cur = jv.nodes[cur].next_sibling;
                k += 1;
            }
            var j = tmp_c.len - 1;
            while j >= 0 {
                stack.push(Row { is_more: false, node_id: tmp_c[j] });
                j -= 1;
            }
        }
    }
    // Keep selected visible
    var found = false;
    for i in 0..jv.visible.len {
        if row_eq(jv.visible[i], jv.selected) { found = true; break; }
    }
    while !found && jv.visible.len > 0 {
        if jv.selected.is_more {
            jv.selected = Row { is_more: false, node_id: jv.selected.node_id };
        } else {
            let p = jv.nodes[jv.selected.node_id].parent;
            jv.selected = Row { is_more: false, node_id: if p >= 0 { p } else { 0 } };
        }
        for i in 0..jv.visible.len {
            if row_eq(jv.visible[i], jv.selected) { found = true; break; }
        }
        if jv.selected.node_id == 0 && !jv.selected.is_more { break; }
    }
    let max_scroll = max(0, jv.visible.len - VISIBLE_CAP);
    jv.scroll_top = clamp(jv.scroll_top, 0, max_scroll);
}

fn reveal_selected(jv: JsonViewer&, center: bool) {
    var pos: i64 = -1;
    for i in 0..jv.visible.len {
        if row_eq(jv.visible[i], jv.selected) { pos = i; break; }
    }
    if pos < 0 { return; }
    let max_scroll = max(0, jv.visible.len - VISIBLE_CAP);
    if center {
        jv.scroll_top = clamp(pos - VISIBLE_CAP / 2, 0, max_scroll);
    } else if pos < jv.scroll_top {
        jv.scroll_top = pos;
    } else if pos >= jv.scroll_top + VISIBLE_CAP {
        jv.scroll_top = clamp(pos - VISIBLE_CAP + 1, 0, max_scroll);
    }
}

fn run_search(jv: JsonViewer&) {
    let q = trim_lower(jv.query.text_value());
    if str_eq(q[..], jv.needle[..]) { return; }
    jv.needle = copy64(q[..]);
    for i in 0..jv.nodes.len {
        jv.search_pages[i] = 0;
        jv.search_closed[i] = false;
    }
    jv.matches.clear();
    jv.match_index = 0;

    if jv.needle.len > 0 {
        for i in 0..jv.nodes.len {
            let n = jv.nodes[i];
            let p_is_arr = n.parent >= 0 && (match jv.nodes[n.parent].kind { Array => true, _ => false });
            let key_hit = n.parent >= 0 && !p_is_arr && contains_ci(n.key[..], jv.needle[..]);
            let val_hit = !kind_is_branch(n.kind) && contains_ci(n.raw_value[..], jv.needle[..]);
            if !key_hit && !val_hit { continue; }
            jv.matches.push(i);
            var cur = i;
            while jv.nodes[cur].parent >= 0 {
                let par = jv.nodes[cur].parent;
                let req = jv.nodes[cur].position + 1;
                if req > jv.search_pages[par] {
                    jv.search_pages[par] = req;
                }
                cur = par;
            }
            if jv.matches.len >= 2000 { break; }
        }
    }
    rebuild(jv);
    if jv.matches.len > 0 {
        jv.selected = Row { is_more: false, node_id: jv.matches[0] };
        reveal_selected(jv, true);
    }
}

fn next_match(jv: JsonViewer&, step: i64) {
    let n = jv.matches.len;
    if n == 0 { return; }
    jv.match_index = ((jv.match_index + step) % n + n) % n;
    let id = jv.matches[jv.match_index];
    var par = jv.nodes[id].parent;
    while par >= 0 {
        jv.search_closed[par] = false;
        par = jv.nodes[par].parent;
    }
    rebuild(jv);
    jv.selected = Row { is_more: false, node_id: id };
    reveal_selected(jv, true);
}

fn activate_row(jv: JsonViewer&, r: Row) {
    jv.selected = r;
    let id = r.node_id;
    if r.is_more {
        let start = node_limit(jv, id);
        if start < jv.nodes[id].child_count {
            let first = nth_child(jv, id, start);
            jv.pages[id] = start + PAGE_SIZE;
            if first >= 0 {
                jv.selected = Row { is_more: false, node_id: first };
            }
        }
    } else if kind_is_branch(jv.nodes[id].kind) {
        if is_open(jv, id) {
            jv.open[id] = false;
            if jv.search_pages[id] > 0 {
                jv.search_closed[id] = true;
            }
        } else {
            jv.search_closed[id] = false;
            jv.open[id] = true;
        }
    }
    rebuild(jv);
    reveal_selected(jv, false);
}

fn expand_all(jv: JsonViewer&, open_flag: bool) {
    for i in 0..jv.nodes.len {
        jv.search_closed[i] = false;
        if open_flag {
            jv.open[i] = kind_is_branch(jv.nodes[i].kind);
        } else {
            jv.open[i] = i == 0;
            jv.pages[i] = PAGE_SIZE;
            if i != 0 && jv.search_pages[i] > 0 {
                jv.search_closed[i] = true;
            }
        }
    }
    if !open_flag {
        jv.selected = Row { is_more: false, node_id: 0 };
    }
    rebuild(jv);
    reveal_selected(jv, false);
}

fn render_inline_editor(ed: kui::Editor&, ui: kui_ui::Ui&, size_px: f32, ink: kgpui::Hsla, faint: kgpui::Hsla) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    let display = if empty { ed.placeholder } else { ed.value[..] };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.SearchInput)
        .aria_label(if ed.placeholder.len > 0 { ed.placeholder } else { "Search JSON" })
        .tab_index(0)
        .w_full()
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, display)
                .text_size(size_px)
                .text_color(if empty { faint } else { ink })
                .truncate()
        );
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(size_px + 2.0).ml(1.0).bg(ink));
    }
    box
}

fn init_viewer(jv: JsonViewer&, id: const u8[:] = "json-viewer") {
    jv.id_str = id;
    jv.nodes.clear();
    jv.open.clear();
    jv.pages.clear();
    jv.search_pages.clear();
    jv.search_closed.clear();
    jv.query = kui::editor_new("json-viewer-search", kui::InputMode.Search, "Search keys and values");
    jv.needle.clear();
    jv.matches.clear();
    jv.match_index = 0;
    jv.selected = Row { is_more: false, node_id: 0 };
    jv.visible.clear();
    jv.scroll_top = 0;
    jv.copied_id = -1;
    jv.copied_path = false;
    jv.copied_ok = true;
    jv.copied_until = 0.0;
    jv.max_height = 380.0;
    build_sample_order(jv);
    rebuild(jv);
}

fn count_label(ui: kui_ui::Ui&, n: Node&) -> u8[>..] {
    let c = n.child_count;
    let is_arr = match n.kind { Array => true, _ => false };
    let unit = if is_arr {
        kui::tr(ui, if c == 1 { "item" } else { "items" }, "项")
    } else {
        kui::tr(ui, if c == 1 { "key" } else { "keys" }, "个键")
    };
    str(c, " ", unit)
}

fn render(jv: JsonViewer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let t = kui::theme_global();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(jv.id_str);
    let tree_id = kui_ui::eid_child(base, "json-tree");
    let now = kui_ui::now_secs();

    // Update placeholder for current language
    jv.query.placeholder = kui::tr(ui, "Search keys and values", "搜索键和值");
    let qev = jv.query.handle_input(ui);
    match qev {
        Changed => run_search(jv),
        Submitted => next_match(jv, 1),
        Cancelled => {
            jv.query.set_text("");
            run_search(jv);
        },
        _ => {},
    }

    // Toolbar buttons
    let prev_m_id = kui_ui::eid_child(base, "prev-match");
    let next_m_id = kui_ui::eid_child(base, "next-match");
    let exp_id = kui_ui::eid_child(base, "expand-all");
    let col_id = kui_ui::eid_child(base, "collapse-all");
    let pg_up_id = kui_ui::eid_child(base, "scroll-up");
    let pg_dn_id = kui_ui::eid_child(base, "scroll-dn");

    if ui.was_clicked(prev_m_id) { next_match(jv, -1); }
    if ui.was_clicked(next_m_id) { next_match(jv, 1); }
    if ui.was_clicked(exp_id) { expand_all(jv, true); }
    if ui.was_clicked(col_id) { expand_all(jv, false); }
    let max_scroll = max(0, jv.visible.len - VISIBLE_CAP);
    if ui.was_clicked(pg_up_id) { jv.scroll_top = max(0, jv.scroll_top - 6); }
    if ui.was_clicked(pg_dn_id) { jv.scroll_top = min(max_scroll, jv.scroll_top + 6); }

    // Scroll wheel on tree
    let wy = ui.wheel_delta_y();
    if ui.hovered_eid == tree_id && abs(wy) > 0.1 {
        let step: i64 = if wy < 0.0 { 2 } else { -2 };
        jv.scroll_top = clamp(jv.scroll_top + step, 0, max_scroll);
    }

    // Tree keyboard navigation when tree focused
    if ui.is_focused(tree_id) && jv.visible.len > 0 {
        var pos: i64 = 0;
        for i in 0..jv.visible.len {
            if row_eq(jv.visible[i], jv.selected) { pos = i; break; }
        }
        let cur_r = jv.selected;
        let cur_id = cur_r.node_id;
        if ui.key_pressed_named("up") {
            jv.selected = jv.visible[max(0, pos - 1)];
            reveal_selected(jv, false);
        } else if ui.key_pressed_named("down") {
            jv.selected = jv.visible[min(jv.visible.len - 1, pos + 1)];
            reveal_selected(jv, false);
        } else if ui.key_pressed_named("home") {
            jv.selected = jv.visible[0];
            reveal_selected(jv, false);
        } else if ui.key_pressed_named("end") {
            jv.selected = jv.visible[jv.visible.len - 1];
            reveal_selected(jv, false);
        } else if ui.key_pressed_named("right") && !cur_r.is_more && kind_is_branch(jv.nodes[cur_id].kind) {
            if is_open(jv, cur_id) {
                if jv.nodes[cur_id].first_child >= 0 {
                    jv.selected = Row { is_more: false, node_id: jv.nodes[cur_id].first_child };
                    reveal_selected(jv, false);
                }
            } else {
                activate_row(jv, cur_r);
            }
        } else if ui.key_pressed_named("left") {
            if !cur_r.is_more && kind_is_branch(jv.nodes[cur_id].kind) && is_open(jv, cur_id) {
                activate_row(jv, cur_r);
            } else if cur_r.is_more {
                jv.selected = Row { is_more: false, node_id: cur_id };
                reveal_selected(jv, false);
            } else if jv.nodes[cur_id].parent >= 0 {
                jv.selected = Row { is_more: false, node_id: jv.nodes[cur_id].parent };
                reveal_selected(jv, false);
            }
        } else if ui.key_pressed_named("enter") || ui.key_pressed_named("space") {
            activate_row(jv, cur_r);
        }
    }

    // Handle clicks on visible rows and copy actions
    let vis_start = clamp(jv.scroll_top, 0, max(0, jv.visible.len - 1));
    let vis_end = min(jv.visible.len, vis_start + VISIBLE_CAP);
    for vi in vis_start..vis_end {
        let row_item = jv.visible[vi];
        let rid = if row_item.is_more {
            kui_ui::eid_index(kui_ui::eid_child(base, "more"), row_item.node_id)
        } else {
            kui_ui::eid_index(kui_ui::eid_child(base, "node"), row_item.node_id)
        };
        let cv_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy-value"), row_item.node_id);
        let cp_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy-path"), row_item.node_id);
        if ui.was_clicked(cv_id) {
            let ok = kui::clipboard_write(ui, jv.nodes[row_item.node_id].raw_value[..]);
            jv.copied_id = row_item.node_id;
            jv.copied_path = false;
            jv.copied_ok = ok;
            jv.copied_until = now + 1.4;
        } else if ui.was_clicked(cp_id) {
            let ok = kui::clipboard_write(ui, jv.nodes[row_item.node_id].path[..]);
            jv.copied_id = row_item.node_id;
            jv.copied_path = true;
            jv.copied_ok = ok;
            jv.copied_until = now + 1.4;
        } else if ui.was_clicked(rid) {
            ui.set_focus(tree_id);
            activate_row(jv, row_item);
            break;
        }
    }

    // Footer copy-path click
    let footer_cp_id = kui_ui::eid_child(base, "copy-current");
    if ui.was_clicked(footer_cp_id) && !jv.selected.is_more {
        let sid = jv.selected.node_id;
        let ok = kui::clipboard_write(ui, jv.nodes[sid].path[..]);
        jv.copied_id = sid;
        jv.copied_path = true;
        jv.copied_ok = ok;
        jv.copied_until = now + 1.4;
    }

    let fit_w: f32 = min(522.0, max(300.0, ui.viewport_w - 40.0));
    let narrow = fit_w <= 420.0;

    // Toolbar
    var search_box = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h(34.0)
        .pl(10.0)
        .pr(4.0)
        .gap(4.0)
        .rounded(r)
        .bg(p.stage)
        .flex_row()
        .items_center()
        .child(kui::glyph_icon(ui, kui::Glyph.Search, 15.0, p.faint))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .child(render_inline_editor(jv.query, ui, 13.0, p.ink, p.faint))
        );

    if jv.needle.len > 0 {
        let total = jv.matches.len;
        let cnt_s: u8[>..] = if total == 0 { clone_str("0/0") } else { str(jv.match_index + 1, "/", total) };
        search_box = search_box
            .child(kui_ui::text_el(ui, cnt_s[..]).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
            .child(
                kui_ui::div(ui)
                    .id_u64(prev_m_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Previous match", "上一个匹配"))
                    .tab_index(0)
                    .size(26.0)
                    .flex_none()
                    .rounded(r)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if total == 0 { 0.4 } else { 1.0 })
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .child(kui::glyph_icon(ui, kui::Glyph.Up, 14.0, p.secondary))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(next_m_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Next match", "下一个匹配"))
                    .tab_index(0)
                    .size(26.0)
                    .flex_none()
                    .rounded(r)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if total == 0 { 0.4 } else { 1.0 })
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .child(kui::glyph_icon(ui, kui::Glyph.Down, 14.0, p.secondary))
            );
    }

    let toolbar = kui_ui::div(ui)
        .w_full()
        .p(6.0)
        .gap(4.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(search_box)
        .child(kui_ui::div(ui).w(1.0).h(18.0).bg(p.line).flex_none())
        .child(
            kui_ui::div(ui)
                .id_u64(exp_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Expand all", "全部展开"))
                .tab_index(0)
                .size(30.0)
                .flex_none()
                .rounded(r)
                .flex_col()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Up, 10.0, p.secondary))
                .child(kui::glyph_icon(ui, kui::Glyph.Down, 10.0, p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(col_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Collapse all", "全部收起"))
                .tab_index(0)
                .size(30.0)
                .flex_none()
                .rounded(r)
                .flex_col()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Down, 10.0, p.secondary))
                .child(kui::glyph_icon(ui, kui::Glyph.Up, 10.0, p.secondary))
        );

    // Tree body (virtualized window of VISIBLE_CAP rows)
    let cur_vis_start = clamp(jv.scroll_top, 0, max(0, jv.visible.len - 1));
    let cur_vis_end = min(jv.visible.len, cur_vis_start + VISIBLE_CAP);

    var list = kui_ui::div(ui)
        .id_u64(tree_id)
        .role(kgpui::Role.Tree)
        .aria_label(kui::tr(ui, "JSON tree", "JSON 树"))
        .tab_index(0)
        .w_full()
        .p(6.0)
        .flex_col()
        .gap(1.0)
        .focus_ring(p.focus);

    let indent_step: f32 = if narrow { 12.0 } else { 16.0 };

    for vi in cur_vis_start..cur_vis_end {
        let row_item = jv.visible[vi];
        let id = row_item.node_id;
        let is_sel = row_eq(row_item, jv.selected);
        let depth = jv.nodes[id].depth + (if row_item.is_more { 1 } else { 0 });
        let pad_l: f32 = 4.0 + indent_step * min(depth, 12);

        let rid = if row_item.is_more {
            kui_ui::eid_index(kui_ui::eid_child(base, "more"), id)
        } else {
            kui_ui::eid_index(kui_ui::eid_child(base, "node"), id)
        };

        if row_item.is_more {
            let hidden = max(0, jv.nodes[id].child_count - node_limit(jv, id));
            let batch = min(PAGE_SIZE, hidden);
            let cap: u8[>..] = if ui.chinese {
                str("再显示 ", batch, " 项")
            } else {
                str("Show ", batch, " more")
            };
            let hid_s = str(hidden, " ", kui::tr(ui, "hidden", "项未显示"));
            list = list.child(
                kui_ui::div(ui)
                    .id_u64(rid)
                    .role(kgpui::Role.TreeItem)
                    .aria_label(kui::tr(ui, "Show more", "显示更多"))
                    .w_full()
                    .h(ROW_H - 2.0)
                    .pl(pad_l)
                    .pr(6.0)
                    .gap(6.0)
                    .rounded(r)
                    .bg(if is_sel { p.stage } else { kgpui::transparent_black() })
                    .hover_bg(p.hover.opacity(0.65))
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(kui_ui::div(ui).w(14.0).flex_none())
                    .child(kui_ui::text_el(ui, cap[..]).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, hid_s).text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
        } else {
            let branch = kind_is_branch(jv.nodes[id].kind);
            let open_now = is_open(jv, id);
            let p_idx = jv.nodes[id].parent;
            let parent_is_arr = p_idx >= 0 && (match jv.nodes[p_idx].kind { Array => true, _ => false });
            let key_col = if parent_is_arr { p.faint } else { p.ink };
            let is_cur_match = jv.matches.len > 0 && jv.matches[jv.match_index] == id;
            var is_any_match = false;
            if jv.needle.len > 0 {
                for m in 0..jv.matches.len {
                    if jv.matches[m] == id { is_any_match = true; break; }
                }
            }
            let row_bg = if is_cur_match {
                t.tokens.colors.warning.opacity(0.22)
            } else if is_sel {
                p.stage
            } else if is_any_match {
                t.tokens.colors.warning.opacity(0.10)
            } else {
                kgpui::transparent_black()
            };

            var line = kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.TreeItem)
                .aria_label(jv.nodes[id].key[..])
                .w_full()
                .h(ROW_H - 2.0)
                .pl(pad_l)
                .pr(6.0)
                .gap(5.0)
                .rounded(r)
                .bg(row_bg)
                .hover_bg(p.hover.opacity(0.65))
                .flex_row()
                .items_center()
                .cursor_pointer();

            if branch {
                line = line.child(
                    kui_ui::div(ui)
                        .size(14.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::glyph_icon(
                            ui,
                            if open_now { kui::Glyph.Down } else { kui::Glyph.Arrow },
                            12.0,
                            if is_sel { p.ink } else { p.faint }
                        ))
                );
            } else {
                line = line.child(kui_ui::div(ui).size(14.0).flex_none());
            }

            let key_with_colon: u8[>..] = if p_idx >= 0 || !branch {
                str(jv.nodes[id].key[..], ":")
            } else {
                clone_str(jv.nodes[id].key[..])
            };

            var content = kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, key_with_colon[..])
                        .text_size(12.5)
                        .font_mono()
                        .text_color(key_col)
                        .whitespace_nowrap()
                );

            if !branch || !open_now {
                let val_col = match jv.nodes[id].kind {
                    String => p.success,
                    Number => t.tokens.colors.accent,
                    Boolean => t.tokens.colors.warning,
                    _ => p.faint,
                };
                content = content.child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, jv.nodes[id].value[..])
                                .text_size(12.5)
                                .font_mono()
                                .text_color(val_col)
                                .truncate()
                        )
                );
            }

            if branch {
                let cnt_lbl = count_label(ui, jv.nodes[id]);
                content = content.child(
                    kui_ui::text_el(ui, cnt_lbl[..])
                        .text_size(11.5)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                );
            }

            line = line.child(content);

            if is_sel {
                let cv_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy-value"), id);
                let cp_id = kui_ui::eid_index(kui_ui::eid_child(base, "copy-path"), id);
                let val_copied = now < jv.copied_until && jv.copied_id == id && !jv.copied_path;
                let path_copied = now < jv.copied_until && jv.copied_id == id && jv.copied_path;
                line = line.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(cv_id)
                                .role(kgpui::Role.Button)
                                .aria_label(if val_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy value", "复制值") })
                                .size(24.0)
                                .rounded(r)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .hover_bg(p.hover)
                                .child(kui::glyph_icon(
                                    ui,
                                    if val_copied { kui::Glyph.Check } else { kui::Glyph.Copy },
                                    13.0,
                                    if val_copied { p.success } else { p.secondary }
                                ))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(cp_id)
                                .role(kgpui::Role.Button)
                                .aria_label(if path_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy path", "复制路径") })
                                .size(24.0)
                                .rounded(r)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .hover_bg(p.hover)
                                .child(kui::glyph_icon(
                                    ui,
                                    if path_copied { kui::Glyph.Check } else { kui::Glyph.Link },
                                    13.0,
                                    if path_copied { p.success } else { p.secondary }
                                ))
                        )
                );
            }

            list = list.child(line);
        }
    }

    // Footer with path, type/count detail, scroll controls if > VISIBLE_CAP, and copy path button
    let sel_id = jv.selected.node_id;
    let is_more_sel = jv.selected.is_more;
    let detail: u8[>..] = if is_more_sel {
        clone_str(kui::tr(ui, "page", "分页"))
    } else if kind_is_branch(jv.nodes[sel_id].kind) {
        let cl = count_label(ui, jv.nodes[sel_id]);
        str(kind_name(jv.nodes[sel_id].kind), ", ", cl[..])
    } else {
        clone_str(kind_name(jv.nodes[sel_id].kind))
    };

    var footer = kui_ui::div(ui)
        .w_full()
        .pl(12.0)
        .pr(6.0)
        .py_pad(6.0)
        .gap(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .child(
                    kui_ui::text_el(ui, jv.nodes[sel_id].path[..])
                        .text_size(12.0)
                        .font_mono()
                        .text_color(p.secondary)
                        .truncate()
                )
        );

    if jv.visible.len > VISIBLE_CAP {
        footer = footer
            .child(
                kui_ui::div(ui)
                    .id_u64(pg_up_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Scroll up", "向上滚动"))
                    .size(24.0)
                    .flex_none()
                    .rounded(r)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if jv.scroll_top == 0 { 0.35 } else { 1.0 })
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .child(kui::glyph_icon(ui, kui::Glyph.Up, 12.0, p.secondary))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(pg_dn_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Scroll down", "向下滚动"))
                    .size(24.0)
                    .flex_none()
                    .rounded(r)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if jv.scroll_top >= max_scroll { 0.35 } else { 1.0 })
                    .cursor_pointer()
                    .hover_bg(p.hover)
                    .child(kui::glyph_icon(ui, kui::Glyph.Down, 12.0, p.secondary))
            );
    }

    if !narrow {
        footer = footer.child(
            kui_ui::text_el(ui, detail[..])
                .text_size(12.0)
                .text_color(p.faint)
                .whitespace_nowrap()
        );
    }
    if !is_more_sel {
        let f_copied = now < jv.copied_until && jv.copied_id == sel_id && jv.copied_path;
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(footer_cp_id)
                .role(kgpui::Role.Button)
                .aria_label(if f_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy path", "复制路径") })
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(r)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(
                    ui,
                    if f_copied { kui::Glyph.Check } else { kui::Glyph.Copy },
                    14.0,
                    if f_copied { p.success } else { p.secondary }
                ))
        );
    }

    let card = kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(toolbar)
        .child(list)
        .child(footer);

    // Upstream family_story/navigation.rs header + hint wrapper
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w(fit_w)
                .px_pad(4.0)
                .gap(8.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "GET").text_size(12.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, "/v1/orders/ord_8Kd2Q7")
                                .text_size(12.0)
                                .font_mono()
                                .text_color(p.secondary)
                                .truncate()
                        )
                )
                .child(kui_ui::div(ui).size(5.0).rounded_full().bg(p.success).flex_none())
                .child(kui_ui::text_el(ui, "200").text_size(12.0).text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "84 ms").text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(card)
        .child(
            kui_ui::div(ui)
                .w(fit_w)
                .px_pad(4.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Try searching for refund, then use the arrow keys",
                            "试试搜索 refund，然后用方向键浏览"
                        )
                    )
                        .text_size(12.0)
                        .text_color(p.secondary)
                )
        )
}

var g_jv: JsonViewer = JsonViewer {
    id_str: "demo-json-viewer",
    nodes: [],
    open: [],
    pages: [],
    search_pages: [],
    search_closed: [],
    query: kui::Editor { id: 0, .. },
    needle: [],
    matches: [],
    match_index: 0,
    selected: Row { is_more: false, node_id: 0 },
    visible: [],
    scroll_top: 0,
    copied_id: -1,
    copied_path: false,
    copied_ok: true,
    copied_until: 0.0,
    max_height: 380.0,
};
var g_jv_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_jv_init {
        init_viewer(g_jv, "demo-json-viewer");
        g_jv_init = true;
    }
    render(g_jv, ui)
}
