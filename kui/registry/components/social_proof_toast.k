// SocialProofToast — Pausable, hover-expandable notification stack with gradient avatars, verified org badges, and dismiss controls.
// Source-to-source pure-K port of KUI `registry/src/components/social_proof_toast.rs` & `extra_story/social_proof_toast.rs`.

namespace kui_social_proof_toast;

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
import primitives.glyph;

enum SocialProofVerification {
    None,
    Verified,
}

enum SocialProofPosition {
    Inline,
    BottomLeft,
    BottomRight,
    TopLeft,
    TopRight,
}

struct SocialProofEvent {
    id: u8[..24] = [],
    name_en: u8[..24] = [],
    name_zh: u8[..24] = [],
    action_en: u8[..48] = [],
    action_zh: u8[..48] = [],
    meta_en: u8[..32] = [],
    meta_zh: u8[..32] = [],
    minutes_ago: i64 = 2,
    verified: SocialProofVerification = SocialProofVerification.None,
    has_accent: bool = false,
    accent_a: u32 = 0,
    accent_b: u32 = 0,
}

struct ToastSlot {
    serial: u64 = 0,
    event_idx: i64 = 0,
    depth: kui_ui::Slide = kui_ui::Slide {},
    travel: kui_ui::Slide = kui_ui::Slide {},
}

struct SocialProofOptions {
    max_visible: i64 = 3,
    prefill: i64 = 2,
    position: SocialProofPosition = SocialProofPosition.Inline,
    expand_on_hover: bool = true,
    looping: bool = false,
    limit: i64 = 8,
    paused: bool = false,
}

struct SocialProofToast {
    initialized: bool = false,
    options: SocialProofOptions = SocialProofOptions {},
    events: SocialProofEvent[..10] = [],
    slots: ToastSlot[..4] = [],
    cursor: i64 = 0,
    serial: u64 = 0,
    shown: i64 = 0,
    last_advance_at: f64 = 0.0,
    hovered: bool = false,
    expanded: kui_ui::Slide = kui_ui::Slide {},
    expanded_pinned: bool = false,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 48) { dst.push(s[i]); } }

fn make_ev(
    id: const u8[:], n_en: const u8[:], n_zh: const u8[:],
    a_en: const u8[:], a_zh: const u8[:],
    m_en: const u8[:], m_zh: const u8[:],
    mins: i64, ver: bool, has_acc: bool, ca: u32, cb: u32,
) -> SocialProofEvent {
    var e = SocialProofEvent {
        minutes_ago: mins,
        verified: if ver { SocialProofVerification.Verified } else { SocialProofVerification.None },
        has_accent: has_acc,
        accent_a: ca,
        accent_b: cb,
    };
    set_u8_24(e.id, id);
    set_u8_24(e.name_en, n_en); set_u8_24(e.name_zh, n_zh);
    set_u8_48(e.action_en, a_en); set_u8_48(e.action_zh, a_zh);
    set_u8_32(e.meta_en, m_en); set_u8_32(e.meta_zh, m_zh);
    e
}

fn retarget_slots(st: SocialProofToast&, reduced: bool) {
    for i in 0..st.slots.len {
        st.slots[i].depth.duration(i, 0.24, reduced);
    }
}

fn reset_demo(st: SocialProofToast&, now: f64) {
    st.initialized = true;
    st.options = SocialProofOptions { max_visible: 3, prefill: 2, expand_on_hover: true, looping: false, limit: 8, paused: false };
    st.events.resize(0);
    st.events.push(make_ev("alba", "Alba", "阿尔芭", "started a Pro trial", "开始试用专业版", "Lisbon", "里斯本", 2, false, true, 0x67e8b2, 0xf86b9e));
    st.events.push(make_ev("northbank", "Northbank", "北岸", "upgraded to Business", "升级到商业版", "48 seats", "48 个席位", 4, true, false, 0, 0));
    st.events.push(make_ev("ari", "Ari", "阿里", "joined the waitlist", "加入等候名单", "Toronto", "多伦多", 8, false, true, 0x70d6e6, 0xa987f4));
    st.events.push(make_ev("avery", "Avery", "艾弗里", "booked a product demo", "预约产品演示", "Melbourne", "墨尔本", 14, false, true, 0xaaf16a, 0x8769db));
    st.events.push(make_ev("riley", "Riley", "莱利", "started a Pro trial", "开始试用专业版", "Dublin", "都柏林", 21, false, true, 0xf39078, 0x79e6a4));
    st.events.push(make_ev("fieldwork", "Fieldwork", "原野", "upgraded to Business", "升级到商业版", "32 seats", "32 个席位", 26, true, false, 0, 0));
    st.events.push(make_ev("morgan", "Morgan", "摩根", "invited 6 teammates", "邀请了 6 位队友", "Buenos Aires", "布宜诺斯艾利斯", 30, false, true, 0xea74a3, 0x8adc76));
    st.events.push(make_ev("parcel", "Parcel", "邮包", "renewed Enterprise", "续订企业版", "Annual plan", "年度计划", 34, true, false, 0, 0));

    st.slots.resize(0);
    // Prefill 2 newest-first (index 1 at depth 0, index 0 at depth 1)
    var s0 = ToastSlot { serial: 2, event_idx: 1 };
    s0.depth.reset(0.0); s0.travel.reset(0.0);
    var s1 = ToastSlot { serial: 1, event_idx: 0 };
    s1.depth.reset(1.0); s1.travel.reset(0.0);
    st.slots.push(s0);
    st.slots.push(s1);
    st.cursor = 2;
    st.serial = 2;
    st.shown = 2;
    st.last_advance_at = now;
    st.hovered = false;
    st.expanded_pinned = false;
    st.expanded.reset(0.0);
}

fn advance_next(st: SocialProofToast&, now: f64, reduced: bool) {
    if st.events.len == 0 || st.shown >= st.options.limit { return; }
    if st.cursor >= st.events.len {
        if !st.options.looping { return; }
        st.cursor = 0;
    }
    let idx = st.cursor;
    st.cursor += 1;
    st.shown += 1;
    st.serial += 1;
    var fresh = ToastSlot { serial: st.serial, event_idx: idx };
    fresh.depth.reset(0.0);
    if !reduced {
        fresh.travel.reset(16.0);
        fresh.travel.duration(0.0, 0.24, false);
    }
    // Insert at front, cap at max_visible
    var next_slots: ToastSlot[..4] = [];
    next_slots.push(fresh);
    for i in 0..min(st.slots.len, st.options.max_visible - 1) {
        next_slots.push(st.slots[i]);
    }
    st.slots.resize(0);
    for i in 0..next_slots.len { st.slots.push(next_slots[i]); }
    retarget_slots(st, reduced);
    st.last_advance_at = now;
}

fn dismiss_slot(st: SocialProofToast&, serial: u64, reduced: bool) {
    var out: ToastSlot[..4] = [];
    for i in 0..st.slots.len {
        if st.slots[i].serial != serial { out.push(st.slots[i]); }
    }
    st.slots.resize(0);
    for i in 0..out.len { st.slots.push(out[i]); }
    retarget_slots(st, reduced);
}

fn render(st: SocialProofToast&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    let reduced = kui::disabled_motion();
    if !st.initialized { reset_demo(st, now); }

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = ui.dark_mode;

    let stack_id = kui_ui::eid_hash("proof-stack");
    let over_stack = ui.is_hovered(stack_id);
    if over_stack != st.hovered {
        st.hovered = over_stack;
        st.expanded.duration(if st.hovered || st.expanded_pinned { 1.0 } else { 0.0 }, 0.24, reduced);
    }

    // Auto-cycle every 4 seconds when not paused and not hovered
    if !st.options.paused && !st.hovered && st.shown < st.options.limit {
        if now - st.last_advance_at >= 4.0 {
            advance_next(st, now, reduced);
        } else if !reduced {
            ui.request_animation_frame();
        }
    }

    let fan_val, _, fan_act = st.expanded.sample(now);
    if fan_act { ui.request_animation_frame(); }
    let fan = kui_ui::clamp01(fan_val);

    let card_h: f32 = 64.0;
    let peek: f32 = 10.0;
    let gap_y: f32 = 8.0;
    let vis_n = min(st.slots.len, st.options.max_visible);
    let base_span = card_h + peek * max(0, st.options.max_visible - 1);
    let open_span = card_h + (card_h + gap_y) * max(0, vis_n - 1);
    let span = base_span + (max(base_span, open_span) - base_span) * fan;
    let deck_w: f32 = min(360.0, max(280.0, ui.viewport_w - 64.0));

    var stack = kui_ui::div(ui).id_u64(stack_id).w(deck_w).h(span).relative();

    // Render rear-to-front so index 0 sits cleanly on top
    var idx = vis_n - 1;
    while idx >= 0 {
        let slot = st.slots[idx];
        let d_val, _, d_act = slot.depth.sample(now);
        let t_val, _, t_act = slot.travel.sample(now);
        if d_act || t_act { ui.request_animation_frame(); }

        let closed = 1.0 - fan;
        let recess = max(0.0, d_val) * closed;
        let sc = max(0.35, 1.0 - 0.05 * recess);
        let offset = d_val * (peek * closed + (card_h + gap_y) * fan);
        let top_y = span - card_h - offset + t_val;
        let inset_px = deck_w * (1.0 - sc) * 0.5;
        let w_px = deck_w - inset_px * 2.0;
        let h_px = card_h * sc;
        let show_content = idx == 0 || fan > 0.35;

        let ev = st.events[slot.event_idx];
        let lift: f32 = if dark { 0.02 + 0.045 * min(2.2, recess) } else { 0.0 };
        let bg_col = p.panel.blend(p.ink.opacity(lift));
        let bdr_col = if dark { kui_ui::hsla(0.0, 0.0, 1.0, if recess > 0.05 { 0.10 } else { 0.12 }) } else { p.line };

        let dis_id = kui_ui::eid_hash(str("proof-dismiss-", slot.serial));
        if show_content && ui.was_clicked(dis_id) {
            dismiss_slot(st, slot.serial, reduced);
            break;
        }

        var card = kui_ui::div(ui).absolute().left(inset_px).top(top_y).w(w_px).h(h_px)
            .pl(13.0 * sc).pr(12.0 * sc)
            .rounded(rad * sc).bg(bg_col).border_1().border_color(bdr_col).shadow_md()
            .flex().items_center().justify_between().gap(10.0);

        if show_content {
            let name_txt = kui::tr(ui, ev.name_en, ev.name_zh);
            let act_txt = kui::tr(ui, ev.action_en, ev.action_zh);
            let meta_txt = kui::tr(ui, ev.meta_en, ev.meta_zh);
            let time_txt = if ui.chinese { str(ev.minutes_ago, " 分钟前") } else { str(ev.minutes_ago, " min ago") };

            var av = kui_ui::div(ui).w(36.0 * sc).h(36.0 * sc).rounded(18.0 * sc)
                .flex().items_center().justify_center().flex_none();
            if ev.has_accent {
                av = av.bg_gradient(kui_ui::rgb(ev.accent_a), kui_ui::rgb(ev.accent_b), 2.37);
            } else {
                let init_s: const u8[:] = if ev.name_en.len > 0 { ev.name_en[0..1] } else { "N" };
                av = av.bg(p.stage).border_1().border_color(p.line)
                    .child(kui_ui::text_el(ui, init_s).text_size(13.0 * sc).font_semibold().text_color(p.ink).whitespace_nowrap());
            }

            var meta_row = kui_ui::div(ui).flex().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, str(meta_txt, " · ", time_txt)).text_size(11.5 * sc).text_color(p.faint).whitespace_nowrap());
            if ev.verified == SocialProofVerification.Verified {
                meta_row = meta_row
                    .child(kui_ui::text_el(ui, "·").text_size(11.5 * sc).text_color(p.faint).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui).flex().items_center().gap(3.0).flex_none()
                            .child(
                                kui_ui::div(ui).w(12.0 * sc).h(12.0 * sc).rounded(6.0 * sc)
                                    .border_1().border_color(p.secondary)
                                    .flex().items_center().justify_center().flex_none()
                                    .child(kui::glyph_icon(ui, kui::Glyph.Check, 7.5 * sc, p.secondary))
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Verified", "已验证")).text_size(11.5 * sc).text_color(p.secondary).whitespace_nowrap())
                    );
            }

            card = card
                .child(av)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                        .child(
                            kui_ui::div(ui).flex().items_center().gap(4.0).overflow_hidden()
                                .child(kui_ui::text_el(ui, name_txt).text_size(13.5 * sc).font_medium().text_color(p.ink).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, act_txt).text_size(13.5 * sc).text_color(p.secondary).whitespace_nowrap())
                        )
                        .child(meta_row)
                )
                .child(
                    kui_ui::div(ui).id_u64(dis_id).w(24.0).h(24.0).rounded(12.0)
                        .flex().items_center().justify_center().cursor_pointer().flex_none()
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 12.0, p.secondary))
                );
        }

        stack = stack.child(card);
        idx -= 1;
    }

    // Subtle interactive controls below the deck (Fan / Next / Replay)
    let fan_id = kui_ui::eid_hash("proof-fan");
    let next_id = kui_ui::eid_hash("proof-next");
    let rep_id = kui_ui::eid_hash("proof-replay");
    if ui.was_clicked(fan_id) {
        st.expanded_pinned = !st.expanded_pinned;
        st.expanded.duration(if st.expanded_pinned || st.hovered { 1.0 } else { 0.0 }, 0.24, reduced);
    }
    if ui.was_clicked(next_id) { advance_next(st, now, reduced); }
    if ui.was_clicked(rep_id) { reset_demo(st, now); }

    let controls = kui_ui::div(ui).flex().items_center().gap(6.0).flex_wrap()
        .child(
            kui_ui::div(ui).id_u64(fan_id).h(28.0).px_pad(10.0).rounded(rad)
                .bg(if st.expanded_pinned { p.bright } else { p.panel }).border_1().border_color(if st.expanded_pinned { p.bright } else { p.line })
                .flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, if st.expanded_pinned { kui::tr(ui, "Collapse stack", "收起堆叠") } else { kui::tr(ui, "Expand stack", "展开堆叠") }).text_size(12.0).text_color(if st.expanded_pinned { p.inverse } else { p.secondary }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(next_id).h(28.0).px_pad(10.0).rounded(rad)
                .bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Next event", "下一条")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(rep_id).h(28.0).px_pad(10.0).rounded(rad)
                .bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重播")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );

    kui_ui::div(ui).w_full().min_h(260.0).flex().flex_col().items_center().justify_end().gap(16.0)
        .p(20.0).bg(p.stage).rounded(rad)
        .child(stack)
        .child(controls)
}

var preview_states: SocialProofToast[24] = [SocialProofToast {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:social_proof_toast:session") {
        g_demo = SocialProofToast {};
    }
    render(g_demo, ui)
}
