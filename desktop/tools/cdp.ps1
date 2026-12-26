param(
  [string]$Expr = "1+1",
  [int]$Port = 9333,
  [switch]$Raw
)
$ErrorActionPreference = "Stop"
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

$targets = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json" -TimeoutSec 10
$page = $targets | Where-Object { $_.type -eq "page" } | Select-Object -First 1
if (-not $page) { Write-Output "NO_PAGE_TARGET"; $targets | ConvertTo-Json -Depth 4; exit 1 }

$ws = New-Object System.Net.WebSockets.ClientWebSocket
$ct = New-Object System.Threading.CancellationTokenSource
$ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $ct.Token).Wait(10000) | Out-Null

function Send-Cdp($id, $method, $params) {
  $payload = @{ id = $id; method = $method; params = $params } | ConvertTo-Json -Depth 12 -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
  $seg = New-Object System.ArraySegment[byte] -ArgumentList @(,$bytes)
  $ws.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct.Token).Wait(10000) | Out-Null
}

function Receive-Cdp($wantId) {
  $buf = New-Object byte[] 262144
  $sb = New-Object System.Text.StringBuilder
  while ($true) {
    $seg = New-Object System.ArraySegment[byte] -ArgumentList @(,$buf)
    $task = $ws.ReceiveAsync($seg, $ct.Token)
    $task.Wait(20000) | Out-Null
    if (-not $task.Result.EndOfMessage) {
      $sb.Append([System.Text.Encoding]::UTF8.GetString($buf, 0, $task.Result.Count)) | Out-Null
      continue
    }
    $sb.Append([System.Text.Encoding]::UTF8.GetString($buf, 0, $task.Result.Count)) | Out-Null
    $text = $sb.ToString()
    $sb.Clear() | Out-Null
    try { $obj = $text | ConvertFrom-Json } catch { continue }
    if ($obj.id -eq $wantId) { return $obj }
  }
}

Send-Cdp 1 "Runtime.enable" @{}
Receive-Cdp 1 | Out-Null

Send-Cdp 2 "Runtime.evaluate" @{
  expression = $Expr
  returnByValue = $true
  awaitPromise = $true
  userGesture = $true
}
$res = Receive-Cdp 2
if ($Raw) { $res | ConvertTo-Json -Depth 12 }
elseif ($res.result.exceptionDetails) {
  "EXCEPTION: " + ($res.result.exceptionDetails | ConvertTo-Json -Depth 8)
} else {
  $v = $res.result.result.value
  if ($null -eq $v) { "undefined" } else { $v | ConvertTo-Json -Depth 12 }
}
$ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "bye", $ct.Token).Wait(3000) | Out-Null
