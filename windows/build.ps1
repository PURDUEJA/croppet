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

$name = if ($Tests) { 'Tests' } else { 'Croppet' }
$sources = @("$PSScriptRoot\Croppet\*.cs", "$out\Version.cs")
if ($Tests) { $sources += "$PSScriptRoot\Tests\*.cs" }
$target = if ($Tests) { '/target:exe', '/main:Croppet.Tests' } else { '/target:winexe', '/main:Croppet.Program' }
$references = 'PresentationCore', 'PresentationFramework', 'WindowsBase', 'UIAutomationTypes', 'UIAutomationProvider', 'System.Xaml', 'System.Windows.Forms', 'System.Drawing', 'System.Xml'

& "$framework\csc.exe" /nologo /noconfig /codepage:65001 /optimize+ /debug- /highentropyva+ /platform:anycpu /warn:4 /warnaserror+ $target `
    "/out:$out\$name.exe" "/lib:$framework,$framework\WPF" /reference:System.dll,System.Core.dll `
    ($references | ForEach-Object { "/reference:$_.dll" }) `
    "/win32manifest:$PSScriptRoot\Croppet\app.manifest" "/win32icon:$root\Resources\AppIcon.ico" `
    "/resource:$PSScriptRoot\Croppet\Styles.xaml,Styles.xaml" $sources
if ($LASTEXITCODE) { throw 'The build failed.' }

if ($Msi) { & "$PSScriptRoot\make-msi.ps1" -Version $version }
