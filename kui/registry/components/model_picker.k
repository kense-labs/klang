// Interactive LLM selector menu with spring capability bars, thinking effort, and rolling cost.
// Pure-K port of KUI registry/src/components/model_picker.rs.

namespace kui_model_picker;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_BULB: const u8[:] = "<path d=\"M9 18h6M10 21h4M12 3a6 6 0 0 0-4 10.5c.6.5 1 1.2 1 2v.5h6v-.5c0-.8.4-1.5 1-2A6 6 0 0 0 12 3Z\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_RETURN_KEY: const u8[:] = "<path d=\"M12.5 3.5v4a2 2 0 0 1-2 2H4m0 0 2.8-2.8M4 9.5l2.8 2.8\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

enum ThinkingEffort {
    Low,
    Medium,
    High,
}

enum ModelMenuAlign {
    Start,
    End,
}

enum ModelMenuSide {
    Bottom,
    Top,
}

struct PickerModelMetrics {
    speed: i64 = 3,
    quality: i64 = 3,
    cost: i64 = 3,
    latency_ms: i64 = 900,
    price_per_m: f64 = 15.0,
}

struct PickerModel {
    id: u8[..24] = [],
    name: u8[..32] = [],
    provider: u8[..16] = [],
    description: u8[..32] = [],
    has_metrics: bool = false,
    metrics: PickerModelMetrics = PickerModelMetrics {},
}

root struct ModelPicker {
    initialized: bool = false,
    selected_idx: i64 = 1,
    inspected_idx: i64 = 1,
    pointing: bool = false,
    thinking: bool = false,
    effort: ThinkingEffort = ThinkingEffort.Medium,
    web_search: bool = false,
    open: bool = true,
    effort_slide: kui_ui::Slide = kui_ui::Slide {},
    bar_lit: kui_ui::Slide[6] = [
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
    ],
    bar_sp: kui_ui::Slide[6] = [
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
    ],
    bar_ql: kui_ui::Slide[6] = [
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
    ],
    bar_cs: kui_ui::Slide[6] = [
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
        kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {},
    ],
}

var g_picker: ModelPicker = ModelPicker {};

fn c16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 16 { dst.push(b); } } }
fn c24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 24 { dst.push(b); } } }
fn c32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 32 { dst.push(b); } } }

fn append_str_64(dst: u8[..64]&, s: const u8[:]) {
    for b in s { if dst.len < 64 { dst.push(b); } }
}

fn append_i64_64(dst: u8[..64]&, v_in: i64) {
    var v = v_in;
    if v == 0 { if dst.len < 64 { dst.push('0'); } return; }
    if v < 0 { if dst.len < 64 { dst.push('-'); } v = -v; }
    var tmp: u8[..20] = [];
    while v > 0 && tmp.len < 20 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 { i -= 1; if dst.len < 64 { dst.push(tmp[i]); } }
}

fn append_f1_64(dst: u8[..64]&, v: f64) {
    let tenths = ((v * 10.0) + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    append_i64_64(dst, whole);
    append_str_64(dst, ".");
    append_i64_64(dst, frac);
}

fn effort_latency_mult(e: ThinkingEffort) -> f64 {
    match e {
        .Low => 1.6,
        .Medium => 2.5,
        .High => 4.0,
    }
}

fn effort_price_mult(e: ThinkingEffort) -> f64 {
    match e {
        .Low => 1.15,
        .Medium => 1.35,
        .High => 1.60,
    }
}

fn effort_label(ui: kui_ui::Ui&, e: ThinkingEffort) -> const u8[:] {
    match e {
        .Low => kui::tr(ui, "Low", "低"),
        .Medium => kui::tr(ui, "Medium", "中"),
        .High => kui::tr(ui, "High", "高"),
    }
}

fn compute_effective_tray_stats(
    met: PickerModelMetrics,
    thinking: bool,
    effort: ThinkingEffort,
    web_search: bool,
) -> f64, f64 {
    let base_secs = met.latency_ms / 1000.0;
    let mult = if thinking { effort_latency_mult(effort) } else { 1.0 };
    let search_overhead = if web_search { 0.35 } else { 0.0 };
    let secs = base_secs * mult + search_overhead;
    let price = if thinking { met.price_per_m * effort_price_mult(effort) } else { met.price_per_m };
    return secs, price;
}

fn make_model(
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    desc: const u8[:],
    has_m: bool,
    sp: i64,
    ql: i64,
    cs: i64,
    lat: i64,
    price: f64,
) -> PickerModel {
    var m = PickerModel {
        has_metrics: has_m,
        metrics: PickerModelMetrics { speed: sp, quality: ql, cost: cs, latency_ms: lat, price_per_m: price },
        ..
    };
    c24(m.id, id);
    c32(m.name, name);
    c16(m.provider, provider);
    c32(m.description, desc);
    m
}

fn default_models() -> PickerModel[..6] {
    var out: PickerModel[..6] = [];
    out.push(make_model("claude-opus", "Claude Opus 4.5", "claude", "Hardest problems", true, 2, 5, 5, 2100, 25.0));
    out.push(make_model("claude-sonnet", "Claude Sonnet 4.5", "claude", "Everyday work", true, 4, 4, 3, 900, 15.0));
    out.push(make_model("gpt-5", "GPT-5", "openai", "Broad reasoning", true, 4, 5, 4, 1050, 18.0));
    out.push(make_model("gemini-2.5-pro", "Gemini 2.5 Pro", "gemini", "2M context", true, 5, 4, 2, 480, 7.0));
    out.push(make_model("deepseek-r1", "DeepSeek R1", "deepseek", "Open weights", true, 3, 4, 1, 650, 2.0));
    out.push(make_model("auto", "Auto", "kense", "Picks per message", false, 0, 0, 0, 0, 0.0));
    out
}

fn render_bar(ui: kui_ui::Ui&, frac: f32, w_px: f32, track_col: kgpui::Hsla, fill_col: kgpui::Hsla) -> kui_ui::El {
    let f = kui_ui::clamp01(frac);
    kui_ui::div(ui)
        .w(w_px)
        .h(4.5)
        .rounded_full()
        .bg(track_col)
        .overflow_hidden()
        .child(kui_ui::div(ui).w(max(2.0, w_px * f)).h_full().rounded_full().bg(fill_col))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let narrow = ui.viewport_w < 410.0;
    let models = default_models();

    let base_eid = kui_ui::eid_hash("model_picker_root");
    let trigger_eid = kui_ui::eid_child(base_eid, "trigger");
    let opt_base = kui_ui::eid_child(base_eid, "opt");
    let eff_base = kui_ui::eid_child(base_eid, "eff");
    let think_row_eid = kui_ui::eid_child(base_eid, "row_think");
    let web_row_eid = kui_ui::eid_child(base_eid, "row_web");

    if !g_picker.initialized {
        g_picker.initialized = true;
        g_picker.selected_idx = 1;
        g_picker.inspected_idx = 1;
        g_picker.open = true;
        g_picker.effort_slide.reset(0.0);
        for mi in 0..6 {
            let is_lit = mi == 1;
            let scale: f32 = if is_lit { 1.0 } else { 0.42 };
            g_picker.bar_lit[mi].reset(if is_lit { 1.0 } else { 0.0 });
            if models[mi].has_metrics {
                g_picker.bar_sp[mi].reset((models[mi].metrics.speed / 5.0) * scale);
                g_picker.bar_ql[mi].reset((models[mi].metrics.quality / 5.0) * scale);
                g_picker.bar_cs[mi].reset((models[mi].metrics.cost / 5.0) * scale);
            }
        }
    }

    // 1. Handle interactions.
    if ui.was_clicked(trigger_eid) {
        g_picker.open = !g_picker.open;
        if g_picker.open {
            g_picker.inspected_idx = g_picker.selected_idx;
        }
    }

    var any_row_hov = false;
    if g_picker.open {
        for mi in 0..models.len {
            let oeid = kui_ui::eid_index(opt_base, mi);
            if ui.is_hovered(oeid) {
                any_row_hov = true;
                g_picker.inspected_idx = mi;
            }
            if ui.was_clicked(oeid) {
                g_picker.selected_idx = mi;
                g_picker.inspected_idx = mi;
            }
        }
        g_picker.pointing = any_row_hov;

        if ui.was_clicked(think_row_eid) {
            g_picker.thinking = !g_picker.thinking;
        }
        if ui.was_clicked(web_row_eid) {
            g_picker.web_search = !g_picker.web_search;
        }
        let eff_levels: ThinkingEffort[3] = [ThinkingEffort.Low, ThinkingEffort.Medium, ThinkingEffort.High];
        for ei in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(eff_base, ei)) {
                g_picker.effort = eff_levels[ei];
            }
        }
    }

    // 2. Render switches (outside any borrow).
    let think_sw_el, think_sw_chg = kui::pro_switch(ui, "mdp_sw_thinking", g_picker.thinking);
    let web_sw_el, web_sw_chg = kui::pro_switch(ui, "mdp_sw_web", g_picker.web_search);
    if think_sw_chg || web_sw_chg {
        ui.request_animation_frame();
    }

    // Update spring slides for effort fold & metric bars.
    g_picker.effort_slide.duration(if g_picker.thinking { 1.0 } else { 0.0 }, 0.22, rm);
    let eff_v, eff_a = g_picker.effort_slide.value(rm);
    let eff_t = kui_ui::clamp01(eff_v);
    var any_anim = eff_a;

    let active_idx = g_picker.inspected_idx % models.len;
    var lit_vals: f32[6] = [0.0; 6];
    var sp_vals: f32[6] = [0.0; 6];
    var ql_vals: f32[6] = [0.0; 6];
    var cs_vals: f32[6] = [0.0; 6];
    for mi in 0..models.len {
        let is_lit = mi == active_idx;
        let scale: f32 = if is_lit { 1.0 } else { 0.42 };
        g_picker.bar_lit[mi].duration(if is_lit { 1.0 } else { 0.0 }, 0.22, rm);
        let lv, la = g_picker.bar_lit[mi].value(rm);
        lit_vals[mi] = kui_ui::clamp01(lv);
        if la { any_anim = true; }

        if models[mi].has_metrics {
            let met = models[mi].metrics;
            let q_bonus: f32 = if g_picker.thinking && is_lit && met.quality < 5 { 0.12 } else { 0.0 };
            let t_sp: f32 = (met.speed / 5.0) * scale;
            let t_ql: f32 = min(1.0, met.quality / 5.0 + q_bonus) * scale;
            let t_cs: f32 = (met.cost / 5.0) * scale;

            g_picker.bar_sp[mi].duration(t_sp, 0.22, rm);
            g_picker.bar_ql[mi].duration(t_ql, 0.22, rm);
            g_picker.bar_cs[mi].duration(t_cs, 0.22, rm);
            let sv, sa = g_picker.bar_sp[mi].value(rm);
            let qv, qa = g_picker.bar_ql[mi].value(rm);
            let cv, ca = g_picker.bar_cs[mi].value(rm);
            sp_vals[mi] = kui_ui::clamp01(sv);
            ql_vals[mi] = kui_ui::clamp01(qv);
            cs_vals[mi] = kui_ui::clamp01(cv);
            if sa || qa || ca { any_anim = true; }
        }
    }
    if any_anim { ui.request_animation_frame(); }

    let selected_model = models[g_picker.selected_idx % models.len];
    let inspected_model = models[active_idx];

    // 3. Trigger pill inside compact composer bar (`demo_chrome`).
    let trig_icon = if g_picker.selected_idx == 5 {
        kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.text)
    } else {
        let bm, ok = kui::infer_app_brand(selected_model.provider);
        if ok { kui::brand_mark_el(ui, bm, 15.0, p.ink) } else { kui::pro_app_tile(ui, selected_model.provider, 18.0) }
    };

    var trigger_btn = kui_ui::div(ui)
        .id_u64(trigger_eid)
        .role(kgpui::Role.Button)
        .aria_label(selected_model.name)
        .tab_index(0)
        .h(28.0)
        .pl(6.0)
        .pr(7.0)
        .flex_none()
        .rounded(6.0)
        .bg(if g_picker.open { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(trig_icon)
        .child(
            kui_ui::text_el(ui, selected_model.name)
                .text_size(13.0)
                .font_medium()
                .text_color(if g_picker.open { p.strong } else { p.text })
                .whitespace_nowrap()
        );
    if g_picker.thinking {
        trigger_btn = trigger_btn.child(kui::pro_svg(ui, SVG_BULB, 14.0, 24.0, p.blue));
    }
    trigger_btn = trigger_btn.child(
        kui::pro_icon(ui, if g_picker.open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted)
    );

    let trigger_bar = kui_ui::div(ui)
        .w_full()
        .max_w(384.0)
        .p(10.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Ask anything…", "输入任意问题…")).px_pad(4.0).text_size(13.0).text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(trigger_btn)
                .child(
                    kui_ui::div(ui)
                        .size(28.0).flex_none().rounded(7.0).bg(p.primary)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, p.on_primary))
                )
        );

    // 4. Floating Menu Popover.
    var stack = kui_ui::div(ui).w_full().max_w(384.0).flex_col().gap(6.0).child(trigger_bar);

    if g_picker.open {
        // Header row (`MODEL` | `SPEED` `QUALITY` `COST`)
        var head = kui_ui::div(ui)
            .h(26.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "MODEL", "模型")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap());
        if !narrow {
            head = head.child(
                kui_ui::div(ui)
                    .flex_none().flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).w(44.0).flex_row().justify_center().child(kui_ui::text_el(ui, kui::tr(ui, "SPEED", "速度")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap()))
                    .child(kui_ui::div(ui).w(48.0).flex_row().justify_center().child(kui_ui::text_el(ui, kui::tr(ui, "QUALITY", "质量")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap()))
                    .child(kui_ui::div(ui).w(44.0).flex_row().justify_center().child(kui_ui::text_el(ui, kui::tr(ui, "COST", "成本")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap()))
            );
        }

        let track_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
        let rest_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.25) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };

        var rows_col = kui_ui::div(ui).flex_col().gap(2.0);
        for mi in 0..models.len {
            let m = models[mi];
            let is_sel = mi == g_picker.selected_idx;
            let is_lit = mi == active_idx;
            let dim_row = g_picker.pointing && !is_lit;
            let oeid = kui_ui::eid_index(opt_base, mi);

            let row_icon = if mi == 5 {
                kui_ui::div(ui)
                    .size(20.0).flex_none().rounded(5.0)
                    .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) })
                    .border_1().border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) })
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, p.text))
            } else {
                kui::pro_app_tile(ui, m.provider, 20.0)
            };

            var name_line = kui_ui::div(ui)
                .flex_row().items_center().gap(5.0).min_w(0.0)
                .child(kui_ui::text_el(ui, m.name).truncate().text_size(13.0).font_medium().text_color(p.strong));
            if is_sel {
                name_line = name_line.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.5, p.blue));
            }

            var row = kui_ui::div(ui)
                .id_u64(oeid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(m.name)
                .tab_index(0)
                .min_h(44.0)
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(7.0)
                .bg(if is_lit { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.chip)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(9.0)
                .child(row_icon)
                .child(
                    kui_ui::div(ui)
                        .flex_1().min_w(0.0).flex_col()
                        .child(name_line)
                        .child(kui_ui::text_el(ui, m.description).truncate().text_size(11.5).text_color(p.text))
                );

            if !narrow {
                if m.has_metrics {
                    let fill_c = kui::pro_mix_color(rest_fill, p.blue, lit_vals[mi]);
                    row = row.child(
                        kui_ui::div(ui)
                            .flex_none().flex_row().items_center().gap(6.0)
                            .child(render_bar(ui, sp_vals[mi], 44.0, track_col, fill_c))
                            .child(render_bar(ui, ql_vals[mi], 48.0, track_col, fill_c))
                            .child(render_bar(ui, cs_vals[mi], 44.0, track_col, fill_c))
                    );
                } else {
                    row = row.child(
                        kui_ui::div(ui)
                            .w(148.0).flex_none().flex_row().justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Varies", "动态匹配")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    );
                }
            }
            if dim_row { row = row.opacity(0.62); }
            rows_col = rows_col.child(row);
        }

        // Settings block: Extended thinking + unfolding Effort + Web search
        var settings = kui_ui::div(ui)
            .mt(4.0).pt(4.0).border_t_1().border_color(p.line).flex_col().gap(2.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(think_row_eid).h(34.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui_ui::div(ui).w(18.0).flex_none().flex_row().justify_center().child(kui::pro_svg(ui, SVG_BULB, 15.0, 24.0, if g_picker.thinking { p.blue } else { p.text })))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Extended thinking", "深度思考")).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink))
                    .child(think_sw_el)
            );

        if eff_t > 0.04 {
            let eff_levels: ThinkingEffort[3] = [ThinkingEffort.Low, ThinkingEffort.Medium, ThinkingEffort.High];
            var seg_strip = kui_ui::div(ui)
                .p(2.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line)
                .flex_none().flex_row().items_center().gap(2.0);
            for ei in 0..3 {
                let act = g_picker.effort == eff_levels[ei];
                seg_strip = seg_strip.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(eff_base, ei))
                        .role(kgpui::Role.RadioButton)
                        .aria_label(effort_label(ui, eff_levels[ei]))
                        .tab_index(0)
                        .h(22.0).px_pad(8.0).flex_none().rounded(4.5)
                        .bg(if act { p.card } else { kgpui::transparent_black() })
                        .when(act) { it.border_1().border_color(p.line) }
                        .cursor_pointer()
                        .flex_row().items_center()
                        .child(
                            kui_ui::text_el(ui, effort_label(ui, eff_levels[ei]))
                                .text_size(11.5).font_medium()
                                .text_color(if act { p.strong } else { p.text })
                                .whitespace_nowrap()
                        )
                );
            }
            settings = settings.child(
                kui_ui::div(ui)
                    .pl(if narrow { 8.0 } else { 36.0 }).pr(8.0).pt(2.0).pb(6.0)
                    .opacity(eff_t)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Effort", "思考强度")).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    .child(seg_strip)
            );
        }

        settings = settings.child(
            kui_ui::div(ui)
                .id_u64(web_row_eid).h(34.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(10.0)
                .child(kui_ui::div(ui).w(18.0).flex_none().flex_row().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, if g_picker.web_search { p.blue } else { p.text })))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索")).flex_1().min_w(0.0).text_size(12.5).text_color(p.ink))
                .child(web_sw_el)
        );

        // Footer tray: latency & $/1M stats + keyboard hints
        let footer_caption = if inspected_model.has_metrics {
            let secs, price = compute_effective_tray_stats(inspected_model.metrics, g_picker.thinking, g_picker.effort, g_picker.web_search);
            var ttft_s: u8[..64] = [];
            append_str_64(ttft_s, "~");
            append_f1_64(ttft_s, secs);
            append_str_64(ttft_s, "s");

            var price_s: u8[..64] = [];
            append_str_64(price_s, "$");
            let price_i = (price + 0.5) as i64;
            if price < 10.0 && abs(price - price_i) > 0.05 {
                append_f1_64(price_s, price);
            } else {
                append_i64_64(price_s, price_i);
            }
            append_str_64(price_s, "/1M");

            kui_ui::div(ui)
                .flex_1().min_w(0.0).flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, ttft_s).text_size(12.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "first token ·", "首字延迟 ·")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, price_s).text_size(12.0).font_semibold().text_color(p.ink).whitespace_nowrap())
        } else {
            kui_ui::div(ui)
                .flex_1().min_w(0.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Routes automatically by prompt complexity", "按提示词复杂度自动路由最优模型"))
                        .truncate().text_size(11.5).text_color(p.muted)
                )
        };

        var tray = kui_ui::div(ui)
            .min_h(36.0).px_pad(12.0).py_pad(6.0).border_t_1().border_color(p.line)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(footer_caption);
        if !narrow {
            tray = tray.child(
                kui_ui::div(ui)
                    .flex_none().flex_row().items_center().gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .h(19.0).px_pad(5.0).rounded(4.0).border_1().border_color(p.line_strong)
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, "↑↓").text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .h(19.0).px_pad(5.0).rounded(4.0).border_1().border_color(p.line_strong)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_svg(ui, SVG_RETURN_KEY, 10.5, 16.0, p.muted))
                    )
            );
        }

        let menu_card = kui_ui::div(ui)
            .w_full()
            .rounded(12.0)
            .bg(if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) })
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .p(5.0).flex_col()
                    .child(head)
                    .child(rows_col)
                    .child(settings)
            )
            .child(tray);
        stack = stack.child(menu_card);
    }

    kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Model picker", "模型选择器"))
        .w_full()
        .min_w(0.0)
        .p(if narrow { 12.0 } else { 16.0 })
        .flex_col()
        .items_center()
        .child(stack)
}
