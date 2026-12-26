// Self-hosted project scaffolding (`k init`, `k new`), migrated from
// src/cli_project.h.

fn sh_is_skipped_project_dir(name: const u8[:]) -> bool {
    if name.len == 0 { return true; }
    if name[0] == '.' { return true; }
    if sh_bytes_eq(name, "build") || sh_starts_with(name, "build-") { return true; }
    if sh_bytes_eq(name, "vendor") || sh_bytes_eq(name, "third_party") || sh_bytes_eq(name, "node_modules") { return true; }
    false
}

fn sh_is_ident_start(c: u8) -> bool {
    sh_is_alpha(c) || c == '_'
}

fn sh_is_ident_cont(c: u8) -> bool {
    sh_is_ident_start(c) || sh_is_digit(c)
}

fn sh_is_valid_k_ident(s: const u8[:]) -> bool {
    if s.len == 0 { return false; }
    if !sh_is_ident_start(s[0]) { return false; }
    for i in 1..s.len {
        if !sh_is_ident_cont(s[i]) { return false; }
    }
    true
}

fn sh_sanitize_project_name(raw: const u8[:], out: u8[>..]&) {
    var tmp: u8[>..] = [];
    for i in 0..raw.len {
        let c = raw[i];
        if sh_is_alnum(c) || c == '_' {
            tmp.push(c);
        } else if c == '-' || c == ' ' || c == '.' {
            tmp.push('_');
        }
    }
    if tmp.len == 0 {
        out.append("app");
        return;
    }
    if sh_is_digit(tmp[0]) {
        out.push('_');
    }
    out.append(tmp[..]);
}

// Emits NUL-delimited `relpath\0content\0...` pairs for `k init` / `k new`.
fn sh_build_scaffold_files(out: u8[>..]&, proj_name: const u8[:], is_lib: bool, is_ai: bool = false) {
    if is_ai {
        let entry_file = if is_lib { proj_name } else { "main" };
        out.append(entry_file);
        out.append(".k");
        out.push(0);
        if is_lib {
            out.append("namespace ");
            out.append(proj_name);
            out.append(";\n\n");
        }
        out.append("""
            import std;

            /// Domain value with built-in structural equality and default constructor.
            @derive(Eq, Default)
            readonly struct Counter {
                readonly value: i64 = 0,
            }

            /// Pure, overflow-free increment with formal postcondition.
            /// ```k run
            """);
        out.append("/// assert(");
        if is_lib { out.append(proj_name); out.append("::"); }
        out.append("bump(41) == 42);\n");
        out.append("""
            /// ```
            nowrap pure fn bump(x: i64) -> i64
                requires bounded: 0 <= x && x < 1000000
                ensures exact: result == x + 1
            {
                return x + 1;
            }
            """);
        if !is_lib {
            out.append("\nfn main() {\n    let c = Counter_default();\n    print(f\"");
            out.append(proj_name);
            out.append(": next={bump(c.value)}\");\n}\n");
        } else {
            out.push('\n');
        }
        out.push(0);

        out.append(entry_file);
        out.append("_test.k");
        out.push(0);
        out.append("import std;\nimport testing;\nimport .");
        out.append(entry_file);
        out.append(";\n\nfn test_bump_snapshot() {\n    let n = ");
        if is_lib { out.append(proj_name); out.append("::"); }
        out.append("bump(41);\n    testing::expect_snapshot(\"bump_41\", f\"next={n}\", \"next=42\");\n}\n\n");
        out.append("fn check_bump_inc(t: testing::ShrinkTape&) -> bool {\n    let x = testing::shrink_tape_pick_i64(t, 0, 1000);\n    return ");
        if is_lib { out.append(proj_name); out.append("::"); }
        out.append("bump(x) == x + 1;\n}\n\nfn prop_bump_monotonic() {\n    testing::prop_assert(\"bump_inc\", 100) { t => check_bump_inc(t) };\n}\n");
        out.push(0);

        out.append("AGENTS.md");
        out.push(0);
        out.append("""
            # AI Agent Workflow Guide (K Language)

            1. **Inspect public contracts first** (token-efficient): `k api .` (drift gate: `k api . --check api.ki`)
            2. **Navigate symbols semantically** (no blind grep): `k ide outline <file.k>`, `k ide def <file>:<line>:<col>`, `k ide refs ...`
            3. **Or connect over MCP**: run `k mcp --workspace .` (9 built-in tools: `k_api`, `k_check`, `k_fix`, `k_verify`, `k_ide`, `k_query`, `k_test`, `k_claims`, `k_format`)
            4. **Auto-heal compiler errors**: `k fix .` (or `k fix . --dry-run --json`)
            5. **Verify contracts & run all tests**: `k verify . --solver builtin --stats && k test -j auto --doc`
            6. **Accept intentional snapshot updates**: `k test -u`
            """);
        out.push('\n');
        out.push(0);

        out.append("k.kcl\0");
        format(out, "package { name = \"", proj_name, "\" version = \"0.1.0\" capabilities = \"Console, Env, Fs, Clock, Rand, Ffi\" }\n",
            "dependencies {}\ndev_dependencies {}\nbuild { entry = \"", entry_file, ".k\" output = \"build\" }\n",
            "test { directory = \".\" }\n",
            "tasks {\n    check = \"k check ", entry_file, ".k\"\n",
            "    verify = \"k verify ", entry_file, ".k --solver builtin --stats\"\n",
            "    test = \"k test -j auto --doc\"\n",
            "    api = \"k api ", entry_file, ".k\"\n}\n");
        out.push(0);

        out.append(".gitignore");
        out.push(0);
        out.append(".k-state/\n.k/\nbuild/\nbuild-*/\n*.out\n*.exe\n*.wasm\n");
        out.push(0);
        return;
    }
    if is_lib {
        // <proj_name>.k
        out.append(proj_name);
        out.append(".k");
        out.push(0);
        out.append("namespace ");
        out.append(proj_name);
        out.append(";\n\n");
        out.append("""
            // Adds two 64-bit integers and returns their sum.
            fn add(a: i64, b: i64) -> i64 {
                a + b
            }
            """);
        out.push('\n');
        out.push(0);

        // <proj_name>_test.k
        out.append(proj_name);
        out.append("_test.k");
        out.push(0);
        out.append("import .");
        out.append(proj_name);
        out.append(";\n\nfn test_add() {\n    assert(");
        out.append(proj_name);
        out.append("::add(2, 3) == 5);\n    assert(");
        out.append(proj_name);
        out.append("::add(-4, 4) == 0);\n}\n");
        out.push(0);
    } else {
        // main.k
        out.append("main.k");
        out.push(0);
        out.append("""
            import std;

            // Returns a greeting for the given name.
            fn greet(who: const u8[:]) -> u8[>..] {
                var out: u8[>..] = "Hello, ";
                out.append(who);
                out.append("!");
                out
            }

            fn main() {
                print(greet("
            """);
        // Strip the trailing newline from raw block above? Wait: raw strings don't have trailing newline!
        out.append(proj_name);
        out.append("\"));\n}\n");
        out.push(0);

        // main_test.k
        out.append("main_test.k");
        out.push(0);
        out.append("""
            import std;

            fn test_arithmetic() {
                assert(2 + 2 == 4);
                assert(max(3, 7) == 7);
            }
            """);
        out.push('\n');
        out.push(0);
    }

    out.append("k.kcl\0");
    format(out, "package { name = \"", proj_name, "\" version = \"0.1.0\" }\n",
        "dependencies {}\ndev_dependencies {}\nbuild { entry = \"", if is_lib { proj_name } else { "main" }, ".k\" output = \"build\" }\n",
        "test { directory = \".\" }\n");
    out.push(0);
    // .gitignore
    out.append(".gitignore");
    out.push(0);
    out.append(".k-state/\nbuild/\nbuild-*/\n*.out\n*.exe\n*.wasm\n");
    out.push(0);
}

// Pure-K `k init` / `k new` subcommand (`src/cli_project.h`).
fn sh_run_init_or_new(is_new: bool, args_nul: const u8[:]) -> i64 {
    var is_lib = false;
    var is_ai = false;
    var force = false;
    var explicit_name: u8[>..] = [];
    var target:        u8[>..] = [];
    let cmd = if is_new { "new" } else { "init" };

    var pos: i64 = 0;
    while pos < args_nul.len {
        let nul = sh_find_byte(args_nul, pos, 0);
        if nul < 0 { break; }
        let a = args_nul[pos..nul];
        pos = nul + 1;
        if sh_bytes_eq(a, "--lib") {
            is_lib = true;
        } else if sh_bytes_eq(a, "--ai") {
            is_ai = true;
        } else if sh_bytes_eq(a, "--force") {
            force = true;
        } else if sh_bytes_eq(a, "--name") && pos < args_nul.len {
            let n2 = sh_find_byte(args_nul, pos, 0);
            if n2 >= 0 {
                explicit_name.clear();
                explicit_name.append(args_nul[pos..n2]);
                pos = n2 + 1;
            }
        } else if a.len > 0 && a[0] == '-' {
            var err: u8[>..] = "k ";
            err.append(cmd);
            err.append(": unknown option ");
            err.append(a);
            err.append(" (see k help ");
            err.append(cmd);
            err.append(")\n");
            write_stderr(err[..]);
            return 1;
        } else if target.len == 0 {
            target.append(a);
        } else {
            var err: u8[>..] = "k ";
            err.append(cmd);
            err.append(": unexpected argument ");
            err.append(a);
            err.push('\n');
            write_stderr(err[..]);
            return 1;
        }
    }
    if is_new && target.len == 0 {
        write_stderr("k new: expected a project directory name (see k help new)\n");
        return 1;
    }

    var dir: u8[>..] = [];
    if target.len == 0 { dir.push('.'); } else { dir.append(target[..]); }
    var abs: u8[>..] = [];
    fs_abs_path(dir[..], abs);
    let base_raw = fs_filename_of(abs[..]);
    let base = if base_raw.len == 0 || sh_bytes_eq(base_raw, ".") { "app" } else { base_raw };

    var proj_name: u8[>..] = [];
    if explicit_name.len > 0 {
        proj_name.append(explicit_name[..]);
    } else {
        sh_sanitize_project_name(base, proj_name);
    }
    if !sh_is_valid_k_ident(proj_name[..]) {
        var err: u8[>..] = "k ";
        err.append(cmd);
        err.append(": invalid project name '");
        err.append(proj_name[..]);
        err.append("' (must be a valid K identifier)\n");
        write_stderr(err[..]);
        return 1;
    }

    if is_new && stat_kind(dir[..], true) != 0 {
        var non_empty = stat_kind(dir[..], true) != 2;
        if !non_empty {
            var entries: u8[>..] = [];
            if list_dir(dir[..], entries) && entries.len > 0 { non_empty = true; }
        }
        if non_empty && !force {
            var err: u8[>..] = "k new: destination already exists and is not empty: ";
            err.append(dir[..]);
            err.append(" (pass --force to overwrite)\n");
            write_stderr(err[..]);
            return 1;
        }
    }
    if !fs_make_dirs(dir[..]) {
        var err: u8[>..] = "cannot create directory ";
        err.append(dir[..]);
        err.push('\n');
        write_stderr(err[..]);
        return 1;
    }

    var packed: u8[>..] = [];
    sh_build_scaffold_files(packed, proj_name[..], is_lib, is_ai);
    if !force {
        var p: i64 = 0;
        while p < packed.len {
            let r_end = sh_find_byte(packed[..], p, 0);
            if r_end < 0 { break; }
            let b_end = sh_find_byte(packed[..], r_end + 1, 0);
            if b_end < 0 { break; }
            var dst: u8[>..] = [];
            fs_join_path(dir[..], packed[p..r_end], dst);
            if stat_kind(dst[..], true) != 0 {
                var err: u8[>..] = "file already exists: ";
                err.append(dst[..]);
                err.append(" (pass --force to overwrite)\n");
                write_stderr(err[..]);
                return 1;
            }
            p = b_end + 1;
        }
    }
    var p2: i64 = 0;
    while p2 < packed.len {
        let r_end = sh_find_byte(packed[..], p2, 0);
        if r_end < 0 { break; }
        let b_end = sh_find_byte(packed[..], r_end + 1, 0);
        if b_end < 0 { break; }
        var dst: u8[>..] = [];
        fs_join_path(dir[..], packed[p2..r_end], dst);
        if !fs_write_making_dirs(dst[..], packed[(r_end + 1)..b_end]) {
            var err: u8[>..] = "cannot write ";
            err.append(dst[..]);
            err.push('\n');
            write_stderr(err[..]);
            return 1;
        }
        p2 = b_end + 1;
    }

    var norm_dir: u8[>..] = [];
    fs_norm_path(dir[..], norm_dir);
    var out: u8[>..] = "Created K ";
    out.append(if is_lib { "library" } else { "project" });
    out.append(" '");
    out.append(proj_name[..]);
    out.append("' in ");
    out.append(norm_dir[..]);
    out.push('\n');
    var p3: i64 = 0;
    while p3 < packed.len {
        let r_end = sh_find_byte(packed[..], p3, 0);
        if r_end < 0 { break; }
        let b_end = sh_find_byte(packed[..], r_end + 1, 0);
        if b_end < 0 { break; }
        out.append("  ");
        out.append(packed[p3..r_end]);
        out.push('\n');
        p3 = b_end + 1;
    }
    if is_lib {
        var t_p:    u8[>..] = [];
        var t_name: u8[>..] = [];
        t_name.append(proj_name[..]);
        t_name.append("_test.k");
        fs_join_path(norm_dir[..], t_name[..], t_p);
        var l_p:    u8[>..] = [];
        var l_name: u8[>..] = [];
        l_name.append(proj_name[..]);
        l_name.append(".k");
        fs_join_path(norm_dir[..], l_name[..], l_p);
        out.append("\nNext steps:\n  k test ");
        out.append(t_p[..]);
        out.append("\n  k doc ");
        out.append(l_p[..]);
        out.push('\n');
    } else {
        var m_p: u8[>..] = [];
        fs_join_path(norm_dir[..], "main.k", m_p);
        out.append("\nNext steps:\n  k run ");
        out.append(m_p[..]);
        out.append("\n  k test ");
        out.append(norm_dir[..]);
        out.push('\n');
    }
    write_stdout(out[..]);
    flush_stdout();
    0
}
