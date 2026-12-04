// Pure-K tcp.policy test provider "b" (capacity 2).
import .tcp_application_policy_impl;

export raw "k_cordis_tcp_policy_v1" fn entry() -> u64 {
    tcp_application_policy_impl::entry("b", 2)
}
