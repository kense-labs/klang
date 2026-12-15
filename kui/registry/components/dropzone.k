// Dropzone — Tactile file upload dropzone with 4-sided dashed border, folded-corner
// fanning PDF/PNG/Upload sheets, PDF/CSV/PNG/JSON badges, live progress ETA, accept/max-size
// validation, error shake + retry, and reduced-motion compliance.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/dropzone.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_dropzone;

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

const MAX_ITEMS: i64 = 64;
const MAX_ACCEPT: i64 = 16;
const MAX_EXITING: i64 = 64;
const MAX_SHAKES: i64 = 32;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:dropzone:slot0",  "demo:dropzone:slot1",
    "demo:dropzone:slot2",  "demo:dropzone:slot3",
    "demo:dropzone:slot4",  "demo:dropzone:slot5",
    "demo:dropzone:slot6",  "demo:dropzone:slot7",
    "demo:dropzone:slot8",  "demo:dropzone:slot9",
    "demo:dropzone:slot10", "demo:dropzone:slot11",
    "demo:dropzone:slot12", "demo:dropzone:slot13",
    "demo:dropzone:slot14", "demo:dropzone:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "dz-card") }
fn drop_area_eid(base: u64) -> u64 { eid_key(base, "drop-area") }
fn qadd_eid(base: u64, ext: const u8[:]) -> u64 { eid_key(base, str("qadd-", ext)) }
fn sim_drag_eid(base: u64) -> u64 { eid_key(base, "sim-drag") }
fn sim_drag_lbl_eid(base: u64) -> u64 { eid_key(base, "sim-drag-lbl") }
fn empty_state_eid(base: u64) -> u64 { eid_key(base, "empty-state") }
fn empty_drop_eid(base: u64) -> u64 { eid_key(base, "empty-drop") }
fn upload_list_eid(base: u64) -> u64 { eid_key(base, "upload-list") }
fn row_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("dz-row-", item_id)) }
fn fold_phase_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("dz-fold-phase-", item_id)) }
fn fold_box_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("dz-fold-", item_id)) }
fn done_chk_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("done-chk-", item_id)) }
fn prog_bar_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("prog-", item_id)) }
fn retry_btn_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("retry-", item_id)) }
fn remove_btn_eid(base: u64, item_id: const u8[:]) -> u64 { eid_key(base, str("rm-", item_id)) }
fn footer_eid(base: u64) -> u64 { eid_key(base, "dz-footer") }
fn foot_shim_eid(base: u64) -> u64 { eid_key(base, "foot-shim") }
fn foot_retry_all_eid(base: u64) -> u64 { eid_key(base, "foot-retry-all") }
fn foot_clear_eid(base: u64) -> u64 { eid_key(base, "foot-clear") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "dz-toast") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(src, 16);
    if n > 0 { out.append(src[0..n]); }
    out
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

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn ascii_lower_byte(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
}

fn ascii_upper_byte(ch: u8) -> u8 {
    if ch >= 'a' && ch <= 'z' { return ch - 32; }
    ch
}

fn ends_with_ascii_ci(hay: const u8[:], suffix: const u8[:]) -> bool {
    if suffix.len == 0 || suffix.len > hay.len { return false; }
    let off = hay.len - suffix.len;
    var idx: i64 = 0;
    while idx < suffix.len {
        if ascii_lower_byte(hay[off + idx]) != ascii_lower_byte(suffix[idx]) {
            return false;
        }
        idx += 1;
    }
    true
}

// --- Public File Badge & Byte Formatting API (1:1 Rust Parity) ---

// Recognized file badge categories for `Dropzone`.
enum FileKindBadge {
    Pdf,
    Csv,
    Png,
    Json,
    Other,
}

// Infer badge category from a file name extension (trims leading & trailing whitespace).
fn badge_from_filename(name: const u8[:]) -> FileKindBadge {
    var dot: i64 = -1;
    var idx: i64 = 0;
    while idx < name.len {
        if name[idx] == '.' { dot = idx; }
        idx += 1;
    }
    if dot < 0 || dot + 1 >= name.len { return FileKindBadge.Other; }
    let raw_ext = trim_ws(name[(dot + 1)..name.len]);
    if raw_ext.len == 0 || raw_ext.len > 12 { return FileKindBadge.Other; }
    var ext: u8[..16] = [];
    var j: i64 = 0;
    while j < raw_ext.len {
        ext.push(ascii_lower_byte(raw_ext[j]));
        j += 1;
    }
    if bytes_eq(ext, "pdf") { return FileKindBadge.Pdf; }
    if bytes_eq(ext, "csv") || bytes_eq(ext, "xlsx") || bytes_eq(ext, "xls") {
        return FileKindBadge.Csv;
    }
    if bytes_eq(ext, "png") || bytes_eq(ext, "jpg") || bytes_eq(ext, "jpeg") || bytes_eq(ext, "webp") || bytes_eq(ext, "svg") {
        return FileKindBadge.Png;
    }
    if bytes_eq(ext, "json") || bytes_eq(ext, "jsonl") || bytes_eq(ext, "yaml") || bytes_eq(ext, "yml") {
        return FileKindBadge.Json;
    }
    FileKindBadge.Other
}

// Short uppercase badge text.
fn badge_label(kind: FileKindBadge) -> const u8[:] {
    match kind {
        Pdf => "PDF",
        Csv => "CSV",
        Png => "PNG",
        Json => "JSON",
        Other => "FILE",
    }
}

fn badge_bg(kind: FileKindBadge, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Pdf => p.red_soft,
        Csv => p.green_soft,
        Png => p.purple.opacity(0.15),
        Json => p.amber_soft,
        Other => p.accent_soft,
    }
}

fn badge_fg(kind: FileKindBadge, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Pdf => p.red_ink,
        Csv => p.green_ink,
        Png => p.purple,
        Json => p.amber_ink,
        Other => p.blue,
    }
}

// Human-readable byte size formatting matching Rust `format_bytes(25 * 1024 * 1024) == "25 MB"`.
fn format_bytes(bytes: u64) -> u8[..32] {
    let mb: f64 = 1048576.0;
    let kb: f64 = 1024.0;
    let b: f64 = bytes;
    if b >= mb {
        let m = b / mb;
        let fr = m - floor(m);
        if abs(fr) < 0.05 {
            let whole = floor(m + 0.5) as i64;
            return buf32(str(whole, " MB"));
        }
        let tenths = floor(m * 10.0 + 0.5) as i64;
        let whole = tenths / 10;
        let frac = tenths % 10;
        return buf32(str(whole, ".", frac, " MB"));
    }
    if b >= kb {
        let k = floor(b / kb + 0.5) as i64;
        return buf32(str(k, " KB"));
    }
    buf32(str(bytes as i64, " B"))
}

// --- Upload Status, Item, Track & Typed Events ---

// Lifecycle state of one upload item in `Dropzone`.
enum UploadStatus {
    Uploading,
    Done,
    Error { message: u8[..96] },
}

fn status_uploading() -> UploadStatus { UploadStatus.Uploading }
fn status_done() -> UploadStatus { UploadStatus.Done }
fn status_error(msg: const u8[:]) -> UploadStatus { UploadStatus.Error { message: buf96(msg) } }

fn is_done(st: UploadStatus) -> bool {
    match st {
        Done => true,
        _ => false,
    }
}

fn is_error(st: UploadStatus) -> bool {
    match st {
        Error => true,
        _ => false,
    }
}

fn is_uploading(st: UploadStatus) -> bool {
    match st {
        Uploading => true,
        _ => false,
    }
}

fn error_message(st: UploadStatus) -> u8[..96] {
    match st {
        Error err => err.message,
        _ => buf96(""),
    }
}

// Single file entry managed by `Dropzone`.
struct UploadItem {
    id: u8[..32] = [],
    name: u8[..96] = [],
    size_bytes: u64 = 0,
    progress: f32 = 0.0,
    status: UploadStatus = UploadStatus.Done,
    kind: FileKindBadge = FileKindBadge.Other,
}

// Construct a new `UploadItem` inferring its `FileKindBadge` from `name`.
fn upload_item_new(
    id: const u8[:],
    name: const u8[:],
    size_bytes: u64,
    progress: f32,
    status: UploadStatus,
) -> UploadItem {
    UploadItem {
        id: buf32(id),
        name: buf96(name),
        size_bytes: size_bytes,
        progress: kui_ui::clamp01(progress),
        status: status,
        kind: badge_from_filename(name),
    }
}

fn is_done(item: const UploadItem&) -> bool { item.status.is_done() }
fn is_error(item: const UploadItem&) -> bool { item.status.is_error() }
fn is_uploading(item: const UploadItem&) -> bool { item.status.is_uploading() }

struct UploadSimTrack {
    item_id: u8[..32] = [],
    started_at: f64 = 0.0,
    start_progress: f32 = 0.0,
    duration_secs: f32 = 4.0,
    has_fail: bool = false,
    fail_at: f32 = 0.0,
    fail_reason: u8[..96] = [],
    from_initial_seed: bool = false,
}

struct EnteringEntry {
    id: u8[..32] = [],
    ready: bool = false,
}

struct ExitingItem {
    item: UploadItem = UploadItem {},
    started_at: f64 = 0.0,
}

struct ErrorShake {
    id: u8[..32] = [],
    started_at: f64 = 0.0,
}

// Typed events emitted by `Dropzone`.
enum DropzoneEvent {
    Added { item: UploadItem },
    Completed { id: u8[..32] },
    Failed { id: u8[..32], reason: u8[..96] },
    Retried { id: u8[..32] },
    Removed { id: u8[..32] },
    Cleared,
}

struct QuickSampleSpec {
    ext: const u8[:],
    label: const u8[:],
    fname: const u8[:],
    size_bytes: u64,
}

// Tactile multi-file upload dropzone with fanning document sheets, progress ETA, and retry.
struct Dropzone {
    initialized: bool = false,
    id_str: u8[..64] = [],
    accept: u8[..16][..16] = [],
    max_size_bytes: u64 = 26214400, // 25 MB
    has_hint: bool = false,
    hint: u8[..128] = [],
    upload_items: UploadItem[..64] = [],
    entering_ids: EnteringEntry[..64] = [],
    exiting_items: ExitingItem[..64] = [],
    tracks: UploadSimTrack[..64] = [],
    error_shakes: ErrorShake[..32] = [],
    sample_cursor: i64 = 0,
    next_seq: i64 = 10,
    area_hovered: bool = false,
    drag_active: bool = false,
    fan_slide: kui_ui::Slide = kui_ui::Slide {},
    drag_slide: kui_ui::Slide = kui_ui::Slide {},
    autoplay: bool = true,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 520.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: DropzoneEvent[..16] = [],
}

// --- Internal Queue, Track & Event Helpers ---

fn push_event(dz: Dropzone&, ev: DropzoneEvent) {
    if dz.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < dz.event_log.len {
            dz.event_log[idx] = dz.event_log[idx + 1];
            idx += 1;
        }
        dz.event_log.resize(MAX_EVENTS - 1);
    }
    dz.event_log.push(ev);
}

fn find_item_idx(dz: const Dropzone&, item_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < dz.upload_items.len {
        if bytes_eq(dz.upload_items[idx].id, item_id) { return idx; }
        idx += 1;
    }
    -1
}

fn insert_item_top(dz: Dropzone&, item: UploadItem) {
    if dz.upload_items.len >= MAX_ITEMS {
        dz.upload_items.resize(MAX_ITEMS - 1);
    }
    let old_len = dz.upload_items.len;
    dz.upload_items.push(item);
    var idx = old_len;
    while idx > 0 {
        dz.upload_items[idx] = dz.upload_items[idx - 1];
        idx -= 1;
    }
    dz.upload_items[0] = item;
}

fn remove_tracks_for(dz: Dropzone&, item_id: const u8[:]) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < dz.tracks.len {
        if !bytes_eq(dz.tracks[src].item_id, item_id) {
            if dst != src { dz.tracks[dst] = dz.tracks[src]; }
            dst += 1;
        }
        src += 1;
    }
    dz.tracks.resize(dst);
}

fn replace_or_push_track(dz: Dropzone&, trk: UploadSimTrack) {
    remove_tracks_for(dz, trk.item_id);
    if dz.tracks.len < MAX_ITEMS {
        dz.tracks.push(trk);
    }
}

fn push_entering_id(dz: Dropzone&, item_id: const u8[:]) {
    var idx: i64 = 0;
    while idx < dz.entering_ids.len {
        if bytes_eq(dz.entering_ids[idx].id, item_id) {
            dz.entering_ids[idx].ready = false;
            return;
        }
        idx += 1;
    }
    if dz.entering_ids.len < MAX_ITEMS {
        dz.entering_ids.push(EnteringEntry { id: buf32(item_id), ready: false });
    }
}

fn remove_entering_id(dz: Dropzone&, item_id: const u8[:]) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < dz.entering_ids.len {
        if !bytes_eq(dz.entering_ids[src].id, item_id) {
            if dst != src { dz.entering_ids[dst] = dz.entering_ids[src]; }
            dst += 1;
        }
        src += 1;
    }
    dz.entering_ids.resize(dst);
}

fn push_error_shake(dz: Dropzone&, item_id: const u8[:], now: f64) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < dz.error_shakes.len {
        if !bytes_eq(dz.error_shakes[src].id, item_id) {
            if dst != src { dz.error_shakes[dst] = dz.error_shakes[src]; }
            dst += 1;
        }
        src += 1;
    }
    dz.error_shakes.resize(dst);
    if dz.error_shakes.len < MAX_SHAKES {
        dz.error_shakes.push(ErrorShake { id: buf32(item_id), started_at: now });
    }
}

fn remove_error_shake(dz: Dropzone&, item_id: const u8[:]) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < dz.error_shakes.len {
        if !bytes_eq(dz.error_shakes[src].id, item_id) {
            if dst != src { dz.error_shakes[dst] = dz.error_shakes[src]; }
            dst += 1;
        }
        src += 1;
    }
    dz.error_shakes.resize(dst);
}

fn push_exiting_item(dz: Dropzone&, item: UploadItem, now: f64) {
    var dst: i64 = 0;
    var src: i64 = 0;
    while src < dz.exiting_items.len {
        if !bytes_eq(dz.exiting_items[src].item.id, item.id) {
            if dst != src { dz.exiting_items[dst] = dz.exiting_items[src]; }
            dst += 1;
        }
        src += 1;
    }
    dz.exiting_items.resize(dst);
    if dz.exiting_items.len < MAX_EXITING {
        dz.exiting_items.push(ExitingItem { item: item, started_at: now });
    }
}

fn has_unready_entering(dz: const Dropzone&) -> bool {
    var idx: i64 = 0;
    while idx < dz.entering_ids.len {
        if !dz.entering_ids[idx].ready { return true; }
        idx += 1;
    }
    false
}

fn is_extension_allowed(dz: const Dropzone&, name: const u8[:]) -> bool {
    if dz.accept.len == 0 { return true; }
    let clean_name = trim_ws(name);
    var idx: i64 = 0;
    while idx < dz.accept.len {
        let norm = trim_ws(dz.accept[idx]);
        if norm.len > 0 {
            if norm[0] == '.' {
                if ends_with_ascii_ci(clean_name, norm) { return true; }
            } else {
                var dotted: u8[..20] = [];
                dotted.push('.');
                let take = min(norm.len, 18);
                if take > 0 { dotted.append(norm[0..take]); }
                if ends_with_ascii_ci(clean_name, dotted) { return true; }
            }
        }
        idx += 1;
    }
    false
}

fn is_item_recoverable(dz: const Dropzone&, item: const UploadItem&) -> bool {
    item.is_error() && item.size_bytes <= dz.max_size_bytes && is_extension_allowed(dz, item.name)
}

fn default_upload_items() -> UploadItem[..64] {
    var out: UploadItem[..64] = [];
    out.push(upload_item_new("up-1", "Q3-Board-Report.pdf", 2516582, 1.0, UploadStatus.Done));
    out.push(upload_item_new("up-2", "Customer-Cohort-Export.csv", 5033164, 0.42, UploadStatus.Uploading));
    out.push(upload_item_new("up-3", "Hero-Product-Shot.png", 3250585, 0.18, UploadStatus.Uploading));
    out.push(upload_item_new("up-4", "Schema-Manifest.json", 1258291, 0.54, status_error("Upload failed – connection lost")));
    out
}

fn seed_default_uploads(dz: Dropzone&, now: f64) {
    dz.upload_items = default_upload_items();
    dz.entering_ids.resize(0);
    dz.exiting_items.resize(0);
    dz.error_shakes.resize(0);
    dz.tracks.resize(0);
    dz.tracks.push(UploadSimTrack {
        item_id: buf32("up-2"),
        started_at: now,
        start_progress: 0.42,
        duration_secs: 4.8,
        has_fail: false,
        fail_at: 0.0,
        fail_reason: [],
        from_initial_seed: true,
    });
    dz.tracks.push(UploadSimTrack {
        item_id: buf32("up-3"),
        started_at: now,
        start_progress: 0.18,
        duration_secs: 6.2,
        has_fail: false,
        fail_at: 0.0,
        fail_reason: [],
        from_initial_seed: true,
    });
}

fn init_dropzone(dz: Dropzone&, id: const u8[:]) {
    dz.initialized = true;
    dz.id_str = buf64(id);
    dz.accept.resize(0);
    dz.max_size_bytes = 25 * 1024 * 1024;
    dz.has_hint = false;
    dz.hint.resize(0);
    dz.sample_cursor = 0;
    dz.next_seq = 10;
    dz.area_hovered = false;
    dz.drag_active = false;
    dz.fan_slide = kui_ui::slide_snappy(0.0);
    dz.drag_slide = kui_ui::slide_snappy(0.0);
    dz.autoplay = true;
    dz.loading = false;
    dz.empty = false;
    dz.measured_width = 520.0;
    dz.toast_msg.resize(0);
    dz.toast_timer = kui::ProToastTimer {};
    dz.event_log.resize(0);
    seed_default_uploads(dz, kui_ui::now_secs());
}

// --- Public Constructor, Builders & Domain Methods (1:1 Rust Parity) ---

// Create a `Dropzone` seeded with realistic PDF, CSV, PNG, and JSON uploads.
fn new(id: const u8[:]) -> Dropzone {
    var dz = Dropzone {};
    init_dropzone(dz, id);
    dz
}

// Restrict accepted extensions (for example `[".pdf", ".csv", ".png", ".json"]`).
fn with_accept(dz: Dropzone, extensions: const u8[:][:]) -> Dropzone {
    var out = dz;
    out.accept.resize(0);
    var idx: i64 = 0;
    while idx < extensions.len && out.accept.len < MAX_ACCEPT {
        let trimmed = trim_ws(extensions[idx]);
        if trimmed.len > 0 {
            out.accept.push(buf16(trimmed));
        }
        idx += 1;
    }
    out
}

// Configure the per-file size limit in bytes (default 25 MB, minimum 1024 B).
fn with_max_size(dz: Dropzone, max_size_bytes: u64) -> Dropzone {
    var out = dz;
    out.max_size_bytes = if max_size_bytes < 1024 { 1024 } else { max_size_bytes };
    out
}

// Customize the subtitle hint beneath "Drop files here or browse".
fn with_hint(dz: Dropzone, hint: const u8[:]) -> Dropzone {
    var out = dz;
    out.has_hint = true;
    out.hint = buf128(hint);
    out
}

// Replace the initial upload list.
fn with_items(dz: Dropzone, items: const UploadItem[:]) -> Dropzone {
    var out = dz;
    out.tracks.resize(0);
    out.entering_ids.resize(0);
    out.exiting_items.resize(0);
    out.error_shakes.resize(0);
    out.upload_items.resize(0);
    let n = min(items.len, MAX_ITEMS);
    var idx: i64 = 0;
    while idx < n {
        out.upload_items.push(items[idx]);
        idx += 1;
    }
    out
}

// Enable or disable live upload simulation ticks on initial mounted items.
fn with_autoplay(dz: Dropzone, autoplay: bool) -> Dropzone {
    var out = dz;
    out.autoplay = autoplay;
    out
}

// Toggle skeleton loading preview state.
fn with_loading(dz: Dropzone, loading: bool) -> Dropzone {
    var out = dz;
    out.loading = loading;
    out
}

// Toggle forced empty queue state.
fn with_empty(dz: Dropzone, empty: bool) -> Dropzone {
    var out = dz;
    out.empty = empty;
    if empty {
        out.upload_items.resize(0);
        out.tracks.resize(0);
        out.entering_ids.resize(0);
        out.exiting_items.resize(0);
    }
    out
}

// Inspect current upload items.
fn items(dz: const Dropzone&) -> const UploadItem[:] {
    dz.upload_items
}

// Inspect queued typed events without draining.
fn events(dz: const Dropzone&) -> const DropzoneEvent[:] {
    dz.event_log
}

// Drain queued typed events.
fn take_events(dz: Dropzone&) -> DropzoneEvent[..16] {
    var out: DropzoneEvent[..16] = [];
    var idx: i64 = 0;
    while idx < dz.event_log.len {
        out.push(dz.event_log[idx]);
        idx += 1;
    }
    dz.event_log.resize(0);
    out
}

fn clear_events(dz: Dropzone&) {
    dz.event_log.resize(0);
}

// Toggle simulated drag-over highlight and document fan-out.
fn set_drag_active(dz: Dropzone&, active: bool, reduced_motion: bool = false) {
    let rm = reduced_motion || kui::disabled_motion();
    dz.drag_active = active;
    let fan_target: f32 = if active { 1.0 } else if dz.area_hovered { 0.48 } else { 0.0 };
    dz.fan_slide.duration(fan_target, 0.28, rm);
    dz.drag_slide.duration(if active { 1.0 } else { 0.0 }, 0.24, rm);
}

// Enqueue a file at the top of the list (index 0) and enforce `accept` & `max_size_bytes`.
fn add_file(
    dz: Dropzone&,
    name: const u8[:],
    size_bytes: u64,
    simulate_failure: bool = false,
    reduced_motion: bool = false,
) -> UploadItem {
    let rm = reduced_motion || kui::disabled_motion();
    let now = kui_ui::now_secs();
    dz.next_seq += 1;
    let id_buf = buf32(str("up-", dz.next_seq));
    dz.empty = false;

    if !is_extension_allowed(dz, name) {
        let reason = buf96("File type not supported");
        let rejected = upload_item_new(id_buf, name, size_bytes, 1.0, UploadStatus.Error { message: reason });
        if !rm {
            push_error_shake(dz, id_buf, now);
            push_entering_id(dz, id_buf);
        }
        insert_item_top(dz, rejected);
        push_event(dz, DropzoneEvent.Added { item: rejected });
        push_event(dz, DropzoneEvent.Failed { id: id_buf, reason: reason });
        return rejected;
    }

    if size_bytes > dz.max_size_bytes {
        let max_label = format_bytes(dz.max_size_bytes);
        let reason = buf96(str("Too large – max ", max_label));
        let rejected = upload_item_new(id_buf, name, size_bytes, 1.0, UploadStatus.Error { message: reason });
        if !rm {
            push_error_shake(dz, id_buf, now);
            push_entering_id(dz, id_buf);
        }
        insert_item_top(dz, rejected);
        push_event(dz, DropzoneEvent.Added { item: rejected });
        push_event(dz, DropzoneEvent.Failed { id: id_buf, reason: reason });
        return rejected;
    }

    if rm {
        if simulate_failure {
            let reason = buf96("Upload failed – connection interrupted");
            let failed_item = upload_item_new(id_buf, name, size_bytes, 0.56, UploadStatus.Error { message: reason });
            insert_item_top(dz, failed_item);
            push_event(dz, DropzoneEvent.Added { item: failed_item });
            push_event(dz, DropzoneEvent.Failed { id: id_buf, reason: reason });
            return failed_item;
        }
        let done_item = upload_item_new(id_buf, name, size_bytes, 1.0, UploadStatus.Done);
        insert_item_top(dz, done_item);
        push_event(dz, DropzoneEvent.Added { item: done_item });
        push_event(dz, DropzoneEvent.Completed { id: id_buf });
        return done_item;
    }

    let raw_dur: f32 = 2.2 + (size_bytes / (4.0 * 1024.0 * 1024.0));
    let dur: f32 = max(2.0, min(5.5, raw_dur));
    let item = upload_item_new(id_buf, name, size_bytes, 0.04, UploadStatus.Uploading);
    push_entering_id(dz, id_buf);
    let trk = UploadSimTrack {
        item_id: id_buf,
        started_at: now,
        start_progress: 0.04,
        duration_secs: dur,
        has_fail: simulate_failure,
        fail_at: if simulate_failure { 0.56 } else { 0.0 },
        fail_reason: if simulate_failure { buf96("Upload failed – connection interrupted") } else { buf96("") },
        from_initial_seed: false,
    };
    replace_or_push_track(dz, trk);
    insert_item_top(dz, item);
    push_event(dz, DropzoneEvent.Added { item: item });
    item
}

// Add the next curated sample file (exact 5-item Rust cycle including 5th failure sample).
fn drop_next_sample(dz: Dropzone&, reduced_motion: bool = false) -> UploadItem {
    let rm = reduced_motion || kui::disabled_motion();
    let slot = dz.sample_cursor % 5;
    dz.sample_cursor += 1;
    var fname: const u8[:] = "Architecture-Spec-v4.pdf";
    var fsize: u64 = 3420000;
    var sim_fail = false;
    if slot == 1 {
        fname = "Revenue-Ledger-2026.csv";
        fsize = 5180000;
    } else if slot == 2 {
        fname = "Dashboard-Preview.png";
        fsize = 2890000;
    } else if slot == 3 {
        fname = "Agent-Workflow.json";
        fsize = 940000;
    } else if slot == 4 {
        fname = "Raw-Telemetry-Dump.json";
        fsize = 4120000;
        sim_fail = true;
    }
    dz.drag_active = false;
    dz.fan_slide.duration(if dz.area_hovered { 0.48 } else { 0.0 }, 0.26, rm);
    dz.drag_slide.duration(0.0, 0.22, rm);
    add_file(dz, fname, fsize, sim_fail, rm)
}

// Retry a failed upload item, blocking items that violate max_size_bytes or accept rules.
fn retry_item(dz: Dropzone&, item_id: const u8[:], reduced_motion: bool = false) -> bool {
    let pos = find_item_idx(dz, item_id);
    if pos < 0 { return false; }
    if !dz.upload_items[pos].is_error() { return false; }
    let rm = reduced_motion || kui::disabled_motion();
    let now = kui_ui::now_secs();
    let id_buf = dz.upload_items[pos].id;

    if dz.upload_items[pos].size_bytes > dz.max_size_bytes || !is_extension_allowed(dz, dz.upload_items[pos].name) {
        if !rm {
            push_error_shake(dz, id_buf, now);
        }
        return false;
    }

    remove_tracks_for(dz, id_buf);
    remove_error_shake(dz, id_buf);
    if rm {
        dz.upload_items[pos].progress = 1.0;
        dz.upload_items[pos].status = UploadStatus.Done;
        push_event(dz, DropzoneEvent.Retried { id: id_buf });
        push_event(dz, DropzoneEvent.Completed { id: id_buf });
    } else {
        dz.upload_items[pos].progress = 0.08;
        dz.upload_items[pos].status = UploadStatus.Uploading;
        replace_or_push_track(dz, UploadSimTrack {
            item_id: id_buf,
            started_at: now,
            start_progress: 0.08,
            duration_secs: 2.4,
            has_fail: false,
            fail_at: 0.0,
            fail_reason: [],
            from_initial_seed: false,
        });
        push_event(dz, DropzoneEvent.Retried { id: id_buf });
    }
    true
}

// Retry every recoverable failed upload in the list.
fn retry_all_failed(dz: Dropzone&, reduced_motion: bool = false) {
    var failed_ids: u8[..32][..64] = [];
    var idx: i64 = 0;
    while idx < dz.upload_items.len {
        if is_item_recoverable(dz, dz.upload_items[idx]) {
            failed_ids.push(dz.upload_items[idx].id);
        }
        idx += 1;
    }
    var fi: i64 = 0;
    while fi < failed_ids.len {
        retry_item(dz, failed_ids[fi], reduced_motion);
        fi += 1;
    }
}

// Remove a single upload row by stable id.
fn remove_item(dz: Dropzone&, item_id: const u8[:], reduced_motion: bool = false) -> bool {
    let pos = find_item_idx(dz, item_id);
    if pos < 0 { return false; }
    let removed = dz.upload_items[pos];
    var idx = pos;
    while idx + 1 < dz.upload_items.len {
        dz.upload_items[idx] = dz.upload_items[idx + 1];
        idx += 1;
    }
    dz.upload_items.resize(dz.upload_items.len - 1);

    remove_entering_id(dz, item_id);
    remove_tracks_for(dz, item_id);
    remove_error_shake(dz, item_id);

    let rm = reduced_motion || kui::disabled_motion();
    if !rm {
        push_exiting_item(dz, removed, kui_ui::now_secs());
    }
    push_event(dz, DropzoneEvent.Removed { id: buf32(item_id) });
    true
}

// Clear all items from the upload queue without forcing `empty` placeholder state.
fn clear_all(dz: Dropzone&, reduced_motion: bool = false) {
    if dz.upload_items.len == 0 { return; }
    let rm = reduced_motion || kui::disabled_motion();
    let now = kui_ui::now_secs();
    dz.entering_ids.resize(0);
    dz.tracks.resize(0);
    dz.error_shakes.resize(0);
    if !rm {
        var idx: i64 = 0;
        while idx < dz.upload_items.len {
            push_exiting_item(dz, dz.upload_items[idx], now);
            idx += 1;
        }
    }
    dz.upload_items.resize(0);
    push_event(dz, DropzoneEvent.Cleared);
}

// --- Simulation Advancement & ETA Helpers ---

fn advance_simulations(dz: Dropzone&, ui: kui_ui::Ui&, rm: bool) {
    let now = kui_ui::now_secs();
    var any_running = false;
    var keep: UploadSimTrack[..64] = [];

    var ti: i64 = 0;
    while ti < dz.tracks.len {
        let trk = dz.tracks[ti];
        ti += 1;

        // Gate ONLY initial autoplay tracks (never user-triggered uploads or retries) on `!autoplay`.
        if !dz.autoplay && trk.from_initial_seed {
            keep.push(trk);
            continue;
        }

        let pos = find_item_idx(dz, trk.item_id);
        if pos < 0 || !dz.upload_items[pos].is_uploading() {
            continue;
        }

        if rm {
            if trk.has_fail {
                dz.upload_items[pos].progress = trk.fail_at;
                dz.upload_items[pos].status = UploadStatus.Error { message: trk.fail_reason };
                push_event(dz, DropzoneEvent.Failed { id: trk.item_id, reason: trk.fail_reason });
            } else {
                dz.upload_items[pos].progress = 1.0;
                dz.upload_items[pos].status = UploadStatus.Done;
                push_event(dz, DropzoneEvent.Completed { id: trk.item_id });
            }
            continue;
        }

        let elapsed = max(0.0, now - trk.started_at) as f32;
        let dur = max(0.1, trk.duration_secs);
        let span = 1.0 - trk.start_progress;
        let cur = kui_ui::clamp01(trk.start_progress + (elapsed / dur) * span);

        if trk.has_fail && cur >= trk.fail_at {
            dz.upload_items[pos].progress = trk.fail_at;
            dz.upload_items[pos].status = UploadStatus.Error { message: trk.fail_reason };
            push_error_shake(dz, trk.item_id, now);
            push_event(dz, DropzoneEvent.Failed { id: trk.item_id, reason: trk.fail_reason });
            continue;
        }

        if cur >= 0.999 {
            dz.upload_items[pos].progress = 1.0;
            dz.upload_items[pos].status = UploadStatus.Done;
            push_event(dz, DropzoneEvent.Completed { id: trk.item_id });
        } else {
            dz.upload_items[pos].progress = cur;
            any_running = true;
            keep.push(trk);
        }
    }
    dz.tracks = keep;

    if rm {
        dz.error_shakes.resize(0);
        dz.entering_ids.resize(0);
        dz.exiting_items.resize(0);
    } else {
        // Retain error shakes < 0.42s
        var sdst: i64 = 0;
        var ssrc: i64 = 0;
        while ssrc < dz.error_shakes.len {
            if (now - dz.error_shakes[ssrc].started_at) < 0.42 {
                if sdst != ssrc { dz.error_shakes[sdst] = dz.error_shakes[ssrc]; }
                sdst += 1;
            }
            ssrc += 1;
        }
        dz.error_shakes.resize(sdst);

        // Retain exiting items < 0.28s
        var xdst: i64 = 0;
        var xsrc: i64 = 0;
        while xsrc < dz.exiting_items.len {
            if (now - dz.exiting_items[xsrc].started_at) < 0.28 {
                if xdst != xsrc { dz.exiting_items[xdst] = dz.exiting_items[xsrc]; }
                xdst += 1;
            }
            xsrc += 1;
        }
        dz.exiting_items.resize(xdst);

        if any_running || dz.error_shakes.len > 0 || dz.exiting_items.len > 0 || has_unready_entering(dz) {
            ui.request_animation_frame();
        }
    }
}

fn estimated_secs_left(dz: const Dropzone&, item: const UploadItem&, now: f64) -> i64 {
    var idx: i64 = 0;
    while idx < dz.tracks.len {
        if bytes_eq(dz.tracks[idx].item_id, item.id) {
            let elapsed = max(0.0, now - dz.tracks[idx].started_at) as f32;
            let rem = max(1.0, ceil(dz.tracks[idx].duration_secs - elapsed));
            return rem as i64;
        }
        idx += 1;
    }
    let rem_frac = kui_ui::clamp01(1.0 - item.progress);
    let est = max(1.0, ceil(rem_frac * 5.0));
    est as i64
}

fn row_shake_dx(dz: const Dropzone&, item_id: const u8[:], now: f64, rm: bool) -> f32 {
    if rm { return 0.0; }
    var idx: i64 = 0;
    while idx < dz.error_shakes.len {
        if bytes_eq(dz.error_shakes[idx].id, item_id) {
            let elapsed = max(0.0, now - dz.error_shakes[idx].started_at) as f32;
            let u = kui_ui::clamp01(elapsed / 0.38);
            return (sin((u * TAU * 2.0) as f64) as f32) * 3.0 * (1.0 - u);
        }
        idx += 1;
    }
    0.0
}

// --- Shared Visual & Tactile Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn is_area_hovered(ui: kui_ui::Ui&, eid: u64) -> bool {
    if ui.is_hovered(eid) { return true; }
    let b = ui.bounds_of(eid);
    b.size.width > 1.0 && b.size.height > 1.0 && b.contains(ui.mouse_pos)
}

fn build_tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov);
    let icon_sz = max(13.0, side * 0.52) * (if rm { 1.0 } else { 1.0 - 0.05 * prs });
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, icon_sz, fg_c))
        )
}

// --- Vector Canvas Builders (Folded-Corner Sheets & 4-Sided Dashed Border) ---

// Transform a point inside the 36x42 sheet SVG: translate(18 21) rotate(deg) translate(-15 -18).
fn sheet_pt(x: f32, y: f32, ca: f32, sa: f32) -> kgpui::Point {
    let dx = x - 15.0;
    let dy = y - 18.0;
    kui_ui::point(18.0 + dx * ca - dy * sa, 21.0 + dx * sa + dy * ca)
}

fn add_sheet_arc(
    pb: kui_ui::PathBuilder&,
    cx: f32,
    cy: f32,
    r: f32,
    a0: f32,
    a1: f32,
    steps: i64,
    ca: f32,
    sa: f32,
    move_first: bool,
) {
    var s: i64 = 0;
    while s <= steps {
        let ang = a0 + (a1 - a0) * ((s as f32) / steps);
        let lx = cx + cos(ang) * r;
        let ly = cy + sin(ang) * r;
        let pt = sheet_pt(lx, ly, ca, sa);
        if s == 0 && move_first {
            pb.move_to(pt);
        } else {
            pb.line_to(pt);
        }
        s += 1;
    }
}

fn add_sheet_rounded_rect(
    pb: kui_ui::PathBuilder&,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r_in: f32,
    ca: f32,
    sa: f32,
) {
    let r = min(r_in, min(w * 0.5, h * 0.5));
    let half_pi: f32 = (PI as f32) * 0.5;
    pb.move_to(sheet_pt(x + r, y, ca, sa));
    pb.line_to(sheet_pt(x + w - r, y, ca, sa));
    add_sheet_arc(pb, x + w - r, y + r, r, -half_pi, 0.0, 5, ca, sa, false);
    pb.line_to(sheet_pt(x + w, y + h - r, ca, sa));
    add_sheet_arc(pb, x + w - r, y + h - r, r, 0.0, half_pi, 5, ca, sa, false);
    pb.line_to(sheet_pt(x + r, y + h, ca, sa));
    add_sheet_arc(pb, x + r, y + h - r, r, half_pi, PI, 5, ca, sa, false);
    pb.line_to(sheet_pt(x, y + r, ca, sa));
    add_sheet_arc(pb, x + r, y + r, r, PI, (PI as f32) * 1.5, 5, ca, sa, false);
    pb.close();
}

// Draw the exact folded-corner document body & dog-ear crease matching SHEET_PDF / SHEET_PNG SVGs.
fn draw_folded_sheet_base(dl: kui_ui::DrawList&, ca: f32, sa: f32, dark: bool) {
    let sheet_fill = if dark { kui_ui::rgb(0x232327) } else { kgpui::white() };
    let sheet_stroke = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let half_pi: f32 = (PI as f32) * 0.5;

    // Sheet outline: M5 1 h14 l10 10 v20 a4 4 0 0 1 -4 4 H5 a4 4 0 0 1 -4 -4 V5 a4 4 0 0 1 4 -4 z
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(sheet_pt(5.0, 1.0, ca, sa));
    pb.line_to(sheet_pt(19.0, 1.0, ca, sa));
    pb.line_to(sheet_pt(29.0, 11.0, ca, sa));
    pb.line_to(sheet_pt(29.0, 31.0, ca, sa));
    add_sheet_arc(pb, 25.0, 31.0, 4.0, 0.0, half_pi, 6, ca, sa, false);
    pb.line_to(sheet_pt(5.0, 35.0, ca, sa));
    add_sheet_arc(pb, 5.0, 31.0, 4.0, half_pi, PI, 6, ca, sa, false);
    pb.line_to(sheet_pt(1.0, 5.0, ca, sa));
    add_sheet_arc(pb, 5.0, 5.0, 4.0, PI, (PI as f32) * 1.5, 6, ca, sa, false);
    pb.close();
    pb.fill_into(dl, sheet_fill);
    pb.stroke_into(dl, 0.95, sheet_stroke, false);

    // Folded dog-ear crease: M19 1 v6 a4 4 0 0 0 4 4 h6
    pb.reset();
    pb.move_to(sheet_pt(19.0, 1.0, ca, sa));
    pb.line_to(sheet_pt(19.0, 7.0, ca, sa));
    add_sheet_arc(pb, 23.0, 7.0, 4.0, PI, half_pi, 6, ca, sa, false);
    pb.line_to(sheet_pt(29.0, 11.0, ca, sa));
    pb.stroke_into(dl, 0.95, sheet_stroke, false);
}

// Left rotated (-10 deg) folded-corner PDF sheet matching SHEET_PDF_LIGHT/DARK.
fn build_pdf_sheet_canvas(ui: kui_ui::Ui&, dark: bool) -> kui_ui::El {
    let rad: f64 = -10.0 * PI / 180.0;
    let ca = cos(rad) as f32;
    let sa = sin(rad) as f32;
    let half_pi: f32 = (PI as f32) * 0.5;
    let accent = if dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) };
    let pill_alpha: f32 = if dark { 0.20 } else { 0.14 };

    var dl = kui_ui::DrawList { .. };
    draw_folded_sheet_base(dl, ca, sa, dark);

    // PDF pill rect: x=2 y=20 width=20 height=9.5 rx=2.6
    var pb = kui_ui::PathBuilder { .. };
    add_sheet_rounded_rect(pb, 2.0, 20.0, 20.0, 9.5, 2.6, ca, sa);
    pb.fill_into(dl, accent.opacity(pill_alpha));

    // Vector "P": M5.5 26.8 v-4.2 h1.6 a1.3 1.3 0 0 1 0 2.6 H5.5
    pb.reset();
    pb.move_to(sheet_pt(5.5, 26.8, ca, sa));
    pb.line_to(sheet_pt(5.5, 22.6, ca, sa));
    pb.line_to(sheet_pt(7.1, 22.6, ca, sa));
    add_sheet_arc(pb, 7.1, 23.9, 1.3, -half_pi, half_pi, 8, ca, sa, false);
    pb.line_to(sheet_pt(5.5, 25.2, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    // Vector "D": M10 26.8 v-4.2 h1.3 a2.1 2.1 0 0 1 0 4.2 H10
    pb.reset();
    pb.move_to(sheet_pt(10.0, 26.8, ca, sa));
    pb.line_to(sheet_pt(10.0, 22.6, ca, sa));
    pb.line_to(sheet_pt(11.3, 22.6, ca, sa));
    add_sheet_arc(pb, 11.3, 24.7, 2.1, -half_pi, half_pi, 8, ca, sa, false);
    pb.line_to(sheet_pt(10.0, 26.8, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    // Vector "F": M15.2 26.8 v-4.2 h2.4  +  M15.2 24.8 h1.8
    pb.reset();
    pb.move_to(sheet_pt(15.2, 26.8, ca, sa));
    pb.line_to(sheet_pt(15.2, 22.6, ca, sa));
    pb.line_to(sheet_pt(17.6, 22.6, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    pb.reset();
    pb.move_to(sheet_pt(15.2, 24.8, ca, sa));
    pb.line_to(sheet_pt(17.0, 24.8, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    kui_ui::canvas_el(ui, 36.0, 42.0, dl.vertices)
}

// Right rotated (+10 deg) folded-corner PNG sheet matching SHEET_PNG_LIGHT/DARK.
fn build_png_sheet_canvas(ui: kui_ui::Ui&, dark: bool) -> kui_ui::El {
    let rad: f64 = 10.0 * PI / 180.0;
    let ca = cos(rad) as f32;
    let sa = sin(rad) as f32;
    let half_pi: f32 = (PI as f32) * 0.5;
    let accent = if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0xa651f0) };
    let pill_alpha: f32 = if dark { 0.20 } else { 0.14 };

    var dl = kui_ui::DrawList { .. };
    draw_folded_sheet_base(dl, ca, sa, dark);

    // PNG pill rect: x=7.5 y=20 width=20.5 height=9.5 rx=2.6
    var pb = kui_ui::PathBuilder { .. };
    add_sheet_rounded_rect(pb, 7.5, 20.0, 20.5, 9.5, 2.6, ca, sa);
    pb.fill_into(dl, accent.opacity(pill_alpha));

    // Vector "P": M10.6 26.8 v-4.2 h1.5 a1.3 1.3 0 0 1 0 2.6 h-1.5
    pb.reset();
    pb.move_to(sheet_pt(10.6, 26.8, ca, sa));
    pb.line_to(sheet_pt(10.6, 22.6, ca, sa));
    pb.line_to(sheet_pt(12.1, 22.6, ca, sa));
    add_sheet_arc(pb, 12.1, 23.9, 1.3, -half_pi, half_pi, 8, ca, sa, false);
    pb.line_to(sheet_pt(10.6, 25.2, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    // Vector "N": M15.1 26.8 v-4.2 l2.6 4.2 v-4.2
    pb.reset();
    pb.move_to(sheet_pt(15.1, 26.8, ca, sa));
    pb.line_to(sheet_pt(15.1, 22.6, ca, sa));
    pb.line_to(sheet_pt(17.7, 26.8, ca, sa));
    pb.line_to(sheet_pt(17.7, 22.6, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    // Vector "G": M22.8 23.4 a2.1 2.1 0 1 0 0 2.8 v-1.2 h-1.1
    pb.reset();
    let g_cx: f32 = 21.23475;
    let g_cy: f32 = 24.8;
    let g_a0: f32 = -0.729728;
    let g_a1: f32 = -(TAU as f32) + 0.729728;
    add_sheet_arc(pb, g_cx, g_cy, 2.1, g_a0, g_a1, 14, ca, sa, true);
    pb.line_to(sheet_pt(22.8, 25.0, ca, sa));
    pb.line_to(sheet_pt(21.7, 25.0, ca, sa));
    pb.stroke_into(dl, 1.05, accent, true);

    kui_ui::canvas_el(ui, 36.0, 42.0, dl.vertices)
}

// Responsive 4-sided dashed rounded border + drag glow & solid blue ring (exact Rust parity).
fn build_dashed_outline(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    hovered: bool,
    drag_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    if w < 8.0 || h < 8.0 {
        ui.request_animation_frame();
        return kui_ui::div(ui).absolute().inset_0();
    }

    let base_dash = if hovered {
        if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.26) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.22) }
    } else if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.16)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.13)
    };
    let dash_color = kui::pro_mix_color(base_dash, p.blue, drag_amt);
    let glow_color = p.blue.opacity(0.22 * drag_amt);

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if drag_amt > 0.02 {
        let glow_w = 3.5 * drag_amt;
        let gh = glow_w * 0.5;
        if w > glow_w + 2.0 && h > glow_w + 2.0 {
            pb.reset();
            pb.add_rounded_rect(gh, gh, w - glow_w, h - glow_w, max(1.0, 10.0 - gh), max(1.0, 10.0 - gh));
            pb.stroke_into(dl, glow_w, glow_color, false);
        }
        pb.reset();
        pb.add_rounded_rect(0.75, 0.75, max(2.0, w - 1.5), max(2.0, h - 1.5), 9.25, 9.25);
        pb.stroke_into(dl, 1.5, p.blue.opacity(drag_amt), false);
        if drag_amt > 0.96 {
            return kui_ui::canvas_el(ui, w, h, dl.vertices)
                .absolute()
                .left(0.0)
                .top(0.0);
        }
    }

    let x0: f32 = 0.5;
    let y0: f32 = 0.5;
    let bw = max(4.0, w - 1.0);
    let bh = max(4.0, h - 1.0);
    let inset: f32 = min(8.0, min(bw * 0.35, bh * 0.35));
    let dash_len: f32 = 5.0;
    let gap_len: f32 = 4.0;
    let step: f32 = dash_len + gap_len;

    // Top and bottom dashed edges
    var x = x0 + inset;
    let x_lim = x0 + bw - inset;
    while x < x_lim {
        let seg_end = min(x + dash_len, x_lim);
        pb.reset();
        pb.move_to(kui_ui::point(x, y0));
        pb.line_to(kui_ui::point(seg_end, y0));
        pb.stroke_into(dl, 1.0, dash_color, false);

        pb.reset();
        pb.move_to(kui_ui::point(x, y0 + bh));
        pb.line_to(kui_ui::point(seg_end, y0 + bh));
        pb.stroke_into(dl, 1.0, dash_color, false);
        x += step;
    }

    // Left and right dashed edges
    var y = y0 + inset;
    let y_lim = y0 + bh - inset;
    while y < y_lim {
        let seg_end = min(y + dash_len, y_lim);
        pb.reset();
        pb.move_to(kui_ui::point(x0, y));
        pb.line_to(kui_ui::point(x0, seg_end));
        pb.stroke_into(dl, 1.0, dash_color, false);

        pb.reset();
        pb.move_to(kui_ui::point(x0 + bw, y));
        pb.line_to(kui_ui::point(x0 + bw, seg_end));
        pb.stroke_into(dl, 1.0, dash_color, false);
        y += step;
    }

    // Four crisp quarter-circle corner arcs
    let r = inset;
    let half_pi: f32 = (PI as f32) * 0.5;
    let cxs: f32[4] = [x0 + r, x0 + bw - r, x0 + bw - r, x0 + r];
    let cys: f32[4] = [y0 + r, y0 + r, y0 + bh - r, y0 + bh - r];
    let a0s: f32[4] = [PI, half_pi * 3.0, 0.0, half_pi];
    let a1s: f32[4] = [half_pi * 3.0, TAU, half_pi, PI];
    var ci: i64 = 0;
    while ci < 4 {
        pb.reset();
        var s: i64 = 0;
        while s <= 6 {
            let ang = a0s[ci] + (a1s[ci] - a0s[ci]) * (s / 6.0);
            let pt = kui_ui::point(cxs[ci] + r * cos(ang), cys[ci] + r * sin(ang));
            if s == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
            s += 1;
        }
        pb.stroke_into(dl, 1.0, dash_color, false);
        ci += 1;
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices)
        .absolute()
        .left(0.0)
        .top(0.0)
}

// --- Dynamic Hint Builder ---

fn format_hint_text(dz: const Dropzone&, ui: const kui_ui::Ui&) -> u8[..128] {
    if dz.has_hint {
        return dz.hint;
    }
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let max_str = format_bytes(dz.max_size_bytes);
    if dz.accept.len == 0 {
        if zh {
            return buf128(str("支持 PDF、CSV、PNG、JSON · 单文件上限 ", max_str));
        }
        return buf128(str("PDF, CSV, PNG, JSON · up to ", max_str, " each"));
    }

    var types_buf: u8[..80] = [];
    var idx: i64 = 0;
    while idx < dz.accept.len {
        let raw = trim_ws(dz.accept[idx]);
        var start: i64 = 0;
        if raw.len > 0 && raw[0] == '.' { start = 1; }
        let label = raw[start..raw.len];
        if label.len > 0 {
            if types_buf.len > 0 {
                if zh {
                    if types_buf.len + 3 <= 80 { types_buf.append("、"); }
                } else {
                    if types_buf.len + 2 <= 80 { types_buf.append(", "); }
                }
            }
            var j: i64 = 0;
            while j < label.len && types_buf.len < 80 {
                types_buf.push(ascii_upper_byte(label[j]));
                j += 1;
            }
        }
        idx += 1;
    }
    if zh {
        return buf128(str("支持 ", types_buf, " · 单文件上限 ", max_str));
    }
    buf128(str(types_buf, " · up to ", max_str, " each"))
}

// --- Extracted Loop-Safe UI Builders (libtcc -O2 safe) ---

fn build_loading_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let phase: f32 = if rm {
        0.3
    } else {
        ui.request_animation_frame();
        ((kui_ui::now_secs() * 0.55) - floor(kui_ui::now_secs() * 0.55)) as f32
    };
    let pulse: f32 = if rm {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    let bar_bg = p.chip_hover.opacity(pulse);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .p(10.0)
        .flex_col()
        .gap(10.0)
        .child(kui_ui::div(ui).w_full().h(132.0).rounded(10.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().h(46.0).rounded(6.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().h(46.0).rounded(6.0).bg(bar_bg));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading dropzone", "正在加载上传区域"))
        .busy(true)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let cta_lbl = kui::tr(ui, "Drop sample files", "填入示例文件");
    let cta_btn = build_tactile_btn(
        ui,
        empty_drop_eid(base),
        cta_lbl,
        7.0,
        p.card,
        p.chip_hover,
        p.line_strong,
        p.line_strong,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .px_pad(9.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, cta_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            ),
        p,
        rm,
    );

    kui_ui::div(ui)
        .id_u64(empty_state_eid(base))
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
                .child(kui::pro_icon(ui, kui::ProIcon.Upload, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No uploads yet", "暂无上传文件"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::div(ui)
                .max_w(320.0)
                .flex_col()
                .items_center()
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Click the dropzone above or pick a file type chip to start uploading.",
                            "点击上方拖拽区域或文件类型快捷标签开始上传。",
                        ),
                    )
                        .text_size(13.0)
                        .line_height(19.0)
                        .text_color(p.muted)
                        .text_center()
                )
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn))
}

fn build_quick_strip(
    ui: kui_ui::Ui&,
    base: u64,
    specs: const QuickSampleSpec[:],
    drag_active: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var adders = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0);

    var idx: i64 = 0;
    while idx < specs.len {
        let sp = specs[idx];
        let chip = build_tactile_btn(
            ui,
            qadd_eid(base, sp.ext),
            str("Add ", sp.ext, " file"),
            5.0,
            p.chip,
            p.chip_hover,
            kgpui::transparent_black(),
            p.line_strong,
            false,
            kui_ui::div(ui)
                .h(22.0)
                .px_pad(7.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, sp.label)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );
        adders = adders.child(chip);
        idx += 1;
    }

    let drag_lbl = if drag_active {
        kui::tr(ui, "Dragging active", "拖拽态已开启")
    } else {
        kui::tr(ui, "Preview drag", "预览拖拽态")
    };
    let drag_btn = build_tactile_btn(
        ui,
        sim_drag_eid(base),
        kui::tr(ui, "Preview drag state", "预览拖拽悬停态"),
        5.0,
        if drag_active { p.accent_soft } else { p.chip },
        p.chip_hover,
        if drag_active { p.blue.opacity(0.36) } else { kgpui::transparent_black() },
        p.line_strong,
        drag_active,
        kui_ui::div(ui)
            .h(22.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(
                kui::pro_swap_label(
                    ui,
                    sim_drag_lbl_eid(base),
                    drag_lbl,
                    11.0,
                    if drag_active { p.blue } else { p.muted },
                    true,
                )
            ),
        p,
        rm,
    );

    kui_ui::div(ui)
        .w_full()
        .pt(6.0)
        .px_pad(4.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(adders)
        .child(drag_btn)
}

fn build_upload_row(
    ui: kui_ui::Ui&,
    dz: const Dropzone&,
    base: u64,
    item: UploadItem,
    index: i64,
    now: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let shake_dx = row_shake_dx(dz, item.id, now, rm);
    let item_done = item.is_done();
    let item_err = item.is_error();
    let item_up = item.is_uploading();

    let badge = kui_ui::div(ui)
        .h(20.0)
        .min_w(36.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(badge_bg(item.kind, p))
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, badge_label(item.kind))
                .text_size(10.0)
                .font_semibold()
                .text_color(badge_fg(item.kind, p))
                .whitespace_nowrap()
        );

    var meta_line = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);

    if item_up {
        let done_b = ((item.size_bytes as f64) * item.progress) as u64;
        let secs = estimated_secs_left(dz, item, now);
        let bytes_lbl = str(format_bytes(done_b), " ", kui::tr(ui, "of", "/"), " ", format_bytes(item.size_bytes));
        let eta_lbl = if zh { str("剩余约 ", secs, " 秒") } else { str("~", secs, "s left") };
        meta_line = meta_line
            .child(kui_ui::text_el(ui, bytes_lbl).text_size(12.0).text_color(p.muted))
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
            .child(kui_ui::text_el(ui, eta_lbl).text_size(12.0).text_color(p.muted));
    } else if item_done {
        meta_line = meta_line
            .child(kui_ui::text_el(ui, format_bytes(item.size_bytes)).text_size(12.0).text_color(p.muted))
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Uploaded", "上传完成")).text_size(12.0).text_color(p.green_ink));
    } else {
        let err_msg = error_message(item.status);
        let reason_txt = if err_msg.len > 0 { err_msg } else { buf96(kui::tr(ui, "Upload failed – connection lost", "上传失败 — 连接中断")) };
        meta_line = meta_line
            .child(kui_ui::text_el(ui, format_bytes(item.size_bytes)).text_size(12.0).text_color(p.muted))
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
            .child(kui_ui::text_el(ui, reason_txt).text_size(12.0).text_color(p.red_ink));
    }

    let title_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(if item_done { 6.0 } else { 0.0 })
        .min_w_0()
        .child(
            kui_ui::text_el(ui, item.name)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::div(ui)
                .w(if item_done { 14.0 } else { 0.0 })
                .h(14.0)
                .flex_none()
                .overflow_hidden()
                .opacity(if item_done { 1.0 } else { 0.0 })
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_check_draw(ui, done_chk_eid(base, item.id), item_done, 14.0, false, p.green))
        );

    var mid_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(2.0)
        .child(title_row)
        .child(meta_line);

    // 3.5px progress bar shown on BOTH Uploading (blue) and Error (red) rows!
    if !item_done {
        let bar_color = if item_err { p.red } else { p.blue };
        let pid = prog_bar_eid(base, item.id);
        mid_col = mid_col.child(
            kui_ui::div(ui)
                .id_u64(pid)
                .mt(4.0)
                .w_full()
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    eid_key(pid, "spring"),
                    kui_ui::clamp01(item.progress),
                    bar_color,
                    p.chip,
                    3.5,
                    1.75,
                ))
        );
    }

    var actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0);

    if is_item_recoverable(dz, item) {
        let retry_aria = str(kui::tr(ui, "Retry", "重试"), " ", item.name);
        let retry_btn = build_tactile_btn(
            ui,
            retry_btn_eid(base, item.id),
            retry_aria,
            6.0,
            p.chip,
            p.chip_hover,
            kgpui::transparent_black(),
            p.line_strong,
            false,
            kui_ui::div(ui)
                .h(26.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, p.ink))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试"))
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );
        actions = actions.child(retry_btn);
    }

    let rm_aria = str(kui::tr(ui, "Remove", "移除"), " ", item.name);
    let remove_btn = build_tactile_icon_btn(
        ui,
        remove_btn_eid(base, item.id),
        rm_aria,
        kui::ProIcon.Close,
        28.0,
        p,
        rm,
    );
    actions = actions.child(remove_btn);

    var row = kui_ui::div(ui)
        .id_u64(row_eid(base, item.id))
        .w_full()
        .py_pad(9.0)
        .pl(8.0)
        .pr(4.0)
        .relative()
        .left(shake_dx)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(badge)
        .child(mid_col)
        .child(actions);

    if index > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn build_upload_list(
    ui: kui_ui::Ui&,
    dz: Dropzone&,
    base: u64,
    items: const UploadItem[:],
    exiting: const ExitingItem[:],
    now: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list = kui_ui::div(ui)
        .id_u64(upload_list_eid(base))
        .mt(4.0)
        .w_full()
        .max_h(320.0)
        .overflow_y_scroll()
        .flex_col();

    var idx: i64 = 0;
    while idx < items.len {
        let it = items[idx];
        var fold_open = true;
        if !rm {
            var ei: i64 = 0;
            while ei < dz.entering_ids.len {
                if bytes_eq(dz.entering_ids[ei].id, it.id) {
                    if !dz.entering_ids[ei].ready {
                        dz.entering_ids[ei].ready = true;
                        fold_open = false;
                    }
                    break;
                }
                ei += 1;
            }
        }
        let fold_amt = kui::pro_phase(ui, fold_phase_eid(base, it.id), fold_open, 0.24, 0.24);
        let row_el = build_upload_row(ui, dz, base, it, idx, now, p, rm);
        let fold_wrap = kui_ui::div(ui).w_full().flex_col().child(row_el);
        list = list.child(kui::pro_fold(ui, fold_box_eid(base, it.id), fold_amt, 52.0, fold_wrap));
        idx += 1;
    }

    // Clear entering entries whose mount frame has been rendered.
    var edst: i64 = 0;
    var esrc: i64 = 0;
    while esrc < dz.entering_ids.len {
        if !dz.entering_ids[esrc].ready {
            if edst != esrc { dz.entering_ids[edst] = dz.entering_ids[esrc]; }
            edst += 1;
        }
        esrc += 1;
    }
    dz.entering_ids.resize(edst);

    // Render exiting items folding cleanly to 0.
    let base_len = items.len;
    var xi: i64 = 0;
    while xi < exiting.len {
        let ex_it = exiting[xi].item;
        let fold_amt = kui::pro_phase(ui, fold_phase_eid(base, ex_it.id), false, 0.24, 0.24);
        let row_el = build_upload_row(ui, dz, base, ex_it, base_len + xi, now, p, rm);
        let fold_wrap = kui_ui::div(ui).w_full().flex_col().child(row_el);
        list = list.child(kui::pro_fold(ui, fold_box_eid(base, ex_it.id), fold_amt, 52.0, fold_wrap));
        xi += 1;
    }

    list
}

fn build_footer(
    ui: kui_ui::Ui&,
    dz: const Dropzone&,
    base: u64,
    items: const UploadItem[:],
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let total_count = items.len;
    var uploading_count: i64 = 0;
    var done_count: i64 = 0;
    var error_count: i64 = 0;
    var total_bytes: u64 = 0;
    var transferred_bytes: u64 = 0;
    var recoverable = false;

    var idx: i64 = 0;
    while idx < items.len {
        let it = items[idx];
        total_bytes += it.size_bytes;
        if it.is_uploading() {
            uploading_count += 1;
            transferred_bytes += ((it.size_bytes as f64) * it.progress) as u64;
        } else if it.is_done() {
            done_count += 1;
            transferred_bytes += ((it.size_bytes as f64) * it.progress) as u64;
        } else {
            error_count += 1;
            if is_item_recoverable(dz, it) {
                recoverable = true;
            }
        }
        idx += 1;
    }

    var summary_el = kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0().flex_1();
    if uploading_count > 0 {
        let active_label = if zh {
            str("正在上传 ", uploading_count, " / ", total_count)
        } else {
            str("Uploading ", uploading_count, " of ", total_count)
        };
        let xfer_lbl = str(format_bytes(transferred_bytes), " ", kui::tr(ui, "of", "/"), " ", format_bytes(total_bytes));
        summary_el = summary_el
            .child(kui::pro_shimmer_text(ui, foot_shim_eid(base), active_label, p.text, p.strong, 12.0, 16.0))
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint).flex_none())
            .child(kui_ui::text_el(ui, xfer_lbl).text_size(12.0).text_color(p.muted).min_w_0().truncate());
    } else if error_count > 0 {
        let err_sum = if zh {
            str("已完成 ", done_count, " 个 · 失败 ", error_count, " 个")
        } else {
            str(done_count, " uploaded · ", error_count, " failed")
        };
        summary_el = summary_el
            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, p.amber))
            .child(kui_ui::text_el(ui, err_sum).text_size(12.0).text_color(p.ink).min_w_0().truncate());
    } else {
        let done_sum = if zh {
            str("全部 ", done_count, " 个文件已上传")
        } else {
            str("All ", done_count, " files uploaded")
        };
        summary_el = summary_el
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
            .child(kui_ui::text_el(ui, done_sum).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint).flex_none())
            .child(kui_ui::text_el(ui, format_bytes(total_bytes)).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    }

    var actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0);

    if recoverable {
        let retry_all_btn = build_tactile_btn(
            ui,
            foot_retry_all_eid(base),
            kui::tr(ui, "Retry failed", "全部重试"),
            6.0,
            p.accent_soft,
            p.blue.opacity(0.20),
            p.blue.opacity(0.32),
            p.blue.opacity(0.48),
            false,
            kui_ui::div(ui)
                .h(28.0)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Retry failed", "重试失败项"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.blue)
                        .whitespace_nowrap()
                ),
            p,
            rm,
        );
        actions = actions.child(retry_all_btn);
    }

    let clr_lbl = kui::tr(ui, "Clear", "清空");
    let clear_btn = build_tactile_btn(
        ui,
        foot_clear_eid(base),
        clr_lbl,
        7.0,
        p.card,
        p.chip_hover,
        p.line_strong,
        p.line_strong,
        false,
        kui_ui::div(ui)
            .h(28.0)
            .px_pad(9.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, clr_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            ),
        p,
        rm,
    );
    actions = actions.child(clear_btn);

    kui_ui::div(ui)
        .id_u64(footer_eid(base))
        .w_full()
        .h(44.0)
        .pl(if narrow { 12.0 } else { 16.0 })
        .pr(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(summary_el)
        .child(actions)
}

// --- Pre-Render Action Dispatch (Zero 1-Frame Stale Bugs) ---

fn handle_interactions(
    dz: Dropzone&,
    ui: kui_ui::Ui&,
    base: u64,
    specs: const QuickSampleSpec[:],
    rm: bool,
) {
    // 1. Update drop area hover state for fan-out animation
    let drop_hov = is_area_hovered(ui, drop_area_eid(base));
    if drop_hov != dz.area_hovered {
        dz.area_hovered = drop_hov;
        let target: f32 = if dz.drag_active { 1.0 } else if drop_hov { 0.48 } else { 0.0 };
        dz.fan_slide.duration(target, 0.28, rm);
    }

    // 2. Drop area click -> add next curated sample
    if ui.was_clicked(drop_area_eid(base)) {
        drop_next_sample(dz, rm);
    }

    // 3. Quick-add chips (+ PDF, + CSV, + PNG, + JSON)
    var qi: i64 = 0;
    while qi < specs.len {
        let sp = specs[qi];
        if ui.was_clicked(qadd_eid(base, sp.ext)) {
            add_file(dz, sp.fname, sp.size_bytes, false, rm);
        }
        qi += 1;
    }

    // 4. Preview drag toggle
    if ui.was_clicked(sim_drag_eid(base)) {
        set_drag_active(dz, !dz.drag_active, rm);
    }

    // 5. Empty state CTA ("Drop sample files")
    if dz.empty && ui.was_clicked(empty_drop_eid(base)) {
        dz.empty = false;
        seed_default_uploads(dz, kui_ui::now_secs());
    }

    // 6. Per-row Retry & Remove clicks (keyed by stable item.id)
    var retry_id: u8[..32] = [];
    var remove_id: u8[..32] = [];
    var idx: i64 = 0;
    while idx < dz.upload_items.len {
        let iid = dz.upload_items[idx].id;
        if retry_id.len == 0 && ui.was_clicked(retry_btn_eid(base, iid)) {
            retry_id = iid;
        }
        if remove_id.len == 0 && ui.was_clicked(remove_btn_eid(base, iid)) {
            remove_id = iid;
        }
        idx += 1;
    }
    if retry_id.len > 0 {
        retry_item(dz, retry_id, rm);
    }
    if remove_id.len > 0 {
        remove_item(dz, remove_id, rm);
    }

    // 7. Footer Retry failed & Clear buttons
    if ui.was_clicked(foot_retry_all_eid(base)) {
        retry_all_failed(dz, rm);
    }
    if ui.was_clicked(foot_clear_eid(base)) {
        clear_all(dz, rm);
    }
}

// --- Main Render Entrypoint ---

fn render(dz: Dropzone&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !dz.initialized {
        init_dropzone(dz, "dropzone");
    }
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(dz.id_str);

    // Measure own container bounds (`narrow < 420.0`, matching Rust Dropzone).
    let root_bw = ui.bounds_of(base).size.width;
    let card_bw = ui.bounds_of(card_eid(base)).size.width;
    if root_bw > 10.0 {
        dz.measured_width = root_bw;
    } else if card_bw > 10.0 {
        dz.measured_width = card_bw;
    }
    let eff_w: f32 = if root_bw > 10.0 || card_bw > 10.0 {
        dz.measured_width
    } else if ui.viewport_w > 10.0 {
        min(dz.measured_width, ui.viewport_w)
    } else {
        dz.measured_width
    };
    let narrow = eff_w < 420.0;

    if dz.loading {
        return build_loading_card(ui, base, p, rm);
    }

    let quick_specs: QuickSampleSpec[4] = [
        QuickSampleSpec { ext: "pdf", label: "+ PDF", fname: "Contract-Addendum.pdf", size_bytes: 2640000 },
        QuickSampleSpec { ext: "csv", label: "+ CSV", fname: "Usage-Export-Q4.csv", size_bytes: 4350000 },
        QuickSampleSpec { ext: "png", label: "+ PNG", fname: "Brand-Keynote.png", size_bytes: 3120000 },
        QuickSampleSpec { ext: "json", label: "+ JSON", fname: "Pipeline-Config.json", size_bytes: 1180000 },
    ];

    // Phase 1: Process ALL clicks/hover BEFORE advancing sims or building any visual node.
    handle_interactions(dz, ui, base, quick_specs, rm);

    // Phase 2: Advance upload simulation tracks, shakes, and enter/exit queues.
    advance_simulations(dz, ui, rm);

    let now = kui_ui::now_secs();

    // Phase 3: Sample fanning & drag slides (respects reduced motion with zero RAF burn).
    let fan_raw, fan_moving = dz.fan_slide.value(rm);
    let drag_raw, drag_moving = dz.drag_slide.value(rm);
    if !rm && (fan_moving || drag_moving) {
        ui.request_animation_frame();
    }
    let fan = max(0.0, min(1.2, fan_raw));
    let drag_amt = kui_ui::clamp01(drag_raw);

    let left_x: f32 = -13.0 - 15.0 * fan;
    let right_x: f32 = 13.0 + 15.0 * fan;
    let mid_y: f32 = -2.0 - 6.0 * fan;
    let side_y: f32 = 2.0 - 2.0 * fan;

    let upload_glyph_color = kui::pro_mix_color(
        kui::pro_mix_color(p.muted, p.ink, kui_ui::clamp01(fan * 1.6)),
        p.blue,
        drag_amt,
    );

    var center_sheet = kui_ui::div(ui)
        .absolute()
        .left(31.0)
        .top(6.0 + mid_y)
        .w(30.0)
        .h(36.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(kui::pro_mix_color(p.line_strong, p.blue, drag_amt))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Upload, 15.5, upload_glyph_color));
    if !p.dark {
        center_sheet = center_sheet.shadow(kui_ui::box_shadow(kgpui::black().opacity(0.05), kui_ui::point(0.0, 1.0), 2.0, 0.0));
    }

    let fanning_stack = kui_ui::div(ui)
        .w(92.0)
        .h(46.0)
        .mb(10.0)
        .relative()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(28.0 + left_x)
                .top(4.0 + side_y)
                .child(build_pdf_sheet_canvas(ui, p.dark))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(28.0 + right_x)
                .top(4.0 + side_y)
                .child(build_png_sheet_canvas(ui, p.dark))
        )
        .child(center_sheet);

    // Phase 4: Build 4-sided responsive dashed border using measured drop-area bounds.
    let drop_b = ui.bounds_of(drop_area_eid(base));
    let dashed_outline = build_dashed_outline(
        ui,
        drop_b.size.width,
        drop_b.size.height,
        dz.area_hovered,
        drag_amt,
        p,
    );

    let hint_str = format_hint_text(dz, ui);
    let base_area_bg = if dz.area_hovered { p.hover.opacity(0.6) } else { p.card };
    let area_bg = kui::pro_mix_color(base_area_bg, p.accent_soft, drag_amt);
    let pad_v: f32 = (if narrow { 18.0 } else { 22.0 }) + 2.0 * drag_amt;
    let pad_h: f32 = if narrow { 12.0 } else { 16.0 };

    let prompt_el = if dz.drag_active {
        kui_ui::text_el(ui, kui::tr(ui, "Release to drop files", "松开即可上传文件"))
            .text_size(13.0)
            .font_medium()
            .text_color(p.blue)
    } else {
        kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_center()
            .gap(4.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Drop files here or", "拖拽文件到此处或"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "browse", "点击浏览"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.blue)
            )
    };

    let drop_area = kui_ui::div(ui)
        .id_u64(drop_area_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(
            ui,
            "Drop files here or browse to add a sample upload",
            "拖拽文件到此处或点击浏览添加示例上传文件",
        ))
        .tab_index(0)
        .w_full()
        .py_pad(pad_v)
        .px_pad(pad_h)
        .relative()
        .top(-drag_amt)
        .rounded(10.0)
        .bg(area_bg)
        .overflow_hidden()
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .items_center()
        .justify_center()
        .child(dashed_outline)
        .child(fanning_stack)
        .child(prompt_el)
        .child(
            kui_ui::div(ui)
                .mt(2.0)
                .child(
                    kui_ui::text_el(ui, hint_str)
                        .text_size(12.0)
                        .text_color(p.muted)
                        .text_center()
                )
        );

    let quick_strip = build_quick_strip(ui, base, quick_specs, dz.drag_active, p, rm);

    // Phase 5: Upload queue (empty state strictly gated by `dz.empty == true`).
    let items_snap = dz.upload_items;
    let exiting_snap = dz.exiting_items;
    let rows_section = if dz.empty {
        build_empty_state(ui, base, p, rm)
    } else if items_snap.len == 0 && exiting_snap.len == 0 {
        kui_ui::div(ui)
    } else {
        build_upload_list(ui, dz, base, items_snap, exiting_snap, now, p, rm)
    };

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(520.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(8.0)
                .pb(6.0)
                .flex_col()
                .child(drop_area)
                .child(quick_strip)
                .child(rows_section)
        );

    if items_snap.len > 0 {
        card = card.child(build_footer(ui, dz, base, items_snap, narrow, p, rm));
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "File upload dropzone", "文件上传区域"))
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card);

    if dz.toast_msg.len > 0 && dz.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), dz.toast_timer, dz.toast_msg).overlay());
    }
    root
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: Dropzone[16] = [Dropzone {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("dropzone"); }
    buf48(str("dropzone-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let dz .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_dropzone(dz, sid);
    }
    dz.render(ui)
}
