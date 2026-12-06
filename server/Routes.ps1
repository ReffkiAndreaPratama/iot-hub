# Routing HTTP hub IOT

function Get-LanIpAddress {
    try {
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Sort-Object RouteMetric | Select-Object -First 1
        if ($route) {
            $addr = Get-NetIPAddress -InterfaceIndex $route.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if ($addr -and $addr.IPAddress) { return $addr.IPAddress }
        }
    } catch { }
    return '127.0.0.1'
}

function Get-JsonBody {
    param($Request)
    $text = Read-BodyText -Request $Request
    if (-not $text.Trim()) { return $null }
    return ($text | ConvertFrom-Json)
}

function Get-SafeId {
    param([string]$Id)
    $safe = ($Id -replace '[^a-zA-Z0-9\-_]', '').ToLowerInvariant()
    if ($safe.Length -gt 40) { $safe = $safe.Substring(0, 40) }
    if (-not $safe) { $safe = 'tanpa-nama' }
    return $safe
}

function Invoke-DeviceUrl {
    param([string]$Url)
    if (-not $Url) { return @{ ok = $true; message = 'tanpa URL' } }
    try {
        $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 4
        return @{ ok = $true; message = "HTTP $([int]$resp.StatusCode)" }
    } catch {
        return @{ ok = $false; message = $_.Exception.Message }
    }
}

function Get-HubDataView {
    param($HubConfig)

    $sensors = @()
    foreach ($id in @($script:HubData.sensors.Keys)) {
        $entry = $script:HubData.sensors[$id]
        $name = $id
        $unit = ''
        if ($HubConfig.sensors -and $HubConfig.sensors.PSObject.Properties[$id]) {
            $meta = $HubConfig.sensors.$id
            if ($meta.name) { $name = $meta.name }
            if ($meta.unit) { $unit = $meta.unit }
        }
        $sensors += @{
            id      = $id
            name    = $name
            unit    = $unit
            values  = $entry.values
            time    = $entry.time
            history = @($entry.history)
        }
    }

    $devices = @()
    $ids = @()
    if ($HubConfig.devices) { $ids += @($HubConfig.devices.PSObject.Properties | ForEach-Object { $_.Name }) }
    if ($script:HubData.devices) { $ids += @($script:HubData.devices.Keys) }
    foreach ($id in ($ids | Select-Object -Unique)) {
        $name = $id
        $urlOn = ''
        $urlOff = ''
        if ($HubConfig.devices -and $HubConfig.devices.PSObject.Properties[$id]) {
            $meta = $HubConfig.devices.$id
            if ($meta.name) { $name = $meta.name }
            $urlOn = [string]$meta.on
            $urlOff = [string]$meta.off
        }
        $entry = $script:HubData.devices[$id]
        $state = 'off'
        $time = ''
        if ($entry) { $state = [string]$entry.state; $time = [string]$entry.time }
        $devices += @{
            id    = $id
            name  = $name
            state = $state
            time  = $time
            hasUrl = [bool]($urlOn -or $urlOff)
        }
    }

    return @{ ok = $true; sensors = $sensors; devices = $devices }
}

function Invoke-HubRoute {
    param($Request, $Stream, [string]$Root, [int]$Port, $HubConfig)

    $method = $Request.Method
    $path = $Request.Path

    try {
        # CORS preflight (mis. Family Board di port lain menembak API hub)
        if ($method -eq 'OPTIONS') {
            Send-HttpResponse -Stream $Stream -StatusCode 204 -ContentType $null -Body ([byte[]]@()) -ExtraHeaders @{
                'Access-Control-Allow-Methods' = 'GET, POST, PUT, DELETE, OPTIONS'
                'Access-Control-Allow-Headers' = 'Content-Type, X-Deck-Pin'
                'Access-Control-Max-Age'       = '600'
            }
            return
        }

        if ($path -eq '/api/info') {
            Send-JsonResponse -Stream $Stream -Data @{
                ip = Get-LanIpAddress; port = $Port; hostname = $env:COMPUTERNAME; version = '1.0.0'
            }
            return
        }

        if ($path -eq '/api/data') {
            Send-JsonResponse -Stream $Stream -Data (Get-HubDataView -HubConfig $HubConfig)
            return
        }

        if ($path -match '^/api/sensors/(.+)$') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $id = Get-SafeId -Id $Matches[1]
            $values = $null
            try { $values = Get-JsonBody -Request $Request } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Body bukan JSON valid' }
                return
            }
            if ($null -eq $values) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Body kosong (kirim JSON, mis. {"temp": 29.5})' }
                return
            }
            $entry = Add-SensorReading -Id $id -Values $values
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; id = $id; time = $entry.time }
            return
        }

        if ($path -match '^/api/devices/(.+)$') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $id = Get-SafeId -Id $Matches[1]
            $payload = Get-JsonBody -Request $Request
            $state = ''
            if ($payload -and $payload.state) { $state = [string]$payload.state }
            if ($state -notin @('on', 'off', 'toggle')) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Field "state" harus on, off, atau toggle' }
                return
            }

            $entry = $script:HubData.devices[$id]
            $current = 'off'
            if ($entry) { $current = [string]$entry.state }
            if ($state -eq 'toggle') { if ($current -eq 'on') { $state = 'off' } else { $state = 'on' } }
            $on = ($state -eq 'on')

            # Simpan state DULU supaya poll UI langsung melihat perubahan,
            # lalu coba hubungi URL perangkat.
            $entry = Set-DeviceState -Id $id -On $on

            $urlResult = @{ ok = $true; message = 'tanpa URL' }
            if ($HubConfig.devices -and $HubConfig.devices.PSObject.Properties[$id]) {
                $meta = $HubConfig.devices.$id
                $url = ''
                if ($on) { $url = [string]$meta.on } else { $url = [string]$meta.off }
                $urlResult = Invoke-DeviceUrl -Url $url
            }

            Send-JsonResponse -Stream $Stream -Data @{
                ok = $true; id = $id; state = $entry.state; device = $urlResult
            }
            return
        }

        # ---------- static ----------
        if ($path -eq '/') { $path = '/index.html' }
        if ($path -match '\.\.') {
            Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Path tidak valid' }
            return
        }
        $relative = $path.TrimStart('/') -replace '/', [System.IO.Path]::DirectorySeparatorChar
        $full = Join-Path (Join-Path $Root 'public') $relative
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
            $mime = 'application/octet-stream'
            if ($script:MimeTypes.ContainsKey($ext)) { $mime = $script:MimeTypes[$ext] }
            $bytes = [System.IO.File]::ReadAllBytes($full)
            Send-HttpResponse -Stream $Stream -StatusCode 200 -ContentType $mime -Body $bytes
            return
        }

        Send-HttpResponse -Stream $Stream -StatusCode 404 -ContentType 'text/plain; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes('Not found'))
    } catch {
        try { Send-JsonResponse -Stream $Stream -StatusCode 500 -Data @{ ok = $false; message = $_.Exception.Message } } catch { }
    }
}
