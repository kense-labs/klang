// Self-hosted `--diagnostics json` renderer, migrated from src/main.cpp.

// Infers a stable machine-readable diagnostic code (inspired by Blood's stable JSON error codes)
// without altering the existing diagnostic wire protocol or breaking v1.0 JSON consumers.
fn sh_infer_diag_code(msg: const u8[:]) -> const u8[:] {
    if sh_contains(msg, "already moved") || sh_contains(msg, "after move") || sh_contains(msg, "been moved") ||
       sh_contains(msg, "consumed") && sh_contains(msg, "use") {
        return "use_after_move";
    }
    if sh_contains(msg, "not consumed") || sh_contains(msg, "unconsumed") || sh_contains(msg, "must be consumed") ||
       sh_contains(msg, "linear") && sh_contains(msg, "handle") {
        return "linear_not_consumed";
    }
    if sh_contains(msg, "escapes") || sh_contains(msg, "outlives") || sh_contains(msg, "dangling") ||
       sh_contains(msg, "shrink") || sh_contains(msg, "live borrow") {
        return "borrow_violation";
    }
    if sh_contains(msg, "pure fn") {
        return "purity_violation";
    }
    if sh_contains(msg, "capability budget exceeded") {
        return "cap_budget_exceeded";
    }
    if sh_contains(msg, "needs ") || sh_contains(msg, "capability") {
        return "cap_missing";
    }
    if sh_contains(msg, "unhandled error") || sh_contains(msg, "fails {") || sh_contains(msg, "fail ") {
        return "unhandled_failure";
    }
    if sh_contains(msg, "readonly struct") || sh_contains(msg, "readonly field") {
        return "readonly_violation";
    }
    if sh_contains(msg, "cannot assign to let ") || sh_contains(msg, "cannot rebind let ") {
        return "immutable_binding";
    }
    if sh_contains(msg, "refinement") || sh_contains(msg, "where ") {
        return "refinement_violation";
    }
    if sh_contains(msg, "undefined") || sh_contains(msg, "unknown identifier") || sh_contains(msg, "not found") {
        return "undefined_symbol";
    }
    if sh_contains(msg, "type mismatch") || sh_contains(msg, "cannot convert") || sh_contains(msg, "expected type") ||
       sh_contains(msg, "incompatible type") {
        return "type_mismatch";
    }
    if sh_contains(msg, "checkfree") || sh_contains(msg, "abortfree") || sh_contains(msg, "bounds") {
        return "safety_check";
    }
    if sh_contains(msg, "deprecated") {
        return "deprecated";
    }
    if sh_contains(msg, "import") {
        return "import_error";
    }
    if sh_contains(msg, "expected ") || sh_contains(msg, "unexpected ") || sh_contains(msg, "unterminated") ||
       sh_contains(msg, "carriage return") || sh_contains(msg, "NUL character") {
        return "syntax_error";
    }
    return "compile_diagnostic";
}

fn sh_append_diag_where(out: u8[>..]&, has_loc: bool, file: const u8[:], line: i64, col: i64, endline: i64, endcol: i64) {
    if !has_loc { return; }
    out.append(", \"file\": ");
    sh_append_json_quoted(out, file);
    out.append(", \"line\": ");
    sh_append_i64(out, line);
    if col > 0 {
        out.append(", \"col\": ");
        sh_append_i64(out, col);
    }
    if endline > 0 {
        out.append(", \"endLine\": ");
        sh_append_i64(out, endline);
        out.append(", \"endCol\": ");
        sh_append_i64(out, endcol);
    }
}

// Renders compiler diagnostics in the exact `--diagnostics json` schema.
// Packed wire format (all NUL-terminated):
//   ext_key, ext_json, num_diags
//   for each diag:
//     warning(0/1), message, source, has_loc(0/1), file, line, col, endline, endcol,
//     num_related,
//     for each related:
//       rmessage, rhas_loc(0/1), rfile, rline, rcol, rendline, rendcol,
//     text
fn sh_render_diagnostics_json_impl(out: u8[>..]&, packed: const u8[:], has_fixes: bool) {
    var cur = ShCursor { pos: 0 };
    let eka, ekb = sh_cur_str(packed, cur);
    let eja, ejb = sh_cur_str(packed, cur);
    let n = sh_cur_i64(packed, cur);

    out.push('[');
    for i in 0..n {
        let warning = sh_cur_i64(packed, cur) != 0;
        let ma, mb = sh_cur_str(packed, cur);
        let sa, sb = sh_cur_str(packed, cur);
        let has_loc = sh_cur_i64(packed, cur) != 0;
        let fa, fb = sh_cur_str(packed, cur);
        let line = sh_cur_i64(packed, cur);
        let col = sh_cur_i64(packed, cur);
        let endline = sh_cur_i64(packed, cur);
        let endcol = sh_cur_i64(packed, cur);
        let nrel = sh_cur_i64(packed, cur);

        if i > 0 { out.append(",\n  {"); } else { out.append("\n  {"); }
        out.append("\"severity\": \"");
        out.append(if warning { "warning" } else { "error" });
        out.append("\", \"code\": \"");
        out.append(sh_infer_diag_code(packed[ma..mb]));
        out.append("\", \"message\": ");
        sh_append_json_quoted(out, packed[ma..mb]);
        if sb > sa {
            out.append(", \"source\": ");
            sh_append_json_quoted(out, packed[sa..sb]);
        }
        if ekb > eka && i + 1 == n {
            out.append(", ");
            sh_append_json_quoted(out, packed[eka..ekb]);
            out.append(": ");
            out.append(packed[eja..ejb]);
        }
        sh_append_diag_where(out, has_loc, packed[fa..fb], line, col, endline, endcol);
        if nrel > 0 {
            out.append(", \"related\": [");
            for j in 0..nrel {
                let rma, rmb = sh_cur_str(packed, cur);
                let rhas = sh_cur_i64(packed, cur) != 0;
                let rfa, rfb = sh_cur_str(packed, cur);
                let rline = sh_cur_i64(packed, cur);
                let rcol = sh_cur_i64(packed, cur);
                let rendline = sh_cur_i64(packed, cur);
                let rendcol = sh_cur_i64(packed, cur);
                if j > 0 { out.append(", {"); } else { out.push('{'); }
                out.append("\"message\": ");
                sh_append_json_quoted(out, packed[rma..rmb]);
                sh_append_diag_where(out, rhas, packed[rfa..rfb], rline, rcol, rendline, rendcol);
                out.push('}');
            }
            out.push(']');
        }
        let ta, tb = sh_cur_str(packed, cur);
        out.append(", \"text\": ");
        sh_append_json_quoted(out, packed[ta..tb]);
        if has_fixes {
            let nfix = sh_cur_i64(packed, cur);
            if nfix > 0 {
                out.append(", \"fixes\": [");
                for fi in 0..nfix {
                    let fta, ftb = sh_cur_str(packed, cur);
                    let fpa, fpb = sh_cur_str(packed, cur);
                    let fline = sh_cur_i64(packed, cur);
                    let fcol = sh_cur_i64(packed, cur);
                    let feline = sh_cur_i64(packed, cur);
                    let fecol = sh_cur_i64(packed, cur);
                    let fra, frb = sh_cur_str(packed, cur);
                    if fi > 0 { out.append(", {"); } else { out.push('{'); }
                    out.append("\"title\": ");
                    sh_append_json_quoted(out, packed[fta..ftb]);
                    out.append(", \"edits\": [{\"file\": ");
                    sh_append_json_quoted(out, packed[fpa..fpb]);
                    out.append(", \"line\": "); sh_append_i64(out, fline);
                    out.append(", \"col\": "); sh_append_i64(out, fcol);
                    out.append(", \"endLine\": "); sh_append_i64(out, feline);
                    out.append(", \"endCol\": "); sh_append_i64(out, fecol);
                    out.append(", \"replacement\": ");
                    sh_append_json_quoted(out, packed[fra..frb]);
                    out.append("}]}");
                }
                out.push(']');
            }
        }
        out.push('}');
    }
    if n == 0 {
        out.append("]\n");
    } else {
        out.append("\n]\n");
    }
}

fn sh_render_diagnostics_json(out: u8[>..]&, packed: const u8[:]) {
    sh_render_diagnostics_json_impl(out, packed, false);
}

fn sh_render_diagnostics_json_v2(out: u8[>..]&, packed: const u8[:]) {
    sh_render_diagnostics_json_impl(out, packed, true);
}

// Renders a single diagnostic with source line and caret underline (`src/utils.h:RenderDiagnostic`).
fn sh_render_diag_text(out: u8[>..]&, filename: const u8[:], source: const u8[:],
                       line: i64, col: i64, endline: i64, endcol: i64,
                       is_warn: bool, msg: const u8[:]) {
    if filename.len > 0 {
        out.append(filename);
        out.push(':');
        sh_append_i64(out, line);
        out.append(": ");
    }
    out.append(if is_warn { "warning: " } else { "error: " });
    out.append(msg);
    if filename.len > 0 && line > 0 && source.len > 0 {
        var p:  i64 = 0;
        var ln: i64 = 1;
        while p < source.len && ln < line {
            if source[p] == '\n' { ln += 1; }
            p += 1;
        }
        var end = p;
        while end < source.len && source[end] != '\n' && source[end] != '\r' && source[end] != 0 {
            end += 1;
        }
        out.push('\n');
        out.append(source[p..end]);
        if col > 0 && col - 1 <= end - p {
            out.push('\n');
            for q in p..(p + col - 1) {
                out.push(if source[q] == '\t' { '\t' } else { ' ' });
            }
            out.push('^');
            if endline == line && endcol > col + 1 {
                var rend = p + endcol - 1;
                if rend > end { rend = end; }
                for q in (p + col)..rend {
                    if (source[q] & 192) != 128 { out.push('~'); }
                }
            }
        }
    }
}

fn sh_color_diagnostics(text: const u8[:], out: u8[>..]&) {
    let bold = "\x1b[1m";
    let red = "\x1b[1;31m";
    let magenta = "\x1b[1;35m";
    let green = "\x1b[1;32m";
    let reset = "\x1b[0m";
    var pos: i64 = 0;
    while pos <= text.len {
        var e = sh_find_byte(text, pos, '\n');
        if e < 0 { e = text.len; }
        let line = text[pos..e];
        var at: i64 = -1;
        var kind_is_err = true;
        var kind_len: i64 = 0;
        let ep = sh_find_sub(line, 0, "error: ");
        if ep >= 0 && (ep == 0 || (ep >= 2 && line[ep - 2] == ':' && line[ep - 1] == ' ')) {
            at = ep;
            kind_is_err = true;
            kind_len = 7;
        }
        let wp = sh_find_sub(line, 0, "warning: ");
        if wp >= 0 && (wp == 0 || (wp >= 2 && line[wp - 2] == ':' && line[wp - 1] == ' ')) {
            if at < 0 || wp < at {
                at = wp;
                kind_is_err = false;
                kind_len = 9;
            }
        }
        if at >= 0 {
            if at > 0 {
                out.append(bold);
                out.append(line[0..at]);
                out.append(reset);
            }
            out.append(if kind_is_err { red } else { magenta });
            out.append(line[at..(at + kind_len)]);
            out.append(reset);
            out.append(bold);
            out.append(line[(at + kind_len)..line.len]);
            out.append(reset);
        } else {
            var ci: i64 = 0;
            while ci < line.len && (line[ci] == ' ' || line[ci] == '\t') { ci += 1; }
            var is_caret = ci < line.len && line[ci] == '^';
            if is_caret {
                for k in ci..line.len {
                    if line[k] != '^' && line[k] != '~' {
                        is_caret = false;
                        break;
                    }
                }
            }
            if is_caret {
                out.append(line[0..ci]);
                out.append(green);
                out.append(line[ci..line.len]);
                out.append(reset);
            } else {
                out.append(line);
            }
        }
        if e < text.len { out.push('\n'); }
        pos = e + 1;
    }
}

fn sh_print_diag(text: const u8[:], use_color: bool) {
    if use_color {
        var colored: u8[>..] = [];
        sh_color_diagnostics(text, colored);
        colored.push('\n');
        write_stderr(colored[..]);
    } else {
        write_stderr(text);
        write_stderr("\n");
    }
}
