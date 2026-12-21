// runtime-debug all-levels
var global_total: u64 = 0;
fn add(data: const u8[:], dest: u64&) {
    for b in data { dest += b; }
    for b in data { global_total += b; }
}
fn main() {
    var data: u8[>..] = [];
    for i in 513 { data.push(1); }
    var v: u64 = 0;
    add(data[..], v);
    for b in data { v += b; }
    assert(v == 1026 && global_total == 513);
    print("ok");
}
