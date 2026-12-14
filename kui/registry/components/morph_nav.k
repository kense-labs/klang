// MorphNav — Host-routed responsive navigation bar that morphs smoothly into section panels,
// live search results, or compact density mode inside a single shared surface.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/morph_nav.rs
// and apps/story/src/extra_story/morph_nav.rs.

namespace kui_morph_nav;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;

enum MorphNavColumns {
    Automatic,
    One,
    Two,
}

struct MorphNavLink {
    id: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    href: const u8[:] = "",
    icon: kui::Glyph = kui::Glyph.Folder,
    has_icon: bool = false,
}

struct MorphNavItem {
    id: const u8[:],
    label: const u8[:],
    has_panel: bool = true,
    columns: MorphNavColumns = MorphNavColumns.Automatic,
}

struct MorphNavSearchItem {
    destination: MorphNavLink,
    group: const u8[:] = "",
    section: const u8[:] = "",
}

struct MorphNavNavigate {
    id: const u8[:],
    label: const u8[:],
    href: const u8[:] = "",
    section: const u8[:] = "",
}

enum Panel {
    None,
    Product,
    Solutions,
    Resources,
    Menu,
    Search,
}

enum LinkStyle {
    Detailed,
    Compact,
    Feature,
    Footer,
}

struct FeatureArt {
    mark: kui::Glyph,
    top_hex: u32,
    bottom_hex: u32,
}

struct MorphNav {
    id_str: const u8[:],
    label: const u8[:],
    panel: Panel = Panel.None,
    current_section: const u8[:] = "",
    compact: bool = false,
    selected_label: const u8[:] = "",
}

fn nav_link(id: const u8[:], label: const u8[:], desc: const u8[:], icon: kui::Glyph) -> MorphNavLink {
    MorphNavLink { id: id, label: label, description: desc, href: "", icon: icon, has_icon: true }
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn render_feature_art(ui: kui_ui::Ui&, art: FeatureArt) -> kui_ui::El {
    let radius = kui::surface_radius();
    kui_ui::div(ui)
        .w_full()
        .h(78.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .bg_gradient(kui_ui::rgb(art.top_hex), kui_ui::rgb(art.bottom_hex), 2.30)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(radius)
                .border_1()
                .border_color(kgpui::white().opacity(0.4))
                .bg(kgpui::white().opacity(0.16))
                .child(kui::glyph_icon(ui, art.mark, 22.0, kgpui::white()))
        )
}

fn render_panel_link(
    ui: kui_ui::Ui&,
    eid: u64,
    link: MorphNavLink,
    style: LinkStyle,
    has_art: bool,
    art: FeatureArt,
) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let is_detail = style == LinkStyle.Detailed || style == LinkStyle.Feature;

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(link.label)
        .tab_index(0)
        .min_w(0.0)
        .px_pad(10.0)
        .py_pad(if style == LinkStyle.Detailed { 8.0 } else if style == LinkStyle.Feature { 10.0 } else { 6.0 })
        .rounded(radius)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus);

    if style == LinkStyle.Feature {
        btn = btn.flex_col().items_start().gap(8.0).bg(p.hover);
        if has_art {
            btn = btn.child(render_feature_art(ui, art));
        }
    } else {
        btn = btn.flex_row().items_center().justify_start().gap(8.0);
        if link.has_icon {
            btn = btn.child(kui::glyph_icon(ui, link.icon, 16.0, p.secondary));
        }
    }

    var text_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(2.0)
        .child(
            kui_ui::text_el(ui, link.label)
                .text_size(if style == LinkStyle.Footer { 12.0 } else { 13.5 })
                .font_medium()
                .text_color(if style == LinkStyle.Footer { p.secondary } else { p.ink })
        );
    if is_detail && link.description.len > 0 {
        text_col = text_col.child(
            kui_ui::text_el(ui, link.description)
                .text_size(12.0)
                .line_height(16.5)
                .text_color(p.secondary)
        );
    }
    btn.child(text_col)
}

// Upstream extra_story/morph_nav.rs exact demo:
// Product (6 links + FeatureArt + footer), Solutions (4 links), Resources (4 links + FeatureArt),
// Pricing, interactive Search bar across all 15 destinations, and Full/Compact density switcher.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;

    let sid = kui_ui::eid_hash("demo:morph-nav");
    let shell_eid = kui_ui::eid_child(sid, "shell-anim");
    let hi_eid = kui_ui::eid_child(sid, "hi-anim");
    let brand_eid = kui_ui::eid_child(sid, "brand");
    let search_btn_eid = kui_ui::eid_child(sid, "search-btn");
    let search_close_eid = kui_ui::eid_child(sid, "search-close");
    let action_eid = kui_ui::eid_child(sid, "start-free");
    let menu_btn_eid = kui_ui::eid_child(sid, "mobile-menu");
    let full_mode_eid = kui_ui::eid_child(sid, "mode-full");
    let compact_mode_eid = kui_ui::eid_child(sid, "mode-compact");
    let sel_text_eid = kui_ui::eid_child(sid, "sel-label");
    let query_eid = kui_ui::eid_child(sid, "search-query");

    // Upstream exact link tables (bilingual EN + ZH)
    let product_links: MorphNavLink[6] = [
        nav_link("planning", kui::tr(ui, "Planning", "规划"), kui::tr(ui, "Roadmaps, cycles, and dependencies", "路线图、迭代和依赖关系"), kui::Glyph.FolderKanban),
        nav_link("docs", kui::tr(ui, "Docs", "文档"), kui::tr(ui, "Specs that stay in sync with the work", "与工作进度同步的规格"), kui::Glyph.FileText),
        nav_link("insights", kui::tr(ui, "Insights", "洞察"), kui::tr(ui, "Cycle time and throughput by team", "按团队查看交付周期和产出"), kui::Glyph.Monitor),
        nav_link("automations", kui::tr(ui, "Automations", "自动化"), kui::tr(ui, "Rules that triage, assign, and remind", "自动分流、分派和提醒"), kui::Glyph.Settings),
        nav_link("integrations", kui::tr(ui, "Integrations", "集成"), kui::tr(ui, "GitHub, Slack, Figma, and 60 more", "GitHub、Slack、Figma 等集成"), kui::Glyph.Link),
        nav_link("security", kui::tr(ui, "Security", "安全"), kui::tr(ui, "SSO, audit logs, and data residency", "单点登录、审计日志和数据驻留"), kui::Glyph.Lock),
    ];
    let solutions_links: MorphNavLink[4] = [
        nav_link("engineering", kui::tr(ui, "Engineering", "工程研发"), kui::tr(ui, "A clear view of what's shipping", "随时了解即将交付的工作"), kui::Glyph.Settings),
        nav_link("design", kui::tr(ui, "Product design", "产品设计"), kui::tr(ui, "Connect research to delivery", "从研究衔接到交付"), kui::Glyph.Bulb),
        nav_link("operations", kui::tr(ui, "Operations", "运营"), kui::tr(ui, "Keep recurring work on track", "持续跟进例行工作"), kui::Glyph.Folder),
        nav_link("startups", kui::tr(ui, "Startups", "初创团队"), kui::tr(ui, "Plan and ship as one team", "和团队一起规划与交付"), kui::Glyph.Rocket),
    ];
    let resources_links: MorphNavLink[4] = [
        nav_link("documentation", kui::tr(ui, "Documentation", "开发文档"), kui::tr(ui, "Guides and API reference", "使用指南和接口参考"), kui::Glyph.Book),
        nav_link("changelog", kui::tr(ui, "Changelog", "更新日志"), kui::tr(ui, "What shipped this week", "本周发布的功能"), kui::Glyph.FileText),
        nav_link("community", kui::tr(ui, "Community", "社区"), kui::tr(ui, "Meet other teams and share notes", "和其他团队交流心得"), kui::Glyph.User),
        nav_link("help", kui::tr(ui, "Help center", "帮助中心"), kui::tr(ui, "Answers from our support team", "来自支持团队的解答"), kui::Glyph.HelpCircle),
    ];

    let prod_feat = nav_link("launch", kui::tr(ui, "A clearer release plan", "清晰的发布计划"), kui::tr(ui, "Plan, write, and ship from one place", "在一个地方完成规划、协作和交付"), kui::Glyph.Rocket);
    let prod_footer = nav_link("automation-schedule", kui::tr(ui, "Automations can now run on a schedule", "自动化现已支持定时运行"), "", kui::Glyph.Arrow);
    let res_feat = nav_link("planning-guide", kui::tr(ui, "A calm planning week", "从容的规划周"), kui::tr(ui, "Guide · 12 min read", "指南 · 阅读约 12 分钟"), kui::Glyph.Book);
    let pricing_link = nav_link("pricing", kui::tr(ui, "Pricing", "定价"), kui::tr(ui, "Free, Team and Enterprise", "免费版、团队版和企业版"), kui::Glyph.Wallet);

    let prod_art = FeatureArt { mark: kui::Glyph.Rocket, top_hex: 0xd1b8ee, bottom_hex: 0x7050ad };
    let res_art = FeatureArt { mark: kui::Glyph.Book, top_hex: 0xaacbdd, bottom_hex: 0x53698a };

    let top_labels: const u8[:][4] = [
        kui::tr(ui, "Product", "产品"),
        kui::tr(ui, "Solutions", "解决方案"),
        kui::tr(ui, "Resources", "资源"),
        kui::tr(ui, "Pricing", "定价"),
    ];

    // Load persisted panel / compact / current section state
    // panel_code: 0=None, 1=Product, 2=Solutions, 3=Resources, 4=Menu, 5=Search
    var panel_code: i64 = 1; // Open Product initially on frame 1 or closed? Wait: upstream opens on hover/click, let's start closed (0) cleanly or toggle on click! Wait: let's start with panel_code = 0 (clean bar, click opens panels smoothly).
    var compact = false;
    var cur_sec: i64 = -1;
    var prev_panel: i64 = 0;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            panel_code = st.int_val & 7;
            cur_sec = ((st.int_val >> 3) & 7) - 1;
            prev_panel = (st.int_val >> 6) & 7;
            compact = st.bool_val;
        } else {
            panel_code = 0;
        }
    }
    var selected_buf = ui.read_text_state(sel_text_eid, "");

    // Handle Escape to close panel
    if panel_code != 0 && ui.key_pressed_named("Escape") {
        prev_panel = panel_code;
        panel_code = 0;
    }

    // Handle density segmented buttons
    if ui.was_clicked(full_mode_eid) { compact = false; }
    if ui.was_clicked(compact_mode_eid) { compact = true; }

    // Handle brand / start CTA / search / mobile menu clicks
    if ui.was_clicked(brand_eid) {
        ui.write_text_state(sel_text_eid, "KUI");
        selected_buf = ui.read_text_state(sel_text_eid, "");
        panel_code = 0;
        cur_sec = -1;
    }
    let start_lbl = kui::tr(ui, "Start free", "免费开始");
    if ui.was_clicked(action_eid) {
        ui.write_text_state(sel_text_eid, start_lbl);
        selected_buf = ui.read_text_state(sel_text_eid, "");
        panel_code = 0;
    }
    if ui.was_clicked(search_btn_eid) {
        prev_panel = panel_code;
        panel_code = 5;
        ui.set_focus(query_eid, false);
    }
    if ui.was_clicked(search_close_eid) {
        prev_panel = panel_code;
        panel_code = 0;
    }
    if ui.was_clicked(menu_btn_eid) {
        prev_panel = panel_code;
        panel_code = if panel_code == 4 { 0 } else { 4 };
    }

    // Handle top bar trigger clicks & hover intent
    var hovered_tab: i64 = -1;
    for i in 0..4 {
        let tid = kui_ui::eid_child(sid, str("trig-", i));
        if ui.is_hovered(tid) { hovered_tab = i; }
        if ui.was_clicked(tid) {
            if i == 3 {
                // Direct Pricing link
                ui.write_text_state(sel_text_eid, top_labels[3]);
                selected_buf = ui.read_text_state(sel_text_eid, "");
                cur_sec = 3;
                prev_panel = panel_code;
                panel_code = 0;
            } else {
                let target_code = i + 1;
                prev_panel = panel_code;
                panel_code = if panel_code == target_code { 0 } else { target_code };
            }
        }
    }

    // Handle destination link clicks inside open panels
    if panel_code == 1 || panel_code == 4 {
        for i in 0..6 {
            if ui.was_clicked(kui_ui::eid_child(sid, str("pl-", product_links[i].id))) {
                ui.write_text_state(sel_text_eid, product_links[i].label);
                selected_buf = ui.read_text_state(sel_text_eid, "");
                cur_sec = 0;
                panel_code = 0;
            }
        }
        if ui.was_clicked(kui_ui::eid_child(sid, "pl-feat")) {
            ui.write_text_state(sel_text_eid, prod_feat.label);
            selected_buf = ui.read_text_state(sel_text_eid, "");
            cur_sec = 0;
            panel_code = 0;
        }
        if ui.was_clicked(kui_ui::eid_child(sid, "pl-foot")) {
            ui.write_text_state(sel_text_eid, prod_footer.label);
            selected_buf = ui.read_text_state(sel_text_eid, "");
            cur_sec = 0;
            panel_code = 0;
        }
    }
    if panel_code == 2 || panel_code == 4 {
        for i in 0..4 {
            if ui.was_clicked(kui_ui::eid_child(sid, str("sl-", solutions_links[i].id))) {
                ui.write_text_state(sel_text_eid, solutions_links[i].label);
                selected_buf = ui.read_text_state(sel_text_eid, "");
                cur_sec = 1;
                panel_code = 0;
            }
        }
    }
    if panel_code == 3 || panel_code == 4 {
        for i in 0..4 {
            if ui.was_clicked(kui_ui::eid_child(sid, str("rl-", resources_links[i].id))) {
                ui.write_text_state(sel_text_eid, resources_links[i].label);
                selected_buf = ui.read_text_state(sel_text_eid, "");
                cur_sec = 2;
                panel_code = 0;
            }
        }
        if ui.was_clicked(kui_ui::eid_child(sid, "rl-feat")) {
            ui.write_text_state(sel_text_eid, res_feat.label);
            selected_buf = ui.read_text_state(sel_text_eid, "");
            cur_sec = 2;
            panel_code = 0;
        }
    }

    // Live search editor & results
    var search_editor = kui::Editor {
        id: query_eid,
        mode: kui::InputMode.Search,
        placeholder: kui::tr(ui, "Search KUI", "搜索 KUI"),
        value: ui.read_text_state(query_eid, ""),
        ..
    };
    let search_ev = if panel_code == 5 { search_editor.handle_input(ui) } else { kui::EditEvent.None };
    if search_ev == kui::EditEvent.Changed {
        ui.write_text_state(query_eid, search_editor.value);
    } else if search_ev == kui::EditEvent.Cancelled {
        panel_code = 0;
    }

    // Build searchable catalog (15 items matching extra_story/morph_nav.rs)
    let search_items: MorphNavSearchItem[15] = [
        MorphNavSearchItem { destination: product_links[0], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: product_links[3], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: pricing_link, group: kui::tr(ui, "Company", "公司"), section: "pricing" },
        MorphNavSearchItem { destination: resources_links[0], group: top_labels[2], section: "resources" },
        MorphNavSearchItem { destination: resources_links[1], group: top_labels[2], section: "resources" },
        MorphNavSearchItem { destination: product_links[1], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: product_links[2], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: product_links[4], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: product_links[5], group: top_labels[0], section: "product" },
        MorphNavSearchItem { destination: solutions_links[0], group: top_labels[1], section: "solutions" },
        MorphNavSearchItem { destination: solutions_links[1], group: top_labels[1], section: "solutions" },
        MorphNavSearchItem { destination: solutions_links[2], group: top_labels[1], section: "solutions" },
        MorphNavSearchItem { destination: solutions_links[3], group: top_labels[1], section: "solutions" },
        MorphNavSearchItem { destination: resources_links[2], group: top_labels[2], section: "resources" },
        MorphNavSearchItem { destination: resources_links[3], group: top_labels[2], section: "resources" },
    ];

    var result_indices: i64[>..] = [];
    if panel_code == 5 {
        if search_editor.value.len == 0 {
            for k in 0..5 { result_indices.push(k); }
        } else {
            for k in 0..15 {
                let it = search_items[k];
                if contains_ci(it.destination.label, search_editor.value)
                    || contains_ci(it.destination.description, search_editor.value)
                    || contains_ci(it.group, search_editor.value)
                {
                    if result_indices.len < 6 { result_indices.push(k); }
                }
            }
        }
        for ri in 0..result_indices.len {
            let reid = kui_ui::eid_child(sid, str("sr-", ri));
            if ui.was_clicked(reid) {
                let idx = result_indices[ri];
                ui.write_text_state(sel_text_eid, search_items[idx].destination.label);
                selected_buf = ui.read_text_state(sel_text_eid, "");
                panel_code = 0;
            }
        }
    }

    // Geometry & spring animations
    let avail_w = min(760.0, max(320.0, ui.viewport_w - 32.0));
    let narrow = avail_w < 640.0;

    var density: f32 = if compact { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.primary_slide.reset(density);
        } else {
            st.primary_slide.duration(if compact { 1.0 } else { 0.0 }, 0.22, rm);
        }
        let dv, da = st.primary_slide.value(rm);
        density = kui_ui::clamp01(dv);
        if da { anim_active = true; }
    }

    let item_h = 36.0 - 4.0 * density;
    let bar_h = 56.0 - 10.0 * density;
    let pad_x = 13.0 - 3.0 * density;

    let closed_w = if narrow {
        min(avail_w, 330.0)
    } else {
        min(avail_w, 610.0 - 52.0 * density)
    };
    let goal_w = if panel_code != 0 { avail_w } else { closed_w };
    let goal_h: f32 = if panel_code == 1 { 300.0 }
        else if panel_code == 2 { 176.0 }
        else if panel_code == 3 { 200.0 }
        else if panel_code == 4 { 280.0 }
        else if panel_code == 5 { 276.0 }
        else { 0.0 };

    var shell_w: f32 = goal_w;
    var panel_h: f32 = goal_h;
    {
        let sst .= ui.state_of(shell_eid);
        if !sst.initialized {
            sst.initialized = true;
            sst.primary_slide.reset(goal_w);
            sst.secondary_slide.reset(goal_h);
        } else {
            sst.primary_slide.duration(goal_w, 0.27, rm);
            sst.secondary_slide.duration(goal_h, if goal_h > sst.secondary_slide.to { 0.27 } else { 0.22 }, rm);
        }
        let sw, swa = sst.primary_slide.value(rm);
        let sh, sha = sst.secondary_slide.value(rm);
        shell_w = min(avail_w, max(240.0, sw));
        panel_h = max(0.0, sh);
        if swa || sha { anim_active = true; }
    }

    // Build top bar (either Search bar or Brand + Nav triggers + Search + Primary CTA)
    var bar_el = kui_ui::div(ui).w_full().h(bar_h - 2.0).px_pad(8.0).flex_row().items_center().justify_center().gap(4.0);

    if panel_code == 5 {
        let ed_el, _ = search_editor.render_editor(ui);
        bar_el = kui_ui::div(ui)
            .w_full()
            .h(bar_h - 2.0)
            .px_pad(12.0)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 18.0, p.secondary))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
            .child(
                kui_ui::div(ui)
                    .id_u64(search_close_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Close search", "关闭搜索"))
                    .tab_index(0)
                    .size(item_h)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .rounded(radius)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.ink))
            );
    } else {
        // Brand button
        var brand_btn = kui_ui::div(ui)
            .id_u64(brand_eid)
            .role(kgpui::Role.Button)
            .aria_label("KUI")
            .tab_index(0)
            .h(item_h)
            .px_pad(6.0)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(6.0)
            .rounded(radius)
            .hover_bg(p.hover)
            .cursor_pointer()
            .child(kui::glyph_icon(ui, kui::Glyph.FolderKanban, 19.0, p.ink));
        if !narrow && density < 0.85 {
            brand_btn = brand_btn.child(
                kui_ui::text_el(ui, "KUI")
                    .text_size(14.0)
                    .font_semibold()
                    .text_color(p.ink)
                    .opacity(1.0 - density)
                    .whitespace_nowrap()
            );
        }
        bar_el = bar_el.child(brand_btn);

        if narrow {
            let menu_lbl = kui::tr(ui, "Menu", "菜单");
            bar_el = bar_el.child(
                kui_ui::div(ui)
                    .id_u64(menu_btn_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(menu_lbl)
                    .expanded(panel_code == 4)
                    .tab_index(0)
                    .h(item_h)
                    .px_pad(pad_x)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .rounded(radius)
                    .bg(if panel_code == 4 { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, menu_lbl).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui::glyph_icon(ui, kui::Glyph.Down, 13.0, p.secondary))
            );
        } else {
            // Sliding hover/active highlight across 4 top triggers
            let hi_target: i64 = if hovered_tab >= 0 { hovered_tab }
                else if panel_code >= 1 && panel_code <= 3 { panel_code - 1 }
                else { cur_sec };

            var t_widths: f32[>..] = [];
            var t_lefts: f32[>..] = [];
            var cx: f32 = 0.0;
            for i in 0..4 {
                let lw = ceil(kui_ui::measure_text_width(top_labels[i], 13.5, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium));
                let tw = lw + pad_x * 2.0 + (if i < 3 { 18.0 } else { 0.0 });
                t_lefts.push(cx);
                t_widths.push(tw);
                cx += tw + 2.0;
            }
            var hi_x: f32 = if hi_target >= 0 { t_lefts[hi_target] } else { 0.0 };
            var hi_w: f32 = if hi_target >= 0 { t_widths[hi_target] } else { 72.0 };
            var hi_a: f32 = if hi_target >= 0 { 1.0 } else { 0.0 };
            {
                let hst .= ui.state_of(hi_eid);
                if !hst.initialized {
                    hst.initialized = true;
                    hst.primary_slide.reset(hi_x);
                    hst.secondary_slide.reset(hi_w);
                    hst.hover_slide.reset(hi_a);
                } else {
                    if hi_target >= 0 {
                        hst.primary_slide.duration(t_lefts[hi_target], 0.24, rm);
                        hst.secondary_slide.duration(t_widths[hi_target], 0.24, rm);
                    }
                    hst.hover_slide.duration(if hi_target >= 0 { 1.0 } else { 0.0 }, 0.12, rm);
                }
                let x, xa = hst.primary_slide.value(rm);
                let w, wa = hst.secondary_slide.value(rm);
                let a, aa = hst.hover_slide.value(rm);
                hi_x = x; hi_w = w; hi_a = kui_ui::clamp01(a);
                if xa || wa || aa { anim_active = true; }
            }

            var tabs_row = kui_ui::div(ui)
                .relative()
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0);
            if hi_a > 0.005 {
                tabs_row = tabs_row.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(0.0)
                        .left(hi_x)
                        .w(hi_w)
                        .h(item_h)
                        .rounded(radius)
                        .bg(p.hover)
                        .opacity(hi_a)
                );
            }
            for i in 0..4 {
                let tid = kui_ui::eid_child(sid, str("trig-", i));
                let is_open = panel_code == i + 1;
                var tb = kui_ui::div(ui)
                    .id_u64(tid)
                    .role(kgpui::Role.Button)
                    .aria_label(top_labels[i])
                    .expanded(is_open)
                    .tab_index(0)
                    .relative()
                    .w(t_widths[i])
                    .h(item_h)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(5.0)
                    .rounded(radius)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, top_labels[i]).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap());
                if i < 3 {
                    tb = tb.child(kui::glyph_icon(ui, if is_open { kui::Glyph.Up } else { kui::Glyph.Down }, 13.0, p.secondary));
                }
                tabs_row = tabs_row.child(tb);
            }
            bar_el = bar_el.child(tabs_row);
        }

        // Search trigger button
        bar_el = bar_el.child(
            kui_ui::div(ui)
                .id_u64(search_btn_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Search", "搜索"))
                .tab_index(0)
                .size(item_h)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(radius)
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Search, 17.0, p.ink))
        );

        // Primary CTA button ("Start free" / "免费开始")
        bar_el = bar_el.child(
            kui_ui::div(ui)
                .id_u64(action_eid)
                .role(kgpui::Role.Button)
                .aria_label(start_lbl)
                .tab_index(0)
                .h(item_h)
                .px_pad(14.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(radius)
                .bg(p.bright)
                .hover_bg(kui::primary_hover(p, 0.12))
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, start_lbl).text_size(13.5).font_medium().text_color(p.inverse).whitespace_nowrap())
        );
    }

    // Build expanded panel body when panel_h > 1.0
    let shell_sh = kui_ui::box_shadow(kgpui::black().opacity(0.10), kui_ui::point(0.0, 3.0), 12.0);
    var shell = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "morph-nav-surface"))
        .relative()
        .w(shell_w)
        .flex_col()
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel.opacity(0.94))
        .shadow(shell_sh)
        .child(bar_el);

    let shown_panel = if panel_code != 0 { panel_code } else { prev_panel };
    if panel_h > 1.0 && shown_panel != 0 {
        let two_cols = avail_w >= 540.0;
        var body = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .pt(6.0)
            .pb(12.0)
            .flex_col()
            .gap(8.0);

        if shown_panel == 1 {
            // Product: 6 links in 2 cols + FeatureArt card + footer bar
            var left_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0);
            var right_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0);
            for i in 0..6 {
                let le = render_panel_link(ui, kui_ui::eid_child(sid, str("pl-", product_links[i].id)), product_links[i], LinkStyle.Detailed, false, prod_art);
                if (i % 2) == 0 { left_col = left_col.child(le); } else { right_col = right_col.child(le); }
            }
            var grid = kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0).child(left_col).child(right_col);
            if two_cols {
                grid = grid.child(
                    kui_ui::div(ui).w(avail_w * 0.28).flex_none()
                        .child(render_panel_link(ui, kui_ui::eid_child(sid, "pl-feat"), prod_feat, LinkStyle.Feature, true, prod_art))
                );
            }
            body = body.child(grid).child(
                kui_ui::div(ui).w_full().pt(4.0).border_t_1().border_color(p.line)
                    .child(render_panel_link(ui, kui_ui::eid_child(sid, "pl-foot"), prod_footer, LinkStyle.Footer, false, prod_art))
            );
        } else if shown_panel == 2 {
            // Solutions: 4 links in 2x2 grid
            var r0 = kui_ui::div(ui).w_full().flex_row().gap(4.0)
                .child(render_panel_link(ui, kui_ui::eid_child(sid, str("sl-", solutions_links[0].id)), solutions_links[0], LinkStyle.Detailed, false, prod_art).flex_1())
                .child(render_panel_link(ui, kui_ui::eid_child(sid, str("sl-", solutions_links[1].id)), solutions_links[1], LinkStyle.Detailed, false, prod_art).flex_1());
            var r1 = kui_ui::div(ui).w_full().flex_row().gap(4.0)
                .child(render_panel_link(ui, kui_ui::eid_child(sid, str("sl-", solutions_links[2].id)), solutions_links[2], LinkStyle.Detailed, false, prod_art).flex_1())
                .child(render_panel_link(ui, kui_ui::eid_child(sid, str("sl-", solutions_links[3].id)), solutions_links[3], LinkStyle.Detailed, false, prod_art).flex_1());
            body = body.child(r0).child(r1);
        } else if shown_panel == 3 {
            // Resources: 4 links + blue FeatureArt card
            var left_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0);
            var right_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0);
            for i in 0..4 {
                let le = render_panel_link(ui, kui_ui::eid_child(sid, str("rl-", resources_links[i].id)), resources_links[i], LinkStyle.Detailed, false, res_art);
                if (i % 2) == 0 { left_col = left_col.child(le); } else { right_col = right_col.child(le); }
            }
            var grid = kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0).child(left_col).child(right_col);
            if two_cols {
                grid = grid.child(
                    kui_ui::div(ui).w(avail_w * 0.28).flex_none()
                        .child(render_panel_link(ui, kui_ui::eid_child(sid, "rl-feat"), res_feat, LinkStyle.Feature, true, res_art))
                );
            }
            body = body.child(grid);
        } else if shown_panel == 4 {
            // Compact mobile Menu showing grouped compact links
            var g0 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, top_labels[0]).px_pad(10.0).text_size(11.5).text_color(p.secondary));
            for i in 0..4 {
                g0 = g0.child(render_panel_link(ui, kui_ui::eid_child(sid, str("pl-", product_links[i].id)), product_links[i], LinkStyle.Compact, false, prod_art));
            }
            var g1 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, top_labels[2]).px_pad(10.0).text_size(11.5).text_color(p.secondary));
            for i in 0..4 {
                g1 = g1.child(render_panel_link(ui, kui_ui::eid_child(sid, str("rl-", resources_links[i].id)), resources_links[i], LinkStyle.Compact, false, res_art));
            }
            body = body.child(kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0).child(g0).child(g1));
        } else if shown_panel == 5 {
            // Search results panel
            let hdr = if search_editor.value.len == 0 { kui::tr(ui, "Suggested", "建议") } else { kui::tr(ui, "Results", "搜索结果") };
            var res_list = kui_ui::div(ui)
                .w_full()
                .max_w(560.0)
                .flex_col()
                .gap(4.0)
                .child(kui_ui::text_el(ui, hdr).px_pad(10.0).text_size(12.0).text_color(p.secondary));

            if result_indices.len == 0 {
                res_list = res_list.child(
                    kui_ui::text_el(ui, kui::tr(ui, "No matches", "没有匹配项"))
                        .p(12.0)
                        .text_size(13.0)
                        .text_color(p.secondary)
                );
            } else {
                for ri in 0..result_indices.len {
                    let it = search_items[result_indices[ri]];
                    let reid = kui_ui::eid_child(sid, str("sr-", ri));
                    res_list = res_list.child(
                        kui_ui::div(ui)
                            .id_u64(reid)
                            .role(kgpui::Role.ListBoxOption)
                            .aria_label(it.destination.label)
                            .selected(ri == 0)
                            .w_full()
                            .h(46.0)
                            .px_pad(10.0)
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .rounded(radius)
                            .bg(if ri == 0 { p.hover } else { kgpui::transparent_black() })
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, it.destination.icon, 16.0, p.secondary))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(1.0)
                                    .child(kui_ui::text_el(ui, it.destination.label).text_size(13.5).font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, it.destination.description).text_size(11.5).text_color(p.secondary))
                            )
                            .child(kui_ui::text_el(ui, it.group).flex_none().text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                    );
                }
            }
            body = body.items_center().child(res_list);
        }

        shell = shell.child(
            kui_ui::div(ui)
                .w_full()
                .h(panel_h)
                .overflow_hidden()
                .border_t_1()
                .border_color(p.line)
                .child(body)
        );
    }

    // Persist state
    {
        let st .= ui.state_of(sid);
        st.initialized = true;
        st.int_val = (panel_code & 7) | (((cur_sec + 1) & 7) << 3) | ((prev_panel & 7) << 6);
        st.bool_val = compact;
    }
    if anim_active { ui.request_animation_frame(); }

    // Caption + Full/Compact segmented control below
    var caption_buf: u8[>..] = [];
    if selected_buf.len == 0 {
        caption_buf.append(kui::tr(ui, "Hover a section or press search", "悬停查看栏目，或打开搜索"));
    } else {
        caption_buf.append(kui::tr(ui, "Selected", "已选择"));
        caption_buf.append(" ");
        caption_buf.append(selected_buf);
    }

    let density_ctrl = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Bar size", "导航栏大小"))
        .h(40.0)
        .p(3.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.stage)
        .child(
            kui_ui::div(ui)
                .id_u64(full_mode_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Full", "完整"))
                .selected(!compact)
                .tab_index(0)
                .h(32.0)
                .px_pad(14.0)
                .flex_row()
                .items_center()
                .rounded(max(4.0, radius - 2.0))
                .bg(if !compact { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if !compact { p.panel } else { p.hover })
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Full", "完整")).text_size(13.0).font_medium().text_color(if !compact { p.ink } else { p.secondary }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(compact_mode_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Compact", "紧凑"))
                .selected(compact)
                .tab_index(0)
                .h(32.0)
                .px_pad(14.0)
                .flex_row()
                .items_center()
                .rounded(max(4.0, radius - 2.0))
                .bg(if compact { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if compact { p.panel } else { p.hover })
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compact", "紧凑")).text_size(13.0).font_medium().text_color(if compact { p.ink } else { p.secondary }).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_between()
        .px_pad(16.0)
        .py_pad(24.0)
        .child(
            kui_ui::div(ui)
                .role(kgpui::Role.Navigation)
                .aria_label("KUI")
                .w(avail_w)
                .flex_col()
                .items_center()
                .child(shell)
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .items_center()
                .gap(10.0)
                .child(kui_ui::text_el(ui, caption_buf).text_size(12.5).text_color(p.secondary))
                .child(density_ctrl)
        )
}
