// error: task_select variant A payload cannot be resizable (u8[>..]); use a variable array (e.g. u8[]) or task_join
enum BadSel {
    A { data: u8[>..] },
    B,
}

async fn make_buf() -> u8[>..] {
    var b: u8[>..] = [];
    return b;
}

async fn done() {}

fn main() {
    let _ = task_select<BadSel..>(make_buf(), done()).join();
}
