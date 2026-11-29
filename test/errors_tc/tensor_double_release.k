// error: owned resource t has already moved
import tensor;

fn main() {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [4]);
    tensor::release(t);
    tensor::release(t);
}
