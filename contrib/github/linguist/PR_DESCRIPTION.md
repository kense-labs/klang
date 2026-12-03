<!-- Ready-to-paste PR description for https://github.com/github-linguist/linguist -->
## Add support for the K programming language (`.k`)

### Summary
- Adds the **K** programming language (`type: programming`, `color: "#394DF2"`, `aliases: [klang, k-lang]`, `extensions: [".k"]`, `tm_scope: source.klang`) to `lib/linguist/languages.yml`.
- Adds disambiguation heuristics for `.k` in `lib/linguist/heuristics.yml` separating **K** from **KFramework** (`requires "..."`, `syntax ... ::=`, `endmodule`) and **KCL** (`schema ...`, `}`), with zero false positives against existing upstream `samples/KCL/*` and `samples/KFramework/*`.
- Adds the TextMate grammar (`source.klang`, Apache-2.0) via `script/add-grammar https://github.com/kense-labs/klang-tm-grammar`.
- Adds three representative real-world samples under `samples/K/` (`arena_graph.k`, `expr_eval.k`, `async_timeout.k`), authored specifically for this PR under the MIT license (matching Linguist).

### Language details
- **Homepage / Documentation:** https://kense-labs.github.io/klang/
- **Compiler & Specification:** https://github.com/kense-labs/klang
- **Grammar Repository:** https://github.com/kense-labs/klang-tm-grammar (Apache-2.0, synced from `vscode/syntaxes/klang.tmLanguage.json`)
- **Sample License:** MIT (authored specifically for this PR)
- **Color Choice:** `#394DF2` (official Kense K brand color; unused in `lib/linguist/languages.yml`)

### In-the-wild GitHub usage
<!-- Replace with live GitHub Code Search URL once >= 2,000 indexed .k files exist across unique third-party repos (excluding forks and primary owner/org) -->
- Search query: `https://github.com/search?type=code&q=path%3A*.k+%22fn+main%28%29%22+OR+%22struct+%22+OR+%22enum+%22+-org%3Akense-labs+-user%3AZhiXiao-Lin`
- Reference repository: https://github.com/kense-labs/klang

### Checklist
- [ ] Confirmed >= 2,000 indexed `.k` files in the last year (excluding forks) with broad distribution across unique `:user/:repo` repositories after excluding the primary language owner/org (per `CONTRIBUTING.md`)
- [ ] Added `K:` entry to `lib/linguist/languages.yml` (alphabetically between `Just` and `KCL`)
- [ ] Ran `script/add-grammar https://github.com/kense-labs/klang-tm-grammar`
- [ ] Updated `.k` rules in `lib/linguist/heuristics.yml`
- [ ] Copied `samples/K/*.k` into `samples/K/`
- [ ] Ran `script/update-ids`
- [ ] Ran `bundle exec rake test` (all tests green, including `test_heuristics.rb`, `test_pedantic.rb`, `test_samples.rb`)
