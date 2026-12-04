// Pure-K tcp.stream application test provider "a".
import cordis_tcp from "../../pkg";
import .tcp_application_provider_impl;

export raw "k_cordis_tcp_stream_v1" fn entry() -> u64 {
    tcp_application_provider_impl::entry("a")
}
