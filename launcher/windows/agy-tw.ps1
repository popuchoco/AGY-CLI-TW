[CmdletBinding(PositionalBinding=$false)]
param(
    [string]$AgyExe = '',
    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$AgyArgument = @()
)

$ErrorActionPreference = 'Stop'

$source = @'
using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

public static class AgyPtyProxy
{
    const int STD_INPUT_HANDLE = -10;
    const int STD_OUTPUT_HANDLE = -11;
    const uint ENABLE_LINE_INPUT = 0x0002;
    const uint ENABLE_ECHO_INPUT = 0x0004;
    const uint ENABLE_VIRTUAL_TERMINAL_INPUT = 0x0200;
    const uint ENABLE_PROCESSED_OUTPUT = 0x0001;
    const uint ENABLE_VIRTUAL_TERMINAL_PROCESSING = 0x0004;
    const uint EXTENDED_STARTUPINFO_PRESENT = 0x00080000;
    const int PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE = 0x00020016;
    const uint WAIT_INFINITE = 0xFFFFFFFF;

    [StructLayout(LayoutKind.Sequential)]
    struct COORD { public short X; public short Y; public COORD(short x, short y) { X=x; Y=y; } }

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct STARTUPINFO
    {
        public int cb;
        public IntPtr lpReserved;
        public IntPtr lpDesktop;
        public IntPtr lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2;
        public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct STARTUPINFOEX { public STARTUPINFO StartupInfo; public IntPtr lpAttributeList; }
    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }

    [DllImport("kernel32.dll", SetLastError=true)] static extern bool CreatePipe(out SafeFileHandle hRead, out SafeFileHandle hWrite, IntPtr attrs, uint size);
    [DllImport("kernel32.dll", SetLastError=true)] static extern int CreatePseudoConsole(COORD size, SafeFileHandle hInput, SafeFileHandle hOutput, uint flags, out IntPtr hpc);
    [DllImport("kernel32.dll", SetLastError=true)] static extern void ClosePseudoConsole(IntPtr hpc);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool UpdateProcThreadAttribute(IntPtr list, int flags, IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returnSize);
    [DllImport("kernel32.dll", SetLastError=true)] static extern void DeleteProcThreadAttributeList(IntPtr list);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool CreateProcessW(string app, StringBuilder commandLine, IntPtr processAttrs, IntPtr threadAttrs, bool inherit, uint flags, IntPtr env, string cwd, ref STARTUPINFOEX startup, out PROCESS_INFORMATION info);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetConsoleMode(IntPtr handle, out uint mode);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetConsoleMode(IntPtr handle, uint mode);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr GetStdHandle(int kind);
    [DllImport("kernel32.dll", SetLastError=true)] static extern uint WaitForSingleObject(IntPtr handle, uint ms);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] static extern uint GetConsoleCP();
    [DllImport("kernel32.dll")] static extern uint GetConsoleOutputCP();
    [DllImport("kernel32.dll")] static extern bool SetConsoleCP(uint cp);
    [DllImport("kernel32.dll")] static extern bool SetConsoleOutputCP(uint cp);
    [DllImport("kernel32.dll", SetLastError=true)] static extern int ResizePseudoConsole(IntPtr hpc, COORD size);

    static Exception Win32Error(string name) { return new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), name); }

    public static string ProbeConPty()
    {
        SafeFileHandle inputRead=null,inputWrite=null,outputRead=null,outputWrite=null;
        IntPtr hpc=IntPtr.Zero;
        try
        {
            if (!CreatePipe(out inputRead,out inputWrite,IntPtr.Zero,0)) return "CreatePipe(input): " + Win32Error("Create input pipe").Message;
            if (!CreatePipe(out outputRead,out outputWrite,IntPtr.Zero,0)) return "CreatePipe(output): " + Win32Error("Create output pipe").Message;
            int hr=CreatePseudoConsole(new COORD(80,24),inputRead,outputWrite,0,out hpc);
            if (hr != 0) return "CreatePseudoConsole: " + new System.ComponentModel.Win32Exception(hr).Message;
            return null;
        }
        catch (Exception e) { return e.Message; }
        finally
        {
            if (hpc!=IntPtr.Zero) ClosePseudoConsole(hpc);
            if (inputRead!=null) inputRead.Dispose();
            if (inputWrite!=null) inputWrite.Dispose();
            if (outputRead!=null) outputRead.Dispose();
            if (outputWrite!=null) outputWrite.Dispose();
        }
    }

    static string Quote(string s)
    {
        if (s.Length == 0) return "\"\"";
        var b = new StringBuilder("\"");
        int slashes = 0;
        foreach (char c in s)
        {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { b.Append('\\', slashes * 2 + 1).Append('"'); slashes=0; continue; }
            b.Append('\\', slashes).Append(c); slashes=0;
        }
        b.Append('\\', slashes * 2).Append('"');
        return b.ToString();
    }

    static readonly KeyValuePair<string,string>[] Maps = new [] {
        new KeyValuePair<string,string>("Keyboard Shortcuts", "鍵盤快速鍵"),
        new KeyValuePair<string,string>("Antigravity CLI understands your codebase, makes edits with your permission, and executes commands — right from your terminal.", "Antigravity CLI 能理解您的程式碼庫，經您同意後修改檔案並執行指令——直接在終端機中完成。"),
        new KeyValuePair<string,string>("Antigravity CLI understands your codebase,", "Antigravity CLI 能理解您的程式碼庫，"),
        new KeyValuePair<string,string>("Antigravity CLI understands your codebase", "Antigravity CLI 能理解您的程式碼庫"),
        new KeyValuePair<string,string>("makes edits with your permission", "經您同意後修改檔案"),
        new KeyValuePair<string,string>("executes commands", "執行指令"),
        new KeyValuePair<string,string>(", and", "，並"),
        new KeyValuePair<string,string>(" — ", "——"),
        new KeyValuePair<string,string>("right from your terminal.", "直接在終端機中完成。"),
        new KeyValuePair<string,string>("←/→ or tab to cycle", "←/→ 或按 Tab 切換"),
        new KeyValuePair<string,string>("Quick Reference", "快速參考"),
        new KeyValuePair<string,string>("/ Type to see available commands", "/ 輸入以查看可用指令"),
        new KeyValuePair<string,string>("Type to see available commands", "輸入以查看可用指令"),
        new KeyValuePair<string,string>("Available Commands", "可用指令"),
        new KeyValuePair<string,string>("Available commands", "可用指令"),
        new KeyValuePair<string,string>("Add a directory to the workspace", "將目錄加入工作區"),
        new KeyValuePair<string,string>("List available custom agents", "列出可用的自訂代理"),
        new KeyValuePair<string,string>("View and review artifacts", "檢視與審閱產物"),
        new KeyValuePair<string,string>("Ask a side question without interrupting the current task", "在不中斷目前工作的情況下提出旁支問題"),
        new KeyValuePair<string,string>("Show release notes and changes", "顯示版本資訊與變更"),
        // Antigravity CLI 1.5.23–1.5.25: adaptive color scheme and /theme picker.
        new KeyValuePair<string,string>("Color Scheme     Adaptive", "色彩方案         自動適應"),
        new KeyValuePair<string,string>("Color Scheme     Terminal", "色彩方案           終端機"),
        new KeyValuePair<string,string>("Color Scheme     Light", "色彩方案          淺色"),
        new KeyValuePair<string,string>("Color Scheme     Dark", "色彩方案         深色"),
        new KeyValuePair<string,string>("colorblind-friendly light", "色盲友善淺色"),
        new KeyValuePair<string,string>("colorblind-friendly dark", "色盲友善深色"),
        new KeyValuePair<string,string>("solarized light", "Solarized 淺色"),
        new KeyValuePair<string,string>("solarized dark", "Solarized 深色"),
        new KeyValuePair<string,string>("dark (current)", "深色（目前）"),
        new KeyValuePair<string,string>("tokyo night", "東京夜色"),
        new KeyValuePair<string,string>("Follows the terminal's background: draws with Color Scheme     Light while it is light and Color Scheme     Dark while it is dark, and switches when the terminal's theme does.", "依終端機背景切換：背景為淺色時使用淺色主題，背景為深色時使用深色主題，並隨終端機主題自動切換。"),
        new KeyValuePair<string,string>("The scheme to draw with while the terminal's background is dark: a dark scheme, or terminal for the terminal's own colors.", "終端機背景為深色時使用的主題：深色主題，或使用終端機本身的色彩。"),
        new KeyValuePair<string,string>("The scheme to draw with while the terminal's background is light: a light scheme, or terminal for the terminal's own colors.", "終端機背景為淺色時使用的主題：淺色主題，或使用終端機本身的色彩。"),
        new KeyValuePair<string,string>("Only applies when Color Scheme is adaptive.", "僅適用於色彩方案設為「自動適應」時。"),
        new KeyValuePair<string,string>("Color scheme set to %s", "色彩方案已設為 %s"),
        new KeyValuePair<string,string>("Choose your color scheme:", "選擇色彩方案："),
        new KeyValuePair<string,string>("Select the CLI color scheme", "選擇 CLI 色彩方案"),
        new KeyValuePair<string,string>("Unknown color scheme %q (available: %s)", "未知色彩方案 %q（可用選項：%s）"),
        new KeyValuePair<string,string>("Exited /theme command", "已結束 /theme 指令"),
        new KeyValuePair<string,string>("> you: add a greeting function", "> 你：新增問候函式"),
        new KeyValuePair<string,string>("Here's the change:", "變更內容如下："),
        new KeyValuePair<string,string>("Thought Process", "思考過程"),
        new KeyValuePair<string,string>("I need to add a greeting function. I'll use fmt.Printf.", "我需要新增問候函式。我會使用 fmt.Printf。"),
        new KeyValuePair<string,string>("tool: write_file main.go", "工具：write_file main.go"),
        new KeyValuePair<string,string>("task: Implementing greeting", "工作：正在實作問候函式"),
        new KeyValuePair<string,string>("error: compilation failed", "錯誤：編譯失敗"),
        new KeyValuePair<string,string>("warning: deprecation warning", "警告：棄用警告"),
        new KeyValuePair<string,string>("link: file:///path/to/main.go", "連結：file:///path/to/main.go"),
        new KeyValuePair<string,string>("accent: highlighted text", "強調：反白文字"),
        new KeyValuePair<string,string>("dim: press Enter to continue", "提示：按 Enter 繼續"),
        // Voice dictation /record UI strings present in CLI 1.5.24+.
        new KeyValuePair<string,string>("Connecting...", "連線中…"),
        new KeyValuePair<string,string>("Recording", "錄音中"),
        new KeyValuePair<string,string>("Dictation of a prompt", "提示聽寫"),
        new KeyValuePair<string,string>("Talk with the agent by voice (/voice live) or dictate a prompt (/voice dictate). /record always dictates.", "以語音與代理交談（/voice live）或聽寫提示（/voice dictate）。/record 一律使用聽寫。"),
        new KeyValuePair<string,string>("No prompt available", "目前沒有可用提示"),
        new KeyValuePair<string,string>("no prompt available", "目前沒有可用提示"),
        new KeyValuePair<string,string>("esc to discard", "Esc 捨棄"),
        new KeyValuePair<string,string>("Finishing up...", "正在完成…"),
        new KeyValuePair<string,string>("Tab to expand", "Tab 展開"),
        new KeyValuePair<string,string>("ctrl+o to collapse", "Ctrl+O 收合"),
        new KeyValuePair<string,string>("F6 mute", "F6 靜音"),
        new KeyValuePair<string,string>("esc hang up", "Esc 結束通話"),
        new KeyValuePair<string,string>("Started voice chat", "語音通話已開始"),
        new KeyValuePair<string,string>("Stopped voice chat", "語音通話已結束"),
        new KeyValuePair<string,string>("Voice transcript", "語音逐字稿"),
        new KeyValuePair<string,string>("Copy transcript", "複製逐字稿"),
        // Conversation rewind / transcript labels introduced or surfaced in 1.5.19+.
        new KeyValuePair<string,string>("Rewind Conversation (chat only)", "倒回對話（僅限對話紀錄）"),
        new KeyValuePair<string,string>("Yes, run command again to rewind", "是，再次執行指令並倒回"),
        new KeyValuePair<string,string>("No user messages to rewind to.", "沒有可倒回的使用者訊息。"),
        new KeyValuePair<string,string>("prev/next prompt", "上一則／下一則提示"),
        new KeyValuePair<string,string>("Rewind Conversation", "倒回對話"),
        // Remote Agent project setup strings surfaced in 1.5.25.
        new KeyValuePair<string,string>("Enter a project name.", "請輸入專案名稱。"),
        new KeyValuePair<string,string>("Enter project name...", "輸入專案名稱…"),
        new KeyValuePair<string,string>("Loading projects...", "正在載入專案…"),
        new KeyValuePair<string,string>("Setup Script", "設定指令碼"),
        new KeyValuePair<string,string>("Clear script", "清除指令碼"),
        new KeyValuePair<string,string>("Project Name", "專案名稱"),
        // CLI 1.5.20+ /config list and grouped sub-pages, observed in 1.5.25.
        new KeyValuePair<string,string>("Search:", "搜尋："),
        new KeyValuePair<string,string>("Agent Mode", "代理模式"),
        new KeyValuePair<string,string>("Animation Speed", "動畫速度"),
        new KeyValuePair<string,string>("Artifact Review", "產物審查"),
        new KeyValuePair<string,string>("Conversation Picker Grouping", "對話選擇器分組"),
        new KeyValuePair<string,string>("Copy on Select", "選取時複製"),
        new KeyValuePair<string,string>("Editor", "編輯器"),
        new KeyValuePair<string,string>("Enable Telemetry", "啟用遙測"),
        new KeyValuePair<string,string>("Non-Workspace Access", "非工作區存取"),
        new KeyValuePair<string,string>("Notifications", "通知"),
        new KeyValuePair<string,string>("Queued Messages", "佇列訊息"),
        new KeyValuePair<string,string>("Rendering Mode", "顯示模式"),
        new KeyValuePair<string,string>("Seasonal Themes", "季節主題"),
        new KeyValuePair<string,string>("Show Active Tasks", "顯示進行中工作"),
        new KeyValuePair<string,string>("Show Feedback Survey", "顯示意見調查"),
        new KeyValuePair<string,string>("Show Tips", "顯示提示"),
        new KeyValuePair<string,string>("Tool Permission", "工具權限"),
        new KeyValuePair<string,string>("Use AI Credits", "使用 AI 點數"),
        new KeyValuePair<string,string>("Verbosity", "詳細程度"),
        new KeyValuePair<string,string>("Mode", "模式"),
        new KeyValuePair<string,string>("auto ($EDITOR)", "自動（$EDITOR）"),
        new KeyValuePair<string,string>("auto · default", "自動 · 預設"),
        new KeyValuePair<string,string>("default (current)", "預設（目前）"),
        new KeyValuePair<string,string>("native terminal (inline)", "原生終端機（行內）"),
        new KeyValuePair<string,string>("Speed of the running Light animation", "進度燈號動畫的速度。"),
        new KeyValuePair<string,string>("Speed of the running light animation", "進度燈號動畫的速度。"),
        new KeyValuePair<string,string>("Preferred editor for viewing artifacts", "檢視產物時使用的偏好編輯器。"),
        new KeyValuePair<string,string>("Full screen: flicker-free long chats (Shift/Option for native selection).", "全螢幕：長對話不閃爍（使用 Shift/Option 原生選取）。"),
        new KeyValuePair<string,string>("Native Terminal: preserves Terminal behavior, but may flicker or truncate.", "原生終端機：保留終端機原本行為，但可能閃爍或截斷。"),
        new KeyValuePair<string,string>("⚠ Terminal \"dumb\" does not support alt screen", "⚠「dumb」終端機不支援替代螢幕。"),
        new KeyValuePair<string,string>("Configure how you edit the prompt (default or vim)", "設定提示詞的編輯方式（預設或 Vim）"),
        new KeyValuePair<string,string>("Configure live voice calls and dictation (/voice).", "設定即時語音通話與聽寫（/voice）。"),
        new KeyValuePair<string,string>("What /voice alone starts. On dictation, the other Voice Mode settings are hidden; /voice live still starts a call.", "單獨執行 /voice 時啟動的模式。使用聽寫時，其餘語音模式設定會隱藏；仍可用 /voice live 啟動通話。"),
        new KeyValuePair<string,string>("How the /resume picker organizes conversations. Press ctrl+f in the picker to switch view for one session without changing this.", "設定 /resume 選擇器的對話排列方式。可在選擇器中按 Ctrl+F，為單一工作階段切換檢視而不變更此設定。"),
        new KeyValuePair<string,string>("Configure when follow-up messages are sent.", "設定後續訊息的傳送時機。"),
        new KeyValuePair<string,string>("Controls whether Terminal commands require your approval before running.", "控制終端機指令執行前是否需要你的核准。"),
        new KeyValuePair<string,string>("Use your AI credits for model calls once your plan's quota runs out", "方案配額用盡後，使用 AI 點數進行模型呼叫。"),
        new KeyValuePair<string,string>("Controls how much detail is shown for the agent's tool calls, commands, and thoughts.", "控制代理工具呼叫、指令與思考內容的詳細程度。"),
        new KeyValuePair<string,string>("Specifies Agent's behavior when asking for review on artifacts. 'always proceeds': Agent never asks (maximizes autonomy, risk of unsafe content). 'agent decides': Agent decides based on complexity. 'asks for review': Agent always asks for review.", "決定代理要求審查產物時的行為。「一律繼續」：代理不會詢問（自主性最高，但可能增加不安全內容風險）。「由代理決定」：依複雜程度判斷。「要求審查」：代理一律先徵求審查。"),
        new KeyValuePair<string,string>("When enabled, releasing a mouse text selection copies it to the system clipboard. Only active in alt-screen mode. When disabled, the artifact viewer uses native terminal selection instead. Selections inside the focused prompt stay highlighted for editing (Ctrl+C to copy, Ctrl+X to cut) without auto-copying on release.", "啟用時，放開滑鼠選取後會複製內容到系統剪貼簿。僅在替代螢幕模式中生效；停用時，產物檢視器改用原生終端機選取。提示框內的選取內容會保留反白供編輯（Ctrl+C 複製、Ctrl+X 剪下），放開滑鼠時不會自動複製。"),
        new KeyValuePair<string,string>("artifacts", "產物"),
        new KeyValuePair<string,string>("tifacts", "產物"),
        new KeyValuePair<string,string>("copying on release.", "複製。"),
        new KeyValuePair<string,string>("thoughts.", "思考內容的詳細程度。"),
        new KeyValuePair<string,string>("performance", "效能"),
        new KeyValuePair<string,string>("features", "功能"),
        new KeyValuePair<string,string>("event is on. Your choice lasts until the event ends.", "此選擇會維持至活動結束。"),
        new KeyValuePair<string,string>("switch view for one session without changing this.", "切換單一工作階段的檢視，且不會變更此設定。"),
        new KeyValuePair<string,string>("⚠ terminal \"dumb\" does not support alt screen", "⚠「dumb」終端機不支援替代螢幕。"),
        new KeyValuePair<string,string>("When toggled on, Antigravity CLI collects usage data to help Google enhance performance and features", "啟用時，Antigravity CLI 會收集使用資料，協助 Google 改善效能與功能。"),
        new KeyValuePair<string,string>("Bell + desktop notification on tool confirmation and agent completion", "工具確認與代理工作完成時，以提示音及桌面通知提醒。"),
        new KeyValuePair<string,string>("Allow agent to access files outside workspace directories", "允許代理存取工作區目錄以外的檔案。"),
        new KeyValuePair<string,string>("Show seasonal touches, such as a themed banner and spinner, while a seasonal event is on. Your choice lasts until the event ends.", "季節活動期間顯示主題橫幅與載入動畫等季節元素；此選擇會維持至活動結束。"),
        new KeyValuePair<string,string>("Show active subagents and background tasks below the input box", "在輸入框下方顯示作用中的子代理與背景工作。"),
        new KeyValuePair<string,string>("Show feedback survey", "顯示意見調查。"),
        new KeyValuePair<string,string>("Show helpful tips while the agent is generating", "代理產生回覆時顯示實用提示。"),
        new KeyValuePair<string,string>("Controls whether terminal commands require your approval before running.", "控制終端機指令執行前是否需要你的核准。"),
        new KeyValuePair<string,string>("Native terminal: preserves terminal behavior, but may flicker or truncate.", "原生終端機：保留終端機原本行為，但可能閃爍或截斷。"),
        new KeyValuePair<string,string>("Exited /config command", "已結束 /config 指令"),
        new KeyValuePair<string,string>("Warning:", "警告："),
        new KeyValuePair<string,string>("'auto' mode unavailable:", "「自動」模式無法使用："),
        new KeyValuePair<string,string>("sandboxing on Windows requires", "Windows 沙箱功能需要"),
        new KeyValuePair<string,string>("process security environments are not supported", "不支援處理程序安全性環境"),
        new KeyValuePair<string,string>("24H2 or later", "24H2 或更新版本"),
        new KeyValuePair<string,string>("with the August 2026 or later update", "並安裝 2026 年 8 月或更新版本"),
        new KeyValuePair<string,string>("process security", "處理程序安全性"),
        new KeyValuePair<string,string>("environments are not supported", "環境不受支援"),
        new KeyValuePair<string,string>("file edits", "檔案編輯"),
        new KeyValuePair<string,string>("prompt for commands", "執行指令前會先詢問"),
        new KeyValuePair<string,string>("The specified module could not be found.", "找不到指定的模組。"),
        new KeyValuePair<string,string>("'default': standard behavior.", "「預設」：標準行為。"),
        new KeyValuePair<string,string>("'accept-edits': auto-approve file edits, prompt for commands.", "「accept-edits」：自動核准檔案編輯，執行指令前仍會提示。"),
        new KeyValuePair<string,string>("for commands.", ""),
        new KeyValuePair<string,string>("'plan': research and plan without making changes", "「plan」：先研究並擬定計畫，不會變更檔案。"),
        new KeyValuePair<string,string>("proceeds': Agent never asks", "：「一律繼續」：代理不會詢問"),
        new KeyValuePair<string,string>("auto-approve", "自動核准"),
        new KeyValuePair<string,string>("auto-copying", "自動複製"),
        new KeyValuePair<string,string>("Exit and fix manually", "離開並手動修正"),
        new KeyValuePair<string,string>("Continue with defaults this session", "本工作階段使用預設值繼續"),
        new KeyValuePair<string,string>("Overwrite the file with defaults", "以預設值覆寫檔案"),
        new KeyValuePair<string,string>("Setup script must be valid UTF-8.", "設定指令碼必須是有效的 UTF-8。"),
        new KeyValuePair<string,string>("setup script must be at most 64 KiB", "設定指令碼大小不得超過 64 KiB"),
        new KeyValuePair<string,string>("Setup Script must be at most 64 KiB.", "設定指令碼大小不得超過 64 KiB。"),
        new KeyValuePair<string,string>("Clear Filter", "清除篩選"),
        new KeyValuePair<string,string>("Keep Editing", "繼續編輯"),
        new KeyValuePair<string,string>("Clear Search", "清除搜尋"),
        new KeyValuePair<string,string>("Editor Mode", "編輯器模式"),
        new KeyValuePair<string,string>("Editor Mode     Insert First", "編輯器模式      先進入插入模式"),
        new KeyValuePair<string,string>("Settings", "設定"),
        new KeyValuePair<string,string>("Voice Mode", "語音模式"),
        new KeyValuePair<string,string>("Voice", "語音"),
        new KeyValuePair<string,string>("Live Mode", "即時語音模式"),
        new KeyValuePair<string,string>("type to filter...", "輸入以篩選…"),
        new KeyValuePair<string,string>("Only applies when Editor Mode is set to Vim (no effect in Default mode). When on, Vim editing starts in Insert mode and a bare Enter submits.", "僅在編輯器模式設為 Vim 時適用（預設模式中無效）。啟用後，Vim 編輯會從插入模式開始，單按 Enter 即可送出。"),
        new KeyValuePair<string,string>("Color Scheme", "色彩方案"),
        new KeyValuePair<string,string>("Clear conversation and start a new one", "清除對話並開始新對話"),
        new KeyValuePair<string,string>("Search code in the workspace (usage: /codesearch <query>)", "搜尋工作區程式碼（用法：/codesearch <query>）"),
        new KeyValuePair<string,string>("Open settings panel", "開啟設定面板"),
        new KeyValuePair<string,string>("Visualize current context usage", "顯示目前上下文用量"),
        new KeyValuePair<string,string>("Copy the last planner response to the clipboard, the n-th with '/copy n', or the /btw answer with '/copy btw'", "複製最後一則規劃回覆；用 '/copy n' 複製第 n 則，或用 '/copy btw' 複製旁支回答"),
        new KeyValuePair<string,string>("Show remaining G1 credits and purchase link", "顯示剩餘 G1 點數與購買連結"),
        new KeyValuePair<string,string>("View uncommitted changes and per-turn diffs", "檢視未提交的變更與各回合差異"),
        new KeyValuePair<string,string>("Set the reasoning effort", "設定推理強度"),
        new KeyValuePair<string,string>("Exit the CLI", "離開 CLI"),
        new KeyValuePair<string,string>("Submit qualitative feedback to improve the agent", "提交意見回饋以協助改善代理"),
        new KeyValuePair<string,string>("Create a branch of the current conversation at this point, optionally specifying a project ID to fork into", "在此處為目前對話建立分支，也可指定要分叉到的專案 ID"),
        new KeyValuePair<string,string>("Show available commands and keybindings", "顯示可用指令與按鍵對應"),
        new KeyValuePair<string,string>("Manage hook configurations for tool events", "管理工具事件的 Hook 設定"),
        new KeyValuePair<string,string>("Version ", "版本 "),
        new KeyValuePair<string,string>("Workspace:", "工作區："),
        new KeyValuePair<string,string>("Project Config:", "專案設定："),
        new KeyValuePair<string,string>("Log File:", "記錄檔："),
        new KeyValuePair<string,string>("/keybindings to customize", "輸入 /keybindings 自訂"),
        new KeyValuePair<string,string>("Open slash commands", "開啟斜線指令"),
        new KeyValuePair<string,string>("Insert newline fallback", "插入換行（替代方式）"),
        new KeyValuePair<string,string>("Manage subagent", "管理子代理"),
        new KeyValuePair<string,string>("Send with opposite Queued Messages setting", "依相反的「佇列訊息」設定傳送"),
        new KeyValuePair<string,string>("Paste image/video", "貼上圖片／影片"),
        new KeyValuePair<string,string>("Go back / dismiss", "返回／關閉"),
        new KeyValuePair<string,string>("Go to bottom", "移至底部"),
        new KeyValuePair<string,string>("Open prompt in $EDITOR", "在 $EDITOR 中開啟提示"),
        new KeyValuePair<string,string>("Approve subagent fast", "快速核准子代理"),
        new KeyValuePair<string,string>("Clear CLI screen", "清除 CLI 畫面"),
        new KeyValuePair<string,string>("Toggle trajectory view", "切換軌跡檢視"),
        new KeyValuePair<string,string>("Review artifact", "檢視成品"),
        new KeyValuePair<string,string>("Yank (paste from kill ring)", "從剪貼環貼上"),
        new KeyValuePair<string,string>("[1-18 of 27 items]", "[第 1–18 項，共 27 項]"),
        new KeyValuePair<string,string>("Switch View", "切換檢視"),
        new KeyValuePair<string,string>("? for shortcuts", "? 查看快速鍵"),
        new KeyValuePair<string,string>("Auto is now the default agent mode", "自動模式現為預設代理模式"),
        new KeyValuePair<string,string>("Press Shift+Tab to switch agent modes, or change Agent Mode in /config.", "按 Shift+Tab 切換代理模式，或在 /config 變更代理模式。"),
        new KeyValuePair<string,string>("esc to dismiss", "按 Esc 關閉提示"),
        new KeyValuePair<string,string>("Esc to dismiss", "按 Esc 關閉提示"),
        new KeyValuePair<string,string>("Accessing workspace:", "正在存取工作區："),
        new KeyValuePair<string,string>("Antigravity CLI requires permission to read, edit, and execute files here.", "Antigravity CLI 需要取得此處的讀取、編輯與執行權限。"),
        new KeyValuePair<string,string>("↑/↓ Navigate · enter Confirm", "↑/↓ 導覽 · Enter 確認"),
        new KeyValuePair<string,string>("Do you trust the contents of this project?", "您信任此專案的內容嗎？"),
        new KeyValuePair<string,string>("Yes, I trust this folder", "是，我信任此資料夾"),
        new KeyValuePair<string,string>("No, exit", "否，離開"),
        new KeyValuePair<string,string>("Type / to see available commands", "輸入 / 查看可用指令"),
        new KeyValuePair<string,string>("Send message or confirm", "傳送訊息或確認"),
        new KeyValuePair<string,string>("Insert newline", "插入換行"),
        new KeyValuePair<string,string>("Undo", "復原"),
        new KeyValuePair<string,string>("Suspend CLI", "暫停 CLI"),
        new KeyValuePair<string,string>("Suspend CLI", "暫停 CLI"),
        new KeyValuePair<string,string>("Rename", "重新命名"),
        new KeyValuePair<string,string>("Delete", "刪除"),
        new KeyValuePair<string,string>("Start voice dictation", "開始語音聽寫"),
        new KeyValuePair<string,string>("Half page down", "向下半頁"),
        new KeyValuePair<string,string>("Cycle mode", "切換模式"),
        new KeyValuePair<string,string>("Half page up", "向上半頁"),
        new KeyValuePair<string,string>("Select and copy text", "選取並複製文字"),
        new KeyValuePair<string,string>("Set custom keybindings", "設定自訂按鍵對應"),
        new KeyValuePair<string,string>("Log out", "登出"),
        new KeyValuePair<string,string>("Manage MCP servers", "管理 MCP 伺服器"),
        new KeyValuePair<string,string>("Set a model, or run a single prompt on another model", "設定模型，或使用其他模型執行單次提示"),
        new KeyValuePair<string,string>("Open a file or view opened/edited files", "開啟檔案或檢視已開啟／編輯的檔案"),
        new KeyValuePair<string,string>("Manage tool permissions", "管理工具權限"),
        new KeyValuePair<string,string>("Create and edit projects", "建立與編輯專案"),
        new KeyValuePair<string,string>("Dictate a prompt using your microphone", "使用麥克風聽寫提示"),
        new KeyValuePair<string,string>("Rename the current conversation", "重新命名目前對話"),
        new KeyValuePair<string,string>("Browse and resume past conversations", "瀏覽並繼續過往對話"),
        new KeyValuePair<string,string>("Rewind conversation to a previous message", "將對話倒回先前訊息"),
        new KeyValuePair<string,string>("List available skills", "列出可用技能"),
        new KeyValuePair<string,string>("Toggle the statusline", "切換狀態列"),
        new KeyValuePair<string,string>("View background tasks", "檢視背景工作"),
        new KeyValuePair<string,string>("Toggle custom terminal window title", "切換自訂終端視窗標題"),
        new KeyValuePair<string,string>("View model quota usage", "檢視模型配額用量"),
        new KeyValuePair<string,string>("Invoke a browser agent for web tasks.", "呼叫瀏覽器代理處理網頁工作。"),
        new KeyValuePair<string,string>("Plan carefully before executing a task.", "執行前仔細規劃。"),
        new KeyValuePair<string,string>("Interview me to align on a plan.", "訪談我以對齊計畫。"),
        new KeyValuePair<string,string>("Manage, discover, install, uninstall, enable, and disable plugins", "管理、探索、安裝、解除安裝、啟用與停用外掛"),
        new KeyValuePair<string,string>("Turn on remote control for this session (off to disable)%s", "啟用此工作階段的遠端控制（輸入 off 關閉）%s"),
        new KeyValuePair<string,string>("Toggle streaming the model's full thinking in the transcript", "切換是否在逐字稿中串流顯示模型完整思考過程"),
        new KeyValuePair<string,string>("Dictate a prompt or talk with the agent by voice", "使用語音聽寫提示或與代理對話"),
        new KeyValuePair<string,string>("Run until the specified goal is completely finished.", "持續執行，直到指定目標完成。"),
        new KeyValuePair<string,string>("Compact the conversation now (summarize history to free up the context window).", "立即壓縮對話（摘要歷史內容以釋放上下文視窗）。"),
        new KeyValuePair<string,string>("Run an instruction on a recurring schedule or as a one-time timer.", "依週期排程或單次計時器執行指令。"),
        new KeyValuePair<string,string>("Reflect on recent successes or corrections to capture reusable skills or rules.", "回顧近期成功經驗或修正，整理成可重用的技能或規則。"),
        new KeyValuePair<string,string>("Comprehensive guide and reference for the Antigravity Customization System.", "Antigravity 自訂系統完整指南與參考資料。"),
        new KeyValuePair<string,string>("Provides a comprehensive guide, quick reference, and sitemap for Google Antigravity (AGY), including the Antigravity CLI (agy), Antigravity 2.0, Antigravity IDE, Python SDK, slash commands, keybindings, and customizations (skills, rules, MCP, sidecars). Activate this skill when the user asks questions about how to use, configure, or customize Antigravity, AGY, the agy CLI, the Antigravity IDE, or Antigravity 2.0.", "提供 Google Antigravity（AGY）完整指南、快速參考與網站地圖，涵蓋 CLI、Antigravity 2.0、IDE、Python SDK、斜線指令、快速鍵及自訂功能（技能、規則、MCP、sidecar）。使用者詢問相關使用、設定或自訂方式時啟用此技能。"),
        new KeyValuePair<string,string>("How to write and run a dynamic workflow script with the `run_workflow` tool:", "如何使用 `run_workflow` 工具撰寫並執行動態工作流程指令碼："),
        new KeyValuePair<string,string>("(Preview & Quota Heavy) Run a swarm: several agents working in parallel on", "（預覽／配額消耗較高）執行 Swarm 多代理並行工作…"),
        new KeyValuePair<string,string>(" (←/→ or tab to cycle)", "（←/→ 或按 Tab 切換）"),
        new KeyValuePair<string,string>("↑/↓ Navigate · enter Select · tab Complete", "↑/↓ 導覽 · Enter 選取 · Tab 自動完成"),
        new KeyValuePair<string,string>("enter Select", "Enter 選取"),
        new KeyValuePair<string,string>("tab Complete", "Tab 自動完成"),
        new KeyValuePair<string,string>("esc to cancel", "Esc 取消"),
        new KeyValuePair<string,string>("Keyboard: ", "鍵盤："),
        new KeyValuePair<string,string>(" · ", " · "),
        new KeyValuePair<string,string>("and executes commands", "並執行指令"),
        new KeyValuePair<string,string>("Go to top", "移至頂端"),
        new KeyValuePair<string,string>("Exit", "離開"),
        new KeyValuePair<string,string>("Redo", "重做"),
        new KeyValuePair<string,string>("Navigate", "導覽"),
        new KeyValuePair<string,string>("Close", "關閉"),
    };

    // The CLI truncates command descriptions to the current terminal width before
    // they reach ConPTY. Translate these visible row prefixes as a fallback when
    // the complete source string is no longer present in the output stream.
    static readonly KeyValuePair<string,string>[] TruncatedRowMaps = new [] {
        new KeyValuePair<string,string>("Speed of the running light animation", "進度燈號動畫的速度。"),
        new KeyValuePair<string,string>("Preferred editor for viewing artifacts", "檢視產物時使用的偏好編輯器。"),
        new KeyValuePair<string,string>("Specifies Agent's behavior when asking for review on 產物.", "設定代理審查產物時的行為。"),
        new KeyValuePair<string,string>("Specifies Agent's behavior when asking for review on artifacts.", "設定代理審查產物時的行為。"),
        new KeyValuePair<string,string>("'always proceeds': Agent never asks", "「一律繼續」：代理不會詢問"),
        new KeyValuePair<string,string>("(maximizes autonomy, risk of unsafe content).", "（自主性最高，但風險較高）。"),
        new KeyValuePair<string,string>("'agent decides': Agent decides based on complexity.", "「由代理決定」：依複雜程度判斷。"),
        new KeyValuePair<string,string>("'asks for review': Agent always", "「要求審查」：代理一律先徵求審查"),
        new KeyValuePair<string,string>("always 要求審查.", "一律先徵求審查。"),
        new KeyValuePair<string,string>("Controls whether terminal commands require your approval", "控制終端機指令執行前是否需要你的核准。"),
        new KeyValuePair<string,string>("Controls how much detail is shown for the agent's tool calls, commands", "控制代理工具呼叫、指令與"),
        new KeyValuePair<string,string>("Show active subagents", "在輸入框下方顯示作用中的子代理與背景工作。"),
        new KeyValuePair<string,string>("Show feedback survey", "顯示意見調查。"),
        new KeyValuePair<string,string>("Show helpful tips while the agent is generating", "代理產生回覆時顯示實用提示。"),
        new KeyValuePair<string,string>("Show seasonal touches, such as a themed banner", "季節活動期間顯示主題橫幅與載入動畫等季節元素。"),
        new KeyValuePair<string,string>("Native terminal: preserves terminal behavior", "原生終端機：保留終端機原本行為，但可能閃爍或截斷。"),
        new KeyValuePair<string,string>("Bell + desktop notification on tool confirmation", "工具確認與代理工作完成時，以提示音及桌面通知提醒。"),
        new KeyValuePair<string,string>("Allow agent to access files outside workspace", "允許代理存取工作區目錄以外的檔案。"),
        new KeyValuePair<string,string>("When toggled on, Antigravity CLI collects usage data", "啟用時，Antigravity CLI 會收集使用資料，協助 Google 改善"),
        new KeyValuePair<string,string>("switch view for one session without changing this.", "切換單一工作階段的檢視，且不會變更此設定。"),
        new KeyValuePair<string,string>("Ask a side question without interrupting", "在不中斷目前工作的情況下提出旁支問題"),
        new KeyValuePair<string,string>("Press ctrl+f in the picker to switch view", "在選擇器中按 Ctrl+F 切換檢視…"),
        new KeyValuePair<string,string>("When enabled, releasing a mouse text selection copies it to the system", "啟用時，放開滑鼠選取會複製到剪貼簿；停用時採用終端機原生選取；提示框內可用 Ctrl+C／Ctrl+X 編輯。"),
        new KeyValuePair<string,string>("clipboard. Only active in alt-screen mode.", "剪貼簿。僅在替代螢幕模式下生效…"),
        new KeyValuePair<string,string>("When disabled, the artifact viewer", "停用時，產物檢視器…"),
        new KeyValuePair<string,string>("uses native terminal selection instead.", "改用原生終端機選取。"),
        new KeyValuePair<string,string>("Selections inside the focused prompt", "提示框內的選取內容…"),
        new KeyValuePair<string,string>("stay highlighted for editing", "編輯時會保留反白…"),
        new KeyValuePair<string,string>("without auto-copying on release.", "放開時不會自動複製。"),
        new KeyValuePair<string,string>("'accept-edits': auto-approve", "「accept-edits」：自動核准檔案編輯，執行指令前會先詢問。"),
        new KeyValuePair<string,string>("'accept-edits': 自動核准 檔案編輯, prompt", "「accept-edits」：自動核准檔案編輯，執行指令前會先詢問。"),
        new KeyValuePair<string,string>("'plan': research and plan", "「plan」：先研究並擬定計畫，不會變更檔案。"),
        new KeyValuePair<string,string>("Talk with the agent by voice", "以語音與代理交談或聽寫提示…"),
        new KeyValuePair<string,string>("How the /resume picker organizes conversations.", "設定 /resume 選擇器的對話排列；按 Ctrl+F 可切換單一工作階段檢視。"),
        new KeyValuePair<string,string>("Search code in the workspace", "搜尋工作區程式碼（用法：/codesearch <query>）"),
        new KeyValuePair<string,string>("Copy the last planner response to the clip", "複製最後一則規劃回覆到剪貼簿…"),
        new KeyValuePair<string,string>("Submit qualitative feedback to improve the", "提交意見回饋以協助改善代理"),
        new KeyValuePair<string,string>("Create a branch of the current conversatio", "從目前對話建立分支…"),
        new KeyValuePair<string,string>("Set a model, or run a single prompt on ano", "設定模型，或使用其他模型執行單次提示…"),
        new KeyValuePair<string,string>("Manage, discover, install, uninstall", "管理、探索、安裝、解除安裝及啟用外掛…"),
        new KeyValuePair<string,string>("Turn on remote control for this session", "啟用此工作階段的遠端控制…"),
        new KeyValuePair<string,string>("Toggle streaming the model's full thinking", "切換模型完整思考過程的串流顯示…"),
        new KeyValuePair<string,string>("Dictate a prompt or talk with the agent", "聽寫提示或與代理語音交談…"),
        new KeyValuePair<string,string>("Run until the specified goal is completely", "持續執行，直到指定目標完成…"),
        new KeyValuePair<string,string>("Compact the conversation now", "立即壓縮對話以釋放上下文…"),
        new KeyValuePair<string,string>("Run an instruction on a recurring schedule", "依週期排程或單次計時器執行指令…"),
        new KeyValuePair<string,string>("Reflect on recent successes or corrections", "回顧近期成功經驗或修正，整理成可重用技能／規則…"),
        new KeyValuePair<string,string>("Comprehensive guide and reference for the", "Antigravity CLI 完整指南與參考資料…"),
        new KeyValuePair<string,string>("Provides a comprehensive guide, quick refe", "提供 Antigravity 完整指南、快速參考與網站地圖…"),
        new KeyValuePair<string,string>("How to write and run a dynamic workflow", "使用 run_workflow 撰寫與執行動態工作流程…"),
        new KeyValuePair<string,string>("(Preview & Quota Heavy) Run a swarm", "（預覽／配額消耗較高）執行 Swarm 多代理工作…"),
    };

    static readonly Dictionary<string,string> LabelMaps = new Dictionary<string,string>(StringComparer.Ordinal) {
        { "general", "一般" }, { "commands", "指令" }, { "shortcuts", "快速鍵" },
        { "Navigate", "導覽" }, { "Undo", "復原" }, { "Redo", "重做" },
        { "Exit", "結束" }, { "Go to top", "移至頂端" }, { "Close", "關閉" },
        { "Keyboard:", "鍵盤：" }, { "Confirm", "確認" },
        { "terminal", "終端機" }, { "light", "淺色" }, { "dark", "深色" },
        { "Settings", "設定" }, { "Voice", "語音" },
        { "Auto", "自動" }, { "Default", "預設" },
        { "Insert First", "先進入插入模式" },
        { "Voice Mode", "語音模式" }, { "Dictation", "聽寫" },
        { "Volume", "音量" }, { "Full Duplex", "全雙工" }, { "Playback Speed", "播放速度" },
        { "Transcript", "逐字稿" },
        { "Live", "即時語音" }, { "speaking", "正在說話" },
        { "listening", "正在聆聽" }, { "thinking", "思考中" },
        { "mute", "靜音" }, { "hang up", "結束通話" },
        { "Adaptive", "自動適應" }, { "Terminal", "終端機" },
        { "Light", "淺色" }, { "Dark", "深色" },
        { "Solarized Light", "Solarized 淺色" }, { "Solarized Dark", "Solarized 深色" },
        { "Colorblind-friendly Light", "色盲友善淺色" }, { "Colorblind-friendly Dark", "色盲友善深色" },
    };

    sealed class VtTranslator
    {
        readonly Stream output;
        readonly StringBuilder text = new StringBuilder();
        readonly StringBuilder escape = new StringBuilder();
        bool inEscape = false;
        bool osc = false;
        bool oscEsc = false;
        readonly byte[] byteBuffer = new byte[16384];
        readonly char[] charBuffer = new char[16384];
        readonly Decoder decoder = new UTF8Encoding(false, false).GetDecoder();

        public VtTranslator(Stream outputStream) { output=outputStream; }

        void WriteText()
        {
            if (text.Length == 0) return;
            string value = text.ToString();
            foreach (var pair in Maps.OrderByDescending(x => x.Key.Length))
                value = value.Replace(pair.Key, pair.Value);
            foreach (var pair in TruncatedRowMaps)
                value = Regex.Replace(value, Regex.Escape(pair.Key) + @"[^\r\n]*", pair.Value);
            value = Regex.Replace(value, @"([↑↓])\s+(\d+) more\b", "$1 另有 $2 項");
            value = Regex.Replace(value, @"\b(\d+) more\b", "$1 項");
            value = Regex.Replace(value, @"\bSelect\b", "選取");
            value = Regex.Replace(value, @"\bComplete\b", "自動完成");
            value = Regex.Replace(value, @"\benter\b", "Enter");
            value = Regex.Replace(value, @"\btab\b", "Tab");
            value = Regex.Replace(value, @"\besc\b", "Esc");
            value = Regex.Replace(value, @"\bto cancel\b", "取消");
            value = Regex.Replace(value, @"\bSave\b", "儲存");
            value = Regex.Replace(value, @"\bCancel\b", "取消");
            value = Regex.Replace(value, @"\bChange\b", "變更");
            value = Regex.Replace(value, @"\bBack\b", "返回");
            value = Regex.Replace(value, @"\bOpen\b", "開啟");
            value = Regex.Replace(value, @"\bdefault\b", "預設");
            value = Regex.Replace(value, @"\bauto\b(?!-)", "自動");
            value = Regex.Replace(value, @"\bmedium\b", "中等");
            value = Regex.Replace(value, @"\bnone\b", "無");
            value = Regex.Replace(value, @"\basks for review\b", "要求審查");
            value = Regex.Replace(value, @"\balways proceeds\b", "一律繼續");
            value = Regex.Replace(value, @"\balways\b", "一律");
            value = Regex.Replace(value, @"一律[ \t]+要求審查", "一律要求審查");
            value = Regex.Replace(value, @"\bagent decides\b", "由代理決定");
            value = Regex.Replace(value, @"\bQueue\b", "佇列");
            value = Regex.Replace(value, @"\brequest-review\b", "要求審查");
            value = Regex.Replace(value, @"\b(native|inline)\b", m => m.Value == "native" ? "原生" : "行內");
            value = Regex.Replace(value, @"\bvim\b", "Vim");
            value = Regex.Replace(value, @"\bterminal's\b", "終端機的");
            value = Regex.Replace(value, @"\bterminal\b", "終端機");
            value = Regex.Replace(value, @"\blight\b", "淺色");
            value = Regex.Replace(value, @"\bdark\b", "深色");
            value = Regex.Replace(value, @"(?m)([ \t]{2,})on\b(?=\s*$)", "$1開啟");
            value = Regex.Replace(value, @"(?m)([ \t]{2,})off\b(?=\s*$)", "$1關閉");
            value = Regex.Replace(value, @"(?m)([ \t]+)(terminal|light|dark)([ \t]*)$", m => m.Groups[1].Value + (m.Groups[2].Value == "terminal" ? "終端機" : m.Groups[2].Value == "light" ? "淺色" : "深色") + m.Groups[3].Value);
            value = Regex.Replace(value, @"(?m)^(?<indent>[ \t]*>?[ \t]*)(?<label>terminal|light|dark)(?<padding>[ \t]*)$", m => m.Groups["indent"].Value + (m.Groups["label"].Value == "terminal" ? "終端機" : m.Groups["label"].Value == "light" ? "淺色" : "深色") + m.Groups["padding"].Value);
            value = Regex.Replace(value, @"\band\b", "並");
            value = Regex.Replace(value, @"效能\s+並\s+功能", "效能與功能。");
            value = Regex.Replace(value, @"\[(\d+)-(\d+) of (\d+) items\]", "[第 $1–$2 項，共 $3 項]");
            string trimmed = value.Trim();
            string translatedLabel;
            if (LabelMaps.TryGetValue(trimmed, out translatedLabel))
                value = value.Substring(0, value.Length - value.TrimStart().Length) + translatedLabel + value.Substring(value.TrimEnd().Length);
            else if (Regex.IsMatch(trimmed, "^(general|commands|shortcuts)(\\s+(general|commands|shortcuts))*$"))
                value = Regex.Replace(value, "\\b(general|commands|shortcuts)\\b", m => LabelMaps[m.Value]);
            byte[] bytes = Encoding.UTF8.GetBytes(value);
            output.Write(bytes, 0, bytes.Length);
            text.Clear();
        }
        void WriteChars(char[] chars, int count)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(chars, 0, count);
            output.Write(bytes, 0, bytes.Length);
        }
        void WriteEscape()
        {
            if (escape.Length == 0) return;
            byte[] bytes = Encoding.UTF8.GetBytes(escape.ToString());
            output.Write(bytes, 0, bytes.Length);
            escape.Clear(); inEscape=false; osc=false; oscEsc=false;
        }
        bool EscapeDone(char c)
        {
            if (escape.Length == 2)
            {
                if (c == '[') return false;
                if (c == ']') { osc=true; return false; }
                return true;
            }
            if (osc)
            {
                if (c == '\a') return true;
                if (oscEsc && c == '\\') return true;
                oscEsc = (c == '\x1b');
                return false;
            }
            if (escape.Length > 1 && escape[1] == '[') return c >= 0x40 && c <= 0x7e;
            if (escape.Length > 1 && escape[1] == 'P') return c == '\x1b';
            return true;
        }
        public void Process(char[] chars, int count)
        {
            for (int i=0; i<count; i++)
            {
                char c=chars[i];
                if (inEscape)
                {
                    escape.Append(c);
                    if (EscapeDone(c)) WriteEscape();
                    continue;
                }
                if (c == '\x1b')
                {
                    WriteText(); inEscape=true; escape.Append(c); continue;
                }
                if (c < 0x20 || c == 0x7f)
                {
                    WriteText(); WriteChars(chars, i, 1); continue;
                }
                text.Append(c);
                if (text.Length >= 65536) WriteText();
            }
            output.Flush();
        }
        void WriteChars(char[] chars, int start, int count)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(chars, start, count);
            output.Write(bytes, 0, bytes.Length);
        }
        public void Pump(Stream input)
        {
            int read;
            while ((read=input.Read(byteBuffer,0,byteBuffer.Length)) > 0)
            {
                int chars=decoder.GetChars(byteBuffer,0,read,charBuffer,0,false);
                Process(charBuffer, chars);
            }
            int finalChars=decoder.GetChars(new byte[0],0,0,charBuffer,0,true);
            Process(charBuffer, finalChars);
            WriteText(); WriteEscape(); output.Flush();
        }
    }

    public static int Run(string exe, string[] args)
    {
        if (!File.Exists(exe)) throw new FileNotFoundException("agy.exe not found", exe);
        IntPtr inputConsole=GetStdHandle(STD_INPUT_HANDLE), outputConsole=GetStdHandle(STD_OUTPUT_HANDLE);
        uint oldIn=0,oldOut=0,oldCP=GetConsoleCP(),oldOutCP=GetConsoleOutputCP();
        bool haveIn=GetConsoleMode(inputConsole,out oldIn), haveOut=GetConsoleMode(outputConsole,out oldOut);
        if (haveIn) SetConsoleMode(inputConsole, (oldIn & ~(ENABLE_LINE_INPUT|ENABLE_ECHO_INPUT)) | ENABLE_VIRTUAL_TERMINAL_INPUT);
        if (haveOut) SetConsoleMode(outputConsole, oldOut | ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING);
        SetConsoleCP(65001); SetConsoleOutputCP(65001);

        SafeFileHandle inputRead=null,inputWrite=null,outputRead=null,outputWrite=null;
        IntPtr hpc=IntPtr.Zero, attrList=IntPtr.Zero;
        PROCESS_INFORMATION pi=new PROCESS_INFORMATION();
        FileStream inputPipe=null,outputPipe=null;
        Thread readThread=null,inputThread=null,resizeThread=null;
        int keepResizing=1;
        try
        {
            if (!CreatePipe(out inputRead,out inputWrite,IntPtr.Zero,0)) throw Win32Error("Create input pipe");
            if (!CreatePipe(out outputRead,out outputWrite,IntPtr.Zero,0)) throw Win32Error("Create output pipe");
            short width=120,height=32;
            try { width=(short)Math.Max(40,Console.WindowWidth); height=(short)Math.Max(12,Console.WindowHeight); } catch {}
            int hr=CreatePseudoConsole(new COORD(width,height),inputRead,outputWrite,0,out hpc);
            if (hr != 0) throw new System.ComponentModel.Win32Exception(hr,"CreatePseudoConsole failed (HRESULT)");

            IntPtr attrSize=IntPtr.Zero;
            InitializeProcThreadAttributeList(IntPtr.Zero,1,0,ref attrSize);
            attrList=Marshal.AllocHGlobal(attrSize);
            if (!InitializeProcThreadAttributeList(attrList,1,0,ref attrSize)) throw Win32Error("Initialize attribute list");
            if (!UpdateProcThreadAttribute(attrList,0,new IntPtr(PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE),hpc,new IntPtr(IntPtr.Size),IntPtr.Zero,IntPtr.Zero)) throw Win32Error("Set pseudoconsole attribute");

            var startup=new STARTUPINFOEX();
            startup.StartupInfo.cb=Marshal.SizeOf(typeof(STARTUPINFOEX));
            startup.lpAttributeList=attrList;
            string command=Quote(exe)+String.Concat(args.Select(Quote).Select(x=>" "+x));
            var mutableCommand=new StringBuilder(command);
            if (!CreateProcessW(exe,mutableCommand,IntPtr.Zero,IntPtr.Zero,false,EXTENDED_STARTUPINFO_PRESENT,IntPtr.Zero,Directory.GetCurrentDirectory(),ref startup,out pi)) throw Win32Error("Create agy process");

            CloseHandle(pi.hThread); pi.hThread=IntPtr.Zero;
            // Free the two ends owned by the pseudoconsole after CreateProcess, as required by the ConPTY lifecycle.
            inputRead.Dispose(); inputRead=null; outputWrite.Dispose(); outputWrite=null;
            DeleteProcThreadAttributeList(attrList); Marshal.FreeHGlobal(attrList); attrList=IntPtr.Zero;

            inputPipe=new FileStream(inputWrite,FileAccess.Write,4096,false);
            outputPipe=new FileStream(outputRead,FileAccess.Read,4096,false);
            Stream hostIn=Console.OpenStandardInput();
            Stream hostOut=Console.OpenStandardOutput();
            var translator=new VtTranslator(hostOut);
            readThread=new Thread(()=>{ try { translator.Pump(outputPipe); } catch (Exception e) { Console.Error.WriteLine("PTY output pump failed: " + e); } }) { IsBackground=true, Name="agy-pty-output" };
            inputThread=new Thread(()=>{
                byte[] buffer=new byte[4096];
                try { int n; while ((n=hostIn.Read(buffer,0,buffer.Length))>0) { inputPipe.Write(buffer,0,n); inputPipe.Flush(); } } catch {}
            }) { IsBackground=true, Name="agy-pty-input" };
            IntPtr resizeConsole=hpc;
            short lastWidth=width,lastHeight=height;
            resizeThread=new Thread(()=>{
                while (Interlocked.CompareExchange(ref keepResizing,1,1)==1)
                {
                    Thread.Sleep(250);
                    try {
                        short currentWidth=(short)Math.Max(40,Math.Min(300,Console.WindowWidth));
                        short currentHeight=(short)Math.Max(12,Math.Min(120,Console.WindowHeight));
                        if (currentWidth!=lastWidth || currentHeight!=lastHeight) {
                            if (ResizePseudoConsole(resizeConsole,new COORD(currentWidth,currentHeight))==0) {
                                lastWidth=currentWidth; lastHeight=currentHeight;
                            }
                        }
                    } catch {}
                }
            }) { IsBackground=true, Name="agy-pty-resize" };
            readThread.Start(); inputThread.Start(); resizeThread.Start();
            WaitForSingleObject(pi.hProcess,WAIT_INFINITE);
            uint exitCode=0; GetExitCodeProcess(pi.hProcess,out exitCode);
            Interlocked.Exchange(ref keepResizing,0);
            if (resizeThread != null) resizeThread.Join(1000);
            ClosePseudoConsole(hpc); hpc=IntPtr.Zero;
            inputPipe.Dispose(); inputPipe=null;
            if (readThread != null) readThread.Join();
            outputPipe.Dispose(); outputPipe=null;
            return unchecked((int)exitCode);
        }
        finally
        {
            Interlocked.Exchange(ref keepResizing,0);
            if (resizeThread!=null) resizeThread.Join(1000);
            if (hpc!=IntPtr.Zero) ClosePseudoConsole(hpc);
            if (attrList!=IntPtr.Zero) { DeleteProcThreadAttributeList(attrList); Marshal.FreeHGlobal(attrList); }
            if (pi.hThread!=IntPtr.Zero) CloseHandle(pi.hThread);
            if (pi.hProcess!=IntPtr.Zero) CloseHandle(pi.hProcess);
            if (inputPipe!=null) inputPipe.Dispose();
            if (outputPipe!=null) outputPipe.Dispose();
            if (inputRead!=null) inputRead.Dispose();
            if (inputWrite!=null) inputWrite.Dispose();
            if (outputRead!=null) outputRead.Dispose();
            if (outputWrite!=null) outputWrite.Dispose();
            if (haveIn) SetConsoleMode(inputConsole,oldIn);
            if (haveOut) SetConsoleMode(outputConsole,oldOut);
            if (oldCP!=0) SetConsoleCP(oldCP);
            if (oldOutCP!=0) SetConsoleOutputCP(oldOutCP);
        }
    }
}
'@

if ([string]::IsNullOrWhiteSpace($AgyExe)) {
    if ($env:AGY_EXE) {
        $AgyExe = $env:AGY_EXE
    } else {
        $agyCommand = Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($agyCommand) { $AgyExe = $agyCommand.Source }
        else { $AgyExe = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe' }
    }
}
if (-not (Test-Path -LiteralPath $AgyExe -PathType Leaf)) {
    Write-Error "找不到 agy.exe：$AgyExe。請安裝 Antigravity CLI，或設定 AGY_EXE。"
    exit 2
}
if ($null -eq ('AgyPtyProxy' -as [type])) { Add-Type -TypeDefinition $source -Language CSharp }
$conPtyError = [AgyPtyProxy]::ProbeConPty()
if ($conPtyError) {
    [Console]::Error.WriteLine("此環境無法建立 Windows ConPTY：$conPtyError。請改用途徑 A（官方設定增補包）。")
    exit 3
}
try {
    exit [AgyPtyProxy]::Run($AgyExe, $AgyArgument)
} catch {
    [Console]::Error.WriteLine("外部啟動器執行失敗：$($_.Exception.Message)")
    exit 3
}
