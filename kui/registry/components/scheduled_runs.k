// ScheduledRuns — Weekly session-quota autonomous task packer across Tue–Thu 5-hour sessions
// with gap filling, multi-session task splitting (>100%), Auto/Manual mode switch, agent crew filter,
// diagonal hatch on blocked slots (PathBuilder), manual slot placement, and task inspector.
// Source-level 1:1 port of KUI registry/src/components/scheduled_runs.rs.

namespace kui_scheduled_runs;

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

enum ScheduleMode {
    Auto,
    Manual,
}

struct TaskSpec {
    title_en: const u8[:],
    title_zh: const u8[:],
    detail_en: const u8[:],
    detail_zh: const u8[:],
    agent: const u8[:],
    icon: const u8[:],
    usage: i64,
    booked_slot: i64, // -1 = unbooked, 0..8 = day*3 + session
}

struct PlacedPart {
    task_idx: i64,
    slot: i64, // 0..8
    usage: i64,
    part: i64,
    parts: i64,
    manual: bool,
}

struct WeekPlan {
    parts: PlacedPart[..32],
    unscheduled: i64[..16],
    no_room: i64[..16],
}

struct State {
    id_str: const u8[:],
    mode_auto: bool = true,
    agent_filter: i64 = -1, // -1=all, 0=Gemini CLI, 1=Codex, 2=Claude Code
    extra_tasks: i64 = 0,   // 0..3 dynamically added tasks
    held_task: i64 = -1,    // -1=none, 0..11 task currently picked for manual placement
    inspected_task: i64 = -1,
    booked_override_lo: i64 = 0, // 4 bits per task (0=default, 1..9=slot+1, 15=cleared) for tasks 0..5
    booked_override_hi: i64 = 0, // 4 bits per task for tasks 6..11
    pack_started: f64 = 0.0,
    toast_code: i64 = 0, // 0=none, 1=auto, 2=manual, 3=rebalanced, 4=added, 5=placed
    toast_until: f64 = 0.0,
}

fn task_spec(idx: i64) -> TaskSpec {
    if idx == 0 {
        return TaskSpec {
            title_en: "Weekly metrics report", title_zh: "周度核心指标周报",
            detail_en: "Compiled retention & MRR cohorts", detail_zh: "汇总留存率与经常性收入队列",
            agent: "Gemini CLI", icon: "gemini", usage: 55, booked_slot: 0,
        };
    }
    if idx == 1 {
        return TaskSpec {
            title_en: "Release blocker sweep", title_zh: "发版阻塞缺陷清扫",
            detail_en: "Verify 8 P0 regressions before freeze", detail_zh: "代码冻结前核验 8 项 P0 回归",
            agent: "Codex", icon: "openai", usage: 40, booked_slot: 1,
        };
    }
    if idx == 2 {
        return TaskSpec {
            title_en: "Migrate auth to OAuth 2.1", title_zh: "鉴权升级至 OAuth 2.1",
            detail_en: "Move every login to PKCE & preserve refresh tokens", detail_zh: "全量迁移至 PKCE 并兼容存量刷新令牌",
            agent: "Claude Code", icon: "claude", usage: 140, booked_slot: -1,
        };
    }
    if idx == 3 {
        return TaskSpec {
            title_en: "Draft release notes", title_zh: "生成版本发布说明",
            detail_en: "Group merged PRs since Nov 1 for customers", detail_zh: "按功能模块归纳合并 PR 说明",
            agent: "Gemini CLI", icon: "gemini", usage: 20, booked_slot: -1,
        };
    }
    if idx == 4 {
        return TaskSpec {
            title_en: "Public API reference", title_zh: "补全公开 API 参考手册",
            detail_en: "Every endpoint with curl and Rust SDK examples", detail_zh: "为每个端点生成 curl 与 SDK 调用示例",
            agent: "Codex", icon: "openai", usage: 55, booked_slot: -1,
        };
    }
    if idx == 5 {
        return TaskSpec {
            title_en: "Fix flaky checkout tests", title_zh: "修复结账偶发失败测试",
            detail_en: "Isolate webhook race in 12 integration specs", detail_zh: "隔离 12 组集成用例中的回调竞态",
            agent: "Claude Code", icon: "claude", usage: 40, booked_slot: -1,
        };
    }
    if idx == 6 {
        return TaskSpec {
            title_en: "Extract billing webhooks", title_zh: "拆出计费 Webhook 服务",
            detail_en: "Move invoices, usage meters & retries out of monolith", detail_zh: "将账单、用量计量与重试从单体应用解耦",
            agent: "Claude Code", icon: "claude", usage: 155, booked_slot: -1,
        };
    }
    if idx == 7 {
        return TaskSpec {
            title_en: "Cluster support themes", title_zh: "聚类客服工单主题",
            detail_en: "Group 480 tickets with representative quotes", detail_zh: "对 480 张工单提炼高频反馈原声",
            agent: "Gemini CLI", icon: "gemini", usage: 45, booked_slot: -1,
        };
    }
    if idx == 8 {
        return TaskSpec {
            title_en: "Dependency security audit", title_zh: "依赖项安全合规审计",
            detail_en: "Patch advisory crates & verify lockfile MSRV", detail_zh: "升级安全公告依赖并校验锁文件兼容性",
            agent: "Codex", icon: "openai", usage: 65, booked_slot: -1,
        };
    }
    if idx == 9 {
        return TaskSpec {
            title_en: "Compress icon sprite sheet", title_zh: "压缩图标雪碧图",
            detail_en: "Strip unused paths and inline SVG symbols", detail_zh: "裁剪冗余路径并内联 SVG 符号",
            agent: "Claude Code", icon: "claude", usage: 35, booked_slot: -1,
        };
    }
    if idx == 10 {
        return TaskSpec {
            title_en: "Audit webhook idempotency", title_zh: "审计回调幂等键",
            detail_en: "Replay Stripe delivery logs against staging", detail_zh: "使用预发环境重放 Stripe 回调日志",
            agent: "Codex", icon: "openai", usage: 45, booked_slot: -1,
        };
    }
    TaskSpec {
        title_en: "Shard analytics events table", title_zh: "拆分分析事件大表分区",
        detail_en: "Online monthly partitioning + backfill migration", detail_zh: "在线按月分区改造与历史数据回填",
        agent: "Gemini CLI", icon: "gemini", usage: 125, booked_slot: -1,
    }
}

fn task_agent_idx(agent: const u8[:]) -> i64 {
    if agent == "Gemini CLI" { return 0; }
    if agent == "Codex" { return 1; }
    2
}

fn get_booked_override(lo: i64, hi: i64, idx: i64) -> i64 {
    let raw = if idx < 6 { (lo >> (idx * 4)) & 15 } else { (hi >> ((idx - 6) * 4)) & 15 };
    if raw == 0 {
        return task_spec(idx).booked_slot;
    }
    if raw == 15 {
        return -1;
    }
    raw - 1
}

fn set_booked_override(lo: i64&, hi: i64&, idx: i64, slot: i64) {
    let code = if slot < 0 { 15 } else { slot + 1 };
    if idx < 6 {
        let sh = idx * 4;
        lo = (lo & ~(15 << sh)) | ((code & 15) << sh);
    } else {
        let sh = (idx - 6) * 4;
        hi = (hi & ~(15 << sh)) | ((code & 15) << sh);
    }
}

fn allocate_across_slots(
    needed: i64,
    cap: i64,
    min_piece: i64,
    single_only: bool,
    cand_slots: const i64[:],
    used_arr: const i64[:],
    cards_arr: const i64[:],
    out_slots: i64[..12]&,
    out_amts: i64[..12]&,
) -> bool {
    out_slots.resize(0);
    out_amts.resize(0);
    if single_only {
        for ci in 0..cand_slots.len {
            let sl = cand_slots[ci];
            if cards_arr[sl] < 2 && cap - used_arr[sl] >= needed {
                out_slots.push(sl);
                out_amts.push(needed);
                return true;
            }
        }
        return false;
    }
    var rem = needed;
    for ci in 0..cand_slots.len {
        if rem <= 0 { break; }
        let sl = cand_slots[ci];
        let avail = cap - used_arr[sl];
        if cards_arr[sl] >= 2 || avail < min_piece {
            continue;
        }
        var take = if rem < avail { rem } else { avail };
        if rem > take && rem - take < min_piece {
            let adjusted = rem - min_piece;
            if adjusted < min_piece {
                continue;
            }
            take = adjusted;
        }
        out_slots.push(sl);
        out_amts.push(take);
        rem -= take;
    }
    rem == 0
}

fn compute_week_plan(task_count: i64, mode_auto: bool, lo: i64, hi: i64) -> WeekPlan {
    let cap: i64 = 100;
    let min_p: i64 = 15;
    let now_slot: i64 = 1; // Tue 12:00

    var used: i64[9] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
    var cards: i64[9] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
    var parts: PlacedPart[..32] = [];
    var unscheduled: i64[..16] = [];
    var no_room: i64[..16] = [];
    var alloc_s: i64[..12] = [];
    var alloc_a: i64[..12] = [];

    // 1. Pre-booked / hand-placed tasks first
    for ti in 0..task_count {
        let start_sl = get_booked_override(lo, hi, ti);
        if start_sl < 0 || start_sl >= 9 { continue; }
        let ts = task_spec(ti);
        if start_sl < now_slot {
            var take = ts.usage;
            if take > cap - used[start_sl] { take = cap - used[start_sl]; }
            if take < 1 { take = 1; }
            used[start_sl] += take;
            cards[start_sl] += 1;
            parts.push(PlacedPart { task_idx: ti, slot: start_sl, usage: take, part: 1, parts: 1, manual: true });
            continue;
        }
        var cands: i64[..9] = [];
        for s in start_sl..9 { cands.push(s); }
        for s in now_slot..start_sl { cands.push(s); }
        if allocate_across_slots(ts.usage, cap, min_p, false, cands, used, cards, alloc_s, alloc_a) {
            let total_p = alloc_s.len;
            for ai in 0..total_p {
                let sl = alloc_s[ai];
                let amt = alloc_a[ai];
                used[sl] += amt;
                cards[sl] += 1;
                parts.push(PlacedPart { task_idx: ti, slot: sl, usage: amt, part: ai + 1, parts: total_p, manual: true });
            }
        } else {
            unscheduled.push(ti);
        }
    }

    // 2. Unbooked backlog tasks
    var future_cands: i64[..9] = [];
    for s in now_slot..9 { future_cands.push(s); }

    for ti in 0..task_count {
        let start_sl = get_booked_override(lo, hi, ti);
        if start_sl >= 0 { continue; }
        if !mode_auto {
            unscheduled.push(ti);
            continue;
        }
        let ts = task_spec(ti);
        let single_only = ts.usage <= cap;
        if allocate_across_slots(ts.usage, cap, min_p, single_only, future_cands, used, cards, alloc_s, alloc_a) {
            let total_p = alloc_s.len;
            for ai in 0..total_p {
                let sl = alloc_s[ai];
                let amt = alloc_a[ai];
                used[sl] += amt;
                cards[sl] += 1;
                parts.push(PlacedPart { task_idx: ti, slot: sl, usage: amt, part: ai + 1, parts: total_p, manual: false });
            }
        } else {
            unscheduled.push(ti);
            no_room.push(ti);
        }
    }

    WeekPlan { parts: parts, unscheduled: unscheduled, no_room: no_room }
}

fn fmt_int(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n <= 0 { out.push('0'); return out; }
    var tmp: u8[..16] = [];
    var v = n;
    while v > 0 {
        tmp.push('0' + ((v % 10) as u8));
        v /= 10;
    }
    var k = tmp.len - 1;
    while k >= 0 { out.push(tmp[k]); k -= 1; }
    out
}

fn fmt_pct(n: i64) -> u8[..16] {
    var out = fmt_int(n);
    out.push('%');
    out
}

fn fmt_part_tag(p: i64, tot: i64) -> u8[..16] {
    var out: u8[..16] = [];
    let a = fmt_int(p);
    for ch in a { out.push(ch); }
    out.push('/');
    let b = fmt_int(tot);
    for ch in b { out.push(ch); }
    out
}

fn fmt_tasks_cnt(n: i64, suffix: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let a = fmt_int(n);
    for ch in a { out.push(ch); }
    for ch in suffix { out.push(ch); }
    out
}

fn make_eid(base: const u8[:], tag: const u8[:], a: i64, b: i64) -> u64 {
    var buf: u8[..96] = [];
    for ch in base { buf.push(ch); }
    buf.push('-');
    for ch in tag { buf.push(ch); }
    buf.push('-');
    let sa = fmt_int(a);
    for ch in sa { buf.push(ch); }
    buf.push('-');
    let sb = fmt_int(b);
    for ch in sb { buf.push(ch); }
    kui_ui::eid_hash(buf)
}

fn day_label(ui: kui_ui::Ui&, d: i64) -> const u8[:] {
    if d == 0 { return kui::tr(ui, "Tue", "周二"); }
    if d == 1 { return kui::tr(ui, "Wed", "周三"); }
    kui::tr(ui, "Thu", "周四")
}

fn day_date(d: i64) -> const u8[:] {
    if d == 0 { return "27"; }
    if d == 1 { return "28"; }
    "29"
}

fn session_time(s: i64) -> const u8[:] {
    if s == 0 { return "07:00"; }
    if s == 1 { return "12:00"; }
    "17:00"
}

fn hatch_canvas(ui: kui_ui::Ui&, w_px: f32, h_px: f32, line_c: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let step: f32 = 10.0;
    var x: f32 = -h_px;
    while x < w_px + h_px {
        pb.reset();
        pb.move_to(kui_ui::point(x, h_px));
        pb.line_to(kui_ui::point(x + h_px, 0.0));
        pb.stroke_into(dl, 1.0, line_c, false);
        x += step;
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn new(id: const u8[:] = "scheduled-runs") -> State {
    State {
        id_str: id,
        mode_auto: true,
        agent_filter: -1,
        extra_tasks: 0,
        held_task: -1,
        inspected_task: -1,
        booked_override_lo: 0,
        booked_override_hi: 0,
        pack_started: 0.0,
        toast_code: 0,
        toast_until: 0.0,
    }
}

fn render(m: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    if m.pack_started <= 0.0 {
        m.pack_started = now;
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.card };
    let lane_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) };
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.024) };

    let task_count = 9 + m.extra_tasks;

    // Handle header control clicks
    let mode_auto_eid = make_eid(m.id_str, "mode", 0, 0);
    let mode_manual_eid = make_eid(m.id_str, "mode", 1, 0);
    let add_eid = make_eid(m.id_str, "add", 0, 0);
    let rebal_eid = make_eid(m.id_str, "rebal", 0, 0);
    let close_insp_eid = make_eid(m.id_str, "closeinsp", 0, 0);

    if ui.was_clicked(mode_auto_eid) && !m.mode_auto {
        m.mode_auto = true;
        m.held_task = -1;
        m.pack_started = now;
        m.toast_code = 1;
        m.toast_until = now + 2.4;
    }
    if ui.was_clicked(mode_manual_eid) && m.mode_auto {
        m.mode_auto = false;
        m.held_task = -1;
        m.pack_started = now;
        m.toast_code = 2;
        m.toast_until = now + 2.4;
    }
    if ui.was_clicked(add_eid) {
        if m.extra_tasks < 3 {
            m.extra_tasks += 1;
            m.pack_started = now;
            m.toast_code = 4;
            m.toast_until = now + 2.4;
        } else {
            m.extra_tasks = 0;
            m.booked_override_lo = 0;
            m.booked_override_hi = 0;
            m.pack_started = now;
            m.toast_code = 3;
            m.toast_until = now + 2.4;
        }
    }
    if ui.was_clicked(rebal_eid) {
        m.booked_override_lo = 0;
        m.booked_override_hi = 0;
        m.held_task = -1;
        m.mode_auto = true;
        m.pack_started = now;
        m.toast_code = 3;
        m.toast_until = now + 2.4;
    }
    if ui.was_clicked(close_insp_eid) {
        m.inspected_task = -1;
        m.held_task = -1;
    }

    // Crew filter clicks
    for ci in 0..3 {
        let ceid = make_eid(m.id_str, "crew", ci, 0);
        if ui.was_clicked(ceid) {
            if m.agent_filter == ci { m.agent_filter = -1; } else { m.agent_filter = ci; }
        }
    }

    // Check task card clicks (stack + grid) and cell placement clicks
    let pre_plan = compute_week_plan(task_count, m.mode_auto, m.booked_override_lo, m.booked_override_hi);
    var clicked_card = false;
    for ui_idx in 0..pre_plan.unscheduled.len {
        let ti = pre_plan.unscheduled[ui_idx];
        let seid = make_eid(m.id_str, "stack", ti, 0);
        if ui.was_clicked(seid) {
            clicked_card = true;
            if m.held_task == ti { m.held_task = -1; } else { m.held_task = ti; }
            m.inspected_task = ti;
        }
    }
    for pi in 0..pre_plan.parts.len {
        let pt = pre_plan.parts[pi];
        let peid = make_eid(m.id_str, "part", pt.task_idx, pt.part);
        if ui.was_clicked(peid) {
            clicked_card = true;
            if m.inspected_task == pt.task_idx { m.inspected_task = -1; } else { m.inspected_task = pt.task_idx; }
            if pt.slot >= 1 {
                if m.held_task == pt.task_idx { m.held_task = -1; } else { m.held_task = pt.task_idx; }
            }
        }
    }
    if !clicked_card && m.held_task >= 0 {
        for sl in 1..9 {
            let cell_eid = make_eid(m.id_str, "cell", sl, 0);
            if ui.was_clicked(cell_eid) {
                set_booked_override(m.booked_override_lo, m.booked_override_hi, m.held_task, sl);
                m.held_task = -1;
                m.pack_started = now;
                m.toast_code = 5;
                m.toast_until = now + 2.4;
                break;
            }
        }
    }

    let final_count = 9 + m.extra_tasks;
    let plan = compute_week_plan(final_count, m.mode_auto, m.booked_override_lo, m.booked_override_hi);

    let pack_age: f32 = ((now - m.pack_started) as f32);
    if !rm && (pack_age < 0.90 || (m.toast_code > 0 && now < m.toast_until)) {
        ui.request_animation_frame();
    }

    // Crew filter chips
    var crew_row = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for ci in 0..3 {
        let ag_name: const u8[:] = if ci == 0 { "Gemini CLI" } else if ci == 1 { "Codex" } else { "Claude Code" };
        let ag_icon: const u8[:] = if ci == 0 { "gemini" } else if ci == 1 { "openai" } else { "claude" };
        let is_on = m.agent_filter == ci;
        let dimmed = m.agent_filter >= 0 && !is_on;
        var chip = kui_ui::div(ui)
            .id_u64(make_eid(m.id_str, "crew", ci, 0))
            .role(kgpui::Role.Button)
            .aria_label(ag_name)
            .tab_index(0)
            .h(26.0)
            .px_pad(6.0)
            .flex_none()
            .rounded(7.0)
            .bg(if is_on { p.accent_soft } else { card_bg })
            .hover_bg(p.chip_hover)
            .border_1()
            .border_color(if is_on { p.blue } else { p.line_strong })
            .opacity(if dimmed { 0.52 } else { 1.0 })
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .child(kui::pro_app_tile(ui, ag_icon, 16.0));
        if is_on {
            chip = chip.child(kui_ui::text_el(ui, ag_name).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap());
        }
        crew_row = crew_row.child(chip);
    }

    // Auto / Manual segmented switch
    let mode_switch = kui_ui::div(ui)
        .p(2.0)
        .flex_none()
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(mode_auto_eid)
                .role(kgpui::Role.Tab)
                .aria_label(kui::tr(ui, "Auto pack sessions", "自动装箱排期"))
                .tab_index(0)
                .h(24.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(if m.mode_auto { card_bg } else { kgpui::transparent_black() })
                .when(m.mode_auto) { it.border_1().border_color(p.line) }
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.5, if m.mode_auto { p.blue } else { p.muted }))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Auto", "自动")).text_size(12.0).font_medium().text_color(if m.mode_auto { p.strong } else { p.text }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(mode_manual_eid)
                .role(kgpui::Role.Tab)
                .aria_label(kui::tr(ui, "Manual session placement", "手动放入窗口"))
                .tab_index(0)
                .h(24.0)
                .px_pad(9.0)
                .rounded(6.0)
                .bg(if !m.mode_auto { card_bg } else { kgpui::transparent_black() })
                .when(!m.mode_auto) { it.border_1().border_color(p.line) }
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Manual", "手动")).text_size(12.0).font_medium().text_color(if !m.mode_auto { p.strong } else { p.text }).whitespace_nowrap())
        );

    let cnt_lbl = fmt_tasks_cnt(final_count, kui::tr(ui, " tasks", " 项任务"));
    let top_bar = kui_ui::div(ui)
        .w_full()
        .mb(10.0)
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
                .child(kui_ui::text_el(ui, kui::tr(ui, "This week", "本周排期")).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "5-hour sessions", "5 小时配额窗口")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(crew_row)
                .child(
                    kui_ui::div(ui)
                        .id_u64(add_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(8.0)
                        .flex_none()
                        .rounded(7.0)
                        .bg(card_bg)
                        .hover_bg(p.chip_hover)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 11.5, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add task", "新增任务")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(rebal_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(8.0)
                        .flex_none()
                        .rounded(7.0)
                        .bg(card_bg)
                        .hover_bg(p.chip_hover)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Rebalance", "重排均衡")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, cnt_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(mode_switch)
        );

    // Left stack: "To schedule"
    var stack_body = kui_ui::div(ui).w_full().flex_col().gap(5.0);
    if plan.unscheduled.len == 0 {
        stack_body = stack_body.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(44.0)
                .px_pad(10.0)
                .flex_col()
                .items_center()
                .justify_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 18.0, p.green))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Everything's scheduled", "全部任务已排入会话")).text_size(12.0).font_medium().text_color(p.muted).text_center())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Switch to Manual or click + Add task to test packing", "切换至“手动”或点击“新增任务”测试配额装箱")).text_size(11.0).text_color(p.faint).text_center())
        );
    } else {
        for ui_idx in 0..plan.unscheduled.len {
            let ti = plan.unscheduled[ui_idx];
            let ts = task_spec(ti);
            var is_no_room = false;
            for ni in 0..plan.no_room.len {
                if plan.no_room[ni] == ti { is_no_room = true; }
            }
            let is_held = m.held_task == ti;
            let dimmed = m.agent_filter >= 0 && m.agent_filter != task_agent_idx(ts.agent);
            let sub_txt: const u8[:] = if is_no_room {
                kui::tr(ui, "No room left in this week's sessions", "本周剩余会话配额不足")
            } else if is_held {
                kui::tr(ui, "Click any highlighted session cell to place →", "请点击右侧高亮会话格放入 →")
            } else {
                kui::tr(ui, ts.detail_en, ts.detail_zh)
            };
            let pct_buf = fmt_pct(ts.usage);
            stack_body = stack_body.child(
                kui_ui::div(ui)
                    .id_u64(make_eid(m.id_str, "stack", ti, 0))
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .w_full()
                    .p(8.0)
                    .rounded(8.0)
                    .bg(if is_held { p.accent_soft } else { card_bg })
                    .hover_bg(p.chip_hover)
                    .border_1()
                    .border_color(if is_held { p.blue } else if is_no_room { p.amber } else { p.line })
                    .opacity(if dimmed { 0.42 } else { 1.0 })
                    .flex_col()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_app_tile(ui, ts.icon, 16.0))
                            .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, ts.title_en, ts.title_zh)).text_size(11.5).font_medium().text_color(p.ink)))
                            .child(
                                kui_ui::div(ui)
                                    .flex_none()
                                    .px_pad(4.5)
                                    .h(16.0)
                                    .rounded(4.0)
                                    .bg(p.chip)
                                    .flex_row()
                                    .items_center()
                                    .child(kui_ui::text_el(ui, pct_buf).text_size(10.0).text_color(p.text).whitespace_nowrap())
                            )
                    )
                    .child(kui_ui::text_el(ui, sub_txt).text_size(10.5).text_color(if is_held { p.blue } else if is_no_room { p.amber_ink } else { p.muted }))
            );
        }
    }

    let left_stack = kui_ui::div(ui)
        .w(204.0)
        .flex_none()
        .p(8.0)
        .rounded(12.0)
        .bg(lane_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .px_pad(4.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "To schedule", "待排入队列")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, fmt_int(plan.unscheduled.len)).text_size(11.0).text_color(p.muted))
        )
        .child(stack_body);

    // Right 3-day x 3-session grid
    var day_hdrs = kui_ui::div(ui)
        .w_full()
        .pl(44.0)
        .flex_row()
        .gap(6.0);
    for d in 0..3 {
        day_hdrs = day_hdrs.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .px_pad(6.0)
                .pb(4.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::text_el(ui, day_label(ui, d)).text_size(12.0).font_medium().text_color(if d == 0 { p.strong } else { p.text }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, day_date(d)).text_size(11.5).text_color(if d == 0 { p.blue } else { p.muted }).whitespace_nowrap())
        );
    }

    var week_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(6.0)
        .child(day_hdrs);

    var part_anim_idx: i64 = 0;
    for s in 0..3 {
        var s_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_stretch()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w(38.0)
                    .flex_none()
                    .pt(6.0)
                    .flex_row()
                    .justify_end()
                    .child(kui_ui::text_el(ui, session_time(s)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
            );

        for d in 0..3 {
            let sl = d * 3 + s;
            let is_past = sl == 0;
            let is_now = sl == 1;

            var used_sum: i64 = 0;
            var card_cnt: i64 = 0;
            for pi in 0..plan.parts.len {
                if plan.parts[pi].slot == sl {
                    used_sum += plan.parts[pi].usage;
                    card_cnt += 1;
                }
            }
            let can_drop = m.held_task >= 0 && !is_past && card_cnt < 2 && used_sum < 100;
            let blocked_drop = m.held_task >= 0 && !can_drop;

            let cell_bg = if can_drop {
                p.accent_soft.opacity(0.42)
            } else if is_past {
                well_bg
            } else {
                lane_bg
            };
            let cell_bdr = if can_drop { p.blue } else { p.line };

            var chips_col = kui_ui::div(ui).w_full().flex_col().gap(4.0);
            for pi in 0..plan.parts.len {
                let pt = plan.parts[pi];
                if pt.slot != sl { continue; }
                let ts = task_spec(pt.task_idx);
                let dimmed = m.agent_filter >= 0 && m.agent_filter != task_agent_idx(ts.agent);
                let is_sel = m.inspected_task == pt.task_idx || m.held_task == pt.task_idx;

                let stagger: f32 = part_anim_idx * 0.045;
                part_anim_idx += 1;
                let fly_t: f32 = if rm { 1.0 } else { kui::pro_ease((pack_age - stagger) / 0.34) };
                let card_op: f32 = (if is_past { 0.62 } else if dimmed { 0.38 } else { 1.0 }) * (0.25 + 0.75 * fly_t);

                let pct_buf = fmt_pct(pt.usage);
                var title_row = kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_app_tile(ui, ts.icon, 16.0))
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, ts.title_en, ts.title_zh)).text_size(11.0).font_medium().text_color(p.ink)));
                if pt.parts > 1 {
                    let pt_buf = fmt_part_tag(pt.part, pt.parts);
                    title_row = title_row.child(
                        kui_ui::div(ui)
                            .flex_none()
                            .px_pad(4.0)
                            .h(14.0)
                            .rounded(3.5)
                            .bg(p.accent_soft)
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, pt_buf).text_size(9.5).font_medium().text_color(p.blue).whitespace_nowrap())
                    );
                }

                chips_col = chips_col.child(
                    kui_ui::div(ui)
                        .id_u64(make_eid(m.id_str, "part", pt.task_idx, pt.part))
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .w_full()
                        .px_pad(7.0)
                        .py_pad(5.0)
                        .rounded(7.0)
                        .bg(card_bg)
                        .hover_bg(p.chip_hover)
                        .border_1()
                        .border_color(if is_sel { p.blue } else { p.line })
                        .opacity(card_op)
                        .flex_col()
                        .gap(3.0)
                        .cursor_pointer()
                        .child(title_row)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .pl(21.0)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(4.0)
                                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, ts.agent).text_size(10.0).text_color(p.muted)))
                                .child(
                                    kui_ui::div(ui)
                                        .flex_none()
                                        .px_pad(4.0)
                                        .h(14.0)
                                        .rounded(3.5)
                                        .bg(p.chip)
                                        .flex_row()
                                        .items_center()
                                        .child(kui_ui::text_el(ui, pct_buf).text_size(9.5).text_color(p.text).whitespace_nowrap())
                                )
                        )
                );
            }

            let used_f: f32 = used_sum;
            let ratio: f32 = kui_ui::clamp01(used_f / 100.0);
            let meter_c = if ratio >= 0.92 { p.amber } else if is_now { p.blue } else { p.muted };

            var cell = kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "cell", sl, 0))
                .relative()
                .flex_1()
                .min_w_0()
                .min_h(128.0)
                .p(5.0)
                .pb(16.0)
                .rounded(10.0)
                .bg(cell_bg)
                .border_1()
                .border_color(cell_bdr)
                .when(can_drop) { it.cursor_pointer() }
                .flex_col()
                .justify_between();

            if blocked_drop {
                cell = cell.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .top(0.0)
                        .overflow_hidden()
                        .child(hatch_canvas(ui, 160.0, 128.0, p.line))
                );
            }
            if is_now {
                cell = cell.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .right(0.0)
                        .top(-1.0)
                        .h(2.0)
                        .bg(p.red)
                        .child(kui_ui::div(ui).absolute().left(-3.0).top(-3.0).size(7.5).rounded_full().bg(p.red))
                );
            }

            cell = cell
                .child(chips_col)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(7.0)
                        .right(7.0)
                        .bottom(6.0)
                        .opacity(if is_past { 0.45 } else { 1.0 })
                        .child(kui::pro_spring_bar(ui, ratio, meter_c, 4.0))
                );

            s_row = s_row.child(cell);
        }
        week_col = week_col.child(s_row);
    }

    var root = kui_ui::div(ui)
        .w_full()
        .max_w(816.0)
        .flex_col()
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(10.0)
                .child(left_stack)
                .child(week_col)
        );

    // Bottom selected task inspector bar
    if m.inspected_task >= 0 && m.inspected_task < final_count {
        let ts = task_spec(m.inspected_task);
        let pct_buf = fmt_pct(ts.usage);
        let close_btn = kui_ui::div(ui)
            .id_u64(close_insp_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Close task details", "关闭详情"))
            .tab_index(0)
            .size(22.0)
            .flex_none()
            .rounded(5.0)
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted));

        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .mt(10.0)
                .px_pad(12.0)
                .py_pad(8.0)
                .rounded(9.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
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
                        .child(kui::pro_app_tile(ui, ts.icon, 18.0))
                        .child(kui_ui::text_el(ui, kui::tr(ui, ts.title_en, ts.title_zh)).text_size(12.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, ts.agent).text_size(11.5).text_color(p.muted))
                        .child(kui::pro_badge(ui, pct_buf, kui::ProTone.Blue, false))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Click any highlighted session to move this task", "点击任意高亮会话格即可迁移此任务")).text_size(11.5).text_color(p.blue))
                        .child(close_btn)
                )
        );
    }

    if m.toast_code > 0 && now < m.toast_until {
        let msg: const u8[:] = if m.toast_code == 1 {
            kui::tr(ui, "Auto-packed tasks into weekly sessions", "已自动将任务装箱至每周会话")
        } else if m.toast_code == 2 {
            kui::tr(ui, "Manual mode — pick any card to place", "手动模式——点击任意任务卡片放入窗口")
        } else if m.toast_code == 3 {
            kui::tr(ui, "Rebalanced weekly session slots", "已重新均衡每周排期窗口")
        } else if m.toast_code == 4 {
            kui::tr(ui, "Queued new task into schedule", "已将新任务加入排期")
        } else {
            kui::tr(ui, "Moved task to selected session", "已将任务迁移至所选会话窗口")
        };
        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .flex_row()
                .justify_end()
                .child(kui::pro_toast_banner(ui, msg, p.blue))
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(root)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let eid = kui_ui::eid_hash("scheduled-runs-demo-root");
    let eid2 = kui_ui::eid_hash("scheduled-runs-demo-ovr");
    var st = new("scheduled-runs-demo");
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.bool_val = true; // mode_auto
            // pack small ints into int_val: agent_filter+2 (4b) | extra_tasks (4b) | (held+2) (4b) | (inspected+2) (4b) | toast_code (4b)
            s.int_val = 1 | (0 << 4) | (1 << 8) | (1 << 12) | (0 << 16);
            s.clock.start_secs = kui_ui::now_secs();
            s.clock2.start_secs = 0.0;
        }
        st.mode_auto = s.bool_val;
        st.agent_filter = (s.int_val & 15) - 2;
        st.extra_tasks = (s.int_val >> 4) & 15;
        st.held_task = ((s.int_val >> 8) & 15) - 2;
        st.inspected_task = ((s.int_val >> 12) & 15) - 2;
        st.toast_code = (s.int_val >> 16) & 15;
        st.pack_started = s.clock.start_secs;
        st.toast_until = s.clock2.start_secs;
    }
    {
        let s2 .= ui.state_of(eid2);
        if !s2.initialized {
            s2.initialized = true;
            s2.int_val = 0; // lo (24 bits) | hi (24 bits << 24)
        }
        st.booked_override_lo = s2.int_val & 16777215;
        st.booked_override_hi = (s2.int_val >> 24) & 16777215;
    }
    let el = render(st, ui);
    {
        let s .= ui.state_of(eid);
        s.bool_val = st.mode_auto;
        s.int_val = ((st.agent_filter + 2) & 15)
            | ((st.extra_tasks & 15) << 4)
            | (((st.held_task + 2) & 15) << 8)
            | (((st.inspected_task + 2) & 15) << 12)
            | ((st.toast_code & 15) << 16);
        s.clock.start_secs = st.pack_started;
        s.clock2.start_secs = st.toast_until;
    }
    {
        let s2 .= ui.state_of(eid2);
        s2.int_val = (st.booked_override_lo & 16777215) | ((st.booked_override_hi & 16777215) << 24);
    }
    el
}
