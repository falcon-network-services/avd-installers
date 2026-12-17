# AVD Gold Image Application Scripts

PowerShell scripts for maintaining Azure Virtual Desktop (AVD) Gold Images. Each script downloads the latest version of an application, installs it silently, disables auto-update mechanisms, and applies AVD/VDI optimizations.

## Quick Start

### 1. Create a config file on each gold image

Copy `apps.example.json` to `C:\Scripts\apps.json` on the gold image and trim it to the apps you need:

```json
{
    "apps": [
        { "name": "VCRedist" },
        { "name": "PowerShell7" },
        { "name": "MicrosoftEdge" },
        { "name": "GoogleChrome" },
        { "name": "FirefoxESR" },
        { "name": "AdobeReaderDC" },
        { "name": "Microsoft365Apps", "parameters": { "TenantId": "contoso.onmicrosoft.com" } },
        { "name": "OneDrive", "parameters": { "TenantId": "contoso.onmicrosoft.com" } },
        { "name": "MicrosoftTeams" },
        { "name": "WebRTCRedirector" },
        { "name": "ClaudeDesktop" },
        { "name": "Git" },
        { "name": "NodeJS" },
        { "name": "GitHubCLI" },
        { "name": "NotepadPlusPlus" },
        { "name": "Bitwarden" },
        { "name": "Pandoc" }
    ]
}
```

### 2. Run the bootstrap one-liner (elevated PowerShell)

The one-liners below run release **v1.1.0**. To run a different release, change the tag in the URL. The bootstrap, the orchestrator, and every application script are all fetched from that tag. See [Releases and Version Pinning](#releases-and-version-pinning).

**Full update** (downloads and installs everything listed in the config):

```powershell
$f="$env:TEMP\Invoke-GoldImage.ps1";[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/falcon-network-services/avd-installers/v1.1.0/Invoke-GoldImage.ps1' -OutFile $f -UseBasicParsing;& $f;[System.IO.File]::Delete($f)
```

**Customizations only** (no downloads/installs):

```powershell
$f="$env:TEMP\Invoke-GoldImage.ps1";[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/falcon-network-services/avd-installers/v1.1.0/Invoke-GoldImage.ps1' -OutFile $f -UseBasicParsing;& $f -SkipUpdate;[System.IO.File]::Delete($f)
```

**Private forks:** this repository is public, so the one-liners above need no token. A private fork requires a GitHub Personal Access Token with Contents read permission (replace `<PAT>`):

```powershell
$f="$env:TEMP\Invoke-GoldImage.ps1";$t="<PAT>";[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/falcon-network-services/avd-installers/v1.1.0/Invoke-GoldImage.ps1' -OutFile $f -UseBasicParsing -Headers @{Authorization="token $t"};& $f -GitHubToken $t;[System.IO.File]::Delete($f)
```

> All scripts require **Run as Administrator**. Logs are written to `%SystemRoot%\Logs\Software\`.

## Repository Structure

```
avd-installers/
├── Update-GoldImage.ps1              # Config-driven orchestrator
├── Invoke-GoldImage.ps1              # Bootstrap script (downloads orchestrator)
├── apps.example.json                 # Template config file
├── README.md
├── AdobeReaderDC/
│   └── Update-AdobeReaderDC.ps1
├── AzureStorageExplorer/
│   └── Update-AzureStorageExplorer.ps1
├── Bitwarden/
│   └── Update-Bitwarden.ps1
├── ClaudeDesktop/
│   └── Update-ClaudeDesktop.ps1
├── FirefoxESR/
│   └── Update-FirefoxESR.ps1
├── Git/
│   └── Update-Git.ps1
├── GitHubCLI/
│   └── Update-GitHubCLI.ps1
├── GoogleChrome/
│   └── Update-GoogleChrome.ps1
├── Microsoft365Apps/
│   └── Update-Microsoft365Apps.ps1
├── MicrosoftEdge/
│   └── Update-MicrosoftEdge.ps1
├── MicrosoftTeams/
│   └── Update-MicrosoftTeams.ps1
├── NodeJS/
│   └── Update-NodeJS.ps1
├── NotepadPlusPlus/
│   └── Update-NotepadPlusPlus.ps1
├── Pandoc/
│   └── Update-Pandoc.ps1
├── OneDrive/
│   └── Update-OneDrive.ps1
├── PowerShell7/
│   └── Update-PowerShell7.ps1
├── VCRedist/
│   └── Update-VCRedist.ps1
└── WebRTCRedirector/
    └── Update-WebRTCRedirector.ps1
```

## Configuration

### Config File Schema (`apps.json`)

```json
{
    "apps": [
        { "name": "AppName" },
        { "name": "AppName", "parameters": { "ParamName": "value" } }
    ]
}
```

- `name` - must be one of the valid app names listed below
- `parameters` - optional object; keys must match the app's declared parameters

### Valid App Names and Per-App Parameters

| App Name | Available Parameters |
|---|---|
| `VCRedist` | `x64Only` (bool) |
| `PowerShell7` | none |
| `MicrosoftEdge` | `Architecture` (x64/x86) |
| `GoogleChrome` | none |
| `FirefoxESR` | none |
| `AdobeReaderDC` | `Architecture` (x64/x86), `BaseVersion`, `UpdateVersion` |
| `Microsoft365Apps` | `TargetVersion`, `TenantId` |
| `OneDrive` | `TenantId` |
| `MicrosoftTeams` | `OfflineMsix` (path) |
| `WebRTCRedirector` | none |
| `ClaudeDesktop` | `Architecture` (x64/arm64) |
| `Git` | none |
| `NodeJS` | none |
| `GitHubCLI` | none |
| `AzureStorageExplorer` | none |
| `NotepadPlusPlus` | none |
| `Bitwarden` | none |
| `Pandoc` | none |

Apps always run in the dependency order shown in the Execution Order table below, regardless of their order in the config file.

---

## Orchestrator

**`Update-GoldImage.ps1`** reads a JSON config file, fetches each app's update script from GitHub, and executes them in dependency order. Each application is wrapped in its own error boundary so a failure in one does not block the rest.

### Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-ConfigPath` | String | `C:\Scripts\apps.json` | Path to the JSON config file |
| `-SkipUpdate` | Switch | | Pass `-SkipUpdate` to all child scripts (customizations only, no downloads) |
| `-LogPath` | String | `%SystemRoot%\Logs\Software` | Log directory |
| `-GitHubRepo` | String | `falcon-network-services/avd-installers` | GitHub repo (for testing with forks) |
| `-GitHubRef` | String | Current release tag | Release tag, branch, or commit SHA to fetch scripts from. Alias `-GitHubBranch`. Anything other than a `vX.Y.Z` tag logs a WARN and is for testing only |
| `-GitHubToken` | String | | GitHub PAT for private repos (needs Contents read permission) |

### Bootstrap Script

**`Invoke-GoldImage.ps1`** downloads the orchestrator from GitHub and executes it, passing all parameters through. It fetches the orchestrator from the release tag it was published under and passes that tag to the orchestrator as `-GitHubRef`, so a run started from the `v1.1.0` one-liner uses `v1.1.0` end to end. Changes merged to `main` reach gold images only when a new release is tagged and the one-liner is updated.

### Execution Order

The orchestrator runs applications in this order, optimized for dependencies:

| # | Application | Reason for Position |
|---|---|---|
| 1 | VC++ 2015-2022 Redistributable | Runtime dependency for many applications |
| 2 | PowerShell 7 | Core tooling |
| 3 | Microsoft Edge | Browser |
| 4 | Google Chrome Enterprise | Browser |
| 5 | Mozilla Firefox ESR | Browser |
| 6 | Adobe Acrobat Reader DC | Productivity |
| 7 | Microsoft 365 Apps | Office suite |
| 8 | OneDrive | File sync (pairs with M365) |
| 9 | Microsoft Teams | Communication (depends on WebView2, VC++) |
| 10 | WebRTC Redirector Service | Teams media optimization |
| 11 | Claude Desktop | Developer tooling (MSIX provisioning, independent of the rest) |
| 12 | Git for Windows | Prerequisite for tooling that acts on a working tree |
| 13 | Node.js LTS | Runtime for Node-based tooling; assumes Git is present |
| 14 | GitHub CLI | Repository operations against a Git working tree |
| 15 | Azure Storage Explorer | Azure storage tooling |
| 16 | Notepad++ | Developer tooling |
| 17 | Bitwarden | Password manager |
| 18 | Pandoc | Document converter |

### Output

The orchestrator produces a summary report at the end of each run:

```
============================================================
  SUMMARY REPORT
============================================================

#    Application                         Status    Duration
------------------------------------------------------------
1    VC++ 2015-2022 Redistributable      SUCCESS   01:12
2    PowerShell 7                        SUCCESS   00:45
3    Microsoft Edge                      SUCCESS   01:30
...
------------------------------------------------------------
Total: 18 apps | 18 succeeded | 0 failed
Total elapsed time: 00:14:22
Source: falcon-network-services/avd-installers @ v1.1.0 (commit <40-character SHA>)
```

---

## Individual Application Scripts

### Adobe Acrobat Reader DC

**Script:** `AdobeReaderDC\Update-AdobeReaderDC.ps1`

Downloads and installs Adobe Acrobat Reader DC. Handles both fresh installs (base installer + patch) and updates (patch only) to existing installations.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Architecture` | String | `x64` | Target architecture: `x64` or `x86` |
| `-BaseVersion` | String | `2500120432` | Base installer version for fresh installs |
| `-UpdateVersion` | String | *(auto-detect)* | Specific patch version, or auto-detects latest |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** Scrapes Adobe's enterprise release notes page for the latest patch version.

**Customizations applied:**
- Disables automatic updates (ARM service not installed)
- Suppresses EULA, registration, and welcome screens
- Disables telemetry and usage statistics
- Disables cloud services and online features
- Configures Protected Mode for AppContainer (AVD compatibility)
- Removes desktop shortcut

---

### Azure Storage Explorer

**Script:** `AzureStorageExplorer\Update-AzureStorageExplorer.ps1`

Downloads the latest Azure Storage Explorer Windows x64 installer from GitHub Releases, verifies the Authenticode signer is Microsoft Corporation, and installs it per-machine to `C:\Program Files\Microsoft Azure Storage Explorer`.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API `releases/latest` for `microsoft/AzureStorageExplorer`, asset `StorageExplorer-windows-x64.exe`. The `go.microsoft.com` fwlink (LinkId=708343) is not used because it has served an out-of-support build. Installed version is read from the Inno Setup uninstall entry, falling back to the `StorageExplorer.exe` product version.

**Install method:** Inno Setup `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /ALLUSERS`, with a setup log at `%SystemRoot%\Logs\Software\AzureStorageExplorer-Setup.log`. The installer adds the .NET runtime Storage Explorer needs when it is missing.

**Auto-update handling:** Storage Explorer has no setting, policy, service, or scheduled task that turns off its update check, and the vendor has declined to add one ([issue 7811](https://github.com/microsoft/AzureStorageExplorer/issues/7811)). A standard user cannot update the per-machine copy, but the installer offers an "install for me only" option that puts a per-user copy in `%LOCALAPPDATA%\Programs`, which then shadows the image version. The script therefore:
- Registers an Active Setup component (`FNS-AzureStorageExplorer-PerUserCleanup`) whose version tracks the installed app version. At each user's next sign-in after a new image version it silently uninstalls any per-user copy. Settings and saved connections in `%APPDATA%\StorageExplorer` are kept
- Reports per-user copies found in local profiles on the image VM
- Disables any Storage Explorer services or scheduled tasks (none are installed by current releases)
- Removes desktop shortcuts

**Sign-in:** The Windows default is the OS authentication broker, which uses the Entra PRT on hybrid joined session hosts. The setting is per user and the script does not change it.

---

### Bitwarden

**Script:** `Bitwarden\Update-Bitwarden.ps1`

Downloads the latest Bitwarden desktop client from GitHub Releases and installs it silently.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `bitwarden/clients` repository, filters for `desktop-v*` tagged releases.

**Auto-update lockdown:**
- Sets `ELECTRON_NO_UPDATER=1` system environment variable (disables Squirrel auto-updater)
- Broadcasts `WM_SETTINGCHANGE` to propagate environment variable immediately
- Removes desktop shortcut

---

### Claude Desktop

**Script:** `ClaudeDesktop\Update-ClaudeDesktop.ps1`

Downloads the current Claude Desktop MSIX package and provisions it machine-wide with `Add-AppxProvisionedPackage`, so every user who signs in to a session host built from the image receives the app without needing local administrator rights.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Architecture` | String | `x64` | MSIX architecture: `x64` or `arm64` |
| `-SkipUpdate` | Switch | | Skip download and provisioning, report current state only |
| `-KeepInstallers` | Switch | | Retain the downloaded MSIX after provisioning |

**Version detection:** The download endpoint is a redirect to the current package and reports no version of its own. The script reads `Package/Identity/@Version` from `AppxManifest.xml` inside the downloaded MSIX and compares it against the provisioned package version, skipping provisioning when the two match.

**Download URL:** `https://claude.ai/api/desktop/win32/{x64|arm64}/msix/latest/redirect` (a redirect, so `Invoke-WebRequest` only, no BITS)

**Install method:** `Add-AppxProvisionedPackage -Online -SkipLicense -Regions "all"`. The MSIX is packaged per-user, so `Add-AppxPackage` would register it for the calling account only, which on a multi-session host means a single profile. Provisioning stages the package at the OS level and each user profile registers it at first sign-in.

**Auto-update policy:** The in-app updater is deliberately left enabled, so hosts stay current between image builds. `HKLM:\SOFTWARE\Policies\Claude\disableAutoUpdates` is read and reported but never written. Setting it makes the image the version owner, and two owners registering the package produces duplicate entries under the Claude package family and a "the parameter is incorrect" failure.

**Notes:**
- Cowork is unavailable on Azure Virtual Desktop session hosts, which do not provide the nested virtualization it requires. The script does not enable the Virtual Machine Platform feature.
- Centralized deployment requires an Anthropic Team or Enterprise plan. Each user signs in to Claude Desktop with their own account.
- No desktop shortcut is created by MSIX provisioning, so none is removed.

---

### Mozilla Firefox ESR

**Script:** `FirefoxESR\Update-FirefoxESR.ps1`

Downloads and installs Mozilla Firefox ESR (Extended Support Release) via the official MSI installer.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** Mozilla product-details API (`FIREFOX_ESR` field).

**Download URL:** `https://download.mozilla.org/?product=firefox-esr-msi-latest-ssl&os=win64&lang=en-US`

**Auto-update lockdown (registry policies):**
- `DisableAppUpdate`, `DisableTelemetry`, `DisableFirefoxStudies`
- `DisableDefaultBrowserAgent`, `DontCheckDefaultBrowser`
- `DisablePocket`, `DisableFirefoxAccounts`, `DisableFeedbackCommands`
- Blank `OverrideFirstRunPage` and `OverridePostUpdatePage`
- Stops and disables the Mozilla Maintenance Service

---

### Git for Windows

**Script:** `Git\Update-Git.ps1`

Resolves the latest Git for Windows release from the GitHub Releases API and installs the 64-bit Inno Setup package silently, machine-wide, with a fixed component set. Git is on the image because repository work in Claude Code and any GitHub CLI operation that acts on a working tree depend on it. User identity and credentials are per-user and are not configured here.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `git-for-windows/git`, matching the `Git-<version>-64-bit.exe` asset. The installed version is parsed from `git.exe --version` rather than file version metadata, and normalized (`2.55.0.windows.5` becomes `2.55.0.5`) so it compares directly against the asset name.

**Install arguments:** `/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES /COMPONENTS="gitlfs,assoc,assoc_sh,windowsterminal"`. Any non-zero exit code fails the run.

**Auto-update lockdown:**
- The `autoupdate` component is omitted from `/COMPONENTS`, so the auto-updater is never installed. Anything not listed is not installed, making the component list the full set.
- Disables any `Git for Windows Updater` scheduled task left behind by an earlier install
- Removes the Git Bash and Git GUI desktop shortcuts

---

### GitHub CLI

**Script:** `GitHubCLI\Update-GitHubCLI.ps1`

Resolves the latest GitHub CLI release from the GitHub Releases API and installs the x64 MSI machine-wide.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `cli/cli`, `*windows_amd64.msi` asset. The installed version comes from the `gh.exe` ProductVersion string.

**Install arguments:** `msiexec /i <msi> /qn /norestart`. Exit code 3010 is accepted as success with a reboot pending, 1618 (another install in progress) is logged as a warning, and any other non-zero code fails the run.

**Auto-update lockdown:**
- Sets `GH_NO_UPDATE_NOTIFIER=1` system environment variable, suppressing the "a new release of gh is available" notice that users cannot act on against a machine-wide install
- Broadcasts `WM_SETTINGCHANGE` to propagate the environment variable immediately

**Notes:** Each user authenticates `gh` with their own account. No credentials are baked into the image.

---

### Google Chrome Enterprise

**Script:** `GoogleChrome\Update-GoogleChrome.ps1`

Downloads and installs the Google Chrome Standalone Enterprise MSI (64-bit).

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** Google VersionHistory API (`chrome/platforms/win64/channels/stable`).

**Download URL:** `https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi`

**Auto-update lockdown:**
- Google Update policies: `AutoUpdateCheckPeriodMinutes=0`, `UpdateDefault=0`
- Disables services: `gupdate`, `gupdatem`, `GoogleUpdaterService`, `GoogleUpdaterInternalService`
- Chrome policies: disables background mode, metrics reporting, startup boost, browser sign-in, sync, Shopping list, Search side panel, tab hover card images
- Removes desktop shortcut

---

### Microsoft 365 Apps

**Script:** `Microsoft365Apps\Update-Microsoft365Apps.ps1`

Triggers a silent Click-to-Run update for the installed Microsoft 365 Apps, then applies AVD optimizations. Requires M365 Apps to already be installed.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-TargetVersion` | String | *(latest)* | Pin to a specific build (e.g., `16.0.19530.20226`) |
| `-TenantId` | String | | Entra ID tenant ID for OneDrive Known Folder Move |
| `-SkipUpdate` | Switch | | Skip the C2R update, apply customizations only |

**Update method:** Invokes `OfficeC2RClient.exe` with silent update arguments and monitors progress.

**Customizations applied:**
- Disables automatic updates
- Verifies Shared Computer Licensing is enabled
- Hides update notifications
- Disables First Run Experience and Office animations
- Disables hardware acceleration (better RDP/AVD performance)
- Configures OneDrive silent sign-in and Known Folder Move (when TenantId provided)
- Removes desktop shortcuts

---

### Microsoft Edge

**Script:** `MicrosoftEdge\Update-MicrosoftEdge.ps1`

Downloads the latest Microsoft Edge Stable MSI from Microsoft's enterprise endpoint and installs it silently.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Architecture` | String | `x64` | Target architecture: `x64` or `x86` |
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** Edge enterprise releases API (`edgeupdates.microsoft.com/api/products`).

**Auto-update lockdown:**
- Disables `edgeupdate` and `edgeupdatem` services
- Disables Edge update scheduled tasks
- Sets EdgeUpdate group policy to disable auto-updates
- Removes desktop shortcut

---

### Microsoft Teams

**Script:** `MicrosoftTeams\Update-MicrosoftTeams.ps1`

Downloads the Teams bootstrapper and provisions the latest Teams MSIX package for all users (new Teams v2, per-machine).

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-OfflineMsix` | String | | Path to a local MSIX file for offline installation |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Update method:** `teamsbootstrapper.exe -p` for per-machine MSIX provisioning. Detects installed version via `Get-AppxProvisionedPackage`.

**Download URL:** `https://go.microsoft.com/fwlink/?linkid=2243204`

**Auto-update lockdown:**
- Sets `HKLM:\SOFTWARE\Microsoft\Teams\disableAutoUpdate = 1`
- Removes desktop shortcut

> This script will also install Teams on a new Gold Image where Teams is not yet present.

---

### Node.js LTS

**Script:** `NodeJS\Update-NodeJS.ps1`

Resolves the current Node.js LTS release from the official release index and installs the x64 MSI machine-wide. The MSI installs to Program Files and adds Node to the machine PATH, so the runtime is shared by every session rather than installed into each user's profile container.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** `https://nodejs.org/dist/index.json`, taking the first entry with a non-false `lts` field (the index is ordered newest first). The installed version comes from the `node.exe` ProductVersion.

**Download URL:** `https://nodejs.org/dist/v{version}/node-v{version}-x64.msi` (served directly, so BITS with an `Invoke-WebRequest` fallback)

**Install arguments:** `msiexec /i <msi> /qn /norestart ALLUSERS=1`. Exit code 3010 is accepted as success with a reboot pending, 1618 (another install in progress) is logged as a warning, and any other non-zero code fails the run.

**Auto-update lockdown:**
- Sets `NO_UPDATE_NOTIFIER=1` system environment variable, suppressing the npm update notifier that would prompt users to update a runtime they cannot change
- Broadcasts `WM_SETTINGCHANGE` to propagate the environment variable immediately
- Re-reads the variable at Machine scope at the end of the run and warns if it did not stick

---

### Notepad++

**Script:** `NotepadPlusPlus\Update-NotepadPlusPlus.ps1`

Downloads the latest Notepad++ x64 installer from GitHub Releases and installs it silently.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `notepad-plus-plus/notepad-plus-plus`.

**Auto-update lockdown:**
- Modifies config XML to disable auto-update checks
- Removes GUP.exe (built-in updater plugin)
- Removes desktop shortcut

---

### Pandoc

**Script:** `Pandoc\Update-Pandoc.ps1`

Downloads the latest Pandoc x64 MSI installer from GitHub Releases and installs it silently.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `jgm/pandoc`. Detects installed version via `pandoc --version`.

**Notes:** No auto-update lockdown needed. Pandoc is a command-line tool with no self-update mechanism. Removes desktop shortcut if present.

---

### OneDrive

**Script:** `OneDrive\Update-OneDrive.ps1`

Downloads the latest OneDrive per-machine installer from Microsoft and installs it silently.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-TenantId` | String | | Entra ID tenant ID for Known Folder Move |
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Install method:** `OneDriveSetup.exe /allusers /silent` for per-machine installation (required for AVD).

**Auto-update lockdown:**
- Disables OneDrive Updater Service
- Disables OneDrive update scheduled tasks
- Sets registry policy to prevent self-update
- Configures OneDrive for AVD/VDI (silent sign-in, per-machine mode)

---

### PowerShell 7

**Script:** `PowerShell7\Update-PowerShell7.ps1`

Downloads the latest PowerShell 7.6 LTS MSI from GitHub Releases and installs it silently. PowerShell 7.7 and later ship no MSI, so the image stays on the 7.6 LTS line until the script is deliberately moved to MSIX.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install, apply customizations only |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Version detection:** GitHub Releases API for `PowerShell/PowerShell`. Uses `FileVersion` (not `ProductVersion`, which includes a SHA hash).

**MSI properties:** `ADD_EXPLORER_CONTEXT_MENU_OPENPOWERSHELL=1`, `REGISTER_MANIFEST=1`, `ADD_PATH=1`, `ENABLE_PSREMOTING=1`, `USE_MU=0`, `ENABLE_MU=0`

**Auto-update lockdown:**
- Sets `POWERSHELL_UPDATECHECK=Off` system environment variable
- `USE_MU=0` and `ENABLE_MU=0` disable Microsoft Update delivery
- Broadcasts `WM_SETTINGCHANGE` to propagate environment variable immediately

---

### VC++ 2015-2022 Redistributable

**Script:** `VCRedist\Update-VCRedist.ps1`

Downloads and installs the latest Visual C++ 2015-2022 Redistributable (both x64 and x86).

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install (detection only) |
| `-x64Only` | Switch | | Only install the x64 redistributable |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Download URLs:**
- `https://aka.ms/vs/17/release/vc_redist.x64.exe`
- `https://aka.ms/vs/17/release/vc_redist.x86.exe`

**Notes:** No auto-update lockdown needed. The VC++ Redistributable does not self-update. Handles exit code 1638 (same or newer already installed).

---

### WebRTC Redirector Service

**Script:** `WebRTCRedirector\Update-WebRTCRedirector.ps1`

Downloads and installs the latest Remote Desktop WebRTC Redirector Service MSI. This component provides media optimization for Teams on Azure Virtual Desktop.

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-SkipUpdate` | Switch | | Skip download/install (detection only) |
| `-KeepInstallers` | Switch | | Retain downloaded files after install |

**Download URL:** `https://aka.ms/msrdcwebrtcsvc/msi`

**Notes:** No auto-update lockdown needed. The WebRTC Redirector does not self-update. Verifies that the `RDWebRTCSvc` service is running with Automatic start type after installation.

---

## Common Script Patterns

All scripts follow these conventions:

| Pattern | Implementation |
|---|---|
| **Logging** | `Write-Host` with timestamps; all output also written to `%SystemRoot%\Logs\Software\` |
| **Error handling** | `Set-StrictMode -Version Latest` and `$ErrorActionPreference = "Stop"` with `try/catch` blocks |
| **Downloads** | BITS transfer with `Invoke-WebRequest` fallback; file size validation |
| **Registry writes** | Isolated `Set-RegistryValue` helper with independent `try/catch` |
| **Desktop shortcuts** | Cleaned from `$env:PUBLIC\Desktop` and `$env:USERPROFILE\Desktop` |
| **Installer cleanup** | Downloaded files removed after install unless `-KeepInstallers` is specified |
| **Admin check** | `#Requires -RunAsAdministrator` |

## Releases and Version Pinning

Gold images run tagged releases, not `main`. A release is a git tag in the form `vX.Y.Z` (semantic versioning) on a commit in `main`.

| Bump | When |
|---|---|
| Major (`X`) | A change that breaks existing `apps.json` files or command lines, such as a renamed or removed app or parameter |
| Minor (`Y`) | A new application, a new parameter, or a new AVD customization |
| Patch (`Z`) | A bug fix that changes no interface |

**How a run is pinned:**

- The one-liner URL names the tag, so the bootstrap comes from that tag.
- The bootstrap and orchestrator each carry the tag in `$ReleaseTag` / the `-GitHubRef` default. The bootstrap passes it to the orchestrator explicitly.
- The orchestrator resolves the ref to a commit SHA through the GitHub API and fetches every application script from that commit. The SHA is logged at start and in the summary report. If the API call fails, the run logs a WARN and fetches by tag name.

**Cutting a release:**

1. On a branch, set `$ReleaseTag` in `Invoke-GoldImage.ps1`, the `-GitHubRef` default in `Update-GoldImage.ps1`, and the tag in the README one-liners to the new version.
2. Merge the pull request to `main`.
3. Tag the merge commit and push the tag immediately. Until the tag exists, the bootstrap on `main` points at a tag that returns 404:
   ```bash
   git tag -a v1.1.0 -m "v1.1.0" <merge-commit-sha>
   git push origin v1.1.0
   ```
4. Publish a GitHub release for the tag with the change list.
5. Record the tag and commit SHA in the image update change record.

Tags are never moved or deleted after they are pushed. A fix ships as a new patch release.

## Requirements

- Windows Server 2019/2022 or Windows 10/11 (AVD session host)
- PowerShell 5.1 or later
- Run as Administrator
- Internet access to download installers (or use offline parameters where supported)

## License

Falcon Network Services LLC
