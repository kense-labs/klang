// Inline Runnable K Language Playground & In-Browser Sandbox (KUI style, zero dependencies)
(function () {
  var MAX_STEPS = 5000000;

  function isZh() {
    return (document.documentElement.getAttribute("data-lang") || "en") === "zh";
  }

  function decodeB64Utf8(b64) {
    if (!b64) return "";
    try {
      var bin = atob(b64);
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new TextDecoder("utf-8").decode(bytes);
    } catch (e) {
      return "";
    }
  }

  // ---------- K Value Formatting ----------
  function kStr(v) {
    if (v === null || v === undefined) return "null";
    if (typeof v === "boolean") return v ? "true" : "false";
    if (typeof v === "number") {
      if (Number.isInteger(v)) return String(v);
      return String(v);
    }
    if (typeof v === "string") return v;
    if (v && v.__kbuf) return v.s;
    if (Array.isArray(v)) {
      return "[" + v.map(function (el) {
        if (typeof el === "string") return '"' + el + '"';
        return kStr(el);
      }).join(", ") + "]";
    }
    if (v && v.__kenum) {
      var keys = Object.keys(v.fields || {});
      if (!keys.length) return v.type + "." + v.variant;
      return v.variant + " { " + keys.map(function (k) { return kStr(v.fields[k]); }).join(", ") + " }";
    }
    if (v && v.__kstruct) {
      var ks = Object.keys(v.fields);
      return v.__kstruct + " { " + ks.map(function (k) { return k + ": " + kStr(v.fields[k]); }).join(", ") + " }";
    }
    return String(v);
  }

  function kVal(v) {
    if (v && v.__kbuf) return v.s;
    return v;
  }

  function kClone(v) {
    if (v === null || typeof v !== "object") return v;
    if (v.__kbuf) return { __kbuf: true, s: v.s };
    if (Array.isArray(v)) return v.map(kClone);
    if (v.__kstruct) {
      var f = {};
      for (var k in v.fields) f[k] = kClone(v.fields[k]);
      return { __kstruct: v.__kstruct, fields: f };
    }
    if (v.__kenum) {
      var ef = {};
      for (var ek in v.fields) ef[ek] = kClone(v.fields[ek]);
      return { __kenum: true, type: v.type, variant: v.variant, fields: ef };
    }
    return v;
  }

  // ---------- Lexer ----------
  var KEYWORDS = {
    "import": 1, "namespace": 1, "struct": 1, "enum": 1, "fn": 1, "async": 1, "checkfree": 1,
    "let": 1, "var": 1, "const": 1, "if": 1, "else": 1, "match": 1, "guard": 1, "block": 1,
    "for": 1, "in": 1, "while": 1, "loop": 1, "break": 1, "continue": 1, "return": 1, "from": 1,
    "defer": 1, "errdefer": 1, "using": 1, "await": 1, "task_scope": 1, "as": 1, "true": 1,
    "false": 1, "null": 1, "thread_fn": 1, "extern": 1, "export": 1
  };

  function dedentTriple(raw) {
    var s = raw.replace(/^\r?\n/, "");
    var lines = s.split(/\r?\n/);
    var last = lines.length ? lines[lines.length - 1] : "";
    var indent = 0;
    if (/^[ \t]*$/.test(last)) {
      indent = last.length;
      lines.pop();
    } else {
      indent = Infinity;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trim().length) {
          var m = lines[i].match(/^[ \t]*/);
          if (m && m[0].length < indent) indent = m[0].length;
        }
      }
      if (!isFinite(indent)) indent = 0;
    }
    return lines.map(function (ln) {
      var cut = 0;
      while (cut < indent && cut < ln.length && (ln[cut] === " " || ln[cut] === "\t")) cut++;
      return ln.slice(cut);
    }).join("\n");
  }

  function tokenize(src) {
    var toks = [];
    var i = 0, n = src.length, line = 1;
    while (i < n) {
      var ch = src[i];
      if (ch === " " || ch === "\t" || ch === "\r") { i++; continue; }
      if (ch === "\n") { line++; i++; continue; }
      if (ch === "/" && src[i + 1] === "/") {
        while (i < n && src[i] !== "\n") i++;
        continue;
      }
      if (ch === "/" && src[i + 1] === "*") {
        i += 2;
        while (i < n && !(src[i] === "*" && src[i + 1] === "/")) {
          if (src[i] === "\n") line++;
          i++;
        }
        i += 2;
        continue;
      }
      // Triple-quoted string
      if (ch === '"' && src[i + 1] === '"' && src[i + 2] === '"') {
        i += 3;
        var start = i;
        while (i < n && !(src[i] === '"' && src[i + 1] === '"' && src[i + 2] === '"')) {
          if (src[i] === "\n") line++;
          i++;
        }
        var raw = src.slice(start, i);
        i += 3;
        toks.push({ t: "str", v: dedentTriple(raw), line: line });
        continue;
      }
      if (ch === '"') {
        i++;
        var out = "";
        while (i < n && src[i] !== '"') {
          if (src[i] === "\\") {
            i++;
            var e = src[i++];
            if (e === "n") out += "\n";
            else if (e === "t") out += "\t";
            else if (e === "r") out += "\r";
            else if (e === '"') out += '"';
            else if (e === "\\") out += "\\";
            else if (e === "0") out += "\0";
            else out += e;
          } else {
            if (src[i] === "\n") line++;
            out += src[i++];
          }
        }
        i++;
        toks.push({ t: "str", v: out, line: line });
        continue;
      }
      if (ch === "'") {
        i++;
        var cv = "";
        if (src[i] === "\\") {
          i++;
          var ce = src[i++];
          cv = ce === "n" ? "\n" : ce === "t" ? "\t" : ce === "r" ? "\r" : ce;
        } else {
          cv = src[i++];
        }
        if (src[i] === "'") i++;
        toks.push({ t: "char", v: cv, line: line });
        continue;
      }
      if (/[0-9]/.test(ch)) {
        var ns = i;
        if (ch === "0" && (src[i + 1] === "x" || src[i + 1] === "X")) {
          i += 2;
          while (i < n && /[0-9a-fA-F_]/.test(src[i])) i++;
          toks.push({ t: "num", v: parseInt(src.slice(ns, i).replace(/_/g, ""), 16), isFloat: false, line: line });
          continue;
        }
        while (i < n && /[0-9_]/.test(src[i])) i++;
        var isF = false;
        if (src[i] === "." && /[0-9]/.test(src[i + 1] || "")) {
          isF = true;
          i++;
          while (i < n && /[0-9_]/.test(src[i])) i++;
        }
        var numStr = src.slice(ns, i).replace(/_/g, "");
        toks.push({ t: "num", v: isF ? parseFloat(numStr) : parseInt(numStr, 10), isFloat: isF, line: line });
        continue;
      }
      if (/[a-zA-Z_]/.test(ch)) {
        var is = i;
        while (i < n && /[a-zA-Z0-9_]/.test(src[i])) i++;
        var w = src.slice(is, i);
        if (w === "as" && src[i] === "!") { i++; toks.push({ t: "kw", v: "as!", line: line }); continue; }
        toks.push({ t: KEYWORDS[w] ? "kw" : "id", v: w, line: line });
        continue;
      }
      var three = src.slice(i, i + 3);
      if (three === "<<=" || three === ">>=" || three === ".==" || three === ".!=") {
        toks.push({ t: "op", v: three, line: line }); i += 3; continue;
      }
      var two = src.slice(i, i + 2);
      if (
        two === "==" || two === "!=" || two === "<=" || two === ">=" ||
        two === "&&" || two === "||" || two === "->" || two === "=>" ||
        two === "::" || two === ".." || two === "?." || two === "??" ||
        two === ".=" || two === "+=" || two === "-=" || two === "*=" ||
        two === "/=" || two === "%=" || two === "&=" || two === "|=" ||
        two === "^=" || two === "<<" || two === ">>" || two === "++" || two === "--"
      ) {
        toks.push({ t: "op", v: two, line: line }); i += 2; continue;
      }
      toks.push({ t: "op", v: ch, line: line });
      i++;
    }
    toks.push({ t: "eof", v: "", line: line });
    return toks;
  }

  // ---------- Parser ----------
  function parseK(src) {
    var toks = tokenize(src);
    var pos = 0;
    var noTrailingBlock = 0;

    function peek(off) { return toks[Math.min(pos + (off || 0), toks.length - 1)]; }
    function next() { return toks[pos++]; }
    function isOp(v) { var tk = peek(); return tk.t === "op" && tk.v === v; }
    function isKw(v) { var tk = peek(); return tk.t === "kw" && tk.v === v; }
    function eatOp(v) { if (isOp(v)) { next(); return true; } return false; }
    function eatKw(v) { if (isKw(v)) { next(); return true; } return false; }
    function expectOp(v) {
      if (!eatOp(v)) throw new Error("line " + peek().line + ": expected '" + v + "', found '" + peek().v + "'");
    }

    function skipType() {
      if (eatKw("const")) {}
      if (eatOp("(")) {
        skipType();
        while (eatOp(",")) skipType();
        expectOp(")");
      } else if (peek().t === "id" || peek().t === "kw") {
        next();
        while (eatOp("::")) next();
      }
      if (eatOp("<")) {
        var d = 1;
        while (d > 0 && peek().t !== "eof") {
          if (isOp("<")) d++;
          else if (isOp(">")) d--;
          next();
        }
      }
      while (true) {
        if (eatOp("..")) continue;
        if (eatOp("[")) {
          var bd = 1;
          while (bd > 0 && peek().t !== "eof") {
            if (isOp("[")) bd++;
            else if (isOp("]")) bd--;
            next();
          }
          continue;
        }
        if (eatOp("&")) {
          if (eatOp("<")) {
            var rd = 1;
            while (rd > 0 && peek().t !== "eof") {
              if (isOp("<")) rd++;
              else if (isOp(">")) rd--;
              next();
            }
          }
          continue;
        }
        if (eatOp("?")) continue;
        if (isKw("in") || (peek().t === "id" && peek().v === "upto")) {
          next();
          if (peek().t === "id") {
            next();
            while (eatOp(".")) { if (peek().t === "id") next(); }
          }
          continue;
        }
        break;
      }
    }

    function parseTop() {
      var prog = { imports: [], structs: {}, enums: {}, fns: {}, stmts: [] };
      while (peek().t !== "eof") {
        if (eatKw("import")) {
          var mod = next().v;
          while (eatOp(".")) mod += "." + next().v;
          if (peek().t === "id" && peek().v === "from") { next(); next(); }
          eatOp(";");
          prog.imports.push(mod);
          continue;
        }
        if (eatKw("namespace")) {
          while (peek().t !== "eof" && !isOp(";")) next();
          eatOp(";");
          continue;
        }
        if (isKw("struct")) {
          var st = parseStruct();
          prog.structs[st.name] = st;
          continue;
        }
        if (isKw("enum")) {
          var en = parseEnum();
          prog.enums[en.name] = en;
          continue;
        }
        if (isKw("fn") || isKw("async") || isKw("checkfree") || isKw("thread_fn") || isKw("export")) {
          var fn = parseFn();
          if (!prog.fns[fn.name]) prog.fns[fn.name] = [];
          prog.fns[fn.name].push(fn);
          continue;
        }
        if (isKw("extern")) {
          while (peek().t !== "eof" && !isOp(";")) next();
          eatOp(";");
          continue;
        }
        prog.stmts.push(parseStmt());
      }
      return prog;
    }

    function parseStruct() {
      next(); // struct
      var name = next().v;
      if (eatOp("<")) { while (!eatOp(">") && peek().t !== "eof") next(); }
      expectOp("{");
      var fields = [];
      while (!isOp("}") && peek().t !== "eof") {
        var fname = next().v;
        expectOp(":");
        var ftype = captureTypeHint();
        var defExpr = null;
        if (eatOp("=")) defExpr = parseExpr();
        fields.push({ name: fname, type: ftype, def: defExpr });
        eatOp(",");
      }
      expectOp("}");
      return { name: name, fields: fields };
    }

    function captureTypeHint() {
      var start = pos;
      skipType();
      return toks.slice(start, pos).map(function (t) { return t.v; }).join("");
    }

    function parseEnum() {
      next(); // enum
      var name = next().v;
      if (eatOp("<")) { while (!eatOp(">") && peek().t !== "eof") next(); }
      expectOp("{");
      var variants = {};
      while (!isOp("}") && peek().t !== "eof") {
        var vname = next().v;
        var fields = [];
        if (eatOp("{")) {
          while (!isOp("}") && peek().t !== "eof") {
            var fn = next().v;
            expectOp(":");
            var ft = captureTypeHint();
            var df = eatOp("=") ? parseExpr() : null;
            fields.push({ name: fn, type: ft, def: df });
            eatOp(",");
          }
          expectOp("}");
        }
        variants[vname] = fields;
        eatOp(",");
      }
      expectOp("}");
      return { name: name, variants: variants };
    }

    function parseFn() {
      while (eatKw("async") || eatKw("checkfree") || isKw("export")) {
        if (eatKw("export") && peek().t === "str") next();
      }
      if (eatKw("thread_fn") || eatKw("fn")) {}
      var name = next().v;
      if (eatOp("<")) { while (!eatOp(">") && peek().t !== "eof") next(); }
      expectOp("(");
      var params = [];
      while (!isOp(")") && peek().t !== "eof") {
        eatKw("var"); eatKw("const");
        var pname = next().v;
        var ptype = "";
        if (eatOp(":")) ptype = captureTypeHint();
        var def = eatOp("=") ? parseExpr() : null;
        params.push({ name: pname, type: ptype, isRef: ptype.slice(-1) === "&", def: def });
        eatOp(",");
      }
      expectOp(")");
      if (eatOp("->")) {
        skipType();
        while (eatOp(",")) skipType();
      }
      var body = parseBlock();
      return { name: name, params: params, body: body };
    }

    function parseBlock() {
      expectOp("{");
      var stmts = [];
      while (!isOp("}") && peek().t !== "eof") {
        stmts.push(parseStmt());
      }
      expectOp("}");
      return { kind: "block", stmts: stmts };
    }

    function parseStmt() {
      var line = peek().line;
      if (eatKw("using")) {
        if (eatOp("(")) {
          var isDecl = isKw("let") || isKw("var");
          var uname = null, uexpr = null;
          if (isDecl) {
            next();
            uname = next().v;
            if (eatOp(":")) skipType();
            if (!eatOp("=")) expectOp(".=");
            uexpr = parseExpr();
          } else {
            uexpr = parseExpr();
          }
          expectOp(")");
          var ubody = parseBlock();
          return { kind: "using_block", name: uname, init: uexpr, body: ubody, line: line };
        }
        if (isKw("let") || isKw("var")) next();
        var un = next().v;
        if (eatOp(":")) skipType();
        if (!eatOp("=")) expectOp(".=");
        var ue = parseExpr();
        eatOp(";");
        return { kind: "using_var", name: un, init: ue, line: line };
      }
      if (eatKw("defer")) {
        var db = isOp("{") ? parseBlock() : { kind: "block", stmts: [parseStmt()] };
        return { kind: "defer", body: db, errOnly: false, line: line };
      }
      if (eatKw("errdefer")) {
        var eb = isOp("{") ? parseBlock() : { kind: "block", stmts: [parseStmt()] };
        return { kind: "defer", body: eb, errOnly: true, line: line };
      }
      if (isKw("let") || isKw("var") || isKw("const")) {
        var mut = next().v === "var";
        if (eatOp("{")) {
          var bindings = [];
          while (!isOp("}") && peek().t !== "eof") {
            var field = next().v;
            var alias = eatOp(":") ? next().v : field;
            bindings.push({ field: field, alias: alias });
            eatOp(",");
          }
          expectOp("}");
          var refBind = eatOp(".=");
          if (!refBind) expectOp("=");
          var init = parseExpr();
          eatOp(";");
          return { kind: "destruct", bindings: bindings, init: init, mut: mut, line: line };
        }
        var names = [];
        var typeHints = [];
        while (true) {
          names.push(next().v);
          var th = eatOp(":") ? captureTypeHint() : "";
          typeHints.push(th);
          if (!eatOp(",")) break;
        }
        var isRef = eatOp(".=");
        var val = null;
        if (isRef || eatOp("=")) val = parseExpr();
        eatOp(";");
        return { kind: "decl", names: names, typeHints: typeHints, init: val, mut: mut, isRef: isRef, line: line };
      }
      if (eatKw("guard")) {
        noTrailingBlock++;
        var cond = parseExpr();
        noTrailingBlock--;
        var elseBlock = null;
        if (eatKw("else")) elseBlock = parseBlock();
        else eatOp(";");
        return { kind: "guard", cond: cond, elseBlock: elseBlock, line: line };
      }
      if (eatKw("for")) {
        var byRef = eatOp("&");
        var v1 = next().v;
        var v2 = null;
        if (eatOp(":")) skipType();
        if (eatOp(",")) v2 = next().v;
        if (!eatKw("in")) throw new Error("line " + peek().line + ": expected 'in'");
        noTrailingBlock++;
        var startE = parseExpr();
        var endE = eatOp("..") ? parseExpr() : null;
        noTrailingBlock--;
        var fbody = parseBlock();
        return { kind: "for", byRef: byRef, v1: v1, v2: v2, start: startE, end: endE, body: fbody, line: line };
      }
      if (eatKw("while")) {
        noTrailingBlock++;
        var wcond = parseExpr();
        noTrailingBlock--;
        var wbody = parseBlock();
        return { kind: "while", cond: wcond, body: wbody, line: line };
      }
      if (eatKw("loop")) {
        return { kind: "loop", body: parseBlock(), line: line };
      }
      if (eatKw("break")) {
        var bv = (!isOp(";") && !isOp("}")) ? parseExpr() : null;
        eatOp(";");
        return { kind: "break", value: bv, line: line };
      }
      if (eatKw("continue")) {
        eatOp(";");
        return { kind: "continue", line: line };
      }
      if (eatKw("return")) {
        var vals = [];
        if (!isOp(";") && !isOp("}") && !isKw("from")) {
          vals.push(parseExpr());
          while (eatOp(",")) vals.push(parseExpr());
        }
        var targetFn = eatKw("from") ? next().v : null;
        eatOp(";");
        return { kind: "return", values: vals, from: targetFn, line: line };
      }
      if (eatKw("task_scope")) {
        var args = [];
        if (eatOp("(")) {
          while (!isOp(")") && peek().t !== "eof") {
            args.push(parseExpr());
            eatOp(",");
          }
          expectOp(")");
        }
        var closure = parseTrailingBlock();
        eatOp(";");
        return { kind: "task_scope", tasks: args, body: closure, line: line };
      }

      var expr = parseExpr();
      if (isOp("=") || isOp(".=") || isOp("+=") || isOp("-=") || isOp("*=") || isOp("/=") || isOp("%=") || isOp("<<=") || isOp(">>=") || isOp("&=") || isOp("|=") || isOp("^=")) {
        var aop = next().v;
        var rhs = parseExpr();
        eatOp(";");
        return { kind: "assign", lhs: [expr], op: aop, rhs: rhs, line: line };
      }
      if (isOp(",")) {
        var lhs = [expr];
        while (eatOp(",")) lhs.push(parseExpr());
        var mop = next().v;
        var mrhs = parseExpr();
        eatOp(";");
        return { kind: "assign", lhs: lhs, op: mop, rhs: mrhs, line: line };
      }
      var hadSemi = eatOp(";");
      return { kind: "expr", expr: expr, semi: hadSemi, line: line };
    }

    function parseTrailingBlock() {
      expectOp("{");
      var params = null;
      // Check for `a, b =>` or `sc =>`
      var save = pos;
      var cand = [];
      if (peek().t === "id") {
        cand.push(next().v);
        while (eatOp(",") && peek().t === "id") cand.push(next().v);
        if (eatOp("=>")) {
          params = cand;
        } else {
          pos = save;
        }
      }
      var stmts = [];
      while (!isOp("}") && peek().t !== "eof") stmts.push(parseStmt());
      expectOp("}");
      return { kind: "closure", params: params || ["it"], body: { kind: "block", stmts: stmts } };
    }

    function parseExpr() { return parseCoalesce(); }

    function parseCoalesce() {
      var left = parseOr();
      while (eatOp("??")) {
        left = { kind: "bin", op: "??", left: left, right: parseOr() };
      }
      return left;
    }
    function parseOr() {
      var left = parseAnd();
      while (eatOp("||")) left = { kind: "bin", op: "||", left: left, right: parseAnd() };
      return left;
    }
    function parseAnd() {
      var left = parseBitOr();
      while (eatOp("&&")) left = { kind: "bin", op: "&&", left: left, right: parseBitOr() };
      return left;
    }
    function parseBitOr() {
      var left = parseBitXor();
      while (eatOp("|")) left = { kind: "bin", op: "|", left: left, right: parseBitXor() };
      return left;
    }
    function parseBitXor() {
      var left = parseBitAnd();
      while (eatOp("^")) left = { kind: "bin", op: "^", left: left, right: parseBitAnd() };
      return left;
    }
    function parseBitAnd() {
      var left = parseEq();
      while (eatOp("&")) left = { kind: "bin", op: "&", left: left, right: parseEq() };
      return left;
    }
    function parseEq() {
      var left = parseCmp();
      while (isOp("==") || isOp("!=") || isOp(".==") || isOp(".!=")) {
        var op = next().v;
        left = { kind: "bin", op: op, left: left, right: parseCmp() };
      }
      return left;
    }
    function parseCmp() {
      var left = parseShift();
      while (isOp("<") || isOp("<=") || isOp(">") || isOp(">=")) {
        var op = next().v;
        left = { kind: "bin", op: op, left: left, right: parseShift() };
      }
      return left;
    }
    function parseShift() {
      var left = parseAdd();
      while (isOp("<<") || isOp(">>")) {
        var op = next().v;
        left = { kind: "bin", op: op, left: left, right: parseAdd() };
      }
      return left;
    }
    function parseAdd() {
      var left = parseMul();
      while (isOp("+") || isOp("-")) {
        var op = next().v;
        left = { kind: "bin", op: op, left: left, right: parseMul() };
      }
      return left;
    }
    function parseMul() {
      var left = parseUnary();
      while (isOp("*") || isOp("/") || isOp("%")) {
        var op = next().v;
        left = { kind: "bin", op: op, left: left, right: parseUnary() };
      }
      return left;
    }
    function parseUnary() {
      if (eatKw("await")) return { kind: "await", expr: parseUnary() };
      if (isOp("-") || isOp("!") || isOp("&") || isOp("~")) {
        var op = next().v;
        return { kind: "un", op: op, expr: parseUnary() };
      }
      return parsePostfix();
    }

    function parseCallArgs() {
      expectOp("(");
      var args = [];
      while (!isOp(")") && peek().t !== "eof") {
        if (peek().t === "id" && peek(1).t === "op" && peek(1).v === ":") {
          var aname = next().v;
          next(); // :
          args.push({ name: aname, expr: parseExpr() });
        } else {
          args.push({ name: null, expr: parseExpr() });
        }
        eatOp(",");
      }
      expectOp(")");
      var block = (noTrailingBlock === 0 && isOp("{")) ? parseTrailingBlock() : null;
      return { args: args, block: block };
    }

    function parsePostfix() {
      var node = parsePrimary();
      while (true) {
        if (isKw("as") || isKw("as!")) {
          next();
          var targetT = captureTypeHint();
          node = { kind: "cast", expr: node, to: targetT };
          continue;
        }
        if (eatOp("(")) {
          pos--;
          var ca = parseCallArgs();
          node = { kind: "call", callee: node, args: ca.args, block: ca.block };
          continue;
        }
        if (eatOp("[")) {
          if (eatOp("..")) {
            var hiOnly = isOp("]") ? null : parseExpr();
            expectOp("]");
            node = { kind: "slice", target: node, lo: null, hi: hiOnly, fromEnd: false };
            continue;
          }
          var fromEnd = eatOp("^");
          var first = parseExpr();
          if (eatOp("..")) {
            var hi = isOp("]") ? null : parseExpr();
            expectOp("]");
            node = { kind: "slice", target: node, lo: first, hi: hi, fromEnd: fromEnd };
          } else {
            expectOp("]");
            node = { kind: "index", target: node, index: first, fromEnd: fromEnd };
          }
          continue;
        }
        if (eatOp("?.")) {
          var m = next().v;
          if (isOp("(")) {
            var qca = parseCallArgs();
            node = { kind: "mcall", target: node, name: m, args: qca.args, block: qca.block, opt: true };
          } else {
            node = { kind: "member", target: node, name: m, opt: true };
          }
          continue;
        }
        if (eatOp(".")) {
          var prop = next().v;
          if (isOp("{") && node.kind === "id" && /^[A-Z]/.test(node.name)) {
            var vfields = parseStructFields();
            node = { kind: "enum_lit", type: node.name, variant: prop, fields: vfields.fields };
            continue;
          }
          if (isOp("(")) {
            var mca = parseCallArgs();
            node = { kind: "mcall", target: node, name: prop, args: mca.args, block: mca.block, opt: false };
          } else {
            node = { kind: "member", target: node, name: prop, opt: false };
          }
          continue;
        }
        if (eatOp("++") || eatOp("--")) {
          var incOp = toks[pos - 1].v;
          node = { kind: "inc", target: node, op: incOp };
          continue;
        }
        break;
      }
      return node;
    }

    function parseStructFields() {
      expectOp("{");
      var fields = [];
      var base = null;
      var defaults = false;
      while (!isOp("}") && peek().t !== "eof") {
        if (eatOp("..")) {
          if (!isOp("}")) base = parseExpr();
          else defaults = true;
          eatOp(",");
          break;
        }
        if (peek().t === "id" && peek(1).t === "op" && peek(1).v === ":") {
          var fn = next().v;
          next();
          fields.push({ name: fn, expr: parseExpr() });
        } else {
          fields.push({ name: null, expr: parseExpr() });
        }
        eatOp(",");
      }
      expectOp("}");
      return { fields: fields, base: base, defaults: defaults };
    }

    function parsePrimary() {
      var tk = peek();
      if (tk.t === "num") { next(); return { kind: "lit", value: tk.v, isFloat: tk.isFloat }; }
      if (tk.t === "str" || tk.t === "char") { next(); return { kind: "lit", value: tk.v }; }
      if (eatKw("true")) return { kind: "lit", value: true };
      if (eatKw("false")) return { kind: "lit", value: false };
      if (eatKw("null")) return { kind: "lit", value: null };
      if (eatOp("(")) {
        var inner = parseExpr();
        expectOp(")");
        return inner;
      }
      if (eatOp("[")) {
        var elems = [];
        var fillCount = null;
        if (!isOp("]")) {
          elems.push(parseExpr());
          if (eatOp(";")) {
            fillCount = parseExpr();
          } else {
            while (eatOp(",") && !isOp("]")) elems.push(parseExpr());
          }
        }
        expectOp("]");
        return { kind: "array", elems: elems, fill: fillCount };
      }
      if (eatKw("if")) {
        noTrailingBlock++;
        var c = parseExpr();
        noTrailingBlock--;
        var thenB = parseBlock();
        var elseB = null;
        if (eatKw("else")) {
          elseB = isKw("if") ? { kind: "block", stmts: [{ kind: "expr", expr: parsePrimary(), semi: false }] } : parseBlock();
        }
        return { kind: "if", cond: c, thenB: thenB, elseB: elseB };
      }
      if (eatKw("block")) {
        return { kind: "block_expr", body: parseBlock() };
      }
      if (eatKw("match")) {
        noTrailingBlock++;
        var scr = parseExpr();
        noTrailingBlock--;
        expectOp("{");
        var arms = [];
        while (!isOp("}") && peek().t !== "eof") {
          var pats = [];
          while (true) {
            if (peek().t === "id" && peek().v === "_") {
              next();
              pats.push({ kind: "wild" });
            } else {
              var p1 = parsePrimary();
              if (eatOp("..")) {
                var p2 = parsePrimary();
                pats.push({ kind: "range", lo: p1, hi: p2 });
              } else if (p1.kind === "id" && (peek().t === "id" || isOp("&"))) {
                var refB = eatOp("&");
                var bname = next().v;
                pats.push({ kind: "variant", variant: p1.name, binder: bname, byRef: refB });
              } else {
                pats.push({ kind: "val", expr: p1 });
              }
            }
            if (!eatOp(",")) break;
          }
          expectOp("=>");
          var abody = isOp("{") ? parseBlock() : { kind: "block", stmts: [{ kind: "expr", expr: parseExpr(), semi: false }] };
          arms.push({ pats: pats, body: abody });
          eatOp(",");
        }
        expectOp("}");
        return { kind: "match", scrutinee: scr, arms: arms };
      }
      if (tk.t === "id") {
        var name = next().v;
        while (eatOp("::")) name += "::" + next().v;
        // Generic call e.g. foo<i64>(...)
        if (isOp("<") && /^[a-zA-Z_]/.test(peek(1).v || "")) {
          var save = pos;
          var depth = 0;
          var ok = false;
          while (peek().t !== "eof") {
            if (isOp("<")) depth++;
            else if (isOp(">")) { depth--; if (depth === 0) { next(); ok = isOp("(") || isOp("{"); break; } }
            else if (isOp(";") || isOp("{") || isOp("}")) break;
            next();
          }
          if (!ok) pos = save;
        }
        // Struct/pool/dictionary literal `Type { ... }`
        var lastSeg = name.split("::").pop();
        if (noTrailingBlock === 0 && isOp("{") && (/^[A-Z]/.test(lastSeg) || lastSeg === "slot_pool" || lastSeg === "dictionary")) {
          var sf = parseStructFields();
          return { kind: "struct_lit", type: name, fields: sf.fields, base: sf.base, defaults: sf.defaults };
        }
        return { kind: "id", name: name };
      }
      throw new Error("line " + tk.line + ": unexpected token '" + tk.v + "'");
    }

    return parseTop();
  }

  // ---------- Sandbox Evaluator ----------
  var NATIVE_ONLY_PREFIXES = ["http.server", "http.client", "http.pool", "http.h2", "tls", "net", "fs", "sys", "crypto", "encoding", "compress", "archive", "gfx", "ui", "physics", "audio", "trace", "resilience", "cli", "json.stream", "json.patch"];

  function detectNativeBeforeParse(src) {
    var impRe = /^\s*import\s+([A-Za-z_][A-Za-z0-9_.]*)\s*;/gm;
    var im;
    while ((im = impRe.exec(src))) {
      var mod = im[1];
      if (mod === "std" || mod === "os" || mod === "http.cache" || mod === "sql" || mod === "errors" || mod === "functional" || mod === "dictionary" || mod === "slot_pool" || mod === "context" || mod === "sync") {
        continue;
      }
      for (var j = 0; j < NATIVE_ONLY_PREFIXES.length; j++) {
        if (mod === NATIVE_ONLY_PREFIXES[j] || mod.indexOf(NATIVE_ONLY_PREFIXES[j] + ".") === 0) return mod;
      }
      return mod;
    }
    if (/\b(?:thread_fn|thread_spawn|hardware_threads|qput|qget)\b/.test(src)) return "threads";
    if (/\bextern\s+fn\b/.test(src)) return "extern_c";
    if (/\bembed_shader\b/.test(src)) return "gfx";
    if (/\b(?:ConnPool|TxState|from_bytes|to_bytes|bytes_of|slice_pool|alloc_with)\b/.test(src)) return "native_stdlib";
    if (/\b(?:read_stdin|read_line|open_dir|list_dir|args\(\)|argv)\b/.test(src) || /"data\/[^"]+"/.test(src)) return "os_io";
    return null;
  }

  function needsNativeRuntime(prog, src) {
    return detectNativeBeforeParse(src);
  }

  function utf8ByteLen(s) {
    if (typeof TextEncoder !== "undefined") return new TextEncoder().encode(String(s)).length;
    return unescape(encodeURIComponent(String(s))).length;
  }

  function runKSandbox(src) {
    var earlyNative = detectNativeBeforeParse(src);
    if (earlyNative) {
      return { ok: false, nativeOnly: earlyNative };
    }
    var prog = parseK(src);
    var nativeMod = needsNativeRuntime(prog, src);
    if (nativeMod) {
      return { ok: false, nativeOnly: nativeMod };
    }

    var stdout = [];
    var vfs = Object.create(null);
    var steps = 0;
    function tick() {
      if (++steps > MAX_STEPS) throw new Error("sandbox step limit exceeded (" + MAX_STEPS + " steps)");
    }

    function Env(parent) {
      this.parent = parent || null;
      this.map = Object.create(null);
    }
    Env.prototype.define = function (k, v) { this.map[k] = v; };
    Env.prototype.get = function (k) {
      if (k in this.map) return this.map[k];
      if (this.parent) return this.parent.get(k);
      return undefined;
    };
    Env.prototype.set = function (k, v) {
      if (k in this.map) { this.map[k] = v; return true; }
      if (this.parent) return this.parent.set(k, v);
      this.map[k] = v;
      return true;
    };

    var rootEnv = new Env(null);
    // Built-in constants for errors/etc.
    rootEnv.define("errors::DEADLINE", 4);
    rootEnv.define("errors::OK", 0);
    rootEnv.define("errors::INVALID", 3);

    function defaultStructVal(typeName) {
      if (typeName === "http_cache::CacheControl") {
        return { __kstruct: typeName, fields: { pub: false, priv: false, no_store: false, max_age: -1, s_maxage: -1, immutable: false } };
      }
      if (typeName === "sql::Params") {
        return { __kstruct: typeName, fields: { vals: [] } };
      }
      if (typeName === "errors::Error") {
        return { __kstruct: typeName, fields: { code: 0, frames: [] } };
      }
      if (typeName === "context::Context") {
        return { __kstruct: typeName, fields: { done: false, parent: null } };
      }
      var st = prog.structs[typeName];
      var f = {};
      if (st) {
        st.fields.forEach(function (fd) {
          if (fd.def) f[fd.name] = evalExpr(fd.def, rootEnv);
          else if (fd.type.indexOf("?") !== -1) f[fd.name] = null;
          else if (fd.type === "bool") f[fd.name] = false;
          else if (fd.type.indexOf("u8[..") === 0 || fd.type.indexOf("u8[>..]") === 0) f[fd.name] = { __kbuf: true, s: "" };
          else if (fd.type.indexOf("u8[") === 0) f[fd.name] = "";
          else if (fd.type.indexOf("[") !== -1) f[fd.name] = [];
          else f[fd.name] = 0;
        });
      }
      return { __kstruct: typeName, fields: f };
    }

    function callClosure(cl, args, parentEnv) {
      var ce = new Env(parentEnv);
      for (var i = 0; i < cl.params.length; i++) ce.define(cl.params[i], args[i]);
      return evalBlock(cl.body, ce, false).value;
    }

    function callBuiltin(name, args, block, env) {
      var vs = args.map(function (a) { return a.val; });
      if (name === "print") {
        stdout.push(vs.map(kStr).join(""));
        return null;
      }
      if (name === "str") return vs.map(kStr).join("");
      if (name === "format") {
        var dst = vs[0];
        var txt = vs.slice(1).map(kStr).join("");
        if (dst && dst.__kbuf) { dst.s += txt; return null; }
        if (Array.isArray(dst)) { dst.push(txt); return null; }
        return txt;
      }
      if (name === "format_flt") {
        var fdst = vs[0];
        var num = Number(vs[1]);
        var prec = Number(vs[2] || 2);
        var formatted = num.toFixed(prec);
        if (fdst && fdst.__kbuf) fdst.s += formatted;
        return null;
      }
      if (name === "format_int") {
        var idst = vs[0];
        var ival = Math.trunc(Number(vs[1] || 0));
        var base = Number(vs[2] || 10);
        var fstr = ival.toString(base >= 2 && base <= 36 ? base : 10);
        if (idst && idst.__kbuf) { idst.s += fstr; return null; }
        return fstr;
      }
      if (name === "abort") {
        throw new Error("abort" + (vs[0] ? ": " + kStr(vs[0]) : ""));
      }
      if (name === "exit") {
        throw { __exit: true, code: Number(vs[0] || 0) };
      }
      if (name === "write_file") {
        var wp = String(kVal(vs[0]));
        vfs[wp] = kStr(vs[1]);
        return true;
      }
      if (name === "read_file") {
        var rp = String(kVal(vs[0]));
        if (!(rp in vfs)) return false;
        var rdst = vs[1];
        if (rdst && rdst.__kbuf) { rdst.s += vfs[rp]; return true; }
        return true;
      }
      if (name === "delete_file") {
        delete vfs[String(kVal(vs[0]))];
        return true;
      }
      if (name === "file_exists") {
        return String(kVal(vs[0])) in vfs;
      }
      if (name === "time_ns" || name === "monotonic_ns") {
        return Math.floor((typeof performance !== "undefined" ? performance.now() : Date.now()) * 1e6);
      }
      if (name === "write_stderr") {
        return null;
      }
      if (name === "sqrt") return Math.sqrt(Number(vs[0]));
      if (name === "floor") return Math.floor(Number(vs[0]));
      if (name === "ceil") return Math.ceil(Number(vs[0]));
      if (name === "round") return Math.round(Number(vs[0]));
      if (name === "sin") return Math.sin(Number(vs[0]));
      if (name === "cos") return Math.cos(Number(vs[0]));
      if (name === "pow") return Math.pow(Number(vs[0]), Number(vs[1]));
      if (name === "assert") {
        if (!vs[0]) throw new Error("assertion failed" + (vs[1] ? ": " + kStr(vs[1]) : ""));
        return null;
      }
      if (name === "parse_int") {
        var raw = String(kVal(vs[0])).trim();
        if (/^[+-]?\d+$/.test(raw)) return { __multi: [parseInt(raw, 10), true] };
        return { __multi: [0, false] };
      }
      if (name === "trim") return String(kVal(vs[0])).trim();
      if (name === "split") return String(kVal(vs[0])).split(String(kVal(vs[1])));
      if (name === "split_once") {
        var sp = String(kVal(vs[0])), sep = String(kVal(vs[1]));
        var idx = sp.indexOf(sep);
        if (idx === -1) return { __multi: [sp, "", false] };
        return { __multi: [sp.slice(0, idx), sp.slice(idx + sep.length), true] };
      }
      if (name === "each_split") {
        var parts = String(kVal(vs[0])).split(String(kVal(vs[1])));
        for (var ei = 0; ei < parts.length; ei++) {
          tick();
          callClosure(block, [parts[ei]], env);
        }
        return null;
      }
      if (name === "words") return String(kVal(vs[0])).trim().split(/\s+/).filter(Boolean);
      if (name === "find") return String(kVal(vs[0])).indexOf(String(kVal(vs[1])));
      if (name === "min") return Math.min(vs[0], vs[1]);
      if (name === "max") return Math.max(vs[0], vs[1]);
      if (name === "clamp") return Math.max(vs[1], Math.min(vs[2], vs[0]));
      if (name === "abs") return Math.abs(vs[0]);
      if (name === "ct_eq") return String(kVal(vs[0])) === String(kVal(vs[1]));
      if (name === "copy") return kClone(vs[0]);
      if (name === "default") return 0;
      if (name === "yield_now") return null;
      if (name === "filter") {
        var arr = vs[0];
        return arr.filter(function (el) { tick(); return !!callClosure(block, [el], env); });
      }
      if (name === "map") {
        var marr = vs[0];
        return marr.map(function (el) { tick(); return callClosure(block, [el], env); });
      }
      if (name === "fold") {
        var farr = vs[0], acc = vs[1];
        for (var fi = 0; fi < farr.length; fi++) {
          tick();
          acc = callClosure(block, [acc, farr[fi]], env);
        }
        return acc;
      }
      if (name === "sort") {
        var sarr = vs[0];
        if (block) {
          sarr.sort(function (a, b) { tick(); return callClosure(block, [a, b], env) ? -1 : 1; });
        } else {
          sarr.sort(function (a, b) { return a < b ? -1 : a > b ? 1 : 0; });
        }
        return null;
      }
      // Lightweight stdlib shims for tutorial/effective-K interactive demos
      if (name === "sql::bind_query") {
        var tmpl = String(kVal(vs[0])), params = vs[1], out = vs[2];
        var res = tmpl.replace(/\$(\d+)/g, function (_, idxStr) {
          var v = params.fields.vals[parseInt(idxStr, 10) - 1];
          if (v === null || v === undefined) return "NULL";
          if (typeof v === "string") return "'" + v.replace(/'/g, "''") + "'";
          return String(v);
        });
        if (out && out.__kbuf) out.s += res;
        return true;
      }
      if (name === "context::background") { vs[0].fields.done = false; return null; }
      if (name === "context::with_cancel") { vs[1].fields.parent = vs[0]; vs[1].fields.done = false; return null; }
      if (name === "context::cancel_ctx") { vs[0].fields.done = true; return null; }
      if (name === "context::is_done") { return !!(vs[0].fields.done || (vs[0].fields.parent && vs[0].fields.parent.fields.done)); }
      if (name === "context::free_ctx") { return null; }
      if (name === "sync::cancel_token_new") { return { __ktok: true, canceled: false }; }
      if (name === "sync::cancel_token_cancel") { vs[0].canceled = true; return null; }
      if (name === "sync::cancel_token_is_canceled") { return !!vs[0].canceled; }
      if (name === "sync::cancel_token_release") { return null; }
      return undefined;
    }

    function callMethod(target, name, args, block, env) {
      if (target && target.__kbuf) {
        if (name === "push" || name === "append") { target.s += kStr(args[0].val); return null; }
        if (name === "clear") { target.s = ""; return null; }
        if (name === "trim") return target.s.trim();
        if (name === "split") return target.s.split(String(kVal(args[0].val)));
      }
      if (typeof target === "string") {
        if (name === "trim") return target.trim();
        if (name === "split") return target.split(String(kVal(args[0].val)));
      }
      if (Array.isArray(target)) {
        if (name === "push") { target.push(args[0].val); return target[target.length - 1]; }
        if (name === "append") {
          var rhs = args[0].val;
          if (Array.isArray(rhs)) { for (var ri = 0; ri < rhs.length; ri++) target.push(rhs[ri]); }
          else target.push(rhs);
          return null;
        }
        if (name === "pop") return target.pop();
        if (name === "pop_n") {
          var cnt = Number(args[0].val || 0);
          while (cnt-- > 0 && target.length) target.pop();
          return null;
        }
        if (name === "clear") { target.length = 0; return null; }
        if (name === "each") {
          for (var eai = 0; eai < target.length; eai++) {
            tick();
            callClosure(block, [target[eai], eai], env);
          }
          return null;
        }
        if (name === "filter" || name === "map" || name === "fold" || name === "sort") {
          return callBuiltin(name, [{ name: null, val: target }].concat(args), block, env);
        }
      }
      if (target && target.__kdict) {
        if (name === "insert" || name === "set" || name === "update") { target.m[String(kVal(args[0].val))] = args[1].val; return null; }
        if (name === "get") {
          var dk = String(kVal(args[0].val));
          return (dk in target.m) ? target.m[dk] : null;
        }
        if (name === "get_or") {
          var gok = String(kVal(args[0].val));
          return (gok in target.m) ? target.m[gok] : args[1].val;
        }
        if (name === "contains") { return String(kVal(args[0].val)) in target.m; }
        if (name === "remove") { delete target.m[String(kVal(args[0].val))]; return null; }
      }
      if (target && target.__kstruct === "http_cache::CacheControl") {
        if (name === "set_public") { target.fields.pub = true; return target; }
        if (name === "set_private") { target.fields.priv = true; return target; }
        if (name === "set_max_age") { target.fields.max_age = args[0].val; return target; }
        if (name === "set_s_maxage") { target.fields.s_maxage = args[0].val; return target; }
        if (name === "set_immutable") { target.fields.immutable = true; return target; }
        if (name === "format_header") {
          var ps = [];
          if (target.fields.pub) ps.push("public");
          if (target.fields.priv) ps.push("private");
          if (target.fields.max_age >= 0) ps.push("max-age=" + target.fields.max_age);
          if (target.fields.s_maxage >= 0) ps.push("s-maxage=" + target.fields.s_maxage);
          if (target.fields.immutable) ps.push("immutable");
          if (args[0].val && args[0].val.__kbuf) args[0].val.s += ps.join(", ");
          return null;
        }
      }
      if (target && target.__kstruct === "sql::Params") {
        if (name === "text_val" || name === "int_val" || name === "bool_val" || name === "float_val") {
          target.fields.vals.push(kVal(args[0].val));
          return target;
        }
        if (name === "null_val") { target.fields.vals.push(null); return target; }
      }
      if (target && target.__kstruct === "errors::Error") {
        if (name === "set") {
          target.fields.code = args[0].val;
          target.fields.frames = [{ op: kVal(args[1].val), msg: kVal(args[2].val) }];
          return target;
        }
        if (name === "wrap") {
          target.fields.frames.unshift({ op: kVal(args[0].val), msg: kVal(args[1].val) });
          return target;
        }
        if (name === "http_code") return target.fields.code === 4 ? 504 : 500;
        if (name === "retryable") return target.fields.code === 4;
        if (name === "write_chain") {
          var s = target.fields.frames.map(function (fr) { return fr.op + ": " + fr.msg; }).join(": ");
          if (target.fields.code === 4) s += " [DEADLINE]";
          if (args[0].val && args[0].val.__kbuf) args[0].val.s += s;
          return null;
        }
      }
      // slot_pool shim
      if (target && target.__kpool) {
        if (name === "alloc_index") {
          if (target.free.length) {
            var idx = target.free.pop();
            target.items[idx] = args[0].val;
            return idx;
          }
          target.items.push(args[0].val);
          return target.items.length - 1;
        }
        if (name === "alloc_ref") {
          var ridx = callMethod(target, "alloc_index", args, null, env);
          return target.items[ridx];
        }
        if (name === "free") { target.free.push(args[0].val); return null; }
      }
      // UFCS fallback to user-defined functions
      if (prog.fns[name]) {
        return callUserFn(name, [{ name: null, val: target }].concat(args), block);
      }
      var bi = callBuiltin(name, [{ name: null, val: target }].concat(args), block, env);
      if (bi !== undefined) return bi;
      throw new Error("unknown method: " + name);
    }

    function callUserFn(name, evaledArgs, block) {
      var list = prog.fns[name];
      if (!list || !list.length) throw new Error("unknown function: " + name);
      var fn = list[0];
      if (list.length > 1) {
        for (var i = 0; i < list.length; i++) {
          if (list[i].params.length === evaledArgs.length) { fn = list[i]; break; }
        }
      }
      var fenv = new Env(rootEnv);
      var posIdx = 0;
      var assigned = Object.create(null);
      for (var ai = 0; ai < evaledArgs.length; ai++) {
        var a = evaledArgs[ai];
        var targetParam = null;
        if (a.name) {
          for (var pj = 0; pj < fn.params.length; pj++) {
            if (fn.params[pj].name === a.name) { targetParam = fn.params[pj]; break; }
          }
          var pval = (targetParam && targetParam.isRef && a.box) ? a.box : a.val;
          fenv.define(a.name, pval);
          assigned[a.name] = true;
        } else if (posIdx < fn.params.length) {
          targetParam = fn.params[posIdx++];
          var pv = (targetParam.isRef && a.box) ? a.box : a.val;
          fenv.define(targetParam.name, pv);
          assigned[targetParam.name] = true;
        }
      }
      for (var pi = 0; pi < fn.params.length; pi++) {
        var pr = fn.params[pi];
        if (!assigned[pr.name]) {
          fenv.define(pr.name, pr.def ? evalExpr(pr.def, fenv) : null);
        }
      }
      var res = evalBlock(fn.body, fenv, true, name);
      if (res.sig === "return") {
        if (res.from && res.from !== name) {
          throw { __unwind: true, from: res.from, value: res.value };
        }
        return res.value;
      }
      return res.value;
    }

    function runDefers(defers, isError, env) {
      for (var i = defers.length - 1; i >= 0; i--) {
        var d = defers[i];
        if (d.errOnly && !isError) continue;
        if (d.disposeVal !== undefined) {
          if (prog.fns.dispose) callUserFn("dispose", [{ name: null, val: d.disposeVal }], null);
        } else {
          evalBlock(d.body, env, false);
        }
      }
    }

    function evalBlock(blk, env, isFnBody, fnName) {
      var scope = isFnBody ? env : new Env(env);
      var defers = [];
      var lastVal = null;
      var unwindErr = false;
      try {
        for (var i = 0; i < blk.stmts.length; i++) {
          tick();
          var st = blk.stmts[i];
          var r = evalStmt(st, scope, defers);
          if (r && r.sig) {
            if (r.sig === "return" && r.from) unwindErr = true;
            runDefers(defers, unwindErr, scope);
            if (r.sig === "return" && r.from && fnName && r.from === fnName) {
              return { sig: "return", from: null, value: r.value };
            }
            return r;
          }
          lastVal = (st.kind === "expr" && !st.semi) ? r.value : null;
        }
        runDefers(defers, false, scope);
        return { sig: null, value: lastVal };
      } catch (e) {
        if (e && e.__unwind) {
          runDefers(defers, true, scope);
          if (fnName && e.from === fnName) {
            return { sig: "return", from: null, value: e.value };
          }
        }
        throw e;
      }
    }

    function assignTarget(lhsNode, op, val, env) {
      function combine(cur, v) {
        if (op === "=" || op === ".=") return v;
        if (op === "+=") return cur + v;
        if (op === "-=") return cur - v;
        if (op === "*=") return cur * v;
        if (op === "/=") return (Number.isInteger(cur) && Number.isInteger(v)) ? Math.trunc(cur / v) : (cur / v);
        if (op === "%=") return cur % v;
        if (op === "<<=") return cur << v;
        if (op === ">>=") return cur >> v;
        if (op === "&=") return cur & v;
        if (op === "|=") return cur | v;
        if (op === "^=") return cur ^ v;
        return v;
      }
      if (lhsNode.kind === "id") {
        var cur = env.get(lhsNode.name);
        if (cur && cur.__kbox) {
          cur.set(combine(cur.get(), val));
        } else {
          env.set(lhsNode.name, combine(cur, val));
        }
        return;
      }
      if (lhsNode.kind === "member") {
        var obj = evalExpr(lhsNode.target, env);
        if (obj && obj.fields) obj.fields[lhsNode.name] = combine(obj.fields[lhsNode.name], val);
        return;
      }
      if (lhsNode.kind === "index") {
        var arr = evalExpr(lhsNode.target, env);
        var idx = evalExpr(lhsNode.index, env);
        arr[idx] = combine(arr[idx], val);
      }
    }

    function evalStmt(st, env, defers) {
      if (st.kind === "defer") {
        defers.push({ body: st.body, errOnly: st.errOnly });
        return { sig: null, value: null };
      }
      if (st.kind === "using_var") {
        var uv = evalExpr(st.init, env);
        env.define(st.name, uv);
        defers.push({ disposeVal: uv, errOnly: false });
        return { sig: null, value: null };
      }
      if (st.kind === "using_block") {
        var ubEnv = new Env(env);
        var ubv = evalExpr(st.init, ubEnv);
        if (st.name) ubEnv.define(st.name, ubv);
        var res = evalBlock(st.body, ubEnv, false);
        if (prog.fns.dispose) callUserFn("dispose", [{ name: null, val: ubv }], null);
        return res;
      }
      if (st.kind === "destruct") {
        var dv = evalExpr(st.init, env);
        st.bindings.forEach(function (b) {
          env.define(b.alias, dv && dv.fields ? dv.fields[b.field] : undefined);
        });
        return { sig: null, value: null };
      }
      if (st.kind === "decl") {
        var v = st.init ? evalExpr(st.init, env) : null;
        if (st.names.length > 1 && v && v.__multi) {
          for (var i = 0; i < st.names.length; i++) env.define(st.names[i], v.__multi[i]);
        } else {
          var th = st.typeHints[0] || "";
          var capM = th.match(/^u8\[\.\.(\d+)\]/);
          if (capM && Array.isArray(v) && v.length === 0) {
            v = { __kbuf: true, s: "", cap: parseInt(capM[1], 10) };
          } else if (th.indexOf("u8[>..]") === 0 && Array.isArray(v) && v.length === 0) {
            v = { __kbuf: true, s: "" };
          } else if (th.indexOf("slot_pool") === 0) {
            v = { __kpool: true, items: [], free: [] };
          }
          env.define(st.names[0], v);
        }
        return { sig: null, value: null };
      }
      if (st.kind === "guard") {
        if (!evalExpr(st.cond, env)) {
          if (st.elseBlock) return evalBlock(st.elseBlock, env, false);
          return { sig: "return", from: null, value: null };
        }
        return { sig: null, value: null };
      }
      if (st.kind === "return") {
        var rvals = st.values.map(function (e) { return evalExpr(e, env); });
        var rv = rvals.length === 0 ? null : (rvals.length === 1 ? rvals[0] : { __multi: rvals });
        return { sig: "return", from: st.from, value: rv };
      }
      if (st.kind === "break") {
        return { sig: "break", value: st.value ? evalExpr(st.value, env) : null };
      }
      if (st.kind === "continue") {
        return { sig: "continue", value: null };
      }
      if (st.kind === "for") {
        var s = evalExpr(st.start, env);
        if (st.end) {
          var e = evalExpr(st.end, env);
          for (var fi = s; fi < e; fi++) {
            tick();
            var fe = new Env(env);
            fe.define(st.v1, fi);
            var fr = evalBlock(st.body, fe, false);
            if (fr.sig === "break") break;
            if (fr.sig === "return") return fr;
          }
        } else if (typeof s === "number") {
          for (var ci = 0; ci < s; ci++) {
            tick();
            var ce = new Env(env);
            ce.define(st.v1, ci);
            var cr = evalBlock(st.body, ce, false);
            if (cr.sig === "break") break;
            if (cr.sig === "return") return cr;
          }
        } else if (s && s.__kdict) {
          var dkeys = Object.keys(s.m);
          for (var di = 0; di < dkeys.length; di++) {
            tick();
            var de = new Env(env);
            de.define(st.v1, dkeys[di]);
            if (st.v2) de.define(st.v2, s.m[dkeys[di]]);
            var dr = evalBlock(st.body, de, false);
            if (dr.sig === "break") break;
            if (dr.sig === "return") return dr;
          }
        } else if (Array.isArray(s)) {
          for (var ai = 0; ai < s.length; ai++) {
            tick();
            var ae = new Env(env);
            (function (idx) {
              if (st.byRef) ae.define(st.v1, { __kbox: true, get: function () { return s[idx]; }, set: function (nv) { s[idx] = nv; } });
              else ae.define(st.v1, s[idx]);
            })(ai);
            if (st.v2) ae.define(st.v2, ai);
            var ar = evalBlock(st.body, ae, false);
            if (ar.sig === "break") break;
            if (ar.sig === "return") return ar;
          }
        }
        return { sig: null, value: null };
      }
      if (st.kind === "while") {
        while (evalExpr(st.cond, env)) {
          tick();
          var wr = evalBlock(st.body, env, false);
          if (wr.sig === "break") break;
          if (wr.sig === "return") return wr;
        }
        return { sig: null, value: null };
      }
      if (st.kind === "loop") {
        while (true) {
          tick();
          var lr = evalBlock(st.body, env, false);
          if (lr.sig === "break") break;
          if (lr.sig === "return") return lr;
        }
        return { sig: null, value: null };
      }
      if (st.kind === "task_scope") {
        var results = st.tasks.map(function (t) { return evalExpr(t, env); });
        var scObj = { __kstruct: "TaskScope", fields: {} };
        var scEnv = new Env(env);
        scEnv.define(st.body.params[0] || "sc", { __kscope: true, results: results });
        return evalBlock(st.body.body, scEnv, false);
      }
      if (st.kind === "assign") {
        var av = evalExpr(st.rhs, env);
        if (st.lhs.length > 1 && av && av.__multi) {
          for (var li = 0; li < st.lhs.length; li++) assignTarget(st.lhs[li], st.op, av.__multi[li], env);
        } else {
          assignTarget(st.lhs[0], st.op, av, env);
        }
        return { sig: null, value: null };
      }
      if (st.kind === "expr") {
        if (st.expr.kind === "if") {
          if (evalExpr(st.expr.cond, env)) return evalBlock(st.expr.thenB, env, false);
          if (st.expr.elseB) return evalBlock(st.expr.elseB, env, false);
          return { sig: null, value: null };
        }
        return { sig: null, value: evalExpr(st.expr, env) };
      }
      return { sig: null, value: null };
    }

    function evalExpr(ex, env) {
      if (!ex) return null;
      if (ex.kind === "lit") return ex.value;
      if (ex.kind === "await") return evalExpr(ex.expr, env);
      if (ex.kind === "id") {
        var val = env.get(ex.name);
        if (val && val.__kbox) return val.get();
        if (val !== undefined) return val;
        // Enum variant constant without payload e.g. Shape.Dot handled via member
        return undefined;
      }
      if (ex.kind === "array") {
        if (ex.fill) {
          var fv = evalExpr(ex.elems[0], env);
          var cnt = evalExpr(ex.fill, env);
          var out = [];
          for (var i = 0; i < cnt; i++) out.push(kClone(fv));
          return out;
        }
        return ex.elems.map(function (e) { return evalExpr(e, env); });
      }
      if (ex.kind === "struct_lit") {
        if (ex.type.indexOf("slot_pool") === 0) return { __kpool: true, items: [], free: [] };
        if (ex.type.indexOf("dictionary") === 0) return { __kdict: true, m: Object.create(null) };
        var res = ex.base ? kClone(evalExpr(ex.base, env)) : defaultStructVal(ex.type);
        var stDef = prog.structs[ex.type];
        for (var si = 0; si < ex.fields.length; si++) {
          var fl = ex.fields[si];
          var fn = fl.name || (stDef && stDef.fields[si] ? stDef.fields[si].name : String(si));
          var fv = evalExpr(fl.expr, env);
          if (res.fields[fn] && res.fields[fn].__kbuf && typeof fv === "string") {
            res.fields[fn] = { __kbuf: true, s: fv };
          } else {
            res.fields[fn] = fv;
          }
        }
        return res;
      }
      if (ex.kind === "enum_lit") {
        var ef = {};
        ex.fields.forEach(function (fl, idx) { ef[fl.name || String(idx)] = evalExpr(fl.expr, env); });
        return { __kenum: true, type: ex.type, variant: ex.variant, fields: ef };
      }
      if (ex.kind === "un") {
        var uv = evalExpr(ex.expr, env);
        if (ex.op === "-") return -uv;
        if (ex.op === "!") return !uv;
        if (ex.op === "~") return ~uv;
        return uv;
      }
      if (ex.kind === "cast") {
        var cv = evalExpr(ex.expr, env);
        if (ex.to === "f64" || ex.to === "f32") return Number(cv);
        if (/^[iu]\d+$/.test(ex.to)) return Math.trunc(Number(cv));
        return cv;
      }
      if (ex.kind === "bin") {
        if (ex.op === "??") {
          var lv = evalExpr(ex.left, env);
          return (lv !== null && lv !== undefined) ? lv : evalExpr(ex.right, env);
        }
        if (ex.op === "&&") return !!evalExpr(ex.left, env) && !!evalExpr(ex.right, env);
        if (ex.op === "||") return !!evalExpr(ex.left, env) || !!evalExpr(ex.right, env);
        var l = kVal(evalExpr(ex.left, env));
        var r = kVal(evalExpr(ex.right, env));
        if (ex.op === "+") return l + r;
        if (ex.op === "-") return l - r;
        if (ex.op === "*") return l * r;
        if (ex.op === "/") return (Number.isInteger(l) && Number.isInteger(r) && !ex.left.isFloat && !ex.right.isFloat) ? Math.trunc(l / r) : (l / r);
        if (ex.op === "%") return ((l % r) + r) % r;
        if (ex.op === "==" || ex.op === ".==") return l === r;
        if (ex.op === "!=" || ex.op === ".!=") return l !== r;
        if (ex.op === "<") return l < r;
        if (ex.op === "<=") return l <= r;
        if (ex.op === ">") return l > r;
        if (ex.op === ">=") return l >= r;
        if (ex.op === "<<") return l << r;
        if (ex.op === ">>") return l >> r;
        if (ex.op === "&") return l & r;
        if (ex.op === "|") return l | r;
        if (ex.op === "^") return l ^ r;
      }
      if (ex.kind === "member") {
        if (ex.target.kind === "id" && prog.enums[ex.target.name]) {
          return { __kenum: true, type: ex.target.name, variant: ex.name, fields: {} };
        }
        var t = evalExpr(ex.target, env);
        if (ex.opt && (t === null || t === undefined)) return null;
        if (t && t.__kbuf && ex.name === "len") return utf8ByteLen(t.s);
        if (t && t.__kbuf && ex.name === "cap") return t.cap || t.s.length;
        if (t && t.__kdict && ex.name === "len") return Object.keys(t.m).length;
        if (typeof t === "string" && ex.name === "len") return t.length;
        if (Array.isArray(t) && ex.name === "len") return t.length;
        if (t && t.fields) return t.fields[ex.name];
        return t ? t[ex.name] : null;
      }
      if (ex.kind === "index") {
        var arr = evalExpr(ex.target, env);
        var idx = evalExpr(ex.index, env);
        if (arr && arr.__kbuf) arr = arr.s;
        if (ex.fromEnd) idx = arr.length - idx;
        return arr[idx];
      }
      if (ex.kind === "slice") {
        var st = evalExpr(ex.target, env);
        if (st && st.__kbuf) st = st.s;
        var lo = ex.lo ? evalExpr(ex.lo, env) : 0;
        if (ex.fromEnd) lo = st.length - lo;
        var hi = ex.hi ? evalExpr(ex.hi, env) : st.length;
        return st.slice(lo, hi);
      }
      if (ex.kind === "mcall") {
        var mt = evalExpr(ex.target, env);
        if (ex.opt && (mt === null || mt === undefined)) return null;
        if (mt && mt.__kscope && ex.name === "join") {
          return mt.results[evalExpr(ex.args[0].expr, env)];
        }
        var margs = ex.args.map(function (a) { return { name: a.name, val: evalExpr(a.expr, env) }; });
        return callMethod(mt, ex.name, margs, ex.block, env);
      }
      if (ex.kind === "call") {
        var cname = ex.callee.kind === "id" ? ex.callee.name : null;
        var cargs = ex.args.map(function (a) {
          var box = null;
          if (a.expr.kind === "id") {
            var an = a.expr.name;
            box = { __kbox: true, get: function () { return env.get(an); }, set: function (nv) { env.set(an, nv); } };
          }
          return { name: a.name, val: evalExpr(a.expr, env), box: box };
        });
        if (cname) {
          var bi = callBuiltin(cname, cargs, ex.block, env);
          if (bi !== undefined) return bi;
          if (prog.fns[cname]) return callUserFn(cname, cargs, ex.block);
        }
        throw new Error("unknown function: " + cname);
      }
      if (ex.kind === "if") {
        if (evalExpr(ex.cond, env)) return evalBlock(ex.thenB, env, false).value;
        if (ex.elseB) return evalBlock(ex.elseB, env, false).value;
        return null;
      }
      if (ex.kind === "block_expr") {
        var br = evalBlock(ex.body, env, false);
        return br.value;
      }
      if (ex.kind === "match") {
        var sv = evalExpr(ex.scrutinee, env);
        for (var ai = 0; ai < ex.arms.length; ai++) {
          var arm = ex.arms[ai];
          for (var pi = 0; pi < arm.pats.length; pi++) {
            var pat = arm.pats[pi];
            if (pat.kind === "wild") return evalBlock(arm.body, env, false).value;
            if (pat.kind === "range") {
              var rlo = evalExpr(pat.lo, env), rhi = evalExpr(pat.hi, env);
              if (sv >= rlo && sv < rhi) return evalBlock(arm.body, env, false).value;
            } else if (pat.kind === "variant" && sv && sv.__kenum && sv.variant === pat.variant) {
              var ve = new Env(env);
              ve.define(pat.binder, { __kstruct: pat.variant, fields: sv.fields });
              return evalBlock(arm.body, ve, false).value;
            } else if (pat.kind === "val") {
              if (sv && sv.__kenum && pat.expr.kind === "id" && sv.variant === pat.expr.name) {
                return evalBlock(arm.body, env, false).value;
              }
              if (sv === evalExpr(pat.expr, env)) return evalBlock(arm.body, env, false).value;
            }
          }
        }
        return null;
      }
      if (ex.kind === "inc") {
        var cur = evalExpr(ex.target, env);
        assignTarget(ex.target, "=", ex.op === "++" ? cur + 1 : cur - 1, env);
        return cur;
      }
      return null;
    }

    // Evaluate top-level statements, then call main() if defined
    try {
      if (prog.stmts.length) {
        evalBlock({ kind: "block", stmts: prog.stmts }, rootEnv, true, "__top");
      }
      if (prog.fns.main) {
        callUserFn("main", [], null);
      }
    } catch (e) {
      if (!e || !e.__exit) throw e;
    }
    return { ok: true, stdout: stdout.join("\n"), steps: steps };
  }

  // ---------- Live K Syntax Highlighter (color-only spans -> 0 caret drift) ----------
  var HL_KW = new Set([
    "fn", "var", "let", "const", "struct", "enum", "type", "root", "match", "guard", "defer",
    "errdefer", "using", "checkfree", "abortfree", "total", "nowrap", "pure", "may_abort",
    "spec", "requires", "ensures", "invariant", "decreases", "forall", "exists", "ghost", "par",
    "async", "await", "extern", "export", "return", "from", "for", "in", "upto", "while", "loop",
    "if", "else", "block", "break", "continue", "import", "namespace", "as", "recursive",
    "reusable", "thread_fn", "task_scope", "where", "own", "inline", "simd", "pad", "default"
  ]);
  var HL_CN = new Set(["true", "false", "null", "self", "result"]);
  var HL_BU = new Set([
    "print", "str", "format", "assert", "prove", "old", "distinct", "abort", "exit", "copy",
    "len", "cap", "push", "append", "pop", "pop_n", "resize", "clear", "index_of",
    "alloc_index", "alloc_ref", "free", "qput", "qget", "qpoll"
  ]);
  var HL_TY = new Set([
    "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64", "bool", "varint",
    "slot_pool", "slice_pool", "dictionary", "void"
  ]);

  function escHtml(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function highlightK(src) {
    var out = [];
    var i = 0, n = src.length;
    while (i < n) {
      var ch = src[i];
      // Line comment
      if (ch === "/" && src[i + 1] === "/") {
        var j = src.indexOf("\n", i);
        if (j === -1) j = n;
        out.push('<span class="k-ed-cm">' + escHtml(src.slice(i, j)) + "</span>");
        i = j;
        continue;
      }
      // Block comment
      if (ch === "/" && src[i + 1] === "*") {
        var end = src.indexOf("*/", i + 2);
        end = end === -1 ? n : end + 2;
        out.push('<span class="k-ed-cm">' + escHtml(src.slice(i, end)) + "</span>");
        i = end;
        continue;
      }
      // String / char literal
      if (ch === '"' || ch === "'") {
        var q = ch;
        var s = i + 1;
        while (s < n && src[s] !== q && src[s] !== "\n") {
          if (src[s] === "\\" && s + 1 < n) s += 2;
          else s++;
        }
        if (s < n && src[s] === q) s++;
        out.push('<span class="k-ed-str">' + escHtml(src.slice(i, s)) + "</span>");
        i = s;
        continue;
      }
      // Number literal
      if (ch >= "0" && ch <= "9") {
        var k = i;
        if (ch === "0" && (src[i + 1] === "x" || src[i + 1] === "X" || src[i + 1] === "b" || src[i + 1] === "B")) {
          k += 2;
          while (k < n && /[0-9a-fA-F_]/.test(src[k])) k++;
        } else {
          while (k < n && /[0-9_]/.test(src[k])) k++;
          if (src[k] === "." && src[k + 1] >= "0" && src[k + 1] <= "9") {
            k++;
            while (k < n && /[0-9_]/.test(src[k])) k++;
          }
          if ((src[k] === "e" || src[k] === "E") && /[0-9+-]/.test(src[k + 1] || "")) {
            k++;
            if (src[k] === "+" || src[k] === "-") k++;
            while (k < n && /[0-9_]/.test(src[k])) k++;
          }
        }
        out.push('<span class="k-ed-num">' + escHtml(src.slice(i, k)) + "</span>");
        i = k;
        continue;
      }
      // Identifier / keyword / type / function call
      if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z") || ch === "_") {
        var m = i + 1;
        while (m < n && /[A-Za-z0-9_]/.test(src[m])) m++;
        var word = src.slice(i, m);
        // Check next non-space char for call detection
        var p = m;
        while (p < n && src[p] === " ") p++;
        if (HL_KW.has(word)) {
          out.push('<span class="k-ed-kw">' + word + "</span>");
        } else if (HL_CN.has(word)) {
          out.push('<span class="k-ed-cn">' + word + "</span>");
        } else if (HL_BU.has(word)) {
          out.push('<span class="k-ed-bu">' + word + "</span>");
        } else if (HL_TY.has(word) || (word[0] >= "A" && word[0] <= "Z" && /[a-z]/.test(word))) {
          out.push('<span class="k-ed-ty">' + word + "</span>");
        } else if (src[p] === "(" || src[p] === "!" && word === "as") {
          out.push('<span class="k-ed-fn">' + word + "</span>");
        } else {
          out.push(word);
        }
        i = m;
        continue;
      }
      // Plain punctuation / whitespace / UTF-8
      var t = i + 1;
      while (t < n) {
        var c2 = src[t];
        if (c2 === "/" || c2 === '"' || c2 === "'" ||
            (c2 >= "0" && c2 <= "9") ||
            (c2 >= "a" && c2 <= "z") ||
            (c2 >= "A" && c2 <= "Z") || c2 === "_") break;
        t++;
      }
      out.push(escHtml(src.slice(i, t)));
      i = t;
    }
    return out.join("");
  }

  // Expose for Node.js verification and Scrollycoding unified canvas
  if (typeof module !== "undefined" && module.exports) {
    module.exports = { runKSandbox: runKSandbox, highlightK: highlightK };
    return;
  }
  if (typeof window !== "undefined") {
    window.__kPlayground = { runKSandbox: runKSandbox, highlightK: highlightK };
  }

  // ---------- UI Mount for [data-k-playground] blocks ----------
  function mountPlaygrounds() {
    var nodes = document.querySelectorAll("div.sourceCode[data-k-playground]");
    if (!nodes.length) return;

    nodes.forEach(function (wrap, idx) {
      var pre = wrap.querySelector("pre.sourceCode");
      var codeEl = wrap.querySelector("code");
      if (!pre || !codeEl) return;

      var origCode = codeEl.textContent.replace(/\r\n/g, "\n").replace(/\n$/, "");
      var expectedOut = decodeB64Utf8(wrap.getAttribute("data-k-expected") || "");
      var filename = wrap.getAttribute("data-k-file") || ("example_" + String(idx + 1).padStart(2, "0") + ".k");
      var zh = isZh();

      var card = document.createElement("div");
      card.className = "k-pg";

      var bar = document.createElement("div");
      bar.className = "k-pg-bar";
      bar.innerHTML =
        '<div class="k-pg-meta">' +
          '<span class="k-pg-file">' + escHtml(filename) + '</span>' +
          '<span class="k-pg-badge" data-en="Live Sandbox" data-zh="在线沙盒">' + (zh ? "在线沙盒" : "Live Sandbox") + '</span>' +
          '<span class="k-pg-cursor" aria-live="off"></span>' +
        '</div>' +
        '<div class="k-pg-actions">' +
          '<button type="button" class="k-pg-btn k-pg-reset" hidden data-en="Reset" data-zh="重置">' + (zh ? "重置" : "Reset") + '</button>' +
          '<button type="button" class="k-pg-btn k-pg-asm" aria-expanded="false" data-en="Machine Code &amp; Formal Proof" data-zh="机器码 · 形式化证明">' +
            '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="8" height="8" rx="1.5"/><path d="M6.5 1.5v2.5M9.5 1.5v2.5M6.5 12v2.5M9.5 12v2.5M1.5 6.5H4M1.5 9.5H4M12 6.5h2.5M12 9.5h2.5"/></svg>' +
            '<span>' + (zh ? "机器码 · 证明" : "ASM · Proof") + '</span>' +
          '</button>' +
          '<button type="button" class="k-pg-btn k-pg-copy" data-en="Copy" data-zh="复制">' + (zh ? "复制" : "Copy") + '</button>' +
          '<button type="button" class="k-pg-btn k-pg-run" title="⌘/Ctrl + Enter" data-en="▶ Run" data-zh="▶ 运行">' + (zh ? "▶ 运行" : "▶ Run") + '</button>' +
        '</div>';

      // Unified code editor: line-number gutter + synchronized syntax highlight + transparent textarea
      var edWrap = document.createElement("div");
      edWrap.className = "k-ed";

      var gutter = document.createElement("div");
      gutter.className = "k-ed-gutter";
      gutter.setAttribute("aria-hidden", "true");

      var stage = document.createElement("div");
      stage.className = "k-ed-stage";

      var activeLine = document.createElement("div");
      activeLine.className = "k-ed-active-line";
      activeLine.setAttribute("aria-hidden", "true");

      var hlPre = document.createElement("pre");
      hlPre.className = "k-ed-pre";
      hlPre.setAttribute("aria-hidden", "true");
      var hlCode = document.createElement("code");
      hlCode.className = "k-ed-code";
      hlPre.appendChild(hlCode);

      var editor = document.createElement("textarea");
      editor.className = "k-ed-input";
      editor.value = origCode;
      editor.spellcheck = false;
      editor.setAttribute("autocomplete", "off");
      editor.setAttribute("autocapitalize", "off");
      editor.setAttribute("autocorrect", "off");
      editor.setAttribute("wrap", "off");
      editor.setAttribute("aria-label", filename);

      stage.appendChild(activeLine);
      stage.appendChild(hlPre);
      stage.appendChild(editor);
      edWrap.appendChild(gutter);
      edWrap.appendChild(stage);

      var outBox = document.createElement("div");
      outBox.className = "k-pg-out";
      outBox.hidden = true;
      outBox.innerHTML =
        '<div class="k-pg-out-head">' +
          '<span class="k-pg-status"></span>' +
          '<button type="button" class="k-pg-close" aria-label="Close">×</button>' +
        '</div>' +
        '<pre class="k-pg-stdout"></pre>';

      wrap.parentNode.insertBefore(card, wrap);
      wrap.hidden = true;
      wrap.style.display = "none";
      card.appendChild(bar);
      card.appendChild(edWrap);
      card.appendChild(outBox);

      var runBtn = bar.querySelector(".k-pg-run");
      var resetBtn = bar.querySelector(".k-pg-reset");
      var asmBtn = bar.querySelector(".k-pg-asm");
      var copyBtn = bar.querySelector(".k-pg-copy");
      var cursorEl = bar.querySelector(".k-pg-cursor");
      var statusEl = outBox.querySelector(".k-pg-status");
      var stdoutEl = outBox.querySelector(".k-pg-stdout");
      var closeOutBtn = outBox.querySelector(".k-pg-close");

      var LINE_H = 22; // matches .k-ed-pre / .k-ed-input line-height: 22px
      var PAD_TOP = 14;
      var lastLineCount = 0;
      var activeLineIdx = -1;

      function syncScroll() {
        hlPre.scrollTop = editor.scrollTop;
        hlPre.scrollLeft = editor.scrollLeft;
        gutter.scrollTop = editor.scrollTop;
        if (activeLineIdx >= 0) {
          activeLine.style.top = (PAD_TOP + activeLineIdx * LINE_H - editor.scrollTop) + "px";
        }
      }

      function renderGutter(count) {
        if (count === lastLineCount) return;
        lastLineCount = count;
        var nums = [];
        for (var i = 1; i <= count; i++) {
          nums.push('<div class="k-ed-ln">' + i + "</div>");
        }
        gutter.innerHTML = nums.join("");
      }

      function updateCursor() {
        var focused = document.activeElement === editor;
        if (!focused) {
          activeLine.style.opacity = "0";
          if (activeLineIdx >= 0 && gutter.children[activeLineIdx]) {
            gutter.children[activeLineIdx].classList.remove("is-active");
          }
          activeLineIdx = -1;
          cursorEl.textContent = "";
          return;
        }
        var pos = editor.selectionStart || 0;
        var before = editor.value.slice(0, pos);
        var nl = before.split("\n");
        var ln = nl.length - 1;
        var col = nl[nl.length - 1].length + 1;
        if (activeLineIdx >= 0 && activeLineIdx !== ln && gutter.children[activeLineIdx]) {
          gutter.children[activeLineIdx].classList.remove("is-active");
        }
        activeLineIdx = ln;
        if (gutter.children[ln]) gutter.children[ln].classList.add("is-active");
        activeLine.style.opacity = "1";
        activeLine.style.top = (PAD_TOP + ln * LINE_H - editor.scrollTop) + "px";
        cursorEl.textContent = "Ln " + (ln + 1) + ", Col " + col;
      }

      function renderCode() {
        var val = editor.value.replace(/\r\n/g, "\n");
        var lines = val.split("\n");
        renderGutter(lines.length);
        // Trailing space sentinel keeps trailing empty newline visible in <pre>
        hlCode.innerHTML = highlightK(val) + "\n ";
        var h = Math.min(480, Math.max(3, lines.length) * LINE_H + PAD_TOP * 2);
        edWrap.style.height = h + "px";
        syncScroll();
        updateCursor();
      }

      renderCode();

      function execute() {
        var src = editor.value;
        var modified = src.trim() !== origCode.trim();
        var t0 = performance.now();
        outBox.hidden = false;
        statusEl.className = "k-pg-status";
        try {
          var res = runKSandbox(src);
          var ms = (performance.now() - t0).toFixed(1);
          if (res.ok) {
            statusEl.classList.add("is-ok");
            statusEl.textContent = (isZh() ? "沙盒运行通过 · EXIT 0 · " : "Sandbox OK · EXIT 0 · ") + ms + " ms";
            stdoutEl.textContent = res.stdout.length ? res.stdout : (isZh() ? "(无输出，assert 全部通过)" : "(no output, all assertions passed)");
          } else if (res.nativeOnly) {
            if (!modified && expectedOut) {
              statusEl.classList.add("is-ok");
              statusEl.textContent = isZh()
                ? ("编译器实跑校验输出 · " + res.nativeOnly + "（需本地 k run 交互修改）")
                : ("Verified k run output · " + res.nativeOnly + " (edit locally with k run)");
              stdoutEl.textContent = expectedOut;
            } else {
              statusEl.classList.add("is-warn");
              statusEl.textContent = isZh() ? "需要本地 k 运行时" : "Requires local k runtime";
              stdoutEl.textContent = isZh()
                ? ("模块 `" + res.nativeOnly + "` 使用系统/密码学/网络原生原语，浏览器沙盒暂不模拟该模块。\n请在终端执行：k run " + filename)
                : ("Module `" + res.nativeOnly + "` uses native OS/crypto/network primitives.\nRun locally via: k run " + filename);
            }
          }
        } catch (err) {
          if (!modified && expectedOut) {
            statusEl.classList.add("is-ok");
            statusEl.textContent = isZh() ? "编译器实跑校验输出 · EXIT 0" : "Verified k run output · EXIT 0";
            stdoutEl.textContent = expectedOut;
          } else if (modified && expectedOut) {
            statusEl.classList.add("is-warn");
            statusEl.textContent = isZh() ? "含高级 K 编译特性 · 建议本地 k run 验证" : "Advanced K syntax · run locally with k";
            stdoutEl.textContent = (isZh()
              ? ("该代码使用了完整编译器特性，浏览器轻量沙盒暂不支持修改后重跑。\n请在终端执行：k run " + filename + "\n(")
              : ("Browser sandbox does not yet execute this edited feature.\nRun locally via: k run " + filename + "\n(")) +
              String(err && err.message ? err.message : err) + ")";
          } else {
            statusEl.classList.add("is-err");
            statusEl.textContent = isZh() ? "沙盒执行错误" : "Sandbox Error";
            stdoutEl.textContent = String(err && err.message ? err.message : err);
          }
        }
      }

      runBtn.addEventListener("click", execute);

      var asmTimer = 0;
      if (asmBtn) {
        asmBtn.addEventListener("click", function () {
          window.dispatchEvent(new CustomEvent("klang:open-asm", {
            detail: { code: editor.value, title: filename, trigger: asmBtn }
          }));
        });
      }

      editor.addEventListener("input", function () {
        resetBtn.hidden = editor.value === origCode;
        renderCode();
        if (asmBtn && asmBtn.getAttribute("aria-expanded") === "true") {
          clearTimeout(asmTimer);
          asmTimer = setTimeout(function () {
            window.dispatchEvent(new CustomEvent("klang:update-asm", {
              detail: { code: editor.value, title: filename, trigger: asmBtn }
            }));
          }, 160);
        }
      });

      editor.addEventListener("scroll", syncScroll);
      editor.addEventListener("focus", updateCursor);
      editor.addEventListener("blur", updateCursor);
      editor.addEventListener("keyup", updateCursor);
      editor.addEventListener("click", updateCursor);

      var PAIRS = { "(": ")", "[": "]", "{": "}", '"': '"' };
      editor.addEventListener("keydown", function (e) {
        if ((e.metaKey || e.ctrlKey) && e.key === "Enter") {
          e.preventDefault();
          execute();
          return;
        }
        if (e.key === "Escape") {
          editor.blur();
          return;
        }
        var start = editor.selectionStart, end = editor.selectionEnd;
        var val = editor.value;
        // Tab / Shift+Tab (4-space K formatting, supports multi-line selection)
        if (e.key === "Tab") {
          e.preventDefault();
          if (start === end && !e.shiftKey) {
            editor.value = val.slice(0, start) + "    " + val.slice(end);
            editor.selectionStart = editor.selectionEnd = start + 4;
          } else {
            var lineStart = val.lastIndexOf("\n", start - 1) + 1;
            var block = val.slice(lineStart, end);
            var lines = block.split("\n");
            var deltaStart = 0, deltaTotal = 0;
            var mapped = lines.map(function (ln, li) {
              if (e.shiftKey) {
                var rm = ln.match(/^ {1,4}/);
                var cut = rm ? rm[0].length : 0;
                if (li === 0) deltaStart = -cut;
                deltaTotal -= cut;
                return ln.slice(cut);
              } else {
                if (li === 0) deltaStart = 4;
                deltaTotal += 4;
                return "    " + ln;
              }
            });
            editor.value = val.slice(0, lineStart) + mapped.join("\n") + val.slice(end);
            editor.selectionStart = Math.max(lineStart, start + deltaStart);
            editor.selectionEnd = Math.max(editor.selectionStart, end + deltaTotal);
          }
          resetBtn.hidden = editor.value === origCode;
          renderCode();
          return;
        }
        // Smart Enter auto-indent
        if (e.key === "Enter") {
          e.preventDefault();
          var ls = val.lastIndexOf("\n", start - 1) + 1;
          var curLine = val.slice(ls, start);
          var indent = (curLine.match(/^\s*/) || [""])[0];
          var prevNonSp = curLine.trimEnd().slice(-1);
          var nextCh = val[end] || "";
          if (prevNonSp === "{" && nextCh === "}") {
            var ins = "\n" + indent + "    \n" + indent;
            editor.value = val.slice(0, start) + ins + val.slice(end);
            editor.selectionStart = editor.selectionEnd = start + 1 + indent.length + 4;
          } else {
            var extra = prevNonSp === "{" ? "    " : "";
            var ins2 = "\n" + indent + extra;
            editor.value = val.slice(0, start) + ins2 + val.slice(end);
            editor.selectionStart = editor.selectionEnd = start + ins2.length;
          }
          resetBtn.hidden = editor.value === origCode;
          renderCode();
          return;
        }
        // Auto-pair (), [], {}, ""
        if (!e.ctrlKey && !e.metaKey && !e.altKey && PAIRS[e.key] && start === end) {
          var nextC = val[end] || "";
          if (!nextC || /[\s)\]},;:]/.test(nextC)) {
            e.preventDefault();
            editor.value = val.slice(0, start) + e.key + PAIRS[e.key] + val.slice(end);
            editor.selectionStart = editor.selectionEnd = start + 1;
            resetBtn.hidden = editor.value === origCode;
            renderCode();
            return;
          }
        }
        // Backspace cleans empty auto-pair
        if (e.key === "Backspace" && start === end && start > 0) {
          var prevC = val[start - 1], nextC2 = val[start];
          if (PAIRS[prevC] && PAIRS[prevC] === nextC2) {
            e.preventDefault();
            editor.value = val.slice(0, start - 1) + val.slice(start + 1);
            editor.selectionStart = editor.selectionEnd = start - 1;
            resetBtn.hidden = editor.value === origCode;
            renderCode();
            return;
          }
        }
      });

      resetBtn.addEventListener("click", function () {
        editor.value = origCode;
        resetBtn.hidden = true;
        renderCode();
      });

      copyBtn.addEventListener("click", function () {
        var txt = editor.value;
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(txt).catch(function () {});
        }
        copyBtn.textContent = isZh() ? "已复制" : "Copied";
        copyBtn.setAttribute("data-copied", "1");
        setTimeout(function () {
          copyBtn.removeAttribute("data-copied");
          copyBtn.textContent = isZh() ? "复制" : "Copy";
        }, 1400);
      });

      closeOutBtn.addEventListener("click", function () {
        outBox.hidden = true;
      });
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", mountPlaygrounds);
  } else {
    mountPlaygrounds();
  }
})();
