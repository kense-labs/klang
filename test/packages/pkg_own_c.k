// A program with C of its own: the sidecar pkg_own_c.build names the C file
// and a define (docs/design/packages.md §4.7, §5.1). k build compiles
// and links it; k run builds it into a library the in-process run
// loads, and the extern fns reach it either way.
import channel;
import std;

extern fn own_c_sum(a: i32, b: i32) -> i32;
extern fn own_c_count(s: const u8[:], c: u8) -> i64;
extern fn own_c_task_roundtrip(job: task<bool>) -> task<bool>;

async fn ready_true() -> bool {
    return true;
}

fn main() {
    print(own_c_sum(2, 3));
    print(own_c_count("banana", 'a'));

    let ch = channel::open_bytes(1);
    defer channel::release(ch);
    own_c_task_roundtrip(channel::send_async(ch, "cancelled")).cancel();
    assert(channel::len(ch) == 0);
    let sent = own_c_task_roundtrip(channel::send_async(ch, "queued")).join();
    var bytes: u8[>..] = [];
    assert(channel::try_recv(ch, bytes) == 1 && bytes == "queued");
    let ready = own_c_task_roundtrip(ready_true()).join();
    print("foreign tasks ", sent, " ", ready);
}
