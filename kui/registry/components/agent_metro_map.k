// AgentMetroMap — Multi-agent transit metro map with 45-degree rails, interchange hubs, and train chips.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_metro_map.rs.

namespace kui_agent_metro_map;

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

enum MetroLabelSide {
    Below,
    Above,
}

enum MetroStationStatus {
    Normal,
    Waiting,
    Failed,
}

enum MetroLineStatus {
    Idle,
    Running,
    Done,
}

enum AgentMetroMapEvent {
    StationSelected,
    LineSelected,
    StationApproved,
}

enum MetroModalTarget {
    None,
    Station,
    Line,
}

enum MetroHoverFocus {
    None,
    Station,
    Line,
}

struct MetroStation {
    id: const u8[:] = "",
    label: const u8[:] = "",
    col: i64 = 0,
    row: i64 = 0,
    label_side: MetroLabelSide = MetroLabelSide.Below,
    status: MetroStationStatus = MetroStationStatus.Normal,
    detail: const u8[:] = "",
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
    duration: const u8[:] = "",
}

struct MetroLine {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "",
    stop_count: i64 = 0,
    stops: i64[8] = [-1, -1, -1, -1, -1, -1, -1, -1],
    at_pos: i64 = 0,
    status: MetroLineStatus = MetroLineStatus.Running,
}

struct LineRenderData {
    line_idx: i64 = 0,
    train_pos: f32 = 0.0,
    status: MetroLineStatus = MetroLineStatus.Running,
    vis: f32 = 1.0,
}

root struct AgentMetroMap {
    id_str: const u8[:] = "agent-metro-map",
    title: const u8[:] = "",
    stations: MetroStation[>..] = [],
    lines: MetroLine[>..] = [],
    step_count: i64 = 0,
    signoff_state: i64 = 0, // 0=Waiting, 1=Approved, 2=Rejected
    modal_kind: MetroModalTarget = MetroModalTarget.None,
    modal_idx: i64 = -1,
    hover_kind: MetroHoverFocus = MetroHoverFocus.None,
    hover_idx: i64 = -1,
    toast_kind: i64 = 0, // 0=none, 1=Approved, 2=Rejected
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn line_status_label(ui: const kui_ui::Ui&, s: MetroLineStatus) -> const u8[:] {
    match s {
        Idle => kui::tr(ui, "Idle", "待发车"),
        Running => kui::tr(ui, "Running", "运行中"),
        Done => kui::tr(ui, "Done", "已抵达"),
    }
}

fn tr_station_label(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "question" { return kui::tr(ui, "Question", "问题定位"); }
    if id == "search" { return kui::tr(ui, "Search", "代码检索"); }
    if id == "docs" { return kui::tr(ui, "Read docs", "查阅文档"); }
    if id == "brief" { return kui::tr(ui, "Brief", "发版简报"); }
    if id == "split" { return kui::tr(ui, "Split work", "任务拆解"); }
    if id == "branch" { return kui::tr(ui, "Branch", "创建分支"); }
    if id == "fix" { return kui::tr(ui, "Write fix", "编写修复"); }
    if id == "tests" { return kui::tr(ui, "Tests", "单元测试"); }
    if id == "track" { return kui::tr(ui, "Track", "进度同步"); }
    if id == "notes" { return kui::tr(ui, "Draft notes", "起草日志"); }
    if id == "shots" { return kui::tr(ui, "Screenshots", "更新截图"); }
    if id == "proof" { return kui::tr(ui, "Proofread", "文案校对"); }
    if id == "help" { return kui::tr(ui, "Help article", "帮助文档"); }
    if id == "translate" { return kui::tr(ui, "Translate", "多语翻译"); }
    if id == "publish" { return kui::tr(ui, "Publish docs", "文档上线"); }
    if id == "review" { return kui::tr(ui, "Review", "汇合评审"); }
    if id == "e2e" { return kui::tr(ui, "E2E tests", "端到端测试"); }
    if id == "load" { return kui::tr(ui, "Load test", "压力测试"); }
    if id == "staging" { return kui::tr(ui, "Staging", "预发环境"); }
    if id == "signoff" { return kui::tr(ui, "Sign-off", "人工签批"); }
    if id == "prod" { return kui::tr(ui, "Production", "生产发布"); }
    fallback
}

fn metro_line_color(idx: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = idx % 6;
    if m == 0 { return p.blue; }
    if m == 1 { return p.purple; }
    if m == 2 { return p.teal; }
    if m == 3 { return p.orange; }
    if m == 4 { return p.pink; }
    if p.dark { kui_ui::rgb(0x818cf8) } else { kui_ui::rgb(0x5e6ad2) }
}

fn infer_provider_brand(model: const u8[:]) -> kui::BrandMark {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus") || kui::contains_ci(model, "sonnet") {
        return kui::BrandMark.Claude;
    }
    if kui::contains_ci(model, "gemini") { return kui::BrandMark.Gemini; }
    kui::BrandMark.OpenAi
}

fn metro_avatar_seed(model: const u8[:]) -> const u8[:] {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus") || kui::contains_ci(model, "sonnet") {
        return "claude";
    }
    if kui::contains_ci(model, "gemini") { return "gemini"; }
    "gpt"
}

fn populate_default_metro(m: AgentMetroMap&) {
    m.stations.clear();
    m.lines.clear();

    // 21 stations (0..20)
    m.stations.push(MetroStation { id: "question", label: "Question", col: 0, row: 0, label_side: MetroLabelSide.Above, detail: "Clarify scope and breaking API constraints for v2.4." });
    m.stations.push(MetroStation { id: "search", label: "Search", col: 1, row: 0, label_side: MetroLabelSide.Above, detail: "Index recent checkout and webhook commits.", tool0: "GitHub" });
    m.stations.push(MetroStation { id: "docs", label: "Read docs", col: 2, row: 0, label_side: MetroLabelSide.Above, detail: "Cross-check SDK migration guide in Notion.", tool0: "Notion" });
    m.stations.push(MetroStation { id: "brief", label: "Brief", col: 0, row: 2, detail: "Initialize v2.4 release manifest and target Friday window.", tool0: "Linear" });
    m.stations.push(MetroStation { id: "split", label: "Split work", col: 1, row: 2, detail: "Interchange where Planner dispatches Coder and Writer.", tool0: "Linear", tool1: "Slack" });
    m.stations.push(MetroStation { id: "branch", label: "Branch", col: 2, row: 1, label_side: MetroLabelSide.Above, detail: "Create release/v2.4 branch and lock dependency pins.", tool0: "GitHub" });
    m.stations.push(MetroStation { id: "fix", label: "Write fix", col: 3, row: 1, label_side: MetroLabelSide.Above, detail: "Interchange merging Researcher findings into Coder patch.", tool0: "GitHub" });
    m.stations.push(MetroStation { id: "tests", label: "Tests", col: 4, row: 1, label_side: MetroLabelSide.Above, detail: "Run 412 unit and integration assertions." });
    m.stations.push(MetroStation { id: "track", label: "Track", col: 3, row: 2, detail: "Monitor parallel milestones across engineering and docs." });
    m.stations.push(MetroStation { id: "notes", label: "Draft notes", col: 2, row: 3, detail: "Draft customer-facing v2.4 changelog highlights.", tool0: "Notion" });
    m.stations.push(MetroStation { id: "shots", label: "Screenshots", col: 3, row: 3, detail: "Capture clean light and dark UI release visuals.", tool0: "Figma" });
    m.stations.push(MetroStation { id: "proof", label: "Proofread", col: 4, row: 3, detail: "Interchange handing verified release copy to Support.", tool0: "Notion", tool1: "Slack" });
    m.stations.push(MetroStation { id: "help", label: "Help article", col: 5, row: 4, detail: "Update help-center billing & team permissions articles." });
    m.stations.push(MetroStation { id: "translate", label: "Translate", col: 6, row: 4, detail: "Localize release documentation into Chinese and Japanese." });
    m.stations.push(MetroStation { id: "publish", label: "Publish docs", col: 7, row: 4, detail: "Stage and publish documentation portal updates." });
    m.stations.push(MetroStation { id: "review", label: "Review", col: 5, row: 2, detail: "Central 4-line interchange joining Planner, Coder, Writer, and QA.", tool0: "GitHub", tool1: "Linear" });
    m.stations.push(MetroStation { id: "e2e", label: "E2E tests", col: 7, row: 3, detail: "Run full browser checkout and SSO smoke suite." });
    m.stations.push(MetroStation { id: "load", label: "Load test", col: 8, row: 3, detail: "Verify p99 latency under 5,000 req/s synthetic traffic." });
    m.stations.push(MetroStation { id: "staging", label: "Staging", col: 6, row: 2, detail: "Deploy release candidate to staging cluster." });
    let so_st = if m.signoff_state == 1 {
        MetroStationStatus.Normal
    } else if m.signoff_state == 2 {
        MetroStationStatus.Failed
    } else {
        MetroStationStatus.Waiting
    };
    m.stations.push(MetroStation {
        id: "signoff", label: "Sign-off", col: 8, row: 2, status: so_st,
        detail: "Release candidate v2.4 passed staging & E2E checks. Approve final production rollout?",
        tool0: "GitHub", tool1: "Slack",
    });
    m.stations.push(MetroStation { id: "prod", label: "Production", col: 9, row: 1, label_side: MetroLabelSide.Above, detail: "Promote v2.4 across global production regions." });

    // 6 transit lines (0..5)
    // Planner: brief(3), split(4), track(8), review(15), staging(18), signoff(19), prod(20) -> starts at staging (idx 4)
    var p_pos: i64 = 4 + m.step_count;
    if m.signoff_state != 1 && p_pos > 5 { p_pos = 5; }
    if m.signoff_state == 1 && p_pos < 6 { p_pos = 6; }
    if p_pos > 6 { p_pos = 6; }
    let p_status = if p_pos >= 6 && m.signoff_state == 1 { MetroLineStatus.Done } else { MetroLineStatus.Running };
    m.lines.push(MetroLine {
        id: "planner", name: "Planner", model: "Claude Opus 5.5",
        stop_count: 7, stops: [3, 4, 8, 15, 18, 19, 20, -1],
        at_pos: p_pos, status: p_status,
    });

    // Coder: split(4), branch(5), fix(6), tests(7), review(15) -> Done
    m.lines.push(MetroLine {
        id: "coder", name: "Coder", model: "GPT-5.5 Codex",
        stop_count: 5, stops: [4, 5, 6, 7, 15, -1, -1, -1],
        at_pos: 4, status: MetroLineStatus.Done,
    });

    // Writer: split(4), notes(9), shots(10), proof(11), review(15) -> starts at proof (idx 3)
    var w_pos = min(4, 3 + m.step_count);
    let w_st = if w_pos >= 4 { MetroLineStatus.Done } else { MetroLineStatus.Running };
    m.lines.push(MetroLine {
        id: "writer", name: "Writer", model: "Gemini 3 Pro",
        stop_count: 5, stops: [4, 9, 10, 11, 15, -1, -1, -1],
        at_pos: w_pos, status: w_st,
    });

    // Researcher: question(0), search(1), docs(2), fix(6) -> Done
    m.lines.push(MetroLine {
        id: "researcher", name: "Researcher", model: "Claude Sonnet 5.5",
        stop_count: 4, stops: [0, 1, 2, 6, -1, -1, -1, -1],
        at_pos: 3, status: MetroLineStatus.Done,
    });

    // QA: review(15), e2e(16), load(17), signoff(19) -> starts at load (idx 2)
    var q_pos = min(3, 2 + m.step_count);
    let q_st = if q_pos >= 3 && m.signoff_state == 1 { MetroLineStatus.Done } else { MetroLineStatus.Running };
    m.lines.push(MetroLine {
        id: "qa", name: "QA", model: "GPT-5.5",
        stop_count: 4, stops: [15, 16, 17, 19, -1, -1, -1, -1],
        at_pos: q_pos, status: q_st,
    });

    // Support: proof(11), help(12), translate(13), publish(14) -> starts at help (idx 1)
    var s_pos = min(3, 1 + m.step_count);
    let s_st = if s_pos >= 3 { MetroLineStatus.Done } else { MetroLineStatus.Running };
    m.lines.push(MetroLine {
        id: "support", name: "Support", model: "Gemini 3 Flash",
        stop_count: 4, stops: [11, 12, 13, 14, -1, -1, -1, -1],
        at_pos: s_pos, status: s_st,
    });
}

fn line_has_station(ln: const MetroLine&, st_idx: i64) -> i64 {
    for i in 0..ln.stop_count {
        if ln.stops[i] == st_idx { return i; }
    }
    -1
}

fn station_passed_by_line(ln: const MetroLine&, st_idx: i64) -> bool {
    let pos = line_has_station(ln, st_idx);
    if pos < 0 { return false; }
    match ln.status {
        Idle => false,
        Done => true,
        Running => pos <= ln.at_pos,
    }
}

// Compute a 45-degree metro polyline point at parameter t in [0..1] between (x0,y0) and (x1,y1)
fn metro_45_point(x0: f32, y0: f32, x1: f32, y1: f32, t: f32) -> kgpui::Point {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let adx = abs(dx);
    let ady = abs(dy);
    let ct = kui_ui::clamp01(t);
    if adx < 1.5 || ady < 1.5 {
        return kui_ui::point(x0 + dx * ct, y0 + dy * ct);
    }
    let diag = min(adx, ady);
    let sx: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
    let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };
    var k1x: f32 = x0;
    var k1y: f32 = y0;
    var k2x: f32 = x1;
    var k2y: f32 = y1;
    if ady >= adx {
        let stub = (ady - diag) * 0.5;
        k1y = y0 + sy * stub;
        k2y = y1 - sy * stub;
    } else {
        let stub = (adx - diag) * 0.5;
        k1x = x0 + sx * stub;
        k2x = x1 - sx * stub;
    }
    let l1 = sqrt((k1x - x0) * (k1x - x0) + (k1y - y0) * (k1y - y0));
    let l2 = sqrt((k2x - k1x) * (k2x - k1x) + (k2y - k1y) * (k2y - k1y));
    let l3 = sqrt((x1 - k2x) * (x1 - k2x) + (y1 - k2y) * (y1 - k2y));
    let tot = max(0.001, l1 + l2 + l3);
    let d = ct * tot;
    if d <= l1 && l1 > 0.001 {
        let u = d / l1;
        return kui_ui::point(x0 + (k1x - x0) * u, y0 + (k1y - y0) * u);
    }
    if d <= l1 + l2 && l2 > 0.001 {
        let u = (d - l1) / l2;
        return kui_ui::point(k1x + (k2x - k1x) * u, k1y + (k2y - k1y) * u);
    }
    let u = if l3 > 0.001 { (d - l1 - l2) / l3 } else { 1.0 };
    kui_ui::point(k2x + (x1 - k2x) * u, k2y + (y1 - k2y) * u)
}

fn stroke_45_segment(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    frac_end: f32,
    stroke_w: f32,
    col: kgpui::Hsla,
) {
    let steps: i64 = 16;
    let f_end = kui_ui::clamp01(frac_end);
    if f_end <= 0.01 { return; }
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..(steps + 1) {
        let fi: f32 = i;
        let fs: f32 = steps;
        let t = (fi / fs) * f_end;
        let pt = metro_45_point(x0, y0, x1, y1, t);
        if i == 0 {
            pb.move_to(pt);
        } else {
            pb.line_to(pt);
        }
    }
    pb.stroke_into(dl, stroke_w, col, true);
}

fn paint_ahead_pulse(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    phase: f32,
    col: kgpui::Hsla,
) {
    let head = kui::pro_ease(phase);
    let span: f32 = 0.28;
    let segs: i64 = 14;
    for i in 0..segs {
        let fi: f32 = i;
        let fs: f32 = segs;
        let t0 = fi / fs;
        let t1 = (fi + 1.0) / fs;
        let mid = (t0 + t1) * 0.5;
        let dist = abs(mid - head);
        if dist <= span {
            let falloff = kui_ui::clamp01(1.0 - dist / span);
            let alpha = falloff * falloff * 0.85;
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(metro_45_point(x0, y0, x1, y1, t0));
            pb.line_to(metro_45_point(x0, y0, x1, y1, t1));
            pb.stroke_into(dl, 2.8, col.with_alpha(alpha), true);
        }
    }
}

fn slide_f32(ui: kui_ui::Ui&, id: u64, target: f32, dur: f32) -> f32 {
    let r .= ui.state_of(id);
    if !r.initialized {
        r.initialized = true;
        r.primary_slide = kui_ui::slide_new(target);
        return target;
    }
    r.primary_slide.duration(target, dur, false);
    let v, _, _ = r.primary_slide.sample(kui_ui::now_secs());
    v
}

fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_btn_icon(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui::pro_icon(ui, icon, 12.0, fg_c).flex_none())
     .child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_icon_btn(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, sz: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(eid).size(sz).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, icon, max(12.0, sz * 0.54), p.muted))
}

fn render(ui: kui_ui::Ui&, m: AgentMetroMap&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(m.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let stage_card_w = clamp(ui.viewport_w - 40.0, 560.0, 960.0);
    let inner_w = max(480.0, stage_card_w - 40.0);

    if m.empty || m.stations.len == 0 || m.lines.len == 0 {
        return kui::pro_empty_state(
            ui,
            kui::ProIcon.GitBranch,
            kui::tr(ui, "No metro routes configured", "暂无地铁运行线路"),
            kui::tr(ui, "Define transit lines and interchange stations to visualize multi-agent progress.", "配置智能体运行线路与换乘站点后，即可在此直观追踪列车进度与审批节点。"),
        );
    }

    let pad_x: f32 = if inner_w < 580.0 { 28.0 } else { 42.0 };
    let pad_y: f32 = 42.0;
    let col_step = clamp((inner_w - pad_x * 2.0) / 9.0, 44.0, 86.0);
    let row_step = clamp(col_step * 0.88, 50.0, 74.0);
    let stage_h = pad_y * 2.0 + row_step * 4.0;

    // Precompute station pixel coords & serving counts
    let sn = m.stations.len;
    let ln_n = m.lines.len;
    var st_x: f32[32] = [0.0; 32];
    var st_y: f32[32] = [0.0; 32];
    var st_counts: i64[32] = [0; 32];
    for i in 0..sn {
        let cf: f32 = m.stations[i].col;
        let rf: f32 = m.stations[i].row;
        st_x[i] = pad_x + cf * col_step;
        st_y[i] = pad_y + rf * row_step;
    }
    for li in 0..ln_n {
        let ln = m.lines[li];
        for j in 0..ln.stop_count {
            let sid = ln.stops[j];
            if sid >= 0 && sid < sn {
                st_counts[sid] += 1;
            }
        }
    }

    // Header + Step trains button + Legend pills
    let title_str: const u8[:] = if m.title.len > 0 { m.title } else { kui::tr(ui, "Ship v2.4", "发版 v2.4 路线图") };
    let step_btn_id = kui_ui::eid_index(base_eid, 1);
    if ui.was_clicked(step_btn_id) {
        if m.step_count >= 3 && m.signoff_state == 1 {
            m.step_count = 0;
            m.signoff_state = 0;
        } else if m.step_count >= 3 {
            m.step_count = 0;
        } else {
            m.step_count += 1;
        }
        populate_default_metro(m);
    }

    // Detect hover across legend pills and stations for spotlighting
    var active_hover_kind = MetroHoverFocus.None;
    var active_hover_idx: i64 = -1;
    for li in 0..ln_n {
        if ui.is_hovered(kui_ui::eid_index(base_eid, 20 + li)) {
            active_hover_kind = MetroHoverFocus.Line;
            active_hover_idx = li;
        }
    }
    for si in 0..sn {
        if ui.is_hovered(kui_ui::eid_index(base_eid, 100 + si)) {
            active_hover_kind = MetroHoverFocus.Station;
            active_hover_idx = si;
        }
    }
    if active_hover_kind == MetroHoverFocus.None {
        if m.modal_kind == MetroModalTarget.Line {
            active_hover_kind = MetroHoverFocus.Line;
            active_hover_idx = m.modal_idx;
        } else if m.modal_kind == MetroModalTarget.Station {
            active_hover_kind = MetroHoverFocus.Station;
            active_hover_idx = m.modal_idx;
        }
    }

    let chip_surface = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) };
    var legend = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    for li in 0..ln_n {
        let ln = m.lines[li];
        let lcol = metro_line_color(li, p);
        let pill_id = kui_ui::eid_index(base_eid, 20 + li);
        if ui.was_clicked(pill_id) {
            m.modal_kind = MetroModalTarget.Line;
            m.modal_idx = li;
        }
        let dimmed = if active_hover_kind == MetroHoverFocus.Line {
            active_hover_idx != li
        } else if active_hover_kind == MetroHoverFocus.Station {
            line_has_station(ln, active_hover_idx) < 0
        } else {
            false
        };
        let is_sel = m.modal_kind == MetroModalTarget.Line && m.modal_idx == li;
        let op = slide_f32(ui, kui_ui::eid_index(base_eid, 50 + li), if dimmed { 0.42 } else { 1.0 }, 0.22);

        legend = legend.child(
            kui_ui::div(ui).id_u64(pill_id).h(26.0).px_pad(7.0).rounded(7.0)
                .bg(chip_surface).hover_bg(kui::pro_mix_color(chip_surface, lcol, if p.dark { 0.14 } else { 0.08 }))
                .border_1().border_color(if is_sel { lcol.with_alpha(0.70) } else { p.line })
                .opacity(op).cursor_pointer().flex_none().flex_row().items_center().gap(5.0)
                .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(lcol).flex_none())
                .child(
                    kui_ui::div(ui).size(16.0).rounded(4.0).bg(p.logo_tile).border_1().border_color(p.line)
                        .flex_none().flex_row().items_center().justify_center()
                        .child(kui::brand_mark_el(ui, infer_provider_brand(ln.model), 10.0, p.ink))
                )
                .child(kui_ui::text_el(ui, ln.name).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let header = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, title_str).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(u64_btn_icon(ui, step_btn_id, kui::ProIcon.Play, kui::tr(ui, "Step trains", "推进列车"), false))
        )
        .child(legend);

    // Draw 45-degree rails + solid trails + ahead pulses on canvas
    var rails_dl = kui_ui::DrawList { .. };
    let light_phase = fract(now_s / 1.35);

    var train_x: f32[8] = [0.0; 8];
    var train_y: f32[8] = [0.0; 8];
    var train_vis: f32[8] = [0.0; 8];
    var train_active: bool[8] = [false; 8];

    for li in 0..ln_n {
        let ln = m.lines[li];
        let lcol = metro_line_color(li, p);
        let dimmed = if active_hover_kind == MetroHoverFocus.Line {
            active_hover_idx != li
        } else if active_hover_kind == MetroHoverFocus.Station {
            line_has_station(ln, active_hover_idx) < 0
        } else {
            false
        };
        let vis = slide_f32(ui, kui_ui::eid_index(base_eid, 70 + li), if dimmed { 0.25 } else { 1.0 }, 0.22);
        let target_pos: f32 = if ln.status == MetroLineStatus.Done {
            (ln.stop_count - 1)
        } else if ln.status == MetroLineStatus.Idle {
            0.0
        } else {
            ln.at_pos
        };
        let slid_pos = slide_f32(ui, kui_ui::eid_index(base_eid, 80 + li), target_pos, 0.45);
        let rd = LineRenderData { line_idx: li, train_pos: slid_pos, status: ln.status, vis: vis };

        for seg in 0..(ln.stop_count - 1) {
            let a = ln.stops[seg];
            let b = ln.stops[seg + 1];
            let x0 = st_x[a];
            let y0 = st_y[a];
            let x1 = st_x[b];
            let y1 = st_y[b];

            // Faint ahead rail
            stroke_45_segment(rails_dl, x0, y0, x1, y1, 1.0, 2.35, lcol.with_alpha(0.24 * rd.vis));

            // Solid passed stretch
            let seg_f: f32 = seg;
            let fill_frac = match rd.status {
                Idle => 0.0,
                Done => 1.0,
                Running => kui_ui::clamp01(rd.train_pos - seg_f),
            };
            if fill_frac > 0.01 {
                stroke_45_segment(rails_dl, x0, y0, x1, y1, fill_frac, 2.5, lcol.with_alpha(0.95 * rd.vis));
            }

            // Ahead light pulse on immediate upcoming segment
            if rd.status == MetroLineStatus.Running && rd.vis > 0.5 && seg == (rd.train_pos as i64) {
                paint_ahead_pulse(rails_dl, x0, y0, x1, y1, light_phase, lcol.with_alpha(rd.vis));
            }
        }

        if rd.status == MetroLineStatus.Running && ln.stop_count > 1 {
            let max_seg = ln.stop_count - 2;
            var cur_seg = rd.train_pos as i64;
            if cur_seg > max_seg { cur_seg = max_seg; }
            if cur_seg < 0 { cur_seg = 0; }
            let cs_f: f32 = cur_seg;
            let frac = kui_ui::clamp01(rd.train_pos - cs_f);
            let a = ln.stops[cur_seg];
            let b = ln.stops[cur_seg + 1];
            let pt = metro_45_point(st_x[a], st_y[a], st_x[b], st_y[b], frac);
            train_x[li] = pt.x;
            train_y[li] = pt.y;
            train_vis[li] = rd.vis;
            train_active[li] = true;
        }
    }

    var stage = kui_ui::div(ui).w(inner_w).h(stage_h).relative()
        .child(kui_ui::canvas_el(ui, inner_w, stage_h, rails_dl.vertices).absolute().top(0.0).left(0.0));

    // Station markers & labels
    let breathe = 0.5 + 0.5 * sin(now_s * 3.0);
    for si in 0..sn {
        let st = m.stations[si];
        let sx = st_x[si];
        let sy = st_y[si];
        let is_hub = st_counts[si] >= 2;
        let dot_side: f32 = if is_hub { 13.0 } else { 9.5 };

        var primary_col = p.blue;
        var found_col = false;
        var any_passed = false;
        var any_here = false;
        for li in 0..ln_n {
            let ln = m.lines[li];
            let pos = line_has_station(ln, si);
            if pos >= 0 {
                if !found_col {
                    primary_col = metro_line_color(li, p);
                    found_col = true;
                }
                if station_passed_by_line(ln, si) { any_passed = true; }
                if ln.status == MetroLineStatus.Running && ln.at_pos == pos { any_here = true; }
            }
        }
        let st_completed = st.status == MetroStationStatus.Normal && any_passed && !any_here;

        let st_dimmed = if active_hover_kind == MetroHoverFocus.Line {
            line_has_station(m.lines[active_hover_idx], si) < 0
        } else if active_hover_kind == MetroHoverFocus.Station {
            active_hover_idx != si
        } else {
            false
        };
        let st_op = slide_f32(ui, kui_ui::eid_index(base_eid, 160 + si), if st_dimmed { 0.28 } else { 1.0 }, 0.22);

        let ring_bg = match st.status {
            Waiting => p.amber_soft,
            Failed => p.red_soft,
            Normal => p.card,
        };
        let ring_border = match st.status {
            Waiting => p.amber,
            Failed => p.red,
            Normal => if is_hub {
                if any_passed { p.ink.with_alpha(0.75) } else { p.muted.with_alpha(0.45) }
            } else {
                if any_passed { primary_col } else { primary_col.with_alpha(0.38) }
            },
        };

        let st_btn_id = kui_ui::eid_index(base_eid, 100 + si);
        if ui.was_clicked(st_btn_id) {
            m.modal_kind = MetroModalTarget.Station;
            m.modal_idx = si;
        }

        var hit_box = kui_ui::div(ui).id_u64(st_btn_id).size(22.0).rounded(11.0).hover_bg(p.hover.with_alpha(0.65))
            .cursor_pointer().relative().flex_row().items_center().justify_center();
        if st.status == MetroStationStatus.Waiting {
            let halo = 15.0 + 5.0 * breathe;
            hit_box = hit_box.child(
                kui_ui::div(ui).absolute().size(halo).rounded(halo * 0.5)
                    .bg(p.amber.with_alpha(0.24 * (1.0 - breathe * 0.4)))
            );
        }
        if st_completed {
            let ds = max(dot_side, 12.5);
            hit_box = hit_box.child(
                kui_ui::div(ui).size(ds).rounded(ds * 0.5).bg(p.card).border_1().border_color(primary_col.with_alpha(0.45))
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.5, primary_col))
            );
        } else {
            hit_box = hit_box.child(
                kui_ui::div(ui).size(dot_side).rounded(dot_side * 0.5).bg(ring_bg).border_2().border_color(ring_border)
            );
        }

        let disp_lbl = tr_station_label(ui, st.id, st.label);
        let lbl_col = if st.status == MetroStationStatus.Waiting {
            p.amber_ink
        } else if any_passed {
            p.ink
        } else {
            p.muted
        };
        let label_patch = kui_ui::div(ui).px_pad(3.5).rounded(4.0).bg(p.card.with_alpha(0.92))
            .child(kui_ui::text_el(ui, disp_lbl).text_size(if inner_w < 580.0 { 10.0 } else { 11.0 }).font_medium().text_color(lbl_col).whitespace_nowrap());

        let box_w: f32 = 88.0;
        let lx = clamp(sx - box_w * 0.5, 0.0, max(0.0, inner_w - box_w));
        let above = st.label_side == MetroLabelSide.Above;
        let ly = max(2.0, if above { sy - 27.0 } else { sy - 11.0 });

        var node_wrap = kui_ui::div(ui).absolute().left(lx).top(ly).w(box_w)
            .opacity(st_op).flex_col().items_center().gap(1.0);
        if above {
            node_wrap = node_wrap.child(label_patch).child(hit_box);
        } else {
            node_wrap = node_wrap.child(hit_box).child(label_patch);
        }
        stage = stage.child(node_wrap);
    }

    // Floating agent train chips
    for li in 0..ln_n {
        if !train_active[li] { continue; }
        let ln = m.lines[li];
        let lcol = metro_line_color(li, p);
        let tr_id = kui_ui::eid_index(base_eid, 220 + li);
        if ui.was_clicked(tr_id) {
            m.modal_kind = MetroModalTarget.Line;
            m.modal_idx = li;
        }
        let chip = kui_ui::div(ui).id_u64(tr_id).absolute()
            .left(train_x[li] - 11.0).top(train_y[li] - 11.0)
            .size(22.0).rounded(7.0).bg(p.card).border_1().border_color(lcol.with_alpha(0.55))
            .opacity(train_vis[li]).cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui::pro_agent_avatar(ui, metro_avatar_seed(ln.model), 20.0));
        stage = stage.child(chip);
    }

    var root_card = kui_ui::div(ui).w(stage_card_w).p(18.0).rounded(14.0)
        .bg(p.card).border_1().border_color(p.line).relative().overflow_hidden()
        .flex_col().gap(12.0)
        .child(header)
        .child(stage);

    // Modal overlay (Station or Line inspector)
    if m.modal_kind == MetroModalTarget.Station && m.modal_idx >= 0 && m.modal_idx < sn {
        let si = m.modal_idx;
        let st = m.stations[si];
        let disp_lbl = tr_station_label(ui, st.id, st.label);
        let is_interchange = st_counts[si] >= 2;
        let close_id = kui_ui::eid_index(base_eid, 300);
        let scrim_id = kui_ui::eid_index(base_eid, 301);
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            m.modal_kind = MetroModalTarget.None;
            m.modal_idx = -1;
        }

        var st_text: const u8[:] = kui::tr(ui, "Upcoming", "前方站点");
        var st_bg = p.chip;
        var st_fg = p.muted;
        if st.status == MetroStationStatus.Waiting {
            st_text = kui::tr(ui, "Needs approval", "等待批准");
            st_bg = p.amber_soft;
            st_fg = p.amber_ink;
        } else if st.status == MetroStationStatus.Failed {
            st_text = kui::tr(ui, "Failed", "失败");
            st_bg = p.red_soft;
            st_fg = p.red_ink;
        } else {
            var any_h = false;
            var any_p = false;
            for li in 0..ln_n {
                let pos = line_has_station(m.lines[li], si);
                if pos >= 0 {
                    if m.lines[li].status == MetroLineStatus.Running && m.lines[li].at_pos == pos { any_h = true; }
                    if station_passed_by_line(m.lines[li], si) { any_p = true; }
                }
            }
            if any_h {
                st_text = kui::tr(ui, "Train at station", "智能体在此站");
                st_bg = p.accent_soft;
                st_fg = p.blue;
            } else if any_p {
                st_text = kui::tr(ui, "Passed", "已通过");
                st_bg = p.green_soft;
                st_fg = p.green_ink;
            }
        }

        var title_group = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, disp_lbl).text_size(14.0).font_medium().text_color(p.strong));
        if is_interchange {
            title_group = title_group.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(p.chip).flex_none()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Interchange", "换乘交汇站")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
            );
        }

        var dlg = kui_ui::div(ui).w(320.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
            .p(12.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0)
                    .child(title_group)
                    .child(
                        kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(4.0).bg(st_bg).flex_none()
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, st_text).text_size(10.5).font_medium().text_color(st_fg).whitespace_nowrap())
                    )
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 24.0))
            );
        if st.detail.len > 0 {
            dlg = dlg.child(kui_ui::text_el(ui, st.detail).text_size(12.0).line_height(17.0).text_color(p.text));
        }
        if st.tool0.len > 0 {
            var trow = kui_ui::div(ui).flex_row().flex_wrap().gap(5.0);
            trow = trow.child(
                kui_ui::div(ui).h(22.0).pl(4.0).pr(7.0).rounded(6.0).bg(p.chip).flex_row().items_center().gap(5.0)
                    .child(kui::pro_app_tile(ui, st.tool0, 14.0))
                    .child(kui_ui::text_el(ui, st.tool0).text_size(11.0).text_color(p.text).whitespace_nowrap())
            );
            if st.tool1.len > 0 {
                trow = trow.child(
                    kui_ui::div(ui).h(22.0).pl(4.0).pr(7.0).rounded(6.0).bg(p.chip).flex_row().items_center().gap(5.0)
                        .child(kui::pro_app_tile(ui, st.tool1, 14.0))
                        .child(kui_ui::text_el(ui, st.tool1).text_size(11.0).text_color(p.text).whitespace_nowrap())
                );
            }
            dlg = dlg.child(trow);
        }

        var lines_list = kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_col().gap(5.0);
        for li in 0..ln_n {
            if line_has_station(m.lines[li], si) < 0 { continue; }
            let ln = m.lines[li];
            let lcol = metro_line_color(li, p);
            lines_list = lines_list.child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(lcol).flex_none())
                    .child(kui::brand_mark_el(ui, infer_provider_brand(ln.model), 12.0, p.ink))
                    .child(kui_ui::text_el(ui, ln.name).text_size(12.0).font_medium().text_color(p.ink))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui_ui::text_el(ui, ln.model).text_size(11.0).text_color(p.muted).whitespace_nowrap())
            );
        }
        dlg = dlg.child(lines_list);

        if st.status == MetroStationStatus.Waiting {
            let rej_id = kui_ui::eid_index(base_eid, 302);
            let app_id = kui_ui::eid_index(base_eid, 303);
            if ui.was_clicked(rej_id) {
                m.signoff_state = 2;
                m.modal_kind = MetroModalTarget.None;
                m.toast_kind = 2;
                m.toast_started = now_s;
            }
            if ui.was_clicked(app_id) {
                m.signoff_state = 1;
                m.modal_kind = MetroModalTarget.None;
                m.toast_kind = 1;
                m.toast_started = now_s;
            }
            dlg = dlg.child(
                kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(6.0)
                    .child(u64_btn(ui, rej_id, kui::tr(ui, "Reject", "拒绝"), false))
                    .child(u64_btn_icon(ui, app_id, kui::ProIcon.Check, kui::tr(ui, "Approve", "批准放行"), true))
            );
        }

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_card = root_card.child(scrim);
    } else if m.modal_kind == MetroModalTarget.Line && m.modal_idx >= 0 && m.modal_idx < ln_n {
        let li = m.modal_idx;
        let ln = m.lines[li];
        let lcol = metro_line_color(li, p);
        let close_id = kui_ui::eid_index(base_eid, 310);
        let scrim_id = kui_ui::eid_index(base_eid, 311);
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            m.modal_kind = MetroModalTarget.None;
            m.modal_idx = -1;
        }

        var stops_list = kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_col().gap(6.0);
        for j in 0..ln.stop_count {
            let sid = ln.stops[j];
            let st_lbl = tr_station_label(ui, m.stations[sid].id, m.stations[sid].label);
            let passed = match ln.status {
                Done => true,
                Idle => false,
                Running => j <= ln.at_pos,
            };
            let is_here = ln.status == MetroLineStatus.Running && j == ln.at_pos;
            var srow = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0);
            if passed && !is_here {
                srow = srow.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, lcol).flex_none());
            } else {
                srow = srow.child(
                    kui_ui::div(ui).size(11.0).rounded(5.5).bg(p.card).border_2()
                        .border_color(if passed { lcol } else { lcol.with_alpha(0.32) }).flex_none()
                );
            }
            srow = srow.child(
                kui_ui::div(ui).flex_1().min_w(0.0)
                    .child(
                        kui_ui::text_el(ui, st_lbl).text_size(12.0)
                            .font_weight(if is_here { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if passed { p.ink } else { p.muted })
                    )
            );
            if is_here {
                srow = srow.child(kui_ui::text_el(ui, kui::tr(ui, "Here", "当前站")).text_size(11.0).font_medium().text_color(lcol).whitespace_nowrap());
            }
            stops_list = stops_list.child(srow);
        }

        let dlg = kui_ui::div(ui).w(300.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
            .p(12.0).flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                    .child(kui::pro_agent_avatar(ui, metro_avatar_seed(ln.model), 24.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                            .child(kui_ui::text_el(ui, ln.name).text_size(13.5).font_medium().text_color(p.strong))
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                    .child(kui::brand_mark_el(ui, infer_provider_brand(ln.model), 11.0, p.ink))
                                    .child(kui_ui::text_el(ui, ln.model).text_size(11.0).text_color(p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(4.0).bg(p.chip).flex_none().flex_row().items_center()
                            .child(kui_ui::text_el(ui, line_status_label(ui, ln.status)).text_size(10.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 24.0))
            )
            .child(stops_list);

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.46 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_card = root_card.child(scrim);
    }

    let toast_age = now_s - m.toast_started;
    if m.toast_kind > 0 && toast_age >= 0.0 && toast_age < 2.6 {
        let tmsg: const u8[:] = if m.toast_kind == 1 {
            kui::tr(ui, "Approved Sign-off", "已批准站点 人工签批")
        } else {
            kui::tr(ui, "Rejected Sign-off", "已拒绝站点 人工签批")
        };
        root_card = root_card.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    root_card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-metro-map-st");
    let st0 = kui_ui::eid_index(st_base, 0);
    let st1 = kui_ui::eid_index(st_base, 1);

    var metro = AgentMetroMap { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            metro.step_count = r0.int_val;
            metro.signoff_state = r0.scroll_x as i64;
            let mk = r0.scroll_y as i64;
            metro.modal_kind = if mk == 1 { MetroModalTarget.Station } else if mk == 2 { MetroModalTarget.Line } else { MetroModalTarget.None };
        }
    }
    {
        let r1 .= ui.state_of(st1);
        if r1.initialized {
            metro.modal_idx = r1.int_val;
            metro.toast_kind = r1.scroll_x as i64;
            metro.toast_started = r1.float_val;
        }
    }

    populate_default_metro(metro);
    let el = render(ui, metro);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = metro.step_count;
        r0.scroll_x = metro.signoff_state;
        r0.scroll_y = match metro.modal_kind {
            Station => 1,
            Line => 2,
            None => 0,
        };
    }
    {
        let r1 .= ui.state_of(st1);
        r1.initialized = true;
        r1.int_val = metro.modal_idx;
        r1.scroll_x = metro.toast_kind;
        r1.float_val = metro.toast_started;
    }
    el
}
