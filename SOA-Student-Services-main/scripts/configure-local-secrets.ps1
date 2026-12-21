$ErrorActionPreference = 'Stop'

$envPath = Join-Path (Split-Path -Parent $PSScriptRoot) '.env'
$settings = [ordered]@{
    POSTGRES_ADMIN_USER = 'postgres'
    PROFILE_DB_NAME = 'profile_db'
    PROFILE_DB_USER = 'profile_app'
    DOCUMENT_DB_NAME = 'document_db'
    DOCUMENT_DB_USER = 'document_app'
    AUDIT_DB_NAME = 'audit_db'
    AUDIT_DB_USER = 'audit_app'
    RABBITMQ_USER = 'student_app'
    JWT_EXPIRATION_SECONDS = '86400'
    JWT_ISSUER = 'student-profile-auth-service'
}

$previous = @{}
if (Test-Path -LiteralPath $envPath) {
    foreach ($line in Get-Content -LiteralPath $envPath) {
        if ($line -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') {
            $previous[$Matches[1]] = $Matches[2]
        }
    }
}

$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
try {
    foreach ($key in @('POSTGRES_ADMIN_PASSWORD', 'PROFILE_DB_PASSWORD', 'DOCUMENT_DB_PASSWORD',
        'AUDIT_DB_PASSWORD', 'RABBITMQ_PASSWORD', 'JWT_SECRET', 'INTERNAL_SERVICE_KEY',
        'COURSE_DB_PASSWORD', 'CLASS_DB_PASSWORD', 'ENROLLMENT_DB_PASSWORD', 'PAYMENT_DB_PASSWORD',
        'GRAFANA_ADMIN_PASSWORD', 'OPS_METRICS_KEY')) {
        $value = $previous[$key]
        if ([string]::IsNullOrWhiteSpace($value) -or $value.StartsWith('CHANGE_ME')) {
            $bytes = New-Object byte[] 32
            $rng.GetBytes($bytes)
            $value = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
        }
        $settings[$key] = $value
        $previous.Remove($key)
    }
} finally {
    $rng.Dispose()
}

foreach ($key in $previous.Keys) {
    $settings[$key] = $previous[$key]
}
$lines = foreach ($entry in $settings.GetEnumerator()) { '{0}={1}' -f $entry.Key, $entry.Value }
Set-Content -LiteralPath $envPath -Value $lines -Encoding ascii
Write-Host 'Da cap nhat .env. Mat khau da cau hinh duoc giu nguyen.'

