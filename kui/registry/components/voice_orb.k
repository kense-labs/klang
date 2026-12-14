// VoiceOrb — Luminous breathing acoustic sphere with multi-lobe aurora shader, orbital ribbons, and session controls.
// Source-to-source pure-K port of KUI `components/voice_orb.rs` and `extra_story/audio.rs`.

namespace kui_voice_orb;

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

enum VoiceState {
    Idle,
    Listening,
    Thinking,
    Speaking,
}

struct OrbMotion {
    breath: f32,
    wobble: f32,
    flow: f32,
    gain: f32,
    halo: f32,
    grow: f32,
}

struct OrbPalette {
    core_a: kgpui::Hsla,
    core_b: kgpui::Hsla,
    lobe_a: kgpui::Hsla,
    lobe_b: kgpui::Hsla,
    lobe_c: kgpui::Hsla,
    rim: kgpui::Hsla,
    aura: kgpui::Hsla,
}

struct State {
    id_str: const u8[:],
    state: VoiceState = VoiceState.Idle,
    muted: bool = false,
    level: f32 = 0.0,
}

fn new(id: const u8[:] = "kui-voice-orb") -> State {
    State {
        id_str: id,
        state: VoiceState.Idle,
        muted: false,
        level: 0.0,
    }
}

fn orb_motion(state_idx: i64, muted: bool) -> OrbMotion {
    if muted {
        return OrbMotion { breath: 0.01, wobble: 0.01, flow: 0.25, gain: 0.0, halo: 0.42, grow: -0.02 };
    }
    if state_idx == 1 {
        return OrbMotion { breath: 0.01, wobble: 0.026, flow: 0.95, gain: 0.15, halo: 0.92, grow: 0.03 };
    }
    if state_idx == 2 {
        return OrbMotion { breath: 0.012, wobble: 0.022, flow: 1.35, gain: 0.0, halo: 0.78, grow: -0.08 };
    }
    if state_idx == 3 {
        return OrbMotion { breath: 0.006, wobble: 0.032, flow: 1.15, gain: 0.19, halo: 1.0, grow: 0.02 };
    }
    OrbMotion { breath: 0.028, wobble: 0.014, flow: 0.42, gain: 0.0, halo: 0.68, grow: 0.0 }
}

fn orb_palette(state_idx: i64, muted: bool, dark: bool) -> OrbPalette {
    if muted {
        return OrbPalette {
            core_a: kui_ui::rgb(if dark { 0x26121b } else { 0x3b1827 }),
            core_b: kui_ui::rgb(if dark { 0x160d14 } else { 0x24111b }),
            lobe_a: kui_ui::rgb(0xf43f5e),
            lobe_b: kui_ui::rgb(0xfb7185),
            lobe_c: kui_ui::rgb(0x9f1239),
            rim: kui_ui::rgb(0xfda4af),
            aura: kui_ui::rgb(0xf43f5e),
        };
    }
    if state_idx == 1 {
        return OrbPalette {
            core_a: kui_ui::rgb(if dark { 0x0b1f38 } else { 0x102a4a }),
            core_b: kui_ui::rgb(if dark { 0x1e1342 } else { 0x281b56 }),
            lobe_a: kui_ui::rgb(0x22d3ee),
            lobe_b: kui_ui::rgb(0x6366f1),
            lobe_c: kui_ui::rgb(0xc084fc),
            rim: kui_ui::rgb(0xa5f3fc),
            aura: kui_ui::rgb(0x38bdf8),
        };
    }
    if state_idx == 2 {
        return OrbPalette {
            core_a: kui_ui::rgb(if dark { 0x121536 } else { 0x1b204a }),
            core_b: kui_ui::rgb(if dark { 0x20103a } else { 0x2c174e }),
            lobe_a: kui_ui::rgb(0x60a5fa),
            lobe_b: kui_ui::rgb(0x8b5cf6),
            lobe_c: kui_ui::rgb(0x2dd4bf),
            rim: kui_ui::rgb(0xddd6fe),
            aura: kui_ui::rgb(0x8b5cf6),
        };
    }
    if state_idx == 3 {
        return OrbPalette {
            core_a: kui_ui::rgb(if dark { 0x241332 } else { 0x311b44 }),
            core_b: kui_ui::rgb(if dark { 0x141d38 } else { 0x1d284b }),
            lobe_a: kui_ui::rgb(0xfb7185),
            lobe_b: kui_ui::rgb(0xf59e0b),
            lobe_c: kui_ui::rgb(0x818cf8),
            rim: kui_ui::rgb(0xfde68a),
            aura: kui_ui::rgb(0xf472b6),
        };
    }
    OrbPalette {
        core_a: kui_ui::rgb(if dark { 0x101830 } else { 0x172342 }),
        core_b: kui_ui::rgb(if dark { 0x1a1233 } else { 0x241945 }),
        lobe_a: kui_ui::rgb(0x38bdf8),
        lobe_b: kui_ui::rgb(0x6366f1),
        lobe_c: kui_ui::rgb(0xa855f7),
        rim: kui_ui::rgb(0xbae6fd),
        aura: kui_ui::rgb(0x6366f1),
    }
}

fn sphere_contour_r(theta: f32, r: f32, flow: f32, amp: f32, animate: bool) -> f32 {
    if !animate { return r; }
    let h1 = sin(theta * 3.0 + flow) * amp;
    let h2 = cos(theta * 5.0 - flow * 0.72) * (amp * 0.45);
    let h3 = sin(theta * 2.0 + flow * 0.53) * (amp * 0.35);
    r * (1.0 + h1 + h2 + h3)
}

fn render_orb_canvas(
    ui: kui_ui::Ui&,
    state_idx: i64,
    muted: bool,
    dark: bool,
    phase_t: f32,
    level: f32,
    animate: bool,
) -> kui_ui::El {
    let motion = orb_motion(state_idx, muted);
    let pal = orb_palette(state_idx, muted, dark);
    let eff_level = if muted { 0.0 } else { level };
    let voice = eff_level * motion.gain;
    let scale = if animate {
        1.0 + motion.grow + motion.breath * sin(1.25 * phase_t) + 0.9 * voice
    } else {
        1.0 + motion.grow
    };

    let sz: f32 = 208.0;
    let cx = sz * 0.5;
    let cy = sz * 0.5;
    let r = 136.0 * scale * 0.46;
    let flow = phase_t * motion.flow;
    let amp = motion.wobble + eff_level * 0.045;
    let tau: f32 = 6.2831853;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1. Concentric radial aura halos.
    let dark_k: f32 = if dark { 1.0 } else { 0.72 };
    let aura_gain = motion.halo * dark_k;
    let ring_scales: f32[5] = [1.50, 1.36, 1.24, 1.13, 1.05];
    let ring_alphas: f32[5] = [0.024, 0.038, 0.056, 0.084, 0.118];
    for ri in 0..5 {
        let rr = r * ring_scales[ri];
        let a = ring_alphas[ri] * aura_gain;
        let rc = kui_ui::mix_color(pal.aura, pal.lobe_a, (ri as f32) / 4.0).opacity(a);
        pb.reset();
        pb.add_circle(cx, cy, rr, 36);
        pb.fill_into(dl, rc);
    }

    // 2. Deep luminous jewel sphere base contour.
    let segs: i64 = 72;
    pb.reset();
    for si in 0..segs {
        let theta = tau * (si as f32) / (segs as f32);
        let rr = sphere_contour_r(theta, r, flow, amp, animate);
        let pt = kgpui::Point { x: cx + cos(theta) * rr, y: cy + sin(theta) * rr };
        if si == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
    pb.fill_into(dl, kui_ui::mix_color(pal.core_a, pal.core_b, 0.45));

    // 3. Four organic breathing aurora lobes.
    let lobe_base: f32[4] = [0.74, 0.70, 0.62, 0.46];
    let lobe_mod: f32[4] = [0.16, 0.19, 0.21, 0.14];
    let lobe_ox: f32[4] = [-0.14, 0.15, -0.08, -0.16];
    let lobe_oy: f32[4] = [-0.12, 0.11, 0.16, -0.18];
    let lobe_alpha: f32[4] = [0.46, 0.42, 0.36, 0.26];
    let lobe_spd: f32[4] = [1.0, -0.82, 1.28, 0.64];

    for li in 0..4 {
        let lcol = if li == 0 { pal.lobe_a } else if li == 1 { pal.lobe_b } else if li == 2 { pal.lobe_c } else { pal.rim };
        let k_phase = if animate { flow * lobe_spd[li] + (li as f32) * 1.57 } else { (li as f32) * 1.15 };
        let dx = if animate { lobe_ox[li] + 0.08 * cos(k_phase * 0.7) } else { lobe_ox[li] };
        let dy = if animate { lobe_oy[li] + 0.08 * sin(k_phase * 0.6) } else { lobe_oy[li] };
        let amod = lobe_mod[li] + eff_level * 0.16;

        pb.reset();
        let lpts: i64 = 52;
        for j in 0..lpts {
            let theta = tau * (j as f32) / (lpts as f32);
            let wave = sin(theta * 2.0 + k_phase) * amod + cos(theta * 3.0 - k_phase * 0.85) * (amod * 0.52);
            let lr = r * lobe_base[li] * (1.0 + wave);
            let lx = r * dx + cos(theta) * lr;
            let ly = r * dy + sin(theta) * lr;
            let dist = sqrt(lx * lx + ly * ly);
            let max_r = sphere_contour_r(atan2(ly, lx), r, flow, amp, animate) * 0.95;
            let clamp_k = if dist > max_r && dist > 0.001 { max_r / dist } else { 1.0 };
            let pt = kgpui::Point { x: cx + lx * clamp_k, y: cy + ly * clamp_k };
            if j == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.close();
        pb.fill_into(dl, lcol.opacity(lobe_alpha[li]));
    }

    // 4. Orbital harmonic acoustic ribbons.
    let ribbon_cnt: i64 = if state_idx == 2 { 3 } else { 2 };
    for rb in 0..ribbon_cnt {
        let rb_phase = if animate { flow * (1.3 + (rb as f32) * 0.35) + (rb as f32) * 2.1 } else { 0.6 + (rb as f32) * 1.8 };
        let tilt = 0.32 + (rb as f32) * 0.24;
        let rot_a = if state_idx == 2 { rb_phase * 0.65 } else { -0.28 + (rb as f32) * 0.42 };
        let ca = cos(rot_a);
        let sa = sin(rot_a);

        pb.reset();
        let rpts: i64 = 56;
        for k in 0..(rpts + 1) {
            let a = tau * (k as f32) / (rpts as f32);
            let x_raw = cos(a) * r * 0.84;
            let y_wave = sin(a * 2.0 + rb_phase) * r * (0.18 + eff_level * 0.22) + sin(a) * r * tilt;
            let rx = x_raw * ca - y_wave * sa;
            let ry = x_raw * sa + y_wave * ca;
            let dist = sqrt(rx * rx + ry * ry);
            let max_r = sphere_contour_r(atan2(ry, rx), r, flow, amp, animate) * 0.92;
            let ck = if dist > max_r && dist > 0.001 { max_r / dist } else { 1.0 };
            let pt = kgpui::Point { x: cx + rx * ck, y: cy + ry * ck };
            if k == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        let rib_c = if rb == 0 { pal.rim } else { pal.lobe_a };
        pb.stroke_into(dl, if rb == 0 { 1.75 } else { 1.2 }, rib_c.opacity(0.55));
    }

    // 5. Pearlescent specular sheen & Fresnel rims.
    pb.reset();
    let spts: i64 = 40;
    let cs = cos(-0.55 as f32);
    let ss = sin(-0.55 as f32);
    for shi in 0..spts {
        let a = tau * (shi as f32) / (spts as f32);
        let sx = -r * 0.24 + cos(a) * r * 0.50;
        let sy = -r * 0.26 + sin(a) * r * 0.36;
        let rx = sx * cs - sy * ss;
        let ry = sx * ss + sy * cs;
        let dist = sqrt(rx * rx + ry * ry);
        let max_r = sphere_contour_r(atan2(ry, rx), r, flow, amp, animate) * 0.94;
        let ck = if dist > max_r && dist > 0.001 { max_r / dist } else { 1.0 };
        let pt = kgpui::Point { x: cx + rx * ck, y: cy + ry * ck };
        if shi == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
    pb.fill_into(dl, kui_ui::rgba(0xffffff38));

    pb.reset();
    for rmi in 0..(segs + 1) {
        let theta = tau * ((rmi % segs) as f32) / (segs as f32);
        let rr = sphere_contour_r(theta, r, flow, amp, animate);
        let pt = kgpui::Point { x: cx + cos(theta) * rr, y: cy + sin(theta) * rr };
        if rmi == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.5, kui_ui::rgba(0xffffffa8));

    pb.reset();
    for rmi in 0..(segs + 1) {
        let theta = tau * ((rmi % segs) as f32) / (segs as f32);
        let rr = sphere_contour_r(theta, r, flow, amp, animate) - 1.6;
        let pt = kgpui::Point { x: cx + cos(theta) * rr, y: cy + sin(theta) * rr };
        if rmi == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.0, pal.rim.opacity(0.38));

    kui_ui::canvas_el(ui, sz, sz, dl.vertices)
}

fn format_mmss(secs: i64) -> u8[>..] {
    var out: u8[>..] = [];
    let s = if secs < 0 { 0 } else { secs };
    let m = s / 60;
    let rem = s % 60;
    if rem < 10 {
        format(out, m, ":0", rem);
    } else {
        format(out, m, ":", rem);
    }
    out
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let radius = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let orb_eid = kui_ui::eid_child(sid, "orb");
    let session_eid = kui_ui::eid_child(sid, "session");
    let mute_eid = kui_ui::eid_child(sid, "mute");

    let clicked_orb = ui.was_clicked(orb_eid);
    let clicked_session = ui.was_clicked(session_eid);
    let clicked_mute = ui.was_clicked(mute_eid);

    var state_idx: i64 = 0;
    var muted = false;
    var level: f32 = 0.0;
    var elapsed_secs: i64 = 0;
    var phase_t: f32 = 0.0;
    let animate = !ui.reduced_motion;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.bool_val = false;
            r.float_val = kui_ui::now_secs() as f32;
            r.float_val2 = kui_ui::now_secs() as f32;
        }

        if clicked_orb || clicked_session {
            if r.int_val == 0 {
                r.int_val = 1;
                r.bool_val = false;
                r.float_val2 = kui_ui::now_secs() as f32;
            } else {
                r.int_val = 0;
                r.bool_val = false;
            }
        }
        if clicked_mute && r.int_val != 0 {
            r.bool_val = !r.bool_val;
        }

        state_idx = r.int_val;
        muted = r.bool_val;
        let now_f = kui_ui::now_secs() as f32;
        phase_t = if animate { now_f - r.float_val } else { 0.0 };
        if state_idx != 0 {
            let sess_el = now_f - r.float_val2;
            elapsed_secs = if sess_el > 0.0 { sess_el as i64 } else { 0 };
            level = if muted { 0.0 } else { 0.35 + 0.14 * abs(sin(phase_t * 3.1)) };
        }
    }

    if animate {
        ui.request_animation_frame();
    }

    let active = state_idx != 0;
    st.muted = muted;
    st.level = level;
    if state_idx == 1 { st.state = VoiceState.Listening; }
    else if state_idx == 2 { st.state = VoiceState.Thinking; }
    else if state_idx == 3 { st.state = VoiceState.Speaking; }
    else { st.state = VoiceState.Idle; }

    let status_lbl = if !active {
        kui::tr(ui, "Ready", "准备就绪")
    } else if muted {
        kui::tr(ui, "Muted", "已静音")
    } else if state_idx == 2 {
        kui::tr(ui, "Thinking", "正在思考")
    } else if state_idx == 3 {
        kui::tr(ui, "Speaking", "正在回应")
    } else {
        kui::tr(ui, "Listening", "正在聆听")
    };

    let transcript = if active {
        kui::tr(ui, "Sample voice session", "样例语音会话")
    } else {
        kui::tr(ui, "Tap the orb to start a voice session.", "轻触光球，开始语音对话。")
    };

    let orb_btn = kui_ui::div(ui)
        .id_u64(orb_eid)
        .role(kgpui::Role.Button)
        .aria_label(if active { kui::tr(ui, "End voice chat", "结束语音对话") } else { kui::tr(ui, "Start voice chat", "开始语音对话") })
        .size(208.0)
        .overflow_hidden()
        .flex()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(render_orb_canvas(ui, state_idx, muted, dark, phase_t, level, animate));

    var controls = kui_ui::div(ui);
    if active {
        let mute_lbl = if muted { kui::tr(ui, "Unmute", "取消静音") } else { kui::tr(ui, "Mute", "静音") };
        let end_lbl = kui::tr(ui, "End", "结束");
        let elapsed_buf = format_mmss(elapsed_secs);
        controls = kui_ui::div(ui)
            .h(48.0)
            .px_pad(5.0)
            .gap(6.0)
            .flex()
            .items_center()
            .border_1()
            .border_color(p.line)
            .rounded(radius)
            .bg(p.panel)
            .child(
                kui_ui::div(ui)
                    .id_u64(mute_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(mute_lbl)
                    .h(38.0)
                    .px_pad(14.0)
                    .rounded(radius - 2.0)
                    .bg(if muted { p.ink } else if ui.is_hovered(mute_eid) { p.tray } else { kgpui::transparent_black() })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .text_size(14.0)
                    .font_medium()
                    .text_color(if muted { p.inverse } else { p.ink })
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, mute_lbl)),
            )
            .child(
                kui_ui::div(ui)
                    .min_w(44.0)
                    .px_pad(8.0)
                    .flex()
                    .justify_center()
                    .text_size(14.0)
                    .text_color(p.secondary)
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, elapsed_buf)),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(session_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(end_lbl)
                    .h(38.0)
                    .px_pad(14.0)
                    .rounded(radius - 2.0)
                    .bg(p.danger.opacity(if ui.is_hovered(session_eid) { 0.20 } else { 0.13 }))
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .text_size(14.0)
                    .font_medium()
                    .text_color(p.danger)
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, end_lbl)),
            );
    } else {
        let start_lbl = kui::tr(ui, "Start voice chat", "开始语音对话");
        controls = kui_ui::div(ui)
            .id_u64(session_eid)
            .role(kgpui::Role.Button)
            .aria_label(start_lbl)
            .h(48.0)
            .pl(16.0)
            .pr(20.0)
            .gap(8.0)
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .bg(if ui.is_hovered(session_eid) { p.tray } else { p.panel })
            .flex()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .text_size(14.0)
            .font_medium()
            .text_color(p.ink)
            .whitespace_nowrap()
            .child(kui::glyph_icon(ui, kui::Glyph.Mic, 16.0, p.ink))
            .child(kui_ui::text_el(ui, start_lbl));
    }

    let card_w = kui_ui::clampf(ui.viewport_w - 48.0, 296.0, 522.0);
    let card = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label(status_lbl)
        .w(card_w)
        .p(24.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex()
        .flex_col()
        .items_center()
        .gap(14.0)
        .child(kui_ui::div(ui).h(20.0).text_size(14.0).font_medium().text_color(p.secondary).child(kui_ui::text_el(ui, status_lbl)))
        .child(orb_btn)
        .child(
            kui_ui::div(ui)
                .max_w(440.0)
                .min_h(36.0)
                .flex()
                .items_center()
                .justify_center()
                .text_center()
                .text_size(15.5)
                .text_color(p.ink)
                .child(kui_ui::text_el(ui, transcript)),
        )
        .child(controls);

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
    var st = new("kui-voice-orb-demo");
    render(st, ui)
}
