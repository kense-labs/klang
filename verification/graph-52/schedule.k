// Check the schedule independently of candidate names. A permutation
// only renames indices, so checking the indices covers every shuffle.
fn main() {
    var rows = 0;
    for count in 1..53 {
        let rounds = ((30 + count - 1) / count) * count;
        assert(rounds >= 30 && rounds <= 58 && rounds % count == 0);
        assert(rounds - count < 30);
        var positions: i64[52][52] = [[0; 52]; 52];
        var recorded = 0;
        for iteration in 0..rounds + 3 {
            let round = iteration - 3;
            var seen: bool[52] = [false; 52];
            for slot in count {
                let raw = round + 3 * count + slot;
                assert(raw >= 0 && raw <= 258);
                let id = raw % count;
                assert(id >= 0 && id < count && !seen[id]);
                seen[id] = true;
                if count >= 3 { assert(id == (round + count + slot) % count); }
                if round < 0 { continue; }
                assert(positions[id][slot] == round / count);
                positions[id][slot]++;
                recorded++;
            }
            for i in count { assert(seen[i]); }
            if round < 0 { assert(recorded == 0); }
        }
        assert(recorded == rounds * count);
        for i in count {
            for j in count { assert(positions[i][j] == rounds / count); }
        }
        rows += recorded;
    }
    print(rows);
}
