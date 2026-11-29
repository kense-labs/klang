// error: borrowed handle t can only be passed to a borrow parameter
import tensor;

fn steal(borrow t: tensor::ManagedTensor) -> u64 {
    return t.token;
}

fn main() {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [2]);
    defer tensor::release(t);
    print(steal(t));
}
