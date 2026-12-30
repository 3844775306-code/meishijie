# Targeted: .\tools\check_street.ps1 -Godot '...\Godot_console.exe' -Cases cook,gear
# Final only: .\tools\check_street.ps1 -Godot '...\Godot_console.exe' -Final
[CmdletBinding()]
param(
    [string]$Godot = "godot",
    [string[]]$Cases = @(),
    [switch]$Network,
    [switch]$FreshRoom,
    [switch]$Final
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$engine = (Get-Command -Name $Godot -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$logs = Join-Path $root '.cache'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$batch = "street_" + (Get-Date -Format "yyyyMMdd_HHmmss") + "_$PID"
$allCases = @(Select-String -LiteralPath (Join-Path $PSScriptRoot "street_test.gd") -Pattern '^func _case_(\w+)\(' | ForEach-Object { $_.Matches[0].Groups[1].Value })
if ($Final -and ($Network -or $FreshRoom -or $Cases.Count)) { throw "Use -Final on its own." }
if ($Final) {
    $Cases = $allCases
    $Network = $true
    $FreshRoom = $true
}
if (-not $Network -and -not $FreshRoom -and -not $Cases.Count) { throw "Select -Cases, -Network, -FreshRoom, or -Final." }
$chosen = @()
foreach ($name in $Cases) {
    foreach ($case in $name.Split(',')) {
        if ($case -cnotin $allCases) { throw "Unknown case: $case. Choices: $allCases" }
        if ($chosen -cnotcontains $case) { $chosen += $case }
    }
}
$failed = [System.Collections.Generic.List[string]]::new()
function Start-StreetCheck([string]$Name, [string[]]$Arguments) {
    $prefix = $batch + '_' + $Name
    $params = @('--headless','--path','.', '--log-file',".cache/$prefix.log") + $Arguments
    $process = Start-Process -FilePath $engine -WorkingDirectory $root -ArgumentList $params -WindowStyle Hidden -PassThru -RedirectStandardOutput "$logs\$prefix.out" -RedirectStandardError "$logs\$prefix.err"
    return @{ Name = $Name; Process = $process; File = "$logs\$prefix.log"; Err = "$logs\$prefix.err" }
}

function Confirm-StreetCheck($Check, [string]$Success) {
    $Check.Process.WaitForExit()
    Write-Host "Log $($Check.File)"
    $lines = @()
    if (Test-Path -LiteralPath $Check.File) {
        $lines = @(Get-Content -Encoding UTF8 -LiteralPath $Check.File)
    }
    $diagnostics = $lines + @(Get-Content -Encoding UTF8 -LiteralPath $Check.Err)
    $alerts = @($diagnostics | Where-Object { $_ -cmatch 'SCRIPT ERROR:|^ERROR:|^WARNING:|^FLOW (FAIL|TIMEOUT)|^\[FAIL\]|^STREET FAIL|^NET \w+ FAIL|^\s*\u2718' } | Select-Object -Unique)
    $lines | Where-Object { $_ -match '^(CAMPAIGN OK|VOYAGE errors=|FLOW OK|STREET OK|NET \w+ OK|\[case\]|\[balance\] 48 days|\[balance\] D48 )' } | ForEach-Object { Write-Host $_ }
    if ($Check.Process.ExitCode -ne 0 -or $alerts.Count -or -not ($lines -match $Success)) {
        $failed.Add($Check.Name)
        $alerts | Select-Object -First 30 | ForEach-Object { Write-Host $_ }
        Write-Host "Failed $($Check.Name) with exit code $($Check.Process.ExitCode)"
    }
}
$offline = @('--fixed-fps','60','--quit-after','18000')
if ($Final) {
    $campaign = Start-StreetCheck 'campaign' ($offline + @('res://tools/campaign_test.tscn'))
    Confirm-StreetCheck $campaign '^CAMPAIGN OK'
    $voyage = Start-StreetCheck 'voyage' ($offline + @('res://tools/voyage_test.tscn'))
    Confirm-StreetCheck $voyage '^VOYAGE errors=0'
    $flow = Start-StreetCheck 'flow' ($offline + @('res://tools/flow_test.tscn'))
    Confirm-StreetCheck $flow '^FLOW OK'
}
$fixedCases = @($chosen | Where-Object { $_ -ne 'records' })
if ($fixedCases.Count) {
    $street = Start-StreetCheck 'cases' ($offline + @('res://tools/street_test.tscn','--') + $fixedCases)
    Confirm-StreetCheck $street '^STREET OK'
}
if ($chosen -contains 'records') {
    # Check a cold kitchen load on a real clock, independently of caches and the accelerated frame budget.
    $record = Start-StreetCheck 'records' @('--max-fps','60','--quit-after','7200','res://tools/street_test.tscn','--','records')
    Confirm-StreetCheck $record '^STREET OK'
}
function Test-StreetNetwork([string]$Prefix, [int]$Port) {
    $netFlags = @('--max-fps','60','--quit-after','7200','res://tools/net_test.tscn','--',"--port=$port")
    if ($Prefix) {
        # One shared token per pair. A slow host must actually open its room before the guest joins.
        $netFlags += @('--fresh', ('--room-id=' + [Guid]::NewGuid().ToString('N')))
    }
    $room = Start-StreetCheck ($Prefix + 'host') ($netFlags + @('--host'))
    $guest = Start-StreetCheck ($Prefix + 'client') ($netFlags + @('--join'))
    Confirm-StreetCheck $room '^NET host OK'
    Confirm-StreetCheck $guest '^NET client OK'
}
$testPort = 22000 + ($PID % 12000)
if ($Network) { Test-StreetNetwork '' $testPort }
if ($FreshRoom) { Test-StreetNetwork 'fresh_' ($testPort + 1) }
if ($failed.Count) { throw "Failed checks: $failed" }
Write-Host "All selected checks passed."
