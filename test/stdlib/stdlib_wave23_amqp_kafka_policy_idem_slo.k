// Wave 23 E2E test (Milestone: 200 pure-K stdlib modules / 77 verified):
// `net.amqp`, `net.kafka`, `security.policy`, `http.idempotency`, `diag.slo`,
// plus fuzzing AMQP & Kafka wire decoders with `diag.fuzz`.

import std;
import net.amqp;
import net.kafka;
import security.policy;
import http.idempotency;
import diag.slo;
import diag.fuzz;

fn test_amqp() {
    var wire: u8[>..] = [];
    amqp::encode_protocol_header(wire);
    assert(wire[..] == "AMQP\x00\x00\x09\x01");

    // Invalid encodes
    assert(!amqp::encode_frame(99, 0, "", wire));
    assert(!amqp::encode_frame(amqp::FRAME_HEARTBEAT, 1, "", wire));

    // Method + Body + Heartbeat stream
    wire.clear();
    assert(amqp::encode_method(1, 60, 40, "orders", wire)); // Basic.Publish
    assert(amqp::encode_frame(amqp::FRAME_HEADER, 1, "hdr", wire));
    assert(amqp::encode_frame(amqp::FRAME_BODY, 1, "hello-mq", wire));
    amqp::encode_heartbeat(wire);

    var pos: i64 = 0;
    let f0 = amqp::decode_frame(wire[..], pos);
    assert(f0.ok && f0.ftype == amqp::FRAME_METHOD && f0.channel == 1);
    var cid: u16 = 0;
    var mid: u16 = 0;
    assert(amqp::parse_method_ids(wire[..], f0, cid, mid) && cid == 60 && mid == 40);
    pos = f0.next_pos;

    let f1 = amqp::decode_frame(wire[..], pos);
    assert(f1.ok && f1.ftype == amqp::FRAME_HEADER && wire[f1.payload_off..f1.payload_off + f1.payload_len] == "hdr");
    assert(!amqp::parse_method_ids(wire[..], f1, cid, mid));
    pos = f1.next_pos;

    let f2 = amqp::decode_frame(wire[..], pos);
    assert(f2.ok && f2.ftype == amqp::FRAME_BODY && wire[f2.payload_off..f2.payload_off + f2.payload_len] == "hello-mq");
    pos = f2.next_pos;

    let f3 = amqp::decode_frame(wire[..], pos);
    assert(f3.ok && f3.ftype == amqp::FRAME_HEARTBEAT && f3.channel == 0 && f3.payload_len == 0);
    assert(f3.next_pos == wire.len);

    // Malformed frames
    assert(!amqp::decode_frame("short", 0).ok);
    assert(!amqp::decode_frame("\x09\x00\x00\x00\x00\x00\x00\xce", 0).ok); // bad type
    assert(!amqp::decode_frame("\x08\x00\x01\x00\x00\x00\x00\xce", 0).ok); // heartbeat on ch 1
    assert(!amqp::decode_frame("\x03\x00\x01\x7f\x00\x00\x00\xce", 0).ok); // oversized payload
    assert(!amqp::decode_frame("\x03\x00\x01\x00\x00\x00\x05ab", 0).ok);   // truncated
    assert(!amqp::decode_frame("\x03\x00\x01\x00\x00\x00\x00\x00", 0).ok); // bad frame-end marker
    print("net_amqp: ok");
}

fn test_kafka() {
    var wire: u8[>..] = [];
    assert(!kafka::encode_request(-1, 0, 1, "c", "", wire));
    assert(!kafka::encode_request(kafka::API_PRODUCE, 0, -5, "c", "", wire));
    assert(!kafka::encode_metadata_req(1, "c", "", wire));

    assert(kafka::encode_api_versions_req(7, "k-client", wire));
    assert(wire.len == 4 + 2 + 2 + 4 + 2 + 8);
    wire.clear();
    assert(kafka::encode_metadata_req(8, "k-client", "payments", wire));
    assert(wire.len > 20);

    // Build a valid Kafka ResponseFrame (size=9, corr_id=42, body="hello")
    var resp: u8[>..] = [];
    kafka::push_be32(9, resp);
    kafka::push_be32(42, resp);
    resp.append("hello");
    let rf = kafka::decode_response(resp[..], 0);
    assert(rf.ok && rf.correlation_id == 42 && resp[rf.body_off..rf.body_off + rf.body_len] == "hello" && rf.next_pos == resp.len);

    // Malformed responses
    assert(!kafka::decode_response("tiny", 0).ok);
    assert(!kafka::decode_response("\x00\x00\x00\x02\x00\x00\x00\x01", 0).ok); // sz < 4
    assert(!kafka::decode_response("\x00\x00\x00\x20\x00\x00\x00\x01", 0).ok); // truncated
    assert(!kafka::decode_response("\x00\x00\x00\x04\xff\xff\xff\xff", 0).ok); // negative corr_id

    let crc = kafka::batch_crc32c("record-batch-payload");
    assert(kafka::verify_batch_crc32c(crc, "record-batch-payload"));
    assert(!kafka::verify_batch_crc32c(crc ^ 1, "record-batch-payload"));
    print("net_kafka: ok");
}

fn test_policy() {
    assert(policy::policy_valid_effect(policy::EFFECT_DENY));
    assert(!policy::policy_valid_effect(9));
    var eng = policy::Engine { .. };
    assert(!policy::add_rule(eng, policy::Rule { effect: policy::EFFECT_NONE }));
    assert(!policy::add_rule(eng, policy::Rule { effect: policy::EFFECT_ALLOW, max_risk: 150 }));
    assert(!policy::add_rule(eng, policy::Rule { effect: policy::EFFECT_ALLOW, min_hour: 18, max_hour: 9 }));

    // Allow tenant 10, action 1, business hours 8..20, risk <= 60, MFA required
    assert(policy::add_rule(eng, policy::Rule {
        effect:      policy::EFFECT_ALLOW,
        tenant_id:   10,
        action_id:   1,
        max_risk:    60,
        min_hour:    8,
        max_hour:    20,
        require_mfa: true,
    }));
    // Explicit DENY for any high-risk (>= 50) request — overrides ALLOW!
    assert(policy::add_rule(eng, policy::Rule {
        effect:    policy::EFFECT_DENY,
        tenant_id: -1,
        action_id: -1,
        max_risk:  50,
    }));
    assert(policy::rule_count(eng) == 2);

    // Allowed: tenant 10, action 1, risk 20, hour 12, MFA=true
    let ok_req = policy::RequestCtx { tenant_id: 10, action_id: 1, risk_score: 20, hour_utc: 12, mfa_ok: true };
    assert(policy::is_allowed(eng, ok_req));
    // Denied by explicit DENY override (risk 55 matches both ALLOW<=60 and DENY>=50)
    let hi_risk = policy::RequestCtx { tenant_id: 10, action_id: 1, risk_score: 55, hour_utc: 12, mfa_ok: true };
    assert(policy::evaluate(eng, hi_risk) == policy::EFFECT_DENY && !policy::is_allowed(eng, hi_risk));
    // Rejected: missing MFA, wrong tenant, wrong action, outside hours, risk > max_risk, invalid ctx
    assert(!policy::is_allowed(eng, policy::RequestCtx { tenant_id: 10, action_id: 1, risk_score: 20, hour_utc: 12, mfa_ok: false }));
    assert(!policy::is_allowed(eng, policy::RequestCtx { tenant_id: 99, action_id: 1, risk_score: 20, hour_utc: 12, mfa_ok: true }));
    assert(!policy::is_allowed(eng, policy::RequestCtx { tenant_id: 10, action_id: 2, risk_score: 20, hour_utc: 12, mfa_ok: true }));
    assert(!policy::is_allowed(eng, policy::RequestCtx { tenant_id: 10, action_id: 1, risk_score: 20, hour_utc: 3, mfa_ok: true }));
    assert(!policy::is_allowed(eng, policy::RequestCtx { tenant_id: 10, action_id: 1, risk_score: 70, hour_utc: 12, mfa_ok: true }));
    assert(policy::evaluate(eng, policy::RequestCtx { risk_score: 200, hour_utc: 12 }) == policy::EFFECT_DENY);
    print("security_policy: ok");
}

fn test_idempotency() {
    assert(idempotency::idem_valid_state(idempotency::STATE_COMPLETED));
    assert(!idempotency::idem_valid_state(9));
    var st = idempotency::Store { .. };
    var cstatus: i32     = 0;
    var cbody:   u8[>..] = [];

    assert(idempotency::begin(st, "", "body", 100, 60, cstatus, cbody) == idempotency::STATE_CONFLICT);
    assert(!idempotency::complete(st, "missing", 200, "ok"));

    // First request -> MISS (acquires in-flight)
    assert(idempotency::begin(st, "pay-1", "{\"amt\":100}", 1000, 300, cstatus, cbody) == idempotency::STATE_MISS);
    assert(idempotency::entry_count(st) == 1);
    // Concurrent duplicate -> IN_FLIGHT
    assert(idempotency::begin(st, "pay-1", "{\"amt\":100}", 1005, 300, cstatus, cbody) == idempotency::STATE_IN_FLIGHT);
    // Same key, different payload -> CONFLICT
    assert(idempotency::begin(st, "pay-1", "{\"amt\":999}", 1005, 300, cstatus, cbody) == idempotency::STATE_CONFLICT);

    // Complete -> subsequent retry replays exact cached status & body
    assert(idempotency::complete(st, "pay-1", 201, "{\"id\":\"tx_1\"}"));
    assert(!idempotency::complete(st, "pay-1", 201, "dup"));
    assert(idempotency::begin(st, "pay-1", "{\"amt\":100}", 1100, 300, cstatus, cbody) == idempotency::STATE_COMPLETED);
    assert(cstatus == 201 && cbody[..] == "{\"id\":\"tx_1\"}");

    // After TTL expiry (now=1400 >= 1300) -> recycles slot cleanly & reuses resp_pool in place!
    assert(idempotency::begin(st, "pay-1", "{\"amt\":200}", 1400, 300, cstatus, cbody) == idempotency::STATE_MISS);
    assert(idempotency::entry_count(st) == 1);
    let rpool_before = st.resp_pool.len;
    assert(idempotency::complete(st, "pay-1", 200, "{\"id\":\"tx_2\"}"));
    assert(st.resp_pool.len == rpool_before);
    assert(idempotency::begin(st, "pay-1", "{\"amt\":200}", 1450, 300, cstatus, cbody) == idempotency::STATE_COMPLETED);
    assert(cstatus == 200 && cbody[..] == "{\"id\":\"tx_2\"}");
    print("http_idempotency: ok");
}

fn test_slo_and_fuzz() {
    let t_def = slo::init(0); // falls back to 9990 (99.90%)
    assert(t_def.target_bps == 9990);
    assert(slo::burn_rate_x100(t_def) == 0);
    assert(slo::remaining_budget_bps(t_def) == 10);
    assert(slo::evaluate_alert(t_def, 0, 100) == slo::ALERT_NONE);

    var tr = slo::init(9900); // 99.00% SLO -> 100 bps (1.00%) error budget
    slo::record_good(tr, 995);
    slo::record_bad(tr, 5); // 0.50% error rate = 50 bps -> 0.5x burn -> NONE
    assert(slo::total_events(tr) == 1000);
    assert(slo::burn_rate_x100(tr) == 50);
    assert(slo::remaining_budget_bps(tr) == 50);
    assert(slo::evaluate_alert(tr) == slo::ALERT_NONE);

    slo::record_bad(tr, 25); // 30/1025 ~= 292 bps -> ~2.92x burn -> WARN
    assert(slo::remaining_budget_bps(tr) == 0);
    assert(slo::evaluate_alert(tr) == slo::ALERT_WARN);

    slo::record_bad(tr, 200); // 230/1225 ~= 1877 bps -> ~18.77x burn -> PAGE
    assert(slo::evaluate_alert(tr) == slo::ALERT_PAGE);

    // Bonus: 100-iter pure-K fuzzing of AMQP & Kafka decoders
    var r = fuzz::rng_init(0x200c0de);
    var c = fuzz::Corpus { .. };
    var seed1: u8[>..] = [];
    let _ = amqp::encode_method(1, 60, 40, "x", seed1);
    fuzz::corpus_add(c, seed1[..]);
    var seed2: u8[>..] = [];
    kafka::push_be32(6, seed2);
    kafka::push_be32(1, seed2);
    seed2.append("ok");
    fuzz::corpus_add(c, seed2[..]);
    var mbuf: u8[>..] = [];
    for _ in 100 {
        fuzz::mutate_bytes(fuzz::corpus_pick(c, r), r, 64, mbuf);
        let _ = amqp::decode_frame(mbuf[..], 0);
        let _ = kafka::decode_response(mbuf[..], 0);
    }
    print("diag_slo_fuzz: ok");
}

fn main() {
    test_amqp();
    test_kafka();
    test_policy();
    test_idempotency();
    test_slo_and_fuzz();
}
