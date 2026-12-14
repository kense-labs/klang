// VoiceRecorder — Conversational voice-note thread with live waveform recording, review playback, seek, and retry.
// Source-to-source pure-K port of KUI `components/voice_recorder.rs` and `extra_story/audio.rs`.

namespace kui_voice_recorder;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum RecorderPhase {
    Idle,
    Requesting,
    Recording,
    Review,
    Sending,
    Error,
}

struct State {
    id_str: const u8[:],
    phase: RecorderPhase = RecorderPhase.Idle,
    playing_message: i64 = -1,
}

fn new(id: const u8[:] = "kui-voice-recorder") -> State {
    State {
        id_str: id,
        phase: RecorderPhase.Idle,
        playing_message: -1,
    }
}

fn format_mmss(secs: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let v = if secs < 0.0 { 0 } else { secs as i64 };
    let m = v / 60;
    let rem = v % 60;
    if rem < 10 {
        format(out, m, ":0", rem);
    } else {
        format(out, m, ":", rem);
    }
    out
}

fn fill_r(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rect(x, y, w, h);
    pb.fill_into(dl, col);
}

fn fill_rr(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, r: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rounded_rect(x, y, w, h, r, r);
    pb.fill_into(dl, col);
}

fn render_contact_portrait(ui: kui_ui::Ui&, sz: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    fill_rr(dl, pb, 0.0, 0.0, sz, sz, sz * 0.5, kui_ui::rgb(0xdfcbb8));
    fill_rr(dl, pb, sz * 0.22, sz * 0.16, sz * 0.56, sz * 0.56, sz * 0.26, kui_ui::rgb(0x523728));
    fill_rr(dl, pb, sz * 0.14, sz * 0.68, sz * 0.72, sz * 0.42, sz * 0.24, kui_ui::rgb(0x3f5b52));
    fill_r(dl, pb, sz * 0.42, sz * 0.56, sz * 0.16, sz * 0.18, kui_ui::rgb(0xe8bc9c));
    fill_rr(dl, pb, sz * 0.30, sz * 0.24, sz * 0.40, sz * 0.42, sz * 0.20, kui_ui::rgb(0xf0c7a8));
    fill_rr(dl, pb, sz * 0.28, sz * 0.18, sz * 0.44, sz * 0.16, sz * 0.08, kui_ui::rgb(0x5a3d2c));
    fill_rr(dl, pb, sz * 0.39, sz * 0.43, sz * 0.05, sz * 0.05, sz * 0.025, kui_ui::rgb(0x2a201b));
    fill_rr(dl, pb, sz * 0.56, sz * 0.43, sz * 0.05, sz * 0.05, sz * 0.025, kui_ui::rgb(0x2a201b));
    fill_rr(dl, pb, sz * 0.44, sz * 0.54, sz * 0.12, sz * 0.03, sz * 0.015, kui_ui::rgb(0xb86f5c));
    kui_ui::canvas_el(ui, sz, sz, dl.vertices)
}

fn render_message_bars(
    ui: kui_ui::Ui&,
    count: i64,
    phase: f32,
    is_playing: bool,
    play_frac: f32,
    col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w = (count as f32) * 5.0;
    let h: f32 = 22.0;
    for i in 0..count {
        let fi = i as f32;
        let peak = kui_ui::clampf(
            0.1 + 0.66 * abs(sin(fi * 0.27 + phase)) * abs(cos(fi * 0.12)),
            0.12,
            1.0,
        );
        let bh = kui_ui::clampf(peak * h, 3.0, h);
        let alpha: f32 = if is_playing && (fi / (count as f32)) <= play_frac { 0.88 } else { 0.30 };
        fill_rr(dl, pb, fi * 5.0, (h - bh) * 0.5, 3.0, bh, 1.5, col.opacity(alpha));
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_draft_waveform(ui: kui_ui::Ui&, w: f32, live: bool, t: f32, frac: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let h: f32 = 28.0;
    let cnt = kui_ui::clampf(w / 5.0, 12.0, 44.0) as i64;
    let draft_peaks: f32[12] = [0.24, 0.42, 0.72, 0.54, 0.84, 0.36, 0.62, 0.48, 0.28, 0.66, 0.52, 0.34];
    for i in 0..cnt {
        let fi = i as f32;
        let amp = if live {
            kui_ui::clampf(0.18 + 0.74 * abs(sin(fi * 0.45 + t * 5.4) * cos(fi * 0.19 - t * 2.1)), 0.14, 1.0)
        } else {
            draft_peaks[i % 12]
        };
        let bh = kui_ui::clampf(amp * h, 3.0, h);
        let alpha: f32 = if live { 0.48 } else if (fi / (cnt as f32)) <= frac { 0.85 } else { 0.28 };
        fill_rr(dl, pb, fi * 5.0, (h - bh) * 0.5, 3.0, bh, 1.5, col.opacity(alpha));
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let rec_eid = kui_ui::eid_child(sid, "rec");
    let stop_eid = kui_ui::eid_child(sid, "stop");
    let discard_eid = kui_ui::eid_child(sid, "discard");
    let send_eid = kui_ui::eid_child(sid, "send");
    let rev_play_eid = kui_ui::eid_child(sid, "rev-play");
    let seek_eid = kui_ui::eid_child(sid, "seek");
    let aux_sid = kui_ui::eid_child(sid, "aux");
    let msg_base = kui_ui::eid_child(sid, "msg");

    var clicked_msg: i64 = -1;
    for mi in 0..6 {
        if ui.was_clicked(kui_ui::eid_index(msg_base, mi)) { clicked_msg = mi; }
    }

    let clicked_rec = ui.was_clicked(rec_eid);
    let clicked_stop = ui.was_clicked(stop_eid);
    let clicked_discard = ui.was_clicked(discard_eid) || ui.key_pressed_named("Escape");
    let clicked_send = ui.was_clicked(send_eid);
    let clicked_rev_play = ui.was_clicked(rev_play_eid);
    let clicked_seek = ui.was_clicked(seek_eid);
    let sb = ui.bounds_of(seek_eid);

    var phase_i: i64 = 0;
    var rec_secs: f32 = 6.0;
    var rev_pos: f32 = 0.0;
    var rev_playing = false;
    var playing_msg: i64 = -1;
    var msg_play_frac: f32 = 0.0;
    var sent_extra: i64 = 0;
    var stage_h: f32 = 60.0;
    var live_t: f32 = 0.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.float_val = 6.0;
            r.float_val2 = 0.0;
            r.bool_val = false;
            r.scroll_x = 0.0;
            r.scroll_y = 0.0;
            r.primary_slide = kui_ui::slide_new(60.0);
        }

        if r.int_val == 0 && clicked_rec {
            r.int_val = 1;
            r.float_val = 0.0;
            r.float_val2 = 0.0;
            r.bool_val = false;
            r.scroll_x = 0.0;
            r.clock.restart(false);
            r.primary_slide.duration(60.0, 0.36, ui.reduced_motion);
        } else if r.int_val == 1 {
            let el, _ = r.clock.time(120.0, false);
            r.float_val = el;
            live_t = el;
            needs_raf = true;
            if clicked_stop {
                if r.float_val < 1.0 { r.float_val = 6.0; }
                r.int_val = 2;
                r.float_val2 = 0.0;
                r.bool_val = false;
                r.primary_slide.duration(140.0, 0.36, ui.reduced_motion);
            } else if clicked_discard {
                r.int_val = 0;
                r.primary_slide.duration(60.0, 0.32, ui.reduced_motion);
            }
        } else if r.int_val == 2 || r.int_val == 3 {
            if clicked_discard {
                r.int_val = 0;
                r.bool_val = false;
                r.primary_slide.duration(60.0, 0.32, ui.reduced_motion);
            } else if clicked_send {
                if r.int_val == 2 && r.scroll_x < 0.5 {
                    r.int_val = 3;
                    r.scroll_x = 1.0;
                    r.bool_val = false;
                    r.primary_slide.duration(168.0, 0.34, ui.reduced_motion);
                } else {
                    if r.scroll_y < 3.0 { r.scroll_y += 1.0; }
                    r.int_val = 0;
                    r.bool_val = false;
                    r.primary_slide.duration(60.0, 0.34, ui.reduced_motion);
                }
            } else {
                if clicked_rev_play {
                    r.bool_val = !r.bool_val;
                    if r.bool_val { r.clock2.restart(false); }
                }
                if clicked_seek && sb.size.width > 1.0 {
                    let frac = kui_ui::clamp01((ui.mouse_pos.x - sb.origin.x) / sb.size.width);
                    r.float_val2 = frac * r.float_val;
                    r.bool_val = false;
                }
                if r.bool_val {
                    let pel, running = r.clock2.time(r.float_val, false);
                    r.float_val2 = kui_ui::clampf(pel, 0.0, r.float_val);
                    if !running {
                        r.bool_val = false;
                        r.float_val2 = 0.0;
                    } else {
                        needs_raf = true;
                    }
                }
            }
        }

        let sh, sha = r.primary_slide.value(ui.reduced_motion);
        stage_h = sh;
        if sha { needs_raf = true; }
        phase_i = r.int_val;
        rec_secs = r.float_val;
        rev_pos = r.float_val2;
        rev_playing = r.bool_val;
        sent_extra = r.scroll_y as i64;
    }

    {
        let ar .= ui.state_of(aux_sid);
        if !ar.initialized {
            ar.initialized = true;
            ar.int_val = -1;
        }
        if clicked_msg >= 0 {
            if ar.int_val == clicked_msg {
                ar.int_val = -1;
            } else {
                ar.int_val = clicked_msg;
                ar.clock.restart(false);
            }
        }
        if ar.int_val >= 0 {
            let dur: f32 = if ar.int_val == 0 { 14.0 } else if ar.int_val == 2 { 9.0 } else { 6.0 };
            let mel, mrun = ar.clock.time(dur, false);
            msg_play_frac = kui_ui::clamp01(mel / dur);
            if !mrun {
                ar.int_val = -1;
                msg_play_frac = 0.0;
            } else {
                needs_raf = true;
            }
        }
        playing_msg = ar.int_val;
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.playing_message = playing_msg;
    if phase_i == 1 { st.phase = RecorderPhase.Recording; }
    else if phase_i == 2 { st.phase = RecorderPhase.Review; }
    else if phase_i == 3 { st.phase = RecorderPhase.Error; }
    else { st.phase = RecorderPhase.Idle; }

    let card_w = kui_ui::clampf(ui.viewport_w - 48.0, 300.0, 416.0);

    let contact_header = kui_ui::div(ui)
        .w_full()
        .pb(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .size(36.0)
                .flex_none()
                .rounded_full()
                .overflow_hidden()
                .child(render_contact_portrait(ui, 36.0)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex()
                .flex_col()
                .child(kui_ui::div(ui).text_size(14.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, "Megan Brooks")))
                .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, kui::tr(ui, "Porch renovation", "门廊翻修")))),
        );

    let total_msgs = 3 + sent_extra;
    var history = kui_ui::div(ui).w_full().flex().flex_col().gap(12.0);
    for i in 0..total_msgs {
        let outgoing = i == 1 || i >= 3;
        let dur: f32 = if i == 0 { 14.0 } else if i == 2 { 9.0 } else { 6.0 };
        let bar_cnt: i64 = if i == 0 { 30 } else if i == 2 { 24 } else { 20 };
        let bar_phase = (i + 1) as f32;
        let meta_txt = if i == 0 {
            kui::tr(ui, "9:38 AM", "上午 9:38")
        } else if i == 1 {
            kui::tr(ui, "9:40 AM", "上午 9:40")
        } else if i == 2 {
            kui::tr(ui, "9:41 AM", "上午 9:41")
        } else {
            kui::tr(ui, "Just now", "刚刚")
        };
        let is_pl = playing_msg == i;
        let meid = kui_ui::eid_index(msg_base, i);
        let bubble_bg = if outgoing { p.ink } else { p.tray };
        let bubble_fg = if outgoing { p.inverse } else { p.ink };
        let btn_bg = if outgoing { p.inverse } else { p.ink };
        let btn_fg = if outgoing { p.ink } else { p.inverse };
        let dur_buf = format_mmss(dur);

        let bubble = kui_ui::div(ui)
            .h(44.0)
            .pl(6.0)
            .pr(14.0)
            .py_pad(6.0)
            .rounded_full()
            .bg(bubble_bg)
            .text_color(bubble_fg)
            .flex()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(meid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Play message", "播放语音"))
                    .size(32.0)
                    .flex_none()
                    .rounded_full()
                    .bg(btn_bg)
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, if is_pl { kui::Glyph.Pause } else { kui::Glyph.Play }, 13.0, btn_fg)),
            )
            .child(render_message_bars(ui, bar_cnt, bar_phase, is_pl, msg_play_frac, bubble_fg))
            .child(
                kui_ui::div(ui)
                    .min_w(32.0)
                    .text_size(12.0)
                    .opacity(0.82)
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, dur_buf)),
            );

        var row_wrap = kui_ui::div(ui).w_full().flex().flex_col().gap(4.0);
        if outgoing {
            row_wrap = row_wrap.items_end().child(bubble);
        } else {
            row_wrap = row_wrap
                .relative()
                .pl(38.0)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .top(8.0)
                        .size(28.0)
                        .rounded_full()
                        .overflow_hidden()
                        .child(render_contact_portrait(ui, 28.0)),
                )
                .child(bubble);
        }
        row_wrap = row_wrap.child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .text_size(11.5)
                .text_color(p.faint)
                .child(kui_ui::text_el(ui, meta_txt)),
        );
        history = history.child(row_wrap);
    }

    var composer = kui_ui::div(ui)
        .w_full()
        .min_h(stage_h)
        .border_t_1()
        .border_color(p.line)
        .pt(12.0)
        .flex()
        .flex_col()
        .gap(10.0);

    if phase_i == 0 {
        composer = composer.child(
            kui_ui::div(ui)
                .w_full()
                .h(48.0)
                .flex()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().text_size(14.0).text_color(p.faint).child(kui_ui::text_el(ui, kui::tr(ui, "Tap to record", "点击录音"))))
                .child(
                    kui_ui::div(ui)
                        .id_u64(rec_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Record", "录音"))
                        .size(48.0)
                        .flex_none()
                        .rounded_full()
                        .bg(p.ink)
                        .flex()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Mic, 18.0, p.inverse)),
                ),
        );
    } else if phase_i == 1 {
        let live_wf_w = kui_ui::clampf(card_w - 220.0, 90.0, 190.0);
        let rec_buf = format_mmss(rec_secs);
        composer = composer.child(
            kui_ui::div(ui)
                .w_full()
                .h(48.0)
                .flex()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(discard_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Discard", "放弃"))
                        .size(40.0)
                        .flex_none()
                        .rounded_full()
                        .bg(if ui.is_hovered(discard_eid) { p.tray } else { kgpui::transparent_black() })
                        .flex()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Trash, 16.0, if ui.is_hovered(discard_eid) { p.danger } else { p.secondary })),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .h(48.0)
                        .pl(14.0)
                        .pr(12.0)
                        .rounded(r_surf)
                        .bg(kui_ui::mix_color(p.tray, p.bright, 0.08))
                        .flex()
                        .items_center()
                        .gap(10.0)
                        .child(kui_ui::div(ui).size(8.0).flex_none().rounded_full().bg(p.danger))
                        .child(kui_ui::div(ui).text_size(14.0).text_color(p.ink).whitespace_nowrap().child(kui_ui::text_el(ui, rec_buf)))
                        .child(render_draft_waveform(ui, live_wf_w, true, live_t, 0.0, p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(stop_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Stop", "停止"))
                        .size(48.0)
                        .flex_none()
                        .rounded_full()
                        .bg(p.bright)
                        .flex()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui_ui::div(ui).size(14.0).rounded(2.0).bg(p.inverse)),
                ),
        );
    } else {
        let is_error = phase_i == 3;
        let frac = if rec_secs > 0.01 { kui_ui::clamp01(rev_pos / rec_secs) } else { 0.0 };
        let rev_wf_w = kui_ui::clampf(card_w - 134.0, 120.0, 250.0);
        let seek_w = card_w - 28.0;
        let dur_buf = format_mmss(rec_secs);

        composer = composer.child(
            kui_ui::div(ui)
                .w_full()
                .flex()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(rev_play_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(if rev_playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") })
                        .size(32.0)
                        .flex_none()
                        .rounded_full()
                        .bg(p.ink)
                        .flex()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, if rev_playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 14.0, p.inverse)),
                )
                .child(render_draft_waveform(ui, rev_wf_w, false, 0.0, frac, p.ink))
                .child(kui_ui::div(ui).text_size(13.0).text_color(p.secondary).whitespace_nowrap().child(kui_ui::text_el(ui, dur_buf))),
        );

        if is_error {
            composer = composer.child(
                kui_ui::div(ui)
                    .role(kgpui::Role.Alert)
                    .text_size(12.5)
                    .text_color(p.danger)
                    .child(kui_ui::text_el(
                        ui,
                        kui::tr(ui, "Sample send failed; your recording is preserved.", "样例发送失败，录音草稿已保留。"),
                    )),
            );
        }

        composer = composer.child(
            kui_ui::div(ui)
                .id_u64(seek_eid)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Seek", "播放位置"))
                .w(seek_w)
                .h(16.0)
                .flex()
                .items_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w(seek_w)
                        .h(4.0)
                        .rounded(2.0)
                        .bg(p.line)
                        .child(kui_ui::div(ui).w(seek_w * frac).h(4.0).rounded(2.0).bg(p.ink)),
                ),
        );

        let send_lbl = if is_error { kui::tr(ui, "Retry", "重试") } else { kui::tr(ui, "Send", "发送") };
        composer = composer.child(
            kui_ui::div(ui)
                .w_full()
                .flex()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .id_u64(discard_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Discard", "放弃"))
                        .size(40.0)
                        .rounded_full()
                        .bg(if ui.is_hovered(discard_eid) { p.tray } else { kgpui::transparent_black() })
                        .flex()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Trash, 16.0, if ui.is_hovered(discard_eid) { p.danger } else { p.secondary })),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(send_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(send_lbl)
                        .h(40.0)
                        .px_pad(16.0)
                        .rounded_full()
                        .bg(p.bright)
                        .flex()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.inverse)
                        .whitespace_nowrap()
                        .child(kui::glyph_icon(ui, kui::Glyph.Send, 16.0, p.inverse))
                        .child(kui_ui::text_el(ui, send_lbl)),
                ),
        );
    }

    let card = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label("Megan Brooks")
        .w(card_w)
        .p(14.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex()
        .flex_col()
        .gap(12.0)
        .child(contact_header)
        .child(history)
        .child(composer);

    kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .items_center()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-voice-recorder-demo");
    render(st, ui)
}
