// Pure-K value test provider "incompatible" (ABI 2, value 29, status 0).
import .value_impl;

export raw "k_cordis_test_value_v1" fn entry() -> u64 {
    value_impl::entry("incompatible", 29, 2, 0)
}
