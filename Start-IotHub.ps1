param(
    [int]$Port = 0,
    [switch]$NoBrowser,
    [switch]$FirewallRule
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

. (Join-Path $Root 'server\HttpServer.ps1')
. (Join-Path $Root 'server\Store.ps1')
. (Join-Path $Root 'server\Rules.ps1')
. (Join-Path $Root 'server\Routes.ps1')

$hubConfigPath = Join-Path $Root 'config\hub.json'
$hubConfig = Get-Content -LiteralPath $hubConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($Port -le 0) {
    if ($hubConfig.port) { $Port = [int]$hubConfig.port } else { $Port = 8745 }
}

Initialize-HubStore -Path (Join-Path $Root 'data\hub-data.json')

if ($FirewallRule) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        netsh advfirewall firewall delete rule name="IOT Hub" | Out-Null
        netsh advfirewall firewall add rule name="IOT Hub" dir=in action=allow protocol=TCP localport=$Port | Out-Null
        Write-Host "Aturan firewall ditambahkan untuk port $Port." -ForegroundColor Green
    } else {
        Write-Warning 'Butuh Administrator untuk menambah aturan firewall.'
    }
}

$ip = Get-LanIpAddress
Write-Host ''
Write-Host '  IOT Hub' -ForegroundColor Cyan
Write-Host '  -------' -ForegroundColor Cyan
Write-Host "  HP / ESP32 : http://${ip}:$Port/" -ForegroundColor Yellow
Write-Host "  PC         : http://localhost:$Port/" -ForegroundColor Yellow
Write-Host ''
Write-Host '  Tekan Ctrl+C untuk berhenti.' -ForegroundColor DarkGray
Write-Host ''

if (-not $NoBrowser) { Start-Process "http://localhost:$Port/" }

try {
    Start-PhoneDeckServer -Port $Port -Handler {
        param($req, $stream)
        Invoke-HubRoute -Request $req -Stream $stream -Root $Root -Port $Port -HubConfig $hubConfig -HubConfigPath $hubConfigPath
    }
} catch [System.Net.Sockets.SocketException] {
    Write-Host "Tidak bisa memakai port $Port. Coba -Port 8746." -ForegroundColor Red
} finally {
    Write-Host 'Server berhenti.' -ForegroundColor DarkGray
}
