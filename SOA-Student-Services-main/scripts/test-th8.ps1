#requires -Version 7.0
param(
    [string]$Project = 'th8-demo',
    [string]$DemoPassword = 'DemoPassword123!'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path -Parent $PSScriptRoot
$run = Get-Date -Format 'yyyyMMdd-HHmmss'
$dir = Join-Path $root "docs/test/test-results/$run"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$results = [System.Collections.Generic.List[object]]::new()
$gateway = 'http://127.0.0.1:8080'
$paths = @{
    'discovery-server' = '8761/actuator/health'; 'api-gateway' = '8080/actuator/health'
    'profile-service' = '8081/actuator/health'; 'profile-service-2' = '8084/actuator/health'
    'document-service' = '8082/actuator/health'; 'audit-notification-service' = '8083/health'
    'course-service' = '8085/actuator/health'; 'class-service' = '8086/actuator/health'
    'enrollment-service' = '8087/actuator/health'; 'payment-service' = '8088/actuator/health'
}
$apps = @{
    'API-GATEWAY' = 1; 'PROFILE-SERVICE' = 2; 'DOCUMENT-SERVICE' = 1
    'AUDIT-NOTIFICATION-SERVICE' = 1; 'COURSE-SERVICE' = 1; 'CLASS-SERVICE' = 1
    'ENROLLMENT-SERVICE' = 1; 'PAYMENT-SERVICE' = 1
}

function Compose { & docker compose -p $Project @args }
function Check([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Eventually([scriptblock]$Condition, [string]$Message, [int]$Seconds = 70) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        try { if (& $Condition) { return } } catch { }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    throw $Message
}
function Case([string]$Id, [string]$Name, [scriptblock]$Body) {
    $start = Get-Date
    try {
        $message = & $Body
        $status = 'PASS'
    } catch {
        $message = $_.Exception.Message
        $status = 'FAIL'
    }
    $seconds = [math]::Round(((Get-Date) - $start).TotalSeconds, 1)
    $results.Add([pscustomobject]@{ id = $Id; scenario = $Name; result = $status; seconds = $seconds; evidence = ($message -join ' ') })
    $results | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $dir 'results.json') -Encoding utf8
    Write-Host "$Id $status - $Name"
}
function Registry {
    (Invoke-RestMethod 'http://127.0.0.1:8761/eureka/apps' -Headers @{Accept = 'application/json'} -TimeoutSec 5).applications.application
}
function RegistryReady {
    $entries = Registry
    foreach ($name in $apps.Keys) {
        $registered = @($entries | Where-Object name -EQ $name | ForEach-Object instance | Where-Object status -EQ 'UP')
        if ($registered.Count -ne $apps[$name]) { return $false }
    }
    return $true
}
function Login([string]$Username) {
    $body = @{username = $Username; password = $DemoPassword} | ConvertTo-Json
    @{ Authorization = 'Bearer ' + (Invoke-RestMethod "$gateway/api/v1/auth/login" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 10).accessToken }
}
function Call([string]$Path, [string]$Method = 'GET', $Body = $null, [hashtable]$Headers = $admin) {
    $request = @{Uri = "$gateway$Path"; Method = $Method; Headers = $Headers; TimeoutSec = 14; SkipHttpErrorCheck = $true}
    if ($null -ne $Body) {
        $request.Body = $Body | ConvertTo-Json -Compress
        $request.ContentType = 'application/json'
    }
    $response = Invoke-WebRequest @request
    [pscustomobject]@{ status = [int]$response.StatusCode; body = ($response.Content | ConvertFrom-Json -NoEnumerate) }
}
function Enroll([string]$Student, [string]$Class, [hashtable]$Headers = $admin) {
    Call '/api/v1/enrollments' 'POST' @{studentId = $Student; courseCode = 'JAVA-SOA'; classCode = $Class} $Headers
}
function PaymentCount([string]$Id) {
    Compose exec -T payment-db psql -U postgres -d payment_db -tAc "SELECT count(*) FROM payments WHERE enrollment_id = '$Id'"
}
function SeatCount([string]$Code) {
    (Call '/api/v1/classes').body | Where-Object code -EQ $Code | ForEach-Object availableSeats
}
function NotificationArrived([string]$Id) {
    $audits = Call '/api/v1/audits?limit=100'
    return @($audits.body | Where-Object { $_.action -eq 'ENROLLMENT_COMPLETED' -and $_.eventId -eq $Id }).Count -eq 1
}

Push-Location $root
try {
    Case 'TC01/DEP01' 'Compose startup and Eureka registrations' {
        Compose up --build -d --wait --wait-timeout 240 2>&1 | Set-Content (Join-Path $dir 'startup.txt')
        Eventually { RegistryReady } 'Expected Eureka registry entries are missing'
        Compose ps -a | Set-Content (Join-Path $dir 'compose-ps.txt')
        Compose images | Set-Content (Join-Path $dir 'images.txt')
        Compose version | Set-Content (Join-Path $dir 'compose-version.txt')
        Registry | ForEach-Object {
            [pscustomobject]@{name = $_.name; instanceIds = @($_.instance.instanceId); statuses = @($_.instance.status)}
        } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $dir 'eureka.json')
        'See compose-ps.txt, images.txt and eureka.json.'
    }
    if ($results[-1].result -eq 'FAIL') { throw 'Startup failed. Check the evidence directory.' }
    Case 'DEP02' 'Service health and frontend' {
        $health = foreach ($service in ($paths.Keys | Sort-Object)) {
            $url = "http://127.0.0.1:$($paths[$service])"
            $response = Invoke-RestMethod $url -TimeoutSec 5
            Check ($response.status -eq 'UP') "$service is not UP"
            Check ($null -eq $response.components) "$service exposed actuator details"
            "$service UP ($url)"
        }
        Check ((Invoke-WebRequest 'http://127.0.0.1:3000' -TimeoutSec 5).StatusCode -eq 200) 'Frontend unavailable'
        Check ((Invoke-WebRequest 'http://127.0.0.1:3000/api/v1/courses' -TimeoutSec 5).StatusCode -eq 200) 'Frontend proxy unavailable'
        $health | Set-Content (Join-Path $dir 'health.txt')
        '10 service endpoints UP, frontend and same-origin proxy HTTP 200.'
    }
    $admin = Login 'admin01'
    $student = Login 'student01'
    $baseState = @{}
    $happyClass = "$run-ok"
    $auditClass = "$run-audit"
    $lastClass = "$run-last"
    $outageClass = "$run-fault"
    foreach ($classCode in @($happyClass, $auditClass, $lastClass, $outageClass)) {
        Compose exec -T class-db psql -U postgres -d class_db -v ON_ERROR_STOP=1 -c "INSERT INTO classes VALUES ('$classCode','JAVA-SOA',1)" | Out-Null
    }
    Case 'TC02' 'Complete enrollment via Gateway and verify idempotency' {
        $before = SeatCount $happyClass
        $response = Enroll 'SV001' $happyClass $student
        Check ($response.status -eq 200 -and $response.body.status -eq 'ENROLLED') "Enrollment failed: $($response.status) $($response.body.code)"
        $baseState.completeId = $response.body.id
        $again = Enroll 'SV001' $happyClass $student
        Check ($again.body.id -eq $baseState.completeId) 'Replay created a different enrollment'
        Check ((PaymentCount $baseState.completeId).Trim() -eq '1') 'Expected a single payment'
        Check ((SeatCount $happyClass) -eq ($before - 1)) 'Expected a single reserved seat'
        $history = Call '/api/v1/enrollments' 'GET' $null $student
        Check ($history.status -eq 200 -and $baseState.completeId -in @($history.body.id)) 'Student history did not contain the enrollment'
        Eventually { NotificationArrived $baseState.completeId } 'Enrollment event did not reach audit DB'
        "HTTP 200 ENROLLED id=$($baseState.completeId); one seat, payment and audit event after replay."
    }
    Case 'AUTH01' 'Authorization and class capacity' {
        Check ((Enroll 'SV002' $happyClass $student).status -eq 403) 'Student enrolled another student'
        Check ((Enroll 'SV001' $happyClass @{}).status -eq 401) 'Anonymous enrollment accepted'
        Check ((Invoke-WebRequest 'http://127.0.0.1:8088/internal/payments/00000000-0000-0000-0000-000000000001' -SkipHttpErrorCheck).StatusCode -eq 401) 'Internal API accepted anonymous access'
        $lastSeat = Enroll 'SV001' $lastClass
        Check ($lastSeat.status -eq 200) 'Could not book last seat'
        $full = Enroll 'SV002' $lastClass
        Check ($full.status -eq 409 -and (SeatCount $lastClass) -eq 0) 'Full classroom accepted another reservation'
        'HTTP 401 and 403 enforced; class at capacity returned HTTP 409.'
    }

    foreach ($scenario in @(
        @{id='TC03'; name='Profile outage'; services=@('profile-service','profile-service-2'); code='PROFILE_UNAVAILABLE'},
        @{id='TC03b'; name='Course outage'; services=@('course-service'); code='COURSE_UNAVAILABLE'},
        @{id='TC04/DEP03'; name='Class outage'; services=@('class-service'); code='CLASS_UNAVAILABLE'}
    )) {
        Case $scenario.id $scenario.name {
            $before = SeatCount $outageClass
            $failedServices = $scenario.services
            try {
                Compose stop @failedServices | Out-Null
                $attempt = Enroll 'SV002' $outageClass
                Check ($attempt.status -eq 503 -and $attempt.body.code -eq $scenario.code) "Unexpected response: $($attempt.status) $($attempt.body.code)"
                $rows = Compose exec -T enrollment-db psql -U postgres -d enrollment_db -tAc "SELECT count(*) FROM enrollments WHERE student_id='SV002' AND class_code='$outageClass'"
                Check ($rows.Trim() -eq '0') 'Failed dependency left a committed enrollment'
                Check ((Call "/api/v1/enrollments/$($baseState.completeId)").body.status -eq 'ENROLLED') 'Existing record became unavailable'
            } finally {
                Compose start @failedServices | Out-Null
                Eventually { RegistryReady } 'Provider did not re-register'
                foreach ($service in $failedServices) {
                    Eventually { (Invoke-RestMethod "http://127.0.0.1:$($paths[$service])" -TimeoutSec 4).status -eq 'UP' } "$service did not recover"
                }
            }
            # A deliberately absent class checks all three providers through Enrollment
            # without reserving a seat. Registry UP alone can precede client refresh.
            Eventually {
                $probe = Enroll 'SV002' "$run-absent"
                $probe.status -eq 404 -and $probe.body.code -eq 'CLASS_REJECTED'
            } 'Enrollment could not reach Profile, Course and Class after restart'
            Eventually { (SeatCount $outageClass) -eq $before } 'Seat count changed after provider failure'
            "HTTP 503 $($scenario.code); zero new enrollment rows; seat count unchanged; provider recovered."
        }
    }

    Case 'TC05/TC07/DEP04' 'Payment outage and recovery' {
        try {
            Compose stop payment-service | Out-Null
            $pending = Enroll 'SV002' $outageClass
            Check ($pending.status -eq 202 -and $pending.body.status -eq 'PENDING_PAYMENT') "Expected HTTP 202 PENDING_PAYMENT; got $($pending.status) $($pending.body.code)"
            $baseState.pendingId = $pending.body.id
            Check ((Call "/api/v1/enrollments/$($baseState.pendingId)").body.status -eq 'PENDING_PAYMENT') 'Pending status was not persisted'
            Check ((PaymentCount $baseState.pendingId).Trim() -eq '0') 'Payment recorded during outage'
        } finally {
            Compose start payment-service | Out-Null
            Eventually { RegistryReady } 'Payment did not re-register'
        }
        Eventually {
            (Call "/api/v1/enrollments/$($baseState.pendingId)/payment" 'POST').body.status -eq 'ENROLLED'
        } 'Payment did not recover'
        Check ((PaymentCount $baseState.pendingId).Trim() -eq '1') 'Expected one payment after recovery'
        "HTTP 202 PENDING_PAYMENT -> HTTP 200 ENROLLED after retry; id=$($baseState.pendingId); one payment."
    }

    Case 'TC06' 'Notification consumer outage and durable event' {
        try {
            Compose stop audit-notification-service | Out-Null
            $response = Enroll 'SV001' $auditClass
            Check ($response.status -eq 200 -and $response.body.status -eq 'ENROLLED') 'Notification outage blocked enrollment'
            $baseState.auditId = $response.body.id
            Check ((Call "/api/v1/enrollments/$($baseState.auditId)").body.status -eq 'ENROLLED') 'Enrollment was lost during notification outage'
        } finally {
            Compose start audit-notification-service | Out-Null
        }
        Eventually { NotificationArrived $baseState.auditId } 'Queued notification was not delivered'
        "Enrollment remained ENROLLED; audit consumed event=$($baseState.auditId) after restart."
    }

    Case 'TC08/DEP05' 'Enrollment service and database persistence' {
        Compose restart enrollment-service enrollment-db payment-db postgres | Out-Null
        Eventually { (Call "/api/v1/enrollments/$($baseState.completeId)").body.status -eq 'ENROLLED' } 'Enrollment was unavailable after restart'
        Eventually { (Call '/api/v1/profiles/SV001').body.studentId -eq 'SV001' } 'Student data was lost'
        Eventually { (PaymentCount $baseState.completeId).Trim() -eq '1' } 'Payment data was lost'
        'Original enrollment, student profile and payment remained readable after database restarts.'
    }
    Case 'DEP06' 'Recreate all containers while keeping named volumes' {
        Compose logs --no-color enrollment-service audit-notification-service | Select-String 'provider=|stage=|ENROLLMENT_COMPLETED' |
            ForEach-Object Line | Set-Content (Join-Path $dir 'failure-and-recovery-log.txt')
        Compose down 2>&1 | Set-Content (Join-Path $dir 'recreate.txt')
        Compose up -d --wait --wait-timeout 240 2>&1 | Add-Content (Join-Path $dir 'recreate.txt')
        Eventually { RegistryReady } 'Registry incomplete after recreate'
        Check ((Call "/api/v1/enrollments/$($baseState.completeId)").body.status -eq 'ENROLLED') 'Enrollment was lost'
        Check ((Call '/api/v1/profiles/SV001').body.studentId -eq 'SV001') 'Student profile was lost'
        Check ((PaymentCount $baseState.completeId).Trim() -eq '1') 'Payment was lost'
        Check ((SeatCount $lastClass) -eq 0) 'Reservation was lost'
        'Eureka restored; enrollment, profile, payment and reservation survived container recreation.'
    }
    Case 'BONUS01' 'Backup and restore into a separate database' {
        $scratch = 'th8_restore_' + $run.Replace('-', '')
        $backup = "/tmp/$scratch.dump"
        Compose exec -T enrollment-db pg_dump -U postgres -Fc -f $backup enrollment_db
        Compose exec -T enrollment-db createdb -U postgres $scratch
        try {
            Compose exec -T enrollment-db pg_restore -U postgres -d $scratch --exit-on-error $backup
            $restored = Compose exec -T enrollment-db psql -U postgres -d $scratch -tAc "SELECT status FROM enrollments WHERE id = '$($baseState.completeId)'"
            Check ($restored.Trim() -eq 'ENROLLED') 'Backup restore did not contain enrollment'
        } finally {
            Compose exec -T enrollment-db dropdb -U postgres $scratch
            Compose exec -T enrollment-db rm -f $backup
        }
        'pg_dump and pg_restore succeeded; the restored copy contained the known ENROLLED record.'
    }
} finally {
    Pop-Location
}
Write-Host "Evidence: $dir"
if ($results.result -contains 'FAIL') { exit 1 }
