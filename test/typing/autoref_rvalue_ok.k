// §3.8, §4.1: auto-referencing rvalues into const/optional reference parameters
// materializes a statement-lived temporary cleanly without pointer/int confusion.
fn take_cref(x: const i64&) -> i64 { return x; }
fn take_copt(opt: const i64?) -> i64 { return opt ?? 0; }
fn take_opt(opt: i64?) -> i64 { return opt ?? 0; }
fn take_arr(a: const i64[2]&) -> i64 { return a[0] + a[1]; }
async fn async_opt(opt: const i64?) -> i64 { return opt ?? 0; }

fn main() {
    assert(take_cref(5) == 5);
    assert(take_copt(5) == 5);
    assert(take_opt(5) == 5);
    assert(take_arr([10, 32]) == 42);
    assert(take_cref(1 + 2) == 3);
    let x = 42;
    assert(async_opt(x).join() == 42);
    assert(async_opt(null).join() == 0);
    print("ok");
}
