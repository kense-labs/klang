// Wave 14 stdlib tests (100% line/branch coverage):
// net.resp, net.pgwire, net.mqtt, storage.wal, storage.lsm.

import std;
import net.resp;
import net.pgwire;
import net.mqtt;
import storage.wal;
import storage.lsm;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_resp() {
    assert(resp::resp_kind_valid(resp::RESP_SIMPLE));
    assert(!resp::resp_kind_valid(99));
    assert(resp::resp_frame_remaining(2, 5) == 3);
    assert(resp::resp_valid_array_count(3, 10));

    var wire: u8[>..] = [];
    resp::encode_simple("PONG", wire);
    resp::encode_error("ERR bad", wire);
    resp::encode_int(0, wire);
    resp::encode_int(-42, wire);
    resp::encode_bulk("hello", wire);
    resp::encode_null_bulk(wire);
    resp::encode_bool(true, wire);
    resp::encode_bool(false, wire);
    resp::encode_array_hdr(2, wire);
    wire.append("_\r\n*-1\r\n");

    var pos: i64 = 0;
    let f1 = resp::decode_frame(wire[..], pos);
    assert(f1.ok && f1.kind == resp::RESP_SIMPLE && eq_bytes(wire[f1.str_off..f1.str_off + f1.str_len], "PONG"));
    pos = f1.next_pos;

    let f2 = resp::decode_frame(wire[..], pos);
    assert(f2.ok && f2.kind == resp::RESP_ERROR && eq_bytes(wire[f2.str_off..f2.str_off + f2.str_len], "ERR bad"));
    pos = f2.next_pos;

    let f3 = resp::decode_frame(wire[..], pos);
    assert(f3.ok && f3.kind == resp::RESP_INT && f3.int_val == 0);
    pos = f3.next_pos;

    let f4 = resp::decode_frame(wire[..], pos);
    assert(f4.ok && f4.kind == resp::RESP_INT && f4.int_val == -42);
    pos = f4.next_pos;

    let f5 = resp::decode_frame(wire[..], pos);
    assert(f5.ok && f5.kind == resp::RESP_BULK && eq_bytes(wire[f5.str_off..f5.str_off + f5.str_len], "hello"));
    pos = f5.next_pos;

    let f6 = resp::decode_frame(wire[..], pos);
    assert(f6.ok && f6.kind == resp::RESP_NULL);
    pos = f6.next_pos;

    let f7 = resp::decode_frame(wire[..], pos);
    assert(f7.ok && f7.kind == resp::RESP_BOOL && f7.bool_val);
    pos = f7.next_pos;

    let f8 = resp::decode_frame(wire[..], pos);
    assert(f8.ok && f8.kind == resp::RESP_BOOL && !f8.bool_val);
    pos = f8.next_pos;

    let f9 = resp::decode_frame(wire[..], pos);
    assert(f9.ok && f9.kind == resp::RESP_ARRAY && f9.count == 2);
    pos = f9.next_pos;

    let f10 = resp::decode_frame(wire[..], pos);
    assert(f10.ok && f10.kind == resp::RESP_NULL);
    pos = f10.next_pos;

    let f11 = resp::decode_frame(wire[..], pos);
    assert(f11.ok && f11.kind == resp::RESP_NULL && f11.next_pos == wire.len);

    // Malformed / error paths
    assert(!resp::decode_frame(wire[..], -1).ok);
    assert(!resp::decode_frame("+NO_CRLF", 0).ok);
    assert(!resp::decode_frame(":\r\n", 0).ok);
    assert(!resp::decode_frame(":-\r\n", 0).ok);
    assert(!resp::decode_frame(":12x\r\n", 0).ok);
    assert(!resp::decode_frame("_extra\r\n", 0).ok);
    assert(!resp::decode_frame("#x\r\n", 0).ok);
    assert(!resp::decode_frame("$bad\r\n", 0).ok);
    assert(!resp::decode_frame("$5\r\nhi", 0).ok);
    assert(!resp::decode_frame("$3\r\nabcXX", 0).ok);
    assert(!resp::decode_frame("*bad\r\n", 0).ok);
    assert(!resp::decode_frame("*-2\r\n", 0).ok);
    assert(!resp::decode_frame("?unknown\r\n", 0).ok);
    print("resp ok");
}

fn test_pgwire() {
    assert(pgwire::pg_body_len(10) == 6);
    assert(pgwire::pg_frame_total_len(6) == 11);
    assert(pgwire::pg_tx_status_valid('I') && pgwire::pg_tx_status_valid('T') && pgwire::pg_tx_status_valid('E'));
    assert(!pgwire::pg_tx_status_valid('X'));

    var su: u8[>..] = [];
    pgwire::encode_startup("postgres", "mydb", su);
    assert(su.len > 8 && su[su.len - 1] == 0);

    var wire: u8[>..] = [];
    pgwire::encode_query("SELECT 1", wire);
    pgwire::encode_sync(wire);
    pgwire::encode_terminate(wire);
    pgwire::encode_tagged(pgwire::PG_MSG_READY, "I", wire);
    var row_body: u8[4] = [0, 2, 0, 0];
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, row_body[..], wire);

    var pos: i64 = 0;
    let m1 = pgwire::decode_msg(wire[..], pos);
    assert(m1.ok && m1.tag == pgwire::PG_MSG_QUERY && m1.body_len == 9);
    pos = m1.next_pos;

    let m2 = pgwire::decode_msg(wire[..], pos);
    assert(m2.ok && m2.tag == pgwire::PG_MSG_SYNC && m2.body_len == 0);
    pos = m2.next_pos;

    let m3 = pgwire::decode_msg(wire[..], pos);
    assert(m3.ok && m3.tag == pgwire::PG_MSG_TERM && m3.body_len == 0);
    pos = m3.next_pos;

    let m4 = pgwire::decode_msg(wire[..], pos);
    var st: u8 = 0;
    assert(pgwire::parse_ready_status(wire[..], m4, st) && st == 'I');
    pos = m4.next_pos;

    let m5 = pgwire::decode_msg(wire[..], pos);
    var cols: i64 = 0;
    assert(pgwire::parse_data_row_cols(wire[..], m5, cols) && cols == 2 && m5.next_pos == wire.len);

    // Error paths
    assert(!pgwire::decode_msg(wire[..], -1).ok);
    var bad_len: u8[5] = ['Z', 0, 0, 0, 2];
    assert(!pgwire::decode_msg(bad_len[..], 0).ok);
    var trunc: u8[5] = ['Z', 0, 0, 0, 10];
    assert(!pgwire::decode_msg(trunc[..], 0).ok);
    assert(!pgwire::parse_ready_status(wire[..], m5, st));
    var bad_rdy: u8[6] = ['Z', 0, 0, 0, 5, 'Q'];
    let m_br = pgwire::decode_msg(bad_rdy[..], 0);
    assert(!pgwire::parse_ready_status(bad_rdy[..], m_br, st));
    assert(!pgwire::parse_data_row_cols(wire[..], m4, cols));
    print("pgwire ok");
}

fn test_mqtt() {
    assert(mqtt::mqtt_varint_len(0) == 1);
    assert(mqtt::mqtt_varint_len(128) == 2);
    assert(mqtt::mqtt_varint_len(16384) == 3);
    assert(mqtt::mqtt_varint_len(2097152) == 4);
    assert(mqtt::mqtt_pack_fixed_hdr(mqtt::MQTT_PUBLISH, 2) == 0x32);
    assert(mqtt::mqtt_valid_qos(0) && mqtt::mqtt_valid_qos(1) && mqtt::mqtt_valid_qos(2));
    assert(!mqtt::mqtt_valid_qos(3));

    // Varint edge cases
    var vb: u8[>..] = [];
    assert(!mqtt::encode_varint(-1, vb));
    assert(mqtt::encode_varint(321, vb));
    var vp: i64 = 0;
    var vv: i64 = 0;
    assert(mqtt::decode_varint(vb[..], vp, vv) && vv == 321 && vp == 2);
    var bad_v: u8[4] = [0x80, 0x80, 0x80, 0x80];
    var vp2: i64 = 0;
    assert(!mqtt::decode_varint(bad_v[..], vp2, vv));

    var wire: u8[>..] = [];
    mqtt::encode_connect("k-client-1", 60, wire);
    assert(mqtt::encode_publish("sensors/temp", "23.5", 0, 0, wire));
    assert(mqtt::encode_publish("sensors/cmd", "on", 1, 77, wire));
    assert(!mqtt::encode_publish("bad", "x", 3, 0, wire));
    mqtt::encode_pingreq(wire);
    mqtt::encode_disconnect(wire);

    var pos: i64 = 0;
    let p1 = mqtt::decode_packet(wire[..], pos);
    assert(p1.ok && p1.pkt_type == mqtt::MQTT_CONNECT);
    pos = p1.next_pos;

    let p2 = mqtt::decode_packet(wire[..], pos);
    let pub0 = mqtt::parse_publish(wire[..], p2);
    assert(pub0.ok && pub0.qos == 0 && eq_bytes(wire[pub0.topic_off..pub0.topic_off + pub0.topic_len], "sensors/temp"));
    assert(eq_bytes(wire[pub0.payload_off..pub0.payload_off + pub0.payload_len], "23.5"));
    pos = p2.next_pos;

    let p3 = mqtt::decode_packet(wire[..], pos);
    let pub1 = mqtt::parse_publish(wire[..], p3);
    assert(pub1.ok && pub1.qos == 1 && pub1.packet_id == 77);
    assert(eq_bytes(wire[pub1.payload_off..pub1.payload_off + pub1.payload_len], "on"));
    pos = p3.next_pos;

    let p4 = mqtt::decode_packet(wire[..], pos);
    assert(p4.ok && p4.pkt_type == mqtt::MQTT_PINGREQ);
    pos = p4.next_pos;

    let p5 = mqtt::decode_packet(wire[..], pos);
    assert(p5.ok && p5.pkt_type == mqtt::MQTT_DISCONNECT && p5.next_pos == wire.len);

    // Error paths
    assert(!mqtt::decode_packet(wire[..], -1).ok);
    var bad_pt: u8[2] = [0x00, 0x00];
    assert(!mqtt::decode_packet(bad_pt[..], 0).ok);
    var bad_vl: u8[2] = [0x30, 0x80];
    assert(!mqtt::decode_packet(bad_vl[..], 0).ok);
    var trunc_p: u8[2] = [0x30, 0x10];
    assert(!mqtt::decode_packet(trunc_p[..], 0).ok);
    assert(!mqtt::parse_publish(wire[..], p4).ok);
    var bad_qos_pkt: u8[4] = [0x36, 0x02, 0x00, 0x00];
    let p_bq = mqtt::decode_packet(bad_qos_pkt[..], 0);
    assert(!mqtt::parse_publish(bad_qos_pkt[..], p_bq).ok);
    var bad_tlen: u8[4] = [0x30, 0x02, 0x00, 0x05];
    let p_bt = mqtt::decode_packet(bad_tlen[..], 0);
    assert(!mqtt::parse_publish(bad_tlen[..], p_bt).ok);
    var bad_pid: u8[5] = [0x32, 0x03, 0x00, 0x01, 'a'];
    let p_bp = mqtt::decode_packet(bad_pid[..], 0);
    assert(!mqtt::parse_publish(bad_pid[..], p_bp).ok);
    print("mqtt ok");
}

fn test_wal() {
    assert(wal::wal_record_wire_size(10) == 30);
    assert(wal::wal_next_lsn(5) == 6);
    assert(wal::wal_can_read_header(0, 20));

    var log: u8[>..] = [];
    assert(!wal::append_record(log, -1, "x"));
    assert(wal::append_record(log, 1, "put:a=1"));
    assert(wal::append_record(log, 2, "put:b=2"));
    assert(wal::append_record(log, 3, ""));

    var last_lsn: i64 = 0;
    var cnt:      i64 = 0;
    let valid_len = wal::recover_prefix(log[..], last_lsn, cnt);
    assert(valid_len == log.len && last_lsn == 3 && cnt == 3);

    let r1 = wal::scan_next(log[..], 0);
    assert(r1.ok && r1.lsn == 1 && eq_bytes(log[r1.payload_off..r1.payload_off + r1.payload_len], "put:a=1"));

    // Torn tail recovery
    let full_len = log.len;
    log.append("torn");
    let valid2 = wal::recover_prefix(log[..], last_lsn, cnt);
    assert(valid2 == full_len && last_lsn == 3 && cnt == 3);

    // Tampered payload byte breaks CRC-32C -> stops before tampered record
    var bad = log[0..full_len];
    var copy: u8[>..] = [];
    copy.append(bad);
    copy[r1.next_pos + 20] ^= 0xff;
    let valid3 = wal::recover_prefix(copy[..], last_lsn, cnt);
    assert(valid3 == r1.next_pos && last_lsn == 1 && cnt == 1);

    // Header error paths (bad magic, huge len, truncated payload)
    assert(!wal::scan_next(copy[..], -1).ok);
    var bad_magic: u8[20] = [0; 20];
    assert(!wal::scan_next(bad_magic[..], 0).ok);
    var huge_rec: u8[>..] = [];
    let _ = wal::append_record(huge_rec, 1, "abc");
    huge_rec[7] = 0x10; // huge payload len > WAL_MAX_REC
    assert(!wal::scan_next(huge_rec[..], 0).ok);
    var trunc_rec: u8[>..] = [];
    let _ = wal::append_record(trunc_rec, 1, "abcdef");
    assert(!wal::scan_next(trunc_rec[0..22], 0).ok);
    print("wal ok");
}

fn test_lsm() {
    assert(lsm::lsm_valid_slot(0, 3) && !lsm::lsm_valid_slot(3, 3));
    assert(lsm::lsm_merge_upper_bound(3, 4) == 7);
    assert(lsm::lsm_midpoint(0, 10) == 5);

    var older = lsm::MemTable {};
    lsm::put(older, "b", "2");
    lsm::put(older, "a", "1");
    lsm::put(older, "c", "3");
    lsm::put(older, "ab", "12");
    lsm::put(older, "a", "1_v2"); // overwrite in place
    assert(lsm::count(older) == 4);
    let va, sa = lsm::get(older, "a");
    assert(sa == 1 && eq_bytes(va, "1_v2"));
    let _, sm = lsm::get(older, "zzz");
    assert(sm == 0);

    var newer = lsm::MemTable {};
    lsm::put(newer, "b", "2_new");
    lsm::del(newer, "c");
    lsm::put(newer, "d", "4");
    lsm::put(newer, "0", "zero");
    let _, st = lsm::get(newer, "c");
    assert(st == -1);

    // Merge keeping tombstones (L0 -> L1)
    var mid = lsm::MemTable {};
    lsm::merge(newer, older, false, mid);
    let _, st_c = lsm::get(mid, "c");
    assert(st_c == -1);
    let vb, sb = lsm::get(mid, "b");
    assert(sb == 1 && eq_bytes(vb, "2_new"));

    // Bottom compaction dropping tombstones + remaining tail loop on older
    var older2 = lsm::MemTable {};
    lsm::put(older2, "z", "last");
    var compact = lsm::MemTable {};
    lsm::merge(mid, older2, true, compact);
    let _, sc_dropped = lsm::get(compact, "c");
    assert(sc_dropped == 0);
    let vz, sz = lsm::get(compact, "z");
    assert(sz == 1 && eq_bytes(vz, "last"));

    // Encode SSTable (from `mid` which has live + tombstone) and binary-search lookup
    var sst: u8[>..] = [];
    lsm::encode_sstable(mid, sst);
    let sv0, ss0 = lsm::sstable_get(sst[..], "0");
    assert(ss0 == 1 && eq_bytes(sv0, "zero"));
    let svd, ssd = lsm::sstable_get(sst[..], "d");
    assert(ssd == 1 && eq_bytes(svd, "4"));
    let _, ssc = lsm::sstable_get(sst[..], "c");
    assert(ssc == -1);
    let _, ssm = lsm::sstable_get(sst[..], "missing");
    assert(ssm == 0);
    var tiny: u8[2] = [0, 0];
    let _, sst_bad = lsm::sstable_get(tiny[..], "a");
    assert(sst_bad == 0);
    var empty_mt = lsm::MemTable {};
    var empty_sst: u8[>..] = [];
    lsm::encode_sstable(empty_mt, empty_sst);
    let _, sst_emp = lsm::sstable_get(empty_sst[..], "a");
    assert(sst_emp == 0);
    print("lsm ok");
}

fn main() {
    test_resp();
    test_pgwire();
    test_mqtt();
    test_wal();
    test_lsm();
}
