// error: defer body calls fail, which uses a long-distance return
fn fail(code: i64) { return code from run; }
fn step(n: i64) -> i64 {
    let _ = { defer fail(n); 0 };
    return n;
}
fn run(n: i64) -> i64 {
    return step(n);
}
fn main() { print(run(1)); }
