// K_BIN must be an absolute path. All Git traffic stays inside the temporary fixture.
import std;
import os;

fn put(p: const u8[:], s: const u8[:]) { assert(write_file(p, s)); }
fn get(p: const u8[:]) -> u8[>..] { var s = str(""); assert(read_file(p, s)); return s; }
recursive fn clean(path: const u8[:]) {
    var names: u8[..65535] = ""; { var raw = str(""); assert(list_dir(path, raw)); names = raw[..]; }
    var i = 0; while i < names.len { let j = i; while i < names.len && names[i] != 10 { i += 1; } let name = names[j..i]; i += 1;
        if name.len == 0 { continue; }
        var child: u8[..4095] = ""; { let s = str(path, "/", name); child = s[..]; }
        if stat_kind(child, false) == 2 { clean(child); } else { assert(delete_file(child)); }
    }
    assert(delete_dir(path));
}
fn begin(dir: const u8[:], args: const u8[:]) -> i64 {
    var bin = str(""); assert(env("K_BIN", bin));
    var argv = str("");
    if !starts_with(args, "git\0") { format(argv, bin, "\0"); }
    format(argv, args, "\0\0");
    let pid = proc_spawn_ex(argv, dir, "", true, "", true, true); assert(pid > 0); return pid;
}
fn finish(id: i64, ok: bool, needle: const u8[:]) {
    defer proc_close(id);
    var text = str(""); let started = clock_ns();
    loop {
        let mask = proc_poll(id, 10);
        while proc_read_out(id, text, 8192) > 0 {}
        while proc_read_err(id, text, 8192) > 0 {}
        if (mask & 4) != 0 { break; }
        if mask < 0 || clock_ns() - started > 120000000000 { proc_kill(id, 9); assert(false); }
    }
    let rc = proc_wait(id);
    if (rc == 0) != ok || (needle.len > 0 && find(text, needle) < 0) { print("exit ", rc, " expected ", needle, " got ", text); assert(false); }
}
fn check(dir: const u8[:], args: const u8[:], needle: const u8[:] = "") { finish(begin(dir, args), true, needle); }
fn reject(dir: const u8[:], args: const u8[:], needle: const u8[:]) { finish(begin(dir, args), false, needle); }
fn main() {
    var tmp = str(""); assert(temp_dir(tmp)); let root = str(tmp, "/k-project-", random_seed());
    var old = str(""); assert(cwd(old) && make_dir(root) && chdir(root));
    defer { assert(chdir(old)); clean(root); }
    var base = str(""); assert(cwd(base)); let home = str(base, "/home"); assert(setenv("K_HOME", home));
    assert(make_dir("initialized"));
    check("initialized", "init");
    assert(file_exists("initialized/k.kcl"));
    check("initialized", "lock\0--offline");
    check("initialized", "run\0--locked\0--offline", "Hello");
    put("standalone.k", "import std; fn main(){print(\"single file\");}");
    check(".", "run\0standalone.k", "single file");
    put("legacy.k", "import std; import initialized from \"./initialized\"; fn main(){print(\"legacy\");}");
    put("initialized/initialized.k", "namespace initialized; fn value()->i64{return 42;}");
    check(".", "run\0legacy.k", "legacy");
    assert(make_dir("empty-tests"));
    let bare = "package { name=\"example-app\" version=\"1.0.0\" }";
    put("empty-tests/k.kcl", bare);
    reject("empty-tests", "test\0--locked", "missing k.lock");
    check("empty-tests", "lock\0--offline");
    check("empty-tests", "test\0--locked\0--offline", "0 passed");
    assert(append_file("empty-tests/k.kcl", "\n"));
    reject("empty-tests", "test\0--locked\0--list\0.", "differs");
    let stable = get("empty-tests/k.lock");
    for broken in ["package { name=\"../bad\" version=\"1.0.0\" }",
                   "package { name=\"demo\" version=\"1.0.0\" } build { entry=\"../other/main.k\" }",
                   "package { name=\"demo\" version=\"1.0.0\" } test { directory=\"../other\" }"] {
        put("empty-tests/k.kcl", broken);
        reject("empty-tests", "lock", "invalid");
        let after_error = get("empty-tests/k.lock"); assert(stable[..] == after_error[..]);
    }
    check(".", "new\0app"); check(".", "new\0--lib\0lib");
    reject("app", "install\0--locked", "missing k.lock");
    check("app", "add\0--path\0../lib"); reject("app", "add\0--path\0../lib", "already exists");
    put("app/main.k", "import std; import lib; fn main(){print(lib::add(20,22));}");
    check("app", "install\0--offline"); check("app", "tree", "app -> lib");
    check("app", "run\0--locked\0--offline", "42"); check("app", "build\0--locked");
    check("app", "test\0--locked", "1 passed");
    let pinned = get("app/k.lock"); let lib = get("lib/lib.k");
    assert(append_file("lib/lib.k", "\n")); reject("app", "audit", "differs"); put("lib/lib.k", lib);
    check("app", "remove\0lib"); check("app", "add\0--dev\0--path\0../lib"); check("app", "lock");
    reject("app", "check\0--locked", "lib");
    put("app/main_test.k", "import std; import lib; fn test_math(){assert(lib::add(1,1)==2);}");
    check("app", "test\0--locked", "1 passed");
    check("app", "remove\0lib");
    check("lib", "git\0init\0-q\0-b\0main"); check("lib", "git\0add\0.");
    check("lib", "git\0-c\0user.name=fixture\0-c\0user.email=test@example.org\0commit\0-qm\0one");
    check("lib", "git\0tag\0v0.1.0");
    put("lib/k.kcl", "package {name=\"lib\" version=\"0.1.1\"} build { entry=\"lib.k\" output=\"build\" }");
    check("lib", "git\0-c\0user.name=fixture\0-c\0user.email=test@example.org\0commit\0-qam\0two");
    check("lib", "git\0tag\0v0.1.1");
    check("lib", "git\0branch\00.1.0");
    assert(make_dir("typed"));
    let prefix = str("package { name=\"typed\" version=\"1.0.0\" } dependencies {lib={git=\"file://", base, "/lib\" ");
    let release = str(prefix, "version=\"0.1.0\"}}");
    let named = str(prefix, "ref=\"0.1.0\"}}");
    put("typed/k.kcl", release); check("typed", "lock"); check("typed", "tree", "typed -> lib 0.1.0");
    put("typed/k.kcl", named);
    reject("typed", "lock\0--offline", "missing lock");
    check("typed", "lock"); check("typed", "tree", "typed -> lib 0.1.1");
    put("typed/k.kcl", release);
    reject("typed", "lock\0--offline", "missing lock");
    check("typed", "lock"); check("typed", "tree", "typed -> lib 0.1.0");
    assert(make_dir("bridge"));
    put("bridge/bridge.k", "namespace bridge; import lib; fn answer()->i64{return lib::add(20,22);}");
    let other = str("package {name=\"bridge\" version=\"1.0.0\"} dependencies {lib={git=\"file://", base, "/lib\" version=\"=0.1.0\"}}");
    put("bridge/k.kcl", other);
    let arg = str("add\0--git\0file://", base, "/lib\0--version\0^0.1.0"); check("app", arg);
    reject("app", "lock\0--offline", "missing lock");
    check("app", "add\0--path\0../bridge");
    check("app", "lock"); check("app", "tree", "bridge -> lib 0.1.0");
    put("app/main.k", "import std; import bridge; fn main(){print(bridge::answer());}");
    check("app", "run\0--locked", "42");
    let lock = get("app/k.lock"); let pos = find(lock, "git\tlib\t"); assert(pos >= 0); let sha = split(lock[pos..], 9)[4];
    var keys = str(""); assert(list_dir("home/pkg", keys));
    var exercised = false;
    for key in split(keys, 10) {
        let h = str("home/pkg/", key, "/", sha[..12], "/.git/HEAD");
        if file_exists(h) {
            let prior = get(h); assert(chmod(h, 420));
            put(h, "0000000000000000000000000000000000000000\n");
            reject("app", "audit", "does not match the locked revision");
            put(h, prior); exercised = true;
        }
    }
    assert(exercised);
    let trace = str(base, "/git.trace");
    assert(setenv("GIT_TRACE", trace));
    check("app", "install\0--offline\0--locked");
    let fresh = str(base, "/cold");
    assert(setenv("K_HOME", fresh));
    reject("app", "install\0--offline\0--locked", "--offline");
    assert(!file_exists(trace));
    assert(setenv("K_HOME", home) && unsetenv("GIT_TRACE"));
    check("app", "vendor"); check("app", "update\0--deps");
    let head = get("app/k.lock"); assert(head[..] != pinned[..]);
    var bad = str(head); let tag = find(bad, "\t0.1.0\t"); assert(tag >= 0); bad[tag + 1] = '9'; put("app/k.lock", bad);
    reject("app", "audit", "invalid"); put("app/k.lock", head);
    assert(rename_file("lib", "hidden")); let empty = str(base, "/empty"); assert(setenv("K_HOME", empty));
    check("app", "run\0--locked\0--offline", "42"); check("app", "test\0--locked", "1 passed");
    var names = str(""); assert(list_dir("app/vendor", names)); let vendor = str("app/vendor/", split(names, 10)[0], "/lib.k");
    assert(append_file(vendor, " ")); reject("app", "audit", "SHA-256");
    check("hidden", "lock"); check("hidden", "build\0--locked", "Local package"); check("hidden", "publish\0--dry-run"); check("hidden", "publish");
    reject("hidden", "publish", "already published");
    assert(make_dir("hidden/tests") && make_dir("hidden/verification"));
    put("hidden/tests/e2e.k", "import std; fn main(){print(\"ok\");}");
    put("hidden/verification/model.k", "import std; fn main(){print(\"0 1 0 1\");}");
    reject("hidden", "verify", "failing verification row");
    put("hidden/verification/model.k", "import std; fn main(){print(\"0 1 1 0\");}");
    reject("hidden", "verify", "failing verification row");
    put("hidden/verification/model.k", "import std; fn main(){print(\"0 1 1 1\");}");
    check("hidden", "verify", "1 verification rows passed");
    put("k.kcl", "workspace { members = [\"a\", \"b\"] }");
    assert(make_dir("a") && make_dir("b"));
    put("a/a.k", "namespace a; import b; fn x()->i64{return b::x();}");
    put("b/b.k", "namespace b; fn x()->i64{return 42;}");
    put("a/k.kcl", "package {name=\"a\" version=\"1.0.0\"} dependencies {b={path=\"../b\" version=\"^1.0.0\"}}");
    let plain = "package {name=\"b\" version=\"1.0.0\"}"; put("b/k.kcl", plain);
    let x = begin("a", "lock"); let y = begin("b", "lock"); finish(x, true, ""); finish(y, true, "");
    assert(file_exists("k.lock") && !file_exists("a/k.lock")); check("a", "check\0--locked\0a.k");
    let before = get("k.lock");
    assert(append_file("b/k.kcl", " dependencies {a={path=\"../a\"}}"));
    reject(".", "lock", "cycle"); let after = get("k.lock"); assert(before[..] == after[..]);
    put("b/k.kcl", "package {name=\"b\" version=\"2.0.0\"}"); reject(".", "lock", "version conflict");
    put("b/k.kcl", plain); check(".", "audit");
    print("KCL E2E PASS");
}
