fn compare(a: Body[5]&, b: Body[5]&) {
    for i in 5 {
        assert(binary::bits_of_f64(a[i].x) == binary::bits_of_f64(b[i].x));
        assert(binary::bits_of_f64(a[i].y) == binary::bits_of_f64(b[i].y));
        assert(binary::bits_of_f64(a[i].z) == binary::bits_of_f64(b[i].z));
        assert(binary::bits_of_f64(a[i].vx) == binary::bits_of_f64(b[i].vx));
        assert(binary::bits_of_f64(a[i].vy) == binary::bits_of_f64(b[i].vy));
        assert(binary::bits_of_f64(a[i].vz) == binary::bits_of_f64(b[i].vz));
        assert(binary::bits_of_f64(a[i].mass) == binary::bits_of_f64(b[i].mass));
    }
}

fn main() {
    var b = solar_system();
    offset_momentum(b);
    var a = b;
    for i in 10000 {
        advance(a, 1);
        scheduled(b, 1);
        compare(a, b);
    }
    for n in [0, 1, 2, 3, 4, 5, 7, 8, 9, 63, 64, 65, 1000, 10000, 500000, 5000000] {
        var u = solar_system();
        offset_momentum(u);
        var v = u;
        advance(u, n);
        scheduled(v, n);
        compare(u, v);
        print(n);
    }
}
