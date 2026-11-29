// K compiler — debug layout map generation (docs/design/debugging.md §6.3).
// Emits `<exe>.debug.json` under `--debug` so `k dap` can translate C frames,
// locals, globals, and packed/data-stack representations back into K values.
// Pure read-only over CodeGen state; never emits into any C output stream.
#pragma once

namespace klang {

inline string CodeGen::FormatKTypeName(TypeExpr *t) {
    if (!t) return {};
    string s;
    t->Dump(s, 128);
    return s;
}

inline string CodeGen::RegisterDebugType(TypeExpr *t) {
    if (!t || t->kind == TY_VOID || t->kind == TY_FN) return {};
    auto key = Mangle(t);
    if (debugtypes.count(key)) return key;
    debugtypes[key] = t;
    debugtypeorder.push_back(key);
    switch (t->kind) {
        case TY_SLICE:
            RegisterDebugType(t->sub);
            break;
        case TY_ARRAY:
            RegisterDebugType(t->arr->sub);
            break;
        case TY_REF:
            RegisterDebugType(t->ref->sub);
            break;
        case TY_STRUCT: {
            auto si = SI(t);
            if (si->st->callable_arity >= 0) break;
            for (size_t i = 0; i < si->st->fields.size(); ++i) {
                if (si->st->fields[i].ispad || !si->ftypes[i]) continue;
                RegisterDebugType(si->ftypes[i]);
            }
            break;
        }
        case TY_ENUM: {
            auto ei = EIOf(t);
            for (size_t vi = 0; vi < ei->en->variants.size(); ++vi) {
                auto &vf = ei->en->variants[vi].fields;
                auto &vt = ei->vftypes[vi];
                for (size_t fi = 0; fi < vf.size(); ++fi) {
                    if (vf[fi].ispad || !vt[fi]) continue;
                    RegisterDebugType(vt[fi]);
                }
            }
            break;
        }
        case TY_VARIANT: {
            auto ei = EIVar(t);
            auto vi = ei->en->VariantIndex(t->var->variant);
            auto &vf = ei->en->variants[vi].fields;
            auto &vt = ei->vftypes[vi];
            for (size_t fi = 0; fi < vf.size(); ++fi) {
                if (vf[fi].ispad || !vt[fi]) continue;
                RegisterDebugType(vt[fi]);
            }
            break;
        }
        default:
            break;
    }
    return key;
}

inline string CodeGen::DebugGlobalCName(const VarDef *d, string &storage) {
    auto it = gnames.find(d);
    if (it == gnames.end()) return {};
    const auto &g = it->second;
    if (g.starts_with("K_GL->")) {
        storage = "global_block";
        return g.substr(6);
    }
    if (auto amp = g.rfind('&'); amp != string::npos && g.ends_with(")")) {
        storage = "static";
        return g.substr(amp + 1, g.size() - amp - 2);
    }
    storage = "static";
    return g;
}

inline void CodeGen::RecordDebugFunction(FnSpec *sp, const string &cname) {
    if (!debuglines || !sp || !sp->sf || sp->sf->isextern) return;
    if (sp->sf->line.fileidx < 0 || sp->sf->line.fileidx >= (int)ast.sources.size()) return;
    auto &path = DebugFilePath(sp->sf->line.fileidx);
    if (path.empty()) return;

    DebugFn fn;
    fn.cname = cname;
    if (sp->sf->is_async_main) fn.kname = "main";
    else if (sp->sf->isnested && sp->sf->outer) fn.kname = cat(sp->sf->outer->qname, "::", sp->sf->name);
    else fn.kname = string(sp->sf->qname);
    fn.file = path;
    fn.line = sp->sf->line.line;
    fn.end = sp->sf->end.line > 0 ? sp->sf->end.line
           : (sp->body && sp->body->end.line > 0 ? sp->body->end.line : fn.line);

    set<const VarDef *> recorded;
    auto add_var = [&](const VarDef *vd, int decl_line, int end_line,
                       bool param, bool captured, bool for_binder) {
        if (!vd || !vd->type || vd->componentowner || vd->name.empty()) return;
        if (vd->name.find('#') != string_view::npos) return;
        if (!recorded.insert(vd).second) return;

        DebugLocal loc;
        loc.kname = string(vd->name);
        loc.decl_line = decl_line;
        loc.end_line = end_line;
        loc.param = param;
        loc.captured = captured;
        loc.for_binder = for_binder;

        if (auto ait = refalias.find(vd); ait != refalias.end()) {
            if (aliaspath.count(vd)) return;
            const VarDef *target = ait->second;
            while (target && refalias.count(target) && !aliaspath.count(target))
                target = refalias[target];
            if (!target || !target->type) return;
            if (target->isglobal) {
                string st;
                loc.alias_global = DebugGlobalCName(target, st);
                loc.alias_global_storage = st;
                if (loc.alias_global.empty()) return;
                loc.direct_pointee = (vd->type->kind == TY_REF && target->type->kind != TY_REF);
            } else if (auto vit = vnames.find(target); vit != vnames.end()) {
                auto raw = vit->second;
                if (raw.starts_with("(*") && raw.ends_with(")")) {
                    loc.cname = raw.substr(2, raw.size() - 3);
                    loc.indirect = true;
                } else {
                    loc.cname = raw;
                    loc.indirect = fvptr.count(target) > 0;
                }
                loc.direct_pointee = (vd->type->kind == TY_REF && target->type->kind != TY_REF);
            } else {
                return;
            }
        } else if (auto vit = vnames.find(vd); vit != vnames.end()) {
            auto raw = vit->second;
            if (raw.starts_with("(*") && raw.ends_with(")")) {
                loc.cname = raw.substr(2, raw.size() - 3);
                loc.indirect = true;
            } else {
                loc.cname = raw;
                loc.indirect = fvptr.count(vd) > 0;
            }
            if (splitroots.count(vd)) loc.direct_pointee = true;
        } else {
            return;
        }

        loc.type = RegisterDebugType(vd->type);
        if (loc.type.empty()) return;
        if (loc.direct_pointee && vd->type->kind == TY_REF)
            RegisterDebugType(vd->type->ref->sub);
        fn.locals.push_back(std::move(loc));
    };

    for (auto p : sp->params)
        add_var(p, fn.line, fn.end, true, false, false);
    if (curinfo) {
        for (auto fv : curinfo->freevars)
            add_var(fv, fn.line, fn.end, false, true, false);
    }

    function<void(Node *, int)> walk = [&](Node *n, int cur_end) {
        if (!n) return;
        if (auto b = Is<Block>(n)) {
            auto bend = b->end.line > 0 ? b->end.line : cur_end;
            for (auto st : b->stmts) walk(st, bend);
            if (b->tail) walk(b->tail, bend);
            return;
        }
        if (auto vd = Is<VarDecl>(n)) {
            if (!vd->using_anon && !vd->results) {
                for (auto d : vd->defs) {
                    auto dl = d && d->line.line > 0 ? d->line.line : vd->line.line;
                    add_var(d, dl, cur_end, false, false, false);
                }
            }
            for (auto in : vd->inits) walk(in, cur_end);
            return;
        }
        if (auto fl = Is<ForLoop>(n)) {
            auto fend = fl->body && fl->body->end.line > 0 ? fl->body->end.line : cur_end;
            if (fl->vdef) add_var(fl->vdef, fl->line.line, fend, false, false, true);
            if (fl->idxdef) add_var(fl->idxdef, fl->line.line, fend, false, false, true);
            walk(fl->iter, cur_end);
            walk(fl->body, fend);
            return;
        }
        if (auto me = Is<MatchExpr>(n)) {
            walk(me->scrutinee, cur_end);
            for (auto &arm : me->arms) {
                auto aend = arm.body && arm.body->end.line > 0 ? arm.body->end.line : cur_end;
                if (arm.binder) {
                    auto bl = arm.binder->line.line > 0 ? arm.binder->line.line : me->line.line;
                    add_var(arm.binder, bl, aend, false, false, true);
                }
                walk(arm.body, aend);
            }
            return;
        }
        n->Children([&](Node *ch) { walk(ch, cur_end); });
    };
    walk(sp->body, fn.end);
    debugfns.push_back(std::move(fn));
}

inline void CodeGen::RecordDebugGlobals() {
    if (!debuglines) return;
    for (auto g : ast.globals) {
        for (auto d : g->defs) {
            if (!d || !d->type || d->name.empty() || d->name.find('#') != string_view::npos) continue;
            string storage;
            auto cname = DebugGlobalCName(d, storage);
            if (cname.empty()) continue;
            auto tkey = RegisterDebugType(d->type);
            if (tkey.empty()) continue;
            DebugGlobal dg;
            dg.kname = g->ns.empty() ? string(d->name) : cat(g->ns, "::", d->name);
            dg.cname = std::move(cname);
            dg.storage = std::move(storage);
            dg.type = std::move(tkey);
            debugglobals.push_back(std::move(dg));
        }
    }
}

inline void CodeGen::BuildDebugMap() {
    if (!debuglines) return;
    JsonOut j;
    j.BeginObject();
    j.Member("version", 1);
    j.Member("pointer_bytes", ast.pointer_bytes);

    auto emit_struct_fields = [&](const vector<Field> &fields, const vector<TypeExpr *> &ftypes,
                                  bool fixed_layout, bool frameobj, bool isroot) {
        j.Key("fields");
        j.BeginArray();
        if (isroot) {
            int64_t off = 0;
            for (size_t i = 0; i < fields.size(); ++i) {
                if (fields[i].ispad || !ftypes[i]) continue;
                auto fat = IsResz(ftypes[i]);
                j.BeginObject();
                j.Member("name", fields[i].name);
                j.Member("offset", off);
                j.Member("type", Mangle(ftypes[i]));
                j.Member("root_ref", true);
                j.Member("fat", fat);
                j.EndObject();
                off += fat ? ast.pointer_bytes * 2 : ast.pointer_bytes;
            }
        } else if (frameobj) {
            auto n = fields.size();
            while (n > 0 && ftypes[n - 1] && IsResz(ftypes[n - 1])) n--;
            vector<Field> pre(fields.begin(), fields.begin() + n);
            vector<TypeExpr *> pret(ftypes.begin(), ftypes.begin() + n);
            auto lo = LayoutFields(pre, pret);
            for (size_t i = 0; i < n; ++i) {
                if (fields[i].ispad || !ftypes[i]) continue;
                j.BeginObject();
                j.Member("name", fields[i].name);
                j.Member("offset", lo.offs[i]);
                j.Member("type", Mangle(ftypes[i]));
                j.EndObject();
            }
            int64_t tail_off = lo.size;
            for (auto i = n; i < fields.size(); ++i) {
                if (fields[i].ispad || !ftypes[i]) continue;
                j.BeginObject();
                j.Member("name", fields[i].name);
                j.Member("offset", tail_off);
                j.Member("type", Mangle(ftypes[i]));
                j.EndObject();
                tail_off += ast.pointer_bytes + 8;
            }
        } else if (fixed_layout) {
            auto lo = LayoutFields(fields, ftypes);
            for (size_t i = 0; i < fields.size(); ++i) {
                if (fields[i].ispad || !ftypes[i]) continue;
                j.BeginObject();
                j.Member("name", fields[i].name);
                j.Member("offset", lo.offs[i]);
                j.Member("type", Mangle(ftypes[i]));
                j.EndObject();
            }
        } else {
            int64_t pad = 0;
            for (size_t i = 0; i < fields.size(); ++i) {
                if (fields[i].ispad) {
                    if (fields[i].padsize > 0) pad += fields[i].padsize;
                    continue;
                }
                if (!ftypes[i]) continue;
                j.BeginObject();
                j.Member("name", fields[i].name);
                if (pad > 0) j.Member("pad_before", pad);
                j.Member("type", Mangle(ftypes[i]));
                j.EndObject();
                pad = 0;
            }
        }
        j.EndArray();
    };

    j.Key("types");
    j.BeginObject();
    for (auto &key : debugtypeorder) {
        auto t = debugtypes[key];
        j.Key(key);
        j.BeginObject();
        j.Member("kname", FormatKTypeName(t));
        switch (t->kind) {
            case TY_INT:
                if (t->intstorage == IS_VARINT) {
                    j.Member("kind", "varint");
                    j.Member("bytes", true);
                } else {
                    j.Member("kind", "int");
                    j.Member("bits", IntBits(t->intstorage));
                    j.Member("signed", !IsUnsigned(t->intstorage));
                    j.Member("size", IntSize(t->intstorage));
                }
                break;
            case TY_FLT:
                j.Member("kind", "float");
                j.Member("bits", t->fltstorage == FS_F32 ? 32 : 64);
                j.Member("size", t->fltstorage == FS_F32 ? 4 : 8);
                break;
            case TY_BOOL:
                j.Member("kind", "bool");
                j.Member("size", 1);
                break;
            case TY_SLICE:
                j.Member("kind", "slice");
                j.Member("elem", Mangle(t->sub));
                j.Member("is_u8", IsU8(t->sub));
                j.Member("elem_bytes", IsBytesT(t->sub));
                j.Member("elem_size", IsFix(t->sub) ? FixedSize(t->sub) : (int64_t)-1);
                j.Member("size", ast.pointer_bytes + 8);
                break;
            case TY_ARRAY: {
                auto &a = *t->arr;
                j.Member("kind", "array");
                j.Member("elem", Mangle(a.sub));
                j.Member("is_u8", IsU8(a.sub));
                j.Member("elem_bytes", IsBytesT(a.sub));
                j.Member("elem_size", IsFix(a.sub) ? FixedSize(a.sub) : (int64_t)-1);
                switch (a.akind) {
                    case A_FIXED:
                        j.Member("akind", "fixed");
                        j.Member("count", ArrSize(t->arr));
                        j.Member("size", FixedSize(t));
                        break;
                    case A_LIMITED:
                        j.Member("akind", "limited");
                        if (ArrSize(t->arr) >= 0) {
                            auto ls = LenStore(t->arr);
                            j.Member("cap", ArrSize(t->arr));
                            j.Member("len_bits", IntBits(ls));
                            j.Member("data_offset", IntSize(ls));
                            j.Member("size", FixedSize(t));
                        } else {
                            j.Member("bytes", true);
                        }
                        break;
                    case A_GROW:
                    case A_GROWSHRINK:
                        j.Member("akind", "resizable");
                        j.Member("size", ast.pointer_bytes + 8);
                        break;
                    case A_VAR: {
                        auto ls = LenStore(t->arr);
                        j.Member("akind", "var");
                        j.Member("bytes", true);
                        j.Member("len_varint", ls == IS_VARINT);
                        if (ls != IS_VARINT) j.Member("len_bits", IntBits(ls));
                        break;
                    }
                }
                break;
            }
            case TY_STRUCT: {
                auto si = SI(t);
                if (si->st->callable_arity >= 0) {
                    j.Member("kind", "callable");
                    j.Member("size", FixedSize(t));
                    break;
                }
                j.Member("kind", "struct");
                j.Member("sname", si->st->name);
                auto fo = IsFrameObj(t);
                auto rt = IsRoot(t);
                auto fx = IsFix(t);
                if (fo) j.Member("frameobj", true);
                if (rt) j.Member("root", true);
                if (!fx && !fo && !rt) j.Member("bytes", true);
                if (fx) j.Member("size", FixedSize(t));
                emit_struct_fields(si->st->fields, si->ftypes, fx, fo, rt);
                break;
            }
            case TY_ENUM: {
                auto ei = EIOf(t);
                auto vm = t->enu->varmode;
                j.Member("kind", "enum");
                j.Member("ename", ei->en->name);
                j.Member("tag_size", TagSize(ei->en));
                if (vm) j.Member("bytes", true);
                else j.Member("size", FixedSize(t));
                j.Key("variants");
                j.BeginArray();
                for (size_t vi = 0; vi < ei->en->variants.size(); ++vi) {
                    j.BeginObject();
                    j.Member("name", ei->en->variants[vi].name);
                    j.Member("tag", (int64_t)vi);
                    emit_struct_fields(ei->en->variants[vi].fields, ei->vftypes[vi], !vm, false, false);
                    j.EndObject();
                }
                j.EndArray();
                break;
            }
            case TY_VARIANT: {
                auto ei = EIVar(t);
                auto vi = ei->en->VariantIndex(t->var->variant);
                auto fx = IsFix(t);
                j.Member("kind", "struct");
                j.Member("sname", cat(ei->en->name, ".", ei->en->variants[vi].name));
                if (fx) j.Member("size", FixedSize(t));
                else j.Member("bytes", true);
                emit_struct_fields(ei->en->variants[vi].fields, ei->vftypes[vi], fx, false, false);
                break;
            }
            case TY_REF: {
                auto &r = *t->ref;
                j.Member("kind", "ref");
                j.Member("target", Mangle(r.sub));
                j.Member("optional", r.optional);
                j.Member("target_bytes", IsBytesT(r.sub) && !IsResz(r.sub));
                if (r.lenstorage >= 0) {
                    if (r.lenstorage == IS_VARINT) {
                        j.Member("rel_varint", true);
                        j.Member("bytes", true);
                    } else {
                        j.Member("rel_bits", IntBits((IntStorage)r.lenstorage));
                        j.Member("size", IntSize((IntStorage)r.lenstorage));
                    }
                    if (r.pool) {
                        string st;
                        j.Member("pool", DebugGlobalCName(r.pool, st));
                        j.Member("pool_storage", st);
                    }
                } else {
                    auto fat = IsResz(r.sub);
                    j.Member("fat", fat);
                    j.Member("size", fat ? ast.pointer_bytes * 2 : ast.pointer_bytes);
                }
                break;
            }
            default:
                j.Member("kind", "opaque");
                break;
        }
        j.EndObject();
    }
    j.EndObject();

    j.Key("functions");
    j.BeginObject();
    for (auto &fn : debugfns) {
        j.Key(fn.cname);
        j.BeginObject();
        j.Member("kname", fn.kname);
        j.Member("file", fn.file);
        j.Member("line", fn.line);
        j.Member("end", fn.end);
        j.Key("locals");
        j.BeginArray();
        for (auto &loc : fn.locals) {
            j.BeginObject();
            j.Member("kname", loc.kname);
            if (!loc.cname.empty()) j.Member("cname", loc.cname);
            if (!loc.alias_global.empty()) {
                j.Member("alias_global", loc.alias_global);
                j.Member("alias_global_storage", loc.alias_global_storage);
            }
            j.Member("type", loc.type);
            j.Member("decl_line", loc.decl_line);
            j.Member("end_line", loc.end_line);
            if (loc.param) j.Member("param", true);
            if (loc.captured) j.Member("captured", true);
            if (loc.indirect) j.Member("indirect", true);
            if (loc.direct_pointee) j.Member("direct_pointee", true);
            if (loc.for_binder) j.Member("for_binder", true);
            j.EndObject();
        }
        j.EndArray();
        j.EndObject();
    }
    j.EndObject();

    j.Key("globals");
    j.BeginArray();
    for (auto &dg : debugglobals) {
        j.BeginObject();
        j.Member("kname", dg.kname);
        j.Member("cname", dg.cname);
        j.Member("storage", dg.storage);
        j.Member("type", dg.type);
        j.EndObject();
    }
    j.EndArray();

    j.EndObject();
    debugmap = std::move(j.s);
    EmitNatvis();
}

inline void CodeGen::EmitNatvis() {
    auto esc = [](string_view s) {
        string out;
        out.reserve(s.size());
        for (char ch : s) {
            switch (ch) {
                case '&': out += "&amp;"; break;
                case '<': out += "&lt;"; break;
                case '>': out += "&gt;"; break;
                case '"': out += "&quot;"; break;
                default: out += ch; break;
            }
        }
        return out;
    };
    string out = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
                 "<AutoVisualizer xmlns=\"http://schemas.microsoft.com/vstudio/debugger/natvis/2010\">\n"
                 "  <Type Name=\"k_rhdr\">\n"
                 "    <DisplayString>len={len}</DisplayString>\n"
                 "  </Type>\n";
    set<string> seen;
    seen.insert("k_rhdr");
    for (auto &[id, t] : debugtypes) {
        if (!t || !IsFix(t) || t->kind == TY_VOID || t->kind == TY_INT || t->kind == TY_FLT ||
            t->kind == TY_BOOL || t->kind == TY_REF)
            continue;
        auto ct = CT(t);
        if (ct.empty() || !seen.insert(ct).second) continue;
        if (t->kind == TY_SLICE) {
            Append(out, "  <Type Name=\"", esc(ct), "\">\n");
            if (IsU8(t->sub)) {
                out += "    <DisplayString>{data,[len]s8}</DisplayString>\n"
                       "    <StringView>data,[len]s8</StringView>\n"
                       "    <Expand>\n"
                       "      <Item Name=\"len\">len</Item>\n"
                       "      <ArrayItems><Size>len</Size><ValuePointer>data</ValuePointer></ArrayItems>\n"
                       "    </Expand>\n";
            } else if (IsFix(t->sub)) {
                out += "    <DisplayString>len={len}</DisplayString>\n"
                       "    <Expand>\n"
                       "      <Item Name=\"len\">len</Item>\n"
                       "      <ArrayItems><Size>len</Size><ValuePointer>data</ValuePointer></ArrayItems>\n"
                       "    </Expand>\n";
            } else {
                out += "    <DisplayString>len={len}</DisplayString>\n";
            }
            out += "  </Type>\n";
        } else if (t->kind == TY_ARRAY) {
            auto &a = *t->arr;
            if (a.akind == A_FIXED) {
                auto n = ArrSize(t->arr);
                Append(out, "  <Type Name=\"", esc(ct), "\">\n");
                if (IsU8(a.sub))
                    Append(out, "    <DisplayString>{e,[", n, "]s8}</DisplayString>\n",
                           "    <StringView>e,[", n, "]s8</StringView>\n");
                else
                    Append(out, "    <DisplayString>[", n, "]</DisplayString>\n");
                Append(out, "    <Expand>\n"
                            "      <ArrayItems><Size>", n, "</Size><ValuePointer>e</ValuePointer></ArrayItems>\n"
                            "    </Expand>\n"
                            "  </Type>\n");
            } else if (a.akind == A_LIMITED && ArrSize(t->arr) >= 0) {
                Append(out, "  <Type Name=\"", esc(ct), "\">\n");
                if (IsU8(a.sub))
                    out += "    <DisplayString>{e,[len]s8}</DisplayString>\n"
                           "    <StringView>e,[len]s8</StringView>\n";
                else
                    out += "    <DisplayString>len={len}</DisplayString>\n";
                out += "    <Expand>\n"
                       "      <Item Name=\"len\">len</Item>\n"
                       "      <ArrayItems><Size>len</Size><ValuePointer>e</ValuePointer></ArrayItems>\n"
                       "    </Expand>\n"
                       "  </Type>\n";
            }
        } else if (t->kind == TY_STRUCT) {
            auto si = SI(t);
            if (!IsFix(t) || si->st->callable_arity >= 0 || si->st->closure || si->st->task_frame)
                continue;
            vector<pair<string, string>> fields;
            for (size_t i = 0; i < si->st->fields.size(); ++i) {
                auto &f = si->st->fields[i];
                if (f.ispad || !si->ftypes[i]) continue;
                fields.emplace_back(string(f.name), Sanitize(f.name));
            }
            Append(out, "  <Type Name=\"", esc(ct), "\">\n    <DisplayString>", esc(si->st->name));
            if (!fields.empty()) {
                out += " {{ ";
                for (size_t i = 0; i < fields.size() && i < 4; ++i) {
                    if (i) out += ", ";
                    Append(out, esc(fields[i].first), "={", esc(fields[i].second), "}");
                }
                if (fields.size() > 4) out += ", ...";
                out += " }}";
            }
            out += "</DisplayString>\n";
            if (!fields.empty()) {
                out += "    <Expand>\n";
                for (auto &[kn, cn] : fields)
                    Append(out, "      <Item Name=\"", esc(kn), "\">", esc(cn), "</Item>\n");
                out += "    </Expand>\n";
            }
            out += "  </Type>\n";
        } else if (t->kind == TY_ENUM && !t->enu->varmode) {
            auto ei = EIOf(t);
            Append(out, "  <Type Name=\"", esc(ct), "\">\n");
            for (size_t vi = 0; vi < ei->en->variants.size(); ++vi) {
                auto &v = ei->en->variants[vi];
                bool has_fields = false;
                for (size_t fi = 0; fi < v.fields.size(); ++fi)
                    if (!v.fields[fi].ispad && ei->vftypes[vi][fi]) { has_fields = true; break; }
                auto vname = esc(v.name);
                if (!has_fields) {
                    Append(out, "    <DisplayString Condition=\"tag == ", vi, "\">", vname, "</DisplayString>\n");
                } else {
                    auto ufield = cat("u.v_", Sanitize(v.name));
                    Append(out, "    <DisplayString Condition=\"tag == ", vi, "\">", vname, " {", esc(ufield), "}</DisplayString>\n");
                }
            }
            out += "    <Expand>\n";
            for (size_t vi = 0; vi < ei->en->variants.size(); ++vi) {
                auto &v = ei->en->variants[vi];
                bool has_fields = false;
                for (size_t fi = 0; fi < v.fields.size(); ++fi)
                    if (!v.fields[fi].ispad && ei->vftypes[vi][fi]) { has_fields = true; break; }
                if (!has_fields) continue;
                auto ufield = cat("u.v_", Sanitize(v.name));
                Append(out, "      <ExpandedItem Condition=\"tag == ", vi, "\">", esc(ufield), "</ExpandedItem>\n");
            }
            out += "    </Expand>\n  </Type>\n";
        }
    }
    out += "</AutoVisualizer>\n";
    natvis = std::move(out);
}

}  // namespace klang
