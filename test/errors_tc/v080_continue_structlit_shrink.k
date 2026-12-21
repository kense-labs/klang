// error: cannot pop xs while r
// An escaping `continue` nested inside a struct literal must prevent cutting off
// the enclosing loop in shrink analysis.
struct Box { x: i64 }

fn main() {
    var xs: i64[>..<] = [1, 2, 3];
    for _ in 0..2 {
        let r .= xs[0];
        let _ = Box { x: if r > 0 { xs.pop(); continue; } else { 0 } };
        print(r);
    }
}
