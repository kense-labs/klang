# 原生数学形式化验证（`k verify` 与安全契约）

K 编译器内置了一套**零外部软件依赖的纯 K 数学形式化证明引擎**（默认 `--solver builtin`，亦支持可选 `--solver z3` 交叉验证）。开发者无需安装 Z3、Coq、Lean 或任何第三方求解器，即可在编译期完成功能正确性、整数无溢出、数组无越界、循环与递归必终止以及无数据竞争并行的数学证明。

```sh
k check app.k          # 类型检查 + 越界消除 + checkfree/abortfree/total/nowrap + ensures 证明
k claims app.k --json  # 审计逐函数编译器安全声明与可达 FFI 假设
k verify app.k         # 零依赖三阶段自闭环数学形式化证明
```

---

## 1. 安全限定符与证明阶梯

K 将静态安全保证划分为逐级递进的契约体系，所有限定符均支持函数级与模块文件级（`default ...;`）：

| 限定符 / 指令 | 编译器静态证明内容 | 无法证明时的编译行为 |
|---|---|---|
| `checkfree fn` / `default checkfree;` | 函数体（及可达调用）内所有数组/切片下标与子切片范围均合法 | 残留任意一条运行时越界检查即报错 |
| `abortfree fn` / `default abortfree;` | 蕴含 `checkfree`，并保证绝不触发 `abort()`、`exit()`、未证 `assert()`、空容器 `pop()`/`pop_n()` 或未证除零/取模 | 存在任意潜在中止路径即报错 |
| `total fn` / `default total;` | 蕴含 `abortfree`，并证明良基必终止（支持 `for`、单调 `while`、显式 `decreases`；拒绝 `loop {}`、`extern` 与未证递归）；`pure total fn` 生成 C `__attribute__((const/pure))` | 存在潜在死循环或未证递归即报错 |
| `nowrap fn` / `default nowrap;` | 在满足 `requires` 的全体输入域上，函数内所有整数运算均不会发生机器整数溢出/回绕（由纯 K 内置证明器自动证明） | 存在任意溢出反例或无法证明即报错 |
| `may_abort fn` | 在 `default abortfree;` / `default total;` 模块中的显式边界豁免声明（记入 `k claims` 并受 `--freeze` 锁定） | — |
| `requires` / `ensures` | 调用点静态校验 `requires`（已证则消除检查，`export fn` 的 C ABI 入口强制保留运行时护栏），退出路径严格证明 `ensures` | `abortfree` 中未证 `requires` 或 `ensures` 证伪/未知即报错 |
| `struct invariant` | 在字面量构造、`default(...)` 与受追踪字段修改时静态校验不变量，读取结构体时自动作为前提注入证明器 | 任意构造或写入可能破坏不变量即报错 |
| `par for` | 计数范围 + `abortfree` 循环体 + 禁止修改外层标量 + 单射仿射写下标 `a * i + c`（`a != 0`）+ 静态无别名切片；生成 `#pragma omp parallel for` / `#pragma clang loop vectorize(enable)` / `#pragma GCC ivdep` | 存在任意潜在跨迭代数据竞争即拒绝编译 |

---

## 2. 契约、无溢出证明与 `nowrap fn`

在函数上声明 `requires` / `ensures`，或使用 `nowrap fn`（以及文件级 `default nowrap;`）静态排除一切整数溢出：

```klang
nowrap fn sq_plus1(x: i64) -> i64
    requires bounded: -1000 <= x && x <= 1000
    ensures positive: result >= 1
{
    return x * x + 1;
}

fn main() {
    print(sq_plus1(7));
}
```

- 在 `k check`、`k build` 与 `k run` 期间，超出线性 BCE 表达能力的非线性 `ensures` 与 `nowrap` 义务会自动交由内置纯 K 证明器（`src/k/verify_native.k`）完成验证，失败即闭环拦截。
- **`export fn` C ABI 边界保护**：即使 K 程序内部所有调用点均已静态满足 `requires`，导出的 `export fn` 仍会在生成的 C 入口保留运行时 `requires` 护栏，防御来自外部 C 调用方的非法参数。

---

## 3. 循环归纳证明（`invariant`、`decreases`、早退）与零开销 `ghost`

`k verify` 对 `while` / `for` 循环执行严格独立的霍尔逻辑五项验证条件（初始基例、归纳保持、良基终止、循环体安全与早退 `return`/`break`/`continue`、正常退出）。通过 `ghost let`、`ghost var` 与 `ghost { ... }` 编写的辅助证明状态仅参与编译期验证，**无法泄漏或修改运行时状态，且生成零字节运行时机器码**：

```klang
fn binary_search(xs: const i64[:], key: i64) -> i64
    requires xs.len <= 1000
    ensures found_ok: result < 0 || (0 <= result && result < xs.len && xs[result] == key)
{
    var lo: i64 = 0;
    var hi: i64 = xs.len;
    ghost var steps: i64 = 0;
    while lo < hi
        invariant 0 <= lo && lo <= hi && hi <= xs.len && steps >= 0
        decreases hi - lo
    {
        ghost { steps += 1; }
        let mid = lo + (hi - lo) / 2;
        if xs[mid] == key { return mid; }
        if xs[mid] < key { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

fn main() {
    let arr: i64[5] = [2, 5, 9, 14, 21];
    print(binary_search(arr[..], 14));
}
```

直接运行 `k verify binary_search.k` 即可在零外部依赖下证通全部路径与无溢出性。

---

## 4. 良基直接递归与互递归归纳（`recursive fn` + `decreases`）

直接递归与互递归函数（`f <-> g`）均采用**良基强归纳法**验证：

1. 任何递归或互递归调用环路中的所有函数都必须显式声明 `decreases` 度量（通过调用图环检测 fail-closed 拦截，彻底杜绝 `f(x) = g(x) = f(x)` 发生循环自证）。
2. 函数入口必须证明 `decreases(params) >= 0`。
3. 在每个递归或互递归调用点，证明器先验证 `requires(args)` 与严格递减 `0 <= callee.decreases(args) < caller.decreases(params)`，**之后**才允许假设被调函数满足归纳假设 `ensures(args, call_result)`。

```klang
recursive fn tri_sum(n: i64) -> i64
    requires 0 <= n && n <= 1000
    ensures closed: 2 * result == n * (n + 1)
    decreases n
{
    if n == 0 { return 0; }
    return n + tri_sum(n - 1);
}

fn main() {
    print(tri_sum(10));
}
```

---

## 5. `struct invariant`、可变引用参数、带负载 `enum`（ADT）与 `match`

- **标量结构体与 `struct invariant`**：参数读取时自动注入不变量前提，字面量构造及可变引用结构体（`w: Window&`）退出时强制验证不变量，并支持模块化结构体返回调用。
- **可变引用参数（`x: i64&`、`w: Window&`）**：精确区分入口前态 `old(x)` 与退出后态 `x`，逐字段校验整数溢出，并在 void 契约中植入变异体拦截永真水契约。
- **无负载与带负载 `enum`（代数数据类型 ADT）**：支持单元变体、标量负载构造（`Opt.Some { val: x }`）、等值比较，以及在函数体、`requires` 与 `ensures` 中逐路径验证带负载绑定的 `match`（`Some s => s.val`）：

```klang
struct Window {
    lo: i64 = 0,
    hi: i64 = 0,
    invariant ord: 0 <= lo && lo <= hi && hi <= 10000,
}

fn shift_window(w: Window, d: i64) -> Window
    requires 0 <= d && d <= 1000 && w.hi + d <= 10000
    ensures same_len: result.hi - result.lo == w.hi - w.lo
{
    return Window { lo: w.lo + d, hi: w.hi + d };
}

enum Conn { Idle, Open, Closed }

fn conn_step(s: Conn, close: bool) -> Conn
    ensures not_idle: result != Conn.Idle
{
    return match s {
        Idle => if close { Conn.Closed } else { Conn.Open },
        Open => if close { Conn.Closed } else { Conn.Open },
        Closed => Conn.Closed,
    };
}

fn main() {
    let w = shift_window(Window { lo: 2, hi: 7 }, 10);
    let s = conn_step(Conn.Idle, false);
    let tag = match s { Idle => 0, Open => 1, Closed => 2 };
    print(w.hi - w.lo, " ", tag);
}
```

---

## 6. 数学规约函数（`spec fn`）、量词、`old`、`distinct` 与 `par for`

- **`spec fn`**：仅存在于证明期、编译期彻底擦除的纯数学参照预言机（Oracle）。
- **`forall(i in lo..hi) P(i)` / `exists(i in lo..hi) P(i)`**：基于 McCarthy `select`/`store` 数组理论的有界量词，支持可变切片与 `old(xs[i])`。
- **`requires distinct(a, b)`**：静态非别名约束，在调用点由 BCE 强制检查，同时解锁 C 后端 `__restrict` 优化并支撑 `par for` 读写分离证明。
- **`prove(cond)`**：零运行时开销的编译期断言，直接由 BCE 证明。
- **`par for`**：编译期静态证明无数据竞争的并行循环，自动在生成的 C 代码中输出 OpenMP / Clang / GCC 并行与向量化指令：

```klang
fn par_add1(dst: i64[:], src: const i64[:])
    requires dst.len == src.len
    requires distinct(dst, src)
{
    par for i in 0..dst.len {
        dst[i] = src[i] + 1;
    }
}

fn main() {
    let src: i64[4] = [10, 20, 30, 40];
    var dst: i64[4] = [0; 4];
    par_add1(dst[..], src[..]);
    print(dst[3]);
}
```

---

## 7. V14–V24 高级验证能力（`T&?`、多返回值、`as!`、嵌套结构体、子切片、内置有界浮点、容器/SoA、`defer`/CPS、双变量量词、V23 数学/SOS 与 `--cross-check`）

- **流敏感可空引用（`T&?`、`Struct&?`，`S-022`）**：为每个可空引用追踪显式布尔 `is_non_null` 谓词，并在 `if p`、`p ?? default`、`!= null` 分支中自动收窄；对未判空的 `T&?` 解引用直接生成非空验证条件，绝不静默假定非空。
- **多返回值契约（`result_0..result_7`）与精确回绕转换 `as!`（`S-023`）**：多返回值函数（`-> i64, bool`）可在 `ensures` 中按槽位约束 `result_0`、`result_1` 等，并在调用点通过 `let q, ok = ...` 自动传播后置条件；`x as! T` 按精确二进制补码/取模语义编码（与运行时完全一致），而 `x as T` 显式生成范围不越界验证条件。
- **嵌套标量结构体、子切片 `xs[lo..hi]` 与零可信基 Template Houdini（`S-024`、`S-028`）**：
  - 嵌套标量结构体在构造、入参读取与链式字段修改（`r.origin.x += dx`）时自动联合校验内/外层 `struct invariant`。
  - 子切片 `xs[lo..hi]` 自动生成 `0 <= lo <= hi <= xs.len` 边界条件，保持元素映射 `sub[k] == xs[lo + k]`，并支持诸如 `distinct(xs[0..mid], xs[mid..xs.len])` 的切片不相交证明。
  - 省略或仅写部分手工 `invariant` 的 `for` 与 `while` 循环会自动启用**零可信基 Template Houdini**（含 `while` 自动良基终止性度量综合）：所有综合候选不变量均须独立通过霍尔基例 + 保持性 + 终止性证明后才可生效，绝不扩大可信计算基（TCB）。
- **零外部依赖内置有界浮点 `Real` 契约（`S-025`、`S-026`）**：默认 `--solver builtin` 即可零依赖原生证明（与 `--solver z3` 完全一致），基于精确缩放实数 Fourier-Motzkin + FM 行紧化 McCormick 双线性包络 + 凸组合包络 + 传递式浮点 `struct invariant`（如 `AABB2`、`lerp_f64`）。未显式给出有限上下界的浮点参数严格 fail-closed 返回 `Unknown`，浮点除零直接捕获为 `Counterexample`。
- **可增长/有界容器、结构体定长数组字段与 SoA 结构体切片（`S-027`）**：支持 `T[>..]` / `T[..N]`（`push`/`pop`/`pop_n`/`clear`/`len`/`cap`/`old(buf.len)` 与容量/下溢 VC、`for` 循环 `push` Houdini）、结构体定长标量数组字段（`Ring8 { data: i64[8] }`）以及标量结构体切片 SoA 建模（`Point[:]` 读写与 `struct invariant` 自动重验证）。
- **64 变量内置求解器、变量移位/位运算与复合相等性（`S-028`）**：纯 K 多项式引擎扩展至 **64 个符号变量**，支持 `0 <= k < 64` 变量移位 VC（`x << k`/`x >> k`）、非负位运算区间公理（`x & y`、`x | y`、`x ^ x == 0`）与复合标量结构体/枚举 `==`/`!=`。
- **离线密码学验签 `--verify-cert` 与可复现 `--emit-smt2` 审计导出（`S-029`、`S-030`）**：`--verify-cert <cert.json> <file.k>` 无需调用任何求解器即可离线校验 `certificate_sha256`、`source_sha256` 与 `contracts_sha256`（对证书篡改或源码漂移 fail-closed 拒收）；`--emit-smt2 <dir>` 在 `--solver builtin` 下同样可导出逐条 `K_WITNESS`/`K_MUTANT`/`K_PROOF` SMT-LIB2 脚本供独立外部审计。
- **控制流与全左值完备性（`S-031`）**：支持 `defer` LIFO 自动展开（覆盖正常退出、早退 `return`、`break` 与 `continue`）、任意嵌套 void/值早退 `return` 的续延栈 CPS 建模（解锁 `rate::cb_on_success`/`cb_on_failure`）、`guard` 收窄与引用修改合并、值语义块 `NK_BLOCK`，以及标量/切片/结构体定长数组/SoA 切片/已判空 `T&?` 全左值的复合赋值、位运算与 `++`/`--`。
- **双变量嵌套量词、二分查找精确不存在证明与 `swap` 数组帧（`S-032`）**：内置零依赖证明器原生支持双变量嵌套有序性（`forall(i in 0..xs.len) forall(j in i+1..xs.len) xs[i] <= xs[j]`）、二分查找精确不存在后置条件（`result == -1 && forall(k in 0..xs.len) xs[k] != key`）、`swap(xs, i, j)` 数组帧不变性，以及 `spec fn` 子切片/标量结构体参数（基于分段边界劈分与 Omega-Test 最小填充 FM 消元）。
- **比例缩放整数除法、原生 `min`/`max`/`abs`/`clamp`、单位区间浮点 SOS / 卡尔曼增益与精确 `~x`（`S-033`）**：双后端同时支持整数比例缩放（`0 <= (part * 10000) / total <= 10000`）、原生 `std::min`/`max`/`abs`/`clamp`（整数与有界浮点）、三次 Hermite `smoothstep` SOS（`0 <= t^2*(3-2*t) <= 1`）、卡尔曼增益与后验方差收缩（`0 <= P/(P+R) <= 1`、`0 <= (1-K)*P <= P`）以及精确位取反 `~x` 与掩码上界。
- **差分交叉审计 `--cross-check`、富 SARIF 2.1.0 反例追踪与 `--stats`（`S-034`、`S-035`）**：`k verify --cross-check` 对每条义务同时运行 `builtin` 与 `z3` 并在出现任意分歧时 fail-closed 退出；`--stats` 输出验证统计摘要；`--sarif` 附带 5 条规则元数据与 `codeFlows` 反例追踪路径。

```klang
struct Point { x: i64 = 0, y: i64 = 0, invariant nn: x >= 0 && y >= 0, }
struct Rect  { origin: Point = Point {}, w: i64 = 1, invariant pos: w > 0, }

fn checked_div(a: i64, b: i64) -> i64, bool
    requires 0 <= a && a <= 1000 && 0 <= b && b <= 1000
    ensures ok_div: (!result_1 && b == 0 && result_0 == 0) || (result_1 && b > 0 && result_0 == a / b && result_0 >= 0)
{
    if b == 0 { return 0, false; }
    return a / b, true;
}

fn read_opt(p: const i64&?, fallback: i64) -> i64
    requires fallback >= 0 && (p == null || (p >= 0 && p <= 1000))
    ensures exact: (p != null && result == p) || (p == null && result == fallback)
{
    return p ?? fallback;
}

fn main() {
    let q, ok = checked_div(42, 6);
    let r = Rect { origin: Point { x: 1, y: 2 }, w: 5 };
    print(q, " ", ok, " ", read_opt(r.w, 0));
}
```

---

## 8. 三阶段自闭环证明门禁与 CI 工作流

`k verify` 对每一条 `ensures` 契约都执行严格 fail-closed 的三阶段检测：

| 阶段 | 校验目标 | 失败定级 |
|---|---|---|
| **阶段 1 — 见证检测（`K_WITNESS`）** | `requires` 前置条件是否可满足？ | `Vacuous`（阻断矛盾前提空洞推出任意结论） |
| **阶段 2 — 植入变异体（`K_MUTANT`）** | 修改返回值后是否能使 `ensures` 失败？ | `Weak-Spec`（阻断 `result == result` 等永真水契约） |
| **阶段 3 — 全域证明（`K_PROOF`）** | 全体合法输入下的无溢出、越界、循环/递归与后置条件是否恒成立？ | `SMT-Verified`、已验证 `Counterexample` 或 fail-closed `Unknown` |

### 生产与 CI 常用命令

```sh
# 1. 零依赖运行纯 K 形式化验证并输出结构化 JSON 证书
k verify --json app.k

# 2. 内置证明器与外部 Z3 差分交叉审计（出现分歧立即 fail-closed）并输出统计
k verify --cross-check --stats app.k

# 3. 契约防削弱锁（拦截删弱 ensures、移除 nowrap/abortfree 或偷加 may_abort/FFI）
k verify --freeze verify.lock app.k
k verify --check-freeze verify.lock app.k

# 4. 自动生成并编译实跑具体反例复现文件
k verify --emit-repro repro_dir --replay app.k

# 5. 零外部依赖内置纯 K 有界模型检测（无手工 invariant 循环也可自动展开，严格定级为 `Bounded-Checked`）
k verify --bmc --unwind 16 --json app.k

# 6. 导出完整 C11 CBMC/ESBMC 校验桩（支持标量、结构体+不变量、切片与枚举）
k verify --emit-bmc harness.c --unwind 16 app.k

# 7. 导出 SARIF 2.1.0 报告、防篡改 SHA-256 证明证书与可复现 SMT-LIB2 审计脚本（全程零 Z3 依赖）
k verify --sarif report.sarif.json --proof-cert app.cert.json --emit-smt2 audit_smt2/ app.k

# 8. 离线密码学验签证明证书（零求解器调用，自动拦截篡改与源码漂移）
k verify --verify-cert app.cert.json app.k

# 9. 递归批量验证目录下全部 .k 源文件（fail-closed）
k verify --dir src/

# 10. 分析逐条验证义务耗时热点与 >= 50ms 慢证明告警
k verify --profile --json app.k

# 11. 审计全程序安全声明，出现任何未预期 FFI 假设即返回非零退出码
k claims --json --fail-on-assumed-ffi app.k
```

---

## 9. 模块化形式化证明：`proof fn`、`prove ... by`、`opaque`/`reveal`、`broadcast` 与 `int`/`nat`（`v0.9.2`）

大规模工业级形式化验证的关键在于**控制证明上下文爆炸**而非把全部定义塞进单次 SMT 查询。K（`v0.9.2+`）在零外部依赖内置证明器 `--solver builtin` 上原生实现模块化证明基础设施（100% `--cross-check:builtin+z3` 一致性，零运行时机器码开销）：

- **`proof fn` 与 `recursive proof fn`**：可复用的零运行时开销数学引理，通过独立 `requires`/`ensures`/`decreases` 契约模块化验证，仅允许在 `ghost { ... }`、`proof fn` 或 `prove(...) by { ... }` 中调用，运行时调用编译期直接拒绝（`S-037`）。
- **`prove(P) by { ... }`**：上下文隔离的局部证明块。`by { ... }` 内的局部引理调用、`broadcast use` 与 `reveal(f)` 在退出块时自动销毁，仅向外部作用域暴露已证命题 `P`（`S-038`）。
- **`opaque spec fn` + `reveal(f)`**：默认将规约函数视为不透明未解释函数（仅保留同余性 `x == y => f(x) == f(y)`），按需通过 `reveal(f);` 在当前作用域或 `by { ... }` 块内局部展开。
- **`broadcast proof fn` + `broadcast use lemma;`**：作用域内按需触发的广播引理，在匹配到未展开的 `opaque spec fn` 项时自动实例化。
- **无界数学整数 `int` 与自然数 `nat`**：仅用于 `spec fn`/`proof fn`/`ghost`/`requires`/`ensures` 的数学整数类型（`int` = $\mathbb{Z}$，`nat` = $\mathbb{N} \ge 0$；运行时使用编译期拒绝；无 `i64` 假溢出干扰；有符号整数转 `nat` 强制生成 `0 <= x` 证明义务，`S-039`）。

```klang
opaque spec fn double_spec(x: int) -> int {
    return x + x;
}

broadcast proof fn lemma_double_nonneg(x: int)
    requires x >= 0
    ensures nonneg: double_spec(x) >= 0
{
    reveal(double_spec);
}

recursive proof fn lemma_nat_add_ge(a: nat, b: nat)
    decreases b
    ensures ge_left: a + b >= a
{
    if b > 0 { lemma_nat_add_ge(a, b - 1); }
}

fn add_bounded(a: i64, b: i64) -> i64
    requires a >= 0 && b >= 0 && a <= 1000 && b <= 1000
    ensures ok: result >= a && double_spec(result) >= 0
{
    ghost {
        lemma_nat_add_ge(a as nat, b as nat);
        prove(double_spec(a) == (a as int) + a) by {
            reveal(double_spec);
        }
        broadcast use lemma_double_nonneg;
    }
    return a + b;
}

fn main() {
    print(add_bounded(15, 27));
}
```

---

## 9.1 隔离证明策略、`Seq`/`Map` 规约集合、`spec fn view` 精化与性能画像（`v0.9.3`）

阶段 2（`v0.9.3`）进一步为零外部依赖内置证明器与工具链引入 Verus 级隔离证明策略、高层数学集合类型、状态视图精化与证明热点画像（`--cross-check:builtin+z3` 100% 一致，零运行时开销）：

- **`prove(P) by(compute);`**（`S-040`）：确定性有界封闭项求值器（上限 4,096 步 / 64 层递归，零 SMT 开销），直接归约递归 `spec fn`、常量查找表与具体算术恒等式，严格尊重 `opaque`/`reveal` 边界，遇到符号变量 fail-closed 拒收。
- **`prove(P) by(bit_vector);`**（`S-041`）：独立纯 K 位向量证明器（`vn_prove_bit_vector`：最高 6 变量/64 位精确逐位真值表 + 8/16 位穷举 + 128 次边界/PRNG 反例证伪 + 声音 BV 代数规则）与 Z3 独立 `(set-logic QF_BV)` 子查询，无需污染主 LIA 上下文即可证明 XOR/移位/掩码/De Morgan 恒等式。
  整数比较先按各自的符号性扩展到共同位宽。例如 `x: i8` 取 `-1` 时，`x != -1` 为假。嵌套的相等或不等比较必须对完整的值求值，不能只比较最低位。内置与 Z3 位向量证明器都要求可达求值路径（尊重 `&&`、`||` 与单表达式 `if` 分支的短路/条件语义）上的偏函数运算满足验证定义域：除数非零、排除有符号 `MIN / -1` 与 `MIN % -1`，且移位计数在其自身位宽下满足 `0 <= n < width`（尽管运行时会对移位计数按位宽截断取模）。有符号 `%` 按欧几里得取模建模，且合法性条件与目标合取而非作为前提假设，以避免空真证明并保留不可达分支上的合法证明。主 SMT 查询统一使用 `int2bv`/`bv2int`，并对无符号位向量参数与常量采用按需 `(_ BitVec W)` 影子绑定（`(= p_i (bv2int k_bv_p_i))`）与直接 `(_ bvN W)` 字面量，兼容 Z3 4.8+ 与 Z3 5.x。主证明器（`builtin`/`z3`）与 `by(compute)` 已统一按欧几里得取模建模 `%`，在 `proof fn` 与位向量代数规则中强制检查偏函数定义域，并对 `(error ...)` 与缺失的 `K_WITNESS` fail-closed 拒收。内置与 Z3 证明缓存升级为 `builtin-v10` / `k-vsmt-v4`（含求解器版本摘要、SHA-256 完整性校验与原子写入），旧版本缓存将自动重检。
- **纯规约数学集合 `Seq<T>` 与 `Map<K, V>`**（`S-042`）：提供 11 个规约内置函数（`seq_empty`/`seq_len`/`seq_get`/`seq_push`/`seq_set`/`seq_pop`、`map_empty`/`map_contains`/`map_get`/`map_put`/`map_remove`），仅允许在 `spec fn`/`proof fn`/`ghost`/契约中使用（运行时使用编译期拒绝），原生支持 McCarthy 读写公理与外延相等性。
- **UFCS `spec fn view(...)` 视图精化**：可在 `requires`/`ensures` 中直接书写 `state.view()` 与 `step(state).view()`，将具体数据结构（`collections.ringbuf`、`storage.kv_store`、`storage.btree_page`、`collections.lru_k`、`net.pool_mgr`）精化至数学模型。
- **`k verify --profile` 与 `k lsp` 证明徽章**：按验证义务输出 `elapsed_us`、DNF `cubes`、`vars`、`fm_rows`、`quant_insts`、热点降序排行及 `>= 50ms` 慢证明告警（文本与 `--json` `summary.profile`），并在 `k lsp` 中提供 `proof fn`/`opaque spec fn`/`broadcast proof fn`/`spec fn` 与 `Seq`/`Map` 内置函数的悬浮签名和 `claims:` CodeLens 徽章。

```klang
struct SlotModel {
    used: i64 = 0,
    cap:  i64 = 16,
}

spec fn view(m: SlotModel) -> int { return m.cap - m.used; }
spec fn step_alloc(m: SlotModel) -> SlotModel { return SlotModel { used: m.used + 1, cap: m.cap }; }

recursive spec fn fact_spec(n: int) -> int {
    if n <= 1 { return 1; }
    return n * fact_spec(n - 1);
}

proof fn tactics_and_collections(s: Seq<int>, m: Map<int, int>, sm: SlotModel, k: int, v: int, x: u32)
    requires 0 <= sm.used && sm.used < sm.cap && sm.cap <= 1024
    ensures c_ok: fact_spec(5) == 120
    ensures bv_ok: (x & 31) <= 31
    ensures seq_ok: seq_pop(seq_push(s, v)) == s
    ensures map_ok: map_contains(map_put(m, k, v), k) && map_get(map_put(m, k, v), k) == v
    ensures view_ok: step_alloc(sm).view() == sm.view() - 1
{
    prove(fact_spec(5) == 120) by(compute);
    prove((x & 31) <= 31) by(bit_vector);
}

fn main() { print(120); }
```

---

## 10. 编译器自身元验证与已验证核心标准库

K 编译器自身的证明引擎、BCE 域、`restrict`/`par for` 不相交性、循环霍尔规则、良基归纳递归、可空引用 `T&?`、多返回值与 `as!`、子切片、`for`/`while` 零可信基 Houdini、内置有界浮点与 McCormick 包络、可增长/有界容器与 SoA 切片、变量移位/位运算、离线验签证书、SMT-LIB2 审计导出、`v0.9.2` 模块化证明（`proof fn`、`prove ... by`、`opaque`/`reveal`、`int`/`nat`）以及 `v0.9.3` 隔离策略/`Seq` & `Map`/覆盖率引导边位图单调性均通过 `verification/verify_all.py` 接受自动化形式化元验证：

- **51 条 Z3 SMT2 声音性定理 + 42 个植入变异体**（`verification/bce_and_restrict.smt2`）
- **TLA+ / TLC 状态机模型检测**（`verification/ClaimsCacheProtocol.tla`，7 条不变量、`queue=0`，捕获 4/4 变异体含 `CertBindsAllSpecs`、`VerifyCertDetectsTampering` 与 `CrossCheckDisagreementFailsClosed`）
- **96 个核心标准库模块形式化验证门禁**（**468 条核心契约**覆盖 134 个目标组，由 `test/stdlib_verify.lock` 锁定，CI 每次运行 `test/stdlib_verify_gate.py` 在零外部依赖内置证明器上自动校验，含 `v0.9.3` `by(bit_vector)` 证明覆盖 `diag.fuzz`、`encoding.cbor`、`encoding.bech32`，`Seq`/`Map` 与 `spec fn view` 精化证明覆盖 `collections.{ringbuf,lru_k}`、`storage.{kv_store,btree_page}`、`net.pool_mgr`，以及新增已验证模块 `encoding.base58` 与 `archive.tar`）
- 完整声音性记录（`S-001`–`S-042`）见：[声音性证明台账（Soundness Record）](../SOUNDNESS_RECORD.md)

| 领域 | 已形式化验证核心标准库模块（共 96 个） | 核心已证数学不变量 |
| :--- | :--- | :--- |
| **基础、数学与控制** | `std`、`binary`、`time`、`math.{checked,rational,linalg,fft,geom2d,poly,interp,fixed,kalman}`、`fsm` | 无溢出中点与饱和算术、格里高利闰年、V17 有界浮点 `AABB2`、V23 `smoothstep` SOS 与卡尔曼收缩、`poly` 归纳次数引理 |
| **数据结构与存储引擎** | `collections.{ringbuf,fenwick,union_find,interval,sparse_set,piece_table,consistent_hash,skip_list,rope,bitvec,bloom,treap,lru_k,dag,cms,hll,trie}`、`heap`、`slot_pool`、`cache`、`storage.{wal,lsm,btree_page,cuckoo,kv_store}`、`compress.{columnar,rle,huffman,lz4}`、`archive.tar` | `Seq`/`Map` 与 `.view()` 精化（`ringbuf`、`kv_store`、`btree_page`、`lru_k`）、树状数组/堆/CMS/HLL/Trie 边界、Treap `opaque`/`prove ... by` 证明、WAL/ZigZag/Huffman/LZ4 与 TAR 512 字节块对齐 |
| **网络、数据库与 HTTP** | `net.{resp,redis,pgwire,pg,mysql,pool_mgr,mqtt,amqp,kafka,socks5,stomp,cidr}`、`http.{headers,cache,etag,problem,health,idempotency,webhook}`、`sql`、`base64`、`encoding.{leb128,json_schema,netstring,base32,base58,cbor,bech32}`、`hash`、`text.{glob,scanner,aho_corasick}` | 精确线长组帧、SCRAM-SHA-256 与 MySQL 边界、`pool_mgr` `.view()` 连接池守恒、防重放窗口、Base32/Base64/Base58 范围、CBOR 与 Bech32 `by(bit_vector)` 头部证明 |
| **并发、共识与容错** | `sync.{lease,crdt,raft_log,gcra,backoff}`、`rate`、`resilience` | Raft 任期/提交单调（`proof fn` 传递性引理）、GCRA 突发窗口/TAT、V21 熔断器状态跃迁、`S-036` 符号取模 `[base_ms, max_ms]` 退避抖动 |
| **安全、PKI、SRE 与供应链** | `crypto.ocsp`、`security.{oauth2,rbac,secret,policy,attest}`、`diag.{pprof,histogram,fuzz,audit,slo,sbom,span,watchdog}` | OCSP 有效期窗口、V23 `~x` RBAC 掩码、`<= 25%` 密文脱敏、ABAC Deny 覆盖 Allow、SLSA Ed25519、`fuzz` AFL 边位图 `by(bit_vector)` 与 `pprof` 锁竞争边界 |

## 下一步阅读

- 完整命令行参数：[命令行工具（`k claims` 与 `k verify`）](command_line.md#41-safety-claims-k-claims-and-formal-verification-k-verify)
- 工程实践指南：[惯用 K 最佳实践（Effective K）](effective_k.md#4-bounds-check-elimination-and-checkfree-contracts)
- 声音性证明台账：[Soundness Record](../SOUNDNESS_RECORD.md)
