# Windows DAP adapter discovery

The [Windows baseline on 53c288e](https://github.com/kense-labs/klang/actions/runs/48968555615/job/150613952393) found mock_lldb_dap.cmd by name and returned success. The assertion in test/dap_mock.py requires the native path. The directory came from PATH with backslashes, while fs_join_path inserted a forward slash before the filename.

The [frozen rule](rules.md) applies only to the local resolved buffer after fs_find_on_path succeeds in sh_dap_find_lldb_dap. The existing file check returns before that branch for an explicit file. A name containing a separator that does not exist fails PATH lookup. Shared path handling, user-supplied exact paths and Unix lookup are unchanged.

Run `z3 step.smt2` here. Expected results are sat and unsat. The prefix up to i is converted and the remaining bytes are unchanged. The initial prefix is empty. The proof checks index i and any observed index j for the next step through signed 64-bit lengths. No operation changes the buffer length. An external CBMC 6.11.0 model compared all 32 buffer positions for arbitrary contents and lengths 0 through 32, including the untouched suffix. All eight checks passed at unwind 33 with unwinding assertions. dmoka bmc-run.sh reached the last-byte, Unix, explicit-path and empty covers.

An isolated K test extracted the loop, supplied both platform flags and both lookup modes and compared all 256 byte values in each combination. All 1024 comparisons passed. This is a byte transformation test. The Windows process launch still requires native validation.

After regeneration, the macOS ARM64 compiler passed test/dap_mock.py's run_mock_dap_suite, including successful discovery via explicit path, environment and PATH. Both stage-1 bootstrap files matched. Repeating the [function emission differential checks](../emit-body/README.md) with both changes retained all 28 C outputs and 12 headers.
