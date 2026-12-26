# 把邻传窗口可靠地切到前台（Windows 会阻止后台进程抢焦点，这里用 AttachThreadInput 绕过）
param([int]$ProcId = 0)

$sig = @'
using System;
using System.Runtime.InteropServices;
public class Foc2 {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
}
'@
Add-Type -TypeDefinition $sig -ErrorAction SilentlyContinue

if (-not $ProcId) {
  $ProcId = (Get-Process linsend | Select-Object -First 1).Id
}
$h = (Get-Process -Id $ProcId).MainWindowHandle
$fg = [Foc2]::GetForegroundWindow()
$pid1 = 0
$t1 = [Foc2]::GetWindowThreadProcessId($fg, [ref]$pid1)
$t0 = [Foc2]::GetCurrentThreadId()
[Foc2]::AttachThreadInput($t0, $t1, $true) | Out-Null
[Foc2]::ShowWindow($h, 9) | Out-Null
[Foc2]::BringWindowToTop($h) | Out-Null
$ok = [Foc2]::SetForegroundWindow($h)
[Foc2]::AttachThreadInput($t0, $t1, $false) | Out-Null
"pid=$ProcId setfg=$ok fg=" + [Foc2]::GetForegroundWindow()
