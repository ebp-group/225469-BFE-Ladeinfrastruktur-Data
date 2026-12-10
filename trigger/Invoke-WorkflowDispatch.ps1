#Requires -Version 5.1
<#
.SYNOPSIS
    Triggers a GitHub Actions workflow via workflow_dispatch.
.DESCRIPTION
    Reads the GitHub token from a DPAPI (LocalMachine) encrypted file created by
    Install-TriggerTask.ps1, calls the REST API and logs the result.
    Exit code 0 = workflow triggered, 1 = failed.
#>
[CmdletBinding()]
param(
    [string]$Repository = 'ebp-group/225469-BFE-Ladeinfrastruktur-Data',
    [string]$Workflow = 'download.yml',
    [string]$Ref = 'main',
    [string]$TokenFile = '',
    [string]$LogFile = '',
    [string]$ApiBase = 'https://api.github.com',
    [int]$Attempts = 3,
    [int]$RetryDelaySeconds = 20
)

$ErrorActionPreference = 'Stop'

# not as parameter defaults: with 'powershell.exe -File', Windows PowerShell 5.1
# leaves $PSScriptRoot empty there if the script has [CmdletBinding()]
if (-not $TokenFile) { $TokenFile = Join-Path $PSScriptRoot 'token.dat' }
if (-not $LogFile) { $LogFile = Join-Path $PSScriptRoot 'logs\trigger.log' }

function Write-Log([string]$Message) {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Verbose $line
    # keep one old log file of 1 MB
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) {
        Move-Item $LogFile "$LogFile.1" -Force
    }
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

try {
    New-Item -ItemType Directory -Force (Split-Path $LogFile) | Out-Null

    # Windows PowerShell does not enable TLS 1.2 on older servers
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    Add-Type -AssemblyName System.Security
    $encrypted = [IO.File]::ReadAllBytes($TokenFile)
    $token = [Text.Encoding]::UTF8.GetString(
        [Security.Cryptography.ProtectedData]::Unprotect($encrypted, $null, 'LocalMachine'))

    $request = @{
        Method          = 'Post'
        Uri             = "$ApiBase/repos/$Repository/actions/workflows/$Workflow/dispatches"
        Headers         = @{
            Authorization          = "Bearer $token"
            Accept                 = 'application/vnd.github+json'
            'X-GitHub-Api-Version' = '2022-11-28'
        }
        UserAgent       = 'workflow-trigger'
        ContentType     = 'application/json'
        Body            = (@{ ref = $Ref } | ConvertTo-Json -Compress)
        TimeoutSec      = 30
        UseBasicParsing = $true
    }

    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            $response = Invoke-WebRequest @request
            Write-Log "OK    $Workflow@$Ref triggered (HTTP $($response.StatusCode))"
            exit 0
        }
        catch {
            $status = [int]$_.Exception.Response.StatusCode
            Write-Log "ERROR attempt $attempt/${Attempts}: HTTP $status $($_.Exception.Message)"
            # a wrong or expired token, or a wrong name, will not fix itself
            if ($status -in 401, 404, 422) { break }
            if ($attempt -lt $Attempts) { Start-Sleep -Seconds $RetryDelaySeconds }
        }
    }
    exit 1
}
catch {
    Write-Log "ERROR $($_.Exception.Message)"
    exit 1
}
