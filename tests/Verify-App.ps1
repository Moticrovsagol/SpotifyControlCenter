#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$corePath    = Join-Path $projectRoot 'src\Core.ps1'
$xamlPath    = Join-Path $projectRoot 'src\MainWindow.xaml'

. $corePath

Write-Host '1. Testing Get-SpotifyPaths (read-only)...'
$paths = Get-SpotifyPaths
if (-not $paths) { throw 'Get-SpotifyPaths returned null' }
Write-Host "   EngineReady=$($paths.IsEngineReady), HasConfig=$($paths.HasConfig), HasMarketplace=$($paths.HasMarketplace)"

Write-Host '2. Testing Read-IniConfig & Save-IniConfig round-trip on temp file...'
$tempIni = Join-Path ([System.IO.Path]::GetTempPath()) ("scc_test_" + [guid]::NewGuid().ToString('N') + ".ini")
try {
    $sample = @"
; Header comment should survive
[Setting]
current_theme = marketplace
inject_css = 1

[AdditionalOptions]
experimental_features = 0
extensions = shuffle+.js
"@
    Set-Content -LiteralPath $tempIni -Value $sample -Encoding UTF8
    $parsed = Read-IniConfig -Path $tempIni
    if ($parsed['Setting']['current_theme'] -ne 'marketplace') { throw 'Failed reading current_theme' }

    $parsed['AdditionalOptions']['experimental_features'] = '1'
    $parsed['AdditionalOptions']['home_config'] = '1'
    Save-IniConfig -Path $tempIni -Sections $parsed

    $reparsed = Read-IniConfig -Path $tempIni
    if ($reparsed['AdditionalOptions']['experimental_features'] -ne '1') { throw 'Failed saving experimental_features' }
    if ($reparsed['AdditionalOptions']['home_config'] -ne '1') { throw 'Failed adding home_config' }
    $rawSaved = Get-Content -LiteralPath $tempIni -Raw -Encoding UTF8
    if ($rawSaved -notmatch 'Header comment should survive') { throw 'Comment preservation failed' }
    Write-Host '   INI round-trip + comment preservation passed!'
}
finally {
    Remove-Item -LiteralPath $tempIni -Force -ErrorAction SilentlyContinue
}

Write-Host '3. Testing component discovery (read-only)...'
$exts   = @(Get-AvailableExtensions -ActiveExtensions @('shuffle+.js'))
$apps   = @(Get-AvailableCustomApps -ActiveApps @('marketplace'))
$themes = @(Get-AvailableThemes)
Write-Host "   Extensions found: $($exts.Count), CustomApps found: $($apps.Count), Themes found: $($themes.Count)"

Write-Host '4. Testing WPF XAML parse & named controls...'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
[xml]$xamlXml = Get-Content -LiteralPath $xamlPath -Encoding UTF8
$reader = New-Object System.Xml.XmlNodeReader $xamlXml
$win = [Windows.Markup.XamlReader]::Load($reader)
$requiredNames = @(
    'BtnInstallEngine', 'BtnInstallMarket', 'BtnBackupApply', 'BtnSaveApply',
    'ChkExperimentalFeatures', 'ChkHomeConfig', 'ChkSidebarConfig',
    'ChkDisableSentry', 'ChkDisableUiLogging', 'ChkRemoveRtlRule', 'ChkExposeApis',
    'PanelExtensions', 'PanelCustomApps', 'CmbTheme', 'CmbColorScheme', 'TxtLog'
)
foreach ($name in $requiredNames) {
    if (-not $win.FindName($name)) {
        throw "Missing XAML control: $name"
    }
}
$win.Close()
Write-Host '   XAML parse & all required controls verified!'
Write-Host 'ALL CHECKS PASSED.' -ForegroundColor Green
