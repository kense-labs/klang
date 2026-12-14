// ModelTraining — Interactive neural-network forward/backprop visualizer, exponential loss curve & evaluation bar.
// Direct pure-K port of upstream KUI `registry/src/components/model_training.rs`
// and `apps/story/src/extra_story/charts.rs` ("model-training").

namespace kui_model_training;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.ops_surface;
import components.pro_chrome;

struct TrainingConfig {
    samples: i64 = 12800,
    held_out: i64 = 1600,
    batch_size: i64 = 32,
    epochs: i64 = 12,
    loss_from: f32 = 0.69,
    loss_to: f32 = 0.08,
    accuracy: f32 = 94.2,
    target: f32 = 90.0,
}

struct TrainingStepChanged {
    step: i64,
}

struct TrainingPlaybackChanged {
    paused: bool,
}

struct ModelTraining {
    id_str: const u8[:],
    config: TrainingConfig,
    elapsed: f32 = 14.2,
    selected: i64 = -1,
    paused: bool = false,
    speed: f32 = 1.0,
    last_secs: f64 = -1.0,
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn fmt_2dp(v: f32) -> u8[..24] {
    var b: u8[..24] = [];
    let hundredths = ((v * 100.0) + 0.5) as i64;
    let whole = hundredths / 100;
    let frac = hundredths - whole * 100;
    let wb = int_to_str(whole);
    for ch in wb { b.push(ch); }
    b.push('.');
    let d1 = frac / 10;
    let d2 = frac - d1 * 10;
    b.push('0' + (d1 as u8));
    b.push('0' + (d2 as u8));
    b
}

fn fmt_1dp_pct(v: f32) -> u8[..24] {
    var b: u8[..24] = [];
    let tenths = ((v * 10.0) + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths - whole * 10;
    let wb = int_to_str(whole);
    for ch in wb { b.push(ch); }
    b.push('.');
    b.push('0' + (frac as u8));
    b.push('%');
    b
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn new(id_str: const u8[:]) -> ModelTraining {
    ModelTraining {
        id_str: id_str,
        config: TrainingConfig {},
        elapsed: 14.2,
        selected: -1,
        paused: false,
        speed: 1.0,
        last_secs: -1.0,
    }
}

fn stage_bound(i: i64) -> f32 {
    match i {
        0 => 0.0,
        1 => 0.16,
        2 => 0.32,
        3 => 0.48,
        4 => 0.82,
        _ => 1.0,
    }
}

fn segment(t: f32) -> i64 {
    if t < 0.16 { return 0; }
    if t < 0.32 { return 1; }
    if t < 0.48 { return 2; }
    if t < 0.82 { return 3; }
    4
}

fn stage_name(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        0 => kui::tr(ui, "Batch", "批次"),
        1 => kui::tr(ui, "Forward pass", "前向传播"),
        2 => kui::tr(ui, "Backprop", "反向传播"),
        3 => kui::tr(ui, "Epochs", "训练轮次"),
        _ => kui::tr(ui, "Evaluate", "评估"),
    }
}

fn stage_caption(ui: kui_ui::Ui&, s: i64) -> const u8[:] {
    match s {
        0 => kui::tr(ui, "32 A batch enters the input layer.", "32 一批样本进入输入层。"),
        1 => kui::tr(ui, "Signals flow through the network to a prediction.", "信号穿过网络并生成预测。"),
        2 => kui::tr(ui, "The error travels back and adjusts connections.", "误差反向传播并调整连接。"),
        3 => kui::tr(ui, "Repeated batches reduce the loss.", "重复训练批次使损失下降。"),
        _ => kui::tr(ui, "A held-out set checks the trained model.", "使用留出样本评估训练后的模型。"),
    }
}

fn network_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    t: f32,
    stage: i64,
    learned: f32,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let left: f32 = 18.0;
    let right = w - 18.0;
    let layers: i64[4] = [3, 4, 4, 2];

    // Edges and animated forward/backprop signal dots
    for layer in 0..3 {
        let x0 = left + (right - left) * layer / 3.0;
        let x1 = left + (right - left) * (layer + 1) / 3.0;
        let c0 = layers[layer];
        let c1 = layers[layer + 1];
        for i in 0..c0 {
            let y0 = h * 0.5 + (i - (c0 - 1) * 0.5) * 42.0;
            for j in 0..c1 {
                let y1 = h * 0.5 + (j - (c1 - 1) * 0.5) * 42.0;
                let strong = ((i * 3 + j * 7 + layer) % 4) == 0;
                let lw: f32 = if strong { 1.0 + learned * 1.5 } else { 1.0 };
                let ec = if strong {
                    kui_ui::mix_color(p.line, p.bright, learned * 0.55)
                } else {
                    p.line
                };
                let bend = (x1 - x0) * 0.46;
                var pb = kui_ui::PathBuilder { .. };
                pb.move_to(kgpui::Point { x: x0, y: y0 });
                pb.cubic_to(
                    kgpui::Point { x: x0 + bend, y: y0 },
                    kgpui::Point { x: x1 - bend, y: y1 },
                    kgpui::Point { x: x1, y: y1 },
                );
                pb.stroke_into(dl, lw, ec, true);

                if t >= 0.16 && t < 0.82 {
                    let raw = t * 15.0 + layer * 0.19 + i * 0.07 + j * 0.03;
                    var phase = raw - floor(raw);
                    if stage == 2 { phase = 1.0 - phase; }
                    let inv = 1.0 - phase;
                    let fx = phase * phase * phase
                        + 3.0 * (inv * inv * phase * 0.46 + inv * phase * phase * 0.54);
                    let fy = phase * phase * (3.0 - 2.0 * phase);
                    let qx = x0 + (x1 - x0) * fx;
                    let qy = y0 + (y1 - y0) * fy;
                    var dot = kui_ui::PathBuilder { .. };
                    dot.add_circle(qx, qy, 2.3, 12);
                    dot.fill_into(dl, if stage == 2 { p.danger.opacity(0.82) } else { p.bright.opacity(0.82) });
                }
            }
        }
    }

    // Layer nodes
    for layer in 0..4 {
        let nx = left + (right - left) * layer / 3.0;
        let cnt = layers[layer];
        for i in 0..cnt {
            let ny = h * 0.5 + (i - (cnt - 1) * 0.5) * 42.0;
            var ring = kui_ui::PathBuilder { .. };
            ring.add_circle(nx, ny, 7.0, 18);
            ring.fill_into(dl, p.faint.opacity(0.40));

            var mid = kui_ui::PathBuilder { .. };
            mid.add_circle(nx, ny, 5.8, 18);
            mid.fill_into(dl, p.panel);

            var core = kui_ui::PathBuilder { .. };
            core.add_circle(nx, ny, if layer == 3 { 4.4 } else { 3.9 }, 16);
            core.fill_into(dl, if t >= 0.16 { p.bright.opacity(0.88) } else { p.panel });
        }
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn loss_canvas(ui: kui_ui::Ui&, w: f32, h: f32, learned: f32, p: kui::Paint) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    // Subtle baseline & mid gridlines
    for g in 0..3 {
        let gy = 8.0 + (h - 16.0) * g / 2.0;
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kgpui::Point { x: 0.0, y: gy });
        gl.line_to(kgpui::Point { x: w, y: gy });
        gl.stroke_into(dl, 1.0, p.line.opacity(0.55), false);
    }

    let denom = 1.0 - exp(-3.0);
    let steps = ((48.0 * learned) as i64) + 1;
    let clamped_steps = if steps > 48 { 48 } else if steps < 1 { 1 } else { steps };

    var pb = kui_ui::PathBuilder { .. };
    var last_x: f32 = 0.0;
    var last_y: f32 = 8.0;
    for i in 0..(clamped_steps + 1) {
        var f: f32 = (i / 48.0) as f32;
        if f > learned { f = learned; }
        let ratio: f32 = ((1.0 - exp(-3.0 * f)) / denom) as f32;
        let x: f32 = f * w;
        let y: f32 = 8.0 + ratio * (h - 16.0);
        if i == 0 {
            pb.move_to(kgpui::Point { x: x, y: y });
        } else {
            pb.line_to(kgpui::Point { x: x, y: y });
        }
        last_x = x;
        last_y = y;
    }
    pb.stroke_into(dl, 2.0, p.bright, true);

    // Active endpoint dot
    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(last_x, last_y, 3.5, 14);
    dot.fill_into(dl, p.bright);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn dataset_card(ui: kui_ui::Ui&, title_str: const u8[:], count: i64, held_out: bool, p: kui::Paint, rad: f32) -> kui_ui::El {
    let cb = int_to_str(count);
    var sub: u8[..48] = [];
    for ch in cb { sub.push(ch); }
    sub.push(' ');
    let sw = kui::tr(ui, "samples", "条样本");
    for ch in sw { sub.push(ch); }

    kui_ui::div(ui)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w(76.0)
                .h(44.0)
                .p(8.0)
                .flex_col()
                .justify_center()
                .gap(5.0)
                .rounded(rad)
                .border_1()
                .border_color(if held_out { p.faint } else { p.line })
                .bg(p.panel)
                .child(kui_ui::div(ui).w(44.0).h(2.0).rounded_full().bg(p.faint.opacity(0.6)))
                .child(kui_ui::div(ui).w(56.0).h(2.0).rounded_full().bg(p.faint.opacity(0.6)))
                .child(kui_ui::div(ui).w(34.0).h(2.0).rounded_full().bg(p.faint.opacity(0.6)))
        )
        .child(kui_ui::div(ui).text_size(12.5).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, title_str)))
        .child(kui_ui::div(ui).text_size(11.5).text_color(p.secondary).child(kui_ui::text_el(ui, sub)))
}

fn render(m: ModelTraining&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(m.id_str);
    let now = kui_ui::now_secs();
    let duration: f32 = 21.0;

    // Advance playback clock
    if !m.paused && m.speed > 0.0 {
        if m.last_secs >= 0.0 {
            var delta = (now - m.last_secs) as f32;
            if delta < 0.0 { delta = 0.0; }
            if delta > 0.1 { delta = 0.1; }
            m.elapsed = m.elapsed + delta * m.speed;
            if m.elapsed >= duration { m.elapsed = m.elapsed - duration; }
            m.selected = -1;
        }
        m.last_secs = now;
    } else {
        m.last_secs = now;
    }

    // Click handlers
    let play_id = kui_ui::eid_child(sid, "training-playback");
    if ui.was_clicked(play_id) {
        m.paused = !m.paused;
        if !m.paused { m.selected = -1; }
    }
    for i in 0..5 {
        let st_id = eid_ci(sid, "training-step", i);
        if ui.was_clicked(st_id) {
            m.selected = i;
            let s0 = stage_bound(i);
            let s1 = stage_bound(i + 1);
            m.elapsed = (s0 + (s1 - s0) * 0.75) * duration;
            m.paused = true;
        }
    }

    let t = kui_ui::clamp01(m.elapsed / duration);
    let stage = if m.selected >= 0 { m.selected } else { segment(t) };
    let learned = kui_ui::clamp01((t - 0.32) / (0.82 - 0.32));
    let epoch = ((learned * m.config.epochs) + 0.5) as i64;
    let loss = m.config.loss_from
        + (m.config.loss_to - m.config.loss_from) * (1.0 - exp(-3.0 * learned)) / (1.0 - exp(-3.0));
    let evaluation = kui_ui::clamp01((t - 0.82) / (1.0 - 0.82));
    let eval_acc = m.config.accuracy * evaluation;

    let eval_status: const u8[:] = if evaluation <= 0.001 {
        kui::tr(ui, "Waiting", "等待")
    } else if evaluation < 0.98 {
        kui::tr(ui, "Running", "评估中")
    } else if m.config.accuracy >= m.config.target {
        kui::tr(ui, "Passed", "已达标")
    } else {
        kui::tr(ui, "Below target", "未达标")
    };

    let eval_fg = if evaluation <= 0.001 { p.secondary } else if evaluation < 0.98 { p.bright } else { p.success };
    let eval_bg = if evaluation <= 0.001 { p.tray } else if evaluation < 0.98 { p.bright.opacity(0.10) } else { p.success.opacity(0.12) };
    let eval_edge = if evaluation <= 0.001 { p.line } else if evaluation < 0.98 { p.bright.opacity(0.30) } else { p.success.opacity(0.32) };

    let loss_buf = fmt_2dp(loss as f32);
    let ep_b = int_to_str(epoch);
    let ep_max = int_to_str(m.config.epochs);
    var epoch_buf: u8[..32] = [];
    for ch in ep_b { epoch_buf.push(ch); }
    epoch_buf.push(' '); epoch_buf.push('/'); epoch_buf.push(' ');
    for ch in ep_max { epoch_buf.push(ch); }
    let acc_buf = fmt_1dp_pct(eval_acc);

    // Network + datasets section
    let datasets_col = kui_ui::div(ui)
        .w(108.0)
        .flex_none()
        .flex_col()
        .gap(18.0)
        .child(dataset_card(ui, kui::tr(ui, "Training set", "训练集"), m.config.samples, false, p, rad))
        .child(dataset_card(ui, kui::tr(ui, "Held-out set", "留出集"), m.config.held_out, true, p, rad));

    let net_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "training-diagram"))
                .role(kgpui::Role.Image)
                .w_full()
                .child(network_canvas(ui, 388.0, 196.0, t, stage, learned, p))
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .justify_between()
                .px_pad(4.0)
                .text_size(11.5)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Input", "输入")))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Hidden", "隐藏")))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Hidden", "隐藏")))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Output", "输出")))
        );

    // Class probability bars
    let p_pos = 0.5 + 0.42 * learned;
    let p_neg = 0.5 - 0.42 * learned;
    let pos_pct = int_to_str(((p_pos * 100.0) + 0.5) as i64);
    let neg_pct = int_to_str(((p_neg * 100.0) + 0.5) as i64);

    var pos_lbl: u8[..48] = [];
    let pos_w = kui::tr(ui, "Positive", "正向");
    for ch in pos_w { pos_lbl.push(ch); }
    pos_lbl.push(' ');
    for ch in pos_pct { pos_lbl.push(ch); }
    pos_lbl.push('%');

    var neg_lbl: u8[..48] = [];
    let neg_w = kui::tr(ui, "Negative", "负向");
    for ch in neg_w { neg_lbl.push(ch); }
    neg_lbl.push(' ');
    for ch in neg_pct { neg_lbl.push(ch); }
    neg_lbl.push('%');

    let class_bars = kui_ui::div(ui)
        .flex_row()
        .gap(12.0)
        .w_full()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(4.0)
                .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, pos_lbl)))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(4.0)
                        .rounded(2.0)
                        .bg(p.line)
                        .child(kui_ui::div(ui).h_full().w_pct(p_pos).rounded(2.0).bg(p.bright))
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(4.0)
                .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, neg_lbl)))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(4.0)
                        .rounded(2.0)
                        .bg(p.line)
                        .child(kui_ui::div(ui).h_full().w_pct(p_neg).rounded(2.0).bg(p.bright))
                )
        );

    // 5-stage progress scrubber + Play/Pause button
    var steps_row = kui_ui::div(ui)
        .flex_row()
        .gap(8.0)
        .flex_1()
        .min_w(0.0);
    for i in 0..5 {
        let cur = stage == i;
        let num_b = int_to_str(i + 1);
        steps_row = steps_row.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "training-step", i))
                .role(kgpui::Role.Button)
                .flex_1()
                .min_w(0.0)
                .h(40.0)
                .flex_col()
                .justify_center()
                .gap(6.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .text_size(11.5)
                        .font_medium()
                        .child(kui_ui::div(ui).flex_none().text_color(if cur { p.bright } else { p.faint }).child(kui_ui::text_el(ui, num_b)))
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).text_color(if cur { p.ink } else { p.faint }).truncate().child(kui_ui::text_el(ui, stage_name(ui, i))))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(2.0)
                        .rounded_full()
                        .bg(p.line)
                        .child(kui_ui::div(ui).h_full().w_pct(if i <= stage { 1.0 } else { 0.0 }).rounded_full().bg(if cur { p.bright } else { p.faint }))
                )
        );
    }

    let play_btn = kui_ui::div(ui)
        .id_u64(play_id)
        .role(kgpui::Role.Button)
        .size(34.0)
        .flex_none()
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .hover_bg(p.tray)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::glyph_icon(ui, if m.paused { kui::Glyph.Play } else { kui::Glyph.Pause }, 14.0, p.secondary));

    kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "model-training"))
        .role(kgpui::Role.Group)
        .w_full()
        .max_w(552.0)
        .rounded(rad)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .p(18.0)
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .w_full()
                .child(datasets_col)
                .child(net_col)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .gap(16.0)
                .w_full()
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Loss", "损失"))))
                        .child(kui_ui::div(ui).text_size(22.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, loss_buf)))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Epoch", "轮次"))))
                        .child(kui_ui::div(ui).text_size(22.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, epoch_buf)))
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "training-loss-chart"))
                .role(kgpui::Role.Image)
                .w_full()
                .child(loss_canvas(ui, 514.0, 96.0, learned, p))
        )
        .child(
            kui_ui::div(ui)
                .pt(14.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Evaluation", "评估")))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(2.0)
                        .rounded(8.0)
                        .border_1()
                        .border_color(eval_edge)
                        .bg(eval_bg)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(eval_fg)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, eval_status))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .min_w(52.0)
                        .text_right()
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, acc_buf))
                )
        )
        .child(class_bars)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .w_full()
                .child(play_btn)
                .child(steps_row)
        )
        .child(
            kui_ui::div(ui)
                .text_size(12.5)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, stage_caption(ui, stage)))
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("model-training-demo");
    var m = new("model-training-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 14.2; // elapsed (mid-epochs so loss curve & network pulses look alive immediately)
            st.int_val = -1;     // selected stage
            st.bool_val = false; // paused
            st.clock.start_secs = -1.0;
        } else {
            m.elapsed = st.float_val;
            m.selected = st.int_val;
            m.paused = st.bool_val;
            m.last_secs = st.clock.start_secs;
        }
    }

    let out = render(m, ui);

    {
        let st .= ui.state_of(sid);
        st.float_val = m.elapsed;
        st.int_val = m.selected;
        st.bool_val = m.paused;
        st.clock.start_secs = m.last_secs;
    }

    out
}
