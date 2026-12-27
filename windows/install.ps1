# Builds Croppet, installs it for the current user and starts it.
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1" -Msi
$msi = Get-Item "$(Split-Path $PSScriptRoot)\build\Croppet-*-Installer.msi"
Start-Process msiexec.exe -ArgumentList '/i', "`"$($msi.FullName)`"" -Wait
