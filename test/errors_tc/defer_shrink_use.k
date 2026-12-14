// error: is still used: it may refer into
// A defer body runs at scope exit, so shrinking an array while a defer still reads a view into it is rejected.
fn main() {
    var a: i64[>..<] = [10, 20, 30];
    let v = a[..];
    defer { print(v[0]); }
    a.clear();
}
