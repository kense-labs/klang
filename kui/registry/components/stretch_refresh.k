// A scrollable feed with a resisted pull gesture and asynchronous refresh.
// Direct pure-K port of upstream KUI `registry/src/components/stretch_refresh.rs`
// and `apps/story/src/extra_story/stretch_refresh.rs`.

namespace kui_stretch_refresh;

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
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let DEFAULT_THRESHOLD: f32 = 72.0;

fn resisted(raw: f32, threshold: f32) -> f32 {
    let cap = threshold * 1.8;
    let r = max(0.0, raw);
    return cap * (1.0 - exp(-r * 0.70 / cap));
}

fn paint_refresh_mark(ui: kui_ui::Ui&, ink: kgpui::Hsla, turns: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 9.0;
    let cy: f32 = 9.0;
    let ang_rot = turns * 6.2831853;
    let sn = sin(ang_rot);
    let cs = cos(ang_rot);

    pb.reset();
    for i in 0..33 {
        let deg: f32 = 12.0 + i * (310.0 / 32.0);
        let rad = deg * 0.017453292;
        let x0 = 5.7 * cos(rad);
        let y0 = 5.7 * sin(rad);
        let pt = kgpui::Point { x: cx + x0 * cs - y0 * sn, y: cy + x0 * sn + y0 * cs };
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    let rx = 5.7 * cs - (-3.1) * sn;
    let ry = 5.7 * sn + (-3.1) * cs;
    pb.line_to(kgpui::Point { x: cx + rx, y: cy + ry });
    pb.stroke_into(dl, 1.45, ink, false);

    // Arrowhead
    pb.reset();
    let a0x = 1.8 * cs - (-3.1) * sn;
    let a0y = 1.8 * sn + (-3.1) * cs;
    let a2x = 5.7 * cs - (-7.0) * sn;
    let a2y = 5.7 * sn + (-7.0) * cs;
    pb.move_to(kgpui::Point { x: cx + a0x, y: cy + a0y });
    pb.line_to(kgpui::Point { x: cx + rx, y: cy + ry });
    pb.line_to(kgpui::Point { x: cx + a2x, y: cy + a2y });
    pb.stroke_into(dl, 1.45, ink, false);

    return kui_ui::canvas_el(ui, 18.0, 18.0, dl.vertices);
}

struct FeedRow {
    key: const u8[:],
    is_symbol: bool,
    c0: u32,
    c1: u32,
    glyph: kui::Glyph,
    name_en: const u8[:],
    name_zh: const u8[:],
    verb_en: const u8[:],
    verb_zh: const u8[:],
    subj_en: const u8[:],
    subj_zh: const u8[:],
    meta_en: const u8[:],
    meta_zh: const u8[:],
    quote_en: const u8[:],
    quote_zh: const u8[:],
    has_photo: bool,
    fresh: bool,
}

fn paint_feed_row(ui: kui_ui::Ui&, r: FeedRow, p: kui::Paint, r_surf: f32) -> kui_ui::El {
    var badge = kui_ui::div(ui)
        .flex_none()
        .size(32.0)
        .rounded_full()
        .overflow_hidden()
        .flex_row()
        .items_center()
        .justify_center();

    if !r.is_symbol {
        badge = badge.bg_gradient(kui_ui::rgb(r.c0), kui_ui::rgb(r.c1), 2.41);
    } else {
        let sym_col = kui_ui::rgb(r.c0);
        if r.glyph == kui::Glyph.FileText {
            badge = badge.child(kui::glyph_icon(ui, r.glyph, 17.0, p.secondary));
        } else {
            badge = badge.child(
                kui_ui::div(ui)
                    .size(17.0)
                    .rounded_full()
                    .border_1()
                    .border_color(sym_col)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(ui, r.glyph, 11.0, sym_col))
            );
        }
    }

    var headline: u8[>..] = [];
    format(
        headline,
        kui::tr(ui, r.name_en, r.name_zh),
        kui::tr(ui, r.verb_en, r.verb_zh),
        kui::tr(ui, r.subj_en, r.subj_zh),
    );

    var content = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(3.0)
        .child(
            kui_ui::text_el(ui, headline)
                .text_size(13.5)
                .text_color(p.ink)
        );

    let q_txt = kui::tr(ui, r.quote_en, r.quote_zh);
    if q_txt.len > 0 {
        content = content.child(
            kui_ui::div(ui)
                .mt(2.0)
                .pl(10.0)
                .border_l_1()
                .border_color(p.line)
                .child(
                    kui_ui::text_el(ui, q_txt)
                        .text_size(12.5)
                        .text_color(p.secondary)
                )
        );
    }
    if r.has_photo {
        content = content.child(
            kui_ui::div(ui)
                .mt(4.0)
                .w(140.0)
                .h(72.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg_gradient(kui_ui::rgb(0x819de5), kui_ui::rgb(0xf5b97c), 0.7)
        );
    }

    content = content.child(
        kui_ui::text_el(ui, kui::tr(ui, r.meta_en, r.meta_zh))
            .text_size(12.0)
            .text_color(p.faint)
    );

    return kui_ui::div(ui)
        .w_full()
        .px_pad(18.0)
        .py_pad(11.0)
        .flex_row()
        .items_start()
        .gap(12.0)
        .child(badge)
        .child(content);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let root_eid = kui_ui::eid_hash("stretch-refresh");
    let act_eid = kui_ui::eid_hash("stretch-refresh-action");
    let vp_eid = kui_ui::eid_hash("stretch-refresh-viewport");
    let reset_eid = kui_ui::eid_hash("stretch-refresh-reset");

    // Phases in root_eid.int_val:
    // 0 = Idle, 1 = Pulling, 2 = Refreshing, 3 = Result, 4 = ResultClosing
    // root_eid.bool_val = has_fresh_rows (can_reset)
    // root_eid.float_val = raw pull px
    // root_eid.primary_slide = distance
    // root_eid.secondary_slide = new row reveal (0..1)
    // root_eid.clock = status_clock
    var phase: i64 = 0;
    var has_fresh = false;
    var raw_pull: f32 = 0.0;
    var dist: f32 = 0.0;
    var row_frac: f32 = 1.0;
    var ticker: f32 = 0.0;
    var just_got_new = false;

    let clicked_refresh = ui.was_clicked(act_eid);
    let clicked_reset = ui.was_clicked(reset_eid);
    let wheel_dy = ui.wheel_delta_y();
    let vp_dragging = ui.dragging_eid == vp_eid && ui.mouse_down_left;

    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.bool_val = false;
            st.float_val = 0.0;
            st.primary_slide = kui_ui::slide_new(0.0);
            st.secondary_slide = kui_ui::slide_new(1.0);
        }

        phase = st.int_val;
        has_fresh = st.bool_val;
        raw_pull = st.float_val;

        if clicked_reset && has_fresh && phase != 2 {
            has_fresh = false;
            st.bool_val = false;
            phase = 0;
            st.int_val = 0;
            st.primary_slide.duration(0.0, 0.30, reduced);
        }

        if clicked_refresh && phase != 2 {
            phase = 2;
            st.int_val = 2;
            raw_pull = 0.0;
            st.float_val = 0.0;
            st.clock.restart(false);
            st.primary_slide.duration(DEFAULT_THRESHOLD + 32.0, 0.29, reduced);
        }

        // Direct pull drag on viewport
        if phase != 2 {
            if vp_dragging {
                let dy = ui.mouse_pos.y - ui.drag_start.y;
                if dy > 5.0 {
                    phase = 1;
                    st.int_val = 1;
                    raw_pull = dy;
                    st.float_val = raw_pull;
                    st.primary_slide.reset(resisted(raw_pull, DEFAULT_THRESHOLD));
                }
            } else if phase == 1 {
                if resisted(raw_pull, DEFAULT_THRESHOLD) >= DEFAULT_THRESHOLD {
                    phase = 2;
                    st.int_val = 2;
                    raw_pull = 0.0;
                    st.float_val = 0.0;
                    st.clock.restart(false);
                    st.primary_slide.duration(DEFAULT_THRESHOLD + 32.0, 0.29, reduced);
                } else {
                    phase = 0;
                    st.int_val = 0;
                    raw_pull = 0.0;
                    st.float_val = 0.0;
                    st.primary_slide.duration(0.0, 0.36, reduced);
                }
            } else if ui.is_hovered(vp_eid) && wheel_dy > 12.0 && phase == 0 {
                phase = 2;
                st.int_val = 2;
                st.clock.restart(false);
                st.primary_slide.duration(DEFAULT_THRESHOLD + 32.0, 0.29, reduced);
            }
        }

        let age = st.clock.age(false);
        if phase == 2 {
            if age >= 0.91 || reduced {
                phase = 3;
                st.int_val = 3;
                if !has_fresh {
                    has_fresh = true;
                    st.bool_val = true;
                    just_got_new = true;
                    st.secondary_slide.reset(0.0);
                    st.secondary_slide.duration(1.0, 0.39, reduced);
                }
                st.clock.restart(false);
                st.primary_slide.duration(52.0, 0.26, reduced);
            } else {
                ui.request_animation_frame();
            }
        } else if phase == 3 {
            if age >= 1.15 {
                phase = 4;
                st.int_val = 4;
                st.primary_slide.duration(0.0, 0.34, reduced);
            } else {
                ui.request_animation_frame();
            }
        }

        let dv, d_act = st.primary_slide.value(reduced);
        let rv, r_act = st.secondary_slide.value(reduced);
        dist = if reduced { 0.0 } else { max(0.0, dv) };
        row_frac = kui_ui::clamp01(rv);
        if phase == 4 && !d_act {
            phase = 0;
            st.int_val = 0;
        }
        if d_act || r_act || phase == 2 {
            ui.request_animation_frame();
        }
        ticker = if reduced { 0.0 } else { age - floor(age / 2.0) * 2.0 };
    }

    let busy = phase == 2;
    let is_result = phase == 3 || phase == 4;
    let status_txt = if busy {
        kui::tr(ui, "Refreshing", "正在刷新")
    } else if is_result {
        if just_got_new || has_fresh {
            kui::tr(ui, "3 new updates", "3 条新动态")
        } else {
            kui::tr(ui, "Up to date", "已是最新")
        }
    } else if phase == 1 && resisted(raw_pull, DEFAULT_THRESHOLD) >= DEFAULT_THRESHOLD {
        kui::tr(ui, "Release to refresh", "松手刷新")
    } else {
        kui::tr(ui, "Pull to refresh", "下拉刷新")
    };

    let subtitle_txt = if has_fresh {
        kui::tr(ui, "Updated just now", "刚刚更新")
    } else {
        kui::tr(ui, "Updated 14 min ago", "14 分钟前更新")
    };

    let header = kui_ui::div(ui)
        .w_full()
        .h(65.0)
        .flex_none()
        .pl(20.0)
        .pr(16.0)
        .bg(p.panel)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Workspace activity", "工作区动态"))
                        .text_size(16.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, subtitle_txt)
                        .text_size(12.0)
                        .text_color(p.faint)
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(act_eid)
                .flex_none()
                .size(36.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(act_eid) { p.hover } else { p.panel })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(paint_refresh_mark(ui, p.secondary, if busy { ticker * 1.5 } else { 0.0 }))
        );

    let progress = kui_ui::clamp01(resisted(raw_pull, DEFAULT_THRESHOLD) / DEFAULT_THRESHOLD);
    let show_ind = if reduced { busy || is_result } else { dist > 10.0 };
    let ind_op: f32 = if !show_ind { 0.0 } else if reduced { 1.0 } else { kui_ui::clamp01(dist / 32.0) };

    var indicator = kui_ui::div(ui)
        .absolute()
        .left(0.0)
        .right(0.0)
        .top(0.0)
        .h(if reduced { 34.0 } else { dist })
        .flex_col()
        .items_center()
        .justify_center()
        .gap(5.0)
        .opacity(ind_op);

    if !is_result {
        let part: f32 = if busy { 0.40 } else { progress };
        let cyc = ticker - floor(ticker);
        let left_f: f32 = if busy { (1.0 - abs(2.0 * cyc - 1.0)) * (1.0 - part) } else { (1.0 - part) * 0.5 };
        var bar = kui_ui::div(ui)
            .w(72.0)
            .h(2.0)
            .rounded_full()
            .bg(p.line.blend(p.faint.opacity(0.25)))
            .overflow_hidden()
            .flex_row();
        if left_f > 0.001 {
            bar = bar.child(kui_ui::div(ui).w_pct(left_f).h_full());
        }
        bar = bar.child(kui_ui::div(ui).w_pct(part).h_full().rounded_full().bg(p.secondary));
        indicator = indicator.child(bar);
    }

    var st_line = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0);
    if is_result {
        st_line = st_line.child(kui::glyph_icon(ui, kui::Glyph.Check, 12.0, p.secondary));
    }
    st_line = st_line.child(
        kui_ui::text_el(ui, status_txt)
            .text_size(12.0)
            .text_color(p.secondary)
            .whitespace_nowrap()
    );
    indicator = indicator.child(st_line);

    let incoming_rows: FeedRow[3] = [
        FeedRow {
            key: "reply-406", is_symbol: false, c0: 0xb474e0, c1: 0xa5d984, glyph: kui::Glyph.Check,
            name_en: "Eli Moore", name_zh: "伊莱·摩尔",
            verb_en: " replied on ", verb_zh: "回复了",
            subj_en: "Retry failed payments automatically", subj_zh: "自动重试失败付款",
            meta_en: "Checkout · Just now", meta_zh: "结账 · 刚刚",
            quote_en: "“Ready to ship after lunch.”", quote_zh: "“午餐后可以发布。”",
            has_photo: false, fresh: true,
        },
        FeedRow {
            key: "build-2421", is_symbol: true, c0: 0xe777a1, c1: 0xe777a1, glyph: kui::Glyph.Close,
            name_en: "Build 2421", name_zh: "构建 2421",
            verb_en: " failed on ", verb_zh: "未通过",
            subj_en: "main", subj_zh: "主分支",
            meta_en: "2 checkout tests · Just now", meta_zh: "2 个结账测试 · 刚刚",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: true,
        },
        FeedRow {
            key: "search-review", is_symbol: false, c0: 0xd9ed88, c1: 0x73d2c9, glyph: kui::Glyph.Check,
            name_en: "Ari Flores", name_zh: "阿里·弗洛雷斯",
            verb_en: " requested a review of ", verb_zh: "请求审阅",
            subj_en: "Search filters", subj_zh: "搜索筛选",
            meta_en: "Web app · Just now", meta_zh: "网页应用 · 刚刚",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: true,
        },
    ];

    let existing_rows: FeedRow[7] = [
        FeedRow {
            key: "merge-405", is_symbol: false, c0: 0xf8ca55, c1: 0x6e8bd6, glyph: kui::Glyph.Check,
            name_en: "Nora Chen", name_zh: "陈诺",
            verb_en: " merged ", verb_zh: "合并了",
            subj_en: "Retry failed payments automatically", subj_zh: "自动重试失败付款",
            meta_en: "Checkout · 14 min ago", meta_zh: "结账 · 14 分钟前",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: false,
        },
        FeedRow {
            key: "build-2420", is_symbol: true, c0: 0x59cf9d, c1: 0x59cf9d, glyph: kui::Glyph.Check,
            name_en: "Build 2420", name_zh: "构建 2420",
            verb_en: " passed on ", verb_zh: "已通过",
            subj_en: "staging", subj_zh: "预发布环境",
            meta_en: "Deploys · 22 min ago", meta_zh: "部署 · 22 分钟前",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: false,
        },
        FeedRow {
            key: "roadmap", is_symbol: false, c0: 0xd854c5, c1: 0x66dd9d, glyph: kui::Glyph.Check,
            name_en: "Theo Martin", name_zh: "西奥·马丁",
            verb_en: " commented on ", verb_zh: "评论了",
            subj_en: "Q4 planning notes", subj_zh: "第四季度计划",
            meta_en: "Planning · 38 min ago", meta_zh: "规划 · 38 分钟前",
            quote_en: "“Can we move search up a week? The new filters depend on it.”",
            quote_zh: "“可以把搜索提前一周吗？新的筛选功能依赖它。”",
            has_photo: false, fresh: false,
        },
        FeedRow {
            key: "invoice-2041", is_symbol: true, c0: 0xa7a7a7, c1: 0xa7a7a7, glyph: kui::Glyph.FileText,
            name_en: "Marlow Supply", name_zh: "玛洛供应",
            verb_en: " paid invoice ", verb_zh: "支付了发票 ",
            subj_en: "INV-2041", subj_zh: "INV-2041",
            meta_en: "$4,720.00 · 1 hr ago", meta_zh: "$4,720.00 · 1 小时前",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: false,
        },
        FeedRow {
            key: "interior", is_symbol: false, c0: 0x819de5, c1: 0xf5b97c, glyph: kui::Glyph.Check,
            name_en: "Maya Park", name_zh: "朴美雅",
            verb_en: " shared an artwork for ", verb_zh: "分享了一幅画到",
            subj_en: "Spring lookbook", subj_zh: "春季图集",
            meta_en: "Brand · 2 hr ago", meta_zh: "品牌 · 2 小时前",
            quote_en: "", quote_zh: "",
            has_photo: true, fresh: false,
        },
        FeedRow {
            key: "calendar", is_symbol: false, c0: 0xb474e0, c1: 0xa5d984, glyph: kui::Glyph.Check,
            name_en: "Eli Moore", name_zh: "伊莱·摩尔",
            verb_en: " closed ", verb_zh: "关闭了",
            subj_en: "Calendar focus jumps in Safari", subj_zh: "Safari 日历焦点跳动",
            meta_en: "Web app · 3 hr ago", meta_zh: "网页应用 · 3 小时前",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: false,
        },
        FeedRow {
            key: "notes", is_symbol: false, c0: 0xd9ed88, c1: 0x73d2c9, glyph: kui::Glyph.Check,
            name_en: "Ari Flores", name_zh: "阿里·弗洛雷斯",
            verb_en: " published ", verb_zh: "发布了",
            subj_en: "September release notes", subj_zh: "九月发布说明",
            meta_en: "Docs · Yesterday", meta_zh: "文档 · 昨天",
            quote_en: "", quote_zh: "",
            has_photo: false, fresh: false,
        },
    ];

    let row_spread: f32 = if phase == 1 { min(1.4, dist / DEFAULT_THRESHOLD) * 6.0 } else { 0.0 };
    var list_el = kui_ui::div(ui)
        .w_full()
        .pt(4.0)
        .pb(12.0)
        .flex_col()
        .gap(row_spread);

    if has_fresh {
        for i in 0..3 {
            let item_el = paint_feed_row(ui, incoming_rows[i], p, r_surf);
            list_el = list_el.child(
                kui_ui::div(ui)
                    .w_full()
                    .relative()
                    .top(-6.0 * (1.0 - row_frac))
                    .opacity(row_frac)
                    .child(item_el)
            );
        }
    }
    for i in 0..7 {
        list_el = list_el.child(paint_feed_row(ui, existing_rows[i], p, r_surf));
    }

    var viewport = kui_ui::div(ui)
        .id_u64(vp_eid)
        .absolute()
        .left(0.0)
        .right(0.0)
        .top(dist)
        .bottom(0.0)
        .bg(p.panel)
        .overflow_y_scroll()
        .cursor_grab()
        .child(list_el);
    if dist > 0.5 {
        viewport = viewport.rounded_tl(r_surf).rounded_tr(r_surf);
    }

    let panel = kui_ui::div(ui)
        .id_u64(root_eid)
        .w_full()
        .max_w(376.0)
        .h(392.0)
        .flex_none()
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.stage)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(
            kui_ui::div(ui)
                .relative()
                .w_full()
                .flex_1()
                .min_h(0.0)
                .overflow_hidden()
                .child(indicator)
                .child(viewport)
        );

    let reset_btn = kui_ui::div(ui)
        .id_u64(reset_eid)
        .flex_none()
        .h(32.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if has_fresh && ui.is_hovered(reset_eid) { p.hover } else { kui_ui::transparent_black() })
        .opacity(if has_fresh { 1.0 } else { 0.48 })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置"))
                .text_size(13.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(panel)
        .child(reset_btn);
}
