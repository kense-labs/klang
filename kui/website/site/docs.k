// Bilingual component reference, library gallery, and installation guides.
// Exact 1:1 port of KUI website/site/src/docs.rs parsing all 36 localized docs/*.json files in pure K.

namespace kui_site;

import std;
import os;
import json;
import kui_catalog.catalog;
import kui_web.syntax;
import .util;
import .controls;

struct Span {
    off: i32 = 0,
    len: i32 = 0,
}

struct DocProp {
    name: Span,
    ty: Span,
    def_val: Span,
    desc: Span,
}

struct DocEntry {
    id: Span,
    title_en: Span,
    title_zh: Span,
    group: Span,
    wide_stage: bool = false,
    mobile_disabled: bool = false,
    rust_type: Span,
    usage_rust: Span,
    lead_en: Span,
    lead_zh: Span,
    rule_en: Span,
    rule_zh: Span,
    // Standard fields
    has_copy: bool = false,
    method: Span,
    signature: Span,
    event: Span,
    motion_en: Span,
    motion_zh: Span,
    when_en: Span,
    when_zh: Span,
    api_en: Span,
    api_zh: Span,
    avoid_en: Span,
    avoid_zh: Span,
    // Authored copy ranges (only for button.json etc.)
    copy_api_lead_en: Span,
    copy_api_lead_zh: Span,
    copy_when_en_start: i32 = 0, copy_when_en_count: i32 = 0,
    copy_when_zh_start: i32 = 0, copy_when_zh_count: i32 = 0,
    copy_not_en_start: i32 = 0, copy_not_en_count: i32 = 0,
    copy_not_zh_start: i32 = 0, copy_not_zh_count: i32 = 0,
    copy_motion_en_start: i32 = 0, copy_motion_en_count: i32 = 0,
    copy_motion_zh_start: i32 = 0, copy_motion_zh_count: i32 = 0,
    copy_ai_en_start: i32 = 0, copy_ai_en_count: i32 = 0,
    copy_ai_zh_start: i32 = 0, copy_ai_zh_count: i32 = 0,
    copy_props_en_start: i32 = 0, copy_props_en_count: i32 = 0,
    copy_props_zh_start: i32 = 0, copy_props_zh_count: i32 = 0,
}

struct LabelEntry {
    key: Span,
    en: Span,
    zh: Span,
}

root struct DocsDb {
    pool: u8[>..] = [],
    entries: DocEntry[>..] = [],
    labels: LabelEntry[>..] = [],
    str_list: Span[>..] = [],
    prop_list: DocProp[>..] = [],
}

fn db_intern(db: DocsDb&, s: const u8[:]) -> Span {
    if s.len == 0 { return Span { off: 0, len: 0 }; }
    let off = db.pool.len as! i32;
    db.pool.append(s);
    Span { off: off, len: s.len as! i32 }
}

fn db_str(db: const DocsDb&, sp: Span) -> const u8[:] {
    if sp.len <= 0 { return ""; }
    let a = sp.off as i64;
    let b = a + sp.len;
    db.pool[a..b]
}

fn j_str(db: DocsDb&, obj: json::Node?, key: const u8[:], fallback: const u8[:] = "") -> Span {
    let n .= json::member(obj, key);
    let s, ok = json::as_string(n);
    if ok { return db_intern(db, s); }
    db_intern(db, fallback)
}

fn j_bool(obj: json::Node?, key: const u8[:]) -> bool {
    let n .= json::member(obj, key);
    let b, ok = json::as_bool(n);
    if ok { return b; }
    false
}

fn j_loc(db: DocsDb&, obj: json::Node?, key: const u8[:]) -> Span, Span {
    let n .= json::member(obj, key);
    guard n else { return Span {}, Span {}; }
    let en = j_str(db, n, "en");
    let zh = j_str(db, n, "zh");
    return en, zh;
}

fn parse_str_array(db: DocsDb&, obj: json::Node?, key: const u8[:]) -> i32, i32 {
    let arr .= json::member(obj, key);
    guard arr else { return 0, 0; }
    let start = db.str_list.len as! i32;
    var cnt: i32 = 0;
    var c .= arr.first;
    while c {
        let s, ok = json::as_string(c);
        if ok {
            db.str_list.push(db_intern(db, s));
            cnt += 1;
        }
        c .= c.next;
    }
    return start, cnt;
}

fn parse_props_array(db: DocsDb&, obj: json::Node?, key: const u8[:]) -> i32, i32 {
    let arr .= json::member(obj, key);
    guard arr else { return 0, 0; }
    let start = db.prop_list.len as! i32;
    var cnt: i32 = 0;
    var c .= arr.first;
    while c {
        db.prop_list.push(DocProp {
            name: j_str(db, c, "name"),
            ty: j_str(db, c, "type"),
            def_val: j_str(db, c, "default"),
            desc: j_str(db, c, "description"),
        });
        cnt += 1;
        c .= c.next;
    }
    return start, cnt;
}

fn parse_entry_node(db: DocsDb&, node: json::Node?) {
    guard node else { return; }
    var e = DocEntry {
        id: j_str(db, node, "id"),
        title_en: Span {}, title_zh: Span {},
        group: j_str(db, node, "group", "buttons"),
        wide_stage: j_bool(node, "wideStage"),
        mobile_disabled: j_bool(node, "mobileDisabled"),
        rust_type: j_str(db, node, "rustType"),
        usage_rust: j_str(db, node, "usageRust"),
        lead_en: Span {}, lead_zh: Span {},
        rule_en: Span {}, rule_zh: Span {},
        method: j_str(db, node, "method"),
        signature: j_str(db, node, "signature"),
        event: j_str(db, node, "event"),
        motion_en: Span {}, motion_zh: Span {},
        when_en: Span {}, when_zh: Span {},
        api_en: Span {}, api_zh: Span {},
        avoid_en: Span {}, avoid_zh: Span {},
        copy_api_lead_en: Span {}, copy_api_lead_zh: Span {},
    };
    let ten, tzh = j_loc(db, node, "title");
    e.title_en = ten; e.title_zh = tzh;
    let len, lzh = j_loc(db, node, "lead");
    e.lead_en = len; e.lead_zh = lzh;
    let ren, rzh = j_loc(db, node, "rule");
    e.rule_en = ren; e.rule_zh = rzh;
    let men, mzh = j_loc(db, node, "motion");
    e.motion_en = men; e.motion_zh = mzh;
    let wen, wzh = j_loc(db, node, "when");
    e.when_en = wen; e.when_zh = wzh;
    let aen, azh = j_loc(db, node, "api");
    e.api_en = aen; e.api_zh = azh;
    let ven, vzh = j_loc(db, node, "avoid");
    e.avoid_en = ven; e.avoid_zh = vzh;

    let copy .= json::member(node, "copy");
    if copy {
        e.has_copy = true;
        let cen .= json::member(copy, "en");
        let czh .= json::member(copy, "zh");
        e.copy_api_lead_en = j_str(db, cen, "apiLead");
        e.copy_api_lead_zh = j_str(db, czh, "apiLead");
        let s1, c1 = parse_str_array(db, cen, "when"); e.copy_when_en_start = s1; e.copy_when_en_count = c1;
        let s2, c2 = parse_str_array(db, czh, "when"); e.copy_when_zh_start = s2; e.copy_when_zh_count = c2;
        let s3, c3 = parse_str_array(db, cen, "not"); e.copy_not_en_start = s3; e.copy_not_en_count = c3;
        let s4, c4 = parse_str_array(db, czh, "not"); e.copy_not_zh_start = s4; e.copy_not_zh_count = c4;
        let s5, c5 = parse_str_array(db, cen, "motion"); e.copy_motion_en_start = s5; e.copy_motion_en_count = c5;
        let s6, c6 = parse_str_array(db, czh, "motion"); e.copy_motion_zh_start = s6; e.copy_motion_zh_count = c6;
        let s7, c7 = parse_str_array(db, cen, "ai"); e.copy_ai_en_start = s7; e.copy_ai_en_count = c7;
        let s8, c8 = parse_str_array(db, czh, "ai"); e.copy_ai_zh_start = s8; e.copy_ai_zh_count = c8;
        let p1, pc1 = parse_props_array(db, cen, "props"); e.copy_props_en_start = p1; e.copy_props_en_count = pc1;
        let p2, pc2 = parse_props_array(db, czh, "props"); e.copy_props_zh_start = p2; e.copy_props_zh_count = pc2;
    }

    db.entries.push(e);
}

fn load_docs_db(site_root: const u8[:], db: DocsDb&) {
    // 1. Load labels.json
    {
        let raw = read_text(kui_catalog::path_join(site_root, "docs/labels.json"));
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(raw, nodes, decoded);
        if err.len > 0 { abort(str("docs/labels.json parse error: ", err)); }
        guard root else { abort("docs/labels.json empty"); }
        var c .= root.first;
        while c {
            let k = db_intern(db, c.key);
            let en = j_str(db, c, "en");
            let zh = j_str(db, c, "zh");
            db.labels.push(LabelEntry { key: k, en: en, zh: zh });
            c .= c.next;
        }
    }

    // 2. Load button.json (single object)
    {
        let raw = read_text(kui_catalog::path_join(site_root, "docs/button.json"));
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(raw, nodes, decoded);
        if err.len > 0 { abort(str("docs/button.json parse error: ", err)); }
        parse_entry_node(db, root);
    }

    // 3. Load all 34 component doc JSON arrays in exact KUI catalog order
    let files: (const u8[:])[34] = [
        "docs/family-docs.json",
        "docs/collection-docs.json",
        "docs/text-field-docs.json",
        "docs/workspace-docs.json",
        "docs/library-docs.json",
        "docs/inputs-extra.json",
        "docs/charts-extra.json",
        "docs/media-extra.json",
        "docs/loader-extra.json",
        "docs/provider-extra.json",
        "docs/ghost-extra.json",
        "docs/feedback-extra.json",
        "docs/agent-loop-extra.json",
        "docs/reasoning-tree-extra.json",
        "docs/image-generation-extra.json",
        "docs/speculative-extra.json",
        "docs/image-reveal-extra.json",
        "docs/prompt-cache-extra.json",
        "docs/meeting-summary-extra.json",
        "docs/ai-workflow-extra.json",
        "docs/training-run-extra.json",
        "docs/mixture-of-experts-extra.json",
        "docs/agent-handoff-extra.json",
        "docs/llm-cost-calculator-extra.json",
        "docs/agent-cursor-extra.json",
        "docs/link-unfurl-extra.json",
        "docs/tone-tuner-extra.json",
        "docs/assistant-quickstart-extra.json",
        "docs/theme-variants.json",
        "docs/navigation-extra.json",
        "docs/glass-extra.json",
        "docs/pro-screens-extra.json",
        "docs/observability-extra.json",
        "docs/affect-pro-extra.json",
    ];
    for f in files {
        let raw = read_text(kui_catalog::path_join(site_root, f));
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(raw, nodes, decoded);
        if err.len > 0 { abort(str(f, " parse error: ", err)); }
        guard root else { continue; }
        var c .= root.first;
        while c {
            parse_entry_node(db, c);
            c .= c.next;
        }
    }
}

fn docs_groups() -> (const u8[:])[36] {
    [
        "buttons", "theme-switches", "gestures", "menus", "text-fields", "text-effects",
        "media", "overlays", "navigation", "selects", "toggles", "expand", "cards",
        "special-inputs", "sliders", "pickers", "editors", "messages", "progress",
        "avatars", "charts", "tables", "activity", "intelligence", "agent-systems",
        "workspace", "blocks", "illustrations", "pro-motion", "pro-shells", "pro-agents",
        "pro-chat", "pro-search", "pro-onboarding", "pro-settings", "pro-workspace",
    ]
}

fn is_screen_group(g: const u8[:]) -> bool {
    g == "pro-shells" || g == "pro-agents" || g == "pro-chat" || g == "pro-search"
        || g == "pro-onboarding" || g == "pro-settings" || g == "pro-workspace"
}

fn docs_label(db: const DocsDb&, key: const u8[:], en: bool) -> u8[>..] {
    for i in 0..db.labels.len {
        if db_str(db, db.labels[i].key) == key {
            return str(if en { db_str(db, db.labels[i].en) } else { db_str(db, db.labels[i].zh) });
        }
    }
    str(key)
}

fn docs_find_entry(db: const DocsDb&, id: const u8[:]) -> i64 {
    for i in 0..db.entries.len {
        if db_str(db, db.entries[i].id) == id { return i; }
    }
    -1
}

fn docs_title(db: const DocsDb&, section: const u8[:], en: bool) -> u8[>..] {
    if section == "library" { return docs_label(db, "docs.library.title", en); }
    if section == "docs" { return docs_label(db, "docs.intro.title", en); }
    if section == "installation" { return docs_label(db, "docs.install.title", en); }
    if section == "ai" { return docs_label(db, "ai.title", en); }
    let idx = docs_find_entry(db, section);
    if idx >= 0 {
        return str(if en { db_str(db, db.entries[idx].title_en) } else { db_str(db, db.entries[idx].title_zh) });
    }
    str("KUI")
}

fn docs_description(db: const DocsDb&, section: const u8[:], en: bool) -> u8[>..] {
    if section == "library" { return docs_label(db, "docs.library.lead", en); }
    if section == "docs" { return docs_label(db, "docs.intro.lead", en); }
    if section == "installation" { return docs_label(db, "docs.install.lead", en); }
    if section == "ai" { return docs_label(db, "ai.lead", en); }
    let idx = docs_find_entry(db, section);
    if idx >= 0 {
        return str(if en { db_str(db, db.entries[idx].lead_en) } else { db_str(db, db.entries[idx].lead_zh) });
    }
    str("")
}

fn docs_route(section: const u8[:], en: bool) -> u8[>..] {
    let prefix = if en { "/en/kui" } else { "/kui" };
    if section == "library" || section == "docs" || section == "ai" {
        return str(prefix, "/", section, "/");
    }
    if section == "installation" {
        return str(prefix, "/docs/installation/");
    }
    str(prefix, "/components/", section, "/")
}

fn docs_icon(name: const u8[:], size: i64) -> u8[>..] {
    var p: const u8[:] = "<path d=\"m6 9 6 6 6-6\"/>";
    if name == "search" { p = "<circle cx=\"11\" cy=\"11\" r=\"7\"/><path d=\"m20 20-3.5-3.5\"/>"; }
    else if name == "grid" { p = "<rect x=\"3\" y=\"3\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"14\" y=\"3\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"3\" y=\"14\" width=\"7\" height=\"7\" rx=\"1.5\"/><rect x=\"14\" y=\"14\" width=\"7\" height=\"7\" rx=\"1.5\"/>"; }
    else if name == "replay" { p = "<path d=\"M3 12a9 9 0 1 0 3-6.7L3 8\"/><path d=\"M3 3v5h5\"/>"; }
    else if name == "spark" { p = "<path d=\"M12 2.5 14.3 9.7 21.5 12l-7.2 2.3L12 21.5l-2.3-7.2L2.5 12l7.2-2.3L12 2.5Z\"/>"; }
    else if name == "book" { p = "<path d=\"M4 19.5A2.5 2.5 0 0 1 6.5 17H20\"/><path d=\"M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z\"/>"; }
    else if name == "box" { p = "<path d=\"m11 21-8-4.5v-9L11 3l8 4.5v9L11 21zM11 12 3 7.5M11 12l8-4.5M11 12v9\"/>"; }
    else if name == "screens" { p = "<rect x=\"2\" y=\"4\" width=\"20\" height=\"16\" rx=\"2\"/><path d=\"M10 4v4M2 8h20M6 4v4\"/>"; }
    else if name == "copy" { p = "<rect x=\"9\" y=\"9\" width=\"11\" height=\"11\" rx=\"2\"/><path d=\"M5 15V5a2 2 0 0 1 2-2h10\"/>"; }
    else if name == "check" { p = "<path d=\"M5 12.5 9.5 17 19 7.5\"/>"; }
    else if name == "preview" { p = "<path d=\"M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z\"/><circle cx=\"12\" cy=\"12\" r=\"3\"/>"; }
    else if name == "code" { p = "<path d=\"m8 8-4 4 4 4M16 8l4 4-4 4M14 5l-4 14\"/>"; }
    else if name == "fit" { p = "<path d=\"M8 3H5a2 2 0 0 0-2 2v3m13-5h3a2 2 0 0 1 2 2v3M3 16v3a2 2 0 0 0 2 2h3m13-5v3a2 2 0 0 1-2 2h-3\"/>"; }
    else if name == "mobile" { p = "<rect x=\"6\" y=\"2\" width=\"12\" height=\"20\" rx=\"2\"/><path d=\"M11 18h2\"/>"; }
    else if name == "expand" { p = "<path d=\"M14 4h6v6M20 4l-7 7m-3 9H4v-6m0 6 7-7\"/>"; }
    else if name == "close" { p = "<path d=\"m6 6 12 12M18 6 6 18\"/>"; }
    else if name == "terminal" { p = "<path d=\"M4 17 10 11 4 5M12 19h8\"/>"; }
    else if name == "file" { p = "<path d=\"M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z\"/><path d=\"M14 2v6h6M8 13h8M8 17h8M8 9h2\"/>"; }
    str(
        "<svg aria-hidden=\"true\" width=\"", size, "\" height=\"", size,
        "\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\">",
        p, "</svg>"
    )
}

fn nav_row(id: const u8[:], current: const u8[:], label: const u8[:], terms: const u8[:], en: bool) -> u8[>..] {
    let cur_attr = if id == current { " aria-current=\"page\"" } else { "" };
    str(
        "<a href=\"", docs_route(id, en), "\" class=\"row\" data-nav-item data-doc-id=\"", esc(id),
        "\" data-search-terms=\"", esc(to_lower(terms)), "\"", cur_attr,
        "><span class=\"row-label\">", esc(label), "</span></a>"
    )
}

fn docs_section(id: const u8[:], label: const u8[:], count: i64, symbol: const u8[:], content: const u8[:]) -> u8[>..] {
    let cnt_html = if count >= 0 { str("<span class=\"section-count\" data-section-count>", count, "</span>") } else { str("") };
    let head = ctrl_button(
        "class=\"section-head\" data-section-toggle aria-expanded=\"true\"",
        str("<span class=\"section-icon\">", docs_icon(symbol, 15), "</span><span class=\"section-label\">", label, "</span>", cnt_html, "<span class=\"chevron\">", docs_icon("chevron", 14), "</span>")
    );
    str("<section class=\"section\" data-section data-section-id=\"", id, "\" data-open=\"true\">", head, "<div class=\"section-body\" data-section-body><div class=\"disclosure-clip\">", content, "</div></div></section>")
}

fn render_sidebar_groups(db: const DocsDb&, screens_only: bool, current: const u8[:], en: bool) -> u8[>..], i64 {
    var groups: u8[>..] = [];
    var total: i64 = 0;
    let all_g = docs_groups();
    for g in all_g {
        if is_screen_group(g) != screens_only { continue; }
        let lbl = docs_label(db, str("sidebar.group.", g), en);
        var rows: u8[>..] = [];
        var count: i64 = 0;
        for i in 0..db.entries.len {
            let e = db.entries[i];
            if db_str(db, e.group) != g { continue; }
            let eid = db_str(db, e.id);
            let etitle = if en { db_str(db, e.title_en) } else { db_str(db, e.title_zh) };
            let terms = str(eid, " ", db_str(db, e.rust_type), " ", db_str(db, e.title_en), " ", db_str(db, e.title_zh));
            rows.append(nav_row(eid, current, etitle, terms, en));
            count += 1;
        }
        if count == 0 { continue; }
        total += count;
        let head = ctrl_button(
            "class=\"group-head\" data-group-toggle aria-expanded=\"true\"",
            str("<span class=\"group-chevron\">", docs_icon("chevron", 12), "</span><span class=\"group-label\">", lbl, "</span><span class=\"group-count\" data-group-count>", count, "</span>")
        );
        groups.append(str(
            "<div class=\"group\" data-group data-group-id=\"", g, "\" data-open=\"true\">", head,
            "<nav class=\"group-body\" data-group-body aria-label=\"", lbl, "\"><div class=\"disclosure-clip\"><div class=\"rows\">", rows, "</div></div></nav></div>"
        ));
    }
    return groups, total;
}

fn docs_sidebar(db: const DocsDb&, current: const u8[:], en: bool) -> u8[>..] {
    let doc_label = docs_label(db, "sidebar.docs", en);
    let total_entries = db.entries.len;
    var doc_rows: u8[>..] = [];
    let cur_lib = if current == "library" { " aria-current=\"page\"" } else { "" };
    doc_rows.append(str(
        "<a href=\"", docs_route("library", en), "\" class=\"row row-library\" data-nav-item data-doc-id=\"library\" data-search-terms=\"library gallery overview 组件总览 画廊 目录\"",
        cur_lib, "><span class=\"row-label\">", esc(docs_title(db, "library", en)), "</span><span class=\"group-count\">", total_entries, "</span></a>"
    ));
    let sub_ids: (const u8[:])[3] = ["docs", "installation", "ai"];
    for sid in sub_ids {
        doc_rows.append(nav_row(sid, current, docs_title(db, sid, en), str(docs_title(db, sid, true), " ", docs_title(db, sid, false)), en));
    }

    let guides = docs_section("docs", doc_label, -1, "book", str("<nav aria-label=\"", doc_label, "\" class=\"rows flat\">", doc_rows, "</nav>"));
    let comp_groups, comp_cnt = render_sidebar_groups(db, false, current, en);
    let scr_groups, scr_cnt = render_sidebar_groups(db, true, current, en);
    let components = docs_section("components", docs_label(db, "sidebar.components", en), comp_cnt, "box", comp_groups);
    let screens = docs_section("screens", docs_label(db, "sidebar.screens", en), scr_cnt, "screens", scr_groups);

    let ph = docs_label(db, "sidebar.search.placeholder", en);
    let search = ctrl_search(str("data-sidebar-search placeholder=\"", ph, "\" aria-label=\"", ph, "\" autocomplete=\"off\" spellcheck=\"false\" enterkeyhint=\"go\""));
    str(
        "<aside class=\"aside\" data-docs-sidebar aria-label=\"", tr(en, "Library", "组件库"),
        "\"><div class=\"panel\"><div class=\"top\"><label class=\"search\"><span class=\"search-icon\">",
        docs_icon("search", 15), "</span>", search,
        "<kbd data-search-kbd aria-hidden=\"true\">/</kbd></label><span class=\"sr-only\" data-search-status role=\"status\"></span></div><div class=\"scroll\" data-nav-scroll><div class=\"content\" data-nav-root><div class=\"pill\" data-nav-pill data-hidden=\"1\" aria-hidden=\"true\"></div>",
        guides, components, screens,
        "<p class=\"empty\" data-empty hidden>", docs_label(db, "sidebar.empty", en), "</p></div></div></div></aside>"
    )
}

fn docs_code_panel(title: const u8[:], source: const u8[:], en: bool) -> u8[>..] {
    let shell = title == "shell";
    var lines: u8[>..] = [];
    kui_syntax::highlight(source, shell, lines);
    let copy = ctrl_button(
        str("class=\"copy\" data-copy=\"", esc(source), "\""),
        str(
            "<span class=\"state\" data-copy-idle>", docs_icon("copy", 14), tr(en, "Copy", "复制"),
            "</span><span class=\"state\" data-copy-done>", docs_icon("check", 14), tr(en, "Copied", "已复制"), "</span>"
        )
    );
    str(
        "<figure class=\"code with-lines\" data-code-panel><figcaption class=\"head\"><span class=\"file\">",
        docs_icon(if shell { "terminal" } else { "file" }, 14), "<span>", esc(title), "</span></span>", copy,
        "</figcaption><div class=\"body\" data-code-body><pre tabindex=\"0\"><code>", lines, "</code></pre></div></figure>"
    )
}

fn docs_preview_url(story: const u8[:], en: bool, revision: const u8[:]) -> u8[>..] {
    str("/stories/v/", esc(revision), "/?story=", esc(replace_all(story, ":", "%3A")), "&amp;lang=", if en { "en" } else { "zh" })
}

fn docs_stage(db: const DocsDb&, e: DocEntry, en: bool, revision: const u8[:], example: const u8[:]) -> u8[>..] {
    let id = db_str(db, e.id);
    let grp = db_str(db, e.group);
    let title = esc(if en { db_str(db, e.title_en) } else { db_str(db, e.title_zh) });
    let locale = if en { "en" } else { "zh" };

    var tabs: u8[>..] = [];
    tabs.append(ctrl_button(
        "class=\"tab\" role=\"tab\" data-view=\"preview\" id=\"stage-tab-preview\" aria-controls=\"stage-panel-preview\" aria-selected=\"true\" tabindex=\"0\"",
        str("<span class=\"tab-inner\">", docs_icon("preview", 15), "<span>", docs_label(db, "stage.preview", en), "</span></span>")
    ));
    tabs.append(ctrl_button(
        "class=\"tab\" role=\"tab\" data-view=\"code\" id=\"stage-tab-code\" aria-controls=\"stage-panel-code\" aria-selected=\"false\" tabindex=\"-1\"",
        str("<span class=\"tab-inner\">", docs_icon("code", 15), "<span>", docs_label(db, "stage.code", en), "</span></span>")
    ));

    var theme_class: const u8[:] = "";
    if id == "theme-switch" || (id.len > 13 && id[0..13] == "theme-switch-") {
        theme_class = " theme-preview";
    } else if is_screen_group(grp) {
        theme_class = " screen-story";
    } else if id == "gradient-floor" {
        theme_class = " pro-motion-story";
    } else if e.wide_stage || grp == "pro-motion" || grp == "illustrations" || grp == "blocks" || grp == "agent-systems" {
        theme_class = " pro-stage-story";
    }

    let url = docs_preview_url(id, en, revision);
    let mobile_disabled = id != "agent-permissions" && id != "agent-run-detail" && id != "agent-memory" && id != "agent-inbox-board" && id != "agent-inbox" && id != "inbox" && id != "agent-activity" && id != "glow-keyboard" && id != "integration-flow" && id != "workflow-builder" && id != "kanban" && (e.mobile_disabled || is_screen_group(grp) || grp == "pro-motion" || grp == "illustrations" || grp == "blocks");
    let fit = tr(en, "Fit preview", "自适应预览");
    let mobile = if mobile_disabled { tr(en, "Mobile preview unavailable", "无手机版预览") } else { tr(en, "Mobile preview", "手机预览") };
    let expand = tr(en, "Fullscreen preview", "全屏预览");
    let collapse = tr(en, "Exit fullscreen preview", "退出全屏预览");
    let replay_lbl = tr(en, "Replay preview", "重播动效与重置状态");
    let rtype = db_str(db, e.rust_type);
    let ai_prompt = if en {
        str("Integrate KUI component `", id, "` (`kui` -> `", rtype, "`).\nSpec: https://kense-labs.github.io/md/", id, ".md\nCatalog: https://kense-labs.github.io/llms.txt\nCLI: kui add ", id)
    } else {
        str("请在当前 K + KUI 项目中接入组件 `", id, "`（类型 `", rtype, "`）。\n组件规格：https://kense-labs.github.io/md/", id, ".md\n目录索引：https://kense-labs.github.io/llms.txt\n源码安装：kui add ", id)
    };
    let ai_btn = ctrl_button(
        str("class=\"stage-chip\" data-copy=\"", esc(ai_prompt), "\" data-kind=\"prompt\" title=\"", tr(en, "Copy prompt for coding agent", "复制给编程 Agent 的接入提示词"), "\""),
        str("<span class=\"state\" data-copy-idle>", docs_icon("spark", 13), "<span>", tr(en, "AI Prompt", "AI 提示词"), "</span></span><span class=\"state\" data-copy-done>", docs_icon("check", 13), "<span>", tr(en, "Copied", "已复制"), "</span></span>")
    );
    let cli_btn = ctrl_button(
        str("class=\"stage-chip stage-cli\" data-copy=\"kui add ", esc(id), "\" data-kind=\"command\" title=\"", tr(en, "Copy CLI install command", "复制 CLI 源码安装命令"), "\""),
        str("<span class=\"state\" data-copy-idle>", docs_icon("terminal", 13), "<code>kui add ", esc(id), "</code></span><span class=\"state\" data-copy-done>", docs_icon("check", 13), "<span>", tr(en, "Copied", "已复制"), "</span></span>")
    );
    let fit_btn = ctrl_button(
        str("class=\"preview-control\" role=\"radio\" data-preview-mode=\"fit\" aria-label=\"", fit, "\" title=\"", fit, "\" aria-checked=\"true\" tabindex=\"0\""),
        docs_icon("fit", 14)
    );
    let mob_extra = if mobile_disabled { " aria-disabled=\"true\" disabled" } else { "" };
    let mob_btn = ctrl_button(
        str("class=\"preview-control\" role=\"radio\" data-preview-mode=\"mobile\" aria-label=\"", mobile, "\" title=\"", mobile, "\" aria-checked=\"false\" tabindex=\"-1\"", mob_extra),
        docs_icon("mobile", 14)
    );
    let replay_btn = ctrl_button(
        str("class=\"preview-control preview-replay\" data-preview-replay aria-label=\"", replay_lbl, "\" title=\"", replay_lbl, "\""),
        docs_icon("replay", 14)
    );
    let fs_btn = ctrl_button(
        str("class=\"preview-control preview-expand\" data-preview-expand aria-label=\"", expand, "\" title=\"", expand, "\" aria-haspopup=\"dialog\""),
        docs_icon("expand", 15)
    );
    let close_btn = ctrl_button(
        str("class=\"preview-control preview-close\" data-preview-close aria-label=\"", collapse, "\" title=\"", collapse, "\""),
        docs_icon("close", 16)
    );
    let src_picker = str(
        "<details class=\"source\" data-item-source=\"", id, "\" data-locale=\"", locale, "\"><summary>",
        tr(en, "View installable source", "查看安装源码"), "</summary><div class=\"files\"><select aria-label=\"",
        tr(en, "Choose K source file", "选择 K 源码文件"), "\" hidden></select><a href=\"/r/", id, ".json\">",
        tr(en, "Registry JSON", "注册表 JSON"), "</a></div><p role=\"status\" hidden></p><pre hidden tabindex=\"0\"><code></code></pre></details>"
    );

    var html: u8[>..] = [];
    html.append(str(
        "<section class=\"stage\" data-component-stage><div class=\"view-bar\"><div class=\"tabs\" role=\"tablist\" aria-label=\"",
        docs_label(db, "stage.views", en), "\"><span class=\"indicator\" data-view-indicator aria-hidden=\"true\"></span>",
        tabs, "</div><div class=\"stage-bar-end\"><div class=\"stage-copy-group\">", cli_btn, ai_btn,
        "</div><div class=\"preview-options\" data-preview-options><div class=\"preview-tools\"><div class=\"preview-modes\" role=\"radiogroup\" aria-label=\"",
        tr(en, "Preview size", "预览尺寸"), "\"><span class=\"preview-highlight\" aria-hidden=\"true\"></span>",
        fit_btn, mob_btn, "</div>", replay_btn, fs_btn, "</div></div></div></div>",
        "<div class=\"preview-fullscreen-bar\" hidden><span id=\"stage-fullscreen-title\">", title, "</span>", close_btn, "</div>",
        "<div class=\"panel is-active\" role=\"tabpanel\" id=\"stage-panel-preview\" data-panel=\"preview\" aria-labelledby=\"stage-tab-preview\"><div data-preview-slot data-preview-size=\"fit\" data-preview-src=\"", url, "\"><div data-preview-device><div data-preview-screen><iframe allow=\"clipboard-write\" class=\"rust-story family-story", theme_class, "\" data-story=\"", id, "\" data-story-key=\"", id, "\" data-lang=\"", locale, "\" aria-label=\"", title, "\" src=\"", url, "\"></iframe></div></div></div></div>",
        "<div class=\"panel\" role=\"tabpanel\" id=\"stage-panel-code\" data-panel=\"code\" aria-labelledby=\"stage-tab-code\" hidden>", example, src_picker, "</div></section>"
    ));
    if id == "theme-switch" {
        html.append(str("<section><h2>", tr(en, "More transitions", "其他过渡示例"), "</h2>"));
        let modes: (const u8[:])[3] = ["eclipse", "split", "rise"];
        let mlbls: (const u8[:])[3] = ["Eclipse", "Split", "Rise"];
        for mi in 0..3 {
            let key = str("theme-switch:", modes[mi]);
            html.append(str(
                "<details><summary>", mlbls[mi], "</summary><iframe allow=\"clipboard-write\" loading=\"lazy\" data-src=\"",
                docs_preview_url(key, en, revision),
                "\" class=\"rust-story family-story theme-preview\" data-story=\"", id, "\" data-story-key=\"", key, "\" data-lang=\"", locale, "\" aria-label=\"", title, " · ", mlbls[mi], "\"></iframe></details>"
            ));
        }
        html.append("</section>");
    }
    html
}

fn docs_k_usage_snippet(id: const u8[:], stem: const u8[:], rtype: const u8[:], en: bool) -> u8[>..] {
    if id == "button" {
        return str(
            "import std;\n",
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.button.button;\n\n",
            "fn view(ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let save_btn, clicked = kui::button(\"save\")\n",
            "        .primary()\n",
            "        .label(", if en { "\"Save\"" } else { "\"保存\"" }, ")\n",
            "        .with_size(kui::Size.Md)\n",
            "        .render(ui);\n",
            "    if clicked {\n",
            "        // Handle save action\n",
            "    }\n",
            "    save_btn\n",
            "}"
        );
    }
    let ns = str("kui_", stem);
    if id == "agent-status" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_status;\n",
            "\n",
            "fn init_state() -> kui_agent_status::WorkBadge {\n",
            if en { "    kui_agent_status::new(\"agent\", \"Assistant\", \"Ready\", [\n" } else { "    kui_agent_status::new(\"agent\", \"助手\", \"就绪\", [\n" },
            "        kui_agent_status::Step {\n",
            if en { "            label: \"Check files\", result: \"\", complete: false,\n" } else { "            label: \"检查文件\", result: \"\", complete: false,\n" },
            "        },\n",
            "    ])\n",
            "}\n",
            "\n",
            "fn view(state: kui_agent_status::WorkBadge&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    state.render(ui)\n",
            "}"
        );
    }
    if id == "agent-timeline" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_timeline;\n",
            "\n",
            "fn init_state() -> kui_agent_timeline::RunLanes {\n",
            if en { "    kui_agent_timeline::new(\"run\", \"Release review\", [\"Planner\"], [\n" } else { "    kui_agent_timeline::new(\"run\", \"发布审核\", [\"规划助手\"], [\n" },
            "        kui_agent_timeline::Span {\n",
            if en { "            lane: 0, start: 0.0, end: 4.0, detail: \"Read changes\", kind: 0, ..\n" } else { "            lane: 0, start: 0.0, end: 4.0, detail: \"阅读变更\", kind: 0, ..\n" },
            "        },\n",
            if en { "    ]).with_models([\"Kense\"]).with_totals(\"450 tokens\")\n" } else { "    ]).with_models([\"Kense\"]).with_totals(\"450 词元\")\n" },
            "}\n",
            "\n",
            "fn view(state: kui_agent_timeline::RunLanes&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for selection in state.events {\n",
            "        let _ = state.spans[selection.index].detail;\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "agent-plan" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_plan;\n",
            "\n",
            "fn init_state() -> kui_agent_plan::TaskPlan {\n",
            if en { "    kui_agent_plan::new(\"plan\", \"Review release\", [\n" } else { "    kui_agent_plan::new(\"plan\", \"审核发布\", [\n" },
            if en { "        \"Check changes\", \"Run tests\",\n" } else { "        \"检查变更\", \"运行测试\",\n" },
            "    ]).model(\"Claude Opus 5.5\")\n",
            "}\n",
            "\n",
            "fn view(state: kui_agent_plan::TaskPlan&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_agent_plan::PlanEvent.Approve {\n",
            if en { "            // Start the host job and update state.completed as steps finish.\n" } else { "            // 由宿主启动任务，在每一步完成后更新 state.completed。\n" },
            "            let _ = state.steps.len;\n",
            "        }\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "tool-call" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.tool_call;\n",
            "\n",
            "fn init_state() -> kui_tool_call::InvocationInspector {\n",
            "    kui_tool_call::new(\"calls\", [\n",
            "        kui_tool_call::Invocation {\n",
            if en { "            name: \"Search\", action: \"Find release issues\",\n" } else { "            name: \"Search\", action: \"查找发布问题\",\n" },
            "            input: \"release\", output: \"\",\n",
            "            state: kui_tool_call::ToolState.Approval,\n",
            "        },\n",
            "    ])\n",
            "}\n",
            "\n",
            "fn view(state: kui_tool_call::InvocationInspector&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_tool_call::ToolAction.Approve {\n",
            if en { "            // Send this input to the host after approval.\n" } else { "            // 批准后将输入交给宿主处理。\n" },
            "            let _ = state.calls[event.index].input;\n",
            "        }\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "context-window" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.context_window;\n",
            "\n",
            "fn init_state() -> kui_context_window::CapacityBands {\n",
            if en { "    kui_context_window::new(\"context\", \"Assistant\", 128000, [\n" } else { "    kui_context_window::new(\"context\", \"助手\", 128000, [\n" },
            "        kui_context_window::Band {\n",
            if en { "            label: \"Messages\", tokens: 24000,\n" } else { "            label: \"消息\", tokens: 24000,\n" },
            "            color: kui_ui::rgb(0x628995),\n",
            "        },\n",
            "    ])\n",
            "}\n",
            "\n",
            "fn view(state: kui_context_window::CapacityBands&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for action in state.events {\n",
            "        if action == kui_context_window::CapacityAction.Compact {\n",
            "            let before = state.used();\n",
            if en { "            // Replace the sample reduction with the host result.\n" } else { "            // 接入时用宿主的实际压缩结果替换示例值。\n" },
            "            state.bands[0].tokens /= 8;\n",
            "            state.did_compact(before);\n",
            "            ui.request_animation_frame();\n",
            "        }\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "agent-run-detail" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_run_detail;\n",
            "\n",
            "fn init_state() -> kui_agent_run_detail::AgentRunDetailScreen {\n",
            "    kui_agent_run_detail::new(\"run\")\n",
            "        .with_default_open(\"write\")\n",
            "        .with_elapsed(43.0)\n",
            "}\n",
            "\n",
            "fn view(state: kui_agent_run_detail::AgentRunDetailScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_agent_run_detail::AgentRunDetailEvent.SelectStep {\n",
            "            let _ = event.id;\n",
            "        }\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "agent-permissions" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_permissions;\n",
            "\n",
            "fn init_state() -> kui_agent_permissions::AgentPermissionsScreen {\n",
            "    kui_agent_permissions::new(\"permissions\")\n",
            "        .with_default_app(\"stripe\")\n",
            "}\n",
            "\n",
            "fn view(state: kui_agent_permissions::AgentPermissionsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_agent_permissions::AgentPermissionsEvent.Change {\n",
            "            let _ = state.rules[event.index];\n",
            "        }\n",
            "    }\n",
            "    page\n",
            "}"
        );
    }
    if id == "agent-memory" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_memory;\n\n",
            "fn init_state() -> kui_agent_memory::AgentMemoryScreen {\n",
            "    kui_agent_memory::new(\"memory\").with_selected(\"friday\")\n}\n\n",
            "fn view(state: kui_agent_memory::AgentMemoryScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_agent_memory::AgentMemoryEvent.Change {\n",
            if en { "            // Read the updated memory in this frame.\n" } else { "            // 在当前帧读取更新后的记忆。\n" },
            "            let record = state.memories[event.index];\n",
            "            let _ = record.value();\n",
            "        }\n    }\n    page\n}"
        );
    }
    if id == "agent-inbox-board" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_inbox_board;\n\n",
            "fn init_state() -> kui_agent_inbox_board::AgentInboxBoardScreen {\n",
            "    kui_agent_inbox_board::new(\"jobs\").with_open_task(\"migrate\")\n}\n\n",
            "fn view(state: kui_agent_inbox_board::AgentInboxBoardScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_agent_inbox_board::AgentInboxBoardEvent.Create {\n",
            if en { "            // Copy the new task before the next frame.\n" } else { "            // 在下一帧前保存新任务。\n" },
            "            let task = state.tasks[event.index];\n",
            "            let _ = task.task_description();\n",
            "        }\n    }\n    page\n}"
        );
    }
    if id == "agent-inbox" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_inbox;\n\n",
            "fn init_state() -> kui_agent_inbox::AgentInbox {\n",
            "    kui_agent_inbox::new(\"background\").with_open_id(\"migrate\")\n}\n\n",
            "fn view(state: kui_agent_inbox::AgentInbox&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = kui_agent_inbox::render(ui,state);\n",
            "    if state.event == kui_agent_inbox::AgentInboxEvent.Approve {\n",
            "        let _ = state.target();\n",
            "    }\n    page\n}"
        );
    }
    if id == "inbox" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.inbox;\n\n",
            "fn init_state() -> kui_inbox::AgentInboxScreen {\n",
            "    kui_inbox::new(\"decisions\").with_selected(\"queue\")\n}\n\n",
            "fn view(state: kui_inbox::AgentInboxScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event.kind == kui_inbox::AgentInboxEvent.Decide {\n",
            if en { "            // Read the submitted record using event.target before selection advances.\n" }
            else { "            // 用 event.target 查找已提交的记录，当前选中项可能已改变。\n" },
            "            let _ = state.index_of(event.target);\n",
            "        }\n    }\n    page\n}"
        );
    }
    if id == "agent-activity" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.agent_activity;\n\n",
            "fn init_state() -> kui_agent_activity::AgentActivityScreen {\n",
            "    kui_agent_activity::new(\"audit\").with_selected(\"a1\")\n}\n\n",
            "fn view(state: kui_agent_activity::AgentActivityScreen&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let page = state.render(ui);\n",
            "    if state.event == kui_agent_activity::AgentActivityEvent.Undo {\n",
            if en { "        // Keep state.target and call state.revert_undo(id) if the request fails.\n" }
            else { "        // 保存 state.target。请求失败时用 state.revert_undo(id) 恢复记录。\n" },
            "    }\n    page\n}"
        );
    }
    if id == "glow-keyboard" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.glow_keyboard;\n\n",
            "fn init_state() -> kui_glow_keyboard::GlowKeyboard {\n",
            "    kui_glow_keyboard::new(\"hero-keyboard\")\n}\n\n",
            "fn view(state: kui_glow_keyboard::GlowKeyboard&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let el = state.render(ui);\n",
            "    for event in state.events {\n",
            "        if event == kui_glow_keyboard::GlowKeyboardEvent.Submit && state.manual_mode {\n",
            if en { "            // Read state.submitted[..] before rendering the next frame.\n" }
            else { "            // 在下一帧之前读取用户提交的 state.submitted[..]。\n" },
            "        }\n    }\n    el\n}"
        );
    }
    if id == "integration-flow" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.integration_flow;\n\n",
            "fn init_state() -> kui_integration_flow::IntegrationFlow {\n",
            "    kui_integration_flow::new(\"hero-integrations\").with_hub_title(\"Data Analysis\")\n}\n\n",
            "fn view(state: kui_integration_flow::IntegrationFlow&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let el = state.render(ui);\n",
            "    if state.event == kui_integration_flow::IntegrationFlowEvent.Select {\n",
            if en { "        // Use state.selected_id to open the integration.\n" }
            else { "        // 用 state.selected_id 打开对应的集成详情。\n" },
            "    }\n    el\n}"
        );
    }
    if id == "input" || id == "textarea" || id == "password-field" || id == "search-field" || id == "password-strength" {
        let init = if id == "input" { "new(\"project\", \"Project name\").with_description(\"A short descriptive name.\")" }
            else if id == "textarea" { "new(\"note\", \"Project note\").with_placeholder(\"Write a note\")" }
            else if id == "search-field" { "new(\"query\", \"Search projects\").with_placeholder(\"Search by name\")" }
            else if id == "password-field" { "new(\"access\", \"Access key\").with_description(\"Use at least 8 characters.\")" }
            else { "new(\"password\", \"New password\")" };
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.",stem,";\n\n",
            if en { "// Keep the control between frames to preserve the selection and undo history.\n" }
            else { "// 跨帧保留同一个实例，延续选区和撤销历史。\n" },
            "fn init_state() -> ",ns,"::",rtype," {\n    ",ns,"::",init,"\n}\n\n",
            "fn view(state: ",ns,"::",rtype,"&, ui: kui_ui::Ui&) -> kui_ui::El, ",ns,
            if id == "password-strength" { "::StrengthEvent" } else { "::FieldEvent" },
            " {\n    state.render(ui)\n}"
        );
    }
    if id == "user-menu" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.user_menu;\n",
            "\n",
            "fn init_state() -> kui_user_menu::UserMenu {\n",
            "    let user = kui_user_menu::account_new(\"Emma Collins\", \"emma@example.com\", \"Pro\");\n",
            "    kui_user_menu::new(\"account\", user).show_name()\n",
            "}\n",
            "\n",
            "fn view(state: kui_user_menu::UserMenu&, ui: kui_ui::Ui&) -> kui_ui::El, kui_user_menu::AccountEvent {\n",
            "    let links: kui::MenuItem[1] = [kui::MenuItem {id:\"profile\", label:\"Profile\"}];\n",
            "    state.render(ui, links)\n",
            "}\n",
            "\n",
            "fn on_sign_out_result(state: kui_user_menu::UserMenu&, ui: kui_ui::Ui&, ok: bool) {\n",
            "    state.finish_sign_out(ui, ok);\n",
            "}"
        );
    }
    if id == "dropdown-menu" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.dropdown_menu;\n",
            "\n",
            "fn init_state() -> kui_dropdown_menu::DropdownMenu {\n",
            "    kui_dropdown_menu::new(\"project\", \"Project actions\").with_icon(kui::Glyph.More)\n",
            "}\n",
            "\n",
            "fn view(state: kui_dropdown_menu::DropdownMenu&, ui: kui_ui::Ui&) -> kui_ui::El, kui_dropdown_menu::MenuSelection {\n",
            "    let items: kui::MenuItem[1] = [kui::MenuItem {id:\"edit\", label:\"Edit\"}];\n",
            "    state.render(ui, items)\n",
            "}"
        );
    }
    if id == "context-menu" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.context_menu;\n",
            "\n",
            "fn init_state() -> kui_context_menu::ContextMenu {\n",
            "    kui_context_menu::new(\"project\", \"Project actions\")\n",
            "}\n",
            "\n",
            "fn view(state: kui_context_menu::ContextMenu&, ui: kui_ui::Ui&) -> kui_ui::El, kui_context_menu::MenuSelection {\n",
            "    let items: kui::MenuItem[1] = [kui::MenuItem {id:\"edit\", label:\"Edit\"}];\n",
            "    state.render(ui, items, kui_ui::text_el(ui, \"Project\"))\n",
            "}"
        );
    }
    if id == "swipe-actions" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.swipe_actions;\n",
            "\n",
            "fn init_state() -> kui_swipe_actions::SwipeActions {\n",
            "    var list = kui_swipe_actions::new(\"mail\", \"Inbox\");\n",
            "    var row = kui_swipe_actions::SwipeRow {id:\"m1\", label:\"Launch\"};\n",
            "    row.leading.push(kui_swipe_actions::action_new(\"save\", \"Archive\", kui::Glyph.Archive));\n",
            "    let _ = list.add_row(row);\n",
            "    list\n",
            "}\n",
            "\n",
            "fn view(state: kui_swipe_actions::SwipeActions&, ui: kui_ui::Ui&) -> kui_ui::El, kui_swipe_actions::SwipeSelection {\n",
            "    let bodies: kui_ui::El[1] = [kui_ui::text_el(ui, \"Launch\")];\n",
            "    state.render(ui, bodies)\n",
            "}"
        );
    }
    if id == "reactions" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.reactions;\n",
            "\n",
            "fn init_state() -> kui_reactions::Reactions {\n",
            "    let options: kui_reactions::ReactionOption[..16] = [\n",
            "        kui_reactions::ReactionOption {id:\"like\", label:\"Like\", icon:kui::Glyph.Like},\n",
            "    ];\n",
            "    let votes: kui_reactions::Reaction[..16] = [\n",
            "        kui_reactions::Reaction {id:\"like\", count:3, reacted:false},\n",
            "    ];\n",
            "    kui_reactions::new(\"votes\", options, votes)\n",
            "}\n",
            "\n",
            "fn view(state: kui_reactions::Reactions&, ui: kui_ui::Ui&) -> kui_ui::El, kui_reactions::ReactionChanged {\n",
            "    state.render(ui)\n",
            "}"
        );
    }
    if id == "theme-switch" || id == "theme-switch-split" || id == "theme-switch-eclipse" || id == "theme-switch-rise" {
        let mode = if id == "theme-switch-split" { "Split" } else if id == "theme-switch-eclipse" { "Eclipse" }
            else if id == "theme-switch-rise" { "Rise" } else { "Reveal" };
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.theme_switch;\n\n",
            "fn init_state() -> kui_theme_switch::ThemeSwitch {\n",
            "    kui_theme_switch::new(\"appearance\")\n        .with_mode(kui_theme_switch::ThemeTransition.",mode,")\n}\n\n",
            "fn view(state: kui_theme_switch::ThemeSwitch&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    let el, requested = state.render(ui);\n    if requested {\n",
            if en { "        // A host animation can also use state.request.mode and state.request.trigger.\n" }
            else { "        // 整页过渡还可读取 state.request.mode 和 state.request.trigger。\n" },
            "        kui::theme_global_mut().set_mode(state.request.next);\n        kui::sync_theme_to_ui(ui);\n",
            "        ui.request_animation_frame();\n    }\n    el\n}"
        );
    }
    if id == "icon-morph" || id == "confirm-morph" || id == "hold-to-confirm" {
        let icon = id == "icon-morph";
        let confirm = id == "confirm-morph";
        let ctor = if icon { "::new(\"player\", kui::Glyph.Play, kui::Glyph.Pause, \"Play\", \"Pause\")\n        .with_captions(\"Paused\", \"Playing\")" }
            else if confirm { "::new(\"remove\", \"Delete project\", \"Delete project?\")" }
            else { "::new(\"remove\", \"Hold to delete\")\n        .with_duration(1.2).with_done_label(\"Deleted\")" };
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.",stem,";\n\n",
            if en { "// Keep this state across frames.\n" } else { "// 每个实例只初始化一次。\n" },
            "fn init_state() -> ",ns,"::",rtype," {\n    ",ns,ctor,"\n}\n\n",
            "fn view(state: ",ns,"::",rtype,"&, ui: kui_ui::Ui&) -> kui_ui::El, bool {\n",
            if confirm {
                if en { "    // When started, retain state.request.ticket and state.request.intent.\n" }
                else { "    // 返回 true 时保存 state.request.ticket 和 state.request.intent。\n" }
            } else if icon {
                if en { "    // On activation read state.requested.\n" } else { "    // 激活时读取 state.requested。\n" }
            } else {
                if en { "    // Only the completion frame returns true.\n" } else { "    // 仅按满的那一帧返回 true。\n" }
            },
            "    state.render(ui)\n}",
            if confirm {
                "\n\nfn finish(state: kui_confirm_morph::ConfirmMorph&, ticket: u64, ok: bool) -> bool {\n    if !state.complete(ticket, ok) { return false; }\n    if ok { state.set_available(state.request.intent == kui_confirm_morph::Intent.Undo); }\n    true\n}"
            } else { "" }
        );
    }
    if id == "split-button" || id == "copy-button" {
        let split = id == "split-button";
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.",stem,";\n\n",
            if en { "// Initialize once per control.\n" } else { "// 每个实例只初始化一次。\n" },
            "fn init_state() -> ",ns,"::",rtype," {\n    ",ns,
            if split { "::new(\"publishing\", \"Publish\")" } else { "::new(\"invite\", \"KUI-4821\", \"Copy invite code\").icon_only()" },
            "\n}\n\nfn view(state: ",ns,"::",rtype,"&, ui: kui_ui::Ui&) -> kui_ui::El, ",
            if split { "bool {\n    state.render(ui)\n}" } else { "kui_copy_button::CopyOutcome {\n    state.render_result(ui)\n}" }
        );
    }
    if id == "button-group" || id == "floating-button-group" || id == "expanding-button-group" {
        let joined = id == "button-group";
        let floating = id == "floating-button-group";
        let method = if joined { "render_group" } else if floating { "render_tray" } else { "render_strip" };
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.",stem,";\n\n",
            "fn view(ui: kui_ui::Ui&) -> kui_ui::El, i64 {\n",
            "    let actions: ",ns,"::Segment[2] = [\n",
            "        ",ns,"::Segment { id: \"save\", label: \"Save\", ",
            if joined { "icon: kui::Glyph.Save, has_icon: true" } else if floating { "icon: kui::Glyph.Save" } else { "ack_label: \"Saved\", icon: kui::Glyph.Save" },
            " },\n        ",ns,"::Segment { id: \"pin\", label: \"Pin\", ",
            if joined { "icon: kui::Glyph.Pin, has_icon: true" } else if floating { "icon: kui::Glyph.Pin, toggle: true" } else { "ack_label: \"Pinned\", icon: kui::Glyph.Pin" },
            " },\n    ];\n    ",ns,"::new(\"tools\").",method,"(ui, actions)\n}"
        );
    }
    if id == "action-button" || id == "action-swap" {
        return str(
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.", stem, ";\n\n",
            if en { "// Keep the same state across frames.\n" } else { "// 每个实例只初始化一次。\n" },
            "fn init_state() -> ",ns,"::",rtype," {\n",
            "    ",ns,"::new(\"",id,"\")\n}\n\n",
            "fn view(state: ",ns,"::",rtype,"&, ui: kui_ui::Ui&) -> kui_ui::El, i64 {\n",
            "    let el, started = state.render(ui);\n",
            "    return el, if started { state.commit.ticket } else { 0 };\n}\n\n",
            if en { "// Return a nonzero ticket with the result of the request.\n" }
            else { "// 请求结束时，传回发起请求时取得的非零编号。\n" },
            "fn finish(state: ",ns,"::",rtype,"&, ticket: i64, ok: bool) -> bool {\n",
            "    state.complete(ticket, ok)\n}"
        );
    }
    if id == "workflow-builder" || id == "kanban" || id == "run-inspector" || id == "revenue-chat" || id == "live-session" || id == "mission-timeline" || id == "mission-control" || id == "client-context" || id == "invoice-credit" || id == "agent-gallery" || id == "app-directory" || id == "kpi-board" || id == "metrics-dashboard"
        || id == "task-board" || id == "pricing-plans" {
        return str(
            "import std;\n",
            "import kgpui from \"./kui/vendor/kgpui\";\n",
            "import kui from \"./kui/registry\";\n",
            "import kui.components.", stem, ";\n\n",
            if en { "// Initialize once per instance and keep the state between frames.\n" }
            else { "// 每个实例初始化一次，保留状态供后续帧使用。\n" },
            "fn init_state() -> ", ns, "::", rtype, " {\n",
            "    ", ns, "::new(\"", id, "\")\n",
            "}\n\n",
            "fn view(state: ", ns, "::", rtype, "&, ui: kui_ui::Ui&) -> kui_ui::El {\n",
            "    state.render(ui)\n",
            "}"
        );
    }
    str(
        "import std;\n",
        "import kgpui from \"./kui/vendor/kgpui\";\n",
        "import kui from \"./kui/registry\";\n",
        "import kui.components.", stem, ";\n\n",
        "// ", rtype, " — pure K component powered by official kense-labs/KGPUI\n",
        "fn view(ui: kui_ui::Ui&) -> kui_ui::El {\n",
        "    var state = ", ns, "::new(\"", id, "\");\n",
        "    ", ns, "::render(state, ui)\n",
        "}"
    )
}

fn docs_replace(buf: u8[>..]&, from: const u8[:], to: const u8[:]) {
    let next = replace_all(buf, from, to);
    buf.resize(0);
    buf.append(next);
}

fn docs_replace_generic(buf: u8[>..]&, open_pat: const u8[:], suffix: const u8[:]) {
    var out: u8[>..] = [];
    var i: i64 = 0;
    let n = buf.len;
    let m = open_pat.len;
    while i < n {
        var matched = false;
        if i + m <= n {
            matched = true;
            for k in 0..m {
                if buf[i + k] != open_pat[k] { matched = false; break; }
            }
        }
        if matched {
            var depth: i32 = 1;
            var j = i + m;
            while j < n && depth > 0 {
                if buf[j] == '<' { depth += 1; }
                else if buf[j] == '>' { depth -= 1; }
                if depth > 0 { j += 1; }
            }
            if depth == 0 {
                out.append(buf[i + m..j]);
                out.append(suffix);
                i = j + 1;
                continue;
            }
        }
        out.push(buf[i]);
        i += 1;
    }
    buf.resize(0);
    buf.append(out);
}

fn docs_k_type(src: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(src);
    docs_replace(out, "impl IntoIterator<Item = impl Into<SharedString>>", "(const u8[:])[:]");
    docs_replace(out, "impl Into<SharedString>", "const u8[:]");
    docs_replace(out, "impl Into<ElementId>", "const u8[:]");
    docs_replace(out, "impl IntoElement", "kui_ui::El");
    docs_replace(out, "impl Fn(&mut Window, &mut App) -> AnyElement", "fn(kui_ui::Ui&) -> kui_ui::El");
    docs_replace(out, "impl Fn(&mut Window, &mut App)", "fn(kui_ui::Ui&)");
    docs_replace(out, ", &mut Window, &mut Context<Self>", ", kui_ui::Ui&");
    docs_replace(out, "&mut Window, &mut Context<Self>", "kui_ui::Ui&");
    docs_replace(out, ", &Window, &mut Context<Self>", ", kui_ui::Ui&");
    docs_replace(out, ", &mut Context<Self>", ", kui_ui::Ui&");
    docs_replace(out, "&mut Context<Self>", "kui_ui::Ui&");
    docs_replace(out, ", &mut App", ", kui_ui::Ui&");
    docs_replace(out, "&mut App", "kui_ui::Ui&");
    docs_replace(out, "&mut Window", "kui_ui::Ui&");
    docs_replace(out, "&mut self", "Self&");
    docs_replace(out, "&self", "const Self&");
    docs_replace(out, "SharedString", "const u8[:]");
    docs_replace(out, "ElementId", "const u8[:]");
    docs_replace(out, "AnyElement", "kui_ui::El");
    docs_replace(out, "&str", "const u8[:]");
    docs_replace(out, "usize", "i64");
    docs_replace_generic(out, "Vec<", "[]");
    docs_replace_generic(out, "Option<", "?");
    docs_replace_generic(out, "Entity<", "&");
    out
}

fn docs_k_prose(src: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(src);
    docs_replace(out, "crate::ui::components::", "ui::components::");
    docs_replace(out, "crate::ui::", "ui::");
    docs_replace(out, "crate::", "app::");
    out
}

fn docs_component_article(db: const DocsDb&, e: DocEntry, en: bool, revision: const u8[:]) -> u8[>..] {
    let id = db_str(db, e.id);
    let grp = db_str(db, e.group);
    let title = if en { db_str(db, e.title_en) } else { db_str(db, e.title_zh) };
    let lead = if en { db_str(db, e.lead_en) } else { db_str(db, e.lead_zh) };
    let rule = if en { db_str(db, e.rule_en) } else { db_str(db, e.rule_zh) };
    let stem = replace_all(id, "-", "_");
    let file = str(stem, ".k");
    let usage = docs_k_usage_snippet(id, stem, db_str(db, e.rust_type), en);
    let example = docs_code_panel(file, usage, en);
    let sec_key = if is_screen_group(grp) { "sidebar.screens" } else { "sidebar.components" };
    let crumb = str(docs_label(db, sec_key, en), " · ", docs_label(db, str("sidebar.group.", grp), en));

    var html: u8[>..] = [];
    html.append(str(
        "<article class=\"doc\" data-doc-id=\"", id, "\"><p class=\"muted crumb\">", crumb, "</p><h1>", esc(title),
        "</h1><p class=\"muted lead\">", esc(lead), " <a href=\"/md/", id, ".md\">/md/", id, ".md</a></p>",
        docs_stage(db, e, en, revision, example),
        "<h2>", tr(en, "Keyboard and interaction", "键盘与操作"), "</h2><p>", esc(rule), "</p>"
    ));

    // When / Not lists
    if e.has_copy {
        let ws = if en { e.copy_when_en_start } else { e.copy_when_zh_start };
        let wc = if en { e.copy_when_en_count } else { e.copy_when_zh_count };
        if wc > 0 {
            html.append(str("<h2>", docs_label(db, "button.when", en), "</h2><ul>"));
            for i in 0..(wc as i64) { html.append(str("<li>", esc(db_str(db, db.str_list[ws + i])), "</li>")); }
            html.append("</ul>");
        }
        let ns = if en { e.copy_not_en_start } else { e.copy_not_zh_start };
        let nc = if en { e.copy_not_en_count } else { e.copy_not_zh_count };
        if nc > 0 {
            html.append(str("<h2>", docs_label(db, "button.not", en), "</h2><ul>"));
            for i in 0..(nc as i64) { html.append(str("<li>", esc(db_str(db, db.str_list[ns + i])), "</li>")); }
            html.append("</ul>");
        }
    } else {
        let when_sp = if en { e.when_en } else { e.when_zh };
        let when_s = if when_sp.len > 0 { db_str(db, when_sp) } else { lead };
        html.append(str("<h2>", docs_label(db, "button.when", en), "</h2><ul><li>", esc(when_s), "</li></ul>"));
        let av_sp = if en { e.avoid_en } else { e.avoid_zh };
        if av_sp.len > 0 || grp == "buttons" {
            html.append(str("<h2>", docs_label(db, "button.not", en), "</h2><ul>"));
            if av_sp.len > 0 { html.append(str("<li>", esc(db_str(db, av_sp)), "</li>")); }
            if grp == "buttons" { html.append(str("<li>", esc(tr(en, "Use Button for a simple synchronous command.", "单一同步命令可直接使用基础按钮。")), "</li>")); }
            html.append("</ul>");
        }
    }

    let lib_install = "import kgpui from \"./kui/vendor/kgpui\";\nimport kui from \"./kui/registry\";";
    let cli_install = if id == "button" { str("kui init\nkui add button") } else { str("kui add ", id) };
    let api_lead = if e.has_copy {
        if en { db_str(db, e.copy_api_lead_en) } else { db_str(db, e.copy_api_lead_zh) }
    } else {
        let ap = if en { e.api_en } else { e.api_zh };
        if ap.len > 0 { db_str(db, ap) } else { rule }
    };

    html.append(str(
        "<h2>", docs_label(db, "button.install", en), "</h2><h3>", docs_label(db, "docs.install.library", en), "</h3>",
        docs_code_panel("k", lib_install, en),
        "<p>", esc(docs_label(db, "docs.install.library.body", en)), "</p><h3>", docs_label(db, "docs.install.cli", en), "</h3><p>",
        esc(docs_label(db, "docs.install.cli.body", en)), "</p>",
        docs_code_panel("shell", cli_install, en),
        "<h2>", docs_label(db, "button.usage", en), "</h2><p class=\"muted usage-lead\">", docs_label(db, "button.usage.lead", en), "</p>",
        example,
        "<h2>", docs_label(db, "button.api", en), "</h2><h3><code>", esc(db_str(db, e.rust_type)), "</code></h3><p class=\"muted usage-lead\">", esc(api_lead), "</p>"
    ));

    // Props table
    let lp = docs_label(db, "button.props.prop", en);
    let lt = docs_label(db, "button.props.type", en);
    let ld = docs_label(db, "button.props.default", en);
    let ldesc = docs_label(db, "button.props.desc", en);
    html.append(str(
        "<div class=\"props\" role=\"table\" aria-label=\"", docs_label(db, "button.props", en),
        "\"><div class=\"row head\" role=\"row\"><span role=\"columnheader\">", lp,
        "</span><span role=\"columnheader\">", lt, "</span><span role=\"columnheader\">", ld,
        "</span><span role=\"columnheader\">", ldesc, "</span></div>"
    ));
    if e.has_copy {
        let ps = if en { e.copy_props_en_start } else { e.copy_props_zh_start };
        let pc = if en { e.copy_props_en_count } else { e.copy_props_zh_count };
        for i in 0..(pc as i64) {
            let pr = db.prop_list[ps + i];
            let dv = db_str(db, pr.def_val);
            let def_html = if dv.len == 0 { str("<span class=\"dash\">–</span>") } else { str("<code class=\"type\">", esc(dv), "</code>") };
            html.append(str(
                "<div class=\"row\" role=\"row\"><span role=\"cell\" class=\"name\"><code>", esc(db_str(db, pr.name)),
                "</code></span><span role=\"cell\" data-label=\"", lt, "\"><code class=\"type\">", esc(docs_k_type(db_str(db, pr.ty))),
                "</code></span><span role=\"cell\" data-label=\"", ld, "\">", def_html,
                "</span><span role=\"cell\" class=\"desc\" data-label=\"", ldesc, "\">", esc(db_str(db, pr.desc)), "</span></div>"
            ));
        }
    } else {
        html.append(str(
            "<div class=\"row\" role=\"row\"><span role=\"cell\" class=\"name\"><code>", esc(db_str(db, e.method)),
            "</code></span><span role=\"cell\" data-label=\"", lt, "\"><code class=\"type\">", esc(docs_k_type(db_str(db, e.signature))),
            "</code></span><span role=\"cell\" data-label=\"", ld, "\"><span class=\"dash\">–</span></span><span role=\"cell\" class=\"desc\" data-label=\"", ldesc, "\">", esc(api_lead), "</span></div>"
        ));
        let ev_s = db_str(db, e.event);
        if ev_s.len > 0 {
            html.append(str(
                "<div class=\"row\" role=\"row\"><span role=\"cell\" class=\"name\"><code>event</code></span><span role=\"cell\" data-label=\"", lt,
                "\"><code class=\"type\">", esc(docs_k_type(ev_s)), "</code></span><span role=\"cell\" data-label=\"", ld,
                "\"><span class=\"dash\">–</span></span><span role=\"cell\" class=\"desc\" data-label=\"", ldesc, "\">",
                esc(if id == "action-button" || id == "action-swap" { tr(en, "When render returns true, read the request ticket and the target state.", "render 返回 true 时读取请求编号和目标状态。") }
                else if id == "split-button" { tr(en,"On activation, last_action is 0 for the main command or the one-based menu index.","触发时 last_action 为 0 表示主操作，菜单项从 1 开始编号。") }
                else if id == "copy-button" { tr(en,"Read Copied or Failed on completion. Other frames return None.","写入完成时返回 Copied 或 Failed，其他帧返回 None。") }
                else if id == "button-group" || id == "floating-button-group" || id == "expanding-button-group" { tr(en,"Indices start at 0. A value of -1 means no activation.","下标从 0 开始，-1 表示未触发。") }
                else { tr(en, "Subscribe on the control entity.", "订阅控件实体事件。") }), "</span></div>"
            ));
        }
    }
    html.append("</div>");

    // Motion & AI sections
    html.append(str("<h2>", docs_label(db, "button.motion", en), "</h2><ul>"));
    if e.has_copy {
        let ms = if en { e.copy_motion_en_start } else { e.copy_motion_zh_start };
        let mc = if en { e.copy_motion_en_count } else { e.copy_motion_zh_count };
        for i in 0..(mc as i64) { html.append(str("<li>", esc(docs_k_prose(db_str(db, db.str_list[ms + i]))), "</li>")); }
    } else {
        let m = if en { db_str(db, e.motion_en) } else { db_str(db, e.motion_zh) };
        if m.len > 0 { html.append(str("<li>", esc(m), "</li>")); }
        if grp == "buttons" {
            html.append(str("<li>", esc(tr(en, "The control uses the host theme’s radius.md (8px by default).", "控件使用宿主主题的 radius.md，默认 8px。")), "</li>"));
        }
    }
    html.append(str("</ul><h2>", docs_label(db, "button.ai", en), "</h2><ul>"));
    if e.has_copy {
        let as_ = if en { e.copy_ai_en_start } else { e.copy_ai_zh_start };
        let ac = if en { e.copy_ai_en_count } else { e.copy_ai_zh_count };
        for i in 0..(ac as i64) { html.append(str("<li>", esc(docs_k_prose(db_str(db, db.str_list[as_ + i]))), "</li>")); }
    } else {
        html.append(str("<li>", esc(lib_install), "</li><li><code>kui add ", esc(id), "</code></li>"));
    }
    html.append("</ul></article>");
    html
}

fn docs_guide_article(db: const DocsDb&, id: const u8[:], en: bool) -> u8[>..] {
    var html: u8[>..] = [];
    html.append(str(
        "<article class=\"doc guide\" data-doc-id=\"", id, "\"><p class=\"muted crumb\">",
        docs_label(db, "docs.crumb", en), "</p><h1>", docs_title(db, id, en),
        "</h1><p class=\"muted lead\">", docs_description(db, id, en), "</p>"
    ));
    let lib_install = "import kgpui from \"./kui/vendor/kgpui\";\nimport kui from \"./kui/registry\";";
    let cli_install = "kui init\nkui add button";
    if id == "docs" {
        html.append(str("<h2>", docs_label(db, "docs.intro.what", en), "</h2><p>", docs_label(db, "docs.intro.what.body", en), "</p><h2>", docs_label(db, "docs.intro.org", en), "</h2><ul>"));
        let org_keys: (const u8[:])[3] = ["docs.intro.org.f", "docs.intro.org.c", "docs.intro.org.p"];
        for k in org_keys { html.append(str("<li>", docs_label(db, k, en), "</li>")); }
        html.append(str("</ul><h2>", docs_label(db, "docs.intro.read", en), "</h2><ul>"));
        let r_keys: (const u8[:])[4] = ["docs.intro.read.1", "docs.intro.read.2", "docs.intro.read.3", "docs.intro.read.4"];
        for k in r_keys { html.append(str("<li>", esc(docs_label(db, k, en)), "</li>")); }
        html.append(str(
            "</ul><h2>", docs_label(db, "docs.intro.next", en), "</h2><ul><li><a href=\"", docs_route("installation", en), "\">", docs_title(db, "installation", en),
            "</a></li><li><a href=\"", docs_route("button", en), "\">Button</a></li><li><a href=\"", docs_route("ai", en), "\">", docs_title(db, "ai", en), "</a></li></ul>"
        ));
    } else if id == "installation" {
        html.append(str(
            "<h2>", docs_label(db, "docs.install.library", en), "</h2>", docs_code_panel("k", lib_install, en),
            "<p>", esc(docs_label(db, "docs.install.library.body", en)), "</p><h2>", docs_label(db, "docs.install.features", en), "</h2><p>",
            esc(docs_label(db, "docs.install.features.body", en)), "</p><h2>", docs_label(db, "docs.install.cli", en), "</h2><p>",
            esc(docs_label(db, "docs.install.cli.body", en)), "</p>", docs_code_panel("shell", str(cli_install, "\nkui doctor"), en),
            "<h2>", docs_label(db, "docs.install.hosts", en), "</h2><ul><li>", esc(docs_label(db, "docs.install.host.desktop", en)), "</li><li>", esc(docs_label(db, "docs.install.host.wasm", en)),
            "</li></ul><h2>", docs_label(db, "docs.install.also", en), "</h2><ul><li>AGENTS.md · DESIGN.md · docs/PLATFORMS.md</li><li><a href=\"", docs_route("ai", en), "\">", docs_title(db, "ai", en), "</a> · <a href=\"/llms.txt\">llms.txt</a></li></ul>"
        ));
    } else {
        html.append(str(
            "<h2>", docs_label(db, "ai.start", en), "</h2><ol><li><a href=\"/llms.txt\"><code>/llms.txt</code></a></li><li><a href=\"/md/button.md\"><code>/md/button.md</code></a></li><li><a href=\"", docs_route("installation", en), "\">", docs_title(db, "installation", en), "</a></li><li>AGENTS.md</li></ol>",
            "<h2>", docs_label(db, "ai.install", en), "</h2>", docs_code_panel("k", lib_install, en),
            "<p>", esc(docs_label(db, "docs.install.library.body", en)), "</p><h3>", docs_label(db, "docs.install.cli", en), "</h3><p>",
            esc(docs_label(db, "docs.install.cli.body", en)), "</p>", docs_code_panel("shell", cli_install, en),
            "<h2>", docs_label(db, "ai.registry", en), "</h2><ul><li><a href=\"/r/catalog.json\"><code>/r/catalog.json</code></a></li><li><a href=\"/r/button.json\"><code>/r/button.json</code></a></li><li><a href=\"/r/kui-foundation.json\"><code>/r/kui-foundation.json</code></a></li></ul>",
            "<h2>", docs_label(db, "ai.rules", en), "</h2><ul>"
        ));
        let ar: (const u8[:])[4] = ["ai.rule.1", "ai.rule.2", "ai.rule.3", "ai.rule.4"];
        for k in ar { html.append(str("<li>", esc(docs_label(db, k, en)), "</li>")); }
        html.append("</ul>");
    }
    html.append("</article>");
    html
}

fn library_category(g: const u8[:]) -> const u8[:] {
    if g == "agent-systems" || g == "pro-agents" || g == "intelligence" || g == "activity" { return "agents"; }
    if g == "blocks" || g == "workspace" || g == "cards" || g == "tables" { return "blocks"; }
    if is_screen_group(g) { return "screens"; }
    if g == "pro-motion" || g == "illustrations" || g == "theme-switches" || g == "gestures" || g == "text-effects" || g == "media" { return "motion"; }
    if g == "charts" || g == "progress" { return "charts"; }
    "controls"
}

fn library_thumb(id: const u8[:], grp: const u8[:]) -> const u8[:] {
    if id == "approval-card" || id == "agent-checkpoint" || id == "agent-steer" || id == "confirm-popover" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"44\" y=\"12\" width=\"108\" height=\"16\" rx=\"8\" fill=\"currentColor\" fill-opacity=\".07\" stroke=\"currentColor\" stroke-opacity=\".22\"/><circle cx=\"32\" cy=\"20\" r=\"6\" fill=\"currentColor\" fill-opacity=\".45\"/><rect x=\"34\" y=\"34\" width=\"152\" height=\"46\" rx=\"9\" fill=\"currentColor\" fill-opacity=\".06\" stroke=\"currentColor\" stroke-opacity=\".28\"/><rect x=\"46\" y=\"44\" width=\"64\" height=\"6\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".38\"/><rect x=\"148\" y=\"42\" width=\"26\" height=\"10\" rx=\"5\" fill=\"currentColor\" fill-opacity=\".18\"/><rect x=\"140\" y=\"64\" width=\"34\" height=\"10\" rx=\"5\" fill=\"currentColor\" fill-opacity=\".62\"/></svg>";
    }
    if id == "app-directory" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"20\" y=\"12\" width=\"180\" height=\"14\" rx=\"5\" stroke=\"currentColor\" stroke-opacity=\".22\"/><rect x=\"20\" y=\"34\" width=\"86\" height=\"22\" rx=\"6\" fill=\"currentColor\" fill-opacity=\".06\" stroke=\"currentColor\" stroke-opacity=\".24\"/><rect x=\"114\" y=\"34\" width=\"86\" height=\"22\" rx=\"6\" fill=\"currentColor\" fill-opacity=\".06\" stroke=\"currentColor\" stroke-opacity=\".24\"/><rect x=\"20\" y=\"62\" width=\"86\" height=\"20\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".18\"/><rect x=\"114\" y=\"62\" width=\"86\" height=\"20\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".18\"/><rect x=\"28\" y=\"40\" width=\"10\" height=\"10\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".48\"/><rect x=\"122\" y=\"40\" width=\"10\" height=\"10\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".32\"/></svg>";
    }
    if id == "cost-waterfall" || id == "trace-waterfall" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"20\" y=\"14\" width=\"180\" height=\"64\" rx=\"7\" stroke=\"currentColor\" stroke-opacity=\".24\"/><rect x=\"84\" y=\"24\" width=\"96\" height=\"7\" rx=\"3.5\" fill=\"currentColor\" fill-opacity=\".48\"/><rect x=\"96\" y=\"38\" width=\"44\" height=\"6\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".32\"/><rect x=\"132\" y=\"51\" width=\"36\" height=\"6\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".26\"/><rect x=\"156\" y=\"63\" width=\"26\" height=\"6\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".38\"/><path d=\"M32 27h36M38 41h34M38 54h30M32 66h38\" stroke=\"currentColor\" stroke-opacity=\".28\" stroke-width=\"2\" stroke-linecap=\"round\"/></svg>";
    }
    if grp == "agent-systems" || grp == "pro-agents" || grp == "intelligence" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"86\" y=\"28\" width=\"48\" height=\"36\" rx=\"8\" fill=\"currentColor\" fill-opacity=\".08\" stroke=\"currentColor\" stroke-opacity=\".28\"/><circle cx=\"110\" cy=\"46\" r=\"7\" fill=\"currentColor\" fill-opacity=\".55\"/><rect x=\"20\" y=\"16\" width=\"38\" height=\"24\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"20\" y=\"52\" width=\"38\" height=\"24\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"162\" y=\"16\" width=\"38\" height=\"24\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"162\" y=\"52\" width=\"38\" height=\"24\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".2\"/><path d=\"M58 28h14v14h14M58 64h14V50h14M134 42h14V28h14M134 50h14v14h14\" stroke=\"currentColor\" stroke-opacity=\".26\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>";
    }
    if grp == "blocks" || grp == "workspace" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"18\" y=\"12\" width=\"56\" height=\"28\" rx=\"6\" fill=\"currentColor\" fill-opacity=\".05\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"82\" y=\"12\" width=\"56\" height=\"28\" rx=\"6\" fill=\"currentColor\" fill-opacity=\".05\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"146\" y=\"12\" width=\"56\" height=\"28\" rx=\"6\" fill=\"currentColor\" fill-opacity=\".05\" stroke=\"currentColor\" stroke-opacity=\".2\"/><rect x=\"18\" y=\"48\" width=\"184\" height=\"32\" rx=\"6\" stroke=\"currentColor\" stroke-opacity=\".22\"/><path d=\"M28 70c18-2 26-12 44-10s24 8 42-4 28-6 48-2 18 4 30 0\" stroke=\"currentColor\" stroke-opacity=\".45\" stroke-width=\"1.5\" stroke-linecap=\"round\"/></svg>";
    }
    if is_screen_group(grp) {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"16\" y=\"10\" width=\"188\" height=\"72\" rx=\"7\" stroke=\"currentColor\" stroke-opacity=\".24\"/><path d=\"M64 10v72\" stroke=\"currentColor\" stroke-opacity=\".18\"/><rect x=\"23\" y=\"18\" width=\"34\" height=\"7\" rx=\"3.5\" fill=\"currentColor\" fill-opacity=\".14\"/><rect x=\"23\" y=\"31\" width=\"28\" height=\"5\" rx=\"2.5\" fill=\"currentColor\" fill-opacity=\".08\"/><rect x=\"23\" y=\"41\" width=\"32\" height=\"5\" rx=\"2.5\" fill=\"currentColor\" fill-opacity=\".08\"/><rect x=\"76\" y=\"20\" width=\"114\" height=\"24\" rx=\"5\" fill=\"currentColor\" fill-opacity=\".06\" stroke=\"currentColor\" stroke-opacity=\".18\"/><rect x=\"76\" y=\"52\" width=\"54\" height=\"20\" rx=\"5\" stroke=\"currentColor\" stroke-opacity=\".16\"/><rect x=\"136\" y=\"52\" width=\"54\" height=\"20\" rx=\"5\" stroke=\"currentColor\" stroke-opacity=\".16\"/></svg>";
    }
    if grp == "pro-motion" || grp == "illustrations" || grp == "theme-switches" || grp == "gestures" || grp == "text-effects" || grp == "media" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"64\" y=\"16\" width=\"92\" height=\"54\" rx=\"10\" transform=\"rotate(-4 110 43)\" fill=\"currentColor\" fill-opacity=\".04\" stroke=\"currentColor\" stroke-opacity=\".18\"/><rect x=\"68\" y=\"22\" width=\"92\" height=\"54\" rx=\"10\" fill=\"currentColor\" fill-opacity=\".08\" stroke=\"currentColor\" stroke-opacity=\".32\"/><path d=\"M82 40h42M82 50h58M82 60h30\" stroke=\"currentColor\" stroke-opacity=\".36\" stroke-width=\"2\" stroke-linecap=\"round\"/><circle cx=\"144\" cy=\"38\" r=\"6\" fill=\"currentColor\" fill-opacity=\".22\"/></svg>";
    }
    if grp == "charts" || grp == "progress" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><path d=\"M22 72h176\" stroke=\"currentColor\" stroke-opacity=\".16\"/><path d=\"M26 62c22-4 32-24 54-20s28 14 50-8 34-14 64-18\" stroke=\"currentColor\" stroke-opacity=\".55\" stroke-width=\"1.75\" stroke-linecap=\"round\"/><path d=\"M26 68c24-2 36-10 58-8s32 4 54-6 30-6 56-8\" stroke=\"currentColor\" stroke-opacity=\".24\" stroke-width=\"1.35\" stroke-dasharray=\"3 3\" stroke-linecap=\"round\"/><circle cx=\"130\" cy=\"34\" r=\"3.5\" fill=\"currentColor\" fill-opacity=\".75\"/></svg>";
    }
    if grp == "tables" || grp == "cards" || grp == "activity" {
        return "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"20\" y=\"14\" width=\"180\" height=\"64\" rx=\"7\" stroke=\"currentColor\" stroke-opacity=\".22\"/><path d=\"M20 32h180M20 50h180M20 66h180\" stroke=\"currentColor\" stroke-opacity=\".12\"/><rect x=\"30\" y=\"21\" width=\"38\" height=\"5\" rx=\"2.5\" fill=\"currentColor\" fill-opacity=\".26\"/><rect x=\"30\" y=\"39\" width=\"56\" height=\"5\" rx=\"2.5\" fill=\"currentColor\" fill-opacity=\".18\"/><rect x=\"30\" y=\"56\" width=\"48\" height=\"5\" rx=\"2.5\" fill=\"currentColor\" fill-opacity=\".18\"/><rect x=\"158\" y=\"37\" width=\"30\" height=\"9\" rx=\"4.5\" fill=\"currentColor\" fill-opacity=\".12\"/></svg>";
    }
    "<svg viewBox=\"0 0 220 92\" fill=\"none\" aria-hidden=\"true\"><rect x=\"34\" y=\"28\" width=\"88\" height=\"36\" rx=\"8\" fill=\"currentColor\" fill-opacity=\".07\" stroke=\"currentColor\" stroke-opacity=\".28\"/><rect x=\"48\" y=\"43\" width=\"44\" height=\"6\" rx=\"3\" fill=\"currentColor\" fill-opacity=\".45\"/><rect x=\"134\" y=\"34\" width=\"52\" height=\"24\" rx=\"12\" fill=\"currentColor\" fill-opacity=\".1\" stroke=\"currentColor\" stroke-opacity=\".26\"/><circle cx=\"174\" cy=\"46\" r=\"8\" fill=\"currentColor\" fill-opacity=\".65\"/></svg>"
}

fn docs_library_gallery(db: const DocsDb&, en: bool) -> u8[>..] {
    let total = db.entries.len;
    let cat_ids: (const u8[:])[7] = ["all", "agents", "blocks", "screens", "motion", "charts", "controls"];
    let cat_en: (const u8[:])[7] = ["All", "Agents", "Blocks", "Screens", "Motion & Illustrations", "Charts & Data", "Controls & Inputs"];
    let cat_zh: (const u8[:])[7] = ["全部", "智能体", "业务区块", "应用屏幕", "动效与插画", "图表与进度", "基础与输入"];

    var pills: u8[>..] = [];
    for ci in 0..7 {
        let cid = cat_ids[ci];
        var cnt: i64 = 0;
        if cid == "all" { cnt = total; }
        else {
            for j in 0..db.entries.len {
                if library_category(db_str(db, db.entries[j].group)) == cid { cnt += 1; }
            }
        }
        let act = if ci == 0 { "true" } else { "false" };
        pills.append(ctrl_button(
            str("class=\"lib-pill\" data-library-filter=\"", cid, "\" aria-pressed=\"", act, "\""),
            str("<span>", if en { cat_en[ci] } else { cat_zh[ci] }, "</span><span class=\"lib-pill-count\">", cnt, "</span>")
        ));
    }

    let ph = tr(en, "Filter by name, type, or capability…", "按组件名、类型或场景筛选…");
    let search_input = ctrl_search(str("data-library-search placeholder=\"", ph, "\" aria-label=\"", ph, "\" autocomplete=\"off\" spellcheck=\"false\""));

    let featured_ids: (const u8[:])[6] = ["mission-control", "agent-graph", "approval-card", "app-directory", "prompt-explorer", "glass-folder"];
    var featured_cards: u8[>..] = [];
    for fid in featured_ids {
        let idx = docs_find_entry(db, fid);
        if idx >= 0 {
            let e = db.entries[idx];
            let grp = db_str(db, e.group);
            let etitle = if en { db_str(db, e.title_en) } else { db_str(db, e.title_zh) };
            let elead = if en { db_str(db, e.lead_en) } else { db_str(db, e.lead_zh) };
            featured_cards.append(str(
                "<a class=\"lib-card lib-card-featured\" href=\"", docs_route(fid, en), "\" data-nav-item data-doc-id=\"", esc(fid),
                "\" data-library-card data-library-cat=\"", library_category(grp), "\"><div class=\"lib-thumb\">", library_thumb(fid, grp),
                "</div><div class=\"lib-meta\"><div class=\"lib-title-row\"><span class=\"lib-name\">",
                esc(etitle), "</span><code class=\"lib-type\">", esc(db_str(db, e.rust_type)), "</code></div><p class=\"lib-desc\">", esc(elead), "</p></div></a>"
            ));
        }
    }

    var sections: u8[>..] = [];
    let all_g = docs_groups();
    for grp in all_g {
        let cat = library_category(grp);
        let grp_lbl = docs_label(db, str("sidebar.group.", grp), en);
        var cards: u8[>..] = [];
        var cnt: i64 = 0;
        for j in 0..db.entries.len {
            let e = db.entries[j];
            if db_str(db, e.group) != grp { continue; }
            let eid = db_str(db, e.id);
            let etitle = if en { db_str(db, e.title_en) } else { db_str(db, e.title_zh) };
            let elead = if en { db_str(db, e.lead_en) } else { db_str(db, e.lead_zh) };
            let terms = to_lower(str(eid, " ", db_str(db, e.rust_type), " ", db_str(db, e.title_en), " ", db_str(db, e.title_zh), " ", elead));
            cards.append(str(
                "<a class=\"lib-card\" href=\"", docs_route(eid, en), "\" data-nav-item data-doc-id=\"", esc(eid),
                "\" data-library-card data-library-cat=\"", cat, "\" data-search-terms=\"", esc(terms),
                "\"><div class=\"lib-thumb\">", library_thumb(eid, grp), "</div><div class=\"lib-meta\"><div class=\"lib-title-row\"><span class=\"lib-name\">",
                esc(etitle), "</span><code class=\"lib-type\">", esc(db_str(db, e.rust_type)), "</code></div><p class=\"lib-desc\">", esc(elead), "</p></div></a>"
            ));
            cnt += 1;
        }
        if cnt == 0 { continue; }
        sections.append(str(
            "<section class=\"lib-section\" data-library-section data-library-cat=\"", cat, "\"><div class=\"lib-section-head\"><h2>",
            esc(grp_lbl), "</h2><span class=\"lib-section-count\" data-library-section-count>", cnt, "</span></div><div class=\"lib-grid\">", cards, "</div></section>"
        ));
    }

    str(
        "<article class=\"doc library-doc\" data-doc-id=\"library\" data-library-root><h1>", docs_title(db, "library", en),
        "</h1><p class=\"muted lead\">", docs_description(db, "library", en),
        "</p><div class=\"lib-toolbar\"><label class=\"lib-search\"><span>", docs_icon("search", 15), "</span>", search_input,
        "</label><div class=\"lib-pills\" role=\"toolbar\" aria-label=\"", tr(en, "Filter categories", "分类筛选"), "\">", pills,
        "</div></div><section class=\"lib-featured\" data-library-featured><div class=\"lib-section-head\"><h2>",
        tr(en, "Featured showcases", "旗舰精选"), "</h2><span class=\"lib-section-count\">6</span></div><div class=\"lib-grid lib-grid-featured\">",
        featured_cards, "</div></section>", sections,
        "<p class=\"muted lib-empty\" data-library-empty hidden>", docs_label(db, "sidebar.empty", en), "</p></article>"
    )
}

fn docs_article(db: const DocsDb&, section: const u8[:], en: bool, revision: const u8[:]) -> u8[>..] {
    if section == "library" { return docs_library_gallery(db, en); }
    if section == "docs" || section == "installation" || section == "ai" { return docs_guide_article(db, section, en); }
    let idx = docs_find_entry(db, section);
    if idx < 0 { abort(str("unknown doc entry: ", section)); }
    docs_component_article(db, db.entries[idx], en, revision)
}

fn docs_page(db: const DocsDb&, section: const u8[:], en: bool, revision: const u8[:]) -> u8[>..] {
    str(
        "<div class=\"docs-frame\">", docs_sidebar(db, section, en),
        "<main class=\"docs-main\"><div class=\"docs-pad\">", docs_article(db, section, en, revision), "</div></main></div>"
    )
}
