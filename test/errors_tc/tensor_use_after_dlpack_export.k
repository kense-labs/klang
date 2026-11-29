// error: owned resource t has already moved
import tensor;

fn main() {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [2, 2]);
    let ptr = tensor::into_dlpack_v0(t);
    let v = tensor::view(t);
    print(v.ndim);
    tensor::delete_dlpack_v0(ptr);
}
