<#
.SYNOPSIS
    Installs or updates Microsoft Azure Storage Explorer for AVD Gold Images.

.DESCRIPTION
    Downloads the latest Azure Storage Explorer Windows x64 installer from the
    microsoft/AzureStorageExplorer GitHub releases API, verifies that it is
    Authenticode-signed by Microsoft Corporation, and installs it per-machine to
    C:\Program Files\Microsoft Azure Storage Explorer for all users.

    The go.microsoft.com fwlink (LinkId=708343) is not used: in December 2026 it still
    served 1.37.0, which shows an out-of-support warning. winget is not present on the
    gold image. The GitHub latest release is the current supported build.

    Auto-update handling (read before changing):
    Storage Explorer has no supported setting, policy, environment variable, service,
    or scheduled task that turns off its update check. The maintainers have declined
    to add one (microsoft/AzureStorageExplorer issue 7811). The in-app updater only
    notifies and downloads the installer. A standard user cannot elevate it to update
    the per-machine copy, but the Inno Setup installer then offers an "install for me
    only" option that puts a per-user copy in %LOCALAPPDATA%\Programs. That copy
    shadows the image version in the user's profile and is never serviced by the
    image. A stale per-user 1.39.1 copy in an FSLogix profile is what broke Storage
    Explorer on fns-avd2-01 in December 2026 (empty menus, sign-in never finished).

    Controls applied, in place of an updater switch that does not exist:
    - Per-machine install, so users cannot change the image version.
    - An Active Setup component runs once per user per installed version at sign-in
      and silently uninstalls a per-user copy from %LOCALAPPDATA%\Programs if one is
      present. User settings and saved connections in %APPDATA%\StorageExplorer are
      kept. Because the component version tracks the app version, every new image
      version cleans per-user copies again.
    - Any Storage Explorer services or scheduled tasks found are disabled (none are
      installed by current releases; this is a guard against future changes).
    - Desktop shortcuts removed.

    Sign-in: on Windows the default sign-in method is the OS authentication broker
    (WAM), which uses the Entra hybrid join PRT on the session host. Storage Explorer
    keeps this setting per user in settings.json and exposes no machine-level default,
    so the script does not change it.

.PARAMETER SkipUpdate
    If specified, skips the download/install and only applies customizations.

.PARAMETER DownloadPath
    Directory for the downloaded installer. Defaults to $env:TEMP\AzureStorageExplorer.

.PARAMETER KeepInstallers
    If specified, downloaded installer files are not cleaned up after install.

.PARAMETER LogPath
    Directory for log files. Defaults to $env:SystemRoot\Logs\Software.

.EXAMPLE
    .\Update-AzureStorageExplorer.ps1
    Installs or updates Azure Storage Explorer to the latest release and applies
    AVD customizations.

.EXAMPLE
    .\Update-AzureStorageExplorer.ps1 -SkipUpdate
    Only applies AVD customizations (per-user cleanup, shortcut removal).

.NOTES
    Designed for AVD Gold Image maintenance. Run as Administrator.
    Author: Falcon Network Services LLC
#>

[CmdletBinding()]
param(
    [switch]$SkipUpdate,

    [string]$DownloadPath = "$env:TEMP\AzureStorageExplorer",

    [switch]$KeepInstallers,

    [string]$LogPath = "$env:SystemRoot\Logs\Software"
)

#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# -- Constants -----------------------------------------------------------------

$AppName = "Azure Storage Explorer"
$GitHubReleasesApi = "https://api.github.com/repos/microsoft/AzureStorageExplorer/releases/latest"

# Windows x64 installer asset name on each GitHub release
$AssetNamePattern = '^StorageExplorer-windows-x64\.exe$'

# Required Authenticode signer organization for the downloaded installer
$ExpectedSigner = "O=Microsoft Corporation"

$InstallDir = Join-Path $env:ProgramFiles "Microsoft Azure Storage Explorer"
$ExeName    = "StorageExplorer.exe"

# Per-user install location, relative to each user's %LOCALAPPDATA%
$PerUserRelativePath = "Programs\Microsoft Azure Storage Explorer"

# Active Setup component that removes per-user copies at sign-in
$ActiveSetupKey = "HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\FNS-AzureStorageExplorer-PerUserCleanup"

# Runs in the user's context at sign-in. Single line; single quotes only inside.
$ActiveSetupCommand = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -Command "& { $d = Join-Path $env:LOCALAPPDATA ''Programs\Microsoft Azure Storage Explorer''; $u = Get-ChildItem -Path $d -Filter ''unins*.exe'' -ErrorAction SilentlyContinue | Select-Object -First 1; if ($u) { Start-Process -FilePath $u.FullName -ArgumentList ''/VERYSILENT'',''/SUPPRESSMSGBOXES'',''/NORESTART'' -Wait } }"'

$UninstallRoots = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
)

# -- Functions -----------------------------------------------------------------

function Write-Log {
    param([string]$Message, [ValidateSet("INFO", "WARN", "ERROR")]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = "[$timestamp] [$Level] $Message"
    Write-Host $entry

    if (-not (Test-Path $LogPath)) { New-Item -Path $LogPath -ItemType Directory -Force | Out-Null }
    $logFile = Join-Path $LogPath "AzureStorageExplorer-Install.log"
    Add-Content -Path $logFile -Value $entry
}

function Set-RegistryValue {
    param(
        [string]$Path,
        [string]$Name,
        $Value,
        [string]$Type = "DWord"
    )
    try {
        if (-not (Test-Path $Path)) {
            New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $Type -ErrorAction Stop
    } catch {
        Write-Log "  Failed to set $Path\$Name : $($_.Exception.Message)" -Level WARN
    }
}

function Get-NormalizedVersion {
    param([string]$Version)
    # Trim trailing .0 segments so "1.48.0.0" matches "1.48.0"
    $Version = $Version.Trim()
    while ($Version -match '\.0$') {
        $Version = $Version -replace '\.0$', ''
    }
    return $Version
}

function Get-InstalledStorageExplorer {
    <#
    .SYNOPSIS
        Detects the per-machine Storage Explorer install. Reads DisplayVersion from the
        Inno Setup uninstall entry, falling back to the executable's ProductVersion.
    #>
    $exe = Join-Path $InstallDir $ExeName
    if (-not (Test-Path -LiteralPath $exe)) {
        return $null
    }

    $version = $null
    foreach ($root in $UninstallRoots) {
        if (-not (Test-Path $root)) { continue }
        foreach ($key in Get-ChildItem -Path $root -ErrorAction SilentlyContinue) {
            $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
            if (-not $props) { continue }
            $names = $props.PSObject.Properties.Name
            if (($names -contains 'DisplayName') -and ($names -contains 'DisplayVersion') -and
                ($props.DisplayName -like 'Microsoft Azure Storage Explorer*')) {
                $location = if ($names -contains 'InstallLocation') { [string]$props.InstallLocation } else { "" }
                if (-not $location -or $location.TrimEnd('\') -eq $InstallDir.TrimEnd('\')) {
                    $version = [string]$props.DisplayVersion
                    break
                }
            }
        }
        if ($version) { break }
    }

    if (-not $version) {
        $version = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
    }

    return [PSCustomObject]@{
        Version = $version
        Path    = $InstallDir
        ExePath = $exe
    }
}

function Get-LatestStorageExplorerRelease {
    <#
    .SYNOPSIS
        Queries the GitHub releases API for the latest Storage Explorer release and
        returns its Windows x64 installer asset.
    #>
    Write-Log "Querying GitHub for latest Azure Storage Explorer release..."
    try {
        $headers = @{ "User-Agent" = "PowerShell-AVD-GoldImage" }
        $response = Invoke-WebRequest -Uri $GitHubReleasesApi -UseBasicParsing -Headers $headers -TimeoutSec 30
        # releases/latest returns one object, not an array. The assets list is
        # enumerated with ForEach-Object so the filter behaves the same on Windows
        # PowerShell 5.1 and PowerShell 7.
        $release = $response.Content | ConvertFrom-Json
        $assets = @($release.assets | ForEach-Object { $_ })

        $tagName = [string]$release.tag_name   # e.g. "v1.48.0"
        $version = $tagName -replace '^v', ''
        if ($version -notmatch '^\d+\.\d+\.\d+$') {
            Write-Log "Unexpected release tag '$tagName' in GitHub API response." -Level WARN
            return $null
        }

        $asset = $assets | Where-Object { $_.name -match $AssetNamePattern } | Select-Object -First 1
        if (-not $asset) {
            Write-Log "Could not find Windows x64 installer asset in release $tagName." -Level WARN
            return $null
        }

        Write-Log "Latest Azure Storage Explorer: $version"
        Write-Log "Installer asset: $($asset.name) ($([math]::Round($asset.size / 1MB, 1)) MB)"
        return [PSCustomObject]@{
            Version     = $version
            DownloadUrl = $asset.browser_download_url
            FileName    = $asset.name
            SizeBytes   = [long]$asset.size
        }
    } catch {
        Write-Log "Failed to query GitHub releases: $($_.Exception.Message)" -Level WARN
        return $null
    }
}

function Start-FileDownload {
    <#
    .SYNOPSIS
        Downloads a file with Invoke-WebRequest. GitHub release asset URLs redirect to
        a signed storage URL, so BITS is not used. Validates size against the API.
    #>
    param(
        [string]$Uri,
        [string]$OutFile,
        [long]$ExpectedBytes = 0
    )
    Write-Log "Downloading: $Uri"
    Write-Log "Destination: $OutFile"

    try {
        $headers = @{ "User-Agent" = "PowerShell-AVD-GoldImage" }
        Invoke-WebRequest -Uri $Uri -OutFile $OutFile -UseBasicParsing -Headers $headers -TimeoutSec 900
    } catch {
        Write-Log "Download failed: $($_.Exception.Message)" -Level ERROR
        throw
    }

    if (-not (Test-Path -LiteralPath $OutFile)) {
        throw "Download failed - file not found at $OutFile"
    }
    $actual = (Get-Item -LiteralPath $OutFile).Length
    Write-Log "Download complete: $([math]::Round($actual / 1MB, 1)) MB"

    if ($ExpectedBytes -gt 0 -and $actual -ne $ExpectedBytes) {
        throw "Downloaded size $actual bytes does not match the expected $ExpectedBytes bytes."
    }
    if ($actual -lt 10MB) {
        throw "Downloaded file is only $actual bytes; expected a full installer."
    }
}

function Test-InstallerSignature {
    param([string]$Path)

    $sig = Get-AuthenticodeSignature -FilePath $Path
    if ($sig.Status -ne 'Valid') {
        throw "Installer signature is not valid (status: $($sig.Status))."
    }
    $subject = $sig.SignerCertificate.Subject
    if ($subject -notmatch [regex]::Escape($ExpectedSigner)) {
        throw "Installer is signed by '$subject', not Microsoft Corporation."
    }
    Write-Log "Signature valid: $subject"
}

function Stop-StorageExplorer {
    $procs = Get-Process -Name "StorageExplorer" -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Log "Closing Azure Storage Explorer ($(@($procs).Count) process(es))..."
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }
}

function Install-StorageExplorer {
    param([string]$InstallerPath)

    Write-Log "Installing Azure Storage Explorer from: $InstallerPath"
    Stop-StorageExplorer

    # Inno Setup switches. /ALLUSERS forces the per-machine install to Program Files.
    # The installer adds the .NET runtime Storage Explorer needs when it is missing.
    $innoLog = Join-Path $LogPath "AzureStorageExplorer-Setup.log"
    $arguments = @(
        "/VERYSILENT",
        "/SUPPRESSMSGBOXES",
        "/NORESTART",
        "/SP-",
        "/ALLUSERS",
        "/LOG=`"$innoLog`""
    )

    $process = Start-Process -FilePath $InstallerPath -ArgumentList $arguments -Wait -PassThru -NoNewWindow
    $exitCode = $process.ExitCode
    Write-Log "Installer exit code: $exitCode (setup log: $innoLog)"

    if ($exitCode -eq 1618 -or $exitCode -eq 3010) {
        Write-Log "Installer returned $exitCode (non-fatal)." -Level WARN
    } elseif ($exitCode -ne 0) {
        throw "$AppName installation failed with exit code $exitCode"
    }
    return $exitCode
}

function Find-PerUserCopiesOnImage {
    <#
    .SYNOPSIS
        Reports per-user copies in local profiles on this machine. They are not removed
        here: their uninstallers write to that user's HKCU. The Active Setup component
        removes them when that user next signs in.
    #>
    $usersRoot = Join-Path $env:SystemDrive "Users"
    foreach ($profileDir in Get-ChildItem -Path $usersRoot -Directory -ErrorAction SilentlyContinue) {
        $candidate = Join-Path $profileDir.FullName (Join-Path "AppData\Local" $PerUserRelativePath)
        if (Test-Path -LiteralPath (Join-Path $candidate $ExeName)) {
            $ver = (Get-Item -LiteralPath (Join-Path $candidate $ExeName)).VersionInfo.ProductVersion
            Write-Log "  Per-user copy $ver found in profile '$($profileDir.Name)'. It is removed at that user's next sign-in." -Level WARN
        }
    }
}

function Set-StorageExplorerAVDCustomizations {
    param($Installed)

    Write-Log "Applying AVD Gold Image customizations for Azure Storage Explorer..."

    # -- Active Setup: remove per-user copies at sign-in --
    if ($Installed) {
        $parts = @(([string]$Installed.Version).Split('.') | Where-Object { $_ -match '^\d+$' })
        if ($parts.Count -eq 0) { $parts = @("1") }
        $asVersion = ($parts -join ',')

        Set-RegistryValue -Path $ActiveSetupKey -Name "(Default)" -Value "Azure Storage Explorer per-user copy cleanup" -Type String
        Set-RegistryValue -Path $ActiveSetupKey -Name "StubPath" -Value $ActiveSetupCommand -Type String
        Set-RegistryValue -Path $ActiveSetupKey -Name "Version" -Value $asVersion -Type String
        Set-RegistryValue -Path $ActiveSetupKey -Name "IsInstalled" -Value 1 -Type DWord
        Write-Log "  Active Setup per-user cleanup registered (version $asVersion)."
    } else {
        Write-Log "  Storage Explorer not installed; Active Setup cleanup not registered." -Level WARN
    }

    Find-PerUserCopiesOnImage

    # -- Disable any Storage Explorer scheduled tasks (none expected) --
    $tasks = Get-ScheduledTask -TaskName "*StorageExplorer*" -ErrorAction SilentlyContinue
    foreach ($task in $tasks) {
        try {
            if ($task.State -ne "Disabled") {
                $task | Disable-ScheduledTask -ErrorAction Stop | Out-Null
                Write-Log "  Disabled scheduled task: $($task.TaskName)"
            }
        } catch {
            Write-Log "  Failed to disable task '$($task.TaskName)': $($_.Exception.Message)" -Level WARN
        }
    }

    # -- Disable any Storage Explorer services (none expected) --
    $services = Get-Service -Name "*StorageExplorer*" -ErrorAction SilentlyContinue
    foreach ($svc in $services) {
        try {
            Stop-Service -Name $svc.Name -Force -ErrorAction Stop
            Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction Stop
            Write-Log "  Service '$($svc.Name)' stopped and set to Disabled."
        } catch {
            Write-Log "  Failed to disable service '$($svc.Name)': $($_.Exception.Message)" -Level WARN
        }
    }

    # -- Remove Desktop Shortcuts --
    $shortcuts = @(
        "$env:PUBLIC\Desktop\Microsoft Azure Storage Explorer.lnk",
        "C:\Users\Default\Desktop\Microsoft Azure Storage Explorer.lnk"
    )
    foreach ($shortcut in $shortcuts) {
        if (Test-Path -LiteralPath $shortcut) {
            Remove-Item -LiteralPath $shortcut -Force -ErrorAction SilentlyContinue
            Write-Log "  Removed shortcut: $shortcut"
        }
    }

    Write-Log "Azure Storage Explorer AVD customizations applied."
}

# -- Main Execution ------------------------------------------------------------

try {
    Write-Log "================================================================="
    Write-Log "$AppName Installer/Updater for AVD Gold Images"
    Write-Log "================================================================="

    $installed = Get-InstalledStorageExplorer
    if ($installed) {
        Write-Log "Installed version: $($installed.Version)"
        Write-Log "Installed path:    $($installed.Path)"
    } else {
        Write-Log "Azure Storage Explorer not installed per-machine."
    }

    if (-not $SkipUpdate) {
        Write-Log "-----------------------------------------------------------------"

        $release = Get-LatestStorageExplorerRelease
        if (-not $release) {
            if (-not $installed) {
                throw "Could not resolve the Azure Storage Explorer download and it is not installed. Nothing was installed."
            }
            Write-Log "Could not resolve download URL. $AppName $($installed.Version) is installed; applying customizations only." -Level WARN
        } else {
            $releaseNorm   = Get-NormalizedVersion $release.Version
            $installedNorm = if ($installed) { Get-NormalizedVersion $installed.Version } else { "" }

            if ($installed -and $installedNorm -eq $releaseNorm) {
                Write-Log "Already at latest version: $($installed.Version). Skipping download."
            } else {
                if (-not (Test-Path -LiteralPath $DownloadPath)) {
                    New-Item -Path $DownloadPath -ItemType Directory -Force | Out-Null
                }

                $installerFile = Join-Path $DownloadPath $release.FileName
                Start-FileDownload -Uri $release.DownloadUrl -OutFile $installerFile -ExpectedBytes $release.SizeBytes
                Test-InstallerSignature -Path $installerFile

                $preVersion = if ($installed) { $installed.Version } else { "none" }
                $exitCode = Install-StorageExplorer -InstallerPath $installerFile

                $postInstall = Get-InstalledStorageExplorer
                $nonFatal = ($exitCode -eq 1618 -or $exitCode -eq 3010)
                if (-not $postInstall) {
                    if ($nonFatal) {
                        Write-Log "$AppName not detected after install (exit code $exitCode, non-fatal)." -Level WARN
                    } else {
                        throw "$AppName not detected in $InstallDir after an install that reported exit code $exitCode."
                    }
                } elseif ((Get-NormalizedVersion $postInstall.Version) -eq $releaseNorm) {
                    Write-Log "Updated: $preVersion -> $($postInstall.Version)"
                } elseif ($nonFatal) {
                    Write-Log "Version is $($postInstall.Version) after install, expected $($release.Version) (exit code $exitCode, non-fatal)." -Level WARN
                } else {
                    throw "Version is $($postInstall.Version) after install, expected $($release.Version)."
                }
                $installed = $postInstall
            }
        }
    } else {
        Write-Log "Skipping update (SkipUpdate specified)."
    }

    Write-Log "-----------------------------------------------------------------"
    Set-StorageExplorerAVDCustomizations -Installed $installed

    Write-Log "-----------------------------------------------------------------"
    $finalVer = Get-InstalledStorageExplorer
    if ($finalVer) {
        Write-Log "Final version: $($finalVer.Version)"
    } elseif (-not $SkipUpdate) {
        throw "$AppName is not installed after the run."
    }

    # Cleanup
    if (-not $KeepInstallers -and (Test-Path -LiteralPath $DownloadPath)) {
        # .NET Directory.Delete handles 8.3 short paths in $env:TEMP, which Remove-Item
        # does not. Retry briefly in case the installer still holds a file lock.
        $cleaned = $false
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            try {
                [System.IO.Directory]::Delete($DownloadPath, $true)
                $cleaned = $true
                break
            }
            catch {
                if ($attempt -lt 3) {
                    Start-Sleep -Seconds 2
                }
                else {
                    Write-Log "Could not remove download directory '$DownloadPath': $($_.Exception.Message)" -Level WARN
                }
            }
        }
        if ($cleaned) {
            Write-Log "Cleaned up download directory."
        }
    }

    Write-Log "================================================================="
    Write-Log "$AppName installation/update completed successfully."
    Write-Log "================================================================="
    exit 0

} catch {
    Write-Log "FATAL: $($_.Exception.Message)" -Level ERROR
    Write-Log "Stack trace: $($_.ScriptStackTrace)" -Level ERROR
    exit 1
}
