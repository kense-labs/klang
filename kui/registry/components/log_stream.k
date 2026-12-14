// LogStream — Multi-source filterable log explorer with search, severity chips, follow-tail switch, and structured detail pane.
// Source-to-source pure-K translation of KUI registry/src/components/log_stream.rs and apps/story/src/extra_story/observability.rs.

namespace kui_log_stream;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;
import components.pro_chrome;

enum LogLevel {
    Debug,
    Info,
    Warn,
    Error,
}

struct LogSource {
    id: const u8[:],
    label: const u8[:],
    layer: const u8[:],
    count: i64 = 0,
    bytes: i64 = 0,
}

struct LogEntry {
    id: const u8[:],
    timestamp: const u8[:],
    level: LogLevel = LogLevel.Info,
    source: const u8[:],
    tag: const u8[:] = "",
    message: const u8[:],
    field0_k: const u8[:] = "",
    field0_v: const u8[:] = "",
    field1_k: const u8[:] = "",
    field1_v: const u8[:] = "",
}

struct LogEntrySelected {
    id: const u8[:] = "",
}

struct LogStream {
    id_str: const u8[:],
    title_en: const u8[:] = "Live logs",
    title_zh: const u8[:] = "实时日志",
    sources: LogSource[..8] = [],
    entries: LogEntry[..16] = [],
    query_editor: kui::Editor = kui::Editor { id: 0, .. },
    follow_tail: bool = true,
    level_filter: i64 = -1, // -1 All, 0 Error, 1 Warn, 2 Info, 3 Debug
    source_filter: i64 = -1, // -1 All, 0..sources.len-1
    selected_entry: i64 = 0,
}

fn level_tag(l: LogLevel) -> const u8[:] {
    match l {
        Debug => "DEBUG",
        Info => "INFO",
        Warn => "WARN",
        Error => "ERROR",
    }
}

fn level_color(l: LogLevel) -> kgpui::Hsla {
    let c = kui::theme_global().tokens.colors;
    match l {
        Error => c.danger,
        Warn => c.warning,
        Info => c.accent,
        Debug => c.text_muted,
    }
}

fn format_bytes(bytes: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if bytes >= 1024 * 1024 {
        let t = (bytes * 10) / (1024 * 1024);
        format(out, t / 10, ".", t % 10, " MB");
    } else if bytes >= 1024 {
        let t = (bytes * 10) / 1024;
        format(out, t / 10, ".", t % 10, " KB");
    } else {
        format(out, bytes, " B");
    }
    out
}

fn lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn level_matches(entry_lvl: LogLevel, filter_code: i64) -> bool {
    if filter_code < 0 { return true; }
    if filter_code == 0 { return entry_lvl == LogLevel.Error; }
    if filter_code == 1 { return entry_lvl == LogLevel.Warn; }
    if filter_code == 2 { return entry_lvl == LogLevel.Info; }
    entry_lvl == LogLevel.Debug
}

fn render(ls: LogStream&, ui: kui_ui::Ui&) -> kui_ui::El {
    let c = kui::theme_global().tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(ls.id_str);
    let src_all_id = kui_ui::eid_child(base, "src-all");

    ls.query_editor.placeholder = kui::tr(ui, "Filter by keyword or source…", "按关键词或来源筛选…");
    let qev = ls.query_editor.handle_input(ui);
    if qev == kui::EditEvent.Cancelled {
        ls.query_editor.set_text("");
    }
    let q = ls.query_editor.text_value();

    // Level filter clicks
    for i in 0..5 {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "lvl"), i);
        if ui.was_clicked(lid) {
            ls.level_filter = i - 1;
        }
    }

    // Source filter clicks
    if ui.was_clicked(src_all_id) { ls.source_filter = -1; }
    for i in 0..ls.sources.len {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "src"), i);
        if ui.was_clicked(sid) {
            ls.source_filter = i;
        }
    }

    // Filter entries
    var matched: i64[..16] = [];
    for i in 0..ls.entries.len {
        let e = ls.entries[i];
        if !level_matches(e.level, ls.level_filter) { continue; }
        if ls.source_filter >= 0 && ls.source_filter < ls.sources.len {
            if e.source != ls.sources[ls.source_filter].id { continue; }
        }
        if q.len > 0 {
            if !contains_ci(e.message, q) && !contains_ci(e.source, q) && !contains_ci(e.tag, q) {
                continue;
            }
        }
        matched.push(i);
    }

    // Row selection clicks
    for mi in 0..matched.len {
        let ei = matched[mi];
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "row"), ei);
        if ui.was_clicked(rid) {
            ls.selected_entry = ei;
        }
    }

    // Follow tail switch
    let follow_el, _ = kui::pro_switch(ui, str(ls.id_str, "-follow"), ls.follow_tail, kui::tr(ui, "Follow tail", "跟随末尾"));

    // Level filter bar
    let lvl_lbls: const u8[:][5] = [kui::tr(ui, "All", "全部"), "ERROR", "WARN", "INFO", "DEBUG"];
    var level_bar = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(4.0);
    for i in 0..5 {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "lvl"), i);
        let active = ls.level_filter == (i - 1);
        level_bar = level_bar.child(
            kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(8.0)
                .rounded(r)
                .border_1()
                .border_color(if active { c.accent } else { c.border })
                .bg(if active { c.accent } else { c.surface })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, lvl_lbls[i]).text_size(11.0).font_medium().text_color(if active { c.accent_foreground } else { c.text_secondary }).whitespace_nowrap())
        );
    }

    // Source sidebar
    var sidebar = kui_ui::div(ui)
        .w(172.0)
        .flex_none()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(src_all_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(r)
                .border_1()
                .border_color(if ls.source_filter < 0 { c.accent } else { c.border })
                .bg(if ls.source_filter < 0 { c.accent_subtle } else { c.surface })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "All sources", "全部来源")).text_size(12.0).font_medium().text_color(c.foreground))
                .child(kui_ui::text_el(ui, str(ls.entries.len)).text_size(11.5).font_mono().text_color(c.text_secondary))
        );
    for i in 0..ls.sources.len {
        let src = ls.sources[i];
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "src"), i);
        let active = ls.source_filter == i;
        sidebar = sidebar.child(
            kui_ui::div(ui)
                .id_u64(sid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .w_full()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(r)
                .border_1()
                .border_color(if active { c.accent } else { c.border })
                .bg(if active { c.accent_subtle } else { c.surface })
                .cursor_pointer()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, src.label).text_size(12.0).font_medium().text_color(c.foreground))
                        .child(kui_ui::text_el(ui, str(src.count)).text_size(11.5).font_mono().text_color(c.text_secondary))
                )
                .child(
                    kui_ui::text_el(ui, str(src.layer, " · ", format_bytes(src.bytes)))
                        .text_size(10.5)
                        .text_color(c.text_muted)
                )
        );
    }

    // Main log rows pane
    var rows = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "rows"))
        .flex_1()
        .min_w(280.0)
        .min_h(210.0)
        .max_h(340.0)
        .overflow_y_scroll()
        .p(10.0)
        .gap(3.0)
        .rounded(r)
        .bg(c.surface_muted)
        .border_1()
        .border_color(c.border)
        .flex_col();

    if matched.len == 0 {
        rows = rows.child(
            kui_ui::div(ui)
                .p(14.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "No matching log entries.", "暂无匹配日志。")).text_size(12.0).text_color(c.text_muted))
        );
    } else {
        for mi in 0..matched.len {
            let ei = matched[mi];
            let entry = ls.entries[ei];
            let rid = kui_ui::eid_index(kui_ui::eid_child(base, "row"), ei);
            let is_sel = ls.selected_entry == ei;
            let lc = level_color(entry.level);
            var row_el = kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.ListBoxOption)
                .selected(is_sel)
                .tab_index(0)
                .w_full()
                .px_pad(8.0)
                .py_pad(4.0)
                .rounded(4.0)
                .bg(if is_sel { c.accent_subtle } else { kgpui::transparent_black() })
                .hover_bg(c.surface)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, entry.timestamp).text_size(11.0).font_mono().text_color(c.text_muted).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(48.0).flex_none().child(kui_ui::text_el(ui, level_tag(entry.level)).text_size(11.0).font_mono().font_semibold().text_color(lc).whitespace_nowrap()))
                .child(kui_ui::div(ui).w(66.0).flex_none().child(kui_ui::text_el(ui, entry.source).text_size(11.5).text_color(c.text_secondary).truncate()));
            if entry.tag.len > 0 {
                row_el = row_el.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(4.0)
                        .bg(c.surface)
                        .border_1()
                        .border_color(c.border)
                        .child(kui_ui::text_el(ui, entry.tag).text_size(10.0).text_color(c.text_secondary).whitespace_nowrap())
                );
            }
            row_el = row_el.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .child(kui_ui::text_el(ui, entry.message).text_size(12.0).text_color(c.foreground).truncate())
            );
            rows = rows.child(row_el);
        }
    }

    // Search input box
    let q_focused = ui.is_focused(ls.query_editor.id);
    let q_box = kui_ui::div(ui)
        .id_u64(ls.query_editor.id)
        .role(kgpui::Role.SearchInput)
        .aria_label(kui::tr(ui, "Search logs", "搜索日志"))
        .tab_index(0)
        .w(240.0)
        .h(30.0)
        .px_pad(9.0)
        .gap(6.0)
        .rounded(r)
        .border_1()
        .border_color(if q_focused { c.focus_outline } else { c.border })
        .bg(c.surface)
        .cursor_text()
        .flex_row()
        .items_center()
        .child(kui::glyph_icon(ui, kui::Glyph.Search, 13.0, c.text_muted))
        .child(
            kui_ui::text_el(ui, if q.len == 0 { ls.query_editor.placeholder } else { q })
                .text_size(12.0)
                .text_color(if q.len == 0 { c.text_muted } else { c.foreground })
                .truncate()
        );

    var split = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_start()
        .gap(12.0)
        .child(sidebar)
        .child(rows);

    if ls.selected_entry >= 0 && ls.selected_entry < ls.entries.len {
        let sel = ls.entries[ls.selected_entry];
        var fields_col = kui_ui::div(ui).w_full().flex_col().gap(4.0);
        if sel.field0_k.len > 0 {
            fields_col = fields_col.child(
                kui_ui::div(ui).w_full().flex_row().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, sel.field0_k).text_size(11.0).text_color(c.text_secondary))
                    .child(kui_ui::text_el(ui, sel.field0_v).text_size(11.0).font_mono().font_medium().text_color(c.foreground))
            );
        }
        if sel.field1_k.len > 0 {
            fields_col = fields_col.child(
                kui_ui::div(ui).w_full().flex_row().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, sel.field1_k).text_size(11.0).text_color(c.text_secondary))
                    .child(kui_ui::text_el(ui, sel.field1_v).text_size(11.0).font_mono().font_medium().text_color(c.foreground))
            );
        }
        let detail = kui_ui::div(ui)
            .w(210.0)
            .flex_none()
            .p(12.0)
            .gap(8.0)
            .rounded(r)
            .bg(c.surface_muted)
            .border_1()
            .border_color(c.border)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Entry details", "日志详情")).text_size(12.0).font_semibold().text_color(c.foreground))
            .child(kui_ui::text_el(ui, str(sel.timestamp, " · ", level_tag(sel.level), " · ", sel.source)).text_size(11.0).font_mono().text_color(c.text_secondary))
            .child(kui_ui::text_el(ui, sel.message).text_size(12.0).text_color(c.foreground))
            .child(fields_col);
        split = split.child(detail);
    }

    let hdr_title = str(kui::tr(ui, ls.title_en, ls.title_zh), " (", matched.len, "/", ls.entries.len, ")");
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
                        .child(kui_ui::text_el(ui, hdr_title).text_size(14.0).font_medium().text_color(c.foreground))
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

var g_ls: LogStream = LogStream { id_str: "story-log-stream", .. };
var g_init: bool = false;

fn seed_demo_logs(ls: LogStream&) {
    ls.query_editor = kui::editor_new("story-log-stream-q", kui::InputMode.Search, "Filter by keyword or source…");
    ls.sources.resize(0);
    ls.sources.push(LogSource { id: "gateway", label: "gateway", layer: "edge", count: 2, bytes: 1420 });
    ls.sources.push(LogSource { id: "worker", label: "worker", layer: "runtime", count: 2, bytes: 3840 });
    ls.sources.push(LogSource { id: "storage", label: "storage", layer: "data", count: 1, bytes: 890 });

    ls.entries.resize(0);
    ls.entries.push(LogEntry { id: "e1", timestamp: "10:15:01.120", level: LogLevel.Info, source: "gateway", tag: "http", message: "accepted session from 127.0.0.1", field0_k: "status", field0_v: "200", field1_k: "latency", field1_v: "4.2ms" });
    ls.entries.push(LogEntry { id: "e2", timestamp: "10:15:01.410", level: LogLevel.Debug, source: "worker", tag: "init", message: "loaded workspace config in 12ms", field0_k: "pid", field0_v: "4821", .. });
    ls.entries.push(LogEntry { id: "e3", timestamp: "10:15:02.005", level: LogLevel.Warn, source: "worker", tag: "query", message: "slow query threshold exceeded (86ms)", field0_k: "duration_ms", field0_v: "86", .. });
    ls.entries.push(LogEntry { id: "e4", timestamp: "10:15:02.640", level: LogLevel.Error, source: "storage", tag: "wal", message: "retryable lock timeout on index flush", field0_k: "attempt", field0_v: "2", .. });
    ls.entries.push(LogEntry { id: "e5", timestamp: "10:15:02.910", level: LogLevel.Info, source: "gateway", tag: "probe", message: "health check passed", field0_k: "status", field0_v: "200", .. });
    ls.selected_entry = 0;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        seed_demo_logs(g_ls);
    }
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_ls.render(ui))
}
