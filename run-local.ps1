<#
.SYNOPSIS
    Run WeRead from this project with the shared Windows data directory.
#>
[CmdletBinding()]
param(
  [ValidateRange(1, 2147483647)]
  [int]$DurationMinutes = 5,
  [string]$BookUrl = 'https://weread.qq.com/web/reader/24e32400813abbf82g011d29'
)

$ErrorActionPreference = 'Stop'
# Preserve native exit codes even if the PowerShell profile enables native error handling.
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

try {
  Push-Location -LiteralPath $PSScriptRoot
  try {
    $entryPoint = Join-Path $PSScriptRoot 'src\weread-challenge.js'
    if (-not (Test-Path -LiteralPath $entryPoint -PathType Leaf) -or
        -not (Test-Path -LiteralPath 'package.json' -PathType Leaf)) {
      throw 'Project files are missing. Keep this script in the WeRead project folder.'
    }

    $node = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue
    if (-not $node) {
      throw 'Node.js was not found on PATH. Install it and reopen PowerShell.'
    }

    if (-not (Test-Path -LiteralPath 'node_modules' -PathType Container)) {
      $npm = Get-Command npm.cmd -CommandType Application -ErrorAction SilentlyContinue
      if (-not $npm) {
        throw 'npm was not found on PATH. Install Node.js with npm and try again.'
      }
      Write-Host 'Installing project dependencies...'
      & $npm.Source install
      if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }

    $dataDirectory = Join-Path $PSScriptRoot 'data'
    $monitorConfigPath = Join-Path $dataDirectory 'monitor.json'
    $runArguments = @('run', '--weread-data-dir', $dataDirectory, '--weread-duration', $DurationMinutes, '--weread-selection=-1', "--default-book-url=$BookUrl")
    if (Test-Path -LiteralPath $monitorConfigPath -PathType Leaf) {
      try {
        $monitorConfig = Get-Content -LiteralPath $monitorConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
      } catch {
        throw 'Invalid data\monitor.json. Fix the monitor configuration and try again.'
      }
      if ($monitorConfig.enabled) { $runArguments += '--enable-email=false' }
    }

    Write-Host "Starting WeRead for $DurationMinutes minute(s). Book: $BookUrl. Log: $dataDirectory\output.log"
    & $node.Source $entryPoint @runArguments
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
      Write-Host "WeRead failed (exit code $exitCode). Check the log above." -ForegroundColor Red
    }
    exit $exitCode
  } finally {
    Pop-Location
  }
} catch {
  Write-Host "WeRead could not start: $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
