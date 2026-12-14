// PacketDissector — Layered protocol frame inspector with protocol/error filters, redaction markers, and hex/ASCII dump.
// Source-to-source pure-K translation of KUI registry/src/components/packet_dissector.rs and apps/story/src/extra_story/observability.rs.

namespace kui_packet_dissector;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum FrameDirection {
    Outbound,
    Inbound,
}

struct ProtocolField {
    key: const u8[:],
    value: const u8[:],
    redacted: bool = false,
}

struct ProtocolLayer {
    name: const u8[:],
    summary: const u8[:],
    has_range: bool = false,
    range_start: i64 = 0,
    range_end: i64 = 0,
    fields: ProtocolField[..4] = [],
}

struct PacketFrame {
    id: const u8[:],
    index: i64 = 1,
    direction: FrameDirection = FrameDirection.Outbound,
    protocol: const u8[:],
    channel: const u8[:] = "",
    summary: const u8[:],
    wire_bytes: i64 = 0,
    has_rtt: bool = false,
    rtt_ms_x10: i64 = 0,
    is_error: bool = false,
    layers: ProtocolLayer[..3] = [],
    payload: const u8[:] = "",
}

struct FrameSelected {
    id: const u8[:] = "",
}

struct PacketDissector {
    id_str: const u8[:],
    title_en: const u8[:] = "Protocol frames",
    title_zh: const u8[:] = "协议帧分析",
    frames: PacketFrame[..8] = [],
    selected_idx: i64 = 0,
    protocol_filter: i64 = -1, // -1 All, 0 HTTP, 1 RPC
    errors_only: bool = false,
}

fn dir_symbol(d: FrameDirection) -> const u8[:] {
    match d {
        Outbound => "TX →",
        Inbound => "RX ←",
    }
}

fn hex_nibble(n: u8) -> u8 {
    let v = n & 0x0F;
    if v < 10 { return '0' + v; }
    'a' + (v - 10)
}

fn format_hex_dump(bytes: const u8[:], max_bytes: i64) -> u8[..1024] {
    var out: u8[..1024] = [];
    if bytes.len == 0 { return out; }
    let limit = min(bytes.len, max_bytes);
    var offset: i64 = 0;
    while offset < limit && out.len < 960 {
        let end = min(offset + 16, limit);
        // 4-digit hex offset
        out.push(hex_nibble(((offset >> 12) & 0xF) as u8));
        out.push(hex_nibble(((offset >> 8) & 0xF) as u8));
        out.push(hex_nibble(((offset >> 4) & 0xF) as u8));
        out.push(hex_nibble((offset & 0xF) as u8));
        out.append("  ");
        for i in 0..16 {
            if offset + i < end {
                let b = bytes[offset + i];
                out.push(hex_nibble(b >> 4));
                out.push(hex_nibble(b));
                out.push(' ');
            } else {
                out.append("   ");
            }
            if i == 7 { out.push(' '); }
        }
        out.append(" |");
        for i in offset..end {
            let b = bytes[i];
            if b >= 0x20 && b <= 0x7E { out.push(b); } else { out.push('.'); }
        }
        out.append("|\n");
        offset += 16;
    }
    if bytes.len > max_bytes && out.len < 1000 {
        out.append("… +");
        let rem = str(bytes.len - max_bytes);
        out.append(rem);
        out.append(" bytes");
    }
    out
}

fn format_bytes(bytes: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if bytes >= 1024 * 1024 {
        let t = (bytes * 10) / (1024 * 1024);
        format(out, t / 10, ".", t % 10, " MB");
    } else if bytes >= 1024 {
        let t = (bytes * 10) / 1024;
        format(out, t / 10, ".", t % 10, " KB");
    } else {
        format(out, bytes, " B");
    }
    out
}

fn format_rtt(x10: i64) -> u8[..24] {
    var out: u8[..24] = [];
    format(out, x10 / 10, ".", x10 % 10, "ms");
    out
}

fn render(pd: PacketDissector&, ui: kui_ui::Ui&) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(pd.id_str);
    let proto_all_id = kui_ui::eid_child(base, "proto-all");
    let err_only_id = kui_ui::eid_child(base, "errors-only");

    // Filter clicks
    if ui.was_clicked(proto_all_id) { pd.protocol_filter = -1; }
    for pi in 0..2 {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "proto"), pi);
        if ui.was_clicked(pid) { pd.protocol_filter = pi; }
    }
    if ui.was_clicked(err_only_id) { pd.errors_only = !pd.errors_only; }

    let protos: const u8[:][2] = ["HTTP", "RPC"];
    var filtered: i64[..8] = [];
    for i in 0..pd.frames.len {
        let f = pd.frames[i];
        if pd.errors_only && !f.is_error { continue; }
        if pd.protocol_filter >= 0 && f.protocol != protos[pd.protocol_filter] { continue; }
        filtered.push(i);
    }

    for fi in 0..filtered.len {
        let idx = filtered[fi];
        let fid = kui_ui::eid_index(kui_ui::eid_child(base, "frame"), idx);
        if ui.was_clicked(fid) { pd.selected_idx = idx; }
    }

    var sel_idx: i64 = -1;
    for fi in 0..filtered.len {
        if filtered[fi] == pd.selected_idx { sel_idx = pd.selected_idx; break; }
    }
    if sel_idx < 0 && filtered.len > 0 { sel_idx = filtered[0]; }

    // Filter strip
    let all_lbl = str(kui::tr(ui, "All", "全部"), " (", pd.frames.len, ")");
    var filter_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(proto_all_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(r)
                .border_1()
                .border_color(if pd.protocol_filter < 0 { c.accent } else { c.border })
                .bg(if pd.protocol_filter < 0 { c.accent } else { c.surface })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, all_lbl).text_size(11.0).font_medium().text_color(if pd.protocol_filter < 0 { c.accent_foreground } else { c.text_secondary }).whitespace_nowrap())
        );

    for pi in 0..2 {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "proto"), pi);
        let active = pd.protocol_filter == pi;
        filter_bar = filter_bar.child(
            kui_ui::div(ui)
                .id_u64(pid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(r)
                .border_1()
                .border_color(if active { c.accent } else { c.border })
                .bg(if active { c.accent } else { c.surface })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, protos[pi]).text_size(11.0).font_medium().text_color(if active { c.accent_foreground } else { c.text_secondary }).whitespace_nowrap())
        );
    }

    filter_bar = filter_bar.child(
        kui_ui::div(ui)
            .id_u64(err_only_id)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .flex_none()
            .h(26.0)
            .px_pad(10.0)
            .rounded(r)
            .border_1()
            .border_color(if pd.errors_only { c.danger } else { c.border })
            .bg(if pd.errors_only { c.danger.opacity(0.14) } else { c.surface })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Errors only", "仅异常帧")).text_size(11.0).font_medium().text_color(if pd.errors_only { c.danger } else { c.text_secondary }).whitespace_nowrap())
    );

    // Left frame list
    var list = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "frames"))
        .flex_1()
        .min_w(300.0)
        .flex_col()
        .gap(5.0);

    for fi in 0..filtered.len {
        let idx = filtered[fi];
        let f = pd.frames[idx];
        let fid = kui_ui::eid_index(kui_ui::eid_child(base, "frame"), idx);
        let is_sel = idx == sel_idx;
        let bcol = if is_sel { c.accent } else if f.is_error { c.danger.opacity(0.45) } else { c.border };
        var row_el = kui_ui::div(ui)
            .id_u64(fid)
            .role(kgpui::Role.ListBoxOption)
            .selected(is_sel)
            .tab_index(0)
            .w_full()
            .px_pad(10.0)
            .py_pad(7.0)
            .rounded(r)
            .border_1()
            .border_color(bcol)
            .bg(if is_sel { c.accent_subtle } else { c.surface })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).w(28.0).flex_none().child(kui_ui::text_el(ui, str("#", f.index)).text_size(11.5).font_mono().text_color(c.text_muted)))
            .child(kui_ui::div(ui).w(40.0).flex_none().child(kui_ui::text_el(ui, dir_symbol(f.direction)).text_size(11.5).font_mono().font_medium().text_color(c.accent).whitespace_nowrap()))
            .child(kui_ui::div(ui).w(48.0).flex_none().child(kui_ui::text_el(ui, f.protocol).text_size(11.5).font_semibold().text_color(if f.is_error { c.danger } else { c.foreground }).whitespace_nowrap()))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, f.summary).text_size(12.0).text_color(c.foreground).truncate()))
            .child(kui_ui::div(ui).w(52.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, format_bytes(f.wire_bytes)).text_size(11.0).font_mono().text_color(c.text_secondary).whitespace_nowrap()));
        if f.has_rtt {
            row_el = row_el.child(
                kui_ui::div(ui).w(52.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, format_rtt(f.rtt_ms_x10)).text_size(11.0).font_mono().text_color(c.text_muted).whitespace_nowrap())
            );
        }
        list = list.child(row_el);
    }

    // Right inspector: protocol layer tree + hex/ASCII wire dump
    var split = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_start()
        .gap(12.0)
        .child(list);

    if sel_idx >= 0 {
        let f = pd.frames[sel_idx];
        var layers_col = kui_ui::div(ui).w_full().flex_col().gap(8.0);
        for li in 0..f.layers.len {
            let lay = f.layers[li];
            var fields_col = kui_ui::div(ui).w_full().flex_col().gap(3.0);
            for k in 0..lay.fields.len {
                let fld = lay.fields[k];
                fields_col = fields_col.child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, fld.key).text_size(11.0).font_mono().text_color(c.text_secondary))
                        .child(kui_ui::text_el(ui, fld.value).text_size(11.0).font_mono().font_medium().text_color(if fld.redacted { c.warning } else { c.foreground }))
                );
            }
            let lay_hdr: u8[>..] = if lay.has_range {
                str("▸ ", lay.name, " [", lay.range_start, "..", lay.range_end, "] — ", lay.summary)
            } else {
                str("▸ ", lay.name, " — ", lay.summary)
            };
            layers_col = layers_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(10.0)
                    .gap(6.0)
                    .rounded(r)
                    .bg(c.surface_muted)
                    .border_1()
                    .border_color(c.border)
                    .flex_col()
                    .child(kui_ui::text_el(ui, lay_hdr).text_size(12.0).font_medium().text_color(c.foreground))
                    .child(fields_col)
            );
        }

        var insp = kui_ui::div(ui)
            .w(372.0)
            .max_w(420.0)
            .flex_none()
            .flex_col()
            .gap(8.0)
            .child(layers_col);

        let hex = format_hex_dump(f.payload, 256);
        if hex.len > 0 {
            insp = insp.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(10.0)
                    .rounded(r)
                    .bg(c.surface_muted)
                    .border_1()
                    .border_color(c.border)
                    .overflow_hidden()
                    .child(kui_ui::text_el(ui, hex).text_size(10.0).line_height(15.0).font_mono().text_color(c.foreground))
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
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::glyph_icon(ui, kui::Glyph.Link, 15.0, c.foreground))
                        .child(kui_ui::text_el(ui, kui::tr(ui, pd.title_en, pd.title_zh)).text_size(14.0).font_medium().text_color(c.foreground))
                )
                .child(kui_ui::text_el(ui, count_lbl).text_size(11.0).text_color(c.text_muted))
        )
        .child(filter_bar)
        .child(split)
}

var g_pd: PacketDissector = PacketDissector { id_str: "story-packet-dissector", .. };
var g_init: bool = false;

fn seed_demo_frames(pd: PacketDissector&) {
    pd.frames.resize(0);
    // Frame 1: Outbound HTTP POST /v1/messages
    var l1a = ProtocolLayer { name: "Transport", summary: "stream #4 · 64 bytes", has_range: true, range_start: 0, range_end: 16, .. };
    l1a.fields.push(ProtocolField { key: "channel", value: "local-rpc", redacted: false });
    l1a.fields.push(ProtocolField { key: "direction", value: "outbound", redacted: false });
    var l1b = ProtocolLayer { name: "HTTP/1.1", summary: "POST /v1/messages", has_range: true, range_start: 16, range_end: 64, .. };
    l1b.fields.push(ProtocolField { key: "method", value: "POST", redacted: false });
    l1b.fields.push(ProtocolField { key: "authorization", value: "[REDACTED]", redacted: true });
    let p1 = "POST /v1/messages HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n{\"ok\":true}";
    var f1 = PacketFrame { id: "f1", index: 1, direction: FrameDirection.Outbound, protocol: "HTTP", channel: "local-rpc", summary: "POST /v1/messages", wire_bytes: p1.len, has_rtt: true, rtt_ms_x10: 184, is_error: false, payload: p1, .. };
    f1.layers.push(l1a);
    f1.layers.push(l1b);
    pd.frames.push(f1);

    // Frame 2: Inbound HTTP 200 OK
    var l2a = ProtocolLayer { name: "HTTP/1.1", summary: "200 OK", has_range: false, .. };
    l2a.fields.push(ProtocolField { key: "status", value: "200", redacted: false });
    l2a.fields.push(ProtocolField { key: "content-type", value: "application/json", redacted: false });
    let p2 = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{\"id\":\"msg_1\"}";
    var f2 = PacketFrame { id: "f2", index: 2, direction: FrameDirection.Inbound, protocol: "HTTP", channel: "local-rpc", summary: "200 OK (application/json)", wire_bytes: p2.len, has_rtt: true, rtt_ms_x10: 184, is_error: false, payload: p2, .. };
    f2.layers.push(l2a);
    pd.frames.push(f2);

    // Frame 3: Inbound RPC 504 gateway timeout
    var l3a = ProtocolLayer { name: "RPC", summary: "deadline exceeded", has_range: false, .. };
    l3a.fields.push(ProtocolField { key: "code", value: "DEADLINE_EXCEEDED", redacted: false });
    let p3 = "{\"error\":\"deadline_exceeded\"}";
    var f3 = PacketFrame { id: "f3", index: 3, direction: FrameDirection.Inbound, protocol: "RPC", channel: "worker-bus", summary: "504 gateway timeout", wire_bytes: p3.len, has_rtt: true, rtt_ms_x10: 20050, is_error: true, payload: p3, .. };
    f3.layers.push(l3a);
    pd.frames.push(f3);
    pd.selected_idx = 0;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        seed_demo_frames(g_pd);
    }
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_pd.render(ui))
}
