// A deadline display driven by a monotonic clock, supporting large display reels and compact inline pills.
// Direct pure-K port of upstream KUI `registry/src/components/countdown.rs`
// and `apps/story/src/extra_story/inputs.rs` ("countdown").

namespace kui_countdown;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;

enum CountdownVariant {
    Large,
    Compact,
}

struct Countdown {
    id: u8[..96],
    label: u8[..128],
    complete_label: u8[..128],
    variant: CountdownVariant,
    initial_secs: f64,
}

fn new(id: const u8[:], label: const u8[:], duration_secs: f64) -> Countdown {
    var cid: u8[..96] = [];
    cid.append(id);
    var lbl: u8[..128] = [];
    lbl.append(label);
    var comp: u8[..128] = [];
    comp.append(kui::tr("Live now", "现已发布"));
    return Countdown {
        id: cid,
        label: lbl,
        complete_label: comp,
        variant: CountdownVariant.Large,
        initial_secs: max(0.0, duration_secs),
    };
}

fn with_variant(c: Countdown, v: CountdownVariant) -> Countdown {
    var out = c;
    out.variant = v;
    return out;
}

fn with_complete_label(c: Countdown, label: const u8[:]) -> Countdown {
    var out = c;
    var s: u8[..128] = [];
    s.append(label);
    out.complete_label = s;
    return out;
}

fn reset(c: const Countdown&, ui: kui_ui::Ui&, duration_secs: f64) {
    let eid = kui_ui::eid_hash(c.id);
    {
        let st .= ui.state_of(eid);
        st.initialized = true;
        st.float_val = max(0.0, duration_secs) as f32;
        st.bool_val = false;
        st.clock.restart(false);
        st.primary_slide = kui_ui::slide_snappy(0.0);
    }
}

fn digit_char(d: i64) -> u8[>..] {
    var s: u8[>..] = [];
    var v = d % 10;
    if v < 0 { v = 0; }
    format(s, v);
    return s;
}

fn render_pair_reel(
    ui: kui_ui::Ui&,
    reid: u64,
    value: i64,
    font_size: f32,
    line_h: f32,
    ink: kgpui::Hsla,
) -> kui_ui::El {
    let reduced = kui::disabled_motion();
    var clamped = value;
    if clamped < 0 { clamped = 0; }
    if clamped > 99 { clamped = 99; }

    var prev_val = clamped;
    var travel: f32 = 1.0;
    {
        let st .= ui.state_of(reid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = clamped;
            st.float_val = clamped;
            st.primary_slide = kui_ui::slide_new(1.0);
        } else if st.int_val != clamped {
            st.float_val = st.int_val;
            st.int_val = clamped;
            st.primary_slide.reset(0.0);
            st.primary_slide.duration(1.0, 0.26, reduced);
        }
        prev_val = (st.float_val + 0.5) as i64;
        let tv, act = st.primary_slide.value(reduced);
        travel = kui_ui::clamp01(tv);
        if act { ui.request_animation_frame(); }
    }

    let cell_w = font_size * 0.62;
    let d0_cur = clamped / 10;
    let d1_cur = clamped % 10;
    let d0_prev = prev_val / 10;
    let d1_prev = prev_val % 10;

    var row_el = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .h(line_h)
        .overflow_hidden();

    for i in 0..2 {
        let cur_d = if i == 0 { d0_cur } else { d1_cur };
        let prev_d = if i == 0 { d0_prev } else { d1_prev };
        let cur_s = digit_char(cur_d);
        if travel >= 0.999 || cur_d == prev_d {
            row_el = row_el.child(
                kui_ui::div(ui)
                    .w(cell_w)
                    .h(line_h)
                    .overflow_hidden()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, cur_s)
                            .text_size(font_size)
                            .line_height(line_h)
                            .font_medium()
                            .text_color(ink)
                            .whitespace_nowrap()
                    )
            );
        } else {
            let prev_s = digit_char(prev_d);
            row_el = row_el.child(
                kui_ui::div(ui)
                    .relative()
                    .w(cell_w)
                    .h(line_h)
                    .overflow_hidden()
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .top(-travel * line_h)
                            .h(line_h)
                            .opacity(1.0 - travel)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(
                                kui_ui::text_el(ui, prev_s)
                                    .text_size(font_size)
                                    .line_height(line_h)
                                    .font_medium()
                                    .text_color(ink)
                                    .whitespace_nowrap()
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .top((1.0 - travel) * line_h)
                            .h(line_h)
                            .opacity(travel)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(
                                kui_ui::text_el(ui, cur_s)
                                    .text_size(font_size)
                                    .line_height(line_h)
                                    .font_medium()
                                    .text_color(ink)
                                    .whitespace_nowrap()
                            )
                    )
            );
        }
    }
    return row_el;
}

fn render(c: const Countdown&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let eid = kui_ui::eid_hash(c.id);

    var remaining_secs: f32 = c.initial_secs as f32;
    var finished = false;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = c.initial_secs as f32;
            st.bool_val = false;
            st.clock.restart(false);
            st.primary_slide = kui_ui::slide_snappy(0.0);
        }
        let elapsed = st.clock.age(false);
        remaining_secs = st.float_val - elapsed;
        if remaining_secs <= 0.0 {
            remaining_secs = 0.0;
            if !st.bool_val {
                st.bool_val = true;
                st.primary_slide.duration(1.0, 0.24, reduced);
            }
        } else {
            ui.request_animation_frame();
        }
        finished = st.bool_val;
    }

    let seconds: i64 = if remaining_secs <= 0.0 { 0 } else { ceil(remaining_secs) as i64 };
    let done = finished || seconds == 0;

    let d_val = seconds / 86400;
    let h_val = (seconds / 3600) % 24;
    let m_val = (seconds / 60) % 60;
    let s_val = seconds % 60;

    let is_compact = match c.variant {
        Compact => true,
        Large => false,
    };

    if is_compact {
        let bdr = if done { p.success.opacity(0.35) } else { p.line };
        let bg = if done { p.panel.blend(p.success.opacity(0.09)) } else { p.panel };
        let fg = if done { p.success } else { p.ink };
        var pill = kui_ui::div(ui)
            .id(c.id)
            .min_h(32.0)
            .px_pad(12.0)
            .rounded(r_surf)
            .border_1()
            .border_color(bdr)
            .bg(bg)
            .flex_row()
            .items_center()
            .gap(6.0);
        if done {
            pill = pill
                .child(kui_ui::div(ui).flex_none().size(8.0).rounded_full().bg(p.success))
                .child(
                    kui_ui::text_el(ui, c.complete_label)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(fg)
                        .whitespace_nowrap()
                );
        } else {
            var row_el = kui_ui::div(ui).flex_row().items_center().gap(6.0);
            let reel_base = kui_ui::eid_child(eid, "cd");
            if d_val > 0 {
                row_el = row_el.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(1.0)
                        .child(render_pair_reel(ui, kui_ui::eid_index(reel_base, 0), d_val, 14.0, 18.2, fg))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "d", "天")).text_size(14.0).text_color(p.faint))
                );
            }
            row_el = row_el
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(1.0)
                        .child(render_pair_reel(ui, kui_ui::eid_index(reel_base, 1), h_val, 14.0, 18.2, fg))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "h", "时")).text_size(14.0).text_color(p.faint))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(1.0)
                        .child(render_pair_reel(ui, kui_ui::eid_index(reel_base, 2), m_val, 14.0, 18.2, fg))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "m", "分")).text_size(14.0).text_color(p.faint))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(1.0)
                        .child(render_pair_reel(ui, kui_ui::eid_index(reel_base, 3), s_val, 14.0, 18.2, fg))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "s", "秒")).text_size(14.0).text_color(p.faint))
                );
            pill = pill.child(row_el);
        }
        return pill, done;
    }

    var root = kui_ui::div(ui)
        .id(c.id)
        .flex_row()
        .items_start()
        .justify_center();

    if done {
        root = root
            .gap(14.0)
            .items_center()
            .child(kui_ui::div(ui).flex_none().size(11.0).rounded_full().bg(p.success))
            .child(
                kui_ui::text_el(ui, c.complete_label)
                    .text_size(36.0)
                    .font_medium()
                    .text_color(p.ink)
            );
    } else {
        let vals: i64[4] = [d_val, h_val, m_val, s_val];
        let units_en: const u8[:][4] = ["Days", "Hours", "Minutes", "Seconds"];
        let units_zh: const u8[:][4] = ["天", "时", "分", "秒"];
        let reel_base = kui_ui::eid_child(eid, "reel");

        for i in 0..4 {
            if i > 0 {
                root = root.child(
                    kui_ui::div(ui)
                        .px_pad(4.8)
                        .h(48.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(
                            kui_ui::text_el(ui, ":")
                                .text_size(40.0)
                                .line_height(48.0)
                                .text_color(p.faint.opacity(0.6))
                                .whitespace_nowrap()
                        )
                );
            }
            root = root.child(
                kui_ui::div(ui)
                    .flex_col()
                    .items_center()
                    .gap(6.0)
                    .child(render_pair_reel(ui, kui_ui::eid_index(reel_base, i), vals[i], 40.0, 48.0, p.ink))
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, units_en[i], units_zh[i]))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.faint)
                            .whitespace_nowrap()
                    )
            );
        }
    }

    return root, done;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();

    let cd_id = "countdown";
    let prev5_id = "countdown-preview-5s";
    let reset_id = "countdown-reset";
    let prev5_eid = kui_ui::eid_hash(prev5_id);
    let reset_eid = kui_ui::eid_hash(reset_id);

    let cd = with_complete_label(
        new(cd_id, kui::tr(ui, "KUI 2.0 keynote", "KUI 2.0 主题演讲"), 95.0),
        kui::tr(ui, "Stream is live", "直播已开始"),
    );

    if ui.was_clicked(prev5_eid) {
        reset(cd, ui, 5.0);
    }
    if ui.was_clicked(reset_eid) {
        reset(cd, ui, 95.0);
    }

    let cd_el, _ = render(cd, ui);

    let sched_times: const u8[:][3] = ["10:00 AM", "10:35 AM", "11:00 AM"];
    let sched_en: const u8[:][3] = [
        "Keynote",
        "Design systems deep dive",
        "Live Q&A with the team",
    ];
    let sched_zh: const u8[:][3] = [
        "主题演讲",
        "设计系统深度解析",
        "团队实时问答",
    ];
    let sched_durs: const u8[:][3] = ["35 min", "25 min", "20 min"];

    var sched_box = kui_ui::div(ui)
        .w_full()
        .border_t_1()
        .border_color(p.line)
        .pt(14.0)
        .flex_col()
        .gap(8.0);
    for i in 0..3 {
        sched_box = sched_box.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, sched_times[i])
                        .flex_none()
                        .w(72.0)
                        .text_size(12.5)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, sched_en[i], sched_zh[i]))
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, sched_durs[i])
                        .flex_none()
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        );
    }

    let btn_prev5 = kui_ui::div(ui)
        .id(prev5_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(prev5_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Preview final 5s", "预览最后 5 秒"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let btn_reset = kui_ui::div(ui)
        .id(reset_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(reset_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reset timer", "重置倒计时"))
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(480.0)
        .p(24.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .items_center()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_none().size(8.0).rounded_full().bg(p.success))
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Tue, Dec 1 · 10:00 AM PT · Streamed online",
                            "12 月 1 日周二 · 10:00 PT · 线上直播",
                        ),
                    )
                    .text_size(12.5)
                    .text_color(p.secondary)
                )
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "KUI 2.0 keynote", "KUI 2.0 主题演讲"))
                .text_size(20.0)
                .font_semibold()
                .text_color(p.ink)
        )
        .child(cd_el)
        .child(sched_box)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_center()
                .gap(8.0)
                .child(btn_prev5)
                .child(btn_reset)
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(card);
}
