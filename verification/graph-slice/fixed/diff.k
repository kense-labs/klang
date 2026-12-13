// Append inside the loop after the fixed queue BFS.
        fill(seen, 0);
        let expected = reference(src as Vertex, start, other);
        assert(actual == expected);
        for i in V + 1 { assert(q[i] == other[i]); }
        total += actual;
    }
    print(V + ne);
    print(total);
}
