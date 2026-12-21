// from_bytes verifies an untrusted image before it becomes a value (§12):
// non-canonical varints, bools and length prefixes are rejected while their
// canonical forms load, and a reference offset as large as INT64_MAX is
// rejected without overflowing.
struct V { x: varint }
struct B { flags: bool[2] }
struct Triplet {
    a: u8,
    b: u8,
    c: u8,
}
struct Node {
    tag: u8,
    next: Node&<u64>?
}

fn serialize_canonical() {
    // Nine continuation groups leave exactly one bit in an i64.
    var wide: u8[11] = [10, 255, 255, 255, 255, 255, 255, 255, 255, 255, 1];
    let full, valid = from_bytes<V[>..]>(wide);
    assert(valid && full.len == 1);
    for item in full { assert(item.x == -9223372036854775807 - 1); }
    for last in [0, 2, 128, 255] {
        wide[10] = last as u8;
        let rejected, accepted = from_bytes<V[>..]>(wide);
        assert(!accepted && rejected.len == 0);
    }
    let badvar: u8[3] = [2, 128, 0];
    let vs, vok = from_bytes<V[>..]>(badvar);
    assert(!vok && vs.len == 0);
    let badbool: u8[2] = [1, 2];
    let bs, bok = from_bytes<bool[>..]>(badbool);
    assert(!bok && bs.len == 0);
    let nested: u8[3] = [2, 0, 255];
    let ns, nok = from_bytes<B[>..]>(nested);
    assert(!nok && ns.len == 0);
    let badprefix: u8[2] = [128, 0];
    let ps, pok = from_bytes<u8[>..]>(badprefix);
    assert(!pok && ps.len == 0);
    let values: V[>..] = [V { 0 }, V { -1 }, V { 64 }, V { -9223372036854775808 }];
    let image = to_bytes(values);
    let copy, ok = from_bytes<V[>..]>(image);
    assert(ok && values == copy);
    let goodbool: u8[3] = [2, 0, 1];
    let good, goodok = from_bytes<bool[>..]>(goodbool);
    assert(goodok && !good[0] && good[1]);
    print("canonical images verified");
}

fn serialize_prefix_boundaries() {
    // Exhaust every candidate prefix for short fixed-width images.
    // At 129 total bytes a canonical length has no solution.
    for payload_size in 129 {
        var short: u8[>..] = [];
        short.resize(payload_size + 1, 0);
        for prefix in 256 {
            short[0] = prefix as u8;
            let bytes, valid = from_bytes<u8[>..]>(short);
            let expected = payload_size < 128 && prefix == payload_size;
            assert(valid == expected);
            assert(bytes.len == (if expected { payload_size } else { 0 }));
        }
    }
    let absent: u8[:] = default<u8[:]>();
    let empty, present = from_bytes<V[>..]>(absent);
    assert(!present && empty.len == 0);
    for n in [0, 1, 126, 127, 128, 129, 16383, 16384] {
        var payload: V[>..] = [];
        for i in n {
            payload.push(V { 0 });
        }
        let image = to_bytes(payload);
        let back, ok = from_bytes<V[>..]>(image);
        assert(ok && back == payload);
        let cut, cut_ok = from_bytes<V[>..]>(image[..image.len - 1]);
        assert(!cut_ok && cut.len == 0);
    }
    // Total length 129 falls between the one- and two-byte prefix ranges.
    var gap: u8[>..] = [127];
    gap.resize(129, 0);
    let extra, extra_ok = from_bytes<V[>..]>(gap);
    assert(!extra_ok && extra.len == 0);
    gap[0] = 255;
    let longer, longer_ok = from_bytes<V[>..]>(gap);
    assert(!longer_ok && longer.len == 0);
}

fn serialize_fixed_stride() {
    let image: u8[7] = [6, 1, 2, 3, 4, 5, 6];
    let items, ok = from_bytes<Triplet[>..]>(image);
    assert(ok && items.len == 2 && items[0] == Triplet { 1, 2, 3 } && items[1] == Triplet { 4, 5, 6 });
    let partial: u8[8] = [7, 1, 2, 3, 4, 5, 6, 7];
    let rest, rest_ok = from_bytes<Triplet[>..]>(partial);
    assert(!rest_ok && rest.len == 0);
    let empty_image: u8[1] = [0];
    let empty, empty_ok = from_bytes<Triplet[>..]>(empty_image);
    assert(empty_ok && empty.len == 0);
}

fn serialize_offset_overflow() {
    // The reference field begins at byte 1 and holds INT64_MAX.
    // Reject the image without overflowing when locating its target.
    let image: u8[10] = [9, 0, 255, 255, 255, 255, 255, 255, 255, 127];
    let nodes,
    ok = from_bytes<Node[>..]>(image);
    assert(!ok && nodes.len == 0);
    print(ok, " ", nodes.len);
}

struct FrameItem { tag: u8, data: u8[] }

fn serialize_singleton() {
    var item = FrameItem { tag: 9, data: [1, 2, 3] };
    let frame = to_bytes([copy(item)]);
    var staged: FrameItem[>..] = [copy(item)];
    let expected = to_bytes(staged);
    item.tag = 17;
    item.data[0] = 42;
    assert(frame.len == expected.len);
    for i in 0..frame.len { assert(frame[i] == expected[i]); }
    let values, ok = from_bytes<FrameItem[>..]>(frame);
    assert(ok && values.len == 1);
    for value in values { assert(value.tag == 9 && value.data[0] == 1); }
}

fn main() {
    serialize_singleton();
    serialize_canonical();
    serialize_prefix_boundaries();
    serialize_fixed_stride();
    serialize_offset_overflow();
}
