import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.reasoning_block;

fn is_mounted(ui: const kui_ui::Ui&, eid: u64) -> bool {
    for n in ui.nodes {
        if n.eid == eid { return true; }
    }
    false
}

fn note_frame(st: kui_reasoning_block::ExplanationNote&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 628.0, feedback: i32 = 0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width, 760.0);
    ui.clipboard_result = feedback;
    let el = st.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(d: kui_reasoning_block::ReasoningDemo&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 628.0, feedback: i32 = 0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width, 760.0);
    ui.clipboard_result = feedback;
    let el = d.render_demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_parse_transcript_partial_headings() {
    let p1 = kui_reasoning_block::parse_transcript("## One\nFirst\n\n**Tw");
    assert(p1.len == 1);
    assert(p1[0].heading == "One");
    assert(p1[0].body == "First");

    let p2 = kui_reasoning_block::parse_transcript("## One\nFirst\n**Two**\nSecond");
    assert(p2.len == 2);
    assert(p2[0].heading == "One" && p2[0].body == "First");
    assert(p2[1].heading == "Two" && p2[1].body == "Second");

    // Stray markdown tokens must not leak into preview
    let p3 = kui_reasoning_block::parse_transcript("#\n##\n*\n**partial\nActual line");
    assert(p3.len == 1);
    assert(p3[0].heading == "");
    assert(p3[0].body == "Actual line");
}

fn test_disclosure_stop_and_retry_preserve_stream() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var d = kui_reasoning_block::demo_new(ui);
    let base = kui_ui::eid_hash("reasoning-block");
    let seg_base = kui_ui::eid_hash("reasoning-block:scenario");

    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.8);
    demo_frame(d, ui, dl);

    assert(d.note.state == kui_reasoning_block::NoteState.Live);
    assert(d.note.notes.len > 0);
    assert(!d.note.is_expanded());

    // Clicking Stop must stop the stream without activating disclosure.
    assert(kui_ui::click_eid(ui, kui_reasoning_block::key(base, "action")));
    demo_frame(d, ui, dl);
    assert(!d.note.is_expanded());
    assert(d.note.state == kui_reasoning_block::NoteState.Stopped);
    let stopped_count = d.note.notes.len;
    let stopped_body_len = d.note.notes[stopped_count - 1].body.len;

    kui_ui::advance_test_clock(1.0);
    demo_frame(d, ui, dl);
    assert(d.note.state == kui_reasoning_block::NoteState.Stopped);
    assert(d.note.notes.len == stopped_count);
    assert(d.note.notes[stopped_count - 1].body.len == stopped_body_len);

    // Switch to Finished scenario -> opens with 4 steps and 28x28 copy button.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(seg_base, 1)));
    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.6);
    demo_frame(d, ui, dl);
    assert(d.note.is_expanded());
    assert(d.note.notes.len == 4);
    let copy_b = ui.bounds_of(kui_reasoning_block::key(base, "copy-reasoning"));
    assert(copy_b.size.width == 28.0 && copy_b.size.height == 28.0);
    assert(kui_ui::drawlist_has_text(dl, "Thought for 7s"));

    // Mid-close retargeting: collapse for 65ms, then re-open -> settles expanded.
    let open_h = ui.bounds_of(base).size.height;
    assert(kui_ui::click_eid(ui, kui_reasoning_block::key(base, "toggle")));
    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.065);
    demo_frame(d, ui, dl);
    let mid_h = ui.bounds_of(base).size.height;
    assert(mid_h < open_h && mid_h > 46.0);
    assert(kui_ui::click_eid(ui, kui_reasoning_block::key(base, "toggle")));
    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.6);
    demo_frame(d, ui, dl);
    assert(d.note.is_expanded());
    assert(abs(ui.bounds_of(base).size.height - open_h) < 1.0);

    // Switch to Interrupted -> starts collapsed; clicking Retry restarts Live stream.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(seg_base, 2)));
    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.34);
    demo_frame(d, ui, dl);
    assert(d.note.state == kui_reasoning_block::NoteState.Interrupted);
    assert(!d.note.is_expanded());
    assert(kui_ui::click_eid(ui, kui_reasoning_block::key(base, "action")));
    demo_frame(d, ui, dl);
    kui_ui::advance_test_clock(0.6);
    demo_frame(d, ui, dl);
    assert(d.note.state == kui_reasoning_block::NoteState.Live);
    assert(d.selected == 0);
    assert(!d.note.is_expanded());
    assert(d.note.notes.len < 4);

    kui_ui::set_test_clock(false);
}

fn test_natural_completion_and_visibility_pause() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var d = kui_reasoning_block::demo_new(ui);
    let base = kui_ui::eid_hash("reasoning-block");

    for _ in 0..25 {
        kui_ui::advance_test_clock(0.02);
        demo_frame(d, ui, dl);
    }
    assert(d.note.notes.len > 0);
    let snap_n = d.note.notes.len;
    let snap_len = d.note.notes[snap_n - 1].body.len;

    // Hidden preview must accumulate zero playback time.
    d.note.set_visible(false);
    for _ in 0..30 {
        kui_ui::advance_test_clock(0.18);
        demo_frame(d, ui, dl);
    }
    assert(d.note.notes.len == snap_n);
    assert(d.note.notes[snap_n - 1].body.len == snap_len);

    // Visible again -> streams to natural completion at 4100ms, elapsed=4, expanded=true.
    d.note.set_visible(true);
    for _ in 0..260 {
        kui_ui::advance_test_clock(0.02);
        demo_frame(d, ui, dl);
        if d.note.state == kui_reasoning_block::NoteState.Finished {
            break;
        }
    }
    assert(d.note.state == kui_reasoning_block::NoteState.Finished);
    assert(d.note.elapsed == 4);
    assert(d.note.is_expanded());
    assert(d.note.notes.len == 4);

    // While expanded, waiting 7s must NOT auto-restart the stream.
    for _ in 0..70 {
        kui_ui::advance_test_clock(0.1);
        demo_frame(d, ui, dl);
    }
    assert(d.note.state == kui_reasoning_block::NoteState.Finished);
    assert(ui.bounds_of(kui_reasoning_block::key(base, "copy-reasoning")).size.width == 28.0);

    // Folding it and calling repeated set_state(Finished) must preserve collapsed choice.
    assert(kui_ui::click_eid(ui, kui_reasoning_block::key(base, "toggle")));
    demo_frame(d, ui, dl);
    assert(!d.note.is_expanded());
    d.note.set_state(kui_reasoning_block::NoteState.Finished);
    assert(!d.note.is_expanded());

    // Once folded, playback resumes and restarts Live after 6.5s (10600ms total).
    for _ in 0..70 {
        kui_ui::advance_test_clock(0.1);
        demo_frame(d, ui, dl);
    }
    assert(d.note.state == kui_reasoning_block::NoteState.Live);

    kui_ui::set_test_clock(false);
}

fn test_live_preview_overflow_fade_and_mobile_layout() {
    let modes: kui::ThemeMode[2] = [kui::ThemeMode.Dark, kui::ThemeMode.Light];
    let reds: bool[2] = [false, true];
    for mode in modes {
        for red in reds {
            var ui = kui_ui::Ui { .. };
            var dl = kui_ui::DrawList { .. };
            kui::reset_theme();
            kui::init(ui);
            kui::theme_global_mut().set_mode(mode);
            ui.reduced_motion = red;
            kui_ui::set_test_clock(true, 1.0);

            var notes: kui_reasoning_block::NoteStep[..16] = [];
            notes.push(kui_reasoning_block::note_step("", "Short."));
            var st = kui_reasoning_block::new("notes", notes);
            let base = kui_ui::eid_hash("notes");
            let preview_id = kui_reasoning_block::key(base, "live-preview");
            let fade_id = kui_reasoning_block::key(base, "live-preview-fade");

            note_frame(st, ui, dl, 628.0);
            kui_ui::advance_test_clock(0.02);
            note_frame(st, ui, dl, 628.0);
            // Short 1-line text must NOT mount the top fade.
            assert(!is_mounted(ui, fade_id));

            // Multi-line overflow text MUST mount the 16px top fade aligned to the 40px preview.
            st.set_transcript("A line.\nAnother line.\nThe latest line.");
            for _ in 0..5 {
                kui_ui::advance_test_clock(0.05);
                note_frame(st, ui, dl, 628.0);
            }
            assert(is_mounted(ui, fade_id));
            let preview_b = ui.bounds_of(preview_id);
            let fade_b = ui.bounds_of(fade_id);
            assert(preview_b.size.height == 40.0);
            assert(fade_b.size.height == 16.0);
            assert(abs(fade_b.origin.x - preview_b.origin.x) < 0.5);
            assert(abs(fade_b.origin.y - preview_b.origin.y) < 0.5);
            assert(abs(fade_b.size.width - preview_b.size.width) < 0.5);

            // Mobile width (390px) fits inside viewport without horizontal overflow.
            note_frame(st, ui, dl, 390.0);
            let mobile_card = ui.bounds_of(base);
            assert(mobile_card.size.width <= 390.0 && mobile_card.size.width >= 350.0);

            // Expanding unmounts the live preview fade after fold settles.
            st.set_expanded(true, red);
            note_frame(st, ui, dl, 628.0);
            kui_ui::advance_test_clock(1.3);
            note_frame(st, ui, dl, 628.0);
            assert(!is_mounted(ui, fade_id));
        }
    }
    kui_ui::set_test_clock(false);
}

fn test_async_copy_feedback_and_plain_variant() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.clipboard_async = true;
    kui_ui::set_test_clock(true, 1.0);

    var notes: kui_reasoning_block::NoteStep[..16] = [];
    notes.push(kui_reasoning_block::note_step("Step A", "First body"));
    notes.push(kui_reasoning_block::note_step("Step B", "Second body"));
    var st = kui_reasoning_block::new("plain-note", notes).plain_on(kui_ui::rgb(0x181818));
    st.elapsed = 3;
    st.set_state(kui_reasoning_block::NoteState.Finished);
    let base = kui_ui::eid_hash("plain-note");
    let copy_id = kui_reasoning_block::key(base, "copy-reasoning");

    note_frame(st, ui, dl);
    kui_ui::advance_test_clock(0.5);
    note_frame(st, ui, dl);
    assert(st.is_plain && st.has_surrounding_color && st.is_expanded());

    // Click copy -> pending async write with all headings + bodies joined by "\n\n".
    assert(kui_ui::click_eid(ui, copy_id));
    note_frame(st, ui, dl);
    assert(ui.clipboard_pending);
    assert(ui.clipboard_buf == "Step A\n\nFirst body\n\nStep B\n\nSecond body");
    assert(st.copying && st.copied == 0);

    // Async failure -> copied = -1.
    note_frame(st, ui, dl, 628.0, -1);
    assert(!st.copying && st.copied == -1);

    // Retry copy -> async success -> copied = 1, then resets to 0 after 1.6s.
    assert(kui_ui::click_eid(ui, copy_id));
    note_frame(st, ui, dl);
    note_frame(st, ui, dl, 628.0, 1);
    assert(!st.copying && st.copied == 1);

    kui_ui::advance_test_clock(1.65);
    note_frame(st, ui, dl);
    assert(st.copied == 0);

    kui_ui::set_test_clock(false);
}
