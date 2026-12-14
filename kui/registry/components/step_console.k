// Connected execution pipeline stepper paired with a docked step log console.
// Direct pure-K port of upstream KUI `registry/src/components/step_console.rs`
// and `apps/story/src/extra_story/observability.rs` ("step-console").

namespace kui_step_console;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum StepStatus {
    Pending,
    Running,
    Succeeded,
    Warning,
    Failed,
    Skipped,
}

enum StepLogLevel {
    Debug,
    Info,
    Warn,
    Error,
}

struct StepMetric {
    name: u8[..32],
    value: u8[..48],
}

fn metric(name: const u8[:], value: const u8[:]) -> StepMetric {
    var n: u8[..32] = [];
    n.append(name);
    var v: u8[..48] = [];
    v.append(value);
    return StepMetric { name: n, value: v };
}

struct StepStage {
    id: u8[..32],
    label: u8[..64],
    status: StepStatus,
    has_offset: bool,
    offset_ms: f64,
    has_duration: bool,
    duration_ms: f64,
    summary: u8[..160],
    detail: u8[..160],
    metrics: StepMetric[..6],
}

fn stage(
    id: const u8[:],
    label: const u8[:],
    status: StepStatus,
    offset_ms: f64,
    duration_ms: f64,
    summary: const u8[:],
    detail: const u8[:],
    metrics: StepMetric[..6],
) -> StepStage {
    var sid: u8[..32] = [];
    sid.append(id);
    var lbl: u8[..64] = [];
    lbl.append(label);
    var sum: u8[..160] = [];
    sum.append(summary);
    var det: u8[..160] = [];
    det.append(detail);
    return StepStage {
        id: sid,
        label: lbl,
        status: status,
        has_offset: offset_ms >= 0.0,
        offset_ms: max(0.0, offset_ms),
        has_duration: duration_ms >= 0.0,
        duration_ms: max(0.0, duration_ms),
        summary: sum,
        detail: det,
        metrics: metrics,
    };
}

struct StepLogLine {
    id: u8[..32],
    stage_id: u8[..32],
    timestamp: u8[..24],
    level: StepLogLevel,
    source: u8[..32],
    message: u8[..192],
}

fn log_line(
    id: const u8[:],
    stage_id: const u8[:],
    timestamp: const u8[:],
    level: StepLogLevel,
    source: const u8[:],
    message: const u8[:],
) -> StepLogLine {
    var lid: u8[..32] = [];
    lid.append(id);
    var sid: u8[..32] = [];
    sid.append(stage_id);
    var ts: u8[..24] = [];
    ts.append(timestamp);
    var src: u8[..32] = [];
    src.append(source);
    var msg: u8[..192] = [];
    msg.append(message);
    return StepLogLine {
        id: lid,
        stage_id: sid,
        timestamp: ts,
        level: level,
        source: src,
        message: msg,
    };
}

fn status_label(ui: const kui_ui::Ui&, s: StepStatus) -> const u8[:] {
    match s {
        Pending => kui::tr(ui, "Pending", "等待中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Succeeded => kui::tr(ui, "Succeeded", "已完成"),
        Warning => kui::tr(ui, "Warning", "警告"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Skipped => kui::tr(ui, "Skipped", "已跳过"),
    }
}

fn status_color(s: StepStatus) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match s {
        Succeeded => c.success,
        Running => c.accent,
        Warning => c.warning,
        Failed => c.danger,
        Pending => c.text_muted,
        Skipped => c.text_muted,
    }
}

fn level_tag(lv: StepLogLevel) -> const u8[:] {
    match lv {
        Debug => "DEBUG",
        Info => "INFO",
        Warn => "WARN",
        Error => "ERROR",
    }
}

fn level_color(lv: StepLogLevel) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match lv {
        Error => c.danger,
        Warn => c.warning,
        Info => c.accent,
        Debug => c.text_muted,
    }
}

fn fmt_ms(has: bool, ms: f64) -> u8[>..] {
    var out: u8[>..] = [];
    if !has {
        out.append("—");
        return out;
    }
    if ms >= 1000.0 {
        let hundredths: i64 = (ms / 10.0 + 0.5) as i64;
        let whole = hundredths / 100;
        let frac = hundredths % 100;
        if frac < 10 {
            format(out, whole, ".0", frac, "s");
        } else {
            format(out, whole, ".", frac, "s");
        }
    } else {
        format(out, (ms + 0.5) as i64, "ms");
    }
    return out;
}

fn pick_follow_idx(stages: const StepStage[:]) -> i64 {
    for i in 0..stages.len {
        if stages[i].status == StepStatus.Failed { return i; }
    }
    var r = stages.len - 1;
    while r >= 0 {
        if stages[r].status == StepStatus.Running { return r; }
        r = r - 1;
    }
    r = stages.len - 1;
    while r >= 0 {
        if stages[r].status != StepStatus.Pending { return r; }
        r = r - 1;
    }
    return 0;
}

struct StepConsole {
    id: u8[..64],
    title: u8[..96],
    stages: StepStage[..12],
    logs: StepLogLine[..32],
}

fn new(id: const u8[:], title: const u8[:], stages: StepStage[..12], logs: StepLogLine[..32]) -> StepConsole {
    var cid: u8[..64] = [];
    cid.append(id);
    var t: u8[..96] = [];
    t.append(title);
    return StepConsole { id: cid, title: t, stages: stages, logs: logs };
}

fn render(sc: const StepConsole&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let c = kui::theme_global().tokens.colors;
    let r_surf = kui::surface_radius();

    let root_eid = kui_ui::eid_hash(sc.id);
    let follow_eid = kui_ui::eid_child(root_eid, "follow");
    let scope_eid = kui_ui::eid_child(root_eid, "scope");
    let errors_eid = kui_ui::eid_child(root_eid, "errors");
    let stage_base = kui_ui::eid_child(root_eid, "stage");

    let n_stages = sc.stages.len;
    let default_idx = pick_follow_idx(sc.stages);

    // State in root_eid.int_val:
    // bits 0..7 = selected_idx
    // bit 8 = auto_follow (default 1)
    // bit 9 = show_all_logs (default 0)
    // bit 10 = errors_only (default 0)
    var sel_idx = default_idx;
    var auto_follow = true;
    var show_all_logs = false;
    var errors_only = false;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = (default_idx & 0xff) | (1 << 8);
        }
        sel_idx = st.int_val & 0xff;
        auto_follow = ((st.int_val >> 8) & 1) != 0;
        show_all_logs = ((st.int_val >> 9) & 1) != 0;
        errors_only = ((st.int_val >> 10) & 1) != 0;
    }

    if ui.was_clicked(follow_eid) {
        auto_follow = !auto_follow;
        if auto_follow { sel_idx = default_idx; }
    }
    if ui.was_clicked(scope_eid) {
        show_all_logs = !show_all_logs;
    }
    if ui.was_clicked(errors_eid) {
        errors_only = !errors_only;
    }
    for i in 0..n_stages {
        if ui.was_clicked(kui_ui::eid_index(stage_base, i)) {
            sel_idx = i;
            auto_follow = false;
        }
    }
    if sel_idx < 0 || sel_idx >= n_stages { sel_idx = 0; }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = (sel_idx & 0xff)
            | (if auto_follow { 1 << 8 } else { 0 })
            | (if show_all_logs { 1 << 9 } else { 0 })
            | (if errors_only { 1 << 10 } else { 0 });
    }

    // Compute max duration
    var max_ms: f64 = 1.0;
    for i in 0..n_stages {
        if sc.stages[i].has_duration && sc.stages[i].duration_ms > max_ms {
            max_ms = sc.stages[i].duration_ms;
        }
    }

    // Left stepper list
    var stepper_list = kui_ui::div(ui)
        .w_full()
        .max_h(360.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(6.0);

    for i in 0..n_stages {
        let stg = sc.stages[i];
        let is_sel = i == sel_idx;
        let dot_col = status_color(stg.status);
        let ratio: f32 = if stg.has_duration { kui_ui::clampf((stg.duration_ms / max_ms) as f32, 0.05, 1.0) } else { 0.0 };

        var stg_logs: i64 = 0;
        var stg_errs: i64 = 0;
        for li in 0..sc.logs.len {
            if sc.logs[li].stage_id == stg.id {
                stg_logs = stg_logs + 1;
                if sc.logs[li].level == StepLogLevel.Error {
                    stg_errs = stg_errs + 1;
                }
            }
        }

        let seid = kui_ui::eid_index(stage_base, i);
        let bdr_col = if is_sel { c.accent } else if ui.is_hovered(seid) { c.border_strong } else { c.border };
        let bg_col = if is_sel { c.accent_subtle } else { c.surface };

        var meta_s: u8[>..] = [];
        format(
            meta_s,
            "+", fmt_ms(stg.has_offset, stg.offset_ms),
            " · ", status_label(ui, stg.status),
            " · ", stg_logs, " ", kui::tr(ui, "logs", "日志"),
        );

        var sub_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(6.0)
            .child(kui_ui::text_el(ui, meta_s).text_size(11.0).text_color(c.text_secondary));
        if stg_errs > 0 {
            var err_s: u8[>..] = [];
            format(err_s, stg_errs, " err");
            sub_row = sub_row.child(
                kui_ui::text_el(ui, err_s)
                    .flex_none()
                    .text_size(11.0)
                    .font_medium()
                    .text_color(c.danger)
                    .whitespace_nowrap()
            );
        }

        var stg_card = kui_ui::div(ui)
            .id_u64(seid)
            .w_full()
            .p(10.0)
            .rounded(r_surf)
            .border_1()
            .border_color(bdr_col)
            .bg(bg_col)
            .cursor_pointer()
            .flex_col()
            .gap(5.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui_ui::div(ui).flex_none().size(8.0).rounded_full().bg(dot_col))
                            .child(
                                kui_ui::text_el(ui, stg.label)
                                    .flex_1()
                                    .min_w(0.0)
                                    .text_size(13.0)
                                    .font_medium()
                                    .text_color(c.foreground)
                            )
                    )
                    .child(
                        kui_ui::text_el(ui, fmt_ms(stg.has_duration, stg.duration_ms))
                            .flex_none()
                            .text_size(12.0)
                            .font_medium()
                            .text_color(c.foreground)
                            .whitespace_nowrap()
                    )
            )
            .child(sub_row);

        if ratio > 0.0 {
            stg_card = stg_card.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(3.0)
                    .rounded_full()
                    .bg(c.border)
                    .overflow_hidden()
                    .child(kui_ui::div(ui).h_full().w_pct(ratio).rounded_full().bg(dot_col))
            );
        }
        stepper_list = stepper_list.child(stg_card);
    }

    // Right column: stage summary + metrics + log console
    var right_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(8.0);

    if n_stages > 0 {
        let sel = sc.stages[sel_idx];
        var sum_card = kui_ui::div(ui)
            .w_full()
            .p(10.0)
            .rounded(r_surf)
            .bg(c.surface_muted)
            .border_1()
            .border_color(c.border)
            .flex_col()
            .gap(4.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, sel.label).text_size(13.0).font_medium().text_color(c.foreground))
                    .child(
                        kui_ui::text_el(ui, status_label(ui, sel.status))
                            .flex_none()
                            .text_size(11.0)
                            .font_medium()
                            .text_color(status_color(sel.status))
                            .whitespace_nowrap()
                    )
            );
        if sel.summary.len > 0 {
            sum_card = sum_card.child(kui_ui::text_el(ui, sel.summary).text_size(12.0).text_color(c.text_secondary));
        }
        if sel.detail.len > 0 {
            sum_card = sum_card.child(kui_ui::text_el(ui, sel.detail).text_size(11.0).text_color(c.text_muted));
        }
        right_col = right_col.child(sum_card);

        if sel.metrics.len > 0 {
            var mrow = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
            for mi in 0..sel.metrics.len {
                mrow = mrow.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(3.0)
                        .rounded(r_surf)
                        .bg(c.surface_muted)
                        .border_1()
                        .border_color(c.border)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, sel.metrics[mi].name).text_size(11.0).text_color(c.text_secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, sel.metrics[mi].value).text_size(11.0).font_medium().text_color(c.accent).whitespace_nowrap())
                );
            }
            right_col = right_col.child(mrow);
        }
    }

    var log_box = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .rounded(r_surf)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .min_h(210.0)
        .max_h(320.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(3.0);

    var shown_logs: i64 = 0;
    for li in 0..sc.logs.len {
        let ln = sc.logs[li];
        let stage_ok = show_all_logs || n_stages == 0 || ln.stage_id == sc.stages[sel_idx].id;
        let level_ok = !errors_only || ln.level == StepLogLevel.Error;
        if !stage_ok || !level_ok { continue; }
        shown_logs = shown_logs + 1;
        log_box = log_box.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(2.0)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::text_el(ui, ln.timestamp).flex_none().w(104.0).text_size(11.5).font_mono().text_color(c.text_muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, level_tag(ln.level)).flex_none().w(48.0).text_size(11.5).font_medium().font_mono().text_color(level_color(ln.level)).whitespace_nowrap())
                .child(kui_ui::text_el(ui, ln.source).flex_none().w(72.0).text_size(11.5).text_color(c.text_secondary).truncate())
                .child(kui_ui::text_el(ui, ln.message).flex_1().min_w(0.0).text_size(12.0).text_color(c.foreground))
        );
    }
    if shown_logs == 0 {
        log_box = log_box.child(
            kui_ui::div(ui)
                .p(16.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No logs match the current stage filter.", "当前步骤暂无匹配日志。"))
                        .text_size(12.0)
                        .text_color(c.text_muted)
                )
        );
    }
    right_col = right_col.child(log_box);

    // Header toggle chips
    let chip_follow = kui_ui::div(ui)
        .id_u64(follow_eid)
        .flex_none()
        .px_pad(10.0)
        .py_pad(4.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if auto_follow { c.accent } else { c.border })
        .bg(if auto_follow { c.accent } else { c.surface })
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Auto-follow", "自动跟随"))
                .text_size(11.0)
                .font_medium()
                .text_color(if auto_follow { c.accent_foreground } else { c.text_secondary })
                .whitespace_nowrap()
        );

    let scope_lbl = if show_all_logs { kui::tr(ui, "All logs", "全链路") } else { kui::tr(ui, "Current step", "当前步骤") };
    let chip_scope = kui_ui::div(ui)
        .id_u64(scope_eid)
        .flex_none()
        .px_pad(10.0)
        .py_pad(4.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if show_all_logs { c.accent } else { c.border })
        .bg(if show_all_logs { c.accent } else { c.surface })
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, scope_lbl)
                .text_size(11.0)
                .font_medium()
                .text_color(if show_all_logs { c.accent_foreground } else { c.text_secondary })
                .whitespace_nowrap()
        );

    let chip_err = kui_ui::div(ui)
        .id_u64(errors_eid)
        .flex_none()
        .px_pad(10.0)
        .py_pad(4.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if errors_only { c.accent } else { c.border })
        .bg(if errors_only { c.accent } else { c.surface })
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Errors", "仅错误"))
                .text_size(11.0)
                .font_medium()
                .text_color(if errors_only { c.accent_foreground } else { c.text_secondary })
                .whitespace_nowrap()
        );

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Rocket, 15.0, c.foreground))
                .child(kui_ui::text_el(ui, sc.title).text_size(14.0).font_medium().text_color(c.foreground))
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(chip_follow)
                .child(chip_scope)
                .child(chip_err)
        );

    let narrow = ui.viewport_w < 680.0;
    var left_wrap = kui_ui::div(ui).child(stepper_list);
    if narrow {
        left_wrap = left_wrap.w_full();
    } else {
        left_wrap = left_wrap.w(268.0).flex_none();
    }

    var split = if narrow {
        kui_ui::div(ui).w_full().flex_col().gap(12.0)
    } else {
        kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0)
    };
    split = split.child(left_wrap).child(right_col);

    return kui_ui::div(ui)
        .id(sc.id)
        .w_full()
        .max_w(920.0)
        .p(16.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(split);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var m0: StepMetric[..6] = [];
    m0.push(metric("image", "ok"));
    m0.push(metric("disk", "14 GB"));

    var m1: StepMetric[..6] = [];
    m1.push(metric("pid", "4821"));
    m1.push(metric("ready", "1.42s"));

    var m2: StepMetric[..6] = [];

    var stages: StepStage[..12] = [];
    stages.push(stage(
        "preflight",
        kui::tr(ui, "Preflight checks", "环境检查"),
        StepStatus.Succeeded,
        0.0,
        180.0,
        kui::tr(ui, "Disk, socket paths and runtime image verified.", "磁盘、套接字路径与镜像校验完成。"),
        "",
        m0,
    ));
    stages.push(stage(
        "boot",
        kui::tr(ui, "Runtime boot", "运行时启动"),
        StepStatus.Succeeded,
        180.0,
        1420.0,
        kui::tr(ui, "Worker process booted and published health endpoint.", "工作进程启动并发布健康端点。"),
        "",
        m1,
    ));
    stages.push(stage(
        "attach",
        kui::tr(ui, "Client attach", "客户端连接"),
        StepStatus.Running,
        1600.0,
        340.0,
        kui::tr(ui, "Handshake complete; streaming live diagnostics.", "握手完成，正在接收实时数据。"),
        kui::tr(ui, "Active stage updates automatically when Auto-follow is enabled.", "开启自动跟随时会跟踪最新活动步骤。"),
        m2,
    ));

    var logs: StepLogLine[..32] = [];
    logs.push(log_line("l1", "preflight", "10:12:01.020", StepLogLevel.Info, "preflight", "image checksum verified"));
    logs.push(log_line("l2", "boot", "10:12:01.180", StepLogLevel.Info, "runtime", "worker process spawned pid=4821"));
    logs.push(log_line("l3", "boot", "10:12:02.410", StepLogLevel.Warn, "runtime", "cold cache warmup took 620ms"));
    logs.push(log_line("l4", "attach", "10:12:02.600", StepLogLevel.Info, "client", "session attached over local transport"));
    logs.push(log_line("l5", "attach", "10:12:02.940", StepLogLevel.Info, "client", "subscribed to live event stream"));

    let sc = new("story-step-console", kui::tr(ui, "Pipeline execution", "流水线执行"), stages, logs);
    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(sc, ui));
}
