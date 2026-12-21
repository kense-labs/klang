// Symbolic choices encoded as bits. Each stage aggregates all its children.
fn main() {
    var published = 0;
    for bits in 1024 {
        let blocking = (bits & 1) != 0;
        let only = (bits & 2) != 0;
        var preflight = false;
        var saved = false;
        for step in 5 {
            let phase = if step < 3 { step } else { 3 };
            let timeout_ms = if blocking && phase == 3 { 0 } else { 180000 };
            if blocking && preflight && !only {
                assert(timeout_ms == 0);
            } else {
                assert(timeout_ms == 180000);
            }
            if (bits & (4 << step)) != 0 { break; }
            if phase >= 2 && (bits & (32 << step)) != 0 { break; }
            if phase == 2 {
                if only { break; }
                preflight = true;
            }
            if step == 4 { saved = true; }
        }
        assert(saved == (bits < 2));
        if saved { published++; }
    }
    assert(published == 2);
    print(published);
}
