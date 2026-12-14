// TrainingRun — Host-controlled fine-tuning monitor with dual train/validation vector loss chart,
// segmented epoch progress bar, Qwen brand mark, checkpoint feed, confirm-cancel & deploy retry,
// and Healthy run / Out of memory scenario switcher.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/training_run.rs
// and apps/story/src/extra_story/training_run.rs.

namespace kui_training_run;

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
import primitives.brand_mark;
import components.pro_chrome;

enum TrainingRunStatus {
    Queued,
    Running,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

struct TrainingLoss {
    step: i64 = 0,
    has_train: bool = false,
    train: f32 = 0.0,
    has_val: bool = false,
    validation: f32 = 0.0,
}

struct TrainingEvent {
    id: u8[..24] = [],
    label_en: u8[..48] = [],
    label_zh: u8[..48] = [],
    has_step: bool = false,
    step: i64 = 0,
}

enum TrainingRunAction {
    Pause,
    Resume,
    Cancel,
    Retry,
    Restart,
    Deploy,
}

struct TrainingRunRequest {
    id: u64 = 0,
    action: TrainingRunAction = TrainingRunAction.Pause,
}

struct TrainingRunSnapshot {
    status: TrainingRunStatus = TrainingRunStatus.Running,
    name: u8[..48] = [],
    model: u8[..48] = [],
    details: u8[..48] = [],
    step: i64 = 0,
    total_steps: i64 = 1860,
    epochs: i64 = 3,
    loss: TrainingLoss[..128] = [],
    has_lr: bool = true,
    learning_rate: f64 = 0.0002,
    elapsed_seconds: i64 = 0,
    has_eta: bool = true,
    eta_seconds: i64 = 1120,
    events: TrainingEvent[..16] = [],
    has_error: bool = false,
    has_endpoint: bool = false,
}

struct TrainingRun {
    initialized: bool = false,
    snapshot: TrainingRunSnapshot = TrainingRunSnapshot { .. },
    has_pending: bool = false,
    pending: TrainingRunRequest = TrainingRunRequest {},
    pending_started_at: f64 = 0.0,
    request_id: u64 = 0,
    cancel_armed_until: f64 = -10.0,
    has_deploy_failure: bool = false,
    fail_deploy_once: bool = true,
    failure_scenario: bool = false,
    has_inspected: bool = false,
    inspected: i64 = 0,
    ceiling: f32 = 2.0,
    simulated: bool = true,
    last_tick_at: f64 = 0.0,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}

fn push_event(snap: TrainingRunSnapshot&, id: const u8[:], en: const u8[:], zh: const u8[:], has_step: bool, step: i64) {
    var ev = TrainingEvent { has_step: has_step, step: step, .. };
    set_u8_24(ev.id, id);
    set_u8_48(ev.label_en, en);
    set_u8_48(ev.label_zh, zh);
    snap.events.push(ev);
}

fn has_event_id(snap: const TrainingRunSnapshot&, id: const u8[:]) -> bool {
    for i in 0..snap.events.len {
        let e = snap.events[i].id;
        if e.len != id.len { continue; }
        var same = true;
        for k in 0..e.len { if e[k] != id[k] { same = false; break; } }
        if same { return true; }
    }
    false
}

fn step_training_once(st: TrainingRun&) {
    if st.snapshot.status != TrainingRunStatus.Running { return; }
    st.snapshot.step = min(st.snapshot.total_steps, st.snapshot.step + 40);
    st.snapshot.elapsed_seconds += 1;
    st.snapshot.has_eta = true;
    st.snapshot.eta_seconds = (st.snapshot.total_steps - st.snapshot.step) / 40;
    let prog = st.snapshot.step / max(1.0, st.snapshot.total_steps as f32);
    let loss = 1.5 * exp(-3.2 * prog) + 0.1;
    let step = st.snapshot.step;
    let has_v = (step % 160) == 0;
    st.snapshot.loss.push(TrainingLoss {
        step: step,
        has_train: true,
        train: loss,
        has_val: has_v,
        validation: loss + 0.08,
    });
    if (step % 400) == 0 {
        push_event(st.snapshot, str("checkpoint-", step), "Simulated checkpoint", "模拟检查点", true, step);
    }
    if st.failure_scenario && step >= 720 && !has_event_id(st.snapshot, "oom") {
        st.snapshot.status = TrainingRunStatus.Failed;
        st.snapshot.has_error = true;
        push_event(st.snapshot, "oom", "Out of memory", "显存不足", true, step);
    } else if st.snapshot.step >= st.snapshot.total_steps {
        st.snapshot.status = TrainingRunStatus.Completed;
        st.snapshot.eta_seconds = 0;
        push_event(st.snapshot, "done", "Simulation completed", "模拟运行已完成", false, 0);
    }
}

fn reset_run(st: TrainingRun&, preseed_steps: i64, now: f64) {
    set_u8_48(st.snapshot.name, "support-triage-v3");
    set_u8_48(st.snapshot.model, "Qwen 3.8 Max");
    set_u8_48(st.snapshot.details, "LoRA r16 · 8× H200");
    st.snapshot.total_steps = 1860;
    st.snapshot.epochs = 3;
    st.snapshot.step = 0;
    st.snapshot.elapsed_seconds = 0;
    st.snapshot.has_eta = true;
    st.snapshot.eta_seconds = 46;
    st.snapshot.has_lr = true;
    st.snapshot.learning_rate = 0.0002;
    st.snapshot.loss.resize(0);
    st.snapshot.events.resize(0);
    st.snapshot.has_error = false;
    st.snapshot.has_endpoint = false;
    st.snapshot.status = TrainingRunStatus.Running;
    st.has_pending = false;
    st.has_deploy_failure = false;
    st.has_inspected = false;
    st.cancel_armed_until = -10.0;
    st.last_tick_at = now;
    push_event(st.snapshot, "start", "Training started", "训练已开始", false, 0);
    for _ in 0..preseed_steps {
        if st.snapshot.status != TrainingRunStatus.Running { break; }
        step_training_once(st);
    }
}

fn init_training(st: TrainingRun&, now: f64) {
    if st.initialized { return; }
    st.initialized = true;
    st.ceiling = 2.0;
    st.simulated = true;
    st.fail_deploy_once = true;
    st.failure_scenario = false;
    // Preseed 22 ticks (step 880 / 1860) so both train & validation curves, checkpoints, and epoch bars are rich immediately!
    reset_run(st, 22, now);
}

fn action_available(s: TrainingRunStatus, a: TrainingRunAction) -> bool {
    match a {
        Pause => s == TrainingRunStatus.Running,
        Resume => s == TrainingRunStatus.Paused,
        Cancel => s == TrainingRunStatus.Queued || s == TrainingRunStatus.Running || s == TrainingRunStatus.Paused,
        Retry => s == TrainingRunStatus.Failed,
        Restart => s == TrainingRunStatus.Failed || s == TrainingRunStatus.Completed || s == TrainingRunStatus.Cancelled,
        Deploy => s == TrainingRunStatus.Completed,
    }
}

fn status_text(ui: const kui_ui::Ui&, s: TrainingRunStatus) -> const u8[:] {
    match s {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Training", "训练中"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Completed => kui::tr(ui, "Completed", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Cancelled => kui::tr(ui, "Cancelled", "已取消"),
    }
}

fn format_dur(s: i64) -> u8[..20] {
    var out: u8[..20] = [];
    let txt = if s >= 60 { str(s / 60, "m ", s % 60, "s") } else { str(s, "s") };
    for i in 0..min(txt.len, 20) { out.push(txt[i]); }
    out
}

fn format_loss3(has_val: bool, val: f32) -> u8[..16] {
    var out: u8[..16] = [];
    if !has_val {
        let d = "—";
        for i in 0..d.len { out.push(d[i]); }
        return out;
    }
    let sc = (max(0.0, val) * 1000.0 + 0.5) as i64;
    let w = sc / 1000;
    let f = sc % 1000;
    let zp = if f < 10 { "00" } else if f < 100 { "0" } else { "" };
    let txt = str(w, ".", zp, f);
    for i in 0..min(txt.len, 16) { out.push(txt[i]); }
    out
}

fn apply_action(st: TrainingRun&, a: TrainingRunAction, now: f64) {
    if a == TrainingRunAction.Deploy && st.fail_deploy_once {
        st.fail_deploy_once = false;
        st.has_deploy_failure = true;
        return;
    }
    st.has_deploy_failure = false;
    match a {
        Pause => { st.snapshot.status = TrainingRunStatus.Paused; },
        Resume => { st.snapshot.status = TrainingRunStatus.Running; st.last_tick_at = now; },
        Cancel => { st.snapshot.status = TrainingRunStatus.Cancelled; },
        Retry => { st.snapshot.status = TrainingRunStatus.Running; st.snapshot.has_error = false; st.last_tick_at = now; },
        Restart => { reset_run(st, 0, now); },
        Deploy => { st.snapshot.has_endpoint = true; },
    }
}

fn render(st: TrainingRun&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("training-run");

    // Advance pending action (280ms)
    if st.has_pending {
        if rm || (now - st.pending_started_at) >= 0.28 {
            let act = st.pending.action;
            st.has_pending = false;
            apply_action(st, act, now);
        } else {
            ui.request_animation_frame();
        }
    }

    // Live simulation tick every 600ms while Running
    if st.snapshot.status == TrainingRunStatus.Running && !st.has_pending {
        if now - st.last_tick_at >= 0.60 {
            st.last_tick_at = now;
            step_training_once(st);
        }
        if !rm { ui.request_animation_frame(); }
    }

    // Handle scenario toggles (Healthy run / Out of memory)
    for sc in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(base, 5 + sc)) {
            st.failure_scenario = (sc == 1);
            reset_run(st, if sc == 1 { 15 } else { 22 }, now);
        }
    }

    // Handle action buttons
    let all_actions: TrainingRunAction[6] = [
        TrainingRunAction.Pause,
        TrainingRunAction.Resume,
        TrainingRunAction.Cancel,
        TrainingRunAction.Retry,
        TrainingRunAction.Restart,
        TrainingRunAction.Deploy,
    ];
    for ai in 0..6 {
        let act = all_actions[ai];
        let aid = kui_ui::eid_index(base, 20 + ai);
        if ui.was_clicked(aid) && !st.has_pending && action_available(st.snapshot.status, act) {
            if act == TrainingRunAction.Cancel && now >= st.cancel_armed_until {
                st.cancel_armed_until = now + 3.0;
            } else {
                st.cancel_armed_until = -10.0;
                st.request_id += 1;
                st.pending = TrainingRunRequest { id: st.request_id, action: act };
                st.has_pending = true;
                st.pending_started_at = now;
                st.has_deploy_failure = false;
            }
        }
    }

    // Handle keyboard inspection on graph
    let graph_id = kui_ui::eid_hash("training-loss-graph");
    if ui.was_clicked(graph_id) { ui.set_focus(graph_id, false); }
    if ui.is_focused(graph_id) && st.snapshot.loss.len > 0 {
        let n = st.snapshot.loss.len;
        let cur = if st.has_inspected { st.inspected } else { n - 1 };
        if ui.key_pressed_named("ArrowLeft") { st.has_inspected = true; st.inspected = max(0, cur - 1); }
        else if ui.key_pressed_named("ArrowRight") { st.has_inspected = true; st.inspected = min(n - 1, cur + 1); }
        else if ui.key_pressed_named("Home") { st.has_inspected = true; st.inspected = 0; }
        else if ui.key_pressed_named("End") { st.has_inspected = true; st.inspected = n - 1; }
        else if ui.key_pressed_named("Escape") { st.has_inspected = false; }
    }

    let train_col = if ui.dark_mode { kui_ui::rgb(0x60a5fa) } else { kui_ui::rgb(0x2563eb) };
    let val_col = if ui.dark_mode { kui_ui::rgb(0xc084fc) } else { kui_ui::rgb(0x9333ea) };

    // Latest / inspected train & validation values
    var cur_step = st.snapshot.step;
    var has_ct = false;
    var cur_train: f32 = 0.0;
    var has_cv = false;
    var cur_val: f32 = 0.0;
    if st.snapshot.loss.len > 0 {
        if st.has_inspected && st.inspected < st.snapshot.loss.len {
            let s = st.snapshot.loss[st.inspected];
            cur_step = s.step;
            has_ct = s.has_train; cur_train = s.train;
            has_cv = s.has_val; cur_val = s.validation;
        } else {
            let last = st.snapshot.loss[st.snapshot.loss.len - 1];
            cur_step = last.step;
            var k = st.snapshot.loss.len - 1;
            while k >= 0 {
                if !has_ct && st.snapshot.loss[k].has_train { has_ct = true; cur_train = st.snapshot.loss[k].train; }
                if !has_cv && st.snapshot.loss[k].has_val { has_cv = true; cur_val = st.snapshot.loss[k].validation; }
                if has_ct && has_cv { break; }
                k -= 1;
            }
        }
    }

    // Vector loss chart canvas
    let gw = min(482.0, max(280.0, ui.viewport_w - 84.0));
    let gh: f32 = 178.0;
    let ox: f32 = 30.0;
    let oy: f32 = 12.0;
    let pw = max(40.0, gw - 42.0);
    let ph = max(40.0, gh - 26.0);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 3 horizontal grid lines (2.0, 1.0, 0.0)
    let lvls: f32[3] = [0.0, 0.5, 1.0];
    for li in 0..3 {
        let gy = oy + ph * lvls[li];
        pb.reset();
        pb.add_rect(ox, gy, pw, 1.0);
        pb.fill_into(dl, p.line);
    }

    // Train loss polyline
    let total_f = max(1.0, st.snapshot.total_steps as f32);
    pb.reset();
    var started_t = false;
    for i in 0..st.snapshot.loss.len {
        let sm = st.snapshot.loss[i];
        if !sm.has_train { continue; }
        let x = ox + pw * (min(sm.step, st.snapshot.total_steps) / total_f);
        let y = oy + ph * (1.0 - kui_ui::clamp01(sm.train / st.ceiling));
        if started_t { pb.line_to(kui_ui::point(x, y)); } else { pb.move_to(kui_ui::point(x, y)); started_t = true; }
    }
    if started_t { pb.stroke_into(dl, 2.0, train_col, true); }

    // Validation loss polyline
    pb.reset();
    var started_v = false;
    for i in 0..st.snapshot.loss.len {
        let sm = st.snapshot.loss[i];
        if !sm.has_val { continue; }
        let x = ox + pw * (min(sm.step, st.snapshot.total_steps) / total_f);
        let y = oy + ph * (1.0 - kui_ui::clamp01(sm.validation / st.ceiling));
        if started_v { pb.line_to(kui_ui::point(x, y)); } else { pb.move_to(kui_ui::point(x, y)); started_v = true; }
    }
    if started_v { pb.stroke_into(dl, 2.0, val_col, true); }

    var graph = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Group)
        .tab_index(0)
        .w(gw)
        .h(gh)
        .relative()
        .rounded(r)
        .child(kui_ui::canvas_el(ui, gw, gh, dl.vertices))
        .child(kui_ui::div(ui).absolute().left(0.0).top(3.0).child(kui_ui::text_el(ui, "2.0").text_size(11.0).text_color(p.faint)))
        .child(kui_ui::div(ui).absolute().left(0.0).top(oy + ph * 0.5 - 8.0).child(kui_ui::text_el(ui, "1.0").text_size(11.0).text_color(p.faint)))
        .child(kui_ui::div(ui).absolute().left(0.0).bottom(6.0).child(kui_ui::text_el(ui, "0.0").text_size(11.0).text_color(p.faint)));

    if st.snapshot.loss.len == 0 {
        let wait_msg = if st.snapshot.status == TrainingRunStatus.Queued {
            kui::tr(ui, "Waiting for GPUs", "等待 GPU 资源")
        } else {
            kui::tr(ui, "Waiting for training samples", "等待训练样本")
        };
        graph = graph.child(
            kui_ui::div(ui).absolute().inset_0().flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, wait_msg).text_size(12.0).text_color(p.secondary))
        );
    }

    // 3-epoch segmented bar
    let progress = kui_ui::clamp01(st.snapshot.step / total_f);
    var epochs_row = kui_ui::div(ui).w_full().flex_row().gap(4.0);
    for ei in 0..st.snapshot.epochs {
        let part = kui_ui::clamp01(progress * st.snapshot.epochs - ei);
        epochs_row = epochs_row.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui).w_full().h(4.0).rounded(2.0).bg(p.line).overflow_hidden()
                        .child(kui_ui::div(ui).h_full().w_pct(part).rounded(2.0).bg(train_col))
                )
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Epoch", "轮次"), " ", ei + 1)).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
        );
    }

    // Stats row (Epoch, Learning rate, Elapsed, ETA)
    let cur_epoch = max(1, ceil(progress * st.snapshot.epochs) as i64);
    let elap_s = format_dur(st.snapshot.elapsed_seconds);
    let eta_s: u8[..20] = if st.snapshot.has_eta { format_dur(st.snapshot.eta_seconds) } else { var b: u8[..20] = []; let d = "—"; for k in 0..d.len { b.push(d[k]); } b };
    let stats_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(16.0)
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Epoch", "轮次")).text_size(11.5).text_color(p.secondary))
                .child(kui_ui::text_el(ui, str(cur_epoch, " / ", st.snapshot.epochs)).text_size(13.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Learning rate", "学习率")).text_size(11.5).text_color(p.secondary))
                .child(kui_ui::text_el(ui, "2.00e-4").text_size(13.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Elapsed", "已用时间")).text_size(11.5).text_color(p.secondary))
                .child(kui_ui::text_el(ui, elap_s).text_size(13.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "ETA", "预计剩余")).text_size(11.5).text_color(p.secondary))
                .child(kui_ui::text_el(ui, eta_s).text_size(13.0).font_medium().text_color(p.ink))
        );

    // Recent events (last 3 reversed)
    var ev_box = kui_ui::div(ui).w_full().min_h(56.0).flex_col().gap(2.0);
    if st.snapshot.events.len == 0 {
        ev_box = ev_box.child(kui_ui::text_el(ui, kui::tr(ui, "Evals and checkpoints show here", "在此显示评估和检查点")).text_size(12.0).text_color(p.secondary));
    } else {
        var shown: i64 = 0;
        var ei = st.snapshot.events.len - 1;
        while ei >= 0 && shown < 3 {
            let ev = st.snapshot.events[ei];
            let lbl = kui::tr(ui, ev.label_en, ev.label_zh);
            let txt = if ev.has_step { str(lbl, " · ", ev.step) } else { str(lbl) };
            ev_box = ev_box.child(
                kui_ui::div(ui).h(24.0).flex_row().items_center()
                    .child(kui_ui::text_el(ui, txt).text_size(12.0).text_color(p.secondary))
            );
            shown += 1;
            ei -= 1;
        }
    }

    // Action buttons
    let cancel_armed = now < st.cancel_armed_until;
    var act_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    for ai in 0..6 {
        let act = all_actions[ai];
        if !action_available(st.snapshot.status, act) { continue; }
        let lbl = match act {
            Pause => kui::tr(ui, "Pause", "暂停"),
            Resume => kui::tr(ui, "Resume", "继续"),
            Cancel => if cancel_armed { kui::tr(ui, "Confirm cancel", "确认取消") } else { kui::tr(ui, "Cancel", "取消") },
            Retry => kui::tr(ui, "Retry", "重试"),
            Restart => kui::tr(ui, "Run again", "重新运行"),
            Deploy => kui::tr(ui, "Deploy", "部署"),
        };
        let is_danger = act == TrainingRunAction.Cancel && cancel_armed;
        let is_pri = act == TrainingRunAction.Resume || act == TrainingRunAction.Retry || act == TrainingRunAction.Deploy;
        let bg_c = if is_danger { p.danger } else if is_pri { p.bright } else { p.panel };
        let fg_c = if is_danger { kgpui::white() } else if is_pri { p.inverse } else { p.ink };
        let bdr_c = if is_danger { p.danger } else if is_pri { p.bright } else { p.line };
        act_row = act_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 20 + ai))
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .h(30.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(8.0)
                .bg(bg_c)
                .border_1()
                .border_color(bdr_c)
                .opacity(if st.has_pending { 0.5 } else { 1.0 })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(fg_c).whitespace_nowrap())
        );
    }

    // Header
    let bm, has_bm = kui::infer_app_brand(st.snapshot.model);
    var hdr_left = kui_ui::div(ui).flex_row().items_center().gap(10.0);
    if has_bm { hdr_left = hdr_left.child(kui::brand_mark_el(ui, bm, 22.0, p.ink)); }
    hdr_left = hdr_left.child(
        kui_ui::div(ui).flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, st.snapshot.name).text_size(14.5).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, str(st.snapshot.model, " · ", st.snapshot.details)).text_size(12.0).text_color(p.secondary))
    );

    let legend_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).w(12.0).h(2.0).rounded_full().bg(train_col))
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Train", "训练"), " ", format_loss3(has_ct, cur_train))).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).w(12.0).h(2.0).rounded_full().bg(val_col))
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Validation", "验证"), " ", format_loss3(has_cv, cur_val))).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Step", "步骤"), " ", cur_step, " / ", st.snapshot.total_steps)).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(522.0)
        .p(18.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(10.0)
                .child(hdr_left)
                .child(kui_ui::text_el(ui, status_text(ui, st.snapshot.status)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(legend_row)
        .child(graph)
        .child(epochs_row)
        .child(stats_row)
        .child(ev_box);

    if st.snapshot.has_error {
        card = card.child(
            kui_ui::text_el(ui, kui::tr(ui, "GPU out of memory. Retry with a smaller batch.", "GPU 显存不足。请减小批量后重试。")).text_size(12.5).text_color(p.danger)
        );
    }
    if st.snapshot.has_endpoint {
        card = card.child(
            kui_ui::text_el(ui, str(kui::tr(ui, "Endpoint", "端点"), " ", kui::tr(ui, "Simulated endpoint", "模拟端点"))).text_size(12.0).text_color(p.secondary)
        );
    }
    if st.has_deploy_failure {
        card = card.child(
            kui_ui::text_el(ui, kui::tr(ui, "Simulated deployment failed; retry.", "模拟部署失败，请重试。")).text_size(12.5).text_color(p.danger)
        );
    }
    if st.has_pending {
        card = card.child(
            kui_ui::text_el(ui, kui::tr(ui, "Waiting for host confirmation…", "等待宿主确认…")).text_size(12.0).text_color(p.secondary)
        );
    }

    card = card
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .pt(12.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sample dataset · 48,210 examples", "样例数据集 · 48,210 条")).text_size(12.0).text_color(p.secondary))
                .child(act_row)
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Simulated training data", "模拟训练数据")).text_size(11.5).text_color(p.faint));

    // Story scenario switcher (Healthy run / Out of memory)
    var scen_row = kui_ui::div(ui).flex_row().flex_wrap().justify_center().gap(8.0);
    for sc in 0..2 {
        let lbl = if sc == 0 { kui::tr(ui, "Healthy run", "正常运行") } else { kui::tr(ui, "Out of memory", "显存不足") };
        let active = st.failure_scenario == (sc == 1);
        scen_row = scen_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 5 + sc))
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .selected(active)
                .h(30.0)
                .px_pad(11.0)
                .flex_none()
                .rounded(r)
                .bg(if active { p.bright } else { p.panel })
                .border_1()
                .border_color(if active { p.bright } else { p.line })
                .hover_bg(if active { kui::primary_hover(p, 0.12) } else { p.hover })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(if active { p.inverse } else { p.ink }).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card)
        .child(scen_row)
}

var preview_states: TrainingRun[24] = [TrainingRun { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:training_run:session") {
        g_demo = TrainingRun { .. };
    }
    init_training(g_demo, kui_ui::now_secs());
    render(g_demo, ui)
}
