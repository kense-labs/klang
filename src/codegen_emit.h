// K compiler — codegen's function bodies (definitions of CodeGen
// members, codegen.h): named results (§7.3), the two top-caching modes,
// element-run twins (C.3), and the emission of every specialization, the
// globals (§11.1) and main.
#pragma once

namespace klang {

// ------------------------------------------------------------------
// Function bodies.

// §7.3 for a body the optimizer spliced in: an inlined call in a
// construction context still has a destination, so bind the block's named
// result to it rather than to a stack of its own -- its elements are then
// written where the value has to end up, and the `return` only completes
// the receiving metadata. Applies where the local's raw elements are
// exactly the ones the destination wants; returns the bound local, or null.
inline const VarDef *CodeGen::OpenIbNrvo(InlineBlock *ib, const Dst &d) {
    if (d.k != DK_STACK || !ib->spec || ib->spec->rets.size() != 1) return nullptr;
    auto vd = NamedResult(ib->body, ib->sf, 1, 0);
    if (!vd || !IsBytesT(vd->type) || nrvo.count(vd)) return nullptr;
    auto ct = vd->type;
    NrvoDest nd;
    nd.stk = d.s;
    nd.inlined = true;
    if (!IsResz(ct)) {
        // A packed value of the same layout needs no separate metadata:
        // its declaration and every return can share the destination.
        if (!d.lenlv.empty() || !d.t || !TEq(ct, d.t)) return nullptr;
        nrvo[vd] = nd;
        return vd;
    }
    if (!d.lenlv.empty()) {
        // An element-run or resizable receiver: raw elements plus a count.
        if (!d.t) return nullptr;
        auto elems = ct->kind == TY_ARRAY && d.t->kind == TY_ARRAY &&
                     (IsResz(d.t) || d.t->arr->akind == A_VAR) &&
                     TEq(ct->arr->sub, d.t->arr->sub);
        if (!TEq(ct, d.t) && !elems) return nullptr;
        nd.lenlv = d.lenlv;
        nd.fo = IsFrameObj(ct);
    } else {
        // A value receiver: the elements need a length prefix in front of
        // them. Its storage is the one the call itself would have written
        // -- the result type's, retargeted to the slot's when the receiver
        // names one (the retarget GenConstruct does at the leaf).
        auto at = ib->spec->rets[0];
        if (!at || at->kind != TY_ARRAY || at->arr->akind != A_VAR) return nullptr;
        if (d.t) {
            if (d.t->kind != TY_ARRAY || d.t->arr->akind != A_VAR ||
                !TEq(d.t->arr->sub, at->arr->sub)) return nullptr;
            at = d.t;
        }
        if (ct->kind != TY_ARRAY || !TEq(ct->arr->sub, at->arr->sub)) return nullptr;
        nd.prefix = true;
        nd.ls = LenStore(at->arr);
    }
    nrvo[vd] = nd;
    return vd;
}

// What `d`, bound to `init`, stands for (refalias): the resizable or root variable
// `&v` names, or the reference variable an identifier names, followed
// through that one's own alias. Null where d has to be a C variable: it can
// be rebound, a nested function captures it (and is handed its address),
// it is pool-shaped, or the initializer is anything but such a name. A
// parameter, an alias, and a captured reference that cannot be rebound hold
// the same value as long as d is live; a resizable variable's header and
// stack never move, nor do a root owner's descriptor slots.
inline const VarDef *CodeGen::AliasTarget(VarDef *d, Node *init, Node *&path) {
    path = nullptr;
    auto cache_ref = [&](TypeExpr *t) {
        return IsFatRef(t) || (t->kind == TY_REF && IsRoot(t->ref->sub));
    };
    if (!d || !init || !curspec || d->isvar || d->isglobal || d->reusable || d->task_saved_ref || !d->type ||
        !cache_ref(d->type) || d->type->ref->optional || PrefVar(d) || d->captured ||
        capturedvars.count(d))
        return nullptr;
    // A reference variable that stands for its whole life for what it holds:
    // a parameter, an alias, a captured reference, none of them rebindable.
    auto fixedref = [&](const VarDef *t) -> const VarDef * {
        if (!t || !t->type || !cache_ref(t->type)) return nullptr;
        if (refalias.count(t)) return t;
        if (t->isvar || t->isglobal || t->reusable || PrefVar(t)) return nullptr;
        for (auto p : curspec->params) if (p == t) return t;
        for (auto fv : curinfo->freevars) if (fv == t) return t;
        return nullptr;
    };
    if (auto u = Is<Unary>(init); u && u->op == T_BITAND) {
        if (!u->child->exprtype || !TEq(d->type->ref->sub, u->child->exprtype)) return nullptr;
        if (auto id = Is<Ident>(u->child)) {
            auto t = id->vdef;
            if (!t || !t->type || t->reusable || (!IsResz(t->type) && !IsRoot(t->type)))
                return nullptr;
            return t;
        }
        // A frame object's tail, by fields from a variable that holds the
        // object or from a reference that stands for one: a C member of a
        // header that never moves, on the object's own stack. A reference
        // field on the way can be rebound, and leads elsewhere anyway.
        auto n = u->child;
        Dot *component = nullptr;
        while (auto dot = Is<Dot>(n)) {
            if (!dot->IsField() || !dot->obj->exprtype) return nullptr;
            component = dot;
            n = dot->obj;
            if (!Is<Ident>(n) && n->exprtype->kind == TY_REF) return nullptr;
        }
        auto id = Is<Ident>(n);
        if (n == u->child || !id || !id->vdef || !id->vdef->type) return nullptr;
        auto t = id->vdef;
        if (component && IsRoot(t->type)) t = t->components[component->fieldidx];
        if (IsResz(t->type) ? t->reusable : !fixedref(t)) return nullptr;
        path = u->child;
        return t;
    }
    auto id = Is<Ident>(init);
    auto t = id ? id->vdef : nullptr;
    if (!t || !t->type || !init->exprtype || !TEq(init->exprtype, d->type)) return nullptr;
    // A receiver the checker takes the reference of in place.
    if ((IsResz(t->type) || IsRoot(t->type)) && !t->reusable && TEq(d->type->ref->sub, t->type))
        return t;
    if (!TEq(t->type, d->type)) return nullptr;
    if (auto it = refalias.find(t); it != refalias.end()) {
        if (auto pit = aliaspath.find(t); pit != aliaspath.end()) path = pit->second;
        return it->second;
    }
    return fixedref(t);
}

// `&x` or `&x.f.g` of a variable: a reference that, made here, is only
// handed on -- to a call, which syncs whatever it is handed a stack in, into
// a value, which is passed to calls the same way or read back out of a field
// (where it counts again), or to an alias, which stands for what it names.
inline bool CodeGen::HandedRef(Node *n) {
    auto un = Is<Unary>(n);
    return un && un->op == T_BITAND && Is<Ident>(FieldChainRoot(un->child, false));
}

// The node a run of field accesses `x.f.g` starts from (n itself where n is
// no field access), or null where the run takes a property or a variant
// constant, or goes through a reference not held in a variable: a reference
// field can be rebound, and leads to another stack anyway. With `typed`, an
// object without a type gives null too.
inline Node *CodeGen::FieldChainRoot(Node *n, bool typed) {
    while (auto d = Is<Dot>(n)) {
        if (!d->IsField() || (typed && !d->obj->exprtype)) return nullptr;
        n = d->obj;
        if (!Is<Ident>(n) && n->exprtype && n->exprtype->kind == TY_REF) return nullptr;
    }
    return n;
}

// Every binding of the body that AliasTarget accepts, in source order, so
// that an alias of an alias resolves to the first one's target.
inline void CodeGen::FindRefAliases(FnSpec *sp) {
    for (auto p : sp->params)
        if (auto it = knownrootparams.find(p); it != knownrootparams.end()) refalias[p] = it->second;
    auto bind = [&](VarDef *d, Node *init) {
        Node *path = nullptr;
        auto t = AliasTarget(d, init, path);
        if (!t) return;
        refalias[d] = t;
        if (path) aliaspath[d] = path;
    };
    function<void(Node *)> walk = [&](Node *n) {
        if (!n) return;
        if (auto vd = Is<VarDecl>(n); vd && vd->defs.size() == vd->inits.size()) {
            for (size_t i = 0; i < vd->defs.size(); i++) bind(vd->defs[i], vd->inits[i]);
        }
        if (auto c = Is<Call>(n); c && c->fvbody) {
            for (size_t i = 0; i < c->fvparams.size() && i < c->args.size(); i++)
                bind(c->fvparams[i], c->args[i]);
        }
        RunChildren(n, walk);
    };
    walk(sp->body);
}

// Which classes of stacks this specialization caches the tops of (see the
// note above toporder in codegen.h). A reference to a resizable carries its
// stack inside the reference value, so it is a second spelling of a stack the
// body may also name directly; each class is cached only where nothing the
// body holds can be such a second spelling of one of its stacks:
//  * its own indexed stacks, which only a fat reference rooted at one of its
//    own locals could also name: none may be held anywhere but in a
//    parameter, a free variable or an alias. A fat reference read out of a
//    field or an element, returned by a call, or held in a variable of any
//    other kind can be dereferenced right here, and might be one. Taking one
//    of a variable does not count: that value is only handed on;
//  * the globals' dedicated stacks, which a parameter or a captured
//    reference may also be rooted at: any such parameter must be a proven
//    alias of its global owner, and there must be no captured reference;
//  * its captured resizables' stacks (`<fv>_stk`), likewise: a parameter or
//    a captured reference might be rooted at the same variable; and one
//    that is its function's named result lives at that function's
//    destination, where a `return ... from` to it builds its value, so
//    there must be no such return here either;
//  * its return destinations (`k_dst<i>`), which a caller may hand over as
//    a global's stack, a parameter's, or one a captured variable is on:
//    none of those may be named, and nothing returns to a k_fdst_ channel;
//  * its reference parameters' stacks, where RefTopsOk clears it.
// Own stacks never meet another class: a caller's expressions cannot name
// them. Of the rest, no two classes that could share a stack are cached
// together.
inline void CodeGen::PlanTopClasses(FnSpec *sp) {
    topown = topglob = topcap = topdst = reftops = false;
    auto &fvs = sinfo[sp].freevars;
    auto isparam = [&](const VarDef *v) {
        return std::find(sp->params.begin(), sp->params.end(), v) != sp->params.end();
    };
    auto isfv = [&](const VarDef *v) { return std::find(fvs.begin(), fvs.end(), v) != fvs.end(); };
    // A pool reference carries its stack (and its freelist's) as well.
    auto carries = [&](const VarDef *v) {
        return v && (PrefVar(v) || (v->type && v->type->kind == TY_REF &&
                                   (IsResz(v->type->ref->sub) || IsRoot(v->type->ref->sub))));
    };
    auto fatparam = false, fatfv = false, capresz = false, globals = false, unknown = false;
    for (size_t i = 0; i < sp->params.size(); i++) {
        if (knownrootparams.count(sp->params[i])) globals = true;
        else if (carries(sp->params[i]) || IsPoolParam(sp, i)) fatparam = true;
    }
    for (auto fv : fvs) {
        if (fv->reusable || carries(fv)) fatfv = true;
        else if (fv->type && (IsResz(fv->type) || IsRoot(fv->type))) capresz = true;
    }
    // A return exiting this function or an inlined body stays here; any
    // other target constructs into a k_fdst_ channel (§7.9).
    set<SFunction *> localexits { sp->sf };
    auto farreturn = false;
    function<void(Node *)> ibs = [&](Node *n) {
        if (!n) return;
        if (auto ib = Is<InlineBlock>(n)) localexits.insert(ib->sf);
        RunChildren(n, ibs);
    };
    ibs(sp->body);
    function<void(Node *)> walk = [&](Node *n) {
        if (!n) return;
        if (n->exprtype && (IsFatRef(n->exprtype) ||
            (n->exprtype->kind == TY_REF && IsRoot(n->exprtype->ref->sub)))) {
            if (!Is<Ident>(n) && !HandedRef(n)) unknown = true;
        }
        // A projected reference is used here, without a call boundary to
        // synchronize its owner's cached components (including inlined &x).
        if (auto d = Is<Dot>(n); d && d->obj && d->obj->exprtype &&
            d->obj->exprtype->kind == TY_REF && IsRoot(d->obj->exprtype->ref->sub) &&
            !Is<Ident>(d->obj)) unknown = true;
        if (auto r = Is<Return>(n); r && !localexits.count(r->target)) farreturn = true;
        NodeVars(n, [&](const VarDef *v) {
            if (!v) return;
            if (carries(v) && !refalias.count(v) && !isparam(v) && !isfv(v)) unknown = true;
            if (v->isglobal && v->type && (IsBytesT(v->type) || HoldsFatRef(v->type)))
                globals = true;
        });
        RunChildren(n, walk);
    };
    walk(sp->body);
    auto nonfixedret = false;
    for (auto rt : sp->rets) nonfixedret |= IsBytesT(rt);
    topown = !unknown;
    topglob = topown && !fatparam && !fatfv;
    topcap = topglob && capresz && !farreturn;
    topdst = topglob && !capresz && !globals && nonfixedret && !farreturn && !fromids.count(sp);
    reftops = !topglob && RefTopsOk(sp, farreturn);
    cachetops = topown || reftops;
}

// Whether this specialization may cache the tops of the stacks it reaches
// through its reference parameters (the reftops mode; see the note above
// toporder). Every condition below rules out a second spelling of one of
// those stacks, or a way for one to move without a mark:
//  * each fat reference in the body is a parameter, named directly, so
//    `<p>.stk` is its one spelling and is in scope throughout. A reference
//    from a field, an element or an `&` here has no parameter to name;
//  * the fat parameters' root classes are distinct and every one of them
//    was rooted exactly at its call sites, which is what §10.2 proves
//    distinct: two exact roots that differ are two variables. An inexact
//    root only bounds a lifetime (§9.5), so two of them may still be one
//    stack, and two parameters in one class are not proven equal either;
//    both cases would need one cache for two stacks. With more than one fat
//    parameter every root must also be concrete (RootArg::concrete): a class
//    standing for a caller's own parameter may otherwise name a global, or a
//    variable that caller passes as another argument;
//  * nothing else the body names can be one of those stacks: no global of
//    a parameter's pointee type (a reference parameter may well be rooted
//    at one, and the specialization key does not record which), no captured
//    or by-value resizable, no return destination, and no long-distance
//    return channel: neither this function's own nor the one a return here
//    to a function further out constructs into (`farreturn`), a stack this
//    body cannot place (§7.9).
inline bool CodeGen::RefTopsOk(FnSpec *sp, bool farreturn) {
    auto rootref = [&](TypeExpr *t) { return t->kind == TY_REF && IsRoot(t->ref->sub); };
    auto hasroots = false, hasfat = false;
    for (auto pt : sp->argtypes) {
        hasroots |= rootref(pt);
        hasfat |= IsFatRef(pt);
    }
    // A separately passed component can alias its owner parameter. Keep the
    // shared top in that case; no runtime non-aliasing promise is introduced.
    if (hasroots && hasfat) return false;
    for (auto fv : sinfo[sp].freevars)
        if (fv->type && (IsRoot(fv->type) ||
            (fv->type->kind == TY_REF && IsRoot(fv->type->ref->sub)))) return false;
    set<const VarDef *> fatparams, classes;
    vector<TypeExpr *> pointees;
    auto concrete = true;
    for (size_t i = 0; i < sp->params.size(); i++) {
        auto vd = sp->params[i];
        auto pt = sp->argtypes[i];
        if (!IsFatRef(pt) && !rootref(pt)) continue;
        if (rootref(pt) && vd->isvar) return false;
        if (!vd->refrootknown || !vd->ref.Root() || !vd->ref.Exact() ||
            !classes.insert(vd->ref.Root()).second)
            return false;
        fatparams.insert(vd);
        if (rootref(pt)) {
            for (auto ft : SI(pt->ref->sub)->ftypes)
                if (ft && IsResz(ft)) pointees.push_back(ft);
        } else pointees.push_back(pt->ref->sub);
        concrete &= i < sp->roots.size() && sp->roots[i].concrete;
    }
    if (fatparams.empty() || (fatparams.size() > 1 && !concrete)) return false;
    for (auto pt : sp->argtypes) if (IsResz(pt)) return false;
    for (auto rt : sp->rets) if (IsBytesT(rt)) return false;
    if (fromids.count(sp) || farreturn) return false;
    for (auto fv : sinfo[sp].freevars)
        if (fv->reusable || (fv->type && (IsResz(fv->type) || IsFatRef(fv->type))))
            return false;
    auto ok = true;
    // A frame object's tail has its own addressable header (C.2), but
    // shares the owner's data stack. A parameter may therefore name the
    // whole global, any nested frame-object tail, or the final array.
    auto maybeparam = [&](TypeExpr *gt) {
        for (;;) {
            for (auto pt : pointees) if (TEq(pt, gt)) return true;
            if (!IsFrameObj(gt)) return false;
            auto si = SI(gt);
            gt = si->ftypes[LastRealField(si->st->fields)];
        }
    };
    // An alias stands for a parameter or for a resizable variable, whose
    // spelling it shares; the variable's own identifier is checked where its
    // binding names it.
    auto check = [&](const VarDef *v) {
        if (!v || !v->type) return;
        if ((IsFatRef(v->type) || rootref(v->type)) &&
            !fatparams.count(v) && !refalias.count(v)) ok = false;
        if (v->isglobal && IsBytesT(v->type) && maybeparam(v->type)) ok = false;
        if (v->isglobal && IsRoot(v->type))
            for (auto c : v->components)
                if (c && IsBytesT(c->type) && maybeparam(c->type)) ok = false;
    };
    function<void(Node *)> walk = [&](Node *n) {
        if (!n || !ok) return;
        if (auto d = Is<Dot>(n); d && d->obj && d->obj->exprtype &&
            rootref(d->obj->exprtype) && !Is<Ident>(d->obj)) {
            ok = false;
            return;
        }
        if (n->exprtype && (IsFatRef(n->exprtype) || rootref(n->exprtype))) {
            // A reference taken of a variable is only handed on: to a call,
            // which syncs everything it is handed a stack in, or to an alias.
            auto id = Is<Ident>(n);
            if (!HandedRef(n) && (!id || !(fatparams.count(id->vdef) || refalias.count(id->vdef)))) {
                ok = false;
                return;
            }
        }
        NodeVars(n, check);
        // A conversion into an index or bound type checks against its
        // array's global header (IndexTypeCheck), which the body need not
        // name otherwise.
        if (auto c = Is<AsCast>(n); c && c->totype && c->totype->ix) check(c->totype->ix->arr);
        RunChildren(n, walk);
    };
    walk(sp->body);
    return ok;
}

inline void CodeGen::ResetFnState() {
    toporder.clear();
    lenslots.clear();
    growth.clear();
    loopparent.clear();
    loopcons.clear();
    loopstack.clear();
    loopflushes.clear();
    markers = false;
    refstkexprs.clear();
    capstkexprs.clear();
    cachetops = false;
    reftops = false;
    topown = topglob = topcap = topdst = false;
    vnames.clear();
    refalias.clear();
    aliaspath.clear();
    aliasbound.clear();
    views.clear();
    fieldviews.clear();
    vstk.clear();
    vpool.clear();
    poolbases.clear();
    fvptr.clear();
    fnused.clear();
    fnnextsuffix.clear();
    nrvo.clear();
    fdstsaves.clear();
    openat.clear();
    dsttop0.clear();
    cscopes.clear();
    body.clear();
    lastlinefile = -1;
    lastlineno = -1;
    lastlinepos = (size_t)-1;
    tmpn = 0;
    stknext = 0;
    stkmax = 0;
    ind = 1;
    termjump = false;
}

// The element-run twin of a spec (C.3): same body compiled to emit raw
// elements at the destination plus a count, instead of a [len][elems]
// value. Returns its C name, or "" when the spec cannot have one.
inline string CodeGen::EnsureEr(FnSpec *sp) {
    auto it = ernames.find(sp);
    if (it != ernames.end()) return it->second;
    auto rt = sp->rets.size() == 1 ? sp->rets[0] : nullptr;
    auto ok = rt && rt->kind == TY_ARRAY && rt->arr->akind == A_VAR && sp->body &&
              !sp->sf->task_join && !fromids.count(sp);
    if (!ok) return ernames[sp] = "";
    auto name = Unique(cat(sinfo[sp].cname, "_er"));
    ernames[sp] = name;
    auto ret = SigRet(sp), params = SigParams(sp, false, true);
    Append(protos, "static ", FnAttrs(sp), ret, " ", name, "(", params, ");\n");
    erqueue.push_back(sp);
    return name;
}

// The members of C type ct in order, where a brace initializer of the
// generated code gives them all; none for any other type.
inline vector<string> CodeGen::BraceFields(const string &ct) {
    if (ct == "k_rref") return { "hdr", "stk" };
    if (ct == "k_rhdr") return { "base", "len" };
    if (slicects.count(ct)) return { "data", "len" };
    return {};
}

// The top-level elements of a brace initializer "{ a, b }", split at the
// commas outside parentheses, brackets, braces and literals.
inline vector<string> CodeGen::SplitBraceInit(const string &init) {
    vector<string> parts;
    auto trim = [](string s) {
        auto b = s.find_first_not_of(' '), e = s.find_last_not_of(' ');
        return b == string::npos ? string() : s.substr(b, e - b + 1);
    };
    if (init.size() < 2 || init.front() != '{' || init.back() != '}') return parts;
    auto body = init.substr(1, init.size() - 2);
    int depth = 0;
    size_t start = 0;
    for (size_t i = 0; i < body.size(); i++) {
        auto c = body[i];
        if (c == '"' || c == '\'') {
            for (i++; i < body.size() && body[i] != c; i++)
                if (body[i] == '\\') i++;
        } else if (c == '(' || c == '[' || c == '{') {
            depth++;
        } else if (c == ')' || c == ']' || c == '}') {
            depth--;
        } else if (c == ',' && !depth) {
            parts.push_back(trim(body.substr(start, i - start)));
            start = i + 1;
        }
    }
    parts.push_back(trim(body.substr(start)));
    for (auto &p : parts)
        if (p.empty()) return {};
    return parts;
}

// Moves every declaration of an aggregate-typed C local (a struct, array,
// slice or header typedef; never a scalar or a pointer) out of a finished
// body into a block of declarations for the function's opening brace,
// leaving an initializer behind as an assignment. MSVC 19.44 through 19.51
// at any optimization level miscompiles a read through a *copy* of a
// struct that holds the address of a block-scoped local -- the local's
// stores are treated as dead -- and a slice of a fixed array declared in
// a loop body, passed to an inlined callee, is exactly that shape. A local
// declared at function scope is handled correctly, and every name is
// unique within its function (Unique2), which is what makes the move safe.
inline string CodeGen::HoistAggregateDecls(string &b) {
    static const unordered_set<string> keep = {
        "int8_t", "int16_t", "int32_t", "int64_t", "uint8_t", "uint16_t", "uint32_t",
        "uint64_t", "float", "double", "int", "char", "size_t", "void", "return", "goto",
        "break", "continue", "else", "do", "case", "default", "static", "const", "extern",
        "volatile", "register", "unsigned", "signed", "long", "short", "struct", "union",
        "enum", "typedef", "if", "for", "while", "switch",
    };
    auto isid = [](char c) { return isalnum((unsigned char)c) || c == '_'; };
    string decls, out;
    out.reserve(b.size());
    size_t pos = 0;
    while (pos < b.size()) {
        auto nl = b.find('\n', pos);
        if (nl == string::npos) nl = b.size();
        string_view line(b.data() + pos, nl - pos);
        pos = nl + 1;
        size_t i = 0;
        while (i < line.size() && line[i] == ' ') i++;
        auto indent = i;
        auto ts = i;
        while (i < line.size() && isid(line[i])) i++;
        string type(line.substr(ts, i - ts));
        bool hoist = false;
        string name, init;
        if (!type.empty() && !isdigit((unsigned char)type[0]) && !keep.count(type) &&
            i < line.size() && line[i] == ' ') {
            i++;
            auto ns = i;
            while (i < line.size() && isid(line[i])) i++;
            name = string(line.substr(ns, i - ns));
            if (!name.empty() && !isdigit((unsigned char)name[0])) {
                auto rest = line.substr(i);
                if (rest == ";") hoist = true;
                else if (rest.size() > 4 && rest.substr(0, 3) == " = " && rest.back() == ';') {
                    init = string(rest.substr(3, rest.size() - 4));
                    hoist = true;
                }
            }
        }
        if (!hoist) {
            out.append(line);
            out += '\n';
            continue;
        }
        Append(decls, "    ", type, " ", name, ";\n");
        if (!init.empty()) {
            out.append(indent, ' ');
            if (init[0] != '{') {
                Append(out, name, " = ", init, ";\n");
                continue;
            }
            // A brace initializer of a slice or core reference type gives
            // every member, and becomes their assignments: TinyCC compiles
            // a compound literal into a memset call that zeroes it, its
            // stores, and a copy. The members' values never read the
            // variable, whose declaration they initialized. Any other one
            // becomes a compound literal (C99).
            auto fs = BraceFields(type);
            auto vals = fs.empty() ? vector<string>() : SplitBraceInit(init);
            if (fs.empty() || vals.size() != fs.size()) {
                Append(out, name, " = (", type, ")", init, ";\n");
                continue;
            }
            for (size_t k = 0; k < fs.size(); k++)
                Append(out, k ? " " : "", name, ".", fs[k], " = ", vals[k], ";");
            out += '\n';
        }
    }
    b = out;
    return decls;
}

// A simd function (§7.12): its body once per instruction-set level above
// the baseline, each under that level's target attribute and compiled where
// the C compiler supports the level (K_SIMD, runtime.h), then the baseline
// under the function's own name, which starts by calling the highest
// version the CPU supports. Callers, prototypes and function values see one
// function. Every version computes what the baseline does: the C is the
// same text, its integer semantics are spelled out, and runtime.h keeps the
// C compiler from fusing a multiply and an add into one rounding in any of
// them, which the wider instruction sets would otherwise let it do.
inline void CodeGen::EmitSimdVersions(FnSpec *sp, const string &name, const string &params,
                                      const string &fnbody, vector<string> &names) {
    // The parameter list is `type name` declarations whose types are
    // typedef names or pointers to them; the names forward the call.
    string args;
    if (params != "void") {
        for (size_t b = 0; b <= params.size();) {
            auto e = std::min(params.find(',', b), params.size());
            auto nb = e;
            while (nb > b && (isalnum((unsigned char)params[nb - 1]) || params[nb - 1] == '_'))
                nb--;
            assert(nb < e);
            Append(args, args.empty() ? "" : ", ", string_view(params).substr(nb, e - nb));
            b = e + 1;
        }
    }
    auto ret = SigRet(sp);
    vector<string> versions(SIMD_LEVELS + 1);
    // Every version above the baseline has FMA, so math's mul_add fuses in
    // it whatever the target's mode (runtime.h).
    for (int lv = SIMD_LEVELS; lv >= 1; lv--) {
        versions[lv] = Unique(cat(name, "_simd", lv));
        names.push_back(versions[lv]);
        Append(code, "#if K_SIMD >= ", lv,
               "\n#undef K_MUL_ADD_MODE\n#define K_MUL_ADD_MODE fused\n",
               LineDirective(sp->sf->line), "K_SIMD_TARGET", lv,
               " static ", ret, " ", versions[lv], "(", params, ") {\n", fnbody,
               "}\n", ResetDebugLine(), "#undef K_MUL_ADD_MODE\n#define K_MUL_ADD_MODE K_MUL_ADD_BASE\n#endif\n");
    }
    Append(code, LineDirective(sp->sf->line), "static ", ret, " ", name, "(", params, ") {\n",
           "#if K_SIMD >= 1\n    switch (k_simd_level()) {\n");
    for (int lv = SIMD_LEVELS; lv >= 1; lv--) {
        if (lv > 1) Append(code, "#if K_SIMD >= ", lv, "\n");
        auto call = cat(versions[lv], "(", args, ")");
        if (ret == "void") Append(code, "    case ", lv, ": ", call, "; return;\n");
        else Append(code, "    case ", lv, ": return ", call, ";\n");
        if (lv > 1) Append(code, "#endif\n");
    }
    Append(code, "    }\n#endif\n", fnbody, "}\n", ResetDebugLine(), "\n");
}

inline void CodeGen::EmitForeignTaskJoin(FnSpec *sp) {
    if (taskcode.count(sp)) return;
    auto initial = sp->argtypes[0];
    auto result = sp->rets[0];
    if (IsLargeFixed(result)) Fail(sp->sf->line, "native task result exceeds native poll storage limit");
    usestasks = true;
    ResetFnState();
    curspec = sp;
    curinfo = &sinfo[sp];
    auto &info = sinfo[sp];
    auto params = SigParams(sp, true);
    auto name = info.cname;
    auto frame = Unique(cat(name, "_frame"));
    auto poll = Unique(cat(name, "_poll"));
    auto cancel = Unique(cat(name, "_cancel"));
    auto drain = Unique(cat(name, "_drain"));
    auto finish = Unique(cat(name, "_finish"));
    auto arm = Unique(cat(name, "_arm"));
    auto ops = Unique(cat(name, "_ops"));
    taskcode.emplace(sp, TaskCode { frame, ops, false });
    auto ret = SigRet(sp);
    SpecText entry { sp, false, code.size(), 0, { name } };
    Append(code, "typedef struct {\n    ", CT(initial), " initial;\n");
    Append(code, "    ", CT(result), " result;\n");
    if (info.located) Append(code, "    const k_loc *at;\n");
    Append(code, "} ", frame, ";\n");
    auto bind = [&](string_view type, const string &fn, string_view rest = {}) {
        Append(code, "static ", type, " ", fn, "(void *context", rest, ") {\n    ", frame,
               " *f = (", frame, " *)context;\n    const k_foreign_task *op = k_foreign_task_get(f->initial.",
               Sanitize("token"), ");\n");
    };
    bind("k_task_poll", poll);
    Append(code, "    return op && op->result_size == sizeof(f->result) ?\n",
           "        op->poll(op->frame, &f->result) : K_TASK_POLL_ERROR;\n}\n");
    bind("void", cancel);
    Append(code, "    if (op && op->request_cancel) op->request_cancel(op->frame);\n}\n");
    bind("bool", drain);
    Append(code, "    return !op || op->drain(op->frame);\n}\n");
    bind("void", finish, ", k_task_state state, bool started");
    Append(code, "    if (op) op->finish(op->frame, state, started);\n}\n");
    bind("bool", arm, ", const k_task_waker *waker");
    Append(code, "    return k_foreign_task_arm(op, waker);\n}\n");
    Append(code, "static const k_task_ops ", ops, " = { ", poll, ", ", cancel, ", ", drain, ", ", finish,
           ", ", arm, " };\nstatic ", ret, " ", name, "(", params, ") {\n    ", frame,
           " f;\n    f.initial = ", LocalName(sp->params[0]), ";\n");
    Append(code, "    if (!k_task_join_local(&f, &", ops, ")) k_abort(K_E_TAG, ", LocArgs(sp->sf->line), ");\n");
    Append(code, info.cret >= 0 ? "    return f.result;\n" : "    *k_r0 = f.result;\n", "}\n\n");
    entry.end = code.size();
    spectexts.push_back(std::move(entry));
    curspec = nullptr;
    curinfo = nullptr;
}

inline bool CodeGen::InitialHasErasedTask(TypeExpr *initial) {
    if (!initial || initial->kind != TY_STRUCT) return false;
    auto si = SI(initial);
    for (auto ft : si->ftypes)
        if (IsErasedTaskType(ft)) return true;
    return false;
}

inline void CodeGen::EmitCancelErasedInitial(TypeExpr *initial, FnSpec *cleanup,
                                             string_view sp_expr, string_view at_expr,
                                             string &out, string_view indent) {
    if (!initial || initial->kind != TY_STRUCT) return;
    auto si = SI(initial);
    set<string_view> cancelled_in_cleanup;
    if (cleanup && cleanup->body) {
        function<void(Node *)> scan = [&](Node *n) {
            if (!n) return;
            if (auto c = Is<Call>(n); c && c->task_cancel) {
                if (auto d = Is<Dot>(c->callee)) {
                    if (auto id = Is<Ident>(d->obj)) cancelled_in_cleanup.insert(id->name);
                }
            }
            RunChildren(n, scan);
        };
        scan(cleanup->body);
    }
    for (size_t fi = 0; fi < si->ftypes.size(); ++fi) {
        if (!IsErasedTaskType(si->ftypes[fi])) continue;
        auto fname = si->st->fields[fi].name;
        if (cancelled_in_cleanup.count(fname)) continue;
        Append(out, indent, "k_erased_task_cancel(f->initial.", Sanitize(fname), ".",
               Sanitize("token"), ", ", sp_expr, ", ", at_expr, ");\n");
    }
}

inline string CodeGen::EmitBoxTask(FnSpec *child_sp, FnSpec *erased_sp, const string &init_val) {
    usestasks = true;
    auto bname = task_boxes.at({ child_sp, erased_sp });
    auto rct = CT(erased_sp->argtypes[0]);
    auto tmp = T();
    L(rct, " ", tmp, " = ", bname, "(", init_val, ");");
    return tmp;
}

inline void CodeGen::EmitErasedTaskJoin(FnSpec *sp) {
    if (taskcode.count(sp)) return;
    auto initial = sp->argtypes[0];
    usestasks = true;
    ResetFnState();
    curspec = sp;
    curinfo = &sinfo[sp];
    auto &info = sinfo[sp];
    auto params = SigParams(sp, true);
    auto name = info.cname;
    auto frame = Unique(cat(name, "_frame"));
    auto poll = Unique(cat(name, "_poll"));
    auto cancel = Unique(cat(name, "_cancel"));
    auto drain = Unique(cat(name, "_drain"));
    auto finish = Unique(cat(name, "_finish"));
    auto arm = Unique(cat(name, "_arm"));
    auto ops = Unique(cat(name, "_ops"));
    taskcode.emplace(sp, TaskCode { frame, ops, false });
    auto ret = SigRet(sp);
    auto ict = CT(initial);
    auto loc_args = LocArgs(sp->sf->line);
    SpecText entry { sp, false, code.size(), 0, { name } };
    Append(code, "typedef struct {\n    ", ict, " initial;\n");
    EmitTaskResultFieldDecls(sp, code);
    if (info.needssp) Append(code, "    int64_t sp;\n");
    if (info.located) Append(code, "    const k_loc *at;\n");
    Append(code, "} ", frame, ";\n");
    auto sp_arg = info.needssp ? "f->sp" : "0";
    auto at_arg = info.located ? "f->at" : "NULL";
    auto tok = Sanitize("token");
    auto bind = [&](string_view type, const string &fn, string_view rest = {}) {
        Append(code, "static ", type, " ", fn, "(void *context", rest, ") {\n    ", frame,
               " *f = (", frame, " *)context;\n    k_erased_task_hdr *h = (k_erased_task_hdr *)(uintptr_t)f->initial.",
               tok, ";\n");
    };
    bind("k_task_poll", poll);
    Append(code, "    return h && h->vt && h->vt->poll ? h->vt->poll(h, f, ", sp_arg, ", ", at_arg,
           ") : K_TASK_POLL_ERROR;\n}\n");
    bind("void", cancel);
    Append(code, "    if (h && h->vt && h->vt->request_cancel) h->vt->request_cancel(h);\n}\n");
    bind("bool", drain);
    Append(code, "    return !h || !h->vt || !h->vt->drain || h->vt->drain(h, ", sp_arg, ", ", at_arg, ");\n}\n");
    bind("void", finish, ", k_task_state state, bool started");
    Append(code, "    if (h && h->vt && h->vt->finish) h->vt->finish(h, state, started, ", sp_arg, ", ", at_arg,
           ");\n    f->initial.", tok, " = 0;\n    if (state != K_TASK_SUCCEEDED) {\n");
    EmitTaskResultStackClose(sp, "f->", code, "        ");
    Append(code, "    }\n}\n");
    bind("bool", arm, ", const k_task_waker *waker");
    Append(code, "    return h && h->vt && h->vt->arm && h->vt->arm(h, waker);\n}\n");
    auto p0 = LocalName(sp->params[0]);
    Append(code, "static const k_task_ops ", ops, " = { ", poll, ", ", cancel, ", ", drain, ", ", finish,
           ", ", arm, " };\nstatic ", ret, " ", name, "(", params, ") {\n    ", frame,
           " f;\n    f.initial = ", p0, ";\n");
    EmitTaskResultStackInit(sp, "f.", code, "    ");
    if (info.needssp) Append(code, "    f.sp = k_sp;\n");
    if (info.located) Append(code, "    f.at = k_at;\n");
    Append(code, "    if (!k_task_join_local(&f, &", ops, ")) k_abort(K_E_TAG, ", loc_args, ");\n");
    EmitTaskJoinReturn(sp);
    Append(code, "}\n\n");
    entry.end = code.size();
    spectexts.push_back(std::move(entry));
    curspec = nullptr;
    curinfo = nullptr;
}

inline void CodeGen::EmitCombinatorTaskJoin(FnSpec *sp) {
    if (taskcode.count(sp)) return;
    const auto &children = sp->sf->task_comb_children;
    const bool is_select = sp->sf->task_comb == 2;
    for (auto ch : children) {
        EmitTaskJoin(ch);
        stackcalls[sp].push_back({ ch, 0, sp->sf->line });
    }
    auto initial = sp->argtypes[0];
    usestasks = true;
    ResetFnState();
    curspec = sp;
    curinfo = &sinfo[sp];
    auto &info = sinfo[sp];
    auto params = SigParams(sp, true);
    auto name = info.cname;
    auto frame = Unique(cat(name, "_frame"));
    auto poll = Unique(cat(name, "_poll"));
    auto cancel = Unique(cat(name, "_cancel"));
    auto drain = Unique(cat(name, "_drain"));
    auto finish = Unique(cat(name, "_finish"));
    auto arm = Unique(cat(name, "_arm"));
    auto ops = Unique(cat(name, "_ops"));
    taskcode.emplace(sp, TaskCode { frame, ops, true, false });
    auto ret = SigRet(sp);
    auto ict = CT(initial);
    auto loc_args = LocArgs(sp->sf->line);
    if (is_select && !sp->rets[0]->enu->varmode) (void)CT(sp->rets[0]);
    SpecText entry { sp, false, code.size(), 0, { name } };
    Append(code, "typedef struct {\n    ", ict, " initial;\n");
    EmitTaskResultFieldDecls(sp, code);
    if (info.needssp) Append(code, "    int64_t sp;\n");
    if (info.located) Append(code, "    const k_loc *at;\n");
    Append(code, "    uint8_t suspended;\n    bool cancelling;\n    uint32_t rr;\n");
    if (is_select) Append(code, "    int32_t winner;\n");
    for (size_t i = 0; i < children.size(); ++i) {
        Append(code, "    k_task_child ch", i, ";\n    ", taskcode.at(children[i]).frame, " cf", i, ";\n");
    }
    Append(code, "} ", frame, ";\n");

    auto emit_sync = [&](size_t i, string_view ind_str) {
        const auto &ci = sinfo.at(children[i]);
        if (ci.needssp) Append(code, ind_str, "f->cf", i, ".sp = f->sp;\n");
        if (ci.located) Append(code, ind_str, "f->cf", i, ".at = f->at;\n");
    };

    // poll
    Append(code, "static k_task_poll ", poll, "(void *context) {\n    ", frame,
           " *f = (", frame, " *)context;\n    if (f->suspended == 0) {\n",
           "        f->suspended = 1;\n        f->cancelling = false;\n        f->rr = 0;\n");
    if (is_select) Append(code, "        f->winner = -1;\n");
    for (size_t i = 0; i < children.size(); ++i) {
        auto cf = Sanitize(cat("c", i));
        Append(code, "        f->ch", i, " = (k_task_child){0};\n",
               "        K_MEMZERO(&f->cf", i, ", sizeof(f->cf", i, "));\n",
               "        f->cf", i, ".initial = f->initial.", cf, ";\n");
        emit_sync(i, "        ");
        Append(code, "        if (!k_task_child_init(&f->ch", i, ", &f->cf", i, ", &",
               taskcode.at(children[i]).ops, ")) { f->suspended = 4; goto fail_drain; }\n");
    }
    Append(code, "    }\n    if (f->suspended == 1) {\n");
    if (!is_select) {
        Append(code, "        bool k_all_done = true;\n        uint32_t k_start = f->rr++;\n",
               "        for (uint32_t k_step = 0; k_step < ", children.size(), "u; ++k_step) {\n",
               "            switch ((k_start + k_step) % ", children.size(), "u) {\n");
        for (size_t i = 0; i < children.size(); ++i) {
            Append(code, "            case ", i, "u:\n",
                   "                if (f->ch", i, ".task.state != K_TASK_SUCCEEDED) {\n");
            emit_sync(i, "                    ");
            Append(code, "                    k_task_poll k_st = k_task_child_poll(&f->ch", i, ");\n",
                   "                    if (k_st == K_TASK_POLL_ERROR) { f->suspended = 4; goto fail_drain; }\n",
                   "                    if (k_st == K_TASK_POLL_PENDING) k_all_done = false;\n",
                   "                }\n                break;\n");
        }
        Append(code, "            }\n        }\n        if (!k_all_done) return K_TASK_POLL_PENDING;\n");
        size_t out_ri = 0;
        for (size_t i = 0; i < children.size(); ++i) {
            auto ch = children[i];
            for (size_t r = 0; r < ch->rets.size(); ++r) {
                auto rt = ch->rets[r];
                auto dst_rf = TaskResultField(out_ri);
                auto src_rf = TaskResultField(r);
                if (IsBytesT(rt)) {
                    auto dst_sf = TaskResultStkField(out_ri);
                    auto src_sf = TaskResultStkField(r);
                    Append(code, "        f->", dst_sf, " = f->cf", i, ".", src_sf, ";\n",
                           "        f->", dst_rf, " = f->cf", i, ".", src_rf, ";\n",
                           "        f->cf", i, ".", src_sf, " = NULL;\n");
                } else {
                    Append(code, "        f->", dst_rf, " = f->cf", i, ".", src_rf, ";\n");
                }
                ++out_ri;
            }
        }
        Append(code, "        f->suspended = 3;\n        return K_TASK_POLL_READY;\n    }\n");
    } else {
        Append(code, "        uint32_t k_start = f->rr++;\n",
               "        for (uint32_t k_step = 0; k_step < ", children.size(), "u; ++k_step) {\n",
               "            switch ((k_start + k_step) % ", children.size(), "u) {\n");
        for (size_t i = 0; i < children.size(); ++i) {
            Append(code, "            case ", i, "u: {\n");
            emit_sync(i, "                ");
            Append(code, "                k_task_poll k_st = k_task_child_poll(&f->ch", i, ");\n",
                   "                if (k_st == K_TASK_POLL_READY) {\n",
                   "                    f->winner = ", i, ";\n",
                   "                    f->suspended = 2;\n");
            for (size_t j = 0; j < children.size(); ++j)
                if (j != i) Append(code, "                    k_task_child_cancel(&f->ch", j, ");\n");
            Append(code, "                    goto drain_losers;\n                }\n",
                   "                if (k_st == K_TASK_POLL_ERROR) { f->suspended = 4; goto fail_drain; }\n",
                   "                break;\n            }\n");
        }
        Append(code, "            }\n        }\n        return K_TASK_POLL_PENDING;\n    }\n");
        Append(code, "    if (f->suspended == 2) {\n    drain_losers:;\n        bool k_drained = true;\n");
        for (size_t j = 0; j < children.size(); ++j) {
            Append(code, "        if (f->winner != ", j, " && f->ch", j,
                   ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch", j, ".task.state)) {\n");
            emit_sync(j, "            ");
            Append(code, "            if (!k_task_child_drain(&f->ch", j, ")) k_drained = false;\n        }\n");
        }
        Append(code, "        if (!k_drained) return K_TASK_POLL_PENDING;\n");
        auto et = sp->rets[0];
        auto ei = EIOf(et);
        if (et->enu->varmode) {
            auto ts = TagSize(ei->en);
            auto tct = IntCT(TagStore(ei->en));
            Append(code, "        k_task_stack_open(&f->result_stk0);\n",
                   "        f->result = f->result_stk0->top;\n",
                   "        switch (f->winner) {\n");
            for (size_t vi = 0; vi < children.size(); ++vi) {
                auto tval = TagConst(ei, (int)vi);
                Append(code, "        case ", vi, ": {\n");
                if (checked_data_stacks)
                    Append(code, "            k_stack_check(f->result_stk0->top, (uint64_t)", ts, ");\n");
                Append(code, "            *(", tct, " *)f->result_stk0->top = ", tval, ";\n",
                       "            f->result_stk0->top += ", ts, ";\n");
                const auto &vfts = ei->vftypes[vi];
                for (size_t fi = 0; fi < vfts.size(); ++fi) {
                    auto rt = vfts[fi];
                    auto src_rf = TaskResultField(fi);
                    if (IsBytesT(rt)) {
                        auto src_sf = TaskResultStkField(fi);
                        Append(code, "            {\n                size_t k_nb = (size_t)(f->cf", vi,
                               ".", src_sf, "->top - f->cf", vi, ".", src_rf, ");\n");
                        if (checked_data_stacks)
                            Append(code, "                k_stack_check(f->result_stk0->top, (uint64_t)k_nb);\n");
                        Append(code, "                if (k_nb) K_MEMCPY(f->result_stk0->top, f->cf", vi,
                               ".", src_rf, ", k_nb);\n                f->result_stk0->top += k_nb;\n",
                               "                k_task_stack_close(&f->cf", vi, ".", src_sf, ");\n            }\n");
                    } else {
                        auto rct = CT(rt);
                        auto fsz = FixedSize(rt);
                        Append(code, "            {\n                ", rct, " k_v = f->cf", vi, ".",
                               src_rf, ";\n");
                        if (fsz > 0) {
                            if (checked_data_stacks)
                                Append(code, "                k_stack_check(f->result_stk0->top, (uint64_t)",
                                       fsz, ");\n");
                            Append(code, "                K_MEMCPY(f->result_stk0->top, &k_v, ", fsz, ");\n",
                                   "                f->result_stk0->top += ", fsz, ";\n");
                        } else {
                            Append(code, "                (void)k_v;\n");
                        }
                        Append(code, "            }\n");
                    }
                }
                Append(code, "            break;\n        }\n");
            }
            Append(code, "        }\n");
        } else {
            Append(code, "        K_MEMZERO(&f->result, sizeof(f->result));\n",
                   "        switch (f->winner) {\n");
            for (size_t vi = 0; vi < children.size(); ++vi) {
                auto tval = TagConst(ei, (int)vi);
                auto vname = Sanitize(ei->en->variants[vi].name);
                Append(code, "        case ", vi, ":\n            f->result.tag = ", tval, ";\n");
                const auto &vf = ei->en->variants[vi].fields;
                for (size_t fi = 0; fi < vf.size(); ++fi) {
                    auto fname = Sanitize(vf[fi].name);
                    auto src_rf = TaskResultField(fi);
                    Append(code, "            f->result.u.v_", vname, ".", fname, " = f->cf", vi, ".",
                           src_rf, ";\n");
                }
                Append(code, "            break;\n");
            }
            Append(code, "        }\n");
        }
        Append(code, "        f->suspended = 3;\n        return K_TASK_POLL_READY;\n    }\n");
    }
    Append(code, "    if (f->suspended == 3) return K_TASK_POLL_READY;\n",
           "fail_drain:;\n    {\n        bool k_fdrained = true;\n");
    for (size_t j = 0; j < children.size(); ++j) {
        Append(code, "        if (f->ch", j, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch", j,
               ".task.state)) {\n            k_task_child_cancel(&f->ch", j, ");\n");
        emit_sync(j, "            ");
        Append(code, "            if (!k_task_child_drain(&f->ch", j, ")) k_fdrained = false;\n        }\n");
    }
    Append(code, "        return k_fdrained ? K_TASK_POLL_ERROR : K_TASK_POLL_PENDING;\n    }\n}\n");

    // cancel
    Append(code, "static void ", cancel, "(void *context) {\n    ", frame, " *f = (", frame, " *)context;\n",
           "    f->cancelling = true;\n    if (f->suspended > 0) {\n");
    for (size_t i = 0; i < children.size(); ++i)
        Append(code, "        if (f->ch", i, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch", i,
               ".task.state)) k_task_child_cancel(&f->ch", i, ");\n");
    Append(code, "    }\n}\n");

    // drain
    Append(code, "static bool ", drain, "(void *context) {\n    ", frame, " *f = (", frame, " *)context;\n",
           "    f->cancelling = true;\n    if (f->suspended == 0) return true;\n    bool k_drained = true;\n");
    for (size_t i = 0; i < children.size(); ++i) {
        Append(code, "    if (f->ch", i, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch", i,
               ".task.state)) {\n");
        emit_sync(i, "        ");
        Append(code, "        if (!k_task_child_drain(&f->ch", i, ")) k_drained = false;\n    }\n");
    }
    Append(code, "    return k_drained;\n}\n");

    // arm
    Append(code, "static bool ", arm, "(void *context, const k_task_waker *waker) {\n    ", frame,
           " *f = (", frame, " *)context;\n    if (f->suspended == 0 || f->suspended == 3) return false;\n",
           "    bool k_any = false;\n");
    for (size_t i = 0; i < children.size(); ++i) {
        Append(code, "    if (f->ch", i, ".task.state != K_TASK_EMPTY && !k_task_terminal(f->ch", i,
               ".task.state)) {\n        k_any = true;\n",
               "        if (!k_task_child_arm(&f->ch", i, ", waker)) return false;\n    }\n");
    }
    Append(code, "    return k_any;\n}\n");

    // finish
    Append(code, "static void ", finish, "(void *context, k_task_state state, bool started) {\n    ",
           frame, " *f = (", frame, " *)context;\n    if (!started || f->suspended == 0) {\n");
    for (size_t i = 0; i < children.size(); ++i) {
        auto cf = Sanitize(cat("c", i));
        Append(code, "        f->ch", i, " = (k_task_child){0};\n",
               "        K_MEMZERO(&f->cf", i, ", sizeof(f->cf", i, "));\n",
               "        f->cf", i, ".initial = f->initial.", cf, ";\n");
        emit_sync(i, "        ");
        Append(code, "        if (", taskcode.at(children[i]).ops, ".finish) ",
               taskcode.at(children[i]).ops, ".finish(&f->cf", i, ", K_TASK_CANCELLED, false);\n");
    }
    EmitTaskResultStackClose(sp, "f->", code, "        ");
    Append(code, "        return;\n    }\n");
    for (size_t i = 0; i < children.size(); ++i) {
        auto cf = Sanitize(cat("c", i));
        Append(code, "    if (f->ch", i, ".task.state == K_TASK_EMPTY) {\n",
               "        K_MEMZERO(&f->cf", i, ", sizeof(f->cf", i, "));\n",
               "        f->cf", i, ".initial = f->initial.", cf, ";\n");
        emit_sync(i, "        ");
        Append(code, "        if (", taskcode.at(children[i]).ops, ".finish) ",
               taskcode.at(children[i]).ops, ".finish(&f->cf", i, ", K_TASK_CANCELLED, false);\n",
               "    } else {\n",
               "        if (!k_task_terminal(f->ch", i, ".task.state)) {\n",
               "            k_task_child_cancel(&f->ch", i, ");\n");
        emit_sync(i, "            ");
        Append(code, "            while (!k_task_child_drain(&f->ch", i, ")) {}\n        }\n",
               "        k_task_scope_release(&f->ch", i, ".scope);\n");
        EmitTaskResultStackClose(children[i], cat("f->cf", i, "."), code, "        ");
        Append(code, "    }\n");
    }
    Append(code, "    if (state != K_TASK_SUCCEEDED) {\n");
    EmitTaskResultStackClose(sp, "f->", code, "        ");
    Append(code, "    }\n}\n");

    auto p0 = LocalName(sp->params[0]);
    Append(code, "static const k_task_ops ", ops, " = { ", poll, ", ", cancel, ", ", drain, ", ", finish,
           ", ", arm, " };\nstatic ", ret, " ", name, "(", params, ") {\n    ", frame,
           " f;\n    K_MEMZERO(&f, sizeof(f));\n    f.initial = ", p0, ";\n");
    if (info.needssp) Append(code, "    f.sp = k_sp;\n");
    if (info.located) Append(code, "    f.at = k_at;\n");
    Append(code, "    if (!k_task_join_local(&f, &", ops, ")) k_abort(K_E_TAG, ", loc_args, ");\n");
    EmitTaskJoinReturn(sp);
    Append(code, "}\n\n");
    entry.end = code.size();
    spectexts.push_back(std::move(entry));
    curspec = nullptr;
    curinfo = nullptr;
}

inline void CodeGen::EmitTaskBoxes() {
    for (const auto &[pair_sp, bname] : task_boxes) {
        auto child_sp = pair_sp.first;
        auto erased_sp = pair_sp.second;
        EmitTaskJoin(child_sp);
        EmitTaskJoin(erased_sp);
        usestasks = true;
        stackcalls[erased_sp].push_back({ child_sp, 0, child_sp->sf->line });
        const auto &cg_child = taskcode.at(child_sp);
        const auto &cg_erased = taskcode.at(erased_sp);
        const auto &ci = sinfo.at(child_sp);
        auto btype = Unique(cat(bname, "_t"));
        auto bpoll = Unique(cat(bname, "_poll"));
        auto bcancel = Unique(cat(bname, "_cancel"));
        auto bdrain = Unique(cat(bname, "_drain"));
        auto bfinish = Unique(cat(bname, "_finish"));
        auto barm = Unique(cat(bname, "_arm"));
        auto bvt = Unique(cat(bname, "_vt"));
        auto rct = CT(erased_sp->argtypes[0]);
        auto ict = CT(child_sp->argtypes[0]);
        auto tok = Sanitize("token");
        Append(code, "typedef struct {\n    k_erased_task_hdr hdr;\n    ", cg_child.frame,
               " inner;\n} ", btype, ";\n");
        Append(code, "static k_task_poll ", bpoll,
               "(void *box, void *dst_raw, int64_t sp, const void *at) {\n    ",
               btype, " *b = (", btype, " *)box;\n    (void)dst_raw; (void)sp; (void)at;\n");
        if (ci.needssp) Append(code, "    b->inner.sp = sp;\n");
        if (ci.located) Append(code, "    b->inner.at = (const k_loc *)at;\n");
        Append(code, "    k_task_poll st = ", cg_child.ops, ".poll(&b->inner);\n",
               "    if (st == K_TASK_POLL_READY) {\n");
        if (!erased_sp->rets.empty()) {
            Append(code, "        ", cg_erased.frame, " *dst = (", cg_erased.frame, " *)dst_raw;\n");
            for (size_t ri = 0; ri < erased_sp->rets.size(); ++ri) {
                auto rt = erased_sp->rets[ri];
                auto rf = TaskResultField(ri);
                if (IsBytesT(rt)) {
                    auto sf = TaskResultStkField(ri);
                    Append(code, "        dst->", sf, " = b->inner.", sf, ";\n",
                           "        dst->", rf, " = b->inner.", rf, ";\n",
                           "        b->inner.", sf, " = NULL;\n");
                } else {
                    Append(code, "        dst->", rf, " = b->inner.", rf, ";\n");
                }
            }
        }
        Append(code, "    }\n    return st;\n}\n");
        Append(code, "static void ", bcancel, "(void *box) {\n    ", btype, " *b = (", btype,
               " *)box;\n    if (", cg_child.ops, ".request_cancel) ", cg_child.ops,
               ".request_cancel(&b->inner);\n}\n");
        Append(code, "static bool ", bdrain, "(void *box, int64_t sp, const void *at) {\n    ",
               btype, " *b = (", btype, " *)box;\n    (void)sp; (void)at;\n");
        if (ci.needssp) Append(code, "    b->inner.sp = sp;\n");
        if (ci.located) Append(code, "    b->inner.at = (const k_loc *)at;\n");
        Append(code, "    return !", cg_child.ops, ".drain || ", cg_child.ops, ".drain(&b->inner);\n}\n");
        Append(code, "static void ", bfinish,
               "(void *box, k_task_state state, bool started, int64_t sp, const void *at) {\n    ",
               btype, " *b = (", btype, " *)box;\n    (void)sp; (void)at;\n");
        if (ci.needssp) Append(code, "    b->inner.sp = sp;\n");
        if (ci.located) Append(code, "    b->inner.at = (const k_loc *)at;\n");
        Append(code, "    if (", cg_child.ops, ".finish) ", cg_child.ops,
               ".finish(&b->inner, state, started);\n    free(b);\n}\n");
        Append(code, "static bool ", barm, "(void *box, const k_task_waker *waker) {\n    ",
               btype, " *b = (", btype, " *)box;\n    return ", cg_child.ops, ".arm && ",
               cg_child.ops, ".arm(&b->inner, waker);\n}\n");
        Append(code, "static const k_erased_task_vtable ", bvt, " = { ", bpoll, ", ", bcancel,
               ", ", bdrain, ", ", bfinish, ", ", barm, " };\n",
               "static ", rct, " ", bname, "(", ict, " init) {\n    ", btype, " *b = (", btype,
               " *)calloc(1, sizeof(*b));\n    if (!b) k_panic(\"out of memory allocating task\");\n",
               "    b->hdr.vt = &", bvt, ";\n    b->inner.initial = init;\n    ", rct,
               " out;\n    out.", tok, " = (uint64_t)(uintptr_t)b;\n    return out;\n}\n\n");
    }
}

inline void CodeGen::EmitTaskJoin(FnSpec *sp) {
    if (sp->sf->task_erased) { EmitErasedTaskJoin(sp); return; }
    if (sp->sf->task_foreign) { EmitForeignTaskJoin(sp); return; }
    if (sp->sf->task_comb) { EmitCombinatorTaskJoin(sp); return; }
    // The checked synthetic calls keep poll stages live and expose their
    // stack requirements. Execute them through the driver at the ABI level.
    auto [existing, inserted] = taskcode.try_emplace(sp);
    if (!inserted) {
        if (existing->second.frame.empty()) Fail(sp->sf->line, "await requires a finite child task frame");
        return;
    }
    auto &task = existing->second;
    usestasks = true;
    if (auto call = Is<Call>(sp->body->tail); call && call->spec->sf->task_flow) {
        EmitTaskFlowJoin(sp, call->spec, task);
        return;
    }
    struct Suspension {
        FnSpec *stage;
        TypeExpr *saved;
        Call *awaited;
        FnSpec *child;
    };
    vector<Suspension> sites;
    auto resume = sp->body->tail ? Is<Call>(sp->body->tail)->spec : nullptr;
    auto check_size = [&](TypeExpr *type) {
        if (type && IsLargeFixed(type)) Fail(sp->sf->line, "task frame value exceeds native poll storage limit");
    };
    bool has_child = false, has_cleanup = sp->task_cleanup != nullptr || HasTaskResultStacks(sp);
    for (const auto &site : sp->sf->task_suspensions) {
        if (site.stage_stmt >= sp->body->stmts.size()) break;
        auto checked_call = [](Node *n) {
            if (auto vd = Is<VarDecl>(n)) n = vd->inits[0];
            auto call = Is<Call>(n);
            assert(call && call->spec);
            return call;
        };
        auto stage = checked_call(sp->body->stmts[site.stage_stmt])->spec;
        if (!stage->record.mayreturn) {
            resume = stage;
            break;
        }
        auto awaited = site.child_stmt ? checked_call(sp->body->stmts[*site.child_stmt]) : nullptr;
        auto child = awaited ? awaited->spec : nullptr;
        if (child) EmitTaskJoin(child);  // Its frame is embedded and must be defined first.
        auto saved = stage->rets[0];
        check_size(saved);
        sites.push_back({ stage, saved, awaited, child });
        has_child |= child != nullptr;
        has_cleanup |= stage->task_cleanup != nullptr;
    }
    bool suspends = !sites.empty();
    assert(resume);
    auto initial = sp->argtypes[0];
    bool has_erased_input = InitialHasErasedTask(initial);
    has_cleanup |= has_erased_input;
    check_size(initial);
    for (auto rt : sp->rets) if (IsFix(rt)) check_size(rt);

    ResetFnState();
    curspec = sp;
    curinfo = &sinfo[sp];
    auto params = SigParams(sp, true);
    auto &info = sinfo[sp];
    auto name = info.cname;
    auto frame = task.frame = Unique(cat(name, "_frame"));
    auto poll = Unique(cat(name, "_poll"));
    auto ops = task.ops = Unique(cat(name, "_ops"));
    task.suspends = suspends;
    task.has_child = has_child;
    auto ret = SigRet(sp);
    SpecText entry { sp, false, code.size(), 0, { name } };
    Append(code, "typedef struct {\n    ", CT(initial), " initial;\n");
    if (suspends) {
        Append(code, "    int suspended;\n    union {\n");
        for (size_t i = 0; i < sites.size(); ++i) {
            const auto &site = sites[i];
            Append(code, "        struct { ", CT(site.saved), " saved; ");
            if (site.child) Append(code, taskcode.at(site.child).frame, " child_frame; ");
            Append(code, "} s", i, ";\n");
        }
        Append(code, "    } wait;\n");
    }
    if (has_child) Append(code, "    k_task_child child;\n");
    EmitTaskResultFieldDecls(sp, code);
    if (info.needssp) Append(code, "    int64_t sp;\n");
    if (info.located) Append(code, "    const k_loc *at;\n");
    Append(code, "} ", frame, ";\nstatic k_task_poll ", poll, "(void *context) {\n    ",
           frame, " *f = (", frame, " *)context;\n");
    auto emit_poll_call = [&](FnSpec *stage, const vector<string> &inputs,
                              const vector<string> &outputs, string_view indent,
                              bool result_stacks = false) {
        const auto &stageinfo = sinfo[stage];
        if (stageinfo.hasrf || !stageinfo.freevars.empty())
            Fail(stage->sf->line, "a task poll cannot return to or capture a different activation");
        if (result_stacks) {
            for (size_t ri = 0; ri < stage->rets.size(); ++ri) {
                auto rt = stage->rets[ri];
                if (!IsBytesT(rt)) continue;
                auto stk = cat("f->", TaskResultStkField(ri));
                auto res = cat("f->", TaskResultField(ri));
                Append(code, indent, "k_task_stack_open(&", stk, ");\n");
                if (IsResz(rt)) {
                    if (IsFrameObj(rt))
                        Append(code, indent, res, " = (", CT(rt), "){0};\n",
                               indent, FoTailHdr(rt, res), ".base = ", stk, "->top;\n");
                    else
                        Append(code, indent, res, " = (k_rhdr){ ", stk, "->top, 0 };\n");
                } else {
                    Append(code, indent, res, " = ", stk, "->top;\n");
                }
            }
        }
        auto call = cat(stageinfo.cname, "(");
        for (size_t i = 0; i < inputs.size(); ++i)
            Append(call, i ? ", " : "", PtrAbi(stage->argtypes[i]) ? "&" : "", inputs[i]);
        for (size_t i = 0; i < outputs.size(); ++i) {
            auto rt = stage->rets[i];
            if (result_stacks && IsResz(rt)) {
                Append(call, ", f->", TaskResultStkField(i), ", &", outputs[i],
                       IsFrameObj(rt) ? "" : ".len");
            } else if (result_stacks && IsBytesT(rt)) {
                Append(call, ", f->", TaskResultStkField(i));
            } else if ((int)i != stageinfo.cret) {
                Append(call, ", &", outputs[i]);
            }
        }
        if (stageinfo.needssp) Append(call, ", f->sp");
        if (stageinfo.located) Append(call, ", f->at");
        if (stage->task_exit) {
            assert(stage->task_exit == sp);
            Append(code, indent, "bool completed = false;\n");
            Append(call, ", &completed");
            for (size_t ri = 0; ri < sp->rets.size(); ++ri)
                Append(call, ", &f->", TaskResultField(ri));
        }
        Append(code, indent);
        if (stageinfo.cret >= 0) Append(code, outputs[stageinfo.cret], " = ");
        Append(code, call, ");\n");
        if (stage->task_exit) Append(code, indent, "if (completed) return K_TASK_POLL_READY;\n");
        NoteStackCall(stage, sp->sf->line);
    };
    auto init_poll_frame = [&](FnSpec *owner, string_view access, string_view indent, string_view sp_arg,
                               string_view loc_arg) {
        const auto &emitted = taskcode.at(owner);
        if (emitted.suspends) Append(code, indent, access, "suspended = 0;\n");
        if (emitted.has_child) Append(code, indent, access, "child = (k_task_child){0};\n");
        if (emitted.pending_input_cleanup) Append(code, indent, access, "forwarded = false;\n");
        if (emitted.has_storage)
            Append(code, indent, "K_MEMZERO(", access, "stacks, sizeof(", access, "stacks));\n");
        EmitTaskResultStackInit(owner, access, code, indent);
        if (sinfo[owner].needssp) Append(code, indent, access, "sp = ", sp_arg, ";\n");
        if (sinfo[owner].located) Append(code, indent, access, "at = ", loc_arg, ";\n");
    };
    auto state = [](size_t i) { return cat("f->wait.s", i, "."); };
    // Use one set of transition temporaries even when the C compiler does
    // not reuse stack slots for locals in disjoint switch cases.
    if (sites.size() > 1) {
        Append(code, "    union {\n");
        for (size_t i = 1; i < sites.size(); ++i) {
            const auto &site = sites[i];
            Append(code, "        struct { ", CT(site.saved), " saved; ");
            if (site.child) Append(code, CT(site.child->argtypes[0]), " child; ");
            Append(code, "} s", i, ";\n");
        }
        Append(code, "    } next;\n");
    }
    if (suspends) Append(code, "    switch (f->suspended) {\n");
    string_view indent = suspends ? "        " : "    ";
    for (size_t i = 0; i <= sites.size(); ++i) {
        auto stage = i < sites.size() ? sites[i].stage : resume;
        if (suspends) Append(code, "    case ", i, ": {\n");
        vector<string> inputs { i ? state(i - 1) + "saved" : "f->initial" };
        if (i && sites[i - 1].child) {
            const auto &prior = sites[i - 1];
            auto child_frame = state(i - 1) + "child_frame.";
            NoteStackCall(prior.child, prior.awaited->line);
            if (sinfo[prior.child].needssp) Append(code, indent, child_frame, "sp = f->sp;\n");
            Append(code, indent, "k_task_poll child = k_task_child_poll(&f->child);\n",
                   indent, "if (child != K_TASK_POLL_READY) return child;\n");
            if (stage->argtypes.size() == 2) inputs.push_back(child_frame + "result");
        }
        if (i == sites.size()) {
            vector<string> outputs;
            for (size_t ri = 0; ri < stage->rets.size(); ++ri)
                outputs.push_back(cat("f->", TaskResultField(ri)));
            emit_poll_call(stage, inputs, outputs, indent, true);
            Append(code, indent, stage->record.mayreturn ? "return K_TASK_POLL_READY;\n"
                                                       : "return K_TASK_POLL_ERROR;\n");
            if (suspends) Append(code, "    }\n");
            break;
        }

        const auto &next = sites[i];
        auto saved = state(i) + "saved";
        auto child_frame = state(i) + "child_frame.";
        // Transition outputs must not alias the previous union member while
        // the stage is reading it through the pointer ABI.
        auto scratch = cat("next.s", i, ".");
        vector<string> outputs { i ? scratch + "saved" : saved };
        if (next.child) outputs.push_back(i ? scratch + "child" : child_frame + "initial");
        emit_poll_call(stage, inputs, outputs, indent);
        if (i) {
            Append(code, indent, saved, " = ", scratch, "saved;\n");
            if (next.child) Append(code, indent, child_frame, "initial = ", scratch, "child;\n");
        }
        Append(code, indent, "f->suspended = ", i + 1, ";\n");
        if (next.child) {
            auto child_loc = info.located ? "f->at" :
                sinfo[next.child].located ? CallerLoc(next.awaited->line) : "";
            init_poll_frame(next.child, child_frame, indent, "f->sp", child_loc);
            Append(code, indent, "if (!k_task_child_init(&f->child, &", state(i), "child_frame, &",
                   taskcode.at(next.child).ops, ")) return K_TASK_POLL_ERROR;\n",
                   "    } /* fall through */\n");
        } else {
            Append(code, indent, "return K_TASK_POLL_PENDING;\n    }\n");
        }
    }
    if (suspends) Append(code, "    default: return K_TASK_POLL_ERROR;\n    }\n");
    Append(code, "}\n");

    auto cancel = has_child ? Unique(cat(name, "_cancel")) : "NULL";
    auto drain = has_child ? Unique(cat(name, "_drain")) : "k_task_drain_local";
    auto finish = has_cleanup ? Unique(cat(name, "_finish")) : "NULL";
    auto arm = has_child ? Unique(cat(name, "_arm")) : "NULL";
    if (has_child) {
        Append(code, "static void ", cancel, "(void *context) {\n    k_task_child_cancel(&((", frame,
               " *)context)->child);\n}\nstatic bool ", drain, "(void *context) {\n    ",
               frame, " *f = (", frame, " *)context;\n    switch (f->suspended) {\n");
        for (size_t i = 0; i < sites.size(); ++i) {
            auto child = sites[i].child;
            if (!child) continue;
            Append(code, "    case ", i + 1, ":\n");
            if (sinfo[child].needssp) Append(code, "        ", state(i), "child_frame.sp = f->sp;\n");
            Append(code, "        return k_task_child_drain(&f->child);\n");
        }
        Append(code, "    default: return true;\n    }\n}\n");
        Append(code, "static bool ", arm, "(void *context, const k_task_waker *waker) {\n    ",
               "return k_task_child_arm(&((", frame, " *)context)->child, waker);\n}\n");
    }
    if (has_cleanup) {
        Append(code, "static void ", finish,
               "(void *context, k_task_state state, bool started) {\n    ", frame, " *f = (", frame,
               " *)context;\n    if (state == K_TASK_SUCCEEDED) return;\n");
        if (sp->task_cleanup || has_erased_input) {
            Append(code, "    if (!started) {\n");
            if (sp->task_cleanup) emit_poll_call(sp->task_cleanup, { "f->initial" }, {}, "        ");
            EmitCancelErasedInitial(initial, sp->task_cleanup,
                                    info.needssp ? "f->sp" : "0",
                                    info.located ? "f->at" : "NULL",
                                    code, "        ");
            Append(code, "        return;\n    }\n");
        }
        if (suspends) {
            Append(code, "    switch (f->suspended) {\n");
            for (size_t i = 0; i < sites.size(); ++i)
                if (auto cleanup = sites[i].stage->task_cleanup) {
                    Append(code, "    case ", i + 1, ":\n");
                    emit_poll_call(cleanup, { state(i) + "saved" }, {}, "        ");
                    Append(code, "        break;\n");
                }
            Append(code, "    default: break;\n    }\n");
        }
        EmitTaskResultStackClose(sp, "f->", code);
        Append(code, "}\n");
    }
    Append(code, "static const k_task_ops ", ops, " = { ", poll, ", ", cancel, ", ", drain,
           ", ", finish, ", ", arm, " };\nstatic ", ret, " ", name, "(", params, ") {\n",
           "    ", frame, " f;\n    f.initial = ", PtrAbi(initial) ? "*" : "", LocalName(sp->params[0]), ";\n");
    init_poll_frame(sp, "f.", "    ", "k_sp", "k_at");
    Append(code, "    if (!k_task_join_local(&f, &", ops, ")) k_abort(K_E_TAG, ", LocArgs(sp->sf->line), ");\n");
    EmitTaskJoinReturn(sp);
    Append(code, "}\n\n");
    entry.end = code.size();
    spectexts.push_back(std::move(entry));
    curspec = nullptr;
    curinfo = nullptr;
}

inline void CodeGen::EmitSpec(FnSpec *sp, bool er) {
    if (sp->sf->task_join) { EmitTaskJoin(sp); return; }
    curspec = sp;
    curinfo = &sinfo[sp];
    emiter = er;
    ResetFnState();
    spexpr = curinfo->needssp ? "k_sp" : "0";
    FindRefAliases(sp);
    PlanTopClasses(sp);
    if (task_flow) cachetops = false;
    markers = true;
    PushSc(SC_FN);
    string params;
    if (task_flow) {
        paramcopies.clear();
        params = cat(task_flow->frame, " *f, bool cancelling");
        vnames[sp->params[0]] = "f->initial";
        if (curinfo->needssp) L("int64_t k_sp = f->sp;");
        if (curinfo->located) L("const k_loc *k_at = f->at;");
        L("switch (f->suspended) {");
        L("case 0: break;");
        for (size_t i = 0; i < task_flow->sites.size(); ++i)
            L("case ", i + 1, ": goto ", task_flow->sites[i].resume, ";");
        L("default: return K_TASK_POLL_ERROR;");
        L("}");
    } else {
        params = SigParams(sp, true, er);
    }
    // The spellings are only known once SigParams has named the parameters.
    if (reftops) {
        for (size_t i = 0; i < sp->params.size(); i++) {
            auto pt = sp->argtypes[i];
            if (pt->kind == TY_REF && IsRoot(pt->ref->sub)) {
                auto owner = VarLoc(sp->params[i]);
                DerefLoc(owner);
                auto si = SI(owner.t);
                for (size_t f = 0; f < si->ftypes.size(); f++)
                    if (si->ftypes[f] && IsResz(si->ftypes[f]))
                        refstkexprs.insert(FieldLocAt(owner, (int)f).stk);
                continue;
            }
            if (!IsFatRef(sp->argtypes[i])) continue;
            auto pn = LocalName(sp->params[i]);
            refstkexprs.insert(cat(pn, ".stk"));
            if (IsPoolParam(sp, i)) refstkexprs.insert(cat(pn, ".flstk"));
        }
    }
    if (topcap)
        for (auto fv : curinfo->freevars)
            if (fv->type && IsResz(fv->type) && !fv->reusable) capstkexprs.insert(vstk[fv]);
    // In the element-run form named results are not built at the
    // destination: the callee-side copy at return is the specified cost
    // of operating on the whole value first (§7.3).
    if (!er && !task_flow) DetectNrvo(sp);
    if (fromids.count(sp)) {
        // This is a long-distance return target with nonfixed returns:
        // record our destinations for in-flight values (§7.9).
        EnsureFromChannels(sp);
        auto tid = fromids[sp];
        for (size_t i = 0; i < sp->rets.size(); i++) {
            if (NeedsResultLocation(sp->rets[i])) {
                auto sav = T(), chan = cat("k_lret_", tid, "_", i);
                L(CT(sp->rets[i]), " *", sav, " = ", chan, ";");
                L(chan, " = k_r", i, ";");
                fdstsaves.push_back(cat(chan, " = ", sav, ";"));
                continue;
            }
            if (!IsBytesT(sp->rets[i])) continue;
            auto sav = T();
            L("k_stack *", sav, " = k_fdst_", tid, "_", i, ";");
            L("k_fdst_", tid, "_", i, " = k_dst", i, ";");
            fdstsaves.push_back(cat("k_fdst_", tid, "_", i, " = ", sav, ";"));
        }
    }
    for (auto st : sp->body->stmts) GenStmt(st);
    if (auto tail = sp->body->tail) {
        auto asvalue = !sp->rets.empty();
        if (auto fi = Is<IfExpr>(tail); fi && !fi->elseb) asvalue = false;
        if (asvalue && !IsVoidT(tail->exprtype)) {
            EmitLine(tail->line);
            vector<Node *> vals = { tail };
            GenNormalReturn(vals);
        } else {
            GenStmt(tail);
        }
    }
    if (!termjump) {
        if (task_flow) {
            if (sp->rets.empty()) GenNormalReturn({});
            else L("return K_TASK_POLL_ERROR;");
        } else if (curinfo->cret >= 0) {
            L("K_UNREACHABLE(", LocArgs(sp->sf->line), ");");
            auto d = T();
            L(CT(sp->rets[curinfo->cret]), " ", d, " = {0};");
            L("return ", d, ";");
        } else {
            EmitLine(sp->sf->end);
            Epilogue("", sp->sf->task_suspends);
        }
    }
    cscopes.clear();
    // Stacks counted from 0 are the outermost callers' (CollectSpecs).
    if (stkmax > 0 && !curinfo->needssp)
        Fail(sp->sf->line, cat("internal: ", curinfo->cname, " uses data stacks without k_sp"));
    // The element-run twin is the same body: the larger count of the two.
    stackown[sp] = std::max(stackown[sp], stkmax);
    // The regions and the markers resolve now that every stack this body
    // grows, and where it grows it, is known.
    auto plan = PlanTopCaches();
    auto bodyout = ExpandTopMarkers(body, plan);
    assert(bodyout.find("@@gs") == string::npos);
    auto decls = HoistAggregateDecls(bodyout);
    if (debuglines) {
        // Keep every emitted C line of a K statement pinned to that K line so
        // multi-line expansions never drift onto following source lines.
        string pinned;
        pinned.reserve(bodyout.size() + bodyout.size() / 4);
        int cur_line = 0;
        int offset = 0;
        for (size_t pos = 0; pos < bodyout.size();) {
            auto nl = bodyout.find('\n', pos);
            auto next = nl == string::npos ? bodyout.size() : nl + 1;
            auto sv = string_view(bodyout).substr(pos, next - pos);
            if (sv.starts_with("#line ")) {
                pinned.append(sv);
                cur_line = atoi(string(sv.substr(6)).c_str());
                offset = 0;
            } else {
                if (cur_line > 0 && offset > 0) Append(pinned, "#line ", cur_line, "\n");
                pinned.append(sv);
                if (cur_line > 0) offset++;
            }
            pos = next;
        }
        bodyout = std::move(pinned);
    }
    string fnbody = ResetDebugLine() + paramcopies + decls;
    // A whole-body cache loads at entry; a per-loop one declares and loads
    // itself at its loop's edge.
    for (size_t i = 0; i < toporder.size(); i++)
        if (!plan.fnlocals[i].empty())
            Append(fnbody, "    uint8_t *", plan.fnlocals[i], " = ", toporder[i], "->top;\n");
    fnbody += plan.fnlens;
    // Every global pool's stack is reserved by k_init_globals, which
    // main runs before anything else, so these are final on entry.
    for (auto &p : poolbases)
        Append(fnbody, "    uint8_t *", p.second, " = ", gnames[p.first], ".base;\n");
    fnbody += bodyout;
    auto name = task_flow ? task_flow->poll_body : er ? ernames[sp] : curinfo->cname;
    // Where the function lies in the C, for MergeSpecs, taken once its
    // result type is: nothing emitted for that belongs to the function.
    auto ret = task_flow ? string("k_task_poll") : SigRet(sp);
    SpecText st { sp, er, code.size(), 0, { name } };
    if (sp->sf->issimd) EmitSimdVersions(sp, name, params, fnbody, st.names);
    else Append(code, LineDirective(sp->sf->line), "static ", FnAttrs(sp), ret, " ", name, "(",
                params, ") {\n", fnbody, "}\n", ResetDebugLine(), "\n");
    st.end = code.size();
    if (debuglines && !er && !task_flow)
        for (auto &fn_name : st.names) RecordDebugFunction(sp, fn_name);
    spectexts.push_back(std::move(st));
    curspec = nullptr;
    curinfo = nullptr;
    emiter = false;
    markers = false;
}

// ------------------------------------------------------------------
// Globals (§11.1): C globals plus dedicated data stacks for nonfixed
// ones; initializers run in declaration order before main.

// A C initializer for a compile-time constant of fixed, flat type. Fails
// for everything with a runtime component -- references, slices, ADTs,
// relative references -- leaving the value to k_init_globals. A global
// that is static data itself stands for its initializer, spelled out
// again, since a C initializer cannot read another object.
inline bool CodeGen::StaticInitX(Node *n, TypeExpr *t, string &out) {
    if (!n || !t || !IsFix(t) || HasRelRef(t)) return false;
    if (auto id = Is<Ident>(n)) {
        auto it = id->vdef ? gstatic.find(id->vdef) : gstatic.end();
        // An integer constant may be read at a narrower type than its own,
        // which the checker found its value to fit.
        if (it == gstatic.end() ||
            !(TEq(id->vdef->type, t) || (t->kind == TY_INT && id->vdef->type->kind == TY_INT)))
            return false;
        return StaticInitX(it->second, t, out);
    }
    switch (t->kind) {
        case TY_INT: {
            auto i = Is<IntLit>(n);
            if (!i || t->intstorage == IS_VARINT) return false;
            out = i->val < 0 && t->intstorage == IS_U64 ? cat((uint64_t)i->val, "ULL")
                                                        : IntStr(i->val);
            return true;
        }
        case TY_FLT: {
            auto f = Is<FltLit>(n);
            if (!f) return false;
            out = FltStr(f->val, t->fltstorage == FS_F32);
            return true;
        }
        case TY_BOOL: {
            auto b = Is<BoolLit>(n);
            if (!b) return false;
            out = b->val ? "1" : "0";
            return true;
        }
        case TY_STRUCT: {
            auto sl = Is<StructLit>(n);
            auto si = SI(t);
            if (!sl || sl->sinst != si) return false;
            string s = "{ ";
            auto any = false;
            for (size_t fi = 0; fi < si->st->fields.size(); fi++) {
                if (si->st->fields[fi].ispad) continue;   // Pads zero-fill.
                string fx;
                if (!StaticInitX(sl->InitFor((int)fi), si->ftypes[fi], fx)) return false;
                Append(s, any ? ", " : "", ".", Sanitize(si->st->fields[fi].name),
                       " = ", fx);
                any = true;
            }
            out = any ? s + " }" : "{ 0 }";
            return true;
        }
        case TY_ARRAY: {
            auto &a = *t->arr;
            if (a.akind != A_FIXED) return false;
            auto k = ArrSize(t->arr);
            if (k < 1) return false;
            string s = "{ { ";
            if (auto str = Is<StrLit>(n)) {
                if (k > MAXSTATICELEMS || !IsU8(a.sub) || (int64_t)str->val.size() != k) return false;
                for (int64_t e = 0; e < k; e++)
                    Append(s, e ? ", " : "", (int)(uint8_t)str->val[(size_t)e]);
            } else if (auto al = Is<ArrayLit>(n)) {
                string ex;
                if (al->fillval) {
                    if (k > MAXSTATICELEMS || !StaticInitX(al->fillval, a.sub, ex)) return false;
                    for (int64_t e = 0; e < k; e++) Append(s, e ? ", " : "", ex);
                } else {
                    if ((int64_t)al->elems.size() != k) return false;
                    for (int64_t e = 0; e < k; e++) {
                        if (!StaticInitX(al->elems[(size_t)e], a.sub, ex)) return false;
                        Append(s, e ? ", " : "", ex);
                    }
                }
            } else {
                return false;
            }
            out = s + " } }";
            return true;
        }
        default: return false;
    }
}

inline void CodeGen::EmitGlobalDecls() {
    for (auto g : ast.globals) {
        for (size_t di = 0; di < g->defs.size(); di++) {
            auto d = g->defs[di];
            auto name = Unique(Sanitize(g->ns, d->name));
            // Registered as they are created; see CacheableStk.
            auto reg = [&](const string &s) { gstkexprs.insert(s); };
            // A member of the instance block (k_globals_t), and its
            // dedicated stack where it has one.
            auto member = [&](const string &decl) { Append(gblock, "    ", decl, ";\n"); };
            gnames[d] = cat("K_GL->", name);
            if (IsRoot(d->type)) {
                member(cat(CT(d->type), " ", name));
                for (auto c : d->components) {
                    if (!c) continue;
                    auto cn = Unique(cat("k_component_", name, "_", c->componentfield));
                    gnames[c] = cat("K_GL->", cn);
                    auto ct = c->type;
                    member(cat(IsResz(ct) && !IsFrameObj(ct) ? string("k_rhdr")
                               : IsBytesT(ct) && !IsFrameObj(ct) ? string("uint8_t *")
                               : CT(ct), " ", cn));
                    if (IsBytesT(ct)) {
                        auto stk = Unique(cat("k_gstk_", cn));
                        member(cat("k_stack ", stk));
                        gstks[c] = cat("(&K_GL->", stk, ")");
                        reg(gstks[c]);
                    }
                }
            } else if (IsResz(d->type)) {
                EmitCoreTypes();
                auto stk = Unique(cat("k_gstk_", name));
                member(cat(RzCT(d->type), " ", name));
                member(cat("k_stack ", stk));
                gstks[d] = cat("(&K_GL->", stk, ")");
                reg(gstks[d]);
                if (d->reusable) {
                    auto fln = Unique(cat(name, "_fl"));
                    auto flstk = Unique(cat("k_gstk_", fln));
                    member(cat("k_rhdr ", fln));
                    member(cat("k_stack ", flstk));
                    gpools[d] = { cat("K_GL->", fln), cat("(&K_GL->", flstk, ")") };
                    reg(gpools[d].second);
                }
            } else if (IsBytesT(d->type)) {
                auto stk = Unique(cat("k_gstk_", name));
                member(cat("uint8_t *", name));
                member(cat("k_stack ", stk));
                gstks[d] = cat("(&K_GL->", stk, ")");
                reg(gstks[d]);
            } else {
                string init;
                // A `let` global of a const type with a compile-time
                // initializer is never written (§9.5): static data every
                // instance shares, const in C as well, so that the C
                // compiler folds what it reads. Its uses spell it without
                // the qualifier, as the pointers and slices into it that
                // K types do not mark const take it. A `var` one may
                // be assigned as a whole.
                if (!d->isvar && d->type->cq && !PrefVar(d) &&
                    StaticInitX(g->inits[di], d->type, init)) {
                    Append(data, "static const ", VarCT(d), " ", name, " = ", init, ";\n");
                    gstatic[d] = g->inits[di];
                    gnames[d] = cat("(*(", VarCT(d), " *)&", name, ")");
                } else if (!d->isvar && d->type->cq && !PrefVar(d) && IsFlatFixed(d->type)) {
                    // Written once, by k_init_globals before any worker
                    // exists (a long fill, say), then read in place by every
                    // instance: a static all the same, if not a const one.
                    Append(data, "static ", VarCT(d), " ", name, ";\n");
                    gshared.insert(d);
                    gnames[d] = name;
                } else {
                    member(cat(VarCT(d), " ", name));
                }
            }
        }
    }
}

inline void CodeGen::InitGlobalValue(VarDef *d, Node *init) {
    if (IsRoot(d->type)) {
        auto sl = Is<StructLit>(init);
        assert(sl && sl->sinst->st->isroot);
        for (auto c : d->components) {
            if (!c) continue;
            auto i = c->componentfield;
            InitGlobalValue(c, sl->InitFor(i));
            Ident id(c->line, c->name);
            id.vdef = c;
            id.exprtype = c->type;
            auto ref = c->type->kind == TY_REF ? cat("&", VarLoc(c).s)
                                              : GenRefVal(&id, init->line);
            L(gnames[d], ".", Sanitize(sl->sinst->st->fields[i].name), " = ", ref, ";");
        }
    } else if (IsResz(d->type)) {
        InitGlobalStack(d);
        GenConstruct(init, gstks[d], d->type, GlobalLenLv(d));
    } else if (IsBytesT(d->type)) {
        InitGlobalStack(d);
        GenConstruct(init, gstks[d], d->type);
    } else if (PrefVar(d)) {
        L(gnames[d], " = ", GenPrefVal(init), ";");
    } else if (IsRelRef(d->type)) {
        EmitRelStoreAt(cat("(uint8_t *)&", gnames[d]), d->type, GenX(init),
                       init->line, true, RelValue(init));
    } else {
        GenAny(init, Dst { DK_LVALUE, gnames[d], d->type });
    }
}

inline void CodeGen::EmitGlobalInit() {
    curspec = nullptr;
    curinfo = nullptr;
    ResetFnState();
    spexpr = "0";
    PushSc(SC_FN);
    for (auto g : ast.globals) {
        if (g->inits.empty()) continue;
        PushSc(SC_STMT);
        for (size_t i = 0; i < g->defs.size(); i++) {
            auto d = g->defs[i];
            if (gstatic.count(d)) {
                if (debuglines) {
                    string st;
                    auto cn = DebugGlobalCName(d, st);
                    if (!cn.empty()) {
                        auto keep = T();
                        L("const void *volatile ", keep, " = (const void *)&", cn, "; (void)", keep, ";");
                    }
                }
                continue;   // Initialized at its declaration.
            }
            EmitLine(g->line);
            InitGlobalValue(d, g->inits[i]);
        }
        if (termjump) cscopes.back().saves.clear();
        PopSc();
        termjump = false;
    }
    EmitExitRestores(0);
    cscopes.clear();
    stackown[nullptr] = std::max(stackown[nullptr], stkmax);
    auto decls = HoistAggregateDecls(body);
    Append(code, "static void k_init_globals(void) {\n");
    code += decls;
    code += body;
    Append(code, "}\n", ResetDebugLine(), "\n");
}

// x, a pure expression, as a value of index or bound type t: checked below
// (at most, for a bound) the length of the array t names (§3.11).
inline string CodeGen::IndexTypeCheck(const string &x, TypeExpr *t, Line ln) {
    auto n = GlobalLenLv(t->ix->arr);
    if (!t->ix->upto) return cat("K_IDX(", x, ", ", n, ", ", LocArgs(ln), ")");
    return cat("((uint64_t)(", x, ") <= (uint64_t)(", n, ") ? (", x, ") : (k_idxfail((int64_t)(",
               x, "), (", n, "), ", LocArgs(ln), "), (int64_t)0))");
}

// A resizable global's receiving lvalue: its header's count, or the
// whole frame object.
inline string CodeGen::GlobalLenLv(VarDef *d) { return RzLenLv(d->type, gnames[d]); }

inline void CodeGen::InitGlobalStack(VarDef *d) {
    auto stk = gstks[d];
    globalregions++;
    L("k_stack_init(", stk, ");");
    if (IsResz(d->type) && IsFrameObj(d->type)) {
        // The tail header is set when the value is constructed.
    } else if (IsResz(d->type)) {
        L(gnames[d], ".base = ", Top(stk), ";");
        L(gnames[d], ".len = 0;");
    } else {
        L(gnames[d], " = ", Top(stk), ";");
    }
    if (d->reusable) {
        auto &p = gpools[d];
        globalregions++;
        L("k_stack_init(", p.second, ");");
        L(p.first, ".base = ", Top(p.second), ";");
        L(p.first, ".len = 0;");
    }
}

inline void CodeGen::EmitProgramInit() {
    Append(data, "static int k_program_initialized;\n");
    // What an export's wrapper admits a call on (§7.11): 0 on a thread other
    // than the one the program started on, 1 there while no K code runs,
    // 2 while K code runs on the thread. Only 1 does: the export enters
    // at k_sp 0, over stacks whose tops running K code may hold in
    // locals, and on a worker's block it may not even have its stacks.
    Append(data, "static K_TLS int k_entry_state;\n");
    // Every function is emitted by now, so the counts are final: the main
    // program's stacks, and the most regions it and any one worker hold.
    // The worker thunks follow, each opening its program's block.
    BoundStacks();
    auto mainstacks = ProgramStacks(MainRoots());
    auto mainsf = ast.MainFunction();
    CheckStackLimit("the main program", mainstacks, mainsf ? mainsf->line : Line {});
    int64_t workerregions = 0;
    for (auto &[name, sp] : WorkerEntries()) {
        auto stacks = ProgramStacks({ sp });
        CheckStackLimit(cat("thread program ", name), stacks, sp->sf->line);
        EmitThreadThunk(sp, stacks);
        workerregions = std::max(workerregions, stacks + thunkregions[sp]);
    }
    Append(code, "static void k_program_init(int argc, char **argv) {\n"
                 "    if (k_program_initialized) return;\n"
                 "    k_rt_init(argc, argv, ", mainstacks, ", ", mainstacks + globalregions,
           ", ", workerregions, ");\n");
    // The shared libraries' functions, before a global's initializer could
    // call one: on the main thread, before any worker exists, so the
    // pointers are written once here and read thereafter without
    // synchronization. A failure to open a library or find a symbol is a
    // runtime error naming it (design/dynamic_externs.md §4).
    auto dllibs = DlLibs();
    for (auto sp : usedexterns) dlbinds += !sp->sf->dylib.empty();
    if (!dllibs.empty())
        Append(code, "    k_dl_bind(k_dllibs, ", dllibs.size(), ", k_dlbinds, ", dlbinds,
               ");\n");
    // The queues, before anything that could use one runs.
    vector<string> qnames;
    for (auto &[m, q] : queues) qnames.push_back(q);
    sort(qnames.begin(), qnames.end());
    for (auto &q : qnames) Append(code, "    k_qinit(&", q, ");\n");
    Append(code, "    k_entry_state = 2;\n    k_gl = &k_globals_main;\n    k_init_globals();\n");
    Append(code, "    k_program_initialized = 1;\n}\n\n");
    // A C host starts the program here: its globals, then fn main() if there
    // is one, which may call the exports and can hold the host's own setup.
    // It ends the program with k_exit, which gives back what the start
    // took (the data stack regions, the queues, the runtime's handling of
    // faults), so that k_init can start a program in the process again:
    // this one, or another build of it that a host reloads.
    if (library) {
        auto hostexport = sharedlibrary
            ? "#ifdef _WIN32\n__declspec(dllexport)\n#endif\n" : "";
        Append(code, hostexport, "void k_init(int argc, char **argv) {\n"
                     "    if (k_program_initialized) return;\n"
                     "    k_program_init(argc, argv);\n",
                     MainCall(), "    k_entry_state = 1;\n}\n\n");
        Append(code, hostexport, "void k_exit(void) {\n"
                     "    if (!k_program_initialized) return;\n"
                     "    k_entry_state = 0;\n"
                     "    k_rt_stop();\n"
                     "    free(k_stks);\n"
                     "    k_stks = NULL;\n"
                     "    k_nstks = 0;\n");
        for (auto &q : qnames) Append(code, "    k_qfree(&", q, ");\n");
        Append(code, "    k_program_initialized = 0;\n}\n\n");
    }
}

// The statement that runs fn main(), or nothing for a library without one.
inline string CodeGen::MainCall() {
    auto mainsf = ast.MainFunction();
    if (!mainsf || mainsf->specs.empty() || !sinfo.count(mainsf->specs[0])) return "";
    auto &mi = sinfo[mainsf->specs[0]];
    return cat("    ", mi.cname, "(", mi.needssp ? "0" : "", ");\n");
}

inline void CodeGen::EmitExports() {
    auto hostexport = sharedlibrary
        ? "#ifdef _WIN32\n__declspec(dllexport)\n#endif\n" : "";
    auto refusal = false;
    for (auto sf : ast.functions) {
        if (!sf->isexport) continue;
        if (sf->specs.size() != 1 || !sinfo.count(sf->specs[0]))
            Fail(sf->line, cat("export fn ", sf->name, " has no emitted specialization"));
        auto sp = sf->specs[0];
        auto &si = sinfo[sp];
        auto returnslice = !sp->rets.empty() && sp->rets[0]->kind == TY_SLICE;
        string params, args;
        vector<string> argv;
        for (size_t i = 0; i < sp->argtypes.size(); i++) {
            auto arg = Unique(cat("k_export_arg", i));
            Append(params, params.empty() ? "" : ", ", CT(sp->argtypes[i]), " ", arg);
            // The host passes by C value; a parameter the callee takes by
            // pointer gets the wrapper's own copy (PtrAbi).
            if (PtrAbi(sp->argtypes[i])) argv.push_back(cat("&", arg));
            else PushArg(argv, sp->argtypes[i], IsPoolParam(sp, i), arg);
        }
        // A result the callee writes through an out-pointer lands in a local
        // the wrapper returns by C value.
        auto outres = !sp->rets.empty() && !returnslice && si.cret != 0
                      ? Unique("k_export_result") : string();
        if (!outres.empty()) argv.push_back(cat("&", outres));
        for (auto &a : argv) Append(args, args.empty() ? "" : ", ", a);
        auto outlen = Unique("k_export_len");
        if (returnslice) Append(params, params.empty() ? "" : ", ", "k_i64 *", outlen);
        if (params.empty()) params = "void";
        if (!args.empty() && si.needssp) args += ", ";
        if (si.needssp) args += "0";
        auto ret = sp->rets.empty() ? string("void")
                   : returnslice ? string("const uint8_t *") : CT(sp->rets[0]);
        Append(exportprotos, ret, " ", sf->cname, "(", params, ");\n");
        if (!refusal) {
            refusal = true;
            Append(code, "static K_NORETURN void k_export_refused(const char *reentered) {\n"
                         "    if (!k_program_initialized)\n"
                         "        k_panic(\"k_init must be called before exported functions\");\n"
                         "    if (!k_entry_state)\n"
                         "        k_panic(\"exported functions must be called on the thread the "
                         "program started on (k_init's)\");\n"
                         "    k_panic(reentered);\n"
                         "}\n\n");
        }
        Append(code, hostexport, ret, " ", sf->cname, "(", params, ") {\n"
                     "    if (k_entry_state != 1)\n"
                     "        k_export_refused(\"export fn ", sf->name, " was called by C that "
                     "K code called, before it returned; only a C host may call an export, "
                     "between its calls into K\");\n"
                     "    k_entry_state = 2;\n");
        if (returnslice) {
            auto value = Unique("k_export_result");
            Append(code, "    if (!", outlen,
                   ") k_panic(\"exported slice length pointer is null\");\n");
            Append(code, "    ", CT(sp->rets[0]), " ", value, " = ", si.cname, "(", args,
                   ");\n"
                   "    k_entry_state = 1;\n"
                   "    *", outlen, " = ", value, ".len;\n"
                   "    return (const uint8_t *)", value, ".data;\n");
        } else if (sp->rets.empty()) {
            Append(code, "    ", si.cname, "(", args, ");\n    k_entry_state = 1;\n");
        } else if (!outres.empty()) {
            Append(code, "    ", CT(sp->rets[0]), " ", outres, ";\n",
                   "    ", si.cname, "(", args, ");\n",
                   "    k_entry_state = 1;\n"
                   "    return ", outres, ";\n");
        } else {
            auto value = Unique("k_export_result");
            Append(code, "    ", CT(sp->rets[0]), " ", value, " = ", si.cname, "(", args, ");\n",
                   "    k_entry_state = 1;\n"
                   "    return ", value, ";\n");
        }
        Append(code, "}\n\n");
    }
}

inline string CodeGen::ExportHeader() {
    // The scalar aliases as the runtime defines them (runtime.h), which the
    // exported signatures and the type definitions spell their scalars by;
    // a host's unit that has them already may repeat them.
    string header = "#pragma once\n#include <stdint.h>\n"
                    "#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)\n"
                    "#define K_ALIGN1 __attribute__((aligned(1)))\n"
                    "#else\n#define K_ALIGN1\n#endif\n"
                    "typedef int16_t k_i16 K_ALIGN1;\n"
                    "typedef int32_t k_i32 K_ALIGN1;\n"
                    "typedef int64_t k_i64 K_ALIGN1;\n"
                    "typedef uint16_t k_u16 K_ALIGN1;\n"
                    "typedef uint32_t k_u32 K_ALIGN1;\n"
                    "typedef uint64_t k_u64 K_ALIGN1;\n"
                    "typedef float k_f32 K_ALIGN1;\n"
                    "typedef double k_f64 K_ALIGN1;\n"
                    "typedef struct k_stack k_stack;\n"
                    "#pragma pack(push, 1)\n";
    header += tdecls;
    header += "#pragma pack(pop)\n\n";
    header += "#ifdef __cplusplus\nextern \"C\" {\n#endif\n"
              "void k_init(int argc, char **argv);\n"
              "void k_exit(void);\n";
    header += exportprotos;
    header += "#ifdef __cplusplus\n}\n#endif\n";
    return header;
}

inline void CodeGen::EmitMain() {
    Append(code, "int main(int argc, char **argv) {\n    k_program_init(argc, argv);\n",
           MainCall(), "    k_rt_stats();\n    return 0;\n}\n");
}

}  // namespace klang
