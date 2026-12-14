// ReasoningSummary — Compact multi-model reasoning breakdown card with PathBuilder cognitive bar,
// 4-bar effort meters, cross-linked kind filtering, expandable model telemetry, and collapsible Sources / Steps drawers.
// Source-level 1:1 port of KUI registry/src/components/reasoning_summary.rs.

namespace kui_reasoning_summary;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let CARD_MAX_W: f32 = 432.0;
let BAR_W: f32 = 396.0;
let BAR_H: f32 = 7.0;

enum ReasonKind {
    Search,
    Read,
    Plan,
    Verify,
}

struct ReasonStep {
    id: const u8[:],
    kind: ReasonKind,
    label: const u8[:],
    label_zh: const u8[:],
    model_idx: i64,
    ms: i64,
    running: bool,
}

struct ReasonModel {
    id: const u8[:],
    name: const u8[:],
    icon: const u8[:],
    provider: const u8[:],
    effort_bars: i64,
    role: const u8[:],
    role_zh: const u8[:],
    in_tok: i64,
    out_tok: i64,
    cost_milli: i64,
    note: const u8[:],
    note_zh: const u8[:],
    dom_kind: ReasonKind,
}

struct ReasonSource {
    name: const u8[:],
    icon: const u8[:],
    detail: const u8[:],
    detail_zh: const u8[:],
}

fn kind_index(k: ReasonKind) -> i64 {
    match k {
        Search => 0,
        Read => 1,
        Plan => 2,
        Verify => 3,
    }
}

fn kind_from_index(i: i64) -> ReasonKind {
    if i == 0 { return ReasonKind.Search; }
    if i == 1 { return ReasonKind.Read; }
    if i == 2 { return ReasonKind.Plan; }
    ReasonKind.Verify
}

fn kind_label(ui: kui_ui::Ui&, k: ReasonKind) -> const u8[:] {
    match k {
        Search => kui::tr(ui, "Search", "检索"),
        Read => kui::tr(ui, "Read", "阅读分析"),
        Plan => kui::tr(ui, "Plan", "方案规划"),
        Verify => kui::tr(ui, "Verify", "沙箱验证"),
    }
}

fn kind_icon(k: ReasonKind) -> kui::ProIcon {
    match k {
        Search => kui::ProIcon.Search,
        Read => kui::ProIcon.PageDoc,
        Plan => kui::ProIcon.Code,
        Verify => kui::ProIcon.Shield,
    }
}

fn kind_color(k: ReasonKind, p: kui::ProPalette) -> kgpui::Hsla {
    match k {
        Search => p.red,
        Read => p.amber,
        Plan => p.blue,
        Verify => p.green,
    }
}

fn effort_label(ui: kui_ui::Ui&, bars: i64) -> const u8[:] {
    if bars <= 1 { return kui::tr(ui, "low effort", "低推理强度"); }
    if bars == 2 { return kui::tr(ui, "medium effort", "中推理强度"); }
    if bars == 3 { return kui::tr(ui, "high effort", "高推理强度"); }
    kui::tr(ui, "max effort", "最高推理强度")
}

fn fmt_secs_ms(ms: i64) -> u8[..16] {
    let tenths = (ms + 50) / 100;
    var out: u8[..16] = [];
    out.append(str(tenths / 10));
    out.append(".");
    out.append(str(tenths % 10));
    out.append("s");
    out
}

fn fmt_tok(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n >= 1000 {
        let tenths = (n + 50) / 100;
        out.append(str(tenths / 10));
        out.append(".");
        out.append(str(tenths % 10));
        out.append("k");
        return out;
    }
    out.append(str(n));
    out
}

fn fmt_usd3(milli: i64) -> u8[..16] {
    let d = milli / 1000;
    let m = milli % 1000;
    var out: u8[..16] = [];
    out.append("$");
    out.append(str(d));
    out.append(".");
    if m < 100 { out.append("0"); }
    if m < 10 { out.append("0"); }
    out.append(str(m));
    out
}

fn default_steps() -> ReasonStep[..5] {
    var list: ReasonStep[..5] = [];
    list.push(ReasonStep {
        id: "s1", kind: ReasonKind.Search,
        label: "Searched API docs & GitHub issues for 429 limits",
        label_zh: "检索 API 文档与 GitHub Issue 中的 429 限流规则",
        model_idx: 0, ms: 1800, running: false,
    });
    list.push(ReasonStep {
        id: "s2", kind: ReasonKind.Search,
        label: "Queried Linear tickets for burst incidents",
        label_zh: "检索 Linear 工单中的突发限流故障单",
        model_idx: 0, ms: 1400, running: false,
    });
    list.push(ReasonStep {
        id: "s3", kind: ReasonKind.Read,
        label: "Compared token bucket headers across three tiers",
        label_zh: "对比三档套餐的令牌桶响应头与窗口策略",
        model_idx: 1, ms: 2100, running: false,
    });
    list.push(ReasonStep {
        id: "s4", kind: ReasonKind.Plan,
        label: "Designed adaptive backoff & queue jitter policy",
        label_zh: "设计自适应指数退避与队列抖动调度策略",
        model_idx: 2, ms: 2300, running: false,
    });
    list.push(ReasonStep {
        id: "s5", kind: ReasonKind.Verify,
        label: "Verifying retry schedule against sandbox burst",
        label_zh: "在沙箱突发流量下验证重试退避曲线",
        model_idx: 2, ms: 1900, running: true,
    });
    list
}

fn default_models() -> ReasonModel[..3] {
    var list: ReasonModel[..3] = [];
    list.push(ReasonModel {
        id: "opus", name: "Claude Opus 4.6", icon: "claude", provider: "Anthropic",
        effort_bars: 2, role: "Researching", role_zh: "检索取证",
        in_tok: 18400, out_tok: 1920, cost_milli: 86,
        note: "Picked for fast parallel synthesis across docs and issue threads.",
        note_zh: "负责跨文档与工单仓库的高并发证据归纳。",
        dom_kind: ReasonKind.Search,
    });
    list.push(ReasonModel {
        id: "grok", name: "Grok 3", icon: "xai", provider: "xAI",
        effort_bars: 3, role: "Analyzing", role_zh: "对比分析",
        in_tok: 12800, out_tok: 2450, cost_milli: 64,
        note: "Cross-checked rate-limit reset headers against live traces.",
        note_zh: "交叉核验限流重置响应头与线上调用日志。",
        dom_kind: ReasonKind.Read,
    });
    list.push(ReasonModel {
        id: "gpt", name: "GPT-5", icon: "openai", provider: "OpenAI",
        effort_bars: 4, role: "Planning & verifying", role_zh: "规划与验证",
        in_tok: 24100, out_tok: 4680, cost_milli: 142,
        note: "Extended thinking pass to prove zero starvation under burst load.",
        note_zh: "启用深度推理证明突发负载下无队列饥饿。",
        dom_kind: ReasonKind.Plan,
    });
    list
}

fn default_sources() -> ReasonSource[..4] {
    var list: ReasonSource[..4] = [];
    list.push(ReasonSource { name: "GitHub", icon: "github", detail: "11 issues · 3 PRs", detail_zh: "11 个 Issue · 3 个 PR" });
    list.push(ReasonSource { name: "Notion", icon: "notion", detail: "API rate limits", detail_zh: "API 速率限制规范" });
    list.push(ReasonSource { name: "Linear", icon: "linear", detail: "6 incident tickets", detail_zh: "6 张故障复盘工单" });
    list.push(ReasonSource { name: "Figma", icon: "figma", detail: "Quota warning banner", detail_zh: "配额预警横幅稿" });
    list
}

fn render_reasoning_summary(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();

    let steps = default_steps();
    let models = default_models();
    let sources = default_sources();
    let source_count: i64 = 24;
    let estimate_ms: i64 = 11400;

    // State layout:
    // st.int_val = expanded_model (-1 = none, 0..2)
    // st.float_val as i64 = active_kind_filter (-1 = none, 0..3)
    // st.float_val2 as i64 = open_drawer (0 = none, 1 = sources, 2 = steps)
    // st.bool_val = is_live (starts true)
    // st.clock.start_secs = boot_t
    var expanded_model: i64 = -1;
    var filter_kind: i64 = -1;
    var open_drawer: i64 = 0;
    var is_live = true;
    var boot_t: f64 = now_t;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.float_val = -1.0;
            st.float_val2 = 0.0;
            st.bool_val = true;
            st.clock.start_secs = now_t;
        }
        expanded_model = st.int_val;
        filter_kind = st.float_val as i64;
        open_drawer = st.float_val2 as i64;
        is_live = st.bool_val;
        boot_t = st.clock.start_secs;
    }

    // Handle clicks
    let live_eid = kui_ui::eid_child(base_eid, "live-toggle");
    if ui.was_clicked(live_eid) { is_live = !is_live; }

    for k in 0..4 {
        let keid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "kind"), k);
        if ui.was_clicked(keid) {
            filter_kind = if filter_kind == k { -1 } else { k };
            expanded_model = -1;
        }
    }
    for m in 0..3 {
        let meid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "mdl"), m);
        if ui.was_clicked(meid) {
            expanded_model = if expanded_model == m { -1 } else { m };
            filter_kind = -1;
        }
    }
    let src_eid = kui_ui::eid_child(base_eid, "src-btn");
    let stp_eid = kui_ui::eid_child(base_eid, "steps-btn");
    if ui.was_clicked(src_eid) { open_drawer = if open_drawer == 1 { 0 } else { 1 }; }
    if ui.was_clicked(stp_eid) { open_drawer = if open_drawer == 2 { 0 } else { 2 }; }

    if is_live && !rm {
        ui.request_animation_frame();
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = expanded_model;
        st.float_val = filter_kind;
        st.float_val2 = open_drawer;
        st.bool_val = is_live;
        st.clock.start_secs = boot_t;
    }

    let elapsed_s = (now_t - boot_t) as f32;
    var live_bonus_ms: i64 = 0;
    if is_live && !rm {
        let cyc = ((elapsed_s * 1000.0) as i64) % 3200;
        live_bonus_ms = if cyc < 1800 { cyc } else { 1800 };
    }

    var step_ms: i64[5] = [1800, 1400, 2100, 2300, 1900];
    var total_ms: i64 = 0;
    for i in 0..5 {
        let ms = if steps[i].running && is_live { steps[i].ms + live_bonus_ms } else { steps[i].ms };
        step_ms[i] = ms;
        total_ms += ms;
    }
    if total_ms < 1 { total_ms = 1; }
    var bar_denom_ms = total_ms;
    if is_live && estimate_ms > bar_denom_ms { bar_denom_ms = estimate_ms; }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.panel };
    let card_border = if p.dark { kui_ui::rgba(0xffffff17) } else { kui_ui::rgba(0x00000010) };

    // Header
    var head_status = kui_ui::div(ui)
        .id_u64(live_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .cursor_pointer()
        .flex_row().items_center().gap(6.0);
    if is_live {
        head_status = head_status.child(kui_ui::text_el(ui, kui::tr(ui, "Reasoning…", "正在深度推理…")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap());
    } else {
        var done_lbl: u8[..48] = [];
        if ui.chinese {
            done_lbl.append("推理完成 · 共耗时 ");
            done_lbl.append(fmt_secs_ms(total_ms));
        } else {
            done_lbl.append("Reasoned for ");
            done_lbl.append(fmt_secs_ms(total_ms));
        }
        head_status = head_status
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green))
            .child(kui_ui::text_el(ui, done_lbl).text_size(13.0).text_color(p.text).whitespace_nowrap());
    }

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui::pro_agent_avatar(ui, "claude", 18.0))
                .child(head_status)
        )
        .child(kui_ui::text_el(ui, fmt_secs_ms(total_ms)).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none());

    // Multi-segment cognitive bar via PathBuilder
    var bar_dl = kui_ui::DrawList { .. };
    let denom_f: f32 = bar_denom_ms;
    let gap_px: f32 = 2.0;
    let avail_w = BAR_W - 5.0 * gap_px;
    let sweep_raw = elapsed_s / 1.55;
    let sweep_phase = sweep_raw - (sweep_raw as i64);

    var cur_x: f32 = 0.0;
    for i in 0..5 {
        let s = steps[i];
        let sm_f: f32 = step_ms[i];
        var sw = (sm_f / denom_f) * avail_w;
        if sw < 4.0 { sw = 4.0; }
        let lit = if filter_kind >= 0 {
            kind_index(s.kind) == filter_kind
        } else if expanded_model >= 0 {
            s.model_idx == expanded_model
        } else {
            true
        };
        let kc = kind_color(s.kind, p);
        var seg_pb = kui_ui::PathBuilder { .. };
        seg_pb.add_rounded_rect(cur_x, 0.0, sw, BAR_H, 2.0, 2.0);
        seg_pb.fill_into(bar_dl, kc.opacity(if lit { 1.0 } else { 0.25 }));

        if s.running && is_live && !rm && sw > 6.0 {
            var band = sw * 0.45;
            if band < 8.0 { band = 8.0; }
            if band > 34.0 { band = 34.0; }
            let bx = -band + sweep_phase * (sw + band * 1.3);
            let cl_l = if bx > 0.0 { bx } else { 0.0 };
            let cl_r = if bx + band < sw { bx + band } else { sw };
            if cl_r > cl_l + 0.5 {
                var sh = kui_ui::PathBuilder { .. };
                sh.add_rounded_rect(cur_x + cl_l, 0.0, cl_r - cl_l, BAR_H, 2.0, 2.0);
                sh.fill_into(bar_dl, kui_ui::rgba(0xffffff7a));
            }
        }
        cur_x += sw + gap_px;
    }
    if bar_denom_ms > total_ms && cur_x < BAR_W - 4.0 {
        let rest_c = if p.dark { kui_ui::rgba(0xffffff10) } else { kui_ui::rgba(0x0000000c) };
        var rest_pb = kui_ui::PathBuilder { .. };
        rest_pb.add_rounded_rect(cur_x, 0.0, BAR_W - cur_x, BAR_H, 2.0, 2.0);
        rest_pb.fill_into(bar_dl, rest_c);
    }

    let seg_bar = kui_ui::canvas_el(ui, BAR_W, BAR_H, bar_dl.vertices);

    // 2x2 Kind pills grid
    var kind_sums: i64[4] = [0, 0, 0, 0];
    for i in 0..5 {
        let ki = kind_index(steps[i].kind);
        kind_sums[ki] += step_ms[i];
    }

    var kinds_grid = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    for row_i in 0..2 {
        var row_el = kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0);
        for col_i in 0..2 {
            let ki = row_i * 2 + col_i;
            let k = kind_from_index(ki);
            let kc = kind_color(k, p);
            var lit = true;
            if filter_kind >= 0 {
                lit = filter_kind == ki;
            } else if expanded_model >= 0 {
                lit = false;
                for si in 0..5 {
                    if kind_index(steps[si].kind) == ki && steps[si].model_idx == expanded_model { lit = true; }
                }
            }
            let keid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "kind"), ki);
            let pill = kui_ui::div(ui)
                .id_u64(keid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_1()
                .h(28.0)
                .px_pad(6.0)
                .rounded(6.0)
                .bg(if filter_kind == ki { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.chip)
                .opacity(if lit { 1.0 } else { 0.40 })
                .cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(20.0).flex_none().rounded(5.0).bg(kc.opacity(0.13))
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kind_icon(k), 12.0, kc))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                        .child(kui_ui::text_el(ui, kind_label(ui, k)).text_size(12.5).text_color(p.text).truncate())
                )
                .child(kui_ui::text_el(ui, fmt_secs_ms(kind_sums[ki])).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap().flex_none());
            row_el = row_el.child(pill);
        }
        kinds_grid = kinds_grid.child(row_el);
    }

    let top_block = kui_ui::div(ui)
        .w_full().px_pad(16.0).py_pad(14.0)
        .flex_col().gap(11.0)
        .child(header)
        .child(seg_bar)
        .child(kinds_grid);

    // Participating models block
    var models_block = kui_ui::div(ui)
        .w_full().px_pad(12.0).py_pad(8.0)
        .border_t_1().border_color(p.line)
        .flex_col().gap(2.0);

    for m_i in 0..3 {
        let mdl = models[m_i];
        var m_ms: i64 = 0;
        var lit = true;
        if expanded_model >= 0 {
            lit = expanded_model == m_i;
        } else if filter_kind >= 0 {
            lit = false;
        }
        for si in 0..5 {
            if steps[si].model_idx == m_i {
                m_ms += step_ms[si];
                if filter_kind >= 0 && kind_index(steps[si].kind) == filter_kind { lit = true; }
            }
        }

        let dom_col = kind_color(mdl.dom_kind, p);
        let is_exp = expanded_model == m_i;

        // 4-bar effort meter
        var effort_el = kui_ui::div(ui).h(9.0).px_pad(2.0).flex_none().flex_row().items_end().gap(1.5);
        let heights: f32[4] = [3.5, 5.2, 7.0, 9.0];
        for bi in 0..4 {
            let on = bi < mdl.effort_bars;
            effort_el = effort_el.child(
                kui_ui::div(ui).w(2.5).h(heights[bi]).rounded(0.8)
                    .bg(if on { dom_col } else { p.strong.opacity(0.14) })
            );
        }

        let meid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "mdl"), m_i);
        let mdl_row = kui_ui::div(ui)
            .id_u64(meid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full().min_h(32.0).px_pad(6.0).rounded(6.0)
            .bg(if is_exp { p.chip } else { kgpui::transparent_black() })
            .hover_bg(p.chip)
            .opacity(if lit { 1.0 } else { 0.38 })
            .cursor_pointer()
            .flex_row().items_center().gap(8.0)
            .child(kui::pro_app_tile(ui, mdl.icon, 22.0))
            .child(kui_ui::text_el(ui, mdl.name).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
            .child(effort_el)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, kui::tr(ui, mdl.role, mdl.role_zh)).text_size(12.0).text_color(p.muted).truncate())
            )
            .child(
                kui_ui::div(ui).min_w(34.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, fmt_secs_ms(m_ms)).text_size(12.5).text_color(p.ink).whitespace_nowrap())
            );
        models_block = models_block.child(mdl_row);

        if is_exp {
            // Per-model mini colored breakdown bar + telemetry
            var mini_dl = kui_ui::DrawList { .. };
            let mw: f32 = 340.0;
            var mx: f32 = 0.0;
            let m_ms_f: f32 = if m_ms > 0 { m_ms } else { 1 };
            for si in 0..5 {
                if steps[si].model_idx == m_i {
                    let sms_f: f32 = step_ms[si];
                    var sw = (sms_f / m_ms_f) * mw - 2.0;
                    if sw < 8.0 { sw = 8.0; }
                    var mp = kui_ui::PathBuilder { .. };
                    mp.add_rounded_rect(mx, 0.0, sw, 4.0, 2.0, 2.0);
                    mp.fill_into(mini_dl, kind_color(steps[si].kind, p));
                    mx += sw + 2.0;
                }
            }

            var meta: u8[..120] = [];
            meta.append(mdl.provider);
            meta.append(" · ");
            meta.append(effort_label(ui, mdl.effort_bars));
            meta.append(" · ");
            if ui.chinese {
                meta.append("输入 ");
                meta.append(fmt_tok(mdl.in_tok));
                meta.append(" · 输出 ");
                meta.append(fmt_tok(mdl.out_tok));
            } else {
                meta.append(fmt_tok(mdl.in_tok));
                meta.append(" in · ");
                meta.append(fmt_tok(mdl.out_tok));
                meta.append(" out");
            }
            meta.append(" · ");
            meta.append(fmt_usd3(mdl.cost_milli));

            models_block = models_block.child(
                kui_ui::div(ui).w_full().pl(34.0).pr(6.0).pt(4.0).pb(8.0).flex_col().gap(5.0)
                    .child(kui_ui::canvas_el(ui, mw, 4.0, mini_dl.vertices))
                    .child(kui_ui::text_el(ui, meta).text_size(11.5).text_color(p.text))
                    .child(kui_ui::text_el(ui, kui::tr(ui, mdl.note, mdl.note_zh)).text_size(11.5).text_color(p.muted))
            );
        }
    }

    // Footer: stacked source icons + "Searched 24 sources" button on left, "5 steps" button on right
    var icon_stack = kui_ui::div(ui).flex_row().items_center().gap(3.0);
    for i in 0..sources.len {
        icon_stack = icon_stack.child(kui::pro_app_tile(ui, sources[i].icon, 18.0));
    }

    var src_lbl: u8[..40] = [];
    if ui.chinese {
        src_lbl.append("已检索 ");
        src_lbl.append(str(source_count));
        src_lbl.append(" 个来源");
    } else {
        src_lbl.append("Searched ");
        src_lbl.append(str(source_count));
        src_lbl.append(" sources");
    }

    var stp_lbl: u8[..24] = [];
    stp_lbl.append(str(steps.len));
    stp_lbl.append(kui::tr(ui, " steps", " 步"));

    let src_btn = kui_ui::div(ui)
        .id_u64(src_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0).px_pad(6.0).rounded(6.0)
        .bg(if open_drawer == 1 { p.chip } else { kgpui::transparent_black() })
        .hover_bg(p.chip)
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(8.0)
        .child(icon_stack)
        .child(kui_ui::text_el(ui, src_lbl).text_size(12.5).font_medium().text_color(if open_drawer == 1 { p.ink } else { p.text }).whitespace_nowrap());

    let steps_btn = kui_ui::div(ui)
        .id_u64(stp_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0).px_pad(7.0).rounded(6.0)
        .bg(if open_drawer == 2 { p.chip } else { kgpui::transparent_black() })
        .hover_bg(p.chip)
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.List, 14.0, if open_drawer == 2 { p.ink } else { p.muted }))
        .child(kui_ui::text_el(ui, stp_lbl).text_size(12.0).text_color(if open_drawer == 2 { p.ink } else { p.muted }).whitespace_nowrap());

    let footer_block = kui_ui::div(ui)
        .w_full().px_pad(12.0).py_pad(9.0)
        .border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(10.0)
        .child(src_btn)
        .child(steps_btn);

    var card = kui_ui::div(ui)
        .w_full().max_w(CARD_MAX_W).rounded(12.0)
        .bg(card_bg).border_1().border_color(card_border)
        .overflow_hidden()
        .flex_col()
        .child(top_block)
        .child(models_block)
        .child(footer_block);

    if open_drawer == 1 {
        var src_col = kui_ui::div(ui).w_full().px_pad(14.0).pt(6.0).pb(10.0)
            .border_t_1().border_color(p.line).flex_col().gap(2.0);
        for i in 0..sources.len {
            let s = sources[i];
            src_col = src_col.child(
                kui_ui::div(ui).w_full().h(30.0).px_pad(2.0).flex_row().items_center().gap(8.0)
                    .child(kui::pro_app_tile(ui, s.icon, 20.0))
                    .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, s.name).text_size(12.0).text_color(p.ink).truncate()))
                    .child(kui_ui::text_el(ui, kui::tr(ui, s.detail, s.detail_zh)).text_size(12.0).text_color(p.muted).whitespace_nowrap().flex_none())
            );
        }
        let extra = source_count - sources.len;
        var more_s: u8[..40] = [];
        if ui.chinese {
            more_s.append("+ 其余 ");
            more_s.append(str(extra));
            more_s.append(" 个来源");
        } else {
            more_s.append("+ ");
            more_s.append(str(extra));
            more_s.append(" more sources");
        }
        src_col = src_col.child(
            kui_ui::div(ui).h(24.0).pl(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, more_s).text_size(12.0).text_color(p.muted))
        );
        card = card.child(src_col);
    } else if open_drawer == 2 {
        var stp_col = kui_ui::div(ui).w_full().px_pad(14.0).pt(6.0).pb(10.0)
            .border_t_1().border_color(p.line).flex_col().gap(2.0);
        for i in 0..5 {
            let s = steps[i];
            let kc = kind_color(s.kind, p);
            let s_run = s.running && is_live;
            var r_el = kui_ui::div(ui).w_full().h(30.0).px_pad(2.0).flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(20.0).flex_none().rounded(5.0).bg(kc.opacity(0.13))
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kind_icon(s.kind), 12.0, kc))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                        .child(kui_ui::text_el(ui, kui::tr(ui, s.label, s.label_zh)).text_size(12.0).text_color(if s_run { p.strong } else { p.ink }).truncate())
                );
            if !s_run {
                r_el = r_el.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green));
            }
            r_el = r_el.child(
                kui_ui::div(ui).min_w(34.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, fmt_secs_ms(step_ms[i])).text_size(12.0).text_color(if s_run { p.ink } else { p.muted }).whitespace_nowrap())
            );
            stp_col = stp_col.child(r_el);
        }
        card = card.child(stp_col);
    }

    kui_ui::div(ui)
        .w_full()
        .py_pad(12.0)
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_reasoning_summary(ui, "reasoning-summary-demo")
}
