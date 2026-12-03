// Self-hosted shell completion generator (`k completion bash|zsh|fish|powershell`)
// and man page generator (`k help --man`), migrated from src/main.cpp.

struct ShSpan {
    start: i64,
    end:   i64,
}

fn sh_push_span_str(buf: u8[>..]&, spans: ShSpan[>..]&, s: const u8[:]) {
    let st = buf.len;
    buf.append(s);
    spans.push(ShSpan { start: st, end: buf.len });
}

fn sh_span_contains(buf: const u8[:], spans: const ShSpan[:], target: const u8[:]) -> bool {
    for i in 0..spans.len {
        let sp = spans[i];
        if sh_bytes_eq(buf[sp.start..sp.end], target) { return true; }
    }
    false
}

fn sh_collect_verbs(buf: u8[>..]&, verbs: ShSpan[>..]&, verbs_nl: const u8[:]) {
    var pos: i64 = 0;
    while pos < verbs_nl.len {
        var e = sh_find_byte(verbs_nl, pos, '\n');
        if e < 0 { e = verbs_nl.len; }
        if e > pos {
            sh_push_span_str(buf, verbs, verbs_nl[pos..e]);
        }
        pos = e + 1;
    }
}

// Extracts option flags from a help text block into `opt_buf` / `opts`.
fn sh_extract_help_options(text: const u8[:], opt_buf: u8[>..]&, opts: ShSpan[>..]&) {
    var pos: i64 = 0;
    while pos < text.len {
        var e = sh_find_byte(text, pos, '\n');
        if e < 0 { e = text.len; }
        let line = text[pos..e];
        pos = e + 1;
        if line.len < 3 || line[0] != ' ' || line[1] != ' ' || line[2] != '-' {
            continue;
        }
        var gap = sh_find_sub(line, 2, "  ");
        if gap < 0 { gap = line.len; }
        let head = line[2..gap];
        var p: i64 = 0;
        while p < head.len {
            let comma = sh_find_sub(head, p, ", ");
            let seg_end = if comma < 0 { head.len } else { comma };
            let spelling = head[p..seg_end];
            let sp = sh_find_byte(spelling, 0, ' ');
            let w_end = if sp < 0 { spelling.len } else { sp };
            let word = spelling[0..w_end];
            if word.len > 1 && !sh_bytes_eq(word, "--") && !sh_span_contains(opt_buf[..], opts[..], word) {
                sh_push_span_str(opt_buf, opts, word);
            }
            if comma < 0 { break; }
            p = comma + 2;
        }
    }
}

fn sh_append_words(out: u8[>..]&, buf: const u8[:], spans: const ShSpan[:]) {
    for i in 0..spans.len {
        if i > 0 { out.push(' '); }
        let sp = spans[i];
        out.append(buf[sp.start..sp.end]);
    }
}

fn sh_append_ps_list(out: u8[>..]&, buf: const u8[:], spans: const ShSpan[:]) {
    out.append("@(");
    for i in 0..spans.len {
        if i > 0 { out.append(", "); }
        out.push('\'');
        let sp = spans[i];
        out.append(buf[sp.start..sp.end]);
        out.push('\'');
    }
    out.push(')');
}

fn sh_append_fish_quoted(out: u8[>..]&, t: const u8[:]) {
    out.push('\'');
    for i in 0..t.len {
        let c = t[i];
        if c == '\'' || c == '\\' { out.push('\\'); }
        out.push(c);
    }
    out.push('\'');
}

fn sh_append_fish_flag(out: u8[>..]&, cond: const u8[:], opt: const u8[:]) {
    out.append("complete -c k -n ");
    sh_append_fish_quoted(out, cond);
    out.push(' ');
    if sh_starts_with(opt, "--") {
        out.append("-l ");
        out.append(opt[2..opt.len]);
    } else if opt.len == 2 {
        out.append("-s ");
        out.append(opt[1..opt.len]);
    } else {
        out.append("-o ");
        out.append(opt[1..opt.len]);
    }
    out.push('\n');
}

fn sh_extract_verb_summary(overview: const u8[:], verb: const u8[:], out: u8[>..]&) {
    var pat: u8[>..] = "\n  ";
    pat.append(verb);
    pat.push(' ');
    let at = sh_find_sub(overview, 0, pat[..]);
    if at < 0 { return; }
    var start = at + 3 + verb.len;
    while start < overview.len && overview[start] == ' ' { start += 1; }
    var end = sh_find_byte(overview, start, '\n');
    if end < 0 { end = overview.len; }
    out.append(overview[start..end]);
    while end + 6 <= overview.len && sh_bytes_eq(overview[end..(end + 6)], "\n     ") {
        var next = end + 1;
        while next < overview.len && overview[next] == ' ' { next += 1; }
        var nend = sh_find_byte(overview, next, '\n');
        if nend < 0 { nend = overview.len; }
        out.push(' ');
        out.append(overview[next..nend]);
        end = nend;
    }
}

fn sh_build_completion_script(out: u8[>..]&, shell: const u8[:],
                              ext_overview:     const u8[:],
                              ext_compile_opts: const u8[:],
                              ext_lsp_usage:    const u8[:],
                              ext_lsp_opts:     const u8[:],
                              verbs_nl:         const u8[:],
                              ext_help_kv: const u8[:]) -> bool {
    let is_bash = sh_bytes_eq(shell, "bash");
    let is_zsh = sh_bytes_eq(shell, "zsh");
    let is_fish = sh_bytes_eq(shell, "fish");
    let is_ps = sh_bytes_eq(shell, "powershell");
    if !is_bash && !is_zsh && !is_fish && !is_ps {
        return false;
    }

    var verb_buf: u8[>..]     = [];
    var verbs:    ShSpan[>..] = [];
    sh_collect_verbs(verb_buf, verbs, verbs_nl);

    var topic_buf: u8[>..]     = [];
    var topics:    ShSpan[>..] = [];
    for i in 0..verbs.len {
        let sp = verbs[i];
        sh_push_span_str(topic_buf, topics, verb_buf[sp.start..sp.end]);
    }
    sh_push_span_str(topic_buf, topics, "c");
    sh_push_span_str(topic_buf, topics, "internals");

    var shell_buf: u8[>..]     = [];
    var shells:    ShSpan[>..] = [];
    sh_push_span_str(shell_buf, shells, "bash");
    sh_push_span_str(shell_buf, shells, "zsh");
    sh_push_span_str(shell_buf, shells, "fish");
    sh_push_span_str(shell_buf, shells, "powershell");

    var overview: u8[>..] = [];
    sh_build_help_text(overview, "", ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);

    var run_help: u8[>..] = [];
    sh_build_help_text(run_help, "run", ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
    var run_opt_buf: u8[>..]     = [];
    var run_opts:    ShSpan[>..] = [];
    sh_extract_help_options(run_help[..], run_opt_buf, run_opts);

    if is_bash {
        out.append("""
            # k completion bash: source this, or install it as
            # ~/.local/share/bash-completion/completions/k
            _k() {
                local cur=${COMP_WORDS[COMP_CWORD]} verb= i opts item
                COMPREPLY=()
                if (( COMP_CWORD > 1 )); then verb=${COMP_WORDS[1]}; fi
                for ((i = 1; i < COMP_CWORD; i++)); do
                    [[ ${COMP_WORDS[i]} == -- ]] && return
                done
                if [[ $verb == cache ]]; then
                    if (( COMP_CWORD == 2 )); then
                        COMPREPLY=($(compgen -W 'stats clean prune' -- "$cur")); return
                    fi
                    case ${COMP_WORDS[2]} in
                        stats) opts='--json --help' ;;
                        clean) opts='--all --json --help' ;;
                        prune) opts='--budget --json --help' ;;
                        *) return ;;
                    esac
                    COMPREPLY=($(compgen -W "$opts" -- "$cur")); return
                fi
                if [[ $verb == cordis && $COMP_CWORD == 2 ]]; then
                    COMPREPLY=($(compgen -W 'resolve' -- "$cur")); return
                fi
                case $verb in
            """);
        out.push('\n');
        for i in 0..verbs.len {
            let sp = verbs[i];
            let v = verb_buf[sp.start..sp.end];
            if sh_bytes_eq(v, "help") || sh_bytes_eq(v, "completion") || sh_bytes_eq(v, "version") {
                continue;
            }
            var vhelp: u8[>..] = [];
            sh_build_help_text(vhelp, v, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
            var obuf: u8[>..]     = [];
            var opts: ShSpan[>..] = [];
            sh_extract_help_options(vhelp[..], obuf, opts);
            out.append("        ");
            out.append(v);
            out.append(") opts=\"");
            sh_append_words(out, obuf[..], opts[..]);
            out.append("\" ;;\n");
        }
        out.append("        help) COMPREPLY=($(compgen -W \"");
        sh_append_words(out, topic_buf[..], topics[..]);
        out.append("\" -- \"$cur\")); return ;;\n");
        out.append("        completion) COMPREPLY=($(compgen -W \"");
        sh_append_words(out, shell_buf[..], shells[..]);
        out.append("\" -- \"$cur\")); return ;;\n");
        out.append("        version) return ;;\n");
        out.append("        *) opts=\"");
        sh_append_words(out, run_opt_buf[..], run_opts[..]);
        out.append(" --help --version\" ;;\n");
        out.append("    esac\n");
        out.append("    if [[ $cur == -* ]]; then COMPREPLY=($(compgen -W \"$opts\" -- \"$cur\")); return; fi\n");
        out.append("    COMPREPLY=()\n");
        out.append("    [[ -z $verb ]] && COMPREPLY=($(compgen -W \"");
        sh_append_words(out, verb_buf[..], verbs[..]);
        out.append("\" -- \"$cur\"))\n");
        out.append("    while IFS= read -r item; do COMPREPLY+=(\"$item\"); done < <(compgen -d -- \"$cur\"; compgen -f -X '!*.k' -- \"$cur\")\n");
        out.append("}\n");
        out.append("complete -o filenames -F _k k\n");
        return true;
    }

    if is_zsh {
        out.append("""
            #compdef k
            # k completion zsh: source this, or install it as _k in a
            # directory on $fpath
            _k() {
                local verb word
                for word in ${words[2,CURRENT-1]}; do
                    [[ $word == -- ]] && return
                done
                (( CURRENT > 2 )) && verb=${words[2]}
                if [[ $verb == cache ]]; then
                    if (( CURRENT == 3 )); then compadd -- stats clean prune; return; fi
                    case ${words[3]} in
                        stats) compadd -- --json --help ;;
                        clean) compadd -- --all --json --help ;;
                        prune) compadd -- --budget --json --help ;;
                    esac
                    return
                fi
                if [[ $verb == cordis && $CURRENT == 3 ]]; then compadd -- resolve; return; fi
                local -a opts
                case $verb in
            """);
        out.push('\n');
        for i in 0..verbs.len {
            let sp = verbs[i];
            let v = verb_buf[sp.start..sp.end];
            if sh_bytes_eq(v, "help") || sh_bytes_eq(v, "completion") || sh_bytes_eq(v, "version") {
                continue;
            }
            var vhelp: u8[>..] = [];
            sh_build_help_text(vhelp, v, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
            var obuf: u8[>..]     = [];
            var opts: ShSpan[>..] = [];
            sh_extract_help_options(vhelp[..], obuf, opts);
            out.append("        ");
            out.append(v);
            out.append(") opts=(");
            sh_append_words(out, obuf[..], opts[..]);
            out.append(") ;;\n");
        }
        out.append("        help) compadd -- ");
        sh_append_words(out, topic_buf[..], topics[..]);
        out.append("; return ;;\n");
        out.append("        completion) compadd -- ");
        sh_append_words(out, shell_buf[..], shells[..]);
        out.append("; return ;;\n");
        out.append("        version) return ;;\n");
        out.append("        *) opts=(");
        sh_append_words(out, run_opt_buf[..], run_opts[..]);
        out.append(" --help --version) ;;\n");
        out.append("    esac\n");
        out.append("    if [[ $PREFIX == -* ]]; then compadd -- $opts; return; fi\n");
        out.append("    if [[ -z $verb ]]; then\n");
        out.append("        local -a commands\n");
        out.append("        commands=(\n");
        for i in 0..verbs.len {
            let sp = verbs[i];
            let v = verb_buf[sp.start..sp.end];
            var sum: u8[>..] = [];
            sh_extract_verb_summary(overview[..], v, sum);
            out.append("            '");
            out.append(v);
            out.push(':');
            for k in 0..sum.len {
                let c = sum[k];
                if c == '\'' {
                    out.append("'\\''");
                } else if c == ':' {
                    out.append("\\:");
                } else {
                    out.push(c);
                }
            }
            out.append("'\n");
        }
        out.append("        )\n");
        out.append("        _describe command commands\n");
        out.append("    fi\n");
        out.append("    _files -g '*.k'\n");
        out.append("}\n");
        out.append("if [[ $zsh_eval_context[-1] == loadautofunc ]]; then _k \"$@\"; else compdef _k k; fi\n");
        return true;
    }

    if is_fish {
        out.append("# k completion fish: install it as ~/.config/fish/completions/k.fish\n");
        out.append("complete -c k -f\n");
        out.append("complete -c k -n '__fish_seen_subcommand_from cache; and not __fish_seen_subcommand_from stats clean prune' -a 'stats clean prune'\n");
        out.append("complete -c k -n '__fish_seen_subcommand_from cordis; and not __fish_seen_subcommand_from resolve' -a resolve\n");
        for i in 0..verbs.len {
            let sp = verbs[i];
            let v = verb_buf[sp.start..sp.end];
            var sum: u8[>..] = [];
            sh_extract_verb_summary(overview[..], v, sum);
            out.append("complete -c k -n __fish_use_subcommand -a ");
            out.append(v);
            out.append(" -d ");
            sh_append_fish_quoted(out, sum[..]);
            out.push('\n');
        }
        for i in 0..verbs.len {
            let sp = verbs[i];
            let v = verb_buf[sp.start..sp.end];
            if sh_bytes_eq(v, "help") || sh_bytes_eq(v, "completion") || sh_bytes_eq(v, "version") {
                continue;
            }
            var vhelp: u8[>..] = [];
            sh_build_help_text(vhelp, v, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
            var obuf: u8[>..]     = [];
            var opts: ShSpan[>..] = [];
            sh_extract_help_options(vhelp[..], obuf, opts);
            var cond: u8[>..] = "__fish_seen_subcommand_from ";
            cond.append(v);
            for j in 0..opts.len {
                let osp = opts[j];
                sh_append_fish_flag(out, cond[..], obuf[osp.start..osp.end]);
            }
        }
        var not_seen: u8[>..] = "not __fish_seen_subcommand_from";
        for i in 0..verbs.len {
            let sp = verbs[i];
            not_seen.push(' ');
            not_seen.append(verb_buf[sp.start..sp.end]);
        }
        for j in 0..run_opts.len {
            let osp = run_opts[j];
            sh_append_fish_flag(out, not_seen[..], run_opt_buf[osp.start..osp.end]);
        }
        var topic_words: u8[>..] = [];
        sh_append_words(topic_words, topic_buf[..], topics[..]);
        out.append("complete -c k -n '__fish_seen_subcommand_from help' -a ");
        sh_append_fish_quoted(out, topic_words[..]);
        out.push('\n');
        var shell_words: u8[>..] = [];
        sh_append_words(shell_words, shell_buf[..], shells[..]);
        out.append("complete -c k -n '__fish_seen_subcommand_from completion' -a ");
        sh_append_fish_quoted(out, shell_words[..]);
        out.push('\n');
        out.append("complete -c k -n 'not __fish_seen_subcommand_from help completion version toolchain doctor update lsp dap' -a '(__fish_complete_suffix .k)'\n");
        return true;
    }

    // PowerShell
    out.append("""
        # k completion powershell: add this to $PROFILE
        Register-ArgumentCompleter -Native -CommandName k, k.exe -ScriptBlock {
            param($wordToComplete, $commandAst, $cursorPosition)
            $words = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object { $_.ToString() })
            if ($wordToComplete -and $words.Count -gt 0) { $words = @($words | Select-Object -First ($words.Count - 1)) }
            if ($words -contains '--') { return }
            $verb = $words | Select-Object -First 1
            $opts = switch ($verb) {
        """);
    out.push('\n');
    for i in 0..verbs.len {
        let sp = verbs[i];
        let v = verb_buf[sp.start..sp.end];
        if sh_bytes_eq(v, "help") || sh_bytes_eq(v, "completion") || sh_bytes_eq(v, "version") {
            continue;
        }
        var vhelp: u8[>..] = [];
        sh_build_help_text(vhelp, v, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
        var obuf: u8[>..]     = [];
        var opts: ShSpan[>..] = [];
        sh_extract_help_options(vhelp[..], obuf, opts);
        out.append("        '");
        out.append(v);
        out.append("' { ");
        sh_append_ps_list(out, obuf[..], opts[..]);
        out.append(" }\n");
    }
    sh_push_span_str(run_opt_buf, run_opts, "--help");
    sh_push_span_str(run_opt_buf, run_opts, "--version");
    out.append("        default { ");
    sh_append_ps_list(out, run_opt_buf[..], run_opts[..]);
    out.append(" }\n");
    out.append("    }\n");
    out.append("    $candidates = if ($verb -eq 'help') { ");
    sh_append_ps_list(out, topic_buf[..], topics[..]);
    out.append(" }\n");
    out.append("        elseif ($verb -eq 'completion') { ");
    sh_append_ps_list(out, shell_buf[..], shells[..]);
    out.append(" }\n");
    out.append("        elseif ($verb -eq 'version') { @() }\n");
    out.append("        elseif ($verb -eq 'cache' -and $words.Count -eq 1) { 'stats', 'clean', 'prune' }\n");
    out.append("        elseif ($verb -eq 'cordis' -and $words.Count -eq 1) { 'resolve' }\n");
    out.append("        elseif ($wordToComplete -like '-*') { $opts }\n");
    out.append("        else {\n");
    out.append("            $dir = Split-Path $wordToComplete\n");
    out.append("            $files = @(Get-ChildItem -Path \"$wordToComplete*\" -ErrorAction SilentlyContinue |\n");
    out.append("                Where-Object { $_.PSIsContainer -or $_.Extension -eq '.k' } |\n");
    out.append("                ForEach-Object { if ($dir) { Join-Path $dir $_.Name } else { $_.Name } })\n");
    out.append("            if ($verb) { $files } else { ");
    sh_append_ps_list(out, verb_buf[..], verbs[..]);
    out.append(" + $files }\n");
    out.append("        }\n");
    out.append("    $candidates | Where-Object { $_ -like \"$wordToComplete*\" } | ForEach-Object {\n");
    out.append("        $insert = if ($_ -match \"[\\s']\") { \"'\" + $_.Replace(\"'\", \"''\") + \"'\" } else { $_ }\n");
    out.append("        [System.Management.Automation.CompletionResult]::new($insert, $_, 'ParameterValue', $_)\n");
    out.append("    }\n");
    out.append("}\n");
    true
}

fn sh_is_sentence_closer(c: u8) -> bool {
    c == ')' || c == ']' || c == '"' || c == '\'' || c == '*'
}

fn sh_append_roff(out: u8[>..]&, text: const u8[:]) {
    out.append(".nf\n");
    var pos: i64 = 0;
    while pos < text.len {
        var e = sh_find_byte(text, pos, '\n');
        if e < 0 { e = text.len; }
        let line = text[pos..e];
        pos = e + 1;
        if line.len > 0 && (line[0] == '.' || line[0] == '\'') {
            out.append("\\&");
        }
        for i in 0..line.len {
            let c = line[i];
            if c == '\\' {
                out.append("\\e");
            } else if c == '-' {
                out.append("\\-");
            } else {
                out.push(c);
            }
            if c == '.' || c == '!' || c == '?' {
                var j = i + 1;
                while j < line.len && sh_is_sentence_closer(line[j]) {
                    j += 1;
                }
                if j < line.len && line[j] == ' ' {
                    out.append("\\&");
                }
            }
        }
        out.push('\n');
    }
    out.append(".fi\n");
}

fn sh_build_man_page(out: u8[>..]&, compiler_version: const u8[:],
                     ext_overview:     const u8[:],
                     ext_compile_opts: const u8[:],
                     ext_lsp_usage:    const u8[:],
                     ext_lsp_opts:     const u8[:],
                     verbs_nl:         const u8[:],
                     ext_help_kv: const u8[:]) {
    var overview: u8[>..] = [];
    sh_build_help_text(overview, "", ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
    let split = sh_find_sub(overview[..], 0, "\n\n");
    let syn_end = if split < 0 { overview.len } else { split };
    let body_start = if split < 0 { overview.len } else { split + 2 };

    out.append(".TH K 1 \"\" \"k ");
    out.append(compiler_version);
    out.append("\" \"K Manual\"\n");
    out.append(".SH NAME\n");
    out.append("k \\- the K compiler, its build tool and its language server\n");
    out.append(".SH SYNOPSIS\n");
    sh_append_roff(out, overview[0..syn_end]);
    out.append(".SH DESCRIPTION\n");
    sh_append_roff(out, overview[body_start..overview.len]);
    out.append(".SH COMMANDS\n");

    var verb_buf: u8[>..]     = [];
    var verbs:    ShSpan[>..] = [];
    sh_collect_verbs(verb_buf, verbs, verbs_nl);
    for i in 0..verbs.len {
        let sp = verbs[i];
        let v = verb_buf[sp.start..sp.end];
        if sh_bytes_eq(v, "help") { continue; }
        var vhelp: u8[>..] = [];
        sh_build_help_text(vhelp, v, ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
        out.append(".SS ");
        out.append(v);
        out.push('\n');
        sh_append_roff(out, vhelp[..]);
    }
    var chelp: u8[>..] = [];
    sh_build_help_text(chelp, "c", ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
    out.append(".SH WRITING THE C\n");
    sh_append_roff(out, chelp[..]);

    var ihelp: u8[>..] = [];
    sh_build_help_text(ihelp, "internals", ext_overview, ext_compile_opts, ext_lsp_usage, ext_lsp_opts, ext_help_kv);
    out.append(".SH INTERNALS\n");
    sh_append_roff(out, ihelp[..]);
}
