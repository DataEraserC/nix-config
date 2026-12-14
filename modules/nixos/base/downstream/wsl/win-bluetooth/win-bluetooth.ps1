# Toggle the Windows 11 Bluetooth radio (the Quick Settings switch) through
# the WinRT Radio API. This does not disable the Bluetooth adapter.
#
# Invoked by the `win-bluetooth` wrapper as:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File win-bluetooth.ps1 <action>

param(
    [ValidateSet("on", "off", "toggle", "status")]
    [string]$Action = "status"
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Runtime.WindowsRuntime

$null = [Windows.Devices.Radios.Radio,Windows.Devices.Radios,ContentType=WindowsRuntime]
$null = [Windows.Devices.Radios.RadioState,Windows.Devices.Radios,ContentType=WindowsRuntime]
$null = [Windows.Devices.Radios.RadioAccessStatus,Windows.Devices.Radios,ContentType=WindowsRuntime]

function Await-WinRT($operation, $type) {
    $method = [System.WindowsRuntimeSystemExtensions].GetMethods() |
        Where-Object {
            $_.Name -eq "AsTask" -and
            $_.IsGenericMethodDefinition -and
            $_.GetParameters().Count -eq 1
        } |
        Select-Object -First 1

    $generic = $method.MakeGenericMethod($type)
    $task = $generic.Invoke($null, @($operation))
    $task.Wait()

    return $task.Result
}

$radios = Await-WinRT `
    ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) `
    ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])

$bluetoothRadios = @(
    $radios | Where-Object {
        $_.Kind -eq "Bluetooth"
    }
)

if ($bluetoothRadios.Count -eq 0) {
    Write-Error "Bluetooth radio not found"
    exit 1
}

foreach ($radio in $bluetoothRadios) {
    $current = $radio.State.ToString()

    if ($Action -eq "status") {
        Write-Host "Bluetooth: $current"
        continue
    }

    switch ($Action) {
        "on" {
            $target = [Windows.Devices.Radios.RadioState]::On
        }
        "off" {
            $target = [Windows.Devices.Radios.RadioState]::Off
        }
        "toggle" {
            if ($current -eq "On") {
                $target = [Windows.Devices.Radios.RadioState]::Off
            } else {
                $target = [Windows.Devices.Radios.RadioState]::On
            }
        }
    }

    if ($radio.State -eq $target) {
        Write-Host "Bluetooth already $target"
        continue
    }

    $result = Await-WinRT `
        ($radio.SetStateAsync($target)) `
        ([Windows.Devices.Radios.RadioAccessStatus])

    if ($result -ne [Windows.Devices.Radios.RadioAccessStatus]::Allowed) {
        Write-Error "Bluetooth operation failed: $result"
        exit 1
    }

    Write-Host "Bluetooth requested: $target"
}
