import rng;
import vec;

let DEPTH = 13;                          // BENCH_N
let FRAMES = 16;
let MAXKIDS = 4;

struct Xf { m: f32[9], t: float3 }
// The length byte of the child list sits at offset 100, so the u32 slots
// start at 101 and a 117-byte stride walks every later node off a 4-byte
// boundary. Three bytes put those slots on a boundary and the stride at 120.
struct SNode { id: i32, local: Xf, world: Xf, pad 3, kids: (SNode&<u32>)[..MAXKIDS] }

var pool: SNode[>..] = [];

let IDENT = Xf { m: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0], t: float3_0 };

// One of twelve axis-aligned rotations, from the seed.
fn rotation(seed: u64) -> f32[9] {
    let axis = xs_mod(seed, 3);
    let quarter = xs_mod(seed >> 8, 4);
    var c: f32 = 1.0;
    var s: f32 = 0.0;
    if quarter == 1 { c = 0.0; s = 1.0; }
    else if quarter == 2 { c = -1.0; s = 0.0; }
    else if quarter == 3 { c = 0.0; s = -1.0; }
    if axis == 0 { return [1.0, 0.0, 0.0, 0.0, c, 0.0 - s, 0.0, s, c]; }
    if axis == 1 { return [c, 0.0, s, 0.0, 1.0, 0.0, 0.0 - s, 0.0, c]; }
    return [c, 0.0 - s, 0.0, s, c, 0.0, 0.0, 0.0, 1.0];
}

// The node is pushed before its children so the parent's child links are
// filled in as the children are built; the base case returns first, which
// tells the checker the recursive results are rooted at the pool.
recursive fn build(depth: i64, seed: u64) -> SNode& {
    let r = xs_next(seed);
    let nd: SNode& = pool.push(SNode {
        id: pool.len as i32,
        local: Xf { m: rotation(r), t: float3 { xs_mod(r >> 16, 9),
                                               xs_mod(r >> 24, 9),
                                               xs_mod(r >> 32, 9) } },
        world: IDENT,
        kids: [] });
    if depth == 0 { return nd; }
    let n = 1 + xs_mod(r >> 40, MAXKIDS);
    for i in n {
        let c: SNode& = build(depth - 1, xs_next(r + i as u64));
        nd.kids.push(c);
    }
    return nd;
}

checkfree recursive fn update(n: SNode&, parent: Xf&) -> i64 {
    // Copy the parent once. Composing through n.world reloads it after every
    // store, because that address is inside the pool the child writes.
    let p0 = parent.m[0];
    let p1 = parent.m[1];
    let p2 = parent.m[2];
    let p3 = parent.m[3];
    let p4 = parent.m[4];
    let p5 = parent.m[5];
    let p6 = parent.m[6];
    let p7 = parent.m[7];
    let p8 = parent.m[8];
    let tx = parent.t.x;
    let ty = parent.t.y;
    let tz = parent.t.z;
    let l0 = n.local.m[0];
    let l1 = n.local.m[1];
    let l2 = n.local.m[2];
    let l3 = n.local.m[3];
    let l4 = n.local.m[4];
    let l5 = n.local.m[5];
    let l6 = n.local.m[6];
    let l7 = n.local.m[7];
    let l8 = n.local.m[8];
    let lx = n.local.t.x;
    let ly = n.local.t.y;
    let lz = n.local.t.z;
    n.world.m[0] = p0 * l0 + p1 * l3 + p2 * l6;
    n.world.m[1] = p0 * l1 + p1 * l4 + p2 * l7;
    n.world.m[2] = p0 * l2 + p1 * l5 + p2 * l8;
    n.world.m[3] = p3 * l0 + p4 * l3 + p5 * l6;
    n.world.m[4] = p3 * l1 + p4 * l4 + p5 * l7;
    n.world.m[5] = p3 * l2 + p4 * l5 + p5 * l8;
    n.world.m[6] = p6 * l0 + p7 * l3 + p8 * l6;
    n.world.m[7] = p6 * l1 + p7 * l4 + p8 * l7;
    n.world.m[8] = p6 * l2 + p7 * l5 + p8 * l8;
    n.world.t.x = p0 * lx + p1 * ly + p2 * lz + tx;
    n.world.t.y = p3 * lx + p4 * ly + p5 * lz + ty;
    n.world.t.z = p6 * lx + p7 * ly + p8 * lz + tz;
    // Every node is reached from the root. Summing the exact translation
    // here matches a later pool scan, and the integer sum is order-free.
    var s = (n.world.t.x + n.world.t.y + n.world.t.z) as i64;
    for k in n.kids { s += update(k, n.world); }
    return s;
}

fn main() {
    let root: SNode& = build(DEPTH, 12345);
    var total = 0;
    for f in FRAMES {
        // A seventh of the nodes move each frame: the animation.
        let step = (f % 5) as f32;
        // build assigns the current pool index to each id before insertion.
        var index = f % 7;
        while index < pool.len {
            pool[index].local.t.x = step;
            pool[index].local.t.z = 8.0 - step;
            index += 7;
        }
        total += update(root, IDENT);
    }
    print(pool.len);
    print(total);
}
