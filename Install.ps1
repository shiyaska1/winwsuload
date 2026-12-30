$ErrorActionPreference = 'Stop'
$dir = 'C:\Tools\SendToWeb'
New-Item -ItemType Directory -Force $dir | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'SendToWeb.ps1') $dir -Force

$sendTo = [Environment]::GetFolderPath('SendTo')
$link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $sendTo 'My Web.lnk'))
$link.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$link.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$dir\SendToWeb.ps1`""
$link.Save()

Write-Host "Installed: $(Join-Path $sendTo 'My Web.lnk')"
