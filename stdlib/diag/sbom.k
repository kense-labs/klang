// The K standard library: `diag.sbom` — pure-K CycloneDX 1.5 Software Bill of
// Materials (SBOM) generator with SHA-256 digest validation and JSON escaping
// backed by formally verified digest-length and hex-digit invariants.

namespace sbom;

import std;

root struct Bom {
    app_name:    u8[>..]  = [],
    app_version: u8[>..]  = [],
    str_pool:    u8[>..]  = [],
    name_offs:   i64[>..] = [],
    name_lens:   i64[>..] = [],
    ver_offs:    i64[>..] = [],
    ver_lens:    i64[>..] = [],
    purl_offs:   i64[>..] = [],
    purl_lens:   i64[>..] = [],
    sha_offs:    i64[>..] = [],
    sha_lens:    i64[>..] = [],
}

fn sbom_valid_spec_minor(minor: i64) -> bool
    ensures valid: result == (4 <= minor && minor <= 6)
{
    return 4 <= minor && minor <= 6;
}

fn sbom_is_hex_digit(c: u8) -> bool
    ensures valid: result == (('0' <= c && c <= '9') || ('a' <= c && c <= 'f') || ('A' <= c && c <= 'F'))
{
    return ('0' <= c && c <= '9') || ('a' <= c && c <= 'f') || ('A' <= c && c <= 'F');
}

fn sbom_valid_sha256_len(n: i64) -> bool
    ensures valid: result == (n == 64)
{
    return n == 64;
}

fn verify_sha256_hex(s: const u8[:]) -> bool {
    if !sbom_valid_sha256_len(s.len) { return false; }
    for c in s {
        if !sbom_is_hex_digit(c) { return false; }
    }
    return true;
}

fn init(b: Bom&, app_name: const u8[:], app_version: const u8[:]) -> bool {
    if app_name.len == 0 || app_version.len == 0 { return false; }
    b.app_name.clear(); b.app_name.append(app_name);
    b.app_version.clear(); b.app_version.append(app_version);
    b.str_pool.clear();
    b.name_offs.clear(); b.name_lens.clear();
    b.ver_offs.clear(); b.ver_lens.clear();
    b.purl_offs.clear(); b.purl_lens.clear();
    b.sha_offs.clear(); b.sha_lens.clear();
    return true;
}

fn push_str(pool: u8[>..]&, s: const u8[:]) -> i64 {
    let off = pool.len;
    if s.len > 0 { pool.append(s); }
    return off;
}

fn add_component(b: Bom&, name: const u8[:], version: const u8[:], purl: const u8[:], sha256_hex: const u8[:]) -> bool {
    if name.len == 0 || version.len == 0 || !verify_sha256_hex(sha256_hex) { return false; }
    b.name_offs.push(push_str(b.str_pool, name));
    b.name_lens.push(name.len);
    b.ver_offs.push(push_str(b.str_pool, version));
    b.ver_lens.push(version.len);
    b.purl_offs.push(push_str(b.str_pool, purl));
    b.purl_lens.push(purl.len);
    b.sha_offs.push(push_str(b.str_pool, sha256_hex));
    b.sha_lens.push(sha256_hex.len);
    return true;
}

fn component_count(b: const Bom&) -> i64 {
    return b.name_offs.len;
}

fn append_json_str(src: const u8[:], out: u8[>..]&) {
    out.push('"');
    for c in src {
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else { out.push(c); }
    }
    out.push('"');
}

fn to_cyclonedx_json(b: const Bom&, out: u8[>..]&) {
    out.append("{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.5\",\"version\":1,\"metadata\":{\"component\":{\"type\":\"application\",\"name\":");
    append_json_str(b.app_name[..], out);
    out.append(",\"version\":");
    append_json_str(b.app_version[..], out);
    out.append("}},\"components\":[");
    for i in b.name_offs.len {
        if i > 0 { out.push(','); }
        out.append("{\"type\":\"library\",\"name\":");
        let no = b.name_offs[i];
        append_json_str(b.str_pool[no..no + b.name_lens[i]], out);
        out.append(",\"version\":");
        let vo = b.ver_offs[i];
        append_json_str(b.str_pool[vo..vo + b.ver_lens[i]], out);
        if b.purl_lens[i] > 0 {
            out.append(",\"purl\":");
            let po = b.purl_offs[i];
            append_json_str(b.str_pool[po..po + b.purl_lens[i]], out);
        }
        out.append(",\"hashes\":[{\"alg\":\"SHA-256\",\"content\":");
        let so = b.sha_offs[i];
        append_json_str(b.str_pool[so..so + b.sha_lens[i]], out);
        out.append("}]}");
    }
    out.append("]}");
}
