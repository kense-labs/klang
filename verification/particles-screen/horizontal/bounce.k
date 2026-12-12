// Reference the scalar update at every step, including its explicit zero.
import os;
import std;
import binary;

fn main() {
    var checks = 0;
    var impacts = 0;
    for pos in 1024 {
        for speed in 256 {
            var y = pos as f32;
            var v = (speed - 128) as f32 / 16.0;
            var height = y;
            var velocity = v;
            for step in 200 {
                velocity -= 0.0625;
                height += velocity;
                if height < 0.0 {
                    height = 0.0 - height;
                    velocity = 0.0 - velocity * 0.5;
                    impacts++;
                }
                v -= 0.0625;
                y += v;
                let hit = if y < 0.0 { 1 as u32 } else { 0 as u32 };
                y = abs(y);
                v *= binary::f32_of_bits(0x3f800000 ^ (hit * 0x80800000));
                if binary::bits_of_f32(y) != binary::bits_of_f32(height) ||
                   binary::bits_of_f32(v) != binary::bits_of_f32(velocity) {
                    print("mismatch ", pos, " ", speed, " ", step);
                    exit(1);
                }
                checks++;
            }
        }
    }
    print(checks, " ", impacts);
}
