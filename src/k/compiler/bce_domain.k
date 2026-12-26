// Pure-K self-hosted compiler — Bounds Check Elimination (BCE) domain,
// flat flow stack, Bellman-Ford query engine, place/field interning, and
// aliasing/kill propagation (`src/bce.h` core domain).
//
// Performance & K-idiomatic design:
// - Zero `std::map` / `std::unordered_map` / `std::set`: every VarId, NodeId,
//   FnSpecId, and TmpId maps into dense parallel arrays with O(1) epoch-stamped
//   membership sets (resetting per specialization is O(1) epoch increment).
// - Flat stack-disciplined `Flow` pools (`g_bfs_*`) eliminate per-branch heap
//   allocations and satisfy K §7.8 zero-local-allocation recursion.
// - O(1) epoch-stamped open-addressing node lookup table inside Bellman-Ford
//   (`bce_dists_from`) replaces linear node scans.

import strutil;
import .token;
import .ast;
import .builtins;
import .tc_state;
import .tc_types;

// ============================================================================
// Constants & Limits (matching `src/bce.h`)
// ============================================================================

const BCE_INF:      i64 = 0x7FFFFFFFFFFFFFFF;
const BCE_MIN_I64:  i64 = -9223372036854775807 - 1;
const BCE_LENMAX:   i64 = 1 << 48;
const BCE_OFFCAP:   i64 = 1 << 32;
const BCE_CCAP:     i64 = 1 << 60;
const BCE_MAXFACTS: i64 = 200;
const BCE_MAXLINS:  i64 = 16;
const BCE_MAXSUMS:  i64 = 32;

// Base kinds
const BK_ZERO:  u8 = 0;
const BK_VAR:   u8 = 1;
const BK_LEN:   u8 = 2;
const BK_TMP:   u8 = 3;
const BK_FIELD: u8 = 4;

// Ultimate owner kinds
const UK_OWNED:  u8 = 0;
const UK_STATIC: u8 = 1;
const UK_OPAQUE: u8 = 2;

// Effect target kinds
const TG_NONE:   u8 = 0;
const TG_OWN:    u8 = 1;
const TG_VAR:    u8 = 2;
const TG_CLASS:  u8 = 3;
const TG_OPAQUE: u8 = 4;

// Lvalue chain kinds
const CH_OK:    u8 = 0;
const CH_INDEX: u8 = 1;
const CH_FAIL:  u8 = 2;

// Walk modes
const BM_KILLS:  u8 = 0;
const BM_RECORD: u8 = 1;
const BM_JUDGE:  u8 = 2;

// SliceExpr::boundchecks bitmask (matching `src/ast.h`)
const SBC_LOWER: u8 = 1;
const SBC_ORDER: u8 = 2;
const SBC_UPPER: u8 = 4;
const SBC_ALL:   u8 = 7;

// WKind bits
const WK_INC:  u8 = 1;
const WK_DEC:  u8 = 2;
const WK_SETW: u8 = 4;

// Bellman-Ford / Flow fast open-addressing tables (power of 2, sized for L1D residency)
const BF_HT_SIZE:  i64 = 1024;
const BF_HT_MASK:  u64 = 1023;
const BF_FHT_SIZE: i64 = 512;
const BF_FHT_MASK: u64 = 511;
const BF_MHT_SIZE: i64 = 1024;
const BF_MHT_MASK: u64 = 1023;
const DER_HT_SIZE: i64 = 2048;
const DER_HT_MASK: u64 = 2047;

// Packed per-VarId per-spec epoch flags (replaces 17 separate VarId arrays!)
const BVF_ADDROF:   u32 = 1;
const BVF_INTVARS:  u32 = 2;
const BVF_WDECL:    u32 = 4;
const BVF_WBAD:     u32 = 8;
const BVF_OWNVARS:  u32 = 16;
const BVF_OWNCLS:   u32 = 32;
const BVF_GE0:      u32 = 64;
const BVF_WK_INC:   u32 = 128;
const BVF_WK_DEC:   u32 = 256;
const BVF_WK_SETW:  u32 = 512;
const BVF_MONO_POS: u32 = 1024;
const BVF_MONO_NEG: u32 = 2048;
const BVF_PL:       u32 = 4096;
const BVF_SF:       u32 = 8192;
const BVF_REL:      u32 = 16384;
const BVF_CLS:      u32 = 32768;
const BVF_CAND:     u32 = 65536;
const BVF_LELEN:    u32 = 131072;
const BVF_PL_ULT:   u32 = 262144;

// ============================================================================
// Core Domain Structs
// ============================================================================

struct BceBase {
    kind: u8  = BK_ZERO,
    id:   i32 = 0,
    gen:  i32 = 0,
}

struct BceFact {
    l: BceBase = BceBase {},
    r: BceBase = BceBase {},
    c: i64     = 0,
}

struct BceTerm {
    ok:  bool    = false,
    b:   BceBase = BceBase {},
    off: i64     = 0,
}

struct BceLin {
    tmp:   i32     = 0,
    x:     BceTerm = BceTerm {},
    m:     i64     = 0,
    quot:  bool    = false,
    exact: bool    = false,
}

struct BceSum {
    tmp:   i32     = 0,
    a:     BceBase = BceBase {},
    b:     BceBase = BceBase {},
    minus: bool    = false,
}

struct BceGen {
    id:  i32 = 0,
    gen: i32 = 0,
}

struct BceEdge {
    a: i32 = 0,
    b: i32 = 0,
    w: i64 = 0,
}

struct BceAdjEdge {
    to:   i32 = 0,
    next: i32 = -1,
    w:    i64 = 0,
}

struct BceDistCell {
    dist:    i64 = BCE_INF,
    dist_ep: u32 = 0,
    inq_ep:  u32 = 0,
}

struct BceIval {
    ok: bool = false,
    lo: i64  = 0,
    hi: i64  = 0,
}

struct BcePhi {
    p:  BceBase = BceBase {},
    ta: BceTerm = BceTerm {},
    tb: BceTerm = BceTerm {},
}

struct BceFlowSnap {
    f_off:  i64 = 0,
    f_len:  i64 = 0,
    vg_off: i64 = 0,
    vg_len: i64 = 0,
    pg_off: i64 = 0,
    pg_len: i64 = 0,
    fg_off: i64 = 0,
    fg_len: i64 = 0,
    l_off:  i64 = 0,
    l_len:  i64 = 0,
    s_off:  i64 = 0,
    s_len:  i64 = 0,
    le_off: i64 = 0,
    le_len: i64 = 0,
}

struct BcePlace {
    rootv:      u32  = NO_ID,
    path_off:   u32  = 0,
    path_len:   u32  = 0,
    ultv:       u32  = NO_ID,
    ultkind:    u8   = UK_OPAQUE,
    refcrossed: bool = false,
    readsref:   bool = false,
    lenmut:     bool = false,
    slice:      bool = false,
    inelem:     bool = false,
    cap:        i64  = -1,
    arr:        u32  = NO_ID,
    arr_cls:    u32  = 1, // cached bce_ty_cls(arr) for O(1) distinctness without recursion
    next_root:  i32  = -1, // Intrusive list per rootv
    next_ult:   i32  = -1, // Intrusive list per ultv (when UK_OWNED)
}

struct BceFieldEntry {
    vid:      u32 = NO_ID,
    idx:      i32 = -1,
    type_id:  u32 = NO_ID,
    next_var: i32 = -1, // Intrusive list per vid
}

struct BceFieldInv {
    has:    bool = false,
    ge0:    bool = true,
    has_ub: bool = true,
    ub:     i64  = 0,
}

struct BcePidOff {
    pid: i32 = -1,
    c:   i64 = 0,
}

struct BceCand {
    vid:      u32  = NO_ID,
    ge0:      bool = true,
    wrapfree: bool = true,
    setdec:   bool = true,
    setinc:   bool = true,
    declseen: bool = false,
    le_off:   u32  = 0,
    le_len:   u32  = 0,
}

struct BceTarget {
    kind: u8  = TG_OPAQUE,
    vid:  u32 = NO_ID,
}

struct BceChain {
    kind:          u8   = CH_FAIL,
    root:          u32  = NO_ID,
    anycross:      bool = false,
    rootonlycross: bool = false,
}

struct BceHoistField {
    rootv:    u32 = NO_ID,
    path_off: u32 = 0,
    path_len: u32 = 0,
}

struct BceLoopHoist {
    loop_nid: u32 = NO_ID,
    href_off: u32 = 0,
    href_len: u32 = 0,
    hfld_off: u32 = 0,
    hfld_len: u32 = 0,
}

struct BceLineRec {
    fileidx: i32 = 0,
    line:    u32 = 0,
    elided:  i32 = 0,
    kept:    i32 = 0,
}

struct BceSpan {
    fn_id:   u32 = NO_ID,
    fileidx: i32 = 0,
    lo:      u32 = 0,
    hi:      u32 = 0,
}

struct BceKeptCheck {
    fileidx: i32     = 0,
    line:    u32     = 0,
    col:     u32     = 0,
    why:     AstSpan = AstSpan {},
    msg:     AstSpan = AstSpan {},
}

const BCK_INDEX:      u8 = 0;
const BCK_INDEX_CAST: u8 = 1;
const BCK_SLICE:      u8 = 2;
const BCK_PROVE:      u8 = 3;
const BCK_ABORT:      u8 = 4;
const BCK_REQUIRE:    u8 = 5;
const BCK_ENSURE:     u8 = 6;
const BCK_INVARIANT:  u8 = 7;
const BCK_DECREASES:  u8 = 8;

struct BceLoopDec {
    expr:    u32     = NO_ID,
    m0:      BceBase = BceBase {},
    ok:      bool    = false,
    failed:  bool    = false,
    auto_lt: bool    = false,
    auto_a:  u32     = NO_ID,
    auto_b:  u32     = NO_ID,
    a0:      BceBase = BceBase {},
    b0:      BceBase = BceBase {},
    fileidx: i32     = 0,
    line:    u32     = 0,
    col:     u32     = 0,
}

struct BceClaimCheck {
    spec_id: u32     = NO_ID,
    fn_id:   u32     = NO_ID,
    fileidx: i32     = 0,
    line:    u32     = 0,
    col:     u32     = 0,
    kind:    u8      = BCK_INDEX,
    proven:  bool    = false,
    why:     AstSpan = AstSpan {},
}

struct BceDerivedUndo {
    slot: i32     = 0,
    nid:  u32     = NO_ID,
    ep:   u32     = 0,
    gen:  i32     = 0,
    term: BceTerm = BceTerm {},
}

struct BceIntNode {
    val:  i32 = 0,
    next: i32 = -1,
}

struct BceEffects {
    p_off:     u32  = 0,
    p_len:     u32  = 0,
    ip_off:    u32  = 0,
    ip_len:    u32  = 0,
    v_off:     u32  = 0,
    v_len:     u32  = 0,
    iv_off:    u32  = 0,
    iv_len:    u32  = 0,
    opaque:    bool = false,
    intopaque: bool = false,
}

struct BceIfaceBase {
    islen: bool = false,
    param: i32  = -1,
}

struct BceSiteRec {
    seen:   i32  = 0,
    viable: bool = true,
    c_off:  u32  = 0,
    c_len:  u32  = 0,
}

// ============================================================================
// Public BCE Output Side Tables (consumed by CodeGen & CLI)
// ============================================================================

var g_bce_nobc:         u8[>..<]            = [];   // indexed by NodeId (Index, AsCast, Call B_POP)
var g_bce_slice_bc:     u8[>..<]            = [];   // indexed by NodeId (SliceExpr, default SBC_ALL)
var g_bce_nonneg:       u8[>..<]            = [];   // indexed by NodeId (Binary)
var g_bce_specidx:      i8[>..<]            = [];   // indexed by NodeId (Binary: -1, 0, +1)
var g_bce_for_fixedlen: u8[>..<]            = [];   // indexed by ForData id
var g_bce_for_lenbound: i64[>..<]           = [];   // indexed by ForData id (-1 unset)
var g_bce_for_lenexact: u8[>..<]            = [];   // indexed by ForData id
var g_bce_loop_hoists:  BceLoopHoist[>..<]  = [];
var g_bce_hoist_refs:   u32[>..<]           = []; // VarIds
var g_bce_hoist_fields: BceHoistField[>..<] = [];
var g_bce_hoist_fpaths: i32[>..<]           = [];

var g_bce_idxelided: i32 = 0;
var g_bce_idxtotal:  i32 = 0;
var g_bce_slelided:  i32 = 0;
var g_bce_sltotal:   i32 = 0;
const BCE_MAX_QUERIES: i64 = 4000000;

var g_bce_lineout:        BceLineRec[>..<]    = [];
var g_bce_line_ht:        i32[>..<]           = []; // open-addressed hash table -> g_bce_lineout index (-1 empty)
var g_bce_cf_fails:       BceKeptCheck[>..<]  = [];
var g_bce_collect_claims: bool                = false;
var g_bce_claim_checks:   BceClaimCheck[>..<] = [];
var g_bce_query_count:    i64                 = 0;
var g_bce_budget_hit:     bool                = false;

// ============================================================================
// Active Flow & Flat Stack Pools
// ============================================================================

var g_bf_facts: BceFact[>..<] = [];
var g_bf_vgen:  BceGen[>..<]  = [];
var g_bf_pgen:  BceGen[>..<]  = [];
var g_bf_fgen:  BceGen[>..<]  = [];
var g_bf_lins:  BceLin[>..<]  = [];
var g_bf_sums:  BceSum[>..<]  = [];
var g_bf_lest:  i32[>..<]     = []; // Sorted VarIds

// O(1) direct-indexed shadow map for active flow's pgen (indexed by pid)
var g_bf_pgen_ep:    u32[>..<] = [];
var g_bf_pgen_pos:   i32[>..<] = [];
var g_bf_pgen_epoch: u32       = 0;

// O(1) lazy-rebuilt hash tables for active flow's facts (l,r)->idx and mentioned bases
var g_bf_fht_ep:    u32[512]      = [0; 512];
var g_bf_fht_idx:   i32[512]      = [0; 512];
var g_bf_fht_epoch: u32           = 0;
var g_bf_fht_dirty: bool          = false;
var g_bf_fht_scans: i32           = 0;
var g_bf_mht_ep:    u32[1024]     = [0; 1024];
var g_bf_mht_base:  BceBase[1024] = [BceBase {}; 1024];
var g_bf_mht_epoch: u32           = 0;
var g_bf_mht_dirty: bool          = false;
var g_bf_mht_scans: i32           = 0;

struct BceLoopBrk {
    is_loop:    bool        = false,
    has_brk:    bool        = false,
    defer_base: i64         = 0,
    snap:       BceFlowSnap = BceFlowSnap {},
}

var g_bfs_facts: BceFact[>..<] = [];
var g_bfs_vgen:  BceGen[>..<]  = [];
var g_bfs_pgen:  BceGen[>..<]  = [];
var g_bfs_fgen:  BceGen[>..<]  = [];
var g_bfs_lins:  BceLin[>..<]  = [];
var g_bfs_sums:  BceSum[>..<]  = [];
var g_bfs_lest:  i32[>..<]     = [];

var g_bf_brk_stack: BceLoopBrk[>..<] = [];
var g_bf_brk_facts: BceFact[>..<]    = [];
var g_bf_brk_vgen:  BceGen[>..<]     = [];
var g_bf_brk_pgen:  BceGen[>..<]     = [];
var g_bf_brk_fgen:  BceGen[>..<]     = [];
var g_bf_brk_lins:  BceLin[>..<]     = [];
var g_bf_brk_lest:  i32[>..<]        = [];
var g_bf_defers:    u32[>..<]        = [];

var g_bce_nextgen: i32 = 0;
var g_bce_nexttmp: i32 = 0;

// Tmp base side tables (indexed by tmp id)
var g_bce_tmpival_has:  u8[>..<]  = [];
var g_bce_tmpival_lo:   i64[>..<] = [];
var g_bce_tmpival_hi:   i64[>..<] = [];
var g_bce_tmplen_pid:   i32[>..<] = [];
var g_bce_tmplen_slack: i8[>..<]  = [];

// Bellman-Ford scratch tables (zero per-query allocation, packed adjacency + dist cells)
var g_bf_nodes:             BceBase[>..<]     = [];
var g_bf_edges:             BceEdge[>..<]     = [];
var g_bf_dcell:             BceDistCell[>..<] = [];
var g_bf_to_buf:            BceBase[>..<]     = [];
var g_bf_res_buf:           i64[>..<]         = [];
var g_bf_ht_ep:             u32[1024]         = [0; 1024];
var g_bf_ht_base:           BceBase[1024]     = [BceBase {}; 1024];
var g_bf_ht_idx:            i32[1024]         = [0; 1024];
var g_bf_ht_epoch:          u32               = 0;
var g_bf_fwd_head:          i32[>..<]         = [];
var g_bf_fwd_edges:         BceAdjEdge[>..<]  = [];
var g_bf_rev_head:          i32[>..<]         = [];
var g_bf_rev_edges:         BceAdjEdge[>..<]  = [];
var g_bf_q0:                i32[>..<]         = [];
var g_bf_q1:                i32[>..<]         = [];
var g_bf_inq_epoch:         u32               = 0;
var g_bf_dist_epoch:        u32               = 0;
var g_bf_graph_valid:       bool              = false;
var g_bf_graph_mode:        u8                = BM_JUDGE;
var g_bf_graph_spec_ep:     u32               = 0;
var g_bf_graph_lelen_n:     i64               = 0;
var g_bf_graph_ix_n:        i64               = 0;
var g_bf_graph_rebound_tag: u32               = 0;
var g_bf_graph_seedglobals: bool              = false;
var g_bf_last_src:          i32               = -1;
var g_bf_last_rev:          bool              = false;
var g_bf_last_skip0:        bool              = false;
var g_bf_d0_fwd:            i64[>..<]         = [];
var g_bf_d0_rev:            i64[>..<]         = [];
var g_bf_d0_fwd_valid:      bool              = false;
var g_bf_d0_rev_valid:      bool              = false;
var g_bf_d0_has_neg:        bool              = false;
var g_bm_d0_fwd:            i64[>..<]         = [];
var g_bm_d0_rev:            i64[>..<]         = [];

// Meet scratch buffers & O(1) hash tables
var g_bm_phis:      BcePhi[>..<]  = [];
var g_bm_phi_mask:  u8[>..<]      = [];
var g_bm_to:        BceBase[>..<] = [];
var g_bm_to_noniso: BceBase[>..<] = [];
var g_bm_to_idx:    i32[>..<]     = [];
var g_bm_ax_from0:  i64[>..<]     = [];
var g_bm_ax_to0:    i64[>..<]     = [];
var g_bm_fa:        i64[>..<]     = [];
var g_bm_fb:        i64[>..<]     = [];
var g_bm_extra:     BceFact[>..<] = [];
var g_bm_fht_ep:    u32[512]      = [0; 512];
var g_bm_fht_idx:   i64[512]      = [0; 512];
var g_bm_fht_epoch: u32           = 0;
var g_bm_na_ep:     u32[1024]     = [0; 1024];
var g_bm_na_base:   BceBase[1024] = [BceBase {}; 1024];
var g_bm_na_epoch:  u32           = 0;
var g_bm_nb_ep:     u32[1024]     = [0; 1024];
var g_bm_nb_base:   BceBase[1024] = [BceBase {}; 1024];
var g_bm_nb_epoch:  u32           = 0;
var g_bm_to_ep:     u32[1024]     = [0; 1024];
var g_bm_to_base:   BceBase[1024] = [BceBase {}; 1024];
var g_bm_to_epoch:  u32           = 0;

// Structural equivalence classes for O(1) bce_distinct_types
struct BceTyClsKey {
    tag: u32 = 0, // (kind << 16) | (akind << 8) | (storage_u8)
    a:   u32 = 0, // sub_cls / decl / ix_arr
    b:   u32 = 0, // ix_upto
}

var g_bce_ty_cls:      u32[>..<]         = []; // 0=uncomputed, 1=fallback(contains NO_ID), >=2=class id
var g_bce_ty_cls_keys: BceTyClsKey[>..<] = [];
var g_bce_ty_cls_ht:   i32[>..<]         = []; // open-addressing hash table -> index in g_bce_ty_cls_keys (-1 empty)

// ============================================================================
// Per-Spec & Whole-Program Dense State
// ============================================================================

var g_bce_mode:        u8      = BM_JUDGE;
var g_bce_anybump:     bool    = false;
var g_bce_loopdepth:   i32     = 0;
var g_bce_probing:     bool    = false;
var g_bce_probefail:   bool    = false;
var g_bce_seedglobals: bool    = false;
var g_bce_slicelen:    BceTerm = BceTerm {};
var g_bce_judging:     u32     = NO_ID;

// Per-spec epoch (incremented on every bce_reset_spec_state)
var g_bce_spec_ep: u32 = 0;

// Places
var g_bce_places:         BcePlace[>..<] = [];
var g_bce_place_paths:    i32[>..<]      = [];
var g_bce_pl_head:        i32[>..<]      = []; // indexed by VarId (valid iff BVF_PL)
var g_bce_pl_ult_head:    i32[>..<]      = []; // indexed by VarId (valid iff BVF_PL_ULT)
var g_bce_pl_opaque:      i32[>..<]      = []; // pids with ultkind == UK_OPAQUE
var g_bce_pl_nonstatic:   i32[>..<]      = []; // pids with ultkind != UK_STATIC
var g_bce_pl_lenmut_ns:   i32[>..<]      = []; // pids with lenmut && ultkind != UK_STATIC
var g_bce_pl_slice_ns:    i32[>..<]      = []; // pids with slice && ultkind != UK_STATIC
var g_bce_pl_readsref_ns: i32[>..<]      = []; // pids with readsref && ultkind != UK_STATIC
var g_bce_pl_elem_ns:     i32[>..<]      = []; // pids with refcrossed && inelem && ultkind != UK_STATIC
var g_bce_kill_mark:      u32[>..<]      = []; // per-pid dedup epoch for indexed kills
var g_bce_kill_ep:        u32            = 0;
var g_bce_tmp_path:       i32[>..<]      = [];
var g_bce_tmp_path2:      i32[>..<]      = [];

// Local struct scalar fields
var g_bce_fields:    BceFieldEntry[>..<] = [];
var g_bce_fieldinvs: BceFieldInv[>..<]   = [];
var g_bce_sf_head:   i32[>..<]           = []; // indexed by VarId (valid iff BVF_SF)

// Packed per-VarId per-spec epoch + bitset (8 B/var vs 68 B/var!)
var g_bce_vf_ep:        u32[>..<] = [];
var g_bce_vf_bits:      u32[>..<] = [];
var g_bce_addrof_list:  u32[>..<] = [];
var g_bce_intvars_list: u32[>..<] = [];
var g_bce_wdecl_list:   u32[>..<] = [];

// Per-VarId intrusive lists: relpids (pid), classparams (param idx)
var g_bce_rel_head: i32[>..<]        = [];
var g_bce_rel_pool: BceIntNode[>..<] = [];
var g_bce_cls_head: i32[>..<]        = [];
var g_bce_cls_pool: BceIntNode[>..<] = [];

// Candidates & granted lelen
var g_bce_cands:       BceCand[>..<]   = [];
var g_bce_cand_idx:    i32[>..<]       = []; // VarId -> idx in g_bce_cands (valid iff BVF_CAND)
var g_bce_cand_le:     BcePidOff[>..<] = []; // flat pool for cand.le
var g_bce_lelen_off:   u32[>..<]       = []; // valid iff BVF_LELEN
var g_bce_lelen_len:   u32[>..<]       = [];
var g_bce_lelen_pool:  BcePidOff[>..<] = [];
var g_bce_rebound_ep:  u32[>..<]       = []; // indexed by PlaceId (current spec)
var g_bce_rebound_tag: u32             = 0;
var g_bce_rec_pass:    i32             = 0;
var g_bce_rec_dropped: bool            = false;

// Index arrays (program-wide) & ixpid (per-spec)
var g_bce_indexarr_has:  u8[>..<]  = []; // indexed by VarId
var g_bce_indexarr_list: u32[>..<] = [];
var g_bce_ixpid:         i32[>..<] = []; // indexed by VarId (-1 unset)

// Global invariants (program-wide)
var g_bce_gge0:      i8[>..<]  = []; // -1 not cand, 0 dropped, 1 alive (indexed by VarId)
var g_bce_gge0_list: u32[>..<] = [];
var g_bce_gaddr:     u8[>..<]  = []; // indexed by VarId
var g_bce_gdep_on:   bool      = false;
var g_bce_gdep_ep:   u32       = 0;
var g_bce_gdep_seen: u32[>..<] = []; // indexed by VarId
var g_bce_gdep_pool: u32[>..<] = []; // gge0 VarIds queried via bce_ge0 during current tree check

// Compact per-spec derived memoization table (72 KB static vs 16.6 MB per-node!)
var g_bce_der_nid:    u32[2048]            = [0; 2048];
var g_bce_der_ep:     u32[2048]            = [0; 2048];
var g_bce_der_gen:    i32[2048]            = [0; 2048];
var g_bce_der_term:   BceTerm[2048]        = [BceTerm {}; 2048];
var g_bce_der_tag:    u32                  = 0;
var g_bce_effterms:   u32[>..<]            = [];   // per-spec effectful Binary NodeIds
var g_bce_comp_keys:  u32[>..<]            = [];   // sparse Assign NodeId -> synthetic Binary NodeId
var g_bce_comp_vals:  u32[>..<]            = [];
var g_bce_probe_undo: BceDerivedUndo[>..<] = [];

// Kill-summary sinks (active during KillsScope; stack-saved for nesting!)
var g_bce_ks_active:  bool      = false;
var g_bce_ks_use_k:   bool      = false;
var g_bce_ks_use_sh:  bool      = false;
var g_bce_ks_use_rb:  bool      = false;
var g_bce_ks_use_vk:  bool      = false;
var g_bce_ks_k_ep:    u32       = 0;
var g_bce_ks_sh_ep:   u32       = 0;
var g_bce_ks_rb_ep:   u32       = 0;
var g_bce_ks_vk_ep:   u32       = 0;
var g_bce_ks_k_mark:  u32[>..<] = [];   // indexed by PlaceId
var g_bce_ks_sh_mark: u32[>..<] = [];   // indexed by PlaceId
var g_bce_ks_rb_mark: u32[>..<] = [];   // indexed by PlaceId
var g_bce_ks_vk_mark: u32[>..<] = [];   // indexed by VarId
var g_bce_ks_k_list:  i32[>..<] = [];
var g_bce_ks_sh_list: i32[>..<] = [];
var g_bce_ks_rb_list: i32[>..<] = [];
var g_bce_ks_vk_list: u32[>..<] = [];
var g_bce_ks_next_ep: u32       = 0;

// Fresh variables set for HasKillEffects (stack-saved via epoch)
var g_bce_fresh_active: bool      = false;
var g_bce_fresh_cur_ep: u32       = 0;
var g_bce_fresh_mark:   u32[>..<] = []; // indexed by VarId
var g_bce_fresh_next:   u32       = 0;

// Active effect-summary builder (when g_bce_eff_on == true)
var g_bce_eff_on:      bool      = false;
var g_bce_eff_cur_p:   i32[>..<] = [];
var g_bce_eff_cur_ip:  i32[>..<] = [];
var g_bce_eff_cur_v:   u32[>..<] = [];
var g_bce_eff_cur_iv:  u32[>..<] = [];
var g_bce_eff_cur_op:  bool      = false;
var g_bce_eff_cur_iop: bool      = false;

// Whole-program effect summaries & call graph (indexed by FnSpecId)
var g_bce_effects:      BceEffects[>..<] = [];
var g_bce_eff_params:   i32[>..<]        = [];
var g_bce_eff_vars:     u32[>..<]        = [];
var g_bce_cg_head:      i32[>..<]        = [];
var g_bce_cg_pool:      BceIntNode[>..<] = [];
var g_bce_rev_cg_head:  i32[>..<]        = [];
var g_bce_rev_cg_pool:  BceIntNode[>..<] = [];
var g_bce_nsites:       i32[>..<]        = [];
var g_bce_self_sites:   i32[>..<]        = [];
var g_bce_opaque_sp:    u8[>..<]         = [];
var g_bce_calleesfirst: u32[>..<]        = [];

// Interfaces & call site matrices (indexed by FnSpecId)
var g_bce_iface_built: u8[>..<]           = [];
var g_bce_iface_off:   u32[>..<]          = [];
var g_bce_iface_len:   u32[>..<]          = [];
var g_bce_iface_bases: BceIfaceBase[>..<] = [];
var g_bce_sites:       BceSiteRec[>..<]   = [];
var g_bce_site_cells:  i64[>..<]          = [];

// Checkfree spans & verified call chains
var g_bce_cf_spans:      BceSpan[>..<]    = [];
var g_bce_af_spans:      BceSpan[>..<]    = [];
var g_bce_af_owner:      u32[>..<]        = []; // indexed by FnSpecId -> originating abortfree AstFn id (NO_ID if none)
var g_bce_tot_spans:     BceSpan[>..<]    = [];
var g_bce_tot_owner:     u32[>..<]        = []; // indexed by FnSpecId -> originating total AstFn id (NO_ID if none)
var g_bce_loop_decs:     BceLoopDec[>..<] = [];
var g_bce_fn_dec_sp:     u32              = NO_ID;
var g_bce_fn_dec_expr:   u32              = NO_ID;
var g_bce_fn_dec_m0:     BceBase          = BceBase {};
var g_bce_fn_dec_has:    bool             = false;
var g_bce_self_req_nids: u32[>..<]        = [];
var g_bce_no_derived:    bool             = false;
var g_bce_fn_spans:      BceSpan[>..<]    = [];
var g_bce_ver_off:       u32[>..<]        = []; // indexed by FnSpecId (0 if unverified? use has!)
var g_bce_ver_len:       u32[>..<]        = [];
var g_bce_ver_has:       u8[>..<]         = [];
var g_bce_ver_chains:    u32[>..<]        = [];
var g_bce_inlined:       u32[>..<]        = []; // Stack of InlineBlock NodeIds

// ============================================================================
// Table Sizing Helpers
// ============================================================================

fn bce_ensure_var_tables() {
    let n = g_tc_vars.len;
    if g_bce_vf_ep.len < n { g_bce_vf_ep.resize(n, 0); }
    if g_bce_vf_bits.len < n { g_bce_vf_bits.resize(n, 0); }
    if g_bce_pl_head.len < n { g_bce_pl_head.resize(n, -1); }
    if g_bce_pl_ult_head.len < n { g_bce_pl_ult_head.resize(n, -1); }
    if g_bce_sf_head.len < n { g_bce_sf_head.resize(n, -1); }
    if g_bce_rel_head.len < n { g_bce_rel_head.resize(n, -1); }
    if g_bce_cls_head.len < n { g_bce_cls_head.resize(n, -1); }
    if g_bce_cand_idx.len < n { g_bce_cand_idx.resize(n, -1); }
    if g_bce_lelen_off.len < n { g_bce_lelen_off.resize(n, 0); }
    if g_bce_lelen_len.len < n { g_bce_lelen_len.resize(n, 0); }
    if g_bce_indexarr_has.len < n { g_bce_indexarr_has.resize(n, 0); }
    if g_bce_ixpid.len < n { g_bce_ixpid.resize(n, -1); }
    if g_bce_gge0.len < n { g_bce_gge0.resize(n, -1); }
    if g_bce_gaddr.len < n { g_bce_gaddr.resize(n, 0); }
    if g_bce_gdep_seen.len < n { g_bce_gdep_seen.resize(n, 0); }
    if g_bce_ks_vk_mark.len < n { g_bce_ks_vk_mark.resize(n, 0); }
    if g_bce_fresh_mark.len < n { g_bce_fresh_mark.resize(n, 0); }
}

fn bce_ensure_node_tables() {
    let n = g_ast_nodes.len;
    if g_bce_nobc.len < n { g_bce_nobc.resize(n, 0); }
    if g_bce_slice_bc.len < n { g_bce_slice_bc.resize(n, SBC_ALL); }
    if g_bce_nonneg.len < n { g_bce_nonneg.resize(n, 0); }
    if g_bce_specidx.len < n { g_bce_specidx.resize(n, 0); }
    let fn_n = g_ast_fors.len;
    if g_bce_for_fixedlen.len < fn_n { g_bce_for_fixedlen.resize(fn_n, 0); }
    if g_bce_for_lenbound.len < fn_n { g_bce_for_lenbound.resize(fn_n, -1); }
    if g_bce_for_lenexact.len < fn_n { g_bce_for_lenexact.resize(fn_n, 0); }
}

fn bce_ensure_place_marks() {
    let n = g_bce_places.len;
    while g_bce_rebound_ep.len < n { g_bce_rebound_ep.push(0); }
    while g_bce_ks_k_mark.len < n { g_bce_ks_k_mark.push(0); }
    while g_bce_ks_sh_mark.len < n { g_bce_ks_sh_mark.push(0); }
    while g_bce_ks_rb_mark.len < n { g_bce_ks_rb_mark.push(0); }
    while g_bce_kill_mark.len < n { g_bce_kill_mark.push(0); }
}

fn bce_ensure_spec_tables() {
    let n = g_tc_specs.len;
    while g_bce_effects.len < n { g_bce_effects.push(BceEffects {}); }
    while g_bce_cg_head.len < n { g_bce_cg_head.push(-1); }
    while g_bce_rev_cg_head.len < n { g_bce_rev_cg_head.push(-1); }
    while g_bce_nsites.len < n { g_bce_nsites.push(0); }
    while g_bce_self_sites.len < n { g_bce_self_sites.push(0); }
    while g_bce_opaque_sp.len < n { g_bce_opaque_sp.push(0); }
    while g_bce_iface_built.len < n { g_bce_iface_built.push(0); }
    while g_bce_iface_off.len < n { g_bce_iface_off.push(0); }
    while g_bce_iface_len.len < n { g_bce_iface_len.push(0); }
    while g_bce_sites.len < n { g_bce_sites.push(BceSiteRec {}); }
    while g_bce_ver_off.len < n { g_bce_ver_off.push(0); }
    while g_bce_ver_len.len < n { g_bce_ver_len.push(0); }
    while g_bce_ver_has.len < n { g_bce_ver_has.push(0); }
}

fn bce_reset_all() {
    g_bce_nobc.clear();
    g_bce_slice_bc.clear();
    g_bce_nonneg.clear();
    g_bce_specidx.clear();
    g_bce_for_fixedlen.clear();
    g_bce_for_lenbound.clear();
    g_bce_for_lenexact.clear();
    g_bce_loop_hoists.clear();
    g_bce_hoist_refs.clear();
    g_bce_hoist_fields.clear();
    g_bce_hoist_fpaths.clear();

    g_bce_idxelided = 0;
    g_bce_idxtotal = 0;
    g_bce_slelided = 0;
    g_bce_sltotal = 0;
    g_bce_lineout.clear();
    g_bce_line_ht.clear();
    g_bce_cf_fails.clear();
    g_bce_claim_checks.clear();
    g_bce_query_count = 0;
    g_bce_budget_hit = false;

    g_bf_facts.clear();
    g_bf_vgen.clear();
    g_bf_pgen.clear();
    g_bf_fgen.clear();
    g_bf_lins.clear();
    g_bf_sums.clear();
    g_bf_lest.clear();
    g_bf_pgen_ep.clear();
    g_bf_pgen_pos.clear();
    g_bf_pgen_epoch = 0;
    g_bf_fht_dirty = false;
    g_bf_fht_scans = 0;
    g_bf_mht_dirty = false;
    g_bf_mht_scans = 0;
    g_bf_graph_valid = false;
    g_bf_last_src = -1;
    g_bf_d0_fwd_valid = false;
    g_bf_d0_rev_valid = false;
    g_bf_d0_has_neg = false;
    g_bf_fht_epoch += 1;
    if g_bf_fht_epoch == 0 {
        var zi: i64 = 0;
        while zi < BF_FHT_SIZE { g_bf_fht_ep[zi] = 0; zi += 1; }
        g_bf_fht_epoch = 1;
    }
    g_bf_mht_epoch += 1;
    if g_bf_mht_epoch == 0 {
        var zi: i64 = 0;
        while zi < BF_MHT_SIZE { g_bf_mht_ep[zi] = 0; zi += 1; }
        g_bf_mht_epoch = 1;
    }
    g_bf_dcell.clear();
    g_bf_inq_epoch = 0;
    g_bf_dist_epoch = 0;
    g_bfs_facts.clear();
    g_bfs_vgen.clear();
    g_bfs_pgen.clear();
    g_bfs_fgen.clear();
    g_bfs_lins.clear();
    g_bfs_sums.clear();
    g_bfs_lest.clear();
    g_bf_brk_stack.clear();
    g_bf_brk_facts.clear();
    g_bf_brk_vgen.clear();
    g_bf_brk_pgen.clear();
    g_bf_brk_fgen.clear();
    g_bf_brk_lins.clear();
    g_bf_brk_lest.clear();
    g_bf_defers.clear();
    g_bce_nextgen = 0;
    g_bce_nexttmp = 0;
    g_bce_tmpival_has.clear();
    g_bce_tmpival_lo.clear();
    g_bce_tmpival_hi.clear();
    g_bce_tmplen_pid.clear();
    g_bce_tmplen_slack.clear();

    g_bce_mode = BM_JUDGE;
    g_bce_anybump = false;
    g_bce_loopdepth = 0;
    g_bce_probing = false;
    g_bce_probefail = false;
    g_bce_seedglobals = false;
    g_bce_slicelen = BceTerm {};
    g_bce_judging = NO_ID;

    g_bce_spec_ep = 0;
    g_bce_places.clear();
    g_bce_place_paths.clear();
    g_bce_pl_head.clear();
    g_bce_pl_ult_head.clear();
    g_bce_pl_opaque.clear();
    g_bce_pl_nonstatic.clear();
    g_bce_pl_lenmut_ns.clear();
    g_bce_pl_slice_ns.clear();
    g_bce_pl_readsref_ns.clear();
    g_bce_pl_elem_ns.clear();
    g_bce_kill_mark.clear();
    g_bce_kill_ep = 0;
    g_bf_d0_fwd.clear();
    g_bf_d0_rev.clear();
    g_bm_d0_fwd.clear();
    g_bm_d0_rev.clear();
    g_bm_phi_mask.clear();
    g_bm_to_noniso.clear();
    g_bm_ax_from0.clear();
    g_bm_ax_to0.clear();
    g_bce_ty_cls.clear();
    g_bce_ty_cls_keys.clear();
    g_bce_ty_cls_ht.clear();
    g_bce_fields.clear();
    g_bce_fieldinvs.clear();
    g_bce_sf_head.clear();
    g_bce_vf_ep.clear();
    g_bce_vf_bits.clear();
    g_bce_addrof_list.clear();
    g_bce_intvars_list.clear();
    g_bce_wdecl_list.clear();
    g_bce_rel_head.clear();
    g_bce_rel_pool.clear();
    g_bce_cls_head.clear();
    g_bce_cls_pool.clear();
    g_bce_cands.clear();
    g_bce_cand_idx.clear();
    g_bce_cand_le.clear();
    g_bce_lelen_off.clear();
    g_bce_lelen_len.clear();
    g_bce_lelen_pool.clear();
    g_bce_rebound_ep.clear();
    g_bce_rebound_tag = 0;
    g_bce_indexarr_has.clear();
    g_bce_indexarr_list.clear();
    g_bce_ixpid.clear();
    g_bce_gge0.clear();
    g_bce_gge0_list.clear();
    g_bce_gaddr.clear();
    g_bce_gdep_on = false;
    g_bce_gdep_ep = 0;
    g_bce_gdep_seen.clear();
    g_bce_gdep_pool.clear();
    g_bce_der_tag += 1;
    if g_bce_der_tag == 0 {
        var z: i64 = 0;
        while z < DER_HT_SIZE { g_bce_der_ep[z] = 0; z += 1; }
        g_bce_der_tag = 1;
    }
    g_bce_effterms.clear();
    g_bce_comp_keys.clear();
    g_bce_comp_vals.clear();
    g_bce_probe_undo.clear();

    g_bce_ks_active = false;
    g_bce_ks_use_k = false;
    g_bce_ks_use_sh = false;
    g_bce_ks_use_rb = false;
    g_bce_ks_use_vk = false;
    g_bce_ks_k_mark.clear();
    g_bce_ks_sh_mark.clear();
    g_bce_ks_rb_mark.clear();
    g_bce_ks_vk_mark.clear();
    g_bce_ks_k_list.clear();
    g_bce_ks_sh_list.clear();
    g_bce_ks_rb_list.clear();
    g_bce_ks_vk_list.clear();
    g_bce_ks_next_ep = 0;

    g_bce_fresh_active = false;
    g_bce_fresh_cur_ep = 0;
    g_bce_fresh_mark.clear();
    g_bce_fresh_next = 0;

    g_bce_eff_on = false;
    g_bce_eff_cur_p.clear();
    g_bce_eff_cur_ip.clear();
    g_bce_eff_cur_v.clear();
    g_bce_eff_cur_iv.clear();
    g_bce_eff_cur_op = false;
    g_bce_eff_cur_iop = false;

    g_bce_effects.clear();
    g_bce_eff_params.clear();
    g_bce_eff_vars.clear();
    g_bce_cg_head.clear();
    g_bce_cg_pool.clear();
    g_bce_rev_cg_head.clear();
    g_bce_rev_cg_pool.clear();
    g_bce_nsites.clear();
    g_bce_self_sites.clear();
    g_bce_opaque_sp.clear();
    g_bce_calleesfirst.clear();
    g_bce_iface_built.clear();
    g_bce_iface_off.clear();
    g_bce_iface_len.clear();
    g_bce_iface_bases.clear();
    g_bce_sites.clear();
    g_bce_site_cells.clear();
    g_bce_cf_spans.clear();
    g_bce_af_spans.clear();
    g_bce_af_owner.clear();
    g_bce_tot_spans.clear();
    g_bce_tot_owner.clear();
    g_bce_loop_decs.clear();
    g_bce_fn_dec_sp = NO_ID;
    g_bce_fn_dec_expr = NO_ID;
    g_bce_fn_dec_has = false;
    g_bce_self_req_nids.clear();
    g_bce_no_derived = false;
    g_bce_fn_spans.clear();
    g_bce_ver_off.clear();
    g_bce_ver_len.clear();
    g_bce_ver_has.clear();
    g_bce_ver_chains.clear();
    g_bce_inlined.clear();

    bce_ensure_var_tables();
    bce_ensure_node_tables();
    bce_ensure_spec_tables();
}

// ============================================================================
// Integer & Type Helpers
// ============================================================================

fn bce_int_bits(st: i8) -> i64 {
    if st == IS_I8 || st == IS_U8 { return 8; }
    if st == IS_I16 || st == IS_U16 { return 16; }
    if st == IS_I32 || st == IS_U32 { return 32; }
    if st == IS_I64 || st == IS_U64 { return 64; }
    return 64;
}

fn bce_int_range(st: i8) -> i64, i64 {
    if st == IS_I8 { return -128, 127; }
    if st == IS_I16 { return -32768, 32767; }
    if st == IS_I32 { return -2147483648, 2147483647; }
    if st == IS_I64 { return BCE_MIN_I64, BCE_INF; }
    if st == IS_U8 { return 0, 255; }
    if st == IS_U16 { return 0, 65535; }
    if st == IS_U32 { return 0, 4294967295; }
    if st == IS_U64 { return 0, BCE_INF; }
    return BCE_MIN_I64, BCE_INF;
}

fn bce_sat_add(a: i64, b: i64) -> i64 {
    if a == BCE_INF || b == BCE_INF { return BCE_INF; }
    if b > 0 && a > BCE_INF - 1 - b { return BCE_INF; }
    if b < 0 && a < BCE_MIN_I64 - b { return -BCE_CCAP; }
    let r = a + b;
    if r < -BCE_CCAP { return -BCE_CCAP; }
    return r;
}

fn bce_sat_sub(a: i64, b: i64) -> i64 {
    if b == BCE_MIN_I64 {
        if a >= 0 { return BCE_INF; }
        return (a + BCE_INF) + 1;
    }
    return bce_sat_add(a, -b);
}

fn bce_max_before_add(hi: i64, c: i64) -> i64 {
    // Upper bound `hi - c` without treating finite INT64_MAX (`BCE_INF`) as symbolic infinity.
    if hi == BCE_INF { return BCE_INF - c; }
    return bce_sat_sub(hi, c);
}

fn bce_small_off(c: i64) -> bool {
    return c > -BCE_OFFCAP && c < BCE_OFFCAP;
}

fn bce_mul_in(a: i64, b: i64) -> bool, i64 {
    if a >= BCE_CCAP || a <= -BCE_CCAP || b >= BCE_CCAP || b <= -BCE_CCAP { return false, 0; }
    if a == 0 || b == 0 { return true, 0; }
    let aa = if a < 0 { -a } else { a };
    let bb = if b < 0 { -b } else { b };
    if aa > BCE_CCAP / bb { return false, 0; }
    return true, a * b;
}

fn bce_base_eq(a: BceBase, b: BceBase) -> bool {
    return a.id == b.id && a.gen == b.gen && a.kind == b.kind;
}

fn bce_zero() -> BceBase {
    return BceBase { kind: BK_ZERO, id: 0, gen: 0 };
}

fn bce_tmp_b(id: i32) -> BceBase {
    return BceBase { kind: BK_TMP, id: id, gen: 0 };
}

fn bce_is_index_t(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && (t.flags & TYF_HAS_IX) != 0;
}

fn bce_ix_arr(tid: u32) -> u32 {
    if !bce_is_index_t(tid) { return NO_ID; }
    let det = g_ast_types[tid as i64].detail_id;
    if det == NO_ID || det >= g_tc_ty_pool.len { return NO_ID; }
    return g_tc_ty_pool[det as i64];
}

fn bce_ix_upto(tid: u32) -> bool {
    if !bce_is_index_t(tid) { return false; }
    return (g_ast_types[tid as i64].flags & TYF_IX_UPTO) != 0;
}

fn bce_arr_size(tid: u32) -> i64 {
    if tid == NO_ID || tid >= g_ast_types.len { return -1; }
    let det = g_ast_types[tid as i64].detail_id;
    if det == NO_ID || det >= g_tc_ty_size.len { return -1; }
    return g_tc_ty_size[det as i64];
}

fn bce_machine_int(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    return t.kind == TY_INT && t.storage != IS_U64 && t.storage != IS_VARINT;
}

fn bce_int_base_var(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let ty = g_tc_vars[vid as i64].type_id;
    return bce_machine_int(ty) || bce_is_index_t(ty);
}

fn bce_is_slice_ref(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_REF || t.sub == NO_ID { return false; }
    return g_ast_types[t.sub as i64].kind == TY_SLICE;
}

fn bce_len_trackable(tid: u32) -> bool {
    var t_id = tid;
    if t_id == NO_ID || t_id >= g_ast_types.len { return false; }
    if g_ast_types[t_id as i64].kind == TY_REF {
        t_id = g_ast_types[t_id as i64].sub;
        if t_id == NO_ID { return false; }
    }
    let t = g_ast_types[t_id as i64];
    return t.kind == TY_SLICE || (t.kind == TY_ARRAY && t.akind != AK_FIXED);
}

fn bce_fits_type(tid: u32, lo: i64, hi: i64) -> bool {
    if !bce_machine_int(tid) { return false; }
    let tlo, thi = bce_int_range(g_ast_types[tid as i64].storage);
    return lo >= tlo && hi <= thi;
}

fn bce_node_ty(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nty.len { return NO_ID; }
    return g_tc_nty[nid as i64];
}

fn bce_op_type(bin_nid: u32) -> u32 {
    return bce_node_ty(g_ast_nodes[bin_nid as i64].a);
}

fn bce_dot_is_field(nid: u32) -> bool {
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_DOT || n.a == NO_ID { return false; }
    let ni = nid as i64;
    if ni >= g_tc_nbi.len { return false; }
    if g_tc_nbi[ni] != B_NONE { return false; }
    if (g_tc_nflags[ni] & TCNF_VARIANT_CONST) != 0 { return false; }
    return g_tc_naux[ni] != NO_ID;
}

fn bce_field_type_of(dot_nid: u32) -> u32 {
    if !bce_dot_is_field(dot_nid) { return NO_ID; }
    let n = g_ast_nodes[dot_nid as i64];
    let fi = g_tc_naux[dot_nid as i64];
    var ot_id = bce_node_ty(n.a);
    if ot_id == NO_ID { return NO_ID; }
    if g_ast_types[ot_id as i64].kind == TY_REF {
        ot_id = g_ast_types[ot_id as i64].sub;
        if ot_id == NO_ID { return NO_ID; }
    }
    let ot = g_ast_types[ot_id as i64];
    if ot.kind == TY_STRUCT {
        let si = if ot_id < g_tc_ty_inst.len { g_tc_ty_inst[ot_id as i64] } else { NO_ID };
        if si != NO_ID && si < g_tc_sinsts.len {
            let inst = g_tc_sinsts[si as i64];
            if fi < inst.ftypes_len { return g_tc_type_ids[(inst.ftypes_off + fi) as i64]; }
        }
        let st = g_ast_structs[ot.sub as i64];
        if fi < st.fields_len { return g_ast_fields[(st.fields_off + fi) as i64].type_id; }
    } else if ot.kind == TY_VARIANT {
        let ei = if ot.sub != NO_ID && ot.sub < g_tc_ty_inst.len { g_tc_ty_inst[ot.sub as i64] } else { NO_ID };
        if ei != NO_ID && ei < g_tc_einsts.len {
            let einst = g_tc_einsts[ei as i64];
            if ot.variant_idx < einst.vft_len {
                let run = g_tc_vruns[(einst.vft_off + ot.variant_idx) as i64];
                if fi < run.fields_len { return g_tc_type_ids[(run.ftypes_off + fi) as i64]; }
            }
        }
        if ot.sub != NO_ID {
            let en = g_ast_enums[g_ast_types[ot.sub as i64].sub as i64];
            if ot.variant_idx < en.vars_len {
                let vdecl = g_ast_variants[(en.vars_off + ot.variant_idx) as i64];
                if fi < vdecl.fields_len { return g_ast_fields[(vdecl.fields_off + fi) as i64].type_id; }
            }
        }
    }
    return NO_ID;
}

fn bce_reads_stored_ref(nid: u32) -> bool {
    let et = bce_node_ty(nid);
    if et != NO_ID && tc_is_ref_or_slice(et) { return true; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_DOT && n.kind != NK_INDEX { return false; }
    var ot = bce_node_ty(n.a);
    if ot == NO_ID { return false; }
    if g_ast_types[ot as i64].kind == TY_REF {
        ot = g_ast_types[ot as i64].sub;
        if ot == NO_ID { return false; }
    }
    if n.kind == NK_INDEX {
        let t = g_ast_types[ot as i64];
        if t.kind == TY_ARRAY || t.kind == TY_SLICE {
            return t.sub != NO_ID && tc_is_ref_or_slice(t.sub);
        }
        return false;
    }
    let ft = bce_field_type_of(nid);
    return ft != NO_ID && (tc_is_ref_or_slice(ft) || g_ast_types[ft as i64].kind == TY_GENERIC);
}

fn bce_decl_cap(nid: u32) -> i64 {
    var cur = nid;
    if cur == NO_ID { return -1; }
    let n0 = g_ast_nodes[cur as i64];
    if n0.kind == NK_UNARY && n0.op == TK_BITAND { cur = n0.a; }
    if cur == NO_ID { return -1; }
    let n = g_ast_nodes[cur as i64];
    var tid = NO_ID;
    if n.kind == NK_IDENT {
        let vid = g_tc_nsym[cur as i64];
        if vid != NO_ID && vid < g_tc_vars.len { tid = g_tc_vars[vid as i64].type_id; }
    } else if n.kind == NK_DOT {
        tid = bce_field_type_of(cur);
    }
    if tid == NO_ID { return -1; }
    if g_ast_types[tid as i64].kind == TY_REF { tid = g_ast_types[tid as i64].sub; }
    if tid == NO_ID { return -1; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_ARRAY || t.akind != AK_LIMITED { return -1; }
    return bce_arr_size(tid);
}

fn bce_index_in_range_by_type(ix_nid: u32) -> bool {
    let n = g_ast_nodes[ix_nid as i64];
    var at = bce_node_ty(n.a);
    if at != NO_ID && tc_is_plain_ref(at) { at = g_ast_types[at as i64].sub; }
    if at == NO_ID || g_ast_types[at as i64].kind != TY_ARRAY || g_ast_types[at as i64].akind != AK_FIXED {
        return false;
    }
    let sz = bce_arr_size(at);
    if sz <= 0 { return false; }
    let idxn = g_ast_nodes[n.b as i64];
    if idxn.kind == NK_INTLIT {
        let iv = g_ast_i64s[idxn.a as i64];
        return (idxn.flags & NF_FLAG0) == 0 && iv >= 0 && iv < sz;
    }
    let it = bce_node_ty(n.b);
    if it == NO_ID || g_ast_types[it as i64].kind != TY_INT { return false; }
    let lo, hi = bce_int_range(g_ast_types[it as i64].storage);
    return lo >= 0 && hi < sz;
}

fn bce_ty_cls_hash(k: BceTyClsKey) -> u64 {
    var h: u64 = ((k.tag as u64) * 0x9E3779B97F4A7C15) ^ ((k.a as u64) * 0xBF58476D1CE4E5B9) ^ k.b;
    h = (h ^ (h >> 30)) * 0x94D049BB133111EB;
    return h ^ (h >> 31);
}

fn bce_ty_cls_intern(k: BceTyClsKey) -> u32 {
    if g_bce_ty_cls_ht.len == 0 || (g_bce_ty_cls_keys.len + 1) * 2 >= g_bce_ty_cls_ht.len {
        let new_n = if g_bce_ty_cls_ht.len == 0 { 512 } else { g_bce_ty_cls_ht.len * 2 };
        g_bce_ty_cls_ht.clear();
        var z: i64 = 0;
        while z < new_n { g_bce_ty_cls_ht.push(-1); z += 1; }
        let mask = (new_n - 1) as u64;
        var i: i64 = 0;
        while i < g_bce_ty_cls_keys.len {
            var sl = (bce_ty_cls_hash(g_bce_ty_cls_keys[i]) & mask) as i64;
            while g_bce_ty_cls_ht[sl] >= 0 { sl = (((sl + 1) as u64) & mask) as i64; }
            g_bce_ty_cls_ht[sl] = i as i32;
            i += 1;
        }
    }
    let mask = (g_bce_ty_cls_ht.len - 1) as u64;
    var sl = (bce_ty_cls_hash(k) & mask) as i64;
    while true {
        let idx = g_bce_ty_cls_ht[sl];
        if idx < 0 {
            let nid = g_bce_ty_cls_keys.len as i32;
            g_bce_ty_cls_keys.push(k);
            g_bce_ty_cls_ht[sl] = nid;
            return (nid + 2) as u32;
        }
        let ex = g_bce_ty_cls_keys[idx as i64];
        if ex.tag == k.tag && ex.a == k.a && ex.b == k.b {
            return (idx + 2) as u32;
        }
        sl = (((sl + 1) as u64) & mask) as i64;
    }
    return 1;
}

recursive fn bce_ty_cls(tid: u32) -> u32 {
    if tid == NO_ID || tid >= g_ast_types.len { return 1; }
    let ti = tid as i64;
    if ti < g_bce_ty_cls.len {
        let cached = g_bce_ty_cls[ti];
        if cached != 0 { return cached; }
    } else {
        let want = g_ast_types.len;
        while g_bce_ty_cls.len < want { g_bce_ty_cls.push(0); }
    }
    let t = g_ast_types[ti];
    var res: u32 = 1;
    if t.kind == TY_INT {
        let ix = if (t.flags & TYF_HAS_IX) != 0 { 1 as u32 } else { 0 as u32 };
        let tag: u32 = ((TY_INT as u32) << 16) | (ix << 8) | (t.storage as u8);
        let xa = if ix != 0 { bce_ix_arr(tid) } else { 0 };
        let xu = if ix != 0 { if bce_ix_upto(tid) { 1 as u32 } else { 0 as u32 } } else { 0 };
        res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: xa, b: xu });
    } else if t.kind == TY_FLT {
        let tag: u32 = ((TY_FLT as u32) << 16) | (t.storage as u8);
        res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: 0, b: 0 });
    } else if t.kind == TY_STRUCT || t.kind == TY_ENUM {
        let tag: u32 = (t.kind as u32) << 16;
        res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: t.sub, b: 0 });
    } else if t.kind == TY_ARRAY {
        let sc = bce_ty_cls(t.sub);
        if sc >= 2 {
            let tag: u32 = ((TY_ARRAY as u32) << 16) | ((t.akind as u32) << 8);
            res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: sc, b: 0 });
        }
    } else if t.kind == TY_SLICE || t.kind == TY_REF {
        let sc = bce_ty_cls(t.sub);
        if sc >= 2 {
            let tag: u32 = (t.kind as u32) << 16;
            res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: sc, b: 0 });
        }
    } else {
        let tag: u32 = (t.kind as u32) << 16;
        res = bce_ty_cls_intern(BceTyClsKey { tag: tag, a: 0, b: 0 });
    }
    g_bce_ty_cls[ti] = res;
    return res;
}

recursive fn bce_distinct_types_slow(a_id: u32, b_id: u32) -> bool {
    if a_id == b_id || a_id == NO_ID || b_id == NO_ID { return false; }
    let a = g_ast_types[a_id as i64];
    let b = g_ast_types[b_id as i64];
    if a.kind != b.kind { return true; }
    if a.kind == TY_INT {
        let aix = (a.flags & TYF_HAS_IX) != 0;
        let bix = (b.flags & TYF_HAS_IX) != 0;
        if a.storage != b.storage || aix != bix { return true; }
        if aix {
            return bce_ix_arr(a_id) != bce_ix_arr(b_id) || bce_ix_upto(a_id) != bce_ix_upto(b_id);
        }
        return false;
    }
    if a.kind == TY_FLT { return a.storage != b.storage; }
    if a.kind == TY_STRUCT { return a.sub != b.sub; }
    if a.kind == TY_ENUM { return a.sub != b.sub; }
    if a.kind == TY_ARRAY {
        return a.akind != b.akind || bce_distinct_types_slow(a.sub, b.sub);
    }
    if a.kind == TY_SLICE || a.kind == TY_REF {
        return bce_distinct_types_slow(a.sub, b.sub);
    }
    return false;
}

fn bce_distinct_types(a_id: u32, b_id: u32) -> bool {
    if a_id == b_id || a_id == NO_ID || b_id == NO_ID { return false; }
    let ca = bce_ty_cls(a_id);
    let cb = bce_ty_cls(b_id);
    if ca >= 2 && cb >= 2 { return ca != cb; }
    return bce_distinct_types_slow(a_id, b_id);
}

recursive fn bce_holds_len(tid: u32, refs: bool, lens: bool, depth: i32) -> bool {
    if tid == NO_ID || depth > 32 { return true; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_SLICE { return lens; }
    if t.kind == TY_REF { return refs; }
    if t.kind == TY_ARRAY {
        return (lens && t.akind != AK_FIXED) || bce_holds_len(t.sub, refs, lens, depth + 1);
    }
    if t.kind == TY_STRUCT {
        let si = if tid < g_tc_ty_inst.len { g_tc_ty_inst[tid as i64] } else { NO_ID };
        if si == NO_ID || si >= g_tc_sinsts.len { return true; }
        let inst = g_tc_sinsts[si as i64];
        var fi: u32 = 0;
        while fi < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
            if ft != NO_ID && bce_holds_len(ft, refs, lens, depth + 1) { return true; }
            fi += 1;
        }
        return false;
    }
    if t.kind == TY_ENUM || t.kind == TY_VARIANT {
        let etid = if t.kind == TY_ENUM { tid } else { t.sub };
        let ei = if etid != NO_ID && etid < g_tc_ty_inst.len { g_tc_ty_inst[etid as i64] } else { NO_ID };
        if ei == NO_ID || ei >= g_tc_einsts.len { return true; }
        let inst = g_tc_einsts[ei as i64];
        var vi: u32 = 0;
        while vi < inst.vft_len {
            let run = g_tc_vruns[(inst.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && bce_holds_len(ft, refs, lens, depth + 1) { return true; }
                fi += 1;
            }
            vi += 1;
        }
        return false;
    }
    if t.kind == TY_GENERIC { return true; }
    return false;
}

fn bce_holds_ref(tid: u32) -> bool {
    return bce_holds_len(tid, true, false, 0);
}

// ============================================================================
// Flat Flow Operations (Gens, Push/Restore/Pop, AddFact)
// ============================================================================

fn bce_gen_get(arr: const BceGen[:], id: i32) -> i32 {
    var lo: i64 = 0;
    var hi = arr.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if arr[mid].id < id { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo < arr.len && arr[lo].id == id { return arr[lo].gen; }
    return 0;
}

fn bce_bf_invalidate() {
    g_bf_graph_valid = false;
    g_bf_last_src = -1;
    g_bf_d0_fwd_valid = false;
    g_bf_d0_rev_valid = false;
    g_bf_d0_has_neg = false;
}

fn bce_gen_set(arr: BceGen[>..<]&, id: i32, gen: i32) {
    if g_bce_lelen_pool.len > 0 { bce_bf_invalidate(); }
    var lo: i64 = 0;
    var hi = arr.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if arr[mid].id < id { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo < arr.len && arr[lo].id == id {
        arr[lo].gen = gen;
        return;
    }
    arr.push(BceGen { id: id, gen: gen });
    var k = arr.len - 1;
    while k > lo {
        arr[k] = arr[k - 1];
        k -= 1;
    }
    arr[lo] = BceGen { id: id, gen: gen };
}

fn bce_lest_has(arr: const i32[:], id: i32) -> bool {
    var lo: i64 = 0;
    var hi = arr.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if arr[mid] < id { lo = mid + 1; }
        else { hi = mid; }
    }
    return lo < arr.len && arr[lo] == id;
}

fn bce_lest_remove(id: i32) {
    var lo: i64 = 0;
    var hi = g_bf_lest.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if g_bf_lest[mid] < id { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo < g_bf_lest.len && g_bf_lest[lo] == id {
        var k = lo;
        while k + 1 < g_bf_lest.len {
            g_bf_lest[k] = g_bf_lest[k + 1];
            k += 1;
        }
        g_bf_lest.pop();
        bce_bf_invalidate();
    }
}

fn bce_lest_insert(id: i32) {
    var lo: i64 = 0;
    var hi = g_bf_lest.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if g_bf_lest[mid] < id { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo < g_bf_lest.len && g_bf_lest[lo] == id { return; }
    g_bf_lest.push(id);
    var k = g_bf_lest.len - 1;
    while k > lo {
        g_bf_lest[k] = g_bf_lest[k - 1];
        k -= 1;
    }
    g_bf_lest[lo] = id;
    bce_bf_invalidate();
}

fn bce_bf_hash_raw(b: BceBase) -> u64 {
    let k: u64 = ((b.kind as u64) << 56) ^ (((b.id as u32) as u64) << 24) ^ (b.gen as u32);
    let h = k * 0x9E3779B97F4A7C15;
    return h ^ (h >> 30);
}

fn bce_fact_hash(l: BceBase, r: BceBase) -> u64 {
    let h = (bce_bf_hash_raw(l) * 0x9E3779B97F4A7C15) ^ bce_bf_hash_raw(r);
    return (h ^ (h >> 27)) & BF_FHT_MASK;
}

fn bce_pgen_reset_map() {
    g_bf_pgen_epoch += 1;
    if g_bf_pgen_epoch == 0 {
        var i: i64 = 0;
        while i < g_bf_pgen_ep.len { g_bf_pgen_ep[i] = 0; i += 1; }
        g_bf_pgen_epoch = 1;
    }
}

fn bce_pgen_get(pid: i32) -> i32 {
    let pi = pid as i64;
    if pi >= 0 && pi < g_bf_pgen_ep.len && g_bf_pgen_ep[pi] == g_bf_pgen_epoch {
        return g_bf_pgen[g_bf_pgen_pos[pi] as i64].gen;
    }
    return 0;
}

fn bce_pgen_set(pid: i32, gen: i32) {
    if g_bce_indexarr_list.len > 0 || g_bce_lelen_pool.len > 0 { bce_bf_invalidate(); }
    let pi = pid as i64;
    if pi >= g_bf_pgen_ep.len {
        let need = if g_bce_places.len > pi + 1 { g_bce_places.len } else { pi + 1 };
        while g_bf_pgen_ep.len < need {
            g_bf_pgen_ep.push(0);
            g_bf_pgen_pos.push(0);
        }
    }
    if g_bf_pgen_ep[pi] == g_bf_pgen_epoch {
        g_bf_pgen[g_bf_pgen_pos[pi] as i64].gen = gen;
        return;
    }
    g_bf_pgen_ep[pi] = g_bf_pgen_epoch;
    g_bf_pgen_pos[pi] = g_bf_pgen.len as i32;
    g_bf_pgen.push(BceGen { id: pid, gen: gen });
}

fn bce_pgen_reindex() {
    bce_pgen_reset_map();
    if g_bf_pgen_ep.len < g_bce_places.len {
        while g_bf_pgen_ep.len < g_bce_places.len {
            g_bf_pgen_ep.push(0);
            g_bf_pgen_pos.push(0);
        }
    }
    var i: i64 = 0;
    while i < g_bf_pgen.len {
        let pi = g_bf_pgen[i].id as i64;
        while g_bf_pgen_ep.len <= pi {
            g_bf_pgen_ep.push(0);
            g_bf_pgen_pos.push(0);
        }
        g_bf_pgen_ep[pi] = g_bf_pgen_epoch;
        g_bf_pgen_pos[pi] = i as i32;
        i += 1;
    }
}

fn bce_pgen_max_into(a: const BceGen[:], b: const BceGen[:]) {
    bce_bf_invalidate();
    g_bf_pgen.clear();
    g_bf_pgen.append(a);
    bce_pgen_reindex();
    var i: i64 = 0;
    while i < b.len {
        let g = b[i];
        let pi = g.id as i64;
        while g_bf_pgen_ep.len <= pi {
            g_bf_pgen_ep.push(0);
            g_bf_pgen_pos.push(0);
        }
        if g_bf_pgen_ep[pi] == g_bf_pgen_epoch {
            let pos = g_bf_pgen_pos[pi] as i64;
            if g.gen > g_bf_pgen[pos].gen { g_bf_pgen[pos].gen = g.gen; }
        } else {
            g_bf_pgen_ep[pi] = g_bf_pgen_epoch;
            g_bf_pgen_pos[pi] = g_bf_pgen.len as i32;
            g_bf_pgen.push(g);
        }
        i += 1;
    }
}

fn bce_fht_reset() {
    g_bf_fht_dirty = false;
    g_bf_fht_epoch += 1;
    if g_bf_fht_epoch == 0 {
        var i: i64 = 0;
        while i < BF_FHT_SIZE { g_bf_fht_ep[i] = 0; i += 1; }
        g_bf_fht_epoch = 1;
    }
}

fn bce_mht_reset() {
    g_bf_mht_dirty = false;
    g_bf_mht_epoch += 1;
    if g_bf_mht_epoch == 0 {
        var i: i64 = 0;
        while i < BF_MHT_SIZE { g_bf_mht_ep[i] = 0; i += 1; }
        g_bf_mht_epoch = 1;
    }
}

fn bce_fht_insert_new(idx: i32) {
    let f = g_bf_facts[idx as i64];
    var slot = bce_fact_hash(f.l, f.r);
    var probes: i64 = 0;
    while probes < BF_FHT_SIZE {
        let si = slot as i64;
        if g_bf_fht_ep[si] != g_bf_fht_epoch {
            g_bf_fht_ep[si] = g_bf_fht_epoch;
            g_bf_fht_idx[si] = idx;
            return;
        }
        slot = (slot + 1) & BF_FHT_MASK;
        probes += 1;
    }
}

fn bce_fht_ensure() {
    if !g_bf_fht_dirty { return; }
    bce_fht_reset();
    var i: i64 = 0;
    while i < g_bf_facts.len {
        bce_fht_insert_new(i as i32);
        i += 1;
    }
}

fn bce_fht_find(l: BceBase, r: BceBase) -> i64 {
    let n = g_bf_facts.len;
    if n == 0 { return -1; }
    if g_bf_fht_dirty {
        if n <= 6 || g_bf_fht_scans < 1 {
            g_bf_fht_scans += 1;
            var i: i64 = 0;
            while i < n {
                let f = g_bf_facts[i];
                if bce_base_eq(f.l, l) && bce_base_eq(f.r, r) { return i; }
                i += 1;
            }
            return -1;
        }
        bce_fht_ensure();
    }
    var slot = bce_fact_hash(l, r);
    var probes: i64 = 0;
    while probes < BF_FHT_SIZE {
        let si = slot as i64;
        if g_bf_fht_ep[si] != g_bf_fht_epoch { return -1; }
        let idx = g_bf_fht_idx[si] as i64;
        let f = g_bf_facts[idx];
        if bce_base_eq(f.l, l) && bce_base_eq(f.r, r) { return idx; }
        slot = (slot + 1) & BF_FHT_MASK;
        probes += 1;
    }
    return -1;
}

fn bce_mht_add(b: BceBase) {
    var slot = bce_bf_hash_raw(b) & BF_MHT_MASK;
    var probes: i64 = 0;
    while probes < BF_MHT_SIZE {
        let si = slot as i64;
        if g_bf_mht_ep[si] != g_bf_mht_epoch {
            g_bf_mht_ep[si] = g_bf_mht_epoch;
            g_bf_mht_base[si] = b;
            return;
        }
        if bce_base_eq(g_bf_mht_base[si], b) { return; }
        slot = (slot + 1) & BF_MHT_MASK;
        probes += 1;
    }
}

fn bce_mht_ensure() {
    if !g_bf_mht_dirty { return; }
    bce_mht_reset();
    var i: i64 = 0;
    while i < g_bf_facts.len {
        let f = g_bf_facts[i];
        bce_mht_add(f.l);
        bce_mht_add(f.r);
        i += 1;
    }
}

fn bce_flow_clear() {
    g_bf_facts.clear();
    g_bf_vgen.clear();
    g_bf_pgen.clear();
    g_bf_fgen.clear();
    g_bf_lins.clear();
    g_bf_sums.clear();
    g_bf_lest.clear();
    bce_pgen_reset_map();
    bce_fht_reset();
    bce_mht_reset();
    g_bf_fht_scans = 0;
    g_bf_mht_scans = 0;
    bce_bf_invalidate();
}

fn bce_flow_push() -> BceFlowSnap {
    let s = BceFlowSnap {
        f_off:  g_bfs_facts.len,
        f_len:  g_bf_facts.len,
        vg_off: g_bfs_vgen.len,
        vg_len: g_bf_vgen.len,
        pg_off: g_bfs_pgen.len,
        pg_len: g_bf_pgen.len,
        fg_off: g_bfs_fgen.len,
        fg_len: g_bf_fgen.len,
        l_off:  g_bfs_lins.len,
        l_len:  g_bf_lins.len,
        s_off:  g_bfs_sums.len,
        s_len:  g_bf_sums.len,
        le_off: g_bfs_lest.len,
        le_len: g_bf_lest.len,
    };
    g_bfs_facts.append(g_bf_facts[..]);
    g_bfs_vgen.append(g_bf_vgen[..]);
    g_bfs_pgen.append(g_bf_pgen[..]);
    g_bfs_fgen.append(g_bf_fgen[..]);
    g_bfs_lins.append(g_bf_lins[..]);
    g_bfs_sums.append(g_bf_sums[..]);
    g_bfs_lest.append(g_bf_lest[..]);
    return s;
}

fn bce_flow_load(s: BceFlowSnap) {
    g_bf_facts.clear();
    g_bf_vgen.clear();
    g_bf_pgen.clear();
    g_bf_fgen.clear();
    g_bf_lins.clear();
    g_bf_sums.clear();
    g_bf_lest.clear();
    g_bf_facts.append(g_bfs_facts[s.f_off..(s.f_off + s.f_len)]);
    g_bf_vgen.append(g_bfs_vgen[s.vg_off..(s.vg_off + s.vg_len)]);
    g_bf_pgen.append(g_bfs_pgen[s.pg_off..(s.pg_off + s.pg_len)]);
    g_bf_fgen.append(g_bfs_fgen[s.fg_off..(s.fg_off + s.fg_len)]);
    g_bf_lins.append(g_bfs_lins[s.l_off..(s.l_off + s.l_len)]);
    g_bf_sums.append(g_bfs_sums[s.s_off..(s.s_off + s.s_len)]);
    g_bf_lest.append(g_bfs_lest[s.le_off..(s.le_off + s.le_len)]);
    bce_pgen_reindex();
    g_bf_fht_dirty = true;
    g_bf_fht_scans = 0;
    g_bf_mht_dirty = true;
    g_bf_mht_scans = 0;
    bce_bf_invalidate();
}

fn bce_flow_pop(s: BceFlowSnap) {
    if g_bfs_facts.len > s.f_off { g_bfs_facts.pop_n(g_bfs_facts.len - s.f_off); }
    if g_bfs_vgen.len > s.vg_off { g_bfs_vgen.pop_n(g_bfs_vgen.len - s.vg_off); }
    if g_bfs_pgen.len > s.pg_off { g_bfs_pgen.pop_n(g_bfs_pgen.len - s.pg_off); }
    if g_bfs_fgen.len > s.fg_off { g_bfs_fgen.pop_n(g_bfs_fgen.len - s.fg_off); }
    if g_bfs_lins.len > s.l_off { g_bfs_lins.pop_n(g_bfs_lins.len - s.l_off); }
    if g_bfs_sums.len > s.s_off { g_bfs_sums.pop_n(g_bfs_sums.len - s.s_off); }
    if g_bfs_lest.len > s.le_off { g_bfs_lest.pop_n(g_bfs_lest.len - s.le_off); }
}

fn bce_flow_restore_pop(s: BceFlowSnap) {
    bce_flow_load(s);
    bce_flow_pop(s);
}

fn bce_brk_enter(is_loop: bool) {
    let s = BceFlowSnap {
        f_off:  g_bf_brk_facts.len,
        f_len:  0,
        vg_off: g_bf_brk_vgen.len,
        vg_len: 0,
        pg_off: g_bf_brk_pgen.len,
        pg_len: 0,
        fg_off: g_bf_brk_fgen.len,
        fg_len: 0,
        l_off:  g_bf_brk_lins.len,
        l_len:  0,
        le_off: g_bf_brk_lest.len,
        le_len: 0,
    };
    g_bf_brk_stack.push(BceLoopBrk { is_loop: is_loop, has_brk: false, defer_base: g_bf_defers.len, snap: s });
}

fn bce_brk_pop_pool(s: BceFlowSnap) {
    if g_bf_brk_facts.len > s.f_off { g_bf_brk_facts.pop_n(g_bf_brk_facts.len - s.f_off); }
    if g_bf_brk_vgen.len > s.vg_off { g_bf_brk_vgen.pop_n(g_bf_brk_vgen.len - s.vg_off); }
    if g_bf_brk_pgen.len > s.pg_off { g_bf_brk_pgen.pop_n(g_bf_brk_pgen.len - s.pg_off); }
    if g_bf_brk_fgen.len > s.fg_off { g_bf_brk_fgen.pop_n(g_bf_brk_fgen.len - s.fg_off); }
    if g_bf_brk_lins.len > s.l_off { g_bf_brk_lins.pop_n(g_bf_brk_lins.len - s.l_off); }
    if g_bf_brk_lest.len > s.le_off { g_bf_brk_lest.pop_n(g_bf_brk_lest.len - s.le_off); }
}

fn bce_brk_save_top() {
    let top_i = g_bf_brk_stack.len - 1;
    var s = g_bf_brk_stack[top_i].snap;
    bce_brk_pop_pool(s);
    s.f_len = g_bf_facts.len;
    s.vg_len = g_bf_vgen.len;
    s.pg_len = g_bf_pgen.len;
    s.fg_len = g_bf_fgen.len;
    s.l_len = g_bf_lins.len;
    s.le_len = g_bf_lest.len;
    g_bf_brk_facts.append(g_bf_facts[..]);
    g_bf_brk_vgen.append(g_bf_vgen[..]);
    g_bf_brk_pgen.append(g_bf_pgen[..]);
    g_bf_brk_fgen.append(g_bf_fgen[..]);
    g_bf_brk_lins.append(g_bf_lins[..]);
    g_bf_brk_lest.append(g_bf_lest[..]);
    g_bf_brk_stack[top_i].snap = s;
    g_bf_brk_stack[top_i].has_brk = true;
}

fn bce_brk_load_pool(s: BceFlowSnap) {
    g_bf_facts.clear();
    g_bf_vgen.clear();
    g_bf_pgen.clear();
    g_bf_fgen.clear();
    g_bf_lins.clear();
    g_bf_lest.clear();
    g_bf_facts.append(g_bf_brk_facts[s.f_off..(s.f_off + s.f_len)]);
    g_bf_vgen.append(g_bf_brk_vgen[s.vg_off..(s.vg_off + s.vg_len)]);
    g_bf_pgen.append(g_bf_brk_pgen[s.pg_off..(s.pg_off + s.pg_len)]);
    g_bf_fgen.append(g_bf_brk_fgen[s.fg_off..(s.fg_off + s.fg_len)]);
    g_bf_lins.append(g_bf_brk_lins[s.l_off..(s.l_off + s.l_len)]);
    g_bf_lest.append(g_bf_brk_lest[s.le_off..(s.le_off + s.le_len)]);
    bce_pgen_reindex();
    g_bf_fht_dirty = true;
    g_bf_fht_scans = 0;
    g_bf_mht_dirty = true;
    g_bf_mht_scans = 0;
    bce_bf_invalidate();
}

fn bce_brk_record() {
    if g_bf_brk_stack.len == 0 { return; }
    let top_i = g_bf_brk_stack.len - 1;
    if !g_bf_brk_stack[top_i].is_loop { return; }
    let dbase = g_bf_brk_stack[top_i].defer_base;
    let has_defers = g_bf_defers.len > dbase;
    let pre_d = if has_defers { bce_flow_push() } else { BceFlowSnap {} };
    if has_defers {
        var di = g_bf_defers.len - 1;
        while di >= dbase {
            bce_strip_kills(g_ast_nodes[g_bf_defers[di] as i64].a);
            di -= 1;
        }
    }
    if !g_bf_brk_stack[top_i].has_brk {
        bce_brk_save_top();
        if has_defers { bce_flow_restore_pop(pre_d); }
        return;
    }
    let cur = bce_flow_push();
    bce_brk_load_pool(g_bf_brk_stack[top_i].snap);
    let acc = bce_flow_push();
    bce_flow_load(cur);
    bce_meet_with_cur(acc, false, BcePhi {});
    bce_brk_save_top();
    bce_flow_pop(acc);
    bce_flow_restore_pop(cur);
    if has_defers { bce_flow_restore_pop(pre_d); }
}

fn bce_brk_leave_nonloop() {
    if g_bf_brk_stack.len > 0 { g_bf_brk_stack.pop(); }
}

fn bce_brk_leave(exitf: BceFlowSnap) {
    let brk = g_bf_brk_stack[g_bf_brk_stack.len - 1];
    g_bf_brk_stack.pop();
    if brk.has_brk {
        bce_brk_load_pool(brk.snap);
        bce_brk_pop_pool(brk.snap);
        bce_flow_pop(exitf);
    } else {
        bce_brk_pop_pool(brk.snap);
        bce_flow_restore_pop(exitf);
    }
}

fn bce_tmp_base() -> BceBase {
    let id = g_bce_nexttmp;
    g_bce_nexttmp += 1;
    g_bce_tmpival_has.push(0);
    g_bce_tmpival_lo.push(0);
    g_bce_tmpival_hi.push(0);
    g_bce_tmplen_pid.push(-1);
    g_bce_tmplen_slack.push(0);
    return BceBase { kind: BK_TMP, id: id, gen: 0 };
}

fn bce_var_base(vid: u32) -> BceBase {
    let id = vid as i32;
    return BceBase { kind: BK_VAR, id: id, gen: bce_gen_get(g_bf_vgen[..], id) };
}

fn bce_len_base(pid: i32) -> BceBase {
    return BceBase { kind: BK_LEN, id: pid, gen: bce_pgen_get(pid) };
}

fn bce_add_fact_b(l: BceBase, r: BceBase, c_in: i64) {
    if bce_base_eq(l, r) { return; }
    if c_in >= BCE_CCAP { return; }
    let c = if c_in < -BCE_CCAP { -BCE_CCAP } else { c_in };
    let hit = bce_fht_find(l, r);
    if hit >= 0 {
        if c < g_bf_facts[hit].c {
            g_bf_facts[hit].c = c;
            bce_bf_invalidate();
        }
        return;
    }
    bce_bf_invalidate();
    if g_bf_facts.len >= BCE_MAXFACTS {
        var k: i64 = 0;
        while k + 1 < g_bf_facts.len {
            g_bf_facts[k] = g_bf_facts[k + 1];
            k += 1;
        }
        g_bf_facts[g_bf_facts.len - 1] = BceFact { l: l, r: r, c: c };
        g_bf_fht_dirty = true;
        g_bf_fht_scans = 0;
        g_bf_mht_dirty = true;
        g_bf_mht_scans = 0;
        return;
    }
    let idx = g_bf_facts.len as i32;
    g_bf_facts.push(BceFact { l: l, r: r, c: c });
    if !g_bf_fht_dirty { bce_fht_insert_new(idx); }
    if !g_bf_mht_dirty {
        bce_mht_add(l);
        bce_mht_add(r);
    }
}

fn bce_mentioned(b: BceBase) -> bool {
    let n = g_bf_facts.len;
    if n == 0 { return false; }
    if g_bf_mht_dirty {
        if n <= 6 || g_bf_mht_scans < 1 {
            g_bf_mht_scans += 1;
            var i: i64 = 0;
            while i < n {
                let f = g_bf_facts[i];
                if bce_base_eq(f.l, b) || bce_base_eq(f.r, b) { return true; }
                i += 1;
            }
            return false;
        }
        bce_mht_ensure();
    }
    var slot = bce_bf_hash_raw(b) & BF_MHT_MASK;
    var probes: i64 = 0;
    while probes < BF_MHT_SIZE {
        let si = slot as i64;
        if g_bf_mht_ep[si] != g_bf_mht_epoch { return false; }
        if bce_base_eq(g_bf_mht_base[si], b) { return true; }
        slot = (slot + 1) & BF_MHT_MASK;
        probes += 1;
    }
    return false;
}

// ============================================================================
// Epoch-Stamped Per-Spec Helpers & Global Candidate Helpers
// ============================================================================

fn bce_vf_has(vid: u32, bit: u32) -> bool {
    if vid == NO_ID || vid >= g_bce_vf_ep.len { return false; }
    let vi = vid as i64;
    return g_bce_vf_ep[vi] == g_bce_spec_ep && (g_bce_vf_bits[vi] & bit) != 0;
}

fn bce_vf_set(vid: u32, bit: u32) -> bool {
    if vid == NO_ID || vid >= g_bce_vf_ep.len { return false; }
    let vi = vid as i64;
    if g_bce_vf_ep[vi] != g_bce_spec_ep {
        g_bce_vf_ep[vi] = g_bce_spec_ep;
        g_bce_vf_bits[vi] = bit;
        if (bit & (BVF_GE0 | BVF_LELEN)) != 0 { bce_bf_invalidate(); }
        return true;
    }
    let had = (g_bce_vf_bits[vi] & bit) != 0;
    if !had {
        g_bce_vf_bits[vi] = g_bce_vf_bits[vi] | bit;
        if (bit & (BVF_GE0 | BVF_LELEN)) != 0 { bce_bf_invalidate(); }
    }
    return !had;
}

fn bce_vf_clear_bit(vid: u32, bit: u32) {
    if vid == NO_ID || vid >= g_bce_vf_ep.len { return; }
    let vi = vid as i64;
    if g_bce_vf_ep[vi] == g_bce_spec_ep {
        g_bce_vf_bits[vi] = g_bce_vf_bits[vi] & (~bit);
        if (bit & (BVF_GE0 | BVF_LELEN)) != 0 { bce_bf_invalidate(); }
    }
}

fn bce_is_addrof(vid: u32) -> bool {
    return bce_vf_has(vid, BVF_ADDROF);
}

fn bce_mark_addrof_var(vid: u32) {
    if bce_vf_set(vid, BVF_ADDROF) { g_bce_addrof_list.push(vid); }
}

fn bce_note_var(vid: u32) {
    if !bce_int_base_var(vid) { return; }
    if bce_vf_set(vid, BVF_INTVARS) { g_bce_intvars_list.push(vid); }
}

fn bce_note_own(vid: u32) {
    let _ = bce_vf_set(vid, BVF_OWNVARS);
}

fn bce_is_own(vid: u32) -> bool {
    return bce_vf_has(vid, BVF_OWNVARS);
}

fn bce_is_own_class(vid: u32) -> bool {
    return bce_vf_has(vid, BVF_OWNCLS);
}

fn bce_is_fresh(vid: u32) -> bool {
    if !g_bce_fresh_active || vid == NO_ID || vid >= g_bce_fresh_mark.len { return false; }
    return g_bce_fresh_mark[vid as i64] == g_bce_fresh_cur_ep;
}

fn bce_is_rebound(pid: i32) -> bool {
    if pid < 0 || pid >= g_bce_rebound_ep.len { return false; }
    return g_bce_rebound_ep[pid as i64] == g_bce_rebound_tag && g_bce_rebound_tag != 0;
}

fn bce_global_cand(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_bce_gge0.len { return false; }
    return g_bce_gge0[vid as i64] == 1;
}

fn bce_ge0(vid: u32) -> bool {
    if bce_vf_has(vid, BVF_GE0) { return true; }
    if g_bce_seedglobals && bce_global_cand(vid) {
        if g_bce_gdep_on && vid < g_bce_gdep_seen.len && g_bce_gdep_seen[vid as i64] != g_bce_gdep_ep {
            g_bce_gdep_seen[vid as i64] = g_bce_gdep_ep;
            g_bce_gdep_pool.push(vid);
        }
        return true;
    }
    return false;
}

fn bce_reach(vid: u32) -> bool {
    if vid == NO_ID || vid >= g_tc_vars.len { return false; }
    let fl = g_tc_vars[vid as i64].flags;
    return (fl & (VF_ISGLOBAL | VF_CAPTURED)) != 0 || bce_is_addrof(vid);
}

fn bce_cand_of(vid: u32) -> i32 {
    if vid == NO_ID || vid >= g_bce_vf_ep.len { return -1; }
    if bce_vf_has(vid, BVF_CAND) {
        return g_bce_cand_idx[vid as i64];
    }
    if !g_bce_seedglobals || !bce_global_cand(vid) { return -1; }
    let cid = g_bce_cands.len as i32;
    let le_off = g_bce_cand_le.len as u32;
    g_bce_cands.push(BceCand {
        vid:      vid,
        ge0:      true,
        wrapfree: true,
        setdec:   true,
        setinc:   true,
        declseen: true,
        le_off:   le_off,
        le_len:   0,
    });
    g_bce_cand_idx[vid as i64] = cid;
    let _ = bce_vf_set(vid, BVF_CAND);
    return cid;
}

fn bce_lelen_holds(vb: BceBase, vid: u32, pid: i32) -> bool {
    if !bce_is_rebound(pid) { return true; }
    return bce_base_eq(vb, bce_var_base(vid)) && bce_lest_has(g_bf_lest[..], vid as i32);
}

fn bce_index_bound_of(b: BceBase) -> i32, i64 {
    if b.kind == BK_TMP {
        if b.id >= 0 && b.id < g_bce_tmplen_pid.len {
            return g_bce_tmplen_pid[b.id as i64], g_bce_tmplen_slack[b.id as i64];
        }
        return -1, 0;
    }
    if b.kind != BK_VAR { return -1, 0; }
    let vid = b.id as u32;
    if vid >= g_tc_vars.len { return -1, 0; }
    let t = g_tc_vars[vid as i64].type_id;
    if !bce_is_index_t(t) { return -1, 0; }
    let arr = bce_ix_arr(t);
    if arr == NO_ID || arr >= g_bce_ixpid.len { return -1, 0; }
    let pid = g_bce_ixpid[arr as i64];
    let slack: i64 = if bce_ix_upto(t) { 0 } else { -1 };
    return pid, slack;
}

fn bce_index_type_term(tid: u32) -> BceTerm {
    if g_bce_mode == BM_KILLS || !bce_is_index_t(tid) { return BceTerm {}; }
    let arr = bce_ix_arr(tid);
    if arr == NO_ID || arr >= g_bce_ixpid.len { return BceTerm {}; }
    let pid = g_bce_ixpid[arr as i64];
    if pid < 0 { return BceTerm {}; }
    let m = bce_tmp_base();
    let st = g_ast_types[tid as i64].storage;
    var hi = BCE_LENMAX;
    if st != IS_U64 {
        let _, rhi = bce_int_range(st);
        if rhi < hi { hi = rhi; }
    }
    g_bce_tmpival_has[m.id as i64] = 1;
    g_bce_tmpival_lo[m.id as i64] = 0;
    g_bce_tmpival_hi[m.id as i64] = hi;
    g_bce_tmplen_pid[m.id as i64] = pid;
    g_bce_tmplen_slack[m.id as i64] = if bce_ix_upto(tid) { 0 } else { -1 };
    return BceTerm { ok: true, b: m, off: 0 };
}

// ============================================================================
// Bellman-Ford Shortest-Path Engine (O(1) Node Lookup, Zero Allocations)
// ============================================================================

fn bce_bf_hash(b: BceBase) -> u64 {
    return bce_bf_hash_raw(b) & BF_HT_MASK;
}

fn bce_bf_add_node(b: BceBase) -> i32 {
    if b.kind == BK_ZERO && g_bf_nodes.len > 0 { return 0; }
    if g_bf_nodes.len < 700 {
        var slot = bce_bf_hash(b);
        var probes: i64 = 0;
        while probes < BF_HT_SIZE {
            let si = slot as i64;
            if g_bf_ht_ep[si] != g_bf_ht_epoch {
                let idx = g_bf_nodes.len as i32;
                g_bf_nodes.push(b);
                g_bf_ht_ep[si] = g_bf_ht_epoch;
                g_bf_ht_base[si] = b;
                g_bf_ht_idx[si] = idx;
                return idx;
            }
            if bce_base_eq(g_bf_ht_base[si], b) {
                return g_bf_ht_idx[si];
            }
            slot = (slot + 1) & BF_HT_MASK;
            probes += 1;
        }
    }
    var i: i64 = 0;
    while i < g_bf_nodes.len {
        if bce_base_eq(g_bf_nodes[i], b) { return i as i32; }
        i += 1;
    }
    let idx = g_bf_nodes.len as i32;
    g_bf_nodes.push(b);
    return idx;
}

fn bce_bf_find_node(b: BceBase) -> i32 {
    if b.kind == BK_ZERO && g_bf_nodes.len > 0 { return 0; }
    if g_bf_nodes.len < 700 {
        var slot = bce_bf_hash(b);
        var probes: i64 = 0;
        while probes < BF_HT_SIZE {
            let si = slot as i64;
            if g_bf_ht_ep[si] != g_bf_ht_epoch { return -1; }
            if bce_base_eq(g_bf_ht_base[si], b) { return g_bf_ht_idx[si]; }
            slot = (slot + 1) & BF_HT_MASK;
            probes += 1;
        }
    }
    var i: i64 = 0;
    while i < g_bf_nodes.len {
        if bce_base_eq(g_bf_nodes[i], b) { return i as i32; }
        i += 1;
    }
    return -1;
}

// Build constraint graph (nodes, edges, and requested adjacency lists) ONCE
// from current `g_bf_facts` plus `l` and `to`. Returns node index of `l`.
fn bce_bf_build_graph(l: BceBase, to: const BceBase[:], build_fwd: bool, build_rev: bool) -> i32 {
    g_bf_graph_valid = false;
    g_bf_last_src = -1;
    g_bf_d0_fwd_valid = false;
    g_bf_d0_rev_valid = false;
    g_bf_d0_has_neg = false;
    g_bf_nodes.clear();
    g_bf_edges.clear();
    g_bf_ht_epoch += 1;
    if g_bf_ht_epoch == 0 {
        var z: i64 = 0;
        while z < BF_HT_SIZE { g_bf_ht_ep[z] = 0; z += 1; }
        g_bf_ht_epoch = 1;
    }
    let _ = bce_bf_add_node(bce_zero());
    let l_idx = bce_bf_add_node(l);
    var ti: i64 = 0;
    while ti < to.len {
        let _ = bce_bf_add_node(to[ti]);
        ti += 1;
    }
    var fi: i64 = 0;
    while fi < g_bf_facts.len {
        let f = g_bf_facts[fi];
        let li = bce_bf_add_node(f.l);
        let ri = bce_bf_add_node(f.r);
        g_bf_edges.push(BceEdge { a: li, b: ri, w: f.c });
        fi += 1;
    }
    // Length bases of index and bound types' arrays
    if g_bce_indexarr_list.len > 0 {
        var ni: i64 = 0;
        while ni < g_bf_nodes.len {
            let pid, _ = bce_index_bound_of(g_bf_nodes[ni]);
            if pid >= 0 { let _ = bce_bf_add_node(bce_len_base(pid)); }
            ni += 1;
        }
    }
    // Length bases contributed by granted v <= len(P) + c invariants
    if g_bce_lelen_pool.len > 0 {
        var ni: i64 = 0;
        while ni < g_bf_nodes.len {
            let nb = g_bf_nodes[ni];
            if nb.kind == BK_VAR {
                let vid = nb.id as u32;
                if bce_vf_has(vid, BVF_LELEN) {
                    let loff = g_bce_lelen_off[vid as i64];
                    let llen = g_bce_lelen_len[vid as i64];
                    var k: u32 = 0;
                    while k < llen {
                        let po = g_bce_lelen_pool[(loff + k) as i64];
                        if bce_lelen_holds(nb, vid, po.pid) {
                            let _ = bce_bf_add_node(bce_len_base(po.pid));
                        }
                        k += 1;
                    }
                }
            }
            ni += 1;
        }
    }
    // Axiom edges
    let ncnt = g_bf_nodes.len;
    var ni: i64 = 0;
    while ni < ncnt {
        let b = g_bf_nodes[ni];
        let bi = ni as i32;
        if b.kind == BK_LEN {
            g_bf_edges.push(BceEdge { a: 0, b: bi, w: 0 });
            let cap = g_bce_places[b.id as i64].cap;
            let hi = if cap >= 0 && cap < BCE_LENMAX { cap } else { BCE_LENMAX };
            g_bf_edges.push(BceEdge { a: bi, b: 0, w: hi });
        } else if b.kind == BK_TMP {
            if b.id >= 0 && b.id < g_bce_tmpival_has.len && g_bce_tmpival_has[b.id as i64] != 0 {
                g_bf_edges.push(BceEdge { a: 0, b: bi, w: bce_sat_sub(0, g_bce_tmpival_lo[b.id as i64]) });
                g_bf_edges.push(BceEdge { a: bi, b: 0, w: g_bce_tmpival_hi[b.id as i64] });
            }
        } else if b.kind == BK_VAR {
            let vid = b.id as u32;
            let t = g_tc_vars[vid as i64].type_id;
            if t != NO_ID && g_ast_types[t as i64].kind == TY_INT && bce_int_bits(g_ast_types[t as i64].storage) < 64 {
                let lo, hi = bce_int_range(g_ast_types[t as i64].storage);
                g_bf_edges.push(BceEdge { a: 0, b: bi, w: -lo });
                g_bf_edges.push(BceEdge { a: bi, b: 0, w: hi });
            }
            if bce_ge0(vid) { g_bf_edges.push(BceEdge { a: 0, b: bi, w: 0 }); }
            if bce_is_index_t(t) { g_bf_edges.push(BceEdge { a: 0, b: bi, w: 0 }); }
            if bce_vf_has(vid, BVF_LELEN) {
                let loff = g_bce_lelen_off[vid as i64];
                let llen = g_bce_lelen_len[vid as i64];
                var k: u32 = 0;
                while k < llen {
                    let po = g_bce_lelen_pool[(loff + k) as i64];
                    if bce_lelen_holds(b, vid, po.pid) {
                        let li = bce_bf_find_node(bce_len_base(po.pid));
                        if li >= 0 { g_bf_edges.push(BceEdge { a: bi, b: li, w: po.c }); }
                    }
                    k += 1;
                }
            }
        } else if b.kind == BK_FIELD {
            let fe = g_bce_fields[b.id as i64];
            if fe.type_id != NO_ID && bce_int_bits(g_ast_types[fe.type_id as i64].storage) < 64 {
                let lo, hi = bce_int_range(g_ast_types[fe.type_id as i64].storage);
                g_bf_edges.push(BceEdge { a: 0, b: bi, w: -lo });
                g_bf_edges.push(BceEdge { a: bi, b: 0, w: hi });
            }
            if g_bce_mode == BM_JUDGE && b.id < g_bce_fieldinvs.len && g_bce_fieldinvs[b.id as i64].has {
                let finv = g_bce_fieldinvs[b.id as i64];
                if finv.ge0 { g_bf_edges.push(BceEdge { a: 0, b: bi, w: 0 }); }
                if finv.has_ub { g_bf_edges.push(BceEdge { a: bi, b: 0, w: finv.ub }); }
            }
        }
        ni += 1;
    }
    if g_bce_indexarr_list.len > 0 {
        ni = 0;
        while ni < ncnt {
            let pid, slack = bce_index_bound_of(g_bf_nodes[ni]);
            if pid >= 0 {
                let li = bce_bf_find_node(bce_len_base(pid));
                if li >= 0 { g_bf_edges.push(BceEdge { a: ni as i32, b: li, w: slack }); }
            }
            ni += 1;
        }
    }
    let ecnt = g_bf_edges.len;
    if build_fwd {
        g_bf_fwd_head.clear();
        g_bf_fwd_head.resize(ncnt, -1);
        g_bf_fwd_edges.clear();
        var ei: i64 = 0;
        while ei < ecnt {
            let e = g_bf_edges[ei];
            let a = e.a as i64;
            g_bf_fwd_edges.push(BceAdjEdge { to: e.b, next: g_bf_fwd_head[a], w: e.w });
            g_bf_fwd_head[a] = ei as i32;
            ei += 1;
        }
    }
    if build_rev {
        g_bf_rev_head.clear();
        g_bf_rev_head.resize(ncnt, -1);
        g_bf_rev_edges.clear();
        var ei: i64 = 0;
        while ei < ecnt {
            let e = g_bf_edges[ei];
            let b = e.b as i64;
            g_bf_rev_edges.push(BceAdjEdge { to: e.a, next: g_bf_rev_head[b], w: e.w });
            g_bf_rev_head[b] = ei as i32;
            ei += 1;
        }
    }
    return l_idx;
}

fn bce_bf_dist_get(idx: i32) -> i64 {
    if idx < 0 { return BCE_INF; }
    let c = g_bf_dcell[idx as i64];
    if c.dist_ep == g_bf_dist_epoch { return c.dist; }
    return BCE_INF;
}

fn bce_bf_step_fwd(cur_q: const i32[:], nxt_q: i32[>..<]&, dep: u32, iep: u32, skip_zero: bool) {
    nxt_q.clear();
    let qlen = cur_q.len;
    var qi: i64 = 0;
    while qi < qlen {
        let u = cur_q[qi] as i64;
        qi += 1;
        let du = g_bf_dcell[u].dist;
        var e = g_bf_fwd_head[u];
        while e >= 0 {
            let ae = g_bf_fwd_edges[e as i64];
            let v = ae.to as i64;
            let nd = bce_sat_add(du, ae.w);
            let vc = g_bf_dcell[v];
            if vc.dist_ep != dep || nd < vc.dist {
                var nvc = vc;
                nvc.dist_ep = dep;
                nvc.dist = nd;
                if !(skip_zero && v == 0) && nvc.inq_ep != iep {
                    nvc.inq_ep = iep;
                    nxt_q.push(ae.to);
                }
                g_bf_dcell[v] = nvc;
            }
            e = ae.next;
        }
    }
}

fn bce_bf_step_rev(cur_q: const i32[:], nxt_q: i32[>..<]&, dep: u32, iep: u32, skip_zero: bool) {
    nxt_q.clear();
    let qlen = cur_q.len;
    var qi: i64 = 0;
    while qi < qlen {
        let u = cur_q[qi] as i64;
        qi += 1;
        let du = g_bf_dcell[u].dist;
        var e = g_bf_rev_head[u];
        while e >= 0 {
            let ae = g_bf_rev_edges[e as i64];
            let v = ae.to as i64;
            let nd = bce_sat_add(du, ae.w);
            let vc = g_bf_dcell[v];
            if vc.dist_ep != dep || nd < vc.dist {
                var nvc = vc;
                nvc.dist_ep = dep;
                nvc.dist = nd;
                if !(skip_zero && v == 0) && nvc.inq_ep != iep {
                    nvc.inq_ep = iep;
                    nxt_q.push(ae.to);
                }
                g_bf_dcell[v] = nvc;
            }
            e = ae.next;
        }
    }
}

// Zero-copy ping-pong layered Bellman-Ford from `src_idx` on the already-built adjacency list.
// When `skip_zero` is true, node 0 (`BK_ZERO`, hub of all axiom bounds) is reached but never
// expanded; exact shortest paths through 0 are combined in O(1) via precomputed dist(0, *).
fn bce_bf_relax_from_ex(src_idx: i32, rev: bool, skip_zero: bool) {
    let ncnt = g_bf_nodes.len;
    if g_bf_dcell.len < ncnt { g_bf_dcell.resize(ncnt, BceDistCell {}); }
    g_bf_dist_epoch += 1;
    if g_bf_dist_epoch == 0 {
        var z: i64 = 0;
        while z < g_bf_dcell.len { g_bf_dcell[z].dist_ep = 0; z += 1; }
        g_bf_dist_epoch = 1;
    }
    let dep = g_bf_dist_epoch;
    let si = src_idx as i64;
    g_bf_dcell[si].dist_ep = dep;
    g_bf_dcell[si].dist = 0;
    if skip_zero && src_idx == 0 { return; }
    if !rev {
        if g_bf_fwd_head[si] < 0 { return; }
    } else {
        if g_bf_rev_head[si] < 0 { return; }
    }

    g_bf_q0.clear();
    g_bf_q0.push(src_idx);
    var from_q1 = false;
    var round: i64 = 0;
    if !rev {
        while round < ncnt {
            if (if from_q1 { g_bf_q1.len } else { g_bf_q0.len }) == 0 { break; }
            g_bf_inq_epoch += 1;
            if g_bf_inq_epoch == 0 {
                var z: i64 = 0;
                while z < g_bf_dcell.len { g_bf_dcell[z].inq_ep = 0; z += 1; }
                g_bf_inq_epoch = 1;
            }
            if from_q1 {
                bce_bf_step_fwd(g_bf_q1[..], g_bf_q0, dep, g_bf_inq_epoch, skip_zero);
            } else {
                bce_bf_step_fwd(g_bf_q0[..], g_bf_q1, dep, g_bf_inq_epoch, skip_zero);
            }
            from_q1 = !from_q1;
            round += 1;
        }
    } else {
        while round < ncnt {
            if (if from_q1 { g_bf_q1.len } else { g_bf_q0.len }) == 0 { break; }
            g_bf_inq_epoch += 1;
            if g_bf_inq_epoch == 0 {
                var z: i64 = 0;
                while z < g_bf_dcell.len { g_bf_dcell[z].inq_ep = 0; z += 1; }
                g_bf_inq_epoch = 1;
            }
            if from_q1 {
                bce_bf_step_rev(g_bf_q1[..], g_bf_q0, dep, g_bf_inq_epoch, skip_zero);
            } else {
                bce_bf_step_rev(g_bf_q0[..], g_bf_q1, dep, g_bf_inq_epoch, skip_zero);
            }
            from_q1 = !from_q1;
            round += 1;
        }
    }
}

fn bce_bf_relax_from(src_idx: i32, rev: bool) {
    bce_bf_relax_from_ex(src_idx, rev, false);
}

fn bce_bf_ensure_d0_fwd() {
    if g_bf_d0_fwd_valid { return; }
    bce_bf_relax_from_ex(0, false, false);
    g_bf_last_src = 0;
    g_bf_last_rev = false;
    g_bf_last_skip0 = false;
    if bce_bf_dist_get(0) < 0 { g_bf_d0_has_neg = true; }
    let ncnt = g_bf_nodes.len;
    g_bf_d0_fwd.clear();
    var i: i64 = 0;
    while i < ncnt {
        g_bf_d0_fwd.push(bce_bf_dist_get(i as i32));
        i += 1;
    }
    g_bf_d0_fwd_valid = true;
}

fn bce_bf_ensure_d0_rev() {
    if g_bf_d0_rev_valid { return; }
    bce_bf_relax_from_ex(0, true, false);
    g_bf_last_src = 0;
    g_bf_last_rev = true;
    g_bf_last_skip0 = false;
    if bce_bf_dist_get(0) < 0 { g_bf_d0_has_neg = true; }
    let ncnt = g_bf_nodes.len;
    g_bf_d0_rev.clear();
    var i: i64 = 0;
    while i < ncnt {
        g_bf_d0_rev.push(bce_bf_dist_get(i as i32));
        i += 1;
    }
    g_bf_d0_rev_valid = true;
}

fn bce_bf_ensure_base_graph() {
    if g_bf_graph_valid &&
       g_bf_graph_mode == g_bce_mode &&
       g_bf_graph_spec_ep == g_bce_spec_ep &&
       g_bf_graph_lelen_n == g_bce_lelen_pool.len &&
       g_bf_graph_ix_n == g_bce_indexarr_list.len &&
       g_bf_graph_rebound_tag == g_bce_rebound_tag &&
       g_bf_graph_seedglobals == g_bce_seedglobals {
        return;
    }
    g_bf_to_buf.clear();
    let _ = bce_bf_build_graph(bce_zero(), g_bf_to_buf[..], true, true);
    g_bf_graph_valid = true;
    g_bf_graph_mode = g_bce_mode;
    g_bf_graph_spec_ep = g_bce_spec_ep;
    g_bf_graph_lelen_n = g_bce_lelen_pool.len;
    g_bf_graph_ix_n = g_bce_indexarr_list.len;
    g_bf_graph_rebound_tag = g_bce_rebound_tag;
    g_bf_graph_seedglobals = g_bce_seedglobals;
    g_bf_last_src = -1;
}

// Computes shortest paths between `l` and every base in `to`.
// Writes `to.len` results into `g_bf_res_buf`.
fn bce_dists_from(l: BceBase, to: const BceBase[:], rev: bool) {
    g_bf_res_buf.clear();
    let l_idx = bce_bf_build_graph(l, to, !rev, rev);
    bce_bf_relax_from(l_idx, rev);
    var ti: i64 = 0;
    while ti < to.len {
        let idx = bce_bf_find_node(to[ti]);
        g_bf_res_buf.push(bce_bf_dist_get(idx));
        ti += 1;
    }
}

fn bce_axiom_from_zero(b: BceBase) -> i64 {
    if b.kind == BK_LEN { return 0; }
    if b.kind == BK_TMP {
        if b.id >= 0 && b.id < g_bce_tmpival_has.len && g_bce_tmpival_has[b.id as i64] != 0 {
            return bce_sat_sub(0, g_bce_tmpival_lo[b.id as i64]);
        }
        return BCE_INF;
    }
    if b.kind == BK_VAR {
        let vid = b.id as u32;
        let t = g_tc_vars[vid as i64].type_id;
        var w = BCE_INF;
        if t != NO_ID && g_ast_types[t as i64].kind == TY_INT && bce_int_bits(g_ast_types[t as i64].storage) < 64 {
            let lo, _ = bce_int_range(g_ast_types[t as i64].storage);
            w = -lo;
        }
        if bce_ge0(vid) || bce_is_index_t(t) {
            if 0 < w { w = 0; }
        }
        return w;
    }
    if b.kind == BK_FIELD {
        let fe = g_bce_fields[b.id as i64];
        var w = BCE_INF;
        if fe.type_id != NO_ID && bce_int_bits(g_ast_types[fe.type_id as i64].storage) < 64 {
            let lo, _ = bce_int_range(g_ast_types[fe.type_id as i64].storage);
            w = -lo;
        }
        if g_bce_mode == BM_JUDGE && b.id < g_bce_fieldinvs.len &&
           g_bce_fieldinvs[b.id as i64].has && g_bce_fieldinvs[b.id as i64].ge0 {
            if 0 < w { w = 0; }
        }
        return w;
    }
    return BCE_INF;
}

fn bce_axiom_to_zero(b: BceBase) -> i64 {
    if b.kind == BK_LEN {
        let cap = g_bce_places[b.id as i64].cap;
        return if cap >= 0 && cap < BCE_LENMAX { cap } else { BCE_LENMAX };
    }
    if b.kind == BK_TMP {
        if b.id >= 0 && b.id < g_bce_tmpival_has.len && g_bce_tmpival_has[b.id as i64] != 0 {
            return g_bce_tmpival_hi[b.id as i64];
        }
        return BCE_INF;
    }
    if b.kind == BK_VAR {
        let vid = b.id as u32;
        let t = g_tc_vars[vid as i64].type_id;
        if t != NO_ID && g_ast_types[t as i64].kind == TY_INT && bce_int_bits(g_ast_types[t as i64].storage) < 64 {
            let _, hi = bce_int_range(g_ast_types[t as i64].storage);
            return hi;
        }
        return BCE_INF;
    }
    if b.kind == BK_FIELD {
        let fe = g_bce_fields[b.id as i64];
        var w = BCE_INF;
        if fe.type_id != NO_ID && bce_int_bits(g_ast_types[fe.type_id as i64].storage) < 64 {
            let _, hi = bce_int_range(g_ast_types[fe.type_id as i64].storage);
            w = hi;
        }
        if g_bce_mode == BM_JUDGE && b.id < g_bce_fieldinvs.len &&
           g_bce_fieldinvs[b.id as i64].has && g_bce_fieldinvs[b.id as i64].has_ub {
            let ub = g_bce_fieldinvs[b.id as i64].ub;
            if ub < w { w = ub; }
        }
        return w;
    }
    return BCE_INF;
}

fn bce_is_isolated_leaf(b: BceBase) -> bool {
    if b.kind == BK_LEN { return true; }
    if b.kind == BK_TMP {
        if b.id >= 0 && b.id < g_bce_tmplen_pid.len && g_bce_tmplen_pid[b.id as i64] >= 0 { return false; }
        if b.id >= 0 && b.id < g_bce_tmpival_has.len && g_bce_tmpival_has[b.id as i64] != 0 {
            return g_bce_tmpival_lo[b.id as i64] <= g_bce_tmpival_hi[b.id as i64];
        }
        return true;
    }
    if b.kind == BK_VAR {
        let vid = b.id as u32;
        if bce_vf_has(vid, BVF_LELEN) { return false; }
        if g_bce_indexarr_list.len > 0 && bce_is_index_t(g_tc_vars[vid as i64].type_id) { return false; }
        return true;
    }
    if b.kind == BK_FIELD {
        if g_bce_mode == BM_JUDGE && b.id < g_bce_fieldinvs.len &&
           g_bce_fieldinvs[b.id as i64].has && g_bce_fieldinvs[b.id as i64].ge0 &&
           g_bce_fieldinvs[b.id as i64].has_ub && g_bce_fieldinvs[b.id as i64].ub < 0 {
            return false;
        }
        return true;
    }
    return false;
}

fn bce_dist(l: BceBase, r: BceBase) -> i64 {
    if bce_base_eq(l, r) { return 0; }
    // O(1) zero-out-degree / zero-in-degree instant reject before building Bellman-Ford graph
    if l.kind != BK_ZERO && !bce_mentioned(l) && bce_is_isolated_leaf(l) && bce_axiom_to_zero(l) == BCE_INF {
        return BCE_INF;
    }
    if r.kind != BK_ZERO && !bce_mentioned(r) && bce_is_isolated_leaf(r) && bce_axiom_from_zero(r) == BCE_INF {
        return BCE_INF;
    }
    if g_bf_facts.len == 0 && bce_is_isolated_leaf(l) && bce_is_isolated_leaf(r) {
        if l.kind == BK_ZERO { return bce_axiom_from_zero(r); }
        if r.kind == BK_ZERO { return bce_axiom_to_zero(l); }
        let wl0 = bce_axiom_to_zero(l);
        if wl0 == BCE_INF { return BCE_INF; }
        let w0r = bce_axiom_from_zero(r);
        if w0r == BCE_INF { return BCE_INF; }
        return bce_sat_add(wl0, w0r);
    }
    bce_bf_ensure_base_graph();
    let li = bce_bf_find_node(l);
    let ri = bce_bf_find_node(r);
    if li >= 0 && ri >= 0 {
        if li == 0 {
            bce_bf_ensure_d0_fwd();
            return g_bf_d0_fwd[ri as i64];
        }
        if ri == 0 {
            bce_bf_ensure_d0_rev();
            return g_bf_d0_rev[li as i64];
        }
        bce_bf_ensure_d0_fwd();
        if !g_bf_d0_has_neg {
            if g_bf_last_src != li || g_bf_last_rev || !g_bf_last_skip0 {
                bce_bf_relax_from_ex(li, false, true);
                g_bf_last_src = li;
                g_bf_last_rev = false;
                g_bf_last_skip0 = true;
            }
            var d = bce_bf_dist_get(ri);
            let d_l0 = bce_bf_dist_get(0);
            let d_0r = g_bf_d0_fwd[ri as i64];
            if d_l0 != BCE_INF && d_0r != BCE_INF {
                let via0 = bce_sat_add(d_l0, d_0r);
                if via0 < d { d = via0; }
            }
            return d;
        }
        if g_bf_last_src != li || g_bf_last_rev || g_bf_last_skip0 {
            bce_bf_relax_from_ex(li, false, false);
            g_bf_last_src = li;
            g_bf_last_rev = false;
            g_bf_last_skip0 = false;
        }
        return bce_bf_dist_get(ri);
    }
    if li >= 0 && bce_is_isolated_leaf(r) {
        let w0r = bce_axiom_from_zero(r);
        if w0r == BCE_INF { return BCE_INF; }
        bce_bf_ensure_d0_rev();
        let d_l0 = g_bf_d0_rev[li as i64];
        if d_l0 != BCE_INF && !g_bf_d0_has_neg { return bce_sat_add(d_l0, w0r); }
    } else if ri >= 0 && bce_is_isolated_leaf(l) {
        let wl0 = bce_axiom_to_zero(l);
        if wl0 == BCE_INF { return BCE_INF; }
        bce_bf_ensure_d0_fwd();
        if !g_bf_d0_has_neg { return bce_sat_add(wl0, g_bf_d0_fwd[ri as i64]); }
    } else if bce_is_isolated_leaf(l) && bce_is_isolated_leaf(r) {
        let wl0 = bce_axiom_to_zero(l);
        if wl0 == BCE_INF { return BCE_INF; }
        let w0r = bce_axiom_from_zero(r);
        if w0r == BCE_INF { return BCE_INF; }
        bce_bf_ensure_d0_fwd();
        if !g_bf_d0_has_neg { return bce_sat_add(wl0, w0r); }
    }
    g_bf_to_buf.clear();
    g_bf_to_buf.push(r);
    bce_dists_from(l, g_bf_to_buf[..], false);
    return g_bf_res_buf[0];
}

fn bce_query(l: BceBase, r: BceBase, c: i64) -> bool {
    if bce_base_eq(l, r) { return 0 <= c; }
    g_bce_query_count += 1;
    if g_bce_query_count > BCE_MAX_QUERIES {
        g_bce_budget_hit = true;
        return false; // fail-closed: never assume unproved fact when budget exhausted
    }
    // O(1) sufficient axiom fast-paths (exact subset of edges built by bce_dists_from)
    if l.kind == BK_ZERO {
        if r.kind == BK_LEN {
            if c >= 0 { return true; }
        } else if r.kind == BK_VAR {
            let vid = r.id as u32;
            if c >= 0 && bce_ge0(vid) { return true; }
            let t = g_tc_vars[vid as i64].type_id;
            if c >= 0 && bce_is_index_t(t) { return true; }
            if t != NO_ID && g_ast_types[t as i64].kind == TY_INT && bce_int_bits(g_ast_types[t as i64].storage) < 64 {
                let lo, _ = bce_int_range(g_ast_types[t as i64].storage);
                if -lo <= c { return true; }
            }
        } else if r.kind == BK_TMP {
            if r.id >= 0 && r.id < g_bce_tmpival_has.len && g_bce_tmpival_has[r.id as i64] != 0 {
                let lo_neg = bce_sat_sub(0, g_bce_tmpival_lo[r.id as i64]);
                if lo_neg < BCE_INF && lo_neg <= c { return true; }
            }
        } else if r.kind == BK_FIELD {
            if c >= 0 && g_bce_mode == BM_JUDGE && r.id < g_bce_fieldinvs.len &&
               g_bce_fieldinvs[r.id as i64].has && g_bce_fieldinvs[r.id as i64].ge0 {
                return true;
            }
            let fe = g_bce_fields[r.id as i64];
            if fe.type_id != NO_ID && bce_int_bits(g_ast_types[fe.type_id as i64].storage) < 64 {
                let lo, _ = bce_int_range(g_ast_types[fe.type_id as i64].storage);
                if -lo <= c { return true; }
            }
        }
    } else if r.kind == BK_ZERO {
        if l.kind == BK_LEN {
            let cap = g_bce_places[l.id as i64].cap;
            let hi = if cap >= 0 && cap < BCE_LENMAX { cap } else { BCE_LENMAX };
            if hi <= c { return true; }
        } else if l.kind == BK_VAR {
            let t = g_tc_vars[l.id as i64].type_id;
            if t != NO_ID && g_ast_types[t as i64].kind == TY_INT && bce_int_bits(g_ast_types[t as i64].storage) < 64 {
                let _, hi = bce_int_range(g_ast_types[t as i64].storage);
                if hi <= c { return true; }
            }
        } else if l.kind == BK_TMP {
            if l.id >= 0 && l.id < g_bce_tmpival_has.len && g_bce_tmpival_has[l.id as i64] != 0 {
                if g_bce_tmpival_hi[l.id as i64] <= c { return true; }
            }
        } else if l.kind == BK_FIELD {
            if g_bce_mode == BM_JUDGE && l.id < g_bce_fieldinvs.len &&
               g_bce_fieldinvs[l.id as i64].has && g_bce_fieldinvs[l.id as i64].has_ub &&
               g_bce_fieldinvs[l.id as i64].ub <= c {
                return true;
            }
            let fe = g_bce_fields[l.id as i64];
            if fe.type_id != NO_ID && bce_int_bits(g_ast_types[fe.type_id as i64].storage) < 64 {
                let _, hi = bce_int_range(g_ast_types[fe.type_id as i64].storage);
                if hi <= c { return true; }
            }
        }
    } else if r.kind == BK_LEN && l.kind == BK_VAR && g_bce_indexarr_list.len > 0 {
        let pid, slack = bce_index_bound_of(l);
        if pid == r.id && slack <= c && bce_base_eq(r, bce_len_base(pid)) { return true; }
    }
    // 1-hop direct fact match in O(1) (handles `i < a.len` without Bellman-Ford!)
    let fhit = bce_fht_find(l, r);
    if fhit >= 0 && g_bf_facts[fhit].c < BCE_INF && g_bf_facts[fhit].c <= c { return true; }
    let d = bce_dist(l, r);
    return d != BCE_INF && d <= c;
}

fn bce_bounds_of(t: BceTerm) -> BceIval {
    if !t.ok { return BceIval {}; }
    if t.b.kind == BK_ZERO { return BceIval { ok: true, lo: t.off, hi: t.off }; }
    bce_bf_ensure_base_graph();
    var tb_idx = bce_bf_find_node(t.b);
    if tb_idx >= 0 {
        bce_bf_ensure_d0_rev();
        let up = g_bf_d0_rev[tb_idx as i64];
        if up == BCE_INF { return BceIval {}; }
        bce_bf_ensure_d0_fwd();
        let dn = g_bf_d0_fwd[tb_idx as i64];
        if dn == BCE_INF || up > BCE_CCAP || dn > BCE_CCAP { return BceIval {}; }
        let hi = bce_sat_add(up, t.off);
        let lo = bce_sat_add(-dn, t.off);
        if hi == BCE_INF || lo == BCE_INF || hi > BCE_CCAP || lo < -BCE_CCAP { return BceIval {}; }
        if lo > hi { return BceIval {}; }
        return BceIval { ok: true, lo: lo, hi: hi };
    }
    if bce_is_isolated_leaf(t.b) {
        let up = bce_axiom_to_zero(t.b);
        if up == BCE_INF { return BceIval {}; }
        let dn = bce_axiom_from_zero(t.b);
        if dn == BCE_INF || up > BCE_CCAP || dn > BCE_CCAP { return BceIval {}; }
        bce_bf_ensure_d0_fwd();
        if !g_bf_d0_has_neg {
            let hi = bce_sat_add(up, t.off);
            let lo = bce_sat_add(-dn, t.off);
            if hi == BCE_INF || lo == BCE_INF || hi > BCE_CCAP || lo < -BCE_CCAP { return BceIval {}; }
            if lo > hi { return BceIval {}; }
            return BceIval { ok: true, lo: lo, hi: hi };
        }
    }
    g_bf_to_buf.clear();
    tb_idx = bce_bf_build_graph(t.b, g_bf_to_buf[..], true, true);
    bce_bf_relax_from(tb_idx, false);
    let up = bce_bf_dist_get(0);
    if up == BCE_INF { return BceIval {}; }
    bce_bf_relax_from(tb_idx, true);
    let dn = bce_bf_dist_get(0);
    if dn == BCE_INF { return BceIval {}; }
    let hi = bce_sat_add(up, t.off);
    let lo = bce_sat_add(bce_sat_sub(0, dn), t.off);
    if hi == BCE_INF || lo == BCE_INF || hi > BCE_CCAP || lo < -BCE_CCAP { return BceIval {}; }
    if lo > hi { return BceIval {}; }
    return BceIval { ok: true, lo: lo, hi: hi };
}

fn bce_no_wrap(t: BceTerm, s: i8) -> bool {
    if !t.ok || t.off == 0 || t.b.kind == BK_ZERO { return t.ok; }
    let rlo, rhi = bce_int_range(s);
    let hi = if rhi < BCE_CCAP - 1 { rhi } else { BCE_CCAP - 1 };
    let lo = if rlo > 1 - BCE_CCAP { rlo } else { 1 - BCE_CCAP };
    if t.off > 0 { return bce_query(t.b, bce_zero(), bce_sat_sub(hi, t.off)); }
    return bce_query(bce_zero(), t.b, bce_sat_sub(t.off, lo));
}

fn bce_cmp_admissible(t: BceTerm) -> bool {
    if !t.ok { return false; }
    if t.b.kind == BK_ZERO || t.b.kind == BK_LEN || t.off == 0 { return true; }
    return bce_no_wrap(t, IS_I64);
}

fn bce_ival_term(tid: u32, lo: i64, hi: i64) -> BceTerm {
    if !bce_fits_type(tid, lo, hi) { return BceTerm {}; }
    let m = bce_tmp_base();
    g_bce_tmpival_has[m.id as i64] = 1;
    g_bce_tmpival_lo[m.id as i64] = lo;
    g_bce_tmpival_hi[m.id as i64] = hi;
    return BceTerm { ok: true, b: m, off: 0 };
}

// ============================================================================
// Scaled & Quotient Bases (`Lin`)
// ============================================================================

fn bce_lin_of_idx(b: BceBase) -> i64 {
    if b.kind != BK_TMP { return -1; }
    var i: i64 = 0;
    while i < g_bf_lins.len {
        if g_bf_lins[i].tmp == b.id { return i; }
        i += 1;
    }
    return -1;
}

fn bce_lin_exact(l: BceLin&) -> bool {
    if !l.exact && l.quot && l.x.off > 0 && bce_query(bce_zero(), bce_tmp_b(l.tmp), 0) {
        l.exact = true;
    }
    return l.exact;
}

fn bce_add_lin(l: BceLin) {
    if g_bf_lins.len >= BCE_MAXLINS {
        var drop: i64 = 0;
        var i:    i64 = 0;
        while i < g_bf_lins.len {
            if !bce_mentioned(bce_tmp_b(g_bf_lins[i].tmp)) { drop = i; break; }
            i += 1;
        }
        var k = drop;
        while k + 1 < g_bf_lins.len {
            g_bf_lins[k] = g_bf_lins[k + 1];
            k += 1;
        }
        g_bf_lins[g_bf_lins.len - 1] = l;
        return;
    }
    g_bf_lins.push(l);
}

fn bce_lin_scaled(quot: bool, m: i64, d: i64, xoff: i64, yoff: i64) -> i64 {
    if d == BCE_INF { return BCE_INF; }
    let c = bce_sat_add(d, bce_sat_sub(xoff, yoff));
    if c == BCE_INF || c <= -BCE_CCAP || c >= BCE_CCAP { return BCE_INF; }
    if quot {
        if c >= 0 { return (c + m - 1) / m; }
        return -((-c) / m);
    }
    let ok, r = bce_mul_in(c, m);
    if ok { return r; }
    return BCE_INF;
}

var g_bce_lin_to:  BceBase[>..<] = [];
var g_bce_lin_who: i64[>..<]     = [];
var g_bce_lin_fwd: i64[>..<]     = [];
var g_bce_lin_bwd: i64[>..<]     = [];

fn bce_lin_relate(l_in: BceLin) {
    var l = l_in;
    let to_base = g_bce_lin_to.len;
    let who_base = g_bce_lin_who.len;
    let fwd_base = g_bce_lin_fwd.len;
    let bwd_base = g_bce_lin_bwd.len;
    if bce_lin_exact(l) {
        var i: i64 = 0;
        while i < g_bf_lins.len {
            if g_bf_lins[i].m == l.m && g_bf_lins[i].quot == l.quot &&
               bce_mentioned(bce_tmp_b(g_bf_lins[i].tmp)) {
                var e = g_bf_lins[i];
                let ex = bce_lin_exact(e);
                g_bf_lins[i] = e;
                if ex {
                    g_bce_lin_to.push(e.x.b);
                    g_bce_lin_who.push(i);
                }
            }
            i += 1;
        }
    }
    let cnt = g_bce_lin_to.len - to_base;
    if cnt > 0 {
        let l_idx = bce_bf_build_graph(l.x.b, g_bce_lin_to[to_base..g_bce_lin_to.len], true, true);
        bce_bf_relax_from(l_idx, false);
        var k: i64 = 0;
        while k < cnt {
            let ti = bce_bf_find_node(g_bce_lin_to[to_base + k]);
            g_bce_lin_fwd.push(bce_bf_dist_get(ti));
            k += 1;
        }
        bce_bf_relax_from(l_idx, true);
        k = 0;
        while k < cnt {
            let ti = bce_bf_find_node(g_bce_lin_to[to_base + k]);
            g_bce_lin_bwd.push(bce_bf_dist_get(ti));
            k += 1;
        }
        k = 0;
        while k < cnt {
            let e = g_bf_lins[g_bce_lin_who[who_base + k]];
            let c1 = bce_lin_scaled(l.quot, l.m, g_bce_lin_fwd[fwd_base + k], l.x.off, e.x.off);
            if c1 != BCE_INF { bce_add_fact_b(bce_tmp_b(l.tmp), bce_tmp_b(e.tmp), c1); }
            let c2 = bce_lin_scaled(l.quot, l.m, g_bce_lin_bwd[bwd_base + k], e.x.off, l.x.off);
            if c2 != BCE_INF { bce_add_fact_b(bce_tmp_b(e.tmp), bce_tmp_b(l.tmp), c2); }
            k += 1;
        }
        g_bce_lin_to.pop_n(cnt);
        g_bce_lin_who.pop_n(cnt);
        g_bce_lin_fwd.pop_n(cnt);
        g_bce_lin_bwd.pop_n(cnt);
    }
    bce_add_lin(l);
}

fn bce_base_lt(a: BceBase, b: BceBase) -> bool {
    if a.kind != b.kind { return a.kind < b.kind; }
    if a.id != b.id { return a.id < b.id; }
    return a.gen < b.gen;
}

fn bce_add_sum(s: BceSum) {
    if g_bf_sums.len >= BCE_MAXSUMS {
        var drop: i64 = 0;
        var i:    i64 = 0;
        while i < g_bf_sums.len {
            if !bce_mentioned(bce_tmp_b(g_bf_sums[i].tmp)) { drop = i; break; }
            i += 1;
        }
        var k = drop;
        while k + 1 < g_bf_sums.len {
            g_bf_sums[k] = g_bf_sums[k + 1];
            k += 1;
        }
        g_bf_sums[g_bf_sums.len - 1] = s;
        return;
    }
    g_bf_sums.push(s);
}

fn bce_sum_pair_relate(u: BceBase, v: BceBase, p: BceBase, q: BceBase) {
    if bce_base_eq(u, v) { return; }
    let d1 = bce_dist(p, q);
    if d1 != BCE_INF && d1 > -BCE_CCAP && d1 < BCE_CCAP { bce_add_fact_b(u, v, d1); }
    let d2 = bce_dist(q, p);
    if d2 != BCE_INF && d2 > -BCE_CCAP && d2 < BCE_CCAP { bce_add_fact_b(v, u, d2); }
}

fn bce_sum_relate(s: BceSum) {
    let sb = bce_tmp_b(s.tmp);
    var i: i64 = 0;
    while i < g_bf_sums.len {
        let e = g_bf_sums[i];
        let eb = bce_tmp_b(e.tmp);
        if !s.minus && !e.minus {
            if bce_base_eq(s.a, e.a) { bce_sum_pair_relate(sb, eb, s.b, e.b); }
            else if bce_base_eq(s.b, e.b) { bce_sum_pair_relate(sb, eb, s.a, e.a); }
            else if bce_base_eq(s.a, e.b) { bce_sum_pair_relate(sb, eb, s.b, e.a); }
            else if bce_base_eq(s.b, e.a) { bce_sum_pair_relate(sb, eb, s.a, e.b); }
        } else if s.minus && e.minus {
            if bce_base_eq(s.a, e.a) { bce_sum_pair_relate(sb, eb, e.b, s.b); }
            else if bce_base_eq(s.b, e.b) { bce_sum_pair_relate(sb, eb, s.a, e.a); }
        } else if !s.minus && e.minus {
            if bce_base_eq(s.a, e.b) { bce_sum_pair_relate(sb, e.a, s.b, eb); }
            else if bce_base_eq(s.b, e.b) { bce_sum_pair_relate(sb, e.a, s.a, eb); }
        } else {
            if bce_base_eq(s.b, e.a) { bce_sum_pair_relate(eb, s.a, e.b, sb); }
            else if bce_base_eq(s.b, e.b) { bce_sum_pair_relate(eb, s.a, e.a, sb); }
        }
        i += 1;
    }
    bce_add_sum(s);
}

fn bce_quot_back(t: BceTerm) {
    if !t.ok || g_bce_mode == BM_KILLS { return; }
    let li = bce_lin_of_idx(t.b);
    if li < 0 { return; }
    var l = g_bf_lins[li];
    if !l.quot { return; }
    let ex = bce_lin_exact(l);
    g_bf_lins[li] = l;
    if !ex { return; }
    let x = l.x;
    let m = l.m;
    let up = bce_dist(t.b, bce_zero());
    let dn = bce_dist(bce_zero(), t.b);
    if up != BCE_INF && up < BCE_CCAP {
        let ok, v = bce_mul_in(bce_sat_add(up, 1), m);
        if ok { bce_add_fact_b(x.b, bce_zero(), bce_sat_sub(bce_sat_sub(v, 1), x.off)); }
    }
    if dn != BCE_INF && dn > -BCE_CCAP {
        let ok, v = bce_mul_in(bce_sat_sub(0, dn), m);
        if ok { bce_add_fact_b(bce_zero(), x.b, bce_sat_sub(x.off, v)); }
    }
}

fn bce_checked_facts(x: BceTerm, lent: BceTerm, slack: i64) {
    if !x.ok { return; }
    bce_add_fact_b(bce_zero(), x.b, x.off);
    if lent.ok { bce_add_fact_b(x.b, lent.b, bce_sat_add(bce_sat_sub(lent.off, x.off), slack)); }
    bce_quot_back(x);
}

// ============================================================================
// Provenance, Places & Local Scalar Fields
// ============================================================================

fn bce_ult_of(vid_in: u32, slot: bool) -> u8, u32 {
    var v = vid_in;
    var steps: i32 = 0;
    while steps < 16 {
        if v == ROOT_STATIC { return UK_STATIC, NO_ID; }
        if v == NO_ID || v >= g_tc_vars.len { return UK_OPAQUE, NO_ID; }
        let vd = g_tc_vars[v as i64];
        let t = vd.type_id;
        if t == NO_ID { return UK_OPAQUE, v; } // Synthetic parameter root class
        if !tc_is_ref_or_slice(t) || (slot && g_ast_types[t as i64].kind == TY_SLICE) {
            return UK_OWNED, v;
        }
        if (vd.flags & VF_REFROOTKNOWN) == 0 || vd.ref_prov.roots.unknown || !tc_roots_exact(vd.ref_prov.roots) {
            return UK_OPAQUE, NO_ID;
        }
        let nr = tc_roots_root(vd.ref_prov.roots);
        if nr == ROOT_STATIC { return UK_STATIC, NO_ID; }
        if nr == NO_ID { return UK_OPAQUE, NO_ID; }
        v = nr;
        steps += 1;
    }
    return UK_OPAQUE, NO_ID;
}

fn bce_find_place(root: u32, path: const i32[:]) -> i32 {
    if !bce_vf_has(root, BVF_PL) { return -1; }
    var cur = g_bce_pl_head[root as i64];
    while cur >= 0 {
        let p = g_bce_places[cur as i64];
        if p.path_len == path.len {
            var ok = true;
            var k: i64 = 0;
            while k < path.len {
                if g_bce_place_paths[p.path_off + k] != path[k] { ok = false; break; }
                k += 1;
            }
            if ok { return cur; }
        }
        cur = p.next_root;
    }
    return -1;
}

fn bce_intern_place(root: u32, path: const i32[:], tid: u32, arr: u32,
                    ultkind: u8, ultv: u32, refcrossed: bool, readsref: bool) -> i32 {
    let ex = bce_find_place(root, path);
    if ex >= 0 { return ex; }
    let poff = g_bce_place_paths.len as u32;
    var k: i64 = 0;
    while k < path.len { g_bce_place_paths.push(path[k]); k += 1; }
    let t = g_ast_types[tid as i64];
    let isarr = t.kind == TY_ARRAY;
    let sz = if isarr && t.akind == AK_LIMITED { bce_arr_size(tid) } else { -1 };
    let prev = if bce_vf_has(root, BVF_PL) { g_bce_pl_head[root as i64] } else { -1 };
    let has_ult = ultkind == UK_OWNED && ultv != NO_ID && ultv < g_bce_pl_ult_head.len;
    let prev_ult = if has_ult && bce_vf_has(ultv, BVF_PL_ULT) { g_bce_pl_ult_head[ultv as i64] } else { -1 };
    let pid = g_bce_places.len as i32;
    let lenmut = isarr && t.akind != AK_VAR;
    let isslice = !isarr;
    let inelem = !isarr || (t.akind != AK_GROW && t.akind != AK_GROWSHRINK);
    g_bce_places.push(BcePlace {
        rootv:      root,
        path_off:   poff,
        path_len:   path.len as u32,
        ultv:       ultv,
        ultkind:    ultkind,
        refcrossed: refcrossed,
        readsref:   readsref,
        lenmut:     lenmut,
        slice:      isslice,
        inelem:     inelem,
        cap:        if sz >= 0 { sz } else { -1 },
        arr:        arr,
        arr_cls:    if arr != NO_ID { bce_ty_cls(arr) } else { 1 },
        next_root:  prev,
        next_ult:   prev_ult,
    });
    g_bce_pl_head[root as i64] = pid;
    let _ = bce_vf_set(root, BVF_PL);
    if has_ult {
        g_bce_pl_ult_head[ultv as i64] = pid;
        let _ = bce_vf_set(ultv, BVF_PL_ULT);
    }
    if ultkind != UK_STATIC {
        g_bce_pl_nonstatic.push(pid);
        if ultkind == UK_OPAQUE { g_bce_pl_opaque.push(pid); }
        if lenmut { g_bce_pl_lenmut_ns.push(pid); }
        if isslice { g_bce_pl_slice_ns.push(pid); }
        if readsref { g_bce_pl_readsref_ns.push(pid); }
        if refcrossed && inelem { g_bce_pl_elem_ns.push(pid); }
    }
    bce_ensure_place_marks();
    return pid;
}

fn bce_place_for(root: u32, path: const i32[:], tid_in: u32, readsref: bool) -> i32 {
    if root == NO_ID || root >= g_tc_vars.len || tid_in == NO_ID { return -1; }
    var tid = tid_in;
    if g_ast_types[tid as i64].kind == TY_REF {
        tid = g_ast_types[tid as i64].sub;
        if tid == NO_ID { return -1; }
    }
    let t = g_ast_types[tid as i64];
    let slice = t.kind == TY_SLICE;
    let arr = t.kind == TY_ARRAY && t.akind != AK_FIXED;
    if !slice && !arr { return -1; }
    let ex = bce_find_place(root, path);
    if ex >= 0 { return ex; }

    let rty = g_tc_vars[root as i64].type_id;
    let root_is_ref = rty != NO_ID && g_ast_types[rty as i64].kind == TY_REF;
    let rootcross = path.len > 0 && path[0] == -1 && root_is_ref;
    var midcross = false;
    var k: i64 = if rootcross { 1 } else { 0 };
    while k < path.len {
        if path[k] == -1 { midcross = true; break; }
        k += 1;
    }
    let refcrossed = midcross || root_is_ref;
    var uk: u8  = UK_OPAQUE;
    var uv: u32 = NO_ID;
    if !refcrossed {
        uk = UK_OWNED;
        uv = root;
    } else if midcross {
        uk = UK_OPAQUE;
        uv = NO_ID;
    } else {
        let ku, vu = bce_ult_of(root, slice);
        uk = ku;
        uv = vu;
    }
    return bce_intern_place(root, path, tid, if arr { tid } else { NO_ID }, uk, uv, refcrossed, readsref);
}

fn bce_place_of_ex(nid: u32, as_ty: u32) -> i32, bool, bool {
    let base = g_bce_tmp_path.len;
    var root: u32 = NO_ID;
    var readsref = false;
    var failidx = false;
    var crossed = false;
    var cur = nid;
    while cur != NO_ID {
        let cn = g_ast_nodes[cur as i64];
        if cn.kind == NK_IDENT {
            root = g_tc_nsym[cur as i64];
            break;
        }
        if bce_dot_is_field(cur) {
            let fi = g_tc_naux[cur as i64] as i32;
            let is_stored_ref = if as_ty != NO_ID && cur == nid { tc_is_ref_or_slice(as_ty) }
                                else { bce_reads_stored_ref(cur) };
            if is_stored_ref {
                g_bce_tmp_path.push(-1);
                crossed = true;
                let ft = if cur == nid {
                    if as_ty != NO_ID { as_ty } else { bce_field_type_of(cur) }
                } else { NO_ID };
                if ft == NO_ID || g_ast_types[ft as i64].kind != TY_SLICE { readsref = true; }
            }
            g_bce_tmp_path.push(fi);
            let obj_ty = bce_node_ty(cn.a);
            if obj_ty != NO_ID && g_ast_types[obj_ty as i64].kind == TY_REF {
                g_bce_tmp_path.push(-1);
            }
            cur = cn.a;
            continue;
        }
        if cn.kind == NK_INDEX {
            failidx = true;
            if bce_reads_stored_ref(cur) { crossed = true; }
        }
        g_bce_tmp_path.pop_n(g_bce_tmp_path.len - base);
        return -1, failidx, crossed;
    }
    if root == NO_ID {
        g_bce_tmp_path.pop_n(g_bce_tmp_path.len - base);
        return -1, failidx, crossed;
    }
    // Reverse path in place
    var lo = base;
    var hi = g_bce_tmp_path.len - 1;
    while lo < hi {
        let tmp = g_bce_tmp_path[lo];
        g_bce_tmp_path[lo] = g_bce_tmp_path[hi];
        g_bce_tmp_path[hi] = tmp;
        lo += 1;
        hi -= 1;
    }
    let ty = if as_ty != NO_ID { as_ty } else { bce_node_ty(nid) };
    let pid = bce_place_for(root, g_bce_tmp_path[base..g_bce_tmp_path.len], ty, readsref);
    g_bce_tmp_path.pop_n(g_bce_tmp_path.len - base);
    return pid, failidx, crossed;
}

fn bce_place_of(nid: u32) -> i32 {
    let pid, _, _ = bce_place_of_ex(nid, NO_ID);
    return pid;
}

fn bce_place_of_var(vid_in: u32) -> i32 {
    if vid_in == NO_ID || vid_in >= g_tc_vars.len { return -1; }
    let t = g_tc_vars[vid_in as i64].type_id;
    let base = g_bce_tmp_path.len;
    var v = vid_in;
    while g_tc_vars[v as i64].comp_owner != NO_ID {
        g_bce_tmp_path.push(g_tc_vars[v as i64].comp_field);
        v = g_tc_vars[v as i64].comp_owner;
    }
    var lo = base;
    var hi = g_bce_tmp_path.len - 1;
    while lo < hi {
        let tmp = g_bce_tmp_path[lo];
        g_bce_tmp_path[lo] = g_bce_tmp_path[hi];
        g_bce_tmp_path[hi] = tmp;
        lo += 1;
        hi -= 1;
    }
    let pid = bce_place_for(v, g_bce_tmp_path[base..g_bce_tmp_path.len], t, false);
    g_bce_tmp_path.pop_n(g_bce_tmp_path.len - base);
    return pid;
}

fn bce_elem_place_of(nid: u32) -> i32 {
    if nid == NO_ID { return -1; }
    let n = g_ast_nodes[nid as i64];
    let tid = bce_node_ty(nid);
    if n.kind != NK_INDEX || tid == NO_ID { return -1; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_SLICE && t.kind != TY_ARRAY { return -1; }
    if t.kind == TY_ARRAY && t.akind == AK_FIXED { return -1; }
    var at = bce_node_ty(n.a);
    if at != NO_ID && g_ast_types[at as i64].kind == TY_REF { at = g_ast_types[at as i64].sub; }
    if at == NO_ID || g_ast_types[at as i64].kind != TY_ARRAY || g_ast_types[at as i64].akind == AK_FIXED {
        return -1;
    }
    let apid = bce_place_of(n.a);
    if apid < 0 { return -1; }
    let ap = g_bce_places[apid as i64];
    let base = g_bce_tmp_path.len;
    var k: u32 = 0;
    while k < ap.path_len { g_bce_tmp_path.push(g_bce_place_paths[(ap.path_off + k) as i64]); k += 1; }
    g_bce_tmp_path.push(-2);
    let arr = if t.kind == TY_ARRAY { tid } else { NO_ID };
    let pid = bce_intern_place(ap.rootv, g_bce_tmp_path[base..g_bce_tmp_path.len], tid, arr,
                               ap.ultkind, ap.ultv, true, ap.readsref);
    g_bce_tmp_path.pop_n(g_bce_tmp_path.len - base);
    return pid;
}

// Local struct scalar field tracking
fn bce_field_id(vid: u32, fidx: i32, tid: u32) -> i32 {
    let has_sf = bce_vf_has(vid, BVF_SF);
    if has_sf {
        var cur = g_bce_sf_head[vid as i64];
        while cur >= 0 {
            let fe = g_bce_fields[cur as i64];
            if fe.idx == fidx { return cur; }
            cur = fe.next_var;
        }
    }
    let prev = if has_sf { g_bce_sf_head[vid as i64] } else { -1 };
    let fid = g_bce_fields.len as i32;
    g_bce_fields.push(BceFieldEntry {
        vid:      vid,
        idx:      fidx,
        type_id:  tid,
        next_var: prev,
    });
    g_bce_fieldinvs.push(BceFieldInv {});
    g_bce_sf_head[vid as i64] = fid;
    let _ = bce_vf_set(vid, BVF_SF);
    return fid;
}

fn bce_track_field(dot_nid: u32) -> bool, u32, i32, u32 {
    if !bce_dot_is_field(dot_nid) { return false, NO_ID, -1, NO_ID; }
    let dt = bce_node_ty(dot_nid);
    if !bce_machine_int(dt) { return false, NO_ID, -1, NO_ID; }
    let dn = g_ast_nodes[dot_nid as i64];
    if dn.a == NO_ID || g_ast_nodes[dn.a as i64].kind != NK_IDENT { return false, NO_ID, -1, NO_ID; }
    let vid = g_tc_nsym[dn.a as i64];
    if vid == NO_ID || vid >= g_tc_vars.len { return false, NO_ID, -1, NO_ID; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & (VF_CAPTURED | VF_ISGLOBAL)) != 0 || bce_is_addrof(vid) {
        return false, NO_ID, -1, NO_ID;
    }
    var vt = vd.type_id;
    if vt == NO_ID { return false, NO_ID, -1, NO_ID; }
    if (vd.flags & VF_ISPARAM) != 0 {
        if g_ast_types[vt as i64].kind == TY_REF {
            if (g_ast_types[vt as i64].flags & TYF_CONST) == 0 { return false, NO_ID, -1, NO_ID; }
            vt = g_ast_types[vt as i64].sub;
        }
        if vt == NO_ID || g_ast_types[vt as i64].kind != TY_STRUCT { return false, NO_ID, -1, NO_ID; }
        let st_id = g_ast_types[vt as i64].sub;
        if st_id == NO_ID || st_id >= g_ast_structs.len || g_ast_structs[st_id as i64].invs_len == 0 {
            return false, NO_ID, -1, NO_ID;
        }
        return true, vid, g_tc_naux[dot_nid as i64] as i32, dt;
    }
    if g_ast_types[vt as i64].kind != TY_STRUCT {
        return false, NO_ID, -1, NO_ID;
    }
    return true, vid, g_tc_naux[dot_nid as i64] as i32, dt;
}

fn bce_field_base(vid: u32, fidx: i32, tid: u32) -> BceBase {
    let id = bce_field_id(vid, fidx, tid);
    return BceBase { kind: BK_FIELD, id: id, gen: bce_gen_get(g_bf_fgen[..], id) };
}

fn bce_bump_field(fid: i32) {
    let vid = g_bce_fields[fid as i64].vid;
    if !bce_is_fresh(vid) { g_bce_anybump = true; }
    g_bce_nextgen += 1;
    bce_gen_set(g_bf_fgen, fid, g_bce_nextgen);
}

fn bce_invalidate_struct_fields(vid: u32) {
    if !bce_vf_has(vid, BVF_SF) { return; }
    var cur = g_bce_sf_head[vid as i64];
    while cur >= 0 {
        if g_bce_mode == BM_RECORD && cur < g_bce_fieldinvs.len {
            g_bce_fieldinvs[cur as i64].has = true;
            g_bce_fieldinvs[cur as i64].ge0 = false;
            g_bce_fieldinvs[cur as i64].has_ub = false;
        }
        bce_bump_field(cur);
        cur = g_bce_fields[cur as i64].next_var;
    }
}

fn bce_record_field_set(fid: i32, t: BceTerm, isdecl: bool) {
    if g_bce_mode != BM_RECORD || fid < 0 || fid >= g_bce_fieldinvs.len { return; }
    let fty = g_bce_fields[fid as i64].type_id;
    let exact = bce_no_wrap(t, g_ast_types[fty as i64].storage);
    if !g_bce_fieldinvs[fid as i64].has {
        if !isdecl {
            g_bce_fieldinvs[fid as i64].has = true;
            g_bce_fieldinvs[fid as i64].ge0 = false;
            g_bce_fieldinvs[fid as i64].has_ub = false;
            return;
        }
        g_bce_fieldinvs[fid as i64].has = true;
        g_bce_fieldinvs[fid as i64].ge0 = exact && bce_query(bce_zero(), t.b, t.off);
        let d = if exact { bce_dist(t.b, bce_zero()) } else { BCE_INF };
        let ub = if d == BCE_INF { BCE_INF } else { bce_sat_add(d, t.off) };
        let ok_ub = ub != BCE_INF && ub >= 0 && ub < BCE_LENMAX;
        g_bce_fieldinvs[fid as i64].has_ub = ok_ub;
        g_bce_fieldinvs[fid as i64].ub = if ok_ub { ub } else { 0 };
        return;
    }
    g_bce_fieldinvs[fid as i64].ge0 = g_bce_fieldinvs[fid as i64].ge0 && exact && bce_query(bce_zero(), t.b, t.off);
    let d = if exact { bce_dist(t.b, bce_zero()) } else { BCE_INF };
    let ub = if d == BCE_INF { BCE_INF } else { bce_sat_add(d, t.off) };
    if ub == BCE_INF || ub >= BCE_LENMAX {
        g_bce_fieldinvs[fid as i64].has_ub = false;
    } else if g_bce_fieldinvs[fid as i64].has_ub && ub > g_bce_fieldinvs[fid as i64].ub {
        g_bce_fieldinvs[fid as i64].ub = ub;
    }
}

// ============================================================================
// Effects Target Classification & Recording
// ============================================================================

fn bce_owner_target(vid: u32) -> BceTarget {
    if vid == NO_ID || vid >= g_tc_vars.len { return BceTarget { kind: TG_OPAQUE }; }
    if (g_tc_vars[vid as i64].flags & VF_ISGLOBAL) != 0 || !bce_is_own(vid) {
        return BceTarget { kind: TG_VAR, vid: vid };
    }
    return BceTarget { kind: TG_OWN, vid: vid };
}

fn bce_ult_target(k: u8, u: u32) -> BceTarget {
    if k == UK_STATIC { return BceTarget { kind: TG_NONE }; }
    if k == UK_OWNED { return bce_owner_target(u); }
    if u != NO_ID { return BceTarget { kind: TG_CLASS, vid: u }; }
    return BceTarget { kind: TG_OPAQUE };
}

fn bce_chain_ult(nid: u32, slot: bool) -> u8, u32 {
    var cur = nid;
    while cur != NO_ID {
        let cn = g_ast_nodes[cur as i64];
        if cn.kind == NK_IDENT {
            let vid = g_tc_nsym[cur as i64];
            if vid == NO_ID { return UK_OPAQUE, NO_ID; }
            return bce_ult_of(vid, slot && cur == nid);
        }
        var obj = NO_ID;
        if cn.kind == NK_DOT || cn.kind == NK_INDEX { obj = cn.a; }
        else { return UK_OPAQUE, NO_ID; }
        if (cur != nid || !slot) && bce_reads_stored_ref(cur) { return UK_OPAQUE, NO_ID; }
        cur = obj;
    }
    return UK_OPAQUE, NO_ID;
}

fn bce_expr_target(nid: u32, slot: bool) -> BceTarget {
    let k, u = bce_chain_ult(nid, slot);
    return bce_ult_target(k, u);
}

fn bce_arg_target(a: u32) -> BceTarget {
    if a == NO_ID { return BceTarget { kind: TG_OPAQUE }; }
    let n = g_ast_nodes[a as i64];
    if n.kind == NK_UNARY && n.op == TK_BITAND { return bce_expr_target(n.a, false); }
    if n.kind == NK_IDENT { return bce_expr_target(a, false); }
    if n.kind == NK_SLICEEXPR { return bce_expr_target(n.a, false); }
    if n.kind == NK_ARRAYLIT || n.kind == NK_STRLIT { return BceTarget { kind: TG_NONE }; }
    return BceTarget { kind: TG_OPAQUE };
}

fn bce_chain_of(nid: u32) -> BceChain {
    var ch = BceChain {};
    var midcross = false;
    var cur = nid;
    while cur != NO_ID {
        let cn = g_ast_nodes[cur as i64];
        if cn.kind == NK_IDENT {
            let root = g_tc_nsym[cur as i64];
            if root == NO_ID || root >= g_tc_vars.len { return ch; }
            let rty = g_tc_vars[root as i64].type_id;
            let rootref = rty != NO_ID && g_ast_types[rty as i64].kind == TY_REF;
            ch.root = root;
            ch.anycross = midcross || rootref;
            ch.rootonlycross = rootref && !midcross;
            ch.kind = CH_OK;
            return ch;
        }
        if bce_dot_is_field(cur) {
            if cur != nid && bce_reads_stored_ref(cur) { midcross = true; }
            cur = cn.a;
            continue;
        }
        if cn.kind == NK_INDEX {
            ch.kind = CH_INDEX;
            return ch;
        }
        return ch;
    }
    return ch;
}

fn bce_eff_add_i32(arr: i32[>..<]&, val: i32) {
    var i: i64 = 0;
    while i < arr.len { if arr[i] == val { return; } i += 1; }
    arr.push(val);
}

fn bce_eff_add_u32(arr: u32[>..<]&, val: u32) {
    var i: i64 = 0;
    while i < arr.len { if arr[i] == val { return; } i += 1; }
    arr.push(val);
}

fn bce_note_class(into: i32[>..<]&, opaque: bool&, cls: u32) {
    if !bce_vf_has(cls, BVF_CLS) {
        opaque = true;
        return;
    }
    var cur = g_bce_cls_head[cls as i64];
    if cur < 0 { opaque = true; return; }
    while cur >= 0 {
        let nd = g_bce_cls_pool[cur as i64];
        bce_eff_add_i32(into, nd.val);
        cur = nd.next;
    }
}

fn bce_note_storage(t: BceTarget) {
    if !g_bce_eff_on { return; }
    if t.kind == TG_VAR { bce_eff_add_u32(g_bce_eff_cur_v, t.vid); }
    else if t.kind == TG_CLASS { bce_note_class(g_bce_eff_cur_p, g_bce_eff_cur_op, t.vid); }
    else if t.kind == TG_OPAQUE { g_bce_eff_cur_op = true; }
}

fn bce_note_int(t: BceTarget) {
    if !g_bce_eff_on { return; }
    if t.kind == TG_VAR { bce_eff_add_u32(g_bce_eff_cur_iv, t.vid); }
    else if t.kind == TG_CLASS { bce_note_class(g_bce_eff_cur_ip, g_bce_eff_cur_iop, t.vid); }
    else if t.kind == TG_OPAQUE { g_bce_eff_cur_iop = true; }
}

fn bce_handed_apart(pid: i32, vid: u32) -> bool {
    let p = g_bce_places[pid as i64];
    return p.ultkind == UK_OPAQUE && p.ultv != NO_ID && bce_is_own_class(p.ultv) &&
           bce_owner_target(vid).kind == TG_OWN;
}

// ============================================================================
// Kills & Aliasing Engine
// ============================================================================

fn bce_bump_var(vid: u32, bridge: bool) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    if !bce_is_fresh(vid) { g_bce_anybump = true; }
    let old = bce_var_base(vid);
    g_bce_nextgen += 1;
    bce_gen_set(g_bf_vgen, vid as i32, g_bce_nextgen);
    if g_bce_ks_active && g_bce_ks_use_vk && g_bce_ks_vk_mark[vid as i64] != g_bce_ks_vk_ep {
        g_bce_ks_vk_mark[vid as i64] = g_bce_ks_vk_ep;
        g_bce_ks_vk_list.push(vid);
    }
    if !bridge { return; }
    if bce_vf_has(vid, BVF_MONO_POS) { bce_add_fact_b(old, bce_var_base(vid), 0); }
    else if bce_vf_has(vid, BVF_MONO_NEG) { bce_add_fact_b(bce_var_base(vid), old, 0); }
}

fn bce_bump_place(pid: i32, dir: i32, rebind: bool) {
    let p = g_bce_places[pid as i64];
    if !bce_is_fresh(p.rootv) { g_bce_anybump = true; }
    let old = bce_len_base(pid);
    g_bce_nextgen += 1;
    bce_pgen_set(pid, g_bce_nextgen);
    if g_bce_ks_active {
        if g_bce_ks_use_k && g_bce_ks_k_mark[pid as i64] != g_bce_ks_k_ep {
            g_bce_ks_k_mark[pid as i64] = g_bce_ks_k_ep;
            g_bce_ks_k_list.push(pid);
        }
        if rebind {
            if g_bce_ks_use_rb && g_bce_ks_rb_mark[pid as i64] != g_bce_ks_rb_ep {
                g_bce_ks_rb_mark[pid as i64] = g_bce_ks_rb_ep;
                g_bce_ks_rb_list.push(pid);
            }
        } else if dir <= 0 {
            if g_bce_ks_use_sh && g_bce_ks_sh_mark[pid as i64] != g_bce_ks_sh_ep {
                g_bce_ks_sh_mark[pid as i64] = g_bce_ks_sh_ep;
                g_bce_ks_sh_list.push(pid);
            }
        }
    }
    if dir == 0 || !bce_mentioned(old) { return; }
    let nw = BceBase { kind: BK_LEN, id: pid, gen: g_bce_nextgen };
    if dir > 0 { bce_add_fact_b(old, nw, 0); }
    else { bce_add_fact_b(nw, old, 0); }
}

fn bce_exact_len_step(pid: i32, delta: i64) {
    if g_bce_mode == BM_KILLS {
        bce_bump_place(pid, if delta >= 0 { 1 } else { -1 }, false);
        return;
    }
    let old = bce_len_base(pid);
    g_bce_nextgen += 1;
    bce_pgen_set(pid, g_bce_nextgen);
    let nw = BceBase { kind: BK_LEN, id: pid, gen: g_bce_nextgen };
    bce_add_fact_b(nw, old, delta);
    bce_add_fact_b(old, nw, bce_sat_sub(0, delta));
}

fn bce_exact_len_is(pid: i32, t: BceTerm) {
    if g_bce_mode == BM_KILLS || !t.ok { return; }
    let lb = bce_len_base(pid);
    bce_add_fact_b(lb, t.b, t.off);
    bce_add_fact_b(t.b, lb, bce_sat_sub(0, t.off));
    bce_quot_back(t);
}

fn bce_affected_by_write(ppid: i32, recvpid: i32, tk: u8, tu: u32, chainroot: u32) -> bool {
    let p = g_bce_places[ppid as i64];
    if p.ultkind == UK_STATIC { return false; }
    if chainroot != NO_ID && p.rootv == chainroot { return true; }
    if recvpid >= 0 {
        if ppid == recvpid { return true; }
        let r = g_bce_places[recvpid as i64];
        if r.ultkind == UK_OWNED {
            if p.ultkind == UK_OWNED && p.ultv == r.ultv {
                return p.refcrossed || r.refcrossed;
            }
            return p.ultkind == UK_OPAQUE && bce_reach(r.ultv) && !bce_handed_apart(ppid, r.ultv);
        }
        return bce_reach(p.rootv) || (if p.ultkind == UK_OWNED { bce_reach(p.ultv) } else { true });
    }
    if tk == UK_OWNED {
        if p.rootv == tu { return true; }
        if p.ultkind == UK_OWNED && p.ultv == tu { return true; }
        return p.ultkind == UK_OPAQUE && bce_reach(tu) && !bce_handed_apart(ppid, tu);
    }
    return bce_reach(p.rootv) || (if p.ultkind == UK_OWNED { bce_reach(p.ultv) } else { true });
}

fn bce_other_array_cls(pid: i32, only: u32, only_cls: u32) -> bool {
    if only == NO_ID { return false; }
    let p = g_bce_places[pid as i64];
    if p.arr == NO_ID { return false; }
    if p.arr == only { return false; }
    if p.arr_cls >= 2 && only_cls >= 2 { return p.arr_cls != only_cls; }
    return bce_distinct_types_slow(p.arr, only);
}

fn bce_other_array(pid: i32, only: u32) -> bool {
    if only == NO_ID { return false; }
    let p = g_bce_places[pid as i64];
    if p.arr == NO_ID || p.arr == only { return false; }
    let oc = bce_ty_cls(only);
    if p.arr_cls >= 2 && oc >= 2 { return p.arr_cls != oc; }
    return bce_distinct_types_slow(p.arr, only);
}

fn bce_next_kill_ep() -> u32 {
    g_bce_kill_ep += 1;
    if g_bce_kill_ep == 0 {
        var z: i64 = 0;
        while z < g_bce_kill_mark.len { g_bce_kill_mark[z] = 0; z += 1; }
        g_bce_kill_ep = 1;
    }
    return g_bce_kill_ep;
}

fn bce_storage_write_kill(tk: u8, tu: u32, chainroot: u32, only: u32) {
    bce_note_storage(bce_ult_target(tk, tu));
    if g_bce_pl_nonstatic.len == 0 { return; }
    if tk == UK_OWNED {
        let ep = bce_next_kill_ep();
        if chainroot != NO_ID && bce_vf_has(chainroot, BVF_PL) {
            var cur = g_bce_pl_head[chainroot as i64];
            while cur >= 0 {
                let p = g_bce_places[cur as i64];
                if g_bce_kill_mark[cur as i64] != ep {
                    g_bce_kill_mark[cur as i64] = ep;
                    if p.ultkind != UK_STATIC && !bce_other_array(cur, only) {
                        bce_bump_place(cur, 0, false);
                    }
                }
                cur = p.next_root;
            }
        }
        if tu != NO_ID && tu != chainroot && bce_vf_has(tu, BVF_PL) {
            var cur = g_bce_pl_head[tu as i64];
            while cur >= 0 {
                let p = g_bce_places[cur as i64];
                if g_bce_kill_mark[cur as i64] != ep {
                    g_bce_kill_mark[cur as i64] = ep;
                    if p.ultkind != UK_STATIC && !bce_other_array(cur, only) {
                        bce_bump_place(cur, 0, false);
                    }
                }
                cur = p.next_root;
            }
        }
        if tu != NO_ID && bce_vf_has(tu, BVF_PL_ULT) {
            var cur = g_bce_pl_ult_head[tu as i64];
            while cur >= 0 {
                let p = g_bce_places[cur as i64];
                if g_bce_kill_mark[cur as i64] != ep {
                    g_bce_kill_mark[cur as i64] = ep;
                    if !bce_other_array(cur, only) {
                        bce_bump_place(cur, 0, false);
                    }
                }
                cur = p.next_ult;
            }
        }
        if g_bce_pl_opaque.len > 0 && bce_reach(tu) {
            var oi: i64 = 0;
            while oi < g_bce_pl_opaque.len {
                let pid = g_bce_pl_opaque[oi];
                if g_bce_kill_mark[pid as i64] != ep {
                    g_bce_kill_mark[pid as i64] = ep;
                    if !bce_other_array(pid, only) && !bce_handed_apart(pid, tu) {
                        bce_bump_place(pid, 0, false);
                    }
                }
                oi += 1;
            }
        }
        return;
    }
    var i: i64 = 0;
    while i < g_bce_pl_nonstatic.len {
        let pid = g_bce_pl_nonstatic[i];
        if !bce_other_array(pid, only) && bce_affected_by_write(pid, -1, tk, tu, chainroot) {
            bce_bump_place(pid, 0, false);
        }
        i += 1;
    }
}

fn bce_slot_write_kill(tk: u8, tu: u32) {
    if tk == UK_STATIC { return; }
    bce_note_storage(bce_ult_target(tk, tu));
    if g_bce_pl_slice_ns.len == 0 { return; }
    var i: i64 = 0;
    while i < g_bce_pl_slice_ns.len {
        let pid = g_bce_pl_slice_ns[i];
        if bce_affected_by_write(pid, -1, tk, tu, NO_ID) {
            bce_bump_place(pid, 0, false);
        }
        i += 1;
    }
}

fn bce_rebind_kill(root: u32) {
    bce_note_storage(bce_owner_target(root));
    if bce_vf_has(root, BVF_PL) {
        var cur = g_bce_pl_head[root as i64];
        while cur >= 0 {
            let nxt = g_bce_places[cur as i64].next_root;
            bce_bump_place(cur, 0, true);
            cur = nxt;
        }
    }
    var w: i64 = 0;
    var r: i64 = 0;
    while r < g_bf_lest.len {
        let vid = g_bf_lest[r] as u32;
        var drop = false;
        if bce_vf_has(vid, BVF_LELEN) {
            let loff = g_bce_lelen_off[vid as i64];
            let llen = g_bce_lelen_len[vid as i64];
            var k: u32 = 0;
            while k < llen {
                let pid = g_bce_lelen_pool[(loff + k) as i64].pid;
                if g_bce_places[pid as i64].rootv == root { drop = true; break; }
                k += 1;
            }
        }
        if !drop {
            g_bf_lest[w] = g_bf_lest[r];
            w += 1;
        }
        r += 1;
    }
    if g_bf_lest.len > w { g_bf_lest.pop_n(g_bf_lest.len - w); }
}

fn bce_ref_slot_write_kill(tk: u8, tu: u32, chainroot: u32) {
    if tk == UK_STATIC { return; }
    bce_note_storage(bce_ult_target(tk, tu));
    if g_bce_pl_readsref_ns.len == 0 { return; }
    var i: i64 = 0;
    while i < g_bce_pl_readsref_ns.len {
        let pid = g_bce_pl_readsref_ns[i];
        if bce_affected_by_write(pid, -1, tk, tu, chainroot) {
            bce_bump_place(pid, 0, false);
        }
        i += 1;
    }
}

fn bce_element_write_kill(tk: u8, tu: u32) {
    if tk == UK_STATIC { return; }
    bce_note_storage(bce_ult_target(tk, tu));
    if g_bce_pl_elem_ns.len == 0 { return; }
    var i: i64 = 0;
    while i < g_bce_pl_elem_ns.len {
        let pid = g_bce_pl_elem_ns[i];
        if bce_affected_by_write(pid, -1, tk, tu, NO_ID) {
            bce_bump_place(pid, 0, false);
        }
        i += 1;
    }
}

fn bce_element_lval_kill(lval: u32) {
    let k, u = bce_chain_ult(lval, true);
    if k == UK_OPAQUE && u == NO_ID { bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, NO_ID); }
    else { bce_element_write_kill(k, u); }
}

fn bce_kill_reachable_ints() {
    var i: i64 = 0;
    while i < g_bce_intvars_list.len {
        let vid = g_bce_intvars_list[i];
        if bce_reach(vid) { bce_bump_var(vid, true); }
        i += 1;
    }
}

fn bce_opaque_int_write_kill() {
    bce_note_int(BceTarget { kind: TG_OPAQUE });
    bce_kill_reachable_ints();
}

fn bce_kill_by_call() {
    bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, NO_ID);
    bce_opaque_int_write_kill();
}

fn bce_kill_rendering() {
    bce_note_storage(BceTarget { kind: TG_OPAQUE });
    bce_note_int(BceTarget { kind: TG_OPAQUE });
    var i: i64 = 0;
    while i < g_bce_places.len { bce_bump_place(i as i32, 0, false); i += 1; }
    i = 0;
    while i < g_bce_intvars_list.len { bce_bump_var(g_bce_intvars_list[i], true); i += 1; }
}

fn bce_grow_shrink_kill(recv: u32, dir: i32, exact: i64, alloc: bool) -> i32 {
    if recv != NO_ID { bce_note_storage(bce_expr_target(recv, false)); }
    var pid: i32 = -1;
    var failidx = false;
    var crossed = false;
    if recv != NO_ID {
        let p, fi, cr = bce_place_of_ex(recv, NO_ID);
        pid = p;
        failidx = fi;
        crossed = cr;
    }
    var rt = if recv != NO_ID { bce_node_ty(recv) } else { NO_ID };
    if rt != NO_ID && g_ast_types[rt as i64].kind == TY_REF { rt = g_ast_types[rt as i64].sub; }
    if rt != NO_ID && g_ast_types[rt as i64].kind != TY_ARRAY { rt = NO_ID; }
    if pid < 0 && failidx && !crossed {
        bce_element_lval_kill(recv);
        return -1;
    }
    if g_bce_pl_lenmut_ns.len > 0 {
        let rt_cls = if rt != NO_ID { bce_ty_cls(rt) } else { 1 };
        if pid >= 0 && g_bce_places[pid as i64].ultkind == UK_OWNED {
            let r = g_bce_places[pid as i64];
            let ep = bce_next_kill_ep();
            g_bce_kill_mark[pid as i64] = ep;
            if r.lenmut {
                if exact != BCE_MIN_I64 { bce_exact_len_step(pid, exact); }
                else { bce_bump_place(pid, dir, false); }
            }
            if r.ultv != NO_ID && bce_vf_has(r.ultv, BVF_PL_ULT) {
                var cur = g_bce_pl_ult_head[r.ultv as i64];
                while cur >= 0 {
                    let p = g_bce_places[cur as i64];
                    if g_bce_kill_mark[cur as i64] != ep {
                        g_bce_kill_mark[cur as i64] = ep;
                        if p.lenmut && (p.refcrossed || r.refcrossed) && !bce_other_array_cls(cur, rt, rt_cls) {
                            bce_bump_place(cur, dir, false);
                        }
                    }
                    cur = p.next_ult;
                }
            }
            if g_bce_pl_opaque.len > 0 && bce_reach(r.ultv) {
                var oi: i64 = 0;
                while oi < g_bce_pl_opaque.len {
                    let ipid = g_bce_pl_opaque[oi];
                    if g_bce_kill_mark[ipid as i64] != ep {
                        g_bce_kill_mark[ipid as i64] = ep;
                        let p = g_bce_places[ipid as i64];
                        if p.lenmut && !bce_other_array_cls(ipid, rt, rt_cls) && !bce_handed_apart(ipid, r.ultv) {
                            bce_bump_place(ipid, dir, false);
                        }
                    }
                    oi += 1;
                }
            }
        } else {
            var i: i64 = 0;
            while i < g_bce_pl_lenmut_ns.len {
                let ipid = g_bce_pl_lenmut_ns[i];
                if ipid == pid || !bce_other_array_cls(ipid, rt, rt_cls) {
                    if bce_affected_by_write(ipid, pid, UK_OPAQUE, NO_ID, NO_ID) {
                        if ipid == pid && exact != BCE_MIN_I64 { bce_exact_len_step(pid, exact); }
                        else { bce_bump_place(ipid, dir, false); }
                    }
                }
                i += 1;
            }
        }
    }
    if rt != NO_ID && bce_holds_len(g_ast_types[rt as i64].sub, false, true, 0) &&
       (alloc || (dir >= 0 && g_ast_types[rt as i64].akind == AK_LIMITED)) {
        let k, u = bce_chain_ult(recv, false);
        bce_element_write_kill(k, u);
    }
    return pid;
}

fn bce_kill_place_write(recvpid: i32, only: u32) {
    if g_bce_pl_nonstatic.len == 0 { return; }
    if recvpid >= 0 && g_bce_places[recvpid as i64].ultkind == UK_OWNED {
        let r = g_bce_places[recvpid as i64];
        let ep = bce_next_kill_ep();
        g_bce_kill_mark[recvpid as i64] = ep;
        if !bce_other_array(recvpid, only) { bce_bump_place(recvpid, 0, false); }
        if r.ultv != NO_ID && bce_vf_has(r.ultv, BVF_PL_ULT) {
            var cur = g_bce_pl_ult_head[r.ultv as i64];
            while cur >= 0 {
                let p = g_bce_places[cur as i64];
                if g_bce_kill_mark[cur as i64] != ep {
                    g_bce_kill_mark[cur as i64] = ep;
                    if (p.refcrossed || r.refcrossed) && !bce_other_array(cur, only) {
                        bce_bump_place(cur, 0, false);
                    }
                }
                cur = p.next_ult;
            }
        }
        if g_bce_pl_opaque.len > 0 && bce_reach(r.ultv) {
            var oi: i64 = 0;
            while oi < g_bce_pl_opaque.len {
                let pid = g_bce_pl_opaque[oi];
                if g_bce_kill_mark[pid as i64] != ep {
                    g_bce_kill_mark[pid as i64] = ep;
                    if !bce_other_array(pid, only) && !bce_handed_apart(pid, r.ultv) {
                        bce_bump_place(pid, 0, false);
                    }
                }
                oi += 1;
            }
        }
        return;
    }
    var i: i64 = 0;
    while i < g_bce_pl_nonstatic.len {
        let pid = g_bce_pl_nonstatic[i];
        if !bce_other_array(pid, only) && bce_affected_by_write(pid, recvpid, UK_OPAQUE, NO_ID, NO_ID) {
            bce_bump_place(pid, 0, false);
        }
        i += 1;
    }
}

fn bce_kill_class_write(cls: u32, only: u32) {
    if g_bce_pl_nonstatic.len == 0 { return; }
    let own = bce_is_own_class(cls);
    var i: i64 = 0;
    while i < g_bce_pl_nonstatic.len {
        let pid = g_bce_pl_nonstatic[i];
        if !bce_other_array(pid, only) {
            let p = g_bce_places[pid as i64];
            let hit = if own {
                p.ultkind == UK_OPAQUE || (p.ultkind == UK_OWNED && bce_owner_target(p.ultv).kind == TG_VAR)
            } else {
                bce_affected_by_write(pid, -1, UK_OPAQUE, NO_ID, NO_ID)
            };
            if hit { bce_bump_place(pid, 0, false); }
        }
        i += 1;
    }
}

fn bce_arg_slot(a: u32, lv: u32) -> u8, u32 {
    let ln = g_ast_nodes[lv as i64];
    if ln.kind == NK_IDENT {
        let vid = g_tc_nsym[lv as i64];
        if vid != NO_ID { return bce_ult_of(vid, true); }
    } else if lv != a {
        let lt = bce_node_ty(lv);
        if lt != NO_ID && g_ast_types[lt as i64].kind == TY_SLICE {
            return bce_chain_ult(lv, true);
        }
    }
    return UK_OPAQUE, NO_ID;
}

fn bce_kill_slice_arg(a: u32, lv: u32) -> bool {
    let t = bce_node_ty(a);
    let st = if bce_is_slice_ref(t) { g_ast_types[t as i64].sub } else { t };
    if st == NO_ID || g_ast_types[st as i64].kind != TY_SLICE { return false; }
    let lk = g_ast_nodes[lv as i64].kind;
    if lk == NK_ARRAYLIT || lk == NK_STRLIT { return true; }
    if st != t {
        let k, u = bce_arg_slot(a, lv);
        bce_slot_write_kill(k, u);
    }
    let sub = g_ast_types[st as i64].sub;
    let lens = bce_holds_len(sub, false, true, 0);
    let refs = bce_holds_ref(sub);
    if lens || refs {
        let k, u = bce_chain_ult(lv, false);
        if lens { bce_element_write_kill(k, u); }
        if refs { bce_ref_slot_write_kill(k, u, NO_ID); }
    }
    return true;
}

fn bce_kill_arg_storage(a: u32) {
    if a == NO_ID { bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, NO_ID); return; }
    var lv = a;
    let an = g_ast_nodes[a as i64];
    if an.kind == NK_UNARY && an.op == TK_BITAND { lv = an.a; }
    let lvk = g_ast_nodes[lv as i64].kind;
    if lvk != NK_SLICEEXPR && bce_kill_slice_arg(a, lv) { return; }
    let t = bce_arg_target(a);
    bce_note_storage(t);
    var at = bce_node_ty(lv);
    if at != NO_ID && g_ast_types[at as i64].kind == TY_REF { at = g_ast_types[at as i64].sub; }
    let sub = if at != NO_ID && g_ast_types[at as i64].kind == TY_ARRAY { g_ast_types[at as i64].sub } else { NO_ID };
    let only = if sub != NO_ID && !bce_holds_len(sub, true, true, 0) { at } else { NO_ID };
    if t.kind == TG_NONE { return; }
    if t.kind == TG_OWN || t.kind == TG_VAR {
        let pid = if lvk == NK_SLICEEXPR { -1 } else { bce_place_of(lv) };
        if pid >= 0 { bce_kill_place_write(pid, only); }
        else { bce_storage_write_kill(UK_OWNED, t.vid, t.vid, only); }
        return;
    }
    if t.kind == TG_CLASS {
        bce_kill_class_write(t.vid, only);
        return;
    }
    bce_storage_write_kill(UK_OPAQUE, NO_ID, NO_ID, only);
}

// ============================================================================
// Variable Writes & Invariant Recording
// ============================================================================

fn bce_record_shift(vid: u32, c: i64) {
    let cid = bce_cand_of(vid);
    if cid < 0 { return; }
    let ci = cid as i64;
    let lo, hi = bce_int_range(g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage);
    let old_ge0 = g_bce_cands[ci].ge0;
    let old_len = g_bce_cands[ci].le_len;
    if c > 0 {
        let nowrap = bce_query(bce_var_base(vid), bce_zero(), bce_max_before_add(hi, c));
        g_bce_cands[ci].wrapfree = g_bce_cands[ci].wrapfree && nowrap;
        g_bce_cands[ci].ge0 = g_bce_cands[ci].ge0 && nowrap;
        let loff = g_bce_cands[ci].le_off;
        var w: u32 = 0;
        var r: u32 = 0;
        while r < g_bce_cands[ci].le_len {
            let po = g_bce_cand_le[(loff + r) as i64];
            if bce_query(bce_var_base(vid), bce_len_base(po.pid), bce_sat_sub(po.c, c)) {
                g_bce_cand_le[(loff + w) as i64] = po;
                w += 1;
            }
            r += 1;
        }
        g_bce_cands[ci].le_len = w;
    } else if c < 0 {
        let nowrap = bce_query(bce_zero(), bce_var_base(vid), bce_sat_sub(c, lo));
        g_bce_cands[ci].wrapfree = g_bce_cands[ci].wrapfree && nowrap;
        g_bce_cands[ci].ge0 = g_bce_cands[ci].ge0 && bce_query(bce_zero(), bce_var_base(vid), c);
        if !nowrap { g_bce_cands[ci].le_len = 0; }
    }
    if g_bce_cands[ci].declseen && (g_bce_cands[ci].ge0 != old_ge0 || g_bce_cands[ci].le_len < old_len) {
        g_bce_rec_dropped = true;
        if !g_bce_cands[ci].ge0 { bce_vf_clear_bit(vid, BVF_GE0); }
        if g_bce_cands[ci].le_len < old_len { bce_vf_clear_bit(vid, BVF_LELEN); }
    }
}

var g_bce_tmp_le: BcePidOff[>..<] = [];

fn bce_record_set(vid: u32, t: BceTerm, isdecl: bool) {
    let cid = bce_cand_of(vid);
    if cid < 0 { return; }
    let ci = cid as i64;
    let exact = bce_no_wrap(t, g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage);
    let was_decl = g_bce_cands[ci].declseen;
    if isdecl && !was_decl && g_bce_rec_pass == 0 {
        let base = g_bce_tmp_le.len;
        let loff = g_bce_cands[ci].le_off;
        var k: u32 = 0;
        while k < g_bce_cands[ci].le_len {
            let pid = g_bce_cand_le[(loff + k) as i64].pid;
            let d = if exact { bce_dist(t.b, bce_len_base(pid)) } else { BCE_INF };
            if d != BCE_INF {
                let need = bce_sat_add(d, t.off);
                if bce_small_off(need) {
                    g_bce_tmp_le.push(BcePidOff { pid: pid, c: if need > 0 { need } else { 0 } });
                    if need < 0 { g_bce_tmp_le.push(BcePidOff { pid: pid, c: -1 }); }
                }
            }
            k += 1;
        }
        let nlen = (g_bce_tmp_le.len - base) as u32;
        // Allocate fresh slice in g_bce_cand_le so expansion up to 16 never overwrites neighbors
        let new_off = g_bce_cand_le.len as u32;
        var j: u32 = 0;
        while j < nlen {
            g_bce_cand_le.push(g_bce_tmp_le[base + j]);
            j += 1;
        }
        g_bce_tmp_le.pop_n(g_bce_tmp_le.len - base);
        g_bce_cands[ci].le_off = new_off;
        g_bce_cands[ci].le_len = nlen;
    }
    let old_ge0 = g_bce_cands[ci].ge0;
    let old_len = g_bce_cands[ci].le_len;
    if isdecl { g_bce_cands[ci].declseen = true; }
    g_bce_cands[ci].ge0 = g_bce_cands[ci].ge0 && exact && bce_query(bce_zero(), t.b, t.off);
    let loff2 = g_bce_cands[ci].le_off;
    var w: u32 = 0;
    var r: u32 = 0;
    while r < g_bce_cands[ci].le_len {
        let po = g_bce_cand_le[(loff2 + r) as i64];
        if exact && bce_query(t.b, bce_len_base(po.pid), bce_sat_sub(po.c, t.off)) {
            g_bce_cand_le[(loff2 + w) as i64] = po;
            w += 1;
        }
        r += 1;
    }
    g_bce_cands[ci].le_len = w;
    if was_decl && (g_bce_cands[ci].ge0 != old_ge0 || w < old_len) {
        g_bce_rec_dropped = true;
        if !g_bce_cands[ci].ge0 { bce_vf_clear_bit(vid, BVF_GE0); }
        if w < old_len { bce_vf_clear_bit(vid, BVF_LELEN); }
    } else if isdecl && !was_decl && !g_bce_seedglobals {
        if g_bce_cands[ci].ge0 { let _ = bce_vf_set(vid, BVF_GE0); }
        if w > 0 {
            let vi = vid as i64;
            let po_off = g_bce_lelen_pool.len as u32;
            var pk: u32 = 0;
            while pk < w {
                g_bce_lelen_pool.push(g_bce_cand_le[(loff2 + pk) as i64]);
                pk += 1;
            }
            g_bce_lelen_off[vi] = po_off;
            g_bce_lelen_len[vi] = w;
            let _ = bce_vf_set(vid, BVF_LELEN);
        }
    }
}

fn bce_record_set_dir(vid: u32, t: BceTerm) {
    let cid = bce_cand_of(vid);
    if cid < 0 { return; }
    let ci = cid as i64;
    let exact = t.ok && bce_no_wrap(t, g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage);
    g_bce_cands[ci].setdec = g_bce_cands[ci].setdec && exact &&
                             bce_query(t.b, bce_var_base(vid), bce_sat_sub(0, t.off));
    g_bce_cands[ci].setinc = g_bce_cands[ci].setinc && exact &&
                             bce_query(bce_var_base(vid), t.b, t.off);
}

fn bce_materialize(vid: u32) {
    if g_bce_mode != BM_JUDGE { return; }
    let vb = bce_var_base(vid);
    if bce_ge0(vid) { bce_add_fact_b(bce_zero(), vb, 0); }
    if bce_vf_has(vid, BVF_LELEN) {
        let loff = g_bce_lelen_off[vid as i64];
        let llen = g_bce_lelen_len[vid as i64];
        var k: u32 = 0;
        while k < llen {
            let po = g_bce_lelen_pool[(loff + k) as i64];
            if bce_lelen_holds(vb, vid, po.pid) {
                bce_add_fact_b(vb, bce_len_base(po.pid), po.c);
            }
            k += 1;
        }
    }
}

fn bce_state_lelen(vid: u32) {
    if !bce_vf_has(vid, BVF_LELEN) { return; }
    bce_lest_remove(vid as i32);
    let vb = bce_var_base(vid);
    let loff = g_bce_lelen_off[vid as i64];
    let llen = g_bce_lelen_len[vid as i64];
    var k: u32 = 0;
    while k < llen {
        let po = g_bce_lelen_pool[(loff + k) as i64];
        if bce_is_rebound(po.pid) && !bce_query(vb, bce_len_base(po.pid), po.c) { return; }
        k += 1;
    }
    bce_lest_insert(vid as i32);
}

fn bce_shift_core(vid: u32, c: i64) {
    if !bce_small_off(c) { bce_bump_var(vid, false); return; }
    let lo, hi = bce_int_range(g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage);
    let ok = if c > 0 { bce_query(bce_var_base(vid), bce_zero(), bce_max_before_add(hi, c)) }
             else { bce_query(bce_zero(), bce_var_base(vid), bce_sat_sub(c, lo)) };
    if !ok { bce_bump_var(vid, true); return; }
    bce_materialize(vid);
    g_bce_nextgen += 1;
    let vb = bce_var_base(vid);
    var i:  i64 = 0;
    var wf: i64 = 0;
    var chg = false;
    while i < g_bf_facts.len {
        var f = g_bf_facts[i];
        let l = bce_base_eq(f.l, vb);
        let r = bce_base_eq(f.r, vb);
        if l != r {
            f.c = bce_sat_add(f.c, if l { c } else { -c });
            chg = true;
            if f.c >= BCE_INF {
                i += 1;
                continue;
            }
        }
        g_bf_facts[wf] = f;
        wf += 1;
        i += 1;
    }
    if wf < g_bf_facts.len { g_bf_facts.resize(wf); chg = true; }
    if chg { bce_bf_invalidate(); }
    var w: i64 = 0;
    var r: i64 = 0;
    while r < g_bf_lins.len {
        var ln = g_bf_lins[r];
        if bce_base_eq(ln.x.b, vb) { ln.x.off = bce_sat_sub(ln.x.off, c); }
        if bce_small_off(ln.x.off) {
            g_bf_lins[w] = ln;
            w += 1;
        }
        r += 1;
    }
    if g_bf_lins.len > w { g_bf_lins.pop_n(g_bf_lins.len - w); }
    var sw: i64 = 0;
    var sr: i64 = 0;
    while sr < g_bf_sums.len {
        let sm = g_bf_sums[sr];
        if !bce_base_eq(sm.a, vb) && !bce_base_eq(sm.b, vb) {
            g_bf_sums[sw] = sm;
            sw += 1;
        }
        sr += 1;
    }
    if g_bf_sums.len > sw { g_bf_sums.pop_n(g_bf_sums.len - sw); }
}

fn bce_shift_write(vid: u32, c: i64) {
    bce_note_int(bce_owner_target(vid));
    if g_bce_mode == BM_RECORD { bce_record_shift(vid, c); }
    if g_bce_mode == BM_KILLS { bce_bump_var(vid, true); return; }
    if c == 0 { return; }
    bce_shift_core(vid, c);
}

fn bce_step_write(vid: u32) {
    bce_note_int(bce_owner_target(vid));
    if g_bce_mode == BM_RECORD { bce_record_shift(vid, 1); }
    if g_bce_mode == BM_KILLS { bce_bump_var(vid, true); return; }
    let _, hi = bce_int_range(g_ast_types[g_tc_vars[vid as i64].type_id as i64].storage);
    let nowrap = bce_query(bce_var_base(vid), bce_zero(), bce_max_before_add(hi, 1));
    let old = bce_var_base(vid);
    bce_bump_var(vid, false);
    if !nowrap { return; }
    let nw = bce_var_base(vid);
    bce_add_fact_b(old, nw, 0);
    bce_add_fact_b(nw, old, 1);
}

fn bce_var_kill_write(vid: u32) {
    if bce_int_base_var(vid) { bce_note_int(bce_owner_target(vid)); }
    if g_bce_mode == BM_RECORD { bce_record_set(vid, BceTerm {}, false); }
    bce_bump_var(vid, false);
}

fn bce_kill_arg_int(a: u32) {
    if a == NO_ID { return; }
    var lv = a;
    let an = g_ast_nodes[a as i64];
    if an.kind == NK_UNARY && an.op == TK_BITAND { lv = an.a; }
    let ln = g_ast_nodes[lv as i64];
    if ln.kind == NK_IDENT {
        let vid = g_tc_nsym[lv as i64];
        if vid != NO_ID && vid < g_tc_vars.len {
            if bce_int_base_var(vid) {
                bce_note_int(bce_owner_target(vid));
                if g_bce_mode == BM_RECORD { bce_record_set(vid, BceTerm {}, false); }
                bce_bump_var(vid, true);
                return;
            }
            let vt = g_tc_vars[vid as i64].type_id;
            if vt == NO_ID || g_ast_types[vt as i64].kind != TY_REF { return; }
            let k, u = bce_ult_of(vid, false);
            if k == UK_STATIC { return; }
            if k == UK_OWNED {
                if bce_int_base_var(u) {
                    bce_note_int(bce_owner_target(u));
                    if g_bce_mode == BM_RECORD { bce_record_set(u, BceTerm {}, false); }
                    bce_bump_var(u, true);
                }
                return;
            }
            bce_note_int(bce_ult_target(k, u));
            bce_kill_reachable_ints();
            return;
        }
    }
    let t = bce_expr_target(lv, false);
    if t.kind == TG_OPAQUE || t.kind == TG_CLASS {
        bce_note_int(t);
        bce_kill_reachable_ints();
    }
}

fn bce_pointee_write_kill(lval: u32, pt: u32) {
    let slice = pt != NO_ID && g_ast_types[pt as i64].kind == TY_SLICE;
    var tk: u8  = UK_OPAQUE;
    var tu: u32 = NO_ID;
    let ln = g_ast_nodes[lval as i64];
    if ln.kind == NK_IDENT {
        let vid = g_tc_nsym[lval as i64];
        if vid != NO_ID {
            let k, u = bce_ult_of(vid, slice);
            tk = k;
            tu = u;
        }
    }
    if tk == UK_STATIC { return; }
    if slice {
        bce_slot_write_kill(tk, tu);
        return;
    }
    if bce_holds_len(pt, true, true, 0) { bce_storage_write_kill(tk, tu, NO_ID, NO_ID); }
    if pt != NO_ID && g_ast_types[pt as i64].kind == TY_INT {
        if tk == UK_OWNED {
            if tu != NO_ID && tu < g_tc_vars.len {
                let ut = g_tc_vars[tu as i64].type_id;
                if ut != NO_ID && g_ast_types[ut as i64].kind == TY_INT {
                    bce_note_int(bce_owner_target(tu));
                    if g_bce_mode == BM_RECORD { bce_record_set(tu, BceTerm {}, false); }
                    bce_bump_var(tu, false);
                }
            }
        } else {
            bce_note_int(bce_ult_target(tk, tu));
            var i: i64 = 0;
            while i < g_bce_intvars_list.len {
                let vid = g_bce_intvars_list[i];
                if bce_reach(vid) { bce_bump_var(vid, false); }
                i += 1;
            }
        }
    }
}

// ============================================================================
// Flow Meet (Join of two flow snapshots + optional Phi values)
// ============================================================================

fn bce_gens_max_into(dst: BceGen[>..<]&, a: const BceGen[:], b: const BceGen[:]) {
    dst.clear();
    var i: i64 = 0;
    var j: i64 = 0;
    while i < a.len || j < b.len {
        let ai: i32 = if i < a.len { a[i].id } else { 0x7FFFFFFF };
        let bj: i32 = if j < b.len { b[j].id } else { 0x7FFFFFFF };
        if ai < bj {
            dst.push(a[i]);
            i += 1;
        } else if bj < ai {
            dst.push(b[j]);
            j += 1;
        } else {
            let mg = if a[i].gen > b[j].gen { a[i].gen } else { b[j].gen };
            dst.push(BceGen { id: ai, gen: mg });
            i += 1;
            j += 1;
        }
    }
}

fn bce_bm_set_add(ep: u32[1024]&, bases: BceBase[1024]&, epoch: u32, x: BceBase) {
    var slot = bce_bf_hash_raw(x) & BF_MHT_MASK;
    var probes: i64 = 0;
    while probes < BF_MHT_SIZE {
        let si = slot as i64;
        if ep[si] != epoch {
            ep[si] = epoch;
            bases[si] = x;
            return;
        }
        if bce_base_eq(bases[si], x) { return; }
        slot = (slot + 1) & BF_MHT_MASK;
        probes += 1;
    }
}

fn bce_bm_set_has(ep: const u32[1024]&, bases: const BceBase[1024]&, epoch: u32, x: BceBase) -> bool {
    if x.kind == BK_ZERO { return true; }
    var slot = bce_bf_hash_raw(x) & BF_MHT_MASK;
    var probes: i64 = 0;
    while probes < BF_MHT_SIZE {
        let si = slot as i64;
        if ep[si] != epoch { return false; }
        if bce_base_eq(bases[si], x) { return true; }
        slot = (slot + 1) & BF_MHT_MASK;
        probes += 1;
    }
    return false;
}

fn bce_meet_to_add(x: BceBase) {
    var slot = bce_bf_hash_raw(x) & BF_MHT_MASK;
    var probes: i64 = 0;
    while probes < BF_MHT_SIZE {
        let si = slot as i64;
        if g_bm_to_ep[si] != g_bm_to_epoch {
            g_bm_to_ep[si] = g_bm_to_epoch;
            g_bm_to_base[si] = x;
            g_bm_to.push(x);
            return;
        }
        if bce_base_eq(g_bm_to_base[si], x) { return; }
        slot = (slot + 1) & BF_MHT_MASK;
        probes += 1;
    }
    g_bm_to.push(x);
}

fn bce_meet_current(x: BceBase) -> bool {
    if x.kind == BK_ZERO { return true; }
    if x.kind == BK_LEN { return x.gen == bce_pgen_get(x.id); }
    if x.kind == BK_VAR { return x.gen == bce_gen_get(g_bf_vgen[..], x.id); }
    if x.kind == BK_FIELD { return x.gen == bce_gen_get(g_bf_fgen[..], x.id); }
    return false;
}

fn bce_meet_implied(snap: BceFlowSnap, first: bool, phi_cnt: i64, out: i64[>..<]&) -> bool {
    out.clear();
    let saved = bce_flow_push();
    bce_flow_load(snap);
    var k: i64 = 0;
    while k < phi_cnt {
        let ph = g_bm_phis[k];
        let t = if first { ph.ta } else { ph.tb };
        if !(bce_base_eq(t.b, ph.p) && t.off == 0) {
            g_bf_facts.push(BceFact { l: ph.p, r: t.b, c: t.off });
            g_bf_facts.push(BceFact { l: t.b, r: ph.p, c: bce_sat_sub(0, t.off) });
        }
        k += 1;
    }
    // Build minimal constraint graph (facts + non-isolated targets only); isolated targets
    // not present in snap's facts are resolved in O(1) via precomputed Hub-0 axiom edges.
    var need_fwd = first;
    var need_rev = first;
    if !first {
        k = 0;
        while k < phi_cnt {
            if (g_bm_phi_mask[k] & 1) != 0 { need_fwd = true; }
            if (g_bm_phi_mask[k] & 2) != 0 { need_rev = true; }
            k += 1;
        }
    }
    let _ = bce_bf_build_graph(bce_zero(), g_bm_to_noniso[..], need_fwd, need_rev);
    let tcnt = g_bm_to.len;
    g_bm_to_idx.clear();
    var i: i64 = 0;
    while i < tcnt {
        g_bm_to_idx.push(bce_bf_find_node(g_bm_to[i]));
        i += 1;
    }
    var d0_fwd_ready = false;
    var d0_rev_ready = false;
    var has_neg0 = false;
    var full_built = false;
    var any_small = false;
    if first {
        g_bm_phi_mask.clear();
        k = 0;
        while k < phi_cnt { g_bm_phi_mask.push(0); k += 1; }
    }
    k = 0;
    while k < phi_cnt {
        let ph = g_bm_phis[k];
        let up_base = out.len;
        let pmask: u8 = if first { 3 } else { g_bm_phi_mask[k] };
        if pmask == 0 {
            i = 0;
            while i < tcnt {
                out.push(BCE_INF);
                out.push(BCE_INF);
                i += 1;
            }
            k += 1;
            continue;
        }
        var pidx = bce_bf_find_node(ph.p);
        if pidx < 0 {
            i = 0;
            while i < tcnt {
                out.push(BCE_INF);
                out.push(BCE_INF);
                i += 1;
            }
            k += 1;
            continue;
        }
        var got_mask: u8 = 0;
        // Forward direction: ph.p -> g_bm_to[i]
        if (pmask & 1) != 0 {
            if !has_neg0 {
                bce_bf_relax_from_ex(pidx, false, true);
                let d_p0 = bce_bf_dist_get(0);
                i = 0;
                while i < tcnt {
                    let tidx = g_bm_to_idx[i];
                    let d = if tidx >= 0 { bce_bf_dist_get(tidx) } else { BCE_INF };
                    out.push(d);
                    out.push(BCE_INF);
                    if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 1; }
                    i += 1;
                }
                if d_p0 != BCE_INF {
                    if !d0_fwd_ready {
                        bce_bf_relax_from_ex(0, false, false);
                        if bce_bf_dist_get(0) < 0 { has_neg0 = true; }
                        g_bm_d0_fwd.clear();
                        i = 0;
                        while i < tcnt {
                            let tidx = g_bm_to_idx[i];
                            g_bm_d0_fwd.push(if tidx >= 0 { bce_bf_dist_get(tidx) } else { g_bm_ax_from0[i] });
                            i += 1;
                        }
                        d0_fwd_ready = true;
                    }
                    if has_neg0 {
                        if !full_built {
                            let _ = bce_bf_build_graph(bce_zero(), g_bm_to[..], true, true);
                            g_bm_to_idx.clear();
                            i = 0;
                            while i < tcnt { g_bm_to_idx.push(bce_bf_find_node(g_bm_to[i])); i += 1; }
                            pidx = bce_bf_find_node(ph.p);
                            full_built = true;
                        }
                        bce_bf_relax_from_ex(pidx, false, false);
                        i = 0;
                        while i < tcnt {
                            let d = bce_bf_dist_get(g_bm_to_idx[i]);
                            out[up_base + i * 2] = d;
                            if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 1; }
                            i += 1;
                        }
                    } else {
                        i = 0;
                        while i < tcnt {
                            let d0 = g_bm_d0_fwd[i];
                            if d0 != BCE_INF {
                                let via0 = bce_sat_add(d_p0, d0);
                                if via0 < out[up_base + i * 2] {
                                    out[up_base + i * 2] = via0;
                                    if first && bce_small_off(via0) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 1; }
                                }
                            }
                            i += 1;
                        }
                    }
                }
            } else {
                if !full_built {
                    let _ = bce_bf_build_graph(bce_zero(), g_bm_to[..], true, true);
                    g_bm_to_idx.clear();
                    i = 0;
                    while i < tcnt { g_bm_to_idx.push(bce_bf_find_node(g_bm_to[i])); i += 1; }
                    pidx = bce_bf_find_node(ph.p);
                    full_built = true;
                }
                bce_bf_relax_from_ex(pidx, false, false);
                i = 0;
                while i < tcnt {
                    let d = bce_bf_dist_get(g_bm_to_idx[i]);
                    out.push(d);
                    out.push(BCE_INF);
                    if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 1; }
                    i += 1;
                }
            }
        } else {
            i = 0;
            while i < tcnt {
                out.push(BCE_INF);
                out.push(BCE_INF);
                i += 1;
            }
        }
        // Reverse direction: g_bm_to[i] -> ph.p
        if (pmask & 2) != 0 {
            if !has_neg0 {
                bce_bf_relax_from_ex(pidx, true, true);
                let d_0p = bce_bf_dist_get(0);
                i = 0;
                while i < tcnt {
                    let tidx = g_bm_to_idx[i];
                    let d = if tidx >= 0 { bce_bf_dist_get(tidx) } else { BCE_INF };
                    out[up_base + i * 2 + 1] = d;
                    if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 2; }
                    i += 1;
                }
                if d_0p != BCE_INF {
                    if !d0_rev_ready {
                        bce_bf_relax_from_ex(0, true, false);
                        if bce_bf_dist_get(0) < 0 { has_neg0 = true; }
                        g_bm_d0_rev.clear();
                        i = 0;
                        while i < tcnt {
                            let tidx = g_bm_to_idx[i];
                            g_bm_d0_rev.push(if tidx >= 0 { bce_bf_dist_get(tidx) } else { g_bm_ax_to0[i] });
                            i += 1;
                        }
                        d0_rev_ready = true;
                    }
                    if has_neg0 {
                        if !full_built {
                            let _ = bce_bf_build_graph(bce_zero(), g_bm_to[..], true, true);
                            g_bm_to_idx.clear();
                            i = 0;
                            while i < tcnt { g_bm_to_idx.push(bce_bf_find_node(g_bm_to[i])); i += 1; }
                            pidx = bce_bf_find_node(ph.p);
                            full_built = true;
                        }
                        bce_bf_relax_from_ex(pidx, true, false);
                        i = 0;
                        while i < tcnt {
                            let d = bce_bf_dist_get(g_bm_to_idx[i]);
                            out[up_base + i * 2 + 1] = d;
                            if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 2; }
                            i += 1;
                        }
                    } else {
                        i = 0;
                        while i < tcnt {
                            let d0 = g_bm_d0_rev[i];
                            if d0 != BCE_INF {
                                let via0 = bce_sat_add(d_0p, d0);
                                if via0 < out[up_base + i * 2 + 1] {
                                    out[up_base + i * 2 + 1] = via0;
                                    if first && bce_small_off(via0) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 2; }
                                }
                            }
                            i += 1;
                        }
                    }
                }
            } else {
                if !full_built {
                    let _ = bce_bf_build_graph(bce_zero(), g_bm_to[..], true, true);
                    g_bm_to_idx.clear();
                    i = 0;
                    while i < tcnt { g_bm_to_idx.push(bce_bf_find_node(g_bm_to[i])); i += 1; }
                    pidx = bce_bf_find_node(ph.p);
                    full_built = true;
                }
                bce_bf_relax_from_ex(pidx, true, false);
                i = 0;
                while i < tcnt {
                    let d = bce_bf_dist_get(g_bm_to_idx[i]);
                    out[up_base + i * 2 + 1] = d;
                    if first && bce_small_off(d) && !bce_base_eq(g_bm_to[i], ph.p) { got_mask = got_mask | 2; }
                    i += 1;
                }
            }
        }
        if first {
            g_bm_phi_mask[k] = got_mask;
            if got_mask != 0 { any_small = true; }
        }
        k += 1;
    }
    bce_flow_restore_pop(saved);
    return any_small;
}

// Meets snapshots `sa` and `sb` (with optional single phi `has_val`/`val_phi`)
// directly into the active flow (`g_bf_*`). Does not pop `sa` or `sb`.
fn bce_meet_snaps(sa: BceFlowSnap, sb: BceFlowSnap, has_val: bool, val_phi: BcePhi) {
    bce_flow_clear();
    // Fact intersection in O(|Fa| + |Fb|) with common-prefix fast path (facts established before branch)
    if sa.f_len > 0 && sb.f_len > 0 {
        let min_f = if sa.f_len < sb.f_len { sa.f_len } else { sb.f_len };
        var common: i64 = 0;
        while common < min_f {
            let fa = g_bfs_facts[sa.f_off + common];
            let fb = g_bfs_facts[sb.f_off + common];
            if !bce_base_eq(fa.l, fb.l) || !bce_base_eq(fa.r, fb.r) { break; }
            g_bf_facts.push(BceFact { l: fa.l, r: fa.r, c: if fa.c > fb.c { fa.c } else { fb.c } });
            common += 1;
        }
        if common < sa.f_len && common < sb.f_len {
            g_bm_fht_epoch += 1;
            if g_bm_fht_epoch == 0 {
                var z: i64 = 0;
                while z < BF_FHT_SIZE { g_bm_fht_ep[z] = 0; z += 1; }
                g_bm_fht_epoch = 1;
            }
            var ib = common;
            while ib < sb.f_len {
                let g = g_bfs_facts[sb.f_off + ib];
                var slot = bce_fact_hash(g.l, g.r);
                var probes: i64 = 0;
                while probes < BF_FHT_SIZE {
                    let si = slot as i64;
                    if g_bm_fht_ep[si] != g_bm_fht_epoch {
                        g_bm_fht_ep[si] = g_bm_fht_epoch;
                        g_bm_fht_idx[si] = sb.f_off + ib;
                        break;
                    }
                    slot = (slot + 1) & BF_FHT_MASK;
                    probes += 1;
                }
                ib += 1;
            }
            var ia = common;
            while ia < sa.f_len {
                let f = g_bfs_facts[sa.f_off + ia];
                var slot = bce_fact_hash(f.l, f.r);
                var probes: i64 = 0;
                while probes < BF_FHT_SIZE {
                    let si = slot as i64;
                    if g_bm_fht_ep[si] != g_bm_fht_epoch { break; }
                    let g = g_bfs_facts[g_bm_fht_idx[si]];
                    if bce_base_eq(f.l, g.l) && bce_base_eq(f.r, g.r) {
                        g_bf_facts.push(BceFact { l: f.l, r: f.r, c: if f.c > g.c { f.c } else { g.c } });
                        break;
                    }
                    slot = (slot + 1) & BF_FHT_MASK;
                    probes += 1;
                }
                ia += 1;
            }
        }
        if g_bf_facts.len > 0 {
            g_bf_fht_dirty = true;
            g_bf_fht_scans = 0;
            g_bf_mht_dirty = true;
            g_bf_mht_scans = 0;
            bce_bf_invalidate();
        }
    }
    // Lin intersection
    var ia: i64 = 0;
    while ia < sa.l_len {
        let l = g_bfs_lins[sa.l_off + ia];
        var ib: i64 = 0;
        while ib < sb.l_len {
            let k = g_bfs_lins[sb.l_off + ib];
            if l.tmp == k.tmp && bce_base_eq(l.x.b, k.x.b) && l.x.off == k.x.off {
                var nl = l;
                nl.exact = l.exact && k.exact;
                g_bf_lins.push(nl);
                break;
            }
            ib += 1;
        }
        ia += 1;
    }
    // Sum intersection
    var sia: i64 = 0;
    while sia < sa.s_len {
        let sm = g_bfs_sums[sa.s_off + sia];
        var sib: i64 = 0;
        while sib < sb.s_len {
            let sk = g_bfs_sums[sb.s_off + sib];
            if sm.tmp == sk.tmp && sm.minus == sk.minus && bce_base_eq(sm.a, sk.a) && bce_base_eq(sm.b, sk.b) {
                g_bf_sums.push(sm);
                break;
            }
            sib += 1;
        }
        sia += 1;
    }
    // Max generations (pgen via O(1) dense map, vgen/fgen sorted merge)
    bce_gens_max_into(g_bf_vgen, g_bfs_vgen[sa.vg_off..(sa.vg_off + sa.vg_len)],
                      g_bfs_vgen[sb.vg_off..(sb.vg_off + sb.vg_len)]);
    bce_pgen_max_into(g_bfs_pgen[sa.pg_off..(sa.pg_off + sa.pg_len)],
                      g_bfs_pgen[sb.pg_off..(sb.pg_off + sb.pg_len)]);
    bce_gens_max_into(g_bf_fgen, g_bfs_fgen[sa.fg_off..(sa.fg_off + sa.fg_len)],
                      g_bfs_fgen[sb.fg_off..(sb.fg_off + sb.fg_len)]);
    // Set intersection of sorted lestated
    var la: i64 = 0;
    var lb: i64 = 0;
    while la < sa.le_len && lb < sb.le_len {
        let va = g_bfs_lest[sa.le_off + la];
        let vb = g_bfs_lest[sb.le_off + lb];
        if va < vb { la += 1; }
        else if vb < va { lb += 1; }
        else { g_bf_lest.push(va); la += 1; lb += 1; }
    }
    if g_bce_mode == BM_KILLS || (!has_val && (sa.f_len == 0 || sb.f_len == 0)) { return; }

    // Collect candidate phis first so branches with 0 gen divergences skip hash tables completely
    g_bm_phis.clear();
    if has_val { g_bm_phis.push(val_phi); }
    var gi:   i64 = 0;
    var va_i: i64 = 0;
    var vb_i: i64 = 0;
    while gi < g_bf_vgen.len {
        let g = g_bf_vgen[gi];
        var gen_a: i32 = 0;
        while va_i < sa.vg_len && g_bfs_vgen[sa.vg_off + va_i].id < g.id { va_i += 1; }
        if va_i < sa.vg_len && g_bfs_vgen[sa.vg_off + va_i].id == g.id { gen_a = g_bfs_vgen[sa.vg_off + va_i].gen; }
        var gen_b: i32 = 0;
        while vb_i < sb.vg_len && g_bfs_vgen[sb.vg_off + vb_i].id < g.id { vb_i += 1; }
        if vb_i < sb.vg_len && g_bfs_vgen[sb.vg_off + vb_i].id == g.id { gen_b = g_bfs_vgen[sb.vg_off + vb_i].gen; }
        if gen_a != gen_b && bce_int_base_var(g.id as u32) {
            g_bm_phis.push(BcePhi {
                p:  BceBase { kind: BK_VAR, id: g.id, gen: g.gen },
                ta: BceTerm { ok: true, b: BceBase { kind: BK_VAR, id: g.id, gen: gen_a }, off: 0 },
                tb: BceTerm { ok: true, b: BceBase { kind: BK_VAR, id: g.id, gen: gen_b }, off: 0 },
            });
        }
        gi += 1;
    }
    gi = 0;
    var fa_i: i64 = 0;
    var fb_i: i64 = 0;
    while gi < g_bf_fgen.len {
        let g = g_bf_fgen[gi];
        var gen_a: i32 = 0;
        while fa_i < sa.fg_len && g_bfs_fgen[sa.fg_off + fa_i].id < g.id { fa_i += 1; }
        if fa_i < sa.fg_len && g_bfs_fgen[sa.fg_off + fa_i].id == g.id { gen_a = g_bfs_fgen[sa.fg_off + fa_i].gen; }
        var gen_b: i32 = 0;
        while fb_i < sb.fg_len && g_bfs_fgen[sb.fg_off + fb_i].id < g.id { fb_i += 1; }
        if fb_i < sb.fg_len && g_bfs_fgen[sb.fg_off + fb_i].id == g.id { gen_b = g_bfs_fgen[sb.fg_off + fb_i].gen; }
        if gen_a != gen_b {
            g_bm_phis.push(BcePhi {
                p:  BceBase { kind: BK_FIELD, id: g.id, gen: g.gen },
                ta: BceTerm { ok: true, b: BceBase { kind: BK_FIELD, id: g.id, gen: gen_a }, off: 0 },
                tb: BceTerm { ok: true, b: BceBase { kind: BK_FIELD, id: g.id, gen: gen_b }, off: 0 },
            });
        }
        gi += 1;
    }
    if g_bm_phis.len == 0 { return; }

    // Filter candidates to those mentioned in both branches (direct scan for 1 candidate, hash sets for >=2)
    if g_bm_phis.len == 1 {
        let ph0 = g_bm_phis[0];
        var in_a = ph0.ta.b.kind == BK_ZERO;
        if !in_a {
            ia = 0;
            while ia < sa.f_len {
                let f = g_bfs_facts[sa.f_off + ia];
                if bce_base_eq(f.l, ph0.ta.b) || bce_base_eq(f.r, ph0.ta.b) { in_a = true; break; }
                ia += 1;
            }
        }
        if !in_a { g_bm_phis.clear(); return; }
        var in_b = ph0.tb.b.kind == BK_ZERO;
        if !in_b {
            ia = 0;
            while ia < sb.f_len {
                let f = g_bfs_facts[sb.f_off + ia];
                if bce_base_eq(f.l, ph0.tb.b) || bce_base_eq(f.r, ph0.tb.b) { in_b = true; break; }
                ia += 1;
            }
        }
        if !in_b { g_bm_phis.clear(); return; }
    } else {
        g_bm_na_epoch += 1;
        if g_bm_na_epoch == 0 {
            var z: i64 = 0;
            while z < BF_MHT_SIZE { g_bm_na_ep[z] = 0; z += 1; }
            g_bm_na_epoch = 1;
        }
        ia = 0;
        while ia < sa.f_len {
            let f = g_bfs_facts[sa.f_off + ia];
            bce_bm_set_add(g_bm_na_ep, g_bm_na_base, g_bm_na_epoch, f.l);
            bce_bm_set_add(g_bm_na_ep, g_bm_na_base, g_bm_na_epoch, f.r);
            ia += 1;
        }
        g_bm_nb_epoch += 1;
        if g_bm_nb_epoch == 0 {
            var z: i64 = 0;
            while z < BF_MHT_SIZE { g_bm_nb_ep[z] = 0; z += 1; }
            g_bm_nb_epoch = 1;
        }
        ia = 0;
        while ia < sb.f_len {
            let f = g_bfs_facts[sb.f_off + ia];
            bce_bm_set_add(g_bm_nb_ep, g_bm_nb_base, g_bm_nb_epoch, f.l);
            bce_bm_set_add(g_bm_nb_ep, g_bm_nb_base, g_bm_nb_epoch, f.r);
            ia += 1;
        }
        var pw: i64 = 0;
        var pr: i64 = 0;
        while pr < g_bm_phis.len {
            let ph = g_bm_phis[pr];
            if bce_bm_set_has(g_bm_na_ep, g_bm_na_base, g_bm_na_epoch, ph.ta.b) &&
               bce_bm_set_has(g_bm_nb_ep, g_bm_nb_base, g_bm_nb_epoch, ph.tb.b) {
                g_bm_phis[pw] = ph;
                pw += 1;
            }
            pr += 1;
        }
        if g_bm_phis.len > pw { g_bm_phis.pop_n(g_bm_phis.len - pw); }
    }
    let phi_cnt = g_bm_phis.len;
    if phi_cnt == 0 { return; }
    // When fact table is already at cap and no phi target is mentioned in it,
    // neither tightening nor extra-fact insertion can modify g_bf_facts.
    if g_bf_facts.len >= BCE_MAXFACTS {
        var any_existing = false;
        var ek: i64 = 0;
        while ek < phi_cnt {
            if bce_mentioned(g_bm_phis[ek].p) { any_existing = true; break; }
            ek += 1;
        }
        if !any_existing { return; }
    }

    g_bm_to.clear();
    g_bm_to_epoch += 1;
    if g_bm_to_epoch == 0 {
        var z: i64 = 0;
        while z < BF_MHT_SIZE { g_bm_to_ep[z] = 0; z += 1; }
        g_bm_to_epoch = 1;
    }
    bce_meet_to_add(bce_zero());
    ia = 0;
    while ia < sa.f_len {
        let f = g_bfs_facts[sa.f_off + ia];
        if bce_meet_current(f.l) { bce_meet_to_add(f.l); }
        if bce_meet_current(f.r) { bce_meet_to_add(f.r); }
        ia += 1;
    }
    ia = 0;
    while ia < sb.f_len {
        let f = g_bfs_facts[sb.f_off + ia];
        if bce_meet_current(f.l) { bce_meet_to_add(f.l); }
        if bce_meet_current(f.r) { bce_meet_to_add(f.r); }
        ia += 1;
    }
    var pk: i64 = 0;
    while pk < phi_cnt { bce_meet_to_add(g_bm_phis[pk].p); pk += 1; }

    g_bm_to_noniso.clear();
    g_bm_ax_from0.clear();
    g_bm_ax_to0.clear();
    let tcnt = g_bm_to.len;
    var ti_p: i64 = 0;
    while ti_p < tcnt {
        let tb = g_bm_to[ti_p];
        if tb.kind != BK_ZERO && bce_is_isolated_leaf(tb) {
            g_bm_ax_from0.push(bce_axiom_from_zero(tb));
            g_bm_ax_to0.push(bce_axiom_to_zero(tb));
        } else {
            g_bm_ax_from0.push(BCE_INF);
            g_bm_ax_to0.push(BCE_INF);
            if tb.kind != BK_ZERO { g_bm_to_noniso.push(tb); }
        }
        ti_p += 1;
    }

    if !bce_meet_implied(sa, true, phi_cnt, g_bm_fa) { return; }
    let _ = bce_meet_implied(sb, false, phi_cnt, g_bm_fb);

    g_bm_extra.clear();
    var j: i64 = 0;
    pk = 0;
    while pk < phi_cnt {
        if g_bm_phi_mask[pk] == 0 {
            j += tcnt * 2;
            pk += 1;
            continue;
        }
        let pp = g_bm_phis[pk].p;
        let pp_in_facts = g_bf_facts.len > 0 && bce_mentioned(pp);
        var ti: i64 = 0;
        while ti < tcnt {
            let tb = g_bm_to[ti];
            if !bce_base_eq(tb, pp) {
                let va0 = g_bm_fa[j];
                let vb0 = g_bm_fb[j];
                if bce_small_off(va0) && bce_small_off(vb0) {
                    let c = if va0 > vb0 { va0 } else { vb0 };
                    let hi = if pp_in_facts { bce_fht_find(pp, tb) } else { -1 };
                    if hi >= 0 {
                        if c < g_bf_facts[hi].c { g_bf_facts[hi].c = c; }
                    } else {
                        g_bm_extra.push(BceFact { l: pp, r: tb, c: c });
                    }
                }
                let va1 = g_bm_fa[j + 1];
                let vb1 = g_bm_fb[j + 1];
                if bce_small_off(va1) && bce_small_off(vb1) {
                    let c = if va1 > vb1 { va1 } else { vb1 };
                    let hi = if pp_in_facts { bce_fht_find(tb, pp) } else { -1 };
                    if hi >= 0 {
                        if c < g_bf_facts[hi].c { g_bf_facts[hi].c = c; }
                    } else {
                        g_bm_extra.push(BceFact { l: tb, r: pp, c: c });
                    }
                }
            }
            ti += 1;
            j += 2;
        }
        pk += 1;
    }

    let room = if BCE_MAXFACTS > g_bf_facts.len { BCE_MAXFACTS - g_bf_facts.len } else { 0 };
    let take = if g_bm_extra.len > room { room } else { g_bm_extra.len };
    if take > 0 {
        let old_len = g_bf_facts.len;
        var k: i64 = 0;
        while k < take { g_bf_facts.push(BceFact {}); k += 1; }
        var mv = old_len;
        while mv > 0 {
            mv -= 1;
            g_bf_facts[mv + take] = g_bf_facts[mv];
        }
        k = 0;
        while k < take {
            g_bf_facts[k] = g_bm_extra[k];
            k += 1;
        }
        g_bf_fht_dirty = true;
        g_bf_fht_scans = 0;
        g_bf_mht_dirty = true;
        g_bf_mht_scans = 0;
        bce_bf_invalidate();
    }
}

// Convenience: meet saved snapshot `sa` with the current active flow `g_bf_*`
// into the active flow. Does not pop `sa`.
fn bce_meet_with_cur(sa: BceFlowSnap, has_val: bool, val_phi: BcePhi) {
    let sb = bce_flow_push();
    bce_meet_snaps(sa, sb, has_val, val_phi);
    bce_flow_pop(sb);
}

// Release BCE-only analysis scratch pools after comp_bce_program finishes
// (preserves all codegen-consumed result tables: g_bce_nobc/nonneg/specidx/slice_bc/for_*/loop_hoists).
fn bce_release_scratch() {
    g_bf_facts.clear();
    g_bf_vgen.clear();
    g_bf_pgen.clear();
    g_bf_fgen.clear();
    g_bf_lins.clear();
    g_bf_sums.clear();
    g_bf_lest.clear();
    g_bf_pgen_ep.clear();
    g_bf_pgen_pos.clear();
    g_bfs_facts.clear();
    g_bfs_vgen.clear();
    g_bfs_pgen.clear();
    g_bfs_fgen.clear();
    g_bfs_lins.clear();
    g_bfs_sums.clear();
    g_bfs_lest.clear();
    g_bf_brk_stack.clear();
    g_bf_brk_facts.clear();
    g_bf_brk_vgen.clear();
    g_bf_brk_pgen.clear();
    g_bf_brk_fgen.clear();
    g_bf_brk_lins.clear();
    g_bf_brk_lest.clear();
    g_bf_defers.clear();
    g_bf_nodes.clear();
    g_bf_edges.clear();
    g_bf_dcell.clear();
    g_bf_fwd_head.clear();
    g_bf_fwd_edges.clear();
    g_bf_rev_head.clear();
    g_bf_rev_edges.clear();
    g_bf_q0.clear();
    g_bf_q1.clear();
    g_bce_places.clear();
    g_bce_place_paths.clear();
    g_bce_pl_head.clear();
    g_bce_pl_ult_head.clear();
    g_bce_pl_opaque.clear();
    g_bce_pl_nonstatic.clear();
    g_bce_pl_lenmut_ns.clear();
    g_bce_pl_slice_ns.clear();
    g_bce_pl_readsref_ns.clear();
    g_bce_pl_elem_ns.clear();
    g_bce_kill_mark.clear();
    g_bce_kill_ep = 0;
    g_bf_d0_fwd.clear();
    g_bf_d0_rev.clear();
    g_bm_d0_fwd.clear();
    g_bm_d0_rev.clear();
    g_bm_phi_mask.clear();
    g_bm_to_noniso.clear();
    g_bm_ax_from0.clear();
    g_bm_ax_to0.clear();
    g_bce_ty_cls.clear();
    g_bce_ty_cls_keys.clear();
    g_bce_ty_cls_ht.clear();
    g_bce_fields.clear();
    g_bce_fieldinvs.clear();
    g_bce_sf_head.clear();
    g_bce_vf_ep.clear();
    g_bce_vf_bits.clear();
    g_bce_rel_head.clear();
    g_bce_rel_pool.clear();
    g_bce_cls_head.clear();
    g_bce_cls_pool.clear();
    g_bce_lelen_off.clear();
    g_bce_lelen_len.clear();
    g_bce_lelen_pool.clear();
}
