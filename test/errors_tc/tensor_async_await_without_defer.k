// error: owned value t needs a defer to release it on cancellation
import tensor;

async fn bad_async() -> i64 {
    let t = tensor::alloc_cpu(tensor::dtype_f32(), [4]);
    await yield_now();
    let n = tensor::numel(tensor::view(t));
    tensor::release(t);
    return n;
}

fn main() {
    print(bad_async().join());
}
