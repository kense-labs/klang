// Pure-K self-hosted compiler — C11 codegen state, flat string pool, O(1)
// string hash tables, LIFO nested emission buffer, dense per-ID tables, and
// core emission utilities (`src/codegen.h`).
//
// Performance & §7.8 safety design:
// - All stored C names/expressions live in a single flat byte pool (`g_cg_pool`)
//   referenced by 8-byte fixed `CgStr` spans (`off, len`), so `CgLoc`, `CgDst`,
//   `CgScope`, `CgSpecInfo`, `CgLayout`, etc. are `SC_FIXED` structs stored in
//   flat arrays with zero per-string heap allocations.
// - Per-`FnSpec`, per-`VarDef`, per-`TypeId`, per-`NodeId`, per-`StructInst`,
//   and per-`EnumInst` tables are dense arrays indexed by `u32` ID; per-function
//   tables use O(1) epoch stamps (`g_cg_fn_ep`) instead of clearing hash maps.
// - Mutually recursive type/walker emitters (`cg_ct`, `cg_size_fn`, `cg_eq_fn`,
//   `cg_verify_fn`) share one stack-disciplined global buffer `g_cg_nest: u8[>..<]`,
//   eliminating all local resizable buffers inside recursive functions (§7.8).

import os;
import strutil;
import fsutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .opt;
import .bce_domain;
import .bce;

// ============================================================================
// Constants
// ============================================================================

const DK_DISCARD: u8 = 0;
const DK_LVALUE:  u8 = 1;
const DK_STACK:   u8 = 2;
const DK_BRANCH:  u8 = 3;

const CG_SC_PLAIN: u8 = 0;
const CG_SC_FN:    u8 = 1;
const CG_SC_LOOP:  u8 = 2;
const CG_SC_BLOCK: u8 = 3;
const CG_SC_IB:    u8 = 4;
const CG_SC_STMT:  u8 = 5;

const CG_NATIVE_VALUE_LIMIT:  i64 = 4096;
const CG_FIXED_PTR_ABI_LIMIT: i64 = 256;
const CG_SPILLDEPTH:          i32 = 32;
const CG_SUMBLOCK:            i32 = 8;
const CG_MAXTRIPBOUND:        i64 = 8;
const CG_MAXTRIPBODY:         i32 = 48;
const CG_SIMD_LEVELS:         i32 = 2;
const CG_MAXSTATICELEMS:      i64 = 256;
const CG_INT64_MAX:           i64 = 0x7FFFFFFFFFFFFFFF;

const CG_FLUSHMARK:   const u8[:] = "@@gsflush@@";
const CG_RELOADMARK:  const u8[:] = "@@gsreload@@";
const CG_LOOPMARK:    const u8[:] = "@@gsloop@@";
const CG_TOPMARK:     const u8[:] = "@@gstop";
const CG_BLOCKREGION: const u8[:] = "{";

// ============================================================================
// Compact Fixed-Size Core Structs
// ============================================================================

struct CgStr {
    off: u32 = 0,
    len: u32 = 0,
}

struct CgStrSlot {
    hash: u64   = 0, // 0 = empty; live hashes always have bit 0 set
    key:  CgStr = CgStr {},
    val:  u32   = 0,
}

struct CgDst {
    k:         u8    = DK_DISCARD,
    s:         CgStr = CgStr {},
    t:         u32   = NO_ID,
    lenlv:     CgStr = CgStr {},
    pool:      bool  = false,
    when:      bool  = false,
    exitscope: i32   = -1,
    fresh:     bool  = false,
}

struct CgRelFacts {
    nonnull: bool = false,
    apart:   bool = false,
}

struct CgLoc {
    s:         CgStr = CgStr {},
    t:         u32   = NO_ID,
    val:       bool  = false,
    ispref:    bool  = false,
    viaref:    bool  = false,
    stk:       CgStr = CgStr {},
    lenlv:     CgStr = CgStr {},
    fl:        CgStr = CgStr {},
    flstk:     CgStr = CgStr {},
    lenroot:   CgStr = CgStr {},
    hdr:       CgStr = CgStr {},
    hbase:     CgStr = CgStr {},
    hlen:      CgStr = CgStr {},
    aliasof:   u32   = NO_ID,
    aliaspath: u32   = NO_ID,
    rootowner: u32   = NO_ID,
}

struct CgArrView {
    elems:      CgStr = CgStr {},
    len:        CgStr = CgStr {},
    lenlv:      CgStr = CgStr {},
    elem:       u32   = NO_ID,
    typedelems: bool  = false,
}

struct CgSrcElems {
    elems: CgStr = CgStr {},
    n:     CgStr = CgStr {},
}

struct CgRzDest {
    stk:   CgStr = CgStr {},
    lenlv: CgStr = CgStr {},
    hdr:   CgStr = CgStr {},
    pref:  CgStr = CgStr {},
    elems: CgStr = CgStr {},
    ls:    i8    = IS_U32,
}

struct CgLayout {
    offs_off: u32  = 0,
    offs_len: u32  = 0,
    size:     i64  = 0,
    computed: bool = false,
}

struct CgMangleOwner {
    type_id: u32   = NO_ID,
    mangle:  CgStr = CgStr {},
    next:    u32   = NO_ID,
}

struct CgSpecInfo {
    cname:        CgStr = CgStr {},
    fv_off:       u32   = 0,
    fv_len:       u32   = 0,
    glb_off:      u32   = 0,
    glb_len:      u32   = 0,
    needssp:      bool  = false,
    hasrf:        bool  = false,
    readsalltops: bool  = false,
    located:      bool  = false,
    glb_has_fat:  bool  = false,
    cret:         i32   = -1,
    live:         bool  = false,
}

struct CgStackCall {
    callee:  u32 = NO_ID,
    offset:  i32 = 0,
    fileidx: i32 = 0,
    line:    u32 = 0,
    next:    u32 = NO_ID,
}

struct CgStackConfig {
    reserve:   u64 = 0,
    gap:       u64 = 0,
    budget:    u64 = 0,
    maxstacks: i64 = 0,
}

struct CgNrvoDest {
    ep:      u32   = 0,
    stk:     CgStr = CgStr {},
    lenlv:   CgStr = CgStr {},
    ls:      i8    = IS_U32,
    prefix:  bool  = false,
    inlined: bool  = false,
    fo:      bool  = false,
    pref:    CgStr = CgStr {},
    hdr:     CgStr = CgStr {},
}

struct CgStackSave {
    stack:        CgStr = CgStr {},
    base:         CgStr = CgStr {},
    owner:        u32   = NO_ID,
    task_owned:   bool  = false,
    init_base:    CgStr = CgStr {},
    initializing: bool  = false,
}

struct CgDeferEntry {
    save_idx:  u32 = 0,
    defer_nid: u32 = NO_ID,
}

struct CgScope {
    kind:            u8    = CG_SC_PLAIN,
    stkbase:         i32   = 0,
    saves_base:      u32   = 0,
    defers_base:     u32   = 0,
    task_controller: u32   = NO_ID,
    ibsf:            u32   = NO_ID,
    brklbl:          CgStr = CgStr {},
    cntlbl:          CgStr = CgStr {},
    usedbrk:         bool  = false,
    usedcnt:         bool  = false,
    dst:             CgDst = CgDst {},
    open0:           i32   = 0,
    topat:           i64   = 0,
    topind:          i32   = 0,
    top0:            CgStr = CgStr {},
    straight:        bool  = false,
}

struct CgTopRegion {
    stk:     i32 = 0,
    loop_id: i32 = -1,
}

struct CgLoopFlush {
    loop_id: i32 = 0,
    rid:     i32 = -1,
}

struct CgReachRec {
    extra:       CgStr = CgStr {},
    callees_off: u32   = 0,
    callees_len: u32   = 0,
}

struct CgLenSlot {
    stk:   i32   = 0,
    lenlv: CgStr = CgStr {},
    root:  CgStr = CgStr {},
}

struct CgPoolBase {
    pool_vid: u32   = NO_ID,
    cname:    CgStr = CgStr {},
}

struct CgDivMagic {
    val:      CgStr = CgStr {},
    magic:    CgStr = CgStr {},
    more:     CgStr = CgStr {},
    narrow:   bool  = false,
    zeronone: bool  = false,
}

struct CgDivision {
    op:      u8   = 0,
    t:       u32  = NO_ID,
    divisor: u32  = NO_ID,
    nonneg:  bool = false,
}

struct CgRenderFnReq {
    t:       u32   = NO_ID,
    fileidx: i32   = 0,
    line:    u32   = 0,
    sig:     CgStr = CgStr {},
}

struct CgTaskCode {
    frame:                 CgStr = CgStr {},
    ops:                   CgStr = CgStr {},
    suspends:              bool  = false,
    has_child:             bool  = false,
    has_storage:           bool  = false,
    direct_stage:          u32   = NO_ID,
    reuse_result:          bool  = false,
    pending_input_cleanup: bool  = false,
    valid:                 bool  = false,
}

struct CgSpecText {
    sp:        u32  = NO_ID,
    er:        bool = false,
    begin:     i64  = 0,
    end:       i64  = 0,
    names_off: u32  = 0,
    names_len: u32  = 0,
}

struct CgDylibSpelling {
    pkg:       i32   = 0,
    name:      CgStr = CgStr {},
    any:       CgStr = CgStr {},
    onwindows: CgStr = CgStr {},
    onmacos:   CgStr = CgStr {},
    onlinux:   CgStr = CgStr {},
}

struct CgLocRef {
    fileidx: i32   = 0,
    line:    u32   = 0,
    cname:   CgStr = CgStr {},
}

struct CgFieldView {
    rootv:    u32   = NO_ID,
    path_off: u32   = 0,
    path_len: u32   = 0,
    hbase:    CgStr = CgStr {},
    hlen:     CgStr = CgStr {},
    active:   bool  = false,
}

struct CgOptions {
    norfcheck:           bool = false,
    library:             bool = false,
    sharedlibrary:       bool = false,
    want_header:         bool = false,
    maxstacks:           i64  = 0,
    noelide:             bool = false,
    checked_data_stacks: bool = false,
    debuglines:          bool = false,
    pointer_bytes:       i64  = 8,
    split_code:          bool = false,
    norestrict:          bool = false,
    split_c:             i64  = 1,
}

struct CgPairStr {
    a: CgStr = CgStr {},
    b: CgStr = CgStr {},
}

struct CgTaskBox {
    child_sp:  u32   = NO_ID,
    erased_sp: u32   = NO_ID,
    cname:     CgStr = CgStr {},
}

struct CgDispEntry {
    specs_off: u32   = 0,
    specs_len: u32   = 0,
    cname:     CgStr = CgStr {},
}

// ============================================================================
// Global Codegen Buffers, String Pool & Configuration
// ============================================================================

var g_cg_opts: CgOptions = CgOptions {};

var g_cg_failed: bool    = false;
var g_cg_err:    u8[>..] = [];

// String arena + LIFO string builder + scratch + LIFO nested emit buffer
var g_cg_pool:       u8[>..]        = [];
var g_cg_reach_pool: u8[>..]        = []; // Per-function scratch pool for flush/reload reach strings
var g_cg_sb:         u8[>..<]       = [];
var g_cg_tmp:        u8[>..]        = [];
var g_cg_tmp2:       u8[>..]        = [];
var g_cg_nest:       u8[>..<]       = [];
var g_cg_rehash_tmp: CgStrSlot[>..] = [];

// Output sections (assembled in cg_emit.k)
var g_cg_predefs:          u8[>..]  = [];
var g_cg_tdecls:           u8[>..]  = [];
var g_cg_pdata:            u8[>..]  = [];
var g_cg_data:             u8[>..]  = [];
var g_cg_gblock:           u8[>..]  = [];
var g_cg_protos:           u8[>..]  = [];
var g_cg_inline_protos:    u8[>..]  = [];
var g_cg_inline_code:      u8[>..]  = [];
var g_cg_callable_code:    u8[>..]  = [];
var g_cg_dispcode:         u8[>..]  = [];
var g_cg_task_holder_code: u8[>..]  = [];
var g_cg_code:             u8[>..]  = [];
var g_cg_exportprotos:     u8[>..]  = [];
var g_cg_body:             u8[>..]  = [];
var g_cg_paramcopies:      u8[>..]  = [];
var g_cg_head:             u8[>..]  = [];
var g_cg_result:           u8[>..]  = [];
var g_cg_header_out:       u8[>..]  = [];
var g_cg_debugmap:         u8[>..]  = [];
var g_cg_natvis:           u8[>..]  = [];
var g_cg_runtime_ext_text: u8[>..]  = [];
var g_cg_rt_ext_cache:     u8[>..<] = [];

// Flags & counters
var g_cg_usesthreads:        bool = false;
var g_cg_has_thread_globals: bool = false;
var g_cg_usestasks:          bool = false;
var g_cg_corebuiltins:       bool = false;
var g_cg_has_raw_export:     bool = false;
var g_cg_has_cfnptr:         bool = false;
var g_cg_raw_mainstacks:     i64  = 0;
var g_cg_raw_stride:         i64  = 0;
var g_cg_dlbinds:            u32  = 0;
var g_cg_vtmpn:              i32  = 0;
var g_cg_relrootmax:         i64  = 0;
var g_cg_growu8:             u32  = NO_ID;

// Debug #line tracking
var g_cg_lastlinefile: i32 = -1;
var g_cg_lastlineno:   u32 = 0;
var g_cg_lastlinepos:  i64 = -1;

// Per-file dense tables (indexed by fileidx)
var g_cg_filerefs:   CgStr[>..<]    = [];
var g_cg_debugfiles: CgStr[>..<]    = [];
var g_cg_fileref_n:  u32            = 0;
var g_cg_locrefs:    CgLocRef[>..<] = [];

// Sidecar dylib spellings (populated by driver/loader before codegen)
var g_cg_pkg_dylibs:  CgDylibSpelling[>..<] = [];
var g_cg_usedexterns: u32[>..<]             = [];

// ============================================================================
// Global String Hash Tables (replaces std::set / std::unordered_map<string, ...>)
// ============================================================================

var g_cg_used_tbl:      CgStrSlot[>..]      = [];
var g_cg_used_cnt:      i64                 = 0;
var g_cg_mangles_tbl:   CgStrSlot[>..]      = [];
var g_cg_mangles_cnt:   i64                 = 0;
var g_cg_mown_tbl:      CgStrSlot[>..]      = []; // raw mangle -> head index in g_cg_mown_nodes
var g_cg_mown_cnt:      i64                 = 0;
var g_cg_mown_nodes:    CgMangleOwner[>..<] = [];
var g_cg_ctypes_tbl:    CgStrSlot[>..]      = []; // mangle -> index into g_cg_ct_names
var g_cg_ctypes_cnt:    i64                 = 0;
var g_cg_ct_names:      CgStr[>..<]         = [];
var g_cg_cdef_tbl:      CgStrSlot[>..]      = [];
var g_cg_cdef_cnt:      i64                 = 0;
var g_cg_slicects_tbl:  CgStrSlot[>..]      = [];
var g_cg_slicects_cnt:  i64                 = 0;
var g_cg_tagbases_tbl:  CgStrSlot[>..]      = [];
var g_cg_tagbases_cnt:  i64                 = 0;
var g_cg_sizefns_tbl:   CgStrSlot[>..]      = [];
var g_cg_sizefns_cnt:   i64                 = 0;
var g_cg_eqfns_tbl:     CgStrSlot[>..]      = [];
var g_cg_eqfns_cnt:     i64                 = 0;
var g_cg_verifyfns_tbl: CgStrSlot[>..]      = [];
var g_cg_verifyfns_cnt: i64                 = 0;
var g_cg_strdata_tbl:   CgStrSlot[>..]      = [];
var g_cg_strdata_cnt:   i64                 = 0;
var g_cg_strval_tbl:    CgStrSlot[>..]      = [];
var g_cg_strval_cnt:    i64                 = 0;
var g_cg_blobdata_tbl:  CgStrSlot[>..]      = [];
var g_cg_blobdata_cnt:  i64                 = 0;
var g_cg_queues_tbl:    CgStrSlot[>..]      = [];
var g_cg_queues_cnt:    i64                 = 0;
var g_cg_renderfns_tbl: CgStrSlot[>..]      = [];
var g_cg_renderfns_cnt: i64                 = 0;
var g_cg_ctgt_tbl:      CgStrSlot[>..]      = []; // mangled callable type -> head in g_cg_ctgt_spec
var g_cg_ctgt_cnt:      i64                 = 0;
var g_cg_ctgt_spec:     u32[>..<]           = [];
var g_cg_ctgt_next:     u32[>..<]           = [];
var g_cg_str_vals:      CgStr[>..<]         = []; // shared CgStr value storage for string->CgStr maps

// ============================================================================
// Dense Type / Inst / Spec / Var / Node Side Tables
// ============================================================================

// Per-TypeId caches (dense by tid)
var g_cg_ty_mangle: CgStr[>..<] = [];
var g_cg_ty_fsize:  i64[>..<]   = []; // -1 = unset

// Per-StructInstId layouts & Per-(EnumInstId, vi) layouts + tag enums + variant types
var g_cg_lo_offs:     i64[>..<]      = [];
var g_cg_si_layout:   CgLayout[>..<] = []; // indexed by si
var g_cg_ei_vlo_off:  u32[>..<]      = []; // indexed by ei -> base in g_cg_vlayouts / g_cg_vtypes
var g_cg_vlayouts:    CgLayout[>..<] = [];
var g_cg_vtypes:      u32[>..<]      = [];
var g_cg_tag_emitted: u8[>..<]       = []; // indexed by ei
var g_cg_tag_prefix:  CgStr[>..<]    = []; // indexed by ei

// Index-type array numbering (dense by VarId, -1 = unset)
var g_cg_ix_id:   i32[>..<] = [];
var g_cg_ix_next: i32       = 0;

// HoldsFatRef recursion guard (epoch-stamped per StructInst / EnumInst) + memo cache
var g_cg_fat_ep:      u32       = 0;
var g_cg_fat_si_mark: u32[>..<] = [];
var g_cg_fat_ei_mark: u32[>..<] = [];
var g_cg_fat_cache:   u8[>..<]  = []; // 0=unset, 1=false, 2=true

// Per-FnSpecId tables (dense by spec_id)
var g_cg_sinfo:          CgSpecInfo[>..<]    = [];
var g_cg_sinfo_fvs:      u32[>..<]           = [];
var g_cg_sinfo_glbs:     u32[>..<]           = [];
var g_cg_livespecs:      u32[>..<]           = [];
var g_cg_fromid:         i32[>..<]           = []; // 0 = unset, >= 1 = target id
var g_cg_from_emitted:   u8[>..<]            = [];
var g_cg_from_next:      i32                 = 0;
var g_cg_ername:         CgStr[>..<]         = []; // off=0,len=0 = unset; len=0,off=1 = ineligible
var g_cg_erqueue:        u32[>..<]           = [];
var g_cg_thunk:          CgStr[>..<]         = [];
var g_cg_thunk_regions:  i32[>..<]           = [];
var g_cg_global_regions: i32                 = 0;
var g_cg_tglob_off:      u32[>..<]           = [];
var g_cg_tglob_len:      u32[>..<]           = [];
var g_cg_tglob_done:     u8[>..<]            = [];
var g_cg_tglob_vars:     u32[>..<]           = [];
var g_cg_taskcode:       CgTaskCode[>..<]    = [];
var g_cg_task_boxes:     CgTaskBox[>..<]     = [];
var g_cg_disp_entries:   CgDispEntry[>..<]   = [];
var g_cg_disp_specs:     u32[>..<]           = [];
var g_cg_spectexts:      CgSpecText[>..<]    = [];
var g_cg_spectext_names: CgStr[>..<]         = [];
var g_cg_unit_ends:      i64[>..<]           = [];
var g_cg_renderqueue:    CgRenderFnReq[>..<] = [];
var g_cg_rendering:      u32[>..<]           = [];

// Stack accounting (dense by spec_id + sentinel index == g_tc_specs.len for nullptr/init)
var g_cg_stk_call_head: u32[>..<]         = [];
var g_cg_stk_calls:     CgStackCall[>..<] = [];
var g_cg_stk_own:       i32[>..<]         = [];
var g_cg_stk_need:      i64[>..<]         = [];

// Global VarId tables (whole-program, dense by vid)
var g_cg_gnames:      CgStr[>..<]    = [];
var g_cg_gstks:       CgStr[>..<]    = [];
var g_cg_gpool_fl:    CgStr[>..<]    = [];
var g_cg_gpool_flstk: CgStr[>..<]    = [];
var g_cg_gstatic:     u32[>..<]      = []; // NodeId of static init, or NO_ID
var g_cg_gshared:     u8[>..<]       = [];
var g_cg_poolglobals: u8[>..<]       = [];
var g_cg_captured:    u8[>..<]       = [];
var g_cg_knownroot:   u32[>..<]      = []; // Global owner VarId, or NO_ID
var g_cg_splitroot:   u8[>..<]       = [];
var g_cg_gstk_tbl:    CgStrSlot[>..] = [];
var g_cg_gstk_cnt:    i64            = 0;

// ============================================================================
// Per-Function Codegen State (O(1) epoch reset via g_cg_fn_ep)
// ============================================================================

var g_cg_curspec:        u32   = NO_ID;
var g_cg_emiter:         bool  = false;
var g_cg_ind:            i32   = 1;
var g_cg_tmpn:           i32   = 0;
var g_cg_stknext:        i32   = 0;
var g_cg_stkmax:         i32   = 0;
var g_cg_spexpr:         CgStr = CgStr {};
var g_cg_termjump:       bool  = false;
var g_cg_tailrf:         bool  = false;
var g_cg_tailrf_flushed: bool  = false;
var g_cg_locnow:         bool  = false;
var g_cg_fn_ep:          u32   = 1;

// Per-fn local identifier tables
var g_cg_fnused_tbl: CgStrSlot[>..] = [];
var g_cg_fnused_cnt: i64            = 0;
var g_cg_fnsfx_tbl:  CgStrSlot[>..] = []; // base -> next suffix n (int stored in val)
var g_cg_fnsfx_cnt:  i64            = 0;

// Per-fn epoch-stamped VarId tables
var g_cg_vname_ep:      u32[>..<]        = [];
var g_cg_vname:         CgStr[>..<]      = [];
var g_cg_vstk_ep:       u32[>..<]        = [];
var g_cg_vstk:          CgStr[>..<]      = [];
var g_cg_vpool_ep:      u32[>..<]        = [];
var g_cg_vpool_fl:      CgStr[>..<]      = [];
var g_cg_vpool_flstk:   CgStr[>..<]      = [];
var g_cg_fvptr_ep:      u32[>..<]        = [];
var g_cg_nrvo:          CgNrvoDest[>..<] = [];
var g_cg_refalias_ep:   u32[>..<]        = [];
var g_cg_refalias:      u32[>..<]        = [];
var g_cg_aliaspath:     u32[>..<]        = [];
var g_cg_aliasbound_ep: u32[>..<]        = [];
var g_cg_ibfixed_ep:    u32[>..<]        = [];
var g_cg_ibfixed:       CgStr[>..<]      = [];
var g_cg_view_ep:       u32[>..<]        = [];
var g_cg_view_base:     CgStr[>..<]      = [];
var g_cg_view_len:      CgStr[>..<]      = [];

struct CgSubstEntry {
    nid: u32   = NO_ID,
    s:   CgStr = CgStr {},
}

struct CgFillEntry {
    nid: u32   = NO_ID,
    loc: CgLoc = CgLoc {},
}

// Per-fn sparse NodeId tables (substs, fillvalues) — typically 0..4 active entries
var g_cg_substs: CgSubstEntry[>..<] = [];
var g_cg_fills:  CgFillEntry[>..<]  = [];

// Per-fn stacks & lists
var g_cg_cscopes:      CgScope[>..<]      = [];
var g_cg_scope_saves:  CgStackSave[>..<]  = [];
var g_cg_scope_defers: CgDeferEntry[>..<] = [];
var g_cg_fdstsaves:    CgStr[>..<]        = [];
var g_cg_dsttop0:      CgStr[>..<]        = [];
var g_cg_poolbases:    CgPoolBase[>..<]   = [];
var g_cg_fieldviews:   CgFieldView[>..<]  = [];
var g_cg_fv_paths:     i32[>..<]          = [];

// Per-fn openat construction counters (string -> int count stored in val)
var g_cg_openat_tbl: CgStrSlot[>..] = [];
var g_cg_openat_cnt: i64            = 0;

// Top-caching per-function state
var g_cg_toporder:         CgStr[>..<]       = [];
var g_cg_growth:           CgTopRegion[>..<] = [];
var g_cg_loopflushes:      CgLoopFlush[>..<] = [];
var g_cg_fn_reaches:       CgReachRec[>..<]  = [];
var g_cg_fn_reach_callees: i32[>..<]         = [];
var g_cg_loopparent:       i32[>..<]         = [];
var g_cg_loopstack:        i32[>..<]         = [];
var g_cg_loopcons:         CgStr[>..<]       = [];
var g_cg_lenslots:         CgLenSlot[>..<]   = [];
var g_cg_cachetops:        bool              = false;
var g_cg_topown:           bool              = false;
var g_cg_topglob:          bool              = false;
var g_cg_topcap:           bool              = false;
var g_cg_topdst:           bool              = false;
var g_cg_reftops:          bool              = false;
var g_cg_markers:          bool              = false;
var g_cg_refstk_tbl:       CgStrSlot[>..]    = [];
var g_cg_refstk_cnt:       i64               = 0;
var g_cg_capstk_tbl:       CgStrSlot[>..]    = [];
var g_cg_capstk_cnt:       i64               = 0;

// Loop divisor hoisting state
var g_cg_divmagic_tbl:  CgStrSlot[>..]   = [];
var g_cg_divmagic_cnt:  i64              = 0;
var g_cg_divmagic_vals: CgDivMagic[>..<] = [];
var g_cg_refd_spec:     u32              = NO_ID;
var g_cg_refd_ep:       u32              = 0;
var g_cg_refd_mark:     u32[>..<]        = [];

// ============================================================================
// Reset & Table Sizing
// ============================================================================

fn cg_ensure_type_tables() {
    let n = g_ast_types.len;
    while g_cg_ty_mangle.len < n { g_cg_ty_mangle.push(CgStr {}); }
    while g_cg_ty_fsize.len < n { g_cg_ty_fsize.push(-1); }
}

fn cg_ensure_inst_tables() {
    while g_cg_si_layout.len < g_tc_sinsts.len { g_cg_si_layout.push(CgLayout {}); }
    while g_cg_fat_si_mark.len < g_tc_sinsts.len { g_cg_fat_si_mark.push(0); }
    while g_cg_ei_vlo_off.len < g_tc_einsts.len {
        let ei = g_cg_ei_vlo_off.len;
        let en = g_ast_enums[g_tc_einsts[ei].en_id as i64];
        let base = g_cg_vlayouts.len as u32;
        g_cg_ei_vlo_off.push(base);
        var vi: u32 = 0;
        while vi < en.vars_len {
            g_cg_vlayouts.push(CgLayout {});
            g_cg_vtypes.push(NO_ID);
            vi += 1;
        }
    }
    while g_cg_tag_emitted.len < g_tc_einsts.len { g_cg_tag_emitted.push(0); }
    while g_cg_tag_prefix.len < g_tc_einsts.len { g_cg_tag_prefix.push(CgStr {}); }
    while g_cg_fat_ei_mark.len < g_tc_einsts.len { g_cg_fat_ei_mark.push(0); }
}

fn cg_ensure_spec_tables() {
    let n = g_tc_specs.len;
    while g_cg_sinfo.len < n { g_cg_sinfo.push(CgSpecInfo {}); }
    while g_cg_fromid.len < n { g_cg_fromid.push(0); }
    while g_cg_from_emitted.len < n { g_cg_from_emitted.push(0); }
    while g_cg_ername.len < n { g_cg_ername.push(CgStr {}); }
    while g_cg_thunk.len < n { g_cg_thunk.push(CgStr {}); }
    while g_cg_thunk_regions.len < n { g_cg_thunk_regions.push(0); }
    while g_cg_tglob_off.len < n { g_cg_tglob_off.push(0); }
    while g_cg_tglob_len.len < n { g_cg_tglob_len.push(0); }
    while g_cg_tglob_done.len < n { g_cg_tglob_done.push(0); }
    while g_cg_taskcode.len < n { g_cg_taskcode.push(CgTaskCode {}); }
    let n1 = n + 1; // index n is sentinel for nullptr (global init / render fns)
    while g_cg_stk_call_head.len < n1 { g_cg_stk_call_head.push(NO_ID); }
    while g_cg_stk_own.len < n1 { g_cg_stk_own.push(0); }
    while g_cg_stk_need.len < n1 { g_cg_stk_need.push(0); }
}

fn cg_ensure_var_tables() {
    let n = g_tc_vars.len;
    while g_cg_ix_id.len < n { g_cg_ix_id.push(-1); }
    while g_cg_gnames.len < n { g_cg_gnames.push(CgStr {}); }
    while g_cg_gstks.len < n { g_cg_gstks.push(CgStr {}); }
    while g_cg_gpool_fl.len < n { g_cg_gpool_fl.push(CgStr {}); }
    while g_cg_gpool_flstk.len < n { g_cg_gpool_flstk.push(CgStr {}); }
    while g_cg_gstatic.len < n { g_cg_gstatic.push(NO_ID); }
    while g_cg_gshared.len < n { g_cg_gshared.push(0); }
    while g_cg_poolglobals.len < n { g_cg_poolglobals.push(0); }
    while g_cg_captured.len < n { g_cg_captured.push(0); }
    while g_cg_knownroot.len < n { g_cg_knownroot.push(NO_ID); }
    while g_cg_splitroot.len < n { g_cg_splitroot.push(0); }
    while g_cg_vname_ep.len < n { g_cg_vname_ep.push(0); }
    while g_cg_vname.len < n { g_cg_vname.push(CgStr {}); }
    while g_cg_vstk_ep.len < n { g_cg_vstk_ep.push(0); }
    while g_cg_vstk.len < n { g_cg_vstk.push(CgStr {}); }
    while g_cg_vpool_ep.len < n { g_cg_vpool_ep.push(0); }
    while g_cg_vpool_fl.len < n { g_cg_vpool_fl.push(CgStr {}); }
    while g_cg_vpool_flstk.len < n { g_cg_vpool_flstk.push(CgStr {}); }
    while g_cg_fvptr_ep.len < n { g_cg_fvptr_ep.push(0); }
    while g_cg_nrvo.len < n { g_cg_nrvo.push(CgNrvoDest {}); }
    while g_cg_refalias_ep.len < n { g_cg_refalias_ep.push(0); }
    while g_cg_refalias.len < n { g_cg_refalias.push(NO_ID); }
    while g_cg_aliaspath.len < n { g_cg_aliaspath.push(NO_ID); }
    while g_cg_aliasbound_ep.len < n { g_cg_aliasbound_ep.push(0); }
    while g_cg_ibfixed_ep.len < n { g_cg_ibfixed_ep.push(0); }
    while g_cg_ibfixed.len < n { g_cg_ibfixed.push(CgStr {}); }
    while g_cg_view_ep.len < n { g_cg_view_ep.push(0); }
    while g_cg_view_base.len < n { g_cg_view_base.push(CgStr {}); }
    while g_cg_view_len.len < n { g_cg_view_len.push(CgStr {}); }
    while g_cg_refd_mark.len < n { g_cg_refd_mark.push(0); }
}

fn cg_ensure_node_tables() {
}

fn cg_ensure_file_tables() {
    let n = g_prog_files.len;
    while g_cg_filerefs.len < n { g_cg_filerefs.push(CgStr {}); }
    while g_cg_debugfiles.len < n { g_cg_debugfiles.push(CgStr {}); }
}

fn cg_reset() {
    g_cg_failed = false;
    g_cg_err.clear();
    g_cg_pool.clear();
    g_cg_reach_pool.clear();
    g_cg_sb.clear();
    g_cg_tmp.clear();
    g_cg_tmp2.clear();
    g_cg_nest.clear();
    g_cg_predefs.clear();
    g_cg_tdecls.clear();
    g_cg_pdata.clear();
    g_cg_data.clear();
    g_cg_gblock.clear();
    g_cg_protos.clear();
    g_cg_inline_protos.clear();
    g_cg_inline_code.clear();
    g_cg_callable_code.clear();
    g_cg_dispcode.clear();
    g_cg_task_holder_code.clear();
    g_cg_code.clear();
    g_cg_exportprotos.clear();
    g_cg_body.clear();
    g_cg_paramcopies.clear();
    g_cg_head.clear();
    g_cg_result.clear();
    g_cg_header_out.clear();
    g_cg_debugmap.clear();
    g_cg_natvis.clear();
    g_cg_usesthreads = false;
    g_cg_has_thread_globals = false;
    g_cg_usestasks = false;
    g_cg_corebuiltins = false;
    g_cg_has_raw_export = false;
    g_cg_has_cfnptr = false;
    g_cg_raw_mainstacks = 0;
    g_cg_raw_stride = 0;
    g_cg_dlbinds = 0;
    g_cg_vtmpn = 0;
    g_cg_relrootmax = 0;
    g_cg_growu8 = NO_ID;
    g_cg_lastlinefile = -1;
    g_cg_lastlineno = 0;
    g_cg_lastlinepos = -1;
    g_cg_filerefs.clear();
    g_cg_debugfiles.clear();
    g_cg_fileref_n = 0;
    g_cg_locrefs.clear();
    g_cg_usedexterns.clear();

    g_cg_used_tbl.clear(); g_cg_used_cnt = 0;
    g_cg_mangles_tbl.clear(); g_cg_mangles_cnt = 0;
    g_cg_mown_tbl.clear(); g_cg_mown_cnt = 0;
    g_cg_mown_nodes.clear();
    g_cg_ctypes_tbl.clear(); g_cg_ctypes_cnt = 0;
    g_cg_ct_names.clear();
    g_cg_cdef_tbl.clear(); g_cg_cdef_cnt = 0;
    g_cg_slicects_tbl.clear(); g_cg_slicects_cnt = 0;
    g_cg_tagbases_tbl.clear(); g_cg_tagbases_cnt = 0;
    g_cg_sizefns_tbl.clear(); g_cg_sizefns_cnt = 0;
    g_cg_eqfns_tbl.clear(); g_cg_eqfns_cnt = 0;
    g_cg_verifyfns_tbl.clear(); g_cg_verifyfns_cnt = 0;
    g_cg_strdata_tbl.clear(); g_cg_strdata_cnt = 0;
    g_cg_strval_tbl.clear(); g_cg_strval_cnt = 0;
    g_cg_blobdata_tbl.clear(); g_cg_blobdata_cnt = 0;
    g_cg_queues_tbl.clear(); g_cg_queues_cnt = 0;
    g_cg_renderfns_tbl.clear(); g_cg_renderfns_cnt = 0;
    g_cg_ctgt_tbl.clear(); g_cg_ctgt_cnt = 0;
    g_cg_ctgt_spec.clear();
    g_cg_ctgt_next.clear();
    g_cg_str_vals.clear();
    g_cg_gstk_tbl.clear(); g_cg_gstk_cnt = 0;

    g_cg_ty_mangle.clear();
    g_cg_ty_fsize.clear();
    g_cg_lo_offs.clear();
    g_cg_si_layout.clear();
    g_cg_ei_vlo_off.clear();
    g_cg_vlayouts.clear();
    g_cg_vtypes.clear();
    g_cg_tag_emitted.clear();
    g_cg_tag_prefix.clear();
    g_cg_ix_id.clear();
    g_cg_ix_next = 0;
    g_cg_fat_ep = 0;
    g_cg_fat_si_mark.clear();
    g_cg_fat_ei_mark.clear();
    g_cg_fat_cache.clear();
    g_cg_rt_ext_cache.clear();

    g_cg_sinfo.clear();
    g_cg_sinfo_fvs.clear();
    g_cg_sinfo_glbs.clear();
    g_cg_livespecs.clear();
    g_cg_fromid.clear();
    g_cg_from_emitted.clear();
    g_cg_from_next = 0;
    g_cg_ername.clear();
    g_cg_erqueue.clear();
    g_cg_thunk.clear();
    g_cg_thunk_regions.clear();
    g_cg_global_regions = 0;
    g_cg_tglob_off.clear();
    g_cg_tglob_len.clear();
    g_cg_tglob_done.clear();
    g_cg_tglob_vars.clear();
    g_cg_taskcode.clear();
    g_cg_task_boxes.clear();
    g_cg_disp_entries.clear();
    g_cg_disp_specs.clear();
    g_cg_spectexts.clear();
    g_cg_spectext_names.clear();
    g_cg_unit_ends.clear();
    g_cg_renderqueue.clear();
    g_cg_rendering.clear();

    g_cg_stk_call_head.clear();
    g_cg_stk_calls.clear();
    g_cg_stk_own.clear();
    g_cg_stk_need.clear();

    g_cg_gnames.clear();
    g_cg_gstks.clear();
    g_cg_gpool_fl.clear();
    g_cg_gpool_flstk.clear();
    g_cg_gstatic.clear();
    g_cg_gshared.clear();
    g_cg_poolglobals.clear();
    g_cg_captured.clear();
    g_cg_knownroot.clear();
    g_cg_splitroot.clear();

    g_cg_curspec = NO_ID;
    g_cg_emiter = false;
    g_cg_ind = 1;
    g_cg_tmpn = 0;
    g_cg_stknext = 0;
    g_cg_stkmax = 0;
    g_cg_spexpr = CgStr {};
    g_cg_termjump = false;
    g_cg_tailrf = false;
    g_cg_tailrf_flushed = false;
    g_cg_locnow = false;
    g_cg_fn_ep = 1;

    g_cg_fnused_tbl.clear(); g_cg_fnused_cnt = 0;
    g_cg_fnsfx_tbl.clear(); g_cg_fnsfx_cnt = 0;
    g_cg_vname_ep.clear(); g_cg_vname.clear();
    g_cg_vstk_ep.clear(); g_cg_vstk.clear();
    g_cg_vpool_ep.clear(); g_cg_vpool_fl.clear(); g_cg_vpool_flstk.clear();
    g_cg_fvptr_ep.clear();
    g_cg_nrvo.clear();
    g_cg_refalias_ep.clear(); g_cg_refalias.clear(); g_cg_aliaspath.clear();
    g_cg_aliasbound_ep.clear();
    g_cg_ibfixed_ep.clear(); g_cg_ibfixed.clear();
    g_cg_view_ep.clear(); g_cg_view_base.clear(); g_cg_view_len.clear();
    g_cg_substs.clear();
    g_cg_fills.clear();

    g_cg_cscopes.clear();
    g_cg_scope_saves.clear();
    g_cg_scope_defers.clear();
    g_cg_fdstsaves.clear();
    g_cg_dsttop0.clear();
    g_cg_poolbases.clear();
    g_cg_fieldviews.clear();
    g_cg_fv_paths.clear();
    g_cg_openat_tbl.clear(); g_cg_openat_cnt = 0;

    g_cg_toporder.clear();
    g_cg_growth.clear();
    g_cg_loopflushes.clear();
    g_cg_fn_reaches.clear();
    g_cg_fn_reach_callees.clear();
    g_cg_loopparent.clear();
    g_cg_loopstack.clear();
    g_cg_loopcons.clear();
    g_cg_lenslots.clear();
    g_cg_cachetops = false;
    g_cg_topown = false;
    g_cg_topglob = false;
    g_cg_topcap = false;
    g_cg_topdst = false;
    g_cg_reftops = false;
    g_cg_markers = false;
    g_cg_refstk_tbl.clear(); g_cg_refstk_cnt = 0;
    g_cg_capstk_tbl.clear(); g_cg_capstk_cnt = 0;
    g_cg_divmagic_tbl.clear(); g_cg_divmagic_cnt = 0;
    g_cg_divmagic_vals.clear();
    g_cg_refd_spec = NO_ID;
    g_cg_refd_ep = 0;
    g_cg_refd_mark.clear();

    cg_ensure_type_tables();
    cg_ensure_inst_tables();
    cg_ensure_spec_tables();
    cg_ensure_var_tables();
    cg_ensure_node_tables();
    cg_ensure_file_tables();
}

// ============================================================================
// String Pool (`g_cg_pool`) & `CgStr` Helpers
// ============================================================================

fn cg_str(s: CgStr) -> const u8[:] {
    let off = s.off as i64;
    return g_cg_pool[off..(off + s.len)];
}

fn cg_str_empty(s: CgStr) -> bool {
    return s.len == 0;
}

fn cg_str_eq(a: CgStr, b: CgStr) -> bool {
    if a.len != b.len { return false; }
    if a.off == b.off { return true; }
    return sh_bytes_eq(cg_str(a), cg_str(b));
}

fn cg_str_eq_s(a: CgStr, s: const u8[:]) -> bool {
    return sh_bytes_eq(cg_str(a), s);
}

fn cg_str_begin() -> u32 {
    return g_cg_sb.len as u32;
}

fn cg_str_end(mark: u32) -> CgStr {
    let m = mark as i64;
    let n = g_cg_sb.len - m;
    let off = g_cg_pool.len as u32;
    if n > 0 {
        g_cg_pool.append(g_cg_sb[m..g_cg_sb.len]);
        g_cg_sb.pop_n(n);
    }
    return CgStr { off: off, len: n as u32 };
}

fn cg_str_push_s(s: const u8[:]) {
    g_cg_sb.append(s);
}

fn cg_str_push_c(c: u8) {
    g_cg_sb.push(c);
}

fn cg_str_push_ast(s: AstSpan) {
    g_cg_sb.append(ast_str(s));
}

fn cg_str_push_str(s: CgStr) {
    if s.len == 0 { return; }
    g_cg_sb.append(cg_str(s));
}

fn cg_str_push_i64(v: i64) {
    sh_append_i64(g_cg_sb, v);
}

fn cg_str_push_u64(v: u64) {
    sh_append_u64(g_cg_sb, v);
}

fn cg_str_add(s: const u8[:]) -> CgStr {
    let off = g_cg_pool.len as u32;
    g_cg_pool.append(s);
    return CgStr { off: off, len: s.len as u32 };
}

fn cg_str_from_ast(s: AstSpan) -> CgStr {
    return cg_str_add(ast_str(s));
}

fn cg_str_i64(v: i64) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_i64(v);
    return cg_str_end(off);
}

fn cg_cat2(a: CgStr, b: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_str(a);
    cg_str_push_str(b);
    return cg_str_end(off);
}

fn cg_cat_ss(a: const u8[:], b: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s(a);
    cg_str_push_str(b);
    return cg_str_end(off);
}

fn cg_cat_sc(a: CgStr, b: const u8[:]) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_str(a);
    cg_str_push_s(b);
    return cg_str_end(off);
}

fn cg_cat_si(a: const u8[:], v: i64) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s(a);
    cg_str_push_i64(v);
    return cg_str_end(off);
}

fn cg_cat_s_str_s(a: const u8[:], b: CgStr, c: const u8[:]) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s(a);
    cg_str_push_str(b);
    cg_str_push_s(c);
    return cg_str_end(off);
}

fn cg_cat_str_s_str(a: CgStr, b: const u8[:], c: CgStr) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_str(a);
    cg_str_push_s(b);
    cg_str_push_str(c);
    return cg_str_end(off);
}

fn cg_cat_str_s_i(a: CgStr, b: const u8[:], v: i64) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_str(a);
    cg_str_push_s(b);
    cg_str_push_i64(v);
    return cg_str_end(off);
}

// ============================================================================
// Open-Addressing O(1) String Hash Tables (`CgStrSlot`)
// ============================================================================

fn cg_hash_bytes(s: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    var i: i64 = 0;
    while i < s.len {
        h = (h ^ s[i]) * 1099511628211;
        i += 1;
    }
    return h | 1;
}

fn cg_smap_rehash(tbl: CgStrSlot[>..]&, new_cap: i64) {
    g_cg_rehash_tmp.clear();
    var i: i64 = 0;
    while i < tbl.len {
        if tbl[i].hash != 0 { g_cg_rehash_tmp.push(tbl[i]); }
        i += 1;
    }
    tbl.clear();
    i = 0;
    while i < new_cap {
        tbl.push(CgStrSlot {});
        i += 1;
    }
    let mask = (new_cap - 1) as u64;
    i = 0;
    while i < g_cg_rehash_tmp.len {
        let entry = g_cg_rehash_tmp[i];
        var idx = (entry.hash & mask) as i64;
        while tbl[idx].hash != 0 {
            idx = (((idx + 1) as u64) & mask) as i64;
        }
        tbl[idx] = entry;
        i += 1;
    }
}

fn cg_smap_get(tbl: const CgStrSlot[:], key: const u8[:]) -> bool, u32 {
    if tbl.len == 0 { return false, 0; }
    let h = cg_hash_bytes(key);
    let mask = (tbl.len - 1) as u64;
    var idx = (h & mask) as i64;
    loop {
        let sl = tbl[idx];
        if sl.hash == 0 { return false, 0; }
        if sl.hash == h && cg_str_eq_s(sl.key, key) { return true, sl.val; }
        idx = (((idx + 1) as u64) & mask) as i64;
    }
}

fn cg_smap_get_str(tbl: const CgStrSlot[:], key: CgStr) -> bool, u32 {
    return cg_smap_get(tbl, cg_str(key));
}

fn cg_smap_put(tbl: CgStrSlot[>..]&, cnt: i64&, key: CgStr, val: u32) -> bool {
    if tbl.len == 0 {
        cg_smap_rehash(tbl, 32);
    } else if (cnt + 1) * 10 >= tbl.len * 7 {
        cg_smap_rehash(tbl, tbl.len * 2);
    }
    let h = cg_hash_bytes(cg_str(key));
    let mask = (tbl.len - 1) as u64;
    var idx = (h & mask) as i64;
    loop {
        let sl = tbl[idx];
        if sl.hash == 0 {
            tbl[idx] = CgStrSlot { hash: h, key: key, val: val };
            cnt += 1;
            return true;
        }
        if sl.hash == h && cg_str_eq(sl.key, key) {
            tbl[idx].val = val;
            return false;
        }
        idx = (((idx + 1) as u64) & mask) as i64;
    }
}

fn cg_sset_has(tbl: const CgStrSlot[:], key: const u8[:]) -> bool {
    let found, _ = cg_smap_get(tbl, key);
    return found;
}

fn cg_sset_has_str(tbl: const CgStrSlot[:], key: CgStr) -> bool {
    let found, _ = cg_smap_get_str(tbl, key);
    return found;
}

fn cg_sset_insert(tbl: CgStrSlot[>..]&, cnt: i64&, key: CgStr) -> bool {
    return cg_smap_put(tbl, cnt, key, 1);
}

fn cg_strmap_get(tbl: const CgStrSlot[:], key: CgStr) -> bool, CgStr {
    let ok, idx = cg_smap_get_str(tbl, key);
    if !ok { return false, CgStr {}; }
    return true, g_cg_str_vals[idx as i64];
}

fn cg_strmap_put(tbl: CgStrSlot[>..]&, cnt: i64&, key: CgStr, val: CgStr) -> bool {
    let idx = g_cg_str_vals.len as u32;
    g_cg_str_vals.push(val);
    return cg_smap_put(tbl, cnt, key, idx);
}

// ============================================================================
// Output Buffer & LIFO Nested Buffer (`g_cg_nest`) Helpers
// ============================================================================

fn cg_out_s(buf: u8[>..]&, s: const u8[:]) {
    buf.append(s);
}

fn cg_out_c(buf: u8[>..]&, c: u8) {
    buf.push(c);
}

fn cg_out_str(buf: u8[>..]&, s: CgStr) {
    if s.len == 0 { return; }
    buf.append(cg_str(s));
}

fn cg_out_ast(buf: u8[>..]&, s: AstSpan) {
    if s.len == 0 { return; }
    buf.append(ast_str(s));
}

fn cg_out_i64(buf: u8[>..]&, v: i64) {
    sh_append_i64(buf, v);
}

fn cg_out_u64(buf: u8[>..]&, v: u64) {
    sh_append_u64(buf, v);
}

// Body line builders (target: g_cg_body)
fn cg_b_ind() {
    sh_append_spaces(g_cg_body, (g_cg_ind as i64) * 4);
}

fn cg_b_s(s: const u8[:]) {
    g_cg_body.append(s);
}

fn cg_b_c(c: u8) {
    g_cg_body.push(c);
}

fn cg_b_str(s: CgStr) {
    if s.len == 0 { return; }
    g_cg_body.append(cg_str(s));
}

fn cg_b_i64(v: i64) {
    sh_append_i64(g_cg_body, v);
}

fn cg_b_nl() {
    g_cg_body.push('\n');
}

fn cg_l1(s: const u8[:]) {
    cg_b_ind();
    cg_b_s(s);
    cg_b_nl();
}

fn cg_l1_str(s: CgStr) {
    cg_b_ind();
    cg_b_str(s);
    cg_b_nl();
}

fn cg_l2(a: const u8[:], b: CgStr) {
    cg_b_ind();
    cg_b_s(a);
    cg_b_str(b);
    cg_b_nl();
}

fn cg_l3(a: const u8[:], b: CgStr, c: const u8[:]) {
    cg_b_ind();
    cg_b_s(a);
    cg_b_str(b);
    cg_b_s(c);
    cg_b_nl();
}

// LIFO nested buffer (`g_cg_nest`) builders — zero local data stacks across recursion!
fn cg_nest_mark() -> i64 {
    return g_cg_nest.len;
}

fn cg_nest_s(s: const u8[:]) {
    g_cg_nest.append(s);
}

fn cg_nest_c(c: u8) {
    g_cg_nest.push(c);
}

fn cg_nest_str(s: CgStr) {
    if s.len == 0 { return; }
    g_cg_nest.append(cg_str(s));
}

fn cg_nest_i64(v: i64) {
    sh_append_i64(g_cg_nest, v);
}

fn cg_nest_pop(mark: i64) {
    if g_cg_nest.len > mark {
        g_cg_nest.pop_n(g_cg_nest.len - mark);
    }
}

fn cg_nest_flush(dst: u8[>..]&, mark: i64) {
    if g_cg_nest.len > mark {
        dst.append(g_cg_nest[mark..g_cg_nest.len]);
        g_cg_nest.pop_n(g_cg_nest.len - mark);
    }
}

fn cg_nest_to_str(mark: i64) -> CgStr {
    let off = g_cg_pool.len as u32;
    if g_cg_nest.len > mark {
        g_cg_pool.append(g_cg_nest[mark..g_cg_nest.len]);
        g_cg_nest.pop_n(g_cg_nest.len - mark);
    }
    return CgStr { off: off, len: (g_cg_pool.len as u32) - off };
}

fn cg_reach_str(s: CgStr) -> const u8[:] {
    return g_cg_reach_pool[(s.off as i64)..((s.off + s.len) as i64)];
}

fn cg_reach_add(s: const u8[:]) -> CgStr {
    let off = g_cg_reach_pool.len as u32;
    g_cg_reach_pool.append(s);
    return CgStr { off: off, len: s.len as u32 };
}

fn cg_reach_from_nest(mark: i64) -> CgStr {
    let off = g_cg_reach_pool.len as u32;
    if g_cg_nest.len > mark {
        g_cg_reach_pool.append(g_cg_nest[mark..g_cg_nest.len]);
        g_cg_nest.pop_n(g_cg_nest.len - mark);
    }
    return CgStr { off: off, len: (g_cg_reach_pool.len as u32) - off };
}

// ============================================================================
// Errors, Naming, String Literals, Debug Lines & Locations
// ============================================================================

fn cg_fail(fileidx: i32, line: u32, msg: const u8[:]) {
    if g_cg_failed { return; }
    g_cg_failed = true;
    g_cg_err.clear();
    if fileidx >= 0 && fileidx < g_prog_files.len {
        g_cg_err.append(ast_str(g_prog_files[fileidx as i64].path));
        g_cg_err.push(':');
        sh_append_u64(g_cg_err, line);
        g_cg_err.append(": ");
    }
    g_cg_err.append("codegen: ");
    g_cg_err.append(msg);
}

fn cg_is_stdlib_file(fileidx: i32) -> bool {
    if fileidx < 0 || fileidx >= g_prog_files.len { return false; }
    let pk = g_prog_files[fileidx as i64].pkg;
    return pk >= 0 && pk < g_prog_pkgs.len && g_prog_pkgs[pk as i64].is_stdlib;
}

// C string literal (quotes included) with 3-digit octal escapes and MSVC 4000B split.
fn cg_cstr_into(out: u8[>..]&, v: const u8[:]) {
    out.push('"');
    let split = v.len > 4000;
    var piece: i64 = 0;
    var i:     i64 = 0;
    while i < v.len {
        let u = v[i];
        if u == '"' || u == '\\' {
            out.push('\\');
            out.push(u);
        } else if u >= 32 && u < 127 {
            out.push(u);
        } else {
            out.push('\\');
            out.push('0' + ((u >> 6) & 7));
            out.push('0' + ((u >> 3) & 7));
            out.push('0' + (u & 7));
        }
        if split {
            piece += 1;
            if (u == '\n' || piece == 4000) && i + 1 < v.len {
                out.append("\"\n    \"");
                piece = 0;
            }
        }
        i += 1;
    }
    out.push('"');
}

fn cg_cstr(v: const u8[:]) -> CgStr {
    let off = g_cg_pool.len as u32;
    cg_cstr_into(g_cg_pool, v);
    return CgStr { off: off, len: (g_cg_pool.len as u32) - off };
}

fn cg_sanitize(name: const u8[:]) -> CgStr {
    let off = cg_str_begin();
    if name.len == 0 {
        cg_str_push_s("_");
    } else {
        var i: i64 = 0;
        while i < name.len {
            let c = name[i];
            cg_str_push_c(if c == '#' { '_' } else { c });
            i += 1;
        }
    }
    cg_str_push_s("_g");
    return cg_str_end(off);
}

fn cg_sanitize_ast(name: AstSpan) -> CgStr {
    return cg_sanitize(ast_str(name));
}

fn cg_sanitize_ns(ns: const u8[:], name: const u8[:]) -> CgStr {
    if ns.len == 0 { return cg_sanitize(name); }
    let off = cg_str_begin();
    cg_str_push_s(ns);
    cg_str_push_c('_');
    cg_str_push_s(name);
    cg_str_push_s("_g");
    cg_str_push_i64(ns.len);
    return cg_str_end(off);
}

fn cg_sanitize_ns_ast(ns: AstSpan, name: AstSpan) -> CgStr {
    return cg_sanitize_ns(ast_str(ns), ast_str(name));
}

fn cg_unique(base: CgStr) -> CgStr {
    if !cg_sset_has_str(g_cg_used_tbl[..], base) {
        let _ = cg_sset_insert(g_cg_used_tbl, g_cg_used_cnt, base);
        return base;
    }
    var n: i64 = 2;
    loop {
        let s = cg_cat_str_s_i(base, "_", n);
        if !cg_sset_has_str(g_cg_used_tbl[..], s) {
            let _ = cg_sset_insert(g_cg_used_tbl, g_cg_used_cnt, s);
            return s;
        }
        n += 1;
    }
}

fn cg_unique_s(base: const u8[:]) -> CgStr {
    return cg_unique(cg_str_add(base));
}

fn cg_unique2(base: CgStr) -> CgStr {
    if !cg_sset_has_str(g_cg_fnused_tbl[..], base) && !cg_sset_has_str(g_cg_used_tbl[..], base) {
        let _ = cg_sset_insert(g_cg_fnused_tbl, g_cg_fnused_cnt, base);
        return base;
    }
    let has_s, prev_n = cg_smap_get_str(g_cg_fnsfx_tbl[..], base);
    var n: i64 = if has_s { prev_n } else { 2 };
    loop {
        let s = cg_cat_str_s_i(base, "_", n);
        if !cg_sset_has_str(g_cg_fnused_tbl[..], s) && !cg_sset_has_str(g_cg_used_tbl[..], s) {
            let _ = cg_smap_put(g_cg_fnsfx_tbl, g_cg_fnsfx_cnt, base, (n + 1) as u32);
            let _ = cg_sset_insert(g_cg_fnused_tbl, g_cg_fnused_cnt, s);
            return s;
        }
        n += 1;
    }
}

fn cg_t() -> CgStr {
    let n = g_cg_tmpn;
    g_cg_tmpn += 1;
    return cg_cat_si("t", n);
}

fn cg_lbl() -> CgStr {
    let n = g_cg_tmpn;
    g_cg_tmpn += 1;
    return cg_cat_si("L", n);
}

fn cg_vtmp() -> CgStr {
    let n = g_cg_vtmpn;
    g_cg_vtmpn += 1;
    return cg_cat_si("v", n);
}

fn cg_sp_idx(k: i32) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s("K_STACK(");
    cg_str_push_str(g_cg_spexpr);
    cg_str_push_s(" + ");
    cg_str_push_i64(k);
    cg_str_push_c(')');
    return cg_str_end(off);
}

fn cg_sp_top() -> CgStr {
    return cg_cat_str_s_i(g_cg_spexpr, " + ", g_cg_stknext);
}

fn cg_fresh_lv(s: CgStr, tid: u32) -> CgDst {
    return CgDst {
        k:     DK_LVALUE,
        s:     s,
        t:     tid,
        fresh: !g_cg_opts.noelide,
    };
}

// Debug file paths & `#line` directives
fn cg_debug_file_path(fileidx: i32) -> CgStr {
    cg_ensure_file_tables();
    if fileidx < 0 || fileidx >= g_prog_files.len { return CgStr {}; }
    let cached = g_cg_debugfiles[fileidx as i64];
    if cached.len > 0 { return cached; }
    let raw = ast_str(g_prog_files[fileidx as i64].path);
    let off = cg_str_begin();
    var i: i64 = 0;
    while i < raw.len {
        let c = raw[i];
        cg_str_push_c(if c == '\\' { '/' } else { c });
        i += 1;
    }
    let res = cg_str_end(off);
    g_cg_debugfiles[fileidx as i64] = res;
    return res;
}

fn cg_line_directive(fileidx: i32, line: u32) -> CgStr {
    if !g_cg_opts.debuglines || line == 0 || fileidx < 0 || fileidx >= g_prog_files.len {
        return CgStr {};
    }
    let path = cg_debug_file_path(fileidx);
    if path.len == 0 { return CgStr {}; }
    let qpath = cg_cstr(cg_str(path));
    let off = cg_str_begin();
    cg_str_push_s("#line ");
    cg_str_push_u64(line);
    cg_str_push_c(' ');
    cg_str_push_str(qpath);
    cg_str_push_c('\n');
    return cg_str_end(off);
}

fn cg_reset_debug_line() -> const u8[:] {
    if g_cg_opts.debuglines { return "#line 1 \"<k-generated>\"\n"; }
    return "";
}

fn cg_emit_line(fileidx: i32, line: u32) {
    if !g_cg_opts.debuglines || line == 0 || fileidx < 0 || fileidx >= g_prog_files.len {
        return;
    }
    if fileidx == g_cg_lastlinefile && line == g_cg_lastlineno && g_cg_body.len == g_cg_lastlinepos {
        return;
    }
    let dir = cg_line_directive(fileidx, line);
    if dir.len == 0 { return; }
    cg_b_str(dir);
    g_cg_lastlinefile = fileidx;
    g_cg_lastlineno = line;
    g_cg_lastlinepos = g_cg_body.len;
}

fn cg_file_ref(fileidx: i32) -> CgStr {
    cg_ensure_file_tables();
    if fileidx >= 0 && fileidx < g_cg_filerefs.len && g_cg_filerefs[fileidx as i64].len > 0 {
        return g_cg_filerefs[fileidx as i64];
    }
    g_cg_tmp2.clear();
    if fileidx >= 0 && fileidx < g_prog_files.len {
        let raw = ast_str(g_prog_files[fileidx as i64].path);
        var rel: u8[>..] = [];
        if fs_is_abs_path(raw) && g_prog_files.len > 0 && !fs_is_abs_path(ast_str(g_prog_files[0].path)) {
            var cur: u8[>..] = [];
            fs_abs_path(".", cur);
            if cur.len > 0 { fs_relative_to(raw, cur[..], rel); }
        }
        let src_path: const u8[:] = if rel.len > 0 { rel[..] } else { raw };
        var i: i64 = 0;
        while i < src_path.len {
            let c = src_path[i];
            g_cg_tmp2.push(if c == '\\' { '/' } else { c });
            i += 1;
        }
    } else {
        g_cg_tmp2.push('?');
    }
    let name = cg_unique(cg_cat_si("k_file", g_cg_fileref_n));
    g_cg_fileref_n += 1;
    let lit = cg_cstr(g_cg_tmp2[..]);
    cg_out_s(g_cg_data, cg_vis_def());
    cg_out_s(g_cg_data, "const char ");
    cg_out_str(g_cg_data, name);
    cg_out_s(g_cg_data, "[]");
    cg_out_s(g_cg_data, cg_init_open());
    cg_out_str(g_cg_data, lit);
    cg_out_s(g_cg_data, cg_init_close());
    cg_out_s(g_cg_data, ";\n");
    if fileidx >= 0 && fileidx < g_cg_filerefs.len {
        g_cg_filerefs[fileidx as i64] = name;
    }
    return name;
}

fn cg_at_caller(fileidx: i32) -> bool {
    return g_cg_curspec != NO_ID && g_cg_sinfo[g_cg_curspec as i64].located && cg_is_stdlib_file(fileidx);
}

fn cg_loc_file(fileidx: i32) -> CgStr {
    if cg_at_caller(fileidx) { return cg_str_add("k_at->file"); }
    return cg_file_ref(fileidx);
}

fn cg_loc_line(fileidx: i32, line: u32) -> CgStr {
    if cg_at_caller(fileidx) { return cg_str_add("k_at->line"); }
    return cg_str_i64(line);
}

fn cg_loc_args(fileidx: i32, line: u32) -> CgStr {
    let f = cg_loc_file(fileidx);
    let l = cg_loc_line(fileidx, line);
    return cg_cat_str_s_str(f, ", ", l);
}

fn cg_caller_loc(fileidx: i32, line: u32) -> CgStr {
    if cg_at_caller(fileidx) { return cg_str_add("k_at"); }
    var i: i64 = 0;
    while i < g_cg_locrefs.len {
        let lr = g_cg_locrefs[i];
        if lr.fileidx == fileidx && lr.line == line {
            return cg_cat_ss("&", lr.cname);
        }
        i += 1;
    }
    let file = cg_file_ref(fileidx);
    let name = cg_unique(cg_cat_si("k_loc", g_cg_locrefs.len));
    cg_out_s(g_cg_data, cg_vis_def());
    cg_out_s(g_cg_data, "const k_loc ");
    cg_out_str(g_cg_data, name);
    cg_out_s(g_cg_data, cg_init_open());
    cg_out_s(g_cg_data, "{ ");
    cg_out_str(g_cg_data, file);
    cg_out_s(g_cg_data, ", ");
    cg_out_u64(g_cg_data, line);
    cg_out_s(g_cg_data, " }");
    cg_out_s(g_cg_data, cg_init_close());
    cg_out_s(g_cg_data, ";\n");
    g_cg_locrefs.push(CgLocRef { fileidx: fileidx, line: line, cname: name });
    return cg_cat_ss("&", name);
}

fn cg_ovf_loc_args(s: i8, fileidx: i32, line: u32) -> CgStr {
    if ast_int_is_unsigned(s) { return CgStr {}; }
    let la = cg_loc_args(fileidx, line);
    return cg_cat_ss(", ", la);
}

// ============================================================================
// Integer / Layout Low-Level Helpers
// ============================================================================

fn cg_int_bits(s: i8) -> i64 {
    match s {
        IS_I8, IS_U8 => 8,
        IS_I16, IS_U16 => 16,
        IS_I32, IS_U32 => 32,
        _ => 64,
    }
}

fn cg_int_size(s: i8) -> i64 {
    return cg_int_bits(s) / 8;
}

fn cg_prefix_bytes(ls: i8) -> i64 {
    if ls == IS_VARINT { return 1; }
    return cg_int_size(ls);
}

fn cg_limited_len_storage(cap: i64) -> i8 {
    if cap <= 255 { return IS_U8; }
    if cap <= 65535 { return IS_U16; }
    if cap <= 4294967295 { return IS_U32; }
    return IS_U64;
}

fn cg_add_layout_bytes(a: i64, b: i64) -> i64 {
    if b > CG_INT64_MAX - a { return CG_INT64_MAX; }
    return a + b;
}

fn cg_int_ct(s: i8, unaligned: bool) -> const u8[:] {
    match s {
        IS_I8 => "int8_t",
        IS_I16 => if unaligned { "k_i16" } else { "int16_t" },
        IS_I32 => if unaligned { "k_i32" } else { "int32_t" },
        IS_U8 => "uint8_t",
        IS_U16 => if unaligned { "k_u16" } else { "uint16_t" },
        IS_U32 => if unaligned { "k_u32" } else { "uint32_t" },
        IS_U64 => if unaligned { "k_u64" } else { "uint64_t" },
        _ => if unaligned { "k_i64" } else { "int64_t" },
    }
}

fn cg_int_sfx(s: i8) -> const u8[:] {
    match s {
        IS_I8 => "i8",
        IS_I16 => "i16",
        IS_I32 => "i32",
        IS_U8 => "u8",
        IS_U16 => "u16",
        IS_U32 => "u32",
        IS_U64 => "u64",
        _ => "i64",
    }
}

fn cg_rel_ct(s: i8, uns: bool) -> const u8[:] {
    match cg_int_size(s) {
        1 => if uns { "uint8_t" } else { "int8_t" },
        2 => if uns { "k_u16" } else { "k_i16" },
        4 => if uns { "k_u32" } else { "k_i32" },
        _ => if uns { "k_u64" } else { "k_i64" },
    }
}

fn cg_rel_ct_ty(rt: u32) -> const u8[:] {
    let t = g_ast_types[rt as i64];
    let has_pool = t.detail_id < g_tc_ty_pool.len && g_tc_ty_pool[t.detail_id as i64] != NO_ID;
    return cg_rel_ct(t.storage, has_pool);
}

fn cg_fl_entry_size(vid: u32) -> const u8[:] {
    if g_tc_vars[vid as i64].ru_mode == RU_SLICES { return "K_SPAN_NODE"; }
    return "8";
}

pure fn cg_split_c_valid(n: i64) -> bool
    ensures exact: result == (1 <= n && n <= 64)
{
    return 1 <= n && n <= 64;
}

pure fn cg_shard_bucket(acc: i64, total: i64, nshards: i64) -> i64
    requires valid_n: 1 <= nshards && nshards <= 64
    requires bounded: 0 <= acc && acc <= total && total <= 1073741824
    ensures in_range: 0 <= result && result < nshards
{
    if total <= 0 || nshards == 1 { return 0; }
    let b = (acc * nshards) / total;
    if b < 0 { return 0; }
    if b >= nshards { return nshards - 1; }
    return b;
}

fn cg_vis_fn() -> const u8[:] {
    return if g_cg_opts.split_c > 1 { "K_SHARD_FN " } else { "static " };
}

fn cg_vis_def() -> const u8[:] {
    return if g_cg_opts.split_c > 1 { "K_SHARD_DEF " } else { "static " };
}

fn cg_init_open() -> const u8[:] {
    return if g_cg_opts.split_c > 1 { " K_SHARD_INIT(" } else { " = " };
}

fn cg_init_close() -> const u8[:] {
    return if g_cg_opts.split_c > 1 { ")" } else { "" };
}

fn cg_fn_attrs(sp: u32) -> const u8[:] {
    let fl = g_tc_specs[sp as i64].flags;
    if (fl & SPF_OUTOFLINE) != 0 { return "K_NOINLINE "; }
    if (fl & SPF_CINLINE) != 0 && g_cg_opts.split_c <= 1 { return "K_INLINE "; }
    return "";
}

fn cg_purity_attr(sp_id: u32) -> const u8[:] {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len || sp_id >= g_cg_sinfo.len { return ""; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags & FNF_PURE) == 0 || (sf.flags & FNF_TOTAL) == 0 { return ""; }
    if (sf.flags & (FNF_EXPORT | FNF_SIMD | FNF_ASYNC | FNF_THREAD)) != 0 { return ""; }
    if (sf.flags2 & (FNF2_TASK_FLOW | FNF2_TASK_JOIN | FNF2_TASK_ERASED | FNF2_TASK_FOREIGN)) != 0 { return ""; }
    let info = g_cg_sinfo[sp_id as i64];
    if info.needssp || info.located || info.hasrf || info.readsalltops || info.glb_len > 0 || info.fv_len > 0 { return ""; }
    if sp.rets_len != 1 { return ""; }
    let rt = g_tc_type_ids[sp.rets_off as i64];
    if rt == NO_ID { return ""; }
    let rk = g_ast_types[rt as i64].kind;
    if rk != TY_INT && rk != TY_FLT && rk != TY_BOOL { return ""; }
    var all_scalar = true;
    var pi: u32 = 0;
    while pi < sp.argtypes_len {
        let at = g_tc_type_ids[(sp.argtypes_off + pi) as i64];
        if at == NO_ID { return ""; }
        let atk = g_ast_types[at as i64].kind;
        if atk == TY_INT || atk == TY_FLT || atk == TY_BOOL {
            // scalar value parameter
        } else if (atk == TY_SLICE || atk == TY_REF) && (g_ast_types[at as i64].flags & TYF_CONST) != 0 {
            all_scalar = false;
        } else {
            return "";
        }
        pi += 1;
    }
    if all_scalar { return "K_ATTR_CONST "; }
    return "K_ATTR_PURE ";
}

fn cg_copy_fn() -> const u8[:] {
    return "k_memcpy";
}

// ============================================================================
// Dynamic Extern Libraries (`DlSlot`, `DlCall`, `DlSpelling`)
// ============================================================================

fn cg_dl_slot(sp: u32) -> CgStr {
    var idx: i64 = -1;
    var i:   i64 = 0;
    while i < g_cg_usedexterns.len {
        if g_cg_usedexterns[i] == sp { idx = i; break; }
        i += 1;
    }
    let sf = g_ast_fns[g_tc_specs[sp as i64].fn_id as i64];
    let off = cg_str_begin();
    cg_str_push_s("k_dl");
    cg_str_push_i64(idx);
    cg_str_push_c('_');
    cg_str_push_ast(sf.cname);
    return cg_str_end(off);
}

fn cg_dl_call(sp: u32) -> CgStr {
    return cg_cat_sc(cg_dl_slot(sp), "_call");
}

fn cg_fptr_call(sp: u32) -> CgStr {
    let off = cg_str_begin();
    cg_str_push_s("k_fptr_");
    cg_str_push_u64(sp);
    return cg_str_end(off);
}

fn cg_dl_spelling(sp: u32) -> CgDylibSpelling {
    let sf = g_ast_fns[g_tc_specs[sp as i64].fn_id as i64];
    var r = CgDylibSpelling { name: cg_str_from_ast(sf.dylib) };
    let pkg = if sf.fileidx >= 0 && sf.fileidx < g_prog_files.len {
        g_prog_files[sf.fileidx as i64].pkg
    } else { 0 };
    var pass = 0;
    while pass < 2 {
        let p = if pass == 0 { pkg } else { 0 };
        var i: i64 = 0;
        while i < g_cg_pkg_dylibs.len {
            let d = g_cg_pkg_dylibs[i];
            if d.pkg == p && cg_str_eq(d.name, r.name) {
                let sw = if d.onwindows.len > 0 { d.onwindows } else { d.any };
                if sw.len > 0 { r.onwindows = sw; }
                let sm = if d.onmacos.len > 0 { d.onmacos } else { d.any };
                if sm.len > 0 { r.onmacos = sm; }
                let sl = if d.onlinux.len > 0 { d.onlinux } else { d.any };
                if sl.len > 0 { r.onlinux = sl; }
            }
            i += 1;
        }
        pass += 1;
    }
    return r;
}

fn cg_same_dylib(a: CgDylibSpelling, b: CgDylibSpelling) -> bool {
    return cg_str_eq(a.name, b.name) &&
           cg_str_eq(a.onwindows, b.onwindows) &&
           cg_str_eq(a.onmacos, b.onmacos) &&
           cg_str_eq(a.onlinux, b.onlinux);
}

// Helper: find field initializer node for field index `fi` in an `NK_STRUCTLIT`.
fn cg_structlit_init_for(sl_nid: u32, fields_off: u32, fields_len: u32, fi: u32) -> u32 {
    let sl = g_ast_slits[g_ast_nodes[sl_nid as i64].b as i64];
    let target_name = g_ast_fields[(fields_off + fi) as i64].name;
    var pos_real: u32 = 0;
    var i:        u32 = 0;
    while i < sl.inits_len {
        let ini = g_ast_inits[(sl.inits_off + i) as i64];
        if ini.name.len == 0 {
            let fidx = tc_nth_real_field(fields_off, fields_len, pos_real);
            pos_real += 1;
            if fidx >= 0 && (fidx as u32) == fi { return ini.val; }
        } else if ast_span_eq(ini.name, target_name) {
            return ini.val;
        }
        i += 1;
    }
    return NO_ID;
}
