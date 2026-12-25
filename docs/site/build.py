#!/usr/bin/env python3
"""Build the fully bilingual (EN / 简体中文) K documentation site in KUI style.

The site keeps the repository's layout for English docs (`README.md` ->
`index.html`, `docs/*.md` -> `docs/*.html`, `bench/*.md` -> `bench/*.html`)
and publishes full 1:1 Simplified Chinese mirrors under `README.zh-CN.html` and
`docs/zh/**/*.html` plus `docs/diagrams/svg/zh/*.svg`.

    python docs/site/build.py --out build/site --check
"""
import argparse
import base64
import glob
import hashlib
import html
import os
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from urllib.parse import quote, unquote

SITE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(SITE))
if SITE not in sys.path:
    sys.path.insert(0, SITE)
from kui_shell import render_actions
from landing import (
    render_guide_bot,
    render_landing,
    render_landing_footer,
    render_spec_close,
    render_spec_open,
)
from asm_explorer import render_asm_drawer, select_page_verified
from byte_by_byte import render_byte_by_byte

# Markdown pages, as (source relative to the repository, output page).
PAGES = []
PAGES.append(("README.md", "index.html"))
PAGES.append(("README.zh-CN.md", "README.zh-CN.html"))
PAGES.append(("CHANGELOG.md", "CHANGELOG.html"))
PAGES.append(("docs/index.md", "docs/index.html"))
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "*.md"))):
    name = os.path.basename(src)
    if name != "index.md":
        PAGES.append(("docs/" + name, "docs/" + name[:-3] + ".html"))
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "zh", "*.md"))):
    name = os.path.basename(src)
    PAGES.append(("docs/zh/" + name, "docs/zh/" + name[:-3] + ".html"))
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "zh", "design", "*.md"))):
    name = os.path.basename(src)
    PAGES.append(("docs/zh/design/" + name, "docs/zh/design/" + name[:-3] + ".html"))
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "zh", "bench", "*.md"))):
    name = os.path.basename(src)
    PAGES.append(("docs/zh/bench/" + name, "docs/zh/bench/" + name[:-3] + ".html"))
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "design", "*.md"))):
    name = os.path.basename(src)
    PAGES.append(("docs/design/" + name, "docs/design/" + name[:-3] + ".html"))
PAGES.append(("docs/site/README.md", "docs/site/index.html"))
PAGES.append(("samples/README.md", "samples/index.html"))
for src in sorted(glob.glob(os.path.join(ROOT, "bench", "*.md"))):
    name = os.path.basename(src)
    PAGES.append(("bench/" + name, "bench/" + name[:-3] + ".html"))
PAGES.append(("vscode/README.md", "vscode/index.html"))
PAGES.append(("test/k_in_k/README.md", "test/k_in_k/index.html"))

# Source files shown as highlighted pages, and files copied as they are.
SOURCES = sorted(os.path.relpath(p, ROOT).replace(os.sep, "/")
                 for p in glob.glob(os.path.join(ROOT, "samples", "*.k")))
SOURCES.append("LICENSE")
COPIES = sorted(os.path.relpath(p, ROOT).replace(os.sep, "/")
                for pat in ("*.png", "*.svg", "*.ico")
                for p in glob.glob(os.path.join(ROOT, "docs", "logo", pat)))
for pattern in ("*.png", "svg/*.svg", "svg/zh/*.svg"):
    COPIES += sorted(os.path.relpath(p, ROOT).replace(os.sep, "/")
                     for p in glob.glob(os.path.join(ROOT, "docs", "diagrams", pattern)))
COPIES.extend(("LICENSE-APACHE", "NOTICE", "vscode/klang-language.vsix"))
COPIES += sorted(os.path.relpath(p, ROOT).replace(os.sep, "/")
                 for p in glob.glob(os.path.join(ROOT, "bench", "*.json")))

ASSET_ARGS = []
PLAYGROUND_VER = "1"
BBB_VER = "1"
SCROLLY_VER = "1"
PLAYGROUND_PAGES = {
    "docs/tutorial.html",
    "docs/zh/tutorial.html",
    "docs/cookbook.html",
    "docs/zh/cookbook.html",
    "docs/effective_k.html",
    "docs/zh/effective_k.html",
}
SCROLLY_PAGES = set(PLAYGROUND_PAGES) | {
    "docs/K for C++ and Rust Programmers Translating Common Patterns.html",
    "docs/zh/cpp_rust_guide.html",
}

# Full 1:1 EN <-> ZH document pairs across the entire site
EN_TO_ZH = {
    "index.html": "README.zh-CN.html",
    "docs/index.html": "docs/zh/index.html",
    "docs/K for C++ and Rust Programmers Translating Common Patterns.html": "docs/zh/cpp_rust_guide.html",
    "docs/byte_by_byte.html": "docs/zh/byte_by_byte.html",
    "samples/index.html": "docs/zh/samples.html",
    "vscode/index.html": "docs/zh/vscode.html",
    "test/k_in_k/index.html": "docs/zh/k_in_k.html",
    "docs/site/index.html": "docs/zh/site.html",
}
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "*.md"))):
    stem = os.path.basename(src)[:-3]
    if stem not in ("index", "K for C++ and Rust Programmers Translating Common Patterns"):
        if os.path.exists(os.path.join(ROOT, "docs", "zh", stem + ".md")):
            EN_TO_ZH[f"docs/{stem}.html"] = f"docs/zh/{stem}.html"
for src in sorted(glob.glob(os.path.join(ROOT, "docs", "design", "*.md"))):
    stem = os.path.basename(src)[:-3]
    if os.path.exists(os.path.join(ROOT, "docs", "zh", "design", stem + ".md")):
        EN_TO_ZH[f"docs/design/{stem}.html"] = f"docs/zh/design/{stem}.html"
for src in sorted(glob.glob(os.path.join(ROOT, "bench", "*.md"))):
    stem = os.path.basename(src)[:-3]
    if os.path.exists(os.path.join(ROOT, "docs", "zh", "bench", stem + ".md")):
        EN_TO_ZH[f"bench/{stem}.html"] = f"docs/zh/bench/{stem}.html"

ZH_TO_EN = {v: k for k, v in EN_TO_ZH.items()}
ZH_TO_EN["docs/zh/quickstart.html"] = "docs/tutorial.html"


def is_zh_page(out_url):
    return out_url == "README.zh-CN.html" or out_url.startswith("docs/zh/")


def title_of(md_text, fallback):
    for line in md_text.split("\n"):
        m = re.match(r"^#\s+(.*)", line)
        if m:
            t = re.sub(r"`", "", m.group(1)).strip()
            return t
    return fallback


def url_quote_rel(rel_path):
    return "/".join(quote(seg, safe="-._~()") for seg in rel_path.split("/"))


def label_pair(en_url, page_titles):
    """Return (en_label, zh_label, en_only_flag) using real headings."""
    zh_url = EN_TO_ZH.get(en_url)
    custom = {
        "index.html": ("Overview", "项目概览"),
        "docs/index.html": ("Documentation Home", "文档总览"),
        "docs/diagrams.html": ("Architecture & Diagrams", "架构与原理图解"),
        "docs/architecture.html": ("K Architecture", "K 语言架构设计"),
        "docs/roadmap.html": ("Roadmap", "发展路线图"),
        "docs/tutorial.html": ("Tutorial", "零基础入门教程"),
        "docs/cookbook.html": ("Production Cookbook", "生产实战手册"),
        "docs/effective_k.html": ("Effective K", "惯用 K 最佳实践"),
        "docs/formal_verification.html": ("Formal Verification", "原生数学形式化验证"),
        "docs/SOUNDNESS_RECORD.html": ("Soundness Record", "声音性证明台账"),
        "docs/reference.html": ("Language Reference", "语言参考手册"),
        "docs/k_spec.html": ("Language Specification", "形式化语言规范"),
        "docs/stdlib.html": ("Standard Library (210)", "标准库指南（210 模块）"),
        "docs/K for C++ and Rust Programmers Translating Common Patterns.html": ("C++ & Rust Migration", "C++ 与 Rust 迁移指南"),
        "docs/byte_by_byte.html": ("K, Byte by Byte", "图解内存字节布局"),
        "docs/command_line.html": ("Command Line (k)", "命令行工具 (k)"),
        "docs/packages.html": ("Packages & k.kcl", "包管理与 k.kcl 项目"),
        "docs/editors.html": ("KStudio IDE & Editors", "KStudio IDE 与编辑器"),
        "vscode/index.html": ("VS Code Extension", "VS Code 扩展"),
        "docs/implementation.html": ("Compiler Implementation", "编译器实现笔记"),
        "docs/testing.html": ("Testing & 100% Coverage", "测试与 100% 覆盖率"),
        "CHANGELOG.html": ("Changelog", "版本变更日志"),
        "test/k_in_k/index.html": ("Self-Hosting (k_in_k)", "自举前端测试 (k_in_k)"),
        "docs/site/index.html": ("Site Generator", "文档站生成器"),
        "bench/summary.html": ("Benchmark Summary", "基准总结报告"),
        "bench/results.html": ("Full Results", "完整基准数值"),
        "bench/design.html": ("Benchmark Design", "基准设计原则"),
        "bench/notes.md": ("Diagnostic Notes", "诊断实验记录"),
        "bench/notes.html": ("Diagnostic Notes", "诊断实验记录"),
        "bench/adoption.html": ("Adoption Analysis", "迁移与采用评估"),
        "bench/plan.html": ("Optimization Plan", "性能优化计划"),
        "bench/pool_workloads.html": ("Pool Workloads", "存储池基准负载"),
        "bench/slice_pool.html": ("Slice Pool", "Slice Pool 设计"),
        "bench/slot_pool.html": ("Slot Pool", "Slot Pool 设计"),
        "samples/index.html": ("35 Runnable Samples", "35 个实战示例"),
        "LICENSE.html": ("MIT License", "MIT 开源协议"),
    }
    if en_url in custom:
        return custom[en_url][0], custom[en_url][1], False
    en_t = page_titles.get(en_url, os.path.basename(en_url))
    zh_t = page_titles.get(zh_url, en_t) if zh_url else en_t
    return en_t, zh_t, (zh_url is None)


def build_sidebar_groups():
    """Organize unified EN/ZH 2-level sidebar groups mapped cleanly to 1:1 paired URLs."""
    page_titles = {}
    built_urls = set()
    for src_rel, out_url in PAGES:
        src_path = os.path.join(ROOT, src_rel)
        if os.path.exists(src_path):
            text = open(src_path, encoding="utf-8").read()
            page_titles[out_url] = title_of(text, os.path.basename(src_rel))
            built_urls.add(out_url)
    built_urls.add("docs/byte_by_byte.html")

    def resolve_items(entries):
        items = []
        for e in entries:
            if isinstance(e, tuple):
                items.append(e)
                continue
            if e not in built_urls:
                continue
            zh_u = EN_TO_ZH.get(e, e)
            en_t, zh_t, en_only = label_pair(e, page_titles)
            items.append((url_quote_rel(e), url_quote_rel(zh_u), en_t, zh_t, en_only))
        return items

    groups = []

    def add_group(key, en_label, zh_label, subgroups_spec, default_open=True):
        subgroups = []
        flat_items = []
        for sub_en, sub_zh, entries in subgroups_spec:
            items = resolve_items(entries)
            if items:
                subgroups.append((sub_en, sub_zh, items))
                flat_items.extend(items)
        if flat_items:
            groups.append((key, en_label, zh_label, subgroups, flat_items, default_open))

    quickstart_entry = (
        [("docs/tutorial.html#2-running-something", "docs/zh/quickstart.html", "Quick Start (10 min)", "10 分钟快速上手", False)]
        if os.path.exists(os.path.join(ROOT, "docs", "zh", "quickstart.md")) else []
    )
    byte_entry = ["docs/byte_by_byte.html"]

    add_group("learn", "Start & Learn", "快速入门与学习", [
        ("Getting Started", "起步入门", ["index.html", "docs/index.html"] + quickstart_entry + ["docs/tutorial.html"]),
        ("Guides & Idioms", "实战与规范", [
            "docs/cookbook.html",
            "docs/effective_k.html",
            "docs/formal_verification.html",
            "docs/K for C++ and Rust Programmers Translating Common Patterns.html",
        ] + byte_entry),
    ], True)

    add_group("reference", "Reference & Stdlib", "参考与标准库", [
        ("Language", "语言规范", ["docs/reference.html", "docs/k_spec.html"]),
        ("Standard Library & Samples", "标准库与示例", [
            "docs/stdlib.html",
            ("docs/stdlib.html#module-map", "docs/zh/stdlib.html#module-map", "Stdlib: Module Map", "标准库领域速查表", False),
            "samples/index.html",
        ]),
    ], True)

    add_group("toolchain", "Toolchain & KStudio", "工具链与 KStudio", [
        ("CLI & Packages", "命令行与包管理", ["docs/command_line.html", "docs/packages.html"]),
        ("IDE & Editors", "IDE 与编辑器", ["docs/editors.html", "vscode/index.html"]),
        ("Quality & Releases", "质量与发布", ["docs/testing.html", "docs/SOUNDNESS_RECORD.html", "CHANGELOG.html"]),
    ], True)

    add_group("benchmarks", "Benchmarks", "性能与内存基准", [
        ("Core Reports", "核心报告", ["bench/summary.html", "bench/results.html", "bench/design.html"]),
        ("Analysis & Pools", "分析与存储池", [
            "bench/notes.html", "bench/adoption.html", "bench/plan.html",
            "bench/pool_workloads.html", "bench/slice_pool.html", "bench/slot_pool.html",
        ]),
    ], False)

    add_group("internals", "Architecture & Internals", "架构与编译器内部", [
        ("Architecture", "系统架构", ["docs/architecture.html", "docs/diagrams.html", "docs/roadmap.html"]),
        ("Compiler", "编译器实现", ["docs/implementation.html", "test/k_in_k/index.html", "docs/site/index.html"]),
    ], False)

    # 2nd-level categorized Design Notes
    design_urls = sorted(u for u in built_urls if u.startswith("docs/design/"))
    design_buckets = [
        ("Indices, Types & Meta", "索引、类型与元编程", {"index_types", "analysis_inventory", "const_for", "namespaces", "call_location", "stdlib_design", "prior_art", "llm_frontier"}),
        ("Storage & Ownership", "存储、布局与所有权", {"owning_dynamic_data", "scope_exit_cleanup", "nested_growth", "root_structs", "result_construction", "soa", "string_constants", "ownership", "relative_references", "serialization"}),
        ("Concurrency & Runtime", "并发、异步与运行时", {"async_and_decorators", "coroutines", "child_threads", "functions_and_typescript_runtime"}),
        ("Tooling, Targets & Extensions", "工具链、目标与扩展", {"cordis_microkernel", "embedded_languages", "dynamic_externs", "jit_backend", "wasm", "packages", "language_server", "debugging"}),
        ("Multimedia Packages", "多媒体包设计", {"gfx", "audio", "physics", "ui"}),
    ]
    used_design = set()
    design_specs = []
    for sub_en, sub_zh, stems in design_buckets:
        sub_urls = [u for u in design_urls if os.path.basename(u)[:-5] in stems]
        used_design.update(sub_urls)
        if sub_urls:
            design_specs.append((sub_en, sub_zh, sub_urls))
    rem_design = [u for u in design_urls if u not in used_design]
    if rem_design:
        design_specs.append(("Other Design Notes", "其他设计笔记", rem_design))
    if design_specs:
        add_group("design", "Design Notes", "设计笔记", design_specs, False)

    # 2nd-level categorized Sample Sources
    s_found, s_ds, s_prod, s_mm = [], [], [], []
    for s in SOURCES:
        u = s + ".html"
        t = "MIT License" if s == "LICENSE" else os.path.basename(s)
        row = (u, u, t, "MIT 开源协议" if s == "LICENSE" else t, False)
        if s == "LICENSE":
            s_mm.append(row)
        else:
            m = re.match(r"samples/(\d+)_", s)
            num = int(m.group(1)) if m else 99
            if num <= 12:
                s_found.append(row)
            elif num <= 22:
                s_ds.append(row)
            elif 27 <= num <= 31:
                s_mm.append(row)
            else:
                s_prod.append(row)
    add_group("samples", "Sample Sources", "示例源码", [
        ("Foundations & Algorithms (01–12)", "基础与算法（01–12）", s_found),
        ("Structures, Parsers & Graphics (13–22)", "数据结构与解析器（13–22）", s_ds),
        ("Concurrency, Systems & Production", "并发、系统与生产实战", s_prod),
        ("Native Multimedia & License", "多媒体包与开源协议", s_mm),
    ], False)

    return groups


def render_sidebar(root, out_url, groups):
    zh_mode = is_zh_page(out_url)
    quoted_out = url_quote_rel(out_url)
    quoted_equiv = url_quote_rel(ZH_TO_EN.get(out_url, out_url))
    parts = []
    chevron = '<svg class="sb-group-chevron" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 4l4 4-4 4"/></svg>'
    for key, en_g, zh_g, subgroups, flat_items, default_open in groups:
        contains_active = any(en_u == quoted_out or zh_u == quoted_out for en_u, zh_u, _, _, _ in flat_items)
        open_attr = " open" if (default_open or contains_active) else ""
        sub_html = []
        for sub_en, sub_zh, items in subgroups:
            rows = []
            for en_u, zh_u, en_t, zh_t, en_only in items:
                target_u = zh_u if zh_mode else en_u
                is_active = (quoted_out == target_u) or (zh_mode and target_u == en_u and quoted_equiv == en_u)
                cur = ' aria-current="page"' if is_active else ""
                href = zh_u if zh_mode else en_u
                txt = zh_t if zh_mode else en_t
                badge = '<span class="sb-en-badge">EN</span>' if en_only else ""
                rows.append(
                    f'<a class="sb-row" href="{root}{href}" '
                    f'data-en-href="{root}{en_u}" data-zh-href="{root}{zh_u}"{cur}>'
                    f'<span class="sb-row-label" data-en="{html.escape(en_t)}" data-zh="{html.escape(zh_t)}">{html.escape(txt)}</span>'
                    f'{badge}</a>'
                )
            sub_txt = sub_zh if zh_mode else sub_en
            sub_html.append(
                f'<div class="sb-subgroup">'
                f'<div class="sb-subhead" data-en="{html.escape(sub_en)}" data-zh="{html.escape(sub_zh)}">{html.escape(sub_txt)}</div>'
                f'<div class="sb-subrows">{"".join(rows)}</div>'
                f'</div>'
            )
        g_txt = zh_g if zh_mode else en_g
        parts.append(
            f'<details class="sb-group" data-group="{key}"{open_attr}>'
            f'<summary class="sb-group-head">'
            f'<span class="sb-group-label">{chevron}<span data-en="{html.escape(en_g)}" data-zh="{html.escape(zh_g)}">{html.escape(g_txt)}</span></span>'
            f'<span class="sb-group-count">{len(flat_items)}</span>'
            f'</summary>'
            f'<div class="sb-rows">{"".join(sub_html)}</div>'
            f'</details>'
        )
    return "".join(parts)


def render_lang_dropdown(root, out_url):
    zh_mode = is_zh_page(out_url)
    has_pair = (out_url in EN_TO_ZH) or (out_url in ZH_TO_EN)
    en_href = root + url_quote_rel(ZH_TO_EN[out_url]) if out_url in ZH_TO_EN else (root + url_quote_rel(out_url) if not zh_mode else root + "index.html")
    zh_href = root + url_quote_rel(EN_TO_ZH[out_url]) if out_url in EN_TO_ZH else (root + url_quote_rel(out_url) if zh_mode else root + "README.zh-CN.html")
    return render_actions(root, out_url, zh_mode, has_pair, en_href, zh_href)


def render_doc_head(root, out_url, src_rel, groups):
    zh_mode = is_zh_page(out_url)
    quoted_out = url_quote_rel(out_url)
    quoted_equiv = url_quote_rel(ZH_TO_EN.get(out_url, out_url))
    en_group, zh_group = "Docs", "文档"
    for _, eg, zg, _, items, _ in groups:
        if any(eu == quoted_equiv or zu == quoted_out for eu, zu, _, _, _ in items):
            en_group, zh_group = eg, zg
            break
    pill = f'<span class="doc-source-pill">{html.escape(src_rel)}</span>' if src_rel else ""
    return (
        f'<div class="doc-crumb">'
        f'<span data-en="{html.escape(en_group)}" data-zh="{html.escape(zh_group)}">{html.escape(zh_group if zh_mode else en_group)}</span>'
        f'<span>/</span>{pill}</div>'
    )


def render_pager(root, out_url, groups):
    """Render Previous/Next navigation scoped strictly within the current sidebar section."""
    zh_mode = is_zh_page(out_url)
    quoted_out = url_quote_rel(out_url)
    order = []
    idx = None
    for _, _, _, _, items, _ in groups:
        grp_order = []
        for en_u, zh_u, en_t, zh_t, _ in items:
            u = zh_u if zh_mode else en_u
            if u.startswith("docs/html/") or "#" in u:
                continue
            if u in ("index.html", "README.zh-CN.html"):
                continue
            if not any(x[0] == u for x in grp_order):
                grp_order.append((u, en_t, zh_t))
        for i, (u, _, _) in enumerate(grp_order):
            if u == quoted_out:
                order = grp_order
                idx = i
                break
        if idx is not None:
            break
    if idx is None:
        return ""

    prev_html = ""
    next_html = ""
    if idx > 0:
        pu, pen, pzh = order[idx - 1]
        pdir = "← 上一页" if zh_mode else "← Previous"
        ptxt = pzh if zh_mode else pen
        prev_html = (
            f'<a class="pager-link prev" href="{root}{pu}">'
            f'<span class="pager-dir" data-en="← Previous" data-zh="← 上一页">{pdir}</span>'
            f'<span class="pager-title" data-en="{html.escape(pen)}" data-zh="{html.escape(pzh)}">{html.escape(ptxt)}</span></a>'
        )
    if idx + 1 < len(order):
        nu, nen, nzh = order[idx + 1]
        ndir = "下一页 →" if zh_mode else "Next →"
        ntxt = nzh if zh_mode else nen
        next_html = (
            f'<a class="pager-link next" href="{root}{nu}">'
            f'<span class="pager-dir" data-en="Next →" data-zh="下一页 →">{ndir}</span>'
            f'<span class="pager-title" data-en="{html.escape(nen)}" data-zh="{html.escape(nzh)}">{html.escape(ntxt)}</span></a>'
        )
    if not prev_html and not next_html:
        return ""
    return f'<nav class="doc-pager" aria-label="Pagination">{prev_html}{next_html}</nav>'


def upgrade_inline_diagrams(raw, zh_mode):
    """Upgrade raster diagram PNG embeds to crisp vector SVGs and strip duplicate inline markdown TOCs."""
    svg_sub = "svg/zh" if zh_mode else "svg"

    def repl_img(m):
        prefix, stem = m.group(1), m.group(2)
        svg_disk = os.path.join(ROOT, "docs", "diagrams", svg_sub, stem + ".svg")
        if os.path.exists(svg_disk):
            return f'src="{prefix}diagrams/{svg_sub}/{stem}.svg"'
        fallback_disk = os.path.join(ROOT, "docs", "diagrams", "svg", stem + ".svg")
        if os.path.exists(fallback_disk):
            return f'src="{prefix}diagrams/svg/{stem}.svg"'
        return m.group(0)

    raw = re.sub(r'src="((?:\.\./|docs/)*)diagrams/([a-z0-9-]+)\.png"', repl_img, raw)
    # Strip redundant inline markdown <details><summary>目录 / Table of contents</summary>...</details>
    # because template.html already provides the unified KUI TOC drawer & right sticky outline.
    raw = re.sub(
        r"<details>\s*<summary>\s*(?:目录|Table of contents|Contents)\s*</summary>.*?</details>",
        "",
        raw,
        count=1,
        flags=re.IGNORECASE | re.DOTALL,
    )
    return raw


def localize_zh_home_body(raw):
    """Switch README.zh-CN.html inline diagram assets and doc links to Chinese versions."""
    raw = re.sub(r'href="docs/diagrams/svg/([a-z0-9-]+)\.svg"', r'href="docs/diagrams/svg/zh/\1.svg"', raw)

    def map_home_link(m):
        href = m.group(1)
        target, sep, frag = href.partition("#")
        if target in EN_TO_ZH:
            return f'href="{url_quote_rel(EN_TO_ZH[target])}{sep}{frag}"'
        return m.group(0)

    return re.sub(r'href="(docs/[^"#]+\.html(?:#[^"]+)?|samples/index\.html(?:#[^"]+)?|bench/[^"#]+\.html(?:#[^"]+)?|vscode/index\.html(?:#[^"]+)?)"', map_home_link, raw)


def generate_dark_svgs(out_dir):
    """Emit crisp native dark-mode SVGs under svg/dark/ and svg/zh/dark/ (zero CSS invert mud)."""
    ET.register_namespace("", "http://www.w3.org/2000/svg")
    for sub in ("svg", "svg/zh"):
        src_dir = os.path.join(ROOT, "docs", "diagrams", sub)
        dst_dir = os.path.join(out_dir, "docs", "diagrams", sub, "dark")
        if not os.path.isdir(src_dir):
            continue
        os.makedirs(dst_dir, exist_ok=True)
        for src_path in sorted(glob.glob(os.path.join(src_dir, "*.svg"))):
            tree = ET.parse(src_path)
            root_el = tree.getroot()
            for el in root_el.iter():
                tag = el.tag.split("}")[-1]
                fill = el.attrib.get("fill")
                stroke = el.attrib.get("stroke")
                f_up = fill.upper() if fill else None
                s_up = stroke.upper() if stroke else None

                if tag == "rect":
                    if f_up == "#F8F6F0":
                        if s_up == "#D4CDC0":
                            el.set("fill", "#11131a")
                            el.set("stroke", "#2a2f3d")
                        else:
                            el.set("fill", "#0c0d11")
                    elif f_up == "#F0ECE3":
                        el.set("fill", "#1c202c")
                    elif f_up == "#FDFCF9":
                        el.set("fill", "#151821")
                        if s_up == "#D4CDC0":
                            el.set("stroke", "#2b303f")
                        elif s_up == "#141413":
                            el.set("stroke", "#4f566d")
                        elif s_up == "#394DF2":
                            el.set("stroke", "#6e80ff")
                    elif f_up in ("#141413", "#232321"):
                        el.set("fill", "#242a3d")
                        if s_up == "#141413":
                            el.set("stroke", "#7888ff")
                        elif s_up == "#645F56":
                            el.set("stroke", "#424960")
                    elif f_up == "#394DF2":
                        el.set("fill", "#4356f6")
                elif tag in ("path", "polyline"):
                    if s_up == "#141413":
                        el.set("stroke", "#d6d9e2")
                    elif s_up == "#394DF2":
                        el.set("stroke", "#8292ff")
                    elif s_up == "#645F56":
                        el.set("stroke", "#8e95a8")
                elif tag == "text":
                    if f_up == "#141413":
                        el.set("fill", "#f4f5f8")
                    elif f_up == "#FDFCF9":
                        el.set("fill", "#ffffff")
                    elif f_up == "#645F56":
                        el.set("fill", "#9ea5b8")
                    elif f_up == "#B5B0A6":
                        el.set("fill", "#c7ccd9")
                    elif f_up == "#394DF2":
                        el.set("fill", "#8c9bff")

            dst_path = os.path.join(dst_dir, os.path.basename(src_path))
            tree.write(dst_path, encoding="utf-8", xml_declaration=True)


def break_dense_paragraphs(doc_html):
    """Split overly dense multi-sentence walls of prose into readable paragraphs."""
    def split_p(m):
        inner = m.group(1)
        if "<img" in inner or "<picture" in inner or "<math" in inner:
            return m.group(0)
        plain = re.sub(r"<[^>]+>", "", inner)
        is_cjk = bool(re.search(r"[\u4e00-\u9fff]", plain))
        limit = 230 if is_cjk else 440
        if len(plain) < limit:
            return m.group(0)
        # Split on safe top-level sentence endings outside tags/code/links
        parts = []
        buf = []
        depth = 0
        i = 0
        n = len(inner)
        while i < n:
            if inner[i] == "<":
                end_tag = inner.find(">", i)
                if end_tag == -1:
                    buf.append(inner[i:])
                    break
                tag = inner[i:end_tag + 1]
                buf.append(tag)
                if re.match(r"^<(?:a|code|strong|em)\b", tag, re.I) and not tag.endswith("/>"):
                    depth += 1
                elif re.match(r"^</(?:a|code|strong|em)>", tag, re.I):
                    depth = max(0, depth - 1)
                i = end_tag + 1
                continue
            ch = inner[i]
            buf.append(ch)
            if depth == 0:
                if ch == "。" and i + 1 < n and inner[i + 1] not in ("”", "」", ")", "）"):
                    parts.append("".join(buf).strip())
                    buf = []
                elif ch == "." and i + 1 < n and inner[i + 1] in (" ", "\n") and i >= 2 and inner[i - 1].islower():
                    parts.append("".join(buf).strip())
                    buf = []
            i += 1
        tail = "".join(buf).strip()
        if tail:
            parts.append(tail)
        if len(parts) < 3:
            return m.group(0)
        # Group sentences into balanced chunks of ~140-200 CJK / ~280-360 Latin chars
        target_len = 165 if is_cjk else 320
        chunks = []
        cur = []
        cur_len = 0
        for s in parts:
            slen = len(re.sub(r"<[^>]+>", "", s))
            starts_new_code = s.startswith("<code") and cur_len >= (target_len * 0.45)
            if cur and (starts_new_code or (cur_len + slen > target_len and cur_len >= target_len * 0.6)):
                chunks.append(("" if is_cjk else " ").join(cur))
                cur = [s]
                cur_len = slen
            else:
                cur.append(s)
                cur_len += slen
        if cur:
            chunks.append(("" if is_cjk else " ").join(cur))
        if len(chunks) <= 1:
            return m.group(0)
        return "\n".join(f"<p>{c}</p>" for c in chunks)

    return re.sub(r"<p>([\s\S]*?)</p>", split_p, doc_html)


def highlight_kcl_blocks(raw_html):
    """Syntax-highlight ```kcl blocks (not built into pandoc) using pandoc's sourceCode classes."""
    kcl_kw = {"package", "dep", "deps", "task", "target", "profile", "workspace", "bin", "lib", "feature", "true", "false"}
    tok_re = re.compile(r'//[^\n]*|#[^\n]*|"(?:\\.|[^"\\])*"|\b\d+(?:\.\d+)?\b|\b[A-Za-z_][A-Za-z0-9_-]*\b')

    def hl_line(line):
        out = []
        pos = 0
        for tm in tok_re.finditer(line):
            out.append(html.escape(line[pos:tm.start()]))
            t = tm.group(0)
            if t.startswith("//") or t.startswith("#"):
                out.append(f'<span class="co">{html.escape(t)}</span>')
            elif t.startswith('"'):
                out.append(f'<span class="st">{html.escape(t)}</span>')
            elif t[0].isdigit():
                out.append(f'<span class="dv">{html.escape(t)}</span>')
            elif t in kcl_kw:
                out.append(f'<span class="kw">{html.escape(t)}</span>')
            else:
                after = line[tm.end():].lstrip()
                if after.startswith("="):
                    out.append(f'<span class="dt">{html.escape(t)}</span>')
                else:
                    out.append(html.escape(t))
            pos = tm.end()
        out.append(html.escape(line[pos:]))
        return "".join(out)

    def repl(m):
        body = html.unescape(m.group(1)).rstrip("\n")
        lines = [f"<span>{hl_line(ln)}</span>" for ln in body.split("\n")]
        return (
            '<div class="sourceCode"><pre class="sourceCode kcl">'
            '<code class="sourceCode kcl">' + "\n".join(lines) + "</code></pre></div>"
        )

    return re.sub(r'<pre class="kcl"><code>([\s\S]*?)</code></pre>', repl, raw_html)


def enhance_inline_code(raw_html, root, out_url, zh_mode):
    """Apply K semantic syntax highlighting and canonical jump links to inline <code> tokens."""
    ref_page = "docs/zh/reference.html" if zh_mode else "docs/reference.html"
    cli_page = "docs/zh/command_line.html" if zh_mode else "docs/command_line.html"
    std_page = "docs/zh/stdlib.html" if zh_mode else "docs/stdlib.html"
    pkg_page = "docs/zh/packages.html" if zh_mode else "docs/packages.html"
    fv_page = "docs/zh/formal_verification.html" if zh_mode else "docs/formal_verification.html"

    # (css_class, target_rel_url_or_None)
    KW_LINKS = {
        "let": f"{ref_page}#2-declarations-variables-and-scope",
        "var": f"{ref_page}#2-declarations-variables-and-scope",
        "const": f"{ref_page}#2-declarations-variables-and-scope",
        "struct": f"{ref_page}#8-structs",
        "enum": f"{ref_page}#9-enums-algebraic-data-types",
        "match": f"{ref_page}#match",
        "guard": f"{ref_page}#guard",
        "defer": f"{ref_page}#defer",
        "errdefer": f"{ref_page}#defer",
        "using": f"{ref_page}#using",
        "checkfree": f"{ref_page}#checkfree-fn",
        "checkfree fn": f"{ref_page}#checkfree-fn",
        "abortfree": fv_page,
        "abortfree fn": fv_page,
        "total": fv_page,
        "total fn": fv_page,
        "nowrap": fv_page,
        "nowrap fn": fv_page,
        "may_abort": fv_page,
        "may_abort fn": fv_page,
        "requires": fv_page,
        "ensures": fv_page,
        "invariant": fv_page,
        "decreases": fv_page,
        "spec fn": fv_page,
        "forall": fv_page,
        "exists": fv_page,
        "ghost": fv_page,
        "par for": fv_page,
        "prove": fv_page,
        "distinct": fv_page,
        "fn": f"{ref_page}#17-functions",
        "async": f"{ref_page}#16-expressions-and-control-flow",
        "async fn": f"{ref_page}#16-expressions-and-control-flow",
        "await": f"{ref_page}#16-expressions-and-control-flow",
        "task_scope": f"{ref_page}#16-expressions-and-control-flow",
        "thread_fn": f"{ref_page}#22-threads",
        "extern": f"{ref_page}#extern-fn",
        "extern fn": f"{ref_page}#extern-fn",
        "export": f"{ref_page}#export-fn",
        "export fn": f"{ref_page}#export-fn",
        "return": f"{ref_page}#17-functions",
        "return ... from": f"{ref_page}#20-long-distance-return-and-errors",
        "return … from": f"{ref_page}#20-long-distance-return-and-errors",
        "recursive": f"{ref_page}#19-recursion",
        "for": f"{ref_page}#16-expressions-and-control-flow",
        "while": f"{ref_page}#16-expressions-and-control-flow",
        "loop": f"{ref_page}#16-expressions-and-control-flow",
        "if": f"{ref_page}#16-expressions-and-control-flow",
        "else": f"{ref_page}#16-expressions-and-control-flow",
        "block": f"{ref_page}#16-expressions-and-control-flow",
        "break": f"{ref_page}#16-expressions-and-control-flow",
        "continue": f"{ref_page}#16-expressions-and-control-flow",
        "import": f"{ref_page}#21-program-structure",
        "namespace": f"{ref_page}#21-program-structure",
        "reusable": f"{ref_page}#14-reusable-pools",
        "reusable[]": f"{ref_page}#14-reusable-pools",
        "as": f"{ref_page}#3-scalars-and-arithmetic",
        "as!": f"{ref_page}#3-scalars-and-arithmetic",
        "true": None, "false": None, "null": f"{ref_page}#optionals",
    }
    TY_LINKS = {
        "i8": f"{ref_page}#3-scalars-and-arithmetic",
        "i16": f"{ref_page}#3-scalars-and-arithmetic",
        "i32": f"{ref_page}#3-scalars-and-arithmetic",
        "i64": f"{ref_page}#3-scalars-and-arithmetic",
        "u8": f"{ref_page}#3-scalars-and-arithmetic",
        "u16": f"{ref_page}#3-scalars-and-arithmetic",
        "u32": f"{ref_page}#3-scalars-and-arithmetic",
        "u64": f"{ref_page}#3-scalars-and-arithmetic",
        "f32": f"{ref_page}#3-scalars-and-arithmetic",
        "f64": f"{ref_page}#3-scalars-and-arithmetic",
        "bool": f"{ref_page}#3-scalars-and-arithmetic",
        "varint": f"{ref_page}#3-scalars-and-arithmetic",
        "T[:]": f"{ref_page}#7-slices",
        "u8[:]": f"{ref_page}#7-slices",
        "const u8[:]": f"{ref_page}#7-slices",
        "u8[>..]": f"{ref_page}#5-the-array-family",
        "T[>..]": f"{ref_page}#5-the-array-family",
        "T[>..<]": f"{ref_page}#5-the-array-family",
        "T&": f"{ref_page}#10-references-and-optionals",
        "T?": f"{ref_page}#optionals",
        "slot_pool": f"{std_page}#slot_pool",
        "slot_pool<T>": f"{std_page}#slot_pool",
        "slice_pool": f"{std_page}#slice_pool",
        "slice_pool<T>": f"{std_page}#slice_pool",
        "dictionary": f"{std_page}#dictionary",
    }
    CLI_LINKS = {
        "k run": f"{cli_page}#2-running-a-program",
        "k build": f"{cli_page}#3-building-an-executable",
        "k check": f"{cli_page}#4-checking-a-program",
        "k format": f"{cli_page}#9-formatting",
        "k test": f"{cli_page}#9-formatting",
        "k doc": f"{cli_page}#9-formatting",
        "k lsp": f"{cli_page}#10-the-language-server",
        "k dap": f"{cli_page}#10-the-language-server",
        "k doctor": f"{cli_page}#11-toolchain-version-help-and-completion",
        "k update": f"{cli_page}#11-toolchain-version-help-and-completion",
        "k toolchain": f"{cli_page}#11-toolchain-version-help-and-completion",
        "k fetch": f"{cli_page}#7-packages",
        "k new": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
        "k init": f"{cli_page}#1-commands",
        "k add": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
        "k lock": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
        "k task": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
        "k vendor": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
        "k.kcl": f"{pkg_page}#0-declarative-projects-and-tasks-kkcl",
    }
    MOD_LINKS = {
        "std": f"{std_page}#std",
        "os": f"{std_page}#os",
        "net": f"{std_page}#net",
        "tls": f"{std_page}#tls",
        "json": f"{std_page}#json",
        "csv": f"{std_page}#csv",
        "regex": f"{std_page}#regex",
        "binary": f"{std_page}#binary",
        "base64": f"{std_page}#base64",
        "hex": f"{std_page}#hex",
        "crypto": f"{std_page}#crypto",
        "math": f"{std_page}#math",
        "time": f"{std_page}#time",
        "tasks": f"{std_page}#tasks",
        "channel": f"{std_page}#channel",
        "spsc": f"{std_page}#spsc",
        "mpmc": f"{std_page}#mpmc",
        "ffi": f"{std_page}#ffi",
        "gfx": f"{std_page}#gfx",
        "audio": f"{std_page}#audio",
        "physics": f"{std_page}#physics",
        "ui": f"{std_page}#ui",
        "sql": f"{std_page}#ext-concurrency" if zh_mode else f"{std_page}#sql",
        "http.server": f"{std_page}#ext-http-net" if zh_mode else f"{std_page}#httpserver",
        "http.client": f"{std_page}#ext-http-net" if zh_mode else f"{std_page}#httpclient",
        "crypto.pkcs8": f"{std_page}#ext-crypto" if zh_mode else f"{std_page}#cryptopkcs8",
        "crypto.x509": f"{std_page}#ext-crypto" if zh_mode else f"{std_page}#cryptox509",
        "context": f"{std_page}#ext-concurrency" if zh_mode else f"{std_page}#context",
        "sync": f"{std_page}#ext-concurrency" if zh_mode else f"{std_page}#sync",
        "trace": f"{std_page}#ext-concurrency" if zh_mode else f"{std_page}#trace",
        "errors": f"{std_page}#ext-core" if zh_mode else f"{std_page}#errors",
        "functional": f"{std_page}#ext-core" if zh_mode else f"{std_page}#functional",
    }
    ENV_LINKS = {
        "K_HOME": f"{cli_page}#12-environment-and-files",
        "K_CC": f"{cli_page}#12-environment-and-files",
        "K_STDLIB": f"{cli_page}#12-environment-and-files",
        "K_PROGRESS": f"{cli_page}#12-environment-and-files",
        "WASI_SDK_PATH": f"{cli_page}#webassembly-executables",
    }
    BUILTIN_FN_LINKS = {
        "from_bytes": f"{ref_page}#23-serialization",
        "to_bytes": f"{ref_page}#23-serialization",
        "bytes_of": f"{ref_page}#23-serialization",
        "from_bytes<T>": f"{ref_page}#23-serialization",
        "ct_eq": f"{std_page}#std",
        "parse_int": f"{std_page}#std",
        "print": f"{ref_page}#25-builtins",
        "assert": f"{ref_page}#25-builtins",
    }

    def classify(txt):
        t = txt.strip()
        if not t or "\n" in t:
            return None, None
        if t in KW_LINKS:
            return "k-ic-kw", KW_LINKS[t]
        if t in TY_LINKS:
            return "k-ic-ty", TY_LINKS[t]
        if t in CLI_LINKS:
            return "k-ic-cli", CLI_LINKS[t]
        if t in MOD_LINKS:
            return "k-ic-mod", MOD_LINKS[t]
        if t in ENV_LINKS:
            return "k-ic-env", ENV_LINKS[t]
        if t in BUILTIN_FN_LINKS:
            return "k-ic-fn", BUILTIN_FN_LINKS[t]
        if re.match(r"^k\s+(?:run|build|check|test|task|format|doc|lsp|dap|doctor|update|toolchain|fetch|new|init|add|lock|vendor)\b", t):
            cmd2 = " ".join(t.split()[:2])
            return "k-ic-cli", CLI_LINKS.get(cmd2, f"{cli_page}#1-commands")
        if re.match(r"^--?[a-zA-Z0-9][a-zA-Z0-9_=-]*$", t):
            flag_link = f"{cli_page}#5-options-for-run-build-and-check" if t in ("--debug", "--offline", "--lto", "--no-bce", "--bce-lines", "--stats", "-O0", "-O1", "-O2", "-O3") else None
            return "k-ic-flag", flag_link
        if re.match(r"^[A-Z][A-Z0-9_]{2,}(?:=.*)?$", t):
            return "k-ic-env", ENV_LINKS.get(t.split("=")[0])
        if re.match(r"^(?:const\s+)?(?:[iu](?:8|16|32|64)|f(?:32|64)|bool|varint|[A-Z][A-Za-z0-9_]*)(?:<[^>]+>)?(?:\[[^\]]*\]|\.\.|&|\?)+$", t):
            return "k-ic-ty", f"{ref_page}#5-the-array-family" if "[" in t else f"{ref_page}#10-references-and-optionals"
        if "::" in t and re.match(r"^[a-zA-Z_][a-zA-Z0-9_:<>]*(\(\))?$", t):
            ns = t.split("::")[0]
            return "k-ic-fn", MOD_LINKS.get(ns)
        if re.match(r"^[a-z_][a-z0-9_]*\(.*\)$", t):
            base_fn = t.split("(")[0]
            return "k-ic-fn", BUILTIN_FN_LINKS.get(base_fn)
        if re.match(r"^[A-Z][a-zA-Z0-9_]+(?:<[^>]+>)?$", t):
            return "k-ic-ty", None
        if re.match(r"^(?:\?\?|\?\.|\.\.|->|=>|\.=)$", t):
            op_link = f"{ref_page}#optionals" if t in ("??", "?.") else (f"{ref_page}#8-structs" if t == ".." else None)
            return "k-ic-kw", op_link
        return None, None

    INLINE_K_KW = {
        "fn", "var", "let", "const", "struct", "enum", "root", "match", "guard", "defer",
        "errdefer", "using", "checkfree", "abortfree", "total", "nowrap", "pure", "may_abort",
        "spec", "requires", "ensures", "invariant", "decreases", "forall", "exists", "ghost",
        "par", "async", "await", "extern", "export", "return",
        "from", "for", "in", "while", "loop", "if", "else", "block", "break", "continue",
        "import", "namespace", "as", "true", "false", "null", "recursive", "reusable",
    }
    INLINE_K_TY = {
        "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64", "bool", "varint",
        "slot_pool", "slice_pool", "dictionary",
    }
    INLINE_EXPR_LEAD = (
        "fn ", "var ", "let ", "const ", "struct ", "enum ", "import ", "namespace ",
        "return ", "guard ", "defer ", "errdefer ", "using ", "match ", "for ", "while ",
        "if ", "async ", "checkfree ", "abortfree ", "total ", "nowrap ", "may_abort ",
        "spec ", "ghost ", "par ", "extern ", "export ",
    )
    TK_PAT = re.compile(r'"(?:\\.|[^"\\])*"|\b(?:[A-Za-z_][A-Za-z0-9_]*|\d+(?:\.\d+)?)\b')

    def highlight_k_expr(txt):
        out = []
        last = 0
        for m in TK_PAT.finditer(txt):
            out.append(html.escape(txt[last:m.start()]))
            tok = m.group(0)
            if tok.startswith('"'):
                out.append(f'<span class="k-tk-str">{html.escape(tok)}</span>')
            elif tok[0].isdigit():
                out.append(f'<span class="k-tk-num">{html.escape(tok)}</span>')
            elif tok in INLINE_K_KW:
                out.append(f'<span class="k-tk-kw">{html.escape(tok)}</span>')
            elif tok in INLINE_K_TY or (tok[0].isupper() and any(c.islower() for c in tok)):
                out.append(f'<span class="k-tk-ty">{html.escape(tok)}</span>')
            else:
                out.append(html.escape(tok))
            last = m.end()
        out.append(html.escape(txt[last:]))
        return "".join(out)

    def render_code_chip(raw_inner, allow_link):
        if "<" in raw_inner:
            return None
        txt = html.unescape(raw_inner)
        cls, target = classify(txt)
        if cls:
            code_el = f'<code class="k-ic {cls}">{raw_inner}</code>'
        elif any(txt.startswith(p) for p in INLINE_EXPR_LEAD) and len(txt) <= 120:
            lead = txt.split()[0]
            target = KW_LINKS.get(lead)
            code_el = f'<code class="k-ic k-ic-expr">{highlight_k_expr(txt)}</code>'
        else:
            return None
        if allow_link and target and target.split("#")[0] != out_url:
            href = root + url_quote_rel(target.split("#")[0]) + ("#" + target.split("#")[1] if "#" in target else "")
            ttl = ("查阅参考：" if zh_mode else "Jump to reference: ") + txt
            return f'<a class="k-ic-link" href="{href}" title="{html.escape(ttl)}">{code_el}</a>'
        if allow_link and target and "#" in target and target.split("#")[0] == out_url:
            return f'<a class="k-ic-link" href="#{target.split("#")[1]}">{code_el}</a>'
        return code_el

    # Only transform inside <div class="doc-body...">...</div>
    body_start = raw_html.find('<div class="doc-body')
    if body_start == -1:
        return raw_html
    body_tag_end = raw_html.find(">", body_start)
    if body_tag_end == -1:
        return raw_html
    # Find end marker before pager/footer/spec-close
    end_markers = [
        raw_html.find("</section>", body_tag_end),
        raw_html.find('<nav class="doc-pager"', body_tag_end),
        raw_html.find('<footer class="doc-footer"', body_tag_end),
        raw_html.find('<footer class="k-company-footer"', body_tag_end),
        raw_html.find("</article>", body_tag_end),
    ]
    valid_ends = [e for e in end_markers if e != -1]
    body_end = min(valid_ends) if valid_ends else len(raw_html)
    body = raw_html[body_tag_end + 1:body_end]

    # Step 1: break overly dense walls of prose
    body = break_dense_paragraphs(body)

    # Step 2: syntax-highlight + link inline <code> outside <pre>, <a>, and headings
    out_parts = []
    pos = 0
    skip_pat = re.compile(
        r"<pre\b[^>]*>[\s\S]*?</pre>|<a\b[^>]*>[\s\S]*?</a>|<h[1-6]\b[^>]*>[\s\S]*?</h[1-6]>|<code\b[^>]*>([\s\S]*?)</code>",
        re.IGNORECASE,
    )
    code_in_a_pat = re.compile(r"<code\b[^>]*>([\s\S]*?)</code>", re.IGNORECASE)
    for m in skip_pat.finditer(body):
        out_parts.append(body[pos:m.start()])
        full = m.group(0)
        low = full.lower()
        if low.startswith("<code>") and m.group(1) is not None:
            rendered = render_code_chip(m.group(1), allow_link=True)
            out_parts.append(rendered if rendered is not None else full)
        elif low.startswith("<a"):
            # Colorize <code> inside existing <a> without introducing nested <a>
            def _style_a_code(cm):
                rendered = render_code_chip(cm.group(1), allow_link=False)
                return rendered if rendered is not None else cm.group(0)
            out_parts.append(code_in_a_pat.sub(_style_a_code, full))
        else:
            out_parts.append(full)
        pos = m.end()
    out_parts.append(body[pos:])
    return raw_html[:body_tag_end + 1] + "".join(out_parts) + raw_html[body_end:]


def extract_klang_playgrounds(md_text):
    """Return metadata for every ```klang fence in Markdown order."""
    lines = md_text.splitlines()
    blocks = []
    i = 0
    while i < len(lines):
        if lines[i].strip() == "```klang":
            prev = lines[i - 1].strip() if i > 0 else ""
            marker = None
            if prev == "<!-- fragment -->":
                marker = "fragment"
            elif prev == "<!-- check-only -->":
                marker = "check-only"
            j = i + 1
            body = []
            while j < len(lines) and lines[j].strip() != "```":
                body.append(lines[j])
                j += 1
            code = "\n".join(body)
            is_err = any(not ln.lstrip().startswith("//") and re.search(r"//\s*error", ln) for ln in body)
            exp = ""
            k = j + 1
            while k < len(lines) and lines[k].strip() == "":
                k += 1
            if k < len(lines) and lines[k].strip() in ("```", "```text"):
                m = k + 1
                eb = []
                while m < len(lines) and lines[m].strip() != "```":
                    eb.append(lines[m])
                    m += 1
                exp = "\n".join(eb)
            if not exp:
                # For CI-verified cookbook recipes ending in literal print("..._recipe ok");
                m_pr = re.findall(r'^\s*print\("([^"\\]+)"\)\s*;\s*$', code, re.M)
                if m_pr and any(p.endswith("_recipe ok") for p in m_pr):
                    exp = "\n".join(m_pr)
            has_entry = bool(re.search(r"^\s*(?:async\s+)?fn\s+main\(", code, re.M)) or (
                ("print(" in code or "assert(" in code)
                and not re.search(r"^\s*(?:async\s+|checkfree\s+|abortfree\s+|total\s+|nowrap\s+|may_abort\s+|spec\s+|pure\s+|recursive\s+|export\s+)*fn\s+", code, re.M)
            )
            blocks.append({
                "runnable": (marker is None) and (not is_err) and has_entry and len(body) >= 2,
                "expected": exp,
            })
            i = j + 1
            continue
        i += 1
    return blocks


def load_sample_expected(src_rel):
    """Return compiler-verified expected stdout for samples/*.k from samples/expected/*.out."""
    stem = os.path.splitext(os.path.basename(src_rel))[0]
    bare = re.sub(r"^\d+_", "", stem)
    for cand in (bare + ".out", stem + ".out"):
        p = os.path.join(ROOT, "samples", "expected", cand)
        if os.path.exists(p):
            return open(p, encoding="utf-8", errors="replace").read().replace("\r\n", "\n").rstrip("\n")
    return ""


def attach_playgrounds(raw_html, src_rel):
    """Attach data-k-playground attributes to runnable klang code blocks (docs + samples)."""
    src_path = os.path.join(ROOT, src_rel)
    if not os.path.exists(src_path):
        return raw_html
    if src_rel.startswith("samples/") and src_rel.endswith(".k"):
        fname = os.path.basename(src_rel)
        exp = load_sample_expected(src_rel)
        b64 = base64.b64encode(exp.encode("utf-8")).decode("ascii") if exp else ""
        attrs = f' data-k-playground="1" data-k-file="{html.escape(fname)}"'
        if b64:
            attrs += f' data-k-expected="{b64}"'
        return re.sub(
            r'(<div class="sourceCode"[^>]*)(><pre\s+class="sourceCode klang")',
            lambda m: m.group(1) + attrs + m.group(2),
            raw_html,
            count=1,
        )
    meta = extract_klang_playgrounds(open(src_path, encoding="utf-8").read())
    stem = os.path.splitext(os.path.basename(src_rel))[0]
    idx = [0]
    run_num = [0]

    def repl(m):
        i = idx[0]
        idx[0] += 1
        if i >= len(meta) or not meta[i]["runnable"]:
            return m.group(0)
        run_num[0] += 1
        b64 = base64.b64encode(meta[i]["expected"].encode("utf-8")).decode("ascii") if meta[i]["expected"] else ""
        attrs = f' data-k-playground="1" data-k-file="{stem}_{run_num[0]:02d}.k"'
        if b64:
            attrs += f' data-k-expected="{b64}"'
        return m.group(1) + attrs + m.group(2)

    return re.sub(
        r'(<div class="sourceCode"[^>]*)(><pre\s+class="sourceCode klang")',
        repl,
        raw_html,
    )


_TBL_NUM_RE = re.compile(
    r"^[~≈<>≤≥±+\-–—]?\s*(?:0x[0-9a-fA-F]+|v?\d[\d,_.]*(?:\s*[-–—/×x]\s*\d[\d,_.]*)?)"
    r"(?:\s*(?:%|ms|µs|us|ns|s|min|h|d|B|KB|KiB|MB|MiB|GB|GiB|TB|bps|KB/s|MB/s|GB/s|ops/s|req/s|RPS|QPS|Hz|MHz|GHz|×|x|pt|px|rem|条|个|项|次|行|核|包|套|章|卷|层|级|年|天|小时|分钟|秒))?$"
)
_TBL_NEUTRAL_RE = re.compile(r"^[-–—/·•\s]*$|^(?:N/A|n/a|TBD|None|无)$")
_TBL_RE = re.compile(r"(<div\s+class=\"table-wrap\">\s*)?<table\b([^>]*)>(.*?)</table>(\s*</div>)?", re.S)
_TR_RE = re.compile(r"<tr\b([^>]*)>(.*?)</tr>", re.S)
_CELL_RE = re.compile(r"<(t[hd])\b([^>]*)>(.*?)</\1>", re.S)


def _tbl_visual_len(cell_html):
    t = html.unescape(re.sub(r"<[^>]+>", "", cell_html))
    t = re.sub(r"\s+", " ", t).strip()
    n = 0.0
    for ch in t:
        n += 1.85 if (ord(ch) > 127 and ch not in "·•—–×±≤≥≈→←↔✓✗⚠✅❌") else 1.0
    return n, t


def _tbl_pct_val(vals, q):
    if not vals:
        return 0.0
    s = sorted(vals)
    return s[min(len(s) - 1, int(round((len(s) - 1) * q)))]


def _add_cls_attr(attrs, cls_name):
    if not cls_name:
        return attrs
    m = re.search(r'\bclass="([^"]*)"', attrs)
    if m:
        existing = m.group(1).split()
        if cls_name in existing:
            return attrs
        return attrs[:m.start()] + f'class="{m.group(1)} {cls_name}"' + attrs[m.end():]
    return f'{attrs} class="{cls_name}"'


def optimize_tables_html(raw_html):
    """Wrap doc tables in .table-wrap with content-aware <colgroup>, min-width, and semantic col classes."""
    def repl(m):
        pre_wrap, attrs, inner, post_wrap = m.group(1), m.group(2), m.group(3), m.group(4)
        if 'class="' in attrs or "colspan" in inner or "rowspan" in inner or "<table" in inner:
            return m.group(0)
        rows_raw = _TR_RE.findall(inner)
        grid = []
        for _, r_inner in rows_raw:
            cells = _CELL_RE.findall(r_inner)
            if cells:
                grid.append(cells)
        if not grid:
            return m.group(0)
        ncols = max(len(r) for r in grid)
        if ncols < 2:
            return m.group(0)

        cols = []
        for ci in range(ncols):
            hdr_w = 0.0
            body_lens = []
            num_hits = 0
            non_neutral = 0
            for ri, row in enumerate(grid):
                if ci >= len(row):
                    continue
                tag, _, content = row[ci]
                w, txt = _tbl_visual_len(content)
                if ri == 0 and tag == "th":
                    hdr_w = w
                else:
                    body_lens.append(w)
                    if not _TBL_NEUTRAL_RE.match(txt):
                        non_neutral += 1
                        if _TBL_NUM_RE.match(txt):
                            num_hits += 1
            max_w = max(body_lens) if body_lens else 0.0
            p75_w = _tbl_pct_val(body_lens, 0.75)
            is_num = non_neutral >= 2 and (num_hits / non_neutral) >= 0.80 and hdr_w <= 22.0
            hdr_px = min(180.0, hdr_w * 8.2 + 34.0)
            if is_num:
                cls = "col-num"
                min_px = max(88.0, hdr_px, min(158.0, max_w * 7.6 + 34.0))
                grow = 0.05
            elif max_w <= 16.0 and hdr_w <= 16.0:
                cls = "col-compact" if (max_w <= 14.0 and hdr_w <= 14.0) else ""
                min_px = max(88.0, hdr_px, min(152.0, max_w * 7.6 + 34.0))
                grow = 0.08 if cls else 0.16
            elif p75_w <= 34.0:
                cls = ""
                rep = max(hdr_w, 0.75 * p75_w + 0.25 * max_w)
                min_px = max(124.0, hdr_px, min(168.0, min(rep, 26.0) * 5.8 + 26.0))
                grow = max(0.35, min(1.3, (rep / 24.0) ** 0.75))
            else:
                cls = ""
                rep = max(hdr_w, 0.80 * p75_w + 0.20 * max_w)
                min_px = max(172.0, hdr_px, min(220.0, 145.0 + min(rep, 120.0) * 0.50))
                grow = max(1.5, min(6.0, 1.0 + ((max(rep, 25.0) - 24.0) ** 0.72) * 0.24))
            cols.append((cls, min_px, grow))

        sum_min = sum(c[1] for c in cols)
        ref_w = max(800.0, sum_min)
        surplus = max(0.0, ref_w - sum_min)
        tot_grow = sum(c[2] for c in cols) or 1.0
        widths_px = [c[1] + surplus * (c[2] / tot_grow) for c in cols]
        tot_px = sum(widths_px)
        pcts = [round(w / tot_px * 100.0, 1) for w in widths_px]
        diff = round(100.0 - sum(pcts), 1)
        idx_max = max(range(ncols), key=lambda i: pcts[i])
        pcts[idx_max] = round(pcts[idx_max] + diff, 1)
        tbl_min = round(min(sum_min, 1280.0))

        colgroup = "<colgroup>" + "".join(
            f'<col style="width:{pcts[i]}%"' + (f' class="{cols[i][0]}"' if cols[i][0] else "") + ">"
            for i in range(ncols)
        ) + "</colgroup>"

        cleaned = re.sub(r"<colgroup\b[^>]*>.*?</colgroup>", "", inner, flags=re.S)
        col_classes = [c[0] for c in cols]
        if any(col_classes):
            def row_repl(rm):
                r_attrs, r_inner = rm.group(1), rm.group(2)
                idx = [0]
                def cell_repl(cm):
                    ci = idx[0]
                    idx[0] += 1
                    tag, c_attrs, c_body = cm.group(1), cm.group(2), cm.group(3)
                    cc = col_classes[ci] if ci < len(col_classes) else ""
                    if cc:
                        c_attrs = _add_cls_attr(c_attrs, cc)
                    return f"<{tag}{c_attrs}>{c_body}</{tag}>"
                return f"<tr{r_attrs}>{_CELL_RE.sub(cell_repl, r_inner)}</tr>"
            cleaned = _TR_RE.sub(row_repl, cleaned)

        new_table = f'<table{attrs} data-cols="{ncols}" style="--tbl-min-w:{tbl_min}px">{colgroup}{cleaned}</table>'
        if pre_wrap and post_wrap:
            return f"{pre_wrap}{new_table}{post_wrap}"
        return f'<div class="table-wrap">{new_table}</div>'

    return _TBL_RE.sub(repl, raw_html)


def apply_kui_chrome(out_path, root, out_url, src_rel, groups):
    raw = open(out_path, encoding="utf-8").read()
    is_home = out_url in ("index.html", "README.zh-CN.html")
    zh_mode = is_zh_page(out_url)
    doc_footer = (
        '<footer class="doc-footer">'
        '<span data-en="K Programming Language" data-zh="K 编程语言">'
        + ("K 编程语言" if zh_mode else "K Programming Language")
        + "</span>"
        + (
            f'<span><span data-en="Built from" data-zh="源文件">{"源文件" if zh_mode else "Built from"}</span> '
            f'<a href="https://github.com/kense-labs/klang/blob/main/{html.escape(src_rel)}"><code>{html.escape(src_rel)}</code></a></span>'
            if src_rel else ""
        )
        + "</footer>"
    )
    klang_href = f"{root}README.zh-CN.html" if zh_mode else f"{root}index.html"
    klang_title = "返回 K 语言首页" if zh_mode else "K Language home"
    klang_word = "K 语言" if zh_mode else "K Language"
    brand_lockup = (
        '<div class="brand-split">'
        f'<a class="brand-product brand-wordmark" href="{klang_href}" '
        f'data-en-href="{root}index.html" data-zh-href="{root}README.zh-CN.html" '
        f'aria-label="{klang_title}" title="{klang_title}" '
        'data-en-title="K Language home" data-zh-title="返回 K 语言首页">'
        '<span class="brand-home" aria-hidden="true">'
        '<svg class="k-brand-emblem" width="24" height="24" viewBox="0 0 100 100" fill="none" aria-hidden="true">'
        '<defs><clipPath id="kense-bars-top">'
        '<path d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/>'
        '<path d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/>'
        '<path d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/>'
        '</clipPath></defs>'
        '<path fill="currentColor" d="M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z"/>'
        '<g fill="currentColor">'
        '<path d="M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z"/>'
        '<path d="M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z"/>'
        '<path d="M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z"/>'
        '</g>'
        '<path clip-path="url(#kense-bars-top)" fill="#4D60FD" d="M36 11H86V14.2C83.2 14.2 81.8 14.8 79.8 14.5C77.5 14.1 76.2 13.0 74.0 15.2C71.8 17.4 69.2 17.0 66.8 15.7C64.2 14.4 62.2 16.2 60.0 20.1C57.6 24.0 54.4 16.4 50.8 17.2C47.5 17.9 45.2 21.2 41.8 21.1C39.2 21.0 37.2 18.2 36 16.5Z"/>'
        '</svg>'
        '</span>'
        f'<span data-en="K Language" data-zh="K 语言">{klang_word}</span>'
        '</a>'
        '</div>'
    )
    has_playground = out_url in PLAYGROUND_PAGES or (out_url.startswith("samples/") and out_url.endswith(".k.html"))
    has_bbb = out_url in ("docs/byte_by_byte.html", "docs/zh/byte_by_byte.html")
    has_scrolly = out_url in SCROLLY_PAGES or (out_url.startswith("samples/") and out_url.endswith(".k.html"))
    extra_scripts = []
    if has_playground:
        extra_scripts.append(f'<script src="{root}playground.js?v={PLAYGROUND_VER}"></script>')
    if has_bbb:
        extra_scripts.append(f'<script src="{root}byte_by_byte.js?v={BBB_VER}"></script>')
    if has_scrolly:
        extra_scripts.append(f'<script src="{root}scrollycoding.js?v={SCROLLY_VER}"></script>')
    raw = raw.replace("<!--KUI_LAYOUT-->", "landing" if is_home else "docs")
    raw = raw.replace("<!--KUI_BRAND_LOCKUP-->", brand_lockup)
    raw = raw.replace("<!--KUI_TOPNAV-->", "")
    raw = raw.replace("<!--KUI_ACTIONS-->", render_lang_dropdown(root, out_url))
    raw = raw.replace("<!--KUI_SIDEBAR-->", render_sidebar(root, out_url, groups))
    raw = raw.replace("<!--KUI_LANDING-->", render_landing(root, zh_mode) if is_home else "")
    raw = raw.replace("<!--KUI_EXTRA_HEAD-->", "")
    raw = raw.replace("<!--KUI_EXTRA_SCRIPTS-->", "".join(extra_scripts))
    raw = raw.replace("<!--KUI_HERO-->", "")
    raw = raw.replace("<!--KUI_DOC_HEAD-->", "" if is_home else render_doc_head(root, out_url, src_rel, groups))
    raw = raw.replace("<!--KUI_SPEC_OPEN-->", render_spec_open(zh_mode) if is_home else "")
    raw = raw.replace("<!--KUI_SPEC_CLOSE-->", render_spec_close() if is_home else "")
    raw = raw.replace("<!--KUI_BODY_CLASS-->", " home-readme-body" if is_home else "")
    raw = raw.replace("<!--KUI_PAGER-->", "" if is_home else render_pager(root, out_url, groups))
    raw = raw.replace("<!--KUI_FOOTER-->", render_landing_footer(root, zh_mode, src_rel) if is_home else doc_footer)
    raw = upgrade_inline_diagrams(raw, zh_mode)
    raw = highlight_kcl_blocks(raw)
    if not is_home and not out_url.endswith(".k.html") and out_url != "LICENSE.html":
        raw = enhance_inline_code(raw, root, out_url, zh_mode)
    if has_playground:
        raw = attach_playgrounds(raw, src_rel)
    page_verified = select_page_verified(raw, zh=zh_mode) if has_playground else None
    raw = raw.replace("<!--KUI_GUIDE_BOT-->", render_asm_drawer(zh=zh_mode, verified_map=page_verified))
    if out_url == "README.zh-CN.html":
        raw = localize_zh_home_body(raw)
    if not out_url.endswith(".k.html"):
        raw = optimize_tables_html(raw)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(raw)


def pandoc(args, pandoc_exe, stdin_text=None, src=None, out=None):
    cmd = [pandoc_exe, "--from", "gfm", "--to", "html5", "--standalone",
           "--template", os.path.join(SITE, "template.html"),
           "--lua-filter", os.path.join(SITE, "links.lua"),
           "--syntax-definition", os.path.join(SITE, "klang.xml"),
           "--highlight-style", "tango"] + ASSET_ARGS + args
    if src:
        cmd.append(src)
    if out:
        cmd += ["-o", out]
    p = subprocess.run(cmd, input=stdin_text, capture_output=True, text=True, encoding="utf-8")
    if p.returncode != 0:
        sys.stderr.write(p.stderr)
        raise SystemExit("pandoc failed on %s" % (src or out))
    for line in p.stderr.split("\n"):
        if line.strip() and "highlight-style" not in line:
            sys.stderr.write(line + "\n")
    return p.stdout


def locale_vars(root, out_rel):
    zh_mode = is_zh_page(out_rel)
    doclang = "zh-CN" if zh_mode else "en"
    pagelang = "zh" if zh_mode else "en"
    vars_list = [
        "--variable", "doclang=" + doclang,
        "--variable", "pagelang=" + pagelang,
    ]
    if out_rel in EN_TO_ZH:
        vars_list += ["--variable", "alt-zh=" + root + url_quote_rel(EN_TO_ZH[out_rel])]
        vars_list += ["--variable", "alt-en=" + root + url_quote_rel(out_rel)]
    elif out_rel in ZH_TO_EN:
        vars_list += ["--variable", "alt-en=" + root + url_quote_rel(ZH_TO_EN[out_rel])]
        vars_list += ["--variable", "alt-zh=" + root + url_quote_rel(out_rel)]
    return vars_list


def build_page(src_rel, out_rel, out_dir, pandoc_exe, groups):
    src = os.path.join(ROOT, src_rel)
    out = os.path.join(out_dir, out_rel)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    text = open(src, encoding="utf-8").read()
    depth = out_rel.count("/")
    root = "../" * depth
    ptitle = title_of(text, os.path.basename(src_rel))
    tsuffix = "" if out_rel in ("index.html", "README.zh-CN.html") or ptitle.endswith("· K") else " · K"
    args = ["--toc", "--toc-depth", "3",
            "--metadata", "pagetitle=" + ptitle,
            "--variable", "titlesuffix=" + tsuffix,
            "--variable", "root=" + root,
            "--variable", "source=" + src_rel] + locale_vars(root, out_rel)
    pandoc(args, pandoc_exe, src=src, out=out)
    apply_kui_chrome(out, root, out_rel, src_rel, groups)


def build_byte_by_byte_pages(out_dir, pandoc_exe, groups):
    """Build native KUI-styled K, Byte by Byte interactive pages (EN & ZH) plus legacy redirects."""
    pairs = [
        ("docs/site/byte_by_byte.py", "docs/byte_by_byte.html", "K, Byte by Byte", False),
        ("docs/site/byte_by_byte.py", "docs/zh/byte_by_byte.html", "图解内存字节布局（K, Byte by Byte）", True),
    ]
    for src_rel, out_rel, title, zh in pairs:
        out = os.path.join(out_dir, out_rel)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        depth = out_rel.count("/")
        root = "../" * depth
        md = render_byte_by_byte(zh=zh)
        args = ["--toc", "--toc-depth", "3",
                "--metadata", "pagetitle=" + title,
                "--variable", "titlesuffix= · K",
                "--variable", "root=" + root,
                "--variable", "source=" + src_rel] + locale_vars(root, out_rel)
        html_text = pandoc(args, pandoc_exe, stdin_text=md)
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            f.write(html_text)
        apply_kui_chrome(out, root, out_rel, src_rel, groups)

    # Preserve legacy URLs under docs/html/ as instant redirects to the native KUI pages.
    redirects = [
        ("docs/html/K, Byte by Byte.html", "../byte_by_byte.html", "K, Byte by Byte"),
        ("docs/html/K, Byte by Byte (zh).html", "../zh/byte_by_byte.html", "图解内存字节布局（K, Byte by Byte）"),
    ]
    for legacy_rel, target_href, title in redirects:
        dst = os.path.join(out_dir, legacy_rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "w", encoding="utf-8", newline="\n") as f:
            f.write(
                f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
                f'<title>{html.escape(title)}</title>'
                f'<link rel="canonical" href="{target_href}">'
                f'<script>(function(){{var u="{target_href}";'
                f'if(window.top&&window.top!==window.self){{window.top.location.replace(u+"?v={BBB_VER}");}}'
                f'else{{window.location.replace(u);}}}})();</script></head>'
                f'<body><a href="{target_href}" target="_top">{html.escape(title)}</a></body></html>\n'
            )


def extract_sample_walkthrough(src_rel, text):
    """Extract structured Code Hike walkthrough steps (title, kind, line range, commentary) from a sample .k file."""
    lines = text.splitlines()
    n = len(lines)
    i = 0
    header_prose = []
    build_cmd = ""
    while i < n and (lines[i].strip().startswith("//") or lines[i].strip() == ""):
        st = lines[i].strip()
        if st.startswith("//"):
            body = st[2:].strip()
            if re.match(r"^Build and run", body, re.I):
                i += 1
                while i < n and lines[i].strip().startswith("//"):
                    cmd = lines[i].strip()[2:].strip()
                    if cmd and not build_cmd:
                        build_cmd = cmd
                    i += 1
                break
            elif body:
                header_prose.append(body)
        elif header_prose:
            break
        i += 1

    decl_re = re.compile(
        r"^(?:export\s+|extern\s+|pure\s+|spec\s+|checkfree\s+|abortfree\s+|total\s+|nowrap\s+|may_abort\s+|async\s+|recursive\s+|root\s+)*"
        r"(fn|struct|enum)\s+([A-Za-z_]\w*)"
    )
    banner_re = re.compile(r"^-{2,}\s*(.+?)\s*-{2,}$")
    steps = []
    cur_comment = []
    cur_comment_start = None
    brace_depth = 0
    idx = i
    while idx < n:
        ln = lines[idx]
        st = ln.strip()
        if brace_depth == 0:
            if st.startswith("//"):
                if cur_comment_start is None:
                    cur_comment_start = idx
                cur_comment.append(st[2:].strip())
                idx += 1
                continue
            if st == "":
                if cur_comment:
                    cur_comment = []
                    cur_comment_start = None
                idx += 1
                continue
            m = decl_re.match(st)
            if m:
                kind, name = m.group(1), m.group(2)
                start_ln = cur_comment_start if cur_comment_start is not None else idx
                end_idx = idx
                d = ln.count("{") - ln.count("}")
                while d > 0 and end_idx + 1 < n:
                    end_idx += 1
                    d += lines[end_idx].count("{") - lines[end_idx].count("}")
                # Split long functions (>26 lines) at internal top-level comment-headed sections
                if kind == "fn" and (end_idx - idx) > 26:
                    sub_starts = []
                    sub_d = 1
                    for k in range(idx + 1, end_idx):
                        ks = lines[k].strip()
                        if sub_d == 1 and ks.startswith("//") and not lines[k - 1].strip().startswith("//"):
                            clines = []
                            ck = k
                            while ck < end_idx and lines[ck].strip().startswith("//"):
                                clines.append(lines[ck].strip()[2:].strip())
                                ck += 1
                            if ck < end_idx and lines[ck].strip() != "" and not lines[ck].strip().startswith("}"):
                                sub_starts.append((k, ck, clines))
                        sub_d += lines[k].count("{") - lines[k].count("}")
                    if len(sub_starts) >= 2:
                        # Include signature + setup lines before first sub-comment if substantial
                        if sub_starts[0][0] > idx + 3:
                            setup_desc = " ".join(c for c in cur_comment if c) or f"Entry and initial setup for `{name}()`."
                            steps.append({
                                "kind": kind,
                                "title": f"{name}()",
                                "start": start_ln + 1,
                                "end": sub_starts[0][0],
                                "desc": setup_desc,
                            })
                        for si, (c0, code0, clines) in enumerate(sub_starts):
                            s_end = (sub_starts[si + 1][0] - 1) if si + 1 < len(sub_starts) else end_idx
                            while s_end > code0 and lines[s_end].strip() == "":
                                s_end -= 1
                            sub_title = f"{name} · #{si + 1}"
                            prose_parts = []
                            for cl in clines:
                                bm = banner_re.match(cl)
                                if bm:
                                    sub_title = f"{name} · {bm.group(1)}"
                                elif cl:
                                    prose_parts.append(cl)
                            desc = " ".join(prose_parts) or lines[code0].strip()
                            steps.append({
                                "kind": "section",
                                "title": sub_title,
                                "start": c0 + 1,
                                "end": s_end + 1,
                                "desc": desc,
                            })
                        cur_comment, cur_comment_start = [], None
                        idx = end_idx + 1
                        continue
                    else:
                        # Long function without multiple comment banners (e.g. 33_http_api_server.k): chunk by blank lines
                        chunks = []
                        cur_s = idx + 1
                        for k in range(idx + 1, end_idx):
                            if lines[k].strip() == "" and k > cur_s:
                                if (k - cur_s) >= 8 or (chunks and (k - chunks[-1][0]) >= 16):
                                    chunks.append((cur_s, k - 1))
                                    cur_s = k + 1
                        if cur_s < end_idx:
                            if chunks and (end_idx - cur_s) < 6:
                                chunks[-1] = (chunks[-1][0], end_idx)
                            else:
                                chunks.append((cur_s, end_idx))
                        if len(chunks) >= 2:
                            for ci, (cs, ce) in enumerate(chunks):
                                first_cm = ""
                                for k in range(cs, min(ce + 1, cs + 3)):
                                    st_k = lines[k].strip()
                                    if st_k.startswith("//"):
                                        first_cm = st_k[2:].strip()
                                        break
                                steps.append({
                                    "kind": "section",
                                    "title": f"{name} · #{ci + 1}",
                                    "start": (idx + 1) if ci == 0 else (cs + 1),
                                    "end": ce + 1,
                                    "desc": first_cm or f"Section #{ci + 1} of `{name}()` (L{cs + 1}–L{ce + 1}).",
                                })
                            cur_comment, cur_comment_start = [], None
                            idx = end_idx + 1
                            continue
                sig_line = st.split("{")[0].strip()
                prose = " ".join(c for c in cur_comment if c and not banner_re.match(c))
                if not prose:
                    prose = f"Defines `{sig_line}`."
                steps.append({
                    "kind": kind,
                    "title": f"{kind} {name}",
                    "start": start_ln + 1,
                    "end": end_idx + 1,
                    "desc": prose,
                })
                cur_comment, cur_comment_start = [], None
                idx = end_idx + 1
                continue
        brace_depth += ln.count("{") - ln.count("}")
        idx += 1

    # Fallback: if a short sample has no extracted steps, chunk by logical blank-line paragraphs
    if not steps and n > 0:
        steps.append({
            "kind": "file",
            "title": os.path.basename(src_rel),
            "start": 1,
            "end": n,
            "desc": " ".join(header_prose) or f"Complete source of `{os.path.basename(src_rel)}`.",
        })
    return " ".join(header_prose), build_cmd, steps


_ZH_SAMPLE_OVERVIEWS = None


def load_zh_sample_overviews():
    """Parse authoritative Chinese descriptions for all 35 samples from docs/zh/samples.md."""
    global _ZH_SAMPLE_OVERVIEWS
    if _ZH_SAMPLE_OVERVIEWS is not None:
        return _ZH_SAMPLE_OVERVIEWS
    out = {}
    p = os.path.join(ROOT, "docs", "zh", "samples.md")
    if os.path.exists(p):
        for ln in open(p, encoding="utf-8"):
            m = re.match(r"^\|\s*\[([^\]]+)\]\([^)]*samples/([^)]+\.k)\)\s*\|\s*(.+?)\s*\|$", ln.strip())
            if m:
                fname = m.group(2)
                desc = re.sub(r"\$([^$]+)\$", r"`\1`", m.group(3).strip())
                out[fname] = desc
    _ZH_SAMPLE_OVERVIEWS = out
    return out


_SAMPLE_KIND_I18N = {
    "fn": ("Function", "函数"),
    "struct": ("Struct", "结构体"),
    "enum": ("Enum", "枚举"),
    "section": ("Section", "分段"),
    "file": ("Source", "源码"),
}

_BANNER_ZH = {
    "values & widths": "值与位宽",
    "values and widths": "值与位宽",
    "arrays & slices": "数组与切片",
    "arrays and slices": "数组与切片",
    "control flow": "控制流",
    "references": "引用与重绑定",
    "optionals": "可选值与空安全",
    "strings": "字符串与切片",
    "structs": "结构体与默认值",
    "enums": "枚举与模式匹配",
    "generics": "泛型与推导",
    "errors": "错误处理",
    "memory": "内存与数据栈",
    "pools": "对象池与槽位复用",
    "sorting": "排序与二分查找",
    "serialization": "二进制序列化与校验",
    "networking": "网络与协议路由",
    "concurrency": "并发与线程",
    "rendering": "图形渲染与着色器",
}


def localize_sample_title_zh(kind, title):
    if kind == "section" and " · " in title:
        left, right = title.split(" · ", 1)
        r_low = right.strip().lower()
        if r_low in _BANNER_ZH:
            return f"{left} · {_BANNER_ZH[r_low]}"
        m_num = re.match(r"^#(\d+)$", right.strip())
        if m_num:
            return f"{left} · 第 {m_num.group(1)} 段"
    return title


def describe_sample_step_zh(st, lines, sample_zh_overview=""):
    """Build an accurate, natural Chinese explanation directly from the K code slice (zero raw English leakage)."""
    kind = st["kind"]
    title = st["title"]
    s1, e1 = st["start"], st["end"]
    chunk = "\n".join(lines[max(0, s1 - 1):min(len(lines), e1)])
    chunk_code = "\n".join(ln for ln in lines[max(0, s1 - 1):min(len(lines), e1)] if not ln.strip().startswith("//"))

    if kind == "struct":
        sname = title.replace("struct ", "").strip()
        fields = re.findall(r"^\s*([A-Za-z_]\w*)\s*:", chunk_code, re.M)
        if fields:
            shown = "、".join(f"`{f}`" for f in fields[:6])
            suffix = f" 等 {len(fields)} 个字段" if len(fields) > 6 else ""
            return f"定义结构体 `{sname}`（包含 {shown}{suffix}），按声明顺序紧凑平铺存储，无隐藏堆分配。"
        return f"定义结构体 `{sname}`，采用紧凑平铺值布局。"

    if kind == "enum":
        ename = title.replace("enum ", "").strip()
        variants = re.findall(r"^\s*([A-Z][A-Za-z0-9_]*)\b", chunk_code, re.M)
        if variants:
            shown = "、".join(f"`{v}`" for v in variants[:6])
            suffix = f" 等 {len(variants)} 个分支" if len(variants) > 6 else ""
            return f"定义代数枚举 `{ename}`（分支：{shown}{suffix}），配合 `match` 在编译期完成穷尽性检查。"
        return f"定义代数枚举 `{ename}`，支持按载荷变长内联存储。"

    # Detect notable K constructs & API calls used in this slice
    features = []
    if re.search(r"\bmatch\b", chunk_code):
        features.append("`match` 模式匹配")
    if re.search(r"\b(?:defer|errdefer)\b", chunk_code):
        features.append("`defer` 作用域自动清理")
    if re.search(r"\bguard\b", chunk_code):
        features.append("`guard` 提前守卫与收窄")
    if re.search(r"\.=", chunk_code):
        features.append("`.=` 引用重绑定")
    if re.search(r"\.==", chunk_code):
        features.append("`.==` 引用地址比较")
    if re.search(r"\bin\s+[A-Za-z_]\w*", chunk_code) and re.search(r"<[^>]*\bin\b[^>]*>", chunk_code):
        features.append("相对链接索引（`in` pool）")
    if re.search(r"\breturn\b[^;\n]*\bfrom\b", chunk_code):
        features.append("`return ... from` 深层提前返回")
    if re.search(r"\btask_scope\b|\bawait\b", chunk_code):
        features.append("`task_scope` 结构化异步并发")
    if re.search(r"\bthread_spawn\b|\bthread_fn\b|\bqput\b|\bqget\b", chunk_code):
        features.append("多线程任务队列与工作池")
    if re.search(r"\b(?:slot_pool|slice_pool|reusable)\b", chunk_code):
        features.append("扁平对象池/切片池槽位复用")
    if re.search(r"\bdictionary\b", chunk_code):
        features.append("零拷贝字典查找与聚合")
    if re.search(r"\b(?:bytes_of|to_bytes|from_bytes)\b", chunk_code):
        features.append("零拷贝原始字节序列化/反序列化校验")
    if re.search(r"\bextern\s+fn\b", chunk_code):
        features.append("`extern fn` C 互操作调用")
    if re.search(r"\b(?:http_server|router|cors|http_cache|net::)\b", chunk_code):
        features.append("纯 K HTTP 路由、缓存头与网络回环处理")
    if re.search(r"\b(?:sql::|crypto|pkcs8|signature|resilience|trace::|lease)\b", chunk_code):
        features.append("标准库安全/持久化/可观测性原语")
    if re.search(r"\b(?:gfx::|embed_shader|ui::|physics::)\b", chunk_code):
        features.append("原生 GPU 渲染 / UI / 物理模拟管线")
    if re.search(r"\b(?:sort|stable_sort|heap_push|heap_pop)\b", chunk_code):
        features.append("原地排序/堆调度操作")
    if re.search(r"\b(?:for|while|loop)\b", chunk_code) and len(features) < 2:
        features.append("紧凑循环遍历与边界检查消除")
    if re.search(r"\bassert\s*\(", chunk_code) and len(features) < 3:
        features.append("`assert` 运行期不变量断言")
    if re.search(r"\bprint\s*\(", chunk_code) and len(features) < 3:
        features.append("`print` 结果输出")

    # Extract top called functions / methods for concrete context
    calls = []
    skip_calls = {"print", "assert", "if", "for", "while", "match", "guard", "return", "str", "format"}
    for cm in re.finditer(r"\b([a-zA-Z_]\w*(?:::[a-zA-Z_]\w*)?)\s*\(", chunk_code):
        cn = cm.group(1)
        if cn not in skip_calls and cn not in calls and not cn[0].isupper():
            calls.append(cn)
        if len(calls) >= 3:
            break

    feat_str = "、".join(features[:3])
    call_str = "、".join(f"`{c}()`" for c in calls[:3])

    if kind == "fn":
        fname = title.replace("fn ", "").strip()
        if fname == "main" or fname == "main()":
            if feat_str:
                return f"主入口 `main()`（L{s1}–L{e1}）：串联 {feat_str} 完成完整示例演示。"
            return sample_zh_overview or f"主入口 `main()`（L{s1}–L{e1}），组织并运行本示例核心流程。"
        if feat_str and call_str:
            return f"函数 `{fname}`（L{s1}–L{e1}）：运用 {feat_str}，调用 {call_str} 实现该步骤逻辑。"
        if feat_str:
            return f"函数 `{fname}`（L{s1}–L{e1}）：通过 {feat_str} 实现核心计算与状态流转。"
        if call_str:
            return f"函数 `{fname}`（L{s1}–L{e1}）：封装并调用 {call_str} 完成辅助处理。"
        return f"函数 `{fname}`（L{s1}–L{e1}）：实现该模块的独立逻辑单元。"

    if kind == "section":
        zh_title = localize_sample_title_zh(kind, title)
        if feat_str and call_str:
            return f"{zh_title}（L{s1}–L{e1}）：演示 {feat_str}，并调用 {call_str} 验证运行效果。"
        if feat_str:
            return f"{zh_title}（L{s1}–L{e1}）：集中演示 {feat_str}。"
        if call_str:
            return f"{zh_title}（L{s1}–L{e1}）：执行 {call_str} 推进当前示例步骤。"
        return f"{zh_title}（L{s1}–L{e1}）：本示例的关键执行步骤，可结合右侧高亮代码逐行对照。"

    return sample_zh_overview or f"完整示例源码（L{s1}–L{e1}），右侧可查看逐行代码并点击「运行」验证输出。"


def format_inline_backticks(text):
    """Render simple `code` spans inside extracted sample commentary."""
    parts = re.split(r"(`[^`]+`)", text)
    out = []
    for p in parts:
        if len(p) >= 2 and p[0] == "`" and p[-1] == "`":
            out.append(f"<code>{html.escape(p[1:-1])}</code>")
        else:
            out.append(html.escape(p))
    return "".join(out)


def render_sample_walkthrough_html(src_rel, text):
    name = os.path.basename(src_rel)
    lines = text.splitlines()
    overview_en, build_cmd, steps = extract_sample_walkthrough(src_rel, text)
    zh_overviews = load_zh_sample_overviews()
    overview_zh = zh_overviews.get(name, "")
    run_cmd = f"k run {src_rel}"
    parts = []
    if overview_en or overview_zh:
        en_html = format_inline_backticks(overview_en or overview_zh)
        zh_html = format_inline_backticks(overview_zh or overview_en)
        parts.append(
            '<p class="k-sample-overview">'
            f'<span class="k-i18n-en">{en_html}</span>'
            f'<span class="k-i18n-zh">{zh_html}</span>'
            '</p>'
        )
    parts.append(
        '<div class="k-sample-cmdbar">'
        f'<span class="k-sample-cmd-label" data-en="Run locally" data-zh="本地运行">Run locally</span>'
        f'<code class="k-sample-cmd">{html.escape(run_cmd)}</code>'
        '</div>'
    )
    parts.append(f'<div class="k-sample-steps" data-sample-scrolly="1" data-sample-file="{html.escape(name)}">')
    for idx, st in enumerate(steps):
        en_kind, zh_kind = _SAMPLE_KIND_I18N.get(st["kind"], (st["kind"], st["kind"]))
        en_title = st["title"]
        zh_title = localize_sample_title_zh(st["kind"], en_title)
        en_desc = format_inline_backticks(st["desc"])
        zh_desc = format_inline_backticks(describe_sample_step_zh(st, lines, overview_zh))
        parts.append(
            f'<div class="k-sample-step-src" data-focus-start="{st["start"]}" data-focus-end="{st["end"]}" '
            f'data-step-kind="{html.escape(st["kind"])}" data-en-kind="{html.escape(en_kind)}" data-zh-kind="{html.escape(zh_kind)}" '
            f'data-step-title="{html.escape(en_title)}" data-en-title="{html.escape(en_title)}" data-zh-title="{html.escape(zh_title)}">'
            f'<p><span class="k-i18n-en">{en_desc}</span><span class="k-i18n-zh">{zh_desc}</span></p>'
            '</div>'
        )
    parts.append("</div>\n")
    return "\n".join(parts)


def build_source_page(src_rel, out_dir, pandoc_exe, groups):
    """A program or text file as a Code Hike scrollycoding walkthrough (for .k) or highlighted block."""
    src = os.path.join(ROOT, src_rel)
    out_rel = src_rel + ".html"
    out = os.path.join(out_dir, out_rel)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    text = open(src, encoding="utf-8").read()
    lang = "klang" if src_rel.endswith(".k") else ""
    name = os.path.basename(src_rel)
    if src_rel.startswith("samples/") and src_rel.endswith(".k"):
        walk_html = render_sample_walkthrough_html(src_rel, text)
        md = "# %s\n\n%s\n```%s\n%s\n```\n" % (name, walk_html, lang, text.rstrip("\n"))
    else:
        md = "# %s\n\n```%s\n%s\n```\n" % (name, lang, text.rstrip("\n"))
    depth = src_rel.count("/")
    root = "../" * depth
    args = ["--metadata", "pagetitle=" + name,
            "--variable", "titlesuffix= · K",
            "--variable", "root=" + root,
            "--variable", "source=" + src_rel] + locale_vars(root, out_rel)
    html_text = pandoc(args, pandoc_exe, stdin_text=md)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(html_text)
    apply_kui_chrome(out, root, out_rel, src_rel, groups)


class LinkScanner(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hrefs = []
        self.ids = set()

    def handle_starttag(self, tag, attrs):
        d = dict(attrs)
        if "id" in d:
            self.ids.add(d["id"])
        if tag == "a" and "name" in d:
            self.ids.add(d["name"])
        if tag == "a" and "href" in d:
            self.hrefs.append(d["href"])
        if tag in ("img", "link", "script") and (d.get("src") or d.get("href")):
            self.hrefs.append(d.get("src") or d.get("href"))


def check(out_dir):
    pages = {}
    for dirpath, _, files in os.walk(out_dir):
        for f in files:
            if f.endswith(".html"):
                path = os.path.join(dirpath, f)
                s = LinkScanner()
                s.feed(open(path, encoding="utf-8").read())
                pages[os.path.normpath(path)] = s
    bad = 0
    for path, s in pages.items():
        for href in s.hrefs:
            if re.match(r"^[a-z][a-z0-9+.-]*:", href):
                continue
            target, _, frag = href.partition("#")
            target = target.partition("?")[0]
            frag = html.unescape(frag)
            if target == "":
                if frag and frag not in s.ids:
                    print("%s: missing fragment #%s" % (os.path.relpath(path, out_dir), frag))
                    bad += 1
                continue
            tpath = os.path.normpath(os.path.join(os.path.dirname(path), unquote(html.unescape(target))))
            if not os.path.exists(tpath):
                print("%s: missing target %s" % (os.path.relpath(path, out_dir), href))
                bad += 1
                continue
            if frag and tpath in pages and frag not in pages[tpath].ids:
                print("%s: missing fragment %s" % (os.path.relpath(path, out_dir), href))
                bad += 1
    print("%d pages, %d broken links" % (len(pages), bad))
    return bad == 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "site"), help="output directory (default build/site)")
    ap.add_argument("--pandoc", default="pandoc", help="the pandoc executable")
    ap.add_argument("--check", action="store_true", help="verify every internal link of the built site")
    a = ap.parse_args()
    out_dir = os.path.abspath(a.out)
    if os.path.isdir(out_dir):
        shutil.rmtree(out_dir)
    os.makedirs(out_dir)

    for asset in ("style.css", "search.js", "site.js", "playground.js", "byte_by_byte.js", "scrollycoding.js"):
        shutil.copy(os.path.join(SITE, asset), os.path.join(out_dir, asset))

    fonts_dir = os.path.join(SITE, "fonts")
    if os.path.isdir(fonts_dir):
        shutil.copytree(fonts_dir, os.path.join(out_dir, "fonts"))

    sys.path.insert(0, SITE)
    from generate_search import build_index

    def file_hash(fname):
        with open(os.path.join(SITE, fname), "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()[:10]

    global PLAYGROUND_VER, BBB_VER, SCROLLY_VER
    PLAYGROUND_VER = file_hash("playground.js")
    BBB_VER = file_hash("byte_by_byte.js")
    SCROLLY_VER = file_hash("scrollycoding.js")

    ASSET_ARGS.extend([
        "--metadata", "searchfile=" + build_index(out_dir),
        "--metadata", "searchver=" + file_hash("search.js"),
        "--metadata", "stylever=" + file_hash("style.css"),
        "--metadata", "sitever=" + file_hash("site.js"),
    ])

    groups = build_sidebar_groups()

    for src_rel, out_rel in PAGES:
        if os.path.exists(os.path.join(ROOT, src_rel)):
            build_page(src_rel, out_rel, out_dir, a.pandoc, groups)
    build_byte_by_byte_pages(out_dir, a.pandoc, groups)
    for src_rel in SOURCES:
        build_source_page(src_rel, out_dir, a.pandoc, groups)
    favicon_link_tag = (
        '<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg xmlns=\'http://www.w3.org/2000/svg\' viewBox=\'0 0 100 100\' fill=\'none\'%3E'
        '%3Cstyle%3E.m%7Bfill:%230B0B0F%7D@media(prefers-color-scheme:dark)%7B.m%7Bfill:%23FCFCFC%7D%7D%3C/style%3E'
        '%3Cdefs%3E%3CclipPath id=\'c\'%3E%3Cpath d=\'M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z\'/%3E'
        '%3Cpath d=\'M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z\'/%3E'
        '%3Cpath d=\'M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z\'/%3E%3C/clipPath%3E%3C/defs%3E'
        '%3Cpath class=\'m\' d=\'M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z\'/%3E'
        '%3Cg class=\'m\'%3E%3Cpath d=\'M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z\'/%3E'
        '%3Cpath d=\'M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z\'/%3E'
        '%3Cpath d=\'M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z\'/%3E%3C/g%3E'
        '%3Cpath clip-path=\'url(%23c)\' fill=\'%234D60FD\' d=\'M36 11H86V14.2C83.2 14.2 81.8 14.8 79.8 14.5C77.5 14.1 76.2 13.0 74.0 15.2C71.8 17.4 69.2 17.0 66.8 15.7C64.2 14.4 62.2 16.2 60.0 20.1C57.6 24.0 54.4 16.4 50.8 17.2C47.5 17.9 45.2 21.2 41.8 21.1C39.2 21.0 37.2 18.2 36 16.5Z\'/%3E%3C/svg%3E">'
    )
    for rel in COPIES:
        dst = os.path.join(out_dir, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy(os.path.join(ROOT, rel), dst)
        if rel.endswith(".html") and rel.startswith("docs/html/"):
            with open(dst, encoding="utf-8") as hf:
                htxt = hf.read()
            if 'rel="icon"' not in htxt and "</head>" in htxt:
                htxt = htxt.replace("</head>", favicon_link_tag + "</head>", 1)
                with open(dst, "w", encoding="utf-8", newline="\n") as hf:
                    hf.write(htxt)
    ico_src = os.path.join(ROOT, "docs", "logo", "favicon.ico")
    if os.path.exists(ico_src):
        shutil.copy(ico_src, os.path.join(out_dir, "favicon.ico"))
    generate_dark_svgs(out_dir)
    open(os.path.join(out_dir, ".nojekyll"), "w").close()
    print("built %d pages and %d source pages into %s" % (len(PAGES), len(SOURCES), out_dir))
    if a.check and not check(out_dir):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
