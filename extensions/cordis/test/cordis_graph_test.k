// Pure-K unit tests for `cordis_graph`: SHA-256, v1/v2 catalog loading,
// validation, symlink artifact deduplication, graph resolution, dependency
// chains, lock verification, and input change detection.

import std;
import os;
import cordis_graph from "../pkg";

fn check(cond: bool, msg: const u8[:]) {
    if !cond {
        write_stderr(str("FAIL: ", msg, "\n")[..]);
        exit(1);
    }
}

fn eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn test_sha256() {
    var h: u8[>..] = [];
    cordis_graph::sha256_hex("", h);
    check(eq(h[..], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"), "sha256 empty");

    h.clear();
    cordis_graph::sha256_hex("abc", h);
    check(eq(h[..], "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), "sha256 abc");

    h.clear();
    cordis_graph::sha256_hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", h);
    check(eq(h[..], "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"), "sha256 448-bit");

    let message = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu";
    var streaming = cordis_graph::Sha256State {};
    cordis_graph::sha256_add(streaming, message[..13]);
    cordis_graph::sha256_add(streaming, message[13..80]);
    cordis_graph::sha256_add(streaming, message[80..]);
    h.clear();
    cordis_graph::sha256_finish(streaming, h);
    check(eq(h[..], "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"), "sha256 split blocks");
}

fn test_path_and_json() {
    var out: u8[>..] = [];
    cordis_graph::normalize_forward("C:\\sdk\\.\\packages\\..\\bin", out);
    check(eq(out[..], "C:/sdk/bin"), "normalize drive path");
    out.clear();
    cordis_graph::normalize_forward("//server/share/child/../artifacts", out);
    check(eq(out[..], "//server/share/artifacts"), "normalize UNC path");
    out.clear();
    cordis_graph::json_quote(out, "é中🙂\n");
    check(eq(out[..], "\"é中🙂\\n\""), "quote valid UTF-8");
    out.clear();
    let controls: u8[3] = [8, 12, 1];
    cordis_graph::json_quote(out, controls);
    check(eq(out[..], "\"\\b\\f\\u0001\""), "quote control bytes");
    out.clear();
    let invalid: u8[9] = [0xc0, 0x80, 0xed, 0xa0, 0x80, 0xf4, 0x90, 0x80, 0x80];
    cordis_graph::json_quote(out, invalid);
    check(eq(out[..], "\"\\ufffd\\ufffd\\ufffd\\ufffd\\ufffd\\ufffd\\ufffd\\ufffd\\ufffd\""),
        "replace malformed UTF-8 bytes");
}

fn clean_dir(dir: const u8[:]) {
    var listing: u8[>..] = [];
    if list_dir(dir, listing) {
        var s: i64 = 0;
        for i in 0..listing.len {
            if listing[i] == '\n' {
                if i > s {
                    let p = str(dir, "/", listing[s..i]);
                    let _ = delete_file(p[..]);
                }
                s = i + 1;
            }
        }
    }
    let _ = delete_dir(dir);
}

fn main() {
    test_sha256();
    test_path_and_json();

    var td: u8[>..] = [];
    check(temp_dir(td), "temp_dir");
    let root = str(td[..], "/k-cordis-graph-test-", getpid());
    clean_dir(root[..]);
    check(make_dir(root[..]), "make_dir");
    defer clean_dir(root[..]);

    let lib_a = str(root[..], "/liba.bin");
    let lib_b = str(root[..], "/libb.bin");
    let lib_c = str(root[..], "/libc.bin");
    let inp_1 = str(root[..], "/input1.txt");
    check(write_file(lib_a[..], "artifact-a-payload"), "write lib_a");
    check(write_file(lib_b[..], "artifact-b-payload"), "write lib_b");
    check(write_file(lib_c[..], "artifact-c-payload"), "write lib_c");
    check(write_file(inp_1[..], "input-v1"), "write inp_1");

    var hfile: u8[>..] = [];
    check(cordis_graph::sha256_file(lib_a[..], hfile), "sha256_file lib_a");
    var hmem: u8[>..] = [];
    cordis_graph::sha256_hex("artifact-a-payload", hmem);
    check(eq(hfile[..], hmem[..]), "sha256_file == sha256_hex");

    var linked = cordis_graph::LinkedList {};
    cordis_graph::linked_add(linked, "builtin", "diagnostics", 1, lib_c[..]);

    // 1. v2 catalog with requires, capabilities, grants, inputs, lock, verify_inputs
    let m_v2 = str(root[..], "/v2.json");
    check(write_file(m_v2[..],
        "{\"version\":2,\"grants\":[\"net.read\",\"fs.read\"],\"selections\":{\"app\":\"app_a\",\"leaf\":\"leaf_a\"},\"providers\":{\"app_a\":{\"service\":\"app\",\"version\":2,\"library\":\"liba.bin\",\"capabilities\":[\"net.read\"],\"requires\":{\"leaf\":{\"minVersion\":1,\"maxVersion\":3}},\"inputs\":{\"cfg\":\"input1.txt\"}},\"leaf_a\":{\"service\":\"leaf\",\"version\":2,\"library\":\"libb.bin\",\"capabilities\":[\"fs.read\"]}}}"),
        "write m_v2");

    var cat = cordis_graph::Catalog {};
    var graph = cordis_graph::Graph {};
    var err = cordis_graph::GraphError {};
    check(cordis_graph::catalog_load(m_v2[..], linked, cat, err), str("load v2: ", err.msg[..])[..]);
    check(cordis_graph::catalog_resolve(cat, "app", "", graph, err), str("resolve v2: ", err.msg[..])[..]);
    check(graph.providers.len == 2, "2 resolved nodes");
    check(graph.activation_order.len == 2, "2 activation items");
    check(eq(cordis_graph::span_str(graph.pool[..], graph.activation_order[0]), "leaf"), "leaf activates first");
    check(eq(cordis_graph::span_str(graph.pool[..], graph.activation_order[1]), "app"), "app activates second");

    var chain = cordis_graph::StrList {};
    cordis_graph::graph_dependency_chain(graph, "leaf", chain);
    check(chain.items.len == 2, "chain len 2");
    check(eq(cordis_graph::strlist_get(chain, 0), "app=app_a"), "chain[0]");
    check(eq(cordis_graph::strlist_get(chain, 1), "leaf=leaf_a"), "chain[1]");

    var doc: u8[>..] = [];
    cordis_graph::graph_document(graph, doc);
    let lock_path = str(root[..], "/v2.lock");
    check(write_file(lock_path[..], doc[..]), "write lock");
    check(cordis_graph::graph_verify_lock(graph, lock_path[..], err), str("verify fresh lock: ", err.msg[..])[..]);
    check(cordis_graph::graph_verify_inputs(graph, err), str("verify inputs ok: ", err.msg[..])[..]);

    // Mutate input -> verify_inputs fails with changed_input
    check(write_file(inp_1[..], "input-v2-changed"), "mutate inp_1");
    check(!cordis_graph::graph_verify_inputs(graph, err), "changed input rejected");
    check(eq(err.code[..], "changed_input"), str("expected changed_input, got ", err.code[..])[..]);

    // Re-resolve after input change -> old lock is stale_lock
    var graph2 = cordis_graph::Graph {};
    check(cordis_graph::catalog_resolve(cat, "app", "", graph2, err), "resolve after input change");
    check(!eq(graph.identity[..], graph2.identity[..]), "identity changed");
    check(!cordis_graph::graph_verify_lock(graph2, lock_path[..], err), "stale lock rejected");
    check(eq(err.code[..], "stale_lock"), str("expected stale_lock, got ", err.code[..])[..]);
    check(contains(err.msg[..], "input cfg"), str("stale lock mentions input cfg: ", err.msg[..])[..]);

    // Unreadable lock
    check(!cordis_graph::graph_verify_lock(graph, str(root[..], "/missing.lock")[..], err), "missing lock");
    check(eq(err.code[..], "unreadable_lock"), "unreadable_lock");

    // Invalid lock (corrupted digest)
    let bad_lock = str(root[..], "/bad.lock");
    check(write_file(bad_lock[..], "{\"identity\":\"sha256:0000\",\"graph\":{\"version\":1,\"root\":\"app\"}}"), "write bad_lock");
    check(!cordis_graph::graph_verify_lock(graph, bad_lock[..], err), "bad lock");
    check(eq(err.code[..], "invalid_lock"), "invalid_lock");

    // 2. Duplicate field, unknown field, inverted version bounds, missing capability
    let m_dup = str(root[..], "/dup.json");
    check(write_file(m_dup[..], "{\"version\":1,\"version\":1,\"providers\":{}}"), "write m_dup");
    check(!cordis_graph::catalog_load(m_dup[..], linked, cat, err), "duplicate field rejected");
    check(eq(err.code[..], "invalid_manifest") && contains(err.msg[..], "duplicate field"), "dup msg");

    let m_unk = str(root[..], "/unk.json");
    check(write_file(m_unk[..], "{\"version\":2,\"providers\":{},\"extra\":1}"), "write m_unk");
    check(!cordis_graph::catalog_load(m_unk[..], linked, cat, err), "unknown field rejected");
    check(contains(err.msg[..], "unknown field"), "unk msg");

    let m_inv = str(root[..], "/inv.json");
    check(write_file(m_inv[..], "{\"version\":2,\"providers\":{\"a\":{\"service\":\"s\",\"version\":1,\"library\":\"liba.bin\",\"requires\":{\"b\":{\"minVersion\":5,\"maxVersion\":2}}}}}"), "write m_inv");
    check(!cordis_graph::catalog_load(m_inv[..], linked, cat, err), "inverted bounds rejected");
    check(contains(err.msg[..], "inverted version bounds"), "inv msg");

    let m_cap = str(root[..], "/cap.json");
    check(write_file(m_cap[..], "{\"version\":2,\"providers\":{\"a\":{\"service\":\"s\",\"version\":1,\"library\":\"liba.bin\",\"capabilities\":[\"secret\"]}}}"), "write m_cap");
    check(cordis_graph::catalog_load(m_cap[..], linked, cat, err), "load m_cap");
    check(!cordis_graph::catalog_resolve(cat, "s", "", graph, err), "missing cap rejected");
    check(eq(err.code[..], "missing_capability"), "missing_capability");

    // 3. Cycle, ambiguity, incompatible version, duplicate artifact path
    let m_cyc = str(root[..], "/cyc.json");
    check(write_file(m_cyc[..], "{\"version\":2,\"providers\":{\"a\":{\"service\":\"sa\",\"version\":1,\"library\":\"liba.bin\",\"requires\":{\"sb\":{}}},\"b\":{\"service\":\"sb\",\"version\":1,\"library\":\"libb.bin\",\"requires\":{\"sa\":{}}}}}"), "write m_cyc");
    check(cordis_graph::catalog_load(m_cyc[..], linked, cat, err), "load m_cyc");
    check(!cordis_graph::catalog_resolve(cat, "sa", "", graph, err), "cycle rejected");
    check(eq(err.code[..], "dependency_cycle"), "dependency_cycle");

    let m_amb = str(root[..], "/amb.json");
    check(write_file(m_amb[..], "{\"version\":2,\"providers\":{\"p1\":{\"service\":\"s\",\"version\":1,\"library\":\"liba.bin\"},\"p2\":{\"service\":\"s\",\"version\":1,\"library\":\"libb.bin\"}}}"), "write m_amb");
    check(cordis_graph::catalog_load(m_amb[..], linked, cat, err), "load m_amb");
    check(!cordis_graph::catalog_resolve(cat, "s", "", graph, err), "ambiguous rejected");
    check(eq(err.code[..], "ambiguous_provider") && err.candidates.len == 2, "ambiguous_provider");

    let m_ver = str(root[..], "/ver.json");
    check(write_file(m_ver[..], "{\"version\":2,\"providers\":{\"a\":{\"service\":\"sa\",\"version\":1,\"library\":\"liba.bin\",\"requires\":{\"sb\":{\"minVersion\":3}}},\"b\":{\"service\":\"sb\",\"version\":2,\"library\":\"libb.bin\"}}}"), "write m_ver");
    check(cordis_graph::catalog_load(m_ver[..], linked, cat, err), "load m_ver");
    check(!cordis_graph::catalog_resolve(cat, "sa", "", graph, err), "incompatible version rejected");
    check(eq(err.code[..], "incompatible_version"), "incompatible_version");

    let m_dupa = str(root[..], "/dupa.json");
    check(write_file(m_dupa[..], "{\"version\":2,\"providers\":{\"p1\":{\"service\":\"s1\",\"version\":1,\"library\":\"liba.bin\"},\"p2\":{\"service\":\"s2\",\"version\":1,\"library\":\"./liba.bin\"}}}"), "write m_dupa");
    check(!cordis_graph::catalog_load(m_dupa[..], linked, cat, err), "duplicate artifact rejected");
    check(contains(err.msg[..], "distinct"), "distinct artifact msg");

    // Symlink pointing to same artifact must be rejected in v2
    let sym_a = str(root[..], "/sym_liba.bin");
    if symlink(lib_a[..], sym_a[..]) {
        let m_sym = str(root[..], "/sym.json");
        check(write_file(m_sym[..], "{\"version\":2,\"providers\":{\"p1\":{\"service\":\"s1\",\"version\":1,\"library\":\"liba.bin\"},\"p2\":{\"service\":\"s2\",\"version\":1,\"library\":\"sym_liba.bin\"}}}"), "write m_sym");
        check(!cordis_graph::catalog_load(m_sym[..], linked, cat, err), "symlink duplicate artifact rejected");
        check(contains(err.msg[..], "distinct"), "symlink distinct msg");
    }

    write_stdout("cordis_graph_test: ALL PASS\n");
}
