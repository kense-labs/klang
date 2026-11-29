// SPDX-License-Identifier: MIT
// Stack-based expression bytecode evaluator using tagged unions, match, and guard.
namespace vm;

enum Op {
    Push { value: i64 },
    Add,
    Sub,
    Mul,
    Div,
}

enum EvalResult {
    Ok { value: i64 },
    Underflow,
    DivByZero,
}

fn eval_program(code: const Op[:]) -> EvalResult {
    var stack: i64[>..] = [];
    for op in code {
        match op {
            Push p => {
                stack.push(p.value);
            },
            Add => {
                guard stack.len >= 2 else { return .Underflow; }
                let b = stack.pop();
                let a = stack.pop();
                stack.push(a + b);
            },
            Sub => {
                guard stack.len >= 2 else { return .Underflow; }
                let b = stack.pop();
                let a = stack.pop();
                stack.push(a - b);
            },
            Mul => {
                guard stack.len >= 2 else { return .Underflow; }
                let b = stack.pop();
                let a = stack.pop();
                stack.push(a * b);
            },
            Div => {
                guard stack.len >= 2 else { return .Underflow; }
                let b = stack.pop();
                let a = stack.pop();
                guard b != 0 else { return .DivByZero; }
                stack.push(a / b);
            },
        };
    }
    guard stack.len == 1 else { return .Underflow; }
    .Ok { value: stack[0] }
}

fn eval_or_default(code: const Op[:], fallback: i64) -> i64 {
    match eval_program(code) {
        Ok o => o.value,
        Underflow => fallback,
        DivByZero => fallback,
    }
}
