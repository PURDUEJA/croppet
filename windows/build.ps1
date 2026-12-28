# Builds build\Croppet.exe with the compiler that comes with Windows. Nothing needs to be installed.
# Add -Msi to also make the file people download, such as build\Croppet-1.2.3-Installer.msi. -Tests builds build\Tests.exe instead.
param([switch]$Msi, [switch]$Tests)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$out = Join-Path $root 'build'
$framework = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319'
if (-not (Test-Path "$framework\csc.exe")) { $framework = Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319' }
New-Item -ItemType Directory -Force $out | Out-Null

# Both apps share one version number.
$version = [regex]::Match((Get-Content "$root\scripts\build.sh" -Raw), '(?m)^VERSION=([\d.]+)').Groups[1].Value
@"
using System.Reflection;
[assembly: AssemblyTitle("Croppet")]
[assembly: AssemblyProduct("Croppet")]
[assembly: AssemblyDescription("Screenshot tool")]
[assembly: AssemblyCopyright("MIT License")]
[assembly: AssemblyVersion("$version.0")]
[assembly: AssemblyFileVersion("$version.0")]
[assembly: AssemblyInformationalVersion("$version")]
"@ | Out-File "$out\Version.cs" -Encoding utf8

# GIFs need a KLIPY key, from KLIPY_KEY. It is mixed with random bytes, so that searching the app's files does not find it.
# GifClient puts it back together. The tests need no key.
$key = if ($Tests) { '' } else { "$env:KLIPY_KEY".Trim() }
$env:KLIPY_KEY = $null  # No other program needs to see it.
if ($key -and $key -notmatch '\A[A-Za-z0-9_-]+\z') { throw 'That does not look like a KLIPY key.' }
if (-not $key -and -not $Tests) { Write-Host 'No KLIPY key, so this copy has no GIFs.' }
$plain = [Text.Encoding]::ASCII.GetBytes($key)
$mixed = New-Object byte[] ($plain.Length * 2)
$random = New-Object byte[] $plain.Length
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($random)
for ($i = 0; $i -lt $plain.Length; $i++) {
    $mixed[$i] = $random[$i]
    $mixed[$plain.Length + $i] = $random[$i] -bxor $plain[$i]
}
[IO.File]::WriteAllBytes("$out\gifs.bin", $mixed)

$name = if ($Tests) { 'Tests' } else { 'Croppet' }
$sources = @("$PSScriptRoot\Croppet\*.cs", "$out\Version.cs")
if ($Tests) { $sources += "$PSScriptRoot\Tests\*.cs" }
$target = if ($Tests) { '/target:exe', '/main:Croppet.Tests' } else { '/target:winexe', '/main:Croppet.Program' }
$references = 'PresentationCore', 'PresentationFramework', 'WindowsBase', 'UIAutomationTypes', 'UIAutomationProvider', 'System.Xaml', 'System.Windows.Forms', 'System.Drawing', 'System.Xml', 'System.Xml.Linq', 'System.Net.Http', 'System.Web.Extensions'

& "$framework\csc.exe" /nologo /noconfig /codepage:65001 /optimize+ /debug- /highentropyva+ /platform:anycpu /warn:4 /warnaserror+ $target `
    "/out:$out\$name.exe" "/lib:$framework,$framework\WPF" /reference:System.dll,System.Core.dll `
    ($references | ForEach-Object { "/reference:$_.dll" }) `
    "/win32manifest:$PSScriptRoot\Croppet\app.manifest" "/win32icon:$root\Resources\AppIcon.ico" `
    "/resource:$PSScriptRoot\Croppet\Styles.xaml,Styles.xaml" "/resource:$out\gifs.bin,gifs.bin" `
    "/resource:$root\Resources\PoweredByKlipy.svg,PoweredByKlipy.svg" $sources
Remove-Item "$out\gifs.bin"
if ($LASTEXITCODE) { throw 'The build failed.' }

if ($Msi) { & "$PSScriptRoot\make-msi.ps1" -Version $version }
