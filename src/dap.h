// K compiler — Debug Adapter Protocol proxy (`k dap`, docs/design/debugging.md §6).
// Speaks DAP over stdin/stdout to an editor (VS Code, Neovim, Helix, etc.), drives
// `lldb-dap` underneath over pipes, auto-builds `.k` targets with `--debug`, and uses
// `<exe>.debug.json` to render K call stacks, K locals/globals, K values, stepping
// past `<k-generated>`, and runtime check failure stops.
#pragma once

namespace klang {

// Forward declaration (implemented in main.cpp).
void SetBinaryStdio();

namespace dap {

// --- JSON serialization helpers ---------------------------------------------

inline void WriteJson(JsonOut &j, const Json &v) {
    switch (v.kind) {
        case Json::NUL:    j.Null(); break;
        case Json::BOOL:   j.Bool(v.b); break;
        case Json::NUMBER:
            if (v.num == floor(v.num) && fabs(v.num) < 9e15) j.Int((int64_t)v.num);
            else {
                j.Sep();
                char buf[64];
                snprintf(buf, sizeof buf, "%.15g", v.num);
                j.s += buf;
            }
            break;
        case Json::STRING: j.Str(v.str); break;
        case Json::ARRAY:
            j.BeginArray();
            for (auto &el : v.arr) WriteJson(j, el);
            j.EndArray();
            break;
        case Json::OBJECT:
            j.BeginObject();
            for (auto &[k, val] : v.obj) {
                j.Key(k);
                WriteJson(j, val);
            }
            j.EndObject();
            break;
    }
}

inline string SerializeJson(const Json &v) {
    JsonOut j;
    WriteJson(j, v);
    return std::move(j.s);
}

inline Json MakeBool(bool b) { Json j; j.kind = Json::BOOL; j.b = b; return j; }
inline Json MakeInt(int64_t n) { Json j; j.kind = Json::NUMBER; j.num = (double)n; return j; }
inline Json MakeStr(string s) { Json j; j.kind = Json::STRING; j.str = std::move(s); return j; }
inline Json MakeObj() { Json j; j.kind = Json::OBJECT; return j; }
inline Json MakeArr() { Json j; j.kind = Json::ARRAY; return j; }

inline void SetField(Json &obj, string key, Json val) {
    if (obj.kind != Json::OBJECT) obj.kind = Json::OBJECT;
    for (auto &[k, v] : obj.obj) {
        if (k == key) { v = std::move(val); return; }
    }
    obj.obj.emplace_back(std::move(key), std::move(val));
}

inline Json *GetMut(Json &obj, const string &key) {
    if (obj.kind != Json::OBJECT) return nullptr;
    for (auto &[k, v] : obj.obj) if (k == key) return &v;
    return nullptr;
}

inline bool DecodeBase64(string_view in, vector<uint8_t> &out) {
    static const int8_t T[256] = {
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,62,-1,-1,-1,63,
        52,53,54,55,56,57,58,59,60,61,-1,-1,-1,-2,-1,-1,
        -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9,10,11,12,13,14,
        15,16,17,18,19,20,21,22,23,24,25,-1,-1,-1,-1,-1,
        -1,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,
        41,42,43,44,45,46,47,48,49,50,51,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
        -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    };
    out.clear();
    out.reserve((in.size() * 3) / 4);
    uint32_t val = 0;
    int bits = -8;
    for (unsigned char c : in) {
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        int d = T[c];
        if (d == -2) break;  // '=' padding
        if (d < 0) return false;
        val = (val << 6) | (uint32_t)d;
        bits += 6;
        if (bits >= 0) {
            out.push_back((uint8_t)((val >> bits) & 0xFF));
            bits -= 8;
        }
    }
    return true;
}

inline bool ParseHexAddr(string_view s, uint64_t &out) {
    while (!s.empty() && isspace((unsigned char)s.front())) s.remove_prefix(1);
    if (s.size() >= 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) s.remove_prefix(2);
    if (s.empty()) return false;
    uint64_t v = 0;
    size_t digits = 0;
    for (char c : s) {
        uint64_t d;
        if (c >= '0' && c <= '9') d = (uint64_t)(c - '0');
        else if (c >= 'a' && c <= 'f') d = (uint64_t)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') d = (uint64_t)(c - 'A' + 10);
        else break;
        v = (v << 4) | d;
        digits++;
    }
    if (!digits) return false;
    out = v;
    return true;
}

inline string HexAddr(uint64_t addr) {
    char buf[32];
    snprintf(buf, sizeof buf, "0x%llx", (unsigned long long)addr);
    return buf;
}

inline string TrimSpace(string_view s) {
    while (!s.empty() && isspace((unsigned char)s.front())) s.remove_prefix(1);
    while (!s.empty() && isspace((unsigned char)s.back())) s.remove_suffix(1);
    return string(s);
}

// --- Locating lldb-dap ------------------------------------------------------

inline bool CanRunLldbDap(const string &p) {
    if (p.empty() || !FileExists(p)) return false;
    auto r = RunProcess({ p, "--help" }, "", false, nullptr, 10000);
    return r.started && r.code == 0;
}

inline string FindLldbDap(const string &override_path) {
    if (K_FAULT_INJECT("dap.no_lldb_dap")) return {};
    unordered_set<string> tried;
    auto can_run = [&](const string &p) -> bool {
        if (p.empty() || !tried.insert(p).second) return false;
        return CanRunLldbDap(p);
    };
    auto check = [&](const string &p) -> string {
        if (p.empty()) return {};
        if (FileExists(p)) return can_run(p) ? p : string {};
        auto resolved = FindOnPath(p);
        return (!resolved.empty() && can_run(resolved)) ? resolved : string {};
    };
    if (auto p = check(override_path); !p.empty()) return p;
    if (auto env = getenv("K_LLDB_DAP"); env && *env) {
        if (auto p = check(env); !p.empty()) return p;
    }
    #ifdef __APPLE__
        if (!K_FAULT_INJECT("dap.no_xcrun")) {
            auto r = RunProcess({ "xcrun", "--find", "lldb-dap" });
            if (r.started && r.code == 0) {
                auto p = TrimSpace(r.output);
                if (!p.empty() && can_run(p)) return p;
            }
        }
    #endif
    if (auto p = check("lldb-dap"); !p.empty()) return p;
    if (auto p = check("lldb-vscode"); !p.empty()) return p;
    #ifdef _WIN32
        for (auto cand : { "C:\\Program Files\\LLVM\\bin\\lldb-dap.exe",
                           "C:\\Program Files\\LLVM\\bin\\lldb-vscode.exe" })
            if (can_run(cand)) return cand;
    #else
        for (auto cand : { "/Applications/Xcode.app/Contents/Developer/usr/bin/lldb-dap",
                           "/Library/Developer/CommandLineTools/usr/bin/lldb-dap",
                           "/opt/homebrew/opt/llvm/bin/lldb-dap",
                           "/usr/local/opt/llvm/bin/lldb-dap",
                           "/usr/bin/lldb-dap",
                           "/usr/bin/lldb-vscode" })
            if (can_run(cand)) return cand;
    #endif
    return {};
}

// --- Debug Map data model ---------------------------------------------------

struct DapField {
    string name, type;
    int64_t offset = 0;
    int64_t pad_before = 0;
    bool root_ref = false;
    bool fat = false;
};

struct DapVariant {
    string name;
    int64_t tag = 0;
    vector<DapField> fields;
};

struct DapType {
    string kind, kname, sname, ename, elem, akind, target, pool, pool_storage;
    int bits = 0, len_bits = 0, rel_bits = 0;
    int64_t size = -1, elem_size = -1, count = 0, cap = 0, data_offset = 0, tag_size = 1;
    bool is_signed = false, is_u8 = false, elem_bytes = false, bytes = false;
    bool len_varint = false, frameobj = false, root = false;
    bool optional = false, fat = false, target_bytes = false, rel_varint = false;
    vector<DapField> fields;
    vector<DapVariant> variants;
};

struct DapLocal {
    string kname, cname, alias_global, alias_global_storage, type;
    int decl_line = 0, end_line = 0;
    bool param = false, captured = false, indirect = false;
    bool direct_pointee = false, for_binder = false;
};

struct DapFn {
    string cname, kname, file;
    int line = 0, end = 0;
    vector<DapLocal> locals;
};

struct DapGlobal {
    string kname, cname, storage, type;
};

struct DapMap {
    int pointer_bytes = 8;
    unordered_map<string, DapType> types;
    unordered_map<string, DapFn> fns;
    vector<DapGlobal> globals;
    bool loaded = false;

    static vector<DapField> ParseFields(const Json &arr) {
        vector<DapField> out;
        if (arr.kind != Json::ARRAY) return out;
        for (auto &f : arr.arr) {
            DapField df;
            df.name = f.Str("name");
            df.type = f.Str("type");
            df.offset = JsonInt(f.Get("offset"));
            df.pad_before = JsonInt(f.Get("pad_before"));
            df.root_ref = JsonBool(f.Get("root_ref"));
            df.fat = JsonBool(f.Get("fat"));
            out.push_back(std::move(df));
        }
        return out;
    }

    bool LoadFile(const string &path) {
        string text;
        if (!klang::LoadFile(path, text)) return false;
        try {
            auto root = ParseJson(text);
            if (root.kind != Json::OBJECT) return false;
            pointer_bytes = (int)JsonInt(root.Get("pointer_bytes"), 8);
            types.clear();
            fns.clear();
            globals.clear();
            if (auto ts = root.Get("types"); ts && ts->kind == Json::OBJECT) {
                for (auto &[id, tv] : ts->obj) {
                    DapType dt;
                    dt.kind = tv.Str("kind");
                    dt.kname = tv.Str("kname");
                    dt.sname = tv.Str("sname");
                    dt.ename = tv.Str("ename");
                    dt.elem = tv.Str("elem");
                    dt.akind = tv.Str("akind");
                    dt.target = tv.Str("target");
                    dt.pool = tv.Str("pool");
                    dt.pool_storage = tv.Str("pool_storage");
                    dt.bits = (int)JsonInt(tv.Get("bits"));
                    dt.len_bits = (int)JsonInt(tv.Get("len_bits"));
                    dt.rel_bits = (int)JsonInt(tv.Get("rel_bits"));
                    dt.size = JsonInt(tv.Get("size"), -1);
                    dt.elem_size = JsonInt(tv.Get("elem_size"), -1);
                    dt.count = JsonInt(tv.Get("count"));
                    dt.cap = JsonInt(tv.Get("cap"));
                    dt.data_offset = JsonInt(tv.Get("data_offset"));
                    dt.tag_size = JsonInt(tv.Get("tag_size"), 1);
                    dt.is_signed = JsonBool(tv.Get("signed"));
                    dt.is_u8 = JsonBool(tv.Get("is_u8"));
                    dt.elem_bytes = JsonBool(tv.Get("elem_bytes"));
                    dt.bytes = JsonBool(tv.Get("bytes"));
                    dt.len_varint = JsonBool(tv.Get("len_varint"));
                    dt.frameobj = JsonBool(tv.Get("frameobj"));
                    dt.root = JsonBool(tv.Get("root"));
                    dt.optional = JsonBool(tv.Get("optional"));
                    dt.fat = JsonBool(tv.Get("fat"));
                    dt.target_bytes = JsonBool(tv.Get("target_bytes"));
                    dt.rel_varint = JsonBool(tv.Get("rel_varint"));
                    if (auto fs = tv.Get("fields")) dt.fields = ParseFields(*fs);
                    if (auto vs = tv.Get("variants"); vs && vs->kind == Json::ARRAY) {
                        for (auto &v : vs->arr) {
                            DapVariant dv;
                            dv.name = v.Str("name");
                            dv.tag = JsonInt(v.Get("tag"));
                            if (auto vfs = v.Get("fields")) dv.fields = ParseFields(*vfs);
                            dt.variants.push_back(std::move(dv));
                        }
                    }
                    types[id] = std::move(dt);
                }
            }
            if (auto fs = root.Get("functions"); fs && fs->kind == Json::OBJECT) {
                for (auto &[cname, fv] : fs->obj) {
                    DapFn fn;
                    fn.cname = cname;
                    fn.kname = fv.Str("kname");
                    fn.file = fv.Str("file");
                    fn.line = (int)JsonInt(fv.Get("line"));
                    fn.end = (int)JsonInt(fv.Get("end"));
                    for (auto &lv : fv.Arr("locals")) {
                        DapLocal loc;
                        loc.kname = lv.Str("kname");
                        loc.cname = lv.Str("cname");
                        loc.alias_global = lv.Str("alias_global");
                        loc.alias_global_storage = lv.Str("alias_global_storage");
                        loc.type = lv.Str("type");
                        loc.decl_line = (int)JsonInt(lv.Get("decl_line"));
                        loc.end_line = (int)JsonInt(lv.Get("end_line"));
                        loc.param = JsonBool(lv.Get("param"));
                        loc.captured = JsonBool(lv.Get("captured"));
                        loc.indirect = JsonBool(lv.Get("indirect"));
                        loc.direct_pointee = JsonBool(lv.Get("direct_pointee"));
                        loc.for_binder = JsonBool(lv.Get("for_binder"));
                        fn.locals.push_back(std::move(loc));
                    }
                    fns[cname] = std::move(fn);
                }
            }
            for (auto &gv : root.Arr("globals")) {
                DapGlobal dg;
                dg.kname = gv.Str("kname");
                dg.cname = gv.Str("cname");
                dg.storage = gv.Str("storage");
                dg.type = gv.Str("type");
                globals.push_back(std::move(dg));
            }
            loaded = true;
            return true;
        } catch (...) {
            return false;
        }
    }
};

// --- DAP Session Proxy ------------------------------------------------------

struct DapOptions {
    string self_exe;
    string lldb_dap_override;
    string stdlib_dir;
    string cc_request;
};

struct DapSession {
    DapOptions opts;
    PipeProcess backend;
    bool backend_started = false;
    string lldb_dap_path;

    // Incoming work queue (fed by client stdin thread and backend stdout thread).
    struct Item {
        enum Kind { ClientMsg, BackendEvent, ClientEof, BackendEof } kind;
        Json msg;
    };
    mutex q_mu;
    condition_variable q_cv;
    deque<Item> queue;

    // Pending backend requests keyed by backend seq.
    mutex pend_mu;
    condition_variable pend_cv;
    struct Pending {
        bool done = false;
        Json resp;
    };
    unordered_map<int64_t, shared_ptr<Pending>> pending;
    bool backend_eof = false;

    mutex client_write_mu;
    atomic<int64_t> client_seq { 1 };
    atomic<int64_t> backend_seq { 1 };

    // Debug state owned exclusively by the main worker thread.
    DapMap dmap;
    bool fail_bps_installed = false;
    vector<Json> user_fn_bps;
    int auto_step_depth = 0;

    struct FrameInfo {
        int64_t lldb_id = 0;
        string cname;
        int line = 0;
        const DapFn *fn = nullptr;
    };
    unordered_map<int64_t, FrameInfo> frame_map;

    struct LldbVar {
        string name;
        string value;
        string type;
        string mem_ref;
        int64_t var_ref = 0;
    };
    unordered_map<int64_t, unordered_map<string, LldbVar>> frame_lldb_vars;
    unordered_map<string, uint64_t> global_addr_cache;

    // Per-stop 4 KB memory page cache.
    unordered_map<uint64_t, vector<uint8_t>> mem_pages;

    struct NamedChild {
        string name;
        uint64_t addr = 0;
        string type_id;
        bool inline_bytes = false;
        bool direct_pointee = false;
        string display_type_override;
    };

    struct VarHandle {
        enum Kind { FrameLocals, Globals, Fields, Elements } kind = FrameLocals;
        int64_t frame_id = 0;
        vector<NamedChild> fields;
        uint64_t data_addr = 0;
        int64_t count = 0;
        int64_t elem_size = 0;
        string elem_type;
        bool elem_bytes = false;
        vector<uint64_t> var_addrs;
    };
    static constexpr int64_t HANDLE_BASE = 100000;
    vector<VarHandle> handles;

    struct ExceptionRecord {
        bool active = false;
        string id;
        string description;
        string file;
        int line = 0;
    } last_exception;

    void ClearStopCaches() {
        frame_map.clear();
        frame_lldb_vars.clear();
        global_addr_cache.clear();
        mem_pages.clear();
        handles.clear();
        last_exception = {};
    }

    int64_t AllocHandle(VarHandle h) {
        handles.push_back(std::move(h));
        return HANDLE_BASE + (int64_t)handles.size() - 1;
    }

    // --- Framing I/O --------------------------------------------------------

    void SendToClient(const Json &msg) {
        auto body = SerializeJson(msg);
        lock_guard<mutex> lk(client_write_mu);
        fprintf(stdout, "Content-Length: %zu\r\n\r\n", body.size());
        fwrite(body.data(), 1, body.size(), stdout);
        fflush(stdout);
    }

    void SendClientResponse(int64_t req_seq, const string &cmd, bool success,
                            const Json *body = nullptr, const string &err_msg = {}) {
        auto r = MakeObj();
        SetField(r, "seq", MakeInt(client_seq++));
        SetField(r, "type", MakeStr("response"));
        SetField(r, "request_seq", MakeInt(req_seq));
        SetField(r, "success", MakeBool(success));
        SetField(r, "command", MakeStr(cmd));
        if (!err_msg.empty()) SetField(r, "message", MakeStr(err_msg));
        if (body) SetField(r, "body", *body);
        SendToClient(r);
    }

    void SendClientEvent(const string &event, Json body) {
        auto e = MakeObj();
        SetField(e, "seq", MakeInt(client_seq++));
        SetField(e, "type", MakeStr("event"));
        SetField(e, "event", MakeStr(event));
        SetField(e, "body", std::move(body));
        SendToClient(e);
    }

    void SendOutput(const string &category, const string &text) {
        auto b = MakeObj();
        SetField(b, "category", MakeStr(category));
        SetField(b, "output", MakeStr(text));
        SendClientEvent("output", std::move(b));
    }

    bool BackendRequest(const string &cmd, const Json *args, Json &resp_out) {
        if (!backend_started) return false;
        auto seq = backend_seq++;
        auto p = make_shared<Pending>();
        {
            lock_guard<mutex> lk(pend_mu);
            if (backend_eof) return false;
            pending[seq] = p;
        }
        auto req = MakeObj();
        SetField(req, "seq", MakeInt(seq));
        SetField(req, "type", MakeStr("request"));
        SetField(req, "command", MakeStr(cmd));
        if (args && args->kind != Json::NUL) SetField(req, "arguments", *args);
        auto body = SerializeJson(req);
        auto wire = cat("Content-Length: ", body.size(), "\r\n\r\n", body);
        if (!backend.WriteAll(wire.data(), wire.size())) {
            lock_guard<mutex> lk(pend_mu);
            pending.erase(seq);
            return false;
        }
        unique_lock<mutex> lk(pend_mu);
        pend_cv.wait(lk, [&] { return p->done || backend_eof; });
        pending.erase(seq);
        if (!p->done) return false;
        resp_out = std::move(p->resp);
        return true;
    }

    // --- Memory reading & decoding ------------------------------------------

    bool ReadMemExact(uint64_t addr, size_t count, vector<uint8_t> &out) {
        if (!addr || !count) { out.clear(); return count == 0; }
        auto args = MakeObj();
        SetField(args, "memoryReference", MakeStr(HexAddr(addr)));
        SetField(args, "count", MakeInt((int64_t)count));
        Json resp;
        if (!BackendRequest("readMemory", &args, resp) || !JsonBool(resp.Get("success")))
            return false;
        auto b = resp.Get("body");
        if (!b) return false;
        auto data = b->Str("data");
        if (!DecodeBase64(data, out)) return false;
        return out.size() >= count;
    }

    bool ReadMem(uint64_t addr, size_t count, vector<uint8_t> &out) {
        out.clear();
        if (!count) return true;
        if (!addr || count > (1u << 20)) return false;
        out.reserve(count);
        constexpr uint64_t PAGE = 4096;
        uint64_t cur = addr;
        size_t rem = count;
        while (rem > 0) {
            uint64_t page = cur & ~(PAGE - 1);
            size_t off = (size_t)(cur - page);
            size_t take = min(rem, (size_t)(PAGE - off));
            auto it = mem_pages.find(page);
            if (it == mem_pages.end()) {
                vector<uint8_t> pbuf;
                if (ReadMemExact(page, PAGE, pbuf)) {
                    it = mem_pages.emplace(page, std::move(pbuf)).first;
                } else {
                    // Fallback to exact read (e.g., partial page near unmapped guard gap).
                    vector<uint8_t> exact;
                    if (!ReadMemExact(cur, take, exact)) return false;
                    out.insert(out.end(), exact.begin(), exact.begin() + (ptrdiff_t)take);
                    cur += take;
                    rem -= take;
                    continue;
                }
            }
            if (it->second.size() < off + take) return false;
            out.insert(out.end(), it->second.begin() + (ptrdiff_t)off,
                       it->second.begin() + (ptrdiff_t)(off + take));
            cur += take;
            rem -= take;
        }
        return true;
    }

    bool ReadUIntLE(uint64_t addr, int bytes, uint64_t &val) {
        vector<uint8_t> buf;
        if (bytes <= 0 || bytes > 8 || !ReadMem(addr, (size_t)bytes, buf)) return false;
        val = 0;
        for (int i = 0; i < bytes; ++i) val |= (uint64_t)buf[(size_t)i] << (i * 8);
        return true;
    }

    bool ReadPtr(uint64_t addr, uint64_t &val) {
        return ReadUIntLE(addr, dmap.pointer_bytes, val);
    }

    bool ReadUleb(uint64_t addr, uint64_t &val, int64_t &nbytes) {
        vector<uint8_t> buf;
        val = 0;
        nbytes = 0;
        for (int i = 0; i < 10; ++i) {
            if (!ReadMem(addr + (uint64_t)i, 1, buf)) return false;
            uint8_t b = buf[0];
            val |= (uint64_t)(b & 0x7F) << (i * 7);
            nbytes = i + 1;
            if ((b & 0x80) == 0) return true;
        }
        return false;
    }

    static int64_t SignExtend(uint64_t u, int bits) {
        if (bits >= 64) return (int64_t)u;
        uint64_t sign = 1ULL << (bits - 1);
        return (int64_t)((u ^ sign) - sign);
    }

    static bool LooksLikeUtf8String(const vector<uint8_t> &bytes, size_t n) {
        for (size_t i = 0; i < n;) {
            uint8_t c = bytes[i];
            if (c == 0) return false;
            if (c < 0x20 && c != '\n' && c != '\r' && c != '\t') return false;
            if (c == 0x7F) return false;
            if (c < 0x80) { i++; continue; }
            auto seq = Utf8CharAt((const char *)bytes.data() + i, (const char *)bytes.data() + n);
            if (seq.empty()) return false;
            i += seq.size();
        }
        return true;
    }

    static string FormatQuotedBytes(const vector<uint8_t> &bytes, size_t n, bool truncated) {
        string s = "\"";
        for (size_t i = 0; i < n; ++i) {
            uint8_t c = bytes[i];
            switch (c) {
                case '\n': s += "\\n"; break;
                case '\r': s += "\\r"; break;
                case '\t': s += "\\t"; break;
                case '\\': s += "\\\\"; break;
                case '"':  s += "\\\""; break;
                default:   s += (char)c; break;
            }
        }
        if (truncated) s += "...";
        s += '"';
        return s;
    }

    struct DecodedVal {
        string text;
        string type_name;
        int64_t child_ref = 0;
        int64_t named_vars = 0;
        int64_t indexed_vars = 0;
        int64_t bytes_consumed = 0;
    };

    uint64_t ResolveGlobalAddr(int64_t frame_id, const string &cname, const string &storage) {
        auto key = cat(storage, ":", cname);
        if (auto it = global_addr_cache.find(key); it != global_addr_cache.end()) return it->second;
        string expr = storage == "global_block" ? cat("&k_globals_main.", cname) : cat("&", cname);
        auto args = MakeObj();
        SetField(args, "frameId", MakeInt(frame_id));
        SetField(args, "expression", MakeStr(expr));
        SetField(args, "context", MakeStr("watch"));
        Json resp;
        uint64_t addr = 0;
        if (BackendRequest("evaluate", &args, resp) && JsonBool(resp.Get("success"))) {
            if (auto b = resp.Get("body")) {
                auto mr = b->Str("memoryReference");
                if (!ParseHexAddr(mr, addr)) ParseHexAddr(b->Str("result"), addr);
            }
        }
        global_addr_cache[key] = addr;
        return addr;
    }

    DecodedVal DecodeArrayView(int64_t frame_id, uint64_t data_addr, int64_t len,
                               const DapType &t, int depth, bool create_handle) {
        DecodedVal r;
        r.type_name = t.kname;
        if (len < 0) {
            r.text = "<invalid length>";
            return r;
        }
        if (len == 0) {
            r.text = t.is_u8 ? "\"\"" : "[]";
            return r;
        }
        if (!data_addr) {
            r.text = "<null data>";
            return r;
        }
        // Render u8 views as UTF-8 strings when printable.
        if (t.is_u8) {
            constexpr int64_t MAX_STR = 128;
            auto n = (size_t)min(len, MAX_STR);
            vector<uint8_t> buf;
            if (ReadMem(data_addr, n, buf) && LooksLikeUtf8String(buf, n)) {
                r.text = FormatQuotedBytes(buf, n, len > MAX_STR);
                return r;
            }
        }
        constexpr int64_t PREVIEW = 8;
        int64_t show = min(len, PREVIEW);
        vector<uint64_t> var_addrs;
        string s = "[";
        if (!t.elem_bytes && t.elem_size >= 0) {
            for (int64_t i = 0; i < show; ++i) {
                if (i) s += ", ";
                auto ev = DecodeValue(frame_id, data_addr + (uint64_t)(i * t.elem_size),
                                      t.elem, false, depth + 1, false);
                s += ev.text;
            }
        } else {
            uint64_t cur = data_addr;
            int64_t walk_limit = min(len, (int64_t)64);
            for (int64_t i = 0; i < walk_limit; ++i) {
                var_addrs.push_back(cur);
                auto ev = DecodeValue(frame_id, cur, t.elem, true, depth + 1, false);
                if (i < show) {
                    if (i) s += ", ";
                    s += ev.text;
                }
                if (ev.bytes_consumed <= 0) break;
                cur += (uint64_t)ev.bytes_consumed;
            }
        }
        if (len > show) Append(s, ", ... (len=", len, ")");
        s += "]";
        r.text = std::move(s);
        if (create_handle && len > 0) {
            VarHandle h;
            h.kind = VarHandle::Elements;
            h.frame_id = frame_id;
            h.data_addr = data_addr;
            h.count = t.elem_bytes ? (int64_t)var_addrs.size() : len;
            h.elem_size = t.elem_size;
            h.elem_type = t.elem;
            h.elem_bytes = t.elem_bytes;
            h.var_addrs = std::move(var_addrs);
            r.indexed_vars = h.count;
            r.child_ref = AllocHandle(std::move(h));
        }
        return r;
    }

    DecodedVal DecodeStructLike(int64_t frame_id, uint64_t addr, const string &sname,
                                const string &kname, const vector<DapField> &fields,
                                bool is_bytes, bool is_root, int depth, bool create_handle) {
        DecodedVal r;
        r.type_name = kname;
        string s = sname.empty() ? "{" : cat(sname, " {");
        vector<NamedChild> children;
        uint64_t cursor = addr;
        int64_t total_consumed = 0;
        constexpr size_t MAX_INLINE = 4;
        for (size_t i = 0; i < fields.size(); ++i) {
            auto &f = fields[i];
            uint64_t faddr = 0;
            bool finline = false;
            if (is_bytes) {
                cursor += (uint64_t)f.pad_before;
                total_consumed += f.pad_before;
                faddr = cursor;
                finline = true;
            } else {
                faddr = addr + (uint64_t)f.offset;
                finline = false;
            }
            DecodedVal fv;
            NamedChild nc;
            nc.name = f.name;
            nc.type_id = f.type;
            if (is_root && f.root_ref) {
                uint64_t ptr = 0;
                if (!ReadPtr(faddr, ptr) || !ptr) {
                    fv.text = "null";
                } else {
                    auto ft_it = dmap.types.find(f.type);
                    bool ft_bytes = ft_it != dmap.types.end() && ft_it->second.bytes;
                    fv = DecodeValue(frame_id, ptr, f.type, ft_bytes, depth + 1, false);
                    nc.addr = ptr;
                    nc.inline_bytes = ft_bytes;
                }
            } else {
                fv = DecodeValue(frame_id, faddr, f.type, finline, depth + 1, false);
                nc.addr = faddr;
                nc.inline_bytes = finline;
                if (is_bytes) {
                    cursor += (uint64_t)fv.bytes_consumed;
                    total_consumed += fv.bytes_consumed;
                }
            }
            if (i < MAX_INLINE) Append(s, i ? ", " : " ", f.name, ": ", fv.text);
            else if (i == MAX_INLINE) s += ", ...";
            if (create_handle && nc.addr) children.push_back(std::move(nc));
        }
        if (!fields.empty()) s += " ";
        s += "}";
        r.text = std::move(s);
        r.bytes_consumed = total_consumed;
        if (create_handle && !children.empty()) {
            VarHandle h;
            h.kind = VarHandle::Fields;
            h.frame_id = frame_id;
            h.fields = std::move(children);
            r.named_vars = (int64_t)h.fields.size();
            r.child_ref = AllocHandle(std::move(h));
        }
        return r;
    }

    DecodedVal DecodeValue(int64_t frame_id, uint64_t addr, const string &type_id,
                           bool inline_bytes, int depth, bool create_handle) {
        DecodedVal r;
        auto it = dmap.types.find(type_id);
        if (it == dmap.types.end()) {
            r.text = "<unknown>";
            return r;
        }
        const auto &t = it->second;
        r.type_name = t.kname;
        if (depth > 6) {
            r.text = "...";
            if (t.size > 0) r.bytes_consumed = t.size;
            return r;
        }
        if (!addr) {
            r.text = "<unavailable>";
            return r;
        }

        // Bytes-class value held in a C variable/param is a `uint8_t *` pointer.
        if (t.bytes && !inline_bytes) {
            uint64_t ptr = 0;
            if (!ReadPtr(addr, ptr)) { r.text = "<unreadable>"; return r; }
            if (!ptr) { r.text = "null"; return r; }
            return DecodeValue(frame_id, ptr, type_id, true, depth, create_handle);
        }

        if (t.kind == "int") {
            uint64_t u = 0;
            int nbytes = t.bits / 8;
            if (!ReadUIntLE(addr, nbytes, u)) { r.text = "<unreadable>"; return r; }
            r.bytes_consumed = nbytes;
            if (t.is_signed) r.text = to_string(SignExtend(u, t.bits));
            else r.text = to_string(u);
            return r;
        }
        if (t.kind == "varint") {
            uint64_t u = 0;
            int64_t nb = 0;
            if (!ReadUleb(addr, u, nb)) { r.text = "<unreadable>"; return r; }
            r.bytes_consumed = nb;
            r.text = to_string(u);
            return r;
        }
        if (t.kind == "float") {
            vector<uint8_t> buf;
            if (t.bits == 32) {
                if (!ReadMem(addr, 4, buf)) { r.text = "<unreadable>"; return r; }
                float fv = 0;
                memcpy(&fv, buf.data(), 4);
                char tmp[64];
                snprintf(tmp, sizeof tmp, "%.7g", (double)fv);
                r.text = tmp;
                r.bytes_consumed = 4;
            } else {
                if (!ReadMem(addr, 8, buf)) { r.text = "<unreadable>"; return r; }
                double dv = 0;
                memcpy(&dv, buf.data(), 8);
                char tmp[64];
                snprintf(tmp, sizeof tmp, "%.15g", dv);
                r.text = tmp;
                r.bytes_consumed = 8;
            }
            return r;
        }
        if (t.kind == "bool") {
            uint64_t u = 0;
            if (!ReadUIntLE(addr, 1, u)) { r.text = "<unreadable>"; return r; }
            r.text = u ? "true" : "false";
            r.bytes_consumed = 1;
            return r;
        }
        if (t.kind == "callable") {
            r.text = cat("<fn ", t.kname, ">");
            r.bytes_consumed = max<int64_t>(t.size, 0);
            return r;
        }
        if (t.kind == "slice") {
            uint64_t data = 0, len_u = 0;
            if (!ReadPtr(addr, data) || !ReadUIntLE(addr + (uint64_t)dmap.pointer_bytes, 8, len_u)) {
                r.text = "<unreadable>";
                return r;
            }
            r = DecodeArrayView(frame_id, data, (int64_t)len_u, t, depth, create_handle);
            r.bytes_consumed = dmap.pointer_bytes + 8;
            return r;
        }
        if (t.kind == "array") {
            if (t.akind == "fixed") {
                r = DecodeArrayView(frame_id, addr, t.count, t, depth, create_handle);
                r.bytes_consumed = max<int64_t>(t.size, 0);
                return r;
            }
            if (t.akind == "limited") {
                if (!t.bytes) {
                    uint64_t len_u = 0;
                    if (!ReadUIntLE(addr, t.len_bits / 8, len_u)) {
                        r.text = "<unreadable>";
                        return r;
                    }
                    r = DecodeArrayView(frame_id, addr + (uint64_t)t.data_offset, (int64_t)len_u,
                                        t, depth, create_handle);
                    r.bytes_consumed = max<int64_t>(t.size, 0);
                    return r;
                }
                uint64_t cap_u = 0, len_u = 0;
                if (!ReadUIntLE(addr, 4, cap_u) || !ReadUIntLE(addr + 4, 4, len_u)) {
                    r.text = "<unreadable>";
                    return r;
                }
                r = DecodeArrayView(frame_id, addr + 8, (int64_t)len_u, t, depth, create_handle);
                r.bytes_consumed = 8 + (int64_t)cap_u * max<int64_t>(t.elem_size, 0);
                return r;
            }
            if (t.akind == "resizable") {
                uint64_t base = 0, len_u = 0;
                if (!ReadPtr(addr, base) || !ReadUIntLE(addr + (uint64_t)dmap.pointer_bytes, 8, len_u)) {
                    r.text = "<unreadable>";
                    return r;
                }
                r = DecodeArrayView(frame_id, base, (int64_t)len_u, t, depth, create_handle);
                r.bytes_consumed = dmap.pointer_bytes + 8;
                return r;
            }
            if (t.akind == "var") {
                uint64_t len_u = 0;
                int64_t pref = 0;
                if (t.len_varint) {
                    if (!ReadUleb(addr, len_u, pref)) { r.text = "<unreadable>"; return r; }
                } else {
                    pref = t.len_bits / 8;
                    if (!ReadUIntLE(addr, (int)pref, len_u)) { r.text = "<unreadable>"; return r; }
                }
                r = DecodeArrayView(frame_id, addr + (uint64_t)pref, (int64_t)len_u,
                                    t, depth, create_handle);
                if (!t.elem_bytes && t.elem_size >= 0) {
                    r.bytes_consumed = pref + (int64_t)len_u * t.elem_size;
                } else {
                    uint64_t cur = addr + (uint64_t)pref;
                    for (uint64_t i = 0; i < len_u && i < 256; ++i) {
                        auto ev = DecodeValue(frame_id, cur, t.elem, true, depth + 1, false);
                        if (ev.bytes_consumed <= 0) break;
                        cur += (uint64_t)ev.bytes_consumed;
                    }
                    r.bytes_consumed = (int64_t)(cur - addr);
                }
                return r;
            }
        }
        if (t.kind == "struct") {
            r = DecodeStructLike(frame_id, addr, t.sname, t.kname, t.fields,
                                 t.bytes, t.root, depth, create_handle);
            if (!t.bytes && t.size > 0) r.bytes_consumed = t.size;
            return r;
        }
        if (t.kind == "enum") {
            uint64_t tag = 0;
            if (!ReadUIntLE(addr, (int)t.tag_size, tag)) { r.text = "<unreadable>"; return r; }
            const DapVariant *matched = nullptr;
            for (auto &v : t.variants) if ((uint64_t)v.tag == tag) { matched = &v; break; }
            if (!matched) {
                r.text = cat("<invalid tag ", tag, ">");
                if (!t.bytes && t.size > 0) r.bytes_consumed = t.size;
                return r;
            }
            auto vname = t.ename.empty() ? matched->name : cat(t.ename, ".", matched->name);
            if (matched->fields.empty()) {
                r.text = vname;
                r.bytes_consumed = t.bytes ? t.tag_size : max<int64_t>(t.size, t.tag_size);
                return r;
            }
            r = DecodeStructLike(frame_id, addr + (uint64_t)t.tag_size, vname, t.kname,
                                 matched->fields, t.bytes, false, depth, create_handle);
            r.bytes_consumed = t.bytes ? (t.tag_size + r.bytes_consumed) : max<int64_t>(t.size, t.tag_size);
            return r;
        }
        if (t.kind == "ref") {
            uint64_t target_addr = 0;
            int64_t consumed = max<int64_t>(t.size, 0);
            if (t.rel_bits > 0) {
                uint64_t raw = 0;
                int nbytes = t.rel_bits / 8;
                if (!ReadUIntLE(addr, nbytes, raw)) { r.text = "<unreadable>"; return r; }
                consumed = nbytes;
                if (raw == 0 && t.optional) {
                    r.text = "null";
                    r.bytes_consumed = consumed;
                    return r;
                }
                if (!t.pool.empty()) {
                    auto paddr = ResolveGlobalAddr(frame_id, t.pool, t.pool_storage);
                    uint64_t pbase = 0;
                    if (!paddr || !ReadPtr(paddr, pbase) || !pbase) {
                        r.text = "<unreadable pool ref>";
                        r.bytes_consumed = consumed;
                        return r;
                    }
                    target_addr = pbase - 1 + raw;
                } else {
                    target_addr = (uint64_t)((int64_t)addr + SignExtend(raw, t.rel_bits));
                }
            } else if (t.rel_varint) {
                uint64_t raw = 0;
                int64_t nb = 0;
                if (!ReadUleb(addr, raw, nb)) { r.text = "<unreadable>"; return r; }
                consumed = nb;
                if (raw == 0 && t.optional) {
                    r.text = "null";
                    r.bytes_consumed = consumed;
                    return r;
                }
                if (!t.pool.empty()) {
                    auto paddr = ResolveGlobalAddr(frame_id, t.pool, t.pool_storage);
                    uint64_t pbase = 0;
                    if (!paddr || !ReadPtr(paddr, pbase) || !pbase) {
                        r.text = "<unreadable pool ref>";
                        r.bytes_consumed = consumed;
                        return r;
                    }
                    target_addr = pbase - 1 + raw;
                } else {
                    int64_t zig = (int64_t)((raw >> 1) ^ (0ULL - (raw & 1ULL)));
                    target_addr = (uint64_t)((int64_t)addr + zig);
                }
            } else {
                // Plain pointer or fat k_rref/k_pref (hdr pointer is always first field).
                if (!ReadPtr(addr, target_addr)) { r.text = "<unreadable>"; return r; }
                if (!target_addr) {
                    r.text = "null";
                    r.bytes_consumed = consumed;
                    return r;
                }
            }
            auto inner = DecodeValue(frame_id, target_addr, t.target, t.target_bytes, depth + 1, create_handle);
            r.text = t.optional ? inner.text : cat("&", inner.text);
            r.type_name = t.kname;
            r.child_ref = inner.child_ref;
            r.named_vars = inner.named_vars;
            r.indexed_vars = inner.indexed_vars;
            r.bytes_consumed = consumed;
            return r;
        }
        r.text = cat("<", t.kname, ">");
        r.bytes_consumed = max<int64_t>(t.size, 0);
        return r;
    }

    // --- LLDB frame local query ---------------------------------------------

    const unordered_map<string, LldbVar> &GetLldbFrameVars(int64_t frame_id) {
        if (auto it = frame_lldb_vars.find(frame_id); it != frame_lldb_vars.end()) return it->second;
        auto &map = frame_lldb_vars[frame_id];
        auto sc_args = MakeObj();
        SetField(sc_args, "frameId", MakeInt(frame_id));
        Json sc_resp;
        if (!BackendRequest("scopes", &sc_args, sc_resp) || !JsonBool(sc_resp.Get("success")))
            return map;
        auto sc_body = sc_resp.Get("body");
        if (!sc_body) return map;
        for (auto &sc : sc_body->Arr("scopes")) {
            auto hint = sc.Str("presentationHint");
            auto sname = sc.Str("name");
            if (hint != "locals" && sname != "Locals") continue;
            auto vref = JsonInt(sc.Get("variablesReference"));
            if (vref <= 0) continue;
            auto v_args = MakeObj();
            SetField(v_args, "variablesReference", MakeInt(vref));
            Json v_resp;
            if (!BackendRequest("variables", &v_args, v_resp) || !JsonBool(v_resp.Get("success")))
                continue;
            if (auto vb = v_resp.Get("body")) {
                for (auto &v : vb->Arr("variables")) {
                    LldbVar lv;
                    lv.name = v.Str("name");
                    lv.value = v.Str("value");
                    lv.type = v.Str("type");
                    lv.mem_ref = v.Str("memoryReference");
                    lv.var_ref = JsonInt(v.Get("variablesReference"));
                    map[lv.name] = std::move(lv);
                }
            }
            break;
        }
        return map;
    }

    // Resolves the target memory address of a K local in `frame_id`.
    bool ResolveLocalAddr(int64_t frame_id, const DapLocal &loc, uint64_t &addr_out) {
        addr_out = 0;
        if (!loc.alias_global.empty()) {
            addr_out = ResolveGlobalAddr(frame_id, loc.alias_global, loc.alias_global_storage);
            return addr_out != 0;
        }
        auto &lvars = GetLldbFrameVars(frame_id);
        uint64_t base_addr = 0;
        if (auto it = lvars.find(loc.cname); it != lvars.end()) {
            ParseHexAddr(it->second.mem_ref, base_addr);
        }
        if (!base_addr) {
            auto args = MakeObj();
            SetField(args, "frameId", MakeInt(frame_id));
            SetField(args, "expression", MakeStr(cat("&", loc.cname)));
            SetField(args, "context", MakeStr("watch"));
            Json resp;
            if (BackendRequest("evaluate", &args, resp) && JsonBool(resp.Get("success"))) {
                if (auto b = resp.Get("body")) {
                    if (!ParseHexAddr(b->Str("memoryReference"), base_addr))
                        ParseHexAddr(b->Str("result"), base_addr);
                }
            }
        }
        if (!base_addr) return false;
        if (loc.indirect) return ReadPtr(base_addr, addr_out) && addr_out != 0;
        addr_out = base_addr;
        return true;
    }

    vector<const DapLocal *> ActiveLocalsForFrame(const FrameInfo &fi) const {
        vector<const DapLocal *> active;
        if (!fi.fn) return active;
        // Pick the innermost declaration for each K name (shadowing).
        unordered_map<string, size_t> by_name;
        for (auto &loc : fi.fn->locals) {
            bool visible = loc.param || loc.captured;
            if (!visible) {
                bool after_decl = loc.for_binder ? (loc.decl_line <= fi.line) : (loc.decl_line < fi.line);
                bool before_end = loc.end_line <= 0 || fi.line <= loc.end_line;
                visible = after_decl && before_end;
            }
            if (!visible) continue;
            auto it = by_name.find(loc.kname);
            if (it == by_name.end()) {
                by_name[loc.kname] = active.size();
                active.push_back(&loc);
            } else {
                active[it->second] = &loc;
            }
        }
        return active;
    }

    DecodedVal DecodeLocal(int64_t frame_id, const DapLocal &loc, bool create_handle) {
        uint64_t addr = 0;
        if (!ResolveLocalAddr(frame_id, loc, addr)) {
            DecodedVal r;
            r.text = "<unavailable>";
            if (auto it = dmap.types.find(loc.type); it != dmap.types.end())
                r.type_name = it->second.kname;
            return r;
        }
        if (loc.direct_pointee) {
            auto tit = dmap.types.find(loc.type);
            if (tit != dmap.types.end() && tit->second.kind == "ref") {
                auto dv = DecodeValue(frame_id, addr, tit->second.target, false, 0, create_handle);
                dv.text = tit->second.optional ? dv.text : cat("&", dv.text);
                dv.type_name = tit->second.kname;
                return dv;
            }
        }
        return DecodeValue(frame_id, addr, loc.type, false, 0, create_handle);
    }

    static Json MakeVariableJson(const string &name, const DecodedVal &dv) {
        auto v = MakeObj();
        SetField(v, "name", MakeStr(name));
        SetField(v, "value", MakeStr(dv.text));
        if (!dv.type_name.empty()) SetField(v, "type", MakeStr(dv.type_name));
        SetField(v, "variablesReference", MakeInt(dv.child_ref));
        if (dv.named_vars > 0) SetField(v, "namedVariables", MakeInt(dv.named_vars));
        if (dv.indexed_vars > 0) SetField(v, "indexedVariables", MakeInt(dv.indexed_vars));
        return v;
    }

    // --- K watch & hover expression evaluator -------------------------------
    // Supports K paths (`x`, `ns::g`, `p.x`, `nums.len`, `nums[i]`, `nums[nums.len - 1]`,
    // `sh.r`, `*ref_p`), literals (dec/hex/bin ints, floats, strings, chars, bools, null,
    // `.Variant` / `Enum.Variant`), casts (`as T`), unary (`-`, `+`, `!`, `~`, `*`),
    // arithmetic/bitwise/shift/comparison/equality (including UTF-8 strings, optionals vs
    // `null`, and enum variants), short-circuiting `&&`/`||`, and parentheses.
    // Plain K paths return the rich expandable `DecodedVal` (with `variablesReference`).

    struct KExprVal {
        enum Kind { Invalid, RefPlace, Int, UInt, Float, Bool, Str, Null, EnumTag };
        Kind kind = Invalid;
        uint64_t addr = 0;
        string type_id;
        bool inline_bytes = false;
        bool direct_pointee = false;
        int64_t iv = 0;
        uint64_t uv = 0;
        double fv = 0.0;
        bool bv = false;
        string sv;
        string enum_name;
        string variant_name;
        string type_name;
    };

    bool ResolveRefPlace(int64_t frame_id, const KExprVal &p, uint64_t &target_addr,
                         bool &is_null, bool &target_bytes, string &target_type) {
        auto it = dmap.types.find(p.type_id);
        if (it == dmap.types.end() || it->second.kind != "ref") return false;
        const auto &t = it->second;
        target_type = t.target;
        if (p.direct_pointee) {
            target_addr = p.addr;
            is_null = false;
            target_bytes = false;
            return true;
        }
        target_bytes = t.target_bytes;
        if (t.rel_bits > 0) {
            uint64_t raw = 0;
            if (!ReadUIntLE(p.addr, t.rel_bits / 8, raw)) return false;
            if (raw == 0 && t.optional) {
                target_addr = 0;
                is_null = true;
                return true;
            }
            if (!t.pool.empty()) {
                auto paddr = ResolveGlobalAddr(frame_id, t.pool, t.pool_storage);
                uint64_t pbase = 0;
                if (!paddr || !ReadPtr(paddr, pbase) || !pbase) return false;
                target_addr = pbase - 1 + raw;
            } else {
                target_addr = (uint64_t)((int64_t)p.addr + SignExtend(raw, t.rel_bits));
            }
            is_null = false;
            return true;
        }
        if (t.rel_varint) {
            uint64_t raw = 0;
            int64_t nb = 0;
            if (!ReadUleb(p.addr, raw, nb)) return false;
            if (raw == 0 && t.optional) {
                target_addr = 0;
                is_null = true;
                return true;
            }
            if (!t.pool.empty()) {
                auto paddr = ResolveGlobalAddr(frame_id, t.pool, t.pool_storage);
                uint64_t pbase = 0;
                if (!paddr || !ReadPtr(paddr, pbase) || !pbase) return false;
                target_addr = pbase - 1 + raw;
            } else {
                int64_t zig = (int64_t)((raw >> 1) ^ (0ULL - (raw & 1ULL)));
                target_addr = (uint64_t)((int64_t)p.addr + zig);
            }
            is_null = false;
            return true;
        }
        if (!ReadPtr(p.addr, target_addr)) return false;
        is_null = (target_addr == 0);
        return true;
    }

    bool AutoDerefPlace(int64_t frame_id, KExprVal &p) {
        if (p.kind != KExprVal::RefPlace) return false;
        for (int hop = 0; hop < 4; ++hop) {
            auto it = dmap.types.find(p.type_id);
            if (it == dmap.types.end()) return false;
            if (it->second.kind != "ref") break;
            uint64_t next = 0;
            bool is_null = false;
            bool tbytes = false;
            string ttype;
            if (!ResolveRefPlace(frame_id, p, next, is_null, tbytes, ttype) || is_null) return false;
            p.addr = next;
            p.inline_bytes = tbytes;
            p.direct_pointee = false;
            p.type_id = std::move(ttype);
        }
        return true;
    }

    bool EnsureBytesPtrPlace(KExprVal &p) {
        if (p.kind != KExprVal::RefPlace) return false;
        auto it = dmap.types.find(p.type_id);
        if (it == dmap.types.end()) return false;
        if (it->second.bytes && !p.inline_bytes) {
            uint64_t ptr = 0;
            if (!ReadPtr(p.addr, ptr) || !ptr) return false;
            p.addr = ptr;
            p.inline_bytes = true;
        }
        return true;
    }

    bool ReadArrayMeta(const KExprVal &p, const DapType *&out_t, uint64_t &data, int64_t &len) {
        auto it = dmap.types.find(p.type_id);
        if (it == dmap.types.end()) return false;
        const auto &t = it->second;
        out_t = &t;
        if (t.kind == "slice" || (t.kind == "array" && t.akind == "resizable")) {
            uint64_t lu = 0;
            if (!ReadPtr(p.addr, data) || !ReadUIntLE(p.addr + (uint64_t)dmap.pointer_bytes, 8, lu))
                return false;
            len = (int64_t)lu;
            return true;
        }
        if (t.kind == "array" && t.akind == "fixed") {
            data = p.addr;
            len = t.count;
            return true;
        }
        if (t.kind == "array" && t.akind == "limited") {
            uint64_t lu = 0;
            if (!t.bytes) {
                if (!ReadUIntLE(p.addr, t.len_bits / 8, lu)) return false;
                data = p.addr + (uint64_t)t.data_offset;
            } else {
                if (!ReadUIntLE(p.addr + 4, 4, lu)) return false;
                data = p.addr + 8;
            }
            len = (int64_t)lu;
            return true;
        }
        if (t.kind == "array" && t.akind == "var") {
            uint64_t lu = 0;
            int64_t pref = 0;
            if (t.len_varint) {
                if (!ReadUleb(p.addr, lu, pref)) return false;
            } else {
                pref = t.len_bits / 8;
                if (!ReadUIntLE(p.addr, (int)pref, lu)) return false;
            }
            data = p.addr + (uint64_t)pref;
            len = (int64_t)lu;
            return true;
        }
        return false;
    }

    bool MaterializeExprVal(int64_t frame_id, const KExprVal &in, KExprVal &out) {
        if (in.kind != KExprVal::RefPlace) {
            out = in;
            return out.kind != KExprVal::Invalid;
        }
        KExprVal p = in;
        for (int hop = 0; hop < 4; ++hop) {
            auto it = dmap.types.find(p.type_id);
            if (it == dmap.types.end()) return false;
            if (it->second.kind != "ref") break;
            uint64_t next = 0;
            bool is_null = false;
            bool tbytes = false;
            string ttype;
            if (!ResolveRefPlace(frame_id, p, next, is_null, tbytes, ttype)) return false;
            if (is_null) {
                out = KExprVal {};
                out.kind = KExprVal::Null;
                out.type_name = "null";
                return true;
            }
            p.addr = next;
            p.inline_bytes = tbytes;
            p.direct_pointee = false;
            p.type_id = std::move(ttype);
        }
        if (!EnsureBytesPtrPlace(p)) return false;
        auto it = dmap.types.find(p.type_id);
        if (it == dmap.types.end()) return false;
        const auto &t = it->second;
        out = KExprVal {};
        if (t.kind == "int") {
            uint64_t u = 0;
            if (!ReadUIntLE(p.addr, t.bits / 8, u)) return false;
            out.type_name = t.kname;
            if (t.is_signed) {
                out.kind = KExprVal::Int;
                out.iv = SignExtend(u, t.bits);
            } else {
                out.kind = KExprVal::UInt;
                out.uv = u;
            }
            return true;
        }
        if (t.kind == "varint") {
            uint64_t u = 0;
            int64_t nb = 0;
            if (!ReadUleb(p.addr, u, nb)) return false;
            out.kind = KExprVal::UInt;
            out.uv = u;
            out.type_name = t.kname;
            return true;
        }
        if (t.kind == "float") {
            vector<uint8_t> buf;
            out.kind = KExprVal::Float;
            out.type_name = t.kname;
            if (t.bits == 32) {
                if (!ReadMem(p.addr, 4, buf)) return false;
                float fv = 0;
                memcpy(&fv, buf.data(), 4);
                out.fv = (double)fv;
            } else {
                if (!ReadMem(p.addr, 8, buf)) return false;
                double dv = 0;
                memcpy(&dv, buf.data(), 8);
                out.fv = dv;
            }
            return true;
        }
        if (t.kind == "bool") {
            uint64_t u = 0;
            if (!ReadUIntLE(p.addr, 1, u)) return false;
            out.kind = KExprVal::Bool;
            out.bv = u != 0;
            out.type_name = "bool";
            return true;
        }
        if ((t.kind == "slice" || t.kind == "array") && t.is_u8) {
            const DapType *at = nullptr;
            uint64_t data = 0;
            int64_t len = -1;
            if (!ReadArrayMeta(p, at, data, len) || len < 0 || len > 65536) return false;
            out.kind = KExprVal::Str;
            out.type_name = t.kname;
            if (len > 0) {
                if (!data) return false;
                vector<uint8_t> buf;
                if (!ReadMem(data, (size_t)len, buf)) return false;
                out.sv.assign((const char *)buf.data(), buf.size());
            }
            return true;
        }
        return false;
    }

    bool CheckEnumTagEq(int64_t frame_id, const KExprVal &place_in, const KExprVal &tag, bool &eq) {
        if (place_in.kind != KExprVal::RefPlace || tag.kind != KExprVal::EnumTag) return false;
        KExprVal p = place_in;
        if (!AutoDerefPlace(frame_id, p) || !EnsureBytesPtrPlace(p)) return false;
        auto it = dmap.types.find(p.type_id);
        if (it == dmap.types.end() || it->second.kind != "enum") return false;
        const auto &t = it->second;
        if (!tag.enum_name.empty()) {
            bool name_ok = (tag.enum_name == t.ename || tag.enum_name == t.kname);
            if (!name_ok) {
                auto pos = t.kname.rfind("::");
                if (pos != string::npos && t.kname.substr(pos + 2) == tag.enum_name) name_ok = true;
            }
            if (!name_ok) return false;
        }
        bool known_variant = false;
        for (auto &v : t.variants) if (v.name == tag.variant_name) { known_variant = true; break; }
        if (!known_variant) return false;
        uint64_t raw_tag = 0;
        if (!ReadUIntLE(p.addr, (int)t.tag_size, raw_tag)) return false;
        for (auto &v : t.variants) {
            if ((uint64_t)v.tag == raw_tag) {
                eq = (v.name == tag.variant_name);
                return true;
            }
        }
        return false;
    }

    static bool IsNumKind(KExprVal::Kind k) {
        return k == KExprVal::Int || k == KExprVal::UInt || k == KExprVal::Float;
    }

    static bool IsIntKind(KExprVal::Kind k) {
        return k == KExprVal::Int || k == KExprVal::UInt;
    }

    static double ValAsDouble(const KExprVal &v) {
        if (v.kind == KExprVal::Float) return v.fv;
        if (v.kind == KExprVal::UInt) return (double)v.uv;
        return (double)v.iv;
    }

    static bool CompareInt(const KExprVal &a, const KExprVal &b, int &cmp) {
        if (a.kind == KExprVal::Int && b.kind == KExprVal::Int) {
            cmp = (a.iv < b.iv) ? -1 : (a.iv > b.iv ? 1 : 0);
            return true;
        }
        if (a.kind == KExprVal::UInt && b.kind == KExprVal::UInt) {
            cmp = (a.uv < b.uv) ? -1 : (a.uv > b.uv ? 1 : 0);
            return true;
        }
        if (a.kind == KExprVal::Int && b.kind == KExprVal::UInt) {
            if (a.iv < 0) { cmp = -1; return true; }
            uint64_t au = (uint64_t)a.iv;
            cmp = (au < b.uv) ? -1 : (au > b.uv ? 1 : 0);
            return true;
        }
        if (a.kind == KExprVal::UInt && b.kind == KExprVal::Int) {
            if (b.iv < 0) { cmp = 1; return true; }
            uint64_t bu = (uint64_t)b.iv;
            cmp = (a.uv < bu) ? -1 : (a.uv > bu ? 1 : 0);
            return true;
        }
        return false;
    }

    struct KWatchParser {
        DapSession &self;
        int64_t frame_id;
        string_view s;
        size_t pos = 0;
        int depth = 0;

        static bool IsId0(char c) { return isalpha((unsigned char)c) || c == '_'; }
        static bool IsId(char c) { return isalnum((unsigned char)c) || c == '_'; }

        void SkipWs() {
            while (pos < s.size() && isspace((unsigned char)s[pos])) pos++;
        }

        bool MatchOp(string_view op) {
            SkipWs();
            if (pos + op.size() > s.size() || s.substr(pos, op.size()) != op) return false;
            pos += op.size();
            return true;
        }

        bool MatchKw(string_view kw) {
            SkipWs();
            if (pos + kw.size() > s.size() || s.substr(pos, kw.size()) != kw) return false;
            if (pos + kw.size() < s.size() && IsId(s[pos + kw.size()])) return false;
            pos += kw.size();
            return true;
        }

        bool ParseExpr(bool eval, KExprVal &out) {
            if (++depth > 64) return false;
            bool ok = ParseOr(eval, out);
            depth--;
            return ok;
        }

        bool ParseOr(bool eval, KExprVal &out) {
            if (!ParseAnd(eval, out)) return false;
            while (MatchOp("||")) {
                bool lhs_b = false;
                bool eval_rhs = eval;
                if (eval) {
                    KExprVal lm;
                    if (!self.MaterializeExprVal(frame_id, out, lm) || lm.kind != KExprVal::Bool) return false;
                    lhs_b = lm.bv;
                    if (lhs_b) eval_rhs = false;
                }
                KExprVal rhs;
                if (!ParseAnd(eval_rhs, rhs)) return false;
                if (eval) {
                    bool res = lhs_b;
                    if (!lhs_b) {
                        KExprVal rm;
                        if (!self.MaterializeExprVal(frame_id, rhs, rm) || rm.kind != KExprVal::Bool) return false;
                        res = rm.bv;
                    }
                    out = KExprVal {};
                    out.kind = KExprVal::Bool;
                    out.bv = res;
                    out.type_name = "bool";
                }
            }
            return true;
        }

        bool ParseAnd(bool eval, KExprVal &out) {
            if (!ParseBitOr(eval, out)) return false;
            while (MatchOp("&&")) {
                bool lhs_b = false;
                bool eval_rhs = eval;
                if (eval) {
                    KExprVal lm;
                    if (!self.MaterializeExprVal(frame_id, out, lm) || lm.kind != KExprVal::Bool) return false;
                    lhs_b = lm.bv;
                    if (!lhs_b) eval_rhs = false;
                }
                KExprVal rhs;
                if (!ParseBitOr(eval_rhs, rhs)) return false;
                if (eval) {
                    bool res = false;
                    if (lhs_b) {
                        KExprVal rm;
                        if (!self.MaterializeExprVal(frame_id, rhs, rm) || rm.kind != KExprVal::Bool) return false;
                        res = rm.bv;
                    }
                    out = KExprVal {};
                    out.kind = KExprVal::Bool;
                    out.bv = res;
                    out.type_name = "bool";
                }
            }
            return true;
        }

        bool ParseBitOr(bool eval, KExprVal &out) {
            if (!ParseBitXor(eval, out)) return false;
            for (;;) {
                SkipWs();
                if (pos >= s.size() || s[pos] != '|' || (pos + 1 < s.size() && s[pos + 1] == '|')) break;
                pos++;
                KExprVal rhs;
                if (!ParseBitXor(eval, rhs)) return false;
                if (eval && !ApplyIntBinOp('|', out, rhs, out)) return false;
            }
            return true;
        }

        bool ParseBitXor(bool eval, KExprVal &out) {
            if (!ParseBitAnd(eval, out)) return false;
            while (MatchOp("^")) {
                KExprVal rhs;
                if (!ParseBitAnd(eval, rhs)) return false;
                if (eval && !ApplyIntBinOp('^', out, rhs, out)) return false;
            }
            return true;
        }

        bool ParseBitAnd(bool eval, KExprVal &out) {
            if (!ParseEq(eval, out)) return false;
            for (;;) {
                SkipWs();
                if (pos >= s.size() || s[pos] != '&' || (pos + 1 < s.size() && s[pos + 1] == '&')) break;
                pos++;
                KExprVal rhs;
                if (!ParseEq(eval, rhs)) return false;
                if (eval && !ApplyIntBinOp('&', out, rhs, out)) return false;
            }
            return true;
        }

        bool EvalEquality(const KExprVal &lhs, const KExprVal &rhs, bool &eq) {
            // Optional / reference vs null (do not auto-deref non-null struct refs).
            auto check_null = [&](const KExprVal &place, bool &is_null) -> bool {
                if (place.kind == KExprVal::Null) { is_null = true; return true; }
                if (place.kind != KExprVal::RefPlace) return false;
                uint64_t taddr = 0;
                bool tbytes = false;
                string ttype;
                return self.ResolveRefPlace(frame_id, place, taddr, is_null, tbytes, ttype);
            };
            if (lhs.kind == KExprVal::Null || rhs.kind == KExprVal::Null) {
                bool is_null = false;
                if (lhs.kind == KExprVal::Null && rhs.kind == KExprVal::Null) { eq = true; return true; }
                if (lhs.kind == KExprVal::Null && check_null(rhs, is_null)) { eq = is_null; return true; }
                if (rhs.kind == KExprVal::Null && check_null(lhs, is_null)) { eq = is_null; return true; }
                return false;
            }
            // Enum variant tag comparisons (`sh1 == .Unit`, `sh2 == Shape.Circle`).
            if (lhs.kind == KExprVal::EnumTag && rhs.kind == KExprVal::RefPlace)
                return self.CheckEnumTagEq(frame_id, rhs, lhs, eq);
            if (rhs.kind == KExprVal::EnumTag && lhs.kind == KExprVal::RefPlace)
                return self.CheckEnumTagEq(frame_id, lhs, rhs, eq);

            // Reference identity equality when both sides are ref places pointing to non-primitive targets.
            if (lhs.kind == KExprVal::RefPlace && rhs.kind == KExprVal::RefPlace) {
                uint64_t la = 0, ra = 0;
                bool ln = false, rn = false, lb = false, rb = false;
                string lt, rt;
                if (self.ResolveRefPlace(frame_id, lhs, la, ln, lb, lt) &&
                    self.ResolveRefPlace(frame_id, rhs, ra, rn, rb, rt)) {
                    auto itl = self.dmap.types.find(lt);
                    bool prim = itl != self.dmap.types.end() &&
                                (itl->second.kind == "int" || itl->second.kind == "varint" ||
                                 itl->second.kind == "float" || itl->second.kind == "bool");
                    if (!prim) {
                        eq = (ln && rn) || (!ln && !rn && la == ra);
                        return true;
                    }
                }
            }

            KExprVal lm, rm;
            if (!self.MaterializeExprVal(frame_id, lhs, lm) || !self.MaterializeExprVal(frame_id, rhs, rm))
                return false;
            if (lm.kind == KExprVal::Null && rm.kind == KExprVal::Null) { eq = true; return true; }
            if (lm.kind == KExprVal::Null || rm.kind == KExprVal::Null) { eq = false; return true; }
            if (lm.kind == KExprVal::Bool && rm.kind == KExprVal::Bool) { eq = (lm.bv == rm.bv); return true; }
            if (lm.kind == KExprVal::Str && rm.kind == KExprVal::Str) { eq = (lm.sv == rm.sv); return true; }
            if (IsNumKind(lm.kind) && IsNumKind(rm.kind)) {
                if (lm.kind == KExprVal::Float || rm.kind == KExprVal::Float) {
                    eq = (ValAsDouble(lm) == ValAsDouble(rm));
                    return true;
                }
                int cmp = 0;
                if (!CompareInt(lm, rm, cmp)) return false;
                eq = (cmp == 0);
                return true;
            }
            return false;
        }

        bool ParseEq(bool eval, KExprVal &out) {
            if (!ParseRel(eval, out)) return false;
            for (;;) {
                bool is_eq = false;
                if (MatchOp("==")) is_eq = true;
                else if (MatchOp("!=")) is_eq = false;
                else break;
                KExprVal rhs;
                if (!ParseRel(eval, rhs)) return false;
                if (eval) {
                    bool eq = false;
                    if (!EvalEquality(out, rhs, eq)) return false;
                    out = KExprVal {};
                    out.kind = KExprVal::Bool;
                    out.bv = is_eq ? eq : !eq;
                    out.type_name = "bool";
                }
            }
            return true;
        }

        bool ParseRel(bool eval, KExprVal &out) {
            if (!ParseShift(eval, out)) return false;
            for (;;) {
                int op = 0;  // 1:<, 2:<=, 3:>, 4:>=
                if (MatchOp("<=")) op = 2;
                else if (MatchOp(">=")) op = 4;
                else {
                    SkipWs();
                    if (pos < s.size() && s[pos] == '<' && (pos + 1 >= s.size() || s[pos + 1] != '<')) { pos++; op = 1; }
                    else if (pos < s.size() && s[pos] == '>' && (pos + 1 >= s.size() || s[pos + 1] != '>')) { pos++; op = 3; }
                    else break;
                }
                KExprVal rhs;
                if (!ParseShift(eval, rhs)) return false;
                if (eval) {
                    KExprVal lm, rm;
                    if (!self.MaterializeExprVal(frame_id, out, lm) || !self.MaterializeExprVal(frame_id, rhs, rm))
                        return false;
                    bool res = false;
                    if (lm.kind == KExprVal::Str && rm.kind == KExprVal::Str) {
                        int c = lm.sv.compare(rm.sv);
                        res = (op == 1) ? (c < 0) : (op == 2) ? (c <= 0) : (op == 3) ? (c > 0) : (c >= 0);
                    } else if (IsNumKind(lm.kind) && IsNumKind(rm.kind)) {
                        if (lm.kind == KExprVal::Float || rm.kind == KExprVal::Float) {
                            double da = ValAsDouble(lm), db = ValAsDouble(rm);
                            res = (op == 1) ? (da < db) : (op == 2) ? (da <= db) : (op == 3) ? (da > db) : (da >= db);
                        } else {
                            int c = 0;
                            if (!CompareInt(lm, rm, c)) return false;
                            res = (op == 1) ? (c < 0) : (op == 2) ? (c <= 0) : (op == 3) ? (c > 0) : (c >= 0);
                        }
                    } else {
                        return false;
                    }
                    out = KExprVal {};
                    out.kind = KExprVal::Bool;
                    out.bv = res;
                    out.type_name = "bool";
                }
            }
            return true;
        }

        bool ApplyIntBinOp(char op, const KExprVal &lhs, const KExprVal &rhs, KExprVal &out) {
            KExprVal lm, rm;
            if (!self.MaterializeExprVal(frame_id, lhs, lm) || !self.MaterializeExprVal(frame_id, rhs, rm))
                return false;
            if (!IsIntKind(lm.kind) || !IsIntKind(rm.kind)) return false;
            bool use_u = (lm.kind == KExprVal::UInt && rm.kind == KExprVal::UInt) ||
                         (lm.kind == KExprVal::UInt && lm.uv > (uint64_t)INT64_MAX && rm.iv >= 0) ||
                         (rm.kind == KExprVal::UInt && rm.uv > (uint64_t)INT64_MAX && lm.iv >= 0);
            if (op == '<' || op == '>') {
                int64_t sh = (rm.kind == KExprVal::UInt)
                    ? (rm.uv <= 63 ? (int64_t)rm.uv : -1)
                    : rm.iv;
                if (sh < 0 || sh >= 64) return false;
                out = KExprVal {};
                if (lm.kind == KExprVal::UInt) {
                    out.kind = KExprVal::UInt;
                    out.uv = (op == '<') ? (lm.uv << (unsigned)sh) : (lm.uv >> (unsigned)sh);
                    out.type_name = "u64";
                } else {
                    out.kind = KExprVal::Int;
                    out.iv = (op == '<') ? (int64_t)((uint64_t)lm.iv << (unsigned)sh) : (lm.iv >> (unsigned)sh);
                    out.type_name = "i64";
                }
                return true;
            }
            out = KExprVal {};
            if (use_u) {
                uint64_t a = (lm.kind == KExprVal::UInt) ? lm.uv : (uint64_t)lm.iv;
                uint64_t b = (rm.kind == KExprVal::UInt) ? rm.uv : (uint64_t)rm.iv;
                out.kind = KExprVal::UInt;
                out.type_name = "u64";
                switch (op) {
                    case '&': out.uv = a & b; break;
                    case '|': out.uv = a | b; break;
                    case '^': out.uv = a ^ b; break;
                    case '+': out.uv = a + b; break;
                    case '-': out.uv = a - b; break;
                    case '*': out.uv = a * b; break;
                    case '/': if (b == 0) return false; out.uv = a / b; break;
                    case '%': if (b == 0) return false; out.uv = a % b; break;
                    default: return false;
                }
            } else {
                int64_t a = (lm.kind == KExprVal::Int) ? lm.iv : (int64_t)lm.uv;
                int64_t b = (rm.kind == KExprVal::Int) ? rm.iv : (int64_t)rm.uv;
                out.kind = KExprVal::Int;
                out.type_name = "i64";
                switch (op) {
                    case '&': out.iv = a & b; break;
                    case '|': out.iv = a | b; break;
                    case '^': out.iv = a ^ b; break;
                    case '+': out.iv = (int64_t)((uint64_t)a + (uint64_t)b); break;
                    case '-': out.iv = (int64_t)((uint64_t)a - (uint64_t)b); break;
                    case '*': out.iv = (int64_t)((uint64_t)a * (uint64_t)b); break;
                    case '/':
                        if (b == 0 || (a == INT64_MIN && b == -1)) return false;
                        out.iv = a / b;
                        break;
                    case '%':
                        if (b == 0 || (a == INT64_MIN && b == -1)) return false;
                        out.iv = a % b;
                        break;
                    default: return false;
                }
            }
            return true;
        }

        bool ApplyArithOp(char op, const KExprVal &lhs, const KExprVal &rhs, KExprVal &out) {
            KExprVal lm, rm;
            if (!self.MaterializeExprVal(frame_id, lhs, lm) || !self.MaterializeExprVal(frame_id, rhs, rm))
                return false;
            if (lm.kind == KExprVal::Float || rm.kind == KExprVal::Float) {
                if (!IsNumKind(lm.kind) || !IsNumKind(rm.kind) || op == '%') return false;
                double a = ValAsDouble(lm), b = ValAsDouble(rm);
                out = KExprVal {};
                out.kind = KExprVal::Float;
                out.type_name = "f64";
                if (op == '+') out.fv = a + b;
                else if (op == '-') out.fv = a - b;
                else if (op == '*') out.fv = a * b;
                else if (op == '/') out.fv = a / b;
                else return false;
                return true;
            }
            return ApplyIntBinOp(op, lm, rm, out);
        }

        bool ParseShift(bool eval, KExprVal &out) {
            if (!ParseAdd(eval, out)) return false;
            for (;;) {
                char op = 0;
                if (MatchOp("<<")) op = '<';
                else if (MatchOp(">>")) op = '>';
                else break;
                KExprVal rhs;
                if (!ParseAdd(eval, rhs)) return false;
                if (eval && !ApplyIntBinOp(op, out, rhs, out)) return false;
            }
            return true;
        }

        bool ParseAdd(bool eval, KExprVal &out) {
            if (!ParseMul(eval, out)) return false;
            for (;;) {
                char op = 0;
                if (MatchOp("+")) op = '+';
                else if (MatchOp("-")) op = '-';
                else break;
                KExprVal rhs;
                if (!ParseMul(eval, rhs)) return false;
                if (eval && !ApplyArithOp(op, out, rhs, out)) return false;
            }
            return true;
        }

        bool ParseMul(bool eval, KExprVal &out) {
            if (!ParseCast(eval, out)) return false;
            for (;;) {
                char op = 0;
                if (MatchOp("*")) op = '*';
                else if (MatchOp("/")) op = '/';
                else if (MatchOp("%")) op = '%';
                else break;
                KExprVal rhs;
                if (!ParseCast(eval, rhs)) return false;
                if (eval && !ApplyArithOp(op, out, rhs, out)) return false;
            }
            return true;
        }

        bool ParseCast(bool eval, KExprVal &out) {
            if (!ParseUnary(eval, out)) return false;
            while (MatchKw("as")) {
                SkipWs();
                size_t b = pos;
                while (pos < s.size() && IsId(s[pos])) pos++;
                if (pos == b) return false;
                string_view tn = s.substr(b, pos - b);
                bool known = (tn == "i8" || tn == "i16" || tn == "i32" || tn == "i64" ||
                              tn == "u8" || tn == "u16" || tn == "u32" || tn == "u64" ||
                              tn == "f32" || tn == "f64" || tn == "bool");
                if (!known) return false;
                if (eval) {
                    KExprVal m;
                    if (!self.MaterializeExprVal(frame_id, out, m)) return false;
                    if (!IsNumKind(m.kind) && m.kind != KExprVal::Bool) return false;
                    double dv = (m.kind == KExprVal::Bool) ? (m.bv ? 1.0 : 0.0) : ValAsDouble(m);
                    int64_t iv = (m.kind == KExprVal::Float) ? (int64_t)m.fv
                               : (m.kind == KExprVal::UInt) ? (int64_t)m.uv
                               : (m.kind == KExprVal::Bool) ? (m.bv ? 1 : 0) : m.iv;
                    uint64_t uv = (m.kind == KExprVal::Float) ? (uint64_t)m.fv
                                : (m.kind == KExprVal::Int) ? (uint64_t)m.iv
                                : (m.kind == KExprVal::Bool) ? (m.bv ? 1ULL : 0ULL) : m.uv;
                    out = KExprVal {};
                    out.type_name = string(tn);
                    if (tn == "i8")       { out.kind = KExprVal::Int;   out.iv = (int8_t)iv; }
                    else if (tn == "i16") { out.kind = KExprVal::Int;   out.iv = (int16_t)iv; }
                    else if (tn == "i32") { out.kind = KExprVal::Int;   out.iv = (int32_t)iv; }
                    else if (tn == "i64") { out.kind = KExprVal::Int;   out.iv = iv; }
                    else if (tn == "u8")  { out.kind = KExprVal::UInt;  out.uv = (uint8_t)uv; }
                    else if (tn == "u16") { out.kind = KExprVal::UInt;  out.uv = (uint16_t)uv; }
                    else if (tn == "u32") { out.kind = KExprVal::UInt;  out.uv = (uint32_t)uv; }
                    else if (tn == "u64") { out.kind = KExprVal::UInt;  out.uv = uv; }
                    else if (tn == "f32") { out.kind = KExprVal::Float; out.fv = (double)(float)dv; }
                    else if (tn == "f64") { out.kind = KExprVal::Float; out.fv = dv; }
                    else if (tn == "bool") {
                        out.kind = KExprVal::Bool;
                        out.bv = (m.kind == KExprVal::Float) ? (m.fv != 0.0) : (uv != 0);
                    }
                }
            }
            return true;
        }

        bool ParseUnary(bool eval, KExprVal &out) {
            SkipWs();
            if (pos >= s.size()) return false;
            char c = s[pos];
            if (c == '-' || c == '+' || c == '!' || c == '~' || c == '*') {
                pos++;
                KExprVal sub;
                if (!ParseUnary(eval, sub)) return false;
                if (!eval) return true;
                if (c == '*') {
                    if (sub.kind != KExprVal::RefPlace) return false;
                    uint64_t taddr = 0;
                    bool is_null = false, tbytes = false;
                    string ttype;
                    if (!self.ResolveRefPlace(frame_id, sub, taddr, is_null, tbytes, ttype) || is_null)
                        return false;
                    out = KExprVal {};
                    out.kind = KExprVal::RefPlace;
                    out.addr = taddr;
                    out.type_id = std::move(ttype);
                    out.inline_bytes = tbytes;
                    out.direct_pointee = false;
                    return true;
                }
                KExprVal m;
                if (!self.MaterializeExprVal(frame_id, sub, m)) return false;
                out = KExprVal {};
                if (c == '!') {
                    if (m.kind != KExprVal::Bool) return false;
                    out.kind = KExprVal::Bool;
                    out.bv = !m.bv;
                    out.type_name = "bool";
                    return true;
                }
                if (c == '~') {
                    if (m.kind == KExprVal::Int) { out.kind = KExprVal::Int; out.iv = ~m.iv; out.type_name = "i64"; return true; }
                    if (m.kind == KExprVal::UInt) { out.kind = KExprVal::UInt; out.uv = ~m.uv; out.type_name = "u64"; return true; }
                    return false;
                }
                if (c == '+') {
                    if (!IsNumKind(m.kind)) return false;
                    out = std::move(m);
                    return true;
                }
                // Unary '-'
                if (m.kind == KExprVal::Float) { out.kind = KExprVal::Float; out.fv = -m.fv; out.type_name = "f64"; return true; }
                if (m.kind == KExprVal::Int) {
                    out.kind = KExprVal::Int;
                    out.iv = (int64_t)(0ULL - (uint64_t)m.iv);
                    out.type_name = "i64";
                    return true;
                }
                if (m.kind == KExprVal::UInt) {
                    out.kind = KExprVal::Int;
                    out.iv = (int64_t)(0ULL - m.uv);
                    out.type_name = "i64";
                    return true;
                }
                return false;
            }
            return ParsePostfix(eval, out);
        }

        bool ParsePostfix(bool eval, KExprVal &out) {
            if (!ParsePrimary(eval, out)) return false;
            for (;;) {
                SkipWs();
                if (pos >= s.size()) break;
                if (s[pos] == '.') {
                    pos++;
                    size_t b = pos;
                    while (pos < s.size() && IsId(s[pos])) pos++;
                    if (pos == b) return false;
                    string member(s.substr(b, pos - b));
                    if (!eval) continue;
                    if (out.kind != KExprVal::RefPlace) return false;
                    if (!self.AutoDerefPlace(frame_id, out) || !self.EnsureBytesPtrPlace(out)) return false;
                    auto it = self.dmap.types.find(out.type_id);
                    if (it == self.dmap.types.end()) return false;
                    const auto &t = it->second;
                    if (member == "len") {
                        const DapType *at = nullptr;
                        uint64_t data = 0;
                        int64_t len_val = -1;
                        if (!self.ReadArrayMeta(out, at, data, len_val) || len_val < 0) return false;
                        out = KExprVal {};
                        out.kind = KExprVal::Int;
                        out.iv = len_val;
                        out.type_name = "i64";
                        continue;
                    }
                    if (t.kind == "struct") {
                        bool hit = false;
                        uint64_t cur = out.addr;
                        for (auto &f : t.fields) {
                            if (t.bytes) cur += (uint64_t)f.pad_before;
                            uint64_t faddr = t.bytes ? cur : out.addr + (uint64_t)f.offset;
                            if (f.name == member) {
                                if (t.root && f.root_ref) {
                                    uint64_t ptr = 0;
                                    if (!self.ReadPtr(faddr, ptr) || !ptr) return false;
                                    out.addr = ptr;
                                    auto ft_it = self.dmap.types.find(f.type);
                                    out.inline_bytes = ft_it != self.dmap.types.end() && ft_it->second.bytes;
                                } else {
                                    out.addr = faddr;
                                    out.inline_bytes = t.bytes;
                                }
                                out.type_id = f.type;
                                out.direct_pointee = false;
                                hit = true;
                                break;
                            }
                            if (t.bytes) {
                                auto fv = self.DecodeValue(frame_id, cur, f.type, true, 1, false);
                                if (fv.bytes_consumed <= 0) return false;
                                cur += (uint64_t)fv.bytes_consumed;
                            }
                        }
                        if (!hit) return false;
                    } else if (t.kind == "enum") {
                        uint64_t tag = 0;
                        if (!self.ReadUIntLE(out.addr, (int)t.tag_size, tag)) return false;
                        const DapVariant *matched = nullptr;
                        for (auto &v : t.variants) if ((uint64_t)v.tag == tag) { matched = &v; break; }
                        if (!matched) return false;
                        bool hit = false;
                        uint64_t base = out.addr + (uint64_t)t.tag_size;
                        uint64_t cur = base;
                        for (auto &f : matched->fields) {
                            if (t.bytes) cur += (uint64_t)f.pad_before;
                            uint64_t faddr = t.bytes ? cur : base + (uint64_t)f.offset;
                            if (f.name == member) {
                                out.addr = faddr;
                                out.inline_bytes = t.bytes;
                                out.type_id = f.type;
                                out.direct_pointee = false;
                                hit = true;
                                break;
                            }
                            if (t.bytes) {
                                auto fv = self.DecodeValue(frame_id, cur, f.type, true, 1, false);
                                if (fv.bytes_consumed <= 0) return false;
                                cur += (uint64_t)fv.bytes_consumed;
                            }
                        }
                        if (!hit) return false;
                    } else {
                        return false;
                    }
                } else if (s[pos] == '[') {
                    pos++;
                    KExprVal idx_val;
                    if (!ParseExpr(eval, idx_val)) return false;
                    SkipWs();
                    if (pos >= s.size() || s[pos] != ']') return false;
                    pos++;
                    if (!eval) continue;
                    KExprVal im;
                    if (!self.MaterializeExprVal(frame_id, idx_val, im)) return false;
                    int64_t idx = -1;
                    if (im.kind == KExprVal::Int) idx = im.iv;
                    else if (im.kind == KExprVal::UInt && im.uv <= (uint64_t)INT64_MAX) idx = (int64_t)im.uv;
                    else return false;
                    if (out.kind != KExprVal::RefPlace) return false;
                    if (!self.AutoDerefPlace(frame_id, out) || !self.EnsureBytesPtrPlace(out)) return false;
                    const DapType *at = nullptr;
                    uint64_t data = 0;
                    int64_t len = -1;
                    if (!self.ReadArrayMeta(out, at, data, len)) return false;
                    if (idx < 0 || idx >= len || !data) return false;
                    if (!at->elem_bytes && at->elem_size >= 0) {
                        out.addr = data + (uint64_t)(idx * at->elem_size);
                        out.inline_bytes = false;
                    } else {
                        uint64_t cur = data;
                        for (int64_t i = 0; i < idx; ++i) {
                            auto ev = self.DecodeValue(frame_id, cur, at->elem, true, 1, false);
                            if (ev.bytes_consumed <= 0) return false;
                            cur += (uint64_t)ev.bytes_consumed;
                        }
                        out.addr = cur;
                        out.inline_bytes = true;
                    }
                    out.type_id = at->elem;
                    out.direct_pointee = false;
                } else {
                    break;
                }
            }
            return true;
        }

        bool ParseEscape(char &ch) {
            if (pos >= s.size()) return false;
            char e = s[pos++];
            switch (e) {
                case 'n':  ch = '\n'; return true;
                case 'r':  ch = '\r'; return true;
                case 't':  ch = '\t'; return true;
                case '0':  ch = '\0'; return true;
                case '\\': ch = '\\'; return true;
                case '"':  ch = '"';  return true;
                case '\'': ch = '\''; return true;
                case 'x': {
                    if (pos + 2 > s.size()) return false;
                    uint64_t v = 0;
                    for (int k = 0; k < 2; ++k) {
                        char hc = s[pos++];
                        uint64_t d = 0;
                        if (hc >= '0' && hc <= '9') d = (uint64_t)(hc - '0');
                        else if (hc >= 'a' && hc <= 'f') d = (uint64_t)(hc - 'a' + 10);
                        else if (hc >= 'A' && hc <= 'F') d = (uint64_t)(hc - 'A' + 10);
                        else return false;
                        v = (v << 4) | d;
                    }
                    ch = (char)(uint8_t)v;
                    return true;
                }
                default: return false;
            }
        }

        bool ParsePrimary(bool eval, KExprVal &out) {
            SkipWs();
            if (pos >= s.size()) return false;
            if (s[pos] == '(') {
                pos++;
                if (!ParseExpr(eval, out)) return false;
                SkipWs();
                if (pos >= s.size() || s[pos] != ')') return false;
                pos++;
                return true;
            }
            if (MatchKw("true")) {
                out = KExprVal {};
                out.kind = KExprVal::Bool;
                out.bv = true;
                out.type_name = "bool";
                return true;
            }
            if (MatchKw("false")) {
                out = KExprVal {};
                out.kind = KExprVal::Bool;
                out.bv = false;
                out.type_name = "bool";
                return true;
            }
            if (MatchKw("null")) {
                out = KExprVal {};
                out.kind = KExprVal::Null;
                out.type_name = "null";
                return true;
            }
            // Enum shorthand `.Variant`.
            if (s[pos] == '.' && pos + 1 < s.size() && IsId0(s[pos + 1])) {
                pos++;
                size_t b = pos;
                while (pos < s.size() && IsId(s[pos])) pos++;
                out = KExprVal {};
                out.kind = KExprVal::EnumTag;
                out.variant_name = string(s.substr(b, pos - b));
                return true;
            }
            // String literal `"..."`.
            if (s[pos] == '"') {
                pos++;
                string sv;
                while (pos < s.size() && s[pos] != '"') {
                    if (s[pos] == '\\') {
                        pos++;
                        char ch = 0;
                        if (!ParseEscape(ch)) return false;
                        sv.push_back(ch);
                    } else {
                        sv.push_back(s[pos++]);
                    }
                }
                if (pos >= s.size() || s[pos] != '"') return false;
                pos++;
                out = KExprVal {};
                out.kind = KExprVal::Str;
                out.sv = std::move(sv);
                out.type_name = "const u8[:]";
                return true;
            }
            // Char literal `'c'`.
            if (s[pos] == '\'') {
                pos++;
                if (pos >= s.size()) return false;
                char ch = 0;
                if (s[pos] == '\\') {
                    pos++;
                    if (!ParseEscape(ch)) return false;
                } else {
                    ch = s[pos++];
                }
                if (pos >= s.size() || s[pos] != '\'') return false;
                pos++;
                out = KExprVal {};
                out.kind = KExprVal::Int;
                out.iv = (int64_t)(uint8_t)ch;
                out.type_name = "u8";
                return true;
            }
            // Number literal (hex, bin, decimal int or float).
            if (isdigit((unsigned char)s[pos])) {
                size_t b = pos;
                if (s[pos] == '0' && pos + 1 < s.size() && (s[pos + 1] == 'x' || s[pos + 1] == 'X')) {
                    pos += 2;
                    uint64_t v = 0;
                    size_t digits = 0;
                    while (pos < s.size()) {
                        char c = s[pos];
                        if (c == '_') { pos++; continue; }
                        uint64_t d = 0;
                        if (c >= '0' && c <= '9') d = (uint64_t)(c - '0');
                        else if (c >= 'a' && c <= 'f') d = (uint64_t)(c - 'a' + 10);
                        else if (c >= 'A' && c <= 'F') d = (uint64_t)(c - 'A' + 10);
                        else break;
                        v = (v << 4) | d;
                        digits++;
                        pos++;
                    }
                    if (!digits) return false;
                    out = KExprVal {};
                    if (v <= (uint64_t)INT64_MAX) { out.kind = KExprVal::Int; out.iv = (int64_t)v; out.type_name = "i64"; }
                    else { out.kind = KExprVal::UInt; out.uv = v; out.type_name = "u64"; }
                    return true;
                }
                if (s[pos] == '0' && pos + 1 < s.size() && (s[pos + 1] == 'b' || s[pos + 1] == 'B')) {
                    pos += 2;
                    uint64_t v = 0;
                    size_t digits = 0;
                    while (pos < s.size()) {
                        char c = s[pos];
                        if (c == '_') { pos++; continue; }
                        if (c != '0' && c != '1') break;
                        v = (v << 1) | (uint64_t)(c - '0');
                        digits++;
                        pos++;
                    }
                    if (!digits) return false;
                    out = KExprVal {};
                    if (v <= (uint64_t)INT64_MAX) { out.kind = KExprVal::Int; out.iv = (int64_t)v; out.type_name = "i64"; }
                    else { out.kind = KExprVal::UInt; out.uv = v; out.type_name = "u64"; }
                    return true;
                }
                string clean;
                bool is_float = false;
                while (pos < s.size() && (isdigit((unsigned char)s[pos]) || s[pos] == '_')) {
                    if (s[pos] != '_') clean.push_back(s[pos]);
                    pos++;
                }
                if (pos + 1 < s.size() && s[pos] == '.' && isdigit((unsigned char)s[pos + 1])) {
                    is_float = true;
                    clean.push_back(s[pos++]);
                    while (pos < s.size() && (isdigit((unsigned char)s[pos]) || s[pos] == '_')) {
                        if (s[pos] != '_') clean.push_back(s[pos]);
                        pos++;
                    }
                }
                if (pos < s.size() && (s[pos] == 'e' || s[pos] == 'E')) {
                    is_float = true;
                    clean.push_back(s[pos++]);
                    if (pos < s.size() && (s[pos] == '+' || s[pos] == '-')) clean.push_back(s[pos++]);
                    size_t eb = clean.size();
                    while (pos < s.size() && (isdigit((unsigned char)s[pos]) || s[pos] == '_')) {
                        if (s[pos] != '_') clean.push_back(s[pos]);
                        pos++;
                    }
                    if (clean.size() == eb) return false;
                }
                if (clean.empty() || pos == b) return false;
                out = KExprVal {};
                if (is_float) {
                    char *ep = nullptr;
                    double dv = strtod(clean.c_str(), &ep);
                    if (!ep || *ep != '\0') return false;
                    out.kind = KExprVal::Float;
                    out.fv = dv;
                    out.type_name = "f64";
                } else {
                    char *ep = nullptr;
                    unsigned long long uv = strtoull(clean.c_str(), &ep, 10);
                    if (!ep || *ep != '\0') return false;
                    if (uv <= (unsigned long long)INT64_MAX) {
                        out.kind = KExprVal::Int;
                        out.iv = (int64_t)uv;
                        out.type_name = "i64";
                    } else {
                        out.kind = KExprVal::UInt;
                        out.uv = (uint64_t)uv;
                        out.type_name = "u64";
                    }
                }
                return true;
            }
            // Identifier (allowing `ns::name` for globals or qualified enum types).
            if (IsId0(s[pos])) {
                size_t b = pos;
                while (pos < s.size() && (IsId(s[pos]) || (s[pos] == ':' && pos + 1 < s.size() && s[pos + 1] == ':'))) {
                    pos += (s[pos] == ':') ? 2 : 1;
                }
                string root_name(s.substr(b, pos - b));
                if (!eval) {
                    out = KExprVal {};
                    return true;
                }
                uint64_t addr = 0;
                string type_id;
                bool direct_pointee = false;
                bool found = false;
                if (auto fit = self.frame_map.find(frame_id); fit != self.frame_map.end()) {
                    for (auto loc : self.ActiveLocalsForFrame(fit->second)) {
                        if (loc->kname == root_name) {
                            if (!self.ResolveLocalAddr(frame_id, *loc, addr)) return false;
                            type_id = loc->type;
                            direct_pointee = loc->direct_pointee;
                            found = true;
                            break;
                        }
                    }
                }
                if (!found) {
                    for (auto &g : self.dmap.globals) {
                        if (g.kname == root_name) {
                            addr = self.ResolveGlobalAddr(frame_id, g.cname, g.storage);
                            if (!addr) return false;
                            type_id = g.type;
                            found = true;
                            break;
                        }
                    }
                }
                if (found) {
                    out = KExprVal {};
                    out.kind = KExprVal::RefPlace;
                    out.addr = addr;
                    out.type_id = std::move(type_id);
                    out.inline_bytes = false;
                    out.direct_pointee = direct_pointee;
                    return true;
                }
                // Qualified enum tag `Enum.Variant` (not a local/global).
                SkipWs();
                if (pos < s.size() && s[pos] == '.' && pos + 1 < s.size() && IsId0(s[pos + 1])) {
                    pos++;
                    size_t vb = pos;
                    while (pos < s.size() && IsId(s[pos])) pos++;
                    out = KExprVal {};
                    out.kind = KExprVal::EnumTag;
                    out.enum_name = std::move(root_name);
                    out.variant_name = string(s.substr(vb, pos - vb));
                    return true;
                }
                return false;
            }
            return false;
        }
    };

    bool EvalKWatch(int64_t frame_id, string_view expr, DecodedVal &out) {
        auto trimmed = TrimSpace(expr);
        if (trimmed.empty()) return false;
        KWatchParser parser { *this, frame_id, trimmed, 0, 0 };
        KExprVal val;
        if (!parser.ParseExpr(true, val)) return false;
        parser.SkipWs();
        if (parser.pos != parser.s.size()) return false;

        out = DecodedVal {};
        switch (val.kind) {
            case KExprVal::RefPlace:
                if (val.direct_pointee) {
                    auto tit = dmap.types.find(val.type_id);
                    if (tit != dmap.types.end() && tit->second.kind == "ref") {
                        out = DecodeValue(frame_id, val.addr, tit->second.target, false, 0, true);
                        out.text = tit->second.optional ? out.text : cat("&", out.text);
                        out.type_name = tit->second.kname;
                        return true;
                    }
                }
                out = DecodeValue(frame_id, val.addr, val.type_id, val.inline_bytes, 0, true);
                return true;
            case KExprVal::Int:
                out.text = to_string(val.iv);
                out.type_name = val.type_name.empty() ? "i64" : val.type_name;
                return true;
            case KExprVal::UInt:
                out.text = to_string(val.uv);
                out.type_name = val.type_name.empty() ? "u64" : val.type_name;
                return true;
            case KExprVal::Float: {
                char tmp[64];
                snprintf(tmp, sizeof tmp, "%.15g", val.fv);
                out.text = tmp;
                out.type_name = val.type_name.empty() ? "f64" : val.type_name;
                return true;
            }
            case KExprVal::Bool:
                out.text = val.bv ? "true" : "false";
                out.type_name = "bool";
                return true;
            case KExprVal::Str: {
                vector<uint8_t> bytes(val.sv.begin(), val.sv.end());
                out.text = FormatQuotedBytes(bytes, bytes.size(), false);
                out.type_name = val.type_name.empty() ? "const u8[:]" : val.type_name;
                return true;
            }
            case KExprVal::Null:
                out.text = "null";
                out.type_name = "null";
                return true;
            default:
                return false;
        }
    }

    // --- Internal failure breakpoints & runtime error inspection ------------

    void InstallFailureBreakpoints() {
        auto args = MakeObj();
        auto bps = MakeArr();
        for (auto &ubp : user_fn_bps) bps.arr.push_back(ubp);
        for (auto fn : { "k_fail", "k_panic" }) {
            auto bp = MakeObj();
            SetField(bp, "name", MakeStr(fn));
            bps.arr.push_back(std::move(bp));
        }
        SetField(args, "breakpoints", std::move(bps));
        Json resp;
        BackendRequest("setFunctionBreakpoints", &args, resp);
        fail_bps_installed = true;
    }

    string ReadFailureMessage(int64_t frame_id, const string &fn_name,
                              string &file_out, int &line_out) {
        file_out.clear();
        line_out = 0;
        auto &lvars = GetLldbFrameVars(frame_id);
        auto read_cstr = [&](uint64_t ptr, size_t max_len) -> string {
            if (!ptr) return {};
            vector<uint8_t> buf;
            size_t cap = min<size_t>(max_len, 512);
            string s;
            for (size_t i = 0; i < cap; ++i) {
                if (!ReadMem(ptr + i, 1, buf)) break;
                if (buf[0] == 0) break;
                s += (char)buf[0];
            }
            return s;
        };
        if (fn_name == "k_fail") {
            if (auto it = lvars.find("file"); it != lvars.end()) {
                uint64_t fp = 0;
                if (ParseHexAddr(it->second.value, fp) && fp) file_out = read_cstr(fp, 512);
            }
            if (auto it = lvars.find("line"); it != lvars.end()) {
                try { line_out = stoi(it->second.value); } catch (...) {}
            }
        }
        uint64_t msg_ptr = 0;
        if (auto it = lvars.find("msg"); it != lvars.end()) {
            ParseHexAddr(it->second.value, msg_ptr);
        }
        if (fn_name == "k_fail" && msg_ptr) {
            int64_t len = 0;
            if (auto it = lvars.find("len"); it != lvars.end()) {
                try { len = stoll(it->second.value); } catch (...) {}
            }
            if (len > 0 && len <= 512) {
                vector<uint8_t> buf;
                if (ReadMem(msg_ptr, (size_t)len, buf))
                    return string((const char *)buf.data(), buf.size());
            }
        }
        if (msg_ptr) {
            auto s = read_cstr(msg_ptr, 256);
            if (!s.empty()) return s;
        }
        return "K runtime check failed";
    }

    // --- Backend event handler ----------------------------------------------

    void HandleBackendEvent(Json ev) {
        auto event = ev.Str("event");
        if (event == "stopped") {
            ClearStopCaches();
            auto body = GetMut(ev, "body");
            if (body && dmap.loaded) {
                auto tid = JsonInt(body->Get("threadId"));
                auto reason = body->Str("reason");
                auto st_args = MakeObj();
                SetField(st_args, "threadId", MakeInt(tid));
                SetField(st_args, "startFrame", MakeInt(0));
                SetField(st_args, "levels", MakeInt(32));
                Json st_resp;
                if (BackendRequest("stackTrace", &st_args, st_resp) &&
                    JsonBool(st_resp.Get("success"))) {
                    if (auto sb = st_resp.Get("body")) {
                        const auto &frames = sb->Arr("stackFrames");
                        if (!frames.empty()) {
                            auto &top = frames[0];
                            auto top_name = top.Str("name");
                            auto top_id = JsonInt(top.Get("id"));
                            string top_src;
                            if (auto src = top.Get("source")) top_src = src->Str("name");

                            // Runtime check failure stop (k_fail / k_panic).
                            if (top_name == "k_fail" || top_name == "k_panic") {
                                auto_step_depth = 0;
                                string ffile;
                                int fline = 0;
                                auto msg = ReadFailureMessage(top_id, top_name, ffile, fline);
                                last_exception.active = true;
                                last_exception.id = "klang_runtime_error";
                                last_exception.description = msg;
                                last_exception.file = std::move(ffile);
                                last_exception.line = fline;
                                SetField(*body, "reason", MakeStr("exception"));
                                SetField(*body, "text", MakeStr(msg));
                                SetField(*body, "description", MakeStr("Paused on K runtime check failure"));
                                SetField(ev, "seq", MakeInt(client_seq++));
                                SendToClient(ev);
                                return;
                            }

                            // Stepping past `<k-generated>` / runtime glue.
                            if (reason == "step" && !dmap.fns.count(top_name)) {
                                bool has_k_below = false;
                                for (size_t i = 1; i < frames.size(); ++i) {
                                    if (dmap.fns.count(frames[i].Str("name"))) {
                                        has_k_below = true;
                                        break;
                                    }
                                }
                                if (has_k_below && auto_step_depth < 6) {
                                    auto_step_depth++;
                                    auto so = MakeObj();
                                    SetField(so, "threadId", MakeInt(tid));
                                    Json so_resp;
                                    BackendRequest("stepOut", &so, so_resp);
                                    return;
                                }
                                if (!has_k_below && top_src == "<k-generated>" && auto_step_depth < 2) {
                                    auto_step_depth++;
                                    auto cont = MakeObj();
                                    SetField(cont, "threadId", MakeInt(tid));
                                    Json cont_resp;
                                    BackendRequest("continue", &cont, cont_resp);
                                    return;
                                }
                            }
                            auto_step_depth = 0;
                        }
                    }
                }
            }
        } else if (event == "continued" || event == "terminated" || event == "exited") {
            ClearStopCaches();
        }
        SetField(ev, "seq", MakeInt(client_seq++));
        SendToClient(ev);
    }

    // --- Client request handlers --------------------------------------------

    bool EnsureBackendStarted(string &err) {
        if (backend_started) return true;
        lldb_dap_path = FindLldbDap(opts.lldb_dap_override);
        if (lldb_dap_path.empty()) {
            err = "cannot find lldb-dap on PATH (install LLVM/LLDB or Xcode Command Line Tools, "
                  "or set K_LLDB_DAP / --lldb-dap)";
            return false;
        }
        if (!backend.Start({ lldb_dap_path }, "", err)) return false;
        backend_started = true;
        return true;
    }

    bool HandleClientRequest(Json req, thread &backend_reader) {
        auto req_seq = JsonInt(req.Get("seq"));
        auto cmd = req.Str("command");
        const Json *args = req.Get("arguments");

        if (cmd == "initialize") {
            string err;
            if (!EnsureBackendStarted(err)) {
                SendClientResponse(req_seq, cmd, false, nullptr, err);
                return false;
            }
            if (!backend_reader.joinable()) {
                backend_reader = thread([this] { ReadBackendLoop(); });
            }
            Json fwd = args ? *args : MakeObj();
            SetField(fwd, "supportsMemoryReferences", MakeBool(true));
            if (!fwd.Get("linesStartAt1")) SetField(fwd, "linesStartAt1", MakeBool(true));
            if (!fwd.Get("columnsStartAt1")) SetField(fwd, "columnsStartAt1", MakeBool(true));
            if (!fwd.Get("pathFormat")) SetField(fwd, "pathFormat", MakeStr("path"));
            Json resp;
            if (!BackendRequest("initialize", &fwd, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr,
                                   cat("lldb-dap exited during initialize: ", backend.StderrText()));
                return false;
            }
            auto body = resp.Get("body") ? *resp.Get("body") : MakeObj();
            SetField(body, "supportsConfigurationDoneRequest", MakeBool(true));
            SetField(body, "supportsEvaluateForHovers", MakeBool(true));
            SetField(body, "supportsFunctionBreakpoints", MakeBool(true));
            SetField(body, "supportsExceptionInfoRequest", MakeBool(true));
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success"), true), &body,
                               resp.Str("message"));
            return true;
        }

        if (cmd == "launch") {
            Json fwd = args ? *args : MakeObj();
            auto prog = fwd.Str("program");
            if (prog.empty()) {
                SendClientResponse(req_seq, cmd, false, nullptr, "launch requires a 'program' path");
                return true;
            }
            bool is_k = prog.size() >= 2 &&
                        (prog.compare(prog.size() - 2, 2, ".k") == 0 ||
                         prog.compare(prog.size() - 2, 2, ".K") == 0);
            if (is_k) {
                auto abs_prog = AbsolutePath(prog);
                auto tmp_dir = (filesystem::temp_directory_path() / "klang-dap").string();
                std::error_code ec;
                filesystem::create_directories(filesystem::path(tmp_dir), ec);
                auto stem = PathStem(abs_prog);
                auto exe_path = cat(tmp_dir, "/", stem, "-", Hex8(abs_prog));
                #ifdef _WIN32
                    exe_path += ".exe";
                #endif
                vector<string> build_argv = { opts.self_exe, "build", "--debug", "-o", exe_path };
                if (!opts.stdlib_dir.empty()) {
                    build_argv.push_back("--stdlib");
                    build_argv.push_back(opts.stdlib_dir);
                }
                if (!opts.cc_request.empty()) {
                    build_argv.push_back("--cc");
                    build_argv.push_back(opts.cc_request);
                }
                for (auto &ba : fwd.Arr("buildArgs")) {
                    if (ba.kind == Json::STRING) build_argv.push_back(ba.str);
                }
                build_argv.push_back(abs_prog);
                SendOutput("console", cat("Building ", abs_prog, " (--debug)...\n"));
                auto br = RunProcess(build_argv);
                if (!br.started || br.code != 0) {
                    if (!br.output.empty()) SendOutput("stderr", br.output);
                    SendClientResponse(req_seq, cmd, false, nullptr,
                                       cat("K build failed (exit ", br.code, ")"));
                    return true;
                }
                dmap.LoadFile(cat(exe_path, ".debug.json"));
                SetField(fwd, "program", MakeStr(exe_path));
                if (fwd.Str("cwd").empty()) {
                    auto dir = DirOf(abs_prog);
                    while (dir.size() > 1 && (dir.back() == '/' || dir.back() == '\\')) dir.pop_back();
                    if (!dir.empty()) SetField(fwd, "cwd", MakeStr(dir));
                }
            } else {
                auto explicit_map = fwd.Str("debugMap");
                if (!explicit_map.empty()) dmap.LoadFile(explicit_map);
                else dmap.LoadFile(cat(prog, ".debug.json"));
            }
            Json resp;
            if (!BackendRequest("launch", &fwd, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr, "lldb-dap failed during launch");
                return true;
            }
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                               resp.Get("body"), resp.Str("message"));
            return true;
        }

        if (cmd == "setBreakpoints") {
            Json fwd = args ? *args : MakeObj();
            if (auto src = GetMut(fwd, "source")) {
                auto p = src->Str("path");
                if (!p.empty() && PathExists(p)) {
                    SetField(*src, "path", MakeStr(ForwardSlashes(AbsolutePath(p))));
                }
            }
            Json resp;
            if (!BackendRequest(cmd, &fwd, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                return true;
            }
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                               resp.Get("body"), resp.Str("message"));
            return true;
        }

        if (cmd == "setFunctionBreakpoints") {
            user_fn_bps.clear();
            if (args) {
                for (auto &bp : args->Arr("breakpoints")) user_fn_bps.push_back(bp);
            }
            auto fwd = MakeObj();
            auto bps = MakeArr();
            for (auto &ubp : user_fn_bps) bps.arr.push_back(ubp);
            for (auto fn : { "k_fail", "k_panic" }) {
                auto bp = MakeObj();
                SetField(bp, "name", MakeStr(fn));
                bps.arr.push_back(std::move(bp));
            }
            SetField(fwd, "breakpoints", std::move(bps));
            Json resp;
            if (!BackendRequest(cmd, &fwd, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                return true;
            }
            fail_bps_installed = true;
            auto body = MakeObj();
            auto out_bps = MakeArr();
            if (auto rb = resp.Get("body")) {
                const auto &arr = rb->Arr("breakpoints");
                for (size_t i = 0; i < user_fn_bps.size() && i < arr.size(); ++i)
                    out_bps.arr.push_back(arr[i]);
            }
            SetField(body, "breakpoints", std::move(out_bps));
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")), &body, resp.Str("message"));
            return true;
        }

        if (cmd == "configurationDone") {
            if (!fail_bps_installed && dmap.loaded) InstallFailureBreakpoints();
            Json resp;
            if (!BackendRequest(cmd, args, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                return true;
            }
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                               resp.Get("body"), resp.Str("message"));
            return true;
        }

        if (cmd == "stackTrace") {
            auto fwd = args ? *args : MakeObj();
            auto req_start = JsonInt(fwd.Get("startFrame"), 0);
            auto req_levels = JsonInt(fwd.Get("levels"), 0);
            // Request enough raw frames from lldb-dap so filtering runtime/glue frames works cleanly.
            SetField(fwd, "startFrame", MakeInt(0));
            SetField(fwd, "levels", MakeInt(max<int64_t>(req_start + req_levels + 32, 64)));
            Json resp;
            if (!BackendRequest(cmd, &fwd, resp) || !JsonBool(resp.Get("success"))) {
                SendClientResponse(req_seq, cmd, false, resp.Get("body"), resp.Str("message"));
                return true;
            }
            if (!dmap.loaded) {
                SendClientResponse(req_seq, cmd, true, resp.Get("body"));
                return true;
            }
            auto rb = resp.Get("body");
            const auto &raw_frames = rb ? rb->Arr("stackFrames") : vector<Json> {};
            vector<Json> k_frames;
            for (auto f : raw_frames) {
                auto cname = f.Str("name");
                auto it = dmap.fns.find(cname);
                if (it == dmap.fns.end()) continue;
                const auto &fn = it->second;
                auto fid = JsonInt(f.Get("id"));
                auto line = (int)JsonInt(f.Get("line"), fn.line);
                SetField(f, "name", MakeStr(fn.kname));
                auto src = f.Get("source");
                bool synthetic_src = !src || src->Str("name") == "<k-generated>" ||
                                     src->Str("path").empty() || JsonInt(src->Get("sourceReference")) > 0;
                if (synthetic_src) {
                    auto ns = MakeObj();
                    auto slash = fn.file.find_last_of('/');
                    SetField(ns, "name", MakeStr(slash == string::npos ? fn.file : fn.file.substr(slash + 1)));
                    SetField(ns, "path", MakeStr(fn.file));
                    SetField(f, "source", std::move(ns));
                }
                if (k_frames.empty() && last_exception.active && last_exception.line > 0) {
                    line = last_exception.line;
                    SetField(f, "line", MakeInt(line));
                } else if (synthetic_src && (line < fn.line || (fn.end > 0 && line > fn.end))) {
                    line = fn.line;
                    SetField(f, "line", MakeInt(line));
                }
                frame_map[fid] = FrameInfo { fid, cname, line, &fn };
                k_frames.push_back(std::move(f));
            }
            // Never return an empty stack when paused inside external C code.
            const auto &chosen = k_frames.empty() ? raw_frames : k_frames;
            auto out_frames = MakeArr();
            size_t start = (size_t)max<int64_t>(0, req_start);
            size_t end = req_levels > 0 ? min(chosen.size(), start + (size_t)req_levels) : chosen.size();
            for (size_t i = start; i < end; ++i) out_frames.arr.push_back(chosen[i]);
            auto body = MakeObj();
            SetField(body, "stackFrames", std::move(out_frames));
            SetField(body, "totalFrames", MakeInt((int64_t)chosen.size()));
            SendClientResponse(req_seq, cmd, true, &body);
            return true;
        }

        if (cmd == "scopes") {
            auto fid = args ? JsonInt(args->Get("frameId")) : 0;
            auto fit = frame_map.find(fid);
            if (!dmap.loaded || fit == frame_map.end()) {
                Json resp;
                if (!BackendRequest(cmd, args, resp)) {
                    SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                    return true;
                }
                SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                                   resp.Get("body"), resp.Str("message"));
                return true;
            }
            auto scopes = MakeArr();
            {
                VarHandle lh;
                lh.kind = VarHandle::FrameLocals;
                lh.frame_id = fid;
                auto s = MakeObj();
                SetField(s, "name", MakeStr("Locals"));
                SetField(s, "presentationHint", MakeStr("locals"));
                SetField(s, "variablesReference", MakeInt(AllocHandle(std::move(lh))));
                SetField(s, "expensive", MakeBool(false));
                scopes.arr.push_back(std::move(s));
            }
            if (!dmap.globals.empty()) {
                VarHandle gh;
                gh.kind = VarHandle::Globals;
                gh.frame_id = fid;
                auto s = MakeObj();
                SetField(s, "name", MakeStr("Globals"));
                SetField(s, "presentationHint", MakeStr("globals"));
                SetField(s, "variablesReference", MakeInt(AllocHandle(std::move(gh))));
                SetField(s, "expensive", MakeBool(false));
                scopes.arr.push_back(std::move(s));
            }
            auto body = MakeObj();
            SetField(body, "scopes", std::move(scopes));
            SendClientResponse(req_seq, cmd, true, &body);
            return true;
        }

        if (cmd == "variables") {
            auto vref = args ? JsonInt(args->Get("variablesReference")) : 0;
            if (vref < HANDLE_BASE || (size_t)(vref - HANDLE_BASE) >= handles.size()) {
                Json resp;
                if (!BackendRequest(cmd, args, resp)) {
                    SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                    return true;
                }
                SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                                   resp.Get("body"), resp.Str("message"));
                return true;
            }
            // Copy handle by value because decoding may append new child handles to `handles`.
            VarHandle h = handles[(size_t)(vref - HANDLE_BASE)];
            auto vars = MakeArr();
            if (h.kind == VarHandle::FrameLocals) {
                auto fit = frame_map.find(h.frame_id);
                if (fit != frame_map.end()) {
                    for (auto loc : ActiveLocalsForFrame(fit->second)) {
                        auto dv = DecodeLocal(h.frame_id, *loc, true);
                        vars.arr.push_back(MakeVariableJson(loc->kname, dv));
                    }
                }
            } else if (h.kind == VarHandle::Globals) {
                for (auto &g : dmap.globals) {
                    auto addr = ResolveGlobalAddr(h.frame_id, g.cname, g.storage);
                    DecodedVal dv;
                    if (addr) dv = DecodeValue(h.frame_id, addr, g.type, false, 0, true);
                    else {
                        dv.text = "<unavailable>";
                        if (auto tit = dmap.types.find(g.type); tit != dmap.types.end())
                            dv.type_name = tit->second.kname;
                    }
                    vars.arr.push_back(MakeVariableJson(g.kname, dv));
                }
            } else if (h.kind == VarHandle::Fields) {
                for (auto &f : h.fields) {
                    auto dv = DecodeValue(h.frame_id, f.addr, f.type_id, f.inline_bytes, 0, true);
                    vars.arr.push_back(MakeVariableJson(f.name, dv));
                }
            } else if (h.kind == VarHandle::Elements) {
                auto start = args ? max<int64_t>(0, JsonInt(args->Get("start"), 0)) : 0;
                auto req_count = args ? JsonInt(args->Get("count"), 0) : 0;
                int64_t end = req_count > 0 ? min(h.count, start + req_count) : min(h.count, start + 64);
                for (int64_t i = start; i < end; ++i) {
                    uint64_t eaddr = h.elem_bytes
                        ? (i < (int64_t)h.var_addrs.size() ? h.var_addrs[(size_t)i] : 0)
                        : (h.data_addr + (uint64_t)(i * h.elem_size));
                    auto dv = DecodeValue(h.frame_id, eaddr, h.elem_type, h.elem_bytes, 0, true);
                    vars.arr.push_back(MakeVariableJson(cat("[", i, "]"), dv));
                }
            }
            auto body = MakeObj();
            SetField(body, "variables", std::move(vars));
            SendClientResponse(req_seq, cmd, true, &body);
            return true;
        }

        if (cmd == "evaluate") {
            auto expr = args ? args->Str("expression") : string();
            auto fid = args ? JsonInt(args->Get("frameId")) : 0;
            if (dmap.loaded && fid > 0) {
                DecodedVal dv;
                if (EvalKWatch(fid, expr, dv)) {
                    auto body = MakeObj();
                    SetField(body, "result", MakeStr(dv.text));
                    if (!dv.type_name.empty()) SetField(body, "type", MakeStr(dv.type_name));
                    SetField(body, "variablesReference", MakeInt(dv.child_ref));
                    if (dv.named_vars > 0) SetField(body, "namedVariables", MakeInt(dv.named_vars));
                    if (dv.indexed_vars > 0) SetField(body, "indexedVariables", MakeInt(dv.indexed_vars));
                    SendClientResponse(req_seq, cmd, true, &body);
                    return true;
                }
            }
            // Rewrite known K local/global names into C names before forwarding to lldb-dap.
            Json fwd = args ? *args : MakeObj();
            if (dmap.loaded && !expr.empty()) {
                unordered_map<string, string> repl;
                if (auto fit = frame_map.find(fid); fit != frame_map.end()) {
                    for (auto loc : ActiveLocalsForFrame(fit->second)) {
                        if (!loc->cname.empty())
                            repl[loc->kname] = loc->indirect ? cat("(*", loc->cname, ")") : loc->cname;
                    }
                }
                for (auto &g : dmap.globals) {
                    if (!repl.count(g.kname))
                        repl[g.kname] = g.storage == "global_block" ? cat("k_globals_main.", g.cname) : g.cname;
                }
                auto isid = [](char c) { return isalnum((unsigned char)c) || c == '_'; };
                string rewritten;
                for (size_t i = 0; i < expr.size();) {
                    if (isalpha((unsigned char)expr[i]) || expr[i] == '_') {
                        size_t b = i;
                        while (i < expr.size() && isid(expr[i])) i++;
                        string tok = expr.substr(b, i - b);
                        bool after_dot = b > 0 && (expr[b - 1] == '.' || (expr[b - 1] == '>' && b > 1 && expr[b - 2] == '-'));
                        if (!after_dot && repl.count(tok)) rewritten += repl[tok];
                        else rewritten += tok;
                    } else {
                        rewritten += expr[i++];
                    }
                }
                SetField(fwd, "expression", MakeStr(std::move(rewritten)));
            }
            Json resp;
            if (!BackendRequest(cmd, &fwd, resp)) {
                SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
                return true;
            }
            SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                               resp.Get("body"), resp.Str("message"));
            return true;
        }

        if (cmd == "exceptionInfo") {
            if (last_exception.active) {
                auto body = MakeObj();
                SetField(body, "exceptionId", MakeStr(last_exception.id));
                SetField(body, "description", MakeStr(last_exception.description));
                SetField(body, "breakMode", MakeStr("always"));
                SendClientResponse(req_seq, cmd, true, &body);
                return true;
            }
        }

        if (cmd == "disconnect" || cmd == "terminate") {
            if (backend_started) {
                Json resp;
                BackendRequest(cmd, args, resp);
                SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success"), true),
                                   resp.Get("body"), resp.Str("message"));
            } else {
                SendClientResponse(req_seq, cmd, true);
            }
            return cmd != "disconnect";
        }

        // Default passthrough (threads, continue, next, stepIn, stepOut, pause, etc.).
        if (cmd == "continue" || cmd == "next" || cmd == "stepIn" || cmd == "stepOut")
            auto_step_depth = 0;
        Json resp;
        if (!BackendRequest(cmd, args, resp)) {
            SendClientResponse(req_seq, cmd, false, nullptr, "backend disconnected");
            return true;
        }
        SendClientResponse(req_seq, cmd, JsonBool(resp.Get("success")),
                           resp.Get("body"), resp.Str("message"));
        return true;
    }

    // --- Reader threads & main loop -----------------------------------------

    void ReadClientLoop() {
        string raw;
        while (Transport::ReadMessage(stdin, raw)) {
            Json msg;
            try { msg = ParseJson(raw); } catch (...) { continue; }
            lock_guard<mutex> lk(q_mu);
            queue.push_back({ Item::ClientMsg, std::move(msg) });
            q_cv.notify_one();
        }
        lock_guard<mutex> lk(q_mu);
        queue.push_back({ Item::ClientEof, {} });
        q_cv.notify_one();
    }

    void ReadBackendLoop() {
        string raw;
        while (backend.ReadDapMessage(raw)) {
            Json msg;
            try { msg = ParseJson(raw); } catch (...) { continue; }
            auto type = msg.Str("type");
            if (type == "response") {
                auto rseq = JsonInt(msg.Get("request_seq"));
                lock_guard<mutex> lk(pend_mu);
                if (auto it = pending.find(rseq); it != pending.end()) {
                    it->second->resp = std::move(msg);
                    it->second->done = true;
                    pend_cv.notify_all();
                }
            } else {
                lock_guard<mutex> lk(q_mu);
                queue.push_back({ Item::BackendEvent, std::move(msg) });
                q_cv.notify_one();
            }
        }
        {
            lock_guard<mutex> lk(pend_mu);
            backend_eof = true;
            pend_cv.notify_all();
        }
        lock_guard<mutex> lk(q_mu);
        queue.push_back({ Item::BackendEof, {} });
        q_cv.notify_one();
    }

    int Run() {
        SetBinaryStdio();
        thread client_reader([this] { ReadClientLoop(); });
        thread backend_reader;
        bool running = true;
        while (running) {
            Item item;
            {
                unique_lock<mutex> lk(q_mu);
                q_cv.wait(lk, [&] { return !queue.empty(); });
                item = std::move(queue.front());
                queue.pop_front();
            }
            switch (item.kind) {
                case Item::ClientMsg:
                    if (item.msg.Str("type") == "request")
                        running = HandleClientRequest(std::move(item.msg), backend_reader);
                    break;
                case Item::BackendEvent:
                    HandleBackendEvent(std::move(item.msg));
                    break;
                case Item::ClientEof:
                    running = false;
                    break;
                case Item::BackendEof:
                    // Wait for client to send disconnect or close stdin.
                    break;
            }
        }
        if (backend_started) {
            backend.CloseStdin();
            backend.Terminate();
            if (backend_reader.joinable()) backend_reader.join();
            backend.Wait();
        }
        if (client_reader.joinable()) client_reader.detach();
        return 0;
    }
};

}  // namespace dap

inline int RunDap(const string &self_exe, const vector<string> &args) {
    dap::DapOptions opts;
    opts.self_exe = self_exe;
    bool probe = false;
    for (size_t i = 0; i < args.size(); ++i) {
        const auto &a = args[i];
        if (a == "--lldb-dap" && i + 1 < args.size()) opts.lldb_dap_override = args[++i];
        else if (a == "--stdlib" && i + 1 < args.size()) opts.stdlib_dir = args[++i];
        else if (a == "--cc" && i + 1 < args.size()) opts.cc_request = args[++i];
        else if (a == "--probe") probe = true;
        else {
            fprintf(stderr, "k dap: unknown option %s (see k help dap)\n", a.c_str());
            return 1;
        }
    }
    if (probe) {
        auto p = dap::FindLldbDap(opts.lldb_dap_override);
        if (p.empty()) {
            fprintf(stderr, "lldb-dap not found\n");
            return 1;
        }
        printf("%s\n", p.c_str());
        return 0;
    }
    auto session = new dap::DapSession();
    session->opts = std::move(opts);
    auto code = session->Run();
    // The client reader thread may still be blocked in fgetc on stdin, holding
    // the stream's lock; flush outputs and terminate immediately like RunLsp.
    KFastExit(code);
}

}  // namespace klang
