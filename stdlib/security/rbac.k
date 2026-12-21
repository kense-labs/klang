// The K standard library: `security.rbac` — pure-K 64-permission bitmask
// Role-Based Access Control (RBAC) policy engine with V23 formally verified
// bitwise complement (`~x`) and permission mask invariants.

namespace rbac;

import std;

const RBAC_MAX_ROLES: i64 = 64;

root struct RbacPolicy {
    role_perms: u64[>..] = [],
    user_roles: u64[>..] = [],
}

fn rbac_valid_perm(bit: i64) -> bool
    ensures valid: result == (0 <= bit && bit < 64)
{
    return 0 <= bit && bit < 64;
}

fn rbac_mask_bounded(perms: u64, mask: u64) -> u64
    requires mask <= 255
    ensures bounded: result <= mask
{
    return perms & mask;
}

fn rbac_complement_u8(m: u8) -> u8
    ensures exact: result == 255 - m
{
    return ~m;
}

fn rbac_revoke_mask_u8(held: u8, revoke: u8) -> u8
    ensures bounded: result <= held
{
    return held & ~revoke;
}

fn rbac_has_all(held: u64, required: u64) -> bool {
    return (held & required) == required;
}

fn init(p: RbacPolicy&, num_roles: i64, num_users: i64) -> bool {
    if num_roles < 1 || num_roles > RBAC_MAX_ROLES || num_users < 1 || num_users > 100000 { return false; }
    p.role_perms.resize(0);
    p.role_perms.resize(num_roles, 0);
    p.user_roles.resize(0);
    p.user_roles.resize(num_users, 0);
    return true;
}

fn grant_perm(p: RbacPolicy&, role: i64, perm_bit: i64) -> bool {
    if role < 0 || role >= p.role_perms.len || !rbac_valid_perm(perm_bit) { return false; }
    p.role_perms[role] |= (1 as u64) << (perm_bit as! u64);
    return true;
}

fn revoke_perm(p: RbacPolicy&, role: i64, perm_bit: i64) -> bool {
    if role < 0 || role >= p.role_perms.len || !rbac_valid_perm(perm_bit) { return false; }
    let mask: u64 = (1 as u64) << (perm_bit as! u64);
    p.role_perms[role] &= ~mask;
    return true;
}

fn assign_role(p: RbacPolicy&, user: i64, role: i64) -> bool {
    if user < 0 || user >= p.user_roles.len || role < 0 || role >= p.role_perms.len { return false; }
    p.user_roles[user] |= (1 as u64) << (role as! u64);
    return true;
}

fn revoke_role(p: RbacPolicy&, user: i64, role: i64) -> bool {
    if user < 0 || user >= p.user_roles.len || role < 0 || role >= p.role_perms.len { return false; }
    let mask: u64 = (1 as u64) << (role as! u64);
    p.user_roles[user] &= ~mask;
    return true;
}

fn effective_perms(p: const RbacPolicy&, user: i64) -> u64 {
    if user < 0 || user >= p.user_roles.len { return 0; }
    let roles = p.user_roles[user];
    var perms: u64 = 0;
    for r in p.role_perms.len {
        if ((roles >> (r as! u64)) & 1) != 0 {
            perms |= p.role_perms[r];
        }
    }
    return perms;
}

fn check(p: const RbacPolicy&, user: i64, required_mask: u64) -> bool {
    return rbac_has_all(effective_perms(p, user), required_mask);
}
