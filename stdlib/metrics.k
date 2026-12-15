// Pure-K Prometheus / OpenMetrics observability primitives (Counter, Gauge, Histogram)
// and text exposition format v0.0.4 serialization.
namespace metrics;

import std;

struct Counter {
    value: u64 = 0,
}

fn counter_inc(c: Counter&) { c.value += 1; }
fn counter_add(c: Counter&, delta: u64) { c.value += delta; }
fn counter_get(c: Counter) -> u64 { return c.value; }

struct Gauge {
    value: f64 = 0.0,
}

fn gauge_set(g: Gauge&, v: f64) { g.value = v; }
fn gauge_add(g: Gauge&, delta: f64) { g.value += delta; }
fn gauge_sub(g: Gauge&, delta: f64) { g.value -= delta; }
fn gauge_get(g: Gauge) -> f64 { return g.value; }

root struct Histogram {
    bounds: f64[>..],
    counts: u64[>..], // len == bounds.len + 1 (last slot is +Inf)
    sum:    f64 = 0.0,
    total:  u64 = 0,
}

// Initialize a histogram with sorted ascending bucket upper bounds.
fn histogram_init(h: Histogram&, bounds: const f64[:]) {
    h.bounds.clear();
    h.counts.clear();
    for i in bounds.len { h.bounds.push(bounds[i]); }
    h.counts.resize(bounds.len + 1, 0);
    h.sum = 0.0;
    h.total = 0;
}

// Record an observation into all cumulative buckets `>= v`.
fn histogram_observe(h: Histogram&, v: f64) {
    h.sum += v;
    h.total += 1;
    for i in h.bounds.len {
        if v <= h.bounds[i] { h.counts[i] += 1; }
    }
    let inf_idx = h.counts.len - 1;
    h.counts[inf_idx] += 1;
}

fn histogram_count(h: const Histogram&) -> u64 { return h.total; }
fn histogram_sum(h: const Histogram&) -> f64 { return h.sum; }

// ---- Prometheus text exposition format (v0.0.4) ----

fn append_help_escaped(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else { out.push(c); }
    }
}

fn append_label_escaped(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '"' { out.append("\\\""); }
        else { out.push(c); }
    }
}

fn format_header(name: const u8[:], help: const u8[:], kind: const u8[:], out: u8[>..]&) {
    if help.len > 0 {
        out.append("# HELP ");
        out.append(name);
        out.push(' ');
        append_help_escaped(help, out);
        out.push('\n');
    }
    out.append("# TYPE ");
    out.append(name);
    out.push(' ');
    out.append(kind);
    out.push('\n');
}

// Emit a Prometheus counter sample (optional single `label_k="label_v"`).
fn format_counter(name: const u8[:], help: const u8[:], label_k: const u8[:], label_v: const u8[:],
                  c: Counter, out: u8[>..]&) {
    format_header(name, help, "counter", out);
    out.append(name);
    if label_k.len > 0 {
        out.push('{');
        out.append(label_k);
        out.append("=\"");
        append_label_escaped(label_v, out);
        out.append("\"}");
    }
    out.push(' ');
    format(out, c.value);
    out.push('\n');
}

// Emit a Prometheus gauge sample.
fn format_gauge(name: const u8[:], help: const u8[:], g: Gauge, out: u8[>..]&) {
    format_header(name, help, "gauge", out);
    out.append(name);
    out.push(' ');
    format(out, g.value);
    out.push('\n');
}

// Emit full Prometheus histogram (`_bucket{le=...}`, `_bucket{le="+Inf"}`, `_sum`, `_count`).
fn format_histogram(name: const u8[:], help: const u8[:], h: const Histogram&, out: u8[>..]&) {
    format_header(name, help, "histogram", out);
    for i in h.bounds.len {
        out.append(name);
        out.append("_bucket{le=\"");
        format(out, h.bounds[i]);
        out.append("\"} ");
        format(out, h.counts[i]);
        out.push('\n');
    }
    out.append(name);
    out.append("_bucket{le=\"+Inf\"} ");
    format(out, h.counts[h.counts.len - 1]);
    out.push('\n');
    out.append(name);
    out.append("_sum ");
    format(out, h.sum);
    out.push('\n');
    out.append(name);
    out.append("_count ");
    format(out, h.total);
    out.push('\n');
}
