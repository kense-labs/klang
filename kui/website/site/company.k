// Bilingual Kense homepage and product documentation hub.
// Pure-K loader for the exact Kense company templates (`company/*.html`).

namespace kui_site;

import std;
import kui_catalog.catalog;
import .util;
import .product_docs;

fn company_page(site_root: const u8[:], en: bool, gpui_base: const u8[:]) -> u8[>..] {
    let fname = if en { "company/page_en.html" } else { "company/page_zh.html" };
    let tmpl = read_text(kui_catalog::path_join(site_root, fname));
    replace_all(tmpl, "{gpui_base}", gpui_base)
}

fn company_docs_hub(site_root: const u8[:], en: bool) -> u8[>..] {
    let fname = if en { "company/docs_en.html" } else { "company/docs_zh.html" };
    let body = read_text(kui_catalog::path_join(site_root, fname));
    str("<div class=\"kpd-shell\" data-kpd-root>", pd_docs_subbar("hub", en), body, pd_search_modal(en), "</div>")
}
