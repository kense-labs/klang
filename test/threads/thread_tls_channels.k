// Both workers must have written their globals before either resumes.
// Exercise fixed and resizable non-local return channels concurrently.
struct Ready { id: i64 }
struct Resume { go: bool }
var snapshot = 0;

fn echo_value<T>(x: T) -> T {
    // Keep a real return channel even when the optimizer inlines small calls.
    recursive fn leave(n: i64) -> i64 {
        if n > 0 { return leave(n - 1); }
        return copy(x) from echo_value;
    }
    leave(2);
    return copy(x);
}

thread_fn compute(id: i64) {
    snapshot += id;
    qput(Ready { id: id });
    qget<Resume>();
    var values: i64[>..] = [snapshot, id];
    for i in 0..1000 {
        assert(echo_value(snapshot) == id + 10);
        let result = echo_value(copy(values));
        assert(result[0] == id + 10 && result[1] == id);
    }
    qput(snapshot);
}

fn main() {
    snapshot = 10;
    let a = thread_spawn(compute, 1);
    let b = thread_spawn(compute, 2);
    qget<Ready>();
    qget<Ready>();
    qput(Resume { go: true });
    qput(Resume { go: true });
    thread_wait(a);
    thread_wait(b);
    print(snapshot, " ", qget<i64>() + qget<i64>());
}
