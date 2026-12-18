# Serve site/ on http://localhost:8000/ to preview the GitHub Pages site, with Windows' own HttpListener.
# Usage, from the repo root: powershell -ExecutionPolicy Bypass -File tools\serve-site.ps1 [-Port 8000]
# Browsers block JavaScript modules on file:// addresses, so open the page through this, not from disk.
# Listens on localhost only (no admin rights needed, nothing outside this computer can reach it). Ctrl+C stops it.
param([int]$Port = 8000)

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\site'))
$types = @{
    '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'
    '.mjs' = 'text/javascript; charset=utf-8'; '.json' = 'application/json'; '.svg' = 'image/svg+xml'
    '.woff2' = 'font/woff2'; '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.ico' = 'image/x-icon'; '.txt' = 'text/plain; charset=utf-8'
}

# the port asked for, or the next free one of the 10 after it (WSL's relay or another server may hold 8000)
$listener = $null
foreach ($p in $Port..($Port + 10)) {
    $try = New-Object System.Net.HttpListener
    $try.Prefixes.Add("http://localhost:$p/")
    try { $try.Start(); $listener = $try; $Port = $p; break }
    catch { Write-Host "Port $p is in use, trying the next one." }   # a failed Start disposes the listener
}
if (-not $listener) {
    Write-Host "No free port from $($Port) to $($Port + 10). Pick another: tools\serve-site.ps1 -Port 9000"
    exit 1
}
Write-Host "Serving $root at http://localhost:$Port/  (Ctrl+C stops it)"
try {
    while ($listener.IsListening) {
        # wait in short steps so Ctrl+C gets through
        $pending = $listener.GetContextAsync()
        while (-not $pending.AsyncWaitHandle.WaitOne(200)) { }
        $ctx = $pending.Result
        $res = $ctx.Response
        $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/') -replace '/', '\'
        $file = [IO.Path]::GetFullPath((Join-Path $root $rel))
        if (Test-Path -LiteralPath $file -PathType Container) { $file = Join-Path $file 'index.html' }
        $inside = $file.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)   # no ..\ out of site\
        if ($inside -and (Test-Path -LiteralPath $file -PathType Leaf)) {
            $bytes = [IO.File]::ReadAllBytes($file)
            $type = $types[[IO.Path]::GetExtension($file).ToLowerInvariant()]
            $res.ContentType = if ($type) { $type } else { 'application/octet-stream' }
            $res.Headers['Cache-Control'] = 'no-store'
            $res.OutputStream.Write($bytes, 0, $bytes.Length)
        } else {
            $res.StatusCode = 404
            $msg = [Text.Encoding]::UTF8.GetBytes('Not found')
            $res.OutputStream.Write($msg, 0, $msg.Length)
            Write-Host "404 $($ctx.Request.Url.AbsolutePath)"
        }
        $res.Close()
    }
} finally {
    $listener.Stop()
    $listener.Close()
}
