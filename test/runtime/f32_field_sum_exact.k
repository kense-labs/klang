// runtime-define: K_DEBUG=1
// A checked `as` of an f32 field sum aborts when truncation would change the
// value (§6.3), naming that fact. 1.5 + 0.25 is 1.75, which is not an i64.
// The fields are loaded so the cast cannot be folded away.
struct P { x: f32, y: f32 }

fn main() {
    var ps: P[>..] = [P { x: 1.5, y: 0.25 }];
    let p = ps[0];
    print((p.x + p.y) as i64);
}
