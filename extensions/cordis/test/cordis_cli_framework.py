#!/usr/bin/env python3
"""Contract checks for the optional Cordis K application CLI component."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def invoke(command, arguments=(), *, status=0, env=None, cwd=None):
    result = subprocess.run(
        [*map(str, command), *arguments], cwd=cwd, env=env,
        capture_output=True, text=True, timeout=40,
    )
    assert result.returncode == status, (
        command, arguments, result.returncode, result.stdout, result.stderr
    )
    return result


def exercise(command, *, cwd, env):
    def call(*args, status=0):
        result = invoke(command, args, status=status, cwd=cwd, env=env)
        if status == 0:
            assert not result.stderr, result.stderr
        else:
            assert result.stdout == "", result.stdout
        return result.stdout, result.stderr

    assert call("--version")[0] == "cordis-cli-demo 1.0.0\n"
    assert "release (r)" in call("--help")[0]
    assert "Usage: cordis-cli-demo release check" in call("help", "r", "c")[0]
    assert "Usage: cordis-cli-demo release check" in call("--format=json", "help", "r", "c")[0]
    assert "--mode" in call("release", "check", "-h")[0]
    assert "--local" not in call("release", "check", "--help")[0]
    assert "default: 8080" in call("release", "check", "--help")[0]
    assert "Examples:" in call("release", "check", "--help")[0]
    assert call("release", "check", "app")[0] == "app mode=quick port=8080 verbosity=0\n"
    good = call("--format=json", "-vv", "r", "c", 'a "b"', "--mode", "full",
                "-p", "-9223372036854775808", "-lone", "--label=two words", "--dry-run")[0]
    assert json.loads(good) == {
        "mode": "full", "port": -9223372036854775808, "name": 'a "b"',
        "verbosity": 2, "dry_run": True, "labels": ["one", "two words"],
    }
    assert json.loads(call("r", "c", "app", "-fjson", "--dry-run=false")[0])["dry_run"] is False
    assert call("output", "--destination=-")[0] == "-\n"
    assert call("output", "--destination", "")[0] == "\n"
    assert call("echo", "--", "--help", "two words", "")[0] == "--help\ntwo words\n\n"
    assert call("echo", "git", "--flag")[0] == "git\n--flag\n"
    assert "--prefix" in call("forward", "--help")[0]
    assert call("forward", "-task", "--prefix", "-literal", "git", "--help", "")[0] == (
        "-literal\n-task\ngit\n--help\n\n"
    )

    failures = [
        ([], "subcommand is required"),
        (["relase"], "Did you mean 'release'?"),
        (["help", "relase"], "Did you mean 'release'?"),
        (["release", "check"], "missing positional arguments"),
        (["release", "check", "a", "b"], "too many positional arguments"),
        (["release", "check", "app", "--mdoe=private-value"], "Did you mean '--mode'?"),
        (["release", "check", "app", "--mode=private-value"], "Choose one of: quick|full"),
        (["release", "check", "app", "--mode", "--label", "private-value"], "option needs a value"),
        (["release", "check", "app", "--port=9223372036854775808"], "expected a signed integer"),
        (["release", "check", "app", "--dry-run=private-value"], "expected true or false"),
        (["release", "check", "app", "--port", "1", "-p", "2"], "can only be used once"),
        (["--format", "text", "release", "check", "app", "--format=json"], "can only be used once"),
        (["release", "--local", "check", "app"], "parent option is local"),
        (["output"], "required option is missing"),
        (["completion", "other"], "usage: completion"),
    ]
    for args, message in failures:
        _, err = call(*args, status=2)
        assert message in err and "Try 'cordis-cli-demo" in err, err
        assert "private-value" not in err, err

    assert call("__complete", "r", "c", "--mo")[0] == "--mode\n"
    assert call("__complete", "release", "check", "--mode", "f")[0] == "full\n"
    assert call("__complete", "release", "check", "--mode=f")[0] == "--mode=full\n"
    assert call("__complete", "release", "check", "--mode", "full", "--mo")[0] == ""
    assert call("__complete", "release", "check", "--mode", "full", "--mode=f")[0] == ""
    assert call("__complete", "release", "--local", "c")[0] == ""
    assert call("__complete", "release", "check", "--", "--mo")[0] == ""
    assert call("__complete", "help", "release", "c")[0] == "check\nc\n"
    assert call("__complete", "completion", "z")[0] == "zsh\n"
    assert call("__complete", "forward", "task", "--pre")[0] == "--prefix\n"
    assert call("__complete", "forward", "task", "git", "--pre")[0] == ""
    assert call("__complete", "")[0].startswith("release\nr\n")
    for shell in ("bash", "zsh", "fish"):
        script = call("completion", shell)[0]
        assert "cordis-cli-demo __complete" in script


def shell_checks(binary, root, env):
    if os.name == "nt":
        return
    shell_env = {**env, "PATH": str(binary.parent) + os.pathsep + env["PATH"]}
    for shell in ("bash", "zsh", "fish"):
        exe = shutil.which(shell)
        if not exe:
            continue
        source = root / f"completion.{shell}"
        source.write_text(invoke([binary], ("completion", shell), env=env).stdout, encoding="utf-8")
        invoke([exe, "-n", source], env=shell_env)
        if shell == "bash":
            result = invoke(
                [exe, "-c",
                 'source "$1"; COMP_WORDS=(cordis-cli-demo r c --mode f); '
                 'COMP_CWORD=4; _cordis_cordis_cli_demo; printf "%s\n" "${COMPREPLY[@]}"; '
                 'COMP_WORDBREAKS=" ="; COMP_WORDS=(cordis-cli-demo r c --mode = f); '
                 'COMP_CWORD=5; _cordis_cordis_cli_demo; printf "%s\n" "${COMPREPLY[@]}"',
                 "bash", source], env=shell_env,
            )
            assert result.stdout == "full\nfull\n", result.stdout
        elif shell == "zsh":
            result = invoke(
                [exe, "-c",
                 'compdef() { :; }; compadd() { shift; printf "%s\n" "$@"; }; '
                 'source "$1"; words=(cordis-cli-demo r c --mode f); '
                 'CURRENT=5; _cordis_cordis_cli_demo',
                 "zsh", source], env=shell_env,
            )
            assert result.stdout == "full\n", result.stdout
        else:
            result = invoke(
                [exe, "-c",
                 'source "$argv[1]"; complete -C "cordis-cli-demo r c --mode f"',
                 source], env=shell_env,
            )
            assert result.stdout.strip() == "full", result.stdout
            result = invoke(
                [exe, "-c", 'source "$argv[1]"; complete -C "cordis-cli-demo rel"', source],
                env=shell_env,
            )
            assert result.stdout.strip() == "release", result.stdout


def main():
    compiler, example = (Path(value).resolve() for value in sys.argv[1:3])
    standalone = sys.argv[3].upper() in {"1", "ON", "TRUE"}
    coverage_dir = Path(sys.argv[4]).resolve() if len(sys.argv) > 4 else None
    with tempfile.TemporaryDirectory(prefix="cordis-cli-") as directory:
        root = Path(directory).resolve()
        env = {**os.environ, "K_HOME": str(root / "home")}
        binary_dir = coverage_dir if coverage_dir is not None else root
        binary_dir.mkdir(parents=True, exist_ok=True)
        suffix = ".exe" if os.name == "nt" else ""
        binary = binary_dir / ("cordis-cli-demo" + suffix)
        jit = [compiler, "run", "--offline", example, "--"]
        exercise(jit, cwd=root, env=env)
        native_env = env.copy()
        build = [compiler, "build", "--offline"]
        if coverage_dir is not None:
            native_env["K_HOME"] = str(coverage_dir.parent / "k_cordis_cli_home")
            build.extend(["--coverage", "--cc", "clang"])
        else:
            build.append("-O1")
        invoke([*build, "-o", binary, example], cwd=root, env=native_env)
        exercise([binary], cwd=root, env=native_env)
        shell_checks(binary, root, native_env)

        pkg = (example.parent / "../pkg").resolve().as_posix()
        schema = root / "schema.k"
        schema.write_text(
            f'import cordis_cli from "{pkg}";\n' + r'''
fn main() {
    let commands = [cordis_cli::Command { name: "example" }];
    let flags = [
        cordis_cli::Flag { name: "limit", kind: cordis_cli::INTEGER, default_value: "5", has_default: true },
    ];
    var app = cordis_cli::App { commands: commands[..], flags: flags[..] };
    var invocation = cordis_cli::Invocation {};
    let bad = ["--limit=bad"];
    let good = ["--limit=16"];
    if cordis_cli::parse(app, bad[..], invocation) || invocation.code != "invalid_value" { exit(1); }
    if !cordis_cli::parse(app, good[..], invocation) || invocation.code != "" || invocation.error.len != 0 { exit(1); }
    let limit, ok = cordis_cli::get_int(app, invocation, 0);
    if !ok || limit != 16 { exit(1); }
    let conflict = [cordis_cli::Flag { name: "limit" }, cordis_cli::Flag { name: "limit" }];
    var invalid = cordis_cli::App { commands: commands[..], flags: conflict[..] };
    if cordis_cli::parse(invalid, good[..], invocation) || invocation.code != "invalid_schema" { exit(1); }
    let status = cordis_cli::run(app, good[..]) { spec, call => 7 };
    exit(status);
}
''', encoding="utf-8",
        )
        invoke([compiler, "run", "--offline", schema], status=7, cwd=root, env=env)
        if coverage_dir is not None:
            schema_bin = coverage_dir / ("cordis-cli-schema" + suffix)
            invoke([*build, "-o", schema_bin, schema], cwd=root, env=native_env)
            invoke([schema_bin], status=7, cwd=root, env=native_env)

        if not standalone:
            discovered = root / "discovered.k"
            discovered.write_text(
                example.read_text(encoding="utf-8").replace(
                    'import cordis_cli from "../pkg";', "import cordis_cli;"
                ), encoding="utf-8",
            )
            result = invoke([compiler, "run", "--offline", discovered, "--", "--version"], cwd=root, env=env)
            assert result.stdout == "cordis-cli-demo 1.0.0\n"
    print("Cordis CLI framework JIT and native contracts passed")


if __name__ == "__main__":
    main()
