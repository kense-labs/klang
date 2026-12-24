// Deterministic single-file asset packer for `k build --embed <dir>`.
// Walks one or more asset directories, sorts relative POSIX paths
// lexicographically, packs them into a reproducible stored PKZIP archive
// via `archive.zip`, and emits a code-sign-safe C read-only section.

import os;
import archive.zip;
import .strutil;
import .fsutil;

fn sh_embed_bytes_lt(a: const u8[:], b: const u8[:]) -> bool {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in 0..n {
        if a[i] != b[i] { return a[i] < b[i]; }
    }
    return a.len < b.len;
}

fn sh_embed_hex_digit(n: u8) -> u8
    requires n < 16
    ensures(result >= '0' && result <= '9') || (result >= 'a' && result <= 'f')
{
    return if n < 10 { '0' + n } else { 'a' + (n - 10) };
}

fn sh_embed_find_sub(hay: const u8[:], needle: const u8[:]) -> i64
    ensures result == -1 || (result >= 0 && result + needle.len <= hay.len)
{
    if needle.len == 0 { return 0; }
    if needle.len > hay.len { return -1; }
    let limit = hay.len - needle.len;
    var i: i64 = 0;
    while i <= limit
        invariant i >= 0
    {
        var j: i64 = 0;
        while j < needle.len && hay[i + j] == needle[j]
            invariant j >= 0 && j <= needle.len
        {
            j += 1;
        }
        if j == needle.len { return i; }
        i += 1;
    }
    return -1;
}

fn sh_embed_collect_dir(
    root_dir: const u8[:],
    abs_buf:  u8[>..]&,
    abs_off:  i64[>..]&,
    abs_len:  i64[>..]&,
    rel_buf:  u8[>..]&,
    rel_off:  i64[>..]&,
    rel_len:  i64[>..]&,
    err_out:  u8[>..]&,
) -> bool {
    if !is_dir(root_dir) {
        err_out.append("--embed path is not a directory: ");
        err_out.append(root_dir);
        return false;
    }
    var stk_abs: u8[>..]  = [];
    var stk_ao:  i64[>..] = [];
    var stk_al:  i64[>..] = [];
    var stk_rel: u8[>..]  = [];
    var stk_ro:  i64[>..] = [];
    var stk_rl:  i64[>..] = [];

    stk_ao.push(stk_abs.len); stk_al.push(root_dir.len); stk_abs.append(root_dir);
    stk_ro.push(stk_rel.len); stk_rl.push(0);

    while stk_ao.len > 0 {
        let ao = stk_ao.pop(); let al = stk_al.pop();
        let ro = stk_ro.pop(); let rl = stk_rl.pop();
        var cur_abs: u8[>..] = [];
        cur_abs.append(stk_abs[ao..(ao + al)]);
        var cur_rel: u8[>..] = [];
        cur_rel.append(stk_rel[ro..(ro + rl)]);

        var entries: u8[>..] = [];
        if !list_dir(cur_abs[..], entries) {
            err_out.append("--embed failed to list directory: ");
            err_out.append(cur_abs[..]);
            return false;
        }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            let name = entries[pos..end];
            pos = end + 1;
            if name.len == 0 || sh_bytes_eq(name, ".") || sh_bytes_eq(name, "..") { continue; }
            var full: u8[>..] = [];
            fs_join_path(cur_abs[..], name, full);
            var rel: u8[>..] = [];
            if cur_rel.len > 0 {
                rel.append(cur_rel[..]);
                rel.push('/');
            }
            rel.append(name);

            let kind = stat_kind(full[..], false);
            if kind == 2 {
                stk_ao.push(stk_abs.len); stk_al.push(full.len); stk_abs.append(full[..]);
                stk_ro.push(stk_rel.len); stk_rl.push(rel.len); stk_rel.append(rel[..]);
            } else if kind == 1 {
                if !zip::is_safe_path(rel[..]) {
                    err_out.append("--embed rejected unsafe relative path: ");
                    err_out.append(rel[..]);
                    return false;
                }
                abs_off.push(abs_buf.len); abs_len.push(full.len); abs_buf.append(full[..]);
                rel_off.push(rel_buf.len); rel_len.push(rel.len); rel_buf.append(rel[..]);
            } else {
                err_out.append("--embed rejects symlinks and non-regular files: ");
                err_out.append(full[..]);
                return false;
            }
        }
    }
    return true;
}

// Pack NUL-separated `--embed` directories into a deterministic PKZIP archive
// and emit C source defining `k_embedded_assets_zip[]` in a code-sign-safe
// read-only section.
fn sh_embed_pack_dirs_c(dirs_nul: const u8[:], c_out: u8[>..]&, err_out: u8[>..]&) -> bool {
    c_out.clear();
    if dirs_nul.len == 0 { return true; }

    var abs_buf: u8[>..]  = [];
    var abs_off: i64[>..] = [];
    var abs_len: i64[>..] = [];
    var rel_buf: u8[>..]  = [];
    var rel_off: i64[>..] = [];
    var rel_len: i64[>..] = [];

    var dp: i64 = 0;
    while dp < dirs_nul.len {
        let de = sh_find_byte(dirs_nul, dp, 0);
        if de < 0 { break; }
        let dir = dirs_nul[dp..de];
        dp = de + 1;
        if dir.len == 0 { continue; }
        if !sh_embed_collect_dir(dir, abs_buf, abs_off, abs_len, rel_buf, rel_off, rel_len, err_out) {
            return false;
        }
    }

    // Deterministic lexicographical ordering of archive entries.
    let n = rel_off.len;
    var order: i64[>..] = [];
    for i in 0..n { order.push(i); }
    for i in 1..n {
        let key = order[i];
        let kr = rel_buf[rel_off[key]..(rel_off[key] + rel_len[key])];
        var j = i - 1;
        while j >= 0 {
            let oj = order[j];
            let jr = rel_buf[rel_off[oj]..(rel_off[oj] + rel_len[oj])];
            if sh_embed_bytes_lt(kr, jr) {
                order[j + 1] = oj;
                j -= 1;
            } else {
                break;
            }
        }
        order[j + 1] = key;
    }

    var zw = zip::Writer {};
    var fdata: u8[>..] = [];
    for idx in 0..n {
        let k = order[idx];
        let rp = rel_buf[rel_off[k]..(rel_off[k] + rel_len[k])];
        if idx > 0 {
            let pk = order[idx - 1];
            let prp = rel_buf[rel_off[pk]..(rel_off[pk] + rel_len[pk])];
            if sh_bytes_eq(rp, prp) {
                err_out.append("--embed duplicate asset path: ");
                err_out.append(rp);
                return false;
            }
        }
        let ap = abs_buf[abs_off[k]..(abs_off[k] + abs_len[k])];
        fdata.clear();
        if !read_file(ap, fdata) {
            err_out.append("--embed failed to read file: ");
            err_out.append(ap);
            return false;
        }
        if !zip::writer_add_stored(zw, rp, fdata[..]) {
            err_out.append("--embed failed to pack asset: ");
            err_out.append(rp);
            return false;
        }
    }

    var zbytes: u8[>..] = [];
    zip::writer_finish(zw, zbytes);

    c_out.append("\n/* ---- embedded assets (k build --embed) ---- */\n");
    c_out.append("#if defined(__APPLE__)\n");
    c_out.append("__attribute__((section(\"__DATA,__k_assets\"), used))\n");
    c_out.append("#elif defined(__ELF__) && !defined(__wasi__) && !defined(__COSMOPOLITAN__)\n");
    c_out.append("__attribute__((section(\".k_assets\"), used))\n");
    c_out.append("#elif defined(_MSC_VER)\n");
    c_out.append("#pragma section(\".kassets\", read)\n");
    c_out.append("__declspec(allocate(\".kassets\"))\n");
    c_out.append("#endif\n");
    c_out.append("static const uint8_t k_embedded_assets_zip[");
    sh_append_i64(c_out, zbytes.len);
    c_out.append("] = {\n");
    for i in 0..zbytes.len {
        if i % 16 == 0 { c_out.append("    "); }
        let b = zbytes[i];
        c_out.append("0x");
        c_out.push(sh_embed_hex_digit((b >> 4) & 0x0f));
        c_out.push(sh_embed_hex_digit(b & 0x0f));
        c_out.push(',');
        if (i % 16) == 15 || i + 1 == zbytes.len { c_out.push('\n'); }
        else { c_out.push(' '); }
    }
    c_out.append("};\n");
    return true;
}
