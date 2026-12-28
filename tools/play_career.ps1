# Isolated, action-level career run. See the playtest report for strategy definitions.
# Example: .\tools\play_career.ps1 -Godot '...\Godot_console.exe' -Policy solo -Days 48
[CmdletBinding()]
param(
    [string]$Godot = "godot",
    [ValidateSet("solo", "fried", "cold", "premium", "crew", "expand", "copy", "idle", "burger", "mixed", "wok")]
    [string]$Policy = "expand",
    [ValidateRange(1,120)][int]$Days = 48,
    [int]$Seed = 8043,
    [ValidateRange(0,3)][int]$Seating = 3,
    [ValidateRange(0.8,1.2)][double]$Markup = 1.1,
    [string]$Resume = "new"
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$engine = (Get-Command -Name $Godot -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$logs = Join-Path $root '.cache/rebalance'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
if ($Resume -cne "new") {
    if ($Resume -cnotmatch '^res://\.cache/([a-zA-Z0-9_-]+/)+[a-zA-Z0-9_-]+\.json$') {
        throw 'Resume expects an isolated res://.cache/.../dayNN.json result.'
    }
    $path = Join-Path $root $Resume.Substring(6)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing result: $Resume" }
}
$prefix = ".cache/rebalance/$($Policy.ToLowerInvariant())_$($Seed)_$(Get-Date -Format 'yyyyMMdd_HHmmss_fff')_$PID"
$flags = @('--headless', '--path', '.', '--disable-render-loop', '--log-file', "$prefix.log",
    '--fixed-fps', '30', '--quit-after', (30 * ($Days * 160 + 20)),
    'res://tools/career_play.tscn', '--', $Policy.ToLowerInvariant(), $Days, $Seed, $Resume, $Seating,
    $Markup.ToString([Globalization.CultureInfo]::InvariantCulture))
$proc = Start-Process -FilePath $engine -WorkingDirectory $root -ArgumentList $flags -WindowStyle Hidden -PassThru -RedirectStandardOutput "$root/$prefix.out" -RedirectStandardError "$root/$prefix.err"
Write-Host "Career PID $($proc.Id)  $prefix.log"
$proc.WaitForExit()
$lines = @(Get-Content -LiteralPath "$root/$prefix.log" -Encoding UTF8)
$alerts = @(($lines + @(Get-Content -LiteralPath "$root/$prefix.err" -Encoding UTF8)) |
    Where-Object { $_ -cmatch '^((SCRIPT )?ERROR:|WARNING:|\[play-error\])' } | Select-Object -Unique)
$lines | Where-Object { $_ -cmatch '^\[(play|end|finished)\]' } | ForEach-Object { Write-Host $_ }
if ($proc.ExitCode -ne 0 -or $alerts.Count -or -not ($lines -cmatch '^\[finished\]')) {
    $alerts | Select-Object -First 12 | ForEach-Object { Write-Host $_ }
    throw "Incomplete run. See $prefix.log and $prefix.err"
}
