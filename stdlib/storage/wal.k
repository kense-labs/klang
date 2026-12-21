// The K standard library: `storage.wal` — pure-K CRC-32C framed Write-Ahead Log
// with strictly monotonic LSNs, torn-tail recovery, and tamper rejection.
//
// Wire record layout (20-byte header + payload):
//   [0..4)   magic   = 0x4B57414C ("KWAL", big-endian)
//   [4..8)   len     = payload byte length (u32 LE)
//   [8..16)  lsn     = log sequence number (u64 LE)
//   [16..20) crc32c  = Castagnoli CRC-32C over [4..16) + payload (u32 LE)

namespace wal;

import std;
import hash;

const WAL_MAGIC:    u32 = 0x4b57414c;
const WAL_HDR_SIZE: i64 = 20;
const WAL_MAX_REC:  i64 = 67108864;

struct WalRecord {
    lsn:         i64  = 0,
    payload_off: i64  = 0,
    payload_len: i64  = 0,
    next_pos:    i64  = 0,
    ok:          bool = false,
}

fn wal_record_wire_size(payload_len: i64) -> i64
    requires 0 <= payload_len && payload_len <= 67108864
    ensures exact: result == 20 + payload_len && result >= 20
{
    return WAL_HDR_SIZE + payload_len;
}

fn wal_next_lsn(cur_lsn: i64) -> i64
    requires 0 <= cur_lsn && cur_lsn < 1000000000000
    ensures strict_inc: result == cur_lsn + 1 && result > cur_lsn
{
    return cur_lsn + 1;
}

fn wal_can_read_header(pos: i64, buf_len: i64) -> bool
    requires 0 <= pos && 0 <= buf_len
    ensures safe: result == (buf_len - pos >= 20)
{
    return buf_len - pos >= WAL_HDR_SIZE;
}

fn push_le32(v: u32, out: u8[>..]&) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

fn push_le64(v: u64, out: u8[>..]&) {
    push_le32((v & 0xffffffff) as! u32, out);
    push_le32(((v >> 32) & 0xffffffff) as! u32, out);
}

fn read_le32(buf: const u8[:], pos: i64) -> u32 {
    return buf[pos] | ((buf[pos + 1] as u32) << 8) |
           ((buf[pos + 2] as u32) << 16) | ((buf[pos + 3] as u32) << 24);
}

fn read_le64(buf: const u8[:], pos: i64) -> u64 {
    return read_le32(buf, pos) | ((read_le32(buf, pos + 4) as u64) << 32);
}

fn compute_rec_crc(meta12: const u8[:], payload: const u8[:]) -> u32 {
    var st = hash::crc32c_init();
    hash::crc32c_update(st, meta12);
    if payload.len > 0 { hash::crc32c_update(st, payload); }
    return hash::crc32c_final(st);
}

// Append one CRC-32C protected WAL record to `buf`.
fn append_record(buf: u8[>..]&, lsn: i64, payload: const u8[:]) -> bool {
    if lsn < 0 || payload.len > WAL_MAX_REC { return false; }
    let start = buf.len;
    push_le32(WAL_MAGIC, buf);
    push_le32(payload.len as! u32, buf);
    push_le64(lsn as! u64, buf);
    let crc = compute_rec_crc(buf[start + 4..start + 16], payload);
    push_le32(crc, buf);
    if payload.len > 0 { buf.append(payload); }
    return true;
}

// Decode and verify the WAL record starting at `pos`.
fn scan_next(buf: const u8[:], pos: i64) -> WalRecord {
    if pos < 0 || !wal_can_read_header(pos, buf.len) { return WalRecord { .. }; }
    if read_le32(buf, pos) != WAL_MAGIC { return WalRecord { .. }; }
    let plen = read_le32(buf, pos + 4) as i64;
    if plen > WAL_MAX_REC { return WalRecord { .. }; }
    let need = wal_record_wire_size(plen);
    if pos + need > buf.len { return WalRecord { .. }; }
    let lsn = read_le64(buf, pos + 8) as! i64;
    let stored_crc = read_le32(buf, pos + 16);
    let calc_crc = compute_rec_crc(buf[pos + 4..pos + 16], buf[pos + WAL_HDR_SIZE..pos + need]);
    if calc_crc != stored_crc { return WalRecord { .. }; }
    return WalRecord {
        lsn:         lsn,
        payload_off: pos + WAL_HDR_SIZE,
        payload_len: plen,
        next_pos:    pos + need,
        ok:          true,
    };
}

// Scan from byte 0 until EOF or first torn/corrupted record. Returns valid byte prefix length.
fn recover_prefix(buf: const u8[:], last_lsn_out: i64&, count_out: i64&) -> i64 {
    var pos:   i64 = 0;
    var count: i64 = 0;
    var last:  i64 = 0;
    while pos < buf.len {
        let rec = scan_next(buf, pos);
        if !rec.ok { break; }
        last = rec.lsn;
        count += 1;
        pos = rec.next_pos;
    }
    last_lsn_out = last;
    count_out = count;
    return pos;
}
