"""Verify 32-bit WASI (wasm32-wasip1) C header ABI layout parity without requiring
a full WASI SDK installation: emits 32-bit WASI C and .debug.json from
test/packages/pkg_header_abi.k, verifies 4-byte pointer padding and debug layout,
and runs host clang --target=wasm32-wasip1 -fsyntax-only to check every C/K
sizeof and offsetof static assertion under true 32-bit wasm32 ABI."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


SHIM_HEADERS = {
    "stdio.h": """#ifndef K_WASI_SHIM_STDIO_H
#define K_WASI_SHIM_STDIO_H
#include <stddef.h>
typedef struct k_shim_file FILE;
extern FILE *stdin, *stdout, *stderr;
int fprintf(FILE *, const char *, ...);
int printf(const char *, ...);
int snprintf(char *, size_t, const char *, ...);
size_t fwrite(const void *, size_t, size_t, FILE *);
int fflush(FILE *);
int fputc(int, FILE *);
int fputs(const char *, FILE *);
#endif
""",
    "stdlib.h": """#ifndef K_WASI_SHIM_STDLIB_H
#define K_WASI_SHIM_STDLIB_H
#include <stddef.h>
void *malloc(size_t);
void *calloc(size_t, size_t);
void *realloc(void *, size_t);
void free(void *);
void abort(void);
void exit(int);
int abs(int);
long long llabs(long long);
#endif
""",
    "string.h": """#ifndef K_WASI_SHIM_STRING_H
#define K_WASI_SHIM_STRING_H
#include <stddef.h>
void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);
void *memchr(const void *, int, size_t);
size_t strlen(const char *);
int strcmp(const char *, const char *);
#endif
""",
    "math.h": """#ifndef K_WASI_SHIM_MATH_H
#define K_WASI_SHIM_MATH_H
#define INFINITY (__builtin_inff())
#define NAN (__builtin_nanf(""))
#define isnan(x) __builtin_isnan(x)
#define isinf(x) __builtin_isinf(x)
#define isfinite(x) __builtin_isfinite(x)
double fabs(double);
float fabsf(float);
double floor(double);
float floorf(float);
double ceil(double);
float ceilf(float);
double trunc(double);
float truncf(float);
double round(double);
float roundf(float);
double sqrt(double);
float sqrtf(float);
double sin(double);
float sinf(float);
double cos(double);
float cosf(float);
double tan(double);
float tanf(float);
double asin(double);
float asinf(float);
double acos(double);
float acosf(float);
double atan(double);
float atanf(float);
double atan2(double, double);
float atan2f(float, float);
double sinh(double);
float sinhf(float);
double cosh(double);
float coshf(float);
double tanh(double);
float tanhf(float);
double exp(double);
float expf(float);
double exp2(double);
float exp2f(float);
double log(double);
float logf(float);
double log2(double);
float log2f(float);
double log10(double);
float log10f(float);
double pow(double, double);
float powf(float, float);
double fmod(double, double);
float fmodf(float, float);
double hypot(double, double);
float hypotf(float, float);
double cbrt(double);
float cbrtf(float);
double fma(double, double, double);
float fmaf(float, float, float);
double copysign(double, double);
float copysignf(float, float);
#endif
""",
}


def run(argv, cwd):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=60)


def find_wasm32_clang(override=None):
    cands = []
    if override:
        cands.append(str(override))
    env_clang = os.environ.get("WASI_CLANG")
    if env_clang:
        cands.append(env_clang)
    cands.extend(("clang", "cc"))
    for name in cands:
        path = name if os.path.isabs(name) and os.path.exists(name) else shutil.which(name)
        if not path:
            continue
        r = run([path, "--target=wasm32-wasip1", "-dM", "-E", "-x", "c", os.devnull], cwd=".")
        if r.returncode == 0 and "#define __wasm32__ 1" in r.stdout and "#define __wasi__ 1" in r.stdout:
            return path
    return None


def check_wasi_header_abi(exe, base, clang_override=None):
    """Emits 32-bit WASI C + debug map and checks all ABI static assertions
    under clang --target=wasm32-wasip1 when available. Returns True if clang
    ran the 32-bit compile-time ABI verification."""
    repo = Path(__file__).resolve().parent.parent
    pkg_dir = repo / "test" / "packages"
    source = pkg_dir / "pkg_header_abi.k"
    impl_c = pkg_dir / "pkg_header_abi_impl.c"

    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="wasi-abi-", dir=base) as tmp:
        root = Path(tmp)
        wasi_c = root / "pkg_header_abi_wasi.c"
        wasi_dbg = root / "pkg_header_abi_wasi.debug.json"
        r = run([exe, "--target", "wasm32-wasip1", "--debug",
                 "--debug-map", wasi_dbg, "-o", wasi_c, source], cwd=repo)
        if r.returncode != 0:
            raise RuntimeError(f"k --target wasm32-wasip1 failed:\n{r.stdout}{r.stderr}")

        text = wasi_c.read_text(encoding="utf-8")
        if "#define K_TARGET_WASI 1" not in text:
            raise RuntimeError("generated WASI C is missing #define K_TARGET_WASI 1")
        if "pkg_header_abi.h" not in text:
            raise RuntimeError("generated WASI C did not include pkg_header_abi.h")

        # Verify 32-bit debug layout map agrees on pointer_bytes, slice size, and offsets.
        dmap = json.loads(wasi_dbg.read_text(encoding="utf-8"))
        if dmap.get("pointer_bytes") != 4:
            raise RuntimeError(f"expected pointer_bytes == 4 in WASI debug map, got {dmap.get('pointer_bytes')}")
        types = dmap.get("types", {})
        for key in ("PaddedPtr_g", "PaddedSlice_g", "sl_u8", "r_Record_g"):
            if key not in types:
                raise RuntimeError(f"missing {key} in WASI debug map: {sorted(types)}")
        pp = types["PaddedPtr_g"]
        ps = types["PaddedSlice_g"]
        if pp["size"] != 8 or {f["name"]: f["offset"] for f in pp["fields"]} != {"tag": 0, "ptr": 4}:
            raise RuntimeError(f"unexpected 32-bit PaddedPtr debug layout: {pp}")
        if ps["size"] != 16 or {f["name"]: f["offset"] for f in ps["fields"]} != {"tag": 0, "view": 4}:
            raise RuntimeError(f"unexpected 32-bit PaddedSlice debug layout: {ps}")
        if types["sl_u8"]["size"] != 12 or types["r_Record_g"]["size"] != 4:
            raise RuntimeError(f"unexpected 32-bit slice/ref sizes: {types['sl_u8']} {types['r_Record_g']}")

        clang = find_wasm32_clang(clang_override)
        if not clang:
            return False

        # Probe whether clang already has a WASI sysroot; otherwise supply minimal C99 shims
        # with -ffreestanding so Clang uses its target-builtin stdint.h/stddef.h/stdbool.h
        # instead of chaining into host glibc /usr/include headers.
        shim_flags = []
        probe_stdio = subprocess.run(
            [clang, "--target=wasm32-wasip1", "-fsyntax-only", "-x", "c", "-"],
            input="#include <stdio.h>\n#include <stdlib.h>\n#include <stdint.h>\n"
                  "#include <stdbool.h>\n#include <string.h>\n#include <math.h>\n",
            capture_output=True, text=True, cwd=root, timeout=30,
        )
        if probe_stdio.returncode != 0:
            shim_dir = root / "wasi_shim_inc"
            shim_dir.mkdir()
            for fname, content in SHIM_HEADERS.items():
                (shim_dir / fname).write_text(content, encoding="utf-8")
            shim_flags = ["-ffreestanding", "-nostdlibinc", "-isystem", str(shim_dir)]

        # Syntax-check the generated 32-bit WASI C (evaluates all 26 ABI_STATIC_CHECK
        # assertions, including all 9 #ifdef __wasm32__ checks!).
        r_gen = run([clang, "--target=wasm32-wasip1", "-fsyntax-only", *shim_flags, wasi_c], cwd=root)
        if r_gen.returncode != 0:
            raise RuntimeError(f"clang --target=wasm32-wasip1 failed on generated C:\n{r_gen.stdout}{r_gen.stderr}")

        # Syntax-check the C implementation file under the same 32-bit WASI target.
        r_impl = run([clang, "--target=wasm32-wasip1", "-fsyntax-only",
                      "-I", str(pkg_dir), *shim_flags, impl_c], cwd=root)
        if r_impl.returncode != 0:
            raise RuntimeError(f"clang --target=wasm32-wasip1 failed on pkg_header_abi_impl.c:\n{r_impl.stdout}{r_impl.stderr}")

        # Also verify the negative guard: omitting --target wasm32-wasip1 (native C)
        # must be rejected by runtime.h when compiled for wasm32-wasip1!
        native_c = root / "pkg_header_abi_native.c"
        r_nat = run([exe, "-o", native_c, source], cwd=repo)
        if r_nat.returncode != 0:
            raise RuntimeError(f"native C emission failed:\n{r_nat.stdout}{r_nat.stderr}")
        r_bad = run([clang, "--target=wasm32-wasip1", "-fsyntax-only", *shim_flags, native_c], cwd=root)
        if r_bad.returncode == 0 or "Generate the C for WASI" not in r_bad.stderr:
            raise RuntimeError(f"expected native C to be rejected under wasm32-wasip1:\n{r_bad.stderr}")

        return True


if __name__ == "__main__":
    exe = Path(sys.argv[1]).resolve()
    clang_override = None
    if len(sys.argv) >= 4 and sys.argv[2] == "--clang":
        clang_override = sys.argv[3]
    ran_clang = check_wasi_header_abi(exe, Path("build/gen/manual"), clang_override=clang_override)
    print(f"wasi_header_abi ok (clang wasm32-wasip1={'yes' if ran_clang else 'no'})")
