// Check resource transfers on typed specializations, before optimization.
// Calls and their arguments already have a single resolved evaluation order.
#pragma once

namespace klang {

class ResourceFlow {
    using TaskSlot = pair<VarDef *, size_t>;
    struct Owner {
        int scope = 0;
        int cleanup = 0;
        bool moved = false;
        bool operator==(const Owner &) const = default;
    };
    struct Flow {
        bool live = true;
        map<VarDef *, Owner> owners;
        map<TaskSlot, Owner> owned_tasks {};
        set<TaskSlot> consumed_tasks {};
        set<TaskSlot> active_resize_tasks {};
        bool continuation_used = false;
    };
    struct Jump {
        int scope;
        bool loop;
        bool moves_result;
        Flow entry;
        Flow exits { false, {} };
    };

    TypeCheck &tc;
    FnSpec *current_spec = nullptr;
    Flow flow;
    vector<Jump> jumps;
    vector<set<VarDef *>> defer_reads;
    vector<Defer *> active_defers;
    map<VarDef *, int> task_scope_levels;
    int scope = 1;
    int pending = 0;   // Moved operands whose receiving call or literal is still being assembled.
    bool in_task_cleanup = false;

    bool Owns(TypeExpr *t) { return tc.HasOwnership(t); }
    bool Owns(Node *n) {
        if (auto id = Is<Ident>(n); id && id->vdef) return Owns(id->vdef->type);
        return n && Owns(n->exprtype);
    }

    Owner &RequireHeld(Ident *id) {
        auto it = flow.owners.find(id->vdef);
        if (it == flow.owners.end())
            tc.Error(id, cat("owned resource ", id->name, " must be used in its owning scope"));
        if (it->second.moved) tc.Error(id, cat("owned resource ", id->name, " has already moved"));
        return it->second;
    }

    void Compare(const Flow &a, const Flow &b, Node *at) {
        if (!a.live || !b.live) return;
        if (a.owners != b.owners) {
            for (auto &[v, state] : a.owners) {
                auto other = b.owners.find(v);
                if (other == b.owners.end() || other->second != state)
                    tc.Error(at, cat("ownership of ", v->name, " differs between control-flow paths"));
            }
            tc.Error(at, "ownership differs between control-flow paths");
        }
        if (a.owned_tasks != b.owned_tasks)
            tc.Error(at, "ownership of a scoped task result differs between control-flow paths");
    }

    Flow Join(Flow a, Flow b, Node *at) {
        Compare(a, b, at);
        if (a.live && b.live) {
            a.consumed_tasks.insert(b.consumed_tasks.begin(), b.consumed_tasks.end());
            a.active_resize_tasks.insert(b.active_resize_tasks.begin(), b.active_resize_tasks.end());
            a.continuation_used |= b.continuation_used;
        }
        return a.live ? std::move(a) : std::move(b);
    }

    void Backedge(const Flow &entry, const Flow &exit, Node *at) {
        Compare(entry, exit, at);
        if (entry.live && exit.live && entry.consumed_tasks != exit.consumed_tasks)
            tc.Error(at, "a loop can consume the same scoped task more than once");
        if (entry.live && exit.live && entry.continuation_used != exit.continuation_used)
            tc.Error(at, "a loop can consume the same async decorator continuation more than once");
    }

    void CheckPending(Node *at) {
        if (pending) tc.Error(at, "control flow can leave an owned argument or capture before transfer");
    }

    void Leave(int remaining, Node *at) {
        if (!flow.live) return;
        auto leaves = [&](const TaskSlot &slot) {
            return task_scope_levels.at(slot.first) > remaining;
        };
        erase_if(flow.consumed_tasks, leaves);
        erase_if(flow.active_resize_tasks, leaves);
        for (auto it = flow.owned_tasks.begin(); it != flow.owned_tasks.end();) {
            auto &[slot, state] = *it;
            if (state.cleanup > remaining) {
                state.moved = true;
                state.cleanup = 0;
            }
            if (state.scope <= remaining) { ++it; continue; }
            if (!state.moved)
                tc.Error(at, "scoped task returning an owned result must be joined before leaving task_scope");
            it = flow.owned_tasks.erase(it);
        }
        for (auto it = flow.owners.begin(); it != flow.owners.end();) {
            auto &[v, state] = *it;
            if (state.cleanup > remaining) {
                state.moved = true;
                state.cleanup = 0;
            }
            if (state.scope <= remaining) { ++it; continue; }
            if (!state.moved && !(in_task_cleanup && IsErasedTaskType(v->type)))
                tc.Error(at, cat("owned resource ", v->name,
                                " is still held at scope exit; move it, return it, or release it with defer"));
            it = flow.owners.erase(it);
        }
    }

    void BlockBody(Block *b, bool move_result) {
        auto first_defer = active_defers.size();
        scope++;
        for (auto stmt : b->stmts) Visit(stmt);
        Visit(b->tail, move_result);
        Leave(--scope, b);
        active_defers.resize(first_defer);
    }

    void Declaration(VarDecl *vd) {
        auto moves = any_of(vd->defs.begin(), vd->defs.end(), [&](VarDef *v) { return Owns(v->type); });
        if (!vd->destruct_fields.empty() && moves)
            tc.Error(vd, "destructuring owned resources is not supported");
        if (!moves) {
            for (auto init : vd->inits) Visit(init);
            return;
        }
        auto call = vd->inits.size() == 1 ? Is<Call>(vd->inits[0]) : nullptr;
        if (call && call->task_stage && call->task_stage->task_child_start) {
            // A synthesized await prefix yields the saved state and its
            // child. The scheduler acquires both in one transition.
            assert(vd->defs.size() == 2 && Owns(vd->defs[1]->type));
            ResourceCall(call, false);
            if (flow.live)
                for (auto def : vd->defs)
                    if (Owns(def->type)) flow.owners.emplace(def, Owner { scope });
            return;
        }
        if (vd->isvar || vd->defs.size() != 1 || vd->inits.size() != 1 || vd->byref)
            tc.Error(vd, "bind an owned resource with a single initialized let");
        auto init = vd->inits[0];
        auto dot = Is<Dot>(init);
        auto env = dot ? Is<Ident>(dot->obj) : nullptr;
        // Closure entry unpacks its private environment into its capture
        // locals. Every owned field is transferred exactly once by parsing.
        if (!env || env->name != kClosureEnv) Visit(init, true);
        if (flow.live) flow.owners.emplace(vd->defs[0], Owner { scope });
    }

    void DeferBody(Defer *d) {
        auto saved = flow;
        defer_reads.emplace_back();
        BlockBody(d->body, false);
        auto reads = std::move(defer_reads.back());
        defer_reads.pop_back();
        auto after = std::move(flow);
        flow = std::move(saved);
        if (d->erronly) {
            for (auto &[v, before] : flow.owners) {
                auto released = after.live && !before.moved && after.owners.at(v).moved;
                if (reads.count(v) && !released)
                    tc.Error(d, cat("errdefer borrows ", v->name, " without taking responsibility for its release"));
            }
            return;
        }
        if (after.live) flow.consumed_tasks.insert(after.consumed_tasks.begin(), after.consumed_tasks.end());
        for (auto &[v, before] : flow.owners) {
            auto released = after.live && !before.moved && after.owners.at(v).moved;
            if (reads.count(v) && !released)
                tc.Error(d, cat("defer borrows ", v->name, " without taking responsibility for its release"));
            if (released) before.cleanup = scope;
        }
        for (auto &[slot, before] : flow.owned_tasks) {
            auto released = after.live && !before.moved && after.owned_tasks.at(slot).moved;
            if (released) before.cleanup = scope;
        }
        active_defers.push_back(d);
    }

    void CheckScopedAccess(Node *at, const Roots &roots) {
        for (const auto &[controller, slot] : flow.active_resize_tasks)
            for (auto owner : controller->task_scope->scope_resize_owners[slot])
                if (tc.TaskResizeOverlaps(owner, roots))
                    tc.Error(at, cat(owner->name, " is exclusively borrowed by a scoped task"));
    }

    // Field paths can load a stored reference or read the storage containing
    // it. A direct root component starts a distinct storage path.
    bool CheckScopedPath(Node *at, Node *path) {
        if (flow.active_resize_tasks.empty()) return false;
        if (auto v = tc.nodevals.find(path)) {
            CheckScopedAccess(at, *v);
            if (v->hasslot) CheckScopedAccess(at, v->slot);
            if (v->holderset) CheckScopedAccess(at, v->contents);
        }
        if (auto component = tc.TaskRootComponent(path)) {
            CheckScopedAccess(at, tc.RootsOf(component));
            return true;
        }
        return false;
    }

    void CheckScopedCallee(Node *at, FnSpec *spec) {
        if (flow.active_resize_tasks.empty()) return;
        vector<VarDef *> names;
        vector<Node *> paths;
        tc.NamedOutside(spec, names, true, &paths);
        for (auto path : paths) {
            for (;;) {
                if (CheckScopedPath(at, path)) break;
                auto field = Is<Dot>(path);
                if (!field) break;
                path = field->obj;
            }
        }
    }

    void ResourceCall(Call *c, bool move_result) {
        if (auto spec = c->spec; spec && spec->sf->async_body && !c->task_borrow_consumed &&
            any_of(spec->argtypes.begin(), spec->argtypes.end(), [&](TypeExpr *t) {
                return tc.TaskInputBorrow(t) || tc.TaskInputHolder(t);
            }))
            tc.Error(c, "a task with borrowed arguments needs direct await, join, or task_scope");
        const auto old_pending = pending;
        if (c->callable_call) {
            Visit(c->callee, false);
            auto sig = CallableSignature(c->callable_call);
            auto arity = (size_t)c->callable_call->struc->st->callable_arity;
            for (size_t i = 0; i < c->args.size() && flow.live; ++i) {
                auto moves = i < arity && Owns(sig[i]);
                Visit(c->args[i], moves);
                pending += moves;
            }
            pending = old_pending;
            return;
        }
        vector<Ident *> borrowed;
        auto args = c->ArgNodes();
        auto controller = c->task_scope ? c->fvparams[0] : nullptr;
        if (controller) task_scope_levels[controller] = scope + 1;
        for (size_t i = 0; i < args.size() && flow.live; ++i) {
            auto a = args[i];
            auto spec = c->spec;
            if (spec && i < spec->sf->params.size() && spec->sf->params[i].borrows) {
                auto id = Is<Ident>(a);
                if (!id || !id->vdef || (!id->vdef->type->owns && !id->vdef->borrows))
                    tc.Error(a, "a foreign borrow requires the name of a live owned handle");
                if (id->vdef->type->owns) {
                    RequireHeld(id);
                    borrowed.push_back(id);
                    if (!defer_reads.empty()) defer_reads.back().insert(id->vdef);
                } else if (id->vdef->ownerspec != current_spec) {
                    tc.Error(a, cat("borrowed handle ", id->name, " cannot be captured or used outside its function"));
                }
                continue;
            }
            auto moves = c->task_scope || c->native_task || c->task_cancel || c->task_comb ||
                         (c->own_task && Owns(a)) ||
                         (spec && i < spec->argtypes.size() && Owns(spec->argtypes[i]));
            Visit(a, moves);
            pending += moves;
            if (controller && !c->scope_resize_owners[i].empty())
                flow.active_resize_tasks.emplace(controller, i);
        }
        pending = old_pending;
        if (!flow.live) return;
        if (c->task_scope) {
            c->scope_slot_loans.resize(c->args.size());
            for (size_t i = 0; i < c->args.size(); ++i) {
                auto task = Is<Call>(c->args[i]);
                tc.AddGlobalTaskReferents(task, c->scope_loan_owners[i]);
                c->scope_slot_loans[i] = tc.PreciseTaskSlots(task, c->scope_loan_owners[i]);
            }
            for (size_t i = 0; i < c->scope_tasks.size(); ++i)
                if (!c->scope_tasks[i]->rets.empty() && Owns(c->scope_tasks[i]->rets[0]))
                    flow.owned_tasks.emplace(TaskSlot { controller, i }, Owner { scope + 1 });
        } else if (c->task_await == TaskAwait::None && c->spec && c->spec->sf->task_join) {
            if (auto member = Is<Dot>(c->callee)) {
                auto task = Is<Call>(member->obj);
                tc.AddGlobalTaskReferents(task, c->task_shared_owners);
                c->task_slot_loans = tc.PreciseTaskSlots(task, c->task_shared_owners);
            }
        }
        for (auto id : borrowed) RequireHeld(id);
        if (c->spec) CheckScopedCallee(c, c->spec);
        for (auto spec : c->dispatch) CheckScopedCallee(c, spec);
        for (const auto &fmt : c->fmtspecs) CheckScopedCallee(c, fmt.second);
        for (auto task : c->scope_tasks) CheckScopedCallee(c, task);
        if (c->task_await != TaskAwait::None) {
            if (c->decorator_await) {
                if (flow.continuation_used) tc.Error(c, "the async decorator continuation has already been consumed");
                flow.continuation_used = true;
            }
            CheckPending(c);
            for (auto defer : active_defers)
                if (defer->task_external_effect)
                    tc.Error(defer, "defer across await cannot resize external K storage or replace external references");
            for (const auto &[v, state] : flow.owners)
                if (!state.moved && !state.cleanup && !IsErasedTaskType(v->type))
                    tc.Error(c, cat("owned value ", v->name, " needs a defer to release it on cancellation"));
            for (const auto &[slot, state] : flow.owned_tasks)
                if (!state.moved && !state.cleanup)
                    tc.Error(c, "scoped task returning an owned result needs a defer before await");
            erase_if(c->task_values, [&](auto v) {
                auto it = flow.owners.find(v);
                return it != flow.owners.end() && it->second.moved;
            });
        }
        if (c->defaultinit) Visit(c->defaultinit, move_result);
        if (c->spec && !c->spec->needs.empty()) {
            CheckPending(c);
            auto saved = flow;
            Leave(0, c);
            flow = std::move(saved);
        }
        if (c->fvbody) {
            for (auto v : c->fvparams)
                if (Owns(v->type)) tc.Error(c, "pass owned arguments through a concrete callable");
            BlockBody(c->fvbody, move_result);
        } else if (!c->spec && move_result && !c->defaultinit && !c->native_task && !c->own_task && !c->task_comb) {
            tc.Error(c, "an owned result requires a direct owning call");
        }
        if (c->spec && !c->spec->record.mayreturn) flow.live = false;
    }

    void Capture(StructLit *sl) {
        auto previous = pending;
        auto st = sl->sinst ? sl->sinst->st : nullptr;
        if (!st || (!sl->Closure() && !st->task_join && !st->task_saved))
            tc.Error(sl, "an owned handle must come from an owning producer");
        for (size_t i = 0; i < sl->inits.size() && flow.live; ++i) {
            auto moves = Owns(sl->sinst->ftypes[sl->fieldindices[i]]);
            if (st->task_saved && moves) {
                // This literal is synthesized at the end of the start
                // stage. A pending defer transfers with its owner and is
                // checked again in both the resume and cancellation stages.
                auto id = Is<Ident>(sl->inits[i].val);
                assert(id);
                RequireHeld(id).cleanup = 0;
            }
            Visit(sl->inits[i].val, moves);
            pending += moves;
        }
        pending = previous;
    }

    void Loop(Node *n, Block *body, Node *condition, bool may_skip, bool move_result) {
        auto entry = flow;
        Visit(condition);
        if (!flow.live) return;
        Compare(entry, flow, n);
        auto skipped = flow;  // The condition still ran when the body is skipped.
        jumps.push_back({ scope, true, move_result, entry });
        BlockBody(body, false);
        Backedge(entry, flow, n);  // A normal iteration reaching the back edge.
        auto exits = std::move(jumps.back().exits);
        jumps.pop_back();
        flow = may_skip ? Join(std::move(skipped), std::move(exits), n) : std::move(exits);
    }

    void JumpOut(Node *n, bool again, Node *value) {
        auto i = (int)jumps.size() - 1;
        while (again && i >= 0 && !jumps[i].loop) --i;
        if (i < 0) tc.Error(n, "resource flow cannot resolve this jump");
        Visit(value, jumps[i].moves_result);
        if (!flow.live) return;
        CheckPending(n);
        auto &target = jumps[i];
        Leave(target.scope, n);
        if (again) Backedge(target.entry, flow, n);
        else target.exits = Join(std::move(target.exits), flow, n);
        flow.live = false;
    }

    void Visit(Node *n, bool move = false) {
        if (!n || !flow.live) return;
        if (auto c = Is<Call>(n); c && c->scope_controller) {
            if (Owns(n) != move)
                tc.Error(n, move ? "an ownership transfer requires an owned value"
                                 : "an owned value must be moved or passed to a foreign borrow");
            if (c->scope_operation == TaskScopeOperation::WaitFor) Visit(c->args[0]);
            if (c->scope_operation == TaskScopeOperation::Join || c->scope_operation == TaskScopeOperation::Cancel) {
                TaskSlot slot { c->scope_controller, c->scope_slot };
                if (c->scope_operation == TaskScopeOperation::Cancel && flow.owned_tasks.count(slot))
                    tc.Error(c, "a scoped task returning an owned result must be joined to take ownership");
                if (!flow.consumed_tasks.insert(slot).second)
                    tc.Error(c, "this scoped task may already have been consumed");
                flow.active_resize_tasks.erase(slot);
                if (auto it = flow.owned_tasks.find(slot); it != flow.owned_tasks.end()) {
                    if (it->second.cleanup)
                        tc.Error(c, "scoped task result is already claimed by defer");
                    it->second.moved = true;
                }
            }
            return;
        }
        if (Is<Ident>(n) || Is<Index>(n) || Is<Dot>(n)) {
            if (CheckScopedPath(n, n)) return;
        }
        if (auto d = Is<Dot>(n)) {
            auto env = Is<Ident>(d->obj);
            if (env && env->name == kClosureEnv && env->vdef && env->vdef->type->kind == TY_STRUCT &&
                env->vdef->type->struc->st->task_frame) return;
        }
        if (auto b = Is<Block>(n)) { BlockBody(b, move); return; }
        if (auto vd = Is<VarDecl>(n)) { Declaration(vd); return; }
        if (auto d = Is<Defer>(n)) { DeferBody(d); return; }
        if (auto r = Is<Return>(n)) {
            for (size_t i = 0; i < r->vals.size(); ++i) {
                auto target = r->targetspec;
                Visit(r->vals[i], target && i < target->rets.size() && Owns(target->rets[i]));
            }
            CheckPending(n);
            Leave(0, n);
            flow.live = false;
            return;
        }
        if (auto x = Is<IfExpr>(n)) {
            Visit(x->cond);
            auto entry = flow;
            Visit(x->thenb, move);
            auto yes = std::move(flow);
            flow = std::move(entry);
            Visit(x->elseb, move);
            flow = Join(std::move(yes), std::move(flow), n);
            return;
        }
        if (auto m = Is<MatchExpr>(n)) {
            Visit(m->scrutinee);
            auto entry = flow;
            Flow exits { false, {} };
            for (auto &arm : m->arms) {
                flow = entry;
                Visit(arm.body, move);
                exits = Join(std::move(exits), std::move(flow), n);
            }
            flow = std::move(exits);
            return;
        }
        if (auto w = Is<While>(n)) { Loop(n, w->body, w->cond, true, false); return; }
        if (auto f = Is<ForLoop>(n)) { Visit(f->iter); Loop(n, f->body, nullptr, true, false); return; }
        if (auto l = Is<LoopExpr>(n)) { Loop(n, l->body, nullptr, false, move); return; }
        if (auto b = Is<EarlyBlock>(n)) {
            jumps.push_back({ scope, false, move, flow });
            BlockBody(b->body, move);
            flow = Join(std::move(flow), std::move(jumps.back().exits), n);
            jumps.pop_back();
            return;
        }
        if (auto b = Is<Break>(n)) { JumpOut(n, false, b->val); return; }
        if (Is<Continue>(n)) { JumpOut(n, true, nullptr); return; }
        if (auto b = Is<Binary>(n); b && (b->op == T_ANDAND || b->op == T_OROR)) {
            Visit(b->left);
            auto skip = flow;
            Visit(b->right);
            flow = Join(std::move(skip), std::move(flow), n);
            return;
        }

        if (n->task_box_child && !(Is<Call>(n) && Is<Call>(n)->own_task)) {
            if (!move)
                tc.Error(n, "an owned value must be moved or passed to a foreign borrow");
            if (auto id = Is<Ident>(n)) {
                if (id->vdef && Owns(id->vdef->type)) {
                    auto &state = RequireHeld(id);
                    if (state.cleanup) tc.Error(id, cat("owned resource ", id->name, " is already claimed by defer"));
                    state.moved = true;
                }
                return;
            }
            if (auto c = Is<Call>(n)) {
                ResourceCall(c, Owns(c->task_box_child->argtypes[0]));
                return;
            }
            n->Children([&](Node *child) { Visit(child); });
            return;
        }
        if (auto id = Is<Ident>(n); id && id->vdef && id->vdef->borrows)
            tc.Error(id, cat("borrowed handle ", id->name, " can only be passed to a borrow parameter"));
        if (Owns(n) != move)
            tc.Error(n, move ? "an ownership transfer requires an owned value"
                             : "an owned value must be moved or passed to a foreign borrow");
        if (auto id = Is<Ident>(n); id && move) {
            auto &state = RequireHeld(id);
            if (state.cleanup) tc.Error(id, cat("owned resource ", id->name, " is already claimed by defer"));
            state.moved = true;
            return;
        }
        if (auto c = Is<Call>(n)) { ResourceCall(c, move); return; }
        if (auto sl = Is<StructLit>(n); sl && move) { Capture(sl); return; }
        if (move) tc.Error(n, "this expression cannot transfer ownership");
        n->Children([&](Node *child) { Visit(child); });
    }

public:
    explicit ResourceFlow(TypeCheck &tc) : tc(tc) {}

    void Check(FnSpec *spec) {
        current_spec = spec;
        if (spec->sf->task_foreign || spec->sf->task_erased || spec->sf->task_comb) return;  // The terminal callback consumes the descriptor.
        in_task_cleanup = spec->sf->task_stage && spec->sf->name.size() >= 8 &&
                          spec->sf->name.substr(spec->sf->name.size() - 8) == "#cleanup";
        if (!spec->sf->task_child_start && spec->rets.size() > 1 && any_of(spec->rets.begin(), spec->rets.end(),
                                          [&](TypeExpr *t) { return Owns(t); }))
            tc.Error(spec->sf->line, "return an owned value as the sole result");
        if (!spec->body) return;
        for (auto p : spec->params) {
            if (!Owns(p->type) || p->name == kClosureEnv) continue;
            if (p->isvar || spec->sf->isthread || spec->sf->isexport)
                tc.Error(p->line, "owned parameters require an immutable K parameter");
            flow.owners.emplace(p, Owner { scope });
        }
        if (spec->sf->isexport && !spec->rets.empty() && Owns(spec->rets[0]))
            tc.Error(spec->sf->line, "an export cannot return an owned resource");
        BlockBody(spec->body, !spec->rets.empty() && Owns(spec->rets[0]));
        Leave(0, spec->body);
    }

    void CheckGlobal(VarDecl *g) {
        for (auto v : g->defs)
            if (Owns(v->type)) tc.Error(v->line, "globals cannot hold owned resources");
        for (auto init : g->inits) Visit(init);
    }
};

class PureChecker {
    TypeCheck &tc;
    FnSpec *spec = nullptr;

    static VarDef *RootVar(Node *n) {
        while (n) {
            if (auto id = Is<Ident>(n)) return id->vdef;
            if (auto d = Is<Dot>(n)) { n = d->obj; continue; }
            if (auto ix = Is<Index>(n)) { n = ix->obj; continue; }
            if (auto u = Is<Unary>(n)) { n = u->child; continue; }
            return nullptr;
        }
        return nullptr;
    }

    void CheckWriteTarget(Node *target, Node *at) {
        auto vd = RootVar(target);
        if (!vd) {
            tc.Error(at, "pure fn cannot mutate external state");
            return;
        }
        if (vd->isglobal) {
            tc.Error(at, cat("pure fn cannot mutate global variable ", vd->name));
            return;
        }
        if (vd->ownerspec != spec) {
            tc.Error(at, cat("pure fn cannot mutate outer variable ", vd->name));
            return;
        }
        if (vd->isparam && IsRefOrSlice(vd->type)) {
            tc.Error(at, cat("pure fn cannot mutate through parameter ", vd->name));
            return;
        }
    }

    static bool IsImpureBuiltin(int b) {
        switch (b) {
            case B_PRINT:
            case B_EXIT:
            case B_HARDWARE_THREADS:
            case B_THREAD_SPAWN:
            case B_THREAD_SPAWN_CONTAINED:
            case B_THREAD_WAIT:
            case B_QPUT:
            case B_QGET:
            case B_QPOLL:
            case B_QLIMIT:
                return true;
            default:
                return false;
        }
    }

    void Visit(Node *n) {
        if (!n) return;
        if (auto id = Is<Ident>(n)) {
            if (auto vd = id->vdef) {
                if (vd->isglobal && vd->isvar)
                    tc.Error(id, cat("pure fn cannot read mutable global ", vd->name));
                else if (!vd->isglobal && vd->ownerspec && vd->ownerspec != spec && vd->isvar)
                    tc.Error(id, cat("pure fn cannot read outer mutable variable ", vd->name));
            }
            return;
        }
        if (auto a = Is<Assign>(n)) {
            CheckWriteTarget(a->lval, a);
            Visit(a->lval);
            Visit(a->rhs);
            return;
        }
        if (auto inc = Is<IncDec>(n)) {
            CheckWriteTarget(inc->lval, inc);
            Visit(inc->lval);
            return;
        }
        if (auto c = Is<Call>(n)) {
            if (c->task_scope || c->native_task || c->own_task || c->task_cancel ||
                c->task_comb || c->task_await != TaskAwait::None) {
                tc.Error(c, "pure fn cannot start or await async tasks");
            }
            if (c->callable_call) {
                tc.Error(c, "pure fn cannot invoke an unchecked runtime callable");
            }
            if (c->builtin >= 0) {
                const auto &bd = BuiltinByKind(c->builtin);
                if (IsImpureBuiltin(c->builtin))
                    tc.Error(c, cat("pure fn cannot call impure builtin ", bd.name));
                auto an = c->ArgNodes();
                if ((bd.flags & BF_WRITE) && !an.empty())
                    CheckWriteTarget(an[0], c);
                if ((bd.flags & BF_OUTARG) && an.size() >= 2)
                    CheckWriteTarget(an[1], c);
            } else if (c->spec && !c->spec->sf->ispure) {
                tc.Error(c, cat("pure fn cannot call impure function ", c->spec->sf->qname));
            }
            for (auto ds : c->dispatch)
                if (ds && !ds->sf->ispure)
                    tc.Error(c, cat("pure fn cannot dispatch to impure function ", ds->sf->qname));
            for (const auto &fmt : c->fmtspecs)
                if (fmt.second && !fmt.second->sf->ispure)
                    tc.Error(c, cat("pure fn cannot call impure render function ", fmt.second->sf->qname));
            n->Children([&](Node *ch) { Visit(ch); });
            if (c->fvbody) Visit(c->fvbody);
            return;
        }
        // Do not descend into a nested function's declaration body here; each
        // specialization is checked in its own pass if marked pure.
        if (Is<FnDecl>(n)) return;
        n->Children([&](Node *ch) { Visit(ch); });
    }

public:
    explicit PureChecker(TypeCheck &tc) : tc(tc) {}

    void Check(FnSpec *sp) {
        if (!sp || !sp->sf->ispure) return;
        spec = sp;
        for (size_t i = 0; i < sp->params.size(); i++) {
            auto p = sp->params[i];
            if (p->name == kClosureEnv) continue;
            if (p->borrows)
                tc.Error(p->line, cat("pure fn parameter ", p->name, " cannot borrow an owned handle"));
            if (tc.HasOwnership(p->type))
                tc.Error(p->line, cat("pure fn parameter ", p->name, " cannot take an owned resource"));
            if (IsRefOrSlice(p->type) && !p->type->cq)
                tc.Error(p->line, cat("pure fn parameter ", p->name, " must be read-only (const) or passed by value"));
        }
        if (sp->sf->isextern || !sp->body) return;
        Visit(sp->body);
    }
};

inline void TypeCheck::CheckOwnedProgram() {
    for (auto g : ast.globals) ResourceFlow(*this).CheckGlobal(g);
    for (auto sp : ast.fnspecs) {
        if (sp->failed || sp->sf->broken || sp->sf->brokensig) continue;
        ResourceFlow(*this).Check(sp);
        if (sp->sf->task_flow) TaskLiveness(*this, sp).Check();
    }
}

inline void TypeCheck::CheckPureProgram() {
    for (auto sp : ast.fnspecs) {
        if (sp->failed || sp->sf->broken || sp->sf->brokensig) continue;
        if (sp->sf->ispure) PureChecker(*this).Check(sp);
    }
}

} // namespace klang
