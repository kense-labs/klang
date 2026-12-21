// The K standard library: `io` — seekable byte cursors, buffered writers,
// bounded readers, streaming line/delimiter scanners, and chunked file helpers.

namespace io;

import std;
import os;

const SEEK_SET: i32 = 0;
const SEEK_CUR: i32 = 1;
const SEEK_END: i32 = 2;

// Seekable in-memory cursor over a borrowed byte slice (`const u8[:]`).
struct BytesReader {
    pos: i64 = 0,
    len: i64 = 0,
}

fn reader_new(src: const u8[:]) -> BytesReader {
    return BytesReader { pos: 0, len: src.len };
}

fn reader_remaining(r: BytesReader) -> i64 {
    return if r.pos < r.len { r.len - r.pos } else { 0 };
}

fn reader_eof(r: BytesReader) -> bool {
    return r.pos >= r.len;
}

// Seek relative to SEEK_SET (0), SEEK_CUR (1), or SEEK_END (2).
// Rejects out-of-range targets (< 0 or > len) without modifying `r.pos`.
fn reader_seek(r: BytesReader&, offset: i64, whence: i32) -> i64, bool {
    var base: i64 = 0;
    if whence == SEEK_SET {
        base = 0;
    } else if whence == SEEK_CUR {
        base = r.pos;
    } else if whence == SEEK_END {
        base = r.len;
    } else {
        return r.pos, false;
    }
    if (offset > 0 && base > r.len - offset) || (offset < 0 && base < -offset) {
        return r.pos, false;
    }
    let next = base + offset;
    if next < 0 || next > r.len { return r.pos, false; }
    r.pos = next;
    return r.pos, true;
}

fn reader_peek_byte(r: BytesReader, src: const u8[:]) -> u8, bool {
    if r.pos >= src.len || r.pos >= r.len { return 0, false; }
    return src[r.pos], true;
}

fn reader_read_byte(r: BytesReader&, src: const u8[:]) -> u8, bool {
    if r.pos >= src.len || r.pos >= r.len { return 0, false; }
    let b = src[r.pos];
    r.pos += 1;
    return b, true;
}

// Read up to `max` bytes into `out`, returning the number of bytes appended.
fn reader_read(r: BytesReader&, src: const u8[:], out: u8[>..]&, max: i64) -> i64 {
    let lim = if src.len < r.len { src.len } else { r.len };
    if max <= 0 || r.pos >= lim { return 0; }
    let avail = lim - r.pos;
    let take = if max < avail { max } else { avail };
    out.append(src[r.pos..r.pos + take]);
    r.pos += take;
    return take;
}

// Read exactly `n` bytes into `out`, or leave `r.pos` unchanged and return false.
fn reader_read_exact(r: BytesReader&, src: const u8[:], out: u8[>..]&, n: i64) -> bool {
    let lim = if src.len < r.len { src.len } else { r.len };
    if n < 0 || r.pos + n > lim { return false; }
    out.append(src[r.pos..r.pos + n]);
    r.pos += n;
    return true;
}

// Read bytes up to and including `delim` (or EOF), appending to `out`.
fn reader_read_until(r: BytesReader&, src: const u8[:], delim: u8, out: u8[>..]&) -> bool {
    let lim = if src.len < r.len { src.len } else { r.len };
    if r.pos >= lim { return false; }
    var p = r.pos;
    while p < lim {
        let b = src[p];
        p += 1;
        if b == delim { break; }
    }
    out.append(src[r.pos..p]);
    r.pos = p;
    return true;
}

// Read one line into `out` stripping trailing `\n` and optional `\r`.
fn reader_read_line(r: BytesReader&, src: const u8[:], out: u8[>..]&) -> bool {
    let lim = if src.len < r.len { src.len } else { r.len };
    if r.pos >= lim { return false; }
    var end = r.pos;
    while end < lim && src[end] != '\n' { end += 1; }
    var line_end = end;
    if line_end > r.pos && src[line_end - 1] == '\r' { line_end -= 1; }
    out.append(src[r.pos..line_end]);
    r.pos = if end < lim { end + 1 } else { lim };
    return true;
}

// Bounded view over a `BytesReader` enforcing a hard maximum byte budget.
struct LimitReader {
    inner: BytesReader = BytesReader { .. },
    left:  i64         = 0,
}

fn limit_reader_new(src: const u8[:], max_bytes: i64) -> LimitReader {
    let cap = if max_bytes < 0 { 0 } else { max_bytes };
    return LimitReader { inner: reader_new(src), left: cap };
}

fn limit_reader_read(lr: LimitReader&, src: const u8[:], out: u8[>..]&, max: i64) -> i64 {
    if lr.left <= 0 || max <= 0 { return 0; }
    let req = if max < lr.left { max } else { lr.left };
    let n = reader_read(lr.inner, src, out, req);
    lr.left -= n;
    return n;
}

// Buffered byte writer that batches writes until `flush_cap` bytes accumulate.
struct BufWriter {
    flush_cap:     i64     = 4096,
    total_written: i64     = 0,
    buf:           u8[>..] = [],
}

fn writer_new(flush_cap: i64 = 4096) -> BufWriter {
    let cap = if flush_cap <= 0 { 4096 } else { flush_cap };
    return BufWriter { flush_cap: cap };
}

fn writer_buffered(w: BufWriter&) -> i64 { return w.buf.len; }

fn writer_flush(w: BufWriter&, sink: u8[>..]&) -> i64 {
    let n = w.buf.len;
    if n > 0 {
        sink.append(w.buf[..]);
        w.total_written += n;
        w.buf.clear();
    }
    return n;
}

fn writer_write(w: BufWriter&, data: const u8[:], sink: u8[>..]&) -> i64 {
    if data.len == 0 { return 0; }
    if w.buf.len + data.len >= w.flush_cap {
        let _ = writer_flush(w, sink);
        if data.len >= w.flush_cap {
            sink.append(data);
            w.total_written += data.len;
            return data.len;
        }
    }
    w.buf.append(data);
    return data.len;
}

fn writer_write_byte(w: BufWriter&, b: u8, sink: u8[>..]&) {
    w.buf.push(b);
    if w.buf.len >= w.flush_cap {
        let _ = writer_flush(w, sink);
    }
}

fn writer_write_line(w: BufWriter&, line: const u8[:], sink: u8[>..]&) {
    let _ = writer_write(w, line, sink);
    writer_write_byte(w, '\n', sink);
}

// Incremental chunk-fed line/delimiter scanner with hard `max_token` DoS bound.
struct LineScanner {
    delim:     u8      = '\n',
    strip_cr:  bool    = true,
    max_token: i64     = 65536,
    overflow:  bool    = false,
    pending:   u8[>..] = [],
}

fn scanner_new(delim: u8 = '\n', max_token: i64 = 65536) -> LineScanner {
    let lim = if max_token <= 0 { 65536 } else { max_token };
    return LineScanner { delim: delim, strip_cr: delim == '\n', max_token: lim };
}

fn scanner_feed(sc: LineScanner&, chunk: const u8[:]) -> bool {
    if sc.overflow { return false; }
    sc.pending.append(chunk);
    return true;
}

// Pop next complete delimited token into `out`. Sets `sc.overflow` if a token exceeds `max_token`.
fn scanner_next(sc: LineScanner&, out: u8[>..]&) -> bool {
    if sc.overflow { return false; }
    var idx: i64 = -1;
    for i in sc.pending.len {
        if sc.pending[i] == sc.delim {
            idx = i;
            break;
        }
    }
    if idx < 0 {
        if sc.pending.len > sc.max_token {
            sc.overflow = true;
            sc.pending.clear();
        }
        return false;
    }
    var end = idx;
    if sc.strip_cr && end > 0 && sc.pending[end - 1] == '\r' { end -= 1; }
    if end > sc.max_token {
        sc.overflow = true;
        sc.pending.clear();
        return false;
    }
    out.clear();
    out.append(sc.pending[..end]);
    let rem = sc.pending.len - (idx + 1);
    if rem > 0 {
        for j in rem { sc.pending[j] = sc.pending[idx + 1 + j]; }
    }
    sc.pending.resize(rem);
    return true;
}

// Flush trailing final line when EOF is reached (returns false if empty or overflow).
fn scanner_finish(sc: LineScanner&, out: u8[>..]&) -> bool {
    if sc.overflow || sc.pending.len == 0 { return false; }
    var end = sc.pending.len;
    if sc.strip_cr && end > 0 && sc.pending[end - 1] == '\r' { end -= 1; }
    if end > sc.max_token {
        sc.overflow = true;
        sc.pending.clear();
        return false;
    }
    out.clear();
    out.append(sc.pending[..end]);
    sc.pending.clear();
    return true;
}

// Stream-copy a file in fixed-size chunks without loading the whole file into memory.
fn copy_file_chunked(src_path: const u8[:], dst_path: const u8[:], chunk_bytes: i64 = 65536) -> i64, bool {
    let rid = os_reader::open(src_path);
    if rid == 0 { return 0, false; }
    defer os_reader::close(rid);
    if !os::write_file(dst_path, "") { return 0, false; }
    let step = if chunk_bytes <= 0 { 65536 } else { chunk_bytes };
    var buf:   u8[>..] = [];
    var total: i64     = 0;
    loop {
        buf.clear();
        let n = os_reader::read(rid, buf, step);
        if n < 0 { return total, false; }
        if n == 0 { break; }
        if !os::append_file(dst_path, buf[..]) { return total, false; }
        total += n;
    }
    return total, true;
}

// ============================================================================
// Composable Streaming I/O Combinators (RingPipe, Tee, Chain, CountingWriter)
// ============================================================================

// Read exactly `n` bytes from `r` into `out`, or leave `r` unchanged and return false if insufficient.
fn read_exact(r: BytesReader&, src: const u8[:], n: i64, out: u8[>..]&) -> bool {
    if n < 0 || r.pos + n > r.len { return false; }
    out.append(src[r.pos..r.pos + n]);
    r.pos += n;
    return true;
}

// Skip up to `n` bytes from `r`, returning actual bytes skipped.
fn discard(r: BytesReader&, n: i64) -> i64 {
    if n <= 0 { return 0; }
    let avail = r.len - r.pos;
    let skip = if n < avail { n } else { avail };
    r.pos += skip;
    return skip;
}

// Read up to `max` bytes from `r` into `dst` while simultaneously mirroring every byte into `tee_out`.
fn tee_read(r: BytesReader&, src: const u8[:], dst: u8[>..]&, tee_out: u8[>..]&, max: i64) -> i64 {
    let start = dst.len;
    let n = reader_read(r, src, dst, max);
    if n > 0 { tee_out.append(dst[start..start + n]); }
    return n;
}

// Seamlessly read up to `max` bytes sequentially across two readers (`r1` then `r2`).
fn chain_read(r1: BytesReader&, s1: const u8[:], r2: BytesReader&, s2: const u8[:],
              dst: u8[>..]&, max: i64) -> i64 {
    if max <= 0 { return 0; }
    let n1 = reader_read(r1, s1, dst, max);
    if n1 >= max { return n1; }
    let n2 = reader_read(r2, s2, dst, max - n1);
    return n1 + n2;
}

// Bounded in-memory FIFO byte ring pipe with explicit write-EOF signaling.
struct RingPipe {
    head:   i64     = 0,
    count:  i64     = 0,
    cap:    i64     = 0,
    closed: bool    = false,
    buf:    u8[>..] = [],
}

fn pipe_init(p: RingPipe&, cap: i64 = 4096) {
    let c = if cap < 1 { 1 } else { cap };
    p.head = 0;
    p.count = 0;
    p.cap = c;
    p.closed = false;
    p.buf.clear();
    p.buf.resize(c, 0);
}

fn pipe_len(p: RingPipe&) -> i64 { return p.count; }
fn pipe_avail(p: RingPipe&) -> i64 { return p.cap - p.count; }
fn pipe_eof(p: RingPipe&) -> bool { return p.closed && p.count == 0; }
fn pipe_close_write(p: RingPipe&) { p.closed = true; }

// Write up to available ring capacity from `data`. Returns bytes written (-1 if closed).
fn pipe_write(p: RingPipe&, data: const u8[:]) -> i64 {
    if p.closed { return -1; }
    let space = p.cap - p.count;
    let n = if data.len < space { data.len } else { space };
    var tail = (p.head + p.count) % p.cap;
    for i in n {
        p.buf[tail] = data[i];
        tail += 1;
        if tail == p.cap { tail = 0; }
    }
    p.count += n;
    return n;
}

// Read up to `max` buffered bytes into `out`. Returns bytes read (0 on empty or EOF).
fn pipe_read(p: RingPipe&, out: u8[>..]&, max: i64) -> i64 {
    if max <= 0 || p.count == 0 { return 0; }
    let n = if max < p.count { max } else { p.count };
    for _ in n {
        out.push(p.buf[p.head]);
        p.head += 1;
        if p.head == p.cap { p.head = 0; }
    }
    p.count -= n;
    return n;
}

// Quota-enforcing byte-counting writer wrapper over any `u8[>..]` destination.
struct CountingWriter {
    written:   i64 = 0,
    max_bytes: i64 = 0, // <= 0 means unlimited
}

fn counting_writer_new(max_bytes: i64 = 0) -> CountingWriter {
    return CountingWriter { written: 0, max_bytes: max_bytes };
}

fn counting_write(w: CountingWriter&, dst: u8[>..]&, data: const u8[:]) -> bool {
    if w.max_bytes > 0 && data.len > w.max_bytes - w.written { return false; }
    dst.append(data);
    w.written += data.len;
    return true;
}
