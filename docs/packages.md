# Building programs and using packages

<details>
<summary>Table of contents</summary>

- [0. Declarative projects and tasks (`k.kcl`)](#0-declarative-projects-and-tasks-kkcl)
- [1. Running and building](#1-running-and-building)
- [2. Using a package](#2-using-a-package)
- [3. A program with C of its own](#3-a-program-with-c-of-its-own)
- [4. Making a package](#4-making-a-package)
- [5. The cache](#5-the-cache)

</details>

This page explains how to turn a K program into an executable, how to
use libraries that are not part of the compiler, and how to make such a
library. The design behind this, and how the compiler implements it, are
described in [design/packages.md](design/packages.md).

## 0. Declarative projects and tasks (`k.kcl`)

For multi-file projects, reproducible dependency locking, offline vendoring, and declarative build/test tasks, initialize a `k.kcl` workspace:

```bash
k new myapp && cd myapp          # scaffold main.k, starter test, .gitignore
k add kense-labs/k-io-buffer     # add a dependency to k.kcl
k lock                           # pin exact revisions & checksums
k tree                           # inspect resolved dependency graph
k audit                          # verify offline integrity and constraints
k vendor                         # copy locked deps for air-gapped builds
k build --locked --offline       # reproducible offline release build
```

Use `k task` to run justfile-style recipes declared in the `tasks { ... }` block of `k.kcl` (walks upward to the manifest directory automatically):

```bash
k task --list                    # list public tasks and parameters
k task --show release            # inspect task deps, args, env, and commands
k task --dry-run release         # preview expanded commands without running
k task release                   # execute the recipe (or shorthand: k release)
```

Recipes support template variables (`{{K}}`, `{{DIR}}`, `{{ROOT}}`, `{{OS}}`, `{{ARCH}}`, `{{ARGS}}`, `{{env.VAR|default}}`) and step prefixes (`@cmd` to silence echo, `-cmd` to ignore non-zero exit). Run `k help lock` and `k help task` for the complete flag reference.

## 1. Running and building

`k foo.k` (or `k run foo.k`) compiles the program into the
compiler's own process and runs it there, with no C compiler and no build
step. `k build foo.k` makes an executable, `foo` or `foo.exe`,
beside the source, with a C compiler found on the machine:

```bash
k build foo.k && ./foo
k build --dry-run foo.k         # print the commands instead of running them
```

`k toolchain` shows which C compiler a build uses, and `--cc clang`,
`K_CC` or `cc = "clang";` in `~/.klang/config` selects another. The
runtime and the C of each package are compiled once per C compiler, and an
executable is linked with the native parts of the packages it uses. A run
builds the same native parts into a library that it loads, unless the
package is compiled into the compiler. Everything the compiler produces
along the way goes under `~/.klang` (`K_HOME` moves it,
[§5](#5-the-cache)).

[The command line](command_line.md) describes the rest: every option of
run, build and check, what the compiler prints, and how to write the C
for a build system of your own.

## 2. Using a package

A *package* is a library in a directory of its own: a module named after it,
`name.k`, further modules beside it, and possibly C. The packages the
compiler knows by name are the *blessed* ones (`src/blessed.txt`). A program
imports them like any other module:

```klang
import gfx;
import physics;
```

These packages ship with K. The first build resolves their native
dependencies at pinned revisions, builds their C, and caches the results.
A compiler configured with
`-DK_BUILTIN_LIBS=all` has the blessed packages compiled in and runs
such a program with nothing else installed; `k toolchain` lists what is
built in.

Any other package, or another version of a blessed one, is declared in the
program's *root file* (the one named on the command line), with its source:

```klang
import mylib from "joe/mylib@v2";                  // GitHub, at tag v2
import mylib from "github.com/joe/mylib@3f2c1a9";  // any host, at a commit
import mylib from "https://git.example.com/x/mylib.git@main";   // any git URL, at a branch
import mylib from "../mylib";                      // a directory, used in place
```

`import name from "source";` declares the package `name` and imports its
module `name.k`; its other modules are imported with
`import name.other;`. A git source needs a ref after `@`. A tag or a commit
pins the package. A branch does too, until
`k fetch --update program.k` fetches it again. A path is relative
to the file that contains the import, and nothing is copied: you can edit
the library and run the program.

**Only the root file declares packages.** Every other file, including the
library's own files, imports by name alone. A library that needs another package
writes the same `import other from "…";` line in its own files, and the
compiler reads it as a *requirement*: if the root does not declare `other`,
the error says exactly what line to add to the root. If the root declares
the same package from a different ref, the compiler warns; if it declares
it from a different source, that is an error. So a program's dependencies
are flat, pinned and in one place, and a program contains only one version
of each package.

`k fetch program.k` fetches everything the root declares, for a
later offline session, and `--offline` makes any command fetch nothing.
When a tool that is needed is missing, the error
names it: `git` to fetch, `cmake` for a package built with CMake, and a C
compiler for any C code. A program with no C and no such packages needs
none of them.

## 3. A program with C of its own

C that belongs to the program goes in a sidecar beside the root file,
`foo.build` beside `foo.k`:

```klang
// foo.build
c_sources = ["impl.c", "vendor/stb_impl.c"];   // compiled with the program's build
c_include = ["vendor"];
c_defines = ["IMPL_FAST=1"];
c_flags_cc = ["-mavx2"];                       // compile flags for gcc and clang; c_flags_msvc for MSVC
c_libs = ["m"];                                // system libraries, by name
c_libs_windows = ["user32"];                   // one platform's part
dylibs_linux = ["SDL2=libSDL2-2.0.so.0"];      // what an extern "SDL2" block opens here
output = "foo";                                // the executable's name, if not the file's
```

The file looks like K (`//` comments, `key = value;`, strings, `true`
and `false`, `[lists]`), and every `c_*` key can take a `_windows`,
`_linux` or `_macos` suffix for a part that applies to one platform only.
`k build` compiles and links that C; `k run` builds it into a
library that the in-process run loads. Either way, an `extern fn` in the
program can call it:

```klang
extern fn impl_sum(a: i32, b: i32) -> i32;
extern fn impl_count(s: const u8[:], c: u8) -> i64;   // a slice arrives as { data, len }
```

A single-header library needs only one `impl.c` that defines its
implementation macro and includes the header. Alternatively,
`--include shim.h` on the command line splices a header into the generated
C; this still works for small shims written against the generated types
(spec §7.10, [command_line.md](command_line.md#8-writing-the-c-yourself)).

## 4. Making a package

A package is a git repository (or any directory) laid out like this:

```text
mylib/
  mylib.k        the entry: `namespace mylib;`, its declarations
  mylib.build        the sidecar, when there is C to build (optional)
  extra.k        another module: `import mylib.extra;`
  src/, include/     the C, if any
  examples/, test/   programs of its own, each a root file
  README.md
```

Inside the package, `import helper;` finds `helper.k` under the
package's root, `import .helper;` finds it relative to the importing file,
and `import std;` reaches the standard library. By convention a package's
files declare its name as their namespace.

A library that needs another package writes the requirement in its entry
file, `import vec_extras from "github.com/x/vec_extras@v2";`, and the
compiler checks it against the program's root as described above. The
library's own examples and tests are root files, so in them the line
declares the package, and the examples run on their own.

### The native part

A package can call a library installed on the machine or shipped beside the
program without compiling C of its own. An `extern "name" { ... }` block
declares functions to load from that shared library by name at program startup
(spec §7.10).

If the name produces the wrong library filename, map it in the sidecar's
`dylibs` list using a platform suffix, for example `dylibs_linux =
["SDL2=libSDL2-2.0.so.0"];`. A package supplies defaults for its own names. The
program's sidecar can override any of those names, with precedence determined
separately for each platform. Mapping a name that no block declares is an error.

A program that calls only these functions compiles and links no native code and
can run with `k run` without a C toolchain. The rest of this section covers
packages that compile their own C.

A package can include headers in the program's generated C, so the C compiler
can inline small adapters into K functions:

```klang
// mylib.build
c_headers = ["include/adapters.h"];
```

Paths are relative to the package root, or the program's directory for its
own sidecar. As with `--include`, headers follow the generated types and
precede extern prototypes and function bodies. They can define `static inline`
implementations of `extern fn` declarations without a separate object file
or a command-line `--include`. Types from unimported modules are not available.
Headers must compile with the selected backend, including TinyCC for
`k run`; a header-only package needs no external C toolchain for that mode.

`c_headers` takes the same platform suffixes as the other `c_*` lists. Headers
are included in list order: command-line `--include` entries, the program's
sidecar, then packages in load order. Headers include their own dependencies;
`c_include`, `c_defines` and `c_flags_*` still apply only to separately compiled
native sources, not the program's generated C.

The sidecar names the C in one of two ways. The first is plain sources,
which the compiler compiles with the given includes, defines, flags and
libraries:

```klang
// mylib.build
c_sources = ["src/mylib.c"];
c_include = ["include"];
c_libs_linux = ["m"];
```

The second is a CMake project at the package root, named by its static
library target:

```klang
// mylib.build
cmake_target = "mylib";
cmake_options = ["MYLIB_SIMD=ON"];
```

The compiler then configures and builds a small wrapper project around the
package's own CMakeLists and uses the target's complete link line, so a
package can be a thin K layer over an existing C library without any
CMake code written specifically for K. Submodules the package needs are
cloned with it. Either way, the native part is built once per C compiler
under `~/.klang/build`, and a program links it statically.

The functions that the package's `extern fn`s name must be defined by that
C (or by the C library); the runtime's own `k_os_*` functions and similar
ones belong to the standard library. Every `.k` file under the package
root belongs to the package, except files in a directory below the root
that has a sidecar of its own (such as an example program with its own C),
and files in the directories that the sidecar excludes:

```klang
// mylib.build
exclude = ["tools", "third_party/demo"];
```

Since a package is its directory, two packages cannot share a root: a
program that declares two packages from one directory, or from one
repository at the same ref, is an error. Each needs a directory or
repository of its own.

Most values an `extern fn` passes have layouts that C can declare for
itself, such as a slice as `{ data, len }` (spec §7.10). A builder
(`T[>..]&`, such as `u8[>..]&`) is the exception: C appends to it through
the runtime's `k_rref`, and `klang.h` gives separately compiled C access to
the runtime for this, along with `k_bld_append` for bytes. The
compiler puts that header on the include path of every native part,
including the program's own and CMake targets, and rebuilds them all when
the header changes:

```c
#include "klang.h"
void mylib_name(k_rref out, int64_t id) {   /* extern fn mylib_name(out: u8[>..]&, id: i64); */
    k_bld_append(out, "item", 4);
}
```

A package's C is self-contained: two packages that must share C share a
repository, as `gfx`, `audio` and `ui` do. A package whose functions keep
one state for the process, or that may only be called from the main thread,
says so in its sidecar with `main_thread_only = true;`, and calling it from
a `thread_fn` is then a compile error.

### Using K types in a C header

A `c_headers` adapter uses the types K has already declared; it does not
redeclare them or import a C struct into K. Here is a complete local
package and a program that calls it:

```klang
// mylib/mylib.k
namespace mylib;
struct Pair { lo: u32, hi: u32 }
extern fn swap(p: Pair) -> Pair = "mylib_swap";
```

```klang
// mylib/mylib.build
c_headers = ["include/adapters.h"];
```

```c
// mylib/include/adapters.h
#ifndef MYLIB_ADAPTERS_H
#define MYLIB_ADAPTERS_H

static inline mylib_Pair_g5 mylib_swap(mylib_Pair_g5 p) {
    mylib_Pair_g5 result;
    result.lo_g = p.hi_g;
    result.hi_g = p.lo_g;
    return result;
}

#endif
```

```klang
// app.k, beside the mylib directory
import mylib from "./mylib";
fn main() {
    let p = mylib::swap(mylib::Pair { 20, 22 });
    assert(p.lo == 22 && p.hi == 20);
    print(p.lo, " ", p.hi);
}
```

`k run app.k` prints `22 20`; `k build app.k` builds the
same program with the native C compiler. Neither needs `--include` or a
separately compiled `.c` file.

The names in the header follow spec §7.10:

| K declaration | C spelling | Rule |
| --- | --- | --- |
| `mylib::Pair` | `mylib_Pair_g5` | namespace, `_`, type name, `_g`, namespace length |
| `Pair` without a namespace | `Pair_g` | type name followed by `_g` |
| Fields `lo`, `hi` | `lo_g`, `hi_g` | field name followed by `_g`, without the namespace |
| `swap(...) = "mylib_swap"` | `mylib_swap` | the explicit extern symbol, unchanged |

The `5` is the length of `mylib`, not an import-order number. For example,
`goosimd::Bytes32` becomes `goosimd_Bytes32_g7`. A package's import path does
not set these names; its `namespace` declaration does.

Inspect the actual declarations with `k -o app.c app.k`: the type
definitions appear before the adapter's `#include`, and extern prototypes
follow it. This is especially useful for generic or composite types, whose
names include their type arguments and may need collision suffixes. User
field names get `_g`; compiler-defined slice members remain `data` and `len`.

Use the generated type rather than a second C definition with similar
fields. These naming rules are not a stable binary ABI contract: matching
names or fields does not establish compatible layout, alignment, or calling
conventions with an independently compiled C library. K structs are
packed, not naturally aligned C structs. An adapter for an existing C API
must account for that API's representation rather than assume the types are
interchangeable. Separately compiled `c_sources` do not see the generated
declarations; this example relies on compiling the header and the K code
together in the same C translation unit.

### Files a package needs at run time

`embed_file("path")` reads a file when the program is compiled (the path is
relative to the file containing the call) and gives its bytes as a
`const u8[:]` into static data, such as a font, a table or a shader source.
This is how a package ships data without having to deploy separate files.
Files read at run time belong to the program (`resource_dir()`,
`docs/stdlib.md`).

### Publishing

Push the repository, tag a version, and tell users the line to write:

```klang
import mylib from "github.com/you/mylib@v1";
```

There is no registry to register with. A tag can move and a branch always
does, so users who need a build to be reproducible pin a commit. Code from
a fetched package runs on the user's machine when its C is built, as with
any build script; pinning a version expresses trust in that code.

## 5. The cache

```text
~/.klang/
  config                          cc = "clang";
  pkg/<host>/<owner>/<repo>/<ref>/   fetched packages, submodules included
  build/pkg/.../<toolchain>/      their native parts, per C compiler
  build/native/v1-<digest>/       locked native builds and retained dependency sources
  build/runtime/<hash>/...        the runtime object, per C compiler and configuration
  build/prog/<name>-<hash>/       each program's C, objects and logs
  toolchain/                      what finding the C compiler took (vcvars on Windows)
```

Deleting it loses nothing that a build cannot recreate.

Use `k cache stats` to measure and `k cache prune --budget <bytes>` to
reclaim idle runtime and locked native outputs while keeping their fetched
sources for offline builds. [Cache usage and pruning](command_line.md#cache-usage-and-pruning)
