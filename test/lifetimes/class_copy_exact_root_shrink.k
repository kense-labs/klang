// Replaying a callee's class store whose root is an exact class root copied
// through another holder parameter (`ev.src != ev.root`) must preserve exactness
// rather than mapping `ev.root` through `is_classread` held-contents lookup (§5.1).
root struct Terminals {
    entries: u32[4] = [0; 4],
    input: u16[>..] = [],
    output: u16[>..] = [],
}

struct Reg {
    woken: bool = false,
}

struct Session {
    used: u64 = 0,
    regs: Reg[>..] = [],
}

struct Process {
    vec: Reg[:] = default<Reg[:]>(),
}

struct Parked {
    process: Process = Process {},
}

fn alloc_term(t: Terminals&, n: i64) {
    if t.input.len < n {
        t.input.resize(n, 0);
        t.output.resize(n, 0);
    }
}

fn handle(p: Process&, s: Session&, t: Terminals&, banks: Parked[:]) {
    if s.regs.len == 0 { s.regs.push(Reg { woken: true }); }
    p.vec = s.regs[0..1];
    banks[0].process = p;
    p = banks[0].process;
    alloc_term(t, 4);
    s.used += p.vec.len as u64;
}

fn disp(s: Session&, t: Terminals&) -> u64 {
    var process = Process {};
    var banks: Parked[2] = [Parked {}; 2];
    var i = 0;
    while i < 2 {
        handle(process, s, t, banks[..]);
        i += 1;
    }
    return s.used;
}

fn run_img(s: Session&, t: Terminals&) -> u64 {
    return disp(s, t);
}

fn main() {
    var session = Session {};
    var terminals = Terminals {};
    let r = run_img(session, terminals);
    print(r, " ", session.used, " ", terminals.input.len);
}
