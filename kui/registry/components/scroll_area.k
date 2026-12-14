// ScrollArea — Constraint-based vertical and horizontal overflow containers with
// wheel/keyboard scrolling and interactive overlay scrollbar thumbs.
// Source-to-source pure-K port of KUI registry/src/components/scroll_area.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_scroll_area;

import std;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;

struct HorizontalScrollRegion {
    can_left: bool = false,
    can_right: bool = false,
}

struct ScrollArea {
    id_str: const u8[:],
    height: f32 = 277.0,
    horizontal: bool = false,
    offset: f32 = 0.0,
    content_extent: f32 = 480.0,
}

fn new(id: const u8[:], height: f32 = 277.0, horizontal: bool = false, content_extent: f32 = 480.0) -> ScrollArea {
    ScrollArea {
        id_str: id,
        height: max(1.0, height),
        horizontal: horizontal,
        offset: 0.0,
        content_extent: content_extent,
    }
}

fn render_room_art(ui: kui_ui::Ui&, idx: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    let wall_hex: u32[6] = [0xd8cec0, 0xc9beae, 0xd4c7b4, 0xc3b9aa, 0xcbc2b7, 0xd1c4b2];
    let floor_hex: u32[6] = [0x8b6e52, 0x7c5f48, 0x9c8266, 0x7b7269, 0x6f6458, 0x866c54];
    let accent_hex: u32[6] = [0x4c6257, 0x6c4c4f, 0x526b7a, 0x61594d, 0x7a654a, 0x4f5c73];

    let wall_c = kui_ui::rgb(wall_hex[idx % 6]);
    let floor_c = kui_ui::rgb(floor_hex[idx % 6]);
    let acc_c = kui_ui::rgb(accent_hex[idx % 6]);

    // Wall & floor
    pb.add_rect(0.0, 0.0, w, h * 0.68);
    pb.fill_into(dl, wall_c);
    pb.reset();
    pb.add_rect(0.0, h * 0.68, w, h * 0.32);
    pb.fill_into(dl, floor_c);

    // Architectural arch or tall gallery window
    let wx = w * 0.24;
    let wy = h * 0.14;
    let ww = w * 0.52;
    let wh = h * 0.44;
    pb.reset();
    pb.add_rect(wx, wy, ww, wh);
    pb.fill_into(dl, acc_c.opacity(0.85));

    // Sunlit inner light pane
    pb.reset();
    pb.add_rect(wx + 8.0, wy + 8.0, ww - 16.0, wh - 16.0);
    pb.fill_into(dl, kui_ui::rgb(0xf6efe3).opacity(0.65));

    // Architectural mullion crossbars
    pb.reset();
    pb.add_rect(wx + ww * 0.5 - 1.5, wy, 3.0, wh);
    pb.fill_into(dl, wall_c);
    pb.reset();
    pb.add_rect(wx, wy + wh * 0.5 - 1.5, ww, 3.0);
    pb.fill_into(dl, wall_c);

    // Diagonal sunbeam across gallery floor
    pb.reset();
    pb.move_to(kui_ui::point(wx + 8.0, h * 0.68));
    pb.line_to(kui_ui::point(wx + ww - 8.0, h * 0.68));
    pb.line_to(kui_ui::point(w * 0.88, h));
    pb.line_to(kui_ui::point(w * 0.28, h));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0xfff7e8).opacity(0.24));

    // Plinth / table silhouette
    pb.reset();
    pb.add_rect(w * 0.14, h * 0.62, w * 0.22, h * 0.14);
    pb.fill_into(dl, acc_c);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(sa: ScrollArea&, ui: kui_ui::Ui&, view_span: f32, content: kui_ui::El) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(sa.id_str);
    let view_id = kui_ui::eid_child(base, "viewport");
    let track_id = kui_ui::eid_child(base, "track");
    let anim_id = kui_ui::eid_child(base, "anim");

    let max_off = max(0.0, sa.content_extent - view_span);
    sa.offset = kui_ui::clampf(sa.offset, 0.0, max_off);

    let hovered = ui.is_hovered(view_id) || ui.is_hovered(track_id) || ui.dragging_eid == track_id;
    let wheel = ui.wheel_delta_y();
    if hovered && abs(wheel) > 0.01 && max_off > 0.0 {
        sa.offset = kui_ui::clampf(sa.offset - wheel * 28.0, 0.0, max_off);
    }

    if ui.is_focused(view_id) && max_off > 0.0 {
        if ui.key_pressed_named("Home") { sa.offset = 0.0; }
        else if ui.key_pressed_named("End") { sa.offset = max_off; }
        else if ui.key_pressed_named("PageDown") { sa.offset = min(max_off, sa.offset + view_span * 0.85); }
        else if ui.key_pressed_named("PageUp") { sa.offset = max(0.0, sa.offset - view_span * 0.85); }
    }

    if (ui.dragging_eid == track_id || ui.was_clicked(track_id)) && max_off > 0.0 {
        let tb = ui.bounds_of(track_id);
        if sa.horizontal && tb.size.width > 1.0 {
            let frac = kui_ui::clamp01((ui.mouse_pos.x - tb.origin.x) / tb.size.width);
            sa.offset = frac * max_off;
        } else if !sa.horizontal && tb.size.height > 1.0 {
            let frac = kui_ui::clamp01((ui.mouse_pos.y - tb.origin.y) / tb.size.height);
            sa.offset = frac * max_off;
        }
    }

    var bar_op: f32 = if hovered { 0.85 } else { 0.42 };
    var thick_t: f32 = if ui.is_hovered(track_id) || ui.dragging_eid == track_id { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(bar_op);
            rs.secondary_slide.reset(thick_t);
        }
        rs.primary_slide.duration(if hovered { 0.88 } else { 0.42 }, 0.14, rm);
        rs.secondary_slide.duration(if ui.is_hovered(track_id) || ui.dragging_eid == track_id { 1.0 } else { 0.0 }, 0.12, rm);
        let b_raw, ba = rs.primary_slide.value(rm);
        let t_raw, ta = rs.secondary_slide.value(rm);
        bar_op = kui_ui::clamp01(b_raw);
        thick_t = kui_ui::clamp01(t_raw);
        anim_active = ba || ta;
    }
    if anim_active { ui.request_animation_frame(); }

    var shifted = kui_ui::div(ui).relative();
    if sa.horizontal {
        shifted = shifted.left(-sa.offset).child(content);
    } else {
        shifted = shifted.top(-sa.offset).w_full().child(content);
    }

    let viewport = kui_ui::div(ui)
        .id_u64(view_id)
        .tab_index(0)
        .size_full()
        .overflow_hidden()
        .focus_ring(p.focus)
        .child(shifted);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w_full().h(sa.height)
        .overflow_hidden()
        .child(viewport);

    if max_off > 0.5 {
        let thumb_thick = 3.0 + 2.0 * thick_t;
        let ratio = kui_ui::clampf(view_span / max(1.0, sa.content_extent), 0.12, 1.0);
        let thumb_len = max(24.0, view_span * ratio);
        let travel = max(0.0, view_span - thumb_len);
        let pos = travel * (sa.offset / max_off);

        if sa.horizontal {
            root = root.child(
                kui_ui::div(ui)
                    .id_u64(track_id)
                    .absolute().left(0.0).right(0.0).bottom(0.0).h(10.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .absolute().left(pos).bottom(2.0)
                            .w(thumb_len).h(thumb_thick)
                            .rounded_full().bg(p.faint.opacity(0.65 * bar_op))
                    )
            );
        } else {
            root = root.child(
                kui_ui::div(ui)
                    .id_u64(track_id)
                    .absolute().top(0.0).bottom(0.0).right(0.0).w(10.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .absolute().top(pos).right(2.0)
                            .w(thumb_thick).h(thumb_len)
                            .rounded_full().bg(p.faint.opacity(0.65 * bar_op))
                    )
            );
        }
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:scroll-area");

    let initials: const u8[:][12] = ["EC", "MJ", "CN", "DK", "SR", "JB", "OB", "RS", "HW", "MA", "NC", "AM"];
    let texts_en: const u8[:][12] = [
        "Emma approved the onboarding update",
        "Marcus merged the checkout fix",
        "Chloe shared the retention report",
        "Daniel rotated the staging API keys",
        "Sofia moved the review to Thursday",
        "Jasmine commented on the pricing page",
        "Olivia increased the worker pool",
        "Ryan closed the renewal",
        "Hannah resolved the queue",
        "Mateo published a mobile build",
        "Nathan scheduled planning",
        "Ava launched the campaign",
    ];
    let texts_zh: const u8[:][12] = [
        "艾玛批准了入门流程更新",
        "马库斯合并了结账修复",
        "克洛伊分享了留存报告",
        "丹尼尔轮换了预发布密钥",
        "索菲娅将评审调整到周四",
        "杰丝敏评论了定价页",
        "奥利维娅扩容了工作节点",
        "瑞安完成了续约",
        "汉娜处理完了队列",
        "马特奥发布了移动端构建",
        "内森安排了规划会议",
        "艾娃启动了推广活动",
    ];
    let times: const u8[:][12] = ["2m", "9m", "21m", "38m", "1h", "1h", "2h", "3h", "4h", "5h", "6h", "1d"];
    let colors: u32[6] = [0x725784, 0x547890, 0x8f6f47, 0x547260, 0xad666f, 0x606d93];

    let rooms_en: const u8[:][6] = ["Interior", "Drawing room", "Kitchen", "Pantheon", "Church", "Synagogue"];
    let rooms_zh: const u8[:][6] = ["室内", "会客厅", "厨房", "万神殿", "教堂", "会堂"];

    var v_area = new("scroll-activity", 277.0, false, 12.0 * 40.0);
    var h_area = new("scroll-rooms", 277.0, true, 6.0 * 175.0);

    {
        let rs .= ui.state_of(sid);
        v_area.offset = rs.float_val;
        h_area.offset = rs.float_val2;
    }

    var act_list = kui_ui::div(ui).w_full().flex_col();
    for i in 0..12 {
        act_list = act_list.child(
            kui_ui::div(ui)
                .w_full().h(40.0).flex_none().px_pad(8.0)
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(26.0).flex_none().rounded_full().bg(kui_ui::rgb(colors[i % 6]))
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, initials[i]).text_size(10.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, texts_en[i], texts_zh[i]))
                        .text_size(13.0).text_color(p.ink).flex_1().min_w(0.0).truncate()
                )
                .child(
                    kui_ui::text_el(ui, times[i]).text_size(11.0).text_color(p.faint).flex_none().whitespace_nowrap()
                )
        );
    }

    let museum_lbl = kui::tr(ui, "Museum collection", "博物馆馆藏");
    var room_strip = kui_ui::div(ui).flex_row().items_start().gap(8.0);
    for i in 0..6 {
        room_strip = room_strip.child(
            kui_ui::div(ui).w(167.0).flex_none().flex_col().gap(4.0)
                .child(
                    kui_ui::div(ui).w(167.0).h(216.0).rounded(r).overflow_hidden()
                        .child(render_room_art(ui, i, 167.0, 216.0))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, rooms_en[i], rooms_zh[i])).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, museum_lbl).text_size(11.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    let desktop = ui.viewport_w >= 580.0;
    let total_w = if desktop { min(720.0, max(540.0, ui.viewport_w - 32.0)) } else { min(520.0, max(280.0, ui.viewport_w - 32.0)) };
    let h_view_span = if desktop { (total_w - 12.0) * 0.5 - 24.0 } else { total_w - 24.0 };

    let v_el = v_area.render(ui, 277.0, act_list);
    let h_el = h_area.render(ui, h_view_span, room_strip);

    {
        let rs .= ui.state_of(sid);
        rs.float_val = v_area.offset;
        rs.float_val2 = h_area.offset;
    }

    let panel_a = kui_ui::div(ui)
        .flex_1().min_w(0.0).p(12.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Activity", "动态")).text_size(14.0).font_medium().text_color(p.ink))
        .child(v_el);

    let panel_b = kui_ui::div(ui)
        .flex_1().min_w(0.0).p(12.0)
        .rounded(r).bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Rooms", "房间")).text_size(14.0).font_medium().text_color(p.ink))
        .child(h_el);

    var blocks = kui_ui::div(ui).w(total_w).min_w(0.0).gap(12.0);
    if desktop {
        blocks = blocks.flex_row().items_stretch();
    } else {
        blocks = blocks.flex_col();
    }
    blocks.child(panel_a).child(panel_b)
}
