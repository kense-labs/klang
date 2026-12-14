// OrbitLogos — 14 integrations on two counter-rotating concentric orbits with category filters and detail card.
// Source-to-source pure-K port of KUI `components/orbit_logos.rs` and `extra_story/orbit_logos.rs`.

namespace kui_orbit_logos;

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
import primitives.brand_mark;

let LOGO_COUNT: i64 = 14;
let INNER_COUNT: i64 = 5;
let OUTER_COUNT: i64 = 9;
let PERIOD_INNER: f32 = 64.0;
let PERIOD_OUTER: f32 = -88.0;

struct State {
    id_str: const u8[:],
    selected: i64 = -1,
    filter: i64 = -1,
}

fn new(id: const u8[:] = "kui-orbit-logos") -> State {
    State {
        id_str: id,
        selected: -1,
        filter: -1,
    }
}

fn bit_for(idx: i64) -> i64 {
    var b: i64 = 1;
    for _ in 0..idx { b *= 2; }
    b
}

fn cat_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "All", "全部"); }
    if idx == 1 { return kui::tr(ui, "Payments", "支付"); }
    if idx == 2 { return kui::tr(ui, "Dev", "开发"); }
    if idx == 3 { return kui::tr(ui, "Comms", "沟通"); }
    if idx == 4 { return kui::tr(ui, "Design", "设计"); }
    kui::tr(ui, "Storage", "存储")
}

fn logo_name(idx: i64) -> const u8[:] {
    if idx == 0 { return "Stripe"; }
    if idx == 1 { return "GitHub"; }
    if idx == 2 { return "Slack"; }
    if idx == 3 { return "Figma"; }
    if idx == 4 { return "Google Drive"; }
    if idx == 5 { return "Linear"; }
    if idx == 6 { return "Shopify"; }
    if idx == 7 { return "Discord"; }
    if idx == 8 { return "Vercel"; }
    if idx == 9 { return "Dropbox"; }
    if idx == 10 { return "Framer"; }
    if idx == 11 { return "Cloudflare"; }
    if idx == 12 { return "Loom"; }
    "Supabase"
}

fn logo_cat(idx: i64) -> i64 {
    if idx == 0 || idx == 6 { return 0; } // Payments
    if idx == 1 || idx == 5 || idx == 8 || idx == 11 { return 1; } // Dev
    if idx == 2 || idx == 7 || idx == 12 { return 2; } // Comms
    if idx == 3 || idx == 10 { return 3; } // Design
    4 // Storage
}

fn logo_desc(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Starts trials and bills usage from your plans", "启动试用并按套餐用量计费"); }
    if idx == 1 { return kui::tr(ui, "Syncs your issues and links pull requests", "同步议题与拉取请求"); }
    if idx == 2 { return kui::tr(ui, "Posts deploy alerts to your channels", "将部署提醒发送到你的频道"); }
    if idx == 3 { return kui::tr(ui, "Brings design files into your workspace", "将设计文件带入工作区"); }
    if idx == 4 { return kui::tr(ui, "Keeps shared documents in sync", "保持共享文档同步"); }
    if idx == 5 { return kui::tr(ui, "Turns requests into tracked issues", "将请求转为可跟踪的议题"); }
    if idx == 6 { return kui::tr(ui, "Syncs products and orders from your store", "同步商店的商品与订单"); }
    if idx == 7 { return kui::tr(ui, "Notifies your community about releases", "向社区推送发布通知"); }
    if idx == 8 { return kui::tr(ui, "Comments preview links on builds", "在构建中附上预览链接"); }
    if idx == 9 { return kui::tr(ui, "Shares exported files with your team", "与团队共享导出的文件"); }
    if idx == 10 { return kui::tr(ui, "Connects your published sites", "连接已发布的网站"); }
    if idx == 11 { return kui::tr(ui, "Tracks deployments and domain changes", "跟踪部署与域名变更"); }
    if idx == 12 { return kui::tr(ui, "Attaches video walkthroughs to updates", "给进度更新附上视频讲解"); }
    kui::tr(ui, "Connects your database and storage", "连接数据库与对象存储")
}

fn render_logo_mark(ui: kui_ui::Ui&, idx: i64, sz: f32, p: kui::Paint) -> kui_ui::El {
    if idx == 0 { return kui::brand_mark_el(ui, kui::BrandMark.Stripe, sz, kui_ui::rgb(0x635bff)); }
    if idx == 1 { return kui::brand_mark_el(ui, kui::BrandMark.GitHub, sz, p.ink); }
    if idx == 2 { return kui::brand_mark_el(ui, kui::BrandMark.Slack, sz, kui_ui::rgb(0xe01e5a)); }
    if idx == 3 { return kui::brand_mark_el(ui, kui::BrandMark.Figma, sz, kui_ui::rgb(0xa259ff)); }
    if idx == 4 { return kui::brand_mark_el(ui, kui::BrandMark.Drive, sz, kui_ui::rgb(0x0f9d58)); }
    if idx == 5 { return kui::brand_mark_el(ui, kui::BrandMark.Linear, sz, kui_ui::rgb(0x5e6ad2)); }
    if idx == 6 {
        let frag: const u8[:] = "<path d=\"M16.8 6.4c-.1-.5-.5-.8-1-.8h-1.1c-.4-1.6-1.5-2.6-2.8-2.6-1.3 0-2.4 1-2.8 2.6H8c-.5 0-.9.3-1 .8L5.4 19c-.1.7.4 1.3 1.1 1.3h11c.7 0 1.2-.6 1.1-1.3l-1.8-12.6zM11.9 4.6c.6 0 1.1.5 1.3 1h-2.6c.2-.5.7-1 1.3-1z\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, kui_ui::rgb(0x95bf47));
    }
    if idx == 7 {
        let frag: const u8[:] = "<path d=\"M18.9 5.3a15.3 15.3 0 0 0-3.8-1.2l-.5 1a14 14 0 0 0-5.2 0l-.5-1a15.3 15.3 0 0 0-3.8 1.2C2.7 8.9 2 12.4 2.3 15.8a15.5 15.5 0 0 0 4.7 2.4l1-1.6a10 10 0 0 1-1.6-.8l.4-.3a11 11 0 0 0 10.4 0l.4.3c-.5.3-1 .6-1.6.8l1 1.6a15.5 15.5 0 0 0 4.7-2.4c.4-4-.7-7.4-2.8-10.5zM9 13.7c-.9 0-1.6-.8-1.6-1.8S8.1 10 9 10s1.7.8 1.6 1.9c0 1-.7 1.8-1.6 1.8zm6 0c-.9 0-1.6-.8-1.6-1.8S14.1 10 15 10s1.7.8 1.6 1.9c0 1-.7 1.8-1.6 1.8z\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, kui_ui::rgb(0x5865f2));
    }
    if idx == 8 { return kui::brand_mark_el(ui, kui::BrandMark.Vercel, sz, p.ink); }
    if idx == 9 {
        let frag: const u8[:] = "<path d=\"M7.5 4 2 7.5 7.5 11 12 7.5 7.5 4zm9 0L12 7.5 16.5 11 22 7.5 16.5 4zM2 14.5 7.5 18l4.5-3.5L7.5 11 2 14.5zm14.5-3.5L12 14.5 16.5 18 22 14.5 16.5 11zm-9 8.2L12 22l4.5-2.8L12 16.4l-4.5 2.8z\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, kui_ui::rgb(0x0061ff));
    }
    if idx == 10 {
        let frag: const u8[:] = "<path d=\"M5 3h14v6h-7L5 3zm0 6h7l7 6H5V9zm0 6h7v6l-7-6z\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, p.ink);
    }
    if idx == 11 {
        let frag: const u8[:] = "<path d=\"M17.5 17.5H6.8a3.8 3.8 0 0 1-.4-7.6A5.2 5.2 0 0 1 16.3 9a3.5 3.5 0 0 1 1.2 8.5z\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, kui_ui::rgb(0xf38020));
    }
    if idx == 12 {
        let frag: const u8[:] = "<path d=\"M12 3v5m0 8v5M3 12h5m8 0h5M5.6 5.6l3.5 3.5m5.8 5.8 3.5 3.5m0-12.8-3.5 3.5m-5.8 5.8-3.5 3.5\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-linecap=\"round\"/><circle cx=\"12\" cy=\"12\" r=\"2.4\" fill=\"currentColor\"/>";
        return kui_ui::svg_el(ui, frag, sz, 24.0, kui_ui::rgb(0x625df5));
    }
    kui::brand_mark_el(ui, kui::BrandMark.Supabase, sz, kui_ui::rgb(0x3ecf8e))
}

fn slot_ring(idx: i64) -> i64 {
    if idx < INNER_COUNT { 0 } else { 1 }
}

fn slot_base_angle(idx: i64) -> f32 {
    let tau: f32 = 6.2831853;
    if idx < INNER_COUNT {
        return -0.36 + tau * (idx as f32) / (INNER_COUNT as f32);
    }
    -0.40 + tau * ((idx - INNER_COUNT) as f32) / (OUTER_COUNT as f32)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let sid = kui_ui::eid_hash(st.id_str);
    let stage_eid = kui_ui::eid_child(sid, "stage");
    let prev_eid = kui_ui::eid_child(sid, "prev");
    let next_eid = kui_ui::eid_child(sid, "next");
    let close_eid = kui_ui::eid_child(sid, "close");
    let connect_eid = kui_ui::eid_child(sid, "connect");
    let conn_sid = kui_ui::eid_child(sid, "conn");
    let cat_base = kui_ui::eid_child(sid, "cat");
    let logo_base = kui_ui::eid_child(sid, "logo");

    var clicked_filter: i64 = -2;
    for fi in 0..6 {
        if ui.was_clicked(kui_ui::eid_index(cat_base, fi)) { clicked_filter = fi - 1; }
    }

    var clicked_logo: i64 = -1;
    var hovered_logo: i64 = -1;
    for li in 0..LOGO_COUNT {
        let leid = kui_ui::eid_index(logo_base, li);
        if ui.was_clicked(leid) { clicked_logo = li; }
        if ui.is_hovered(leid) { hovered_logo = li; }
    }

    let clicked_prev = ui.was_clicked(prev_eid);
    let clicked_next = ui.was_clicked(next_eid);
    let clicked_close = ui.was_clicked(close_eid) || ui.key_pressed_named("Escape");
    let clicked_connect = ui.was_clicked(connect_eid);
    let stage_hovered = ui.is_hovered(stage_eid) || hovered_logo >= 0;

    var selected: i64 = -1;
    var filter: i64 = -1;
    var conn_mask: i64 = 0;
    var linear_failed = false;
    var phase0: f32 = 0.0;
    var phase1: f32 = 0.0;
    var shell_t: f32 = 0.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = -1;
            r.float_val = -1.0;
            r.scroll_x = 0.0;
            r.scroll_y = 0.0;
            r.float_val2 = kui_ui::now_secs() as f32;
            r.primary_slide = kui_ui::slide_new(0.0);
        }

        if clicked_filter >= -1 {
            r.float_val = clicked_filter as f32;
            if r.int_val >= 0 && clicked_filter >= 0 && logo_cat(r.int_val) != clicked_filter {
                r.int_val = -1;
                r.primary_slide.duration(0.0, 0.34, ui.reduced_motion);
            }
        }
        filter = r.float_val as i64;

        if clicked_close && r.int_val >= 0 {
            r.int_val = -1;
            r.primary_slide.duration(0.0, 0.34, ui.reduced_motion);
        } else if clicked_logo >= 0 {
            let matches = filter < 0 || logo_cat(clicked_logo) == filter;
            if matches {
                if r.int_val == clicked_logo {
                    r.int_val = -1;
                    r.primary_slide.duration(0.0, 0.34, ui.reduced_motion);
                } else {
                    r.int_val = clicked_logo;
                    r.primary_slide.duration(1.0, 0.38, ui.reduced_motion);
                }
            }
        } else if r.int_val >= 0 && (clicked_prev || clicked_next) {
            let step: i64 = if clicked_next { 1 } else { -1 };
            var cand = (r.int_val + step + LOGO_COUNT) % LOGO_COUNT;
            var tries: i64 = 0;
            while tries < LOGO_COUNT && filter >= 0 && logo_cat(cand) != filter {
                cand = (cand + step + LOGO_COUNT) % LOGO_COUNT;
                tries += 1;
            }
            r.int_val = cand;
        }

        selected = r.int_val;
        let now_f = kui_ui::now_secs() as f32;
        let dt = kui_ui::clampf(now_f - r.float_val2, 0.0, 0.05);
        r.float_val2 = now_f;

        let can_rotate = selected < 0 && filter < 0 && !stage_hovered && !ui.reduced_motion;
        if can_rotate {
            let tau: f32 = 6.2831853;
            r.scroll_x += dt * tau / PERIOD_INNER;
            r.scroll_y += dt * tau / PERIOD_OUTER;
            needs_raf = true;
        }

        phase0 = r.scroll_x;
        phase1 = r.scroll_y;
        let sv, sa = r.primary_slide.value(ui.reduced_motion);
        shell_t = kui_ui::clamp01(sv);
        if sa { needs_raf = true; }
    }

    {
        let cr .= ui.state_of(conn_sid);
        if !cr.initialized {
            cr.initialized = true;
            cr.int_val = bit_for(1) + bit_for(2) + bit_for(3) + bit_for(8);
            cr.bool_val = false;
            cr.float_val = 0.0;
        }
        if clicked_connect && selected >= 0 {
            let bit = bit_for(selected);
            if (cr.int_val & bit) == 0 {
                if selected == 5 && cr.float_val < 0.5 {
                    cr.bool_val = true;
                    cr.float_val = 1.0;
                } else {
                    cr.int_val += bit;
                    if selected == 5 { cr.bool_val = false; }
                }
            }
        }
        conn_mask = cr.int_val;
        linear_failed = cr.bool_val;
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    st.selected = selected;
    st.filter = filter;

    let avail_w = kui_ui::clampf(ui.viewport_w - 48.0, 320.0, 796.0);
    let wide = avail_w >= 690.0;
    let panel_w: f32 = if wide { 312.0 } else { kui_ui::clampf(avail_w, 300.0, 400.0) };
    let side = kui_ui::clampf(if wide { avail_w - panel_w - 20.0 } else { avail_w }, 296.0, 396.0);
    let chip_sz = kui_ui::clampf(36.0 + (side - 300.0) * 10.0 / 120.0, 34.0, 44.0);
    let core_sz = kui_ui::clampf(52.0 + (side - 300.0) * 16.0 / 120.0, 50.0, 68.0);
    let outer_r = side * 0.5 - chip_sz * 0.5 - 6.0;
    let inner_r = outer_r * 0.57;
    let cx = side * 0.5;
    let cy = side * 0.5;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let ring_col = p.line.opacity(0.60);
    let active_ring: i64 = if selected >= 0 { slot_ring(selected) } else { -1 };

    pb.add_circle(cx, cy, inner_r, 64);
    pb.stroke_into(dl, 1.0, if active_ring == 0 { kui_ui::mix_color(ring_col, p.bright, 0.35) } else { ring_col });
    pb.reset();
    pb.add_circle(cx, cy, outer_r, 80);
    pb.stroke_into(dl, 1.0, if active_ring == 1 { kui_ui::mix_color(ring_col, p.bright, 0.35) } else { ring_col });

    if selected >= 0 && shell_t > 0.01 {
        let sring = slot_ring(selected);
        let rad = if sring == 0 { inner_r } else { outer_r };
        let ph = if sring == 0 { phase0 } else { phase1 };
        let ang = slot_base_angle(selected) + ph;
        let ca = cos(ang);
        let sa = sin(ang);
        let r_start = core_sz * 0.5 + 6.0;
        let r_end = rad - chip_sz * 0.58 - 4.0;
        if r_end > r_start {
            let x0 = cx + ca * r_start;
            let y0 = cy + sa * r_start;
            let x1 = cx + ca * (r_start + (r_end - r_start) * shell_t);
            let y1 = cy + sa * (r_start + (r_end - r_start) * shell_t);
            pb.reset();
            pb.move_to(kgpui::Point { x: x0, y: y0 });
            pb.line_to(kgpui::Point { x: x1, y: y1 });
            pb.stroke_into(dl, 1.6, p.bright.opacity(shell_t));
        }
    }

    let core_disc = kui_ui::div(ui)
        .absolute()
        .left(cx - core_sz * 0.5)
        .top(cy - core_sz * 0.5)
        .size(core_sz)
        .rounded_full()
        .border_1()
        .border_color(ring_col)
        .bg(p.panel)
        .flex()
        .items_center()
        .justify_center()
        .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 24.0, p.ink));

    var stage = kui_ui::div(ui)
        .id_u64(stage_eid)
        .relative()
        .size(side)
        .flex_none()
        .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).size(side).child(kui_ui::canvas_el(ui, side, side, dl.vertices)))
        .child(core_disc);

    for i in 0..LOGO_COUNT {
        let sring = slot_ring(i);
        let rad = if sring == 0 { inner_r } else { outer_r };
        let ph = if sring == 0 { phase0 } else { phase1 };
        let ang = slot_base_angle(i) + ph;
        let px = cx + cos(ang) * rad;
        let py = cy + sin(ang) * rad;

        let enabled = filter < 0 || logo_cat(i) == filter;
        let opened = selected == i;
        let lifted = enabled && hovered_logo == i;
        let is_conn = (conn_mask & bit_for(i)) != 0;
        let sz_mult: f32 = if opened || lifted { 1.10 } else { 1.0 };
        let sz = chip_sz * sz_mult;
        let leid = kui_ui::eid_index(logo_base, i);

        var chip = kui_ui::div(ui)
            .id_u64(leid)
            .role(kgpui::Role.Button)
            .aria_label(logo_name(i))
            .absolute()
            .left(px - sz * 0.5)
            .top(py - sz * 0.5)
            .size(sz)
            .rounded_full()
            .border_1()
            .border_color(if opened { p.bright } else { p.line })
            .bg(p.panel)
            .opacity(if enabled { 1.0 } else { 0.27 })
            .flex()
            .items_center()
            .justify_center()
            .child(render_logo_mark(ui, i, sz * 0.48, p));

        if enabled { chip = chip.cursor_pointer(); }
        if is_conn {
            chip = chip.child(
                kui_ui::div(ui)
                    .absolute()
                    .right(1.0)
                    .bottom(1.0)
                    .size(9.0)
                    .rounded_full()
                    .border_1()
                    .border_color(p.panel)
                    .bg(p.success),
            );
        }
        stage = stage.child(chip);
    }

    var filter_strip = kui_ui::div(ui)
        .flex()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(4.0);
    for cfi in 0..6 {
        let is_act = filter == (cfi - 1);
        let feid = kui_ui::eid_index(cat_base, cfi);
        let clbl = cat_label(ui, cfi);
        filter_strip = filter_strip.child(
            kui_ui::div(ui)
                .id_u64(feid)
                .role(kgpui::Role.Button)
                .aria_label(clbl)
                .h(30.0)
                .px_pad(12.0)
                .rounded_full()
                .bg(if is_act { p.hover } else { kgpui::transparent_black() })
                .flex()
                .items_center()
                .cursor_pointer()
                .text_size(13.0)
                .font_weight(if is_act { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if is_act || ui.is_hovered(feid) { p.ink } else { p.secondary })
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, clbl)),
        );
    }

    var total_conn: i64 = 0;
    var shown_count: i64 = 0;
    var shown_conn: i64 = 0;
    for ci in 0..LOGO_COUNT {
        let is_c = (conn_mask & bit_for(ci)) != 0;
        if is_c { total_conn += 1; }
        if filter < 0 || logo_cat(ci) == filter {
            shown_count += 1;
            if is_c { shown_conn += 1; }
        }
    }

    var side_panel = kui_ui::div(ui)
        .w(panel_w)
        .flex_none()
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .p(16.0)
        .flex()
        .flex_col()
        .gap(12.0);

    if selected >= 0 {
        let is_conn = (conn_mask & bit_for(selected)) != 0;
        let is_fail = selected == 5 && linear_failed && !is_conn;
        let status_txt = if is_conn {
            kui::tr(ui, "Connected", "已连接")
        } else if is_fail {
            kui::tr(ui, "Connection failed", "连接失败")
        } else {
            kui::tr(ui, "Not connected", "未连接")
        };
        let status_col = if is_conn { p.success } else if is_fail { p.danger } else { p.secondary };
        let btn_txt = if is_fail { kui::tr(ui, "Try again", "重试") } else { kui::tr(ui, "Connect", "连接") };

        let nav_bar = kui_ui::div(ui)
            .flex()
            .items_center()
            .gap(2.0)
            .flex_none()
            .child(
                kui_ui::div(ui)
                    .id_u64(prev_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Previous integration", "上一个集成"))
                    .size(28.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(prev_eid) { p.hover } else { kgpui::transparent_black() })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .text_size(14.0)
                    .text_color(p.secondary)
                    .child(kui_ui::text_el(ui, "‹")),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(next_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Next integration", "下一个集成"))
                    .size(28.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(next_eid) { p.hover } else { kgpui::transparent_black() })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .text_size(14.0)
                    .text_color(p.secondary)
                    .child(kui_ui::text_el(ui, "›")),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(close_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Close", "关闭"))
                    .size(28.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(close_eid) { p.hover } else { kgpui::transparent_black() })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary)),
            );

        var status_row = kui_ui::div(ui)
            .flex()
            .items_center()
            .gap(6.0)
            .text_size(13.0)
            .text_color(status_col);
        if is_conn {
            status_row = status_row.child(kui::glyph_icon(ui, kui::Glyph.Check, 14.0, status_col));
        } else if is_fail {
            status_row = status_row.child(kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, status_col));
        }
        status_row = status_row.child(kui_ui::text_el(ui, status_txt));

        var actions_row = kui_ui::div(ui)
            .flex()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(r_surf)
                    .flex()
                    .items_center()
                    .gap(4.0)
                    .text_size(13.0)
                    .text_color(p.secondary)
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Docs", "文档")))
                    .child(kui::glyph_icon(ui, kui::Glyph.Link, 12.0, p.secondary)),
            );
        if !is_conn {
            actions_row = actions_row.child(
                kui_ui::div(ui)
                    .id_u64(connect_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(btn_txt)
                    .h(30.0)
                    .px_pad(12.0)
                    .rounded(r_surf)
                    .bg(if ui.is_hovered(connect_eid) { kui::primary_hover(p, 0.12) } else { p.bright })
                    .flex()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.inverse)
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, btn_txt)),
            );
        }

        side_panel = side_panel
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex()
                            .items_center()
                            .gap(10.0)
                            .flex_1()
                            .min_w_0()
                            .child(
                                kui_ui::div(ui)
                                    .size(38.0)
                                    .rounded(10.0)
                                    .border_1()
                                    .border_color(p.line)
                                    .bg(p.tray)
                                    .flex()
                                    .items_center()
                                    .justify_center()
                                    .flex_none()
                                    .child(render_logo_mark(ui, selected, 20.0, p)),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w_0()
                                    .flex()
                                    .flex_col()
                                    .child(kui_ui::div(ui).text_size(15.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, logo_name(selected))))
                                    .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, cat_label(ui, logo_cat(selected) + 1)))),
                            ),
                    )
                    .child(nav_bar),
            )
            .child(kui_ui::div(ui).text_size(13.5).text_color(p.secondary).child(kui_ui::text_el(ui, logo_desc(ui, selected))))
            .child(
                kui_ui::div(ui)
                    .pt(12.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(status_row)
                    .child(actions_row),
            );
    } else {
        let heading = if filter < 0 { kui::tr(ui, "Integrations", "集成") } else { cat_label(ui, filter + 1) };
        var sub_buf: u8[>..] = [];
        var tot_buf: u8[>..] = [];
        if ui.chinese {
            format(sub_buf, shown_count, " 项集成，", shown_conn, " 项已连接");
            format(tot_buf, "共 ", LOGO_COUNT, " 项集成，已连接 ", total_conn, " 项");
        } else {
            format(sub_buf, shown_count, " integrations, ", shown_conn, " connected");
            format(tot_buf, total_conn, " of ", LOGO_COUNT, " connected in total");
        }
        side_panel = side_panel
            .items_center()
            .child(kui_ui::div(ui).text_size(16.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, heading)))
            .child(kui_ui::div(ui).text_size(12.5).text_color(p.secondary).child(kui_ui::text_el(ui, sub_buf)))
            .child(
                kui_ui::div(ui)
                    .text_center()
                    .text_size(13.0)
                    .text_color(p.secondary)
                    .child(kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Pick a logo to see what it does and connect it. Arrow keys step through them.",
                            "选择标志查看详情或连接。使用方向键可切换。",
                        ),
                    )),
            )
            .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, tot_buf)));
    }

    var content = kui_ui::div(ui)
        .flex()
        .items_center()
        .justify_center()
        .gap(20.0)
        .child(stage)
        .child(side_panel);
    if wide { content = content.flex_row(); } else { content = content.flex_col(); }

    kui_ui::div(ui)
        .w_full()
        .p(20.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .flex_col()
        .items_center()
        .gap(16.0)
        .child(filter_strip)
        .child(content)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-orbit-logos-demo");
    render(st, ui)
}
