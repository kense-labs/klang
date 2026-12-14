// TicketTear — Perforated paper event ticket with draggable tear seam, ragged fiber edge, fall physics, and reset.
// Source-to-source pure-K port of KUI `components/ticket_tear.rs` and `extra_story/ticket_tear.rs`.

namespace kui_ticket_tear;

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

let OVERLAP: f32 = 5.0;
let NOTCH: f32 = 9.0;
let HOLE: f32 = 1.9;
let PITCH: f32 = 10.0;
let STUB_W: f32 = 96.0;
let TICKET_H: f32 = 214.0;
let FALL_SECS: f32 = 0.52;

struct State {
    id_str: const u8[:],
    torn: bool = false,
}

fn new(id: const u8[:] = "kui-ticket-tear") -> State {
    State {
        id_str: id,
        torn: false,
    }
}

fn seam_cutout(y: f32, height: f32) -> f32 {
    let ny = min(y, height - y);
    if ny < NOTCH {
        return sqrt(max(0.0, NOTCH * NOTCH - ny * ny));
    }
    let rel = y - height * 0.5 + 0.5 * PITCH;
    let m = rel - ((rel / PITCH) as i64) as f32 * PITCH;
    let mod_p = if m < 0.0 { m + PITCH } else { m };
    let hole_y = mod_p - 0.5 * PITCH;
    if abs(hole_y) < HOLE {
        return sqrt(max(0.0, HOLE * HOLE - hole_y * hole_y));
    }
    0.0
}

fn rag_offset(y: f32, height: f32, front: f32, reduced: bool) -> f32 {
    if reduced { return 0.0; }
    let n = (y / 2.0) as i64;
    let h = ((n * 1664525 + 1013904223) >> 15) & 255;
    let noise = (h as f32) / 127.5 - 1.0;
    let ramp = kui_ui::clamp01((front - y) / 9.0);
    (1.45 * sin(y * 1.09) + 1.25 * noise) * ramp
}

fn outer_inset(y: f32, height: f32, rad: f32) -> f32 {
    let edge = min(y, height - y);
    let d = max(0.0, rad - edge);
    rad - sqrt(max(0.0, rad * rad - d * d))
}

fn flap_transform(
    x: f32,
    y: f32,
    seam: f32,
    width: f32,
    height: f32,
    front: f32,
    bend_x: f32,
    bend_y: f32,
    travel_x: f32,
    travel_y: f32,
    angle: f32,
) -> f32, f32 {
    let w = if front > 0.01 { kui_ui::clamp01(1.0 - y / front) } else { 0.0 };
    let fold = (bend_x + bend_y) * 0.0013 * w;
    let bx = x + w * bend_x * 0.37 - (x - seam) * fold;
    let by = y + w * bend_y * 0.31 + (x - seam) * fold * 0.5;
    let px = (seam + width) * 0.5;
    let py = height * 0.5;
    let dx = bx - px;
    let dy = by - py;
    let ca = cos(angle);
    let sa = sin(angle);
    return px + dx * ca - dy * sa + travel_x, py + dx * sa + dy * ca + travel_y;
}

fn render_ticket_paper(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    radius: f32,
    front_frac: f32,
    bend_x: f32,
    bend_y: f32,
    travel_x: f32,
    travel_y: f32,
    angle: f32,
    stub_opacity: f32,
    detached: bool,
    reduced: bool,
    paper: kgpui::Hsla,
    stub_paper: kgpui::Hsla,
    stage_bg: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let seam = w - STUB_W;
    let front = kui_ui::clampf(front_frac * h, 0.0, h);

    // Soft paper drop shadow.
    let sh_w = if detached { seam } else { w };
    pb.add_rounded_rect(2.0, 5.0, sh_w - 2.0, h, radius, radius);
    pb.fill_into(dl, kgpui::black().opacity(0.14));

    // Main body polygon.
    let steps: i64 = 72;
    pb.reset();
    pb.move_to(kgpui::Point { x: outer_inset(0.0, h, radius), y: 0.0 });
    for si in 0..(steps + 1) {
        let y = h * (si as f32) / (steps as f32);
        let cut = seam_cutout(y, h);
        var rx = seam;
        if y > front || front < 0.5 {
            rx = min(seam - OVERLAP, seam - cut);
        } else {
            let edge = seam + rag_offset(y, h, front, reduced);
            rx = if cut > 0.0 && seam - cut < edge { seam - cut } else { edge };
        }
        pb.line_to(kgpui::Point { x: rx, y: y });
    }
    var bi = steps;
    while bi >= 0 {
        let y = h * (bi as f32) / (steps as f32);
        pb.line_to(kgpui::Point { x: outer_inset(y, h, radius), y: y });
        bi -= 1;
    }
    pb.close();
    pb.fill_into(dl, paper);

    // Intact lower stub with punched perforation pinholes.
    if front < h - 0.5 && stub_opacity > 0.01 {
        let sub_steps: i64 = 56;
        pb.reset();
        let y_start = max(0.0, front - 1.0);
        for k in 0..(sub_steps + 1) {
            let y = y_start + (h - y_start) * (k as f32) / (sub_steps as f32);
            let rx = w - outer_inset(y, h, radius);
            if k == 0 { pb.move_to(kgpui::Point { x: rx, y: y }); }
            else { pb.line_to(kgpui::Point { x: rx, y: y }); }
        }
        var kr = sub_steps;
        while kr >= 0 {
            let y = y_start + (h - y_start) * (kr as f32) / (sub_steps as f32);
            let ny = min(y, h - y);
            let lx = if ny < NOTCH { max(seam - OVERLAP, seam + seam_cutout(y, h)) } else { seam - OVERLAP };
            pb.line_to(kgpui::Point { x: lx, y: y });
            kr -= 1;
        }
        pb.close();
        pb.fill_into(dl, stub_paper);

        let center_y = h * 0.5;
        let half_cnt = ((center_y - NOTCH - HOLE) / PITCH) as i64;
        let first_y = center_y - (half_cnt as f32) * PITCH;
        var py = first_y;
        while py < h - NOTCH {
            if py > front + HOLE && py > NOTCH {
                pb.reset();
                pb.add_circle(seam, py, HOLE, 10);
                pb.fill_into(dl, stage_bg);
            }
            py += PITCH;
        }
    }

    // Detached/bending upper flap.
    if front > 0.5 && stub_opacity > 0.01 {
        let f_steps: i64 = 44;
        pb.reset();
        for fi in 0..(f_steps + 1) {
            let y = front * (fi as f32) / (f_steps as f32);
            let rx = w - outer_inset(y, h, radius);
            let tx, ty = flap_transform(rx, y, seam, w, h, front, bend_x, bend_y, travel_x, travel_y, angle);
            if fi == 0 { pb.move_to(kgpui::Point { x: tx, y: ty }); }
            else { pb.line_to(kgpui::Point { x: tx, y: ty }); }
        }
        var fr = f_steps;
        while fr >= 0 {
            let y = front * (fr as f32) / (f_steps as f32);
            let cut = seam_cutout(y, h);
            let edge = seam + rag_offset(y, h, front, reduced);
            let lx = if cut > 0.0 && seam + cut > edge { seam + cut } else { edge };
            let tx, ty = flap_transform(lx, y, seam, w, h, front, bend_x, bend_y, travel_x, travel_y, angle);
            pb.line_to(kgpui::Point { x: tx, y: ty });
            fr -= 1;
        }
        pb.close();
        pb.fill_into(dl, stub_paper.opacity(stub_opacity));
    }

    // Torn paper fibers along ripped seam.
    if front > NOTCH && !reduced {
        let fiber_col = kui_ui::mix_color(paper, stub_paper, 0.32);
        var fy = NOTCH + 3.7;
        var idx_f: i64 = 1;
        while fy < front - 4.0 {
            if seam_cutout(fy, h) < 0.05 {
                let fx = seam + rag_offset(fy, h, front, reduced);
                pb.reset();
                pb.move_to(kgpui::Point { x: fx - 0.7, y: fy });
                pb.line_to(kgpui::Point { x: fx + 1.8 + ((idx_f % 3) as f32) * 0.35, y: fy - 0.75 });
                pb.stroke_into(dl, 0.7, fiber_col);
            }
            fy += 3.7;
            idx_f += 1;
        }
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let radius = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stub_eid = kui_ui::eid_child(sid, "stub");
    let fresh_eid = kui_ui::eid_child(sid, "fresh");
    let drag_sid = kui_ui::eid_child(sid, "drag");

    let paper = if dark { kui_ui::rgb(0x2a2a2a) } else { kui_ui::rgb(0xffffff) };
    let stub_paper = if dark { kui_ui::rgb(0xbebebe) } else { kui_ui::rgb(0x363636) };
    let stub_text = if dark { kui_ui::rgb(0x141414) } else { kui_ui::rgb(0xffffff) };

    let ticket_w = kui_ui::clampf(ui.viewport_w - 48.0, 292.0, 390.0);
    let narrow = ticket_w < 325.0;

    let stub_hovered = ui.is_hovered(stub_eid);
    let stub_clicked = ui.was_clicked(stub_eid);
    let fresh_clicked = ui.was_clicked(fresh_eid);

    var phase: i64 = 0;
    var progress: f32 = 0.0;
    var bend_x: f32 = 0.0;
    var bend_y: f32 = 0.0;
    var travel_x: f32 = 0.0;
    var travel_y: f32 = 0.0;
    var angle: f32 = 0.0;
    var stub_op: f32 = 1.0;
    var needs_raf = false;

    var pulling = false;
    var pull_dx: f32 = 0.0;
    var pull_dy: f32 = 0.0;
    var pull_released = false;

    {
        let dr .= ui.state_of(drag_sid);
        if ui.mouse_down_left && (stub_hovered || dr.bool_val) {
            if !dr.bool_val {
                dr.bool_val = true;
                dr.float_val = ui.mouse_pos.x;
                dr.float_val2 = ui.mouse_pos.y;
                dr.scroll_x = 0.0;
                dr.scroll_y = 0.0;
            } else {
                dr.scroll_x = ui.mouse_pos.x - dr.float_val;
                dr.scroll_y = ui.mouse_pos.y - dr.float_val2;
            }
            pulling = true;
            pull_dx = dr.scroll_x;
            pull_dy = dr.scroll_y;
        } else if dr.bool_val {
            dr.bool_val = false;
            pull_dx = dr.scroll_x;
            pull_dy = dr.scroll_y;
            pull_released = true;
        }
    }

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.float_val = 0.0;
            r.primary_slide = kui_ui::slide_new(0.0);
            r.secondary_slide = kui_ui::slide_new(0.0);
        }

        if fresh_clicked && r.int_val >= 2 {
            r.int_val = 0;
            r.float_val = 0.0;
            r.primary_slide.reset(0.0);
            r.secondary_slide.reset(0.0);
        } else if r.int_val == 0 {
            if pulling {
                let px = max(0.0, pull_dx);
                let py = max(0.0, pull_dy);
                let pull_dist = (0.55 * px + 0.85 * py) / 0.7;
                let cand = kui_ui::clamp01(pull_dist / TICKET_H);
                if cand > r.float_val { r.float_val = cand; }
                r.primary_slide.duration(kui_ui::clampf(pull_dx, 0.0, 84.0), 0.16, ui.reduced_motion);
                r.secondary_slide.duration(kui_ui::clampf(pull_dy, 0.0, 88.0), 0.16, ui.reduced_motion);
                if r.float_val >= 0.98 {
                    r.int_val = 2;
                    r.float_val = 1.0;
                    r.clock.restart(ui.reduced_motion);
                }
            } else if pull_released {
                if r.float_val >= 0.55 {
                    r.int_val = 1;
                    r.float_val2 = r.float_val;
                    r.clock.restart(ui.reduced_motion);
                } else {
                    r.primary_slide.duration(0.0, 0.30, ui.reduced_motion);
                    r.secondary_slide.duration(0.0, 0.30, ui.reduced_motion);
                }
            } else if stub_clicked || (ui.is_focused(stub_eid) && (ui.key_pressed_named("Enter") || ui.key_pressed_named(" "))) {
                if ui.reduced_motion {
                    r.int_val = 3;
                    r.float_val = 1.0;
                } else {
                    r.int_val = 1;
                    r.float_val2 = r.float_val;
                    r.primary_slide.duration(26.0, 0.24, false);
                    r.secondary_slide.duration(34.0, 0.24, false);
                    r.clock.restart(ui.reduced_motion);
                }
            }
        }

        if r.int_val == 1 {
            let rip_secs: f32 = 0.26;
            let el, running = r.clock.time(rip_secs, ui.reduced_motion);
            let t = kui_ui::clamp01(el / rip_secs);
            r.float_val = r.float_val2 + (1.0 - r.float_val2) * (0.35 * t + 0.65 * t * t * t);
            if !running {
                r.int_val = 2;
                r.float_val = 1.0;
                r.clock.restart(ui.reduced_motion);
            }
            needs_raf = true;
        }

        if r.int_val == 2 {
            let el, running = r.clock.time(FALL_SECS, ui.reduced_motion);
            let prog = kui_ui::clamp01(el / FALL_SECS);
            stub_op = (1.0 - prog) * (1.0 - prog);
            if !ui.reduced_motion {
                let carry = 1.0 - exp(-6.5 * el);
                travel_x = 24.0 * carry;
                travel_y = 620.0 * el * el - 27.0 * el;
                angle = 0.40 * carry;
            }
            if !running {
                r.int_val = 3;
                stub_op = 0.0;
            } else {
                needs_raf = true;
            }
        } else if r.int_val == 3 {
            stub_op = 0.0;
        }

        let bx, bxa = r.primary_slide.value(ui.reduced_motion);
        let by, bya = r.secondary_slide.value(ui.reduced_motion);
        bend_x = bx;
        bend_y = by;
        if bxa || bya { needs_raf = true; }

        phase = r.int_val;
        progress = r.float_val;
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    let is_torn = phase >= 2;
    st.torn = is_torn;

    let paper_canvas = render_ticket_paper(
        ui, ticket_w, TICKET_H, radius, progress,
        bend_x, bend_y, travel_x, travel_y, angle, stub_op,
        is_torn, ui.reduced_motion, paper, stub_paper, p.stage,
    );

    let inset: f32 = if narrow { 16.0 } else { 24.0 };
    let body_w = ticket_w - STUB_W + OVERLAP;

    var dash_dl = kui_ui::DrawList { .. };
    var dash_pb = kui_ui::PathBuilder { .. };
    let rule_col = kui_ui::mix_color(p.line, p.secondary, 0.25);
    let rule_w = body_w - inset * 2.0;
    var dx: f32 = 0.0;
    while dx < rule_w {
        dash_pb.reset();
        dash_pb.add_rect(dx, 0.0, 2.5, 1.0);
        dash_pb.fill_into(dash_dl, rule_col);
        dx += 5.0;
    }

    let body_content = kui_ui::div(ui)
        .w(body_w)
        .h(TICKET_H)
        .px_pad(inset)
        .py_pad(20.0)
        .flex()
        .flex_col()
        .text_color(p.ink)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex()
                .items_center()
                .justify_between()
                .gap(4.0)
                .child(kui_ui::div(ui).text_size(19.0).font_bold().text_color(p.secondary).child(kui_ui::text_el(ui, "K")))
                .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "Oct 14, 2026", "2026年10月14日")))),
        )
        .child(
            kui_ui::div(ui)
                .mt(16.0)
                .text_size(if narrow { 24.0 } else { 32.0 })
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, "Kense ’26")),
        )
        .child(
            kui_ui::div(ui)
                .mt(2.0)
                .text_size(13.5)
                .text_color(p.secondary)
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Teatro Tivoli, Lisbon", "里斯本 · 蒂沃利剧院"))),
        )
        .child(kui_ui::div(ui).mt(18.0).w(rule_w).h(1.0).child(kui_ui::canvas_el(ui, rule_w, 1.0, dash_dl.vertices)))
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .flex()
                .gap(if narrow { 16.0 } else { 24.0 })
                .child(
                    kui_ui::div(ui)
                        .flex()
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Guest", "来宾"))))
                        .child(kui_ui::div(ui).text_size(14.0).text_color(p.ink).child(kui_ui::text_el(ui, kui::tr(ui, "Avery Chen", "陈清禾")))),
                )
                .child(
                    kui_ui::div(ui)
                        .flex()
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Doors", "入场"))))
                        .child(kui_ui::div(ui).text_size(14.0).text_color(p.ink).child(kui_ui::text_el(ui, "18:30"))),
                ),
        );

    var ticket_box = kui_ui::div(ui)
        .relative()
        .w(ticket_w)
        .h(TICKET_H)
        .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).w(ticket_w).h(TICKET_H).child(paper_canvas))
        .child(body_content);

    if stub_op > 0.01 {
        let off_x = if is_torn || progress > 0.45 { travel_x + bend_x * 0.25 } else { 0.0 };
        let off_y = if is_torn || progress > 0.45 { travel_y + bend_y * 0.22 } else { 0.0 };
        var stub_layer = kui_ui::div(ui)
            .id_u64(stub_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Tear off stub to check in", "撕下票根以签到"))
            .absolute()
            .top(off_y)
            .right(-off_x)
            .w(STUB_W)
            .h(TICKET_H)
            .pl(12.0)
            .pr(8.0)
            .opacity(stub_op)
            .flex()
            .flex_col()
            .items_center()
            .justify_center()
            .gap(4.0)
            .text_color(stub_text)
            .child(kui_ui::div(ui).text_size(11.5).opacity(0.78).mb(6.0).whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "Admit one", "限一人入场"))))
            .child(kui_ui::div(ui).text_size(17.0).font_medium().whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "Row F", "F 排"))))
            .child(kui_ui::div(ui).text_size(17.0).font_medium().whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "Seat 12", "12 号"))));
        if phase == 0 { stub_layer = stub_layer.cursor_pointer(); }
        ticket_box = ticket_box.child(stub_layer);
    }

    let fresh_lbl = kui::tr(ui, "New ticket", "换一张票");
    let fresh_btn = kui_ui::div(ui)
        .id_u64(fresh_eid)
        .role(kgpui::Role.Button)
        .aria_label(fresh_lbl)
        .h(36.0)
        .px_pad(12.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(fresh_eid) && is_torn { p.hover } else { p.panel })
        .opacity(if is_torn { 1.0 } else { 0.45 })
        .flex()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .text_size(14.0)
        .text_color(p.ink)
        .whitespace_nowrap()
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.secondary))
        .child(kui_ui::text_el(ui, fresh_lbl));

    kui_ui::div(ui)
        .w_full()
        .p(24.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w(ticket_w)
                .flex()
                .flex_col()
                .gap(16.0)
                .child(ticket_box)
                .child(kui_ui::div(ui).w(ticket_w).flex().justify_end().child(fresh_btn)),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-ticket-tear-demo");
    render(st, ui)
}
