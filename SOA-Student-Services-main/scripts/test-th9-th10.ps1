#requires -Version 7.0
param(
    [string]$Project = 'th9-10-proof',
    [switch]$SkipStartup,
    [string]$DemoPassword = 'DemoPassword123!'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path -Parent $PSScriptRoot
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$output = Join-Path $root "docs/test/th9-th10-results/$stamp"
New-Item -ItemType Directory -Path $output -Force | Out-Null
$gateway = 'http://127.0.0.1:8080'
$enrollmentHost = 'http://127.0.0.1:8087'
$runId = 'lab-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$results = [Collections.Generic.List[object]]::new()
$state = @{}
$adminHeaders = @{}

function Compose { & docker compose -p $Project @args }
function Test-Condition([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Wait-Until([scriptblock]$Condition, [string]$Failure, [int]$Seconds = 65) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        try { if (& $Condition) { return } } catch { }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    throw $Failure
}
function Record-Case([string]$Id, [string]$Title, [scriptblock]$Scenario) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        $details = & $Scenario
        $status = 'PASS'
    } catch {
        $details = $_.Exception.Message
        $status = 'FAIL'
    }
    $results.Add([pscustomobject]@{
        id = $Id; scenario = $Title; status = $status; seconds = [math]::Round($timer.Elapsed.TotalSeconds, 2)
        detail = ($details -join ' ')
    })
    ConvertTo-Json -InputObject $results.ToArray() -Depth 5 | Set-Content (Join-Path $output 'results.json')
    Write-Host "$Id $status - $Title"
}

function Request([string]$Url, [string]$Method = 'GET', [hashtable]$Headers = @{}, $Json = $null) {
    $arguments = @{Uri = $Url; Method = $Method; Headers = $Headers; TimeoutSec = 18; SkipHttpErrorCheck = $true}
    if ($null -ne $Json) {
        $arguments.Body = ConvertTo-Json -InputObject $Json -Compress
        $arguments.ContentType = 'application/json'
    }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $response = Invoke-WebRequest @arguments
    $elapsed = [math]::Round($timer.Elapsed.TotalMilliseconds, 1)
    $content = $response.Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    try { $body = $content | ConvertFrom-Json -NoEnumerate } catch { $body = $null }
    [pscustomobject]@{
        status = [int]$response.StatusCode; body = $body; ms = $elapsed
        traces = @($response.Headers['X-Correlation-Id'] | Where-Object { $_ })
    }
}
function Enroll([string]$Student, [string]$Classroom, [string]$Trace, [hashtable]$Headers = $adminHeaders) {
    Request "$gateway/api/v1/enrollments" 'POST' ($Headers + @{'X-Correlation-Id' = $Trace}) @{
        studentId = $Student; courseCode = 'JAVA-SOA'; classCode = $Classroom
    }
}
function Payment-Attempt([string]$EnrollmentId, [string]$Trace) {
    Request "$gateway/api/v1/enrollments/$EnrollmentId/payment" 'POST' ($adminHeaders + @{'X-Correlation-Id' = $Trace})
}
function Count-Payments([string]$EnrollmentId) {
    [int](Compose exec -T payment-db psql -U postgres -d payment_db -tAc "SELECT count(*) FROM payments WHERE enrollment_id='$EnrollmentId'")
}
function Count-Enrollments([string]$Classroom) {
    [int](Compose exec -T enrollment-db psql -U postgres -d enrollment_db -tAc "SELECT count(*) FROM enrollments WHERE class_code='$Classroom'")
}
function Count-Seats([string]$Classroom) {
    [int](Compose exec -T class-db psql -U postgres -d class_db -tAc "SELECT count(*) FROM reservations WHERE class_code='$Classroom'")
}
function Trace-Log([string]$Trace, [string]$Service) {
    @(Compose logs --no-color $Service | Select-String -SimpleMatch "correlationId=$Trace" | ForEach-Object Line)
}
function Metric([string]$Name, [hashtable]$Headers) {
    Request "$enrollmentHost/actuator/metrics/$Name" 'GET' $Headers
}
function Seed-Class([string]$Classroom, [int]$Capacity = 5) {
    Compose exec -T class-db psql -U postgres -d class_db -v ON_ERROR_STOP=1 -c "INSERT INTO classes (code, course_code, capacity) VALUES ('$Classroom', 'JAVA-SOA', $Capacity)" | Out-Null
}

Push-Location $root
try {
    if (-not $SkipStartup) {
        Compose up --build -d --wait --wait-timeout 240 2>&1 | Set-Content (Join-Path $output 'startup.txt')
    }
    Wait-Until { (Request "$gateway/api/v1/courses").status -eq 200 } 'Gateway routing not ready'
    Compose ps -a | Set-Content (Join-Path $output 'compose-ps.txt')
    $login = Request "$gateway/api/v1/auth/login" 'POST' @{} @{username = 'admin01'; password = $DemoPassword}
    Test-Condition ($login.status -eq 200) 'Could not log in as demo administrator'
    $adminHeaders = @{Authorization = "Bearer $($login.body.accessToken)"}
    $metricsLine = Get-Content .env | Where-Object { $_.StartsWith('OPS_METRICS_KEY=') } | Select-Object -First 1
    Test-Condition ($null -ne $metricsLine) 'Run configure-local-secrets.ps1 before this test'
    $opsHeaders = @{'X-Ops-Metrics-Key' = ($metricsLine -split '=', 2)[1]}
    $happyClass = "$runId-happy"
    $courseClass = "$runId-timeout"
    $paymentClass = "$runId-pay"
    $fullClass = "$runId-race"
    Seed-Class $happyClass
    Seed-Class $courseClass
    Seed-Class $paymentClass
    Seed-Class $fullClass 1

    Record-Case 'MON01' 'Probes and protected metrics' {
        foreach ($port in @(8085,8086,8087,8088)) {
            foreach ($probe in @('liveness','readiness')) {
                $r = Request "http://127.0.0.1:$port/actuator/health/$probe"
                Test-Condition ($r.status -eq 200 -and $r.body.status -eq 'UP' -and $null -eq $r.body.components) "$port $probe is not UP or exposes details"
            }
            Test-Condition ((Request "http://127.0.0.1:$port/actuator/info").status -eq 200) "$port info unavailable"
        }
        Test-Condition ((Request "$enrollmentHost/actuator/metrics").status -eq 401) 'Metrics leaked without ops authentication'
        Test-Condition ((Request "$enrollmentHost/actuator/metrics" 'GET' $opsHeaders).status -eq 200) 'Authorized metrics unavailable'
        Test-Condition ((Request "$enrollmentHost/actuator/env" 'GET' $opsHeaders).status -eq 404) 'Actuator env accidentally exposed'
        'Four services report UP for both probes; metrics require ops key; env returns 404.'
    }
    Record-Case 'API01' 'Happy path, idempotency and correlation across five services' {
        $trace = "$runId-happy"
        $created = Enroll 'SV001' $happyClass $trace
        Test-Condition ($created.status -eq 200 -and $created.body.status -eq 'ENROLLED') "Unexpected enrollment: $($created.status) $($created.body.code)"
        Test-Condition (@($created.traces).Count -eq 1 -and $created.traces[0] -eq $trace) 'Correlation response header missing or duplicated'
        $state.happyId = $created.body.id
        $replay = Enroll 'SV001' $happyClass "$runId-replay"
        Test-Condition ($replay.body.id -eq $state.happyId -and (Count-Payments $state.happyId) -eq 1 -and (Count-Seats $happyClass) -eq 1) 'Replay duplicated a record'
        Wait-Until { @(Trace-Log $trace 'audit-notification-service').Count -ge 1 } 'Async audit did not propagate correlation'
        $services = @('api-gateway','enrollment-service','course-service','class-service','payment-service','audit-notification-service')
        foreach ($service in $services) {
            $lines = @(Trace-Log $trace $service)
            Test-Condition ($lines.Count -gt 0) "Missing trace in $service"
            $lines | Add-Content (Join-Path $output 'happy-trace.txt')
        }
        $profiles = @(Trace-Log $trace 'profile-service'; Trace-Log $trace 'profile-service-2')
        Test-Condition ($profiles.Count -gt 0) 'Missing trace in both Profile instances'
        $profiles | Add-Content (Join-Path $output 'happy-trace.txt')
        "HTTP 200, id=$($state.happyId), one reservation and payment; correlation propagated via HTTP and RabbitMQ."
    }
    Record-Case 'API02' 'Validation, 404 business rejection and generated trace' {
        $anonymous = Enroll 'SV001' $happyClass "$runId-anon" @{}
        $bad = Enroll 'SV 001' $happyClass "$runId-invalid"
        $missing = Enroll 'TH910-NO-STUDENT' $courseClass "$runId-404"
        Test-Condition ($anonymous.status -eq 401 -and $bad.status -eq 400 -and $missing.status -eq 404) 'Unexpected validation status'
        Test-Condition ((Count-Enrollments $courseClass) -eq 0 -and (Count-Seats $courseClass) -eq 0) 'Rejected request changed business state'
        $calls = @(Trace-Log "$runId-404" 'enrollment-service' | Where-Object { $_ -match 'provider=PROFILE outcome=REJECTED attempt=1' })
        Test-Condition ($calls.Count -eq 1) '404 missing rejection trace'
        $invalidTrace = Request "$gateway/api/v1/courses" 'GET' @{'X-Correlation-Id' = 'invalid id with spaces'}
        Test-Condition ($invalidTrace.status -eq 200 -and $invalidTrace.traces.Count -eq 1 -and $invalidTrace.traces[0] -match '^[a-f0-9-]{36}$') 'Invalid caller trace was not replaced'
        'HTTP 401, 400, 404 observed; rejected requests added no enrollment or reservation; invalid trace replaced.'
    }
    Record-Case 'COM01' 'Course read deadline and single retry' {
        $trace = "$runId-course"
        try {
            Compose pause course-service | Out-Null
            $failure = Enroll 'SV001' $courseClass $trace
            Test-Condition ($failure.status -eq 503 -and $failure.body.code -eq 'COURSE_UNAVAILABLE') "Unexpected failure $($failure.status) $($failure.body.code)"
            Test-Condition ($failure.ms -ge 2200 -and $failure.ms -lt 7500) "Expected bounded timeout, API took $($failure.ms)ms"
            $attempts = @(Trace-Log $trace 'enrollment-service' | Where-Object { $_ -match 'provider=COURSE outcome=TIMEOUT attempt=' })
            Test-Condition ($attempts.Count -eq 2 -and ($attempts -join ' ') -match 'attempt=2') "Expected two timed-out GET attempts; got $($attempts.Count)"
            $attempts | Set-Content (Join-Path $output 'course-timeout-log.txt')
            Test-Condition ((Count-Enrollments $courseClass) -eq 0 -and (Count-Seats $courseClass) -eq 0) 'Read failure changed business state'
        } finally {
            Compose unpause course-service | Out-Null
        }
        Wait-Until { (Request "$gateway/api/v1/courses").status -eq 200 } 'Course endpoint did not recover'
        "HTTP 503 after $($failure.ms)ms, logged two timed-out GET attempts, no enrollment or seat changed."
    }
    Record-Case 'COM02' 'Payment timeout, breaker opening and recovery' {
        try {
            Compose pause payment-service | Out-Null
            $first = Enroll 'SV002' $paymentClass "$runId-payment-1"
            Test-Condition ($first.status -eq 202 -and $first.body.status -eq 'PENDING_PAYMENT') "Expected pending after write timeout; got $($first.status) $($first.body.status)"
            $state.pendingId = $first.body.id
            foreach ($index in @(2,3)) {
                $attempt = Payment-Attempt $state.pendingId "$runId-payment-$index"
                Test-Condition ($attempt.status -eq 202) "Expected 202 on attempt $index"
            }
            $open = Metric 'training.payment.circuit.state' $opsHeaders
            Test-Condition ($open.status -eq 200 -and $open.body.measurements[0].value -eq 2) 'Payment breaker did not open'
            $blocked = Payment-Attempt $state.pendingId "$runId-payment-blocked"
            Test-Condition ($blocked.status -eq 202 -and $blocked.ms -lt 1200) "Open breaker did not short-circuit: $($blocked.ms)ms"
            Test-Condition ((Count-Payments $state.pendingId) -eq 0 -and (Count-Seats $paymentClass) -eq 1) 'Payment outage broke enrollment invariants'
            foreach ($trace in @("$runId-payment-1","$runId-payment-2","$runId-payment-3","$runId-payment-blocked")) {
                Trace-Log $trace 'enrollment-service' | Add-Content (Join-Path $output 'payment-breaker-log.txt')
            }
        } finally {
            Compose unpause payment-service | Out-Null
        }
        Wait-Until { (Payment-Attempt $state.pendingId "$runId-payment-recovery").body.status -eq 'ENROLLED' } 'Payment failed to recover'
        $closed = Metric 'training.payment.circuit.state' $opsHeaders
        Test-Condition ($closed.body.measurements[0].value -eq 0 -and (Count-Payments $state.pendingId) -eq 1) 'Breaker remained open or repeated the payment'
        Trace-Log "$runId-payment-recovery" 'enrollment-service' | Add-Content (Join-Path $output 'payment-breaker-log.txt')
        "HTTP 202 after $($first.ms)ms; OPEN request $($blocked.ms)ms; CLOSED after one confirmed receipt."
    }
    Record-Case 'DATA01' 'Concurrent requests for the final seat' {
        $client = [Net.Http.HttpClient]::new()
        try {
            $tasks = foreach ($id in @('SV001','SV002')) {
                $req = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post, "$gateway/api/v1/enrollments")
                $req.Headers.Add('Authorization',$adminHeaders.Authorization)
                $body = @{studentId=$id;courseCode='JAVA-SOA';classCode=$fullClass} | ConvertTo-Json -Compress
                $req.Content = [Net.Http.StringContent]::new($body, [Text.Encoding]::UTF8, 'application/json')
                $client.SendAsync($req)
            }
            $statuses = @($tasks | ForEach-Object {[int]$_.GetAwaiter().GetResult().StatusCode} | Sort-Object)
        } finally {
            $client.Dispose()
        }
        Test-Condition (($statuses -join ',') -eq '200,409') "Unexpected concurrent outcomes: $statuses"
        Test-Condition ((Count-Enrollments $fullClass) -eq 1 -and (Count-Seats $fullClass) -eq 1) 'Concurrent reservations exceeded capacity'
        'Parallel requests returned 200 and 409; class DB and enrollment DB each contain one matching row.'
    }
    Record-Case 'MON02' 'DB fault differentiates liveness and readiness' {
        try {
            Compose stop enrollment-db | Out-Null
            Wait-Until { (Request "$enrollmentHost/actuator/health/readiness").status -eq 503 } 'Readiness did not indicate the DB outage'
            $live = Request "$enrollmentHost/actuator/health/liveness"
            Test-Condition ($live.status -eq 200 -and $live.body.status -eq 'UP') 'Database outage affected liveness'
        } finally {
            Compose start enrollment-db | Out-Null
        }
        Wait-Until { (Request "$enrollmentHost/actuator/health/readiness").status -eq 200 } 'Readiness did not recover'
        $existing = Request "$gateway/api/v1/enrollments/$($state.happyId)" 'GET' $adminHeaders
        Test-Condition ($existing.status -eq 200 -and $existing.body.status -eq 'ENROLLED') 'Previous enrollment was lost'
        'During DB outage: liveness 200, readiness 503. After recovery: readiness 200 and existing record still ENROLLED.'
    }
    Record-Case 'PERF01' 'Measure baseline latency and validate provider counters' {
        $latencies = foreach ($index in 1..30) {
            $sample = Request "$gateway/api/v1/courses"
            Test-Condition ($sample.status -eq 200) "Baseline HTTP sample $index failed"
            $sample.ms
        }
        $sorted = @($latencies | Sort-Object)
        $summary = @{
            samples = $sorted.Count; p50Ms = $sorted[([Math]::Ceiling($sorted.Count * 0.50)-1)]
            p95Ms = $sorted[([Math]::Ceiling($sorted.Count * 0.95)-1)]; maxMs = $sorted[-1]
            route = '/api/v1/courses'; model = 'sequential loopback smoke test'
        }
        $summary | ConvertTo-Json | Set-Content (Join-Path $output 'performance.json')
        $timeouts = Request "$enrollmentHost/actuator/metrics/training.provider.calls?tag=provider%3ACOURSE&tag=outcome%3ATIMEOUT" 'GET' $opsHeaders
        Test-Condition ($timeouts.status -eq 200 -and $timeouts.body.measurements[0].value -ge 2) 'Provider timeout metric missing'
        "30 HTTP 200 requests; p50=$($summary.p50Ms)ms p95=$($summary.p95Ms)ms; verified course timeout counter."
    }
} finally {
    Pop-Location
}
Write-Host "Evidence: $output"
if ($results.status -contains 'FAIL') { exit 1 }
