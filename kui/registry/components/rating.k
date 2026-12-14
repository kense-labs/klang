// Rating — A roving radio rating with half steps, layered vector star motion, and follow-up flow.
// Source-to-source pure-K port of KUI registry/src/components/rating.rs & extra_story/selection_demos.rs.

namespace kui_rating;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import foundation.init;
import primitives.sizing;
import primitives.control;
import primitives.family;

struct RatingChanged {
    value: f32,
}

struct Rating {
    id_str: const u8[:],
    label_str: const u8[:],
    description_str: const u8[:] = "",
    max_stars: i64 = 5,
    val: f32 = 0.0,
    half: bool = false,
    allow_clear: bool = true,
    show_value: bool = true,
    read_only: bool = false,
    is_disabled: bool = false,
    sz: kui::Size = kui::Size.Md,
}

fn new(id: const u8[:], label: const u8[:], max_stars: i64 = 5, value: f32 = 0.0) -> Rating {
    Rating {
        id_str: id,
        label_str: label,
        description_str: "",
        max_stars: max(1, max_stars),
        val: kui_ui::clampf(value, 0.0, max(1, max_stars)),
        half: false,
        allow_clear: true,
        show_value: true,
        read_only: false,
        is_disabled: false,
        sz: kui::Size.Md,
    }
}

fn with_half(rt: Rating, half: bool) -> Rating { Rating { half: half, ..rt } }
fn with_size(rt: Rating, sz: kui::Size) -> Rating { Rating { sz: sz, ..rt } }
fn with_description(rt: Rating, d: const u8[:]) -> Rating { Rating { description_str: d, ..rt } }
fn with_read_only(rt: Rating, ro: bool) -> Rating { Rating { read_only: ro, ..rt } }

// Draw an authentic 5-point star with layered base/outline and spring-filled warning overlay.
fn star_canvas(
    ui: kui_ui::Ui&,
    side: f32,
    scale: f32,
    fill_frac: f32,
    base_fill: kgpui::Hsla,
    base_stroke: kgpui::Hsla,
    warn: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.52;
    let r_out = side * 0.43 * scale;
    let r_in = r_out * 0.44;
    let sw = max(1.25, side * 0.068);

    // 10-vertex classic 5-point star starting from top (-PI/2)
    pb.reset();
    for k in 0..10 {
        let rad = if (k % 2) == 0 { r_out } else { r_in };
        let ang: f32 = -(PI * 0.5) + k * (PI / 5.0);
        let px_s = cx + rad * cos(ang);
        let py_s = cy + rad * sin(ang);
        if k == 0 { pb.move_to(kgpui::Point { x: px_s, y: py_s }); }
        else { pb.line_to(kgpui::Point { x: px_s, y: py_s }); }
    }
    pb.close();

    if base_fill.a > 0.005 {
        pb.fill_into(dl, base_fill);
    }
    pb.stroke_into(dl, sw, base_stroke, true);

    let f = kui_ui::clamp01(fill_frac);
    if f > 0.02 {
        if f >= 0.95 {
            pb.fill_into(dl, warn.opacity(f));
            pb.stroke_into(dl, sw, warn.opacity(f), true);
        } else {
            // Left half-star fill clipped at cx
            var hpb = kui_ui::PathBuilder { .. };
            // Vertices on the left half: top (0), bottom (5), left points (6,7,8,9)
            let p0 = kgpui::Point { x: cx, y: cy - r_out };
            let p5 = kgpui::Point { x: cx, y: cy + r_in };
            hpb.move_to(p0);
            for k in [9, 8, 7, 6] {
                let rad = if (k % 2) == 0 { r_out } else { r_in };
                let ang: f32 = -(PI * 0.5) + k * (PI / 5.0);
                hpb.line_to(kgpui::Point { x: cx + rad * cos(ang), y: cy + rad * sin(ang) });
            }
            hpb.line_to(p5);
            hpb.close();
            hpb.fill_into(dl, warn);
            hpb.stroke_into(dl, sw, warn, true);
        }
    }

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn word_for(ui: const kui_ui::Ui&, val: f32, max_stars: i64) -> const u8[:] {
    if val <= 0.0 { return kui::tr(ui, "Not rated", "未评分"); }
    if max_stars == 5 {
        if val <= 1.0 { return kui::tr(ui, "Poor", "很差"); }
        if val <= 2.0 { return kui::tr(ui, "Fair", "欠佳"); }
        if val <= 3.0 { return kui::tr(ui, "Good", "一般"); }
        if val <= 4.0 { return kui::tr(ui, "Great", "很好"); }
        return kui::tr(ui, "Excellent", "非常棒");
    }
    kui::tr(ui, "Rated", "已评分")
}

fn render(rt: Rating&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let colors = kui::theme_global().tokens.colors;
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(rt.id_str);
    let interactive = !rt.is_disabled && !rt.read_only;
    var changed = false;

    let cell_px: f32 = match rt.sz { Sm => 28.0, Md => 36.0, Lg => 44.0 };
    let glyph_px: f32 = match rt.sz { Sm => 18.0, Md => 24.0, Lg => 30.0 };

    var preview: f32 = -1.0;
    for i in 0..rt.max_stars {
        let sid = kui_ui::eid_index(base, i);
        let own = (i + 1) as f32;
        if interactive {
            if ui.is_hovered(sid) { preview = own; }
            if ui.was_clicked(sid) {
                if rt.allow_clear && abs(rt.val - own) < 0.05 {
                    rt.val = 0.0;
                } else {
                    rt.val = own;
                }
                changed = true;
            }
        }
    }
    if interactive && rt.allow_clear && ui.key_pressed_named("Backspace") && rt.val > 0.0 {
        rt.val = 0.0;
        changed = true;
    }

    let target = if preview > 0.0 { preview } else { rt.val };
    let rated = target > 0.0;

    var stars = kui_ui::div(ui)
        .id_u64(base)
        .role(if rt.read_only { kgpui::Role.Image } else { kgpui::Role.RadioGroup })
        .aria_label(rt.label_str)
        .flex_none().flex_row().items_center().gap(2.0);

    for i in 0..rt.max_stars {
        let sid = kui_ui::eid_index(base, i);
        let own = (i + 1) as f32;
        let fill_goal = kui_ui::clamp01(target - i);
        let pressed = interactive && ui.is_pressed(sid);
        let lift_goal: f32 = if pressed && !rm {
            0.86
        } else if rated && fill_goal == 0.0 {
            0.90
        } else {
            1.0
        };

        var fill_v: f32 = fill_goal;
        var lift_v: f32 = lift_goal;
        {
            let st .= ui.state_of(sid);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide.reset(fill_goal);
                st.secondary_slide.reset(lift_goal);
            }
            st.primary_slide.duration(fill_goal, 0.24, rm);
            st.secondary_slide.duration(lift_goal, 0.24, rm);
            let fv, fa = st.primary_slide.value(rm);
            let lv, la = st.secondary_slide.value(rm);
            fill_v = kui_ui::clamp01(fv);
            lift_v = kui_ui::clampf(lv, 0.7, 1.2);
            if fa || la { ui.request_animation_frame(); }
        }

        let base_fill = if rated { colors.border } else { kgpui::transparent_black() };
        let base_stroke = if rated { colors.border } else { colors.border_strong };

        var cell = kui_ui::div(ui)
            .id_u64(sid)
            .role(kgpui::Role.RadioButton)
            .aria_label(str(rt.label_str, ": ", i + 1))
            .checked(abs(rt.val - own) < 0.05)
            .tab_index(if interactive { 0 } else { -1 })
            .flex_none().size(cell_px).rounded(r)
            .flex_row().items_center().justify_center()
            .focus_ring(colors.focus_outline)
            .child(star_canvas(ui, glyph_px, lift_v, fill_v, base_fill, base_stroke, colors.warning));
        if interactive { cell = cell.cursor_pointer(); }
        stars = stars.child(cell);
    }

    var row = kui_ui::div(ui)
        .flex_row().flex_wrap().items_center().gap(8.0)
        .child(stars);
    if rt.is_disabled { row = row.opacity(0.5); }
    if rt.show_value {
        let word = word_for(ui, target, rt.max_stars);
        row = row.child(
            kui_ui::text_el(ui, word)
                .text_size(14.0)
                .text_color(if target <= 0.0 { colors.text_muted } else { colors.text_secondary })
                .whitespace_nowrap()
        );
    }

    var root = kui_ui::div(ui).flex_col().gap(6.0);
    if rt.label_str.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, rt.label_str).text_size(14.0).font_medium().text_color(colors.foreground)
        );
    }
    root = root.child(row);
    if rt.description_str.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, rt.description_str).text_size(12.0).text_color(colors.text_muted)
        );
    }
    return root, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let colors = kui::theme_global().tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:rating");
    let add_note_id = kui_ui::eid_child(sid, "add-note");
    let skip_id = kui_ui::eid_child(sid, "skip");
    let send_id = kui_ui::eid_child(sid, "send");
    let edit_id = kui_ui::eid_child(sid, "edit");
    let chip_id = kui_ui::eid_child(sid, "quick-note");

    // note_mode: 0=Auto, 1=Note, 2=Skipped, 3=Sent
    var rating_val: f32 = 0.0;
    var note_mode: i64 = 0;
    var has_draft = false;
    {
        let st .= ui.state_of(sid);
        rating_val = st.float_val;
        note_mode = st.int_val & 3;
        has_draft = st.bool_val;
    }

    var rt = new(
        "handoff-rating",
        kui::tr(ui, "How was the handoff?", "这次交接体验如何？"),
        5,
        rating_val,
    );
    let rating_el, ch = rt.render(ui);
    if ch {
        rating_val = rt.val;
        if rating_val <= 0.0 {
            note_mode = 0;
            has_draft = false;
        }
    }

    if ui.was_clicked(add_note_id) || ui.was_clicked(edit_id) { note_mode = 1; }
    if ui.was_clicked(skip_id) { note_mode = 2; }
    if ui.was_clicked(chip_id) { has_draft = !has_draft; }
    if ui.was_clicked(send_id) && has_draft { note_mode = 3; }

    {
        let st2 .= ui.state_of(sid);
        st2.float_val = rating_val;
        st2.int_val = note_mode & 3;
        st2.bool_val = has_draft;
    }

    // Determine follow-up state: 0=None, 1=Thanks, 2=Note, 3=Sent
    let follow_kind: i64 = if rating_val <= 0.0 {
        0
    } else if note_mode == 3 {
        3
    } else if note_mode == 1 {
        2
    } else if note_mode == 2 {
        1
    } else if rating_val <= 3.0 || has_draft {
        2
    } else {
        1
    };

    // Emma Collins 28px avatar badge
    let emma_av = kui_ui::div(ui)
        .flex_none().size(28.0).rounded_full()
        .bg(kui_ui::rgb(0x4f46e5).opacity(0.16))
        .border_1().border_color(kui_ui::rgb(0x4f46e5).opacity(0.32))
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, "EC").text_size(11.0).font_semibold().text_color(kui_ui::rgb(0x4f46e5)));

    var card = kui_ui::div(ui)
        .w_full().max_w(420.0)
        .rounded(r).border_1().border_color(colors.border).bg(colors.surface)
        .pt(18.0).px_pad(20.0).pb(20.0)
        .flex_col().gap(14.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(emma_av)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Emma Collins handed off the checkout specs", "Emma Collins 已交接结账页面规格"))
                                .text_size(12.5).text_color(colors.text_muted)
                        )
                )
        )
        .child(rating_el);

    if follow_kind == 1 {
        card = card.child(
            kui_ui::div(ui)
                .w_full().pt(14.0).border_t_1().border_color(colors.border)
                .flex_row().flex_wrap().items_center().justify_between().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Thanks, Emma will see your rating", "谢谢，Emma 会看到你的评分")).text_size(13.0).text_color(colors.foreground))
                .child(
                    kui_ui::div(ui).id_u64(add_note_id).role(kgpui::Role.Button).tab_index(0)
                        .flex_none().h(32.0).px_pad(10.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add a note", "补充说明")).text_size(13.0).font_medium().text_color(colors.text_secondary).whitespace_nowrap())
                )
        );
    } else if follow_kind == 2 {
        let prompt = if note_mode == 0 {
            kui::tr(ui, "What would have made it smoother?", "哪些地方可以更顺畅？")
        } else {
            kui::tr(ui, "Anything Emma should know?", "还有什么想告诉 Emma？")
        };
        let placeholder = kui::tr(ui, "Missing states, unclear specs, timing", "缺失状态、规格不清或时间安排");
        let draft_txt = kui::tr(ui, "Missing keyboard states on the checkout form.", "结账表单缺少键盘焦点状态说明。");

        card = card.child(
            kui_ui::div(ui)
                .w_full().pt(14.0).border_t_1().border_color(colors.border)
                .flex_col().gap(10.0)
                .child(kui_ui::text_el(ui, prompt).text_size(13.0).font_medium().text_color(colors.foreground))
                .child(
                    kui_ui::div(ui).id_u64(chip_id).role(kgpui::Role.Button).tab_index(0)
                        .w_full().min_h(56.0).p(10.0).rounded(r)
                        .bg(colors.surface_muted).border_1().border_color(if has_draft { colors.accent } else { colors.border })
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, if has_draft { draft_txt } else { placeholder })
                                .text_size(13.0).text_color(if has_draft { colors.foreground } else { colors.text_muted })
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(8.0)
                        .child(
                            kui_ui::div(ui).id_u64(skip_id).role(kgpui::Role.Button).tab_index(0)
                                .flex_none().h(34.0).px_pad(12.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Not now", "暂不填写")).text_size(13.0).font_medium().text_color(colors.text_secondary).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(send_id).role(kgpui::Role.Button).disabled(!has_draft).tab_index(if has_draft { 0 } else { -1 })
                                .flex_none().h(34.0).px_pad(12.0).rounded(r)
                                .bg(colors.accent).opacity(if has_draft { 1.0 } else { 0.45 })
                                .cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Send note", "发送说明")).text_size(13.0).font_medium().text_color(colors.accent_foreground).whitespace_nowrap())
                        )
                )
        );
    } else if follow_kind == 3 {
        card = card.child(
            kui_ui::div(ui)
                .w_full().pt(14.0).border_t_1().border_color(colors.border)
                .flex_row().flex_wrap().items_center().justify_between().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Note sent to Emma", "说明已发送给 Emma")).text_size(13.0).font_medium().text_color(colors.foreground))
                .child(
                    kui_ui::div(ui).id_u64(edit_id).role(kgpui::Role.Button).tab_index(0)
                        .flex_none().h(32.0).px_pad(10.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Edit note", "编辑说明")).text_size(13.0).font_medium().text_color(colors.text_secondary).whitespace_nowrap())
                )
        );
    }

    card
}
