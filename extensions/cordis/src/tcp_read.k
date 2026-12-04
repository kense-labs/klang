// Pure-K Cordis TCP receive and TCP stream provider shared library
// (replaces extensions/cordis/src/tcp_read.cpp and extensions/cordis/src/tcp_stream.cpp).

import cordis_tcp from "../pkg";

export raw "k_cordis_tcp_read_v1" fn entry_tcp_read() -> u64 {
    cordis_tcp::get_tcp_read_api()
}

export raw "k_cordis_tcp_stream_v1" fn entry_tcp_stream() -> u64 {
    cordis_tcp::get_tcp_stream_api()
}
