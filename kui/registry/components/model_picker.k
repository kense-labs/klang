// Interactive LLM selector menu with spring capability bars, thinking effort, and rolling cost.
// 1:1 source-level, layout, motion, and interaction pure-K port of KUI registry/src/components/model_picker.rs.

namespace kui_model_picker;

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
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

const MAX_MODELS: i64 = 16;
const MAX_EVENTS: i64 = 16;

let SVG_BULB: const u8[:] = "<path d=\"M9 18h6M10 21h4M12 3a6 6 0 0 0-4 10.5c.6.5 1 1.2 1 2v.5h6v-.5c0-.8.4-1.5 1-2A6 6 0 0 0 12 3Z\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_RETURN_KEY: const u8[:] = "<path d=\"M12.5 3.5v4a2 2 0 0 1-2 2H4m0 0 2.8-2.8M4 9.5l2.8 2.8\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:model_picker:slot0",  "demo:model_picker:slot1",
    "demo:model_picker:slot2",  "demo:model_picker:slot3",
    "demo:model_picker:slot4",  "demo:model_picker:slot5",
    "demo:model_picker:slot6",  "demo:model_picker:slot7",
    "demo:model_picker:slot8",  "demo:model_picker:slot9",
    "demo:model_picker:slot10", "demo:model_picker:slot11",
    "demo:model_picker:slot12", "demo:model_picker:slot13",
    "demo:model_picker:slot14", "demo:model_picker:slot15",
];

// --- Buffer, Key & Matching Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn eq_ci(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var i: i64 = 0;
    while i < lhs.len {
        var a = lhs[i];
        var b = rhs[i];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if b >= 'A' && b <= 'Z' { b += 32; }
        if a != b { return false; }
        i += 1;
    }
    true
}

fn key_is_left(kn: const u8[:]) -> bool { kn == "Left" || kn == "ArrowLeft" || kn == "left" }
fn key_is_right(kn: const u8[:]) -> bool { kn == "Right" || kn == "ArrowRight" || kn == "right" }
fn key_is_down(kn: const u8[:]) -> bool { kn == "Down" || kn == "ArrowDown" || kn == "down" }
fn key_is_up(kn: const u8[:]) -> bool { kn == "Up" || kn == "ArrowUp" || kn == "up" }
fn key_is_home(kn: const u8[:]) -> bool { kn == "Home" || kn == "home" }
fn key_is_end(kn: const u8[:]) -> bool { kn == "End" || kn == "end" }
fn key_is_enter(kn: const u8[:]) -> bool { kn == "Return" || kn == "Enter" || kn == "enter" }
fn key_is_space(kn: const u8[:]) -> bool { kn == "Space" || kn == " " || kn == "space" }
fn key_is_escape(kn: const u8[:]) -> bool { kn == "Escape" || kn == "escape" }

// --- Public Enums & Data Structures (1:1 Rust Parity) ---

// Reasoning effort level unfolded when "Extended thinking" is enabled in ModelPicker.
enum ThinkingEffort {
    Low,
    Medium,
    High,
}

// Latency multiplier applied while "Extended thinking" is enabled.
fn latency_multiplier(eff: ThinkingEffort) -> f64 {
    match eff {
        Low => 1.6,
        Medium => 2.5,
        High => 4.0,
    }
}

fn price_multiplier(eff: ThinkingEffort) -> f64 {
    match eff {
        Low => 1.15,
        Medium => 1.35,
        High => 1.60,
    }
}

fn key(eff: ThinkingEffort) -> const u8[:] {
    match eff {
        Low => "low",
        Medium => "medium",
        High => "high",
    }
}

fn label(eff: ThinkingEffort, ui: const kui_ui::Ui&) -> const u8[:] {
    match eff {
        Low => kui::tr(ui, "Low", "低"),
        Medium => kui::tr(ui, "Medium", "中"),
        High => kui::tr(ui, "High", "高"),
    }
}

fn next(eff: ThinkingEffort) -> ThinkingEffort {
    match eff {
        Low => ThinkingEffort.Medium,
        Medium => ThinkingEffort.High,
        High => ThinkingEffort.Low,
    }
}

fn prev(eff: ThinkingEffort) -> ThinkingEffort {
    match eff {
        Low => ThinkingEffort.High,
        Medium => ThinkingEffort.Low,
        High => ThinkingEffort.Medium,
    }
}

// Horizontal alignment of the ModelPicker menu relative to its trigger.
enum ModelMenuAlign {
    Start,
    End,
}

// Vertical placement of the ModelPicker menu relative to its trigger.
enum ModelMenuSide {
    Bottom,
    Top,
}

// Capability scores (1..=5), baseline latency, and token pricing for a PickerModel.
struct PickerModelMetrics {
    speed: i64 = 3,
    quality: i64 = 3,
    cost: i64 = 3,
    latency_ms: i64 = 900,
    price_per_m: f64 = 15.0,
}

// Selectable LLM entry inside ModelPicker.
struct PickerModel {
    id: u8[..48] = [],
    name: u8[..64] = [],
    provider: u8[..32] = [],
    description: u8[..96] = [],
    has_metrics: bool = false,
    metrics: PickerModelMetrics = PickerModelMetrics {},
}

// Construct a PickerModel without fixed metrics ("Varies" router).
fn picker_model_new(
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    description: const u8[:],
) -> PickerModel {
    PickerModel {
        id: buf48(id),
        name: buf64(name),
        provider: buf32(provider),
        description: buf96(description),
        has_metrics: false,
        metrics: PickerModelMetrics { speed: 0, quality: 0, cost: 0, latency_ms: 0, price_per_m: 0.0 },
    }
}

// Overloaded constructor matching Rust PickerModel::new(id, name, provider, description).
fn new(
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    description: const u8[:],
) -> PickerModel {
    picker_model_new(id, name, provider, description)
}

// Attach 1..=5 capability scores, baseline latency (ms), and USD per 1M token price.
fn with_metrics(
    m: PickerModel,
    speed: i64,
    quality: i64,
    cost: i64,
    latency_ms: i64,
    price_per_m: f64,
) -> PickerModel {
    var out = m;
    out.has_metrics = true;
    out.metrics = PickerModelMetrics {
        speed: min(5, max(1, speed)),
        quality: min(5, max(1, quality)),
        cost: min(5, max(1, cost)),
        latency_ms: max(0, latency_ms),
        price_per_m: max(0.0, price_per_m),
    };
    out
}

fn is_auto_model(m: const PickerModel&) -> bool {
    eq_ci(m.id, "auto") || eq_ci(m.provider, "auto")
}

// Typed events emitted by ModelPicker.
enum ModelPickerEvent {
    ModelChanged { model_id: u8[..48] },
    ThinkingChanged { thinking: bool },
    EffortChanged { effort: ThinkingEffort },
    WebSearchChanged { web_search: bool },
    OpenChanged { open: bool },
}

// Compute effective (first_token_seconds, price_per_million_usd) for the footer tray.
fn compute_effective_tray_stats(
    metrics: PickerModelMetrics,
    thinking: bool,
    effort: ThinkingEffort,
    web_search: bool,
) -> f64, f64 {
    let base_secs = metrics.latency_ms / 1000.0;
    let mult = if thinking { latency_multiplier(effort) } else { 1.0 };
    let search_overhead = if web_search { 0.35 } else { 0.0 };
    let secs = base_secs * mult + search_overhead;
    let price = if thinking {
        metrics.price_per_m * price_multiplier(effort)
    } else {
        metrics.price_per_m
    };
    return secs, price;
}

// Default curated model lineup (Claude, GPT, Gemini, DeepSeek, Auto router).
fn default_models() -> PickerModel[..16] {
    var out: PickerModel[..16] = [];
    out.push(
        picker_model_new("claude-opus", "Claude Opus 4.5", "claude", "Hardest problems")
            .with_metrics(2, 5, 5, 2100, 25.0)
    );
    out.push(
        picker_model_new("claude-sonnet", "Claude Sonnet 4.5", "claude", "Everyday work")
            .with_metrics(4, 4, 3, 900, 15.0)
    );
    out.push(
        picker_model_new("gpt-5", "GPT-5", "openai", "Broad reasoning")
            .with_metrics(4, 5, 4, 1050, 18.0)
    );
    out.push(
        picker_model_new("gemini-2.5-pro", "Gemini 2.5 Pro", "gemini", "2M context")
            .with_metrics(5, 4, 2, 480, 7.0)
    );
    out.push(
        picker_model_new("deepseek-r1", "DeepSeek R1", "deepseek", "Open weights")
            .with_metrics(3, 4, 1, 650, 2.0)
    );
    out.push(
        picker_model_new("auto", "Auto", "kense", "Picks per message")
    );
    out
}

// --- Main ModelPicker State Struct ---

struct ModelPicker {
    id_buf: u8[..64] = [],
    models: PickerModel[..16] = [],
    selected_idx: i64 = 1,
    inspected_idx: i64 = 1,
    pointing: bool = false,
    hover_from_pointer: bool = false,
    thinking: bool = false,
    effort: ThinkingEffort = ThinkingEffort.Medium,
    web_search: bool = false,
    open: bool = true,
    align: ModelMenuAlign = ModelMenuAlign.Start,
    side: ModelMenuSide = ModelMenuSide.Bottom,
    demo_chrome: bool = true,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 520.0,
    last_vp_w: f32 = 0.0,
    events: ModelPickerEvent[..16] = [],
}

type State = ModelPicker;

fn id_str(s: const ModelPicker&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "model-picker"
}

fn opt_eid(base: u64, index: i64) -> u64 {
    eid_key(base, str("mdp-opt-", index))
}

fn effort_eid(base: u64, eff: ThinkingEffort) -> u64 {
    eid_key(base, str("eff-", eff.key()))
}

fn switch_eid_for(picker_id: const u8[:], suffix: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(picker_id, ":", suffix))
}

fn init_picker(s: ModelPicker&, id: const u8[:]) {
    s.id_buf = buf64(id);
    s.models = default_models();
    s.selected_idx = 1;
    s.inspected_idx = 1;
    s.pointing = false;
    s.hover_from_pointer = false;
    s.thinking = false;
    s.effort = ThinkingEffort.Medium;
    s.web_search = false;
    s.open = true;
    s.align = ModelMenuAlign.Start;
    s.side = ModelMenuSide.Bottom;
    s.demo_chrome = true;
    s.loading = false;
    s.empty = false;
    s.measured_width = 520.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
}

// Create a ModelPicker preloaded with Claude, GPT, Gemini, DeepSeek, and Auto.
fn new(id: const u8[:] = "model-picker") -> ModelPicker {
    var s = ModelPicker {};
    init_picker(s, id);
    s
}

// --- Builders (1:1 Rust Parity) ---

// Supply custom PickerModel entries.
fn with_models(s: ModelPicker, models: const PickerModel[:]) -> ModelPicker {
    var out = s;
    if models.len > 0 {
        out.models.resize(0);
        let lim = min(models.len, MAX_MODELS);
        var i: i64 = 0;
        while i < lim {
            out.models.push(models[i]);
            i += 1;
        }
        out.selected_idx = 0;
        out.inspected_idx = 0;
    }
    out
}

// Set the initially chosen model by id.
fn with_value(s: ModelPicker, model_id: const u8[:]) -> ModelPicker {
    var out = s;
    var i: i64 = 0;
    while i < out.models.len {
        if out.models[i].id == model_id {
            out.selected_idx = i;
            out.inspected_idx = i;
            break;
        }
        i += 1;
    }
    out
}

// Set initial "Extended thinking" toggle state.
fn with_thinking(s: ModelPicker, thinking: bool) -> ModelPicker {
    var out = s;
    out.thinking = thinking;
    out
}

// Set initial ThinkingEffort (Low, Medium, or High).
fn with_effort(s: ModelPicker, effort: ThinkingEffort) -> ModelPicker {
    var out = s;
    out.effort = effort;
    out
}

// Set initial "Web search" toggle state.
fn with_web_search(s: ModelPicker, web_search: bool) -> ModelPicker {
    var out = s;
    out.web_search = web_search;
    out
}

// Control whether the menu starts open (true by default for standalone inspection).
fn with_open(s: ModelPicker, open: bool) -> ModelPicker {
    var out = s;
    out.open = open;
    out
}

// Align the menu with the Start or End edge of the trigger.
fn with_align(s: ModelPicker, align: ModelMenuAlign) -> ModelPicker {
    var out = s;
    out.align = align;
    out
}

// Open the menu below (Bottom) or above (Top) the trigger.
fn with_side(s: ModelPicker, side: ModelMenuSide) -> ModelPicker {
    var out = s;
    out.side = side;
    out
}

// Frame the trigger inside a compact composer toolbar (true by default) or bare (false).
fn with_demo_chrome(s: ModelPicker, demo_chrome: bool) -> ModelPicker {
    var out = s;
    out.demo_chrome = demo_chrome;
    out
}

// Toggle loading skeleton placeholders.
fn with_loading(s: ModelPicker, loading: bool) -> ModelPicker {
    var out = s;
    out.loading = loading;
    out
}

// Toggle empty state presentation.
fn with_empty(s: ModelPicker, empty: bool) -> ModelPicker {
    var out = s;
    out.empty = empty;
    out
}

// --- Queries & Domain Mutators (1:1 Rust Parity) ---

fn emit(s: ModelPicker&, ev: ModelPickerEvent) {
    if s.events.len >= MAX_EVENTS {
        var i: i64 = 1;
        while i < s.events.len {
            s.events[i - 1] = s.events[i];
            i += 1;
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const ModelPicker&) -> const ModelPickerEvent[:] {
    s.events
}

fn clear_events(s: ModelPicker&) {
    s.events.resize(0);
}

// Return the currently selected PickerModel (plus found flag).
fn selected_model(s: const ModelPicker&) -> PickerModel, bool {
    if s.selected_idx >= 0 && s.selected_idx < s.models.len {
        return s.models[s.selected_idx], true;
    }
    return PickerModel {}, false;
}

// Return whether "Extended thinking" is currently enabled.
fn is_thinking(s: const ModelPicker&) -> bool {
    s.thinking
}

// Return the active ThinkingEffort.
fn effort(s: const ModelPicker&) -> ThinkingEffort {
    s.effort
}

// Return whether "Web search" is currently enabled.
fn is_web_search(s: const ModelPicker&) -> bool {
    s.web_search
}

// Return whether the menu popover is currently open.
fn is_open(s: const ModelPicker&) -> bool {
    s.open
}

// Pick a model by index and emit ModelPickerEvent.ModelChanged.
fn select_index(s: ModelPicker&, index: i64, close_menu: bool = false) {
    if index >= 0 && index < s.models.len {
        let mid = s.models[index].id;
        s.selected_idx = index;
        s.inspected_idx = index;
        s.emit(ModelPickerEvent.ModelChanged { model_id: mid });
        if close_menu && s.open {
            s.open = false;
            s.pointing = false;
            s.hover_from_pointer = false;
            s.emit(ModelPickerEvent.OpenChanged { open: false });
        }
    }
}

// Toggle "Extended thinking" and unfold or fold the reasoning effort control.
fn toggle_thinking(s: ModelPicker&) {
    s.thinking = !s.thinking;
    s.emit(ModelPickerEvent.ThinkingChanged { thinking: s.thinking });
}

// Set the ThinkingEffort level (Low, Medium, High).
fn set_effort(s: ModelPicker&, effort: ThinkingEffort) {
    if s.effort != effort {
        s.effort = effort;
        s.emit(ModelPickerEvent.EffortChanged { effort: effort });
    }
}

// Toggle "Web search".
fn toggle_web_search(s: ModelPicker&) {
    s.web_search = !s.web_search;
    s.emit(ModelPickerEvent.WebSearchChanged { web_search: s.web_search });
}

// Toggle menu open/closed state.
fn toggle_open(s: ModelPicker&) {
    s.open = !s.open;
    if s.open {
        s.inspected_idx = s.selected_idx;
    } else {
        s.pointing = false;
        s.hover_from_pointer = false;
    }
    s.emit(ModelPickerEvent.OpenChanged { open: s.open });
}

// --- Number Formatting Helpers ---

fn format_tenths_s(val: f64) -> u8[..32] {
    let v = max(0.0, val);
    let tenths = floor(v * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    buf32(str(whole, ".", frac, "s"))
}

fn format_price_per_m(shown: f64, target_price: f64) -> u8[..32] {
    let v = max(0.0, shown);
    let tp = max(0.0, target_price);
    let frac_tp = tp - floor(tp);
    let use_dec = tp < 10.0 && frac_tp > 0.05 && frac_tp < 0.95;
    if use_dec {
        let tenths = floor(v * 10.0 + 0.5) as i64;
        let whole = tenths / 10;
        let dec = tenths % 10;
        return buf32(str("$", whole, ".", dec, "/1M"));
    }
    let whole = floor(v + 0.5) as i64;
    buf32(str("$", whole, "/1M"))
}

// --- Pre-Render Interaction & Keyboard Processing (Zero 1-Frame Stale State) ---

fn focus_in_picker(
    ui: const kui_ui::Ui&,
    base: u64,
    picker_id: const u8[:],
    model_count: i64,
) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return true; }
    if fid == base { return true; }
    if fid == eid_key(base, "mdp-stack") { return true; }
    if fid == eid_key(base, "trigger-bar") { return true; }
    if fid == eid_key(base, "mdp-trigger") { return true; }
    if fid == eid_key(base, "mdp-menu-wrap") { return true; }
    if fid == eid_key(base, "mdp-menu-card") { return true; }
    if fid == eid_key(base, "mdp-rows-surface") { return true; }
    if fid == eid_key(base, "row-thinking") { return true; }
    if fid == eid_key(base, "row-web-search") { return true; }
    if fid == eid_key(base, "effort-fold") { return true; }
    if fid == eid_key(base, "eff-strip") { return true; }
    if fid == eid_key(base, "keycap-hints") { return true; }
    if fid == eid_key(base, "roll-ttft-el") { return true; }
    if fid == eid_key(base, "roll-price-el") { return true; }
    if fid == switch_eid_for(picker_id, "sw-thinking") { return true; }
    if fid == switch_eid_for(picker_id, "sw-web") { return true; }
    if fid == effort_eid(base, ThinkingEffort.Low) { return true; }
    if fid == effort_eid(base, ThinkingEffort.Medium) { return true; }
    if fid == effort_eid(base, ThinkingEffort.High) { return true; }
    var mi: i64 = 0;
    while mi < model_count {
        if fid == opt_eid(base, mi) { return true; }
        mi += 1;
    }
    false
}

fn focus_is_model_row(ui: const kui_ui::Ui&, base: u64, model_count: i64) -> bool {
    var mi: i64 = 0;
    while mi < model_count {
        if ui.is_focused(opt_eid(base, mi)) { return true; }
        mi += 1;
    }
    false
}

fn update(s: ModelPicker&, ui: kui_ui::Ui&, base: u64) {
    if s.loading { return; }

    if s.empty {
        if ui.was_clicked(eid_key(base, "restore-models")) {
            s.empty = false;
            if s.models.len == 0 {
                s.models = default_models();
                s.selected_idx = 1;
                s.inspected_idx = 1;
            }
        }
        return;
    }

    let pid = s.id_str();
    let trigger_eid = eid_key(base, "mdp-trigger");
    let think_row_eid = eid_key(base, "row-thinking");
    let web_row_eid = eid_key(base, "row-web-search");
    let think_sw_eid = switch_eid_for(pid, "sw-thinking");
    let web_sw_eid = switch_eid_for(pid, "sw-web");
    let n = s.models.len;

    // 1. Handle clicks (mouse or keyboard-activated focused controls).
    var consumed_activate = false;

    if ui.was_clicked(trigger_eid) {
        s.toggle_open();
        consumed_activate = true;
    }

    if s.open && !consumed_activate {
        var mi: i64 = 0;
        while mi < n {
            if ui.was_clicked(opt_eid(base, mi)) {
                s.select_index(mi, false);
                consumed_activate = true;
                break;
            }
            mi += 1;
        }
    }

    if s.open && !consumed_activate {
        if ui.was_clicked(think_row_eid) || ui.was_clicked(think_sw_eid) {
            s.toggle_thinking();
            consumed_activate = true;
        } else if ui.was_clicked(web_row_eid) || ui.was_clicked(web_sw_eid) {
            s.toggle_web_search();
            consumed_activate = true;
        } else if s.thinking {
            if ui.was_clicked(effort_eid(base, ThinkingEffort.Low)) {
                s.set_effort(ThinkingEffort.Low);
                consumed_activate = true;
            } else if ui.was_clicked(effort_eid(base, ThinkingEffort.Medium)) {
                s.set_effort(ThinkingEffort.Medium);
                consumed_activate = true;
            } else if ui.was_clicked(effort_eid(base, ThinkingEffort.High)) {
                s.set_effort(ThinkingEffort.High);
                consumed_activate = true;
            }
        }
    }

    // 2. Pointer hover over model rows (only update on actual MouseMove so keyboard navigation stays intact).
    if s.open && ui.has_mouse_move() {
        var hov_idx: i64 = -1;
        var mi: i64 = 0;
        while mi < n {
            if ui.is_hovered(opt_eid(base, mi)) {
                hov_idx = mi;
                break;
            }
            mi += 1;
        }
        if hov_idx >= 0 {
            s.pointing = true;
            s.hover_from_pointer = true;
            s.inspected_idx = hov_idx;
        } else if s.hover_from_pointer {
            s.pointing = false;
            s.hover_from_pointer = false;
        }
    }

    // 3. Keyboard navigation (Return/Space/Down/Up/Home/End/Left/Right/Escape).
    if !focus_in_picker(ui, base, pid, n) {
        return;
    }

    let focused_on_row = focus_is_model_row(ui, base, n);
    let focused_on_trigger = ui.is_focused(trigger_eid);

    var ev_i: i64 = 0;
    while ev_i < ui.events.len {
        let ev = ui.events[ev_i];
        ev_i += 1;
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let kn = ui.event_key_name(ev);

        if !s.open {
            if key_is_down(kn) {
                s.toggle_open();
            } else if (key_is_enter(kn) || key_is_space(kn)) && !consumed_activate {
                s.toggle_open();
                consumed_activate = true;
            }
            continue;
        }

        if key_is_escape(kn) {
            s.open = false;
            s.pointing = false;
            s.hover_from_pointer = false;
            s.emit(ModelPickerEvent.OpenChanged { open: false });
        } else if key_is_down(kn) && n > 0 {
            s.pointing = true;
            s.hover_from_pointer = false;
            s.inspected_idx = (s.inspected_idx + 1) % n;
            if focused_on_row || focused_on_trigger {
                ui.set_focus(opt_eid(base, s.inspected_idx), true);
            }
        } else if key_is_up(kn) && n > 0 {
            s.pointing = true;
            s.hover_from_pointer = false;
            s.inspected_idx = if s.inspected_idx <= 0 { n - 1 } else { s.inspected_idx - 1 };
            if focused_on_row || focused_on_trigger {
                ui.set_focus(opt_eid(base, s.inspected_idx), true);
            }
        } else if key_is_home(kn) && n > 0 {
            s.pointing = true;
            s.hover_from_pointer = false;
            s.inspected_idx = 0;
            if focused_on_row || focused_on_trigger {
                ui.set_focus(opt_eid(base, 0), true);
            }
        } else if key_is_end(kn) && n > 0 {
            s.pointing = true;
            s.hover_from_pointer = false;
            s.inspected_idx = n - 1;
            if focused_on_row || focused_on_trigger {
                ui.set_focus(opt_eid(base, n - 1), true);
            }
        } else if key_is_left(kn) && s.thinking {
            s.set_effort(prev(s.effort));
        } else if key_is_right(kn) && s.thinking {
            s.set_effort(next(s.effort));
        } else if (key_is_enter(kn) || key_is_space(kn)) && !consumed_activate && n > 0 {
            s.select_index(s.inspected_idx, false);
            consumed_activate = true;
        }
    }
}

// --- Extracted Visual & Loop-Bearing UI Helpers (libtcc -O2 Safe) ---

fn render_trigger_provider_icon(ui: kui_ui::Ui&, m: const PickerModel&, p: kui::ProPalette) -> kui_ui::El {
    if is_auto_model(m) {
        return kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.text);
    }
    let art = kui::pro_app_artwork(m.provider);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, 15.0, 24.0, p.ink);
    }
    let bm, ok = kui::infer_app_brand(m.provider);
    if ok {
        return kui::brand_mark_el(ui, bm, 15.0, p.ink);
    }
    kui::pro_app_tile(ui, m.provider, 18.0)
}

fn render_row_provider_icon(ui: kui_ui::Ui&, m: const PickerModel&, p: kui::ProPalette) -> kui_ui::El {
    if is_auto_model(m) {
        return kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) })
            .border_1()
            .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) })
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, p.text));
    }
    kui::pro_app_tile(ui, m.provider, 20.0)
}

fn render_loading_state(ui: kui_ui::Ui&, base: u64, width: f32, p: kui::ProPalette) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let phase_base: f32 = if rm { 0.0 } else { (kui_ui::now_secs() * 0.7) as f32 };
    if !rm { ui.request_animation_frame(); }
    let bar_w = min(320.0, max(120.0, width - 60.0));
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Model picker", "模型选择器"))
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_key(base, "loading-card"))
                .w_full()
                .max_w(360.0)
                .p(14.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(140.0, bar_w), 26.0, 6.0, phase_base + 0.25))
                .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 42.0, 6.0, phase_base + 0.50))
                .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 42.0, 6.0, phase_base + 0.75))
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cta_eid = eid_key(base, "restore-models");
    let cta_label = kui::tr(ui, "Load default models", "加载默认模型列表");
    let cta_btn = kui_ui::div(ui)
        .id_u64(cta_eid)
        .role(kgpui::Role.Button)
        .aria_label(cta_label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(p.card)
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, cta_label).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Model picker", "模型选择器"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .id_u64(eid_key(base, "empty-card"))
                .w_full()
                .max_w(360.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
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
                                .child(kui::pro_icon(ui, kui::ProIcon.Sliders, 18.0, p.muted))
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "No models configured", "尚未配置可用模型"))
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "Add at least one provider model to compare speed, quality, and token cost.",
                                    "请添加至少一个大语言模型以对比速度、质量与推理成本。",
                                ),
                            )
                                .max_w(320.0)
                                .text_size(13.0)
                                .line_height(19.0)
                                .text_color(p.muted)
                                .text_center()
                        )
                        .child(kui_ui::div(ui).pt(4.0).child(cta_btn))
                )
        )
}

fn build_model_row(
    ui: kui_ui::Ui&,
    base: u64,
    mi: i64,
    m: const PickerModel&,
    is_selected: bool,
    is_lit: bool,
    dim_row: bool,
    thinking: bool,
    narrow: bool,
    pill_ready: bool,
    track_col: kgpui::Hsla,
    rest_fill: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let oeid = opt_eid(base, mi);
    let lit_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        eid_key(base, str("bar-lit-", mi)),
        if is_lit { 1.0 } else { 0.0 },
        0.22,
    ));

    let name_line = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, m.name)
                .truncate()
                .min_w_0()
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::div(ui)
                .w(if is_selected { 14.0 } else { 0.0 })
                .h(14.0)
                .flex_none()
                .overflow_hidden()
                .child(kui::pro_check_draw(
                    ui,
                    eid_key(base, str("mdp-chk-", mi)),
                    is_selected,
                    14.0,
                    false,
                    p.blue,
                ))
        );

    var row = kui_ui::div(ui)
        .id_u64(oeid)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(str(m.name, ", ", m.description))
        .selected(is_selected)
        .tab_index(0)
        .relative()
        .min_h(44.0)
        .px_pad(8.0)
        .py_pad(6.0)
        .rounded(7.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(render_row_provider_icon(ui, m, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(name_line)
                .child(
                    kui_ui::text_el(ui, m.description)
                        .truncate()
                        .text_size(11.5)
                        .text_color(p.text)
                )
        );
    if is_lit && !pill_ready {
        row = row.bg(p.chip).border_1().border_color(p.line_soft);
    }
    if dim_row {
        row = row.opacity(0.62);
    }

    if !narrow {
        if m.has_metrics {
            let scale: f32 = if is_lit { 1.0 } else { 0.42 };
            let r_speed: f32 = (m.metrics.speed / 5.0) * scale;
            let q_bonus: f32 = if thinking && is_lit && m.metrics.quality < 5 { 0.12 } else { 0.0 };
            let r_qual: f32 = min(1.0, m.metrics.quality / 5.0 + q_bonus) * scale;
            let r_cost: f32 = (m.metrics.cost / 5.0) * scale;
            let fill_c = kui::pro_mix_color(rest_fill, p.blue, lit_t);

            let meters = kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w(44.0)
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(ui, eid_key(base, str("bar-sp-", mi)), r_speed, fill_c, track_col, 4.5, 2.25))
                )
                .child(
                    kui_ui::div(ui)
                        .w(48.0)
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(ui, eid_key(base, str("bar-ql-", mi)), r_qual, fill_c, track_col, 4.5, 2.25))
                )
                .child(
                    kui_ui::div(ui)
                        .w(44.0)
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(ui, eid_key(base, str("bar-cs-", mi)), r_cost, fill_c, track_col, 4.5, 2.25))
                );
            row = row.child(meters);
        } else {
            row = row.child(
                kui_ui::div(ui)
                    .w(148.0)
                    .flex_none()
                    .flex_row()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Varies", "动态匹配"))
                            .text_size(11.5)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            );
        }
    }
    row
}

fn build_model_rows(
    ui: kui_ui::Ui&,
    base: u64,
    models: const PickerModel[:],
    selected_idx: i64,
    active_idx: i64,
    pointing: bool,
    thinking: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rows_surface = eid_key(base, "mdp-rows-surface");
    let active_opt = opt_eid(base, active_idx);
    let pill_ready = models.len > 0
        && ui.bounds_of(rows_surface).size.width >= 1.0
        && ui.bounds_of(active_opt).size.height >= 1.0;

    let track_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let rest_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.25) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) };

    var rows_col = kui_ui::div(ui)
        .id_u64(rows_surface)
        .relative()
        .flex_col()
        .gap(2.0);

    if models.len > 0 {
        rows_col = rows_col.child(
            kui::pro_pill_indicator(ui, rows_surface, active_opt, 7.0, p.chip, p.line_soft, false)
        );
    }

    var mi: i64 = 0;
    while mi < models.len {
        let is_selected = mi == selected_idx;
        let is_lit = mi == active_idx;
        let dim_row = pointing && !is_lit;
        rows_col = rows_col.child(build_model_row(
            ui,
            base,
            mi,
            models[mi],
            is_selected,
            is_lit,
            dim_row,
            thinking,
            narrow,
            pill_ready,
            track_col,
            rest_fill,
            p,
        ));
        mi += 1;
    }
    rows_col
}

fn build_effort_btn(
    ui: kui_ui::Ui&,
    base: u64,
    lvl: ThinkingEffort,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let lbl = lvl.label(ui);
    var btn = kui_ui::div(ui)
        .id_u64(effort_eid(base, lvl))
        .role(kgpui::Role.RadioButton)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(22.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(4.5)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(if active { p.strong } else { p.text })
                .whitespace_nowrap()
        );
    if active && !pill_ready {
        btn = btn.bg(p.card).border_1().border_color(p.line).shadow_sm();
    }
    btn
}

fn build_effort_strip(
    ui: kui_ui::Ui&,
    base: u64,
    levels: const ThinkingEffort[:],
    current_effort: ThinkingEffort,
    p: kui::ProPalette,
) -> kui_ui::El {
    let strip_surface = eid_key(base, "eff-strip");
    let active_eff_eid = effort_eid(base, current_effort);
    let pill_ready = ui.bounds_of(strip_surface).size.width >= 1.0
        && ui.bounds_of(active_eff_eid).size.height >= 1.0;

    var strip = kui_ui::div(ui)
        .id_u64(strip_surface)
        .relative()
        .p(2.0)
        .rounded(6.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, strip_surface, active_eff_eid, 4.5, p.card, p.line, true));

    var li: i64 = 0;
    while li < levels.len {
        let lvl = levels[li];
        strip = strip.child(build_effort_btn(ui, base, lvl, lvl == current_effort, pill_ready, p));
        li += 1;
    }
    strip
}

// --- Main Render ---

fn render(s: ModelPicker&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let pid = s.id_str();
    let base = kui_ui::eid_hash(pid);

    // 1. Handle clicks, pointer hover, and keyboard navigation BEFORE rendering dependent UI.
    s.update(ui, base);

    // 2. Measure container width via ui.bounds_of(base) with Rust breakpoint (< 350.0).
    let measured = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 1.0 {
        ui.request_animation_frame();
    }
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        ui.viewport_w
    } else {
        s.measured_width
    };
    s.measured_width = width;
    let narrow = width < 350.0;

    if s.loading {
        return render_loading_state(ui, base, width, p);
    }
    if s.empty {
        return render_empty_state(ui, base, p);
    }

    let n = s.models.len;
    let sel_idx = if n > 0 { min(n - 1, max(0, s.selected_idx)) } else { 0 };
    let active_idx = if n > 0 { min(n - 1, max(0, s.inspected_idx)) } else { 0 };
    let selected_m = if n > 0 {
        s.models[sel_idx]
    } else {
        picker_model_new("claude-sonnet", "Claude Sonnet 4.5", "claude", "")
    };
    let has_inspected = n > 0;
    let inspected_m = if has_inspected { s.models[active_idx] } else { selected_m };

    // 3. Trigger button with tactile hover/press physics, pro_swap_label, bulb indicator, and chevron.
    let trigger_eid = eid_key(base, "mdp-trigger");
    let trig_hov = kui::pro_snappy(ui, eid_key(trigger_eid, "hov"), ui.is_hovered(trigger_eid));
    let trig_prs = kui::pro_snappy(ui, eid_key(trigger_eid, "prs"), ui.control_pressed(trigger_eid));
    let trig_sel = kui::pro_phase(ui, eid_key(trigger_eid, "sel"), s.open, 0.20, 0.20);
    let trig_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, max(trig_hov, trig_sel));
    let trig_dy: f32 = if rm { 0.0 } else { 0.5 * trig_prs };

    var trigger_inner = kui_ui::div(ui)
        .relative()
        .top(trig_dy)
        .h(28.0)
        .pl(6.0)
        .pr(7.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(render_trigger_provider_icon(ui, selected_m, p))
        .child(kui::pro_swap_label(
            ui,
            eid_key(base, "trigger-name-lbl"),
            selected_m.name,
            13.0,
            if s.open { p.strong } else { p.text },
            true,
        ));
    if s.thinking {
        trigger_inner = trigger_inner.child(kui::pro_svg(ui, SVG_BULB, 14.0, 24.0, p.blue));
    }
    trigger_inner = trigger_inner.child(kui::pro_icon(
        ui,
        if s.open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
        13.0,
        p.muted,
    ));

    let trig_aria = if s.thinking {
        str("Model: ", selected_m.name, ", Extended thinking on")
    } else {
        str("Model: ", selected_m.name)
    };
    let trigger_btn = kui_ui::div(ui)
        .id_u64(trigger_eid)
        .role(kgpui::Role.Button)
        .aria_label(trig_aria)
        .expanded(s.open)
        .selected(s.open)
        .tab_index(0)
        .flex_none()
        .rounded(6.0)
        .bg(trig_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(trigger_inner);

    let trigger_bar = if s.demo_chrome {
        kui_ui::div(ui)
            .id_u64(eid_key(base, "trigger-bar"))
            .w_full()
            .max_w(376.0)
            .p(10.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow_sm()
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .px_pad(4.0)
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Ask anything…", "输入任意问题…"))
                            .text_size(13.0)
                            .text_color(p.muted)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(trigger_btn)
                    .child(
                        kui_ui::div(ui)
                            .size(28.0)
                            .flex_none()
                            .rounded(7.0)
                            .bg(p.primary)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.0, p.on_primary))
                    )
            )
    } else {
        var bare_bar = kui_ui::div(ui)
            .id_u64(eid_key(base, "trigger-bar"))
            .w_full()
            .max_w(376.0)
            .flex_row();
        if s.align == ModelMenuAlign.End {
            bare_bar = bare_bar.justify_end();
        }
        bare_bar.child(trigger_btn)
    };

    // 4. Animated Menu Popover Presence (0.20s open / 0.15s close + 5px vertical settle).
    let menu_amt = kui::pro_phase(ui, eid_key(base, "mdp-menu"), s.open, 0.20, 0.15);
    let show_menu = s.open || menu_amt > 0.003;

    var stack = kui_ui::div(ui)
        .id_u64(eid_key(base, "mdp-stack"))
        .w_full()
        .max_w(376.0)
        .flex_col()
        .gap(6.0);

    if show_menu {
        // Column header (`MODEL` | `SPEED` `QUALITY` `COST`)
        var head = kui_ui::div(ui)
            .h(26.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "MODEL", "模型"))
                    .text_size(10.0)
                    .font_semibold()
                    .text_color(p.muted)
                    .whitespace_nowrap()
            );
        if !narrow {
            head = head.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .w(44.0)
                            .flex_row()
                            .justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "SPEED", "速度")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .w(48.0)
                            .flex_row()
                            .justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "QUALITY", "质量")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .w(44.0)
                            .flex_row()
                            .justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "COST", "成本")).text_size(10.0).font_semibold().text_color(p.muted).whitespace_nowrap())
                    )
            );
        }

        // Model rows with liquid pro_pill_indicator, pro_check_draw, and 0.34s pro_spring_bar_keyed
        let rows_col = build_model_rows(ui, base, s.models, sel_idx, active_idx, s.pointing, s.thinking, narrow, p);

        // Monochrome capsule switches (34x20, use_blue: false, proper aria labels, zero duplicate visible labels)
        let think_sw_id = str(pid, ":sw-thinking");
        let think_sw_eid = kui_ui::eid_hash(think_sw_id);
        let think_sw_in = if ui.was_clicked(think_sw_eid) { !s.thinking } else { s.thinking };
        let think_sw_el, _ = kui::pro_switch_aria(
            ui,
            think_sw_id,
            think_sw_in,
            kui::tr(ui, "Extended thinking", "深度思考"),
            34.0,
            20.0,
            false,
        );

        let web_sw_id = str(pid, ":sw-web");
        let web_sw_eid = kui_ui::eid_hash(web_sw_id);
        let web_sw_in = if ui.was_clicked(web_sw_eid) { !s.web_search } else { s.web_search };
        let web_sw_el, _ = kui::pro_switch_aria(
            ui,
            web_sw_id,
            web_sw_in,
            kui::tr(ui, "Web search", "联网搜索"),
            34.0,
            20.0,
            false,
        );

        // Settings section: Extended thinking + unfolding Effort (pro_fold 34px) + Web search
        let think_row = kui_ui::div(ui)
            .id_u64(eid_key(base, "row-thinking"))
            .h(34.0)
            .px_pad(8.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w(18.0)
                    .flex_none()
                    .flex_row()
                    .justify_center()
                    .child(kui::pro_svg(ui, SVG_BULB, 15.0, 24.0, if s.thinking { p.blue } else { p.text }))
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Extended thinking", "深度思考"))
                    .flex_1()
                    .min_w_0()
                    .text_size(12.5)
                    .text_color(p.ink)
            )
            .child(think_sw_el);

        let eff_amt = kui::pro_phase(ui, eid_key(base, "effort-fold-phase"), s.thinking, 0.24, 0.24);
        let show_effort = s.thinking || eff_amt > 0.002;

        let web_row = kui_ui::div(ui)
            .id_u64(eid_key(base, "row-web-search"))
            .h(34.0)
            .px_pad(8.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w(18.0)
                    .flex_none()
                    .flex_row()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, if s.web_search { p.blue } else { p.text }))
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索"))
                    .flex_1()
                    .min_w_0()
                    .text_size(12.5)
                    .text_color(p.ink)
            )
            .child(web_sw_el);

        var settings_section = kui_ui::div(ui)
            .mt(4.0)
            .pt(4.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(2.0)
            .child(think_row);

        if show_effort {
            let eff_levels: ThinkingEffort[3] = [ThinkingEffort.Low, ThinkingEffort.Medium, ThinkingEffort.High];
            let seg_strip = build_effort_strip(ui, base, eff_levels, s.effort, p);
            let effort_body = kui_ui::div(ui)
                .w_full()
                .pl(if narrow { 8.0 } else { 36.0 })
                .pr(8.0)
                .pt(2.0)
                .pb(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Effort", "思考强度"))
                        .text_size(12.0)
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
                .child(seg_strip);
            settings_section = settings_section.child(
                kui::pro_fold(ui, eid_key(base, "effort-fold"), eff_amt, 34.0, effort_body)
            );
        }

        settings_section = settings_section.child(web_row);

        // Footer tray: separate "~" + rolling first-token latency & price per 1M tokens + keycaps
        let footer_caption = if has_inspected {
            if inspected_m.has_metrics {
                let secs, price = compute_effective_tray_stats(inspected_m.metrics, s.thinking, s.effort, s.web_search);
                let shown_secs, secs_dy = kui::pro_rolling_value(ui, eid_key(base, "roll-ttft"), secs);
                let shown_price, price_dy = kui::pro_rolling_value(ui, eid_key(base, "roll-price"), price);
                let ttft_s = format_tenths_s(shown_secs);
                let price_s = format_price_per_m(shown_price, price);

                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(
                        kui_ui::text_el(ui, "~")
                            .text_size(11.5)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_key(base, "roll-ttft-el"))
                            .relative()
                            .top(secs_dy)
                            .child(
                                kui_ui::text_el(ui, ttft_s)
                                    .text_size(12.0)
                                    .font_semibold()
                                    .text_color(p.ink)
                                    .whitespace_nowrap()
                            )
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "first token ·", "首字延迟 ·"))
                            .text_size(11.5)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_key(base, "roll-price-el"))
                            .relative()
                            .top(price_dy)
                            .child(
                                kui_ui::text_el(ui, price_s)
                                    .text_size(12.0)
                                    .font_semibold()
                                    .text_color(p.ink)
                                    .whitespace_nowrap()
                            )
                    )
            } else {
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Routes automatically by prompt complexity", "按提示词复杂度自动路由最优模型"))
                            .truncate()
                            .text_size(11.5)
                            .text_color(p.muted)
                    )
            }
        } else {
            kui_ui::div(ui).flex_1().min_w_0()
        };

        var tray = kui_ui::div(ui)
            .min_h(36.0)
            .px_pad(12.0)
            .py_pad(6.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(footer_caption);

        if !narrow {
            tray = tray.child(
                kui_ui::div(ui)
                    .id_u64(eid_key(base, "keycap-hints"))
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(3.0)
                    .child(
                        kui_ui::div(ui)
                            .h(19.0)
                            .px_pad(5.0)
                            .rounded(4.0)
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, "↑↓").text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .h(19.0)
                            .px_pad(5.0)
                            .rounded(4.0)
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_svg(ui, SVG_RETURN_KEY, 10.5, 16.0, p.muted))
                    )
            );
        }

        let menu_card = kui_ui::div(ui)
            .id_u64(eid_key(base, "mdp-menu-card"))
            .w_full()
            .max_w(376.0)
            .rounded(12.0)
            .bg(if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) })
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .p(5.0)
                    .flex_col()
                    .child(head)
                    .child(rows_col)
                    .child(settings_section)
            )
            .child(tray);

        let menu_el = kui_ui::div(ui)
            .id_u64(eid_key(base, "mdp-menu-wrap"))
            .relative()
            .w_full()
            .top(5.0 * (1.0 - menu_amt))
            .opacity(menu_amt)
            .child(menu_card);

        if s.side == ModelMenuSide.Top {
            stack = stack.child(menu_el).child(trigger_bar);
        } else {
            stack = stack.child(trigger_bar).child(menu_el);
        }
    } else {
        stack = stack.child(trigger_bar);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Model picker", "模型选择器"))
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .min_w_0()
        .p(if narrow { 12.0 } else { 20.0 })
        .flex_col()
        .items_center()
        .child(stack)
}

// --- Session-Isolated Preview Demo ---

var previews: ModelPicker[16] = [ModelPicker {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo(PREVIEW_DEMO_KEYS[slot]) {
        init_picker(s, "model-picker");
    }
    s.render(ui)
}
