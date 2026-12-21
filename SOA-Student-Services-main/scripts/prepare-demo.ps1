#requires -Version 7.0
param([string]$Project = 'th9-10-proof')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $prefix = 'BD-' + [Guid]::NewGuid().ToString('N').Substring(0, 5).ToUpperInvariant()
    # Match EnrollmentService's UUID.nameUUIDFromBytes(student + ":" + classroom).
    $key = [Text.Encoding]::UTF8.GetBytes("SV001:$prefix-DECLINE")
    $bytes = [Security.Cryptography.MD5]::HashData($key)
    $bytes[6] = ($bytes[6] -band 15) -bor 48
    $bytes[8] = ($bytes[8] -band 63) -bor 128
    $id = [Guid]::ParseExact([Convert]::ToHexString($bytes), 'N')
    $classes = @"
INSERT INTO classes(code,course_code,capacity) VALUES
('$prefix-OK','JAVA-SOA',1),
('$prefix-DECLINE','JAVA-SOA',2),
('$prefix-RECOVER','JAVA-SOA',2),
('$prefix-ADV','SOA-ADV',2);
"@
    docker compose -p $Project exec -T payment-db psql -U postgres -d payment_db -v ON_ERROR_STOP=1 -c "INSERT INTO declined_charges VALUES ('$id')"
    try {
        docker compose -p $Project exec -T class-db psql -U postgres -d class_db -v ON_ERROR_STOP=1 -c $classes
    } catch {
        docker compose -p $Project exec -T payment-db psql -U postgres -d payment_db -c "DELETE FROM declined_charges WHERE enrollment_id='$id'"
        throw
    }
    Write-Host "student01 (SV001) | $prefix-OK | $prefix-DECLINE | $prefix-RECOVER | $prefix-ADV"
} finally {
    Pop-Location
}
