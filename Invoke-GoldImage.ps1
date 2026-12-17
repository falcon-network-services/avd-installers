<#
.SYNOPSIS
    Bootstrap script that downloads and executes Update-GoldImage.ps1 from GitHub.

.DESCRIPTION
    Fetches the Update-GoldImage.ps1 orchestrator from a pinned release tag on GitHub
    and runs it. All parameters are passed through to the orchestrator.

    The release tag is pinned in $ReleaseTag below and matches the tag this copy of the
    bootstrap was published under. The orchestrator and every application script are
    fetched from that same ref, so one run uses one consistent version of the repository.
    Pass -GitHubRef to run a different tag, branch, or commit SHA (for example, a feature
    branch under test). Running from main is unpinned and is for testing only.

    Public repo one-liner (paste into elevated PowerShell; replace v1.1.0 with the
    release approved for this image):
    $f="$env:TEMP\Invoke-GoldImage.ps1";[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/falcon-network-services/avd-installers/v1.1.0/Invoke-GoldImage.ps1' -OutFile $f -UseBasicParsing;& $f;[System.IO.File]::Delete($f)

    Private repo one-liner (replace <PAT> with your token):
    $f="$env:TEMP\Invoke-GoldImage.ps1";$t="<PAT>";[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/falcon-network-services/avd-installers/v1.1.0/Invoke-GoldImage.ps1' -OutFile $f -UseBasicParsing -Headers @{Authorization="token $t"};& $f -GitHubToken $t;[System.IO.File]::Delete($f)

.NOTES
    Author: Falcon Network Services LLC
#>

#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Release this bootstrap belongs to. Bumped in the release commit before tagging, so the
# tag vX.Y.Z always contains a bootstrap and orchestrator that default to vX.Y.Z.
$ReleaseTag = "v1.1.0"

$repo = "falcon-network-services/avd-installers"
$ref  = $ReleaseTag
$tempScript = Join-Path $env:TEMP "Update-GoldImage.ps1"

# Read -GitHubToken and -GitHubRef (or its legacy name -GitHubBranch) from the pass-through
# arguments so this download uses the same credentials and ref as the orchestrator.
$headers = @{}
$refArgFound = $false
$pending = $null
foreach ($a in $args) {
    if ($pending) {
        if ($pending -eq 'token') { $headers['Authorization'] = "token $a" }
        else { $ref = [string]$a; $refArgFound = $true }
        $pending = $null
        continue
    }
    switch -Regex ([string]$a) {
        '^-GitHubToken:?$'                { $pending = 'token' }
        '^-(GitHubRef|GitHubBranch):?$'   { $pending = 'ref' }
    }
}

# Pin the orchestrator to the same ref explicitly rather than relying on its own default.
# Passed as a second (hashtable) splat: appending '-GitHubRef' to the $args array would bind
# it as a positional string, not as a named parameter.
$refParam = @{}
if (-not $refArgFound) {
    $refParam['GitHubRef'] = $ref
}

$url = "https://raw.githubusercontent.com/$repo/$ref/Update-GoldImage.ps1"

try {
    Write-Host "[Invoke-GoldImage] Bootstrap release: $ReleaseTag"
    if ($ref -ne $ReleaseTag) {
        Write-Warning "[Invoke-GoldImage] Running ref '$ref' instead of pinned release '$ReleaseTag'."
    }
    Write-Host "[Invoke-GoldImage] Downloading Update-GoldImage.ps1 from $repo @ $ref..."
    Invoke-WebRequest -Uri $url -OutFile $tempScript -UseBasicParsing -Headers $headers
    Unblock-File -Path $tempScript

    Write-Host "[Invoke-GoldImage] Executing Update-GoldImage.ps1..."
    & $tempScript @args @refParam
}
finally {
    # [IO.File]::Delete handles 8.3 short paths in $env:TEMP (e.g. C:\Users\FNS~1.TEC\...)
    # that Remove-Item cannot, and is a no-op if the file is already gone.
    if (Test-Path -LiteralPath $tempScript) {
        try { [System.IO.File]::Delete($tempScript) }
        catch { Write-Warning "Could not remove temporary script '$tempScript': $($_.Exception.Message)" }
    }
}
