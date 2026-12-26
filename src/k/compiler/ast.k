// Pure-K self-hosted compiler frontend — flat data-oriented Arena AST.
//
// Performance & K-idiomatic design:
// - Compact fixed-size `AstNode` (48 B) and `AstType` (48 B) indexed by `u32`.
// - All child/member lists live contiguously in flat typed pools via (off, len).
// - Zero heap pointer chasing, zero vtables, O(1) `AstMark` rollback.
// - Dedicated global scratch stacks (`g_tmp_*`) satisfy K §7.8 recursion safety
//   with zero per-call resizable allocations.

import strutil;
import .token;

const NO_ID: u32 = 0xFFFFFFFF;

// Storage kinds (matching src/ast.h IntStorage / FltStorage)
const IS_NONE:     i8 = -1;
const IS_I8:       i8 = 0;
const IS_I16:      i8 = 1;
const IS_I32:      i8 = 2;
const IS_I64:      i8 = 3;
const IS_U8:       i8 = 4;
const IS_U16:      i8 = 5;
const IS_U32:      i8 = 6;
const IS_U64:      i8 = 7;
const IS_VARINT:   i8 = 8;
const IS_MATH_INT: i8 = 9;  // Unbounded mathematical integer `int` (spec/proof/ghost only)
const IS_MATH_NAT: i8 = 10; // Unbounded mathematical natural `nat` (>= 0, spec/proof/ghost only)

const FS_F32: i8 = 0;
const FS_F64: i8 = 1;

// Type kinds
const TY_INT:        u8 = 0;
const TY_FLT:        u8 = 1;
const TY_BOOL:       u8 = 2;
const TY_VOID:       u8 = 3;
const TY_SLICE:      u8 = 4;
const TY_ARRAY:      u8 = 5;
const TY_REF:        u8 = 6;
const TY_STRUCT:     u8 = 7;
const TY_ENUM:       u8 = 8;
const TY_VARIANT:    u8 = 9;
const TY_UNRESOLVED: u8 = 10;
const TY_GENERIC:    u8 = 11;
const TY_FN:         u8 = 12;
const TY_TASK:       u8 = 13;
const TY_CALLABLE:   u8 = 14;
const TY_SPEC_SEQ:   u8 = 15; // Mathematical sequence `Seq` / `Seq<T>` (spec/proof/ghost only)
const TY_SPEC_MAP:   u8 = 16; // Mathematical map `Map` / `Map<K, V>` (spec/proof/ghost only)

// Array kinds
const AK_FIXED:      u8 = 0;
const AK_VAR:        u8 = 1;
const AK_LIMITED:    u8 = 2;
const AK_GROW:       u8 = 3;
const AK_GROWSHRINK: u8 = 4;

// Type flags
const TYF_CONST:           u8 = 1;
const TYF_OWNS:            u8 = 2;
const TYF_VARMODE:         u8 = 4;
const TYF_OPTIONAL:        u8 = 8;
const TYF_FN_HAS_SIG:      u8 = 16;
const TYF_IX_UPTO:         u8 = 32;
const TYF_HAS_IX:          u8 = 64;
const TYF_CALLABLE_INLINE: u8 = 128;

// Extended type flags (flags2)
const TYF2_ALIAS_USE: u16 = 1;
const TYF2_EXP_BIND:  u16 = 2;

// Decorator targets
const DT_NONE:     u8 = 0;
const DT_FN:       u8 = 1;
const DT_ASYNC_FN: u8 = 2;
const DT_STRUCT:   u8 = 3;
const DT_ENUM:     u8 = 4;
const DT_FIELD:    u8 = 5;

// Expansion sources & const queries
const ES_FIELDS:    u8 = 0;
const ES_TYPES:     u8 = 1;
const ES_CONSTANTS: u8 = 2;
const ES_VARIANTS:  u8 = 3;
const ES_DECORATED: u8 = 4;

const Q_HAS_DEFAULT: u8 = 0;
const Q_SAME:        u8 = 1;

const RU_NONE:   u8 = 0;
const RU_SLOTS:  u8 = 1;
const RU_SLICES: u8 = 2;

// Node kinds (matching src/ast.h NodeKind)
const NK_INTLIT:        u8 = 0;
const NK_FLTLIT:        u8 = 1;
const NK_BOOLLIT:       u8 = 2;
const NK_STRLIT:        u8 = 3;
const NK_IDENT:         u8 = 4;
const NK_ARRAYLIT:      u8 = 5;
const NK_STRUCTLIT:     u8 = 6;
const NK_UNARY:         u8 = 7;
const NK_BINARY:        u8 = 8;
const NK_DOT:           u8 = 9;
const NK_CALL:          u8 = 10;
const NK_INDEX:         u8 = 11;
const NK_SLICEEXPR:     u8 = 12;
const NK_ASCAST:        u8 = 13;
const NK_NULLLIT:       u8 = 14;
const NK_SELFREF:       u8 = 15;
const NK_RANGEEXPR:     u8 = 16;
const NK_BLOCK:         u8 = 17;
const NK_IFEXPR:        u8 = 18;
const NK_MATCHEXPR:     u8 = 19;
const NK_EARLYBLOCK:    u8 = 20;
const NK_WHILE:         u8 = 21;
const NK_LOOPEXPR:      u8 = 22;
const NK_FORLOOP:       u8 = 23;
const NK_CONSTFOR:      u8 = 24;
const NK_CONSTIF:       u8 = 25;
const NK_CONSTQUERY:    u8 = 26;
const NK_RETURN:        u8 = 27; // NF_FLAG1 = error-path return (fail / ? -> fires errdefer)
const NK_BREAK:         u8 = 28;
const NK_CONTINUE:      u8 = 29;
const NK_DEFER:         u8 = 30;
const NK_FUNVAL:        u8 = 31;
const NK_VARDECL:       u8 = 32;
const NK_ASSIGN:        u8 = 33;
const NK_INCDEC:        u8 = 34;
const NK_INLINEBLOCK:   u8 = 35;
const NK_FNDECL:        u8 = 36;
const NK_STRUCTDECL:    u8 = 37;
const NK_ENUMDECL:      u8 = 38;
const NK_ALIASDECL:     u8 = 39;
const NK_QUANT:         u8 = 40;
const NK_PROVE_BY:      u8 = 41; // `prove(cond) by { ... }` (flags=0), `by(compute)` (NF_FLAG0), `by(bit_vector)` (NF_FLAG1)
const NK_REVEAL:        u8 = 42; // `reveal(fn_path);` local opaque spec fn reveal
const NK_BROADCAST_USE: u8 = 43; // `broadcast use lemma_path;` ambient lemma activation
const NK_TRY_PROP:      u8 = 44; // `expr?` checked error / optional propagation
const NK_FAIL:          u8 = 45; // `fail expr;` typed error return inside `fails { ... }`
const NK_CATCH:         u8 = 46; // `expr catch [|e|] body` inline error handler
const NK_PROVIDE:       u8 = 47; // `provide { Cap = expr, ... } { body }` static capability scope

// Node flags (per-kind bit meanings)
const NF_FLAG0: u16 = 1;  // IntLit.uns, BoolLit.val, StrLit.multiline, AsCast.unchecked, Dot.optchain,
// Slice.lo_from_end, For.byref, VarDecl.byref, Defer.erronly, StructLit.defaultall,
// ConstFor/If.armfrags, FunVal.explicit_params, Call.await_yield
const NF_FLAG1: u16 = 2;  // Dot.incomplete, Slice.hi_from_end, VarDecl.isvar, ConstFor.has_deco_ns, Call.await_child
const NF_FLAG2: u16 = 4;  // VarDecl.isconst, Call.await_marker
const NF_FLAG3: u16 = 8;  // VarDecl.isglobal, Call.has_async_blk
const NF_FLAG4: u16 = 16; // VarDecl.results
const NF_FLAG5: u16 = 32; // VarDecl.using_anon
const NF_FLAG6: u16 = 64; // ForLoop.is_par, VarDecl.is_ghost, Block.is_ghost

// Function flags
const FNF_HAS_RETS:    u32 = 1;
const FNF_REC:         u32 = 2;
const FNF_PURE:        u32 = 4;
const FNF_INLINE:      u32 = 8;
const FNF_SIMD:        u32 = 16;
const FNF_DEPRECATED:  u32 = 32;
const FNF_CHECKFREE:   u32 = 64;
const FNF_THREAD:      u32 = 128;
const FNF_EXTERN:      u32 = 256;
const FNF_EXPORT:      u32 = 512;
const FNF_NESTED:      u32 = 1024;
const FNF_ASYNC:       u32 = 2048;
const FNF_ASYNC_MAIN:  u32 = 4096;
const FNF_SYNTH_MAIN:  u32 = 8192;
const FNF_BROKEN:      u32 = 16384;
const FNF_BROKEN_SIG:  u32 = 32768;
const FNF_INHERIT_CF:  u32 = 65536; // Nested fn inherited checkfree from outer
const FNF_ABORTFREE:   u32 = 131072;
const FNF_INHERIT_AF:  u32 = 262144; // Nested fn or default-mode fn inherited abortfree
const FNF_MAY_ABORT:   u32 = 524288; // Explicit opt-out from module default abortfree/checkfree
const FNF_TOTAL:       u32 = 1048576; // Terminating + abortfree + checkfree
const FNF_INHERIT_TOT: u32 = 2097152; // Nested fn or default-mode fn inherited total
const FNF_SPEC:        u32 = 4194304; // Mathematical specification oracle (erased from runtime codegen)
const FNF_NOWRAP:      u32 = 8388608; // Integer arithmetic overflow-free (proved statically)

// Secondary function flags (flags2)
const FNF2_TASK_JOIN:      u32 = 1;
const FNF2_TASK_FOREIGN:   u32 = 2;
const FNF2_TASK_ERASED:    u32 = 4;
const FNF2_TASK_STAGE:     u32 = 8;
const FNF2_TASK_FLOW:      u32 = 16;
const FNF2_READS_ALL_TOPS: u32 = 32;
const FNF2_TAKES_LOC:      u32 = 64;
const FNF2_EXTERN_PTR:     u32 = 128;
const FNF2_EXPORT_RAW:     u32 = 256;
const FNF2_PROOF:          u32 = 512;  // `proof fn` verified lemma (erased from runtime codegen)
const FNF2_OPAQUE:         u32 = 1024; // `opaque spec fn` (body hidden until `reveal(f)`)
const FNF2_BROADCAST:      u32 = 2048; // `broadcast proof fn` (ambiently instantiable via `broadcast use`)
const FNF2_HAS_NEEDS:      u32 = 4096; // Function declares explicit static capability set (`needs { ... }`)

// Static capability lattice bits (AstFn.caps_mask, NK_PROVIDE.flags)
const CAP_FS:      u32 = 1;
const CAP_NET:     u32 = 2;
const CAP_CLOCK:   u32 = 4;
const CAP_RAND:    u32 = 8;
const CAP_ENV:     u32 = 16;
const CAP_PROC:    u32 = 32;
const CAP_CONSOLE: u32 = 64;
const CAP_THREADS: u32 = 128;
const CAP_FFI:     u32 = 256;
const CAP_ASYNC:   u32 = 512;
const CAP_ALL:     u32 = 1023;

fn ast_cap_bit_of_name(name: const u8[:]) -> u32 {
    if sh_bytes_eq(name, "Fs") { return CAP_FS; }
    if sh_bytes_eq(name, "Net") { return CAP_NET; }
    if sh_bytes_eq(name, "Clock") { return CAP_CLOCK; }
    if sh_bytes_eq(name, "Rand") { return CAP_RAND; }
    if sh_bytes_eq(name, "Env") { return CAP_ENV; }
    if sh_bytes_eq(name, "Proc") { return CAP_PROC; }
    if sh_bytes_eq(name, "Console") { return CAP_CONSOLE; }
    if sh_bytes_eq(name, "Threads") { return CAP_THREADS; }
    if sh_bytes_eq(name, "Ffi") { return CAP_FFI; }
    if sh_bytes_eq(name, "Async") { return CAP_ASYNC; }
    return 0;
}

fn ast_append_caps_csv(out: u8[>..]&, mask: u32) {
    var first = true;
    if (mask & CAP_FS) != 0 { if !first { out.append(", "); } out.append("Fs"); first = false; }
    if (mask & CAP_NET) != 0 { if !first { out.append(", "); } out.append("Net"); first = false; }
    if (mask & CAP_CLOCK) != 0 { if !first { out.append(", "); } out.append("Clock"); first = false; }
    if (mask & CAP_RAND) != 0 { if !first { out.append(", "); } out.append("Rand"); first = false; }
    if (mask & CAP_ENV) != 0 { if !first { out.append(", "); } out.append("Env"); first = false; }
    if (mask & CAP_PROC) != 0 { if !first { out.append(", "); } out.append("Proc"); first = false; }
    if (mask & CAP_CONSOLE) != 0 { if !first { out.append(", "); } out.append("Console"); first = false; }
    if (mask & CAP_THREADS) != 0 { if !first { out.append(", "); } out.append("Threads"); first = false; }
    if (mask & CAP_FFI) != 0 { if !first { out.append(", "); } out.append("Ffi"); first = false; }
    if (mask & CAP_ASYNC) != 0 { if !first { out.append(", "); } out.append("Async"); first = false; }
}

fn ast_append_caps_json(out: u8[>..]&, mask: u32) {
    out.push('[');
    var first = true;
    if (mask & CAP_FS) != 0 { if !first { out.push(','); } out.append("\"Fs\""); first = false; }
    if (mask & CAP_NET) != 0 { if !first { out.push(','); } out.append("\"Net\""); first = false; }
    if (mask & CAP_CLOCK) != 0 { if !first { out.push(','); } out.append("\"Clock\""); first = false; }
    if (mask & CAP_RAND) != 0 { if !first { out.push(','); } out.append("\"Rand\""); first = false; }
    if (mask & CAP_ENV) != 0 { if !first { out.push(','); } out.append("\"Env\""); first = false; }
    if (mask & CAP_PROC) != 0 { if !first { out.push(','); } out.append("\"Proc\""); first = false; }
    if (mask & CAP_CONSOLE) != 0 { if !first { out.push(','); } out.append("\"Console\""); first = false; }
    if (mask & CAP_THREADS) != 0 { if !first { out.push(','); } out.append("\"Threads\""); first = false; }
    if (mask & CAP_FFI) != 0 { if !first { out.push(','); } out.append("\"Ffi\""); first = false; }
    if (mask & CAP_ASYNC) != 0 { if !first { out.push(','); } out.append("\"Async\""); first = false; }
    out.push(']');
}

// TaskAwait kinds (AstCallData.task_await)
const TAW_NONE:  u8 = 0;
const TAW_YIELD: u8 = 1;
const TAW_CHILD: u8 = 2;

struct AstSpan {
    off: u32 = 0,
    len: u32 = 0,
}

struct AstType {
    kind:        u8      = 0,
    flags:       u8      = 0,
    storage:     i8      = -1,
    akind:       u8      = 0,
    flags2:      u16     = 0,
    fileidx:     i16     = 0,
    line:        u32     = 0,
    col:         u32     = 0,
    sub:         u32     = NO_ID, // sub TypeId, or struct_id/enum_id for resolved TY_STRUCT/TY_ENUM
    size_expr:   u32     = NO_ID, // NodeId for A_FIXED / A_LIMITED / callable capacity
    detail_id:   u32     = NO_ID, // Identity of underlying type detail (shared across ConstOf/aliases)
    alias_id:    u32     = NO_ID, // Originating refined AstAlias id (if `type T = Base where P`)
    variant_idx: u32     = NO_ID, // Resolved variant index in enum for TY_VARIANT
    ebind:       i32     = 0,     // Expansion binding id (BindExpansionNames)
    name:        AstSpan = AstSpan {},
    ns:          AstSpan = AstSpan {},
    args_off:    u32     = 0,
    args_len:    u32     = 0,
    rets_off:    u32     = 0,
    rets_len:    u32     = 0,
}

struct AstNode {
    kind:     u8      = 0,
    op:       u8      = 0,
    flags:    u16     = 0,
    fileidx:  i32     = 0,
    ebind:    i32     = 0,
    line:     u32     = 0,
    col:      u32     = 0,
    end_line: u32     = 0,
    end_col:  u32     = 0,
    a:        u32     = NO_ID,
    b:        u32     = NO_ID,
    c:        u32     = NO_ID,
    text:     AstSpan = AstSpan {},
    ns:       AstSpan = AstSpan {},
}

struct AstGenericParam {
    name:  AstSpan = AstSpan {},
    line:  u32     = 0,
    col:   u32     = 0,
    bound: u32     = NO_ID, // TypeId
}

struct AstParam {
    name:        AstSpan = AstSpan {},
    line:        u32     = 0,
    col:         u32     = 0,
    type_id:     u32     = NO_ID,
    default_val: u32     = NO_ID, // NodeId
    is_var:      bool    = false,
    borrows:     bool    = false,
}

struct AstDecoApp {
    type_id:  u32 = NO_ID,
    line:     u32 = 0,
    col:      u32 = 0,
    args_off: u32 = 0,
    args_len: u32 = 0,
}

struct AstField {
    name:        AstSpan = AstSpan {},
    doc:         AstSpan = AstSpan {},
    line:        u32     = 0,
    col:         u32     = 0,
    type_id:     u32     = NO_ID,
    default_val: u32     = NO_ID,
    decos_off:   u32     = 0,
    decos_len:   u32     = 0,
    pad_size:    i64     = -1,
    is_const:    bool    = false,
    is_readonly: bool    = false,
    is_pad:      bool    = false,
}

struct AstFieldInit {
    name:           AstSpan = AstSpan {},
    val:            u32     = NO_ID, // NodeId
    ebind:          i32     = 0,
    accessor_owner: u32     = NO_ID, // TypeId
    from_default:   bool    = false,
}

struct AstPatItem {
    lo:            u32  = NO_ID, // NodeId
    hi:            u32  = NO_ID, // NodeId
    variant_owner: u32  = NO_ID, // TypeId
    dot:           bool = false,
    incl:          bool = false, // true for inclusive `lo..=hi` range pattern
}

struct AstMatchArm {
    is_wildcard:  bool    = false,
    byref:        bool    = false,
    generated:    bool    = false,
    is_slice_pat: bool    = false,
    has_rest:     bool    = false,
    items_off:    u32     = 0,
    items_len:    u32     = 0,
    binder:       AstSpan = AstSpan {},
    guard_expr:   u32     = NO_ID, // NodeId (`pat if guard => body`)
    body:         u32     = NO_ID, // NodeId
    expansion:    u32     = NO_ID, // NodeId (ConstFor / ConstIf)
}

struct AstConstIfBranch {
    cond:      u32 = NO_ID, // NodeId
    body:      u32 = NO_ID, // Block NodeId
    inits_off: u32 = 0,
    inits_len: u32 = 0,
    arms_off:  u32 = 0,
    arms_len:  u32 = 0,
}

// Rich node payload structs (referenced by AstNode.b)
struct AstCallData {
    tyargs_off:        u32  = 0,
    tyargs_len:        u32  = 0,
    args_off:          u32  = 0,
    args_len:          u32  = 0,
    argnames_off:      u32  = 0,
    argnames_len:      u32  = 0,
    trailing:          u32  = NO_ID, // FunVal NodeId
    async_block_fn:    u32  = NO_ID, // FnId
    task_stage:        u32  = NO_ID, // FnId
    task_await:        u8   = TAW_NONE,
    decorator_forward: bool = false,
    decorator_await:   bool = false,
}

struct AstVarDeclData {
    names_off:    u32     = 0,
    names_len:    u32     = 0,
    destruct_off: u32     = 0,
    destruct_len: u32     = 0,
    inits_off:    u32     = 0,
    inits_len:    u32     = 0,
    type_id:      u32     = NO_ID,
    doc:          AstSpan = AstSpan {},
}

struct AstForData {
    var_name: AstSpan = AstSpan {},
    idx_name: AstSpan = AstSpan {},
    var_type: u32     = NO_ID,
    idx_type: u32     = NO_ID,
    iter:     u32     = NO_ID,
    body:     u32     = NO_ID,
    invs_off: u32     = 0,
    invs_len: u32     = 0,
}

struct AstLoopInvRange {
    invs_off: u32 = 0,
    invs_len: u32 = 0,
}

struct AstStructLitData {
    type_id:          u32     = NO_ID,
    implicit_variant: AstSpan = AstSpan {},
    inits_off:        u32     = 0,
    inits_len:        u32     = 0,
    spread:           u32     = NO_ID,
}

struct AstConstForData {
    names_off:     u32     = 0,
    names_len:     u32     = 0,
    bindings_off:  u32     = 0,
    bindings_len:  u32     = 0,
    types_off:     u32     = 0,
    types_len:     u32     = 0,
    constants_off: u32     = 0,
    constants_len: u32     = 0,
    deco_ns:       AstSpan = AstSpan {},
    body:          u32     = NO_ID,
    inits_off:     u32     = 0,
    inits_len:     u32     = 0,
    arms_off:      u32     = 0,
    arms_len:      u32     = 0,
}

struct AstFunValData {
    params_off: u32 = 0,
    params_len: u32 = 0,
    body:       u32 = NO_ID,
}

struct AstContract {
    is_ensures: bool    = false,
    name:       AstSpan = AstSpan {},
    expr:       u32     = NO_ID, // NodeId
    fileidx:    i32     = 0,
    line:       u32     = 0,
    col:        u32     = 0,
}

// Symbol declarations
struct AstFn {
    name:               AstSpan = AstSpan {},
    ns:                 AstSpan = AstSpan {},
    qname:              AstSpan = AstSpan {},
    doc:                AstSpan = AstSpan {},
    cname:              AstSpan = AstSpan {},
    dylib:              AstSpan = AstSpan {},
    dep_msg:            AstSpan = AstSpan {},
    line:               u32     = 0,
    col:                u32     = 0,
    fn_kw_line:         u32     = 0,
    fn_kw_col:          u32     = 0,
    end_line:           u32     = 0,
    end_col:            u32     = 0,
    fileidx:            i32     = 0,
    flags:              u32     = 0,
    flags2:             u32     = 0,
    task_comb:          u8      = 0,
    generics_off:       u32     = 0,
    generics_len:       u32     = 0,
    params_off:         u32     = 0,
    params_len:         u32     = 0,
    rets_off:           u32     = 0,
    rets_len:           u32     = 0,
    async_rets_off:     u32     = 0,
    async_rets_len:     u32     = 0,
    decos_off:          u32     = 0,
    decos_len:          u32     = 0,
    contracts_off:      u32     = 0,
    contracts_len:      u32     = 0,
    decreases:          u32     = NO_ID, // Termination measure expr NodeId
    body:               u32     = NO_ID, // Block NodeId
    closure_body:       u32     = NO_ID,
    async_body:         u32     = NO_ID,
    outer_fn:           u32     = NO_ID,
    task_final_of:      u32     = NO_ID, // FnId
    task_cleanup:       u32     = NO_ID, // FnId
    deco_layer:         u32     = NO_ID, // StructId
    deco_next:          u32     = NO_ID, // FnId
    deco_original:      u32     = NO_ID, // FnId
    deco_result_source: u32     = NO_ID, // FnId
    deco_public:        u32     = NO_ID, // FnId
    deco_written:       u32     = NO_ID, // Block NodeId
    fails_off:          u32     = 0,     // Declared `fails { E1, ... }` types in g_ast_type_ids
    fails_len:          u32     = 0,
    fails_res_enum:     u32     = NO_ID, // Synthesized __k_res_<fn> EnumId
    fails_err_enum:     u32     = NO_ID, // Synthesized __k_err_<fn> EnumId (when fails_len >= 2)
    fails_ok_ty:        u32     = NO_ID, // Original Ok return TypeId (NO_ID for void)
    caps_mask:          u32     = 0,     // Declared static capability bitmask (`needs { ... }`)
    needs_rbrace_ln:    u32     = 0,     // 1-based line/col of `}` closing `needs { ... }`
    needs_rbrace_col:   u32     = 0,
    fails_rbrace_ln:    u32     = 0,     // 1-based line/col of `}` closing `fails { ... }`
    fails_rbrace_col:   u32     = 0,
}

struct AstStruct {
    name:            AstSpan = AstSpan {},
    ns:              AstSpan = AstSpan {},
    qname:           AstSpan = AstSpan {},
    doc:             AstSpan = AstSpan {},
    line:            u32     = 0,
    col:             u32     = 0,
    end_line:        u32     = 0,
    end_col:         u32     = 0,
    fileidx:         i32     = 0,
    is_root:         bool    = false,
    is_readonly:     bool    = false,
    broken:          bool    = false,
    is_unknown:      bool    = false,
    task_frame:      bool    = false,
    task_erased:     bool    = false,
    callable_inline: bool    = false,
    deco_target:     u8      = DT_NONE,
    callable_arity:  i32     = -1,
    closure_fn:      u32     = NO_ID,
    task_join:       u32     = NO_ID,   // FnId
    deco_sig:        u32     = NO_ID,   // TypeId
    deco_wrapper:    u32     = NO_ID,   // FnId
    generics_off:    u32     = 0,
    generics_len:    u32     = 0,
    fields_off:      u32     = 0,
    fields_len:      u32     = 0,
    invs_off:        u32     = 0,
    invs_len:        u32     = 0,
    decos_off:       u32     = 0,
    decos_len:       u32     = 0,
}

struct AstVariant {
    name:        AstSpan = AstSpan {},
    doc:         AstSpan = AstSpan {},
    line:        u32     = 0,
    col:         u32     = 0,
    fields_off:  u32     = 0,
    fields_len:  u32     = 0,
    has_payload: bool    = false,
}

struct AstEnum {
    name:           AstSpan = AstSpan {},
    ns:             AstSpan = AstSpan {},
    qname:          AstSpan = AstSpan {},
    doc:            AstSpan = AstSpan {},
    line:           u32     = 0,
    col:            u32     = 0,
    end_line:       u32     = 0,
    end_col:        u32     = 0,
    fileidx:        i32     = 0,
    broken:         bool    = false,
    generics_off:   u32     = 0,
    generics_len:   u32     = 0,
    vars_off:       u32     = 0,
    vars_len:       u32     = 0,
    decos_off:      u32     = 0,
    decos_len:      u32     = 0,
    is_fails_res:   bool    = false,
    fails_is_void:  bool    = false,
    fails_err_enum: u32     = NO_ID,
    fails_ok_ty:    u32     = NO_ID,
    fails_off:      u32     = 0,
    fails_len:      u32     = 0,
}

struct AstAlias {
    name:       AstSpan = AstSpan {},
    ns:         AstSpan = AstSpan {},
    qname:      AstSpan = AstSpan {},
    doc:        AstSpan = AstSpan {},
    line:       u32     = 0,
    col:        u32     = 0,
    end_line:   u32     = 0,
    end_col:    u32     = 0,
    fileidx:    i32     = 0,
    type_id:    u32     = NO_ID,
    where_expr: u32     = NO_ID, // Optional refinement predicate `where <expr>` (uses `self`)
}

struct AstImport {
    path:     AstSpan = AstSpan {},
    source:   AstSpan = AstSpan {},
    fileidx:  i32     = 0,
    line:     u32     = 0,
    col:      u32     = 0,
    end_line: u32     = 0,
    end_col:  u32     = 0,
    relative: bool    = false,
}

struct AstNsAlias {
    name:        AstSpan = AstSpan {},
    target:      AstSpan = AstSpan {},
    fileidx:     i32     = 0,
    target_line: u32     = 0,
    target_col:  u32     = 0,
}

struct AstNameEntry {
    ns:   AstSpan = AstSpan {},
    name: AstSpan = AstSpan {},
}

struct AstDiagRelated {
    msg:      AstSpan = AstSpan {},
    fileidx:  i32     = -1,
    line:     u32     = 0,
    col:      u32     = 0,
    end_line: u32     = 0,
    end_col:  u32     = 0,
}

struct AstDiagFix {
    title:       AstSpan = AstSpan {},
    replacement: AstSpan = AstSpan {},
    fileidx:     i32     = -1,
    line:        u32     = 0,
    col:         u32     = 0,
    end_line:    u32     = 0,
    end_col:     u32     = 0,
}

struct AstDiag {
    msg:      AstSpan = AstSpan {},
    fileidx:  i32     = 0,
    line:     u32     = 0,
    col:      u32     = 0,
    end_line: u32     = 0,
    end_col:  u32     = 0,
    is_warn:  bool    = false,
    rel_off:  u32     = 0,
    rel_len:  u32     = 0,
    fix_off:  u32     = 0,
    fix_len:  u32     = 0,
}

// Current source file index being parsed into the shared AST arenas.
var g_cur_fileidx: i32 = 0;

// Permanent flat arena pools
var g_ast_text:        u8[>..<]      = [];
var g_ast_types:       AstType[>..<] = [];
var g_ast_type_ids:    u32[>..<]     = [];
var g_ast_nodes:       AstNode[>..<] = [];
var g_ast_node_ids:    u32[>..<]     = [];
var g_ast_spans:       AstSpan[>..<] = [];
var g_ast_i64s:        i64[>..<]     = [];
var g_ast_f64s:        f64[>..<]     = [];
var g_ast_cf_bindings: i32[>..<]     = [];

var g_ast_calls:    AstCallData[>..<]      = [];
var g_ast_vardecls: AstVarDeclData[>..<]   = [];
var g_ast_fors:     AstForData[>..<]       = [];
var g_ast_slits:    AstStructLitData[>..<] = [];
var g_ast_cfs:      AstConstForData[>..<]  = [];
var g_ast_funvals:  AstFunValData[>..<]    = [];

var g_ast_gparams:   AstGenericParam[>..<]  = [];
var g_ast_params:    AstParam[>..<]         = [];
var g_ast_fields:    AstField[>..<]         = [];
var g_ast_inits:     AstFieldInit[>..<]     = [];
var g_ast_patitems:  AstPatItem[>..<]       = [];
var g_ast_arms:      AstMatchArm[>..<]      = [];
var g_ast_decos:     AstDecoApp[>..<]       = [];
var g_ast_cibr:      AstConstIfBranch[>..<] = [];
var g_ast_variants:  AstVariant[>..<]       = [];
var g_ast_contracts: AstContract[>..<]      = [];
var g_ast_loop_invs: AstLoopInvRange[>..<]  = [];

var g_ast_fns:        AstFn[>..<]          = [];
var g_ast_structs:    AstStruct[>..<]      = [];
var g_ast_enums:      AstEnum[>..<]        = [];
var g_ast_aliases:    AstAlias[>..<]       = [];
var g_ast_topdecls:   u32[>..<]            = [];
var g_ast_imports:    AstImport[>..<]      = [];
var g_ast_nsaliases:  AstNsAlias[>..<]     = [];
var g_ast_typenames:  AstNameEntry[>..<]   = [];
var g_ast_globnames:  AstNameEntry[>..<]   = [];
var g_ast_diags:      AstDiag[>..<]        = [];
var g_ast_diag_rels:  AstDiagRelated[>..<] = [];
var g_ast_diag_fixes: AstDiagFix[>..<]     = [];

fn ast_attach_last_diag_fix(title: const u8[:], fileidx: i32, line: u32, col: u32,
                            end_line: u32, end_col: u32, replacement: const u8[:]) {
    if g_ast_diags.len == 0 || line == 0 { return; }
    let didx = g_ast_diags.len - 1;
    let fidx = g_ast_diag_fixes.len as u32;
    g_ast_diag_fixes.push(AstDiagFix {
        title:       ast_text_add(title),
        replacement: ast_text_add(replacement),
        fileidx:     fileidx,
        line:        line,
        col:         col,
        end_line:    end_line,
        end_col:     end_col,
    });
    if g_ast_diags[didx].fix_len == 0 {
        g_ast_diags[didx].fix_off = fidx;
    }
    g_ast_diags[didx].fix_len = g_ast_diags[didx].fix_len + 1;
}
var g_ast_roles:         TokRoleRec[>..<] = [];
var g_ast_has_main:      bool             = false;
var g_ast_epoch:         u32              = 0;
var g_ast_has_ownership: bool             = false;

// Global scratch stacks for §7.8 zero-stack-allocation recursion.
var g_tmp_nodes:     u32[>..<]              = [];
var g_tmp_types:     u32[>..<]              = [];
var g_tmp_spans:     AstSpan[>..<]          = [];
var g_tmp_spans2:    AstSpan[>..<]          = [];
var g_tmp_gparams:   AstGenericParam[>..<]  = [];
var g_tmp_params:    AstParam[>..<]         = [];
var g_tmp_fields:    AstField[>..<]         = [];
var g_tmp_inits:     AstFieldInit[>..<]     = [];
var g_tmp_patitems:  AstPatItem[>..<]       = [];
var g_tmp_arms:      AstMatchArm[>..<]      = [];
var g_tmp_decos:     AstDecoApp[>..<]       = [];
var g_tmp_cibr:      AstConstIfBranch[>..<] = [];
var g_tmp_variants:  AstVariant[>..<]       = [];
var g_tmp_contracts: AstContract[>..<]      = [];

struct AstMark {
    types:     i64  = 0,
    nodes:     i64  = 0,
    fns:       i64  = 0,
    contracts: i64  = 0,
    loop_invs: i64  = 0,
    structs:   i64  = 0,
    enums:     i64  = 0,
    aliases:   i64  = 0,
    topdecls:  i64  = 0,
    imports:   i64  = 0,
    typenames: i64  = 0,
    globnames: i64  = 0,
    roles:     i64  = 0,
    has_main:  bool = false,
}

fn ast_reset() {
    g_ast_text.clear();
    g_ast_types.clear();
    g_ast_type_ids.clear();
    g_ast_nodes.clear();
    g_ast_node_ids.clear();
    g_ast_spans.clear();
    g_ast_i64s.clear();
    g_ast_f64s.clear();
    g_ast_cf_bindings.clear();
    g_cur_fileidx = 0;
    g_ast_calls.clear();
    g_ast_vardecls.clear();
    g_ast_fors.clear();
    g_ast_slits.clear();
    g_ast_cfs.clear();
    g_ast_funvals.clear();
    g_ast_gparams.clear();
    g_ast_params.clear();
    g_ast_fields.clear();
    g_ast_inits.clear();
    g_ast_patitems.clear();
    g_ast_arms.clear();
    g_ast_decos.clear();
    g_ast_cibr.clear();
    g_ast_variants.clear();
    g_ast_contracts.clear();
    g_ast_loop_invs.clear();
    g_ast_fns.clear();
    g_ast_structs.clear();
    g_ast_enums.clear();
    g_ast_aliases.clear();
    g_ast_topdecls.clear();
    g_ast_imports.clear();
    g_ast_nsaliases.clear();
    g_ast_typenames.clear();
    g_ast_globnames.clear();
    g_ast_diags.clear();
    g_ast_diag_rels.clear();
    g_ast_diag_fixes.clear();
    g_ast_roles.clear();
    g_ast_has_main = false;
    g_ast_has_ownership = false;
    g_ast_epoch += 1;

    g_tmp_nodes.clear();
    g_tmp_types.clear();
    g_tmp_spans.clear();
    g_tmp_spans2.clear();
    g_tmp_gparams.clear();
    g_tmp_params.clear();
    g_tmp_fields.clear();
    g_tmp_inits.clear();
    g_tmp_patitems.clear();
    g_tmp_arms.clear();
    g_tmp_decos.clear();
    g_tmp_cibr.clear();
    g_tmp_variants.clear();
    g_tmp_contracts.clear();
}

fn ast_mark() -> AstMark {
    return AstMark {
        types:     g_ast_types.len,
        nodes:     g_ast_nodes.len,
        fns:       g_ast_fns.len,
        contracts: g_ast_contracts.len,
        loop_invs: g_ast_loop_invs.len,
        structs:   g_ast_structs.len,
        enums:     g_ast_enums.len,
        aliases:   g_ast_aliases.len,
        topdecls:  g_ast_topdecls.len,
        imports:   g_ast_imports.len,
        typenames: g_ast_typenames.len,
        globnames: g_ast_globnames.len,
        roles:     g_ast_roles.len,
        has_main:  g_ast_has_main,
    };
}

fn ast_drop_since(m: AstMark) {
    if g_ast_types.len > m.types { g_ast_types.pop_n(g_ast_types.len - m.types); }
    if g_ast_nodes.len > m.nodes { g_ast_nodes.pop_n(g_ast_nodes.len - m.nodes); }
    if g_ast_fns.len > m.fns { g_ast_fns.pop_n(g_ast_fns.len - m.fns); }
    if g_ast_contracts.len > m.contracts { g_ast_contracts.pop_n(g_ast_contracts.len - m.contracts); }
    if g_ast_loop_invs.len > m.loop_invs { g_ast_loop_invs.pop_n(g_ast_loop_invs.len - m.loop_invs); }
    if g_ast_structs.len > m.structs { g_ast_structs.pop_n(g_ast_structs.len - m.structs); }
    if g_ast_enums.len > m.enums { g_ast_enums.pop_n(g_ast_enums.len - m.enums); }
    if g_ast_aliases.len > m.aliases { g_ast_aliases.pop_n(g_ast_aliases.len - m.aliases); }
    if g_ast_topdecls.len > m.topdecls { g_ast_topdecls.pop_n(g_ast_topdecls.len - m.topdecls); }
    if g_ast_imports.len > m.imports { g_ast_imports.pop_n(g_ast_imports.len - m.imports); }
    if g_ast_typenames.len > m.typenames { g_ast_typenames.pop_n(g_ast_typenames.len - m.typenames); }
    if g_ast_globnames.len > m.globnames { g_ast_globnames.pop_n(g_ast_globnames.len - m.globnames); }
    g_ast_has_main = m.has_main;
}

fn ast_pop_tmp_contracts(base: i64) {
    if g_tmp_contracts.len > base { g_tmp_contracts.pop_n(g_tmp_contracts.len - base); }
}

fn ast_commit_contracts(base: i64) -> u32, u32 {
    let off = g_ast_contracts.len as u32;
    var i = base;
    while i < g_tmp_contracts.len {
        g_ast_contracts.push(g_tmp_contracts[i]);
        i += 1;
    }
    ast_pop_tmp_contracts(base);
    return off, (g_ast_contracts.len as u32) - off;
}

fn ast_while_invs(nid: u32) -> u32, u32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return 0, 0; }
    let eb = g_ast_nodes[nid as i64].ebind;
    if eb <= 0 || eb - 1 >= g_ast_loop_invs.len { return 0, 0; }
    let r = g_ast_loop_invs[eb - 1];
    return r.invs_off, r.invs_len;
}

fn ast_str(sp: AstSpan) -> const u8[:] {
    if sp.len == 0 { return ""; }
    return g_ast_text[(sp.off as i64)..((sp.off + sp.len) as i64)];
}

fn ast_text_add(s: const u8[:]) -> AstSpan {
    if s.len == 0 { return AstSpan { off: 0, len: 0 }; }
    let off = g_ast_text.len as u32;
    g_ast_text.append(s);
    return AstSpan { off: off, len: s.len as u32 };
}

fn ast_text_join2(a: const u8[:], b: const u8[:]) -> AstSpan {
    let off = g_ast_text.len as u32;
    g_ast_text.append(a);
    g_ast_text.append(b);
    return AstSpan { off: off, len: (a.len + b.len) as u32 };
}

fn ast_text_join3(a: const u8[:], b: const u8[:], c: const u8[:]) -> AstSpan {
    let off = g_ast_text.len as u32;
    g_ast_text.append(a);
    g_ast_text.append(b);
    g_ast_text.append(c);
    return AstSpan { off: off, len: (a.len + b.len + c.len) as u32 };
}

fn ast_prefix_cc(name: AstSpan) -> AstSpan {
    let off = g_ast_text.len as u32;
    g_ast_text.push(':');
    g_ast_text.push(':');
    let nm_s = name.off as i64;
    let nm_e = nm_s + name.len;
    var i = nm_s;
    while i < nm_e { g_ast_text.push(g_ast_text[i]); i += 1; }
    return AstSpan { off: off, len: (g_ast_text.len as u32) - off };
}

fn ast_qname(ns: AstSpan, name: AstSpan) -> AstSpan {
    if ns.len == 0 { return name; }
    let off = g_ast_text.len as u32;
    let ns_s = ns.off as i64;
    let ns_e = ns_s + ns.len;
    let nm_s = name.off as i64;
    let nm_e = nm_s + name.len;
    var i = ns_s;
    while i < ns_e { g_ast_text.push(g_ast_text[i]); i += 1; }
    g_ast_text.push(':');
    g_ast_text.push(':');
    i = nm_s;
    while i < nm_e { g_ast_text.push(g_ast_text[i]); i += 1; }
    return AstSpan { off: off, len: (g_ast_text.len as u32) - off };
}

fn ast_span_eq(a: AstSpan, b: AstSpan) -> bool {
    if a.len != b.len { return false; }
    if a.off == b.off { return true; }
    let n = a.len as i64;
    let ao = a.off as i64;
    let bo = b.off as i64;
    return g_ast_text[ao..(ao + n)] == g_ast_text[bo..(bo + n)];
}

fn ast_span_eq_str(a: AstSpan, s: const u8[:]) -> bool {
    return sh_bytes_eq(ast_str(a), s);
}

fn ast_span_contains_cc(a: AstSpan) -> bool {
    return sh_find_sub(ast_str(a), 0, "::") >= 0;
}

fn ast_int_storage_name(st: i8) -> const u8[:] {
    match st {
        IS_I8 => "i8",
        IS_I16 => "i16",
        IS_I32 => "i32",
        IS_I64 => "i64",
        IS_U8 => "u8",
        IS_U16 => "u16",
        IS_U32 => "u32",
        IS_U64 => "u64",
        IS_VARINT => "varint",
        IS_MATH_INT => "int",
        IS_MATH_NAT => "nat",
        _ => "?",
    }
}

fn ast_int_is_math(st: i8) -> bool {
    return st == IS_MATH_INT || st == IS_MATH_NAT;
}

fn ast_int_is_unsigned(st: i8) -> bool {
    return st == IS_U8 || st == IS_U16 || st == IS_U32 || st == IS_U64;
}

fn ast_deco_target_name(dt: u8) -> const u8[:] {
    match dt {
        DT_FN => "fn",
        DT_ASYNC_FN => "async fn",
        DT_STRUCT => "struct",
        DT_ENUM => "enum",
        DT_FIELD => "field",
        _ => "",
    }
}

// Type constructors
fn ast_new_type(t: AstType) -> u32 {
    let id = g_ast_types.len as u32;
    var nt = t;
    if nt.detail_id == NO_ID { nt.detail_id = id; }
    if nt.fileidx == 0 { nt.fileidx = g_cur_fileidx as i16; }
    g_ast_types.push(nt);
    return id;
}

fn ast_new_node(n: AstNode) -> u32 {
    let id = g_ast_nodes.len as u32;
    var nn = n;
    if nn.fileidx == 0 { nn.fileidx = g_cur_fileidx; }
    g_ast_nodes.push(nn);
    return id;
}

// Commit helpers: copy g_tmp_*[base..] into permanent pool via bulk slice append and pop scratch.
fn ast_commit_nodes(base: i64) -> u32, u32 {
    let cnt = g_tmp_nodes.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_node_ids.len as u32;
    g_ast_node_ids.append(g_tmp_nodes[base..g_tmp_nodes.len]);
    g_tmp_nodes.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_types(base: i64) -> u32, u32 {
    let cnt = g_tmp_types.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_type_ids.len as u32;
    g_ast_type_ids.append(g_tmp_types[base..g_tmp_types.len]);
    g_tmp_types.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_spans(base: i64) -> u32, u32 {
    let cnt = g_tmp_spans.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_spans.len as u32;
    g_ast_spans.append(g_tmp_spans[base..g_tmp_spans.len]);
    g_tmp_spans.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_spans2(base: i64) -> u32, u32 {
    let cnt = g_tmp_spans2.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_spans.len as u32;
    g_ast_spans.append(g_tmp_spans2[base..g_tmp_spans2.len]);
    g_tmp_spans2.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_gparams(base: i64) -> u32, u32 {
    let cnt = g_tmp_gparams.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_gparams.len as u32;
    g_ast_gparams.append(g_tmp_gparams[base..g_tmp_gparams.len]);
    g_tmp_gparams.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_params(base: i64) -> u32, u32 {
    let cnt = g_tmp_params.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_params.len as u32;
    g_ast_params.append(g_tmp_params[base..g_tmp_params.len]);
    g_tmp_params.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_fields(base: i64) -> u32, u32 {
    let cnt = g_tmp_fields.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_fields.len as u32;
    g_ast_fields.append(g_tmp_fields[base..g_tmp_fields.len]);
    g_tmp_fields.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_inits(base: i64) -> u32, u32 {
    let cnt = g_tmp_inits.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_inits.len as u32;
    g_ast_inits.append(g_tmp_inits[base..g_tmp_inits.len]);
    g_tmp_inits.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_patitems(base: i64) -> u32, u32 {
    let cnt = g_tmp_patitems.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_patitems.len as u32;
    g_ast_patitems.append(g_tmp_patitems[base..g_tmp_patitems.len]);
    g_tmp_patitems.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_arms(base: i64) -> u32, u32 {
    let cnt = g_tmp_arms.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_arms.len as u32;
    g_ast_arms.append(g_tmp_arms[base..g_tmp_arms.len]);
    g_tmp_arms.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_decos(base: i64) -> u32, u32 {
    let cnt = g_tmp_decos.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_decos.len as u32;
    g_ast_decos.append(g_tmp_decos[base..g_tmp_decos.len]);
    g_tmp_decos.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_cibr(base: i64) -> u32, u32 {
    let cnt = g_tmp_cibr.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_cibr.len as u32;
    g_ast_cibr.append(g_tmp_cibr[base..g_tmp_cibr.len]);
    g_tmp_cibr.pop_n(cnt);
    return off, cnt as u32;
}

fn ast_commit_variants(base: i64) -> u32, u32 {
    let cnt = g_tmp_variants.len - base;
    if cnt <= 0 { return 0, 0; }
    let off = g_ast_variants.len as u32;
    g_ast_variants.append(g_tmp_variants[base..g_tmp_variants.len]);
    g_tmp_variants.pop_n(cnt);
    return off, cnt as u32;
}

// Pop scratch helpers (used on error/backtrack paths)
fn ast_pop_tmp_nodes(base: i64) { if g_tmp_nodes.len > base { g_tmp_nodes.pop_n(g_tmp_nodes.len - base); } }
fn ast_pop_tmp_types(base: i64) { if g_tmp_types.len > base { g_tmp_types.pop_n(g_tmp_types.len - base); } }
fn ast_pop_tmp_spans(base: i64) { if g_tmp_spans.len > base { g_tmp_spans.pop_n(g_tmp_spans.len - base); } }
fn ast_pop_tmp_spans2(base: i64) { if g_tmp_spans2.len > base { g_tmp_spans2.pop_n(g_tmp_spans2.len - base); } }
fn ast_pop_tmp_gparams(base: i64) { if g_tmp_gparams.len > base { g_tmp_gparams.pop_n(g_tmp_gparams.len - base); } }
fn ast_pop_tmp_params(base: i64) { if g_tmp_params.len > base { g_tmp_params.pop_n(g_tmp_params.len - base); } }
fn ast_pop_tmp_fields(base: i64) { if g_tmp_fields.len > base { g_tmp_fields.pop_n(g_tmp_fields.len - base); } }
fn ast_pop_tmp_inits(base: i64) { if g_tmp_inits.len > base { g_tmp_inits.pop_n(g_tmp_inits.len - base); } }
fn ast_pop_tmp_patitems(base: i64) { if g_tmp_patitems.len > base { g_tmp_patitems.pop_n(g_tmp_patitems.len - base); } }
fn ast_pop_tmp_arms(base: i64) { if g_tmp_arms.len > base { g_tmp_arms.pop_n(g_tmp_arms.len - base); } }
fn ast_pop_tmp_decos(base: i64) { if g_tmp_decos.len > base { g_tmp_decos.pop_n(g_tmp_decos.len - base); } }
fn ast_pop_tmp_cibr(base: i64) { if g_tmp_cibr.len > base { g_tmp_cibr.pop_n(g_tmp_cibr.len - base); } }
fn ast_pop_tmp_variants(base: i64) { if g_tmp_variants.len > base { g_tmp_variants.pop_n(g_tmp_variants.len - base); } }

fn ast_has_type_name(ns: AstSpan, name: AstSpan) -> bool {
    var i: i64 = 0;
    while i < g_ast_typenames.len {
        let e = g_ast_typenames[i];
        if ast_span_eq(e.ns, ns) && ast_span_eq(e.name, name) { return true; }
        i += 1;
    }
    return false;
}

fn ast_has_global_name(ns: AstSpan, name: AstSpan) -> bool {
    var i: i64 = 0;
    while i < g_ast_globnames.len {
        let e = g_ast_globnames[i];
        if ast_span_eq(e.ns, ns) && ast_span_eq(e.name, name) { return true; }
        i += 1;
    }
    return false;
}

fn ast_find_ns_alias(name: const u8[:]) -> bool, AstSpan {
    var i: i64 = 0;
    while i < g_ast_nsaliases.len {
        let a = g_ast_nsaliases[i];
        if ast_span_eq_str(a.name, name) { return true, a.target; }
        i += 1;
    }
    return false, AstSpan {};
}

fn ast_report_diag_in(fileidx: i32, msg: const u8[:], line: u32, col: u32, end_line: u32, end_col: u32, is_warn: bool) {
    let sp = ast_text_add(msg);
    g_ast_diags.push(AstDiag {
        msg:      sp,
        fileidx:  fileidx,
        line:     line,
        col:      col,
        end_line: end_line,
        end_col:  end_col,
        is_warn:  is_warn,
    });
}

fn ast_report_diag(msg: const u8[:], line: u32, col: u32, end_line: u32, end_col: u32, is_warn: bool) {
    ast_report_diag_in(g_cur_fileidx, msg, line, col, end_line, end_col, is_warn);
}

fn ast_error_count() -> i64 {
    var cnt: i64 = 0;
    var i:   i64 = 0;
    while i < g_ast_diags.len {
        if !g_ast_diags[i].is_warn { cnt += 1; }
        i += 1;
    }
    return cnt;
}

fn ast_warn_count() -> i64 {
    var cnt: i64 = 0;
    var i:   i64 = 0;
    while i < g_ast_diags.len {
        if g_ast_diags[i].is_warn { cnt += 1; }
        i += 1;
    }
    return cnt;
}
