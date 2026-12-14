// Complete KUI bilingual Unicode emoji catalog (0 entries, exact verbatim dataset from KUI-ref).
// Embedded directly via embed_file so search & picker run with zero runtime file I/O.

namespace kui;

import std;

let EMOJI_CATALOG_TSV: const u8[:] = embed_file("emoji_catalog.tsv");

struct EmojiEntry {
    group: i32,
    glyph: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    keywords: const u8[:],
}

fn emoji_count() -> i64 {
    var n: i64 = 0;
    for b in EMOJI_CATALOG_TSV { if b == '\n' { n += 1; } }
    n
}

// Search emojis by case-insensitive substring against English name, Chinese name, or keywords.
fn search_emojis(query: const u8[:], group_filter: i32, max_results: i64) -> EmojiEntry[>..] {
    var out: EmojiEntry[>..] = [];
    var pos: i64 = 0;
    let total = EMOJI_CATALOG_TSV.len;
    while pos < total && out.len < max_results {
        var end = pos;
        while end < total && EMOJI_CATALOG_TSV[end] != '\n' { end += 1; }
        let line = EMOJI_CATALOG_TSV[pos..end];
        pos = end + 1;
        if line.len < 4 { continue; }

        // Split 5 tab-separated columns: group, glyph, en, zh, keywords
        var tabs: i64[5] = [0; 5];
        var tc: i64 = 0;
        for i in 0..line.len {
            if line[i] == '\t' && tc < 5 {
                tabs[tc] = i;
                tc += 1;
            }
        }
        if tc < 4 { continue; }
        let grp, ok = parse_int(line[0..tabs[0]]);
        if !ok { continue; }
        if group_filter >= 0 && grp != group_filter { continue; }

        let glyph = line[tabs[0] + 1..tabs[1]];
        let en = line[tabs[1] + 1..tabs[2]];
        let zh = line[tabs[2] + 1..tabs[3]];
        let kw_end = if tc >= 5 { tabs[4] } else { line.len };
        let kw = line[tabs[3] + 1..kw_end];

        if query.len == 0 || find(en, query) >= 0 || find(zh, query) >= 0 || find(kw, query) >= 0 {
            out.push(EmojiEntry { group: grp as i32, glyph: glyph, name_en: en, name_zh: zh, keywords: kw });
        }
    }
    return out;
}
