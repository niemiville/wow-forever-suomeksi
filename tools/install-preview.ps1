param(
    [Parameter(Mandatory = $true)]
    [string] $Archive,
    [string] $AddOns = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns'
)

$ErrorActionPreference = 'Stop'
$addon = 'wow-ikuisesti-suomeksi'
$zip = (Get-Item -LiteralPath $Archive).FullName
$root = Get-Item -LiteralPath $AddOns
if (-not $root.PSIsContainer -or $root.Name -ne 'AddOns') {
    throw "Invalid AddOns directory: $AddOns"
}
$installed = Join-Path $root.FullName $addon
if (Test-Path -LiteralPath $installed) {
    $current = Get-Item -LiteralPath $installed
    if (-not $current.PSIsContainer -or ($current.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "The addon's current path is not a regular directory: $installed"
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$package = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    foreach ($entry in $package.Entries) {
        if ($entry.FullName -notmatch "^$addon/(?:[a-zA-Z0-9_.-]+/)*[a-zA-Z0-9_.-]*/?$" -or
            ($entry.FullName.Split('/') -contains '..') -or ($entry.FullName.Split('/') -contains '.')) {
            throw "Unexpected archive entry: $($entry.FullName)"
        }
    }
} finally {
    $package.Dispose()
}

$stage = Join-Path $root.Parent.FullName ('.wis-update-' + [guid]::NewGuid().ToString('N'))
$stage = [IO.Path]::GetFullPath($stage)
if ([IO.Path]::GetDirectoryName($stage) -ne $root.Parent.FullName) {
    throw "Invalid staging directory: $stage"
}
$old = Join-Path $stage 'previous'
$incoming = Join-Path $stage $addon
$oldMoved = $false
$newMoved = $false
$keepStage = $false
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $stage
    $toc = Get-Content -LiteralPath (Join-Path $incoming "$addon.toc")
    $version = $toc | Select-String '^## Version:\s*(\S+)$' | ForEach-Object { $_.Matches[0].Groups[1].Value }
    if (-not $version) { throw 'Addon version is missing from the manifest.' }
    foreach ($line in $toc) {
        if ($line -match '^[A-Za-z0-9_][A-Za-z0-9_\\.-]*\.lua$' -and
            -not (Test-Path -LiteralPath (Join-Path $incoming $line) -PathType Leaf)) {
            throw "Missing addon file: $line"
        }
    }
    $files = Get-ChildItem -LiteralPath $incoming -File -Recurse | ForEach-Object {
        @{ Relative = $_.FullName.Substring($incoming.Length + 1); Hash = (Get-FileHash -LiteralPath $_.FullName).Hash }
    }
    if (Test-Path -LiteralPath $installed) {
        Move-Item -LiteralPath $installed -Destination $old
        $oldMoved = $true
    }
    Move-Item -LiteralPath $incoming -Destination $installed
    $newMoved = $true
    foreach ($file in $files) {
        if ((Get-FileHash -LiteralPath (Join-Path $installed $file.Relative)).Hash -ne $file.Hash) {
            throw "Installed file does not match the archive: $($file.Relative)"
        }
    }
    Write-Output "Installed $addon $version and verified $($files.Count) files."
} catch {
    $failure = $_
    try {
        if ($newMoved) { Move-Item -LiteralPath $installed -Destination (Join-Path $stage 'failed') }
        if ($oldMoved) { Move-Item -LiteralPath $old -Destination $installed }
    } catch {
        $keepStage = $true
        throw "Installation failed ($failure) and the rollback also failed ($_). Files are still at $stage."
    }
    throw $failure
} finally {
    if (-not $keepStage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
