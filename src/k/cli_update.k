// Self-hosted `k update` command, platform detection, downloader, archive
// extractor, in-process streaming SHA-256 verification, atomic directory swap
// with rollback, GitHub Release JSON tag extractor, and status renderer,
// migrated from src/cli_update.h.

import os;
import json;
import hex;
import crypto.ed25519;
import .strutil;
import .fsutil;
import .sha256;

fn sh_update_trim(s: const u8[:], out: u8[>..]&) {
    let a, b = sh_trim_bounds(s);
    out.append(s[a..b]);
}

// Selects release archive filename for (platform, profile, version).
// Emits NUL-delimited `asset\0note\0err\0` into `out`. Returns true on success.
fn sh_select_update_asset(out: u8[>..]&, platform: const u8[:], profile: const u8[:], version: const u8[:]) -> bool {
    var key: u8[>..] = [];
    key.append(platform);
    key.push(':');
    key.append(profile);

    var asset: u8[>..] = [];
    var note:  u8[>..] = [];
    var err:   u8[>..] = [];
    var ok = true;

    if sh_bytes_eq(key[..], "macos-arm64:default") {
        asset.append("klang-"); asset.append(version); asset.append("-macos-arm64.tar.gz");
    } else if sh_bytes_eq(key[..], "macos-arm64:core") {
        asset.append("klang-"); asset.append(version); asset.append("-macos-arm64-core.tar.gz");
    } else if sh_bytes_eq(key[..], "macos-x64:default") {
        asset.append("klang-"); asset.append(version); asset.append("-macos-x64.tar.gz");
    } else if sh_bytes_eq(key[..], "linux-x64:default") {
        asset.append("klang-"); asset.append(version); asset.append("-linux-x64.tar.gz");
    } else if sh_bytes_eq(key[..], "linux-x64:core") {
        asset.append("klang-"); asset.append(version); asset.append("-linux-x64-core.tar.gz");
    } else if sh_bytes_eq(key[..], "linux-arm64:default") {
        note.append("linux-arm64 publishes the core archive; selecting linux-arm64-core");
        asset.append("klang-"); asset.append(version); asset.append("-linux-arm64-core.tar.gz");
    } else if sh_bytes_eq(key[..], "linux-arm64:core") {
        asset.append("klang-"); asset.append(version); asset.append("-linux-arm64-core.tar.gz");
    } else if sh_bytes_eq(key[..], "windows-x64:default") {
        asset.append("klang-"); asset.append(version); asset.append("-windows-x64.zip");
    } else if sh_bytes_eq(profile, "default") || sh_bytes_eq(profile, "core") {
        ok = false;
        err.append("profile '"); err.append(profile); err.append("' is not published for "); err.append(platform);
    } else {
        ok = false;
        err.append("invalid profile '"); err.append(profile); err.append("' (expected default or core)");
    }

    out.append(asset[..]);
    out.push(0);
    out.append(note[..]);
    out.push(0);
    out.append(err[..]);
    out.push(0);
    ok
}

fn sh_extract_release_tag_obj(n: json::Node?, out: u8[>..]&) -> bool {
    guard n else { return false; }
    match n.val {
        Obj => {},
        _ => { return false; },
    }
    let draft = json::member(n, "draft");
    let is_draft, has_draft = json::as_bool(draft);
    if has_draft && is_draft { return false; }
    let tag_node = json::member(n, "tag_name");
    let tag, has_tag = json::as_string(tag_node);
    if !has_tag || tag.len == 0 { return false; }
    out.append(tag);
    true
}

// Extracts the first non-draft `tag_name` from a GitHub Releases JSON response.
fn sh_extract_first_release_tag(json_text: const u8[:], out: u8[>..]&) -> bool {
    var doc:     json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    let root, err = json::parse(json_text, doc, decoded);
    if err.len > 0 { return false; }
    guard root else { return false; }
    match root.val {
        Obj => {
            return sh_extract_release_tag_obj(root, out);
        },
        Arr => {
            var c = root.first;
            while c {
                if sh_extract_release_tag_obj(c, out) { return true; }
                c .= c.next;
            }
            return false;
        },
        _ => { return false; },
    }
}

// Finds the lowercase SHA-256 hex digest for `asset_name` in a SHA256SUMS file.
fn sh_lookup_checksum_in_sums(sums_text: const u8[:], asset_name: const u8[:], out: u8[>..]&) -> bool {
    var pos: i64 = 0;
    while pos < sums_text.len {
        var end = sh_find_byte(sums_text, pos, '\n');
        if end < 0 { end = sums_text.len; }
        let la, lb = sh_trim_bounds(sums_text[pos..end]);
        let line = sums_text[(pos + la)..(pos + lb)];
        pos = end + 1;
        if line.len == 0 || line[0] == '#' { continue; }
        var sp: i64 = -1;
        for i in 0..line.len {
            if line[i] == ' ' || line[i] == '\t' {
                sp = i;
                break;
            }
        }
        if sp < 0 { continue; }
        let hash = line[0..sp];
        let na, nb = sh_trim_bounds(line[(sp + 1)..line.len]);
        var nstart = sp + 1 + na;
        let nend = sp + 1 + nb;
        if nstart < nend && line[nstart] == '*' { nstart += 1; }
        if nend - nstart >= 2 && line[nstart] == '.' && line[nstart + 1] == '/' { nstart += 2; }
        if sh_bytes_eq(line[nstart..nend], asset_name) {
            for i in 0..hash.len {
                out.push(sh_to_lower(hash[i]));
            }
            return true;
        }
    }
    false
}

// Renders `k update` check or installed status (text or json).
// Packed: updated, up_to_date, explicit_version, current, version, installed_ver,
// sha256, platform, profile, asset, install_dir.
fn sh_render_update_status(out: u8[>..]&, as_json: bool, packed: const u8[:]) {
    var cur = ShCursor { pos: 0 };
    let updated = sh_cur_i64(packed, cur) != 0;
    let up_to_date = sh_cur_i64(packed, cur) != 0;
    let explicit_version = sh_cur_i64(packed, cur) != 0;
    let ca, cb = sh_cur_str(packed, cur);
    let va, vb = sh_cur_str(packed, cur);
    let iva, ivb = sh_cur_str(packed, cur);
    let sa, sb = sh_cur_str(packed, cur);
    let pla, plb = sh_cur_str(packed, cur);
    let pra, prb = sh_cur_str(packed, cur);
    let aa, ab = sh_cur_str(packed, cur);
    let da, db = sh_cur_str(packed, cur);

    if as_json {
        out.push('{');
        sh_json_member_str(out, false, "current_version", packed[ca..cb]);
        sh_json_member_str(out, true, "target_version", packed[va..vb]);
        if ivb > iva {
            sh_json_member_str(out, true, "installed_version", packed[iva..ivb]);
        }
        sh_json_member_bool(out, true, "up_to_date", up_to_date);
        sh_json_member_bool(out, true, "updated", updated);
        if updated {
            sh_json_member_str(out, true, "sha256", packed[sa..sb]);
        }
        sh_json_member_str(out, true, "platform", packed[pla..plb]);
        sh_json_member_str(out, true, "profile", packed[pra..prb]);
        sh_json_member_str(out, true, "asset", packed[aa..ab]);
        sh_json_member_str(out, true, "install_dir", packed[da..db]);
        out.append("}\n");
    } else if updated {
        out.append("Updated k: ");
        out.append(packed[ca..cb]);
        out.append(" -> ");
        out.append(packed[iva..ivb]);
        out.append(" (");
        out.append(packed[da..db]);
        out.append(")\n");
    } else if up_to_date {
        out.append("k is already up to date (");
        out.append(packed[va..vb]);
        out.append(")\n");
    } else {
        out.append(if explicit_version { "Requested release: " } else { "Update available: " });
        out.append(packed[ca..cb]);
        out.append(" -> ");
        out.append(packed[va..vb]);
        out.append(" (");
        out.append(packed[aa..ab]);
        out.append(")\nRun `k update` to install into ");
        out.append(packed[da..db]);
        out.push('\n');
    }
}

fn sh_sha256_file(path: const u8[:], out: u8[>..]&) -> bool {
    if stat_kind(path, true) != 1 { return false; }
    let id = os_reader::open(path);
    if id == 0 { return false; }
    defer os_reader::close(id);
    var st = ShSha256State {};
    var chunk: u8[>..] = [];
    while true {
        chunk.clear();
        let n = os_reader::read(id, chunk, 65536);
        if n < 0 { return false; }
        if n == 0 { break; }
        sh_sha256_add(st, chunk[..]);
    }
    sh_sha256_finish(st, out);
    true
}

fn sh_detect_update_platform(os_out: u8[>..]&, arch_out: u8[>..]&, plat_out: u8[>..]&, err: u8[>..]&) -> bool {
    var hos: u8[>..] = [];
    if !host_os(hos) {
        err.append("unsupported operating system for k update");
        return false;
    }
    if sh_bytes_eq(hos[..], "darwin") {
        os_out.append("macos");
    } else if sh_bytes_eq(hos[..], "linux") {
        os_out.append("linux");
    } else if sh_bytes_eq(hos[..], "windows") {
        os_out.append("windows");
    } else {
        err.append("unsupported operating system for k update");
        return false;
    }

    var ov: u8[>..] = [];
    if env("KLANG_ARCH", ov) && ov.len > 0 {
        if !sh_bytes_eq(ov[..], "arm64") && !sh_bytes_eq(ov[..], "x64") {
            err.append("invalid KLANG_ARCH '");
            err.append(ov[..]);
            err.append("' (expected arm64 or x64)");
            return false;
        }
        arch_out.append(ov[..]);
    } else {
        var harch: u8[>..] = [];
        if !host_arch(harch) {
            err.append("unsupported CPU architecture for k update");
            return false;
        }
        if sh_bytes_eq(harch[..], "arm64") {
            arch_out.append("arm64");
        } else if sh_bytes_eq(harch[..], "amd64") {
            arch_out.append("x64");
            if sh_bytes_eq(os_out[..], "macos") {
                var argv: u8[>..] = [];
                argv.append("sysctl\0-n\0sysctl.proc_translated\0\0");
                var out: u8[>..] = [];
                let code, flags = fs_run_proc_capture(argv[..], 5000, 1024, out);
                var tr: u8[>..] = [];
                sh_update_trim(out[..], tr);
                if (flags & 1) != 0 && code == 0 && sh_bytes_eq(tr[..], "1") {
                    arch_out.clear();
                    arch_out.append("arm64");
                }
            }
        } else {
            err.append("unsupported CPU architecture for k update");
            return false;
        }
    }
    plat_out.append(os_out[..]);
    plat_out.push('-');
    plat_out.append(arch_out[..]);
    true
}

fn sh_ps_single_quote(value: const u8[:], out: u8[>..]&) {
    out.push('\'');
    for i in 0..value.len {
        if value[i] == '\'' { out.push('\''); }
        out.push(value[i]);
    }
    out.push('\'');
}

fn sh_download_url_to_file(url: const u8[:], dest: const u8[:], is_api: bool, verbose: bool, err: u8[>..]&) -> bool {
    if sh_starts_with(url, "file://") {
        var raw: u8[>..] = [];
        raw.append(url[7..url.len]);
        if fs_is_win() && raw.len >= 3 && raw[0] == '/' && sh_is_alpha(raw[1]) && raw[2] == ':' {
            var trimmed: u8[>..] = [];
            trimmed.append(raw[1..raw.len]);
            raw.clear();
            raw.append(trimmed[..]);
        }
        return fs_copy_file(raw[..], dest, false, err);
    }

    var token: u8[>..] = [];
    let has_token = env("GITHUB_TOKEN", token) && token.len > 0;

    var curl: u8[>..] = [];
    if fs_find_on_path("curl", curl) {
        var auth_dir: u8[>..] = [];
        var auth_cfg: u8[>..] = [];
        defer if auth_dir.len > 0 { fs_remove_all(auth_dir[..]); }
        var argv: u8[>..] = [];
        argv.append(curl[..]); argv.push(0);
        if sh_starts_with(url, "https://") {
            argv.append("--proto\0=https\0--tlsv1.2\0");
        }
        argv.append("-fLsS\0");
        if is_api {
            argv.append("-H\0Accept: application/vnd.github+json\0");
            argv.append("-H\0User-Agent: klang-updater\0");
            if has_token && fs_make_temp_dir("k-upd-auth-", auth_dir) {
                if !fs_is_win() { let _ = chmod(auth_dir[..], 448); }
                fs_join_path(auth_dir[..], "curl.cfg", auth_cfg);
                var cfg: u8[>..] = [];
                cfg.append("header = \"Authorization: Bearer ");
                for b in token[..] {
                    if b == '\r' || b == '\n' || b == 0 { continue; }
                    if b == '\\' || b == '"' { cfg.push('\\'); }
                    cfg.push(b);
                }
                cfg.append("\"\n");
                if write_file(auth_cfg[..], cfg[..]) {
                    if !fs_is_win() { let _ = chmod(auth_cfg[..], 384); }
                    argv.append("-K\0");
                    argv.append(auth_cfg[..]);
                    argv.push(0);
                }
            }
        }
        argv.append("-o\0");
        argv.append(dest); argv.push(0);
        argv.append("--\0");
        argv.append(url); argv.push(0);
        argv.push(0);
        var out: u8[>..] = [];
        let code, flags = fs_run_proc_capture_ex(argv[..], verbose, 120000, 65536, out);
        if (flags & 1) == 0 || code != 0 {
            err.append("download failed for ");
            err.append(url);
            if out.len > 0 {
                err.append(": ");
                sh_update_trim(out[..], err);
            }
            return false;
        }
        return true;
    }

    var wget: u8[>..] = [];
    if fs_find_on_path("wget", wget) {
        var auth_dir: u8[>..] = [];
        var auth_cfg: u8[>..] = [];
        defer if auth_dir.len > 0 { fs_remove_all(auth_dir[..]); }
        var argv: u8[>..] = [];
        argv.append(wget[..]); argv.push(0);
        argv.append("-q\0");
        if is_api {
            argv.append("--header=Accept: application/vnd.github+json\0");
            argv.append("--header=User-Agent: klang-updater\0");
            if has_token && fs_make_temp_dir("k-upd-auth-", auth_dir) {
                if !fs_is_win() { let _ = chmod(auth_dir[..], 448); }
                fs_join_path(auth_dir[..], "wget.cfg", auth_cfg);
                var cfg: u8[>..] = [];
                cfg.append("header = Authorization: Bearer ");
                for b in token[..] {
                    if b == '\r' || b == '\n' || b == 0 { continue; }
                    cfg.push(b);
                }
                cfg.push('\n');
                if write_file(auth_cfg[..], cfg[..]) {
                    if !fs_is_win() { let _ = chmod(auth_cfg[..], 384); }
                    argv.append("--config=");
                    argv.append(auth_cfg[..]);
                    argv.push(0);
                }
            }
        }
        argv.append("-O\0");
        argv.append(dest); argv.push(0);
        argv.append("--\0");
        argv.append(url); argv.push(0);
        argv.push(0);
        var out: u8[>..] = [];
        let code, flags = fs_run_proc_capture_ex(argv[..], verbose, 120000, 65536, out);
        if (flags & 1) == 0 || code != 0 {
            err.append("download failed for ");
            err.append(url);
            if out.len > 0 {
                err.append(": ");
                sh_update_trim(out[..], err);
            }
            return false;
        }
        return true;
    }

    if fs_is_win() {
        var ps: u8[>..] = [];
        if fs_find_on_path("powershell", ps) {
            var script: u8[>..] = [];
            script.append("$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; Invoke-WebRequest -UseBasicParsing -Uri ");
            sh_ps_single_quote(url, script);
            script.append(" -OutFile ");
            sh_ps_single_quote(dest, script);
            var argv: u8[>..] = [];
            argv.append(ps[..]); argv.push(0);
            argv.append("-NoProfile\0-Command\0");
            argv.append(script[..]); argv.push(0);
            argv.push(0);
            var out: u8[>..] = [];
            let code, flags = fs_run_proc_capture_ex(argv[..], verbose, 120000, 65536, out);
            if (flags & 1) != 0 && code == 0 { return true; }
            err.append("download failed for ");
            err.append(url);
            if out.len > 0 {
                err.append(": ");
                sh_update_trim(out[..], err);
            }
            return false;
        }
    }

    err.append("curl or wget is required on PATH to download releases");
    false
}

fn sh_extract_release_archive(archive: const u8[:], dest: const u8[:], verbose: bool, err: u8[>..]&) -> bool {
    let is_zip = sh_ends_with(archive, ".zip");
    var tar: u8[>..] = [];
    if fs_is_win() {
        var sysroot: u8[>..] = [];
        if env("SystemRoot", sysroot) && sysroot.len > 0 {
            var win_tar: u8[>..] = [];
            win_tar.append(sysroot[..]);
            win_tar.append("\\System32\\tar.exe");
            if file_exists(win_tar[..]) {
                tar.append(win_tar[..]);
            }
        }
    }
    if tar.len == 0 {
        let _ = fs_find_on_path("tar", tar);
    }
    if tar.len > 0 {
        var argv: u8[>..] = [];
        argv.append(tar[..]); argv.push(0);
        argv.append(if is_zip { "-xf\0" } else { "-xzf\0" });
        argv.append(archive); argv.push(0);
        argv.append("-C\0");
        argv.append(dest); argv.push(0);
        argv.push(0);
        var out: u8[>..] = [];
        let code, flags = fs_run_proc_capture_ex(argv[..], verbose, 0, 65536, out);
        if (flags & 1) != 0 && code == 0 { return true; }
        err.append("failed to extract ");
        err.append(fs_filename_of(archive));
        if out.len > 0 {
            err.append(": ");
            sh_update_trim(out[..], err);
        }
        return false;
    }
    if fs_is_win() && is_zip {
        var ps: u8[>..] = [];
        if fs_find_on_path("powershell", ps) {
            var script: u8[>..] = [];
            script.append("Expand-Archive -Force -Path ");
            sh_ps_single_quote(archive, script);
            script.append(" -DestinationPath ");
            sh_ps_single_quote(dest, script);
            var argv: u8[>..] = [];
            argv.append(ps[..]); argv.push(0);
            argv.append("-NoProfile\0-Command\0");
            argv.append(script[..]); argv.push(0);
            argv.push(0);
            var out: u8[>..] = [];
            let code, flags = fs_run_proc_capture_ex(argv[..], verbose, 0, 65536, out);
            if (flags & 1) != 0 && code == 0 { return true; }
            err.append("Expand-Archive failed: ");
            sh_update_trim(out[..], err);
            return false;
        }
    }
    err.append("tar is required on PATH to extract release archives");
    false
}

fn sh_find_extracted_k_binary(extract_dir: const u8[:], out: u8[>..]&) -> bool {
    let want: const u8[:] = if fs_is_win() { "k.exe" } else { "k" };
    var top: u8[>..] = [];
    fs_join_path(extract_dir, want, top);
    if stat_kind(top[..], true) == 1 {
        out.append(top[..]);
        return true;
    }
    var entries: u8[>..] = [];
    if !list_dir(extract_dir, entries) { return false; }
    var pos: i64 = 0;
    while pos < entries.len {
        var end = sh_find_byte(entries[..], pos, '\n');
        if end < 0 { end = entries.len; }
        if end > pos {
            var sub: u8[>..] = [];
            fs_join_path(extract_dir, entries[pos..end], sub);
            if stat_kind(sub[..], true) == 2 {
                var cand: u8[>..] = [];
                fs_join_path(sub[..], want, cand);
                if stat_kind(cand[..], true) == 1 {
                    out.append(cand[..]);
                    return true;
                }
            }
        }
        pos = end + 1;
    }
    false
}

fn sh_reported_update_version(line: const u8[:], out: u8[>..]&) {
    if !sh_starts_with(line, "k ") { return; }
    var end: i64 = 2;
    while end < line.len {
        let c = line[end];
        if c == ' ' || c == '\t' || c == '\r' || c == '\n' { break; }
        end += 1;
    }
    out.append(line[2..end]);
}

fn sh_publish_update(stage: const u8[:], dest: const u8[:], err: u8[>..]&) -> bool {
    var norm_dest: u8[>..] = [];
    fs_norm_path(dest, norm_dest);
    while norm_dest.len > 1 && norm_dest[norm_dest.len - 1] == '/' { norm_dest.pop(); }
    let parent = fs_parent_of(norm_dest[..]);
    let name = fs_filename_of(norm_dest[..]);
    var backup:    u8[>..] = [];
    var lock_path: u8[>..] = [];
    var dot_name:  u8[>..] = [];
    dot_name.push('.');
    dot_name.append(name);
    var bk_name: u8[>..] = [];
    bk_name.append(dot_name[..]);
    bk_name.append(".k-update-backup");
    var lk_name: u8[>..] = [];
    lk_name.append(dot_name[..]);
    lk_name.append(".k-update.lock");
    fs_join_path(parent, bk_name[..], backup);
    fs_join_path(parent, lk_name[..], lock_path);

    let lk = klang_sh_host_lock_acquire(lock_path[..], "waiting for another update", 0);
    if lk < 0 {
        fs_read_host_err(err);
        return false;
    }
    defer klang_sh_host_lock_release(lk);

    var cur_k = stat_kind(norm_dest[..], false);
    if cur_k != 0 && cur_k != 2 {
        err.append("installation destination is not a directory: ");
        err.append(norm_dest[..]);
        return false;
    }
    let prev_k = stat_kind(backup[..], false);
    if prev_k != 0 {
        if prev_k != 2 {
            err.append("backup path is not a directory: ");
            err.append(backup[..]);
            return false;
        }
        if cur_k == 0 {
            if klang_sh_host_rename(backup[..], norm_dest[..]) == 0 {
                err.append("cannot recover previous installation at ");
                err.append(backup[..]);
                err.append(": ");
                fs_read_host_err(err);
                return false;
            }
            cur_k = prev_k;
        } else {
            fs_remove_all(backup[..]);
            if stat_kind(backup[..], false) != 0 {
                err.append("cannot recover previous installation at ");
                err.append(backup[..]);
                return false;
            }
        }
    }

    let had_install = cur_k != 0;
    if had_install {
        let ex = klang_sh_host_exchange_dirs(stage, norm_dest[..]);
        if ex == 1 { return true; }
        if ex < 0 {
            err.append("cannot exchange installation ");
            err.append(norm_dest[..]);
            err.append(": ");
            fs_read_host_err(err);
            return false;
        }
        if klang_sh_host_rename(norm_dest[..], backup[..]) == 0 {
            err.append("cannot back up existing installation ");
            err.append(norm_dest[..]);
            err.append(": ");
            fs_read_host_err(err);
            return false;
        }
    }
    if klang_sh_host_rename(stage, norm_dest[..]) == 0 {
        err.append("cannot install into ");
        err.append(norm_dest[..]);
        err.append(": ");
        fs_read_host_err(err);
        if had_install {
            if klang_sh_host_rename(backup[..], norm_dest[..]) == 0 {
                err.append("; cannot restore ");
                err.append(backup[..]);
                err.append(": ");
                fs_read_host_err(err);
            }
        }
        return false;
    }
    if had_install {
        fs_remove_all(backup[..]);
        if stat_kind(backup[..], false) != 0 {
            write_stderr("k update: cannot remove backup ");
            write_stderr(backup[..]);
            write_stderr("\n");
        }
    }
    true
}

fn sh_update_emit_status(as_json: bool, did_update: bool, up_to_date: bool, explicit_version: bool,
                         current: const u8[:], version: const u8[:], inst_ver: const u8[:],
                         sha:     const u8[:], platform: const u8[:], profile: const u8[:],
                         asset: const u8[:], install_dir: const u8[:]) {
    var packed: u8[>..] = [];
    packed.push(if did_update { '1' } else { '0' }); packed.push(0);
    packed.push(if !did_update && up_to_date { '1' } else { '0' }); packed.push(0);
    packed.push(if explicit_version { '1' } else { '0' }); packed.push(0);
    packed.append(current); packed.push(0);
    packed.append(version); packed.push(0);
    packed.append(inst_ver); packed.push(0);
    packed.append(sha); packed.push(0);
    packed.append(platform); packed.push(0);
    packed.append(profile); packed.push(0);
    packed.append(asset); packed.push(0);
    packed.append(install_dir); packed.push(0);
    var out: u8[>..] = [];
    sh_render_update_status(out, as_json, packed[..]);
    write_stdout(out[..]);
}

fn sh_update_is_valid_tag(tag: const u8[:]) -> bool {
    if tag.len == 0 || sh_bytes_eq(tag, ".") || sh_bytes_eq(tag, "..") { return false; }
    for i in 0..tag.len {
        let c = tag[i];
        let ok = sh_is_alnum(c) || c == '.' || c == '_' || c == '+' || c == '-';
        if !ok { return false; }
    }
    true
}

fn sh_run_update(exe: const u8[:], current: const u8[:], args_nul: const u8[:]) -> i64 {
    var check_only = false;
    var prerelease = false;
    var force = false;
    var as_json = false;
    var verbose = false;

    var version:    u8[>..] = []; let _ = env("KLANG_VERSION", version);
    var profile:    u8[>..] = []; if !env("KLANG_PROFILE", profile) || profile.len == 0 { profile.clear(); profile.append("default"); }
    var dir_arg:    u8[>..] = []; let _ = env("KLANG_INSTALL_DIR", dir_arg);
    var base_url:   u8[>..] = []; let _ = env("KLANG_BASE_URL", base_url);
    var verify_key: u8[>..] = []; let _ = env("KLANG_VERIFY_PUBKEY", verify_key);
    var api_url:    u8[>..] = []; api_url.append("https://api.github.com/repos/kense-labs/klang");

    var a_off: i64[>..] = [];
    var a_len: i64[>..] = [];
    var p:     i64      = 0;
    while p < args_nul.len {
        let nul = sh_find_byte(args_nul, p, 0);
        if nul < 0 { break; }
        a_off.push(p);
        a_len.push(nul - p);
        p = nul + 1;
    }

    var ai: i64 = 0;
    while ai < a_off.len {
        let a = args_nul[a_off[ai]..(a_off[ai] + a_len[ai])];
        if sh_bytes_eq(a, "--check") { check_only = true; }
        else if sh_bytes_eq(a, "--prerelease") { prerelease = true; }
        else if sh_bytes_eq(a, "--force") { force = true; }
        else if sh_bytes_eq(a, "--json") { as_json = true; }
        else if sh_bytes_eq(a, "-v") { verbose = true; }
        else if sh_bytes_eq(a, "--version") && ai + 1 < a_off.len {
            ai += 1; version.clear(); version.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else if sh_bytes_eq(a, "--profile") && ai + 1 < a_off.len {
            ai += 1; profile.clear(); profile.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else if sh_bytes_eq(a, "--dir") && ai + 1 < a_off.len {
            ai += 1; dir_arg.clear(); dir_arg.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else if sh_bytes_eq(a, "--base-url") && ai + 1 < a_off.len {
            ai += 1; base_url.clear(); base_url.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else if sh_bytes_eq(a, "--api-url") && ai + 1 < a_off.len {
            ai += 1; api_url.clear(); api_url.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else if sh_bytes_eq(a, "--verify-sig") && ai + 1 < a_off.len {
            ai += 1; verify_key.clear(); verify_key.append(args_nul[a_off[ai]..(a_off[ai] + a_len[ai])]);
        } else {
            write_stderr("k update: unknown option ");
            write_stderr(a);
            write_stderr(" (see k help update)\n");
            return 1;
        }
        ai += 1;
    }

    var os_name:   u8[>..] = [];
    var arch_name: u8[>..] = [];
    var platform:  u8[>..] = [];
    var err:       u8[>..] = [];
    if !sh_detect_update_platform(os_name, arch_name, platform, err) {
        write_stderr("k update: "); write_stderr(err[..]); write_stderr("\n");
        return 1;
    }

    let explicit_dir = dir_arg.len > 0;
    var install_dir: u8[>..] = [];
    if explicit_dir {
        fs_abs_path(dir_arg[..], install_dir);
    } else {
        let ed = fs_dir_of(exe);
        var exe_dir: u8[>..] = [];
        fs_abs_path(if ed.len > 0 { ed } else { "." }, exe_dir);
        var std_k: u8[>..] = [];
        fs_join_path(exe_dir[..], "stdlib/std.k", std_k);
        if stat_kind(std_k[..], true) == 1 {
            install_dir.append(exe_dir[..]);
        } else {
            var kh: u8[>..] = [];
            fs_klang_home(kh);
            var kh_abs: u8[>..] = [];
            fs_abs_path(kh[..], kh_abs);
            fs_join_path(kh_abs[..], "current", install_dir);
        }
    }
    if install_dir.len > 1 && install_dir[install_dir.len - 1] == '/' && !fs_is_root_path(install_dir[..]) {
        install_dir.pop();
    }
    if fs_is_root_path(install_dir[..]) {
        write_stderr("k update: the installation path cannot be a filesystem root\n");
        return 1;
    }
    if !check_only && !explicit_dir {
        var cmc: u8[>..] = [];
        fs_join_path(install_dir[..], "CMakeCache.txt", cmc);
        if stat_kind(cmc[..], true) == 1 {
            write_stderr("k update: refusing to overwrite CMake build directory ");
            write_stderr(install_dir[..]);
            write_stderr("; pass --dir <path> to install into a release directory\n");
            return 1;
        }
    }

    var tmp_root: u8[>..] = [];
    if !fs_make_temp_dir("k-update-", tmp_root) {
        write_stderr("k update: cannot create temporary directory for update\n");
        return 1;
    }
    defer fs_remove_all(tmp_root[..]);

    let explicit_version = version.len > 0;
    while api_url.len > 0 && api_url[api_url.len - 1] == '/' { api_url.pop(); }
    var resolved_from_prerelease = false;
    if version.len == 0 {
        var api_file: u8[>..] = [];
        fs_join_path(tmp_root[..], "release.json", api_file);
        if !prerelease {
            var latest_url: u8[>..] = [];
            latest_url.append(api_url[..]);
            latest_url.append("/releases/latest");
            var dl_err: u8[>..] = [];
            if sh_download_url_to_file(latest_url[..], api_file[..], true, verbose, dl_err) {
                var body: u8[>..] = [];
                if fs_read_source(api_file[..], body) {
                    let _ = sh_extract_first_release_tag(body[..], version);
                }
            }
        }
        if version.len == 0 {
            var list_url: u8[>..] = [];
            list_url.append(api_url[..]);
            list_url.append("/releases?per_page=10");
            var dl_err: u8[>..] = [];
            if !sh_download_url_to_file(list_url[..], api_file[..], true, verbose, dl_err) {
                write_stderr("k update: failed to query releases: ");
                write_stderr(dl_err[..]);
                write_stderr("\n");
                return 1;
            }
            var body: u8[>..] = [];
            if fs_read_source(api_file[..], body) {
                let _ = sh_extract_first_release_tag(body[..], version);
            }
            if version.len > 0 && !prerelease { resolved_from_prerelease = true; }
        }
        if version.len == 0 {
            write_stderr("k update: could not determine latest release tag (pass --version <tag>)\n");
            return 1;
        }
    }
    if !sh_update_is_valid_tag(version[..]) {
        write_stderr("k update: invalid release tag; use letters, digits, dots, underscores, plus or hyphens\n");
        return 1;
    }

    var sel_pack: u8[>..] = [];
    let sel_ok = sh_select_update_asset(sel_pack, platform[..], profile[..], version[..]);
    let a_end = sh_find_byte(sel_pack[..], 0, 0);
    let n_end = sh_find_byte(sel_pack[..], a_end + 1, 0);
    let e_end = sh_find_byte(sel_pack[..], n_end + 1, 0);
    let asset = sel_pack[0..a_end];
    let note = sel_pack[(a_end + 1)..n_end];
    if !sel_ok {
        write_stderr("k update: ");
        write_stderr(sel_pack[(n_end + 1)..e_end]);
        write_stderr("\n");
        return 1;
    }

    var installed_bin: u8[>..] = [];
    fs_join_path(install_dir[..], if fs_is_win() { "k.exe" } else { "k" }, installed_bin);
    var installed: u8[>..] = [];
    var rp_inst:   u8[>..] = [];
    var rp_exe:    u8[>..] = [];
    if realpath(installed_bin[..], rp_inst) && realpath(exe, rp_exe) &&
       sh_bytes_eq(rp_inst[..], rp_exe[..]) {
        installed.append(current);
    } else if stat_kind(installed_bin[..], true) == 1 {
        var argv: u8[>..] = [];
        argv.append(installed_bin[..]); argv.push(0);
        argv.append("version\0\0");
        var vout: u8[>..] = [];
        let code, flags = fs_run_proc_capture(argv[..], 5000, 4096, vout);
        if (flags & 1) != 0 && code == 0 {
            sh_reported_update_version(vout[..], installed);
        }
    }
    let up_to_date = sh_bytes_eq(installed[..], version[..]);

    if up_to_date && (check_only || !force) {
        sh_update_emit_status(as_json, false, up_to_date, explicit_version, current,
                              version[..], installed[..], "", platform[..], profile[..],
                              asset, install_dir[..]);
        return 0;
    }

    while base_url.len > 0 && base_url[base_url.len - 1] == '/' { base_url.pop(); }
    var dl_base: u8[>..] = [];
    if base_url.len == 0 {
        dl_base.append("https://github.com/kense-labs/klang/releases/download/");
        dl_base.append(version[..]);
    } else {
        dl_base.append(base_url[..]);
    }

    var dl_dir: u8[>..] = [];
    fs_join_path(tmp_root[..], "download", dl_dir);
    if !fs_make_dirs(dl_dir[..]) {
        write_stderr("k update: cannot prepare downloads\n");
        return 1;
    }
    var sums_url: u8[>..] = [];
    sums_url.append(dl_base[..]); sums_url.append("/SHA256SUMS");
    var sums_path: u8[>..] = [];
    fs_join_path(dl_dir[..], "SHA256SUMS", sums_path);

    if check_only {
        var contents: u8[>..] = [];
        var chk_sha:  u8[>..] = [];
        err.clear();
        if !sh_download_url_to_file(sums_url[..], sums_path[..], false, verbose, err) ||
           !fs_read_source(sums_path[..], contents) ||
           !sh_lookup_checksum_in_sums(contents[..], asset, chk_sha) {
            write_stderr("k update: cannot verify release asset ");
            write_stderr(asset);
            if err.len == 0 { write_stderr(": missing SHA256SUMS entry\n"); }
            else { write_stderr(": "); write_stderr(err[..]); write_stderr("\n"); }
            return 1;
        }
        sh_update_emit_status(as_json, false, up_to_date, explicit_version, current,
                              version[..], installed[..], "", platform[..], profile[..],
                              asset, install_dir[..]);
        return 0;
    }

    var extract_dir: u8[>..] = [];
    fs_join_path(tmp_root[..], "extract", extract_dir);
    if !fs_make_dirs(extract_dir[..]) {
        write_stderr("k update: cannot prepare extraction\n");
        return 1;
    }
    var archive_path: u8[>..] = [];
    fs_join_path(dl_dir[..], asset, archive_path);

    if !as_json {
        if resolved_from_prerelease {
            write_stdout("No stable release found; selecting latest preview release ");
            write_stdout(version[..]);
            write_stdout("\n");
        }
        if note.len > 0 {
            write_stdout("Note: ");
            write_stdout(note);
            write_stdout("\n");
        }
        write_stdout("Downloading ");
        write_stdout(asset);
        write_stdout(" (");
        write_stdout(version[..]);
        write_stdout(", ");
        write_stdout(platform[..]);
        write_stdout(")...\n");
    }

    var arc_url: u8[>..] = [];
    arc_url.append(dl_base[..]); arc_url.push('/'); arc_url.append(asset);
    err.clear();
    if !sh_download_url_to_file(arc_url[..], archive_path[..], false, verbose, err) {
        write_stderr("k update: "); write_stderr(err[..]); write_stderr("\n");
        return 1;
    }
    var sums_text: u8[>..] = [];
    err.clear();
    if !sh_download_url_to_file(sums_url[..], sums_path[..], false, verbose, err) ||
       !fs_read_source(sums_path[..], sums_text) {
        write_stderr("k update: ");
        write_stderr(if err.len == 0 { "cannot read downloaded SHA256SUMS" } else { err[..] });
        write_stderr("\n");
        return 1;
    }
    if verify_key.len > 0 {
        var pub_src: u8[>..] = [];
        if stat_kind(verify_key[..], true) == 1 {
            if !fs_read_source(verify_key[..], pub_src) { write_stderr("k update: cannot read --verify-sig public key file\n"); return 1; }
        } else {
            pub_src.append(verify_key[..]);
        }
        let pa, pb = sh_trim_bounds(pub_src[..]);
        var pub_bytes: u8[>..] = [];
        if !hex::decode(pub_bytes, pub_src[pa..pb]) || pub_bytes.len != 32 {
            write_stderr("k update: invalid Ed25519 --verify-sig public key (expected 64 hex chars)\n");
            return 1;
        }
        var sig_url: u8[>..] = [];
        sig_url.append(dl_base[..]); sig_url.append("/SHA256SUMS.sig");
        var sig_path: u8[>..] = [];
        fs_join_path(dl_dir[..], "SHA256SUMS.sig", sig_path);
        var sig_txt: u8[>..] = [];
        err.clear();
        if !sh_download_url_to_file(sig_url[..], sig_path[..], false, verbose, err) ||
           !fs_read_source(sig_path[..], sig_txt) {
            write_stderr("k update: missing or unreadable SHA256SUMS.sig for --verify-sig\n");
            return 1;
        }
        let sa, sb = sh_trim_bounds(sig_txt[..]);
        var sig_bytes: u8[>..] = [];
        if !hex::decode(sig_bytes, sig_txt[sa..sb]) || sig_bytes.len != 64 ||
           !ed25519::verify(pub_bytes[..], sums_text[..], sig_bytes[..]) {
            write_stderr("k update: Ed25519 signature verification failed for SHA256SUMS\n");
            return 1;
        }
        if !as_json { write_stdout("Verified Ed25519 signature of SHA256SUMS\n"); }
    }
    var expected_sha: u8[>..] = [];
    if !sh_lookup_checksum_in_sums(sums_text[..], asset, expected_sha) {
        write_stderr("k update: no checksum entry for '");
        write_stderr(asset);
        write_stderr("' in SHA256SUMS\n");
        return 1;
    }
    var actual_sha: u8[>..] = [];
    let sha_ok = sh_sha256_file(archive_path[..], actual_sha);
    if !sha_ok || !sh_bytes_eq(actual_sha[..], expected_sha[..]) {
        write_stderr("k update: SHA-256 verification failed for ");
        write_stderr(asset);
        write_stderr(" (expected ");
        write_stderr(expected_sha[..]);
        write_stderr(", got ");
        write_stderr(if sha_ok { actual_sha[..] } else { "<read error>" });
        write_stderr(")\n");
        return 1;
    }
    if !as_json {
        write_stdout("Verified SHA-256 checksum (");
        write_stdout(expected_sha[..]);
        write_stdout(")\n");
    }

    err.clear();
    if !sh_extract_release_archive(archive_path[..], extract_dir[..], verbose, err) {
        write_stderr("k update: "); write_stderr(err[..]); write_stderr("\n");
        return 1;
    }
    var new_k: u8[>..] = [];
    if !sh_find_extracted_k_binary(extract_dir[..], new_k) {
        write_stderr("k update: extracted archive did not contain a 'k' executable\n");
        return 1;
    }
    if !fs_is_win() {
        let m = stat_mode(new_k[..], true);
        if m >= 0 { let _ = chmod(new_k[..], (m & 511) | 73); }
    }

    let parent = fs_parent_of(install_dir[..]);
    if !fs_make_dirs(parent) {
        write_stderr("k update: cannot create parent directory ");
        write_stderr(parent);
        write_stderr("\n");
        return 1;
    }
    var stage_parent: u8[>..] = [];
    if !fs_make_temp_dir_in(parent, ".k-update-", stage_parent) {
        write_stderr("k update: cannot stage installation in ");
        write_stderr(parent);
        write_stderr("\n");
        return 1;
    }
    defer fs_remove_all(stage_parent[..]);
    var stage: u8[>..] = [];
    fs_join_path(stage_parent[..], "release", stage);
    let src_tree = fs_parent_of(new_k[..]);
    err.clear();
    if !fs_copy_tree(src_tree, stage[..], err) {
        write_stderr("k update: cannot stage installation in ");
        write_stderr(stage[..]);
        write_stderr(": ");
        write_stderr(err[..]);
        write_stderr("\n");
        return 1;
    }
    var staged_k: u8[>..] = [];
    fs_join_path(stage[..], fs_filename_of(new_k[..]), staged_k);
    var vargv: u8[>..] = [];
    vargv.append(staged_k[..]); vargv.push(0);
    vargv.append("version\0\0");
    var ver_out: u8[>..] = [];
    let vcode, vflags = fs_run_proc_capture(vargv[..], 10000, 4096, ver_out);
    if (vflags & 1) == 0 || vcode != 0 {
        write_stderr("k update: '");
        write_stderr(staged_k[..]);
        write_stderr(" version' failed after extraction\n");
        return 1;
    }
    var inst_line: u8[>..] = [];
    sh_update_trim(ver_out[..], inst_line);
    var rep_ver: u8[>..] = [];
    sh_reported_update_version(inst_line[..], rep_ver);
    if !sh_bytes_eq(rep_ver[..], version[..]) {
        write_stderr("k update: staged binary did not report requested version ");
        write_stderr(version[..]);
        write_stderr("\n");
        return 1;
    }

    err.clear();
    if !sh_publish_update(stage[..], install_dir[..], err) {
        write_stderr("k update: "); write_stderr(err[..]); write_stderr("\n");
        return 1;
    }

    sh_update_emit_status(as_json, true, up_to_date, explicit_version, current,
                          version[..], version[..], expected_sha[..], platform[..], profile[..],
                          asset, install_dir[..]);
    0
}
