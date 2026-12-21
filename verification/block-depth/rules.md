# Block checking

Preserve scope, expression path, statement position and return context on block entry and exit. Nested tail checks must keep the order of effects, types and diagnostics. Check 10000 nested blocks and continued rejection of excessive call depth under unchanged debug options.
