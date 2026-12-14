// SpeechPlayer — AI read-aloud controller with model attribution mark, live synced word highlight,
// GPU audio waveform seek bar, playback speed cycle (1x / 1.5x / 2x), and voice selector menu.
// Direct pure-K port of upstream KUI `registry/src/components/speech_player.rs`
// and `apps/story/src/extra_story/speech.rs` ("speech-player").

namespace kui_speech_player;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.pro_icons;
import components.pro_chrome;

enum SpeechPhase {
    Idle,
    Preparing,
    Playing,
    Paused,
    Finished,
    Error,
}

enum SpeechEvent {
    None,
    Start,
    Pause,
    Resume,
    Retry,
    Stop,
    Seek,
    Speed,
    Voice,
}

struct SpeechVoice {
    id: const u8[:],
    label_en: const u8[:],
    label_zh: const u8[:],
}

struct SpeechPlayer {
    id_str: const u8[:],
    label_en: const u8[:] = "Sample read aloud",
    label_zh: const u8[:] = "样例朗读",
    model: const u8[:] = "Claude Sonnet 5.5",
    show_transport: bool = true,
    phase: SpeechPhase = SpeechPhase.Playing,
    position: f32 = 4.8,
    duration: f32 = 22.0,
    speed: f32 = 1.0,
    voice_idx: i64 = 0,
    voice_menu: bool = false,
    fail_next: bool = false,
    error_en: const u8[:] = "Sample speech request failed. Try again.",
    error_zh: const u8[:] = "样例朗读请求失败，请重试。",
}

fn new(id: const u8[:]) -> SpeechPlayer {
    SpeechPlayer {
        id_str: id,
        phase: SpeechPhase.Playing,
        position: 4.8,
        duration: 22.0,
        speed: 1.0,
        voice_idx: 0,
        voice_menu: false,
        fail_next: false,
    }
}

fn phase_to_i64(ph: SpeechPhase) -> i64 {
    match ph {
        .Idle => 0,
        .Preparing => 1,
        .Playing => 2,
        .Paused => 3,
        .Finished => 4,
        .Error => 5,
    }
}

fn phase_from_i64(i: i64) -> SpeechPhase {
    if i == 1 { return SpeechPhase.Preparing; }
    if i == 2 { return SpeechPhase.Playing; }
    if i == 3 { return SpeechPhase.Paused; }
    if i == 4 { return SpeechPhase.Finished; }
    if i == 5 { return SpeechPhase.Error; }
    SpeechPhase.Idle
}

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    v
}

fn fmt_mmss(buf: u8[..16]&, secs_f: f32) {
    let s = floor(max(0.0, secs_f)) as i64;
    let m = s / 60;
    let r = s - m * 60;
    if m >= 10 { buf.push('0' + ((m / 10) % 10) as u8); }
    buf.push('0' + (m % 10) as u8);
    buf.push(':');
    buf.push('0' + ((r / 10) % 10) as u8);
    buf.push('0' + (r % 10) as u8);
}

fn voice_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 1 { return kui::tr(ui, "Leo", "小乐"); }
    kui::tr(ui, "Ava", "小安")
}

fn speed_label(speed_idx: i64) -> const u8[:] {
    if speed_idx == 1 { return "1.5×"; }
    if speed_idx == 2 { return "2×"; }
    "1×"
}

fn speed_value(speed_idx: i64) -> f32 {
    if speed_idx == 1 { return 1.5; }
    if speed_idx == 2 { return 2.0; }
    1.0
}

fn en_word_at(i: i64) -> const u8[:] {
    if i == 0 { return "Your"; }
    if i == 1 { return "flight"; }
    if i == 2 { return "to"; }
    if i == 3 { return "Lisbon"; }
    if i == 4 { return "leaves"; }
    if i == 5 { return "Thursday"; }
    if i == 6 { return "at"; }
    if i == 7 { return "7:40"; }
    if i == 8 { return "from"; }
    if i == 9 { return "Zurich,"; }
    if i == 10 { return "gate"; }
    if i == 11 { return "A54."; }
    if i == 12 { return "Check-in"; }
    if i == 13 { return "closes"; }
    if i == 14 { return "40"; }
    if i == 15 { return "minutes"; }
    if i == 16 { return "before"; }
    if i == 17 { return "departure,"; }
    if i == 18 { return "so"; }
    if i == 19 { return "plan"; }
    if i == 20 { return "to"; }
    if i == 21 { return "reach"; }
    if i == 22 { return "the"; }
    if i == 23 { return "airport"; }
    if i == 24 { return "by"; }
    if i == 25 { return "6:15."; }
    if i == 26 { return "Lisbon"; }
    if i == 27 { return "looks"; }
    if i == 28 { return "warm,"; }
    if i == 29 { return "with"; }
    if i == 30 { return "a"; }
    if i == 31 { return "light"; }
    if i == 32 { return "breeze"; }
    if i == 33 { return "off"; }
    if i == 34 { return "the"; }
    if i == 35 { return "river."; }
    if i == 36 { return "Your"; }
    if i == 37 { return "hotel"; }
    if i == 38 { return "holds"; }
    if i == 39 { return "the"; }
    if i == 40 { return "room"; }
    if i == 41 { return "until"; }
    "midnight."
}

fn zh_chunk_at(i: i64) -> const u8[:] {
    if i == 0 { return "您飞往"; }
    if i == 1 { return "里斯本的"; }
    if i == 2 { return "航班将于"; }
    if i == 3 { return "周四 7:40 "; }
    if i == 4 { return "从苏黎世"; }
    if i == 5 { return "起飞，"; }
    if i == 6 { return "登机口 A54。"; }
    if i == 7 { return "值机在"; }
    if i == 8 { return "起飞前"; }
    if i == 9 { return "40 分钟"; }
    if i == 10 { return "结束，"; }
    if i == 11 { return "建议 6:15 "; }
    if i == 12 { return "到机场。"; }
    if i == 13 { return "里斯本"; }
    if i == 14 { return "天气温暖，"; }
    if i == 15 { return "河边有"; }
    if i == 16 { return "微风。"; }
    if i == 17 { return "酒店将为您"; }
    if i == 18 { return "保留房间"; }
    "至午夜。"
}

fn waveform_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    ratio: f32,
    playing: bool,
    now: f64,
    p: kui::Paint
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let bars: i64 = 44;
    let step = w / bars;
    let bar_w = max(2.0, step - 2.2);
    let t = now as f32;
    let r = clamp01(ratio);

    var i: i64 = 0;
    while i < bars {
        let frac = (i + 0.5) / bars;
        // Speech envelope contour with subtle live breathing on bars near playhead.
        let fi: f32 = i;
        let env: f32 = 0.28 + 0.52 * abs(sin(fi * 0.62 + 0.4)) + 0.20 * abs(cos(fi * 1.43));
        let pulse: f32 = if playing && abs(frac - r) < 0.08 {
            0.16 * abs(sin(t * 9.0 + fi * 0.9))
        } else {
            0.0
        };
        let bh = max(3.5, min(h - 2.0, (env + pulse) * (h - 3.0)));
        let bx = i * step + (step - bar_w) * 0.5;
        let by = (h - bh) * 0.5;
        let col = if frac <= r { p.bright } else { p.ink.opacity(0.16) };
        var pb = kui_ui::PathBuilder { .. };
        pb.add_rounded_rect(bx, by, bar_w, bh, bar_w * 0.5, bar_w * 0.5);
        pb.fill_into(dl, col);
        i = i + 1;
    }

    // Playhead dot.
    let px_pos = max(4.0, min(w - 4.0, r * w));
    var hd = kui_ui::PathBuilder { .. };
    hd.add_circle(px_pos, h * 0.5, 4.5, 16);
    hd.fill_into(dl, p.panel);
    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(px_pos, h * 0.5, 3.0, 14);
    dot.fill_into(dl, p.bright);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn build_word_flow(
    ui: kui_ui::Ui&,
    root_id: u64,
    active_idx: i64,
    show_highlight: bool,
    p: kui::Paint
) -> kui_ui::El, i64 {
    let total: i64 = if ui.chinese { 20 } else { 43 };
    var clicked_word: i64 = -1;
    var flow = kui_ui::div(ui)
        .w_full().flex().flex_wrap().items_center().gap(if ui.chinese { 1.0 } else { 4.0 });

    var i: i64 = 0;
    while i < total {
        let wid = kui_ui::eid_index(kui_ui::eid_child(root_id, "word"), i);
        if ui.was_clicked(wid) { clicked_word = i; }
        let is_cur = show_highlight && i == active_idx;
        let is_past = show_highlight && i < active_idx;
        let tok: const u8[:] = if ui.chinese { zh_chunk_at(i) } else { en_word_at(i) };
        let bg_col = if is_cur { p.bright.opacity(0.20) } else { p.panel.opacity(0.0) };
        let fg_col = if is_cur { p.ink } else if is_past { p.ink.opacity(0.76) } else { p.secondary };
        let el = kui_ui::div(ui)
            .id_u64(wid).cursor_pointer()
            .px_pad(if is_cur { 4.0 } else { 1.0 }).py_pad(1.0)
            .rounded(6.0).bg(bg_col)
            .text_size(14.0).line_height(22.0)
            .font_weight(if is_cur { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
            .text_color(fg_col)
            .text(tok);
        flow = flow.child(el);
        i = i + 1;
    }
    return flow, clicked_word;
}

fn render(sp: SpeechPlayer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = 10.0;
    let root_id = kui_ui::eid_hash(sp.id_str);
    let aux_id = kui_ui::eid_child(root_id, "aux");
    let now = kui_ui::now_secs();

    // Persistent playback state:
    // root_id: int_val = phase (0..5), float_val = position (0..duration), bool_val = voice_menu, clock.start_secs = last tick
    // aux_id:  int_val = speed_idx (0=1x, 1=1.5x, 2=2x) + 8*voice_idx, bool_val = fail_next
    var ph_i = phase_to_i64(sp.phase);
    var pos = sp.position;
    var menu_open = sp.voice_menu;
    var speed_idx: i64 = 0;
    var voice_idx = sp.voice_idx;
    var fail_next = sp.fail_next;

    {
        let aux .= ui.state_of(aux_id);
        if !aux.initialized {
            aux.initialized = true;
            aux.int_val = 0;
            aux.bool_val = sp.fail_next;
        }
        speed_idx = aux.int_val % 8;
        voice_idx = aux.int_val / 8;
        fail_next = aux.bool_val;
    }
    let cur_speed = speed_value(speed_idx);
    {
        let st .= ui.state_of(root_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = ph_i;
            st.float_val = sp.position;
            st.bool_val = false;
            st.clock.start_secs = now;
        } else {
            ph_i = st.int_val;
            menu_open = st.bool_val;
            let dt = now - st.clock.start_secs;
            st.clock.start_secs = now;
            if ph_i == 2 && dt > 0.0 {
                let capped = if dt > 0.15 { 0.15 } else { dt };
                var np = st.float_val + (capped * cur_speed) as f32;
                if np >= sp.duration {
                    np = sp.duration;
                    st.int_val = 4; // Finished
                    ph_i = 4;
                }
                st.float_val = np;
            }
            pos = st.float_val;
        }
    }

    sp.phase = phase_from_i64(ph_i);
    sp.position = pos;
    sp.speed = cur_speed;
    sp.voice_idx = voice_idx;
    sp.voice_menu = menu_open;
    sp.fail_next = fail_next;

    let ratio = if sp.duration > 0.0 { clamp01(pos / sp.duration) } else { 0.0 };
    let word_cnt: i64 = if ui.chinese { 20 } else { 43 };
    let active_word = min(word_cnt - 1, floor(ratio * word_cnt) as i64);
    let show_hl = ph_i == 2 || ph_i == 3 || ph_i == 4;

    // Model header with Anthropic brand mark.
    let bm, _ = kui::infer_app_brand(sp.model);
    let model_row = kui_ui::div(ui)
        .w_full().flex().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(8.0)
                .child(kui::brand_mark_el(ui, bm, 16.0, p.secondary))
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0).font_medium().text_color(p.ink)
                        .text(sp.model)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none().whitespace_nowrap()
                .text_size(11.0).text_color(p.faint)
                .text(kui::tr(ui, "Click any word to seek", "点击词语跳转"))
        );

    let words_el, clicked_word = build_word_flow(ui, root_id, active_word, show_hl, p);

    // Transport controls.
    let play_id = kui_ui::eid_child(root_id, "play");
    let speed_id = kui_ui::eid_child(root_id, "speed");
    let voice_id = kui_ui::eid_child(root_id, "voice");
    let stop_id = kui_ui::eid_child(root_id, "stop");

    let play_clicked = ui.was_clicked(play_id);
    let speed_clicked = ui.was_clicked(speed_id);
    let voice_clicked = ui.was_clicked(voice_id);
    let stop_clicked = ui.was_clicked(stop_id);

    // Clickable 8-zone overlay on top of the GPU waveform canvas so clicking seeks cleanly.
    var clicked_seek_zone: i64 = -1;
    let wave_w: f32 = 248.0;
    let wave_h: f32 = 24.0;
    var seek_overlay = kui_ui::div(ui)
        .absolute().left(0.0).top(0.0).w(wave_w).h(wave_h)
        .flex().items_center();
    var zi: i64 = 0;
    while zi < 8 {
        let zid = kui_ui::eid_index(kui_ui::eid_child(root_id, "seekz"), zi);
        if ui.was_clicked(zid) { clicked_seek_zone = zi; }
        seek_overlay = seek_overlay.child(
            kui_ui::div(ui).id_u64(zid).cursor_pointer().flex_1().h_full()
        );
        zi = zi + 1;
    }

    var mmss_buf: u8[..16] = [];
    fmt_mmss(mmss_buf, pos);

    let transport = kui_ui::div(ui)
        .w_full().h(34.0).flex().items_center().gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(play_id).role(kgpui::Role.Button).cursor_pointer()
                .w(32.0).h(32.0).flex_none().rounded(999.0)
                .bg(p.bright)
                .flex().items_center().justify_center()
                .child(kui::glyph_icon(
                    ui,
                    if ph_i == 2 { kui::Glyph.Pause } else { kui::Glyph.Play },
                    15.0,
                    p.inverse
                ))
        )
        .child(
            kui_ui::div(ui)
                .w(34.0).flex_none().text_center()
                .text_size(12.0).font_mono().text_color(p.faint)
                .text(mmss_buf)
        )
        .child(
            kui_ui::div(ui)
                .relative().w(wave_w).h(wave_h).flex_none()
                .flex().items_center()
                .child(waveform_canvas(ui, wave_w, wave_h, ratio, ph_i == 2, now, p))
                .child(seek_overlay)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(speed_id).role(kgpui::Role.Button).cursor_pointer()
                .min_w(40.0).h(30.0).px_pad(8.0).flex_none()
                .rounded(8.0).bg(p.tray)
                .flex().items_center().justify_center()
                .text_size(12.0).font_mono().font_medium().text_color(p.secondary)
                .text(speed_label(speed_idx))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(voice_id).role(kgpui::Role.Button).cursor_pointer()
                .h(30.0).px_pad(10.0).flex_none()
                .rounded(8.0)
                .bg(if menu_open { kui_ui::mix_color(p.panel, p.bright, 0.12) } else { p.tray })
                .flex().items_center().justify_center().gap(4.0)
                .text_size(12.5).whitespace_nowrap()
                .text_color(if menu_open { p.ink } else { p.secondary })
                .text(voice_label(ui, voice_idx))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(stop_id).role(kgpui::Role.Button).cursor_pointer()
                .w(30.0).h(30.0).flex_none().rounded(8.0)
                .bg(p.tray)
                .flex().items_center().justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 13.0, p.secondary))
        );

    var card = kui_ui::div(ui)
        .id_u64(root_id).role(kgpui::Role.Group)
        .w(522.0).flex_none()
        .pt(16.0).px_pad(16.0).pb(12.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex().flex_col().gap(12.0)
        .child(model_row)
        .child(words_el);

    if ph_i == 5 {
        card = card.child(
            kui_ui::div(ui)
                .role(kgpui::Role.Alert)
                .text_size(12.5).text_color(p.danger)
                .text(kui::tr(ui, sp.error_en, sp.error_zh))
        );
    }
    card = card.child(transport);

    var clicked_voice_opt: i64 = -1;
    if menu_open {
        var menu = kui_ui::div(ui)
            .role(kgpui::Role.Group)
            .w(240.0).p(6.0).rounded(r)
            .border_1().border_color(p.line).bg(p.panel)
            .flex().flex_col().gap(4.0);
        var vi: i64 = 0;
        while vi < 2 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(root_id, "vopt"), vi);
            if ui.was_clicked(oid) { clicked_voice_opt = vi; }
            let is_sel = vi == voice_idx;
            let opt = kui_ui::div(ui)
                .id_u64(oid).role(kgpui::Role.RadioButton).cursor_pointer()
                .w_full().px_pad(10.0).py_pad(7.0).rounded(8.0)
                .bg(if is_sel { p.tray } else { p.panel })
                .flex().items_center().justify_between()
                .child(
                    kui_ui::div(ui)
                        .text_size(13.5).font_medium().text_color(p.ink)
                        .text(voice_label(ui, vi))
                );
            var opt_done = opt;
            if is_sel {
                opt_done = opt_done.child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.bright));
            }
            menu = menu.child(opt_done);
            vi = vi + 1;
        }
        card = card.child(menu);
    }

    // Apply interactions after layout reads.
    var next_ph = ph_i;
    var next_pos = pos;
    var next_menu = menu_open;
    var next_speed = speed_idx;
    var next_voice = voice_idx;
    var next_fail = fail_next;

    if play_clicked {
        if ph_i == 2 {
            next_ph = 3; // Pause
        } else if fail_next {
            next_ph = 5; // Simulated Error
            next_fail = false;
        } else {
            if ph_i == 4 || pos >= sp.duration - 0.1 { next_pos = 0.0; }
            next_ph = 2; // Playing
        }
    }
    if stop_clicked {
        next_ph = 0;
        next_pos = 0.0;
        next_menu = false;
    }
    if speed_clicked {
        next_speed = (speed_idx + 1) % 3;
    }
    if voice_clicked {
        next_menu = !menu_open;
    }
    if clicked_voice_opt >= 0 {
        next_voice = clicked_voice_opt;
        next_menu = false;
    }
    if clicked_seek_zone >= 0 {
        next_pos = ((clicked_seek_zone + 0.5) / 8.0) * sp.duration;
        if next_ph == 0 || next_ph == 4 { next_ph = 2; }
    }
    if clicked_word >= 0 {
        next_pos = (clicked_word / (word_cnt as f32)) * sp.duration;
        if next_ph == 0 || next_ph == 4 { next_ph = 2; }
    }

    {
        let st .= ui.state_of(root_id);
        st.int_val = next_ph;
        st.float_val = next_pos;
        st.bool_val = next_menu;
        st.clock.start_secs = now;
    }
    {
        let aux .= ui.state_of(aux_id);
        aux.int_val = next_speed + 8 * next_voice;
        aux.bool_val = next_fail;
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let root_id = kui_ui::eid_hash("speech_player_demo");
    let aux_id = kui_ui::eid_child(root_id, "aux");
    let fail_btn_id = kui_ui::eid_child(root_id, "fail_next_btn");

    var sp = new("speech_player_demo");
    let card = render(sp, ui);

    let fail_clicked = ui.was_clicked(fail_btn_id);
    var fail_on = false;
    {
        let aux .= ui.state_of(aux_id);
        if fail_clicked {
            aux.bool_val = !aux.bool_val;
        }
        fail_on = aux.bool_val;
    }

    let fail_toggle = kui_ui::div(ui)
        .id_u64(fail_btn_id).role(kgpui::Role.CheckBox).cursor_pointer()
        .h(32.0).px_pad(12.0).rounded(8.0)
        .border_1().border_color(if fail_on { p.danger.opacity(0.45) } else { p.line })
        .bg(if fail_on { kui_ui::mix_color(p.panel, p.danger, 0.08) } else { p.panel })
        .flex().items_center().gap(8.0)
        .text_size(12.5).text_color(if fail_on { p.ink } else { p.secondary })
        .child(kui_ui::div(ui).text(if fail_on { "☑" } else { "☐" }))
        .child(kui_ui::div(ui).whitespace_nowrap().text(kui::tr(ui, "Fail the next speech request", "模拟下次朗读失败")));

    kui_ui::div(ui)
        .w_full().py_pad(20.0).px_pad(12.0)
        .flex().flex_col().items_center().justify_center().gap(14.0)
        .child(card)
        .child(fail_toggle)
}
