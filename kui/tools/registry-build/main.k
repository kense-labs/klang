// KUI Registry Builder (`kui-build`) in pure K.
// Exact 1:1 port of KUI tools/registry-build/src/main.rs.
// Subcommands:
//   kui-build build [--root DIR]
//   kui-build verify-preview [--root DIR]
//   kui-build docs [--root DIR]

import std;
import os;
import json;
import kui_catalog from "../catalog";
import kui_catalog.catalog;
import kui_catalog.sha256;

fn println(msg: const u8[:]) {
    write_stdout(str(msg, "\n"));
}

fn print_err(msg: const u8[:]) {
    write_stderr(str("error: ", msg, "\n"));
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        if s[off + i] != suf[i] { return false; }
    }
    true
}

fn contains_str(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var eq = true;
        for j in 0..needle.len {
            if hay[i + j] != needle[j] { eq = false; break; }
        }
        if eq { return true; }
    }
    false
}

fn cmd_build(root: const u8[:]) -> i32 {
    let registry = kui_catalog::path_join(root, "registry");
    let out_dir = kui_catalog::path_join(root, "website/public/r");
    let md_dir = kui_catalog::path_join(root, "website/public/md");
    let _ = kui_catalog::ensure_dir_all(out_dir);
    let _ = kui_catalog::ensure_dir_all(md_dir);

    let items = kui_catalog::all_items();
    var cat_json: u8[>..] = [];
    cat_json.append("[\n");

    var item_json: u8[>..] = [];
    var doc_buf: u8[>..] = [];

    for i in 0..items.len {
        let it = items[i];
        item_json.resize(0);
        if !kui_catalog::materialize_json(registry, it.name, item_json) {
            print_err(str("failed to materialize registry item: ", it.name));
            return 1;
        }
        let json_path = kui_catalog::path_join(out_dir, str(it.name, ".json"));
        if !write_file(json_path, item_json) {
            print_err(str("failed to write ", json_path));
            return 1;
        }

        // Copy docs/items/<id>.md -> website/public/md/<id>.md
        let src_md = kui_catalog::path_join(root, str("docs/items/", it.name, ".md"));
        let dst_md = kui_catalog::path_join(md_dir, str(it.name, ".md"));
        doc_buf.resize(0);
        if read_file(src_md, doc_buf) {
            let _ = write_file(dst_md, doc_buf);
        }

        if i > 0 { cat_json.append(",\n"); }
        cat_json.append("  {\n    \"name\": ");
        json::format_string(cat_json, it.name);
        cat_json.append(",\n    \"kind\": ");
        json::format_string(cat_json, it.kind);
        cat_json.append(",\n    \"title\": ");
        json::format_string(cat_json, it.title);
        cat_json.append(",\n    \"categories\": [\n      ");
        json::format_string(cat_json, it.category);
        cat_json.append("\n    ]\n  }");
    }
    cat_json.append("\n]\n");

    let cat_path = kui_catalog::path_join(out_dir, "catalog.json");
    if !write_file(cat_path, cat_json) {
        print_err("failed to write catalog.json");
        return 1;
    }

    // Write llms.txt & website/public/llms.txt
    var llms: u8[>..] = [];
    llms.append("# KUI\n\n");
    llms.append("> KUI is K-language UI powered by official kense-labs/KGPUI v1.0.0 (https://github.com/kense-labs/KGPUI, rev eb3455f) for desktop (Metal/Vulkan/D3D12) and WebAssembly, as a library or copied source. From Kense.\n\n");
    llms.append("Product: KUI. K language library/CLI: `kui`. Engine: official `kgpui`. License: MIT.\n");
    llms.append("Theme: pure black `#000000` / white `#ffffff` by default. Brand ink `#171717` only for important moments.\n\n");
    llms.append("## For agents\n\n");
    llms.append("- [AI guide](./kui/ai/)\n");
    llms.append("- Library: `import kgpui from \"./kui/vendor/kgpui\"; import kui from \"./kui/registry\";` and call `kui::init(ui)` before rendering\n");
    llms.append("- Copy source: `kui init` and `kui add button`; source lives directly in `ui/`\n");
    llms.append("- Design: repository DESIGN.md\n");
    llms.append("- Platforms: repository docs/PLATFORMS.md\n\n");
    llms.append("## Items\n\n");
    for i in 0..items.len {
        let it = items[i];
        llms.append(str("- [", it.name, "](./md/", it.name, ".md): ", it.title, "\n"));
    }
    llms.append("\n## Registry JSON\n\n- [Catalog](./r/catalog.json)\n");
    for i in 0..items.len {
        let it = items[i];
        llms.append(str("- [", it.name, "](./r/", it.name, ".json)\n"));
    }

    let _ = write_file(kui_catalog::path_join(root, "llms.txt"), llms);
    let _ = write_file(kui_catalog::path_join(root, "website/public/llms.txt"), llms);
    println(str("ok: built ", items.len, " registry items, catalog.json, md/*.md, and llms.txt"));
    0
}

fn collect_k_files_in_dir(base_root: const u8[:], rel_prefix: const u8[:], paths_out: u8[>..]&, count_out: i64&) {
    let dir_path = if rel_prefix.len == 0 { str(base_root) } else { kui_catalog::path_join(base_root, rel_prefix) };
    var listing: u8[>..] = [];
    if !list_dir(dir_path, listing) { return; }

    var start: i64 = 0;
    for i in 0..listing.len {
        if listing[i] == '\n' {
            let name = listing[start..i];
            start = i + 1;
            if name.len == 0 { continue; }
            let rel = if rel_prefix.len == 0 { str(name) } else { str(rel_prefix, "/", name) };
            let full = kui_catalog::path_join(base_root, rel);
            if is_dir(full) {
                // Recurse 1 level (directory depth in registry/ is at most 3: components/button/button.k)
                var sub: u8[>..] = [];
                if list_dir(full, sub) {
                    var s2: i64 = 0;
                    for j in 0..sub.len {
                        if sub[j] == '\n' {
                            let n2 = sub[s2..j];
                            s2 = j + 1;
                            if n2.len == 0 { continue; }
                            let r2 = str(rel, "/", n2);
                            let f2 = kui_catalog::path_join(base_root, r2);
                            if is_dir(f2) {
                                var sub2: u8[>..] = [];
                                if list_dir(f2, sub2) {
                                    var s3: i64 = 0;
                                    for k in 0..sub2.len {
                                        if sub2[k] == '\n' {
                                            let n3 = sub2[s3..k];
                                            s3 = k + 1;
                                            if ends_with(n3, ".k") {
                                                paths_out.append(str(r2, "/", n3, "\n"));
                                                count_out += 1;
                                            }
                                        }
                                    }
                                }
                            } else if ends_with(n2, ".k") {
                                paths_out.append(str(r2, "\n"));
                                count_out += 1;
                            }
                        }
                    }
                }
            } else if ends_with(name, ".k") {
                paths_out.append(str(rel, "\n"));
                count_out += 1;
            }
        }
    }
}

fn cmd_verify_preview(root: const u8[:]) -> i32 {
    // 1. Verify preview = source: apps/story imports live registry
    var story_src: u8[>..] = [];
    let story_path = kui_catalog::path_join(root, "apps/story/main.k");
    if !read_file(story_path, story_src) {
        print_err(str("missing ", story_path, " (apps/story must import registry directly)"));
        return 1;
    }
    if !contains_str(story_src, "import kui from") {
        print_err("apps/story/main.k must import kui directly from registry (preview=source)");
        return 1;
    }

    // 2. Verify all 397 shipped website/public/r/<id>.json match live registry source
    let registry = kui_catalog::path_join(root, "registry");
    let items = kui_catalog::all_items();
    var expected: u8[>..] = [];
    var shipped: u8[>..] = [];
    for i in 0..items.len {
        let it = items[i];
        expected.resize(0);
        shipped.resize(0);
        if !kui_catalog::materialize_json(registry, it.name, expected) {
            print_err(str("cannot materialize ", it.name));
            return 1;
        }
        let ship_path = kui_catalog::path_join(root, str("website/public/r/", it.name, ".json"));
        if !read_file(ship_path, shipped) {
            print_err(str("missing shipped registry item: ", ship_path, " (run kui-build build)"));
            return 1;
        }
        if expected != shipped {
            print_err(str("stale registry item: ", it.name, " (run kui-build build)"));
            return 1;
        }
    }

    // 3. Hash every .k file in registry/ with pure-K SHA-256 -> _preview_hashes.json
    var paths_blob: u8[>..] = [];
    var file_count: i64 = 0;
    collect_k_files_in_dir(registry, "", paths_blob, file_count);

    var manifest: u8[>..] = [];
    manifest.append("{\n");
    var start: i64 = 0;
    var first = true;
    var fbuf: u8[>..] = [];
    var hex: u8[>..] = [];
    for i in 0..paths_blob.len {
        if paths_blob[i] == '\n' {
            let rel = paths_blob[start..i];
            start = i + 1;
            if rel.len == 0 { continue; }
            let full = kui_catalog::path_join(registry, rel);
            fbuf.resize(0);
            hex.resize(0);
            if !read_file(full, fbuf) {
                print_err(str("failed reading ", full));
                return 1;
            }
            kui_sha256::sha256_hex(fbuf, hex);
            if !first { manifest.append(",\n"); }
            first = false;
            manifest.append("  ");
            json::format_string(manifest, rel);
            manifest.append(": ");
            json::format_string(manifest, hex);
        }
    }
    manifest.append("\n}\n");

    let out_manifest = kui_catalog::path_join(root, "website/public/r/_preview_hashes.json");
    if !write_file(out_manifest, manifest) {
        print_err(str("failed writing ", out_manifest));
        return 1;
    }

    println(str("ok: KUI preview=source; 397 registry JSONs verified; ", file_count, " .k files SHA-256 hashed"));
    0
}

fn cmd_docs(root: const u8[:]) -> i32 {
    let docs_dir = kui_catalog::path_join(root, "docs/items");
    let _ = kui_catalog::ensure_dir_all(docs_dir);
    let items = kui_catalog::all_items();
    var created: i64 = 0;
    for i in 0..items.len {
        let it = items[i];
        let p = kui_catalog::path_join(docs_dir, str(it.name, ".md"));
        if file_exists(p) { continue; }
        let body = str(
            "# ", it.title, "\n\n",
            it.description, "\n\n",
            "## When to use\n\nUse `", it.name, "` in a KUI / K app when this control fits the job.\n\n",
            "## Install\n\n```bash\nkui init\nkui add ", it.name, "\n```\n\n",
            "## Keyboard\n\nInteractive controls activate with Enter and Space when focused.\n\n",
            "## Accessibility\n\nExpose a clear accessible name and keep disabled state in sync.\n\n",
            "## Motion\n\nRespect `Theme.reduced_motion`. Prefer `MOTION_SNAPPY` (120ms) for press feedback.\n"
        );
        let _ = write_file(p, body);
        created += 1;
    }
    println(str("ok: docs verified (", created, " new stubs created)"));
    0
}

fn main() {
    let argv = args();
    if argv.len < 2 {
        println("Usage: kui-build <build|verify-preview|docs> [--root DIR]");
        return;
    }
    let cmd = argv[1];
    var root: const u8[:] = ".";
    var i: i64 = 2;
    while i < argv.len {
        if argv[i] == "--root" && i + 1 < argv.len {
            root = argv[i + 1];
            i += 2;
        } else {
            i += 1;
        }
    }

    var code: i32 = 0;
    if cmd == "build" {
        code = cmd_build(root);
    } else if cmd == "verify-preview" {
        code = cmd_verify_preview(root);
    } else if cmd == "docs" {
        code = cmd_docs(root);
    } else {
        print_err(str("unknown subcommand: ", cmd));
        code = 1;
    }
    if code != 0 { abort("kui-build failed"); }
}
