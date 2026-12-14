// Placeholder geometry stays stable while the host swaps in its content.
// Direct pure-K port of upstream KUI `registry/src/components/skeleton.rs`
// and `apps/story/src/family_story/insights.rs` ("skeleton").

namespace kui_skeleton;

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

fn smooth_in_out(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    return t * t * (3.0 - 2.0 * t);
}

struct Skeleton {
    id: u8[..96],
    label: u8[..160],
    widths: f32[..16],
    avatar: bool,
}

fn new(id: const u8[:], label: const u8[:], widths: const f32[:]) -> Skeleton {
    var sid: u8[..96] = [];
    sid.append(id);
    var slbl: u8[..160] = [];
    slbl.append(label);
    var ws: f32[..16] = [];
    for w_in in widths {
        if ws.len < 16 {
            ws.push(kui_ui::clamp01(w_in));
        }
    }
    return Skeleton {
        id: sid,
        label: slbl,
        widths: ws,
        avatar: false,
    };
}

fn with_avatar(s: Skeleton) -> Skeleton {
    var out = s;
    out.avatar = true;
    return out;
}

fn restart(s: const Skeleton&, ui: kui_ui::Ui&) {
    let eid = kui_ui::eid_hash(s.id);
    {
        let st .= ui.state_of(eid);
        st.initialized = true;
        st.clock.restart(false);
    }
}

fn pulse_tint(p: kui::Paint, age: f32, index: i64, reduced: bool) -> kgpui::Hsla {
    let t = max(0.0, age - index * 0.09);
    let amount: f32 = if reduced || t >= 19.8 {
        1.0
    } else {
        let cyc_raw = t / 1.8;
        let cyc = (cyc_raw - floor(cyc_raw)) * 2.0;
        let wave = if cyc < 1.0 { cyc } else { 2.0 - cyc };
        1.0 - 0.48 * smooth_in_out(wave)
    };
    return p.line.opacity(amount);
}

fn render(s: const Skeleton&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let eid = kui_ui::eid_hash(s.id);

    var age: f32 = 0.0;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.clock.restart(false);
        }
        age = st.clock.age(false);
    }
    let max_age: f32 = 19.8 + s.widths.len * 0.09;
    if !reduced && age < max_age {
        ui.request_animation_frame();
    }

    var lines_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(8.0);
    for i in 0..s.widths.len {
        lines_col = lines_col.child(
            kui_ui::div(ui)
                .h(10.0)
                .w_pct(s.widths[i])
                .rounded(r_surf)
                .bg(pulse_tint(p, age, i + 1, reduced))
        );
    }

    var root = kui_ui::div(ui)
        .id(s.id)
        .w_full()
        .max_w(338.0)
        .flex_row()
        .items_center()
        .gap(12.0);
    if s.avatar {
        root = root.child(
            kui_ui::div(ui)
                .flex_none()
                .size(40.0)
                .rounded_full()
                .bg(pulse_tint(p, age, 0, reduced))
        );
    }
    root = root.child(lines_col);
    return root;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let state_eid = kui_ui::eid_hash("skeleton-demo-state");
    let reload_id = "skeleton-demo-reload";
    let reload_eid = kui_ui::eid_hash(reload_id);

    var widths: f32[>..] = [0.48, 1.0, 0.72];
    let skel = with_avatar(new(
        "skeleton-status",
        kui::tr(ui, "Loading project summary", "正在载入项目摘要"),
        widths,
    ));

    let clicked_reload = ui.was_clicked(reload_eid);

    var is_skeleton = true;
    var loaded_val: f32 = 0.0;
    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
            st.primary_slide = kui_ui::slide_new(0.0);
            st.clock.restart(false);
        }
        if clicked_reload {
            st.bool_val = true;
            st.primary_slide.duration(0.0, 0.16, reduced);
            st.clock.restart(false);
        }
        let elapsed = st.clock.age(false);
        if st.bool_val {
            if elapsed >= 1.65 {
                st.bool_val = false;
                st.primary_slide.duration(1.0, 0.24, reduced);
            } else if !reduced {
                ui.request_animation_frame();
            }
        }
        is_skeleton = st.bool_val;
        let lv, lv_act = st.primary_slide.value(reduced);
        loaded_val = kui_ui::clamp01(lv);
        if lv_act { ui.request_animation_frame(); }
    }

    if clicked_reload {
        restart(skel, ui);
    }

    let skel_el = render(skel, ui);

    var stage = kui_ui::div(ui)
        .relative()
        .w_full()
        .max_w(338.0)
        .h(64.0);

    if loaded_val < 0.999 {
        stage = stage.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w_full()
                .opacity(1.0 - loaded_val)
                .child(skel_el)
        );
    }
    if loaded_val > 0.001 {
        stage = stage.child(
            kui_ui::div(ui)
                .relative()
                .top(4.0 * (1.0 - loaded_val))
                .flex_col()
                .gap(4.0)
                .opacity(loaded_val)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Quarterly launch", "季度发布"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Emma shared the final interaction pass. Three files are ready for review.",
                            "Emma 已分享最终交互稿。三个文件可以评审。",
                        ),
                    )
                    .text_size(13.0)
                    .text_color(p.secondary)
                )
        );
    }

    let status_text = if is_skeleton {
        kui::tr(ui, "Loading project summary", "正在载入项目摘要")
    } else {
        kui::tr(ui, "Project summary loaded", "项目摘要已载入")
    };

    let btn_bg = if ui.is_hovered(reload_eid) { p.hover } else { p.panel };
    let reload_btn = kui_ui::div(ui)
        .id(reload_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(btn_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reload", "重新载入"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let toolbar = kui_ui::div(ui)
        .w_full()
        .max_w(338.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, status_text)
                .text_size(13.0)
                .text_color(p.secondary)
        )
        .child(reload_btn);

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(380.0)
                .p(20.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .flex_col()
                .gap(8.0)
                .child(stage)
                .child(toolbar)
        );
}
