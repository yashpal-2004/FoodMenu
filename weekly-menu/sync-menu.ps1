$ErrorActionPreference = 'Stop'
$sourceUrl = 'https://ru-print.vercel.app/'
$targetPath = Join-Path $PSScriptRoot 'index.html'
$logPath = Join-Path $PSScriptRoot 'menu-sync.log'

try {
    $page = (Invoke-WebRequest -Uri $sourceUrl -UseBasicParsing -TimeoutSec 30).Content
    $chunkMatch = [regex]::Match($page, '/_next/static/chunks/app/page-[^"?]+\.js')
    if (-not $chunkMatch.Success) { throw 'Could not locate the published menu bundle.' }

    $bundleUrl = 'https://ru-print.vercel.app' + $chunkMatch.Value
    $bundle = (Invoke-WebRequest -Uri $bundleUrl -UseBasicParsing -TimeoutSec 30).Content
    $menuMatch = [regex]::Match($bundle, '(?<name>[A-Za-z_$][A-Za-z0-9_$]*)=\{Monday:\{breakfast:\[')
    if (-not $menuMatch.Success) { throw 'Could not locate the weekly menu in the published bundle.' }

    $menuStart = $bundle.IndexOf('{Monday:', $menuMatch.Index)
    $depth = 0
    $quote = [char]0
    $escaped = $false
    $menuEnd = -1
    for ($i = $menuStart; $i -lt $bundle.Length; $i++) {
        $ch = $bundle[$i]
        if ($quote -ne [char]0) {
            if ($escaped) { $escaped = $false; continue }
            if ($ch -eq [char]92) { $escaped = $true; continue }
            if ($ch -eq $quote) { $quote = [char]0 }
            continue
        }
        if ($ch -eq [char]34 -or $ch -eq [char]39) { $quote = $ch; continue }
        if ($ch -eq [char]123) { $depth++ }
        elseif ($ch -eq [char]125) {
            $depth--
            if ($depth -eq 0) { $menuEnd = $i + 1; break }
        }
    }
    if ($menuEnd -lt 0) { throw 'The published menu data is incomplete.' }
    $remoteMenu = $bundle.Substring($menuStart, $menuEnd - $menuStart)

    $localPage = [System.IO.File]::ReadAllText($targetPath)
    $localStart = $localPage.IndexOf('const menu=')
    if ($localStart -lt 0) { throw 'Could not locate the local menu block.' }
    $dataStart = $localStart + 'const menu='.Length
    $separator = [regex]::Match($localPage.Substring($dataStart), ';\s*const days=')
    if (-not $separator.Success) { throw 'Could not locate the end of the local menu block.' }
    $localEnd = $dataStart + $separator.Index
    $localMenu = $localPage.Substring($dataStart, $localEnd - $dataStart)
    if ($localMenu -ceq $remoteMenu) {
        $message = "$(Get-Date -Format s) Menu is already current."
        Add-Content -LiteralPath $logPath -Value $message
        Write-Output $message
        exit 0
    }

    $updatedPage = $localPage.Substring(0, $dataStart) + $remoteMenu + $localPage.Substring($localEnd)
    [System.IO.File]::WriteAllText($targetPath, $updatedPage, [System.Text.UTF8Encoding]::new($false))
    $message = "$(Get-Date -Format s) Updated the weekly menu from RU Print."
    Add-Content -LiteralPath $logPath -Value $message
    Write-Output $message
}
catch {
    $message = "$(Get-Date -Format s) Menu sync failed: $($_.Exception.Message)"
    Add-Content -LiteralPath $logPath -Value $message
    Write-Error $message
    exit 1
}

