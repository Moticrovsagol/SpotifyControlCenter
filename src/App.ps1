#Requires -Version 5.1
<#
.SYNOPSIS
    GUI Controller for Spotify Control Center.
#>

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $ScriptRoot 'Core.ps1')

$xamlPath = Join-Path $ScriptRoot 'MainWindow.xaml'
[xml]$xamlXml = Get-Content -LiteralPath $xamlPath -Encoding UTF8
$reader = New-Object System.Xml.XmlNodeReader $xamlXml
$window = [Windows.Markup.XamlReader]::Load($reader)

# Helper to resolve named XAML elements
function Get-Ctrl { param([string]$Name) $window.FindName($Name) }

$controls = @{
    TxtEngineStatus         = Get-Ctrl 'TxtEngineStatus'
    TxtMarketStatus         = Get-Ctrl 'TxtMarketStatus'
    BadgeAdmin              = Get-Ctrl 'BadgeAdmin'
    TxtFooterStatus         = Get-Ctrl 'TxtFooterStatus'
    MainTabs                = Get-Ctrl 'MainTabs'
    TxtLog                  = Get-Ctrl 'TxtLog'

    BtnInstallEngine        = Get-Ctrl 'BtnInstallEngine'
    BtnInstallMarket        = Get-Ctrl 'BtnInstallMarket'
    BtnBackupApply          = Get-Ctrl 'BtnBackupApply'
    BtnRefresh              = Get-Ctrl 'BtnRefresh'
    BtnPresetRecommended    = Get-Ctrl 'BtnPresetRecommended'
    BtnPresetPrivacy        = Get-Ctrl 'BtnPresetPrivacy'
    BtnPresetHebrewSafe     = Get-Ctrl 'BtnPresetHebrewSafe'
    BtnEnableDevTools       = Get-Ctrl 'BtnEnableDevTools'
    BtnBlockUpdates         = Get-Ctrl 'BtnBlockUpdates'
    BtnUnblockUpdates       = Get-Ctrl 'BtnUnblockUpdates'
    BtnRestartSpotify       = Get-Ctrl 'BtnRestartSpotify'
    BtnOpenConfigDir        = Get-Ctrl 'BtnOpenConfigDir'
    BtnRestoreSpotify       = Get-Ctrl 'BtnRestoreSpotify'
    BtnClearBackup          = Get-Ctrl 'BtnClearBackup'
    ChkBypassAdmin          = Get-Ctrl 'ChkBypassAdmin'

    ChkExperimentalFeatures = Get-Ctrl 'ChkExperimentalFeatures'
    ChkHomeConfig           = Get-Ctrl 'ChkHomeConfig'
    ChkSidebarConfig        = Get-Ctrl 'ChkSidebarConfig'
    ChkDisableSentry        = Get-Ctrl 'ChkDisableSentry'
    ChkDisableUiLogging     = Get-Ctrl 'ChkDisableUiLogging'
    ChkRemoveRtlRule        = Get-Ctrl 'ChkRemoveRtlRule'
    ChkExposeApis           = Get-Ctrl 'ChkExposeApis'
    ChkInjectCss            = Get-Ctrl 'ChkInjectCss'
    ChkInjectThemeJs        = Get-Ctrl 'ChkInjectThemeJs'
    ChkReplaceColors        = Get-Ctrl 'ChkReplaceColors'
    ChkOverwriteAssets      = Get-Ctrl 'ChkOverwriteAssets'
    ChkAlwaysDevtools       = Get-Ctrl 'ChkAlwaysDevtools'
    ChkCheckUpdate          = Get-Ctrl 'ChkCheckUpdate'

    TxtFilterExtensions     = Get-Ctrl 'TxtFilterExtensions'
    BtnSelectAllExt         = Get-Ctrl 'BtnSelectAllExt'
    BtnClearAllExt          = Get-Ctrl 'BtnClearAllExt'
    PanelExtensions         = Get-Ctrl 'PanelExtensions'
    PanelCustomApps         = Get-Ctrl 'PanelCustomApps'

    CmbTheme                = Get-Ctrl 'CmbTheme'
    CmbColorScheme          = Get-Ctrl 'CmbColorScheme'
    TxtLaunchFlags          = Get-Ctrl 'TxtLaunchFlags'
    BtnFlagMinimized        = Get-Ctrl 'BtnFlagMinimized'
    BtnFlagDisableGpu       = Get-Ctrl 'BtnFlagDisableGpu'
    BtnFlagScale1           = Get-Ctrl 'BtnFlagScale1'
    BtnFlagClear            = Get-Ctrl 'BtnFlagClear'
    TxtSpotifyPath          = Get-Ctrl 'TxtSpotifyPath'
    TxtPrefsPath            = Get-Ctrl 'TxtPrefsPath'

    BtnClearLog             = Get-Ctrl 'BtnClearLog'
    BtnReload               = Get-Ctrl 'BtnReload'
    BtnSaveOnly             = Get-Ctrl 'BtnSaveOnly'
    BtnSaveApply            = Get-Ctrl 'BtnSaveApply'
}

$script:ExtensionCheckboxes = New-Object System.Collections.Generic.List[object]
$script:CustomAppCheckboxes = New-Object System.Collections.Generic.List[object]
$script:ThemeCatalog = @()

function Write-UiLog {
    param([string]$Message)
    $stamp = (Get-Date).ToString('HH:mm:ss')
    $controls.TxtLog.AppendText("[$stamp] $Message`r`n")
    $controls.TxtLog.ScrollToEnd()
    $controls.TxtFooterStatus.Text = $Message
}

function Populate-ExtensionsAndApps {
    param([System.Collections.IDictionary]$Config)

    $activeExts = Get-IniList -Sections $Config -Section 'AdditionalOptions' -Key 'extensions'
    $activeApps = Get-IniList -Sections $Config -Section 'AdditionalOptions' -Key 'custom_apps'

    $controls.PanelExtensions.Children.Clear()
    $script:ExtensionCheckboxes.Clear()

    foreach ($ext in (Get-AvailableExtensions -ActiveExtensions $activeExts)) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.IsChecked = $ext.Enabled
        $cb.Margin = [Windows.Thickness]::new(0, 4, 0, 8)
        $cb.Foreground = [Windows.Media.Brushes]::White
        $cb.Cursor = [Windows.Input.Cursors]::Hand
        $cb.Tag = $ext

        $sp = New-Object System.Windows.Controls.StackPanel
        $title = New-Object System.Windows.Controls.TextBlock
        $title.Text = "$($ext.DisplayName)  [$($ext.FileName)]  ($($ext.Source))"
        $title.FontWeight = 'SemiBold'
        $title.FontSize = 13

        $desc = New-Object System.Windows.Controls.TextBlock
        $desc.Text = $ext.Description
        $desc.FontSize = 11.5
        $desc.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#9CA3AF')
        $desc.TextWrapping = 'Wrap'

        $sp.Children.Add($title) | Out-Null
        $sp.Children.Add($desc)  | Out-Null
        $cb.Content = $sp

        $controls.PanelExtensions.Children.Add($cb) | Out-Null
        $script:ExtensionCheckboxes.Add($cb)
    }

    $controls.PanelCustomApps.Children.Clear()
    $script:CustomAppCheckboxes.Clear()

    foreach ($app in (Get-AvailableCustomApps -ActiveApps $activeApps)) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.IsChecked = $app.Enabled
        $cb.Margin = [Windows.Thickness]::new(0, 4, 0, 8)
        $cb.Foreground = [Windows.Media.Brushes]::White
        $cb.Cursor = [Windows.Input.Cursors]::Hand
        $cb.Tag = $app

        $sp = New-Object System.Windows.Controls.StackPanel
        $title = New-Object System.Windows.Controls.TextBlock
        $title.Text = "$($app.FolderName)  ($($app.Source))"
        $title.FontWeight = 'SemiBold'
        $title.FontSize = 13

        $desc = New-Object System.Windows.Controls.TextBlock
        $desc.Text = $app.Description
        $desc.FontSize = 11.5
        $desc.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#9CA3AF')
        $desc.TextWrapping = 'Wrap'

        $sp.Children.Add($title) | Out-Null
        $sp.Children.Add($desc)  | Out-Null
        $cb.Content = $sp

        $controls.PanelCustomApps.Children.Add($cb) | Out-Null
        $script:CustomAppCheckboxes.Add($cb)
    }
}

function Update-ColorSchemeDropdown {
    param([string]$ThemeName, [string]$SelectedScheme = '')

    $controls.CmbColorScheme.Items.Clear()
    $controls.CmbColorScheme.Items.Add('') | Out-Null
    $match = $script:ThemeCatalog | Where-Object { $_.Name -eq $ThemeName } | Select-Object -First 1
    if ($match) {
        foreach ($s in $match.Schemes) {
            $controls.CmbColorScheme.Items.Add($s) | Out-Null
        }
    }
    $controls.CmbColorScheme.Text = $SelectedScheme
}

function Load-StateToUi {
    $paths = Get-SpotifyPaths
    if ($paths.IsEngineReady) {
        $controls.TxtEngineStatus.Text = 'Engine: Ready'
        $controls.TxtEngineStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#1DB954')
    }
    else {
        $controls.TxtEngineStatus.Text = 'Engine: Not Installed'
        $controls.TxtEngineStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#F87171')
    }

    if ($paths.HasMarketplace) {
        $controls.TxtMarketStatus.Text = 'Marketplace: Installed'
        $controls.TxtMarketStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#1DB954')
    }
    else {
        $controls.TxtMarketStatus.Text = 'Marketplace: Not Installed'
        $controls.TxtMarketStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#FBBF24')
    }

    if ($paths.IsAdmin) {
        $controls.BadgeAdmin.Visibility = 'Visible'
    }
    else {
        $controls.BadgeAdmin.Visibility = 'Collapsed'
    }

    $cfg = Read-IniConfig -Path $paths.ConfigPath

    $controls.ChkExperimentalFeatures.IsChecked = Get-IniBool $cfg 'AdditionalOptions' 'experimental_features' $true
    $controls.ChkHomeConfig.IsChecked           = Get-IniBool $cfg 'AdditionalOptions' 'home_config' $true
    $controls.ChkSidebarConfig.IsChecked        = Get-IniBool $cfg 'AdditionalOptions' 'sidebar_config' $false

    $controls.ChkDisableSentry.IsChecked        = Get-IniBool $cfg 'Preprocesses' 'disable_sentry' $true
    $controls.ChkDisableUiLogging.IsChecked     = Get-IniBool $cfg 'Preprocesses' 'disable_ui_logging' $true
    $controls.ChkRemoveRtlRule.IsChecked        = Get-IniBool $cfg 'Preprocesses' 'remove_rtl_rule' $false
    $controls.ChkExposeApis.IsChecked           = Get-IniBool $cfg 'Preprocesses' 'expose_apis' $true

    $controls.ChkInjectCss.IsChecked            = Get-IniBool $cfg 'Setting' 'inject_css' $true
    $controls.ChkInjectThemeJs.IsChecked        = Get-IniBool $cfg 'Setting' 'inject_theme_js' $true
    $controls.ChkReplaceColors.IsChecked        = Get-IniBool $cfg 'Setting' 'replace_colors' $true
    $controls.ChkOverwriteAssets.IsChecked      = Get-IniBool $cfg 'Setting' 'overwrite_assets' $false
    $controls.ChkAlwaysDevtools.IsChecked       = Get-IniBool $cfg 'Setting' 'always_enable_devtools' $false
    $controls.ChkCheckUpdate.IsChecked          = Get-IniBool $cfg 'Setting' 'check_spicetify_update' $true

    $controls.TxtLaunchFlags.Text = Get-IniValue $cfg 'Setting' 'spotify_launch_flags' ''
    $controls.TxtSpotifyPath.Text = Get-IniValue $cfg 'Setting' 'spotify_path' (Split-Path -Parent $paths.SpotifyExe)
    $controls.TxtPrefsPath.Text   = Get-IniValue $cfg 'Setting' 'prefs_path' (Join-Path (Split-Path -Parent $paths.SpotifyExe) 'prefs')

    # Themes
    $script:ThemeCatalog = @(Get-AvailableThemes)
    $controls.CmbTheme.Items.Clear()
    foreach ($t in $script:ThemeCatalog) {
        $controls.CmbTheme.Items.Add($t.Name) | Out-Null
    }
    $currentTheme  = Get-IniValue $cfg 'Setting' 'current_theme' 'marketplace'
    $currentScheme = Get-IniValue $cfg 'Setting' 'color_scheme' ''
    if ($currentTheme -and ($controls.CmbTheme.Items -notcontains $currentTheme)) {
        $controls.CmbTheme.Items.Add($currentTheme) | Out-Null
    }
    $controls.CmbTheme.SelectedItem = $currentTheme
    Update-ColorSchemeDropdown -ThemeName $currentTheme -SelectedScheme $currentScheme

    Populate-ExtensionsAndApps -Config $cfg
    Write-UiLog "Loaded configuration from $($paths.ConfigPath)"
}

function Save-UiToConfig {
    $paths = Get-SpotifyPaths
    $cfg = Read-IniConfig -Path $paths.ConfigPath

    foreach ($sec in @('Setting', 'Preprocesses', 'AdditionalOptions')) {
        if (-not $cfg.Contains($sec)) { $cfg[$sec] = [ordered]@{} }
    }

    $toBit = { param($val) if ($val -eq $true) { '1' } else { '0' } }

    $cfg['AdditionalOptions']['experimental_features'] = & $toBit $controls.ChkExperimentalFeatures.IsChecked
    $cfg['AdditionalOptions']['home_config']           = & $toBit $controls.ChkHomeConfig.IsChecked
    $cfg['AdditionalOptions']['sidebar_config']        = & $toBit $controls.ChkSidebarConfig.IsChecked

    $cfg['Preprocesses']['disable_sentry']             = & $toBit $controls.ChkDisableSentry.IsChecked
    $cfg['Preprocesses']['disable_ui_logging']         = & $toBit $controls.ChkDisableUiLogging.IsChecked
    $cfg['Preprocesses']['remove_rtl_rule']            = & $toBit $controls.ChkRemoveRtlRule.IsChecked
    $cfg['Preprocesses']['expose_apis']                = & $toBit $controls.ChkExposeApis.IsChecked

    $cfg['Setting']['inject_css']                      = & $toBit $controls.ChkInjectCss.IsChecked
    $cfg['Setting']['inject_theme_js']                 = & $toBit $controls.ChkInjectThemeJs.IsChecked
    $cfg['Setting']['replace_colors']                  = & $toBit $controls.ChkReplaceColors.IsChecked
    $cfg['Setting']['overwrite_assets']                = & $toBit $controls.ChkOverwriteAssets.IsChecked
    $cfg['Setting']['always_enable_devtools']          = & $toBit $controls.ChkAlwaysDevtools.IsChecked
    $cfg['Setting']['check_spicetify_update']          = & $toBit $controls.ChkCheckUpdate.IsChecked

    $cfg['Setting']['current_theme']                   = [string]$controls.CmbTheme.SelectedItem
    $cfg['Setting']['color_scheme']                    = $controls.CmbColorScheme.Text.Trim()
    $cfg['Setting']['spotify_launch_flags']            = $controls.TxtLaunchFlags.Text.Trim()
    $cfg['Setting']['spotify_path']                    = $controls.TxtSpotifyPath.Text.Trim()
    $cfg['Setting']['prefs_path']                      = $controls.TxtPrefsPath.Text.Trim()

    $selectedExts = @($script:ExtensionCheckboxes | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag.FileName })
    $selectedApps = @($script:CustomAppCheckboxes | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag.FolderName })

    $cfg['AdditionalOptions']['extensions']  = ($selectedExts -join '|')
    $cfg['AdditionalOptions']['custom_apps'] = ($selectedApps -join '|')

    Save-IniConfig -Path $paths.ConfigPath -Sections $cfg
    Write-UiLog "Saved configuration to $($paths.ConfigPath)"
}

function Run-SafeAction {
    param([scriptblock]$Action)
    try {
        $window.Cursor = [Windows.Input.Cursors]::Wait
        & $Action
    }
    catch {
        $errMsg = $_.Exception.Message
        Write-UiLog "ERROR: $errMsg"
        [Windows.MessageBox]::Show($errMsg, 'Spotify Control Center', 'OK', 'Error') | Out-Null
    }
    finally {
        $window.Cursor = [Windows.Input.Cursors]::Arrow
    }
}

# Event bindings
$controls.CmbTheme.Add_SelectionChanged({
    $sel = [string]$controls.CmbTheme.SelectedItem
    if ($sel) {
        Update-ColorSchemeDropdown -ThemeName $sel -SelectedScheme ''
    }
})

$controls.TxtFilterExtensions.Add_TextChanged({
    $q = $controls.TxtFilterExtensions.Text.Trim().ToLowerInvariant()
    foreach ($cb in $script:ExtensionCheckboxes) {
        $item = $cb.Tag
        $match = [string]::IsNullOrEmpty($q) -or
                 $item.DisplayName.ToLowerInvariant().Contains($q) -or
                 $item.FileName.ToLowerInvariant().Contains($q) -or
                 $item.Description.ToLowerInvariant().Contains($q)
        $cb.Visibility = if ($match) { 'Visible' } else { 'Collapsed' }
    }
})

$controls.BtnSelectAllExt.Add_Click({
    foreach ($cb in $script:ExtensionCheckboxes) {
        if ($cb.Visibility -eq 'Visible') { $cb.IsChecked = $true }
    }
})

$controls.BtnClearAllExt.Add_Click({
    foreach ($cb in $script:ExtensionCheckboxes) {
        if ($cb.Visibility -eq 'Visible') { $cb.IsChecked = $false }
    }
})

$appendFlag = {
    param([string]$Flag)
    $existing = @($controls.TxtLaunchFlags.Text -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    if ($existing -notcontains $Flag) {
        $existing += $Flag
        $controls.TxtLaunchFlags.Text = ($existing -join '|')
    }
}
$controls.BtnFlagMinimized.Add_Click({ & $appendFlag '--minimized' })
$controls.BtnFlagDisableGpu.Add_Click({ & $appendFlag '--disable-gpu' })
$controls.BtnFlagScale1.Add_Click({ & $appendFlag '--force-device-scale-factor=1' })
$controls.BtnFlagClear.Add_Click({ $controls.TxtLaunchFlags.Text = '' })

# Presets
$controls.BtnPresetRecommended.Add_Click({
    $controls.ChkExperimentalFeatures.IsChecked = $true
    $controls.ChkHomeConfig.IsChecked           = $true
    $controls.ChkSidebarConfig.IsChecked        = $true
    $controls.ChkDisableSentry.IsChecked        = $true
    $controls.ChkDisableUiLogging.IsChecked     = $true
    $controls.ChkRemoveRtlRule.IsChecked        = $false
    $controls.ChkExposeApis.IsChecked           = $true
    $controls.ChkInjectCss.IsChecked            = $true
    $controls.ChkInjectThemeJs.IsChecked        = $true
    $controls.ChkReplaceColors.IsChecked        = $true
    Write-UiLog 'Applied "Recommended" preset in UI. Click "Save & Apply" to activate.'
})

$controls.BtnPresetPrivacy.Add_Click({
    $controls.ChkDisableSentry.IsChecked    = $true
    $controls.ChkDisableUiLogging.IsChecked = $true
    $controls.ChkExposeApis.IsChecked       = $true
    $controls.ChkCheckUpdate.IsChecked      = $false
    Write-UiLog 'Applied "Max Privacy" preset in UI. Click "Save & Apply" to activate.'
})

$controls.BtnPresetHebrewSafe.Add_Click({
    $controls.ChkRemoveRtlRule.IsChecked        = $false
    $controls.ChkExperimentalFeatures.IsChecked = $true
    $controls.ChkHomeConfig.IsChecked           = $true
    $controls.ChkSidebarConfig.IsChecked        = $true
    Write-UiLog 'Applied "Hebrew RTL-Safe" preset (remove_rtl_rule = OFF).'
})

# Core & Engine Actions
$controls.BtnInstallEngine.Add_Click({
    Run-SafeAction {
        Install-CoreEngine -OnLog { param($m) Write-UiLog $m }
        Load-StateToUi
    }
})

$controls.BtnInstallMarket.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Install-MarketplaceApp -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m }
        Load-StateToUi
    }
})

$controls.BtnBackupApply.Add_Click({
    Run-SafeAction {
        Save-UiToConfig
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        $res = Invoke-EngineAction -Arguments @('backup', 'apply') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m }
        if (-not $res.Success) { throw "Backup & Apply exited with code $($res.ExitCode)" }
    }
})

$controls.BtnRefresh.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Invoke-EngineAction -Arguments @('refresh', '-e', '-a') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
    }
})

$controls.BtnEnableDevTools.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Invoke-EngineAction -Arguments @('enable-devtools') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
    }
})

$controls.BtnBlockUpdates.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Invoke-EngineAction -Arguments @('spotify-updates', 'block') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
    }
})

$controls.BtnUnblockUpdates.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Invoke-EngineAction -Arguments @('spotify-updates', 'unblock') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
    }
})

$controls.BtnRestartSpotify.Add_Click({
    Run-SafeAction {
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        Invoke-EngineAction -Arguments @('restart') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
    }
})

$controls.BtnOpenConfigDir.Add_Click({
    $paths = Get-SpotifyPaths
    if (Test-Path -LiteralPath $paths.UserDataDir) {
        Start-Process explorer.exe $paths.UserDataDir
    }
})

$controls.BtnRestoreSpotify.Add_Click({
    $confirm = [Windows.MessageBox]::Show('Restore Spotify back to its original unpatched state?', 'Confirm Restore', 'YesNo', 'Question')
    if ($confirm -eq 'Yes') {
        Run-SafeAction {
            $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
            Invoke-EngineAction -Arguments @('restore') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
        }
    }
})

$controls.BtnClearBackup.Add_Click({
    $confirm = [Windows.MessageBox]::Show('Clear saved backup files?', 'Confirm Clear', 'YesNo', 'Warning')
    if ($confirm -eq 'Yes') {
        Run-SafeAction {
            $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
            Invoke-EngineAction -Arguments @('clear') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m } | Out-Null
        }
    }
})

$controls.BtnClearLog.Add_Click({ $controls.TxtLog.Clear() })
$controls.BtnReload.Add_Click({ Run-SafeAction { Load-StateToUi } })
$controls.BtnSaveOnly.Add_Click({
    Run-SafeAction {
        Save-UiToConfig
        [Windows.MessageBox]::Show('ההגדרות נשמרו לקובץ הקונפיג בהצלחה!', 'Spotify Control Center', 'OK', 'Information') | Out-Null
    }
})
$controls.BtnSaveApply.Add_Click({
    Run-SafeAction {
        Save-UiToConfig
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        $res = Invoke-EngineAction -Arguments @('apply') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m }
        if (-not $res.Success) { throw "Apply exited with code $($res.ExitCode). If Spotify updated, click 'Backup & Apply'. If running as Admin, launch normally or enable Bypass Admin." }
        [Windows.MessageBox]::Show('ההגדרות נשמרו והוחלו על Spotify בהצלחה!', 'Spotify Control Center', 'OK', 'Information') | Out-Null
    }
})

# Initialize UI on startup
Load-StateToUi
$window.ShowDialog() | Out-Null
