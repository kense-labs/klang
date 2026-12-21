// Append to a copy of lru_window.k with main renamed, as in README.md.
// Keep the request encoder and RNG from the measured source.
fn verify_window(seed: u64, size: i64) {
    var expected = seed;
    var state = seed;
    var pending: u64[WINDOW] = [0; WINDOW];
    var issued = 0;
    for j in 0..(if size < WINDOW { size } else { WINDOW }) {
        state = xs_next(state);
        pending[j] = request(state);
        issued++;
    }
    for op in size {
        let slot = op % WINDOW;
        let current = pending[slot];
        if op + WINDOW < size {
            state = xs_next(state);
            pending[slot] = request(state);
            issued++;
        }
        expected = xs_next(expected);
        let a = xs_mod(expected, KEYS);
        assert((current & 0xffffffff) as i64 == (a * a) / KEYS);
        assert(((current >> 40) == 0) == (xs_mod(expected >> 40, 16) == 0));
    }
    assert(issued == size && state == expected);
}

fn main() {
    let seeds: u64[4] = [0, 1, 12345, 0xffffffffffffffff];
    for seed in seeds {
        for size in 257 { verify_window(seed, size); }
        verify_window(seed, 8193);
    }
    verify_window(12345, 8000000);
    print(WINDOW);
}
