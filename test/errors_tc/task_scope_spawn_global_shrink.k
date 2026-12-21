// error: cannot call task scope, which shrinks values while view
// error: is still used: it may refer into values
var values: i64[>..<] = [1, 2, 3];

async fn shrink() { values.clear(); }

fn main() {
    let view = values[0..2];
    task_scope() { scope =>
        let _ = scope.spawn(shrink());
        scope.join_all();
    }
    print(view[0]);
}
