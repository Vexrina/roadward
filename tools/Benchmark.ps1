param(
    [ValidateSet('Drive','Stream','Memory','Dusk')]
    [string]$Mode = 'Drive'
)
$ErrorActionPreference = 'Stop'
$folder = Join-Path ([Environment]::GetFolderPath('MyDocuments')) ('Roadward-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $folder | Out-Null
$log = Join-Path $folder 'benchmark.log'
$script = if ($Mode -eq 'Stream') { 'stream_bench' } else { 'driving_bench' }
$options = "--resolution 1920x1080 --disable-vsync --audio-driver Dummy --log-file `"$log`" --script res://bench/$script.gd -- --seed=107 --trace"
if ($Mode -eq 'Memory') { $options += ' --seconds=1800' }
if ($Mode -eq 'Dusk') { $options += ' --dusk --seconds=18' }
$game = Start-Process -FilePath (Join-Path $PSScriptRoot 'Roadward.exe') -WorkingDirectory $PSScriptRoot -ArgumentList $options -PassThru
$peak = 0L
$limit = if ($Mode -eq 'Memory') { 2400 } else { 600 }
$timer = [Diagnostics.Stopwatch]::StartNew()
$memory = Join-Path $folder 'memory.csv'
'elapsed_ms,working_set_bytes,peak_bytes' | Set-Content -Path $memory -Encoding ascii
while (-not $game.WaitForExit(1000)) {
    $game.Refresh()
    if ($game.HasExited) { break }
    if ($timer.Elapsed.TotalSeconds -gt $limit) {
        $game.Kill()
        throw "Benchmark timed out. See $log"
    }
    $peak = [Math]::Max($peak,$game.PeakWorkingSet64)
    "$($timer.ElapsedMilliseconds),$($game.WorkingSet64),$peak" | Add-Content -Path $memory -Encoding ascii
}
Write-Output "Log: $log"
Write-Output "Peak working set in bytes: $peak"
if ($game.ExitCode -ne 0) { throw "Roadward exit code $($game.ExitCode)" }
$report = Get-Content -LiteralPath $log -Encoding UTF8
if ($Mode -eq 'Stream') {
    if (-not ($report -match '^Peak static allocator') -or @($report -match '^Seed ').Count -ne 10) {
        throw "Incomplete stream benchmark. See $log"
    }
} else {
    $files = @($report -match '^Trace CSV ')
    if (-not ($report -match 'scenario PASS') -or $files.Count -ne 1) {
        throw "Incomplete driving benchmark. See $log"
    }
    foreach ($line in $files) {
        Copy-Item -LiteralPath ($line -replace '^Trace CSV ', '') -Destination $folder
    }
}
$report -match '^Seed |^Drive metres|^Headlights |^Main queue |^\| (stream )?frame '
