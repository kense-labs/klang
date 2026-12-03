// Shared command contract for k-cordis and the compiler extension's k cordis.
#pragma once

#include "graph.h"

namespace klang::cordis {

template<class LoadCatalog>
int RunResolveCli(int argc, char **argv, bool standalone, string_view help, LoadCatalog load_catalog) {
    auto usage_error = [](string message) {
        GraphError error;
        error.code = "invalid_arguments";
        error.msg = std::move(message);
        printf("{\"error\":%s}\n", error.Data().c_str());
        return 1;
    };
    // Keep option arguments literal even when a file or provider is named --help.
    const auto takes_value = [standalone](string_view option) {
        return option == "--manifest" || option == "--provider" ||
               (standalone && option == "--builtin-artifact");
    };
    for (int i = 0; i < argc; ++i) {
        string_view arg = argv[i];
        if (arg == "--") break;
        if (takes_value(arg) && i + 1 < argc) { ++i; continue; }
        if (arg == "--help" || arg == "-h") {
            fwrite(help.data(), 1, help.size(), stdout);
            return 0;
        }
    }
    if (argc < 2 || string_view(argv[0]) != "resolve" || !*argv[1] || argv[1][0] == '-')
        return usage_error("expected resolve <service> --manifest <file>");
    optional<string> manifest, provider, artifact;
    for (int i = 2; i < argc; ++i) {
        string_view arg = argv[i];
        auto *option = arg == "--manifest" ? &manifest : arg == "--provider" ? &provider :
                       (standalone && arg == "--builtin-artifact") ? &artifact : nullptr;
        if (!option) return usage_error(cat("unexpected argument ", arg));
        if (*option) return usage_error(cat("duplicate option ", arg));
        if (i + 1 >= argc || !*argv[i + 1] || takes_value(argv[i + 1]) || string_view(argv[i + 1]) == "--")
            return usage_error(cat(arg, " requires a value"));
        *option = argv[++i];
    }
    if (!manifest) return usage_error("--manifest is required");
    try {
        auto catalog = load_catalog(*manifest, artifact);
        puts(catalog.Resolve(argv[1], provider).Document().c_str());
        return 0;
    } catch (const GraphError &error) {
        printf("{\"error\":%s}\n", error.Data().c_str());
        return 1;
    }
}

}  // namespace klang::cordis
