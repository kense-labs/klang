import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.packet_dissector;

fn draw_pd(
    pd: kui_packet_dissector::PacketDissector&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let root = pd.render(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn draw_demo(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let root = kui_packet_dissector::demo(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn drawlist_has_exact_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < dl.texts.len {
        if dl.text_slice(dl.texts[i]) == exact { return true; }
        i += 1;
    }
    false
}

// --- Port of Rust Unit Test #1: formats_hex_and_ascii_with_truncation ---

fn test_formats_hex_and_ascii_with_truncation() {
    let dump = kui_packet_dissector::format_hex_dump("GET /health HTTP/1.1", 16);
    assert(find(dump, "0000  47 45 54 20") >= 0);
    assert(find(dump, "|GET /health HTTP|") >= 0);
    assert(find(dump, "+4 bytes") >= 0);
    assert(find(dump, "… +4 bytes") >= 0);

    // Empty slice returns empty string
    let empty_dump = kui_packet_dissector::format_hex_dump("", 16);
    assert(empty_dump.len == 0);

    // Non-printable ASCII bytes map to '.' while 0x20..=0x7E stay printable
    let raw: u8[6] = [0x00, 0x1f, 0x20, 0x41, 0x7e, 0x7f];
    let np_dump = kui_packet_dissector::format_hex_dump(raw, 16);
    assert(find(np_dump, "0000  00 1f 20 41 7e 7f") >= 0);
    assert(find(np_dump, "|.. A~.|") >= 0);
    assert(find(np_dump, "… +") < 0);

    // max_bytes == 0 with non-empty input emits only the truncation footer (matches Rust)
    let zero_dump = kui_packet_dissector::format_hex_dump("abcd", 0);
    assert(zero_dump == "… +4 bytes");
}

// --- Port of Rust Unit Test #2: filters_by_protocol_and_error_flag ---

fn test_filters_by_protocol_and_error_flag() {
    let f1 = kui_packet_dissector::packet_frame(
        "f1", 1, kui_packet_dissector::FrameDirection.Outbound, "HTTP", "GET /models"
    );
    let f2 = kui_packet_dissector::packet_frame(
        "f2", 2, kui_packet_dissector::FrameDirection.Inbound, "RPC", "tool.run"
    ).with_error(true);
    var dissector = kui_packet_dissector::new("pkt", "Frames", [f1, f2]);
    assert(dissector.filtered_frames().len == 2);

    dissector.set_protocol_filter("rpc");
    let rpc_only = dissector.filtered_frames();
    assert(rpc_only.len == 1);
    assert(rpc_only[0].id == "f2");

    dissector.set_protocol_filter("");
    dissector.set_errors_only(true);
    let err_only = dissector.filtered_frames();
    assert(err_only.len == 1);
    assert(err_only[0].id == "f2");
}

// --- 256-Byte Full Hex Dump Verification (No 208-Byte Silent Truncation) ---

fn test_hex_dump_full_256_bytes_and_truncation() {
    var payload256: u8[>..] = [];
    var idx: i64 = 0;
    while idx < 256 {
        payload256.push((idx & 0xFF) as u8);
        idx += 1;
    }

    let dump256 = kui_packet_dissector::format_hex_dump(payload256, 256);
    // 16 rows * 75 bytes per canonical row = 1200 bytes (zero silent truncation at 208 bytes)
    assert(dump256.len == 1200);
    assert(find(dump256, "0000  00 01 02 03 04 05 06 07  08 09 0a 0b 0c 0d 0e 0f  |................|\n") >= 0);
    assert(find(dump256, "00d0  d0 d1 d2 d3 d4 d5 d6 d7  d8 d9 da db dc dd de df  |................|\n") >= 0);
    assert(find(dump256, "00e0  e0 e1 e2 e3 e4 e5 e6 e7  e8 e9 ea eb ec ed ee ef  |................|\n") >= 0);
    assert(find(dump256, "00f0  f0 f1 f2 f3 f4 f5 f6 f7  f8 f9 fa fb fc fd fe ff  |................|\n") >= 0);
    assert(find(dump256, "… +") < 0);

    // 300-byte payload truncated at 256 must keep row 00f0 AND append "… +44 bytes"
    var payload300: u8[>..] = [];
    idx = 0;
    while idx < 300 {
        payload300.push((idx & 0xFF) as u8);
        idx += 1;
    }
    let dump300 = kui_packet_dissector::format_hex_dump(payload300, 256);
    assert(find(dump300, "00f0  f0 f1 f2 f3 f4 f5 f6 f7  f8 f9 fa fb fc fd fe ff  |................|\n") >= 0);
    assert(find(dump300, "… +44 bytes") >= 0);

    // Verify rendered DrawList also contains full 256-byte dump + truncation footer
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let big_frame = kui_packet_dissector::packet_frame(
        "big", 1, kui_packet_dissector::FrameDirection.Inbound, "TCP", "bulk frame"
    ).with_payload(payload300);
    assert(big_frame.wire_bytes == 300);
    var pd = kui_packet_dissector::new("hex-render", "Hex", [big_frame]);
    draw_pd(pd, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "00f0  f0 f1 f2 f3"));
    assert(kui_ui::drawlist_has_text(dl, "… +44 bytes"));
}

// --- format_bytes Rounding + Builders + Domain API Edge Cases ---

fn test_format_bytes_rounding_and_builders() {
    assert(kui_packet_dissector::format_bytes(0) == "0 B");
    assert(kui_packet_dissector::format_bytes(58) == "58 B");
    assert(kui_packet_dissector::format_bytes(1023) == "1023 B");
    assert(kui_packet_dissector::format_bytes(1024) == "1.0 KB");
    assert(kui_packet_dissector::format_bytes(1420) == "1.4 KB");
    assert(kui_packet_dissector::format_bytes(3840) == "3.8 KB");
    assert(kui_packet_dissector::format_bytes(1280) == "1.2 KB");
    assert(kui_packet_dissector::format_bytes(1536) == "1.5 KB");
    assert(kui_packet_dissector::format_bytes(1048576) == "1.0 MB");
    assert(kui_packet_dissector::format_bytes(1572864) == "1.5 MB");
    assert(kui_packet_dissector::format_bytes(1450000) == "1.4 MB");

    // ProtocolLayer::with_range clamps end >= start
    let lay = kui_packet_dissector::protocol_layer("TLS", "ClientHello")
        .with_range(32, 16)
        .with_fields([
            kui_packet_dissector::protocol_field("k1", "v1"),
            kui_packet_dissector::protocol_field("k2", "v2"),
            kui_packet_dissector::protocol_field("k3", "v3"),
            kui_packet_dissector::protocol_field("k4", "v4"),
            kui_packet_dissector::protocol_field("k5", "v5"),
            kui_packet_dissector::protocol_field("k6", "v6"),
            kui_packet_dissector::protocol_field("k7", "v7"),
            kui_packet_dissector::protocol_field("k8", "v8").redacted(),
        ]);
    assert(lay.has_range && lay.range_start == 32 && lay.range_end == 32);
    assert(lay.fields.len == 8 && lay.fields[7].redacted && !lay.fields[0].redacted);

    // PacketFrame::with_rtt_ms finite & non-negative check
    let zero: f64 = 0.0;
    let one: f64 = 1.0;
    let nan_val: f64 = zero / zero;
    let inf_val: f64 = one / zero;
    let ninf_val: f64 = -one / zero;

    let f_nan = kui_packet_dissector::packet_frame(
        "f-nan", 1, kui_packet_dissector::FrameDirection.Outbound, "TLS", "nan"
    ).with_rtt_ms(nan_val);
    assert(!f_nan.has_rtt);

    let f_inf = kui_packet_dissector::packet_frame(
        "f-inf", 2, kui_packet_dissector::FrameDirection.Outbound, "TLS", "inf"
    ).with_rtt_ms(inf_val);
    assert(!f_inf.has_rtt);

    let f_ninf = kui_packet_dissector::packet_frame(
        "f-ninf", 3, kui_packet_dissector::FrameDirection.Outbound, "TLS", "ninf"
    ).with_rtt_ms(ninf_val);
    assert(!f_ninf.has_rtt);

    let f_neg = kui_packet_dissector::packet_frame(
        "f-neg", 4, kui_packet_dissector::FrameDirection.Outbound, "TLS", "neg"
    ).with_rtt_ms(-4.2);
    assert(f_neg.has_rtt && f_neg.rtt_ms == 0.0);

    // with_payload auto-sets wire_bytes only when wire_bytes == 0
    let f_auto = kui_packet_dissector::packet_frame(
        "f-auto", 5, kui_packet_dissector::FrameDirection.Inbound, "WS", "ping"
    ).with_payload("hello");
    assert(f_auto.wire_bytes == 5);

    let f_explicit = kui_packet_dissector::packet_frame(
        "f-exp", 6, kui_packet_dissector::FrameDirection.Inbound, "WS", "ping"
    ).with_wire_bytes(2048).with_payload("hello");
    assert(f_explicit.wire_bytes == 2048);

    // set_frames & push_frame selection rules
    var pd = kui_packet_dissector::new("empty-pd", "Empty", []);
    assert(pd.selected_frame_id() == "");
    pd.push_frame(f_auto);
    assert(pd.selected_frame_id() == "f-auto");
    pd.push_frame(f_explicit);
    assert(pd.selected_frame_id() == "f-auto");
    pd.select_frame("f-exp");
    assert(pd.selected_frame_id() == "f-exp");
    assert(pd.events.len == 1 && pd.events[0].id == "f-exp");

    // Replacing frames keeping selected id preserves selection
    pd.set_frames([f_neg, f_explicit]);
    assert(pd.selected_frame_id() == "f-exp");

    // Replacing frames removing selected id falls back to first frame
    pd.set_frames([f_neg, f_auto]);
    assert(pd.selected_frame_id() == "f-neg");

    // Replacing with empty clears selection
    pd.set_frames([]);
    assert(pd.selected_frame_id() == "");
}

// --- Dynamic Arbitrary Protocols (TLS / gRPC / WS) & Case-Insensitive Filtering ---

fn test_dynamic_arbitrary_protocols_and_case_insensitive_filter() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    let f1 = kui_packet_dissector::packet_frame(
        "ws-1", 1, kui_packet_dissector::FrameDirection.Outbound, "WS", "subscribe ticker"
    ).with_payload("SUB ticker");
    let f2 = kui_packet_dissector::packet_frame(
        "tls-1", 2, kui_packet_dissector::FrameDirection.Outbound, "TLS", "ClientHello"
    ).with_payload("hello");
    let f3 = kui_packet_dissector::packet_frame(
        "grpc-1", 3, kui_packet_dissector::FrameDirection.Inbound, "gRPC", "InvokeTool"
    ).with_error(true).with_payload("status=13");
    let f4 = kui_packet_dissector::packet_frame(
        "tls-2", 4, kui_packet_dissector::FrameDirection.Inbound, "TLS", "ServerHello"
    ).with_payload("server");

    var pd = kui_packet_dissector::new("arb-proto", "Wire Capture", [f1, f2, f3, f4]);
    let base = kui_packet_dissector::root_eid("arb-proto");

    // Sorted BTreeSet order: "TLS" (84) < "WS" (87) < "gRPC" (103)
    let protos = kui_packet_dissector::collect_protocols(pd.frames);
    assert(protos.len == 3);
    assert(protos[0].text == "TLS");
    assert(protos[1].text == "WS");
    assert(protos[2].text == "gRPC");

    draw_pd(pd, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "All (4)"));
    assert(kui_ui::drawlist_has_text(dl, "TLS"));
    assert(kui_ui::drawlist_has_text(dl, "WS"));
    assert(kui_ui::drawlist_has_text(dl, "gRPC"));
    assert(!drawlist_has_exact_text(dl, "HTTP"));
    assert(!drawlist_has_exact_text(dl, "RPC"));
    assert(kui_ui::drawlist_has_text(dl, "4 / 4 frames"));

    // Click chip 0 ("TLS") -> immediately filters to 2/4 frames on the same frame
    assert(kui_ui::click_eid(ui, kui_packet_dissector::proto_chip_eid(base, 0)));
    draw_pd(pd, ui, dl);
    assert(pd.filtered_frames().len == 2);
    assert(kui_ui::drawlist_has_text(dl, "2 / 4 frames"));
    assert(kui_ui::drawlist_has_text(dl, "ClientHello"));
    assert(kui_ui::drawlist_has_text(dl, "ServerHello"));
    assert(!kui_ui::drawlist_has_text(dl, "subscribe ticker"));

    // Click chip 2 ("gRPC") -> immediately shows only gRPC frame
    assert(kui_ui::click_eid(ui, kui_packet_dissector::proto_chip_eid(base, 2)));
    draw_pd(pd, ui, dl);
    assert(pd.filtered_frames().len == 1);
    assert(kui_ui::drawlist_has_text(dl, "1 / 4 frames"));
    assert(kui_ui::drawlist_has_text(dl, "InvokeTool"));

    // Case-insensitive programmatic filter ("GRPC" / "ws" / "tls")
    pd.set_protocol_filter("GRPC");
    assert(pd.filtered_frames().len == 1 && pd.filtered_frames()[0].id == "grpc-1");
    pd.set_protocol_filter("ws");
    assert(pd.filtered_frames().len == 1 && pd.filtered_frames()[0].id == "ws-1");
    pd.set_protocol_filter("tls");
    assert(pd.filtered_frames().len == 2);

    // Click "All (4)" restores all frames immediately
    assert(kui_ui::click_eid(ui, kui_packet_dissector::proto_all_eid(base)));
    draw_pd(pd, ui, dl);
    assert(!pd.has_protocol_filter);
    assert(kui_ui::drawlist_has_text(dl, "4 / 4 frames"));
}

// --- Frame Selection, FrameSelected Event & Zero 1-Frame Stale State ---

fn test_frame_selection_events_and_zero_stale_state() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var pd = kui_packet_dissector::new("sel-test", "Protocol frames", kui_packet_dissector::sample_frames());
    let base = kui_packet_dissector::root_eid("sel-test");

    draw_pd(pd, ui, dl);
    assert(pd.selected_frame_id() == "f1");
    assert(kui_ui::drawlist_has_text(dl, "[REDACTED]"));
    assert(!kui_ui::drawlist_has_text(dl, "DEADLINE_EXCEEDED"));

    // Invalid frame selection does not mutate selection or emit event
    pd.select_frame("does-not-exist");
    assert(pd.selected_frame_id() == "f1");
    assert(pd.events.len == 0);

    // Click frame row 2 ("f3") -> immediately updates inspector & emits FrameSelected on SAME frame
    assert(kui_ui::click_eid(ui, kui_packet_dissector::frame_row_eid(base, 2)));
    draw_pd(pd, ui, dl);
    assert(pd.selected_frame_id() == "f3");
    assert(pd.events.len == 1 && pd.events[0].id == "f3");
    assert(kui_ui::drawlist_has_text(dl, "DEADLINE_EXCEEDED"));
    assert(kui_ui::drawlist_has_text(dl, "|{\"error\":\"deadli|"));
    assert(kui_ui::drawlist_has_text(dl, "|ne_exceeded\"}|"));
    assert(!kui_ui::drawlist_has_text(dl, "[REDACTED]"));

    // Click "Errors only" -> immediately shows 1 / 3 frames
    assert(kui_ui::click_eid(ui, kui_packet_dissector::errors_only_eid(base)));
    draw_pd(pd, ui, dl);
    assert(pd.errors_only);
    assert(kui_ui::drawlist_has_text(dl, "1 / 3 frames"));
    assert(kui_ui::drawlist_has_text(dl, "504 gateway timeout"));
    assert(!kui_ui::drawlist_has_text(dl, "POST /v1/messages"));

    // Also click HTTP (chip 0) while Errors only is active -> 0 / 3 frames, inspector hidden
    assert(kui_ui::click_eid(ui, kui_packet_dissector::proto_chip_eid(base, 0)));
    draw_pd(pd, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0 / 3 frames"));
    assert(!kui_ui::drawlist_has_text(dl, "DEADLINE_EXCEEDED"));
    assert(!kui_ui::drawlist_has_text(dl, "[REDACTED]"));

    // Turning off filters restores original selected frame ("f3") without losing selection
    assert(kui_ui::click_eid(ui, kui_packet_dissector::proto_all_eid(base)));
    draw_pd(pd, ui, dl);
    assert(kui_ui::click_eid(ui, kui_packet_dissector::errors_only_eid(base)));
    draw_pd(pd, ui, dl);
    assert(pd.selected_frame_id() == "f3");
    assert(kui_ui::drawlist_has_text(dl, "3 / 3 frames"));
    assert(kui_ui::drawlist_has_text(dl, "DEADLINE_EXCEEDED"));

    // Selecting f1 while errors_only is toggled falls back to displaying f3, then restores f1 on untoggle
    pd.select_frame("f1");
    let drained = pd.take_events();
    assert(drained.len == 1 && drained[0].id == "f1" && pd.events.len == 0);
    pd.set_errors_only(true);
    draw_pd(pd, ui, dl);
    assert(pd.selected_frame_id() == "f1");
    assert(kui_ui::drawlist_has_text(dl, "DEADLINE_EXCEEDED"));
    pd.set_errors_only(false);
    draw_pd(pd, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "[REDACTED]"));
}

// --- Desktop 1280 & Mobile 390 Layout + Scroll Container + Typography Parity ---

fn test_desktop_mobile_layout_scroll_and_typography() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.preview_slot = 0;

    // 1. Desktop 1280x800 via demo() (with p(24.0) wrapper)
    draw_demo(ui, dl, 1280.0, 800.0);
    let base = kui_packet_dissector::root_eid("story-packet-dissector");
    let card_b = ui.bounds_of(base);
    let list_b = ui.bounds_of(kui_packet_dissector::frame_list_eid(base));
    let insp_b = ui.bounds_of(kui_packet_dissector::inspector_eid(base));
    let hex_b = ui.bounds_of(kui_packet_dissector::hex_dump_eid(base));

    assert(card_b.size.width == 940.0);
    assert(card_b.origin.y == 24.0);
    assert(card_b.origin.x == 170.0);
    // Side-by-side layout on desktop: list >= 340px, inspector == 390px, same top row
    assert(list_b.size.width >= 340.0);
    assert(insp_b.size.width == 390.0);
    assert(insp_b.origin.x >= list_b.origin.x + list_b.size.width + 11.5);
    assert(abs(insp_b.origin.y - list_b.origin.y) < 1.0);
    assert(hex_b.size.width == 390.0);

    // Typography check: frame rows 12px Sans, layer fields 11px Sans, hex dump 11px Mono
    var saw_row_proto = false;
    var saw_field_key = false;
    var saw_field_redacted = false;
    var saw_hex_mono = false;
    let warn_col = kui::theme_global().tokens.colors.warning;
    var ti: i64 = 0;
    while ti < dl.texts.len {
        let cmd = dl.texts[ti];
        let txt = dl.text_slice(cmd);
        if txt == "POST /v1/messages" && cmd.size == 12.0 {
            assert(cmd.family == kui_ui::FontFamily.Sans);
            saw_row_proto = true;
        }
        if txt == "channel" {
            assert(cmd.size == 11.0 && cmd.family == kui_ui::FontFamily.Sans);
            saw_field_key = true;
        }
        if txt == "[REDACTED]" {
            assert(cmd.size == 11.0 && cmd.family == kui_ui::FontFamily.Sans);
            assert(cmd.weight == kui_ui::FontWeight.Medium);
            assert(abs(cmd.color.h - warn_col.h) < 0.01 && abs(cmd.color.l - warn_col.l) < 0.01);
            saw_field_redacted = true;
        }
        if find(txt, "0000  50 4f 53 54") >= 0 {
            assert(cmd.size == 11.0 && cmd.family == kui_ui::FontFamily.Mono);
            saw_hex_mono = true;
        }
        ti += 1;
    }
    assert(saw_row_proto && saw_field_key && saw_field_redacted && saw_hex_mono);

    // 2. Mobile 390x900: inspector & list collapse cleanly with zero horizontal overflow
    draw_demo(ui, dl, 390.0, 900.0);
    let mob_card = ui.bounds_of(base);
    let mob_list = ui.bounds_of(kui_packet_dissector::frame_list_eid(base));
    let mob_insp = ui.bounds_of(kui_packet_dissector::inspector_eid(base));
    let mob_hex = ui.bounds_of(kui_packet_dissector::hex_dump_eid(base));
    let mob_row0 = ui.bounds_of(kui_packet_dissector::frame_row_eid(base, 0));

    assert(mob_card.origin.x == 24.0);
    assert(mob_card.origin.x + mob_card.size.width <= 390.0);
    assert(mob_list.origin.x + mob_list.size.width <= mob_card.origin.x + mob_card.size.width);
    assert(mob_insp.origin.x + mob_insp.size.width <= mob_card.origin.x + mob_card.size.width);
    assert(mob_hex.origin.x + mob_hex.size.width <= mob_card.origin.x + mob_card.size.width);
    assert(mob_row0.origin.x + mob_row0.size.width <= mob_list.origin.x + mob_list.size.width + 0.5);
    // Inspector stacks vertically below frame list on 390px mobile
    assert(mob_insp.origin.y >= mob_list.origin.y + mob_list.size.height + 11.0);

    // 3. Scroll container verification: 16 frames clamps height to 340.0 and scrolls on wheel
    var many_frames: kui_packet_dissector::PacketFrame[>..] = [];
    var fi: i64 = 0;
    while fi < 16 {
        let fid = str("frame-", fi + 1);
        let fsum = str("GET /v1/item/", fi + 1);
        many_frames.push(
            kui_packet_dissector::packet_frame(
                fid, fi + 1, kui_packet_dissector::FrameDirection.Outbound, "HTTP", fsum
            ).with_wire_bytes(128).with_rtt_ms(5.2)
        );
        fi += 1;
    }
    var scroll_ui = kui_ui::Ui { .. };
    var scroll_dl = kui_ui::DrawList { .. };
    kui::init(scroll_ui);
    var scroll_pd = kui_packet_dissector::new("scroll-pd", "Many frames", many_frames);
    let sbase = kui_packet_dissector::root_eid("scroll-pd");
    let slist_id = kui_packet_dissector::frame_list_eid(sbase);

    draw_pd(scroll_pd, scroll_ui, scroll_dl, 1280.0, 800.0);
    let slist_b = scroll_ui.bounds_of(slist_id);
    assert(slist_b.size.height <= 340.5 && slist_b.size.height >= 339.5);

    let cx = slist_b.origin.x + slist_b.size.width * 0.5;
    let cy = slist_b.origin.y + slist_b.size.height * 0.5;
    kui_ui::wheel_at(scroll_ui, cx, cy, -3.0);
    draw_pd(scroll_pd, scroll_ui, scroll_dl, 1280.0, 800.0);
    assert(scroll_ui.state_of(slist_id).scroll_y > 0.0);
}

// --- Demo Session Isolation Across Preview Slots & Bilingual Switching ---

fn test_demo_session_isolation_and_localization() {
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.preview_slot = 3;
    ui_b.preview_slot = 4;
    ui_b.chinese = true;

    draw_demo(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Protocol frames"));
    assert(kui_ui::drawlist_has_text(dl_a, "All (3)"));
    assert(kui_ui::drawlist_has_text(dl_a, "Errors only"));
    assert(kui_ui::drawlist_has_text(dl_a, "3 / 3 frames"));

    draw_demo(ui_b, dl_b, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_b, "协议帧分析"));
    assert(kui_ui::drawlist_has_text(dl_b, "全部 (3)"));
    assert(kui_ui::drawlist_has_text(dl_b, "仅异常帧"));
    assert(kui_ui::drawlist_has_text(dl_b, "3 / 3 帧"));

    // Toggle "Errors only" in slot 3 — slot 4 must stay completely unaffected
    let base = kui_packet_dissector::root_eid("story-packet-dissector");
    assert(kui_ui::click_eid(ui_a, kui_packet_dissector::errors_only_eid(base)));
    draw_demo(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "1 / 3 frames"));

    draw_demo(ui_b, dl_b, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_b, "3 / 3 帧"));

    // Toggling language on slot 3 updates title while preserving active filter state
    ui_a.chinese = true;
    draw_demo(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "协议帧分析"));
    assert(kui_ui::drawlist_has_text(dl_a, "1 / 3 帧"));
}
