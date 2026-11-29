// Tensor metadata, strided views, checked CPU access, and zero-copy DLPack
// roundtrips (v0.8 and v1.0) with linear ownership.
import tensor;

fn early_exit(flag: bool) -> i64 {
    let t = tensor::from_i64([3], [10, 20, 30]);
    defer tensor::release(t);
    let v = tensor::view(t);
    if flag {
        let x, ok = tensor::get_i64(t, v, [1]);
        return if ok { x } else { -1 };
    }
    let y, ok = tensor::get_i64(t, v, [2]);
    return if ok { y } else { -1 };
}

async fn async_tensor_sum() -> f32 {
    let t = tensor::from_f32([4], [1.5, 2.5, 3.5, 4.5]);
    defer tensor::release(t);
    await yield_now();
    let v = tensor::view(t);
    var acc: f32 = 0.0;
    for i in 4 {
        let x, ok = tensor::get_f32(t, v, [i]);
        if ok { acc += x; }
    }
    return acc;
}

fn main() {
    // 1. DType & Device metadata.
    let dt = tensor::dtype_f32();
    print("dtype ", dt.code, " ", dt.bits, " ", dt.lanes, " ", tensor::itemsize(dt), " ", tensor::is_byte_aligned(dt));
    let m = tensor::metal(2);
    print("dev ", m.kind, " ", m.id, " ", tensor::is_cpu(m), " ", tensor::is_cpu(tensor::cpu()));

    // 2. CPU allocation, 64-byte alignment, and view operations.
    let t = tensor::from_f32([2, 3], [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]);
    let v = tensor::view(t);
    print("valid ", tensor::is_valid(t), " aligned ", v.data_ptr % 64 == 0, " numel ", tensor::numel(v), " nbytes ", tensor::nbytes(v), " contig ", tensor::is_contiguous(v));

    let tv, tok = tensor::transpose(v, 0, 1);
    print("trans ", tok, " ", tv.shape[0], "x", tv.shape[1], " st ", tv.strides[0], ",", tv.strides[1], " contig ", tensor::is_contiguous(tv));
    let tval, tvok = tensor::get_f32(t, tv, [2, 1]);
    print("tval ", tvok, " ", tval);

    // Non-contiguous reshape must be rejected; contiguous reshape with -1 succeeds.
    let _, bad_r = tensor::reshape(tv, [6]);
    let rv, rok = tensor::reshape(v, [3, -1]);
    print("reshape ", bad_r, " ", rok, " ", rv.shape[0], "x", rv.shape[1]);

    // Strided slice along axis 1: columns [0..3:2] -> columns 0 and 2.
    let sv, sok = tensor::slice_axis(v, 1, 0, 3, 2);
    var flat: f32[>..] = [];
    let cok = tensor::copy_to_f32(t, sv, flat);
    print("slice ", sok, " ", cok, " ", flat.len, " ", flat[0], " ", flat[1], " ", flat[2], " ", flat[3]);

    // Mutate through transposed view and read back through base view.
    let wok = tensor::set_f32(t, tv, [1, 0], 99.0);
    let check_mut, cmok = tensor::get_f32(t, v, [0, 1]);
    let _, oob_ok = tensor::get_f32(t, v, [2, 0]);
    let _, bad_rank = tensor::get_f32(t, v, [0]);
    print("mut ", wok, " ", cmok, " ", check_mut, " oob ", oob_ok, " rank ", bad_rank);

    // 3. Zero-copy DLPack v0.8 roundtrip preserving transposed view.
    let orig_ptr = v.data_ptr;
    let dl0 = tensor::into_dlpack_v0(t, tv);
    let t2 = tensor::from_dlpack_v0(dl0);
    let v2 = tensor::view(t2);
    let r2, r2ok = tensor::get_f32(t2, v2, [1, 0]);
    print("dl0 ", v2.data_ptr == orig_ptr, " ", v2.shape[0], "x", v2.shape[1], " ", v2.strides[0], ",", v2.strides[1], " ", r2ok, " ", r2);

    // 4. Zero-copy DLPack v1.0 roundtrip with sliced byte_offset + READ_ONLY flag.
    let sv2, s2ok = tensor::slice_axis(v2, 0, 1, 3, 1);
    let dl1 = tensor::into_dlpack_v1(t2, sv2, true);
    let t3 = tensor::from_dlpack_v1(dl1);
    defer tensor::release(t3);
    let v3 = tensor::view(t3);
    let ro_write = tensor::set_f32(t3, v3, [0, 0], 7.0);
    let r3a, r3aok = tensor::get_f32(t3, v3, [0, 0]);
    let r3b, r3bok = tensor::get_f32(t3, v3, [1, 1]);
    print("dl1 ", s2ok, " ", v3.data_ptr == orig_ptr, " ro ", tensor::is_read_only(v3), " wr ", ro_write, " off ", v3.byte_offset, " ", r3aok, " ", r3a, " ", r3bok, " ", r3b);

    // 5. Unsqueeze, squeeze, permute, and broadcast_shape.
    let uv, uok = tensor::unsqueeze(v3, 0);
    let sqv, sqok = tensor::squeeze(uv, 0);
    let pv, pok = tensor::permute(uv, [2, 0, 1]);
    let bsh, bnd, bok = tensor::broadcast_shape(uv, pv);
    print("ops ", uok, " ", uv.ndim, " ", sqok, " ", sqv.ndim, " ", pok, " ", pv.shape[0], ",", pv.shape[1], ",", pv.shape[2], " bcast ", bok, " ", bnd, " ", bsh[0], ",", bsh[1], ",", bsh[2]);

    // 6. 0-D scalar tensor and empty tensor.
    var empty_shape: i64[0] = [];
    let sc = tensor::from_i32(empty_shape, [77]);
    defer tensor::release(sc);
    let scv = tensor::view(sc);
    let scval, scok = tensor::get_i32(sc, scv, empty_shape);
    let z = tensor::alloc_cpu(tensor::dtype_f64(), [2, 0, 3]);
    defer tensor::release(z);
    let zv = tensor::view(z);
    print("scalar ", scok, " ", scval, " empty ", tensor::is_valid(z), " ", tensor::numel(zv), " ", tensor::is_contiguous(zv));

    // 7. defer on early exit and async fn.
    let asum = async_tensor_sum().join();
    print("defer ", early_exit(true), " ", early_exit(false), " async ", asum);
}
