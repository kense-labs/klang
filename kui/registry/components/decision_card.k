// DecisionCard — Structured agent question card docked above a chat composer with numbered keys, wireframe Pick tiles, Approval facts, and Later fold.
// Direct pure-K port of upstream KUI `registry/src/components/decision_card.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("decision-card").

namespace kui_decision_card;

import std;
import math;
import kgpui;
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
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_CHECK_SM: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum DecisionKind {
    Choice,
    Pick,
    Approval,
}

enum DecisionTileWireframe {
    Columns,
    Matrix,
    Slider,
}

enum DecisionAnswer {
    Option,
    Approve,
    Decline,
    Custom,
}

enum DecisionCardEvent {
    Decided,
    FoldedChanged,
    PageChanged,
    ComposerSubmitted,
    Reset,
}

struct DecisionOption {
    id: u8[..24],
    title: u8[..48],
    title_zh: u8[..48],
    summary: u8[..96],
    summary_zh: u8[..96],
    recommended: bool,
    wireframe: DecisionTileWireframe,
}

fn opt_new(
    id: const u8[:],
    title: const u8[:],
    title_zh: const u8[:],
    summary: const u8[:],
    summary_zh: const u8[:],
    recommended: bool,
    wf: DecisionTileWireframe = DecisionTileWireframe.Columns,
) -> DecisionOption {
    var oid: u8[..24] = []; oid.append(id);
    var t: u8[..48] = []; t.append(title);
    var tz: u8[..48] = []; tz.append(title_zh);
    var s: u8[..96] = []; s.append(summary);
    var sz: u8[..96] = []; sz.append(summary_zh);
    DecisionOption { id: oid, title: t, title_zh: tz, summary: s, summary_zh: sz, recommended: recommended, wireframe: wf }
}

struct DecisionFact {
    label: u8[..24],
    label_zh: u8[..24],
    value: u8[..64],
    value_zh: u8[..64],
}

fn fact_new(label: const u8[:], label_zh: const u8[:], value: const u8[:], value_zh: const u8[:]) -> DecisionFact {
    var l: u8[..24] = []; l.append(label);
    var lz: u8[..24] = []; lz.append(label_zh);
    var v: u8[..64] = []; v.append(value);
    var vz: u8[..64] = []; vz.append(value_zh);
    DecisionFact { label: l, label_zh: lz, value: v, value_zh: vz }
}

struct DecisionPrompt {
    id: u8[..24],
    task: u8[..48],
    task_zh: u8[..48],
    question: u8[..96],
    question_zh: u8[..96],
    kind: DecisionKind,
    options: DecisionOption[..6],
    facts: DecisionFact[..4],
}

fn default_decisions() -> DecisionPrompt[..4] {
    var list: DecisionPrompt[..4] = [];

    // 0: Choice
    var o0: DecisionOption[..6] = [];
    o0.push(opt_new("kafka", "Kafka", "Kafka", "A durable log – a day of events to replay after a bad deploy", "持久化日志 —— 异常发布后可重放整日事件", true));
    o0.push(opt_new("sqs", "SQS", "SQS", "Managed, nothing to run – but no replay", "全托管免运维 —— 但不支持事件重放", false));
    o0.push(opt_new("pg", "Postgres queue", "Postgres 队列", "The database you already have – won't keep up with the bursts", "复用现有数据库 —— 难以扛住突发流量峰值", false));
    o0.push(opt_new("redis", "Redis Streams", "Redis Streams", "Sub-millisecond fan-out – memory-capped retention", "亚毫秒级扇出 —— 保留时长受内存上限约束", false));
    var f0: DecisionFact[..4] = [];
    var id0: u8[..24] = []; id0.append("queue");
    var t0: u8[..48] = []; t0.append("Ingest pipeline");
    var t0z: u8[..48] = []; t0z.append("数据采集流水线");
    var q0: u8[..96] = []; q0.append("Which queue should the ingest service use?");
    var q0z: u8[..96] = []; q0z.append("数据采集服务应当采用哪种消息队列？");
    list.push(DecisionPrompt { id: id0, task: t0, task_zh: t0z, question: q0, question_zh: q0z, kind: DecisionKind.Choice, options: o0, facts: f0 });

    // 1: Pick (wireframe tiles)
    var o1: DecisionOption[..6] = [];
    o1.push(opt_new("columns", "Three columns", "三列卡片", "Side-by-side Free, Pro, and Team cards", "并排展示 Free、Pro 与 Team 卡片", true, DecisionTileWireframe.Columns));
    o1.push(opt_new("matrix", "Feature matrix", "功能矩阵", "Sticky tier headers with grouped rows", "吸顶方案表头与分组能力对比", false, DecisionTileWireframe.Matrix));
    o1.push(opt_new("slider", "Seat slider", "席位滑块", "Live seat scrubber with annual savings callout", "实时席位滑块与年付折扣提示", false, DecisionTileWireframe.Slider));
    var f1: DecisionFact[..4] = [];
    var id1: u8[..24] = []; id1.append("layout");
    var t1: u8[..48] = []; t1.append("Pricing page");
    var t1z: u8[..48] = []; t1z.append("定价对比页");
    var q1: u8[..96] = []; q1.append("Which layout should the plan comparison section use?");
    var q1z: u8[..96] = []; q1z.append("套餐对比区块应当采用哪种版式？");
    list.push(DecisionPrompt { id: id1, task: t1, task_zh: t1z, question: q1, question_zh: q1z, kind: DecisionKind.Pick, options: o1, facts: f1 });

    // 2: Approval
    var o2: DecisionOption[..6] = [];
    o2.push(opt_new("approve", "Approve", "批准发布", "Roll out across 6 replicas with automatic canary check", "滚动部署至 6 个副本并开启金丝雀健康检查", true));
    o2.push(opt_new("decline", "Decline", "暂缓发布", "Hold the release on staging for manual review", "保留在预发环境等待人工复核", false));
    var f2: DecisionFact[..4] = [];
    f2.push(fact_new("Service", "服务", "ingest-worker · 6 replicas", "ingest-worker · 6 副本"));
    f2.push(fact_new("Checks", "检查项", "142 unit + staging smoke green", "142 单测 + 预发冒烟全部通过"));
    f2.push(fact_new("Rollback", "回滚策略", "Auto-revert if 5xx exceeds 1% in 10m", "10 分钟内 5xx 超 1% 自动回滚"));
    var id2: u8[..24] = []; id2.append("deploy");
    var t2: u8[..48] = []; t2.append("Production release");
    var t2z: u8[..48] = []; t2z.append("生产环境发布");
    var q2: u8[..96] = []; q2.append("Deploy ingest-worker v2.4.0 to us-east-1?");
    var q2z: u8[..96] = []; q2z.append("是否将 ingest-worker v2.4.0 部署至生产可用区 us-east-1？");
    list.push(DecisionPrompt { id: id2, task: t2, task_zh: t2z, question: q2, question_zh: q2z, kind: DecisionKind.Approval, options: o2, facts: f2 });

    list
}

struct DecisionCard {
    id_str: u8[..48],
    resolved_mask: i64,
    cursor: i64,
    highlighted_opt: i64,
    folded: bool,
    mode_menu_open: bool,
    composer_mode_idx: i64,
    model_menu_open: bool,
    composer_model_idx: i64,
    toast_code: i64,
    step_serial: i64,
}

fn new(id: const u8[:] = "decision-card") -> DecisionCard {
    var idb: u8[..48] = []; idb.append(id);
    DecisionCard {
        id_str: idb,
        resolved_mask: 0,
        cursor: 0,
        highlighted_opt: 0,
        folded: false,
        mode_menu_open: false,
        composer_mode_idx: 0,
        model_menu_open: false,
        composer_model_idx: 0,
        toast_code: 0,
        step_serial: 0,
    }
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    var out = target;
    var active = false;
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.primary_slide.reset(target);
        } else {
            s.primary_slide.duration(target, dur, rm);
        }
        let v, a = s.primary_slide.value(rm);
        out = v; active = a;
    }
    if active { ui.request_animation_frame(); }
    out
}

fn render_wireframe_preview(ui: kui_ui::Ui&, wf: DecisionTileWireframe, p: kui::ProPalette) -> kui_ui::El {
    let page_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let ink_bar = p.ink.opacity(0.44);
    let mid_bar = p.ink.opacity(0.18);
    let soft_bar = p.ink.opacity(0.08);

    match wf {
        Columns => {
            var row = kui_ui::div(ui).size_full().p(5.0).rounded(5.0).bg(page_bg).border_1().border_color(p.line)
                .flex_row().items_stretch().gap(4.0);
            for idx in 0..3 {
                let feat = idx == 1;
                row = row.child(
                    kui_ui::div(ui)
                        .flex_1().p(4.0).rounded(4.0)
                        .bg(if feat { p.accent_soft } else { soft_bar })
                        .border_1().border_color(if feat { p.blue.opacity(0.35) } else { p.line })
                        .flex_col().gap(3.0)
                        .child(kui_ui::div(ui).w(20.0).h(3.5).rounded(2.0).bg(ink_bar))
                        .child(kui_ui::div(ui).w_full().h(2.5).rounded(1.5).bg(mid_bar))
                        .child(kui_ui::div(ui).w(24.0).h(2.5).rounded(1.5).bg(mid_bar))
                        .child(kui_ui::div(ui).flex_1())
                        .child(kui_ui::div(ui).w_full().h(6.0).rounded(2.5).bg(if feat { p.blue } else { mid_bar }))
                );
            }
            row
        },
        Matrix => {
            var col = kui_ui::div(ui).size_full().p(5.0).rounded(5.0).bg(page_bg).border_1().border_color(p.line)
                .flex_col().gap(3.5)
                .child(
                    kui_ui::div(ui).w_full().h(7.5).px_pad(4.0).rounded(2.5).bg(soft_bar)
                        .flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).w(24.0).h(3.0).rounded(1.5).bg(ink_bar))
                        .child(kui_ui::div(ui).w(12.0).h(3.0).rounded(1.5).bg(mid_bar))
                        .child(kui_ui::div(ui).w(12.0).h(3.0).rounded(1.5).bg(p.blue))
                );
            for r in 0..4 {
                col = col.child(
                    kui_ui::div(ui).w_full().h(6.5).px_pad(4.0).border_b_1().border_color(p.line_soft)
                        .flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).w(if (r % 2) == 0 { 32.0 } else { 24.0 }).h(2.5).rounded(1.5).bg(mid_bar))
                        .child(kui_ui::div(ui).size(4.0).rounded_full().bg(mid_bar))
                        .child(kui_ui::div(ui).size(4.0).rounded_full().bg(p.blue.opacity(0.85)))
                );
            }
            col
        },
        Slider => {
            kui_ui::div(ui).size_full().p(6.0).rounded(5.0).bg(page_bg).border_1().border_color(p.line)
                .flex_col().justify_between()
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).w(30.0).h(3.5).rounded(2.0).bg(ink_bar))
                        .child(kui_ui::div(ui).w(16.0).h(3.5).rounded(2.0).bg(p.blue))
                )
                .child(
                    kui_ui::div(ui).relative().w_full().h(4.5).rounded_full().bg(soft_bar)
                        .child(kui_ui::div(ui).w_pct(0.62).h_full().rounded_full().bg(p.blue))
                        .child(kui_ui::div(ui).absolute().left(62.0).top(-2.5).size(9.5).rounded_full().bg(page_bg).border_2().border_color(p.blue))
                )
                .child(
                    kui_ui::div(ui).w_full().h(14.0).px_pad(5.0).rounded(4.0).bg(soft_bar)
                        .flex_row().items_center().justify_between()
                        .child(kui_ui::div(ui).w(34.0).h(3.0).rounded(1.5).bg(mid_bar))
                        .child(kui_ui::div(ui).w(20.0).h(5.5).rounded(2.5).bg(ink_bar))
                )
        },
    }
}

fn render(st: DecisionCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);
    let all_decs = default_decisions();

    let eid_prev = kui_ui::eid_child(base, "dc-prev");
    let eid_next = kui_ui::eid_child(base, "dc-next");
    let eid_later = kui_ui::eid_child(base, "dc-later");
    let eid_show = kui_ui::eid_child(base, "show-folded-btn");
    let eid_reset = kui_ui::eid_child(base, "dc-reset");
    let eid_own_send = kui_ui::eid_child(base, "own-send-btn");
    let eid_mode_trig = kui_ui::eid_child(base, "dc-mode-trigger");
    let eid_model_trig = kui_ui::eid_child(base, "dc-model-trigger");
    let eid_comp_send = kui_ui::eid_child(base, "composer-send");
    let eid_opt_base = kui_ui::eid_child(base, "dc-opt");
    let eid_mode_base = kui_ui::eid_child(base, "dc-mode-opt");
    let eid_model_base = kui_ui::eid_child(base, "dc-model-opt");

    // Collect currently open indices
    var open_indices: i64[..4] = [];
    for i in 0..all_decs.len {
        if ((st.resolved_mask >> i) & 1) == 0 {
            open_indices.push(i);
        }
    }

    // Handle clicks
    if ui.was_clicked(eid_reset) {
        st.resolved_mask = 0;
        st.cursor = 0;
        st.highlighted_opt = 0;
        st.folded = false;
        st.toast_code = 0;
        st.step_serial += 1;
        open_indices.resize(0);
        for i in 0..all_decs.len { open_indices.push(i); }
    }
    if ui.was_clicked(eid_later) { st.folded = true; st.mode_menu_open = false; st.model_menu_open = false; }
    if ui.was_clicked(eid_show) { st.folded = false; }

    if open_indices.len > 1 {
        if ui.was_clicked(eid_prev) {
            st.cursor = (st.cursor - 1 + open_indices.len) % open_indices.len;
            st.highlighted_opt = 0;
            st.step_serial -= 1;
        }
        if ui.was_clicked(eid_next) {
            st.cursor = (st.cursor + 1) % open_indices.len;
            st.highlighted_opt = 0;
            st.step_serial += 1;
        }
    }

    if ui.was_clicked(eid_mode_trig) {
        st.mode_menu_open = !st.mode_menu_open;
        if st.mode_menu_open { st.model_menu_open = false; }
    }
    if ui.was_clicked(eid_model_trig) {
        st.model_menu_open = !st.model_menu_open;
        if st.model_menu_open { st.mode_menu_open = false; }
    }
    for mi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(eid_mode_base, mi)) {
            st.composer_mode_idx = mi;
            st.mode_menu_open = false;
        }
        if ui.was_clicked(kui_ui::eid_index(eid_model_base, mi)) {
            st.composer_model_idx = mi;
            st.model_menu_open = false;
        }
    }

    // Option clicks resolve the current decision
    if open_indices.len > 0 {
        let cidx = max(0, min(open_indices.len - 1, st.cursor));
        let orig_idx = open_indices[cidx];
        let prompt = all_decs[orig_idx];
        var answered = false;
        for oi in 0..prompt.options.len {
            if ui.was_clicked(kui_ui::eid_index(eid_opt_base, oi)) {
                st.resolved_mask = st.resolved_mask | (1 << orig_idx);
                st.toast_code = orig_idx * 10 + oi + 1;
                st.highlighted_opt = 0;
                st.step_serial += 1;
                answered = true;
                break;
            }
        }
        if !answered && ui.was_clicked(eid_own_send) {
            st.resolved_mask = st.resolved_mask | (1 << orig_idx);
            st.toast_code = 99;
            st.highlighted_opt = 0;
            st.step_serial += 1;
            answered = true;
        }
        if answered {
            open_indices.resize(0);
            for i in 0..all_decs.len {
                if ((st.resolved_mask >> i) & 1) == 0 { open_indices.push(i); }
            }
            if st.cursor >= open_indices.len && open_indices.len > 0 {
                st.cursor = open_indices.len - 1;
            }
        }
    }

    if ui.was_clicked(eid_comp_send) {
        st.toast_code = 100;
        st.mode_menu_open = false;
        st.model_menu_open = false;
    }

    // Smooth step slide for animation feedback
    let _step_anim = spring_val(ui, kui_ui::eid_child(base, "step-slide"), st.step_serial * 1.0, 0.28, rm);

    let open_len = open_indices.len;
    let cur_pos = if open_len == 0 { 0 } else { max(0, min(open_len - 1, st.cursor)) };
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.025) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) };

    // 1. Orchestrator Status Header
    var status_buf: u8[..96] = [];
    if open_len == 0 {
        status_buf.append(kui::tr(ui, "All 3 decisions answered – agents resumed full execution.", "全部 3 项问题均已拍板——智能体已恢复全速执行。"));
    } else if ui.chinese {
        format(status_buf, open_len, " 项任务等待你拍板——其余智能体仍在并行推进。");
    } else if open_len == 3 {
        status_buf.append("Three tasks wait on you – everything else keeps running.");
    } else if open_len == 1 {
        status_buf.append("1 task waits on you – everything else keeps running.");
    } else {
        format(status_buf, open_len, " tasks wait on you – everything else keeps running.");
    }

    var status_row = kui_ui::div(ui)
        .w_full().px_pad(4.0).flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                .child(kui::pro_agent_avatar(ui, "claude", 20.0))
                .child(kui_ui::text_el(ui, status_buf).text_size(12.5).text_color(p.muted).truncate())
        );

    if open_len < all_decs.len {
        status_row = status_row.child(
            kui_ui::div(ui)
                .id_u64(eid_reset).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Replay 3 decisions", "重置 3 道问题")).tab_index(0)
                .h(25.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, p.text))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Replay 3 decisions", "重置 3 道问题")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }

    var column = kui_ui::div(ui).w_full().max_w(596.0).flex_col().gap(8.0)
        .child(status_row);

    // 2. Decision Card Dock (Folded or Expanded)
    if open_len > 0 {
        if st.folded {
            var wait_buf: u8[..48] = [];
            if ui.chinese {
                format(wait_buf, open_len, " 项决策等待回答");
            } else if open_len == 1 {
                wait_buf.append("1 decision waiting");
            } else {
                format(wait_buf, open_len, " decisions waiting");
            }
            let folded_bar = kui_ui::div(ui)
                .w_full().p(6.0).rounded(12.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_md()
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).ml(4.0).h(18.0).px_pad(6.0).rounded(5.0).bg(p.amber_soft).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待你拍板")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                )
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, wait_buf).text_size(12.5).text_color(p.text).truncate()))
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_show).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Show", "展开")).tab_index(0)
                        .h(25.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Show", "展开")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                );
            column = column.child(folded_bar);
        } else {
            let prompt = all_decs[open_indices[cur_pos]];
            let task_lbl: const u8[:] = if ui.chinese { prompt.task_zh } else { prompt.task };
            let q_lbl: const u8[:] = if ui.chinese { prompt.question_zh } else { prompt.question };
            let own_num = prompt.options.len + 1;

            var pager = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
            if open_len > 1 {
                var pg_buf: u8[..16] = [];
                format(pg_buf, cur_pos + 1, " / ", open_len);
                pager = pager
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_prev).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Previous decision", "上一题")).tab_index(0)
                            .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 12.0, p.muted))
                    )
                    .child(kui_ui::text_el(ui, pg_buf).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_next).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Next decision", "下一题")).tab_index(0)
                            .size(22.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted))
                    );
            }
            pager = pager.child(
                kui_ui::div(ui)
                    .id_u64(eid_later).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Later", "稍后")).tab_index(0)
                    .h(24.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Later", "稍后")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
            );

            var card_box = kui_ui::div(ui)
                .w_full().p(7.0).rounded(14.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().h(26.0).pl(5.0).pr(2.0).flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.amber_soft).flex_none().flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待你拍板")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                        )
                        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, task_lbl).text_size(12.0).text_color(p.muted).truncate()))
                        .child(pager)
                )
                .child(
                    kui_ui::div(ui).px_pad(6.0).pt(2.0)
                        .child(kui_ui::text_el(ui, q_lbl).text_size(13.5).font_medium().text_color(p.strong))
                );

            // Approval facts table
            if prompt.facts.len > 0 {
                var fcol = kui_ui::div(ui).w_full().px_pad(8.0).py_pad(5.0).rounded(8.0).bg(well_bg).flex_col().gap(3.0);
                for fi in 0..prompt.facts.len {
                    let ft = prompt.facts[fi];
                    let flbl: const u8[:] = if ui.chinese { ft.label_zh } else { ft.label };
                    let fval: const u8[:] = if ui.chinese { ft.value_zh } else { ft.value };
                    fcol = fcol.child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
                            .child(kui_ui::div(ui).w(72.0).flex_none().child(kui_ui::text_el(ui, flbl).text_size(12.0).text_color(p.muted).truncate()))
                            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, fval).text_size(12.0).text_color(p.ink).truncate()))
                    );
                }
                card_box = card_box.child(fcol);
            }

            // Options (Pick Wireframe Tiles vs Numbered Rows)
            if prompt.kind == DecisionKind.Pick {
                var grid = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(6.0);
                for oi in 0..prompt.options.len {
                    let opt = prompt.options[oi];
                    let oeid = kui_ui::eid_index(eid_opt_base, oi);
                    let is_hi = ui.is_hovered(oeid) || (oi == 0);
                    let ot: const u8[:] = if ui.chinese { opt.title_zh } else { opt.title };
                    let os: const u8[:] = if ui.chinese { opt.summary_zh } else { opt.summary };
                    var nbuf: u8[..4] = []; format(nbuf, oi + 1);

                    var prev_wrap = kui_ui::div(ui).relative().w_full().h(76.0).p(4.0).rounded(7.0).bg(well_bg).border_1().border_color(p.line)
                        .child(render_wireframe_preview(ui, opt.wireframe, p));
                    if opt.recommended {
                        prev_wrap = prev_wrap.child(
                            kui_ui::div(ui).absolute().top(5.0).right(5.0).h(17.0).px_pad(5.5).rounded(4.5)
                                .bg(card_bg).border_1().border_color(p.line_strong).flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Recommended", "推荐")).text_size(10.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        );
                    }

                    grid = grid.child(
                        kui_ui::div(ui)
                            .id_u64(oeid).role(kgpui::Role.Button).aria_label(ot).tab_index(0)
                            .flex_1().min_w(0.0).p(5.0).rounded(9.0)
                            .bg(if ui.is_hovered(oeid) { fill_bg } else { kgpui::transparent_black() }).hover_bg(fill_bg)
                            .border_1().border_color(if is_hi { p.line_strong } else { p.line })
                            .cursor_pointer().flex_col().gap(5.0)
                            .child(prev_wrap)
                            .child(
                                kui_ui::div(ui).w_full().px_pad(2.0).flex_row().items_start().gap(6.0)
                                    .child(
                                        kui_ui::div(ui).size(19.0).flex_none().rounded(5.0).bg(fill_bg).flex_row().items_center().justify_center()
                                            .child(kui_ui::text_el(ui, nbuf).text_size(10.5).font_medium().text_color(p.muted))
                                    )
                                    .child(
                                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                                            .child(kui_ui::text_el(ui, ot).text_size(12.0).font_medium().text_color(p.ink).truncate())
                                            .child(kui_ui::text_el(ui, os).text_size(11.0).text_color(p.muted).truncate())
                                    )
                            )
                    );
                }
                card_box = card_box.child(grid);
            } else {
                var rows = kui_ui::div(ui).w_full().flex_col().gap(2.0);
                for oi in 0..prompt.options.len {
                    let opt = prompt.options[oi];
                    let oeid = kui_ui::eid_index(eid_opt_base, oi);
                    let is_hi = ui.is_hovered(oeid) || (oi == 0);
                    let ot: const u8[:] = if ui.chinese { opt.title_zh } else { opt.title };
                    let os: const u8[:] = if ui.chinese { opt.summary_zh } else { opt.summary };
                    var nbuf: u8[..4] = []; format(nbuf, oi + 1);

                    var row = kui_ui::div(ui)
                        .id_u64(oeid).role(kgpui::Role.Button).aria_label(ot).tab_index(0)
                        .w_full().min_h(36.0).pl(6.0).pr(8.0).py_pad(4.0).rounded(8.0)
                        .bg(if ui.is_hovered(oeid) { fill_bg } else { kgpui::transparent_black() }).hover_bg(fill_bg)
                        .border_1().border_color(if is_hi { p.line } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().gap(9.0)
                        .child(
                            kui_ui::div(ui).size(21.0).flex_none().rounded(5.5).bg(if is_hi { card_bg } else { fill_bg })
                                .when(is_hi) { it.border_1().border_color(p.line) }
                                .flex_row().items_center().justify_center()
                                .child(kui_ui::text_el(ui, nbuf).text_size(11.5).font_medium().text_color(if is_hi { p.ink } else { p.muted }))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                .child(kui_ui::text_el(ui, ot).text_size(12.5).font_medium().text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, os).text_size(11.5).text_color(p.muted).truncate())
                        );
                    if opt.recommended {
                        row = row.child(
                            kui_ui::div(ui).h(18.0).px_pad(6.0).flex_none().rounded(5.0).bg(if is_hi { card_bg } else { fill_bg })
                                .when(is_hi) { it.border_1().border_color(p.line) }
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Recommended", "推荐")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
                        );
                    }
                    rows = rows.child(row);
                }
                card_box = card_box.child(rows);
            }

            // Inline "Other — type your own…" custom instruction row
            var own_nbuf: u8[..4] = []; format(own_nbuf, own_num);
            let own_row = kui_ui::div(ui)
                .w_full().min_h(32.0).px_pad(6.0).py_pad(3.0).rounded(8.0).bg(well_bg)
                .flex_row().items_center().gap(9.0)
                .child(
                    kui_ui::div(ui).size(21.0).flex_none().rounded(5.5).bg(fill_bg).flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, own_nbuf).text_size(11.5).font_medium().text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Other — type your own…", "其他 — 输入你自己的指令…")).text_size(12.0).text_color(p.muted).truncate())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(eid_own_send).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send custom answer", "发送自定义回答")).tab_index(0)
                        .size(22.0).flex_none().rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 12.0, p.ink))
                );
            card_box = card_box.child(own_row);
            column = column.child(card_box);
        }
    }

    // 3. Docked Chat Composer Chrome
    let mode_lbl = if st.composer_mode_idx == 1 {
        kui::tr(ui, "Auto-edit safe", "安全变更自动执行")
    } else if st.composer_mode_idx == 2 {
        kui::tr(ui, "Plan only", "仅生成计划")
    } else {
        kui::tr(ui, "Ask before acting", "操作前询问")
    };
    let mode_icon = if st.composer_mode_idx == 1 {
        kui::ProIcon.Bolt
    } else if st.composer_mode_idx == 2 {
        kui::ProIcon.List
    } else {
        kui::ProIcon.Shield
    };

    let model_lbl: const u8[:] = if st.composer_model_idx == 1 {
        "GPT-6 Sol"
    } else if st.composer_model_idx == 2 {
        "Gemini 3.1 Pro"
    } else {
        "Sonnet 5.5"
    };
    let model_brand = if st.composer_model_idx == 1 {
        kui::BrandMark.OpenAi
    } else if st.composer_model_idx == 2 {
        kui::BrandMark.Gemini
    } else {
        kui::BrandMark.Claude
    };

    let composer = kui_ui::div(ui)
        .w_full().p(11.0).rounded(15.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_md()
        .flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).w_full().px_pad(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Ask a follow-up or steer the running agents…", "继续追问或向运行中的智能体发送新指令…")).text_size(12.5).text_color(p.faint).truncate())
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(
                            kui_ui::div(ui).size(26.0).rounded(7.0).flex_none().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_mode_trig).role(kgpui::Role.Button).aria_label(mode_lbl).expanded(st.mode_menu_open).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(7.0).bg(if st.mode_menu_open { fill_bg } else { well_bg }).hover_bg(fill_bg)
                                .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                                .child(kui::pro_icon(ui, mode_icon, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, mode_lbl).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                                .child(kui::pro_icon(ui, if st.mode_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_model_trig).role(kgpui::Role.Button).aria_label(model_lbl).expanded(st.model_menu_open).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(7.0).bg(if st.model_menu_open { fill_bg } else { kgpui::transparent_black() }).hover_bg(fill_bg)
                                .cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                                .child(kui::brand_mark_el(ui, model_brand, 13.0, p.ink))
                                .child(kui_ui::text_el(ui, model_lbl).text_size(11.5).text_color(p.ink).whitespace_nowrap())
                                .child(kui::pro_icon(ui, if st.model_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.muted))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_comp_send).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send message", "发送消息")).tab_index(0)
                                .size(26.0).rounded(7.0).bg(p.primary).cursor_pointer().flex_none().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.5, p.on_primary))
                        )
                )
        );

    column = column.child(composer);

    var stage = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Agent decision card docked above composer", "停靠于输入框上方的智能体结构化提问卡"))
        .relative()
        .w_full()
        .max_w(596.0)
        .flex_col()
        .child(column);

    // Mode Dropdown Popover
    if st.mode_menu_open {
        var menu = kui_ui::div(ui).w(196.0).p(4.0).rounded(10.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(2.0);
        for mi in 0..3 {
            let sel = mi == st.composer_mode_idx;
            let ml = if mi == 1 { kui::tr(ui, "Auto-edit safe", "安全变更自动执行") } else if mi == 2 { kui::tr(ui, "Plan only", "仅生成计划") } else { kui::tr(ui, "Ask before acting", "操作前询问") };
            let mic = if mi == 1 { kui::ProIcon.Bolt } else if mi == 2 { kui::ProIcon.List } else { kui::ProIcon.Shield };
            var item = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(eid_mode_base, mi)).role(kgpui::Role.MenuItem).aria_label(ml).tab_index(0)
                .w_full().h(27.0).px_pad(8.0).rounded(6.0).bg(if sel { fill_bg } else { kgpui::transparent_black() }).hover_bg(fill_bg).cursor_pointer()
                .flex_row().items_center().gap(7.0)
                .child(kui::pro_icon(ui, mic, 13.0, if sel { p.ink } else { p.muted }))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, ml).text_size(12.0).text_color(if sel { p.strong } else { p.text }).truncate()));
            if sel { item = item.child(kui::pro_svg(ui, SVG_CHECK_SM, 13.0, 16.0, p.primary)); }
            menu = menu.child(item);
        }
        stage = stage.child(kui_ui::div(ui).absolute().bottom(44.0).left(36.0).z_index(20).child(menu));
    }

    // Model Dropdown Popover
    if st.model_menu_open {
        var menu = kui_ui::div(ui).w(180.0).p(4.0).rounded(10.0).bg(card_bg).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(2.0);
        for mi in 0..3 {
            let sel = mi == st.composer_model_idx;
            let ml: const u8[:] = if mi == 1 { "GPT-6 Sol" } else if mi == 2 { "Gemini 3.1 Pro" } else { "Sonnet 5.5" };
            let mb = if mi == 1 { kui::BrandMark.OpenAi } else if mi == 2 { kui::BrandMark.Gemini } else { kui::BrandMark.Claude };
            var item = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(eid_model_base, mi)).role(kgpui::Role.MenuItem).aria_label(ml).tab_index(0)
                .w_full().h(27.0).px_pad(8.0).rounded(6.0).bg(if sel { fill_bg } else { kgpui::transparent_black() }).hover_bg(fill_bg).cursor_pointer()
                .flex_row().items_center().gap(7.0)
                .child(kui::brand_mark_el(ui, mb, 13.0, p.ink))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, ml).text_size(12.0).text_color(if sel { p.strong } else { p.text }).truncate()));
            if sel { item = item.child(kui::pro_svg(ui, SVG_CHECK_SM, 13.0, 16.0, p.primary)); }
            menu = menu.child(item);
        }
        stage = stage.child(kui_ui::div(ui).absolute().bottom(44.0).right(38.0).z_index(20).child(menu));
    }

    // Confirmation toast pill
    if st.toast_code > 0 {
        let tmsg: const u8[:] = if st.toast_code == 100 {
            kui::tr(ui, "Message sent to orchestrator", "已向编排智能体发送消息")
        } else if st.toast_code == 99 {
            kui::tr(ui, "Sent custom instruction", "已发送自定义指令")
        } else if st.toast_code == 21 {
            kui::tr(ui, "Approved release", "已批准发布")
        } else if st.toast_code == 22 {
            kui::tr(ui, "Declined release", "已暂缓发布")
        } else {
            kui::tr(ui, "Answered · advancing queue", "已拍板 · 正在推进下一项")
        };
        stage = stage.child(
            kui_ui::div(ui).mt(6.0).flex_row().justify_center()
                .child(kui::pro_toast_banner(ui, tmsg, p.green))
        );
    }

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .bg(p.page)
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(stage)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("decision-card-demo-state");
    var st = new("decision-card-demo");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        st.resolved_mask = v & 7;
        st.cursor = (v >> 3) & 3;
        st.folded = ((v >> 5) & 1) != 0;
        st.mode_menu_open = ((v >> 6) & 1) != 0;
        st.composer_mode_idx = (v >> 7) & 3;
        st.model_menu_open = ((v >> 9) & 1) != 0;
        st.composer_model_idx = (v >> 10) & 3;
        st.toast_code = (v >> 12) & 127;
        st.step_serial = (v >> 19) & 31;
    }
    let el = render(st, ui);
    {
        let w .= ui.state_of(sid);
        w.int_val = (st.resolved_mask & 7)
            | ((st.cursor & 3) << 3)
            | (if st.folded { 1 << 5 } else { 0 })
            | (if st.mode_menu_open { 1 << 6 } else { 0 })
            | ((st.composer_mode_idx & 3) << 7)
            | (if st.model_menu_open { 1 << 9 } else { 0 })
            | ((st.composer_model_idx & 3) << 10)
            | ((st.toast_code & 127) << 12)
            | ((st.step_serial & 31) << 19);
    }
    el
}
