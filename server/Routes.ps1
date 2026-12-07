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
    param($Request, $Stream, [string]$Root, [int]$Port, $HubConfig, [string]$HubConfigPath)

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
                ip = Get-LanIpAddress; port = $Port; hostname = $env:COMPUTERNAME; version = '1.2.0'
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

            # evaluasi aturan automasi
            $triggered = @()
            $ruleError = ''
            try {
                $sendUrl = {
                    param($deviceId, $on)
                    if ($HubConfig.devices -and $HubConfig.devices.PSObject.Properties[$deviceId]) {
                        $meta = $HubConfig.devices.$deviceId
                        $url = ''
                        if ($on) { $url = [string]$meta.on } else { $url = [string]$meta.off }
                        return (Invoke-DeviceUrl -Url $url)
                    }
                    return @{ ok = $true; message = 'tanpa URL' }
                }
                $triggered = Invoke-HubRules -SensorId $id -Values $values -HubConfig $HubConfig -SendDeviceUrl $sendUrl
            } catch {
                $ruleError = $_.Exception.Message
            }

            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; id = $id; time = $entry.time; rules = @($triggered); ruleError = $ruleError }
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

        if ($path -eq '/api/rules') {
            if ($method -eq 'GET') {
                $rules = @()
                foreach ($rule in @($HubConfig.rules)) {
                    if (-not $rule) { continue }
                    $state = Get-RuleState -Id ([string]$rule.id)
                    $rules += @{
                        id = $rule.id; name = $rule.name; enabled = ($rule.enabled -ne $false)
                        sensor = $rule.sensor; field = $rule.field; op = $rule.op; value = $rule.value
                        device = $rule.device; state = $rule.state; cooldownSec = $rule.cooldownSec
                        lastFired = $(if ($state) { $state.lastFired } else { '' })
                    }
                }
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; rules = $rules }
                return
            }
            if ($method -eq 'POST') {
                $payload = Get-JsonBody -Request $Request
                if (-not $payload -or -not $payload.sensor -or -not $payload.device) {
                    Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Isi minimal sensor dan device' }
                    return
                }
                $id = [string]$payload.id
                if (-not $id) { $id = 'rule-' + [guid]::NewGuid().ToString('N').Substring(0, 6) }
                $rule = [pscustomobject]@{
                    id = $id; name = [string]$payload.name
                    enabled = $true
                    sensor = [string]$payload.sensor
                    field = [string]$payload.field
                    op = [string]$payload.op
                    value = $payload.value
                    device = [string]$payload.device
                    state = [string]$payload.state
                    cooldownSec = $payload.cooldownSec
                }
                $existing = @($HubConfig.rules) | Where-Object { $_ -and $_.id -eq $id } | Select-Object -First 1
                if ($existing) {
                    $list = @($HubConfig.rules) | ForEach-Object { if ($_.id -eq $id) { $rule } else { $_ } }
                    $HubConfig | Add-Member -NotePropertyName rules -NotePropertyValue $list -Force
                } else {
                    $HubConfig | Add-Member -NotePropertyName rules -NotePropertyValue @(@($HubConfig.rules) + $rule | Where-Object { $_ }) -Force
                }
                Save-HubConfig -Path $HubConfigPath -Config $HubConfig
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; rule = $rule }
                return
            }
            if ($method -eq 'DELETE') {
                $id = ''
                if ($Request.Query.ContainsKey('id')) { $id = [string]$Request.Query['id'] }
                $HubConfig | Add-Member -NotePropertyName rules -NotePropertyValue @(@($HubConfig.rules) | Where-Object { $_ -and $_.id -ne $id }) -Force
                Save-HubConfig -Path $HubConfigPath -Config $HubConfig
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
                return
            }
            Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Method tidak didukung' }
            return
        }

        if ($path -eq '/api/rules/toggle') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            $id = [string]$payload.id
            $enabled = [bool]$payload.enabled
            foreach ($rule in @($HubConfig.rules)) {
                if ($rule -and [string]$rule.id -eq $id) {
                    $rule | Add-Member -NotePropertyName enabled -NotePropertyValue $enabled -Force
                }
            }
            Save-HubConfig -Path $HubConfigPath -Config $HubConfig
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; id = $id; enabled = $enabled }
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

