// Bilingual Kense, KUI, and KWork site navigation and appearance controls.
// Exact 1:1 port of KUI website/site/src/shell.rs + shell/palette.rs.

namespace kui_site;

import std;
import kui_catalog.catalog;
import .util;
import .controls;
import .brand_marks;

enum SiteKind {
    Company,
    Kui,
    Kwork,
}

struct PalettePreset {
    id: const u8[:],
    en: const u8[:],
    zh: const u8[:],
    light: u32,
    dark: u32,
}

fn palette_presets() -> PalettePreset[6] {
    [
        PalettePreset { id: "neutral", en: "Neutral", zh: "中性", light: 0x000000, dark: 0xffffff },
        PalettePreset { id: "blue", en: "Blue", zh: "蓝色", light: 0x245bc4, dark: 0x8bb4ff },
        PalettePreset { id: "violet", en: "Violet", zh: "紫色", light: 0x7142b6, dark: 0xbc9cff },
        PalettePreset { id: "teal", en: "Teal", zh: "青色", light: 0x08776d, dark: 0x68d4c4 },
        PalettePreset { id: "rose", en: "Rose", zh: "玫瑰色", light: 0xb93c67, dark: 0xff94b3 },
        PalettePreset { id: "amber", en: "Amber", zh: "琥珀色", light: 0x955a08, dark: 0xf4be69 },
    ]
}

fn shell_path(en: bool) -> const u8[:] {
    if en { "/en" } else { "" }
}

fn shell_icon(name: const u8[:], size: i64) -> u8[>..] {
    var p: const u8[:] = "<path d=\"m6 9 6 6 6-6\"/>";
    if name == "sun" {
        p = "<circle cx=\"12\" cy=\"12\" r=\"4\"/><path d=\"M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41\"/>";
    } else if name == "moon" {
        p = "<path d=\"M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401\"/>";
    } else if name == "palette" {
        p = "<path d=\"M12 3a9 9 0 1 0 0 18h.9a2.2 2.2 0 0 0 1.6-3.7 1.55 1.55 0 0 1 1.1-2.65h1.5A4 4 0 0 0 21 10.55C20.65 6.25 16.65 3 12 3Z\"/><g fill=\"currentColor\" stroke=\"none\"><circle cx=\"7.6\" cy=\"11\" r=\"1.2\"/><circle cx=\"10.7\" cy=\"7.8\" r=\"1.2\"/><circle cx=\"15.1\" cy=\"8.2\" r=\"1.2\"/></g>";
    } else if name == "check" {
        p = "<path d=\"M5 12.5 9.5 17 19 7.5\"/>";
    } else if name == "back" {
        p = "<path d=\"M5 12h14M13 5l7 7-7 7\"/>";
    } else if name == "up" {
        p = "<path d=\"M12 19V5M5 12l7-7 7 7\"/>";
    } else if name == "download" {
        p = "<path d=\"M12 3v12m0 0-4.5-4.5M12 15l4.5-4.5M4 19h16\"/>";
    } else if name == "github" {
        p = "<path d=\"M15 22v-4a4.8 4.8 0 0 0-1-3.2c3.2-.4 6.5-1.6 6.5-7a5.4 5.4 0 0 0-1.5-3.8 5 5 0 0 0-.1-3.8s-1.2-.4-4 1.5a13.4 13.4 0 0 0-7 0C4.3-.2 3.1.2 3.1.2a5 5 0 0 0-.1 3.8A5.4 5.4 0 0 0 1.5 8c0 5.4 3.3 6.6 6.5 7a4.8 4.8 0 0 0-1 3.2v4\"/><path d=\"M9 18c-4.5 1.5-4.5-2.1-6-2.5\"/>";
    }
    str(
        "<svg width=\"", size, "\" height=\"", size,
        "\" aria-hidden=\"true\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\">",
        p, "</svg>"
    )
}

fn shell_mark() -> const u8[:] {
    "<span class=\"logo-swap mark\" aria-hidden=\"true\"><img class=\"light\" src=\"/assets/mark-light.png\" width=\"22\" height=\"22\" alt=\"\"><img class=\"dark\" src=\"/assets/mark-dark.png\" width=\"22\" height=\"22\" alt=\"\"></span>"
}

fn custom_editor(en: bool) -> u8[>..] {
    let custom = tr(en, "Custom color", "自定义颜色");
    let field = tr(en, "Color field", "颜色面板");
    let sat = tr(en, "Saturation", "饱和度");
    let val = tr(en, "Brightness", "亮度");
    let hue = tr(en, "Hue", "色相");
    let help = tr(
        en,
        "Left and Right adjust saturation. Up and Down adjust brightness. Hold Shift for steps of 10%.",
        "左右键调整饱和度，上下键调整亮度。按住 Shift 每次调整 10%。"
    );
    let back = ctrl_button(
        str("class=\"back\" data-custom-back aria-label=\"", tr(en, "Back to colors", "返回主题色"), "\""),
        shell_icon("back", 16)
    );
    let hex = ctrl_text("id=\"custom-accent-hex\" data-hex-input autocomplete=\"off\" autocapitalize=\"off\" spellcheck=\"false\" aria-describedby=\"custom-accent-error\" placeholder=\"#3366CC\"");
    let err = tr(en, "Enter 3 or 6 hexadecimal digits.", "请输入 3 或 6 位十六进制色值。");
    let cancel = ctrl_button("class=\"cancel\" data-custom-cancel", tr(en, "Cancel", "取消"));
    let apply = ctrl_button("class=\"apply\" data-custom-apply", tr(en, "Apply", "应用"));

    var out: u8[>..] = [];
    out.append("<div class=\"editor\" data-custom-accent-editor id=\"site-custom-accent\" role=\"dialog\" aria-labelledby=\"custom-accent-heading\" hidden>\n");
    out.append(str("<div class=\"heading\">", back, "<span id=\"custom-accent-heading\">", custom, "</span></div>\n"));
    out.append(str("<div class=\"sv\" data-sv-surface role=\"group\" aria-label=\"", field, "\"><span class=\"marker\" aria-hidden=\"true\"></span>\n"));
    out.append(str("<input type=\"range\" class=\"sr-only\" data-saturation aria-label=\"", sat, "\" aria-describedby=\"custom-sv-help\" min=\"0\" max=\"100\">\n"));
    out.append(str("<input type=\"range\" class=\"sr-only\" data-brightness aria-label=\"", val, "\" aria-describedby=\"custom-sv-help\" min=\"0\" max=\"100\"></div>\n"));
    out.append(str("<span class=\"sr-only\" id=\"custom-sv-help\">", help, "</span>\n"));
    out.append(str("<div class=\"values\" aria-hidden=\"true\"><span>", sat, " <span data-saturation-text></span></span><span>", val, " <span data-brightness-text></span></span></div>\n"));
    out.append(str("<label class=\"hue-label\" for=\"custom-accent-hue\">", hue, " <span data-hue-text></span></label>\n"));
    out.append("<input class=\"hue\" type=\"range\" id=\"custom-accent-hue\" data-hue min=\"0\" max=\"360\" step=\"1\">\n");
    out.append("<label class=\"hex-label\" for=\"custom-accent-hex\">HEX</label>\n");
    out.append(str("<div class=\"hex-row\"><span class=\"sample\" aria-hidden=\"true\"></span>", hex, "</div>\n"));
    out.append(str("<span class=\"error\" id=\"custom-accent-error\" role=\"status\" data-hex-error hidden>", err, "</span>\n"));
    out.append(str("<div class=\"commands\">", cancel, apply, "</div></div>"));
    out
}

fn shell_toolbar(en: bool) -> u8[>..] {
    let theme_label = tr(en, "Toggle theme", "切换主题");
    let accent = tr(en, "Accent color", "主题色");
    let lang = tr(en, "Language", "语言");
    let check = str("<span class=\"check\" aria-hidden=\"true\">", shell_icon("check", 14), "</span>");

    var options: u8[>..] = [];
    let presets = palette_presets();
    for i in 0..presets.len {
        let p = presets[i];
        let checked = if p.id == "neutral" { "true" } else { "false" };
        let attrs = str("class=\"accent-option\" data-accent-value=\"", p.id, "\" role=\"menuitemradio\" tabindex=\"-1\" aria-checked=\"", checked, "\"");
        let body = str("<span class=\"swatch\" style=\"--swatch:var(--swatch-", p.id, ")\" aria-hidden=\"true\"></span><span>", tr(en, p.en, p.zh), "</span>", check);
        options.append(ctrl_button(attrs, body));
    }
    options.append("<div class=\"accent-divider\" role=\"separator\"></div>");
    options.append(ctrl_button(
        "class=\"accent-option custom-option\" data-accent-value=\"custom\" role=\"menuitemradio\" aria-checked=\"false\" aria-controls=\"site-custom-accent\" aria-haspopup=\"dialog\" tabindex=\"-1\"",
        str("<span class=\"swatch\" data-custom-swatch aria-hidden=\"true\"></span><span>", tr(en, "Custom color", "自定义颜色"), "</span><span class=\"custom-end\" aria-hidden=\"true\">", check, "<span class=\"forward\">", shell_icon("chevron", 13), "</span></span>")
    ));

    let theme_btn = ctrl_button(
        str("class=\"chip\" data-theme-toggle aria-label=\"", theme_label, "\" title=\"", theme_label, "\""),
        str("<span class=\"sun\">", shell_icon("sun", 15), "</span><span class=\"moon\">", shell_icon("moon", 15), "</span>")
    );
    let trigger = ctrl_button(
        str("class=\"chip accent-trigger\" data-accent-trigger aria-label=\"", accent, "\" title=\"", accent, "\" aria-haspopup=\"menu\" aria-expanded=\"false\" aria-controls=\"site-accent-menu\""),
        shell_icon("palette", 17)
    );
    let lang_trigger = ctrl_button(
        str("class=\"lang-trigger\" data-lang-trigger aria-haspopup=\"menu\" aria-controls=\"site-lang-menu\" aria-expanded=\"false\" aria-label=\"", lang, "\" title=\"", lang, "\""),
        str("<span data-lang-label>", tr(en, "English", "中文"), "</span><span class=\"lang-short\" aria-hidden=\"true\">", tr(en, "EN", "中"), "</span><span class=\"chev\" aria-hidden=\"true\"></span>")
    );
    let zh_checked = if !en { "true" } else { "false" };
    let en_checked = if en { "true" } else { "false" };

    var out: u8[>..] = [];
    out.append(str("<div class=\"controls\">", theme_btn, "<div class=\"accent-picker\" data-accent-picker>", trigger, "\n"));
    out.append(str("<div class=\"accent-menu\" id=\"site-accent-menu\" data-accent-menu role=\"menu\" aria-label=\"", accent, "\" inert><div class=\"accent-title\" aria-hidden=\"true\">", accent, "</div>", options, "</div>\n"));
    out.append(str(custom_editor(en), "</div><div class=\"lang\" data-lang>", lang_trigger, "\n"));
    out.append(str("<ul class=\"lang-menu\" data-lang-menu id=\"site-lang-menu\" role=\"menu\" aria-label=\"", lang, "\" hidden><li role=\"none\"><a class=\"lang-option\" href=\"/\" data-locale=\"zh\" hreflang=\"zh-CN\" role=\"menuitemradio\" aria-checked=\"", zh_checked, "\" tabindex=\"-1\">中文</a></li><li role=\"none\"><a class=\"lang-option\" href=\"/en/\" data-locale=\"en\" hreflang=\"en\" role=\"menuitemradio\" aria-checked=\"", en_checked, "\" tabindex=\"-1\">English</a></li></ul>\n"));
    out.append("</div></div>");
    out
}

fn company_mega_menus(en: bool, prefix: const u8[:]) -> u8[>..] {
    let count = kui_catalog::item_count() - 1;
    let kui_desc = if en {
        str(count, " pure K GPU-native controls shared by desktop and web")
    } else {
        str(count, " 个桌面与 Web 共用源码的纯 K 语言跨端 UI 组件")
    };
    let comp_label = if en {
        str("Component gallery (", count, ")")
    } else {
        str("实时组件画廊（", count, " 个）")
    };
    let klang_site = if en { "https://kense-labs.github.io/klang/" } else { "https://kense-labs.github.io/klang/README.zh-CN.html" };
    let klang_tutorial = if en { "https://kense-labs.github.io/klang/docs/tutorial.html" } else { "https://kense-labs.github.io/klang/docs/zh/tutorial.html" };

    var out: u8[>..] = [];
    out.append(str("<div class=\"kense-mega-panel\" id=\"kense-mega-products\" data-kense-mega=\"products\" role=\"region\" aria-label=\"", tr(en, "Kense products", "Kense 核心产品"), "\" inert aria-hidden=\"true\">\n"));
    out.append(str("  <div class=\"kense-mega-head\"><a class=\"kense-mega-overview\" href=\"", prefix, "/#products\"><span>", tr(en, "Browse KStack, Kfik, KStudio, KWork, KRun, KUI, and K", "查看 KStack、Kfik、KStudio、KWork、KRun、KUI 与 K 语言七款核心产品"), "</span><span aria-hidden=\"true\">→</span></a></div>\n"));
    out.append("  <div class=\"kense-mega-grid\">\n");

    // Col 1
    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/#products-kstack\" data-mega-entry>", brand_mega_logo("kstack"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">KStack</span><span class=\"kense-mega-desc\">", tr(en, "40 MB heterogeneous GPU scheduler & /v1 model serving", "40 MB 异构 GPU 算力池调度与一键模型推理服务"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/kstack/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "KStack documentation & MaaS API", "KStack 完整文档与 MaaS 接入"), "</span></a></div>"));
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/#products-kfik\" data-mega-entry>", brand_mega_logo("kfik"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">Kfik</span><span class=\"kense-mega-desc\">", tr(en, "Public traffic & AI gateway with mTLS and MCP routing", "Kense OS 公共流量与 AI 网关，支持 mTLS 与多协议路由"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/kfik/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "Kfik docs, ACL & witness guide", "Kfik 网关文档、ACL 与审计见证"), "</span></a></div>"));
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", klang_site, "\" data-mega-entry>", brand_mega_logo("klang"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "K Language", "K 语言"), "</span><span class=\"kense-mega-desc\">", tr(en, "100% self-hosted (0 C++) memory-safe systems language", "100% K 自举、全仓零 C++ 的内存安全系统编程语言"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/klang/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "K Language docs", "K 语言文档"), "</span></a></div>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "Compute, Gateway & K", "算力、网关与语言"), "</p></div>\n"));

    // Col 2
    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/#products-kstudio\" data-mega-entry>", brand_mega_logo("kstudio"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">KStudio</span><span class=\"kense-mega-desc\">", tr(en, "Native GPUI desktop code editor & K Language IDE", "原生桌面代码编辑器与 K 语言 IDE"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/kstudio/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "KStudio docs, IDEA keys & releases", "KStudio 完整文档、快捷键与下载"), "</span></a></div>"));
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/kwork/\" data-mega-entry>", brand_mega_logo("kwork"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">KWork</span><span class=\"kense-mega-desc\">", tr(en, "Native desktop for coding agents, Git diffs & Office", "面向编程智能体的原生桌面工作台，集成 Git Diff、离线语音与 Office"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/kwork/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "KWork & Kar docs", "KWork 与 Kar 文档"), "</span></a><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/kwork/download/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "Download for macOS & Kar CLI", "下载 macOS 客户端与 Kar CLI"), "</span></a></div>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "IDE & Agent Desktop", "编辑器与工作台"), "</p></div>\n"));

    // Col 3
    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/#products-krun\" data-mega-entry>", brand_mega_logo("krun"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">KRun</span><span class=\"kense-mega-desc\">", tr(en, "Hardware-isolated Linux microVM sandbox (WHP / HVF / KVM)", "跨平台硬件隔离 Linux 微虚拟机沙箱（1.0–1.3 ms 暖池）"), "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/krun/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "KRun docs, benchmarks & E2B", "KRun 完整文档、基准与 E2B 接入"), "</span></a><a class=\"kense-mega-item kense-mega-item--sub\" href=\"https://github.com/kense-labs/krun/releases\" target=\"_blank\" rel=\"noreferrer\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "GitHub & releases ↗", "GitHub 与发行版 ↗"), "</span></a></div>"));
    out.append(str("<a class=\"kense-mega-item kense-mega-item--has-sub\" href=\"", prefix, "/kui/\" data-mega-entry>", brand_mega_logo("kui"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">KUI</span><span class=\"kense-mega-desc\">", kui_desc, "</span></div></a>"));
    out.append(str("<div class=\"kense-mega-sub\"><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/docs/kui/\" data-mega-entry><span class=\"kense-mega-title\">", tr(en, "KUI & KGPUI docs", "KUI 与 KGPUI 架构文档"), "</span></a><a class=\"kense-mega-item kense-mega-item--sub\" href=\"", prefix, "/kui/components/button/\" data-mega-entry><span class=\"kense-mega-title\">", comp_label, "</span></a></div>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "Sandbox & UI", "沙箱与界面"), "</p></div>\n"));
    out.append("  </div>\n</div>\n");

    // Developers Mega Menu
    out.append(str("<div class=\"kense-mega-panel\" id=\"kense-mega-developers\" data-kense-mega=\"developers\" role=\"region\" aria-label=\"", tr(en, "Developer docs", "开发者文档"), "\" inert aria-hidden=\"true\">\n"));
    out.append(str("  <div class=\"kense-mega-head\"><a class=\"kense-mega-overview\" href=\"", prefix, "/docs/\"><span>", tr(en, "Open Documentation Hub", "进入产品与技术文档中心"), "</span><span aria-hidden=\"true\">→</span></a></div>\n"));
    out.append("  <div class=\"kense-mega-grid\">\n");
    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/\" data-mega-entry>", brand_mega_logo("docs"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "Product Documentation Hub", "产品文档总览"), "</span><span class=\"kense-mega-desc\">", tr(en, "Full guides for all 7 Kense products", "七款核心产品的独立技术文档与架构参考"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/klang/\" data-mega-entry>", brand_mega_logo("klang"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "K Language Docs", "K 语言文档与工具链"), "</span><span class=\"kense-mega-desc\">", tr(en, "Data stacks, k.kcl, C/WASI/Native backends & k CLI", "数据栈生命周期、k.kcl、多目标后端与 k 命令参考"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/kstack/\" data-mega-entry>", brand_mega_logo("kstack"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "KStack GPU & MaaS Docs", "KStack 算力调度与 MaaS 文档"), "</span><span class=\"kense-mega-desc\">", tr(en, "Heterogeneous GPU pooling, /v1 Files/Batches & canary rollout", "异构 GPU 池、mTLS MaaS、Files/Batches 与灰度回滚"), "</span></div></a>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "Documentation", "文档与架构"), "</p></div>\n"));

    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/kui/\" data-mega-entry>", brand_mega_logo("kui"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "KUI & KGPUI Docs", "KUI 与 KGPUI 文档"), "</span><span class=\"kense-mega-desc\">", tr(en, "Pure-K component architecture, overlays & kui CLI", "纯 K 跨端架构、延迟浮层原语与 kui add 拷贝源码"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/kui/components/button/\" data-mega-entry>", brand_mega_logo("cli"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", comp_label, "</span><span class=\"kense-mega-desc\">", tr(en, "Live KUI interactive previews and K source", "直接在浏览器里点按预览并查看 K 源码"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"/llms.txt\" data-mega-entry>", brand_mega_logo("docs"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">llms.txt</span><span class=\"kense-mega-desc\">", tr(en, "Plain-text component index for LLM tools", "供编程工具直接读取的纯文本组件目录"), "</span></div></a>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "UI & Tooling", "组件与工具"), "</p></div>\n"));

    out.append("    <div class=\"kense-mega-col\" data-mega-col><div class=\"kense-mega-highlight\" aria-hidden=\"true\"></div><div class=\"kense-mega-list\">");
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/krun/\" data-mega-entry>", brand_mega_logo("krun"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "KRun MicroVM Docs", "KRun 微虚拟机文档"), "</span><span class=\"kense-mega-desc\">", tr(en, "WHP/HVF/KVM benchmarks, E2B drop-in & 10 TLA+ / 33 Kani", "四端真实硬件基准、E2B 兼容层与 10 TLA+ / 33 Kani 验证"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/kfik/\" data-mega-entry>", brand_mega_logo("kfik"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "Kfik Gateway Docs", "Kfik 网关文档"), "</span><span class=\"kense-mega-desc\">", tr(en, "ACL routing, Kense Keys, MCP/A2A, witness & age recovery", "ACL 路由、Kense Key、MCP/A2A、审计见证与隔离恢复"), "</span></div></a>"));
    out.append(str("<a class=\"kense-mega-item\" href=\"", prefix, "/docs/kstudio/\" data-mega-entry>", brand_mega_logo("kstudio"), "<div class=\"kense-mega-copy\"><span class=\"kense-mega-title\">", tr(en, "KStudio & KWork Docs", "KStudio 编辑器文档"), "</span><span class=\"kense-mega-desc\">", tr(en, "k lsp, KCL IntelliSense, IDEA shortcuts & quality gates", "k lsp 自动发现、KCL 智能感知、IDEA 快捷键与验证门禁"), "</span></div></a>"));
    out.append(str("</div><p class=\"kense-mega-label\">", tr(en, "Platform & IDE Docs", "平台与工具文档"), "</p></div>\n"));
    out.append("  </div>\n</div>");
    out
}

fn shell_header(en: bool, kind: SiteKind, landing: bool) -> u8[>..] {
    let prefix = shell_path(en);
    let prod_btn = ctrl_button(
        str("class=\"company-nav-trigger\" data-kense-menu-toggle=\"products\" aria-expanded=\"false\" aria-controls=\"kense-mega-products\" data-kense-hint=\"", tr(en, "Browse KStack, Kfik, KStudio, KWork, KRun, KUI, and K", "查看 KStack、Kfik、KStudio、KWork、KRun、KUI 与 K 语言"), "\""),
        str("<span>", tr(en, "Products", "产品"), "</span>", shell_icon("chevron", 13))
    );
    let dev_btn = ctrl_button(
        str("class=\"company-nav-trigger\" data-kense-menu-toggle=\"developers\" aria-expanded=\"false\" aria-controls=\"kense-mega-developers\" data-kense-hint=\"", tr(en, "Product docs, K language, KRun, Kfik, and KUI components", "查看文档中心、K 语言、KRun、Kfik 与 KUI 组件索引"), "\""),
        str("<span>", tr(en, "Developers", "开发者"), "</span>", shell_icon("chevron", 13))
    );
    let menus = company_mega_menus(en, prefix);
    let tb = shell_toolbar(en);
    let nav_aria = tr(en, "Primary navigation", "主导航");

    match kind {
        Company => {
            return str(
                "<div class=\"kense-nav-veil\" data-kense-nav-veil aria-hidden=\"true\"></div><header class=\"topbar company\" data-kense-topbar><div class=\"inner\"><div class=\"company-brand-group\"><a class=\"brand\" href=\"", prefix, "/\" aria-label=\"Kense\">", shell_mark(), "<span class=\"wordmark\">Kense</span></a>",
                "</div><nav class=\"nav company-nav\" data-kense-nav-cluster aria-label=\"", nav_aria, "\">", prod_btn, dev_btn,
                "<a class=\"company-nav-link company-nav-extra\" href=\"", prefix, "/#experience\" data-kense-hint=\"", tr(en, "Try the live KUI panel in your browser", "在网页里直接点按体验实时面板"), "\">", tr(en, "Live Demo", "体验"), "</a>",
                "<a class=\"company-nav-link company-nav-extra\" href=\"", prefix, "/#architecture\" data-kense-hint=\"", tr(en, "See how KStack, Kfik, KStudio, KWork, KRun, KUI, and K work together", "查看七款核心产品如何分工配合"), "\">", tr(en, "Architecture", "架构"), "</a>",
                "<a class=\"company-nav-link\" href=\"", prefix, "/docs/\">", tr(en, "Docs", "文档"), "</a>", menus,
                "</nav><div class=\"actions\">", tb, "<a class=\"cta\" href=\"https://github.com/kense-labs\" target=\"_blank\" rel=\"noreferrer\" aria-label=\"GitHub\">", shell_icon("github", 15), "<span>GitHub</span></a></div></div></header>"
            );
        },
        Kwork => {
            let dl_href = str(prefix, "/kwork/download/");
            let dl_text = tr(en, "Download", "下载");
            return str(
                "<div class=\"kense-nav-veil\" data-kense-nav-veil aria-hidden=\"true\"></div><header class=\"topbar product landing\" data-kense-topbar><div class=\"inner\"><div class=\"company-brand-group\"><div class=\"brand-split\"><a class=\"brand\" href=\"", prefix, "/\" aria-label=\"", tr(en, "Kense home", "返回 Kense 首页"), "\">", shell_mark(), "</a><a class=\"brand-product wordmark\" href=\"", prefix, "/kwork/\">KWork</a></div></div><nav class=\"nav company-nav\" data-kense-nav-cluster aria-label=\"", nav_aria, "\">", prod_btn, dev_btn,
                "<a class=\"company-nav-link company-nav-extra\" href=\"", prefix, "/kwork/#live\">", tr(en, "Workbench", "工作台"), "</a>",
                "<a class=\"company-nav-link company-nav-extra\" href=\"", prefix, "/kwork/#workflow\">", tr(en, "Workflow", "工作流"), "</a>",
                "<a class=\"company-nav-link\" data-nav=\"download\" href=\"", dl_href, "\">", dl_text, "</a>", menus,
                "</nav><div class=\"actions\">", tb, "<a class=\"cta cta-solid\" href=\"", dl_href, "\">", shell_icon("download", 14), "<span>", dl_text, "</span></a><a class=\"cta\" href=\"https://github.com/kense-labs/kwork\" target=\"_blank\" rel=\"noreferrer\" aria-label=\"GitHub\">", shell_icon("github", 15), "<span>GitHub</span></a></div></div></header>"
            );
        },
        Kui => {
            let cls = if landing { "product landing" } else { "product" };
            return str(
                "<div class=\"kense-nav-veil\" data-kense-nav-veil aria-hidden=\"true\"></div><header class=\"topbar ", cls, "\" data-kense-topbar><div class=\"inner\"><div class=\"company-brand-group\"><div class=\"brand-split\"><a class=\"brand\" href=\"", prefix, "/\" aria-label=\"", tr(en, "Kense home", "返回 Kense 首页"), "\">", shell_mark(), "</a><a class=\"brand-product wordmark\" href=\"", prefix, "/kui/\">KUI</a></div></div><nav class=\"nav company-nav\" data-kense-nav-cluster aria-label=\"", nav_aria, "\">", prod_btn, dev_btn,
                "<a class=\"company-nav-link\" data-nav=\"library\" href=\"", prefix, "/kui/library/\">", tr(en, "Library", "组件总览"), "</a>",
                "<a class=\"company-nav-link\" data-nav=\"components\" href=\"", prefix, "/kui/components/button/\">", tr(en, "Components", "组件"), "</a>",
                "<a class=\"company-nav-link\" data-nav=\"docs\" href=\"", prefix, "/kui/docs/\">", tr(en, "Docs", "文档"), "</a>",
                "<a class=\"company-nav-link\" href=\"", prefix, "/kui/ai/\">", tr(en, "AI guide", "AI 接入"), "</a>", menus,
                "</nav><div class=\"actions\">", tb, "<a class=\"cta\" href=\"https://github.com/kense-labs/KUI\" target=\"_blank\" rel=\"noreferrer\" aria-label=\"GitHub\">", shell_icon("github", 15), "<span>GitHub</span></a></div></div></header>"
            );
        },
    }
}

fn shell_footer(en: bool, kind: SiteKind) -> u8[>..] {
    let prefix = shell_path(en);
    let klang_site = if en { "https://kense-labs.github.io/klang/" } else { "https://kense-labs.github.io/klang/README.zh-CN.html" };
    let klang_tutorial = if en { "https://kense-labs.github.io/klang/docs/tutorial.html" } else { "https://kense-labs.github.io/klang/docs/zh/tutorial.html" };
    match kind {
        Company => {
            let count = kui_catalog::item_count() - 1;
            let comp = if en { str(count, " Components") } else { str(count, " 个组件画廊") };
            return str(
                "<footer class=\"footer-company-shell\"><div class=\"footer-closing-card\"><div class=\"footer-company-grid\"><div class=\"footer-company-brand\"><a class=\"footer-company-lockup\" href=\"", prefix, "/\">", shell_mark(), "<span>Kense</span></a><p class=\"footer-company-tagline\">", tr(en, "Systems programming language, GPU scheduling, AI gateway, microVM sandbox, desktop agents, and cross-platform UI.", "做系统编程语言、算力调度、AI 流量网关、微虚拟机沙箱、桌面 Agent 与跨端 UI 软件。"), "</p></div>",
                "<div class=\"footer-company-col\"><h2>", tr(en, "Core Products", "核心产品"), "</h2><ul><li><a href=\"", prefix, "/#products-kstack\">KStack</a></li><li><a href=\"", prefix, "/#products-kstudio\">KStudio</a></li><li><a href=\"", prefix, "/kwork/\">KWork</a></li><li><a href=\"", prefix, "/kui/\">KUI</a></li></ul></div>",
                "<div class=\"footer-company-col\"><h2>", tr(en, "Systems & Runtime", "语言、网关与沙箱"), "</h2><ul><li><a href=\"", klang_site, "\">", tr(en, "K Language", "K 语言"), "</a></li><li><a href=\"", prefix, "/#products-krun\">KRun</a></li><li><a href=\"https://kense-labs.github.io/kfik/\">Kfik</a></li><li><a href=\"", prefix, "/docs/\">", tr(en, "Documentation Hub", "产品文档中心"), "</a></li></ul></div>",
                "<div class=\"footer-company-col\"><h2>", tr(en, "KUI & Developers", "界面与开发者"), "</h2><ul><li><a href=\"", prefix, "/kui/components/button/\">", comp, "</a></li><li><a href=\"", prefix, "/kui/docs/installation/\">", tr(en, "KUI Installation", "KUI 安装指南"), "</a></li><li><a href=\"", prefix, "/kui/ai/\">", tr(en, "Coding-Agent Guide", "Agent 接入说明"), "</a></li><li><a href=\"/llms.txt\">llms.txt</a></li></ul></div>",
                "</div><div class=\"footer-company-legal\"><span>© Kense</span><a href=\"", prefix, "/docs/\">", tr(en, "Documentation", "产品文档中心"), "</a></div></div></footer>"
            );
        },
        Kwork => {
            return str(
                "<footer class=\"footer-company-shell\"><div class=\"footer-closing-card\"><div class=\"footer-company-grid\"><div class=\"footer-company-brand\"><a class=\"footer-company-lockup\" href=\"", prefix, "/kwork/\">", shell_mark(), "<span>KWork</span></a><p class=\"footer-company-tagline\">", tr(en, "Native desktop workbench for coding agents, unified Git diffs, offline Whisper dictation, and embedded Office.", "基于 KUI 构建的原生编程智能体工作台，集同屏 Git Diff、离线语音听写与原生 Office 套件于一体。"), "</p></div>",
                "<div class=\"footer-company-col\"><h2>KWork</h2><ul><li><a href=\"", prefix, "/kwork/download/\">", tr(en, "Download App", "下载客户端"), "</a></li><li><a href=\"", prefix, "/kwork/#live\">", tr(en, "Live Workbench", "实时工作台"), "</a></li><li><a href=\"", prefix, "/kwork/#harnesses\">", tr(en, "Supported Agents", "支持的编程智能体"), "</a></li><li><a href=\"https://github.com/kense-labs/kwork/releases\" target=\"_blank\" rel=\"noreferrer\">", tr(en, "GitHub Releases", "版本发布记录"), "</a></li></ul></div>",
                "<div class=\"footer-company-col\"><h2>", tr(en, "Open Source", "开源仓库"), "</h2><ul><li><a href=\"https://github.com/kense-labs/kwork\" target=\"_blank\" rel=\"noreferrer\">kense-labs/kwork</a></li><li><a href=\"https://github.com/kense-labs/Kar\" target=\"_blank\" rel=\"noreferrer\">kense-labs/Kar</a></li><li><a href=\"", prefix, "/kui/\">KUI</a></li><li><a href=\"/assets/kwork/LICENSE-ACP\">", tr(en, "Agent Icon Notices", "智能体图标声明"), "</a></li></ul></div>",
                "<div class=\"footer-company-col\"><h2>Kense</h2><ul><li><a href=\"", prefix, "/\">", tr(en, "Kense Home", "Kense 官网首页"), "</a></li><li><a href=\"", prefix, "/#products-kstack\">KStack</a></li><li><a href=\"", prefix, "/#products-kstudio\">KStudio</a></li><li><a href=\"", klang_site, "\">", tr(en, "K Language", "K 语言"), "</a></li></ul></div>",
                "</div><div class=\"footer-company-legal\"><span>© Kense · MIT</span><a href=\"", prefix, "/\">", tr(en, "Kense Home", "Kense 官网首页"), "</a></div></div></footer>"
            );
        },
        Kui => {
            let count = kui_catalog::item_count() - 1;
            let comp_all = if en { str("All ", count, " Components") } else { str("全部 ", count, " 个组件") };
            return str(
                "<footer class=\"footer-kui-shell\"><div class=\"footer-kui-inner\"><div class=\"footer-kui-grid\">",
                "<div class=\"footer-kui-brand\"><a class=\"footer-kui-lockup\" href=\"", prefix, "/kui/\">", shell_mark(), "<span>KUI</span></a>",
                "<p class=\"footer-kui-tagline\">", tr(en, "Agent-ready pure K UI for native desktop and web — source you own, zero lock-in.", "面向智能体、桌面端与浏览器的纯 K 组件库——源码归你所有，零外部绑定。"), "</p>",
                "<div class=\"footer-kui-social\"><a href=\"https://github.com/kense-labs/KUI\" target=\"_blank\" rel=\"noreferrer\" aria-label=\"GitHub\">", shell_icon("github", 16), "</a></div></div>",
                "<div class=\"footer-kui-col\"><h2>", tr(en, "Library", "组件库"), "</h2><ul>",
                "<li><a href=\"", prefix, "/kui/\">", tr(en, "Overview", "KUI 首页"), "</a></li>",
                "<li><a href=\"", prefix, "/kui/library/\">", comp_all, "</a></li>",
                "<li><a href=\"", prefix, "/kui/components/mission-control/\">", tr(en, "Complete Screens", "完整应用页面"), "</a></li>",
                "<li><a href=\"", prefix, "/kui/components/approval-card/\">", tr(en, "Agent Controls", "智能体组件"), "</a></li>",
                "<li><a href=\"", prefix, "/kui/components/glow-keyboard/\">", tr(en, "Illustrations & Motion", "插画与动效"), "</a></li>",
                "</ul></div>",
                "<div class=\"footer-kui-col\"><h2>", tr(en, "Docs", "文档"), "</h2><ul>",
                "<li><a href=\"", prefix, "/kui/docs/\">", tr(en, "Introduction", "组件库介绍"), "</a></li>",
                "<li><a href=\"", prefix, "/kui/docs/installation/\">", tr(en, "Installation & CLI", "安装与 CLI"), "</a></li>",
                "<li><a href=\"", prefix, "/kui/ai/\">", tr(en, "AI Agent Guide", "AI 接入指南"), "</a></li>",
                "<li><a href=\"", prefix, "/docs/kui/\">", tr(en, "KGPUI Architecture", "KGPUI 架构文档"), "</a></li>",
                "<li><a href=\"/llms.txt\">llms.txt</a></li>",
                "</ul></div>",
                "<div class=\"footer-kui-col\"><h2>", tr(en, "Kense", "Kense 生态"), "</h2><ul>",
                "<li><a href=\"", prefix, "/\">", tr(en, "Kense Home", "Kense 官网"), "</a></li>",
                "<li><a href=\"", klang_site, "\">", tr(en, "K Language", "K 语言"), "</a></li>",
                "<li><a href=\"", prefix, "/kwork/\">KWork</a></li>",
                "<li><a href=\"", prefix, "/docs/kstudio/\">KStudio</a></li>",
                "<li><a href=\"", prefix, "/docs/\">", tr(en, "All Product Docs", "全部产品文档"), "</a></li>",
                "</ul></div>",
                "</div><div class=\"footer-kui-legal\"><span>© Kense · MIT License</span><a href=\"https://github.com/kense-labs/KUI\" target=\"_blank\" rel=\"noreferrer\">github.com/kense-labs/KUI</a></div></div></footer>"
            );
        },
    }
}

fn palette_css() -> u8[>..] {
    var css: u8[>..] = [];
    css.append("html[data-theme=\"dark\"],html[data-theme=\"dark\"] body{background:#000;color:#fff;color-scheme:dark}html[data-theme=\"light\"],html[data-theme=\"light\"] body{background:#fff;color:#000;color-scheme:light}[data-preview-screen]:not([data-gpui-painted])>iframe,.live-frame:not([data-gpui-painted])>iframe,.kense-gpui-shell:not([data-gpui-painted])>.kense-gpui-frame{opacity:0.001}");
    let presets = palette_presets();
    for i in 0..presets.len {
        let p = presets[i];
        let wash = if p.id == "neutral" { "0" } else { "16" };
        let lh = format_hex6(p.light);
        let dh = format_hex6(p.dark);
        css.append(str(
            ":root,[data-kui-surface=\"light\"]{--swatch-", p.id, ":#", lh, "}",
            "html[data-theme=\"dark\"],[data-kui-surface=\"dark\"]{--swatch-", p.id, ":#", dh, "}",
            "html[data-accent=\"", p.id, "\"]{--accent-light:#", lh, ";--accent-dark:#", dh, ";--accent-wash:", wash, "%}"
        ));
    }
    css
}

fn shell_wrap(
    body: const u8[:],
    title: const u8[:],
    description: const u8[:],
    canonical: const u8[:],
    en: bool,
    kind: SiteKind,
    appearance_js: const u8[:],
) -> u8[>..] {
    let kui_landing = kind == SiteKind.Kui && title == "KUI";
    let landing = kui_landing || kind == SiteKind.Kwork;
    let esc_desc = esc(description);
    let esc_canon = esc(canonical);
    let esc_title = esc(title);
    let full_title = if kind != SiteKind.Kui || kui_landing { str(esc_title) } else { str(esc_title, " · KUI") };
    let content = if kui_landing { str("<main class=\"product-landing\">", body, "</main>") } else { str(body) };
    let show_footer = kind != SiteKind.Kui || kui_landing;
    let back_lbl = tr(en, "Back to top", "回到顶部");
    let back_btn = ctrl_button(
        str("class=\"back-top\" data-back-top aria-label=\"", back_lbl, "\" title=\"", back_lbl, "\" aria-hidden=\"true\" tabindex=\"-1\""),
        shell_icon("up", 18)
    );

    var out: u8[>..] = [];
    out.append(str(
        "<!doctype html><html lang=\"", tr(en, "en", "zh-CN"),
        "\" data-theme=\"light\" data-accent=\"neutral\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>",
        full_title, "</title><meta name=\"description\" content=\"", esc_desc,
        "\"><link rel=\"canonical\" href=\"", esc_canon,
        "\"><meta name=\"theme-color\" content=\"#ffffff\"><link rel=\"icon\" href=\"/favicon.ico\" sizes=\"any\"><link rel=\"icon\" type=\"image/png\" href=\"/assets/icon.png\"><link rel=\"llms\" href=\"/llms.txt\"><style>",
        palette_css(), "</style><script>", appearance_js,
        "</script><!--site-assets--></head><body><div class=\"site-shell\"><a class=\"skip-nav\" href=\"#site-content\">",
        tr(en, "Skip to content", "跳到正文"), "</a>",
        shell_header(en, kind, landing),
        "<div id=\"site-content\" tabindex=\"-1\"></div>",
        content
    ));
    if show_footer { out.append(shell_footer(en, kind)); }
    out.append(str("</div>", back_btn, "</body></html>"));
    out
}
