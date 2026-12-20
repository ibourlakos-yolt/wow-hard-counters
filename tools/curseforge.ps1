# Upload the bundle zip to CurseForge (the CI release job runs this after the GitHub release), or check first.
#   tools\curseforge.ps1 -Version 0.2.0-beta1 -Zip dist\HardCounters-0.2.0-beta1.zip -Notes release-notes.md
#   tools\curseforge.ps1 -Check                          look up the game version on CurseForge, upload nothing
#   tools\curseforge.ps1 -Version 0.2.0-beta1 -DryRun    print what would be sent, no network, no token
# The token comes from $env:CF_API_TOKEN (a GitHub Actions secret the maintainer makes on CurseForge; never in a
# file or a log). The project ID is "## X-Curse-Project-ID" and the game versions come from "## Interface" in
# HardCounters.toc (0.8.0: a list, one per client): 16001 -> "1.60.1". At least one WoW Forever version must exist
# on CurseForge, or nothing is sent; another client's version that CurseForge lacks is skipped with a warning.
# The release type follows the version: -alphaN Alpha, -betaN and -rcN Beta, none Release. The display name is
# "Hard Counters <version>" on every channel (2026-12-15, the user: alphas carry the work in progress, betas are
# release candidates; "(experimental)" is no longer added).
# Calls as in the BigWigs packager: GET /api/game/wow/versions, POST /api/projects/<id>/upload-file (multipart:
# "metadata" JSON and "file"), header x-api-token.
param(
    [string]$Version,
    [string]$Zip,
    [string]$Notes,
    [switch]$Check,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$site = 'https://wow.curseforge.com'
$FOREVER = 88568   # CurseForge's gameVersionTypeID for WoW Forever

$toc = Get-Content -Raw (Join-Path $repo 'HardCounters\HardCounters.toc')
if ($toc -notmatch '(?m)^## X-Curse-Project-ID:\s*(\d+)') { throw '## X-Curse-Project-ID not found in HardCounters.toc' }
$project = $Matches[1]
# (0.8.0) "## Interface: 16001, 16002, 120107, ..." lists every client the zip loads on; each becomes a game version.
if ($toc -notmatch '(?m)^## Interface:\s*([\d, ]+)') { throw '## Interface not found in HardCounters.toc' }
$interfaces = @($Matches[1] -split '[,\s]+' | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
# Interface MMmmpp -> M.mm.p (16001 -> 1.60.1, 120107 -> 12.1.7, 11509 -> 1.15.9).
function Get-GameVersion([int]$i) {
    '{0}.{1}.{2}' -f [math]::Floor($i / 10000), [math]::Floor(($i % 10000) / 100), ($i % 100)
}
# Forever's interfaces are 16xxx: at least one of them must be on CurseForge, or nothing is sent.
function Test-Forever([int]$i) { $i -ge 16000 -and $i -lt 20000 }
$gameVersions = @($interfaces | ForEach-Object { Get-GameVersion $_ })

if (-not $Check -and $Version -notmatch '^\d+\.\d+\.\d+(-(alpha|beta|rc)\d+)?$') { throw "Not a releasable version: '$Version'" }
$releaseType = switch -Regex ($Version) { '-alpha\d+$' { 'alpha' } '-(beta|rc)\d+$' { 'beta' } default { 'release' } }
$displayName = "Hard Counters $Version"

$listed = ($gameVersions -join ', ')
if ($Check) { "Project $project, game versions $listed (Interface $($interfaces -join ', '))" }
else { "Project $project, $releaseType, game versions $listed, display name '$displayName'" }

$token = $env:CF_API_TOKEN
if (-not $DryRun) {
    if (-not $token) { throw 'CF_API_TOKEN is not set (the CurseForge API token, a GitHub Actions secret)' }
    $raw = & curl.exe -sS --retry 3 -H "x-api-token: $token" "$site/api/game/wow/versions"
    if ($LASTEXITCODE -ne 0) { throw "Fetching CurseForge game versions failed (curl $LASTEXITCODE)" }
    $all = ($raw -join "`n") | ConvertFrom-Json
    $forever = @($all | Where-Object { $_.gameVersionTypeID -eq $FOREVER })
    "WoW Forever versions on CurseForge: " + (($forever | ForEach-Object { "$($_.name) (id $($_.id))" }) -join ', ')
    $gameVersionIds = @()
    $foreverFound = 0
    foreach ($i in $interfaces) {
        $name = Get-GameVersion $i
        # Forever's versions only from Forever's type; another client's by its name, when exactly one version has it
        $pool = if (Test-Forever $i) { $forever } else { @($all | Where-Object { $_.gameVersionTypeID -ne $FOREVER }) }
        $match = @($pool | Where-Object { $_.name -eq $name })
        if ($match.Count -eq 1) {
            $gameVersionIds += [int]$match[0].id
            if (Test-Forever $i) { $foreverFound++ }
            "Game version $name = id $($match[0].id) (type $($match[0].gameVersionTypeID))"
        } else {
            "WARNING: $($match.Count) CurseForge versions named $name (Interface $i): not tagged; add it to the file by hand"
        }
    }
    if ($foreverFound -eq 0) { throw "No WoW Forever version of $listed on CurseForge: nothing uploaded" }
} else {
    $gameVersionIds = @(0)
}
if ($Check) { return }

if (-not $Zip -or -not (Test-Path -LiteralPath $Zip)) { throw "Zip not found: $Zip" }
if (-not $Notes -or -not (Test-Path -LiteralPath $Notes)) { throw "Release notes not found: $Notes" }
$changelog = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Notes).Path, [Text.Encoding]::UTF8)
$metadata = [ordered]@{
    displayName   = $displayName
    gameVersions  = @($gameVersionIds)
    releaseType   = $releaseType
    changelog     = $changelog
    changelogType = 'markdown'
} | ConvertTo-Json -Compress
$metaPath = Join-Path ([IO.Path]::GetTempPath()) 'curseforge-metadata.json'
[IO.File]::WriteAllText($metaPath, $metadata, (New-Object System.Text.UTF8Encoding($false)))

if ($DryRun) {
    "Dry run: would upload $Zip ($((Get-Item -LiteralPath $Zip).Length) bytes) to $site/api/projects/$project/upload-file"
    $metadata
    return
}

$result = Join-Path ([IO.Path]::GetTempPath()) 'curseforge-result.json'
$code = & curl.exe -sS --retry 3 --retry-delay 10 -w '%{http_code}' -o $result -H "x-api-token: $token" `
    -F "metadata=<$metaPath" -F "file=@$((Resolve-Path -LiteralPath $Zip).Path)" "$site/api/projects/$project/upload-file"
if ($LASTEXITCODE -ne 0) { throw "Upload failed (curl $LASTEXITCODE)" }
if ($code -ne '200') {
    $body = if (Test-Path $result) { Get-Content -Raw $result } else { '' }
    throw "CurseForge answered $code`: $body"
}
"Uploaded to CurseForge: " + (Get-Content -Raw $result)
