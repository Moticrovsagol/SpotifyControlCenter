#Requires -Version 5.1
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
