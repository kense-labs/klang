// A checked `as` of an f32 sum of fields or elements wraps like the same sum
// held in a local (§6.3). The values are loaded, so the cast is emitted:
// past 2^63 a raw C cast would saturate to i64 max instead of wrapping.
struct P { x: f32, y: f32, z: f32 }

fn main() {
    var ps: P[>..] = [P { x: 1e20, y: 1e20, z: 1e20 }];
    let p = ps[0];
    let pair = p.x + p.y;
    print((p.x + p.y) as i64);
    print(pair as i64);
    let triple = p.x + p.y + p.z;
    print((p.x + p.y + p.z) as i64);
    print(triple as i64);

    var fs: f32[>..] = [1e20, 1e20];
    let elem = fs[0] + fs[1];
    print((fs[0] + fs[1]) as i64);
    print(elem as i64);

    // A struct literal's fields take the same cast.
    let lit = P { x: 1e20, y: 1e20, z: 0.0 }.x + P { x: 1e20, y: 1e20, z: 0.0 }.y;
    print((P { x: 1e20, y: 1e20, z: 0.0 }.x + P { x: 1e20, y: 1e20, z: 0.0 }.y) as i64);
    print(lit as i64);

    var qs: P[>..] = [P { x: 1.0, y: 2.0, z: 0.0 }];
    let q = qs[0];
    print((q.x + q.y) as i64);
}
