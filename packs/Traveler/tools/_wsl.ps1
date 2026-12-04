# Shared helper: run a bash command inside WSL at this pack's folder and exit with its code.
# Git stays on Windows; only tests, lint and benchmarks run in WSL (see ../../docs/DEV_SETUP.md). The command runs in
# a copy of the whole Hard Counters checkout on WSL's own disk (../../tools/mirror.sh; the pack's tests read
# ../../), refreshed first: never edit that copy.
function Invoke-RepoWsl {
    param([Parameter(Mandatory = $true)][string]$Command)
    $pack = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $repo = (Resolve-Path (Join-Path $pack '..\..')).Path
    $sub = 'packs/' + (Split-Path $pack -Leaf)
    & wsl.exe --cd "$repo" -e bash tools/mirror.sh "$sub" "$Command" | Out-Host
    exit $LASTEXITCODE
}
