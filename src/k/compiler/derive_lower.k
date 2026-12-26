// Pure-K self-hosted compiler — Closed, verifiable built-in
// `@derive(Eq, Json, SqlRow, Debug, Hash)` AST lowering pass (v1.2 / v1.3).
//
// Runs after parsing and before `comp_lower_fails_all()` / `comp_resolve_types()`.
// Synthesizes ordinary pure-K functions (`<Struct>_eq`, `<Struct>_to_json`,
// `<Struct>_from_json_node`, `<Struct>_from_json`, `<Struct>_from_row`,
// `<Struct>_fmt`, `<Struct>_hash`) via `comp_parse_file` so every derived
// function passes through full ownership checking, BCE, `k verify`, LSP, C11,
// TinyCC, WASI, and the pure-K native backend with zero proc-macro surface.

import strutil;
import .token;
import .ast;
import .parser;

const DERIVE_EQ:      u32 = 1;
const DERIVE_JSON:    u32 = 2;
const DERIVE_SQL_ROW: u32 = 4;
const DERIVE_DEBUG:   u32 = 8;
const DERIVE_HASH:    u32 = 16;
const DERIVE_DEFAULT: u32 = 32;
const DERIVE_ALL:     u32 = 63;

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
    requires single_flag: flag == DERIVE_EQ || flag == DERIVE_JSON || flag == DERIVE_SQL_ROW || flag == DERIVE_DEBUG || flag == DERIVE_HASH || flag == DERIVE_DEFAULT
    ensures exact: result == ((mask & flag) != 0)
{
    return (mask & flag) != 0;
}

pure fn dl_field_kind_valid(k: i32) -> bool
    ensures exact: result == (k >= 0 && k <= 8)
{
    return k >= 0 && k <= 8;
}

// Look up whether `t` names a parsed enum:
//   >= 0 : index into `g_ast_enums` of a fieldless enum
//   -2   : names an enum with payload variants (unsupported in @derive)
//   -1   : does not name an enum (treat as nested struct)
fn dl_find_fieldless_enum(t: AstType) -> i64 {
    var ei: i64 = 0;
    while ei < g_ast_enums.len {
        let en = g_ast_enums[ei];
        let name_ok = ast_span_eq(en.name, t.name);
        let ns_ok = t.ns.len == 0 || ast_span_eq(en.ns, t.ns);
        if name_ok && ns_ok {
            var vi: u32 = 0;
            while vi < en.vars_len {
                if g_ast_variants[(en.vars_off + vi) as i64].has_payload {
                    return -2;
                }
                vi += 1;
            }
            return ei;
        }
        ei += 1;
    }
    return -1;
}

// Field classification for derive synthesis:
//   0 = unsupported
//   1 = int
//   2 = float
//   3 = bool
//   4 = u8[..N] (limited string)
//   5 = u8[>..] / u8[>..<] (growable string)
//   6 = nested struct
//   7 = fieldless enum
//   8 = primitive fixed/growable array (int/float/bool, or fixed u8[N])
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
            if t.akind == AK_FIXED { return 8; }
        } else if et.kind == TY_INT || et.kind == TY_FLT || et.kind == TY_BOOL {
            if t.akind == AK_FIXED || t.akind == AK_GROW || t.akind == AK_GROWSHRINK {
                return 8;
            }
        }
        return 0;
    }
    if t.kind == TY_ENUM {
        let ei = dl_find_fieldless_enum(t);
        return if ei >= 0 { 7 } else { 0 };
    }
    if t.kind == TY_UNRESOLVED || t.kind == TY_STRUCT {
        let ei = dl_find_fieldless_enum(t);
        if ei >= 0 { return 7; }
        if ei == -2 { return 0; }
        return 6;
    }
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

fn dl_emit_enum_name_match(out: u8[>..]&, expr: const u8[:], ft: AstType, as_json: bool) {
    let ei = dl_find_fieldless_enum(ft);
    if ei < 0 { return; }
    let en = g_ast_enums[ei];
    out.append("    match ");
    out.append(expr);
    out.append(" {\n");
    var vi: u32 = 0;
    while vi < en.vars_len {
        let vn = ast_str(g_ast_variants[(en.vars_off + vi) as i64].name);
        out.append("        .");
        out.append(vn);
        if as_json {
            out.append(" => { json::format_string(out, ");
            dl_append_escaped_lit(out, vn);
            out.append("); },\n");
        } else {
            out.append(" => { out.append(");
            dl_append_escaped_lit(out, vn);
            out.append("); },\n");
        }
        vi += 1;
    }
    out.append("    }\n");
}

fn dl_emit_enum_parse_str(out: u8[>..]&, sv_name: const u8[:], target_field: const u8[:], ft: AstType) {
    let ei = dl_find_fieldless_enum(ft);
    if ei < 0 { return; }
    let en = g_ast_enums[ei];
    var vi: u32 = 0;
    while vi < en.vars_len {
        let vn = ast_str(g_ast_variants[(en.vars_off + vi) as i64].name);
        out.append(if vi == 0 { "        if " } else { "        else if " });
        out.append(sv_name);
        out.append(" == ");
        dl_append_escaped_lit(out, vn);
        out.append(" { out.");
        out.append(target_field);
        out.append(" = .");
        out.append(vn);
        out.append("; }\n");
        vi += 1;
    }
    out.append("        else { return false; }\n");
}

fn dl_validate_struct_fields(st: AstStruct, mask: u32) -> bool {
    var ok = true;
    var fi: u32 = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fk = dl_classify_field_type(f.type_id);
            if !dl_field_kind_valid(fk) || fk == 0 {
                var em: u8[>..] = "@derive does not support field type on '";
                em.append(ast_str(f.name));
                em.push('\'');
                g_ast_diags.push(AstDiag {
                    msg: ast_text_add(em[..]), fileidx: st.fileidx, line: f.line, col: f.col,
                });
                ok = false;
            } else if dl_has_flag(mask, DERIVE_SQL_ROW) && (fk == 6 || fk == 8) {
                var em: u8[>..] = "@derive(SqlRow) does not support nested struct or array field '";
                em.append(ast_str(f.name));
                em.push('\'');
                g_ast_diags.push(AstDiag {
                    msg: ast_text_add(em[..]), fileidx: st.fileidx, line: f.line, col: f.col,
                });
                ok = false;
            }
        }
        fi += 1;
    }
    return ok;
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
            if fk == 1 || fk == 2 || fk == 3 || fk == 7 {
                out.append(" && (a."); out.append(fname); out.append(" == b."); out.append(fname); out.push(')');
            } else if fk == 4 || fk == 5 || fk == 8 {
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
            let ft = g_ast_types[f.type_id as i64];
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
                out.append("    if !");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_to_json(v."); out.append(fname); out.append(", out) { return false; }\n");
            } else if fk == 7 {
                var fexpr: u8[>..] = "v.";
                fexpr.append(fname);
                dl_emit_enum_name_match(out, fexpr[..], ft, true);
            } else if fk == 8 {
                let et = g_ast_types[ft.sub as i64];
                out.append("    out.push('[');\n    for _i in v.");
                out.append(fname);
                out.append(".len {\n        if _i > 0 { out.push(','); }\n");
                if et.kind == TY_INT {
                    if et.storage == IS_U64 {
                        out.append("        json::format_int(out, v."); out.append(fname); out.append("[_i] as! i64);\n");
                    } else {
                        out.append("        json::format_int(out, v."); out.append(fname); out.append("[_i]);\n");
                    }
                } else if et.kind == TY_FLT {
                    out.append("        json::format_number(out, v."); out.append(fname); out.append("[_i]);\n");
                } else if et.kind == TY_BOOL {
                    out.append("        json::format_bool(out, v."); out.append(fname); out.append("[_i]);\n");
                }
                out.append("    }\n    out.push(']');\n");
            }
        }
        fi += 1;
    }
    out.append("    out.push('}');\n    return true;\n}\n");

    // 2. `<Name>_from_json_node` (supports nested structs & top-level `<Name>_from_json`)
    out.append("fn ");
    out.append(sname);
    out.append("_from_json_node(root: json::Node?, out: ");
    out.append(sname);
    out.append("&) -> bool {\n    if root == null { return false; }\n");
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
            } else if fk == 6 {
                out.append("        if !");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_from_json_node(m, out."); out.append(fname); out.append(") { return false; }\n");
            } else if fk == 7 {
                out.append("        let sv, ok = json::as_string(m);\n        if !ok { return false; }\n");
                dl_emit_enum_parse_str(out, "sv", fname, ft);
            } else if fk == 8 {
                let et = g_ast_types[ft.sub as i64];
                out.append("        let _is_arr = match m.val { .Arr _ => true, _ => false };\n        if !_is_arr { return false; }\n");
                if ft.akind == AK_GROW || ft.akind == AK_GROWSHRINK {
                    out.append("        out."); out.append(fname); out.append(".clear();\n");
                } else {
                    out.append("        var _idx: i64 = 0;\n");
                }
                out.append("        var _e = m.first;\n        while _e != null {\n");
                if et.kind == TY_INT {
                    out.append("            let _iv, _ok = json::as_i64(_e);\n            if !_ok { return false; }\n");
                    if ft.akind == AK_GROW || ft.akind == AK_GROWSHRINK {
                        out.append("            out."); out.append(fname); out.append(".push(_iv");
                        if et.storage != IS_I64 { out.append(" as! "); dl_append_int_type_name(out, et.storage); }
                        out.append(");\n");
                    } else {
                        out.append("            if _idx >= out."); out.append(fname); out.append(".len { return false; }\n            out.");
                        out.append(fname); out.append("[_idx] = _iv");
                        if et.storage != IS_I64 { out.append(" as! "); dl_append_int_type_name(out, et.storage); }
                        out.append(";\n            _idx += 1;\n");
                    }
                } else if et.kind == TY_FLT {
                    out.append("            let _fv, _ok = json::as_f64(_e);\n            if !_ok { return false; }\n");
                    if ft.akind == AK_GROW || ft.akind == AK_GROWSHRINK {
                        out.append("            out."); out.append(fname); out.append(".push(_fv");
                        if et.storage == FS_F32 { out.append(" as f32"); }
                        out.append(");\n");
                    } else {
                        out.append("            if _idx >= out."); out.append(fname); out.append(".len { return false; }\n            out.");
                        out.append(fname); out.append("[_idx] = _fv");
                        if et.storage == FS_F32 { out.append(" as f32"); }
                        out.append(";\n            _idx += 1;\n");
                    }
                } else if et.kind == TY_BOOL {
                    out.append("            let _bv, _ok = json::as_bool(_e);\n            if !_ok { return false; }\n");
                    if ft.akind == AK_GROW || ft.akind == AK_GROWSHRINK {
                        out.append("            out."); out.append(fname); out.append(".push(_bv);\n");
                    } else {
                        out.append("            if _idx >= out."); out.append(fname); out.append(".len { return false; }\n            out.");
                        out.append(fname); out.append("[_idx] = _bv;\n            _idx += 1;\n");
                    }
                }
                out.append("            _e .= _e.next;\n        }\n");
                if ft.akind == AK_FIXED {
                    out.append("        if _idx != out."); out.append(fname); out.append(".len { return false; }\n");
                }
            }
            out.append("    }\n");
        }
        fi += 1;
    }
    out.append("    return true;\n}\n");

    // 3. `<Name>_from_json`
    out.append("fn ");
    out.append(sname);
    out.append("_from_json(raw: const u8[:], out: ");
    out.append(sname);
    out.append("&) -> bool {\n");
    out.append("    var doc: json::Node[>..] = [];\n");
    out.append("    var dec: u8[>..] = [];\n");
    out.append("    let root, jerr = json::parse(raw, doc, dec);\n");
    out.append("    if root == null || jerr.len > 0 { return false; }\n");
    out.append("    return ");
    out.append(sname);
    out.append("_from_json_node(root, out);\n}\n");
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
            } else if fk == 7 {
                out.append("        var tv: u8[>..] = [];\n        if !sql::row_get_text(row, ");
                dl_append_escaped_lit(out, cname[..]);
                out.append(", tv) { return false; }\n");
                dl_emit_enum_parse_str(out, "tv[..]", fname, ft);
            }
            out.append("    }\n");
        }
        fi += 1;
    }
    out.append("    return true;\n}\n");
}

fn dl_emit_debug(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    out.append("fn ");
    out.append(sname);
    out.append("_fmt(v: const ");
    out.append(sname);
    out.append("&, out: u8[>..]&) -> bool {\n    out.append(");
    var hdr: u8[>..] = [];
    hdr.append(sname);
    hdr.append(" { ");
    dl_append_escaped_lit(out, hdr[..]);
    out.append(");\n");
    var first = true;
    var fi: u32 = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            let ft = g_ast_types[f.type_id as i64];
            if !first { out.append("    out.append(\", \");\n"); }
            first = false;
            var flbl: u8[>..] = [];
            flbl.append(fname);
            flbl.append(": ");
            out.append("    out.append(");
            dl_append_escaped_lit(out, flbl[..]);
            out.append(");\n");
            if fk == 1 || fk == 2 || fk == 3 {
                out.append("    format(out, v."); out.append(fname); out.append(");\n");
            } else if fk == 4 || fk == 5 {
                out.append("    out.push('\"');\n    for _i in v."); out.append(fname);
                out.append(".len {\n        let _c = v."); out.append(fname);
                out.append("[_i];\n        if _c == '\"' || _c == '\\\\' { out.push('\\\\'); }\n        out.push(_c);\n    }\n    out.push('\"');\n");
            } else if fk == 6 {
                out.append("    if !");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_fmt(v."); out.append(fname); out.append(", out) { return false; }\n");
            } else if fk == 7 {
                var fexpr: u8[>..] = "v.";
                fexpr.append(fname);
                dl_emit_enum_name_match(out, fexpr[..], ft, false);
            } else if fk == 8 {
                out.append("    out.push('[');\n    for _i in v."); out.append(fname);
                out.append(".len {\n        if _i > 0 { out.append(\", \"); }\n        format(out, v.");
                out.append(fname); out.append("[_i]);\n    }\n    out.push(']');\n");
            }
        }
        fi += 1;
    }
    out.append("    out.append(\" }\");\n    return true;\n}\n");
}

fn dl_emit_hash(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    var need_f32 = false;
    var need_f64 = false;
    var fi: u32 = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fk = dl_classify_field_type(f.type_id);
            let ft = g_ast_types[f.type_id as i64];
            if fk == 2 {
                if ft.storage == FS_F32 { need_f32 = true; } else { need_f64 = true; }
            } else if fk == 8 {
                let et = g_ast_types[ft.sub as i64];
                if et.kind == TY_FLT {
                    if et.storage == FS_F32 { need_f32 = true; } else { need_f64 = true; }
                }
            }
        }
        fi += 1;
    }
    if need_f32 {
        out.append("pure extern fn __k_dh_f32_"); out.append(sname); out.append("(v: f32) -> u32 = \"k_f32_to_bits\";\n");
    }
    if need_f64 {
        out.append("pure extern fn __k_dh_f64_"); out.append(sname); out.append("(v: f64) -> u64 = \"k_f64_to_bits\";\n");
    }
    out.append("pure fn ");
    out.append(sname);
    out.append("_hash(v: const ");
    out.append(sname);
    out.append("&) -> u64 {\n    var _h: u64 = 14695981039346656037;\n");
    fi = 0;
    while fi < st.fields_len {
        let f = g_ast_fields[(st.fields_off + fi) as i64];
        if !f.is_pad {
            let fname = ast_str(f.name);
            let fk = dl_classify_field_type(f.type_id);
            let ft = g_ast_types[f.type_id as i64];
            if fk == 1 {
                out.append("    _h = (_h ^ (v."); out.append(fname);
                if ft.storage == IS_U64 { out.append(")) * 1099511628211;\n"); }
                else { out.append(" as! u64)) * 1099511628211;\n"); }
            } else if fk == 2 {
                out.append("    _h = (_h ^ (if v."); out.append(fname); out.append(" == 0.0 { 0 as u64 } else { ");
                if ft.storage == FS_F32 {
                    out.append("__k_dh_f32_"); out.append(sname); out.append("(v."); out.append(fname); out.append(") as u64");
                } else {
                    out.append("__k_dh_f64_"); out.append(sname); out.append("(v."); out.append(fname); out.append(")");
                }
                out.append(" })) * 1099511628211;\n");
            } else if fk == 3 {
                out.append("    _h = (_h ^ (if v."); out.append(fname); out.append(" { 1 as u64 } else { 0 as u64 })) * 1099511628211;\n");
            } else if fk == 4 || fk == 5 {
                out.append("    for _i in v."); out.append(fname);
                out.append(".len { _h = (_h ^ v."); out.append(fname); out.append("[_i]) * 1099511628211; }\n");
                out.append("    _h = (_h ^ (v."); out.append(fname); out.append(".len as! u64)) * 1099511628211;\n");
            } else if fk == 6 {
                out.append("    _h = (_h ^ ");
                if ft.ns.len > 0 { out.append(ast_str(ft.ns)); out.append("::"); }
                out.append(ast_str(ft.name));
                out.append("_hash(v."); out.append(fname); out.append(")) * 1099511628211;\n");
            } else if fk == 7 {
                let ei = dl_find_fieldless_enum(ft);
                if ei >= 0 {
                    let en = g_ast_enums[ei];
                    out.append("    let _eh_"); out.append(fname); out.append(": u64 = match v."); out.append(fname); out.append(" {");
                    var vi: u32 = 0;
                    while vi < en.vars_len {
                        let vn = ast_str(g_ast_variants[(en.vars_off + vi) as i64].name);
                        out.append(" ."); out.append(vn); out.append(" => ");
                        sh_append_i64(out, vi);
                        out.push(',');
                        vi += 1;
                    }
                    out.append(" };\n    _h = (_h ^ _eh_"); out.append(fname); out.append(") * 1099511628211;\n");
                }
            } else if fk == 8 {
                let et = g_ast_types[ft.sub as i64];
                out.append("    for _i in v."); out.append(fname); out.append(".len {\n");
                if et.kind == TY_INT {
                    out.append("        _h = (_h ^ (v."); out.append(fname);
                    if et.storage == IS_U64 { out.append("[_i])) * 1099511628211;\n"); }
                    else { out.append("[_i] as! u64)) * 1099511628211;\n"); }
                } else if et.kind == TY_FLT {
                    out.append("        _h = (_h ^ (if v."); out.append(fname); out.append("[_i] == 0.0 { 0 as u64 } else { ");
                    if et.storage == FS_F32 {
                        out.append("__k_dh_f32_"); out.append(sname); out.append("(v."); out.append(fname); out.append("[_i]) as u64");
                    } else {
                        out.append("__k_dh_f64_"); out.append(sname); out.append("(v."); out.append(fname); out.append("[_i])");
                    }
                    out.append(" })) * 1099511628211;\n");
                } else if et.kind == TY_BOOL {
                    out.append("        _h = (_h ^ (if v."); out.append(fname); out.append("[_i] { 1 as u64 } else { 0 as u64 })) * 1099511628211;\n");
                }
                out.append("    }\n    _h = (_h ^ (v."); out.append(fname);
                if ft.akind == AK_FIXED { out.append(".len)) * 1099511628211;\n"); }
                else { out.append(".len as! u64)) * 1099511628211;\n"); }
            }
        }
        fi += 1;
    }
    out.append("    return _h;\n}\n");
}

fn dl_emit_default(out: u8[>..]&, st: AstStruct) {
    let sname = ast_str(st.name);
    out.append("pure fn "); out.append(sname); out.append("_default() -> "); out.append(sname);
    out.append(" {\n    return "); out.append(sname); out.append(" {};\n}\n");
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
                        else if sh_bytes_eq(tname, "Debug") { mask = mask | DERIVE_DEBUG; }
                        else if sh_bytes_eq(tname, "Hash") { mask = mask | DERIVE_HASH; }
                        else if sh_bytes_eq(tname, "Default") { mask = mask | DERIVE_DEFAULT; }
                        else {
                            var em: u8[>..] = "unknown @derive target (supported: Eq, Json, SqlRow, Debug, Hash, Default): ";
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
                if mask != 0 && dl_mask_valid(mask) && dl_validate_struct_fields(st, mask) {
                    var gen: u8[>..] = [];
                    if st.ns.len > 0 {
                        gen.append("namespace ");
                        gen.append(ast_str(st.ns));
                        gen.append(";\n");
                    }
                    if dl_has_flag(mask, DERIVE_EQ) { dl_emit_eq(gen, st); }
                    if dl_has_flag(mask, DERIVE_JSON) { dl_emit_json(gen, st); }
                    if dl_has_flag(mask, DERIVE_SQL_ROW) { dl_emit_sql_row(gen, st); }
                    if dl_has_flag(mask, DERIVE_DEBUG) { dl_emit_debug(gen, st); }
                    if dl_has_flag(mask, DERIVE_HASH) { dl_emit_hash(gen, st); }
                    if dl_has_flag(mask, DERIVE_DEFAULT) { dl_emit_default(gen, st); }
                    if gen.len > 0 {
                        let _ = comp_parse_file(gen[..], st.fileidx, false);
                        lowered += 1;
                    }
                }
                var fi: u32 = 0;
                while fi < st.fields_len {
                    dl_strip_field_builtin_decos(st.fields_off + fi, has_json_deco, has_col_deco);
                    fi += 1;
                }
            } else {
                ast_pop_tmp_decos(dbase);
            }
        }
        si += 1;
    }
    return lowered;
}
