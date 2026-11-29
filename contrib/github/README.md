# GitHub 上游语言标识与 Topic Logo PR 物料包

本目录提供向 GitHub 官方上游仓库提交 PR 所需的全套现成物料与本地校验脚本：

1. **[`explore/`](explore/)** — 提交给 [`github/explore`](https://github.com/github/explore)，让 `https://github.com/topics/klang`（及别名 `k-lang`、`k-language`）正式展示 **Kense Logo** 与 **K 语言**卡片。
2. **[`linguist/`](linguist/)** — 提交给 [`github-linguist/linguist`](https://github.com/github-linguist/linguist)，让 GitHub 仓库卡片与 Languages 栏把 `.k` 文件原生识别为 **`● K`**（Kense 品牌蓝 `#394DF2`）并启用 `.k` 语法高亮。

---

## 一、提交 `github/explore`（Topic 页 Kense Logo）

### 本地校验
```bash
python3 contrib/github/explore/verify_explore.py
```
已按 `github/explore/test/topics_test.rb` 全部 CI 规则核验：
- 图像：`topics/klang/klang.png`（精确 `288×288` PNG，`< 7 KB`，远低于 `75 KB` 上限）
- 元数据：`topics/klang/index.md`（键名、字数、日期格式、标点、别名去重均合规）

### 提交步骤
1. 先在仓库主页 `https://github.com/kense-labs/klang` 右侧 **About** 齿轮图标中，为本仓添加 Topic：`klang`。
2. Fork [`github/explore`](https://github.com/github/explore) 并克隆到本地：
   ```bash
   git clone git@github.com:<YOUR_USER>/explore.git
   cd explore
   git checkout -b add-topic-klang
   cp -R /path/to/klang/contrib/github/explore/topics/klang topics/
   bundle exec rake test
   git add topics/klang
   git commit -m "Add klang topic for the K programming language"
   git push -u origin add-topic-klang
   ```
3. 打开 PR，直接复制 [`explore/PR_DESCRIPTION.md`](explore/PR_DESCRIPTION.md) 作为 PR 正文。

> 注意：`github/explore` 的 PR 模板包含「This change is not self-promotion」校验，建议由社区贡献者或在社区已有一定使用量后提交。

---

## 二、提交 `github-linguist/linguist`（GitHub 原生 `● K` 识别与高亮）

### 前置条件
`github-linguist/linguist` 的 `CONTRIBUTING.md` 要求新语言/共享扩展名在 GitHub 上通常需要达到 **≥ 200 个独立公开仓库**（不同用户/组织、非 Fork）的实际使用量。

### 本地校验
```bash
python3 contrib/github/linguist/verify_linguist.py build/k --online
```
校验内容包括：
- `grammar-repo/` 与 `vscode/syntaxes/klang.tmLanguage.json` 字节一致、JSON 合法、许可证为 Linguist 允许列表中的 `Apache-2.0`；
- `samples/K/*.k` 全部通过 `build/k run` 实测；
- `.k` 消歧正则在 K 样本与上游 `KCL` / `KFramework` 样本上实现 **100% 无误判**。

### 提交步骤
1. **发布独立 TextMate 语法仓**（例如 `https://github.com/kense-labs/klang-tm-grammar`）：
   ```bash
   cd contrib/github/linguist/grammar-repo
   git init -b main
   git add .
   git commit -m "Initial K language TextMate grammar (source.klang)"
   git remote add origin git@github.com:kense-labs/klang-tm-grammar.git
   git push -u origin main
   ```
2. **Fork 并修改 [`github-linguist/linguist`](https://github.com/github-linguist/linguist)**（推荐直接使用其 GitHub Codespace 或 devcontainer）：
   ```bash
   git checkout -b add-k-language
   # 1) 将 linguist/languages.yml.snippet 合并至 lib/linguist/languages.yml（按字母顺序位于 Just 与 KCL 之间）
   # 2) 用 linguist/heuristics.yml.snippet 替换 lib/linguist/heuristics.yml 中现有的 ['.k'] 段落
   # 3) 复制样本：
   cp -R /path/to/klang/contrib/github/linguist/samples/K samples/
   # 4) 导入语法子模块并生成唯一 language_id：
   script/add-grammar https://github.com/kense-labs/klang-tm-grammar
   script/update-ids
   # 5) 运行 Linguist 全套测试：
   bundle exec rake test
   ```
3. 打开 PR，复制 [`linguist/PR_DESCRIPTION.md`](linguist/PR_DESCRIPTION.md) 并附上 GitHub Code Search 链接。
4. **上游合并并随 GitHub 新版 Linguist 部署上线后**，将本仓根目录 `.gitattributes` 最后一行从：
   ```gitattributes
   *.k linguist-detectable=false
   ```
   切换为：
   ```gitattributes
   *.k linguist-language=K
   ```
   GitHub 仓库卡片与 Languages 栏即可原生显示 **`● K`**（品牌蓝 `#394DF2`）。
