// The K standard library: `text.template`: Mustache-style safe template engine.
// Supports HTML-escaped `{{key}}` (XSS-safe default), raw `{{{key}}}`,
// truthy sections `{{#flag}}...{{/flag}}`, inverted sections `{{^flag}}...{{/flag}}`,
// comments `{{! ... }}`, and nested sections with strict tag-balance validation.

namespace template;

import std;

struct Var {
    k_start: i64  = 0,
    k_len:   i64  = 0,
    v_start: i64  = 0,
    v_len:   i64  = 0,
    truthy:  bool = false,
}

root struct Context {
    vars:    Var[>..] = [],
    key_buf: u8[>..]  = [],
    val_buf: u8[>..]  = [],
}

fn find_var(ctx: Context&, key: const u8[:]) -> i64 {
    for i in ctx.vars.len {
        let v = ctx.vars[i];
        if ctx.key_buf[v.k_start..v.k_start + v.k_len] == key { return i; }
    }
    return -1;
}

fn put_var(ctx: Context&, key: const u8[:], val: const u8[:], truthy: bool) {
    let idx = find_var(ctx, key);
    let vs = ctx.val_buf.len;
    ctx.val_buf.append(val);
    if idx >= 0 {
        ctx.vars[idx].v_start = vs;
        ctx.vars[idx].v_len = val.len;
        ctx.vars[idx].truthy = truthy;
        return;
    }
    let ks = ctx.key_buf.len;
    ctx.key_buf.append(key);
    ctx.vars.push(Var { k_start: ks, k_len: key.len, v_start: vs, v_len: val.len, truthy: truthy });
}

fn set_str(ctx: Context&, key: const u8[:], val: const u8[:]) {
    put_var(ctx, key, val, val.len > 0);
}

fn set_bool(ctx: Context&, key: const u8[:], val: bool) {
    put_var(ctx, key, if val { "true" } else { "false" }, val);
}

fn set_i64(ctx: Context&, key: const u8[:], val: i64) {
    var b: u8[>..] = [];
    format(b, val);
    put_var(ctx, key, b[..], val != 0);
}

fn append_html_escaped(out: u8[>..]&, s: const u8[:]) {
    for i in s.len {
        let c = s[i];
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else if c == '\'' { out.append("&#39;"); }
        else { out.push(c); }
    }
}

fn trim_tag(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    return s[a..b];
}

fn fail(err: u8[>..]&, msg: const u8[:]) -> bool {
    err.clear();
    err.append(msg);
    return false;
}

// Render `tmpl` using `ctx`, appending output to `out`. Returns false and sets `err` on syntax error.
fn render(tmpl: const u8[:], ctx: Context&, out: u8[>..]&, err: u8[>..]&) -> bool {
    err.clear();
    var sec_names:  u8[>..]   = [];
    var sec_starts: i64[>..]  = [];
    var sec_lens:   i64[>..]  = [];
    var sec_active: bool[>..] = [];
    var active = true;

    var pos: i64 = 0;
    while pos < tmpl.len {
        if pos + 1 < tmpl.len && tmpl[pos] == '{' && tmpl[pos + 1] == '{' {
            // Raw unescaped `{{{key}}}`
            if pos + 2 < tmpl.len && tmpl[pos + 2] == '{' {
                var close: i64 = -1;
                var j = pos + 3;
                while j + 2 < tmpl.len {
                    if tmpl[j] == '}' && tmpl[j + 1] == '}' && tmpl[j + 2] == '}' { close = j; break; }
                    j += 1;
                }
                if close < 0 { return fail(err, "unclosed raw tag"); }
                let k = trim_tag(tmpl[pos + 3..close]);
                if active {
                    let idx = find_var(ctx, k);
                    if idx >= 0 {
                        let v = ctx.vars[idx];
                        out.append(ctx.val_buf[v.v_start..v.v_start + v.v_len]);
                    }
                }
                pos = close + 3;
                continue;
            }
            var close: i64 = -1;
            var j = pos + 2;
            while j + 1 < tmpl.len {
                if tmpl[j] == '}' && tmpl[j + 1] == '}' { close = j; break; }
                j += 1;
            }
            if close < 0 { return fail(err, "unclosed tag"); }
            let raw_tag = trim_tag(tmpl[pos + 2..close]);
            pos = close + 2;
            if raw_tag.len == 0 { return fail(err, "empty tag"); }

            let lead = raw_tag[0];
            if lead == '!' { continue; } // Comment
            if lead == '#' || lead == '^' {
                let k = trim_tag(raw_tag[1..]);
                if k.len == 0 { return fail(err, "empty section name"); }
                let idx = find_var(ctx, k);
                let is_true = if idx >= 0 { ctx.vars[idx].truthy } else { false };
                let cond = if lead == '#' { is_true } else { !is_true };
                sec_starts.push(sec_names.len);
                sec_lens.push(k.len);
                sec_names.append(k);
                sec_active.push(active);
                active = active && cond;
                continue;
            }
            if lead == '/' {
                let k = trim_tag(raw_tag[1..]);
                if sec_starts.len == 0 { return fail(err, "unexpected closing section"); }
                let top = sec_starts.len - 1;
                let s = sec_starts[top];
                let n = sec_lens[top];
                if sec_names[s..s + n] != k { return fail(err, "mismatched closing section"); }
                active = sec_active[top];
                sec_starts.pop();
                sec_lens.pop();
                sec_active.pop();
                sec_names.resize(s);
                continue;
            }
            if active {
                let idx = find_var(ctx, raw_tag);
                if idx >= 0 {
                    let v = ctx.vars[idx];
                    append_html_escaped(out, ctx.val_buf[v.v_start..v.v_start + v.v_len]);
                }
            }
            continue;
        }
        if active { out.push(tmpl[pos]); }
        pos += 1;
    }
    if sec_starts.len > 0 { return fail(err, "unclosed section"); }
    return true;
}
