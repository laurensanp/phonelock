# Desktop shortcuts "PhoneLock on-off" and "PhoneLock watch on-off".
# Off = empty "Phone" value: the filter treats that as not configured and hides nothing. The address waits in
# "PhoneOff". -Watch toggles the continuous check instead (takes effect at the next unlock or sign-in).
# Needs admin (HKLM), so it elevates itself.
param([switch]$Watch, [switch]$Quiet, [switch]$Elevated)
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Provider Filters\{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}'

# Built-in role, not a group name: the group is called "Administratoren" on German Windows, for example.
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if ($Elevated) { throw 'Still no admin rights after elevating.' }  # never relaunch twice
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Elevated')
    if ($Quiet) { $a += '-Quiet' }
    if ($Watch) { $a += '-Watch' }
    Start-Process powershell -Verb RunAs -ArgumentList $a
    return
}

$v = Get-ItemProperty $key -ErrorAction Stop
if ($Watch) {
    $on = $v.Watch -ne 1
    Set-ItemProperty $key 'Watch' ([int]$on) -Type DWord
    $msg = if ($on) { 'Watch is ON: from the next unlock, the PC locks as soon as the phone is gone for 30 s.' } else { 'Watch is OFF: the phone is checked only at sign-in and unlock.' }
} elseif ($v.Phone) {
    Set-ItemProperty $key 'PhoneOff' $v.Phone
    Set-ItemProperty $key 'Phone' ''
    $msg = 'PhoneLock is OFF. The PIN works without the phone.'
} elseif ($v.PhoneOff) {
    Set-ItemProperty $key 'Phone' $v.PhoneOff
    $msg = "PhoneLock is ON. The PIN works only with phone $($v.PhoneOff) nearby."
} else { throw 'No phone address saved. Run the install command again.' }

if ($Quiet) { $msg } else { Add-Type -AssemblyName PresentationFramework; [void][Windows.MessageBox]::Show($msg, 'PhoneLock') }
