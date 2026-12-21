# 单文件 Git 历史翻版（`git_prev` + `vim-fugitive`）

这套配置用于在 Neovim 中按**当前文件自身的历史**快速 diff、阅读和翻看旧版本，跳过只修改过其他文件的 commit，并沿 `--follow` 自动追踪文件重命名。

## 相关文件

- 核心实现：`lua/junyi/git_prev.lua`
- Ex 命令：`lua/config/commands.lua`（`:GdiffPrev`、`:GvdiffPrev`、`:GhdiffPrev`、`:GeditPrev`、`:GveditPrev`、`:Gep`）
- 快捷键：`lua/config/keymaps.lua`（`,gdl`、`,gel`）
- 历史 blob 局部分页：`lua/config/autocmds.lua`（`User FugitiveBlob` 自动绑定 `[v` / `]v`）
- Fugitive 懒加载：`lua/plugins/fugitive.lua`

---

## 命令与快捷键速查

### 1. 自定义单文件历史命令

| 命令 / 快捷键 | 作用 | 窗口 / diff 行为 |
| :--- | :--- | :--- |
| `:GdiffPrev [n]` / `,gdl` / `2,gdl` | 对比当前文件的前第 `n` 版 | 分屏 + diff：按窗口长宽比自动选方向（列数 > 2×行数 即屏幕上偏宽 → `:Gvdiffsplit`，否则 `:Ghdiffsplit`；`:tab` 时按整个屏幕算）；可用 `:vert` / `:hor` 覆盖 |
| `:GvdiffPrev [n]` | 同上 | 垂直分屏 + diff（底层 `:Gvdiffsplit`） |
| `:GhdiffPrev [n]` | 同上 | 水平分屏 + diff（底层 `:Ghdiffsplit`） |
| `:GeditPrev [n]` / `:Gep [n]` / `:2Gep` / `,gel` / `2,gel` | 打开当前文件的前第 `n` 版 | 当前窗口原地切换，不进 diff（底层 `:Gedit`） |
| `:GveditPrev [n]` / `:vert GeditPrev [n]` | 同上 | 新开垂直分屏，不进 diff（底层 `:vert Gsplit`） |
| `[v` / `]v`（支持 `2[v`、`2]v`） | 在 `fugitive://` 历史 blob 中向更旧 / 更新翻版 | 当前窗口原地切换；翻到最新端切回工作区真实文件。若当前窗口在 diff 中（如 `,gdl` 之后），翻版后保持 diff 和光标行；翻到最新端且旁边已是工作区文件时，直接关掉 blob 窗口并退出 diff |

说明：`:Gep` 用的是正式 `user_command` 而非 `cabbrev`，原因是 `cabbrev` 只在词边界展开，`:2Gep` 里 `2` 和 `G` 同属关键词字符不会触发缩写。

### 2. Fugitive 懒加载命令补充（`lua/plugins/fugitive.lua`）

除常用的 `:G` / `:Git` / `:Ge` / `:Gedit` / `:Gw` / `:Gdiffsplit` / `:Gvdiffsplit` / `:Ghdiffsplit` / `:Gclog` 外，已补入 4 个常用窗口/日志触发命令：

| 命令 | 作用 |
| :--- | :--- |
| `:Gsplit [obj]` | 水平分屏打开指定 Git 对象（不进 diff） |
| `:Gvsplit [obj]` | 垂直分屏打开指定 Git 对象（不进 diff） |
| `:Gtabedit [obj]` | 新建 tab 打开指定 Git 对象，不破坏当前 tab 分屏布局 |
| `:Gllog`（常用 `:0Gllog`） | 将当前文件历史载入当前窗口专属的 location list（`:lopen`），不覆盖全局 quickfix |

---

## 计数语义

数字 `n` 始终相对**当前显示内容**往前数 `n` 版（`:GdiffPrev` 与 `:GeditPrev` / `:Gep` 语义一致）：

- **工作区有未保存或未提交改动（dirty）**：`1` = 该文件最近一次 commit（`HEAD` 中的版本），`2` = 倒数第 2 次修改该文件的 commit。
- **工作区干净（clean）**：当前文件本身等价于第 1 版，因此 `1` = 上一版 commit（倒数第 2 次），`2` = 倒数第 3 次。
- **在历史 blob 中继续步进**：`[v`（或再执行 `:Gep` / `,gel`）向更旧翻，`]v` 向更新翻；超过最新提交时自动切回 `b:git_prev_work_file` 记录的当前工作区文件路径（即使历史里改过文件名也能准确回到现路径）。
- **特殊 fallback**：若用 `:Gedit <sha>:file` 打开了某个**未改动过当前文件**的 commit，工作区历史列表里找不到该 `<sha>` 时，会改为以 `<sha>` 为起点调用 `git log --follow <sha> -- <rel_path>` 往回走，避免误跳到更新版本。

---

## 设计取舍

### 1. 为什么不能用 `@~n:%` 替代

- Git 的 `@~n:%`（`HEAD~n:<path>`）按**全仓库**第一父提交计数，没有「某文件自己的前第 `n` 次 commit」的原生 revision 语法。
- 若从 `@~1`、`@~2` 逐个试探该 commit 是否修改了当前文件：
  1. 子进程次数退化为 $O(K)$（文件隔几十上百个 commit 没改时明显卡顿），而 1 次 `git log --follow --name-only` 只需几毫秒；
  2. 遇到文件重命名（如 `prompt.md` → `question.md`），旧 commit 里不存在新路径，`@~n:%` 直接失效；
  3. 非第一父节点的合并提交（merge）容易与单文件真实修改顺序不一致。

### 2. 如何复用 Fugitive 官方 API 与懒加载

`git_prev.lua` 不重复实现 Git URL 解析或仓库发现，而是直接复用 `plugin/fugitive.vim` 暴露的公开 API：

- **按需加载**：`resolve_step()` 开头调用 `require('lazy').load { plugins = { 'vim-fugitive' } }`（已加载时为空操作），使 `vim-fugitive` 保持 `lazy = true`，普通编辑文件不触发 `FugitiveDetect()`。
- **对象与仓库解析**：`FugitiveParse()` 解析当前是否为 commit blob（自动排除 `:0:...` 暂存区对象），`FugitiveGitDir()` / `FugitiveReal()` 获取仓库与工作区路径。
- **命令执行与打开**：`FugitiveExecute()` 统一执行 `git diff --quiet HEAD` 和 `git log --follow --name-only`，解析出目标 `<sha>:<path>` 后直接交给 `:Gedit` / `:Gvdiffsplit`。
- **事件挂键**：不手动重复绑定 `[v` / `]v`，由 fugitive 加载 commit blob 时派发的 `User FugitiveBlob` 自动挂接。
- **仍需自维护的状态**：仅 `b:git_prev_work_file` 一个 buffer 变量，用于在 `--follow` 跨过重命名后记住当前工作区的新文件名。

---

## 与原生命令的适用边界

| 场景 | 推荐方式 |
| :--- | :--- |
| 只看**当前文件**的上一版 / 前两版（不管中间有没有提交过别的文件或改名） | `,gdl` / `2,gdl`（diff），或 `<C-w>s` / `<C-w>v` 后 `:Gep` / `:2Gep` / `,gel` + `[v` / `]v`（纯阅读） |
| 明确要看**某分支、某已知 hash**，或刚连续只提交了当前文件 | 原生 Fugitive `[obj]`：`:Gvsplit main:%`、`:Ge @~1:%`、`:Gtabedit <sha>:%` |
| 历史轮次很多，想先扫 commit message 再挑版本 | `:0Gllog` + `:lopen`（不污染全局 quickfix），或 `:lua Snacks.picker.git_log_file()`（仅预览，注意默认回车为 checkout） |

### 3. 在 diff 中翻版为什么要特殊处理

`[v` / `]v` 底层是 `:Gedit`，在 `:GdiffPrev` 打开的 diff 窗口里直接用会丢掉 diff，原因有两层：

1. **Neovim 本身**：`'diff'` 是窗口选项，但按「窗口 + buffer」分别记忆；新 blob 进窗口时 `diff=false`（回到此窗口显示过的旧 buffer 时又会恢复旧值）。
2. **Fugitive**：`:Gvdiffsplit` 给两侧窗口都设 `w:fugitive_diff_restore`；其 `BufWinLeave` autocmd 在 tab 内恰好 2 个 diff 窗口时执行 `diffoff!`，把另一侧也拉出 diff。

`keep_diff()` 的做法：`:Gedit` 前临时清掉当前窗口的 `w:fugitive_diff_restore`（让 fugitive 的 autocmd 跳过），之后恢复该标记、`diffthis`，并 `winrestview` 回原光标行。保留标记意味着在 blob 窗口 `:q` 时 fugitive 仍会自动退出 diff。
