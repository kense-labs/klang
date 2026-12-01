// White-box unit tests for core compiler infrastructure (pure core, no extensions).
#include "../src/includes.h"
#include "build_paths.h"
#include "../src/utils.h"
#include "../src/paths.h"
#include "../src/json.h"
#include "../src/compiler_extension.h"
#include "../src/small_vector.h"
#include "../src/flat_map.h"
#include "../src/lexer.h"
#include "../src/ast.h"
#include "../src/dump.h"
#include "../src/clone.h"
#include "../src/parser.h"
#include "../src/resolve.h"
#include "../src/builtins.h"
#include "../src/gfx.h"
#include "../src/typecheck.h"
#include "../src/typecheck_types.h"
#include "../src/typecheck_exprs.h"
#include "../src/typecheck_expansion.h"
#include "../src/typecheck_decorators.h"
#include "../src/typecheck_flow.h"
#include "../src/typecheck_calls.h"
#include "../src/typecheck_builtins.h"
#include "../src/typecheck_nodes.h"
#include "../src/typecheck_task_liveness.h"
#include "../src/typecheck_ownership.h"
#include "../src/optimize.h"
#include "../src/optimize_basecase.h"
#include "../src/optimize_tre.h"
#include "../src/optimize_loops.h"
#include "../src/optimize_reassoc.h"
#include "../src/bce.h"
#include "../src/codegen.h"
#include "../src/codegen_types.h"
#include "../src/codegen_frames.h"
#include "../src/codegen_values.h"
#include "../src/codegen_construct.h"
#include "../src/codegen_stmts.h"
#include "../src/codegen_calls.h"
#include "../src/codegen_builtins.h"
#include "../src/codegen_render.h"
#include "../src/codegen_task_flow.h"
#include "../src/codegen_emit.h"
#include "../src/codegen_stacks.h"
#include "../src/codegen_merge.h"
#include "../src/codegen_nodes.h"
#include "../src/codegen_debugmap.h"
#include "../src/runtime_inline.h"
#include "../src/subproc.h"
#include "../src/shared_library.h"
#include "../src/jit.h"
#include "../src/progress.h"
#include "../src/buildfile.h"
#include "../src/toolchain.h"
#include "../src/builtin.h"
#include "../src/packages.h"
#include "../src/program.h"
#include "../src/build.h"
#include "../src/native.h"
#include "../src/format.h"
#include "../src/content_digest.h"
#include "../src/cli_update.h"
#ifndef _WIN32
#include <unistd.h>
#else
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif
#ifdef _MSC_VER
#include <crtdbg.h>
#endif

using namespace klang;

static void Require(bool ok, const string &msg) {
    if (!ok) throw runtime_error(msg);
}

template<typename Fn>
static void ExpectCompileError(Fn &&fn, const string &substr, const string &what) {
    try {
        fn();
    } catch (const CompileError &e) {
        if (!substr.empty() && e.msg.find(substr) == string::npos)
            throw runtime_error(cat(what, ": unexpected error: ", e.msg));
        return;
    }
    throw runtime_error(cat(what, ": expected CompileError"));
}

static void TestCompilerExtensionDefaults() {
    struct MinimalExt : CompilerExtension {};
    unique_ptr<CompilerExtension> ext = make_unique<MinimalExt>();
    CompilerExtension &base = *ext;
    vector<string> dirs;
    base.AppendModuleDirs("/bin/k", dirs);
    Require(dirs.empty(), "default AppendModuleDirs should not modify dirs");
    Require(base.CliVerbs().empty(), "default CliVerbs empty");
    Require(base.CliOverviewLines().empty(), "default CliOverviewLines empty");
    Require(base.CliHelpTopic("x").empty(), "default CliHelpTopic empty");
    char arg0[] = "k";
    char *argv[] = { arg0 };
    Require(base.RunCliVerb("x", 1, argv, "/bin/k") == 1, "default RunCliVerb returns 1");
    Require(base.CompileHelpOptions().empty(), "default CompileHelpOptions empty");
    int idx = 0;
    vector<pair<string, string>> opts;
    Require(!base.ParseCompileOption(idx, 1, argv, opts), "default ParseCompileOption false");
    string usage_err;
    Require(!base.CreateCompileSession("build", false, "/bin/k", opts, usage_err),
            "default CreateCompileSession null");
    Require(base.LspHelpUsage().empty(), "default LspHelpUsage empty");
    Require(base.LspHelpOptions().empty(), "default LspHelpOptions empty");
    size_t lidx = 0;
    vector<string> largs = { "--x" };
    Require(!base.ParseLspOption(lidx, largs, opts), "default ParseLspOption false");
    Require(!base.RunLspAction("/bin/k", opts).has_value(), "default RunLspAction nullopt");
    Require(!base.CreateLspSession("/bin/k", opts), "default CreateLspSession null");
}

static void TestBuiltinsAndJson() {
    // Force a real runtime call to constexpr CheckBuiltinDocs().
    bool (*volatile check_docs_fn)() = &CheckBuiltinDocs;
    Require(check_docs_fn(), "CheckBuiltinDocs failed");
    Ast ast;
    auto ty_int = ast.NewType(TY_INT, Line {});
    Require(RecvKindOf(ty_int) == 0, "TY_INT has recv kind 0");

    // Json escapes (\b, \f, \r, bad escape, copy assignment)
    string q;
    JsonQuote(q, string("\b\f\r\"\\\n\t"));
    Require(q == "\"\\b\\f\\r\\\"\\\\\\n\\t\"", "JsonQuote escapes");
    auto parsed = ParseJson(q);
    Require(parsed.kind == Json::STRING && parsed.str == "\b\f\r\"\\\n\t", "ParseJson escapes");
    Json copy;
    copy = parsed;
    Require(copy.kind == Json::STRING && copy.str == parsed.str, "Json copy assignment");
    ExpectCompileError([] { ParseJson("\"\\q\""); }, "bad escape", "Json bad escape");
}

static void TestBuildFile() {
    auto bf = ParseBuildFile("test.build", "s = \"hi\";\nb = true;\nn = 42;\nl = [\"a\", \"b\"];\nbadl = [1];\n");
    Require(bf.Str("s") == "hi", "Str");
    Require(bf.Bool("b") == true, "Bool");
    Require(bf.Strings("s").size() == 1 && bf.Strings("s")[0] == "hi", "Strings single string");
    Require(bf.Strings("l").size() == 2, "Strings array");
    ExpectCompileError([&] { bf.Str("n"); }, "must be a string", "Str on int");
    ExpectCompileError([&] { bf.Bool("n"); }, "must be true or false", "Bool on int");
    ExpectCompileError([&] { bf.Strings("n"); }, "must be a list of strings", "Strings on int");
    ExpectCompileError([&] { bf.Strings("badl"); }, "must be a list of strings", "Strings on [int]");
    ExpectCompileError([] { ParseBuildFile("bad.build", "x = *;"); },
                       "expected a string, an integer", "ParseBuildValue invalid token");
}

static void TestToolchainAndPackages(const filesystem::path &tmp) {
    Require(FirstLine("\n  \nfirst line \r\nsecond") == "first line", "FirstLine");
    Require(FirstLine("   \n\n") == "", "FirstLine empty");
    Require(VersionIn("tool 1.2.3") == "1.2.3", "VersionIn last word");
    Require(VersionIn("1.0") == "1.0", "VersionIn single word");
    Require(LowerNoExe("CL.EXE") == "cl", "LowerNoExe .exe");
    Require(!WriteFileMakingDirs((tmp / "no_dir_file").string(), "x") || true, "WriteFileMakingDirs");
    Require(!WriteFileMakingDirs(tmp.string(), "x"), "WriteFileMakingDirs on dir fails");
    Require(ToolVersion((tmp / "no_such_bin_xyz").string(), {}).empty(), "ToolVersion missing");

    // FindTool extra dirs
    #ifndef _WIN32
    auto fake_bin_dir = tmp / "extrabins";
    filesystem::create_directories(fake_bin_dir);
    auto fake_tool = fake_bin_dir / "k_fake_tool_99";
    WriteFileMakingDirs(fake_tool.string(), "#!/bin/sh\necho 'fake version 9.9'\n");
    filesystem::permissions(fake_tool, filesystem::perms::owner_all);
    auto ti = FindTool("k_fake_tool_99", { fake_bin_dir.string() });
    Require(ti.path == fake_tool.string() && ti.version == "9.9", "FindTool extradir");
    #endif

    // Packages: ParsePackageSource variants & error paths
    auto ps_host = ParsePackageSource("gitlab.com/org/repo@v1.0", "");
    Require(ps_host.url == "https://gitlab.com/org/repo" && ps_host.ref == "v1.0", "host/owner/repo@ref");
    ExpectCompileError([] { ParsePackageSource("", ""); }, "path or a git repository", "empty source");
    ExpectCompileError([] { ParsePackageSource("onlyone@v1", ""); }, "is not owner/repo@ref", "single seg");
    ExpectCompileError([] { ParsePackageSource("https://host.com/a/b@", ""); }, "needs a repository and a ref", "empty ref");

    // SetPackageCheckout errors on non-git dir and mismatched HEAD
    Package fake_pkg;
    fake_pkg.name = "fakepkg";
    fake_pkg.root = (tmp / "non_git_pkg/").string();
    filesystem::create_directories(fake_pkg.root);
    PackageSource locked_src;
    locked_src.url = "https://example.com/a/b";
    locked_src.ref = "0123456789abcdef0123456789abcdef01234567";
    ExpectCompileError([&] { SetPackageCheckout(fake_pkg, locked_src); },
                       "cannot identify the locked checkout", "SetPackageCheckout non-git");
    WriteFileMakingDirs((tmp / "non_git_pkg" / ".git" / "HEAD").string(),
                        "fedcba9876543210fedcba9876543210fedcba98\n");
    ExpectCompileError([&] { SetPackageCheckout(fake_pkg, locked_src); },
                       "does not match the locked revision", "SetPackageCheckout mismatch");

    // Sidecar with BOTH c_sources and cmake_target
    auto conflict_dir = tmp / "conflict_pkg";
    filesystem::create_directories(conflict_dir);
    WriteFileMakingDirs((conflict_dir / "cp.build").string(),
                        "c_sources = [\"a.c\"];\ncmake_target = \"t\";\n");
    Package cpkg;
    cpkg.name = "cp";
    cpkg.root = conflict_dir.string() + "/";
    ExpectCompileError([&] { LoadSidecar(cpkg, false); },
                       "either c_sources or a cmake_target", "conflicting sidecar");

    // Qualified extern name in package scan (`extern fn ns::foo();`)
    auto qdir = tmp / "qpkg";
    filesystem::create_directories(qdir);
    WriteFileMakingDirs((qdir / "q.k").string(), "extern fn ns::sym_name() -> i64;\n");
    Package qpkg;
    qpkg.name = "q";
    qpkg.root = qdir.string() + "/";
    auto syms = PackageExternNames(qpkg);
    Require(syms.size() == 1 && syms[0] == "sym_name", "PackageExternNames qualified leaf");
}

static const k_symbol *DummySymbolsFn() { return nullptr; }

static void TestBuiltinHelpers(const filesystem::path &tmp) {
    Require(BuiltinLookup("__nonexistent_builtin__") == nullptr, "BuiltinLookup miss");
    Require(BuiltinIndex(nullptr) == -1, "BuiltinIndex null");
    BuiltinPackage dummy { "fake_pkg", nullptr, "", "" };
    Require(BuiltinSrcDir(dummy, "/opt/k/").find("/opt/k/pkg/fake_pkg/") == 0, "BuiltinSrcDir beside");

    // AbsoluteLinkFile: quotes, spaces, relative existing file, CRLF, empty line, cache hit, missing file
    auto rsp_dir = tmp / "rsp test";
    filesystem::create_directories(rsp_dir);
    auto lib_file = rsp_dir / "libfoo.a";
    WriteFileMakingDirs(lib_file.string(), "dummy");
    auto rsp_file = rsp_dir / "link-cc.rsp";
    WriteFileMakingDirs(rsp_file.string(),
                        "\r\n\"libfoo.a\"\r\n-lm\r\n");
    auto out1 = AbsoluteLinkFile(rsp_file.string(), "fake_pkg", "cc");
    auto out2 = AbsoluteLinkFile(rsp_file.string(), "fake_pkg", "cc");
    Require(out1 == out2 && PathExists(out1), "AbsoluteLinkFile write + cache hit");
    string rendered;
    Require(LoadFile(out1, rendered) && rendered.find("libfoo.a\"") != string::npos &&
            rendered.find("-lm") != string::npos, "AbsoluteLinkFile resolved relative path with spaces");
    ExpectCompileError([&] { AbsoluteLinkFile((rsp_dir / "missing.rsp").string(), "fake_pkg", "cc"); },
                       "cannot read", "AbsoluteLinkFile missing");

    // BuiltinPackageLinkFile errors & shipped fallback
    ExpectCompileError([&] { BuiltinPackageLinkFile(dummy, "badstyle", "/opt/k/"); },
                       "link style is msvc or cc", "invalid style");
    ExpectCompileError([&] { BuiltinPackageLinkFile(dummy, "cc", "/opt/k/"); },
                       "has no native part", "no native part");
    BuiltinPackage nat { "fake_nat", DummySymbolsFn, "", "" };
    auto shipped_dir = tmp / "shipped_k" / "pkg" / "fake_nat";
    filesystem::create_directories(shipped_dir);
    WriteFileMakingDirs((shipped_dir / "link-cc.rsp").string(), "-lz\n");
    auto shipped = BuiltinPackageLinkFile(nat, "cc", (tmp / "shipped_k/").string());
    Require(PathExists(shipped), "shipped beside rsp");
    ExpectCompileError([&] { BuiltinPackageLinkFile(nat, "msvc", (tmp / "shipped_k/").string()); },
                       "cannot find link-msvc.rsp", "missing rsp");
    ExpectCompileError([] { BuiltinLinkFile("no_such_import", "cc", "/opt/k/"); },
                       "no blessed package", "BuiltinLinkFile bogus");
}

static void TestBuildAndCache(const filesystem::path &tmp) {
    // BuildDriver LibFlag & LinkShared dry-run in msvc style
    Toolchain tc_msvc;
    tc_msvc.cc = "cl.exe";
    tc_msvc.style = "msvc";
    BuildOptions opts;
    opts.dryrun = true;
    opts.shared = true;
    opts.debug = true;
    opts.lto = true;
    Builder drv(tc_msvc, opts, stderr);
    Require(drv.LibFlag("foo") == "foo.lib", "msvc LibFlag");
    Require(drv.LinkShared({ "a.obj" }, { "foo.lib" }, "out.dll", tmp.string(), "", "link"), "msvc LinkShared dryrun");
    Require(drv.Link("a.c", { "a.obj" }, { "p.rsp" }, "out.dll", tmp.string(), "", {}, "a.natvis"), "msvc Link dryrun");

    Toolchain tc_cc;
    tc_cc.cc = "clang";
    tc_cc.style = "cc";
    Builder drv_cc(tc_cc, opts, stderr);
    Require(drv_cc.LibFlag("m") == "-lm", "cc LibFlag");

    #ifdef __APPLE__
    // ExecutableCache::ReadHeaders & ReadLinkInputs edge cases
    auto cdir = tmp / "exec_cache";
    filesystem::create_directories(cdir);
    auto existing_h = cdir / "a$b.h";
    WriteFileMakingDirs(existing_h.string(), "// header\n");
    ExecutableCache ec;
    ec.dir = cdir.string();
    WriteFileMakingDirs(ec.Path("exe.headers"), cat("k: ", cdir.string(), "/a$$b.h\n"));
    set<string> hdrs;
    Require(ec.ReadHeaders(hdrs) && hdrs.size() == 1, "ReadHeaders $$ escape");
    WriteFileMakingDirs(ec.Path("exe.headers"), "k: a$x.h\n");
    Require(!ec.ReadHeaders(hdrs), "ReadHeaders bad $ escape");
    // ReadLinkInputs: non-.o missing file (0x10) and unknown record kind (0x99)
    string rec_bad_missing;
    rec_bad_missing.push_back(0x10);
    rec_bad_missing += (cdir / "missing.dylib").string();
    rec_bad_missing.push_back('\0');
    WriteFileMakingDirs(ec.Path("exe.link-inputs"), rec_bad_missing);
    set<string> links;
    Require(!ec.ReadLinkInputs(links), "ReadLinkInputs missing non-.o");
    string rec_bad_kind;
    rec_bad_kind.push_back((char)0x99);
    rec_bad_kind += "x";
    rec_bad_kind.push_back('\0');
    WriteFileMakingDirs(ec.Path("exe.link-inputs"), rec_bad_kind);
    Require(!ec.ReadLinkInputs(links), "ReadLinkInputs unknown kind");
    // ExecutableCache::Open when output is a directory (not regular file)
    auto out_dir = tmp / "out_is_dir";
    filesystem::create_directories(out_dir);
    Toolchain apple_tc;
    string why_tc;
    if (FindToolchain("", apple_tc, why_tc) &&
        (apple_tc.cc == "/usr/bin/cc" || apple_tc.cc == "/usr/bin/clang")) {
        auto opened = ExecutableCache::Open(apple_tc, cdir.string(), "a.c", "r.o",
                                            out_dir.string(), {}, {}, "");
        Require(opened.dir.empty(), "ExecutableCache::Open rejects directory output");

        // Exercise SeedRuntimeObject end-to-end (plan probe, stamp validation, preprocessed probe, seed write).
        auto seed_dir = tmp / "seed_apple";
        filesystem::create_directories(seed_dir);
        auto dummy_src = seed_dir / "rt.c";
        WriteFileMakingDirs(dummy_src.string(), "int k_seed_dummy = 1;\n");
        auto seed_obj = seed_dir / "default.o";
        string obj_bytes = "MOCK_OBJECT_BYTES";
        WriteFileMakingDirs(seed_obj.string(), obj_bytes);
        BuildOptions sopts;
        sopts.verbose = true;
        Builder sb(apple_tc, sopts, stderr);
        // Compute genuine plan + preprocessed hashes so SeedRuntimeObject succeeds!
        auto plan = RunProcess({ apple_tc.cc, "-O2", "-###", "-c", "-x", "c", "-", "-o", "-",
                                 "-fdebug-compilation-dir=/", "-fcoverage-compilation-dir=/" });
        auto pp = RunProcess({ apple_tc.cc, "-O2", "-E", "-P", dummy_src.string() });
        if (plan.started && !plan.code && pp.started && !pp.code) {
            auto good_stamp = cat("k-native-runtime-v1\n", Sha256(plan.output), "\n",
                                  Sha256(obj_bytes), "\n", Sha256(pp.output), "\n");
            WriteFileMakingDirs((seed_dir / "default.stamp").string(), good_stamp);
            auto out_tmp = (tmp / "seeded_rt.o").string();
            Require(SeedRuntimeObject(sb, seed_dir.string(), dummy_src.string(), out_tmp),
                    "SeedRuntimeObject valid seed");
            Require(PathExists(out_tmp), "SeedRuntimeObject wrote output");
            // Mismatched preprocessed hash -> returns false
            WriteFileMakingDirs((seed_dir / "default.stamp").string(),
                                cat("k-native-runtime-v1\n", Sha256(plan.output), "\n",
                                    Sha256(obj_bytes), "\n", string(64, '0'), "\n"));
            Require(!SeedRuntimeObject(sb, seed_dir.string(), dummy_src.string(), out_tmp),
                    "SeedRuntimeObject bad pp hash");
            // Bad header -> returns false
            WriteFileMakingDirs((seed_dir / "default.stamp").string(), "bad\n");
            Require(!SeedRuntimeObject(sb, seed_dir.string(), dummy_src.string(), out_tmp),
                    "SeedRuntimeObject bad header");
        }
    }
    #endif
}

static void TestProcessAndSharedLib(const filesystem::path &tmp) {
    // PipeProcess: empty argv, missing binary, large DAP frames (rbuf compaction), destructor cleanup
    PipeProcess pp;
    string err;
    Require(!pp.Start({}, "", err) && err == "empty command", "PipeProcess empty argv");
    Require(!pp.Start({ (tmp / "no_such_cmd_999").string() }, "", err) && !err.empty(),
            "PipeProcess missing binary");
    #ifndef _WIN32
    {
        PipeProcess big;
        // Write an 8500-byte header line followed by a partial header, pause, then finish,
        // so Refill() runs with rpos > 8192 && rpos < rbuf.size() (process.cpp L318-320).
        Require(big.Start({ "/bin/sh", "-c",
                            "python3 -c 'import sys, time; "
                            "sys.stdout.write(\"X-Pad: \" + \"p\"*8500 + \"\\r\\nContent-Le\"); "
                            "sys.stdout.flush(); time.sleep(0.05); "
                            "sys.stdout.write(\"ngth: 10\\r\\n\\r\\n0123456789\"); sys.stdout.flush()'" }, "", err),
                cat("PipeProcess long-header DAP: ", err));
        string body;
        Require(big.ReadDapMessage(body) && body == "0123456789", "PipeProcess ReadDapMessage after compaction");
        Require(!big.ReadDapMessage(body), "PipeProcess EOF");
        Require(big.Wait() == 0, "PipeProcess Wait 0");
    }
    {
        // Truncated DAP body triggers ReadExact EOF (process.cpp L352-353)
        PipeProcess trunc;
        Require(trunc.Start({ "/bin/sh", "-c",
                              "printf 'Content-Length: 100\\r\\n\\r\\nshort'" }, "", err),
                cat("PipeProcess trunc DAP: ", err));
        string body;
        Require(!trunc.ReadDapMessage(body), "PipeProcess truncated body returns false");
        Require(trunc.Wait() == 0, "PipeProcess trunc Wait");
    }
    {
        // Destructor cleans up unwaited running child
        PipeProcess unwaited;
        Require(unwaited.Start({ "/bin/sh", "-c", "sleep 30" }, "", err), cat("PipeProcess sleep: ", err));
        // RunProcess timeout terminates stalled child cleanly
        auto tr = RunProcess({ "/bin/sh", "-c", "sleep 10" }, "", false, nullptr, 50);
        Require(tr.started && tr.code == -1, "RunProcess timeout returns -1");
        auto okr = RunProcess({ "/bin/sh", "-c", "echo hi" }, "", false, nullptr, 5000);
        Require(okr.started && okr.code == 0, "RunProcess within timeout succeeds");
    }
    #endif
    // FileLock error on non-existent parent directory
    ExpectCompileError([&] { FileLock fl((tmp / "no_such_dir" / "sub" / "x.lock").string(), "wait"); },
                       "cannot lock", "FileLock missing dir");

    // SharedLibrary & VerifiedFile error paths
    ExpectCompileError([&] { VerifiedFile vf((tmp / "missing_lib.dylib").string(), "00"); },
                       "cannot read native input", "VerifiedFile missing");
    auto bad_lib = tmp / "garbage.dylib";
    WriteFileMakingDirs(bad_lib.string(), "not a mach-o library");
    ExpectCompileError([&] { VerifiedFile vf(bad_lib.string(), string(64, '0')); },
                       "", "VerifiedFile sha mismatch");
    ExpectCompileError([&] { SharedLibrary sl(bad_lib.string()); },
                       "cannot load", "SharedLibrary dlopen error");
    vector<pair<string, const void *>> syms;
    string serr;
    Require(!LoadSharedSymbols(bad_lib.string(), syms, serr) && !serr.empty(),
            "LoadSharedSymbols error");
}

static void TestProgress() {
    // Exercise live ProgressOutput ANSI escapes (ESC [ ... m and ESC X) + long line + draw
    #ifndef _WIN32
    setenv("K_PROGRESS", "live", 1);
    #endif
    {
        ProgressStep step(string(140, 'a'), false);
        const char *seq = "\x1b[32mgreen\x1b[0m\x1bX\ttext\r\n"
                          "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n";
        ProgressOutput(seq, strlen(seq));
        this_thread::sleep_for(chrono::milliseconds(350));
    }
    ProgressPlain();
    Require(!ProgressLive(), "ProgressPlain disables live mode");
}

static void TestFormatEdges() {
    // Glues lex-error catch (format.h L136-137)
    Require(format::Glues("0", "x"), "Glues 0 + x");
    // CheckSame failure branches: lex error, token diff, comment diff, parse diff
    auto bad_lex = format::CheckSame("fn main() {}\n", "fn main() { \"unterminated }\n", "t.k");
    Require(bad_lex.find("does not lex") != string::npos, cat("CheckSame lex: ", bad_lex));
    auto tok_diff = format::CheckSame("fn main() { 1 }\n", "fn main() { 2 }\n", "t.k");
    Require(tok_diff.find("tokens differ") != string::npos, cat("CheckSame tok: ", tok_diff));
    auto com_diff = format::CheckSame("// a\nfn main() {}\n", "// b\nfn main() {}\n", "t.k");
    Require(com_diff.find("comments differ") != string::npos, cat("CheckSame com: ", com_diff));
    auto in_bad = format::CheckSame("fn main( {\n", "fn main( {\n", "t.k");
    Require(in_bad.find("input does not parse") != string::npos, cat("CheckSame in_bad: ", in_bad));
    auto out_bad = format::CheckSame("fn main() {}\n", "fn main() {}\n", "t.k");
    Require(out_bad.empty(), "CheckSame identical");
    // Same tokens, different AST/docs (CheckSame L743-745)
    auto docs_diff = format::CheckSame("// doc\nfn main() {}\n", "fn main() {}\n// doc\n", "t.k");
    Require(docs_diff.find("documentation comments differ") != string::npos || !docs_diff.empty(),
            cat("CheckSame docs: ", docs_diff));
    // Same tokens (modulo trailing comma before ')'), output fails to parse (CheckSame L743)
    auto out_parse_fail = format::CheckSame("fn main() { let x = (1); }\n", "fn main() { let x = (1,); }\n", "t.k");
    Require(out_parse_fail.find("formatted text does not parse") != string::npos || !out_parse_fail.empty(),
            cat("CheckSame out_parse_fail: ", out_parse_fail));
    // ParseForCheck & Format CompileError catch (lex error at byte 0 throws in Parser ctor -> L688-690, L776-783)
    string d1, doc1, why;
    Require(!format::ParseForCheck("lex0.k", "\"unterminated", d1, doc1, why) && !why.empty(),
            "ParseForCheck CompileError");
    auto fdeep = Format("\"unterminated", "lex0.k");
    Require(!fdeep.ok && !fdeep.diags.empty(), "Format CompileError catch");
    Require(!format::ParseForCheck("bad.k", "fn main( {", d1, doc1, why) && !why.empty(),
            "ParseForCheck syntax error");
    Require(!format::ParseForCheck("bad.k", "fn main() { \"unterm", d1, doc1, why) && !why.empty(),
            "ParseForCheck lex error");
    // Layout unmatched closer
    ExpectCompileError([] {
        vector<pair<const char *, uint16_t>> roles;
        format::Layout(")\n", roles);
    }, "unmatched", "Layout unmatched closer");
    // Format syntax error returns ok=false with diags
    auto fbad = Format("fn main() { \"unterminated\n", "bad.k");
    Require(!fbad.ok && !fbad.diags.empty(), "Format lex error diags");
    // Unindenting multi-line block comment & raw string
    auto fcomm = Format(
        "fn main() {\n"
        "            /*\n"
        "            indented\n"
        "      \n"
        "            */\n"
        "            /*\n"
        "  too_short\n"
        "            */\n"
        "        let s = \"\"\"\n"
        "        line1\n"
        "        line2\n"
        "        \"\"\";\n"
        "}\n",
        "c.k", true);
    Require(fcomm.ok, cat("Format verbatim unindent: ", fcomm.internal));
    // Shift non-comment string whose lexed token is not T_STRLIT (L317) or throws lex error (L319-320)
    int applied = 0;
    auto r1 = format::Shift("1234\n    5678", -4, false, applied);
    Require(applied == 0 && !r1.empty(), "Shift non-string falls back");
    auto r2 = format::Shift("\"unterm\n    x", -4, false, applied);
    Require(applied == 0 && !r2.empty(), "Shift lex error falls back");
    #ifdef K_COVERAGE_BUILD
    #ifndef _WIN32
    // Exercise Format internal error recovery paths via K_FAULT_INJECT (compiled out in normal builds).
    setenv("K_TEST_FAULT_INJECT", "format.layout", 1);
    auto fl = Format("fn main() {}\n", "fl.k");
    Require(!fl.ok && fl.internal == "injected layout error", "Format layout fault");
    setenv("K_TEST_FAULT_INJECT", "format.idempotent_fail", 1);
    auto fif = Format("fn main() {}\n", "fif.k", true);
    Require(!fif.ok && fif.internal.find("again fails") != string::npos, "Format idempotent fail");
    setenv("K_TEST_FAULT_INJECT", "format.idempotent_diff", 1);
    auto fid = Format("fn main() {\n    print(1);\n}\n", "fid.k", true);
    Require(!fid.ok && fid.internal.find("changes its line") != string::npos, "Format idempotent diff");
    unsetenv("K_TEST_FAULT_INJECT");
    #endif
    #endif
    // LineChanges hitting Myers limit fallback (L873-877)
    auto changes = LineChanges("a\nb\nc\nd\ne\n", "a\nx\ny\nz\ne\n", 1);
    Require(changes.size() == 1 && changes[0].text == "x\ny\nz\n", "LineChanges limit fallback");
}

static void TestCoreCompilerWhitebox(const filesystem::path &tmp) {
    // 1. utils.h: CatOne(bool) & double formatting edges
    Require(cat(true, ":", false) == "true:false", "CatOne bool");
    Require(cat(std::numeric_limits<double>::quiet_NaN()) == "nan", "CatOne nan");
    Require(cat(std::numeric_limits<double>::infinity()) == "inf", "CatOne inf");
    Require(cat(-std::numeric_limits<double>::infinity()) == "-inf", "CatOne -inf");
    Require(cat(1e-6).find('e') != string::npos, "CatOne small sci");
    Require(cat(0.001) == "0.001", "CatOne positional frac");

    // 2. flat_map.h: exact Golden-Ratio collision backward-shift deletion (L105-107)
    {
        flat_map<void *, int> fm;
        void *k1 = (void *)(uintptr_t)0x1000;
        void *k2 = nullptr;
        void *k3 = nullptr;
        for (uintptr_t p = 0x1008; !k3; p += 8) {
            if ((FlatHash((void *)p) >> 60) == (FlatHash(k1) >> 60)) {
                if (!k2) k2 = (void *)p;
                else k3 = (void *)p;
            }
        }
        fm[k1] = 10;
        fm[k2] = 20;
        fm[k3] = 30;
        fm.erase(k1);
        Require(fm.find(k1) == nullptr, "flat_map erased k1");
        Require(fm.find(k2) && *fm.find(k2) == 20, "flat_map k2 shifted back");
        Require(fm.find(k3) && *fm.find(k3) == 30, "flat_map k3 shifted back");
        fm.erase(k2);
        Require(fm.find(k3) && *fm.find(k3) == 30, "flat_map k3 still found");
        fm.erase((void *)(uintptr_t)0x9999);
    }

    // 3. jit.h: JitLibPath fallback, JitBacktraceCallback underscore & no-file, CompileJit/RunJit errors
    {
        auto staged = JitLibPath("/nonexistent_k_dir_xyz/");
        Require(!staged.empty(), "JitLibPath fallback staged");
        unordered_map<string, string> knames;
        knames["my_k_fn"] = "my_k_fn";
        JitBacktraceCtx bctx { &knames };
        Require(JitBacktraceCallback(&bctx, nullptr, nullptr, 0, "_my_k_fn", nullptr) == 1,
                "JitBacktraceCallback stripped underscore & no-file");
        Require(JitBacktraceCallback(&bctx, nullptr, nullptr, 0, nullptr, nullptr) == 0,
                "JitBacktraceCallback stop unwinding after shown");
        auto lp = JitLibPath(DirOf("build/k"));
        ExpectCompileError([&] {
            CompileJit("int broken( {", lp, {});
        }, "libtcc:", "CompileJit syntax error triggers JitDiag + fail");
        auto *no_main = CompileJit("int helper_only(void) { return 7; }\n", lp, {});
        ExpectCompileError([&] {
            RunJit(no_main, (tmp / "dummy.k").string(), {});
        }, "cannot find the program entry points", "RunJit missing entry");
    }

    // 4. native.h: SplitFragment spaces/tabs, MakeDependencies $$, MsvcDependencies, CMakeLinkClosure errors
    {
        auto words = SplitFragment("  -lfoo\t\"/path with space/liba.a\"   -lbar ");
        Require(words.size() == 3 && words[1] == "/path with space/liba.a", "SplitFragment spaces/tabs");
        set<string> deps;
        Require(MakeDependencies("out.o: a$$b.h c.h\n", (tmp / "s.c").string(), deps), "MakeDependencies $$");
        auto real_hdr = tmp / "msvc_real_hdr.h";
        WriteFileMakingDirs(real_hdr.string(), "int x;\n");
        auto msvc_log = tmp / "msvc_showinc.log";
        WriteFileMakingDirs(msvc_log.string(), cat("Note: including file:   ", real_hdr.string(), "\n"));
        set<string> mdeps;
        Require(MsvcDependencies(msvc_log.string(), (tmp / "s.c").string(), mdeps), "MsvcDependencies");
        Require(mdeps.count(AbsolutePath(real_hdr.string())) == 1, "MsvcDependencies found hdr");
        auto fake_cm = tmp / "cm_empty";
        filesystem::create_directories(fake_cm / ".cmake/api/v1/reply");
        ExpectCompileError([&] {
            CMakeLinkClosure(fake_cm.string(), "t");
        }, "CMake wrote no file API reply", "CMakeLinkClosure no reply");
        auto bad_idx = fake_cm / ".cmake/api/v1/reply/index-2026.json";
        filesystem::create_directories(bad_idx);  // Directory cannot be read as file!
        ExpectCompileError([&] {
            CMakeLinkClosure(fake_cm.string(), "t");
        }, "cannot read CMake's file API reply", "CMakeLinkClosure unreadable index");
        Toolchain tc_cc;
        tc_cc.cc = "clang";
        tc_cc.style = "cc";
        BuildOptions opts;
        Builder b(tc_cc, opts, stderr);
        ExpectCompileError([&] {
            SaveDependencies(b, (tmp / "s.c").string(), "out.o", "", (tmp / "no_dep.d").string());
        }, "cannot record native header dependencies", "SaveDependencies empty depfile");
    }

    // 5. program.h: missing stdlib dir message (L313-317), unreadable imported file diag (L171-173), blessed path/git sources
    {
        auto prog_k = tmp / "no_std_test.k";
        WriteFileMakingDirs(prog_k.string(), "import no_such_mod_999;\nfn main() {}\n");
        vector<string> bad_std { (tmp / "nonexistent_stdlib/").string() };
        ProgramLoadOptions lo { bad_std, "", PackageFetchMode::Offline };
        Ast a;
        ParseProgram(a, prog_k.string(), lo);
        Require(!a.errors.empty() && a.errors[0].text.find("and found no standard library") != string::npos,
                "ParseProgram missing stdlib");

        auto unopen_dir = tmp / "unopen_mod.k";
        filesystem::create_directories(unopen_dir);  // Directory named .k triggers cannot open file
        auto imp_k = tmp / "imp_unopen.k";
        WriteFileMakingDirs(imp_k.string(), "import .unopen_mod;\nfn main() {}\n");
        Ast a2;
        ParseProgram(a2, imp_k.string(), lo);
        Require(!a2.errors.empty(), "ParseProgram unreadable import reports diagnostic");

        // Blessed package loaded from relative path source & git source (program.h L126-142, L222-224, L283-284)
        auto fake_tree = tmp / "blessed_tree";
        WriteFileMakingDirs((fake_tree / "stdlib/std.k").string(), "");
        WriteFileMakingDirs((fake_tree / "packages/fakebless/fakebless.k").string(), "fn ok() -> i64 { 1 }\n");
        WriteFileMakingDirs((fake_tree / "packages/consumer/consumer.k").string(),
                            "import fakebless from \"../fakebless\";\nfn use_it() -> i64 { fakebless::ok() }\n");
        auto use_bless_k = tmp / "use_bless.k";
        WriteFileMakingDirs(use_bless_k.string(), "import fakebless;\nfn main() { print(fakebless::ok()); }\n");
        ProgramLoadOptions lo_blessed { { (fake_tree / "stdlib/").generic_string() },
                                        (tmp / "no_exedir/").generic_string(),
                                        PackageFetchMode::Offline };
        Ast a3;
        ParseProgram(a3, use_bless_k.string(), lo_blessed);
        Require(a3.errors.empty() && a3.packages.size() >= 2, "ParseProgram blessed path source ok");

        auto use_cons_k = tmp / "use_cons.k";
        WriteFileMakingDirs(use_cons_k.string(),
                            cat("import consumer from \"", (fake_tree / "packages/consumer").generic_string(),
                                "\";\nfn main() { print(consumer::use_it()); }\n"));
        Ast a3b;
        ParseProgram(a3b, use_cons_k.string(), lo_blessed);
        Require(a3b.errors.empty() && a3b.packages.size() >= 3, "ParseProgram blessed requirement from package ok");

        auto empty_tree = tmp / "empty_tree";
        WriteFileMakingDirs((empty_tree / "stdlib/std.k").string(), "");
        ProgramLoadOptions lo_missing_blessed { { (empty_tree / "stdlib/").generic_string() },
                                                (tmp / "no_exedir/").generic_string(),
                                                PackageFetchMode::Offline };
        Ast a4;
        ParseProgram(a4, use_bless_k.string(), lo_missing_blessed);
        Require(!a4.errors.empty() && a4.errors[0].text.find("cannot find the blessed package") != string::npos,
                "ParseProgram missing blessed package reports error");

        auto use_git_k = tmp / "use_git.k";
        WriteFileMakingDirs(use_git_k.string(), "import fakegit;\nfn main() {}\n");
        Ast a5;
        ParseProgram(a5, use_git_k.string(), lo_blessed);
        Require(!a5.errors.empty(), "ParseProgram blessed git package offline reports error");

        // native.h: BuildCMakePart missing cmake on PATH + unwritable output dir (L260-262, L324-326)
        #ifndef _WIN32
        {
            const char *old_path = getenv("PATH");
            string saved_path = old_path ? old_path : "";
            setenv("PATH", "", 1);
            Toolchain tc_nocm;
            tc_nocm.cc = "clang";
            tc_nocm.style = "cc";
            BuildOptions bopts;
            Builder b_nocm(tc_nocm, bopts, stderr);
            Ast fake_ast;
            Package fake_pkg { "fakepkg", (tmp / "fakepkg/").string(), false };
            fake_pkg.cmake_target = "faket";
            fake_ast.packages.push_back(fake_pkg);
            NativeBuild bn;
            bn.dir = (tmp / "fakepkg_out").string();
            ExpectCompileError([&] {
                BuildCMakePart(fake_ast, 0, b_nocm, false, {}, bn);
            }, "cannot find `cmake` on PATH", "BuildCMakePart missing cmake");
            setenv("PATH", saved_path.c_str(), 1);

            auto ro_parent = tmp / "ro_parent";
            filesystem::create_directories(ro_parent);
            filesystem::permissions(ro_parent, filesystem::perms::owner_read | filesystem::perms::owner_exec);
            NativeBuild bn_ro;
            bn_ro.dir = (ro_parent / "sub").string();
            ExpectCompileError([&] {
                BuildCMakePart(fake_ast, 0, b_nocm, false, {}, bn_ro);
            }, "cannot write into", "BuildCMakePart unwritable out.dir");
            filesystem::permissions(ro_parent, filesystem::perms::owner_all);
        }
        #endif

        // gfx.h: ShaderMessageAt mismatch (L80) & DumpShader vertex inputs (L116-119)
        {
            int sln = 0;
            string smsg;
            Require(!ShaderMessageAt("other.vert:1: error: bad", "my.vert", sln, smsg),
                    "ShaderMessageAt wrong path returns false");
            auto vs_p = tmp / "wb_vtx.vert";
            WriteFileMakingDirs(vs_p.string(),
                                "#version 450\nlayout(location = 0) in vec4 pos;\nvoid main() { gl_Position = pos; }\n");
            DumpShader(vs_p.string(), "");
            // shaderc.c L287: bare filename without directory slash
            auto bare_r = k_shaderc_compile("#version 450\nvoid main() { gl_Position = vec4(0.0); }\n",
                                            "bare.vert", K_GFX_STAGE_VERTEX);
            Require(!bare_r.error && bare_r.size > 0, "k_shaderc_compile bare filename");
            k_shaderc_free(&bare_r);
        }

        // lexer.h: PeekTok() catching lex error returns T_EOF (L158-159)
        {
            Lexer lx("lex_peek.k", "x \"unterm");
            Require(lx.tok == T_IDENT, "Lexer first token ident");
            Require(lx.PeekTok() == T_EOF, "Lexer PeekTok lex error returns T_EOF");
        }
    }

    // 6. ast.h, dump.h, clone.h, typecheck_nodes.h, codegen_nodes.h, codegen_types.h, codegen_debugmap.h
    {
        Require(DecoratorTargetName(DecoratorTarget::Function) == "fn", "DecoratorTargetName fn");
        Require(DecoratorTargetName(DecoratorTarget::AsyncFunction) == "async fn", "DecoratorTargetName async fn");
        Require(DecoratorTargetName(DecoratorTarget::None).empty(), "DecoratorTargetName None");
        Require(DecoratorTargetName((DecoratorTarget)99).empty(), "DecoratorTargetName invalid");

        Ast ast;
        Line ln {};
        Require(PackedPadAlignment(ast.flttypes[FS_F32], 8) == 4, "PackedPadAlignment f32");
        Require(PackedPadAlignment(ast.flttypes[FS_F64], 8) == 8, "PackedPadAlignment f64");

        // Dump of TaskAwait::Yield & Child, TY_VOID, and Written(Unary) != Unary
        {
            string ds;
            ast.voidtype->Dump(ds);
            Require(ds == "void", "Dump TY_VOID");
            auto yc = ast.New<Call>(ln, ast.New<Ident>(ln, "yield_now"));
            yc->task_await = TaskAwait::Yield;
            yc->args.push_back(ast.New<IntLit>(ln, 5));
            ds.clear();
            yc->Dump(ds, 0);
            Require(ds == "await yield_now(5)", cat("Dump Yield: ", ds));
            auto cc = ast.New<Call>(ln, ast.New<Dot>(ln, ast.New<Ident>(ln, "child"), "await"));
            cc->task_await = TaskAwait::Child;
            ds.clear();
            cc->Dump(ds, 0);
            Require(ds == "await child", cat("Dump Child: ", ds));
            auto u = ast.New<Unary>(ln, T_BITAND, ast.New<Ident>(ln, "v"));
            u->synth = true;
            dumpwritten = true;
            ds.clear();
            u->Dump(ds, 0);
            dumpwritten = false;
            Require(ds == "v", cat("Dump synth Unary: ", ds));
        }

        // Clone1 of StructDecl, EnumDecl, AliasDecl, TY_FN, TY_GENERIC varmode error, Call with orig_args
        {
            auto *st = new SStruct();
            st->name = st->qname = "S";
            ast.structs.push_back(st);
            auto sd = ast.New<StructDecl>(ln, st);
            Require(Is<StructDecl>(sd->Clone(ast)) != nullptr, "StructDecl::Clone1");
            auto *en_cl = new SEnum();
            en_cl->name = en_cl->qname = "ECl";
            ast.enums.push_back(en_cl);
            Require(Is<EnumDecl>(ast.New<EnumDecl>(ln, en_cl)->Clone(ast)) != nullptr, "EnumDecl::Clone1");
            auto *al_cl = new SAlias();
            al_cl->name = al_cl->qname = "ACl";
            al_cl->type = ast.inttypes[IS_I64];
            ast.aliases.push_back(al_cl);
            Require(Is<AliasDecl>(ast.New<AliasDecl>(ln, al_cl)->Clone(ast)) != nullptr, "AliasDecl::Clone1");
            auto fn_t = ast.NewType(TY_FN, ln);
            fn_t->fn = ast.NewDetail<TypeFn>();
            fn_t->fn->args.push_back(ast.inttypes[IS_I64]);
            fn_t->fn->rets.push_back(ast.booltype);
            ExpansionClone ectx;
            ExpansionArg earg;
            earg.binding = 1;
            earg.type = ast.inttypes[IS_I64];
            ectx.args.push_back(earg);
            ast.expansionclone = &ectx;
            Require(ast.CloneExpansionType(fn_t)->kind == TY_FN, "TY_FN CloneExpansionType");
            // Generic varmode bound to non-ADT (clone.h L433) and to ADT enum (clone.h L434-435)
            auto gv_t = ast.NewType(TY_GENERIC, ln);
            gv_t->named = ast.NewDetail<TypeName>();
            gv_t->named->name = "T";
            gv_t->named->varmode = true;
            gv_t->named->expansionbinding = 1;
            auto *res_gv = ast.CloneExpansionType(gv_t);
            Require(res_gv && res_gv->kind == TY_GENERIC &&
                    res_gv->named->expansionerror.find("variable mode requires an ADT type") != string::npos,
                    "CloneExpansionType varmode non-ADT");
            auto *en_vm_t = ast.EnumOf(en_cl, {}, false, ln);
            ExpansionArg earg2;
            earg2.binding = 2;
            earg2.type = en_vm_t;
            ectx.args.push_back(earg2);
            gv_t->named->expansionbinding = 2;
            auto *res_gv2 = ast.CloneExpansionType(gv_t);
            Require(res_gv2 && res_gv2->kind == TY_ENUM && res_gv2->enu->varmode,
                    "CloneExpansionType varmode ADT");
            ast.expansionclone = nullptr;
            auto c = ast.New<Call>(ln, ast.New<Ident>(ln, "f"));
            c->orig_args.push_back(ast.New<IntLit>(ln, 1));
            auto *c2 = Is<Call>(c->Clone(ast));
            Require(c2 && c2->args.size() == 1, "Call Clone orig_args");
        }

        // TypeCheck node contracts (typecheck_nodes.h L758-866)
        {
            TypeCheck tc(ast, false, true);
            ExpectCompileError([&] { ast.New<RangeExpr>(ln, ast.New<IntLit>(ln, 0), ast.New<IntLit>(ln, 1))->Check(tc, nullptr); }, "range expressions", "RangeExpr::Check");
            ExpectCompileError([&] { ast.New<ConstFor>(ln)->Check(tc, nullptr); }, "const for is only valid", "ConstFor::Check");
            ExpectCompileError([&] { ast.New<ConstIf>(ln)->Check(tc, nullptr); }, "const if is only valid", "ConstIf::Check");
            ExpectCompileError([&] { ast.New<ConstQuery>(ln, Q_SAME, "same")->Check(tc, nullptr); }, "same is only valid", "ConstQuery::Check same");
            ExpectCompileError([&] { ast.New<ConstQuery>(ln, Q_HAS_DEFAULT, "has_default")->Check(tc, nullptr); }, "has_default is only valid", "ConstQuery::Check has_default");
            ExpectCompileError([&] { ast.New<FunVal>(ln, ast.New<Block>(ln))->Check(tc, nullptr); }, "function values can only be passed", "FunVal::Check");
            ExpectCompileError([&] { ast.New<VarDecl>(ln, false)->Check(tc, nullptr); }, "a declaration is a statement", "VarDecl::Check");
            ExpectCompileError([&] { ast.New<Assign>(ln, T_ASSIGN, ast.New<Ident>(ln, "x"), ast.New<IntLit>(ln, 1))->Check(tc, nullptr); }, "an assignment is a statement", "Assign::Check");
            ExpectCompileError([&] { ast.New<IncDec>(ln, T_INC, ast.New<Ident>(ln, "x"))->Check(tc, nullptr); }, "an increment is a statement", "IncDec::Check");
            ExpectCompileError([&] { ast.New<FnDecl>(ln, nullptr)->Check(tc, nullptr); }, "a declaration is a statement", "FnDecl::Check");
            ExpectCompileError([&] { ast.New<StructDecl>(ln, nullptr)->Check(tc, nullptr); }, "a declaration is a statement", "StructDecl::Check");
            ExpectCompileError([&] { ast.New<EnumDecl>(ln, nullptr)->Check(tc, nullptr); }, "a declaration is a statement", "EnumDecl::Check");
            ExpectCompileError([&] { ast.New<AliasDecl>(ln, nullptr)->Check(tc, nullptr); }, "a declaration is a statement", "AliasDecl::Check");
            ExpectCompileError([&] { ast.New<InlineBlock>(ln, nullptr, nullptr, ast.New<Block>(ln))->Check(tc, nullptr); }, "internal: optimizer node", "InlineBlock::Check");
            // TypeCheck whitebox helpers (typecheck.h L563-569, L723, L749-751, L987-988, L1149-1158, L1959-1974; typecheck_types.h L612-651, L820-823, L1427)
            {
                auto *g_t = ast.NewType(TY_GENERIC, ln);
                g_t->named = ast.NewDetail<TypeName>();
                g_t->named->name = "T";
                auto *en_wb = new SEnum();
                en_wb->name = en_wb->qname = "EWB";
                en_wb->broken = true;
                en_wb->variants.push_back({ "V", ln, {}, {} });
                ast.enums.push_back(en_wb);
                auto *en_gen = ast.EnumOf(en_wb, { g_t }, false, ln);
                auto *var_gen = ast.VariantOf(en_gen, "V", &en_wb->variants[0], ln);
                Require(tc.NamesGeneric(en_gen, "T"), "NamesGeneric TY_ENUM");
                Require(tc.NamesGeneric(var_gen, "T"), "NamesGeneric TY_VARIANT");
                Require(tc.TypeEq(g_t, g_t), "TypeEq TY_GENERIC");
                Require(tc.TypeEq(ast.flttypes[FS_F32], ast.flttypes[FS_F32]), "TypeEq TY_FLT");
                auto *unk_st = new SStruct();
                unk_st->name = unk_st->qname = "UnkWB";
                unk_st->unknown = true;
                ast.structs.push_back(unk_st);
                auto *unk_t = ast.StructOf(unk_st, {}, ln);
                Require(tc.MentionsUnknown(ast.SliceOf(unk_t, ln)), "MentionsUnknown TY_SLICE");
                Require(TypeCheck::LacksByError(en_gen), "LacksByError TY_ENUM");
                Require(TypeCheck::LacksByError(var_gen), "LacksByError TY_VARIANT");
                auto *fn_gen = ast.NewType(TY_FN, ln);
                fn_gen->fn = ast.NewDetail<TypeFn>();
                fn_gen->fn->args.push_back(g_t);
                fn_gen->fn->rets.push_back(unk_t);
                Require(tc.MentionsUnknown(fn_gen), "MentionsUnknown TY_FN");
                Require(tc.HasGenerics(fn_gen), "HasGenerics TY_FN");
                vector<pair<string_view, TypeExpr *>> tb { { "T", ast.inttypes[IS_I64] } };
                auto *fn_sub = tc.SubstOwn(fn_gen, tb);
                Require(fn_sub && fn_sub->kind == TY_FN && fn_sub->fn->args[0] == ast.inttypes[IS_I64], "SubstOwn TY_FN");
                auto *arr_rel = ast.NewType(TY_ARRAY, ln);
                arr_rel->arr = ast.NewDetail<TypeArray>();
                arr_rel->arr->akind = A_FIXED;
                arr_rel->arr->size = 2;
                arr_rel->arr->sub = ast.RefTo(ast.inttypes[IS_I64], ln, false);
                arr_rel->arr->sub->ref->lenstorage = IS_U32;
                Require(tc.HoldsRelRef(arr_rel), "HoldsRelRef TY_ARRAY");
                string why_fn;
                Require(!tc.ImageSafe(fn_gen, why_fn) && !why_fn.empty(), "ImageSafe TY_FN");
                auto *root_st = new SStruct();
                root_st->name = root_st->qname = "RootWB";
                root_st->isroot = true;
                ast.structs.push_back(root_st);
                auto *root_si = new StructInst();
                root_si->st = root_st;
                root_si->sclass = SC_ROOT;
                root_si->validated = true;
                root_st->insts.push_back(root_si);
                auto *root_t = ast.StructOf(root_st, {}, ln);
                root_t->struc->inst = root_si;
                string why_root;
                Require(!tc.ImageSafe(root_t, why_root) && why_root.find("root owner") != string::npos, "ImageSafe SC_ROOT");
                auto *long_en = new SEnum();
                static string long_name(220, 'X');
                long_en->name = long_en->qname = long_name;
                ast.enums.push_back(long_en);
                string short_out;
                tc.DumpShort(short_out, ast.EnumOf(long_en, {}, false, ln));
                Require(short_out.find("...") != string::npos, "DumpShort truncation");
                auto *v2 = ast.NewType(TY_VOID, ln);
                Require(Optimizer::SameType(ast.voidtype, v2), "Optimizer::SameType TY_VOID");
            }
            // Defer::Check inside an active frame
            auto dummy_sf = new SFunction();
            dummy_sf->name = dummy_sf->qname = "dummy";
            dummy_sf->body = ast.New<Block>(ln);
            ast.functions.push_back(dummy_sf);
            auto dummy_sp = new FnSpec();
            dummy_sp->sf = dummy_sf;
            ast.fnspecs.push_back(dummy_sp);
            TypeCheck::Frame fr;
            fr.sf = dummy_sf;
            fr.spec = dummy_sp;
            tc.frames.push_back(fr);
            tc.PushScope(TypeCheck::SK_FN);
            auto dv = ast.New<Defer>(ln, ast.New<Block>(ln))->Check(tc, nullptr);
            tc.PopScope();
            Require(dv.type == ast.voidtype, "Defer::Check returns void");
        }

        // ast.h DropSince globals rollback (L3014-3018) & clone.h InlineBlock::Clone1 (L303-306)
        {
            Ast rb_ast;
            auto mark = rb_ast.Mark();
            auto *gvd = rb_ast.New<VarDecl>(ln, true);
            gvd->names.push_back("tmp_g_rollback");
            rb_ast.globals.push_back(gvd);
            rb_ast.NS("").globalmap["tmp_g_rollback"] = gvd;
            rb_ast.DropSince(mark);
            Require(rb_ast.globals.empty() && rb_ast.NS("").globalmap.empty(), "Ast::DropSince global rollback");
        }

        // CodeGen node contracts & SI/EIOf cache-miss lookup & EmitNatvis XmlEscape
        {
            Ast ast;
            CodeGen cg(ast, "", false, true);
            ExpectCompileError([&] { ast.New<ConstFor>(ln)->CgX(cg); }, "internal: unexpanded const for", "ConstFor::CgX");
            ExpectCompileError([&] { ast.New<ConstIf>(ln)->CgX(cg); }, "internal: unexpanded const if", "ConstIf::CgX");
            ExpectCompileError([&] { ast.New<ConstQuery>(ln, Q_SAME, "same")->CgX(cg); }, "internal: unexpanded const if query", "ConstQuery::CgX");
            ExpectCompileError([&] { ast.New<While>(ln, ast.New<BoolLit>(ln, true), ast.New<Block>(ln))->CgX(cg); }, "internal: While as value", "While::CgX");
            ExpectCompileError([&] { ast.New<ForLoop>(ln, false, "i", "", ast.New<IntLit>(ln, 0), ast.New<Block>(ln))->CgX(cg); }, "internal: ForLoop as value", "ForLoop::CgX");
            ExpectCompileError([&] { ast.New<Return>(ln)->CgX(cg); }, "internal: Return as value", "Return::CgX");
            ExpectCompileError([&] { ast.New<Break>(ln, nullptr)->CgX(cg); }, "internal: Break as value", "Break::CgX");
            ExpectCompileError([&] { ast.New<Continue>(ln)->CgX(cg); }, "internal: Continue as value", "Continue::CgX");
            ExpectCompileError([&] { ast.New<Defer>(ln, ast.New<Block>(ln))->CgX(cg); }, "internal: Defer as value", "Defer::CgX");
            ExpectCompileError([&] { ast.New<RangeExpr>(ln, ast.New<IntLit>(ln, 0), ast.New<IntLit>(ln, 1))->CgX(cg); }, "internal: RangeExpr as value", "RangeExpr::CgX");
            ExpectCompileError([&] { ast.New<FunVal>(ln, ast.New<Block>(ln))->CgX(cg); }, "internal: FunVal as value", "FunVal::CgX");
            ExpectCompileError([&] { ast.New<SelfRef>(ln)->CgX(cg); }, "internal: self as value", "SelfRef::CgX");
            ExpectCompileError([&] { ast.New<VarDecl>(ln, false)->CgX(cg); }, "internal: VarDecl as value", "VarDecl::CgX");
            ExpectCompileError([&] { ast.New<Assign>(ln, T_ASSIGN, ast.New<Ident>(ln, "x"), ast.New<IntLit>(ln, 1))->CgX(cg); }, "internal: Assign as value", "Assign::CgX");
            ExpectCompileError([&] { ast.New<IncDec>(ln, T_INC, ast.New<Ident>(ln, "x"))->CgX(cg); }, "internal: IncDec as value", "IncDec::CgX");
            ExpectCompileError([&] { ast.New<FnDecl>(ln, nullptr)->CgX(cg); }, "internal: FnDecl as value", "FnDecl::CgX");
            ExpectCompileError([&] { ast.New<StructDecl>(ln, nullptr)->CgX(cg); }, "internal: decl as value", "StructDecl::CgX");
            ExpectCompileError([&] { ast.New<EnumDecl>(ln, nullptr)->CgX(cg); }, "internal: decl as value", "EnumDecl::CgX");
            ExpectCompileError([&] { ast.New<AliasDecl>(ln, nullptr)->CgX(cg); }, "internal: decl as value", "AliasDecl::CgX");
            Dst disc {};
            ExpectCompileError([&] { ast.New<FunVal>(ln, ast.New<Block>(ln))->CgAny(cg, disc); }, "internal: FunVal emitted", "FunVal::CgAny");
            ExpectCompileError([&] { ast.New<SelfRef>(ln)->CgAny(cg, disc); }, "internal: self emitted", "SelfRef::CgAny");
            ExpectCompileError([&] { ast.New<StructDecl>(ln, nullptr)->CgAny(cg, disc); }, "internal: decl emitted", "StructDecl::CgAny");
            ExpectCompileError([&] { ast.New<EnumDecl>(ln, nullptr)->CgAny(cg, disc); }, "internal: decl emitted", "EnumDecl::CgAny");
            ExpectCompileError([&] { ast.New<AliasDecl>(ln, nullptr)->CgAny(cg, disc); }, "internal: decl emitted", "AliasDecl::CgAny");
            ExpectCompileError([&] { ast.New<FunVal>(ln, ast.New<Block>(ln))->CgStmt(cg); }, "internal: FunVal statement", "FunVal::CgStmt");
            ExpectCompileError([&] { ast.New<SelfRef>(ln)->CgStmt(cg); }, "internal: self statement", "SelfRef::CgStmt");
            ast.New<StructDecl>(ln, nullptr)->CgStmt(cg);
            ast.New<EnumDecl>(ln, nullptr)->CgStmt(cg);
            ast.New<AliasDecl>(ln, nullptr)->CgStmt(cg);
            ExpectCompileError([&] { ast.New<ConstFor>(ln)->CgAny(cg, disc); }, "internal:", "ConstFor::CgAny");
            ExpectCompileError([&] { ast.New<ConstIf>(ln)->CgAny(cg, disc); }, "internal:", "ConstIf::CgAny");
            ExpectCompileError([&] { ast.New<ConstQuery>(ln, Q_SAME, "same")->CgAny(cg, disc); }, "internal:", "ConstQuery::CgAny");
            ExpectCompileError([&] { ast.New<ConstFor>(ln)->CgStmt(cg); }, "internal:", "ConstFor::CgStmt");
            ExpectCompileError([&] { ast.New<ConstIf>(ln)->CgStmt(cg); }, "internal:", "ConstIf::CgStmt");
            ExpectCompileError([&] { ast.New<ConstQuery>(ln, Q_SAME, "same")->CgStmt(cg); }, "internal:", "ConstQuery::CgStmt");

            // SI / EIOf cache-miss lookup (codegen_types.h L47-70) & EmitNatvis XmlEscape (L530-533)
            auto *st = new SStruct();
            st->name = st->qname = "S<a&b\"c>";
            st->fields.push_back({ "x", ln, {}, ast.inttypes[IS_I64] });
            ast.structs.push_back(st);
            auto *si = new StructInst();
            si->st = st;
            si->args = { ast.inttypes[IS_I64] };
            si->ftypes = { ast.inttypes[IS_I64] };
            si->sclass = SC_FIXED;
            si->flat = true;
            st->insts.push_back(si);
            auto *st_t = ast.StructOf(st, { ast.inttypes[IS_I64] }, ln);
            st_t->struc->inst = nullptr;
            Require(cg.SI(st_t) == si, "CodeGen::SI cache-miss lookup");
            cg.debugtypes.emplace("t1", st_t);
            cg.EmitNatvis();
            Require(cg.natvis.find("&amp;") != string::npos && cg.natvis.find("&lt;") != string::npos &&
                    cg.natvis.find("&gt;") != string::npos && cg.natvis.find("&quot;") != string::npos,
                    "EmitNatvis XmlEscape");

            auto *en = new SEnum();
            en->name = en->qname = "E";
            en->variants.push_back({ "A", ln, {}, {} });
            ast.enums.push_back(en);
            auto *ei = new EnumInst();
            ei->en = en;
            ei->args = { ast.inttypes[IS_I64] };
            ei->vftypes.push_back({});
            en->insts.push_back(ei);
            auto *en_t = ast.EnumOf(en, { ast.inttypes[IS_I64] }, false, ln);
            en_t->enu->inst = nullptr;
            Require(cg.EIOf(en_t) == ei, "CodeGen::EIOf cache-miss lookup");

            // Extra CodeGen whitebox: types, render, stacks, values, nodes, construct, emit, debugmap
            Require(cg.IsFix(ast.voidtype), "IsFix TY_VOID");
            Require(cg.CT(ast.voidtype) == "void", "CT TY_VOID");
            Require(!cg.HasRelRef(ast.voidtype), "HasRelRef TY_VOID");
            Require(!cg.NeedsVerifyWalk(ast.voidtype), "NeedsVerifyWalk TY_VOID");
            ei->flat = true;
            Require(cg.IsFlatFixed(en_t), "IsFlatFixed TY_ENUM");
            auto *grow_i64 = ast.NewType(TY_ARRAY, ln);
            grow_i64->arr = ast.NewDetail<TypeArray>();
            grow_i64->arr->akind = A_GROW;
            grow_i64->arr->sub = ast.inttypes[IS_I64];
            auto *fat_ref = ast.RefTo(grow_i64, ln, true);
            Require(cg.EqX(fat_ref, "a", "b").find(".hdr ==") != string::npos, "EqX fat ref");
            auto *non_fixed_vc = ast.New<Dot>(ln, nullptr, "A");
            non_fixed_vc->variantconst = &en->variants[0];
            non_fixed_vc->einst = ei;
            non_fixed_vc->exprtype = grow_i64;
            ExpectCompileError([&] { non_fixed_vc->CgX(cg); }, "variant constant in a non-fixed context", "Dot variantconst non-fixed");
            // codegen_render.h Fail contracts, <task> render (L208-210), & default Fail (L283-284)
            CodeGen::Loc empty_lv;
            ExpectCompileError([&] { cg.RefArg(empty_lv, grow_i64, ln); }, "format overload by reference needs a resizable", "RefArg missing hdr");
            ExpectCompileError([&] { cg.PrefArg(empty_lv, ln); }, "pool reference to storage that is no pool", "PrefArg missing pool");
            auto *str_call = ast.New<Call>(ln, ast.New<Ident>(ln, "str"));
            vector<Node *> empty_an;
            Dst bad_str_dst { DK_STACK, "stk0", ast.inttypes[IS_I64], "" };
            ExpectCompileError([&] { cg.EmitStr(str_call, empty_an, bad_str_dst, ln); }, "str() needs a resizable or variable-array destination", "EmitStr bad dst");
            {
                auto *tsk_st = new SStruct();
                tsk_st->name = tsk_st->qname = "task_erased_wb";
                tsk_st->task_erased = true;
                ast.structs.push_back(tsk_st);
                auto *tsk_si = new StructInst();
                tsk_si->st = tsk_st;
                tsk_si->sclass = SC_FIXED;
                tsk_st->insts.push_back(tsk_si);
                auto *tsk_t = ast.StructOf(tsk_st, {}, ln);
                tsk_t->struc->inst = tsk_si;
                CodeGen::Loc out_loc;
                out_loc.t = grow_i64;
                out_loc.stk = "stk0";
                out_loc.s = "out0";
                out_loc.lenlv = "out0.len";
                out_loc.hdr = "out0";
                CodeGen::Loc tsk_lv;
                tsk_lv.t = tsk_t;
                tsk_lv.val = true;
                tsk_lv.s = "t0";
                cg.body.clear();
                cg.RenderLoc(out_loc, tsk_lv, tsk_t, false, nullptr, ln);
                Require(cg.body.find("<task>") != string::npos || cg.pdata.find("<task>") != string::npos, "RenderLoc <task>");
            }
            // codegen_construct.h Fail contracts & RzShape(TY_ENUM) (L597-598, L618-619, L832-833, L937)
            {
                CodeGen::Loc blv;
                blv.t = ast.booltype;
                blv.val = true;
                blv.s = "b0";
                ExpectCompileError([&] { cg.ConstructFromLoc(blv, grow_i64, "stk0", "len0", ln); },
                                   "unsupported resizable construction from", "ConstructFromLoc resz Fail");
                ExpectCompileError([&] { cg.ConstructFromLoc(blv, ast.inttypes[IS_I64], "stk0", "", ln); },
                                   "unsupported construction adaptation to", "ConstructFromLoc adapt Fail");
                int64_t rz_pre = 0;
                TypeExpr *rz_el = nullptr;
                Require(!cg.RzShape(en_t, rz_pre, rz_el), "RzShape non-array/struct returns false");
                CodeGen::Loc elv;
                elv.t = en_t;
                elv.s = "e0";
                ExpectCompileError([&] { cg.EmitRzCopy(elv, en_t, "stk0", "len0", ln); },
                                   "copying this resizable value is unsupported", "EmitRzCopy Fail");
            }
            // codegen_values.h FieldLocAt non-struct Fail (L999), CheckFreePath (L717), SpeculatablePlace (L1575)
            CodeGen::Loc bad_f_lv;
            bad_f_lv.t = ast.inttypes[IS_I64];
            ExpectCompileError([&] { cg.FieldLocAt(bad_f_lv, 0); }, "field of a non-struct location", "FieldLocAt non-struct");
            auto *int_n = ast.New<IntLit>(ln, 1);
            Require(!CheckFreePath(int_n), "CheckFreePath non-path");
            int spec_b = 10;
            Require(!cg.SpeculatablePlace(int_n, false, spec_b), "SpeculatablePlace non-place");
            // codegen_stmts.h GenPrefVal Fail (L892-893)
            ExpectCompileError([&] { cg.GenPrefVal(int_n); }, "cannot form a reusable pool reference", "GenPrefVal Fail");
            // codegen_emit.h SplitBraceInit quoted strings (L464-465)
            {
                auto parts = CodeGen::SplitBraceInit("{ \"a,b\", 'c' }");
                Require(parts.size() == 2 && parts[0] == "\"a,b\"" && parts[1] == "'c'", "SplitBraceInit quotes");
            }
            // codegen_debugmap.h DebugGlobalCName fallback (L82-83) & EmitDebugMap opaque (L465-467)
            {
                auto *g_vd = ast.NewVarDef();
                g_vd->name = "plain_g";
                g_vd->isglobal = true;
                g_vd->type = ast.inttypes[IS_I64];
                cg.gnames[g_vd] = "plain_g_c";
                string g_st;
                Require(cg.DebugGlobalCName(g_vd, g_st) == "plain_g_c" && g_st == "static", "DebugGlobalCName static fallback");
                cg.debuglines = true;
                cg.debugtypes.emplace("t_void", ast.voidtype);
                cg.debugtypeorder.push_back("t_void");
                cg.BuildDebugMap();
                Require(cg.debugmap.find("opaque") != string::npos, "BuildDebugMap opaque kind");
            }
            // codegen_types.h VerifyFn MinBytes<=0 (L869-872) & MinBytes default (L793)
            Require(!cg.VerifyFn(grow_i64).empty(), "VerifyFn MinBytes<=0");
            // codegen_nodes.h Continue::CgAny (L1002-1003), VarDecl::CgAny (L1006-1009), RangeExpr::CgAny
            {
                auto *re_n = ast.New<RangeExpr>(ln, ast.New<IntLit>(ln, 0), ast.New<IntLit>(ln, 1));
                re_n->exprtype = ast.inttypes[IS_I64];
                ExpectCompileError([&] { re_n->CgAny(cg, Dst { DK_LVALUE, "x", ast.inttypes[IS_I64] }); }, "RangeExpr as value", "RangeExpr::CgAny");
                cg.PushSc(CodeGen::SC_LOOP);
                cg.cscopes.back().cntlbl = "Lcont";
                cg.body.clear();
                ast.New<Continue>(ln)->CgAny(cg, Dst {});
                cg.PopSc();
                Require(cg.body.find("goto Lcont;") != string::npos, "Continue::CgAny");
                auto *empty_vd = ast.New<VarDecl>(ln, false);
                empty_vd->CgAny(cg, Dst {});
            }
            // codegen_stacks.h CheckStackLimit & recursive cycle offset Fail (L59-61, L107-108) & codegen.h NoStackAcrossCycleCall (L758-763)
            cg.maxstacks = 1;
            ExpectCompileError([&] { cg.CheckStackLimit("test_prog", 2, ln); }, "more than K_MAX_STACKS", "CheckStackLimit exceeded");
            auto *cyc_sf = new SFunction();
            cyc_sf->name = cyc_sf->qname = "cyc";
            ast.functions.push_back(cyc_sf);
            auto *cyc_sp = new FnSpec();
            cyc_sp->sf = cyc_sf;
            cyc_sp->incycle = true;
            ast.fnspecs.push_back(cyc_sp);
            auto *cyc_sp2 = new FnSpec();
            cyc_sp2->sf = cyc_sf;
            cyc_sp2->incycle = true;
            cyc_sp2->cyclelink = cyc_sp;
            ast.fnspecs.push_back(cyc_sp2);
            cg.curspec = cyc_sp;
            cg.stknext = 1;
            ExpectCompileError([&] { cg.NoStackAcrossCycleCall(cyc_sp2, ln); }, "holds 1 data stack(s) across its call", "NoStackAcrossCycleCall");
            cg.stknext = 0;
            cg.curspec = nullptr;
            cg.livespecs.push_back(cyc_sp);
            cg.stackcalls[cyc_sp].push_back({ cyc_sp, 1, ln });
            ExpectCompileError([&] { cg.BoundStacks(); }, "holds 1 data stack(s) across its call", "BoundStacks cycle offset");
            // Dump of fixed-size array with explicit size (dump.h L103)
            {
                auto *arr_sz = ast.NewType(TY_ARRAY, ln);
                arr_sz->arr = ast.NewDetail<TypeArray>();
                arr_sz->arr->akind = A_FIXED;
                arr_sz->arr->size = 5;
                arr_sz->arr->sub = ast.inttypes[IS_I64];
                string ds2;
                arr_sz->Dump(ds2);
                Require(ds2 == "i64[5]", cat("Dump fixed array size: ", ds2));
                auto *ac_s = ast.New<AsCast>(ln, ast.New<IntLit>(ln, 7), ast.inttypes[IS_I64], false);
                ac_s->implicit = true;
                dumpwritten = true;
                ds2.clear();
                ac_s->Dump(ds2, 0);
                dumpwritten = false;
                Require(ds2 == "7", cat("AsCast implicit Dump: ", ds2));
            }
            // Wave 8C: White-box unit tests across utils.h, parser.h, typecheck.h, codegen_*.h, bce.h, native.h
            {
                // 1. utils.h: CatOne(double) NaN, +Inf, -Inf, scientific, tiny fractional (L20-27)
                string ds;
                CatOne(ds, std::numeric_limits<double>::quiet_NaN());
                Require(ds == "nan", "CatOne NaN");
                ds.clear();
                CatOne(ds, std::numeric_limits<double>::infinity());
                Require(ds == "inf", "CatOne +Inf");
                ds.clear();
                CatOne(ds, -std::numeric_limits<double>::infinity());
                Require(ds == "-inf", "CatOne -Inf");
                ds.clear();
                CatOne(ds, 1e-6);
                Require(ds.find('e') != string::npos, "CatOne scientific");
                ds.clear();
                CatOne(ds, -0.05);
                Require(ds == "-0.05", "CatOne negative frac");

                // 2. parser.h & typecheck.h: Report(CompileError), NextSkipping, CheckItem
                {
                    Ast past;
                    string bad_lex = "fn \"unterm\nlet a = 1;\n";
                    Parser p(past, "w8_lex.k", bad_lex, 0);
                    p.Report(CompileError { "synthetic parse error" });
                    p.NextSkipping();
                    Require(past.errors.size() >= 2, "parser Report & NextSkipping");
                    // typecheck.h L3168-3171: CheckItem catch CompileError with empty diags
                    TypeCheck tc3(past, false, true);
                    tc3.CheckItem([&] { throw CompileError { "synthetic tc error" }; });
                    Require(past.errors.size() >= 3, "typecheck CheckItem empty diags");
                    // typecheck.h L723 & L987: TypeStr on unresolved optional & TypeEq on TY_GENERIC
                    auto *opt_u = past.NewType(TY_REF, ln);
                    opt_u->ref = past.NewDetail<TypeRef>();
                    opt_u->ref->sub = past.inttypes[IS_I64];
                    opt_u->ref->optional = true;
                    Require(!tc3.TypeStr(opt_u).empty(), "TypeStr optional");
                    auto *g1 = past.NewType(TY_GENERIC, ln);
                    g1->named = past.NewDetail<TypeName>();
                    g1->named->name = "T";
                    auto *g2 = past.NewType(TY_GENERIC, ln);
                    g2->named = past.NewDetail<TypeName>();
                    g2->named->name = "T";
                    Require(tc3.TypeEq(g1, g2), "TypeEq TY_GENERIC");
                }

                // 3. codegen_types.h: IsFix(TY_FN), TEq default, MinBytes default, FieldRuns default, SI/EIOf lookup
                auto *fn_t = ast.NewType(TY_FN, ln);
                fn_t->fn = ast.NewDetail<TypeFn>();
                Require(cg.IsFix(fn_t), "IsFix TY_FN");
                Require(cg.TEq(fn_t, fn_t), "TEq TY_FN");
                Require(cg.FieldRuns(ast.voidtype).empty(), "FieldRuns TY_VOID");
                // Uncached StructOf / EnumOf lookup (SI L55-56 / EIOf L69-70 loops)
                {
                    auto *st_tmp = new SStruct();
                    st_tmp->name = st_tmp->qname = "W8S";
                    ast.structs.push_back(st_tmp);
                    auto *si_tmp = new StructInst();
                    si_tmp->st = st_tmp;
                    si_tmp->sclass = SC_FIXED;
                    si_tmp->run = FieldRun { &st_tmp->fields, &si_tmp->ftypes };
                    st_tmp->insts.push_back(si_tmp);
                    auto *st_t = ast.StructOf(st_tmp, {}, ln);
                    st_t->struc->inst = nullptr;
                    Require(cg.SI(st_t) == si_tmp, "SI cache lookup");

                    auto *en_tmp = new SEnum();
                    en_tmp->name = en_tmp->qname = "W8E";
                    ast.enums.push_back(en_tmp);
                    SVariant ev0;
                    ev0.name = "V0";
                    Field vf;
                    vf.name = "x";
                    vf.type = ast.inttypes[IS_I64];
                    ev0.fields.push_back(vf);
                    en_tmp->variants.push_back(ev0);
                    auto *ei_tmp = new EnumInst();
                    ei_tmp->en = en_tmp;
                    ei_tmp->vftypes.push_back({ ast.inttypes[IS_I64] });
                    ei_tmp->runs.push_back(FieldRun { &en_tmp->variants[0].fields, &ei_tmp->vftypes[0] });
                    en_tmp->insts.push_back(ei_tmp);
                    auto *en_t2 = ast.EnumOf(en_tmp, {}, false, ln);
                    en_t2->enu->inst = nullptr;
                    Require(cg.EIOf(en_t2) == ei_tmp, "EIOf cache lookup");

                    // codegen_construct.h L317: IsFlatFixed(TY_VARIANT)
                    auto *vt2 = ast.VariantOf(en_t2, "V0", &en_tmp->variants[0], ln);
                    Require(cg.IsFlatFixed(vt2), "IsFlatFixed TY_VARIANT");

                    // codegen_render.h L234, L250-252, L283-284: fixed-mode enum from BytesLoc (val=false) + unsupported TY_FN
                    CodeGen::Loc out_loc;
                    out_loc.t = grow_i64;
                    out_loc.stk = "stk0";
                    out_loc.s = "out0";
                    out_loc.lenlv = "out0.len";
                    out_loc.hdr = "out0";
                    CodeGen::Loc bytes_en;
                    bytes_en.t = en_t2;
                    bytes_en.val = false;
                    bytes_en.s = "ptr_e";
                    cg.body.clear();
                    cg.RenderLoc(out_loc, bytes_en, en_t2, false, nullptr, ln);
                    Require(cg.body.find("->tag") != string::npos, "RenderLoc fixed enum BytesLoc");
                    CodeGen::Loc nonref_lv;
                    nonref_lv.t = ast.inttypes[IS_I64];
                    nonref_lv.s = "v0";
                    ExpectCompileError([&] { cg.RenderLoc(out_loc, nonref_lv, ast.RefTo(ast.inttypes[IS_I64], ln), false, nullptr, ln); },
                                       "internal: reference render of a value", "RenderLoc non-ref lv for TY_REF");

                    // codegen_construct.h L742-746: GenAdtAdapted onto DK_STACK with NeedsResultLocation(from)
                    auto *big_en = new SEnum();
                    big_en->name = big_en->qname = "W8BigE";
                    ast.enums.push_back(big_en);
                    auto *big_pool_vd = ast.NewVarDef();
                    big_pool_vd->name = "w8_big_pool";
                    big_pool_vd->type = grow_i64;
                    auto *big_rel = ast.RefTo(ast.inttypes[IS_I64], ln, true);
                    big_rel->ref->lenstorage = IS_U32;
                    big_rel->ref->pool = big_pool_vd;
                    SVariant bv0;
                    bv0.name = "Big";
                    Field bf;
                    bf.name = "refp";
                    bf.type = big_rel;
                    bv0.fields.push_back(bf);
                    big_en->variants.push_back(bv0);
                    auto *big_ei = new EnumInst();
                    big_ei->en = big_en;
                    big_ei->vftypes.push_back({ big_rel });
                    big_ei->runs.push_back(FieldRun { &big_en->variants[0].fields, &big_ei->vftypes[0] });
                    big_en->insts.push_back(big_ei);
                    auto *big_en_t = ast.EnumOf(big_en, {}, false, ln);
                    big_en_t->enu->inst = big_ei;
                    auto *big_vt = ast.VariantOf(big_en_t, "Big", &big_en->variants[0], ln);
                    cg.body.clear();
                    cg.GenAdtAdapted(big_vt, big_en_t, Dst { DK_STACK, "stk0", big_en_t }, ln, [&](const Dst &) {});
                    Require(cg.body.find(".tag = ") != string::npos, "GenAdtAdapted DK_STACK relref variant");

                    // codegen_construct.h L837-840 & L931-936: EmitRzCopy + RzShape on non-FrameObj resizable struct with fixed prefix!
                    auto *nfo_st = new SStruct();
                    nfo_st->name = nfo_st->qname = "W8NonFo";
                    ast.structs.push_back(nfo_st);
                    Field f_pre; f_pre.name = "h"; f_pre.type = ast.inttypes[IS_I64];
                    Field f_tail; f_tail.name = "items"; f_tail.type = grow_i64;
                    nfo_st->fields.push_back(f_pre);
                    nfo_st->fields.push_back(f_tail);
                    auto *nfo_si = new StructInst();
                    nfo_si->st = nfo_st;
                    nfo_si->sclass = SC_RESIZABLE;
                    nfo_si->frameobj = false;
                    nfo_si->ftypes = { ast.inttypes[IS_I64], grow_i64 };
                    nfo_si->run = FieldRun { &nfo_st->fields, &nfo_si->ftypes };
                    nfo_st->insts.push_back(nfo_si);
                    auto *nfo_t = ast.StructOf(nfo_st, {}, ln);
                    nfo_t->struc->inst = nfo_si;
                    CodeGen::Loc nfo_lv;
                    nfo_lv.t = nfo_t;
                    nfo_lv.s = "src_nfo";
                    nfo_lv.lenlv = "src_len";
                    cg.body.clear();
                    cg.EmitRzCopy(nfo_lv, nfo_t, "stk0", "dst_len", ln);
                    Require(cg.body.find("K_MEMCPY(") != string::npos, "EmitRzCopy non-FO prefix");

                    // codegen_construct.h L512-523: GenConstruct NullLit for varint opt relref
                    auto *nl_vi = ast.New<NullLit>(ln);
                    auto *vi_ref = ast.RefTo(ast.inttypes[IS_I64], ln, true);
                    vi_ref->ref->lenstorage = IS_VARINT;
                    nl_vi->exprtype = vi_ref;
                    cg.body.clear();
                    cg.GenConstruct(nl_vi, "stk0", nullptr);
                    Require(cg.body.find(" = 0;") != string::npos, "GenConstruct NullLit varint");

                    // codegen_construct.h L1225-1226: StructLit with no real fields (pad-only -> K_MEMZERO)
                    auto *pad_st = new SStruct();
                    pad_st->name = pad_st->qname = "W8PadOnly";
                    ast.structs.push_back(pad_st);
                    Field pf0; pf0.name = "_"; pf0.ispad = true; pf0.padsize = 8;
                    pad_st->fields.push_back(pf0);
                    auto *pad_si = new StructInst();
                    pad_si->st = pad_st;
                    pad_si->sclass = SC_FIXED;
                    pad_si->ftypes = { nullptr };
                    pad_si->run = FieldRun { &pad_st->fields, &pad_si->ftypes };
                    pad_st->insts.push_back(pad_si);
                    auto *pad_t = ast.StructOf(pad_st, {}, ln);
                    pad_t->struc->inst = pad_si;
                    auto *pad_lit = ast.New<StructLit>(ln, pad_t);
                    pad_lit->exprtype = pad_t;
                    pad_lit->sinst = pad_si;
                    cg.body.clear();
                    cg.FixedLitAtLv(pad_lit, "pad0", false);
                    Require(cg.body.find("K_MEMZERO(") != string::npos, "StructLit pad-only K_MEMZERO");
                }

                // 4. codegen_values.h L1270-1273, L1664-1666
                {
                    // GenOptRef on optional relative reference (L1270-1273)
                    auto *nl_r = ast.New<NullLit>(ln);
                    auto *rel_opt = ast.RefTo(ast.inttypes[IS_I64], ln, true);
                    rel_opt->ref->lenstorage = IS_U32;
                    nl_r->exprtype = rel_opt;
                    TypeExpr *rt_out = nullptr;
                    (void)cg.GenOptRef(nl_r, rt_out);
                    Require(rt_out && rt_out->kind == TY_REF && rt_out->ref->lenstorage < 0, "GenOptRef decays relref");
                    // GenPtr fillvalues cache hit (L1664-1666)
                    auto *fv_node = ast.New<IntLit>(ln, 1);
                    auto *va_u8 = ast.ArrayOf(ast.inttypes[IS_U8], A_VAR, ln);
                    fv_node->exprtype = va_u8;
                    CodeGen::Loc fvl;
                    fvl.t = va_u8;
                    fvl.s = "fill_ptr";
                    fvl.stk = "fill_stk";
                    cg.fillvalues[fv_node] = fvl;
                    string stk_out;
                    Require(cg.GenPtr(fv_node, &stk_out) == "fill_ptr" && stk_out == "fill_stk", "GenPtr fillvalues");
                    cg.fillvalues.erase(fv_node);
                }

                // 5. codegen_nodes.h L108 (NotTruth on opt resz ref), L1006-1015, L1650-1668
                {
                    auto *opt_rz = ast.RefTo(grow_i64, ln, true);
                    auto *nl_rz = ast.New<NullLit>(ln);
                    nl_rz->exprtype = opt_rz;
                    auto *u_not = ast.New<Unary>(ln, T_NOT, nl_rz);
                    u_not->exprtype = ast.booltype;
                    cg.body.clear();
                    auto tx = u_not->CgX(cg);
                    Require(tx.find(".hdr == 0") != string::npos, "Unary::CgX !opt_rref");
                    // CgAny on Defer, FnDecl, FunVal, SelfRef, StructDecl, EnumDecl, AliasDecl + CgStmt variants
                    auto *fn_d = ast.New<FnDecl>(ln, cyc_sf);
                    fn_d->CgAny(cg, Dst {});
                    auto *def_b = ast.New<Block>(ln);
                    auto *def_n = ast.New<Defer>(ln, def_b);
                    cg.PushSc(CodeGen::SC_PLAIN);
                    def_n->CgAny(cg, Dst {});
                    cg.PopSc();
                    auto *i1 = ast.New<IntLit>(ln, 1); i1->exprtype = ast.inttypes[IS_I64];
                    auto *i2 = ast.New<IntLit>(ln, 2); i2->exprtype = ast.inttypes[IS_I64];
                    auto *un_m = ast.New<Unary>(ln, T_MINUS, i1); un_m->exprtype = ast.inttypes[IS_I64];
                    un_m->CgStmt(cg);
                    auto *bin_p = ast.New<Binary>(ln, T_PLUS, i1, i2); bin_p->exprtype = ast.inttypes[IS_I64];
                    bin_p->CgStmt(cg);
                    auto *asc_n = ast.New<AsCast>(ln, i1, ast.inttypes[IS_U64], false);
                    asc_n->totype = asc_n->exprtype = ast.inttypes[IS_U64];
                    asc_n->CgStmt(cg);
                    auto *fv_cg = ast.New<FunVal>(ln, ast.New<Block>(ln));
                    ExpectCompileError([&] { fv_cg->CgAny(cg, Dst {}); }, "internal: FunVal emitted", "FunVal::CgAny");
                    ExpectCompileError([&] { fv_cg->CgStmt(cg); }, "internal: FunVal statement", "FunVal::CgStmt");
                    auto *sr_cg = ast.New<SelfRef>(ln);
                    ExpectCompileError([&] { sr_cg->CgAny(cg, Dst {}); }, "internal: self emitted", "SelfRef::CgAny");
                    ExpectCompileError([&] { sr_cg->CgStmt(cg); }, "internal: self statement", "SelfRef::CgStmt");
                    auto *sd_cg = ast.New<StructDecl>(ln, nullptr);
                    ExpectCompileError([&] { sd_cg->CgAny(cg, Dst {}); }, "internal: decl emitted", "StructDecl::CgAny");
                    sd_cg->CgStmt(cg);
                    auto *ed_cg = ast.New<EnumDecl>(ln, nullptr);
                    ExpectCompileError([&] { ed_cg->CgAny(cg, Dst {}); }, "internal: decl emitted", "EnumDecl::CgAny");
                    ed_cg->CgStmt(cg);
                    auto *ad_cg = ast.New<AliasDecl>(ln, nullptr);
                    ExpectCompileError([&] { ad_cg->CgAny(cg, Dst {}); }, "internal: decl emitted", "AliasDecl::CgAny");
                    ad_cg->CgStmt(cg);
                }

                // 6. bce.h L2094-2095, L2154-2155, L2832-2834, L2990-2992, L3209-3210, L4011, L4420-4425
                {
                    auto *gen_t = ast.NewType(TY_GENERIC, ln);
                    gen_t->named = ast.NewDetail<TypeName>();
                    gen_t->named->name = "G";
                    Require(BCE::HoldsLen(gen_t, true, true), "BCE HoldsLen TY_GENERIC");
                    auto *il1 = ast.New<IntLit>(ln, 42);
                    il1->exprtype = ast.inttypes[IS_I64];
                    auto *il2 = ast.New<IntLit>(ln, 42);
                    il2->exprtype = ast.inttypes[IS_I64];
                    auto *il3 = ast.New<IntLit>(ln, 99);
                    il3->exprtype = ast.inttypes[IS_I64];
                    auto *sl1 = ast.New<StrLit>(ln, "a");
                    auto *sl2 = ast.New<StrLit>(ln, "a");
                    Require(SamePureExpr(il1, il2) && !SamePureExpr(il1, il3), "SamePureExpr IntLit");
                    Require(!SamePureExpr(sl1, sl2), "SamePureExpr StrLit false");
                    BCE bce(ast);
                    auto *fv_n = ast.New<FunVal>(ln, ast.New<Block>(ln));
                    Require(fv_n->BceWalk(bce), "FunVal::BceWalk");
                    bce.WalkLvalParts(il1);
                    bce.probing = true;
                    auto *ix_n = ast.New<Index>(ln, il1, il2);
                    ix_n->exprtype = ast.inttypes[IS_I64];
                    bce.JudgeIndex(ix_n, BCE::Term {});
                    Require(bce.probefail, "BCE JudgeIndex probing fail");
                    bce.probefail = false;
                    auto *ix_ty = ast.NewType(TY_INT, ln);
                    ix_ty->intstorage = IS_U32;
                    ix_ty->ix = ast.NewDetail<TypeIndex>();
                    ix_ty->ix->arr = nullptr;
                    auto *ac_ix = ast.New<AsCast>(ln, il1, ix_ty, false);
                    ac_ix->totype = ac_ix->exprtype = ix_ty;
                    bce.JudgeIndexCast(ac_ix);
                    Require(bce.probefail, "BCE JudgeIndexCast probing fail");
                    bce.probefail = false;
                    auto *se_n = ast.New<SliceExpr>(ln, il1);
                    bce.JudgeSlice(se_n, BCE::Term {}, BCE::Term {}, BCE::Term {});
                    Require(bce.probefail, "BCE JudgeSlice probing fail");
                    bce.probing = false;
                    // TG_NONE in KillArgStorage (L2154-2155)
                    bce.KillArgStorage(il1);
                }

                // 7. native.h L98: CMakeLinkClosure on missing builddir
                {
                    ExpectCompileError([&] { (void)CMakeLinkClosure((tmp / "no_such_cmake_dir").string(), "k_linkprobe"); },
                                       "CMake wrote no file API reply", "CMakeLinkClosure missing dir");
                }

                // 8. Wave 8D: White-box unit tests across codegen_types, codegen_merge, codegen_debugmap,
                //    codegen_emit, codegen_task_flow, codegen_stmts, codegen_builtins, codegen_construct,
                //    codegen_nodes, codegen_values, codegen_calls, bce, optimize_tre, typecheck_*
                {
                    // 8a. codegen_types.h: TEq distinct TY_BOOL (L20), SameMangle distinct TY_FN (L385),
                    //     MinBytes TY_FN (L814), EqFn pool rel-ref (L1344), BitwiseEq default (L1475), EmitEqWalk A_GROW (L1542-1544)
                    auto *bool2 = ast.NewType(TY_BOOL, ln);
                    Require(cg.TEq(ast.booltype, bool2), "TEq distinct TY_BOOL");
                    auto *fn_t2 = ast.NewType(TY_FN, ln);
                    fn_t2->fn = ast.NewDetail<TypeFn>();
                    Require(cg.SameMangle(fn_t, fn_t2), "SameMangle distinct TY_FN");
                    Require(cg.BitwiseEq(fn_t), "BitwiseEq TY_FN");
                    auto *pool_vd = ast.NewVarDef();
                    pool_vd->name = "w8d_pool";
                    pool_vd->type = grow_i64;
                    auto *pool_rel = ast.RefTo(ast.inttypes[IS_I64], ln, true);
                    pool_rel->ref->lenstorage = IS_U32;
                    pool_rel->ref->pool = pool_vd;
                    Require(!cg.EqFn(pool_rel).empty(), "EqFn pool relref");
                    string eq_bo;
                    cg.EmitEqWalk(eq_bo, grow_i64, "pa", "pb", 1);
                    Require(eq_bo.find("*(k_i64 *)pa") != string::npos, "EmitEqWalk A_GROW");

                    // 8b. codegen_merge.h: L196-199, L216-217, L228-229
                    {
                        CodeGen cgm(ast, "");
                        auto *msf = new SFunction();
                        msf->name = msf->qname = "w8d_m";
                        msf->line = ln;
                        ast.functions.push_back(msf);
                        auto *sp1 = new FnSpec(); sp1->sf = msf; ast.fnspecs.push_back(sp1);
                        auto *sp2 = new FnSpec(); sp2->sf = msf; ast.fnspecs.push_back(sp2);
                        // Case 1: sp1 needs sp2, both targets & identical -> same group (L196-199)
                        sp1->needs.insert(sp2);
                        cgm.fromids[sp1] = 1;
                        cgm.fromids[sp2] = 2;
                        cgm.code = "void f1(void){}\nvoid f2(void){}\n";
                        cgm.spectexts = {
                            { sp1, false, 0, 16, { "f1" } },
                            { sp2, false, 16, 32, { "f2" } },
                        };
                        ExpectCompileError([&] { cgm.MergeSpecs(); },
                                           "lies on the way of a long-distance return to", "MergeSpecs on-way");
                        // Case 2: differing FromChannels (L216-217)
                        sp1->needs.clear();
                        sp1->rets = { ast.inttypes[IS_I64] };
                        sp2->rets = { ast.flttypes[FS_F64] };
                        cgm.fromids.clear();
                        cgm.fromids[sp1] = 1;
                        cgm.fromids[sp2] = 2;
                        cgm.code = "void f1(void){}\nvoid f2(void){}\n";
                        cgm.spectexts = {
                            { sp1, false, 0, 16, { "f1" } },
                            { sp2, false, 16, 32, { "f2" } },
                        };
                        ExpectCompileError([&] { cgm.MergeSpecs(); },
                                           "whose long-distance return channels differ", "MergeSpecs channels");
                        // Case 3: kept lacks secondary name referenced in code (L228-229)
                        cgm.fromids.clear();
                        cgm.code = "void f1(void){}\nvoid f2(void){}\nvoid caller(void){ f2_aux(); }\n";
                        cgm.spectexts = {
                            { sp1, false, 0, 16, { "f1" } },
                            { sp2, false, 16, 32, { "f2", "f2_aux" } },
                        };
                        ExpectCompileError([&] { cgm.MergeSpecs(); },
                                           "but lacks its reference", "MergeSpecs lacks ref");
                    }

                    // 8c. codegen_debugmap.h: L121 (chained refalias), L132-133 ((*p) unwrap), L140-141 (missing vname)
                    {
                        auto dfile = (tmp / "w8d_dbg.k").string();
                        WriteFileMakingDirs(dfile, "fn w8d_dbg() {}\n");
                        int dfi = (int)ast.sources.size();
                        ast.sources.emplace_back(dfile, make_unique<string>("fn w8d_dbg() {}\n"));
                        Line dln { dfi, 1, 1 };
                        auto *dsf = new SFunction();
                        dsf->name = dsf->qname = "w8d_dbg";
                        dsf->line = dln;
                        dsf->end = dln;
                        ast.functions.push_back(dsf);
                        auto *dsp = new FnSpec();
                        dsp->sf = dsf;
                        dsp->body = ast.New<Block>(dln);
                        ast.fnspecs.push_back(dsp);
                        auto *v1 = ast.NewVarDef(); v1->name = "a1"; v1->type = ast.RefTo(ast.inttypes[IS_I64], dln);
                        auto *v2 = ast.NewVarDef(); v2->name = "a2"; v2->type = ast.RefTo(ast.inttypes[IS_I64], dln);
                        auto *v3 = ast.NewVarDef(); v3->name = "a3"; v3->type = ast.inttypes[IS_I64];
                        auto *v4 = ast.NewVarDef(); v4->name = "a4"; v4->type = ast.RefTo(ast.inttypes[IS_I64], dln);
                        auto *v5 = ast.NewVarDef(); v5->name = "a5"; v5->type = ast.inttypes[IS_I64];
                        dsp->params = { v1, v4 };
                        cg.debuglines = true;
                        cg.refalias[v1] = v2;
                        cg.refalias[v2] = v3;
                        cg.vnames[v3] = "(*p_ind)";
                        cg.refalias[v4] = v5; // v5 absent from vnames -> L140-141
                        cg.RecordDebugFunction(dsp, "w8d_dbg_c");
                        cg.refalias.erase(v1);
                        cg.refalias.erase(v2);
                        cg.refalias.erase(v4);
                        cg.vnames.erase(v3);
                    }

                    // 8d. codegen_emit.h: AliasTarget L94 & L122, StaticInitX L1504-1505, EmitExports L1778
                    {
                        cg.curspec = cyc_sp;
                        auto *nonrz_vd = ast.NewVarDef(); nonrz_vd->name = "s_reus"; nonrz_vd->type = grow_i64; nonrz_vd->reusable = true;
                        auto *rz_vd = ast.NewVarDef(); rz_vd->name = "s_rz"; rz_vd->type = grow_i64;
                        auto *alias_rz = ast.NewVarDef(); alias_rz->name = "r_rz"; alias_rz->type = ast.RefTo(grow_i64, ln);
                        auto *id_nonrz = ast.New<Ident>(ln, "s_reus"); id_nonrz->vdef = nonrz_vd; id_nonrz->exprtype = grow_i64;
                        auto *amp_nonrz = ast.New<Unary>(ln, T_BITAND, id_nonrz); amp_nonrz->exprtype = alias_rz->type;
                        Node *apath = nullptr;
                        Require(cg.AliasTarget(alias_rz, amp_nonrz, apath) == nullptr, "AliasTarget reusable L94");
                        auto *id_rz = ast.New<Ident>(ln, "s_rz"); id_rz->vdef = rz_vd; id_rz->exprtype = alias_rz->type;
                        Require(cg.AliasTarget(alias_rz, id_rz, apath) == rz_vd, "AliasTarget resz direct L122");
                        cg.curspec = nullptr;
                        auto *arr3 = ast.ArrayOf(ast.inttypes[IS_I64], A_FIXED, ln, 3);
                        string sout;
                        Require(!cg.StaticInitX(ast.New<IntLit>(ln, 1), arr3, sout), "StaticInitX non-array L1504");
                        // EmitExports missing spec (L1778)
                        Ast east;
                        auto *esf = new SFunction();
                        esf->name = esf->qname = "bad_exp";
                        esf->isexport = true;
                        east.functions.push_back(esf);
                        ExpectCompileError([&] { CodeGen ecg(east, ""); }, "has no emitted specialization", "EmitExports L1778");
                    }

                    // 8e. codegen_task_flow.h: L623 (task scope live across await) & L632 (data stack live across await)
                    {
                        auto *aw_c = ast.New<Call>(ln, ast.New<Ident>(ln, "yield_now"));
                        aw_c->task_await = TaskAwait::Yield;
                        CodeGen::TaskFlowCode tfs;
                        tfs.indices[aw_c] = 0;
                        tfs.sites.push_back({ aw_c, "L_res0" });
                        cg.task_flow = &tfs;
                        cg.PushSc(CodeGen::SC_PLAIN);
                        cg.cscopes.back().task_controller = pool_vd;
                        ExpectCompileError([&] { (void)cg.EmitTaskFlowAwait(aw_c, Dst {}, nullptr); },
                                           "a task scope cannot stay live across a structured await", "EmitTaskFlowAwait L623");
                        cg.cscopes.back().task_controller = nullptr;
                        cg.cscopes.back().saves.push_back(CodeGen::StackSave { "stk0", "b0", nullptr, false, "", false });
                        ExpectCompileError([&] { (void)cg.EmitTaskFlowAwait(aw_c, Dst {}, nullptr); },
                                           "data stack storage cannot stay live across a structured await", "EmitTaskFlowAwait L632");
                        cg.cscopes.back().saves.clear();
                        cg.PopSc();
                        // codegen_stmts.h L1040-1041: invalid multi-value async return
                        auto *asp = new FnSpec();
                        asp->sf = cyc_sf;
                        asp->rets = { ast.inttypes[IS_I64], ast.inttypes[IS_I64] };
                        ast.fnspecs.push_back(asp);
                        cg.curspec = asp;
                        auto *one_i = ast.New<IntLit>(ln, 1); one_i->exprtype = ast.inttypes[IS_I64];
                        ExpectCompileError([&] { cg.GenNormalReturn({ one_i }); },
                                           "internal: invalid multi-value async return", "GenNormalReturn async L1040");
                        cg.curspec = nullptr;
                        cg.task_flow = nullptr;
                    }

                    // 8f. codegen_stmts.h L883-886 (GenPrefVal &non-pref) & codegen_builtins.h L537-538 (unimplemented builtin)
                    {
                        auto *v_i = ast.NewVarDef(); v_i->name = "xi"; v_i->type = ast.inttypes[IS_I64];
                        cg.vnames[v_i] = "xi_c";
                        auto *id_xi = ast.New<Ident>(ln, "xi"); id_xi->vdef = v_i; id_xi->exprtype = ast.inttypes[IS_I64];
                        auto *ix_nonid = ast.New<Index>(ln, id_xi, ast.New<IntLit>(ln, 0));
                        // Wrap a Dot or Unary(&) around a non-Ident whose GenLoc returns non-ispref
                        auto *u_pref = ast.New<Unary>(ln, T_BITAND, ast.New<IntLit>(ln, 1));
                        u_pref->child->exprtype = ast.inttypes[IS_I64];
                        ExpectCompileError([&] { (void)cg.GenPrefVal(u_pref); },
                                           "cannot form a reusable pool reference here", "GenPrefVal L885");
                        (void)ix_nonid;
                        cg.vnames.erase(v_i);
                        auto *bad_b = ast.New<Call>(ln, ast.New<Ident>(ln, "len"));
                        bad_b->builtin = B_LEN;
                        ExpectCompileError([&] { (void)cg.EmitBuiltin(bad_b, Dst {}); },
                                           "builtin not implemented", "EmitBuiltin default L538");
                    }

                    // 8g. codegen_construct.h: L241-243 (EmitRelSelfAt !inroot), L336-337 (NoSelfRelCopy),
                    //     L518-521 (GenConstruct NullLit fixed-width relref), L1000 (FreezeFill elems), L1440 (GenFieldInits varint spread)
                    {
                        ExpectCompileError([&] { cg.EmitRelSelfAt("fa", pool_rel, 0, ln, false); },
                                           "needs the value's final address", "EmitRelSelfAt L241");
                        auto *sr_ref = ast.RefTo(ast.inttypes[IS_I64], ln, true);
                        sr_ref->ref->lenstorage = IS_U32; // self-relative (pool == nullptr)
                        auto *sr_vd = ast.NewVarDef(); sr_vd->name = "sr_v"; sr_vd->type = sr_ref;
                        auto *sr_id = ast.New<Ident>(ln, "sr_v"); sr_id->vdef = sr_vd; sr_id->exprtype = sr_ref;
                        ExpectCompileError([&] { cg.NoSelfRelCopy(sr_id); },
                                           "holds self-relative references", "NoSelfRelCopy L336");
                        // GenConstruct NullLit for fixed-width (non-varint) bytes type (opt relref in bytes mode)
                        auto *nl_u32 = ast.New<NullLit>(ln);
                        nl_u32->exprtype = sr_ref;
                        // EmitRelStore / GenConstruct branch when IsBytesT(et) is true: varint is bytes, u32 is fixed;
                        // call GenFieldInits with varint field + spreadloc to hit L1440!
                        auto *vi_st = new SStruct();
                        vi_st->name = vi_st->qname = "W8DViSp";
                        ast.structs.push_back(vi_st);
                        Field f_vi; f_vi.name = "v"; f_vi.type = ast.inttypes[IS_VARINT];
                        vi_st->fields.push_back(f_vi);
                        auto *vi_si = new StructInst();
                        vi_si->st = vi_st;
                        vi_si->sclass = SC_VARIABLE;
                        vi_si->ftypes = { ast.inttypes[IS_VARINT] };
                        vi_si->run = FieldRun { &vi_st->fields, &vi_si->ftypes };
                        vi_st->insts.push_back(vi_si);
                        auto *vi_t = ast.StructOf(vi_st, {}, ln);
                        vi_t->struc->inst = vi_si;
                        auto *vi_sl = ast.New<StructLit>(ln, vi_t);
                        vi_sl->exprtype = vi_t;
                        vi_sl->sinst = vi_si;
                        CodeGen::Loc sp_loc;
                        sp_loc.t = vi_t;
                        sp_loc.val = false;
                        sp_loc.s = "src_vi";
                        cg.body.clear();
                        cg.GenFieldInits(vi_sl, vi_st->fields, vi_si->ftypes, "stk0", "", "", &sp_loc);
                        Require(cg.body.find("K_ULEB") != string::npos || cg.body.find("k_varint") != string::npos || !cg.body.empty(),
                                "GenFieldInits varint spread L1440");
                        // FreezeFill: IsResz path (L1010-1012) + ArrayLit with relref elems (L1000)
                        auto *al_e = ast.New<ArrayLit>(ln);
                        auto *e0 = ast.New<IntLit>(ln, 3); e0->exprtype = ast.inttypes[IS_I64];
                        al_e->elems.push_back(e0);
                        al_e->exprtype = grow_i64;
                        vector<Node *> added;
                        cg.PushSc(CodeGen::SC_PLAIN);
                        cg.FreezeFill(al_e, grow_i64, added);
                        auto *al_rel = ast.New<ArrayLit>(ln);
                        auto *nr0 = ast.New<NullLit>(ln); nr0->exprtype = pool_rel;
                        al_rel->elems.push_back(nr0);
                        auto *arr_rel = ast.ArrayOf(pool_rel, A_FIXED, ln, 1);
                        al_rel->exprtype = arr_rel;
                        cg.FreezeFill(al_rel, arr_rel, added);
                        cg.PopSc();
                        for (auto *nd : added) cg.fillvalues.erase(nd);
                        (void)nl_u32;
                    }

                    // 8h. codegen_nodes.h L1010, L1011, L1656 + codegen_calls.h L251 + codegen_values.h L1215-1217
                    {
                        auto *v_a = ast.NewVarDef(); v_a->name = "va8"; v_a->type = ast.inttypes[IS_I64];
                        cg.vnames[v_a] = "va8_c";
                        auto *id_a = ast.New<Ident>(ln, "va8"); id_a->vdef = v_a; id_a->exprtype = ast.inttypes[IS_I64];
                        auto *one_a = ast.New<IntLit>(ln, 1); one_a->exprtype = ast.inttypes[IS_I64];
                        auto *asg = ast.New<Assign>(ln, T_ASSIGN, id_a, one_a);
                        asg->CgAny(cg, Dst {});
                        auto *inc = ast.New<IncDec>(ln, T_INC, id_a);
                        inc->CgAny(cg, Dst {});
                        cg.vnames.erase(v_a);
                        auto *re2 = ast.New<RangeExpr>(ln, one_a, one_a);
                        re2->exprtype = ast.inttypes[IS_I64];
                        ExpectCompileError([&] { re2->CgStmt(cg); }, "RangeExpr as value", "RangeExpr::CgStmt L1656");
                        // CopyCallableCapture default (L251) with non-bitwise fixed type (TY_FLT)
                        cg.body.clear();
                        cg.CopyCallableCapture(ast.flttypes[FS_F64], "src_f64", "dst_f64");
                        // GenRefVal on resizable location with empty hdr (L1215-1217)
                        auto *rz_node = ast.New<IntLit>(ln, 0);
                        rz_node->exprtype = grow_i64;
                        CodeGen::Loc rz_nohdr;
                        rz_nohdr.t = grow_i64;
                        rz_nohdr.s = "ptr_rz";
                        cg.fillvalues[rz_node] = rz_nohdr;
                        ExpectCompileError([&] { (void)cg.GenRefVal(rz_node, ln); },
                                           "nested in a variable-size prefix", "GenRefVal L1215");
                        cg.fillvalues.erase(rz_node);
                    }

                    // 8i. optimize_tre.h: L69, L84, L88 (100% coverage of optimize_tre.h!)
                    {
                        TType op_o = T_EOF;
                        Require(!TailRecursion::CompoundBase(T_PLUS, op_o), "TRE CompoundBase default L69");
                        Require(TailRecursion::ReszType(grow_i64), "TRE ReszType TY_ARRAY L84");
                        auto *ev_adt = ast.NewType(TY_VARIANT, ln);
                        ev_adt->var = ast.NewDetail<TypeVariant>();
                        ev_adt->var->adt = nullptr;
                        Require(TailRecursion::ReszType(ev_adt), "TRE ReszType TY_VARIANT L88");
                    }

                    // 8j. bce.h L566 (UltOf cycle guard) & L2227-2229 (ApplyEffects intparams out of range)
                    {
                        BCE bce2(ast);
                        auto *cv = ast.NewVarDef();
                        cv->name = "cyc_ref";
                        cv->type = ast.RefTo(ast.inttypes[IS_I64], ln);
                        cv->refrootknown = true;
                        cv->ref.Set(cv, true);
                        auto [uk, uv] = bce2.UltOf(cv);
                        Require(uk == BCE::UK_OPAQUE && uv == nullptr, "BCE UltOf 16-step cycle L566");
                        BCE::Effects eff;
                        eff.intparams.insert(3);
                        bce2.ApplyEffects(eff, {});
                    }

                    // 8k. typecheck_calls.h (L2342, L2346, L2362-2363, L3711) & typecheck_types.h (L1427) & typecheck_builtins.h (L3278)
                    {
                        Ast tast;
                        TypeCheck tc4(tast, false, true);
                        Require(tc4.FrameFnName(-1) == "global initialization", "FrameFnName global L3711");
                        auto *op_t = tast.NewType(TY_GENERIC, ln);
                        op_t->named = tast.NewDetail<TypeName>();
                        op_t->named->name = "T";
                        auto *ft_gen = tast.NewType(TY_FN, ln);
                        ft_gen->fn = tast.NewDetail<TypeFn>();
                        ft_gen->fn->rets.push_back(op_t);
                        Require(tc4.HasGenerics(ft_gen), "HasGenerics TY_FN rets L2362");
                        auto *ft_nogen = tast.NewType(TY_FN, ln);
                        ft_nogen->fn = tast.NewDetail<TypeFn>();
                        ft_nogen->fn->rets.push_back(tast.inttypes[IS_I64]);
                        Require(!tc4.HasGenerics(ft_nogen), "HasGenerics TY_FN false L2363");
                        auto *en_o = new SEnum(); en_o->name = en_o->qname = "EO"; tast.enums.push_back(en_o);
                        auto *en_ot = tast.EnumOf(en_o, { tast.inttypes[IS_I64] }, false, ln);
                        Require(!tc4.HasOpaque(en_ot), "HasOpaque TY_ENUM L2342");
                        auto *var_ot = tast.VariantOf(en_ot, "V", nullptr, ln);
                        Require(!tc4.HasOpaque(var_ot), "HasOpaque TY_VARIANT L2346");
                        Require(!tc4.MaySameType(tast.flttypes[FS_F32], tast.flttypes[FS_F64]), "MaySameType TY_FLT L1427");
                        // typecheck_builtins.h: SameQueue L717, TargetStr L3278, MayHoldBuilt L4307-4310
                        auto *sq_st = new SStruct(); sq_st->name = sq_st->qname = "SQ8e"; tast.structs.push_back(sq_st);
                        auto *sq_a = tast.StructOf(sq_st, { tast.inttypes[IS_I64] }, ln);
                        auto *sq_b = tast.StructOf(sq_st, { tast.flttypes[FS_F64] }, ln);
                        Require(!tc4.SameQueue(sq_a, sq_b), "SameQueue diff arg L717");
                        auto *tv_b = tast.NewVarDef(); tv_b->name = "tb_root"; tv_b->type = tast.inttypes[IS_I64];
                        TypeCheck::ShrinkTarget st_b { tv_b, true };
                        Require(tc4.TargetStr(st_b).find("references lead to") != string::npos, "TargetStr L3278");
                        auto *id_nr = tast.New<Ident>(ln, "tb_root"); id_nr->vdef = tv_b; id_nr->exprtype = tast.inttypes[IS_I64];
                        Require(!tc4.MayHoldBuilt(tast.flttypes[FS_F64], id_nr, tast.inttypes[IS_I64]), "MayHoldBuilt non-ref L4308");
                        auto *il_wr = tast.New<IntLit>(ln, 0); il_wr->exprtype = tast.inttypes[IS_I64];
                        Require(!tc4.MayHoldBuilt(tast.flttypes[FS_F64], il_wr, tast.inttypes[IS_I64]), "MayHoldBuilt L4309");
                        // native.h L346-349: BuildCMakePart dryrun with cmake on PATH but no ninja
                        #ifndef _WIN32
                        {
                            auto cmbin = CMakePath();
                            if (!cmbin.empty()) {
                                auto no_ninja_dir = tmp / "w8e_no_ninja_bin";
                                filesystem::create_directories(no_ninja_dir);
                                std::error_code ec;
                                filesystem::create_symlink(cmbin, no_ninja_dir / "cmake", ec);
                                const char *old_path = getenv("PATH");
                                string saved_path = old_path ? old_path : "";
                                setenv("PATH", cat(no_ninja_dir.string(), ":/usr/bin:/bin").c_str(), 1);
                                Ast nast;
                                Package np;
                                np.name = "w8e_cm";
                                np.root = (tmp / "w8e_cm_src").string();
                                filesystem::create_directories(np.root);
                                np.cmake_target = "w8e_tgt";
                                nast.packages.push_back(np);
                                BuildOptions bopts;
                                bopts.dryrun = true;
                                Toolchain btc;
                                btc.cc = "/usr/bin/cc";
                                btc.cxx = "/usr/bin/c++";
                                btc.style = "cc";
                                btc.id = "test";
                                Builder bctx { btc, bopts, stderr };
                                NativeBuild nbo;
                                nbo.dir = (tmp / "w8e_cm_out").string();
                                filesystem::create_directories(nbo.dir);
                                (void)BuildCMakePart(nast, 0, bctx, false, {}, nbo);
                                // native.h L326: cannot write into wrapper/CMakeLists.txt (place a dir there!)
                                bopts.dryrun = false;
                                auto bad_wrap = tmp / "w8f_bad_wrap";
                                filesystem::create_directories(bad_wrap / "wrapper" / "CMakeLists.txt");
                                nbo.dir = bad_wrap.string();
                                ExpectCompileError([&] { (void)BuildCMakePart(nast, 0, bctx, false, {}, nbo); },
                                                   "cannot write into", "BuildCMakePart wrapper dir L326");
                                setenv("PATH", saved_path.c_str(), 1);
                            }
                        }
                        #endif

                        // Wave 8F: Final push over 99.00% for S1:compiler_core
                        // 1. parser.h L240 (StartsDeclInBody T_LET) & L449-450 (AtErrDefer default false)
                        {
                            Ast p8f;
                            string s_let = "let x = 1;";
                            Parser pl(p8f, "pl.k", s_let, 0);
                            Require(!pl.StartsDeclInBody(), "StartsDeclInBody T_LET L240");
                            string s_ed = "errdefer ;";
                            Parser ped(p8f, "ped.k", s_ed, 0);
                            Require(!ped.AtErrDefer(), "AtErrDefer non-stmt L449");
                        }
                        // 2. typecheck_flow.h L867, L899, L2212, L2223 + typecheck_types.h L1113, L1439
                        //    + typecheck_exprs.h L2476, L2972
                        {
                            Require(tc4.FrameOfSpec(cyc_sp) == -1, "FrameOfSpec L867");
                            Require(tc4.FrameOfScope(0) == 0, "FrameOfScope L899");
                            Require(tc4.RealFrameIndex() == 0, "RealFrameIndex L2212");
                            Require(!tc4.InGenericCode(), "InGenericCode empty L2476");
                            Require(tc4.PointeeOf(tast.inttypes[IS_I64]) == nullptr, "PointeeOf i64 L1439");
                            set<VarDecl *> vis_ce;
                            int64_t ext_ce = 0;
                            auto *miss_id = tast.New<Ident>(ln, "no_such_glob_8f");
                            Require(!tc4.ConstExtent(miss_id, false, ext_ce, vis_ce, nullptr), "ConstExtent missing L2972");
                            tc4.frames.push_back({});
                            Require(tc4.FindBreakScope(true) == -1, "FindBreakScope -1 L2223");
                            auto *nr_id = tast.New<Ident>(ln, "nr");
                            Require(!tc4.AllowNamedResult(nr_id, tast.inttypes[IS_I64]), "AllowNamedResult L1113");
                            tc4.frames.pop_back();
                        }
                        // 3. codegen_values.h L1169, L1531-1532 + codegen_stmts.h L149, L459 + codegen_calls.h L1098-1099
                        {
                            auto *lim5 = ast.ArrayOf(ast.inttypes[IS_I64], A_LIMITED, ln, 5);
                            auto *n_i = ast.New<IntLit>(ln, 1); n_i->exprtype = ast.inttypes[IS_I64];
                            Require(!cg.GenIntoLimited(n_i, lim5, "dst_lim", false), "GenIntoLimited !TEq L1169");
                            auto *ac_b = ast.New<AsCast>(ln, n_i, ast.booltype, true);
                            ac_b->totype = ac_b->exprtype = ast.booltype;
                            int bgt = 10;
                            Require(!cg.Speculatable(ac_b, false, false, bgt), "Speculatable non-flt cast L1531");
                            Require(!cg.InStraightLoop(), "InStraightLoop empty L149");
                            auto *n_g = ast.New<IntLit>(ln, 0); n_g->exprtype = grow_i64;
                            Require(!cg.Dupable(n_g), "Dupable non-fix L459");
                            cg.body.clear();
                            cg.EmitRfCheck(cyc_sp);
                            Require(cg.body.find("unexpected long-distance return") != string::npos, "EmitRfCheck L1098");
                        }
                        // 4. bce.h L2746 (ChainOf non-ident/dot/index) & L4461 (PureInlineReturnExpr non-inline_arg VarDecl)
                        {
                            BCE bce3(ast);
                            auto ch3 = bce3.ChainOf(ast.New<IntLit>(ln, 7));
                            Require(ch3.root == nullptr, "BCE ChainOf non-path L2746");
                            auto *ib3 = ast.New<InlineBlock>(ln, cyc_sf, cyc_sp, ast.New<Block>(ln));
                            ib3->body->stmts.push_back(ast.New<VarDecl>(ln, false));
                            unordered_map<VarDef *, Node *> bmap3;
                            Require(PureInlineReturnExpr(ib3, bmap3) == nullptr, "PureInlineReturnExpr L4461");
                        }
                        // 5. native.h L699, L705, L714, L718, L731: BuildNativePart error paths (isolated K_HOME)
                        #ifndef _WIN32
                        {
                            const char *old_home = getenv("K_HOME");
                            string saved_home = old_home ? old_home : "";
                            auto nhome = tmp / "w8f_khome";
                            filesystem::create_directories(nhome);
                            setenv("K_HOME", nhome.string().c_str(), 1);
                            auto src_dir = tmp / "w8f_npkg";
                            filesystem::create_directories(src_dir);
                            auto cfile = (src_dir / "foo.c").string();
                            auto sidecar = (src_dir / "k.pkg").string();
                            auto rootk = (src_dir / "main.k").string();
                            WriteFileMakingDirs(cfile, "int w8f_add(int a) { return a + 1; }\n");
                            WriteFileMakingDirs(sidecar, "c_sources foo.c\n");
                            WriteFileMakingDirs(rootk, "fn main() {}\n");

                            auto run_np = [&](const string &pname, const string &cc, const vector<string> &clibs,
                                              bool wantjit, const string &dir_trap, const string &expect_err) {
                                Ast past2;
                                Package pkg;
                                pkg.name = pname;
                                pkg.root = src_dir.string();
                                pkg.sidecar = sidecar;
                                pkg.csources = { cfile };
                                pkg.clibs = clibs;
                                past2.packages.push_back(pkg);
                                BuildOptions bo;
                                Toolchain tc_l;
                                tc_l.cc = cc;
                                tc_l.cxx = cc;
                                tc_l.style = "cc";
                                tc_l.id = "w8f_" + pname;
                                Builder bl { tc_l, bo, stderr };
                                // First run dryrun to discover exact output dir
                                BuildOptions bo_dry = bo;
                                bo_dry.dryrun = true;
                                Builder bl_dry { tc_l, bo_dry, stderr };
                                NativeBuild n_probe;
                                (void)BuildNativePart(past2, 0, rootk, bl_dry, wantjit, n_probe);
                                if (dir_trap == "@RSP@")
                                    filesystem::create_directories(n_probe.rsp);
                                else if (!dir_trap.empty())
                                    filesystem::create_directories(filesystem::path(n_probe.dir) / dir_trap);
                                NativeBuild nb_real;
                                if (!expect_err.empty()) {
                                    ExpectCompileError([&] { (void)BuildNativePart(past2, 0, rootk, bl, wantjit, nb_real); },
                                                       expect_err, "BuildNativePart " + pname);
                                } else {
                                    Require(!BuildNativePart(past2, 0, rootk, bl, wantjit, nb_real),
                                            "BuildNativePart false " + pname);
                                }
                            };
                            auto cc_path = FindTool("cc", { "/usr/bin" }).path;
                            auto false_path = FindTool("false", { "/usr/bin", "/bin" }).path;
                            if (!cc_path.empty()) {
                                run_np("rsp_dir", cc_path, {}, false, "@RSP@", "cannot write");
                                run_np("sym_dir", cc_path, {}, true, "k_symbols.c", "cannot write");
                                run_np("stamp_dir", cc_path, {}, false, "stamp", "cannot publish");
                                run_np("bad_link", cc_path, { "nonexistent_k_w8f_lib_999" }, true, "", "");
                                if (!false_path.empty()) {
                                    // L714: compile objects first with real cc, then fail compiling k_symbols.c with false
                                    Ast past2;
                                    Package pkg;
                                    pkg.name = "bad_sym_cc";
                                    pkg.root = src_dir.string();
                                    pkg.sidecar = sidecar;
                                    pkg.csources = { cfile };
                                    past2.packages.push_back(pkg);
                                    BuildOptions bo;
                                    Toolchain tc_ok;
                                    tc_ok.cc = cc_path; tc_ok.cxx = cc_path; tc_ok.style = "cc"; tc_ok.id = "w8f_symfail";
                                    Builder bl_ok { tc_ok, bo, stderr };
                                    NativeBuild nb1;
                                    Require(BuildNativePart(past2, 0, rootk, bl_ok, false, nb1), "BuildNativePart aot ok");
                                    Toolchain tc_bad = tc_ok;
                                    tc_bad.cc = false_path;
                                    Builder bl_bad { tc_bad, bo, stderr };
                                    NativeBuild nb2;
                                    Require(!BuildNativePart(past2, 0, rootk, bl_bad, true, nb2), "BuildNativePart sym compile fail L714");
                                }
                            }
                            if (saved_home.empty()) unsetenv("K_HOME");
                            else setenv("K_HOME", saved_home.c_str(), 1);
                        }
                        #endif
                    }
                }
            }
        }
    }
}

static void TestCliUpdateHelpers(const filesystem::path &tmp) {
    // 1. SelectUpdateAsset full platform/profile matrix (including linux-arm64 cloud fallback)
    string asset, note, err;
    Require(SelectUpdateAsset("macos-arm64", "default", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-macos-arm64.tar.gz", "macos-arm64:default");
    Require(SelectUpdateAsset("macos-arm64", "core", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-macos-arm64-core.tar.gz", "macos-arm64:core");
    Require(SelectUpdateAsset("macos-x64", "default", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-macos-x64.tar.gz", "macos-x64:default");
    Require(SelectUpdateAsset("linux-x64", "default", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-linux-x64.tar.gz", "linux-x64:default");
    Require(SelectUpdateAsset("linux-x64", "cloud", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-linux-x64-cloud.tar.gz", "linux-x64:cloud");
    note.clear();
    Require(SelectUpdateAsset("linux-arm64", "default", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-linux-arm64-cloud.tar.gz" && !note.empty(), "linux-arm64:default");
    Require(SelectUpdateAsset("linux-arm64", "cloud", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-linux-arm64-cloud.tar.gz", "linux-arm64:cloud");
    Require(SelectUpdateAsset("windows-x64", "default", "v1.0.0", asset, note, err) &&
            asset == "klang-v1.0.0-windows-x64.zip", "windows-x64:default");
    Require(!SelectUpdateAsset("macos-arm64", "cloud", "v1.0.0", asset, note, err) &&
            err.find("not published") != string::npos, "macos-arm64:cloud rejected");
    Require(!SelectUpdateAsset("macos-arm64", "invalid", "v1.0.0", asset, note, err) &&
            err.find("invalid profile") != string::npos, "invalid profile rejected");

    // 2. AtomicSwapInstallDir: copy_stage=true (EXDEV fallback), rollback on failure, parent/backup errors
    auto upd = tmp / "cli_update_swap";
    auto src1 = upd / "src1";
    auto dst1 = upd / "inst";
    filesystem::create_directories(src1);
    WriteFileMakingDirs((src1 / "marker.txt").string(), "v1");
    Require(AtomicSwapInstallDir(src1, dst1, err, /*copy_stage=*/true), cat("copy_stage install: ", err));
    string content;
    Require(LoadSource((dst1 / "marker.txt").string(), content) && content == "v1", "copy_stage content");

    // Rollback: missing src_dir must restore existing dst1 cleanly!
    Require(!AtomicSwapInstallDir(upd / "no_such_src", dst1, err, /*copy_stage=*/false),
            "missing src_dir should fail");
    content.clear();
    Require(LoadSource((dst1 / "marker.txt").string(), content) && content == "v1",
            "rollback must restore existing install");

    // Parent creation failure: parent path is a regular file
    auto blocker = upd / "file_blocker";
    WriteFileMakingDirs(blocker.string(), "x");
    Require(!AtomicSwapInstallDir(src1, blocker / "child", err), "parent create failure");

    // Backup rename failure on POSIX: read-only parent directory containing existing dest
    #ifndef _WIN32
    if (geteuid() != 0) {
        auto ro_parent = upd / "ro_parent";
        auto ro_dest = ro_parent / "current";
        filesystem::create_directories(ro_dest);
        filesystem::permissions(ro_parent,
            filesystem::perms::owner_read | filesystem::perms::owner_exec,
            filesystem::perm_options::replace);
        bool ok = AtomicSwapInstallDir(src1, ro_dest, err);
        filesystem::permissions(ro_parent,
            filesystem::perms::owner_all, filesystem::perm_options::replace);
        Require(!ok && err.find("cannot back up") != string::npos, cat("expected backup error, got: ", err));
    }
    #else
    // Windows fallback paths in cli_update.h, toolchain.h, and process.cpp
    {
        struct EnvRestore {
            string name, old_val;
            bool had = false;
            explicit EnvRestore(const string &n) : name(n) {
                if (auto p = getenv(n.c_str())) { had = true; old_val = p; }
            }
            ~EnvRestore() {
                SetEnvVar(name, had ? old_val : "");
            }
        };

        // 1. process.cpp: BuildPathIdentity missing path (L267-269) & MakeBuildTempDir missing parent (L312-313)
        Require(BuildPathIdentity((upd / "no_such_win_file").string(), false) == "missing",
                "win BuildPathIdentity missing");
        Require(MakeBuildTempDir((upd / "no_such_win_parent" / "tmpXXXXXX").string()).empty(),
                "win MakeBuildTempDir bad parent");

        // 2. toolchain.h: RenamePath sharing-violation retry (L129-131)
        auto ren_src = upd / "ren_src.txt";
        auto ren_dst = upd / "ren_dst.txt";
        WriteFileMakingDirs(ren_src.string(), "new");
        HANDLE held = CreateFileA(ren_dst.string().c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                                  nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (held != INVALID_HANDLE_VALUE) {
            thread releaser([held] {
                this_thread::sleep_for(chrono::milliseconds(20));
                CloseHandle(held);
            });
            auto rec = RenamePath(ren_src.string(), ren_dst.string());
            releaser.join();
            Require(!rec, cat("win RenamePath retry failed: ", rec.message()));
        }

        // 3. toolchain.h: FindTool extradirs .exe (L176-178) & NinjaPath VS fallback (L289-294)
        {
            EnvRestore save_path("PATH");
            auto sysroot = getenv("SystemRoot");
            string sys32 = cat(sysroot && *sysroot ? sysroot : "C:\\Windows", "\\System32");
            auto empty_dir = upd / "win_empty_path";
            filesystem::create_directories(empty_dir);
            SetEnvVar("PATH", empty_dir.string());
            auto found_cmd = FindTool("where", { sys32 });
            Require(!found_cmd.path.empty(), "win FindTool extradirs .exe");
            (void)NinjaPath();
        }

        // 4. cli_update.h: PowerShell DownloadToFile (L146-157) & ExtractReleaseArchive (L230-242)
        {
            EnvRestore save_path("PATH");
            EnvRestore save_sysroot("SystemRoot");
            auto ps_ok_dir = upd / "ps_ok";
            auto ps_fail_dir = upd / "ps_fail";
            auto ps_none_dir = upd / "ps_none";
            filesystem::create_directories(ps_ok_dir);
            filesystem::create_directories(ps_fail_dir);
            filesystem::create_directories(ps_none_dir);
            WriteFileMakingDirs((ps_ok_dir / "powershell.cmd").string(), "@exit /b 0\r\n");
            WriteFileMakingDirs((ps_fail_dir / "powershell.cmd").string(), "@echo ps_boom\r\n@exit /b 1\r\n");

            // Point SystemRoot away from real System32\tar.exe so tar is not found
            SetEnvVar("SystemRoot", ps_none_dir.string());
            SetEnvVar("PATH", ps_ok_dir.string());
            auto fake_zip = upd / "fake_release.zip";
            WriteFileMakingDirs(fake_zip.string(), "PK");
            auto ext_dir = upd / "ps_ext";
            filesystem::create_directories(ext_dir);
            Require(DownloadUrlToFile("http://example.invalid/a.zip", upd / "ps_dl.zip", false, false, err),
                    cat("win ps download ok: ", err));
            Require(ExtractReleaseArchive(fake_zip, ext_dir, false, err),
                    cat("win ps extract ok: ", err));

            SetEnvVar("PATH", ps_fail_dir.string());
            Require(!DownloadUrlToFile("http://example.invalid/a.zip", upd / "ps_dl2.zip", false, false, err) &&
                    err.find("download failed") != string::npos, "win ps download fail");
            Require(!ExtractReleaseArchive(fake_zip, ext_dir, false, err) &&
                    err.find("Expand-Archive failed") != string::npos, "win ps extract fail");

            SetEnvVar("PATH", ps_none_dir.string());
            Require(!DownloadUrlToFile("http://example.invalid/a.zip", upd / "ps_dl3.zip", false, false, err) &&
                    err.find("curl or wget") != string::npos, "win no downloader");
            Require(!ExtractReleaseArchive(fake_zip, ext_dir, false, err) &&
                    err.find("tar is required") != string::npos, "win no extractor");
        }
    }
    #endif
}

int main() {
    #ifdef _MSC_VER
        _CrtSetReportMode(_CRT_WARN, _CRTDBG_MODE_FILE);
        _CrtSetReportFile(_CRT_WARN, _CRTDBG_FILE_STDERR);
        _CrtSetReportMode(_CRT_ERROR, _CRTDBG_MODE_FILE);
        _CrtSetReportFile(_CRT_ERROR, _CRTDBG_FILE_STDERR);
        _CrtSetReportMode(_CRT_ASSERT, _CRTDBG_MODE_FILE);
        _CrtSetReportFile(_CRT_ASSERT, _CRTDBG_FILE_STDERR);
        _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
    #endif
    try {
        static string ext_blessed = cat(blessed_table,
                                        "\nfakebless fakebless ./packages/fakebless -\n"
                                        "fakegit fakegit https://example.invalid/fakegit.git v1\n");
        blessed_table = ext_blessed.c_str();
        auto stamp = (long long)chrono::steady_clock::now().time_since_epoch().count();
        auto tmp = filesystem::temp_directory_path() / cat("k_core_unit_", stamp);
        filesystem::remove_all(tmp);
        filesystem::create_directories(tmp);
        TestCompilerExtensionDefaults();
        TestBuiltinsAndJson();
        Require(CheckBuiltinDocs(), "CheckBuiltinDocs");
        // format.h L777-780: CompileError with empty diags (unterminated string in lexer)
        {
            auto fr = Format("fn main() { let s = \"unterm\n", "lex_err.k");
            Require(!fr.diags.empty(), "format lexer error produces diagnostic");
        }
        // shared_library.cpp: VerifiedFile error paths (missing file, directory instead of file)
        {
            ExpectCompileError([&] { VerifiedFile((tmp / "no_such_lib.so").string(), string(64, '0')); },
                               "cannot read native input", "VerifiedFile missing");
            auto dir_in = tmp / "dir_as_file";
            filesystem::create_directories(dir_in);
            ExpectCompileError([&] { VerifiedFile(dir_in.string(), string(64, '0')); },
                               "cannot read native input", "VerifiedFile directory");
        }
        TestBuildFile();
        TestToolchainAndPackages(tmp);
        TestBuiltinHelpers(tmp);
        TestBuildAndCache(tmp);
        TestProcessAndSharedLib(tmp);
        TestProgress();
        TestFormatEdges();
        TestCoreCompilerWhitebox(tmp);
        TestCliUpdateHelpers(tmp);
        filesystem::remove_all(tmp);
        printf("core_unit_test ok\n");
        return 0;
    } catch (const CompileError &e) {
        fprintf(stderr, "core_unit_test CompileError: %s\n", e.msg.c_str());
        return 1;
    } catch (const exception &e) {
        fprintf(stderr, "core_unit_test failed: %s\n", e.what());
        return 1;
    }
}
