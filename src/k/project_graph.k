// A checkout is usable only after checking its content and every incoming edge.
import std;
import os;
import .fsutil;
import .strutil;
import .sha256;
import .packages;
import .host_hooks;
import .project_manifest;

struct KpNode {
    name:     u8[..127] = "", path: u8[..4095] = "", source: u8[..2047] = "",
    version:  u8[..255] = "", commit: u8[..40] = "", digest: u8[..64] = "",
    request:  u8[..256] = "", is_root: bool = false, visible: bool = false,
    has_caps: bool      = false, caps_mask: u32 = 0,
}
struct KpEdge { parent: i64, child: i64, dev: bool, rule: u8[..255] = "" }
struct KpChoice { index: i64 = 0, count: i64 = 0 }
struct KpTag { version: u8[..255] = "", commit: u8[..40] = "", peeled: bool = false, prefixed: bool = false }
struct KpMode { offline: bool = false, refresh: bool = false, write: bool = false, strict: bool = false,
                test: bool = false, vendor: bool = false, tree: bool = false, lsp: bool = false }
fn kp_fail(err: u8[>..]&, msg: const u8[:]) -> bool { err.append(msg); return false; }
fn kp_join(root: const u8[:], name: const u8[:]) -> u8[>..] {
    var path: u8[>..] = []; fs_join_path(root, name, path); return path;
}
fn kp_path_eq(a: const u8[:], b: const u8[:]) -> bool {
    var na: u8[>..] = []; fs_norm_path(a, na);
    var nb: u8[>..] = []; fs_norm_path(b, nb);
    na[..] == nb[..]
}
fn kp_discover(start: const u8[:], dir: u8[>..]&) -> bool {
    var buf: u8[>..] = []; if !realpath(start, buf) { fs_abs_path(start, buf); } var p: const u8[:] = buf[..];
    while p.len > 0 {
        let file = kp_join(p, "k.kcl");
        if file_exists(file) { dir.append(p); return true; }
        let git = kp_join(p, ".git");
        if stat_kind(git, false) != 0 || fs_is_root_path(p) { break; }
        let parent = fs_parent_of(p); if parent.len >= p.len { break; } p = parent;
    }
    return false;
}
fn kp_read(root: const u8[:], m: KpMeta&, deps: KpDep[>..]&, members: KpMember[>..]&, err: u8[>..]&) -> bool {
    let file = kp_join(root, "k.kcl"); var text: u8[>..] = [];
    if stat_kind(file, false) != 1 || stat_size(file, false) > 1048576 || !read_file(file, text) {
        return kp_fail(err, str("cannot read manifest ", file)); }
    var sha = str(""); sh_sha256_hex(text, sha); m.snapshot = sha[..];
    if !kp_parse(text, m, deps, members, err) { format(err, " in ", file); return false; }
    if m.toolchain.len > 0 {
        klang_sh_host_version(); var version: u8[>..] = []; fs_read_host_reply(version);
        let core, tail, has = split_once(version, '-');
        let v = if starts_with(core, "v") { core[1..] } else { core };
        if !kp_accept(m.toolchain, v) { return kp_fail(err, str("toolchain ", version, " does not satisfy ", m.toolchain)); }
    }
    return true;
}
fn kp_workspace(project: const u8[:], base: u8[>..]&, err: u8[>..]&) -> bool {
    let git = kp_join(project, ".git"); var outer: u8[>..] = [];
    if stat_kind(git, false) == 0 && kp_discover(fs_parent_of(project), outer) && outer[..] != project {
        var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = [];
        if !kp_read(outer, m, deps, members, err) { return false; }
        for member in members { let p = kp_join(outer, member.path); if kp_path_eq(p[..], project) { base.append(outer); return true; } }
    }
    base.append(project); return true;
}
fn kp_skip_file(name: const u8[:], at_root: bool) -> bool {
    if name == ".DS_Store" { return true; }
    if !at_root { return false; }
    return name == ".git" || name == ".k-state" || name == "k.lock" || name == "build";
}
// Length-delimited paths and bytes. Use exactly the same traversal for vendor copies.
fn kp_content(root: const u8[:], copy_to: const u8[:], digest: u8[>..]&, err: u8[>..]&) -> bool {
    var dirs: u8[>..] = []; dirs.push(0); var pos = 0; var st = ShSha256State {};
    while pos < dirs.len {
        let end = sh_find_byte(dirs, pos, 0); let sub = str(dirs[pos..end]); pos = end + 1;
        let dir = kp_join(root, sub); var names: u8[>..] = [];
        if !list_dir(dir, names) { return kp_fail(err, str("cannot list ", dir)); }
        for name in split(names, 10) {
            if name.len == 0 || kp_skip_file(name, sub.len == 0) { continue; }
            if !kp_safe(name) || name == "." || name == ".." { return kp_fail(err, "unsupported package filename"); }
            let rel = str(sub, name); let file = kp_join(root, rel); let kind = stat_kind(file, false);
            if kind == 2 { format(dirs, rel, "/"); dirs.push(0); continue; }
            var data: u8[>..] = [];
            if kind != 1 || !read_file(file, data) { return kp_fail(err, str("unreadable file or link in package: ", file)); }
            let header = str(rel.len, "#", rel, data.len, "#"); sh_sha256_add(st, header); sh_sha256_add(st, data);
            if copy_to.len > 0 { let dest = kp_join(copy_to, rel);
                if !fs_write_making_dirs(dest, data) { return kp_fail(err, str("cannot vendor ", file)); } }
        }
    }
    sh_sha256_finish(st, digest); return true;
}
fn kp_index(nodes: const KpNode[:], name: const u8[:]) -> i64 {
    for j in nodes.len { if nodes[j].name[..] == name { return j; } } return -1;
}
fn kp_git_url(s: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    if s.len == 0 || s[0] == '-' || contains(s, 32) || find(s, "::") >= 0 { return kp_fail(err, "invalid repository"); }
    if contains(s, 64) && !starts_with(s, "git@") { return kp_fail(err, "do not embed credentials or a ref in git"); }
    if find(s, "://") >= 0 && !starts_with(s, "https://") && !starts_with(s, "ssh://") && !starts_with(s, "file://") {
        return kp_fail(err, "unsupported git transport"); }
    let spec = str(s, "@HEAD"); var parsed: u8[>..] = [];
    if sh_pkg_parse_source(spec, "", parsed) != 2 { return kp_fail(err, "invalid Git source"); }
    let end = sh_find_byte(parsed, 0, 0); if end < 1 || end > 2047 { return kp_fail(err, "invalid Git URL length"); }
    out.append(parsed[..end]); return true;
}
fn kp_locked(lock: const u8[:], node: KpNode&, hash: u8[>..]&) -> bool {
    for row in split(lock, 10) {
        let cols = split(row, 9);
        if cols.len != 7 || cols[0] != "git" || cols[1] != node.name[..] || cols[2] != node.source[..] { continue; }
        if cols[3].len > 255 || cols[4].len != 40 || !sh_pkg_is_commit_hash(cols[4]) || cols[5].len != 64 || cols[6] != node.request[..] { return false; }
        for c in cols[5] { if ascii::hex_value(c) < 0 { return false; } }
        node.version = cols[3]; node.commit = cols[4]; hash.append(cols[5]); return true;
    }
    return false;
}
fn kp_refs(url: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    let args = str("git\0ls-remote\0--\0", url, "\0\0");
    let code, flags = fs_run_proc_capture(args, 60000, 16777216, out);
    if code != 0 || flags != 1 { return kp_fail(err, str("cannot enumerate Git refs for ", url)); }
    return true;
}
fn kp_select(d: KpDep&, node: KpNode&, refs: const u8[:], choice: KpChoice&, err: u8[>..]&) -> bool {
    var tags: KpTag[>..] = []; var branch = false;
    let want = str("refs/heads/", d.pin);
    for line in split(refs, 10) {
        let sha, ref, ok = split_once(line, 9);
        if !ok || sha.len != 40 || !sh_pkg_is_commit_hash(sha) { continue; }
        let is_tag = starts_with(ref, "refs/tags/");
        let peeled = ends_with(ref, "^{}"); let stop = if peeled { ref.len - 3 } else { ref.len };
        if d.pin.len > 0 {
            if ref == want[..] || (d.pin[..] == "HEAD" && ref == "HEAD") {
                if node.commit.len > 0 && !branch { return kp_fail(err, "ambiguous Git branch and tag"); }
                node.commit = sha; branch = true;
            } else if is_tag && stop > 10 && ref[10..stop] == d.pin[..] {
                if branch { return kp_fail(err, "ambiguous Git branch and tag"); }
                if peeled || node.commit.len == 0 { node.commit = sha; }
            }
            continue;
        }
        if !is_tag || stop <= 10 { continue; }
        let raw = ref[10..stop]; let v = if starts_with(raw, "v") { raw[1..] } else { raw };
        if v.len > 255 || !kp_accept(d.rule, v) { continue; }
        var j = 0; while j < tags.len && kp_compare(tags[j].version, v) > 0 { j += 1; }
        if j < tags.len && tags[j].version[..] == v {
            if tags[j].prefixed != starts_with(raw, "v") && tags[j].commit[..] != sha { return kp_fail(err, str("ambiguous release ", v)); }
            if peeled { tags[j].commit = sha; tags[j].peeled = true; }
            else if !tags[j].peeled && tags[j].commit[..] != sha { return kp_fail(err, str("ambiguous release ", v)); }
            continue;
        }
        tags.push(KpTag { .. }); var k = tags.len - 1;
        while k > j { tags[k] = tags[k - 1]; k -= 1; } tags[j] = KpTag { v, sha, peeled, starts_with(raw, "v") };
    }
    if d.pin.len > 0 { if node.commit.len == 40 { return true; } return kp_fail(err, str("missing Git ref ", d.pin)); }
    choice.count = tags.len;
    if choice.index >= tags.len { return kp_fail(err, str("no release of ", node.name, " satisfies ", d.rule)); }
    node.version = tags[choice.index].version; node.commit = tags[choice.index].commit; return true;
}

fn kp_may_query(mode: KpMode) -> bool { return !mode.offline && !mode.strict; }
fn kp_checkout(base: const u8[:], d: KpDep&, n: KpNode&, lock: const u8[:], mode: KpMode, choice: KpChoice&, err: u8[>..]&) -> bool {
    let request = kp_request_key(d); n.request = request[..];
    var hash = str("");
    let pinned = !mode.refresh && kp_locked(lock, n, hash);
    if !pinned {
        if !kp_may_query(mode) { return kp_fail(err, str("missing lock for ", d.name, "; run k lock")); }
        if d.pin.len == 40 && sh_pkg_is_commit_hash(d.pin) { n.commit = d.pin[..]; }
        else {
            var refs = str(""); if !kp_refs(n.source, refs, err) || !kp_select(d, n, refs, choice, err) { return false; }
        }
    }
    if d.pin.len == 40 && sh_pkg_is_commit_hash(d.pin) && n.commit[..] != d.pin[..] { return kp_fail(err, "lock does not match requested commit"); }
    var path = str("");
    let vendor = str(base, "/vendor/", n.name, "-", n.commit);
    if pinned && stat_kind(vendor, false) == 2 { path.append(vendor); }
    else {
        var root = str(""); var key = str(""); var rev = str("");
        if !sh_pkg_root(n.source, false, "", n.source, n.commit, n.name, if mode.offline { 2 } else { 0 }, root, err) { return false; }
        if !sh_pkg_checkout_revision(false, n.source, n.commit, root, key, rev, err) { return false; }
        fs_norm_path(root, path);
    }
    if path.len > 4095 { return kp_fail(err, "package path too long"); }
    n.path = path[..]; var digest = str("");
    if !kp_content(n.path, "", digest, err) { return false; }
    if pinned && hash[..] != digest[..] { return kp_fail(err, str("SHA-256 mismatch for ", n.name)); }
    n.digest = digest[..]; return true;
}
fn kp_cyclic(nodes: const KpNode[:], edges: const KpEdge[:]) -> bool {
    var degree: i64[>..] = []; var queue: i64[>..] = [];
    for j in nodes.len { degree.push(0); }
    for e in edges { degree[e.child] += 1; }
    for j in nodes.len { if degree[j] == 0 { queue.push(j); } }
    var at = 0; while at < queue.len { let id = queue[at]; at += 1;
        for e in edges { if e.parent == id { degree[e.child] -= 1; if degree[e.child] == 0 { queue.push(e.child); } } } }
    return queue.len != nodes.len;
}
fn kp_expose(nodes: KpNode[:], edges: const KpEdge[:], project: const u8[:], test: bool) {
    for j in nodes.len { nodes[j].visible = nodes[j].path[..] == project; }
    loop {
        var changed = false;
        for e in edges {
            if nodes[e.parent].visible && !nodes[e.child].visible && (!e.dev || (test && nodes[e.parent].path[..] == project)) {
                nodes[e.child].visible = true; changed = true;
            }
        }
        if !changed { break; }
    }
}
fn kp_root(path: const u8[:], nodes: KpNode[>..<]&, err: u8[>..]&) -> bool {
    var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = [];
    if !kp_read(path, m, deps, members, err) { return false; }
    if nodes.len > 0 && m.workspace { return kp_fail(err, "nested workspace"); }
    if nodes.len >= 4096 || path.len > 4095 || kp_index(nodes, m.name) >= 0 { return kp_fail(err, str("duplicate project or invalid path ", m.name)); }
    var n = KpNode { .. }; n.is_root = true; n.name = m.name; n.path = path; n.version = m.version[..];
    n.has_caps = m.has_caps; n.caps_mask = m.caps_mask;
    nodes.push(n); return true;
}
fn kp_same_source(local: bool, n: KpNode&, chosen: KpNode&) -> bool {
    if local { return chosen.commit.len == 0 && chosen.path[..] == n.path[..]; }
    return chosen.source[..] == n.source[..] && chosen.commit.len > 0;
}
fn kp_satisfies(d: KpDep&, chosen: KpNode&) -> bool {
    if d.rule.len > 0 { return kp_accept(d.rule, chosen.version); }
    let key = kp_request_key(d);
    return d.pin.len == 0 || key[..] == chosen.request[..] || d.pin[..] == chosen.commit[..];
}
fn kp_graph(base: const u8[:], lock: const u8[:], mode: KpMode, nodes: KpNode[>..<]&, edges: KpEdge[>..<]&,
            choices: KpChoice[>..<]&, err: u8[>..]&) -> bool {
    if !kp_root(base, nodes, err) { return false; }
    var at = 0;
    while at < nodes.len {
        let parent = nodes[at]; let path = parent.path[..]; let file = kp_join(path, "k.kcl");
        var deps: KpDep[>..] = []; var members: KpMember[>..] = []; var meta = KpMeta { .. };
        if parent.is_root && !file_exists(file) { return kp_fail(err, "missing workspace manifest"); }
        if file_exists(file) {
            if !kp_read(path, meta, deps, members, err) { return false; }
            if parent.is_root {
                if parent.name[..] != meta.name[..] || parent.version[..] != meta.version[..] { return kp_fail(err, "workspace changed"); }
                nodes[at].digest = meta.snapshot;
                nodes[at].has_caps = meta.has_caps;
                nodes[at].caps_mask = meta.caps_mask;
                for member in members {
                    let dir = kp_join(base, member.path); var canonical = str("");
                    if !realpath(dir, canonical) || !kp_path_eq(canonical[..], dir[..]) { return kp_fail(err, "missing or symlinked workspace member"); }
                    if !kp_root(dir, nodes, err) { return false; }
                }
            }
        }
        for idx in deps.len {
            var d = deps[idx]; if d.dev && !parent.is_root { continue; }
            var n = KpNode { .. }; n.name = d.name;
            var src = str("");
            if d.local {
                if parent.commit.len > 0 { return kp_fail(err, "remote packages cannot request local paths"); }
                let p = if fs_is_abs_path(d.source) { str(d.source) } else { kp_join(path, d.source) };
                if !realpath(p, src) || !is_dir(src) || src.len > 4095 { return kp_fail(err, str("missing directory for ", d.name, ": ", p)); }
                n.path = src[..]; var rel = str(""); fs_relative_to(src, base, rel);
                if rel.len > 2047 || !kp_safe(rel) { return kp_fail(err, "invalid local path"); }
                n.source = rel[..];
            } else {
                if !kp_git_url(d.source, src, err) { return false; }
                if parent.commit.len > 0 && starts_with(src, "file:") { return kp_fail(err, "remote packages cannot request local Git sources"); }
                n.source = src[..];
            }
            var id = kp_index(nodes, d.name);
            if id < 0 {
                id = nodes.len;
                if id >= 4096 { return kp_fail(err, "dependency graph exceeds 4096 nodes"); }
                while choices.len <= id { choices.push(KpChoice { .. }); }
                if !d.local {
                    if !kp_checkout(base, d, n, lock, mode, choices[id], err) { return false; }
                } else if !mode.lsp {
                    var digest = str(""); if !kp_content(n.path, "", digest, err) { return false; } n.digest = digest[..];
                }
                let manifest = kp_join(n.path, "k.kcl");
                if file_exists(manifest) {
                    var child = KpMeta { .. }; var nested: KpDep[>..] = []; var more: KpMember[>..] = [];
                    if !kp_read(n.path, child, nested, more, err) { return false; }
                    if n.version.len > 0 && n.version[..] != child.version[..] { return kp_fail(err, str("release tag disagrees with manifest of ", d.name)); }
                    n.version = child.version[..];
                    n.has_caps = child.has_caps;
                    n.caps_mask = child.caps_mask;
                }
                nodes.push(n);
            }
            var chosen = nodes[id];
            if !kp_same_source(d.local, n, chosen) {
                return kp_fail(err, str("source conflict: ", parent.name, " -> ", d.name)); }
            if !kp_satisfies(d, chosen) {
                return kp_fail(err, str("version conflict: ", parent.name, " -> ", d.name, " ", d.rule, d.pin, " vs ", chosen.version, " ", chosen.request)); }
            let entry = str(chosen.path, "/", d.name, ".k");
            if stat_kind(entry, false) != 1 { return kp_fail(err, str("missing package entry ", entry)); }
            edges.push(KpEdge { at, id, d.dev, if d.rule.len > 0 { d.rule } else { d.pin } });
        }
        at += 1;
    }
    if kp_cyclic(nodes, edges) { return kp_fail(err, "dependency cycle in k.kcl"); }
    return true;
}
fn kp_next(choices: KpChoice[>..<]&) -> bool {
    while choices.len > 0 {
        let i = choices.len - 1;
        if choices[i].index + 1 < choices[i].count { choices[i].index += 1; return true; }
        choices.pop();
    }
    return false;
}
fn kp_encode(base: const u8[:], nodes: const KpNode[:], edges: const KpEdge[:], out: u8[>..]&) {
    out.append("KLOCK\t1\n");
    for n in nodes {
        if n.is_root {
            var rel = str(""); if n.path[..] == base { rel.append("."); } else { fs_relative_to(n.path, base, rel); }
            format(out, "project\t", n.name, "\t", rel, "\t", n.version, "\t", n.digest, "\n");
        } else {
            format(out, if n.commit.len > 0 { "git" } else { "path" }, "\t", n.name, "\t", n.source, "\t", n.version, "\t", n.commit, "\t", n.digest, "\t", n.request, "\n");
        }
    }
    for e in edges { format(out, "edge\t", e.parent, "\t", e.child, "\t", if e.dev { "dev" } else { "run" }, "\t", e.rule, "\n"); }
    var sha = str(""); sh_sha256_hex(out, sha); format(out, "checksum\t", sha, "\n");
}
fn kp_intact(lock: const u8[:]) -> bool {
    if lock.len < 74 || !starts_with(lock, "KLOCK\t1\n") { return false; }
    var sha = str(""); sh_sha256_hex(lock[..lock.len - 74], sha);
    let suffix = str("checksum\t", sha, "\n"); return lock[lock.len - 74..] == suffix[..];
}

fn kp_guard(base: const u8[:], err: u8[>..]&) -> i64 {
    let state = kp_join(base, ".k-state");
    if !fs_make_dirs(state) || stat_kind(state, false) != 2 { err.append("cannot create .k-state"); return -1; }
    let path = kp_join(state, "project.guard");
    let id = klang_sh_host_lock_acquire(path, "waiting for project dependency writer", 0);
    if id < 0 { fs_read_host_err(err); } return id;
}
fn kp_can_publish(valid: bool, unchanged: bool, mode: KpMode) -> bool {
    return valid && unchanged && mode.write && !mode.strict;
}
fn kp_vendor(base: const u8[:], n: KpNode&, err: u8[>..]&) -> bool {
    let dir = kp_join(base, "vendor"); let dest = str(dir, "/", n.name, "-", n.commit);
    var sha = str("");
    if stat_kind(dest, false) == 2 {
        if !kp_content(dest, "", sha, err) { return false; }
        if sha[..] != n.digest[..] { return kp_fail(err, "vendor directory has different contents"); }
        return true;
    }
    var tmp = str("");
    if !fs_make_dirs(dir) || stat_kind(dir, false) != 2 || !fs_make_temp_dir_in(dir, "stage-", tmp) {
        return kp_fail(err, "cannot stage vendor directory"); }
    defer fs_remove_all(tmp);
    if !kp_content(n.path, tmp, sha, err) { return false; }
    if sha[..] != n.digest[..] || klang_sh_host_rename(tmp, dest) == 0 { return kp_fail(err, "cannot publish verified vendor tree"); }
    return true;
}
fn kp_resolve(project: const u8[:], mode: KpMode, nodes: KpNode[>..<]&, err: u8[>..]&) -> bool {
    var base = str(""); if !kp_workspace(project, base, err) { return false; }
    var guard_id = -1;
    if mode.write || mode.vendor {
        guard_id = kp_guard(base, err); if guard_id < 0 { return false; }
    }
    defer { if guard_id >= 0 { klang_sh_host_lock_release(guard_id); } }
    let path = kp_join(base, "k.lock"); var old = str("");
    let exists = stat_kind(path, false) != 0;
    if exists && (stat_kind(path, false) != 1 || !read_file(path, old) || !kp_intact(old)) {
        if mode.lsp { old.clear(); } else { return kp_fail(err, "invalid or unreadable k.lock"); } }
    if !exists && mode.strict { return kp_fail(err, "missing k.lock; run k lock"); }
    if mode.offline && mode.refresh { return kp_fail(err, "cannot refresh Git refs offline"); }
    var choices: KpChoice[>..<] = []; var edges: KpEdge[>..<] = [];
    var attempts = 0; var valid = false;
    loop {
        nodes.clear(); edges.clear(); err.clear();
        valid = kp_graph(base, old, mode, nodes, edges, choices, err); if valid { break; }
        attempts += 1;
        if attempts >= 4096 { return kp_fail(err, "; dependency search limit reached"); }
        if mode.strict || !kp_next(choices) { return false; }
    }
    if !mode.lsp {
        var next = str(""); kp_encode(base, nodes, edges, next);
        if (mode.strict || (!mode.write && exists)) && old[..] != next[..] {
            return kp_fail(err, "k.lock differs from project inputs; run k lock"); }
        if mode.write && old[..] != next[..] {
            // Re-read all roots after possible network waits before publishing.
            var unchanged = true;
            for n in nodes { if n.is_root {
                let manifest = kp_join(n.path, "k.kcl"); var text = str(""); var hash = str("");
                if !read_file(manifest, text) { return kp_fail(err, "workspace changed during resolution"); }
                sh_sha256_hex(text, hash); if hash[..] != n.digest[..] { unchanged = false; }
            } else {
                var hash = str(""); if !kp_content(n.path, "", hash, err) { return false; }
                if hash[..] != n.digest[..] { unchanged = false; }
            } }
            if !kp_can_publish(valid, unchanged, mode) { return kp_fail(err, "workspace changed during resolution"); }
            if !write_file_atomic(path, next) { return kp_fail(err, "cannot atomically replace k.lock"); }
        }
    }
    kp_expose(nodes, edges, project, mode.test);
    if mode.vendor { for j in nodes.len { if nodes[j].commit.len > 0 && !kp_vendor(base, nodes[j], err) { return false; } } }
    if mode.tree {
        for e in edges { let parent = nodes[e.parent]; let child = nodes[e.child];
            let msg = str(parent.name, " -> ", child.name, " ", child.version, " ", child.commit, if e.dev { " [dev]" } else { "" }, "\n");
            write_stdout(msg); }
    }
    return true;
}

// A branch or tag named 1.2.3 must never reuse a range selection for 1.2.3.
// Escape the prefix itself so a literal @1.2.3 remains a distinct ref.
fn kp_request_key(d: KpDep&) -> u8[>..] {
    if d.pin.len == 0 { return str(d.rule); }
    if d.pin[0] == '@' || kp_rule(d.pin) { return str("@", d.pin); }
    return str(d.pin);
}
