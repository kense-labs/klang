// Self-hosted documentation comment cleaner and `k doc` renderer (text,
// markdown, json), migrated from src/cli_project.h.

fn sh_clean_doc_comment(raw: const u8[:], out: u8[>..]&) {
    if raw.len == 0 { return; }
    var pos: i64 = 0;
    var first_line = true;
    while pos <= raw.len {
        var end = sh_find_byte(raw, pos, '\n');
        if end < 0 { end = raw.len; }
        var lend = end;
        if lend > pos && raw[lend - 1] == '\r' { lend -= 1; }
        var first = pos;
        while first < lend && (raw[first] == ' ' || raw[first] == '\t') {
            first += 1;
        }
        if !first_line { out.push('\n'); }
        first_line = false;
        if first < lend {
            out.append(raw[first..lend]);
        }
        if end == raw.len { break; }
        pos = end + 1;
    }
}

fn sh_doc_symbol_matches(name: const u8[:], leaf: const u8[:], symbol: const u8[:]) -> bool {
    if symbol.len == 0 { return true; }
    if sh_bytes_eq(name, symbol) || sh_bytes_eq(leaf, symbol) { return true; }
    if name.len >= symbol.len + 2 && sh_starts_with(name, symbol) &&
        name[symbol.len] == ':' && name[symbol.len + 1] == ':' {
        return true;
    }
    false
}

// Decodes packed file/item/member doc records and renders text, markdown, or json.
// Packed wire format (all fields NUL-terminated):
//   num_files
//   for each file:
//     path, num_items
//     for each item:
//       kind, name, leaf, signature, line, doc, num_members
//       for each member:
//         mkind, mname, msig, mdoc
// Returns total matched items (or -1 if unknown format).
fn sh_render_docs(out: u8[>..]&, format: const u8[:], symbol: const u8[:], packed: const u8[:]) -> i64 {
    let is_json = sh_bytes_eq(format, "json");
    let is_md = sh_bytes_eq(format, "markdown");
    let is_text = sh_bytes_eq(format, "text");
    if !is_json && !is_md && !is_text { return -1; }

    var cur = ShCursor { pos: 0 };
    let num_files = sh_cur_i64(packed, cur);

    var total_matched: i64 = 0;
    var emitted_files: i64 = 0;

    if is_json {
        out.append("{\"files\":[");
    }

    for _ in 0..num_files {
        let pa, pb = sh_cur_str(packed, cur);
        let path = packed[pa..pb];
        let num_items = sh_cur_i64(packed, cur);

        // First scan items for this file to see if any match when filtering.
        let items_start = cur.pos;
        var file_matched: i64 = 0;
        for _ in 0..num_items {
            let _, _ = sh_cur_str(packed, cur); // kind
            let na, nb = sh_cur_str(packed, cur);
            let la, lb = sh_cur_str(packed, cur);
            let _, _ = sh_cur_str(packed, cur); // sig
            let _ = sh_cur_i64(packed, cur);    // line
            let _, _ = sh_cur_str(packed, cur); // doc
            let nm = sh_cur_i64(packed, cur);
            for _ in 0..nm {
                let _, _ = sh_cur_str(packed, cur);
                let _, _ = sh_cur_str(packed, cur);
                let _, _ = sh_cur_str(packed, cur);
                let _, _ = sh_cur_str(packed, cur);
            }
            if sh_doc_symbol_matches(packed[na..nb], packed[la..lb], symbol) {
                file_matched += 1;
            }
        }
        let items_end = cur.pos;

        if file_matched == 0 && symbol.len > 0 {
            continue;
        }
        total_matched += file_matched;

        // Rewind to render matched items for this file.
        cur.pos = items_start;
        if is_json {
            if emitted_files > 0 { out.push(','); }
            out.push('{');
            sh_json_member_str(out, false, "path", path);
            sh_json_key(out, true, "items");
            out.push('[');
            var emitted_items: i64 = 0;
            for _ in 0..num_items {
                let ka, kb = sh_cur_str(packed, cur);
                let na, nb = sh_cur_str(packed, cur);
                let la, lb = sh_cur_str(packed, cur);
                let sa, sb = sh_cur_str(packed, cur);
                let line = sh_cur_i64(packed, cur);
                let da, db = sh_cur_str(packed, cur);
                let nm = sh_cur_i64(packed, cur);
                let keep = sh_doc_symbol_matches(packed[na..nb], packed[la..lb], symbol);
                if keep {
                    if emitted_items > 0 { out.push(','); }
                    out.push('{');
                    sh_json_member_str(out, false, "kind", packed[ka..kb]);
                    sh_json_member_str(out, true, "name", packed[na..nb]);
                    sh_json_member_str(out, true, "signature", packed[sa..sb]);
                    sh_json_member_i64(out, true, "line", line);
                    sh_json_member_str(out, true, "doc", packed[da..db]);
                    sh_json_key(out, true, "members");
                    out.push('[');
                }
                for mi in 0..nm {
                    let mka, mkb = sh_cur_str(packed, cur);
                    let mna, mnb = sh_cur_str(packed, cur);
                    let msa, msb = sh_cur_str(packed, cur);
                    let mda, mdb = sh_cur_str(packed, cur);
                    if keep {
                        if mi > 0 { out.push(','); }
                        out.push('{');
                        sh_json_member_str(out, false, "kind", packed[mka..mkb]);
                        sh_json_member_str(out, true, "name", packed[mna..mnb]);
                        sh_json_member_str(out, true, "signature", packed[msa..msb]);
                        sh_json_member_str(out, true, "doc", packed[mda..mdb]);
                        out.push('}');
                    }
                }
                if keep {
                    out.append("]}");
                    emitted_items += 1;
                }
            }
            out.append("]}");
        } else if is_md {
            out.append("# `");
            out.append(path);
            out.append("`\n\n");
            for _ in 0..num_items {
                let _, _ = sh_cur_str(packed, cur);
                let na, nb = sh_cur_str(packed, cur);
                let la, lb = sh_cur_str(packed, cur);
                let sa, sb = sh_cur_str(packed, cur);
                let _ = sh_cur_i64(packed, cur);
                let da, db = sh_cur_str(packed, cur);
                let nm = sh_cur_i64(packed, cur);
                let keep = sh_doc_symbol_matches(packed[na..nb], packed[la..lb], symbol);
                if keep {
                    out.append("## `");
                    out.append(packed[na..nb]);
                    out.append("`\n\n```klang\n");
                    out.append(packed[sa..sb]);
                    out.append("\n```\n\n");
                    if db > da {
                        out.append(packed[da..db]);
                        out.append("\n\n");
                    }
                }
                for _ in 0..nm {
                    let _, _ = sh_cur_str(packed, cur);
                    let _, _ = sh_cur_str(packed, cur);
                    let msa, msb = sh_cur_str(packed, cur);
                    let mda, mdb = sh_cur_str(packed, cur);
                    if keep {
                        out.append("- `");
                        out.append(packed[msa..msb]);
                        out.push('`');
                        if mdb > mda {
                            out.append(" — ");
                            out.append(packed[mda..mdb]);
                        }
                        out.push('\n');
                    }
                }
                if keep && nm > 0 {
                    out.push('\n');
                }
            }
        } else {
            if emitted_files > 0 { out.push('\n'); }
            out.append("== ");
            out.append(path);
            out.append(" ==\n");
            for _ in 0..num_items {
                let _, _ = sh_cur_str(packed, cur);
                let na, nb = sh_cur_str(packed, cur);
                let la, lb = sh_cur_str(packed, cur);
                let sa, sb = sh_cur_str(packed, cur);
                let _ = sh_cur_i64(packed, cur);
                let da, db = sh_cur_str(packed, cur);
                let nm = sh_cur_i64(packed, cur);
                let keep = sh_doc_symbol_matches(packed[na..nb], packed[la..lb], symbol);
                if keep {
                    out.push('\n');
                    out.append(packed[sa..sb]);
                    out.push('\n');
                    if db > da {
                        let doc = packed[da..db];
                        var dpos: i64 = 0;
                        while dpos <= doc.len {
                            var dend = sh_find_byte(doc, dpos, '\n');
                            if dend < 0 { dend = doc.len; }
                            out.append("    ");
                            out.append(doc[dpos..dend]);
                            out.push('\n');
                            if dend == doc.len { break; }
                            dpos = dend + 1;
                        }
                    }
                }
                for _ in 0..nm {
                    let mka, mkb = sh_cur_str(packed, cur);
                    let _, _ = sh_cur_str(packed, cur);
                    let msa, msb = sh_cur_str(packed, cur);
                    let mda, mdb = sh_cur_str(packed, cur);
                    if keep {
                        out.append("  ");
                        out.append(packed[mka..mkb]);
                        out.push(' ');
                        out.append(packed[msa..msb]);
                        out.push('\n');
                        if mdb > mda {
                            out.append("      ");
                            out.append(packed[mda..mdb]);
                            out.push('\n');
                        }
                    }
                }
            }
        }
        cur.pos = items_end;
        emitted_files += 1;
    }

    if is_json {
        out.append("]}\n");
    }
    total_matched
}
