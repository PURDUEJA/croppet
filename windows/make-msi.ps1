# Packs build\Croppet.exe into an installer such as build\Croppet-1.2.3-Installer.msi, using only parts of Windows. Run by build.ps1 -Msi.
# It installs for the current user only, so it never asks for administrator rights.
param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$out = Join-Path $root 'build'
$msi = Join-Path $out "Croppet-$Version-Installer.msi"
$exe = Join-Path $out 'Croppet.exe'
$files = @(@{ Key = 'App'; Path = $exe; Name = 'Croppet.exe'; Version = "$Version.0" },
           @{ Key = 'License'; Path = "$root\LICENSE"; Name = 'LICENSE'; Version = '' })

# These identify Croppet to Windows and must never change. Each version gets a new ProductCode.
$upgradeCode = '{6F0C2C3E-0B1D-4B8B-9A7E-52B1C7D4E9A3}'
$componentId = '{B7A5D9C4-3E62-4F0A-8C1F-7D2E9B60A415}'

# Windows Installer's scripting objects have no type information, so calls go through InvokeMember.
function Invoke-Com($object, [string]$name, [object[]]$arguments, $kind = 'InvokeMethod') {
    # PowerShell wraps values in objects of its own, which Windows Installer does not accept.
    $plain = New-Object object[] $arguments.Count
    for ($n = 0; $n -lt $plain.Length; $n++) { $plain[$n] = $arguments[$n].PSObject.BaseObject }
    [System.__ComObject].InvokeMember($name, $kind, $null, $object, $plain)
}
$installer = New-Object -ComObject WindowsInstaller.Installer
Remove-Item "$out\Croppet*.msi" -ErrorAction SilentlyContinue  # Older versions too, so only one is left.
$createNew = 3
$db = Invoke-Com $installer 'OpenDatabase' @($msi, $createNew)

function Invoke-Sql([string]$sql, [object[]]$values, [string]$stream) {
    $view = Invoke-Com $db 'OpenView' @($sql)
    $count = $values.Count + [int][bool]$stream
    if ($count) {
        $record = Invoke-Com $installer 'CreateRecord' @($count)
        for ($i = 0; $i -lt $values.Count; $i++) {
            if ($values[$i] -is [int]) { [void](Invoke-Com $record 'IntegerData' @(($i + 1), $values[$i]) 'SetProperty') }
            elseif ($null -ne $values[$i]) { [void](Invoke-Com $record 'StringData' @(($i + 1), [string]$values[$i]) 'SetProperty') }
        }
        if ($stream) { [void](Invoke-Com $record 'SetStream' @($count, $stream)) }
        [void](Invoke-Com $view 'Execute' @($record))
    } else { [void](Invoke-Com $view 'Execute' @()) }
    [void](Invoke-Com $view 'Close' @())
}
function Add-Table([string]$name, [string]$columns, [object[]]$rows) {
    Invoke-Sql "CREATE TABLE ``$name`` ($columns)"
    $names = [regex]::Matches(($columns -replace 'PRIMARY KEY.*'), '`(\w+)`') | ForEach-Object { $_.Value }
    foreach ($row in $rows) { Invoke-Sql "INSERT INTO ``$name`` ($($names -join ', ')) VALUES ($((@('?') * $names.Count) -join ', '))" $row }
}

Add-Table 'Property' '`Property` CHAR(72) NOT NULL, `Value` LONGCHAR NOT NULL LOCALIZABLE PRIMARY KEY `Property`' @(
    @('ProductName', 'Croppet'), @('ProductVersion', $Version), @('Manufacturer', 'Croppet'), @('ProductLanguage', '1033'),
    @('ProductCode', [guid]::NewGuid().ToString('B').ToUpper()), @('UpgradeCode', $upgradeCode),
    @('SecureCustomProperties', 'OLDERFOUND;NEWERFOUND'),
    @('REINSTALLMODE', 'amus'),  # Always replace the files, even when their version is unchanged.
    @('LIMITUI', '1'),           # Only a progress window: there is nothing to choose.
    @('ARPNOMODIFY', '1'), @('ARPNOREPAIR', '1'), @('ARPPRODUCTICON', 'Croppet.ico'),
    @('ARPURLINFOABOUT', 'https://github.com/PURDUEJA/croppet'))
Add-Table 'Directory' '`Directory` CHAR(72) NOT NULL, `Directory_Parent` CHAR(72), `DefaultDir` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY `Directory`' @(
    @('TARGETDIR', $null, 'SourceDir'), @('LocalAppDataFolder', 'TARGETDIR', '.'), @('Programs', 'LocalAppDataFolder', 'Programs'),
    @('INSTALLDIR', 'Programs', 'Croppet'), @('ProgramMenuFolder', 'TARGETDIR', '.'))
Add-Table 'Component' '`Component` CHAR(72) NOT NULL, `ComponentId` CHAR(38), `Directory_` CHAR(72) NOT NULL, `Attributes` SHORT NOT NULL, `Condition` CHAR(255), `KeyPath` CHAR(72) PRIMARY KEY `Component`' @(
    , @('Main', $componentId, 'INSTALLDIR', 0, $null, 'App'))
Add-Table 'Feature' '`Feature` CHAR(38) NOT NULL, `Feature_Parent` CHAR(38), `Title` CHAR(64) LOCALIZABLE, `Description` CHAR(255) LOCALIZABLE, `Display` SHORT, `Level` SHORT NOT NULL, `Directory_` CHAR(72), `Attributes` SHORT NOT NULL PRIMARY KEY `Feature`' @(
    , @('Main', $null, 'Croppet', $null, 1, 1, 'INSTALLDIR', 0))
Add-Table 'FeatureComponents' '`Feature_` CHAR(38) NOT NULL, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Feature_`, `Component_`' @(, @('Main', 'Main'))
$sequence = 0
Add-Table 'File' '`File` CHAR(72) NOT NULL, `Component_` CHAR(72) NOT NULL, `FileName` CHAR(255) NOT NULL LOCALIZABLE, `FileSize` LONG NOT NULL, `Version` CHAR(72), `Language` CHAR(20), `Attributes` SHORT, `Sequence` SHORT NOT NULL PRIMARY KEY `File`' @(
    $files | ForEach-Object { $sequence++; , @($_.Key, 'Main', $_.Name, [int](Get-Item $_.Path).Length, $_.Version, $null, 0, $sequence) })
Add-Table 'Media' '`DiskId` SHORT NOT NULL, `LastSequence` SHORT NOT NULL, `DiskPrompt` CHAR(64) LOCALIZABLE, `Cabinet` CHAR(255), `VolumeLabel` CHAR(32), `Source` CHAR(72) PRIMARY KEY `DiskId`' @(
    , @(1, $files.Count, $null, '#files', $null, $null))
Add-Table 'Icon' '`Name` CHAR(72) NOT NULL, `Data` OBJECT NOT NULL PRIMARY KEY `Name`'
Invoke-Sql 'INSERT INTO `Icon` (`Name`, `Data`) VALUES (?, ?)' @('Croppet.ico') "$root\Resources\AppIcon.ico"
Add-Table 'Shortcut' '`Shortcut` CHAR(72) NOT NULL, `Directory_` CHAR(72) NOT NULL, `Name` CHAR(128) NOT NULL LOCALIZABLE, `Component_` CHAR(72) NOT NULL, `Target` CHAR(72) NOT NULL, `Arguments` CHAR(255), `Description` CHAR(255) LOCALIZABLE, `Hotkey` SHORT, `Icon_` CHAR(72), `IconIndex` SHORT, `ShowCmd` SHORT, `WkDir` CHAR(72) PRIMARY KEY `Shortcut`' @(
    , @('Start', 'ProgramMenuFolder', 'Croppet', 'Main', '[#App]', $null, 'Screenshot tool', $null, $null, $null, $null, 'INSTALLDIR'))

$andMinimum = 256; $andMaximum = 512; $detectOnly = 2
Add-Table 'Upgrade' '`UpgradeCode` CHAR(38) NOT NULL, `VersionMin` CHAR(20), `VersionMax` CHAR(20), `Language` CHAR(255), `Attributes` LONG NOT NULL, `Remove` CHAR(255), `ActionProperty` CHAR(72) NOT NULL PRIMARY KEY `UpgradeCode`, `VersionMin`, `VersionMax`, `Language`, `Attributes`' @(
    @($upgradeCode, '0.0.0', $Version, $null, ($andMinimum + $andMaximum), $null, 'OLDERFOUND'),
    @($upgradeCode, $Version, $null, $null, $detectOnly, $null, 'NEWERFOUND'))
Add-Table 'LaunchCondition' '`Condition` CHAR(255) NOT NULL, `Description` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY `Condition`' @(
    @('Installed OR NOT NEWERFOUND', 'A newer version of Croppet is already installed.'),
    @('Installed OR VersionNT >= 603', 'Croppet needs Windows 10 or Windows 11.'))

# Croppet itself closes the running copy and tidies up its settings.
$fromInstaller = 2; $fromInstalledFile = 18; $ignoreResult = 64; $dontWait = 128
Add-Table 'Binary' '`Name` CHAR(72) NOT NULL, `Data` OBJECT NOT NULL PRIMARY KEY `Name`'
Invoke-Sql 'INSERT INTO `Binary` (`Name`, `Data`) VALUES (?, ?)' @('Croppet') $exe
Add-Table 'CustomAction' '`Action` CHAR(72) NOT NULL, `Type` SHORT NOT NULL, `Source` CHAR(72), `Target` CHAR(255) PRIMARY KEY `Action`' @(
    @('QuitCroppet', ($fromInstaller + $ignoreResult), 'Croppet', '--quit'),
    @('ForgetSettings', ($fromInstaller + $ignoreResult), 'Croppet', '--uninstall'),
    @('OpenCroppet', ($fromInstalledFile + $ignoreResult + $dontWait), 'App', $null))
$removing = 'REMOVE="ALL" AND NOT UPGRADINGPRODUCTCODE'
Add-Table 'InstallExecuteSequence' '`Action` CHAR(72) NOT NULL, `Condition` CHAR(255), `Sequence` SHORT PRIMARY KEY `Action`' @(
    @('FindRelatedProducts', $null, 25), @('LaunchConditions', $null, 100), @('CostInitialize', $null, 800), @('FileCost', $null, 900),
    @('CostFinalize', $null, 1000), @('QuitCroppet', $null, 1300), @('InstallValidate', $null, 1400), @('InstallInitialize', $null, 1500),
    @('RemoveExistingProducts', $null, 1510), @('ProcessComponents', $null, 1600), @('UnpublishFeatures', $null, 1800),
    @('RemoveShortcuts', $null, 3200), @('RemoveFiles', $null, 3500), @('InstallFiles', $null, 4000), @('CreateShortcuts', $null, 4500),
    @('RegisterUser', $null, 6000), @('RegisterProduct', $null, 6100), @('PublishFeatures', $null, 6300), @('PublishProduct', $null, 6400),
    @('InstallFinalize', $null, 6600), @('ForgetSettings', $removing, 6700), @('OpenCroppet', 'NOT REMOVE AND UILevel > 2', 6800))

# The files themselves, compressed inside the installer.
$list = Join-Path $out 'files.ddf'
@('.Set CabinetNameTemplate=files.cab', ".Set DiskDirectoryTemplate=`"$out`"", '.Set CompressionType=LZX', '.Set MaxDiskSize=0',
  '.Set RptFileName=nul', '.Set InfFileName=nul') + ($files | ForEach-Object { "`"$($_.Path)`" $($_.Key)" }) | Out-File $list -Encoding default
& makecab.exe /f $list | Out-Null
if ($LASTEXITCODE) { throw 'Packing the files failed.' }
Invoke-Sql 'INSERT INTO `_Streams` (`Name`, `Data`) VALUES (?, ?)' @('files') "$out\files.cab"

$summary = Invoke-Com $db 'SummaryInformation' @(20) 'GetProperty'
$compressedWithoutAdmin = 10
$details = @{ 1 = 1252; 2 = 'Installation Database'; 3 = 'Croppet'; 4 = 'Croppet'; 5 = 'Installer'; 7 = 'Intel;1033'; 8 = 'Croppet'
              9 = [guid]::NewGuid().ToString('B').ToUpper(); 14 = 500; 15 = $compressedWithoutAdmin; 18 = 'Croppet'; 19 = 2 }
foreach ($id in $details.Keys) { [void](Invoke-Com $summary 'Property' @($id, $details[$id]) 'SetProperty') }
[void](Invoke-Com $summary 'Persist' @())
[void](Invoke-Com $db 'Commit' @())
Remove-Item $list, "$out\files.cab"
foreach ($object in $summary, $db, $installer) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($object) }
[GC]::Collect(); [GC]::WaitForPendingFinalizers()
Write-Output "Made $msi"
