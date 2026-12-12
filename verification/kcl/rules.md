# Frozen project rules

1. Cooperative writers on the same workspace are mutually exclusive. At the atomic replace point only a validated snapshot matching the final read may be published. Abort or interruption before replacement leaves the old complete value.
2. Offline mode never queries Git references or fetches missing objects. Strict mode requires a lock. A mismatch in an expected commit, HEAD or SHA-256 rejects replay.
3. A successful graph has one source and version per module, satisfies all incoming constraints, and contains no cycles. Runtime imports are limited to runtime reachability. A test can additionally use direct development edges and their runtime closure.
4. A repeated module declaration fails, including across dependency sections. Compare release ranges to an independent arithmetic oracle at boundaries. Exercise real implementations and preserve a failing negative control for each guarantee.

The model assumes an exclusive host lock and atomic filesystem replacement. Arbitrary uncoordinated filesystem changes after the final read, durability after loss of power and authenticity of a deliberately regenerated lock are outside these claims.
