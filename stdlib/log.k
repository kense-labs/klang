// The K standard library: `log`: structured logging in logfmt (`FMT_TEXT`) and
// NDJSON (`FMT_JSON`) with level filtering, RFC 3339 UTC timestamps, and
// thread-safe stderr emission (inspired by Go `log/slog`).

namespace log;

import std;
import os;
import time;

const DEBUG: i32 = 10;
const INFO:  i32 = 20;
const WARN:  i32 = 30;
const ERROR: i32 = 40;

const FMT_TEXT: i32 = 0;
const FMT_JSON: i32 = 1;

const FIELD_STR:  i32 = 0;
const FIELD_I64:  i32 = 1;
const FIELD_BOOL: i32 = 2;
const FIELD_F64:  i32 = 3;

struct Field {
    key:  u8[..64]  = "",
    kind: i32       = FIELD_STR,
    sval: u8[..256] = "",
    ival: i64       = 0,
    bval: bool      = false,
    fval: f64       = 0.0,
}

struct Logger {
    min_level:    i32  = INFO,
    format:       i32  = FMT_TEXT,
    include_time: bool = true,
}

fn str_field(key: const u8[:], val: const u8[:]) -> Field {
    var f = Field { kind: FIELD_STR };
    f.key.append(key[..min(key.len, 64)]);
    f.sval.append(val[..min(val.len, 256)]);
    return f;
}

fn i64_field(key: const u8[:], val: i64) -> Field {
    var f = Field { kind: FIELD_I64, ival: val };
    f.key.append(key[..min(key.len, 64)]);
    return f;
}

fn bool_field(key: const u8[:], val: bool) -> Field {
    var f = Field { kind: FIELD_BOOL, bval: val };
    f.key.append(key[..min(key.len, 64)]);
    return f;
}

fn f64_field(key: const u8[:], val: f64) -> Field {
    var f = Field { kind: FIELD_F64, fval: val };
    f.key.append(key[..min(key.len, 64)]);
    return f;
}

fn level_name(level: i32) -> const u8[:] {
    if level <= DEBUG { return "DEBUG"; }
    if level <= INFO { return "INFO"; }
    if level <= WARN { return "WARN"; }
    return "ERROR";
}

fn parse_level(name: const u8[:]) -> i32, bool {
    if name == "debug" || name == "DEBUG" { return DEBUG, true; }
    if name == "info" || name == "INFO" { return INFO, true; }
    if name == "warn" || name == "WARN" || name == "warning" || name == "WARNING" { return WARN, true; }
    if name == "error" || name == "ERROR" { return ERROR, true; }
    return INFO, false;
}

fn enabled(lg: Logger, level: i32) -> bool { return level >= lg.min_level; }

fn append_json_escaped(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in s.len {
        let c = s[i];
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 0x20 {
            out.append("\\u00");
            let hi = (c >> 4) & 0x0f;
            let lo = c & 0x0f;
            out.push(if hi < 10 { '0' + hi } else { 'a' + (hi - 10) });
            out.push(if lo < 10 { '0' + lo } else { 'a' + (lo - 10) });
        } else {
            out.push(c);
        }
    }
    out.push('"');
}

fn needs_logfmt_quote(s: const u8[:]) -> bool {
    if s.len == 0 { return true; }
    for i in s.len {
        let c = s[i];
        if c <= 0x20 || c == '"' || c == '=' || c == '\\' { return true; }
    }
    return false;
}

fn append_logfmt_str(out: u8[>..]&, s: const u8[:]) {
    if needs_logfmt_quote(s) {
        append_json_escaped(out, s);
    } else {
        out.append(s);
    }
}

// Formats a single log record (terminated with '\n') into `out`.
// Pass `unix_sec < 0` to use the current wall-clock time when `lg.include_time` is true.
fn format_record(lg: Logger, level: i32, msg: const u8[:], fields: const Field[:],
                 out: u8[>..]&, unix_sec: i64 = -1) {
    let ts = if unix_sec >= 0 { unix_sec } else { time::now_unix() };
    if lg.format == FMT_JSON {
        out.push('{');
        var first = true;
        if lg.include_time {
            out.append("\"time\":\"");
            time::format_rfc3339(ts, out);
            out.push('"');
            first = false;
        }
        if !first { out.push(','); }
        out.append("\"level\":\"");
        out.append(level_name(level));
        out.append("\",\"msg\":");
        append_json_escaped(out, msg);
        for i in fields.len {
            out.push(',');
            append_json_escaped(out, fields[i].key[..]);
            out.push(':');
            if fields[i].kind == FIELD_STR {
                append_json_escaped(out, fields[i].sval[..]);
            } else if fields[i].kind == FIELD_I64 {
                format(out, fields[i].ival);
            } else if fields[i].kind == FIELD_BOOL {
                out.append(if fields[i].bval { "true" } else { "false" });
            } else {
                format(out, fields[i].fval);
            }
        }
        out.append("}\n");
        return;
    }

    // FMT_TEXT (logfmt)
    var first = true;
    if lg.include_time {
        out.append("time=");
        time::format_rfc3339(ts, out);
        first = false;
    }
    if !first { out.push(' '); }
    out.append("level=");
    out.append(level_name(level));
    out.append(" msg=");
    append_logfmt_str(out, msg);
    for i in fields.len {
        out.push(' ');
        out.append(fields[i].key[..]);
        out.push('=');
        if fields[i].kind == FIELD_STR {
            append_logfmt_str(out, fields[i].sval[..]);
        } else if fields[i].kind == FIELD_I64 {
            format(out, fields[i].ival);
        } else if fields[i].kind == FIELD_BOOL {
            out.append(if fields[i].bval { "true" } else { "false" });
        } else {
            format(out, fields[i].fval);
        }
    }
    out.push('\n');
}

// Emit a structured log record to stderr if `level >= lg.min_level`.
fn emit(lg: Logger, level: i32, msg: const u8[:], fields: const Field[:]) {
    if !enabled(lg, level) { return; }
    var line: u8[>..] = [];
    format_record(lg, level, msg, fields, line);
    stdout_lock();
    write_stderr(line[..]);
    stdout_unlock();
}

fn debug(lg: Logger, msg: const u8[:], fields: const Field[:]) { emit(lg, DEBUG, msg, fields); }
fn info(lg: Logger, msg: const u8[:], fields: const Field[:]) { emit(lg, INFO, msg, fields); }
fn warn(lg: Logger, msg: const u8[:], fields: const Field[:]) { emit(lg, WARN, msg, fields); }
fn error(lg: Logger, msg: const u8[:], fields: const Field[:]) { emit(lg, ERROR, msg, fields); }
