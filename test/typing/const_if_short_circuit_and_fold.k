const A: u8 = 7;
const U: u8 = ~0;

fn main() {
    const if false && (1 / 0 == 0) {
        print("bad1");
    } else {
        print("ok1");
    }
    const if true || (1 / 0 == 0) {
        print("ok2");
    } else {
        print("bad2");
    }
    const if (~0) % A == 3 {
        print("ok3");
    } else {
        print("bad3");
    }
    const if (U >> 1) == 127 {
        print("ok4");
    } else {
        print("bad4");
    }
}
