param(
    [double]$Speed = 3,
    [double]$Interval = 5,
    [double]$StartDistance = 1500,
    [double]$DurationSeconds = 900,
    [switch]$InspectOnly
)

$ErrorActionPreference = 'Stop'
foreach ($entry in @(@('Speed', $Speed, 0), @('Interval', $Interval, 0.1),
                     @('StartDistance', $StartDistance, 0), @('DurationSeconds', $DurationSeconds, 0.1))) {
    if ([double]::IsNaN($entry[1]) -or [double]::IsInfinity($entry[1]) -or $entry[1] -lt $entry[2]) {
        throw "$($entry[0]) must be finite and at least $($entry[2])."
    }
}

$simulationRoot = Split-Path -Parent $PSScriptRoot
$appConfig = Get-Content -LiteralPath (Join-Path $simulationRoot 'lib/main.dart') -Raw
# Reuse ONLY public application configuration. Never read a service-role key.
$urlMatch = [regex]::Match($appConfig, "url:\s*'([^']+)'", 'Singleline')
$keyMatch = [regex]::Match($appConfig, "(?:publishableKey|anonKey):\s*'([^']+)'", 'Singleline')
if (-not $urlMatch.Success -or -not $keyMatch.Success) {
    throw 'Public Supabase configuration was not found in lib/main.dart.'
}
if (-not (Get-Command py -ErrorAction SilentlyContinue)) {
    throw 'Python launcher py is unavailable. Install Python 3.10 or newer.'
}

$simulationAccount = 'piinkfurr@gmail.com'
$simulationCredential = Get-Credential -UserName $simulationAccount -Message 'Piinkfurr password for the GPS simulator (entered locally)'
if ($null -eq $simulationCredential) { throw 'Simulation cancelled.' }
if ($simulationCredential.UserName -ine $simulationAccount) {
    throw 'This launcher only simulates piinkfurr@gmail.com.'
}
$savedEnvironment = @{}
foreach ($name in @('SUPABASE_URL', 'SUPABASE_ANON_KEY', 'ANOTARA_SIM_EMAIL', 'ANOTARA_SIM_PASSWORD')) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    $env:SUPABASE_URL = $urlMatch.Groups[1].Value
    $env:SUPABASE_ANON_KEY = $keyMatch.Groups[1].Value
    $env:ANOTARA_SIM_EMAIL = $simulationAccount
    $env:ANOTARA_SIM_PASSWORD = $simulationCredential.GetNetworkCredential().Password
    $simulationArgs = @((Join-Path $PSScriptRoot 'simulate_live_location.py'),
        '--account', $simulationAccount, '--meeting', 'cebu',
        '--speed', $Speed.ToString([Globalization.CultureInfo]::InvariantCulture),
        '--interval', $Interval.ToString([Globalization.CultureInfo]::InvariantCulture),
        '--start-distance', $StartDistance.ToString([Globalization.CultureInfo]::InvariantCulture),
        '--duration', $DurationSeconds.ToString([Globalization.CultureInfo]::InvariantCulture))
    if ($InspectOnly) { $simulationArgs += '--inspect' }
    Write-Host 'Watch [TEST] Cebu GPS Routing on the phone as testinguser@gmail.com.'
    Write-Host 'Piinkfurr starts at a synthetic point north of SM Seaside and approaches it. Type pause, resume, stop or quit.'
    & py @simulationArgs
    if ($LASTEXITCODE -ne 0) { throw 'Simulation exited with an error. See its message above.' }
} finally {
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
    $simulationCredential = $null
}
