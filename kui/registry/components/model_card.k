// ModelCard (ModelSheet) — Inspect a model's capabilities, compare specs, and estimate monthly spend.
// Direct pure-K port of upstream KUI `registry/src/components/model_card.rs`
// and `apps/story/src/family_story/operations.rs` ("model-card").

namespace kui_model_card;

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

struct Model {
    name: const u8[:],
    provider: const u8[:],
    context: i64,
    max_output: i64,
    input_rate: f32,
    output_rate: f32,
    code_score: f32,
    reason_score: f32,
}

struct ModelChanged {
    index: i64,
}

struct ModelSheet {
    id_str: const u8[:],
    selected: i64 = 0,
    comparison: i64 = -1, // -1 if off, else 0..3
    volume: i64 = 100,    // 1..1000 (millions of tokens)
}

fn new(id: const u8[:] = "model-card") -> ModelSheet {
    ModelSheet {
        id_str: id,
        selected: 0,
        comparison: -1,
        volume: 100,
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn format_tokens(count: i64) -> u8[..32] {
    let raw = int_to_str(max(0, count));
    var out: u8[..32] = [];
    let n = raw.len;
    for i in 0..n {
        if i > 0 && ((n - i) % 3) == 0 {
            out.append(",");
        }
        out.push(raw[i]);
    }
    out
}

fn format_dollars(amount: f64) -> u8[..32] {
    let cents = max(0, round((amount * 100.0) as f32) as i64);
    let whole = cents / 100;
    let frac = cents % 100;
    let w_str = format_tokens(whole);
    var out: u8[..32] = [];
    out.append("$");
    out.append(w_str);
    out.append(".");
    if frac < 10 { out.append("0"); }
    out.append(int_to_str(frac));
    out
}

fn render(st: ModelSheet&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::theme_global().tokens.radius.md;
    let base = kui_ui::eid_hash(st.id_str);

    let models: Model[4] = [
        Model { name: "Claude Opus 5.5",   provider: "Anthropic", context: 1000000, max_output: 128000, input_rate: 5.0, output_rate: 25.0, code_score: 0.91, reason_score: 0.85 },
        Model { name: "Claude Sonnet 5.5", provider: "Anthropic", context: 1000000, max_output: 64000,  input_rate: 1.5, output_rate: 6.0,  code_score: 0.84, reason_score: 0.78 },
        Model { name: "GPT-6.1 Sol",       provider: "OpenAI",    context: 1000000, max_output: 128000, input_rate: 4.0, output_rate: 18.0, code_score: 0.73, reason_score: 0.67 },
        Model { name: "Gemini 4 Argon",    provider: "Google AI", context: 1000000, max_output: 64000,  input_rate: 2.0, output_rate: 12.0, code_score: 0.71, reason_score: 0.65 },
    ];

    // Model selector buttons
    for mi in 0..4 {
        let mid = kui_ui::eid_index(base, 10 + mi);
        if ui.was_clicked(mid) && st.selected != mi {
            st.selected = mi;
            st.comparison = -1;
        }
        let rid = kui_ui::eid_index(base, 20 + mi);
        if ui.was_clicked(rid) && mi != st.selected {
            st.comparison = mi;
        }
    }

    let cmp_id = kui_ui::eid_index(base, 1);
    if ui.was_clicked(cmp_id) {
        if st.comparison >= 0 {
            st.comparison = -1;
        } else {
            st.comparison = (st.selected + 1) % 4;
        }
    }

    // Volume slider scrub
    let vol_id = kui_ui::eid_index(base, 2);
    if ui.was_clicked(vol_id) || (ui.mouse_down_left && ui.is_hovered(vol_id)) {
        let vb = ui.bounds_of(vol_id);
        if vb.size.width > 1.0 {
            let frac = kui_ui::clamp01((ui.mouse_pos.x - vb.origin.x) / vb.size.width);
            st.volume = max(1, min(1000, round(1.0 + 999.0 * frac) as i64));
        }
    }

    let m = models[max(0, min(3, st.selected))];

    // Animated price transition via Slide
    let pr_eid = kui_ui::eid_child(base, "price-slide");
    var disp_in_rate: f32 = m.input_rate;
    var pr_anim = false;
    {
        let ps .= ui.state_of(pr_eid);
        if !ps.initialized {
            ps.initialized = true;
            ps.primary_slide.reset(m.input_rate);
        } else {
            ps.primary_slide.duration(m.input_rate, 0.24, rm);
        }
        let pv, pa = ps.primary_slide.value(rm);
        disp_in_rate = pv;
        pr_anim = pa;
    }
    if pr_anim { ui.request_animation_frame(); }

    // Selector pills row
    var tabs = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    for mi in 0..4 {
        let mid = kui_ui::eid_index(base, 10 + mi);
        let act = st.selected == mi;
        tabs = tabs.child(
            kui_ui::div(ui)
                .id_u64(mid)
                .role(kgpui::Role.Button)
                .aria_label(models[mi].name)
                .tab_index(0)
                .h(30.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(radius)
                .bg(if act { p.bright } else { p.panel })
                .when(!act) { it.hover_bg(p.hover) }
                .border_1()
                .border_color(if act { p.bright } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, models[mi].name).text_size(12.0).font_medium().text_color(if act { p.inverse } else { p.ink }).whitespace_nowrap())
        );
    }

    let bm, has_bm = kui::infer_app_brand(m.name);
    let mark_el = if has_bm {
        kui::brand_mark_el(ui, bm, 22.0, p.ink)
    } else {
        kui::pro_person_avatar(ui, m.name, 26.0, false, kui::ProPresence.Hidden)
    };

    let cmp_active = st.comparison >= 0;
    let header_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(mark_el)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(1.0)
                .child(kui_ui::text_el(ui, m.name).text_size(15.0).font_semibold().text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, m.provider).text_size(12.0).text_color(p.secondary).truncate())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(cmp_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Compare", "比较"))
                .tab_index(0)
                .h(30.0)
                .px_pad(11.0)
                .flex_none()
                .rounded(radius)
                .bg(if cmp_active { p.bright } else { p.panel })
                .when(!cmp_active) { it.hover_bg(p.hover) }
                .border_1()
                .border_color(if cmp_active { p.bright } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compare", "比较")).text_size(12.0).font_medium().text_color(if cmp_active { p.inverse } else { p.ink }).whitespace_nowrap())
        );

    let desc = kui::tr(
        ui,
        "Illustrative model profile for reasoning, code, and document tasks. Prices and scores are sample data.",
        "面向推理、代码和文档任务的演示档案。价格和评分均为样例数据。",
    );

    let features = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0)
        .child(kui::pro_badge(ui, kui::tr(ui, "Text", "文本"), kui::ProTone.Neutral, false))
        .child(kui::pro_badge(ui, kui::tr(ui, "Image", "图像"), kui::ProTone.Neutral, false))
        .child(kui::pro_badge(ui, kui::tr(ui, "Tools", "工具"), kui::ProTone.Neutral, false));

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
        .child(tabs)
        .child(header_row)
        .child(kui_ui::text_el(ui, desc).text_size(12.0).text_color(p.secondary))
        .child(features)
        .child(kui::ops_divider(ui));

    if cmp_active {
        let other = models[max(0, min(3, st.comparison))];
        var rival_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
        for mi in 0..4 {
            if mi == st.selected { continue; }
            let rid = kui_ui::eid_index(base, 20 + mi);
            let act = st.comparison == mi;
            rival_row = rival_row.child(
                kui_ui::div(ui)
                    .id_u64(rid).role(kgpui::Role.Button).aria_label(models[mi].name).tab_index(0)
                    .h(28.0).px_pad(10.0).flex_none().rounded(radius)
                    .bg(if act { p.bright } else { p.stage })
                    .border_1().border_color(if act { p.bright } else { p.line })
                    .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, models[mi].name).text_size(11.5).font_medium().text_color(if act { p.inverse } else { p.ink }).whitespace_nowrap())
            );
        }

        let cmp_head = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).flex_1())
            .child(kui_ui::div(ui).w(124.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, m.name).text_size(12.0).font_semibold().text_color(p.ink).truncate()))
            .child(kui_ui::div(ui).w(124.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, other.name).text_size(12.0).font_semibold().text_color(p.ink).truncate()));

        let rows_lbl: const u8[:][4] = [
            kui::tr(ui, "Context", "上下文"),
            kui::tr(ui, "Max output", "输出上限"),
            kui::tr(ui, "Input / 1M", "每百万输入"),
            kui::tr(ui, "Output / 1M", "每百万输出"),
        ];
        card = card.child(rival_row).child(cmp_head);
        for ri in 0..4 {
            let va: u8[..32] = match ri {
                0 => format_tokens(m.context),
                1 => format_tokens(m.max_output),
                2 => format_dollars(m.input_rate),
                _ => format_dollars(m.output_rate),
            };
            let vb: u8[..32] = match ri {
                0 => format_tokens(other.context),
                1 => format_tokens(other.max_output),
                2 => format_dollars(other.input_rate),
                _ => format_dollars(other.output_rate),
            };
            card = card.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, rows_lbl[ri]).text_size(12.5).text_color(p.ink)))
                    .child(kui_ui::div(ui).w(124.0).flex_none().flex_row().justify_end().child(kui::pro_badge(ui, va, kui::ProTone.Neutral, false)))
                    .child(kui_ui::div(ui).w(124.0).flex_none().flex_row().justify_end().child(kui::pro_badge(ui, vb, kui::ProTone.Neutral, false)))
            );
        }
    } else {
        var price_buf: u8[..96] = [];
        price_buf.append(kui::tr(ui, "Input / output per million", "每百万输入 / 输出"));
        price_buf.append(" · ");
        price_buf.append(format_dollars(disp_in_rate));
        price_buf.append(" / ");
        price_buf.append(format_dollars(m.output_rate));

        var vol_buf: u8[..24] = [];
        vol_buf.append(int_to_str(st.volume));
        vol_buf.append("M");

        let vol_frac = kui_ui::clamp01((st.volume - 1) / 999.0);
        let est_cost = (st.volume as f64) * (m.input_rate * 0.8 + m.output_rate * 0.2);

        var code_lbl: u8[..48] = [];
        code_lbl.append(kui::tr(ui, "Code", "代码"));
        code_lbl.append(" · ");
        code_lbl.append(int_to_str(round(m.code_score * 100.0) as i64));
        code_lbl.append("%");

        var reas_lbl: u8[..48] = [];
        reas_lbl.append(kui::tr(ui, "Reasoning", "推理"));
        reas_lbl.append(" · ");
        reas_lbl.append(int_to_str(round(m.reason_score * 100.0) as i64));
        reas_lbl.append("%");

        card = card
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(120.0).flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Context window", "上下文窗口")).text_size(12.0).text_color(p.secondary))
                            .child(kui_ui::text_el(ui, format_tokens(m.context)).text_size(15.0).font_semibold().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(120.0).flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Max output", "输出上限")).text_size(12.0).text_color(p.secondary))
                            .child(kui_ui::text_el(ui, format_tokens(m.max_output)).text_size(15.0).font_semibold().text_color(p.ink))
                    )
            )
            .child(kui_ui::text_el(ui, price_buf).text_size(12.0).text_color(p.secondary))
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Monthly volume", "每月用量")).text_size(12.0).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, vol_buf).text_size(14.0).font_semibold().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(vol_id)
                    .role(kgpui::Role.Slider)
                    .aria_label(kui::tr(ui, "Monthly volume", "每月用量"))
                    .tab_index(0)
                    .w_full()
                    .h(24.0)
                    .px_pad(6.0)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(
                        kui_ui::div(ui)
                            .relative()
                            .w_full()
                            .h(4.0)
                            .rounded_full()
                            .bg(p.stage)
                            .child(kui_ui::div(ui).h_full().w_pct(vol_frac).rounded_full().bg(p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .absolute()
                                    .top(-4.0)
                                    .left(vol_frac * 460.0)
                                    .size(12.0)
                                    .rounded_full()
                                    .bg(p.ink)
                            )
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Estimated monthly cost", "预估月费用")).text_size(12.0).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, format_dollars(est_cost)).text_size(15.0).font_semibold().text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, code_lbl).text_size(12.0).text_color(p.secondary))
                    .child(kui::pro_spring_bar(ui, m.code_score, p.success, 6.0))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, reas_lbl).text_size(12.0).text_color(p.secondary))
                    .child(kui::pro_spring_bar(ui, m.reason_score, p.success, 6.0))
            );
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:model-card");
    var sel: i64 = 0;
    var cmp: i64 = -1;
    var vol: i64 = 100;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // pack: sel + (cmp+1)*10 + vol*100
            r.int_val = 100 * 100;
        }
        let v = r.int_val;
        sel = v % 10;
        cmp = ((v / 10) % 10) - 1;
        vol = max(1, min(1000, v / 100));
    }
    var st = ModelSheet {
        id_str: "model-card",
        selected: sel,
        comparison: cmp,
        volume: vol,
    };
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.int_val = st.selected + (st.comparison + 1) * 10 + st.volume * 100;
    }
    el
}
