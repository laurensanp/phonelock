# PhoneLock setup, run elevated by install.ps1: from the unpacked release (or a local build with out\ next to it)
# to install or update, from %ProgramFiles%\PhoneLock for Settings and Uninstall.
#   Setup.ps1              install or update (asks for the phone on first install)
#   Setup.ps1 -Settings    edit settings.json, apply it, show the phone links
#   Setup.ps1 -Uninstall   remove everything
param([switch]$Settings, [switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$version = '0.1.2'   # bump with each release tag (v0.1.2); the leitstand dashboard compares the two
$clsid = '{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}'
$dir = "$env:ProgramFiles\PhoneLock"   # not %LOCALAPPDATA%: LogonUI loads the DLL as SYSTEM, so only admins may write it
$filterKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Provider Filters\$clsid"
$comKey = "HKLM:\SOFTWARE\Classes\CLSID\$clsid"
$desktop = [Environment]::GetFolderPath('Desktop')
$lnk = "$desktop\PhoneLock on-off.lnk"
$lnkWatch = "$desktop\PhoneLock watch on-off.lnk"
$ngc = '{D6886603-9D2F-4EB2-B667-1971041FA96B}'   # Windows Hello PIN sign-in tile

function Show-Links {
    $topic, $token = (Get-Content "$dir\pass.cfg") -split '\s+'
    Write-Host "`nPhone buttons (keep these links secret, see README):"
    Write-Host "  Allow one sign-in: https://ntfy.sh/$topic/publish?message=$token"
    Write-Host "  Lock the PC:       https://ntfy.sh/$topic/publish?message=$token-lock"
}

function Select-Phone {
    $src = if (Test-Path "$PSScriptRoot\btscan.exe") { $PSScriptRoot } else { "$PSScriptRoot\out" }
    $list = @(& "$src\btscan.exe" | Where-Object { $_ })
    if (-not $list) { throw 'No paired Bluetooth device. Pair your phone with this PC first (Settings > Bluetooth & devices), then run the command again.' }
    for ($i = 0; $i -lt $list.Count; $i++) { Write-Host "  [$($i + 1)] $($list[$i])" }
    $n = [int](Read-Host 'Which one is your phone? Number')
    if ($n -lt 1 -or $n -gt $list.Count) { throw 'No phone chosen. Nothing changed.' }
    ($list[$n - 1] -split ' ')[0]
}

function Copy-Locked($file, $to) {
    # A running phoneguard.exe or a loaded phonelock.dll can't be overwritten, but can be renamed.
    $dest = Join-Path $to (Split-Path $file -Leaf)
    Get-ChildItem "$dest.old*" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    if (Test-Path $dest) { try { Copy-Item $file $dest -Force; return } catch { Rename-Item $dest "$dest.old$([guid]::NewGuid().ToString('N').Substring(0, 6))" } }
    Copy-Item $file $dest -Force
}

if ($Uninstall) {
    Stop-ScheduledTask -TaskName 'PhoneLock Pass' -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'PhoneLock Guard' -Confirm:$false -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'PhoneLock Pass' -Confirm:$false -ErrorAction SilentlyContinue
    Get-Process phoneguard -ErrorAction SilentlyContinue | Stop-Process -Force
    Remove-Item $filterKey, $comKey -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $lnk, $lnkWatch -Force -ErrorAction SilentlyContinue
    Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue  # a DLL still loaded by LogonUI goes at the next restart
    Write-Host 'PhoneLock is uninstalled. The PIN works without the phone again.'
    return
}

if ($Settings) {
    $v = Get-ItemProperty $filterKey
    $phone = if ($v.Phone) { $v.Phone } else { $v.PhoneOff }
    $file = "$dir\settings.json"
    [ordered]@{
        _help   = 'Phone: Bluetooth address of your phone (12 hex digits). Enabled: false = PIN works without the phone. Watch: true = lock as soon as the phone is gone (checked every 30 s), not only after sign-in.'
        Phone   = $phone
        Enabled = [bool]$v.Phone
        Watch   = $v.Watch -eq 1
    } | ConvertTo-Json | Set-Content $file -Encoding UTF8
    Write-Host 'Opening settings.json. Save and close Notepad to apply.'
    Start-Process notepad.exe $file -Wait
    $s = Get-Content $file -Raw | ConvertFrom-Json
    if ($s.Phone -notmatch '^[0-9a-fA-F]{12}$') { throw "Phone must be 12 hex digits, got '$($s.Phone)'. Nothing changed." }
    Set-ItemProperty $filterKey 'Phone' $(if ($s.Enabled) { $s.Phone } else { '' })
    Set-ItemProperty $filterKey 'PhoneOff' $s.Phone
    Set-ItemProperty $filterKey 'Watch' ([int][bool]$s.Watch) -Type DWord
    Write-Host "Applied: phone $($s.Phone), $(if ($s.Enabled) { 'enabled' } else { 'disabled' }), watch $(if ($s.Watch) { 'on (from the next unlock)' } else { 'off' })."
    Show-Links
    return
}

# --- install / update ---
$src = if (Test-Path "$PSScriptRoot\phonelock.dll") { $PSScriptRoot } else { "$PSScriptRoot\out" }
$first = -not (Test-Path $filterKey)
$phone = if (-not $first) { $v = Get-ItemProperty $filterKey; if ($v.Phone) { $v.Phone } else { $v.PhoneOff } }

if (-not $phone) {
    Write-Host @'
PhoneLock: your PIN only works while your phone is near (Bluetooth). Without the phone, only your
Windows/Microsoft account PASSWORD gets you in. Make sure you know that password before you go on:
without the phone it is the only way into this PC.
'@
    if ((Read-Host 'I know my account password. Continue? [y/N]') -ne 'y') { Write-Host 'Nothing changed.'; return }
    $phone = Select-Phone
}

# "Only allow Windows Hello sign-in" hides the password tile; PhoneLock needs it as the way in without the phone.
$pwKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device'
if ((Get-ItemProperty $pwKey -ErrorAction SilentlyContinue).DevicePasswordLessBuildVersion -eq 2) {
    Write-Host 'Windows is set to "only allow Windows Hello sign-in", which hides the password option.'
    if ((Read-Host 'Turn that off so the password works without the phone? [y/N]') -ne 'y') { Write-Host 'Nothing changed.'; return }
    Set-ItemProperty $pwKey 'DevicePasswordLessBuildVersion' 0 -Type DWord
}

New-Item $dir -ItemType Directory -Force | Out-Null
foreach ($f in 'phonelock.dll', 'phoneguard.exe', 'btscan.exe') { Copy-Locked "$src\$f" $dir }
foreach ($f in 'Setup.ps1', 'toggle.ps1', 'phonepass.ps1') {  # Setup.ps1 stays for Settings and Uninstall
    if ($PSScriptRoot -ne $dir) { Copy-Item "$PSScriptRoot\$f" $dir -Force }
}
Get-ChildItem $dir -File | Unblock-File

# Sign-in filter: COM registration + filter key. Existing values (settings, pass state) are kept.
if (-not (Test-Path "$comKey\InprocServer32")) { New-Item "$comKey\InprocServer32" -Force | Out-Null }
Set-ItemProperty $comKey '(default)' 'PhoneLock'
Set-ItemProperty "$comKey\InprocServer32" '(default)' "$dir\phonelock.dll"
Set-ItemProperty "$comKey\InprocServer32" 'ThreadingModel' 'Apartment'
if (-not (Test-Path $filterKey)) { New-Item $filterKey -Force | Out-Null }
Set-ItemProperty $filterKey '(default)' 'PhoneLock'
if ($first) { Set-ItemProperty $filterKey 'Phone' $phone; Set-ItemProperty $filterKey 'Watch' 0 -Type DWord }

# Phone buttons: secret ntfy.sh topic + token, kept on update, readable by SYSTEM and admins only.
$cfg = "$dir\pass.cfg"
if (-not (Test-Path $cfg)) {
    $bytes = [byte[]]::new(28); [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $hex = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    Set-Content $cfg "pl$($hex.Substring(0, 24)) $($hex.Substring(24))"
    icacls $cfg /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null  # SYSTEM, Administrators
}
Register-ScheduledTask -TaskName 'PhoneLock Pass' -Force -Action (New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\phonepass.ps1`"") `
    -Trigger (New-ScheduledTaskTrigger -AtStartup) -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest) `
    -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)) | Out-Null
Stop-ScheduledTask -TaskName 'PhoneLock Pass' -ErrorAction SilentlyContinue  # pick up a new script version
Start-ScheduledTask -TaskName 'PhoneLock Pass'

# Guard: after a sign-in with the PIN, lock again if the phone is not found within ~20 s. Runs as the signed-in user.
$user = "$env:USERDOMAIN\$env:USERNAME"
$unlockCls = Get-CimClass -Namespace ROOT\Microsoft\Windows\TaskScheduler -ClassName MSFT_TaskSessionStateChangeTrigger
$triggers = @(
    (New-ScheduledTaskTrigger -AtLogOn -User $user),
    (New-CimInstance -CimClass $unlockCls -ClientOnly -Property @{ StateChange = 8; UserId = $user; Enabled = $true })  # 8 = unlock
)
Register-ScheduledTask -TaskName 'PhoneLock Guard' -Force -Action (New-ScheduledTaskAction -Execute "$dir\phoneguard.exe") -Trigger $triggers `
    -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited) `
    -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)) | Out-Null  # no limit: the watch loop runs all session

foreach ($l in @(@($lnk, ''), @($lnkWatch, ' -Watch'))) {
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($l[0])
    $s.TargetPath = 'powershell.exe'
    $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dir\toggle.ps1`"$($l[1])"
    $s.IconLocation = 'imageres.dll,77'
    $s.Save()
}

# Windows preselects the last used sign-in tile; make it the PIN.
$ui = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI'
Set-ItemProperty $ui 'LastLoggedOnProvider' $ngc
Set-ItemProperty "$ui\UserTile" ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value) $ngc

Write-Host "`nPhoneLock is $(if ($first) { 'installed' } else { 'updated' }) for phone $phone. Try it: Win+L."
if ($first) { Show-Links }
