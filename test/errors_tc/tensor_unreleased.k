// error: owned resource t is still held at scope exit
import tensor;

fn main() {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [2, 3]);
    let v = tensor::view(t);
    print(tensor::numel(v));
}
