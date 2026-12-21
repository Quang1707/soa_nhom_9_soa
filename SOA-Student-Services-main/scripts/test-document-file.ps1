#requires -Version 7.0
param([string]$BaseUrl = 'http://127.0.0.1:3000')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$sample = Get-Item -LiteralPath (Join-Path $root 'docs/test/defense-dashboard.png')
$label = 'Demo-' + [guid]::NewGuid().ToString('N')
$api = "$BaseUrl/api/v1"
function Get-DemoHeaders([string]$Username) {
    $body = @{username=$Username; password='DemoPassword123!'} | ConvertTo-Json
    $login = Invoke-RestMethod "$api/auth/login" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 15
    return @{Authorization="Bearer $($login.accessToken)"}
}
$owner = Get-DemoHeaders 'student01'
$other = Get-DemoHeaders 'student02'
$staff = Get-DemoHeaders 'staff01'
$form = @{docType=$label; file=$sample}
$rollback = Invoke-WebRequest "$api/documents/SV001/upload?simulateRollback=true" -Form $form -Headers $staff -Method Post -SkipHttpErrorCheck -TimeoutSec 20
$list = Invoke-RestMethod "$api/documents" -Headers $owner -TimeoutSec 15
if ($rollback.StatusCode -ne 500 -or $label -in $list.docType) {
    throw 'Multipart rollback did not preserve the original document list'
}
$created = Invoke-WebRequest "$api/documents/SV001/upload" -Form $form -Headers $owner -Method Post -TimeoutSec 20
$doc = $created.Content | ConvertFrom-Json
if ($created.StatusCode -ne 201 -or $doc.docType -ne $label -or $doc.studentId -ne 'SV001' -or $doc.id -le 0) {
    throw 'Upload response did not identify the new test document'
}
$url = "$api/documents/$($doc.id)"
try {
    $denied = Invoke-WebRequest "$url/file" -Headers $other -SkipHttpErrorCheck -TimeoutSec 15
    if ($denied.StatusCode -ne 403) { throw 'Expected 403 for a different student' }
    $download = Invoke-WebRequest "$url/file" -Headers $owner -TimeoutSec 15
    $expected = (Get-FileHash -LiteralPath $sample.FullName -Algorithm SHA256).Hash
    $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$download.Content))
    if ($expected -ne $actual) { throw 'Downloaded file differs from the original PNG' }
} finally {
    $removed = Invoke-WebRequest $url -Method Delete -Headers $owner -TimeoutSec 15
}
$after = Invoke-WebRequest "$url/file" -Headers $owner -SkipHttpErrorCheck -TimeoutSec 15
if ($removed.StatusCode -ne 204 -or $after.StatusCode -ne 404) { throw 'Test document still accessible after deletion' }
$evidence = [ordered]@{
    result='PASS'
    sample=$sample.Name
    rollback=[int]$rollback.StatusCode
    created=[int]$created.StatusCode
    otherStudent=[int]$denied.StatusCode
    download=[int]$download.StatusCode
    sourceSHA256=$expected
    downloadSHA256=$actual
    deleted=[int]$removed.StatusCode
    afterDelete=[int]$after.StatusCode
}
$evidence | ConvertTo-Json | Set-Content (Join-Path $root 'integration/file-results.json')
Write-Host 'PASS: multipart rollback, ownership, exact PNG round-trip and removal'
