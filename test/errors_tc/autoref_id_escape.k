// error: storing a reference rooted at <temporary>, which does not outlive the destination
// §9.2: returning a reference derived from an auto-referenced rvalue argument must retain temporary provenance.
fn id(x: const i64&) -> const i64& { return x; }
fn main() {
    let r: const i64& = id(5);
    print(r);
}
