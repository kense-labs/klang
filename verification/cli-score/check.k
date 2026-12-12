fn word(mutval: i64, buf: u8[:]) -> i64 {
    var x = mutval;
    var n = 0;
    while x > 1 {
        buf[n] = 0;
        if x % 2 != 0 {buf[n] = 255;}
        n++;
        x /= 2;
    }
    return n;
}
fn reference(a: u8[:], b: u8[:]) -> i64 {
    if a.len == b.len {
        for i in 1..a.len {
            if a[i] == a[i-1] {continue;}
            let t = a[i];
            a[i] = a[i-1];
            a[i-1] = t;
            let ok = a == b;
            a[i-1] = a[i];
            a[i] = t;
            if ok {return 1;}
        }
    }
    var d: i64[81] = [0;81];
    for i in 0..9 {d[i*9] = i; d[i] = i;}
    for i in 0..a.len {
        for j in 0..b.len {
            let q = i*9+j;
            var v = d[q];
            if a[i] != b[j] {v++;}
            if v > d[q+1]+1 {v = d[q+1]+1;}
            if v > d[q+9]+1 {v = d[q+9]+1;}
            d[q+10] = v;
        }
    }
    return d[a.len*9+b.len];
}
fn main() {
    var a: u8[8] = [0;8];
    var b: u8[8] = [0;8];
    var count = 0;
    for x in 1..512 {
        let n = word(x,a[..]);
        for y in 1..512 {
            let m = word(y,b[..]);
            let got = sh_command_score(a[..n],b[..m]);
            let want = reference(a[..n],b[..m]);
            assert(got == want || (got > 2 && want > 2));
            count++;
        }
    }
    print(count);
}
