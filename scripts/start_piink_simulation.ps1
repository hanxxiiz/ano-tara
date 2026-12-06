param(
    [double]$Speed = 3,
    [double]$Interval = 5,
    [double]$StartDistance = 1500,
    [double]$DurationSeconds = 900,
    [switch]$InspectOnly
)

# Retain the original command while sharing configuration and login handling.
& (Join-Path $PSScriptRoot 'start_live_location_simulation.ps1') -Account 'piinkfurr@gmail.com' @PSBoundParameters
