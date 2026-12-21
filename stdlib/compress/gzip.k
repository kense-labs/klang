// The K standard library: `compress.gzip` (RFC 1951 + RFC 1952).
// Pure native runtime DEFLATE/Gzip with hard zip-bomb output cap and trailing-garbage rejection.
namespace gzip;

import std;

extern fn raw_compress(src: const u8[:], level: i32, out: u8[>..]&) -> bool = "k_gzip_compress";
extern fn raw_decompress(src: const u8[:], max_output: i64, out: u8[>..]&) -> i64 = "k_gzip_decompress";

// Compress `src` at level 0..9 (-1 or 6 = default) into RFC 1952 gzip bytes appended to `out`.
fn compress(src: const u8[:], level: i32, out: u8[>..]&) -> bool {
    return raw_compress(src, level, out);
}

// Decompress RFC 1952 gzip `src` appending to `out`, enforcing `max_output` bytes strictly
// and rejecting truncated streams, bad CRC32/ISIZE, or trailing unconsumed bytes.
// Returns decompressed byte count (>= 0) on success, or -1 on error.
fn decompress(src: const u8[:], max_output: i64, out: u8[>..]&) -> i64 {
    return raw_decompress(src, max_output, out);
}
