// End-to-end verification suite for KCL declarative justfile-style `tasks { ... }` (`k task` & `k <task>`).
// K_BIN must be an absolute path to the built `k` compiler binary.
import std;
import os;

fn put(p: const u8[:], s: const u8[:]) { assert(write_file(p, s)); }

recursive fn clean(path: const u8[:]) {
    var names: u8[..65535] = ""; { var raw = str(""); assert(list_dir(path, raw)); names = raw[..]; }
    var i = 0; while i < names.len { let j = i; while i < names.len && names[i] != 10 { i += 1; } let name = names[j..i]; i += 1;
        if name.len == 0 { continue; }
        var child: u8[..4095] = ""; { let s = str(path, "/", name); child = s[..]; }
        if stat_kind(child, false) == 2 { clean(child); } else { assert(delete_file(child)); }
    }
    assert(delete_dir(path));
}

fn run_k(dir: const u8[:], args: const u8[:], out: u8[>..]&) -> i32 {
    var bin = str(""); assert(env("K_BIN", bin));
    var argv = str(bin, "\0", args, "\0\0");
    let pid = proc_spawn_ex(argv, dir, "", true, "", true, true);
    assert(pid > 0);
    defer proc_close(pid);
    let started = clock_ns();
    loop {
        let mask = proc_poll(pid, 10);
        while proc_read_out(pid, out, 8192) > 0 {}
        while proc_read_err(pid, out, 8192) > 0 {}
        if (mask & 4) != 0 { break; }
        if mask < 0 || clock_ns() - started > 60000000000 { proc_kill(pid, 9); assert(false); }
    }
    return proc_wait(pid);
}

fn expect_ok(dir: const u8[:], args: const u8[:], needle: const u8[:] = "") -> u8[>..] {
    var out = str("");
    let rc = run_k(dir, args, out);
    if rc != 0 || (needle.len > 0 && find(out, needle) < 0) {
        print("FAIL expect_ok rc=", rc, " args=", args, " needle=", needle, "\nout=", out, "\n");
        assert(false);
    }
    return out;
}

fn expect_fail(dir: const u8[:], args: const u8[:], needle: const u8[:]) -> i32 {
    var out = str("");
    let rc = run_k(dir, args, out);
    if rc == 0 || (needle.len > 0 && find(out, needle) < 0) {
        print("FAIL expect_fail rc=", rc, " args=", args, " needle=", needle, "\nout=", out, "\n");
        assert(false);
    }
    return rc;
}

fn main() {
    var tmp = str(""); assert(temp_dir(tmp));
    let root = str(tmp, "/k-tasks-e2e-", random_seed());
    var old = str(""); assert(cwd(old) && make_dir(root) && chdir(root));
    defer { assert(chdir(old)); clean(root); }

    // 1. Help & shell completions include `task`
    let _ = expect_ok(".", "help\0task", "declarative justfile-style recipes");
    let _ = expect_ok(".", "completion\0bash", "task");
    let _ = expect_ok(".", "completion\0zsh", "task");

    // 2. Full project with `package` + `tasks` (must also pass `k lock` & `k audit`)
    assert(make_dir("proj"));
    assert(make_dir("proj/sub"));
    put("proj/main.k", "import std; fn main() { print(\"hello-proj\"); }\n");
    put("proj/.env", "# comment\nexport DOT_KEY=from_dotenv\nOVERRIDE_ME=\"dotenv_val\"\n");
    let q3 = "\"\"\"";
    let proj_kcl = str("""
package {
    name = "proj"
    version = "0.1.0"
}
build { entry = "main.k" output = "build" }

tasks {
    default = {
        desc = "Default recipe"
        quiet = true
        run = "echo DEFAULT_OK"
    }

    hello = "echo HELLO_SHORT"
    raw-q = 'printf "RAW:%s\n" "quoted"'
    steps = ["echo STEP_ONE", "echo STEP_TWO"]

    multi = {
        desc = "Multi-line dedented recipe"
        quiet = true
        run = 
""", q3, "\n            echo LINE_A\n            echo LINE_B\n        ", q3, """
    }

    _secret = {
        desc = "Hidden helper"
        run = "echo SECRET_RAN"
    }

    priv = {
        desc = "Explicit private"
        private = true
        run = "echo PRIV_RAN"
    }

    base = { quiet = true, run = "echo BASE_STEP" }
    left = { deps = ["base"], quiet = true, run = "echo LEFT_STEP" }
    right = { deps = ["base"], quiet = true, run = "echo RIGHT_STEP" }
    diamond = {
        desc = "Diamond DAG test"
        deps = ["left", "right"]
        quiet = true
        run = "echo TOP_STEP"
    }

    cyc_a = { deps = ["cyc_b"], run = "echo a" }
    cyc_b = { deps = ["cyc_a"], run = "echo b" }
    bad_dep = { deps = ["does_not_exist"], run = "echo x" }

    greet = {
        desc = "Greet a user"
        args = ["who", "role=dev"]
        env = { GREET_TAG = "tag-{{who}}" }
        quiet = true
        run = "echo \"Hi {{who}} ({{role}}) $GREET_TAG extras={{ARGS}} esc={{{{ok}}}}\""
    }

    envtest = {
        desc = "Test dotenv and env templates"
        dotenv = true
        quiet = true
        run = "echo \"DOT=$DOT_KEY FB={{env.UNSET_XYZ|fallback_v}} DIR={{DIR}} OS={{OS}}\""
    }

    envfail = {
        run = "echo {{env.DEFINITELY_UNSET_TASK_VAR_999}}"
    }

    badvar = {
        run = "echo {{no_such_param}}"
    }

    in_sub = {
        cwd = "sub"
        quiet = true
        run = "pwd"
    }

    prefixes = {
        run = [
            "@echo SILENT_LINE",
            "-exit 7",
            "@echo AFTER_IGNORED"
        ]
    }

    fail42 = {
        quiet = true
        run = "exit 42"
    }

    drytouch = {
        run = "touch dry_should_not_exist.txt"
    }

    win_only = {
        os = "windows"
        run = "echo win"
    }

    run_k_self = {
        desc = "Invoke {{K}} compiler"
        quiet = true
        run = "\"{{K}}\" run --locked --offline main.k"
    }
}
""");
    put("proj/k.kcl", proj_kcl);

    // 2a. `k lock` and `k audit` accept k.kcl with `tasks { ... }`!
    let _ = expect_ok("proj", "lock\0--offline", "Dependency graph verified");
    let _ = expect_ok("proj", "audit", "Dependency graph verified");

    // 2b. Default task & shorthand recipes
    let _ = expect_ok("proj", "task", "DEFAULT_OK");
    let _ = expect_ok("proj", "task\0hello", "HELLO_SHORT");
    let _ = expect_ok("proj", "task\0raw-q", "RAW:quoted");
    let st_out = expect_ok("proj", "task\0steps", "STEP_ONE");
    assert(find(st_out, "STEP_TWO") >= 0);
    let ml_out = expect_ok("proj", "task\0multi", "LINE_A");
    assert(find(ml_out, "LINE_B") >= 0);

    // 2c. --list hides private tasks unless --all; --show prints recipe details
    let list_pub = expect_ok("proj", "task\0--list", "greet <who> [role=dev]");
    assert(find(list_pub, "  _secret") < 0 && find(list_pub, "  priv") < 0);
    let list_all = expect_ok("proj", "task\0--list\0--all", "  _secret");
    assert(find(list_all, "  priv") >= 0);
    let show_out = expect_ok("proj", "task\0--show\0greet", "args: who, role=dev");
    assert(find(show_out, "GREET_TAG=tag-{{who}}") >= 0);

    // 2d. Diamond DAG deduplicates `base` to run exactly once; cycles & missing deps rejected
    let d_out = expect_ok("proj", "task\0diamond", "TOP_STEP");
    let first_b = find(d_out, "BASE_STEP");
    assert(first_b >= 0);
    assert(find(d_out[(first_b + 9)..], "BASE_STEP") < 0);
    assert(find(d_out, "LEFT_STEP") > first_b && find(d_out, "RIGHT_STEP") > first_b);
    let _ = expect_fail("proj", "task\0cyc_a", "cycle detected");
    let _ = expect_fail("proj", "task\0bad_dep", "unknown task 'does_not_exist'");

    // 2e. Parameters (positional, key=val, defaults, extra -- ARGS, escape, missing/unknown var)
    let _ = expect_ok("proj", "task\0greet\0Alice", "Hi Alice (dev) tag-Alice extras= esc={{ok}}");
    let _ = expect_ok("proj", "task\0greet\0role=admin\0who=Bob\0--\0--flag\0two words", "Hi Bob (admin) tag-Bob extras=--flag 'two words' esc={{ok}}");
    let _ = expect_fail("proj", "task\0greet", "missing required argument 'who'");
    let _ = expect_fail("proj", "task\0badvar", "unknown template variable '{{no_such_param}}'");

    // 2f. Dotenv, env fallback, unset env error, cwd, {{K}} built-in
    let _ = expect_ok("proj", "task\0envtest", "DOT=from_dotenv FB=fallback_v");
    let _ = expect_fail("proj", "task\0envfail", "DEFINITELY_UNSET_TASK_VAR_999");
    let _ = expect_ok("proj", "task\0in_sub", "/sub");
    let _ = expect_ok("proj", "task\0run_k_self", "hello-proj");

    // 2g. Step prefixes (@ silent, - ignore error), exact exit code propagation, --dry-run
    let p_out = expect_ok("proj", "task\0prefixes", "AFTER_IGNORED");
    assert(find(p_out, "SILENT_LINE") >= 0 && find(p_out, "==> echo SILENT_LINE") < 0);
    let rc42 = expect_fail("proj", "task\0fail42", "");
    assert(rc42 == 42);
    let _ = expect_ok("proj", "task\0--dry-run\0drytouch", "[dry-run] touch dry_should_not_exist.txt");
    assert(!file_exists("proj/dry_should_not_exist.txt"));

    // 2h. Platform guard (os = "windows" rejected on Unix)
    var hos = str(""); let _ = host_os(hos);
    if hos[..] != "windows" && hos[..] != "win32" {
        let _ = expect_fail("proj", "task\0win_only", "not supported on");
    }

    // 2i. Bare `k <task>` shorthand + unknown command still reports unknown command
    let _ = expect_ok("proj", "greet\0Carol", "Hi Carol (dev) tag-Carol");
    let _ = expect_fail("proj", "totally_unknown_verb", "unknown command totally_unknown_verb");

    // 3. Workspace root fallback from member subdirectory
    assert(make_dir("ws"));
    assert(make_dir("ws/pkg_a"));
    put("ws/k.kcl", """
workspace { members = ["pkg_a"] }
tasks {
    ws_check = { quiet = true, run = "echo FROM_WS_ROOT={{ROOT}}" }
}
""");
    put("ws/pkg_a/k.kcl", """
package { name = "pkg_a" version = "0.1.0" }
""");
    let _ = expect_ok("ws/pkg_a", "ws_check", "FROM_WS_ROOT=");

    // 4. Standalone tasks-only k.kcl (usable like a pure justfile even without package/workspace)
    assert(make_dir("just_only"));
    put("just_only/k.kcl", """
tasks {
    ping = "echo PONG_STANDALONE"
}
""");
    let _ = expect_ok("just_only", "task", "PONG_STANDALONE");
    let _ = expect_ok("just_only", "ping", "PONG_STANDALONE");

    // 5. Strict validation rejects duplicate task names and unknown fields
    assert(make_dir("bad_tasks"));
    put("bad_tasks/k.kcl", "package { name = \"b\" version = \"0.1.0\" } tasks { a = \"echo 1\" a = \"echo 2\" }");
    let _ = expect_fail("bad_tasks", "lock", "invalid");
    let _ = expect_fail("bad_tasks", "task\0a", "invalid");

    print("PASS kcl tasks (justfile) e2e suite!");
}
