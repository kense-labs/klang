// error: storing a reference rooted at <temporary>, which does not outlive the destination
// §9.2: binding a reference variable directly to an rvalue literal must not outlive the statement.
fn main() {
    let r: const i64& = 5;
    print(r);
}
