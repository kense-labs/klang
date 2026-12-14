// GlassMenu — A compact frosted glass menu for contextual actions on a colorful surface
// with single-level submenu drill-in, keep-open checkable items, and smooth morph motion.
// Source-to-source pure-K port of KUI registry/src/components/glass_menu.rs
// and apps/story/src/extra_story/inputs.rs.

namespace kui_glass_menu;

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
import primitives.glyph;

struct GlassMenuItem {
    id: const u8[:],
    label: const u8[:],
    has_icon: bool = false,
    icon: kui::Glyph = kui::Glyph.More,
    shortcut: const u8[:] = "",
    checkable: bool = false,
    checked: bool = false,
    disabled: bool = false,
    danger: bool = false,
    keep_open: bool = false,
    has_children: bool = false,
}

struct GlassMenuGroup {
    label: const u8[:] = "",
    start_idx: i64 = 0,
    count: i64 = 0,
}

struct GlassMenuSelected {
    id: const u8[:] = "",
    fired: bool = false,
    has_checked: bool = false,
    checked: bool = false,
}

struct GlassMenu {
    id_str: const u8[:],
    title: const u8[:],
    open: bool = false,
    in_submenu: bool = false,
    favorite: bool = false,
    width: f32 = 256.0,
    submenu_dir: f32 = 1.0,
}

fn new(id: const u8[:] = "glass-actions", title: const u8[:] = "Pool house") -> GlassMenu {
    GlassMenu {
        id_str: id,
        title: title,
        open: false,
        in_submenu: false,
        favorite: false,
        width: 256.0,
        submenu_dir: 1.0,
    }
}

// Crisp architectural Pool House backdrop rendered in pure KGPUI vector geometry.
fn render_pool_house_backdrop(ui: kui_ui::Ui&, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Sunlit warm sky gradient bands
    let sky_h = h * 0.50;
    pb.add_rect(0.0, 0.0, w, sky_h * 0.55);
    pb.fill_into(dl, kui_ui::rgb(0x4b8ec8));
    pb.reset();
    pb.add_rect(0.0, sky_h * 0.50, w, sky_h * 0.55);
    pb.fill_into(dl, kui_ui::rgb(0x88bce2));

    // Distant warm hillside silhouette
    pb.reset();
    pb.move_to(kui_ui::point(0.0, sky_h));
    pb.line_to(kui_ui::point(w * 0.25, sky_h * 0.72));
    pb.line_to(kui_ui::point(w * 0.62, sky_h * 0.80));
    pb.line_to(kui_ui::point(w, sky_h * 0.64));
    pb.line_to(kui_ui::point(w, sky_h + 4.0));
    pb.line_to(kui_ui::point(0.0, sky_h + 4.0));
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x527d6b));

    // Minimalist white plaster pool house facade
    let house_x = w * 0.42;
    let house_y = h * 0.22;
    let house_w = w * 0.50;
    let house_h = h * 0.34;
    pb.reset();
    pb.add_rect(house_x, house_y, house_w, house_h);
    pb.fill_into(dl, kui_ui::rgb(0xf4ede2));

    // Warm cantilevered roof eaves shadow
    pb.reset();
    pb.add_rect(house_x - 14.0, house_y - 10.0, house_w + 26.0, 14.0);
    pb.fill_into(dl, kui_ui::rgb(0xded2c1));

    // Recessed glass pavilion opening with warm interior glow
    pb.reset();
    pb.add_rect(house_x + 26.0, house_y + 24.0, house_w * 0.56, house_h - 24.0);
    pb.fill_into(dl, kui_ui::rgb(0x283842));
    pb.reset();
    pb.add_rect(house_x + 34.0, house_y + 32.0, house_w * 0.36, house_h - 32.0);
    pb.fill_into(dl, kui_ui::rgb(0xd4a46a).opacity(0.65));

    // Travertine pool deck terrace
    let deck_y = h * 0.54;
    pb.reset();
    pb.add_rect(0.0, deck_y, w, h - deck_y);
    pb.fill_into(dl, kui_ui::rgb(0xe8dcc9));

    // Crisp turquoise pool basin
    let pool_x = w * 0.08;
    let pool_y = h * 0.64;
    let pool_w = w * 0.84;
    let pool_h = h * 0.28;
    pb.reset();
    pb.add_rect(pool_x, pool_y, pool_w, pool_h);
    pb.fill_into(dl, kui_ui::rgb(0x1e96a8));

    // Shimmering aqua water ripples & sunlit reflections
    pb.reset();
    pb.add_rect(pool_x + 12.0, pool_y + 10.0, pool_w - 24.0, pool_h * 0.36);
    pb.fill_into(dl, kui_ui::rgb(0x4bc3d4).opacity(0.52));
    pb.reset();
    pb.add_rect(pool_x + pool_w * 0.14, pool_y + pool_h * 0.54, pool_w * 0.42, 6.0);
    pb.fill_into(dl, kui_ui::rgb(0xd2f5f9).opacity(0.45));
    pb.reset();
    pb.add_rect(pool_x + pool_w * 0.46, pool_y + pool_h * 0.72, pool_w * 0.34, 5.0);
    pb.fill_into(dl, kui_ui::rgb(0xd2f5f9).opacity(0.36));

    // Soft terracotta lounge accent
    pb.reset();
    pb.add_rect(w * 0.14, deck_y + 8.0, 56.0, 14.0);
    pb.fill_into(dl, kui_ui::rgb(0xc86d4b));

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(gm: GlassMenu&, ui: kui_ui::Ui&) -> kui_ui::El, GlassMenuSelected {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(gm.id_str);
    let trig_id = kui_ui::eid_child(base, "glass-menu-trigger");
    let panel_id = kui_ui::eid_child(base, "panel");
    let anim_id = kui_ui::eid_child(base, "anim");
    let sub_anim_id = kui_ui::eid_child(base, "sub-anim");

    let copy_id = kui_ui::eid_child(panel_id, "copy");
    let move_id = kui_ui::eid_child(panel_id, "move");
    let fav_id = kui_ui::eid_child(panel_id, "favorite");
    let del_id = kui_ui::eid_child(panel_id, "delete");
    let back_id = kui_ui::eid_child(panel_id, "__back");
    let proj_id = kui_ui::eid_child(panel_id, "projects");
    let arch_id = kui_ui::eid_child(panel_id, "archive");

    var out = GlassMenuSelected {};

    if ui.was_clicked(trig_id) {
        gm.open = !gm.open;
        if !gm.open { gm.in_submenu = false; }
    }
    if gm.open && ui.key_pressed_named("Escape") {
        if gm.in_submenu {
            gm.in_submenu = false;
            gm.submenu_dir = -1.0;
            { let sm .= ui.state_of(sub_anim_id); sm.clock.restart(rm); }
        } else {
            gm.open = false;
        }
    }

    if gm.open {
        if !gm.in_submenu {
            if ui.was_clicked(copy_id) {
                out = GlassMenuSelected { id: "copy", fired: true, has_checked: false, checked: false };
                gm.open = false;
            } else if ui.was_clicked(move_id) || ui.key_pressed_named("Right") {
                gm.in_submenu = true;
                gm.submenu_dir = 1.0;
                { let sm .= ui.state_of(sub_anim_id); sm.clock.restart(rm); }
            } else if ui.was_clicked(fav_id) {
                gm.favorite = !gm.favorite;
                out = GlassMenuSelected { id: "favorite", fired: true, has_checked: true, checked: gm.favorite };
                // keep_open: true — menu stays open
            } else if ui.was_clicked(del_id) {
                out = GlassMenuSelected { id: "delete", fired: true, has_checked: false, checked: false };
                gm.open = false;
            }
        } else {
            if ui.was_clicked(back_id) || ui.key_pressed_named("Left") {
                gm.in_submenu = false;
                gm.submenu_dir = -1.0;
                { let sm .= ui.state_of(sub_anim_id); sm.clock.restart(rm); }
            } else if ui.was_clicked(proj_id) {
                out = GlassMenuSelected { id: "projects", fired: true, has_checked: false, checked: false };
                gm.open = false;
                gm.in_submenu = false;
            } else if ui.was_clicked(arch_id) {
                out = GlassMenuSelected { id: "archive", fired: true, has_checked: false, checked: false };
                gm.open = false;
                gm.in_submenu = false;
            }
        }
    }

    var appear_t: f32 = if gm.open { 1.0 } else { 0.0 };
    var sub_dx: f32 = 0.0;
    var sub_alpha: f32 = 1.0;
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(appear_t);
        }
        if gm.open {
            rs.primary_slide.duration(1.0, 0.28, rm);
        } else {
            rs.primary_slide.duration(0.0, 0.14, rm);
        }
        let a_raw, aa = rs.primary_slide.value(rm);
        appear_t = kui_ui::clamp01(a_raw);
        if aa { anim_active = true; }
    }
    {
        let sm .= ui.state_of(sub_anim_id);
        let age, sa = sm.clock.time(0.22, rm);
        if sa {
            let t = kui_ui::ease(age / 0.22);
            sub_dx = gm.submenu_dir * 18.0 * (1.0 - t);
            sub_alpha = max(0.2, t);
            anim_active = true;
        }
    }
    if anim_active { ui.request_animation_frame(); }

    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(gm.title)
        .expanded(gm.open)
        .tab_index(0)
        .h(40.0).pl(12.0).pr(14.0).flex_none()
        .rounded(r)
        .bg(p.panel.opacity(0.85))
        .hover_bg(p.panel.opacity(0.95))
        .border_1().border_color(p.line.opacity(0.85))
        .shadow_md()
        .flex_row().items_center().gap(8.0)
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, gm.title).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui::glyph_icon(ui, if gm.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .flex_col().items_start()
        .child(trigger);

    if gm.open || appear_t > 0.01 {
        let pw = min(gm.width, max(180.0, ui.viewport_w - 64.0));
        let glass_bg = p.panel.opacity(if ui.dark_mode { 0.84 } else { 0.88 });
        let glass_hover = if ui.dark_mode { kgpui::white().opacity(0.10) } else { kgpui::black().opacity(0.06) };

        var content = kui_ui::div(ui)
            .relative().left(sub_dx)
            .w_full().opacity(sub_alpha)
            .flex_col().gap(2.0);

        if !gm.in_submenu {
            let row_copy = kui_ui::div(ui)
                .id_u64(copy_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Copy", "复制")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Copy", "复制")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());

            let row_move = kui_ui::div(ui)
                .id_u64(move_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Move to", "移动到")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Move to", "移动到")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 14.0, p.secondary));

            var row_fav = kui_ui::div(ui)
                .id_u64(fav_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Favorite", "收藏")).checked(gm.favorite).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Favorite", "收藏")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
            if gm.favorite {
                row_fav = row_fav.child(kui::glyph_icon(ui, kui::Glyph.Check, 14.0, p.ink));
            }

            let row_del = kui_ui::div(ui)
                .id_u64(del_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Delete", "删除")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Delete", "删除")).text_size(13.0).font_medium().text_color(p.danger).whitespace_nowrap());

            content = content
                .child(row_copy)
                .child(row_move)
                .child(row_fav)
                .child(kui_ui::div(ui).w_full().h(1.0).mt(3.0).mb(3.0).bg(p.line.opacity(0.75)))
                .child(row_del);
        } else {
            let row_back = kui_ui::div(ui)
                .id_u64(back_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Move to", "移动到")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().gap(8.0).cursor_pointer().focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Move to", "移动到")).text_size(13.0).font_medium().text_color(p.secondary).whitespace_nowrap());

            let row_proj = kui_ui::div(ui)
                .id_u64(proj_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Projects", "项目")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Projects", "项目")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());

            let row_arch = kui_ui::div(ui)
                .id_u64(arch_id).role(kgpui::Role.MenuItem).aria_label(kui::tr(ui, "Archive", "归档")).tab_index(0)
                .w_full().h(36.0).px_pad(10.0).rounded(max(4.0, r - 2.0)).hover_bg(glass_hover)
                .flex_row().items_center().justify_between().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Archive", "归档")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());

            content = content
                .child(row_back)
                .child(kui_ui::div(ui).w_full().h(1.0).mt(2.0).mb(2.0).bg(p.line.opacity(0.65)))
                .child(row_proj)
                .child(row_arch);
        }

        let panel = kui_ui::div(ui)
            .id_u64(panel_id)
            .role(kgpui::Role.Menu)
            .aria_label(gm.title)
            .w(pw).p(5.0)
            .rounded(r + 2.0)
            .bg(glass_bg)
            .border_1().border_color(kgpui::white().opacity(if ui.dark_mode { 0.16 } else { 0.65 }))
            .shadow_lg()
            .overflow_hidden()
            .opacity(appear_t)
            .child(content);

        let dy = (1.0 - appear_t) * -8.0;
        root = root.child(
            kui_ui::div(ui)
                .overlay()
                .absolute().left(0.0).top(46.0 + dy)
                .child(panel)
        );
    }

    return root, out;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:glass-menu");

    var gm = new("glass-actions", kui::tr(ui, "Pool house", "泳池住宅"));
    var last_code: i64 = 0;
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            gm.open = rs.bool_val;
            gm.in_submenu = (rs.int_val & 1) != 0;
            gm.favorite = (rs.int_val & 2) != 0;
            last_code = (rs.int_val >> 4) & 0xF;
        } else {
            rs.initialized = true;
            rs.bool_val = false;
            rs.int_val = 0;
        }
    }

    let menu_el, ev = gm.render(ui);
    if ev.fired {
        if ev.id == "copy" { last_code = 1; }
        else if ev.id == "projects" { last_code = 2; }
        else if ev.id == "archive" { last_code = 3; }
        else if ev.id == "favorite" { last_code = 4; }
        else if ev.id == "delete" { last_code = 5; }
    }

    {
        let rs .= ui.state_of(sid);
        rs.bool_val = gm.open;
        rs.int_val = (if gm.in_submenu { 1 } else { 0 })
            | (if gm.favorite { 2 } else { 0 })
            | ((last_code & 0xF) << 4);
    }

    let chosen_id: const u8[:] = if last_code == 1 { "copy" }
                                 else if last_code == 2 { "projects" }
                                 else if last_code == 3 { "archive" }
                                 else if last_code == 4 { "favorite" }
                                 else if last_code == 5 { "delete" }
                                 else { "" };
    let note_txt: u8[>..] = if chosen_id.len > 0 {
        str(kui::tr(ui, "Selected", "已选择"), ": ", chosen_id)
    } else {
        str("")
    };

    let stage_w = min(560.0, max(300.0, ui.viewport_w - 48.0));
    let stage_h: f32 = if ui.viewport_w < 460.0 { 320.0 } else { 380.0 };

    kui_ui::div(ui)
        .relative()
        .w(stage_w).max_w(560.0).h(stage_h)
        .rounded(r + 2.0)
        .overflow_hidden()
        .child(
            kui_ui::div(ui).absolute().inset_0()
                .child(render_pool_house_backdrop(ui, stage_w, stage_h))
        )
        .child(
            kui_ui::div(ui)
                .relative().size_full().p(16.0)
                .flex_col().justify_between().items_start()
                .child(menu_el)
                .child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(4.0).rounded(6.0)
                        .bg(if chosen_id.len > 0 { kgpui::black().opacity(0.45) } else { kgpui::transparent_black() })
                        .child(kui_ui::text_el(ui, note_txt).text_size(13.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
        )
}
