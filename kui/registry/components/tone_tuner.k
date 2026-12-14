// ToneTuner — Interactive reply tone adjuster with voice presets, Formality/Detail sliders, diff switch, and clipboard copy.
// Source-to-source pure-K port of KUI `registry/src/components/tone_tuner.rs` & `extra_story/tone_tuner.rs`.

namespace kui_tone_tuner;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.brand_mark;
import primitives.clipboard;
import components.pro_chrome;
import components.slider;

enum VoiceTone {
    Neutral,
    Friendly,
    Confident,
    Empathetic,
}

struct ToneSettings {
    formality: i64 = 1,
    detail: i64 = 1,
    voice: VoiceTone = VoiceTone.Neutral,
}

enum ToneStatus {
    Original,
    Waiting,
    Rewriting,
    Rewritten,
    Stopped,
    Error,
}

enum ToneTunerEvent {
    Settings,
    Rewrite,
    Cancel,
    Changed,
    Rewritten,
    CopyResult,
}

struct RequestGate {
    serial: u64 = 0,
    has_active: bool = false,
    active: u64 = 0,
}

fn gate_begin(g: RequestGate&) -> u64 {
    g.serial += 1;
    g.has_active = true;
    g.active = g.serial;
    g.serial
}

fn gate_cancel(g: RequestGate&) -> bool {
    if !g.has_active { return false; }
    g.has_active = false;
    true
}

fn gate_settle(g: RequestGate&, ticket: u64) -> bool {
    if g.has_active && g.active == ticket {
        g.has_active = false;
        return true;
    }
    false
}

struct ToneTuner {
    initialized: bool = false,
    model: u8[..32] = [],
    settings: ToneSettings = ToneSettings {},
    applied_settings: ToneSettings = ToneSettings {},
    status: ToneStatus = ToneStatus.Original,
    gate: RequestGate = RequestGate {},
    rewrite_started_at: f64 = 0.0,
    changes_count: i64 = 0,
    show_changes: bool = true,
    changes_motion: kui_ui::Slide = kui_ui::Slide {},
    copied_state: i64 = 0, // 0 none, 1 ok, -1 failed
}

fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}

fn init_demo(st: ToneTuner&) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_32(st.model, "Claude Sonnet 5.5");
    st.settings = ToneSettings { formality: 1, detail: 1, voice: VoiceTone.Neutral };
    st.applied_settings = st.settings;
    st.status = ToneStatus.Original;
    st.show_changes = true;
    st.changes_motion.reset(1.0);
    st.changes_count = 0;
    st.copied_state = 0;
}

fn trigger_rewrite(st: ToneTuner&, next: ToneSettings, now: f64) {
    if next.formality == st.settings.formality && next.detail == st.settings.detail && next.voice == st.settings.voice {
        return;
    }
    st.settings = next;
    let _ = gate_cancel(st.gate);
    let _ = gate_begin(st.gate);
    st.rewrite_started_at = now;
    st.status = ToneStatus.Rewriting;
    st.copied_state = 0;
}

fn greeting_text(ui: kui_ui::Ui&, s: ToneSettings) -> const u8[:] {
    if s.formality == 2 { return kui::tr(ui, "Dear Sofia,", "Sofia，您好："); }
    if s.voice == VoiceTone.Friendly { return kui::tr(ui, "Hi Sofia!", "Sofia，你好！"); }
    if s.voice == VoiceTone.Empathetic {
        return kui::tr(ui, "Hi Sofia, I'm sorry for the duplicate charge.", "Sofia，你好。很抱歉给你带来了重复扣款的困扰。");
    }
    kui::tr(ui, "Hi Sofia,", "Sofia，你好。")
}

fn body_text(ui: kui_ui::Ui&, s: ToneSettings) -> const u8[:] {
    if s.detail == 0 {
        return kui::tr(
            ui,
            "We found a duplicate charge of $1,240 on invoice INV-20481. We have issued a refund to your original payment method.",
            "我们查到发票 INV-20481 上重复扣了 1,240 美元，已原路退款。"
        );
    }
    kui::tr(
        ui,
        "We found a duplicate charge of $1,240 on invoice INV-20481. We have issued a refund to your original payment method. It may take 5–10 business days to appear.\n\nPlease reply if you need anything else.\n\nBest,\nJordan",
        "我们查到发票 INV-20481 上重复扣了 1,240 美元，已原路退款。款项预计在 5–10 个工作日内到账。\n\n如需其他帮助，请直接回复。\n\nJordan"
    )
}

fn extra_detail_text(ui: kui_ui::Ui&, s: ToneSettings) -> const u8[:] {
    if s.detail == 2 {
        return kui::tr(ui, "You do not need to take any further action.", "你无需执行其他操作。");
    }
    ""
}

fn compute_changes(s: ToneSettings) -> i64 {
    var cnt: i64 = 0;
    if s.formality == 2 { cnt += 2; }
    else if s.voice == VoiceTone.Friendly { cnt += 1; }
    else if s.voice == VoiceTone.Empathetic { cnt += 7; }
    if s.detail == 0 { cnt += 14; }
    else if s.detail == 2 { cnt += 9; }
    cnt
}

fn compute_words(s: ToneSettings) -> i64 {
    var base: i64 = 42;
    if s.voice == VoiceTone.Empathetic { base += 6; }
    if s.detail == 0 { base = 24; }
    else if s.detail == 2 { base += 9; }
    base
}

fn render(st: ToneTuner&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let now = kui_ui::now_secs();
    let compact = ui.viewport_w < 552.0;
    let inset: f32 = if compact { 16.0 } else { 24.0 };

    // Settle simulated 0.65s rewrite
    if st.gate.has_active && (st.status == ToneStatus.Waiting || st.status == ToneStatus.Rewriting) {
        if now - st.rewrite_started_at >= 0.65 {
            let ticket = st.gate.active;
            if gate_settle(st.gate, ticket) {
                st.applied_settings = st.settings;
                st.changes_count = compute_changes(st.applied_settings);
                st.status = if st.changes_count == 0 { ToneStatus.Original } else { ToneStatus.Rewritten };
            }
        } else {
            ui.request_animation_frame();
        }
    }

    let sw_val, _, sw_act = st.changes_motion.sample(now);
    if sw_act { ui.request_animation_frame(); }
    let switches = kui_ui::clamp01(sw_val);

    let words = compute_words(st.applied_settings);
    let status_lbl = match st.status {
        .Original => kui::tr(ui, "Original draft", "原始草稿"),
        .Waiting => kui::tr(ui, "Rewriting…", "正在调整…"),
        .Rewriting => kui::tr(ui, "Rewriting…", "正在调整…"),
        .Rewritten => kui::tr(ui, "Rewritten", "已调整"),
        .Stopped => kui::tr(ui, "Stopped", "已停止"),
        .Error => kui::tr(ui, "Could not rewrite", "调整失败"),
    };

    // Header: recipient portrait + name + subject + stats
    let header = kui_ui::div(ui).w_full().min_h(60.0).py_pad(10.0).px_pad(inset)
        .border_b_1().border_color(p.line)
        .flex().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(10.0).flex_1().min_w(0.0)
                .child(kui::pro_person_avatar(ui, "Sofia Ramirez", 36.0, false, kui::ProPresence.Hidden))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, "Sofia Ramirez").text_size(14.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Re: Duplicate charge on INV-20481", "回复：发票 INV-20481 重复扣款")).text_size(12.0).text_color(p.secondary))
                )
        )
        .child(
            kui_ui::text_el(ui, str(st.changes_count, " ", kui::tr(ui, "changed", "处修改"), " · ", words, " ", kui::tr(ui, "words", "词")))
                .text_size(12.0).text_color(p.secondary).whitespace_nowrap()
        );

    // Draft preview with live changed-sentence highlight when show_changes is ON
    let greet = greeting_text(ui, st.applied_settings);
    let body = body_text(ui, st.applied_settings);
    let extra = extra_detail_text(ui, st.applied_settings);
    let greet_changed = st.show_changes && (st.applied_settings.formality == 2 || st.applied_settings.voice == VoiceTone.Friendly || st.applied_settings.voice == VoiceTone.Empathetic);
    let extra_changed = st.show_changes && extra.len > 0;
    let tint = p.success.opacity(0.19);

    var draft_box = kui_ui::div(ui).w_full().pt(18.0).px_pad(inset).pb(18.0)
        .flex().flex_col().gap(10.0);

    var greet_el = kui_ui::div(ui).rounded(4.0)
        .child(kui_ui::text_el(ui, greet).text_size(14.5).text_color(p.ink));
    if greet_changed { greet_el = greet_el.px_pad(5.0).py_pad(2.0).bg(tint); }
    draft_box = draft_box.child(greet_el);

    var body_el = kui_ui::div(ui).rounded(4.0)
        .child(kui_ui::text_el(ui, body).text_size(14.5).text_color(p.ink));
    if st.show_changes && st.applied_settings.detail == 0 {
        body_el = body_el.px_pad(5.0).py_pad(3.0).bg(tint);
    }
    draft_box = draft_box.child(body_el);

    if extra.len > 0 {
        var extra_el = kui_ui::div(ui).rounded(4.0)
            .child(kui_ui::text_el(ui, extra).text_size(14.5).text_color(p.ink));
        if extra_changed { extra_el = extra_el.px_pad(5.0).py_pad(2.0).bg(tint); }
        draft_box = draft_box.child(extra_el);
    }

    // Voice preset chips
    var chips = kui_ui::div(ui).w_full().flex().items_center().gap(8.0).flex_wrap();
    let voices: VoiceTone[3] = [VoiceTone.Friendly, VoiceTone.Confident, VoiceTone.Empathetic];
    for vi in 0..3 {
        let v = voices[vi];
        let v_lbl = if vi == 0 {
            kui::tr(ui, "Friendly", "友好")
        } else if vi == 1 {
            kui::tr(ui, "Confident", "自信")
        } else {
            kui::tr(ui, "Empathetic", "共情")
        };
        let sel = st.settings.voice == v;
        let vid = kui_ui::eid_hash(str("tone-voice-", vi));
        if ui.was_clicked(vid) {
            var next = st.settings;
            if next.voice == v {
                next.voice = VoiceTone.Neutral;
            } else {
                next.voice = v;
                if v == VoiceTone.Friendly { next.formality = 0; next.detail = 1; }
                else if v == VoiceTone.Confident { next.formality = 2; next.detail = 0; }
                else if v == VoiceTone.Empathetic { next.formality = 1; next.detail = 2; }
            }
            trigger_rewrite(st, next, now);
        }
        chips = chips.child(
            kui_ui::div(ui).id_u64(vid).h(34.0).px_pad(12.0).rounded(8.0)
                .bg(if sel { p.bright.opacity(0.12) } else { kui_ui::transparent_black() })
                .border_1().border_color(if sel { p.line.blend(p.bright.opacity(0.45)) } else { p.line })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, v_lbl).text_size(13.0).font_medium().text_color(if sel { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }

    // Formality & Detail sliders
    let sl_w: f32 = min(580.0, max(280.0, ui.viewport_w - 110.0));
    var s_form = kui_slider::new("tone-sl-formality", kui::tr(ui, "Formality", "正式程度"), 0.0, 2.0, 1.0, kui_slider::SlideValue { low: st.settings.formality });
    s_form.width = sl_w;
    let el_form, ch_form = kui_slider::render(s_form, ui, []);
    if ch_form {
        var next = st.settings;
        next.formality = min(2, max(0, round(s_form.value.low) as i64));
        trigger_rewrite(st, next, now);
    }

    var s_det = kui_slider::new("tone-sl-detail", kui::tr(ui, "Detail", "详细程度"), 0.0, 2.0, 1.0, kui_slider::SlideValue { low: st.settings.detail });
    s_det.width = sl_w;
    let el_det, ch_det = kui_slider::render(s_det, ui, []);
    if ch_det {
        var next = st.settings;
        next.detail = min(2, max(0, round(s_det.value.low) as i64));
        trigger_rewrite(st, next, now);
    }

    let controls_sec = kui_ui::div(ui).w_full().pt(14.0).px_pad(inset).pb(12.0)
        .border_t_1().border_color(p.line)
        .flex().flex_col().gap(14.0)
        .child(chips)
        .child(
            kui_ui::div(ui).w_full().flex().flex_col().gap(4.0)
                .child(el_form)
                .child(
                    kui_ui::div(ui).w_full().flex().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Casual", "随和")).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Neutral", "中性")).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Formal", "正式")).text_size(11.5).text_color(p.secondary))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex().flex_col().gap(4.0)
                .child(el_det)
                .child(
                    kui_ui::div(ui).w_full().flex().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Concise", "简洁")).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Balanced", "均衡")).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Detailed", "详尽")).text_size(11.5).text_color(p.secondary))
                )
        );

    // Footer actions: Changes switch, Copy, Stop/Retry, Model · Status
    let chg_id = kui_ui::eid_hash("tone-changes");
    if ui.was_clicked(chg_id) {
        st.show_changes = !st.show_changes;
        st.changes_motion.duration(if st.show_changes { 1.0 } else { 0.0 }, 0.18, ui.reduced_motion);
    }
    let copy_id = kui_ui::eid_hash("tone-copy");
    if ui.was_clicked(copy_id) {
        let full = if extra.len > 0 { str(greet, "\n\n", body, " ", extra) } else { str(greet, "\n\n", body) };
        let ok = kui::clipboard_write(ui, full);
        st.copied_state = if ok { 1 } else { -1 };
    }
    let copy_lbl = if st.copied_state == 1 {
        kui::tr(ui, "Copied", "已复制")
    } else if st.copied_state == -1 {
        kui::tr(ui, "Copy failed — retry", "复制失败，重试")
    } else {
        kui::tr(ui, "Copy", "复制")
    };

    var left_acts = kui_ui::div(ui).flex().items_center().gap(10.0).flex_wrap()
        .child(
            kui_ui::div(ui).id_u64(chg_id).h(32.0).flex().items_center().gap(8.0).cursor_pointer().flex_none()
                .child(
                    kui_ui::div(ui).w(40.0).h(22.0).rounded(11.0).relative()
                        .bg(p.stage.blend(p.bright.opacity(switches)))
                        .border_1().border_color(p.line)
                        .child(
                            kui_ui::div(ui).absolute().left(2.0 + 18.0 * switches).top(2.0)
                                .w(16.0).h(16.0).rounded(8.0)
                                .bg(p.ink.blend(p.inverse.opacity(switches)))
                        )
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Changes", "显示修改")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(copy_id).h(30.0).px_pad(10.0).rounded(8.0)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, copy_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    if st.status == ToneStatus.Waiting || st.status == ToneStatus.Rewriting {
        let stop_id = kui_ui::eid_hash("tone-stop");
        if ui.was_clicked(stop_id) {
            let _ = gate_cancel(st.gate);
            st.status = ToneStatus.Stopped;
        }
        left_acts = left_acts.child(
            kui_ui::div(ui).id_u64(stop_id).h(30.0).px_pad(10.0).rounded(8.0)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        );
    } else if st.status == ToneStatus.Error || st.status == ToneStatus.Stopped {
        let retry_id = kui_ui::eid_hash("tone-retry");
        if ui.was_clicked(retry_id) {
            let _ = gate_begin(st.gate);
            st.rewrite_started_at = now;
            st.status = ToneStatus.Rewriting;
        }
        left_acts = left_acts.child(
            kui_ui::div(ui).id_u64(retry_id).h(30.0).px_pad(10.0).rounded(8.0)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
        );
    }

    let footer = kui_ui::div(ui).w_full().min_h(54.0).py_pad(10.0).px_pad(inset)
        .border_t_1().border_color(p.line)
        .flex().items_center().justify_between().gap(10.0).flex_wrap()
        .child(left_acts)
        .child(
            kui_ui::div(ui).flex().items_center().gap(6.0).flex_none()
                .child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, str(st.model, " · ", status_lbl)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );

    let card = kui_ui::div(ui).id("tone-tuner")
        .w_full().max_w(640.0).rounded(rad).border_1().border_color(p.line).bg(p.panel)
        .flex().flex_col()
        .child(header)
        .child(draft_box)
        .child(controls_sec)
        .child(footer);

    kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(10.0).p(16.0).bg(p.stage).rounded(rad)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Simulated rewrite — text is not sent", "模拟改写，文字不会发送"))
                .text_size(12.0).text_color(p.secondary)
        )
        .child(card)
}

var preview_states: ToneTuner[24] = [ToneTuner {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:tone_tuner:session") {
        g_demo = ToneTuner {};
    }
    render(g_demo, ui)
}
