# Windows shared-library fault callback

A DLL containing its own runtime installs a process-wide vectored exception handler when k_rt_init calls k_regions_init. Explicit k_exit calls k_rt_stop and clears the handler through k_fault_uninstall. A host can also unload the module without calling k_exit. Microsoft documents that [unloading does not unregister a vectored handler](https://learn.microsoft.com/en-us/windows/win32/api/errhandlingapi/nf-errhandlingapi-addvectoredexceptionhandler) and that [the DLL CRT runs atexit callbacks on unload](https://learn.microsoft.com/en-us/cpp/c-runtime-library/reference/atexit?view=msvc-170).

The K emitter registers the existing uninstaller before the first runtime initialization in an embedded Windows shared library. Registration failure stops initialization. The flag survives explicit exit, so reinitialization does not add another callback. The callback checks the current handle and never calls the full runtime shutdown under the loader lock. Explicit shutdown remains necessary to release other runtime resources.

[Approved rule](rules.md) and [TLA+ model](../../specs/tla/DllFaultCleanup.tla) assume serialized initialization, exit and unloading, successful OS removal, no active callers at unload and normal CRT detach. The model tracks the handler owned by this registration only. It does not model arbitrary foreign-thread callbacks, OS concurrency, abnormal process termination or prove the cause of the earlier Cordis failures.

Run from the repository root with D pointing to the dmoka model-check-design scripts.

```sh
s=specs/tla/DllFaultCleanup.tla
bash "$D/anchors.sh" "$s" --repo .
bash "$D/freeze.sh" check "$s"
bash "$D/model-check-design.sh" "$s" --workers 1
```

TLC explored 28 generated states, 14 distinct, zero left, with both invariants holding and all five actions enabled. Both value_shared and tcp_read_fixture built on macOS with --shared. The generated C compiled to Windows x64 COFF objects using Zig cc. The TCP fixture produced nine alignment warnings. The ordinary sum executable retained byte-identical C. Cross-compilation does not exercise native Windows unload.
