// Pure-K self-hosted compiler — typechecker core state, flat arenas, O(1)
// symbol/cache tables, and inline-small `TcRoots` (`src/ast.h` + `src/typecheck.h`).
//
// Performance & K-idiomatic design:
// - All typecheck annotations live in dense parallel side tables indexed by
//   `TypeId` / `NodeId` / `VarId` / `SpecId`, keeping `AstNode` compact for
//   parse-only paths (`k format`, `k dump`).
// - `TcRoots` holds 2 alternatives inline (covering >99% of expressions with
//   zero pool allocations) and spills seamlessly into `g_tc_root_pool`.
// - `StableTypeGraph` is a flat `u8` byte-map indexed by `TypeId` (O(1)).
// - `CanContain` & `ReachesThroughRefs` use a 16-byte-slot open-addressing
//   hash table keyed by `(tag << 62) | (t1 << 31) | t2`.
// - Zero C++ exceptions: uses clean `g_tc_failed` / `g_tc_abandoned` flags.

import strutil;
import .token;
import .ast;
import .dump;
import .builtins;
import .program;
import .clone;

// Size classes (§1.1)
const SC_FIXED:     u8 = 0;
const SC_VARIABLE:  u8 = 1;
const SC_RESIZABLE: u8 = 2;
const SC_ROOT:      u8 = 3;

// Type validation positions
const VT_LOCAL:   u8 = 0;
const VT_GLOBAL:  u8 = 1;
const VT_PARAM:   u8 = 2;
const VT_RET:     u8 = 3;
const VT_FIELD:   u8 = 4;
const VT_ELEM:    u8 = 5;
const VT_POINTEE: u8 = 6;
const VT_CAPTURE: u8 = 7;

// Constant expression kinds
const CK_NONE: u8 = 0;
const CK_INT:  u8 = 1;
const CK_FLT:  u8 = 2;

// For-loop iteration kinds
const IK_RANGE: u8 = 0;
const IK_COUNT: u8 = 1;
const IK_ARRAY: u8 = 2;
const IK_SLICE: u8 = 3;

// Scope kinds
const SK_PLAIN:     u8 = 0;
const SK_FN:        u8 = 1;
const SK_LOOP:      u8 = 2;
const SK_BLOCK:     u8 = 3;
const SK_EXPANSION: u8 = 4;
const SK_DEFER:     u8 = 5;

// Cast kinds (stored in g_tc_naux for NK_ASCAST)
const CAST_NONE:      u32 = 0;
const CAST_SAME:      u32 = 1;
const CAST_NUM:       u32 = 2;
const CAST_BOOL_INT:  u32 = 3;
const CAST_INT_BOOL:  u32 = 4;
const CAST_UPCAST:    u32 = 5;
const CAST_DOWNCAST:  u32 = 6;
const CAST_SLICE_ARR: u32 = 7;
const CAST_ARR_SLICE: u32 = 8;
const CAST_REF_CONST: u32 = 9;
const CAST_OPT_WRAP:  u32 = 10;

// RootAlt flags
const RAF_EXACT:     u8 = 1;
const RAF_SLOTREAD:  u8 = 2;
const RAF_CLASSREAD: u8 = 4;
const RAF_PROJECTED: u8 = 8;

// TcRoots comparison modes
const RCMP_ALL:          u8 = 0;
const RCMP_CYCLE:        u8 = 1;
const RCMP_GLOBAL_REACH: u8 = 2;

// Sentinel root id for static data (null VarDef* in C++)
const ROOT_STATIC: u32 = 0xFFFFFFFE;

// Node annotation flags (g_tc_nflags)
const TCNF_CHECKED:            u32 = 1;
const TCNF_LVALUE:             u32 = 2;
const TCNF_AUTO_DEREF:         u32 = 4;
const TCNF_VARIANT_CONST:      u32 = 8;
const TCNF_IMPLICIT:           u32 = 16;
const TCNF_IN_PLACE:           u32 = 32;
const TCNF_OPT_UNWRAP:         u32 = 64;
const TCNF_STR_LIT:            u32 = 128;
const TCNF_HAS_CINFO:          u32 = 256;
const TCNF_NFTEMP:             u32 = 512;
const TCNF_FV_CALL:            u32 = 1024;
const TCNF_DEFER_EXT_EFFECT:   u32 = 2048;
const TCNF_ASSIGN_POINTEE:     u32 = 4096;
const TCNF_INLINE_ARG:         u32 = 8192;
const TCNF_FIXED_LIT:          u32 = 16384;
const TCNF_AUTOREF:            u32 = 32768;
const TCNF_TOFLOAT:            u32 = 65536;
const TCNF_TASK_PLACE:         u32 = 131072;
const TCNF_TASK_BOX:           u32 = 262144;
const TCNF_OPTCHAIN_TEMP:      u32 = 524288;
const TCNF_POOLCHECK:          u32 = 1048576;
const TCNF_COALESCE_DEREF:     u32 = 2097152;
const TCNF_FOR_TASK_RESUMABLE: u32 = 4194304;
const TCNF_FOR_TASK_SEQ:       u32 = 8388608;
const TCNF_HAS_DEFAULTINIT:    u32 = 16777216;
const TCNF_FLEXINT:            u32 = 33554432;
const TCNF_LITFLOAT:           u32 = 67108864;
const TCNF_FIELDREF:           u32 = 134217728;
const TCNF_FNREF:              u32 = 268435456;

struct TcTaskBox {
    nid:       u32 = NO_ID,
    child_sp:  u32 = NO_ID,
    erased_sp: u32 = NO_ID,
}

struct TcFmtArg {
    off: u32 = 0,
    len: u32 = 0,
}

struct TcToFloat {
    nid:     u32 = NO_ID,
    from_ty: u32 = NO_ID,
    flt_ty:  u32 = NO_ID,
}

// Variable flags (TcVar.flags)
const VF_ISVAR:           u32 = 1;
const VF_COPYBIND:        u32 = 2;
const VF_ISGLOBAL:        u32 = 4;
const VF_ISPARAM:         u32 = 8;
const VF_BORROWS:         u32 = 16;
const VF_RESULT_TEMP:     u32 = 32;
const VF_ISTEMP:          u32 = 64;
const VF_NONNEG:          u32 = 128;
const VF_CONSTLIT:        u32 = 256;
const VF_CONSTUNS:        u32 = 512;
const VF_CONSTNOT:        u32 = 1024;
const VF_CONSTFLT:        u32 = 2048;
const VF_POOLCLASS:       u32 = 4096;
const VF_GROWSHRINK:      u32 = 8192;
const VF_GSVIA:           u32 = 16384;
const VF_REFROOTKNOWN:    u32 = 32768;
const VF_CONTENTBYTEVIEW: u32 = 65536;
const VF_STOREDINTO:      u32 = 131072;
const VF_UNSIZED:         u32 = 262144;
const VF_ASSIGNED:        u32 = 524288;
const VF_MAYBEASSIGNED:   u32 = 1048576;
const VF_CAPTURED:        u32 = 2097152;
const VF_SLOTREF:         u32 = 4194304;
const VF_TASK_STORAGE:    u32 = 8388608;
const VF_TASK_PINNED:     u32 = 16777216;
const VF_TASK_SAVED_REF:  u32 = 33554432;
const VF_TASK_INPUT_ROOT: u32 = 67108864;
const VF_HAS_INDEX_TYPE:  u32 = 134217728;
const VF_REBOUND:         u32 = 268435456;
const VF_INSCOPE:         u32 = 536870912;
const VF_POOLGLOBAL:      u32 = 1073741824;
const VF_GHOST:           u32 = 2147483648;

// Secondary variable flags (TcVar.flags2 — recursive cycle threading & pool class)
const VF2_TRUE_POOLCLASS: u8 = 1;
const VF2_THREADED:       u8 = 2;
const VF2_UNTHREADED:     u8 = 4;
const VF2_THREAD_BOUNDED: u8 = 8;
const VF2_EXTENT_CAP:     u8 = 16;
const VF2_FAILED:         u8 = 32;

// TcVal flags
const VALF_UNS:              u32 = 1;
const VALF_STRLIT:           u32 = 2;
const VALF_EMPTYARR:         u32 = 4;
const VALF_ISNULL:           u32 = 8;
const VALF_UNSIZED:          u32 = 16;
const VALF_LITFLOAT:         u32 = 32;
const VALF_LITINT:           u32 = 64;
const VALF_LITELEMS:         u32 = 128;
const VALF_FLEXINT:          u32 = 256;
const VALF_NOTCONST:         u32 = 512;
const VALF_LVALUE:           u32 = 1024;
const VALF_BORROWED_HANDLE:  u32 = 2048;
const VALF_ISVARINT:         u32 = 4096;
const VALF_POINTEE:          u32 = 8192;
const VALF_NONNEG:           u32 = 16384;
const VALF_PENDING_DOT:      u32 = 32768;
const VALF_CONST_CONTENTS:   u32 = 65536;
const VALF_HOLDER_SET:       u32 = 131072;
const VALF_LET_BOUND:        u32 = 262144;
const VALF_COPYBIND:         u32 = 524288;
const VALF_THROUGH_REF:      u32 = 1048576;
const VALF_IS_SLOT:          u32 = 2097152;
const VALF_INTEMP:           u32 = 4194304;
const VALF_FROM_STORAGE:     u32 = 8388608;
const VALF_SLOT_WRITABLE:    u32 = 16777216;
const VALF_STORAGE_BRANCHES: u32 = 33554432;
const VALF_JOIN_SLICE:       u32 = 67108864;
const VALF_JOIN_HAS_SLICE:   u32 = 134217728;
const VALF_CTX_FLOAT:        u32 = 268435456;

// TcProv flags
const PRVF_WRITABLE:  u8 = 1;
const PRVF_BYTEVIEW:  u8 = 2;
const PRVF_FRESHVIEW: u8 = 4;

// Shrink balance (§5.2)
const SB_NONE:       u8 = 0;
const SB_BALANCED:   u8 = 1;
const SB_UNBALANCED: u8 = 2;

// Alias classification
const AL_NO:    u8 = 0;
const AL_YES:   u8 = 1;
const AL_DEFER: u8 = 2;

// TcHeldEntry flags
const HLF_LOCATION: u8 = 1;
const HLF_ELEMS:    u8 = 2;
const HLF_REREAD:   u8 = 4;
const HLF_INPLACE:  u8 = 8;
const HLF_LOOP:     u8 = 16;

// TcShrinkEntry kinds
const SHK_PARAM:          u8 = 0;
const SHK_PARAM_BOUND:    u8 = 1;
const SHK_EXTERNAL:       u8 = 2;
const SHK_EXTERNAL_BOUND: u8 = 3;

// TcLiveShrink flags
const LSF_SHRUNK_EXACT: u8 = 1;
const LSF_LIVE_EXACT:   u8 = 2;
const LSF_LIVE_PROJ:    u8 = 4;
const LSF_BYTEVIEW:     u8 = 8;
const LSF_GROWONLY:     u8 = 16;
const LSF_CONTENTS:     u8 = 32;
const LSF_INPLACE:      u8 = 64;

// TcLiveView flags
const LVF_SH_REACHED:  u8 = 1;
const LVF_SH_CONTENTS: u8 = 2;
const LVF_SH_INPLACE:  u8 = 4;

// Polymorphic instantiation chain limit (§3.2 / §7.8)
const TC_MAX_NESTED_SPECS: i64 = 16;

// ============================================================================
// Compact Inline-Small Roots & Provenance
// ============================================================================

struct TcRootAlt {
    root:  u32 = ROOT_STATIC,
    from:  u32 = NO_ID,
    flags: u8  = 0,
}

struct TcRoots {
    alt0:      TcRootAlt = TcRootAlt {},
    alt1:      TcRootAlt = TcRootAlt {},
    extra_off: u32       = 0,
    len:       u16       = 0,
    unknown:   bool      = false,
}

struct TcProv {
    roots:   TcRoots = TcRoots {},
    reached: u32     = NO_ID, // TypeId
    flags:   u8      = 0,     // PRVF_*
    ru_mode: u8      = RU_NONE,
}

struct TcVal {
    prov:          TcProv  = TcProv {},
    type_id:       u32     = NO_ID,
    ck:            u8      = CK_NONE,
    flags:         u32     = 0,    // VALF_*
    ival:          i64     = 0,
    fval:          f64     = 0.0,
    litlo:         i64     = 0,
    lithi:         i64     = 0,
    unsized_param: u32     = NO_ID, // VarId
    nonneg_from:   u32     = NO_ID, // VarId
    const_from:    u32     = NO_ID, // VarId
    holder_from:   u32     = NO_ID, // VarId
    slot_root:     u32     = NO_ID, // VarId (for slice lvalue slot)
    slot_exact:    bool    = false,
    fnv_fn:        u32     = NO_ID, // Named AstFn id when type_id == g_tc_prim_fn
    fnv_node:      u32     = NO_ID, // NK_FUNVAL or NK_IDENT node id when type_id == g_tc_prim_fn
    fnv_lex_spec:  u32     = NO_ID, // Preserved lexical spec when forwarding a FunVal binding
    fnv_lex_frame: i32     = -1,    // Preserved lexical frame when forwarding a FunVal binding
    fnv_set_off:   u32     = 0,     // Nested overload set slice in g_tc_fnv_sets
    fnv_set_len:   u32     = 0,
    implicit_copy: u32     = NO_ID, // NodeId of deferred §4.1 implicit copy on branch
    join_at:       u32     = NO_ID, // NodeId of mismatched array join (§6.4)
    join_a:        u32     = NO_ID, // First array TypeId in deferred array join
    join_b:        u32     = NO_ID, // Second array TypeId in deferred array join
    refcopy_off:   u32     = 0,     // Slice into g_tc_refcopies for deferred §4.1 branch & warnings
    refcopy_len:   u16     = 0,
    holder_roots:  TcRoots = TcRoots {},
}

struct TcReadBack {
    roots: TcRoots = TcRoots {},
    from:  u32     = NO_ID,
}

struct TcLVal {
    prov:     TcProv     = TcProv {},
    type_id:  u32        = NO_ID,
    var_id:   u32        = NO_ID,
    copy_of:  u32        = NO_ID,
    let_name: AstSpan    = AstSpan {},
    flags:    u16        = 0, // LVF_*
    contents: TcReadBack = TcReadBack {},
}

const LVF_LETBOUND:    u16 = 1;
const LVF_FROMSTORAGE: u16 = 2;
const LVF_THROUGHREF:  u16 = 4;
const LVF_ISSLOT:      u16 = 8;
const LVF_FOTAIL:      u16 = 16;
const LVF_ISVARINT:    u16 = 32;
const LVF_INTEMP:      u16 = 64;

struct TcDest {
    roots:        TcRoots = TcRoots {},
    result_spec:  u32     = NO_ID,
    result_index: i32     = 0,
    reached:      u32     = NO_ID,
    used_slot:    i32     = -1,
    flags:        u8      = 0, // DSTF_*
}

const DSTF_VARBIND:    u8 = 1;
const DSTF_UNKNOWN:    u8 = 2;
const DSTF_SLOT:       u8 = 4;
const DSTF_FILL:       u8 = 8;
const DSTF_USED:       u8 = 16;
const DSTF_CONSTSLOT:  u8 = 32;
const DSTF_LOCAL_INIT: u8 = 64;
const DSTF_APPEND:     u8 = 128;

// Parameter root equivalence class argument (`src/ast.h:2255`)
const RGF_WRITABLE:    u16 = 1;
const RGF_EXACT:       u16 = 2;
const RGF_CONCRETE:    u16 = 4;
const RGF_HELD_EXACT:  u16 = 8;
const RGF_GROWSHRINK:  u16 = 16;
const RGF_GSVIA:       u16 = 32;
const RGF_SLOTREAD:    u16 = 64;
const RGF_UNKNOWN:     u16 = 128;
const RGF_BYTEVIEW:    u16 = 256;
const RGF_IS_HOLDER:   u16 = 512;
const RGF_IS_NULL:     u16 = 1024;
const RGF_SINGLE_ROOT: u16 = 2048;

struct TcRootVia {
    spec_id:   u32 = NO_ID,
    param_idx: i32 = -1,
    next:      u32 = NO_ID,
}

struct TcRootArg {
    cls:         i32 = 0,     // 0 = static, 1..k = outlives class
    depth:       i32 = 0,     // Class depth in callee body
    depthkey:    i32 = 0,     // Relative depth key for spec matching
    owner_param: i32 = -1,
    owner_field: i32 = -1,
    flags:       u16 = 0,     // RGF_*
    ru_mode:     u8  = 0,
    pool:        u32 = NO_ID, // Global pool VarId if exact pool root
    caller_root: u32 = ROOT_STATIC,
    gselems_off: u32 = 0,     // Into g_tc_type_ids
    gselems_len: u32 = 0,
    onearr_off:  u32 = 0,     // Into g_tc_type_ids (§3.3 OneArrayOf)
    onearr_len:  u32 = 0,
    via_head:    u32 = NO_ID, // Intrusive list into g_tc_rarg_vias
}

// Per-return provenance summary (`FnRecord.retroots`)
const RRF_SET:       u8 = 1;
const RRF_WRITABLE:  u8 = 2;
const RRF_BYTEVIEW:  u8 = 4;
const RRF_IS_HOLD:   u8 = 8;
const RRF_FRESHVIEW: u8 = 16;

struct TcRetRoot {
    roots:      TcRoots = TcRoots {},
    held_param: i32     = -1,
    flags:      u8      = 0, // RRF_*
}

// Store event (`TypeCheck::storeevents` / `FnRecord.classevents`)
const SEF_EXACT:     u16 = 1;
const SEF_BYTEVIEW:  u16 = 2;
const SEF_BOUND:     u16 = 4;
const SEF_SLOT:      u16 = 8;
const SEF_SLICEREF:  u16 = 16;
const SEF_CLASSREAD: u16 = 32;
const SEF_INCOMING:  u16 = 64;
const SEF_SLOTREAD:  u16 = 128;

struct TcStoreEvent {
    container:      u32 = NO_ID,
    next_container: u32 = NO_ID, // Intrusive per-container list in g_tc_stores
    root:           u32 = ROOT_STATIC,
    src:            u32 = NO_ID,
    pointee:        u32 = NO_ID,
    reached:        u32 = NO_ID,
    at_node:        u32 = NO_ID,
    flags:          u16 = 0, // SEF_*
}

// ============================================================================
// Core Typechecker Entities (Flat Arenas)
// ============================================================================

struct TcBind {
    name:    AstSpan = AstSpan {},
    type_id: u32     = NO_ID,
}

struct TcFnValBind {
    name:      AstSpan = AstSpan {},
    fn_id:     u32     = NO_ID, // AstFn id (named fn) or NO_ID
    fv_node:   u32     = NO_ID, // NK_FUNVAL NodeId
    lex_spec:  u32     = NO_ID, // Defining FnSpec id
    lex_frame: i32     = -1,
    depth:     i32     = 0,
    set_off:   u32     = 0,     // Nested overload set slice in g_tc_fnv_sets
    set_len:   u32     = 0,
}

struct TcStructInst {
    st_id:         u32  = NO_ID,
    next_inst:     u32  = NO_ID, // Intrusive list per AstStruct
    canon_tid:     u32  = NO_ID, // Canonical plain TypeId for this struct instance
    args_off:      u32  = 0,
    args_len:      u32  = 0,
    ftypes_off:    u32  = 0,     // Into g_tc_type_ids (NO_ID for pads)
    ftypes_len:    u32  = 0,
    reached_off:   u32  = 0,     // Cached tc_array_elems_reached_walk slice in g_tc_type_ids
    reached_len:   u32  = 0,
    onearr_off:    u32  = 0,     // Cached §3.3 OneArrayOf element slice in g_tc_type_ids
    onearr_len:    u32  = 0,
    gselems_off:   u32  = 0,     // Cached tc_grow_shrink_elems_walk slice in g_tc_type_ids
    gselems_len:   u32  = 0,
    refpts_off:    u32  = 0,     // Cached tc_collect_ref_pointees slice in g_tc_type_ids
    refpts_len:    u32  = 0,
    sclass:        u8   = SC_FIXED,
    flat:          bool = true,
    owns:          bool = false,
    validated:     bool = false,
    failed:        bool = false,
    frameobj:      bool = false,
    reached_ready: bool = false,
    onearr_ready:  bool = false,
    gselems_ready: bool = false,
    refpts_ready:  bool = false,
}

struct TcEnumInst {
    en_id:      u32  = NO_ID,
    next_inst:  u32  = NO_ID, // Intrusive list per AstEnum
    canon_tid:  u32  = NO_ID, // Canonical plain non-varmode TypeId for this enum instance
    args_off:   u32  = 0,
    args_len:   u32  = 0,
    vft_off:    u32  = 0,     // Flat per-variant (off, len) into g_tc_vruns
    vft_len:    u32  = 0,     // == en.vars_len
    vbuilt_off: u32  = 0,     // Into g_tc_vbuilt (0/1/2 per variant)
    varclass:   u8   = SC_VARIABLE,
    allfixed:   bool = true,
    selfrel:    bool = false,
    flat:       bool = true,
    validated:  bool = false,
    failed:     bool = false,
}

struct TcFieldRunRef {
    fields_off: u32 = 0,
    fields_len: u32 = 0,
    ftypes_off: u32 = 0,
}

struct TcVar {
    name:            AstSpan = AstSpan {},
    type_id:         u32     = NO_ID,
    fileidx:         i32     = 0,
    line:            u32     = 0,
    col:             u32     = 0,
    flags:           u32     = 0,     // VF_*
    flags2:          u8      = 0,     // VF2_*
    ru_mode:         u8      = RU_NONE,
    global_idx:      i32     = -1,
    depth:           i32     = 0,
    owner_spec:      u32     = NO_ID, // FnSpecId (NO_ID for globals)
    comp_owner:      u32     = NO_ID, // VarId
    comp_field:      i32     = -1,
    comp_base:       u32     = NO_ID, // TypeId
    comps_off:       u32     = 0,     // Into g_tc_var_ids
    comps_len:       u32     = 0,
    const_val:       i64     = 0,
    const_fval:      f64     = 0.0,
    nonneg_from:     u32     = NO_ID,
    const_from:      u32     = NO_ID,
    mark_of:         u32     = NO_ID, // NodeId
    class_from:      u32     = NO_ID, // VarId
    class_pool:      u32     = NO_ID, // VarId
    held_slice:      u32     = NO_ID, // VarId
    held_holder:     u32     = NO_ID, // VarId
    unsized_origin:  u32     = NO_ID, // VarId
    narrowed:        u32     = NO_ID, // TypeId
    ref_prov:        TcProv  = TcProv { flags: PRVF_WRITABLE },
    contents:        TcRoots = TcRoots {},
    gselems_off:     u32     = 0,     // Into g_tc_type_ids
    gselems_len:     u32     = 0,
    creach_off:      u32     = 0,
    creach_len:      u32     = 0,
    onearr_off:      u32     = 0,
    onearr_len:      u32     = 0,
    nonneg_use:      u32     = NO_ID, // NodeId
    mark_use:        u32     = NO_ID,
    const_use:       u32     = NO_ID,
    ref_write:       u32     = NO_ID,
    extent_use:      u32     = NO_ID,
    task_scope:      u32     = NO_ID,
    class_idx:       i32     = -1,
    live_event_base: u32     = 0,
    class_use_head:  u32     = NO_ID,
    store_head:      u32     = NO_ID, // Intrusive head in g_tc_stores for this container
    store_tail:      u32     = NO_ID, // Intrusive tail in g_tc_stores for oldest-first order
    thread_why:      AstSpan = AstSpan {},
    const_what:      AstSpan = AstSpan {},
    extent_what:     AstSpan = AstSpan {},
}

struct TcFnSpec {
    fn_id:             u32 = NO_ID, // AstFn id
    next_spec:         u32 = NO_ID, // Intrusive list per AstFn
    lex_parent:        u32 = NO_ID, // Defining FnSpecId
    body:              u32 = NO_ID, // Cloned Block NodeId
    decreases:         u32 = NO_ID, // Cloned decreases expr NodeId
    argtypes_off:      u32 = 0,     // Into g_tc_type_ids
    argtypes_len:      u32 = 0,
    bindings_off:      u32 = 0,  // Into g_tc_binds
    bindings_len:      u32 = 0,
    fnvals_off:        u32 = 0,  // Into g_tc_fnvals
    fnvals_len:        u32 = 0,
    params_off:        u32 = 0,  // Into g_tc_var_ids
    params_len:        u32 = 0,
    rets_off:          u32 = 0,  // Into g_tc_type_ids
    rets_len:          u32 = 0,
    classroots_off:    u32 = 0,  // Into g_tc_var_ids
    classroots_len:    u32 = 0,
    cycle_link:        u32 = NO_ID,
    cycle_next:        u32 = NO_ID,
    cycle_members:     u32 = NO_ID,
    joined_at:         u32 = NO_ID,
    prev_rec:          u32 = NO_ID,
    task_cleanup:      u32 = NO_ID,
    exemplar_fn:       u32 = NO_ID,
    id:                i32 = 0,
    rounds:            i32 = 0,
    uses:              i32 = 0,
    flags:             u32 = 0,  // SPF_*
    litmask:           u64 = 0,  // Bitmask of §7.7 unsized literal parameters
    env_read_head:     u32 = NO_ID, // Intrusive list into g_tc_env_reads
    rebind_head:       u32 = NO_ID, // Intrusive list into g_tc_rebinds
    long_ret_target:   u32 = NO_ID, // Enclosing target FnSpecId for `return ... from`
    rootargs_off:      u32 = 0,     // Into g_tc_root_args
    rootargs_len:      u32 = 0,
    views_off:         u32 = 0,   // Into g_tc_root_args (cls < 0 means no view)
    views_len:         u32 = 0,
    retroots_off:      u32 = 0,   // Into g_tc_ret_roots
    retroots_len:      u32 = 0,
    store_start:       u32 = 0,   // Range into g_tc_stores
    store_end:         u32 = 0,
    cls_stores_off:    u32 = 0,   // Into g_tc_cls_stores
    cls_stores_len:    u32 = 0,
    shrink_head:       u32 = NO_ID, // Intrusive list into g_tc_shrinks
    lshrink_head:      u32 = NO_ID, // Intrusive list into g_tc_lshrinks
    sorder_head:       u32 = NO_ID, // Intrusive list into g_tc_sorders
    grow_head:         u32 = NO_ID, // Intrusive list into g_tc_grows
    eff_gen:           u32 = 0,     // Monotonic cycle-round epoch for shrink/grow dedup tables
    relstore_head:     u32 = NO_ID, // Intrusive list into g_tc_relstores
    outer_exit_head:   u32 = NO_ID, // Intrusive list into g_tc_outer_exits
    task_in_roots_off: u32 = 0,     // Into g_tc_var_ids (symbolic roots for writable task array params)
    task_in_roots_len: u32 = 0,
    narrow_off:        u32 = 0,     // Into g_tc_var_ids (narrowed optionals at entry, §3.8)
    narrow_len:        u32 = 0,
}

const SPF_ISFUNVAL:       u32 = 1;
const SPF_RETSKNOWN:      u32 = 2;
const SPF_INPROGRESS:     u32 = 4;
const SPF_FAILED:         u32 = 8;
const SPF_INCYCLE:        u32 = 16;
const SPF_STALE:          u32 = 32;
const SPF_HASDEFER:       u32 = 64;
const SPF_STORESOUT:      u32 = 128;
const SPF_RELNAMEDRESULT: u32 = 256;
const SPF_LIVE:           u32 = 512;
const SPF_OUTOFLINE:      u32 = 1024;
const SPF_CINLINE:        u32 = 2048;
const SPF_NEVER_RETURNS:  u32 = 4096;
const SPF_LONG_RETURN:    u32 = 8192;

struct TcOuterFn {
    fn_id:        u32  = NO_ID,
    env_spec:     u32  = NO_ID,
    env_frame:    i32  = -1,
    scope_serial: i32  = 0,
    order:        i32  = 0,
    var_limit:    i32  = -1,
    declared:     bool = false,
}

struct TcDeclSite {
    env_spec: u32 = NO_ID,
    fn_id:    u32 = NO_ID,
    fns_off:  u32 = 0,
    fns_len:  u32 = 0,
}

struct TcFlowEntry {
    vid:      u32 = NO_ID,
    flags:    u8  = 0, // bit 0 = assigned, bit 1 = maybeassigned
    narrowed: u32 = NO_ID,
}

struct TcFlowSnap {
    loc_off:   u32  = 0,
    loc_len:   u32  = 0,
    glb_off:   u32  = 0,
    glb_len:   u32  = 0,
    kill_off:  u32  = 0,
    kill_len:  u32  = 0,
    reachable: bool = true,
}

struct TcEnvRead {
    vid:                  u32     = NO_ID,
    assigned:             bool    = false,
    maybeassigned:        bool    = false,
    narrowed:             u32     = NO_ID,
    refrootknown:         bool    = false,
    ref_prov:             TcProv  = TcProv {},
    contents:             TcRoots = TcRoots {},
    contentbyteview:      bool    = false,
    slotref:              bool    = false,
    exit_assigned:        bool    = false,
    exit_maybe:           bool    = false,
    exit_refrootknown:    bool    = false,
    exit_ref_prov:        TcProv  = TcProv {},
    exit_contents:        TcRoots = TcRoots {},
    exit_contentbyteview: bool    = false,
    exit_slotref:         bool    = false,
    next:                 u32     = NO_ID,
}

struct TcRebindNode {
    vid:  u32 = NO_ID,
    next: u32 = NO_ID,
}

// Wave 4B shrink safety structures (§5.1, §5.2)
struct TcBlockPos {
    blk_node:  u32 = NO_ID,
    scope_idx: i32 = 0,
    idx:       u32 = 0,
}

struct TcHeldEntry {
    node:      u32   = NO_ID,
    loop_node: u32   = NO_ID,
    loop_vid:  u32   = NO_ID,
    val:       TcVal = TcVal {},
    flags:     u8    = 0,      // HLF_*
    render_bi: i8    = B_NONE,
}

struct TcLaterEntry {
    node:      u32 = NO_ID,
    frame_idx: i32 = 0,
}

struct TcKill {
    container: u32     = NO_ID,
    base:      u32     = NO_ID,
    path:      AstSpan = AstSpan {},
    at:        u32     = 0,
}

struct TcShrinkEntry {
    kind:      u8  = 0,     // SHK_*
    balance:   u8  = 0,     // SB_*
    param_idx: i32 = -1,
    ext_vid:   u32 = NO_ID,
    bound_ty:  u32 = NO_ID,
    next:      u32 = NO_ID,
}

struct TcLiveShrink {
    shrunk:   u32     = NO_ID,
    live:     u32     = NO_ID,
    bound_ty: u32     = NO_ID,
    pointee:  u32     = NO_ID,
    name:     AstSpan = AstSpan {},
    flags:    u8      = 0, // LSF_*
    next:     u32     = NO_ID,
}

struct TcOrderKill {
    param_idx: i32     = -1,
    path:      AstSpan = AstSpan {},
}

struct TcShrinkOrder {
    param_idx: i32 = -1,
    ext_vid:   u32 = NO_ID,
    bound_ty:  u32 = NO_ID,
    before:    u32 = 0xFFFFFFFF,
    kills_off: u32 = 0,
    kills_len: u32 = 0,
    next:      u32 = NO_ID,
}

struct TcGlobalShrink {
    at_node:  u32     = NO_ID,
    op_text:  AstSpan = AstSpan {},
    vd:       u32     = NO_ID,
    bound_ty: u32     = NO_ID,
}

struct TcLiveView {
    prov:    TcProv = TcProv {},
    pointee: u32    = NO_ID,
    flags:   u8     = 0, // LVF_SH_*
}

struct TcClassUse {
    roots:    TcRoots = TcRoots {},
    src:      u32     = NO_ID,
    byteview: bool    = false,
    next:     u32     = NO_ID,
}

struct TcGrowLog {
    at_node:   u32     = NO_ID,
    root:      u32     = NO_ID,
    exact:     bool    = false,
    is_shrink: bool    = false,
    what:      AstSpan = AstSpan {},
    arr_ty:    u32     = NO_ID,
}

struct TcGrowEntry {
    kind:      u8  = 0, // 0 = param (or view param), 1 = external
    param_idx: i32 = -1,
    ext_vid:   u32 = NO_ID,
    arr_ty:    u32 = NO_ID,
    next:      u32 = NO_ID,
}

struct TcGrowConflict {
    at_node: u32     = NO_ID,
    spec_id: u32     = NO_ID,
    grown:   u32     = NO_ID,
    built:   u32     = NO_ID,
    msg:     AstSpan = AstSpan {},
}

struct TcRelStore {
    src_root: u32 = ROOT_STATIC,
    dst_root: u32 = ROOT_STATIC,
    result:   i32 = -1,
    next:     u32 = NO_ID,
}

struct TcNamedRetUse {
    spec_id: u32 = NO_ID,
    at_node: u32 = NO_ID,
    vid:     u32 = NO_ID,
}

struct TcCycleSnap {
    retroots_off:   u32  = 0,
    retroots_len:   u32  = 0,
    cls_stores_off: u32  = 0,
    cls_stores_len: u32  = 0,
    shrink_head:    u32  = NO_ID,
    lshrink_head:   u32  = NO_ID,
    sorder_head:    u32  = NO_ID,
    grow_head:      u32  = NO_ID,
    relstore_head:  u32  = NO_ID,
    rebind_head:    u32  = NO_ID,
    never_returns:  bool = false,
}

struct TcLoopPass {
    scope_depth: i32  = 0,
    first_store: i64  = 0,
    pass_store:  i64  = 0,
    settled:     bool = false,
    changed:     bool = false,
    deferred:    bool = false,
}

struct TcPathEntry {
    node:  u32 = NO_ID,
    frame: i32 = 0,
    pos:   i32 = 0,
}

struct TcFrame {
    fn_id:             u32     = NO_ID,
    spec_id:           u32     = NO_ID,
    lex_spec:          u32     = NO_ID,
    lex_frame:         i32     = -1,
    lex_var_limit:     i32     = -1,
    decl_scope_serial: i32     = -1,
    decl_fns_off:      u32     = 0,
    decl_fns_len:      u32     = 0,
    has_decl_fns:      bool    = false,
    scope_base:        i32     = 0,
    var_base:          i32     = 0,
    arg_base:          i32     = -1,
    arg_len:           i32     = 0,
    call_fileidx:      i32     = 0,
    call_line:         u32     = 0,
    call_col:          u32     = 0,
    call_end_line:     u32     = 0,
    call_end_col:      u32     = 0,
    call_node:         u32     = NO_ID,
    isfunval:          bool    = false,
    isdefault:         bool    = false,
    tailvalue:         bool    = false,
    has_return:        bool    = false,
    default_fn:        u32     = NO_ID,
    default_param:     i32     = -1,
    default_field:     u32     = NO_ID, // Index into g_ast_fields
    default_lit:       u32     = NO_ID, // NodeId
    default_owner:     u32     = NO_ID, // TypeId
    cycle_calls:       i32     = 0,
    cycle_call:        u32     = NO_ID,
    exits_idx:         i32     = -1,
    expansiontrace:    AstSpan = AstSpan {},
}

struct TcScope {
    kind:            u8         = SK_PLAIN,
    serial:          i32        = 0,
    var_base:        i32        = 0,
    fn_base:         i32        = 0,
    node_id:         u32        = NO_ID,
    break_type:      u32        = NO_ID,
    break_expected:  u32        = NO_ID,
    break_dest:      TcDest     = TcDest {},
    break_val:       TcVal      = TcVal {},
    has_break:       bool       = false,
    valueless_break: bool       = false,
    in_return:       bool       = false,
    on_arg_path:     bool       = false,
    brk_n_off:       u32        = 0,
    brk_n_len:       u32        = 0,
    brk_n_init:      bool       = false,
    has_break_flow:  bool       = false,
    break_flow:      TcFlowSnap = TcFlowSnap {},
    has_back_flow:   bool       = false,
    back_flow:       TcFlowSnap = TcFlowSnap {},
}

struct TcPendingWarn {
    fileidx:   i32     = 0,
    line:      u32     = 0,
    col:       u32     = 0,
    end_line:  u32     = 0,
    end_col:   u32     = 0,
    msg:       AstSpan = AstSpan {},
    cast_fidx: i32     = -1, // >= 0 for redundant-cast verdict
    cast_line: u32     = 0,
    cast_col:  u32     = 0,
    redundant: bool    = false,
    dep_fidx:  i32     = -1, // >= 0 if depends on outer cast
    dep_line:  u32     = 0,
    dep_col:   u32     = 0,
    fix_line:  u32     = 0,  // start of removable ` as T` span (0 = no quick fix)
    fix_col:   u32     = 0,
}

struct TcQueueRecv {
    type_id: u32 = NO_ID,
    call_id: u32 = NO_ID,
}

struct TcWarnKey {
    fileidx: i32     = 0,
    line:    u32     = 0,
    col:     u32     = 0,
    msg:     AstSpan = AstSpan {},
}

struct TcCastAlt {
    node_id: u32   = NO_ID,
    cast_id: u32   = NO_ID,
    totype:  u32   = NO_ID,
    operand: TcVal = TcVal {},
    raw:     TcVal = TcVal {},
    alt:     TcVal = TcVal {},
    settle:  u32   = NO_ID,
    reach:   u32   = NO_ID,
    pending: bool  = false,
    typed:   bool  = false,
}

var g_tc_quiet:         bool                = false;
var g_tc_in_call_adapt: bool                = false;
var g_tc_no_node_mut:   bool                = false;
var g_tc_decl_fns:      TcOuterFn[>..<]     = [];
var g_tc_decl_sites:    TcDeclSite[>..<]    = [];
var g_tc_join_probes:   i32                 = 0;
var g_tc_pending_warns: TcPendingWarn[>..<] = [];
var g_tc_cast_verdicts: TcPendingWarn[>..<] = [];
var g_tc_warned:        TcWarnKey[>..<]     = [];
var g_tc_queue_sends:   u32[>..<]           = [];
var g_tc_queue_recvs:   TcQueueRecv[>..<]   = [];
var g_tc_refcopies:     u32[>..<]           = [];
var g_tc_cast_alts:     TcCastAlt[>..<]     = [];
var g_tc_builtin_fb:    u32[>..<]           = [];
var g_tc_warn_buf:      u8[>..]             = [];

struct TcLaterPointee {
    type_id:   u32 = NO_ID,
    fileidx:   i32 = 0,
    line:      u32 = 0,
    col:       u32 = 0,
    chain_off: u32 = 0,
    chain_len: u32 = 0,
}

// TcCallInfo flags
const CF_TASK_SCOPE:           u32 = 1;
const CF_NATIVE_TASK:          u32 = 2;
const CF_OWN_TASK:             u32 = 4;
const CF_TASK_CANCEL:          u32 = 8;
const CF_TASK_COMB:            u32 = 16;
const CF_TASK_AWAIT:           u32 = 32;
const CF_DECO_AWAIT:           u32 = 64;
const CF_CALLABLE_CALL:        u32 = 128;
const CF_SCOPE_OP:             u32 = 256;
const CF_SCOPE_JOIN:           u32 = 512;
const CF_SCOPE_CANCEL:         u32 = 1024;
const CF_SCOPE_WAIT:           u32 = 2048;
const CF_TASK_BORROW_CONSUMED: u32 = 4096;
const CF_DISPATCH:             u32 = 8192;
const CF_CALLABLE_CONV:        u32 = 16384;
const CF_SCOPE_STEP:           u32 = 32768;
const CF_SCOPE_FINISHED:       u32 = 65536;
const CF_SCOPE_WAITFOR:        u32 = 131072;
const CF_SCOPE_SPAWN:          u32 = 262144;
const CF_SCOPE_ACTIVE:         u32 = 524288;
const CF_SCOPE_JOIN_ALL:       u32 = 1048576;

struct TcBlob {
    off: u32 = 0,
    len: u32 = 0,
}

struct TcTaskOperand {
    nid:     u32 = NO_ID,
    type_id: u32 = NO_ID,
}

struct TcTaskSlotLoan {
    owner:   u32  = NO_ID,
    field:   i32  = -1,
    local:   u32  = NO_ID,
    operand: i32  = -1,
    type_id: u32  = NO_ID,
    graph:   bool = false,
}

struct TcTaskLoanRoot {
    vid:   u32     = NO_ID,
    roots: TcRoots = TcRoots {},
}

struct TcIdRun {
    off: u32 = 0,
    len: u32 = 0,
}

struct TcMatchRange {
    lo: i64 = 0,
    hi: i64 = 0,
}

struct TcFvRemap {
    from_vid: u32 = NO_ID,
    to_vid:   u32 = NO_ID,
}

struct TcCallInfo {
    spec_id:         u32 = NO_ID,
    rettypes_off:    u32 = 0,
    rettypes_len:    u32 = 0,
    fv_body:         u32 = NO_ID,
    fv_params_off:   u32 = 0,
    fv_params_len:   u32 = 0,
    dispatch_off:    u32 = 0,
    dispatch_len:    u32 = 0,
    dispatch_arg:    i32 = -1,
    callable_target: u32 = NO_ID,
    fmtspecs_off:    u32 = 0,
    fmtspecs_len:    u32 = 0,
    fmttys_off:      u32 = 0,
    fmt_arg_off:     u32 = 0,
    fmt_arg_len:     u32 = 0,
    scope_tasks_off: u32 = 0,
    scope_tasks_len: u32 = 0,
    scope_types_off: u32 = 0,
    scope_res_off:   u32 = 0,
    scope_res_len:   u32 = 0,
    scope_loans_off: u32 = 0,
    scope_loans_len: u32 = 0,
    scope_slots_off: u32 = 0,
    scope_slots_len: u32 = 0,
    task_args_off:   u32 = 0,
    task_args_len:   u32 = 0,
    task_vals_off:   u32 = 0,
    task_vals_len:   u32 = 0,
    task_deads_off:  u32 = 0,
    task_deads_len:  u32 = 0,
    task_ops_off:    u32 = 0,
    task_ops_len:    u32 = 0,
    task_lroots_off: u32 = 0,
    task_lroots_len: u32 = 0,
    task_loans_off:  u32 = 0,
    task_loans_len:  u32 = 0,
    task_slots_off:  u32 = 0,
    task_slots_len:  u32 = 0,
    task_box_child:  u32 = NO_ID,
    task_box_erased: u32 = NO_ID,
    scope_ctrl:      u32 = NO_ID,
    scope_slot:      u32 = 0,
    callable_ty:     u32 = NO_ID,
    val_args_off:    u32 = 0,
    val_args_len:    u32 = 0,
    fvremap_off:     u32 = 0,
    fvremap_len:     u32 = 0,
    default_mask:    u64 = 0,
    fmt_hook_mask:   u64 = 0,
    fmt_byref_mask:  u64 = 0,
    default_init:    u32 = NO_ID,
    flags:           u32 = 0, // CF_*
}

// ============================================================================
// Open-Addressing Hash Table Slots
// ============================================================================

struct TcSymSlot {
    hash: u64     = 0,
    ns:   AstSpan = AstSpan {},
    name: AstSpan = AstSpan {},
    id:   u32     = NO_ID, // FnId head or VarDecl NodeId
}

struct TcPairSlot {
    key: u64 = 0, // 0 = empty; (tag << 62) | (t1 << 31) | t2 (with +1 bias)
    val: u8  = 0,
}

// ============================================================================
// Global Typechecker Arenas & State
// ============================================================================

var g_tc_failed:                bool               = false;
var g_tc_abandoned:             bool               = false;
var g_tc_item_errs:             AstSpan[>..<]      = [];
var g_tc_reachable:             bool               = true;
var g_tc_library:               bool               = false;
var g_tc_nomain:                bool               = false;
var g_tc_bindonly:              bool               = false;
var g_tc_typesbuild:            i32                = 0;
var g_tc_scope_seq:             i32                = 0;
var g_tc_has_task_loans:        bool               = false;
var g_tc_has_task_holder_loans: bool               = false;
var g_tc_has_task_resize_loans: bool               = false;
var g_tc_has_ownership:         bool               = false;
var g_tc_has_pure:              bool               = false;
var g_tc_has_caps:              bool               = false;
var g_tc_spec_caps:             u32[>..<]          = [];
var g_tc_has_threads:           bool               = false;
var g_tc_global_vds:            u32[>..<]          = [];
var g_tc_thread_globals:        u32[>..<]          = [];
var g_tc_def_st:                u32[>..<]          = [];
var g_tc_def_fi:                u32[>..<]          = [];
var g_tc_root_init_node:        u32                = NO_ID;
var g_tc_sl_got:                u8[>..<]           = [];
var g_tc_sl_fnode:              u32[>..<]          = [];
var g_tc_sl_ord:                i32[>..<]          = [];
var g_tc_m_cov:                 u8[>..<]           = [];
var g_tc_m_elo:                 u64[>..<]          = [];
var g_tc_m_ehi:                 u64[>..<]          = [];
var g_tc_m_alo:                 u64[>..<]          = [];
var g_tc_m_ahi:                 u64[>..<]          = [];
var g_tc_m_alit:                u8[>..<]           = [];
var g_tc_flow_locs:             TcFlowEntry[>..<]  = [];
var g_tc_flow_glbs:             TcFlowEntry[>..<]  = [];
var g_tc_flow_kills:            TcKill[>..<]       = [];
var g_tc_flow_pin_loc:          i64                = 0;
var g_tc_flow_pin_glb:          i64                = 0;
var g_tc_flow_pin_kill:         i64                = 0;
var g_tc_narrowed_glbs:         u32[>..<]          = [];
var g_tc_narrow_tmp:            u32[>..<]          = [];
var g_tc_env_reads:             TcEnvRead[>..<]    = [];
var g_tc_rebinds:               TcRebindNode[>..<] = [];
var g_tc_assign_lhs_node:       u32                = NO_ID;
var g_tc_assign_slot_node:      u32                = NO_ID;
var g_tc_assign_slot_roots:     TcRoots            = TcRoots {};
var g_tc_assign_slot_wr:        bool               = false;
var g_tc_assign_slot_is_ref:    bool               = false;
var g_tc_assign_slot_is_slice:  bool               = false;
var g_tc_assign_slot_ty:        u32                = NO_ID;
var g_tc_assign_slot_reached:   u32                = NO_ID;
var g_tc_node_path:             TcPathEntry[>..<]  = [];
var g_tc_topdecl_depth:         i32                = 0;
var g_tc_const_frame_lim:       i32                = -1;
var g_tc_const_var_lim:         i32                = -1;
var g_tc_arm_binder:            u32[>..<]          = [];
var g_tc_arm_rng_off:           u32[>..<]          = [];
var g_tc_arm_rng_len:           u32[>..<]          = [];
var g_tc_arm_ranges:            TcMatchRange[>..<] = [];
var g_tc_for_idx:               u32[>..<]          = [];
var g_tc_call_args:             u32[>..<]          = [];
var g_tc_fvremaps:              TcFvRemap[>..<]    = [];
var g_tc_root_args:             TcRootArg[>..<]    = [];
var g_tc_ret_roots:             TcRetRoot[>..<]    = [];
var g_tc_stores:                TcStoreEvent[>..<] = [];
var g_tc_cls_stores:            TcStoreEvent[>..<] = [];
var g_tc_dests:                 TcDest[>..<]       = [];
var g_tc_tmp_rargs:             TcRootArg[>..<]    = [];
var g_tc_tmp_distinct:          u32[>..<]          = [];
var g_tc_tmp_dkeys:             i32[>..<]          = [];
var g_tc_tmp_cls_vars:          u32[>..<]          = [];
var g_tc_thread_heirs_p:        u32[>..<]          = [];
var g_tc_thread_heirs_c:        u32[>..<]          = [];
var g_tc_threaded_vars:         u32[>..<]          = [];
var g_tc_thread_bounds:         i32                = 0;

// Wave 4B shrink safety arenas & active stacks
var g_tc_block_pos:       TcBlockPos[>..<]     = [];
var g_tc_held:            TcHeldEntry[>..<]    = [];
var g_tc_in_for_iter:     bool                 = false;
var g_tc_for_rereads:     TcHeldEntry[>..<]    = [];
var g_tc_later:           TcLaterEntry[>..<]   = [];
var g_tc_kills:           TcKill[>..<]         = [];
var g_tc_shrinks:         TcShrinkEntry[>..<]  = [];
var g_tc_lshrinks:        TcLiveShrink[>..<]   = [];
var g_tc_sorders:         TcShrinkOrder[>..<]  = [];
var g_tc_okills:          TcOrderKill[>..<]    = [];
var g_tc_gshrinks:        TcGlobalShrink[>..<] = [];
var g_tc_class_uses:      TcClassUse[>..<]     = [];
var g_tc_tmp_lviews:      TcLiveView[>..<]     = [];
var g_tc_tmp_slots_ty:    u32[>..<]            = [];
var g_tc_tmp_slots_sl:    u8[>..<]             = [];
var g_tc_co_origins:      i32[>..<]            = [];
var g_tc_held_base:       i64                  = 0;
var g_tc_later_base:      i64                  = 0;
var g_tc_kills_base:      i64                  = 0;
var g_tc_rebuilding:      bool                 = false;
var g_tc_pathslive:       bool                 = false;
var g_tc_shrunk_cls:      u32                  = NO_ID;
var g_tc_shrunk_cls_ty:   u32                  = NO_ID;
var g_tc_co_active:       bool                 = false;
var g_tc_co_stores_base:  u32                  = 0;
var g_tc_co_before:       u32                  = 0xFFFFFFFF;
var g_tc_co_orig_base:    i64                  = 0;
var g_tc_co_orig_len:     i64                  = 0;
var g_tc_replay_tracking: bool                 = false;
var g_tc_map_fv:          bool                 = false;
var g_tc_replay_orig_cur: i32                  = -1;
var g_tc_loop_passes:     TcLoopPass[>..<]     = [];
var g_tc_stmt_expr:       u32                  = NO_ID;
var g_tc_fmt_seen:        u32[>..<]            = [];
var g_tc_fmt_recur:       u32[>..<]            = [];
struct TcCondRebind {
    nid: u32 = NO_ID,
    vid: u32 = NO_ID,
}

struct TcDeferMention {
    defer_nid: u32 = NO_ID,
    vid:       u32 = NO_ID,
}

struct TcLitAdapt {
    spec_id: u32 = NO_ID,
    param:   u32 = 0,
    type_id: u32 = NO_ID,
    line:    u32 = 0,
}

struct TcLitCheck {
    spec_id: u32  = NO_ID,
    param:   u32  = 0,
    ival:    i64  = 0,
    uns:     bool = false,
    at:      u32  = NO_ID,
}

struct TcLitFlow {
    from_spec:  u32 = NO_ID,
    from_param: u32 = 0,
    to_spec:    u32 = NO_ID,
    to_param:   u32 = 0,
}

struct TcNeed {
    spec_id:     u32 = NO_ID,
    target_spec: u32 = NO_ID,
}

struct TcNeedStep {
    fn_id:   u32 = NO_ID,
    spec_id: u32 = NO_ID,
}

struct TcNeedEdge {
    callee_spec: u32 = NO_ID,
    call_node:   u32 = NO_ID,
    steps_off:   u32 = 0,
    steps_len:   u32 = 0,
}

struct TcFrameExit {
    vars_off: u32  = 0,
    vars_len: u32  = 0,
    reached:  bool = false,
}

struct TcOuterExit {
    target_spec: u32 = NO_ID,
    vars_off:    u32 = 0,
    vars_len:    u32 = 0,
    next:        u32 = NO_ID,
}

struct TcBorrowedCallable {
    root:    u32 = NO_ID,
    env_ty:  u32 = NO_ID,
    at_node: u32 = NO_ID,
}

struct TcTaskArgRoot {
    arg_node: u32     = NO_ID,
    type_id:  u32     = NO_ID,
    roots:    TcRoots = TcRoots {},
    field:    i32     = 0,
}

struct TcScopeResizeRun {
    off: u32 = 0,
    len: u32 = 0,
}

var g_tc_borrowed_callables: TcBorrowedCallable[>..<] = [];
var g_tc_task_arg_roots:     TcTaskArgRoot[>..<]      = [];
var g_tc_task_res_owners:    u32[>..<]                = [];
var g_tc_scope_res_runs:     TcScopeResizeRun[>..<]   = [];
var g_tc_blob_bytes:         u8[>..<]                 = [];
var g_tc_blobs:              TcBlob[>..<]             = [];
var g_tc_task_vals:          u32[>..<]                = [];
var g_tc_task_deads:         u32[>..<]                = [];
var g_tc_task_ops:           TcTaskOperand[>..<]      = [];
var g_tc_task_loans:         u32[>..<]                = [];
var g_tc_task_slots:         TcTaskSlotLoan[>..<]     = [];
var g_tc_task_loan_roots:    TcTaskLoanRoot[>..<]     = [];
var g_tc_scope_loan_runs:    TcIdRun[>..<]            = [];
var g_tc_scope_slot_runs:    TcIdRun[>..<]            = [];
var g_tc_for_task_owner:     u32[>..<]                = [];

var g_tc_frame_exits: TcFrameExit[>..<] = [];
var g_tc_fexit_vars:  u32[>..<]         = [];
var g_tc_fexit_flags: u8[>..<]          = []; // bit 0=assigned, bit 1=maybe, bit 2=maybeonentry
var g_tc_outer_exits: TcOuterExit[>..<] = [];
var g_tc_oexit_vars:  u32[>..<]         = [];
var g_tc_oexit_flags: u8[>..<]          = []; // bit 0=assigned, bit 1=maybe

var g_tc_exp_nodes:      i64                  = 0;
var g_tc_cond_rebinds:   TcCondRebind[>..<]   = [];
var g_tc_defer_mentions: TcDeferMention[>..<] = [];
var g_tc_in_defer_depth: i32                  = 0;
var g_tc_in_spec:        i32                  = 0;
var g_tc_lit_adapts:     TcLitAdapt[>..<]     = [];
var g_tc_lit_checks:     TcLitCheck[>..<]     = [];
var g_tc_lit_flows:      TcLitFlow[>..<]      = [];
var g_tc_needs:          TcNeed[>..<]         = [];
var g_tc_need_edges:     TcNeedEdge[>..<]     = [];
var g_tc_need_steps:     TcNeedStep[>..<]     = [];
var g_tc_fmt_specs:      u32[>..<]            = [];
var g_tc_prev_recs:      TcCycleSnap[>..<]    = [];
var g_tc_cycle_changed:  bool                 = false;
var g_tc_rarg_vias:      TcRootVia[>..<]      = [];
var g_tc_growlog:        TcGrowLog[>..<]      = [];
var g_tc_grows:          TcGrowEntry[>..<]    = [];
var g_tc_grow_bkt:       u32[>..<]            = [];
var g_tc_grow_hnext:     u32[>..<]            = [];
var g_tc_grow_spec:      u64[>..<]            = [];
var g_tc_shrink_bkt:     u32[>..<]            = [];
var g_tc_shrink_hnext:   u32[>..<]            = [];
var g_tc_shrink_spec:    u64[>..<]            = [];
var g_tc_esccont:        u8[>..<]             = []; // 0=unset, 1=false, 2=true
var g_tc_hpr_cache:      u8[>..<]             = []; // 0=unset, 1=false, 2=true
var g_tc_blk_lu_node:    u32[32]              = [NO_ID; 32];
var g_tc_blk_lu_exact:   u8[32]               = [0; 32]; // 1 = exact AstSpan table (0 overflow), 0 = fallback
var g_tc_blk_has_defer:  u8[32]               = [0; 32]; // 1 = block has at least one NK_DEFER statement
var g_tc_blk_lu_cnt:     i32[32]              = [0; 32];
var g_tc_blk_lu_cur_ep:  u32[32]              = [0; 32];
var g_tc_blk_lu_epoch:   u32                  = 0;
var g_tc_blk_lu_ep:      u32[>..]             = [];      // lazily sized to 32 * 4096
var g_tc_blk_lu_tbl:     i32[>..]             = [];
var g_tc_blk_lu_span:    AstSpan[>..]         = [];
var g_tc_loop_bm_node:   u32[32]              = [NO_ID; 32];
var g_tc_loop_bm_exact:  u8[32]               = [0; 32]; // 1 = exact AstSpan set (0 overflow), 0 = bloom fallback
var g_tc_loop_bm_cnt:    i32[32]              = [0; 32];
var g_tc_loop_bm_bits:   u64[128]             = [0; 128];
var g_tc_loop_ht_span:   AstSpan[>..]         = [];      // lazily sized to 32 * 4096
var g_tc_loop_ht_ep:     u32[>..]             = [];
var g_tc_loop_ht_cur_ep: u32[32]              = [0; 32];
var g_tc_loop_ht_epoch:  u32                  = 0;
// Intrusive O(1) hash chain parallel to g_tc_scope_vars for tc_lookup_local_var
var g_tc_lvar_head: i32[256]  = [-1; 256];
var g_tc_lvar_prev: i32[>..<] = [];
var g_tc_lvar_bkt:  u8[>..<]  = [];
// Cached global static value candidates for tc_root_candidates (invalidated on g_tc_glob_ver / glob count)
var g_tc_glob_ver:       u32                  = 0;
var g_tc_rcand_built_n:  i64                  = -1;
var g_tc_rcand_built_v:  u32                  = 0;
var g_tc_glob_static:    u32[>..<]            = [];
var g_tc_glob_dyn:       u32[>..<]            = [];
var g_tc_rcand_keys:     u32[>..<]            = [];
var g_tc_rcand_vals:     TcRoots[>..<]        = [];
var g_tc_rcand_cnt:      i64                  = 0;
var g_tc_roots_tmp_buf:  TcRootAlt[>..<]      = [];
var g_tc_ra_ep:          u32[>..<]            = [];
var g_tc_ra_pos:         i32[>..<]            = [];
var g_tc_ra_epoch:       u32                  = 0;
var g_tc_ra_add_buf:     TcRootAlt[>..<]      = [];
var g_tc_grow_conflicts: TcGrowConflict[>..<] = [];
var g_tc_in_return:      bool                 = false;
var g_tc_arg_path:       u32                  = NO_ID;
var g_tc_defer_icopy:    bool                 = false;
var g_tc_tmp_fmt_sp:     u32[>..<]            = [];
var g_tc_tmp_fmt_ty:     u32[>..<]            = [];
var g_tc_tmp_fmt_arg:    TcFmtArg[>..<]       = [];
var g_tc_fmt_tys:        u32[>..<]            = [];
var g_tc_fmt_args:       TcFmtArg[>..<]       = [];
struct TcPendingTaskBox {
    nid:    u32 = NO_ID,
    src_ty: u32 = NO_ID,
    dst_ty: u32 = NO_ID,
}

struct TcScopeDynTask {
    scope_nid: u32 = NO_ID,
    spec_id:   u32 = NO_ID,
}

var g_tc_task_boxes:      TcTaskBox[>..<]        = [];
var g_tc_pending_tboxes:  TcPendingTaskBox[>..<] = [];
var g_tc_erased_task_sp:  u32[>..<]              = [];
var g_tc_scope_dyn_tasks: TcScopeDynTask[>..<]   = [];
var g_tc_relstores:       TcRelStore[>..<]       = [];
var g_tc_named_ret_uses:  TcNamedRetUse[>..<]    = [];
var g_tc_dest_used:       u8[>..<]               = [];
var g_tc_call_dsts:       TcDest[>..<]           = [];
var g_tc_call_dst_base:   i64                    = 0;
var g_tc_call_dst_len:    i64                    = 0;
var g_tc_call_res_ty:     u32                    = NO_ID;
var g_tc_call_fwd:        bool                   = false;
var g_tc_multi_dsts:      TcDest[>..<]           = [];
var g_tc_multi_dst_node:  u32                    = NO_ID;
var g_tc_multi_dst_base:  i64                    = 0;
var g_tc_multi_dst_len:   i64                    = 0;
var g_tc_retval_node:     u32                    = NO_ID;
var g_tc_const_use_at:    u32                    = NO_ID;
var g_tc_const_use_named: u32                    = NO_ID;
var g_tc_const_what:      AstSpan                = AstSpan {};
var g_sh_gr_file:         i32                    = 0;
var g_sh_gr_line:         u32                    = 0;
var g_tc_lsp_mode:        bool                   = false;
var g_tc_cancelled:       bool                   = false;
var g_tc_exemplars:       bool                   = false;
var g_tc_in_exemplar:     bool                   = false;
var g_tc_in_reached_fill: bool                   = false;
var g_tc_in_gselems_fill: bool                   = false;
var g_tc_in_refpts_fill:  bool                   = false;
var g_tc_opaque_member:   u32                    = NO_ID;
var g_tc_exemplar_base:   u32                    = NO_ID;

// Pre-interned primitive types
var g_tc_prim_ints: u32[11] = [NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID, NO_ID];
var g_tc_prim_f32:  u32     = NO_ID;
var g_tc_prim_f64:  u32     = NO_ID;
var g_tc_prim_bool: u32     = NO_ID;
var g_tc_prim_void: u32     = NO_ID;
var g_tc_prim_fn:   u32     = NO_ID;
var g_tc_prim_seq:  u32     = NO_ID;
var g_tc_prim_map:  u32     = NO_ID;
var g_tc_empty_arr: u32     = NO_ID;

// Flat pools
var g_tc_root_pool:    TcRootAlt[>..<]     = [];
var g_tc_scratch_text: u8[>..<]            = [];
var g_tc_type_ids:     u32[>..<]           = [];
var g_tc_var_ids:      u32[>..<]           = [];
var g_tc_spec_ids:     u32[>..<]           = [];
var g_tc_vruns:        TcFieldRunRef[>..<] = [];
var g_tc_vbuilt:       u8[>..<]            = [];
var g_tc_binds:        TcBind[>..<]        = [];
var g_tc_fnvals:       TcFnValBind[>..<]   = [];
var g_tc_fnv_sets:     u32[>..<]           = [];
var g_tc_sinsts:       TcStructInst[>..<]  = [];
var g_tc_einsts:       TcEnumInst[>..<]    = [];
var g_tc_vars:         TcVar[>..<]         = [];
var g_tc_specs:        TcFnSpec[>..<]      = [];
var g_tc_calls:        TcCallInfo[>..<]    = [];

// Active scope/frame stacks
var g_tc_frames:     TcFrame[>..<]   = [];
var g_tc_scopes:     TcScope[>..<]   = [];
var g_tc_scope_vars: u32[>..<]       = []; // Active lexical VarId stack
var g_tc_local_fns:  TcOuterFn[>..<] = [];
var g_tc_extra_bnds: TcBind[>..<]    = []; // Temporary binding override stack
var g_tc_extra_base: i64             = 0;
var g_tc_extra_on:   bool            = false;

// Instantiation recursion guard & deferred pointee validation
var g_tc_typechain: u32[>..<]            = [];
var g_tc_later_pts: TcLaterPointee[>..<] = [];
var g_tc_later_ch:  u32[>..<]            = [];

// Dense parallel side tables for AstType (indexed by tid or detail_id)
var g_tc_ty_size:   i64[>..<] = [];  // indexed by detail_id (-1 = unset)
var g_tc_ty_inst:   u32[>..<] = [];  // indexed by tid (StructInstId / EnumInstId)
var g_tc_ty_pool:   u32[>..<] = [];  // indexed by detail_id (VarId)
var g_tc_ty_opaque: u8[>..<]  = [];  // indexed by detail_id
var g_tc_stable:    u8[>..<]  = [];  // indexed by tid (StableTypeGraph)

// Dense parallel side tables for AstNode (indexed by nid)
var g_tc_nty:      u32[>..<]       = [];
var g_tc_nsym:     u32[>..<]       = [];
var g_tc_naux:     u32[>..<]       = [];
var g_tc_nbi:      i8[>..<]        = [];
var g_tc_nflags:   u32[>..<]       = [];
var g_tc_tofloats: TcToFloat[>..<] = [];

// Intrusive list heads per AST declaration
var g_tc_st_insts:    u32[>..<] = []; // indexed by struct_id
var g_tc_en_insts:    u32[>..<] = []; // indexed by enum_id
var g_tc_fn_specs:    u32[>..<] = []; // indexed by fn_id
var g_tc_deco_vals:   u32[>..<] = []; // checked StructLit NodeId per AstDecoApp index
var g_tc_fn_comb_off: u32[>..<] = []; // task combinator children slice offset per fn_id
var g_tc_fn_comb_len: u32[>..<] = []; // task combinator children slice len per fn_id
var g_tc_comb_kids:   u32[>..<] = []; // flattened child join SpecIds for combinators

// O(1) top-level symbol tables
var g_tc_fn_tbl:    TcSymSlot[>..<]  = [];
var g_tc_fn_next:   u32[>..<]        = [];  // intrusive overload chain per fn_id
var g_tc_glob_tbl:  TcSymSlot[>..<]  = [];  // (ns, name) -> VarDecl NodeId
var g_tc_glob_vids: u32[>..<]        = [];  // VarId per global decl index
var g_tc_enum_tbl:  TcSymSlot[>..<]  = [];  // (ns, name) -> EnumId
var g_tc_pair_tbl:  TcPairSlot[>..<] = [];
var g_tc_pair_cnt:  i64              = 0;

// Scratch buffers for §7.8 zero-stack-allocation recursion
var g_tc_msg:        u8[>..<]  = [];
var g_tc_msg2:       u8[>..<]  = [];
var g_tc_tmp_types:  u32[>..<] = [];
var g_tc_tmp_types2: u32[>..<] = [];
var g_tc_tmp_vars:   u32[>..<] = [];
var g_tc_tmp_seen:   u32[>..<] = [];
var g_tc_tmp_vis:    u32[>..<] = [];

// ============================================================================
// Reset & Table Sizing Helpers
// ============================================================================

fn tc_ensure_type_tables() {
    let n = g_ast_types.len;
    while g_tc_ty_size.len < n { g_tc_ty_size.push(-1); }
    while g_tc_ty_inst.len < n { g_tc_ty_inst.push(NO_ID); }
    while g_tc_ty_pool.len < n { g_tc_ty_pool.push(NO_ID); }
    while g_tc_ty_opaque.len < n { g_tc_ty_opaque.push(0); }
    while g_tc_stable.len < n { g_tc_stable.push(0); }
}

fn tc_ensure_node_tables() {
    let n = g_ast_nodes.len;
    while g_tc_nty.len < n { g_tc_nty.push(NO_ID); }
    while g_tc_nsym.len < n { g_tc_nsym.push(NO_ID); }
    while g_tc_naux.len < n { g_tc_naux.push(0); }
    while g_tc_nbi.len < n { g_tc_nbi.push(B_NONE); }
    while g_tc_nflags.len < n { g_tc_nflags.push(0); }
    while g_tc_arm_binder.len < g_ast_arms.len { g_tc_arm_binder.push(NO_ID); }
    while g_tc_arm_rng_off.len < g_ast_arms.len { g_tc_arm_rng_off.push(0); }
    while g_tc_arm_rng_len.len < g_ast_arms.len { g_tc_arm_rng_len.push(0); }
    while g_tc_for_idx.len < g_ast_fors.len { g_tc_for_idx.push(NO_ID); }
    while g_tc_for_task_owner.len < g_ast_fors.len { g_tc_for_task_owner.push(NO_ID); }
}

fn tc_ensure_decl_heads() {
    while g_tc_st_insts.len < g_ast_structs.len { g_tc_st_insts.push(NO_ID); }
    while g_tc_en_insts.len < g_ast_enums.len { g_tc_en_insts.push(NO_ID); }
    while g_tc_fn_specs.len < g_ast_fns.len { g_tc_fn_specs.push(NO_ID); }
    while g_tc_fn_next.len < g_ast_fns.len { g_tc_fn_next.push(NO_ID); }
    while g_tc_fn_comb_off.len < g_ast_fns.len { g_tc_fn_comb_off.push(0); }
    while g_tc_fn_comb_len.len < g_ast_fns.len { g_tc_fn_comb_len.push(0); }
    while g_tc_deco_vals.len < g_ast_decos.len { g_tc_deco_vals.push(NO_ID); }
}

fn tc_set_node_ty(nid: u32, tid: u32) {
    if nid >= g_tc_nty.len { tc_ensure_node_tables(); }
    g_tc_nty[nid as i64] = tid;
    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_CHECKED;
}

fn tc_mark_tofloat(nid: u32, from_ty: u32, flt_ty: u32) {
    if nid == NO_ID { return; }
    if nid >= g_tc_nflags.len { tc_ensure_node_tables(); }
    if (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) != 0 {
        var i: i64 = g_tc_tofloats.len - 1;
        while i >= 0 {
            if g_tc_tofloats[i].nid == nid {
                g_tc_tofloats[i].flt_ty = flt_ty;
                return;
            }
            i -= 1;
        }
    }
    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_TOFLOAT;
    g_tc_tofloats.push(TcToFloat { nid: nid, from_ty: from_ty, flt_ty: flt_ty });
}

fn tc_record_scope_dyn_task(scope_nid: u32, spec_id: u32) {
    if scope_nid == NO_ID || spec_id == NO_ID { return; }
    var i: i64 = 0;
    while i < g_tc_scope_dyn_tasks.len {
        let e = g_tc_scope_dyn_tasks[i];
        if e.scope_nid == scope_nid && e.spec_id == spec_id { return; }
        i += 1;
    }
    g_tc_scope_dyn_tasks.push(TcScopeDynTask { scope_nid: scope_nid, spec_id: spec_id });
}

fn tc_mark_task_box(nid: u32, child_sp: u32, erased_sp: u32) {
    if nid == NO_ID || child_sp == NO_ID || erased_sp == NO_ID { return; }
    if nid >= g_tc_nflags.len { tc_ensure_node_tables(); }
    if (g_tc_nflags[nid as i64] & TCNF_TASK_BOX) != 0 {
        var i: i64 = g_tc_task_boxes.len - 1;
        while i >= 0 {
            if g_tc_task_boxes[i].nid == nid {
                g_tc_task_boxes[i].child_sp = child_sp;
                g_tc_task_boxes[i].erased_sp = erased_sp;
                return;
            }
            i -= 1;
        }
    }
    g_tc_nflags[nid as i64] = g_tc_nflags[nid as i64] | TCNF_TASK_BOX;
    g_tc_task_boxes.push(TcTaskBox { nid: nid, child_sp: child_sp, erased_sp: erased_sp });
}

fn tc_add_blob(data: const u8[:]) -> u32 {
    let off = g_tc_blob_bytes.len as u32;
    g_tc_blob_bytes.append(data);
    let id = g_tc_blobs.len as u32;
    g_tc_blobs.push(TcBlob { off: off, len: data.len as u32 });
    return id;
}

fn tc_get_node_ty(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nty.len { return NO_ID; }
    return g_tc_nty[nid as i64];
}

fn tc_commit_type_ids(base: i64) -> u32, u32 {
    let cnt = g_tc_tmp_types.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_tc_type_ids.len as u32;
    g_tc_type_ids.append(g_tc_tmp_types[base..g_tc_tmp_types.len]);
    g_tc_tmp_types.pop_n(cnt);
    return off, cnt as u32;
}

fn tc_init_prims() {
    var s: i8 = IS_I8;
    while s <= IS_MATH_NAT {
        g_tc_prim_ints[s as i64] = ast_new_type(AstType { kind: TY_INT, storage: s });
        s += 1;
    }
    g_tc_prim_f32 = ast_new_type(AstType { kind: TY_FLT, storage: FS_F32 });
    g_tc_prim_f64 = ast_new_type(AstType { kind: TY_FLT, storage: FS_F64 });
    g_tc_prim_bool = ast_new_type(AstType { kind: TY_BOOL });
    g_tc_prim_void = ast_new_type(AstType { kind: TY_VOID });
    g_tc_prim_fn = ast_new_type(AstType { kind: TY_FN });
    g_tc_prim_seq = ast_new_type(AstType { kind: TY_SPEC_SEQ });
    g_tc_prim_map = ast_new_type(AstType { kind: TY_SPEC_MAP });
    g_tc_empty_arr = ast_new_type(AstType { kind: TY_ARRAY, akind: AK_FIXED, sub: g_tc_prim_void });
    tc_ensure_type_tables();
    g_tc_ty_size[g_ast_types[g_tc_empty_arr as i64].detail_id as i64] = 0;
}

fn tc_reset() {
    g_tc_failed = false;
    g_tc_abandoned = false;
    g_tc_cancelled = false;
    g_tc_quiet = false;
    g_tc_in_exemplar = false;
    g_tc_in_reached_fill = false;
    g_tc_in_gselems_fill = false;
    g_tc_in_refpts_fill = false;
    g_tc_opaque_member = NO_ID;
    g_tc_exemplar_base = NO_ID;
    g_tc_item_errs.clear();
    g_tc_reachable = true;
    g_tc_bindonly = false;
    g_tc_typesbuild = 0;
    g_tc_scope_seq = 0;
    g_tc_has_task_loans = false;
    g_tc_has_task_holder_loans = false;
    g_tc_has_ownership = false;
    g_tc_has_pure = false;
    g_tc_has_caps = false;
    g_tc_spec_caps.clear();
    g_tc_has_threads = false;
    g_tc_global_vds.clear();
    g_tc_thread_globals.clear();
    g_tc_def_st.clear();
    g_tc_def_fi.clear();
    g_tc_root_init_node = NO_ID;
    g_tc_sl_got.clear();
    g_tc_sl_fnode.clear();
    g_tc_sl_ord.clear();
    g_tc_m_cov.clear();
    g_tc_m_elo.clear();
    g_tc_m_ehi.clear();
    g_tc_m_alo.clear();
    g_tc_m_ahi.clear();
    g_tc_m_alit.clear();
    g_tc_flow_locs.clear();
    g_tc_flow_glbs.clear();
    g_tc_flow_kills.clear();
    g_tc_flow_pin_loc = 0;
    g_tc_flow_pin_glb = 0;
    g_tc_flow_pin_kill = 0;
    g_tc_narrowed_glbs.clear();
    g_tc_narrow_tmp.clear();
    g_tc_env_reads.clear();
    g_tc_rebinds.clear();
    g_tc_assign_lhs_node = NO_ID;
    g_tc_assign_slot_node = NO_ID;
    g_tc_assign_slot_roots = TcRoots {};
    g_tc_assign_slot_wr = false;
    g_tc_assign_slot_is_ref = false;
    g_tc_assign_slot_is_slice = false;
    g_tc_assign_slot_ty = NO_ID;
    g_tc_assign_slot_reached = NO_ID;
    g_tc_node_path.clear();
    g_tc_topdecl_depth = 0;
    g_tc_const_frame_lim = -1;
    g_tc_const_var_lim = -1;
    g_tc_arm_binder.clear();
    g_tc_arm_rng_off.clear();
    g_tc_arm_rng_len.clear();
    g_tc_arm_ranges.clear();
    g_tc_for_idx.clear();
    g_tc_call_args.clear();
    g_tc_fvremaps.clear();
    g_tc_root_args.clear();
    g_tc_ret_roots.clear();
    g_tc_stores.clear();
    g_tc_cls_stores.clear();
    g_tc_thread_heirs_p.clear();
    g_tc_thread_heirs_c.clear();
    g_tc_threaded_vars.clear();
    g_tc_thread_bounds = 0;
    g_tc_dests.clear();
    g_tc_tmp_rargs.clear();
    g_tc_tmp_distinct.clear();
    g_tc_tmp_dkeys.clear();
    g_tc_tmp_cls_vars.clear();

    g_tc_block_pos.clear();
    g_tc_held.clear();
    g_tc_in_for_iter = false;
    g_tc_for_rereads.clear();
    g_tc_later.clear();
    g_tc_kills.clear();
    g_tc_shrinks.clear();
    g_tc_lshrinks.clear();
    g_tc_sorders.clear();
    g_tc_okills.clear();
    g_tc_gshrinks.clear();
    g_tc_class_uses.clear();
    g_tc_tmp_lviews.clear();
    g_tc_tmp_slots_ty.clear();
    g_tc_tmp_slots_sl.clear();
    g_tc_co_origins.clear();
    g_tc_held_base = 0;
    g_tc_later_base = 0;
    g_tc_kills_base = 0;
    g_tc_rebuilding = false;
    g_tc_pathslive = false;
    g_tc_shrunk_cls = NO_ID;
    g_tc_shrunk_cls_ty = NO_ID;
    g_tc_co_active = false;
    g_tc_co_stores_base = 0;
    g_tc_co_before = 0xFFFFFFFF;
    g_tc_co_orig_base = 0;
    g_tc_co_orig_len = 0;
    g_tc_replay_tracking = false;
    g_tc_replay_orig_cur = -1;
    g_tc_loop_passes.clear();
    g_tc_stmt_expr = NO_ID;
    g_tc_fmt_seen.clear();
    g_tc_fmt_recur.clear();
    g_tc_exp_nodes = 0;
    g_tc_cond_rebinds.clear();
    g_tc_defer_mentions.clear();
    g_tc_in_defer_depth = 0;
    g_tc_in_spec = 0;
    g_tc_lit_adapts.clear();
    g_tc_lit_checks.clear();
    g_tc_lit_flows.clear();
    g_tc_needs.clear();
    g_tc_need_edges.clear();
    g_tc_need_steps.clear();
    g_tc_frame_exits.clear();
    g_tc_fexit_vars.clear();
    g_tc_fexit_flags.clear();
    g_tc_outer_exits.clear();
    g_tc_oexit_vars.clear();
    g_tc_oexit_flags.clear();
    g_tc_borrowed_callables.clear();
    g_tc_task_arg_roots.clear();
    g_tc_task_res_owners.clear();
    g_tc_scope_res_runs.clear();
    g_tc_fmt_specs.clear();
    g_tc_prev_recs.clear();
    g_tc_cycle_changed = false;
    g_tc_rarg_vias.clear();
    g_tc_growlog.clear();
    g_tc_grows.clear();
    g_tc_grow_bkt.clear();
    g_tc_grow_hnext.clear();
    g_tc_grow_spec.clear();
    g_tc_shrink_bkt.clear();
    g_tc_shrink_hnext.clear();
    g_tc_shrink_spec.clear();
    g_tc_esccont.clear();
    g_tc_hpr_cache.clear();
    var bsi: i64 = 0;
    while bsi < 32 {
        g_tc_blk_lu_node[bsi] = NO_ID;
        g_tc_blk_lu_exact[bsi] = 0;
        g_tc_blk_has_defer[bsi] = 0;
        g_tc_blk_lu_cnt[bsi] = 0;
        g_tc_blk_lu_cur_ep[bsi] = 0;
        g_tc_loop_bm_node[bsi] = NO_ID;
        g_tc_loop_bm_exact[bsi] = 0;
        g_tc_loop_bm_cnt[bsi] = 0;
        g_tc_loop_ht_cur_ep[bsi] = 0;
        bsi += 1;
    }
    var lvi: i64 = 0;
    while lvi < 256 { g_tc_lvar_head[lvi] = -1; lvi += 1; }
    g_tc_lvar_prev.clear();
    g_tc_lvar_bkt.clear();
    g_tc_glob_ver += 1;
    g_tc_rcand_built_n = -1;
    g_tc_glob_static.clear();
    g_tc_glob_dyn.clear();
    g_tc_rcand_keys.clear();
    g_tc_rcand_vals.clear();
    g_tc_rcand_cnt = 0;
    g_tc_roots_tmp_buf.clear();
    g_tc_ra_ep.clear();
    g_tc_ra_pos.clear();
    g_tc_ra_epoch = 0;
    g_tc_grow_conflicts.clear();
    g_tc_in_return = false;
    g_tc_arg_path = NO_ID;
    g_tc_defer_icopy = false;
    g_tc_tmp_fmt_sp.clear();
    g_tc_tmp_fmt_ty.clear();
    g_tc_tmp_fmt_arg.clear();
    g_tc_fmt_tys.clear();
    g_tc_fmt_args.clear();
    g_tc_task_boxes.clear();
    g_tc_pending_tboxes.clear();
    g_tc_erased_task_sp.clear();
    g_tc_scope_dyn_tasks.clear();
    g_tc_has_task_resize_loans = false;
    g_tc_blob_bytes.clear();
    g_tc_blobs.clear();
    g_tc_task_vals.clear();
    g_tc_task_deads.clear();
    g_tc_task_ops.clear();
    g_tc_task_loans.clear();
    g_tc_task_slots.clear();
    g_tc_task_loan_roots.clear();
    g_tc_scope_loan_runs.clear();
    g_tc_scope_slot_runs.clear();
    g_tc_for_task_owner.clear();
    g_tc_relstores.clear();
    g_tc_named_ret_uses.clear();
    g_tc_dest_used.clear();
    g_tc_call_dsts.clear();
    g_tc_call_dst_base = 0;
    g_tc_call_dst_len = 0;
    g_tc_call_res_ty = NO_ID;
    g_tc_call_fwd = false;
    g_tc_multi_dsts.clear();
    g_tc_multi_dst_node = NO_ID;
    g_tc_multi_dst_base = 0;
    g_tc_multi_dst_len = 0;
    g_tc_retval_node = NO_ID;
    g_tc_const_use_at = NO_ID;
    g_tc_const_use_named = NO_ID;
    g_tc_const_what = AstSpan {};

    g_tc_root_pool.clear();
    g_tc_scratch_text.clear();
    g_tc_type_ids.clear();
    g_tc_var_ids.clear();
    g_tc_spec_ids.clear();
    g_tc_vruns.clear();
    g_tc_vbuilt.clear();
    g_tc_binds.clear();
    g_tc_fnvals.clear();
    g_tc_fnv_sets.clear();
    g_tc_sinsts.clear();
    g_tc_einsts.clear();
    g_tc_vars.clear();
    g_tc_specs.clear();
    g_tc_calls.clear();

    g_tc_frames.clear();
    g_tc_scopes.clear();
    g_tc_scope_vars.clear();
    g_tc_local_fns.clear();
    g_tc_decl_fns.clear();
    g_tc_decl_sites.clear();
    g_tc_extra_bnds.clear();
    g_tc_extra_base = 0;
    g_tc_extra_on = false;

    g_tc_typechain.clear();
    g_tc_later_pts.clear();
    g_tc_later_ch.clear();

    g_tc_ty_size.clear();
    g_tc_ty_inst.clear();
    g_tc_ty_pool.clear();
    g_tc_ty_opaque.clear();
    g_tc_stable.clear();

    g_tc_nty.clear();
    g_tc_nsym.clear();
    g_tc_naux.clear();
    g_tc_nbi.clear();
    g_tc_nflags.clear();
    g_tc_tofloats.clear();

    g_tc_st_insts.clear();
    g_tc_en_insts.clear();
    g_tc_fn_specs.clear();
    g_tc_deco_vals.clear();
    g_tc_fn_comb_off.clear();
    g_tc_fn_comb_len.clear();
    g_tc_comb_kids.clear();

    g_tc_fn_tbl.clear();
    g_tc_fn_next.clear();
    g_tc_glob_tbl.clear();
    g_tc_glob_vids.clear();
    g_tc_enum_tbl.clear();
    g_tc_pair_tbl.clear();
    g_tc_pair_cnt = 0;

    g_tc_tmp_types.clear();
    g_tc_tmp_types2.clear();
    g_tc_tmp_vars.clear();
    g_tc_tmp_seen.clear();
    g_tc_tmp_vis.clear();
    g_tc_quiet = false;
    g_tc_in_call_adapt = false;
    g_tc_no_node_mut = false;
    g_tc_join_probes = 0;
    g_tc_pending_warns.clear();
    g_tc_cast_verdicts.clear();
    g_tc_warned.clear();
    g_tc_queue_sends.clear();
    g_tc_queue_recvs.clear();
    g_tc_refcopies.clear();
    g_tc_cast_alts.clear();
    g_tc_builtin_fb.clear();

    tc_init_prims();
    tc_ensure_node_tables();
    tc_ensure_decl_heads();
}

// ============================================================================
// Diagnostics (Zero Exceptions)
// ============================================================================

recursive fn tc_node_leftmost_col(nid: u32, fidx: i32, line: u32, best: u32) -> u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return best; }
    let n = g_ast_nodes[nid as i64];
    if n.fileidx != fidx || n.line != line { return best; }
    var res = best;
    if n.col > 0 && (res == 0 || n.col < res) { res = n.col; }
    let k = n.kind;
    if k == NK_BINARY || k == NK_ASSIGN || k == NK_INDEX || k == NK_RANGEEXPR || k == NK_WHILE {
        res = tc_node_leftmost_col(n.a, fidx, line, res);
        res = tc_node_leftmost_col(n.b, fidx, line, res);
    } else if k == NK_IFEXPR || k == NK_SLICEEXPR {
        res = tc_node_leftmost_col(n.a, fidx, line, res);
        res = tc_node_leftmost_col(n.b, fidx, line, res);
        res = tc_node_leftmost_col(n.c, fidx, line, res);
    } else if k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_LOOPEXPR ||
              k == NK_EARLYBLOCK || k == NK_DEFER || k == NK_BREAK || k == NK_INCDEC {
        res = tc_node_leftmost_col(n.a, fidx, line, res);
    } else if k == NK_CALL {
        res = tc_node_leftmost_col(n.a, fidx, line, res);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            res = tc_node_leftmost_col(g_ast_node_ids[(cd.args_off + i) as i64], fidx, line, res);
            i += 1;
        }
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            res = tc_node_leftmost_col(n.c, fidx, line, res);
        } else if (n.flags & NF_FLAG0) != 0 {
            res = tc_node_leftmost_col(n.a, fidx, line, res);
            res = tc_node_leftmost_col(n.b, fidx, line, res);
        } else {
            var i: u32 = 0;
            while i < n.b {
                res = tc_node_leftmost_col(g_ast_node_ids[(n.a + i) as i64], fidx, line, res);
                i += 1;
            }
        }
    } else if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sd.inits_len {
            res = tc_node_leftmost_col(g_ast_inits[(sd.inits_off + i) as i64].val, fidx, line, res);
            i += 1;
        }
    }
    return res;
}

fn tc_node_loc(nid: u32) -> i32, u32, u32, u32, u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return 0, 0, 0, 0, 0; }
    let n = g_ast_nodes[nid as i64];
    let col = tc_node_leftmost_col(nid, n.fileidx, n.line, n.col);
    return n.fileidx, n.line, col, n.end_line, n.end_col;
}

fn tc_file_is_stdlib(fidx: i32) -> bool {
    let fi = fidx as i64;
    if fi < 0 || fi >= g_prog_files.len { return false; }
    let pk = g_prog_files[fi].pkg as i64;
    return pk >= 0 && pk < g_prog_pkgs.len && g_prog_pkgs[pk].is_stdlib;
}

fn tc_carried_event(idx: u32) -> bool {
    var i: i64 = 0;
    while i < g_tc_loop_passes.len {
        let lp = g_tc_loop_passes[i];
        if lp.first_store <= idx && idx < lp.pass_store { return true; }
        i += 1;
    }
    return false;
}

fn tc_frame_fn_name(fi: i64) -> const u8[:] {
    var i = fi;
    while i >= 0 && i < g_tc_frames.len {
        let fr = g_tc_frames[i];
        if fr.fn_id != NO_ID && fr.fn_id < g_ast_fns.len && !fr.isdefault {
            return ast_str(g_ast_fns[fr.fn_id as i64].name);
        }
        if fr.spec_id != NO_ID && fr.spec_id < g_tc_specs.len {
            let fid = g_tc_specs[fr.spec_id as i64].fn_id;
            if fid != NO_ID && fid < g_ast_fns.len { return ast_str(g_ast_fns[fid as i64].name); }
        }
        i -= 1;
    }
    return "<fn>";
}

fn tc_append_where(out, fidx: i32, line: u32) {
    let fi = fidx as i64;
    if fi >= 0 && fi < g_prog_files.len {
        out.append(ast_str(g_prog_files[fi].path));
    }
    out.push(':');
    sh_append_i64(out, line);
}

recursive fn tc_diag_type_into(out: u8[>..]&, tid: u32) {
    if tid == NO_ID || tid >= g_ast_types.len { out.append("?"); return; }
    let t = g_ast_types[tid as i64];
    let cq = (t.flags & TYF_CONST) != 0;
    if (t.flags & TYF_OWNS) != 0 && t.kind != TY_TASK { out.append("own "); }
    if cq && t.kind != TY_REF && t.kind != TY_SLICE {
        out.append("const ");
    }
    if t.kind == TY_INT {
        if t.storage == IS_U8 { out.append("u8"); }
        else if t.storage == IS_I8 { out.append("i8"); }
        else if t.storage == IS_U16 { out.append("u16"); }
        else if t.storage == IS_I16 { out.append("i16"); }
        else if t.storage == IS_U32 { out.append("u32"); }
        else if t.storage == IS_I32 { out.append("i32"); }
        else if t.storage == IS_U64 { out.append("u64"); }
        else if t.storage == IS_VARINT { out.append("varint"); }
        else if t.storage == IS_MATH_INT { out.append("int"); }
        else if t.storage == IS_MATH_NAT { out.append("nat"); }
        else { out.append("i64"); }
        if (t.flags & TYF_HAS_IX) != 0 {
            out.append(if (t.flags & TYF_IX_UPTO) != 0 { " upto " } else { " in " });
            out.append(ast_str(t.name));
        }
        return;
    }
    if t.kind == TY_FLT {
        if t.storage == FS_F32 { out.append("f32"); } else { out.append("f64"); }
        return;
    }
    if t.kind == TY_BOOL { out.append("bool"); return; }
    if t.kind == TY_VOID { out.append("void"); return; }
    if t.kind == TY_REF {
        if cq { out.append("const "); }
        let need_p = t.sub != NO_ID && g_ast_types[t.sub as i64].kind == TY_SLICE &&
                     (cq || (g_ast_types[t.sub as i64].flags & TYF_CONST) != 0);
        if need_p { out.push('('); }
        tc_diag_type_into(out, t.sub);
        if need_p { out.push(')'); }
        if t.storage >= 0 {
            out.append("&<");
            out.append(ast_int_storage_name(t.storage));
            if t.name.len > 0 { out.append(" in "); out.append(ast_str(t.name)); }
            out.push('>');
            if (t.flags & TYF_OPTIONAL) != 0 { out.push('?'); }
        } else if (t.flags & TYF_OPTIONAL) != 0 {
            out.push('?');
        } else {
            out.push('&');
        }
        return;
    }
    if t.kind == TY_SLICE {
        if cq { out.append("const "); }
        tc_diag_type_into(out, t.sub);
        out.append("[:]");
        return;
    }
    if t.kind == TY_ARRAY {
        tc_diag_type_into(out, t.sub);
        out.push('[');
        let det = t.detail_id as i64;
        let sz = if det < g_tc_ty_size.len { g_tc_ty_size[det] } else { -1 };
        if t.akind == AK_FIXED {
            if sz >= 0 { sh_append_i64(out, sz); }
            else { out.push('?'); }
        } else if t.akind == AK_VAR {
            if t.storage >= 0 { out.append(ast_int_storage_name(t.storage)); }
        } else if t.akind == AK_LIMITED {
            out.append("..");
            if sz >= 0 { sh_append_i64(out, sz); }
        } else if t.akind == AK_GROW {
            out.append(">..");
        } else {
            out.append(">..<");
        }
        out.push(']');
        return;
    }
    if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
        out.append(ast_str(g_ast_structs[t.sub as i64].qname));
        if t.args_len > 0 {
            out.push('<');
            var i: u32 = 0;
            while i < t.args_len {
                if i > 0 { out.append(", "); }
                tc_diag_type_into(out, g_ast_type_ids[(t.args_off + i) as i64]);
                i += 1;
            }
            out.push('>');
        }
        return;
    }
    if t.kind == TY_ENUM && t.sub < g_ast_enums.len {
        out.append(ast_str(g_ast_enums[t.sub as i64].qname));
        if t.args_len > 0 {
            out.push('<');
            var i: u32 = 0;
            while i < t.args_len {
                if i > 0 { out.append(", "); }
                tc_diag_type_into(out, g_ast_type_ids[(t.args_off + i) as i64]);
                i += 1;
            }
            out.push('>');
        }
        if (t.flags & TYF_VARMODE) != 0 { out.append(".."); }
        return;
    }
    if t.kind == TY_VARIANT {
        let et = g_ast_types[t.sub as i64];
        if et.kind == TY_ENUM && et.sub < g_ast_enums.len {
            out.append(ast_str(g_ast_enums[et.sub as i64].qname));
            if et.args_len > 0 {
                out.push('<');
                var i: u32 = 0;
                while i < et.args_len {
                    if i > 0 { out.append(", "); }
                    tc_diag_type_into(out, g_ast_type_ids[(et.args_off + i) as i64]);
                    i += 1;
                }
                out.push('>');
            }
        } else {
            tc_diag_type_into(out, t.sub);
        }
        out.push('.');
        out.append(ast_str(t.name));
        return;
    }
    if t.name.len > 0 { out.append(ast_str(t.name)); return; }
    out.append("?");
}

recursive fn tc_type_names_generic(tid: u32, gname: const u8[:]) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_GENERIC && ast_span_eq_str(t.name, gname) { return true; }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE || t.kind == TY_REF || t.kind == TY_VARIANT {
        return tc_type_names_generic(t.sub, gname);
    }
    if t.kind == TY_STRUCT || t.kind == TY_ENUM || t.kind == TY_GENERIC || t.kind == TY_UNRESOLVED || t.kind == TY_TASK {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_type_names_generic(g_ast_type_ids[(t.args_off + i) as i64], gname) { return true; }
            i += 1;
        }
        return false;
    }
    if t.kind == TY_FN || t.kind == TY_CALLABLE {
        var i: u32 = 0;
        while i < t.args_len {
            if tc_type_names_generic(g_ast_type_ids[(t.args_off + i) as i64], gname) { return true; }
            i += 1;
        }
        var ri: u32 = 0;
        while ri < t.rets_len {
            if tc_type_names_generic(g_ast_type_ids[(t.rets_off + ri) as i64], gname) { return true; }
            ri += 1;
        }
        return false;
    }
    return false;
}

fn tc_dump_instance_parts_into(out: u8[>..]&, fn_id: u32, arg_off: u32, arg_len: u32, litmask: u64,
                               b_off: u32, b_len: u32, fv_off: u32, fv_len: u32, from_extra: bool) {
    let f = g_ast_fns[fn_id as i64];
    out.append(ast_str(f.qname));
    var listed = false;
    var gi: u32 = 0;
    while gi < f.generics_len {
        let gp = g_ast_gparams[(f.generics_off + gi) as i64];
        let gnm = ast_str(gp.name);
        var fi: u32 = 0;
        while fi < fv_len {
            let fb = g_tc_fnvals[(fv_off + fi) as i64];
            if ast_span_eq_str(fb.name, gnm) {
                out.append(if listed { ", " } else { "<" });
                listed = true;
                out.append(gnm);
                out.append(" = ");
                if fb.fn_id != NO_ID && fb.fn_id < g_ast_fns.len {
                    out.append(ast_str(g_ast_fns[fb.fn_id as i64].qname));
                } else if fb.fv_node != NO_ID && fb.fv_node < g_ast_nodes.len {
                    let fvn = g_ast_nodes[fb.fv_node as i64];
                    out.append("{block at ");
                    tc_append_where(out, fvn.fileidx, fvn.line);
                    out.push(':');
                    sh_append_i64(out, fvn.col);
                    out.push('}');
                } else {
                    out.push('?');
                }
            }
            fi += 1;
        }
        var named = false;
        var pi: u32 = 0;
        while pi < f.params_len {
            let pt = g_ast_params[(f.params_off + pi) as i64].type_id;
            if pt != NO_ID && tc_type_names_generic(pt, gnm) { named = true; break; }
            pi += 1;
        }
        if !named {
            var bi: u32 = 0;
            while bi < b_len {
                let bnd = if from_extra { g_tc_extra_bnds[(b_off + bi) as i64] } else { g_tc_binds[(b_off + bi) as i64] };
                if ast_span_eq_str(bnd.name, gnm) {
                    out.append(if listed { ", " } else { "<" });
                    listed = true;
                    out.append(gnm);
                    out.append(" = ");
                    tc_diag_type_into(out, bnd.type_id);
                }
                bi += 1;
            }
        }
        gi += 1;
    }
    if listed { out.push('>'); }
    out.push('(');
    var i: u32 = 0;
    while i < arg_len {
        if i > 0 { out.append(", "); }
        let at_i = g_tc_type_ids[(arg_off + i) as i64];
        if i < 64 && (litmask & ((1 as u64) << i)) != 0 && at_i != NO_ID && g_ast_types[at_i as i64].kind == TY_INT {
            out.append("literal ");
        }
        tc_diag_type_into(out, at_i);
        i += 1;
    }
    out.push(')');
}

fn tc_dump_instance_into(out: u8[>..]&, fn_id: u32, sp_id: u32) {
    let f = g_ast_fns[fn_id as i64];
    out.append(if (f.flags & FNF_THREAD) != 0 { "in thread_fn " } else { "in fn " });
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        tc_dump_instance_parts_into(out, fn_id, sp.argtypes_off, sp.argtypes_len, sp.litmask,
                                    sp.bindings_off, sp.bindings_len, sp.fnvals_off, sp.fnvals_len, false);
    } else {
        out.append(ast_str(f.qname));
        out.append("()");
    }
}

fn tc_active_expansion_trace() -> AstSpan {
    var i = g_tc_node_path.len - 1;
    while i >= 0 {
        let tr = clone_get_node_trace(g_tc_node_path[i].node);
        if tr.len > 0 { return tr; }
        i -= 1;
    }
    return AstSpan {};
}

fn tc_append_trace_rels(tr: AstSpan) {
    if tr.len == 0 { return; }
    let s = ast_str(tr);
    var pos: i64 = 0;
    while pos < s.len {
        if pos + 3 <= s.len && s[pos] == '\n' && s[pos + 1] == ' ' && s[pos + 2] == ' ' {
            pos += 3;
        }
        var nxt = pos;
        while nxt < s.len {
            if nxt + 3 <= s.len && s[nxt] == '\n' && s[nxt + 1] == ' ' && s[nxt + 2] == ' ' {
                break;
            }
            nxt += 1;
        }
        if nxt > pos {
            g_ast_diag_rels.push(AstDiagRelated {
                msg:     ast_text_add(s[pos..nxt]),
                fileidx: -1,
            });
        }
        pos = nxt;
    }
}

fn tc_error_at_span(fileidx: i32, line: u32, col: u32, end_line: u32, end_col: u32, msg: const u8[:],
                    trace_in: AstSpan = AstSpan {}) {
    if g_tc_failed || g_tc_abandoned || g_tc_cancelled { return; }
    if g_tc_quiet { g_tc_failed = true; return; }
    let msg_sp = ast_text_add(msg);
    let rel_off = g_ast_diag_rels.len as u32;
    let top_tr = if trace_in.len > 0 { trace_in } else { tc_active_expansion_trace() };
    var last_tr = AstSpan {};
    if top_tr.len > 0 {
        tc_append_trace_rels(top_tr);
        last_tr = top_tr;
    }
    var rbuf: u8[>..] = [];
    // Count instantiation chain depth for MAXCHAIN truncation (src/typecheck.h:656-700)
    var chain: i64 = 0;
    var fi_c:  i64 = 0;
    while fi_c < g_tc_frames.len {
        let fr_c = g_tc_frames[fi_c];
        if fr_c.fn_id != NO_ID && !fr_c.isfunval { chain += 1; }
        fi_c += 1;
    }
    var nth: i64 = 0;
    var fi = g_tc_frames.len - 1;
    while fi >= 0 {
        let fr = g_tc_frames[fi];
        if fr.expansiontrace.len > 0 && !ast_span_eq(fr.expansiontrace, last_tr) {
            tc_append_trace_rels(fr.expansiontrace);
            last_tr = fr.expansiontrace;
        }
        if fr.default_fn != NO_ID {
            let df = g_ast_fns[fr.default_fn as i64];
            var cf = fr.call_fileidx;
            var cl = fr.call_line;
            var cc = fr.call_col;
            var cel = fr.call_end_line;
            var cec = fr.call_end_col;
            if fr.call_node != NO_ID {
                cf, cl, cc, cel, cec = tc_node_loc(fr.call_node);
            }
            rbuf.clear();
            rbuf.append("in the default of parameter ");
            if fr.default_param >= 0 && (fr.default_param as u32) < df.params_len {
                rbuf.append(ast_str(g_ast_params[(df.params_off + (fr.default_param as u32)) as i64].name));
            }
            rbuf.append(" of ");
            rbuf.append(ast_str(df.qname));
            rbuf.append(", for the call at ");
            tc_append_where(rbuf, cf, cl);
            g_ast_diag_rels.push(AstDiagRelated {
                msg:      ast_text_add(rbuf[..]),
                fileidx:  cf,
                line:     cl,
                col:      cc,
                end_line: cel,
                end_col:  cec,
            });
            fi -= 1;
            continue;
        }
        if fr.fn_id == NO_ID || fr.isfunval {
            fi -= 1;
            continue;
        }
        nth += 1;
        if chain > 20 && nth > 10 && nth <= chain - 10 {
            if nth == 11 {
                rbuf.clear();
                rbuf.append("... ");
                sh_append_i64(rbuf, chain - 20);
                rbuf.append(" more instantiations");
                g_ast_diag_rels.push(AstDiagRelated {
                    msg:     ast_text_add(rbuf[..]),
                    fileidx: -1,
                });
            }
            fi -= 1;
            continue;
        }
        let cf = fr.call_fileidx;
        let cl = fr.call_line;
        let cc = fr.call_col;
        let cel = fr.call_end_line;
        let cec = fr.call_end_col;
        rbuf.clear();
        tc_dump_instance_into(rbuf, fr.fn_id, fr.spec_id);
        rbuf.append(" instantiated from ");
        tc_append_where(rbuf, cf, cl);
        g_ast_diag_rels.push(AstDiagRelated {
            msg:      ast_text_add(rbuf[..]),
            fileidx:  cf,
            line:     cl,
            col:      cc,
            end_line: cel,
            end_col:  cec,
        });
        fi -= 1;
    }
    var dfidx = fileidx;
    var dline = line;
    var dcol = col;
    var deline = end_line;
    var decol = end_col;
    var rel_len = (g_ast_diag_rels.len as u32) - rel_off;
    // LibraryCallLocation (`src/typecheck.h:587-596`): relocate stdlib errors to the user's call site
    if tc_file_is_stdlib(dfidx) && rel_len > 0 {
        var rscan: u32 = 0;
        while rscan < rel_len {
            let rr = g_ast_diag_rels[(rel_off + rscan) as i64];
            if rr.fileidx >= 0 && !tc_file_is_stdlib(rr.fileidx) {
                let def_rel = AstDiagRelated {
                    msg:      ast_text_add("while checking this standard library expression"),
                    fileidx:  dfidx,
                    line:     dline,
                    col:      dcol,
                    end_line: deline,
                    end_col:  decol,
                };
                dfidx = rr.fileidx;
                dline = rr.line;
                dcol = rr.col;
                deline = rr.end_line;
                decol = rr.end_col;
                g_ast_diag_rels.push(def_rel);
                var sh_i = g_ast_diag_rels.len - 1;
                while sh_i > rel_off {
                    g_ast_diag_rels[sh_i] = g_ast_diag_rels[sh_i - 1];
                    sh_i -= 1;
                }
                g_ast_diag_rels[rel_off as i64] = def_rel;
                rel_len += 1;
                break;
            }
            rscan += 1;
        }
    }
    g_ast_diags.push(AstDiag {
        msg:      msg_sp,
        fileidx:  dfidx,
        line:     dline,
        col:      dcol,
        end_line: deline,
        end_col:  decol,
        rel_off:  rel_off,
        rel_len:  rel_len,
    });
    g_tc_failed = true;
}

fn tc_error_at(fileidx: i32, line: u32, col: u32, msg: const u8[:]) {
    tc_error_at_span(fileidx, line, col, 0, 0, msg);
}

fn tc_error_node(nid: u32, msg: const u8[:]) {
    if nid == NO_ID {
        tc_error_at_span(0, 0, 0, 0, 0, msg);
        return;
    }
    let fidx, ln, col, eln, ecol = tc_node_loc(nid);
    tc_error_at_span(fidx, ln, col, eln, ecol, msg, clone_get_node_trace(nid));
}

fn tc_item_error(nid: u32, msg: const u8[:]) {
    var i: i64 = 0;
    while i < g_tc_item_errs.len {
        if ast_span_eq_str(g_tc_item_errs[i], msg) { return; }
        i += 1;
    }
    g_tc_item_errs.push(ast_text_add(msg));
    let sf = g_tc_failed;
    let sa = g_tc_abandoned;
    g_tc_failed = false;
    g_tc_abandoned = false;
    tc_error_node(nid, msg);
    g_tc_failed = sf;
    g_tc_abandoned = sa;
}

fn tc_error_type(tid: u32, msg: const u8[:]) {
    if tid == NO_ID {
        tc_error_at(0, 0, 0, msg);
        return;
    }
    let t = g_ast_types[tid as i64];
    tc_error_at(t.fileidx, t.line, t.col, msg);
}

fn tc_warn_at(fileidx: i32, line: u32, col: u32, msg: const u8[:]) {
    if g_tc_quiet { return; }
    g_ast_diags.push(AstDiag {
        msg:     ast_text_add(msg),
        fileidx: fileidx,
        line:    line,
        col:     col,
        is_warn: true,
    });
}

fn tc_warnings_held() -> bool {
    return g_tc_loop_passes.len > 0 || g_tc_join_probes > 0;
}

fn tc_emit_warn_dedup_span(fileidx: i32, line: u32, col: u32, end_line: u32, end_col: u32, msg: const u8[:]) {
    if g_tc_quiet { return; }
    var i: i64 = 0;
    while i < g_tc_warned.len {
        let w = g_tc_warned[i];
        if w.fileidx == fileidx && w.line == line && w.col == col && ast_span_eq_str(w.msg, msg) {
            return;
        }
        i += 1;
    }
    let sp = ast_text_add(msg);
    g_tc_warned.push(TcWarnKey { fileidx: fileidx, line: line, col: col, msg: sp });
    g_ast_diags.push(AstDiag {
        msg:      sp,
        fileidx:  fileidx,
        line:     line,
        col:      col,
        end_line: end_line,
        end_col:  end_col,
        is_warn:  true,
    });
}

fn tc_emit_warn_dedup(fileidx: i32, line: u32, col: u32, msg: const u8[:]) {
    tc_emit_warn_dedup_span(fileidx, line, col, 0, 0, msg);
}

fn tc_warn_node(nid: u32, msg: const u8[:]) {
    if g_tc_quiet || tc_stopped() || nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let fidx, ln, col, eln, ecol = tc_node_loc(nid);
    if tc_warnings_held() {
        g_tc_pending_warns.push(TcPendingWarn {
            fileidx:  fidx,
            line:     ln,
            col:      col,
            end_line: eln,
            end_col:  ecol,
            msg:      ast_text_add(msg),
        });
        return;
    }
    tc_emit_warn_dedup_span(fidx, ln, col, eln, ecol, msg);
}

fn tc_flush_warnings() {
    var i: i64 = 0;
    while i < g_tc_pending_warns.len {
        let w = g_tc_pending_warns[i];
        if w.cast_fidx >= 0 {
            g_tc_cast_verdicts.push(w);
        } else {
            tc_emit_warn_dedup_span(w.fileidx, w.line, w.col, w.end_line, w.end_col, ast_str(w.msg));
        }
        i += 1;
    }
    g_tc_pending_warns.clear();
}

fn tc_discard_pending_warnings(mark: i64) {
    if g_tc_pending_warns.len > mark {
        g_tc_pending_warns.pop_n(g_tc_pending_warns.len - mark);
    }
}

fn tc_user_ref_of(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    return n.kind == NK_UNARY && n.op == TK_BITAND && (n.flags & NF_FLAG0) == 0;
}

fn tc_fn_is_generic(fn_id: u32) -> bool {
    if fn_id == NO_ID || fn_id >= g_ast_fns.len { return false; }
    let f = g_ast_fns[fn_id as i64];
    if f.generics_len > 0 { return true; }
    var i: u32 = 0;
    while i < f.params_len {
        if g_ast_params[(f.params_off + i) as i64].type_id == NO_ID { return true; }
        i += 1;
    }
    return false;
}

fn tc_in_generic_code() -> bool {
    var i = (g_tc_frames.len - 1) as i32;
    while i >= 0 {
        let fr = g_tc_frames[i as i64];
        if fr.isfunval && !fr.isdefault { return true; }
        if tc_fn_is_generic(fr.fn_id) || tc_fn_is_generic(fr.default_fn) { return true; }
        var sp = fr.lex_spec;
        while sp != NO_ID && sp < g_tc_specs.len {
            let s = g_tc_specs[sp as i64];
            if s.bindings_len > 0 || tc_fn_is_generic(s.fn_id) { return true; }
            sp = s.lex_parent;
        }
        if fr.isdefault || fr.lex_frame < 0 || fr.lex_frame >= i { return false; }
        i = fr.lex_frame;
    }
    return false;
}

fn tc_expr_scratch(nid: u32, fallback: const u8[:]) -> AstSpan {
    var eb: u8[>..] = [];
    if nid != NO_ID { tc_expr_str_into(eb, nid); }
    else { eb.append(fallback); }
    return tc_scratch_add(eb[..]);
}

recursive fn tc_expr_str_into(out: u8[>..]&, nid_in: u32) {
    var nid = nid_in;
    while nid != NO_ID && nid < g_ast_nodes.len {
        let cn = g_ast_nodes[nid as i64];
        if cn.kind == NK_UNARY && cn.op == TK_BITAND && (cn.flags & NF_FLAG0) != 0 {
            nid = cn.a;
            continue;
        }
        if cn.kind == NK_ASCAST && nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_IMPLICIT) != 0 {
            nid = cn.a;
            continue;
        }
        break;
    }
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        if n.ns.len > 0 { out.append(ast_str(n.ns)); out.append("::"); }
        out.append(ast_str(n.text));
        return;
    }
    if k == NK_INTLIT {
        let iv = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 {
            sh_append_u64(out, iv as u64);
        } else {
            sh_append_i64(out, iv);
        }
        return;
    }
    if k == NK_DOT {
        if n.a != NO_ID { tc_expr_str_into(out, n.a); }
        out.push('.');
        out.append(ast_str(n.text));
        return;
    }
    if k == NK_INDEX {
        tc_expr_str_into(out, n.a);
        out.push('[');
        tc_expr_str_into(out, n.b);
        out.push(']');
        return;
    }
    if k == NK_BINARY {
        out.push('(');
        tc_expr_str_into(out, n.a);
        out.push(' ');
        out.append(tok_name(n.op));
        out.push(' ');
        tc_expr_str_into(out, n.b);
        out.push(')');
        return;
    }
    if k == NK_UNARY {
        out.append(tok_name(n.op));
        tc_expr_str_into(out, n.a);
        return;
    }
    if k == NK_ASCAST {
        out.push('(');
        tc_expr_str_into(out, n.a);
        out.append(if (n.flags & NF_FLAG0) != 0 { " as! " } else { " as " });
        dump_type(out, n.b);
        out.push(')');
        return;
    }
    if k == NK_CALL {
        tc_expr_str_into(out, n.a);
        out.push('(');
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len {
            if i > 0 { out.append(", "); }
            tc_expr_str_into(out, g_ast_node_ids[(cd.args_off + i) as i64]);
            i += 1;
        }
        out.push(')');
        return;
    }
    dump_node(out, nid, 0);
}

fn tc_refcopy_push(v: TcVal&, nid: u32) {
    if nid == NO_ID { return; }
    let off = g_tc_refcopies.len as u32;
    var i: u32 = 0;
    while i < v.refcopy_len {
        let x = g_tc_refcopies[(v.refcopy_off + i) as i64];
        if x == nid { return; }
        i += 1;
    }
    i = 0;
    while i < v.refcopy_len {
        g_tc_refcopies.push(g_tc_refcopies[(v.refcopy_off + i) as i64]);
        i += 1;
    }
    g_tc_refcopies.push(nid);
    v.refcopy_off = off;
    v.refcopy_len = ((g_tc_refcopies.len as u32) - off) as u16;
}

fn tc_refcopy_merge(dst: TcVal&, src: TcVal) {
    if src.refcopy_len == 0 { return; }
    if dst.refcopy_len == 0 {
        dst.refcopy_off = src.refcopy_off;
        dst.refcopy_len = src.refcopy_len;
        return;
    }
    var i: u32 = 0;
    while i < src.refcopy_len {
        tc_refcopy_push(dst, g_tc_refcopies[(src.refcopy_off + i) as i64]);
        i += 1;
    }
}

fn tc_ref_copy_warning(nid: u32) {
    if !tc_user_ref_of(nid) { return; }
    let ch = g_ast_nodes[nid as i64].a;
    g_tc_warn_buf.clear();
    g_tc_warn_buf.append("redundant &: the construct's value is a copy of ");
    tc_expr_str_into(g_tc_warn_buf, ch);
    g_tc_warn_buf.append(" either way (§4.1); a reference-typed binding binds ");
    tc_expr_str_into(g_tc_warn_buf, ch);
    g_tc_warn_buf.append(" without it");
    tc_warn_node(nid, g_tc_warn_buf[..]);
}

fn tc_ref_copy_warnings(v: TcVal) {
    var i: u32 = 0;
    while i < v.refcopy_len {
        tc_ref_copy_warning(g_tc_refcopies[(v.refcopy_off + i) as i64]);
        i += 1;
    }
}

fn tc_cast_alt_find(nid: u32) -> i64 {
    if nid == NO_ID { return -1; }
    var i = g_tc_cast_alts.len - 1;
    while i >= 0 {
        if g_tc_cast_alts[i].node_id == nid { return i; }
        i -= 1;
    }
    return -1;
}

fn tc_cast_alt_put(a: TcCastAlt) {
    let idx = tc_cast_alt_find(a.node_id);
    if idx >= 0 {
        g_tc_cast_alts[idx] = a;
        return;
    }
    g_tc_cast_alts.push(a);
}

fn tc_cast_alt_forget(nid: u32) {
    let idx = tc_cast_alt_find(nid);
    if idx < 0 { return; }
    let last = g_tc_cast_alts.len - 1;
    if idx != last { g_tc_cast_alts[idx] = g_tc_cast_alts[last]; }
    let _ = g_tc_cast_alts.pop();
}

fn tc_cast_typed_has(nid: u32) -> bool {
    let idx = tc_cast_alt_find(nid);
    return idx >= 0 && g_tc_cast_alts[idx].typed;
}

fn tc_builtin_fb_has(nid: u32) -> bool {
    var i = g_tc_builtin_fb.len - 1;
    while i >= 0 {
        if g_tc_builtin_fb[i] == nid { return true; }
        i -= 1;
    }
    return false;
}

fn tc_abandon() {
    g_tc_abandoned = true;
}

fn tc_stopped() -> bool {
    return g_tc_failed || g_tc_abandoned || g_tc_cancelled;
}

// ============================================================================
// Integer Storage Helpers
// ============================================================================

fn tc_int_bits(st: i8) -> i64 {
    match st {
        IS_I8 => 8,
        IS_U8 => 8,
        IS_I16 => 16,
        IS_U16 => 16,
        IS_I32 => 32,
        IS_U32 => 32,
        IS_I64 => 64,
        IS_U64 => 64,
        IS_VARINT => 64,
        IS_MATH_NAT => 127,
        IS_MATH_INT => 128,
        _ => 64,
    }
}

fn tc_fits_int_storage(val: i64, uns: bool, st: i8) -> bool {
    if st == IS_MATH_INT { return true; }
    if st == IS_MATH_NAT { return uns || val >= 0; }
    if st == IS_VARINT { return !uns; }
    if uns { return st == IS_U64; }
    match st {
        IS_I8 => val >= -128 && val <= 127,
        IS_I16 => val >= -32768 && val <= 32767,
        IS_I32 => val >= -2147483648 && val <= 2147483647,
        IS_I64 => true,
        IS_U8 => val >= 0 && val <= 255,
        IS_U16 => val >= 0 && val <= 65535,
        IS_U32 => val >= 0 && val <= 4294967295,
        IS_U64 => val >= 0,
        _ => false,
    }
}

fn tc_wrap_storage(val: i64, st: i8) -> i64 {
    match st {
        IS_I8 => val as! i8,
        IS_I16 => val as! i16,
        IS_I32 => val as! i32,
        IS_I64 => val,
        IS_U8 => val as! u8,
        IS_U16 => val as! u16,
        IS_U32 => val as! u32,
        IS_U64 => val,
        _ => val,
    }
}

fn tc_append_const_str(out: u8[>..<]&, val: i64, uns: bool) {
    if uns {
        sh_append_u64(out, val as! u64);
    } else {
        sh_append_i64(out, val);
    }
}

fn tc_scratch_add(s: const u8[:]) -> AstSpan {
    if s.len == 0 { return AstSpan {}; }
    let off = g_tc_scratch_text.len as u32;
    g_tc_scratch_text.append(s);
    return AstSpan { off: off, len: s.len as u32 };
}

fn tc_scratch_str(sp: AstSpan) -> const u8[:] {
    if sp.len == 0 { return ""; }
    let off = sp.off as i64;
    let len = sp.len as i64;
    return g_tc_scratch_text[off..(off + len)];
}

// ============================================================================
// TcRoots Operations (Inline 2-Slot + Overflow Pool)
// ============================================================================

fn tc_root_depth(vid: u32) -> i32 {
    if vid == ROOT_STATIC || vid == NO_ID { return 0; }
    return g_tc_vars[vid as i64].depth;
}

fn tc_roots_get(r: TcRoots, idx: i64) -> TcRootAlt {
    if idx == 0 { return r.alt0; }
    if idx == 1 { return r.alt1; }
    return g_tc_root_pool[r.extra_off + (idx - 2)];
}

fn tc_roots_set_at(r: TcRoots&, idx: i64, a: TcRootAlt) {
    if idx == 0 { r.alt0 = a; return; }
    if idx == 1 { r.alt1 = a; return; }
    g_tc_root_pool[r.extra_off + (idx - 2)] = a;
}

fn tc_roots_clear(r: TcRoots&) {
    r.len = 0;
    r.unknown = false;
}

fn tc_roots_set_unknown(r: TcRoots&) {
    r.len = 0;
    r.unknown = true;
}

fn tc_roots_set(r: TcRoots&, root: u32, exact: bool, from: u32, slotread: bool) {
    var fl: u8 = 0;
    if exact { fl = fl | RAF_EXACT; }
    if slotread { fl = fl | RAF_SLOTREAD; }
    r.alt0 = TcRootAlt { root: root, from: from, flags: fl };
    r.len = 1;
    r.unknown = false;
}

fn tc_roots_single(root: u32, exact: bool) -> TcRoots {
    var r = TcRoots {};
    tc_roots_set(r, root, exact, NO_ID, false);
    return r;
}

fn tc_roots_from_buf(buf: const TcRootAlt[:], unknown: bool) -> TcRoots {
    let n = buf.len;
    if n == 0 { return TcRoots { unknown: unknown }; }
    var out = TcRoots { alt0: buf[0], len: n as u16, unknown: unknown };
    if n >= 2 { out.alt1 = buf[1]; }
    if n > 2 {
        out.extra_off = g_tc_root_pool.len as u32;
        g_tc_root_pool.append(buf[2..n]);
    }
    return out;
}

fn tc_roots_add_alt(r: TcRoots&, a: TcRootAlt) -> bool {
    let n = r.len as i64;
    if n == 0 {
        r.alt0 = a;
        r.len = 1;
        return true;
    }
    if r.alt0.root == a.root {
        let old_fl = r.alt0.flags;
        let old_from = r.alt0.from;
        r.alt0.flags = r.alt0.flags & a.flags;
        if r.alt0.from != a.from { r.alt0.from = NO_ID; }
        return r.alt0.flags != old_fl || r.alt0.from != old_from;
    }
    if n == 1 {
        r.alt1 = a;
        r.len = 2;
        return true;
    }
    if r.alt1.root == a.root {
        let old_fl = r.alt1.flags;
        let old_from = r.alt1.from;
        r.alt1.flags = r.alt1.flags & a.flags;
        if r.alt1.from != a.from { r.alt1.from = NO_ID; }
        return r.alt1.flags != old_fl || r.alt1.from != old_from;
    }
    let ext_n = n - 2;
    let base = r.extra_off as i64;
    var k: i64 = 0;
    while k < ext_n {
        var b = g_tc_root_pool[base + k];
        if b.root == a.root {
            let old_fl = b.flags;
            let old_from = b.from;
            b.flags = b.flags & a.flags;
            if b.from != a.from { b.from = NO_ID; }
            if b.flags != old_fl || b.from != old_from {
                g_tc_root_pool[base + k] = b;
                return true;
            }
            return false;
        }
        k += 1;
    }
    // Spill/grow in g_tc_root_pool. When r's extras sit at the pool tail, append
    // in O(1) without copying (earlier copies of r have smaller len so never read
    // past their own end).
    if ext_n > 0 && base + ext_n == g_tc_root_pool.len {
        g_tc_root_pool.push(a);
        r.len = (n + 1) as u16;
        return true;
    }
    let new_off = g_tc_root_pool.len as u32;
    var j: i64 = 0;
    while j < ext_n {
        g_tc_root_pool.push(g_tc_root_pool[base + j]);
        j += 1;
    }
    g_tc_root_pool.push(a);
    r.extra_off = new_off;
    r.len = (n + 1) as u16;
    return true;
}

fn tc_roots_add(r: TcRoots&, o: TcRoots) -> bool {
    var changed = !r.unknown && o.unknown;
    r.unknown = r.unknown || o.unknown;
    let on = o.len as i64;
    if on == 0 { return changed; }
    let rn = r.len as i64;
    // Fast O(|r| + |o|) merge for large root sets via epoch-stamped VarId position table
    if rn >= 6 && on >= 2 {
        g_tc_ra_epoch += 1;
        if g_tc_ra_epoch == 0 {
            var z: i64 = 0;
            while z < g_tc_ra_ep.len { g_tc_ra_ep[z] = 0; z += 1; }
            g_tc_ra_epoch = 1;
        }
        while g_tc_ra_ep.len < g_tc_vars.len {
            g_tc_ra_ep.push(0);
            g_tc_ra_pos.push(0);
        }
        var static_pos: i32 = -1;
        var ri:         i64 = 0;
        while ri < rn {
            let rv = tc_roots_get(r, ri).root;
            if rv == ROOT_STATIC { static_pos = ri as i32; }
            else if rv < g_tc_ra_ep.len {
                g_tc_ra_ep[rv as i64] = g_tc_ra_epoch;
                g_tc_ra_pos[rv as i64] = ri as i32;
            }
            ri += 1;
        }
        g_tc_ra_add_buf.clear();
        var oi: i64 = 0;
        while oi < on {
            let a = tc_roots_get(o, oi);
            var pos: i32 = -1;
            if a.root == ROOT_STATIC { pos = static_pos; }
            else if a.root < g_tc_ra_ep.len && g_tc_ra_ep[a.root as i64] == g_tc_ra_epoch {
                pos = g_tc_ra_pos[a.root as i64];
            }
            if pos >= 0 {
                var b = tc_roots_get(r, pos);
                let old_fl = b.flags;
                let old_from = b.from;
                b.flags = b.flags & a.flags;
                if b.from != a.from { b.from = NO_ID; }
                if b.flags != old_fl || b.from != old_from {
                    tc_roots_set_at(r, pos, b);
                    changed = true;
                }
            } else {
                let new_idx = (rn + g_tc_ra_add_buf.len) as i32;
                if a.root == ROOT_STATIC { static_pos = new_idx; }
                else if a.root < g_tc_ra_ep.len {
                    g_tc_ra_ep[a.root as i64] = g_tc_ra_epoch;
                    g_tc_ra_pos[a.root as i64] = new_idx;
                }
                g_tc_ra_add_buf.push(a);
                changed = true;
            }
            oi += 1;
        }
        if g_tc_ra_add_buf.len > 0 {
            let ext_n = rn - 2;
            let base = r.extra_off as i64;
            if !(ext_n > 0 && base + ext_n == g_tc_root_pool.len) {
                let new_off = g_tc_root_pool.len as u32;
                var j: i64 = 0;
                while j < ext_n {
                    g_tc_root_pool.push(g_tc_root_pool[base + j]);
                    j += 1;
                }
                r.extra_off = new_off;
            }
            g_tc_root_pool.append(g_tc_ra_add_buf[..]);
            r.len = (rn + g_tc_ra_add_buf.len) as u16;
        }
        return changed;
    }
    var i: i64 = 0;
    while i < on {
        if tc_roots_add_alt(r, tc_roots_get(o, i)) { changed = true; }
        i += 1;
    }
    return changed;
}

fn tc_merge_prov(a: TcProv, b: TcProv) -> TcProv {
    var out = a;
    let _ = tc_roots_add(out.roots, b.roots);
    let w = (a.flags & b.flags) & PRVF_WRITABLE;
    let bv = (a.flags | b.flags) & (PRVF_BYTEVIEW | PRVF_FRESHVIEW);
    out.flags = w | bv;
    if out.ru_mode != b.ru_mode { out.ru_mode = RU_NONE; }
    return out;
}

fn tc_roots_weaken(r: TcRoots&) {
    let n = r.len as i64;
    let keep: u8 = RAF_SLOTREAD;
    var i: i64 = 0;
    while i < n {
        var a = tc_roots_get(r, i);
        a.flags = a.flags & keep;
        tc_roots_set_at(r, i, a);
        i += 1;
    }
}

fn tc_roots_clear_reads(r: TcRoots&) {
    let n = r.len as i64;
    let keep: u8 = RAF_EXACT | RAF_PROJECTED;
    var i: i64 = 0;
    while i < n {
        var a = tc_roots_get(r, i);
        a.flags = a.flags & keep;
        tc_roots_set_at(r, i, a);
        i += 1;
    }
}

fn tc_roots_exact(r: TcRoots) -> bool {
    return r.len == 1 && (r.alt0.flags & RAF_EXACT) != 0;
}

fn tc_roots_only_static(r: TcRoots) -> bool {
    let n = r.len as i64;
    var i: i64 = 0;
    while i < n {
        let a = tc_roots_get(r, i);
        if a.root != ROOT_STATIC || (a.flags & RAF_EXACT) == 0 { return false; }
        i += 1;
    }
    return true;
}

fn tc_roots_has(r: TcRoots, root: u32) -> bool {
    let n = r.len as i64;
    var i: i64 = 0;
    while i < n {
        if tc_roots_get(r, i).root == root { return true; }
        i += 1;
    }
    return false;
}

fn tc_roots_root(r: TcRoots) -> u32 {
    let n = r.len as i64;
    if n == 0 { return ROOT_STATIC; }
    var best = r.alt0.root;
    var best_d = tc_root_depth(best);
    var i: i64 = 1;
    while i < n {
        let a = tc_roots_get(r, i).root;
        let ad = tc_root_depth(a);
        if ad > best_d || (a != ROOT_STATIC && best == ROOT_STATIC) {
            best = a;
            best_d = ad;
        }
        i += 1;
    }
    return best;
}

fn tc_roots_from(r: TcRoots) -> u32 {
    let n = r.len as i64;
    var best = NO_ID;
    var best_d: i32 = -1;
    var i:      i64 = 0;
    while i < n {
        let a = tc_roots_get(r, i);
        if a.from != NO_ID {
            let ad = tc_root_depth(a.root);
            if best == NO_ID || ad > best_d {
                best = a.from;
                best_d = ad;
            }
        }
        i += 1;
    }
    return best;
}

fn tc_roots_same(a: TcRoots, b: TcRoots, how: u8) -> bool {
    if a.len != b.len { return false; }
    if how != RCMP_GLOBAL_REACH && a.unknown != b.unknown { return false; }
    let n = a.len as i64;
    var i: i64 = 0;
    while i < n {
        let x = tc_roots_get(a, i);
        let xf = if how == RCMP_CYCLE { NO_ID } else { x.from };
        let xfl = if how == RCMP_GLOBAL_REACH { x.flags & RAF_EXACT } else { x.flags };
        var found = false;
        var j: i64 = 0;
        while j < n {
            let y = tc_roots_get(b, j);
            let yf = if how == RCMP_CYCLE { NO_ID } else { y.from };
            let yfl = if how == RCMP_GLOBAL_REACH { y.flags & RAF_EXACT } else { y.flags };
            if x.root == y.root && xf == yf && xfl == yfl {
                found = true;
                break;
            }
            j += 1;
        }
        if !found { return false; }
        i += 1;
    }
    return true;
}

fn tc_prov_same(a: TcProv, b: TcProv) -> bool {
    return a.flags == b.flags && a.ru_mode == b.ru_mode &&
           tc_roots_same(a.roots, b.roots, RCMP_ALL);
}

// ============================================================================
// O(1) Open-Addressing Symbol Tables & Pair Cache
// ============================================================================

fn tc_hash_ns_name(ns: const u8[:], name: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    var i: i64 = 0;
    while i < ns.len {
        h = (h ^ ns[i]) * 1099511628211;
        i += 1;
    }
    h = (h ^ 0xFF) * 1099511628211;
    i = 0;
    while i < name.len {
        h = (h ^ name[i]) * 1099511628211;
        i += 1;
    }
    if h == 0 { h = 1; }
    return h;
}

fn tc_sym_probe(tbl: const TcSymSlot[:], ns: const u8[:], name: const u8[:], h: u64) -> i64 {
    let mask = (tbl.len - 1) as u64;
    var idx = (h & mask) as i64;
    while true {
        let sl = tbl[idx];
        if sl.hash == 0 { return idx; }
        if sl.hash == h && ast_span_eq_str(sl.name, name) && ast_span_eq_str(sl.ns, ns) {
            return idx;
        }
        idx = (((idx + 1) as u64) & mask) as i64;
    }
    return 0;
}

fn tc_build_symbol_tables() {
    // 1. Top-level function overload table
    let nfns = g_ast_fns.len;
    g_tc_fn_next.clear();
    var i: i64 = 0;
    while i < nfns { g_tc_fn_next.push(NO_ID); i += 1; }
    var fcap: i64 = 64;
    while fcap < nfns * 2 + 16 { fcap = fcap * 2; }
    g_tc_fn_tbl.clear();
    i = 0;
    while i < fcap { g_tc_fn_tbl.push(TcSymSlot {}); i += 1; }

    // Register non-nested functions (preserve declaration order by appending via tail?
    // Or walk in reverse so intrusive head list is in exact declaration order!).
    i = nfns - 1;
    while i >= 0 {
        let f = g_ast_fns[i];
        if (f.flags & FNF_NESTED) == 0 && (f.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) == 0 {
            let h = tc_hash_ns_name(ast_str(f.ns), ast_str(f.name));
            let slot = tc_sym_probe(g_tc_fn_tbl[..], ast_str(f.ns), ast_str(f.name), h);
            if g_tc_fn_tbl[slot].hash == 0 {
                g_tc_fn_tbl[slot] = TcSymSlot { hash: h, ns: f.ns, name: f.name, id: i as u32 };
            } else {
                g_tc_fn_next[i] = g_tc_fn_tbl[slot].id;
                g_tc_fn_tbl[slot].id = i as u32;
            }
        }
        i -= 1;
    }

    // 2. Global variable table (using topdecls NK_VARDECL with NF_FLAG3)
    var nglob: i64 = 0;
    i = 0;
    while i < g_ast_topdecls.len {
        let n = g_ast_nodes[g_ast_topdecls[i] as i64];
        if n.kind == NK_VARDECL && (n.flags & NF_FLAG3) != 0 { nglob += 1; }
        i += 1;
    }
    var gcap: i64 = 32;
    while gcap < nglob * 2 + 16 { gcap = gcap * 2; }
    g_tc_glob_tbl.clear();
    g_tc_glob_vids.clear();
    i = 0;
    while i < gcap { g_tc_glob_tbl.push(TcSymSlot {}); i += 1; }

    var gidx: i32 = 0;
    i = 0;
    while i < g_ast_topdecls.len {
        let nid = g_ast_topdecls[i];
        let n = g_ast_nodes[nid as i64];
        if n.kind == NK_VARDECL && (n.flags & NF_FLAG3) != 0 {
            let vd = g_ast_vardecls[n.b as i64];
            if vd.names_len > 0 {
                let nm = g_ast_spans[vd.names_off as i64];
                let vid = g_tc_vars.len as u32;
                var vflags: u32 = VF_ISGLOBAL;
                if (n.flags & NF_FLAG1) != 0 { vflags = vflags | VF_ISVAR; }
                g_tc_vars.push(TcVar {
                    name:       nm,
                    fileidx:    n.fileidx,
                    line:       n.line,
                    col:        n.col,
                    flags:      vflags,
                    ru_mode:    n.op,
                    global_idx: gidx,
                    depth:      0,
                });
                g_tc_glob_vids.push(vid);
                if nid >= g_tc_nsym.len { tc_ensure_node_tables(); }
                g_tc_nsym[nid as i64] = vid;
                let h = tc_hash_ns_name(ast_str(n.ns), ast_str(nm));
                let slot = tc_sym_probe(g_tc_glob_tbl[..], ast_str(n.ns), ast_str(nm), h);
                if g_tc_glob_tbl[slot].hash == 0 {
                    g_tc_glob_tbl[slot] = TcSymSlot { hash: h, ns: n.ns, name: nm, id: nid };
                }
                gidx += 1;
            }
        }
        i += 1;
    }

    // 2b. Enum table for unit variant resolution (`Enum.Variant`)
    let nenums = g_ast_enums.len;
    var ecap: i64 = 32;
    while ecap < nenums * 2 + 16 { ecap = ecap * 2; }
    g_tc_enum_tbl.clear();
    i = 0;
    while i < ecap { g_tc_enum_tbl.push(TcSymSlot {}); i += 1; }
    i = 0;
    while i < nenums {
        let en = g_ast_enums[i];
        let h = tc_hash_ns_name(ast_str(en.ns), ast_str(en.name));
        let slot = tc_sym_probe(g_tc_enum_tbl[..], ast_str(en.ns), ast_str(en.name), h);
        if g_tc_enum_tbl[slot].hash == 0 {
            g_tc_enum_tbl[slot] = TcSymSlot { hash: h, ns: en.ns, name: en.name, id: i as u32 };
        }
        i += 1;
    }

    // 3. Pair cache table (initial 4096 slots to avoid early rehashes)
    g_tc_pair_tbl.clear();
    g_tc_pair_cnt = 0;
    i = 0;
    while i < 4096 { g_tc_pair_tbl.push(TcPairSlot {}); i += 1; }
}

// Splits `name` against `usens`: returns (leaf, ns, qualified).
fn tc_split_name(name: const u8[:], usens: const u8[:]) -> const u8[:], const u8[:], bool {
    let pos = sh_find_sub(name, 0, "::");
    if pos < 0 { return name, usens, false; }
    return name[(pos + 2)..name.len], name[0..pos], true;
}

// Looks up a global VarDecl NodeId in O(1), with global fallback when unqualified.
fn tc_lookup_global(name: const u8[:], usens: const u8[:]) -> u32 {
    if g_tc_glob_tbl.len == 0 { return NO_ID; }
    let leaf, ns, qual = tc_split_name(name, usens);
    let h = tc_hash_ns_name(ns, leaf);
    let sl = tc_sym_probe(g_tc_glob_tbl[..], ns, leaf, h);
    if g_tc_glob_tbl[sl].hash != 0 { return g_tc_glob_tbl[sl].id; }
    if !qual && ns.len > 0 {
        let h2 = tc_hash_ns_name("", leaf);
        let sl2 = tc_sym_probe(g_tc_glob_tbl[..], "", leaf, h2);
        if g_tc_glob_tbl[sl2].hash != 0 { return g_tc_glob_tbl[sl2].id; }
    }
    return NO_ID;
}

fn tc_lookup_fn_head_exact(name: const u8[:], ns: const u8[:]) -> u32 {
    if g_tc_fn_tbl.len == 0 { return NO_ID; }
    let h = tc_hash_ns_name(ns, name);
    let sl = tc_sym_probe(g_tc_fn_tbl[..], ns, name, h);
    if g_tc_fn_tbl[sl].hash != 0 { return g_tc_fn_tbl[sl].id; }
    return NO_ID;
}

// Looks up top-level function overload chain head in O(1).
fn tc_lookup_fn_head(name: const u8[:], usens: const u8[:]) -> u32 {
    if g_tc_fn_tbl.len == 0 { return NO_ID; }
    let leaf, ns, qual = tc_split_name(name, usens);
    let h = tc_hash_ns_name(ns, leaf);
    let sl = tc_sym_probe(g_tc_fn_tbl[..], ns, leaf, h);
    if g_tc_fn_tbl[sl].hash != 0 { return g_tc_fn_tbl[sl].id; }
    if !qual && ns.len > 0 {
        let h2 = tc_hash_ns_name("", leaf);
        let sl2 = tc_sym_probe(g_tc_fn_tbl[..], "", leaf, h2);
        if g_tc_fn_tbl[sl2].hash != 0 { return g_tc_fn_tbl[sl2].id; }
    }
    return NO_ID;
}

// Looks up an enum declaration id in O(1).
fn tc_lookup_enum(name: const u8[:], usens: const u8[:]) -> u32 {
    if g_tc_enum_tbl.len == 0 { return NO_ID; }
    let leaf, ns, qual = tc_split_name(name, usens);
    let h = tc_hash_ns_name(ns, leaf);
    let sl = tc_sym_probe(g_tc_enum_tbl[..], ns, leaf, h);
    if g_tc_enum_tbl[sl].hash != 0 { return g_tc_enum_tbl[sl].id; }
    if !qual && ns.len > 0 {
        let h2 = tc_hash_ns_name("", leaf);
        let sl2 = tc_sym_probe(g_tc_enum_tbl[..], "", leaf, h2);
        if g_tc_enum_tbl[sl2].hash != 0 { return g_tc_enum_tbl[sl2].id; }
    }
    return NO_ID;
}

fn tc_pair_key(tag: u64, t1: u32, t2: u32) -> u64 {
    return (tag << 60) | (((t1 as u64) + 1) << 30) | ((t2 as u64) + 1);
}

fn tc_pair_hash(k: u64) -> u64 {
    var x = k;
    x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9;
    x = (x ^ (x >> 27)) * 0x94D049BB133111EB;
    return x ^ (x >> 31);
}

fn tc_pair_get(key: u64) -> i8 {
    if g_tc_pair_tbl.len == 0 { return -1; }
    let mask = (g_tc_pair_tbl.len - 1) as u64;
    var idx = (tc_pair_hash(key) & mask) as i64;
    while true {
        let k = g_tc_pair_tbl[idx].key;
        if k == 0 { return -1; }
        if k == key { return g_tc_pair_tbl[idx].val as i8; }
        idx = (((idx + 1) as u64) & mask) as i64;
    }
    return -1;
}

fn tc_pair_put(key: u64, val: bool) {
    if g_tc_pair_cnt * 2 >= g_tc_pair_tbl.len {
        let old_n = g_tc_pair_tbl.len;
        let new_n = if old_n == 0 { 256 } else { old_n * 2 };
        var ntbl: TcPairSlot[>..<] = [];
        var i:    i64              = 0;
        while i < new_n { ntbl.push(TcPairSlot {}); i += 1; }
        let nmask = (new_n - 1) as u64;
        i = 0;
        while i < old_n {
            let sl = g_tc_pair_tbl[i];
            if sl.key != 0 {
                var idx = (tc_pair_hash(sl.key) & nmask) as i64;
                while ntbl[idx].key != 0 { idx = (((idx + 1) as u64) & nmask) as i64; }
                ntbl[idx] = sl;
            }
            i += 1;
        }
        g_tc_pair_tbl.clear();
        g_tc_pair_tbl.append(ntbl[..]);
    }
    let mask = (g_tc_pair_tbl.len - 1) as u64;
    var idx = (tc_pair_hash(key) & mask) as i64;
    while true {
        let k = g_tc_pair_tbl[idx].key;
        if k == 0 {
            g_tc_pair_tbl[idx] = TcPairSlot { key: key, val: if val { 1 } else { 0 } };
            g_tc_pair_cnt += 1;
            return;
        }
        if k == key {
            g_tc_pair_tbl[idx].val = if val { 1 } else { 0 };
            return;
        }
        idx = (((idx + 1) as u64) & mask) as i64;
    }
}

// Release typechecker-only scratch tables that are never read by opt/bce/codegen.
fn tc_release_scratch() {
    g_tc_pair_tbl.clear();
    g_tc_pair_cnt = 0;
    g_tc_root_pool.clear();
    g_tc_grows.clear();
    g_tc_grow_bkt.clear();
    g_tc_grow_hnext.clear();
    g_tc_grow_spec.clear();
    g_tc_shrinks.clear();
    g_tc_shrink_bkt.clear();
    g_tc_shrink_hnext.clear();
    g_tc_shrink_spec.clear();
    g_tc_esccont.clear();
    g_tc_hpr_cache.clear();
    g_tc_ra_ep.clear();
    g_tc_ra_pos.clear();
    g_tc_ra_add_buf.clear();
    g_tc_scratch_text.clear();
    g_tc_class_uses.clear();
    g_tc_growlog.clear();
    g_tc_kills.clear();
    g_tc_lshrinks.clear();
    g_tc_sorders.clear();
    g_tc_okills.clear();
    g_tc_gshrinks.clear();
    g_tc_flow_locs.clear();
    g_tc_flow_glbs.clear();
    g_tc_flow_kills.clear();
    g_tc_lvar_prev.clear();
    g_tc_lvar_bkt.clear();
    g_tc_rcand_keys.clear();
    g_tc_rcand_vals.clear();
    g_tc_rcand_cnt = 0;
    g_tc_glob_static.clear();
    g_tc_glob_dyn.clear();
    g_tc_roots_tmp_buf.clear();
    g_tc_rarg_vias.clear();
}
