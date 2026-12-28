<# :
@echo off
set "__SCC_SELF=%~f0"
set "__SCC_ARG=%~1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -Command "& ([ScriptBlock]::Create([System.IO.File]::ReadAllText($env:__SCC_SELF, [System.Text.Encoding]::UTF8))) -NoGui:($env:__SCC_ARG -eq '-NoGui')"
exit /b %ERRORLEVEL%
#>
param([switch]$NoGui)
Set-StrictMode -Version Latest

try {
    if (-not $NoGui -and ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA)) {
        if ($PSCommandPath) {
            Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"' + $PSCommandPath + '"'))
            return
        }
        throw 'WPF UI requires STA mode. Launch powershell.exe with -STA.'
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
<#
.SYNOPSIS
    Original, self-contained management engine for Spotify customization options.
    Replaces remote iex installer scripts with transparent local logic and direct config management.
#>

Set-StrictMode -Version Latest

function Get-SpotifyPaths {
    [CmdletBinding()]
    param()

    $localEngineDir = Join-Path $env:LOCALAPPDATA 'spicetify'
    $userDataDir    = Join-Path $env:APPDATA 'spicetify'
    $engineExe      = Join-Path $localEngineDir 'spicetify.exe'
    if (-not (Test-Path -LiteralPath $engineExe -PathType Leaf)) {
        $cmd = Get-Command -Name 'spicetify' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { $engineExe = $cmd.Source } else { $engineExe = $null }
    }

    $configPath = Join-Path $userDataDir 'config-xpui.ini'
    $spotifyExe = Join-Path $env:APPDATA 'Spotify\Spotify.exe'
    $msStoreSpotify = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps') -Filter 'Spotify.exe' -ErrorAction SilentlyContinue | Select-Object -First 1

    $currentUser = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $isAdmin = $currentUser.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    return [PSCustomObject]@{
        LocalEngineDir  = $localEngineDir
        UserDataDir     = $userDataDir
        EngineExe       = $engineExe
        IsEngineReady   = [bool]$engineExe
        ConfigPath      = $configPath
        HasConfig       = (Test-Path -LiteralPath $configPath -PathType Leaf)
        SpotifyExe      = $spotifyExe
        HasDesktopApp   = (Test-Path -LiteralPath $spotifyExe -PathType Leaf)
        HasStoreApp     = [bool]$msStoreSpotify
        HasMarketplace  = (Test-Path -LiteralPath (Join-Path $userDataDir 'CustomApps\marketplace') -PathType Container)
        IsAdmin         = $isAdmin
    }
}

function Read-IniConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $sections = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $sections
    }

    $currentSection = ''
    foreach ($rawLine in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith(';') -or $line.StartsWith('#')) {
            continue
        }
        if ($line -match '^\[(.+)\]$') {
            $currentSection = $Matches[1].Trim()
            if (-not $sections.Contains($currentSection)) {
                $sections[$currentSection] = [ordered]@{}
            }
            continue
        }
        if ($line -match '^([^=]+?)=(.*)$') {
            $key = $Matches[1].Trim()
            $val = $Matches[2].Trim()
            if (-not $sections.Contains($currentSection)) {
                $sections[$currentSection] = [ordered]@{}
            }
            $sections[$currentSection][$key] = $val
        }
    }
    return $sections
}

function Save-IniConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Sections
    )

    $parent = Split-Path -Path $Path -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -Path $parent -ItemType Directory -Force | Out-Null
    }

    # Preserve existing ordering and comments outside edited keys when file exists
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $existingLines = Get-Content -LiteralPath $Path -Encoding UTF8
        $output = New-Object System.Collections.Generic.List[string]
        $writtenKeys = @{}
        $currentSection = ''

        $flushSectionExtras = {
            param([string]$SecName)
            if ($SecName -and $Sections.Contains($SecName)) {
                foreach ($k in $Sections[$SecName].Keys) {
                    $fullKey = "$SecName::$k"
                    if (-not $writtenKeys.ContainsKey($fullKey)) {
                        $output.Add(("{0,-22} = {1}" -f $k, $Sections[$SecName][$k]))
                        $writtenKeys[$fullKey] = $true
                    }
                }
            }
        }

        foreach ($rawLine in $existingLines) {
            $trimmed = $rawLine.Trim()
            if ($trimmed -match '^\[(.+)\]$') {
                & $flushSectionExtras $currentSection
                $currentSection = $Matches[1].Trim()
                $output.Add($rawLine)
                continue
            }
            if ($trimmed -and -not $trimmed.StartsWith(';') -and -not $trimmed.StartsWith('#') -and ($trimmed -match '^([^=]+?)=(.*)$')) {
                $k = $Matches[1].Trim()
                if ($currentSection -and $Sections.Contains($currentSection) -and $Sections[$currentSection].Contains($k)) {
                    $output.Add(("{0,-22} = {1}" -f $k, $Sections[$currentSection][$k]))
                    $writtenKeys["$currentSection::$k"] = $true
                    continue
                }
            }
            $output.Add($rawLine)
        }
        & $flushSectionExtras $currentSection

        # Append any brand-new sections
        foreach ($sec in $Sections.Keys) {
            $hasAny = $false
            foreach ($k in $Sections[$sec].Keys) {
                if (-not $writtenKeys.ContainsKey("$sec::$k")) {
                    if (-not $hasAny) {
                        $output.Add('')
                        $output.Add("[$sec]")
                        $hasAny = $true
                    }
                    $output.Add(("{0,-22} = {1}" -f $k, $Sections[$sec][$k]))
                }
            }
        }

        Set-Content -LiteralPath $Path -Value $output -Encoding UTF8
        return
    }

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($sec in $Sections.Keys) {
        $lines.Add("[$sec]")
        foreach ($k in $Sections[$sec].Keys) {
            $lines.Add(("{0,-22} = {1}" -f $k, $Sections[$sec][$k]))
        }
        $lines.Add('')
    }
    Set-Content -LiteralPath $Path -Value $lines -Encoding UTF8
}

function Get-IniBool {
    param(
        [System.Collections.IDictionary]$Sections,
        [string]$Section,
        [string]$Key,
        [bool]$Default = $false
    )
    if ($Sections.Contains($Section) -and $Sections[$Section].Contains($Key)) {
        return ($Sections[$Section][$Key] -eq '1' -or $Sections[$Section][$Key] -eq 'true')
    }
    return $Default
}

function Get-IniValue {
    param(
        [System.Collections.IDictionary]$Sections,
        [string]$Section,
        [string]$Key,
        [string]$Default = ''
    )
    if ($Sections.Contains($Section) -and $Sections[$Section].Contains($Key)) {
        return [string]$Sections[$Section][$Key]
    }
    return $Default
}

function Get-IniList {
    param(
        [System.Collections.IDictionary]$Sections,
        [string]$Section,
        [string]$Key
    )
    $raw = Get-IniValue -Sections $Sections -Section $Section -Key $Key -Default ''
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    return @($raw -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Parse-JsHeaderMetadata {
    param([string]$FilePath)

    $name = [System.IO.Path]::GetFileNameWithoutExtension($FilePath)
    $desc = ''
    $author = ''
    foreach ($line in (Get-Content -LiteralPath $FilePath -TotalCount 20 -ErrorAction SilentlyContinue)) {
        if ($line -match '^\s*//\s*NAME:\s*(.+)$') { $name = $Matches[1].Trim() }
        elseif ($line -match '^\s*//\s*DESCRIPTION:\s*(.+)$') { $desc = $Matches[1].Trim() }
        elseif ($line -match '^\s*//\s*AUTHORS?:\s*(.+)$') { $author = $Matches[1].Trim() }
    }
    return [PSCustomObject]@{
        Name        = $name
        Description = $desc
        Author      = $author
    }
}

function Get-AvailableExtensions {
    [CmdletBinding()]
    param(
        [string[]]$ActiveExtensions = @()
    )

    $paths = Get-SpotifyPaths
    $dirs = @(
        @{ Path = (Join-Path $paths.UserDataDir 'Extensions');    Source = 'User' },
        @{ Path = (Join-Path $paths.LocalEngineDir 'Extensions'); Source = 'Built-in' }
    )

    $seen = @{}
    $items = New-Object System.Collections.Generic.List[object]

    foreach ($entry in $dirs) {
        if (-not (Test-Path -LiteralPath $entry.Path -PathType Container)) { continue }
        foreach ($file in (Get-ChildItem -LiteralPath $entry.Path -Filter '*.js' -File | Sort-Object Name)) {
            if ($seen.ContainsKey($file.Name)) { continue }
            $seen[$file.Name] = $true
            $meta = Parse-JsHeaderMetadata -FilePath $file.FullName
            $items.Add([PSCustomObject]@{
                FileName    = $file.Name
                DisplayName = $meta.Name
                Description = if ($meta.Description) { $meta.Description } else { 'Custom Spotify JavaScript extension' }
                Source      = $entry.Source
                FullPath    = $file.FullName
                Enabled     = ($ActiveExtensions -contains $file.Name)
            })
        }
    }
    return $items
}

function Get-AvailableCustomApps {
    [CmdletBinding()]
    param(
        [string[]]$ActiveApps = @()
    )

    $paths = Get-SpotifyPaths
    $dirs = @(
        @{ Path = (Join-Path $paths.UserDataDir 'CustomApps');    Source = 'User' },
        @{ Path = (Join-Path $paths.LocalEngineDir 'CustomApps'); Source = 'Built-in' }
    )

    $descriptions = @{
        'marketplace'  = 'Browse and install themes, extensions, and snippets directly inside Spotify.'
        'lyrics-plus'  = 'Full-screen synchronized lyrics app with multiple lyric providers.'
        'new-releases' = 'Track new music and podcast releases from artists you follow.'
        'reddit'       = 'Browse music subreddits and play shared tracks directly inside Spotify.'
    }

    $seen = @{}
    $items = New-Object System.Collections.Generic.List[object]

    foreach ($entry in $dirs) {
        if (-not (Test-Path -LiteralPath $entry.Path -PathType Container)) { continue }
        foreach ($dir in (Get-ChildItem -LiteralPath $entry.Path -Directory | Sort-Object Name)) {
            if ($seen.ContainsKey($dir.Name)) { continue }
            $seen[$dir.Name] = $true
            $desc = if ($descriptions.ContainsKey($dir.Name)) { $descriptions[$dir.Name] } else { 'Custom Spotify sidebar application' }
            $items.Add([PSCustomObject]@{
                FolderName  = $dir.Name
                Description = $desc
                Source      = $entry.Source
                FullPath    = $dir.FullName
                Enabled     = ($ActiveApps -contains $dir.Name)
            })
        }
    }
    return $items
}

function Get-AvailableThemes {
    [CmdletBinding()]
    param()

    $paths = Get-SpotifyPaths
    $dirs = @(
        (Join-Path $paths.UserDataDir 'Themes'),
        (Join-Path $paths.LocalEngineDir 'Themes')
    )

    $seen = @{}
    $themes = New-Object System.Collections.Generic.List[object]

    foreach ($root in $dirs) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        foreach ($dir in (Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name)) {
            if ($seen.ContainsKey($dir.Name)) { continue }
            $seen[$dir.Name] = $true
            $colorIni = Join-Path $dir.FullName 'color.ini'
            $schemes = New-Object System.Collections.Generic.List[string]
            if (Test-Path -LiteralPath $colorIni -PathType Leaf) {
                foreach ($line in (Get-Content -LiteralPath $colorIni -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                    if ($line.Trim() -match '^\[(.+)\]$') {
                        $schemes.Add($Matches[1].Trim())
                    }
                }
            }
            $themes.Add([PSCustomObject]@{
                Name    = $dir.Name
                Path    = $dir.FullName
                Schemes = @($schemes)
            })
        }
    }
    return $themes
}

function Install-CoreEngine {
    <#
    .SYNOPSIS
        Original PowerShell installer for the patching engine binary (replaces remote install.ps1 | iex).
    #>
    [CmdletBinding()]
    param(
        [string]$Version = '',
        [scriptblock]$OnLog = { param($msg) Write-Host $msg }
    )

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $paths = Get-SpotifyPaths

    $arch = switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { 'x32' }
    }

    if ([string]::IsNullOrWhiteSpace($Version)) {
        & $OnLog 'Querying latest release metadata from GitHub...'
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/spicetify/cli/releases/latest' -UseBasicParsing
        $Version = ($release.tag_name -replace '^v', '')
    }
    elseif ($Version -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid version format '$Version'. Expected semantic version like 2.46.7."
    }

    $zipUrl  = "https://github.com/spicetify/cli/releases/download/v$Version/spicetify-$Version-windows-$arch.zip"
    $tempZip = Join-Path ([System.IO.Path]::GetTempPath()) "spotify_engine_$Version.zip"

    try {
        & $OnLog "Downloading engine v$Version ($arch)..."
        Invoke-WebRequest -Uri $zipUrl -UseBasicParsing -OutFile $tempZip

        if (-not (Test-Path -LiteralPath $paths.LocalEngineDir -PathType Container)) {
            New-Item -Path $paths.LocalEngineDir -ItemType Directory -Force | Out-Null
        }

        & $OnLog "Extracting to $($paths.LocalEngineDir)..."
        Expand-Archive -Path $tempZip -DestinationPath $paths.LocalEngineDir -Force

        # Update User PATH cleanly
        $userPath = [Environment]::GetEnvironmentVariable('PATH', [EnvironmentVariableTarget]::User)
        $segments = @($userPath -split ';' | Where-Object { $_ -and ($_ -ne "$HOME\spicetify-cli") })
        if ($segments -notcontains $paths.LocalEngineDir) {
            $segments += $paths.LocalEngineDir
            [Environment]::SetEnvironmentVariable('PATH', ($segments -join ';'), [EnvironmentVariableTarget]::User)
        }
        if (($env:PATH -split ';') -notcontains $paths.LocalEngineDir) {
            $env:PATH = "$env:PATH;$($paths.LocalEngineDir)"
        }

        & $OnLog "Engine v$Version installed successfully."
    }
    finally {
        Remove-Item -LiteralPath $tempZip -Force -ErrorAction SilentlyContinue
    }
}

function Install-MarketplaceApp {
    <#
    .SYNOPSIS
        Original PowerShell installer for Spicetify Marketplace (replaces remote marketplace install.ps1 | iex).
    #>
    [CmdletBinding()]
    param(
        [switch]$SetAsCurrentTheme,
        [switch]$BypassAdmin,
        [scriptblock]$OnLog = { param($msg) Write-Host $msg }
    )

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $paths = Get-SpotifyPaths
    if (-not $paths.IsEngineReady) {
        throw 'Core engine is not installed yet. Install the Core Engine first.'
    }

    $marketAppDir   = Join-Path $paths.UserDataDir 'CustomApps\marketplace'
    $marketThemeDir = Join-Path $paths.UserDataDir 'Themes\marketplace'
    $tempZip        = Join-Path ([System.IO.Path]::GetTempPath()) 'spicetify_marketplace_pkg.zip'

    try {
        Remove-Item -LiteralPath $marketAppDir, $marketThemeDir -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path $marketAppDir, $marketThemeDir -ItemType Directory -Force | Out-Null

        & $OnLog 'Downloading Marketplace package...'
        Invoke-WebRequest -Uri 'https://github.com/spicetify/marketplace/releases/latest/download/marketplace.zip' -UseBasicParsing -OutFile $tempZip

        & $OnLog 'Extracting Marketplace files...'
        Expand-Archive -Path $tempZip -DestinationPath $marketAppDir -Force
        $distDir = Join-Path $marketAppDir 'marketplace-dist'
        if (Test-Path -LiteralPath $distDir -PathType Container) {
            Get-ChildItem -LiteralPath $distDir | Move-Item -Destination $marketAppDir -Force
            Remove-Item -LiteralPath $distDir -Force -Recurse -ErrorAction SilentlyContinue
        }

        & $OnLog 'Downloading Marketplace placeholder color.ini...'
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/spicetify/marketplace/main/resources/color.ini' -UseBasicParsing -OutFile (Join-Path $marketThemeDir 'color.ini')

        # Update config-xpui.ini directly
        $cfg = Read-IniConfig -Path $paths.ConfigPath
        if (-not $cfg.Contains('Setting')) { $cfg['Setting'] = [ordered]@{} }
        if (-not $cfg.Contains('AdditionalOptions')) { $cfg['AdditionalOptions'] = [ordered]@{} }

        $apps = New-Object System.Collections.Generic.List[string]
        foreach ($a in (Get-IniList -Sections $cfg -Section 'AdditionalOptions' -Key 'custom_apps')) {
            if ($a -ne 'spicetify-marketplace' -and $a -ne 'marketplace') {
                $apps.Add($a)
            }
        }
        $apps.Add('marketplace')
        $cfg['AdditionalOptions']['custom_apps'] = ($apps -join '|')
        $cfg['Setting']['inject_css'] = '1'
        $cfg['Setting']['replace_colors'] = '1'
        if ($SetAsCurrentTheme -or [string]::IsNullOrWhiteSpace((Get-IniValue -Sections $cfg -Section 'Setting' -Key 'current_theme'))) {
            $cfg['Setting']['current_theme'] = 'marketplace'
        }
        Save-IniConfig -Path $paths.ConfigPath -Sections $cfg

        & $OnLog 'Running backup and apply...'
        Invoke-EngineAction -Arguments @('backup', 'apply') -BypassAdmin:$BypassAdmin -OnLog $OnLog | Out-Null
        & $OnLog 'Marketplace installed and applied!'
    }
    finally {
        Remove-Item -LiteralPath $tempZip -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-EngineAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [switch]$BypassAdmin,
        [scriptblock]$OnLog = { param($msg) Write-Host $msg }
    )

    $paths = Get-SpotifyPaths
    if (-not $paths.IsEngineReady) {
        throw 'Core engine executable not found. Click "Install / Update Engine" first.'
    }

    $finalArgs = @()
    if ($BypassAdmin) {
        $finalArgs += '--bypass-admin'
    }
    $finalArgs += $Arguments

    & $OnLog ("> spicetify " + ($finalArgs -join ' '))
    $output = & $paths.EngineExe @finalArgs 2>&1
    $exitCode = $LASTEXITCODE
    foreach ($line in $output) {
        & $OnLog ([string]$line)
    }
    return [PSCustomObject]@{
        ExitCode = $exitCode
        Success  = ($exitCode -eq 0)
        Output   = ($output | Out-String).Trim()
    }
}

$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Spotify Control Center"
        Width="980" Height="720"
        MinWidth="860" MinHeight="620"
        WindowStartupLocation="CenterScreen"
        Background="#121212"
        Foreground="#F3F4F6"
        FontFamily="Segoe UI">

    <Window.Resources>
        <Style TargetType="Button" x:Key="PrimaryBtn">
            <Setter Property="Background" Value="#1DB954"/>
            <Setter Property="Foreground" Value="#0A0A0A"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="14,8"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1ED760"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="Button" x:Key="SecondaryBtn">
            <Setter Property="Background" Value="#262626"/>
            <Setter Property="Foreground" Value="#F3F4F6"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="12,8"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="BorderBrush" Value="#3A3A3A"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#333333"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="Button" x:Key="DangerBtn">
            <Setter Property="Background" Value="#3B1D22"/>
            <Setter Property="Foreground" Value="#FCA5A5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="12,8"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="BorderBrush" Value="#7F1D1D"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#5C242C"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="TabControl">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
        </Style>

        <Style TargetType="TabItem">
            <Setter Property="Foreground" Value="#9CA3AF"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="14,9"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabItem">
                        <Border x:Name="TabBd" Background="{TemplateBinding Background}" CornerRadius="8,8,0,0" Padding="{TemplateBinding Padding}" Margin="0,0,6,0">
                            <ContentPresenter ContentSource="Header" VerticalAlignment="Center" HorizontalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="TabBd" Property="Background" Value="#1E1E1E"/>
                                <Setter Property="Foreground" Value="#1DB954"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="CheckBox" x:Key="DarkCheck">
            <Setter Property="Foreground" Value="#F3F4F6"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <Style TargetType="Border" x:Key="CardStyle">
            <Setter Property="Background" Value="#181818"/>
            <Setter Property="BorderBrush" Value="#2A2A2A"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="10"/>
            <Setter Property="Padding" Value="16"/>
            <Setter Property="Margin" Value="0,0,0,12"/>
        </Style>
    </Window.Resources>

    <Grid Margin="18">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Header & Status Badges -->
        <Border Grid.Row="0" Background="#181818" BorderBrush="#2A2A2A" BorderThickness="1" CornerRadius="10" Padding="16" Margin="0,0,0,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0">
                    <TextBlock Text="Spotify Control Center" FontSize="22" FontWeight="Bold" Foreground="#1DB954"/>
                    <TextBlock Text="&#x05E0;&#x05D9;&#x05D4;&#x05D5;&#x05DC; &#x05D2;&#x05E8;&#x05E4;&#x05D9; &#x05E4;&#x05E9;&#x05D5;&#x05D8; &#x05E9;&#x05DC; &#x05DB;&#x05DC; &#x05D4;&#x05D4;&#x05D2;&#x05D3;&#x05E8;&#x05D5;&#x05EA; &#x05D4;&#x05E0;&#x05E1;&#x05EA;&#x05E8;&#x05D5;&#x05EA;, &#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D5;&#x05EA;, &#x05E2;&#x05E8;&#x05DB;&#x05D5;&#x05EA; &#x05E0;&#x05D5;&#x05E9;&#x05D0; &#x05D5;&#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA; &#x05D1;&#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9;" FontSize="12.5" Foreground="#A1A1AA" Margin="0,2,0,0"/>
                </StackPanel>
                <WrapPanel Grid.Column="1" VerticalAlignment="Center" ItemHeight="28">
                    <Border x:Name="BadgeEngine" Background="#222222" CornerRadius="6" Padding="10,4" Margin="4,0">
                        <TextBlock x:Name="TxtEngineStatus" Text="Engine: Checking..." FontSize="12" VerticalAlignment="Center" Foreground="#D1D5DB"/>
                    </Border>
                    <Border x:Name="BadgeMarket" Background="#222222" CornerRadius="6" Padding="10,4" Margin="4,0">
                        <TextBlock x:Name="TxtMarketStatus" Text="Marketplace: ..." FontSize="12" VerticalAlignment="Center" Foreground="#D1D5DB"/>
                    </Border>
                    <Border x:Name="BadgeAdmin" Background="#222222" CornerRadius="6" Padding="10,4" Margin="4,0" Visibility="Collapsed">
                        <TextBlock x:Name="TxtAdminStatus" Text="Admin Mode Warning" FontSize="12" VerticalAlignment="Center" Foreground="#FBBF24"/>
                    </Border>
                </WrapPanel>
            </Grid>
        </Border>

        <!-- Main Tabs -->
        <TabControl Grid.Row="1" x:Name="MainTabs">
            <!-- TAB 1: Dashboard & Installer -->
            <TabItem Header="&#x05D4;&#x05EA;&#x05E7;&#x05E0;&#x05D4; &#x05D5;&#x05E4;&#x05E2;&#x05D5;&#x05DC;&#x05D5;&#x05EA; (Setup)">
                <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="4,10,8,4">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05D4;&#x05EA;&#x05E7;&#x05E0;&#x05D4; &#x05D5;&#x05E2;&#x05D3;&#x05DB;&#x05D5;&#x05DF; (Installer &amp; Marketplace)" FontSize="15" FontWeight="Bold" Foreground="#FFFFFF"/>
                                <TextBlock Text="&#x05DE;&#x05D7;&#x05DC;&#x05D9;&#x05E3; &#x05D0;&#x05EA; &#x05E4;&#x05E7;&#x05D5;&#x05D3;&#x05EA; &#x05D4;-PowerShell &#x05D4;&#x05D7;&#x05D9;&#x05E6;&#x05D5;&#x05E0;&#x05D9;&#x05EA; &#x05D1;&#x05E7;&#x05D5;&#x05D3; &#x05DE;&#x05E7;&#x05D5;&#x05E8;&#x05D9; &#x05D5;&#x05DE;&#x05D0;&#x05D5;&#x05D1;&#x05D8;&#x05D7; &#x05D1;&#x05DC;&#x05D7;&#x05D9;&#x05E6;&#x05EA; &#x05DB;&#x05E4;&#x05EA;&#x05D5;&#x05E8;:" FontSize="12" Foreground="#9CA3AF" Margin="0,3,0,12"/>
                                <WrapPanel>
                                    <Button x:Name="BtnInstallEngine" Content="&#x05D4;&#x05EA;&#x05E7;&#x05DF; / &#x05E2;&#x05D3;&#x05DB;&#x05DF; &#x05DE;&#x05E0;&#x05D5;&#x05E2; (Install Engine)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnInstallMarket" Content="&#x05D4;&#x05EA;&#x05E7;&#x05DF; &#x05D7;&#x05E0;&#x05D5;&#x05EA; &#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D5;&#x05EA; (Install Marketplace)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnBackupApply" Content="&#x05D2;&#x05D9;&#x05D1;&#x05D5;&#x05D9; &#x05D5;&#x05D4;&#x05D7;&#x05DC;&#x05D4; &#x05E8;&#x05D0;&#x05E9;&#x05D5;&#x05E0;&#x05D9;&#x05EA; (Backup &amp; Apply)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnRefresh" Content="&#x05E8;&#x05E2;&#x05E0;&#x05D5;&#x05DF; &#x05DE;&#x05D4;&#x05D9;&#x05E8; (Refresh)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05E4;&#x05E8;&#x05D5;&#x05E4;&#x05D9;&#x05DC;&#x05D9;&#x05DD; &#x05DE;&#x05D5;&#x05DB;&#x05E0;&#x05D9;&#x05DD; &#x05D1;&#x05DC;&#x05D7;&#x05D9;&#x05E6;&#x05D4; &#x05D0;&#x05D7;&#x05EA; (1-Click Presets)" FontSize="15" FontWeight="Bold" Foreground="#FFFFFF"/>
                                <TextBlock Text="&#x05D1;&#x05D7;&#x05E8; &#x05D4;&#x05D2;&#x05D3;&#x05E8;&#x05D4; &#x05DE;&#x05D5;&#x05DB;&#x05E0;&#x05D4; &#x05DE;&#x05E8;&#x05D0;&#x05E9; &#x05DB;&#x05D3;&#x05D9; &#x05DC;&#x05E7;&#x05D1;&#x05D5;&#x05E2; &#x05D0;&#x05EA; &#x05DB;&#x05DC; &#x05D4;&#x05DE;&#x05EA;&#x05D2;&#x05D9;&#x05DD; &#x05D0;&#x05D5;&#x05D8;&#x05D5;&#x05DE;&#x05D8;&#x05D9;&#x05EA; (&#x05E0;&#x05D9;&#x05EA;&#x05DF; &#x05DC;&#x05E2;&#x05E8;&#x05D5;&#x05DA; &#x05D0;&#x05D7;&#x05E8; &#x05DB;&#x05DA;):" FontSize="12" Foreground="#9CA3AF" Margin="0,3,0,12"/>
                                <WrapPanel>
                                    <Button x:Name="BtnPresetRecommended" Content="&#x05DE;&#x05D5;&#x05DE;&#x05DC;&#x05E5; (&#x05DB;&#x05DC; &#x05D4;&#x05E4;&#x05D9;&#x05E6;'&#x05E8;&#x05D9;&#x05DD; + &#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA;)" Style="{StaticResource PrimaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnPresetPrivacy" Content="&#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA; &#x05DE;&#x05E7;&#x05E1;&#x05D9;&#x05DE;&#x05DC;&#x05D9;&#x05EA; + &#x05DC;&#x05DC;&#x05D0; &#x05E1;&#x05E4;&#x05D0;&#x05DE;&#x05D9;&#x05DD;" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnPresetHebrewSafe" Content="&#x05DE;&#x05D5;&#x05EA;&#x05D0;&#x05DD; &#x05DC;&#x05E2;&#x05D1;&#x05E8;&#x05D9;&#x05EA; (&#x05E9;&#x05D5;&#x05DE;&#x05E8; &#x05E2;&#x05DC; RTL)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05E9;&#x05DC;&#x05D9;&#x05D8;&#x05D4; &#x05D1;&#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; (Client Tools &amp; Maintenance)" FontSize="15" FontWeight="Bold" Foreground="#FFFFFF"/>
                                <TextBlock Text="&#x05DB;&#x05DC;&#x05D9;&#x05DD; &#x05DE;&#x05EA;&#x05E7;&#x05D3;&#x05DE;&#x05D9;&#x05DD; &#x05DC;&#x05E9;&#x05DC;&#x05D9;&#x05D8;&#x05D4; &#x05D1;&#x05D0;&#x05E4;&#x05DC;&#x05D9;&#x05E7;&#x05E6;&#x05D9;&#x05D9;&#x05EA; Spotify &#x05E2;&#x05E6;&#x05DE;&#x05D4;:" FontSize="12" Foreground="#9CA3AF" Margin="0,3,0,12"/>
                                <WrapPanel>
                                    <Button x:Name="BtnEnableDevTools" Content="&#x05D4;&#x05E4;&#x05E2;&#x05DC; &#x05DB;&#x05DC;&#x05D9; &#x05DE;&#x05E4;&#x05EA;&#x05D7;&#x05D9;&#x05DD; (DevTools)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnBlockUpdates" Content="&#x05D7;&#x05E1;&#x05D5;&#x05DD; &#x05E2;&#x05D3;&#x05DB;&#x05D5;&#x05E0;&#x05D9;&#x05DD; &#x05D0;&#x05D5;&#x05D8;&#x05D5;&#x05DE;&#x05D8;&#x05D9;&#x05D9;&#x05DD; (Block Updates)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnUnblockUpdates" Content="&#x05D1;&#x05D8;&#x05DC; &#x05D7;&#x05E1;&#x05D9;&#x05DE;&#x05EA; &#x05E2;&#x05D3;&#x05DB;&#x05D5;&#x05E0;&#x05D9;&#x05DD; (Unblock)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnRestartSpotify" Content="&#x05D4;&#x05E4;&#x05E2;&#x05DC; &#x05DE;&#x05D7;&#x05D3;&#x05E9; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; (Restart)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnOpenConfigDir" Content="&#x05E4;&#x05EA;&#x05D7; &#x05EA;&#x05D9;&#x05E7;&#x05D9;&#x05D9;&#x05EA; &#x05E7;&#x05D5;&#x05E0;&#x05E4;&#x05D9;&#x05D2; (Open Folder)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnRestoreSpotify" Content="&#x05E9;&#x05D7;&#x05D6;&#x05E8; &#x05DC;&#x05DE;&#x05E6;&#x05D1; &#x05DE;&#x05E7;&#x05D5;&#x05E8;&#x05D9; (Restore)" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                    <Button x:Name="BtnClearBackup" Content="&#x05E0;&#x05E7;&#x05D4; &#x05D2;&#x05D9;&#x05D1;&#x05D5;&#x05D9;&#x05D9;&#x05DD; (Clear Backup)" Style="{StaticResource DangerBtn}" Margin="0,0,8,8"/>
                                </WrapPanel>
                                <CheckBox x:Name="ChkBypassAdmin" Content="Bypass Admin Check (&#x05DC;&#x05D0; &#x05DE;&#x05D5;&#x05DE;&#x05DC;&#x05E5; &#x2014; &#x05E8;&#x05E7; &#x05D0;&#x05DD; &#x05D4;&#x05D5;&#x05E4;&#x05E2;&#x05DC;&#x05EA; &#x05DB;&#x05DE;&#x05E0;&#x05D4;&#x05DC; &#x05D1;&#x05DE;&#x05D5;&#x05D3;&#x05E2;)" Style="{StaticResource DarkCheck}" Margin="0,6,0,0" Foreground="#FBBF24"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- TAB 2: Spotify Hidden Features & Privacy -->
            <TabItem Header="&#x05D0;&#x05D5;&#x05E4;&#x05E6;&#x05D9;&#x05D5;&#x05EA; &#x05E0;&#x05E1;&#x05EA;&#x05E8;&#x05D5;&#x05EA; &#x05D5;&#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA; (Options)">
                <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="4,10,8,4">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05D0;&#x05D5;&#x05E4;&#x05E6;&#x05D9;&#x05D5;&#x05EA; &#x05E0;&#x05E1;&#x05EA;&#x05E8;&#x05D5;&#x05EA; &#x05D1;&#x05EA;&#x05D5;&#x05DA; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; (Additional Options)" FontSize="15" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,10"/>

                                <CheckBox x:Name="ChkExperimentalFeatures" Style="{StaticResource DarkCheck}" Margin="0,4">
                                    <StackPanel>
                                        <TextBlock Text="Experimental Features (experimental_features)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05E4;&#x05D5;&#x05EA;&#x05D7; &#x05EA;&#x05E4;&#x05E8;&#x05D9;&#x05D8; &#x05E4;&#x05D9;&#x05E6;'&#x05E8;&#x05D9;&#x05DD; &#x05E0;&#x05D9;&#x05E1;&#x05D9;&#x05D5;&#x05E0;&#x05D9;&#x05D9;&#x05DD; &#x05D1;&#x05EA;&#x05E4;&#x05E8;&#x05D9;&#x05D8; &#x05D4;&#x05E4;&#x05E8;&#x05D5;&#x05E4;&#x05D9;&#x05DC; &#x05D1;&#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; &#x2014; &#x05D2;&#x05D9;&#x05E9;&#x05D4; &#x05DC;&#x05E4;&#x05D9;&#x05E6;'&#x05E8;&#x05D9;&#x05DD; &#x05E2;&#x05EA;&#x05D9;&#x05D3;&#x05D9;&#x05D9;&#x05DD; &#x05DC;&#x05E4;&#x05E0;&#x05D9; &#x05DB;&#x05D5;&#x05DC;&#x05DD;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkHomeConfig" Style="{StaticResource DarkCheck}" Margin="0,10,0,4">
                                    <StackPanel>
                                        <TextBlock Text="Home Config Mode (home_config)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05DE;&#x05D0;&#x05E4;&#x05E9;&#x05E8; &#x05DC;&#x05E2;&#x05E8;&#x05D5;&#x05DA;, &#x05DC;&#x05D4;&#x05E1;&#x05EA;&#x05D9;&#x05E8; &#x05D5;&#x05DC;&#x05E1;&#x05D3;&#x05E8; &#x05DE;&#x05D7;&#x05D3;&#x05E9; &#x05D0;&#x05D6;&#x05D5;&#x05E8;&#x05D9;&#x05DD; &#x05D1;&#x05D3;&#x05E3; &#x05D4;&#x05D1;&#x05D9;&#x05EA; (Home) &#x05E9;&#x05DC; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; &#x05D3;&#x05E8;&#x05DA; &#x05EA;&#x05E4;&#x05E8;&#x05D9;&#x05D8; &#x05D4;&#x05E4;&#x05E8;&#x05D5;&#x05E4;&#x05D9;&#x05DC;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkSidebarConfig" Style="{StaticResource DarkCheck}" Margin="0,10,0,4">
                                    <StackPanel>
                                        <TextBlock Text="Sidebar Config Mode (sidebar_config)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05DE;&#x05D0;&#x05E4;&#x05E9;&#x05E8; &#x05DC;&#x05D4;&#x05E6;&#x05DE;&#x05D9;&#x05D3;, &#x05DC;&#x05D4;&#x05E1;&#x05EA;&#x05D9;&#x05E8; &#x05D5;&#x05DC;&#x05E1;&#x05D3;&#x05E8; &#x05DE;&#x05D7;&#x05D3;&#x05E9; &#x05E4;&#x05E8;&#x05D9;&#x05D8;&#x05D9;&#x05DD; &#x05D1;&#x05E1;&#x05E8;&#x05D2;&#x05DC; &#x05D4;&#x05E6;&#x05D3; (Sidebar) &#x05D3;&#x05E8;&#x05DA; &#x05EA;&#x05E4;&#x05E8;&#x05D9;&#x05D8; &#x05D4;&#x05E4;&#x05E8;&#x05D5;&#x05E4;&#x05D9;&#x05DC;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA;, &#x05D1;&#x05D9;&#x05E6;&#x05D5;&#x05E2;&#x05D9;&#x05DD; &#x05D5;&#x05D7;&#x05E1;&#x05D9;&#x05DE;&#x05EA; &#x05DE;&#x05E2;&#x05E7;&#x05D1; (Privacy &amp; Preprocesses)" FontSize="15" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,10"/>

                                <CheckBox x:Name="ChkDisableSentry" Style="{StaticResource DarkCheck}" Margin="0,4">
                                    <StackPanel>
                                        <TextBlock Text="Block Sentry &amp; Qualaroo Telemetry (disable_sentry)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05DE;&#x05D5;&#x05E0;&#x05E2; &#x05DE;&#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; &#x05DC;&#x05E9;&#x05DC;&#x05D5;&#x05D7; &#x05D3;&#x05D5;&#x05D7;&#x05D5;&#x05EA; &#x05E9;&#x05D2;&#x05D9;&#x05D0;&#x05D5;&#x05EA;, &#x05D0;&#x05D6;&#x05D4;&#x05E8;&#x05D5;&#x05EA; &#x05D5;&#x05D8;&#x05DC;&#x05DE;&#x05D8;&#x05E8;&#x05D9;&#x05D4; &#x05D0;&#x05DC; &#x05E9;&#x05E8;&#x05EA;&#x05D9; &#x05D4;&#x05D7;&#x05D1;&#x05E8;&#x05D4;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkDisableUiLogging" Style="{StaticResource DarkCheck}" Margin="0,10,0,4">
                                    <StackPanel>
                                        <TextBlock Text="Disable UI Click &amp; Scroll Tracking (disable_ui_logging)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05DE;&#x05E4;&#x05E1;&#x05D9;&#x05E7; &#x05EA;&#x05D9;&#x05E2;&#x05D5;&#x05D3; &#x05D5;&#x05E9;&#x05DC;&#x05D9;&#x05D7;&#x05D4; &#x05E9;&#x05DC; &#x05DB;&#x05DC; &#x05DC;&#x05D7;&#x05D9;&#x05E6;&#x05D4; &#x05D5;&#x05D2;&#x05DC;&#x05D9;&#x05DC;&#x05D4; &#x05D1;&#x05DE;&#x05DE;&#x05E9;&#x05E7; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; &#x2014; &#x05DE;&#x05E9;&#x05E4;&#x05E8; &#x05E4;&#x05E8;&#x05D8;&#x05D9;&#x05D5;&#x05EA; &#x05D5;&#x05D1;&#x05D9;&#x05E6;&#x05D5;&#x05E2;&#x05D9;&#x05DD;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkRemoveRtlRule" Style="{StaticResource DarkCheck}" Margin="0,10,0,4">
                                    <StackPanel>
                                        <TextBlock Text="Remove RTL CSS Rules (remove_rtl_rule)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05DE;&#x05E1;&#x05D9;&#x05E8; &#x05D7;&#x05D5;&#x05E7;&#x05D9; CSS &#x05DC;&#x05EA;&#x05E6;&#x05D5;&#x05D2;&#x05D4; &#x05DE;&#x05D9;&#x05DE;&#x05D9;&#x05DF;-&#x05DC;&#x05E9;&#x05DE;&#x05D0;&#x05DC; &#x05DC;&#x05D4;&#x05D0;&#x05E6;&#x05EA; &#x05D8;&#x05E2;&#x05D9;&#x05E0;&#x05D4;. (&#x05DC;&#x05DE;&#x05E9;&#x05EA;&#x05DE;&#x05E9;&#x05D9; &#x05E2;&#x05D1;&#x05E8;&#x05D9;&#x05EA;/&#x05E2;&#x05E8;&#x05D1;&#x05D9;&#x05EA; &#x05DE;&#x05D5;&#x05DE;&#x05DC;&#x05E5; &#x05DC;&#x05DB;&#x05D1;&#x05D5;&#x05EA; &#x05D0;&#x05D5;&#x05E4;&#x05E6;&#x05D9;&#x05D4; &#x05D6;&#x05D5;!)" FontSize="11.5" Foreground="#FBBF24"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkExposeApis" Style="{StaticResource DarkCheck}" Margin="0,10,0,4">
                                    <StackPanel>
                                        <TextBlock Text="Expose Internal Spotify APIs (expose_apis)" FontWeight="SemiBold"/>
                                        <TextBlock Text="&#x05D7;&#x05D5;&#x05E9;&#x05E3; &#x05E4;&#x05D5;&#x05E0;&#x05E7;&#x05E6;&#x05D9;&#x05D5;&#x05EA; &#x05E4;&#x05E0;&#x05D9;&#x05DE;&#x05D9;&#x05D5;&#x05EA; &#x05E9;&#x05DC; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; &#x05DB;&#x05D3;&#x05D9; &#x05E9;&#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D5;&#x05EA; &#x05D5;&#x05D0;&#x05E4;&#x05DC;&#x05D9;&#x05E7;&#x05E6;&#x05D9;&#x05D5;&#x05EA; &#x05DE;&#x05D5;&#x05EA;&#x05D0;&#x05DE;&#x05D5;&#x05EA; &#x05D9;&#x05E2;&#x05D1;&#x05D3;&#x05D5; &#x05EA;&#x05E7;&#x05D9;&#x05DF;." FontSize="11.5" Foreground="#9CA3AF"/>
                                    </StackPanel>
                                </CheckBox>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05D4;&#x05D2;&#x05D3;&#x05E8;&#x05D5;&#x05EA; &#x05EA;&#x05E6;&#x05D5;&#x05D2;&#x05D4; &#x05D5;&#x05DE;&#x05E4;&#x05EA;&#x05D7;&#x05D9;&#x05DD; (Theme Injection &amp; DevTools)" FontSize="15" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,10"/>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" Margin="0,0,10,0">
                                        <CheckBox x:Name="ChkInjectCss" Content="Inject Custom CSS (inject_css)" Style="{StaticResource DarkCheck}" Margin="0,4"/>
                                        <CheckBox x:Name="ChkInjectThemeJs" Content="Inject Theme JS (inject_theme_js)" Style="{StaticResource DarkCheck}" Margin="0,8,0,4"/>
                                        <CheckBox x:Name="ChkReplaceColors" Content="Replace UI Colors (replace_colors)" Style="{StaticResource DarkCheck}" Margin="0,8,0,4"/>
                                    </StackPanel>
                                    <StackPanel Grid.Column="1">
                                        <CheckBox x:Name="ChkOverwriteAssets" Content="Overwrite Assets (overwrite_assets)" Style="{StaticResource DarkCheck}" Margin="0,4"/>
                                        <CheckBox x:Name="ChkAlwaysDevtools" Content="Always Enable DevTools (Ctrl+Shift+I)" Style="{StaticResource DarkCheck}" Margin="0,8,0,4"/>
                                        <CheckBox x:Name="ChkCheckUpdate" Content="Check Engine Updates (check_spicetify_update)" Style="{StaticResource DarkCheck}" Margin="0,8,0,4"/>
                                    </StackPanel>
                                </Grid>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- TAB 3: Extensions & Custom Apps -->
            <TabItem Header="&#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D5;&#x05EA; &#x05D5;&#x05D0;&#x05E4;&#x05DC;&#x05D9;&#x05E7;&#x05E6;&#x05D9;&#x05D5;&#x05EA; (Extensions &amp; Apps)">
                <Grid Margin="4,10,4,4">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <Grid Grid.Row="0" Margin="0,0,0,10">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Grid.Column="0" Text="&#x05D7;&#x05D9;&#x05E4;&#x05D5;&#x05E9;:" VerticalAlignment="Center" Foreground="#D1D5DB" Margin="0,0,8,0" FontSize="13"/>
                        <TextBox Grid.Column="1" x:Name="TxtFilterExtensions" Background="#1F1F1F" Foreground="#FFFFFF" BorderBrush="#3A3A3A" BorderThickness="1" Padding="10,7" FontSize="13" ToolTip="&#x05D7;&#x05E4;&#x05E9; &#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D4; &#x05DC;&#x05E4;&#x05D9; &#x05E9;&#x05DD; &#x05D0;&#x05D5; &#x05EA;&#x05D9;&#x05D0;&#x05D5;&#x05E8;"/>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="8,0,0,0">
                            <Button x:Name="BtnSelectAllExt" Content="&#x05E1;&#x05DE;&#x05DF; &#x05D4;&#x05DB;&#x05DC;" Style="{StaticResource SecondaryBtn}" Margin="0,0,6,0"/>
                            <Button x:Name="BtnClearAllExt" Content="&#x05E0;&#x05E7;&#x05D4; &#x05D4;&#x05DB;&#x05DC;" Style="{StaticResource SecondaryBtn}"/>
                        </StackPanel>
                    </Grid>

                    <Grid Grid.Row="1">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="1.45*"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>

                        <!-- Extensions Panel -->
                        <Border Grid.Column="0" Style="{StaticResource CardStyle}" Margin="0,0,8,0">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <TextBlock Grid.Row="0" Text="&#x05D4;&#x05E8;&#x05D7;&#x05D1;&#x05D5;&#x05EA; JavaScript &#x05D6;&#x05DE;&#x05D9;&#x05E0;&#x05D5;&#x05EA; (Extensions)" FontSize="14.5" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,8"/>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelExtensions"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>

                        <!-- Custom Apps Panel -->
                        <Border Grid.Column="1" Style="{StaticResource CardStyle}" Margin="0">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <TextBlock Grid.Row="0" Text="&#x05D0;&#x05E4;&#x05DC;&#x05D9;&#x05E7;&#x05E6;&#x05D9;&#x05D5;&#x05EA; &#x05E1;&#x05E8;&#x05D2;&#x05DC; &#x05E6;&#x05D3; (Custom Apps)" FontSize="14.5" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,8"/>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelCustomApps"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>
                    </Grid>
                </Grid>
            </TabItem>

            <!-- TAB 4: Themes & Launch Flags -->
            <TabItem Header="&#x05E2;&#x05E8;&#x05DB;&#x05D5;&#x05EA; &#x05E0;&#x05D5;&#x05E9;&#x05D0; &#x05D5;&#x05D4;&#x05E4;&#x05E2;&#x05DC;&#x05D4; (Themes &amp; Flags)">
                <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="4,10,8,4">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05E2;&#x05E8;&#x05DB;&#x05EA; &#x05E0;&#x05D5;&#x05E9;&#x05D0; &#x05D5;&#x05E2;&#x05E8;&#x05DB;&#x05EA; &#x05E6;&#x05D1;&#x05E2;&#x05D9;&#x05DD; (Theme &amp; Color Scheme)" FontSize="15" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,10"/>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" Margin="0,0,10,0">
                                        <TextBlock Text="&#x05E2;&#x05E8;&#x05DB;&#x05EA; &#x05E0;&#x05D5;&#x05E9;&#x05D0; &#x05E4;&#x05E2;&#x05D9;&#x05DC;&#x05D4; (current_theme):" FontSize="12" Foreground="#D1D5DB" Margin="0,0,0,4"/>
                                        <ComboBox x:Name="CmbTheme" Height="32" FontSize="13" Foreground="#111111"/>
                                    </StackPanel>
                                    <StackPanel Grid.Column="1">
                                        <TextBlock Text="&#x05E1;&#x05DB;&#x05D9;&#x05DE;&#x05EA; &#x05E6;&#x05D1;&#x05E2;&#x05D9;&#x05DD; (color_scheme):" FontSize="12" Foreground="#D1D5DB" Margin="0,0,0,4"/>
                                        <ComboBox x:Name="CmbColorScheme" Height="32" FontSize="13" IsEditable="True" Foreground="#111111"/>
                                    </StackPanel>
                                </Grid>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05D3;&#x05D2;&#x05DC;&#x05D9; &#x05D4;&#x05E4;&#x05E2;&#x05DC;&#x05D4; &#x05E9;&#x05DC; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; (spotify_launch_flags)" FontSize="15" FontWeight="Bold" Foreground="#1DB954" Margin="0,0,0,6"/>
                                <TextBlock Text="&#x05D3;&#x05D2;&#x05DC;&#x05D9; &#x05E9;&#x05D5;&#x05E8;&#x05EA; &#x05E4;&#x05E7;&#x05D5;&#x05D3;&#x05D4; &#x05E9;&#x05D9;&#x05EA;&#x05D5;&#x05D5;&#x05E1;&#x05E4;&#x05D5; &#x05D1;&#x05DB;&#x05DC; &#x05D4;&#x05E4;&#x05E2;&#x05DC;&#x05D4;/&#x05D0;&#x05D9;&#x05EA;&#x05D7;&#x05D5;&#x05DC; &#x05E9;&#x05DC; Spotify (&#x05DE;&#x05D5;&#x05E4;&#x05E8;&#x05D3;&#x05D9;&#x05DD; &#x05E2;&#x05DD; |):" FontSize="12" Foreground="#9CA3AF" Margin="0,0,0,8"/>
                                <TextBox x:Name="TxtLaunchFlags" Background="#222222" Foreground="#FFFFFF" BorderBrush="#3A3A3A" BorderThickness="1" Padding="10,7" FontSize="13" Margin="0,0,0,10"/>
                                <WrapPanel>
                                    <Button x:Name="BtnFlagMinimized" Content="+ --minimized" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,6"/>
                                    <Button x:Name="BtnFlagDisableGpu" Content="+ --disable-gpu" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,6"/>
                                    <Button x:Name="BtnFlagScale1" Content="+ --force-device-scale-factor=1" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,6"/>
                                    <Button x:Name="BtnFlagClear" Content="&#x05E0;&#x05E7;&#x05D4; &#x05D3;&#x05D2;&#x05DC;&#x05D9;&#x05DD;" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,6"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="&#x05E0;&#x05EA;&#x05D9;&#x05D1;&#x05D9;&#x05DD; &#x05DE;&#x05D6;&#x05D5;&#x05D4;&#x05D9;&#x05DD; &#x05D1;&#x05DE;&#x05E2;&#x05E8;&#x05DB;&#x05EA; (Detected Paths)" FontSize="15" FontWeight="Bold" Foreground="#FFFFFF" Margin="0,0,0,8"/>
                                <TextBlock Text="&#x05E0;&#x05EA;&#x05D9;&#x05D1; Spotify (spotify_path):" FontSize="12" Foreground="#9CA3AF"/>
                                <TextBox x:Name="TxtSpotifyPath" Background="#222222" Foreground="#D1D5DB" BorderBrush="#3A3A3A" BorderThickness="1" Padding="8,6" Margin="0,4,0,10"/>
                                <TextBlock Text="&#x05E7;&#x05D5;&#x05D1;&#x05E5; &#x05D4;&#x05E2;&#x05D3;&#x05E4;&#x05D5;&#x05EA; (prefs_path):" FontSize="12" Foreground="#9CA3AF"/>
                                <TextBox x:Name="TxtPrefsPath" Background="#222222" Foreground="#D1D5DB" BorderBrush="#3A3A3A" BorderThickness="1" Padding="8,6" Margin="0,4,0,0"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- TAB 5: Logs -->
            <TabItem Header="&#x05DC;&#x05D5;&#x05D2; &#x05E4;&#x05E2;&#x05D9;&#x05DC;&#x05D5;&#x05EA; (Logs)">
                <Border Style="{StaticResource CardStyle}" Margin="4,10,4,4">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <DockPanel Grid.Row="0" Margin="0,0,0,8">
                            <TextBlock Text="&#x05D9;&#x05D5;&#x05DE;&#x05DF; &#x05E4;&#x05E2;&#x05D5;&#x05DC;&#x05D5;&#x05EA; &#x05D1;&#x05D6;&#x05DE;&#x05DF; &#x05D0;&#x05DE;&#x05EA; (Output Console)" FontSize="14" FontWeight="Bold" Foreground="#1DB954" VerticalAlignment="Center"/>
                            <Button x:Name="BtnClearLog" Content="&#x05E0;&#x05E7;&#x05D4; &#x05D9;&#x05D5;&#x05DE;&#x05DF;" Style="{StaticResource SecondaryBtn}" DockPanel.Dock="Right" HorizontalAlignment="Right"/>
                        </DockPanel>
                        <TextBox x:Name="TxtLog" Grid.Row="1" IsReadOnly="True" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"
                                 Background="#0D0D0D" Foreground="#E5E7EB" FontFamily="Consolas" FontSize="12" BorderBrush="#2A2A2A" BorderThickness="1" Padding="10" TextWrapping="Wrap"/>
                    </Grid>
                </Border>
            </TabItem>
        </TabControl>

        <!-- Bottom Action Bar -->
        <Border Grid.Row="2" Background="#181818" BorderBrush="#2A2A2A" BorderThickness="1" CornerRadius="10" Padding="12" Margin="0,10,0,0">
            <DockPanel LastChildFill="False">
                <TextBlock x:Name="TxtFooterStatus" Text="&#x05DE;&#x05D5;&#x05DB;&#x05DF;." Foreground="#9CA3AF" VerticalAlignment="Center" FontSize="12.5" DockPanel.Dock="Left"/>
                <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
                    <Button x:Name="BtnReload" Content="&#x05D8;&#x05E2;&#x05DF; &#x05DE;&#x05D7;&#x05D3;&#x05E9; (Reload)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnSaveOnly" Content="&#x05E9;&#x05DE;&#x05D5;&#x05E8; &#x05D4;&#x05D2;&#x05D3;&#x05E8;&#x05D5;&#x05EA; &#x05D1;&#x05DC;&#x05D1;&#x05D3; (Save)" Style="{StaticResource SecondaryBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnSaveApply" Content="&#x05E9;&#x05DE;&#x05D5;&#x05E8; &#x05D5;&#x05D4;&#x05D7;&#x05DC; &#x05E2;&#x05DC; &#x05E1;&#x05E4;&#x05D5;&#x05D8;&#x05D9;&#x05D9;&#x05E4;&#x05D9;&#x05D9; (Save &amp; Apply)" Style="{StaticResource PrimaryBtn}"/>
                </StackPanel>
            </DockPanel>
        </Border>
    </Grid>
</Window>
'@


[xml]$xamlXml = $xamlText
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
        [Windows.MessageBox]::Show('$([char]0x05D4)$([char]0x05D4)$([char]0x05D2)$([char]0x05D3)$([char]0x05E8)$([char]0x05D5)$([char]0x05EA) $([char]0x05E0)$([char]0x05E9)$([char]0x05DE)$([char]0x05E8)$([char]0x05D5) $([char]0x05DC)$([char]0x05E7)$([char]0x05D5)$([char]0x05D1)$([char]0x05E5) $([char]0x05D4)$([char]0x05E7)$([char]0x05D5)$([char]0x05E0)$([char]0x05E4)$([char]0x05D9)$([char]0x05D2) $([char]0x05D1)$([char]0x05D4)$([char]0x05E6)$([char]0x05DC)$([char]0x05D7)$([char]0x05D4)!', 'Spotify Control Center', 'OK', 'Information') | Out-Null
    }
})
$controls.BtnSaveApply.Add_Click({
    Run-SafeAction {
        Save-UiToConfig
        $bypass = ($controls.ChkBypassAdmin.IsChecked -eq $true)
        $res = Invoke-EngineAction -Arguments @('apply') -BypassAdmin:$bypass -OnLog { param($m) Write-UiLog $m }
        if (-not $res.Success) { throw "Apply exited with code $($res.ExitCode). If Spotify updated, click 'Backup & Apply'. If running as Admin, launch normally or enable Bypass Admin." }
        [Windows.MessageBox]::Show('$([char]0x05D4)$([char]0x05D4)$([char]0x05D2)$([char]0x05D3)$([char]0x05E8)$([char]0x05D5)$([char]0x05EA) $([char]0x05E0)$([char]0x05E9)$([char]0x05DE)$([char]0x05E8)$([char]0x05D5) $([char]0x05D5)$([char]0x05D4)$([char]0x05D5)$([char]0x05D7)$([char]0x05DC)$([char]0x05D5) $([char]0x05E2)$([char]0x05DC) Spotify $([char]0x05D1)$([char]0x05D4)$([char]0x05E6)$([char]0x05DC)$([char]0x05D7)$([char]0x05D4)!', 'Spotify Control Center', 'OK', 'Information') | Out-Null
    }
})

# Initialize UI on startup
Load-StateToUi

if ($NoGui) {
    Write-Host "SINGLE_FILE_OK: Ext=$($script:ExtensionCheckboxes.Count) Apps=$($script:CustomAppCheckboxes.Count) Themes=$($controls.CmbTheme.Items.Count) Theme=$($controls.CmbTheme.SelectedItem)"
    $window.Close()
}
else {
    $window.ShowDialog() | Out-Null
}

}
catch {
    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
        [System.Windows.MessageBox]::Show($_.Exception.Message, 'Spotify Control Center - Error', 'OK', 'Error') | Out-Null
    } catch {}
    Write-Error $_.Exception.Message
    exit 1
}