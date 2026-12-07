$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$launcher = Get-Content -Raw (Join-Path $repo 'launcher\windows\agy-tw.ps1')
$match = [regex]::Match($launcher, "(?s)\`$source\s*=\s*@'\r?\n(.*?)\r?\n'@")
if (-not $match.Success) { throw 'Could not find the launcher C# source block.' }
if ($null -eq ('AgyPtyProxy' -as [type])) {
    Add-Type -TypeDefinition $match.Groups[1].Value -Language CSharp
}
$conPtyIssue = [AgyPtyProxy]::ProbeConPty()
if ($conPtyIssue) { Write-Host "INFO: ConPTY unavailable; launcher will direct users to path A. $conPtyIssue" }

$cases = @(
    @('Add a directory to the workspace', '將目錄加入工作區'),
    @('List available custom agents', '列出可用的自訂代理'),
    @('View and review artifacts', '檢視與審閱產物'),
    @('Ask a side question without interrupting the current task', '在不中斷目前工作的情況下提出旁支問題'),
    @('Show release notes and changes', '顯示版本資訊與變更'),
    @('Clear conversation and start a new one', '清除對話並開始新對話'),
    @('Search code in the workspace (usage: /codesearch <query>)', '搜尋工作區程式碼'),
    @('Open settings panel', '開啟設定面板'),
    @('Visualize current context usage', '顯示目前上下文用量'),
    @("Copy the last planner response to the clipboard, the n-th with '/copy n', or the /btw answer with '/copy btw'", '複製最後一則規劃回覆'),
    @('Show remaining G1 credits and purchase link', '顯示剩餘 G1 點數與購買連結'),
    @('View uncommitted changes and per-turn diffs', '檢視未提交的變更與各回合差異'),
    @('Set the reasoning effort', '設定推理強度'),
    @('Exit the CLI', '離開 CLI'),
    @('Submit qualitative feedback to improve the agent', '提交意見回饋以協助改善代理'),
    @('Create a branch of the current conversation at this point, optionally specifying a project ID to fork into', '在此處為目前對話建立分支'),
    @('Show available commands and keybindings', '顯示可用指令與按鍵對應'),
    @('Manage hook configurations for tool events', '管理工具事件的 Hook 設定'),
    @('Set custom keybindings', '設定自訂按鍵對應'),
    @('Log out', '登出'),
    @('Manage MCP servers', '管理 MCP 伺服器'),
    @('Set a model, or run a single prompt on another model', '設定模型'),
    @('Open a file or view opened/edited files', '開啟檔案或檢視已開啟／編輯的檔案'),
    @('Manage tool permissions', '管理工具權限'),
    @('Manage, discover, install, uninstall, enable, and disable plugins', '管理、探索、安裝、解除安裝、啟用與停用外掛'),
    @('Create and edit projects', '建立與編輯專案'),
    @('Dictate a prompt using your microphone', '使用麥克風聽寫提示'),
    @('Turn on remote control for this session (off to disable)', '啟用此工作階段的遠端控制'),
    @('Rename the current conversation', '重新命名目前對話'),
    @('Browse and resume past conversations', '瀏覽並繼續過往對話'),
    @('Rewind conversation to a previous message', '將對話倒回先前訊息'),
    @('List available skills', '列出可用技能'),
    @('Toggle the statusline', '切換狀態列'),
    @('View background tasks', '檢視背景工作'),
    @("Toggle streaming the model's full thinking in the transcript", '切換是否在逐字稿中串流顯示模型完整思考過程'),
    @('Toggle custom terminal window title', '切換自訂終端視窗標題'),
    @('View model quota usage', '檢視模型配額用量'),
    @('Dictate a prompt or talk with the agent by voice', '使用語音聽寫提示或與代理對話'),
    @('Run until the specified goal is completely finished.', '持續執行，直到指定目標完成。'),
    @('Compact the conversation now (summarize history to free up the context window).', '立即壓縮對話'),
    @('Run an instruction on a recurring schedule or as a one-time timer.', '依週期排程或單次計時器執行指令。'),
    @('Invoke a browser agent for web tasks.', '呼叫瀏覽器代理處理網頁工作。'),
    @('Plan carefully before executing a task.', '執行前仔細規劃。'),
    @('Interview me to align on a plan.', '訪談我以對齊計畫。'),
    @('Reflect on recent successes or corrections to capture reusable skills or rules.', '回顧近期成功經驗或修正'),
    @('Comprehensive guide and reference for the Antigravity Customization System.', 'Antigravity 自訂系統完整指南與參考資料。'),
    @('Provides a comprehensive guide, quick reference, and sitemap for Google Antigravity (AGY), including the Antigravity CLI (agy), Antigravity 2.0, Antigravity IDE, Python SDK, slash commands, keybindings, and customizations (skills, rules, MCP, sidecars). Activate this skill when the user asks questions about how to use, configure, or customize Antigravity, AGY, the agy CLI, the Antigravity IDE, or Antigravity 2.0.', '提供 Google Antigravity（AGY）完整指南'),
    @('How to write and run a dynamic workflow script with the `run_workflow` tool:', '如何使用 `run_workflow` 工具撰寫並執行動態工作流程指令碼：'),
    @('(Preview & Quota Heavy) Run a swarm: several agents working in parallel on', '（預覽／配額消耗較高）執行 Swarm 多代理並行工作…')
)

$shortcuts = @(
    @('Open slash commands', '開啟斜線指令'),
    @('Insert newline fallback', '插入換行（替代方式）'),
    @('Manage subagent', '管理子代理'),
    @('Send with opposite Queued Messages setting', '依相反的「佇列訊息」設定傳送'),
    @('Paste image/video', '貼上圖片／影片'),
    @('Undo', '復原'),
    @('Go back / dismiss', '返回／關閉'),
    @('Exit', '離開'),
    @('Go to bottom', '移至底部'),
    @('Open prompt in $EDITOR', '在 $EDITOR 中開啟提示'),
    @('Go to top', '移至頂端'),
    @('Approve subagent fast', '快速核准子代理'),
    @('Clear CLI screen', '清除 CLI 畫面'),
    @('Toggle trajectory view', '切換軌跡檢視'),
    @('Review artifact', '檢視成品'),
    @('Redo', '重做'),
    @('Yank (paste from kill ring)', '從剪貼環貼上'),
    @('Insert newline', '插入換行'),
    @('Suspend CLI', '暫停 CLI'),
    @('Send message or confirm', '傳送訊息或確認'),
    @('Rename', '重新命名'),
    @('Delete', '刪除'),
    @('Start voice dictation', '開始語音聽寫'),
    @('Half page down', '向下半頁'),
    @('Cycle mode', '切換模式'),
    @('Half page up', '向上半頁'),
    @('Select and copy text', '選取並複製文字')
)

# Newly observed fixed UI strings in CLI 1.5.19-1.5.25.
$newUiCases = @(
    @('Color Scheme     Adaptive', '色彩方案         自動適應'),
    @('Color Scheme     Terminal', '色彩方案           終端機'),
    @('Color Scheme     Light', '色彩方案          淺色'),
    @('Color Scheme     Dark', '色彩方案         深色'),
    @("Follows the terminal's background: draws with Color Scheme     Light while it is light and Color Scheme     Dark while it is dark, and switches when the terminal's theme does.", '依終端機背景切換：背景為淺色時使用淺色主題，背景為深色時使用深色主題，並隨終端機主題自動切換。'),
    @("The scheme to draw with while the terminal's background is dark: a dark scheme, or terminal for the terminal's own colors.", '終端機背景為深色時使用的主題：深色主題，或使用終端機本身的色彩。'),
    @("The scheme to draw with while the terminal's background is light: a light scheme, or terminal for the terminal's own colors.", '終端機背景為淺色時使用的主題：淺色主題，或使用終端機本身的色彩。'),
    @('Only applies when Color Scheme is adaptive.', '僅適用於色彩方案設為「自動適應」時。'),
    @('Color scheme set to %s', '色彩方案已設為 %s'),
    @('Choose your color scheme:', '選擇色彩方案：'),
    @('Select the CLI color scheme', '選擇 CLI 色彩方案'),
    @('Unknown color scheme %q (available: %s)', '未知色彩方案 %q（可用選項：%s）'),
    @('Exited /theme command', '已結束 /theme 指令'),
    @('Connecting...', '連線中…'),
    @('Recording', '錄音中'),
    @('Dictation of a prompt', '提示聽寫'),
    @('Talk with the agent by voice (/voice live) or dictate a prompt (/voice dictate). /record always dictates.', '以語音與代理交談（/voice live）或聽寫提示（/voice dictate）。/record 一律使用聽寫。'),
    @('No prompt available', '目前沒有可用提示'),
    @('no prompt available', '目前沒有可用提示'),
    @('esc to discard', 'Esc 捨棄'),
    @('Finishing up...', '正在完成…'),
    @('Tab to expand', 'Tab 展開'),
    @('ctrl+o to collapse', 'Ctrl+O 收合'),
    @('F6 mute', 'F6 靜音'),
    @('esc hang up', 'Esc 結束通話'),
    @('Started voice chat', '語音通話已開始'),
    @('Stopped voice chat', '語音通話已結束'),
    @('Voice transcript', '語音逐字稿'),
    @('Copy transcript', '複製逐字稿'),
    @('↑/↓ Navigate · enter Select · tab Complete', '↑/↓ 導覽 · Enter 選取 · Tab 自動完成'),
    @('enter Select', 'Enter 選取'),
    @('tab Complete', 'Tab 自動完成'),
    @('esc to cancel', 'Esc 取消'),
    @('↓ 45 more', '↓ 另有 45 項'),
    @('Live', '即時語音'),
    @('speaking', '正在說話'),
    @('listening', '正在聆聽'),
    @('thinking', '思考中'),
    @('mute', '靜音'),
    @('hang up', '結束通話'),
    @('Voice Mode', '語音模式'),
    @('Dictation', '聽寫'),
    @('Volume', '音量'),
    @('Full Duplex', '全雙工'),
    @('Playback Speed', '播放速度'),
    @('Rewind Conversation (chat only)', '倒回對話（僅限對話紀錄）'),
    @('Yes, run command again to rewind', '是，再次執行指令並倒回'),
    @('No user messages to rewind to.', '沒有可倒回的使用者訊息。'),
    @('prev/next prompt', '上一則／下一則提示'),
    @('Rewind Conversation', '倒回對話'),
    @('Enter a project name.', '請輸入專案名稱。'),
    @('Enter project name...', '輸入專案名稱…'),
    @('Loading projects...', '正在載入專案…'),
    @('Setup Script', '設定指令碼'),
    @('Clear script', '清除指令碼'),
    @('Project Name', '專案名稱'),
    @('Exit and fix manually', '離開並手動修正'),
    @('Continue with defaults this session', '本工作階段使用預設值繼續'),
    @('Overwrite the file with defaults', '以預設值覆寫檔案'),
    @('Setup script must be valid UTF-8.', '設定指令碼必須是有效的 UTF-8。'),
    @('setup script must be at most 64 KiB', '設定指令碼大小不得超過 64 KiB'),
    @('Setup Script must be at most 64 KiB.', '設定指令碼大小不得超過 64 KiB。'),
    @('Clear Filter', '清除篩選'),
    @('Keep Editing', '繼續編輯'),
    @('Clear Search', '清除搜尋'),
    @('Editor Mode', '編輯器模式'),
    @('Editor Mode     Insert First', '編輯器模式      先進入插入模式'),
    @('Live Mode', '即時語音模式'),
    @('type to filter...', '輸入以篩選…'),
    @('Only applies when Editor Mode is set to Vim (no effect in Default mode). When on, Vim editing starts in Insert mode and a bare Enter submits.', '僅在編輯器模式設為 Vim 時適用（預設模式中無效）。啟用後，Vim 編輯會從插入模式開始，單按 Enter 即可送出。'),
    @('Settings', '設定'),
    @('Voice', '語音'),
    @('Voice Mode', '語音模式'),
    @('Settings Voice', '設定 語音'),
    @('Auto', '自動'),
    @('Default', '預設'),
    @('Insert First', '先進入插入模式'),
    @('Transcript', '逐字稿'),
    @('Adaptive', '自動適應'),
    @('Terminal', '終端機'),
    @('Light', '淺色'),
    @('Dark', '深色'),
    @('Solarized Light', 'Solarized 淺色'),
    @('Solarized Dark', 'Solarized 深色'),
    @('Colorblind-friendly Light', '色盲友善淺色'),
    @('Colorblind-friendly Dark', '色盲友善深色')
)

$translatorType = [AgyPtyProxy].GetNestedType('VtTranslator', [Reflection.BindingFlags]'NonPublic')
$stream = [IO.MemoryStream]::new()
$translator = [Activator]::CreateInstance($translatorType, [Reflection.BindingFlags]'Instance,Public,NonPublic', $null, [object[]]@($stream), $null)
$sourceLines = @($cases | ForEach-Object { $_[0] }) + @($shortcuts | ForEach-Object { $_[0] }) + @($newUiCases | ForEach-Object { $_[0] }) + @(
    'Type / to see available commands',
    'Keyboard: ↑/↓ Navigate · ←/→ Switch View esc Close',
    'C:\Users\Example\workspace'
)
$esc = [char]27
$ansiThemeRow = [string]$esc + '[1mColor Scheme' + [string]$esc + '[0m     ' + [string]$esc + '[1mDark' + [string]$esc + '[0m'
$sourceLines += $ansiThemeRow
$ansiFooter = [string]$esc + '[1m↑/↓ Navigate · enter' + [string]$esc + '[0m ' + [string]$esc + '[1mSelect · tab Complete' + [string]$esc + '[0m'
$sourceLines += $ansiFooter
$ansiMoreRow = [string]$esc + '[1m↓ 45 more' + [string]$esc + '[0m'
$sourceLines += $ansiMoreRow
$ansiCancel = [string]$esc + '[1mesc' + [string]$esc + '[0m to cancel'
$sourceLines += $ansiCancel
$input = (($sourceLines -join "`n") + "`n").ToCharArray()
$translatorType.GetMethod('Process').Invoke($translator, @($input, $input.Length))
$output = [Text.Encoding]::UTF8.GetString($stream.ToArray())

foreach ($case in @($cases) + @($shortcuts) + @($newUiCases)) {
    if (-not $output.Contains($case[1])) {
        throw "Missing translation for '$($case[0])'; expected '$($case[1])'.`n$output"
    }
}
foreach ($expected in @('輸入 / 查看可用指令', '鍵盤：↑/↓ 導覽 · ←/→ 切換檢視 Esc 關閉', 'C:\Users\Example\workspace')) {
    if (-not $output.Contains($expected)) { throw "Missing expected UI output: $expected`n$output" }
}
if (-not $output.Contains(([string]$esc + '[1m色彩方案' + [string]$esc + '[0m     ' + [string]$esc + '[1m深色' + [string]$esc + '[0m'))) {
    throw "Missing ANSI-segmented color scheme translation.`n$output"
}
if (-not $output.Contains(([string]$esc + '[1m↑/↓ 導覽 · Enter' + [string]$esc + '[0m ' + [string]$esc + '[1m選取 · Tab 自動完成' + [string]$esc + '[0m'))) {
    throw "Missing ANSI-segmented autocomplete footer translation.`n$output"
}
if (-not $output.Contains(([string]$esc + '[1m↓ 另有 45 項' + [string]$esc + '[0m'))) {
    throw "Missing ANSI-segmented more-items translation.`n$output"
}
if (-not $output.Contains(([string]$esc + '[1mEsc' + [string]$esc + '[0m 取消'))) {
    throw "Missing ANSI-segmented cancel footer translation.`n$output"
}

Write-Host 'PASS: launcher maps 49 command descriptions, 27 shortcut descriptions, and new 1.5.19-1.5.25 UI samples.'
