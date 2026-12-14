// SymbolPicker (EmojiPicker) — Searchable emoji grid with categories, skin tones, preview bar, and composer integration.
// Source-to-source pure-K port of KUI `registry/src/components/emoji_picker.rs` & `family_story/forms.rs`.

namespace kui_emoji_picker;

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
import primitives.editor;
import primitives.emoji_catalog;

struct Symbol {
    glyph: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
}

struct GroupDef {
    en: const u8[:],
    zh: const u8[:],
    icon: kui::Glyph,
    catalog_group: i32,
}

struct ToneDef {
    en: const u8[:],
    zh: const u8[:],
    color_hex: u32,
    hand: const u8[:],
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    // 10 tabs: Popular/Recent + 9 standard Emoji 15.0 categories
    let groups: GroupDef[10] = [
        GroupDef { en: "Popular", zh: "热门", icon: kui::Glyph.Clock, catalog_group: -1 },
        GroupDef { en: "Smileys and emotion", zh: "表情与情感", icon: kui::Glyph.SmilePlus, catalog_group: 0 },
        GroupDef { en: "People and body", zh: "人物与身体", icon: kui::Glyph.User, catalog_group: 1 },
        GroupDef { en: "Animals and nature", zh: "动物与自然", icon: kui::Glyph.Sun, catalog_group: 2 },
        GroupDef { en: "Food and drink", zh: "食物与饮品", icon: kui::Glyph.Heart, catalog_group: 3 },
        GroupDef { en: "Travel and places", zh: "旅行与地点", icon: kui::Glyph.Rocket, catalog_group: 4 },
        GroupDef { en: "Activities", zh: "活动", icon: kui::Glyph.Celebrate, catalog_group: 5 },
        GroupDef { en: "Objects", zh: "物品", icon: kui::Glyph.Bulb, catalog_group: 6 },
        GroupDef { en: "Symbols", zh: "符号", icon: kui::Glyph.HelpCircle, catalog_group: 7 },
        GroupDef { en: "Flags", zh: "旗帜", icon: kui::Glyph.Globe, catalog_group: 8 },
    ];

    let popular: Symbol[18] = [
        Symbol { glyph: "👍", name_en: "thumbs up", name_zh: "赞" },
        Symbol { glyph: "❤️", name_en: "red heart", name_zh: "红心" },
        Symbol { glyph: "😂", name_en: "face with tears of joy", name_zh: "笑哭" },
        Symbol { glyph: "🎉", name_en: "party popper", name_zh: "拉炮" },
        Symbol { glyph: "🙏", name_en: "folded hands", name_zh: "双手合十" },
        Symbol { glyph: "🔥", name_en: "fire", name_zh: "火焰" },
        Symbol { glyph: "😊", name_en: "smiling face", name_zh: "微笑" },
        Symbol { glyph: "👀", name_en: "eyes", name_zh: "双眼" },
        Symbol { glyph: "✅", name_en: "check mark button", name_zh: "勾选按钮" },
        Symbol { glyph: "🙌", name_en: "raising hands", name_zh: "举双手" },
        Symbol { glyph: "💯", name_en: "hundred points", name_zh: "满分" },
        Symbol { glyph: "😍", name_en: "heart eyes", name_zh: "花痴" },
        Symbol { glyph: "🤔", name_en: "thinking face", name_zh: "思考" },
        Symbol { glyph: "👏", name_en: "clapping hands", name_zh: "鼓掌" },
        Symbol { glyph: "🚀", name_en: "rocket", name_zh: "火箭" },
        Symbol { glyph: "😅", name_en: "grinning sweat", name_zh: "苦笑" },
        Symbol { glyph: "🥳", name_en: "partying face", name_zh: "派对脸" },
        Symbol { glyph: "👋", name_en: "waving hand", name_zh: "挥手" },
    ];

    let tones: ToneDef[6] = [
        ToneDef { en: "Default tone", zh: "默认肤色", color_hex: 0xedba4c, hand: "✋" },
        ToneDef { en: "Light", zh: "浅色", color_hex: 0xf2d7bf, hand: "✋🏻" },
        ToneDef { en: "Medium-light", zh: "较浅", color_hex: 0xdec3a6, hand: "✋🏼" },
        ToneDef { en: "Medium", zh: "中等", color_hex: 0xbd9275, hand: "✋🏽" },
        ToneDef { en: "Medium-dark", zh: "较深", color_hex: 0x936848, hand: "✋🏾" },
        ToneDef { en: "Dark", zh: "深色", color_hex: 0x654631, hand: "✋🏿" },
    ];

    let base = kui_ui::eid_hash("kui-emoji-picker");
    let st_id = kui_ui::eid_child(base, "state");
    let trig_id = kui_ui::eid_child(base, "open");
    let search_id = kui_ui::eid_child(base, "search");
    let msg_id = kui_ui::eid_child(base, "composer");
    let send_id = kui_ui::eid_child(base, "send");
    let sent_id = kui_ui::eid_child(base, "sent");
    let tone_btn_id = kui_ui::eid_child(base, "tones");

    // State: bool_val = picker open, int_val = selected category (0..9),
    //        float_val = tone (0..5), float_val2 = tone_open (0/1), scroll_x = sent_count (0/1)
    var open = true;
    var cat: i64 = 0;
    var tone: i64 = 0;
    var tone_open = false;
    var has_sent = false;
    {
        let st .= ui.state_of(st_id);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = true;
            st.int_val = 0;
            st.float_val = 0.0;
            st.float_val2 = 0.0;
            st.scroll_x = 0.0;
            st.primary_slide = kui_ui::slide_snappy(0.0);
        }
        open = st.bool_val;
        cat = max(0, min(9, st.int_val));
        tone = max(0, min(5, round(st.float_val) as i64));
        tone_open = st.float_val2 > 0.5;
        has_sent = st.scroll_x > 0.5;
    }

    if ui.was_clicked(trig_id) { open = !open; tone_open = false; }
    if open && ui.key_pressed_named("Escape") {
        if tone_open { tone_open = false; } else { open = false; }
    }

    // Search editor & composer editor
    var search_ed = kui::editor_new("kui-emoji-search", kui::InputMode.Search, kui::tr(ui, "Search emoji", "搜索表情"));
    search_ed.id = search_id;
    search_ed.set_text(ui.read_text_state(search_id, ""));

    let default_draft = kui::tr(ui, "Looks great, ship it ", "看起来不错，发布吧 ");
    var comp_ed = kui::editor_new("kui-emoji-composer", kui::InputMode.Single, kui::tr(ui, "Message", "消息"));
    comp_ed.id = msg_id;
    comp_ed.set_text(ui.read_text_state(msg_id, default_draft));

    var search_el = kui_ui::div(ui);
    if open {
        let sel, _ = search_ed.render_editor(ui);
        search_el = sel;
        ui.write_text_state(search_id, search_ed.text_value());

        if tone_open {
            for ti in 0..6 {
                let tid = kui_ui::eid_index(kui_ui::eid_child(base, "tone"), ti);
                if ui.was_clicked(tid) {
                    tone = ti;
                    tone_open = false;
                }
            }
        } else if ui.was_clicked(tone_btn_id) {
            tone_open = true;
        }

        for gi in 0..10 {
            let gid = kui_ui::eid_index(kui_ui::eid_child(base, "tab"), gi);
            if ui.was_clicked(gid) {
                cat = gi;
                search_ed.set_text("");
                ui.write_text_state(search_id, "");
            }
        }
    }

    let query = search_ed.text_value();
    let querying = query.len > 0;

    // Collect visible emoji entries (up to 32 in grid)
    var grid_items: Symbol[>..] = [];
    if querying {
        let hits = kui::search_emojis(query, -1, 32);
        for h in hits {
            grid_items.push(Symbol { glyph: h.glyph, name_en: h.name_en, name_zh: h.name_zh });
        }
    } else if cat == 0 {
        for sym in popular { grid_items.push(sym); }
    } else {
        let hits = kui::search_emojis("", groups[cat].catalog_group, 32);
        for h in hits {
            grid_items.push(Symbol { glyph: h.glyph, name_en: h.name_en, name_zh: h.name_zh });
        }
    }

    // Handle clicking an emoji cell -> append to composer draft
    var hovered_idx: i64 = -1;
    if open {
        for ei in 0..grid_items.len {
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "ecell"), ei);
            if ui.is_hovered(cid) { hovered_idx = ei; }
            if ui.was_clicked(cid) {
                var next_msg: u8[>..] = [];
                next_msg.append(comp_ed.text_value());
                next_msg.append(grid_items[ei].glyph);
                comp_ed.set_text(next_msg);
                ui.write_text_state(msg_id, next_msg);
            }
        }
    }

    let comp_el, comp_ev = comp_ed.render_editor(ui);
    ui.write_text_state(msg_id, comp_ed.text_value());

    let draft_empty = comp_ed.text_value().len == 0;
    if (!draft_empty) && (ui.was_clicked(send_id) || comp_ev == kui::EditEvent.Submitted) {
        ui.write_text_state(sent_id, comp_ed.text_value());
        has_sent = true;
        comp_ed.set_text("");
        ui.write_text_state(msg_id, "");
    }

    let chat_w: f32 = min(478.0, max(320.0, ui.viewport_w - 32.0));
    let pop_w: f32 = min(352.0, chat_w - 20.0);
    let tab_w: f32 = (pop_w - 16.0) / 10.0;
    let marker_w: f32 = min(18.0, max(6.0, tab_w - 6.0));
    let target_mx: f32 = tab_w * cat + (tab_w - marker_w) * 0.5;
    var disp_mx: f32 = target_mx;
    var need_anim = false;
    {
        let st .= ui.state_of(st_id);
        st.bool_val = open;
        st.int_val = cat;
        st.float_val = tone;
        st.float_val2 = if tone_open { 1.0 } else { 0.0 };
        st.scroll_x = if has_sent { 1.0 } else { 0.0 };
        st.primary_slide.duration(target_mx, 0.28, rm);
        let mv, ma = st.primary_slide.value(rm);
        disp_mx = mv;
        if ma { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    // Upstream chat messages (Jordan Reyes & Chloe Nguyen)
    var chat = kui_ui::div(ui)
        .id_u64(base)
        .w(chat_w)
        .p(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .px_pad(4.0).flex_row().items_start().gap(12.0)
                .child(kui_ui::div(ui).size(28.0).flex_none().rounded_full().bg_gradient(kui_ui::rgb(0xe94da8), kui_ui::rgb(0xa1c783), 0.44))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, "Jordan Reyes").text_size(14.0).font_semibold().text_color(p.ink))
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Launch checklist is green. Shipping the pricing page at 3pm unless anyone objects.",
                                    "发布清单已完成。如果没有异议，定价页面将在三点上线。",
                                )
                            ).text_size(13.5).line_height(19.0).text_color(p.secondary)
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .px_pad(4.0).flex_row().items_start().gap(12.0)
                .child(kui_ui::div(ui).size(28.0).flex_none().rounded_full().bg_gradient(kui_ui::rgb(0x9475c9), kui_ui::rgb(0x8fda67), 0.44))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, "Chloe Nguyen").text_size(14.0).font_semibold().text_color(p.ink))
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "Copy is final and the screenshots are swapped in.", "文案已定稿，截图已更新。")
                            ).text_size(13.5).line_height(19.0).text_color(p.secondary)
                        )
                )
        );

    if has_sent {
        let sent_txt = ui.read_text_state(sent_id, "");
        if sent_txt.len > 0 {
            chat = chat.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::div(ui)
                            .px_pad(10.0)
                            .py_pad(5.0)
                            .rounded(r)
                            .bg(p.stage)
                            .child(kui_ui::text_el(ui, sent_txt).text_size(13.5).text_color(p.ink))
                    )
            );
        }
    }

    // Picker palette when open
    if open {
        var tone_bar = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
        if tone_open {
            for ti in 0..6 {
                let tid = kui_ui::eid_index(kui_ui::eid_child(base, "tone"), ti);
                var dot = kui_ui::div(ui)
                    .size(16.0)
                    .rounded_full()
                    .bg(kui_ui::rgb(tones[ti].color_hex));
                if ti == tone { dot = dot.border_2().border_color(p.ink); }
                tone_bar = tone_bar.child(
                    kui_ui::div(ui)
                        .id_u64(tid).role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, tones[ti].en, tones[ti].zh))
                        .size(24.0).flex_none().rounded(r).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(dot)
                );
            }
        } else {
            tone_bar = tone_bar.child(
                kui_ui::div(ui)
                    .id_u64(tone_btn_id).role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Skin tone", "肤色"))
                    .size(28.0).flex_none().rounded(r).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, tones[tone].hand).text_size(16.0))
            );
        }

        let search_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 15.0, p.faint))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(search_el))
            .child(tone_bar);

        var tabs = kui_ui::div(ui)
            .relative()
            .w_full()
            .h(34.0)
            .flex_row()
            .items_center()
            .border_b_1()
            .border_color(p.line);
        for gi in 0..10 {
            let gid = kui_ui::eid_index(kui_ui::eid_child(base, "tab"), gi);
            let is_sel = !querying && gi == cat;
            tabs = tabs.child(
                kui_ui::div(ui)
                    .id_u64(gid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, groups[gi].en, groups[gi].zh))
                    .selected(is_sel)
                    .w(tab_w)
                    .h(34.0)
                    .flex_none()
                    .flex_row().items_center().justify_center()
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, groups[gi].icon, 15.0, if is_sel { p.ink } else { p.faint }))
            );
        }
        if !querying {
            tabs = tabs.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(disp_mx)
                    .bottom(0.0)
                    .w(marker_w)
                    .h(2.0)
                    .bg(p.ink)
            );
        }

        let section_lbl = if querying {
            kui::tr(ui, "Search results", "搜索结果")
        } else {
            kui::tr(ui, groups[cat].en, groups[cat].zh)
        };

        var grid_box = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(4.0)
            .child(kui_ui::text_el(ui, section_lbl).text_size(11.5).font_medium().text_color(p.faint));

        if grid_items.len == 0 {
            grid_box = grid_box.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(72.0)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No matching emoji", "没有匹配表情")).text_size(13.0).text_color(p.faint))
            );
        } else {
            let cols: i64 = 8;
            let cell_sz: f32 = floor((pop_w - 16.0) / cols);
            var idx: i64 = 0;
            while idx < grid_items.len && idx < 24 {
                var row = kui_ui::div(ui).w_full().flex_row().items_center();
                for _ in 0..cols {
                    if idx >= grid_items.len || idx >= 24 { break; }
                    let sym = grid_items[idx];
                    let cid = kui_ui::eid_index(kui_ui::eid_child(base, "ecell"), idx);
                    let sym_name = if zh { sym.name_zh } else { sym.name_en };
                    row = row.child(
                        kui_ui::div(ui)
                            .id_u64(cid)
                            .role(kgpui::Role.GridCell)
                            .aria_label(sym_name)
                            .w(cell_sz)
                            .h(34.0)
                            .flex_none()
                            .rounded(r)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, sym.glyph).text_size(19.0))
                    );
                    idx += 1;
                }
                grid_box = grid_box.child(row);
            }
        }

        var footer = kui_ui::div(ui)
            .w_full()
            .h(32.0)
            .pt(4.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(8.0);
        if hovered_idx >= 0 && hovered_idx < grid_items.len {
            let sym = grid_items[hovered_idx];
            footer = footer
                .child(kui_ui::text_el(ui, sym.glyph).text_size(18.0))
                .child(kui_ui::text_el(ui, if zh { sym.name_zh } else { sym.name_en }).text_size(12.0).text_color(p.secondary).truncate());
        } else {
            footer = footer
                .child(kui_ui::text_el(ui, "👋").text_size(16.0).opacity(0.5))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Pick an emoji", "选择一个表情")).text_size(12.0).text_color(p.faint));
        }

        let palette = kui_ui::div(ui)
            .role(kgpui::Role.Dialog)
            .aria_label(kui::tr(ui, "Emoji picker", "表情选择器"))
            .w(pop_w)
            .p(8.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .flex_col()
            .gap(6.0)
            .child(search_row)
            .child(tabs)
            .child(grid_box)
            .child(footer);

        chat = chat.child(palette);
    }

    // Composer card with Emoji trigger + hint + Send button
    let trigger_btn = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Choose emoji", "选择表情"))
        .expanded(open)
        .tab_index(0)
        .size(34.0)
        .flex_none()
        .rounded(r)
        .bg(if open { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui, kui::Glyph.SmilePlus, 17.0, p.ink));

    let send_btn = kui_ui::div(ui)
        .id_u64(send_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Send message", "发送消息"))
        .tab_index(if draft_empty { -1 } else { 0 })
        .size(32.0)
        .flex_none()
        .rounded(r)
        .bg(if draft_empty { p.stage } else { p.bright })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row().items_center().justify_center()
        .child(kui::glyph_icon(ui, kui::Glyph.ArrowUp, 16.0, if draft_empty { p.faint } else { p.inverse }));

    let composer = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(comp_el)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(trigger_btn)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Shift picks several", "按住 Shift 可连续选择"))
                        .text_size(12.0)
                        .text_color(p.faint)
                        .flex_1()
                        .min_w(0.0)
                )
                .child(send_btn)
        );

    chat.child(composer)
}
