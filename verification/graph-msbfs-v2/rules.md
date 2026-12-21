# Candidate Rules: `graph_msbfs.k` v2 (Global Slice Hoisting + `u32` Accumulators) (Exploratory / Not Approved by Human)

1. **Bit-Exact MS-BFS & `u32` Overflow-Freedom**:
   Hoisting fixed-length slices (`seen[..]`, `cur[..]`, `nxt[..]`, `out[..]`, `start[..]`) and switching `next_active`/`next_bits` to `u32` must preserve exact MS-BFS semantics (`verification/graph-msbfs/msbfs.smt2`) and guarantee `next_active <= V <= 2^32 - 1` and `next_bits <= 4 * V <= 2^32 - 1` for all `0 <= V <= 2^29 - 1` (`verification/graph-msbfs/u32_bounds.smt2`).

2. **Three-Platform Formal Verification**:
   30 formal rotated rounds at `V = 500,000` using `--offline --standalone -O3 --cpu=native --lto` on macOS, Linux GCC 15.2, and Windows 4090 against `graph_csr.rs` and matched `rmsbfs.rs` (Fat & Thin LTO), keeping all raw samples without deduction.
