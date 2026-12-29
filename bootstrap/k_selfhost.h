#pragma once
#include <stdint.h>
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)
#define K_ALIGN1 __attribute__((aligned(1)))
#else
#define K_ALIGN1
#endif
typedef int16_t k_i16 K_ALIGN1;
typedef int32_t k_i32 K_ALIGN1;
typedef int64_t k_i64 K_ALIGN1;
typedef uint16_t k_u16 K_ALIGN1;
typedef uint32_t k_u32 K_ALIGN1;
typedef uint64_t k_u64 K_ALIGN1;
typedef float k_f32 K_ALIGN1;
typedef double k_f64 K_ALIGN1;
typedef struct k_stack k_stack;
#pragma pack(push, 1)
typedef struct { uint8_t *base; int64_t len; } k_rhdr;
typedef struct { k_rhdr *hdr; k_stack *stk; } k_rref;
typedef struct { k_rhdr *hdr; k_stack *stk; k_rhdr *fl; k_stack *flstk; } k_pref;

typedef struct { uint8_t e[256]; } a256_u8;

typedef struct { uint8_t e[37]; } a37_u8;

typedef struct { double e[23]; } a23_f64;

typedef struct { uint64_t e[20]; } a20_u64;

typedef struct { uint64_t e[28]; } a28_u64;

typedef struct { uint64_t e[1392]; } a1392_u64;

typedef struct { uint8_t e[16]; } a16_u8;

typedef struct { uint8_t *data; int64_t len; } sl_u8;

typedef struct { uint32_t e[64]; } a64_u32;

typedef struct ShSha256State_g ShSha256State_g;
typedef struct { uint32_t e[8]; } a8_u32;

typedef struct { uint8_t e[64]; } a64_u8;

struct ShSha256State_g {
    a8_u32 h_g;
    a64_u8 buf_g;
    int64_t used_g;
    uint64_t length_g;
};

typedef struct { uint8_t e[10]; } a10_u8;

typedef struct { uint64_t e[80]; } a80_u64;

typedef struct DapSpan_g DapSpan_g;
struct DapSpan_g {
    int64_t off_g;
    int64_t len_g;
};

typedef struct { uint32_t e[16]; } a16_u32;

typedef struct AstSpan_g AstSpan_g;
struct AstSpan_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct TcRoots_g TcRoots_g;
typedef struct TcRootAlt_g TcRootAlt_g;
struct TcRootAlt_g {
    uint32_t root_g;
    uint32_t from_g;
    uint8_t flags_g;
};

struct TcRoots_g {
    TcRootAlt_g alt0_g;
    TcRootAlt_g alt1_g;
    uint32_t extra_off_g;
    uint16_t len_g;
    uint8_t unknown_g;
};

typedef struct { uint32_t e[32]; } a32_u32;

typedef struct { uint8_t e[32]; } a32_u8;

typedef struct { int32_t e[32]; } a32_i32;

typedef struct { uint64_t e[128]; } a128_u64;

typedef struct { int32_t e[256]; } a256_i32;

typedef struct { uint32_t e[11]; } a11_u32;

typedef struct { uint32_t e[512]; } a512_u32;

typedef struct { int32_t e[512]; } a512_i32;

typedef struct { uint32_t e[1024]; } a1024_u32;

typedef struct BceBase_g BceBase_g;
struct BceBase_g {
    uint8_t kind_g;
    int32_t id_g;
    int32_t gen_g;
};

typedef struct { BceBase_g e[1024]; } a1024_BceBase_g;

typedef struct { int32_t e[1024]; } a1024_i32;

typedef struct { int64_t e[512]; } a512_i64;

typedef struct BceTerm_g BceTerm_g;
struct BceTerm_g {
    uint8_t ok_g;
    BceBase_g b_g;
    int64_t off_g;
};

typedef struct { uint32_t e[2048]; } a2048_u32;

typedef struct { int32_t e[2048]; } a2048_i32;

typedef struct { BceTerm_g e[2048]; } a2048_BceTerm_g;

typedef struct TcRfFlow_g TcRfFlow_g;
struct TcRfFlow_g {
    uint8_t live_g;
    uint8_t cont_used_g;
    uint32_t own_off_g;
    uint32_t own_len_g;
    uint32_t task_off_g;
    uint32_t task_len_g;
    uint32_t cons_off_g;
    uint32_t cons_len_g;
    uint32_t res_off_g;
    uint32_t res_len_g;
};

typedef struct CgOptions_g CgOptions_g;
struct CgOptions_g {
    uint8_t norfcheck_g;
    uint8_t library_g;
    uint8_t sharedlibrary_g;
    uint8_t want_header_g;
    int64_t maxstacks_g;
    uint8_t noelide_g;
    uint8_t checked_data_stacks_g;
    uint8_t debuglines_g;
    int64_t pointer_bytes_g;
    uint8_t split_code_g;
    uint8_t norestrict_g;
    int64_t split_c_g;
};

typedef struct CgStr_g CgStr_g;
struct CgStr_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef ShSha256State_g *r_ShSha256State_g K_ALIGN1;
typedef struct { k_u32 *data; int64_t len; } sl_u32;

typedef struct AstMark_g AstMark_g;
struct AstMark_g {
    int64_t types_g;
    int64_t nodes_g;
    int64_t fns_g;
    int64_t contracts_g;
    int64_t loop_invs_g;
    int64_t structs_g;
    int64_t enums_g;
    int64_t aliases_g;
    int64_t topdecls_g;
    int64_t imports_g;
    int64_t typenames_g;
    int64_t globnames_g;
    int64_t roles_g;
    uint8_t has_main_g;
};

typedef struct ParseState_g ParseState_g;
typedef ParseState_g *r_ParseState_g K_ALIGN1;
typedef struct Tok_g Tok_g;
struct Tok_g {
    uint8_t kind_g;
    uint8_t flags_g;
    uint16_t _pad_g;
    uint32_t off_g;
    uint32_t len_g;
    uint32_t line_g;
    uint32_t line_off_g;
    uint32_t aux_g;
    uint32_t doc_idx_g;
    int32_t curlies_g;
};

typedef struct AstType_g AstType_g;
struct AstType_g {
    uint8_t kind_g;
    uint8_t flags_g;
    int8_t storage_g;
    uint8_t akind_g;
    uint16_t flags2_g;
    int16_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t sub_g;
    uint32_t size_expr_g;
    uint32_t detail_id_g;
    uint32_t alias_id_g;
    uint32_t variant_idx_g;
    int32_t ebind_g;
    AstSpan_g name_g;
    AstSpan_g ns_g;
    uint32_t args_off_g;
    uint32_t args_len_g;
    uint32_t rets_off_g;
    uint32_t rets_len_g;
};

typedef struct AstNode_g AstNode_g;
struct AstNode_g {
    uint8_t kind_g;
    uint8_t op_g;
    uint16_t flags_g;
    int32_t fileidx_g;
    int32_t ebind_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    uint32_t a_g;
    uint32_t b_g;
    uint32_t c_g;
    AstSpan_g text_g;
    AstSpan_g ns_g;
};

typedef struct AstPatItem_g AstPatItem_g;
struct AstPatItem_g {
    uint32_t lo_g;
    uint32_t hi_g;
    uint32_t variant_owner_g;
    uint8_t dot_g;
    uint8_t incl_g;
};

typedef AstMark_g *r_AstMark_g K_ALIGN1;
typedef struct AstStruct_g AstStruct_g;
struct AstStruct_g {
    AstSpan_g name_g;
    AstSpan_g ns_g;
    AstSpan_g qname_g;
    AstSpan_g doc_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    int32_t fileidx_g;
    uint8_t is_root_g;
    uint8_t is_readonly_g;
    uint8_t broken_g;
    uint8_t is_unknown_g;
    uint8_t task_frame_g;
    uint8_t task_erased_g;
    uint8_t callable_inline_g;
    uint8_t deco_target_g;
    int32_t callable_arity_g;
    uint32_t closure_fn_g;
    uint32_t task_join_g;
    uint32_t deco_sig_g;
    uint32_t deco_wrapper_g;
    uint32_t generics_off_g;
    uint32_t generics_len_g;
    uint32_t fields_off_g;
    uint32_t fields_len_g;
    uint32_t invs_off_g;
    uint32_t invs_len_g;
    uint32_t decos_off_g;
    uint32_t decos_len_g;
};

typedef struct TcSymSlot_g TcSymSlot_g;
typedef struct { TcSymSlot_g *data; int64_t len; } sl_TcSymSlot_g;

struct TcSymSlot_g {
    uint64_t hash_g;
    AstSpan_g ns_g;
    AstSpan_g name_g;
    uint32_t id_g;
};

typedef struct TcVal_g TcVal_g;
typedef TcVal_g *r_TcVal_g K_ALIGN1;
typedef struct TcProv_g TcProv_g;
struct TcProv_g {
    TcRoots_g roots_g;
    uint32_t reached_g;
    uint8_t flags_g;
    uint8_t ru_mode_g;
};

struct TcVal_g {
    TcProv_g prov_g;
    uint32_t type_id_g;
    uint8_t ck_g;
    uint32_t flags_g;
    int64_t ival_g;
    double fval_g;
    int64_t litlo_g;
    int64_t lithi_g;
    uint32_t unsized_param_g;
    uint32_t nonneg_from_g;
    uint32_t const_from_g;
    uint32_t holder_from_g;
    uint32_t slot_root_g;
    uint8_t slot_exact_g;
    uint32_t fnv_fn_g;
    uint32_t fnv_node_g;
    uint32_t fnv_lex_spec_g;
    int32_t fnv_lex_frame_g;
    uint32_t fnv_set_off_g;
    uint32_t fnv_set_len_g;
    uint32_t implicit_copy_g;
    uint32_t join_at_g;
    uint32_t join_a_g;
    uint32_t join_b_g;
    uint32_t refcopy_off_g;
    uint16_t refcopy_len_g;
    TcRoots_g holder_roots_g;
};

typedef struct TcRootCp_g TcRootCp_g;
struct TcRootCp_g {
    int64_t frames_g;
    int64_t scopes_g;
    int64_t scope_vars_g;
    int64_t local_fns_g;
    int64_t node_path_g;
    int64_t block_pos_g;
    int64_t typechain_g;
    int64_t later_pts_g;
    int64_t later_ch_g;
    int64_t specs_g;
    int64_t sinsts_g;
    int64_t einsts_g;
    int64_t held_g;
    int64_t held_base_g;
    int64_t later_g;
    int64_t later_base_g;
    int64_t kills_g;
    int64_t kills_base_g;
    int64_t dests_g;
    int64_t extra_bnds_g;
    int64_t extra_base_g;
    uint8_t extra_on_g;
    uint8_t bindonly_g;
    int32_t typesbuild_g;
    int32_t topdecl_depth_g;
    int32_t in_defer_depth_g;
    int64_t arg_vals_g;
    int64_t arg_nodes_g;
    int64_t cands_g;
    int64_t argmap_g;
    int64_t narrows_g;
    int64_t brk_narrows_g;
    int64_t multi_tys_g;
    int64_t multi_vs_g;
    int64_t multi_dsts_g;
    int64_t call_dsts_g;
    int64_t self_tys_g;
    int64_t blk_fnvals_g;
    int64_t flow_locs_g;
    int64_t flow_glbs_g;
    int64_t flow_kills_g;
    int64_t tmp_vis_g;
    int64_t tmp_vars_g;
    int64_t tmp_types_g;
    int64_t tmp_types2_g;
    int64_t tmp_lviews_g;
    int64_t tmp_rargs_g;
    int64_t exp_args_g;
    int64_t exp_starts_g;
    int64_t exp_lens_g;
    int64_t exp_descs_g;
    int64_t globs_base_g;
};

typedef struct TcVar_g TcVar_g;
struct TcVar_g {
    AstSpan_g name_g;
    uint32_t type_id_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t flags_g;
    uint8_t flags2_g;
    uint8_t ru_mode_g;
    int32_t global_idx_g;
    int32_t depth_g;
    uint32_t owner_spec_g;
    uint32_t comp_owner_g;
    int32_t comp_field_g;
    uint32_t comp_base_g;
    uint32_t comps_off_g;
    uint32_t comps_len_g;
    int64_t const_val_g;
    double const_fval_g;
    uint32_t nonneg_from_g;
    uint32_t const_from_g;
    uint32_t mark_of_g;
    uint32_t class_from_g;
    uint32_t class_pool_g;
    uint32_t held_slice_g;
    uint32_t held_holder_g;
    uint32_t unsized_origin_g;
    uint32_t narrowed_g;
    TcProv_g ref_prov_g;
    TcRoots_g contents_g;
    uint32_t gselems_off_g;
    uint32_t gselems_len_g;
    uint32_t creach_off_g;
    uint32_t creach_len_g;
    uint32_t onearr_off_g;
    uint32_t onearr_len_g;
    uint32_t nonneg_use_g;
    uint32_t mark_use_g;
    uint32_t const_use_g;
    uint32_t ref_write_g;
    uint32_t extent_use_g;
    uint32_t task_scope_g;
    int32_t class_idx_g;
    uint32_t live_event_base_g;
    uint32_t class_use_head_g;
    uint32_t store_head_g;
    uint32_t store_tail_g;
    AstSpan_g thread_why_g;
    AstSpan_g const_what_g;
    AstSpan_g extent_what_g;
};

typedef TcRoots_g *r_TcRoots_g K_ALIGN1;
typedef struct TcDest_g TcDest_g;
struct TcDest_g {
    TcRoots_g roots_g;
    uint32_t result_spec_g;
    int32_t result_index_g;
    uint32_t reached_g;
    int32_t used_slot_g;
    uint8_t flags_g;
};

typedef struct TcCastAlt_g TcCastAlt_g;
struct TcCastAlt_g {
    uint32_t node_id_g;
    uint32_t cast_id_g;
    uint32_t totype_g;
    TcVal_g operand_g;
    TcVal_g raw_g;
    TcVal_g alt_g;
    uint32_t settle_g;
    uint32_t reach_g;
    uint8_t pending_g;
    uint8_t typed_g;
};

typedef struct { TcRootAlt_g *data; int64_t len; } sl_TcRootAlt_g;

typedef uint8_t *r_b K_ALIGN1;
typedef k_u32 *r_u32 K_ALIGN1;
typedef struct TcLiveShrink_g TcLiveShrink_g;
struct TcLiveShrink_g {
    uint32_t shrunk_g;
    uint32_t live_g;
    uint32_t bound_ty_g;
    uint32_t pointee_g;
    AstSpan_g name_g;
    uint8_t flags_g;
    uint32_t next_g;
};

typedef struct TcNeedEdge_g TcNeedEdge_g;
struct TcNeedEdge_g {
    uint32_t callee_spec_g;
    uint32_t call_node_g;
    uint32_t steps_off_g;
    uint32_t steps_len_g;
};

typedef struct TcFlowSnap_g TcFlowSnap_g;
struct TcFlowSnap_g {
    uint32_t loc_off_g;
    uint32_t loc_len_g;
    uint32_t glb_off_g;
    uint32_t glb_len_g;
    uint32_t kill_off_g;
    uint32_t kill_len_g;
    uint8_t reachable_g;
};

typedef struct TcScope_g TcScope_g;
struct TcScope_g {
    uint8_t kind_g;
    int32_t serial_g;
    int32_t var_base_g;
    int32_t fn_base_g;
    uint32_t node_id_g;
    uint32_t break_type_g;
    uint32_t break_expected_g;
    TcDest_g break_dest_g;
    TcVal_g break_val_g;
    uint8_t has_break_g;
    uint8_t valueless_break_g;
    uint8_t in_return_g;
    uint8_t on_arg_path_g;
    uint32_t brk_n_off_g;
    uint32_t brk_n_len_g;
    uint8_t brk_n_init_g;
    uint8_t has_break_flow_g;
    TcFlowSnap_g break_flow_g;
    uint8_t has_back_flow_g;
    TcFlowSnap_g back_flow_g;
};

typedef struct TcDecoEntry_g TcDecoEntry_g;
struct TcDecoEntry_g {
    AstSpan_g name_g;
    uint32_t meta_val_g;
    uint32_t fn_id_g;
    uint32_t type_id_g;
    AstSpan_g field_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
};

typedef struct AstCallData_g AstCallData_g;
struct AstCallData_g {
    uint32_t tyargs_off_g;
    uint32_t tyargs_len_g;
    uint32_t args_off_g;
    uint32_t args_len_g;
    uint32_t argnames_off_g;
    uint32_t argnames_len_g;
    uint32_t trailing_g;
    uint32_t async_block_fn_g;
    uint32_t task_stage_g;
    uint8_t task_await_g;
    uint8_t decorator_forward_g;
    uint8_t decorator_await_g;
};

typedef struct TcCallPlan_g TcCallPlan_g;
typedef TcCallPlan_g *r_TcCallPlan_g K_ALIGN1;
typedef struct TcCallInfo_g TcCallInfo_g;
struct TcCallInfo_g {
    uint32_t spec_id_g;
    uint32_t rettypes_off_g;
    uint32_t rettypes_len_g;
    uint32_t fv_body_g;
    uint32_t fv_params_off_g;
    uint32_t fv_params_len_g;
    uint32_t dispatch_off_g;
    uint32_t dispatch_len_g;
    int32_t dispatch_arg_g;
    uint32_t callable_target_g;
    uint32_t fmtspecs_off_g;
    uint32_t fmtspecs_len_g;
    uint32_t fmttys_off_g;
    uint32_t fmt_arg_off_g;
    uint32_t fmt_arg_len_g;
    uint32_t scope_tasks_off_g;
    uint32_t scope_tasks_len_g;
    uint32_t scope_types_off_g;
    uint32_t scope_res_off_g;
    uint32_t scope_res_len_g;
    uint32_t scope_loans_off_g;
    uint32_t scope_loans_len_g;
    uint32_t scope_slots_off_g;
    uint32_t scope_slots_len_g;
    uint32_t task_args_off_g;
    uint32_t task_args_len_g;
    uint32_t task_vals_off_g;
    uint32_t task_vals_len_g;
    uint32_t task_deads_off_g;
    uint32_t task_deads_len_g;
    uint32_t task_ops_off_g;
    uint32_t task_ops_len_g;
    uint32_t task_lroots_off_g;
    uint32_t task_lroots_len_g;
    uint32_t task_loans_off_g;
    uint32_t task_loans_len_g;
    uint32_t task_slots_off_g;
    uint32_t task_slots_len_g;
    uint32_t task_box_child_g;
    uint32_t task_box_erased_g;
    uint32_t scope_ctrl_g;
    uint32_t scope_slot_g;
    uint32_t callable_ty_g;
    uint32_t val_args_off_g;
    uint32_t val_args_len_g;
    uint32_t fvremap_off_g;
    uint32_t fvremap_len_g;
    uint64_t default_mask_g;
    uint64_t fmt_hook_mask_g;
    uint64_t fmt_byref_mask_g;
    uint32_t default_init_g;
    uint32_t flags_g;
};

typedef struct TcSpecPlan_g TcSpecPlan_g;
typedef TcSpecPlan_g *r_TcSpecPlan_g K_ALIGN1;
typedef struct TcFnSpec_g TcFnSpec_g;
struct TcFnSpec_g {
    uint32_t fn_id_g;
    uint32_t next_spec_g;
    uint32_t lex_parent_g;
    uint32_t body_g;
    uint32_t decreases_g;
    uint32_t argtypes_off_g;
    uint32_t argtypes_len_g;
    uint32_t bindings_off_g;
    uint32_t bindings_len_g;
    uint32_t fnvals_off_g;
    uint32_t fnvals_len_g;
    uint32_t params_off_g;
    uint32_t params_len_g;
    uint32_t rets_off_g;
    uint32_t rets_len_g;
    uint32_t classroots_off_g;
    uint32_t classroots_len_g;
    uint32_t cycle_link_g;
    uint32_t cycle_next_g;
    uint32_t cycle_members_g;
    uint32_t joined_at_g;
    uint32_t prev_rec_g;
    uint32_t task_cleanup_g;
    uint32_t exemplar_fn_g;
    int32_t id_g;
    int32_t rounds_g;
    int32_t uses_g;
    uint32_t flags_g;
    uint64_t litmask_g;
    uint32_t env_read_head_g;
    uint32_t rebind_head_g;
    uint32_t long_ret_target_g;
    uint32_t rootargs_off_g;
    uint32_t rootargs_len_g;
    uint32_t views_off_g;
    uint32_t views_len_g;
    uint32_t retroots_off_g;
    uint32_t retroots_len_g;
    uint32_t store_start_g;
    uint32_t store_end_g;
    uint32_t cls_stores_off_g;
    uint32_t cls_stores_len_g;
    uint32_t shrink_head_g;
    uint32_t lshrink_head_g;
    uint32_t sorder_head_g;
    uint32_t grow_head_g;
    uint32_t eff_gen_g;
    uint32_t relstore_head_g;
    uint32_t outer_exit_head_g;
    uint32_t task_in_roots_off_g;
    uint32_t task_in_roots_len_g;
    uint32_t narrow_off_g;
    uint32_t narrow_len_g;
};

typedef struct AstFn_g AstFn_g;
struct AstFn_g {
    AstSpan_g name_g;
    AstSpan_g ns_g;
    AstSpan_g qname_g;
    AstSpan_g doc_g;
    AstSpan_g cname_g;
    AstSpan_g dylib_g;
    AstSpan_g dep_msg_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t fn_kw_line_g;
    uint32_t fn_kw_col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    int32_t fileidx_g;
    uint32_t flags_g;
    uint32_t flags2_g;
    uint8_t task_comb_g;
    uint32_t generics_off_g;
    uint32_t generics_len_g;
    uint32_t params_off_g;
    uint32_t params_len_g;
    uint32_t rets_off_g;
    uint32_t rets_len_g;
    uint32_t async_rets_off_g;
    uint32_t async_rets_len_g;
    uint32_t decos_off_g;
    uint32_t decos_len_g;
    uint32_t contracts_off_g;
    uint32_t contracts_len_g;
    uint32_t decreases_g;
    uint32_t body_g;
    uint32_t closure_body_g;
    uint32_t async_body_g;
    uint32_t outer_fn_g;
    uint32_t task_final_of_g;
    uint32_t task_cleanup_g;
    uint32_t deco_layer_g;
    uint32_t deco_next_g;
    uint32_t deco_original_g;
    uint32_t deco_result_source_g;
    uint32_t deco_public_g;
    uint32_t deco_written_g;
    uint32_t fails_off_g;
    uint32_t fails_len_g;
    uint32_t fails_res_enum_g;
    uint32_t fails_err_enum_g;
    uint32_t fails_ok_ty_g;
    uint32_t caps_mask_g;
    uint32_t needs_rbrace_ln_g;
    uint32_t needs_rbrace_col_g;
    uint32_t fails_rbrace_ln_g;
    uint32_t fails_rbrace_col_g;
};

typedef uint8_t *r_u8 K_ALIGN1;
typedef struct TcKill_g TcKill_g;
struct TcKill_g {
    uint32_t container_g;
    uint32_t base_g;
    AstSpan_g path_g;
    uint32_t at_g;
};

typedef struct BuiltinMeta_g BuiltinMeta_g;
struct BuiltinMeta_g {
    uint8_t minargs_g;
    uint8_t maxargs_g;
    uint8_t arg_ch_g;
    uint8_t ret_ch_g;
    uint8_t recv_g;
    uint16_t flags_g;
};

typedef struct TcCallScratch_g TcCallScratch_g;
struct TcCallScratch_g {
    int64_t arg_base_g;
    int64_t node_base_g;
    int64_t arg_cnt_g;
};

typedef struct TcOverloadMatch_g TcOverloadMatch_g;
struct TcOverloadMatch_g {
    uint32_t fn_id_g;
    int32_t score_g;
    int32_t ties_g;
    int64_t nwritten_g;
};

struct TcCallPlan_g {
    uint32_t best_fn_g;
    int64_t spec_arg_base_g;
    int64_t spec_arg_cnt_g;
    int64_t spec_nw_g;
    int64_t bbase_g;
    int64_t arg_base_g;
    int64_t node_base_g;
    uint64_t call_def_mask_g;
    int64_t call_cand_cnt_g;
    uint8_t optchain_call_g;
    uint8_t fnval_cands_only_g;
    uint8_t gen_flex_f64_g;
};

typedef struct TcCastDepEdge_g TcCastDepEdge_g;
typedef struct { TcCastDepEdge_g *data; int64_t len; } sl_TcCastDepEdge_g;

struct TcCastDepEdge_g {
    int32_t from_t_g;
    int32_t to_t_g;
};

typedef struct TlSlotSrc_g TlSlotSrc_g;
struct TlSlotSrc_g {
    uint32_t type_id_g;
    TcRoots_g direct_g;
    TcRoots_g indirect_g;
    int32_t field_g;
    uint32_t local_g;
    int32_t operand_g;
    uint8_t holder_g;
    uint8_t graph_g;
};

typedef struct { k_i32 *data; int64_t len; } sl_i32;

typedef struct BceTyClsKey_g BceTyClsKey_g;
struct BceTyClsKey_g {
    uint32_t tag_g;
    uint32_t a_g;
    uint32_t b_g;
};

typedef struct BceFlowSnap_g BceFlowSnap_g;
struct BceFlowSnap_g {
    int64_t f_off_g;
    int64_t f_len_g;
    int64_t vg_off_g;
    int64_t vg_len_g;
    int64_t pg_off_g;
    int64_t pg_len_g;
    int64_t fg_off_g;
    int64_t fg_len_g;
    int64_t l_off_g;
    int64_t l_len_g;
    int64_t s_off_g;
    int64_t s_len_g;
    int64_t le_off_g;
    int64_t le_len_g;
};

typedef struct BcePhi_g BcePhi_g;
struct BcePhi_g {
    BceBase_g p_g;
    BceTerm_g ta_g;
    BceTerm_g tb_g;
};

typedef struct BceGen_g BceGen_g;
typedef struct { BceGen_g *data; int64_t len; } sl_BceGen_g;

struct BceGen_g {
    int32_t id_g;
    int32_t gen_g;
};

typedef struct { BceBase_g *data; int64_t len; } sl_BceBase_g;

typedef struct BceKsSnap_g BceKsSnap_g;
struct BceKsSnap_g {
    BceFlowSnap_g flow_g;
    uint8_t mode_g;
    uint8_t anybump_g;
    uint8_t active_g;
    uint8_t use_k_g;
    uint8_t use_sh_g;
    uint8_t use_rb_g;
    uint8_t use_vk_g;
    uint32_t k_ep_g;
    uint32_t sh_ep_g;
    uint32_t rb_ep_g;
    uint32_t vk_ep_g;
    int64_t k_base_g;
    int64_t sh_base_g;
    int64_t rb_base_g;
    int64_t vk_base_g;
};

typedef struct BceIval_g BceIval_g;
struct BceIval_g {
    uint8_t ok_g;
    int64_t lo_g;
    int64_t hi_g;
};

typedef struct BceSum_g BceSum_g;
struct BceSum_g {
    int32_t tmp_g;
    BceBase_g a_g;
    BceBase_g b_g;
    uint8_t minus_g;
};

typedef struct BceLin_g BceLin_g;
struct BceLin_g {
    int32_t tmp_g;
    BceTerm_g x_g;
    int64_t m_g;
    uint8_t quot_g;
    uint8_t exact_g;
};

typedef struct BceSpan_g BceSpan_g;
typedef struct { BceSpan_g *data; int64_t len; } sl_BceSpan_g;

struct BceSpan_g {
    uint32_t fn_id_g;
    int32_t fileidx_g;
    uint32_t lo_g;
    uint32_t hi_g;
};

typedef struct BceTarget_g BceTarget_g;
struct BceTarget_g {
    uint8_t kind_g;
    uint32_t vid_g;
};

typedef struct { BceTerm_g *data; int64_t len; } sl_BceTerm_g;

typedef struct BceBoundedAcc_g BceBoundedAcc_g;
struct BceBoundedAcc_g {
    uint8_t ok_g;
    uint32_t acc_g;
    int64_t hi_g;
};

typedef k_i64 *r_i64 K_ALIGN1;
typedef struct BceChain_g BceChain_g;
struct BceChain_g {
    uint8_t kind_g;
    uint32_t root_g;
    uint8_t anycross_g;
    uint8_t rootonlycross_g;
};

typedef struct VnCtx_g VnCtx_g;
typedef k_i32 *r_i32 K_ALIGN1;
struct VnCtx_g {
    r_u32 fn_id_g;
    r_u32 sp_id_g;
    r_u32 root_fn_id_g;
    r_u32 root_sp_id_g;
    r_u32 fn_dec_entry_g;
    r_u32 active_enum_id_g;
    r_b in_spec_g;
    r_b in_old_g;
    r_b in_broadcast_g;
    r_i32 in_poly_eq_g;
    r_b ok_g;
    r_i32 inline_depth_g;
    r_i32 loop_depth_g;
    r_i32 next_qid_g;
    r_u32 next_arr_ver_g;
    r_u32 path_cond_g;
    r_u32 req_all_vn_g;
    r_u32 result_vn_g;
    r_u32 ens_expr_nid_g;
    r_i32 struct_inv_sval_g;
    r_u32 cur_inv_off_g;
    r_u32 cur_inv_len_g;
    r_u32 cur_dec_nid_g;
    r_u32 cur_dec_before_g;
    r_u32 cur_for_vid_g;
    r_u32 cur_for_iarb_g;
    r_i64 cur_sa_mark_g;
    r_i64 cur_loop_d_g;
    r_i64 defer_base_g;
    r_i64 cont_base_g;
    r_b cur_has_break_g;
    r_b used_houdini_g;
    r_b has_float_g;
    r_i64 bmc_unwind_g;
    r_u32 bmc_broke_g;
    k_rref fail_why_g;
    k_rref nodes_g;
    k_rref vars_g;
    k_rref svals_g;
    k_rref sval_fields_g;
    k_rref param_vns_g;
    k_rref param_slens_g;
    k_rref param_arr0_g;
    k_rref param_est_g;
    k_rref param_ety_g;
    k_rref param_parent_g;
    k_rref param_boff_g;
    k_rref param_caps_g;
    k_rref param_spis_g;
    k_rref call_old_vns_g;
    k_rref call_old_arrs_g;
    k_rref call_old_lens_g;
    k_rref call_arg_nids_g;
    k_rref local_arr_vids_g;
    k_rref local_arr_spis_g;
    k_rref ovf_checks_g;
    k_rref req_nodes_g;
    k_rref loop_vcs_g;
    k_rref exit_assumps_g;
    k_rref scope_assumps_g;
    k_rref revealed_fns_g;
    k_rref broadcast_fns_g;
    k_rref uf_apps_g;
    k_rref mod_scratch_g;
    k_rref eq_sub_vid_g;
    k_rref eq_sub_nid_g;
    k_rref binds_g;
    k_rref snap_stack_g;
    k_rref defer_stack_g;
    k_rref defer_stash_g;
    k_rref cont_blk_g;
    k_rref cont_idx_g;
    k_rref cont_saved_d_g;
    k_rref qbinds_g;
    k_rref arm_binds_g;
    k_rref pterms_g;
    k_rref p_tmp_g;
    k_rref cube_lits_g;
    k_rref cube_quants_g;
    k_rref cube_qneg_g;
    k_rref lo_cur_g;
    k_rref hi_cur_g;
    k_rref lin_rows_g;
    k_rref lin_coeffs_g;
    k_rref model_vals_g;
    r_b model_valid_g;
    r_i32 cubes_used_g;
    r_i64 total_cubes_g;
    r_i64 fm_rows_pk_g;
    r_i64 quant_insts_g;
    k_rref slice_len_m_g;
    k_rref slice_e0_m_g;
    k_rref slice_e1_m_g;
    k_rref qval_stack_g;
    k_rref qid_stack_g;
};

typedef struct VnVarInfo_g VnVarInfo_g;
typedef struct I128_g I128_g;
struct I128_g {
    uint8_t neg_g;
    uint64_t hi_g;
    uint64_t lo_g;
};

struct VnVarInfo_g {
    I128_g lo_g;
    I128_g hi_g;
    uint8_t is_bool_g;
    uint8_t is_float_g;
    uint8_t is_slice_l_g;
    uint8_t is_sel_g;
    int32_t slice_pi_g;
    uint32_t sel_arr_g;
    uint32_t sel_idx_g;
    int32_t param_pi_g;
    uint8_t op_kind_g;
    uint32_t op_a_g;
    uint32_t op_b_g;
};

typedef struct VnPolyRef_g VnPolyRef_g;
struct VnPolyRef_g {
    uint8_t ok_g;
    int64_t off_g;
    int64_t len_g;
};

typedef struct VnTerm_g VnTerm_g;
struct VnTerm_g {
    I128_g c_g;
    uint64_t e0_g;
    uint64_t e1_g;
    uint64_t e2_g;
    uint64_t e3_g;
};

typedef I128_g *r_I128_g K_ALIGN1;
typedef struct { k_u64 *data; int64_t len; } sl_u64;

typedef struct AstContract_g AstContract_g;
struct AstContract_g {
    uint8_t is_ensures_g;
    AstSpan_g name_g;
    uint32_t expr_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
};

typedef struct { uint8_t e[8]; } a8_b;

typedef a8_b *r_a8_b K_ALIGN1;
typedef struct VsmtOpts_g VsmtOpts_g;
struct VsmtOpts_g {
    int64_t timeout_ms_g;
    uint8_t json_mode_g;
    uint8_t no_cache_g;
    uint8_t replay_g;
    uint8_t no_mutant_g;
    uint8_t bmc_mode_g;
    int64_t bmc_unwind_g;
    uint8_t cross_check_g;
    uint8_t show_stats_g;
    uint8_t show_profile_g;
};

typedef struct { k_i64 *data; int64_t len; } sl_i64;

typedef struct { uint8_t *data; int64_t len; } sl_b;

typedef struct VsmtCtx_g VsmtCtx_g;
typedef k_u64 *r_u64 K_ALIGN1;
struct VsmtCtx_g {
    r_u32 fn_id_g;
    r_u32 sp_id_g;
    r_u32 root_fn_id_g;
    r_u32 root_sp_id_g;
    r_b in_spec_g;
    r_b in_old_g;
    r_b in_broadcast_g;
    r_b has_ovf_g;
    r_b has_loop_vc_g;
    r_b bv_shadow_locked_g;
    r_b ok_g;
    r_u64 bv_shadow_mask_g;
    r_i32 loop_depth_g;
    r_i64 next_qid_g;
    r_i64 next_lv_g;
    r_i64 path_o_g;
    r_i64 path_l_g;
    r_i64 res_o_g;
    r_i64 res_l_g;
    r_u32 ens_expr_nid_g;
    r_i32 struct_inv_sval_g;
    r_u32 cur_inv_off_g;
    r_u32 cur_inv_len_g;
    r_u32 cur_dec_nid_g;
    r_i64 cur_dec_bo_g;
    r_i64 cur_dec_bl_g;
    r_u32 cur_for_vid_g;
    r_i64 cur_for_iao_g;
    r_i64 cur_for_ial_g;
    r_i64 cur_sa_mark_g;
    r_i64 cur_loop_d_g;
    r_i64 defer_base_g;
    r_i64 cont_base_g;
    r_b cur_has_break_g;
    r_i64 fn_dec_eo_g;
    r_i64 fn_dec_el_g;
    r_u32 active_enum_id_g;
    k_rref fail_why_g;
    k_rref binds_g;
    k_rref snap_stack_g;
    k_rref defer_stack_g;
    k_rref defer_stash_g;
    k_rref cont_blk_g;
    k_rref cont_idx_g;
    k_rref cont_saved_d_g;
    k_rref param_ov_g;
    k_rref call_old_ov_g;
    k_rref call_old_arrs_g;
    k_rref call_old_lens_g;
    k_rref call_arg_nids_g;
    k_rref local_arr_vids_g;
    k_rref local_arr_spis_g;
    k_rref local_arr_etys_g;
    k_rref local_arr_caps_g;
    k_rref sub_spis_g;
    k_rref sub_parents_g;
    k_rref sub_boffs_g;
    k_rref sub_slens_g;
    k_rref param_svals_g;
    k_rref svals_g;
    k_rref sval_foff_g;
    k_rref sval_flen_g;
    k_rref scope_assumps_g;
    k_rref revealed_fns_g;
    k_rref broadcast_fns_g;
    k_rref uf_app_fids_g;
    k_rref uf_app_args_g;
    k_rref uf_arg_cnt_g;
    k_rref uf_arg_o0_g;
    k_rref uf_arg_l0_g;
    k_rref uf_arg_o1_g;
    k_rref uf_arg_l1_g;
    k_rref uf_arg_o2_g;
    k_rref uf_arg_l2_g;
    k_rref qbinds_g;
    k_rref arm_binds_g;
    k_rref mod_scratch_g;
    k_rref tmp_buf_g;
    k_rref ovf_buf_g;
    k_rref decls_buf_g;
    k_rref bv_decls_buf_g;
    k_rref exit_buf_g;
    k_rref loop_vc_buf_g;
};

typedef a32_u8 *r_a32_u8 K_ALIGN1;
typedef struct CgLayout_g CgLayout_g;
struct CgLayout_g {
    uint32_t offs_off_g;
    uint32_t offs_len_g;
    int64_t size_g;
    uint8_t computed_g;
};

typedef struct CgStrSlot_g CgStrSlot_g;
typedef struct { CgStrSlot_g *data; int64_t len; } sl_CgStrSlot_g;

struct CgStrSlot_g {
    uint64_t hash_g;
    CgStr_g key_g;
    uint32_t val_g;
};

typedef struct CgLoc_g CgLoc_g;
struct CgLoc_g {
    CgStr_g s_g;
    uint32_t t_g;
    uint8_t val_g;
    uint8_t ispref_g;
    uint8_t viaref_g;
    CgStr_g stk_g;
    CgStr_g lenlv_g;
    CgStr_g fl_g;
    CgStr_g flstk_g;
    CgStr_g lenroot_g;
    CgStr_g hdr_g;
    CgStr_g hbase_g;
    CgStr_g hlen_g;
    uint32_t aliasof_g;
    uint32_t aliaspath_g;
    uint32_t rootowner_g;
};

typedef CgLoc_g *r_CgLoc_g K_ALIGN1;
typedef struct CgArrView_g CgArrView_g;
struct CgArrView_g {
    CgStr_g elems_g;
    CgStr_g len_g;
    CgStr_g lenlv_g;
    uint32_t elem_g;
    uint8_t typedelems_g;
};

typedef struct CgDst_g CgDst_g;
struct CgDst_g {
    uint8_t k_g;
    CgStr_g s_g;
    uint32_t t_g;
    CgStr_g lenlv_g;
    uint8_t pool_g;
    uint8_t when_g;
    int32_t exitscope_g;
    uint8_t fresh_g;
};

typedef struct CgRelFacts_g CgRelFacts_g;
struct CgRelFacts_g {
    uint8_t nonnull_g;
    uint8_t apart_g;
};

typedef struct CgSrcElems_g CgSrcElems_g;
struct CgSrcElems_g {
    CgStr_g elems_g;
    CgStr_g n_g;
};

typedef struct CgRzDest_g CgRzDest_g;
struct CgRzDest_g {
    CgStr_g stk_g;
    CgStr_g lenlv_g;
    CgStr_g hdr_g;
    CgStr_g pref_g;
    CgStr_g elems_g;
    int8_t ls_g;
};

typedef struct CgViewScopeMark_g CgViewScopeMark_g;
struct CgViewScopeMark_g {
    int64_t refs_mark_g;
    int64_t fields_mark_g;
};

typedef struct BceLoopHoist_g BceLoopHoist_g;
struct BceLoopHoist_g {
    uint32_t loop_nid_g;
    uint32_t href_off_g;
    uint32_t href_len_g;
    uint32_t hfld_off_g;
    uint32_t hfld_len_g;
};

typedef struct CgOpenedLoop_g CgOpenedLoop_g;
struct CgOpenedLoop_g {
    int32_t si_g;
    int32_t loopid_g;
    int64_t div_mark_g;
};

typedef struct CgDivision_g CgDivision_g;
struct CgDivision_g {
    uint8_t op_g;
    uint32_t t_g;
    uint32_t divisor_g;
    uint8_t nonneg_g;
};

typedef CgStr_g *r_CgStr_g K_ALIGN1;
typedef struct CgScanProfile_g CgScanProfile_g;
struct CgScanProfile_g {
    uint32_t site_g;
    CgStr_g samples_g;
    CgStr_g three_g;
    CgStr_g four_g;
    uint8_t batch_g;
};

typedef int8_t *r_i8 K_ALIGN1;
typedef struct CgRenderFnReq_g CgRenderFnReq_g;
struct CgRenderFnReq_g {
    uint32_t t_g;
    int32_t fileidx_g;
    uint32_t line_g;
    CgStr_g sig_g;
};

typedef struct CgDylibSpelling_g CgDylibSpelling_g;
struct CgDylibSpelling_g {
    int32_t pkg_g;
    CgStr_g name_g;
    CgStr_g any_g;
    CgStr_g onwindows_g;
    CgStr_g onmacos_g;
    CgStr_g onlinux_g;
};

typedef struct ShCursor_g ShCursor_g;
typedef ShCursor_g *r_ShCursor_g K_ALIGN1;
typedef struct CgStackConfig_g CgStackConfig_g;
struct CgStackConfig_g {
    uint64_t reserve_g;
    uint64_t gap_g;
    uint64_t budget_g;
    int64_t maxstacks_g;
};

typedef struct FmtItem_g FmtItem_g;
typedef struct { FmtItem_g *data; int64_t len; } sl_FmtItem_g;

struct FmtItem_g {
    int64_t kind_g;
    int64_t tok_g;
    int64_t start_g;
    int64_t end_g;
    int64_t roles_g;
    int64_t closes_g;
    int64_t nl_g;
    uint8_t space_g;
    int64_t oldcol_g;
    int64_t oldcodeend_g;
    int64_t match_idx_g;
    uint8_t comma_g;
};

typedef FmtItem_g *r_FmtItem_g K_ALIGN1;
typedef struct LspStr_g LspStr_g;
struct LspStr_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct LspBuiltinForms_g LspBuiltinForms_g;
typedef struct LspBuiltinForm_g LspBuiltinForm_g;
struct LspBuiltinForm_g {
    int64_t text_s_g;
    int64_t text_e_g;
    int64_t ty_s_g;
    int64_t ty_e_g;
    int64_t p0_s_g;
    int64_t p0_e_g;
    int64_t p1_s_g;
    int64_t p1_e_g;
    int64_t p2_s_g;
    int64_t p2_e_g;
    int32_t nparams_g;
    int32_t minargs_g;
    int32_t maxargs_g;
    uint8_t variadic_g;
    int64_t ret_s_g;
    int64_t ret_e_g;
};

struct LspBuiltinForms_g {
    LspBuiltinForm_g f0_g;
    LspBuiltinForm_g f1_g;
    int32_t nforms_g;
};

typedef struct LspSnap_g LspSnap_g;
struct LspSnap_g {
    uint8_t alive_g;
    uint8_t parsed_g;
    uint32_t files_off_g;
    uint32_t files_len_g;
    uint32_t wsyms_off_g;
    uint32_t wsyms_len_g;
    uint32_t fn_exts_off_g;
    uint32_t fn_exts_len_g;
    uint32_t imports_off_g;
    uint32_t imports_len_g;
    uint32_t ns_decls_off_g;
    uint32_t ns_decls_len_g;
    uint32_t ns_aliases_off_g;
    uint32_t ns_aliases_len_g;
    uint32_t all_fields_off_g;
    uint32_t all_fields_len_g;
    uint32_t all_methods_off_g;
    uint32_t all_methods_len_g;
};

typedef struct LspFile_g LspFile_g;
struct LspFile_g {
    int32_t fileidx_g;
    LspStr_g uri_g;
    LspStr_g path_g;
    LspStr_g key_g;
    LspStr_g text_g;
    LspStr_g filens_g;
    uint32_t lstarts_off_g;
    uint32_t lstarts_len_g;
    uint32_t occs_off_g;
    uint32_t occs_len_g;
    uint32_t calls_off_g;
    uint32_t calls_len_g;
    uint32_t spans_off_g;
    uint32_t spans_len_g;
    uint32_t folds_off_g;
    uint32_t folds_len_g;
    uint32_t dsyms_off_g;
    uint32_t dsyms_len_g;
    uint32_t ihints_off_g;
    uint32_t ihints_len_g;
    uint32_t clenses_off_g;
    uint32_t clenses_len_g;
    uint32_t scopes_off_g;
    uint32_t scopes_len_g;
};

typedef struct LspCompOut_g LspCompOut_g;
struct LspCompOut_g {
    k_rref buf_g;
    k_rref l_off_g;
    k_rref l_len_g;
    k_rref d_off_g;
    k_rref d_len_g;
    k_rref dc_off_g;
    k_rref dc_len_g;
    k_rref kind_g;
    k_rref group_g;
};

typedef struct json_Node_g4 json_Node_g4;
typedef json_Node_g4 *o_json_Node_g4 K_ALIGN1;
typedef struct json_Number_g4 json_Number_g4;
struct json_Number_g4 {
    double value_g;
    int64_t int_g;
    uint8_t is_int_g;
    int64_t end_g;
};

typedef struct KpMode_g KpMode_g;
struct KpMode_g {
    uint8_t offline_g;
    uint8_t refresh_g;
    uint8_t write_g;
    uint8_t strict_g;
    uint8_t test_g;
    uint8_t vendor_g;
    uint8_t tree_g;
    uint8_t lsp_g;
};

typedef struct KpMeta_g KpMeta_g;
typedef KpMeta_g *r_KpMeta_g K_ALIGN1;
typedef struct KpCursor_g KpCursor_g;
typedef KpCursor_g *r_KpCursor_g K_ALIGN1;
typedef struct KpTaskTable_g KpTaskTable_g;
struct KpTaskTable_g {
    k_rref pool_g;
    k_rref tasks_g;
    k_rref deps_g;
    k_rref args_g;
    k_rref envs_g;
    k_rref oses_g;
    k_rref steps_g;
};

typedef struct KpSpan_g KpSpan_g;
struct KpSpan_g {
    int64_t off_g;
    int64_t len_g;
};

typedef struct KpDep_g KpDep_g;
typedef KpDep_g *r_KpDep_g K_ALIGN1;
typedef struct KpNode_g KpNode_g;
typedef KpNode_g *r_KpNode_g K_ALIGN1;
typedef struct KpChoice_g KpChoice_g;
typedef KpChoice_g *r_KpChoice_g K_ALIGN1;
typedef struct { KpNode_g *data; int64_t len; } sl_KpNode_g;

typedef struct { uint8_t len; uint8_t e[127]; } l127_u8;

typedef struct { uint16_t len; uint8_t e[4095]; } l4095_u8;

typedef struct { uint16_t len; uint8_t e[2047]; } l2047_u8;

typedef struct { uint8_t len; uint8_t e[255]; } l255_u8;

typedef struct { uint8_t len; uint8_t e[40]; } l40_u8;

typedef struct { uint8_t len; uint8_t e[64]; } l64_u8;

typedef struct { uint16_t len; uint8_t e[256]; } l256_u8;

struct KpNode_g {
    l127_u8 name_g;
    l4095_u8 path_g;
    l2047_u8 source_g;
    l255_u8 version_g;
    l40_u8 commit_g;
    l64_u8 digest_g;
    l256_u8 request_g;
    uint8_t is_root_g;
    uint8_t visible_g;
    uint8_t has_caps_g;
    uint32_t caps_mask_g;
};

typedef struct KpEdge_g KpEdge_g;
typedef struct { KpEdge_g *data; int64_t len; } sl_KpEdge_g;

struct KpEdge_g {
    int64_t parent_g;
    int64_t child_g;
    uint8_t dev_g;
    l255_u8 rule_g;
};

typedef struct LspPlace_g LspPlace_g;
struct LspPlace_g {
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t len_g;
};

typedef struct LspRawOcc_g LspRawOcc_g;
struct LspRawOcc_g {
    uint8_t kind_g;
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t len_g;
    AstSpan_g name_g;
    uint32_t nid_g;
    uint32_t tid_g;
    uint32_t decl_id_g;
    uint32_t sub_id_g;
    int32_t index_g;
    uint8_t callee_g;
    uint8_t is_var_g;
    uint32_t call_nid_g;
};

typedef struct LspOcc_g LspOcc_g;
struct LspOcc_g {
    uint8_t kind_g;
    uint8_t callee_g;
    uint8_t is_decl_g;
    uint8_t is_var_g;
    uint8_t is_builtin_use_g;
    int8_t sem_type_g;
    uint8_t sem_mods_g;
    uint32_t start_g;
    uint32_t len_g;
    LspStr_g name_g;
    int32_t def_file_g;
    uint32_t def_start_g;
    uint32_t def_len_g;
    LspStr_g hover_hdr_g;
    LspStr_g hover_extra_g;
    LspStr_g hover_doc_g;
};

typedef struct LspCall_g LspCall_g;
struct LspCall_g {
    uint32_t start_g;
    uint32_t end_g;
    uint8_t ufcs_g;
    uint16_t written_args_g;
    uint32_t sigs_off_g;
    uint16_t sigs_len_g;
    int16_t active_sig_g;
    int16_t builtin_base_g;
    uint8_t dyn_builtin_g;
};

typedef struct LspRawCall_g LspRawCall_g;
struct LspRawCall_g {
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t end_g;
    uint32_t call_nid_g;
    uint16_t written_args_g;
};

typedef struct LspLocated_g LspLocated_g;
struct LspLocated_g {
    uint8_t ok_g;
    int32_t snap_id_g;
    int32_t fileidx_g;
    int64_t f_idx_g;
    int64_t offset_g;
};

typedef struct LspCallGrp_g LspCallGrp_g;
typedef struct { LspCallGrp_g *data; int64_t len; } sl_LspCallGrp_g;

struct LspCallGrp_g {
    int32_t snap_id_g;
    int64_t fe_idx_g;
    int64_t f_idx_g;
};

typedef struct PlSpan_g PlSpan_g;
struct PlSpan_g {
    int64_t off_g;
    int64_t len_g;
};

typedef struct PlDeclPkg_g PlDeclPkg_g;
typedef struct { PlDeclPkg_g *data; int64_t len; } sl_PlDeclPkg_g;

struct PlDeclPkg_g {
    PlSpan_g name_g;
    PlSpan_g text_g;
    uint8_t ispath_g;
    PlSpan_g dir_g;
    PlSpan_g url_g;
    PlSpan_g ref_s_g;
    int64_t pkg_g;
    int64_t line_g;
};

typedef struct CliDiagBag_g CliDiagBag_g;
struct CliDiagBag_g {
    k_rref str_buf_g;
    k_rref diags_g;
    k_rref rels_g;
    k_rref fixes_g;
    k_rref warned_nul_g;
    k_rref detail_key_g;
    k_rref detail_json_g;
    r_i64 err_count_g;
};

typedef struct ShTc_g ShTc_g;
typedef ShTc_g *r_ShTc_g K_ALIGN1;
typedef struct ShBuildOpts_g ShBuildOpts_g;
struct ShBuildOpts_g {
    uint8_t debug_g;
    uint8_t verbose_g;
    uint8_t dryrun_g;
    uint8_t standalone_g;
    uint8_t shared_g;
    uint8_t offline_g;
    uint8_t wasi_g;
    uint8_t ape_g;
    int64_t opt_level_g;
    uint8_t lto_g;
    uint8_t native_cpu_g;
    uint8_t coverage_g;
    uint8_t instrument_runtime_g;
    int64_t split_c_g;
    int64_t jobs_g;
};

typedef struct KpTask_g KpTask_g;
typedef KpTask_g *r_KpTask_g K_ALIGN1;
typedef struct ShSpan_g ShSpan_g;
typedef struct { ShSpan_g *data; int64_t len; } sl_ShSpan_g;

struct ShSpan_g {
    int64_t start_g;
    int64_t end_g;
};

typedef struct crypto_Sha512_g6 crypto_Sha512_g6;
typedef crypto_Sha512_g6 *r_crypto_Sha512_g6 K_ALIGN1;
typedef struct ed25519_Point_g7 ed25519_Point_g7;
typedef struct ed25519_Fe_g7 ed25519_Fe_g7;
typedef struct { uint64_t e[4]; } a4_u64;

struct ed25519_Fe_g7 {
    a4_u64 v_g;
};

struct ed25519_Point_g7 {
    ed25519_Fe_g7 x_g;
    ed25519_Fe_g7 y_g;
    ed25519_Fe_g7 z_g;
    ed25519_Fe_g7 t_g;
};

typedef ed25519_Point_g7 *r_ed25519_Point_g7 K_ALIGN1;
typedef struct DapDecodedVal_g DapDecodedVal_g;
struct DapDecodedVal_g {
    DapSpan_g text_g;
    DapSpan_g type_name_g;
    int64_t child_ref_g;
    int64_t named_vars_g;
    int64_t indexed_vars_g;
    int64_t bytes_consumed_g;
};

typedef DapDecodedVal_g *r_DapDecodedVal_g K_ALIGN1;
typedef struct DapExprVal_g DapExprVal_g;
struct DapExprVal_g {
    int64_t kind_g;
    uint64_t addr_g;
    DapSpan_g type_id_g;
    uint8_t inline_bytes_g;
    uint8_t direct_pointee_g;
    int64_t iv_g;
    uint64_t uv_g;
    double fv_g;
    uint8_t bv_g;
    DapSpan_g sv_g;
    DapSpan_g enum_name_g;
    DapSpan_g variant_name_g;
    DapSpan_g type_name_g;
};

typedef struct DapWatchParser_g DapWatchParser_g;
typedef DapWatchParser_g *r_DapWatchParser_g K_ALIGN1;
typedef struct DapRefTarget_g DapRefTarget_g;
struct DapRefTarget_g {
    uint8_t ok_g;
    uint64_t target_addr_g;
    uint8_t is_null_g;
    uint8_t target_bytes_g;
    DapSpan_g target_type_g;
};

typedef DapExprVal_g *r_DapExprVal_g K_ALIGN1;
typedef struct DapArrayMeta_g DapArrayMeta_g;
struct DapArrayMeta_g {
    uint8_t ok_g;
    int64_t t_idx_g;
    uint64_t data_g;
    int64_t len_g;
};

typedef struct CliConfig_g CliConfig_g;
struct CliConfig_g {
    int64_t exe_o_g;
    int64_t exe_l_g;
    int64_t verb_o_g;
    int64_t verb_l_g;
    int64_t outname_o_g;
    int64_t outname_l_g;
    int64_t header_o_g;
    int64_t header_l_g;
    int64_t dmap_o_g;
    int64_t dmap_l_g;
    int64_t natvis_o_g;
    int64_t natvis_l_g;
    int64_t stdlib_o_g;
    int64_t stdlib_l_g;
    int64_t dumpfile_o_g;
    int64_t dumpfile_l_g;
    int64_t diagfile_o_g;
    int64_t diagfile_l_g;
    int64_t ccreq_o_g;
    int64_t ccreq_l_g;
    int64_t build_exe_o_g;
    int64_t build_exe_l_g;
    int64_t cdefines_o_g;
    int64_t cdefines_l_g;
    int64_t includes_o_g;
    int64_t includes_l_g;
    int64_t embed_dirs_o_g;
    int64_t embed_dirs_l_g;
    int64_t progargs_o_g;
    int64_t progargs_l_g;
    int64_t ext_opts_o_g;
    int64_t ext_opts_l_g;
    int64_t claims_only_o_g;
    int64_t claims_only_l_g;
    int64_t verify_solver_o_g;
    int64_t verify_solver_l_g;
    int64_t verify_freeze_o_g;
    int64_t verify_freeze_l_g;
    int64_t verify_chkfrz_o_g;
    int64_t verify_chkfrz_l_g;
    int64_t verify_repro_o_g;
    int64_t verify_repro_l_g;
    int64_t verify_bmc_o_g;
    int64_t verify_bmc_l_g;
    int64_t verify_sarif_o_g;
    int64_t verify_sarif_l_g;
    int64_t verify_cert_o_g;
    int64_t verify_cert_l_g;
    int64_t verify_chkcert_o_g;
    int64_t verify_chkcert_l_g;
    int64_t verify_smt2_o_g;
    int64_t verify_smt2_l_g;
    int64_t query_sub_o_g;
    int64_t query_sub_l_g;
    int64_t query_tgt_o_g;
    int64_t query_tgt_l_g;
    int64_t query_store_o_g;
    int64_t query_store_l_g;
    int64_t verify_timeout_ms_g;
    int64_t verify_unwind_g;
    uint8_t verify_no_cache_g;
    uint8_t verify_replay_g;
    uint8_t verify_no_mutant_g;
    uint8_t verify_bmc_mode_g;
    uint8_t verify_cross_chk_g;
    uint8_t verify_profile_g;
    uint8_t dump_g;
    uint8_t dumpdocs_g;
    uint8_t tokens_g;
    uint8_t parseonly_g;
    uint8_t specs_g;
    uint8_t nocgen_g;
    uint8_t roundtrip_g;
    uint8_t multitest_g;
    uint8_t nobce_g;
    uint8_t bcetest_g;
    uint8_t bcelines_g;
    uint8_t norfcheck_g;
    uint8_t noelide_g;
    uint8_t norestrict_g;
    uint8_t stacks_g;
    uint8_t stats_g;
    uint8_t claims_mode_g;
    uint8_t claims_json_g;
    uint8_t claims_fail_ffi_g;
    uint8_t verify_mode_g;
    uint8_t query_mode_g;
    uint8_t mc_fb_report_g;
    uint8_t mc_fb_json_g;
    uint8_t jit_g;
    uint8_t standalone_g;
    uint8_t shared_g;
    uint8_t library_g;
    uint8_t wasi_g;
    uint8_t ape_g;
    uint8_t lto_g;
    uint8_t native_cpu_g;
    uint8_t coverage_g;
    uint8_t native_backend_g;
    uint8_t native_target_g;
    uint8_t debug_g;
    uint8_t verbose_g;
    uint8_t dryrun_g;
    uint8_t jsondiag_g;
    uint8_t use_color_g;
    uint8_t msgs_to_stderr_g;
    int64_t optlevel_g;
    int64_t fetch_mode_g;
    uint8_t locked_g;
    uint8_t project_test_g;
    int64_t split_c_g;
    ShBuildOpts_g buildopts_g;
};

struct ShTc_g {
    int64_t name_o_g;
    int64_t name_l_g;
    int64_t style_o_g;
    int64_t style_l_g;
    int64_t cc_o_g;
    int64_t cc_l_g;
    int64_t cxx_o_g;
    int64_t cxx_l_g;
    int64_t ver_o_g;
    int64_t ver_l_g;
    int64_t desc_o_g;
    int64_t desc_l_g;
    int64_t id_o_g;
    int64_t id_l_g;
    int64_t how_o_g;
    int64_t how_l_g;
    int64_t banner_o_g;
    int64_t banner_l_g;
};

typedef struct ProgPackage_g ProgPackage_g;
struct ProgPackage_g {
    AstSpan_g name_g;
    AstSpan_g root_g;
    uint8_t is_stdlib_g;
    uint8_t main_thread_only_g;
    uint8_t has_caps_g;
    uint32_t caps_mask_g;
};

typedef struct ProgDylib_g ProgDylib_g;
struct ProgDylib_g {
    int32_t pkg_g;
    AstSpan_g name_g;
    AstSpan_g any_g;
    AstSpan_g onwindows_g;
    AstSpan_g onmacos_g;
    AstSpan_g onlinux_g;
};

typedef struct ProgQueueItem_g ProgQueueItem_g;
struct ProgQueueItem_g {
    AstSpan_g path_g;
    int32_t pkg_g;
    int32_t imp_fileidx_g;
    uint32_t imp_line_g;
    uint32_t imp_col_g;
    uint32_t imp_end_ln_g;
    uint32_t imp_end_col_g;
};

typedef struct ProgFile_g ProgFile_g;
struct ProgFile_g {
    AstSpan_g path_g;
    int32_t pkg_g;
    int32_t rank_g;
    uint32_t imp_off_g;
    uint32_t imp_len_g;
};

typedef struct AstImport_g AstImport_g;
struct AstImport_g {
    AstSpan_g path_g;
    AstSpan_g source_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    uint8_t relative_g;
};

struct ParseState_g {
    int64_t pos_g;
    uint8_t shr_half_g;
    int32_t fileidx_g;
    uint8_t record_roles_g;
    uint8_t no_struct_lit_g;
    uint8_t constcond_g;
    uint8_t stmt_level_g;
    uint8_t stmt_ended_g;
    uint8_t forbindtype_g;
    uint8_t declseen_g;
    uint8_t has_top_stmt_g;
    uint8_t eoferror_g;
    int32_t tentative_g;
    int32_t depth_g;
    uint32_t curfn_g;
    uint32_t top_main_g;
    uint32_t cur_top_block_g;
    uint32_t top_root_blk_g;
    uint32_t pendingdot_g;
    int64_t using_anon_seq_g;
    uint32_t default_fn_flags_g;
    uint8_t default_has_needs_g;
    uint32_t default_caps_mask_g;
    AstSpan_g filens_g;
    AstSpan_g curns_g;
    uint8_t failed_g;
    AstSpan_g err_msg_g;
    uint32_t err_line_g;
    uint32_t err_col_g;
    uint32_t err_end_line_g;
    uint32_t err_end_col_g;
};

typedef struct LexSpan_g LexSpan_g;
struct LexSpan_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct LexStrMeta_g LexStrMeta_g;
struct LexStrMeta_g {
    uint32_t str_off_g;
    uint32_t str_len_g;
    uint32_t end_line_g;
    uint32_t end_line_off_g;
};

typedef struct LexErr_g LexErr_g;
struct LexErr_g {
    uint32_t msg_off_g;
    uint32_t msg_len_g;
    uint32_t line_g;
    uint32_t line_off_g;
    uint32_t caret_g;
    uint32_t tok_off_g;
    uint32_t tok_len_g;
};

typedef struct { uint8_t e[24]; } a24_u8;

typedef struct AstNsAlias_g AstNsAlias_g;
struct AstNsAlias_g {
    AstSpan_g name_g;
    AstSpan_g target_g;
    int32_t fileidx_g;
    uint32_t target_line_g;
    uint32_t target_col_g;
};

typedef struct AstEnum_g AstEnum_g;
struct AstEnum_g {
    AstSpan_g name_g;
    AstSpan_g ns_g;
    AstSpan_g qname_g;
    AstSpan_g doc_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    int32_t fileidx_g;
    uint8_t broken_g;
    uint32_t generics_off_g;
    uint32_t generics_len_g;
    uint32_t vars_off_g;
    uint32_t vars_len_g;
    uint32_t decos_off_g;
    uint32_t decos_len_g;
    uint8_t is_fails_res_g;
    uint8_t fails_is_void_g;
    uint32_t fails_err_enum_g;
    uint32_t fails_ok_ty_g;
    uint32_t fails_off_g;
    uint32_t fails_len_g;
};

typedef struct AstAlias_g AstAlias_g;
struct AstAlias_g {
    AstSpan_g name_g;
    AstSpan_g ns_g;
    AstSpan_g qname_g;
    AstSpan_g doc_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    int32_t fileidx_g;
    uint32_t type_id_g;
    uint32_t where_expr_g;
};

typedef struct AstNameEntry_g AstNameEntry_g;
struct AstNameEntry_g {
    AstSpan_g ns_g;
    AstSpan_g name_g;
};

typedef struct AstVarDeclData_g AstVarDeclData_g;
struct AstVarDeclData_g {
    uint32_t names_off_g;
    uint32_t names_len_g;
    uint32_t destruct_off_g;
    uint32_t destruct_len_g;
    uint32_t inits_off_g;
    uint32_t inits_len_g;
    uint32_t type_id_g;
    AstSpan_g doc_g;
};

typedef struct AstDiag_g AstDiag_g;
struct AstDiag_g {
    AstSpan_g msg_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    uint8_t is_warn_g;
    uint32_t rel_off_g;
    uint32_t rel_len_g;
    uint32_t fix_off_g;
    uint32_t fix_len_g;
};

typedef struct AstGenericParam_g AstGenericParam_g;
struct AstGenericParam_g {
    AstSpan_g name_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t bound_g;
};

typedef struct TokRoleRec_g TokRoleRec_g;
struct TokRoleRec_g {
    uint32_t off_g;
    uint16_t role_g;
    uint16_t _pad_g;
};

typedef struct AstLoopInvRange_g AstLoopInvRange_g;
struct AstLoopInvRange_g {
    uint32_t invs_off_g;
    uint32_t invs_len_g;
};

typedef struct AstParam_g AstParam_g;
struct AstParam_g {
    AstSpan_g name_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t type_id_g;
    uint32_t default_val_g;
    uint8_t is_var_g;
    uint8_t borrows_g;
};

typedef struct { AstParam_g *data; int64_t len; } sl_AstParam_g;

typedef struct AstForData_g AstForData_g;
struct AstForData_g {
    AstSpan_g var_name_g;
    AstSpan_g idx_name_g;
    uint32_t var_type_g;
    uint32_t idx_type_g;
    uint32_t iter_g;
    uint32_t body_g;
    uint32_t invs_off_g;
    uint32_t invs_len_g;
};

typedef struct AstMatchArm_g AstMatchArm_g;
struct AstMatchArm_g {
    uint8_t is_wildcard_g;
    uint8_t byref_g;
    uint8_t generated_g;
    uint8_t is_slice_pat_g;
    uint8_t has_rest_g;
    uint32_t items_off_g;
    uint32_t items_len_g;
    AstSpan_g binder_g;
    uint32_t guard_expr_g;
    uint32_t body_g;
    uint32_t expansion_g;
};

typedef struct AstStructLitData_g AstStructLitData_g;
struct AstStructLitData_g {
    uint32_t type_id_g;
    AstSpan_g implicit_variant_g;
    uint32_t inits_off_g;
    uint32_t inits_len_g;
    uint32_t spread_g;
};

typedef struct AstFieldInit_g AstFieldInit_g;
struct AstFieldInit_g {
    AstSpan_g name_g;
    uint32_t val_g;
    int32_t ebind_g;
    uint32_t accessor_owner_g;
    uint8_t from_default_g;
};

typedef struct { AstSpan_g *data; int64_t len; } sl_AstSpan_g;

typedef struct AstConstForData_g AstConstForData_g;
struct AstConstForData_g {
    uint32_t names_off_g;
    uint32_t names_len_g;
    uint32_t bindings_off_g;
    uint32_t bindings_len_g;
    uint32_t types_off_g;
    uint32_t types_len_g;
    uint32_t constants_off_g;
    uint32_t constants_len_g;
    AstSpan_g deco_ns_g;
    uint32_t body_g;
    uint32_t inits_off_g;
    uint32_t inits_len_g;
    uint32_t arms_off_g;
    uint32_t arms_len_g;
};

typedef struct AstConstIfBranch_g AstConstIfBranch_g;
struct AstConstIfBranch_g {
    uint32_t cond_g;
    uint32_t body_g;
    uint32_t inits_off_g;
    uint32_t inits_len_g;
    uint32_t arms_off_g;
    uint32_t arms_len_g;
};

typedef struct { AstPatItem_g *data; int64_t len; } sl_AstPatItem_g;

typedef struct { AstMatchArm_g *data; int64_t len; } sl_AstMatchArm_g;

typedef struct { AstConstIfBranch_g *data; int64_t len; } sl_AstConstIfBranch_g;

typedef struct { AstFieldInit_g *data; int64_t len; } sl_AstFieldInit_g;

typedef struct AstField_g AstField_g;
struct AstField_g {
    AstSpan_g name_g;
    AstSpan_g doc_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t type_id_g;
    uint32_t default_val_g;
    uint32_t decos_off_g;
    uint32_t decos_len_g;
    int64_t pad_size_g;
    uint8_t is_const_g;
    uint8_t is_readonly_g;
    uint8_t is_pad_g;
};

typedef struct { AstField_g *data; int64_t len; } sl_AstField_g;

typedef struct AstFunValData_g AstFunValData_g;
struct AstFunValData_g {
    uint32_t params_off_g;
    uint32_t params_len_g;
    uint32_t body_g;
};

typedef struct { AstGenericParam_g *data; int64_t len; } sl_AstGenericParam_g;

typedef struct AstDecoApp_g AstDecoApp_g;
struct AstDecoApp_g {
    uint32_t type_id_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t args_off_g;
    uint32_t args_len_g;
};

typedef struct { AstDecoApp_g *data; int64_t len; } sl_AstDecoApp_g;

typedef struct AstVariant_g AstVariant_g;
struct AstVariant_g {
    AstSpan_g name_g;
    AstSpan_g doc_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t fields_off_g;
    uint32_t fields_len_g;
    uint8_t has_payload_g;
};

typedef struct { AstVariant_g *data; int64_t len; } sl_AstVariant_g;

typedef struct CloneFnMap_g CloneFnMap_g;
struct CloneFnMap_g {
    uint32_t from_fn_g;
    uint32_t to_fn_g;
};

typedef struct ExpansionArg_g ExpansionArg_g;
struct ExpansionArg_g {
    int32_t binding_g;
    uint32_t value_g;
    uint32_t type_id_g;
    uint32_t owner_g;
    AstSpan_g field_g;
    AstSpan_g variant_g;
    uint8_t nominal_g;
};

typedef struct EbEntry_g EbEntry_g;
struct EbEntry_g {
    AstSpan_g name_g;
    int32_t id_g;
    uint8_t is_accessor_g;
    uint8_t is_type_g;
};

typedef struct ResSymSlot_g ResSymSlot_g;
struct ResSymSlot_g {
    AstSpan_g ns_g;
    AstSpan_g name_g;
    uint32_t decl_id_g;
    uint8_t kind_g;
};

typedef struct TcStructInst_g TcStructInst_g;
struct TcStructInst_g {
    uint32_t st_id_g;
    uint32_t next_inst_g;
    uint32_t canon_tid_g;
    uint32_t args_off_g;
    uint32_t args_len_g;
    uint32_t ftypes_off_g;
    uint32_t ftypes_len_g;
    uint32_t reached_off_g;
    uint32_t reached_len_g;
    uint32_t onearr_off_g;
    uint32_t onearr_len_g;
    uint32_t gselems_off_g;
    uint32_t gselems_len_g;
    uint32_t refpts_off_g;
    uint32_t refpts_len_g;
    uint8_t sclass_g;
    uint8_t flat_g;
    uint8_t owns_g;
    uint8_t validated_g;
    uint8_t failed_g;
    uint8_t frameobj_g;
    uint8_t reached_ready_g;
    uint8_t onearr_ready_g;
    uint8_t gselems_ready_g;
    uint8_t refpts_ready_g;
};

typedef struct TcFrame_g TcFrame_g;
struct TcFrame_g {
    uint32_t fn_id_g;
    uint32_t spec_id_g;
    uint32_t lex_spec_g;
    int32_t lex_frame_g;
    int32_t lex_var_limit_g;
    int32_t decl_scope_serial_g;
    uint32_t decl_fns_off_g;
    uint32_t decl_fns_len_g;
    uint8_t has_decl_fns_g;
    int32_t scope_base_g;
    int32_t var_base_g;
    int32_t arg_base_g;
    int32_t arg_len_g;
    int32_t call_fileidx_g;
    uint32_t call_line_g;
    uint32_t call_col_g;
    uint32_t call_end_line_g;
    uint32_t call_end_col_g;
    uint32_t call_node_g;
    uint8_t isfunval_g;
    uint8_t isdefault_g;
    uint8_t tailvalue_g;
    uint8_t has_return_g;
    uint32_t default_fn_g;
    int32_t default_param_g;
    uint32_t default_field_g;
    uint32_t default_lit_g;
    uint32_t default_owner_g;
    int32_t cycle_calls_g;
    uint32_t cycle_call_g;
    int32_t exits_idx_g;
    AstSpan_g expansiontrace_g;
};

typedef struct TcRootArg_g TcRootArg_g;
struct TcRootArg_g {
    int32_t cls_g;
    int32_t depth_g;
    int32_t depthkey_g;
    int32_t owner_param_g;
    int32_t owner_field_g;
    uint16_t flags_g;
    uint8_t ru_mode_g;
    uint32_t pool_g;
    uint32_t caller_root_g;
    uint32_t gselems_off_g;
    uint32_t gselems_len_g;
    uint32_t onearr_off_g;
    uint32_t onearr_len_g;
    uint32_t via_head_g;
};

typedef struct TcRootVia_g TcRootVia_g;
struct TcRootVia_g {
    uint32_t spec_id_g;
    int32_t param_idx_g;
    uint32_t next_g;
};

typedef struct TcBorrowedCallable_g TcBorrowedCallable_g;
struct TcBorrowedCallable_g {
    uint32_t root_g;
    uint32_t env_ty_g;
    uint32_t at_node_g;
};

typedef struct TcPairSlot_g TcPairSlot_g;
struct TcPairSlot_g {
    uint64_t key_g;
    uint8_t val_g;
};

typedef struct TcFnValBind_g TcFnValBind_g;
struct TcFnValBind_g {
    AstSpan_g name_g;
    uint32_t fn_id_g;
    uint32_t fv_node_g;
    uint32_t lex_spec_g;
    int32_t lex_frame_g;
    int32_t depth_g;
    uint32_t set_off_g;
    uint32_t set_len_g;
};

typedef struct TcBind_g TcBind_g;
struct TcBind_g {
    AstSpan_g name_g;
    uint32_t type_id_g;
};

typedef struct AstDiagRelated_g AstDiagRelated_g;
struct AstDiagRelated_g {
    AstSpan_g msg_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
};

typedef struct TcPathEntry_g TcPathEntry_g;
struct TcPathEntry_g {
    uint32_t node_g;
    int32_t frame_g;
    int32_t pos_g;
};

typedef struct TcOuterFn_g TcOuterFn_g;
struct TcOuterFn_g {
    uint32_t fn_id_g;
    uint32_t env_spec_g;
    int32_t env_frame_g;
    int32_t scope_serial_g;
    int32_t order_g;
    int32_t var_limit_g;
    uint8_t declared_g;
};

typedef struct TcEnumInst_g TcEnumInst_g;
struct TcEnumInst_g {
    uint32_t en_id_g;
    uint32_t next_inst_g;
    uint32_t canon_tid_g;
    uint32_t args_off_g;
    uint32_t args_len_g;
    uint32_t vft_off_g;
    uint32_t vft_len_g;
    uint32_t vbuilt_off_g;
    uint8_t varclass_g;
    uint8_t allfixed_g;
    uint8_t selfrel_g;
    uint8_t flat_g;
    uint8_t validated_g;
    uint8_t failed_g;
};

typedef struct TcLaterPointee_g TcLaterPointee_g;
struct TcLaterPointee_g {
    uint32_t type_id_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t chain_off_g;
    uint32_t chain_len_g;
};

typedef struct TcFieldRunRef_g TcFieldRunRef_g;
struct TcFieldRunRef_g {
    uint32_t fields_off_g;
    uint32_t fields_len_g;
    uint32_t ftypes_off_g;
};

typedef struct TcGlobalSnap_g TcGlobalSnap_g;
struct TcGlobalSnap_g {
    uint32_t vid_g;
    uint32_t flags_g;
    uint32_t narrowed_g;
};

typedef struct TcBlockPos_g TcBlockPos_g;
struct TcBlockPos_g {
    uint32_t blk_node_g;
    int32_t scope_idx_g;
    uint32_t idx_g;
};

typedef struct TcDeclSite_g TcDeclSite_g;
struct TcDeclSite_g {
    uint32_t env_spec_g;
    uint32_t fn_id_g;
    uint32_t fns_off_g;
    uint32_t fns_len_g;
};

typedef struct TcGrowLog_g TcGrowLog_g;
struct TcGrowLog_g {
    uint32_t at_node_g;
    uint32_t root_g;
    uint8_t exact_g;
    uint8_t is_shrink_g;
    AstSpan_g what_g;
    uint32_t arr_ty_g;
};

typedef struct TcShrinkEntry_g TcShrinkEntry_g;
struct TcShrinkEntry_g {
    uint8_t kind_g;
    uint8_t balance_g;
    int32_t param_idx_g;
    uint32_t ext_vid_g;
    uint32_t bound_ty_g;
    uint32_t next_g;
};

typedef struct TcStoreEvent_g TcStoreEvent_g;
struct TcStoreEvent_g {
    uint32_t container_g;
    uint32_t next_container_g;
    uint32_t root_g;
    uint32_t src_g;
    uint32_t pointee_g;
    uint32_t reached_g;
    uint32_t at_node_g;
    uint16_t flags_g;
};

typedef struct TcRetRoot_g TcRetRoot_g;
struct TcRetRoot_g {
    TcRoots_g roots_g;
    int32_t held_param_g;
    uint8_t flags_g;
};

typedef struct TcEnvRead_g TcEnvRead_g;
struct TcEnvRead_g {
    uint32_t vid_g;
    uint8_t assigned_g;
    uint8_t maybeassigned_g;
    uint32_t narrowed_g;
    uint8_t refrootknown_g;
    TcProv_g ref_prov_g;
    TcRoots_g contents_g;
    uint8_t contentbyteview_g;
    uint8_t slotref_g;
    uint8_t exit_assigned_g;
    uint8_t exit_maybe_g;
    uint8_t exit_refrootknown_g;
    TcProv_g exit_ref_prov_g;
    TcRoots_g exit_contents_g;
    uint8_t exit_contentbyteview_g;
    uint8_t exit_slotref_g;
    uint32_t next_g;
};

typedef struct TcNamedRetUse_g TcNamedRetUse_g;
struct TcNamedRetUse_g {
    uint32_t spec_id_g;
    uint32_t at_node_g;
    uint32_t vid_g;
};

typedef struct { TcPairSlot_g *data; int64_t len; } sl_TcPairSlot_g;

typedef struct TcLoopPass_g TcLoopPass_g;
struct TcLoopPass_g {
    int32_t scope_depth_g;
    int64_t first_store_g;
    int64_t pass_store_g;
    uint8_t settled_g;
    uint8_t changed_g;
    uint8_t deferred_g;
};

typedef struct TcLitAdapt_g TcLitAdapt_g;
struct TcLitAdapt_g {
    uint32_t spec_id_g;
    uint32_t param_g;
    uint32_t type_id_g;
    uint32_t line_g;
};

typedef struct TcShrinkTarget_g TcShrinkTarget_g;
struct TcShrinkTarget_g {
    uint32_t root_g;
    uint8_t bound_g;
    uint8_t viaclass_g;
};

typedef struct TcPendingTaskBox_g TcPendingTaskBox_g;
struct TcPendingTaskBox_g {
    uint32_t nid_g;
    uint32_t src_ty_g;
    uint32_t dst_ty_g;
};

typedef struct AstDiagFix_g AstDiagFix_g;
struct AstDiagFix_g {
    AstSpan_g title_g;
    AstSpan_g replacement_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
};

typedef struct TcPendingWarn_g TcPendingWarn_g;
struct TcPendingWarn_g {
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    AstSpan_g msg_g;
    int32_t cast_fidx_g;
    uint32_t cast_line_g;
    uint32_t cast_col_g;
    uint8_t redundant_g;
    int32_t dep_fidx_g;
    uint32_t dep_line_g;
    uint32_t dep_col_g;
    uint32_t fix_line_g;
    uint32_t fix_col_g;
};

typedef struct { TcRoots_g *data; int64_t len; } sl_TcRoots_g;

typedef struct TcRelStore_g TcRelStore_g;
struct TcRelStore_g {
    uint32_t src_root_g;
    uint32_t dst_root_g;
    int32_t result_g;
    uint32_t next_g;
};

typedef struct TcWarnKey_g TcWarnKey_g;
struct TcWarnKey_g {
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    AstSpan_g msg_g;
};

typedef struct TcToFloat_g TcToFloat_g;
struct TcToFloat_g {
    uint32_t nid_g;
    uint32_t from_ty_g;
    uint32_t flt_ty_g;
};

typedef struct TcLaterEntry_g TcLaterEntry_g;
struct TcLaterEntry_g {
    uint32_t node_g;
    int32_t frame_idx_g;
};

typedef struct TcGlobalShrink_g TcGlobalShrink_g;
struct TcGlobalShrink_g {
    uint32_t at_node_g;
    AstSpan_g op_text_g;
    uint32_t vd_g;
    uint32_t bound_ty_g;
};

typedef struct TcHeldEntry_g TcHeldEntry_g;
struct TcHeldEntry_g {
    uint32_t node_g;
    uint32_t loop_node_g;
    uint32_t loop_vid_g;
    TcVal_g val_g;
    uint8_t flags_g;
    int8_t render_bi_g;
};

typedef struct TcLiveView_g TcLiveView_g;
struct TcLiveView_g {
    TcProv_g prov_g;
    uint32_t pointee_g;
    uint8_t flags_g;
};

typedef struct TcOrderKill_g TcOrderKill_g;
struct TcOrderKill_g {
    int32_t param_idx_g;
    AstSpan_g path_g;
};

typedef struct TcShrinkOrder_g TcShrinkOrder_g;
struct TcShrinkOrder_g {
    int32_t param_idx_g;
    uint32_t ext_vid_g;
    uint32_t bound_ty_g;
    uint32_t before_g;
    uint32_t kills_off_g;
    uint32_t kills_len_g;
    uint32_t next_g;
};

typedef struct TcGrowEntry_g TcGrowEntry_g;
struct TcGrowEntry_g {
    uint8_t kind_g;
    int32_t param_idx_g;
    uint32_t ext_vid_g;
    uint32_t arr_ty_g;
    uint32_t next_g;
};

typedef struct TcGrowConflict_g TcGrowConflict_g;
struct TcGrowConflict_g {
    uint32_t at_node_g;
    uint32_t spec_id_g;
    uint32_t grown_g;
    uint32_t built_g;
    AstSpan_g msg_g;
};

typedef struct TcScopeDynTask_g TcScopeDynTask_g;
struct TcScopeDynTask_g {
    uint32_t scope_nid_g;
    uint32_t spec_id_g;
};

typedef struct TcRebindNode_g TcRebindNode_g;
struct TcRebindNode_g {
    uint32_t vid_g;
    uint32_t next_g;
};

typedef struct TcNeed_g TcNeed_g;
struct TcNeed_g {
    uint32_t spec_id_g;
    uint32_t target_spec_g;
};

typedef struct TcNeedStep_g TcNeedStep_g;
struct TcNeedStep_g {
    uint32_t fn_id_g;
    uint32_t spec_id_g;
};

typedef struct TcFrameExit_g TcFrameExit_g;
struct TcFrameExit_g {
    uint32_t vars_off_g;
    uint32_t vars_len_g;
    uint8_t reached_g;
};

typedef struct TcOuterExit_g TcOuterExit_g;
struct TcOuterExit_g {
    uint32_t target_spec_g;
    uint32_t vars_off_g;
    uint32_t vars_len_g;
    uint32_t next_g;
};

typedef struct { int32_t e[64]; } a64_i32;

typedef struct TcFlowEntry_g TcFlowEntry_g;
struct TcFlowEntry_g {
    uint32_t vid_g;
    uint8_t flags_g;
    uint32_t narrowed_g;
};

typedef struct TcNarrowSave_g TcNarrowSave_g;
struct TcNarrowSave_g {
    uint32_t vid_g;
    uint32_t prev_ty_g;
    uint32_t new_ty_g;
};

typedef struct TcCondRebind_g TcCondRebind_g;
struct TcCondRebind_g {
    uint32_t nid_g;
    uint32_t vid_g;
};

typedef struct { uint32_t e[48]; } a48_u32;

typedef struct TcDeferMention_g TcDeferMention_g;
struct TcDeferMention_g {
    uint32_t defer_nid_g;
    uint32_t vid_g;
};

typedef struct { int64_t e[42]; } a42_i64;

typedef struct TcMatchRange_g TcMatchRange_g;
struct TcMatchRange_g {
    int64_t lo_g;
    int64_t hi_g;
};

typedef struct TcTaskLoanRoot_g TcTaskLoanRoot_g;
struct TcTaskLoanRoot_g {
    uint32_t vid_g;
    TcRoots_g roots_g;
};

struct TcSpecPlan_g {
    int64_t roots_g;
    int64_t narrow_g;
    uint8_t check_body_g;
};

typedef struct TcLitCheck_g TcLitCheck_g;
struct TcLitCheck_g {
    uint32_t spec_id_g;
    uint32_t param_g;
    int64_t ival_g;
    uint8_t uns_g;
    uint32_t at_g;
};

typedef struct TcLitFlow_g TcLitFlow_g;
struct TcLitFlow_g {
    uint32_t from_spec_g;
    uint32_t from_param_g;
    uint32_t to_spec_g;
    uint32_t to_param_g;
};

typedef struct TcCycleSnap_g TcCycleSnap_g;
struct TcCycleSnap_g {
    uint32_t retroots_off_g;
    uint32_t retroots_len_g;
    uint32_t cls_stores_off_g;
    uint32_t cls_stores_len_g;
    uint32_t shrink_head_g;
    uint32_t lshrink_head_g;
    uint32_t sorder_head_g;
    uint32_t grow_head_g;
    uint32_t relstore_head_g;
    uint32_t rebind_head_g;
    uint8_t never_returns_g;
};

typedef struct TcClassUse_g TcClassUse_g;
struct TcClassUse_g {
    TcRoots_g roots_g;
    uint32_t src_g;
    uint8_t byteview_g;
    uint32_t next_g;
};

typedef struct TcShrinkHit_g TcShrinkHit_g;
struct TcShrinkHit_g {
    uint32_t root_g;
    uint32_t bound_ty_g;
    uint32_t arr_ty_g;
    uint8_t growonly_g;
    uint8_t balance_g;
    uint8_t may_word_g;
    uint32_t order_id_g;
    uint8_t viaclass_g;
};

typedef struct TcTaskBox_g TcTaskBox_g;
struct TcTaskBox_g {
    uint32_t nid_g;
    uint32_t child_sp_g;
    uint32_t erased_sp_g;
};

typedef struct TcFmtArg_g TcFmtArg_g;
struct TcFmtArg_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct TcBlob_g TcBlob_g;
struct TcBlob_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct TcQueueRecv_g TcQueueRecv_g;
struct TcQueueRecv_g {
    uint32_t type_id_g;
    uint32_t call_id_g;
};

typedef struct TcScopeResizeRun_g TcScopeResizeRun_g;
struct TcScopeResizeRun_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct TcIdRun_g TcIdRun_g;
struct TcIdRun_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct TcTaskArgRoot_g TcTaskArgRoot_g;
struct TcTaskArgRoot_g {
    uint32_t arg_node_g;
    uint32_t type_id_g;
    TcRoots_g roots_g;
    int32_t field_g;
};

typedef TcOverloadMatch_g *r_TcOverloadMatch_g K_ALIGN1;
typedef struct TcCastTally_g TcCastTally_g;
struct TcCastTally_g {
    int32_t fidx_g;
    uint32_t line_g;
    uint32_t col_g;
    int32_t first_g;
    uint8_t needed_g;
    uint8_t state_g;
};

typedef struct TcRfOwner_g TcRfOwner_g;
struct TcRfOwner_g {
    uint32_t vid_g;
    int32_t scope_g;
    int32_t cleanup_g;
    int32_t err_cleanup_g;
    uint8_t moved_g;
};

typedef struct TcRfTaskOwner_g TcRfTaskOwner_g;
struct TcRfTaskOwner_g {
    uint32_t ctrl_g;
    uint32_t slot_g;
    int32_t scope_g;
    int32_t cleanup_g;
    int32_t err_cleanup_g;
    uint8_t moved_g;
};

typedef struct TcRfJump_g TcRfJump_g;
struct TcRfJump_g {
    int32_t scope_g;
    uint8_t is_loop_g;
    uint8_t moves_result_g;
    TcRfFlow_g entry_g;
    TcRfFlow_g exits_g;
};

typedef struct TcRfSlot_g TcRfSlot_g;
struct TcRfSlot_g {
    uint32_t ctrl_g;
    uint32_t slot_g;
};

typedef struct TlGtrEdge_g TlGtrEdge_g;
struct TlGtrEdge_g {
    uint32_t owner_g;
    uint8_t follows_g;
    int32_t next_g;
};

typedef struct TlSavedBorrow_g TlSavedBorrow_g;
struct TlSavedBorrow_g {
    uint32_t type_id_g;
    TcRoots_g roots_g;
    int32_t field_g;
    uint32_t local_g;
    int32_t operand_g;
};

typedef struct TcTaskSlotLoan_g TcTaskSlotLoan_g;
struct TcTaskSlotLoan_g {
    uint32_t owner_g;
    int32_t field_g;
    uint32_t local_g;
    int32_t operand_g;
    uint32_t type_id_g;
    uint8_t graph_g;
};

typedef struct TlStep_g TlStep_g;
struct TlStep_g {
    uint32_t read_head_g;
    uint32_t write_head_g;
    uint32_t live_head_g;
    uint32_t next_head_g;
    uint32_t pred_head_g;
};

typedef struct TlSusp_g TlSusp_g;
struct TlSusp_g {
    uint32_t call_nid_g;
    uint32_t point_g;
};

typedef struct TlU32_g TlU32_g;
struct TlU32_g {
    uint32_t val_g;
    uint32_t next_g;
};

typedef struct TcTaskOperand_g TcTaskOperand_g;
struct TcTaskOperand_g {
    uint32_t nid_g;
    uint32_t type_id_g;
};

typedef struct TlOp_g TlOp_g;
struct TlOp_g {
    uint32_t nid_g;
    uint32_t tid_g;
};

typedef struct TlJump_g TlJump_g;
struct TlJump_g {
    uint32_t on_break_g;
    uint32_t on_continue_g;
    int64_t defers_g;
    uint8_t is_loop_g;
};

typedef struct OptInlineInfo_g OptInlineInfo_g;
struct OptInlineInfo_g {
    int32_t nodecount_g;
    int32_t nest_g;
    uint8_t flags_g;
};

typedef struct TcFvRemap_g TcFvRemap_g;
struct TcFvRemap_g {
    uint32_t from_vid_g;
    uint32_t to_vid_g;
};

typedef struct BceEffects_g BceEffects_g;
struct BceEffects_g {
    uint32_t p_off_g;
    uint32_t p_len_g;
    uint32_t ip_off_g;
    uint32_t ip_len_g;
    uint32_t v_off_g;
    uint32_t v_len_g;
    uint32_t iv_off_g;
    uint32_t iv_len_g;
    uint8_t opaque_g;
    uint8_t intopaque_g;
};

typedef struct BceSiteRec_g BceSiteRec_g;
struct BceSiteRec_g {
    int32_t seen_g;
    uint8_t viable_g;
    uint32_t c_off_g;
    uint32_t c_len_g;
};

typedef struct BceIntNode_g BceIntNode_g;
struct BceIntNode_g {
    int32_t val_g;
    int32_t next_g;
};

typedef struct BceKeptCheck_g BceKeptCheck_g;
struct BceKeptCheck_g {
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    AstSpan_g why_g;
    AstSpan_g msg_g;
};

typedef struct BcePlace_g BcePlace_g;
struct BcePlace_g {
    uint32_t rootv_g;
    uint32_t path_off_g;
    uint32_t path_len_g;
    uint32_t ultv_g;
    uint8_t ultkind_g;
    uint8_t refcrossed_g;
    uint8_t readsref_g;
    uint8_t lenmut_g;
    uint8_t slice_g;
    uint8_t inelem_g;
    int64_t cap_g;
    uint32_t arr_g;
    uint32_t arr_cls_g;
    int32_t next_root_g;
    int32_t next_ult_g;
};

typedef struct BceLoopDec_g BceLoopDec_g;
struct BceLoopDec_g {
    uint32_t expr_g;
    BceBase_g m0_g;
    uint8_t ok_g;
    uint8_t failed_g;
    uint8_t auto_lt_g;
    uint32_t auto_a_g;
    uint32_t auto_b_g;
    BceBase_g a0_g;
    BceBase_g b0_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
};

typedef struct BceFieldInv_g BceFieldInv_g;
struct BceFieldInv_g {
    uint8_t has_g;
    uint8_t ge0_g;
    uint8_t has_ub_g;
    int64_t ub_g;
};

typedef struct BceFact_g BceFact_g;
struct BceFact_g {
    BceBase_g l_g;
    BceBase_g r_g;
    int64_t c_g;
};

typedef struct { BceFact_g *data; int64_t len; } sl_BceFact_g;

typedef struct { BceLin_g *data; int64_t len; } sl_BceLin_g;

typedef struct { BceSum_g *data; int64_t len; } sl_BceSum_g;

typedef a1024_u32 *r_a1024_u32 K_ALIGN1;
typedef a1024_BceBase_g *r_a1024_BceBase_g K_ALIGN1;
typedef struct BceFieldEntry_g BceFieldEntry_g;
struct BceFieldEntry_g {
    uint32_t vid_g;
    int32_t idx_g;
    uint32_t type_id_g;
    int32_t next_var_g;
};

typedef struct BceEdge_g BceEdge_g;
struct BceEdge_g {
    int32_t a_g;
    int32_t b_g;
    int64_t w_g;
};

typedef struct BcePidOff_g BcePidOff_g;
struct BcePidOff_g {
    int32_t pid_g;
    int64_t c_g;
};

typedef struct BceAdjEdge_g BceAdjEdge_g;
struct BceAdjEdge_g {
    int32_t to_g;
    int32_t next_g;
    int64_t w_g;
};

typedef struct BceDistCell_g BceDistCell_g;
struct BceDistCell_g {
    int64_t dist_g;
    uint32_t dist_ep_g;
    uint32_t inq_ep_g;
};

typedef struct BceDerivedUndo_g BceDerivedUndo_g;
struct BceDerivedUndo_g {
    int32_t slot_g;
    uint32_t nid_g;
    uint32_t ep_g;
    int32_t gen_g;
    BceTerm_g term_g;
};

typedef BceLin_g *r_BceLin_g K_ALIGN1;
typedef struct BceClaimCheck_g BceClaimCheck_g;
struct BceClaimCheck_g {
    uint32_t spec_id_g;
    uint32_t fn_id_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t col_g;
    uint8_t kind_g;
    uint8_t proven_g;
    AstSpan_g why_g;
};

typedef struct BceLineRec_g BceLineRec_g;
struct BceLineRec_g {
    int32_t fileidx_g;
    uint32_t line_g;
    int32_t elided_g;
    int32_t kept_g;
};

typedef struct BceCand_g BceCand_g;
struct BceCand_g {
    uint32_t vid_g;
    uint8_t ge0_g;
    uint8_t wrapfree_g;
    uint8_t setdec_g;
    uint8_t setinc_g;
    uint8_t declseen_g;
    uint32_t le_off_g;
    uint32_t le_len_g;
};

typedef struct BceIfaceBase_g BceIfaceBase_g;
struct BceIfaceBase_g {
    uint8_t islen_g;
    int32_t param_g;
};

typedef struct BceLoopBrk_g BceLoopBrk_g;
struct BceLoopBrk_g {
    uint8_t is_loop_g;
    uint8_t has_brk_g;
    int64_t defer_base_g;
    BceFlowSnap_g snap_g;
};

typedef struct BceHoistField_g BceHoistField_g;
struct BceHoistField_g {
    uint32_t rootv_g;
    uint32_t path_off_g;
    uint32_t path_len_g;
};

typedef struct VnAstBind_g VnAstBind_g;
struct VnAstBind_g {
    uint32_t vid_g;
    uint32_t vn_id_g;
};

typedef struct VnNode_g VnNode_g;
struct VnNode_g {
    uint8_t kind_g;
    uint32_t a_g;
    uint32_t b_g;
    uint32_t c_g;
    int32_t aux_g;
    I128_g val_g;
};

typedef struct VnLoopVc_g VnLoopVc_g;
struct VnLoopVc_g {
    uint32_t assump_g;
    uint32_t goal_g;
    uint8_t kind_g;
};

typedef struct VnStructVal_g VnStructVal_g;
struct VnStructVal_g {
    uint32_t st_id_g;
    uint32_t f_off_g;
    uint32_t f_len_g;
};

typedef struct VnQBind_g VnQBind_g;
struct VnQBind_g {
    uint32_t vid_g;
    AstSpan_g name_g;
    int32_t qid_g;
};

typedef struct VnUfApp_g VnUfApp_g;
struct VnUfApp_g {
    uint32_t fid_g;
    uint8_t argc_g;
    uint32_t a0_g;
    uint32_t a1_g;
    uint32_t a2_g;
    uint32_t res_vn_g;
};

typedef struct { I128_g e[8]; } a8_I128_g;

typedef struct { uint8_t e[8]; } a8_u8;

typedef struct { int32_t e[8]; } a8_i32;

typedef struct { uint8_t e[16]; } a16_b;

typedef struct VnLinRow_g VnLinRow_g;
struct VnLinRow_g {
    I128_g c_g;
    int64_t off_g;
    uint8_t strict_g;
    uint8_t is_real_g;
};

typedef struct { I128_g e[64]; } a64_I128_g;

typedef struct { uint8_t e[64]; } a64_b;

typedef struct { uint32_t e[20]; } a20_u32;

typedef struct { uint8_t e[20]; } a20_b;

typedef struct { int64_t e[8]; } a8_i64;

typedef struct { uint64_t e[1]; } a1_u64;

typedef struct { uint64_t e[2]; } a2_u64;

typedef struct { uint64_t e[6]; } a6_u64;

typedef struct { uint8_t e[6]; } a6_u8;

typedef struct VsmtProfEntry_g VsmtProfEntry_g;
struct VsmtProfEntry_g {
    uint32_t fn_id_g;
    uint32_t line_g;
    uint8_t tier_g;
    uint8_t cached_g;
    int64_t elapsed_us_g;
    int64_t cubes_g;
    int64_t vars_g;
    int64_t fm_rows_g;
    int64_t quants_g;
};

typedef struct VsmtClauseRes_g VsmtClauseRes_g;
struct VsmtClauseRes_g {
    int64_t name_o_g;
    int64_t name_l_g;
    int64_t expr_o_g;
    int64_t expr_l_g;
    int64_t detail_o_g;
    int64_t detail_l_g;
    int64_t repro_o_g;
    int64_t repro_l_g;
    uint32_t line_g;
    uint8_t status_g;
    uint8_t cached_g;
    int8_t replay_st_g;
};

typedef struct VsmtBind_g VsmtBind_g;
struct VsmtBind_g {
    uint32_t vid_g;
    int64_t off_g;
    int64_t len_g;
};

typedef struct { int64_t e[16]; } a16_i64;

typedef struct VsmtQBind_g VsmtQBind_g;
struct VsmtQBind_g {
    uint32_t vid_g;
    AstSpan_g name_g;
    int64_t qid_g;
};

typedef struct McFallbackRec_g McFallbackRec_g;
struct McFallbackRec_g {
    uint32_t spec_id_g;
    int32_t fileidx_g;
    uint32_t line_g;
    AstSpan_g reason_g;
};

typedef struct McImportSpan_g McImportSpan_g;
struct McImportSpan_g {
    uint32_t off_g;
    uint32_t len_g;
};

typedef struct X64Fixup_g X64Fixup_g;
struct X64Fixup_g {
    uint32_t disp_off_g;
    uint32_t next_off_g;
    uint32_t label_id_g;
};

typedef struct X64Reloc_g X64Reloc_g;
struct X64Reloc_g {
    uint32_t disp_off_g;
    uint32_t next_off_g;
    uint8_t kind_g;
    uint32_t sym_idx_g;
    int64_t addend_g;
};

typedef struct McReloc_g McReloc_g;
struct McReloc_g {
    uint32_t insn_idx_g;
    uint8_t kind_g;
    uint8_t rd_g;
    uint32_t sym_idx_g;
    int64_t addend_g;
};

typedef struct McFixup_g McFixup_g;
struct McFixup_g {
    uint32_t insn_idx_g;
    uint32_t label_id_g;
    uint8_t kind_g;
    uint8_t aux_g;
};

typedef struct { uint32_t e[4]; } a4_u32;

typedef struct { uint32_t e[6]; } a6_u32;

typedef struct { float e[1]; } a1_f32;

typedef struct { double e[1]; } a1_f64;

typedef struct McScope_g McScope_g;
struct McScope_g {
    uint8_t kind_g;
    uint32_t brk_lbl_g;
    uint32_t cnt_lbl_g;
    uint32_t ib_fn_g;
    int64_t defer_base_g;
    int64_t val_slot_g;
    uint32_t val_ty_g;
    uint8_t is_tail_ib_g;
};

typedef struct CgSpecInfo_g CgSpecInfo_g;
struct CgSpecInfo_g {
    CgStr_g cname_g;
    uint32_t fv_off_g;
    uint32_t fv_len_g;
    uint32_t glb_off_g;
    uint32_t glb_len_g;
    uint8_t needssp_g;
    uint8_t hasrf_g;
    uint8_t readsalltops_g;
    uint8_t located_g;
    uint8_t glb_has_fat_g;
    int32_t cret_g;
    uint8_t live_g;
};

typedef struct CgTaskBox_g CgTaskBox_g;
struct CgTaskBox_g {
    uint32_t child_sp_g;
    uint32_t erased_sp_g;
    CgStr_g cname_g;
};

typedef struct CgSpecText_g CgSpecText_g;
struct CgSpecText_g {
    uint32_t sp_g;
    uint8_t er_g;
    int64_t begin_g;
    int64_t end_g;
    uint32_t names_off_g;
    uint32_t names_len_g;
};

typedef struct CgTaskCode_g CgTaskCode_g;
struct CgTaskCode_g {
    CgStr_g frame_g;
    CgStr_g ops_g;
    uint8_t suspends_g;
    uint8_t has_child_g;
    uint8_t has_storage_g;
    uint32_t direct_stage_g;
    uint8_t reuse_result_g;
    uint8_t pending_input_cleanup_g;
    uint8_t valid_g;
};

typedef struct CgNrvoDest_g CgNrvoDest_g;
struct CgNrvoDest_g {
    uint32_t ep_g;
    CgStr_g stk_g;
    CgStr_g lenlv_g;
    int8_t ls_g;
    uint8_t prefix_g;
    uint8_t inlined_g;
    uint8_t fo_g;
    CgStr_g pref_g;
    CgStr_g hdr_g;
};

typedef struct CgMangleOwner_g CgMangleOwner_g;
struct CgMangleOwner_g {
    uint32_t type_id_g;
    CgStr_g mangle_g;
    uint32_t next_g;
};

typedef struct CgStackCall_g CgStackCall_g;
struct CgStackCall_g {
    uint32_t callee_g;
    int32_t offset_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t next_g;
};

typedef struct CgTfSlotMap_g CgTfSlotMap_g;
struct CgTfSlotMap_g {
    uint32_t vid_g;
    int32_t slot_g;
};

typedef struct CgTfLoopEntry_g CgTfLoopEntry_g;
struct CgTfLoopEntry_g {
    uint32_t for_nid_g;
    int32_t idx_g;
};

typedef struct CgTfAwaitSite_g CgTfAwaitSite_g;
struct CgTfAwaitSite_g {
    uint32_t call_nid_g;
    CgStr_g resume_g;
};

typedef struct CgTfOpEntry_g CgTfOpEntry_g;
struct CgTfOpEntry_g {
    uint32_t op_nid_g;
    uint32_t type_id_g;
    CgStr_g name_g;
};

typedef struct CgScope_g CgScope_g;
struct CgScope_g {
    uint8_t kind_g;
    int32_t stkbase_g;
    uint32_t saves_base_g;
    uint32_t defers_base_g;
    uint32_t task_controller_g;
    uint32_t ibsf_g;
    CgStr_g brklbl_g;
    CgStr_g cntlbl_g;
    uint8_t usedbrk_g;
    uint8_t usedcnt_g;
    CgDst_g dst_g;
    int32_t open0_g;
    int64_t topat_g;
    int32_t topind_g;
    CgStr_g top0_g;
    uint8_t straight_g;
};

typedef struct CgFillEntry_g CgFillEntry_g;
struct CgFillEntry_g {
    uint32_t nid_g;
    CgLoc_g loc_g;
};

typedef struct CgPoolBase_g CgPoolBase_g;
struct CgPoolBase_g {
    uint32_t pool_vid_g;
    CgStr_g cname_g;
};

typedef struct CgFieldView_g CgFieldView_g;
struct CgFieldView_g {
    uint32_t rootv_g;
    uint32_t path_off_g;
    uint32_t path_len_g;
    CgStr_g hbase_g;
    CgStr_g hlen_g;
    uint8_t active_g;
};

typedef struct CgStackSave_g CgStackSave_g;
struct CgStackSave_g {
    CgStr_g stack_g;
    CgStr_g base_g;
    uint32_t owner_g;
    uint8_t task_owned_g;
    CgStr_g init_base_g;
    uint8_t initializing_g;
};

typedef struct CgTopRegion_g CgTopRegion_g;
struct CgTopRegion_g {
    int32_t stk_g;
    int32_t loop_id_g;
};

typedef struct CgDeferEntry_g CgDeferEntry_g;
struct CgDeferEntry_g {
    uint32_t save_idx_g;
    uint32_t defer_nid_g;
};

typedef struct CgTaskScopeRec_g CgTaskScopeRec_g;
struct CgTaskScopeRec_g {
    uint32_t ctrl_vid_g;
    CgStr_g name_g;
    int32_t fileidx_g;
    uint32_t line_g;
    uint32_t tasks_off_g;
    uint32_t tasks_len_g;
    uint32_t dyn_sp_g;
    uint8_t active_g;
};

typedef struct CgTaskScopeTask_g CgTaskScopeTask_g;
struct CgTaskScopeTask_g {
    uint32_t spec_g;
    CgStr_g task_g;
    CgStr_g frame_g;
    CgStr_g loans_g;
    int64_t loan_count_g;
};

typedef struct CgReachRec_g CgReachRec_g;
struct CgReachRec_g {
    CgStr_g extra_g;
    uint32_t callees_off_g;
    uint32_t callees_len_g;
};

typedef struct CgLoopFlush_g CgLoopFlush_g;
struct CgLoopFlush_g {
    int32_t loop_id_g;
    int32_t rid_g;
};

typedef struct CgNameScopeSnap_g CgNameScopeSnap_g;
struct CgNameScopeSnap_g {
    uint32_t vid_g;
    uint32_t vname_ep_g;
    CgStr_g vname_g;
    uint32_t vstk_ep_g;
    CgStr_g vstk_g;
    uint32_t vpool_ep_g;
    CgStr_g vpool_fl_g;
    CgStr_g vpool_stk_g;
};

typedef struct CgDivMagic_g CgDivMagic_g;
struct CgDivMagic_g {
    CgStr_g val_g;
    CgStr_g magic_g;
    CgStr_g more_g;
    uint8_t narrow_g;
    uint8_t zeronone_g;
};

typedef struct CgSubstEntry_g CgSubstEntry_g;
struct CgSubstEntry_g {
    uint32_t nid_g;
    CgStr_g s_g;
};

typedef struct CgTfLitScope_g CgTfLitScope_g;
struct CgTfLitScope_g {
    uint32_t lit_nid_g;
    int64_t vals_mark_g;
};

typedef struct CgLocRef_g CgLocRef_g;
struct CgLocRef_g {
    int32_t fileidx_g;
    uint32_t line_g;
    CgStr_g cname_g;
};

typedef struct CgLenSlot_g CgLenSlot_g;
struct CgLenSlot_g {
    int32_t stk_g;
    CgStr_g lenlv_g;
    CgStr_g root_g;
};

typedef struct CgDispEntry_g CgDispEntry_g;
struct CgDispEntry_g {
    uint32_t specs_off_g;
    uint32_t specs_len_g;
    CgStr_g cname_g;
};

typedef struct CgSuEntry_g CgSuEntry_g;
struct CgSuEntry_g {
    uint32_t ep_g;
    int32_t n_g;
    uint32_t id_nid_g;
    int32_t useloop_g;
    int32_t declloop_g;
};

typedef struct { CgStr_g e[4]; } a4_CgStr_g;

typedef struct CgDbgFn_g CgDbgFn_g;
struct CgDbgFn_g {
    CgStr_g cname_g;
    CgStr_g kname_g;
    CgStr_g file_g;
    uint32_t line_g;
    uint32_t end_line_g;
    uint32_t locals_off_g;
    uint32_t locals_len_g;
};

typedef struct CgDbgLocal_g CgDbgLocal_g;
struct CgDbgLocal_g {
    CgStr_g kname_g;
    CgStr_g cname_g;
    CgStr_g alias_global_g;
    CgStr_g alias_global_storage_g;
    CgStr_g type_key_g;
    uint32_t decl_line_g;
    uint32_t end_line_g;
    uint8_t param_g;
    uint8_t captured_g;
    uint8_t indirect_g;
    uint8_t direct_pointee_g;
    uint8_t for_binder_g;
};

typedef struct CgMergeRef_g CgMergeRef_g;
struct CgMergeRef_g {
    int64_t at_g;
    int64_t len_g;
    int32_t unit_g;
    int32_t k_g;
    uint8_t num_g;
};

typedef struct CgDbgGlobal_g CgDbgGlobal_g;
struct CgDbgGlobal_g {
    CgStr_g kname_g;
    CgStr_g cname_g;
    CgStr_g storage_g;
    CgStr_g type_key_g;
};

struct ShCursor_g {
    int64_t pos_g;
};

typedef struct { uint32_t e[1]; } a1_u32;

typedef struct ShStackFn_g ShStackFn_g;
struct ShStackFn_g {
    int64_t name_start_g;
    int64_t name_end_g;
    int64_t own_g;
    int64_t need_g;
};

typedef struct FmtOpen_g FmtOpen_g;
struct FmtOpen_g {
    int64_t item_g;
    uint8_t is_block_g;
    uint8_t hanging_g;
    int64_t lineindent_g;
    int64_t oldcol_g;
    int64_t newcol_g;
    uint8_t anchored_g;
    int64_t aold_g;
    int64_t anew_g;
};

typedef struct FmtOutLine_g FmtOutLine_g;
struct FmtOutLine_g {
    int64_t blank_g;
    int64_t orignl_g;
    int64_t text_start_g;
    int64_t text_end_g;
    int64_t comment_start_g;
    int64_t comment_end_g;
    int64_t commentold_g;
    int64_t codeendold_g;
    int64_t delta_g;
    int64_t codeend_g;
    int64_t depth_g;
    int64_t cell0_g;
    int64_t cell1_g;
    int64_t cellcol0_g;
    int64_t cellcol1_g;
    int64_t key_start_g;
    int64_t key_end_g;
};

typedef struct LspRoot_g LspRoot_g;
struct LspRoot_g {
    int32_t id_g;
    uint32_t path_off_g;
    uint32_t path_len_g;
    uint32_t key_off_g;
    uint32_t key_len_g;
    uint8_t configured_g;
    int32_t snap_id_g;
    uint8_t dirty_g;
    int64_t due_ms_g;
};

typedef struct LspSpan_g LspSpan_g;
struct LspSpan_g {
    uint32_t start_g;
    uint32_t end_g;
    int32_t mem_group_g;
};

typedef struct LspTypeMem_g LspTypeMem_g;
struct LspTypeMem_g {
    uint32_t items_off_g;
    uint32_t items_len_g;
};

typedef struct LspCompItem_g LspCompItem_g;
struct LspCompItem_g {
    LspStr_g label_g;
    LspStr_g ns_g;
    LspStr_g detail_g;
    LspStr_g doc_g;
    uint8_t kind_g;
    uint8_t group_g;
};

typedef struct LspScopeEntry_g LspScopeEntry_g;
struct LspScopeEntry_g {
    uint32_t scope_start_g;
    uint32_t scope_end_g;
    uint32_t avail_from_g;
    uint8_t kind_g;
    LspStr_g label_g;
    LspStr_g detail_g;
    LspStr_g doc_g;
    LspStr_g fn_ns_g;
};

typedef struct LspOpenDoc_g LspOpenDoc_g;
struct LspOpenDoc_g {
    uint8_t alive_g;
    uint32_t key_off_g;
    uint32_t key_len_g;
    uint32_t path_off_g;
    uint32_t path_len_g;
    uint32_t text_off_g;
    uint32_t text_len_g;
};

typedef struct ShDiffLine_g ShDiffLine_g;
struct ShDiffLine_g {
    int64_t start_g;
    int64_t end_g;
};

typedef struct ShDiffRun_g ShDiffRun_g;
struct ShDiffRun_g {
    int64_t a0_g;
    int64_t a1_g;
    int64_t b0_g;
    int64_t b1_g;
};

typedef struct ShDiffStep_g ShDiffStep_g;
struct ShDiffStep_g {
    int64_t px_g;
    int64_t py_g;
    uint8_t insert_g;
};

typedef struct json_Value_g4 json_Value_g4;
enum {
    json_Value_g4_Null_g_k = 0,
    json_Value_g4_Bool_g_k = 1,
    json_Value_g4_Int_g_k = 2,
    json_Value_g4_Num_g_k = 3,
    json_Value_g4_Str_g_k = 4,
    json_Value_g4_Arr_g_k = 5,
    json_Value_g4_Obj_g_k = 6,
};

typedef struct json_Value_g4_Bool_p json_Value_g4_Bool_p;
struct json_Value_g4_Bool_p {
    uint8_t v_g;
};

typedef struct json_Value_g4_Int_p json_Value_g4_Int_p;
struct json_Value_g4_Int_p {
    int64_t v_g;
};

typedef struct json_Value_g4_Num_p json_Value_g4_Num_p;
struct json_Value_g4_Num_p {
    double v_g;
};

typedef struct json_Value_g4_Str_p json_Value_g4_Str_p;
struct json_Value_g4_Str_p {
    sl_u8 s_g;
};

typedef struct json_Value_g4_Arr_p json_Value_g4_Arr_p;
struct json_Value_g4_Arr_p {
    int64_t count_g;
};

typedef struct json_Value_g4_Obj_p json_Value_g4_Obj_p;
struct json_Value_g4_Obj_p {
    int64_t count_g;
};

struct json_Value_g4 {
    uint8_t tag;
    union {
        json_Value_g4_Bool_p v_Bool_g;
        json_Value_g4_Int_p v_Int_g;
        json_Value_g4_Num_p v_Num_g;
        json_Value_g4_Str_p v_Str_g;
        json_Value_g4_Arr_p v_Arr_g;
        json_Value_g4_Obj_p v_Obj_g;
    } u;
};

struct json_Node_g4 {
    uint32_t next_g;
    uint32_t first_g;
    sl_u8 key_g;
    json_Value_g4 val_g;
};

typedef json_Node_g4 *r_json_Node_g4 K_ALIGN1;
typedef struct json_Open_g4 json_Open_g4;
struct json_Open_g4 {
    json_Node_g4 * node_g;
    json_Node_g4 * last_g;
    int64_t count_g;
    uint8_t is_obj_g;
};

typedef struct LspRootFile_g LspRootFile_g;
struct LspRootFile_g {
    int32_t root_id_g;
    uint32_t key_off_g;
    uint32_t key_len_g;
};

struct KpChoice_g {
    int64_t index_g;
    int64_t count_g;
};

typedef struct { uint16_t len; uint8_t e[1023]; } l1023_u8;

struct KpMeta_g {
    l64_u8 snapshot_g;
    l127_u8 name_g;
    l127_u8 version_g;
    l127_u8 toolchain_g;
    l1023_u8 entry_g;
    l1023_u8 output_g;
    l1023_u8 tests_g;
    l1023_u8 verification_g;
    int64_t regular_g;
    int64_t development_g;
    uint8_t workspace_g;
    uint8_t has_caps_g;
    uint32_t caps_mask_g;
};

typedef struct KpMember_g KpMember_g;
struct KpMember_g {
    l1023_u8 path_g;
};

struct KpCursor_g {
    int64_t pos_g;
    int64_t line_g;
};

struct KpDep_g {
    l127_u8 name_g;
    l1023_u8 source_g;
    l255_u8 rule_g;
    l255_u8 pin_g;
    uint8_t local_g;
    uint8_t dev_g;
    int64_t start_g;
    int64_t end_g;
};

typedef struct { sl_u8 e[7]; } a7_sl_u8;

typedef struct { sl_u8 e[4]; } a4_sl_u8;

struct KpTask_g {
    KpSpan_g name_g;
    KpSpan_g desc_g;
    KpSpan_g cwd_g;
    KpSpan_g dotenv_g;
    uint8_t quiet_g;
    uint8_t is_private_g;
    int64_t dep_start_g;
    int64_t dep_count_g;
    int64_t arg_start_g;
    int64_t arg_count_g;
    int64_t env_start_g;
    int64_t env_count_g;
    int64_t os_start_g;
    int64_t os_count_g;
    int64_t step_start_g;
    int64_t step_count_g;
};

typedef struct KpTaskKV_g KpTaskKV_g;
struct KpTaskKV_g {
    KpSpan_g key_g;
    KpSpan_g val_g;
};

typedef struct { sl_u8 e[5]; } a5_sl_u8;

typedef struct KpTag_g KpTag_g;
struct KpTag_g {
    l255_u8 version_g;
    l40_u8 commit_g;
    uint8_t peeled_g;
    uint8_t prefixed_g;
};

typedef struct LspBuildFile_g LspBuildFile_g;
struct LspBuildFile_g {
    int32_t fileidx_g;
    AstSpan_g src_sp_g;
    LspStr_g uri_g;
    LspStr_g path_g;
    LspStr_g key_g;
    uint32_t lstarts_off_g;
    uint32_t lstarts_len_g;
    uint32_t occs_off_g;
    uint32_t occs_len_g;
    uint32_t calls_off_g;
    uint32_t calls_len_g;
    uint32_t spans_off_g;
    uint32_t spans_len_g;
    uint32_t folds_off_g;
    uint32_t folds_len_g;
    uint32_t scopes_off_g;
    uint32_t scopes_len_g;
};

typedef struct LspRawSpan_g LspRawSpan_g;
struct LspRawSpan_g {
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t end_g;
    uint32_t nid_g;
    uint8_t is_fold_g;
};

typedef struct LspFunValMap_g LspFunValMap_g;
struct LspFunValMap_g {
    uint32_t body_nid_g;
    uint32_t fv_nid_g;
};

typedef struct LspCloneLink_g LspCloneLink_g;
struct LspCloneLink_g {
    uint32_t clone_nid_g;
    uint8_t exemplar_g;
    int32_t next_g;
};

typedef struct LspInlayHint_g LspInlayHint_g;
struct LspInlayHint_g {
    uint32_t offset_g;
    LspStr_g label_g;
    uint8_t kind_g;
    uint8_t pad_right_g;
};

typedef struct LspWSym_g LspWSym_g;
struct LspWSym_g {
    LspStr_g name_g;
    LspStr_g ns_g;
    uint8_t kind_g;
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t len_g;
};

typedef struct LspImportRec_g LspImportRec_g;
struct LspImportRec_g {
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t end_g;
    LspStr_g key_g;
    LspStr_g uri_g;
};

typedef struct LspNsAliasRec_g LspNsAliasRec_g;
struct LspNsAliasRec_g {
    int32_t fileidx_g;
    LspStr_g alias_g;
    LspStr_g target_g;
};

typedef struct LspFnExtCache_g LspFnExtCache_g;
struct LspFnExtCache_g {
    uint32_t fn_id_g;
    uint32_t start_g;
    uint32_t end_g;
};

typedef struct LspSig_g LspSig_g;
struct LspSig_g {
    LspStr_g label_g;
    LspStr_g doc_g;
    uint32_t params_off_g;
    uint16_t params_len_g;
    int16_t minargs_g;
    int16_t maxargs_g;
    uint8_t variadic_g;
    uint8_t is_builtin_g;
};

typedef struct LspMemCacheKey_g LspMemCacheKey_g;
struct LspMemCacheKey_g {
    uint8_t kind_g;
    LspStr_g key_g;
    LspStr_g usens_g;
    int32_t grp_id_g;
};

typedef struct LspDSym_g LspDSym_g;
struct LspDSym_g {
    LspStr_g name_g;
    uint8_t kind_g;
    uint32_t start_g;
    uint32_t end_g;
    uint32_t sel_start_g;
    uint32_t sel_len_g;
    uint8_t has_sel_g;
    int32_t parent_g;
};

typedef struct LspCodeLens_g LspCodeLens_g;
struct LspCodeLens_g {
    uint32_t start_g;
    uint32_t len_g;
    LspStr_g qname_g;
    uint8_t is_main_g;
    uint8_t is_gen_g;
    uint8_t is_checkfree_g;
    uint8_t is_abortfree_g;
    uint8_t is_total_g;
    uint8_t is_nowrap_g;
    uint8_t is_may_abort_g;
    uint8_t is_pure_g;
    uint8_t is_spec_g;
    uint8_t is_proof_g;
    uint8_t is_opaque_g;
    uint8_t is_broadcast_g;
    uint32_t contracts_len_g;
    uint32_t lines_off_g;
    uint32_t lines_len_g;
};

typedef struct LspFnExt_g LspFnExt_g;
struct LspFnExt_g {
    int32_t fileidx_g;
    uint32_t start_g;
    uint32_t end_g;
    uint32_t name_start_g;
    uint32_t name_len_g;
    uint8_t has_name_g;
    LspStr_g name_g;
    LspStr_g header_g;
};

typedef struct LspPubDiag_g LspPubDiag_g;
struct LspPubDiag_g {
    uint32_t uri_off_g;
    uint32_t uri_len_g;
    uint32_t json_off_g;
    uint32_t json_len_g;
    uint32_t key_len_g;
    int32_t root_id_g;
};

typedef struct LspPubFix_g LspPubFix_g;
struct LspPubFix_g {
    uint32_t uri_off_g;
    uint32_t uri_len_g;
    uint32_t title_off_g;
    uint32_t title_len_g;
    uint32_t repl_off_g;
    uint32_t repl_len_g;
    uint32_t diag_line_g;
    uint32_t line_g;
    uint32_t col_g;
    uint32_t end_line_g;
    uint32_t end_col_g;
    int32_t root_id_g;
};

typedef struct LspRefHit_g LspRefHit_g;
struct LspRefHit_g {
    int32_t snap_id_g;
    int64_t f_idx_g;
    int64_t o_idx_g;
};

typedef struct ShFoldPair_g ShFoldPair_g;
struct ShFoldPair_g {
    int64_t start_line_g;
    int64_t end_line_g;
};

typedef struct ShByteRange_g ShByteRange_g;
struct ShByteRange_g {
    int64_t start_g;
    int64_t end_g;
};

typedef struct PlPkg_g PlPkg_g;
struct PlPkg_g {
    PlSpan_g name_g;
    PlSpan_g root_g;
    uint8_t stdlib_g;
    PlSpan_g cachekey_g;
    PlSpan_g revision_g;
    int64_t builtin_g;
    PlSpan_g sidecar_g;
    uint8_t hassidecar_g;
    PlSpan_g csources_g;
    PlSpan_g cincludes_g;
    PlSpan_g cheaders_g;
    PlSpan_g cdefines_g;
    PlSpan_g cflags_cc_g;
    PlSpan_g cflags_msvc_g;
    PlSpan_g clibs_g;
    PlSpan_g cmake_target_g;
    PlSpan_g cmake_options_g;
    PlSpan_g exclude_g;
    uint8_t main_thread_only_g;
    PlSpan_g output_g;
    uint8_t has_caps_g;
    uint32_t caps_mask_g;
};

typedef struct PlDylib_g PlDylib_g;
struct PlDylib_g {
    int64_t pkg_g;
    PlSpan_g name_g;
    PlSpan_g any_g;
    PlSpan_g win_g;
    PlSpan_g macos_g;
    PlSpan_g linux_g;
};

typedef struct { int64_t e[4]; } a4_i64;

typedef struct PlDefErr_g PlDefErr_g;
struct PlDefErr_g {
    PlSpan_g file_g;
    int64_t line_g;
    PlSpan_g msg_g;
};

typedef struct CliDiag_g CliDiag_g;
struct CliDiag_g {
    uint8_t is_warn_g;
    int64_t msg_o_g;
    int64_t msg_l_g;
    int64_t txt_o_g;
    int64_t txt_l_g;
    int64_t src_o_g;
    int64_t src_l_g;
    int64_t fileidx_g;
    int64_t line_g;
    int64_t col_g;
    int64_t eline_g;
    int64_t ecol_g;
    int64_t rel_start_g;
    int64_t rel_count_g;
    int64_t fix_start_g;
    int64_t fix_count_g;
};

typedef struct PlSource_g PlSource_g;
struct PlSource_g {
    PlSpan_g path_g;
    PlSpan_g text_g;
    int64_t pkg_g;
};

typedef struct CliDiagRel_g CliDiagRel_g;
struct CliDiagRel_g {
    int64_t msg_o_g;
    int64_t msg_l_g;
    int64_t fileidx_g;
    int64_t line_g;
    int64_t col_g;
    int64_t eline_g;
    int64_t ecol_g;
};

typedef struct CliDiagFix_g CliDiagFix_g;
struct CliDiagFix_g {
    int64_t title_o_g;
    int64_t title_l_g;
    int64_t repl_o_g;
    int64_t repl_l_g;
    int64_t fileidx_g;
    int64_t line_g;
    int64_t col_g;
    int64_t eline_g;
    int64_t ecol_g;
};

typedef struct hash_Crc32_g4 hash_Crc32_g4;
struct hash_Crc32_g4 {
    uint32_t state_g;
};

typedef struct { sl_u8 e[9]; } a9_sl_u8;

typedef struct { sl_u8 e[10]; } a10_sl_u8;

typedef struct { uint64_t e[8]; } a8_u64;

typedef struct { uint8_t e[128]; } a128_u8;

struct crypto_Sha512_g6 {
    a8_u64 h_g;
    a128_u8 buf_g;
    int64_t buf_len_g;
    uint64_t total_lo_g;
    uint64_t total_hi_g;
};

typedef struct { uint64_t e[9]; } a9_u64;

typedef struct ApiEntry_g ApiEntry_g;
struct ApiEntry_g {
    uint8_t kind_g;
    int64_t name_o_g;
    int64_t name_l_g;
    int64_t sig_o_g;
    int64_t sig_l_g;
    int64_t doc_o_g;
    int64_t doc_l_g;
};

typedef struct PlFileDylib_g PlFileDylib_g;
struct PlFileDylib_g {
    int64_t fileidx_g;
    PlSpan_g lib_g;
};

typedef struct PlWarn_g PlWarn_g;
struct PlWarn_g {
    int64_t fileidx_g;
    int64_t line_g;
    int64_t col_g;
    int64_t eline_g;
    int64_t ecol_g;
    PlSpan_g msg_g;
};

typedef struct FixEditRec_g FixEditRec_g;
struct FixEditRec_g {
    int64_t start_off_g;
    int64_t end_off_g;
    int64_t line_g;
    int64_t col_g;
    int64_t path_o_g;
    int64_t path_l_g;
    int64_t title_o_g;
    int64_t title_l_g;
    int64_t repl_o_g;
    int64_t repl_l_g;
};

typedef struct { int64_t e[64]; } a64_i64;

typedef struct DapFn_g DapFn_g;
struct DapFn_g {
    DapSpan_g cname_g;
    DapSpan_g kname_g;
    DapSpan_g file_g;
    int64_t line_g;
    int64_t end_line_g;
    int64_t locals_off_g;
    int64_t locals_len_g;
};

typedef struct DapVarHandle_g DapVarHandle_g;
struct DapVarHandle_g {
    int64_t kind_g;
    int64_t frame_id_g;
    int64_t fields_off_g;
    int64_t fields_len_g;
    uint64_t data_addr_g;
    int64_t count_g;
    int64_t elem_size_g;
    DapSpan_g elem_type_g;
    uint8_t elem_bytes_g;
    int64_t var_addrs_off_g;
    int64_t var_addrs_len_g;
};

typedef struct DapLocal_g DapLocal_g;
struct DapLocal_g {
    DapSpan_g kname_g;
    DapSpan_g cname_g;
    DapSpan_g alias_global_g;
    DapSpan_g alias_global_storage_g;
    DapSpan_g type_id_g;
    int64_t decl_line_g;
    int64_t end_line_g;
    uint8_t param_g;
    uint8_t captured_g;
    uint8_t indirect_g;
    uint8_t direct_pointee_g;
    uint8_t for_binder_g;
};

typedef struct DapGlobal_g DapGlobal_g;
struct DapGlobal_g {
    DapSpan_g kname_g;
    DapSpan_g cname_g;
    DapSpan_g storage_g;
    DapSpan_g type_id_g;
};

typedef struct DapType_g DapType_g;
struct DapType_g {
    DapSpan_g id_g;
    DapSpan_g kind_g;
    DapSpan_g kname_g;
    DapSpan_g sname_g;
    DapSpan_g ename_g;
    DapSpan_g elem_g;
    DapSpan_g akind_g;
    DapSpan_g target_g;
    DapSpan_g pool_g;
    DapSpan_g pool_storage_g;
    int64_t bits_g;
    int64_t len_bits_g;
    int64_t rel_bits_g;
    int64_t size_g;
    int64_t elem_size_g;
    int64_t count_g;
    int64_t cap_g;
    int64_t data_offset_g;
    int64_t tag_size_g;
    uint8_t is_signed_g;
    uint8_t is_u8_g;
    uint8_t elem_bytes_g;
    uint8_t bytes_g;
    uint8_t len_varint_g;
    uint8_t frameobj_g;
    uint8_t root_g;
    uint8_t optional_g;
    uint8_t fat_g;
    uint8_t target_bytes_g;
    uint8_t rel_varint_g;
    int64_t fields_off_g;
    int64_t fields_len_g;
    int64_t variants_off_g;
    int64_t variants_len_g;
};

typedef struct DapNamedChild_g DapNamedChild_g;
struct DapNamedChild_g {
    DapSpan_g name_g;
    uint64_t addr_g;
    DapSpan_g type_id_g;
    uint8_t inline_bytes_g;
};

typedef struct { uint8_t e[4096]; } a4096_u8;

typedef struct DapVariant_g DapVariant_g;
struct DapVariant_g {
    DapSpan_g name_g;
    int64_t tag_g;
    int64_t fields_off_g;
    int64_t fields_len_g;
};

typedef struct DapField_g DapField_g;
struct DapField_g {
    DapSpan_g name_g;
    DapSpan_g type_id_g;
    int64_t offset_g;
    int64_t pad_before_g;
    uint8_t root_ref_g;
    uint8_t fat_g;
};

typedef struct DapFrameInfo_g DapFrameInfo_g;
struct DapFrameInfo_g {
    int64_t lldb_id_g;
    DapSpan_g cname_g;
    int64_t line_g;
    int64_t fn_idx_g;
};

typedef struct DapLldbVar_g DapLldbVar_g;
struct DapLldbVar_g {
    DapSpan_g name_g;
    DapSpan_g value_g;
    DapSpan_g type_str_g;
    DapSpan_g mem_ref_g;
    int64_t var_ref_g;
};

typedef struct DapGlobalAddrCache_g DapGlobalAddrCache_g;
struct DapGlobalAddrCache_g {
    DapSpan_g key_g;
    uint64_t addr_g;
};

typedef struct DapLldbFrameVars_g DapLldbFrameVars_g;
struct DapLldbFrameVars_g {
    int64_t frame_id_g;
    int64_t vars_off_g;
    int64_t vars_len_g;
};

typedef struct DapMemPage_g DapMemPage_g;
struct DapMemPage_g {
    uint64_t page_addr_g;
    int64_t off_g;
    int64_t len_g;
};

struct DapWatchParser_g {
    int64_t frame_id_g;
    int64_t pos_g;
    int64_t depth_g;
};

typedef struct { int64_t e[14]; } a14_i64;

typedef struct zip_Writer_g3 zip_Writer_g3;
struct zip_Writer_g3 {
    k_rref buf_g;
    k_rref entries_g;
    k_rref names_g;
};

typedef hash_Crc32_g4 *r_hash_Crc32_g4 K_ALIGN1;
typedef struct zip_WriterEntry_g3 zip_WriterEntry_g3;
struct zip_WriterEntry_g3 {
    int64_t name_off_g;
    int64_t name_len_g;
    int64_t local_off_g;
    uint32_t crc_g;
    uint32_t size_g;
};

typedef struct ByteSet_g ByteSet_g;
typedef ByteSet_g *r_ByteSet_g K_ALIGN1;
typedef struct { uint8_t e[256]; } a256_b;

typedef struct { uint8_t e[3]; } a3_u8;

struct ByteSet_g {
    a256_b members_g;
    uint8_t kind_g;
    uint8_t invert_g;
    a3_u8 bytes_g;
    a16_u8 lo_g;
    a16_u8 hi_g;
};

typedef struct ffi_CallbackGate_g3 ffi_CallbackGate_g3;
struct ffi_CallbackGate_g3 {
    uint64_t token_g;
};

typedef struct ffi_CallbackWaitTask_g3 ffi_CallbackWaitTask_g3;
struct ffi_CallbackWaitTask_g3 {
    uint64_t token_g;
};

typedef struct TimerTask_g TimerTask_g;
struct TimerTask_g {
    uint64_t token_g;
};

typedef struct SpawnTask_g SpawnTask_g;
struct SpawnTask_g {
    uint64_t token_g;
};

typedef struct FileReadTask_g FileReadTask_g;
struct FileReadTask_g {
    uint64_t token_g;
};

typedef struct FileWriteTask_g FileWriteTask_g;
struct FileWriteTask_g {
    uint64_t token_g;
};

typedef struct CancelWaitTask_g CancelWaitTask_g;
struct CancelWaitTask_g {
    uint64_t token_g;
};

#pragma pack(pop)

#ifdef __cplusplus
extern "C" {
#endif
void k_init(int argc, char **argv);
void k_exit(void);
void klang_sh_bind_host(k_u64 k_export_arg0);
void klang_sh_progress_step_begin(sl_u8 k_export_arg0_2, k_i64 k_export_arg1);
void klang_sh_progress_step_end(void);
void klang_sh_progress_output(sl_u8 k_export_arg0_3);
k_i64 klang_sh_progress_live(void);
void klang_sh_progress_plain(void);
k_i64 klang_sh_jit_add_dylib(sl_u8 k_export_arg0_4);
k_i64 klang_sh_edit_distance(sl_u8 k_export_arg0_5, sl_u8 k_export_arg1_2);
k_i64 klang_sh_parse_size(sl_u8 k_export_arg0_6);
k_i64 klang_sh_parse_config_value(sl_u8 k_export_arg0_7);
k_i64 klang_sh_help_text(sl_u8 k_export_arg0_8, sl_u8 k_export_arg1_3, sl_u8 k_export_arg2, sl_u8 k_export_arg3, sl_u8 k_export_arg4, sl_u8 k_export_arg5);
k_i64 klang_sh_completion_script(sl_u8 k_export_arg0_9, sl_u8 k_export_arg1_4, sl_u8 k_export_arg2_2, sl_u8 k_export_arg3_2, sl_u8 k_export_arg4_2, sl_u8 k_export_arg5_2, sl_u8 k_export_arg6);
k_i64 klang_sh_man_page(sl_u8 k_export_arg0_10, sl_u8 k_export_arg1_5, sl_u8 k_export_arg2_3, sl_u8 k_export_arg3_3, sl_u8 k_export_arg4_3, sl_u8 k_export_arg5_3, sl_u8 k_export_arg6_2);
k_i64 klang_sh_is_skipped_dir(sl_u8 k_export_arg0_11);
k_i64 klang_sh_is_valid_ident(sl_u8 k_export_arg0_12);
k_i64 klang_sh_sanitize_project_name(sl_u8 k_export_arg0_13);
k_i64 klang_sh_scaffold_files(sl_u8 k_export_arg0_14, k_i64 k_export_arg1_6);
k_i64 klang_sh_clean_doc_comment(sl_u8 k_export_arg0_15);
k_i64 klang_sh_render_docs(sl_u8 k_export_arg0_16, sl_u8 k_export_arg1_7, sl_u8 k_export_arg2_4);
k_i64 klang_sh_render_doctor(sl_u8 k_export_arg0_17, k_i64 k_export_arg1_8, sl_u8 k_export_arg2_5);
k_i64 klang_sh_build_test_overlay(sl_u8 k_export_arg0_18, sl_u8 k_export_arg1_9, k_i64 k_export_arg2_6);
k_i64 klang_sh_render_test_list(k_i64 k_export_arg0_19, sl_u8 k_export_arg1_10);
k_i64 klang_sh_render_test_report(k_i64 k_export_arg0_20, sl_u8 k_export_arg1_11);
k_i64 klang_sh_update_trim(sl_u8 k_export_arg0_21);
k_i64 klang_sh_select_update_asset(sl_u8 k_export_arg0_22, sl_u8 k_export_arg1_12, sl_u8 k_export_arg2_7);
k_i64 klang_sh_extract_release_tag(sl_u8 k_export_arg0_23);
k_i64 klang_sh_lookup_checksum(sl_u8 k_export_arg0_24, sl_u8 k_export_arg1_13);
k_i64 klang_sh_render_update_status(k_i64 k_export_arg0_25, sl_u8 k_export_arg1_14);
k_i64 klang_sh_render_diagnostics_json(sl_u8 k_export_arg0_26);
k_i64 klang_sh_line_changes(sl_u8 k_export_arg0_27, sl_u8 k_export_arg1_15, k_i64 k_export_arg2_8);
k_i64 klang_sh_format_width(sl_u8 k_export_arg0_28, k_i64 k_export_arg1_16);
k_i64 klang_sh_format_end_col(sl_u8 k_export_arg0_29, k_i64 k_export_arg1_17);
k_i64 klang_sh_format_shift(sl_u8 k_export_arg0_30, k_i64 k_export_arg1_18, k_i64 k_export_arg2_9);
k_i64 klang_sh_format_layout(sl_u8 k_export_arg0_31, sl_i64 k_export_arg1_19);
k_i64 klang_sh_sha256(sl_u8 k_export_arg0_32);
k_i64 klang_sh_sha256_init(void);
k_i64 klang_sh_sha256_update(sl_u8 k_export_arg0_33);
k_i64 klang_sh_sha256_finish(void);
k_i64 klang_sh_lsp_path_of_uri(sl_u8 k_export_arg0_34);
k_i64 klang_sh_lsp_uri_of_path(sl_u8 k_export_arg0_35);
k_i64 klang_sh_lsp_protocol_col(sl_u8 k_export_arg0_36, k_i64 k_export_arg1_20, k_i64 k_export_arg2_10);
k_i64 klang_sh_lsp_byte_col(sl_u8 k_export_arg0_37, k_i64 k_export_arg1_21, k_i64 k_export_arg2_11);
k_i64 klang_sh_lsp_name_length_at(sl_u8 k_export_arg0_38, k_i64 k_export_arg1_22);
k_i64 klang_sh_dap_decode_base64(sl_u8 k_export_arg0_39);
k_i64 klang_sh_dap_parse_hex_addr(sl_u8 k_export_arg0_40);
k_i64 klang_sh_dap_hex_addr(k_u64 k_export_arg0_41);
k_i64 klang_sh_dap_session_reset(void);
k_i64 klang_sh_dap_handle_client_request(sl_u8 k_export_arg0_42);
k_i64 klang_sh_dap_handle_backend_event(sl_u8 k_export_arg0_43);
k_i64 klang_sh_tc_first_line(sl_u8 k_export_arg0_44);
k_i64 klang_sh_tc_version_in(sl_u8 k_export_arg0_45);
k_i64 klang_sh_tc_lower_no_exe(sl_u8 k_export_arg0_46);
k_i64 klang_sh_tc_driver_kind(sl_u8 k_export_arg0_47);
k_i64 klang_sh_tc_tools_report(sl_u8 k_export_arg0_48, k_i64 k_export_arg1_23);
k_i64 klang_sh_cache_is_managed(sl_u8 k_export_arg0_49, sl_u8 k_export_arg1_24);
k_i64 klang_sh_cache_stats_report(sl_u8 k_export_arg0_50, k_i64 k_export_arg1_25);
k_i64 klang_sh_cache_prune_report(sl_u8 k_export_arg0_51, k_u64 k_export_arg1_26, k_u64 k_export_arg2_12, k_u64 k_export_arg3_4, k_u64 k_export_arg4_4, k_u64 k_export_arg5_4, k_i64 k_export_arg6_3);
k_i64 klang_sh_cache_clean_all_report(sl_u8 k_export_arg0_52, k_u64 k_export_arg1_27, k_u64 k_export_arg2_13, k_u64 k_export_arg3_5, k_i64 k_export_arg4_5);
k_i64 klang_sh_pkg_parse_source(sl_u8 k_export_arg0_53, sl_u8 k_export_arg1_28);
k_i64 klang_sh_pkg_is_commit_hash(sl_u8 k_export_arg0_54);
k_i64 klang_sh_pkg_git_cache_key(sl_u8 k_export_arg0_55, sl_u8 k_export_arg1_29);
k_i64 klang_sh_native_symbol_table(sl_u8 k_export_arg0_56, sl_u8 k_export_arg1_30);
k_i64 klang_sh_native_split_fragment(sl_u8 k_export_arg0_57);
k_i64 klang_sh_native_cmake_link_closure(sl_u8 k_export_arg0_58, sl_u8 k_export_arg1_31);
k_i64 klang_sh_native_read_deps(sl_u8 k_export_arg0_59);
k_i64 klang_sh_native_make_deps(sl_u8 k_export_arg0_60);
k_i64 klang_sh_native_msvc_deps(sl_u8 k_export_arg0_61);
k_i64 klang_sh_buildcache_parse_headers(sl_u8 k_export_arg0_62);
k_i64 klang_sh_buildcache_parse_link_inputs(sl_u8 k_export_arg0_63);
k_i64 klang_sh_natvis_emit(sl_u8 k_export_arg0_64);
k_i64 klang_sh_lsp_capabilities(k_i64 k_export_arg0_65, sl_u8 k_export_arg1_32, sl_u8 k_export_arg2_14);
k_i64 klang_sh_lsp_doc_text(sl_u8 k_export_arg0_66);
k_i64 klang_sh_lsp_folding_ranges(sl_u8 k_export_arg0_67, sl_i64 k_export_arg1_33);
k_i64 klang_sh_lsp_selection_ranges(sl_u8 k_export_arg0_68, sl_i64 k_export_arg1_34, k_i64 k_export_arg2_15);
k_i64 klang_sh_lsp_semantic_tokens(sl_i64 k_export_arg0_69);
k_i64 klang_sh_build_cflags(sl_u8 k_export_arg0_70, sl_u8 k_export_arg1_35, k_i64 k_export_arg2_16, k_i64 k_export_arg3_6, k_i64 k_export_arg4_6);
k_i64 klang_sh_build_system_libs(sl_u8 k_export_arg0_71, k_i64 k_export_arg1_36, k_i64 k_export_arg2_17);
k_i64 klang_sh_build_compile_argv(sl_u8 k_export_arg0_72);
k_i64 klang_sh_build_link_shared_argv(sl_u8 k_export_arg0_73);
k_i64 klang_sh_build_link_argv(sl_u8 k_export_arg0_74);
k_i64 klang_sh_stacks_report(sl_u8 k_export_arg0_75);
k_i64 klang_sh_frontend_parse(sl_u8 k_export_arg0_76, sl_u8 k_export_arg1_37, k_i64 k_export_arg2_18, k_i64 k_export_arg3_7);
k_i64 klang_sh_format_glues(sl_u8 k_export_arg0_77, sl_u8 k_export_arg1_38);
k_i64 klang_sh_format_check_raw_str(sl_u8 k_export_arg0_78, sl_u8 k_export_arg1_39);
k_i64 klang_sh_resolve_program(sl_u8 k_export_arg0_79);
k_i64 klang_sh_load_program_fs(sl_u8 k_export_arg0_80, sl_u8 k_export_arg1_40);
k_i64 klang_sh_typecheck_fs(sl_u8 k_export_arg0_81, sl_u8 k_export_arg1_41);
k_i64 klang_sh_tc_warns_fs(sl_u8 k_export_arg0_82, sl_u8 k_export_arg1_42);
k_i64 klang_sh_opt_fs(sl_u8 k_export_arg0_83, sl_u8 k_export_arg1_43, k_i64 k_export_arg2_19, k_i64 k_export_arg3_8);
k_i64 klang_sh_bce_fs(sl_u8 k_export_arg0_84, sl_u8 k_export_arg1_44, k_i64 k_export_arg2_20, k_i64 k_export_arg3_9);
k_i64 klang_sh_codegen_fs(sl_u8 k_export_arg0_85, sl_u8 k_export_arg1_45, sl_u8 k_export_arg2_21, k_i64 k_export_arg3_10, k_i64 k_export_arg4_7, k_i64 k_export_arg5_5, k_i64 k_export_arg6_4);
k_i64 klang_sh_compile_fs(sl_u8 k_export_arg0_86, sl_u8 k_export_arg1_46, sl_u8 k_export_arg2_22, sl_u8 k_export_arg3_11, k_i64 k_export_arg4_8, k_i64 k_export_arg5_6, k_i64 k_export_arg6_5, k_i64 k_export_arg7, k_u64 k_export_arg8, k_u64 k_export_arg9, k_u64 k_export_arg10);
k_i64 klang_sh_frontend_bench(sl_u8 k_export_arg0_87, k_i64 k_export_arg1_47, k_i64 k_export_arg2_23);
void klang_sh_lsp_init(sl_u8 k_export_arg0_88, sl_u8 k_export_arg1_48);
k_i64 klang_sh_lsp_handle(sl_u8 k_export_arg0_89, k_i64 k_export_arg1_49);
k_i64 klang_sh_lsp_next_due_ms(void);
k_i64 klang_sh_lsp_analyze_due(void);
k_i64 klang_sh_lsp_was_shutdown(void);
k_i64 klang_sh_format_verify(sl_u8 k_export_arg0_90, sl_u8 k_export_arg1_50, k_i64 k_export_arg2_24);
k_i64 klang_sh_run_format(sl_u8 k_export_arg0_91, k_i64 k_export_arg1_51);
k_i64 klang_sh_format_file(sl_u8 k_export_arg0_92);
k_i64 klang_sh_parse_buildfile(sl_u8 k_export_arg0_93);
k_i64 klang_sh_load_cc_config(sl_u8 k_export_arg0_94);
k_i64 klang_sh_load_sidecar(sl_u8 k_export_arg0_95, sl_u8 k_export_arg1_52, k_i64 k_export_arg2_25);
k_i64 klang_sh_tc_msvc_version_in(sl_u8 k_export_arg0_96);
k_i64 klang_sh_run_cache(sl_u8 k_export_arg0_97, k_i64 k_export_arg1_53);
k_i64 klang_sh_run_update(sl_u8 k_export_arg0_98, sl_u8 k_export_arg1_54, sl_u8 k_export_arg2_26);
k_i64 klang_sh_publish_update(sl_u8 k_export_arg0_99, sl_u8 k_export_arg1_55);
k_i64 klang_sh_download_url(sl_u8 k_export_arg0_100, sl_u8 k_export_arg1_56, k_i64 k_export_arg2_27, k_i64 k_export_arg3_12);
k_i64 klang_sh_extract_archive(sl_u8 k_export_arg0_101, sl_u8 k_export_arg1_57, k_i64 k_export_arg2_28);
k_i64 klang_sh_gen_runtime_header(sl_u8 k_export_arg0_102);
k_i64 klang_sh_takes_value(sl_u8 k_export_arg0_103, sl_u8 k_export_arg1_58);
k_i64 klang_sh_stack_config_of(sl_u8 k_export_arg0_104, sl_u8 k_export_arg1_59, k_i64 k_export_arg2_29);
k_i64 klang_sh_roundtrip_check(sl_u8 k_export_arg0_105, sl_u8 k_export_arg1_60, sl_u8 k_export_arg2_30);
k_i64 klang_sh_run_dap(sl_u8 k_export_arg0_106, sl_u8 k_export_arg1_61);
k_i64 klang_sh_find_lldb_dap(sl_u8 k_export_arg0_107);
k_i64 klang_sh_run_lsp_loop(sl_u8 k_export_arg0_108, sl_u8 k_export_arg1_62, sl_u8 k_export_arg2_31, sl_u8 k_export_arg3_13);
k_i64 klang_sh_lsp_test_init(sl_u8 k_export_arg0_109, sl_u8 k_export_arg1_63, sl_u8 k_export_arg2_32);
k_i64 klang_sh_lsp_test_take_sent(void);
k_i64 klang_sh_run_toolchain(sl_u8 k_export_arg0_110, k_i64 k_export_arg1_64);
k_i64 klang_sh_find_toolchain(sl_u8 k_export_arg0_111, k_i64 k_export_arg1_65, k_i64 k_export_arg2_33);
k_i64 klang_sh_find_tools_packed(sl_u8 k_export_arg0_112, k_i64 k_export_arg1_66);
k_i64 klang_sh_cmake_path(void);
k_i64 klang_sh_ninja_path(void);
k_i64 klang_sh_import_vcvars(k_i64 k_export_arg0_113, k_i64 k_export_arg1_67);
k_i64 klang_sh_builtin_link_file(sl_u8 k_export_arg0_114, sl_u8 k_export_arg1_68, sl_u8 k_export_arg2_34);
k_i64 klang_sh_builtin_package_link_file(k_i64 k_export_arg0_115, sl_u8 k_export_arg1_69, sl_u8 k_export_arg2_35);
k_i64 klang_sh_absolute_link_file(sl_u8 k_export_arg0_116, sl_u8 k_export_arg1_70, sl_u8 k_export_arg2_36);
k_i64 klang_sh_stdlib_dirs(sl_u8 k_export_arg0_117, sl_u8 k_export_arg1_71, sl_u8 k_export_arg2_37);
k_i64 klang_sh_extern_names(sl_u8 k_export_arg0_118);
k_i64 klang_sh_discover_tests(sl_u8 k_export_arg0_119);
k_i64 klang_sh_extract_docs(sl_u8 k_export_arg0_120, sl_u8 k_export_arg1_72);
k_i64 klang_sh_run_doc(sl_u8 k_export_arg0_121, k_i64 k_export_arg1_73);
k_i64 klang_sh_run_init_or_new(k_i64 k_export_arg0_122, sl_u8 k_export_arg1_74);
k_i64 klang_sh_run_test(sl_u8 k_export_arg0_123, sl_u8 k_export_arg1_75);
k_i64 klang_sh_build_test_overlay_file(sl_u8 k_export_arg0_124);
k_i64 klang_sh_doctor_parse_args(sl_u8 k_export_arg0_125);
k_i64 klang_sh_run_doctor(sl_u8 k_export_arg0_126);
k_i64 klang_sh_dump_shader(sl_u8 k_export_arg0_127, sl_u8 k_export_arg1_76);
k_i64 klang_sh_shader_message_at(sl_u8 k_export_arg0_128, sl_u8 k_export_arg1_77);
k_i64 klang_sh_scan_imports(sl_u8 k_export_arg0_129);
k_i64 klang_sh_dump_tokens(sl_u8 k_export_arg0_130, sl_u8 k_export_arg1_78);
k_i64 klang_sh_frontend_program(sl_u8 k_export_arg0_131, sl_u8 k_export_arg1_79, sl_u8 k_export_arg2_38, k_i64 k_export_arg3_14, k_i64 k_export_arg4_9);
k_i64 klang_sh_dap_start_backend(sl_u8 k_export_arg0_132);
void klang_sh_dap_stop(void);
k_i64 klang_sh_main(sl_u8 k_export_arg0_133);
void klang_dap_client_thread(k_u64 k_export_arg0_134);
void klang_dap_stderr_thread(k_u64 k_export_arg0_135);
void klang_dap_backend_thread(k_u64 k_export_arg0_136);
void k_sh_lsp_reader(k_u64 k_export_arg0_137);
void k_sh_prog_ticker(k_u64 k_export_arg0_138);
#ifdef __cplusplus
}
#endif
