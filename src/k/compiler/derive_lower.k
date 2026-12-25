// Pure-K self-hosted compiler — Closed, verifiable built-in `@derive(Eq, Json, SqlRow)`
// AST lowering pass (v1.2).
//
// Runs after parsing and before `comp_lower_fails_all()` / `comp_resolve_types()`.
// Synthesizes ordinary pure-K functions (`<Struct>_eq`, `<Struct>_to_json`,
// `<Struct>_from_json`, `<Struct>_from_row`) via `comp_parse_file` so every derived
// function passes through full ownership checking, BCE, `k verify`, LSP, C11, TinyCC,
// WASI, and the pure-K native backend with zero proc-macro surface.

import strutil;
import .token;
import .ast;
import .parser;

const DERIVE_EQ:      u32 = 1;
const DERIVE_JSON:    u32 = 2;
const DERIVE_SQL_ROW: u32 = 4;
const DERIVE_ALL:     u32 = 7;

// ============================================================================
// Formally Verified Helpers (`k verify src/k/compiler/derive_lower.k --solver builtin --stats`)
// ============================================================================

pure fn dl_mask_valid(mask: u32) -> bool
    ensures exact: result == (mask <= DERIVE_ALL)
{
    return mask <= DERIVE_ALL;
}

pure fn dl_has_flag(mask: u32, flag: u32) -> bool
    requires valid_mask: mask <= DERIVE_ALL
    requires single_flag: flag == DERIVE_EQ || flag == DERIVE_JSON || flag == DERIVE_SQL_ROW
    ensures exact: result == ((mask & flag) != 0)
{
    return (mask & flag) != 0;
}

pure fn dl_field_kind_valid(k: i32) -> bool
    ensures exact: result == (k >= 0 && k <= 6)
{
    return k >= 0 && k <= 6;
}

// Field classification for derive synthesis:
//   0 = unsupported, 1 = int, 2 = float, 3 = bool, 4 = u8[..N] (limited), 5 = u8[>..] (growable), 6 = nested struct
fn dl_classify_field_type(tid: u32) -> i32 {
    if tid == NO_ID || tid >= g_ast_types.len { return 0; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return 1; }
    if t.kind == TY_FLT { return 2; }
    if t.kind == TY_BOOL { return 3; }
    if t.kind == TY_ARRAY && t.sub != NO_ID && t.sub < g_ast_types.len {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_INT && et.storage == IS_U8 {
            if t.akind == AK_LIMITED { return 4; }
            if t.akind == AK_GROW || t.akind == AK_GROWSHRINK { return 5; }
        }
    }
    if t.kind == TY_UNRESOLVED || t.kind == TY_STRUCT { return 6; }
    return 0;
}

fn dl_has_user_decorator(name: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < g_ast_structs.len {
        let st = g_ast_structs[i];
        if st.deco_target != DT_NONE && ast_span_eq_str(st.name, name) {
            return true;
        }
        i += 1;
    }
    return false;
}

// Extract string literal from `@JsonName("...")` or `@Column("...", ...)` on a field.
fn dl_field_meta_str(f: AstField, deco_name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var di: u32 = 0;
    while di < f.decos_len {
        let app = g_ast_decos[(f.decos_off + di) as i64];
        if app.type_id != NO_ID && app.type_id < g_ast_types.len &&
           ast_span_eq_str(g_ast_types[app.type_id as i64].name, deco_name) &&
           app.args_len >= 1 {
            let a0 = g_ast_nodes[g_ast_node_ids[app.args_off as i64] as i64];
            if a0.kind == NK_STRLIT {
                out.append(ast_str(a0.text));
                return true;
            }
        }
        di += 1;
    }
    return false;
}

fn dl_strip_field_builtin_decos(fidx: i64, has_json_deco: bool, has_col_deco: bool) {
    let f = g_ast_fields[fidx];
    if f.decos_len == 0 { return; }
    let dbase = g_tmp_decos.len;
    var removed = false;
    var di: u32 = 0;
    while di < f.decos_len {
        let app = g_ast_decos[(f.decos_off + di) as i64];
        var drop = false;
        if app.type_id != NO_ID && app.type_id < g_ast_types.len {
            let dn = ast_str(g_ast_types[app.type_id as i64].name);
            if (!has_json_deco && sh_bytes_eq(dn, "JsonName")) ||
               (!has_col_deco && sh_bytes_eq(dn, "Column")) {
                drop = true;
            }
        }
        if drop { removed = true; } else { g_tmp_decos.push(app); }
        di += 1;
    }
    if removed {
        let noff, nlen = ast_commit_decos(dbase);
        g_ast_fields[fidx].decos_off = noff;
        g_ast_fields[fidx].decos_len = nlen;
    } else {
        ast_pop_tmp_decos(dbase);
    }
}

fn dl_append_escaped_lit(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in s.len {
        let c = s[i];
        if c == '"' || c == '\\' { out.push('\\'); }
        out.push(c);
    }
    out.push('"');
}

fn dl_append_int_type_name(out: u8[>..]&, storage: i8) {
    out.append(ast_int_storage_name(storage));
}

fn dl_emit_eq(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    out.append("pure fn ");
    out.append(sname);
    out.append("_eq(a: const ");
    out.append(sname);
    out.append("&, b: const ");
    out.append(sname);
    out.append("&) -> bool {\n    return true");
    var fi: u32 = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            if fk == 1 || fk == 2 || fk == 3 {
                out.append(" && (a."); out.append(fname); out.append(" == b."); out.append(fname); out.push(')');
            } else if fk == 4 || fk == 5 {
                out.append(" && (a."); out.append(fname); out.append("[..] == b."); out.append(fname); out.append("[..])");
            } else if fk == 6 {
                let ft = g_ast_types[f.type_id as i64];
                out.append(" && ");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_eq(a."); out.append(fname); out.append(", b."); out.append(fname); out.push(')');
            }
        }
        fi += 1;
    }
    out.append(";\n}\n");
}

fn dl_emit_json(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    // 1. `<Name>_to_json`
    out.append("fn ");
    out.append(sname);
    out.append("_to_json(v: const ");
    out.append(sname);
    out.append("&, out: u8[>..]&) -> bool {\n    out.push('{');\n");
    var first = true;
    var fi:    u32     = 0;
    var kname: u8[>..] = [];
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            if !dl_field_meta_str(f, "JsonName", kname) {
                kname.clear();
                kname.append(fname);
            }
            if !first { out.append("    out.push(',');\n"); }
            first = false;
            out.append("    json::format_key(out, ");
            dl_append_escaped_lit(out, kname[..]);
            out.append(");\n");
            if fk == 1 {
                let ft = g_ast_types[f.type_id as i64];
                if ft.storage == IS_U64 {
                    out.append("    json::format_int(out, v."); out.append(fname); out.append(" as! i64);\n");
                } else {
                    out.append("    json::format_int(out, v."); out.append(fname); out.append(");\n");
                }
            } else if fk == 2 {
                out.append("    json::format_number(out, v."); out.append(fname); out.append(");\n");
            } else if fk == 3 {
                out.append("    json::format_bool(out, v."); out.append(fname); out.append(");\n");
            } else if fk == 4 || fk == 5 {
                out.append("    json::format_string(out, v."); out.append(fname); out.append("[..]);\n");
            } else if fk == 6 {
                let ft = g_ast_types[f.type_id as i64];
                out.append("    if !");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_to_json(v."); out.append(fname); out.append(", out) { return false; }\n");
            }
        }
        fi += 1;
    }
    out.append("    out.push('}');\n    return true;\n}\n");

    // 2. `<Name>_from_json`
    out.append("fn ");
    out.append(sname);
    out.append("_from_json(raw: const u8[:], out: ");
    out.append(sname);
    out.append("&) -> bool {\n");
    out.append("    var doc: json::Node[>..] = [];\n");
    out.append("    var dec: u8[>..] = [];\n");
    out.append("    let root, jerr = json::parse(raw, doc, dec);\n");
    out.append("    if root == null || jerr.len > 0 { return false; }\n");
    fi = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            let ft = g_ast_types[f.type_id as i64];
            if !dl_field_meta_str(f, "JsonName", kname) {
                kname.clear();
                kname.append(fname);
            }
            out.append("    {\n        let m = json::member(root, ");
            dl_append_escaped_lit(out, kname[..]);
            out.append(");\n        if m == null { return false; }\n");
            if fk == 1 {
                out.append("        let iv, ok = json::as_i64(m);\n        if !ok { return false; }\n        out.");
                out.append(fname);
                if ft.storage == IS_I64 { out.append(" = iv;\n"); }
                else { out.append(" = iv as! "); dl_append_int_type_name(out, ft.storage); out.append(";\n"); }
            } else if fk == 2 {
                out.append("        let fv, ok = json::as_f64(m);\n        if !ok { return false; }\n        out.");
                out.append(fname);
                if ft.storage == FS_F32 { out.append(" = fv as f32;\n"); } else { out.append(" = fv;\n"); }
            } else if fk == 3 {
                out.append("        let bv, ok = json::as_bool(m);\n        if !ok { return false; }\n        out.");
                out.append(fname); out.append(" = bv;\n");
            } else if fk == 4 {
                out.append("        let sv, ok = json::as_string(m);\n        if !ok { return false; }\n        out.");
                out.append(fname); out.append(" = \"\";\n        for _k in sv.len { out.");
                out.append(fname); out.append(".push(sv[_k]); }\n");
            } else if fk == 5 {
                out.append("        out."); out.append(fname); out.append(".clear();\n");
                out.append("        let sv, ok = json::as_string(m);\n        if !ok { return false; }\n        out.");
                out.append(fname); out.append(".append(sv);\n");
            }
            out.append("    }\n");
        }
        fi += 1;
    }
    out.append("    return true;\n}\n");
}

fn dl_emit_sql_row(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    out.append("fn ");
    out.append(sname);
    out.append("_from_row(row: const sql::Row&, out: ");
    out.append(sname);
    out.append("&) -> bool {\n");
    var fi:    u32     = 0;
    var cname: u8[>..] = [];
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            let ft = g_ast_types[f.type_id as i64];
            if !dl_field_meta_str(f, "Column", cname) {
                cname.clear();
                cname.append(fname);
            }
            out.append("    {\n");
            if fk == 1 {
                out.append("        var iv: i64 = 0;\n        if !sql::row_get_int(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", iv) { return false; }\n        out.");
                out.append(fname);
                if ft.storage == IS_I64 { out.append(" = iv;\n"); }
                else { out.append(" = iv as! "); dl_append_int_type_name(out, ft.storage); out.append(";\n"); }
            } else if fk == 2 {
                out.append("        var fv: f64 = 0.0;\n        if !sql::row_get_float(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", fv) { return false; }\n        out.");
                out.append(fname);
                if ft.storage == FS_F32 { out.append(" = fv as f32;\n"); } else { out.append(" = fv;\n"); }
            } else if fk == 3 {
                out.append("        var bv = false;\n        if !sql::row_get_bool(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", bv) { return false; }\n        out.");
                out.append(fname); out.append(" = bv;\n");
            } else if fk == 4 {
                out.append("        var tv: u8[>..] = [];\n        if !sql::row_get_text(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", tv) { return false; }\n        out.");
                out.append(fname); out.append(" = \"\";\n        for _k in tv.len { out.");
                out.append(fname); out.append(".push(tv[_k]); }\n");
            } else if fk == 5 {
                out.append("        if !sql::row_get_text(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", out."); out.append(fname); out.append(") { return false; }\n");
            }
            out.append("    }\n");
        }
        fi += 1;
    }
    out.append("    return true;\n}\n");
}

fn comp_lower_derive_all() -> i64 {
    let has_json_deco = dl_has_user_decorator("JsonName");
    let has_col_deco = dl_has_user_decorator("Column");
    let n_structs = g_ast_structs.len;
    var lowered: i64 = 0;
    var si:      i64 = 0;
    while si < n_structs {
        let st = g_ast_structs[si];
        if st.decos_len > 0 {
            var mask: u32 = 0;
            let dbase = g_tmp_decos.len;
            var saw_derive = false;
            var di: u32 = 0;
            while di < st.decos_len {
                let app = g_ast_decos[(st.decos_off + di) as i64];
                if app.type_id != NO_ID && app.type_id < g_ast_types.len &&
                   ast_span_eq_str(g_ast_types[app.type_id as i64].name, "derive") {
                    saw_derive = true;
                    var ai: u32 = 0;
                    while ai < app.args_len {
                        let an = g_ast_nodes[g_ast_node_ids[(app.args_off + ai) as i64] as i64];
                        let tname = if an.kind == NK_IDENT { ast_str(an.text) } else { "" };
                        if sh_bytes_eq(tname, "Eq") { mask = mask | DERIVE_EQ; }
                        else if sh_bytes_eq(tname, "Json") { mask = mask | DERIVE_JSON; }
                        else if sh_bytes_eq(tname, "SqlRow") { mask = mask | DERIVE_SQL_ROW; }
                        else {
                            var em: u8[>..] = "unknown @derive target (supported: Eq, Json, SqlRow): ";
                            em.append(tname);
                            g_ast_diags.push(AstDiag {
                                msg: ast_text_add(em[..]), fileidx: st.fileidx, line: app.line, col: app.col,
                            });
                        }
                        ai += 1;
                    }
                } else {
                    g_tmp_decos.push(app);
                }
                di += 1;
            }
            if saw_derive {
                let noff, nlen = ast_commit_decos(dbase);
                g_ast_structs[si].decos_off = noff;
                g_ast_structs[si].decos_len = nlen;
                // Check field support & emit synthesized K functions
                var gen: u8[>..] = [];
                if st.ns.len > 0 {
                    gen.append("namespace ");
                    gen.append(ast_str(st.ns));
                    gen.append(";\n");
                }
                if dl_mask_valid(mask) {
                    if dl_has_flag(mask, DERIVE_EQ) { dl_emit_eq(gen, st); }
                    if dl_has_flag(mask, DERIVE_JSON) { dl_emit_json(gen, st); }
                    if dl_has_flag(mask, DERIVE_SQL_ROW) { dl_emit_sql_row(gen, st); }
                }
                var fi: u32 = 0;
                while fi < st.fields_len {
                    dl_strip_field_builtin_decos(st.fields_off + fi, has_json_deco, has_col_deco);
                    fi += 1;
                }
                if gen.len > 0 {
                    let _ = comp_parse_file(gen[..], st.fileidx, false);
                    lowered += 1;
                }
            } else {
                ast_pop_tmp_decos(dbase);
            }
        }
        si += 1;
    }
    return lowered;
}
