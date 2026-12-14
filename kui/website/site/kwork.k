// Bilingual KWork official product site (`/kwork/`) and download hub (`/kwork/download/`).
// Pure-K loader for the exact KWork templates (`kwork/*.html`).

namespace kui_site;

import std;
import kui_catalog.catalog;
import .util;

fn kwork_page(site_root: const u8[:], en: bool, gpui_base: const u8[:]) -> u8[>..] {
    let fname = if en { "kwork/page_en.html" } else { "kwork/page_zh.html" };
    let tmpl = read_text(kui_catalog::path_join(site_root, fname));
    replace_all(tmpl, "{gpui_base}", gpui_base)
}

fn kwork_download_page(site_root: const u8[:], en: bool) -> u8[>..] {
    let fname = if en { "kwork/download_en.html" } else { "kwork/download_zh.html" };
    read_text(kui_catalog::path_join(site_root, fname))
}
