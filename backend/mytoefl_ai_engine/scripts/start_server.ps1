# Lance MYTOEFL AI ENGINE sur 0.0.0.0:8000 (charge .env s'il existe)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$EnvFile = Join-Path $Root ".env"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        if ($_ -match '^\s*([^#][^=]+)=(.*)$') {
            $k = $matches[1].Trim()
            $v = $matches[2].Trim()
            [Environment]::SetEnvironmentVariable($k, $v, "Process")
        }
    }
}

Write-Host "[MYTOEFL AI ENGINE] Demarrage sur http://0.0.0.0:8000 ..."
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
