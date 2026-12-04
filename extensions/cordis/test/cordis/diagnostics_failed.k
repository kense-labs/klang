import .diagnostics_impl;

var g_api: u64 = 0;

export raw "k_test_diag_failed_start" fn diag_start(out_state: u64) -> i32 {
    diagnostics_impl::do_start(out_state, "failed", 9)
}
export raw "k_test_diag_failed_stop" fn diag_stop(state: u64) {
    diagnostics_impl::do_stop(state, "failed");
}
export raw "k_test_diag_failed_inspect" fn diag_inspect(state: u64, snap: u64, emit: u64, ctx: u64) {
    diagnostics_impl::do_inspect(state, snap, emit, ctx, "failed");
}
export raw "k_cordis_diagnostics_v1" fn entry() -> u64 {
    if g_api == 0 {
        g_api = diagnostics_impl::make_api(1, c_fn_ptr(diag_start), c_fn_ptr(diag_stop), c_fn_ptr(diag_inspect));
    }
    g_api
}
