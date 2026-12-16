"""Kense & KUI unified topbar shell, mega-menus, and appearance controls for K Language."""

import html

PRESETS = [
    ("neutral", "Neutral", "中性", 0x000000, 0xFFFFFF),
    ("blue", "Blue", "蓝色", 0x245BC4, 0x8BB4FF),
    ("violet", "Violet", "紫色", 0x7142B6, 0xBC9CFF),
    ("teal", "Teal", "青色", 0x08776D, 0x68D4C4),
    ("rose", "Rose", "玫瑰色", 0xB93C67, 0xFF94B3),
    ("amber", "Amber", "琥珀色", 0x955A08, 0xF4BE69),
]

COMPONENT_COUNT = 396


def _tr(zh, zh_text, en_text):
    return zh_text if zh else en_text


def icon_svg(name, size):
    paths = {
        "sun": '<circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/>',
        "moon": '<path d="M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401"/>',
        "palette": '<path d="M12 3a9 9 0 1 0 0 18h.9a2.2 2.2 0 0 0 1.6-3.7 1.55 1.55 0 0 1 1.1-2.65h1.5A4 4 0 0 0 21 10.55C20.65 6.25 16.65 3 12 3Z"/><g fill="currentColor" stroke="none"><circle cx="7.6" cy="11" r="1.2"/><circle cx="10.7" cy="7.8" r="1.2"/><circle cx="15.1" cy="8.2" r="1.2"/></g>',
        "check": '<path d="M5 12.5 9.5 17 19 7.5"/>',
        "back": '<path d="M5 12h14M13 5l7 7-7 7"/>',
        "github": '<path d="M15 22v-4a4.8 4.8 0 0 0-1-3.2c3.2-.4 6.5-1.6 6.5-7a5.4 5.4 0 0 0-1.5-3.8 5 5 0 0 0-.1-3.8s-1.2-.4-4 1.5a13.4 13.4 0 0 0-7 0C4.3-.2 3.1.2 3.1.2a5 5 0 0 0-.1 3.8A5.4 5.4 0 0 0 1.5 8c0 5.4 3.3 6.6 6.5 7a4.8 4.8 0 0 0-1 3.2v4"/><path d="M9 18c-4.5 1.5-4.5-2.1-6-2.5"/>',
        "search": '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.8-3.8"/>',
        "chevron": '<path d="m6 9 6 6 6-6"/>',
    }
    p = paths.get(name, paths["chevron"])
    return (
        f'<svg width="{size}" height="{size}" aria-hidden="true" viewBox="0 0 24 24" '
        f'fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">{p}</svg>'
    )


def silhouette_paths(kind):
    if kind == "kstack":
        return '<path fill="currentColor" fill-opacity="0.92" d="M32 7 55 18.5 32 30 9 18.5Z"/><path fill="currentColor" fill-opacity="0.64" d="m15.6 26.8 16.4 8.2 16.4-8.2L55 30.2 32 41.8 9 30.2Z"/><path fill="currentColor" fill-opacity="0.42" d="m15.6 38.6 16.4 8.2 16.4-8.2L55 42 32 53.6 9 42Z"/>'
    if kind == "kstudio":
        return '<path fill="currentColor" fill-opacity="0.46" fill-rule="evenodd" d="M12 11h40a6 6 0 0 1 6 6v24a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6V17a6 6 0 0 1 6-6Zm3 7v20h34V18H15Z"/><path fill="currentColor" fill-opacity="0.9" d="M21 23h9v10h-9Zm13 0h9v4h-9Zm0 6h9v4h-9ZM20 51h24l3 4H17Z"/>'
    if kind == "kui":
        return '<path fill="currentColor" fill-opacity="0.44" fill-rule="evenodd" d="M18 8h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H18A10 10 0 0 1 8 34V18A10 10 0 0 1 18 8Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V19a2 2 0 0 0-2-2H19Z"/><path fill="currentColor" fill-opacity="0.88" fill-rule="evenodd" d="M30 20h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H30a10 10 0 0 1-10-10V30a10 10 0 0 1 10-10Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V31a2 2 0 0 0-2-2H31Z"/>'
    if kind == "kfik":
        return '<path fill="currentColor" fill-opacity="0.54" d="M9 17 24 9l4.2 6.8L17.5 22v20l10.7 6.2L24 55 9 47Z"/><path fill="currentColor" fill-opacity="0.9" d="M55 17 40 9l-4.2 6.8L46.5 22v20l-10.7 6.2L40 55l15-8Z"/><path fill="currentColor" d="m32 21 10.5 11L32 43 21.5 32Z"/>'
    if kind == "krun":
        return '<path fill="currentColor" fill-opacity="0.38" d="M9 14h14l16 18-16 18H9l16-18Z"/><path fill="currentColor" fill-opacity="0.68" d="M23 14h14l16 18-16 18H23l16-18Z"/><path fill="currentColor" fill-opacity="0.95" d="m38 20 18 12-18 12 6.5-12Z"/>'
    if kind == "kbox":
        return '<path fill="currentColor" fill-opacity="0.42" d="M32 6 54 18.8 44.2 24.5 32 17.4 19.8 24.5 10 18.8Z"/><path fill="currentColor" fill-opacity="0.68" d="M10 18.8 19.8 24.5v15L32 46.6V58L10 45.2Z"/><path fill="currentColor" fill-opacity="0.92" d="M54 18.8v26.4L32 58V46.6L44.2 39.5v-15Z"/><path fill="currentColor" d="m32 23.5 7.6 4.4v8.8L32 41.1l-7.6-4.4v-8.8Z"/>'
    if kind == "ksandbox":
        return '<path fill="currentColor" fill-opacity="0.52" d="M32 6C22 9.5 12 12 10 14.2V30c0 13.5 9.5 23.2 22 28V39.6c-5.2-1.3-8.6-5.7-8.6-11.1 0-5.8 3.7-10.1 8.6-11.1Z"/><path fill="currentColor" fill-opacity="0.9" d="M32 6c10 3.5 20 6 22 8.2V30c0 13.5-9.5 23.2-22 28V39.6c5.2-1.3 8.6-5.7 8.6-11.1 0-5.8-3.7-10.1-8.6-11.1Z"/><path fill="currentColor" d="m32 23 4.8 5.5L32 34l-4.8-5.5Z"/>'
    if kind == "kfik":
        return '<path fill="#6EE7B7" d="M9 17 24 9l4.2 6.8L17.5 22v10H9Z"/><path fill="#10B981" d="M9 32h8.5v10l10.7 6.2L24 55 9 47Z"/><path fill="#34D399" d="M55 17 40 9l-4.2 6.8L46.5 22v10H55Z"/><path fill="#047857" d="M55 32h-8.5v10l-10.7 6.2L40 55l15-8Z"/><path fill="#059669" d="m32 21 10.5 11L32 43 21.5 32Z"/><path fill="#A7F3D0" d="m32 21 10.5 11H21.5Z"/><path fill="#ECFDF5" d="m32 26.8 5.2 5.2-5.2 5.2-5.2-5.2Z"/>'
    if kind == "krun":
        return '<path fill="#FDA4AF" d="M8 14h14l16 18-16 18H8l16-18Z"/><path fill="#FB7185" d="M21 14h14.5l16 18-16 18H21l16-18Z"/><path fill="#E11D48" d="m35.5 18 20.5 14-20.5 14 7.5-14Z"/><path fill="#9F1239" d="m43 32 13 0-20.5 14Z"/>'
    if kind == "kwork":
        return '<path fill="currentColor" fill-opacity="0.52" fill-rule="evenodd" d="M16 9h32a6 6 0 0 1 6 6v22H10V15a6 6 0 0 1 6-6Zm4 9h11v4.5H20V18Zm0 8h20v4.5H20V26Z"/><path fill="currentColor" fill-opacity="0.9" d="M10 40h44l5 11.5A3.5 3.5 0 0 1 55.8 56H8.2A3.5 3.5 0 0 1 5 51.5Z"/>'
    if kind == "klang":
        return '<path fill="currentColor" fill-opacity="0.9" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z"/><path fill="currentColor" fill-opacity="0.54" d="M23 29.5 40.5 9H52.5L33.5 31.5H23Z"/><path fill="currentColor" fill-opacity="0.88" d="M32.5 29.5 53.5 55H40.5L23 34V29.5Z"/>'
    if kind == "docs":
        return '<path fill="currentColor" fill-opacity="0.4" d="M18 9h28a6 6 0 0 1 6 6v34a6 6 0 0 1-6 6H18a6 6 0 0 1-6-6V15a6 6 0 0 1 6-6Z"/><path fill="currentColor" fill-opacity="0.88" d="M12 15h28a6 6 0 0 1 6 6v30a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6V21a6 6 0 0 1 6-6Z"/>'
    return '<rect x="8" y="10" width="48" height="44" rx="11" fill="currentColor" fill-opacity="0.86"/><path d="m21 24 8 8-8 8m12 0h10" stroke="var(--bg, #fff)" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/>'


def detail_paths(kind):
    if kind == "kstack":
        return '<path fill="#4F46E5" d="m9 42 23-11.4L55 42 32 53.6Z"/><path fill="#3730A3" d="m32 53.6 23-11.6v4.2L32 57.8Z"/><path fill="#6366F1" d="m9 30.2 23-11.4 23 11.4L32 41.8Z"/><path fill="#4338CA" d="m32 41.8 23-11.6v4.2L32 46Z"/><path fill="#A5B4FC" d="M32 7 55 18.5 32 30 9 18.5Z"/><path fill="#818CF8" d="m32 30 23-11.5v4.2L32 34.2Z"/><path fill="#EEF2FF" d="m32 13.4 9.2 4.6-9.2 4.6-9.2-4.6Z"/>'
    if kind == "kstudio":
        return '<rect x="7" y="10" width="50" height="36" rx="8" fill="#0F766E"/><path fill="#14B8A6" d="M15 10h34a8 8 0 0 1 8 8v5H7v-5a8 8 0 0 1 8-8Z"/><rect x="13" y="18" width="16" height="20" rx="3.5" fill="#CCFBF1"/><rect x="33" y="18" width="18" height="8.5" rx="2.5" fill="#5EEAD4"/><rect x="33" y="29.5" width="18" height="8.5" rx="2.5" fill="#99F6E4"/><path fill="#115E59" d="M24 46h16l4 7.5a2 2 0 0 1-1.8 2.9H21.8a2 2 0 0 1-1.8-2.9Z"/>'
    if kind == "kui":
        return '<path fill="#60A5FA" fill-rule="evenodd" d="M18 8h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H18A10 10 0 0 1 8 34V18A10 10 0 0 1 18 8Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V19a2 2 0 0 0-2-2H19Z"/><path fill="#2563EB" fill-rule="evenodd" d="M30 20h16a10 10 0 0 1 10 10v16a10 10 0 0 1-10 10H30a10 10 0 0 1-10-10V30a10 10 0 0 1 10-10Zm1 9a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V31a2 2 0 0 0-2-2H31Z"/><path fill="#1E3A8A" d="M35 20h9v9h-9z" opacity="0.32"/><path fill="#93C5FD" d="M35 16h9v15h-9z"/><path fill="#1D4ED8" d="M20 35h9v9h-9z"/><path fill="#DBEAFE" d="m32 27.2 4.8 4.8-4.8 4.8-4.8-4.8Z"/>'
    if kind == "kfik":
        return '<path fill="currentColor" fill-opacity="0.54" d="M9 17 24 9l4.2 6.8L17.5 22v20l10.7 6.2L24 55 9 47Z"/><path fill="currentColor" fill-opacity="0.9" d="M55 17 40 9l-4.2 6.8L46.5 22v20l-10.7 6.2L40 55l15-8Z"/><path fill="currentColor" d="m32 21 10.5 11L32 43 21.5 32Z"/>'
    if kind == "krun":
        return '<path fill="currentColor" fill-opacity="0.38" d="M9 14h14l16 18-16 18H9l16-18Z"/><path fill="currentColor" fill-opacity="0.68" d="M23 14h14l16 18-16 18H23l16-18Z"/><path fill="currentColor" fill-opacity="0.95" d="m38 20 18 12-18 12 6.5-12Z"/>'
    if kind == "kbox":
        return '<path fill="#6EE7B7" d="M32 6 54 18.8 44.2 24.5 32 17.4 19.8 24.5 10 18.8Z"/><path fill="#10B981" d="M10 18.8 19.8 24.5v15L32 46.6V58L10 45.2Z"/><path fill="#047857" d="M54 18.8v26.4L32 58V46.6L44.2 39.5v-15Z"/><path fill="#A7F3D0" d="m32 22.8 8.2 4.7-8.2 4.7-8.2-4.7Z"/><path fill="#34D399" d="m23.8 27.5 8.2 4.7v9.4l-8.2-4.7Z"/><path fill="#059669" d="m40.2 27.5-8.2 4.7v9.4l8.2-4.7Z"/>'
    if kind == "ksandbox":
        return '<path fill="#38BDF8" d="M32 6C22 9.5 12 12 10 14.2V30c0 13.5 9.5 23.2 22 28V39.6c-5.2-1.3-8.6-5.7-8.6-11.1 0-5.8 3.7-10.1 8.6-11.1Z"/><path fill="#0284C7" d="M32 6c10 3.5 20 6 22 8.2V30c0 13.5-9.5 23.2-22 28V39.6c5.2-1.3 8.6-5.7 8.6-11.1 0-5.8-3.7-10.1-8.6-11.1Z"/><path fill="#BAE6FD" d="M32 6 47 11.4 32 17.4 17 11.4Z"/><path fill="#E0F2FE" d="m32 22.8 5.2 5.7-5.2 5.7-5.2-5.7Z"/><path fill="#0369A1" d="m32 22.8 5.2 5.7-5.2 5.7Z" opacity="0.45"/>'
    if kind == "kfik":
        return '<path fill="#6EE7B7" d="M9 17 24 9l4.2 6.8L17.5 22v10H9Z"/><path fill="#10B981" d="M9 32h8.5v10l10.7 6.2L24 55 9 47Z"/><path fill="#34D399" d="M55 17 40 9l-4.2 6.8L46.5 22v10H55Z"/><path fill="#047857" d="M55 32h-8.5v10l-10.7 6.2L40 55l15-8Z"/><path fill="#059669" d="m32 21 10.5 11L32 43 21.5 32Z"/><path fill="#A7F3D0" d="m32 21 10.5 11H21.5Z"/><path fill="#ECFDF5" d="m32 26.8 5.2 5.2-5.2 5.2-5.2-5.2Z"/>'
    if kind == "krun":
        return '<path fill="#FDA4AF" d="M8 14h14l16 18-16 18H8l16-18Z"/><path fill="#FB7185" d="M21 14h14.5l16 18-16 18H21l16-18Z"/><path fill="#E11D48" d="m35.5 18 20.5 14-20.5 14 7.5-14Z"/><path fill="#9F1239" d="m43 32 13 0-20.5 14Z"/>'
    if kind == "kwork":
        return '<path fill="#FBBF24" d="M16 9h32a6 6 0 0 1 6 6v23H10V15a6 6 0 0 1 6-6Z"/><path fill="#FDE68A" d="M16 9h32a6 6 0 0 1 6 6v5H10v-5a6 6 0 0 1 6-6Z"/><path fill="#B45309" d="M10 36h44v4H10Z"/><path fill="#D97706" d="M10 39h44l5.2 11.8A3.4 3.4 0 0 1 56 55.6H8a3.4 3.4 0 0 1-3.2-4.8Z"/><path fill="#78350F" d="m19 20 6.5 5-6.5 5v-3.4l3.2-1.6-3.2-1.6Zm9.5 6.8h15v3.4h-15Z"/><rect x="24" y="45.5" width="16" height="4" rx="2" fill="#FEF3C7"/>'
    if kind == "klang":
        return '<path fill="var(--klang-stem, #18181B)" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z"/><path fill="var(--klang-cap, #52525B)" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v8H11Z"/><path fill="var(--klang-wing-top, #3F3F46)" d="M23 29.5 40.5 9H52.5L33.5 31.5H23Z"/><path fill="var(--klang-wing-bot, #09090B)" d="M32.5 29.5 53.5 55H40.5L23 34V29.5Z"/><path fill="var(--klang-fold, #000000)" d="m32.5 29.5 6.8 8.2-9.5 1.8L23 34Z"/><path fill="var(--klang-spark, #FFFFFF)" d="m27.5 27.2 4.8 4.8-4.8 4.8-4.8-4.8Z"/>'
    if kind == "docs":
        return '<rect x="17" y="8" width="34" height="42" rx="7" fill="#93C5FD"/><rect x="11" y="14" width="35" height="42" rx="7" fill="#2563EB"/><rect x="18" y="24" width="19" height="3.6" rx="1.8" fill="#EFF6FF"/><rect x="18" y="31.5" width="14" height="3.6" rx="1.8" fill="#BFDBFE"/><rect x="18" y="39" width="16.5" height="3.6" rx="1.8" fill="#93C5FD"/>'
    return '<rect x="8" y="10" width="48" height="44" rx="11" fill="#1E293B"/><path fill="#334155" d="M19 10h26a11 11 0 0 1 11 11v4H8v-4A11 11 0 0 1 19 10Z"/><path d="m20 26 8.5 7-8.5 7" stroke="#34D399" stroke-width="4.6" stroke-linecap="round" stroke-linejoin="round" fill="none"/><rect x="33" y="37" width="11" height="4.4" rx="2.2" fill="#FBBF24"/>'


def mega_logo(kind):
    return (
        f'<span class="kense-mega-logo" data-mega-logo aria-hidden="true">'
        f'<svg class="logo-silhouette" viewBox="0 0 64 64" fill="none">{silhouette_paths(kind)}</svg>'
        f'<svg class="logo-detail" viewBox="0 0 64 64" fill="none">{detail_paths(kind)}</svg>'
        f'</span>'
    )


def _bi_span(zh, zh_text, en_text, cls=""):
    c = f' class="{cls}"' if cls else ""
    cur = zh_text if zh else en_text
    return f'<span{c} data-en="{html.escape(en_text)}" data-zh="{html.escape(zh_text)}">{html.escape(cur)}</span>'


def _bi_a(zh, zh_href, en_href, inner, cls="", extra=""):
    c = f' class="{cls}"' if cls else ""
    ex = f" {extra}" if extra else ""
    cur = zh_href if zh else en_href
    return f'<a{c} href="{cur}" data-en-href="{en_href}" data-zh-href="{zh_href}"{ex}>{inner}</a>'


def render_mega_menus(root, zh):
    zh_org = "https://kense-labs.github.io"
    en_org = "https://kense-labs.github.io/en"
    klang_zh = f"{root}README.zh-CN.html"
    klang_en = f"{root}index.html"

    kui_desc_zh = f"{COMPONENT_COUNT} 个桌面与 Web 共用源码的纯 K 语言跨端 UI 组件"
    kui_desc_en = f"{COMPONENT_COUNT} pure K GPU-native controls shared by desktop and web"
    comp_zh = f"实时组件画廊（{COMPONENT_COUNT} 个）"
    comp_en = f"Component gallery ({COMPONENT_COUNT})"

    def item(logo_kind, zh_href, en_href, zh_t, en_t, zh_d, en_d, has_sub=False, target_blank=False):
        cls = "kense-mega-item kense-mega-item--has-sub" if has_sub else "kense-mega-item"
        extra = 'target="_blank" rel="noreferrer" data-mega-entry' if target_blank else "data-mega-entry"
        title_html = _bi_span(zh, zh_t, en_t, "kense-mega-title")
        desc_html = _bi_span(zh, zh_d, en_d, "kense-mega-desc")
        return _bi_a(zh, zh_href, en_href, f'{mega_logo(logo_kind)}<div class="kense-mega-copy">{title_html}{desc_html}</div>', cls, extra)

    def sub_item(zh_href, en_href, zh_t, en_t, target_blank=False):
        extra = 'target="_blank" rel="noreferrer" data-mega-entry' if target_blank else "data-mega-entry"
        return _bi_a(zh, zh_href, en_href, _bi_span(zh, zh_t, en_t, "kense-mega-title"), "kense-mega-item kense-mega-item--sub", extra)

    prod_overview = _bi_a(
        zh, f"{zh_org}/#products", f"{en_org}/#products",
        _bi_span(zh, "查看 KStack、Kfik、KStudio、KWork、KRun、KUI 与 K 语言七款核心产品", "Browse KStack, Kfik, KStudio, KWork, KRun, KUI, and K") + '<span aria-hidden="true">→</span>',
        "kense-mega-overview"
    )
    dev_overview = _bi_a(
        zh, f"{zh_org}/docs/", f"{en_org}/docs/",
        _bi_span(zh, "进入产品与技术文档中心", "Open Documentation Hub") + '<span aria-hidden="true">→</span>',
        "kense-mega-overview"
    )

    return f"""<div class="kense-mega-panel" id="kense-mega-products" data-kense-mega="products" role="region" aria-label="{_tr(zh, "Kense 核心产品", "Kense products")}" inert aria-hidden="true">
  <div class="kense-mega-head">{prod_overview}</div>
  <div class="kense-mega-grid">
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("kstack", f"{zh_org}/#products-kstack", f"{en_org}/#products-kstack", "KStack", "KStack", "40 MB 异构 GPU 算力池调度与一键模型推理服务", "40 MB heterogeneous GPU scheduler & /v1 model serving", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/kstack/", f"{en_org}/docs/kstack/", "KStack 完整文档与 MaaS 接入", "KStack documentation & MaaS API")}
        </div>
        {item("kfik", f"{zh_org}/#products-kfik", f"{en_org}/#products-kfik", "Kfik", "Kfik", "Kense OS 公共流量与 AI 网关，支持 mTLS 与多协议路由", "Public traffic & AI gateway with mTLS and MCP routing", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/kfik/", f"{en_org}/docs/kfik/", "Kfik 网关文档、ACL 与审计见证", "Kfik docs, ACL & witness guide")}
        </div>
        {item("klang", klang_zh, klang_en, "K 语言", "K Language", "100% K 自举、全仓零 C++ 的内存安全系统编程语言", "100% self-hosted (0 C++) memory-safe systems language", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/klang/", f"{en_org}/docs/klang/", "K 语言文档", "K Language docs")}
        </div>
      </div>
      <p class="kense-mega-label" data-en="Compute, Gateway &amp; K" data-zh="算力、网关与语言">{_tr(zh, "算力、网关与语言", "Compute, Gateway & K")}</p>
    </div>
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("kstudio", f"{zh_org}/#products-kstudio", f"{en_org}/#products-kstudio", "KStudio", "KStudio", "原生桌面代码编辑器与 K 语言 IDE", "Native GPUI desktop code editor & K Language IDE", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/kstudio/", f"{en_org}/docs/kstudio/", "KStudio 完整文档、快捷键与下载", "KStudio docs, IDEA keys & releases")}
        </div>
        {item("kwork", f"{zh_org}/kwork/", f"{en_org}/kwork/", "KWork", "KWork", "面向编程智能体的原生桌面工作台，集成 Git Diff、离线语音与 Office", "Native desktop for coding agents, Git diffs & Office", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/kwork/", f"{en_org}/docs/kwork/", "KWork 与 Kar 文档", "KWork & Kar docs")}
          {sub_item(f"{zh_org}/kwork/download/", f"{en_org}/kwork/download/", "下载 macOS 客户端与 Kar CLI", "Download for macOS & Kar CLI")}
        </div>
      </div>
      <p class="kense-mega-label" data-en="IDE &amp; Agent Desktop" data-zh="编辑器与工作台">{_tr(zh, "编辑器与工作台", "IDE & Agent Desktop")}</p>
    </div>
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("krun", f"{zh_org}/#products-krun", f"{en_org}/#products-krun", "KRun", "KRun", "跨平台硬件隔离 Linux 微虚拟机沙箱（1.0–1.3 ms 暖池）", "Hardware-isolated Linux microVM sandbox (WHP / HVF / KVM)", has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/krun/", f"{en_org}/docs/krun/", "KRun 完整文档、基准与 E2B 接入", "KRun docs, benchmarks & E2B")}
          {sub_item("https://github.com/kense-labs/krun/releases", "https://github.com/kense-labs/krun/releases", "GitHub 与发行版 ↗", "GitHub & releases ↗", target_blank=True)}
        </div>
        {item("kui", f"{zh_org}/kui/", f"{en_org}/kui/", "KUI", "KUI", kui_desc_zh, kui_desc_en, has_sub=True)}
        <div class="kense-mega-sub">
          {sub_item(f"{zh_org}/docs/kui/", f"{en_org}/docs/kui/", "KUI 与 KGPUI 架构文档", "KUI & KGPUI docs")}
          {sub_item(f"{zh_org}/kui/components/button/", f"{en_org}/kui/components/button/", comp_zh, comp_en)}
        </div>
      </div>
      <p class="kense-mega-label" data-en="Sandbox &amp; UI" data-zh="沙箱与界面">{_tr(zh, "沙箱与界面", "Sandbox & UI")}</p>
    </div>
  </div>
</div>
<div class="kense-mega-panel" id="kense-mega-developers" data-kense-mega="developers" role="region" aria-label="{_tr(zh, "开发者文档", "Developer docs")}" inert aria-hidden="true">
  <div class="kense-mega-head">{dev_overview}</div>
  <div class="kense-mega-grid">
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("docs", f"{zh_org}/docs/", f"{en_org}/docs/", "产品文档总览", "Product Documentation Hub", "七款核心产品的独立技术文档与架构参考", "Full guides for all 7 Kense products")}
        {item("klang", f"{zh_org}/docs/klang/", f"{en_org}/docs/klang/", "K 语言文档与工具链", "K Language Docs", "数据栈生命周期、k.kcl、多目标后端与 k 命令参考", "Data stacks, k.kcl, C/WASI/Native backends & k CLI")}
        {item("kstack", f"{zh_org}/docs/kstack/", f"{en_org}/docs/kstack/", "KStack 算力调度与 MaaS 文档", "KStack GPU & MaaS Docs", "异构 GPU 池、mTLS MaaS、Files/Batches 与灰度回滚", "Heterogeneous GPU pooling, /v1 Files/Batches & canary rollout")}
      </div>
      <p class="kense-mega-label" data-en="Documentation" data-zh="文档与架构">{_tr(zh, "文档与架构", "Documentation")}</p>
    </div>
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("kui", f"{zh_org}/docs/kui/", f"{en_org}/docs/kui/", "KUI 与 KGPUI 文档", "KUI & KGPUI Docs", "纯 K 跨端架构、延迟浮层原语与 kui add 拷贝源码", "Pure-K component architecture, overlays & kui CLI")}
        {item("cli", f"{zh_org}/kui/components/button/", f"{en_org}/kui/components/button/", comp_zh, comp_en, "直接在浏览器里点按预览并查看 K 源码", "Live KUI interactive previews and K source")}
        {item("docs", f"{zh_org}/llms.txt", f"{zh_org}/llms.txt", "llms.txt", "llms.txt", "供编程工具直接读取的纯文本组件目录", "Plain-text component index for LLM tools")}
      </div>
      <p class="kense-mega-label" data-en="UI &amp; Tooling" data-zh="组件与工具">{_tr(zh, "组件与工具", "UI & Tooling")}</p>
    </div>
    <div class="kense-mega-col" data-mega-col>
      <div class="kense-mega-highlight" aria-hidden="true"></div>
      <div class="kense-mega-list">
        {item("krun", f"{zh_org}/docs/krun/", f"{en_org}/docs/krun/", "KRun 微虚拟机文档", "KRun MicroVM Docs", "四端真实硬件基准、E2B 兼容层与 10 TLA+ / 33 Kani 验证", "WHP/HVF/KVM benchmarks, E2B drop-in & 10 TLA+ / 33 Kani")}
        {item("kfik", f"{zh_org}/docs/kfik/", f"{en_org}/docs/kfik/", "Kfik 网关文档", "Kfik Gateway Docs", "ACL 路由、Kense Key、MCP/A2A、审计见证与隔离恢复", "ACL routing, Kense Keys, MCP/A2A, witness & age recovery")}
        {item("kstudio", f"{zh_org}/docs/kstudio/", f"{en_org}/docs/kstudio/", "KStudio 编辑器文档", "KStudio & KWork Docs", "k lsp 自动发现、KCL 智能感知、IDEA 快捷键与验证门禁", "k lsp, KCL IntelliSense, IDEA shortcuts & quality gates")}
      </div>
      <p class="kense-mega-label" data-en="Platform &amp; IDE Docs" data-zh="平台与工具文档">{_tr(zh, "平台与工具文档", "Platform & IDE Docs")}</p>
    </div>
  </div>
</div>"""


def render_topnav_island(root, out_url, zh_mode, topnav_items):
    chev = icon_svg("chevron", 13)
    prod_btn = (
        '<button type="button" class="company-nav-trigger" data-kense-menu-toggle="products" '
        'aria-expanded="false" aria-controls="kense-mega-products">'
        f'{_bi_span(zh_mode, "产品", "Products")}{chev}</button>'
    )
    dev_btn = (
        '<button type="button" class="company-nav-trigger" data-kense-menu-toggle="developers" '
        'aria-expanded="false" aria-controls="kense-mega-developers">'
        f'{_bi_span(zh_mode, "开发者", "Developers")}{chev}</button>'
    )

    links = []
    for en_lbl, zh_lbl, en_tgt, zh_tgt, active_set in topnav_items:
        # Just like KUI (/kui/), clicking the top-left wordmark goes to the product landing page,
        # so skip redundant "Overview" inside the island to match KUI's crisp island layout.
        if en_lbl == "Overview":
            continue
        is_cur = out_url in active_set
        if en_lbl == "Samples" and out_url.startswith("samples/"):
            is_cur = True
        elif en_lbl == "Diagrams" and (out_url.startswith("docs/design/") or out_url.startswith("docs/zh/design/")):
            is_cur = True
        elif en_lbl == "Benchmarks" and (out_url.startswith("bench/") or out_url.startswith("docs/zh/bench/")):
            is_cur = True
        elif en_lbl == "Docs" and out_url in ("docs/architecture.html", "docs/zh/architecture.html", "docs/roadmap.html", "docs/zh/roadmap.html"):
            is_cur = True
        cur_attr = ' aria-current="page"' if is_cur else ""
        extra_cls = " company-nav-extra" if en_lbl in ("Benchmarks",) else ""
        en_href = en_tgt if en_tgt.startswith("https://") else f"{root}{en_tgt}"
        zh_href = zh_tgt if zh_tgt.startswith("https://") else f"{root}{zh_tgt}"
        href = zh_href if zh_mode else en_href
        txt = zh_lbl if zh_mode else en_lbl
        links.append(
            f'<a class="company-nav-link{extra_cls}" href="{href}" '
            f'data-en-href="{en_href}" data-zh-href="{zh_href}" '
            f'data-en="{html.escape(en_lbl)}" data-zh="{html.escape(zh_lbl)}"{cur_attr}>{html.escape(txt)}</a>'
        )

    nav_label = "主导航" if zh_mode else "Primary navigation"
    return (
        f'<nav class="nav company-nav" data-kense-nav-cluster aria-label="{nav_label}">'
        f'{prod_btn}{dev_btn}{"".join(links)}{render_mega_menus(root, zh_mode)}'
        f'</nav>'
    )


def render_actions(root, out_url, zh_mode, has_pair, en_href, zh_href):
    theme_label = _tr(zh_mode, "切换主题", "Toggle theme")
    accent_label = _tr(zh_mode, "主题色", "Accent color")
    lang_label = _tr(zh_mode, "语言", "Language")
    search_label = _tr(zh_mode, "搜索文档", "Search documentation")
    check = f'<span class="check" aria-hidden="true">{icon_svg("check", 14)}</span>'

    opts = []
    for pid, en_name, zh_name, _, _ in PRESETS:
        checked = "true" if pid == "neutral" else "false"
        opts.append(
            f'<button type="button" class="accent-option" data-accent-value="{pid}" '
            f'role="menuitemradio" tabindex="-1" aria-checked="{checked}">'
            f'<span class="swatch" style="--swatch:var(--swatch-{pid})" aria-hidden="true"></span>'
            f'{_bi_span(zh_mode, zh_name, en_name)}{check}</button>'
        )
    opts.append('<div class="accent-divider" role="separator"></div>')
    opts.append(
        '<button type="button" class="accent-option custom-option" data-accent-value="custom" '
        'role="menuitemradio" aria-checked="false" aria-controls="site-custom-accent" aria-haspopup="dialog" tabindex="-1">'
        '<span class="swatch" data-custom-swatch aria-hidden="true"></span>'
        f'{_bi_span(zh_mode, "自定义颜色", "Custom color")}'
        f'<span class="custom-end" aria-hidden="true">{check}<span class="forward">{icon_svg("chevron", 13)}</span></span>'
        '</button>'
    )

    editor = f"""<div class="editor" data-custom-accent-editor id="site-custom-accent" role="dialog" aria-labelledby="custom-accent-heading" hidden>
<div class="heading"><button type="button" class="back" data-custom-back aria-label="{_tr(zh_mode, "返回主题色", "Back to colors")}">{icon_svg("back", 16)}</button><span id="custom-accent-heading" data-en="Custom color" data-zh="自定义颜色">{_tr(zh_mode, "自定义颜色", "Custom color")}</span></div>
<div class="sv" data-sv-surface role="group" aria-label="{_tr(zh_mode, "颜色面板", "Color field")}"><span class="marker" aria-hidden="true"></span>
<input type="range" class="sr-only" data-saturation aria-label="{_tr(zh_mode, "饱和度", "Saturation")}" aria-describedby="custom-sv-help" min="0" max="100">
<input type="range" class="sr-only" data-brightness aria-label="{_tr(zh_mode, "亮度", "Brightness")}" aria-describedby="custom-sv-help" min="0" max="100"></div>
<span class="sr-only" id="custom-sv-help">{_tr(zh_mode, "左右键调整饱和度，上下键调整亮度。按住 Shift 每次调整 10%。", "Left and Right adjust saturation. Up and Down adjust brightness. Hold Shift for steps of 10%.")}</span>
<div class="values" aria-hidden="true"><span><span data-en="Saturation" data-zh="饱和度">{_tr(zh_mode, "饱和度", "Saturation")}</span> <span data-saturation-text></span></span><span><span data-en="Brightness" data-zh="亮度">{_tr(zh_mode, "亮度", "Brightness")}</span> <span data-brightness-text></span></span></div>
<label class="hue-label" for="custom-accent-hue"><span data-en="Hue" data-zh="色相">{_tr(zh_mode, "色相", "Hue")}</span> <span data-hue-text></span></label>
<input class="hue" type="range" id="custom-accent-hue" data-hue min="0" max="360" step="1">
<label class="hex-label" for="custom-accent-hex">HEX</label>
<div class="hex-row"><span class="sample" aria-hidden="true"></span><input type="text" id="custom-accent-hex" data-hex-input autocomplete="off" autocapitalize="off" spellcheck="false" aria-describedby="custom-accent-error" placeholder="#3366CC"></div>
<span class="error" id="custom-accent-error" role="status" data-hex-error hidden data-en="Enter 3 or 6 hexadecimal digits." data-zh="请输入 3 或 6 位十六进制色值。">{_tr(zh_mode, "请输入 3 或 6 位十六进制色值。", "Enter 3 or 6 hexadecimal digits.")}</span>
<div class="commands"><button type="button" class="cancel" data-custom-cancel data-en="Cancel" data-zh="取消">{_tr(zh_mode, "取消", "Cancel")}</button><button type="button" class="apply" data-custom-apply data-en="Apply" data-zh="应用">{_tr(zh_mode, "应用", "Apply")}</button></div></div>"""

    zh_checked = "true" if zh_mode else "false"
    en_checked = "false" if zh_mode else "true"
    paired_str = "true" if has_pair else "false"

    search_btn = (
        f'<button type="button" class="chip search-chip" data-search-open aria-label="{search_label}" '
        f'title="{search_label}" data-en-title="Search documentation" data-zh-title="搜索文档">'
        f'{icon_svg("search", 14)}'
        f'<span class="topbar-search-lbl" data-en="Search" data-zh="搜索">{_tr(zh_mode, "搜索", "Search")}</span>'
        f'<kbd>⌘K</kbd></button>'
    )

    theme_btn = (
        f'<button type="button" class="chip" data-theme-toggle id="k-theme-toggle" '
        f'aria-label="{theme_label}" title="{theme_label}" data-en-title="Toggle theme" data-zh-title="切换主题">'
        f'<span class="sun">{icon_svg("sun", 15)}</span><span class="moon">{icon_svg("moon", 15)}</span></button>'
    )

    accent_picker = (
        f'<div class="accent-picker" data-accent-picker>'
        f'<button type="button" class="chip accent-trigger" data-accent-trigger '
        f'aria-label="{accent_label}" title="{accent_label}" data-en-title="Accent color" data-zh-title="主题色" '
        f'aria-haspopup="menu" aria-expanded="false" aria-controls="site-accent-menu">{icon_svg("palette", 17)}</button>'
        f'<div class="accent-menu" id="site-accent-menu" data-accent-menu role="menu" aria-label="{accent_label}" inert>'
        f'<div class="accent-title" aria-hidden="true" data-en="Accent color" data-zh="主题色">{accent_label}</div>'
        f'{"".join(opts)}</div>{editor}</div>'
    )

    lang_picker = (
        f'<div class="lang" data-lang>'
        f'<button type="button" class="lang-trigger" data-lang-trigger id="k-lang-btn" '
        f'aria-haspopup="menu" aria-controls="site-lang-menu" aria-expanded="false" '
        f'aria-label="{lang_label}" title="{lang_label}" data-en-title="Language" data-zh-title="语言">'
        f'<span data-lang-label data-en="English" data-zh="中文">{_tr(zh_mode, "中文", "English")}</span>'
        f'<span class="lang-short" aria-hidden="true" data-en="EN" data-zh="中">{_tr(zh_mode, "中", "EN")}</span>'
        f'<span class="chev" aria-hidden="true"></span></button>'
        f'<ul class="lang-menu" data-lang-menu id="site-lang-menu" role="menu" aria-label="{lang_label}" hidden>'
        f'<li role="none"><a class="lang-option" href="{zh_href}" data-lang-val="zh" data-target-href="{zh_href}" data-paired="{paired_str}" hreflang="zh-CN" role="menuitemradio" aria-checked="{zh_checked}" tabindex="-1">中文</a></li>'
        f'<li role="none"><a class="lang-option" href="{en_href}" data-lang-val="en" data-target-href="{en_href}" data-paired="{paired_str}" hreflang="en" role="menuitemradio" aria-checked="{en_checked}" tabindex="-1">English</a></li>'
        f'</ul></div>'
    )

    github_cta = (
        f'<a class="cta" href="https://github.com/kense-labs/klang" target="_blank" rel="noreferrer" aria-label="GitHub">'
        f'{icon_svg("github", 15)}<span>GitHub</span></a>'
    )

    return f'<div class="actions"><div class="controls">{theme_btn}{accent_picker}{lang_picker}</div>{github_cta}</div>'
