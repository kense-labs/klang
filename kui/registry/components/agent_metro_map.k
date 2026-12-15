// AgentMetroMap — Multi-agent transit metro map with 45-degree rails, interchange hubs, and train chips.
// 1:1 source-level, visual, layout, animation, and keyboard/interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_metro_map.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_metro_map;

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
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_STATIONS: i64 = 48;
const MAX_LINES: i64 = 16;
const MAX_STOPS_PER_LINE: i64 = 24;
const MAX_TOOLS_PER_STATION: i64 = 6;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_metro_map:slot0",  "demo:agent_metro_map:slot1",
    "demo:agent_metro_map:slot2",  "demo:agent_metro_map:slot3",
    "demo:agent_metro_map:slot4",  "demo:agent_metro_map:slot5",
    "demo:agent_metro_map:slot6",  "demo:agent_metro_map:slot7",
    "demo:agent_metro_map:slot8",  "demo:agent_metro_map:slot9",
    "demo:agent_metro_map:slot10", "demo:agent_metro_map:slot11",
    "demo:agent_metro_map:slot12", "demo:agent_metro_map:slot13",
    "demo:agent_metro_map:slot14", "demo:agent_metro_map:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_metro_map.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "m-card") }
fn stage_eid(base: u64) -> u64 { eid_key(base, "m-stage") }
fn rails_canvas_eid(base: u64) -> u64 { eid_key(base, "m-rails") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "m-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "m-empty") }
fn step_btn_eid(base: u64) -> u64 { eid_key(base, "m-step-btn") }
fn scrim_eid(base: u64) -> u64 { eid_key(base, "m-scrim") }
fn station_dialog_eid(base: u64) -> u64 { eid_key(base, "m-station-dlg") }
fn line_dialog_eid(base: u64) -> u64 { eid_key(base, "m-line-dlg") }
fn close_station_eid(base: u64) -> u64 { eid_key(base, "m-close-st") }
fn close_line_eid(base: u64) -> u64 { eid_key(base, "m-close-ln") }
fn reject_station_eid(base: u64) -> u64 { eid_key(base, "m-st-reject") }
fn approve_station_eid(base: u64) -> u64 { eid_key(base, "m-st-approve") }
fn modal_pres_eid(base: u64) -> u64 { eid_key(base, "m-modal-pres") }
fn modal_pop_eid(base: u64) -> u64 { eid_key(base, "m-modal-pop") }
fn modal_vtx_eid(base: u64) -> u64 { eid_key(base, "m-modal-vtx") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "m-toast") }

fn legend_pill_eid(base: u64, line_id: const u8[:]) -> u64 { eid_key(base, str("mleg-", line_id)) }
fn station_eid(base: u64, station_id: const u8[:]) -> u64 { eid_key(base, str("mst-", station_id)) }
fn station_chk_eid(base: u64, station_id: const u8[:]) -> u64 { eid_key(base, str("mst-chk-", station_id)) }
fn train_eid(base: u64, line_id: const u8[:]) -> u64 { eid_key(base, str("mtrain-", line_id)) }
fn line_op_eid(base: u64, li: i64) -> u64 { eid_key(base, str("mln-op-", li)) }
fn leg_op_eid(base: u64, li: i64) -> u64 { eid_key(base, str("mleg-op-", li)) }
fn st_op_eid(base: u64, station_id: const u8[:]) -> u64 { eid_key(base, str("mst-op-", station_id)) }
fn st_dlg_chk_eid(base: u64, station_id: const u8[:]) -> u64 { eid_key(base, str("m-stdlg-chk-", station_id)) }
fn ln_status_eid(base: u64, line_id: const u8[:]) -> u64 { eid_key(base, str("m-ln-st-", line_id)) }
fn ln_stop_chk_eid(base: u64, line_id: const u8[:], stop_idx: i64) -> u64 {
    eid_key(base, str("m-ln-chk-", line_id, "-", stop_idx))
}

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf40(src: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_clip(src, 40);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf56(src: const u8[:]) -> u8[..56] {
    var out: u8[..56] = [];
    let n = utf8_clip(src, 56);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn ascii_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
}

fn contains_ci_local(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    var i: i64 = 0;
    while i < limit {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        i += 1;
    }
    false
}

// --- Public Types & Builders (1:1 Rust Parity with agent_metro_map.rs) ---

// Placement of a station's text label relative to its ring dot on `AgentMetroMap`.
enum MetroLabelSide {
    Below,
    Above,
}

// Optional gate or failure override on a `MetroStation`.
enum MetroStationStatus {
    Normal,
    Waiting,
    Failed,
}

// Lifecycle state of a `MetroLine` train.
enum MetroLineStatus {
    Idle,
    Running,
    Done,
}

fn line_status_label(ui: const kui_ui::Ui&, status: MetroLineStatus) -> const u8[:] {
    match status {
        Idle => kui::tr(ui, "Idle", "待发车"),
        Running => kui::tr(ui, "Running", "运行中"),
        Done => kui::tr(ui, "Done", "已抵达"),
    }
}

// One stop on the `AgentMetroMap` grid.
struct MetroStation {
    id: u8[..40] = [],
    label: u8[..56] = [],
    col: i64 = 0,
    row: i64 = 0,
    label_side: MetroLabelSide = MetroLabelSide.Below,
    status: MetroStationStatus = MetroStationStatus.Normal,
    detail: u8[..160] = [],
    tools: u8[..24][..6] = [],
    has_duration: bool = false,
    duration: u8[..24] = [],
}

fn station_new(id: const u8[:], label: const u8[:], col: i64, row: i64) -> MetroStation {
    MetroStation {
        id: buf40(id),
        label: buf56(label),
        col: max(0, col),
        row: max(0, row),
        label_side: MetroLabelSide.Below,
        status: MetroStationStatus.Normal,
        detail: [],
        tools: [],
        has_duration: false,
        duration: [],
    }
}

fn station(id: const u8[:], label: const u8[:], col: i64, row: i64) -> MetroStation {
    station_new(id, label, col, row)
}

fn label_above(st: MetroStation) -> MetroStation {
    var out = st;
    out.label_side = MetroLabelSide.Above;
    out
}

fn with_status(st: MetroStation, status: MetroStationStatus) -> MetroStation {
    var out = st;
    out.status = status;
    out
}

fn with_detail(st: MetroStation, detail: const u8[:]) -> MetroStation {
    var out = st;
    out.detail = buf160(detail);
    out
}

fn with_tools(st: MetroStation, tools: const u8[:][:]) -> MetroStation {
    var out = st;
    out.tools.resize(0);
    var idx: i64 = 0;
    while idx < tools.len && out.tools.len < MAX_TOOLS_PER_STATION {
        if tools[idx].len > 0 {
            out.tools.push(buf24(tools[idx]));
        }
        idx += 1;
    }
    out
}

fn with_tool(st: MetroStation, tool: const u8[:]) -> MetroStation {
    var out = st;
    if tool.len > 0 && out.tools.len < MAX_TOOLS_PER_STATION {
        out.tools.push(buf24(tool));
    }
    out
}

fn with_duration(st: MetroStation, duration: const u8[:]) -> MetroStation {
    var out = st;
    out.has_duration = duration.len > 0;
    out.duration = buf24(duration);
    out
}

// Colored transit line ridden by one agent across `AgentMetroMap`.
struct MetroLine {
    id: u8[..40] = [],
    name: u8[..40] = [],
    model: u8[..40] = [],
    stations: u8[..40][..24] = [],
    has_at: bool = false,
    at: u8[..40] = [],
    status: MetroLineStatus = MetroLineStatus.Running,
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

fn line_new(
    id: const u8[:],
    name: const u8[:],
    model: const u8[:],
    stations: const u8[:][:],
) -> MetroLine {
    var out = MetroLine {
        id: buf40(id),
        name: buf40(name),
        model: buf40(model),
        stations: [],
        has_at: false,
        at: [],
        status: MetroLineStatus.Running,
        has_color: false,
        color: kgpui::transparent_black(),
    };
    var idx: i64 = 0;
    while idx < stations.len && out.stations.len < MAX_STOPS_PER_LINE {
        if stations[idx].len > 0 {
            out.stations.push(buf40(stations[idx]));
        }
        idx += 1;
    }
    out
}

fn line(
    id: const u8[:],
    name: const u8[:],
    model: const u8[:],
    stations: const u8[:][:],
) -> MetroLine {
    line_new(id, name, model, stations)
}

fn with_at(ln: MetroLine, station_id: const u8[:]) -> MetroLine {
    var out = ln;
    out.has_at = station_id.len > 0;
    out.at = buf40(station_id);
    out
}

fn with_status(ln: MetroLine, status: MetroLineStatus) -> MetroLine {
    var out = ln;
    out.status = status;
    out
}

fn with_color(ln: MetroLine, color: kgpui::Hsla) -> MetroLine {
    var out = ln;
    out.has_color = true;
    out.color = color;
    out
}

// Typed events emitted by `AgentMetroMap` (1:1 payloads with Rust).
enum AgentMetroMapEvent {
    StationSelected {
        station_id: u8[..40],
    },
    LineSelected {
        line_id: u8[..40],
    },
    StationApproved {
        station_id: u8[..40],
        approved: bool,
    },
}

enum MetroModalKind {
    None,
    Station,
    Line,
}

enum MetroHoverKind {
    None,
    Station,
    Line,
}

// --- Provider Brand, Avatar Seed & Localization Helpers (1:1 Rust Parity) ---

fn infer_provider_key(model: const u8[:]) -> const u8[:] {
    if contains_ci_local(model, "claude")
        || contains_ci_local(model, "opus")
        || contains_ci_local(model, "sonnet")
        || contains_ci_local(model, "haiku")
        || contains_ci_local(model, "anthropic")
    {
        return "claude";
    }
    if contains_ci_local(model, "gemini") { return "gemini"; }
    if contains_ci_local(model, "deepseek") { return "deepseek"; }
    if contains_ci_local(model, "mistral") || contains_ci_local(model, "codestral") {
        return "mistral";
    }
    if contains_ci_local(model, "qwen") { return "qwen"; }
    if contains_ci_local(model, "llama") { return "llama"; }
    if contains_ci_local(model, "grok") { return "grok"; }
    "openai"
}

fn infer_provider_brand(model: const u8[:]) -> kui::BrandMark {
    let key = infer_provider_key(model);
    if key == "claude" { return kui::BrandMark.Claude; }
    if key == "gemini" { return kui::BrandMark.Gemini; }
    if key == "deepseek" { return kui::BrandMark.DeepSeek; }
    if key == "mistral" { return kui::BrandMark.Mistral; }
    if key == "qwen" { return kui::BrandMark.Qwen; }
    if key == "llama" { return kui::BrandMark.Meta; }
    if key == "grok" { return kui::BrandMark.XAi; }
    kui::BrandMark.OpenAi
}

fn metro_avatar_seed(model: const u8[:], name: const u8[:], id: const u8[:]) -> const u8[:] {
    if contains_ci_local(model, "claude")
        || contains_ci_local(model, "opus")
        || contains_ci_local(model, "sonnet")
        || contains_ci_local(model, "haiku")
        || contains_ci_local(model, "anthropic")
    {
        return "claude";
    }
    if contains_ci_local(model, "gemini") { return "gemini"; }
    if contains_ci_local(model, "deepseek") { return "deepseek"; }
    if contains_ci_local(model, "mistral") || contains_ci_local(model, "codestral") {
        return "mistral";
    }
    if contains_ci_local(model, "qwen") { return "qwen"; }
    if contains_ci_local(model, "llama") { return "llama"; }
    if contains_ci_local(model, "grok") { return "grok"; }
    if contains_ci_local(model, "gpt")
        || contains_ci_local(model, "openai")
        || contains_ci_local(model, "codex")
    {
        return "gpt";
    }
    if contains_ci_local(name, "research")
        || contains_ci_local(name, "note")
        || contains_ci_local(name, "write")
        || contains_ci_local(name, "lead")
        || contains_ci_local(id, "research")
        || contains_ci_local(id, "note")
        || contains_ci_local(id, "write")
        || contains_ci_local(id, "lead")
    {
        return "claude";
    }
    if contains_ci_local(name, "doc")
        || contains_ci_local(name, "help")
        || contains_ci_local(name, "review")
        || contains_ci_local(id, "doc")
        || contains_ci_local(id, "help")
        || contains_ci_local(id, "review")
    {
        return "gemini";
    }
    "gpt"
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

fn resolve_station_display_label(
    ui: const kui_ui::Ui&,
    custom_data: bool,
    st_id: const u8[:],
    st_label: const u8[:],
) -> const u8[:] {
    if custom_data { return st_label; }
    tr_station_label(ui, st_id, st_label)
}

fn metro_line_color(idx: i64, ln: const MetroLine&, p: kui::ProPalette) -> kgpui::Hsla {
    if ln.has_color { return ln.color; }
    let slot = idx % 6;
    if slot == 0 { return p.blue; }
    if slot == 1 { return p.purple; }
    if slot == 2 { return p.teal; }
    if slot == 3 { return p.orange; }
    if slot == 4 { return p.pink; }
    if p.dark { kui_ui::rgb(0x818cf8) } else { kui_ui::rgb(0x5e6ad2) }
}

// --- Line / Station Lookup Helpers ---

fn find_station_idx(stations: const MetroStation[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < stations.len {
        if bytes_eq(stations[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_line_idx(lines: const MetroLine[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < lines.len {
        if bytes_eq(lines[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

fn line_station_pos(ln: const MetroLine&, station_id: const u8[:]) -> i64 {
    if station_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < ln.stations.len {
        if bytes_eq(ln.stations[idx], station_id) { return idx; }
        idx += 1;
    }
    -1
}

fn line_has_station(ln: const MetroLine&, station_id: const u8[:]) -> bool {
    line_station_pos(ln, station_id) >= 0
}

fn stop_index_for_line(ln: const MetroLine&) -> i64 {
    if ln.stations.len == 0 { return 0; }
    if ln.status == MetroLineStatus.Done { return ln.stations.len - 1; }
    if ln.has_at {
        let pos = line_station_pos(ln, ln.at);
        if pos >= 0 { return pos; }
    }
    0
}

fn station_passed_by_line(ln: const MetroLine&, station_id: const u8[:]) -> bool {
    let pos = line_station_pos(ln, station_id);
    if pos < 0 { return false; }
    match ln.status {
        Idle => false,
        Done => true,
        Running => pos <= stop_index_for_line(ln),
    }
}

fn line_is_at_station(ln: const MetroLine&, station_id: const u8[:]) -> bool {
    ln.status == MetroLineStatus.Running && ln.has_at && bytes_eq(ln.at, station_id)
}

// --- Exact 45-Degree Diagonal Geometry (1:1 Port of agent_metro_map.rs) ---

struct MetroSegmentPts {
    pts: kgpui::Point[..24] = [],
}

// Build a straight or true 45-degree diagonal segment preserving exact kink vertices (p0, k1, 14 diag, k2, p1).
fn build_metro_45_segment(p0: kgpui::Point, p1: kgpui::Point) -> MetroSegmentPts {
    var out = MetroSegmentPts { pts: [] };
    let dx = p1.x - p0.x;
    let dy = p1.y - p0.y;
    let adx = abs(dx);
    let ady = abs(dy);

    if adx < 1.5 || ady < 1.5 {
        var i: i64 = 0;
        while i <= 16 {
            let t = (i as f32) / 16.0;
            out.pts.push(kui_ui::point(p0.x + dx * t, p0.y + dy * t));
            i += 1;
        }
        return out;
    }

    let diag = min(adx, ady);
    let sx: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
    let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };

    // Split excess straight run symmetrically at both ends so the diagonal is strictly 45 degrees.
    var k1x = p0.x;
    var k1y = p0.y;
    var k2x = p1.x;
    var k2y = p1.y;
    if ady >= adx {
        let stub = (ady - diag) * 0.5;
        k1y = p0.y + sy * stub;
        k2y = p1.y - sy * stub;
    } else {
        let stub = (adx - diag) * 0.5;
        k1x = p0.x + sx * stub;
        k2x = p1.x - sx * stub;
    }

    out.pts.push(p0);
    let len0 = sqrt((k1x - p0.x) * (k1x - p0.x) + (k1y - p0.y) * (k1y - p0.y));
    if len0 > 1.0 {
        out.pts.push(kui_ui::point(k1x, k1y));
    }
    var step: i64 = 1;
    while step <= 14 {
        let t = (step as f32) / 14.0;
        out.pts.push(kui_ui::point(k1x + (k2x - k1x) * t, k1y + (k2y - k1y) * t));
        step += 1;
    }
    let len2 = sqrt((p1.x - k2x) * (p1.x - k2x) + (p1.y - k2y) * (p1.y - k2y));
    if len2 > 1.0 {
        out.pts.push(p1);
    }
    out
}

fn sample_polyline_at(pts: const kgpui::Point[:], frac_in: f32) -> kgpui::Point {
    if pts.len == 0 { return kui_ui::point(40.0, 40.0); }
    if pts.len < 2 { return pts[0]; }
    let frac = kui_ui::clamp01(frac_in);
    let total = (pts.len - 1) as f32;
    let f_idx = frac * total;
    let idx = min(pts.len - 2, max(0, floor(f_idx) as i64));
    let u = kui_ui::clamp01(f_idx - idx);
    kui_ui::point(
        pts[idx].x + (pts[idx + 1].x - pts[idx].x) * u,
        pts[idx].y + (pts[idx + 1].y - pts[idx].y) * u,
    )
}

fn paint_offset_polyline(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    stroke_w: f32,
    color: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    var pb = kui_ui::PathBuilder { .. };
    var idx: i64 = 0;
    while idx < pts.len {
        if idx == 0 {
            pb.move_to(pts[idx]);
        } else {
            pb.line_to(pts[idx]);
        }
        idx += 1;
    }
    pb.stroke_into(dl, stroke_w, color, true);
}

fn paint_partial_polyline(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    frac_in: f32,
    stroke_w: f32,
    color: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    let total = (pts.len - 1) as f32;
    let limit = max(0.0, kui_ui::clamp01(frac_in) * total);
    let full_end = min(pts.len - 1, floor(limit) as i64);
    let rem = limit - full_end;

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(pts[0]);
    var idx: i64 = 1;
    while idx <= full_end {
        pb.line_to(pts[idx]);
        idx += 1;
    }
    if full_end + 1 < pts.len && rem > 0.01 {
        let nx = pts[full_end].x + (pts[full_end + 1].x - pts[full_end].x) * rem;
        let ny = pts[full_end].y + (pts[full_end + 1].y - pts[full_end].y) * rem;
        pb.line_to(kui_ui::point(nx, ny));
    }
    pb.stroke_into(dl, stroke_w, color, true);
}

fn paint_ahead_pulse(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    phase: f32,
    color: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    let total = (pts.len - 1) as f32;
    let head = kui::pro_ease(phase) * total;
    let span = max(2.5, total * 0.34);
    var idx: i64 = 0;
    while idx + 1 < pts.len {
        let mid = (idx as f32) + 0.5;
        let dist = abs(mid - head);
        if dist <= span {
            let falloff = kui_ui::clamp01(1.0 - dist / span);
            let alpha = falloff * falloff * 0.85;
            var seg = kui_ui::PathBuilder { .. };
            seg.move_to(pts[idx]);
            seg.line_to(pts[idx + 1]);
            seg.stroke_into(dl, 2.8, color.opacity(alpha), true);
        }
        idx += 1;
    }
}

// --- Default 21-Station, 6-Line "Ship v2.4" Network (1:1 Rust Parity) ---

fn default_metro_stations() -> MetroStation[..48] {
    var out: MetroStation[..48] = [];
    let t_github: (const u8[:])[1] = ["GitHub"];
    let t_notion: (const u8[:])[1] = ["Notion"];
    let t_linear: (const u8[:])[1] = ["Linear"];
    let t_figma: (const u8[:])[1] = ["Figma"];
    let t_lin_slack: (const u8[:])[2] = ["Linear", "Slack"];
    let t_not_slack: (const u8[:])[2] = ["Notion", "Slack"];
    let t_gh_lin: (const u8[:])[2] = ["GitHub", "Linear"];
    let t_gh_slack: (const u8[:])[2] = ["GitHub", "Slack"];

    out.push(
        station_new("question", "Question", 0, 0)
            .label_above()
            .with_detail("Clarify scope and breaking API constraints for v2.4."),
    );
    out.push(
        station_new("search", "Search", 1, 0)
            .label_above()
            .with_detail("Index recent checkout and webhook commits.")
            .with_tools(t_github),
    );
    out.push(
        station_new("docs", "Read docs", 2, 0)
            .label_above()
            .with_detail("Cross-check SDK migration guide in Notion.")
            .with_tools(t_notion),
    );
    out.push(
        station_new("brief", "Brief", 0, 2)
            .with_detail("Initialize v2.4 release manifest and target Friday window.")
            .with_tools(t_linear),
    );
    out.push(
        station_new("split", "Split work", 1, 2)
            .with_detail("Interchange where Planner dispatches Coder and Writer.")
            .with_tools(t_lin_slack),
    );
    out.push(
        station_new("branch", "Branch", 2, 1)
            .label_above()
            .with_detail("Create release/v2.4 branch and lock dependency pins.")
            .with_tools(t_github),
    );
    out.push(
        station_new("fix", "Write fix", 3, 1)
            .label_above()
            .with_detail("Interchange merging Researcher findings into Coder patch.")
            .with_tools(t_github),
    );
    out.push(
        station_new("tests", "Tests", 4, 1)
            .label_above()
            .with_detail("Run 412 unit and integration assertions."),
    );
    out.push(
        station_new("track", "Track", 3, 2)
            .with_detail("Monitor parallel milestones across engineering and docs."),
    );
    out.push(
        station_new("notes", "Draft notes", 2, 3)
            .with_detail("Draft customer-facing v2.4 changelog highlights.")
            .with_tools(t_notion),
    );
    out.push(
        station_new("shots", "Screenshots", 3, 3)
            .with_detail("Capture clean light and dark UI release visuals.")
            .with_tools(t_figma),
    );
    out.push(
        station_new("proof", "Proofread", 4, 3)
            .with_detail("Interchange handing verified release copy to Support.")
            .with_tools(t_not_slack),
    );
    out.push(
        station_new("help", "Help article", 5, 4)
            .with_detail("Update help-center billing & team permissions articles."),
    );
    out.push(
        station_new("translate", "Translate", 6, 4)
            .with_detail("Localize release documentation into Chinese and Japanese."),
    );
    out.push(
        station_new("publish", "Publish docs", 7, 4)
            .with_detail("Stage and publish documentation portal updates."),
    );
    out.push(
        station_new("review", "Review", 5, 2)
            .with_detail("Central 4-line interchange joining Planner, Coder, Writer, and QA.")
            .with_tools(t_gh_lin),
    );
    out.push(
        station_new("e2e", "E2E tests", 7, 3)
            .with_detail("Run full browser checkout and SSO smoke suite."),
    );
    out.push(
        station_new("load", "Load test", 8, 3)
            .with_detail("Verify p99 latency under 5,000 req/s synthetic traffic."),
    );
    out.push(
        station_new("staging", "Staging", 6, 2)
            .with_detail("Deploy release candidate to staging cluster."),
    );
    out.push(
        station_new("signoff", "Sign-off", 8, 2)
            .with_status(MetroStationStatus.Waiting)
            .with_detail("Release candidate v2.4 passed staging & E2E checks. Approve final production rollout?")
            .with_tools(t_gh_slack),
    );
    out.push(
        station_new("prod", "Production", 9, 1)
            .label_above()
            .with_detail("Promote v2.4 across global production regions."),
    );
    out
}

fn default_metro_lines() -> MetroLine[..16] {
    var out: MetroLine[..16] = [];
    let planner_stops: (const u8[:])[7] = [
        "brief", "split", "track", "review", "staging", "signoff", "prod",
    ];
    let coder_stops: (const u8[:])[5] = ["split", "branch", "fix", "tests", "review"];
    let writer_stops: (const u8[:])[5] = ["split", "notes", "shots", "proof", "review"];
    let researcher_stops: (const u8[:])[4] = ["question", "search", "docs", "fix"];
    let qa_stops: (const u8[:])[4] = ["review", "e2e", "load", "signoff"];
    let support_stops: (const u8[:])[4] = ["proof", "help", "translate", "publish"];

    out.push(
        line_new("planner", "Planner", "Claude Opus 5.5", planner_stops)
            .with_at("staging")
            .with_status(MetroLineStatus.Running),
    );
    out.push(
        line_new("coder", "Coder", "GPT-5.5 Codex", coder_stops)
            .with_status(MetroLineStatus.Done),
    );
    out.push(
        line_new("writer", "Writer", "Gemini 3 Pro", writer_stops)
            .with_at("proof")
            .with_status(MetroLineStatus.Running),
    );
    out.push(
        line_new("researcher", "Researcher", "Claude Sonnet 5.5", researcher_stops)
            .with_status(MetroLineStatus.Done),
    );
    out.push(
        line_new("qa", "QA", "GPT-5.5", qa_stops)
            .with_at("load")
            .with_status(MetroLineStatus.Running),
    );
    out.push(
        line_new("support", "Support", "Gemini 3 Flash", support_stops)
            .with_at("help")
            .with_status(MetroLineStatus.Running),
    );
    out
}

fn default_metro_network() -> MetroStation[..48], MetroLine[..16] {
    return default_metro_stations(), default_metro_lines();
}

// --- Main AgentMetroMap State Struct ---

struct AgentMetroMap {
    id_buf: u8[..40] = [],
    has_title: bool = false,
    title_buf: u8[..56] = [],
    stations: MetroStation[..48] = [],
    lines: MetroLine[..16] = [],
    custom_data: bool = false,
    train_slides: kui_ui::Slide[..16] = [],
    hover_kind: MetroHoverKind = MetroHoverKind.None,
    hover_id: u8[..40] = [],
    modal_kind: MetroModalKind = MetroModalKind.None,
    modal_id: u8[..40] = [],
    last_modal_kind: MetroModalKind = MetroModalKind.None,
    last_modal_id: u8[..40] = [],
    toast_active: bool = false,
    toast_approved: bool = true,
    toast_station_id: u8[..40] = [],
    toast_station_label: u8[..56] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_secs: f64 = 0.0,
    measured_width: f32 = 780.0,
    event_log: AgentMetroMapEvent[..16] = [],
}

fn id_str(m: const AgentMetroMap&) -> const u8[:] {
    if m.id_buf.len > 0 { return m.id_buf; }
    "agent-metro-map"
}

fn push_event(m: AgentMetroMap&, ev: AgentMetroMapEvent) {
    if m.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < m.event_log.len {
            m.event_log[idx] = m.event_log[idx + 1];
            idx += 1;
        }
        m.event_log.resize(MAX_EVENTS - 1);
    }
    m.event_log.push(ev);
}

fn rebuild_train_slides(m: AgentMetroMap&) {
    m.train_slides.resize(0);
    var li: i64 = 0;
    while li < m.lines.len {
        let stop_i = stop_index_for_line(m.lines[li]) as f32;
        m.train_slides.push(kui_ui::slide_new(stop_i));
        li += 1;
    }
}

fn ensure_train_slides(m: AgentMetroMap&) {
    if m.train_slides.len != m.lines.len {
        rebuild_train_slides(m);
    }
}

// --- Public Constructor, Builders & Domain Methods (1:1 Rust Parity) ---

// Create a live `AgentMetroMap` initialized with the 6-line, 21-station "Ship v2.4" release route.
fn new(id: const u8[:] = "agent-metro-map") -> AgentMetroMap {
    let clean_id = if id.len > 0 { id } else { "agent-metro-map" };
    let stations, lines = default_metro_network();
    var out = AgentMetroMap {
        id_buf: buf40(clean_id),
        has_title: false,
        title_buf: [],
        stations: stations,
        lines: lines,
        custom_data: false,
        train_slides: [],
        hover_kind: MetroHoverKind.None,
        hover_id: [],
        modal_kind: MetroModalKind.None,
        modal_id: [],
        last_modal_kind: MetroModalKind.None,
        last_modal_id: [],
        toast_active: false,
        toast_approved: true,
        toast_station_id: [],
        toast_station_label: [],
        toast_timer: kui::ProToastTimer {},
        loading: false,
        empty: false,
        boot_secs: kui_ui::now_secs(),
        measured_width: 780.0,
        event_log: [],
    };
    rebuild_train_slides(out);
    out
}

fn with_title(m: AgentMetroMap, title: const u8[:]) -> AgentMetroMap {
    var out = m;
    out.has_title = true;
    out.title_buf = buf56(title);
    out
}

fn with_stations(m: AgentMetroMap, stations: const MetroStation[:]) -> AgentMetroMap {
    var out = m;
    out.custom_data = true;
    out.stations.resize(0);
    if stations.len == 0 {
        out.empty = true;
    } else {
        let n = min(stations.len, MAX_STATIONS);
        var idx: i64 = 0;
        while idx < n {
            out.stations.push(stations[idx]);
            idx += 1;
        }
    }
    out
}

fn with_lines(m: AgentMetroMap, lines: const MetroLine[:]) -> AgentMetroMap {
    var out = m;
    out.custom_data = true;
    out.lines.resize(0);
    if lines.len == 0 {
        out.empty = true;
    } else {
        let n = min(lines.len, MAX_LINES);
        var idx: i64 = 0;
        while idx < n {
            out.lines.push(lines[idx]);
            idx += 1;
        }
    }
    rebuild_train_slides(out);
    out
}

fn with_loading(m: AgentMetroMap, loading: bool) -> AgentMetroMap {
    var out = m;
    out.loading = loading;
    out
}

fn with_empty(m: AgentMetroMap, empty: bool) -> AgentMetroMap {
    var out = m;
    out.empty = empty;
    out
}

fn set_loading(m: AgentMetroMap&, loading: bool) {
    m.loading = loading;
}

fn is_loading(m: const AgentMetroMap&) -> bool {
    m.loading
}

fn set_empty(m: AgentMetroMap&, empty: bool) {
    m.empty = empty;
}

fn is_empty(m: const AgentMetroMap&) -> bool {
    m.empty || m.stations.len == 0 || m.lines.len == 0
}

fn events(m: const AgentMetroMap&) -> const AgentMetroMapEvent[:] {
    m.event_log
}

fn clear_events(m: AgentMetroMap&) {
    m.event_log.resize(0);
}

// Approve or reject a `Waiting` station and advance any trains waiting at or just before it.
fn resolve_station(m: AgentMetroMap&, station_id: const u8[:], approved: bool) {
    ensure_train_slides(m);
    let rm = kui::disabled_motion();
    let target = buf40(station_id);
    var st_label = buf56(station_id);

    let si = find_station_idx(m.stations, target);
    if si >= 0 {
        st_label = m.stations[si].label;
        m.stations[si].status = if approved {
            MetroStationStatus.Normal
        } else {
            MetroStationStatus.Failed
        };
    }

    if approved {
        var li: i64 = 0;
        while li < m.lines.len {
            let pos = line_station_pos(m.lines[li], target);
            if pos >= 0 && m.lines[li].stations.len > 0 {
                let cur = stop_index_for_line(m.lines[li]);
                if cur + 1 >= pos {
                    let last_idx = m.lines[li].stations.len - 1;
                    let next_idx = min(pos + 1, last_idx);
                    m.lines[li].has_at = true;
                    m.lines[li].at = m.lines[li].stations[next_idx];
                    if next_idx + 1 >= m.lines[li].stations.len {
                        m.lines[li].status = MetroLineStatus.Done;
                    }
                    if li < m.train_slides.len {
                        m.train_slides[li].duration(next_idx, 0.55, rm);
                    }
                }
            }
            li += 1;
        }
    }

    m.modal_kind = MetroModalKind.None;
    m.modal_id.resize(0);
    m.toast_active = true;
    m.toast_approved = approved;
    m.toast_station_id = target;
    m.toast_station_label = st_label;
    m.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
    push_event(m, AgentMetroMapEvent.StationApproved {
        station_id: target,
        approved: approved,
    });
}

// Advance active trains by one station stop, pausing respectfully at `Waiting` stations.
// Never overwrites custom station/line data.
fn advance_trains(m: AgentMetroMap&) {
    ensure_train_slides(m);
    let rm = kui::disabled_motion();
    var any_advanced = false;

    var li: i64 = 0;
    while li < m.lines.len {
        if m.lines[li].status == MetroLineStatus.Idle && m.lines[li].stations.len > 0 {
            m.lines[li].status = MetroLineStatus.Running;
            m.lines[li].has_at = true;
            m.lines[li].at = m.lines[li].stations[0];
            if li < m.train_slides.len {
                m.train_slides[li].duration(0.0, 0.45, rm);
            }
            any_advanced = true;
            li += 1;
            continue;
        }
        if m.lines[li].status == MetroLineStatus.Running && m.lines[li].stations.len > 0 {
            let cur = stop_index_for_line(m.lines[li]);
            let cur_id = m.lines[li].stations[cur];
            let cur_si = find_station_idx(m.stations, cur_id);
            let blocked_here = cur_si >= 0 && m.stations[cur_si].status == MetroStationStatus.Waiting;
            if blocked_here {
                li += 1;
                continue;
            }
            if cur + 1 < m.lines[li].stations.len {
                let next_idx = cur + 1;
                let next_id = m.lines[li].stations[next_idx];
                m.lines[li].has_at = true;
                m.lines[li].at = next_id;
                let next_si = find_station_idx(m.stations, next_id);
                let next_waiting = next_si >= 0 && m.stations[next_si].status == MetroStationStatus.Waiting;
                if next_idx + 1 >= m.lines[li].stations.len && !next_waiting {
                    m.lines[li].status = MetroLineStatus.Done;
                }
                if li < m.train_slides.len {
                    m.train_slides[li].duration(next_idx, 0.55, rm);
                }
                any_advanced = true;
            }
        }
        li += 1;
    }

    if !any_advanced && !m.custom_data {
        let stations, lines = default_metro_network();
        m.stations = stations;
        m.lines = lines;
        if m.train_slides.len != m.lines.len {
            rebuild_train_slides(m);
        } else {
            var ri: i64 = 0;
            while ri < m.lines.len {
                let target_pos = stop_index_for_line(m.lines[ri]) as f32;
                m.train_slides[ri].duration(target_pos, 0.45, rm);
                ri += 1;
            }
        }
    }
}

// --- Elevation & Tactile Button Helpers (1:1 Rust pro_chrome.rs) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile_el(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    is_sel: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), is_sel, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(is_sel)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_pro_small_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let bg_rest = if primary { p.primary } else { p.card };
    let bg_hov = if primary {
        kui::pro_mix_color(p.primary, p.on_primary, 0.12)
    } else {
        p.chip_hover
    };
    let fg_c = if primary { p.on_primary } else { p.ink };
    let bdr_c = if primary { kgpui::transparent_black() } else { p.line_strong };

    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(bg_rest, bg_hov, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var content = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        content = content.child(kui::pro_icon(ui, icon, 13.0, fg_c).flex_none());
    }
    content = content.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(face_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(content);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_pro_close_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let dy: f32 = if rm { 0.0 } else { 0.4 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(24.0)
        .rounded(7.0)
        .bg(face_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, fg)),
        )
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe: slices + while loops, never local `e`) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    inner_w: f32,
    boot_secs: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - boot_secs) as f32) * 1000.0;
    let phase = fract(elapsed_ms / 1200.0);
    if !rm {
        ui.request_animation_frame();
    }
    let right_bar_w = min(320.0, max(120.0, inner_w - 140.0));
    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .busy(true)
        .w_full()
        .max_w(960.0)
        .p(20.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_between()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 120.0, 20.0, 6.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, right_bar_w, 26.0, 7.0, phase)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 720.0, 380.0, 10.0, phase).w_full());

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_box = kui_ui::div(ui)
        .id_u64(empty_eid(base))
        .w_full()
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No metro routes configured", "暂无地铁运行线路"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Define transit lines and interchange stations to visualize multi-agent progress.",
                    "配置智能体运行线路与换乘站点后，即可在此直观追踪列车进度与审批节点。",
                ),
            )
            .max_w(320.0)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .max_w(960.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(empty_box);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_legend_bar(
    ui: kui_ui::Ui&,
    base: u64,
    lines: const MetroLine[:],
    leg_ops: const f32[:],
    modal_kind: MetroModalKind,
    modal_id: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let chip_surface = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) };
    var legend = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    var li: i64 = 0;
    while li < lines.len {
        let ln = lines[li];
        let lcol = metro_line_color(li, ln, p);
        let is_sel = modal_kind == MetroModalKind.Line && bytes_eq(modal_id, ln.id);
        let leg_op = if li < leg_ops.len { leg_ops[li] } else { 1.0 };
        let pill_id = legend_pill_eid(base, ln.id);

        let inner = kui_ui::div(ui)
            .h(28.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::div(ui).w(12.0).h(3.0).rounded(1.5).bg(lcol).flex_none())
            .child(
                kui_ui::div(ui)
                    .size(18.0)
                    .rounded(5.0)
                    .bg(p.logo_tile)
                    .border_1()
                    .border_color(p.line)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::brand_mark_el(ui, infer_provider_brand(ln.model), 11.0, p.ink)),
            )
            .child(
                kui_ui::text_el(ui, ln.name)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            );

        let pill = build_tactile_el(
            ui,
            pill_id,
            str(ln.name, ", ", ln.model),
            7.0,
            chip_surface,
            kui::pro_mix_color(chip_surface, lcol, if p.dark { 0.12 } else { 0.06 }),
            if is_sel { lcol.opacity(0.65) } else { p.line },
            p.line_strong,
            is_sel,
            inner,
            p,
            rm,
        )
        .opacity(leg_op);

        legend = legend.child(pill);
        li += 1;
    }
    legend
}

fn paint_rails_and_locate_trains(
    stations: const MetroStation[:],
    lines: const MetroLine[:],
    st_x: const f32[:],
    st_y: const f32[:],
    line_ops: const f32[:],
    train_positions: const f32[:],
    light_phase: f32,
    rm: bool,
    p: kui::ProPalette,
    dl: kui_ui::DrawList&,
    train_x: f32[>..]& ,
    train_y: f32[>..]& ,
    train_vis: f32[>..]& ,
    train_active: bool[>..]& ,
) {
    var li: i64 = 0;
    while li < lines.len {
        let ln = lines[li];
        let lcol = metro_line_color(li, ln, p);
        let vis = if li < line_ops.len { line_ops[li] } else { 1.0 };
        let train_pos = if li < train_positions.len { train_positions[li] } else { 0.0 };

        var seg_count: i64 = 0;
        var seg_pts_list: MetroSegmentPts[..24] = [];
        var seg_idx: i64 = 0;
        while seg_idx + 1 < ln.stations.len {
            let ia = find_station_idx(stations, ln.stations[seg_idx]);
            let ib = find_station_idx(stations, ln.stations[seg_idx + 1]);
            if ia >= 0 && ib >= 0 {
                let seg_pts = build_metro_45_segment(
                    kui_ui::point(st_x[ia], st_y[ia]),
                    kui_ui::point(st_x[ib], st_y[ib]),
                );
                // Base faint ahead rail
                paint_offset_polyline(dl, seg_pts.pts, 2.35, lcol.opacity(0.24 * vis));

                // Solid completed stretch behind train
                let fill_frac = match ln.status {
                    Idle => 0.0,
                    Done => 1.0,
                    Running => kui_ui::clamp01(train_pos - seg_count),
                };
                if fill_frac > 0.01 {
                    paint_partial_polyline(dl, seg_pts.pts, fill_frac, 2.45, lcol.opacity(0.95 * vis));
                }

                // Traveling light ahead of active train on the immediate upcoming segment
                if ln.status == MetroLineStatus.Running && vis > 0.5 && !rm {
                    let cur_seg = floor(train_pos) as i64;
                    if seg_count == cur_seg {
                        paint_ahead_pulse(dl, seg_pts.pts, light_phase, lcol.opacity(vis));
                    }
                }

                if seg_pts_list.len < MAX_STOPS_PER_LINE {
                    seg_pts_list.push(seg_pts);
                }
                seg_count += 1;
            }
            seg_idx += 1;
        }

        if ln.status == MetroLineStatus.Running && ln.stations.len > 0 {
            var pt = kui_ui::point(40.0, 40.0);
            if seg_pts_list.len == 0 {
                let s0 = find_station_idx(stations, ln.stations[0]);
                if s0 >= 0 {
                    pt = kui_ui::point(st_x[s0], st_y[s0]);
                }
            } else {
                let si = min(seg_pts_list.len - 1, max(0, floor(train_pos) as i64));
                let frac = kui_ui::clamp01(train_pos - si);
                pt = sample_polyline_at(seg_pts_list[si].pts, frac);
            }
            train_x.push(pt.x);
            train_y.push(pt.y);
            train_vis.push(vis);
            train_active.push(true);
        } else {
            train_x.push(0.0);
            train_y.push(0.0);
            train_vis.push(0.0);
            train_active.push(false);
        }
        li += 1;
    }
}

fn add_station_markers(
    ui: kui_ui::Ui&,
    base: u64,
    stage_in: kui_ui::El,
    stations: const MetroStation[:],
    lines: const MetroLine[:],
    st_x: const f32[:],
    st_y: const f32[:],
    st_counts: const i64[:],
    st_ops: const f32[:],
    inner_w: f32,
    breathe: f32,
    custom_data: bool,
    modal_kind: MetroModalKind,
    modal_id: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stage = stage_in;
    let lbl_fs: f32 = if inner_w < 540.0 { 10.5 } else { 11.5 };
    let box_w: f32 = 96.0;

    var si: i64 = 0;
    while si < stations.len {
        let st = stations[si];
        let sx = st_x[si];
        let sy = st_y[si];
        let count = if si < st_counts.len { st_counts[si] } else { 1 };
        let is_hub = count >= 2;
        let dot_side: f32 = if is_hub { 13.0 } else { 9.5 };

        var primary_col = p.blue;
        var found_col = false;
        var any_passed = false;
        var any_here = false;
        var li: i64 = 0;
        while li < lines.len {
            if line_has_station(lines[li], st.id) {
                if !found_col {
                    primary_col = metro_line_color(li, lines[li], p);
                    found_col = true;
                }
                if station_passed_by_line(lines[li], st.id) { any_passed = true; }
                if line_is_at_station(lines[li], st.id) { any_here = true; }
            }
            li += 1;
        }

        let st_completed = st.status == MetroStationStatus.Normal && any_passed && !any_here;
        let st_op = if si < st_ops.len { st_ops[si] } else { 1.0 };

        let ring_bg = match st.status {
            Waiting => p.amber_soft,
            Failed => p.red_soft,
            Normal => p.card,
        };
        let ring_border = match st.status {
            Waiting => p.amber,
            Failed => p.red,
            Normal => if is_hub {
                if any_passed { p.ink.opacity(0.75) } else { p.muted.opacity(0.45) }
            } else {
                if any_passed { primary_col } else { primary_col.opacity(0.36) }
            },
        };

        let disp_lbl = resolve_station_display_label(ui, custom_data, st.id, st.label);
        let is_sel = modal_kind == MetroModalKind.Station && bytes_eq(modal_id, st.id);

        var marker_wrap = kui_ui::div(ui)
            .size(22.0)
            .relative()
            .flex_row()
            .items_center()
            .justify_center();

        if st.status == MetroStationStatus.Waiting && !rm {
            let halo = 15.0 + 5.0 * breathe;
            let offset = (22.0 - halo) * 0.5;
            marker_wrap = marker_wrap.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(offset)
                    .top(offset)
                    .size(halo)
                    .rounded_full()
                    .bg(p.amber.opacity(0.24 * (1.0 - breathe * 0.4))),
            );
        }

        if st_completed {
            let disc_sz = max(dot_side, 12.5);
            marker_wrap = marker_wrap.child(
                kui_ui::div(ui)
                    .size(disc_sz)
                    .rounded_full()
                    .bg(p.card)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_check_draw(
                        ui,
                        station_chk_eid(base, st.id),
                        true,
                        12.0,
                        false,
                        primary_col,
                    )),
            );
        } else {
            marker_wrap = marker_wrap.child(
                kui_ui::div(ui)
                    .size(dot_side)
                    .rounded_full()
                    .bg(ring_bg)
                    .border_2()
                    .border_color(ring_border),
            );
        }

        let hit_btn = build_tactile_el(
            ui,
            station_eid(base, st.id),
            disp_lbl,
            11.0,
            kgpui::transparent_black(),
            p.hover.opacity(0.65),
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            is_sel,
            marker_wrap,
            p,
            rm,
        )
        .size(22.0);

        let lbl_col = if st.status == MetroStationStatus.Waiting {
            p.amber_ink
        } else if any_passed {
            p.ink
        } else {
            p.muted
        };
        let label_patch = kui_ui::div(ui)
            .px_pad(3.5)
            .max_w(box_w)
            .rounded(4.0)
            .bg(p.card.opacity(0.92))
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, disp_lbl)
                    .max_w(box_w - 7.0)
                    .text_size(lbl_fs)
                    .line_height(15.0)
                    .font_medium()
                    .text_color(lbl_col)
                    .truncate(),
            );

        let lx = kui_ui::clampf(sx - box_w * 0.5, 0.0, max(0.0, inner_w - box_w));
        let above = st.label_side == MetroLabelSide.Above;
        let ly = max(2.0, if above { sy - 27.0 } else { sy - 11.0 });

        var node_wrap = kui_ui::div(ui)
            .absolute()
            .left(lx)
            .top(ly)
            .w(box_w)
            .opacity(st_op)
            .flex_col()
            .items_center()
            .gap(1.0);
        if above {
            node_wrap = node_wrap.child(label_patch).child(hit_btn);
        } else {
            node_wrap = node_wrap.child(hit_btn).child(label_patch);
        }
        stage = stage.child(node_wrap);
        si += 1;
    }
    stage
}

fn add_train_chips(
    ui: kui_ui::Ui&,
    base: u64,
    stage_in: kui_ui::El,
    lines: const MetroLine[:],
    train_x: const f32[:],
    train_y: const f32[:],
    train_vis: const f32[:],
    train_active: const bool[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stage = stage_in;
    var li: i64 = 0;
    while li < lines.len {
        if li < train_active.len && train_active[li] {
            let ln = lines[li];
            let lcol = metro_line_color(li, ln, p);
            let seed = metro_avatar_seed(ln.model, ln.name, ln.id);
            let avatar_inner = kui_ui::div(ui)
                .size(22.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::agent_avatar(ui, seed, 22.0, lcol, true));

            let chip = build_tactile_el(
                ui,
                train_eid(base, ln.id),
                str(ln.id, " train"),
                7.0,
                p.card,
                p.hover,
                kgpui::transparent_black(),
                lcol.opacity(0.55),
                false,
                avatar_inner,
                p,
                rm,
            )
            .size(22.0)
            .absolute()
            .left(train_x[li] - 11.0)
            .top(train_y[li] - 11.0)
            .opacity(train_vis[li])
            .shadow(pro_card_shadow_token(p.dark));

            stage = stage.child(chip);
        }
        li += 1;
    }
    stage
}

fn build_tool_chips(ui: kui_ui::Ui&, st: const MetroStation&, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui).flex_row().flex_wrap().gap(5.0);
    var ti: i64 = 0;
    while ti < st.tools.len {
        let tool_name = st.tools[ti];
        row = row.child(
            kui_ui::div(ui)
                .h(22.0)
                .pl(4.0)
                .pr(7.0)
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_app_tile(ui, tool_name, 14.0))
                .child(
                    kui_ui::text_el(ui, tool_name)
                        .text_size(11.5)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                ),
        );
        ti += 1;
    }
    row
}

fn build_serving_lines_list(
    ui: kui_ui::Ui&,
    station_id: const u8[:],
    lines: const MetroLine[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(5.0);
    var li: i64 = 0;
    while li < lines.len {
        let ln = lines[li];
        if line_has_station(ln, station_id) {
            let lcol = metro_line_color(li, ln, p);
            list = list.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(kui_ui::div(ui).w(10.0).h(3.0).rounded(1.5).bg(lcol).flex_none())
                    .child(kui::brand_mark_el(ui, infer_provider_brand(ln.model), 12.0, p.ink))
                    .child(
                        kui_ui::text_el(ui, ln.name)
                            .text_size(12.0)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap(),
                    )
                    .child(kui_ui::div(ui).flex_1())
                    .child(
                        kui_ui::text_el(ui, ln.model)
                            .text_size(11.5)
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    ),
            );
        }
        li += 1;
    }
    list
}

fn build_station_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    st: const MetroStation&,
    lines: const MetroLine[:],
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let disp_label = resolve_station_display_label(ui, custom_data, st.id, st.label);

    var serving_count: i64 = 0;
    var any_here = false;
    var any_passed = false;
    var li: i64 = 0;
    while li < lines.len {
        if line_has_station(lines[li], st.id) {
            serving_count += 1;
            if line_is_at_station(lines[li], st.id) { any_here = true; }
            if station_passed_by_line(lines[li], st.id) { any_passed = true; }
        }
        li += 1;
    }
    let is_interchange = serving_count >= 2;

    var st_text: const u8[:] = kui::tr(ui, "Upcoming", "前方站点");
    var st_bg = p.chip;
    var st_fg = p.muted;
    var st_passed_chk = false;
    match st.status {
        Waiting => {
            st_text = kui::tr(ui, "Needs approval", "等待批准");
            st_bg = p.amber_soft;
            st_fg = p.amber_ink;
        },
        Failed => {
            st_text = kui::tr(ui, "Failed", "失败");
            st_bg = p.red_soft;
            st_fg = p.red_ink;
        },
        Normal => {
            if any_here {
                st_text = kui::tr(ui, "Train at station", "智能体在此站");
                st_bg = p.accent_soft;
                st_fg = p.blue;
            } else if any_passed {
                st_text = kui::tr(ui, "Passed", "已通过");
                st_bg = p.green_soft;
                st_fg = p.green_ink;
                st_passed_chk = true;
            }
        },
    }

    var title_group = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, disp_label)
                .text_size(14.0)
                .font_medium()
                .text_color(p.strong)
                .truncate(),
        );
    if is_interchange {
        title_group = title_group.child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .rounded(4.0)
                .bg(p.chip)
                .flex_none()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Interchange", "换乘交汇站"))
                        .text_size(10.5)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
    }

    var status_pill = kui_ui::div(ui)
        .h(19.0)
        .px_pad(6.0)
        .rounded(4.0)
        .bg(st_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.5);
    if st_passed_chk {
        status_pill = status_pill.child(kui::pro_check_draw(
            ui,
            st_dlg_chk_eid(base, st.id),
            true,
            12.0,
            false,
            st_fg,
        ));
    }
    status_pill = status_pill.child(
        kui_ui::text_el(ui, st_text)
            .text_size(11.0)
            .font_medium()
            .text_color(st_fg)
            .whitespace_nowrap(),
    );

    let close_btn = build_pro_close_btn(
        ui,
        close_station_eid(base),
        kui::tr(ui, "Close station card", "关闭站点详情"),
        p,
        rm,
    );

    // Explicit `.id_u64(station_dialog_eid(base))` captures hits inside the dialog so blank space
    // clicks do NOT bubble up to `scrim_eid` and dismiss the modal.
    var dialog = kui_ui::div(ui)
        .id_u64(station_dialog_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(disp_label)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(title_group)
                .child(status_pill)
                .child(close_btn),
        );

    if st.detail.len > 0 {
        dialog = dialog.child(
            kui_ui::text_el(ui, st.detail)
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.text),
        );
    }

    if st.tools.len > 0 {
        dialog = dialog.child(build_tool_chips(ui, st, p));
    }

    dialog = dialog.child(build_serving_lines_list(ui, st.id, lines, p));

    if st.status == MetroStationStatus.Waiting {
        dialog = dialog.child(
            kui_ui::div(ui)
                .w_full()
                .pt(8.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .justify_end()
                .gap(6.0)
                .child(build_pro_small_btn(
                    ui,
                    reject_station_eid(base),
                    kui::tr(ui, "Reject", "拒绝"),
                    false,
                    kui::ProIcon.Close,
                    false,
                    p,
                    rm,
                ))
                .child(build_pro_small_btn(
                    ui,
                    approve_station_eid(base),
                    kui::tr(ui, "Approve", "批准放行"),
                    true,
                    kui::ProIcon.Check,
                    true,
                    p,
                    rm,
                )),
        );
    }

    dialog
}

fn build_line_stops_list(
    ui: kui_ui::Ui&,
    base: u64,
    ln: const MetroLine&,
    lcol: kgpui::Hsla,
    stations: const MetroStation[:],
    custom_data: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cur_idx = stop_index_for_line(ln);
    var stops = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0);

    var si: i64 = 0;
    while si < ln.stations.len {
        let st_id = ln.stations[si];
        let found = find_station_idx(stations, st_id);
        let st_label: const u8[:] = if found >= 0 {
            resolve_station_display_label(ui, custom_data, stations[found].id, stations[found].label)
        } else {
            st_id
        };
        let passed = match ln.status {
            Done => true,
            Idle => false,
            Running => si <= cur_idx,
        };
        let is_here = ln.status == MetroLineStatus.Running && si == cur_idx;

        var row = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0);
        if passed && !is_here {
            row = row.child(kui::pro_check_draw(
                ui,
                ln_stop_chk_eid(base, ln.id, si),
                true,
                12.0,
                false,
                lcol,
            ));
        } else {
            row = row.child(
                kui_ui::div(ui)
                    .size(11.0)
                    .rounded_full()
                    .bg(p.card)
                    .border_2()
                    .border_color(if passed { lcol } else { lcol.opacity(0.32) })
                    .flex_none(),
            );
        }
        row = row.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(
                    kui_ui::text_el(ui, st_label)
                        .text_size(12.0)
                        .font_weight(if is_here {
                            kui_ui::FontWeight.Medium
                        } else {
                            kui_ui::FontWeight.Regular
                        })
                        .text_color(if passed { p.ink } else { p.muted }),
                ),
        );
        if is_here {
            row = row.child(
                kui_ui::text_el(ui, kui::tr(ui, "Here", "当前站"))
                    .text_size(11.0)
                    .font_medium()
                    .text_color(lcol)
                    .whitespace_nowrap(),
            );
        }
        stops = stops.child(row);
        si += 1;
    }
    stops
}

fn build_line_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    line_idx: i64,
    ln: const MetroLine&,
    stations: const MetroStation[:],
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let lcol = metro_line_color(line_idx, ln, p);
    let seed = metro_avatar_seed(ln.model, ln.name, ln.id);
    let close_btn = build_pro_close_btn(
        ui,
        close_line_eid(base),
        kui::tr(ui, "Close line card", "关闭线路详情"),
        p,
        rm,
    );

    kui_ui::div(ui)
        .id_u64(line_dialog_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(ln.name)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::agent_avatar(
                    ui,
                    seed,
                    24.0,
                    lcol,
                    ln.status == MetroLineStatus.Running,
                ))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, ln.name)
                                .text_size(13.5)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(kui::brand_mark_el(
                                    ui,
                                    infer_provider_brand(ln.model),
                                    11.5,
                                    p.ink,
                                ))
                                .child(
                                    kui_ui::text_el(ui, ln.model)
                                        .text_size(11.5)
                                        .text_color(p.muted)
                                        .truncate(),
                                ),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .h(19.0)
                        .px_pad(6.0)
                        .rounded(4.0)
                        .bg(p.chip)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .child(kui::pro_swap_label(
                            ui,
                            ln_status_eid(base, ln.id),
                            line_status_label(ui, ln.status),
                            11.0,
                            p.ink,
                            true,
                        )),
                )
                .child(close_btn),
        )
        .child(build_line_stops_list(ui, base, ln, lcol, stations, custom_data, p))
}

fn build_toast_layer(
    ui: kui_ui::Ui&,
    base: u64,
    m: AgentMetroMap&,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    if !m.toast_active {
        return kui_ui::div(ui).absolute(), false;
    }
    let disp_st = resolve_station_display_label(
        ui,
        m.custom_data,
        m.toast_station_id,
        m.toast_station_label,
    );
    let prefix: const u8[:] = if m.toast_approved {
        kui::tr(ui, "Approved", "已批准站点")
    } else {
        kui::tr(ui, "Rejected", "已拒绝站点")
    };
    let msg = str(prefix, " ", disp_st);
    let tid = toast_eid(base);

    if !rm {
        let now = kui_ui::now_secs();
        let hover = ui.is_hovered(tid);
        let eff_paused = m.toast_timer.paused + (if !hover && m.toast_timer.hover_start >= 0.0 {
            now - m.toast_timer.hover_start
        } else {
            0.0
        });
        let eff_now = if hover && m.toast_timer.hover_start >= 0.0 {
            m.toast_timer.hover_start
        } else {
            now
        };
        let eff_age = max(0.0, (eff_now - m.toast_timer.started - eff_paused) as f32);
        if eff_age >= 2.60 {
            m.toast_active = false;
            return kui_ui::div(ui).absolute(), false;
        }
        return kui::pro_timed_toast(ui, tid, m.toast_timer, msg), true;
    }

    // Reduced-motion mode: render static toast at full opacity with ZERO RAF, matching Rust ProToastBanner.
    let age = max(0.0, (kui_ui::now_secs() - m.toast_timer.started) as f32);
    if age >= 2.60 {
        m.toast_active = false;
        return kui_ui::div(ui).absolute(), false;
    }
    let static_toast = kui_ui::div(ui)
        .id_u64(tid)
        .absolute()
        .bottom(16.0)
        .right(16.0)
        .h(34.0)
        .px_pad(12.0)
        .rounded(8.0)
        .bg(kui_ui::rgb(if p.dark { 0x232327 } else { 0x18181b }))
        .border_1()
        .border_color(if p.dark { p.line_strong } else { kgpui::white().opacity(0.12) })
        .shadow_md()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui::pro_check_draw(ui, eid_key(tid, "check"), true, 15.0, false, p.green))
        .child(
            kui_ui::text_el(ui, msg)
                .text_size(12.5)
                .font_medium()
                .text_color(kgpui::white())
                .whitespace_nowrap(),
        );
    return static_toast, true;
}

// --- Pre-Render Pointer & Keyboard Interaction Pass (Zero 1-Frame Stale Updates) ---

fn restore_card_focus(ui: kui_ui::Ui&, target: u64, keyboard: bool) {
    ui.focused_eid = target;
    ui.focus_visible = keyboard;
    ui.kg_state.focus = target as i64;
    ui.kg_state.keyboard = keyboard;
}

fn handle_interactions(m: AgentMetroMap&, ui: kui_ui::Ui&, base: u64) {
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

    if m.modal_kind != MetroModalKind.None {
        if key_escape {
            m.modal_kind = MetroModalKind.None;
            m.modal_id.resize(0);
            restore_card_focus(ui, card_eid(base), true);
            m.hover_kind = MetroHoverKind.None;
            m.hover_id.resize(0);
            return;
        }
        let via_kb = ui.key_press_eid != 0;
        if m.modal_kind == MetroModalKind.Station {
            if ui.was_clicked(close_station_eid(base)) || ui.was_clicked(scrim_eid(base)) {
                m.modal_kind = MetroModalKind.None;
                m.modal_id.resize(0);
                restore_card_focus(ui, card_eid(base), via_kb);
            } else if ui.was_clicked(reject_station_eid(base)) {
                let sid = m.modal_id;
                m.resolve_station(sid, false);
                restore_card_focus(ui, card_eid(base), via_kb);
            } else if ui.was_clicked(approve_station_eid(base)) {
                let sid = m.modal_id;
                m.resolve_station(sid, true);
                restore_card_focus(ui, card_eid(base), via_kb);
            }
        } else if m.modal_kind == MetroModalKind.Line {
            if ui.was_clicked(close_line_eid(base)) || ui.was_clicked(scrim_eid(base)) {
                m.modal_kind = MetroModalKind.None;
                m.modal_id.resize(0);
                restore_card_focus(ui, card_eid(base), via_kb);
            }
        }
        m.hover_kind = MetroHoverKind.None;
        m.hover_id.resize(0);
        return;
    }

    // Step trains button
    if ui.was_clicked(step_btn_eid(base)) {
        m.advance_trains();
    }

    // Legend pill & train chip clicks
    var li: i64 = 0;
    while li < m.lines.len {
        let lid = m.lines[li].id;
        if ui.was_clicked(legend_pill_eid(base, lid)) || ui.was_clicked(train_eid(base, lid)) {
            m.modal_kind = MetroModalKind.Line;
            m.modal_id = lid;
            push_event(m, AgentMetroMapEvent.LineSelected { line_id: lid });
            break;
        }
        li += 1;
    }

    // Station marker clicks
    if m.modal_kind == MetroModalKind.None {
        var si: i64 = 0;
        while si < m.stations.len {
            let sid = m.stations[si].id;
            if ui.was_clicked(station_eid(base, sid)) {
                m.modal_kind = MetroModalKind.Station;
                m.modal_id = sid;
                push_event(m, AgentMetroMapEvent.StationSelected { station_id: sid });
                break;
            }
            si += 1;
        }
    }

    // Live hover spotlight detection (legend pills and stations)
    var next_hov_kind = MetroHoverKind.None;
    var next_hov_id: u8[..40] = [];
    if m.modal_kind == MetroModalKind.None {
        var hli: i64 = 0;
        while hli < m.lines.len {
            let lid = m.lines[hli].id;
            if ui.is_hovered(legend_pill_eid(base, lid)) {
                next_hov_kind = MetroHoverKind.Line;
                next_hov_id = lid;
            }
            hli += 1;
        }
        var hsi: i64 = 0;
        while hsi < m.stations.len {
            let sid = m.stations[hsi].id;
            if ui.is_hovered(station_eid(base, sid)) {
                next_hov_kind = MetroHoverKind.Station;
                next_hov_id = sid;
            }
            hsi += 1;
        }
    }
    m.hover_kind = next_hov_kind;
    m.hover_id = next_hov_id;
}

fn line_is_lit_for_focus(
    ln: const MetroLine&,
    focus_kind: MetroHoverKind,
    focus_id: const u8[:],
) -> bool {
    match focus_kind {
        None => true,
        Line => bytes_eq(ln.id, focus_id),
        Station => line_has_station(ln, focus_id),
    }
}

fn station_is_dimmed_for_focus(
    st_id: const u8[:],
    lines: const MetroLine[:],
    focus_kind: MetroHoverKind,
    focus_id: const u8[:],
) -> bool {
    match focus_kind {
        None => false,
        Station => !bytes_eq(st_id, focus_id),
        Line => {
            let li = find_line_idx(lines, focus_id);
            if li < 0 { return false; }
            !line_has_station(lines[li], st_id)
        },
    }
}

// --- Main Render Entry Point ---

fn render(m: AgentMetroMap&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(m.id_str());

    let title_str: const u8[:] = if m.has_title {
        m.title_buf
    } else {
        kui::tr(ui, "Ship v2.4", "发版 v2.4 路线图")
    };

    // Measure actual laid-out card width (responsive w_full().max_w(960.0), zero mobile overflow).
    let measured = ui.bounds_of(card_eid(base)).size.width;
    let container_w: f32 = if measured > 20.0 {
        m.measured_width = measured;
        measured
    } else if ui.viewport_w > 20.0 {
        let est_pad: f32 = if ui.viewport_w < 520.0 { 32.0 } else { 0.0 };
        min(960.0, max(280.0, ui.viewport_w - est_pad))
    } else {
        m.measured_width
    };
    let inner_w = max(280.0, container_w - 44.0);

    if m.loading {
        return build_loading_card(ui, base, title_str, inner_w, m.boot_secs, p, rm);
    }

    if m.empty || m.stations.len == 0 || m.lines.len == 0 {
        return build_empty_card(ui, base, title_str, p);
    }

    ensure_train_slides(m);

    // Process pointer clicks, Escape key, and live hover BEFORE building header/stage/modals.
    handle_interactions(m, ui, base);

    // Re-check empty after interactions (defensive)
    if m.stations.len == 0 || m.lines.len == 0 {
        return build_empty_card(ui, base, title_str, p);
    }

    let elapsed_ms = max(0.0, (kui_ui::now_secs() - m.boot_secs) as f32) * 1000.0;

    // Gate continuous RAF strictly on active running lines or waiting stations when !reduced.
    var any_running = false;
    var check_li: i64 = 0;
    while check_li < m.lines.len {
        if m.lines[check_li].status == MetroLineStatus.Running {
            any_running = true;
            break;
        }
        check_li += 1;
    }
    if !any_running {
        var check_si: i64 = 0;
        while check_si < m.stations.len {
            if m.stations[check_si].status == MetroStationStatus.Waiting {
                any_running = true;
                break;
            }
            check_si += 1;
        }
    }
    if any_running && !rm {
        ui.request_animation_frame();
    }

    // Dynamic grid bounds computed directly from `m.stations` (never hardcoded 9 / 4).
    var max_col: i64 = 1;
    var max_row: i64 = 1;
    var gi: i64 = 0;
    while gi < m.stations.len {
        if m.stations[gi].col > max_col { max_col = m.stations[gi].col; }
        if m.stations[gi].row > max_row { max_row = m.stations[gi].row; }
        gi += 1;
    }

    let pad_x: f32 = if inner_w < 520.0 { 24.0 } else { 38.0 };
    let pad_y: f32 = 44.0;
    let col_step = kui_ui::clampf((inner_w - pad_x * 2.0) / max_col, 28.0, 86.0);
    let row_step = kui_ui::clampf(col_step * 1.12, 52.0, 86.0);
    let stage_h = pad_y * 2.0 + row_step * max_row;

    // Precompute dynamic per-station pixel coordinates and serving line counts
    var st_x: f32[>..] = [];
    var st_y: f32[>..] = [];
    var st_counts: i64[>..] = [];
    var pi: i64 = 0;
    while pi < m.stations.len {
        st_x.push(pad_x + m.stations[pi].col * col_step);
        st_y.push(pad_y + m.stations[pi].row * row_step);
        st_counts.push(0);
        pi += 1;
    }
    var cli: i64 = 0;
    while cli < m.lines.len {
        var csi: i64 = 0;
        while csi < m.lines[cli].stations.len {
            let found_s = find_station_idx(m.stations, m.lines[cli].stations[csi]);
            if found_s >= 0 {
                st_counts[found_s] += 1;
            }
            csi += 1;
        }
        cli += 1;
    }

    if m.modal_kind != MetroModalKind.None {
        m.last_modal_kind = m.modal_kind;
        m.last_modal_id = m.modal_id;
    }

    // Active spotlight focus: live hover takes precedence over open modal
    var focus_kind = m.hover_kind;
    var focus_id = m.hover_id;
    if focus_kind == MetroHoverKind.None {
        if m.modal_kind == MetroModalKind.Line {
            focus_kind = MetroHoverKind.Line;
            focus_id = m.modal_id;
        } else if m.modal_kind == MetroModalKind.Station {
            focus_kind = MetroHoverKind.Station;
            focus_id = m.modal_id;
        }
    }

    // Pre-sample smooth spring opacities for lines, legend pills, and stations
    var line_ops: f32[>..] = [];
    var leg_ops: f32[>..] = [];
    var train_positions: f32[>..] = [];
    var oli: i64 = 0;
    while oli < m.lines.len {
        let lit = line_is_lit_for_focus(m.lines[oli], focus_kind, focus_id);
        let ln_op = kui::pro_spring_f32(ui, line_op_eid(base, oli), if lit { 1.0 } else { 0.25 }, 0.22);
        let lg_op = kui::pro_spring_f32(ui, leg_op_eid(base, oli), if lit { 1.0 } else { 0.42 }, 0.20);
        line_ops.push(ln_op);
        leg_ops.push(lg_op);

        // Sample train slide position (0.55s critically damped spring, snapped under reduced motion)
        let max_idx: f32 = if m.lines[oli].stations.len > 0 {
            m.lines[oli].stations.len - 1
        } else {
            0.0
        };
        let target_pos: f32 = if m.lines[oli].status == MetroLineStatus.Done {
            max_idx
        } else if m.lines[oli].status == MetroLineStatus.Idle {
            0.0
        } else {
            stop_index_for_line(m.lines[oli])
        };
        if abs(m.train_slides[oli].to - target_pos) > 0.001 {
            m.train_slides[oli].duration(target_pos, 0.55, rm);
        }
        let slid_v, slid_moving = m.train_slides[oli].value(rm);
        if slid_moving {
            ui.request_animation_frame();
        }
        let clamped_pos: f32 = if m.lines[oli].status == MetroLineStatus.Done {
            max_idx
        } else if m.lines[oli].status == MetroLineStatus.Idle {
            0.0
        } else {
            kui_ui::clampf(slid_v, 0.0, max_idx)
        };
        train_positions.push(clamped_pos);
        oli += 1;
    }

    var st_ops: f32[>..] = [];
    var osi: i64 = 0;
    while osi < m.stations.len {
        let dimmed = station_is_dimmed_for_focus(m.stations[osi].id, m.lines, focus_kind, focus_id);
        let op = kui::pro_spring_f32(
            ui,
            st_op_eid(base, m.stations[osi].id),
            if dimmed { 0.28 } else { 1.0 },
            0.22,
        );
        st_ops.push(op);
        osi += 1;
    }

    // Header: Title + Step trains button + Legend bar
    let legend = build_legend_bar(ui, base, m.lines, leg_ops, m.modal_kind, m.modal_id, p, rm);
    let step_btn = build_pro_small_btn(
        ui,
        step_btn_eid(base),
        kui::tr(ui, "Step trains", "推进列车"),
        true,
        kui::ProIcon.Play,
        false,
        p,
        rm,
    );
    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(step_btn),
        )
        .child(legend);

    // Paint 45-degree rails, solid trails, and ahead pulses on vector canvas
    var rails_dl = kui_ui::DrawList { .. };
    var train_x: f32[>..] = [];
    var train_y: f32[>..] = [];
    var train_vis: f32[>..] = [];
    var train_active: bool[>..] = [];
    let light_phase = fract(elapsed_ms / 1350.0);

    paint_rails_and_locate_trains(
        m.stations,
        m.lines,
        st_x,
        st_y,
        line_ops,
        train_positions,
        light_phase,
        rm,
        p,
        rails_dl,
        train_x,
        train_y,
        train_vis,
        train_active,
    );

    let rails_canvas = kui_ui::canvas_el(ui, inner_w, stage_h, rails_dl.vertices)
        .id_u64(rails_canvas_eid(base))
        .absolute()
        .top(0.0)
        .left(0.0);

    var stage = kui_ui::div(ui)
        .id_u64(stage_eid(base))
        .w_full()
        .h(stage_h)
        .relative()
        .child(rails_canvas);

    let breathe: f32 = if rm { 0.5 } else { 0.5 + 0.5 * sin((elapsed_ms / 1000.0) * 3.0) };
    stage = add_station_markers(
        ui,
        base,
        stage,
        m.stations,
        m.lines,
        st_x,
        st_y,
        st_counts,
        st_ops,
        inner_w,
        breathe,
        m.custom_data,
        m.modal_kind,
        m.modal_id,
        p,
        rm,
    );
    stage = add_train_chips(
        ui,
        base,
        stage,
        m.lines,
        train_x,
        train_y,
        train_vis,
        train_active,
        p,
        rm,
    );

    // Root transit map card (`w_full().max_w(960.0) p(20) gap(14) rounded(14) pro_card_shadow`)
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .max_w(960.0)
        .p(20.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .relative()
        .overflow_hidden()
        .flex_col()
        .gap(14.0)
        .child(header)
        .child(stage);

    // Animated modal presence (`pro_presence` 0.18/0.14 + `pro_popover_presence` 0.20/0.15 + `pro_view_transition`)
    let modal_open = m.modal_kind != MetroModalKind.None;
    let scrim_amt = kui::pro_phase(ui, modal_pres_eid(base), modal_open, 0.18, 0.14);
    let pop_amt = kui::pro_phase(ui, modal_pop_eid(base), modal_open, 0.20, 0.15);

    if modal_open || scrim_amt > 0.003 || pop_amt > 0.003 {
        let shown_kind = if modal_open { m.modal_kind } else { m.last_modal_kind };
        let shown_id = if modal_open { m.modal_id } else { m.last_modal_id };
        let max_dlg_w = max(220.0, container_w - 32.0);

        var has_modal_card = false;
        var dlg_w: f32 = 320.0;
        var vtx_key: i64 = 0;
        var modal_card = kui_ui::div(ui);

        if shown_kind == MetroModalKind.Station {
            let si = find_station_idx(m.stations, shown_id);
            if si >= 0 {
                has_modal_card = true;
                dlg_w = min(320.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("st:", shown_id)) as! i64;
                modal_card = build_station_dialog(ui, base, m.stations[si], m.lines, m.custom_data, p, rm);
            }
        } else if shown_kind == MetroModalKind.Line {
            let li = find_line_idx(m.lines, shown_id);
            if li >= 0 {
                has_modal_card = true;
                dlg_w = min(300.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("ln:", shown_id)) as! i64;
                modal_card = build_line_dialog(ui, base, li, m.lines[li], m.stations, m.custom_data, p, rm);
            }
        }

        if has_modal_card {
            let card_vtx = kui::pro_view_transition(ui, modal_vtx_eid(base), vtx_key, modal_card);
            let card_pop = kui_ui::div(ui)
                .w(dlg_w)
                .relative()
                .top(5.0 * (1.0 - pop_amt))
                .opacity(pop_amt)
                .flex_col()
                .child(card_vtx);

            let scrim_alpha: f32 = if p.dark { 0.46 } else { 0.20 };
            var scrim = kui_ui::div(ui)
                .absolute()
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha * scrim_amt))
                .flex_row()
                .items_center()
                .justify_center()
                .p(16.0)
                .child(card_pop);
            if modal_open {
                scrim = scrim.id_u64(scrim_eid(base));
            }
            card = card.child(scrim);
        }
    }

    // Floating timed toast banner (`pro_timed_toast`)
    let toast_el, has_toast = build_toast_layer(ui, base, m, p, rm);
    if has_toast {
        card = card.child(toast_el);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentMetroMap[16] = [AgentMetroMap {}; 16];

fn preview_slot_id(slot: i64) -> u8[..40] {
    if slot == 0 { return buf40("agent-metro-map"); }
    buf40(str("agent-metro-map-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let metro .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        metro = new(sid);
    }
    metro.render(ui)
}
