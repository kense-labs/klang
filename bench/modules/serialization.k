import os;
import std;

struct Encoded {
    value: varint,
}

fn decode_fixed(rounds: i64, width: i64) -> i64 {
    var values: i64[>..] = [];
    for j in width {
        values.push(j + 1);
    }
    let frame = to_bytes(values);
    var checksum: i64 = 0;
    for i in rounds {
        let restored, ok = from_bytes<i64[>..]>(frame);
        assert(ok && restored.len == width);
        for value in restored {
            checksum += value;
        }
    }
    checksum
}

fn decode_varint(rounds: i64, width: i64, multiplier: i64) -> i64 {
    var values: Encoded[>..] = [];
    for j in width {
        values.push(Encoded { value: (j + 1) * multiplier });
    }
    let frame = to_bytes(values);
    var checksum: i64 = 0;
    for i in rounds {
        let restored, ok = from_bytes<Encoded[>..]>(frame);
        assert(ok && restored.len == width);
        for value in restored {
            checksum += value.value;
        }
    }
    checksum
}

fn main() {
    let argv = args();
    assert(argv.len == 5);
    let rounds, rounds_ok = parse_int(argv[2]);
    let width, width_ok = parse_int(argv[3]);
    let mult, mult_ok = parse_int(argv[4]);
    assert(rounds_ok && width_ok && mult_ok && rounds > 0 && width > 0 && mult > 0);
    if argv[1] == "fixed" {
        print(decode_fixed(rounds, width));
    } else {
        assert(argv[1] == "varint");
        print(decode_varint(rounds, width, mult));
    }
}
