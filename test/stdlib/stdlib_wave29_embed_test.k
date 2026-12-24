// Comprehensive coverage & contract test for stdlib/embed.k (`k build --embed`).

import embed;
import archive.zip;

extern fn k_embed_register_slice(data: const u8[:]) = "k_embed_register_slice";

fn main() {
    // 1. Empty state (no assets embedded)
    assert(!embed::has_assets());
    var raw: u8[>..] = [];
    assert(!embed::archive_bytes(raw));
    assert(embed::asset_count() == 0);
    assert(!embed::exists("index.html"));
    var out: u8[>..] = [];
    assert(!embed::read_bytes("index.html", out));
    assert(!embed::read_text("index.html", out));
    var paths: u8[>..] = [];
    assert(embed::list_paths(paths) == 0);

    // 2. Pure path normalization & count helpers
    assert(embed::strip_dot_slash_offset("a/b.txt") == 0);
    assert(embed::strip_dot_slash_offset("./a/b.txt") == 2);
    assert(embed::strip_dot_slash_offset("././a/b.txt") == 4);
    assert(embed::nonneg_count(-5) == 0);
    assert(embed::nonneg_count(0) == 0);
    assert(embed::nonneg_count(42) == 42);

    var norm: u8[>..] = [];
    assert(embed::normalize_path("././static/app.js", norm));
    assert(norm[..] == "static/app.js");
    assert(!embed::normalize_path("../secret.txt", norm));
    assert(!embed::normalize_path("/abs/path.txt", norm));
    assert(!embed::normalize_path("bad\\slash.txt", norm));

    var huge: u8[>..] = [];
    for _ in 0..65540 { huge.push('a'); }
    assert(!embed::normalize_path(huge[..], norm));
    assert(!embed::exists("../secret.txt"));
    assert(!embed::read_bytes("../secret.txt", out));

    // 3. Corrupt embedded blob (exercises zip::parse failure branches)
    let corrupt: const u8[:] = "not-a-valid-zip-archive";
    k_embed_register_slice(corrupt);
    assert(embed::has_assets());
    assert(embed::archive_bytes(raw));
    assert(raw[..] == corrupt);
    assert(embed::asset_count() == 0);
    assert(!embed::exists("index.html"));
    assert(!embed::read_bytes("index.html", out));
    assert(embed::list_paths(paths) == 0);

    // 4. Valid deterministic stored PKZIP archive
    var zw = zip::Writer {};
    assert(zip::writer_add_stored(zw, "config/app.json", "{\"mode\":\"prod\"}"));
    assert(zip::writer_add_stored(zw, "index.html", "<h1>K Embed</h1>"));
    assert(zip::writer_add_stored(zw, "static/logo.bin", "\x00\x01\x02\xff"));
    var zbytes: u8[>..] = [];
    zip::writer_finish(zw, zbytes);

    k_embed_register_slice(zbytes[..]);
    assert(embed::has_assets());
    assert(embed::archive_bytes(raw));
    assert(raw.len == zbytes.len);
    assert(embed::asset_count() == 3);

    assert(embed::exists("index.html"));
    assert(embed::exists("./index.html"));
    assert(embed::exists("././config/app.json"));
    assert(!embed::exists("missing.txt"));

    assert(embed::read_text("./index.html", out));
    assert(out[..] == "<h1>K Embed</h1>");
    assert(embed::read_text("config/app.json", out));
    assert(out[..] == "{\"mode\":\"prod\"}");
    assert(embed::read_bytes("static/logo.bin", out));
    assert(out.len == 4 && out[0] == 0 && out[1] == 1 && out[2] == 2 && out[3] == 255);
    assert(!embed::read_bytes("missing.txt", out));

    assert(embed::list_paths(paths) == 3);
    assert(paths[..] == "config/app.json\nindex.html\nstatic/logo.bin");

    // Reset back to empty
    k_embed_register_slice("");
    assert(!embed::has_assets());
    print("stdlib_wave29_embed_test ok");
}
