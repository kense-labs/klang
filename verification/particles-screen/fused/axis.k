// Exhaust the independent axis inputs, including combinations not produced by
// the chosen RNG seed. Compare the two binary32 updates after every step.
import std;
import binary;

fn same(a: f32, b: f32) -> bool {
    return binary::bits_of_f32(a) == binary::bits_of_f32(b);
}

fn main() {
    var impacts = 0;
    var paths = 0;
    var wider_diff = 0;
    var largest = 0;
    for pos in 1024 {
        for speed in 256 {
            let dx = (speed - 128) as f32 / 16.0;
            var x = pos as f32;
            var y = x;
            var v = dx;
            var h = y;
            var u = v;
            var wide_y = y as f64;
            var wide_v = v as f64;
            for step in 200 {
                x += dx;
                assert(x * 16.0 == (pos * 16 + (step + 1) * (speed - 128)));
                // First rounding witness for speed bin 42, scaled by 2^30.
                if pos == 0 && speed == 42 && step == 191 {
                    assert(y * 1073741824.0 == 38098212.0);
                    assert(v * 1073741824.0 == 22369646.0);
                }
                v += -0.0625;
                if pos == 0 && speed == 42 && step == 191 {
                    assert(v * 1073741824.0 == -44739216.0);
                }
                y += v;
                if y < 0.0 {
                    y = 0.0 - y;
                    v = 0.0 - v * 0.5;
                    impacts++;
                }
                u -= 0.0625;
                h += u;
                let bounce = h < 0.0;
                assert(binary::bits_of_f32(h) != 0x80000000);
                h = abs(h);
                u = if bounce { u * (-0.5) } else { u };
                assert(same(y, h) && same(v, u));
                assert(h >= 0.0 && h < 4096.0 && u > -32.0 && u < 32.0);
                wide_v -= 0.0625;
                wide_y += wide_v;
                if wide_y < 0.0 {
                    wide_y = 0.0 - wide_y;
                    wide_v = 0.0 - wide_v * 0.5;
                }
            }
            let height = (y * 16.0) as! i64;
            if height > largest { largest = height; }
            if wide_y != y || wide_v != v { wider_diff++; }
            paths++;
        }
    }
    print(paths, " ", paths * 200, " ", impacts, " ", largest, " ", wider_diff);
}
