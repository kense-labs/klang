// Pure-K Multi-Page Editorial Product Documentation Engine (Claude Code Docs–inspired).
// Generates for each of the 7 Kense products:
//   - Multi-page HTML guides (`/docs/<product>/`, `/docs/<product>/<slug>/` + `/en/docs/...`)
//   - Raw Markdown mirrors (`/docs/<product>/<slug>.md` + `/en/docs/...`) for Copy Page & Agents
//   - Full-text search index entries (`/assets/docs-search-{zh,en}.json`) for Cmd+K search
// Supports: nested interactive Tabs, Icon Accordion Groups, Numbered Step Timelines,
// Rounded Tinted Icon Callouts, Inline [links](url) + `code` + **bold**, Copy-Page Dropdown,
// "Was this page helpful?" feedback widget, and minimal scroll-spy right TOC.

namespace kui_site;

import std;
import os;
import json;
import kui_catalog.catalog;
import kui_web.syntax;
import .util;
import .brand_marks;
import .shell;

struct ProductTabMeta {
    id: const u8[:],
    name_zh: const u8[:],
    name_en: const u8[:],
    ver: const u8[:],
}

fn product_tab_list() -> ProductTabMeta[7] {
    [
        ProductTabMeta { id: "kstack",  name_zh: "KStack",  name_en: "KStack",     ver: "~40 MB" },
        ProductTabMeta { id: "kfik",    name_zh: "Kfik",    name_en: "Kfik",       ver: "v1.1.1" },
        ProductTabMeta { id: "klang",   name_zh: "K 语言",  name_en: "K Language", ver: "v0.4.1" },
        ProductTabMeta { id: "kstudio", name_zh: "KStudio", name_en: "KStudio",    ver: "v1.150" },
        ProductTabMeta { id: "kwork",   name_zh: "KWork",   name_en: "KWork",      ver: "v0.1.5" },
        ProductTabMeta { id: "krun",    name_zh: "KRun",    name_en: "KRun",       ver: "v1.5.0" },
        ProductTabMeta { id: "kui",     name_zh: "KUI",     name_en: "KUI",        ver: "KGPUI 1" },
    ]
}

fn pd_str(obj: json::Node?, key: const u8[:]) -> const u8[:] {
    let n .= json::member(obj, key);
    let s, ok = json::as_string(n);
    if ok { return s; }
    ""
}

fn pd_loc(obj: json::Node?, key: const u8[:], en: bool) -> const u8[:] {
    let n .= json::member(obj, key);
    guard n else { return ""; }
    let direct, dok = json::as_string(n);
    if dok { return direct; }
    let lang = if en { "en" } else { "zh" };
    let v .= json::member(n, lang);
    let s, ok = json::as_string(v);
    if ok { return s; }
    let fb .= json::member(n, "en");
    let fs, fok = json::as_string(fb);
    if fok { return fs; }
    ""
}

fn pd_node_loc(n: json::Node?, en: bool) -> const u8[:] {
    guard n else { return ""; }
    let direct, dok = json::as_string(n);
    if dok { return direct; }
    let lang = if en { "en" } else { "zh" };
    let v .= json::member(n, lang);
    let s, ok = json::as_string(v);
    if ok { return s; }
    let fb .= json::member(n, "en");
    let fs, fok = json::as_string(fb);
    if fok { return fs; }
    ""
}

fn pd_page_href(prefix: const u8[:], pid: const u8[:], slug: const u8[:]) -> u8[>..] {
    if slug == "overview" {
        return str(prefix, "/docs/", pid, "/");
    }
    str(prefix, "/docs/", pid, "/", slug, "/")
}

fn pd_md_href(prefix: const u8[:], pid: const u8[:], slug: const u8[:]) -> u8[>..] {
    str(prefix, "/docs/", pid, "/", slug, ".md")
}

// Inline helper for code & links inside **bold** spans (non-recursive).
fn pd_render_inline_inner(text: const u8[:], prefix: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < text.len {
        let ch = text[i];
        if ch == '`' {
            var end = i + 1;
            while end < text.len && text[end] != '`' { end += 1; }
            if end < text.len && end > i + 1 {
                out.append("<code>");
                kui_syntax::escape_html(text[(i + 1)..end], out);
                out.append("</code>");
                i = end + 1;
                continue;
            }
        }
        if ch == '[' {
            var rb = i + 1;
            while rb < text.len && text[rb] != ']' { rb += 1; }
            if rb + 2 < text.len && text[rb + 1] == '(' {
                var rp = rb + 2;
                while rp < text.len && text[rp] != ')' { rp += 1; }
                if rp < text.len && rp > rb + 2 {
                    let lbl = text[(i + 1)..rb];
                    let raw_url = text[(rb + 2)..rp];
                    let href = replace_all(raw_url, "{prefix}", prefix);
                    let ext = href.len >= 4 && href[0..4] == "http";
                    out.append("<a class=\"kpd-link\" href=\"");
                    kui_syntax::escape_html(href, out);
                    out.append("\"");
                    if ext { out.append(" target=\"_blank\" rel=\"noreferrer\""); }
                    out.append(">");
                    kui_syntax::escape_html(lbl, out);
                    out.append("</a>");
                    i = rp + 1;
                    continue;
                }
            }
        }
        if ch == '&' { out.append("&amp;"); }
        else if ch == '<' { out.append("&lt;"); }
        else if ch == '>' { out.append("&gt;"); }
        else if ch == '"' { out.append("&quot;"); }
        else { out.push(ch); }
        i += 1;
    }
}

// Inline Markdown renderer: supports [label](href), `code`, and **bold** (with nested `code`/links).
fn pd_render_inline(text: const u8[:], prefix: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < text.len {
        let ch = text[i];
        if ch == '`' {
            var end = i + 1;
            while end < text.len && text[end] != '`' { end += 1; }
            if end < text.len && end > i + 1 {
                out.append("<code>");
                kui_syntax::escape_html(text[(i + 1)..end], out);
                out.append("</code>");
                i = end + 1;
                continue;
            }
        }
        if ch == '*' && i + 1 < text.len && text[i + 1] == '*' {
            var end = i + 2;
            while end + 1 < text.len && !(text[end] == '*' && text[end + 1] == '*') { end += 1; }
            if end + 1 < text.len && end > i + 2 {
                out.append("<strong>");
                pd_render_inline_inner(text[(i + 2)..end], prefix, out);
                out.append("</strong>");
                i = end + 2;
                continue;
            }
        }
        if ch == '[' {
            var rb = i + 1;
            while rb < text.len && text[rb] != ']' { rb += 1; }
            if rb + 2 < text.len && text[rb + 1] == '(' {
                var rp = rb + 2;
                while rp < text.len && text[rp] != ')' { rp += 1; }
                if rp < text.len && rp > rb + 2 {
                    let lbl = text[(i + 1)..rb];
                    let raw_url = text[(rb + 2)..rp];
                    let href = replace_all(raw_url, "{prefix}", prefix);
                    let ext = href.len >= 4 && href[0..4] == "http";
                    out.append("<a class=\"kpd-link\" href=\"");
                    kui_syntax::escape_html(href, out);
                    out.append("\"");
                    if ext { out.append(" target=\"_blank\" rel=\"noreferrer\""); }
                    out.append(">");
                    pd_render_inline_inner(lbl, prefix, out);
                    out.append("</a>");
                    i = rp + 1;
                    continue;
                }
            }
        }
        if ch == '&' { out.append("&amp;"); }
        else if ch == '<' { out.append("&lt;"); }
        else if ch == '>' { out.append("&gt;"); }
        else if ch == '"' { out.append("&quot;"); }
        else { out.push(ch); }
        i += 1;
    }
}

// Strip Markdown syntax for search index plain text.
fn pd_strip_md(text: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < text.len {
        let ch = text[i];
        if ch == '`' {
            i += 1;
            continue;
        }
        if ch == '*' && i + 1 < text.len && text[i + 1] == '*' {
            i += 2;
            continue;
        }
        if ch == '[' {
            var rb = i + 1;
            while rb < text.len && text[rb] != ']' { rb += 1; }
            if rb + 2 < text.len && text[rb + 1] == '(' {
                var rp = rb + 2;
                while rp < text.len && text[rp] != ')' { rp += 1; }
                if rp < text.len {
                    out.append(text[(i + 1)..rb]);
                    i = rp + 1;
                    continue;
                }
            }
        }
        out.push(ch);
        i += 1;
    }
}

fn pd_icon_svg(name: const u8[:]) -> const u8[:] {
    if name == "terminal" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><polyline points=\"4 17 10 11 4 5\"/><line x1=\"12\" y1=\"19\" x2=\"20\" y2=\"19\"/></svg>";
    }
    if name == "wrench" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z\"/></svg>";
    }
    if name == "git" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"18\" cy=\"18\" r=\"3\"/><circle cx=\"6\" cy=\"6\" r=\"3\"/><path d=\"M13 6h3a2 2 0 0 1 2 2v7\"/><line x1=\"6\" y1=\"9\" x2=\"6\" y2=\"21\"/></svg>";
    }
    if name == "plug" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M12 22v-5\"/><path d=\"M9 8V2\"/><path d=\"M15 8V2\"/><path d=\"M18 8v5a4 4 0 0 1-4 4h-4a4 4 0 0 1-4-4V8Z\"/></svg>";
    }
    if name == "sliders" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><line x1=\"4\" y1=\"21\" x2=\"4\" y2=\"14\"/><line x1=\"4\" y1=\"10\" x2=\"4\" y2=\"3\"/><line x1=\"12\" y1=\"21\" x2=\"12\" y2=\"12\"/><line x1=\"12\" y1=\"8\" x2=\"12\" y2=\"3\"/><line x1=\"20\" y1=\"21\" x2=\"20\" y2=\"16\"/><line x1=\"20\" y1=\"12\" x2=\"20\" y2=\"3\"/><line x1=\"1\" y1=\"14\" x2=\"7\" y2=\"14\"/><line x1=\"9\" y1=\"8\" x2=\"15\" y2=\"8\"/><line x1=\"17\" y1=\"16\" x2=\"23\" y2=\"16\"/></svg>";
    }
    if name == "layers" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><polygon points=\"12 2 2 7 12 12 22 7 12 2\"/><polyline points=\"2 17 12 22 22 17\"/><polyline points=\"2 12 12 17 22 12\"/></svg>";
    }
    if name == "shield" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z\"/></svg>";
    }
    if name == "clock" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"9\"/><polyline points=\"12 7 12 12 15.5 14\"/></svg>";
    }
    if name == "globe" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"9\"/><line x1=\"3\" y1=\"12\" x2=\"21\" y2=\"12\"/><path d=\"M12 3a14 14 0 0 1 0 18 14 14 0 0 1 0-18z\"/></svg>";
    }
    if name == "cpu" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><rect x=\"4\" y=\"4\" width=\"16\" height=\"16\" rx=\"2\"/><rect x=\"9\" y=\"9\" width=\"6\" height=\"6\"/><path d=\"M9 1v3m6-3v3M9 20v3m6-3v3M20 9h3m-3 6h3M1 9h3m-3 6h3\"/></svg>";
    }
    if name == "book" {
        return "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 19.5A2.5 2.5 0 0 1 6.5 17H20\"/><path d=\"M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z\"/></svg>";
    }
    "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3L12 3Z\"/></svg>"
}

fn pd_callout_icon(kind: const u8[:]) -> const u8[:] {
    if kind == "tip" {
        return "<svg width=\"17\" height=\"17\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M9 18h6\"/><path d=\"M10 22h4\"/><path d=\"M12 2a7 7 0 0 0-4 12.7V17h8v-2.3A7 7 0 0 0 12 2z\"/></svg>";
    }
    if kind == "warning" {
        return "<svg width=\"17\" height=\"17\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m10.29 3.86-8.6 14.9A2 2 0 0 0 3.4 21.7h17.2a2 2 0 0 0 1.71-2.94l-8.6-14.9a2 2 0 0 0-3.42 0z\"/><line x1=\"12\" y1=\"9\" x2=\"12\" y2=\"13\"/><line x1=\"12\" y1=\"17\" x2=\"12.01\" y2=\"17\"/></svg>";
    }
    if kind == "security" {
        return "<svg width=\"17\" height=\"17\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z\"/><path d=\"m9 12 2 2 4-4\"/></svg>";
    }
    "<svg width=\"17\" height=\"17\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"9\"/><line x1=\"12\" y1=\"16\" x2=\"12\" y2=\"12\"/><line x1=\"12\" y1=\"8\" x2=\"12.01\" y2=\"8\"/></svg>"
}

fn pd_copy_icons() -> const u8[:] {
    "<span class=\"kpd-icon-copy\" aria-hidden=\"true\"><svg width=\"14\" height=\"14\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"9\" y=\"9\" width=\"11\" height=\"11\" rx=\"2\"/><path d=\"M5 15V5a2 2 0 0 1 2-2h10\"/></svg></span><span class=\"kpd-icon-check\" aria-hidden=\"true\"><svg width=\"14\" height=\"14\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M5 12.5 9.5 17 19 7.5\"/></svg></span>"
}

fn pd_is_shell_lang(lang: const u8[:]) -> bool {
    lang == "sh" || lang == "bash" || lang == "shell" || lang == "zsh" || lang == "powershell" || lang == "yaml" || lang == "toml"
}

// =========================================================================
// Recursive HTML Block Renderer (no local T[>..] alive across recursion!)
// =========================================================================

recursive fn pd_render_blocks(blocks: json::Node?, en: bool, prefix: const u8[:], out: u8[>..]&) {
    guard blocks else { return; }
    var blk .= blocks.first;
    while blk {
        pd_render_block(blk, en, prefix, out);
        blk .= blk.next;
    }
}

recursive fn pd_render_block(blk: json::Node?, en: bool, prefix: const u8[:], out: u8[>..]&) {
    let kind = pd_str(blk, "type");

    if kind == "h2" {
        let sid = pd_str(blk, "id");
        let txt = pd_loc(blk, "text", en);
        out.append("<h2 class=\"kpd-h2\" id=\"");
        kui_syntax::escape_html(sid, out);
        out.append("\" data-kpd-heading=\"");
        kui_syntax::escape_html(sid, out);
        out.append("\"><span>");
        pd_render_inline(txt, prefix, out);
        out.append("</span><a class=\"kpd-anchor\" href=\"#");
        kui_syntax::escape_html(sid, out);
        out.append("\" aria-label=\"");
        kui_syntax::escape_html(txt, out);
        out.append("\">#</a></h2>\n");
        return;
    }

    if kind == "h3" {
        let sid = pd_str(blk, "id");
        let txt = pd_loc(blk, "text", en);
        if sid.len > 0 {
            out.append("<h3 class=\"kpd-h3\" id=\"");
            kui_syntax::escape_html(sid, out);
            out.append("\" data-kpd-heading=\"");
            kui_syntax::escape_html(sid, out);
            out.append("\"><span>");
            pd_render_inline(txt, prefix, out);
            out.append("</span><a class=\"kpd-anchor\" href=\"#");
            kui_syntax::escape_html(sid, out);
            out.append("\" aria-label=\"");
            kui_syntax::escape_html(txt, out);
            out.append("\">#</a></h3>\n");
        } else {
            out.append("<h3 class=\"kpd-h3\">");
            pd_render_inline(txt, prefix, out);
            out.append("</h3>\n");
        }
        return;
    }

    if kind == "p" {
        out.append("<p class=\"kpd-p\">");
        pd_render_inline(pd_loc(blk, "text", en), prefix, out);
        out.append("</p>\n");
        return;
    }

    if kind == "ul" || kind == "ol" {
        let is_ol = kind == "ol";
        if is_ol { out.append("<ol class=\"kpd-list\">\n"); }
        else { out.append("<ul class=\"kpd-list\">\n"); }
        let items .= json::member(blk, "items");
        if items {
            var it .= items.first;
            while it {
                out.append("  <li>");
                pd_render_inline(pd_node_loc(it, en), prefix, out);
                out.append("</li>\n");
                it .= it.next;
            }
        }
        if is_ol { out.append("</ol>\n"); }
        else { out.append("</ul>\n"); }
        return;
    }

    if kind == "callout" {
        let tone = pd_str(blk, "kind");
        let title = pd_loc(blk, "title", en);
        let body = pd_loc(blk, "text", en);
        out.append("<aside class=\"kpd-callout\" data-kind=\"");
        kui_syntax::escape_html(tone, out);
        out.append("\"><span class=\"kpd-callout-icon\">");
        out.append(pd_callout_icon(tone));
        out.append("</span><div class=\"kpd-callout-body\">");
        if title.len > 0 {
            out.append("<div class=\"kpd-callout-title\">");
            pd_render_inline(title, prefix, out);
            out.append("</div>");
        }
        out.append("<p>");
        pd_render_inline(body, prefix, out);
        out.append("</p></div></aside>\n");
        return;
    }

    if kind == "code" {
        let lang = pd_str(blk, "lang");
        let title = pd_loc(blk, "title", en);
        let code = pd_loc(blk, "code", en);
        let is_shell = pd_is_shell_lang(lang);
        let copy_kind = if is_shell { "command" } else { "code" };
        let copy_lbl = tr(en, "Copy", "复制");
        if title.len > 0 {
            out.append("<div class=\"kpd-code-block\"><div class=\"kpd-code-head\"><span class=\"kpd-code-title\">");
            if lang.len > 0 {
                out.append("<span class=\"kpd-code-lang\">");
                kui_syntax::escape_html(lang, out);
                out.append("</span>");
            }
            kui_syntax::escape_html(title, out);
            out.append("</span><button type=\"button\" class=\"kpd-copy-btn\" data-copy=\"");
            kui_syntax::escape_html(code, out);
            out.append("\" data-kind=\"");
            out.append(copy_kind);
            out.append("\" data-spring-copy aria-label=\"");
            out.append(copy_lbl);
            out.append("\">");
            out.append(pd_copy_icons());
            out.append("<span>");
            out.append(copy_lbl);
            out.append("</span></button></div><pre><code>");
            kui_syntax::highlight(code, is_shell, out);
            out.append("</code></pre></div>\n");
        } else {
            out.append("<div class=\"kpd-code-block kpd-code-block--compact\"><button type=\"button\" class=\"kpd-copy-icon-btn\" data-copy=\"");
            kui_syntax::escape_html(code, out);
            out.append("\" data-kind=\"");
            out.append(copy_kind);
            out.append("\" data-spring-copy aria-label=\"");
            out.append(copy_lbl);
            out.append("\" title=\"");
            out.append(copy_lbl);
            out.append("\">");
            out.append(pd_copy_icons());
            out.append("</button><pre><code>");
            kui_syntax::highlight(code, is_shell, out);
            out.append("</code></pre></div>\n");
        }
        return;
    }

    if kind == "tabs" {
        let group = pd_str(blk, "group");
        out.append("<div class=\"kpd-tabs\" data-kpd-tabs");
        if group.len > 0 {
            out.append(" data-kpd-tab-group=\"");
            kui_syntax::escape_html(group, out);
            out.append("\"");
        }
        out.append(">\n  <div class=\"kpd-tab-list\" role=\"tablist\">");
        let items .= json::member(blk, "items");
        if items {
            var idx: i64 = 0;
            var it .= items.first;
            while it {
                let lbl = pd_loc(it, "label", en);
                let active = idx == 0;
                out.append("<button type=\"button\" class=\"kpd-tab-btn\" role=\"tab\" data-kpd-tab-idx=\"");
                out.append(str(idx));
                out.append("\" aria-selected=\"");
                if active { out.append("true"); } else { out.append("false"); }
                out.append("\" tabindex=\"");
                if active { out.append("0"); } else { out.append("-1"); }
                out.append("\">");
                kui_syntax::escape_html(lbl, out);
                out.append("</button>");
                idx += 1;
                it .= it.next;
            }
        }
        out.append("</div>\n");
        if items {
            var idx2: i64 = 0;
            var it2 .= items.first;
            while it2 {
                out.append("  <div class=\"kpd-tab-panel\" role=\"tabpanel\" data-kpd-tab-panel=\"");
                out.append(str(idx2));
                out.append("\"");
                if idx2 > 0 { out.append(" hidden"); }
                out.append(">\n");
                let sub_blocks .= json::member(it2, "blocks");
                pd_render_blocks(sub_blocks, en, prefix, out);
                out.append("  </div>\n");
                idx2 += 1;
                it2 .= it2.next;
            }
        }
        out.append("</div>\n");
        return;
    }

    if kind == "accordions" {
        out.append("<div class=\"kpd-accordions\" data-kpd-accordions>\n");
        let items .= json::member(blk, "items");
        if items {
            var it .= items.first;
            while it {
                let icon = pd_str(it, "icon");
                let title = pd_loc(it, "title", en);
                let open_n .= json::member(it, "open");
                let is_open, ook = json::as_bool(open_n);
                out.append("  <details class=\"kpd-acc-item\"");
                if ook && is_open { out.append(" open"); }
                out.append("><summary class=\"kpd-acc-summary\"><span class=\"kpd-acc-chev\" aria-hidden=\"true\"><svg width=\"12\" height=\"12\" viewBox=\"0 0 16 16\" fill=\"currentColor\"><path d=\"M6 3.5 11.5 8 6 12.5z\"/></svg></span><span class=\"kpd-acc-icon\">");
                out.append(pd_icon_svg(icon));
                out.append("</span><span class=\"kpd-acc-title\">");
                pd_render_inline(title, prefix, out);
                out.append("</span></summary><div class=\"kpd-acc-body\">\n");
                let sub_blocks .= json::member(it, "blocks");
                pd_render_blocks(sub_blocks, en, prefix, out);
                out.append("  </div></details>\n");
                it .= it.next;
            }
        }
        out.append("</div>\n");
        return;
    }

    if kind == "steps" {
        out.append("<ol class=\"kpd-steps\">\n");
        let items .= json::member(blk, "items");
        if items {
            var n: i64 = 1;
            var it .= items.first;
            while it {
                let title = pd_loc(it, "title", en);
                out.append("  <li class=\"kpd-step\"><div class=\"kpd-step-rail\" aria-hidden=\"true\"><span class=\"kpd-step-num\">");
                out.append(str(n));
                out.append("</span><span class=\"kpd-step-line\"></span></div><div class=\"kpd-step-body\"><h3 class=\"kpd-step-title\">");
                pd_render_inline(title, prefix, out);
                out.append("</h3>\n");
                let sub_blocks .= json::member(it, "blocks");
                pd_render_blocks(sub_blocks, en, prefix, out);
                out.append("  </div></li>\n");
                n += 1;
                it .= it.next;
            }
        }
        out.append("</ol>\n");
        return;
    }

    if kind == "table" {
        out.append("<div class=\"kpd-table-wrap\"><table class=\"kpd-table\"><thead><tr>");
        let headers .= json::member(blk, "headers");
        if headers {
            var h .= headers.first;
            while h {
                out.append("<th>");
                pd_render_inline(pd_node_loc(h, en), prefix, out);
                out.append("</th>");
                h .= h.next;
            }
        }
        out.append("</tr></thead><tbody>\n");
        let rows .= json::member(blk, "rows");
        if rows {
            var r .= rows.first;
            while r {
                out.append("  <tr>");
                var cell .= r.first;
                while cell {
                    out.append("<td>");
                    pd_render_inline(pd_node_loc(cell, en), prefix, out);
                    out.append("</td>");
                    cell .= cell.next;
                }
                out.append("</tr>\n");
                r .= r.next;
            }
        }
        out.append("</tbody></table></div>\n");
        return;
    }

    if kind == "diagram" {
        let title = pd_loc(blk, "title", en);
        out.append("<div class=\"kpd-diagram\"><div class=\"kpd-diagram-title\">");
        kui_syntax::escape_html(title, out);
        out.append("</div><div class=\"kpd-diagram-flow\">");
        let steps .= json::member(blk, "steps");
        if steps {
            var first = true;
            var st .= steps.first;
            while st {
                if !first { out.append("<span class=\"kpd-diagram-arrow\" aria-hidden=\"true\">→</span>"); }
                first = false;
                let acc_n .= json::member(st, "accent");
                let is_acc, aok = json::as_bool(acc_n);
                if aok && is_acc { out.append("<div class=\"kpd-diagram-node kpd-diagram-node--accent\"><strong>"); }
                else { out.append("<div class=\"kpd-diagram-node\"><strong>"); }
                pd_render_inline(pd_loc(st, "label", en), prefix, out);
                out.append("</strong><span>");
                pd_render_inline(pd_loc(st, "sub", en), prefix, out);
                out.append("</span></div>");
                st .= st.next;
            }
        }
        out.append("</div></div>\n");
        return;
    }

    if kind == "cards" {
        out.append("<div class=\"kpd-cards\">\n");
        let items .= json::member(blk, "items");
        if items {
            var c .= items.first;
            while c {
                let raw_href = pd_str(c, "href");
                let title = pd_loc(c, "title", en);
                let tag = pd_loc(c, "tag", en);
                let desc = pd_loc(c, "desc", en);
                if raw_href.len > 0 {
                    let href = replace_all(raw_href, "{prefix}", prefix);
                    let ext = href.len >= 4 && href[0..4] == "http";
                    out.append("  <a class=\"kpd-card\" href=\"");
                    kui_syntax::escape_html(href, out);
                    out.append("\"");
                    if ext { out.append(" target=\"_blank\" rel=\"noreferrer\""); }
                    out.append(">");
                } else {
                    out.append("  <div class=\"kpd-card\">");
                }
                out.append("<div class=\"kpd-card-head\"><h4>");
                pd_render_inline(title, prefix, out);
                out.append("</h4>");
                if tag.len > 0 {
                    out.append("<span class=\"kpd-card-tag\">");
                    kui_syntax::escape_html(tag, out);
                    out.append("</span>");
                }
                out.append("</div><p>");
                pd_render_inline(desc, prefix, out);
                out.append("</p>");
                if raw_href.len > 0 { out.append("</a>\n"); } else { out.append("</div>\n"); }
                c .= c.next;
            }
        }
        out.append("</div>\n");
        return;
    }
}

// =========================================================================
// Recursive Clean Markdown Serializer (for Copy Page & `/docs/<p>/<slug>.md`)
// =========================================================================

recursive fn pd_render_md_blocks(blocks: json::Node?, en: bool, prefix: const u8[:], out: u8[>..]&) {
    guard blocks else { return; }
    var blk .= blocks.first;
    while blk {
        pd_render_md_block(blk, en, prefix, out);
        blk .= blk.next;
    }
}

recursive fn pd_render_md_block(blk: json::Node?, en: bool, prefix: const u8[:], out: u8[>..]&) {
    let kind = pd_str(blk, "type");
    if kind == "h2" {
        out.append("\n## ");
        out.append(pd_loc(blk, "text", en));
        out.append("\n\n");
        return;
    }
    if kind == "h3" {
        out.append("\n### ");
        out.append(pd_loc(blk, "text", en));
        out.append("\n\n");
        return;
    }
    if kind == "p" {
        out.append(replace_all(pd_loc(blk, "text", en), "{prefix}", prefix));
        out.append("\n\n");
        return;
    }
    if kind == "ul" || kind == "ol" {
        let items .= json::member(blk, "items");
        if items {
            var n: i64 = 1;
            var it .= items.first;
            while it {
                if kind == "ol" { out.append(str(n, ". ")); } else { out.append("- "); }
                out.append(replace_all(pd_node_loc(it, en), "{prefix}", prefix));
                out.append("\n");
                n += 1;
                it .= it.next;
            }
            out.append("\n");
        }
        return;
    }
    if kind == "callout" {
        let tone = pd_str(blk, "kind");
        let title = pd_loc(blk, "title", en);
        if tone == "tip" { out.append("> [!TIP]\n"); }
        else if tone == "warning" { out.append("> [!WARNING]\n"); }
        else if tone == "security" { out.append("> [!CAUTION]\n"); }
        else { out.append("> [!NOTE]\n"); }
        if title.len > 0 {
            out.append("> **");
            out.append(title);
            out.append("**\n>\n");
        }
        out.append("> ");
        out.append(replace_all(pd_loc(blk, "text", en), "{prefix}", prefix));
        out.append("\n\n");
        return;
    }
    if kind == "code" {
        out.append("```");
        out.append(pd_str(blk, "lang"));
        out.append("\n");
        out.append(pd_loc(blk, "code", en));
        out.append("\n```\n\n");
        return;
    }
    if kind == "tabs" {
        let items .= json::member(blk, "items");
        if items {
            var it .= items.first;
            while it {
                out.append("#### ");
                out.append(pd_loc(it, "label", en));
                out.append("\n\n");
                let sb .= json::member(it, "blocks");
                pd_render_md_blocks(sb, en, prefix, out);
                it .= it.next;
            }
        }
        return;
    }
    if kind == "accordions" {
        let items .= json::member(blk, "items");
        if items {
            var it .= items.first;
            while it {
                out.append("### ");
                out.append(pd_loc(it, "title", en));
                out.append("\n\n");
                let sb .= json::member(it, "blocks");
                pd_render_md_blocks(sb, en, prefix, out);
                it .= it.next;
            }
        }
        return;
    }
    if kind == "steps" {
        let items .= json::member(blk, "items");
        if items {
            var n: i64 = 1;
            var it .= items.first;
            while it {
                out.append(str("### ", n, ". "));
                out.append(pd_loc(it, "title", en));
                out.append("\n\n");
                let sb .= json::member(it, "blocks");
                pd_render_md_blocks(sb, en, prefix, out);
                n += 1;
                it .= it.next;
            }
        }
        return;
    }
    if kind == "table" {
        let headers .= json::member(blk, "headers");
        if headers {
            out.append("|");
            var cols: i64 = 0;
            var h .= headers.first;
            while h {
                out.append(" ");
                out.append(replace_all(pd_node_loc(h, en), "{prefix}", prefix));
                out.append(" |");
                cols += 1;
                h .= h.next;
            }
            out.append("\n|");
            for _ in 0..cols { out.append(" --- |"); }
            out.append("\n");
        }
        let rows .= json::member(blk, "rows");
        if rows {
            var r .= rows.first;
            while r {
                out.append("|");
                var cell .= r.first;
                while cell {
                    out.append(" ");
                    out.append(replace_all(pd_node_loc(cell, en), "{prefix}", prefix));
                    out.append(" |");
                    cell .= cell.next;
                }
                out.append("\n");
                r .= r.next;
            }
        }
        out.append("\n");
        return;
    }
    if kind == "diagram" {
        out.append("**");
        out.append(pd_loc(blk, "title", en));
        out.append("**: ");
        let steps .= json::member(blk, "steps");
        if steps {
            var first = true;
            var st .= steps.first;
            while st {
                if !first { out.append(" -> "); }
                first = false;
                out.append(pd_loc(st, "label", en));
                out.append(" (");
                out.append(pd_loc(st, "sub", en));
                out.append(")");
                st .= st.next;
            }
        }
        out.append("\n\n");
        return;
    }
    if kind == "cards" {
        let items .= json::member(blk, "items");
        if items {
            var c .= items.first;
            while c {
                out.append("- **[");
                out.append(pd_loc(c, "title", en));
                out.append("](");
                out.append(replace_all(pd_str(c, "href"), "{prefix}", prefix));
                out.append(")**: ");
                out.append(replace_all(pd_loc(c, "desc", en), "{prefix}", prefix));
                out.append("\n");
                c .= c.next;
            }
            out.append("\n");
        }
        return;
    }
}

// Extract plain-text body for Cmd+K full-text search index (covers prose, callouts, code, lists, tables, tabs, accordions, steps).
recursive fn pd_collect_search_text(blocks: json::Node?, en: bool, out: u8[>..]&) {
    guard blocks else { return; }
    var blk .= blocks.first;
    while blk {
        if out.len >= 3000 { return; }
        let kind = pd_str(blk, "type");
        if kind == "h2" || kind == "h3" || kind == "p" {
            if out.len > 0 { out.push(' '); }
            pd_strip_md(pd_loc(blk, "text", en), out);
        } else if kind == "callout" {
            if out.len > 0 { out.push(' '); }
            pd_strip_md(pd_loc(blk, "title", en), out);
            out.push(' ');
            pd_strip_md(pd_loc(blk, "text", en), out);
        } else if kind == "code" {
            if out.len > 0 { out.push(' '); }
            out.append(pd_loc(blk, "title", en));
            out.push(' ');
            out.append(pd_loc(blk, "code", en));
        } else if kind == "ul" || kind == "ol" {
            let items .= json::member(blk, "items");
            if items {
                var it .= items.first;
                while it {
                    out.push(' ');
                    pd_strip_md(pd_node_loc(it, en), out);
                    it .= it.next;
                }
            }
        } else if kind == "table" {
            let rows .= json::member(blk, "rows");
            if rows {
                var r .= rows.first;
                while r {
                    var cell .= r.first;
                    while cell {
                        out.push(' ');
                        pd_strip_md(pd_node_loc(cell, en), out);
                        cell .= cell.next;
                    }
                    r .= r.next;
                }
            }
        } else if kind == "tabs" || kind == "accordions" || kind == "steps" {
            let items .= json::member(blk, "items");
            if items {
                var it .= items.first;
                while it {
                    let lbl = pd_loc(it, "label", en);
                    if lbl.len > 0 { out.push(' '); out.append(lbl); }
                    let ttl = pd_loc(it, "title", en);
                    if ttl.len > 0 { out.push(' '); pd_strip_md(ttl, out); }
                    let sb .= json::member(it, "blocks");
                    pd_collect_search_text(sb, en, out);
                    it .= it.next;
                }
            }
        }
        blk .= blk.next;
    }
}

// =========================================================================
// Sticky Product Docs Sub-Header Bar + Global Cmd+K Search Dialog
// =========================================================================

fn pd_docs_subbar(active_pid: const u8[:], en: bool) -> u8[>..] {
    let prefix = shell_path(en);
    let tabs = product_tab_list();
    var out: u8[>..] = [];
    out.append("<div class=\"kpd-subbar\" data-kpd-subbar><div class=\"kpd-subbar-inner\"><nav class=\"kpd-subbar-tabs\" aria-label=\"");
    out.append(tr(en, "Products", "产品切换"));
    out.append("\"><a class=\"kpd-subbar-tab\" href=\"");
    out.append(prefix);
    out.append("/docs/\"");
    if active_pid == "hub" { out.append(" aria-current=\"page\""); }
    out.append(">");
    out.append(tr(en, "Overview", "文档总览"));
    out.append("</a>");
    for i in 0..tabs.len {
        let p = tabs[i];
        out.append("<a class=\"kpd-subbar-tab\" href=\"");
        out.append(prefix);
        out.append("/docs/");
        out.append(p.id);
        out.append("/\"");
        if active_pid == p.id { out.append(" aria-current=\"page\""); }
        out.append(">");
        out.append(esc(tr(en, p.name_en, p.name_zh)));
        out.append("</a>");
    }
    out.append("</nav><button type=\"button\" class=\"kpd-search-trigger\" data-kpd-search-open aria-label=\"");
    out.append(tr(en, "Search documentation", "搜索全站产品文档"));
    out.append("\"><svg width=\"14\" height=\"14\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"11\" cy=\"11\" r=\"7\"/><path d=\"m20 20-3.5-3.5\"/></svg><span>");
    out.append(tr(en, "Search docs…", "搜索文档…"));
    out.append("</span><kbd>⌘K</kbd></button></div></div>\n");
    out
}

fn pd_search_modal(en: bool) -> u8[>..] {
    let lang = if en { "en" } else { "zh" };
    str(
        "<dialog class=\"kpd-search-modal\" id=\"kpd-search-modal\" data-kpd-search-modal data-lang=\"", lang,
        "\" aria-label=\"", tr(en, "Search documentation", "搜索全站文档"), "\"><div class=\"kpd-sm-box\"><div class=\"kpd-sm-head\">",
        "<svg width=\"16\" height=\"16\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"11\" cy=\"11\" r=\"7\"/><path d=\"m20 20-3.5-3.5\"/></svg>",
        "<input type=\"search\" data-kpd-modal-input placeholder=\"", tr(en, "Search KStack, Kfik, K, KStudio, KWork, KRun, KUI…", "搜索 KStack、Kfik、K 语言、KStudio、KWork、KRun、KUI 文档与命令…"),
        "\" autocomplete=\"off\" spellcheck=\"false\"><kbd>ESC</kbd></div>",
        "<div class=\"kpd-sm-results\" data-kpd-modal-results role=\"listbox\"></div>",
        "<div class=\"kpd-sm-foot\"><span><kbd>↑</kbd><kbd>↓</kbd> ", tr(en, "Navigate", "选择"),
        "</span><span><kbd>↵</kbd> ", tr(en, "Open", "跳转"),
        "</span><span><kbd>ESC</kbd> ", tr(en, "Close", "关闭"), "</span></div></div></dialog>\n"
    )
}

fn pd_find_page(pages: json::Node?, slug: const u8[:]) -> json::Node? {
    guard pages else { return null; }
    var p .= pages.first;
    while p {
        if pd_str(p, "slug") == slug { return p; }
        p .= p.next;
    }
    null
}

fn pd_find_group_title(groups: json::Node?, gid: const u8[:], en: bool) -> const u8[:] {
    guard groups else { return ""; }
    var g .= groups.first;
    while g {
        if pd_str(g, "id") == gid { return pd_loc(g, "title", en); }
        g .= g.next;
    }
    ""
}

fn pd_build_page_markdown(
    prod_name: const u8[:],
    page_title: const u8[:],
    lead: const u8[:],
    blocks: json::Node?,
    en: bool,
    prefix: const u8[:],
) -> u8[>..] {
    var md: u8[>..] = [];
    md.append("# ");
    md.append(page_title);
    md.append("\n\n> ");
    md.append(replace_all(lead, "{prefix}", prefix));
    md.append("\n\n");
    pd_render_md_blocks(blocks, en, prefix, md);
    md.append("---\n");
    md.append(tr(en, "Documentation index: `/docs/llms.txt` · Product: ", "文档索引：`/docs/llms.txt` · 产品："));
    md.append(prod_name);
    md.append("\n");
    md
}

// Render one complete editorial documentation page for `(pid, slug)`.
fn pd_render_single_page(
    root: json::Node?,
    pid: const u8[:],
    page: json::Node?,
    prev_page: json::Node?,
    next_page: json::Node?,
    en: bool,
    md_text: const u8[:],
) -> u8[>..] {
    let prefix = shell_path(en);
    let prod_name = pd_loc(root, "name", en);
    let repo_url = pd_str(root, "repo");
    let home_url = replace_all(pd_str(root, "homeUrl"), "{prefix}", prefix);
    let groups .= json::member(root, "groups");
    let pages .= json::member(root, "pages");

    let slug = pd_str(page, "slug");
    let gid = pd_str(page, "group");
    let group_title = pd_find_group_title(groups, gid, en);
    let page_title = pd_loc(page, "title", en);
    let lead = pd_loc(page, "lead", en);
    let blocks .= json::member(page, "blocks");
    let md_href = pd_md_href(prefix, pid, slug);
    let agent_prompt = str(
        "Read https://kense-labs.github.io", md_href,
        " (", prod_name, " — ", page_title, ") and apply the exact commands, configuration, and APIs documented there."
    );

    var out: u8[>..] = [];
    out.append(str("<div class=\"kpd-shell\" data-product=\"", pid, "\" data-kpd-root>\n"));
    out.append(pd_docs_subbar(pid, en));
    out.append("<div class=\"kpd-layout\">\n");

    // --- 1. Left Sticky Multi-Group Sidebar ---
    out.append(str("  <aside class=\"kpd-aside\" aria-label=\"", tr(en, "Documentation navigation", "文档导航"), "\">\n"));
    out.append(str(
        "    <div class=\"kpd-aside-prod\"><span class=\"kpd-aside-emblem\">", brand_emblem(pid, 20),
        "</span><span class=\"kpd-aside-name\">", esc(prod_name), "</span></div>\n"
    ));

    if groups {
        var g .= groups.first;
        while g {
            let gtitle = pd_loc(g, "title", en);
            out.append(str("    <div class=\"kpd-nav-group\"><div class=\"kpd-nav-group-label\">", esc(gtitle), "</div><ul class=\"kpd-nav-list\">\n"));
            let gpages .= json::member(g, "pages");
            if gpages {
                var gp .= gpages.first;
                while gp {
                    let pslug, ok = json::as_string(gp);
                    if ok {
                        let pnode .= pd_find_page(pages, pslug);
                        if pnode {
                            let ntitle = pd_loc(pnode, "navTitle", en);
                            let phref = pd_page_href(prefix, pid, pslug);
                            out.append(str("      <li class=\"kpd-nav-item\"><a href=\"", esc(phref), "\""));
                            if pslug == slug { out.append(" aria-current=\"page\""); }
                            out.append(str(">", esc(ntitle), "</a></li>\n"));
                        }
                    }
                    gp .= gp.next;
                }
            }
            out.append("    </ul></div>\n");
            g .= g.next;
        }
    }

    out.append("    <div class=\"kpd-aside-foot\">");
    if pid == "klang" {
        let klang_home = if en { "https://kense-labs.github.io/klang/" } else { "https://kense-labs.github.io/klang/README.zh-CN.html" };
        out.append(str("<a href=\"", klang_home, "\">", tr(en, "K Language Website ↗", "K 语言官网 ↗"), "</a>"));
    } else if pid == "kui" {
        out.append(str("<a href=\"", prefix, "/kui/\">", tr(en, "KUI Website →", "KUI 官网 →"), "</a>"));
        out.append(str("<a href=\"", prefix, "/kui/components/button/\">", tr(en, "396 Interactive Components →", "396 个实时组件画廊 →"), "</a>"));
    } else if pid == "kwork" {
        out.append(str("<a href=\"", prefix, "/kwork/\">", tr(en, "KWork Website →", "KWork 官网 →"), "</a>"));
    } else if pid == "kfik" {
        out.append(str("<a href=\"https://kense-labs.github.io/kfik/\">", tr(en, "Kfik Website ↗", "Kfik 官网 ↗"), "</a>"));
    }
    if repo_url.len > 0 {
        out.append(str("<a href=\"", esc(repo_url), "\" target=\"_blank\" rel=\"noreferrer\">GitHub ↗</a>"));
    }
    out.append(str("<a href=\"", esc(md_href), "\" target=\"_blank\" rel=\"noreferrer\">Markdown (.md) ↗</a>"));
    out.append(str("<a href=\"", prefix, "/docs/\">← ", tr(en, "All 7 Products", "返回全部 7 款产品"), "</a>"));
    out.append("</div>\n  </aside>\n");

    // --- 2. Center Editorial Article ---
    out.append("  <main class=\"kpd-main\"><article class=\"kpd-article\">\n");
    out.append("    <header class=\"kpd-doc-head\">\n");
    if group_title.len > 0 {
        out.append(str("      <div class=\"kpd-eyebrow\">", esc(group_title), "</div>\n"));
    }
    out.append("      <div class=\"kpd-title-row\"><h1>");
    out.append(esc(page_title));
    out.append("</h1><div class=\"kpd-copy-page\" data-kpd-copy-menu>");
    out.append("<button type=\"button\" class=\"kpd-cp-main\" data-copy=\"");
    kui_syntax::escape_html(md_text, out);
    out.append("\" data-kind=\"code\" data-spring-copy>");
    out.append(pd_copy_icons());
    out.append(str("<span>", tr(en, "Copy page", "复制页面"), "</span></button>"));
    out.append(str(
        "<button type=\"button\" class=\"kpd-cp-toggle\" data-kpd-cp-toggle aria-haspopup=\"menu\" aria-expanded=\"false\" aria-label=\"",
        tr(en, "More page actions", "更多页面操作"),
        "\"><svg width=\"12\" height=\"12\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m6 9 6 6 6-6\"/></svg></button>"
    ));
    out.append("<div class=\"kpd-cp-menu\" data-kpd-cp-menu role=\"menu\" hidden>");
    out.append("<button type=\"button\" class=\"kpd-cp-item\" role=\"menuitem\" data-copy=\"");
    kui_syntax::escape_html(md_text, out);
    out.append(str("\" data-kind=\"code\"><strong>", tr(en, "Copy as Markdown", "复制为 Markdown"), "</strong><span>", tr(en, "Paste cleanly into LLMs & editors", "一键复制纯文本 Markdown 给 AI 或笔记"), "</span></button>"));
    out.append(str("<a class=\"kpd-cp-item\" role=\"menuitem\" href=\"", esc(md_href), "\" target=\"_blank\" rel=\"noreferrer\"><strong>", tr(en, "View Markdown (.md)", "查看 Markdown 原文"), "</strong><span>", esc(md_href), "</span></a>"));
    out.append("<button type=\"button\" class=\"kpd-cp-item\" role=\"menuitem\" data-copy=\"");
    kui_syntax::escape_html(agent_prompt, out);
    out.append(str("\" data-kind=\"prompt\"><strong>", tr(en, "Copy coding-agent prompt", "复制 Agent 引用提示词"), "</strong><span>", tr(en, "Reference this doc directly in KWork / Claude", "让编程 Agent 直接按本页规范执行"), "</span></button>"));
    out.append("</div></div></div>\n");
    out.append("      <p class=\"kpd-lead\">");
    pd_render_inline(lead, prefix, out);
    out.append("</p>\n    </header>\n\n    <div class=\"kpd-prose\">\n");
    pd_render_blocks(blocks, en, prefix, out);
    out.append("    </div>\n");

    // Feedback bar ("Was this page helpful?")
    out.append(str(
        "    <div class=\"kpd-feedback\" data-kpd-feedback><span class=\"kpd-fb-label\">",
        tr(en, "Was this page helpful?", "此页面有帮助吗？"),
        "</span><div class=\"kpd-fb-btns\">",
        "<button type=\"button\" class=\"kpd-fb-btn\" data-kpd-fb=\"yes\">", tr(en, "Yes", "是"), "</button>",
        "<button type=\"button\" class=\"kpd-fb-btn\" data-kpd-fb=\"no\">", tr(en, "No", "否"), "</button>",
        "</div><span class=\"kpd-fb-thanks\" data-kpd-fb-thanks hidden>",
        tr(en, "Thanks for your feedback!", "感谢你的反馈！"),
        "</span></div>\n"
    ));

    // Prev / Next Page Pager
    out.append("    <nav class=\"kpd-pager\" aria-label=\"Pagination\">");
    if prev_page {
        let pslug = pd_str(prev_page, "slug");
        let ptitle = pd_loc(prev_page, "navTitle", en);
        out.append(str("<a class=\"kpd-pager-link\" href=\"", esc(pd_page_href(prefix, pid, pslug)), "\"><span class=\"kpd-pager-dir\">← ", tr(en, "Previous", "上一页"), "</span><span class=\"kpd-pager-title\">", esc(ptitle), "</span></a>"));
    } else {
        out.append(str("<a class=\"kpd-pager-link\" href=\"", prefix, "/docs/\"><span class=\"kpd-pager-dir\">← ", tr(en, "Hub", "返回总览"), "</span><span class=\"kpd-pager-title\">", tr(en, "All Product Docs", "产品文档中心"), "</span></a>"));
    }
    if next_page {
        let nslug = pd_str(next_page, "slug");
        let ntitle = pd_loc(next_page, "navTitle", en);
        out.append(str("<a class=\"kpd-pager-link kpd-pager-link--next\" href=\"", esc(pd_page_href(prefix, pid, nslug)), "\"><span class=\"kpd-pager-dir\">", tr(en, "Next", "下一页"), " →</span><span class=\"kpd-pager-title\">", esc(ntitle), "</span></a>"));
    } else {
        let tabs = product_tab_list();
        var next_prod_idx: i64 = -1;
        for i in 0..tabs.len {
            if tabs[i].id == pid && i + 1 < tabs.len { next_prod_idx = i + 1; }
        }
        if next_prod_idx >= 0 {
            let np = tabs[next_prod_idx];
            out.append(str("<a class=\"kpd-pager-link kpd-pager-link--next\" href=\"", prefix, "/docs/", np.id, "/\"><span class=\"kpd-pager-dir\">", tr(en, "Next product", "下一产品"), " →</span><span class=\"kpd-pager-title\">", esc(tr(en, np.name_en, np.name_zh)), "</span></a>"));
        } else {
            out.append(str("<a class=\"kpd-pager-link kpd-pager-link--next\" href=\"", prefix, "/kui/components/button/\"><span class=\"kpd-pager-dir\">", tr(en, "Interactive Gallery", "实时交互画廊"), " →</span><span class=\"kpd-pager-title\">", tr(en, "396 KUI Components", "396 个 KUI 组件"), "</span></a>"));
        }
    }
    out.append("</nav>\n  </article></main>\n");

    // --- 3. Minimal Right Sticky TOC (`≡ 在此页面`) ---
    out.append(str("  <aside class=\"kpd-toc\" aria-label=\"", tr(en, "On this page", "在此页面"), "\">\n"));
    out.append(str(
        "    <div class=\"kpd-toc-title\"><svg width=\"14\" height=\"14\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><line x1=\"3\" y1=\"6\" x2=\"21\" y2=\"6\"/><line x1=\"3\" y1=\"12\" x2=\"15\" y2=\"12\"/><line x1=\"3\" y1=\"18\" x2=\"18\" y2=\"18\"/></svg><span>",
        tr(en, "On this page", "在此页面"), "</span></div>\n    <ul class=\"kpd-toc-list\" data-kpd-toc>\n"
    ));
    if blocks {
        var b .= blocks.first;
        while b {
            let bk = pd_str(b, "type");
            if bk == "h2" || bk == "h3" {
                let hid = pd_str(b, "id");
                let htxt = pd_loc(b, "text", en);
                if hid.len > 0 {
                    var plain_h: u8[>..] = [];
                    pd_strip_md(htxt, plain_h);
                    let cls = if bk == "h3" { "kpd-toc-sub" } else { "" };
                    out.append(str("      <li class=\"", cls, "\"><a href=\"#", esc(hid), "\" data-kpd-toc-link=\"", esc(hid), "\">", esc(plain_h), "</a></li>\n"));
                }
            }
            b .= b.next;
        }
    }
    out.append("    </ul>\n    <div class=\"kpd-toc-links\">\n");
    out.append(str("      <a href=\"", esc(md_href), "\" target=\"_blank\" rel=\"noreferrer\">", tr(en, "View as Markdown ↗", "查看 Markdown 原文 ↗"), "</a>\n"));
    if home_url.len > 0 {
        let ext = home_url.len >= 4 && home_url[0..4] == "http";
        out.append(str("      <a href=\"", esc(home_url), "\""));
        if ext { out.append(" target=\"_blank\" rel=\"noreferrer\""); }
        out.append(str(">", tr(en, "Product page", "产品专属页"), if ext { " ↗" } else { " →" }, "</a>\n"));
    }
    out.append(str("      <a href=\"/docs/llms.txt\">docs/llms.txt →</a>\n"));
    out.append("    </div>\n  </aside>\n</div>\n");
    out.append(pd_search_modal(en));
    out.append("</div>\n");
    out
}

// =========================================================================
// Batch Emitter Called from `website/site/main.k`
// Emits ALL subpages (HTML + raw `.md`) for one product & appends search + llms.txt entries.
// Returns number of HTML pages generated.
// =========================================================================

fn emit_product_book(
    site_root: const u8[:],
    base: const u8[:],
    pid: const u8[:],
    en: bool,
    appearance_js: const u8[:],
    stamp: const u8[:],
    includes: const u8[:],
    search_json: u8[>..]&,
    search_count: i64&,
    llms_md: u8[>..]&,
) -> i64 {
    let prefix = shell_path(en);
    let raw = read_text(kui_catalog::path_join(site_root, str("company/products/", pid, ".json")));
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(raw, nodes, dec);
    if err.len > 0 || !root {
        abort(str("kui-site: invalid product book json for ", pid, ": ", err));
    }

    let prod_name = pd_loc(root, "name", en);
    let pages .= json::member(root, "pages");
    guard pages else {
        abort(str("kui-site: missing pages array in ", pid, ".json"));
    }

    if !en {
        llms_md.append(str("\n## ", prod_name, "\n\n"));
    }

    var emitted: i64 = 0;
    var prev_p: json::Node? = null;
    var cur .= pages.first;
    while cur {
        let next_p .= cur.next;
        let slug = pd_str(cur, "slug");
        let ptitle = pd_loc(cur, "title", en);
        let ntitle = pd_loc(cur, "navTitle", en);
        let lead = pd_loc(cur, "lead", en);
        let blocks .= json::member(cur, "blocks");

        // 1. Build & write clean raw Markdown mirror (`/docs/<pid>/<slug>.md`)
        let md_text = pd_build_page_markdown(prod_name, ptitle, lead, blocks, en, prefix);
        let md_path = kui_catalog::path_join(base, str("docs/", pid, "/", slug, ".md"));
        let _ = kui_catalog::ensure_dir_all(kui_catalog::parent_dir(md_path));
        if !write_file(md_path, md_text) {
            abort(str("kui-site: failed writing ", md_path));
        }

        // 2. Render & write HTML page
        let body = pd_render_single_page(root, pid, cur, prev_p, next_p, en, md_text);
        let route_path = if slug == "overview" { str("docs/", pid) } else { str("docs/", pid, "/", slug) };
        let origin = if en { "https://kense-labs.github.io/en/" } else { "https://kense-labs.github.io/" };
        let canonical = str(origin, route_path, "/");
        let full_title = str(ptitle, " · ", prod_name, tr(en, " Docs · Kense", " 文档 · Kense"));
        let wrapped = shell_wrap(body, full_title, lead, canonical, en, SiteKind.Company, appearance_js);

        let tools = str(
            "<div id=\"site-copy-status\" role=\"status\" aria-live=\"polite\"></div><dialog id=\"site-manual-copy\" aria-labelledby=\"copy-help\"><h2 id=\"copy-help\">",
            tr(en, "Copy selected text", "复制选中的文字"),
            "</h2><p>",
            tr(en, "Clipboard access is unavailable. Copy the selected text below.", "浏览器无法写入剪贴板，请手动复制下方选中的文字。"),
            "</p><textarea readonly aria-labelledby=\"copy-help\"></textarea>",
            ctrl_button("data-close-copy", tr(en, "Done", "完成")),
            "</dialog>"
        );
        let h1 = replace_once(wrapped, "<!--site-assets-->", includes);
        let h2 = replace_once(h1, "</head>", str("<meta name=\"kui-pages\" content=\"", stamp, "\"></head>"));
        let final_html = replace_once(h2, "</body>", str(tools, "</body>"));

        let out_file = kui_catalog::path_join(kui_catalog::path_join(base, route_path), "index.html");
        let _ = kui_catalog::ensure_dir_all(kui_catalog::parent_dir(out_file));
        if !write_file(out_file, final_html) {
            abort(str("kui-site: failed writing ", out_file));
        }
        emitted += 1;

        // 3. Append Cmd+K search index entry (concise display snippet `s` + full-text searchable body `b`, UTF-8 safe)
        var lead_plain: u8[>..] = [];
        pd_strip_md(lead, lead_plain);
        var s_cut: i64 = lead_plain.len;
        if s_cut > 240 {
            s_cut = 240;
            while s_cut > 0 && (lead_plain[s_cut] & 0xC0) == 0x80 { s_cut -= 1; }
        }
        var body_plain: u8[>..] = [];
        pd_collect_search_text(blocks, en, body_plain);
        var b_cut: i64 = body_plain.len;
        if b_cut > 2800 {
            b_cut = 2800;
            while b_cut > 0 && (body_plain[b_cut] & 0xC0) == 0x80 { b_cut -= 1; }
        }

        if search_count > 0 { search_json.push(','); }
        search_json.append("{\"p\":");
        json::format_string(search_json, pid);
        search_json.append(",\"pn\":");
        json::format_string(search_json, prod_name);
        search_json.append(",\"t\":");
        json::format_string(search_json, ptitle);
        search_json.append(",\"n\":");
        json::format_string(search_json, ntitle);
        search_json.append(",\"u\":");
        json::format_string(search_json, pd_page_href(prefix, pid, slug));
        search_json.append(",\"s\":");
        json::format_string(search_json, lead_plain[0..s_cut]);
        search_json.append(",\"b\":");
        json::format_string(search_json, body_plain[0..b_cut]);
        search_json.push('}');
        search_count += 1;

        // 4. Append docs/llms.txt index entry (once, on default locale)
        if !en {
            llms_md.append(str("- [", ptitle, "](https://kense-labs.github.io/docs/", pid, "/", slug, ".md): "));
            var plain_lead: u8[>..] = [];
            pd_strip_md(lead, plain_lead);
            llms_md.append(plain_lead);
            llms_md.append("\n");
        }

        prev_p .= cur;
        cur .= next_p;
    }
    emitted
}
