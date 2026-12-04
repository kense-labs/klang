import .diagnostics_impl;

var g_api: u64 = 0;

export raw "k_test_diag_incompat_start" fn diag_start(out_state: u64) -> i32 {
    diagnostics_impl::do_start(out_state, "incompatible", 0)
}
export raw "k_test_diag_incompat_stop" fn diag_stop(state: u64) {
    diagnostics_impl::do_stop(state, "incompatible");
}
export raw "k_test_diag_incompat_inspect" fn diag_inspect(state: u64, snap: u64, emit: u64, ctx: u64) {
    diagnostics_impl::do_inspect(state, snap, emit, ctx, "incompatible");
}
export raw "k_cordis_diagnostics_v1" fn entry() -> u64 {
    if g_api == 0 {
        g_api = diagnostics_impl::make_api(2, c_fn_ptr(diag_start), c_fn_ptr(diag_stop), c_fn_ptr(diag_inspect));
    }
    g_api
}
