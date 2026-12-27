# Builds Croppet, installs it for the current user and starts it.
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1" -Msi
Start-Process msiexec.exe -ArgumentList '/i', "`"$(Split-Path $PSScriptRoot)\build\Croppet.msi`"" -Wait
