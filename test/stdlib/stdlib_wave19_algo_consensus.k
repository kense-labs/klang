import std;
import collections.treap;
import collections.lru_k;
import collections.dag;
import sync.raft_log;
import sync.gcra;

fn main() {
    // 1. collections.treap
    assert(treap::treap_valid_node(0, 5) && !treap::treap_valid_node(-1, 5));
    assert(treap::treap_subtree_size(2, 3) == 6);
    assert(treap::treap_heap_ok(10, 5) && !treap::treap_heap_ok(4, 5));

    var tr = treap::Treap { .. };
    treap::init(tr);
    for i in 12 {
        treap::insert(tr, (i * 7) % 12, i * 10);
    }
    // Overwrite existing key
    treap::insert(tr, 0, 999);
    assert(treap::size(tr) == 12);
    var v: i64 = 0;
    assert(treap::find(tr, 0, v) && v == 999);
    assert(treap::find(tr, 7, v) && v == 10);
    assert(!treap::find(tr, 99, v));

    var kth: i64 = 0;
    for i in 12 {
        assert(treap::kth_key(tr, i, kth) && kth == i);
    }
    assert(!treap::kth_key(tr, -1, kth));
    assert(!treap::kth_key(tr, 12, kth));

    assert(treap::erase(tr, 5) && !treap::erase(tr, 5));
    assert(treap::size(tr) == 11);
    assert(!treap::find(tr, 5, v));

    // 2. collections.lru_k
    assert(lru_k::lruk_valid_k(2) && !lru_k::lruk_valid_k(9));
    assert(lru_k::lruk_valid_cap(4) && !lru_k::lruk_valid_cap(0));
    assert(lru_k::lruk_backward_dist(10, 4) == 6);

    var lk_bad = lru_k::LruKCache { .. };
    assert(!lru_k::put(lk_bad, 1, 1));
    assert(!lru_k::init(lk_bad, 0, 2));

    var lk = lru_k::LruKCache { .. };
    assert(lru_k::init(lk, 3, 2));
    assert(lru_k::put(lk, 1, 100));
    assert(lru_k::put(lk, 2, 200));
    assert(lru_k::put(lk, 3, 300));
    // Warm keys 1 and 2 to reach K=2 history, then refresh key 1 past K hits
    var lv: i64 = 0;
    assert(lru_k::get(lk, 1, lv) && lv == 100);
    assert(lru_k::get(lk, 2, lv) && lv == 200);
    assert(lru_k::get(lk, 1, lv) && lv == 100);
    assert(!lru_k::get(lk, 999, lv));
    // Update existing key
    assert(lru_k::put(lk, 2, 222));
    // Insert key 4 -> must evict key 3 (inf backward-K distance, only 1 ref)
    assert(lru_k::put(lk, 4, 400));
    assert(!lru_k::contains(lk, 3) && lru_k::contains(lk, 1) && lru_k::contains(lk, 2) && lru_k::contains(lk, 4));
    // Insert key 5 -> key 4 still has inf distance so key 4 evicted; now warm key 5 and evict by finite dist!
    assert(lru_k::put(lk, 5, 500));
    assert(!lru_k::contains(lk, 4) && lru_k::contains(lk, 5));
    assert(lru_k::get(lk, 5, lv) && lv == 500);
    // All 3 keys (1, 2, 5) now have hist_len == 2 -> refresh key 1 twice so slot 1 has larger dist, then evict!
    assert(lru_k::get(lk, 1, lv));
    assert(lru_k::get(lk, 1, lv));
    assert(lru_k::put(lk, 6, 600) && lru_k::len(lk) == 3);
    // Also test 2 inf entries tie-break on last_ts (slot 0 newer than slot 1 after reuse)
    var lk2 = lru_k::LruKCache { .. };
    assert(lru_k::init(lk2, 2, 2));
    assert(lru_k::put(lk2, 10, 1));
    assert(lru_k::put(lk2, 20, 2));
    assert(lru_k::put(lk2, 30, 3));
    assert(lru_k::put(lk2, 40, 4));
    assert(!lru_k::contains(lk2, 20) && lru_k::contains(lk2, 30) && lru_k::contains(lk2, 40));

    // 3. collections.dag
    assert(dag::dag_valid_node(0, 4) && !dag::dag_valid_node(4, 4));
    assert(dag::dag_valid_edge(0, 1, 4) && !dag::dag_valid_edge(1, 1, 4));
    assert(dag::dag_is_acyclic_order(4, 4));

    var g = dag::Dag { .. };
    assert(!dag::init(g, -1));
    assert(dag::init(g, 4));
    assert(!dag::add_edge(g, 0, 0));
    assert(dag::add_edge(g, 0, 1));
    assert(dag::add_edge(g, 0, 2));
    assert(dag::add_edge(g, 1, 3));
    assert(dag::add_edge(g, 2, 3));
    var order: i64[>..] = [];
    assert(dag::topo_sort(g, order) && order.len == 4 && order[0] == 0 && order[3] == 3);
    assert(!dag::has_cycle(g));
    // Add back-edge 3 -> 1 to create a cycle
    assert(dag::add_edge(g, 3, 1));
    assert(dag::has_cycle(g));

    // 4. sync.raft_log
    assert(raft_log::raft_valid_term(0) && !raft_log::raft_valid_term(-1));
    assert(raft_log::raft_term_monotonic(1, 2));
    assert(raft_log::raft_next_commit(1, 5, 3) == 3);

    var rlog = raft_log::RaftLog { .. };
    raft_log::init(rlog);
    assert(raft_log::last_index(rlog) == 0 && raft_log::last_term(rlog) == 0);
    assert(raft_log::match_prev(rlog, 0, 0) && !raft_log::match_prev(rlog, 1, 1));
    assert(raft_log::append(rlog, -1, 0) == -1);
    assert(raft_log::append(rlog, 1, 10) == 1);
    assert(raft_log::append(rlog, 2, 20) == 2);
    assert(raft_log::append(rlog, 2, 30) == 3);
    assert(raft_log::append(rlog, 1, 40) == -1); // non-monotonic term rejected
    assert(raft_log::term_at(rlog, 2) == 2 && raft_log::term_at(rlog, 99) == 0);
    assert(raft_log::match_prev(rlog, 2, 2));
    assert(raft_log::advance_commit(rlog, -5) == 0);
    assert(raft_log::advance_commit(rlog, 2) == 2);
    assert(raft_log::advance_commit(rlog, 1) == 2); // never regresses
    assert(!raft_log::truncate_from(rlog, 2));      // cannot truncate committed entry
    assert(raft_log::truncate_from(rlog, 3) && raft_log::last_index(rlog) == 2);

    // 5. sync.gcra
    assert(gcra::gcra_valid_params(100, 3) && !gcra::gcra_valid_params(0, 3));
    assert(gcra::gcra_burst_window(100, 3) == 300);
    assert(gcra::gcra_next_tat(0, 1000, 100) == 1100);
    assert(gcra::gcra_retry_wait(1200, 1000) == 200 && gcra::gcra_retry_wait(900, 1000) == 0);

    var lim = gcra::Limiter { .. };
    assert(!gcra::init(lim, 0, 2));
    assert(gcra::init(lim, 100, 2));
    assert(gcra::retry_after_ns(lim, 0) == 0);
    assert(gcra::allow(lim, 1000));
    assert(gcra::allow(lim, 1000));
    assert(!gcra::allow(lim, 1000));
    assert(gcra::retry_after_ns(lim, 1000) == 100);
    assert(gcra::allow(lim, 1100));
    gcra::reset(lim);
    assert(gcra::allow(lim, 1100));

    print("wave19 ok");
}
