// Pure-K value test provider "failed" (ABI 1, value 29, start status 9).
import .value_impl;

export raw "k_cordis_test_value_v1" fn entry() -> u64 {
    value_impl::entry("failed", 29, 1, 9)
}
