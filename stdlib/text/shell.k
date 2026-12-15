// Pure-K POSIX shell word splitting and safe quoting (inspired by Python `shlex`).
namespace shell;

import std;

struct ArgSpan {
    start: i64 = 0,
    len:   i64 = 0,
}

root struct Words {
    buf:   u8[>..],
    spans: ArgSpan[>..],
}

fn word_count(w: const Words&) -> i64 { return w.spans.len; }

fn word_get(w: const Words&, idx: i64, out: u8[>..]&) -> bool {
    if idx < 0 || idx >= w.spans.len { return false; }
    let sp = w.spans[idx];
    out.clear();
    out.append(w.buf[sp.start..sp.start + sp.len]);
    return true;
}

fn is_ws(c: u8) -> bool { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

// Split a POSIX shell command string into argv tokens.
// Supports single quotes, double quotes (with `\"`, `\\`, `\$`, `` \` `` escapes),
// backslash escapes outside quotes, and adjacent concatenation. Returns false on unclosed quote or dangling `\`.
fn split(cmd: const u8[:], out: Words&) -> bool {
    out.buf.clear();
    out.spans.clear();
    var i: i64 = 0;
    while i < cmd.len {
        while i < cmd.len && is_ws(cmd[i]) { i += 1; }
        if i >= cmd.len { break; }
        let tok_start = out.buf.len;
        while i < cmd.len && !is_ws(cmd[i]) {
            let c = cmd[i];
            if c == '\'' {
                i += 1;
                while i < cmd.len && cmd[i] != '\'' {
                    out.buf.push(cmd[i]);
                    i += 1;
                }
                if i >= cmd.len { return false; }
                i += 1;
            } else if c == '"' {
                i += 1;
                while i < cmd.len && cmd[i] != '"' {
                    if cmd[i] == '\\' {
                        if i + 1 >= cmd.len { return false; }
                        let nxt = cmd[i + 1];
                        if nxt == '"' || nxt == '\\' || nxt == '$' || nxt == '`' {
                            out.buf.push(nxt);
                            i += 2;
                            continue;
                        }
                    }
                    out.buf.push(cmd[i]);
                    i += 1;
                }
                if i >= cmd.len { return false; }
                i += 1;
            } else if c == '\\' {
                if i + 1 >= cmd.len { return false; }
                out.buf.push(cmd[i + 1]);
                i += 2;
            } else {
                out.buf.push(c);
                i += 1;
            }
        }
        out.spans.push(ArgSpan { start: tok_start, len: out.buf.len - tok_start });
    }
    return true;
}

fn is_safe_bare(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
           c == '_' || c == '-' || c == '.' || c == '/' || c == ':' || c == '@' || c == '+' || c == '=';
}

// Append `arg` safely quoted for POSIX `/bin/sh` execution.
fn quote(arg: const u8[:], out: u8[>..]&) {
    if arg.len == 0 {
        out.append("''");
        return;
    }
    var safe = true;
    for i in arg.len {
        if !is_safe_bare(arg[i]) { safe = false; break; }
    }
    if safe {
        out.append(arg);
        return;
    }
    out.push('\'');
    for i in arg.len {
        if arg[i] == '\'' { out.append("'\\''"); }
        else { out.push(arg[i]); }
    }
    out.push('\'');
}

// Join `Words` into a single safely-quoted POSIX command line.
fn join(w: const Words&, out: u8[>..]&) {
    for i in w.spans.len {
        if i > 0 { out.push(' '); }
        let sp = w.spans[i];
        quote(w.buf[sp.start..sp.start + sp.len], out);
    }
}
