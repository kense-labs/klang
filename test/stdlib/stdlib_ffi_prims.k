// §7.10: FFI raw memory primitives (slice_ptr, alloc/realloc/free, write_bytes, memcpy, load_*/store_*)
// and async callback bridge close/wake handling.
import std;
import ffi;

fn main() {
    // Raw memory primitives (alloc, realloc, slice_ptr, write_bytes, memcpy, load_*/store_*, free)
    assert(ffi::alloc(0) == 0);
    assert(ffi::alloc(-1) == 0);
    let p0 = ffi::alloc(16);
    assert(p0 != 0);
    let p = ffi::realloc(p0, 64);
    assert(p != 0);
    let src = "hello-ffi!";
    assert(ffi::slice_ptr(src) != 0);
    assert(!ffi::write_bytes(0, src));
    assert(ffi::write_bytes(p, src));
    ffi::memcpy(p + 32, p, src.len);
    let copied = ffi::bytes(p + 32, src.len);
    assert(copied[..] == src);

    ffi::store_u8(p, 0xAB);
    assert(ffi::load_u8(p) == 0xAB);
    ffi::store_i32(p + 4, -123456);
    assert(ffi::load_i32(p + 4) == -123456);
    ffi::store_u32(p + 8, 0xDEADBEEF);
    assert(ffi::load_u32(p + 8) == 0xDEADBEEF);
    ffi::store_i64(p + 16, -9876543210123);
    assert(ffi::load_i64(p + 16) == -9876543210123);
    ffi::store_u64(p + 24, 0x0123456789ABCDEF);
    assert(ffi::load_u64(p + 24) == 0x0123456789ABCDEF);
    ffi::store_f32(p + 32, 3.25);
    assert(ffi::load_f32(p + 32) == 3.25);
    ffi::store_f64(p + 40, -6.5);
    assert(ffi::load_f64(p + 40) == -6.5);
    assert(ffi::load_u8(0) == 0 && ffi::load_i32(0) == 0 && ffi::load_u32(0) == 0);
    assert(ffi::load_i64(0) == 0 && ffi::load_u64(0) == 0);
    assert(ffi::load_f32(0) == 0.0 && ffi::load_f64(0) == 0.0);
    assert(ffi::realloc(p, 0) == 0);
    ffi::free(0);

    print("ok");
}
