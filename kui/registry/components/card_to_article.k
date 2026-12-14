// CardToArticle — 2x2 editorial photo story grid that expands smoothly into a scrollable,
// keyboard-dismissible reading sheet with top progress bar and full bilingual prose.
// Source-to-source pure-K port of KUI registry/src/components/card_to_article.rs
// and apps/story/src/extra_story/card_to_article.rs.

namespace kui_card_to_article;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct ArticleStory {
    id: const u8[:],
    title: const u8[:],
    alt: const u8[:],
    tag: const u8[:],
    meta: const u8[:],
    opening: const u8[:],
}

fn story_for(ui: const kui_ui::Ui&, idx: i64) -> ArticleStory {
    if idx == 0 {
        return ArticleStory {
            id: "pool-house",
            title: kui::tr(ui, "A pool house built for bright summers", "为明亮夏日建造的泳池住宅"),
            alt: kui::tr(ui, "A glass house reflected in a pool", "倒映在泳池里的玻璃住宅"),
            tag: kui::tr(ui, "Case study", "案例"),
            meta: kui::tr(ui, "5 min read", "阅读约 5 分钟"),
            opening: kui::tr(
                ui,
                "Deep terraces shade the rooms before the afternoon sun reaches the glass. The pool sets the distance between the garden and the building.",
                "宽阔的露台挡住下午照向玻璃的阳光。泳池把花园与住宅隔开，留下足够的空间。",
            ),
        };
    }
    if idx == 1 {
        return ArticleStory {
            id: "lisbon-tram",
            title: kui::tr(ui, "Across Lisbon by tram", "乘电车穿越里斯本"),
            alt: kui::tr(ui, "A yellow tram between tiled buildings", "瓷砖建筑之间的黄色电车"),
            tag: kui::tr(ui, "Travel", "旅行"),
            meta: kui::tr(ui, "4 min read", "阅读约 4 分钟"),
            opening: kui::tr(
                ui,
                "The first tram rounds the corner before the cafés open. A short ride traces the slope of the hill from the old streets to the river.",
                "第一班电车在咖啡店开门前转过街角。短短一程，沿着山坡从旧街一路开向河边。",
            ),
        };
    }
    if idx == 2 {
        return ArticleStory {
            id: "dinner-menu",
            title: kui::tr(ui, "A menu for the day's catch", "随当天渔获变化的菜单"),
            alt: kui::tr(ui, "A plated meal on a wood table", "木桌上的一盘菜"),
            tag: kui::tr(ui, "Changelog", "更新"),
            meta: kui::tr(ui, "2 min read", "阅读约 2 分钟"),
            opening: kui::tr(
                ui,
                "The kitchen rewrites the menu each morning. Ingredients that arrive in small batches can sell out before the last seating.",
                "厨房每天早上重写菜单。数量不多的食材，可能在最后一桌客人到来之前就卖完。",
            ),
        };
    }
    ArticleStory {
        id: "atlantic-seasons",
        title: kui::tr(ui, "A coast that changes with the seasons", "随季节变换的大西洋海岸"),
        alt: kui::tr(ui, "Atlantic waves breaking at sunset", "日落时拍打礁石的大西洋海浪"),
        tag: kui::tr(ui, "Essay", "随笔"),
        meta: kui::tr(ui, "6 min read", "阅读约 6 分钟"),
        opening: kui::tr(
            ui,
            "In summer the path stays open until dusk. By autumn the water moves higher up the cliffs and the same walk feels completely different.",
            "夏天，小径直到黄昏仍可通行。入秋后，海浪拍得更高，同一条路也有了完全不同的感受。",
        ),
    }
}

// Bespoke vector scenes representing the 4 upstream editorial photographs.
fn render_story_artwork(ui: kui_ui::Ui&, idx: i64, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if idx == 0 {
        // Pool house: crisp summer sky, timber-and-glass pavilion, shimmering turquoise pool reflection
        pb.add_rect(0.0, 0.0, w, h * 0.56);
        pb.fill_into(dl, kui_ui::rgb(0x6ba7c9));
        pb.reset(); pb.add_rect(0.0, h * 0.54, w, h * 0.46); pb.fill_into(dl, kui_ui::rgb(0x287893));
        // Sunlit stone terrace & pavilion roof
        pb.reset(); pb.add_rect(w * 0.08, h * 0.46, w * 0.84, h * 0.10); pb.fill_into(dl, kui_ui::rgb(0xd8ccb7));
        pb.reset(); pb.add_rect(w * 0.14, h * 0.22, w * 0.72, h * 0.055); pb.fill_into(dl, kui_ui::rgb(0x2d3237));
        // Warm interior glow through floor-to-ceiling glass bays
        pb.reset(); pb.add_rect(w * 0.18, h * 0.275, w * 0.64, h * 0.19); pb.fill_into(dl, kui_ui::rgb(0xe8c48d));
        for bi in 0..4 {
            let bx = w * (0.18 + (bi as f32) * 0.16);
            pb.reset(); pb.add_rect(bx, h * 0.275, 2.5, h * 0.19); pb.fill_into(dl, kui_ui::rgb(0x1f252a));
        }
        // Pool reflection ripples
        for ri in 0..6 {
            let ry = h * (0.62 + (ri as f32) * 0.055);
            pb.reset(); pb.add_rect(w * (0.16 + (ri % 2) as f32 * 0.05), ry, w * 0.62, 2.4);
            pb.fill_into(dl, kui_ui::rgb(0x9be2ec).opacity(0.32));
        }
    } else if idx == 1 {
        // Lisbon tram: warm pastel tiled facades, bright yellow tram #28 descending cobbled street
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x88b4cc));
        // Left terracotta & right azulejo facades
        pb.reset(); pb.add_rect(0.0, h * 0.05, w * 0.34, h * 0.80); pb.fill_into(dl, kui_ui::rgb(0xd17e5b));
        pb.reset(); pb.add_rect(w * 0.68, h * 0.08, w * 0.32, h * 0.78); pb.fill_into(dl, kui_ui::rgb(0xe6dcc8));
        // Cobbled hill street
        pb.reset();
        pb.move_to(kgpui::Point { x: w * 0.30, y: h * 0.48 });
        pb.line_to(kgpui::Point { x: w * 0.72, y: h * 0.48 });
        pb.line_to(kgpui::Point { x: w, y: h });
        pb.line_to(kgpui::Point { x: 0.0, y: h });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x5d5852));
        // Iconic yellow Lisbon tram
        pb.reset(); pb.add_rounded_rect(w * 0.34, h * 0.28, w * 0.32, h * 0.44, 10.0, 10.0); pb.fill_into(dl, kui_ui::rgb(0xf2be24));
        pb.reset(); pb.add_rounded_rect(w * 0.37, h * 0.33, w * 0.26, h * 0.16, 4.0, 4.0); pb.fill_into(dl, kui_ui::rgb(0x2a3540));
        pb.reset(); pb.add_rect(w * 0.34, h * 0.51, w * 0.32, h * 0.05); pb.fill_into(dl, kui_ui::rgb(0xfaf6ec));
        pb.reset(); pb.add_circle(w * 0.50, h * 0.62, w * 0.032, 16); pb.fill_into(dl, kui_ui::rgb(0xfff4c2));
    } else if idx == 2 {
        // Plated dinner on warm walnut wood table
        pb.add_rect(0.0, 0.0, w, h); pb.fill_into(dl, kui_ui::rgb(0x6b472f));
        for gi in 0..7 {
            pb.reset(); pb.add_rect(0.0, h * ((gi as f32) * 0.15), w, 2.0);
            pb.fill_into(dl, kui_ui::rgb(0x4f3320).opacity(0.45));
        }
        // Ceramic plate shadow + plate rim + plated sear & herbs
        pb.reset(); pb.add_ellipse(w * 0.52, h * 0.52, w * 0.33, h * 0.38, 28); pb.fill_into(dl, kui_ui::rgb(0x2e1c11).opacity(0.45));
        pb.reset(); pb.add_ellipse(w * 0.50, h * 0.48, w * 0.32, h * 0.37, 28); pb.fill_into(dl, kui_ui::rgb(0xf0eadf));
        pb.reset(); pb.add_ellipse(w * 0.50, h * 0.48, w * 0.24, h * 0.27, 24); pb.fill_into(dl, kui_ui::rgb(0xe3d9c8));
        // Golden fish fillet & citrus / green herb accents
        pb.reset(); pb.add_rounded_rect(w * 0.35, h * 0.38, w * 0.30, h * 0.15, 14.0, 14.0); pb.fill_into(dl, kui_ui::rgb(0xd4844a));
        pb.reset(); pb.add_circle(w * 0.42, h * 0.56, w * 0.045, 14); pb.fill_into(dl, kui_ui::rgb(0x528a52));
        pb.reset(); pb.add_circle(w * 0.59, h * 0.55, w * 0.038, 14); pb.fill_into(dl, kui_ui::rgb(0xe8c547));
    } else {
        // Atlantic sunset cliffs & breaking golden-rose waves
        let bands = 10;
        let sky_top = kui_ui::rgb(0x2b3654);
        let sky_hor = kui_ui::rgb(0xe88d67);
        for bi in 0..bands {
            let t = (bi as f32) / bands;
            let col = kui_ui::mix_color(sky_top, sky_hor, t);
            pb.reset(); pb.add_rect(0.0, t * h * 0.55, w, h * 0.55 / bands + 1.0); pb.fill_into(dl, col);
        }
        // Setting sun glow
        pb.reset(); pb.add_circle(w * 0.64, h * 0.46, w * 0.12, 22); pb.fill_into(dl, kui_ui::rgb(0xffdfa3).opacity(0.85));
        // Ocean waves
        pb.reset(); pb.add_rect(0.0, h * 0.52, w, h * 0.48); pb.fill_into(dl, kui_ui::rgb(0x243b52));
        // Cliff headland silhouette
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: h * 0.32 });
        pb.line_to(kgpui::Point { x: w * 0.28, y: h * 0.44 });
        pb.line_to(kgpui::Point { x: w * 0.42, y: h * 0.58 });
        pb.line_to(kgpui::Point { x: 0.0, y: h * 0.68 });
        pb.close();
        pb.fill_into(dl, kui_ui::rgb(0x1f2229));
        // Golden surf crests
        for wi in 0..5 {
            let wy = h * (0.60 + (wi as f32) * 0.08);
            pb.reset();
            pb.move_to(kgpui::Point { x: w * 0.10, y: wy });
            pb.quad_to(kgpui::Point { x: w * 0.55, y: wy - 5.0 }, kgpui::Point { x: w * 0.94, y: wy + 2.0 });
            pb.stroke_into(dl, 2.2, kui_ui::rgb(0xf7c9a1).opacity(0.50), true);
        }
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_hero(ui: kui_ui::Ui&, story: ArticleStory, idx: i64, width: f32, aspect: f32, radius: f32, is_sheet: bool) -> kui_ui::El {
    let h_px = width / aspect;
    let title_sz = kui_ui::clampf(width * 0.068, 13.5, 28.0);
    let meta_sz = kui_ui::clampf(width * 0.036, 10.5, 13.5);
    let tag_sz = kui_ui::clampf(width * 0.034, 10.0, 12.5);

    var el = kui_ui::div(ui)
        .relative()
        .w(width)
        .h(h_px)
        .flex_none()
        .overflow_hidden()
        .bg(kui_ui::rgb(0x343434))
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(render_story_artwork(ui, idx, width, h_px)),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .bottom(0.0)
                .h(h_px * 0.65)
                .bg_gradient(kgpui::transparent_black(), kgpui::black().opacity(0.88), 1.5708),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(width * 0.05)
                .top(width * 0.05)
                .rounded_full()
                .bg(kgpui::white().opacity(0.86))
                .px_pad(max(8.0, width * 0.034))
                .py_pad(max(3.0, width * 0.011))
                .child(
                    kui_ui::text_el(ui, story.tag)
                        .text_size(tag_sz)
                        .line_height(tag_sz * 1.3)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(kui_ui::rgb(0x181818)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(width * 0.055)
                .right(width * 0.055)
                .bottom(width * 0.05)
                .flex_col()
                .gap(max(2.0, width * 0.014))
                .child(
                    kui_ui::text_el(ui, story.title)
                        .text_size(title_sz)
                        .line_height(title_sz * 1.15)
                        .font_semibold()
                        .text_color(kgpui::white()),
                )
                .child(
                    kui_ui::text_el(ui, story.meta)
                        .text_size(meta_sz)
                        .line_height(meta_sz * 1.35)
                        .text_color(kgpui::white().opacity(0.78)),
                ),
        );

    if is_sheet {
        el = el.rounded_tl(radius).rounded_tr(radius);
    } else {
        el = el.rounded(radius);
    }
    el
}

struct State {
    id_str: const u8[:],
    selected: i64 = -1, // -1 = grid, 0..3 = opened article
    shown: i64 = -1,
    movement: kui_ui::Slide = kui_ui::Slide {},
}

fn new(id: const u8[:] = "card-to-article") -> State {
    State {
        id_str: id,
        selected: -1,
        shown: -1,
        movement: kui_ui::slide_new(0.0),
    }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let close_eid = kui_ui::eid_child(base, "article-close");
    let backdrop_eid = kui_ui::eid_child(base, "article-backdrop");

    // Process open / close events
    if st.selected >= 0 {
        if ui.was_clicked(close_eid) || ui.was_clicked(backdrop_eid) || ui.key_pressed_named("escape") {
            st.selected = -1;
            st.movement.duration(0.0, 0.34, ui.reduced_motion);
            ui.request_animation_frame();
        }
    } else {
        for ci in 0..4 {
            let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "article-card"), ci);
            if ui.was_clicked(ceid) {
                st.selected = ci;
                st.shown = ci;
                st.movement.reset(0.0);
                st.movement.duration(1.0, 0.46, ui.reduced_motion);
                ui.request_animation_frame();
                break;
            }
        }
    }

    let t_raw, anim = st.movement.value(ui.reduced_motion);
    let t = kui_ui::clamp01(t_raw);
    if anim { ui.request_animation_frame(); }
    if st.selected < 0 && t <= 0.001 {
        st.shown = -1;
    }

    let grid_w = min(522.0, max(320.0, ui.viewport_w - 48.0));
    let gap: f32 = 14.0;
    let card_w = (grid_w - gap) * 0.5;
    let aspect: f32 = 1.42;

    var grid = kui_ui::div(ui)
        .relative()
        .w(grid_w)
        .flex_col()
        .gap(gap);

    for row_i in 0..2 {
        var row_el = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .gap(gap);
        for col_i in 0..2 {
            let idx = row_i * 2 + col_i;
            let st_item = story_for(ui, idx);
            let ceid = kui_ui::eid_index(kui_ui::eid_child(base, "article-card"), idx);
            row_el = row_el.child(
                kui_ui::div(ui)
                    .id_u64(ceid)
                    .role(kgpui::Role.Button)
                    .aria_label(st_item.title)
                    .expanded(st.selected == idx)
                    .tab_index(if st.shown >= 0 { -1 } else { 0 })
                    .w(card_w)
                    .h(card_w / aspect)
                    .flex_none()
                    .rounded(radius)
                    .overflow_hidden()
                    .cursor_pointer()
                    .opacity(if st.shown == idx { 0.0 } else { 1.0 })
                    .child(render_hero(ui, st_item, idx, card_w, aspect, radius, false)),
            );
        }
        grid = grid.child(row_el);
    }

    var wrap = kui_ui::div(ui)
        .relative()
        .flex_col()
        .items_center()
        .child(grid);

    // Expanded scrollable article reader overlay
    if st.shown >= 0 && st.shown < 4 {
        let item = story_for(ui, st.shown);
        let sheet_w = min(620.0, max(320.0, ui.viewport_w - 48.0));
        let sheet_h = min(450.0, max(320.0, ui.viewport_h - 44.0));
        let cur_w = card_w + (sheet_w - card_w) * t;
        let cur_h = (card_w / aspect) + (sheet_h - (card_w / aspect)) * t;
        let show_body = if ui.reduced_motion { 1.0 } else { kui_ui::ease(kui_ui::clamp01((t - 0.55) / 0.45)) };
        let show_close = if ui.reduced_motion { 1.0 } else { kui_ui::ease(kui_ui::clamp01((t - 0.72) / 0.28)) };

        let p2 = kui::tr(
            ui,
            "Look from one edge of the photograph to the opposite edge. Repeated shapes connect the foreground with the details in the distance.",
            "从照片的一边看向另一边。重复的形状把近处和远处的细节连在一起。",
        );
        let pull_quote = kui::tr(
            ui,
            "Look for the places where the eye naturally pauses.",
            "留意目光自然停下的地方。",
        );
        let p3 = kui::tr(
            ui,
            "Small details help establish distance: a brighter edge can bring a nearby object forward, while softer marks let the background recede.",
            "小细节有助于建立距离感。更亮的边缘让近处的物件突出，柔和的笔触让背景退后。",
        );

        let body_el = kui_ui::div(ui)
            .w_full()
            .px_pad(24.0)
            .pt(18.0)
            .pb(28.0)
            .flex_col()
            .gap(12.0)
            .opacity(show_body)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .size(26.0)
                            .flex_none()
                            .rounded_full()
                            .bg(p.tray)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::text_el(ui, "K").text_size(12.5).font_semibold().text_color(p.ink)),
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Kense Journal", "Kense 读刊"))
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink),
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Nov 10, 2026", "2026 年 11 月 10 日"))
                            .text_size(12.5)
                            .text_color(p.faint),
                    ),
            )
            .child(
                kui_ui::text_el(ui, item.opening)
                    .text_size(14.0)
                    .line_height(22.0)
                    .text_color(p.ink),
            )
            .child(
                kui_ui::text_el(ui, p2)
                    .text_size(14.0)
                    .line_height(22.0)
                    .text_color(p.secondary),
            )
            .child(
                kui_ui::div(ui)
                    .border_l_1()
                    .border_color(p.line)
                    .pl(12.0)
                    .py_pad(2.0)
                    .child(
                        kui_ui::text_el(ui, pull_quote)
                            .text_size(17.0)
                            .line_height(24.0)
                            .font_medium()
                            .text_color(p.ink),
                    ),
            )
            .child(
                kui_ui::text_el(ui, p3)
                    .text_size(14.0)
                    .line_height(22.0)
                    .text_color(p.secondary),
            );

        let close_lbl = kui::tr(ui, "Close article", "关闭文章");
        let sheet = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "article-sheet"))
            .role(kgpui::Role.Dialog)
            .aria_label(item.title)
            .relative()
            .w(cur_w)
            .h(cur_h)
            .rounded(radius)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .overflow_hidden()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(base, "article-reading"))
                    .size_full()
                    .overflow_y_scroll()
                    .flex_col()
                    .child(render_hero(ui, item, st.shown, cur_w, 2.25, radius, true))
                    .child(body_el),
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(0.0)
                    .left(0.0)
                    .h(3.0)
                    .w(cur_w * 0.32)
                    .bg(p.bright)
                    .opacity(show_body),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(close_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(close_lbl)
                    .tab_index(0)
                    .absolute()
                    .right(12.0)
                    .top(12.0)
                    .size(34.0)
                    .rounded_full()
                    .bg(kgpui::white().opacity(0.86))
                    .hover_bg(kgpui::white())
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .opacity(show_close)
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, kgpui::black())),
            );

        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(backdrop_eid)
                .overlay()
                .absolute()
                .top(-50.0)
                .left(-120.0)
                .right(-120.0)
                .bottom(-50.0)
                .bg(kgpui::black().opacity(0.52 * t))
                .flex_col()
                .items_center()
                .justify_center()
                .child(sheet),
        );
    }

    wrap
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:card_to_article");
    var st = new("card-to-article");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.selected = (r.int_val & 15) - 1;
            st.shown = ((r.int_val >> 4) & 15) - 1;
            st.movement = r.primary_slide;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = ((st.selected + 1) & 15) | (((st.shown + 1) & 15) << 4);
        r.primary_slide = st.movement;
    }
    el
}
