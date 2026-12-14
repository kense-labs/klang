// VoiceSession — Live bidirectional voice call card with PathBuilder dual waveform lanes,
// measured silence-gap bracket, word-by-word transcript, 5-stage voice-to-voice latency budget bar,
// settings popover, and Pause / Barge in controls.
// Source-level 1:1 port of KUI registry/src/components/voice_session.rs.

namespace kui_voice_session;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let GAUGE_STAT_SVG: const u8[:] = "<path d=\"M3.5 15a8.5 8.5 0 1 1 17 0M12 15l3.5-4.5M12 16a1 1 0 1 0 0-2 1 1 0 0 0 0 2Z\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum VoiceCallStatus {
    Connecting,
    Listening,
    Thinking,
    Speaking,
    Ended,
}

struct State {
    id_str: const u8[:],
    paused: bool = false,
    interrupted: bool = false,
    show_transcript: bool = true,
    noise_reduction: bool = true,
    record_call: bool = false,
    budget_600: bool = false, // false=800ms, true=600ms
    settings_open: bool = false,
    pause_tip_open: bool = false,
    selected_slice: i64 = -1, // -1=all, 0..4 latency stages
    barge_epoch: f64 = 0.0,
    boot_secs: f64 = 0.0,
    toast_until: f64 = 0.0,
}

fn fmt_int(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n <= 0 { out.push('0'); return out; }
    var tmp: u8[..16] = [];
    var v = n;
    while v > 0 { tmp.push('0' + ((v % 10) as u8)); v /= 10; }
    var k = tmp.len - 1;
    while k >= 0 { out.push(tmp[k]); k -= 1; }
    out
}

fn fmt_clock(total_s: i64) -> u8[..16] {
    let m = total_s / 60;
    let s = total_s % 60;
    var out: u8[..16] = [];
    out.push('0' + (((m / 10) % 10) as u8));
    out.push('0' + ((m % 10) as u8));
    out.push(':');
    out.push('0' + (((s / 10) % 10) as u8));
    out.push('0' + ((s % 10) as u8));
    out
}

fn fmt_ms_sfx(n: i64, sfx: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let a = fmt_int(n);
    for ch in a { out.push(ch); }
    for ch in sfx { out.push(ch); }
    out
}

fn make_eid(base: const u8[:], tag: const u8[:], idx: i64) -> u64 {
    var buf: u8[..96] = [];
    for ch in base { buf.push(ch); }
    buf.push('-');
    for ch in tag { buf.push(ch); }
    buf.push('-');
    let d = fmt_int(idx);
    for ch in d { buf.push(ch); }
    kui_ui::eid_hash(buf)
}

fn agent_word(idx: i64) -> const u8[:] {
    // "Annual Pro bills upfront at a 20% discount—I can switch you back to monthly and refund the difference now." (19 words)
    if idx == 0 { return "Annual"; }
    if idx == 1 { return "Pro"; }
    if idx == 2 { return "bills"; }
    if idx == 3 { return "upfront"; }
    if idx == 4 { return "at"; }
    if idx == 5 { return "a"; }
    if idx == 6 { return "20%"; }
    if idx == 7 { return "discount—I"; }
    if idx == 8 { return "can"; }
    if idx == 9 { return "switch"; }
    if idx == 10 { return "you"; }
    if idx == 11 { return "back"; }
    if idx == 12 { return "to"; }
    if idx == 13 { return "monthly"; }
    if idx == 14 { return "and"; }
    if idx == 15 { return "refund"; }
    if idx == 16 { return "the"; }
    if idx == 17 { return "difference"; }
    "now."
}

fn waveform_lanes_canvas(
    ui: kui_ui::Ui&,
    status: VoiceCallStatus,
    phase: f32,
    t_scroll: f32,
    over_budget: bool,
    paused: bool,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bw: f32 = 416.0;
    let bh: f32 = 84.0;
    let bins: i64 = 52;
    let bins_f: f32 = 52.0;
    let step_x = bw / bins_f;
    let y_person: f32 = 18.0;
    let y_mid: f32 = bh * 0.5;
    let y_agent: f32 = bh - 18.0;
    let max_half: f32 = 13.0;

    let person_gain: f32 = if status == VoiceCallStatus.Listening { 1.0 } else { 0.20 };
    let agent_gain: f32 = if status == VoiceCallStatus.Speaking { 1.0 } else if status == VoiceCallStatus.Thinking { 0.45 } else { 0.20 };
    let person_col = p.ink.opacity(0.60 + 0.34 * person_gain);
    let agent_col = p.blue.opacity(0.68 + 0.32 * agent_gain);
    let dot_col = p.line_strong;
    let bracket_col = if over_budget { p.red_ink.opacity(0.72) } else { p.muted.opacity(0.65) };
    let is_thinking = status == VoiceCallStatus.Thinking && !paused;
    let shimmer_u: f32 = (t_scroll * 1.4) % 1.0;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Gap window shifts slightly with live phase
    let gap_start: i64 = 20;
    let gap_end: i64 = 28;
    let shift: f32 = if paused || rm { 0.0 } else { t_scroll * 4.5 };

    for i in 0..bins {
        let fi: f32 = i;
        let x = (fi + 0.5) * step_x;
        let edge_fade = max(0.18, min(1.0, x / (bw * 0.16)));

        // Person burst in bins 3..20 (plus live right-edge activity while Listening)
        var pv: f32 = 0.02;
        if i >= 3 && i < gap_start {
            let u = fi * 0.65 + shift * 0.25;
            pv = max(0.14, min(0.90, 0.28 + 0.56 * abs(sin(u))));
        } else if status == VoiceCallStatus.Listening && i >= 34 {
            let u = fi * 0.78 + shift;
            pv = max(0.16, min(0.92, 0.34 + 0.54 * abs(sin(u) * cos(u * 0.5 + 0.4))));
        }

        // Agent burst in bins 28..52 (dimmed while Listening/Thinking)
        var av: f32 = 0.02;
        if i >= gap_end {
            let u = fi * 0.72 + 0.4 + shift * (if status == VoiceCallStatus.Speaking { 0.7 } else { 0.15 });
            let raw_a = max(0.15, min(0.92, 0.32 + 0.58 * abs(cos(u))));
            if status == VoiceCallStatus.Speaking {
                av = raw_a;
            } else if status == VoiceCallStatus.Thinking {
                av = 0.02;
            } else {
                av = raw_a * 0.35;
            }
        }

        let ph = if pv < 0.06 { 1.2 } else { max(2.2, pv * max_half) };
        pb.reset();
        pb.move_to(kui_ui::point(x, y_person - ph));
        pb.line_to(kui_ui::point(x, y_person + ph));
        let pc = if pv < 0.06 { dot_col.opacity(edge_fade) } else { person_col.opacity(edge_fade) };
        pb.stroke_into(dl, 2.0, pc, false);

        let ah = if av < 0.06 { 1.2 } else { max(2.2, av * max_half) };
        pb.reset();
        pb.move_to(kui_ui::point(x, y_agent - ah));
        pb.line_to(kui_ui::point(x, y_agent + ah));
        let u_pos = fi / bins_f;
        let ac = if av >= 0.06 {
            agent_col.opacity(edge_fade)
        } else if is_thinking && abs(u_pos - shimmer_u) < 0.16 {
            let glint = 1.0 - (abs(u_pos - shimmer_u) / 0.16);
            agent_col.opacity(0.25 + 0.65 * glint)
        } else {
            dot_col.opacity(edge_fade)
        };
        pb.stroke_into(dl, 2.0, ac, false);
    }

    // Silence pause bracket between person end & agent start
    let gx0: f32 = gap_start * step_x;
    let gx1: f32 = gap_end * step_x;
    pb.reset();
    pb.move_to(kui_ui::point(gx0, y_mid - 4.5));
    pb.line_to(kui_ui::point(gx0, y_mid + 4.5));
    pb.move_to(kui_ui::point(gx0, y_mid));
    pb.line_to(kui_ui::point(gx1, y_mid));
    pb.move_to(kui_ui::point(gx1, y_mid - 4.5));
    pb.line_to(kui_ui::point(gx1, y_mid + 4.5));
    pb.stroke_into(dl, 1.25, bracket_col, false);

    let _ = phase;
    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn new(id: const u8[:] = "voice-session") -> State {
    State {
        id_str: id,
        paused: false,
        interrupted: false,
        show_transcript: true,
        noise_reduction: true,
        record_call: false,
        budget_600: false,
        settings_open: false,
        pause_tip_open: false,
        selected_slice: -1,
        barge_epoch: 0.0,
        boot_secs: 0.0,
        toast_until: 0.0,
    }
}

fn render(m: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    if m.boot_secs <= 0.0 {
        m.boot_secs = now;
    }

    // Handle control clicks
    let settings_eid = make_eid(m.id_str, "settings", 0);
    let pause_pill_eid = make_eid(m.id_str, "pausepill", 0);
    let pause_btn_eid = make_eid(m.id_str, "pausebtn", 0);
    let barge_btn_eid = make_eid(m.id_str, "bargebtn", 0);
    let opt_tr_eid = make_eid(m.id_str, "opt", 0);
    let opt_nr_eid = make_eid(m.id_str, "opt", 1);
    let opt_rec_eid = make_eid(m.id_str, "opt", 2);
    let opt_b600_eid = make_eid(m.id_str, "opt", 3);
    let opt_b800_eid = make_eid(m.id_str, "opt", 4);

    if ui.was_clicked(settings_eid) { m.settings_open = !m.settings_open; }
    if ui.was_clicked(pause_pill_eid) { m.pause_tip_open = !m.pause_tip_open; }
    if ui.was_clicked(pause_btn_eid) { m.paused = !m.paused; }
    if ui.was_clicked(barge_btn_eid) {
        m.interrupted = true;
        m.paused = false;
        m.barge_epoch = now;
        m.toast_until = now + 2.6;
    }
    if ui.was_clicked(opt_tr_eid) { m.show_transcript = !m.show_transcript; }
    if ui.was_clicked(opt_nr_eid) { m.noise_reduction = !m.noise_reduction; }
    if ui.was_clicked(opt_rec_eid) { m.record_call = !m.record_call; }
    if ui.was_clicked(opt_b600_eid) { m.budget_600 = true; }
    if ui.was_clicked(opt_b800_eid) { m.budget_600 = false; }

    for li in 0..5 {
        if ui.was_clicked(make_eid(m.id_str, "leg", li)) {
            if m.selected_slice == li { m.selected_slice = -1; } else { m.selected_slice = li; }
        }
    }

    if !rm && (!m.paused || now < m.toast_until) {
        ui.request_animation_frame();
    }

    // 9.0s conversational loop: 0..2.2s Listening, 2.2..3.1s Thinking, 3.1..9.0s Speaking
    let base_ref = if m.barge_epoch > 0.0 { m.barge_epoch } else { m.boot_secs - 5.2 };
    let t_run: f32 = if m.paused || rm { 5.2 } else { ((now - base_ref) as f32) };
    let phase: f32 = if t_run < 0.0 { 5.2 } else { t_run % 9.0 };
    let status = if phase < 2.2 {
        VoiceCallStatus.Listening
    } else if phase < 3.1 {
        VoiceCallStatus.Thinking
    } else {
        VoiceCallStatus.Speaking
    };
    if status == VoiceCallStatus.Speaking && m.barge_epoch > 0.0 && (now - m.barge_epoch) > 3.2 {
        m.interrupted = false;
    }

    let status_lbl: const u8[:] = match status {
        Listening => kui::tr(ui, "Listening", "正在倾听"),
        Thinking => kui::tr(ui, "Thinking", "思考响应中"),
        Speaking => kui::tr(ui, "Speaking", "正在播报"),
        Connecting => kui::tr(ui, "Connecting", "连接中"),
        Ended => kui::tr(ui, "Ended", "已结束"),
    };
    let status_tone = match status {
        Listening => kui::ProTone.Green,
        Thinking => kui::ProTone.Blue,
        Speaking => kui::ProTone.Blue,
        _ => kui::ProTone.Neutral,
    };

    // Latency breakdown: Endpoint 175 + STT 70 + LLM 220 + TTS 115 + Network 45 = 625 ms
    let seg_ms: i64[5] = [175, 70, 220, 115, 45];
    let total_ms: i64 = 625;
    let budget_ms: i64 = if m.budget_600 { 600 } else { 800 };
    let over_budget = total_ms > budget_ms;
    let diff_ms = if over_budget { total_ms - budget_ms } else { budget_ms - total_ms };

    // Header
    let head = kui_ui::div(ui)
        .w_full()
        .px_pad(18.0)
        .pt(14.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_agent_avatar(ui, "claude", 22.0))
                .child(kui_ui::text_el(ui, "Atlas").text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "·").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Billing support", "账单支持")).text_size(12.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(settings_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Call settings", "通话设置"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(7.0)
                .bg(if m.settings_open { p.select } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Sliders, 14.0, if m.settings_open { p.ink } else { p.muted }))
        );

    // Optional inline settings drawer
    var main_card = kui_ui::div(ui)
        .w_full()
        .max_w(540.0)
        .rounded(11.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .when(!p.dark) { it.shadow_sm() }
        .flex_col()
        .child(head);

    if m.settings_open {
        var s_panel = kui_ui::div(ui)
            .mt(8.0)
            .ml(18.0)
            .mr(18.0)
            .p(6.0)
            .rounded(9.0)
            .bg(if p.dark { kui_ui::rgb(0x202024) } else { p.subtle })
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(2.0);

        for oi in 0..5 {
            let oeid = make_eid(m.id_str, "opt", oi);
            let olbl: const u8[:] = if oi == 0 { kui::tr(ui, "Show transcript", "显示实时字幕") }
                else if oi == 1 { kui::tr(ui, "Noise reduction", "AI 降噪") }
                else if oi == 2 { kui::tr(ui, "Record call", "通话录音") }
                else if oi == 3 { "600 ms budget" }
                else { "800 ms budget" };
            let ochk = if oi == 0 { m.show_transcript }
                else if oi == 1 { m.noise_reduction }
                else if oi == 2 { m.record_call }
                else if oi == 3 { m.budget_600 }
                else { !m.budget_600 };
            if oi == 3 {
                s_panel = s_panel.child(
                    kui_ui::div(ui)
                        .mt(3.0)
                        .pt(4.0)
                        .px_pad(8.0)
                        .border_t_1()
                        .border_color(p.line)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Latency target", "延迟预算线")).text_size(10.5).text_color(p.muted))
                );
            }
            var row_el = kui_ui::div(ui)
                .id_u64(oeid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .h(26.0)
                .px_pad(8.0)
                .rounded(5.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, olbl).text_size(12.0).text_color(p.ink));
            if ochk {
                row_el = row_el.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.blue));
            }
            s_panel = s_panel.child(row_el);
        }
        main_card = main_card.child(s_panel);
    }

    // Turn badge + Live transcript + Dual Audio Waveform Lanes
    let turn_lbl = fmt_ms_sfx(6, "");
    var top_sec = kui_ui::div(ui)
        .w_full()
        .px_pad(18.0)
        .pt(14.0)
        .pb(18.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Turn", "第")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, turn_lbl).text_size(13.0).font_medium().text_color(p.strong))
                )
                .child(kui::pro_badge(ui, status_lbl, status_tone, false))
        );

    if m.show_transcript {
        // Compute spoken word frontier
        var spoken: i64 = 11;
        if status == VoiceCallStatus.Thinking {
            spoken = 0;
        } else if status == VoiceCallStatus.Speaking {
            let frac = kui_ui::clamp01((phase - 3.1) / 5.2);
            spoken = ((19.0 * frac) as i64) + 1;
            if spoken > 19 { spoken = 19; }
        } else if m.interrupted {
            spoken = 7;
        }

        var agent_words = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0);
        if status == VoiceCallStatus.Thinking && spoken == 0 {
            agent_words = agent_words.child(kui_ui::text_el(ui, kui::tr(ui, "Preparing reply…", "正在组织语音回复…")).text_size(12.5).text_color(p.muted));
        } else {
            for wi in 0..19 {
                let said = wi < spoken;
                agent_words = agent_words.child(
                    kui_ui::text_el(ui, agent_word(wi))
                        .text_size(12.5)
                        .text_color(if said { p.ink } else { p.faint })
                );
            }
            if m.interrupted {
                agent_words = agent_words.child(kui::pro_badge(ui, kui::tr(ui, "Interrupted", "已打断"), kui::ProTone.Neutral, false));
            }
        }

        let person_dot = kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded_full()
            .bg(p.chip)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, "M").text_size(9.0).font_semibold().text_color(p.text));

        top_sec = top_sec.child(
            kui_ui::div(ui)
                .mt(10.0)
                .w_full()
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .w(66.0)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(person_dot)
                                .child(kui_ui::text_el(ui, "Maya").text_size(12.0).text_color(p.text))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .child(kui_ui::text_el(ui, "So why was I charged for the year instead of monthly?").text_size(12.5).text_color(p.ink))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .w(66.0)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_agent_avatar(ui, "claude", 16.0))
                                .child(kui_ui::text_el(ui, "Atlas").text_size(12.0).text_color(p.text))
                        )
                        .child(agent_words)
                )
        );
    }

    // Dual Audio Waveform Lanes + Silence Pause Badge
    let pause_ms_lbl = fmt_ms_sfx(total_ms, " ms");
    let pause_badge = kui_ui::div(ui)
        .id_u64(pause_pill_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(20.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(if over_budget { p.red_soft } else { p.card })
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(if over_budget { p.red.opacity(0.45) } else { p.line_strong })
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, pause_ms_lbl).text_size(10.5).font_medium().text_color(if over_budget { p.red_ink } else if status == VoiceCallStatus.Thinking { p.blue } else { p.text }).whitespace_nowrap());

    let p_dot_lane = kui_ui::div(ui)
        .size(16.0)
        .flex_none()
        .rounded_full()
        .bg(p.chip)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, "M").text_size(9.0).font_semibold().text_color(p.text));

    var wave_wrap = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .h(84.0)
        .overflow_hidden()
        .child(waveform_lanes_canvas(ui, status, phase, t_run, over_budget, m.paused, rm, p))
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(32.0)
                .left(166.0)
                .child(pause_badge)
        );

    top_sec = top_sec.child(
        kui_ui::div(ui)
            .mt(14.0)
            .w_full()
            .h(84.0)
            .flex_row()
            .items_stretch()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w(66.0)
                    .flex_none()
                    .py_pad(9.0)
                    .flex_col()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .opacity(if status == VoiceCallStatus.Listening { 1.0 } else { 0.62 })
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(p_dot_lane)
                            .child(kui_ui::text_el(ui, "Maya").text_size(12.0).text_color(p.text))
                    )
                    .child(
                        kui_ui::div(ui)
                            .opacity(if status == VoiceCallStatus.Speaking { 1.0 } else { 0.62 })
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_agent_avatar(ui, "claude", 16.0))
                            .child(kui_ui::text_el(ui, "Atlas").text_size(12.0).text_color(p.text))
                    )
            )
            .child(wave_wrap)
    );

    if m.pause_tip_open {
        top_sec = top_sec.child(
            kui_ui::div(ui)
                .mt(8.0)
                .px_pad(10.0)
                .py_pad(6.0)
                .rounded(7.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Silence gap · STT + LLM + TTS", "轮次静音间隔 · STT + LLM + TTS")).text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "70 + 220 + 115 ms").text_size(11.0).font_medium().text_color(p.ink))
        );
    }

    // Panel 2: Stacked 5-Stage Voice-to-Voice Latency Breakdown vs Budget Line
    let seg_colors: kgpui::Hsla[5] = if p.dark {
        [
            kgpui::hsla(0.0, 0.0, 1.0, 0.34),
            kui_ui::rgb(0xa78bfa),
            kui_ui::rgb(0x3aa8ff),
            kui_ui::rgb(0xf472b6),
            kui_ui::rgb(0xf9a8d4),
        ]
    } else {
        [
            kgpui::hsla(0.0, 0.0, 0.0, 0.26),
            kui_ui::rgb(0x5e3ee0),
            kui_ui::rgb(0x0090fe),
            kui_ui::rgb(0xdd0674),
            kui_ui::rgb(0xf28fc0),
        ]
    };

    let max_ms_i = if budget_ms > total_ms { budget_ms } else { total_ms };
    let max_ms_f: f32 = max_ms_i;
    let scale_max: f32 = max_ms_f * 1.12;
    let bud_f: f32 = budget_ms;
    let bud_ratio = kui_ui::clamp01(bud_f / scale_max);

    var stacked_bar = kui_ui::div(ui)
        .relative()
        .mt(12.0)
        .w_full()
        .h(8.0)
        .rounded(4.0)
        .bg(p.subtle)
        .flex_row()
        .items_center()
        .gap(2.0);
    for si in 0..5 {
        let sf: f32 = seg_ms[si];
        let frac = max(0.02, min(0.95, sf / scale_max));
        let dimmed = m.selected_slice >= 0 && m.selected_slice != si;
        stacked_bar = stacked_bar.child(
            kui_ui::div(ui)
                .h_full()
                .w_pct(frac)
                .rounded(2.5)
                .bg(seg_colors[si])
                .opacity(if dimmed { 0.26 } else { 1.0 })
        );
    }
    // Budget marker vertical bar
    let bar_w_est: f32 = 500.0;
    stacked_bar = stacked_bar.child(
        kui_ui::div(ui)
            .absolute()
            .left(bud_ratio * bar_w_est)
            .top(-4.0)
            .h(16.0)
            .w(2.0)
            .rounded(1.0)
            .bg(if over_budget { p.red_ink } else { p.text })
    );

    var legend_grid = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(8.0);
    for li in 0..5 {
        let lbl: const u8[:] = if li == 0 { kui::tr(ui, "Endpoint", "端点检测") }
            else if li == 1 { kui::tr(ui, "STT", "语音转写 STT") }
            else if li == 2 { kui::tr(ui, "LLM", "模型推理 LLM") }
            else if li == 3 { kui::tr(ui, "TTS", "语音合成 TTS") }
            else { kui::tr(ui, "Network", "网络传输") };
        let hot = m.selected_slice == li;
        let dimmed = m.selected_slice >= 0 && !hot;
        let ms_f: f32 = seg_ms[li];
        let stage_r = kui_ui::clamp01(ms_f / bud_f);
        let ms_buf = fmt_ms_sfx(seg_ms[li], " ms");
        legend_grid = legend_grid.child(
            kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "leg", li))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w(162.0)
                .px_pad(6.0)
                .py_pad(4.0)
                .rounded(6.0)
                .bg(if hot { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .opacity(if dimmed { 0.34 } else { 1.0 })
                .flex_col()
                .gap(4.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(seg_colors[li]))
                                .child(kui_ui::text_el(ui, lbl).flex_1().min_w_0().text_size(11.5).text_color(p.text).truncate())
                        )
                        .child(kui_ui::text_el(ui, ms_buf).flex_none().text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(kui::pro_spring_bar(ui, stage_r, seg_colors[li], 3.5))
        );
    }

    let bud_diff_buf = fmt_ms_sfx(diff_ms, if over_budget { kui::tr(ui, " ms over", " ms 超预算") } else { kui::tr(ui, " ms under", " ms 低于预算") });
    let bud_sub_lbl: const u8[:] = if m.budget_600 {
        kui::tr(ui, "voice to voice (600 ms budget)", "端到端延迟 (600 ms 预算)")
    } else {
        kui::tr(ui, "voice to voice (800 ms budget)", "端到端延迟 (800 ms 预算)")
    };

    let lat_sec = kui_ui::div(ui)
        .w_full()
        .px_pad(18.0)
        .py_pad(16.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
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
                        .gap(5.0)
                        .child(kui_ui::text_el(ui, "625").text_size(19.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, "ms").text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, bud_sub_lbl).text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_badge(ui, bud_diff_buf, if over_budget { kui::ProTone.Red } else { kui::ProTone.Green }, false))
        )
        .child(stacked_bar)
        .child(legend_grid);

    // Footer stats & tactile Pause / Barge in controls
    let call_s: i64 = 99 + (if m.paused { 0 } else { ((now - m.boot_secs) as i64) });
    let clock_buf = fmt_clock(if call_s < 99 { 99 } else { call_s });
    let turns_buf = fmt_ms_sfx(6, kui::tr(ui, " turns", " 轮"));

    let footer = kui_ui::div(ui)
        .w_full()
        .px_pad(18.0)
        .py_pad(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .h(22.0).px_pad(7.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.5, p.muted))
                        .child(kui_ui::text_el(ui, clock_buf).text_size(11.5).text_color(p.text).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .h(22.0).px_pad(7.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 12.5, p.muted))
                        .child(kui_ui::text_el(ui, turns_buf).text_size(11.5).text_color(p.text).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .h(22.0).px_pad(7.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_svg(ui, GAUGE_STAT_SVG, 12.5, 24.0, p.muted))
                        .child(kui_ui::text_el(ui, "P50 630 ms").text_size(11.5).text_color(p.text).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(pause_btn_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(7.0)
                        .bg(p.card)
                        .hover_bg(p.chip_hover)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, if m.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause }, 12.5, p.ink))
                        .child(kui_ui::text_el(ui, if m.paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Pause", "暂停") }).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(barge_btn_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(7.0)
                        .bg(p.primary)
                        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Mic, 12.5, p.on_primary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Barge in", "插话打断")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                )
        );

    main_card = main_card
        .child(top_sec)
        .child(lat_sec)
        .child(footer);

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(8.0)
        .child(main_card);

    if now < m.toast_until {
        root = root.child(
            kui::pro_toast_banner(ui, kui::tr(ui, "Barged in — microphone active", "已打断智能体播报，麦克风已接管"), p.green)
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let eid = kui_ui::eid_hash("voice-session-demo-root");
    var st = new("voice-session-demo");
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            // bit flags in int_val: bit0=paused, bit1=interrupted, bit2=show_tr(1), bit3=nr(1), bit4=rec, bit5=budget_600, bit6=settings, bit7=pause_tip
            // bits 8..11: (selected_slice + 2)
            s.int_val = (1 << 2) | (1 << 3) | (1 << 8);
            s.clock.start_secs = kui_ui::now_secs();
            s.clock2.start_secs = 0.0;
            s.float_val = 0.0; // barge_epoch offset from boot_secs
        }
        st.paused = (s.int_val & 1) != 0;
        st.interrupted = ((s.int_val >> 1) & 1) != 0;
        st.show_transcript = ((s.int_val >> 2) & 1) != 0;
        st.noise_reduction = ((s.int_val >> 3) & 1) != 0;
        st.record_call = ((s.int_val >> 4) & 1) != 0;
        st.budget_600 = ((s.int_val >> 5) & 1) != 0;
        st.settings_open = ((s.int_val >> 6) & 1) != 0;
        st.pause_tip_open = ((s.int_val >> 7) & 1) != 0;
        st.selected_slice = ((s.int_val >> 8) & 15) - 2;
        st.boot_secs = s.clock.start_secs;
        st.toast_until = s.clock2.start_secs;
        if s.float_val > 0.0 {
            st.barge_epoch = st.boot_secs + s.float_val;
        }
    }
    let el = render(st, ui);
    {
        let s .= ui.state_of(eid);
        var flags: i64 = 0;
        if st.paused { flags |= 1; }
        if st.interrupted { flags |= (1 << 1); }
        if st.show_transcript { flags |= (1 << 2); }
        if st.noise_reduction { flags |= (1 << 3); }
        if st.record_call { flags |= (1 << 4); }
        if st.budget_600 { flags |= (1 << 5); }
        if st.settings_open { flags |= (1 << 6); }
        if st.pause_tip_open { flags |= (1 << 7); }
        s.int_val = flags | (((st.selected_slice + 2) & 15) << 8);
        s.clock.start_secs = st.boot_secs;
        s.clock2.start_secs = st.toast_until;
        if st.barge_epoch > st.boot_secs {
            s.float_val = (st.barge_epoch - st.boot_secs) as f32;
        }
    }
    el
}
