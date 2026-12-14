// MegaMenuMorph — Responsive navigation bar with a shared morphing dropdown panel,
// gliding vector caret, multi-group columns, feature highlight card, and compact mobile sheet.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/mega_menu_morph.rs
// and apps/story/src/extra_story/inputs.rs (MegaExample).

namespace kui_mega_menu_morph;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.kense_mark;

let PANEL_PADDING: f32 = 12.0;
let COLUMN_GAP: f32 = 8.0;
let GROUP_WIDTH: f32 = 250.0;
let GROUP_MIN_WIDTH: f32 = 156.0;
let FEATURE_WIDTH: f32 = 216.0;

struct MegaMenuLink {
    id: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
}

struct MegaMenuGroup {
    title: const u8[:],
    count: i64 = 0,
}

struct MegaMenuFeature {
    id: const u8[:],
    title: const u8[:],
    description: const u8[:] = "",
    action: const u8[:] = "",
}

struct MegaMenuSection {
    id: const u8[:],
    label: const u8[:],
    group_count: i64 = 0,
    has_feature: bool = false,
}

struct MegaMenuNavigate {
    id: const u8[:],
}

struct MegaMenuMorph {
    id_str: const u8[:],
    brand: const u8[:] = "Kense",
    brand_id: const u8[:] = "brand",
    compact_below: f32 = 640.0,
    open: i64 = -1,
    previous: i64 = -1,
    compact_open: bool = false,
}

fn mega_link(id: const u8[:], label: const u8[:], desc: const u8[:] = "") -> MegaMenuLink {
    MegaMenuLink { id: id, label: label, description: desc }
}

fn panel_layout(group_count: i64, has_feature: bool, viewport: f32) -> f32, bool {
    let groups: f32 = group_count;
    let feat_w: f32 = if has_feature { FEATURE_WIDTH } else { 0.0 };
    let cols: f32 = groups + (if has_feature { 1.0 } else { 0.0 });
    let fixed = feat_w + max(0.0, cols - 1.0) * COLUMN_GAP + PANEL_PADDING * 2.0 + 2.0;
    let width = min(max(0.0, viewport - 16.0), max(320.0, groups * GROUP_WIDTH + fixed));
    let horizontal = cols > 1.0 && width >= groups * GROUP_MIN_WIDTH + fixed;
    return width, horizontal;
}

fn panel_left(anchor: f32, width: f32, viewport: f32) -> f32 {
    kui_ui::clampf(anchor - width * 0.5, 8.0, max(8.0, viewport - width - 8.0))
}

fn feature_background(p: kui::Paint) -> kgpui::Hsla {
    if kui::theme_global().mode == kui::ThemeMode.Dark { p.tray } else { p.stage }
}

// Gliding triangular pointer caret (exact port of mega_menu_morph.rs lines 1258-1288)
fn build_caret_canvas(ui: kui_ui::Ui&, fill_c: kgpui::Hsla, rim_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(0.0, 7.0));
    pb.line_to(kui_ui::point(6.0, 0.0));
    pb.line_to(kui_ui::point(12.0, 7.0));
    pb.close();
    pb.fill_into(dl, fill_c);

    pb.reset();
    pb.move_to(kui_ui::point(0.0, 7.0));
    pb.line_to(kui_ui::point(6.0, 0.0));
    pb.line_to(kui_ui::point(12.0, 7.0));
    pb.stroke_into(dl, 1.0, rim_c, true);

    kui_ui::canvas_el(ui, 12.0, 7.0, dl.vertices)
}

fn render_link_row(ui: kui_ui::Ui&, eid: u64, link: MegaMenuLink, p: kui::Paint, radius: f32) -> kui_ui::El {
    var col = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(link.label)
        .tab_index(0)
        .w_full()
        .px_pad(12.0)
        .py_pad(8.0)
        .flex_col()
        .gap(2.0)
        .rounded(radius)
        .hover_bg(p.ink.opacity(0.05))
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, link.label).text_size(13.5).font_medium().text_color(p.ink));
    if link.description.len > 0 {
        col = col.child(kui_ui::text_el(ui, link.description).text_size(12.0).line_height(17.0).text_color(p.faint));
    }
    col
}

// Upstream extra_story/inputs.rs MegaExample exact demo:
// Kense brand bar + Products / Resources / About + Start now + gliding caret morphing mega panel
// over the hero canvas ("Build native interfaces with KUI").
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let rm = kui::disabled_motion();

    let sid = kui_ui::eid_hash("demo:mega-menu-morph");
    let anim_eid = kui_ui::eid_child(sid, "morph-anim");
    let pos_eid = kui_ui::eid_child(sid, "morph-pos");
    let brand_eid = kui_ui::eid_child(sid, "mega-brand");
    let primary_eid = kui_ui::eid_child(sid, "mega-primary");
    let toggle_eid = kui_ui::eid_child(sid, "mega-toggle");
    let dest_eid = kui_ui::eid_child(sid, "dest-text");

    // Exact upstream bilingual copy from apps/story/src/extra_story/inputs.rs
    let build_links: MegaMenuLink[3] = [
        mega_link("components", kui::tr(ui, "Components", "组件"), kui::tr(ui, "Explore the interface library", "探索界面组件库")),
        mega_link("themes", kui::tr(ui, "Themes", "主题"), kui::tr(ui, "Adapt colors and appearance", "调整颜色和外观")),
        mega_link("install", kui::tr(ui, "Installation", "安装"), kui::tr(ui, "Add KUI to a Rust project", "将 KUI 加入 Rust 项目")),
    ];
    let target_links: MegaMenuLink[3] = [
        mega_link("desktop", kui::tr(ui, "Desktop", "桌面"), kui::tr(ui, "Build native interfaces", "构建原生界面")),
        mega_link("web", kui::tr(ui, "Web", "网页"), kui::tr(ui, "Run KUI in the browser", "在浏览器运行 KUI")),
        mega_link("accessibility", kui::tr(ui, "Accessibility", "无障碍"), kui::tr(ui, "Support keyboard and focus", "支持键盘和焦点")),
    ];
    let learn_links: MegaMenuLink[2] = [
        mega_link("docs", kui::tr(ui, "Documentation", "文档"), kui::tr(ui, "Start building with KUI", "开始使用 KUI 开发")),
        mega_link("examples", kui::tr(ui, "Examples", "示例"), kui::tr(ui, "See common patterns", "查看常用交互")),
    ];
    let prod_feature = MegaMenuFeature {
        id: "updates",
        title: kui::tr(ui, "What's new", "最新动态"),
        description: kui::tr(ui, "See the latest improvements", "了解最新功能与改进"),
        action: kui::tr(ui, "Read updates", "查看更新"),
    };
    let sections: MegaMenuSection[3] = [
        MegaMenuSection { id: "products", label: kui::tr(ui, "Products", "产品"), group_count: 2, has_feature: true },
        MegaMenuSection { id: "resources", label: kui::tr(ui, "Resources", "资源"), group_count: 1, has_feature: false },
        MegaMenuSection { id: "about", label: kui::tr(ui, "About", "关于"), group_count: 0, has_feature: false },
    ];

    // Load persisted state: open (-1..2), previous (-1..2), compact_open
    var open_idx: i64 = -1;
    var prev_idx: i64 = -1;
    var compact_open = false;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            open_idx = (st.int_val & 7) - 1;
            prev_idx = ((st.int_val >> 3) & 7) - 1;
            compact_open = st.bool_val;
        }
    }

    let stage_w = min(720.0, max(320.0, ui.viewport_w - 32.0));
    let narrow = stage_w < 400.0;
    let compact = stage_w < 640.0;

    // Handle keyboard Escape
    if ui.key_pressed_named("Escape") {
        if open_idx >= 0 { prev_idx = open_idx; open_idx = -1; }
        compact_open = false;
    }

    // Handle bar actions
    if ui.was_clicked(brand_eid) {
        ui.write_text_state(dest_eid, "brand");
        if open_idx >= 0 { prev_idx = open_idx; open_idx = -1; }
        compact_open = false;
    }
    if ui.was_clicked(primary_eid) {
        ui.write_text_state(dest_eid, "start");
        if open_idx >= 0 { prev_idx = open_idx; open_idx = -1; }
        compact_open = false;
    }
    if compact && ui.was_clicked(toggle_eid) {
        compact_open = !compact_open;
        if !compact_open { open_idx = -1; }
    }

    // Handle section trigger clicks (desktop & mobile)
    for i in 0..3 {
        let tid = kui_ui::eid_child(sid, str("sec-", i));
        let mtid = kui_ui::eid_child(sid, str("msec-", i));
        if ui.was_clicked(tid) || ui.was_clicked(mtid) {
            if sections[i].group_count == 0 && !sections[i].has_feature {
                ui.write_text_state(dest_eid, sections[i].id);
                if open_idx >= 0 { prev_idx = open_idx; open_idx = -1; }
                compact_open = false;
            } else if open_idx == i {
                prev_idx = open_idx;
                open_idx = -1;
            } else {
                prev_idx = open_idx;
                open_idx = i;
            }
        }
    }

    // Handle panel link clicks
    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_child(sid, str("lnk-", build_links[i].id))) {
            ui.write_text_state(dest_eid, build_links[i].id);
            prev_idx = open_idx; open_idx = -1; compact_open = false;
        }
        if ui.was_clicked(kui_ui::eid_child(sid, str("lnk-", target_links[i].id))) {
            ui.write_text_state(dest_eid, target_links[i].id);
            prev_idx = open_idx; open_idx = -1; compact_open = false;
        }
    }
    for i in 0..2 {
        if ui.was_clicked(kui_ui::eid_child(sid, str("lnk-", learn_links[i].id))) {
            ui.write_text_state(dest_eid, learn_links[i].id);
            prev_idx = open_idx; open_idx = -1; compact_open = false;
        }
    }
    if ui.was_clicked(kui_ui::eid_child(sid, "lnk-updates")) {
        ui.write_text_state(dest_eid, prod_feature.id);
        prev_idx = open_idx; open_idx = -1; compact_open = false;
    }

    // Save state
    {
        let st .= ui.state_of(sid);
        st.initialized = true;
        st.int_val = ((open_idx + 1) & 7) | (((prev_idx + 1) & 7) << 3);
        st.bool_val = compact_open;
    }

    // Animate presence, panel width/height, panel left, and gliding caret
    let active_sec = if open_idx >= 0 { open_idx } else { prev_idx };
    var pres_val: f32 = if open_idx >= 0 { 1.0 } else { 0.0 };
    var target_w: f32 = 340.0;
    var target_h: f32 = 180.0;
    var is_horiz = true;
    var anchor_x: f32 = stage_w * 0.42;

    if active_sec >= 0 && active_sec < 2 {
        let tw, hz = panel_layout(sections[active_sec].group_count, sections[active_sec].has_feature, stage_w);
        target_w = tw;
        is_horiz = hz;
        target_h = if active_sec == 0 { if hz { 248.0 } else { 310.0 } } else { 188.0 };
        let trig_b = ui.bounds_of(kui_ui::eid_child(sid, str("sec-", active_sec)));
        let root_b = ui.bounds_of(kui_ui::eid_child(sid, "mega-menu"));
        if trig_b.size.width > 1.0 && root_b.size.width > 1.0 {
            anchor_x = (trig_b.origin.x - root_b.origin.x) + trig_b.size.width * 0.5;
        } else {
            anchor_x = if active_sec == 0 { stage_w * 0.40 } else { stage_w * 0.54 };
        }
    }
    let target_left = panel_left(anchor_x, target_w, stage_w);

    var cur_w: f32 = target_w;
    var cur_h: f32 = target_h;
    var cur_left: f32 = target_left;
    var cur_caret: f32 = anchor_x;
    var anim_active = false;
    {
        let ast .= ui.state_of(anim_eid);
        if !ast.initialized {
            ast.initialized = true;
            ast.hover_slide.reset(pres_val);
            ast.primary_slide.reset(target_w);
            ast.secondary_slide.reset(target_h);
        } else {
            ast.hover_slide.duration(if open_idx >= 0 { 1.0 } else { 0.0 }, if open_idx >= 0 { 0.24 } else { 0.18 }, rm);
            if open_idx >= 0 {
                ast.primary_slide.duration(target_w, 0.25, rm);
                ast.secondary_slide.duration(target_h, 0.25, rm);
            }
        }
        let pv, pa = ast.hover_slide.value(rm);
        let wv, wa = ast.primary_slide.value(rm);
        let hv, ha = ast.secondary_slide.value(rm);
        pres_val = kui_ui::clamp01(pv);
        cur_w = min(max(0.0, stage_w - 16.0), max(240.0, wv));
        cur_h = max(64.0, hv);
        if pa || wa || ha { anim_active = true; }
    }
    {
        let pst .= ui.state_of(pos_eid);
        if !pst.initialized {
            pst.initialized = true;
            pst.primary_slide.reset(target_left);
            pst.secondary_slide.reset(anchor_x);
        } else if open_idx >= 0 {
            pst.primary_slide.duration(target_left, 0.25, rm);
            pst.secondary_slide.duration(anchor_x, 0.25, rm);
        }
        let lv, la = pst.primary_slide.value(rm);
        let cv, ca = pst.secondary_slide.value(rm);
        cur_left = kui_ui::clampf(lv, 8.0, max(8.0, stage_w - cur_w - 8.0));
        cur_caret = cv;
        if la || ca { anim_active = true; }
    }
    if anim_active { ui.request_animation_frame(); }

    // Top Navigation Bar (60px)
    let start_lbl = kui::tr(ui, "Start now", "开始使用");
    var bar = kui_ui::div(ui)
        .w_full()
        .h(60.0)
        .pl(16.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .border_b_1()
        .border_color(p.line)
        .bg(p.panel)
        .rounded_tl(radius)
        .rounded_tr(radius)
        .child(
            kui_ui::div(ui)
                .id_u64(brand_eid)
                .role(kgpui::Role.Button)
                .aria_label("Kense")
                .tab_index(0)
                .h(36.0)
                .px_pad(6.0)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(8.0)
                .rounded(radius)
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(kui::kense_mark(ui, 18.0, p.panel.l < 0.5))
                .child(kui_ui::text_el(ui, "Kense").text_size(15.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    let primary_btn = kui_ui::div(ui)
        .id_u64(primary_eid)
        .role(kgpui::Role.Button)
        .aria_label(start_lbl)
        .tab_index(0)
        .h(34.0)
        .px_pad(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .bg(p.bright)
        .hover_bg(kui::primary_hover(p, 0.12))
        .cursor_pointer()
        .child(kui_ui::text_el(ui, start_lbl).text_size(13.5).font_medium().text_color(p.inverse).whitespace_nowrap());

    if compact {
        let toggle_lbl = if compact_open { kui::tr(ui, "Close menu", "关闭菜单") } else { kui::tr(ui, "Open menu", "打开菜单") };
        bar = bar.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(primary_btn)
                .child(
                    kui_ui::div(ui)
                        .id_u64(toggle_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(toggle_lbl)
                        .expanded(compact_open)
                        .tab_index(0)
                        .size(36.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .rounded(radius)
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .child(kui::glyph_icon(ui, if compact_open { kui::Glyph.Close } else { kui::Glyph.Menu }, 16.0, p.ink))
                )
        );
    } else {
        var triggers = kui_ui::div(ui).flex_row().items_center().gap(2.0);
        for i in 0..3 {
            let sec = sections[i];
            let has_menu = sec.group_count > 0 || sec.has_feature;
            let is_open = open_idx == i;
            let tid = kui_ui::eid_child(sid, str("sec-", i));
            var tb = kui_ui::div(ui)
                .id_u64(tid)
                .role(kgpui::Role.Button)
                .aria_label(sec.label)
                .expanded(is_open)
                .tab_index(0)
                .h(36.0)
                .pl(12.0)
                .pr(if has_menu { 9.0 } else { 12.0 })
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .rounded_full()
                .bg(if is_open { p.ink.opacity(0.055) } else { kgpui::transparent_black() })
                .hover_bg(p.ink.opacity(0.055))
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, sec.label).text_size(14.0).font_medium().text_color(if is_open { p.ink } else { p.secondary }).whitespace_nowrap());
            if has_menu {
                tb = tb.child(kui::glyph_icon(ui, if is_open { kui::Glyph.Up } else { kui::Glyph.Down }, 13.0, if is_open { p.ink } else { p.secondary }));
            }
            triggers = triggers.child(tb);
        }
        bar = bar.child(triggers).child(primary_btn);
    }

    // Build MegaMenuMorph root
    var menu_root = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "mega-menu"))
        .role(kgpui::Role.Navigation)
        .aria_label(kui::tr(ui, "Main navigation", "主导航"))
        .relative()
        .w_full()
        .child(bar);

    // Compact mobile accordion sheet
    if compact && compact_open {
        var sheet = kui_ui::div(ui)
            .w_full()
            .max_h(340.0)
            .overflow_y_scroll()
            .px_pad(10.0)
            .py_pad(8.0)
            .flex_col()
            .gap(4.0)
            .rounded_bl(radius)
            .rounded_br(radius)
            .bg(p.panel)
            .border_b_1()
            .border_color(p.line);

        for i in 0..3 {
            let sec = sections[i];
            let has_ch = sec.group_count > 0 || sec.has_feature;
            let is_o = open_idx == i;
            var row_b = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, str("msec-", i)))
                .role(kgpui::Role.Button)
                .aria_label(sec.label)
                .expanded(is_o)
                .w_full()
                .h(42.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .rounded(radius)
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, sec.label).text_size(15.0).font_medium().text_color(p.ink));
            if has_ch {
                row_b = row_b.child(kui::glyph_icon(ui, if is_o { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.secondary));
            }
            sheet = sheet.child(row_b);
            if is_o && i == 0 {
                sheet = sheet.child(kui_ui::text_el(ui, kui::tr(ui, "Build", "开发")).px_pad(12.0).text_size(11.5).text_color(p.faint));
                for k in 0..3 { sheet = sheet.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", build_links[k].id)), build_links[k], p, radius)); }
                sheet = sheet.child(kui_ui::text_el(ui, kui::tr(ui, "Targets", "运行平台")).px_pad(12.0).text_size(11.5).text_color(p.faint));
                for k in 0..3 { sheet = sheet.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", target_links[k].id)), target_links[k], p, radius)); }
            } else if is_o && i == 1 {
                sheet = sheet.child(kui_ui::text_el(ui, kui::tr(ui, "Learn", "学习")).px_pad(12.0).text_size(11.5).text_color(p.faint));
                for k in 0..2 { sheet = sheet.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", learn_links[k].id)), learn_links[k], p, radius)); }
            }
        }
        menu_root = menu_root.child(sheet);
    }

    // Desktop floating morphing mega panel + gliding caret
    if !compact && pres_val > 0.01 && (active_sec == 0 || active_sec == 1) {
        let feat_bg = feature_background(p);
        var panel_body = kui_ui::div(ui)
            .w_full()
            .p(PANEL_PADDING)
            .gap(COLUMN_GAP);
        if is_horiz {
            panel_body = panel_body.flex_row().items_start();
        } else {
            panel_body = panel_body.flex_col();
        }

        if active_sec == 0 {
            var g1 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Build", "开发")).px_pad(12.0).pt(4.0).pb(2.0).text_size(12.0).text_color(p.faint));
            for k in 0..3 { g1 = g1.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", build_links[k].id)), build_links[k], p, radius)); }

            var g2 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Targets", "运行平台")).px_pad(12.0).pt(4.0).pb(2.0).text_size(12.0).text_color(p.faint));
            for k in 0..3 { g2 = g2.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", target_links[k].id)), target_links[k], p, radius)); }

            var feat_card = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "lnk-updates"))
                .role(kgpui::Role.Button)
                .aria_label(prod_feature.title)
                .tab_index(0)
                .p(14.0)
                .flex_col()
                .gap(6.0)
                .rounded(radius)
                .bg(feat_bg)
                .hover_bg(feat_bg.blend(p.ink.opacity(0.05)))
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, prod_feature.title).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, prod_feature.description).text_size(12.0).line_height(17.0).text_color(p.secondary))
                .child(
                    kui_ui::div(ui).pt(8.0).flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, prod_feature.action).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 12.0, p.ink))
                );
            if is_horiz { feat_card = feat_card.w(FEATURE_WIDTH).flex_none(); } else { feat_card = feat_card.w_full(); }
            panel_body = panel_body.child(g1).child(g2).child(feat_card);
        } else {
            var g1 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Learn", "学习")).px_pad(12.0).pt(4.0).pb(2.0).text_size(12.0).text_color(p.faint));
            for k in 0..2 { g1 = g1.child(render_link_row(ui, kui_ui::eid_child(sid, str("lnk-", learn_links[k].id)), learn_links[k], p, radius)); }
            panel_body = panel_body.child(g1);
        }

        let panel_sh = kui_ui::box_shadow(kgpui::black().opacity(if dark { 0.30 } else { 0.10 }), kui_ui::point(0.0, 10.0), 26.0);
        let caret_left = kui_ui::clampf(cur_caret, cur_left + 12.0, max(cur_left + 12.0, cur_left + cur_w - 12.0)) - 6.0;

        menu_root = menu_root
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(sid, "mega-panel"))
                    .absolute()
                    .top(60.0)
                    .left(cur_left)
                    .w(cur_w)
                    .h(cur_h)
                    .overflow_hidden()
                    .rounded(radius)
                    .border_1()
                    .border_color(p.line)
                    .bg(p.panel)
                    .shadow(panel_sh)
                    .opacity(pres_val)
                    .child(panel_body)
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(54.0)
                    .left(caret_left)
                    .w(12.0)
                    .h(7.0)
                    .child(build_caret_canvas(ui, p.panel.opacity(pres_val), p.line.opacity(pres_val)))
            );
    }

    // Build MegaExample stage card with hero headline + live destination status
    let saved_dest = ui.read_text_state(dest_eid, "");
    var status_buf: u8[>..] = [];
    if saved_dest.len == 0 {
        status_buf.append(kui::tr(ui, "Choose a destination from the navigation", "从导航中选择一个目的地"));
    } else {
        status_buf.append(kui::tr(ui, "Selected destination", "已选择目的地"));
        status_buf.append(": ");
        status_buf.append(saved_dest);
    }

    let stage_h = min(460.0, max(380.0, ui.viewport_h - 32.0));
    let stage = kui_ui::div(ui)
        .relative()
        .w(stage_w)
        .h(stage_h)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(108.0)
                .left(if narrow { 20.0 } else { 28.0 })
                .right(if narrow { 20.0 } else { 28.0 })
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Build native interfaces with KUI", "用 KUI 构建原生界面"))
                        .max_w(380.0)
                        .text_size(if narrow { 24.0 } else { 30.0 })
                        .line_height(if narrow { 30.0 } else { 36.0 })
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "One toolkit for responsive desktop and web applications.", "一套工具，构建适应不同屏幕的桌面与网页应用。"))
                        .text_size(14.0)
                        .text_color(p.secondary)
                )
                .child(
                    kui_ui::text_el(ui, status_buf)
                        .id_u64(kui_ui::eid_child(sid, "mega-demo-destination"))
                        .role(kgpui::Role.Status)
                        .text_size(13.0)
                        .text_color(p.faint)
                )
        )
        .child(menu_root);

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(stage)
}
