# Tes mandiri IOT Hub
# Pakai: powershell -ExecutionPolicy Bypass -File .\Test-IotHub.ps1

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Port = 18745
$RelayPort = 18746
$Base = "http://localhost:$Port"
$script:Pass = 0
$script:Fail = 0

$cfgPath = Join-Path $Root 'config\hub.json'
$dataPath = Join-Path $Root 'data\hub-data.json'

function Test-Item {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        Write-Host "  PASS  $Name" -ForegroundColor Green
        $script:Pass++
    } catch {
        Write-Host "  FAIL  $Name" -ForegroundColor Red
        Write-Host "        $($_.Exception.Message)" -ForegroundColor DarkRed
        $script:Fail++
    }
}

function Expect-Status {
    param([scriptblock]$Call, [int]$Status)
    try {
        & $Call | Out-Null
        throw "seharusnya $Status"
    } catch {
        $resp = $_.Exception.Response
        if ($resp -and [int]$resp.StatusCode -eq $Status) { return }
        throw
    }
}

Write-Host ''
Write-Host '  IOT Hub - Tes Mandiri' -ForegroundColor Cyan
Write-Host '  --------------------' -ForegroundColor Cyan
Write-Host ''

# Amankan config & data asli; tes akan mengubah keduanya.
Copy-Item -LiteralPath $cfgPath -Destination "$cfgPath.selftest-backup" -Force
if (Test-Path -LiteralPath $dataPath) { Copy-Item -LiteralPath $dataPath -Destination "$dataPath.selftest-backup" -Force }

$script:Proc = $null
$script:Rs = $null
$script:Ps = $null
try {
    $launcher = Join-Path $Root 'Start-IotHub.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Port {1} -NoBrowser' -f $launcher, $Port
    $outFile = Join-Path $env:TEMP ('iothub_selftest_' + [guid]::NewGuid().ToString('N') + '.out')
    $errFile = $outFile -replace '\.out$', '.err'
    $script:Proc = Start-Process powershell -ArgumentList $argLine -PassThru -WindowStyle Hidden -RedirectStandardOutput $outFile -RedirectStandardError $errFile

    $ready = $false
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        if ($script:Proc.HasExited) { throw "Server tes berhenti terlalu cepat (exit code $($script:Proc.ExitCode))" }
        $client = [System.Net.Sockets.TcpClient]::new()
        try {
            $async = $client.ConnectAsync('127.0.0.1', $Port)
            if ($async.Wait(1000) -and $client.Connected) { $ready = $true; break }
        } catch { } finally { $client.Dispose() }
    }
    if (-not $ready) {
        $diag = ''
        if (Test-Path $outFile) { $diag += "`n" + (Get-Content $outFile -Raw) }
        if (Test-Path $errFile) { $diag += "`n" + (Get-Content $errFile -Raw) }
        throw "Server tidak siap di port $Port$diag"
    }

    Test-Item 'API info merespons' {
        $info = Invoke-RestMethod "$Base/api/info"
        if (-not $info.port) { throw 'field port tidak ada' }
        if (-not $info.version) { throw 'field version tidak ada' }
    }

    Test-Item 'UI & aset statis tersedia' {
        $html = (Invoke-WebRequest "$Base/" -UseBasicParsing).Content
        if ($html -notmatch 'IOT Hub') { throw 'index.html tidak valid' }
        $css = (Invoke-WebRequest "$Base/css/style.css" -UseBasicParsing).Content
        if (-not $css) { throw 'style.css kosong' }
        $js = (Invoke-WebRequest "$Base/js/app.js" -UseBasicParsing).Content
        if (-not $js) { throw 'app.js kosong' }
    }

    Test-Item 'CORS preflight (OPTIONS) dijawab 204' {
        $resp = Invoke-WebRequest "$Base/api/data" -Method Options -UseBasicParsing
        if ([int]$resp.StatusCode -ne 204) { throw "dapat $($resp.StatusCode)" }
        if ($resp.Headers['Access-Control-Allow-Methods'] -notmatch 'POST') { throw 'header CORS tidak ada' }
    }

    Test-Item 'Sensor menerima bacaan & riwayat bertambah' {
        $before = (Invoke-RestMethod "$Base/api/data").sensors | Where-Object { $_.id -eq 'suhu-ruang' }
        $beforeCount = 0
        if ($before) { $beforeCount = @($before.history).Count }
        Invoke-RestMethod "$Base/api/sensors/suhu-ruang" -Method Post -Body (@{ temp = 27.3; hum = 55 } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        $after = (Invoke-RestMethod "$Base/api/data").sensors | Where-Object { $_.id -eq 'suhu-ruang' }
        if (-not $after) { throw 'sensor tidak muncul' }
        if ([double]$after.values.temp -ne 27.3) { throw 'nilai temp tidak tersimpan' }
        if (@($after.history).Count -le $beforeCount) { throw 'riwayat tidak bertambah' }
    }

    Test-Item 'ID sensor diresanitasi' {
        Invoke-RestMethod "$Base/api/sensors/Suhu Ruang!!" -Method Post -Body (@{ temp = 1 } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        $found = (Invoke-RestMethod "$Base/api/data").sensors | Where-Object { $_.id -eq 'suhuruang' }
        if (-not $found) { throw 'ID tidak menjadi suhuruang' }
    }

    Test-Item 'Body non-JSON ditolak (400)' {
        Expect-Status -Status 400 -Call {
            Invoke-RestMethod "$Base/api/sensors/suhu-ruang" -Method Post -Body 'bukan json' -ContentType 'application/json'
        }
    }

    Test-Item 'Perangkat tanpa URL tetap menyimpan state' {
        $r = Invoke-RestMethod "$Base/api/devices/perangkat-tanpa-url" -Method Post -Body (@{ state = 'on' } | ConvertTo-Json) -ContentType 'application/json'
        if ($r.state -ne 'on') { throw "state harus on, dapat $($r.state)" }
        $d = (Invoke-RestMethod "$Base/api/data").devices | Where-Object { $_.id -eq 'perangkat-tanpa-url' }
        if (-not $d -or $d.state -ne 'on') { throw 'state tidak tersimpan di data' }
        $r2 = Invoke-RestMethod "$Base/api/devices/perangkat-tanpa-url" -Method Post -Body (@{ state = 'toggle' } | ConvertTo-Json) -ContentType 'application/json'
        if ($r2.state -ne 'off') { throw "toggle harus off, dapat $($r2.state)" }
    }

    Test-Item 'State perangkat tidak valid ditolak (400)' {
        Expect-Status -Status 400 -Call {
            Invoke-RestMethod "$Base/api/devices/lampu-kamar" -Method Post -Body (@{ state = 'nyala' } | ConvertTo-Json) -ContentType 'application/json'
        }
    }

    Test-Item 'Toggle relay benar-benar memanggil URL perangkat' {
        # relay palsu di runspace terpisah supaya bisa menjawab saat server menunggu
        $script:Rs = [runspacefactory]::CreateRunspace()
        $script:Rs.Open()
        $script:Ps = [powershell]::Create()
        $script:Ps.Runspace = $script:Rs
        [void]$script:Ps.AddScript({
            param($port)
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
            $listener.Start()
            try {
                $deadline = (Get-Date).AddSeconds(20)
                while (-not $listener.Pending()) {
                    if ((Get-Date) -gt $deadline) { throw 'relay palsu tidak menerima koneksi' }
                    Start-Sleep -Milliseconds 100
                }
                $client = $listener.AcceptTcpClient()
                $stream = $client.GetStream()
                $buf = New-Object byte[] 4096
                $n = $stream.Read($buf, 0, $buf.Length)
                $req = [System.Text.Encoding]::ASCII.GetString($buf, 0, $n)
                $body = 'OK'
                $resp = "HTTP/1.1 200 OK`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body"
                $bytes = [System.Text.Encoding]::ASCII.GetBytes($resp)
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.Flush()
                $client.Close()
                return $req
            } finally {
                $listener.Stop()
            }
        }).AddArgument($RelayPort)
        $handle = $script:Ps.BeginInvoke()
        Start-Sleep -Milliseconds 400

        # tambahkan perangkat uji ke config, lalu restart server agar config dimuat
        $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $url = "http://127.0.0.1:$RelayPort/on"
        $cfg.devices | Add-Member -NotePropertyName 'relay-uji' -NotePropertyValue ([pscustomobject]@{ name = 'Relay Uji'; on = $url; off = "$url-off" }) -Force
        $cfg | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $cfgPath -Encoding UTF8

        Stop-Process -Id $script:Proc.Id -Force
        Start-Sleep -Milliseconds 400
        $script:Proc = Start-Process powershell -ArgumentList $argLine -PassThru -WindowStyle Hidden
        Start-Sleep -Seconds 3

        Invoke-RestMethod "$Base/api/devices/relay-uji" -Method Post -Body (@{ state = 'on' } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        $req = $script:Ps.EndInvoke($handle)
        if ($req -notmatch '^GET /on') { throw "URL /on tidak dipanggil (request: $req)" }
    }

    Test-Item 'Aturan otomasi: tambah, picu, toggle, hapus' {
        $rule = Invoke-RestMethod "$Base/api/rules" -Method Post -Body (@{
            name = 'Uji panas'; sensor = 'suhu-ruang'; field = 'temp'; op = '>'; value = 25;
            device = 'perangkat-tanpa-url'; state = 'on'; cooldownSec = 0
        } | ConvertTo-Json) -ContentType 'application/json'
        if (-not $rule.rule.id) { throw 'ID aturan kosong' }
        $ruleId = $rule.rule.id

        $trigger = Invoke-RestMethod "$Base/api/sensors/suhu-ruang" -Method Post -Body (@{ temp = 30 } | ConvertTo-Json) -ContentType 'application/json'
        if (-not @($trigger.rules | Where-Object { $_.id -eq $ruleId })) { throw 'aturan tidak terpicu' }

        $dev = (Invoke-RestMethod "$Base/api/data").devices | Where-Object { $_.id -eq 'perangkat-tanpa-url' }
        if ($dev.state -ne 'on') { throw 'perangkat tidak dinyalakan oleh aturan' }

        $list = Invoke-RestMethod "$Base/api/rules"
        if (-not @($list.rules | Where-Object { $_.id -eq $ruleId })) { throw 'aturan tidak ada di daftar' }

        Invoke-RestMethod "$Base/api/rules/toggle" -Method Post -Body (@{ id = $ruleId; enabled = $false } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        $list = Invoke-RestMethod "$Base/api/rules"
        $disabled = $list.rules | Where-Object { $_.id -eq $ruleId }
        if ($disabled.enabled) { throw 'aturan tidak ter-disable' }

        Invoke-RestMethod "$Base/api/rules?id=$ruleId" -Method Delete | Out-Null
        $list = Invoke-RestMethod "$Base/api/rules"
        if (@($list.rules | Where-Object { $_.id -eq $ruleId })) { throw 'aturan tidak terhapus' }
    }

    Test-Item 'Data sensor tersimpan ke data/hub-data.json' {
        Invoke-RestMethod "$Base/api/sensors/simpan-uji" -Method Post -Body (@{ v = 42 } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        if (-not (Test-Path -LiteralPath $dataPath)) { throw 'file data tidak ada' }
        $raw = Get-Content -LiteralPath $dataPath -Raw -Encoding UTF8
        if ($raw -notmatch 'simpan-uji') { throw 'data tidak tertulis ke file' }
    }

    Test-Item '404 untuk file statis yang tidak ada' {
        Expect-Status -Status 404 -Call { Invoke-WebRequest "$Base/tidak-ada.xyz" -UseBasicParsing }
    }
} finally {
    if ($script:Ps) { try { $script:Ps.Stop() } catch { }; try { $script:Ps.Dispose() } catch { } }
    if ($script:Rs) { try { $script:Rs.Close(); $script:Rs.Dispose() } catch { } }
    if ($script:Proc -and -not $script:Proc.HasExited) { Stop-Process -Id $script:Proc.Id -Force -ErrorAction SilentlyContinue }
    if (Test-Path "$cfgPath.selftest-backup") { Move-Item "$cfgPath.selftest-backup" $cfgPath -Force }
    if (Test-Path "$dataPath.selftest-backup") { Move-Item "$dataPath.selftest-backup" $dataPath -Force }
    Get-ChildItem (Split-Path $cfgPath) -Filter '*.bak' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    if ($outFile) { Remove-Item $outFile, $errFile -Force -ErrorAction SilentlyContinue }
    Write-Host ''
    Write-Host "  Hasil: $script:Pass lulus, $script:Fail gagal" -ForegroundColor $(if ($script:Fail -eq 0) { 'Green' } else { 'Red' })
    Write-Host ''
}
