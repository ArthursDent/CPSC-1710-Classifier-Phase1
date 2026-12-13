param(
    [ValidateSet('Start', 'Status', 'Complete')]
    [string]$Action = 'Status'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$bootstrap = Join-Path $projectRoot 'outputs/cleanup-upload-bootstrap-20261212'
$rcloneExe = Join-Path $bootstrap 'portable/rclone-v1.76.1-windows-amd64/rclone.exe'
# Private auth files MUST be excluded from every preservation archive/upload.
$privateFolder = Join-Path $bootstrap 'private-auth-DO-NOT-UPLOAD'
$tokenOutput = Join-Path $privateFolder 'authorize.stdout'
$authLog = Join-Path $privateFolder 'authorize.stderr'
$configFile = Join-Path $privateFolder 'rclone.conf'
$processRecord = Join-Path $privateFolder 'process.json'

if ($Action -eq 'Start') {
    if (Test-Path -LiteralPath $privateFolder) {
        throw 'An auth attempt already exists. Inspect Status; do not overwrite credentials.'
    }
    New-Item -ItemType Directory -Path $privateFolder | Out-Null
    $authProcess = Start-Process -FilePath $rcloneExe -ArgumentList @(
        'authorize', 'drive', '--auth-no-open-browser', '--config', ('"' + $configFile + '"')
    ) -WindowStyle Hidden -RedirectStandardOutput $tokenOutput -RedirectStandardError $authLog -PassThru
    @{pid=$authProcess.Id; started_utc=[DateTime]::UtcNow.ToString('o')} |
        ConvertTo-Json | Set-Content -LiteralPath $processRecord -Encoding UTF8
    Write-Output 'Authorization started; run Status for the browser sign-in link.'
    exit
}

if (-not (Test-Path -LiteralPath $processRecord)) { throw 'No authorization attempt exists.' }

if ($Action -eq 'Complete') {
    if (Test-Path -LiteralPath $configFile) { throw 'Config already exists; refusing to overwrite it.' }
    $authRecord = Get-Content -LiteralPath $processRecord -Raw | ConvertFrom-Json
    $authProcess = Get-Process -Id $authRecord.pid -ErrorAction SilentlyContinue
    if ($authProcess) { throw 'Authorization is still running. Finish sign-in first.' }
    $authOutput = Get-Content -LiteralPath $tokenOutput -Raw
    $jsonStart = $authOutput.IndexOf('{')
    $jsonEnd = $authOutput.LastIndexOf('}')
    if ($jsonStart -lt 0 -or $jsonEnd -le $jsonStart) { throw 'No authorization token received.' }
    $token = $authOutput.Substring($jsonStart, $jsonEnd - $jsonStart + 1) | ConvertFrom-Json
    if (-not $token.access_token -or -not $token.refresh_token) { throw 'Incomplete authorization token.' }
    $compactToken = $token | ConvertTo-Json -Compress
    @('[cleanup_archive]', 'type = drive', 'scope = drive',
      'root_folder_id = 1hAuHNV5szuSRPIDEc8bzmiOTvXgmzy5N', ('token = ' + $compactToken)) |
        Set-Content -LiteralPath $configFile -Encoding ASCII
    Write-Output 'Drive configuration saved privately; archive folder access still needs checking.'
    exit
}

$authRecord = Get-Content -LiteralPath $processRecord -Raw | ConvertFrom-Json
$authRunning = [bool](Get-Process -Id $authRecord.pid -ErrorAction SilentlyContinue)
$authText = if (Test-Path -LiteralPath $authLog) { Get-Content -LiteralPath $authLog -Raw } else { '' }
$authLink = [regex]::Match([string]$authText, 'http://127\.0\.0\.1:\d+/auth\?state=[A-Za-z0-9_\-]+').Value
[pscustomobject]@{Running=$authRunning; SignInUrl=$authLink; ConfigReady=(Test-Path -LiteralPath $configFile)}
