// Self-hosted `--compile-shader` inspector and shader path/diagnostic helpers,
// migrated from src/gfx.h.

import os;
import .strutil;

fn sh_shader_stage_named(name: const u8[:]) -> i64 {
    if sh_bytes_eq(name, "vert") { return 0; }
    if sh_bytes_eq(name, "frag") { return 1; }
    if sh_bytes_eq(name, "comp") { return 2; }
    -1
}

fn sh_shader_stage_of(path: const u8[:]) -> i64 {
    let dot = sh_rfind_byte(path, '.');
    if dot < 0 { return -1; }
    sh_shader_stage_named(path[(dot + 1)..path.len])
}

fn sh_shader_message_at(err: const u8[:], path: const u8[:], msg_out: u8[>..]&) -> bool, i64 {
    if err.len < path.len + 2 || !sh_starts_with(err, path) || err[path.len] != ':' {
        return false, 0;
    }
    var pos = path.len + 1;
    var line: i64 = 0;
    while pos < err.len && sh_is_digit(err[pos]) {
        line = line * 10 + (err[pos] - '0');
        pos += 1;
    }
    let rest = err[pos..err.len];
    let sep = if line > 0 { ": error: " } else { " " };
    if !sh_starts_with(rest, sep) {
        return false, 0;
    }
    msg_out.append(rest[sep.len..rest.len]);
    return true, line;
}

fn sh_le_u16(b: const u8[:], off: i64) -> i64 {
    b[off] | ((b[off + 1] as i64) << 8)
}

fn sh_le_u32(b: const u8[:], off: i64) -> i64 {
    b[off] | ((b[off + 1] as i64) << 8) | ((b[off + 2] as i64) << 16) | ((b[off + 3] as i64) << 24)
}

// Implements `k --compile-shader <path> [--shader-source msl|hlsl]`.
// Returns 1 on success (rendered dump in `out`), 0 on error (message in `err`).
fn sh_dump_shader(path: const u8[:], source_kind: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    let stage = sh_shader_stage_of(path);
    if stage < 0 {
        err.append("cannot tell the shader stage of ");
        err.append(path);
        err.append(": the extension must be .vert, .frag or .comp");
        return false;
    }
    var src: u8[>..] = [];
    if !read_file(path, src) {
        err.append("cannot open shader file: ");
        err.append(path);
        return false;
    }
    let ok = klang_sh_compile_shader(src[..], path, stage);
    let blen = klang_sh_shader_len();
    var blob: u8[>..] = [];
    for _ in 0..blen { blob.push(0); }
    if blen > 0 { klang_sh_shader_copy(blob[..]); }
    if ok == 0 {
        if blob.len > 0 { err.append(blob[..]); }
        else { err.append("shader compilation failed"); }
        return false;
    }
    if blob.len < 56 {
        err.append("invalid shader blob");
        return false;
    }
    let st_id = blob[6] as i64;
    let num_inputs = blob[7] as i64;
    let ls0 = sh_le_u32(blob[..], 8);
    let ls1 = sh_le_u32(blob[..], 12);
    let ls2 = sh_le_u32(blob[..], 16);
    let num_samplers = sh_le_u16(blob[..], 20);
    let num_stex_ro = sh_le_u16(blob[..], 22);
    let num_stex_rw = sh_le_u16(blob[..], 24);
    let num_sbuf_ro = sh_le_u16(blob[..], 26);
    let num_sbuf_rw = sh_le_u16(blob[..], 28);
    let num_ubufs = sh_le_u16(blob[..], 30);
    let spirv_size = sh_le_u32(blob[..], 36);
    let msl_off = sh_le_u32(blob[..], 40);
    let msl_size = sh_le_u32(blob[..], 44);
    let hlsl_off = sh_le_u32(blob[..], 48);
    let hlsl_size = sh_le_u32(blob[..], 52);

    out.append(if st_id == 0 { "vertex" } else if st_id == 1 { "fragment" } else { "compute" });
    out.append(" shader, ");
    sh_append_i64(out, blob.len);
    out.append(" bytes: SPIR-V ");
    sh_append_i64(out, spirv_size);
    out.append(", MSL ");
    sh_append_i64(out, msl_size);
    out.append(", HLSL ");
    sh_append_i64(out, hlsl_size);
    out.push('\n');

    out.append("samplers ");
    sh_append_i64(out, num_samplers);
    out.append(", storage textures ");
    sh_append_i64(out, num_stex_ro);
    out.append(" ro / ");
    sh_append_i64(out, num_stex_rw);
    out.append(" rw, storage buffers ");
    sh_append_i64(out, num_sbuf_ro);
    out.append(" ro / ");
    sh_append_i64(out, num_sbuf_rw);
    out.append(" rw, uniform blocks ");
    sh_append_i64(out, num_ubufs);
    var p: i64 = 56;
    for i in 0..num_ubufs {
        let ubs = sh_le_u32(blob[..], p);
        p += 4;
        out.append(if i > 0 { ", " } else { " (" });
        sh_append_i64(out, ubs);
        out.append(" bytes");
        if i + 1 == num_ubufs { out.push(')'); }
    }
    out.push('\n');
    if st_id == 2 {
        out.append("local size ");
        sh_append_i64(out, ls0);
        out.append(" x ");
        sh_append_i64(out, ls1);
        out.append(" x ");
        sh_append_i64(out, ls2);
        out.push('\n');
    }
    for _ in 0..num_inputs {
        let loc = blob[p] as i64;
        let typ = blob[p + 1] as i64;
        p += 2;
        out.append("input location ");
        sh_append_i64(out, loc);
        out.append(" type ");
        sh_append_i64(out, typ);
        out.push('\n');
    }
    if sh_bytes_eq(source_kind, "msl") {
        if msl_off + msl_size <= blob.len {
            out.append(blob[msl_off..(msl_off + msl_size)]);
        }
    } else if sh_bytes_eq(source_kind, "hlsl") {
        if hlsl_off + hlsl_size <= blob.len {
            out.append(blob[hlsl_off..(hlsl_off + hlsl_size)]);
        }
    } else if source_kind.len > 0 {
        err.append("--shader-source takes msl or hlsl, not ");
        err.append(source_kind);
        return false;
    }
    true
}
