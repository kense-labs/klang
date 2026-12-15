import std;
import math;
import kgpui from "../vendor/kgpui";
import kui from "../registry";
import kui.components.writing_assistant;

fn wa_frame(
    w: kui_writing_assistant::WritingAssistant&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    vw: f32 = 1280.0,
    vh: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vw, vh);
    let el = w.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn wa_stage_frame(
    w: kui_writing_assistant::WritingAssistant&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    vw: f32,
    vh: f32,
    stage_px: f32,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vw, vh);
    let el = w.render(ui);
    let root = kui_ui::div(ui).size_full().px_pad(stage_px).py_pad(20.0).flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    vw: f32 = 1280.0,
    vh: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vw, vh);
    let el = kui_writing_assistant::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn concat_spans(text: const u8[:], spans: const kui_writing_assistant::StreamSpan[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var idx: i64 = 0;
    while idx < spans.len {
        let sp = spans[idx];
        out.append(text[sp.start..sp.end]);
        idx += 1;
    }
    out
}

fn has_substring(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    var i: i64 = 0;
    let limit = hay.len - needle.len + 1;
    while i < limit {
        var ok = true;
        var j: i64 = 0;
        while j < needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    false
}

fn test_rust_unit_stream_word_splitter_preserves_text_exactness() {
    // 1. Exact port of Rust `stream_word_splitter_preserves_text_exactness`
    let sentence = "Hi Maya — following up on Tuesday's proposal.\nLet's meet at 3 PM.";
    let chunks = kui_writing_assistant::split_stream_words(sentence);
    assert(chunks.len >= 10);
    let rebuilt = concat_spans(sentence, chunks);
    assert(rebuilt == sentence);
    assert(sentence[chunks[0].start..chunks[0].end] == "Hi ");
    assert(sentence[chunks[7].start..chunks[7].end] == "proposal.\n");

    // 2. Leading, repeated, and trailing whitespace preserved byte-for-byte
    let spaced = "  Hello   world!\t\nNext  ";
    let chunks2 = kui_writing_assistant::split_stream_words(spaced);
    assert(chunks2.len == 4);
    assert(concat_spans(spaced, chunks2) == spaced);

    // 3. Empty string yields 0 chunks
    let empty_chunks = kui_writing_assistant::split_stream_words("");
    assert(empty_chunks.len == 0);

    // 4. Multilingual CJK + newline text preserved byte-for-byte
    let bi = "Japanese: 「リアルタイム同期を公開しました。」\nSpanish: «Sincronización en vivo disponible.»";
    let bi_chunks = kui_writing_assistant::split_stream_words(bi);
    assert(bi_chunks.len >= 6);
    assert(concat_spans(bi, bi_chunks) == bi);
}

fn test_rust_unit_sample_responses_and_bilingual_translate() {
    // 1. Exact port of Rust `sample_responder_provides_distinct_retry_variations`
    let a = kui_writing_assistant::sample_writing_response("Polish my email", 0, false);
    let b = kui_writing_assistant::sample_writing_response("Polish my email", 1, false);
    let c = kui_writing_assistant::sample_writing_response("Polish my email", 2, false);
    assert(a != b);
    assert(b != c);
    assert(a != c);

    // 2. English "translate" outputs BOTH Japanese AND Spanish on two lines across all 3 variants
    var att: i64 = 0;
    while att < 3 {
        let tr_s = kui_writing_assistant::sample_writing_response("Translate launch note", att, false);
        assert(has_substring(tr_s, "Japanese: "));
        assert(has_substring(tr_s, "\nSpanish: "));
        att += 1;
    }
    let t0 = kui_writing_assistant::sample_writing_response("translate", 0, false);
    let t1 = kui_writing_assistant::sample_writing_response("translate", 1, false);
    let t2 = kui_writing_assistant::sample_writing_response("translate", 2, false);
    assert(t0 != t1 && t1 != t2 && t0 != t2);
    // Verify bilingual reply & >512-byte CJK/multilingual text fit untruncated in WritingMessage (>= 1024 cap)
    assert(t0.len > 220);
    let long_msg = kui_writing_assistant::message_assistant(t0);
    assert(long_msg.text == t0);
    let huge_str = str(t0, "\n", t1, "\n", t2);
    assert(huge_str.len > 512);
    let huge_msg = kui_writing_assistant::message_assistant(huge_str);
    assert(huge_msg.text == huge_str);

    // 3. Shorter, warm/tone, fallback, and Chinese variants
    assert(has_substring(kui_writing_assistant::sample_writing_response("Make it shorter", 0, false), "Friday"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("Fix the tone", 0, false), "Wednesday"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("Draft a reply", 0, false), "Thursday"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("帮我翻译", 0, true), "English:"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("润色邮件", 0, true), "周四"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("精简篇幅", 0, true), "周五"));
    assert(has_substring(kui_writing_assistant::sample_writing_response("温和一点", 0, true), "周三"));
}

fn test_rust_unit_glow_rasterizer_clean_upper_half_and_drifting_lower_tint() {
    var raw: u8[32256] = [0; 32256];

    // 1. Light mode: exact port of Rust `glow_rasterizer_tints_lower_half_while_preserving_clean_upper_surface`
    kui_writing_assistant::rasterize_glow(false, 1.0, 0.5, raw);
    // Verify EVERY pixel with ny <= 0.36 (y in 0..30) is strictly clean pure white (255, 255, 255, 255)
    var y: i64 = 0;
    while y < 30 {
        var x: i64 = 0;
        while x < 96 {
            let off = (y * 96 + x) * 4;
            assert(raw[off] == 255 && raw[off + 1] == 255 && raw[off + 2] == 255 && raw[off + 3] == 255);
            x += 1;
        }
        y += 1;
    }
    let bot_px = ((84 - 6) * 96 + 48) * 4;
    assert(raw[bot_px] < 252 || raw[bot_px + 1] < 252 || raw[bot_px + 2] < 252);
    assert(raw[bot_px + 3] == 255);

    // 2. Dark mode: upper half strictly pure 0x1c1c1e; lower half tinted brighter than card bg
    var raw_dark: u8[32256] = [0; 32256];
    kui_writing_assistant::rasterize_glow(true, 1.0, 0.5, raw_dark);
    let top_d = (2 * 96 + 48) * 4;
    assert(raw_dark[top_d] == 0x1c && raw_dark[top_d + 1] == 0x1c && raw_dark[top_d + 2] == 0x1e && raw_dark[top_d + 3] == 255);
    let bot_d = ((84 - 6) * 96 + 48) * 4;
    assert(raw_dark[bot_d] > 0x1c || raw_dark[bot_d + 1] > 0x1c || raw_dark[bot_d + 2] > 0x1e);

    // 3. Drift check: t = 0.0 vs t = 3.0 changes lower-half pixels via 3-stop spline motion
    var raw_t0: u8[32256] = [0; 32256];
    var raw_t3: u8[32256] = [0; 32256];
    kui_writing_assistant::rasterize_glow(false, 1.0, 0.0, raw_t0);
    kui_writing_assistant::rasterize_glow(false, 1.0, 3.0, raw_t3);
    var diffs: i64 = 0;
    var di: i64 = (50 * 96) * 4;
    while di < 32256 {
        if raw_t0[di] != raw_t3[di] { diffs += 1; }
        di += 4;
    }
    assert(diffs > 100);

    // 4. Zero intensity keeps entire surface clean card bg
    var raw_zero: u8[32256] = [0; 32256];
    kui_writing_assistant::rasterize_glow(false, 0.0, 1.2, raw_zero);
    assert(raw_zero[bot_px] == 255 && raw_zero[bot_px + 1] == 255 && raw_zero[bot_px + 2] == 255);
}

fn test_rust_unit_submit_retry_accept_and_reset_flow() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 10.0);

    // Exact port of Rust `submit_retry_accept_and_reset_flow`
    var wa = kui_writing_assistant::new("wa-test")
        .with_speech_mode(kui_writing_assistant::SpeechMode.Simulate);
    assert(wa.messages().len == 0);
    assert(!wa.is_streaming());
    assert(!wa.is_listening());

    wa.submit_prompt("Make it shorter");
    assert(wa.messages().len == 2);
    assert(wa.messages()[0].role == kui_writing_assistant::WritingRole.User);
    assert(wa.messages()[1].role == kui_writing_assistant::WritingRole.Assistant);
    assert(wa.is_streaming());

    let first_draft = wa.messages()[1].text;
    wa.retry_last();
    assert(wa.messages()[1].text != first_draft);

    wa.accept_message(1);
    assert(wa.messages()[1].accepted);
    assert(!wa.is_streaming());

    wa.reset_chat();
    assert(wa.messages().len == 0);
    assert(!wa.has_last_prompt);
    assert(wa.copied_idx == -1);

    // Verify all 4 typed events emitted in order: Submitted -> Retried -> Accepted -> NewChat
    assert(wa.events.len == 4);
    let ev0 = match wa.events[0] { Submitted s => s.prompt == "Make it shorter", _ => false };
    let ev1 = match wa.events[1] { Retried r => r.prompt == "Make it shorter" && r.attempt == 1, _ => false };
    let ev2 = match wa.events[2] { Accepted a => a.text.len > 0, _ => false };
    let ev3 = match wa.events[3] { NewChat => true, _ => false };
    assert(ev0 && ev1 && ev2 && ev3);

    kui_ui::set_test_clock(false);
}

fn test_frameless_editor_typing_shift_return_and_return_submit() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);

    var wa = kui_writing_assistant::new("ed-wa");
    let base = kui_writing_assistant::root_eid("ed-wa");
    let ed_id = kui_writing_assistant::editor_eid(base);
    let hit_id = kui_writing_assistant::editor_hit_eid(base);
    let send_id = kui_writing_assistant::send_btn_eid(base);

    wa_frame(wa, ui, dl);
    wa_frame(wa, ui, dl);

    // 1. Frameless inline editor check: NO border, height ~20-28px (NOT 88px render_editor box!)
    let ed_ni = find_node_idx(ui, ed_id);
    assert(ed_ni >= 0);
    assert(ui.nodes[ed_ni].style.border_widths.top == 0.0);
    assert(ui.nodes[ed_ni].style.border_widths.left == 0.0);
    let ed_b = ui.bounds_of(ed_id);
    assert(ed_b.size.height >= 18.0 && ed_b.size.height <= 30.0);

    // Send button hidden when editor is empty
    assert(find_node_idx(ui, send_id) < 0);

    // 2. Click editor hit wrapper -> focuses editor, type text -> Send button appears via presence
    assert(kui_ui::click_eid(ui, hit_id));
    wa_frame(wa, ui, dl);
    assert(ui.is_focused(ed_id));

    kui_ui::type_text(ui, "Translate this update");
    wa_frame(wa, ui, dl);
    assert(kui::text_value(wa.editor) == "Translate this update");
    kui_ui::advance_test_clock(0.25);
    wa_frame(wa, ui, dl);
    assert(find_node_idx(ui, send_id) >= 0);

    // 3. Shift+Return inserts newline WITHOUT submitting, and editor grows taller
    kui_ui::press_key(ui, "Return", true);
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 0);
    assert(kui::text_value(wa.editor) == "Translate this update\n");
    kui_ui::type_text(ui, "into Japanese and Spanish");
    wa_frame(wa, ui, dl);
    let multi_b = ui.bounds_of(ed_id);
    assert(multi_b.size.height > ed_b.size.height + 10.0);

    // 4. Plain Return submits prompt, clears editor, emits Submitted, returns bilingual Japanese+Spanish reply!
    wa.clear_events();
    kui_ui::press_key(ui, "Return", false);
    wa_frame(wa, ui, dl);
    assert(kui::text_value(wa.editor).len == 0);
    assert(wa.messages().len == 2);
    assert(has_substring(wa.messages()[1].text, "Japanese: "));
    assert(has_substring(wa.messages()[1].text, "\nSpanish: "));
    assert(wa.events.len == 1);
    let sub_ok = match wa.events[0] {
        Submitted s => has_substring(s.prompt, "Translate this update\ninto Japanese"),
        _ => false,
    };
    assert(sub_ok);

    // 5. Cmd+Return submits too!
    wa.clear_events();
    ui.set_focus(ed_id, false);
    kui_ui::type_text(ui, "Make it shorter");
    wa_frame(wa, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, meta: true, .. }, "Return");
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 4);
    assert(kui::text_value(wa.editor).len == 0);

    kui_ui::set_test_clock(false);
}

fn test_streaming_shimmer_actions_fold_accept_copy_retry_discard_and_new_chat() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);

    var wa = kui_writing_assistant::new("flow-wa");
    let base = kui_writing_assistant::root_eid("flow-wa");
    let chip0 = kui_writing_assistant::chip_eid(base, 0);
    let new_btn = kui_writing_assistant::new_chat_btn_eid(base);

    wa_frame(wa, ui, dl);
    wa_frame(wa, ui, dl);
    let welcome_body_top = ui.bounds_of(kui_writing_assistant::body_eid(base)).origin.y;
    assert(kui_ui::drawlist_has_text(dl, "What should we write?"));
    assert(kui_ui::drawlist_has_text(dl, "Polish my email"));

    // 1. Click welcome suggestion chip -> enters thinking shimmer phase (< 0.24s)
    assert(kui_ui::click_eid(ui, chip0));
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 2);
    assert(wa.is_streaming());
    // Header height stays strictly constant thanks to reserved 28x28 New Chat slot!
    let chat_body_top = ui.bounds_of(kui_writing_assistant::body_eid(base)).origin.y;
    assert(abs(chat_body_top - welcome_body_top) < 0.5);

    // At +0.10s: still in thinking phase -> pro_shimmer_text renders per-glyph "Drafting…" and actions are hidden
    kui_ui::advance_test_clock(0.10);
    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "D") && kui_ui::drawlist_has_text(dl, "r") && kui_ui::drawlist_has_text(dl, "a"));
    assert(find_node_idx(ui, kui_writing_assistant::accept_btn_eid(base, 1)) < 0);

    // At +0.34s (elapsed 0.44s > 0.24s): word-by-word streaming with partial prefix
    kui_ui::advance_test_clock(0.34);
    wa_frame(wa, ui, dl);
    assert(wa.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Hi Maya"));

    // Finish streaming & open pro_fold (0.24s) + New Chat presence (0.24s)
    kui_ui::advance_test_clock(2.20);
    wa_frame(wa, ui, dl);
    assert(!wa.is_streaming());
    kui_ui::advance_test_clock(0.30);
    wa_frame(wa, ui, dl);

    let accept_id = kui_writing_assistant::accept_btn_eid(base, 1);
    let discard_id = kui_writing_assistant::discard_btn_eid(base, 1);
    let retry_id = kui_writing_assistant::retry_btn_eid(base, 1);
    let copy_id = kui_writing_assistant::copy_btn_eid(base, 1);

    // 2. Verify Accept has hover_bg set, clicking Accept sets accepted + swaps label to "Inserted"
    let acc_ni = find_node_idx(ui, accept_id);
    assert(acc_ni >= 0);
    assert(ui.nodes[acc_ni].has_hover_bg);
    wa.clear_events();
    assert(kui_ui::click_eid(ui, accept_id));
    wa_frame(wa, ui, dl);
    kui_ui::advance_test_clock(0.25);
    wa_frame(wa, ui, dl);
    assert(wa.messages()[1].accepted);
    assert(kui_ui::drawlist_has_text(dl, "Inserted"));
    let acc_ev_ok = match wa.events[0] { Accepted a => a.text == wa.messages()[1].text, _ => false };
    assert(acc_ev_ok);

    // 3. Copy writes REAL text to ui clipboard via `kui::clipboard_write`, shows "Copied", reverts after 1.8s
    wa.clear_events();
    assert(kui_ui::click_eid(ui, copy_id));
    wa_frame(wa, ui, dl);
    assert(kui::clipboard_read(ui) == wa.messages()[1].text);
    assert(ui.clipboard_pending);
    let cp_ev_ok = match wa.events[0] { Copied cp => cp.text == wa.messages()[1].text, _ => false };
    assert(cp_ev_ok);
    kui_ui::advance_test_clock(0.25);
    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    kui_ui::advance_test_clock(1.70);
    wa_frame(wa, ui, dl);
    kui_ui::advance_test_clock(0.22);
    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copy"));

    // 4. Retry generates distinct variation #1 and clears accepted flag
    let prev_draft = wa.messages()[1].text;
    wa.clear_events();
    assert(kui_ui::click_eid(ui, retry_id));
    wa_frame(wa, ui, dl);
    assert(wa.messages()[1].text != prev_draft);
    assert(!wa.messages()[1].accepted);
    let ret_ok = match wa.events[0] { Retried r => r.attempt == 1, _ => false };
    assert(ret_ok);
    kui_ui::advance_test_clock(2.50);
    wa_frame(wa, ui, dl);
    kui_ui::advance_test_clock(0.30);
    wa_frame(wa, ui, dl);

    // 5. Submit 2nd turn -> Discard removes ONLY 2nd turn pair [2, 3], preserving [0, 1]
    wa.submit_prompt("Fix the tone", false, true);
    wa_frame(wa, ui, dl);
    kui_ui::advance_test_clock(0.30);
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 4);
    assert(kui_ui::click_eid(ui, kui_writing_assistant::discard_btn_eid(base, 3)));
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 2);
    assert(has_substring(wa.messages()[0].text, "Polish"));

    // Also verify discarding an unpaired trailing assistant message removes ONLY that message (not previous assistant)
    let unpaired: kui_writing_assistant::WritingMessage[3] = [
        kui_writing_assistant::message_user("First"),
        kui_writing_assistant::message_assistant("Reply one"),
        kui_writing_assistant::message_assistant("Extra reply"),
    ];
    var wa_u = kui_writing_assistant::new("unpaired-wa").with_messages(unpaired);
    wa_u.discard_message(2, true);
    assert(wa_u.messages().len == 2);
    assert(wa_u.messages()[1].text == "Reply one");

    // 6. Discard remaining turn (len <= 2) calls reset_chat cleanly (clears last_prompt & copied_idx)
    kui_ui::advance_test_clock(0.30);
    wa_frame(wa, ui, dl);
    wa.clear_events();
    assert(kui_ui::click_eid(ui, discard_id));
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 0);
    assert(!wa.has_last_prompt);
    assert(wa.copied_idx == -1);
    let nc_ok = match wa.events[0] { NewChat => true, _ => false };
    assert(nc_ok);

    // 7. Submit again, then click New Chat button in header -> resets to welcome
    wa.submit_prompt("Draft a reply", false, true);
    wa_frame(wa, ui, dl);
    kui_ui::advance_test_clock(0.30);
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 2);
    assert(kui_ui::click_eid(ui, new_btn));
    wa_frame(wa, ui, dl);
    assert(wa.messages().len == 0);

    kui_ui::set_test_clock(false);
}

fn test_dictation_applied_words_escape_cancel_mic_keyboard_and_speech_hidden() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);

    var wa = kui_writing_assistant::new("mic-wa")
        .with_dictation("Ship the release notes on Wednesday morning.");
    let base = kui_writing_assistant::root_eid("mic-wa");
    let mic_id = kui_writing_assistant::mic_btn_eid(base);
    let ed_id = kui_writing_assistant::editor_eid(base);

    wa_frame(wa, ui, dl);
    wa_frame(wa, ui, dl);

    // 1. Click Mic -> starts listening, emits DictationToggled(true), applies word 1, draws expanding pulse ring
    wa.clear_events();
    assert(kui_ui::click_eid(ui, mic_id));
    wa_frame(wa, ui, dl);
    assert(wa.is_listening());
    assert(wa.dict_applied_words == 1);
    assert(kui::text_value(wa.editor) == "Ship ");
    let dic_on = match wa.events[0] { DictationToggled dt => dt.listening, _ => false };
    assert(dic_on);

    // Advance to t+0.40s and verify expanding 1.6s pulse ring quad (> 28px) around Mic button AND light active rgba(0x0060e2c4) bar color!
    kui_ui::advance_test_clock(0.05);
    wa_frame(wa, ui, dl);
    let mic_b = ui.bounds_of(mic_id);
    var found_ring = false;
    var found_bar_alpha = false;
    var qi: i64 = 0;
    while qi < dl.quads.len {
        let q = dl.quads[qi];
        if q.border_widths.top > 1.0 && q.rect.size.width > mic_b.size.width + 0.5
            && abs((q.rect.origin.x + q.rect.size.width * 0.5) - (mic_b.origin.x + mic_b.size.width * 0.5)) < 2.0
        {
            found_ring = true;
        }
        if abs(q.rect.size.width - 2.0) < 0.2 && q.rect.size.height >= 3.4 && q.rect.size.height <= 12.2
            && q.fill.a > 0.70 && q.fill.a < 0.85
        {
            found_bar_alpha = true;
        }
        qi += 1;
    }
    assert(found_ring);
    assert(found_bar_alpha);

    // 2. Verify `applied_words` guard: still within word 1 (< 0.14s) does NOT overwrite editor!
    wa.editor.cursor = 2;
    wa.editor.select_all = true;
    kui_ui::advance_test_clock(0.04);
    wa_frame(wa, ui, dl);
    assert(wa.dict_applied_words == 1);
    assert(wa.editor.cursor == 2);
    assert(wa.editor.select_all);

    // Crossing 0.14s advances applied_words to 2 and calls set_text
    kui_ui::advance_test_clock(0.07);
    wa_frame(wa, ui, dl);
    assert(wa.dict_applied_words == 2);
    assert(kui::text_value(wa.editor) == "Ship the ");
    assert(!wa.editor.select_all);

    // 3. Pressing Escape while editor is focused cancels dictation (EditEvent.Cancelled) without submitting!
    wa.clear_events();
    ui.set_focus(ed_id, false);
    kui_ui::press_key(ui, "Escape");
    wa_frame(wa, ui, dl);
    assert(!wa.is_listening());
    assert(wa.messages().len == 0);
    let dic_off = match wa.events[0] { DictationToggled dt => !dt.listening, _ => false };
    assert(dic_off);

    // 4. Focusing Mic button and pressing Return starts dictation; pressing Space stops & submits partial text!
    ui.set_focus(mic_id, true);
    kui_ui::press_key(ui, "Return");
    wa_frame(wa, ui, dl);
    assert(wa.is_listening());
    assert(kui::text_value(wa.editor) == "Ship ");

    ui.set_focus(mic_id, true);
    kui_ui::press_key(ui, "Space");
    wa_frame(wa, ui, dl);
    assert(!wa.is_listening());
    assert(wa.messages().len == 2);
    assert(wa.messages()[0].text == "Ship");

    // 5. Auto-submit when full dictation finishes (7 words * 0.14 + 0.42 = 1.40s)
    wa.reset_chat(true);
    wa_frame(wa, ui, dl);
    assert(kui_ui::click_eid(ui, mic_id));
    wa_frame(wa, ui, dl);
    assert(wa.is_listening());
    kui_ui::advance_test_clock(1.50);
    wa_frame(wa, ui, dl);
    assert(!wa.is_listening());
    assert(wa.messages().len == 2);
    assert(wa.messages()[0].text == "Ship the release notes on Wednesday morning.");

    // 6. SpeechMode.Hidden hides Mic button completely & ignores toggle_dictation!
    var hidden_wa = kui_writing_assistant::new("hidden-mic-wa")
        .with_speech_mode(kui_writing_assistant::SpeechMode.Hidden);
    let hbase = kui_writing_assistant::root_eid("hidden-mic-wa");
    wa_frame(hidden_wa, ui, dl);
    assert(find_node_idx(ui, kui_writing_assistant::mic_btn_eid(hbase)) < 0);
    hidden_wa.toggle_dictation(false, false);
    assert(!hidden_wa.is_listening());

    kui_ui::set_test_clock(false);
}

fn test_builders_loading_empty_reduced_motion_and_multiturn_scroll() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 80.0);

    // 1. Custom persona builders + with_messages
    let custom_chips: kui_writing_assistant::WritingSuggestion[2] = [
        kui_writing_assistant::suggestion_new("tighten", "Tighten copy").with_prompt("Make it shorter"),
        kui_writing_assistant::suggestion_new("warm", "Warmer tone").with_prompt("Fix the tone"),
    ];
    var wa = kui_writing_assistant::new("custom-wa")
        .with_name("Scribe")
        .with_tagline("Editorial copilot.")
        .with_greeting("Ready to revise?")
        .with_placeholder("Describe your edit…")
        .with_suggestions(custom_chips)
        .with_loading(false)
        .with_empty(false);
    assert(!wa.is_loading() && !wa.is_empty());

    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Scribe"));
    assert(kui_ui::drawlist_has_text(dl, "Editorial copilot."));
    assert(kui_ui::drawlist_has_text(dl, "Ready to revise?"));
    assert(kui_ui::drawlist_has_text(dl, "Tighten copy"));
    assert(kui_ui::drawlist_has_text(dl, "Describe your edit…"));

    // 2. Loading skeleton state (340px shimmer card, hides greeting/chips)
    wa.set_loading(true);
    assert(wa.is_loading());
    wa_frame(wa, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Ready to revise?"));
    assert(!kui_ui::drawlist_has_text(dl, "Scribe"));
    wa.set_loading(false);

    // 3. Empty state ("Assistant unavailable" EN / "写作助手暂不可用" ZH)
    wa.set_empty(true);
    assert(wa.is_empty());
    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Assistant unavailable"));
    ui.chinese = true;
    wa_frame(wa, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "写作助手暂不可用"));
    ui.chinese = false;
    wa.set_empty(false);

    // 4. Reduced motion: submit & Mic skip animations immediately
    ui.reduced_motion = true;
    let base = kui_writing_assistant::root_eid("custom-wa");
    wa_frame(wa, ui, dl);
    assert(kui_ui::click_eid(ui, kui_writing_assistant::chip_eid(base, 0)));
    wa_frame(wa, ui, dl);
    assert(!wa.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "Accept"));

    assert(kui_ui::click_eid(ui, kui_writing_assistant::mic_btn_eid(base)));
    wa_frame(wa, ui, dl);
    assert(!wa.is_listening());
    assert(wa.messages().len == 4);
    ui.reduced_motion = false;

    // 5. Multi-turn scroll: 6 turns (12 messages) stay bounded inside 340px body with overflow_y Scroll!
    var turn: i64 = 0;
    while turn < 4 {
        wa.submit_prompt("Polish my follow-up email", false, true);
        turn += 1;
    }
    assert(wa.messages().len == 12);
    wa_frame(wa, ui, dl);
    let scroll_id = kui_writing_assistant::messages_scroll_eid(base);
    let scroll_ni = find_node_idx(ui, scroll_id);
    assert(scroll_ni >= 0);
    assert(ui.nodes[scroll_ni].style.overflow_y == kui_ui::Overflow.Scroll);
    let scroll_b = ui.bounds_of(scroll_id);
    let body_b = ui.bounds_of(kui_writing_assistant::body_eid(base));
    assert(body_b.size.height >= 339.0 && body_b.size.height <= 341.0);
    assert(scroll_b.size.height <= body_b.size.height);

    kui_ui::set_test_clock(false);
}

fn test_desktop_mobile_dark_raster_layout_and_demo_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);

    // Seed a long message pair to verify responsive max widths on desktop & mobile!
    let seeded: kui_writing_assistant::WritingMessage[2] = [
        kui_writing_assistant::message_user("Please polish this long customer follow-up message and confirm our release timeline for Thursday afternoon."),
        kui_writing_assistant::message_assistant("Hi Maya — following up on the proposal we shared on Tuesday. If the scope looks right on your end, let's lock in 15 minutes on Thursday to align on rollout."),
    ];
    var wa = kui_writing_assistant::new("layout-wa").with_messages(seeded);
    let base = kui_writing_assistant::root_eid("layout-wa");
    let body_id = kui_writing_assistant::body_eid(base);

    // 1. Desktop 1280x760: outer root has NO extra padding, card caps at 380px, 96x84 raster glow emitted!
    wa_frame(wa, ui, dl, 1280.0, 760.0);
    wa_frame(wa, ui, dl, 1280.0, 760.0);
    let root_ni = find_node_idx(ui, base);
    assert(root_ni >= 0);
    assert(ui.nodes[root_ni].style.padding.left == 0.0);
    assert(ui.nodes[root_ni].style.padding.top == 0.0);
    let desk_body = ui.bounds_of(body_id);
    assert(desk_body.size.width >= 377.0 && desk_body.size.width <= 380.5);
    assert(dl.rasters.len >= 1);
    assert(dl.rasters[0].width == 96 && dl.rasters[0].height == 84);
    assert(dl.vertices.len > 0);

    // 2. Mobile 390x844 inside AffectProStage 16px horizontal padding (available 358px) in Dark mode
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    wa_stage_frame(wa, ui, dl, 390.0, 844.0, 16.0);
    wa_stage_frame(wa, ui, dl, 390.0, 844.0, 16.0);
    let mob_body = ui.bounds_of(body_id);
    assert(mob_body.size.width >= 350.0 && mob_body.size.width <= 359.0);
    assert(mob_body.origin.x + mob_body.size.width <= 375.0);
    // Verify no node inside message list overflows the mobile card right edge!
    let card_right = mob_body.origin.x + mob_body.size.width + 1.0;
    let scroll_b = ui.bounds_of(kui_writing_assistant::messages_scroll_eid(base));
    assert(scroll_b.origin.x + scroll_b.size.width <= card_right);
    assert(wa.measured_body_w <= 359.0);
    kui::reset_theme();

    // 3. Demo session isolation across preview_slot 0 and preview_slot 1 (unique per-slot editor IDs!)
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    let base0 = kui_writing_assistant::root_eid("writing-assistant");
    let base1 = kui_writing_assistant::root_eid("writing-assistant-1");
    let ed0 = kui_writing_assistant::editor_eid(base0);
    let ed1 = kui_writing_assistant::editor_eid(base1);
    assert(base0 != base1);
    assert(ed0 != ed1);
    assert(find_node_idx(ui0, ed0) >= 0);
    assert(find_node_idx(ui1, ed1) >= 0);

    // Mutate slot 0 via welcome chip click -> slot 1 stays on welcome view!
    assert(kui_ui::click_eid(ui0, kui_writing_assistant::chip_eid(base0, 0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl0, "What should we write?"));
    assert(kui_ui::drawlist_has_text(dl1, "What should we write?"));

    // Fresh session Ui on slot 0 resets cleanly via begin_demo!
    var ui0_fresh = kui_ui::Ui { .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    ui0_fresh.preview_slot = 0;
    kui::init(ui0_fresh);
    demo_frame(ui0_fresh, dl0_fresh, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl0_fresh, "What should we write?"));

    kui_ui::set_test_clock(false);
}

fn main() {
    test_rust_unit_stream_word_splitter_preserves_text_exactness();
    test_rust_unit_sample_responses_and_bilingual_translate();
    test_rust_unit_glow_rasterizer_clean_upper_half_and_drifting_lower_tint();
    test_rust_unit_submit_retry_accept_and_reset_flow();
    test_frameless_editor_typing_shift_return_and_return_submit();
    test_streaming_shimmer_actions_fold_accept_copy_retry_discard_and_new_chat();
    test_dictation_applied_words_escape_cancel_mic_keyboard_and_speech_hidden();
    test_builders_loading_empty_reduced_motion_and_multiturn_scroll();
    test_desktop_mobile_dark_raster_layout_and_demo_session_isolation();
    print("writing_assistant_test: all assertions passed\n");
}
