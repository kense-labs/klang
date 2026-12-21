// error: a borrowed task argument needs a stable storage owner
// §9.2: an async fn taking a borrowed optional reference cannot borrow a temporary literal across suspension.
async fn f(opt: const i64?) -> i64 { return opt ?? 0; }
fn main() {
    print(f(5).join());
}
