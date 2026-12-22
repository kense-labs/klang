// The K standard library: `storage.btree_page` — pure-K fixed-size 4 KiB
// slotted B-Tree page layout (slot directory growing upward, payload growing
// downward, in-place delete & compaction) with formally verified space bounds.

namespace btree_page;

import std;

const BT_PAGE_SIZE: i64 = 4096;
const BT_HDR_SIZE:  i64 = 16;

root struct SlottedPage {
    buf:        u8[>..] = [],
    num_slots:  i64     = 0,
    live_slots: i64     = 0,
    data_top:   i64     = BT_PAGE_SIZE,
}

fn bt_slot_dir_end(num_slots: i64) -> i64
    requires 0 <= num_slots && num_slots <= 1024
    ensures exact: result == BT_HDR_SIZE + num_slots * 4 && result >= BT_HDR_SIZE
{
    return BT_HDR_SIZE + num_slots * 4;
}

fn bt_free_bytes(slot_end: i64, data_top: i64) -> i64
    requires 0 <= slot_end && slot_end <= data_top && data_top <= 65536
    ensures bounded: 0 <= result && result == data_top - slot_end
{
    return data_top - slot_end;
}

// Mathematical abstract free-space View & Seq<int> slot directory refinement (zero runtime overhead).
struct PageMeta {
    num_slots:  i64 = 0,
    live_slots: i64 = 0,
    data_top:   i64 = BT_PAGE_SIZE,
}

spec fn view(m: PageMeta) -> int {
    return m.data_top - (BT_HDR_SIZE + m.num_slots * 4);
}

spec fn page_step_insert(m: PageMeta, rec_len: i64) -> PageMeta {
    return PageMeta { num_slots: m.num_slots + 1, live_slots: m.live_slots + 1, data_top: m.data_top - rec_len };
}

proof fn btree_insert_view_refinement(m: PageMeta, rec_len: i64)
    requires 0 <= m.num_slots && m.num_slots <= 1000 &&
             BT_HDR_SIZE + m.num_slots * 4 <= m.data_top && m.data_top <= BT_PAGE_SIZE &&
             1 <= rec_len && rec_len + 4 <= m.view()
    ensures free_dec: page_step_insert(m, rec_len).view() == m.view() - rec_len - 4 &&
                      page_step_insert(m, rec_len).view() >= 0
{}

proof fn btree_slot_seq_refinement(slots: Seq<int>, rec_off: int)
    ensures appended: seq_len(seq_push(slots, rec_off)) == seq_len(slots) + 1 &&
                      seq_get(seq_push(slots, rec_off), seq_len(slots)) == rec_off
{}

opaque spec fn bt_page_used(num_slots: nat, payload_bytes: nat) -> int {
    return 16 + num_slots * 4 + payload_bytes;
}

proof fn bt_insert_preserves_space(slot_end: int, data_top: int, rec_len: int)
    requires 0 <= slot_end && slot_end <= data_top && 1 <= rec_len && rec_len + 4 <= data_top - slot_end
    ensures fits: slot_end + 4 <= data_top - rec_len
{}

fn bt_can_fit(free_bytes: i64, rec_len: i64) -> bool
    requires 0 <= free_bytes && free_bytes <= 65536 && 1 <= rec_len && rec_len <= 65536
    ensures exact: result == (rec_len + 4 <= free_bytes)
{
    ghost {
        if rec_len + 4 <= free_bytes {
            bt_insert_preserves_space(0, free_bytes, rec_len);
        }
        prove(bt_page_used(0, rec_len as nat) == 16 + (rec_len as int)) by {
            reveal(bt_page_used);
        }
    }
    return rec_len + 4 <= free_bytes;
}

fn put_u16_le(buf: u8[:], off: i64, v: u16) {
    buf[off] = (v & 0xFF) as! u8;
    buf[off + 1] = ((v >> 8) & 0xFF) as! u8;
}

fn get_u16_le(buf: const u8[:], off: i64) -> i64 {
    return buf[off] | ((buf[off + 1] as i64) << 8);
}

fn write_header(p: SlottedPage&) {
    put_u16_le(p.buf[..], 0, p.num_slots as! u16);
    put_u16_le(p.buf[..], 2, p.live_slots as! u16);
    put_u16_le(p.buf[..], 4, p.data_top as! u16);
}

fn init(p: SlottedPage&) {
    p.buf.resize(0);
    p.buf.resize(BT_PAGE_SIZE, 0);
    p.num_slots = 0;
    p.live_slots = 0;
    p.data_top = BT_PAGE_SIZE;
    write_header(p);
}

fn free_space(p: const SlottedPage&) -> i64 {
    return bt_free_bytes(bt_slot_dir_end(p.num_slots), p.data_top);
}

fn live_count(p: const SlottedPage&) -> i64 {
    return p.live_slots;
}

fn insert(p: SlottedPage&, payload: const u8[:]) -> i64 {
    if payload.len == 0 || payload.len > BT_PAGE_SIZE { return -1; }
    if !bt_can_fit(free_space(p), payload.len) { return -1; }
    let slot_id = p.num_slots;
    let rec_off = p.data_top - payload.len;
    for i in payload.len {
        p.buf[rec_off + i] = payload[i];
    }
    let dir_off = BT_HDR_SIZE + slot_id * 4;
    put_u16_le(p.buf[..], dir_off, rec_off as! u16);
    put_u16_le(p.buf[..], dir_off + 2, payload.len as! u16);
    p.num_slots += 1;
    p.live_slots += 1;
    p.data_top = rec_off;
    write_header(p);
    return slot_id;
}

fn get(p: const SlottedPage&, slot_id: i64, out: u8[>..]&) -> bool {
    if slot_id < 0 || slot_id >= p.num_slots { return false; }
    let dir_off = BT_HDR_SIZE + slot_id * 4;
    let rec_off = get_u16_le(p.buf[..], dir_off);
    let rec_len = get_u16_le(p.buf[..], dir_off + 2);
    if rec_len == 0 { return false; }
    out.append(p.buf[rec_off..rec_off + rec_len]);
    return true;
}

fn remove(p: SlottedPage&, slot_id: i64) -> bool {
    if slot_id < 0 || slot_id >= p.num_slots { return false; }
    let dir_off = BT_HDR_SIZE + slot_id * 4;
    let rec_len = get_u16_le(p.buf[..], dir_off + 2);
    if rec_len == 0 { return false; }
    put_u16_le(p.buf[..], dir_off, 0);
    put_u16_le(p.buf[..], dir_off + 2, 0);
    p.live_slots -= 1;
    write_header(p);
    return true;
}

fn compact(p: SlottedPage&) {
    var tmp: u8[>..] = [];
    tmp.resize(BT_PAGE_SIZE, 0);
    var new_top = BT_PAGE_SIZE;
    for i in p.num_slots {
        let dir_off = BT_HDR_SIZE + i * 4;
        let rec_off = get_u16_le(p.buf[..], dir_off);
        let rec_len = get_u16_le(p.buf[..], dir_off + 2);
        if rec_len > 0 {
            new_top -= rec_len;
            for j in rec_len {
                tmp[new_top + j] = p.buf[rec_off + j];
            }
            put_u16_le(tmp[..], dir_off, new_top as! u16);
            put_u16_le(tmp[..], dir_off + 2, rec_len as! u16);
        }
    }
    for i in BT_PAGE_SIZE { p.buf[i] = tmp[i]; }
    p.data_top = new_top;
    write_header(p);
}
