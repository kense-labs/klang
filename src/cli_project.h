// K compiler — project scaffolding (`k init`, `k new`) and documentation
// viewer/generator (`k doc`). Pure K language core; zero extension coupling.
#pragma once

namespace klang {

inline bool IsSkippedProjectDir(string_view name) {
    return name.empty() || name[0] == '.' || name == "build" || name.starts_with("build-") ||
           name == "third_party" || name == "node_modules";
}

// Collects `.k` files from a file or directory tree (sorted lexicographically).
// When `tests_only` is true, directories yield only `*_test.k` / `test_*.k`.
inline bool CollectKFiles(const string &target, vector<string> &out, bool tests_only, string &err) {
    std::error_code ec;
    filesystem::path p(target);
    if (!filesystem::exists(p, ec)) {
        err = cat("path not found: ", target);
        return false;
    }
    if (filesystem::is_regular_file(p, ec)) {
        out.push_back(p.lexically_normal().generic_string());
        return true;
    }
    if (!filesystem::is_directory(p, ec)) {
        err = cat("not a regular file or directory: ", target);
        return false;
    }
    vector<string> found;
    filesystem::recursive_directory_iterator it(p, ec), end;
    while (!ec && it != end) {
        auto name = it->path().filename().string();
        std::error_code sec;
        if (it->is_directory(sec)) {
            if (IsSkippedProjectDir(name)) it.disable_recursion_pending();
        } else if (it->is_regular_file(sec) && name.ends_with(".k")) {
            bool match = !tests_only || name.ends_with("_test.k") || name.starts_with("test_");
            if (match) found.push_back(it->path().lexically_normal().generic_string());
        }
        it.increment(ec);
    }
    sort(found.begin(), found.end());
    for (auto &f : found) out.push_back(std::move(f));
    return true;
}

inline bool IsValidKIdent(string_view s) {
    if (s.empty()) return false;
    auto is_start = [](char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'; };
    auto is_cont = [&](char c) { return is_start(c) || (c >= '0' && c <= '9'); };
    if (!is_start(s[0])) return false;
    for (size_t i = 1; i < s.size(); i++)
        if (!is_cont(s[i])) return false;
    return true;
}

inline string SanitizeProjectName(string_view raw) {
    string s;
    for (char c : raw) {
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_')
            s += c;
        else if (c == '-' || c == ' ' || c == '.')
            s += '_';
    }
    while (!s.empty() && s[0] >= '0' && s[0] <= '9') s.insert(s.begin(), '_');
    return s.empty() ? string("app") : s;
}

inline int ScaffoldProject(const filesystem::path &dir, const string &proj_name,
                           bool is_lib, bool force, bool is_new) {
    std::error_code ec;
    if (is_new && filesystem::exists(dir, ec)) {
        bool non_empty = !filesystem::is_directory(dir, ec) ||
                         filesystem::directory_iterator(dir, ec) != filesystem::directory_iterator();
        if (non_empty && !force) {
            fprintf(stderr, "k new: destination already exists and is not empty: %s (pass --force to overwrite)\n",
                    dir.string().c_str());
            return 1;
        }
    }
    filesystem::create_directories(dir, ec);
    if (ec) {
        fprintf(stderr, "cannot create directory %s: %s\n", dir.string().c_str(), ec.message().c_str());
        return 1;
    }

    vector<pair<string, string>> files;
    if (is_lib) {
        files.push_back({
            cat(proj_name, ".k"),
            cat("namespace ", proj_name, ";\n\n"
                "// Adds two 64-bit integers and returns their sum.\n"
                "fn add(a: i64, b: i64) -> i64 {\n"
                "    a + b\n"
                "}\n")
        });
        files.push_back({
            cat(proj_name, "_test.k"),
            cat("import .", proj_name, ";\n\n"
                "fn test_add() {\n"
                "    assert(", proj_name, "::add(2, 3) == 5);\n"
                "    assert(", proj_name, "::add(-4, 4) == 0);\n"
                "}\n")
        });
    } else {
        files.push_back({
            "main.k",
            cat("import std;\n\n"
                "// Returns a greeting for the given name.\n"
                "fn greet(who: const u8[:]) -> u8[>..] {\n"
                "    var out: u8[>..] = \"Hello, \";\n"
                "    out.append(who);\n"
                "    out.append(\"!\");\n"
                "    out\n"
                "}\n\n"
                "fn main() {\n"
                "    print(greet(\"", proj_name, "\"));\n"
                "}\n")
        });
        files.push_back({
            "main_test.k",
            "import std;\n\n"
            "fn test_arithmetic() {\n"
            "    assert(2 + 2 == 4);\n"
            "    assert(max(3, 7) == 7);\n"
            "}\n"
        });
    }
    files.push_back({
        ".gitignore",
        "build/\nbuild-*/\n*.out\n*.exe\n*.wasm\n"
    });

    if (!force) {
        for (auto &[rel, _] : files) {
            auto dst = dir / rel;
            if (filesystem::exists(dst, ec)) {
                fprintf(stderr, "file already exists: %s (pass --force to overwrite)\n",
                        dst.string().c_str());
                return 1;
            }
        }
    }
    for (auto &[rel, body] : files) {
        auto dst = dir / rel;
        if (!WriteFileMakingDirs(dst.string(), body)) {
            fprintf(stderr, "cannot write %s\n", dst.string().c_str());
            return 1;
        }
    }

    printf("Created K %s '%s' in %s\n", is_lib ? "library" : "project",
           proj_name.c_str(), dir.lexically_normal().generic_string().c_str());
    for (auto &[rel, _] : files) printf("  %s\n", rel.c_str());
    if (is_lib)
        printf("\nNext steps:\n  k test %s\n  k doc %s\n",
               (dir / cat(proj_name, "_test.k")).lexically_normal().generic_string().c_str(),
               (dir / cat(proj_name, ".k")).lexically_normal().generic_string().c_str());
    else
        printf("\nNext steps:\n  k run %s\n  k test %s\n",
               (dir / "main.k").lexically_normal().generic_string().c_str(),
               dir.lexically_normal().generic_string().c_str());
    return 0;
}

inline int RunInitOrNew(bool is_new, const vector<string> &args) {
    bool is_lib = false, force = false;
    string explicit_name, target;
    const char *cmd = is_new ? "new" : "init";
    for (size_t i = 0; i < args.size(); i++) {
        const auto &a = args[i];
        if (a == "--lib") is_lib = true;
        else if (a == "--force") force = true;
        else if (a == "--name" && i + 1 < args.size()) explicit_name = args[++i];
        else if (!a.empty() && a[0] == '-') {
            fprintf(stderr, "k %s: unknown option %s (see k help %s)\n", cmd, a.c_str(), cmd);
            return 1;
        } else if (target.empty()) {
            target = a;
        } else {
            fprintf(stderr, "k %s: unexpected argument %s\n", cmd, a.c_str());
            return 1;
        }
    }
    if (is_new && target.empty()) {
        fprintf(stderr, "k new: expected a project directory name (see k help new)\n");
        return 1;
    }
    filesystem::path dir = target.empty() ? filesystem::path(".") : filesystem::path(target);
    std::error_code ec;
    filesystem::path abs = filesystem::absolute(dir, ec);
    string base = (ec ? dir : abs).lexically_normal().filename().string();
    if (base.empty() || base == ".") base = "app";
    string proj_name = explicit_name.empty() ? SanitizeProjectName(base) : explicit_name;
    if (!IsValidKIdent(proj_name)) {
        fprintf(stderr, "k %s: invalid project name '%s' (must be a valid K identifier)\n",
                cmd, proj_name.c_str());
        return 1;
    }
    return ScaffoldProject(dir, proj_name, is_lib, force, is_new);
}

// --- `k doc`: structured documentation viewer & generator -------------------

struct DocMember {
    string kind;       // "field" or "variant"
    string name;
    string signature;
    string doc;
};

struct DocItem {
    string kind;       // "fn", "struct", "decorator", "enum", "type", "const", "var", "let"
    string name;       // qualified name
    string leaf;       // unqualified leaf name
    string signature;
    int line = 0;
    string doc;
    vector<DocMember> members;
};

inline string CleanDocComment(string_view raw) {
    if (raw.empty()) return {};
    string out;
    for (size_t pos = 0; pos <= raw.size();) {
        auto end = raw.find('\n', pos);
        if (end == string_view::npos) end = raw.size();
        auto line = raw.substr(pos, end - pos);
        if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
        auto first = line.find_first_not_of(" \t");
        if (!out.empty()) out += '\n';
        if (first != string_view::npos) out += line.substr(first);
        if (end == raw.size()) break;
        pos = end + 1;
    }
    return out;
}

inline string FnSignatureString(const SFunction *sf) {
    string s;
    if (sf->isdeprecated) s += "deprecated ";
    if (sf->isexport) s += "export ";
    if (sf->isextern) s += "extern ";
    if (sf->checkfree) s += "checkfree ";
    if (sf->ispure) s += "pure ";
    if (sf->issimd) s += "simd ";
    if (sf->isinline) s += "inline ";
    if (sf->isrec) s += "recursive ";
    if (sf->async_body) s += "async ";
    s += sf->isthread ? "thread_fn " : "fn ";
    s += sf->is_async_main ? string_view("main") : sf->qname;
    DumpGenerics(s, sf->generics);
    s += "(";
    for (size_t i = 0; i < sf->params.size(); i++) {
        if (i) s += ", ";
        if (sf->params[i].borrows) s += "borrow ";
        if (sf->params[i].isvar) s += "var ";
        s += sf->params[i].name;
        if (sf->params[i].type) { s += ": "; sf->params[i].type->Dump(s); }
    }
    s += ")";
    auto &rets = sf->async_body ? sf->async_rets : sf->rets;
    if (sf->async_body ? !rets.empty() : sf->has_rets) {
        s += " -> ";
        for (size_t i = 0; i < rets.size(); i++) {
            if (i) s += ", ";
            rets[i]->Dump(s);
        }
    }
    return s;
}

inline bool ExtractFileDocs(const string &path, vector<DocItem> &items, string &err) {
    string src;
    if (!LoadSource(path, src)) {
        err = cat("cannot open file: ", path);
        return false;
    }
    Ast ast;
    ast.sink = [&](const Diagnostic &d) {
        if (err.empty()) err = d.text;
    };
    ast.sources.emplace_back(path, make_unique<string>(src));
    try {
        Parser p(ast, ast.sources[0].first, *ast.sources[0].second, 0);
        p.ParseTop();
    } catch (const CompileError &e) {
        if (err.empty()) err = e.msg;
        return false;
    }
    if (!ast.errors.empty()) {
        if (err.empty()) err = ast.errors[0].text;
        return false;
    }
    auto add_fields = [](vector<DocMember> &ms, const string &owner, const vector<Field> &fs) {
        for (auto &f : fs) {
            if (f.ispad) continue;
            string fsig = string(f.name);
            if (f.type) { fsig += ": "; f.type->Dump(fsig); }
            ms.push_back({ "field", cat(owner, ".", f.name), std::move(fsig), CleanDocComment(f.doc) });
        }
    };
    for (auto d : ast.topdecls) {
        if (auto fd = Is<FnDecl>(d)) {
            auto *sf = fd->sf;
            DocItem it;
            it.kind = "fn";
            it.name = sf->is_async_main ? string("main") : string(sf->qname);
            it.leaf = sf->is_async_main ? string("main") : string(sf->name);
            it.signature = FnSignatureString(sf);
            it.line = sf->line.line;
            it.doc = CleanDocComment(sf->doc);
            items.push_back(std::move(it));
        } else if (auto sd = Is<StructDecl>(d)) {
            auto *st = sd->st;
            DocItem it;
            it.kind = st->decorator_target != DecoratorTarget::None ? "decorator" : "struct";
            it.name = string(st->qname);
            it.leaf = string(st->name);
            it.signature = cat(it.kind, " ", st->qname);
            DumpGenerics(it.signature, st->generics);
            it.line = st->line.line;
            it.doc = CleanDocComment(st->doc);
            add_fields(it.members, it.name, st->fields);
            items.push_back(std::move(it));
        } else if (auto ed = Is<EnumDecl>(d)) {
            auto *en = ed->en;
            DocItem it;
            it.kind = "enum";
            it.name = string(en->qname);
            it.leaf = string(en->name);
            it.signature = cat("enum ", en->qname);
            DumpGenerics(it.signature, en->generics);
            it.line = en->line.line;
            it.doc = CleanDocComment(en->doc);
            for (auto &v : en->variants) {
                auto vname = cat(en->qname, ".", v.name);
                string vsig = string(v.name);
                if (!v.fields.empty()) {
                    vsig += " { ";
                    bool first = true;
                    for (auto &f : v.fields) {
                        if (f.ispad) continue;
                        if (!first) vsig += ", ";
                        first = false;
                        vsig += f.name;
                        if (f.type) { vsig += ": "; f.type->Dump(vsig); }
                    }
                    vsig += " }";
                }
                it.members.push_back({ "variant", vname, std::move(vsig), CleanDocComment(v.doc) });
            }
            items.push_back(std::move(it));
        } else if (auto ad = Is<AliasDecl>(d)) {
            auto *al = ad->al;
            DocItem it;
            it.kind = "type";
            it.name = string(al->qname);
            it.leaf = string(al->name);
            it.signature = cat("type ", al->qname);
            if (al->type) { it.signature += " = "; al->type->Dump(it.signature); }
            it.line = al->line.line;
            it.doc = CleanDocComment(al->doc);
            items.push_back(std::move(it));
        } else if (auto vd = Is<VarDecl>(d); vd && vd->isglobal && !vd->names.empty()) {
            DocItem it;
            it.kind = vd->isconst ? "const" : vd->isvar ? "var" : "let";
            auto qn = ast.QualifiedName(vd->ns, vd->names[0]);
            it.name = string(qn);
            it.leaf = string(vd->names[0]);
            it.signature = cat(it.kind, " ", qn);
            if (vd->type) { it.signature += ": "; vd->type->Dump(it.signature); }
            it.line = vd->line.line;
            it.doc = CleanDocComment(vd->doc);
            items.push_back(std::move(it));
        }
    }
    return true;
}

inline int RunDoc(const vector<string> &args) {
    string format = "text", symbol, outpath;
    vector<string> inputs;
    for (size_t i = 0; i < args.size(); i++) {
        const auto &a = args[i];
        if (a == "--format" && i + 1 < args.size()) format = args[++i];
        else if (a == "--symbol" && i + 1 < args.size()) symbol = args[++i];
        else if (a == "-o" && i + 1 < args.size()) outpath = args[++i];
        else if (!a.empty() && a[0] == '-') {
            fprintf(stderr, "k doc: unknown option %s (see k help doc)\n", a.c_str());
            return 1;
        } else {
            inputs.push_back(a);
        }
    }
    if (format != "text" && format != "markdown" && format != "json") {
        fprintf(stderr, "k doc: --format takes text, markdown or json, not %s\n", format.c_str());
        return 1;
    }
    if (inputs.empty()) inputs.push_back(".");
    vector<string> files;
    for (auto &inp : inputs) {
        string err;
        if (!CollectKFiles(inp, files, false, err)) {
            fprintf(stderr, "k doc: %s\n", err.c_str());
            return 1;
        }
    }
    if (files.empty()) {
        fprintf(stderr, "k doc: no .k files found\n");
        return 1;
    }

    struct FileDoc { string path; vector<DocItem> items; };
    vector<FileDoc> fdocs;
    int total_items = 0;
    for (auto &f : files) {
        vector<DocItem> raw;
        string err;
        if (!ExtractFileDocs(f, raw, err)) {
            PrintDiagnosticText(err);
            return 1;
        }
        vector<DocItem> kept;
        for (auto &it : raw) {
            if (!symbol.empty()) {
                bool match = it.name == symbol || it.leaf == symbol ||
                             it.name.starts_with(cat(symbol, "::"));
                if (!match) continue;
            }
            kept.push_back(std::move(it));
        }
        total_items += (int)kept.size();
        if (!kept.empty() || symbol.empty()) fdocs.push_back({ f, std::move(kept) });
    }
    if (!symbol.empty() && total_items == 0) {
        fprintf(stderr, "k doc: symbol '%s' not found\n", symbol.c_str());
        return 1;
    }

    string rendered;
    if (format == "json") {
        JsonOut j;
        j.BeginObject();
        j.Key("files");
        j.BeginArray();
        for (auto &fd : fdocs) {
            j.BeginObject();
            j.Member("path", fd.path);
            j.Key("items");
            j.BeginArray();
            for (auto &it : fd.items) {
                j.BeginObject();
                j.Member("kind", it.kind);
                j.Member("name", it.name);
                j.Member("signature", it.signature);
                j.Member("line", it.line);
                j.Member("doc", it.doc);
                j.Key("members");
                j.BeginArray();
                for (auto &m : it.members) {
                    j.BeginObject();
                    j.Member("kind", m.kind);
                    j.Member("name", m.name);
                    j.Member("signature", m.signature);
                    j.Member("doc", m.doc);
                    j.EndObject();
                }
                j.EndArray();
                j.EndObject();
            }
            j.EndArray();
            j.EndObject();
        }
        j.EndArray();
        j.EndObject();
        rendered = j.s + "\n";
    } else if (format == "markdown") {
        for (auto &fd : fdocs) {
            Append(rendered, "# `", fd.path, "`\n\n");
            for (auto &it : fd.items) {
                Append(rendered, "## `", it.name, "`\n\n```klang\n", it.signature, "\n```\n\n");
                if (!it.doc.empty()) Append(rendered, it.doc, "\n\n");
                for (auto &m : it.members) {
                    Append(rendered, "- `", m.signature, "`");
                    if (!m.doc.empty()) Append(rendered, " — ", m.doc);
                    rendered += "\n";
                }
                if (!it.members.empty()) rendered += "\n";
            }
        }
    } else {
        for (size_t fi = 0; fi < fdocs.size(); fi++) {
            auto &fd = fdocs[fi];
            if (fi) rendered += "\n";
            Append(rendered, "== ", fd.path, " ==\n");
            for (auto &it : fd.items) {
                Append(rendered, "\n", it.signature, "\n");
                if (!it.doc.empty()) {
                    for (size_t pos = 0; pos <= it.doc.size();) {
                        auto end = it.doc.find('\n', pos);
                        if (end == string::npos) end = it.doc.size();
                        Append(rendered, "    ", string_view(it.doc).substr(pos, end - pos), "\n");
                        if (end == it.doc.size()) break;
                        pos = end + 1;
                    }
                }
                for (auto &m : it.members) {
                    Append(rendered, "  ", m.kind, " ", m.signature, "\n");
                    if (!m.doc.empty()) Append(rendered, "      ", m.doc, "\n");
                }
            }
        }
    }

    if (!outpath.empty()) {
        if (!WriteFileMakingDirs(outpath, rendered)) {
            fprintf(stderr, "k doc: cannot write %s\n", outpath.c_str());
            return 1;
        }
        printf("wrote %s (%d bytes)\n", outpath.c_str(), (int)rendered.size());
    } else {
        fputs(rendered.c_str(), stdout);
    }
    return 0;
}

}  // namespace klang
