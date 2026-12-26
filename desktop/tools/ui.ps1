param(
  [Parameter(Mandatory = $true)]
  [ValidateSet("focus", "click", "type", "shot", "log", "rect", "key", "paste", "v", "copyfile", "rawclick")]
  [string]$Action,
  [int]$X = 0,
  [int]$Y = 0,
  [string]$Text = "",
  [string]$Key = "enter",
  [string]$Out = "",
  [int]$Wait = 300
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
if (-not ("UiWin" -as [type])) {
  Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class UiWin {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr p);
  public struct RECT { public int Left, Top, Right, Bottom; }
  public static readonly IntPtr TOPMOST = new IntPtr(-1);
  public static readonly IntPtr NOTOPMOST = new IntPtr(-2);
  public static IntPtr FindRender(IntPtr parent) {
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(parent, delegate(IntPtr h, IntPtr p) {
      StringBuilder sb = new StringBuilder(256);
      GetClassName(h, sb, 256);
      if (sb.ToString().StartsWith("Chrome_RenderWidgetHostHWND")) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static void TypeText(IntPtr host, string s) {
    foreach (char c in s) { PostMessage(host, 0x0102, (IntPtr)c, (IntPtr)1); System.Threading.Thread.Sleep(25); }
  }
  public static void Key(byte vk) {
    keybd_event(vk, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(60);
    keybd_event(vk, 0, 2, IntPtr.Zero);
  }
  public static void Combo(byte mod, byte key) {
    keybd_event(mod, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(50);
    keybd_event(key, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(60);
    keybd_event(key, 0, 2, IntPtr.Zero);
    System.Threading.Thread.Sleep(50);
    keybd_event(mod, 0, 2, IntPtr.Zero);
  }
  public static void Click(int sx, int sy) {
    SetCursorPos(sx, sy);
    System.Threading.Thread.Sleep(250);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
}
'@
}

$proc = Get-Process LanSend -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $proc) { $proc = Get-Process linsend -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1 }
if (-not $proc) { Write-Output "PROC_NOT_RUNNING"; exit 1 }
$h = $proc.MainWindowHandle
$r = New-Object UiWin+RECT
[UiWin]::GetWindowRect($h, [ref]$r) | Out-Null

function Focus-Window {
  [UiWin]::ShowWindow($h, 9) | Out-Null
  Start-Sleep -Milliseconds 200
  try { (New-Object -ComObject WScript.Shell).AppActivate($proc.Id) | Out-Null } catch {}
  Start-Sleep -Milliseconds 300
  [UiWin]::BringWindowToTop($h) | Out-Null
  [UiWin]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 200
  $fgPid = 0
  [UiWin]::GetWindowThreadProcessId([UiWin]::GetForegroundWindow(), [ref]$fgPid) | Out-Null
  if ($fgPid -ne $proc.Id) {
    # 前台锁：最小化再还原通常能抢到焦点
    [UiWin]::ShowWindow($h, 6) | Out-Null
    Start-Sleep -Milliseconds 350
    [UiWin]::ShowWindow($h, 9) | Out-Null
    Start-Sleep -Milliseconds 350
    [UiWin]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 250
    [UiWin]::GetWindowThreadProcessId([UiWin]::GetForegroundWindow(), [ref]$fgPid) | Out-Null
  }
  if ($fgPid -ne $proc.Id) { Write-Output "FOCUS_FAILED fg=$fgPid want=$($proc.Id)"; exit 2 }
}

switch ($Action) {
  "rect" {
    $fgPid = 0
    [UiWin]::GetWindowThreadProcessId([UiWin]::GetForegroundWindow(), [ref]$fgPid) | Out-Null
    Write-Output "pid=$($proc.Id) foreground=$fgPid rect=$($r.Left),$($r.Top) size=$($r.Right-$r.Left)x$($r.Bottom-$r.Top)"
  }
  "focus" { Focus-Window; Write-Output "focused" }
  "rawclick" {
    # 不检查前台：直接点窗口坐标（点击本身就会把窗口激活）
    [UiWin]::Click(($r.Left + $X), ($r.Top + $Y))
    Start-Sleep -Milliseconds $Wait
    $fgPid = 0
    [UiWin]::GetWindowThreadProcessId([UiWin]::GetForegroundWindow(), [ref]$fgPid) | Out-Null
    Write-Output "rawclicked $X,$Y foreground=$fgPid"
  }
  "click" {
    Focus-Window
    [UiWin]::Click(($r.Left + $X), ($r.Top + $Y))
    Start-Sleep -Milliseconds $Wait
    Write-Output "clicked $X,$Y"
  }
  "type" {
    Focus-Window
    $rh = [UiWin]::FindRender($h)
    if ($rh -eq [IntPtr]::Zero) { Write-Output "NO_RENDER_HOST"; exit 3 }
    [UiWin]::TypeText($rh, $Text)
    Start-Sleep -Milliseconds 400
    Write-Output "typed [$Text]"
  }
  "key" {
    Focus-Window
    $map = @{ enter = 0x0D; esc = 0x1B; tab = 0x09; space = 0x20; back = 0x08 }
    $vk = $map[$Key]
    if (-not $vk) { Write-Output "KEY_UNKNOWN $Key"; exit 4 }
    [UiWin]::Key([byte]$vk)
    Start-Sleep -Milliseconds 300
    Write-Output "key $Key"
  }
  "paste" {
    Focus-Window
    Set-Clipboard -Value $Text
    Start-Sleep -Milliseconds 250
    [UiWin]::Combo(0x11, 0x56)   # Ctrl+V
    Start-Sleep -Milliseconds 500
    Write-Output "pasted [$Text]"
  }
  "copyfile" {
    # 把真实文件以 CF_HDROP 形式放进剪贴板（模拟在资源管理器 Ctrl+C）
    # PS7 的 Set-Clipboard 没有 -Path，改走 STA 线程的 WinForms 剪贴板
    $tmpScript = Join-Path $env:TEMP "linsend_setdrop.ps1"
    $body = @'
Add-Type -AssemblyName System.Windows.Forms
$c = [System.Collections.Specialized.StringCollection]::new()
$c.Add("__P__")
[System.Windows.Forms.Clipboard]::SetFileDropList($c)
"files=" + [System.Windows.Forms.Clipboard]::GetFileDropList().Count
'@
    [System.IO.File]::WriteAllText($tmpScript, $body.Replace("__P__", $Text), (New-Object System.Text.UTF8Encoding($false)))
    $res = & pwsh -STA -NoProfile -File $tmpScript
    Write-Output "clipboard-files $res [$Text]"
  }
  "v" {
    # 只发 Ctrl+V，不覆盖剪贴板内容
    Focus-Window
    [UiWin]::Combo(0x11, 0x56)
    Start-Sleep -Milliseconds 900
    Write-Output "sent ctrl+v"
  }
  "shot" {
    # 截图时临时置顶，避免被其它窗口遮挡（不改尺寸，避免 webview 错位）
    [UiWin]::SetWindowPos($h, [UiWin]::TOPMOST, $r.Left, $r.Top, ($r.Right - $r.Left), ($r.Bottom - $r.Top), 0x0040) | Out-Null
    Start-Sleep -Milliseconds 260
    $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
    $bmp = New-Object System.Drawing.Bitmap $w, $ht
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, $bmp.Size)
    $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    [UiWin]::SetWindowPos($h, [UiWin]::NOTOPMOST, $r.Left, $r.Top, $w, $ht, 0x0040) | Out-Null
    Write-Output "saved $Out"
  }
  "log" {
    Get-Content "$env:TEMP\linsend-debug.log" -ErrorAction SilentlyContinue | Select-Object -Last $Y
  }
}
