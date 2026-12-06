# Rule engine automasi IOT Hub
# Contoh rule di config/hub.json:
#   { "id":"kipas-panas", "name":"Kipas saat panas", "enabled":true,
#     "sensor":"suhu-ruang", "field":"temp", "op":">", "value":30,
#     "device":"lampu-kamar", "state":"on", "cooldownSec":60 }

function Compare-RuleValue {
    param($Actual, [string]$Op, $Target)
    $a = [double]$Actual
    $t = [double]$Target
    switch ($Op) {
        '>' { return $a -gt $t }
        '>=' { return $a -ge $t }
        '<' { return $a -lt $t }
        '<=' { return $a -le $t }
        '==' { return [math]::Abs($a - $t) -lt 0.0001 }
        default { return $false }
    }
}

function Get-RuleState {
    param([string]$Id)
    if (-not $script:HubData.ruleState) { return $null }
    return $script:HubData.ruleState[$Id]
}

function Set-RuleState {
    param([string]$Id, [string]$FiredAt)
    if (-not $script:HubData.ruleState) {
        $script:HubData | Add-Member -NotePropertyName ruleState -NotePropertyValue @{} -Force
    }
    $script:HubData.ruleState[$Id] = @{ lastFired = $FiredAt }
    Save-HubData
}

function Invoke-HubRules {
    param([string]$SensorId, $Values, $HubConfig, [scriptblock]$SendDeviceUrl)

    if (-not $HubConfig.rules) { return @() }
    $triggered = @()
    foreach ($rule in @($HubConfig.rules)) {
        if (-not $rule.id) { continue }
        if ($rule.enabled -eq $false) { continue }
        if ([string]$rule.sensor -ne $SensorId) { continue }

        $field = 'value'
        if ($rule.field) { $field = [string]$rule.field }
        $actual = $null
        if ($Values -is [System.Collections.IDictionary]) {
            if ($Values.Contains($field)) { $actual = $Values[$field] }
        } elseif ($Values.PSObject.Properties[$field]) {
            $actual = $Values.$field
        }
        if ($null -eq $actual) { continue }

        $op = '>'
        if ($rule.op) { $op = [string]$rule.op }
        $target = 0
        if ($null -ne $rule.value) { $target = $rule.value }
        if (-not (Compare-RuleValue -Actual $actual -Op $op -Target $target)) { continue }

        # cooldown
        $now = Get-Date
        $state = Get-RuleState -Id ([string]$rule.id)
        $cooldown = 60
        if ($null -ne $rule.cooldownSec) { $cooldown = [int]$rule.cooldownSec }
        if ($state -and $state.lastFired) {
            $last = [datetime]::ParseExact([string]$state.lastFired, 'yyyy-MM-dd HH:mm:ss', $null)
            if (($now - $last).TotalSeconds -lt $cooldown) { continue }
        }

        # jangan kirim ulang jika perangkat sudah di state yang sama
        $deviceId = [string]$rule.device
        if (-not $deviceId) { continue }
        $targetState = 'on'
        if ($rule.state) { $targetState = [string]$rule.state }
        $entry = $script:HubData.devices[$deviceId]
        if ($entry -and [string]$entry.state -eq $targetState) { continue }

        $on = ($targetState -eq 'on')
        $entry = Set-DeviceState -Id $deviceId -On $on
        $urlResult = & $SendDeviceUrl $deviceId $on
        Set-RuleState -Id ([string]$rule.id) -FiredAt ($now.ToString('yyyy-MM-dd HH:mm:ss'))

        $triggered += @{
            id     = [string]$rule.id
            name   = [string]$rule.name
            device = $deviceId
            state  = $targetState
            deviceResult = $urlResult
        }
    }
    return $triggered
}
