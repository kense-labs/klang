# DAP launch ordering

LLDB 22.1.8 on Windows emitted initialized before replying to launch. In a direct session the configurationDone response had sequence 20 and the deferred launch response had sequence 21. Waiting synchronously for launch prevented the client from seeing initialized.

The session thread records one pending launch with a client ID and a distinct backend ID. Other requests keep their synchronous waiters. The backend reader queues unclaimed responses, followed by the EOF notification on shutdown. Only a response matching the outstanding backend ID can resolve the launch. Clearing the mapping before publication ignores duplicates. An overlapping launch is rejected before building its program.

Clients must process initialized and send configurationDone even if launch has not yet returned. The existing test/dap_protocol.py live client waits for launch before doing this. With a deferred backend that client can still stall. To exercise a deferred session, send launch without blocking, retain its sequence, wait for initialized, configure breakpoints, send configurationDone and collect both responses by sequence before waiting for stopped. A client must buffer interleaved events and earlier responses.

## Bounded model

Run TLC from this directory with `java -cp /path/to/tla2tools.jar tlc2.TLC Launch`. TLC 2.19 generated 1240 states, 536 distinct, depth 8. The frozen configuration checks single publication, matching sequence and verdict, configuration availability and completion after draining EOF. Changing acceptance to allow any ID while pending violated Match.

The model starts after submission. It uses two example client IDs, one outstanding backend ID, an unrelated ID and a two-response queue plus EOF. The abstract queue preserves order and allows duplicates. It assumes successful allocation, a live client and well-formed responses. It does not prove scheduler fairness, transport liveness, overlap rejection before submission or debug information correctness. There is no fabricated success or automatic configuration.

## Integration checks

Windows 11 x64 on the 4090 host used LLVM 22.1.8 with Python 3.11 supplied on the process PATH. The original mock suite passed. Both live scenarios in test/dap_protocol.py passed using a temporary client with the ordering above. It sent launch as request 2 and checked the actual success response after configurationDone in both scenarios. The first checked breakpoints, variables, evaluation and stepping. The second checked the bounds exception and stack. The repository Python client was left unchanged.

A separate macOS mock used client request 41, rejected a second launch while pending and allowed configurationDone. It injected a wrong sequence, the matching response and a duplicate. Success and failure runs each delivered one corresponding launch response with the body retained. A backend exit before replying yielded a failure. The original mock suite also checked follow-up requests after disconnect.
