// RunningNow — Compact live workspace header pill & background-task popover with progress rings.
// Source-level 1:1 port of KUI registry/src/components/running_now.rs.

namespace kui_running_now;

import std;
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
import components.pro_chrome;

enum RunningTaskState {
    Running,
    NeedsYou,
    Paused,
    Done,
}

struct TaskDef {
    id: const u8[:],
    title: const u8[:],
    total: i64,
    default_done: i64,
    default_state: RunningTaskState,
}

struct State {
    id_str: const u8[:],
    open: bool = true,
    expanded_task: i64 = 0, // default 0 ("ingest")
    states_pack: i64 = 0,   // 2 bits * 5 tasks (0=Running, 1=NeedsYou, 2=Paused, 3=Done)
    dones_pack: i64 = 0,    // 3 bits * 5 tasks
    toast_code: i64 = 0,    // 0=none, 1=resolved_blocker, 2=opened_all
    toast_until: f64 = 0.0,
    last_tick: f64 = 0.0,
    live_tick: bool = true,
}

fn state_to_bits(s: RunningTaskState) -> i64 {
    match s {
        Running => 0,
        NeedsYou => 1,
        Paused => 2,
        Done => 3,
    }
}

fn bits_to_state(v: i64) -> RunningTaskState {
    if v == 0 { return RunningTaskState.Running; }
    if v == 1 { return RunningTaskState.NeedsYou; }
    if v == 2 { return RunningTaskState.Paused; }
    RunningTaskState.Done
}

fn default_states_pack() -> i64 {
    // 0:Running(0), 1:NeedsYou(1), 2:Running(0), 3:Paused(2), 4:Running(0)
    0 | (1 << 2) | (0 << 4) | (2 << 6) | (0 << 8)
}

fn default_dones_pack() -> i64 {
    // 0:2, 1:1, 2:2, 3:1, 4:1
    2 | (1 << 3) | (2 << 6) | (1 << 9) | (1 << 12)
}

fn get_task_state(pack: i64, idx: i64) -> RunningTaskState {
    bits_to_state((pack >> (idx * 2)) & 3)
}

fn set_task_state(pack: i64, idx: i64, st: RunningTaskState) -> i64 {
    let shift = idx * 2;
    (pack & ~(3 << shift)) | ((state_to_bits(st) & 3) << shift)
}

fn get_task_done(pack: i64, idx: i64) -> i64 {
    (pack >> (idx * 3)) & 7
}

fn set_task_done(pack: i64, idx: i64, val: i64) -> i64 {
    let shift = idx * 3;
    (pack & ~(7 << shift)) | ((val & 7) << shift)
}

fn task_def(idx: i64) -> TaskDef {
    if idx == 0 {
        return TaskDef { id: "ingest", title: "Ingest pipeline", total: 4, default_done: 2, default_state: RunningTaskState.Running };
    }
    if idx == 1 {
        return TaskDef { id: "refund", title: "Refund review", total: 3, default_done: 1, default_state: RunningTaskState.NeedsYou };
    }
    if idx == 2 {
        return TaskDef { id: "report", title: "Weekly report", total: 5, default_done: 2, default_state: RunningTaskState.Running };
    }
    if idx == 3 {
        return TaskDef { id: "deps", title: "Dependency upgrade", total: 4, default_done: 1, default_state: RunningTaskState.Paused };
    }
    TaskDef { id: "leads", title: "Lead enrichment", total: 6, default_done: 1, default_state: RunningTaskState.Running }
}

fn sub_step_label(task_idx: i64, step_idx: i64) -> const u8[:] {
    if task_idx == 0 {
        if step_idx == 0 { return "Parsed 184 source docs"; }
        if step_idx == 1 { return "Chunked into 1,420 passages"; }
        if step_idx == 2 { return "Embedding chunks"; }
        return "Write vector index";
    }
    if task_idx == 1 {
        if step_idx == 0 { return "Verified invoice #8912"; }
        if step_idx == 1 { return "Approve a $240 refund to Northwind"; }
        return "Issue Stripe credit";
    }
    if task_idx == 2 {
        if step_idx == 0 { return "Queried analytics warehouse"; }
        if step_idx == 1 { return "Normalized weekly cohorts"; }
        if step_idx == 2 { return "Building 4 charts"; }
        if step_idx == 3 { return "Draft executive summary"; }
        return "Publish to #metrics";
    }
    if task_idx == 3 {
        if step_idx == 0 { return "Updated lockfile"; }
        if step_idx == 1 { return "Running 212 tests"; }
        if step_idx == 2 { return "Verify wasm32 check"; }
        return "Open pull request";
    }
    if step_idx == 0 { return "Connected HubSpot list"; }
    if step_idx == 1 { return "Loading 420 leads"; }
    if step_idx == 2 { return "Enrich company domains"; }
    if step_idx == 3 { return "Score buying intent"; }
    if step_idx == 4 { return "Assign territory owners"; }
    "Notify account reps"
}

fn current_step_text(task_idx: i64, st: RunningTaskState, done: i64, total: i64) -> const u8[:] {
    if st == RunningTaskState.Done || done >= total {
        return "Completed";
    }
    sub_step_label(task_idx, done)
}

fn fmt_i64(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n <= 0 {
        out.push('0');
        return out;
    }
    var tmp: u8[..16] = [];
    var v = n;
    while v > 0 {
        tmp.push('0' + ((v % 10) as u8));
        v /= 10;
    }
    var k = tmp.len - 1;
    while k >= 0 {
        out.push(tmp[k]);
        k -= 1;
    }
    out
}

fn fmt_ratio(done: i64, total: i64) -> u8[..16] {
    var out: u8[..16] = [];
    let a = fmt_i64(done);
    for ch in a { out.push(ch); }
    out.push('/');
    let b = fmt_i64(total);
    for ch in b { out.push(ch); }
    out
}

fn fmt_count_word(n: i64, suffix: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let a = fmt_i64(n);
    for ch in a { out.push(ch); }
    for ch in suffix { out.push(ch); }
    out
}

fn id_with_idx(base: const u8[:], mid: const u8[:], idx: i64) -> u8[..96] {
    var out: u8[..96] = [];
    for ch in base { out.push(ch); }
    out.push('-');
    for ch in mid { out.push(ch); }
    out.push('-');
    let d = fmt_i64(idx);
    for ch in d { out.push(ch); }
    out
}

fn twinkle_ring_el(ui: kui_ui::Ui&, color: kgpui::Hsla, elapsed_s: f32, active: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx: f32 = 7.0;
    let cy: f32 = 7.0;
    let r: f32 = 5.0;
    pb.add_circle(cx, cy, r, 24);
    pb.stroke_into(dl, 1.8, color.opacity(0.24), true);
    let ang: f32 = if active { (elapsed_s / 1.15) * 6.283185 } else { -1.570796 };
    pb.reset();
    pb.add_arc(cx, cy, r, ang, ang + 2.35, 16);
    pb.stroke_into(dl, 1.85, color, true);
    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices)
}

fn new(id: const u8[:] = "running-now") -> State {
    State {
        id_str: id,
        open: true,
        expanded_task: 0,
        states_pack: default_states_pack(),
        dones_pack: default_dones_pack(),
        toast_code: 0,
        toast_until: 0.0,
        last_tick: 0.0,
        live_tick: true,
    }
}

fn render(m: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let elapsed_s: f32 = (now as f32) % 3600.0;

    let trig_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "trig", 0));
    let reset_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "reset", 0));
    let open_all_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "openall", 0));

    if ui.was_clicked(trig_eid) {
        m.open = !m.open;
    }
    if ui.was_clicked(reset_eid) {
        m.states_pack = default_states_pack();
        m.dones_pack = default_dones_pack();
        m.expanded_task = 0;
        m.last_tick = now;
        m.toast_code = 0;
    }
    if ui.was_clicked(open_all_eid) {
        m.toast_code = 2;
        m.toast_until = now + 2.6;
    }

    // Check task row and action button clicks
    for i in 0..5 {
        let row_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "row", i));
        let act_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "act", i));
        let st = get_task_state(m.states_pack, i);
        let td = task_def(i);
        let dn = get_task_done(m.dones_pack, i);

        if ui.was_clicked(act_eid) {
            if st == RunningTaskState.Running {
                m.states_pack = set_task_state(m.states_pack, i, RunningTaskState.Paused);
            } else if st == RunningTaskState.Paused {
                m.states_pack = set_task_state(m.states_pack, i, RunningTaskState.Running);
            } else if st == RunningTaskState.NeedsYou {
                m.states_pack = set_task_state(m.states_pack, i, RunningTaskState.Running);
                let next_d = if dn + 1 < td.total { dn + 1 } else { td.total };
                m.dones_pack = set_task_done(m.dones_pack, i, next_d);
                m.expanded_task = i;
                m.toast_code = 1;
                m.toast_until = now + 2.6;
            }
        } else if ui.was_clicked(row_eid) {
            if st == RunningTaskState.NeedsYou {
                m.states_pack = set_task_state(m.states_pack, i, RunningTaskState.Running);
                let next_d = if dn + 1 < td.total { dn + 1 } else { td.total };
                m.dones_pack = set_task_done(m.dones_pack, i, next_d);
                m.expanded_task = i;
                m.toast_code = 1;
                m.toast_until = now + 2.6;
            } else if m.expanded_task == i {
                m.expanded_task = -1;
            } else {
                m.expanded_task = i;
            }
        }
    }

    // Gentle live background step tick every 4.2s
    if m.last_tick <= 0.0 {
        m.last_tick = now;
    }
    if m.live_tick && !rm && now - m.last_tick >= 4.2 {
        m.last_tick = now;
        var running_list: i64[..8] = [];
        for i in 0..5 {
            if get_task_state(m.states_pack, i) == RunningTaskState.Running {
                running_list.push(i);
            }
        }
        if running_list.len > 0 {
            let slot = ((now as i64) / 4) % running_list.len;
            let tidx = running_list[slot];
            let td = task_def(tidx);
            let dn = get_task_done(m.dones_pack, tidx);
            if dn + 1 < td.total {
                m.dones_pack = set_task_done(m.dones_pack, tidx, dn + 1);
            } else {
                m.dones_pack = set_task_done(m.dones_pack, tidx, td.total);
                m.states_pack = set_task_state(m.states_pack, tidx, RunningTaskState.Done);
            }
        }
    }

    var running_cnt: i64 = 0;
    var needs_cnt: i64 = 0;
    var paused_cnt: i64 = 0;
    var any_done = false;
    for i in 0..5 {
        let st = get_task_state(m.states_pack, i);
        if st == RunningTaskState.Running { running_cnt += 1; }
        if st == RunningTaskState.NeedsYou { needs_cnt += 1; }
        if st == RunningTaskState.Paused { paused_cnt += 1; }
        if st == RunningTaskState.Done { any_done = true; }
    }

    if !rm && (running_cnt > 0 || needs_cnt > 0 || (m.toast_code > 0 && now < m.toast_until)) {
        ui.request_animation_frame();
    }

    // Trigger pill in header chrome
    let dot_pulse: f32 = if rm { 1.0 } else { 0.55 + 0.45 * (0.5 + 0.5 * sin(elapsed_s * 3.4)) };
    var pill = kui_ui::div(ui)
        .id_u64(trig_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Running now status", "正在运行的后台任务"))
        .tab_index(0)
        .h(30.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(7.0)
        .bg(if m.open { p.chip_hover } else { p.card })
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(p.line_strong)
        .when(!p.dark) { it.shadow_sm() }
        .flex_row()
        .items_center()
        .gap(7.0)
        .cursor_pointer()
        .focus_ring(p.focus);

    if running_cnt == 0 && needs_cnt == 0 {
        if paused_cnt > 0 {
            let p_txt = fmt_count_word(paused_cnt, kui::tr(ui, " paused", " 已暂停"));
            pill = pill
                .child(kui::pro_icon(ui, kui::ProIcon.Pause, 12.0, p.muted))
                .child(kui_ui::text_el(ui, p_txt).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap());
        } else {
            pill = pill
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "All done", "全部完成")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }
    } else {
        if running_cnt > 0 {
            let r_txt = fmt_count_word(running_cnt, kui::tr(ui, " running", " 运行中"));
            pill = pill
                .child(twinkle_ring_el(ui, p.teal, elapsed_s, !rm))
                .child(kui_ui::text_el(ui, r_txt).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }
        if running_cnt > 0 && needs_cnt > 0 {
            pill = pill.child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint));
        }
        if needs_cnt > 0 {
            let n_txt = fmt_count_word(needs_cnt, kui::tr(ui, " needs you", " 待你处理"));
            pill = pill
                .child(kui_ui::div(ui).size(6.5).flex_none().rounded_full().bg(p.amber.opacity(dot_pulse)))
                .child(kui_ui::text_el(ui, n_txt).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }
    }
    pill = pill.child(kui::pro_icon(ui, if m.open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

    // Top demo header chrome ("Kense / Agents")
    let header_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .px_pad(14.0)
        .rounded(10.0)
        .bg(if p.dark { kui_ui::rgb(0x18181b) } else { p.subtle })
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_w_0()
                .child(
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(5.0)
                        .bg(p.strong)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::text_el(ui, "K").text_size(10.5).font_bold().text_color(p.card))
                )
                .child(kui_ui::text_el(ui, "Kense").text_size(13.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agents", "智能体")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(pill);

    // Popover task rows
    var stage = kui_ui::div(ui)
        .w_full()
        .max_w(720.0)
        .flex_col()
        .gap(8.0)
        .child(header_bar);

    if m.open {
        var pop_hdr = kui_ui::div(ui)
            .h(28.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "BACKGROUND TASKS", "后台智能体任务")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "5").text_size(10.5).font_medium().text_color(p.faint))
            );
        if any_done || m.states_pack != default_states_pack() || m.dones_pack != default_dones_pack() {
            pop_hdr = pop_hdr.child(
                kui_ui::div(ui)
                    .id_u64(reset_eid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .h(22.0)
                    .px_pad(7.0)
                    .rounded(5.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
            );
        }

        var rows_col = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        for i in 0..5 {
            let td = task_def(i);
            let st = get_task_state(m.states_pack, i);
            let dn = get_task_done(m.dones_pack, i);
            let row_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "row", i));
            let act_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "act", i));
            let ring_eid = kui_ui::eid_hash(id_with_idx(m.id_str, "ring", i));

            let dn_f: f32 = dn;
            let tot_f: f32 = td.total;
            let target_pct: f32 = if st == RunningTaskState.Done { 1.0 } else { kui_ui::clamp01(dn_f / tot_f) };
            var pct: f32 = target_pct;
            var ring_anim = false;
            {
                let rst .= ui.state_of(ring_eid);
                if !rst.initialized {
                    rst.initialized = true;
                    rst.primary_slide.reset(target_pct);
                } else {
                    rst.primary_slide.duration(target_pct, 0.36, rm);
                }
                let rv, ra = rst.primary_slide.value(rm);
                pct = kui_ui::clamp01(rv);
                ring_anim = ra;
            }
            if ring_anim { ui.request_animation_frame(); }

            let ring_c = match st {
                Done => p.blue,
                NeedsYou => p.amber,
                Paused => p.muted,
                Running => if pct < 0.35 { p.orange } else { p.teal },
            };

            let step_txt = current_step_text(i, st, dn, td.total);
            let is_exp = m.expanded_task == i;
            let ratio_buf = fmt_ratio(if st == RunningTaskState.Done { td.total } else { dn }, td.total);

            let row_btn = kui_ui::div(ui)
                .id_u64(row_eid)
                .role(kgpui::Role.Button)
                .aria_label(td.title)
                .tab_index(0)
                .flex_1()
                .min_w_0()
                .py_pad(8.0)
                .pl(8.0)
                .pr(4.0)
                .rounded(6.0)
                .bg(if is_exp { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_progress_ring(ui, pct, 18.0, ring_c))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, td.title)
                                .text_size(13.0)
                                .font_medium()
                                .text_color(if st == RunningTaskState.Done { p.text } else { p.ink })
                        )
                        .child(
                            kui_ui::text_el(ui, step_txt)
                                .text_size(11.5)
                                .text_color(p.muted)
                        )
                );

            var right_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
            if st == RunningTaskState.Running {
                right_el = right_el
                    .child(kui_ui::text_el(ui, ratio_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(act_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Pause task", "暂停任务"))
                            .tab_index(0)
                            .size(26.0)
                            .rounded(6.0)
                            .hover_bg(p.chip_hover)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Pause, 13.0, p.muted))
                    );
            } else if st == RunningTaskState.Paused {
                right_el = right_el
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(act_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Resume task", "继续任务"))
                            .tab_index(0)
                            .size(26.0)
                            .rounded(6.0)
                            .hover_bg(p.chip_hover)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Play, 13.0, p.ink))
                    );
            } else if st == RunningTaskState.NeedsYou {
                right_el = right_el
                    .child(kui::pro_badge(ui, kui::tr(ui, "Needs you", "待确认"), kui::ProTone.Amber, false))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(act_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Open", "打开"))
                            .tab_index(0)
                            .h(24.0)
                            .px_pad(8.0)
                            .rounded(6.0)
                            .bg(p.card)
                            .hover_bg(p.chip_hover)
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Open", "打开")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    );
            } else {
                right_el = right_el
                    .child(kui_ui::text_el(ui, ratio_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .size(26.0)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.blue))
                    );
            }

            var item_wrap = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pr(4.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(row_btn)
                        .child(right_el)
                );

            if is_exp {
                var sub_col = kui_ui::div(ui)
                    .w_full()
                    .pl(34.0)
                    .pr(10.0)
                    .pt(2.0)
                    .pb(8.0)
                    .flex_col()
                    .gap(4.0);
                for si in 0..td.total {
                    let s_done = st == RunningTaskState.Done || si < dn;
                    let s_cur = !s_done && si == dn;
                    let lead = if s_done {
                        kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.teal)
                    } else {
                        let dc = if s_cur {
                            if st == RunningTaskState.NeedsYou { p.amber } else { p.blue }
                        } else {
                            p.faint
                        };
                        kui_ui::div(ui)
                            .size(12.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::div(ui).size(5.0).rounded_full().bg(dc))
                    };
                    let txt_c = if s_cur { p.ink } else if s_done { p.muted } else { p.faint };
                    sub_col = sub_col.child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(lead)
                            .child(kui_ui::text_el(ui, sub_step_label(i, si)).text_size(11.5).text_color(txt_c))
                    );
                }
                item_wrap = item_wrap.child(sub_col);
            }

            rows_col = rows_col.child(item_wrap);
        }

        let open_all_btn = kui_ui::div(ui)
            .id_u64(open_all_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Open Tasks", "打开全部任务"))
            .tab_index(0)
            .w_full()
            .h(32.0)
            .px_pad(9.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 14.0, p.muted))
            .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, "Open Tasks", "打开全部任务")).text_size(12.5).font_medium().text_color(p.ink)))
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted));

        let popover = kui_ui::div(ui)
            .w(348.0)
            .p(5.0)
            .rounded(10.0)
            .bg(if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.card })
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .child(pop_hdr)
            .child(rows_col)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(4.0)
                    .pt(4.0)
                    .border_t_1()
                    .border_color(p.line)
                    .child(open_all_btn)
            );

        stage = stage.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_end()
                .child(popover)
        );
    }

    if m.toast_code > 0 && now < m.toast_until {
        let msg: const u8[:] = if m.toast_code == 1 {
            kui::tr(ui, "Opened blocker & resumed task", "已打开待办项并恢复任务执行")
        } else {
            kui::tr(ui, "Opened Tasks workspace", "已跳转至全部任务视图")
        };
        stage = stage.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_end()
                .child(kui::pro_toast_banner(ui, msg, p.blue))
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(stage)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let eid = kui_ui::eid_hash("running-now-demo-root");
    var st = new("running-now-demo");
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.bool_val = true;
            // pack into 64-bit int_val:
            // bits 0..3: (expanded_task + 2) [0..15]
            // bits 4..15: states_pack [10 bits]
            // bits 16..31: dones_pack [15 bits]
            // bits 32..35: toast_code [4 bits]
            s.int_val = 2 | (default_states_pack() << 4) | (default_dones_pack() << 16);
            s.clock.start_secs = kui_ui::now_secs();
            s.clock2.start_secs = 0.0;
        }
        st.open = s.bool_val;
        st.expanded_task = (s.int_val & 15) - 2;
        st.states_pack = (s.int_val >> 4) & 4095;
        st.dones_pack = (s.int_val >> 16) & 65535;
        st.toast_code = (s.int_val >> 32) & 15;
        st.last_tick = s.clock.start_secs;
        st.toast_until = s.clock2.start_secs;
    }
    let el = render(st, ui);
    {
        let s .= ui.state_of(eid);
        s.bool_val = st.open;
        s.int_val = ((st.expanded_task + 2) & 15)
            | ((st.states_pack & 4095) << 4)
            | ((st.dones_pack & 65535) << 16)
            | ((st.toast_code & 15) << 32);
        s.clock.start_secs = st.last_tick;
        s.clock2.start_secs = st.toast_until;
    }
    el
}
