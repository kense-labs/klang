// Test every generated initial horizontal component and every step count.
import os;
import binary;

fn main() {
    var checks = 0;
    for p in 1024 {
        for bucket in 256 {
            let pos = p as f32;
            let speed = (bucket - 128) as f32 / 16.0;
            var repeated = pos;
            for step in 201 {
                let linear = pos + speed * step;
                let scaled = p * 16 + (bucket - 128) * step;
                if binary::bits_of_f32(linear) != binary::bits_of_f32(repeated) ||
                   linear * 16.0 != scaled {
                    print("mismatch ", p, " ", bucket, " ", step);
                    exit(1);
                }
                checks++;
                if step < 200 { repeated += speed; }
            }
        }
    }
    print(checks);
}
