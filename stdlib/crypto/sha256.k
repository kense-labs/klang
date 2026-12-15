// Hardware-accelerated streaming SHA-256 convenience module (`import crypto.sha256;`).
namespace sha256;

import std;
import crypto;
import hex;

type State = crypto::Sha256;

fn init() -> State { return crypto::sha256_init(); }
fn update(st: State&, data: const u8[:]) { crypto::sha256_update(st, data); }
fn final(st: State&) -> u8[32] { return crypto::sha256_final(st); }
fn digest(data: const u8[:]) -> u8[32] { return crypto::sha256(data); }
fn hex_digest(data: const u8[:], out: u8[>..]&) { crypto::sha256_hex(data, out); }
