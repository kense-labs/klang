# Cordis compiler argument boundaries

Windows job 150624306041 reported "multiple input files given" in cordis_source_transform. The source driver appended an extra NUL after the final terminated argument. The POSIX parser skips a trailing empty sentinel. Windows proc_spawn_ex quotes every field while the offset is below the buffer length.

Run `z3 verification/cordis-argv/check.smt2`. Expected results are unsat for the boundary violation and sat for the old extra field. The six check arguments are compiler, verb, offline flag, diagnostics flag, json and entry. Build adds the output flag and path. Selecting a C compiler adds two more fields.

The model assumes nonempty NUL-free arguments appended without conversion and a buffer that fits in memory. At offset zero and then at each common next offset, both readers consume the same unchanged byte range and advance by its length plus one. The last step ends exactly at the buffer size. This proves framing under those assumptions. Windows quoting and process creation are outside the model.

All eight standalone Cordis tests passed on macOS ARM64, including cordis_source_transform. Windows confirmation requires the new CI run.
