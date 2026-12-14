// Generate the complete bilingual Kense, KWork, and KUI documentation site + SPA fragments in pure K.
// Exact 1:1 port of KUI website/site/src/main.rs.

import std;
import os;
import json;
import kgpui from "../../vendor/kgpui";
import kui from "../../registry";
import kui.html;
import kui_catalog from "../../tools/catalog";
import kui_catalog.catalog;
import kui_catalog.sha256;
import kui_web from "..";
import kui_web.syntax;
import .util;
import .controls;
import .brand_marks;
import .shell;
import .cover;
import .company;
import .product_docs;
import .kwork;
import .docs;
import .solids_mesh;

fn put_file(path: const u8[:], data: const u8[:]) {
    let parent = kui_catalog::parent_dir(path);
    let _ = kui_catalog::ensure_dir_all(parent);
    if !write_file(path, data) {
        abort(str("kui-site: failed writing ", path));
    }
}

fn copy_file_exact(src: const u8[:], dst: const u8[:]) {
    var buf: u8[>..] = [];
    if !read_file(src, buf) { return; }
    put_file(dst, buf);
}

fn copy_tree_depth(src: const u8[:], dst: const u8[:], depth: i32) {
    if depth <= 0 || !is_dir(src) { return; }
    let _ = kui_catalog::ensure_dir_all(dst);
    var listing: u8[>..] = [];
    if !list_dir(src, listing) { return; }
    var start: i64 = 0;
    for i in 0..listing.len {
        if listing[i] == '\n' {
            let name = listing[start..i];
            start = i + 1;
            if name.len == 0 { continue; }
            let sf = kui_catalog::path_join(src, name);
            let df = kui_catalog::path_join(dst, name);
            if is_dir(sf) {
                if depth > 1 {
                    var sub: u8[>..] = [];
                    if list_dir(sf, sub) {
                        let _ = kui_catalog::ensure_dir_all(df);
                        var s2: i64 = 0;
                        for j in 0..sub.len {
                            if sub[j] == '\n' {
                                let n2 = sub[s2..j];
                                s2 = j + 1;
                                if n2.len == 0 { continue; }
                                let sf2 = kui_catalog::path_join(sf, n2);
                                let df2 = kui_catalog::path_join(df, n2);
                                if is_dir(sf2) {
                                    var sub2: u8[>..] = [];
                                    if list_dir(sf2, sub2) {
                                        let _ = kui_catalog::ensure_dir_all(df2);
                                        var s3: i64 = 0;
                                        for k in 0..sub2.len {
                                            if sub2[k] == '\n' {
                                                let n3 = sub2[s3..k];
                                                s3 = k + 1;
                                                if n3.len == 0 { continue; }
                                                let sf3 = kui_catalog::path_join(sf2, n3);
                                                let df3 = kui_catalog::path_join(df2, n3);
                                                if !is_dir(sf3) { copy_file_exact(sf3, df3); }
                                            }
                                        }
                                    }
                                } else {
                                    copy_file_exact(sf2, df2);
                                }
                            }
                        }
                    }
                }
            } else {
                copy_file_exact(sf, df);
            }
        }
    }
}

fn decorate_page(html_in: const u8[:], en: bool, stamp: const u8[:], includes: const u8[:]) -> u8[>..] {
    let tools = str(
        "<div id=\"site-copy-status\" role=\"status\" aria-live=\"polite\"></div><dialog id=\"site-manual-copy\" aria-labelledby=\"copy-help\"><h2 id=\"copy-help\">",
        kui_site::tr(en, "Copy selected text", "复制选中的文字"),
        "</h2><p>",
        kui_site::tr(en, "Clipboard access is unavailable. Copy the selected text below.", "浏览器无法写入剪贴板，请手动复制下方选中的文字。"),
        "</p><textarea readonly aria-labelledby=\"copy-help\"></textarea>",
        kui_site::ctrl_button("data-close-copy", kui_site::tr(en, "Done", "完成")),
        "</dialog>"
    );
    let h1 = kui_site::replace_once(html_in, "<!--site-assets-->", includes);
    let h2 = kui_site::replace_once(h1, "</head>", str("<meta name=\"kui-pages\" content=\"", stamp, "\"></head>"));
    kui_site::replace_once(h2, "</body>", str(tools, "</body>"))
}

fn sha256_prefix16(data: const u8[:]) -> u8[>..] {
    var hex: u8[>..] = [];
    kui_sha256::sha256_hex(data, hex);
    str(hex[0..16])
}

fn write_route_page(
    base: const u8[:],
    route_path: const u8[:],
    body: const u8[:],
    title: const u8[:],
    desc: const u8[:],
    en: bool,
    kind: kui_site::SiteKind,
    appearance_js: const u8[:],
    stamp: const u8[:],
    page_includes: const u8[:],
) {
    let origin = if en { "https://kense-labs.github.io/en/" } else { "https://kense-labs.github.io/" };
    let canonical = if route_path.len == 0 { str(origin) } else { str(origin, route_path, "/") };
    let wrapped = kui_site::shell_wrap(body, title, desc, canonical, en, kind, appearance_js);
    let final_html = decorate_page(wrapped, en, stamp, page_includes);
    let out_dir = if route_path.len == 0 { str(base) } else { kui_catalog::path_join(base, route_path) };
    put_file(kui_catalog::path_join(out_dir, "index.html"), final_html);
}

fn main() {
    let argv = args();
    var root: const u8[:] = ".";
    var i: i64 = 1;
    while i < argv.len {
        if argv[i] == "--root" && i + 1 < argv.len {
            root = argv[i + 1];
            i += 2;
        } else {
            i += 1;
        }
    }

    let site_root = kui_catalog::path_join(root, "website/site");
    let public_root = kui_catalog::path_join(root, "website/public");
    let client_root = kui_catalog::path_join(root, "website/client");
    let out = kui_catalog::path_join(root, "website/dist");
    let assets = kui_catalog::path_join(out, "assets");
    let _ = kui_catalog::ensure_dir_all(out);
    let _ = kui_catalog::ensure_dir_all(assets);

    // 1. Copy public/ tree (assets, favicon, robots, llms.txt, r/, md/, preview/, stories/)
    copy_tree_depth(public_root, out, 3);
    // Also place live KUI story host under /stories/v/kui-k/ matching exact KUI URL contract!
    let rev: const u8[:] = "kui-k";
    let story_dir = kui_catalog::path_join(out, str("stories/v/", rev));
    let _ = kui_catalog::ensure_dir_all(story_dir);
    let web_root = kui_catalog::path_join(root, "apps/web/www");
    copy_tree_depth(web_root, story_dir, 2);
    // Legacy /preview/ embeds must use the same code, fonts and frames.
    let entry = kui_site::read_text(kui_catalog::path_join(web_root, "index.html"));
    let legacy = kui_site::replace_all(entry, "<head>", str("<head><base href=\"/stories/v/", rev, "/\">"));
    put_file(kui_catalog::path_join(out, "preview/index.html"), legacy);

    // 2. Generate pure-K binary 3D solids pack (`solids.bin`) & emit client host under /assets/client/<hash>/
    var solids_bin: u8[>..] = [];
    kui_site::export_solids_bin(solids_bin);

    let client_files: (const u8[:])[6] = [
        "site.js",
        "solids.js",
        "company_fx.js",
        "kwork_fx.js",
        "cover_fx.js",
        "intro_nav.js",
    ];
    var client_concat: u8[>..] = [];
    client_concat.append(solids_bin);
    for jf in client_files {
        client_concat.append(kui_site::read_text(kui_catalog::path_join(client_root, jf)));
    }
    let client_hash = sha256_prefix16(client_concat);
    let client_dir = kui_catalog::path_join(assets, str("client/", client_hash));
    put_file(kui_catalog::path_join(client_dir, "solids.bin"), solids_bin);
    for jf in client_files {
        let content = kui_site::read_text(kui_catalog::path_join(client_root, jf));
        put_file(kui_catalog::path_join(client_dir, jf), content);
    }
    put_file(
        kui_catalog::path_join(client_dir, "boot.js"),
        "import init from './site.js';\ninit();\n"
    );

    // 3. Concatenate ALL 7 KUI & Kense CSS files -> /assets/site-<hash>.css
    var css: u8[>..] = [];
    let css_files: (const u8[:])[7] = [
        "assets/controls.css",
        "shell/shell.css",
        "docs/docs.css",
        "cover/cover.css",
        "company/company.css",
        "company/product_docs.css",
        "kwork/kwork.css",
    ];
    for cf in css_files {
        if css.len > 0 { css.push('\n'); }
        css.append(kui_site::read_text(kui_catalog::path_join(site_root, cf)));
    }
    let css_hash = sha256_prefix16(css);
    let css_file = str("site-", css_hash, ".css");
    put_file(kui_catalog::path_join(assets, css_file), css);

    let appearance_js = kui_site::read_text(kui_catalog::path_join(site_root, "shell/appearance.js"));
    let includes = str(
        "<link rel=\"stylesheet\" href=\"/assets/", css_file,
        "\"><link rel=\"modulepreload\" href=\"/assets/client/", client_hash,
        "/site.js\"><script type=\"module\" src=\"/assets/client/", client_hash, "/boot.js\"></script>"
    );

    // 4. Load all 36 localized component documentation JSONs + labels.json
    var db = kui_site::DocsDb { .. };
    kui_site::load_docs_db(site_root, db);

    // 5. Build SPA JSON fragments for both ZH & EN and compute deterministic stamp
    var stamp_seed: u8[>..] = [];
    stamp_seed.append(rev);
    stamp_seed.append(client_hash);
    stamp_seed.append(css_hash);
    let stamp = sha256_prefix16(stamp_seed);
    let gpui_base = str("/stories/v/", rev);

    let locales: bool[2] = [false, true];
    var total_pages: i64 = 0;
    var docs_llms_md: u8[>..] = [];
    docs_llms_md.append("# Kense Product Documentation Index\n\n> Complete bilingual documentation for KStack, Kfik, K Language, KStudio, KWork, KRun, and KUI.\n> Each page is available as clean Markdown at the URLs below (English mirror under `/en/docs/...`).\n");

    for en in locales {
        let lang = if en { "en" } else { "zh" };
        let base = if en { kui_catalog::path_join(out, "en") } else { str(out) };
        let _ = kui_catalog::ensure_dir_all(base);

        // Build per-component SPA JSON fragments + combined bundle /assets/pages/<stamp>/<lang>.json
        var bundle: u8[>..] = [];
        bundle.push('{');
        var frag: u8[>..] = [];
        for idx in 0..db.entries.len {
            let cid = kui_site::db_str(db, db.entries[idx].id);
            let art = kui_site::docs_article(db, cid, en, rev);
            frag.resize(0);
            frag.append("{\"id\":");
            json::format_string(frag, cid);
            frag.append(",\"lang\":");
            json::format_string(frag, lang);
            frag.append(",\"title\":");
            json::format_string(frag, kui_site::docs_title(db, cid, en));
            frag.append(",\"description\":");
            json::format_string(frag, kui_site::docs_description(db, cid, en));
            frag.append(",\"html\":");
            json::format_string(frag, art);
            frag.push('}');
            put_file(kui_catalog::path_join(assets, str("pages/", stamp, "/", lang, "/", cid, ".json")), frag);
            if idx > 0 { bundle.push(','); }
            json::format_string(bundle, cid);
            bundle.push(':');
            json::format_string(bundle, frag);
        }
        bundle.push('}');
        put_file(kui_catalog::path_join(assets, str("pages/", stamp, "/", lang, ".json")), bundle);

        let docs_includes = str(
            includes,
            "<link rel=\"preload\" as=\"fetch\" crossorigin=\"anonymous\" href=\"/assets/pages/", stamp, "/", lang, ".json\">"
        );

        // Company homepage (/ and /en/)
        write_route_page(
            base, "", kui_site::company_page(site_root, en, gpui_base),
            "Kense",
            kui_site::tr(en,
                "Kense builds K, KStack, Kfik, KRun, KStudio, KWork, and KUI: a self-hosted memory-safe systems language, GPU scheduling, AI gateway, hardware microVM sandbox, native K IDE, coding-agent desktop, and cross-platform KGPUI interfaces.",
                "Kense 开发 K 语言、KStack、Kfik、KRun、KStudio、KWork 与 KUI：涵盖自举系统编程语言、异构 GPU 调度、AI 流量网关、硬件微虚拟机沙箱、原生代码编辑器、桌面 Agent 工作台及跨端 KGPUI 组件库。"
            ),
            en, kui_site::SiteKind.Company, appearance_js, stamp, includes
        );
        total_pages += 1;

        // Company docs hub (/docs/ and /en/docs/)
        write_route_page(
            base, "docs", kui_site::company_docs_hub(site_root, en),
            kui_site::tr(en, "Docs · Kense", "文档 · Kense"),
            kui_site::tr(en,
                "Product documentation for KStack, KStudio, KWork, KUI, K, KRun, and Kfik.",
                "Kense 产品文档中心：KStack、KStudio、KWork、KUI、K 语言、KRun 与 Kfik 功能说明与文档入口。"
            ),
            en, kui_site::SiteKind.Company, appearance_js, stamp, includes
        );
        total_pages += 1;

        // Multi-page editorial documentation books for all 7 products (HTML + raw .md + Cmd+K index)
        let product_doc_ids: (const u8[:])[7] = ["kstack", "kfik", "klang", "kstudio", "kwork", "krun", "kui"];
        var search_json: u8[>..] = [];
        search_json.push('[');
        var search_count: i64 = 0;
        for pi in 0..product_doc_ids.len {
            let pid = product_doc_ids[pi];
            total_pages += kui_site::emit_product_book(
                site_root, base, pid, en, appearance_js, stamp, includes,
                search_json, search_count, docs_llms_md
            );
        }
        search_json.push(']');
        put_file(kui_catalog::path_join(assets, str("docs-search-", lang, ".json")), search_json);

        // KWork product & download (/kwork/, /kwork/download/)
        write_route_page(
            base, "kwork", kui_site::kwork_page(site_root, en, gpui_base),
            kui_site::tr(en, "KWork — The native desktop for coding agents", "KWork — 面向编程智能体的原生桌面工作台"),
            kui_site::tr(en,
                "KWork is a native desktop workbench for coding agents with BYO CLI subscriptions, side-by-side Git diffs, offline Whisper voice dictation, and embedded Office editors.",
                "KWork 是基于 KUI 构建的原生编程智能体桌面工作台，支持复用现有订阅、同屏 Git Diff 审查、离线 Whisper 语音听写与内嵌原生 Office 套件。"
            ),
            en, kui_site::SiteKind.Kwork, appearance_js, stamp, includes
        );
        total_pages += 1;

        write_route_page(
            base, "kwork/download", kui_site::kwork_download_page(site_root, en),
            kui_site::tr(en, "Download KWork · macOS & CLI", "下载 KWork · macOS 与命令行"),
            kui_site::tr(en,
                "Download KWork native desktop installer for macOS or install the Kar CLI.",
                "下载 KWork macOS 原生桌面安装包，或安装 Kar 命令行工具。"
            ),
            en, kui_site::SiteKind.Kwork, appearance_js, stamp, includes
        );
        total_pages += 1;

        // KUI Cover (/kui/ and /en/kui/)
        write_route_page(
            base, "kui", kui_site::cover_page(site_root, en, rev),
            "KUI",
            kui_site::tr(en,
                "Build native and web interfaces with the KUI component library in K.",
                "用 KUI 的 K 语言原生组件构建桌面和 Web 界面。"
            ),
            en, kui_site::SiteKind.Kui, appearance_js, stamp, includes
        );
        total_pages += 1;

        // KUI guide routes (library, docs, installation, ai)
        let guide_routes: (const u8[:])[4] = ["kui/library", "kui/docs", "kui/docs/installation", "kui/ai"];
        let guide_secs: (const u8[:])[4] = ["library", "docs", "installation", "ai"];
        for gi in 0..4 {
            let sec = guide_secs[gi];
            write_route_page(
                base, guide_routes[gi], kui_site::docs_page(db, sec, en, rev),
                kui_site::docs_title(db, sec, en),
                kui_site::docs_description(db, sec, en),
                en, kui_site::SiteKind.Kui, appearance_js, stamp, docs_includes
            );
            total_pages += 1;
        }

        // All 396 component reference pages
        for idx in 0..db.entries.len {
            let cid = kui_site::db_str(db, db.entries[idx].id);
            write_route_page(
                base, str("kui/components/", cid), kui_site::docs_page(db, cid, en, rev),
                kui_site::docs_title(db, cid, en),
                kui_site::docs_description(db, cid, en),
                en, kui_site::SiteKind.Kui, appearance_js, stamp, docs_includes
            );
            total_pages += 1;
        }

        // Legacy & convenience redirects
        let prefix = if en { "/en" } else { "" };
        let redir_from: (const u8[:])[6] = ["docs/installation", "library", "components", "kui/components", "components/button", "ai"];
        let redir_to: (const u8[:])[6] = ["kui/docs/installation", "kui/library", "kui/library", "kui/library", "kui/components/button", "kui/ai"];
        for ri in 0..6 {
            let href = str(prefix, "/", redir_to[ri], "/");
            let rhtml = str("<!doctype html><meta charset=utf-8><meta http-equiv=refresh content=\"0;url=", href, "\"><link rel=canonical href=\"", href, "\"><a href=\"", href, "\">KUI</a>");
            put_file(kui_catalog::path_join(base, str(redir_from[ri], "/index.html")), rhtml);
        }
    }

    // Convenience /zh/ redirect to / (since root / is Chinese, matching exact KUI-ref!)
    put_file(
        kui_catalog::path_join(out, "zh/index.html"),
        "<!doctype html><meta charset=utf-8><meta http-equiv=refresh content=\"0;url=/\"><link rel=canonical href=\"/\"><a href=\"/\">Kense</a>"
    );
    put_file(kui_catalog::path_join(out, "docs/llms.txt"), docs_llms_md);
    put_file(kui_catalog::path_join(out, ".nojekyll"), "");
    put_file(kui_catalog::path_join(out, "site-release.txt"), stamp);

    write_stdout(str("ok: generated exact 1:1 Kense + KWork + KUI bilingual site (", total_pages, " pages, ", db.entries.len, " docs entries, css=", css_file, ")\n"));
}
