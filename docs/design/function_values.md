# First-class functions

## First-class function values

A function value has a checked parameter and result signature. It can be
bound, passed to another function, returned, stored in a struct or collection,
and selected and invoked at runtime. This applies to named functions and
closures. Existing generic function arguments and trailing blocks keep their
specialized calls and lexical `return` behavior.
[Current function values](../reference.md#function-values)

The compiler infers the concrete return type of `make_adder`. The closure
owns a copy of `by`. `return` in the closure returns to its caller.

<!-- fragment -->
```klang
fn make_adder(by: i64) {
    return fn[by: i64](x: i64) -> i64 { return x + by; };
}

fn main() {
    let add_three = make_adder(3);
    print(add_three(4));
}
```

The compiler tracks the closure's environment like any other value. Copyable
captures can be owned by value. Captures that borrow data obey K's reference
provenance rules, including when a closure is returned or placed in a task.
A borrowed capture can escape its defining scope only when the data it refers
to remains live for all uses of the closure. Moving an owned resource into
an environment needs a checked transfer of its cleanup obligation.
[Concrete closures](../reference.md#concrete-closures)

Generic code can specialize for a concrete closure. For runtime selection,
`fn&` gives different closure layouts a common checked signature.
`borrow_callable` stores an invocation pointer and an environment pointer.
Named K functions need only the invocation pointer. The compiler checks
the borrow with ordinary reference roots and adapts each target's native
calling convention without heap allocation. For read-only reference
captures, it uses the store records and parameter origins to check the
backing storage. This covers a generic caller that replaces the environment
through an alias, including replacement during argument evaluation.
[Borrowed callables](../reference.md#borrowed-callables)

The owned form uses `fn[N]` with an explicit inline byte capacity.
`own_callable` checks the concrete capture size using the same packed
layout as code generation. The target trampoline restores those bytes in
typed storage at invocation, where the target's alignment applies.
Copies preserve the capture bytes. Read-only captures of known fixed
storage carry their ordinary borrow roots through the callable value.
[Owned callables](../reference.md#owned-callables)

Use function composition, `map`, `filter`, `fold`, and callback registries to
check that generic and runtime calls compose with K's tagged enums and
exhaustive pattern matching. Extend the same ownership rules to async
closures. A task must own or validly borrow the data it uses across suspension
and release it on completion or cancellation. Add checked purity as a
follow-up so a higher-order function can constrain the effects of its
callback. [Async functions](async_and_decorators.md#async-functions),
[Effect checking research](llm_frontier.md#34-effects-pure-and-frames)
