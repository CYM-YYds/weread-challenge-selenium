<#
.SYNOPSIS
    Start a 10-minute WeRead session using the standard local launcher.
#>
[CmdletBinding()]
param(
  [ValidateRange(1, 2147483647)]
  [int]$DurationMinutes = 10
)

& (Join-Path $PSScriptRoot 'run-local.ps1') -DurationMinutes $DurationMinutes
exit $LASTEXITCODE
