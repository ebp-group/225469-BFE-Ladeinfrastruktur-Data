#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs the scheduled task that triggers the download workflow.
.DESCRIPTION
    Copies Invoke-WorkflowDispatch.ps1 to InstallDir, stores the GitHub token
    encrypted (DPAPI, LocalMachine), restricts the folder permissions and
    registers a task running as LOCAL SERVICE. Run it again to renew the token
    or to change the interval.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:ProgramData 'BfeWorkflowTrigger'),
    [string]$TaskName = 'BFE workflow trigger',
    [ValidateRange(1, 1440)]
    [int]$IntervalMinutes = 8
)

$ErrorActionPreference = 'Stop'

$secure = Read-Host -AsSecureString 'GitHub token (input is hidden)'
$token = (New-Object Net.NetworkCredential('', $secure)).Password.Trim()
if (-not $token) { throw 'No token entered.' }

$logDir = Join-Path $InstallDir 'logs'
New-Item -ItemType Directory -Force $logDir | Out-Null

# Well-known SIDs, independent of the Windows display language:
# S-1-5-18 SYSTEM, S-1-5-32-544 Administrators, S-1-5-19 LOCAL SERVICE
icacls $InstallDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-19:(OI)(CI)RX' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls failed for $InstallDir" }
icacls $logDir /grant:r '*S-1-5-19:(OI)(CI)M' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls failed for $logDir" }

$script = Join-Path $InstallDir 'Invoke-WorkflowDispatch.ps1'
Copy-Item (Join-Path $PSScriptRoot 'Invoke-WorkflowDispatch.ps1') $script -Force

Add-Type -AssemblyName System.Security
$encrypted = [Security.Cryptography.ProtectedData]::Protect(
    [Text.Encoding]::UTF8.GetBytes($token), $null, 'LocalMachine')
[IO.File]::WriteAllBytes((Join-Path $InstallDir 'token.dat'), $encrypted)

$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script`""
# without -RepetitionDuration the task repeats indefinitely
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
    -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
$principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-19' -LogonType ServiceAccount
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 5)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Principal $principal -Settings $settings -Force | Out-Null

# test run as the task account, so that token, permissions and network are checked
Start-ScheduledTask -TaskName $TaskName
do { Start-Sleep -Seconds 2 } while ((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running')

$result = (Get-ScheduledTaskInfo -TaskName $TaskName).LastTaskResult
Get-Content (Join-Path $logDir 'trigger.log') -Tail 3 -ErrorAction SilentlyContinue
if ($result -ne 0) { throw "Test run failed (result $result), see $logDir\trigger.log" }
Write-Host "Task '$TaskName' installed, runs every $IntervalMinutes minutes."
