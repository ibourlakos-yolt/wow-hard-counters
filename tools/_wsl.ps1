# Shared helper: run a bash command inside WSL and exit with its code.
# Git stays on Windows; only tests, lint and benchmarks run in WSL (see docs/DEV_SETUP.md). The command runs in a
# copy of this checkout on WSL's own disk (tools/mirror.sh), refreshed first: never edit that copy.
function Invoke-RepoWsl {
    param([Parameter(Mandatory = $true)][string]$Command)
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    & wsl.exe --cd "$repo" -e bash tools/mirror.sh '.' "$Command" | Out-Host
    exit $LASTEXITCODE
}
