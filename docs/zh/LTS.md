# K 语言 v1.0 兼容性承诺与 LTS 长期支持政策

## 1. SemVer 向后兼容性承诺（`v1.x`）

自 **`v1.0.0`** 起，K 语言严格遵循语义化版本规范（`MAJOR.MINOR.PATCH`）：

- **语言语法与语义（`docs/zh/k_spec.md`）**：所有合法的 K 1.0 程序在整个 `v1.x` 生命周期内持续通过编译并保持行为兼容。
- **Tier-1 冻结标准库模块**：`test/compat_v1/stdlib_api_v1.lock` 中锁定的公开函数、结构体、常量与错误码受自动化门禁 `test/compat_v1_gate.py` 保护，禁止在 `v1.x` 中删除或破坏签名。
- **C FFI ABI 与诊断格式**：`extern`/`export` C11 ABI 布局、`k.kcl` v1 清单、`k.lock` 锁文件、`--diagnostics json`、`k verify --json`、SARIF 2.1.0 与 `k sbom` CycloneDX 1.5 输出在 `v1.x` 内保持向后兼容。
- **历史弃用别名**：已由 `slot_pool<T>` / `slice_pool<T>` 取代的 `reusable` / `reusable[]` 在 `v1.x` 期间保留兼容，推迟至未来 `v2.0.0` 移除。

## 2. 稳定等级划分

| 等级 | 覆盖范围 | 承诺 |
| :--- | :--- | :--- |
| **Stable v1.0（GA）** | C11 后端（默认）、Tier-1 标准库（`std`, `os`, `time`, `sync`, `context`, `net`, `tls`, `crypto*`, `sql`, `net.{pg,mysql,redis,kafka}`, `http*`, `json`, `hex`, `base64`, `binary`, `hash`, `diag.{pprof,sbom}`, `security.{secret,attest}`）、`k verify --solver builtin`、`k.kcl`/`k.lock`/`k sbom`/`k symbolize`、LSP/DAP | 完整 `v1.x` 向后兼容 + 安全补丁回移 |
| **Tier-2 演进面** | 其余专业纯 K 标准库模块（未列入 Tier-1 锁文件） | 增量演进优先；破坏性变更前至少提前 2 个次版本发布弃用公告 |
| **Preview / Experimental** | `--backend=native`（纯 K ARM64 与 x86_64 原生机器码后端） | `v1.0` 定位为可选预览后端，不阻塞 GA 签发；待全量对等门禁通过后在 `v1.x` 晋升稳定 |

## 3. 弃用窗口规范

任何稳定特性或 Tier-1 标准库 API 弃用前必须满足：
1. 提供文档化的替代方案与编译器/文档弃用提示；
2. 保留至少 **2 个次版本且不少于 12 个月** 的弃用过渡窗口（实际移除推迟至下一大版本 `v2.0.0`）。

## 4. 长期支持（LTS）与安全响应 SLA

- **LTS 节奏**：`v1.0` 及后续每个偶数次版本（`v1.2`、`v1.4`...）为 **LTS 版本**，提供 **24 个月** 安全漏洞与关键正确性缺陷回移支持。
- **常规次版本**：奇数次版本（`v1.1`、`v1.3`...）维护至下一个次版本发布后 6 个月。
- **安全漏洞响应 SLA**：
  - 严重 / 高危 CVE（密码学、TLS、内存安全、供应链验签）：**24 小时内响应**，**72 小时内发布签名补丁版本**。
  - 中危 / 低危问题：纳入下一个计划补丁版本（`<= 30 天`）。
