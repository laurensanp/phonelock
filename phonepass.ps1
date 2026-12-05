# PhoneLock one-time pass. Runs as SYSTEM at startup (scheduled task "PhoneLock Pass").
# Listens on a secret ntfy.sh topic; a message equal to the secret token grants one sign-in with the PIN
# while the phone is away. Pass states in the filter key: 1 granted, 2 sign-in screen shown with it (set by
# the filter), 3 signed in (set here once the lock screen is gone), 0 again at the next lock (filter).
# Secrets: pass.cfg next to this script, readable only by SYSTEM and Administrators (elevated).
$ErrorActionPreference = 'Stop'
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Provider Filters\{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}'
$log = "$env:windir\Temp\phonelock.log"
$topic, $token = (Get-Content "$PSScriptRoot\pass.cfg") -split '\s+' | Where-Object { $_ }
$expireMin = 30  # an unused pass expires after this

function Write-Log($m) { Add-Content $log ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $m) }
function Get-Pass { [int](Get-ItemProperty $key -Name Pass -ErrorAction SilentlyContinue).Pass }
function Set-Pass($v) { Set-ItemProperty $key 'Pass' $v -Type DWord; Set-ItemProperty $key 'PassTime' (Get-Date).ToString('o') }
function Test-LockScreen { [bool](Get-Process LogonUI -ErrorAction SilentlyContinue) }

function Update-State {
    $p = Get-Pass
    if ($p -eq 2 -and -not (Test-LockScreen)) { Set-Pass 3; Write-Log 'pass   used: signed in' }
    if ($p -eq 1 -or $p -eq 2) {
        $t = (Get-ItemProperty $key -Name PassTime -ErrorAction SilentlyContinue).PassTime
        if (-not $t -or (Get-Date) - [datetime]$t -gt [timespan]::FromMinutes($expireMin)) { Set-Pass 0; Write-Log 'pass   expired unused' }
    }
}

function Grant-Pass {
    Set-Pass 1
    Write-Log 'pass   granted from phone'
    # The lock screen ran the filter when it appeared; restart it so the filter runs again with the pass.
    if (Test-LockScreen) { Stop-Process -Name LogonUI -Force -ErrorAction SilentlyContinue; Write-Log 'pass   lock screen restarted' }
}

# "<token>-lock" locks the PC from the phone. SYSTEM can't call LockWorkStation in the user's session,
# so it disconnects the console session instead, which shows the lock screen (works on Home too).
Add-Type -Namespace PhoneLock -Name Wts -MemberDefinition @'
[DllImport("wtsapi32.dll")] public static extern bool WTSDisconnectSession(System.IntPtr server, int sessionId, bool wait);
[DllImport("kernel32.dll")] public static extern int WTSGetActiveConsoleSessionId();
'@
function Lock-Pc {
    if ((Get-Pass) -ne 0) { Set-Pass 0 }  # a running pass ends here
    $ok = [PhoneLock.Wts]::WTSDisconnectSession([IntPtr]::Zero, [PhoneLock.Wts]::WTSGetActiveConsoleSessionId(), $false)
    Write-Log "pass   locked from phone (ok=$ok)"
}

Add-Type -AssemblyName System.Net.Http
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$since = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()  # ignore anything sent before start
# ntfy sends a keepalive about every 45 s. A connection that dies without being closed (network hiccup) never
# delivers another line, so longer silence than this means: drop it and reconnect.
$silentMax = [timespan]::FromSeconds(120)
while ($true) {
    try {
        $client = [Net.Http.HttpClient]::new()
        $client.Timeout = [Threading.Timeout]::InfiniteTimeSpan
        $connect = $client.GetStreamAsync("https://ntfy.sh/$topic/json?since=$since")
        if (-not $connect.Wait(30000)) { throw 'no answer from ntfy.sh within 30 s' }
        $reader = [IO.StreamReader]::new($connect.Result)
        $next = $reader.ReadLineAsync()
        $heard = Get-Date
        while ($true) {
            if (-not $next.Wait(3000)) {
                if ((Get-Date) - $heard -gt $silentMax) { Write-Log 'pass   no keepalive for 2 min, reconnecting'; break }
            } else {
                $heard = Get-Date
                $line = $next.Result
                if ($null -eq $line) { break }  # server closed the stream: reconnect
                $msg = $line | ConvertFrom-Json
                if ($msg.event -eq 'message') {
                    $since = $msg.id
                    if ($msg.message -eq $token) { Grant-Pass }
                    elseif ($msg.message -eq "$token-lock") { Lock-Pc }
                    else { Write-Log 'pass   wrong token ignored' }
                }
                $next = $reader.ReadLineAsync()
                $lastError = $null
            }
            Update-State
        }
    } catch {
        $e = $_.Exception.GetBaseException().Message
        if ($e -ne $lastError) { Write-Log "pass   connection error: $e" }  # once per kind, not every 10 s offline
        $lastError = $e
    }
    finally { if ($client) { $client.Dispose() } }
    Update-State
    Start-Sleep 10
}
