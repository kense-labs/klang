// error: borrowed handle t cannot be captured or used outside its function
import tensor;

fn bad_capture(borrow t: tensor::ManagedTensor) -> i32 {
    fn nested() -> i32 {
        return tensor::view(t).ndim;
    }
    return nested();
}

fn main() {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [2]);
    defer tensor::release(t);
    print(bad_capture(t));
}
