// Tensor metadata, strided views, and zero-copy DLPack v0.8 / v1.0 ownership.
//
// `DType`, `Device`, and `TensorView` model tensor element types, device
// placement, shapes, element strides, and byte offsets up to rank 8.
// `ManagedTensor` is a linear `own` handle wrapping
// either a 64-byte aligned CPU buffer or an adopted foreign DLPack capsule
// (`DLManagedTensor` / `DLManagedTensorVersioned`). Ownership transfers cleanly
// across `release`, `defer`, `async fn`, `task_scope`, and zero-copy DLPack
// export (`into_dlpack_v0` / `into_dlpack_v1`).
namespace tensor;
import binary;

const MAX_RANK: i32 = 8;

// DLPack DLDataTypeCode values (dmlc/dlpack).
const DTYPE_INT:           u8 = 0;
const DTYPE_UINT:          u8 = 1;
const DTYPE_FLOAT:         u8 = 2;
const DTYPE_OPAQUE_HANDLE: u8 = 3;
const DTYPE_BFLOAT:        u8 = 4;
const DTYPE_COMPLEX:       u8 = 5;
const DTYPE_BOOL:          u8 = 6;
const DTYPE_FLOAT8_E4M3FN: u8 = 10;
const DTYPE_FLOAT8_E5M2:   u8 = 12;

// DLPack DLDeviceType values (dmlc/dlpack).
const DEVICE_CPU:          i32 = 1;
const DEVICE_CUDA:         i32 = 2;
const DEVICE_CUDA_HOST:    i32 = 3;
const DEVICE_OPENCL:       i32 = 4;
const DEVICE_VULKAN:       i32 = 7;
const DEVICE_METAL:        i32 = 8;
const DEVICE_ROCM:         i32 = 10;
const DEVICE_ROCM_HOST:    i32 = 11;
const DEVICE_EXT_DEV:      i32 = 12;
const DEVICE_CUDA_MANAGED: i32 = 13;
const DEVICE_ONEAPI:       i32 = 14;
const DEVICE_WEBGPU:       i32 = 15;

// DLPack v1.0 flag bitmasks.
const FLAG_READ_ONLY:      u64 = 1;
const FLAG_IS_COPIED:      u64 = 2;
const FLAG_SUBBYTE_PADDED: u64 = 4;

struct DType {
    code:  u8,
    bits:  u8,
    lanes: u16,
}

struct Device {
    kind: i32,
    id:   i32,
}

struct TensorView {
    dtype:       DType,
    device:      Device,
    ndim:        i32,
    shape:       i64[8],
    strides:     i64[8],
    byte_offset: u64,
    data_ptr:    u64,
    flags:       u64,
}

struct ManagedTensor {
    token: u64,
}

// Runtime DLPack C ABI primitives (src/runtime/runtime_os.h).
extern fn dlpack_alloc_cpu(code: u8, bits: u8, lanes: u16, ndim: i32, shape_bytes: const u8[:]) -> own ManagedTensor = "k_dlpack_alloc_cpu";
extern fn dlpack_release(t: own ManagedTensor) = "k_dlpack_release";
extern fn dlpack_from_v0(ptr: u64) -> own ManagedTensor = "k_dlpack_from_v0";
extern fn dlpack_from_v1(ptr: u64) -> own ManagedTensor = "k_dlpack_from_v1";
extern fn dlpack_to_v0(t: own ManagedTensor, ndim: i32, shape_bytes: const u8[:], strides_bytes: const u8[:], byte_offset: u64) -> u64 = "k_dlpack_to_v0";
extern fn dlpack_to_v1(t: own ManagedTensor, ndim: i32, shape_bytes: const u8[:], strides_bytes: const u8[:], byte_offset: u64, flags: u64) -> u64 = "k_dlpack_to_v1";
extern fn dlpack_delete_v0(ptr: u64) = "k_dlpack_delete_v0";
extern fn dlpack_delete_v1(ptr: u64) = "k_dlpack_delete_v1";
extern fn dlpack_is_valid(borrow t: ManagedTensor) -> bool = "k_dlpack_is_valid";
extern fn dlpack_device_type(borrow t: ManagedTensor) -> i32 = "k_dlpack_device_type";
extern fn dlpack_device_id(borrow t: ManagedTensor) -> i32 = "k_dlpack_device_id";
extern fn dlpack_dtype_code(borrow t: ManagedTensor) -> u8 = "k_dlpack_dtype_code";
extern fn dlpack_dtype_bits(borrow t: ManagedTensor) -> u8 = "k_dlpack_dtype_bits";
extern fn dlpack_dtype_lanes(borrow t: ManagedTensor) -> u16 = "k_dlpack_dtype_lanes";
extern fn dlpack_ndim(borrow t: ManagedTensor) -> i32 = "k_dlpack_ndim";
extern fn dlpack_shape_at(borrow t: ManagedTensor, axis: i32) -> i64 = "k_dlpack_shape_at";
extern fn dlpack_stride_at(borrow t: ManagedTensor, axis: i32) -> i64 = "k_dlpack_stride_at";
extern fn dlpack_byte_offset(borrow t: ManagedTensor) -> u64 = "k_dlpack_byte_offset";
extern fn dlpack_data_ptr(borrow t: ManagedTensor) -> u64 = "k_dlpack_data_ptr";
extern fn dlpack_flags(borrow t: ManagedTensor) -> u64 = "k_dlpack_flags";
extern fn dlpack_cpu_read(borrow t: ManagedTensor, offset_bytes: u64, dst: u8[:]) -> bool = "k_dlpack_cpu_read";
extern fn dlpack_cpu_write(borrow t: ManagedTensor, offset_bytes: u64, src: const u8[:]) -> bool = "k_dlpack_cpu_write";

// DType constructors and helpers.

fn dtype(code: u8, bits: u8, lanes: u16 = 1) -> DType {
    return DType { code, bits, lanes };
}

fn dtype_f32() -> DType { return DType { code: DTYPE_FLOAT, bits: 32, lanes: 1 }; }
fn dtype_f64() -> DType { return DType { code: DTYPE_FLOAT, bits: 64, lanes: 1 }; }
fn dtype_f16() -> DType { return DType { code: DTYPE_FLOAT, bits: 16, lanes: 1 }; }
fn dtype_bf16() -> DType { return DType { code: DTYPE_BFLOAT, bits: 16, lanes: 1 }; }
fn dtype_i8() -> DType { return DType { code: DTYPE_INT, bits: 8, lanes: 1 }; }
fn dtype_u8() -> DType { return DType { code: DTYPE_UINT, bits: 8, lanes: 1 }; }
fn dtype_i16() -> DType { return DType { code: DTYPE_INT, bits: 16, lanes: 1 }; }
fn dtype_u16() -> DType { return DType { code: DTYPE_UINT, bits: 16, lanes: 1 }; }
fn dtype_i32() -> DType { return DType { code: DTYPE_INT, bits: 32, lanes: 1 }; }
fn dtype_u32() -> DType { return DType { code: DTYPE_UINT, bits: 32, lanes: 1 }; }
fn dtype_i64() -> DType { return DType { code: DTYPE_INT, bits: 64, lanes: 1 }; }
fn dtype_u64() -> DType { return DType { code: DTYPE_UINT, bits: 64, lanes: 1 }; }
fn dtype_bool() -> DType { return DType { code: DTYPE_BOOL, bits: 8, lanes: 1 }; }
fn dtype_fp8_e4m3fn() -> DType { return DType { code: DTYPE_FLOAT8_E4M3FN, bits: 8, lanes: 1 }; }
fn dtype_fp8_e5m2() -> DType { return DType { code: DTYPE_FLOAT8_E5M2, bits: 8, lanes: 1 }; }

fn itemsize(dt: DType) -> i64 {
    let total_bits = (dt.bits as i64) * dt.lanes;
    if total_bits <= 0 { return 0; }
    return (total_bits + 7) / 8;
}

fn is_byte_aligned(dt: DType) -> bool {
    let total_bits = (dt.bits as i64) * dt.lanes;
    return total_bits > 0 && total_bits % 8 == 0;
}

// Device constructors and helpers.

fn device(kind: i32, id: i32 = 0) -> Device { return Device { kind: kind, id: id }; }
fn cpu() -> Device { return Device { kind: DEVICE_CPU, id: 0 }; }
fn cuda(id: i32 = 0) -> Device { return Device { kind: DEVICE_CUDA, id: id }; }
fn cuda_host(id: i32 = 0) -> Device { return Device { kind: DEVICE_CUDA_HOST, id: id }; }
fn metal(id: i32 = 0) -> Device { return Device { kind: DEVICE_METAL, id: id }; }
fn vulkan(id: i32 = 0) -> Device { return Device { kind: DEVICE_VULKAN, id: id }; }
fn rocm(id: i32 = 0) -> Device { return Device { kind: DEVICE_ROCM, id: id }; }
fn webgpu(id: i32 = 0) -> Device { return Device { kind: DEVICE_WEBGPU, id: id }; }

fn is_cpu(d: Device) -> bool {
    return d.kind == DEVICE_CPU;
}

// TensorView metadata and pure strided-view transformations.

fn is_read_only(v: TensorView) -> bool {
    return (v.flags & FLAG_READ_ONLY) != 0;
}

fn is_copied(v: TensorView) -> bool {
    return (v.flags & FLAG_IS_COPIED) != 0;
}

fn checked_mul_i64(a: i64, b: i64) -> i64, bool {
    if a == 0 || b == 0 { return 0, true; }
    if a == -1 && b == (-9223372036854775807 - 1) { return 0, false; }
    if b == -1 && a == (-9223372036854775807 - 1) { return 0, false; }
    let neg = (a < 0) != (b < 0);
    let ua: u64 = if a < 0 { 0 - (a as! u64) } else { a as! u64 };
    let ub: u64 = if b < 0 { 0 - (b as! u64) } else { b as! u64 };
    let lo, hi = mul_wide_u64(ua, ub);
    if hi != 0 { return 0, false; }
    if neg {
        if lo > 9223372036854775808 { return 0, false; }
        return (0 - lo) as! i64, true;
    }
    if lo > 9223372036854775807 { return 0, false; }
    return lo as! i64, true;
}

fn numel(v: TensorView) -> i64 {
    if v.ndim < 0 || v.ndim > MAX_RANK { return 0; }
    var n: i64 = 1;
    for i in v.ndim {
        let d = v.shape[i];
        if d < 0 { return 0; }
        let prod, ok = checked_mul_i64(n, d);
        if !ok { return 0; }
        n = prod;
    }
    return n;
}

fn nbytes(v: TensorView) -> i64 {
    let prod, ok = checked_mul_i64(numel(v), itemsize(v.dtype));
    return if ok { prod } else { 0 };
}

fn row_major_strides(ndim: i32, shape: i64[8]) -> i64[8] {
    var out: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    if ndim <= 0 || ndim > MAX_RANK { return out; }
    var stride: i64 = 1;
    var i:      i32 = ndim - 1;
    while i >= 0 {
        out[i] = stride;
        let dim = shape[i];
        if dim > 1 {
            let next, ok = checked_mul_i64(stride, dim);
            if !ok { return [0, 0, 0, 0, 0, 0, 0, 0]; }
            stride = next;
        }
        i -= 1;
    }
    return out;
}

fn is_contiguous(v: TensorView) -> bool {
    if v.ndim < 0 || v.ndim > MAX_RANK { return false; }
    if v.ndim == 0 { return true; }
    if numel(v) == 0 { return true; }
    var expected: i64 = 1;
    var i:        i32 = v.ndim - 1;
    while i >= 0 {
        let dim = v.shape[i];
        if dim > 1 {
            if v.strides[i] != expected { return false; }
            let next, ok = checked_mul_i64(expected, dim);
            if !ok { return false; }
            expected = next;
        }
        i -= 1;
    }
    return true;
}

// Byte offset from `v.data_ptr` for multi-dimensional `indices`.
fn offset_bytes(v: TensorView, indices: const i64[:]) -> u64, bool {
    if v.ndim < 0 || v.ndim > MAX_RANK { return 0, false; }
    if indices.len != v.ndim { return 0, false; }
    let elem = itemsize(v.dtype);
    if elem <= 0 { return 0, false; }
    var pos_elems: u64 = 0;
    var neg_elems: u64 = 0;
    for i in v.ndim {
        let idx = indices[i];
        if idx < 0 || idx >= v.shape[i] { return 0, false; }
        let st = v.strides[i];
        let u_idx = idx as! u64;
        if st >= 0 {
            let lo, hi = mul_wide_u64(u_idx, st as! u64);
            if hi != 0 || pos_elems > 0xffffffffffffffff - lo { return 0, false; }
            pos_elems += lo;
        } else {
            let abs_st: u64 = 0 - (st as! u64);
            let lo, hi = mul_wide_u64(u_idx, abs_st);
            if hi != 0 || neg_elems > 0xffffffffffffffff - lo { return 0, false; }
            neg_elems += lo;
        }
    }
    let add_b, ahi = mul_wide_u64(pos_elems, elem as! u64);
    let sub_b, shi = mul_wide_u64(neg_elems, elem as! u64);
    if ahi != 0 || shi != 0 || v.byte_offset > 0xffffffffffffffff - add_b { return 0, false; }
    let total = v.byte_offset + add_b;
    if sub_b > total { return 0, false; }
    return total - sub_b, true;
}

// Zero-copy axis swap on a view.
fn transpose(v: TensorView, axis0: i32, axis1: i32) -> TensorView, bool {
    if v.ndim < 0 || v.ndim > MAX_RANK { return v, false; }
    if axis0 < 0 || axis0 >= v.ndim || axis1 < 0 || axis1 >= v.ndim { return v, false; }
    var out = v;
    let sh = out.shape[axis0];
    let st = out.strides[axis0];
    out.shape[axis0] = out.shape[axis1];
    out.strides[axis0] = out.strides[axis1];
    out.shape[axis1] = sh;
    out.strides[axis1] = st;
    return out, true;
}

// Zero-copy general axis permutation on a view.
fn permute(v: TensorView, order: const i32[:]) -> TensorView, bool {
    if v.ndim < 0 || v.ndim > MAX_RANK { return v, false; }
    if order.len != v.ndim { return v, false; }
    var seen: bool[8] = [false, false, false, false, false, false, false, false];
    var out = v;
    for i in v.ndim {
        let ax = order[i];
        if ax < 0 || ax >= v.ndim || seen[ax] { return v, false; }
        seen[ax] = true;
        out.shape[i] = v.shape[ax];
        out.strides[i] = v.strides[ax];
    }
    return out, true;
}

// Zero-copy strided slice along one axis: [start, end) with positive step.
fn slice_axis(v: TensorView, axis: i32, start: i64, end: i64, step: i64 = 1) -> TensorView, bool {
    if v.ndim < 0 || v.ndim > MAX_RANK { return v, false; }
    if axis < 0 || axis >= v.ndim { return v, false; }
    if step <= 0 { return v, false; }
    let dim = v.shape[axis];
    if start < 0 || end < start || end > dim { return v, false; }
    let elem = itemsize(v.dtype);
    if elem <= 0 { return v, false; }
    var out = v;
    let count = if start == end { 0 } else { 1 + (end - start - 1) / step };
    if count > 0 {
        let st = v.strides[axis];
        if st >= 0 {
            let e_lo, e_hi = mul_wide_u64(start as! u64, st as! u64);
            let b_lo, b_hi = mul_wide_u64(e_lo, elem as! u64);
            if e_hi != 0 || b_hi != 0 || out.byte_offset > 0xffffffffffffffff - b_lo { return v, false; }
            out.byte_offset += b_lo;
        } else {
            let abs_st: u64 = 0 - (st as! u64);
            let e_lo, e_hi = mul_wide_u64(start as! u64, abs_st);
            let b_lo, b_hi = mul_wide_u64(e_lo, elem as! u64);
            if e_hi != 0 || b_hi != 0 || b_lo > out.byte_offset { return v, false; }
            out.byte_offset -= b_lo;
        }
    }
    var new_st = v.strides[axis];
    if count > 1 {
        let mul_st, st_ok = checked_mul_i64(v.strides[axis], step);
        if !st_ok { return v, false; }
        new_st = mul_st;
    }
    out.shape[axis] = count;
    out.strides[axis] = new_st;
    return out, true;
}

// Zero-copy removal of a size-1 axis.
fn squeeze(v: TensorView, axis: i32) -> TensorView, bool {
    if v.ndim <= 0 || v.ndim > MAX_RANK { return v, false; }
    if axis < 0 || axis >= v.ndim || v.shape[axis] != 1 { return v, false; }
    var out = v;
    out.ndim = v.ndim - 1;
    var dst: i32 = 0;
    for i in v.ndim {
        if i != axis {
            out.shape[dst] = v.shape[i];
            out.strides[dst] = v.strides[i];
            dst += 1;
        }
    }
    out.shape[out.ndim] = 0;
    out.strides[out.ndim] = 0;
    return out, true;
}

// Zero-copy insertion of a size-1 axis.
fn unsqueeze(v: TensorView, axis: i32) -> TensorView, bool {
    if v.ndim < 0 || v.ndim >= MAX_RANK { return v, false; }
    if axis < 0 || axis > v.ndim { return v, false; }
    var out = v;
    out.ndim = v.ndim + 1;
    var src: i32 = 0;
    for i in out.ndim {
        if i == axis {
            out.shape[i] = 1;
            out.strides[i] = if src < v.ndim { v.shape[src] * v.strides[src] } else { 1 };
        } else {
            out.shape[i] = v.shape[src];
            out.strides[i] = v.strides[src];
            src += 1;
        }
    }
    return out, true;
}

// Zero-copy reshape of a contiguous view; at most one dimension may be -1.
fn reshape(v: TensorView, new_shape: const i64[:]) -> TensorView, bool {
    if !is_contiguous(v) { return v, false; }
    if new_shape.len > MAX_RANK { return v, false; }
    let total = numel(v);
    var infer: i32    = -1;
    var known: i64    = 1;
    var sh:    i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    let nd = new_shape.len as i32;
    for i in nd {
        let d = new_shape[i];
        if d == -1 {
            if infer >= 0 { return v, false; }
            infer = i;
        } else if d < 0 {
            return v, false;
        } else {
            sh[i] = d;
            let prod, ok = checked_mul_i64(known, d);
            if !ok { return v, false; }
            known = prod;
        }
    }
    if infer >= 0 {
        if known == 0 || total % known != 0 { return v, false; }
        sh[infer] = total / known;
    } else if known != total {
        return v, false;
    }
    var out = v;
    out.ndim = nd;
    out.shape = sh;
    out.strides = row_major_strides(nd, sh);
    return out, true;
}

// NumPy/PyTorch right-aligned broadcast shape of two views.
fn broadcast_shape(a: TensorView, b: TensorView) -> i64[8], i32, bool {
    var out: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    if a.ndim < 0 || a.ndim > MAX_RANK || b.ndim < 0 || b.ndim > MAX_RANK {
        return out, 0, false;
    }
    let nd = if a.ndim > b.ndim { a.ndim } else { b.ndim };
    for i in nd {
        let ai = a.ndim - 1 - i;
        let bi = b.ndim - 1 - i;
        let da = if ai >= 0 { a.shape[ai] } else { 1 };
        let db = if bi >= 0 { b.shape[bi] } else { 1 };
        let oi = nd - 1 - i;
        if da == db {
            out[oi] = da;
        } else if da == 1 {
            out[oi] = db;
        } else if db == 1 {
            out[oi] = da;
        } else {
            return out, 0, false;
        }
    }
    return out, nd, true;
}

// Owned ManagedTensor lifecycle and CPU/DLPack operations.

fn alloc_cpu(dt: DType, shape: const i64[:]) -> own ManagedTensor {
    if shape.len > MAX_RANK {
        var empty: i64[1] = [-1];
        return dlpack_alloc_cpu(dt.code, dt.bits, dt.lanes, 1, bytes_of(empty));
    }
    return dlpack_alloc_cpu(dt.code, dt.bits, dt.lanes, shape.len as i32, bytes_of(shape));
}

fn from_f32(shape: const i64[:], values: const f32[:]) -> own ManagedTensor {
    let t = alloc_cpu(dtype_f32(), shape);
    if !is_valid(t) { return t; }
    let v = view(t);
    if numel(v) != values.len || !dlpack_cpu_write(t, 0, bytes_of(values)) {
        release(t);
        var bad: i64[1] = [-1];
        return dlpack_alloc_cpu(DTYPE_FLOAT, 32, 1, 1, bytes_of(bad));
    }
    return t;
}

fn from_f64(shape: const i64[:], values: const f64[:]) -> own ManagedTensor {
    let t = alloc_cpu(dtype_f64(), shape);
    if !is_valid(t) { return t; }
    let v = view(t);
    if numel(v) != values.len || !dlpack_cpu_write(t, 0, bytes_of(values)) {
        release(t);
        var bad: i64[1] = [-1];
        return dlpack_alloc_cpu(DTYPE_FLOAT, 64, 1, 1, bytes_of(bad));
    }
    return t;
}

fn from_i64(shape: const i64[:], values: const i64[:]) -> own ManagedTensor {
    let t = alloc_cpu(dtype_i64(), shape);
    if !is_valid(t) { return t; }
    let v = view(t);
    if numel(v) != values.len || !dlpack_cpu_write(t, 0, bytes_of(values)) {
        release(t);
        var bad: i64[1] = [-1];
        return dlpack_alloc_cpu(DTYPE_INT, 64, 1, 1, bytes_of(bad));
    }
    return t;
}

fn from_i32(shape: const i64[:], values: const i32[:]) -> own ManagedTensor {
    let t = alloc_cpu(dtype_i32(), shape);
    if !is_valid(t) { return t; }
    let v = view(t);
    if numel(v) != values.len || !dlpack_cpu_write(t, 0, bytes_of(values)) {
        release(t);
        var bad: i64[1] = [-1];
        return dlpack_alloc_cpu(DTYPE_INT, 32, 1, 1, bytes_of(bad));
    }
    return t;
}

fn from_u8(shape: const i64[:], values: const u8[:]) -> own ManagedTensor {
    let t = alloc_cpu(dtype_u8(), shape);
    if !is_valid(t) { return t; }
    let v = view(t);
    if numel(v) != values.len || !dlpack_cpu_write(t, 0, values) {
        release(t);
        var bad: i64[1] = [-1];
        return dlpack_alloc_cpu(DTYPE_UINT, 8, 1, 1, bytes_of(bad));
    }
    return t;
}

fn release(t: own ManagedTensor) {
    dlpack_release(t);
}

fn is_valid(borrow t: ManagedTensor) -> bool {
    return dlpack_is_valid(t);
}

fn view(borrow t: ManagedTensor) -> TensorView {
    let nd = dlpack_ndim(t);
    var sh: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    var st: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    for i in nd {
        if i < MAX_RANK {
            sh[i] = dlpack_shape_at(t, i);
            st[i] = dlpack_stride_at(t, i);
        }
    }
    return TensorView {
        dtype: DType {
            code:  dlpack_dtype_code(t),
            bits:  dlpack_dtype_bits(t),
            lanes: dlpack_dtype_lanes(t),
        },
        device: Device {
            kind: dlpack_device_type(t),
            id:   dlpack_device_id(t),
        },
        ndim:        nd,
        shape:       sh,
        strides:     st,
        byte_offset: dlpack_byte_offset(t),
        data_ptr:    dlpack_data_ptr(t),
        flags:       dlpack_flags(t),
    };
}

fn read_bytes(borrow t: ManagedTensor, offset: u64, dst: u8[:]) -> bool {
    return dlpack_cpu_read(t, offset, dst);
}

fn write_bytes(borrow t: ManagedTensor, offset: u64, src: const u8[:]) -> bool {
    return dlpack_cpu_write(t, offset, src);
}

fn get_f32(borrow t: ManagedTensor, v: TensorView, indices: const i64[:]) -> f32, bool {
    if v.dtype != dtype_f32() { return 0.0, false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return 0.0, false; }
    var buf: u8[4] = [0, 0, 0, 0];
    if !dlpack_cpu_read(t, off, buf) { return 0.0, false; }
    let val, rok = binary::read_f32le(buf, 0);
    return val, rok;
}

fn set_f32(borrow t: ManagedTensor, v: TensorView, indices: const i64[:], val: f32) -> bool {
    if v.dtype != dtype_f32() || is_read_only(v) { return false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return false; }
    let tmp: f32[1] = [val];
    return dlpack_cpu_write(t, off, bytes_of(tmp));
}

fn get_f64(borrow t: ManagedTensor, v: TensorView, indices: const i64[:]) -> f64, bool {
    if v.dtype != dtype_f64() { return 0.0, false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return 0.0, false; }
    var buf: u8[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    if !dlpack_cpu_read(t, off, buf) { return 0.0, false; }
    let val, rok = binary::read_f64le(buf, 0);
    return val, rok;
}

fn set_f64(borrow t: ManagedTensor, v: TensorView, indices: const i64[:], val: f64) -> bool {
    if v.dtype != dtype_f64() || is_read_only(v) { return false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return false; }
    let tmp: f64[1] = [val];
    return dlpack_cpu_write(t, off, bytes_of(tmp));
}

fn get_i64(borrow t: ManagedTensor, v: TensorView, indices: const i64[:]) -> i64, bool {
    if v.dtype != dtype_i64() { return 0, false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return 0, false; }
    var buf: u8[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    if !dlpack_cpu_read(t, off, buf) { return 0, false; }
    let val, rok = binary::read_i64le(buf, 0);
    return val, rok;
}

fn set_i64(borrow t: ManagedTensor, v: TensorView, indices: const i64[:], val: i64) -> bool {
    if v.dtype != dtype_i64() || is_read_only(v) { return false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return false; }
    let tmp: i64[1] = [val];
    return dlpack_cpu_write(t, off, bytes_of(tmp));
}

fn get_i32(borrow t: ManagedTensor, v: TensorView, indices: const i64[:]) -> i32, bool {
    if v.dtype != dtype_i32() { return 0, false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return 0, false; }
    var buf: u8[4] = [0, 0, 0, 0];
    if !dlpack_cpu_read(t, off, buf) { return 0, false; }
    let val, rok = binary::read_i32le(buf, 0);
    return val, rok;
}

fn set_i32(borrow t: ManagedTensor, v: TensorView, indices: const i64[:], val: i32) -> bool {
    if v.dtype != dtype_i32() || is_read_only(v) { return false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return false; }
    let tmp: i32[1] = [val];
    return dlpack_cpu_write(t, off, bytes_of(tmp));
}

fn get_u8(borrow t: ManagedTensor, v: TensorView, indices: const i64[:]) -> u8, bool {
    if v.dtype != dtype_u8() { return 0, false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return 0, false; }
    var buf: u8[1] = [0];
    if !dlpack_cpu_read(t, off, buf) { return 0, false; }
    return buf[0], true;
}

fn set_u8(borrow t: ManagedTensor, v: TensorView, indices: const i64[:], val: u8) -> bool {
    if v.dtype != dtype_u8() || is_read_only(v) { return false; }
    let off, ok = offset_bytes(v, indices);
    if !ok { return false; }
    let tmp: u8[1] = [val];
    return dlpack_cpu_write(t, off, tmp);
}

// Appends all f32 elements of `v` in logical row-major order into `out`
// (works for contiguous, transposed, and strided views).
fn copy_to_f32(borrow t: ManagedTensor, v: TensorView, out: f32[>..]&) -> bool {
    if v.dtype != dtype_f32() || !is_cpu(v.device) { return false; }
    let total = numel(v);
    if total == 0 { return true; }
    if v.ndim == 0 {
        var idx: i64[0] = [];
        let val, ok = get_f32(t, v, idx);
        if !ok { return false; }
        out.push(val);
        return true;
    }
    // Contiguous fast path: bulk 4096-element FFI reads instead of per-element dispatch.
    if is_contiguous(v) {
        var buf:  u8[16384] = [0; 16384];
        var done: i64       = 0;
        var off:  u64       = v.byte_offset;
        while done < total {
            let take = if total - done > 4096 { 4096 } else { total - done };
            let nbytes_take = take * 4;
            if !dlpack_cpu_read(t, off, buf[..nbytes_take]) { return false; }
            for i in take {
                let val, _ = binary::read_f32le(buf[..nbytes_take], i * 4);
                out.push(val);
            }
            done += take;
            off += nbytes_take as! u64;
        }
        return true;
    }
    var coords:  i64[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    var emitted: i64    = 0;
    while emitted < total {
        let val, ok = get_f32(t, v, coords[..v.ndim]);
        if !ok { return false; }
        out.push(val);
        emitted += 1;
        var ax: i32 = v.ndim - 1;
        while ax >= 0 {
            coords[ax] += 1;
            if coords[ax] < v.shape[ax] { break; }
            coords[ax] = 0;
            ax -= 1;
        }
    }
    return true;
}

// Zero-copy DLPack v0.8 (`DLManagedTensor *`) and v1.0
// (`DLManagedTensorVersioned *`) import and export.

fn from_dlpack_v0(ptr: u64) -> own ManagedTensor {
    return dlpack_from_v0(ptr);
}

fn from_dlpack_v1(ptr: u64) -> own ManagedTensor {
    return dlpack_from_v1(ptr);
}

fn into_dlpack_v0(t: own ManagedTensor, v: TensorView) -> u64 {
    return dlpack_to_v0(t, v.ndim, bytes_of(v.shape), bytes_of(v.strides), v.byte_offset);
}

fn into_dlpack_v0(t: own ManagedTensor) -> u64 {
    let v = view(t);
    return into_dlpack_v0(t, v);
}

fn into_dlpack_v1(t: own ManagedTensor, v: TensorView, read_only: bool = false) -> u64 {
    let flags: u64 = v.flags | (if read_only { FLAG_READ_ONLY } else { 0 });
    return dlpack_to_v1(t, v.ndim, bytes_of(v.shape), bytes_of(v.strides), v.byte_offset, flags);
}

fn into_dlpack_v1(t: own ManagedTensor, read_only: bool = false) -> u64 {
    let v = view(t);
    return into_dlpack_v1(t, v, read_only);
}

fn delete_dlpack_v0(ptr: u64) {
    dlpack_delete_v0(ptr);
}

fn delete_dlpack_v1(ptr: u64) {
    dlpack_delete_v1(ptr);
}
