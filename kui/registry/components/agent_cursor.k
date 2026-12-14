// AgentCursor — Read-only document review with live streaming edits, animated vector agent & collaborator cursors, and review bar.
// Source-to-source pure-K port of KUI `registry/src/components/agent_cursor.rs` & `extra_story/agent_cursor.rs`.

namespace kui_agent_cursor;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;

enum DocBlockKind {
    Title,
    Heading,
    Paragraph,
}

struct DocBlock {
    id: u8[..24] = [],
    kind: DocBlockKind = DocBlockKind.Paragraph,
    text_en: u8[..224] = [],
    text_zh: u8[..224] = [],
}

enum AgentCursorStatus {
    Idle,
    Thinking,
    Editing,
    Review,
    Accepted,
    Reverted,
    Stopped,
    Empty,
    Error,
}

enum AgentCursorEvent {
    Run,
    Stop,
    Accept,
    Undo,
}

struct RequestGate {
    serial: u64 = 0,
    has_active: bool = false,
    active: u64 = 0,
}

fn gate_begin(g: RequestGate&) -> u64 {
    g.serial += 1;
    g.has_active = true;
    g.active = g.serial;
    g.serial
}

fn gate_cancel(g: RequestGate&) -> bool {
    if !g.has_active { return false; }
    g.has_active = false;
    true
}

fn gate_settle(g: RequestGate&, ticket: u64) -> bool {
    if g.has_active && g.active == ticket {
        g.has_active = false;
        return true;
    }
    false
}

root struct AgentCursor {
    initialized: bool = false,
    agent_name: u8[..24] = [],
    collab_name: u8[..24] = [],
    blocks: DocBlock[>..] = [],
    original: DocBlock[>..] = [],
    status: AgentCursorStatus = AgentCursorStatus.Idle,
    gate: RequestGate = RequestGate {},
    run_started_at: f64 = 0.0,
    review_started_at: f64 = 0.0,
    fail_next: bool = false,
    failure_scenario: bool = false,
    target_id: u8[..24] = [],
    selection: bool = false,
    correction: bool = false,
    activity_en: u8[..64] = [],
    activity_zh: u8[..64] = [],
    has_activity: bool = false,
    cursor_x: kui_ui::Slide = kui_ui::Slide {},
    cursor_y: kui_ui::Slide = kui_ui::Slide {},
    cursor_ready: bool = false,
    step_stage: i64 = 0,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 64) { dst.push(s[i]); }
}
fn set_u8_224(dst: u8[..224]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 224) { dst.push(s[i]); }
}

fn make_block(id: const u8[:], kind: DocBlockKind, en: const u8[:], zh: const u8[:]) -> DocBlock {
    var b = DocBlock { kind: kind };
    set_u8_24(b.id, id);
    set_u8_224(b.text_en, en);
    set_u8_224(b.text_zh, zh);
    b
}

fn load_draft(dst: DocBlock[>..]&) {
    dst.resize(0);
    dst.push(make_block("title", DocBlockKind.Title, "Workspace launch brief", "工作区发布计划"));
    dst.push(make_block("intro", DocBlockKind.Paragraph, "The next release brings a shared activity view to every Team workspace.", "下个版本将加入共享活动视图。"));
    dst.push(make_block("heading", DocBlockKind.Heading, "Goals", "发布目标"));
    dst.push(make_block("body", DocBlockKind.Paragraph, "We want people to be able to find out what changed without needing to ask someone, since the last update led to a lot of questions and nobody was sure where to look.", "上次更新后有很多同事来问发生了什么，大家也不知道要到哪里找。我们希望这次大家可以自己看到有些什么变化，减少重复询问。"));
    dst.push(make_block("next", DocBlockKind.Paragraph, "Start with five workpsaces and review the feedback on Friday.", "先在五个工区开放，周五检查反馈。"));
}

fn copy_blocks(dst: DocBlock[>..]&, src: const DocBlock[:]) {
    dst.resize(0);
    for i in 0..src.len { dst.push(src[i]); }
}

fn set_activity(st: AgentCursor&, en: const u8[:], zh: const u8[:]) {
    set_u8_64(st.activity_en, en);
    set_u8_64(st.activity_zh, zh);
    st.has_activity = true;
}

fn move_cursor(st: AgentCursor&, tx: f32, ty: f32, reduced: bool) {
    if !st.cursor_ready {
        st.cursor_x.reset(tx);
        st.cursor_y.reset(ty);
        st.cursor_ready = true;
    } else {
        st.cursor_x.duration(tx, 0.36, reduced);
        st.cursor_y.duration(ty, 0.36, reduced);
    }
}

fn start_run(st: AgentCursor&, now: f64, reduced: bool) {
    if st.gate.has_active || st.status == AgentCursorStatus.Review { return; }
    copy_blocks(st.original, st.blocks);
    let _ = gate_begin(st.gate);
    st.run_started_at = now;
    st.step_stage = 0;
    st.selection = false;
    st.correction = false;
    st.has_activity = false;
    set_u8_24(st.target_id, "title");
    st.status = AgentCursorStatus.Thinking;
    st.cursor_ready = false;
    move_cursor(st, 360.0, 24.0, reduced);
}

fn stop_run(st: AgentCursor&) {
    if gate_cancel(st.gate) {
        copy_blocks(st.blocks, st.original);
        set_u8_24(st.target_id, "");
        st.selection = false;
        st.correction = false;
        st.has_activity = false;
        st.status = AgentCursorStatus.Stopped;
    }
}

fn accept_changes(st: AgentCursor&) {
    if st.status != AgentCursorStatus.Review { return; }
    copy_blocks(st.original, st.blocks);
    st.status = AgentCursorStatus.Accepted;
}

fn undo_changes(st: AgentCursor&) {
    if st.status != AgentCursorStatus.Review { return; }
    copy_blocks(st.blocks, st.original);
    st.status = AgentCursorStatus.Reverted;
}

fn init_demo(st: AgentCursor&, now: f64, reduced: bool) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_24(st.agent_name, "Kense");
    set_u8_24(st.collab_name, "Maya");
    load_draft(st.blocks);
    copy_blocks(st.original, st.blocks);
    st.status = AgentCursorStatus.Idle;
    st.failure_scenario = false;
    st.fail_next = false;
    if !reduced {
        start_run(st, now, reduced);
    }
}

fn replay_scenario(st: AgentCursor&, fail: bool, now: f64, reduced: bool) {
    st.fail_next = fail;
    st.failure_scenario = fail;
    let _ = gate_cancel(st.gate);
    load_draft(st.blocks);
    copy_blocks(st.original, st.blocks);
    st.status = AgentCursorStatus.Idle;
    start_run(st, now, reduced);
}

fn tick_playback(st: AgentCursor&, now: f64, reduced: bool) -> bool {
    if !st.gate.has_active { return false; }
    let elapsed = now - st.run_started_at;
    let ticket = st.gate.active;

    if st.fail_next && elapsed >= 0.55 {
        if gate_settle(st.gate, ticket) {
            copy_blocks(st.blocks, st.original);
            set_u8_24(st.target_id, "");
            st.selection = false;
            st.correction = false;
            st.has_activity = false;
            st.status = AgentCursorStatus.Error;
        }
        return false;
    }

    if reduced {
        load_draft(st.blocks);
        set_u8_224(st.blocks[3].text_en, "Make workspace changes easy to find. A shared activity view gives everyone one place to see updates and follow-up tasks.");
        set_u8_224(st.blocks[3].text_zh, "让团队随时查看工作区的最新变化，并在一个页面找到需要跟进的事项。");
        let last_b = st.blocks[4];
        st.blocks[4] = make_block("rollout", DocBlockKind.Heading, "Rollout", "发布节奏");
        st.blocks.push(last_b);
        set_u8_224(st.blocks[5].text_en, "Start with five workspaces and review the feedback on Friday.");
        set_u8_224(st.blocks[5].text_zh, "先在五个工作区开放，周五检查反馈。");
        let _ = gate_settle(st.gate, ticket);
        st.status = AgentCursorStatus.Review;
        st.review_started_at = now;
        return false;
    }

    if elapsed >= 0.35 && st.step_stage < 1 {
        st.step_stage = 1;
        set_activity(st, "Reviewing the goals", "正在查看发布目标");
        set_u8_24(st.target_id, "body");
        move_cursor(st, 355.0, 148.0, reduced);
    } else if elapsed >= 0.72 && st.step_stage < 2 {
        st.step_stage = 2;
        st.selection = true;
        move_cursor(st, 385.0, 172.0, reduced);
    } else if elapsed >= 1.15 && st.step_stage < 3 {
        st.step_stage = 3;
        st.selection = false;
        st.status = AgentCursorStatus.Editing;
        set_activity(st, "Tightening the goal statement", "正在精简发布目标");
        set_u8_224(st.blocks[3].text_en, "Make workspace changes easy to find. A shared activity view");
        set_u8_224(st.blocks[3].text_zh, "让团队随时查看工作区的最新变化，");
        move_cursor(st, 370.0, 168.0, reduced);
    } else if elapsed >= 1.50 && st.step_stage < 4 {
        st.step_stage = 4;
        set_u8_224(st.blocks[3].text_en, "Make workspace changes easy to find. A shared activity view gives everyone one place to see updates and follow-up tasks.");
        set_u8_224(st.blocks[3].text_zh, "让团队随时查看工作区的最新变化，并在一个页面找到需要跟进的事项。");
        move_cursor(st, 390.0, 184.0, reduced);
    } else if elapsed >= 1.90 && st.step_stage < 5 {
        st.step_stage = 5;
        set_activity(st, "Adding a rollout heading", "正在添加发布节奏标题");
        set_u8_24(st.target_id, "rollout");
        let last_b = st.blocks[4];
        st.blocks[4] = make_block("rollout", DocBlockKind.Heading, "Rollout", "发布节奏");
        st.blocks.push(last_b);
        move_cursor(st, 120.0, 226.0, reduced);
    } else if elapsed >= 2.35 && st.step_stage < 6 {
        st.step_stage = 6;
        set_activity(st, "Fixing a typo", "正在修正错字");
        set_u8_24(st.target_id, "next");
        st.correction = true;
        move_cursor(st, 220.0, 260.0, reduced);
    } else if elapsed >= 2.85 && st.step_stage < 7 {
        st.step_stage = 7;
        st.correction = false;
        set_u8_224(st.blocks[5].text_en, "Start with five workspaces and review the feedback on Friday.");
        set_u8_224(st.blocks[5].text_zh, "先在五个工作区开放，周五检查反馈。");
        move_cursor(st, 375.0, 262.0, reduced);
    } else if elapsed >= 3.20 && st.step_stage < 8 {
        st.step_stage = 8;
        let _ = gate_settle(st.gate, ticket);
        set_u8_24(st.target_id, "");
        st.has_activity = false;
        st.status = AgentCursorStatus.Review;
        st.review_started_at = now;
        return false;
    }
    true
}

fn paint_cursor_arrow(ui: kui_ui::Ui&, fill_col: kgpui::Hsla, outline_col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(1.5, 1.5));
    pb.line_to(kui_ui::point(4.3, 19.5));
    pb.line_to(kui_ui::point(10.1, 14.0));
    pb.line_to(kui_ui::point(17.5, 12.0));
    pb.close();
    pb.stroke_into(dl, 2.2, outline_col, true);
    pb.fill_into(dl, fill_col);
    kui_ui::canvas_el(ui, 20.0, 22.0, dl.vertices)
}

fn avatar_chip(ui: kui_ui::Ui&, initial: const u8[:], col: kgpui::Hsla, p: kui::Paint) -> kui_ui::El {
    kui_ui::div(ui).w(28.0).h(28.0).rounded(14.0).border_2().border_color(p.panel)
        .bg(p.panel.blend(col.opacity(0.26)))
        .flex().items_center().justify_center().flex_none()
        .child(kui_ui::text_el(ui, initial).text_size(11.0).font_semibold().text_color(p.ink).whitespace_nowrap())
}

fn render(st: AgentCursor&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    let reduced = kui::disabled_motion();
    init_demo(st, now, reduced);

    if tick_playback(st, now, reduced) {
        ui.request_animation_frame();
    }

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let ink = kui_ui::rgb(0xc47148);
    let peer_col = kui_ui::rgb(0x8b70c7);
    let active = st.gate.has_active;
    let review = st.status == AgentCursorStatus.Review;

    let status_text: const u8[:] = if active && st.has_activity {
        kui::tr(ui, st.activity_en, st.activity_zh)
    } else {
        match st.status {
            .Idle => kui::tr(ui, "Ready", "准备就绪"),
            .Thinking => if st.selection { kui::tr(ui, "Selecting text", "选择文字") } else { kui::tr(ui, "Reading the document", "正在阅读文档") },
            .Editing => kui::tr(ui, "Editing", "编辑中"),
            .Review => kui::tr(ui, "Review changes", "审核修改"),
            .Accepted => kui::tr(ui, "Accepted", "已接受"),
            .Reverted => kui::tr(ui, "Undone", "已撤销"),
            .Stopped => kui::tr(ui, "Stopped", "已停止"),
            .Empty => kui::tr(ui, "No changes", "没有修改"),
            .Error => kui::tr(ui, "Connection lost", "连接中断"),
        }
    };

    let action_lbl = if active {
        kui::tr(ui, "Stop", "停止")
    } else if st.status == AgentCursorStatus.Error {
        kui::tr(ui, "Retry", "重试")
    } else {
        kui::tr(ui, "Ask agent", "让助手修改")
    };

    let avatars = kui_ui::div(ui).flex().items_center().flex_none()
        .child(
            kui_ui::div(ui).w(28.0).h(28.0).rounded(14.0).border_2().border_color(p.panel)
                .bg(p.panel.blend(ink.opacity(0.14)))
                .flex().items_center().justify_center().flex_none()
                .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 16.0, ink))
        )
        .child(avatar_chip(ui, "M", peer_col, p).ml(-6.0));

    let run_id = kui_ui::eid_hash("cursor-run");
    if ui.was_clicked(run_id) {
        if active { stop_run(st); } else { start_run(st, now, reduced); }
    }

    var header = kui_ui::div(ui).w_full().h(54.0).pl(16.0).pr(12.0).border_b_1().border_color(p.line)
        .flex().items_center().justify_between().gap(12.0)
        .child(avatars)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, status_text).text_size(13.0).text_color(p.secondary))
        );
    if !review {
        var rbtn = kui_ui::div(ui).id_u64(run_id).h(34.0).px_pad(10.0).rounded(8.0)
            .bg(p.stage).border_1().border_color(p.line)
            .flex().items_center().gap(6.0).cursor_pointer().flex_none();
        if active {
            rbtn = rbtn.child(kui_ui::div(ui).w(7.0).h(7.0).rounded(1.5).bg(p.secondary).flex_none());
        } else {
            rbtn = rbtn.child(kui::glyph_icon(ui, kui::Glyph.Play, 12.0, p.secondary));
        }
        rbtn = rbtn.child(kui_ui::text_el(ui, action_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
        header = header.child(rbtn);
    }

    var root = kui_ui::div(ui).id("agent-cursor")
        .w_full().max_w(522.0).rounded(rad).border_1().border_color(p.line).bg(p.panel)
        .flex().flex_col()
        .child(header);

    if st.status == AgentCursorStatus.Error {
        root = root.child(
            kui_ui::div(ui).w_full().px_pad(24.0).py_pad(10.0).bg(p.danger.opacity(0.07))
                .child(kui_ui::text_el(ui, kui::tr(ui, "The connection dropped. Your draft is unchanged.", "连接已中断，原文已保留。可以重试。")).text_size(13.0).text_color(p.danger))
        );
    }

    // Document body blocks
    var doc = kui_ui::div(ui).w_full().relative().pt(20.0).px_pad(24.0).pb(20.0)
        .flex().flex_col();

    for i in 0..st.blocks.len {
        let b = st.blocks[i];
        let is_target = active && (b.id == st.target_id);
        let orig_exists = i < st.original.len && st.original[i].id == b.id;
        let is_changed = !orig_exists || (st.original[i].text_en != b.text_en);

        let top_gap: f32 = if b.kind == DocBlockKind.Title {
            0.0
        } else if b.kind == DocBlockKind.Heading {
            16.0
        } else if i == 1 {
            12.0
        } else {
            6.0
        };
        let t_sz: f32 = if b.kind == DocBlockKind.Title { 19.0 } else { 14.5 };

        let btext = kui::tr(ui, b.text_en, b.text_zh);
        var txt_el = kui_ui::text_el(ui, btext).text_size(t_sz).text_color(p.ink);
        if b.kind != DocBlockKind.Paragraph { txt_el = txt_el.font_semibold(); }

        var line = kui_ui::div(ui).w_full().pt(top_gap);
        if is_target && st.selection {
            line = line.child(
                kui_ui::div(ui).w_full().px_pad(6.0).py_pad(4.0).rounded(6.0).bg(ink.opacity(0.24)).child(txt_el)
            );
        } else if is_target && st.correction {
            line = line.child(
                kui_ui::div(ui).w_full().px_pad(6.0).py_pad(4.0).rounded(6.0)
                    .bg(p.danger.opacity(0.10)).border_b_1().border_color(p.danger)
                    .child(txt_el)
            );
        } else if is_changed && (active || review) {
            line = line.child(
                kui_ui::div(ui).w_full().px_pad(6.0).py_pad(4.0).rounded(6.0).bg(ink.opacity(0.13)).child(txt_el)
            );
        } else {
            line = line.child(txt_el);
        }
        doc = doc.child(line);

        if i == 0 && b.kind == DocBlockKind.Title {
            doc = doc.child(
                kui_ui::div(ui).pt(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Maya Lee · Launch planning", "Maya Lee · 发布筹备")).text_size(12.5).text_color(p.secondary))
            );
        }
    }

    // Active collaborator & agent presence strip (with crisp vector pointer arrows — zero text overlap!)
    if active {
        let cx, _, x_act = st.cursor_x.sample(now);
        let cy, _, y_act = st.cursor_y.sample(now);
        if x_act || y_act { ui.request_animation_frame(); }
        let _ = cx;
        let _ = cy;

        let cursor_bar = kui_ui::div(ui).w_full().pt(14.0).flex().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex().items_center().gap(6.0)
                    .child(paint_cursor_arrow(ui, ink, p.panel))
                    .child(
                        kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(rad)
                            .bg(p.panel.blend(ink.opacity(0.24))).border_1().border_color(p.line.blend(ink.opacity(0.36)))
                            .flex().items_center().flex_none()
                            .child(kui_ui::text_el(ui, st.agent_name).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
            )
            .child(
                kui_ui::div(ui).flex().items_center().gap(6.0)
                    .child(paint_cursor_arrow(ui, peer_col, p.panel))
                    .child(
                        kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(rad)
                            .bg(p.panel.blend(peer_col.opacity(0.24))).border_1().border_color(p.line.blend(peer_col.opacity(0.36)))
                            .flex().items_center().flex_none()
                            .child(kui_ui::text_el(ui, st.collab_name).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
            );
        doc = doc.child(cursor_bar);
    }

    // Review changes bar
    if review {
        let undo_id = kui_ui::eid_hash("cursor-undo");
        let acc_id = kui_ui::eid_hash("cursor-accept");
        if ui.was_clicked(undo_id) { undo_changes(st); }
        if ui.was_clicked(acc_id) { accept_changes(st); }

        let review_bar = kui_ui::div(ui).w_full().mt(16.0).p(6.0).rounded(rad)
            .bg(p.stage).border_1().border_color(p.line)
            .flex().items_center().justify_between().gap(8.0).flex_wrap()
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).px_pad(6.0)
                    .child(kui_ui::text_el(ui, str("3 ", kui::tr(ui, "changes", "项修改"), " · ", st.agent_name)).text_size(12.5).text_color(p.secondary))
            )
            .child(
                kui_ui::div(ui).flex().items_center().gap(6.0).flex_none()
                    .child(
                        kui_ui::div(ui).id_u64(undo_id).h(32.0).px_pad(10.0).rounded(8.0)
                            .bg(p.panel).border_1().border_color(p.line)
                            .flex().items_center().justify_center().cursor_pointer().flex_none()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(acc_id).h(32.0).px_pad(12.0).rounded(8.0)
                            .bg(p.bright).border_1().border_color(p.bright)
                            .flex().items_center().justify_center().cursor_pointer().flex_none()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Accept changes", "接受修改")).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                    )
            );
        doc = doc.child(review_bar);
    }

    root = root.child(doc);

    // Scenario replay bar
    let ok_id = kui_ui::eid_hash("cursor-sim-success");
    let err_id = kui_ui::eid_hash("cursor-sim-error");
    if ui.was_clicked(ok_id) { replay_scenario(st, false, now, reduced); }
    if ui.was_clicked(err_id) { replay_scenario(st, true, now, reduced); }

    let sim_bar = kui_ui::div(ui).p(4.0).rounded(8.0).border_1().border_color(p.line)
        .flex().items_center().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(ok_id).h(30.0).px_pad(10.0).rounded(6.0)
                .bg(if !st.failure_scenario { p.panel } else { kui_ui::transparent_black() })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Edits land", "模拟成功")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(err_id).h(30.0).px_pad(10.0).rounded(6.0)
                .bg(if st.failure_scenario { p.panel } else { kui_ui::transparent_black() })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Connection drops", "模拟断线")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(12.0).p(16.0).bg(p.stage).rounded(rad)
        .child(root)
        .child(sim_bar)
}

var g_demo: AgentCursor = AgentCursor {};

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render(g_demo, ui)
}
