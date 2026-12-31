param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9]{2}$')]
    [string]$Session,
    [string]$Game = (Join-Path $PSScriptRoot 'Roadward.exe'),
    [string]$Out = (Join-Path (Get-Location) 'playtest-logs'),
    [switch]$Network
)
$ErrorActionPreference = 'Stop'
$binary = Get-Item -LiteralPath $Game
if ($binary.Extension -ne '.exe') { throw 'Expected Roadward.exe' }

# Isolate both Godot data roots for this child only. The observer retains
# the profile locally if a run is interrupted and needs investigation.
$label = $Session + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 10)
$profileRoot = Join-Path $env:LOCALAPPDATA ("Roadward\Playtests\" + $label)
$localRoot = Join-Path $profileRoot 'Local'
New-Item -ItemType Directory -Path $localRoot -Force | Out-Null
New-Item -ItemType Directory -Path $Out -Force | Out-Null
Write-Output "Session $Session. Private profile at $profileRoot"

$options = New-Object System.Diagnostics.ProcessStartInfo
$options.FileName = $binary.FullName
$options.WorkingDirectory = $binary.DirectoryName
$options.UseShellExecute = $false
$options.Arguments = '-- --playtest'
if ($Network) { $options.Arguments += ' --network-report' }
$options.EnvironmentVariables['APPDATA'] = $profileRoot
$options.EnvironmentVariables['LOCALAPPDATA'] = $localRoot
$gameProcess = [System.Diagnostics.Process]::Start($options)
$gameProcess.WaitForExit()

# Only export requested CSVs. Saves, keys, settings and photos stay private.
$journals = @(Get-ChildItem -LiteralPath $profileRoot -File -Recurse -Filter 'playtest-*.csv' | Sort-Object Name)
$seq = 0
foreach ($file in $journals) {
    $seq++
    $target = Join-Path $Out ('playtest-{0}-{1:D2}.csv' -f $label, $seq)
    Copy-Item -LiteralPath $file.FullName -Destination $target
    Write-Output "Journal $target"
}
if ($Network) {
    $count = 0
    foreach ($file in (Get-ChildItem -LiteralPath $profileRoot -File -Recurse -Filter 'frames-*.csv' | Sort-Object Name)) {
        $count++
        $target = Join-Path $Out ('frames-{0}-{1:D2}.csv' -f $label, $count)
        Copy-Item -LiteralPath $file.FullName -Destination $target
        Write-Output "Frame report $target"
    }
    if ($count -eq 0) { Write-Warning 'No frame reports. Start a trip to create one.' }
}
if ($gameProcess.ExitCode -ne 0) { throw "Roadward exit code $($gameProcess.ExitCode)" }
if ($seq -eq 0) { Write-Warning 'No playtest journals. Start a trip to create one.' }
