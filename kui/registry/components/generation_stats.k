// GenerationStats (GenerationReadout) — Inspect token usage, throughput sparkline, latency, and cost.
// Direct pure-K port of upstream KUI `registry/src/components/generation_stats.rs`
// and `apps/story/src/family_story/operations.rs` ("generation-stats").

namespace kui_generation_stats;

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
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.clipboard;
import primitives.ops_surface;
import components.pro_chrome;

struct Metrics {
    first_token_ms: i64,
    duration_ms: i64,
    input_tokens: i64,
    output_tokens: i64,
    input_rate: f64,
    output_rate: f64,
    running: bool,
}

enum GenerationState {
    Waiting,
    Streaming,
    Done,
    Stopped,
    Failed,
}

enum ReadoutVariant {
    Card,
    Inline,
}

struct UsageBreakdown {
    cached_tokens: i64,
    reasoning_tokens: i64,
    cached_input_rate: f64,
}

struct RetryGeneration {}

struct GenerationReadout {
    id_str: const u8[:],
    model_idx: i64 = 0, // 0=Claude Sonnet 5.5, 1=GPT-6.1 Sol, 2=Gemini 3.8 Flash, 3=Mistral Large 4
    details: bool = false,
    copied: bool = false,
    replaying: bool = false,
    failed_once: bool = false,
    variant: ReadoutVariant = ReadoutVariant.Card,
    replay_start: f64 = -1.0,
}

fn new(id: const u8[:] = "generation-stats") -> GenerationReadout {
    GenerationReadout {
        id_str: id,
        model_idx: 0,
        details: false,
        copied: false,
        replaying: false,
        failed_once: false,
        variant: ReadoutVariant.Card,
        replay_start: -1.0,
    }
}

fn model_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Claude Sonnet 5.5",
        1 => "GPT-6.1 Sol",
        2 => "Gemini 3.8 Flash",
        _ => "Mistral Large 4",
    }
}

fn model_spec(idx: i64) -> Metrics {
    match idx {
        0 => Metrics { first_token_ms: 420, duration_ms: 3640, input_tokens: 1147, output_tokens: 284, input_rate: 3.0,  output_rate: 15.0, running: false },
        1 => Metrics { first_token_ms: 550, duration_ms: 4590, input_tokens: 1370, output_tokens: 336, input_rate: 4.0,  output_rate: 18.0, running: false },
        2 => Metrics { first_token_ms: 260, duration_ms: 2960, input_tokens: 1640, output_tokens: 642, input_rate: 0.45, output_rate: 2.75, running: false },
        _ => Metrics { first_token_ms: 380, duration_ms: 3290, input_tokens: 1024, output_tokens: 244, input_rate: 2.0,  output_rate: 7.0,  running: false },
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn fmt_usd4(val: f64) -> u8[..24] {
    let scaled = max(0, round((val * 10000.0) as f32) as i64);
    let whole = scaled / 10000;
    let frac = scaled % 10000;
    var out: u8[..24] = [];
    out.append("$");
    out.append(int_to_str(whole));
    out.append(".");
    if frac < 1000 { out.append("0"); }
    if frac < 100 { out.append("0"); }
    if frac < 10 { out.append("0"); }
    out.append(int_to_str(frac));
    out
}

fn fmt_usd2(val: f64) -> u8[..24] {
    let scaled = max(0, round((val * 100.0) as f32) as i64);
    let whole = scaled / 100;
    let frac = scaled % 100;
    var out: u8[..24] = [];
    out.append("$");
    out.append(int_to_str(whole));
    out.append(".");
    if frac < 10 { out.append("0"); }
    out.append(int_to_str(frac));
    out
}

fn fmt_secs2(ms: i64) -> u8[..24] {
    let scaled = max(0, round((ms as f32) / 10.0) as i64);
    let whole = scaled / 100;
    let frac = scaled % 100;
    var out: u8[..24] = [];
    out.append(int_to_str(whole));
    out.append(".");
    if frac < 10 { out.append("0"); }
    out.append(int_to_str(frac));
    out.append("s");
    out
}

fn fmt_ms(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if ms <= 0 {
        out.append("—");
    } else {
        out.append(int_to_str(ms));
        out.append("ms");
    }
    out
}

fn render_sparkline(ui: kui_ui::Ui&, base_speed: f32, sample_count: i64, stroke_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w_px: f32 = 56.0;
    let h_px: f32 = 20.0;
    let n = max(0, min(28, sample_count));
    if n >= 2 {
        var samples: f32[28] = [0.0; 28];
        var mn: f32 = 1e9;
        var mx: f32 = -1e9;
        for i in 0..n {
            let v = base_speed * (1.0 + 0.08 * sin((i as f32) * 0.41) + 0.02 * sin((i as f32) * 0.74));
            samples[i] = v;
            if v < mn { mn = v; }
            if v > mx { mx = v; }
        }
        let span = max(1.0, mx - mn);
        var last_p = kui_ui::point(0.0, 0.0);
        for i in 0..n {
            let b = samples[max(0, i - 1)];
            let a = samples[min(n - 1, i + 1)];
            let v = b * 0.25 + samples[i] * 0.5 + a * 0.25;
            let px_x = 1.0 + (w_px - 2.0) * i / (n - 1);
            let px_y = 2.0 + (h_px - 4.0) * (1.0 - (v - mn) / span);
            let pt = kui_ui::point(px_x, px_y);
            if i == 0 {
                pb.move_to(pt);
            } else {
                let mx_x = (last_p.x + pt.x) * 0.5;
                pb.cubic_to(kui_ui::point(mx_x, last_p.y), kui_ui::point(mx_x, pt.y), pt);
            }
            last_p = pt;
        }
        pb.stroke_into(dl, 1.35, stroke_c, true);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render_spinner_12(ui: kui_ui::Ui&, turn: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let a0 = turn * TAU;
    pb.add_arc(6.0, 6.0, 4.5, a0, a0 + TAU * 0.65, 14);
    pb.stroke_into(dl, 1.6, color, true);
    kui_ui::canvas_el(ui, 12.0, 12.0, dl.vertices)
}

fn render(st: GenerationReadout&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);

    let details_id = kui_ui::eid_index(base, 1);
    let copy_id = kui_ui::eid_index(base, 2);
    let replay_id = kui_ui::eid_index(base, 3);
    let next_id = kui_ui::eid_index(base, 4);
    let retry_id = kui_ui::eid_index(base, 5);

    if ui.was_clicked(details_id) { st.details = !st.details; }
    if ui.was_clicked(copy_id) {
        st.copied = true;
        kui::clipboard_write(ui, model_name(st.model_idx));
    }
    if ui.was_clicked(replay_id) || ui.was_clicked(retry_id) {
        st.copied = false;
        st.replaying = !rm;
        st.replay_start = kui_ui::now_secs();
        st.failed_once = false;
    }
    if ui.was_clicked(next_id) {
        st.model_idx = (st.model_idx + 1) % 4;
        st.copied = false;
        st.replaying = !rm;
        st.replay_start = kui_ui::now_secs();
        st.failed_once = false;
    }

    let spec = model_spec(st.model_idx);
    let mname = model_name(st.model_idx);

    var elapsed_ms: i64 = spec.duration_ms;
    var state = GenerationState.Done;
    if st.replaying && !rm {
        let dt_ms = max(0, ((kui_ui::now_secs() - st.replay_start) * 1800.0) as i64);
        elapsed_ms = min(spec.duration_ms, dt_ms);
        if elapsed_ms < spec.first_token_ms {
            state = GenerationState.Waiting;
            ui.request_animation_frame();
        } else if elapsed_ms < spec.duration_ms {
            state = GenerationState.Streaming;
            ui.request_animation_frame();
        } else {
            state = GenerationState.Done;
            st.replaying = false;
        }
    }

    let stream_span = max(1, spec.duration_ms - spec.first_token_ms);
    let stream_ms = max(0, elapsed_ms - spec.first_token_ms);
    let stream_frac = kui_ui::clamp01((stream_ms as f32) / stream_span);
    let out_tokens = round(spec.output_tokens * stream_frac) as i64;
    let first_tok_ms = if elapsed_ms >= spec.first_token_ms { spec.first_token_ms } else { 0 };
    let base_speed = spec.output_tokens * 1000.0 / stream_span;
    let sample_n = min(24, max(0, (stream_ms + 159) / 160));

    let usage = UsageBreakdown {
        cached_tokens: if st.model_idx == 0 { 0 } else { spec.input_tokens / 6 },
        reasoning_tokens: 0,
        cached_input_rate: spec.input_rate * 0.1,
    };
    let cached = min(usage.cached_tokens, spec.input_tokens);
    let uncached = spec.input_tokens - cached;
    let cost = (uncached * spec.input_rate + cached * usage.cached_input_rate + out_tokens * spec.output_rate) / 1000000.0;

    let pending = state == GenerationState.Waiting || state == GenerationState.Streaming;
    let status_ink = match state {
        Done => p.success,
        Failed => p.danger,
        _ => p.secondary,
    };
    var status_buf: u8[..64] = [];
    match state {
        Waiting => { status_buf.append(kui::tr(ui, "Waiting", "等待首个词元")); },
        Streaming => { status_buf.append(kui::tr(ui, "Streaming", "生成中")); },
        Done => {
            status_buf.append(kui::tr(ui, "Done in", "已完成"));
            status_buf.append(" ");
            status_buf.append(fmt_secs2(elapsed_ms));
        },
        Stopped => {
            status_buf.append(kui::tr(ui, "Stopped at", "已停止"));
            status_buf.append(" ");
            status_buf.append(fmt_secs2(elapsed_ms));
        },
        Failed => { status_buf.append(kui::tr(ui, "Failed", "失败")); },
    }

    let status_icon = if pending {
        render_spinner_12(ui, (kui_ui::now_secs() as f32) * 1.25, status_ink)
    } else {
        let g = match state {
            Done => kui::Glyph.Check,
            Stopped => kui::Glyph.Pause,
            Failed => kui::Glyph.Alert,
            _ => kui::Glyph.Clock,
        };
        kui::glyph_icon(ui, g, 12.0, status_ink)
    };

    let mbm, has_mbm = kui::infer_app_brand(mname);
    let model_icon = if has_mbm {
        kui::brand_mark_el(ui, mbm, 16.0, p.ink)
    } else {
        kui::glyph_icon(ui, kui::Glyph.Monitor, 16.0, p.secondary)
    };

    let narrow = ui.viewport_w < 540.0;
    let grid_wide = ui.viewport_w >= 640.0;

    let head = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(model_icon)
        .child(kui_ui::text_el(ui, mname).text_size(13.5).font_semibold().text_color(p.ink).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(5.0)
                .flex_none()
                .child(status_icon)
                .child(kui_ui::text_el(ui, status_buf).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(kui_ui::div(ui).flex_1())
        .child(
            kui_ui::div(ui)
                .id_u64(details_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Details", "详细信息"))
                .expanded(st.details)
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
                .child(kui_ui::text_el(ui, kui::tr(ui, "Details", "详细信息")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::glyph_icon(ui, if st.details { kui::Glyph.Up } else { kui::Glyph.Down }, 12.0, p.secondary))
        );

    // 4 primary metrics
    var spd_buf: u8[..24] = [];
    if stream_ms > 0 {
        spd_buf.append(int_to_str(round(base_speed) as i64));
        spd_buf.append(" tok/s");
    } else {
        spd_buf.append("—");
    }
    let m_ttft = fmt_ms(if state == GenerationState.Waiting { elapsed_ms } else { first_tok_ms });
    let m_out = int_to_str(out_tokens);
    let m_cost = fmt_usd4(cost);

    let cell0 = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "First token", "首个词元")).text_size(11.5).text_color(p.secondary))
        .child(kui_ui::text_el(ui, m_ttft).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let cell1 = kui_ui::div(ui).flex_1().min_w(0.0).pl(14.0).border_l_1().border_color(p.line).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Speed", "速度")).text_size(11.5).text_color(p.secondary))
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, spd_buf).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(render_sparkline(ui, base_speed, sample_n, p.ink))
        );

    let cell2 = kui_ui::div(ui).flex_1().min_w(0.0).when(grid_wide) { it.pl(14.0).border_l_1().border_color(p.line) }.flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Output tokens", "输出词元")).text_size(11.5).text_color(p.secondary))
        .child(kui_ui::text_el(ui, m_out).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let cell3 = kui_ui::div(ui).flex_1().min_w(0.0).pl(14.0).border_l_1().border_color(p.line).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(11.5).text_color(p.secondary))
        .child(kui_ui::text_el(ui, m_cost).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let metrics_grid = if grid_wide {
        kui_ui::div(ui).w_full().flex_row().items_stretch().gap(0.0)
            .child(cell0).child(cell1).child(cell2).child(cell3)
    } else {
        kui_ui::div(ui).w_full().flex_col().gap(12.0)
            .child(kui_ui::div(ui).w_full().flex_row().items_stretch().child(cell0).child(cell1))
            .child(kui_ui::div(ui).w_full().flex_row().items_stretch().child(cell2).child(cell3))
    };

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(mname)
        .w_full()
        .max_w(720.0)
        .p(18.0)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .gap(14.0)
        .child(head)
        .child(metrics_grid);

    // Expandable latency & token cost breakdown
    if st.details {
        let first_share = kui_ui::clamp01(min(first_tok_ms, elapsed_ms) / max(1.0, elapsed_ms as f32));
        var lat_ft: u8[..48] = [];
        lat_ft.append(kui::tr(ui, "First token", "首个词元"));
        lat_ft.append(" ");
        lat_ft.append(fmt_ms(first_tok_ms));

        var lat_gen: u8[..48] = [];
        lat_gen.append(kui::tr(ui, "Generation", "生成"));
        lat_gen.append(" ");
        lat_gen.append(fmt_ms(stream_ms));

        var lat_tot: u8[..48] = [];
        lat_tot.append(kui::tr(ui, "Total", "总计"));
        lat_tot.append(" ");
        lat_tot.append(fmt_ms(elapsed_ms));

        var tot_lbl: u8[..64] = [];
        tot_lbl.append(kui::tr(ui, "Total", "总计"));
        tot_lbl.append(" · ");
        tot_lbl.append(m_cost);

        let copy_lbl = if st.copied {
            kui::tr(ui, "Copied", "已复制")
        } else {
            kui::tr(ui, "Copy stats", "复制统计")
        };

        var rows = kui_ui::div(ui).w_full().flex_col().gap(5.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Tokens", "词元")).text_size(11.5).text_color(p.secondary))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(16.0)
                            .when(!narrow) { it.child(kui_ui::text_el(ui, kui::tr(ui, "Rate / 1M", "每百万费率")).text_size(11.5).text_color(p.secondary).whitespace_nowrap()) }
                            .child(kui_ui::div(ui).w(66.0).flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(11.5).text_color(p.secondary)))
                    )
            );

        // Input row
        var in_lbl: u8[..48] = [];
        in_lbl.append(kui::tr(ui, "Input", "输入"));
        in_lbl.append("  ");
        in_lbl.append(int_to_str(uncached));
        rows = rows.child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, in_lbl).text_size(12.0).text_color(p.ink))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(16.0)
                        .when(!narrow) { it.child(kui_ui::text_el(ui, fmt_usd2(spec.input_rate)).text_size(12.0).text_color(p.secondary).whitespace_nowrap()) }
                        .child(kui_ui::div(ui).w(66.0).flex_row().justify_end().child(kui_ui::text_el(ui, fmt_usd4(uncached * spec.input_rate / 1000000.0)).text_size(12.0).text_color(p.secondary)))
                )
        );
        if cached > 0 {
            var ca_lbl: u8[..48] = [];
            ca_lbl.append(kui::tr(ui, "Cached input", "缓存输入"));
            ca_lbl.append("  ");
            ca_lbl.append(int_to_str(cached));
            rows = rows.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, ca_lbl).text_size(12.0).text_color(p.ink))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(16.0)
                            .when(!narrow) { it.child(kui_ui::text_el(ui, fmt_usd2(usage.cached_input_rate)).text_size(12.0).text_color(p.secondary).whitespace_nowrap()) }
                            .child(kui_ui::div(ui).w(66.0).flex_row().justify_end().child(kui_ui::text_el(ui, fmt_usd4(cached * usage.cached_input_rate / 1000000.0)).text_size(12.0).text_color(p.secondary)))
                    )
            );
        }
        var out_lbl: u8[..48] = [];
        out_lbl.append(kui::tr(ui, "Output", "输出"));
        out_lbl.append("  ");
        out_lbl.append(int_to_str(out_tokens));
        rows = rows.child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, out_lbl).text_size(12.0).text_color(p.ink))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(16.0)
                        .when(!narrow) { it.child(kui_ui::text_el(ui, fmt_usd2(spec.output_rate)).text_size(12.0).text_color(p.secondary).whitespace_nowrap()) }
                        .child(kui_ui::div(ui).w(66.0).flex_row().justify_end().child(kui_ui::text_el(ui, fmt_usd4(out_tokens * spec.output_rate / 1000000.0)).text_size(12.0).text_color(p.secondary)))
                )
        );

        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(10.0)
                .child(kui::ops_divider(ui))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Latency", "延迟")).text_size(12.0).text_color(p.secondary))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(6.0)
                        .rounded_full()
                        .overflow_hidden()
                        .bg(p.hover)
                        .flex_row()
                        .child(kui_ui::div(ui).h_full().w_pct(first_share).bg(p.secondary))
                        .child(kui_ui::div(ui).h_full().w_pct(1.0 - first_share).bg(p.bright.opacity(0.68)))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, lat_ft).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, lat_gen).text_size(11.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, lat_tot).text_size(11.5).text_color(p.secondary))
                )
                .child(kui::ops_divider(ui))
                .child(rows)
                .child(kui::ops_divider(ui))
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, tot_lbl).text_size(13.0).font_semibold().text_color(p.ink))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(copy_id).role(kgpui::Role.Button).aria_label(copy_lbl).tab_index(0)
                                .h(28.0).px_pad(10.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                                .child(kui_ui::text_el(ui, copy_lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                )
        );
    }

    // Story options below
    let opts = kui_ui::div(ui)
        .w_full()
        .max_w(720.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(replay_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Replay generation", "重播生成过程")).tab_index(0)
                .h(30.0).px_pad(11.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Replay generation", "重播生成过程")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(next_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Next sample model", "下一个样例模型")).tab_index(0)
                .h(30.0).px_pad(11.0).flex_none().rounded(radius).bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Next sample model", "下一个样例模型")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(opts)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:generation-stats");
    let sid_clk = kui_ui::eid_child(sid, "clk");
    var m_idx: i64 = 0;
    var details: bool = false;
    var copied: bool = false;
    var replaying: bool = false;
    var r_start: f64 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        m_idx = v % 10;
        let flags = v / 10;
        details = (flags & 1) != 0;
        copied = (flags & 2) != 0;
        replaying = (flags & 4) != 0;
    }
    {
        let rc .= ui.state_of(sid_clk);
        if !rc.initialized { rc.initialized = true; rc.clock.start_secs = -1.0; }
        r_start = rc.clock.start_secs;
    }

    var st = GenerationReadout {
        id_str: "generation-stats",
        model_idx: m_idx,
        details: details,
        copied: copied,
        replaying: replaying,
        failed_once: false,
        variant: ReadoutVariant.Card,
        replay_start: r_start,
    };
    let el = st.render(ui);

    {
        let r .= ui.state_of(sid);
        var flags: i64 = 0;
        if st.details { flags |= 1; }
        if st.copied { flags |= 2; }
        if st.replaying { flags |= 4; }
        r.int_val = st.model_idx + flags * 10;
    }
    {
        let rc .= ui.state_of(sid_clk);
        rc.clock.start_secs = st.replay_start;
    }
    el
}
