// The K standard library: `sync.raft_log` — pure-K Raft consensus replicated
// log (1-based log indices, term monotonicity, prev-log matching, conflict
// truncation, commit advancement) with formally verified safety invariants.

namespace raft_log;

import std;

root struct RaftLog {
    terms:        i64[>..] = [],
    cmds:         i64[>..] = [],
    commit_index: i64      = 0,
}

fn raft_valid_term(term: i64) -> bool
    ensures valid: result == (term >= 0)
{
    return term >= 0;
}

fn raft_term_monotonic(old_term: i64, new_term: i64) -> bool
    requires old_term >= 0 && new_term >= 0
    ensures exact: result == (new_term >= old_term)
{
    return new_term >= old_term;
}

fn raft_next_commit(commit_idx: i64, leader_commit: i64, last_idx: i64) -> i64
    requires 0 <= commit_idx && commit_idx <= last_idx && 0 <= leader_commit && leader_commit <= 1000000000 && last_idx <= 1000000000
    ensures monotonic_bounded: commit_idx <= result && result <= last_idx
{
    let target = if leader_commit < last_idx { leader_commit } else { last_idx };
    return if target > commit_idx { target } else { commit_idx };
}

fn init(log: RaftLog&) {
    log.terms.clear();
    log.cmds.clear();
    log.commit_index = 0;
}

fn last_index(log: const RaftLog&) -> i64 {
    return log.terms.len;
}

fn last_term(log: const RaftLog&) -> i64 {
    return if log.terms.len == 0 { 0 } else { log.terms[log.terms.len - 1] };
}

fn term_at(log: const RaftLog&, idx: i64) -> i64 {
    if idx <= 0 || idx > log.terms.len { return 0; }
    return log.terms[idx - 1];
}

fn append(log: RaftLog&, term: i64, cmd: i64) -> i64 {
    if !raft_valid_term(term) || !raft_term_monotonic(last_term(log), term) { return -1; }
    log.terms.push(term);
    log.cmds.push(cmd);
    return log.terms.len;
}

fn match_prev(log: const RaftLog&, prev_index: i64, prev_term: i64) -> bool {
    if prev_index == 0 { return prev_term == 0; }
    if prev_index < 0 || prev_index > log.terms.len { return false; }
    return log.terms[prev_index - 1] == prev_term;
}

fn truncate_from(log: RaftLog&, from_index: i64) -> bool {
    if from_index <= log.commit_index || from_index > log.terms.len + 1 { return false; }
    let new_len = from_index - 1;
    log.terms.resize(new_len);
    log.cmds.resize(new_len);
    return true;
}

fn advance_commit(log: RaftLog&, leader_commit: i64) -> i64 {
    if leader_commit < 0 { return log.commit_index; }
    log.commit_index = raft_next_commit(log.commit_index, leader_commit, log.terms.len);
    return log.commit_index;
}
