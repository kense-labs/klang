// ReasoningBlock (ExplanationNote) — Stream public progress notes and disclose their completed transcript.
// Direct 1:1 pure-K port of upstream KUI `registry/src/components/reasoning_block.rs`
// and `apps/story/src/family_story/operations/reasoning.rs` ("reasoning-block").

namespace kui_reasoning_block;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.kense_mark;
import primitives.clipboard;
import primitives.ops_surface;
import primitives.presentation;

enum NoteState {
    Live,
    Finished,
    Stopped,
    Interrupted,
}

struct StopRequested {}
struct RetryRequested {}

enum NoteEvent {
    StopRequested,
    RetryRequested,
}

struct NoteStep {
    heading: u8[..128] = [],
    body: u8[..1024] = [],
}

fn set_buf128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = min(src.len, 128);
    for i in 0..n { dst.push(src[i]); }
}

fn set_buf256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = min(src.len, 256);
    for i in 0..n { dst.push(src[i]); }
}

fn set_buf1024(dst: u8[..1024]&, src: const u8[:]) {
    dst.clear();
    let n = min(src.len, 1024);
    for i in 0..n { dst.push(src[i]); }
}

fn note_step(heading: const u8[:], body: const u8[:]) -> NoteStep {
    var s = NoteStep { .. };
    set_buf128(s.heading, heading);
    set_buf1024(s.body, body);
    s
}

struct InkChunk {
    start: i64 = 0,
    end: i64 = 0,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

struct ParagraphInk {
    prev_len: i64 = 0,
    prev_hash: u64 = 0,
    chunks: InkChunk[..8] = [],
}

struct ExplanationNote {
    id_str: const u8[:] = "reasoning-block",
    notes: NoteStep[..16] = [],
    elapsed: i64 = 0,
    state: NoteState = NoteState.Live,
    error: u8[..256] = [],
    expanded: bool = false,
    is_plain: bool = false,
    has_surrounding_color: bool = false,
    surrounding_color: kgpui::Hsla = kgpui::Hsla { .. },
    preview_height: f32 = 0.0,
    preview_y: kui_ui::Slide = kui_ui::Slide {},
    chevron: kui_ui::Slide = kui_ui::Slide {},
    seconds: kui::RollingNumber = kui::RollingNumber {},
    shimmer: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    ink: ParagraphInk[..16] = [],
    visible: bool = true,
    copying: bool = false,
    // 0 = none, 1 = copied ok, -1 = copy failed
    copied: i32 = 0,
    copy_done_at: f64 = -1.0,
    generation: u64 = 0,
    copy_generation: u64 = 0,
    retry_pending: bool = false,
    events: NoteEvent[..4] = [],
}

fn hash_bytes(s: const u8[:], len: i64) -> u64 {
    var h: u64 = 14695981039346656037;
    let n = min(s.len, len);
    for i in 0..n {
        h ^= s[i];
        h *= 1099511628211;
    }
    h
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn is_ascii_space(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && is_ascii_space(s[a]) { a += 1; }
    while b > a && is_ascii_space(s[b - 1]) { b -= 1; }
    s[a..b]
}

fn starts_with(s: const u8[:], pfx: const u8[:]) -> bool {
    if pfx.len > s.len { return false; }
    for i in 0..pfx.len {
        if s[i] != pfx[i] { return false; }
    }
    true
}

fn ends_with(s: const u8[:], sfx: const u8[:]) -> bool {
    if sfx.len > s.len { return false; }
    let off = s.len - sfx.len;
    for i in 0..sfx.len {
        if s[off + i] != sfx[i] { return false; }
    }
    true
}

fn eq_str(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

// Parse only the simple heading and paragraph syntax used in progress notes.
// Exact 1:1 port of Rust `reasoning_block::parse_transcript`.
fn parse_transcript(text: const u8[:]) -> NoteStep[..16] {
    var steps: NoteStep[..16] = [];
    var heading: u8[..128] = [];
    var body: u8[..1024] = [];

    var pos: i64 = 0;
    while pos <= text.len {
        var end = pos;
        while end < text.len && text[end] != '\n' {
            end += 1;
        }
        let raw_line = text[pos..end];
        let line = trim_slice(raw_line);

        var has_title = false;
        var title_slice: const u8[:] = "";
        if starts_with(line, "## ") {
            has_title = true;
            title_slice = line[3..line.len];
        } else if line.len >= 4 && starts_with(line, "**") && ends_with(line, "**") {
            has_title = true;
            title_slice = line[2..line.len - 2];
        }

        if has_title {
            if (heading.len > 0 || body.len > 0) && steps.len < 16 {
                steps.push(note_step(heading, trim_slice(body)));
                heading.clear();
                body.clear();
            }
            set_buf128(heading, trim_slice(title_slice));
        } else if line.len == 0 && body.len > 0 {
            if steps.len < 16 {
                steps.push(note_step(heading, trim_slice(body)));
            }
            heading.clear();
            body.clear();
        } else if line.len > 0
            && !starts_with(line, "**")
            && !eq_str(line, "*")
            && !eq_str(line, "#")
            && !eq_str(line, "##")
        {
            if body.len > 0 && body.len < 1024 {
                body.push('\n');
            }
            for i in 0..line.len {
                if body.len >= 1024 { break; }
                body.push(line[i]);
            }
        }

        if end >= text.len { break; }
        pos = end + 1;
    }

    let trimmed_body = trim_slice(body);
    if (heading.len > 0 || trimmed_body.len > 0) && steps.len < 16 {
        steps.push(note_step(heading, trimmed_body));
    }
    steps
}

fn new(id: const u8[:] = "reasoning-block", notes: NoteStep[..16] = []) -> ExplanationNote {
    var st = ExplanationNote {
        id_str: id,
        elapsed: 0,
        state: NoteState.Live,
        expanded: false,
        is_plain: false,
        has_surrounding_color: false,
        preview_height: 0.0,
        preview_y: kui_ui::slide_new(0.0),
        chevron: kui_ui::slide_new(0.0),
        seconds: kui::rolling_number_new(0.0),
        shimmer: kui_ui::phase_clock_new(),
        visible: true,
        copying: false,
        copied: 0,
        copy_done_at: -1.0,
        generation: 0,
        copy_generation: 0,
        retry_pending: false,
        ..
    };
    st.notes = notes;
    st
}

// Replace a cumulative streaming snapshot, preserving complete headings and paragraphs.
fn set_transcript(st: ExplanationNote&, text: const u8[:]) {
    st.notes = parse_transcript(text);
}

// Set inside an existing message surface.
fn plain(st: ExplanationNote) -> ExplanationNote {
    ExplanationNote { is_plain: true, ..st }
}

// Embed on a custom message background, keeping the live text fade color-matched.
fn plain_on(st: ExplanationNote, background: kgpui::Hsla) -> ExplanationNote {
    ExplanationNote {
        is_plain: true,
        has_surrounding_color: true,
        surrounding_color: background,
        ..st
    }
}

// Suspend decorative frames when the host hides this conversation.
fn set_visible(st: ExplanationNote&, visible: bool) {
    st.visible = visible;
}

fn is_expanded(st: const ExplanationNote&) -> bool {
    st.expanded
}

fn set_error(st: ExplanationNote&, err: const u8[:]) {
    set_buf256(st.error, err);
}

fn clear_error(st: ExplanationNote&) {
    st.error.clear();
}

fn set_expanded(st: ExplanationNote&, open: bool, rm: bool = false) {
    let reduced = rm || kui::disabled_motion();
    if st.expanded != open {
        for i in 0..st.ink.len {
            st.ink[i].chunks.clear();
        }
    }
    st.expanded = open;
    st.chevron.duration(if open { 1.0 } else { 0.0 }, 0.26, reduced);
}

fn live_seconds(st: const ExplanationNote&) -> i64 {
    if st.elapsed == 0 && st.shimmer.start_secs >= 0.0 {
        let age = st.shimmer.age(false);
        return max(0, floor(age) as i64);
    }
    st.elapsed
}

// Reveal the full transcript on completion. Repeated completion updates preserve the reader's choice.
fn set_state(st: ExplanationNote&, state: NoteState, rm: bool = false) {
    let reduced = rm || kui::disabled_motion();
    if state == NoteState.Finished && st.state == NoteState.Finished {
        return;
    }
    if st.state == NoteState.Live && state != NoteState.Live && st.elapsed == 0 {
        st.elapsed = st.live_seconds();
    }
    st.state = state;
    st.generation += 1;
    st.copying = false;
    st.copied = 0;
    st.copy_done_at = -1.0;
    st.retry_pending = false;
    if state != NoteState.Interrupted {
        st.error.clear();
    }
    if state == NoteState.Live {
        st.ink.clear();
        st.preview_height = 0.0;
        st.preview_y.reset(0.0);
        st.shimmer.restart(false);
        st.seconds = kui::rolling_number_new(st.elapsed);
    }
    st.set_expanded(state == NoteState.Finished, reduced);
}

fn ink_update(ink: ParagraphInk&, text: const u8[:], reduced: bool) {
    // Retain chunks younger than 0.14s.
    var kept: InkChunk[..8] = [];
    for c in ink.chunks {
        if c.clock.age(false) < 0.14 {
            kept.push(c);
        }
    }
    ink.chunks = kept;

    let h = hash_bytes(text, text.len);
    if text.len == ink.prev_len && h == ink.prev_hash {
        return;
    }
    var start: i64 = 0;
    if text.len >= ink.prev_len && hash_bytes(text, ink.prev_len) == ink.prev_hash {
        start = ink.prev_len;
    } else {
        ink.chunks.clear();
        start = 0;
    }
    if start < text.len && !reduced {
        var clk = kui_ui::phase_clock_new();
        clk.restart(false);
        if ink.chunks.len == 8 {
            for i in 0..7 { ink.chunks[i] = ink.chunks[i + 1]; }
            ink.chunks[7] = InkChunk { start: start, end: text.len, clock: clk };
        } else {
            ink.chunks.push(InkChunk { start: start, end: text.len, clock: clk });
        }
    }
    ink.prev_len = text.len;
    ink.prev_hash = h;
}

// Compute current fade opacity for the newest active chunk of a paragraph and schedule frames if animating.
fn ink_tail_opacity(ink: ParagraphInk&, ui: kui_ui::Ui&, reduced: bool) -> f32 {
    if reduced || ink.chunks.len == 0 { return 1.0; }
    var latest_op: f32 = 1.0;
    for i in 0..ink.chunks.len {
        let t, active = ink.chunks[i].clock.time(0.14, reduced);
        if active { ui.request_animation_frame(); }
        let op = kui_ui::clamp01(t / 0.14);
        if i == ink.chunks.len - 1 {
            latest_op = op;
        }
    }
    latest_op
}

fn build_label(st: const ExplanationNote&, ui: const kui_ui::Ui&, out: u8[..96]&) {
    out.clear();
    var dur: u8[..32] = [];
    if st.elapsed >= 60 {
        format(dur, st.elapsed / 60, "m ", st.elapsed % 60, "s");
    } else {
        format(dur, st.elapsed, "s");
    }
    match st.state {
        Live => {
            out.append(kui::tr(ui, "Thinking", "正在思考"));
        },
        Finished => {
            if st.elapsed == 0 {
                out.append(kui::tr(ui, "Thought process", "思考过程"));
            } else {
                out.append(kui::tr(ui, "Thought for", "思考用时"));
                out.push(' ');
                out.append(dur);
            }
        },
        Stopped => {
            out.append(kui::tr(ui, "Stopped after", "已停止，用时"));
            out.push(' ');
            out.append(dur);
        },
        Interrupted => {
            out.append(kui::tr(ui, "Thinking interrupted", "思考中断"));
        },
    }
}

fn build_copy_text(st: const ExplanationNote&, out: u8[>..]&) {
    out.resize(0);
    for i in 0..st.notes.len {
        let h = st.notes[i].heading;
        let b = st.notes[i].body;
        if h.len > 0 {
            if out.len > 0 { out.append("\n\n"); }
            out.append(h);
        }
        if b.len > 0 {
            if out.len > 0 { out.append("\n\n"); }
            out.append(b);
        }
    }
}

fn key(base: u64, name: const u8[:]) -> u64 {
    kui_ui::eid_child(base, name)
}

fn fold_wrap(ui: kui_ui::Ui&, content_id: u64, amount: f32, estimate: f32, parent_gap: f32, content: kui_ui::El) -> kui_ui::El {
    let measured = ui.bounds_of(content_id).size.height;
    let h = if measured > 0.0 { measured } else { estimate };
    var shell = kui_ui::div(ui)
        .mt(-parent_gap * (1.0 - amount))
        .w_full()
        .flex_none()
        .flex_col()
        .opacity(amount);
    if amount < 0.999 {
        shell = shell.h(h * amount).overflow_hidden();
    }
    shell.child(
        kui_ui::div(ui)
            .id_u64(content_id)
            .w_full()
            .flex_none()
            .flex_col()
            .child(content)
    )
}

fn live_preview_el(st: ExplanationNote&, ui: kui_ui::Ui&, base: u64, rm: bool) -> kui_ui::El {
    let p = kui::paint_get();
    let preview_id = key(base, "live-preview");
    let content_id = key(base, "live-preview-content");
    let fade_id = key(base, "live-preview-fade");

    var content_col = kui_ui::div(ui).w_full().flex_col().gap(0.0);
    var any_body = false;
    for i in 0..st.notes.len {
        if st.notes[i].body.len == 0 { continue; }
        any_body = true;
        var col = p.secondary;
        if st.state == NoteState.Live && i < st.ink.len {
            let op = ink_tail_opacity(st.ink[i], ui, rm);
            // Newly introduced paragraph fades in smoothly over 140ms; ongoing chunks pulse softly without disrupting line wrap.
            if st.ink[i].chunks.len > 0 && st.ink[i].chunks[st.ink[i].chunks.len - 1].start == 0 {
                col = p.secondary.opacity(op);
            }
        }
        content_col = content_col.child(
            kui_ui::text_el(ui, st.notes[i].body)
                .w_full()
                .text_size(14.0)
                .line_height(20.0)
                .text_color(col)
        );
    }

    let measured = if any_body { ui.bounds_of(content_id).size.height } else { 0.0 };
    if measured > 0.0 && abs(measured - st.preview_height) > 0.05 {
        st.preview_height = measured;
        ui.request_animation_frame();
    } else if !any_body {
        st.preview_height = 0.0;
    }

    st.preview_y.duration(max(0.0, st.preview_height - 40.0), 0.24, rm);
    let y, y_mov = st.preview_y.value(rm);
    if y_mov { ui.request_animation_frame(); }

    let overflow = st.preview_height > 40.0;
    let surface = if st.has_surrounding_color { st.surrounding_color } else { p.panel };

    var box = kui_ui::div(ui)
        .id_u64(preview_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Expand reasoning", "展开思考过程"))
        .tab_index(0)
        .relative()
        .h(40.0)
        .w_full()
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .id_u64(content_id)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(-y)
                .flex_col()
                .child(content_col)
        );

    if overflow {
        box = box.child(
            kui_ui::div(ui)
                .id_u64(fade_id)
                .absolute()
                .top(0.0)
                .left(0.0)
                .right(0.0)
                .h(16.0)
                .bg_gradient(surface, surface.opacity(0.0), (PI as f32) * 0.5)
        );
    }
    box
}

fn transcript_el(st: ExplanationNote&, ui: kui_ui::Ui&, base: u64, rm: bool) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let live = st.state == NoteState.Live;

    var steps = kui_ui::div(ui).w_full().relative().flex_col().gap(14.0);
    for i in 0..st.notes.len {
        var step_el = kui_ui::div(ui)
            .relative()
            .w_full()
            .pl(20.0)
            .flex_col()
            .gap(0.0)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(-3.5)
                    .top(8.0)
                    .size(7.0)
                    .rounded_full()
                    .border_1()
                    .border_color(p.faint)
                    .bg(p.panel)
            );
        if st.notes[i].heading.len > 0 {
            step_el = step_el.child(
                kui_ui::text_el(ui, st.notes[i].heading)
                    .text_size(14.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.ink)
            );
        }
        var body_col = p.secondary;
        if live && i < st.ink.len {
            let op = ink_tail_opacity(st.ink[i], ui, rm);
            if st.ink[i].chunks.len > 0 && st.ink[i].chunks[st.ink[i].chunks.len - 1].start == 0 {
                body_col = p.secondary.opacity(op);
            }
        }
        step_el = step_el.child(
            kui_ui::text_el(ui, st.notes[i].body)
                .text_size(14.0)
                .line_height(22.0)
                .text_color(body_col)
        );
        steps = steps.child(step_el);
    }

    var foot_g = kui::Glyph.Clock;
    var foot_ink = p.secondary;
    match st.state {
        Finished => {
            foot_g = kui::Glyph.Check;
            foot_ink = p.success;
        },
        Stopped => {
            foot_g = kui::Glyph.Pause;
            foot_ink = p.secondary;
        },
        Interrupted => {
            foot_g = kui::Glyph.Alert;
            foot_ink = p.danger;
        },
        Live => {},
    }
    let foot_text: const u8[:] = match st.state {
        Finished => kui::tr(ui, "Done", "已完成"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
        Interrupted => if st.error.len > 0 {
            st.error
        } else {
            kui::tr(ui, "The stream was interrupted.", "连接中断，请重试。")
        },
        Live => kui::tr(ui, "Thinking", "正在思考"),
    };

    let copy_mark = if st.copied > 0 {
        kui::Glyph.Check
    } else if st.copied < 0 {
        kui::Glyph.Alert
    } else {
        kui::Glyph.Copy
    };
    let copy_label = if st.copied > 0 {
        kui::tr(ui, "Copied", "已复制")
    } else if st.copied < 0 {
        kui::tr(ui, "Copy failed, retry", "复制失败，重试")
    } else {
        kui::tr(ui, "Copy reasoning", "复制思考过程")
    };

    let copy_id = key(base, "copy-reasoning");
    let copy_btn = kui_ui::div(ui)
        .id_u64(copy_id)
        .role(kgpui::Role.Button)
        .aria_label(copy_label)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .child(kui::glyph_icon(ui, copy_mark, 14.0, p.secondary));

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(11.0)
        .pt(1.0)
        .pb(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .ml(10.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .child(steps)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::glyph_icon(ui, foot_g, 14.0, foot_ink))
                .child(
                    kui_ui::text_el(ui, foot_text)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(12.0)
                        .line_height(17.0)
                        .text_color(p.secondary)
                )
                .child(copy_btn)
        )
}

fn shimmer_caption_el(ui: kui_ui::Ui&, label: const u8[:], phase: f32, p: kui::Paint) -> kui_ui::El {
    // Count UTF-8 characters for sweep positioning matching Rust `label.char_indices().enumerate()`.
    var count: i64 = 0;
    var scan: i64 = 0;
    while scan < label.len {
        let _, nxt = kui_ui::utf8_next(label, scan);
        count += 1;
        scan = nxt;
    }
    let n: f32 = max(1, count);
    let center = phase * 1.8 - 0.4;
    var row = kui_ui::div(ui).flex_row().items_center().gap(0.0).h(20.0);
    var pos: i64 = 0;
    var idx: i64 = 0;
    while pos < label.len {
        let _, nxt = kui_ui::utf8_next(label, pos);
        let x: f32 = idx / n;
        let strength = kui_ui::clamp01(1.0 - abs(x - center) / 0.34);
        let col = kui_ui::mix_color(p.secondary, p.ink, strength);
        row = row.child(
            kui_ui::text_el(ui, label[pos..nxt])
                .text_size(14.0)
                .line_height(20.0)
                .text_color(col)
                .whitespace_nowrap()
        );
        pos = nxt;
        idx += 1;
    }
    row
}

fn render(st: ExplanationNote&, ui: kui_ui::Ui&) -> kui_ui::El {
    st.events.clear();
    let p = kui::paint_get();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);

    let toggle_id = key(base, "toggle");
    let action_id = key(base, "action");
    let chevron_id = key(base, "chevron");
    let preview_id = key(base, "live-preview");
    let copy_id = key(base, "copy-reasoning");

    // Process pointer/keyboard interactions on existing control IDs.
    if ui.was_clicked(toggle_id) || ui.was_clicked(chevron_id) {
        st.set_expanded(!st.expanded, rm);
    }
    if ui.was_clicked(preview_id) && st.state == NoteState.Live && !st.expanded {
        st.set_expanded(true, rm);
    }
    if ui.was_clicked(action_id) {
        if st.state == NoteState.Live {
            st.set_state(NoteState.Stopped, rm);
            if st.events.len < 4 { st.events.push(NoteEvent.StopRequested); }
        } else if st.state == NoteState.Interrupted && !st.retry_pending {
            st.retry_pending = true;
            if st.events.len < 4 { st.events.push(NoteEvent.RetryRequested); }
        }
    }

    // Async clipboard copy with 1.6s feedback reset and generation guarding.
    let copy_clicked = st.expanded && ui.was_clicked(copy_id) && !st.copying;
    var copy_buf: u8[>..] = [];
    if copy_clicked {
        st.copying = true;
        st.generation += 1;
        st.copy_generation = st.generation;
        st.build_copy_text(copy_buf);
    }
    let fb = kui::copy_feedback(ui, copy_id, copy_buf, copy_clicked);
    if st.copying && fb != 0 {
        if st.copy_generation == st.generation {
            st.copying = false;
            st.copied = if fb > 0 { 1 } else { -1 };
            st.copy_done_at = kui_ui::now_secs();
            ui.request_animation_frame();
        } else {
            st.copying = false;
        }
    }
    if st.copied != 0 && st.copy_done_at >= 0.0 {
        let elapsed_fb = kui_ui::now_secs() - st.copy_done_at;
        if elapsed_fb >= 1.6 {
            st.copied = 0;
            st.copy_done_at = -1.0;
        } else {
            ui.request_animation_frame();
        }
    }

    let live = st.state == NoteState.Live;
    if live {
        while st.ink.len < st.notes.len {
            st.ink.push(ParagraphInk { .. });
        }
        while st.ink.len > st.notes.len {
            let _ = st.ink.pop();
        }
        for i in 0..st.notes.len {
            ink_update(st.ink[i], st.notes[i].body, rm);
        }
    }

    if live && st.shimmer.start_secs < 0.0 {
        st.shimmer.restart(false);
    }

    var label: u8[..96] = [];
    st.build_label(ui, label);

    var has_notes = false;
    for i in 0..st.notes.len {
        if st.notes[i].heading.len > 0 || st.notes[i].body.len > 0 {
            has_notes = true;
            break;
        }
    }

    let chevron_v, chevron_mov = st.chevron.value(rm);
    if chevron_mov { ui.request_animation_frame(); }
    let angle = chevron_v * PI;

    let seconds = st.live_seconds();
    let display_sec: f32 = if seconds < 60 { seconds } else { seconds % 60 };
    st.seconds.update(display_sec, rm);

    // Keep swap_label state synchronized every frame so state transitions crossfade smoothly.
    let swap_el = kui::ops_swap_label(ui, key(base, "thinking-heading"), label, 14.0, p.ink, 20.0);
    let caption = if live && st.visible && !rm {
        let age = st.shimmer.age(false);
        let phase = (age - floor(age / 2.0) * 2.0) / 2.0;
        ui.request_animation_frame();
        shimmer_caption_el(ui, label, phase, p)
    } else {
        swap_el
    };

    let mark_el = kui_ui::div(ui)
        .id_u64(key(base, "kense-mark"))
        .role(kgpui::Role.Image)
        .aria_label("Kense")
        .size(18.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::kense_mark(ui, 22.0, kui::theme_global().mode == kui::ThemeMode.Dark));

    var heading = kui_ui::div(ui)
        .min_w(0.0)
        .flex_1()
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(mark_el);

    if st.state == NoteState.Interrupted {
        heading = heading.child(kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger));
    }
    heading = heading.child(
        kui_ui::div(ui)
            .min_w(0.0)
            .overflow_hidden()
            .child(caption)
    );
    if live {
        var sec_row = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(0.0)
            .min_w(28.0);
        if seconds >= 60 {
            var mbuf: u8[..24] = [];
            format(mbuf, seconds / 60, "m ");
            sec_row = sec_row.child(kui_ui::text_el(ui, mbuf).text_size(12.0).line_height(14.4).text_color(p.faint).whitespace_nowrap());
        }
        sec_row = sec_row
            .child(st.seconds.render(ui, 12.0, p.faint))
            .child(kui_ui::text_el(ui, "s").text_size(12.0).line_height(14.4).text_color(p.faint).whitespace_nowrap());
        heading = heading.child(sec_row);
    }

    let toggle = kui_ui::div(ui)
        .id_u64(toggle_id)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .expanded(st.expanded)
        .tab_index(0)
        .h_full()
        .min_w(0.0)
        .flex_1()
        .flex_row()
        .items_center()
        .rounded(radius)
        .cursor_pointer()
        .focus_ring(p.faint)
        .child(heading);

    var header = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(44.0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(toggle);

    if live || st.state == NoteState.Interrupted {
        let act_text = if live { kui::tr(ui, "Stop", "停止") } else { kui::tr(ui, "Retry", "重试") };
        var act_btn = kui_ui::div(ui)
            .id_u64(action_id)
            .role(kgpui::Role.Button)
            .aria_label(act_text)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .rounded(radius)
            .cursor_pointer()
            .border_1()
            .border_color(p.line)
            .hover_bg(p.hover)
            .focus_ring(p.ink);
        if live {
            act_btn = act_btn.child(kui_ui::div(ui).size(6.0).bg(p.secondary));
        }
        act_btn = act_btn.child(
            kui_ui::text_el(ui, act_text)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.ink)
                .whitespace_nowrap()
        );
        header = header.child(act_btn);
    }

    header = header.child(
        kui_ui::div(ui)
            .id_u64(chevron_id)
            .h_full()
            .px_pad(2.0)
            .flex_none()
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(kui::glyph_chevron_rotated(ui, 14.0, p.faint, angle))
    );

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(label)
        .w_full()
        .max_w(522.0)
        .flex_col()
        .gap(0.0)
        .text_size(14.0)
        .line_height(20.0)
        .text_color(p.ink);

    if !st.is_plain {
        card = card
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .bg(p.panel)
            .px_pad(16.0);
    }

    card = card
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "status"))
                .role(kgpui::Role.Status)
                .aria_label(label)
                .absolute()
                .size(0.0)
                .overflow_hidden()
        );

    let preview_open = live && !st.expanded && has_notes;
    let preview_amt = kui_ui::clamp01(kui::ops_transition(ui, key(base, "summary-fold"), if preview_open { 1.0 } else { 0.0 }, 0.26));
    if preview_open || preview_amt > 0.001 {
        // Move the live preview up as it opens, keeping four pixels below the header label.
        let summary = kui_ui::div(ui)
            .w_full()
            .pl(30.0)
            .pb(8.0)
            .flex_col()
            .child(st.live_preview_el(ui, base, rm));
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_none()
                .mt(-7.0)
                .flex_col()
                .child(fold_wrap(ui, key(base, "summary-fold-body"), preview_amt, 48.0, -7.0, summary))
        );
    }

    let detail_amt = kui_ui::clamp01(kui::ops_transition(ui, key(base, "notes-fold"), if st.expanded { 1.0 } else { 0.0 }, 0.26));
    if st.expanded || detail_amt > 0.001 {
        let tr_el = st.transcript_el(ui, base, rm);
        card = card.child(fold_wrap(ui, key(base, "notes-fold-body"), detail_amt, 64.0, 0.0, tr_el));
    }

    card
}

// --- Deterministic local story host adapter (`apps/story/src/family_story/operations/reasoning.rs`) ---

fn sample_heading(zh: bool, idx: i64) -> const u8[:] {
    match idx {
        0 => if zh { "检查收据任务" } else { "Inspecting the receipt worker" },
        1 => if zh { "核对投递时间" } else { "Comparing the delivery times" },
        2 => if zh { "追踪重复记录" } else { "Following the duplicate" },
        _ => if zh { "准备修复方案" } else { "Preparing the change" },
    }
}

fn sample_body(zh: bool, idx: i64) -> const u8[:] {
    match idx {
        0 => if zh {
            "收据任务先保存账单，再发送邮件。我要核对同一事件再次送达时，哪些步骤会被重复执行。"
        } else {
            "The worker stores each invoice before sending its receipt. I’m checking which part can run a second time when the same event arrives again."
        },
        1 => if zh {
            "第二次投递发生在第一份收据还在渲染时。两次请求被不同进程接收，但它们携带的事件标识相同。"
        } else {
            "The second delivery arrived while the first receipt was still rendering. Both requests carry the same event ID, even though they reached different workers."
        },
        2 => if zh {
            "两个进程各自生成了发送标识。邮件队列无法据此识别同一张账单，所以两个任务都被接收了。"
        } else {
            "Each worker made a fresh dispatch key. The mail queue accepted both jobs because it had no stable identifier that connected them to the original invoice."
        },
        _ => if zh {
            "在账单事务中记录事件标识，先确认投递，再由队列渲染收据。相同事件再次到达时，就能复用已有记录。"
        } else {
            "Reserve the event ID in the invoice transaction, acknowledge the delivery, and let the queue render the receipt. A repeated event will reuse the existing record."
        },
    }
}

struct ReasoningDemo {
    note: ExplanationNote = ExplanationNote {},
    selected: i64 = 0,
    lang_zh: bool = false,
    stream_active: bool = false,
    stream_clock_ms: f64 = 0.0,
    last_tick_secs: f64 = -1.0,
    next_batch: i64 = 0,
    batch_count: i64 = 0,
    batch_step: i32[..96] = [],
    batch_first: bool[..96] = [],
    batch_end: i32[..96] = [],
}

fn build_demo_batches(d: ReasoningDemo&, zh: bool) {
    d.batch_step.clear();
    d.batch_first.clear();
    d.batch_end.clear();
    for s in 0..4 {
        let value = sample_body(zh, s);
        var words: i64 = 0;
        var chars: i64 = 0;
        var first = true;
        var last_pushed: i64 = -1;
        var pos: i64 = 0;
        while pos < value.len {
            let cp, nxt = kui_ui::utf8_next(value, pos);
            chars += 1;
            if cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r' {
                words += 1;
            }
            if words == 4 || chars == 18 {
                if d.batch_step.len < 96 {
                    d.batch_step.push(s as i32);
                    d.batch_first.push(first);
                    d.batch_end.push(nxt as i32);
                    first = false;
                    last_pushed = nxt;
                }
                chars = 0;
                words = 0;
            }
            pos = nxt;
        }
        if last_pushed != value.len && d.batch_step.len < 96 {
            d.batch_step.push(s as i32);
            d.batch_first.push(first);
            d.batch_end.push(value.len as i32);
        }
    }
    d.batch_count = d.batch_step.len;
}

fn demo_start_stream(d: ReasoningDemo&, rm: bool) {
    d.selected = 0;
    d.stream_active = true;
    d.stream_clock_ms = 0.0;
    d.last_tick_secs = kui_ui::now_secs();
    d.next_batch = 0;
    d.note.notes.clear();
    d.note.elapsed = 0;
    d.note.set_state(NoteState.Live, rm);
}

fn demo_new(ui: const kui_ui::Ui&) -> ReasoningDemo {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    var d = ReasoningDemo {
        note: new("reasoning-block"),
        selected: 0,
        lang_zh: zh,
        stream_active: true,
        stream_clock_ms: 0.0,
        last_tick_secs: kui_ui::now_secs(),
        next_batch: 0,
        batch_count: 0,
        ..
    };
    d.build_demo_batches(zh);
    d.demo_start_stream(rm);
    d
}

fn demo_advance_stream(d: ReasoningDemo&, ui: kui_ui::Ui&, rm: bool) {
    if !d.stream_active { return; }
    let now = kui_ui::now_secs();
    if d.last_tick_secs < 0.0 {
        d.last_tick_secs = now;
    }
    let dt_ms = max(0.0, (now - d.last_tick_secs) * 1000.0);
    d.last_tick_secs = now;

    // Hidden previews and open completed transcripts accumulate no playback time.
    let paused = !d.note.visible || (d.note.state == NoteState.Finished && d.note.is_expanded());
    if paused {
        return;
    }

    d.stream_clock_ms += dt_ms;
    let count = max(1, d.batch_count);

    var safety: i64 = 0;
    while safety < 128 {
        safety += 1;
        let target: f64 = if d.next_batch < d.batch_count {
            300 + 3650 * d.next_batch / count
        } else if d.next_batch == d.batch_count {
            4100.0
        } else {
            10600.0
        };
        if d.stream_clock_ms < target {
            break;
        }
        if d.next_batch < d.batch_count {
            let s_idx = d.batch_step[d.next_batch] as i64;
            let first = d.batch_first[d.next_batch];
            let end = d.batch_end[d.next_batch] as i64;
            let h = sample_heading(d.lang_zh, s_idx);
            let full_b = sample_body(d.lang_zh, s_idx);
            let slice = full_b[0..min(end, full_b.len)];
            if first {
                if d.note.notes.len < 16 {
                    d.note.notes.push(note_step(h, slice));
                }
            } else if d.note.notes.len > 0 {
                let last_i = d.note.notes.len - 1;
                set_buf1024(d.note.notes[last_i].body, slice);
            }
            d.note.elapsed = floor(target / 1000.0) as i64;
            d.next_batch += 1;
        } else if d.next_batch == d.batch_count {
            d.note.elapsed = 4;
            d.note.set_state(NoteState.Finished, rm);
            d.next_batch += 1;
            // Now `Finished && expanded`, so playback pauses immediately until the reader folds it.
            break;
        } else {
            d.note.notes.clear();
            d.note.elapsed = 0;
            d.note.set_state(NoteState.Live, rm);
            d.next_batch = 0;
            d.stream_clock_ms = 0.0;
            break;
        }
    }

    if d.note.visible && !(d.note.state == NoteState.Finished && d.note.is_expanded()) {
        ui.request_animation_frame();
    }
}

fn demo_select_scenario(d: ReasoningDemo&, ui: const kui_ui::Ui&, idx: i64, rm: bool) {
    d.selected = idx;
    if idx == 0 {
        d.demo_start_stream(rm);
        return;
    }
    d.stream_active = false;
    d.note.notes.clear();
    let take_n: i64 = if idx == 1 { 4 } else { 2 };
    for i in 0..take_n {
        d.note.notes.push(note_step(sample_heading(d.lang_zh, i), sample_body(d.lang_zh, i)));
    }
    d.note.elapsed = if idx == 1 { 7 } else { 4 };
    if idx == 1 {
        d.note.set_state(NoteState.Finished, rm);
        d.note.set_expanded(true, rm);
    } else {
        d.note.set_state(NoteState.Interrupted, rm);
        d.note.set_error(kui::tr(
            ui,
            "The connection was lost while receiving the next step.",
            "接收下一步内容时连接中断。",
        ));
    }
}

fn render_demo(d: ReasoningDemo&, ui: kui_ui::Ui&) -> kui_ui::El {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    if zh != d.lang_zh {
        d.lang_zh = zh;
        d.build_demo_batches(zh);
        d.demo_select_scenario(ui, d.selected, rm);
    }

    let seg_base = kui_ui::eid_hash("reasoning-block:scenario");
    let seg_live = kui_ui::eid_index(seg_base, 0);
    let seg_fin = kui_ui::eid_index(seg_base, 1);
    let seg_int = kui_ui::eid_index(seg_base, 2);

    if ui.was_clicked(seg_live) { d.demo_select_scenario(ui, 0, rm); }
    if ui.was_clicked(seg_fin) { d.demo_select_scenario(ui, 1, rm); }
    if ui.was_clicked(seg_int) { d.demo_select_scenario(ui, 2, rm); }

    d.demo_advance_stream(ui, rm);

    let card = d.note.render(ui);

    // Process host events emitted by ExplanationNote (StopRequested / RetryRequested).
    for ev in d.note.events {
        match ev {
            StopRequested => {
                d.stream_active = false;
            },
            RetryRequested => {
                d.demo_start_stream(rm);
                ui.request_animation_frame();
            },
        }
    }
    let final_card = card;

    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let labels: const u8[:][3] = [
        kui::tr(ui, "Live", "进行中"),
        kui::tr(ui, "Finished", "已完成"),
        kui::tr(ui, "Interrupted", "已中断"),
    ];
    let ids: u64[3] = [seg_live, seg_fin, seg_int];

    var controls = kui_ui::div(ui)
        .p(3.0)
        .gap(2.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.stage);

    for i in 0..3 {
        let sel = d.selected == i;
        var btn = kui_ui::div(ui)
            .id_u64(ids[i])
            .role(kgpui::Role.Button)
            .aria_label(labels[i])
            .selected(sel)
            .tab_index(0)
            .h(36.0)
            .px_pad(12.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .rounded(radius)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, labels[i])
                    .text_size(14.0)
                    .line_height(19.6)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
        if sel {
            btn = btn.bg(p.panel).border_1().border_color(p.line);
        } else {
            btn = btn.hover_bg(p.hover);
        }
        controls = controls.child(btn);
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(600.0)
        .flex_col()
        .items_center()
        .gap(20.0)
        .text_color(p.ink)
        .child(controls)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_center()
                .child(final_card)
        )
}

var previews: ReasoningDemo[24] = [ReasoningDemo {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let d .= previews[ui.preview_slot];
    if ui.begin_demo("reasoning-block:preview") {
        d = demo_new(ui);
    }
    d.render_demo(ui)
}
