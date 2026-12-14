// TypewriterTerminal — A scriptable terminal replay with syntax highlighting, spinners,
// progress meters, interactive step-snapping scrubber, and playback controls.
// Source-to-source pure-K port of KUI registry/src/components/typewriter_terminal.rs
// and apps/story/src/extra_story/typewriter_terminal.rs.

namespace kui_typewriter_terminal;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.init;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;

let MAX_WIDTH: f32 = 760.0;
let STEP_PAUSE: f32 = 0.90;
let OUTPUT_DELAY: f32 = 0.18;
let LOOP_REST: f32 = 0.70;
let SNAP_PIXELS: f32 = 7.0;

enum TerminalTone {
    Default,
    Muted,
    Success,
    Warning,
    Danger,
    Accent,
}

enum Syntax {
    Ink,
    Muted,
    Flag,
    Path,
    String,
    Package,
    Assignment,
    Operator,
    Success,
    Warning,
    Danger,
    Accent,
    Link,
}

struct Span {
    start: i64 = 0,
    end: i64 = 0,
    syntax: Syntax = Syntax.Ink,
}

struct KeyTick {
    at: f32 = 0.0,
    end_byte: i64 = 0,
}

enum LineKind {
    Prompt,
    Text,
    Progress,
    Task,
    Gap,
}

struct TimedLine {
    at: f32 = 0.0,
    end: f32 = 0.0,
    kind: LineKind = LineKind.Gap,
    cwd: const u8[:] = "~",
    symbol: const u8[:] = "$",
    text: const u8[:] = "",
    done_text: const u8[:] = "",
    tone: TerminalTone = TerminalTone.Default,
    keys: KeyTick[..64] = [],
    spans: Span[..32] = [],
}

struct Mark {
    at: f32 = 0.0,
    command: const u8[:] = "",
}

struct Session {
    lines: TimedLine[..32] = [],
    marks: Mark[..8] = [],
    duration: f32 = 0.0,
}

struct Journey {
    active: bool = false,
    from: f32 = 0.0,
    to: f32 = 0.0,
    duration: f32 = 0.0,
    elapsed: f32 = 0.0,
    clearing: bool = false,
}

fn journey_progress(j: Journey) -> f32 {
    let x = kui_ui::clamp01(j.elapsed / max(0.001, j.duration));
    x * x * (3.0 - 2.0 * x)
}

struct Playback {
    position: f32 = 0.0,
    playing: bool = true,
    velocity: f32 = 0.0,
    rate: f32 = 1.0,
    last_secs: f64 = -1.0,
    journey: Journey = Journey {},
    rest: f32 = 0.0,
}

fn playback_jump(pb: Playback&, to: f32, dur: f32, clearing: bool) {
    pb.rest = 0.0;
    pb.rate = 0.0;
    pb.velocity = 0.0;
    pb.last_secs = -1.0;
    pb.journey = Journey {};
    if dur > 0.0 && abs(pb.position - to) > 0.001 {
        pb.journey = Journey {
            active: true,
            from: pb.position,
            to: to,
            duration: dur,
            elapsed: 0.0,
            clearing: clearing,
        };
    } else {
        pb.position = to;
    }
}

fn playback_step(pb: Playback&, now: f64, duration: f32, speed: f32, repeat: bool) -> bool {
    var dt: f32 = 0.0;
    if pb.last_secs >= 0.0 && now > pb.last_secs {
        dt = min(0.1, (now - pb.last_secs) as f32);
    }
    pb.last_secs = now;

    if pb.journey.active {
        pb.journey.elapsed += dt;
        pb.position = pb.journey.from + (pb.journey.to - pb.journey.from) * journey_progress(pb.journey);
        if pb.journey.elapsed >= pb.journey.duration {
            pb.position = pb.journey.to;
            pb.journey.active = false;
        }
        return true;
    }

    if pb.position >= duration && pb.playing {
        if repeat && duration > 0.0 {
            pb.rest += dt;
            if pb.rest >= LOOP_REST {
                playback_jump(pb, 0.0, 0.5, true);
            }
        } else {
            pb.playing = false;
            pb.rate = 0.0;
            pb.velocity = 0.0;
        }
        return pb.playing;
    }

    let target: f32 = if pb.playing { 1.0 } else { 0.0 };
    let old = pb.rate;
    let disp = pb.rate - target;
    let omega: f32 = 24.0;
    let slope = pb.velocity + omega * disp;
    let decay = exp(-omega * dt);
    pb.rate = target + (disp + slope * dt) * decay;
    pb.velocity = (slope - omega * (disp + slope * dt)) * decay;
    pb.position = kui_ui::clampf(pb.position + (old + pb.rate) * dt * 0.5 * speed, 0.0, duration);

    let active = pb.playing || pb.rate > 0.005 || abs(pb.velocity) > 0.005;
    if !active {
        pb.rate = 0.0;
        pb.velocity = 0.0;
        pb.last_secs = -1.0;
    }
    active
}

fn is_op_byte(b: u8) -> bool {
    b == '|' || b == '&' || b == ';' || b == '<' || b == '>'
}

fn is_ident_byte(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
}

fn shell_spans(command: const u8[:]) -> Span[..32] {
    var spans: Span[..32] = [];
    var i: i64 = 0;
    var first = true;
    while i < command.len && spans.len < 32 {
        while i < command.len && (command[i] == ' ' || command[i] == '\t') { i += 1; }
        if i >= command.len { break; }
        let start = i;
        let c = command[i];
        let starts_quoted = c == '\'' || c == '"';
        var quote: u8 = if starts_quoted { c } else { 0 };
        let op = is_op_byte(c);
        var escaped = c == '\\';
        i += 1;
        while i < command.len {
            let nxt = command[i];
            if !escaped && quote == 0 {
                if nxt == ' ' || nxt == '\t' || is_op_byte(nxt) != op { break; }
                if !op && (nxt == '\'' || nxt == '"') { quote = nxt; }
            } else if !escaped && quote == nxt {
                quote = 0;
            }
            escaped = !escaped && nxt == '\\';
            i += 1;
        }
        let end = i;
        let word = command[start..end];

        var syn = Syntax.Ink;
        if op {
            var resets = false;
            for b in word { if b == '|' || b == '&' || b == ';' { resets = true; break; } }
            first = resets;
            syn = Syntax.Operator;
        } else if starts_quoted {
            syn = Syntax.String;
        } else {
            var eq_pos: i64 = -1;
            for wi in 0..word.len { if word[wi] == '=' { eq_pos = wi; break; } }
            var valid_assign = eq_pos > 0;
            if valid_assign {
                for wi in 0..eq_pos { if !is_ident_byte(word[wi]) { valid_assign = false; break; } }
            }
            var has_slash = false;
            var has_at = false;
            for b in word {
                if b == '/' { has_slash = true; }
                if b == '@' { has_at = true; }
            }
            if valid_assign {
                syn = Syntax.Assignment;
            } else if word[0] == '-' {
                syn = Syntax.Flag;
            } else if word[0] == '/' || word[0] == '~' || word[0] == '.' || (has_slash && word[0] != '@') {
                syn = Syntax.Path;
            } else if !first && has_at {
                syn = Syntax.Package;
            } else {
                first = false;
                syn = Syntax.Ink;
            }
        }
        spans.push(Span { start: start, end: end, syntax: syn });
    }
    spans
}

fn key_schedule(command: const u8[:]) -> KeyTick[..64] {
    var hash: u32 = 0x811c9dc5;
    for b in command {
        hash = (hash ^ (b as u32)) * 0x01000193;
    }
    if hash == 0 { hash = 1; }

    var ticks: KeyTick[..64] = [];
    var time: f32 = 0.24;
    var pos: i64 = 0;
    while pos < command.len && ticks.len < 64 {
        let cp, nxt = kui_ui::utf8_next(command, pos);
        hash ^= hash << 13;
        hash ^= hash >> 17;
        hash ^= hash << 5;
        var pause: f32 = 0.0;
        if cp == ' ' || cp == '\t' {
            pause = 0.048;
        } else if (cp >= 'A' && cp <= 'Z') || cp == '|' || cp == '&' || cp == '@' || cp == '-' {
            pause = 0.024;
        }
        time += 0.036 + ((hash % 39) as f32) / 1000.0 + pause;
        ticks.push(KeyTick { at: time, end_byte: nxt });
        pos = nxt;
    }
    ticks
}

fn push_prompt_line(sess: Session&, at: f32&, cwd: const u8[:], symbol: const u8[:], cmd: const u8[:]) {
    let keys = key_schedule(cmd);
    let spans = shell_spans(cmd);
    let last_t: f32 = if keys.len > 0 { keys[keys.len - 1].at } else { 0.22 };
    let end = at + last_t;
    if sess.marks.len < 8 && cmd.len > 0 {
        sess.marks.push(Mark { at: at, command: cmd });
    }
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: at,
            end: end,
            kind: LineKind.Prompt,
            cwd: cwd,
            symbol: symbol,
            text: cmd,
            keys: keys,
            spans: spans,
            ..
        });
    }
    at = end + 0.26;
}

fn push_text_line(sess: Session&, at: f32&, text: const u8[:], tone: TerminalTone) {
    at += OUTPUT_DELAY;
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: at,
            end: at,
            kind: LineKind.Text,
            text: text,
            tone: tone,
            ..
        });
    }
}

fn push_progress_line(sess: Session&, at: f32&, label: const u8[:], dur: f32) {
    at += OUTPUT_DELAY;
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: at,
            end: at + dur,
            kind: LineKind.Progress,
            text: label,
            ..
        });
    }
    at += dur;
}

fn push_task_line(sess: Session&, at: f32&, label: const u8[:], done: const u8[:], dur: f32) {
    at += OUTPUT_DELAY;
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: at,
            end: at + dur,
            kind: LineKind.Task,
            text: label,
            done_text: done,
            ..
        });
    }
    at += dur;
}

fn push_gap_line(sess: Session&, at: f32&, pause: f32) {
    let prev_end: f32 = if sess.lines.len > 0 { sess.lines[sess.lines.len - 1].end } else { 0.0 };
    at += pause;
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: max(at - 0.20, prev_end),
            end: at,
            kind: LineKind.Gap,
            ..
        });
    }
}

fn compile_default_session() -> Session {
    var sess = Session {};
    var at: f32 = 0.30;

    // Step 1
    push_prompt_line(sess, at, "~", "$", "cargo new acme --bin --vcs none");
    push_text_line(sess, at, "Creating a binary package in ~/acme", TerminalTone.Muted);
    push_progress_line(sess, at, "Preparing workspace", 1.43);
    push_text_line(sess, at, "Created acme", TerminalTone.Success);
    push_gap_line(sess, at, 1.93);

    // Step 2
    push_prompt_line(sess, at, "~", "$", "cd acme && kui init && kui add button");
    push_task_line(sess, at, "Resolving button", "0.4s", 0.44);
    push_task_line(sess, at, "Writing ui/components/button", "0.2s", 0.26);
    push_text_line(sess, at, "Added Button and shared tokens", TerminalTone.Success);
    push_gap_line(sess, at, 1.58);

    // Step 3
    push_prompt_line(sess, at, "~/acme", "$", "cargo run");
    push_text_line(sess, at, "Compiling acme v0.1.0", TerminalTone.Muted);
    push_text_line(sess, at, "Finished dev profile", TerminalTone.Success);
    push_text_line(sess, at, "Running target/debug/acme", TerminalTone.Default);
    push_text_line(sess, at, "Hello, world!", TerminalTone.Default);
    push_text_line(sess, at, "Guide: https://kense-labs.github.io/kui/", TerminalTone.Muted);
    at += 1.60;

    // Final idle prompt
    if sess.lines.len < 32 {
        sess.lines.push(TimedLine {
            at: at,
            end: at,
            kind: LineKind.Prompt,
            cwd: "~/acme",
            symbol: "$",
            text: "",
            ..
        });
    }
    sess.duration = at + 0.32;
    sess
}

fn nearest_mark_start(sess: const Session&, pos: f32, tol: f32) -> f32 {
    var best = pos;
    var best_d = tol + 1.0;
    if abs(pos) <= tol && abs(pos) < best_d {
        best = 0.0;
        best_d = abs(pos);
    }
    if abs(sess.duration - pos) <= tol && abs(sess.duration - pos) < best_d {
        best = sess.duration;
        best_d = abs(sess.duration - pos);
    }
    for m in sess.marks {
        let d = abs(m.at - pos);
        if d <= tol && d < best_d {
            best = m.at;
            best_d = d;
        }
    }
    best
}

fn progress_at(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    if t < 0.38 {
        let u = 1.0 - t / 0.38;
        return 0.58 * (1.0 - u * u);
    }
    if t < 0.68 {
        return 0.58 + (t - 0.38) * 0.32;
    }
    0.676 + (t - 0.68) * (0.324 / 0.32)
}

struct Palette {
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    flag: kgpui::Hsla,
    path: kgpui::Hsla,
    str_c: kgpui::Hsla,
    package: kgpui::Hsla,
    assignment: kgpui::Hsla,
    accent: kgpui::Hsla,
    success: kgpui::Hsla,
    warning: kgpui::Hsla,
    danger: kgpui::Hsla,
}

fn palette_new(p: kui::Paint, accent: kgpui::Hsla, dark: bool) -> Palette {
    if dark {
        return Palette {
            ink: p.ink,
            muted: p.faint,
            flag: kui_ui::rgb(0xe4bc78),
            path: kui_ui::rgb(0xb4a0e3),
            str_c: kui_ui::rgb(0x96c69f),
            package: kui_ui::rgb(0x7ac9eb),
            assignment: kui_ui::rgb(0xb3bbee),
            accent: accent,
            success: p.success,
            warning: kui_ui::rgb(0xe8ae5e),
            danger: p.danger,
        };
    }
    Palette {
        ink: p.ink,
        muted: p.faint,
        flag: kui_ui::rgb(0x875516),
        path: kui_ui::rgb(0x6538a6),
        str_c: kui_ui::rgb(0x226b3b),
        package: kui_ui::rgb(0x006d91),
        assignment: kui_ui::rgb(0x4f508f),
        accent: accent,
        success: p.success,
        warning: kui_ui::rgb(0x875516),
        danger: p.danger,
    }
}

fn syntax_color(pal: Palette, s: Syntax) -> kgpui::Hsla {
    match s {
        Ink => pal.ink,
        Muted => pal.muted,
        Operator => pal.muted,
        Flag => pal.flag,
        Path => pal.path,
        String => pal.str_c,
        Package => pal.package,
        Assignment => pal.assignment,
        Success => pal.success,
        Warning => pal.warning,
        Danger => pal.danger,
        Accent => pal.accent,
        Link => pal.accent,
    }
}

fn check_icon_el(ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sw = max(1.35, side / 13.5);
    pb.move_to(kui_ui::point(4.0 * side / 24.0, 12.6 * side / 24.0));
    pb.line_to(kui_ui::point(9.5 * side / 24.0, 18.0 * side / 24.0));
    pb.line_to(kui_ui::point(20.0 * side / 24.0, 6.5 * side / 24.0));
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn spinner_icon_el(ui: kui_ui::Ui&, side: f32, frame_idx: i64, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sw = max(1.3, side / 14.0);
    let turn = (frame_idx % 10) / 10.0;
    for s in 0..24 {
        let a = (turn + (s as f32) / 32.0) * TAU;
        let pt = kui_ui::point(side * (0.5 + 0.36 * cos(a)), side * (0.5 + 0.36 * sin(a)));
        if s == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn replay_icon_el(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 9.0;
    let cy: f32 = 9.0;
    let r: f32 = 6.0;
    pb.add_arc(cx, cy, r, -2.25, 2.90, 22);
    pb.stroke_into(dl, 1.35, color, true);
    pb.reset();
    pb.move_to(kui_ui::point(cx - 6.5, cy - 6.0));
    pb.line_to(kui_ui::point(cx - 6.5, cy - 2.7));
    pb.line_to(kui_ui::point(cx - 3.0, cy - 2.7));
    pb.stroke_into(dl, 1.35, color, true);
    kui_ui::canvas_el(ui, 18.0, 18.0, dl.vertices)
}

fn format_mmss(secs_in: f32) -> u8[..16] {
    let s = max(0, floor(secs_in) as i64);
    let mins = s / 60;
    let rem = s % 60;
    var out: u8[..16] = [];
    format(out, mins, ":");
    if rem < 10 { out.push('0'); }
    format(out, rem);
    out
}

fn format_pct3(pct: i64) -> u8[..8] {
    var out: u8[..8] = [];
    format(out, pct, "%");
    out
}

fn render_prompt_row(
    ui: kui_ui::Ui&,
    line: const TimedLine&,
    time: f32,
    em: f32,
    line_h: f32,
    pal: Palette,
    show_caret: bool,
    cursor_alpha: f32,
) -> kui_ui::El {
    var shown_end: i64 = 0;
    let rel = time - line.at;
    for k in line.keys {
        if k.at <= rel { shown_end = k.end_byte; } else { break; }
    }

    var prefix: u8[..32] = [];
    format(prefix, line.cwd, " ", line.symbol, " ");

    var row = kui_ui::div(ui)
        .w_full()
        .h(line_h)
        .flex_row()
        .items_center()
        .overflow_hidden()
        .child(
            kui_ui::text_el(ui, prefix)
                .text_size(em)
                .line_height(line_h)
                .font_mono()
                .text_color(pal.muted)
                .whitespace_nowrap()
        );

    var cur: i64 = 0;
    for sp in line.spans {
        if sp.start >= shown_end { break; }
        let s = sp.start;
        let e = min(sp.end, shown_end);
        if s > cur {
            row = row.child(
                kui_ui::text_el(ui, line.text[cur..s])
                    .text_size(em)
                    .line_height(line_h)
                    .font_mono()
                    .text_color(pal.ink)
                    .whitespace_nowrap()
            );
        }
        if e > s {
            row = row.child(
                kui_ui::text_el(ui, line.text[s..e])
                    .text_size(em)
                    .line_height(line_h)
                    .font_mono()
                    .text_color(syntax_color(pal, sp.syntax))
                    .whitespace_nowrap()
            );
        }
        cur = e;
    }
    if cur < shown_end {
        row = row.child(
            kui_ui::text_el(ui, line.text[cur..shown_end])
                .text_size(em)
                .line_height(line_h)
                .font_mono()
                .text_color(pal.ink)
                .whitespace_nowrap()
        );
    }

    if show_caret {
        row = row.child(
            kui_ui::div(ui)
                .w(8.0)
                .h(em * 1.24)
                .ml(1.0)
                .rounded(1.5)
                .flex_none()
                .bg(pal.accent.opacity(cursor_alpha))
        );
    }
    row
}

fn render_text_row(ui: kui_ui::Ui&, line: const TimedLine&, em: f32, line_h: f32, pal: Palette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .w_full()
        .h(line_h)
        .flex_row()
        .items_center()
        .overflow_hidden();

    let side = em * 0.92;
    if line.tone == TerminalTone.Success {
        row = row
            .child(kui_ui::div(ui).w(side + 4.0).h(line_h).flex_none().flex_row().items_center().child(check_icon_el(ui, side, pal.success)))
            .child(kui_ui::text_el(ui, line.text).text_size(em).line_height(line_h).font_mono().text_color(pal.ink).whitespace_nowrap());
        return row;
    }

    let base_c = match line.tone {
        Muted => pal.muted,
        Accent => pal.accent,
        Warning => pal.warning,
        Danger => pal.danger,
        _ => pal.ink,
    };

    // Detect embedded https:// URL for accented link rendering (e.g. Guide: https://kense-labs.github.io/kui/)
    let url_idx = find(line.text, "https://");
    if url_idx >= 0 {
        if url_idx > 0 {
            row = row.child(
                kui_ui::text_el(ui, line.text[0..url_idx])
                    .text_size(em).line_height(line_h).font_mono().text_color(base_c).whitespace_nowrap()
            );
        }
        row = row.child(
            kui_ui::div(ui)
                .border_b_1()
                .border_color(pal.accent.opacity(0.62))
                .child(
                    kui_ui::text_el(ui, line.text[url_idx..line.text.len])
                        .text_size(em).line_height(line_h).font_mono().text_color(pal.accent).whitespace_nowrap()
                )
        );
        return row;
    }

    row.child(
        kui_ui::text_el(ui, line.text)
            .text_size(em).line_height(line_h).font_mono().text_color(base_c).whitespace_nowrap()
    )
}

fn render_progress_row(ui: kui_ui::Ui&, line: const TimedLine&, time: f32, em: f32, line_h: f32, p: kui::Paint, pal: Palette) -> kui_ui::El {
    let frac = if line.end <= line.at { 1.0 } else { progress_at((time - line.at) / (line.end - line.at)) };
    let pct_i = round(frac * 100.0) as i64;
    let pct_s = format_pct3(pct_i);
    kui_ui::div(ui)
        .w_full()
        .h(line_h)
        .flex_row()
        .items_center()
        .gap(10.0)
        .overflow_hidden()
        .child(
            kui_ui::text_el(ui, line.text)
                .text_size(em).line_height(line_h).font_mono().text_color(pal.muted).whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .w(96.0)
                .h(4.0)
                .flex_none()
                .rounded(2.0)
                .bg(p.line)
                .overflow_hidden()
                .child(kui_ui::div(ui).w_pct(frac).h_full().rounded(2.0).bg(pal.accent))
        )
        .child(
            kui_ui::text_el(ui, pct_s)
                .text_size(em * 0.88).line_height(line_h).font_mono().text_color(p.secondary).whitespace_nowrap()
        )
}

fn render_task_row(ui: kui_ui::Ui&, line: const TimedLine&, time: f32, em: f32, line_h: f32, pal: Palette) -> kui_ui::El {
    let side = em * 0.92;
    let done = time >= line.end;
    let lead = if done {
        check_icon_el(ui, side, pal.success)
    } else {
        let spin_frame = max(0, ((time - line.at) / 0.08) as i64) % 10;
        spinner_icon_el(ui, side, spin_frame, pal.accent)
    };
    var row = kui_ui::div(ui)
        .w_full()
        .h(line_h)
        .flex_row()
        .items_center()
        .overflow_hidden()
        .child(kui_ui::div(ui).w(side + 4.0).h(line_h).flex_none().flex_row().items_center().child(lead))
        .child(kui_ui::text_el(ui, line.text).text_size(em).line_height(line_h).font_mono().text_color(pal.ink).whitespace_nowrap());
    if done && line.done_text.len > 0 {
        row = row.child(
            kui_ui::text_el(ui, line.done_text)
                .ml(6.0).text_size(em).line_height(line_h).font_mono().text_color(pal.muted).whitespace_nowrap()
        );
    }
    row
}

struct TypewriterTerminal {
    id_str: const u8[:] = "typewriter-terminal",
    title: const u8[:] = "zsh",
    session: Session = Session {},
    playback: Playback = Playback {},
    speed: f32 = 1.0,
    repeat: bool = true,
    rows: i64 = 11,
    copied_until: f64 = -1.0,
}

fn new(id: const u8[:] = "typewriter-terminal") -> TypewriterTerminal {
    let sess = compile_default_session();
    var pb = Playback {};
    // Start richly populated (~82% through session) while smoothly continuing playback & loop
    pb.position = sess.duration * 0.82;
    pb.playing = true;
    pb.rate = 1.0;
    TypewriterTerminal {
        id_str: id,
        title: "zsh",
        session: sess,
        playback: pb,
        speed: 1.0,
        repeat: true,
        rows: 11,
        copied_until: -1.0,
    }
}

fn render(st: TypewriterTerminal&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let radius = kui::surface_radius();
    let now = kui_ui::now_secs();
    let accent = p.bright;
    let pal = palette_new(p, accent, dark);

    let play_id = kui_ui::eid_hash("terminal-play");
    let replay_id = kui_ui::eid_hash("terminal-replay");
    let scrub_id = kui_ui::eid_hash("terminal-scrubber");
    let copy_id = kui_ui::eid_hash("terminal-copy");

    // Interactive controls
    if ui.was_clicked(play_id) {
        if st.playback.playing {
            st.playback.playing = false;
            st.playback.last_secs = -1.0;
        } else {
            st.playback.playing = !reduced && st.session.duration > 0.0;
            st.playback.last_secs = -1.0;
            if st.playback.position >= st.session.duration {
                playback_jump(st.playback, if reduced { st.session.duration } else { 0.0 }, 0.38, false);
            }
        }
    }
    if ui.was_clicked(replay_id) {
        st.playback.playing = !reduced && st.session.duration > 0.0;
        playback_jump(st.playback, if reduced { st.session.duration } else { 0.0 }, if reduced { 0.0 } else { 0.38 }, false);
    }
    if ui.was_clicked(copy_id) {
        st.copied_until = now + 1.4;
    }

    // Scrubber click/seek with step snapping
    let sb = ui.bounds_of(scrub_id);
    if ui.was_clicked(scrub_id) && sb.size.width > 10.0 && st.session.duration > 0.0 {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - sb.origin.x) / sb.size.width);
        let raw_t = frac * st.session.duration;
        let tol = st.session.duration * SNAP_PIXELS / sb.size.width;
        let snapped = nearest_mark_start(st.session, raw_t, tol);
        playback_jump(st.playback, snapped, if reduced { 0.0 } else { 0.18 }, false);
    }

    // Step playback clock
    var anim = false;
    if !reduced && st.session.duration > 0.0 {
        if playback_step(st.playback, now, st.session.duration, st.speed, st.repeat) {
            anim = true;
        }
    } else if reduced {
        st.playback.playing = false;
        st.playback.position = st.session.duration;
    }
    if st.copied_until > now { anim = true; }
    if anim { ui.request_animation_frame(); }

    let vw = min(MAX_WIDTH, max(320.0, ui.viewport_w - 64.0));
    let compact = vw < 560.0;
    let inset_px: f32 = if compact { 16.0 } else { 20.0 };
    let em: f32 = if compact { 12.0 } else { 14.0 };
    let line_h: f32 = if compact { 21.0 } else { 24.5 };
    let screen_h = line_h * (st.rows as f32) + inset_px * 2.0;

    let clearing = st.playback.journey.active && st.playback.journey.clearing;
    let display_time = if clearing { st.session.duration } else { st.playback.position };
    let clear_frac: f32 = if clearing { journey_progress(st.playback.journey) } else { 0.0 };

    // Count visible lines at display_time
    var visible_count: i64 = 0;
    for i in 0..st.session.lines.len {
        if st.session.lines[i].at <= display_time { visible_count = i + 1; } else { break; }
    }
    let visible_h = screen_h - inset_px * 2.0;
    let scroll_off = max(0.0, line_h * (visible_count as f32) - visible_h) + screen_h * clear_frac;

    var screen_el = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(screen_h)
        .overflow_hidden();

    for i in 0..visible_count {
        let line = st.session.lines[i];
        var y = inset_px + line_h * (i as f32) - scroll_off;
        if y + line_h <= 0.0 || y >= screen_h { continue; }

        let is_output = line.kind != LineKind.Prompt && line.kind != LineKind.Gap;
        let rise: f32 = if reduced || !is_output {
            0.0
        } else {
            kui_ui::clamp01(1.0 - (display_time - line.at) / 0.16)
        };
        y += 4.0 * rise;
        let fade_top: f32 = if scroll_off > 1.0 {
            kui_ui::clamp01((y + line_h * 0.75) / 16.0)
        } else {
            1.0
        };
        let alpha = (1.0 - rise) * fade_top;

        let is_final = (i + 1) == visible_count;
        let show_caret = is_final && line.kind == LineKind.Prompt;
        let cursor_a: f32 = if reduced || !st.playback.playing {
            0.46
        } else if display_time < line.end {
            1.0
        } else {
            0.26 + 0.68 * (0.5 + cos(display_time * 5.7) * 0.5)
        };

        var row_content = kui_ui::div(ui).w_full().h(line_h);
        if line.kind == LineKind.Prompt {
            row_content = render_prompt_row(ui, line, display_time, em, line_h, pal, show_caret, cursor_a);
        } else if line.kind == LineKind.Text {
            row_content = render_text_row(ui, line, em, line_h, pal);
        } else if line.kind == LineKind.Progress {
            row_content = render_progress_row(ui, line, display_time, em, line_h, p, pal);
        } else if line.kind == LineKind.Task {
            row_content = render_task_row(ui, line, display_time, em, line_h, pal);
        }

        screen_el = screen_el.child(
            kui_ui::div(ui)
                .absolute()
                .left(inset_px)
                .right(inset_px)
                .top(y)
                .h(line_h)
                .opacity(alpha)
                .child(row_content)
        );
    }

    // Title bar
    let copied = st.copied_until > now;
    let copy_label = kui::tr(ui, "Copy commands", "复制命令");
    var dots = kui_ui::div(ui).absolute().left(12.0).top(16.0).flex_row().gap(7.0);
    for _ in 0..3 {
        dots = dots.child(
            kui_ui::div(ui).size(11.0).rounded_full().bg(p.ink.opacity(0.04)).border_1().border_color(p.ink.opacity(0.06))
        );
    }

    let copy_btn = kui_ui::div(ui)
        .id_u64(copy_id)
        .role(kgpui::Role.Button)
        .aria_label(copy_label)
        .tab_index(0)
        .absolute()
        .right(8.0)
        .top(6.0)
        .size(32.0)
        .rounded(radius)
        .flex_row()
        .items_center()
        .justify_center()
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, if copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 14.0, if copied { p.success } else { p.secondary }));

    let title_bar = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(44.0)
        .bg(p.panel)
        .border_b_1()
        .border_color(p.line.opacity(0.5))
        .flex_row()
        .items_center()
        .justify_center()
        .child(dots)
        .child(
            kui_ui::text_el(ui, st.title)
                .text_size(13.0)
                .font_medium()
                .text_color(p.secondary)
                .whitespace_nowrap()
        )
        .child(copy_btn);

    let terminal_card = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .bg(p.panel)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .shadow(kui_ui::box_shadow(kgpui::black().opacity(if dark { 0.34 } else { 0.12 }), kui_ui::point(0.0, 22.0), 55.0))
        .child(title_bar)
        .child(screen_el);

    // Scrubber vector canvas
    let frac = if st.session.duration > 0.0 { kui_ui::clamp01(st.playback.position / st.session.duration) } else { 0.0 };
    let scrub_w = max(140.0, vw - 196.0);
    let scrub_h: f32 = 44.0;
    let cy = scrub_h * 0.5;
    var sdl = kui_ui::DrawList { .. };
    var spb = kui_ui::PathBuilder { .. };
    spb.add_rounded_rect(0.0, cy - 1.5, scrub_w, 3.0, 2.0, 2.0);
    spb.fill_into(sdl, p.line);
    if frac > 0.005 {
        spb.reset();
        spb.add_rounded_rect(0.0, cy - 1.5, scrub_w * frac, 3.0, 2.0, 2.0);
        spb.fill_into(sdl, accent.opacity(0.74));
    }
    for mi in 1..st.session.marks.len {
        let mx = (st.session.marks[mi].at / max(0.001, st.session.duration)) * scrub_w;
        spb.reset();
        spb.add_rounded_rect(mx - 0.5, cy - 3.0, 1.0, 6.0, 0.5, 0.5);
        spb.fill_into(sdl, p.faint.opacity(0.48));
    }
    let tx = kui_ui::clampf(scrub_w * frac, 7.0, scrub_w - 7.0);
    spb.reset();
    spb.add_circle(tx, cy, 7.0, 20);
    spb.fill_into(sdl, p.line.blend(p.ink.opacity(0.16)));
    spb.reset();
    spb.add_circle(tx, cy, 6.0, 20);
    spb.fill_into(sdl, p.panel);

    let scrubber = kui_ui::div(ui)
        .id_u64(scrub_id)
        .role(kgpui::Role.Slider)
        .aria_label(kui::tr(ui, "Session position", "会话位置"))
        .tab_index(0)
        .flex_1()
        .min_w(44.0)
        .h(scrub_h)
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::canvas_el(ui, scrub_w, scrub_h, sdl.vertices));

    let play_lbl = if st.playback.playing {
        kui::tr(ui, "Pause typing", "暂停打字")
    } else if st.playback.position >= st.session.duration && !st.repeat {
        kui::tr(ui, "Replay typing", "重新播放")
    } else {
        kui::tr(ui, "Play typing", "播放打字")
    };

    let play_btn = kui_ui::div(ui)
        .id_u64(play_id)
        .role(kgpui::Role.Button)
        .aria_label(play_lbl)
        .tab_index(0)
        .size(44.0)
        .mr(8.0)
        .flex_none()
        .rounded_full()
        .flex_row()
        .items_center()
        .justify_center()
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, if st.playback.playing { kui::ProIcon.Pause } else { kui::ProIcon.Play }, 15.0, p.secondary));

    let replay_btn = kui_ui::div(ui)
        .id_u64(replay_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Replay from the start", "从头播放"))
        .tab_index(0)
        .size(44.0)
        .flex_none()
        .rounded_full()
        .flex_row()
        .items_center()
        .justify_center()
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(replay_icon_el(ui, p.secondary));

    let cur_s = format_mmss(st.playback.position);
    let dur_s = format_mmss(st.session.duration);
    var time_str: u8[..32] = [];
    format(time_str, cur_s, " / ", dur_s);

    var controls = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(play_btn)
        .child(scrubber);

    if vw >= 400.0 {
        controls = controls.child(
            kui_ui::div(ui)
                .w(84.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, time_str).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        );
    }
    controls = controls.child(replay_btn);

    kui_ui::div(ui)
        .id(st.id_str)
        .role(kgpui::Role.Figure)
        .aria_label(kui::tr(ui, "Terminal session", "终端会话"))
        .w_full()
        .max_w(MAX_WIDTH)
        .flex_col()
        .gap(16.0)
        .child(terminal_card)
        .child(controls)
}

var g_term: TypewriterTerminal = TypewriterTerminal {};
var g_term_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    if !g_term_inited {
        g_term = new("typewriter-terminal");
        g_term_inited = true;
    }
    let pad_x: f32 = if ui.viewport_w >= 600.0 { 44.0 } else { 12.0 };
    kui_ui::div(ui)
        .w_full()
        .h_full()
        .px_pad(pad_x)
        .py_pad(28.0)
        .bg(p.stage)
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_term.render(ui))
}
