// Change one byte per pass to keep every reduction observable.
fn scan(n: i64, passes: i64) -> u64 {
    var data: u8[>..] = [];
    for i in n { data.push(((i * 97 + 3) % 256) as u8); }
    var total: u64 = 0xffffffffffffffff;
    for r in passes {
        data[r % n] = (r % 256) as u8;
        for b in data { total += b; }
    }
    return total;
}

fn main() {
    print(scan(7, 4000000));
    print(scan(16, 4000000));
    print(scan(255, 500000));
    print(scan(256, 500000));
    print(scan(257, 500000));
    print(scan(65537, 4096));
}
