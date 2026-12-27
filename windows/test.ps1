# Runs the tests. Shows nothing on screen, and leaves your settings and clipboard alone.
# -Pictures <folder> redraws the README pictures instead, using made-up content.
param([string]$Pictures)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1" -Tests
& "$(Split-Path $PSScriptRoot)\build\Tests.exe" $Pictures
exit $LASTEXITCODE
