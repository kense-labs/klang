// Two reentrant raw calls on a K worker must preserve all three live stacks.
extern ptr fn invoke(fp: u64, value: i64) -> i64;

export raw "k_tls_inner" fn inner(value: i64) -> i64 {
    var data: i64[>..] = [];
    for i in 0..64 { data.push(value + i); }
    return data[1];
}

export raw "k_tls_outer" fn outer(value: i64) -> i64 {
    var data: i64[>..] = [value];
    let n = invoke(c_fn_ptr(inner), value);
    return n + data[0];
}

thread_fn worker() {
    var data: i64[>..] = [5];
    let n = invoke(c_fn_ptr(outer), 18);
    qput(n + data[0]);
}

fn main() {
    let id = thread_spawn(worker);
    thread_wait(id);
    print(qget<i64>());
}
