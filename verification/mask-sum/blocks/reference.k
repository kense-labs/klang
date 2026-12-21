// Append inside the generated verify function as shown in README.md.
    assert(data.len == N && start == N);
    var seed: u64 = 12345;
    for i in N {
        seed = xs_next(seed);
        assert(data[i] == xs_mod(seed, 1000));
    }
    assert(r == seed);
    var expected = 0;
    for p in PASSES {
        for i in N { expected += data[i] ^ p; }
    }
    assert(total == expected);
}
fn main() {
    for n in 513 { verify(n); }
    verify(65537);
    verify(16000000);
    print("ok");
}
