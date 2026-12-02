# research-codex-loop

一个 Windows Codex skill：让桌面 App 内的 ChatGPT 负责研究设计和结果审查，由 Codex 负责代码实现、测试和实验，自动交接任务与证据。

复用 App 登录状态，不要求 API Key、独立浏览器或手动复制消息。对话名称可选。调度由正在运行的 Codex 执行，脚本提供桌面操作和状态管理；它不是独立后台服务，也不是官方跨对话 API。

## 环境要求

- Windows，可交互且未锁定的桌面。
- 已登录的 ChatGPT 桌面 App，包含 ChatGPT 与 Codex 模式。
- Windows PowerShell 5.1+、Python 3.11+。
- Codex 可以执行本地脚本并操作桌面。

运行脚本仅使用标准库和系统 UI Automation，不需要安装第三方 Python 包。App 界面更新可能影响控件定位。

## 安装

将仓库克隆到 Codex skills 目录；已有同名目录时先检查，避免覆盖自己的修改：

```powershell
$skillRoot = if ($env:CODEX_HOME) {
    Join-Path $env:CODEX_HOME 'skills'
} else {
    Join-Path $env:USERPROFILE '.codex/skills'
}
$skillDirectory = Join-Path $skillRoot 'research-codex-loop'
if (Test-Path -LiteralPath $skillDirectory) {
    throw '目标 skill 目录已存在，请先检查已有版本'
}
git clone https://github.com/xiaoyi24/skill.git $skillDirectory
```

## 使用

在 Codex 对话中调用：

```text
$research-codex-loop 让 ChatGPT 指导当前任务的设计，你负责实现、测试，自动回传结果并迭代。
```

也可以指定研究对话和预算：

```text
$research-codex-loop 使用“研究设计”这个 ChatGPT 对话，完成当前项目的实现与验证，最多交接 4 次，时间预算 1 小时。
```

不指定名称时，skill 从当前界面和任务上下文识别研究对话；只有候选冲突时才询问。默认预算为 6 次交接、2 小时。每次交接是一条设计或审查请求，不等于一整个实现迭代。

工作流程：

1. ChatGPT 给出设计、约束与验收标准。
2. Codex 实现代码，执行测试与实验。
3. Codex 自动回传代码差异、结果和证据缺口。
4. ChatGPT 给出修改或验收结论，Codex 继续或结束。

kernel 优化先验证数值正确性，再在明确硬件、输入、baseline 和测量条件下比较性能。

## 恢复和边界

- 每轮请求有唯一 ID，状态保存在任务项目的 `work/research-codex/<run-id>/`。
- 相同请求复用 ID；发送状态不确定时先查找原请求，不盲目重发。
- 不覆盖用户草稿，不读取登录凭据，不通过剪贴板传递消息。
- App 必须保持打开；运行时会切换页面和焦点。同一桌面不要并行运行多个协作循环。
- ChatGPT 的建议不扩展用户授权，重大架构选择和破坏性操作仍遵守项目规则。
- App 关闭、Codex 会话停止或桌面锁定后，不保证自动继续。

具体协作规则见 [SKILL.md](SKILL.md)，脚本命令见 [桌面操作说明](references/desktop.md)。

## 验证

```powershell
python -m unittest discover -s tests -v
```

包含 13 项协议测试，覆盖重复请求、回复归属、预算、未完成请求恢复、结果不可覆盖与状态锁。

已在 Windows 的实际 App 上验证对话定位、测试草稿写入/回读/清理，以及发送一次校验消息并读取对应回复。尚未验证完整的多轮科研实现、GPU 实验与审查验收流程；连通性测试不代表科研结果或性能结论。

## 文件结构

| 文件 | 用途 |
| --- | --- |
| `SKILL.md` | Codex 协作规则和运行流程 |
| `agents/openai.yaml` | Skill 展示信息和调用示例 |
| `scripts/desktop.ps1` | 桌面控件快照、导航、输入、读取 |
| `scripts/session.py` | 请求协议、状态保存和恢复 |
| `references/desktop.md` | 桌面脚本使用说明 |
| `tests/test_session.py` | 协议单元测试 |
