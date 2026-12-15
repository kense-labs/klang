// KUI Pure-K Live Interactive Preview & Static Site Server (`kui-web-server`).
// Serves:
//   - All static files from `<root>/website/dist/` (exact MIME types, index.html resolution)
//   - `POST /api/story` — Live stateful pure-K KUI engine endpoint accepting real mouse/wheel/keyboard
//     events, theme/accent/locale updates, and returning live `DrawList` JSON in <1ms!

import std;
import os;
import net;
import json;
import kgpui from "../../vendor/kgpui";
import kgpui.browser;
import kui from "../../registry";
import kui.engine.color;
import kui.engine.text;
import kui.engine.style;
import kui.engine.state;
import kui.engine.layout;
import kui.engine.draw;
import kui.engine.wasm_bridge;
import kui.foundation.theme;
import kui.foundation.init;
import kui.components.mod;
import kui_story from "../story";
import kui_story.host;

fn parse_i64_str(s: const u8[:], fallback: i64) -> i64 {
    if s.len == 0 { return fallback; }
    var neg = false;
    var i: i64 = 0;
    if s[0] == '-' { neg = true; i = 1; }
    if i >= s.len { return fallback; }
    var v: i64 = 0;
    while i < s.len {
        let ch = s[i];
        if ch < '0' || ch > '9' { return fallback; }
        v = v * 10 + (ch - '0');
        i += 1;
    }
    if neg { -v } else { v }
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    s[s.len - suf.len..s.len] == suf
}

fn mime_for(path: const u8[:]) -> const u8[:] {
    if ends_with(path, ".html") { return "text/html; charset=utf-8"; }
    if ends_with(path, ".css") { return "text/css; charset=utf-8"; }
    if ends_with(path, ".js") || ends_with(path, ".mjs") { return "application/javascript; charset=utf-8"; }
    if ends_with(path, ".json") { return "application/json; charset=utf-8"; }
    if ends_with(path, ".svg") { return "image/svg+xml"; }
    if ends_with(path, ".png") { return "image/png"; }
    if ends_with(path, ".jpg") || ends_with(path, ".jpeg") { return "image/jpeg"; }
    if ends_with(path, ".webp") { return "image/webp"; }
    if ends_with(path, ".ico") { return "image/x-icon"; }
    if ends_with(path, ".ttf") { return "font/ttf"; }
    if ends_with(path, ".woff2") { return "font/woff2"; }
    if ends_with(path, ".wasm") { return "application/wasm"; }
    if ends_with(path, ".txt") || ends_with(path, ".md") { return "text/plain; charset=utf-8"; }
    "application/octet-stream"
}

fn write_all(conn: i64, data: const u8[:]) {
    var off: i64 = 0;
    while off < data.len {
        let n = net::write(conn, data[off..data.len]);
        if n <= 0 { return; }
        off += n;
    }
}

fn send_response(conn: i64, status: const u8[:], content_type: const u8[:], body: const u8[:], extra_headers: const u8[:] = "") {
    let hdr = str(
        "HTTP/1.1 ", status, "\r\n",
        "Content-Type: ", content_type, "\r\n",
        "Content-Length: ", body.len, "\r\n",
        "Cache-Control: no-cache\r\n",
        extra_headers,
        "Connection: close\r\n\r\n"
    );
    write_all(conn, hdr);
    if body.len > 0 { write_all(conn, body); }
}

fn find_header_end(buf: const u8[:]) -> i64 {
    if buf.len < 4 { return -1; }
    for i in 0..(buf.len - 3) {
        if buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n' {
            return i + 4;
        }
    }
    -1
}

fn ascii_lower_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

fn parse_content_length(hdrs: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < hdrs.len {
        var eol = i;
        while eol < hdrs.len && hdrs[eol] != '\r' && hdrs[eol] != '\n' { eol += 1; }
        let line = hdrs[i..eol];
        var colon: i64 = -1;
        for k in 0..line.len {
            if line[k] == ':' { colon = k; break; }
        }
        if colon > 0 && ascii_lower_eq(line[0..colon], "content-length") {
            var vstart = colon + 1;
            while vstart < line.len && (line[vstart] == ' ' || line[vstart] == '\t') { vstart += 1; }
            return parse_i64_str(line[vstart..line.len], 0);
        }
        i = eol;
        while i < hdrs.len && (hdrs[i] == '\r' || hdrs[i] == '\n') { i += 1; }
    }
    0
}

fn url_decode_path(raw: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i: i64 = 0;
    while i < raw.len {
        let ch = raw[i];
        if ch == '?' || ch == '#' { break; }
        if ch == '%' && i + 2 < raw.len {
            let h1 = raw[i + 1];
            let h2 = raw[i + 2];
            var v1: i64 = -1;
            var v2: i64 = -1;
            if h1 >= '0' && h1 <= '9' { v1 = h1 - '0'; }
            else if h1 >= 'a' && h1 <= 'f' { v1 = h1 - 'a' + 10; }
            else if h1 >= 'A' && h1 <= 'F' { v1 = h1 - 'A' + 10; }
            if h2 >= '0' && h2 <= '9' { v2 = h2 - '0'; }
            else if h2 >= 'a' && h2 <= 'f' { v2 = h2 - 'a' + 10; }
            else if h2 >= 'A' && h2 <= 'F' { v2 = h2 - 'A' + 10; }
            if v1 >= 0 && v2 >= 0 {
                out.push(((v1 << 4) | v2) as! u8);
                i += 3;
                continue;
            }
        }
        out.push(ch);
        i += 1;
    }
    out
}

fn has_dotdot(path: const u8[:]) -> bool {
    var i: i64 = 0;
    while i + 1 < path.len {
        if path[i] == '.' && path[i + 1] == '.' { return true; }
        i += 1;
    }
    false
}

fn j_str(obj: json::Node?, key: const u8[:], fallback: const u8[:]) -> const u8[:] {
    let n .= json::member(obj, key);
    let s, ok = json::as_string(n);
    if ok { s } else { fallback }
}

fn j_bool(obj: json::Node?, key: const u8[:], fallback: bool) -> bool {
    let n .= json::member(obj, key);
    let b, ok = json::as_bool(n);
    if ok { b } else { fallback }
}

fn j_f32(obj: json::Node?, key: const u8[:], fallback: f32) -> f32 {
    let n .= json::member(obj, key);
    let v, ok = json::as_f64(n);
    if ok { return v as f32; }
    let vi, oki = json::as_i64(n);
    if oki { return vi; }
    fallback
}

fn j_i32(obj: json::Node?, key: const u8[:], fallback: i32) -> i32 {
    let n .= json::member(obj, key);
    let v, ok = json::as_i64(n);
    if ok { return v as! i32; }
    fallback
}

struct SessionMeta {
    sid: u8[..64] = [],
    story: u8[..64] = [],
    last_used: i64 = 0,
}

fn copy_capped64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 64);
    for i in 0..n { dst.push(src[i]); }
}

fn pick_session(meta: SessionMeta[24]&, sid: const u8[:], tick: i64) -> i64, bool {
    let slen = min(sid.len, 64);
    let skey = sid[0..slen];
    for i in 0..24 {
        if meta[i].sid.len > 0 && meta[i].sid[..] == skey {
            meta[i].last_used = tick;
            return i, false;
        }
    }
    for i in 0..24 {
        if meta[i].sid.len == 0 {
            copy_capped64(meta[i].sid, skey);
            meta[i].story.resize(0);
            meta[i].last_used = tick;
            return i, true;
        }
    }
    var oldest: i64 = 0;
    for i in 1..24 {
        if meta[i].last_used < meta[oldest].last_used {
            oldest = i;
        }
    }
    copy_capped64(meta[oldest].sid, skey);
    meta[oldest].story.resize(0);
    meta[oldest].last_used = tick;
    return oldest, true;
}

fn normalize_key_name(raw: const u8[:]) -> const u8[:] {
    if raw == "Enter" { return "Return"; }
    if raw == "ArrowLeft" { return "Left"; }
    if raw == "ArrowRight" { return "Right"; }
    if raw == "ArrowUp" { return "Up"; }
    if raw == "ArrowDown" { return "Down"; }
    if raw == " " { return "Space"; }
    raw
}

fn handle_api_story(
    conn: i64,
    root_j: json::Node?,
    evicted: bool,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    last_story: u8[..64]&,
    slot: i64,
) {
    let story_owned = str(kui_story::story_key(j_str(root_j, "story", "gallery")));
    let req_w = max(240.0, min(2400.0, j_f32(root_j, "w", 960.0)));
    let req_h = max(180.0, min(1600.0, j_f32(root_j, "h", 540.0)));
    let gallery = story_owned == "gallery";
    let editable = story_owned == "inbox" || story_owned == "agent-activity" || story_owned == "agent-tasks" || story_owned == "agent-tool-calls" || story_owned == "input" || story_owned == "textarea" || story_owned == "search-field" || story_owned == "password-field" || story_owned == "password-strength";
    let w, scene_height = kui_story::preview_size(story_owned, req_w, req_h);
    // The standalone ButtonGallery fills its own viewport (760×360 on export).
    // The account sheet is attached to the visible viewport, not the scrollable story.
    let h = if gallery || story_owned == "user-menu" { req_h } else { scene_height };
    let dark = j_bool(root_j, "dark", false);
    let zh = j_bool(root_j, "zh", true);
    let accent = j_str(root_j, "accent", "neutral");
    let motion_str = j_str(root_j, "motion", "on");
    let reduced_motion = motion_str == "off";
    let reset = j_bool(root_j, "reset", false) || evicted;

    if reset {
        ui.states.clear();
        ui.text_states.clear();
        ui.root_node = -1;
        ui.kg_state = kgpui::State { .. };
        ui.hovered_eid = 0;
        ui.pressed_eid = 0;
        ui.dragging_eid = 0;
        ui.focused_eid = 0;
        ui.focus_visible = false;
        ui.mouse_down_left = false;
        ui.mouse_down_right = false;
        ui.clear_events();
    }

    kui::reset_theme();
    kui::init(ui);
    if dark { kui::theme_global_mut().set_mode(kui::ThemeMode.Dark); }
    if accent.len > 0 { kui::theme_global_mut().set_accent(kui::accent_by_name(accent)); }
    kui::theme_global_mut().reduced_motion = reduced_motion;
    kui::sync_theme_to_ui(ui);
    ui.chinese = zh;
    ui.preview_slot = slot;
    ui.appearance_request = "";
    ui.account_compact = -1;
    ui.account_appearance = -1;
    if story_owned == "user-menu" {
        ui.account_compact = if j_bool(root_j,"accountCompact",w < 640.0) { 1 } else { 0 };
        let mode = j_str(root_j,"accountAppearance","");
        if mode.len > 0 { ui.account_appearance = if mode == "light" { 0 } else if mode == "dark" { 1 } else { 2 }; }
    }
    ui.theme_hosted = kui_story::is_theme_story(story_owned) && j_bool(root_j,"themeHost",false);
    ui.theme_request = "";
    ui.theme_transition = "";
    ui.theme_intent = if ui.theme_hosted {
        if j_bool(root_j,"intentDark",dark) { "dark" } else { "light" }
    } else { "" };
    ui.system_dark = j_bool(root_j, "systemDark", dark);
    ui.clipboard_async = true;
    ui.clipboard_pending = false;

    // Ensure previous frame bounds match this story before dispatching pointer events
    let story_changed = last_story[..] != story_owned[..];
    if story_changed || ui.root_node < 0 || reset {
        copy_capped64(last_story, story_owned);
        if story_changed {
            ui.states.clear();
            ui.text_states.clear();
            ui.kg_state = kgpui::State { .. };
            ui.hovered_eid = 0;
            ui.pressed_eid = 0;
            ui.dragging_eid = 0;
            ui.focused_eid = 0;
            ui.focus_visible = false;
            ui.mouse_down_left = false;
            ui.mouse_down_right = false;
            ui.clear_events();
        }
    }

    if reset || story_changed {
        ui.key_press_eid = 0;
        ui.clipboard_owner = 0;
        ui.clipboard_buf.resize(0);
    }
    var host = kui_story::story_host_new(story_owned, false);
    let gallery_id = kui_ui::eid_hash("gallery:clicks");
    if gallery { host.gallery.clicks = ui.state_of(gallery_id).int_val; }
    if story_changed || ui.root_node < 0 || reset {
        ui.clear_events();
        ui.begin_frame(w, h, 1.0);
        let root0 = host.render_story(ui);
        kui_ui::finish_frame(ui, dl, root0.idx);
        ui.clear_events();
    }

    // Ingest events array from browser
    var had_events = false;
    var leave = false;
    var backwards = false;
    let embedded = j_bool(root_j, "embedded", false);
    var needs_settle = false;
    // A click may focus an editor, a key may close it. Apply each transition
    // before routing later input from the same browser request. Adjacent
    // text events can still be consumed as a single UTF-8 edit.
    var pending_action = false;
    var pending_text = false;
    var pending_down = false;
    var breaks: i64[>..] = [];
    let evs .= json::member(root_j, "events");
    if evs {
        var e .= evs.first;
        while e {
            let kind = j_str(e, "type", "");
            let press = kind == "mousedown" || kind == "click" || kind == "keydown";
            // A press and the drag it starts may arrive together. Render the
            // pressed item once before hit-testing the destination.
            let drag_start = pending_down && (kind == "mousemove" || kind == "mouseup");
            let shortcut = (story_owned == "inbox" || story_owned == "agent-activity" || story_owned == "agent-tasks" || story_owned == "agent-tool-calls" || story_owned == "kanban" || story_owned == "workflow-builder") && pending_text && kind == "text";
            if drag_start || shortcut || (press && (pending_action || pending_text)) || (kind == "text" && pending_action) {
                if ui.events.len > 0 && (breaks.len == 0 || breaks[breaks.len-1] != ui.events.len) {
                    breaks.push(ui.events.len);
                }
                pending_action = false;
                pending_text = false;
            }
            pending_down = kind == "mousedown" && (story_owned == "kanban" || story_owned == "task-board" || story_owned == "workflow-builder" || story_owned == "swipe-actions" || story_owned == "user-menu" || story_owned == "agent-tool-calls" || editable);
            if kind == "mouseup" || kind == "click" || kind == "keydown" { pending_action = true; }
            if kind == "text" { pending_text = true; }
            let ex = j_f32(e, "x", 0.0);
            let ey = j_f32(e, "y", 0.0);
            let time_ms = j_f32(e,"time", -1.0);
            let cancelled = j_bool(e,"cancelled",false);
            if kind == "mousemove" {
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ex, y: ey, time_ms: time_ms, cancelled: cancelled, .. }, "");
                had_events = true;
            } else if kind == "mouseleave" {
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: -9999.0, y: -9999.0, .. }, "");
                ui.hovered_eid = 0;
                had_events = true;
            } else if kind == "mousedown" {
                let btn = j_i32(e, "button", 1);
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ex, y: ey, time_ms: time_ms, cancelled: cancelled, .. }, "");
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: ex, y: ey, button: btn, clicks: j_i32(e,"clicks",1), time_ms: time_ms, cancelled: cancelled, shift:j_bool(e,"shift",false), .. }, "");
                had_events = true;
            } else if kind == "mouseup" {
                let btn = j_i32(e, "button", 1);
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ex, y: ey, time_ms: time_ms, cancelled: cancelled, .. }, "");
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: ex, y: ey, button: btn, clicks: j_i32(e,"clicks",1), time_ms: time_ms, cancelled: cancelled, .. }, "");
                had_events = true;
                needs_settle = true;
            } else if kind == "click" {
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ex, y: ey, .. }, "");
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: ex, y: ey, button: 1, clicks: 1, .. }, "");
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: ex, y: ey, button: 1, clicks: 1, .. }, "");
                had_events = true;
                needs_settle = true;
            } else if kind == "wheel" {
                let dx = j_f32(e, "dx", 0.0);
                let dy = j_f32(e, "dy", 0.0);
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ex, y: ey, .. }, "");
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseWheel, x: ex, y: ey, dx: dx, dy: dy, ctrl: j_bool(e,"ctrl",false), meta: j_bool(e,"meta",false), .. }, "");
                had_events = true;
            } else if kind == "copy-result" {
                ui.clipboard_result = if j_bool(e, "ok", false) { 1 } else { -1 };
                needs_settle = true;
            } else if kind == "keyup" {
                ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyUp, .. }, normalize_key_name(j_str(e, "key", "")));
                had_events = true;
            } else if kind == "keydown" {
                let key = normalize_key_name(j_str(e, "key", ""));
                let sh = j_bool(e, "shift", false);
                // FamilyStory's edge focus handles return Tab traversal to the document.
                let count = ui.tab_stops.len;
                let anchor = if ui.tab_anchor != 0 { ui.tab_anchor } else { ui.focused_eid };
                if embedded && key == "Tab" && (count == 0 ||
                    anchor == ui.tab_stops[if sh { 0 } else { count - 1 }]) {
                    ui.clear_focus();
                    ui.key_press_eid = 0;
                    if ui.tab_anchor != 0 {
                        ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, shift: sh, .. }, key);
                        had_events = true;
                    }
                    leave = true;
                    backwards = sh;
                } else {
                    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, shift: sh,
                        ctrl: j_bool(e, "ctrl", false), alt: j_bool(e, "alt", false), meta: j_bool(e, "meta", false), .. }, key);
                    had_events = true;
                }
                needs_settle = true;
            } else if kind == "text" {
                let txt = j_str(e, "text", "");
                if txt.len > 0 {
                    let cp0, nxt0 = kui_ui::utf8_next(txt, 0);
                    if nxt0 == txt.len {
                        ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: cp0, shift: j_bool(e, "shift", false), .. }, txt);
                    } else if editable {
                        ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, .. }, txt);
                    } else {
                        var offset: i64 = 0;
                        while offset < txt.len {
                            let cp, next = kui_ui::utf8_next(txt, offset);
                            ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: cp, shift: j_bool(e, "shift", false), .. }, txt[offset..next]);
                            offset = next;
                        }
                    }
                    had_events = true;
                    needs_settle = true;
                }
            }
            e .= e.next;
        }
    }

    if breaks.len > 0 && ui.root_node >= 0 {
        // Keep offsets into event_keys valid until the last batch is consumed.
        var pending: kui_ui::UiEvent[>..] = [];
        pending.append(ui.events);
        var start = 0;
        for stop in breaks {
            ui.events.clear();
            ui.events.append(pending[start..stop]);
            kui_ui::dispatch_events(ui);
            ui.begin_frame(w,h,1.0);
            let intermediate = host.render_story(ui);
            kui_ui::finish_frame(ui,dl,intermediate.idx);
            ui.events_dispatched = false;
            start = stop;
        }
        ui.events.clear();
        ui.events.append(pending[start..]);
    }

    if had_events && ui.root_node >= 0 {
        kui_ui::dispatch_events(ui);
    }

    ui.begin_frame(w, h, 1.0);
    let root1 = host.render_story(ui);
    if leave { ui.clear_focus(); }
    let anim1 = ui.needs_redraw;
    kui_ui::finish_frame(ui, dl, root1.idx);
    ui.clear_events();

    // If a click/key mutated component state, run one immediate settle frame so updated visuals reflect cleanly
    var anim2 = false;
    if needs_settle {
        ui.begin_frame(w, h, 1.0);
        let root2 = host.render_story(ui);
        anim2 = ui.needs_redraw;
        kui_ui::finish_frame(ui, dl, root2.idx);
        ui.clear_events();
    }

    if gallery { ui.state_of(gallery_id).int_val = host.gallery.clicks; }
    var eff_cursor = ui.active_cursor;
    if eff_cursor == kgpui::CursorStyle.Arrow && ui.hovered_eid != 0 {
        for n in ui.nodes {
            if n.eid == ui.hovered_eid && n.style.cursor != kgpui::CursorStyle.Arrow {
                eff_cursor = n.style.cursor;
                break;
            }
        }
    }

    var frame_json: u8[>..] = [];
    kui_ui::drawlist_to_json(dl, frame_json);

    let animating = anim1 || anim2 || ui.needs_redraw;

    var resp: u8[>..] = [];
    resp.append("{\"cursor\":");
    let cursor_name = if eff_cursor == kgpui::CursorStyle.PointingHand { "pointer" }
        else if eff_cursor == kgpui::CursorStyle.IBeam { "text" }
        else if eff_cursor == kgpui::CursorStyle.ResizeUpDown || eff_cursor == kgpui::CursorStyle.ResizeRow { "ns-resize" }
        else if eff_cursor == kgpui::CursorStyle.ResizeLeftRight { "ew-resize" }
        else { "default" };
    json::format_string(resp,cursor_name);
    // Workspaces may have an editor in both the page and inspector. Report the focused/active editor automatically.
    var candidate: i64 = -1;
    for i in 0..ui.nodes.len {
        let node = ui.nodes[i];
        if node.eid == 0 || !node.style.has_explicit_role { continue; }
        let role = node.style.role;
        if role != kgpui::Role.TextInput && role != kgpui::Role.MultilineTextInput && role != kgpui::Role.SearchInput { continue; }
        if candidate < 0 || ui.is_focused(node.eid) { candidate = i; }
        if ui.is_focused(node.eid) { break; }
    }
    if candidate >= 0 {
        let node = ui.nodes[candidate];
        let b = ui.bounds_of(node.eid);
        format(resp,",\"editor\":{\"x\":",b.origin.x,",\"y\":",b.origin.y,",\"w\":",b.size.width,",\"h\":",b.size.height,
            ",\"focused\":",if ui.is_focused(node.eid) { "true" } else { "false" },",\"label\":");
        json::format_string(resp,ui.node_str(node.aria_offset,node.aria_len));
        resp.push('}');
    }
    resp.append(",\"animating\":");
    resp.append(if animating { "true" } else { "false" });
    if leave {
        resp.append(",\"leave\":");
        resp.append(if backwards { "true" } else { "false" });
    }
    if ui.appearance_request.len > 0 {
        resp.append(",\"preference\":");
        json::format_string(resp, ui.appearance_request);
    }
    if gallery && ui.reduced_motion != reduced_motion {
        resp.append(",\"motionChange\":");
        resp.append(if ui.reduced_motion { "\"off\"" } else { "\"on\"" });
    }
    if ui.theme_hosted {
        let b = ui.bounds_of(kui_ui::eid_hash(story_owned));
        format(resp,",\"themeTarget\":{\"x\":",b.origin.x,",\"y\":",b.origin.y,",\"w\":",b.size.width,
            ",\"h\":",b.size.height,",\"radius\":",kui::surface_radius(),",\"mode\":");
        json::format_string(resp,ui.theme_transition);
        resp.push('}');
        if ui.theme_request.len > 0 {
            resp.append(",\"themeChange\":");
            json::format_string(resp,ui.theme_request);
        }
    } else if ui.appearance_request.len > 0 || (ui.dark_mode != dark && (gallery || kui_story::is_theme_story(story_owned))) {
        resp.append(",\"themeChange\":");
        resp.append(if ui.dark_mode { "\"dark\"" } else { "\"light\"" });
    }
    if ui.clipboard_pending {
        resp.append(",\"clipboard\":");
        json::format_string(resp, ui.clipboard_buf);
    }
    resp.append(",\"frame\":");
    resp.append(frame_json);
    resp.push('}');

    send_response(conn, "200 OK", "application/json; charset=utf-8", resp, "Access-Control-Allow-Origin: *\r\n");
}

fn handle_static(conn: i64, dist_dir: const u8[:], req_path: const u8[:]) {
    let clean = url_decode_path(req_path);
    if has_dotdot(clean) {
        send_response(conn, "403 Forbidden", "text/plain", "Forbidden");
        return;
    }

    var fs_path: u8[>..] = [];
    fs_path.append(dist_dir);
    if clean.len == 0 || clean[0] != '/' { fs_path.push('/'); }
    fs_path.append(clean);

    if is_dir(fs_path) {
        if clean.len > 0 && clean[clean.len - 1] != '/' {
            let loc = str("Location: ", clean, "/\r\n");
            send_response(conn, "301 Moved Permanently", "text/plain", "", loc);
            return;
        }
        if fs_path[fs_path.len - 1] != '/' { fs_path.push('/'); }
        fs_path.append("index.html");
    }

    var data: u8[>..] = [];
    if !read_file(fs_path, data) {
        send_response(conn, "404 Not Found", "text/plain; charset=utf-8", str("Not Found: ", clean));
        return;
    }

    send_response(conn, "200 OK", mime_for(fs_path), data);
}

fn main() {
    let argv = args();
    var root_dir: const u8[:] = ".";
    var port: i32 = 4173;
    var i: i64 = 1;
    while i < argv.len {
        if argv[i] == "--root" && i + 1 < argv.len {
            root_dir = argv[i + 1];
            i += 2;
        } else if argv[i] == "--port" && i + 1 < argv.len {
            port = parse_i64_str(argv[i + 1], 4173) as! i32;
            i += 2;
        } else {
            i += 1;
        }
    }

    let dist_dir = str(root_dir, "/website/dist");
    let listener = net::listen_tcp("127.0.0.1", port);
    if listener <= 0 {
        write_stderr(str("error: failed to bind 127.0.0.1:", port, "\n"));
        exit(1);
    }

    write_stdout(str("KUI pure-K live server listening on http://127.0.0.1:", port, " (dist=", dist_dir, ")\n"));

    var meta: SessionMeta[24] = [SessionMeta { .. }; 24];
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var ui2 = kui_ui::Ui { .. };
    var ui3 = kui_ui::Ui { .. };
    var ui4 = kui_ui::Ui { .. };
    var ui5 = kui_ui::Ui { .. };
    var ui6 = kui_ui::Ui { .. };
    var ui7 = kui_ui::Ui { .. };
    var ui8 = kui_ui::Ui { .. };
    var ui9 = kui_ui::Ui { .. };
    var ui10 = kui_ui::Ui { .. };
    var ui11 = kui_ui::Ui { .. };
    var ui12 = kui_ui::Ui { .. };
    var ui13 = kui_ui::Ui { .. };
    var ui14 = kui_ui::Ui { .. };
    var ui15 = kui_ui::Ui { .. };
    var ui16 = kui_ui::Ui { .. };
    var ui17 = kui_ui::Ui { .. };
    var ui18 = kui_ui::Ui { .. };
    var ui19 = kui_ui::Ui { .. };
    var ui20 = kui_ui::Ui { .. };
    var ui21 = kui_ui::Ui { .. };
    var ui22 = kui_ui::Ui { .. };
    var ui23 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    var tick: i64 = 0;

    while true {
        let conn = net::accept(listener, -1);
        if conn <= 0 { continue; }
        let _ = net::set_timeout(conn, 2500, 2500);

        var req: u8[>..] = [];
        var hdr_end: i64 = -1;
        var content_len: i64 = 0;

        while req.len < 524288 {
            let n = net::read(conn, req, 65536);
            if n <= 0 { break; }
            if hdr_end < 0 {
                hdr_end = find_header_end(req);
                if hdr_end >= 0 {
                    content_len = parse_content_length(req[0..hdr_end]);
                }
            }
            if hdr_end >= 0 && req.len >= hdr_end + content_len { break; }
        }

        if hdr_end > 0 {
            // Parse request line: METHOD PATH HTTP/1.1
            var sp1: i64 = -1;
            var sp2: i64 = -1;
            for k in 0..hdr_end {
                if req[k] == ' ' {
                    if sp1 < 0 { sp1 = k; }
                    else if sp2 < 0 { sp2 = k; break; }
                } else if req[k] == '\r' || req[k] == '\n' {
                    break;
                }
            }
            if sp1 > 0 && sp2 > sp1 {
                let method = req[0..sp1];
                let path = req[(sp1 + 1)..sp2];
                if method == "OPTIONS" {
                    send_response(conn, "204 No Content", "text/plain", "", "Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\n");
                } else if method == "POST" && path == "/api/story" {
                    let body = if hdr_end < req.len { req[hdr_end..req.len] } else { "" };
                    tick += 1;
                    var jnodes: json::Node[>..] = [];
                    var jdec: u8[>..] = [];
                    let rj, jerr = json::parse(body, jnodes, jdec);
                    if jerr.len > 0 || !rj {
                        send_response(conn, "400 Bad Request", "application/json", "{\"error\":\"invalid json\"}");
                    } else {
                        let st_name = j_str(rj, "story", "gallery");
                        let sid_raw = j_str(rj, "sid", "");
                        let sid_key = if sid_raw.len > 0 { str(sid_raw) } else { str("default:", st_name) };
                        let slot, evicted = pick_session(meta, sid_key, tick);
                        if slot == 0 { handle_api_story(conn, rj, evicted, ui0, dl, meta[0].story, slot); }
                        else if slot == 1 { handle_api_story(conn, rj, evicted, ui1, dl, meta[1].story, slot); }
                        else if slot == 2 { handle_api_story(conn, rj, evicted, ui2, dl, meta[2].story, slot); }
                        else if slot == 3 { handle_api_story(conn, rj, evicted, ui3, dl, meta[3].story, slot); }
                        else if slot == 4 { handle_api_story(conn, rj, evicted, ui4, dl, meta[4].story, slot); }
                        else if slot == 5 { handle_api_story(conn, rj, evicted, ui5, dl, meta[5].story, slot); }
                        else if slot == 6 { handle_api_story(conn, rj, evicted, ui6, dl, meta[6].story, slot); }
                        else if slot == 7 { handle_api_story(conn, rj, evicted, ui7, dl, meta[7].story, slot); }
                        else if slot == 8 { handle_api_story(conn, rj, evicted, ui8, dl, meta[8].story, slot); }
                        else if slot == 9 { handle_api_story(conn, rj, evicted, ui9, dl, meta[9].story, slot); }
                        else if slot == 10 { handle_api_story(conn, rj, evicted, ui10, dl, meta[10].story, slot); }
                        else if slot == 11 { handle_api_story(conn, rj, evicted, ui11, dl, meta[11].story, slot); }
                        else if slot == 12 { handle_api_story(conn, rj, evicted, ui12, dl, meta[12].story, slot); }
                        else if slot == 13 { handle_api_story(conn, rj, evicted, ui13, dl, meta[13].story, slot); }
                        else if slot == 14 { handle_api_story(conn, rj, evicted, ui14, dl, meta[14].story, slot); }
                        else if slot == 15 { handle_api_story(conn, rj, evicted, ui15, dl, meta[15].story, slot); }
                        else if slot == 16 { handle_api_story(conn, rj, evicted, ui16, dl, meta[16].story, slot); }
                        else if slot == 17 { handle_api_story(conn, rj, evicted, ui17, dl, meta[17].story, slot); }
                        else if slot == 18 { handle_api_story(conn, rj, evicted, ui18, dl, meta[18].story, slot); }
                        else if slot == 19 { handle_api_story(conn, rj, evicted, ui19, dl, meta[19].story, slot); }
                        else if slot == 20 { handle_api_story(conn, rj, evicted, ui20, dl, meta[20].story, slot); }
                        else if slot == 21 { handle_api_story(conn, rj, evicted, ui21, dl, meta[21].story, slot); }
                        else if slot == 22 { handle_api_story(conn, rj, evicted, ui22, dl, meta[22].story, slot); }
                        else { handle_api_story(conn, rj, evicted, ui23, dl, meta[23].story, slot); }
                    }
                } else if method == "GET" || method == "HEAD" {
                    handle_static(conn, dist_dir, path);
                } else {
                    send_response(conn, "405 Method Not Allowed", "text/plain", "Method Not Allowed");
                }
            }
        }
        net::close(conn);
    }
}
