# Windows App 操作

把下列 `<skill>` 替换成此 skill 的绝对路径，`<run>` 替换成当前项目本轮状态目录。脚本使用 Windows UI Automation，复用 App 登录。App 需要保持打开、桌面可交互；运行时会切换页面和焦点。不是后台消息 API。

## 读取界面

```powershell
powershell -NoProfile -File <skill>/scripts/desktop.ps1 -Action snapshot -Snapshot <run>/ui.json
```

快照包含 `elements`：`ref`、`name`、`type`、`offscreen`、`patterns`。先过滤查看按钮、Edit 和 Document，必要时再读完整文本。主 Document 的 ValuePattern 可能是地址；读正文时应使用脚本 `read` 对 Text 控件，或快照中实际消息文本。不要把侧边栏标题当回复。

每次导航、菜单打开、发送或界面更新后重新 snapshot。引用仅有效 120 秒；脚本重新核验 runtime_id、名称、控件类型和当前 Document 名称。多个 App 主窗口时传入已验证的 `-WindowHandle`。

已在侧边栏核实唯一对话名时，可用 `-Action select -Title "对话名" -Snapshot <run>/ui.json` 点击并等待导航完成，再自动生成快照。某些 App 活动更新会把页面切回运行中的 Codex 对话；发送前重新 select，并把定位、读取快照、输入、发送放在同一次执行中的顺序步骤里。步骤之间仍核实快照，不跨对话复用引用。

```powershell
powershell -NoProfile -File <skill>/scripts/desktop.ps1 -Action click -Snapshot <run>/ui.json -Ref e12
powershell -NoProfile -File <skill>/scripts/desktop.ps1 -Action read -Snapshot <run>/ui.json -Ref e34
```

`e12/e34` 仅是示例，不可直接照用。菜单展开后等待界面更新再取新快照。在当前验证的 App 中，模式按钮可用 `-Action expand` 展开，菜单项可用 click 调用 Invoke。普通 click 在没有 Invoke 时使用当前控件坐标，不把展开菜单误当成打开对话。

若控件树不完整，可截图检查当前窗口：

```powershell
powershell -NoProfile -File <skill>/scripts/desktop.ps1 -Action capture -Snapshot <run>/app.png
```

查看该图片后才可用 `-Action point -Snapshot <run>/ui.json -X <x> -Y <y>`；坐标为截图中的窗口相对像素。先刷新 UI 快照与截图，窗口尺寸/位置变化就重新捕获，不猜测坐标。

## 状态与消息

```powershell
python <skill>/scripts/session.py --state <run> init
# 可选：init --target "指定对话" --max-exchanges 6 --max-seconds 7200
python <skill>/scripts/session.py --state <run> bind --target "界面核实后的研究对话" --origin "当前 Codex 对话"
python <skill>/scripts/session.py --state <run> prepare --kind design --input <run>/task.txt
```

prepare 返回 `message_file`。其中的单行 JSON 保留原始换行转义，方便桌面输入而不意外提交。

```powershell
powershell -NoProfile -File <skill>/scripts/desktop.ps1 -Action type -Snapshot <run>/ui.json -Ref <输入框ref> -InputFile <message_file>
python <skill>/scripts/session.py --state <run> dispatched
# 重新 snapshot，核实目标和请求内容，再点击发送按钮的最新 ref。
```

type 只接受空 Edit 控件，优先 ValuePattern，否则用 Unicode SendInput；不会读写剪贴板，也不会自动提交。输入后回读校验；如发现残留草稿，不覆盖。部分 ChatGPT 输入框的空值会返回占位提示（如“询问 ChatGPT”）；只有截图确认它是空框占位文字后，才能传 `-AllowPlaceholder`，该开关只允许值与控件 Name 完全一致的情况。必要时 `key` 可对已核实的控件发送 Enter/Escape/Home/End/Up/Down/Tab；优先点击明确的发送按钮。

清理本次未提交的测试/失败草稿时，使用 `-Action clear-own-draft -InputFile <本次消息文件>`；它仅在草稿与文件完全一致时清除，不能用于清空用户草稿。

把真正的 assistant JSON 回复（含 `RC_END_<id>`）原样存入 UTF-8 文件：

```powershell
python <skill>/scripts/session.py --state <run> complete --input <run>/reply.txt
python <skill>/scripts/session.py --state <run> status
python <skill>/scripts/session.py --state <run> prepare --kind review --input <run>/evidence.txt
```

不要用 shell 插值拼接消息文本或执行模型提供的代码。使用文件传递文本。状态脚本只校验格式和轮次；语义验收、消息归属与用户授权仍需 Codex 核实。

## 无需用户选择的参数

对话名称省略时由当前界面和会话上下文解析，`bind` 是 agent 内部记录步骤，不要求用户手填。没有明确当前研究对话且候选冲突时才询问。默认不自动建新 Chat。

测试使用 `python -m unittest discover -s <skill>/tests`。本机验证记录见交付目录中的 `VALIDATION.md`（如有）；不要把静态检查或本地协议测试当作真实 ChatGPT 端到端成功。
