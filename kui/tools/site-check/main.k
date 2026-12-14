// Pure-K Static Website Integrity & 1:1 Fidelity Verifier (`kui-site-check`).
// Replaces scripts/check-site.py in 100% pure K.

import std;
import os;
import json;
import kui_catalog from "../catalog";
import kui_catalog.catalog;

fn str_contains(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if hay.len < needle.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        if hay[i..(i + needle.len)] == needle { return true; }
    }
    false
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    s[s.len - suf.len..s.len] == suf
}

fn starts_with(s: const u8[:], pre: const u8[:]) -> bool {
    if s.len < pre.len { return false; }
    s[0..pre.len] == pre
}

fn is_regular_file(path: const u8[:]) -> bool {
    if is_dir(path) { return false; }
    var probe: u8[>..] = [];
    read_file(path, probe)
}

fn check_nonempty_file(path: const u8[:]) -> i64 {
    if !is_regular_file(path) {
        write_stderr(str("error: missing required file: ", path, "\n"));
        exit(1);
    }
    var buf: u8[>..] = [];
    if !read_file(path, buf) || buf.len == 0 {
        write_stderr(str("error: empty or unreadable file: ", path, "\n"));
        exit(1);
    }
    buf.len
}

fn check_frames(dist: const u8[:], id: const u8[:]) {
    let variants: (const u8[:])[4] = [".light.json", ".dark.json", ".zh.light.json", ".zh.dark.json"];
    for suffix in variants {
        let _ = check_nonempty_file(kui_catalog::path_join(dist, str("stories/v/kui-k/frames/", id, suffix)));
    }
}

fn main() {
    let argv = args();
    let dist: const u8[:] = if argv.len > 1 { argv[1] } else { "website/dist" };
    if !is_dir(dist) {
        write_stderr(str("error: missing dist directory: ", dist, "\n"));
        exit(1);
    }

    let required: (const u8[:])[44] = [
        "index.html",
        "en/index.html",
        "docs/index.html",
        "en/docs/index.html",
        "docs/kstack/index.html",
        "en/docs/kstack/index.html",
        "docs/kfik/index.html",
        "en/docs/kfik/index.html",
        "docs/klang/index.html",
        "en/docs/klang/index.html",
        "docs/kstudio/index.html",
        "en/docs/kstudio/index.html",
        "docs/kwork/index.html",
        "en/docs/kwork/index.html",
        "docs/krun/index.html",
        "en/docs/krun/index.html",
        "docs/kui/index.html",
        "en/docs/kui/index.html",
        "kwork/index.html",
        "en/kwork/index.html",
        "kwork/download/index.html",
        "en/kwork/download/index.html",
        "kui/index.html",
        "en/kui/index.html",
        "kui/library/index.html",
        "en/kui/library/index.html",
        "kui/docs/index.html",
        "en/kui/docs/index.html",
        "kui/docs/installation/index.html",
        "en/kui/docs/installation/index.html",
        "kui/ai/index.html",
        "en/kui/ai/index.html",
        "llms.txt",
        "r/catalog.json",
        "r/_preview_hashes.json",
        "stories/v/kui-k/index.html",
        "stories/v/kui-k/preview.js",
        "stories/v/kui-k/fonts/KUIStorySans.ttf",
        "stories/v/kui-k/frames/gallery.light.json",
        "stories/v/kui-k/frames/gallery.dark.json",
        "stories/v/kui-k/frames/kense-gateway.light.json",
        "stories/v/kui-k/frames/kense-sandbox.light.json",
        "stories/v/kui-k/frames/kense-workbench.light.json",
        "stories/v/kui-k/frames/kense-klang.light.json",
    ];
    for rel in required {
        let _ = check_nonempty_file(kui_catalog::path_join(dist, rel));
    }

    // Check bundled CSS under assets/site-*.css
    let assets_dir = kui_catalog::path_join(dist, "assets");
    var listing: u8[>..] = [];
    var css_size: i64 = 0;
    if list_dir(assets_dir, listing) {
        var st: i64 = 0;
        for i in 0..listing.len {
            if listing[i] == '\n' {
                let name = listing[st..i];
                st = i + 1;
                if starts_with(name, "site-") && ends_with(name, ".css") {
                    css_size = check_nonempty_file(kui_catalog::path_join(assets_dir, name));
                }
            }
        }
    }
    if css_size < 150000 {
        write_stderr("error: missing or truncated bundled /assets/site-*.css\n");
        exit(1);
    }

    // Check client bundle + pure-K solids.bin under assets/client/<hash>/
    let client_root = kui_catalog::path_join(assets_dir, "client");
    var clist: u8[>..] = [];
    var found_boot = false;
    var solids_bytes: i64 = 0;
    if list_dir(client_root, clist) {
        var st: i64 = 0;
        for i in 0..clist.len {
            if clist[i] == '\n' {
                let hdir = clist[st..i];
                st = i + 1;
                if hdir.len == 0 { continue; }
                let boot_p = kui_catalog::path_join(kui_catalog::path_join(client_root, hdir), "boot.js");
                let sol_p = kui_catalog::path_join(kui_catalog::path_join(client_root, hdir), "solids.bin");
                if is_regular_file(boot_p) {
                    let _ = check_nonempty_file(boot_p);
                    found_boot = true;
                }
                if is_regular_file(sol_p) {
                    solids_bytes = check_nonempty_file(sol_p);
                }
            }
        }
    }
    if !found_boot {
        write_stderr("error: missing /assets/client/*/boot.js\n");
        exit(1);
    }
    if solids_bytes < 50000 {
        write_stderr("error: missing or truncated pure-K /assets/client/*/solids.bin\n");
        exit(1);
    }

    // Check SPA bundles under assets/pages/<stamp>/{zh,en}.json
    let pages_root = kui_catalog::path_join(assets_dir, "pages");
    var plist: u8[>..] = [];
    var spa_zh_count: i64 = 0;
    var spa_en_count: i64 = 0;
    if list_dir(pages_root, plist) {
        var st: i64 = 0;
        for i in 0..plist.len {
            if plist[i] == '\n' {
                let stamp = plist[st..i];
                st = i + 1;
                if stamp.len == 0 { continue; }
                let sdir = kui_catalog::path_join(pages_root, stamp);
                let zh_p = kui_catalog::path_join(sdir, "zh.json");
                let en_p = kui_catalog::path_join(sdir, "en.json");
                if is_regular_file(zh_p) && is_regular_file(en_p) {
                    var zh_raw: u8[>..] = [];
                    var en_raw: u8[>..] = [];
                    let _ = read_file(zh_p, zh_raw);
                    let _ = read_file(en_p, en_raw);
                    var zn: json::Node[>..] = [];
                    var zd: u8[>..] = [];
                    let zr, zerr = json::parse(zh_raw, zn, zd);
                    if zerr.len == 0 && zr {
                        var c .= zr.first;
                        while c { spa_zh_count += 1; c .= c.next; }
                    }
                    var en_nodes: json::Node[>..] = [];
                    var ed: u8[>..] = [];
                    let er, eerr = json::parse(en_raw, en_nodes, ed);
                    if eerr.len == 0 && er {
                        var c .= er.first;
                        while c { spa_en_count += 1; c .= c.next; }
                    }
                }
            }
        }
    }
    if spa_zh_count < 395 || spa_en_count < 395 {
        write_stderr(str("error: expected >= 395 SPA docs entries, got zh=", spa_zh_count, " en=", spa_en_count, "\n"));
        exit(1);
    }

    // Check r/catalog.json (397 entries) and r/_preview_hashes.json (>= 400 hashes)
    var cat_raw: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "r/catalog.json"), cat_raw);
    var cat_nodes: json::Node[>..] = [];
    var cat_dec: u8[>..] = [];
    let cat_root, cerr = json::parse(cat_raw, cat_nodes, cat_dec);
    if cerr.len > 0 || !cat_root {
        write_stderr("error: invalid r/catalog.json\n");
        exit(1);
    }
    var mobile_raw: u8[>..] = [];
    if !read_file(kui_catalog::path_join(dist, "stories/v/kui-k/frames/mobile.txt"), mobile_raw) {
        write_stderr("error: missing mobile preview manifest\n");
        exit(1);
    }
    let mobile_list = str("\n", mobile_raw, "\n");
    var mobile_count: i64 = 0;
    var cat_count: i64 = 0;
    var item .= cat_root.first;
    while item {
        cat_count += 1;
        let name_n .= json::member(item, "name");
        let cid, ok = json::as_string(name_n);
        if !ok || cid.len == 0 {
            write_stderr("error: catalog entry missing name\n");
            exit(1);
        }
        let _ = check_nonempty_file(kui_catalog::path_join(dist, str("r/", cid, ".json")));
        let _ = check_nonempty_file(kui_catalog::path_join(dist, str("md/", cid, ".md")));
        check_frames(dist, cid);
        if str_contains(mobile_list, str("\n", cid, "\n")) {
            check_frames(dist, str(cid, ".mobile"));
            mobile_count += 1;
        }
        if cid != "kui-foundation" {
            let _ = check_nonempty_file(kui_catalog::path_join(dist, str("kui/components/", cid, "/index.html")));
            let _ = check_nonempty_file(kui_catalog::path_join(dist, str("en/kui/components/", cid, "/index.html")));
        }
        item .= item.next;
    }
    if cat_count != 397 {
        write_stderr(str("error: expected 397 catalog items, found ", cat_count, "\n"));
        exit(1);
    }

    if mobile_count < 111 {
        write_stderr(str("error: expected at least 111 mobile previews, found ", mobile_count, "\n"));
        exit(1);
    }
    let showcases: (const u8[:])[5] = ["gallery", "kense-gateway", "kense-sandbox", "kense-workbench", "kense-klang"];
    for id in showcases { check_frames(dist, id); }
    var hash_raw: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "r/_preview_hashes.json"), hash_raw);
    var h_nodes: json::Node[>..] = [];
    var h_dec: u8[>..] = [];
    let h_root, herr = json::parse(hash_raw, h_nodes, h_dec);
    var hash_count: i64 = 0;
    if herr.len == 0 && h_root {
        var c .= h_root.first;
        while c { hash_count += 1; c .= c.next; }
    }
    if hash_count < 400 {
        write_stderr(str("error: expected >= 400 SHA-256 hashes, found ", hash_count, "\n"));
        exit(1);
    }

    // Content assertions
    var home_zh: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "index.html"), home_zh);
    if !str_contains(home_zh, "lang=\"zh-CN\"") || !str_contains(home_zh, "data-kense-solid") || !str_contains(home_zh, "kense-gateway") {
        write_stderr("error: index.html missing expected Kense home markers\n");
        exit(1);
    }

    var cover_zh: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "kui/index.html"), cover_zh);
    if !str_contains(cover_zh, "mission-control") || !str_contains(cover_zh, "glow-keyboard") {
        write_stderr("error: kui/index.html missing flagship story markers\n");
        exit(1);
    }
    if str_contains(cover_zh, "id=\"cover-guide\"") {
        write_stderr("error: kui/index.html should not include removed #cover-guide bot\n");
        exit(1);
    }
    var cover_en: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "en/kui/index.html"), cover_en);
    if str_contains(cover_en, "id=\"cover-guide\"") {
        write_stderr("error: en/kui/index.html should not include removed #cover-guide bot\n");
        exit(1);
    }

    var btn_zh: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "kui/components/button/index.html"), btn_zh);
    if !str_contains(btn_zh, "data-preview-mode=\"mobile\"") || !str_contains(btn_zh, "data-accent-value=\"blue\"") {
        write_stderr("error: kui/components/button/index.html missing expected preview controls\n");
        exit(1);
    }

    var btn_en: u8[>..] = [];
    let _ = read_file(kui_catalog::path_join(dist, "en/kui/components/button/index.html"), btn_en);
    if !str_contains(btn_en, "lang=\"en\"") || !str_contains(btn_en, "Button") {
        write_stderr("error: en/kui/components/button/index.html missing English markers\n");
        exit(1);
    }

    // Verify all 70 bilingual multi-page product documentation pages + 70 raw .md mirrors + Cmd+K indexes + docs/llms.txt
    let _ = check_nonempty_file(kui_catalog::path_join(dist, "docs/llms.txt"));
    let _ = check_nonempty_file(kui_catalog::path_join(dist, "assets/docs-search-zh.json"));
    let _ = check_nonempty_file(kui_catalog::path_join(dist, "assets/docs-search-en.json"));
    let pdocs: (const u8[:])[7] = ["kstack", "kfik", "klang", "kstudio", "kwork", "krun", "kui"];
    let pslugs: (const u8[:])[5] = ["overview", "quickstart", "architecture", "reference", "troubleshooting"];
    for pid in pdocs {
        for slug in pslugs {
            let rel_zh = if slug == "overview" { str("docs/", pid, "/index.html") } else { str("docs/", pid, "/", slug, "/index.html") };
            let rel_en = if slug == "overview" { str("en/docs/", pid, "/index.html") } else { str("en/docs/", pid, "/", slug, "/index.html") };
            let _ = check_nonempty_file(kui_catalog::path_join(dist, str("docs/", pid, "/", slug, ".md")));
            let _ = check_nonempty_file(kui_catalog::path_join(dist, str("en/docs/", pid, "/", slug, ".md")));
            var pd_zh: u8[>..] = [];
            let _ = read_file(kui_catalog::path_join(dist, rel_zh), pd_zh);
            if !str_contains(pd_zh, "class=\"kpd-shell\"") || !str_contains(pd_zh, "data-kpd-copy-menu") || !str_contains(pd_zh, "lang=\"zh-CN\"") {
                write_stderr(str("error: ", rel_zh, " missing editorial product doc markers\n"));
                exit(1);
            }
            var pd_en: u8[>..] = [];
            let _ = read_file(kui_catalog::path_join(dist, rel_en), pd_en);
            if !str_contains(pd_en, "class=\"kpd-shell\"") || !str_contains(pd_en, "data-kpd-copy-menu") || !str_contains(pd_en, "lang=\"en\"") {
                write_stderr(str("error: ", rel_en, " missing English product doc markers\n"));
                exit(1);
            }
        }
    }

    write_stdout(str(
        "ok: website/dist verified (pure-K) — 880 exact HTML pages (ZH root + EN /en/, incl. 70 multi-page product docs + 70 raw .md + Cmd+K search index), ",
        "bundled CSS (", css_size, " B), pure-K 3D solids.bin (", solids_bytes, " B), ",
        spa_zh_count, " SPA docs fragments, ", cat_count, " r/*.json, ",
        hash_count, " SHA-256 hashes, ", mobile_count, " mobile previews, bilingual fallback frames.\n"
    ));
}
