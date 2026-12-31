# Read the two local CSV files from the same drive, after both games have exited.
# Uses only Windows PowerShell. No network calls or external packages.
param(
    [Parameter(Mandatory = $true)][string]$Driver,
    [Parameter(Mandatory = $true)][string]$Passenger
)
$ErrorActionPreference = 'Stop'
$culture = [Globalization.CultureInfo]::InvariantCulture

function Read-TripSummary([string]$Path) {
    $rows = @(Import-Csv -Encoding UTF8 -LiteralPath $Path | Where-Object { $_.scope -eq 'total' })
    if ($rows.Count -ne 1) { throw "Expected one completed trip in $Path. Close the game normally to flush its report." }
    return $rows[0]
}

function Read-TripMetric([object]$Row, [string]$Name) {
    $text = $Row.$Name
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $value = [double]::Parse($text, [Globalization.NumberStyles]::AllowDecimalPoint, $culture)
    if ([double]::IsInfinity($value) -or [double]::IsNaN($value)) { throw "Invalid value for $Name" }
    return $value
}

$baseline = Read-TripSummary $Driver
$guest = Read-TripSummary $Passenger
if ($baseline.role -notin @('host', 'solo') -or $guest.role -ne 'client') {
    throw 'Supply a driver report first and a passenger report second.'
}
if ($baseline.role -eq 'host' -and $baseline.transport -ne $guest.transport) {
    throw 'Host and passenger transports do not match.'
}
$driverTime = Read-TripMetric $baseline 'cruise_p95_ms'
$passengerTime = Read-TripMetric $guest 'cruise_p95_ms'
if ($driverTime -le 0 -or $passengerTime -le 0) {
    throw 'Both players must ride at 23-27 m/s with the menus closed.'
}
$ratio = $passengerTime / $driverTime
$join = Read-TripMetric $guest 'join_ms'
$seconds = Read-TripMetric $guest 'elapsed_s'
$gaps = Read-TripMetric $guest 'sequence_gaps'
$received = Read-TripMetric $guest 'snapshots'
$pings = Read-TripMetric $guest 'rtt_samples'
$resyncs = Read-TripMetric $guest 'resyncs'
if ($null -eq $seconds -or $null -eq $resyncs -or $received -lt 1) { throw 'Incomplete passenger measurements.' }

# Do not interpret snapshot gaps as packet loss. Neither visible smoothness
# nor the RTT/loss conditions of a test can be certified by frame times alone.
[pscustomobject][ordered]@{
    Transport = $guest.transport
    BaselineRole = $baseline.role
    DriverCruiseFrames = Read-TripMetric $baseline 'cruise_frames'
    PassengerCruiseFrames = Read-TripMetric $guest 'cruise_frames'
    DriverP95ms = $driverTime
    PassengerP95ms = $passengerTime
    RelativePercent = [Math]::Round(100 * $ratio, 2)
    WithinFrameBudget = ($ratio -le 1.20)
    JoinMs = $join
    JoinedWithin30s = if ($null -ne $join) { $join -le 30000 } else { $null }
    PassengerSeconds = $seconds
    Reached20Minutes = ($seconds -ge 1200)
    RoundTripSamples = $pings
    RoundTripMedianMs = Read-TripMetric $guest 'rtt_p50_ms'
    RoundTripP95ms = Read-TripMetric $guest 'rtt_p95_ms'
    ReceivedSnapshots = $received
    SkippedSequenceNumbers = $gaps
    Resyncs = $resyncs
    RequiresVideoReview = $true
}
