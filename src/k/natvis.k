// Stage-1 self-hosted K implementation of Visual Studio `.natvis` XML
// visualization generator for `--debug` builds (formerly in `src/codegen_debugmap.h`).

import .strutil;

fn sh_natvis_esc(out: u8[>..]&, s: const u8[:]) {
    for i in s.len {
        let c = s[i];
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else { out.push(c); }
    }
}

// Emits a complete Visual Studio `.natvis` XML file from a packed NUL-delimited
// record stream:
//   "S" ct is_u8("1"/"0") is_fix("1"/"0")
//   "F" ct is_u8("1"/"0") count_str
//   "L" ct is_u8("1"/"0")
//   "T" ct sname field_count (kname cname)...
//   "E" ct variant_count (vname has_fields("1"/"0") ufield)...
fn sh_natvis_emit(packed: const u8[:], out: u8[>..]&) {
    out.append("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n");
    out.append("<AutoVisualizer xmlns=\"http://schemas.microsoft.com/vstudio/debugger/natvis/2010\">\n");
    out.append("  <Type Name=\"k_rhdr\">\n");
    out.append("    <DisplayString>len={len}</DisplayString>\n");
    out.append("  </Type>\n");

    var cur = ShCursor { pos: 0 };
    while cur.pos < packed.len {
        let k0, k1 = sh_cur_str(packed, cur);
        let kind = packed[k0..k1];
        if kind.len == 0 { break; }
        let ct0, ct1 = sh_cur_str(packed, cur);
        let ct = packed[ct0..ct1];

        if kind == "S" {
            let u0, u1 = sh_cur_str(packed, cur);
            let f0, f1 = sh_cur_str(packed, cur);
            let is_u8 = packed[u0..u1] == "1";
            let is_fix = packed[f0..f1] == "1";
            out.append("  <Type Name=\"");
            sh_natvis_esc(out, ct);
            out.append("\">\n");
            if is_u8 {
                out.append("    <DisplayString>{data,[len]s8}</DisplayString>\n");
                out.append("    <StringView>data,[len]s8</StringView>\n");
                out.append("    <Expand>\n");
                out.append("      <Item Name=\"len\">len</Item>\n");
                out.append("      <ArrayItems><Size>len</Size><ValuePointer>data</ValuePointer></ArrayItems>\n");
                out.append("    </Expand>\n");
            } else if is_fix {
                out.append("    <DisplayString>len={len}</DisplayString>\n");
                out.append("    <Expand>\n");
                out.append("      <Item Name=\"len\">len</Item>\n");
                out.append("      <ArrayItems><Size>len</Size><ValuePointer>data</ValuePointer></ArrayItems>\n");
                out.append("    </Expand>\n");
            } else {
                out.append("    <DisplayString>len={len}</DisplayString>\n");
            }
            out.append("  </Type>\n");
        } else if kind == "F" {
            let u0, u1 = sh_cur_str(packed, cur);
            let n0, n1 = sh_cur_str(packed, cur);
            let is_u8 = packed[u0..u1] == "1";
            let nstr = packed[n0..n1];
            out.append("  <Type Name=\"");
            sh_natvis_esc(out, ct);
            out.append("\">\n");
            if is_u8 {
                out.append("    <DisplayString>{e,[");
                out.append(nstr);
                out.append("]s8}</DisplayString>\n    <StringView>e,[");
                out.append(nstr);
                out.append("]s8</StringView>\n");
            } else {
                out.append("    <DisplayString>[");
                out.append(nstr);
                out.append("]</DisplayString>\n");
            }
            out.append("    <Expand>\n      <ArrayItems><Size>");
            out.append(nstr);
            out.append("</Size><ValuePointer>e</ValuePointer></ArrayItems>\n    </Expand>\n  </Type>\n");
        } else if kind == "L" {
            let u0, u1 = sh_cur_str(packed, cur);
            let is_u8 = packed[u0..u1] == "1";
            out.append("  <Type Name=\"");
            sh_natvis_esc(out, ct);
            out.append("\">\n");
            if is_u8 {
                out.append("    <DisplayString>{e,[len]s8}</DisplayString>\n");
                out.append("    <StringView>e,[len]s8</StringView>\n");
            } else {
                out.append("    <DisplayString>len={len}</DisplayString>\n");
            }
            out.append("    <Expand>\n      <Item Name=\"len\">len</Item>\n");
            out.append("      <ArrayItems><Size>len</Size><ValuePointer>e</ValuePointer></ArrayItems>\n");
            out.append("    </Expand>\n  </Type>\n");
        } else if kind == "T" {
            let sn0, sn1 = sh_cur_str(packed, cur);
            let fc0, fc1 = sh_cur_str(packed, cur);
            let fcount = sh_parse_i64_dec(packed[fc0..fc1]);
            let fields_start = cur.pos;

            out.append("  <Type Name=\"");
            sh_natvis_esc(out, ct);
            out.append("\">\n    <DisplayString>");
            sh_natvis_esc(out, packed[sn0..sn1]);
            if fcount > 0 {
                out.append(" {{ ");
                for i in fcount {
                    let kn0, kn1 = sh_cur_str(packed, cur);
                    let cn0, cn1 = sh_cur_str(packed, cur);
                    if i < 4 {
                        if i > 0 { out.append(", "); }
                        sh_natvis_esc(out, packed[kn0..kn1]);
                        out.append("={");
                        sh_natvis_esc(out, packed[cn0..cn1]);
                        out.push('}');
                    }
                }
                if fcount > 4 { out.append(", ..."); }
                out.append(" }}");
            }
            out.append("</DisplayString>\n");
            if fcount > 0 {
                out.append("    <Expand>\n");
                var fcur = ShCursor { pos: fields_start };
                for i in fcount {
                    let kn0, kn1 = sh_cur_str(packed, fcur);
                    let cn0, cn1 = sh_cur_str(packed, fcur);
                    out.append("      <Item Name=\"");
                    sh_natvis_esc(out, packed[kn0..kn1]);
                    out.append("\">");
                    sh_natvis_esc(out, packed[cn0..cn1]);
                    out.append("</Item>\n");
                }
                out.append("    </Expand>\n");
            }
            out.append("  </Type>\n");
        } else if kind == "E" {
            let vc0, vc1 = sh_cur_str(packed, cur);
            let vcount = sh_parse_i64_dec(packed[vc0..vc1]);
            let vars_start = cur.pos;

            out.append("  <Type Name=\"");
            sh_natvis_esc(out, ct);
            out.append("\">\n");
            for vi in vcount {
                let vn0, vn1 = sh_cur_str(packed, cur);
                let hf0, hf1 = sh_cur_str(packed, cur);
                let uf0, uf1 = sh_cur_str(packed, cur);
                let has_fields = packed[hf0..hf1] == "1";
                out.append("    <DisplayString Condition=\"tag == ");
                format(out, vi);
                out.append("\">");
                sh_natvis_esc(out, packed[vn0..vn1]);
                if has_fields {
                    out.append(" {");
                    sh_natvis_esc(out, packed[uf0..uf1]);
                    out.push('}');
                }
                out.append("</DisplayString>\n");
            }
            out.append("    <Expand>\n");
            var vcur = ShCursor { pos: vars_start };
            for vi in vcount {
                let _, _ = sh_cur_str(packed, vcur);
                let hf0, hf1 = sh_cur_str(packed, vcur);
                let uf0, uf1 = sh_cur_str(packed, vcur);
                if packed[hf0..hf1] == "1" {
                    out.append("      <ExpandedItem Condition=\"tag == ");
                    format(out, vi);
                    out.append("\">");
                    sh_natvis_esc(out, packed[uf0..uf1]);
                    out.append("</ExpandedItem>\n");
                }
            }
            out.append("    </Expand>\n  </Type>\n");
        }
    }

    out.append("</AutoVisualizer>\n");
}
