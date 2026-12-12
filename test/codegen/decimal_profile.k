// runtime-debug all-levels
fn digit(b: u8) -> bool { b >= '0' && b <= '9' }

fn scan(data: const u8[:], stop: i64) -> i64, i64, i64 {
    var pos = 0;
    var rows = 0;
    var total = 0;
    while pos < data.len {
        let start = pos;
        var value = 0;
        while pos < data.len && digit(data[pos]) {
            if pos - start == 4 { return -1, pos, total; }
            value = value * 10 + (data[pos] - '0');
            pos++;
        }
        if pos == data.len || data[pos] != ',' { return -2, pos, total; }
        pos++;
        rows++;
        total += value;
        if rows == stop { break; }
    }
    return rows, pos, total;
}

fn run(n: i64, stop: i64, mixed: bool) {
    var input: u8[>..] = [];
    var count = 0;
    var length = 0;
    var sum = 0;
    for i in n {
        let width = if i >= 32 { 1 + i % 4 } else if mixed { 3 + i % 2 } else { 2 };
        var v = 0;
        for j in width {
            let d = (i + j) % 10;
            input.push((48 + d) as u8);
            v = 10 * v + d;
        }
        input.push(',');
        if count != stop {
            count++;
            sum += v;
            length = input.len;
        }
    }
    let rows, pos, actual = scan(input, stop);
    assert(rows == count && pos == length && actual == sum);
    if stop == -1 {
        for i in 5 { input.push('9'); }
        let error, where_at, saved = scan(input, stop);
        assert(error == -1 && where_at == length + 4 && saved == sum);
    }
}

fn main() {
    for n in [0, 1, 31, 32, 33, 34, 129] {
        for stop in [-1, 1, 31, 32, 33, 34] {
            run(n, stop, true);
            run(n, stop, false);
        }
    }
    print("ok");
}
