namespace kui_agent_steering;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// ---------------------------------------------------------------------------
// AgentSteering — Live agent plan steering card with mid-run guidance queue,
// instant interrupt-now injection, Chat/Act mode pill & policy menu.
// 1:1 port of upstream `registry/src/components/agent_steering.rs`.
// ---------------------------------------------------------------------------

let SPARK_FOUR_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";
let PENDING_DASH_SVG: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.2\" stroke-dasharray=\"2 2.2\"></circle>";
let BOLT_MINI_SVG: const u8[:] = "<path d=\"M6.9 1 2.6 6.6h3l-.5 4.4 4.3-5.6h-3L6.9 1Z\" fill=\"currentColor\"></path>";
let CORNER_NOTE_SVG: const u8[:] = "<path d=\"M3.5 2.5v4.2c0 1.4 1.1 2.5 2.5 2.5h4.5m-2-2.2 2.3 2.2-2.3 2.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum SteerRunStatus {
    Running,
    Paused,
    Done,
}

enum SteerStepStatus {
    Pending,
    Active,
    Done,
}

enum SteerPickedMode {
    NextStep,
    InterruptNow,
}

struct SteerStepNote {
    id: const u8[:] = "",
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
    mode: SteerPickedMode = SteerPickedMode.NextStep,
}

struct SteerStep {
    id: const u8[:] = "",
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    status: SteerStepStatus = SteerStepStatus.Pending,
    secs: f32 = 0.0,
    notes: SteerStepNote[..4] = [],
}

struct SteerQueuedNote {
    id: const u8[:] = "",
    text: const u8[:] = "",
    text_zh: const u8[:] = "",
}

enum AgentSteeringEvent {
    Queued,
    Interrupted,
    QueueRemoved,
    StepFinished,
    StatusChanged,
    ModeChanged,
    PolicyChanged,
    Replayed,
}

struct AgentSteering {
    id: const u8[:] = "agent-steering",
    title: const u8[:] = "Migrate users table",
    title_zh: const u8[:] = "迁移 users 数据表",
    agent: const u8[:] = "Opus 5.5",
    steps: SteerStep[..8] = [],
    queue: SteerQueuedNote[..6] = [],
    status: SteerRunStatus = SteerRunStatus.Running,
    act_mode: bool = true,
    policy_idx: i64 = 0,
    policy_open: bool = false,
    base_run_secs: f32 = 128.0,
    active_step_accum: f32 = 0.0,
    run_accum: f32 = 0.0,
    preset_idx: i64 = 0,
    loading: bool = false,
    empty: bool = false,
    toast_code: i64 = 0,
}

fn populate_default_steering(s: AgentSteering&) {
    s.id = "agent-steering";
    s.title = "Migrate users table";
    s.title_zh = "迁移 users 数据表";
    s.agent = "Opus 5.5";
    s.status = SteerRunStatus.Running;
    s.act_mode = true;
    s.policy_idx = 0;
    s.policy_open = false;
    s.base_run_secs = 128.0;
    s.active_step_accum = 0.0;
    s.run_accum = 0.0;
    s.preset_idx = 0;
    s.loading = false;
    s.empty = false;
    s.toast_code = 0;
    s.steps.clear();
    s.steps.push(SteerStep {
        id: "s1",
        label: "Read schema and 14 migrations",
        label_zh: "读取数据表结构与 14 份迁移脚本",
        status: SteerStepStatus.Done,
        secs: 1.4,
    });
    s.steps.push(SteerStep {
        id: "s2",
        label: "Plan the split into accounts and profiles",
        label_zh: "规划拆分为 accounts 与 profiles 表",
        status: SteerStepStatus.Active,
        secs: 2.4,
    });
    s.steps.push(SteerStep {
        id: "s3",
        label: "Write migration 0042_split_users",
        label_zh: "编写迁移脚本 0042_split_users",
        status: SteerStepStatus.Pending,
        secs: 0.0,
    });
    s.steps.push(SteerStep {
        id: "s4",
        label: "Dry run on staging",
        label_zh: "在预发布环境执行预演",
        status: SteerStepStatus.Pending,
        secs: 0.0,
    });
    s.steps.push(SteerStep {
        id: "s5",
        label: "Open a pull request for review",
        label_zh: "发起拉取请求等待代码审查",
        status: SteerStepStatus.Pending,
        secs: 0.0,
    });
    s.queue.clear();
    s.queue.push(SteerQueuedNote {
        id: "q1",
        text: "Use Postgres 16 syntax – prod isn't on 17 yet",
        text_zh: "请使用 Postgres 16 语法——生产环境尚未升级到 17",
    });
}

fn preset_prompt_en(idx: i64) -> const u8[:] {
    match idx % 3 {
        0 => "Keep legacy user_id views for zero-downtime rollout",
        1 => "Add NOT VALID foreign keys before concurrent validation",
        _ => "Skip dropping old columns until next release window",
    }
}

fn preset_prompt_zh(idx: i64) -> const u8[:] {
    match idx % 3 {
        0 => "保留旧版 user_id 视图以确保零停机发布",
        1 => "先添加 NOT VALID 外键约束再异步校验",
        _ => "暂不删除旧列，留到下一个发布窗口处理",
    }
}

fn format_mm_ss(total_secs: f32) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if total_secs < 0.0 { 0.0 } else { total_secs };
    let total_i: i64 = clamped as i64;
    let mins = total_i / 60;
    let secs = total_i % 60;
    if mins > 0 {
        if secs < 10 {
            out.append(str(mins, "m 0", secs, "s"));
        } else {
            out.append(str(mins, "m ", secs, "s"));
        }
    } else {
        out.append(str(secs, "s"));
    }
    out
}

fn format_step_secs(secs: f32) -> u8[..16] {
    var out: u8[..16] = [];
    let clamped = if secs < 0.0 { 0.0 } else { secs };
    let tenths: i64 = (clamped * 10.0) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    out.append(str(whole, ".", frac, "s"));
    out
}

fn draw_spinner_arc(ui: kui_ui::Ui&, size: f32, col: kgpui::Hsla, angle: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cx = size * 0.5;
    let cy = size * 0.5;
    let r = size * 0.38;

    // Subtle track ring
    var track = kui_ui::PathBuilder { .. };
    track.add_circle(cx, cy, r, 20);
    track.stroke_into(dl, 1.35, col.with_alpha(0.22), true);

    // Spinning 210-deg arc
    var arc = kui_ui::PathBuilder { .. };
    let segs: i64 = 16;
    let span: f32 = 3.65;
    var i: i64 = 0;
    while i <= segs {
        let fi: f32 = i;
        let fs: f32 = segs;
        let a = angle + (fi / fs) * span;
        let px = cx + cos(a) * r;
        let py = cy + sin(a) * r;
        if i == 0 {
            arc.move_to(kui_ui::point(px, py));
        } else {
            arc.line_to(kui_ui::point(px, py));
        }
        i = i + 1;
    }
    arc.stroke_into(dl, 1.65, col, false);
    kui_ui::canvas_el(ui, size, size, dl.vertices)
}

fn policy_name(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => kui::tr(ui, "Auto-edit", "自动编辑"),
        2 => kui::tr(ui, "Full auto", "全自动"),
        _ => kui::tr(ui, "Ask on risk", "风险询问"),
    }
}

fn policy_icon(idx: i64) -> kui::ProIcon {
    match idx {
        1 => kui::ProIcon.Sparkles,
        2 => kui::ProIcon.Bolt,
        _ => kui::ProIcon.Shield,
    }
}

fn render(ui: kui_ui::Ui&, st: AgentSteering&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State layout:
    // sid1: int_val bitfield
    //   bits 0..2: active_idx (0..5; 5 = all done)
    //   bits 3..4: status (0=Running, 1=Paused, 2=Done)
    //   bit 5: act_mode (1=Act, 0=Chat)
    //   bits 6..7: policy_idx (0..2)
    //   bit 8: policy_open
    //   bits 9..11: preset_idx (0..2)
    //   bits 12..14: q_flags (bit12=default q1 present, bit13=preset0 queued, bit14=preset1 queued)
    //   bits 15..17: absorbed_mask (bit15=q1 absorbed into active, bit16=instant note injected, bit17=q_extra absorbed)
    //   bits 18..20: toast_code (0=none, 1=queued, 2=interrupted, 3=advanced, 4=replayed)
    // sid2: float_val = start_time, scroll_x = paused_accum
    let sid1 = kui_ui::eid_hash(str(st.id, "_state1"));
    let sid2 = kui_ui::eid_hash(str(st.id, "_state2"));

    var active_idx: i64 = 1;
    var status_code: i64 = 0;
    var act_mode: bool = true;
    var policy_idx: i64 = 0;
    var policy_open: bool = false;
    var preset_idx: i64 = 0;
    var q_flags: i64 = 1;
    var absorbed_mask: i64 = 0;
    var toast_code: i64 = 0;
    var started_at: f32 = now;

    {
        let r .= ui.state_of(sid1);
        if !r.initialized {
            r.initialized = true;
            // active_idx=1, status=0, act_mode=1, policy=0, policy_open=0, preset=0, q_flags=1
            r.int_val = 1 | (1 << 5) | (1 << 12);
        }
        let v = r.int_val;
        active_idx = v & 7;
        status_code = (v >> 3) & 3;
        act_mode = ((v >> 5) & 1) != 0;
        policy_idx = (v >> 6) & 3;
        policy_open = ((v >> 8) & 1) != 0;
        preset_idx = (v >> 9) & 7;
        q_flags = (v >> 12) & 7;
        absorbed_mask = (v >> 15) & 7;
        toast_code = (v >> 18) & 7;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.float_val = now;
            r2.scroll_x = 0.0;
        }
        started_at = r2.float_val;
    }

    // Check clicks from previous frame
    let eid_status_btn = kui_ui::eid_hash(str(st.id, "_status_btn"));
    let eid_finish_step = kui_ui::eid_hash(str(st.id, "_finish_step"));
    let eid_mode_chat = kui_ui::eid_hash(str(st.id, "_mode_chat"));
    let eid_mode_act = kui_ui::eid_hash(str(st.id, "_mode_act"));
    let eid_policy_btn = kui_ui::eid_hash(str(st.id, "_policy_btn"));
    let eid_pol_0 = kui_ui::eid_hash(str(st.id, "_pol_0"));
    let eid_pol_1 = kui_ui::eid_hash(str(st.id, "_pol_1"));
    let eid_pol_2 = kui_ui::eid_hash(str(st.id, "_pol_2"));
    let eid_cycle_preset = kui_ui::eid_hash(str(st.id, "_cycle_preset"));
    let eid_send_next = kui_ui::eid_hash(str(st.id, "_send_next"));
    let eid_send_now = kui_ui::eid_hash(str(st.id, "_send_now"));
    let eid_q_now_0 = kui_ui::eid_hash(str(st.id, "_q_now_0"));
    let eid_q_rm_0 = kui_ui::eid_hash(str(st.id, "_q_rm_0"));
    let eid_q_now_1 = kui_ui::eid_hash(str(st.id, "_q_now_1"));
    let eid_q_rm_1 = kui_ui::eid_hash(str(st.id, "_q_rm_1"));
    let eid_q_now_2 = kui_ui::eid_hash(str(st.id, "_q_now_2"));
    let eid_q_rm_2 = kui_ui::eid_hash(str(st.id, "_q_rm_2"));

    var changed = false;

    if ui.was_clicked(eid_status_btn) {
        if status_code == 0 {
            status_code = 1;
        } else if status_code == 1 {
            status_code = 0;
        } else {
            // Replay
            active_idx = 1;
            status_code = 0;
            q_flags = 1;
            absorbed_mask = 0;
            toast_code = 4;
            started_at = now;
        }
        changed = true;
    }

    if ui.was_clicked(eid_finish_step) && status_code != 2 {
        if active_idx < 4 {
            // Drain queued notes into next step
            if (q_flags & 1) != 0 {
                absorbed_mask = absorbed_mask | 1;
            }
            if (q_flags & 6) != 0 {
                absorbed_mask = absorbed_mask | 4;
            }
            q_flags = 0;
            active_idx = active_idx + 1;
            status_code = 0;
            toast_code = 3;
        } else {
            active_idx = 5;
            status_code = 2;
            q_flags = 0;
            toast_code = 3;
        }
        changed = true;
    }

    if ui.was_clicked(eid_mode_chat) {
        act_mode = false;
        changed = true;
    }
    if ui.was_clicked(eid_mode_act) {
        act_mode = true;
        changed = true;
    }
    if ui.was_clicked(eid_policy_btn) {
        policy_open = !policy_open;
        changed = true;
    }
    if ui.was_clicked(eid_pol_0) {
        policy_idx = 0;
        policy_open = false;
        changed = true;
    }
    if ui.was_clicked(eid_pol_1) {
        policy_idx = 1;
        policy_open = false;
        changed = true;
    }
    if ui.was_clicked(eid_pol_2) {
        policy_idx = 2;
        policy_open = false;
        changed = true;
    }
    if ui.was_clicked(eid_cycle_preset) {
        preset_idx = (preset_idx + 1) % 3;
        changed = true;
    }
    if ui.was_clicked(eid_send_next) {
        if (q_flags & 2) == 0 {
            q_flags = q_flags | 2;
        } else {
            q_flags = q_flags | 4;
        }
        preset_idx = (preset_idx + 1) % 3;
        toast_code = 1;
        changed = true;
    }
    if ui.was_clicked(eid_send_now) {
        absorbed_mask = absorbed_mask | 2;
        preset_idx = (preset_idx + 1) % 3;
        toast_code = 2;
        changed = true;
    }
    if ui.was_clicked(eid_q_now_0) {
        q_flags = q_flags & (7 ^ 1);
        absorbed_mask = absorbed_mask | 1;
        toast_code = 2;
        changed = true;
    }
    if ui.was_clicked(eid_q_rm_0) {
        q_flags = q_flags & (7 ^ 1);
        changed = true;
    }
    if ui.was_clicked(eid_q_now_1) {
        q_flags = q_flags & (7 ^ 2);
        absorbed_mask = absorbed_mask | 2;
        toast_code = 2;
        changed = true;
    }
    if ui.was_clicked(eid_q_rm_1) {
        q_flags = q_flags & (7 ^ 2);
        changed = true;
    }
    if ui.was_clicked(eid_q_now_2) {
        q_flags = q_flags & (7 ^ 4);
        absorbed_mask = absorbed_mask | 4;
        toast_code = 2;
        changed = true;
    }
    if ui.was_clicked(eid_q_rm_2) {
        q_flags = q_flags & (7 ^ 4);
        changed = true;
    }

    if changed {
        let packed = (active_idx & 7)
            | ((status_code & 3) << 3)
            | ((if act_mode { 1 } else { 0 }) << 5)
            | ((policy_idx & 3) << 6)
            | ((if policy_open { 1 } else { 0 }) << 8)
            | ((preset_idx & 7) << 9)
            | ((q_flags & 7) << 12)
            | ((absorbed_mask & 7) << 15)
            | ((toast_code & 7) << 18);
        {
            let r .= ui.state_of(sid1);
            r.int_val = packed;
        }
        {
            let r2 .= ui.state_of(sid2);
            r2.float_val = started_at;
        }
    }

    // Apply live state onto st struct
    st.status = match status_code {
        1 => SteerRunStatus.Paused,
        2 => SteerRunStatus.Done,
        _ => SteerRunStatus.Running,
    };
    st.act_mode = act_mode;
    st.policy_idx = policy_idx;
    st.policy_open = policy_open;
    st.preset_idx = preset_idx;
    st.toast_code = toast_code;

    // Update step statuses and notes from state
    let elapsed_live = if status_code == 0 { now - started_at } else { 0.0 };
    let total_run_secs = st.base_run_secs + (if elapsed_live > 0.0 { elapsed_live } else { 0.0 });
    let active_step_secs = 2.4 + (if elapsed_live > 0.0 { elapsed_live } else { 0.0 });

    var si: i64 = 0;
    while si < st.steps.len {
        st.steps[si].notes.clear();
        if si < active_idx {
            st.steps[si].status = SteerStepStatus.Done;
            if st.steps[si].secs <= 0.0 {
                st.steps[si].secs = 1.8 + si * 0.6;
            }
        } else if si == active_idx && status_code != 2 {
            st.steps[si].status = SteerStepStatus.Active;
            st.steps[si].secs = active_step_secs;
            if (absorbed_mask & 1) != 0 {
                st.steps[si].notes.push(SteerStepNote {
                    id: "n1",
                    text: "Use Postgres 16 syntax – prod isn't on 17 yet",
                    text_zh: "请使用 Postgres 16 语法——生产环境尚未升级到 17",
                    mode: SteerPickedMode.NextStep,
                });
            }
            if (absorbed_mask & 2) != 0 {
                st.steps[si].notes.push(SteerStepNote {
                    id: "n2",
                    text: preset_prompt_en(0),
                    text_zh: preset_prompt_zh(0),
                    mode: SteerPickedMode.InterruptNow,
                });
            }
            if (absorbed_mask & 4) != 0 {
                st.steps[si].notes.push(SteerStepNote {
                    id: "n3",
                    text: preset_prompt_en(1),
                    text_zh: preset_prompt_zh(1),
                    mode: SteerPickedMode.NextStep,
                });
            }
        } else {
            st.steps[si].status = SteerStepStatus.Pending;
            st.steps[si].secs = 0.0;
        }
        si = si + 1;
    }

    // Build active queue from q_flags
    st.queue.clear();
    if (q_flags & 1) != 0 {
        st.queue.push(SteerQueuedNote {
            id: "q1",
            text: "Use Postgres 16 syntax – prod isn't on 17 yet",
            text_zh: "请使用 Postgres 16 语法——生产环境尚未升级到 17",
        });
    }
    if (q_flags & 2) != 0 {
        st.queue.push(SteerQueuedNote {
            id: "q2",
            text: preset_prompt_en(0),
            text_zh: preset_prompt_zh(0),
        });
    }
    if (q_flags & 4) != 0 {
        st.queue.push(SteerQueuedNote {
            id: "q3",
            text: preset_prompt_en(1),
            text_zh: preset_prompt_zh(1),
        });
    }

    let step_num = if active_idx >= st.steps.len { st.steps.len } else { active_idx + 1 };
    let pulse = 0.5 + 0.5 * sin(now * 3.4);
    let spin_angle = now * 4.4;

    // Header status colors
    let status_dot_c = match st.status {
        Running => p.blue,
        Paused => p.amber,
        Done => p.green,
    };
    let status_lbl: const u8[:] = match st.status {
        Running => kui::tr(ui, "Running", "运行中"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Done => kui::tr(ui, "Done", "已完成"),
    };
    let ctrl_icon = match st.status {
        Running => kui::ProIcon.Pause,
        Paused => kui::ProIcon.Play,
        Done => kui::ProIcon.Refresh,
    };

    var step_meta: u8[..64] = [];
    if is_zh {
        step_meta.append(str(st.agent, " · 第 ", step_num, " / ", st.steps.len, " 步"));
    } else {
        step_meta.append(str(st.agent, " · Step ", step_num, " of ", st.steps.len));
    }
    let clock_buf = format_mm_ss(total_run_secs);

    // Header
    let header = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(13.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .size(28.0)
                        .rounded(8.0)
                        .bg(p.blue.with_alpha(0.12))
                        .border_1()
                        .border_color(p.blue.with_alpha(0.24))
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, SPARK_FOUR_SVG, 14.0, 14.0, p.blue))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, st.title, st.title_zh)).text_size(13.5).font_semibold().text_color(p.strong))
                        .child(kui_ui::text_el(ui, step_meta).text_size(11.5).text_color(p.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(3.5)
                        .rounded(999.0)
                        .bg(status_dot_c.with_alpha(0.11))
                        .flex_row()
                        .items_center()
                        .gap(5.5)
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .size(6.5)
                                .rounded(999.0)
                                .bg(status_dot_c.with_alpha(if status_code == 0 { 0.55 + 0.45 * pulse } else { 0.95 }))
                        )
                        .child(kui_ui::text_el(ui, status_lbl).text_size(11.0).font_medium().text_color(status_dot_c).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, clock_buf).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_status_btn)
                        .flex_none()
                        .size(28.0)
                        .rounded(7.0)
                        .bg(if ui.is_hovered(eid_status_btn) { p.hover } else { p.chip })
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, ctrl_icon, 12.0, p.ink))
                )
        );

    // Steps rail
    var steps_col = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).flex_col().gap(0.0);
    var idx: i64 = 0;
    while idx < st.steps.len {
        let step .= st.steps[idx];
        let is_last = idx == st.steps.len - 1;
        let is_active = step.status == SteerStepStatus.Active;
        let is_done = step.status == SteerStepStatus.Done;

        // Left rail glyph + vertical connector line
        var glyph_wrap = kui_ui::div(ui)
            .flex_none()
            .w(18.0)
            .flex_col()
            .items_center();

        if is_done {
            glyph_wrap = glyph_wrap.child(
                kui_ui::div(ui)
                    .size(16.0)
                    .rounded(999.0)
                    .bg(p.green.with_alpha(0.15))
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.green))
            );
        } else if is_active {
            if status_code == 0 {
                glyph_wrap = glyph_wrap.child(draw_spinner_arc(ui, 16.0, p.blue, spin_angle));
            } else {
                glyph_wrap = glyph_wrap.child(
                    kui_ui::div(ui)
                        .size(16.0)
                        .rounded(999.0)
                        .bg(p.amber.with_alpha(0.16))
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Pause, 9.0, p.amber))
                );
            }
        } else {
            glyph_wrap = glyph_wrap.child(
                kui_ui::div(ui)
                    .size(16.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, PENDING_DASH_SVG, 14.0, 16.0, p.faint))
            );
        }

        if !is_last {
            let rail_h = if step.notes.len > 0 { 26.0 + step.notes.len * 24.0 } else { 14.0 };
            let rail_c = if is_done { p.green.with_alpha(0.32) } else { p.line };
            glyph_wrap = glyph_wrap.child(kui_ui::div(ui).w(1.5).h(rail_h).mt(2.0).mb(2.0).bg(rail_c));
        }

        // Right body of step
        let lbl_color = if is_active {
            kui::pro_mix_color(p.strong, p.blue, 0.22 * pulse)
        } else if is_done {
            p.ink
        } else {
            p.muted
        };

        var top_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, step.label, step.label_zh))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(lbl_color)
            );

        if is_done || is_active {
            let tbuf = format_step_secs(step.secs);
            top_row = top_row.child(
                kui_ui::text_el(ui, tbuf)
                    .text_size(11.0)
                    .text_color(if is_active { p.blue } else { p.faint })
                    .whitespace_nowrap()
            );
        }

        var body_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(4.0).pb(if is_last { 0.0 } else { 6.0 }).child(top_row);

        // Absorbed steering notes attached to this step
        var ni: i64 = 0;
        while ni < step.notes.len {
            let note .= step.notes[ni];
            let is_now_mode = note.mode == SteerPickedMode.InterruptNow;
            let tag_c = if is_now_mode { p.amber } else { p.blue };
            let tag_lbl: const u8[:] = if is_now_mode {
                kui::tr(ui, "Applied now", "已立即执行")
            } else {
                kui::tr(ui, "Picked up", "已采纳")
            };
            let note_row = kui_ui::div(ui)
                .w_full()
                .px_pad(8.0)
                .py_pad(4.5)
                .rounded(7.0)
                .bg(tag_c.with_alpha(0.09))
                .border_1()
                .border_color(tag_c.with_alpha(0.22))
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
                        .gap(6.0)
                        .child(kui_ui::svg_el(ui, CORNER_NOTE_SVG, 12.0, 14.0, tag_c))
                        .child(kui_ui::text_el(ui, kui::tr(ui, note.text, note.text_zh)).text_size(11.5).text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(6.0)
                        .py_pad(1.5)
                        .rounded(999.0)
                        .bg(tag_c.with_alpha(0.16))
                        .child(kui_ui::text_el(ui, tag_lbl).text_size(10.0).font_medium().text_color(tag_c).whitespace_nowrap())
                );
            body_col = body_col.child(note_row);
            ni = ni + 1;
        }

        steps_col = steps_col.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(10.0)
                .child(glyph_wrap)
                .child(body_col)
        );
        idx = idx + 1;
    }

    // Queued for the next step tray
    var queue_tray = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .border_t_1()
        .border_color(p.line)
        .bg(p.subtle.with_alpha(0.65))
        .flex_col()
        .gap(8.0);

    var q_cnt_buf: u8[..16] = [];
    q_cnt_buf.append(str(st.queue.len));

    let tray_hdr = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "QUEUED FOR THE NEXT STEP", "等待下一步采纳")).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(999.0)
                        .bg(if st.queue.len > 0 { p.blue.with_alpha(0.14) } else { p.chip })
                        .child(kui_ui::text_el(ui, q_cnt_buf).text_size(10.5).font_semibold().text_color(if st.queue.len > 0 { p.blue } else { p.muted }).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(eid_finish_step)
                .flex_none()
                .px_pad(9.0)
                .py_pad(4.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(eid_finish_step) { p.hover } else { p.card })
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.0, p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Finish step", "完成当前步")).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    queue_tray = queue_tray.child(tray_hdr);

    if st.queue.len > 0 {
        var qi: i64 = 0;
        while qi < st.queue.len {
            let qn .= st.queue[qi];
            let now_eid = if qi == 0 { eid_q_now_0 } else if qi == 1 { eid_q_now_1 } else { eid_q_now_2 };
            let rm_eid = if qi == 0 { eid_q_rm_0 } else if qi == 1 { eid_q_rm_1 } else { eid_q_rm_2 };
            let q_row = kui_ui::div(ui)
                .w_full()
                .px_pad(10.0)
                .py_pad(7.0)
                .rounded(8.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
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
                        .gap(7.0)
                        .child(kui_ui::svg_el(ui, CORNER_NOTE_SVG, 12.0, 14.0, p.blue))
                        .child(kui_ui::text_el(ui, kui::tr(ui, qn.text, qn.text_zh)).text_size(12.0).text_color(p.strong))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(now_eid)
                                .flex_none()
                                .px_pad(7.0)
                                .py_pad(3.0)
                                .rounded(6.0)
                                .bg(if ui.is_hovered(now_eid) { p.amber.with_alpha(0.20) } else { p.amber.with_alpha(0.11) })
                                .flex_row()
                                .items_center()
                                .gap(3.5)
                                .cursor_pointer()
                                .child(kui_ui::svg_el(ui, BOLT_MINI_SVG, 10.0, 12.0, p.amber))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Now", "立即")).text_size(11.0).font_medium().text_color(p.amber).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(rm_eid)
                                .flex_none()
                                .size(22.0)
                                .rounded(6.0)
                                .bg(if ui.is_hovered(rm_eid) { p.hover } else { kgpui::transparent_black() })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.5, p.muted))
                        )
                );
            queue_tray = queue_tray.child(q_row);
            qi = qi + 1;
        }
    }

    // Steering composer bar (draft preset + Chat/Act segmented pill + Policy selector + Interrupt/Queue actions)
    let draft_en = preset_prompt_en(st.preset_idx);
    let draft_zh = preset_prompt_zh(st.preset_idx);

    var composer = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_cycle_preset)
                .w_full()
                .px_pad(11.0)
                .py_pad(9.0)
                .rounded(9.0)
                .bg(p.subtle)
                .border_1()
                .border_color(if ui.is_hovered(eid_cycle_preset) { p.blue.with_alpha(0.45) } else { p.line })
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, draft_en, draft_zh)).text_size(12.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Switch prompt", "换一条指令")).text_size(10.5).text_color(p.faint).whitespace_nowrap())
        );

    // Policy dropdown popover if open
    if st.policy_open {
        let pol_menu = kui_ui::div(ui)
            .w_full()
            .p(5.0)
            .rounded(8.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_pol_0)
                    .flex_1()
                    .px_pad(8.0)
                    .py_pad(5.0)
                    .rounded(6.0)
                    .bg(if st.policy_idx == 0 { p.blue.with_alpha(0.13) } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Shield, 11.0, if st.policy_idx == 0 { p.blue } else { p.muted }))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Ask on risk", "风险询问")).text_size(11.0).font_medium().text_color(if st.policy_idx == 0 { p.blue } else { p.ink }).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_pol_1)
                    .flex_1()
                    .px_pad(8.0)
                    .py_pad(5.0)
                    .rounded(6.0)
                    .bg(if st.policy_idx == 1 { p.blue.with_alpha(0.13) } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, if st.policy_idx == 1 { p.blue } else { p.muted }))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Auto-edit", "自动编辑")).text_size(11.0).font_medium().text_color(if st.policy_idx == 1 { p.blue } else { p.ink }).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_pol_2)
                    .flex_1()
                    .px_pad(8.0)
                    .py_pad(5.0)
                    .rounded(6.0)
                    .bg(if st.policy_idx == 2 { p.blue.with_alpha(0.13) } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 11.0, if st.policy_idx == 2 { p.blue } else { p.muted }))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Full auto", "全自动")).text_size(11.0).font_medium().text_color(if st.policy_idx == 2 { p.blue } else { p.ink }).whitespace_nowrap())
            );
        composer = composer.child(pol_menu);
    }

    // Bottom toolbar: Chat/Act pill + Policy pill on left; Interrupt Now + Queue Next on right
    let toolbar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .p(2.0)
                        .rounded(7.0)
                        .bg(p.chip)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_mode_chat)
                                .px_pad(8.0)
                                .py_pad(3.0)
                                .rounded(5.0)
                                .bg(if !st.act_mode { p.card } else { kgpui::transparent_black() })
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Chat", "对话")).text_size(11.0).font_medium().text_color(if !st.act_mode { p.strong } else { p.muted }).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_mode_act)
                                .px_pad(8.0)
                                .py_pad(3.0)
                                .rounded(5.0)
                                .bg(if st.act_mode { p.card } else { kgpui::transparent_black() })
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Act", "执行")).text_size(11.0).font_medium().text_color(if st.act_mode { p.strong } else { p.muted }).whitespace_nowrap())
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_policy_btn)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(4.5)
                        .rounded(7.0)
                        .bg(if st.policy_open { p.hover } else { p.chip })
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, policy_icon(st.policy_idx), 11.0, p.ink))
                        .child(kui_ui::text_el(ui, policy_name(ui, st.policy_idx)).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.0, p.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_send_now)
                        .flex_none()
                        .px_pad(9.0)
                        .py_pad(5.0)
                        .rounded(7.0)
                        .bg(if ui.is_hovered(eid_send_now) { p.amber.with_alpha(0.20) } else { p.amber.with_alpha(0.11) })
                        .border_1()
                        .border_color(p.amber.with_alpha(0.28))
                        .flex_row()
                        .items_center()
                        .gap(4.5)
                        .cursor_pointer()
                        .child(kui_ui::svg_el(ui, BOLT_MINI_SVG, 10.5, 12.0, p.amber))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Interrupt now", "立即中断")).text_size(11.0).font_medium().text_color(p.amber).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_send_next)
                        .flex_none()
                        .px_pad(10.0)
                        .py_pad(5.0)
                        .rounded(7.0)
                        .bg(p.blue)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 11.0, kgpui::white()))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Queue next", "下一步采纳")).text_size(11.0).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                )
        );

    let kbd_hints = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui_ui::text_el(ui, str("↵ ", kui::tr(ui, "next step", "下一步采纳"))).text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str("⌘↵ ", kui::tr(ui, "interrupt now", "立即中断执行"))).text_size(10.5).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Steer the agent…", "输入引导指令干预智能体…")).text_size(10.5).text_color(p.faint).whitespace_nowrap()
        );

    composer = composer.child(toolbar).child(kbd_hints);

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(560.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(steps_col)
        .child(queue_tray)
        .child(composer);

    if st.toast_code != 0 {
        let toast_msg: const u8[:] = match st.toast_code {
            1 => kui::tr(ui, "Queued for the next step", "已加入下一步引导队列"),
            2 => kui::tr(ui, "Interrupted active step with new note", "已中断当前步骤并立即注入新指令"),
            3 => kui::tr(ui, "Advanced run to next step", "已推进至下一执行步骤"),
            _ => kui::tr(ui, "Replayed migration steering run", "已重置数据表迁移演示"),
        };
        let toast_c = if st.toast_code == 2 { p.amber } else { p.blue };
        card = card.child(kui_ui::div(ui).w_full().px_pad(14.0).pb(10.0).child(kui::pro_toast_banner(ui, toast_msg, toast_c)));
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = AgentSteering { .. };
    populate_default_steering(st);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, st))
}
