# Penyimpanan keadaan hub (sensor terakhir + riwayat + status relay)

$script:HubData = $null
$script:HubDataPath = $null
$script:MaxHistory = 120

function ConvertTo-LooseHashtable {
    param($Obj)
    if ($null -eq $Obj) { return @{} }
    if ($Obj -is [hashtable]) { return $Obj }
    $h = @{}
    foreach ($p in $Obj.PSObject.Properties) { $h[$p.Name] = $p.Value }
    return $h
}

function Initialize-HubStore {
    param([string]$Path)
    $script:HubDataPath = $Path
    if (Test-Path -LiteralPath $Path) {
        try {
            $script:HubData = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
        } catch { $script:HubData = $null }
    }
    if ($null -eq $script:HubData) {
        $script:HubData = [pscustomobject]@{ sensors = @{}; devices = @{} }
    }
    # sensors/devices disimpan sebagai Hashtable agar key baru benar-benar tersimpan
    $script:HubData | Add-Member -NotePropertyName sensors -NotePropertyValue (ConvertTo-LooseHashtable $script:HubData.sensors) -Force
    $script:HubData | Add-Member -NotePropertyName devices -NotePropertyValue (ConvertTo-LooseHashtable $script:HubData.devices) -Force
}

function Save-HubData {
    try {
        $dir = Split-Path -Parent $script:HubDataPath
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $json = $script:HubData | ConvertTo-Json -Depth 20
        [System.IO.File]::WriteAllText($script:HubDataPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Save-HubConfig {
    param([string]$Path, $Config)
    if (-not $Path) { return }
    try {
        if (Test-Path -LiteralPath $Path) { Copy-Item -LiteralPath $Path -Destination "$Path.bak" -Force -ErrorAction SilentlyContinue }
        $json = $Config | ConvertTo-Json -Depth 20
        [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Add-SensorReading {
    param([string]$Id, $Values)
    $sensors = $script:HubData.sensors
    $entry = $sensors[$Id]
    if ($null -eq $entry) {
        $entry = [pscustomobject]@{ values = @{}; time = ''; history = @() }
        $sensors[$Id] = $entry
    }

    $clean = @{}
    if ($Values -is [System.Collections.IDictionary]) {
        foreach ($k in $Values.Keys) { $clean[[string]$k] = $Values[$k] }
    } else {
        foreach ($p in $Values.PSObject.Properties) { $clean[$p.Name] = $p.Value }
    }
    $entry | Add-Member -NotePropertyName values -NotePropertyValue $clean -Force
    $entry | Add-Member -NotePropertyName time -NotePropertyValue ((Get-Date).ToString('HH:mm:ss')) -Force

    $history = @($entry.history)
    $history += [pscustomobject]@{ t = (Get-Date).ToString('HH:mm:ss'); values = $clean }
    if ($history.Count -gt $script:MaxHistory) { $history = $history[($history.Count - $script:MaxHistory)..($history.Count - 1)] }
    $entry | Add-Member -NotePropertyName history -NotePropertyValue $history -Force

    Save-HubData
    return $entry
}

function Set-DeviceState {
    param([string]$Id, [bool]$On)
    $devices = $script:HubData.devices
    $entry = $devices[$Id]
    if ($null -eq $entry) {
        $entry = [pscustomobject]@{ state = 'off'; time = '' }
        $devices[$Id] = $entry
    }
    $state = 'off'
    if ($On) { $state = 'on' }
    $entry | Add-Member -NotePropertyName state -NotePropertyValue $state -Force
    $entry | Add-Member -NotePropertyName time -NotePropertyValue ((Get-Date).ToString('HH:mm:ss')) -Force
    Save-HubData
    return $entry
}
