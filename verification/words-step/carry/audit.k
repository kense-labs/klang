        // After each insertion or hit, compare against a byte-slice dictionary.
        let word = text[hi - n..hi];
        reference.update(word, 0) { it += 1; }
        let expected = reference.get(word) ?? 0;
        assert(reference.count == distinct);
        if carries.len != checked {
            assert(carries.len == checked + 1 && carries[checked] == idx);
            upper[idx] += 4096;
            checked++;
        }
        let s = slots[idx];
        assert(s.b != 0 && s.a == a && (s.b & 0xfffffffffffff) == key);
        assert((s.b >> 52) as i64 + upper[idx] == expected);
        weight += n + word[0];
