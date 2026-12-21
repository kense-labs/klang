# Remaining length comparison

Base a0f9bb447116a743fb83d440e0b87d617d7ae9f0. The approved source rule is the K expression `len - pos < n` for a slice length, nonnegative position and positive literal.

- R1. For every 0 <= len,pos <= INT64_MAX and 1 <= n <= INT64_MAX, the unsigned last-index comparison must have exactly the same truth value as the original signed subtraction and strict comparison. Assert actual == expected.
- Built-in checks cover arithmetic safety. No bound relates pos and len. Include positions past the end and unsigned sums greater than INT64_MAX.
- The compiler must retain signed semantics when pos is negative or not proven nonnegative. Check selection separately in generated code and K tests. The algebraic proof does not establish the compiler's data-flow facts.
