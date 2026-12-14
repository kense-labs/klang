// SourceCards (CitationShelf) — Browse references associated with an answer and inspect a source.
// Direct pure-K port of upstream KUI `registry/src/components/source_cards.rs`
// and `apps/story/src/family_story/operations.rs` ("source-cards").

namespace kui_source_cards;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct Citation {
    domain: const u8[:],
    title: const u8[:],
    passage: const u8[:],
    url: const u8[:],
}

enum SearchState {
    Searching,
    Ready,
    Failed,
    Empty,
}

enum SourceEvent {
    Open,
    Retry,
}

struct CitationShelf {
    id_str: const u8[:],
    state: SearchState = SearchState.Ready,
    show_all: bool = false,
    selected: i64 = 0,
    opened_idx: i64 = -1,
    retry_start: f64 = -1.0,
}

fn new(id: const u8[:] = "source-cards") -> CitationShelf {
    CitationShelf {
        id_str: id,
        state: SearchState.Ready,
        show_all: false,
        selected: 0,
        opened_idx: -1,
        retry_start: -1.0,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn site_mark(ui: kui_ui::Ui&, domain: const u8[:], size_px: f32) -> kui_ui::El {
    let p = kui::paint_get();
    if domain == "stripe.com" { return kui::brand_mark_el(ui, kui::BrandMark.Stripe, size_px, p.ink); }
    if domain == "github.com" { return kui::brand_mark_el(ui, kui::BrandMark.GitHub, size_px, p.ink); }
    if domain == "vercel.com" { return kui::brand_mark_el(ui, kui::BrandMark.Vercel, size_px, p.ink); }
    if domain == "linear.app" { return kui::brand_mark_el(ui, kui::BrandMark.Linear, size_px, p.ink); }
    if domain == "figma.com" { return kui::brand_mark_el(ui, kui::BrandMark.Figma, size_px, p.ink); }
    kui::pro_person_avatar(ui, domain, size_px + 3.0, false, kui::ProPresence.Hidden)
}

fn render(st: CitationShelf&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::theme_global().tokens.radius.md;
    let base = kui_ui::eid_hash(st.id_str);

    let sources: Citation[7] = [
        Citation {
            domain: "stripe.com",
            title: kui::tr(ui, "Check the webhook signatures", "检查 Webhook 签名"),
            passage: kui::tr(ui, "Use the unchanged raw request body to verify the signature.", "使用未经转换的原始请求体验证签名。"),
            url: "https://docs.stripe.com/webhooks/signature",
        },
        Citation {
            domain: "mozilla.org",
            title: "Request: text()",
            passage: kui::tr(ui, "Read the request body as UTF-8 text.", "将请求体读取为 UTF-8 文本。"),
            url: "https://developer.mozilla.org/en-US/docs/Web/API/Request/text",
        },
        Citation {
            domain: "github.com",
            title: kui::tr(ui, "Verifying signatures in App Router", "在 App Router 中验证签名"),
            passage: kui::tr(ui, "Check your route handler and signing secret.", "检查路由处理程序和签名密钥。"),
            url: "https://github.com/stripe/stripe-node",
        },
        Citation {
            domain: "vercel.com",
            title: "Vercel Functions",
            passage: kui::tr(ui, "Read the incoming Request in the handler.", "在处理程序中读取传入的 Request。"),
            url: "https://vercel.com/docs/functions",
        },
        Citation {
            domain: "linear.app",
            title: kui::tr(ui, "Troubleshoot a webhook", "排查 Webhook"),
            passage: kui::tr(ui, "Inspect the delivery and signing details.", "检查投递和签名详情。"),
            url: "https://linear.app/docs/api-and-webhooks",
        },
        Citation {
            domain: "w3.org",
            title: "Web API",
            passage: kui::tr(ui, "Reference material for web requests.", "网页请求参考资料。"),
            url: "https://www.w3.org/",
        },
        Citation {
            domain: "figma.com",
            title: "Webhooks",
            passage: kui::tr(ui, "Compare webhook payload and delivery details.", "对比 Webhook 请求和投递详情。"),
            url: "https://developers.figma.com/docs/rest-api/webhooks/",
        },
    ];

    let seg_live_id = kui_ui::eid_index(base, 1);
    let seg_fail_id = kui_ui::eid_index(base, 2);
    let seg_empty_id = kui_ui::eid_index(base, 3);
    let more_id = kui_ui::eid_index(base, 4);
    let open_id = kui_ui::eid_index(base, 5);
    let retry_id = kui_ui::eid_index(base, 6);

    if ui.was_clicked(seg_live_id) {
        st.state = SearchState.Ready;
        st.retry_start = -1.0;
    }
    if ui.was_clicked(seg_fail_id) {
        st.state = SearchState.Failed;
        st.retry_start = -1.0;
    }
    if ui.was_clicked(seg_empty_id) {
        st.state = SearchState.Empty;
        st.retry_start = -1.0;
    }
    if ui.was_clicked(more_id) {
        st.show_all = !st.show_all;
    }
    if ui.was_clicked(retry_id) {
        st.state = SearchState.Searching;
        st.retry_start = kui_ui::now_secs();
    }
    if ui.was_clicked(open_id) && st.selected >= 0 {
        st.opened_idx = st.selected;
    }

    // Complete simulated retry search after 0.35s
    if st.state == SearchState.Searching {
        if rm || (st.retry_start > 0.0 && (kui_ui::now_secs() - st.retry_start) >= 0.35) {
            st.state = SearchState.Ready;
            st.retry_start = -1.0;
        } else {
            ui.request_animation_frame();
        }
    }

    var hovered: i64 = -1;
    let has_sources = st.state == SearchState.Ready;
    let shown_count: i64 = if !has_sources { 0 } else if st.show_all { 7 } else { 3 };
    for i in 0..shown_count {
        let cid = kui_ui::eid_index(base, 20 + i);
        if ui.was_clicked(cid) {
            st.selected = i;
            st.opened_idx = -1;
            if i >= 3 { st.show_all = true; }
        }
        if ui.is_hovered(cid) { hovered = i; }
    }
    let current = if hovered >= 0 { hovered } else { st.selected };

    let state_lbl = match st.state {
        Searching => kui::tr(ui, "Searching", "搜索中"),
        Ready => kui::tr(ui, "Sources", "引用来源"),
        Failed => kui::tr(ui, "Search failed", "搜索失败"),
        Empty => kui::tr(ui, "No results", "无搜索结果"),
    };
    let query = kui::tr(
        ui,
        "Why does my Stripe webhook fail signature verification in a Next.js route handler?",
        "为什么 Stripe Webhook 在 Next.js 路由中无法通过签名验证？",
    );

    // Status row
    var meta_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
    if st.state == SearchState.Searching {
        meta_row = meta_row.child(kui::glyph_icon(ui, kui::Glyph.Search, 14.0, p.secondary));
    }
    let badge_cnt: i64 = if has_sources { 7 } else { 0 };
    meta_row = meta_row
        .child(kui_ui::text_el(ui, state_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        .child(kui::pro_badge(ui, int_to_str(badge_cnt), kui::ProTone.Neutral, false));

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(540.0)
        .p(20.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(12.0)
        .child(kui_ui::text_el(ui, query).text_size(15.5).font_semibold().text_color(p.ink))
        .child(meta_row);

    // 2-column citation grid
    if has_sources {
        let total_cards: i64 = shown_count + 1; // +1 for More / Show less card
        let cols: i64 = if ui.viewport_w < 420.0 { 1 } else { 2 };
        let rows_n: i64 = (total_cards + cols - 1) / cols;
        var grid = kui_ui::div(ui).w_full().flex_col().gap(8.0);

        for ri in 0..rows_n {
            var line = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
            for ci in 0..cols {
                let slot = ri * cols + ci;
                if slot < shown_count {
                    let s = sources[slot];
                    let cid = kui_ui::eid_index(base, 20 + slot);
                    let is_cur = current == slot;
                    line = line.child(
                        kui_ui::div(ui)
                            .id_u64(cid)
                            .role(kgpui::Role.Button)
                            .aria_label(s.title)
                            .tab_index(0)
                            .flex_1()
                            .min_w(0.0)
                            .min_h(82.0)
                            .p(12.0)
                            .rounded(radius)
                            .bg(p.panel)
                            .hover_bg(p.hover)
                            .border_1()
                            .border_color(if is_cur { p.ink } else { p.line })
                            .flex_col()
                            .items_start()
                            .gap(8.0)
                            .cursor_pointer()
                            .focus_ring(p.focus)
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .flex_row()
                                    .items_center()
                                    .gap(6.0)
                                    .child(site_mark(ui, s.domain, 15.0))
                                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, s.domain).text_size(11.5).text_color(p.secondary).truncate()))
                                    .child(kui::pro_badge(ui, int_to_str(slot + 1), kui::ProTone.Neutral, false))
                            )
                            .child(kui_ui::text_el(ui, s.title).text_size(13.0).font_medium().text_color(p.ink))
                    );
                } else if slot == shown_count {
                    var more_card = kui_ui::div(ui)
                        .id_u64(more_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "More sources", "更多来源"))
                        .tab_index(0)
                        .flex_1()
                        .min_w(0.0)
                        .min_h(82.0)
                        .p(12.0)
                        .rounded(radius)
                        .bg(p.panel)
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(p.line)
                        .flex_col()
                        .items_start()
                        .justify_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .focus_ring(p.focus);
                    if !st.show_all {
                        var mini = kui_ui::div(ui).flex_row().items_center().gap(4.0);
                        for mi in 3..6 {
                            mini = mini.child(site_mark(ui, sources[mi].domain, 14.0));
                        }
                        var more_title: u8[..32] = [];
                        more_title.append("+4 ");
                        more_title.append(kui::tr(ui, "more", "个来源"));
                        more_card = more_card
                            .child(mini)
                            .child(kui_ui::text_el(ui, more_title).text_size(13.0).font_semibold().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "vercel.com, linear.app, w3.org, figma.com").text_size(11.0).text_color(p.secondary).truncate());
                    } else {
                        more_card = more_card.child(kui_ui::text_el(ui, kui::tr(ui, "Show less", "收起")).text_size(13.0).font_semibold().text_color(p.ink));
                    }
                    line = line.child(more_card);
                }
            }
            grid = grid.child(line);
        }
        card = card.child(grid);

        if current >= 0 && current < 7 {
            let sel_src = sources[current];
            var det_card = kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .rounded(radius)
                .bg(p.stage)
                .flex_col()
                .gap(6.0)
                .child(kui_ui::text_el(ui, sel_src.title).text_size(13.5).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, sel_src.passage).text_size(12.5).text_color(p.secondary))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(open_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Open source", "打开来源"))
                                .tab_index(0)
                                .h(28.0)
                                .px_pad(10.0)
                                .flex_none()
                                .rounded(radius)
                                .bg(p.panel)
                                .hover_bg(p.hover)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .cursor_pointer()
                                .focus_ring(p.focus)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Open source", "打开来源")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .child(kui_ui::text_el(ui, sel_src.url).text_size(11.0).text_color(p.faint).truncate())
                        )
                );
            card = card.child(det_card);
        }
    }

    if st.state == SearchState.Failed {
        card = card.child(
            kui_ui::div(ui)
                .id_u64(retry_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Retry", "重试"))
                .tab_index(0)
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(radius)
                .bg(p.panel)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    // Story segmented mode switcher above
    let seg_labels: const u8[:][3] = [
        kui::tr(ui, "Live", "实时"),
        kui::tr(ui, "Failed", "失败"),
        kui::tr(ui, "No results", "无结果"),
    ];
    let seg_ids: u64[3] = [seg_live_id, seg_fail_id, seg_empty_id];
    let sel_seg: i64 = match st.state {
        Failed => 1,
        Empty => 2,
        _ => 0,
    };

    var seg = kui_ui::div(ui)
        .p(3.0)
        .rounded(radius)
        .bg(p.stage)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(3.0);

    for si in 0..3 {
        let act = sel_seg == si;
        seg = seg.child(
            kui_ui::div(ui)
                .id_u64(seg_ids[si])
                .role(kgpui::Role.Button)
                .aria_label(seg_labels[si])
                .tab_index(0)
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(radius - 2.0)
                .bg(if act { p.panel } else { kgpui::transparent_black() })
                .when(act) { it.border_1().border_color(p.line) }
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, seg_labels[si]).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(seg)
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:source-cards");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var st_idx: i64 = 1; // Ready
    var show_all: bool = false;
    var sel: i64 = 0;
    var opened: i64 = -1;
    var r_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: st_idx + (sel+1)*10 + (opened+1)*100
            r.int_val = 1 + 10;
            r.bool_val = false;
        }
        let v = r.int_val;
        st_idx = v % 10;
        sel = ((v / 10) % 10) - 1;
        opened = ((v / 100) % 10) - 1;
        show_all = r.bool_val;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        r_start = rc.clock.start_secs;
    }

    let ss = match st_idx {
        0 => SearchState.Searching,
        1 => SearchState.Ready,
        2 => SearchState.Failed,
        _ => SearchState.Empty,
    };
    var st = CitationShelf {
        id_str: "source-cards",
        state: ss,
        show_all: show_all,
        selected: sel,
        opened_idx: opened,
        retry_start: r_start,
    };
    let el = st.render(ui);

    let out_idx: i64 = match st.state {
        Searching => 0,
        Ready => 1,
        Failed => 2,
        Empty => 3,
    };
    {
        let r .= ui.state_of(sid);
        r.int_val = out_idx + (st.selected + 1) * 10 + (st.opened_idx + 1) * 100;
        r.bool_val = st.show_all;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.retry_start;
    }
    el
}
