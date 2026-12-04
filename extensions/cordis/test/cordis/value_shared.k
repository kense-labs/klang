// Pure-K value test provider "shared" (ABI 1, value 29, status 0).
import .value_impl;

export raw "k_cordis_test_value_v1" fn entry() -> u64 {
    value_impl::entry("shared", 29, 1, 0)
}
