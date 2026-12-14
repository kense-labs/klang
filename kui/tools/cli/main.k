// KUI Copy-Source Registry CLI (`kui`) in pure K.
// Exact 1:1 port of KUI tools/cli/src/main.rs.
// Subcommands:
//   kui init [--path DIR] [--registry DIR]
//   kui add <ids...> [--path DIR] [--force]
//   kui doctor [--path DIR]
//   kui sync-mod [--path DIR]
//   kui list [--category CAT]

import std;
import os;
import kui_catalog from "../catalog";
import kui_catalog.catalog;

fn println(msg: const u8[:]) {
    write_stdout(str(msg, "\n"));
}

root struct KuiConfig {
    ui_install_dir: u8[>..],
    local_registry: u8[>..],
    klang_version: u8[>..],
}

fn trim_spaces(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn unquote(s: const u8[:]) -> const u8[:] {
    let t = trim_spaces(s);
    if t.len >= 2 && t[0] == '"' && t[t.len - 1] == '"' {
        return t[1..(t.len - 1)];
    }
    t
}

fn parse_kui_toml(path: const u8[:], cfg: KuiConfig&) -> bool {
    var raw: u8[>..] = [];
    let toml_path = kui_catalog::path_join(path, "kui.toml");
    if !read_file(toml_path, raw) { return false; }

    cfg.ui_install_dir.resize(0);
    cfg.ui_install_dir.append("ui");
    cfg.local_registry.resize(0);
    cfg.klang_version.resize(0);
    cfg.klang_version.append(">=0.4.1");

    var start: i64 = 0;
    for i in 0..(raw.len + 1) {
        if i == raw.len || raw[i] == '\n' {
            let line = trim_spaces(raw[start..i]);
            start = i + 1;
            if line.len == 0 || line[0] == '#' { continue; }
            var eq: i64 = -1;
            for j in 0..line.len {
                if line[j] == '=' { eq = j; break; }
            }
            if eq > 0 {
                let k = trim_spaces(line[0..eq]);
                let v = unquote(line[(eq + 1)..]);
                if k == "ui_install_dir" {
                    cfg.ui_install_dir.resize(0);
                    cfg.ui_install_dir.append(v);
                } else if k == "local_registry" {
                    cfg.local_registry.resize(0);
                    cfg.local_registry.append(v);
                } else if k == "klang_version" {
                    cfg.klang_version.resize(0);
                    cfg.klang_version.append(v);
                }
            }
        }
    }
    true
}

fn resolve_registry_root(app_path: const u8[:], cfg: const KuiConfig&) -> u8[>..] {
    if cfg.local_registry.len > 0 {
        if cfg.local_registry[0] == '/' && is_dir(cfg.local_registry) {
            return str(cfg.local_registry);
        }
        let joined = kui_catalog::path_join(app_path, cfg.local_registry);
        if is_dir(joined) { return joined; }
    }
    let cands: (const u8[:])[4] = ["registry", "../registry", "../../registry", "/Users/leon/Documents/klang/kui/registry"];
    for c in cands {
        if c[0] == '/' {
            if is_dir(c) { return str(c); }
        } else {
            let p = kui_catalog::path_join(app_path, c);
            if is_dir(p) { return p; }
            if is_dir(c) { return str(c); }
        }
    }
    str("registry")
}

fn copy_registry_file(reg_root: const u8[:], ui_root: const u8[:], rel: const u8[:], force: bool) -> bool {
    let src = kui_catalog::path_join(reg_root, rel);
    let dst = kui_catalog::path_join(ui_root, rel);
    if file_exists(dst) && !force {
        println(str("exists ", dst, ", skipping (use --force)"));
        return true;
    }
    var buf: u8[>..] = [];
    if !read_file(src, buf) {
        write_stderr(str("error: missing source file ", src, "\n"));
        return false;
    }
    let parent = kui_catalog::parent_dir(dst);
    let _ = kui_catalog::ensure_dir_all(parent);
    if !write_file(dst, buf) {
        write_stderr(str("error: failed to write ", dst, "\n"));
        return false;
    }
    println(str("wrote ", dst));
    true
}

fn install_item_files(reg_root: const u8[:], ui_root: const u8[:], id: const u8[:], force: bool) -> bool {
    let entry, ok = kui_catalog::find_item(id);
    if !ok {
        write_stderr(str("error: unknown KUI registry item: ", id, "\n"));
        return false;
    }
    let file_n = kui_catalog::split_csv_count(entry.files_csv);
    for i in 0..file_n {
        let rel = kui_catalog::split_csv_at(entry.files_csv, i);
        if !copy_registry_file(reg_root, ui_root, rel, force) { return false; }
    }
    true
}

fn ends_with_k(s: const u8[:]) -> bool {
    s.len > 2 && s[s.len - 2] == '.' && s[s.len - 1] == 'k'
}

fn copy_dir_recursive(src_root: const u8[:], dst_root: const u8[:]) -> bool {
    if !is_dir(src_root) { return false; }
    let _ = kui_catalog::ensure_dir_all(dst_root);

    // Breadth-first iterative directory copy (avoids resizable-array-across-recursion §7.8)
    var queue: u8[>..] = [];
    queue.push('\n'); // empty relative path = root
    var q_pos: i64 = 0;
    var listing: u8[>..] = [];
    var fbuf: u8[>..] = [];

    while q_pos < queue.len {
        var q_end = q_pos;
        while q_end < queue.len && queue[q_end] != '\n' { q_end += 1; }
        var rel: u8[..512] = [];
        let rlen = min(q_end - q_pos, 512);
        if rlen > 0 { rel.append(queue[q_pos..(q_pos + rlen)]); }
        q_pos = q_end + 1;

        let cur_src = if rel.len == 0 { str(src_root) } else { kui_catalog::path_join(src_root, rel) };
        let cur_dst = if rel.len == 0 { str(dst_root) } else { kui_catalog::path_join(dst_root, rel) };
        let _ = kui_catalog::ensure_dir_all(cur_dst);

        listing.resize(0);
        if !list_dir(cur_src, listing) { return false; }

        var start: i64 = 0;
        for i in 0..listing.len {
            if listing[i] == '\n' {
                let name = listing[start..i];
                start = i + 1;
                if name.len == 0 { continue; }
                let sp = kui_catalog::path_join(cur_src, name);
                let dp = kui_catalog::path_join(cur_dst, name);
                if is_dir(sp) {
                    if rel.len > 0 {
                        queue.append(rel);
                        queue.push('/');
                    }
                    queue.append(name);
                    queue.push('\n');
                } else {
                    fbuf.resize(0);
                    if !read_file(sp, fbuf) || !write_file(dp, fbuf) { return false; }
                }
            }
        }
    }
    true
}

fn copy_kgpui_vendor(reg_root: const u8[:], app_path: const u8[:]) -> bool {
    let kui_root = kui_catalog::parent_dir(reg_root);
    let src_kgpui = kui_catalog::path_join(kui_root, "vendor/kgpui");
    if !is_dir(src_kgpui) {
        let fallback = "/Users/leon/Documents/klang/kui/vendor/kgpui";
        if !is_dir(fallback) {
            write_stderr("error: missing official vendor/kgpui directory\n");
            return false;
        }
        let dst = kui_catalog::path_join(app_path, "vendor/kgpui");
        return copy_dir_recursive(fallback, dst);
    }
    let dst = kui_catalog::path_join(app_path, "vendor/kgpui");
    copy_dir_recursive(src_kgpui, dst)
}

fn sync_mod(ui_root: const u8[:]) -> bool {
    let _ = kui_catalog::ensure_dir_all(ui_root);
    var out: u8[>..] = [];
    out.append("// Installed KUI source. Owned by this application.\n");
    out.append("// Powered by official kense-labs/KGPUI (`kgpui`). Regenerated by `kui sync-mod`.\n\n");
    out.append("namespace kui;\n\n");
    out.append("import kgpui;\n");

    // Emit imports for installed engine (excluding gpu.k), foundation, primitives, and components
    let sections: (const u8[:])[4] = ["engine", "foundation", "primitives", "components"];
    for sec in sections {
        let dir = kui_catalog::path_join(ui_root, sec);
        if !is_dir(dir) { continue; }
        var listing: u8[>..] = [];
        if !list_dir(dir, listing) { continue; }
        var start: i64 = 0;
        for i in 0..listing.len {
            if listing[i] == '\n' {
                let name = listing[start..i];
                start = i + 1;
                if name.len == 0 || name == "mod.k" || (sec == "engine" && name == "gpu.k") { continue; }
                let full = kui_catalog::path_join(dir, name);
                if is_dir(full) {
                    var sub: u8[>..] = [];
                    if list_dir(full, sub) {
                        var s2: i64 = 0;
                        for j in 0..sub.len {
                            if sub[j] == '\n' {
                                let n2 = sub[s2..j];
                                s2 = j + 1;
                                if ends_with_k(n2) {
                                    let stem = n2[0..(n2.len - 2)];
                                    out.append(str("import ", sec, ".", name, ".", stem, ";\n"));
                                }
                            }
                        }
                    }
                } else if ends_with_k(name) {
                    let stem = name[0..(name.len - 2)];
                    out.append(str("import ", sec, ".", stem, ";\n"));
                }
            }
        }
    }

    let mod_path = kui_catalog::path_join(ui_root, "mod.k");
    if !write_file(mod_path, out) { return false; }

    // Write ui/kui.k so the app simply writes `import kgpui from "./vendor/kgpui"; import kui from "./ui";`
    let pkg_path = kui_catalog::path_join(ui_root, "kui.k");
    let pkg_body = "// KUI local installed UI package entry point (owned by this application).\n\nnamespace kui;\n\nimport kgpui;\nimport .mod;\n";
    let _ = write_file(pkg_path, pkg_body);
    true
}

fn cmd_init(path: const u8[:], registry_override: const u8[:]) -> i32 {
    let _ = kui_catalog::ensure_dir_all(path);
    let toml_path = kui_catalog::path_join(path, "kui.toml");
    var reg_str: u8[>..] = [];
    if registry_override.len > 0 {
        reg_str.append(registry_override);
    } else if is_dir(kui_catalog::path_join(path, "../../registry")) {
        reg_str.append("../../registry");
    } else if is_dir("/Users/leon/Documents/klang/kui/registry") {
        reg_str.append("/Users/leon/Documents/klang/kui/registry");
    } else {
        reg_str.append("registry");
    }

    if !file_exists(toml_path) {
        let toml = str(
            "name = \"app\"\n",
            "namespace = \"@kui\"\n",
            "klang_version = \">=0.4.1\"\n",
            "kgpui_repo = \"https://github.com/kense-labs/KGPUI\"\n",
            "kgpui_version = \"1.0.0\"\n",
            "kgpui_rev = \"eb3455f\"\n",
            "ui_install_dir = \"ui\"\n",
            "registry_url = \"https://kense-labs.github.io/r/{name}.json\"\n",
            "local_registry = \"", reg_str, "\"\n"
        );
        if !write_file(toml_path, toml) {
            write_stderr("error: failed to write kui.toml\n");
            return 1;
        }
        println(str("wrote ", toml_path));
    }

    var cfg = KuiConfig { ui_install_dir: [], local_registry: [], klang_version: [] };
    if !parse_kui_toml(path, cfg) {
        write_stderr("error: failed to read kui.toml\n");
        return 1;
    }
    let reg_root = resolve_registry_root(path, cfg);
    let ui_root = kui_catalog::path_join(path, cfg.ui_install_dir);
    if !copy_kgpui_vendor(reg_root, path) { return 1; }
    if !install_item_files(reg_root, ui_root, "kui-foundation", true) { return 1; }
    if !sync_mod(ui_root) { return 1; }
    println(str("initialized KUI ui tree + official kgpui at ", path));
    0
}

fn contains_id(list_blob: const u8[:], id: const u8[:]) -> bool {
    var start: i64 = 0;
    for i in 0..list_blob.len {
        if list_blob[i] == '\n' {
            if list_blob[start..i] == id { return true; }
            start = i + 1;
        }
    }
    false
}

fn collect_deps_iter(id: const u8[:], planned: u8[>..]&) -> bool {
    if contains_id(planned, id) { return true; }
    let entry, ok = kui_catalog::find_item(id);
    if !ok {
        write_stderr(str("error: unknown KUI registry item: ", id, "\n"));
        return false;
    }
    // Depth-1 + depth-2 dependency expansion (KUI dep graph depth <= 3)
    let dep_n = kui_catalog::split_csv_count(entry.deps_csv);
    for i in 0..dep_n {
        let dep = kui_catalog::split_csv_at(entry.deps_csv, i);
        if !contains_id(planned, dep) {
            let d_entry, d_ok = kui_catalog::find_item(dep);
            if d_ok {
                let d2_n = kui_catalog::split_csv_count(d_entry.deps_csv);
                for j in 0..d2_n {
                    let dep2 = kui_catalog::split_csv_at(d_entry.deps_csv, j);
                    if !contains_id(planned, dep2) {
                        planned.append(str(dep2, "\n"));
                    }
                }
            }
            planned.append(str(dep, "\n"));
        }
    }
    if !contains_id(planned, id) {
        planned.append(str(id, "\n"));
    }
    true
}

fn cmd_add(path: const u8[:], ids: const (const u8[:])[:], force: bool) -> i32 {
    if ids.len == 0 {
        write_stderr("error: pass at least one item id\n");
        return 1;
    }
    var cfg = KuiConfig { ui_install_dir: [], local_registry: [], klang_version: [] };
    if !parse_kui_toml(path, cfg) {
        write_stderr(str("error: missing kui.toml in ", path, " — run `kui init` first\n"));
        return 1;
    }
    let reg_root = resolve_registry_root(path, cfg);
    let ui_root = kui_catalog::path_join(path, cfg.ui_install_dir);

    var planned: u8[>..] = [];
    for id in ids {
        if !collect_deps_iter(id, planned) { return 1; }
    }

    var start: i64 = 0;
    for i in 0..planned.len {
        if planned[i] == '\n' {
            let id = planned[start..i];
            start = i + 1;
            if id.len == 0 { continue; }
            if id == "kui-foundation" && !force && is_dir(kui_catalog::path_join(ui_root, "foundation")) {
                println("skip kui-foundation (already installed)");
                continue;
            }
            if !install_item_files(reg_root, ui_root, id, force) { return 1; }
        }
    }
    if !sync_mod(ui_root) { return 1; }
    0
}

fn cmd_doctor(path: const u8[:]) -> i32 {
    var cfg = KuiConfig { ui_install_dir: [], local_registry: [], klang_version: [] };
    if !parse_kui_toml(path, cfg) {
        write_stderr(str("error: missing kui.toml in ", path, " — run `kui init`\n"));
        return 1;
    }
    let ui_root = kui_catalog::path_join(path, cfg.ui_install_dir);
    let foundation = kui_catalog::path_join(ui_root, "foundation/theme.k");
    let engine = kui_catalog::path_join(ui_root, "engine/element.k");
    let kgpui_entry = kui_catalog::path_join(path, "vendor/kgpui/kgpui.k");
    let mod_file = kui_catalog::path_join(ui_root, "mod.k");
    if !file_exists(kgpui_entry) {
        write_stderr(str("error: missing official kgpui at ", kgpui_entry, " — run `kui init`\n"));
        return 1;
    }
    if !file_exists(foundation) {
        write_stderr(str("error: missing ", foundation, " — run `kui init`\n"));
        return 1;
    }
    if !file_exists(engine) {
        write_stderr(str("error: missing ", engine, " — run `kui init`\n"));
        return 1;
    }
    if !file_exists(mod_file) {
        write_stderr(str("error: missing ", mod_file, " — run `kui sync-mod`\n"));
        return 1;
    }
    println(str("ok: KUI klang_version ", cfg.klang_version, " configured"));
    println(str("ok: official kense-labs/KGPUI at ", kui_catalog::path_join(path, "vendor/kgpui")));
    println(str("ok: foundation at ", kui_catalog::path_join(ui_root, "foundation")));
    println(str("ok: kui_ui engine bridge at ", kui_catalog::path_join(ui_root, "engine")));
    0
}

fn cmd_list(category_filter: const u8[:]) -> i32 {
    let items = kui_catalog::all_items();
    var count: i64 = 0;
    for i in 0..items.len {
        let it = items[i];
        if category_filter.len > 0 && it.category != category_filter { continue; }
        println(str(it.name, "\t[", it.category, "]\t", it.title));
        count += 1;
    }
    println(str("total: ", count, " items"));
    0
}

fn main() {
    let argv = args();
    if argv.len < 2 {
        println("KUI copy-source registry CLI (K language)");
        println("Usage:");
        println("  kui init [--path DIR] [--registry DIR]");
        println("  kui add <ids...> [--path DIR] [--force]");
        println("  kui doctor [--path DIR]");
        println("  kui sync-mod [--path DIR]");
        println("  kui list [--category CAT]");
        return;
    }

    let cmd = argv[1];
    var path: const u8[:] = ".";
    var reg_override: const u8[:] = "";
    var cat_filter: const u8[:] = "";
    var force = false;
    var ids: (const u8[:])[>..] = [];

    var i: i64 = 2;
    while i < argv.len {
        let a = argv[i];
        if a == "--path" && i + 1 < argv.len {
            path = argv[i + 1];
            i += 2;
        } else if a == "--registry" && i + 1 < argv.len {
            reg_override = argv[i + 1];
            i += 2;
        } else if a == "--category" && i + 1 < argv.len {
            cat_filter = argv[i + 1];
            i += 2;
        } else if a == "--force" {
            force = true;
            i += 1;
        } else {
            ids.push(a);
            i += 1;
        }
    }

    var code: i32 = 0;
    if cmd == "init" {
        code = cmd_init(path, reg_override);
    } else if cmd == "add" {
        code = cmd_add(path, ids, force);
    } else if cmd == "doctor" {
        code = cmd_doctor(path);
    } else if cmd == "sync-mod" {
        var cfg = KuiConfig { ui_install_dir: [], local_registry: [], klang_version: [] };
        if !parse_kui_toml(path, cfg) {
            write_stderr("error: missing kui.toml\n");
            code = 1;
        } else if sync_mod(kui_catalog::path_join(path, cfg.ui_install_dir)) {
            println(str("synced ", cfg.ui_install_dir, "/mod.k"));
        } else {
            code = 1;
        }
    } else if cmd == "list" {
        code = cmd_list(cat_filter);
    } else {
        write_stderr(str("error: unknown subcommand: ", cmd, "\n"));
        code = 1;
    }
    if code != 0 { abort("kui cli exited with error"); }
}
