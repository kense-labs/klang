// Run with k run --offline cli_demo.k -- release check app --mode full.
import std;
import os;
import json;
import cordis_cli from "../pkg";

let FORMAT:  i64 = 0;
let VERBOSE: i64 = 1;
let MODE:    i64 = 2;
let PORT:    i64 = 3;
let LABEL:   i64 = 4;
let OUTPUT:  i64 = 5;
let LOCAL:   i64 = 6;
let DRY_RUN: i64 = 7;
let PREFIX:  i64 = 8;

fn execute(app: cordis_cli::App&, inv: cordis_cli::Invocation&) -> i64 {
    if inv.command == 4 || inv.command == 5 {
        if cordis_cli::count(inv, PREFIX) > 0 { print(cordis_cli::get(app, inv, PREFIX)); }
        for arg in inv.positionals { print(arg); }
        return 0;
    }
    if inv.command == 3 {
        print(cordis_cli::get(app, inv, OUTPUT));
        return 0;
    }
    let port, _ = cordis_cli::get_int(app, inv, PORT);
    let mode = cordis_cli::get(app, inv, MODE);
    let verbosity = cordis_cli::count(inv, VERBOSE);
    if cordis_cli::get(app, inv, FORMAT) == "json" {
        var out: u8[>..] = [];
        out.append("{\"name\":");
        json::format_string(out, inv.positionals[0]);
        out.append(",\"mode\":");
        json::format_string(out, mode);
        format(out, ",\"port\":", port, ",\"verbosity\":", verbosity, ",\"dry_run\":",
               if cordis_cli::get_bool(app, inv, DRY_RUN) { "true" } else { "false" }, ",\"labels\":[");
        for i in cordis_cli::count(inv, LABEL) {
            if i > 0 { out.push(','); }
            json::format_string(out, cordis_cli::get(app, inv, LABEL, i));
        }
        out.append("]}\n");
        write_stdout(out);
    } else {
        print(inv.positionals[0], " mode=", mode, " port=", port, " verbosity=", verbosity);
    }
    return 0;
}

fn main() {
    let commands: cordis_cli::Command[6] = [
        cordis_cli::Command { name: "cordis-cli-demo", summary: "Inspect a release.", require_subcommand: true },
        cordis_cli::Command { name: "release", alias: "r", summary: "Manage release checks.", require_subcommand: true },
        cordis_cli::Command { name: "check", alias: "c", parent: 1, summary: "Inspect a named release.",
                             arguments: "<NAME>", min_args: 1, max_args: 1,
                             examples: "  cordis-cli-demo --format json release check app --mode full" },
        cordis_cli::Command { name: "output", summary: "Print a destination." },
        cordis_cli::Command { name: "echo", summary: "Forward command arguments.", arguments: "<ARG>...",
                             min_args: 1, max_args: -1, passthrough: true },
        cordis_cli::Command { name: "forward", summary: "Accept options after the first argument.",
                             arguments: "<NAME> [COMMAND [ARG...]]", min_args: 1, max_args: -1,
                             passthrough: true, passthrough_after: 2, option_scope: 4 },
    ];
    let flags: cordis_cli::Flag[9] = [
        cordis_cli::Flag { name: "format", short: 'f', kind: cordis_cli::CHOICE, choices: "text|json",
                          summary: "Output format", default_value: "text", has_default: true, inherit: true },
        cordis_cli::Flag { name: "verbose", short: 'v', summary: "Increase verbosity", repeatable: true, inherit: true },
        cordis_cli::Flag { name: "mode", short: 'm', kind: cordis_cli::CHOICE, choices: "quick|full",
                          command: 2, summary: "Select check depth", default_value: "quick", has_default: true },
        cordis_cli::Flag { name: "port", short: 'p', kind: cordis_cli::INTEGER, command: 2,
                          value_name: "PORT", default_value: "8080", has_default: true },
        cordis_cli::Flag { name: "label", short: 'l', kind: cordis_cli::TEXT, command: 2, repeatable: true },
        cordis_cli::Flag { name: "destination", short: 'd', kind: cordis_cli::TEXT, command: 3, required: true },
        cordis_cli::Flag { name: "local", command: 1, summary: "An option owned by the parent command" },
        cordis_cli::Flag { name: "dry-run", command: 2, summary: "Print the check plan" },
        cordis_cli::Flag { name: "prefix", command: 4, kind: cordis_cli::TEXT, allow_dash_value: true },
    ];
    var app = cordis_cli::App { commands: commands[..], flags: flags[..], version: "1.0.0",
                               allow_dash_positionals: true };
    let argv = args();
    let status = cordis_cli::run(app, argv[1..]) { spec, invocation => execute(spec, invocation) };
    exit(status);
}
