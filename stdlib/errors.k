// The K standard library: `errors` — structured enterprise error chains with
// canonical HTTP/gRPC-aligned codes, retryability predicates, and context wrapping.

namespace errors;

import std;

const OK:                  i32 = 0;
const CANCELED:            i32 = 1;
const INVALID_ARG:         i32 = 2;
const DEADLINE:            i32 = 3;
const NOT_FOUND:           i32 = 4;
const ALREADY_EXISTS:      i32 = 5;
const PERMISSION_DENIED:   i32 = 6;
const RESOURCE_EXHAUSTED:  i32 = 7;
const FAILED_PRECONDITION: i32 = 8;
const UNIMPLEMENTED:       i32 = 9;
const INTERNAL:            i32 = 10;
const UNAVAILABLE:         i32 = 11;
const UNAUTHENTICATED:     i32 = 12;
const IO:                  i32 = 13;
const CRYPTO:              i32 = 14;
const PROTOCOL:            i32 = 15;

const CODE_NAMES: const u8[:] = "OK\nCANCELED\nINVALID_ARG\nDEADLINE\nNOT_FOUND\nALREADY_EXISTS\nPERMISSION_DENIED\nRESOURCE_EXHAUSTED\nFAILED_PRECONDITION\nUNIMPLEMENTED\nINTERNAL\nUNAVAILABLE\nUNAUTHENTICATED\nIO\nCRYPTO\nPROTOCOL\n";

const HTTP_STATUS_TBL: i32[16] = [
    200, 499, 400, 504, 404, 409, 403, 429,
    412, 501, 500, 503, 401, 500, 500, 400,
];

const GRPC_STATUS_TBL: i32[16] = [
    0, 1, 3, 4, 5, 6, 7, 8,
    9, 12, 13, 14, 16, 13, 13, 3,
];

fn code_name(code: i32) -> const u8[:] {
    var row: i32 = 0;
    var pos: i64 = 0;
    while pos < CODE_NAMES.len {
        let start = pos;
        while pos < CODE_NAMES.len && CODE_NAMES[pos] != '\n' { pos += 1; }
        if row == code { return CODE_NAMES[start..pos]; }
        row += 1;
        pos += 1;
    }
    return "INTERNAL";
}

// Map canonical error code to standard HTTP status code (`200..504`).
fn http_status(code: i32) -> i32 {
    if code < 0 || code >= 16 { return 500; }
    return HTTP_STATUS_TBL[code];
}

// Map canonical error code to standard gRPC status code (`0..16`).
fn grpc_status(code: i32) -> i32 {
    if code < 0 || code >= 16 { return 13; }
    return GRPC_STATUS_TBL[code];
}

// True for transient codes safe for idempotent retry with backoff (`DEADLINE`, `RESOURCE_EXHAUSTED`, `UNAVAILABLE`).
fn is_retryable(code: i32) -> bool {
    return code == DEADLINE || code == RESOURCE_EXHAUSTED || code == UNAVAILABLE;
}

struct Frame {
    op_off:  i64 = 0,
    op_len:  i64 = 0,
    msg_off: i64 = 0,
    msg_len: i64 = 0,
}

root struct Error {
    code:   i32        = OK,
    pool:   u8[>..]    = [],
    frames: Frame[>..] = [],
}

fn error_clear(e: Error&) {
    e.code = OK;
    e.pool.clear();
    e.frames.clear();
}

fn is_ok(e: Error&) -> bool { return e.code == OK; }
fn is_code(e: Error&, code: i32) -> bool { return e.code == code; }

fn push_frame(e: Error&, op: const u8[:], msg: const u8[:]) {
    let oo = e.pool.len;
    e.pool.append(op);
    let mo = e.pool.len;
    e.pool.append(msg);
    e.frames.push(Frame { op_off: oo, op_len: op.len, msg_off: mo, msg_len: msg.len });
}

// Initialize a new structured root error with canonical `code`, operation `op`, and message `msg`.
fn error_new(e: Error&, code: i32, op: const u8[:], msg: const u8[:]) {
    error_clear(e);
    e.code = code;
    push_frame(e, op, msg);
}

// Wrap an existing error with an outer operation context frame (preserving root `e.code`).
fn error_wrap(e: Error&, op: const u8[:], msg: const u8[:]) {
    if e.code == OK { e.code = INTERNAL; }
    push_frame(e, op, msg);
}

// Format full outer-to-inner error chain: `outer_op: outer_msg: root_op: root_msg [CODE]`.
fn format_chain(e: Error&, out: u8[>..]&) {
    if e.code == OK {
        out.append("OK");
        return;
    }
    var i = e.frames.len;
    var first = true;
    while i > 0 {
        i -= 1;
        let f = e.frames[i];
        if !first { out.append(": "); }
        first = false;
        if f.op_len > 0 {
            out.append(e.pool[f.op_off..f.op_off + f.op_len]);
            if f.msg_len > 0 { out.append(": "); }
        }
        if f.msg_len > 0 { out.append(e.pool[f.msg_off..f.msg_off + f.msg_len]); }
    }
    out.append(" [");
    out.append(code_name(e.code));
    out.push(']');
}

// Fluent UFCS API on `Error&`
fn clear(e: Error&) -> Error& {
    error_clear(e);
    return e;
}

fn set(e: Error&, code: i32, op: const u8[:], msg: const u8[:]) -> Error& {
    error_new(e, code, op, msg);
    return e;
}

fn wrap(e: Error&, op: const u8[:], msg: const u8[:]) -> Error& {
    error_wrap(e, op, msg);
    return e;
}

fn ok(e: Error&) -> bool { return is_ok(e); }
fn has_code(e: Error&, code: i32) -> bool { return is_code(e, code); }
fn http_code(e: Error&) -> i32 { return http_status(e.code); }
fn grpc_code(e: Error&) -> i32 { return grpc_status(e.code); }
fn retryable(e: Error&) -> bool { return is_retryable(e.code); }
fn write_chain(e: Error&, out: u8[>..]&) { format_chain(e, out); }
