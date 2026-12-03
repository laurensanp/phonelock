# The one command for everything:
#   irm https://raw.githubusercontent.com/laurensanp/phonelock/main/install.ps1 | iex
# First run installs to %ProgramFiles%\PhoneLock. Run again: menu with Update, Settings, Uninstall.
# Needs admin once per run: the sign-in filter lives in the Windows sign-in screen, so it asks to elevate.
$ErrorActionPreference = 'Stop'
$url = 'https://raw.githubusercontent.com/laurensanp/phonelock/main/install.ps1'
$dir = "$env:ProgramFiles\PhoneLock"
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'PhoneLock needs admin rights. Confirm the Windows prompt; it continues in a new window.'
    Start-Process $ps -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"irm $url | iex`""
    return
}

function Install-PhoneLock {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('phonelock-' + [guid]::NewGuid())
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        Write-Host 'Downloading PhoneLock...'
        Invoke-WebRequest 'https://github.com/laurensanp/phonelock/releases/latest/download/phonelock.zip' -OutFile "$tmp\phonelock.zip" -UseBasicParsing
        Expand-Archive "$tmp\phonelock.zip" $tmp
        Get-ChildItem $tmp -File | Unblock-File
        & "$tmp\Setup.ps1"
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host 'Run the same command again to update, change settings or uninstall.'
}

if (-not (Test-Path "$dir\Setup.ps1")) { Install-PhoneLock; return }

Write-Host "PhoneLock is installed in $dir"
Write-Host '[1] Update  [2] Settings  [3] Uninstall  [0] Cancel'
switch (Read-Host 'Choose') {
    '1' { Install-PhoneLock }
    '2' { & "$dir\Setup.ps1" -Settings }
    '3' { if ((Get-Location).Path -like "$dir*") { Set-Location $env:USERPROFILE }; & "$dir\Setup.ps1" -Uninstall }
    default { Write-Host 'Nothing changed.' }
}
