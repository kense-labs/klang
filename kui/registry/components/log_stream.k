// LogStream — Multi-source filterable log explorer with search, severity chips,
// follow-tail switch, and structured detail view.
// 1:1 source-level pure-K port of KUI registry/src/components/log_stream.rs
// and apps/story/src/extra_story/observability.rs.

namespace kui_log_stream;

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
import primitives.glyph;
import components.switch;

const MAX_SOURCES: i64 = 16;
const MAX_ENTRIES: i64 = 32;
const MAX_FIELDS: i64 = 16;
const MAX_EVENTS: i64 = 16;
const CARET_BLINK_SECS: f64 = 0.53;
const MOBILE_BREAKPOINT: f32 = 560.0;

// --- Buffer & String Helpers ---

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

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\r' || b == '\n'
}

fn trim_ascii(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn lower_ascii(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
}

fn slice_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var i: i64 = 0;
    while i < a.len {
        if a[i] != b[i] { return false; }
        i += 1;
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    var i: i64 = 0;
    while i < limit {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) {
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

// --- Public Domain Types (1:1 Rust Parity) ---

enum LogLevel {
    Debug,
    Info,
    Warn,
    Error,
}

enum LevelFilter {
    All,
    Only { level: LogLevel },
}

fn level_tag(lvl: LogLevel) -> const u8[:] {
    match lvl {
        Debug => "DEBUG",
        Info => "INFO",
        Warn => "WARN",
        Error => "ERROR",
    }
}

fn tag(lvl: LogLevel) -> const u8[:] {
    level_tag(lvl)
}

fn level_color(lvl: LogLevel) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match lvl {
        Error => c.danger,
        Warn => c.warning,
        Info => c.accent,
        Debug => c.text_muted,
    }
}

struct LogSource {
    id: u8[..48] = [],
    label: u8[..64] = [],
    layer: u8[..48] = [],
    count: i64 = 0,
    bytes: u64 = 0,
}

fn log_source_new(id: const u8[:], label: const u8[:], layer: const u8[:]) -> LogSource {
    LogSource {
        id: buf48(id),
        label: buf64(label),
        layer: buf48(layer),
        count: 0,
        bytes: 0,
    }
}

fn with_count(src: LogSource, count: i64) -> LogSource {
    var out = src;
    out.count = count;
    out
}

fn with_bytes(src: LogSource, bytes: u64) -> LogSource {
    var out = src;
    out.bytes = bytes;
    out
}

struct LogField {
    key: u8[..48] = [],
    value: u8[..96] = [],
}

struct LogEntry {
    id: u8[..48] = [],
    timestamp: u8[..24] = [],
    level: LogLevel = LogLevel.Info,
    source: u8[..48] = [],
    has_tag: bool = false,
    tag: u8[..32] = [],
    message: u8[..256] = [],
    fields: LogField[..16] = [],
}

fn log_entry_new(
    id: const u8[:],
    timestamp: const u8[:],
    level: LogLevel,
    source: const u8[:],
    message: const u8[:],
) -> LogEntry {
    LogEntry {
        id: buf48(id),
        timestamp: buf24(timestamp),
        level: level,
        source: buf48(source),
        has_tag: false,
        tag: [],
        message: buf256(message),
        fields: [],
    }
}

fn with_tag(entry: LogEntry, tag_str: const u8[:]) -> LogEntry {
    var out = entry;
    out.has_tag = true;
    out.tag = buf32(tag_str);
    out
}

fn with_field(entry: LogEntry, field_key: const u8[:], field_val: const u8[:]) -> LogEntry {
    var out = entry;
    if out.fields.len < MAX_FIELDS {
        out.fields.push(LogField {
            key: buf48(field_key),
            value: buf96(field_val),
        });
    }
    out
}

struct LogEntrySelected {
    id: u8[..48] = [],
}

// --- ElementId Helpers ---

fn search_wrap_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "search-wrap")
}

fn query_editor_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "query")
}

fn follow_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-follow"))
}

fn level_chip_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "lvl"), idx)
}

fn source_sidebar_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "sources")
}

fn source_all_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "src-all")
}

fn source_item_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "src"), idx)
}

fn rows_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "rows")
}

fn row_eid(base: u64, entry_id: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, "row"), entry_id)
}

fn entry_row_eid(base: u64, entry_id: const u8[:], fallback_idx: i64) -> u64 {
    if entry_id.len > 0 { return row_eid(base, entry_id); }
    kui_ui::eid_index(kui_ui::eid_child(base, "row-idx"), fallback_idx)
}

fn detail_pane_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "detail")
}

fn detail_close_eid(base: u64) -> u64 {
    kui_ui::eid_child(base, "detail-close")
}

// --- Byte Formatting (IEEE round-to-nearest-even matching Rust `{:.1}`) ---

fn round_tenths(val: f64) -> i64 {
    let scaled = val * 10.0;
    let fl = floor(scaled);
    let frac = scaled - fl;
    var n = fl as i64;
    if frac > 0.5 {
        n += 1;
    } else if frac == 0.5 && (n % 2 != 0) {
        n += 1;
    }
    n
}

fn format_bytes(bytes: u64) -> u8[..24] {
    var out: u8[..24] = [];
    if bytes >= 1024 * 1024 {
        let tenths = round_tenths(bytes / (1024.0 * 1024.0));
        format(out, tenths / 10, ".", tenths % 10, " MB");
    } else if bytes >= 1024 {
        let tenths = round_tenths(bytes / 1024.0);
        format(out, tenths / 10, ".", tenths % 10, " KB");
    } else {
        format(out, bytes, " B");
    }
    out
}

// --- LogStream Struct & Public API ---

struct LogStream {
    id_buf: u8[..64] = [],
    title_buf: u8[..96] = [],
    title_zh_buf: u8[..96] = [],
    sources: LogSource[..16] = [],
    entries: LogEntry[..32] = [],
    query_editor: kui::Editor = kui::Editor { id: 0, .. },
    query: u8[..256] = [],
    follow_tail: bool = true,
    has_level_filter: bool = false,
    level_filter: LogLevel = LogLevel.Info,
    source_filter: u8[..48] = [],
    selected_entry: u8[..48] = [],
    events: LogEntrySelected[..16] = [],
    last_selected_event: LogEntrySelected = LogEntrySelected {},
    has_last_event: bool = false,
    caret_was_focused: bool = false,
    caret_blink_start: f64 = 0.0,
}

fn make_query_editor(id_str: const u8[:]) -> kui::Editor {
    let base = kui_ui::eid_hash(id_str);
    var ed = kui::editor_new(id_str, kui::InputMode.Search, "Filter by keyword or source…");
    ed.id = query_editor_eid(base);
    ed
}

fn copy_sources(dst: LogSource[..16]&, src_items: const LogSource[:]) {
    dst.resize(0);
    let n = min(src_items.len, MAX_SOURCES);
    var i: i64 = 0;
    while i < n {
        dst.push(src_items[i]);
        i += 1;
    }
}

fn copy_entries(dst: LogEntry[..32]&, entry_items: const LogEntry[:]) {
    dst.resize(0);
    let n = min(entry_items.len, MAX_ENTRIES);
    var i: i64 = 0;
    while i < n {
        dst.push(entry_items[i]);
        i += 1;
    }
}

fn new(id_str: const u8[:], title: const u8[:], entries: const LogEntry[:]) -> LogStream {
    var ls = LogStream {
        id_buf: buf64(id_str),
        title_buf: buf96(title),
        title_zh_buf: [],
        sources: [],
        entries: [],
        query_editor: make_query_editor(id_str),
        query: [],
        follow_tail: true,
        has_level_filter: false,
        level_filter: LogLevel.Info,
        source_filter: [],
        selected_entry: [],
        events: [],
        last_selected_event: LogEntrySelected {},
        has_last_event: false,
        caret_was_focused: false,
        caret_blink_start: 0.0,
    };
    copy_entries(ls.entries, entries);
    ls
}

fn new(id_str: const u8[:], title: const u8[:]) -> LogStream {
    var empty: LogEntry[..1] = [];
    new(id_str, title, empty)
}

fn with_sources(ls: LogStream, sources: const LogSource[:]) -> LogStream {
    var out = ls;
    copy_sources(out.sources, sources);
    out
}

fn with_title_zh(ls: LogStream, title_zh: const u8[:]) -> LogStream {
    var out = ls;
    out.title_zh_buf = buf96(title_zh);
    out
}

fn set_entries(ls: LogStream&, entries: const LogEntry[:]) {
    copy_entries(ls.entries, entries);
}

fn push_entry(ls: LogStream&, entry: LogEntry) {
    if ls.entries.len < MAX_ENTRIES {
        ls.entries.push(entry);
    }
}

fn set_sources(ls: LogStream&, sources: const LogSource[:]) {
    copy_sources(ls.sources, sources);
}

fn set_level_filter(ls: LogStream&, filter: LevelFilter) {
    match filter {
        All => {
            ls.has_level_filter = false;
        },
        Only o => {
            ls.has_level_filter = true;
            ls.level_filter = o.level;
        },
    }
}

fn set_level_filter(ls: LogStream&, level: LogLevel) {
    ls.has_level_filter = true;
    ls.level_filter = level;
}

fn clear_level_filter(ls: LogStream&) {
    ls.has_level_filter = false;
}

fn set_source_filter(ls: LogStream&, source_id: const u8[:]) {
    ls.source_filter = buf48(source_id);
}

fn set_query(ls: LogStream&, query: const u8[:]) {
    ls.query = buf256(query);
    ls.query_editor.set_text(ls.query);
}

fn query_text(ls: const LogStream&) -> const u8[:] {
    ls.query
}

fn select_entry(ls: LogStream&, entry_id: const u8[:]) {
    ls.selected_entry = buf48(entry_id);
    if ls.selected_entry.len > 0 {
        let ev = LogEntrySelected { id: ls.selected_entry };
        ls.last_selected_event = ev;
        ls.has_last_event = true;
        if ls.events.len < MAX_EVENTS {
            ls.events.push(ev);
        }
    }
}

fn clear_selection(ls: LogStream&) {
    ls.selected_entry.resize(0);
}

fn selected_entry_id(ls: const LogStream&) -> const u8[:] {
    ls.selected_entry
}

fn is_follow_tail(ls: const LogStream&) -> bool {
    ls.follow_tail
}

fn set_follow_tail(ls: LogStream&, follow: bool) {
    ls.follow_tail = follow;
}

// --- Filtering Helpers (Slice-Based for libtcc -O2 Safety) ---

fn entry_matches_filters(
    entry: const LogEntry&,
    has_level_filter: bool,
    level_filter: LogLevel,
    source_filter: const u8[:],
    trimmed_query: const u8[:],
) -> bool {
    if has_level_filter && entry.level != level_filter {
        return false;
    }
    if source_filter.len > 0 && !slice_eq(entry.source, source_filter) {
        return false;
    }
    if trimmed_query.len > 0 {
        let match_msg = contains_ci(entry.message, trimmed_query);
        let match_src = contains_ci(entry.source, trimmed_query);
        let match_tag = entry.has_tag && entry.tag.len > 0 && contains_ci(entry.tag, trimmed_query);
        if !match_msg && !match_src && !match_tag {
            return false;
        }
    }
    true
}

fn collect_filtered_indices(
    entries: const LogEntry[:],
    has_level_filter: bool,
    level_filter: LogLevel,
    source_filter: const u8[:],
    raw_query: const u8[:],
) -> i64[..32] {
    var matched: i64[..32] = [];
    let q = trim_ascii(raw_query);
    var i: i64 = 0;
    while i < entries.len {
        if entry_matches_filters(entries[i], has_level_filter, level_filter, source_filter, q) {
            matched.push(i);
        }
        i += 1;
    }
    matched
}

fn filtered_indices(ls: const LogStream&) -> i64[..32] {
    collect_filtered_indices(
        ls.entries,
        ls.has_level_filter,
        ls.level_filter,
        ls.source_filter,
        ls.query,
    )
}

fn filtered_count(ls: const LogStream&) -> i64 {
    let matched = filtered_indices(ls);
    matched.len
}

fn find_entry_index(entries: const LogEntry[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var i: i64 = 0;
    while i < entries.len {
        if slice_eq(entries[i].id, target_id) { return i; }
        i += 1;
    }
    -1
}

// --- Interaction Dispatch Helpers (Run Before Building Dependent UI) ---

fn poll_level_clicks(ls: LogStream&, ui: const kui_ui::Ui&, base: u64) {
    var i: i64 = 0;
    while i < 5 {
        let lid = level_chip_eid(base, i);
        if ui.was_clicked(lid) {
            if i == 0 {
                ls.clear_level_filter();
            } else if i == 1 {
                ls.set_level_filter(LogLevel.Error);
            } else if i == 2 {
                ls.set_level_filter(LogLevel.Warn);
            } else if i == 3 {
                ls.set_level_filter(LogLevel.Info);
            } else {
                ls.set_level_filter(LogLevel.Debug);
            }
        }
        i += 1;
    }
}

fn poll_source_clicks(
    sources: const LogSource[:],
    ui: const kui_ui::Ui&,
    base: u64,
    active_source: u8[..48]&,
) {
    if sources.len == 0 { return; }
    if ui.was_clicked(source_all_eid(base)) {
        active_source.resize(0);
    }
    var i: i64 = 0;
    while i < sources.len {
        let sid = source_item_eid(base, i);
        if ui.was_clicked(sid) {
            active_source = sources[i].id;
        }
        i += 1;
    }
}

fn find_clicked_row_index(entries: const LogEntry[:], ui: const kui_ui::Ui&, base: u64) -> i64 {
    var i: i64 = 0;
    while i < entries.len {
        let rid = entry_row_eid(base, entries[i].id, i);
        if ui.was_clicked(rid) {
            return i;
        }
        i += 1;
    }
    -1
}

// --- Loop-Bearing UI Builder Helpers (Dynamic Slices for libtcc -O2 Safety) ---

fn level_chip_active(idx: i64, has_level: bool, active_level: LogLevel) -> bool {
    if idx == 0 { return !has_level; }
    if !has_level { return false; }
    if idx == 1 { return active_level == LogLevel.Error; }
    if idx == 2 { return active_level == LogLevel.Warn; }
    if idx == 3 { return active_level == LogLevel.Info; }
    active_level == LogLevel.Debug
}

fn build_level_bar(
    ui: kui_ui::Ui&,
    base: u64,
    has_level: bool,
    active_level: LogLevel,
    compact: bool,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let r = kui::surface_radius();
    let all_lbl = kui::tr(ui, "All", "全部");
    var bar = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if compact { bar = bar.flex_wrap(); }

    var i: i64 = 0;
    while i < 5 {
        let lbl: const u8[:] = if i == 0 {
            all_lbl
        } else if i == 1 {
            "ERROR"
        } else if i == 2 {
            "WARN"
        } else if i == 3 {
            "INFO"
        } else {
            "DEBUG"
        };
        let active = level_chip_active(i, has_level, active_level);
        bar = bar.child(
            kui_ui::div(ui)
                .id_u64(level_chip_eid(base, i))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .cursor_pointer()
                .flex_none()
                .px_pad(8.0)
                .py_pad(4.0)
                .rounded(r)
                .border_1()
                .border_color(if active { c.accent } else { c.border })
                .bg(if active { c.accent } else { c.surface })
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(if active { c.accent_foreground } else { c.text_secondary })
                        .whitespace_nowrap()
                )
        );
        i += 1;
    }
    bar
}

fn build_source_sidebar(
    ui: kui_ui::Ui&,
    base: u64,
    sources: const LogSource[:],
    total_entries: i64,
    active_source: const u8[:],
    compact: bool,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let r = kui::surface_radius();
    let all_active = active_source.len == 0;

    var list = kui_ui::div(ui)
        .id_u64(source_sidebar_eid(base))
        .flex_none()
        .flex_col()
        .gap(4.0);
    list = if compact { list.w_full() } else { list.w(192.0) };

    list = list.child(
        kui_ui::div(ui)
            .id_u64(source_all_eid(base))
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full()
            .cursor_pointer()
            .px_pad(8.0)
            .py_pad(6.0)
            .rounded(r)
            .border_1()
            .border_color(if all_active { c.accent } else { c.border })
            .bg(if all_active { c.accent_subtle } else { c.surface })
            .flex_row()
            .items_center()
            .justify_between()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "All sources", "全部来源"))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(c.foreground)
            )
            .child(
                kui_ui::text_el(ui, str(total_entries))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(c.foreground)
            )
    );

    var i: i64 = 0;
    while i < sources.len {
        let src = sources[i];
        let active = active_source.len > 0 && slice_eq(active_source, src.id);
        let bytes_str = format_bytes(src.bytes);
        list = list.child(
            kui_ui::div(ui)
                .id_u64(source_item_eid(base, i))
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .cursor_pointer()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(r)
                .border_1()
                .border_color(if active { c.accent } else { c.border })
                .bg(if active { c.accent_subtle } else { c.surface })
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(
                            kui_ui::text_el(ui, src.label)
                                .text_size(12.0)
                                .font_medium()
                                .text_color(c.foreground)
                        )
                        .child(
                            kui_ui::text_el(ui, str(src.count))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(c.foreground)
                        )
                )
                .child(
                    kui_ui::text_el(ui, str(src.layer, " · ", bytes_str))
                        .text_size(10.0)
                        .text_color(c.text_muted)
                )
        );
        i += 1;
    }
    list
}

fn build_log_rows(
    ui: kui_ui::Ui&,
    base: u64,
    entries: const LogEntry[:],
    matched: const i64[:],
    selected_id: const u8[:],
    compact: bool,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let r = kui::surface_radius();

    var rows = kui_ui::div(ui)
        .id_u64(rows_eid(base))
        .flex_col()
        .gap(2.0)
        .p(10.0)
        .rounded(r)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .overflow_y_scroll()
        .min_h(240.0)
        .max_h(360.0);
    rows = if compact {
        rows.w_full().min_w(0.0)
    } else {
        rows.flex_1().min_w(320.0)
    };

    if matched.len == 0 {
        return rows.child(
            kui_ui::div(ui)
                .p(16.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No matching log entries.", "暂无匹配日志。"))
                        .text_size(12.0)
                        .text_color(c.text_muted)
                )
        );
    }

    var mi: i64 = 0;
    while mi < matched.len {
        let ei = matched[mi];
        let entry = entries[ei];
        let rid = entry_row_eid(base, entry.id, ei);
        let is_sel = selected_id.len > 0 && slice_eq(selected_id, entry.id);
        let lc = level_color(entry.level);

        var row_el = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.ListBoxOption)
            .selected(is_sel)
            .tab_index(0)
            .cursor_pointer()
            .w_full()
            .px_pad(8.0)
            .py_pad(3.0)
            .rounded(4.0)
            .bg(if is_sel { c.accent_subtle } else { kgpui::transparent_black() })
            .hover_bg(c.surface)
            .flex_row()
            .items_start()
            .gap(8.0);
        if compact { row_el = row_el.flex_wrap(); }

        row_el = row_el
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .w(72.0)
                    .child(
                        kui_ui::text_el(ui, entry.timestamp)
                            .text_size(12.0)
                            .text_color(c.text_muted)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .w(42.0)
                    .child(
                        kui_ui::text_el(ui, level_tag(entry.level))
                            .text_size(12.0)
                            .font_medium()
                            .text_color(lc)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .w(if compact { 76.0 } else { 96.0 })
                    .overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, entry.source)
                            .w_full()
                            .text_size(12.0)
                            .text_color(c.text_secondary)
                            .truncate()
                    )
            );

        if entry.has_tag && entry.tag.len > 0 {
            row_el = row_el.child(
                kui_ui::div(ui)
                    .flex_none()
                    .px_pad(6.0)
                    .py_pad(1.0)
                    .rounded(4.0)
                    .bg(c.surface)
                    .border_1()
                    .border_color(c.border)
                    .child(
                        kui_ui::text_el(ui, entry.tag)
                            .text_size(10.0)
                            .text_color(c.text_secondary)
                            .whitespace_nowrap()
                    )
            );
        }

        var msg_wrap = kui_ui::div(ui).min_w(0.0);
        msg_wrap = if compact { msg_wrap.w_full() } else { msg_wrap.flex_1() };
        row_el = row_el.child(
            msg_wrap.child(
                kui_ui::text_el(ui, entry.message)
                    .w_full()
                    .text_size(12.0)
                    .text_color(c.foreground)
            )
        );

        rows = rows.child(row_el);
        mi += 1;
    }
    rows
}

fn build_detail_fields(ui: kui_ui::Ui&, fields: const LogField[:]) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    var fields_col = kui_ui::div(ui).w_full().flex_col().gap(4.0);
    var fi: i64 = 0;
    while fi < fields.len {
        let fld = fields[fi];
        fields_col = fields_col.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, fld.key)
                        .text_size(11.0)
                        .text_color(c.text_secondary)
                )
                .child(
                    kui_ui::text_el(ui, fld.value)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(c.foreground)
                )
        );
        fi += 1;
    }
    fields_col
}

fn build_detail_pane(
    ui: kui_ui::Ui&,
    base: u64,
    entry: const LogEntry&,
    compact: bool,
) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let r = kui::surface_radius();
    let fields_col = build_detail_fields(ui, entry.fields);

    var pane = kui_ui::div(ui)
        .id_u64(detail_pane_eid(base))
        .flex_none()
        .p(12.0)
        .rounded(r)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .flex_col()
        .gap(8.0);
    pane = if compact { pane.w_full() } else { pane.w(240.0) };

    pane
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Entry details", "日志详情"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(c.foreground)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(detail_close_eid(base))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Close entry details", "关闭日志详情"))
                        .tab_index(0)
                        .w(20.0)
                        .h(20.0)
                        .rounded(4.0)
                        .hover_bg(c.surface)
                        .cursor_pointer()
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 12.0, c.text_muted))
                )
        )
        .child(
            kui_ui::text_el(
                ui,
                str(entry.timestamp, " · ", level_tag(entry.level), " · ", entry.source),
            )
                .text_size(11.0)
                .text_color(c.text_secondary)
        )
        .child(
            kui_ui::text_el(ui, entry.message)
                .w_full()
                .text_size(12.0)
                .text_color(c.foreground)
        )
        .child(fields_col)
}

// --- Main Render ---

fn render(ls: LogStream&, ui: kui_ui::Ui&) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = ui.reduced_motion || kui::disabled_motion();
    let compact = ui.viewport_w < MOBILE_BREAKPOINT;

    // Ensure id & editor id are always valid even on default-constructed structs.
    let id_slice: const u8[:] = if ls.id_buf.len > 0 { ls.id_buf } else { "log-stream" };
    let base = kui_ui::eid_hash(id_slice);
    if ls.query_editor.id == 0 {
        ls.query_editor = make_query_editor(id_slice);
        if ls.query.len > 0 {
            ls.query_editor.set_text(ls.query);
        }
    }

    // Reset per-frame transient events.
    ls.events.resize(0);

    // 1. Handle search focus & editor keyboard/text input BEFORE filtering.
    let search_wrap_id = search_wrap_eid(base);
    if ui.was_clicked(search_wrap_id) {
        ui.set_focus(ls.query_editor.id);
    }
    let placeholder = kui::tr(ui, "Filter by keyword or source…", "按关键词或来源筛选…");
    ls.query_editor.placeholder = placeholder;
    let qev = ls.query_editor.handle_input(ui);
    if qev == kui::EditEvent.Cancelled {
        ls.query_editor.set_text("");
    }
    ls.query = buf256(ls.query_editor.text_value());

    // 2. Handle filter chip clicks & source sidebar clicks BEFORE filtering.
    poll_level_clicks(ls, ui, base);
    poll_source_clicks(ls.sources, ui, base, ls.source_filter);

    // 3. Handle detail close & row selection clicks BEFORE building rows & detail pane.
    if ui.was_clicked(detail_close_eid(base)) {
        ls.clear_selection();
    }
    let clicked_row_idx = find_clicked_row_index(ls.entries, ui, base);
    if clicked_row_idx >= 0 {
        let clicked_id = ls.entries[clicked_row_idx].id;
        if ls.selected_entry.len > 0 && slice_eq(ls.selected_entry, clicked_id) {
            ls.clear_selection();
        } else {
            ls.select_entry(clicked_id);
        }
    }

    // 4. Official `components.switch` (42x24 capsule, spring slide + stretch + tint).
    let follow_id = str(id_slice, "-follow");
    var follow_sw = kui_switch::new(
        follow_id,
        kui::tr(ui, "Follow tail", "跟随末尾"),
        ls.follow_tail,
    );
    let prev_theme_rm = kui::theme_global().reduced_motion;
    if ui.reduced_motion && !prev_theme_rm {
        kui::theme_global_mut().reduced_motion = true;
    }
    let follow_el, follow_changed = follow_sw.render(ui);
    if ui.reduced_motion && !prev_theme_rm {
        kui::theme_global_mut().reduced_motion = prev_theme_rm;
    }
    if follow_changed {
        ls.follow_tail = follow_sw.is_checked();
    }

    // 5. Compute filtered entries & resolved selection after ALL interactions.
    let matched = filtered_indices(ls);
    let sel_idx = find_entry_index(ls.entries, ls.selected_entry);

    // 6. Real search box via `kui::input_line` (no extra leading icon, real caret blink,
    //    selection highlight, horizontal scroll).
    let q_focused = ui.is_focused(ls.query_editor.id);
    if q_focused && (!ls.caret_was_focused || qev == kui::EditEvent.Changed) {
        ls.caret_blink_start = kui_ui::now_secs();
    }
    ls.caret_was_focused = q_focused;

    let input_el = kui::input_line(
        ui,
        ls.query_editor,
        placeholder,
        12.0,
        20.0,
        c.foreground,
        c.text_muted,
        c.accent.opacity(0.22),
    )
        .aria_label(kui::tr(ui, "Search logs", "搜索日志"));

    if q_focused && !ls.query_editor.select_all && !ls.query_editor.disabled && !rm {
        let elapsed = max(0.0, kui_ui::now_secs() - ls.caret_blink_start);
        let phase = (floor(elapsed / CARET_BLINK_SECS) as i64) % 2;
        if phase != 0 {
            let caret_idx = ui.nodes[input_el.idx].last_child;
            if caret_idx >= 0 {
                ui.nodes[caret_idx].style.opacity = 0.0;
            }
        }
        ui.request_animation_frame();
    }

    let search_w = if compact {
        min(260.0, max(160.0, ui.viewport_w - 84.0))
    } else {
        260.0
    };
    let q_box = kui_ui::div(ui)
        .id_u64(search_wrap_id)
        .w(search_w)
        .px_pad(8.0)
        .py_pad(4.0)
        .rounded(r)
        .border_1()
        .border_color(if q_focused { c.focus_outline } else { c.border })
        .bg(c.surface)
        .flex_row()
        .items_center()
        .child(input_el);

    // 7. Build level bar, optional source sidebar, rows list, and optional detail pane.
    let level_bar = build_level_bar(ui, base, ls.has_level_filter, ls.level_filter, compact);
    let rows = build_log_rows(ui, base, ls.entries, matched, ls.selected_entry, compact);

    var split = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_start()
        .gap(12.0);
    if ls.sources.len > 0 {
        split = split.child(build_source_sidebar(
            ui,
            base,
            ls.sources,
            ls.entries.len,
            ls.source_filter,
            compact,
        ));
    }
    split = split.child(rows);
    if sel_idx >= 0 && sel_idx < ls.entries.len {
        split = split.child(build_detail_pane(ui, base, ls.entries[sel_idx], compact));
    }

    let title_disp: const u8[:] = if ls.title_zh_buf.len > 0 {
        kui::tr(ui, ls.title_buf, ls.title_zh_buf)
    } else {
        ls.title_buf
    };
    let hdr_title = str(title_disp, " (", matched.len, "/", ls.entries.len, ")");

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(940.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .rounded(r)
        .p(16.0)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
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
                        .child(kui::glyph_icon(ui, kui::Glyph.FileText, 15.0, c.foreground))
                        .child(
                            kui_ui::text_el(ui, hdr_title)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(c.foreground)
                        )
                )
                .child(follow_el)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(q_box)
                .child(level_bar)
        )
        .child(split)
}

// --- Demo Data & Session-Isolated Preview (1:1 Rust observability.rs) ---

fn default_demo_sources() -> LogSource[..16] {
    var out: LogSource[..16] = [];
    out.push(log_source_new("gateway", "gateway", "edge").with_count(2).with_bytes(1420));
    out.push(log_source_new("worker", "worker", "runtime").with_count(2).with_bytes(3840));
    out.push(log_source_new("storage", "storage", "data").with_count(1).with_bytes(890));
    out
}

fn default_demo_entries() -> LogEntry[..32] {
    var out: LogEntry[..32] = [];
    out.push(
        log_entry_new(
            "e1",
            "10:15:01.120",
            LogLevel.Info,
            "gateway",
            "accepted session from 127.0.0.1",
        )
            .with_tag("http")
            .with_field("status", "200")
            .with_field("latency", "4.2ms")
    );
    out.push(
        log_entry_new(
            "e2",
            "10:15:01.410",
            LogLevel.Debug,
            "worker",
            "loaded workspace config in 12ms",
        )
            .with_tag("init")
            .with_field("pid", "4821")
    );
    out.push(
        log_entry_new(
            "e3",
            "10:15:02.005",
            LogLevel.Warn,
            "worker",
            "slow query threshold exceeded (86ms)",
        )
            .with_tag("query")
            .with_field("duration_ms", "86")
    );
    out.push(
        log_entry_new(
            "e4",
            "10:15:02.640",
            LogLevel.Error,
            "storage",
            "retryable lock timeout on index flush",
        )
            .with_tag("wal")
            .with_field("attempt", "2")
    );
    out.push(
        log_entry_new(
            "e5",
            "10:15:02.910",
            LogLevel.Info,
            "gateway",
            "health check passed",
        )
            .with_tag("probe")
            .with_field("status", "200")
    );
    out
}

fn init_demo_log_stream(ls: LogStream&) {
    ls.id_buf = buf64("story-log-stream");
    ls.title_buf = buf96("Live logs");
    ls.title_zh_buf = buf96("实时日志");
    ls.query_editor = make_query_editor("story-log-stream");
    ls.query.resize(0);
    ls.follow_tail = true;
    ls.has_level_filter = false;
    ls.level_filter = LogLevel.Info;
    ls.source_filter.resize(0);
    ls.selected_entry.resize(0);
    ls.events.resize(0);
    ls.has_last_event = false;
    ls.caret_was_focused = false;
    ls.caret_blink_start = 0.0;
    let demo_sources = default_demo_sources();
    let demo_entries = default_demo_entries();
    copy_sources(ls.sources, demo_sources);
    copy_entries(ls.entries, demo_entries);
}

var previews: LogStream[16] = [LogStream { .. }; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let ls .= previews[slot];
    if kui_ui::begin_demo(ui, "log-stream:preview") {
        init_demo_log_stream(ls);
    }
    kui_ui::div(ui)
        .w_full()
        .p(24.0)
        .flex_row()
        .justify_center()
        .child(ls.render(ui))
}
