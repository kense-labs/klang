// Stage-1 self-hosted K implementation of pure LSP features:
// server capabilities JSON, doc-comment Markdown cleaning, folding ranges,
// selection ranges, and semantic token delta encoding
// (formerly in `src/lsp.h` and `src/lsp_features.h`).

import .strutil;
import .lsp_rpc;

fn sh_lsp_capabilities_json(utf8_mode: bool, runtime_ver: const u8[:],
                            experimental_raw: const u8[:], out: u8[>..]&) {
    out.append("{\"capabilities\":{\"positionEncoding\":");
    out.append(if utf8_mode { "\"utf-8\"" } else { "\"utf-16\"" });
    out.append(",\"textDocumentSync\":1,\"hoverProvider\":true,\"definitionProvider\":true");
    out.append(",\"referencesProvider\":true,\"renameProvider\":true,\"documentSymbolProvider\":true");
    out.append(",\"workspaceSymbolProvider\":true,\"callHierarchyProvider\":true,\"inlayHintProvider\":true");
    out.append(",\"foldingRangeProvider\":true,\"selectionRangeProvider\":true,\"documentFormattingProvider\":true,\"codeActionProvider\":true");
    out.append(",\"codeLensProvider\":{\"resolveProvider\":false}");
    out.append(",\"signatureHelpProvider\":{\"triggerCharacters\":[\"(\",\",\"]}");
    out.append(",\"completionProvider\":{\"triggerCharacters\":[\".\",\":\"],\"resolveProvider\":false}");
    out.append(",\"semanticTokensProvider\":{\"legend\":{\"tokenTypes\":");
    out.append("[\"namespace\",\"type\",\"struct\",\"enum\",\"enumMember\",\"typeParameter\",\"parameter\",\"variable\",\"property\",\"function\",\"method\"]");
    out.append(",\"tokenModifiers\":[\"declaration\",\"readonly\",\"defaultLibrary\"]},\"full\":true}");
    if experimental_raw.len > 0 {
        out.append(",\"experimental\":");
        out.append(experimental_raw);
    }
    out.append("},\"serverInfo\":{\"name\":\"klang\",\"version\":");
    sh_append_json_quoted(out, runtime_ver);
    out.append("}}");
}

// A documentation comment as Markdown: each line less its `//` and one space.
fn sh_lsp_doc_text(doc: const u8[:], out: u8[>..]&) {
    var pos: i64 = 0;
    while pos <= doc.len {
        var end = sh_find_byte(doc, pos, '\n');
        if end < 0 { end = doc.len; }
        var lstart = pos;
        var lend = end;
        if lend > lstart && doc[lend - 1] == '\r' { lend--; }
        var first = lstart;
        while first < lend && (doc[first] == ' ' || doc[first] == '\t') { first++; }
        if first < lend { lstart = first; }
        if lstart + 2 <= lend && doc[lstart] == '/' && doc[lstart + 1] == '/' {
            lstart += 2;
        }
        if lstart < lend && doc[lstart] == ' ' { lstart++; }
        if out.len > 0 { out.push('\n'); }
        out.append(doc[lstart..lend]);
        pos = end + 1;
    }
}

fn sh_lsp_build_linestarts(text: const u8[:], starts: i64[>..]&) {
    starts.push(0);
    for i in text.len {
        if text[i] == '\n' { starts.push(i + 1); }
    }
}

fn sh_lsp_line_of(starts: const i64[:], offset: i64) -> i64 {
    var lo: i64 = 0;
    var hi = starts.len;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if starts[mid] <= offset { lo = mid + 1; }
        else { hi = mid; }
    }
    return lo - 1;
}

fn sh_lsp_line_bounds(text: const u8[:], starts: const i64[:], line: i64) -> i64, i64 {
    if line < 0 || line >= starts.len { return 0, 0; }
    let s = starts[line];
    var e = if line + 1 < starts.len { starts[line + 1] - 1 } else { text.len };
    if e > s && text[e - 1] == '\r' { e--; }
    return s, e;
}

struct ShFoldPair {
    start_line: i64 = 0,
    end_line:   i64 = 0,
}

// Emits the complete LSP `textDocument/foldingRange` JSON array from raw text
// and a flat `(start_off, end_off)` pair stream of AST block/decl extents.
fn sh_lsp_folding_ranges(text: const u8[:], spans: const i64[:], out: u8[>..]&) {
    var starts: i64[>..] = [];
    sh_lsp_build_linestarts(text, starts);
    var seen: ShFoldPair[>..] = [];

    out.push('[');
    var first = true;

    fn emit_fold(seen: ShFoldPair[>..]&, out: u8[>..]&, first: bool&, sl: i64, el: i64, kind: const u8[:]) {
        if el <= sl { return; }
        for i in seen.len {
            if seen[i].start_line == sl && seen[i].end_line == el { return; }
        }
        seen.push(ShFoldPair { start_line: sl, end_line: el });
        if !first { out.push(','); }
        first = false;
        out.append("{\"startLine\":");
        format(out, sl);
        out.append(",\"endLine\":");
        format(out, el);
        out.append(",\"kind\":\"");
        out.append(kind);
        out.append("\"}");
    }

    var i: i64 = 0;
    while i + 1 < spans.len {
        let s = spans[i];
        var e = spans[i + 1];
        i += 2;
        if e > text.len { e = text.len; }
        if e <= s { continue; }
        let sl = sh_lsp_line_of(starts[..], s);
        var el = sh_lsp_line_of(starts[..], e - 1);
        let ls, le = sh_lsp_line_bounds(text, starts[..], el);
        var rest_off = e - ls;
        if rest_off > le - ls { rest_off = le - ls; }
        var has_rest = false;
        var ri = ls + rest_off;
        while ri < le {
            if text[ri] != ' ' && text[ri] != '\t' { has_rest = true; break; }
            ri++;
        }
        if has_rest { el--; }
        emit_fold(seen, out, first, sl, el, "region");
    }

    var runstart: i64 = -1;
    let nlines = starts.len;
    for l in nlines + 1 {
        var comment = false;
        if l < nlines {
            let ls, le = sh_lsp_line_bounds(text, starts[..], l);
            var p = ls;
            while p < le && (text[p] == ' ' || text[p] == '\t') { p++; }
            if p + 2 <= le && text[p] == '/' && text[p + 1] == '/' { comment = true; }
        }
        if comment {
            if runstart < 0 { runstart = l; }
        } else {
            if runstart >= 0 { emit_fold(seen, out, first, runstart, l - 1, "comment"); }
            runstart = -1;
        }
    }
    out.push(']');
}

struct ShByteRange {
    start: i64 = 0,
    end:   i64 = 0,
}

fn sh_lsp_write_range_json(text: const u8[:], starts: const i64[:],
                           s: i64, e: i64, utf8_mode: bool, out: u8[>..]&) {
    let sl = sh_lsp_line_of(starts, s);
    let sls, sle = sh_lsp_line_bounds(text, starts, sl);
    let sc = sh_lsp_protocol_col(text[sls..sle], s - sls, utf8_mode);
    let el = sh_lsp_line_of(starts, e);
    let els, ele = sh_lsp_line_bounds(text, starts, el);
    let ec = sh_lsp_protocol_col(text[els..ele], e - els, utf8_mode);
    out.append("{\"start\":{\"line\":");
    format(out, sl);
    out.append(",\"character\":");
    format(out, sc);
    out.append("},\"end\":{\"line\":");
    format(out, el);
    out.append(",\"character\":");
    format(out, ec);
    out.append("}}");
}

// Emits the LSP `textDocument/selectionRange` JSON array from packed records:
// repeated `(offset, count, start_0, end_0, ..., start_{count-1}, end_{count-1})`.
fn sh_lsp_selection_ranges(text: const u8[:], packed: const i64[:], utf8_mode: bool, out: u8[>..]&) {
    var starts: i64[>..] = [];
    sh_lsp_build_linestarts(text, starts);
    out.push('[');
    var first_pos = true;
    var idx: i64 = 0;
    while idx + 1 < packed.len {
        let offset = packed[idx];
        let cnt = packed[idx + 1];
        idx += 2;
        var ranges: ShByteRange[>..<] = [];
        for k in cnt {
            if idx + 1 >= packed.len { break; }
            ranges.push(ShByteRange { start: packed[idx], end: packed[idx + 1] });
            idx += 2;
        }
        // Insertion sort by (len asc, start asc).
        var a: i64 = 1;
        while a < ranges.len {
            let cur = ranges[a];
            let clen = cur.end - cur.start;
            var b = a - 1;
            while b >= 0 {
                let blen = ranges[b].end - ranges[b].start;
                if blen > clen || (blen == clen && ranges[b].start > cur.start) {
                    ranges[b + 1] = ranges[b];
                    b--;
                } else {
                    break;
                }
            }
            ranges[b + 1] = cur;
            a++;
        }
        var chain: ShByteRange[>..<] = [];
        for k in ranges.len {
            let r = ranges[k];
            if chain.len > 0 {
                let prev = chain[chain.len - 1];
                if (r.start == prev.start && r.end == prev.end) ||
                    r.start > prev.start || r.end < prev.end {
                    continue;
                }
            }
            chain.push(r);
        }
        if chain.len == 0 {
            chain.push(ShByteRange { start: offset, end: offset });
        }
        if !first_pos { out.push(','); }
        first_pos = false;
        for k in chain.len {
            out.append("{\"range\":");
            sh_lsp_write_range_json(text, starts[..], chain[k].start, chain[k].end, utf8_mode, out);
            if k + 1 < chain.len { out.append(",\"parent\":"); }
        }
        for k in chain.len { out.push('}'); }
    }
    out.push(']');
}

// Delta-encodes flat 5-tuples `(line, character, length, type, modifiers)` into
// LSP `{"data":[...]}` JSON.
fn sh_lsp_semantic_tokens(entries: const i64[:], out: u8[>..]&) {
    out.append("{\"data\":[");
    var lastline: i64 = 0;
    var lastchar: i64 = 0;
    var first = true;
    var i: i64 = 0;
    while i + 4 < entries.len {
        let line = entries[i];
        let ch = entries[i + 1];
        let length = entries[i + 2];
        let ttype = entries[i + 3];
        let mods = entries[i + 4];
        i += 5;
        if length <= 0 { continue; }
        if !first { out.push(','); }
        first = false;
        format(out, line - lastline);
        out.push(',');
        format(out, if line == lastline { ch - lastchar } else { ch });
        out.push(',');
        format(out, length);
        out.push(',');
        format(out, ttype);
        out.push(',');
        format(out, mods);
        lastline = line;
        lastchar = ch;
    }
    out.append("]}");
}
