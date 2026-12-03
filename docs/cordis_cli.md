# Cordis CLI framework

Cordis supplies an optional, statically composed CLI component for K applications. Define the command tree and option metadata once. The same definitions drive parsing, validation, usage, and completion.

## Try it

Run the example from a source checkout or a Cordis release layout.

```sh
k run --offline extensions/cordis/examples/cli_demo.k -- \
  --format=json -vv release check app --mode full --label stable

k build --offline -O1 -o cordis-cli-demo extensions/cordis/examples/cli_demo.k
./cordis-cli-demo help release check
./cordis-cli-demo --version
```

Use `import cordis_cli;` with a compiler built with `-DK_ENABLE_CORDIS=ON`. Cordis locates the module through its compiler extension. A pure-core compiler can use `import cordis_cli from "/path/to/extensions/cordis/pkg";` to select the same component explicitly. Cordis release archives and the `cordis` CMake install component include the sources. The framework is compiled into the application and uses K's ordinary build and cache.

## Define an application

```klang
import std;
import os;
import cordis_cli;

fn main() {
    let commands = [
        cordis_cli::Command { name: "work", summary: "Inspect jobs.", require_subcommand: true },
        cordis_cli::Command {
            name: "show", alias: "s", summary: "Show a job.",
            arguments: "<NAME>", min_args: 1, max_args: 1,
        },
    ];
    let flags = [
        cordis_cli::Flag {
            command: 1, name: "limit", short: 'n', kind: cordis_cli::INTEGER,
            value_name: "N", summary: "Maximum entries", default_value: "10", has_default: true,
        },
    ];
    var app = cordis_cli::App { commands: commands[..], flags: flags[..], version: "1.0.0" };
    let argv = args();
    let status = cordis_cli::run(app, argv[1..]) { spec, call =>
        let limit, _ = cordis_cli::get_int(spec, call, 0);
        print(call.positionals[0], " limit=", limit);
        0
    };
    exit(status);
}
```

The public contract is `cordis_cli::API_VERSION` version 1. Command index 0 is the app. Each child names the index of an earlier parent. Names and aliases are unique among siblings. A command declares positional bounds and may select `passthrough` to forward all tokens after its first positional. Set `passthrough_after` to a higher positional count to accept options before a later positional. Set `max_args = -1` for a variadic tail.

Flags are local to their owning command or inherited by descendants when `inherit = true`. Long and short names must be unique in the scope where they are visible. Use `SWITCH`, `TEXT`, `INTEGER` (signed 64-bit decimal), or `CHOICE` (pipe-separated tokens). A flag can be repeatable, required, or have a validated default. `get` returns the last occurrence or the default. Pass an occurrence index to read a specific value in input order. `count` counts explicit occurrences, and `get_bool` and `get_int` provide typed access.

A command can set `option_scope` to the index of an earlier sibling to use the options declared by that sibling. The options are also available in help and completion for both commands.

The parser accepts `--name value`, `--name=value`, `-n 5`, `-n5`, short switch clusters such as `-vv`, and `--switch=false`. `--` ends option parsing. Use the attached long form for a text value that starts with a dash, for example `--filter=-name`. Set `allow_dash_value` on an option to also accept a separate value starting with a single dash. Commands that require a child validate the full path before running the handler.

Set `allow_dash_positionals` on the app to treat single-dash tokens after a command as positionals when they do not start with a declared short flag. `-h` still requests help.

## Output and validation

`run` handles `-h`, `--help`, `help COMMAND...`, and `--version` before calling the handler. Help and version go to stdout. Usage errors go to stderr and return 2. Invalid application definitions return 1. The handler's exit code passes through unchanged. Applications choose their own output contracts, including whether to offer JSON.

Call `parse(app, argv, invocation)` in a test or alternate front end. Pass only the arguments after the executable name. Inspect `invocation.action`, `command`, and `positionals` on success. On failure `invocation.code` is a machine-readable category and `invocation.error` contains readable text. The parsed values borrow the metadata and original arguments for the lifetime of the invocation. Diagnostic output names the faulty option and avoids printing its supplied value.

For separate parsing and execution, `report` prints a failed invocation and `render_action` prints a successful built-in action.

## Completion

Generate the script from the built executable. Scripts request context-aware candidates from the same command and option definitions.

```sh
./cordis-cli-demo completion bash
./cordis-cli-demo completion zsh
./cordis-cli-demo completion fish
```

Bash users can source the generated script. Zsh users can add it to their `fpath` as `_cordis-cli-demo` and run `compinit`, or source it after `compinit`. Fish users can put the script in `~/.config/fish/completions/cordis-cli-demo.fish`.

Use `ctest --test-dir build-cordis -R '^cordis_cli_framework$' --output-on-failure` in a Cordis build configured with `-DK_BUILD_CORDIS_TESTS=ON`. The checks execute both the JIT example and a built binary.

## Design references

[Command Line Interface Guidelines](https://clig.dev/) · [Cobra global and local flags](https://cobra.dev/docs/how-to-guides/working-with-flags/) · [clap subcommands and validation](https://docs.rs/clap/latest/clap/_derive/_tutorial/index.html)
