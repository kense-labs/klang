// runtime-define: K_DEBUG=1
fn reduce(data: const i64[:], seed: i64) -> i64 {
    var total = seed;
    for mask in 4 {
        for x in data { total += mask ^ x; }
    }
    return total;
}

fn main() {
    let values: i64[2] = [2, -1];
    print(reduce(values, 9223372036854775804));
}
