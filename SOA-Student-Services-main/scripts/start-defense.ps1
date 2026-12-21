#requires -Version 7.0
param([string]$Project = 'th9-10-proof', [switch]$Build)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    & ./scripts/configure-local-secrets.ps1
    $stack = @('compose','-p',$Project,'-f','docker-compose.yml','-f','compose.monitoring.yml')
    $options = @('up','-d','--wait','--wait-timeout','300')
    if ($Build) { $options += '--build' }
    docker @stack @options
    # Older Docker volumes may have been created before the unprivileged upload directory.
    $owner = docker @stack exec -T document-service stat -c %u /app/uploads
    if ($owner.Trim() -eq '0') {
        docker @stack exec -T --user root document-service chown app:app /app/uploads
    }
    docker @stack exec -T document-service test -w /app/uploads
    $deadline = (Get-Date).AddSeconds(90)
    do {
        try {
            $apps = (Invoke-RestMethod 'http://127.0.0.1:8761/eureka/apps' -Headers @{Accept='application/json'} -TimeoutSec 5).applications.application
            $registered = @($apps | ForEach-Object instance | Where-Object status -eq UP)
            $catalog = Invoke-RestMethod 'http://127.0.0.1:3000/api/v1/courses' -TimeoutSec 6
            $login = Invoke-RestMethod 'http://127.0.0.1:3000/api/v1/auth/login' -Method Post -ContentType 'application/json' -Body '{"username":"student01","password":"DemoPassword123!"}' -TimeoutSec 15
            $probe = Invoke-RestMethod 'http://127.0.0.1:3000/api/v1/documents/discovery/profile-instance-info' -Headers @{Authorization="Bearer $($login.accessToken)"} -TimeoutSec 8
            $ready = $probe.instanceId -and $registered.Count -ge 9 -and 'JAVA-SOA' -in $catalog.code -and $login.studentId -eq 'SV001'
        } catch { $ready = $false }
        if ($ready) { break }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    if (-not $ready) { throw 'Gateway, enrollment catalog, demo login or Eureka registration is not ready. Check docker compose logs.' }
    Write-Host "READY | http://127.0.0.1:3000 | $($registered.Count) Eureka instances | student01 verified"
} finally {
    Pop-Location
}
