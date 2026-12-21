# Call checker stack reduction

A direct result must bypass ordinary specialization. Cache hits do not check the body twice. New specializations check the body once per requested pass before recording environment reads. Restore temporary stacks in reverse order, retaining argument and destination state through checking. Preserve operand order, call target, arguments and diagnostics on success and error. Exercise 2000-call acceptance and 6000-call stack protection without changing debug flags.
