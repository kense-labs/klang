// PacketDissector — Layered protocol frame inspector with protocol/error filters,
// redaction markers, and canonical 16-byte hex/ASCII wire dump.
// 1:1 source-level pure-K port of KUI registry/src/components/packet_dissector.rs
// and apps/story/src/extra_story/observability.rs.

namespace kui_packet_dissector;

import std;
import math;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

// --- Public Data Types & Events (1:1 Rust Parity) ---

// Direction of a captured network or IPC frame.
enum FrameDirection {
    Outbound,
    Inbound,
}

fn symbol(d: FrameDirection) -> const u8[:] {
    match d {
        Outbound => "TX →",
        Inbound => "RX ←",
    }
}

fn dir_symbol(d: FrameDirection) -> const u8[:] {
    symbol(d)
}

// Single key-value field within a decoded protocol layer.
struct ProtocolField {
    key: u8[..48] = [],
    value: u8[..128] = [],
    redacted: bool = false,
}

// One protocol layer decoded from a captured frame.
struct ProtocolLayer {
    name: u8[..48] = [],
    summary: u8[..128] = [],
    has_range: bool = false,
    range_start: i64 = 0,
    range_end: i64 = 0,
    fields: ProtocolField[..12] = [],
}

// Captured network or IPC frame displayed in PacketDissector.
struct PacketFrame {
    id: u8[..64] = [],
    index: i64 = 0,
    direction: FrameDirection = FrameDirection.Outbound,
    protocol: u8[..32] = [],
    channel: u8[..64] = [],
    summary: u8[..160] = [],
    wire_bytes: u64 = 0,
    has_rtt: bool = false,
    rtt_ms: f64 = 0.0,
    is_error: bool = false,
    layers: ProtocolLayer[..6] = [],
    payload: u8[..512] = [],
}

// Emitted when the user selects a frame in PacketDissector.
struct FrameSelected {
    id: u8[..64] = [],
}

// Unique protocol chip label collected dynamically from captured frames.
struct ProtoLabel {
    text: u8[..32] = [],
}

// Split frame list, protocol layer tree, and hex/ASCII wire inspector.
struct PacketDissector {
    id: u8[..64] = [],
    title: u8[..96] = [],
    frames: PacketFrame[..24] = [],
    has_selected: bool = false,
    selected_frame: u8[..64] = [],
    has_protocol_filter: bool = false,
    protocol_filter: u8[..32] = [],
    errors_only: bool = false,
    events: FrameSelected[..16] = [],
}

// --- Fixed-Buffer UTF-8 Helpers ---

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(src.len, 32);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    var n = min(src.len, 48);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    var n = min(src.len, 96);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    var n = min(src.len, 160);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn set32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 32);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

fn set96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    var n = min(src.len, 96);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { dst.append(src[0..n]); }
}

// --- ProtocolField Builders ---

fn protocol_field_new(key: const u8[:], value: const u8[:]) -> ProtocolField {
    ProtocolField {
        key: buf48(key),
        value: buf128(value),
        redacted: false,
    }
}

fn protocol_field(key: const u8[:], value: const u8[:]) -> ProtocolField {
    protocol_field_new(key, value)
}

fn redacted(fld: ProtocolField) -> ProtocolField {
    var out = fld;
    out.redacted = true;
    out
}

// --- ProtocolLayer Builders ---

fn protocol_layer_new(name: const u8[:], summary: const u8[:]) -> ProtocolLayer {
    ProtocolLayer {
        name: buf48(name),
        summary: buf128(summary),
        has_range: false,
        range_start: 0,
        range_end: 0,
        fields: [],
    }
}

fn protocol_layer(name: const u8[:], summary: const u8[:]) -> ProtocolLayer {
    protocol_layer_new(name, summary)
}

// Attach the byte slice range `[start, end)` covered by this layer, clamping `end >= start`.
fn with_range(lay: ProtocolLayer, start: i64, end_pos: i64) -> ProtocolLayer {
    var out = lay;
    let lo = max(0, start);
    let hi = max(lo, end_pos);
    out.has_range = true;
    out.range_start = lo;
    out.range_end = hi;
    out
}

// Set the decoded fields belonging to this layer.
fn with_fields(lay: ProtocolLayer, fields: const ProtocolField[:]) -> ProtocolLayer {
    var out = lay;
    out.fields.resize(0);
    let count = min(fields.len, 12);
    var i: i64 = 0;
    while i < count {
        out.fields.push(fields[i]);
        i += 1;
    }
    out
}

// --- PacketFrame Builders ---

fn packet_frame_new(
    id: const u8[:],
    index: i64,
    direction: FrameDirection,
    protocol: const u8[:],
    summary: const u8[:],
) -> PacketFrame {
    PacketFrame {
        id: buf64(id),
        index: index,
        direction: direction,
        protocol: buf32(protocol),
        channel: [],
        summary: buf160(summary),
        wire_bytes: 0,
        has_rtt: false,
        rtt_ms: 0.0,
        is_error: false,
        layers: [],
        payload: [],
    }
}

fn packet_frame(
    id: const u8[:],
    index: i64,
    direction: FrameDirection,
    protocol: const u8[:],
    summary: const u8[:],
) -> PacketFrame {
    packet_frame_new(id, index, direction, protocol, summary)
}

fn with_channel(frame: PacketFrame, channel: const u8[:]) -> PacketFrame {
    var out = frame;
    out.channel = buf64(channel);
    out
}

fn with_wire_bytes(frame: PacketFrame, bytes: u64) -> PacketFrame {
    var out = frame;
    out.wire_bytes = bytes;
    out
}

// Attach a measured round-trip time in milliseconds (ignores non-finite values, clamps >= 0.0).
fn with_rtt_ms(frame: PacketFrame, rtt_ms: f64) -> PacketFrame {
    var out = frame;
    if is_finite(rtt_ms) {
        out.has_rtt = true;
        out.rtt_ms = if rtt_ms < 0.0 { 0.0 } else { rtt_ms };
    }
    out
}

fn with_error(frame: PacketFrame, is_error: bool) -> PacketFrame {
    var out = frame;
    out.is_error = is_error;
    out
}

fn with_layers(frame: PacketFrame, layers: const ProtocolLayer[:]) -> PacketFrame {
    var out = frame;
    out.layers.resize(0);
    let count = min(layers.len, 6);
    var i: i64 = 0;
    while i < count {
        out.layers.push(layers[i]);
        i += 1;
    }
    out
}

// Attach raw (already redacted) payload bytes; auto-sets wire_bytes when 0.
fn with_payload(frame: PacketFrame, payload: const u8[:]) -> PacketFrame {
    var out = frame;
    if out.wire_bytes == 0 {
        out.wire_bytes = payload.len as u64;
    }
    out.payload.resize(0);
    let copy_len = min(payload.len, 512);
    if copy_len > 0 {
        out.payload.append(payload[0..copy_len]);
    }
    out
}

// --- ASCII Comparison & Dynamic Protocol Collection ---

fn ascii_lower_byte(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn eq_ignore_ascii_case(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var i: i64 = 0;
    while i < a.len {
        if ascii_lower_byte(a[i]) != ascii_lower_byte(b[i]) { return false; }
        i += 1;
    }
    true
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i64 {
    let limit = min(a.len, b.len);
    var i: i64 = 0;
    while i < limit {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
        i += 1;
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

// Collect unique protocol labels from `frames` in sorted lexicographical order (matches Rust BTreeSet).
fn collect_protocols(frames: const PacketFrame[:]) -> ProtoLabel[..24] {
    var protos: ProtoLabel[..24] = [];
    var i: i64 = 0;
    while i < frames.len {
        let proto = frames[i].protocol;
        var exists = false;
        var j: i64 = 0;
        while j < protos.len {
            if protos[j].text == proto {
                exists = true;
                break;
            }
            j += 1;
        }
        if !exists && protos.len < 24 {
            protos.push(ProtoLabel { text: buf32(proto) });
            var pos = protos.len - 1;
            while pos > 0 && cmp_bytes(protos[pos - 1].text, protos[pos].text) > 0 {
                let swap_tmp = protos[pos - 1];
                protos[pos - 1] = protos[pos];
                protos[pos] = swap_tmp;
                pos -= 1;
            }
        }
        i += 1;
    }
    protos
}

// --- PacketDissector Constructor, Mutations & Queries ---

fn new(
    id: const u8[:],
    title: const u8[:],
    frames: const PacketFrame[:],
) -> PacketDissector {
    var out = PacketDissector {
        id: buf64(id),
        title: buf96(title),
        frames: [],
        has_selected: false,
        selected_frame: [],
        has_protocol_filter: false,
        protocol_filter: [],
        errors_only: false,
        events: [],
    };
    let count = min(frames.len, 24);
    var i: i64 = 0;
    while i < count {
        out.frames.push(frames[i]);
        i += 1;
    }
    if out.frames.len > 0 {
        out.has_selected = true;
        out.selected_frame = out.frames[0].id;
    }
    out
}

fn emit_frame_selected(pd: PacketDissector&, frame_id: const u8[:]) {
    let ev = FrameSelected { id: buf64(frame_id) };
    if pd.events.len >= 16 {
        var i: i64 = 1;
        while i < pd.events.len {
            pd.events[i - 1] = pd.events[i];
            i += 1;
        }
        pd.events[pd.events.len - 1] = ev;
        return;
    }
    pd.events.push(ev);
}

fn clear_events(pd: PacketDissector&) {
    pd.events.resize(0);
}

fn take_events(pd: PacketDissector&) -> FrameSelected[>..] {
    var out: FrameSelected[>..] = [];
    var i: i64 = 0;
    while i < pd.events.len {
        out.push(pd.events[i]);
        i += 1;
    }
    pd.events.resize(0);
    out
}

fn has_frame_with_id(frames: const PacketFrame[:], target_id: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < frames.len {
        if frames[i].id == target_id { return true; }
        i += 1;
    }
    false
}

// Replace all captured frames, preserving selection when still present else defaulting to first frame.
fn set_frames(pd: PacketDissector&, frames: const PacketFrame[:]) {
    pd.frames.resize(0);
    let count = min(frames.len, 24);
    var i: i64 = 0;
    while i < count {
        pd.frames.push(frames[i]);
        i += 1;
    }
    if !pd.has_selected || !has_frame_with_id(pd.frames, pd.selected_frame) {
        if pd.frames.len > 0 {
            pd.has_selected = true;
            pd.selected_frame = pd.frames[0].id;
        } else {
            pd.has_selected = false;
            pd.selected_frame.resize(0);
        }
    }
}

// Append a live captured frame; selects it automatically when nothing is selected yet.
fn push_frame(pd: PacketDissector&, frame: PacketFrame) {
    if !pd.has_selected {
        pd.has_selected = true;
        pd.selected_frame = frame.id;
    }
    if pd.frames.len < 24 {
        pd.frames.push(frame);
    }
}

// Select a frame by identifier and emit FrameSelected when found.
fn select_frame(pd: PacketDissector&, frame_id: const u8[:]) {
    if has_frame_with_id(pd.frames, frame_id) {
        pd.has_selected = true;
        set64(pd.selected_frame, frame_id);
        emit_frame_selected(pd, frame_id);
    }
}

// Filter frames by protocol name (empty slice clears filter, showing all protocols).
fn set_protocol_filter(pd: PacketDissector&, protocol: const u8[:]) {
    if protocol.len == 0 {
        pd.has_protocol_filter = false;
        pd.protocol_filter.resize(0);
        return;
    }
    pd.has_protocol_filter = true;
    set32(pd.protocol_filter, protocol);
}

fn clear_protocol_filter(pd: PacketDissector&) {
    pd.has_protocol_filter = false;
    pd.protocol_filter.resize(0);
}

// Toggle error-only frame filtering.
fn set_errors_only(pd: PacketDissector&, errors_only: bool) {
    pd.errors_only = errors_only;
}

// Return the currently selected frame identifier (empty when none selected).
fn selected_frame_id(pd: const PacketDissector&) -> const u8[:] {
    if !pd.has_selected { return ""; }
    pd.selected_frame
}

fn frame_matches_filter(pd: const PacketDissector&, frame: const PacketFrame&) -> bool {
    let err_ok = !pd.errors_only || frame.is_error;
    let proto_ok = !pd.has_protocol_filter || eq_ignore_ascii_case(frame.protocol, pd.protocol_filter);
    err_ok && proto_ok
}

fn filtered_indices(pd: const PacketDissector&) -> i64[..24] {
    var idxs: i64[..24] = [];
    var i: i64 = 0;
    while i < pd.frames.len {
        if frame_matches_filter(pd, pd.frames[i]) {
            idxs.push(i);
        }
        i += 1;
    }
    idxs
}

// Return the frames matching the active protocol and error filters.
fn filtered_frames(pd: const PacketDissector&) -> PacketFrame[>..] {
    var out: PacketFrame[>..] = [];
    var i: i64 = 0;
    while i < pd.frames.len {
        if frame_matches_filter(pd, pd.frames[i]) {
            out.push(pd.frames[i]);
        }
        i += 1;
    }
    out
}

// --- Formatting Helpers (Hex/ASCII Dump, Byte Sizes, RTT) ---

fn hex_nibble(n: u8) -> u8 {
    let v = n & 0x0F;
    if v < 10 { return '0' + v; }
    'a' + (v - 10)
}

fn append_hex_offset(out: u8[>..]&, offset: i64) {
    if offset > 0xFFFF {
        var digits: u8[..16] = [];
        var rem = offset;
        while rem > 0 {
            digits.push(hex_nibble((rem & 0xF) as u8));
            rem = rem >> 4;
        }
        var k = digits.len - 1;
        while k >= 0 {
            out.push(digits[k]);
            k -= 1;
        }
        return;
    }
    out.push(hex_nibble(((offset >> 12) & 0xF) as u8));
    out.push(hex_nibble(((offset >> 8) & 0xF) as u8));
    out.push(hex_nibble(((offset >> 4) & 0xF) as u8));
    out.push(hex_nibble((offset & 0xF) as u8));
}

// Format payload bytes as canonical 16-byte hex + printable ASCII rows.
// Dynamic buffer guarantees zero silent truncation for 256+ byte dumps.
fn format_hex_dump(bytes: const u8[:], max_bytes: i64) -> u8[>..] {
    var out: u8[>..] = [];
    if bytes.len == 0 { return out; }
    let cap = max(0, max_bytes);
    let limit = min(bytes.len, cap);
    var offset: i64 = 0;
    while offset < limit {
        let row_end = min(offset + 16, limit);
        append_hex_offset(out, offset);
        out.append("  ");
        var col: i64 = 0;
        while col < 16 {
            if offset + col < row_end {
                let byte_val = bytes[offset + col];
                out.push(hex_nibble(byte_val >> 4));
                out.push(hex_nibble(byte_val & 0x0F));
                out.push(' ');
            } else {
                out.append("   ");
            }
            if col == 7 {
                out.push(' ');
            }
            col += 1;
        }
        out.append(" |");
        var pos = offset;
        while pos < row_end {
            let byte_val = bytes[pos];
            if byte_val >= 0x20 && byte_val <= 0x7E {
                out.push(byte_val);
            } else {
                out.push('.');
            }
            pos += 1;
        }
        out.append("|\n");
        offset += 16;
    }
    if bytes.len > cap {
        out.append("… +");
        let rem_str = str(bytes.len - cap);
        out.append(rem_str);
        out.append(" bytes");
    }
    out
}

// Round non-negative value to nearest 0.1 using IEEE round-half-to-even (matches Rust `{:.1}`).
fn round_tenths_even(val: f64) -> i64 {
    if !is_finite(val) || val <= 0.0 { return 0; }
    let scaled = val * 10.0;
    let lo = floor(scaled);
    let frac = scaled - lo;
    let base = lo as i64;
    if frac > 0.5 { return base + 1; }
    if frac < 0.5 { return base; }
    if (base & 1) != 0 { return base + 1; }
    base
}

fn format_bytes(bytes: u64) -> u8[..32] {
    var out: u8[..32] = [];
    if bytes >= 1048576 {
        let tenths = round_tenths_even(bytes / 1048576.0);
        format(out, tenths / 10, ".", tenths % 10, " MB");
    } else if bytes >= 1024 {
        let tenths = round_tenths_even(bytes / 1024.0);
        format(out, tenths / 10, ".", tenths % 10, " KB");
    } else {
        format(out, bytes as i64, " B");
    }
    out
}

fn format_rtt(rtt_ms: f64) -> u8[..32] {
    var out: u8[..32] = [];
    let clamped = if is_finite(rtt_ms) && rtt_ms > 0.0 { rtt_ms } else { 0.0 };
    let tenths = round_tenths_even(clamped);
    format(out, tenths / 10, ".", tenths % 10, "ms");
    out
}

// --- Deterministic ElementId Helpers ---

fn root_eid(id: const u8[:]) -> u64 {
    kui_ui::eid_hash(id)
}

fn proto_all_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "proto-all")
}

fn proto_chip_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "proto"), idx)
}

fn errors_only_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "errors-only")
}

fn frame_list_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "frames")
}

fn frame_row_eid(base: u64, row_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "frame"), row_idx)
}

fn inspector_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "inspector")
}

fn hex_dump_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "hex-dump")
}

// --- Loop-Bearing UI Builder Helpers (Dynamic Slices + while for libtcc -O2 Safety) ---

fn build_proto_chips(
    ui: kui_ui::Ui&,
    base: u64,
    protos: const ProtoLabel[:],
    has_filter: bool,
    filter_proto: const u8[:],
    c: kui::ColorTokens,
    r: f32,
    bar_in: kui_ui::El,
) -> kui_ui::El {
    var bar = bar_in;
    var i: i64 = 0;
    while i < protos.len {
        let pid = proto_chip_eid(base, i);
        let active = has_filter && eq_ignore_ascii_case(filter_proto, protos[i].text);
        let chip = kui_ui::div(ui)
            .id_u64(pid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .flex_none()
            .px_pad(10.0)
            .py_pad(4.0)
            .rounded(r)
            .border_1()
            .border_color(if active { c.accent } else { c.border })
            .bg(if active { c.accent } else { c.surface })
            .cursor_pointer()
            .focus_ring(c.focus_outline)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, protos[i].text)
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if active { c.accent_foreground } else { c.text_secondary })
                    .whitespace_nowrap()
            );
        bar = bar.child(chip);
        i += 1;
    }
    bar
}

fn build_frame_rows(
    ui: kui_ui::Ui&,
    base: u64,
    frames: const PacketFrame[:],
    filtered: const i64[:],
    sel_idx: i64,
    c: kui::ColorTokens,
    r: f32,
    list_in: kui_ui::El,
) -> kui_ui::El {
    var list = list_in;
    var fi: i64 = 0;
    while fi < filtered.len {
        let orig_idx = filtered[fi];
        let frame = frames[orig_idx];
        let fid = frame_row_eid(base, fi);
        let is_sel = orig_idx == sel_idx;
        let bcol = if is_sel {
            c.accent
        } else if frame.is_error {
            c.danger.opacity(0.45)
        } else {
            c.border
        };
        var row_el = kui_ui::div(ui)
            .id_u64(fid)
            .role(kgpui::Role.ListBoxOption)
            .selected(is_sel)
            .tab_index(0)
            .focus_ring(c.focus_outline)
            .w_full()
            .flex_none()
            .px_pad(10.0)
            .py_pad(6.0)
            .rounded(r)
            .border_1()
            .border_color(bcol)
            .bg(if is_sel { c.accent_subtle } else { c.surface })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(8.0)
            .text_size(12.0)
            .child(
                kui_ui::div(ui)
                    .w(32.0)
                    .flex_none()
                    .child(
                        kui_ui::text_el(ui, str("#", frame.index))
                            .text_size(12.0)
                            .text_color(c.text_muted)
                            .whitespace_nowrap()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w(40.0)
                    .flex_none()
                    .child(
                        kui_ui::text_el(ui, symbol(frame.direction))
                            .text_size(12.0)
                            .font_medium()
                            .text_color(c.accent)
                            .whitespace_nowrap()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w(62.0)
                    .flex_none()
                    .overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, frame.protocol)
                            .text_size(12.0)
                            .font_medium()
                            .text_color(if frame.is_error { c.danger } else { c.foreground })
                            .whitespace_nowrap()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, frame.summary)
                            .w_full()
                            .text_size(12.0)
                            .text_color(c.foreground)
                            .truncate()
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w(56.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, format_bytes(frame.wire_bytes))
                            .text_size(12.0)
                            .text_right()
                            .text_color(c.text_secondary)
                            .whitespace_nowrap()
                    )
            );
        if frame.has_rtt {
            row_el = row_el.child(
                kui_ui::div(ui)
                    .w(58.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, format_rtt(frame.rtt_ms))
                            .text_size(12.0)
                            .text_right()
                            .text_color(c.text_muted)
                            .whitespace_nowrap()
                    )
            );
        }
        list = list.child(row_el);
        fi += 1;
    }
    list
}

fn build_fields_col(
    ui: kui_ui::Ui&,
    fields: const ProtocolField[:],
    c: kui::ColorTokens,
) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    var ki: i64 = 0;
    while ki < fields.len {
        let fld = fields[ki];
        let row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, fld.key)
                    .text_size(11.0)
                    .text_color(c.text_secondary)
            )
            .child(
                kui_ui::text_el(ui, fld.value)
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if fld.redacted { c.warning } else { c.foreground })
            );
        col = col.child(row);
        ki += 1;
    }
    col
}

fn build_layers_col(
    ui: kui_ui::Ui&,
    layers: const ProtocolLayer[:],
    c: kui::ColorTokens,
    r: f32,
) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    var li: i64 = 0;
    while li < layers.len {
        let lay = layers[li];
        let fields_el = build_fields_col(ui, lay.fields, c);
        let lay_hdr: u8[>..] = if lay.has_range {
            str("▸ ", lay.name, " [", lay.range_start, "..", lay.range_end, "] — ", lay.summary)
        } else {
            str("▸ ", lay.name, " — ", lay.summary)
        };
        let card = kui_ui::div(ui)
            .w_full()
            .p(10.0)
            .rounded(r)
            .bg(c.surface_muted)
            .border_1()
            .border_color(c.border)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, lay_hdr)
                    .w_full()
                    .text_size(12.0)
                    .font_medium()
                    .text_color(c.foreground)
            )
            .child(fields_el);
        col = col.child(card);
        li += 1;
    }
    col
}

// --- Interaction Handling (Runs Before Rendering -> Zero 1-Frame Stale State) ---

fn handle_filter_clicks(
    pd: PacketDissector&,
    ui: const kui_ui::Ui&,
    base: u64,
    protos: const ProtoLabel[:],
) {
    if ui.was_clicked(proto_all_eid(base)) {
        pd.clear_protocol_filter();
    }
    var pi: i64 = 0;
    while pi < protos.len {
        if ui.was_clicked(proto_chip_eid(base, pi)) {
            pd.set_protocol_filter(protos[pi].text);
        }
        pi += 1;
    }
    if ui.was_clicked(errors_only_eid(base)) {
        pd.set_errors_only(!pd.errors_only);
    }
}

fn handle_frame_clicks(
    pd: PacketDissector&,
    ui: const kui_ui::Ui&,
    base: u64,
    filtered: const i64[:],
) {
    var fi: i64 = 0;
    while fi < filtered.len {
        if ui.was_clicked(frame_row_eid(base, fi)) {
            let target_idx = filtered[fi];
            pd.select_frame(pd.frames[target_idx].id);
            return;
        }
        fi += 1;
    }
}

fn resolve_selected_index(
    pd: const PacketDissector&,
    filtered: const i64[:],
) -> i64 {
    if pd.has_selected {
        var fi: i64 = 0;
        while fi < filtered.len {
            let idx = filtered[fi];
            if pd.frames[idx].id == pd.selected_frame {
                return idx;
            }
            fi += 1;
        }
    }
    if filtered.len > 0 { return filtered[0]; }
    -1
}

// --- Main Render ---

fn render(pd: PacketDissector&, ui: kui_ui::Ui&) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = root_eid(pd.id);
    let narrow = ui.viewport_w < 480.0;

    // Reset per-frame emitted events and handle all clicks BEFORE rendering dependent UI
    pd.events.resize(0);
    let protos = collect_protocols(pd.frames);
    handle_filter_clicks(pd, ui, base, protos);

    let filtered = filtered_indices(pd);
    handle_frame_clicks(pd, ui, base, filtered);

    let sel_idx = resolve_selected_index(pd, filtered);

    // Filter strip
    let all_active = !pd.has_protocol_filter;
    let all_lbl = str(kui::tr(ui, "All", "全部"), " (", pd.frames.len, ")");
    var filter_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .flex_wrap()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(proto_all_eid(base))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .px_pad(10.0)
                .py_pad(4.0)
                .rounded(r)
                .border_1()
                .border_color(if all_active { c.accent } else { c.border })
                .bg(if all_active { c.accent } else { c.surface })
                .cursor_pointer()
                .focus_ring(c.focus_outline)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, all_lbl)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(if all_active { c.accent_foreground } else { c.text_secondary })
                        .whitespace_nowrap()
                )
        );

    filter_bar = build_proto_chips(
        ui, base, protos, pd.has_protocol_filter, pd.protocol_filter, c, r, filter_bar
    );

    filter_bar = filter_bar.child(
        kui_ui::div(ui)
            .id_u64(errors_only_eid(base))
            .role(kgpui::Role.Button)
            .tab_index(0)
            .flex_none()
            .px_pad(10.0)
            .py_pad(4.0)
            .rounded(r)
            .border_1()
            .border_color(if pd.errors_only { c.danger } else { c.border })
            .bg(if pd.errors_only { c.danger.opacity(0.14) } else { c.surface })
            .cursor_pointer()
            .focus_ring(c.focus_outline)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Errors only", "仅异常帧"))
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if pd.errors_only { c.danger } else { c.text_secondary })
                    .whitespace_nowrap()
            )
    );

    // Left frame list with explicit scroll container ID, overflow_y_scroll(), max_h(340.0), gap(4.0)
    var list = kui_ui::div(ui)
        .id_u64(frame_list_eid(base))
        .role(kgpui::Role.ListBox)
        .flex_col()
        .gap(4.0)
        .overflow_y_scroll()
        .max_h(340.0);
    if narrow {
        list = list.w_full().min_w(0.0);
    } else {
        list = list.flex_1().min_w(340.0);
    }
    list = build_frame_rows(ui, base, pd.frames, filtered, sel_idx, c, r, list);

    // Split frame list + inspector (wraps on tablet/medium, collapses cleanly on mobile 390px)
    var split = kui_ui::div(ui)
        .w_full()
        .gap(12.0);
    if narrow {
        split = split.flex_col().items_stretch();
    } else {
        split = split.flex_row().flex_wrap().items_start();
    }
    split = split.child(list);

    // Right inspector: protocol layer tree + hex/ASCII wire dump
    if sel_idx >= 0 {
        let sel_frame = pd.frames[sel_idx];
        let layers_el = build_layers_col(ui, sel_frame.layers, c, r);
        var insp = kui_ui::div(ui)
            .id_u64(inspector_eid(base))
            .flex_col()
            .gap(8.0);
        if narrow {
            insp = insp.w_full().max_w(390.0);
        } else {
            insp = insp.w(390.0).flex_none();
        }
        insp = insp.child(layers_el);

        let hex = format_hex_dump(sel_frame.payload, 256);
        if hex.len > 0 {
            insp = insp.child(
                kui_ui::div(ui)
                    .id_u64(hex_dump_eid(base))
                    .w_full()
                    .p(10.0)
                    .rounded(r)
                    .bg(c.surface_muted)
                    .border_1()
                    .border_color(c.border)
                    .child(
                        kui_ui::text_el(ui, hex)
                            .w_full()
                            .text_size(11.0)
                            .font_mono()
                            .text_color(c.foreground)
                    )
            );
        }
        split = split.child(insp);
    }

    let count_lbl = str(filtered.len, " / ", pd.frames.len, " ", kui::tr(ui, "frames", "帧"));
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(940.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .rounded(r)
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::glyph_icon(ui, kui::Glyph.Link, 15.0, c.foreground))
                        .child(
                            kui_ui::text_el(ui, pd.title)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(c.foreground)
                        )
                )
                .child(
                    kui_ui::text_el(ui, count_lbl)
                        .text_size(11.0)
                        .text_color(c.text_muted)
                        .whitespace_nowrap()
                )
        )
        .child(filter_bar)
        .child(split)
}

// --- Story Demo Fixtures & Session-Isolated Preview (16 Slots) ---

fn sample_frames() -> PacketFrame[>..] {
    let f1 = packet_frame("f1", 1, FrameDirection.Outbound, "HTTP", "POST /v1/messages")
        .with_channel("local-rpc")
        .with_rtt_ms(18.4)
        .with_layers([
            protocol_layer("Transport", "stream #4 · 64 bytes")
                .with_range(0, 16)
                .with_fields([
                    protocol_field("channel", "local-rpc"),
                    protocol_field("direction", "outbound"),
                ]),
            protocol_layer("HTTP/1.1", "POST /v1/messages")
                .with_range(16, 64)
                .with_fields([
                    protocol_field("method", "POST"),
                    protocol_field("authorization", "[REDACTED]").redacted(),
                ]),
        ])
        .with_payload("POST /v1/messages HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n{\"ok\":true}");

    let f2 = packet_frame("f2", 2, FrameDirection.Inbound, "HTTP", "200 OK (application/json)")
        .with_channel("local-rpc")
        .with_rtt_ms(18.4)
        .with_layers([
            protocol_layer("HTTP/1.1", "200 OK")
                .with_fields([
                    protocol_field("status", "200"),
                    protocol_field("content-type", "application/json"),
                ]),
        ])
        .with_payload("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{\"id\":\"msg_1\"}");

    let f3 = packet_frame("f3", 3, FrameDirection.Inbound, "RPC", "504 gateway timeout")
        .with_channel("worker-bus")
        .with_rtt_ms(2005.0)
        .with_error(true)
        .with_layers([
            protocol_layer("RPC", "deadline exceeded")
                .with_fields([
                    protocol_field("code", "DEADLINE_EXCEEDED"),
                ]),
        ])
        .with_payload("{\"error\":\"deadline_exceeded\"}");

    [f1, f2, f3]
}

fn demo_dissector(ui: const kui_ui::Ui&) -> PacketDissector {
    let frames = sample_frames();
    new(
        "story-packet-dissector",
        kui::tr(ui, "Protocol frames", "协议帧分析"),
        frames,
    )
}

var previews: PacketDissector[16] = [PacketDissector { .. }; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let pd .= previews[slot];
    if kui_ui::begin_demo(ui, "demo:packet-dissector:session") {
        pd = demo_dissector(ui);
    }
    set96(pd.title, kui::tr(ui, "Protocol frames", "协议帧分析"));
    kui_ui::div(ui)
        .w_full()
        .p(24.0)
        .flex_row()
        .justify_center()
        .child(pd.render(ui))
}
