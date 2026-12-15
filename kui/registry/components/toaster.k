// Toaster — Calm stacked notification toasts with hover/F8 fan-out, per-toast auto-dismiss
// countdown timers with hover pause, stable-ID promise spinner-to-check morphing,
// horizontal drag-to-swipe dismissal, and keyboard controls.
// 1:1 source-level, visual, animation, drag-to-swipe, timer, and keyboard pure-K port of:
//   - KUI registry/src/components/toaster.rs
//   - KUI apps/story/src/extra_story/affect_pro.rs

namespace kui_toaster;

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
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let ICON_DOC: const u8[:] = "<path d=\"M7 3.5h7l4.5 4.5v11a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 19V5A1.5 1.5 0 0 1 7 3.5zM14 3.5V8h4.5M8.5 12.5h7M8.5 16h5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_FLOPPY: const u8[:] = "<path d=\"M6 4h9.5L20 8.5V18a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM8 4v4.5h7V4M8 20v-6h8v6\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_SYNC_ARROWS: const u8[:] = "<path d=\"M19.5 12a7.5 7.5 0 0 1-13.3 4.8M4.5 12a7.5 7.5 0 0 1 13.3-4.8M18 3.5v4h-4M6 20.5v-4h4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

const CARD_WIDTH: f32 = 356.0;
const CARD_HEIGHT: f32 = 68.0;
const FAN_GAP: f32 = 10.0;
const SWIPE_THRESHOLD: f32 = 72.0;
const MAX_TOASTS: i64 = 8;
const MAX_EXITING: i64 = 8;
const MAX_EVENTS: i64 = 32;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:toaster:slot0",  "demo:toaster:slot1",
    "demo:toaster:slot2",  "demo:toaster:slot3",
    "demo:toaster:slot4",  "demo:toaster:slot5",
    "demo:toaster:slot6",  "demo:toaster:slot7",
    "demo:toaster:slot8",  "demo:toaster:slot9",
    "demo:toaster:slot10", "demo:toaster:slot11",
    "demo:toaster:slot12", "demo:toaster:slot13",
    "demo:toaster:slot14", "demo:toaster:slot15",
];

// --- UTF-8 Bounded Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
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

fn copy_transition_key(title: const u8[:], has_desc: bool, desc: const u8[:]) -> i64 {
    var h: u64 = 14695981039346656037;
    var ti: i64 = 0;
    while ti < title.len {
        h ^= title[ti];
        h *= 1099511628211;
        ti += 1;
    }
    h ^= 31;
    h *= 1099511628211;
    if has_desc {
        h ^= 1;
        h *= 1099511628211;
        var di: i64 = 0;
        while di < desc.len {
            h ^= desc[di];
            h *= 1099511628211;
            di += 1;
        }
    }
    (h & 0x7FFFFFFFFFFFFFFF) as i64
}

// --- Deterministic ElementId Helpers ---

fn root_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(id_str)
}

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn eid_with_u64(base: u64, prefix: const u8[:], num: u64) -> u64 {
    var buf: u8[..48] = [];
    let n = utf8_clip(prefix, 24);
    if n > 0 { buf.append(prefix[0..n]); }
    format(buf, num as i64);
    kui_ui::eid_child(base, buf)
}

fn trigger_btn_eid(base: u64, preset: const u8[:]) -> u64 {
    var buf: u8[..48] = [];
    buf.append("trig-");
    let n = utf8_clip(preset, 32);
    if n > 0 { buf.append(preset[0..n]); }
    kui_ui::eid_child(base, buf)
}

fn stack_region_eid(base: u64) -> u64 { eid_key(base, "toast-stack-region") }
fn toast_card_eid(base: u64, toast_id: u64) -> u64 { eid_with_u64(base, "toast-", toast_id) }
fn toast_icon_eid(card_eid: u64) -> u64 { eid_key(card_eid, "icon") }
fn toast_ring_eid(icon_eid: u64) -> u64 { eid_key(icon_eid, "ring-sweep") }
fn toast_mark_eid(icon_eid: u64) -> u64 { eid_key(icon_eid, "mark-draw") }
fn toast_copy_eid(card_eid: u64) -> u64 { eid_key(card_eid, "copy-vtx") }
fn toast_action_eid(card_eid: u64) -> u64 { eid_key(card_eid, "act-btn") }
fn toast_close_eid(card_eid: u64) -> u64 { eid_key(card_eid, "close-btn") }
fn toast_hairline_eid(card_eid: u64) -> u64 { eid_key(card_eid, "hairline") }
fn toast_hairline_fill_eid(card_eid: u64) -> u64 { eid_key(card_eid, "hairline-fill") }
fn toast_exit_eid(base: u64, toast_id: u64) -> u64 { eid_with_u64(base, "toast-exit-", toast_id) }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "toast-empty") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "toast-loading") }

// --- Public API Types (1:1 Rust Parity with toaster.rs) ---

// Corner or edge anchor metadata for `Toaster`.
enum ToastPosition {
    TopLeft,
    TopCenter,
    TopRight,
    BottomLeft,
    BottomCenter,
    BottomRight,
}

type ToasterPosition = ToastPosition;

// Visual and lifecycle variant of a `ToastItem`.
enum ToastKind {
    // Calm neutral info notification.
    Default,
    // Emerald check confirmation.
    Success,
    // Reversible notification carrying an inline action button (e.g. `Undo`).
    Action,
    // Non-blocking red cross alert.
    Error,
    // Amber warning alert.
    Warning,
    // Blue informational notification.
    Info,
    // Async operation that starts spinning (`Saving…`) and morphs into a check (`Saved`).
    Promise { resolved: bool },
}

fn kind_promise_pending() -> ToastKind { ToastKind.Promise { resolved: false } }
fn kind_promise_resolved() -> ToastKind { ToastKind.Promise { resolved: true } }

fn is_promise_pending(kind: ToastKind) -> bool {
    match kind {
        Promise pr => !pr.resolved,
        _ => false,
    }
}

fn is_promise_resolved(kind: ToastKind) -> bool {
    match kind {
        Promise pr => pr.resolved,
        _ => false,
    }
}

fn is_success_kind(kind: ToastKind) -> bool {
    match kind {
        Success => true,
        Promise pr => pr.resolved,
        _ => false,
    }
}

fn is_error_kind(kind: ToastKind) -> bool {
    match kind {
        Error => true,
        _ => false,
    }
}

fn is_warning_kind(kind: ToastKind) -> bool {
    match kind {
        Warning => true,
        _ => false,
    }
}

fn kind_eq(lhs: ToastKind, rhs: ToastKind) -> bool {
    match lhs {
        Default => match rhs { Default => true, _ => false },
        Success => match rhs { Success => true, _ => false },
        Action => match rhs { Action => true, _ => false },
        Error => match rhs { Error => true, _ => false },
        Warning => match rhs { Warning => true, _ => false },
        Info => match rhs { Info => true, _ => false },
        Promise lpr => match rhs { Promise rpr => lpr.resolved == rpr.resolved, _ => false },
    }
}

// Public toast specification pushed onto `Toaster`.
struct ToastItem {
    id: u64 = 0,
    kind: ToastKind = ToastKind.Default,
    title: u8[..96] = [],
    has_description: bool = false,
    description: u8[..128] = [],
    has_resolved_title: bool = false,
    resolved_title: u8[..96] = [],
    has_resolved_description: bool = false,
    resolved_description: u8[..128] = [],
    has_action_label: bool = false,
    action_label: u8[..48] = [],
    // Auto-dismiss duration in milliseconds (`has_duration_ms == false` keeps toast pinned).
    has_duration_ms: bool = true,
    duration_ms: u64 = 4600,
    // Milliseconds before a `Promise` toast resolves from spinning arc to check mark.
    promise_resolve_ms: u64 = 1500,
}

// Construct a plain `ToastKind.Default` notification.
fn item_new(id: u64, title: const u8[:]) -> ToastItem {
    ToastItem {
        id: id,
        kind: ToastKind.Default,
        title: buf96(title),
        has_description: false,
        has_resolved_title: false,
        has_resolved_description: false,
        has_action_label: false,
        has_duration_ms: true,
        duration_ms: 4600,
        promise_resolve_ms: 1500,
        ..
    }
}

// Overloaded constructor matching Rust `ToastItem::new(id, title)`.
fn new(id: u64, title: const u8[:]) -> ToastItem {
    item_new(id, title)
}

// Set secondary description copy beneath the toast title.
fn with_description(item: ToastItem, desc: const u8[:]) -> ToastItem {
    var out = item;
    out.has_description = true;
    out.description = buf128(desc);
    out
}

// Override the `ToastKind` variant.
fn with_kind(item: ToastItem, kind: ToastKind) -> ToastItem {
    var out = item;
    out.kind = kind;
    out
}

// Attach an inline action button (such as `"Undo"`).
fn with_action(item: ToastItem, label: const u8[:]) -> ToastItem {
    var out = item;
    out.has_action_label = label.len > 0;
    out.action_label = buf48(label);
    out
}

// Configure auto-dismiss lifetime (`has_duration = false` disables auto-dismiss).
fn with_duration_ms(item: ToastItem, has_duration: bool, duration_ms: u64) -> ToastItem {
    var out = item;
    out.has_duration_ms = has_duration && duration_ms > 0;
    out.duration_ms = if out.has_duration_ms { duration_ms } else { 0 };
    out
}

// Convenience overload: positive milliseconds enables auto-dismiss; `<= 0` pins the toast (`None`).
fn with_duration_ms(item: ToastItem, duration_ms: i64) -> ToastItem {
    if duration_ms <= 0 {
        return with_duration_ms(item, false, 0);
    }
    with_duration_ms(item, true, duration_ms as u64)
}

// Configure the resolved title and description for `ToastKind.Promise`.
fn with_promise_resolution(
    item: ToastItem,
    resolve_ms: u64,
    title: const u8[:],
    description: const u8[:],
) -> ToastItem {
    var out = item;
    out.kind = ToastKind.Promise { resolved: false };
    out.promise_resolve_ms = resolve_ms;
    out.has_resolved_title = true;
    out.resolved_title = buf96(title);
    out.has_resolved_description = description.len > 0;
    out.resolved_description = buf128(description);
    out
}

// Typed events emitted by `Toaster`.
enum ToasterEvent {
    Pushed { id: u64, kind: ToastKind },
    PromiseResolved { id: u64 },
    ActionClicked { id: u64, label: u8[..48] },
    Dismissed { id: u64 },
    ExpandedChanged { expanded: bool },
}

// --- Live / Exiting / Drag Runtime Records ---

struct LiveToast {
    spec: ToastItem = ToastItem {},
    last_tick_secs: f64 = 0.0,
    active_elapsed_ms: f32 = 0.0,
    promise_elapsed_ms: f32 = 0.0,
    swipe_release: kui_ui::Slide = kui_ui::Slide {},
    top_slide: kui_ui::Slide = kui_ui::Slide {},
    scale_slide: kui_ui::Slide = kui_ui::Slide {},
    alpha_slide: kui_ui::Slide = kui_ui::Slide {},
    last_target_top: f32 = 0.0,
    last_target_scale: f32 = 1.0,
    last_target_alpha: f32 = 1.0,
}

fn live_toast_from_spec(spec: ToastItem, slot: i64, entering: bool, expanded_init: bool, now_s: f64) -> LiveToast {
    let init_top: f32 = if entering {
        -16.0
    } else if expanded_init {
        slot * (CARD_HEIGHT + FAN_GAP)
    } else {
        slot * 13.0
    };
    let init_scale: f32 = if entering {
        0.96
    } else if expanded_init {
        1.0
    } else {
        max(0.84, 1.0 - slot * 0.06)
    };
    let init_alpha: f32 = if expanded_init || slot == 0 { 1.0 } else { 0.0 };
    LiveToast {
        spec: spec,
        last_tick_secs: now_s,
        active_elapsed_ms: 0.0,
        promise_elapsed_ms: 0.0,
        swipe_release: kui_ui::slide_snappy(0.0),
        top_slide: kui_ui::slide_snappy(init_top),
        scale_slide: kui_ui::slide_snappy(init_scale),
        alpha_slide: kui_ui::slide_snappy(init_alpha),
        last_target_top: init_top,
        last_target_scale: init_scale,
        last_target_alpha: init_alpha,
    }
}

struct ExitingToast {
    spec: ToastItem = ToastItem {},
    base_top: f32 = 0.0,
    base_scale: f32 = 1.0,
    start_dx: f32 = 0.0,
    travel_dx: f32 = 56.0,
    exit_slide: kui_ui::Slide = kui_ui::Slide {},
    started_at: f64 = 0.0,
}

struct ActiveDrag {
    active: bool = false,
    toast_id: u64 = 0,
    start_x: f32 = 0.0,
    current_dx: f32 = 0.0,
}

struct ExitRenderSpec {
    id: u64 = 0,
    kind: ToastKind = ToastKind.Default,
    title: u8[..96] = [],
    has_description: bool = false,
    description: u8[..128] = [],
    top: f32 = 0.0,
    scale: f32 = 1.0,
    dx: f32 = 0.0,
    opacity: f32 = 1.0,
}

struct CardRenderSpec {
    id: u64 = 0,
    slot: i64 = 0,
    kind: ToastKind = ToastKind.Default,
    title: u8[..96] = [],
    has_description: bool = false,
    description: u8[..128] = [],
    has_action_label: bool = false,
    action_label: u8[..48] = [],
    has_timer_frac: bool = false,
    timer_frac: f32 = 0.0,
    drag_dx: f32 = 0.0,
    is_dragging: bool = false,
    is_hovered: bool = false,
    anim_top: f32 = 0.0,
    anim_scale: f32 = 1.0,
    anim_content: f32 = 1.0,
}

// Calm stacked notification toaster with trigger deck, hover/F8 fan-out, timers, and swipe dismiss.
struct Toaster {
    initialized: bool = false,
    id_str: u8[..64] = [],
    position: ToastPosition = ToastPosition.BottomRight,
    visible_toasts: i64 = 3,
    default_duration_ms: u64 = 4600,
    always_expand: bool = false,
    show_hairline: bool = true,
    show_triggers: bool = true,
    hovered_stack: bool = false,
    keyboard_expanded: bool = false,
    has_hovered_card: bool = false,
    hovered_card_id: u64 = 0,
    active_drag: ActiveDrag = ActiveDrag {},
    next_id: u64 = 4,
    toasts: LiveToast[..8] = [],
    exiting_toasts: ExitingToast[..8] = [],
    stack_h_slide: kui_ui::Slide = kui_ui::Slide {},
    last_stack_h: f32 = 108.0,
    seeded_lang_zh: bool = false,
    custom_seeded: bool = false,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    event_log: ToasterEvent[..32] = [],
}

type State = Toaster;

// --- Seeding & Stack Height Helpers ---

fn target_stack_height(visible_n: i64, fanned: bool) -> f32 {
    if visible_n <= 0 { return 72.0; }
    if fanned {
        return visible_n * CARD_HEIGHT + (visible_n - 1) * FAN_GAP + 8.0;
    }
    CARD_HEIGHT + (visible_n - 1) * 14.0 + 12.0
}

fn seed_initial_toasts(zh: bool, expanded_init: bool, now_s: f64) -> LiveToast[..8] {
    var out: LiveToast[..8] = [];
    if zh {
        let s0 = item_new(3, "正在保存报告…")
            .with_description("Q3-Board-Report.pdf · 4.2 MB")
            .with_promise_resolution(1700, "报告已保存", "已自动同步给 8 位协作成员")
            .with_duration_ms(false, 0);
        let s1 = item_new(2, "已移至废纸篓")
            .with_description("Q2-Forecast-Archive.xlsx")
            .with_kind(ToastKind.Action)
            .with_action("撤销")
            .with_duration_ms(false, 0);
        let s2 = item_new(1, "草稿已自动保存")
            .with_description("财务季报 · 保留全部修订记录")
            .with_kind(ToastKind.Success)
            .with_duration_ms(false, 0);
        out.push(live_toast_from_spec(s0, 0, false, expanded_init, now_s));
        out.push(live_toast_from_spec(s1, 1, false, expanded_init, now_s));
        out.push(live_toast_from_spec(s2, 2, false, expanded_init, now_s));
    } else {
        let s0 = item_new(3, "Saving report…")
            .with_description("Q3-Board-Report.pdf · 4.2 MB")
            .with_promise_resolution(1700, "Saved & synced", "Shared with 8 workspace reviewers")
            .with_duration_ms(false, 0);
        let s1 = item_new(2, "Moved to trash")
            .with_description("Q2-Forecast-Archive.xlsx")
            .with_kind(ToastKind.Action)
            .with_action("Undo")
            .with_duration_ms(false, 0);
        let s2 = item_new(1, "Draft saved")
            .with_description("Q3 Board Report · all changes kept")
            .with_kind(ToastKind.Success)
            .with_duration_ms(false, 0);
        out.push(live_toast_from_spec(s0, 0, false, expanded_init, now_s));
        out.push(live_toast_from_spec(s1, 1, false, expanded_init, now_s));
        out.push(live_toast_from_spec(s2, 2, false, expanded_init, now_s));
    }
    out
}

fn init_toaster(t: Toaster&, id: const u8[:] = "app-toaster", zh: bool = false) {
    let now_s = kui_ui::now_secs();
    t.initialized = true;
    t.id_str = buf64(id);
    t.position = ToastPosition.BottomRight;
    t.visible_toasts = 3;
    t.default_duration_ms = 4600;
    t.always_expand = false;
    t.show_hairline = true;
    t.show_triggers = true;
    t.hovered_stack = false;
    t.keyboard_expanded = false;
    t.has_hovered_card = false;
    t.hovered_card_id = 0;
    t.active_drag = ActiveDrag {};
    t.next_id = 4;
    t.toasts = seed_initial_toasts(zh, false, now_s);
    t.exiting_toasts = [];
    t.stack_h_slide = kui_ui::slide_snappy(108.0);
    t.last_stack_h = 108.0;
    t.seeded_lang_zh = zh;
    t.custom_seeded = false;
    t.started_at = now_s;
    t.loading = false;
    t.empty = false;
    t.event_log = [];
}

// Construct a `Toaster` with interactive trigger buttons and 3 pre-seeded stacked toasts.
fn new(id: const u8[:] = "app-toaster") -> Toaster {
    var t = Toaster {};
    let zh = kui::ui_language() == kui::UiLanguage.Chinese;
    init_toaster(t, id, zh);
    t
}

fn sync_initial_layout_springs(t: Toaster&) {
    let vis_n = min(t.toasts.len, t.visible_toasts);
    let expanded = t.is_fanned_out();
    let h0 = target_stack_height(vis_n, expanded);
    t.last_stack_h = h0;
    t.stack_h_slide = kui_ui::slide_snappy(h0);
    var slot: i64 = 0;
    while slot < t.toasts.len {
        let top0: f32 = if expanded {
            slot * (CARD_HEIGHT + FAN_GAP)
        } else {
            slot * 13.0
        };
        let scale0: f32 = if expanded { 1.0 } else { max(0.84, 1.0 - slot * 0.06) };
        let alpha0: f32 = if expanded || slot == 0 { 1.0 } else { 0.0 };
        t.toasts[slot].top_slide = kui_ui::slide_snappy(top0);
        t.toasts[slot].scale_slide = kui_ui::slide_snappy(scale0);
        t.toasts[slot].alpha_slide = kui_ui::slide_snappy(alpha0);
        t.toasts[slot].last_target_top = top0;
        t.toasts[slot].last_target_scale = scale0;
        t.toasts[slot].last_target_alpha = alpha0;
        slot += 1;
    }
}

// --- Public Builder Chain (1:1 Rust Parity) ---

// Configure the anchor position metadata.
fn with_position(t: Toaster, position: ToastPosition) -> Toaster {
    var out = t;
    out.position = position;
    out
}

// Set the maximum number of toasts visible simultaneously in the stack (`default = 3`).
fn with_visible_toasts(t: Toaster, count: i64) -> Toaster {
    var out = t;
    out.visible_toasts = max(1, min(MAX_TOASTS, count));
    sync_initial_layout_springs(out);
    out
}

// Set the default auto-dismiss duration in milliseconds (`default = 4600`, clamped `>= 800`).
fn with_duration(t: Toaster, duration_ms: u64) -> Toaster {
    var out = t;
    out.default_duration_ms = if duration_ms < 800 { 800 } else { duration_ms };
    out
}

// Keep the stack permanently fanned out instead of only on hover / `F8`.
fn with_expand(t: Toaster, expand: bool) -> Toaster {
    var out = t;
    out.always_expand = expand;
    sync_initial_layout_springs(out);
    out
}

// Show or hide the `1.5px` bottom countdown hairline on auto-dismissing toasts.
fn with_hairline(t: Toaster, hairline: bool) -> Toaster {
    var out = t;
    out.show_hairline = hairline;
    out
}

// Show or hide the built-in interactive trigger card above the stack.
fn with_triggers(t: Toaster, show: bool) -> Toaster {
    var out = t;
    out.show_triggers = show;
    out
}

// Seed an explicit initial list of `ToastItem`s (newest first, up to 8).
fn with_toasts(t: Toaster, items: const ToastItem[:]) -> Toaster {
    var out = t;
    let now_s = kui_ui::now_secs();
    var max_id: u64 = 0;
    var next_list: LiveToast[..8] = [];
    let lim = min(items.len, MAX_TOASTS);
    var idx: i64 = 0;
    while idx < lim {
        if items[idx].id > max_id { max_id = items[idx].id; }
        next_list.push(live_toast_from_spec(items[idx], idx, false, out.is_fanned_out(), now_s));
        idx += 1;
    }
    out.next_id = max_id + 1;
    out.toasts = next_list;
    out.exiting_toasts = [];
    out.custom_seeded = true;
    sync_initial_layout_springs(out);
    out
}

// Enable or disable the loading skeleton state.
fn with_loading(t: Toaster, loading: bool) -> Toaster {
    var out = t;
    out.loading = loading;
    out
}

// Enable or disable the empty state override.
fn with_empty(t: Toaster, empty: bool) -> Toaster {
    var out = t;
    out.empty = empty;
    out
}

// --- Public Queries, Event Log, and Mutations ---

fn push_event(t: Toaster&, ev: ToasterEvent) {
    if t.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < t.event_log.len {
            t.event_log[idx] = t.event_log[idx + 1];
            idx += 1;
        }
        t.event_log[t.event_log.len - 1] = ev;
        return;
    }
    t.event_log.push(ev);
}

fn take_events(t: Toaster&) -> ToasterEvent[..32] {
    var out: ToasterEvent[..32] = [];
    var idx: i64 = 0;
    while idx < t.event_log.len {
        out.push(t.event_log[idx]);
        idx += 1;
    }
    t.event_log.resize(0);
    out
}

fn event_count(t: const Toaster&) -> i64 {
    t.event_log.len
}

fn clear_events(t: Toaster&) {
    t.event_log.resize(0);
}

// Return the number of active toasts currently in the queue.
fn toast_count(t: const Toaster&) -> i64 {
    t.toasts.len
}

// Return whether the stack is currently fanned out.
fn is_fanned_out(t: const Toaster&) -> bool {
    t.always_expand || t.hovered_stack || t.keyboard_expanded || t.active_drag.active
}

// Allocate the next unique toast id.
fn allocate_id(t: Toaster&) -> u64 {
    let id = t.next_id;
    t.next_id += 1;
    id
}

// Push a `ToastItem` to the front of the stack (capacity 8, newest first).
fn push_toast(t: Toaster&, item: ToastItem) -> u64 {
    t.custom_seeded = true;
    let id = item.id;
    let kind = item.kind;
    if id + 1 > t.next_id { t.next_id = id + 1; }
    let now_s = kui_ui::now_secs();
    let entry = live_toast_from_spec(item, 0, true, false, now_s);
    if t.toasts.len < MAX_TOASTS {
        t.toasts.push(entry);
    }
    var idx = t.toasts.len - 1;
    while idx > 0 {
        t.toasts[idx] = t.toasts[idx - 1];
        idx -= 1;
    }
    t.toasts[0] = entry;
    t.push_event(ToasterEvent.Pushed { id: id, kind: kind });
    id
}

fn find_toast_idx(t: const Toaster&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < t.toasts.len {
        if t.toasts[idx].spec.id == id { return idx; }
        idx += 1;
    }
    -1
}

fn dismiss_with_motion(
    t: Toaster&,
    id: u64,
    start_dx: f32,
    travel_dx: f32,
    rm: bool,
) -> bool {
    let pos = find_toast_idx(t, id);
    if pos < 0 { return false; }
    let removed = t.toasts[pos];
    var shift = pos;
    while shift + 1 < t.toasts.len {
        t.toasts[shift] = t.toasts[shift + 1];
        shift += 1;
    }
    t.toasts.resize(t.toasts.len - 1);

    if t.has_hovered_card && t.hovered_card_id == id {
        t.has_hovered_card = false;
        t.hovered_card_id = 0;
    }
    if t.active_drag.active && t.active_drag.toast_id == id {
        t.active_drag = ActiveDrag {};
    }

    let eff_rm = rm || kui::disabled_motion();
    if !eff_rm && pos < t.visible_toasts {
        var exit_slide = kui_ui::slide_snappy(0.0);
        exit_slide.duration(1.0, 0.22, false);
        let ex = ExitingToast {
            spec: removed.spec,
            base_top: max(0.0, removed.last_target_top),
            base_scale: removed.last_target_scale,
            start_dx: start_dx,
            travel_dx: travel_dx,
            exit_slide: exit_slide,
            started_at: kui_ui::now_secs(),
        };
        if t.exiting_toasts.len >= MAX_EXITING {
            var xj: i64 = 0;
            while xj + 1 < t.exiting_toasts.len {
                t.exiting_toasts[xj] = t.exiting_toasts[xj + 1];
                xj += 1;
            }
            t.exiting_toasts[t.exiting_toasts.len - 1] = ex;
        } else {
            t.exiting_toasts.push(ex);
        }
    }

    t.push_event(ToasterEvent.Dismissed { id: id });
    true
}

// Dismiss a single toast by `id`, emitting `ToasterEvent.Dismissed`.
fn dismiss(t: Toaster&, id: u64, rm: bool = false) -> bool {
    dismiss_with_motion(t, id, 0.0, 56.0, rm)
}

// Dismiss the newest toast at the front of the stack.
fn dismiss_newest(t: Toaster&, rm: bool = false) -> bool {
    if t.toasts.len <= 0 { return false; }
    let front_id = t.toasts[0].spec.id;
    dismiss(t, front_id, rm)
}

// Toggle or set keyboard-pinned stack expansion, emitting `ToasterEvent.ExpandedChanged` on change.
fn set_expanded(t: Toaster&, expanded: bool) {
    let was = t.is_fanned_out();
    t.keyboard_expanded = expanded;
    let now_exp = t.is_fanned_out();
    if now_exp != was {
        t.push_event(ToasterEvent.ExpandedChanged { expanded: now_exp });
    }
}

// Push one of the 5 built-in demo preset notifications (`default`, `success`, `action`, `error`, `promise`).
fn trigger_preset(t: Toaster&, preset: const u8[:], zh: bool = false) -> u64 {
    let id = t.allocate_id();
    let dur = t.default_duration_ms;
    var item = item_new(id, "");
    if bytes_eq(preset, "default") {
        if zh {
            item = item_new(id, "分享链接已复制")
                .with_description("Q3 财务季报 · 团队成员只读权限")
                .with_kind(ToastKind.Default)
                .with_duration_ms(true, dur);
        } else {
            item = item_new(id, "Link copied to clipboard")
                .with_description("Q3 Board Report · workspace view access")
                .with_kind(ToastKind.Default)
                .with_duration_ms(true, dur);
        }
    } else if bytes_eq(preset, "success") {
        if zh {
            item = item_new(id, "草稿已保存")
                .with_description("Q3 财务季报 · 所有更改均已保留")
                .with_kind(ToastKind.Success)
                .with_duration_ms(true, dur);
        } else {
            item = item_new(id, "Draft saved")
                .with_description("Q3 Board Report · all changes kept")
                .with_kind(ToastKind.Success)
                .with_duration_ms(true, dur);
        }
    } else if bytes_eq(preset, "action") {
        if zh {
            item = item_new(id, "文件已移至废纸篓")
                .with_description("Q3-Board-Report.pdf")
                .with_kind(ToastKind.Action)
                .with_action("撤销")
                .with_duration_ms(true, 6000);
        } else {
            item = item_new(id, "File moved to trash")
                .with_description("Q3-Board-Report.pdf")
                .with_kind(ToastKind.Action)
                .with_action("Undo")
                .with_duration_ms(true, 6000);
        }
    } else if bytes_eq(preset, "error") {
        if zh {
            item = item_new(id, "云端同步失败")
                .with_description("连接上游存储超时，请稍后重试")
                .with_kind(ToastKind.Error)
                .with_duration_ms(true, 6000);
        } else {
            item = item_new(id, "Cloud sync failed")
                .with_description("Upstream connection timed out — retry shortly")
                .with_kind(ToastKind.Error)
                .with_duration_ms(true, 6000);
        }
    } else {
        if zh {
            item = item_new(id, "正在保存并发布…")
                .with_description("Q3-Board-Report.pdf · 4.2 MB")
                .with_promise_resolution(1450, "保存成功", "Q3 财务季报已同步给 8 位审阅人")
                .with_duration_ms(true, 5400);
        } else {
            item = item_new(id, "Saving changes…")
                .with_description("Q3-Board-Report.pdf · 4.2 MB")
                .with_promise_resolution(1450, "Saved", "Shared with 8 workspace reviewers")
                .with_duration_ms(true, 5400);
        }
    }
    t.push_toast(item)
}

// Handle clicking an inline toast action (e.g. `Undo`): emits `ActionClicked`, dismisses target,
// and pushes a 3600ms restoration confirmation toast.
fn handle_toast_action(
    t: Toaster&,
    toast_id: u64,
    label: const u8[:],
    zh: bool = false,
    rm: bool = false,
) {
    t.push_event(ToasterEvent.ActionClicked { id: toast_id, label: buf48(label) });
    let _ = dismiss(t, toast_id, rm);
    let confirm_id = t.allocate_id();
    let restored = if zh {
        item_new(confirm_id, "已撤销删除并恢复文件")
            .with_description("Q3-Board-Report.pdf 已回到原目录")
            .with_kind(ToastKind.Success)
            .with_duration_ms(true, 3600)
    } else {
        item_new(confirm_id, "File restored")
            .with_description("Q3-Board-Report.pdf returned to Finance")
            .with_kind(ToastKind.Success)
            .with_duration_ms(true, 3600)
    };
    let _ = t.push_toast(restored);
}

fn finish_drag(t: Toaster&, rm: bool) {
    if !t.active_drag.active { return; }
    let drag = t.active_drag;
    let was_fanned = t.is_fanned_out();
    t.active_drag = ActiveDrag {};
    if abs(drag.current_dx) >= SWIPE_THRESHOLD {
        let dir: f32 = if drag.current_dx >= 0.0 { 1.0 } else { -1.0 };
        let _ = dismiss_with_motion(t, drag.toast_id, drag.current_dx, dir * 130.0, rm);
    } else {
        let pos = find_toast_idx(t, drag.toast_id);
        if pos >= 0 {
            t.toasts[pos].swipe_release.reset(drag.current_dx);
            t.toasts[pos].swipe_release.duration(0.0, 0.24, rm);
        }
    }
    let now_fanned = t.is_fanned_out();
    if now_fanned != was_fanned {
        t.push_event(ToasterEvent.ExpandedChanged { expanded: now_fanned });
    }
}

// --- Pre-Render Interaction & Timer Phases ---

fn process_interactions(t: Toaster&, ui: kui_ui::Ui&, base: u64, zh: bool, rm: bool) {
    let stack_id = stack_region_eid(base);

    // 1. Native keyboard shortcuts (`F8` fan-out toggle, `Escape` collapse or dismiss newest)
    if ui.key_pressed_named("F8") || ui.key_pressed_named("f8") {
        t.set_expanded(!t.keyboard_expanded);
    }
    if ui.key_pressed_named("Escape") || ui.key_pressed_named("escape") {
        if t.keyboard_expanded {
            t.set_expanded(false);
        } else {
            let _ = t.dismiss_newest(rm);
        }
    }

    // 2. Trigger button clicks (also activated via Return/Space when focused)
    if t.show_triggers {
        if ui.was_clicked(trigger_btn_eid(base, "default")) {
            let _ = t.trigger_preset("default", zh);
        } else if ui.was_clicked(trigger_btn_eid(base, "success")) {
            let _ = t.trigger_preset("success", zh);
        } else if ui.was_clicked(trigger_btn_eid(base, "action")) {
            let _ = t.trigger_preset("action", zh);
        } else if ui.was_clicked(trigger_btn_eid(base, "error")) {
            let _ = t.trigger_preset("error", zh);
        } else if ui.was_clicked(trigger_btn_eid(base, "promise")) {
            let _ = t.trigger_preset("promise", zh);
        }
    }

    // 3. Per-card Action and Close button clicks (keyed by stable toast ID)
    var act_hit = false;
    var act_toast_id: u64 = 0;
    var act_label_buf: u8[..48] = [];
    var close_hit = false;
    var close_toast_id: u64 = 0;

    let vis_before = min(t.toasts.len, t.visible_toasts);
    var ci: i64 = 0;
    while ci < vis_before {
        let tid = t.toasts[ci].spec.id;
        let ceid = toast_card_eid(base, tid);
        let aeid = toast_action_eid(ceid);
        let xeid = toast_close_eid(ceid);
        if t.toasts[ci].spec.has_action_label && ui.was_clicked(aeid) {
            act_hit = true;
            act_toast_id = tid;
            act_label_buf = t.toasts[ci].spec.action_label;
            break;
        }
        if ui.was_clicked(xeid) {
            close_hit = true;
            close_toast_id = tid;
            break;
        }
        ci += 1;
    }
    if act_hit {
        t.handle_toast_action(act_toast_id, act_label_buf, zh, rm);
    } else if close_hit {
        let _ = t.dismiss(close_toast_id, rm);
    }

    // 4. Horizontal drag-to-swipe pointer events (`ActiveDrag`, `SWIPE_THRESHOLD = 72.0`)
    var has_up_in_batch = false;
    var bi: i64 = 0;
    while bi < ui.events.len {
        let bev = ui.events[bi];
        if bev.kind == kui_ui::UiEventKind.MouseUp && bev.button == 1 {
            has_up_in_batch = true;
            break;
        }
        bi += 1;
    }
    var left_held = ui.mouse_down_left || (t.active_drag.active && has_up_in_batch);

    var ev_i: i64 = 0;
    while ev_i < ui.events.len {
        let ev = ui.events[ev_i];
        if ev.cancelled {
            if t.active_drag.active {
                t.active_drag.current_dx = 0.0;
                t.finish_drag(rm);
            }
            ev_i += 1;
            continue;
        }
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
            left_held = true;
            let pt = kui_ui::point(ev.x, ev.y);
            // Skip starting drag if press landed on an action or close button (`stop_propagation`)
            var hit_btn = false;
            let vis_n = min(t.toasts.len, t.visible_toasts);
            var ki: i64 = 0;
            while ki < vis_n {
                let tid = t.toasts[ki].spec.id;
                let ceid = toast_card_eid(base, tid);
                let aeid = toast_action_eid(ceid);
                let xeid = toast_close_eid(ceid);
                if ui.pressed_eid == aeid || ui.pressed_eid == xeid
                    || ui.clicked_eid == aeid || ui.clicked_eid == xeid
                {
                    hit_btn = true;
                    break;
                }
                if t.toasts[ki].spec.has_action_label {
                    let ab = ui.bounds_of(aeid);
                    if ab.size.width > 0.5 && ab.contains(pt) { hit_btn = true; break; }
                }
                let xb = ui.bounds_of(xeid);
                if xb.size.width > 0.5 && xb.contains(pt) { hit_btn = true; break; }
                ki += 1;
            }
            if !hit_btn {
                // Scan front-to-back (slot 0 paints on top)
                var si: i64 = 0;
                while si < vis_n {
                    let tid = t.toasts[si].spec.id;
                    let ceid = toast_card_eid(base, tid);
                    let cb = ui.bounds_of(ceid);
                    if ui.dragging_eid == ceid || ui.pressed_eid == ceid
                        || (cb.size.width > 0.5 && cb.contains(pt))
                    {
                        let was_fanned = t.is_fanned_out();
                        t.active_drag = ActiveDrag {
                            active: true,
                            toast_id: tid,
                            start_x: ev.x,
                            current_dx: 0.0,
                        };
                        let now_fanned = t.is_fanned_out();
                        if now_fanned != was_fanned {
                            t.push_event(ToasterEvent.ExpandedChanged { expanded: now_fanned });
                        }
                        break;
                    }
                    si += 1;
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.MouseMove {
            if t.active_drag.active {
                if left_held {
                    t.active_drag.current_dx = ev.x - t.active_drag.start_x;
                } else {
                    t.finish_drag(rm);
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.MouseUp && ev.button == 1 {
            left_held = false;
            if t.active_drag.active {
                t.active_drag.current_dx = ev.x - t.active_drag.start_x;
                t.finish_drag(rm);
            }
        }
        ev_i += 1;
    }

    // 5. Stack hover & individual card hover (checks innermost target AND container/card bounds)
    let vis_after = min(t.toasts.len, t.visible_toasts);
    var now_hovered_card = false;
    var now_hovered_card_id: u64 = 0;
    var hi: i64 = 0;
    while hi < vis_after {
        let tid = t.toasts[hi].spec.id;
        let ceid = toast_card_eid(base, tid);
        let aeid = toast_action_eid(ceid);
        let xeid = toast_close_eid(ceid);
        let cb = ui.bounds_of(ceid);
        if ui.is_hovered(ceid) || ui.is_hovered(aeid) || ui.is_hovered(xeid)
            || (cb.size.width > 0.5 && cb.contains(ui.mouse_pos))
        {
            now_hovered_card = true;
            now_hovered_card_id = tid;
            break;
        }
        hi += 1;
    }
    let sb = ui.bounds_of(stack_id);
    let now_hovered_stack = now_hovered_card
        || ui.is_hovered(stack_id)
        || (sb.size.width > 0.5 && sb.contains(ui.mouse_pos));

    let prev_fanned = t.is_fanned_out();
    t.hovered_stack = now_hovered_stack;
    if now_hovered_stack {
        t.has_hovered_card = now_hovered_card;
        t.hovered_card_id = now_hovered_card_id;
    } else {
        t.has_hovered_card = false;
        t.hovered_card_id = 0;
    }
    let next_fanned = t.is_fanned_out();
    if next_fanned != prev_fanned {
        t.push_event(ToasterEvent.ExpandedChanged { expanded: next_fanned });
    }
}

fn tick_toasts(t: Toaster&, ui: kui_ui::Ui&, zh: bool, rm: bool) {
    if !t.custom_seeded && t.seeded_lang_zh != zh {
        let now_s = kui_ui::now_secs();
        t.toasts = seed_initial_toasts(zh, t.is_fanned_out(), now_s);
        t.seeded_lang_zh = zh;
    }

    let now_s = kui_ui::now_secs();
    if t.started_at <= 0.0 || now_s < t.started_at {
        t.started_at = now_s;
    }

    let paused = t.hovered_stack || t.keyboard_expanded || t.active_drag.active;
    let vis_limit = t.visible_toasts;

    var resolved_ids: u64[..8] = [];
    var expired_ids: u64[..8] = [];
    var has_active_timer = false;

    var idx: i64 = 0;
    while idx < t.toasts.len {
        let raw_dt = now_s - t.toasts[idx].last_tick_secs;
        let dt_secs: f64 = if raw_dt <= 0.0 {
            0.0
        } else if kui_ui::test_clock_enabled {
            raw_dt
        } else {
            min(0.1, raw_dt)
        };
        let dt_ms: f32 = (dt_secs * 1000.0) as f32;
        t.toasts[idx].last_tick_secs = now_s;

        if is_promise_pending(t.toasts[idx].spec.kind) {
            t.toasts[idx].promise_elapsed_ms += dt_ms;
            if t.toasts[idx].promise_elapsed_ms >= t.toasts[idx].spec.promise_resolve_ms {
                t.toasts[idx].spec.kind = ToastKind.Promise { resolved: true };
                if t.toasts[idx].spec.has_resolved_title {
                    t.toasts[idx].spec.title = t.toasts[idx].spec.resolved_title;
                }
                if t.toasts[idx].spec.has_resolved_description {
                    t.toasts[idx].spec.has_description = true;
                    t.toasts[idx].spec.description = t.toasts[idx].spec.resolved_description;
                }
                t.toasts[idx].active_elapsed_ms = 0.0;
                resolved_ids.push(t.toasts[idx].spec.id);
                // If newly resolved toast also has an auto-dismiss duration and is unpaused, keep ticking
                if idx < vis_limit && t.toasts[idx].spec.has_duration_ms && t.toasts[idx].spec.duration_ms > 0 && !paused {
                    has_active_timer = true;
                }
            } else {
                has_active_timer = true;
            }
        } else if idx < vis_limit && t.toasts[idx].spec.has_duration_ms && t.toasts[idx].spec.duration_ms > 0 && !paused {
            t.toasts[idx].active_elapsed_ms += dt_ms;
            if t.toasts[idx].active_elapsed_ms >= t.toasts[idx].spec.duration_ms {
                expired_ids.push(t.toasts[idx].spec.id);
            } else {
                has_active_timer = true;
            }
        }
        idx += 1;
    }

    var ri: i64 = 0;
    while ri < resolved_ids.len {
        t.push_event(ToasterEvent.PromiseResolved { id: resolved_ids[ri] });
        ri += 1;
    }

    var xi: i64 = 0;
    while xi < expired_ids.len {
        let _ = dismiss(t, expired_ids[xi], rm);
        xi += 1;
    }

    // Functional timers (pending promise deadlines & active countdowns) keep ticking even under
    // reduced motion so promises never freeze, while decorative motion stays completely off.
    if has_active_timer {
        ui.request_animation_frame();
    }
}

// --- Shared Visual Tokens & Tactile Button Helper ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    height_px: f32,
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    fill_row: bool,
    tab_idx: i32,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, hov);
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .h_full()
        .flex_row()
        .items_center()
        .child(content);
    if fill_row {
        inner = inner.w_full().min_w_0();
    }

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(tab_idx)
        .h(height_px)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if fill_row {
        btn = btn.flex_1().min_w_0();
    } else {
        btn = btn.flex_none();
    }
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

// --- Vector 18x18 Status Icon (Promise Spinner -> Check Morph, Keyed by Stable Toast ID) ---

fn build_status_icon_canvas(
    ui: kui_ui::Ui&,
    icon_eid: u64,
    kind: ToastKind,
    spin_secs: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let is_loading = is_promise_pending(kind);
    let is_success = is_success_kind(kind);
    let is_error = is_error_kind(kind);
    let is_warning = is_warning_kind(kind);

    let ring_sweep = kui_ui::clampf(
        kui::pro_spring_f32(
            ui,
            toast_ring_eid(icon_eid),
            if is_loading { 0.28 } else { 1.0 },
            0.38,
        ),
        0.08,
        1.0,
    );
    let mark_draw = kui_ui::clamp01(
        kui::pro_spring_f32(
            ui,
            toast_mark_eid(icon_eid),
            if is_loading { 0.0 } else { 1.0 },
            0.32,
        ),
    );

    let stroke_col = if is_loading {
        p.muted
    } else if is_success {
        if p.dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) }
    } else if is_error {
        if p.dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) }
    } else if is_warning {
        if p.dark { kui_ui::rgb(0xe6c24d) } else { kui_ui::rgb(0xe8b000) }
    } else if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgba(0x0060e2c4)
    };

    if is_loading && !rm {
        ui.request_animation_frame();
    }

    let side: f32 = 18.0;
    let cx = side * 0.5;
    let cy = side * 0.5;
    let rad = side * 0.40;
    let half_pi: f32 = (PI as f32) * 0.5;
    let spin_cycle = spin_secs / 0.76;
    let frac_spin: f32 = spin_cycle - floor(spin_cycle);
    let base_rot: f32 = if is_loading && !rm { frac_spin * TAU - half_pi } else { -half_pi };
    let ring_alpha: f32 = if is_loading { 0.92 } else { 0.24 + 0.68 * (1.0 - mark_draw) };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let steps: i64 = 28;
    var si: i64 = 0;
    while si <= steps {
        let u: f32 = (si as f32) / steps;
        let ang: f32 = base_rot + u * ring_sweep * TAU;
        let pt = kui_ui::point(cx + rad * cos(ang), cy + rad * sin(ang));
        if si == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        si += 1;
    }
    pb.stroke_into(dl, 1.65, stroke_col.opacity(ring_alpha), true);

    if mark_draw > 0.02 {
        if is_success {
            let p0x = side * 0.31; let p0y = side * 0.52;
            let p1x = side * 0.45; let p1y = side * 0.65;
            let p2x = side * 0.70; let p2y = side * 0.37;
            pb.reset();
            pb.move_to(kui_ui::point(p0x, p0y));
            let knee: f32 = 0.38;
            if mark_draw <= knee {
                let u = mark_draw / knee;
                pb.line_to(kui_ui::point(p0x + (p1x - p0x) * u, p0y + (p1y - p0y) * u));
            } else {
                pb.line_to(kui_ui::point(p1x, p1y));
                let u = (mark_draw - knee) / (1.0 - knee);
                pb.line_to(kui_ui::point(p1x + (p2x - p1x) * u, p1y + (p2y - p1y) * u));
            }
            pb.stroke_into(dl, 1.65, stroke_col.opacity(mark_draw), true);
        } else if is_error {
            let a0x = side * 0.35; let a0y = side * 0.35;
            let a1x = side * 0.65; let a1y = side * 0.65;
            let u1 = kui_ui::clamp01(mark_draw * 1.6);
            pb.reset();
            pb.move_to(kui_ui::point(a0x, a0y));
            pb.line_to(kui_ui::point(a0x + (a1x - a0x) * u1, a0y + (a1y - a0y) * u1));
            pb.stroke_into(dl, 1.65, stroke_col, true);
            if mark_draw > 0.35 {
                let u2 = kui_ui::clamp01((mark_draw - 0.35) / 0.65);
                pb.reset();
                pb.move_to(kui_ui::point(a1x, a0y));
                pb.line_to(kui_ui::point(a1x + (a0x - a1x) * u2, a0y + (a1y - a0y) * u2));
                pb.stroke_into(dl, 1.65, stroke_col, true);
            }
        } else if is_warning {
            pb.reset();
            pb.move_to(kui_ui::point(cx, side * 0.31));
            pb.line_to(kui_ui::point(cx, side * 0.55));
            pb.stroke_into(dl, 1.65, stroke_col.opacity(mark_draw), true);
            pb.reset();
            pb.add_rounded_rect(cx - 1.0, side * 0.64, 2.0, 2.0, 1.0, 1.0);
            pb.fill_into(dl, stroke_col.opacity(mark_draw));
        } else {
            // Info 'i' mark for Default / Action / Info (2x2 rounded quad dot matching Rust)
            pb.reset();
            pb.move_to(kui_ui::point(cx, side * 0.45));
            pb.line_to(kui_ui::point(cx, side * 0.68));
            pb.stroke_into(dl, 1.65, stroke_col.opacity(mark_draw), true);
            pb.reset();
            pb.add_rounded_rect(cx - 1.0, side * 0.29, 2.0, 2.0, 1.0, 1.0);
            pb.fill_into(dl, stroke_col.opacity(mark_draw));
        }
    }

    kui_ui::canvas_el(ui, side, side, dl.vertices).id_u64(icon_eid)
}

// --- Extracted Loop-Safe UI Builders (`libtcc -O2` safe) ---

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    pad_y: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(empty_card_eid(base))
        .w_full()
        .max_w(CARD_WIDTH)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .py_pad(pad_y)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .flex_none()
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Bell, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No notifications", "暂无通知提醒"))
                .text_size(14.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Action confirmations and background sync updates will stack quietly here.",
                    "操作回执与后台异步进度将在此安静堆叠展示。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
        )
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    started_at: f64,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let elapsed = max(0.0, (kui_ui::now_secs() - started_at) as f32);
    let raw_cycle = elapsed / 1.4;
    let phase: f32 = if rm { 0.3 } else { raw_cycle - floor(raw_cycle) };
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .items_center()
        .gap(16.0)
        .child(
            kui::pro_skeleton_bar_shimmer(ui, CARD_WIDTH, 156.0, 10.0, phase)
                .id_u64(loading_card_eid(base))
                .w_full()
                .max_w(CARD_WIDTH)
        )
        .child(
            kui::pro_skeleton_bar_shimmer(ui, CARD_WIDTH, 76.0, 10.0, phase + 0.2)
                .w_full()
                .max_w(CARD_WIDTH)
        )
}

fn build_trigger_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon_el: kui_ui::El,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let content = kui_ui::div(ui)
        .w_full()
        .h_full()
        .px_pad(10.0)
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(icon_el)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, label)
                        .text_size(12.5)
                        .line_height(18.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate()
                )
        );
    build_tactile_btn(
        ui,
        eid,
        label,
        32.0,
        6.0,
        card_bg,
        p.hover,
        p.line_strong,
        p.line_strong,
        true,
        0,
        content,
        p,
        rm,
    )
}

fn build_trigger_section(
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let btn_default = build_trigger_btn(
        ui,
        trigger_btn_eid(base, "default"),
        kui::tr(ui, "Default", "默认通知"),
        kui::pro_icon(ui, kui::ProIcon.Link, 15.0, p.muted),
        card_bg,
        p,
        rm,
    );
    let btn_success = build_trigger_btn(
        ui,
        trigger_btn_eid(base, "success"),
        kui::tr(ui, "Success", "成功保存"),
        kui::pro_svg(ui, ICON_FLOPPY, 15.0, 24.0, p.muted),
        card_bg,
        p,
        rm,
    );
    let btn_action = build_trigger_btn(
        ui,
        trigger_btn_eid(base, "action"),
        kui::tr(ui, "Action / Undo", "带撤销动作"),
        kui::pro_icon(ui, kui::ProIcon.Trash, 15.0, p.muted),
        card_bg,
        p,
        rm,
    );
    let btn_error = build_trigger_btn(
        ui,
        trigger_btn_eid(base, "error"),
        kui::tr(ui, "Error", "异常告警"),
        kui::pro_svg(ui, ICON_SYNC_ARROWS, 15.0, 24.0, p.muted),
        card_bg,
        p,
        rm,
    );
    let btn_promise = build_trigger_btn(
        ui,
        trigger_btn_eid(base, "promise"),
        kui::tr(ui, "Promise (Saving → Saved)", "异步状态流转 (保存中 → 已保存)"),
        kui::pro_icon(ui, kui::ProIcon.Upload, 15.0, p.blue),
        card_bg,
        p,
        rm,
    );

    let trigger_card = kui_ui::div(ui)
        .w_full()
        .p(13.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(35.0)
                        .flex_none()
                        .rounded(7.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, ICON_DOC, 17.0, 24.0, p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Q3 Board Report", "Q3 财务董事会报告"))
                                .text_size(13.0)
                                .line_height(19.0)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate()
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Finance · edited 2 min ago", "财务部 · 2 分钟前编辑"))
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                                .truncate()
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(7.0)
                .child(kui_ui::div(ui).w_full().flex_row().gap(7.0).child(btn_default).child(btn_success))
                .child(kui_ui::div(ui).w_full().flex_row().gap(7.0).child(btn_action).child(btn_error))
                .child(kui_ui::div(ui).w_full().flex_row().child(btn_promise))
        );

    // Non-interactive normal-font `F8` key hint matching `toaster.rs:1045-1073`
    let hint_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Press", "按")).text_size(12.0).text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(5.0)
                .rounded(4.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, "F8").text_size(11.0).text_color(p.ink))
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "or hover stack to fan out · drag to dismiss",
                    "或悬停展开通知栈 · 拖拽滑动关闭",
                ),
            )
                .text_size(12.0)
                .text_color(p.muted)
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(CARD_WIDTH)
        .flex_col()
        .gap(8.0)
        .child(trigger_card)
        .child(hint_row)
}

fn append_exiting_cards(
    ui: kui_ui::Ui&,
    stack_in: kui_ui::El,
    base: u64,
    exits: const ExitRenderSpec[:],
    eff_w: f32,
    spin_secs: f32,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stack_box = stack_in;
    var idx: i64 = 0;
    while idx < exits.len {
        let ex = exits[idx];
        let ex_eid = toast_exit_eid(base, ex.id);
        let inset_x: f32 = max(0.0, (1.0 - ex.scale) * eff_w * 0.5);
        let card_w: f32 = max(160.0, eff_w - 2.0 * inset_x);
        let card_h: f32 = CARD_HEIGHT * (0.90 + 0.10 * ex.scale);
        let status_icon = build_status_icon_canvas(
            ui,
            toast_icon_eid(ex_eid),
            ex.kind,
            spin_secs,
            p,
            rm,
        );

        var copy_col = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, ex.title)
                    .text_size(13.0)
                    .line_height(19.0)
                    .font_medium()
                    .text_color(p.strong)
                    .truncate()
            );
        if ex.has_description {
            copy_col = copy_col.child(
                kui_ui::text_el(ui, ex.description)
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(p.text)
                    .truncate()
            );
        }

        let ex_card = kui_ui::div(ui)
            .id_u64(ex_eid)
            .absolute()
            .top(ex.top)
            .left(inset_x + ex.dx)
            .w(card_w)
            .h(card_h)
            .opacity(ex.opacity)
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow_md()
            .overflow_hidden()
            .child(
                kui_ui::div(ui)
                    .size_full()
                    .px_pad(12.0)
                    .py_pad(11.0)
                    .flex_row()
                    .items_center()
                    .gap(9.0)
                    .child(status_icon)
                    .child(copy_col)
            );

        stack_box = stack_box.child(ex_card);
        idx += 1;
    }
    stack_box
}

fn append_live_cards(
    ui: kui_ui::Ui&,
    stack_in: kui_ui::El,
    base: u64,
    specs_rev: const CardRenderSpec[:],
    eff_w: f32,
    fanned: bool,
    paused: bool,
    spin_secs: f32,
    card_border: kgpui::Hsla,
    hairline_col: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stack_box = stack_in;
    var idx: i64 = 0;
    while idx < specs_rev.len {
        let card = specs_rev[idx];
        let card_eid = toast_card_eid(base, card.id);
        let anim_top = card.anim_top;
        let anim_scale = card.anim_scale;
        let anim_content = card.anim_content;

        let slot_bg = if p.dark {
            if fanned || card.slot == 0 { kui_ui::rgb(0x222226) }
            else if card.slot == 1 { kui_ui::rgb(0x1c1c20) }
            else { kui_ui::rgb(0x17171b) }
        } else {
            if fanned || card.slot == 0 { kui_ui::rgb(0xffffff) }
            else if card.slot == 1 { kui_ui::rgb(0xfafafb) }
            else { kui_ui::rgb(0xf3f3f5) }
        };

        let inset_x: f32 = max(0.0, (1.0 - anim_scale) * eff_w * 0.5);
        let card_w: f32 = max(160.0, eff_w - 2.0 * inset_x);
        let card_h: f32 = CARD_HEIGHT * (0.90 + 0.10 * anim_scale);
        let swipe_fade: f32 = kui_ui::clampf(1.0 - abs(card.drag_dx) / 190.0, 0.18, 1.0);

        let status_icon = build_status_icon_canvas(
            ui,
            toast_icon_eid(card_eid),
            card.kind,
            spin_secs,
            p,
            rm,
        );

        var text_col = kui_ui::div(ui)
            .w_full()
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, card.title)
                    .text_size(13.0)
                    .line_height(19.0)
                    .font_medium()
                    .text_color(p.strong)
                    .truncate()
            );
        if card.has_description {
            text_col = text_col.child(
                kui_ui::text_el(ui, card.description)
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(p.text)
                    .truncate()
            );
        }

        let copy_hash = copy_transition_key(card.title, card.has_description, card.description);
        let text_block = kui::pro_view_transition(
            ui,
            toast_copy_eid(card_eid),
            copy_hash,
            text_col,
        );

        let interactive_tab: i32 = if anim_content > 0.5 { 0 } else { -1 };

        var inner = kui_ui::div(ui)
            .size_full()
            .px_pad(12.0)
            .py_pad(11.0)
            .opacity(anim_content)
            .flex_row()
            .items_center()
            .gap(9.0)
            .child(status_icon)
            .child(kui_ui::div(ui).flex_1().min_w_0().child(text_block));

        if card.has_action_label {
            let act_eid = toast_action_eid(card_eid);
            let act_rest = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { p.card };
            let act_content = kui_ui::div(ui)
                .h_full()
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, card.action_label)
                        .text_size(12.5)
                        .line_height(18.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                );
            let act_btn = build_tactile_btn(
                ui,
                act_eid,
                card.action_label,
                27.0,
                6.0,
                act_rest,
                p.chip_hover,
                p.line_strong,
                p.line_strong,
                false,
                interactive_tab,
                act_content,
                p,
                rm,
            );
            inner = inner.child(act_btn);
        }

        let close_eid = toast_close_eid(card_eid);
        let close_visible = (card.is_hovered || ui.is_focus_visible(close_eid)) && anim_content > 0.6;
        let close_btn = kui_ui::div(ui)
            .id_u64(close_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Dismiss notification", "关闭通知"))
            .tab_index(interactive_tab)
            .size(20.0)
            .flex_none()
            .rounded_full()
            .opacity(if close_visible { 1.0 } else { 0.0 })
            .bg(if p.dark { kui_ui::rgb(0x2a2a2d) } else { p.subtle })
            .hover_bg(p.chip_hover)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted));
        inner = inner.child(close_btn);

        let cur_cursor = if card.is_dragging {
            kgpui::CursorStyle.ClosedHand
        } else {
            kgpui::CursorStyle.OpenHand
        };

        var card_el = kui_ui::div(ui)
            .id_u64(card_eid)
            .role(kgpui::Role.Status)
            .aria_label(card.title)
            .tab_index(interactive_tab)
            .absolute()
            .top(anim_top)
            .left(inset_x + card.drag_dx)
            .w(card_w)
            .h(card_h)
            .opacity(swipe_fade)
            .rounded(10.0)
            .bg(slot_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(p.dark))
            .overflow_hidden()
            .cursor(cur_cursor)
            .focus_ring(p.focus)
            .child(inner);

        if card.has_timer_frac {
            let bar_col = if paused { p.blue.opacity(0.45) } else { hairline_col };
            let track_w: f32 = max(0.0, card_w - 24.0);
            let fill_w: f32 = track_w * kui_ui::clamp01(card.timer_frac);
            card_el = card_el.child(
                kui_ui::div(ui)
                    .id_u64(toast_hairline_eid(card_eid))
                    .absolute()
                    .left(12.0)
                    .right(12.0)
                    .bottom(0.0)
                    .w(track_w)
                    .h(1.5)
                    .opacity(anim_content)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(toast_hairline_fill_eid(card_eid))
                            .h_full()
                            .w(fill_w)
                            .bg(bar_col)
                    )
            );
        }

        stack_box = stack_box.child(card_el);
        idx += 1;
    }
    stack_box
}

// --- Main Render ---

fn render(t: Toaster&, ui: kui_ui::Ui&) -> kui_ui::El {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if !t.initialized {
        init_toaster(t, "app-toaster", zh);
    }

    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = root_eid(t.id_str);

    // Phase 1: Loading & explicit empty short-circuits (matching toaster.rs:828-867)
    if t.loading {
        return build_loading_view(ui, base, t.started_at, rm);
    }

    let card_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) };
    if t.empty {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_col()
            .items_center()
            .child(build_empty_card(ui, base, card_bg, 48.0, p));
    }

    // Phase 2: Pre-render interactions (keyboard F8/Escape, triggers, Undo/close, drag-to-swipe, hover)
    process_interactions(t, ui, base, zh, rm);

    // Phase 3: Advance per-toast independent promise timers & auto-dismiss countdowns
    tick_toasts(t, ui, zh, rm);

    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let hairline_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) };

    let fanned = t.is_fanned_out();
    let paused = t.hovered_stack || t.keyboard_expanded || t.active_drag.active;
    let visible_n = min(t.toasts.len, t.visible_toasts);

    // Phase 4: Stack height spring (`max(228.0, stack_h)` prevents layout jump on fan-out)
    let stack_target_h = target_stack_height(visible_n, fanned);
    if abs(t.last_stack_h - stack_target_h) > 0.25 {
        t.last_stack_h = stack_target_h;
        t.stack_h_slide.duration(stack_target_h, 0.28, rm);
    }
    let stack_h_raw, stack_h_moving = t.stack_h_slide.value(rm);
    if stack_h_moving && !rm {
        ui.request_animation_frame();
    }
    let stack_h = max(72.0, stack_h_raw);
    let container_h = max(228.0, stack_h);

    // Phase 5: Retain active exiting toasts (< 0.25s) and collect exit render specs
    let now_s = kui_ui::now_secs();
    if rm {
        t.exiting_toasts.resize(0);
    } else {
        var keep_n: i64 = 0;
        var xi: i64 = 0;
        while xi < t.exiting_toasts.len {
            if (now_s - t.exiting_toasts[xi].started_at) < 0.25 {
                if keep_n != xi { t.exiting_toasts[keep_n] = t.exiting_toasts[xi]; }
                keep_n += 1;
            }
            xi += 1;
        }
        t.exiting_toasts.resize(keep_n);
        if t.exiting_toasts.len > 0 {
            ui.request_animation_frame();
        }
    }

    var exit_specs: ExitRenderSpec[..8] = [];
    var ex_i: i64 = 0;
    while ex_i < t.exiting_toasts.len {
        let u_raw, u_moving = t.exiting_toasts[ex_i].exit_slide.value(rm);
        if u_moving && !rm { ui.request_animation_frame(); }
        let u = kui_ui::clamp01(u_raw);
        let et = t.exiting_toasts[ex_i];
        exit_specs.push(ExitRenderSpec {
            id: et.spec.id,
            kind: et.spec.kind,
            title: et.spec.title,
            has_description: et.spec.has_description,
            description: et.spec.description,
            top: et.base_top - 4.0 * u,
            scale: kui_ui::clampf(et.base_scale * (1.0 - 0.04 * u), 0.82, 1.0),
            dx: et.start_dx + et.travel_dx * u,
            opacity: kui_ui::clamp01(1.0 - u),
        });
        ex_i += 1;
    }

    // Phase 6: Step per-card `top`/`scale`/`alpha`/`swipe_release` springs (back-to-front)
    var specs_rev: CardRenderSpec[..8] = [];
    var slot: i64 = visible_n - 1;
    while slot >= 0 {
        let target_top: f32 = if fanned {
            slot * (CARD_HEIGHT + FAN_GAP)
        } else {
            slot * 13.0
        };
        let target_scale: f32 = if fanned {
            1.0
        } else {
            max(0.84, 1.0 - slot * 0.06)
        };
        let target_alpha: f32 = if fanned || slot == 0 { 1.0 } else { 0.0 };

        if abs(t.toasts[slot].last_target_top - target_top) > 0.1
            || abs(t.toasts[slot].last_target_scale - target_scale) > 0.002
            || abs(t.toasts[slot].last_target_alpha - target_alpha) > 0.01
        {
            t.toasts[slot].last_target_top = target_top;
            t.toasts[slot].last_target_scale = target_scale;
            t.toasts[slot].last_target_alpha = target_alpha;
            t.toasts[slot].top_slide.duration(target_top, 0.28, rm);
            t.toasts[slot].scale_slide.duration(target_scale, 0.28, rm);
            t.toasts[slot].alpha_slide.duration(target_alpha, 0.22, rm);
        }

        let anim_top, m_top = t.toasts[slot].top_slide.value(rm);
        let anim_scale_raw, m_scale = t.toasts[slot].scale_slide.value(rm);
        let anim_alpha_raw, m_alpha = t.toasts[slot].alpha_slide.value(rm);
        let release_dx, m_swipe = t.toasts[slot].swipe_release.value(rm);
        if (m_top || m_scale || m_alpha || m_swipe) && !rm {
            ui.request_animation_frame();
        }

        let anim_scale = kui_ui::clampf(anim_scale_raw, 0.80, 1.04);
        let anim_content = kui_ui::clamp01(anim_alpha_raw);
        let tid = t.toasts[slot].spec.id;
        let is_dragging = t.active_drag.active && t.active_drag.toast_id == tid;
        let drag_dx: f32 = if is_dragging { t.active_drag.current_dx } else { release_dx };
        let is_hovered = t.has_hovered_card && t.hovered_card_id == tid;

        let show_timer = t.show_hairline
            && !is_promise_pending(t.toasts[slot].spec.kind)
            && t.toasts[slot].spec.has_duration_ms
            && t.toasts[slot].spec.duration_ms > 0;
        let t_frac: f32 = if show_timer {
            kui_ui::clamp01(1.0 - t.toasts[slot].active_elapsed_ms / t.toasts[slot].spec.duration_ms)
        } else {
            0.0
        };

        specs_rev.push(CardRenderSpec {
            id: tid,
            slot: slot,
            kind: t.toasts[slot].spec.kind,
            title: t.toasts[slot].spec.title,
            has_description: t.toasts[slot].spec.has_description,
            description: t.toasts[slot].spec.description,
            has_action_label: t.toasts[slot].spec.has_action_label,
            action_label: t.toasts[slot].spec.action_label,
            has_timer_frac: show_timer,
            timer_frac: t_frac,
            drag_dx: drag_dx,
            is_dragging: is_dragging,
            is_hovered: is_hovered,
            anim_top: anim_top,
            anim_scale: anim_scale,
            anim_content: anim_content,
        });
        slot -= 1;
    }

    // Phase 7: Build DOM tree
    let spin_secs: f32 = max(0.0, (now_s - t.started_at) as f32);
    let stack_id = stack_region_eid(base);
    let stack_b = ui.bounds_of(stack_id);
    let eff_w: f32 = if stack_b.size.width > 160.0 {
        min(CARD_WIDTH, stack_b.size.width)
    } else if ui.viewport_w > 0.0 && ui.viewport_w < CARD_WIDTH + 32.0 {
        max(220.0, min(CARD_WIDTH, ui.viewport_w - 32.0))
    } else {
        CARD_WIDTH
    };

    var stack_box = kui_ui::div(ui)
        .id_u64(stack_id)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Notifications (F8)", "通知提醒 (F8)"))
        .expanded(fanned)
        .w_full()
        .max_w(CARD_WIDTH)
        .h(container_h)
        .relative();

    if visible_n == 0 && exit_specs.len == 0 {
        stack_box = stack_box.child(build_empty_card(ui, base, card_bg, 28.0, p));
    } else {
        stack_box = append_exiting_cards(
            ui, stack_box, base, exit_specs, eff_w, spin_secs, card_bg, card_border, p, rm,
        );
        stack_box = append_live_cards(
            ui, stack_box, base, specs_rev, eff_w, fanned, paused, spin_secs, card_border, hairline_col, p, rm,
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .items_center()
        .gap(14.0);

    if t.show_triggers {
        root = root.child(build_trigger_section(ui, base, card_bg, card_border, p, rm));
    }
    root.child(stack_box)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: Toaster[16] = [Toaster {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("toaster"); }
    var buf: u8[..48] = [];
    buf.append("toaster-");
    format(buf, slot);
    buf
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let t .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
        init_toaster(t, sid, zh);
    }
    t.render(ui)
}
