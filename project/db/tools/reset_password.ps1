# Сброс пароля пользователя postgres на "postgres" (для локальной учебной базы).
# Запускается файлом "Сбросить пароль PostgreSQL.bat".
$ErrorActionPreference = 'Stop'
$NewPassword = 'postgres'

# --- нужны права администратора: если их нет, перезапускаемся с ними
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

function Pause-End { Write-Host ''; Read-Host 'Нажмите Enter, чтобы закрыть окно' | Out-Null }

try {
    # --- ищем установленный PostgreSQL: сначала в реестре, потом в Program Files
    $inst = @()
    if (Test-Path 'HKLM:\SOFTWARE\PostgreSQL\Installations') {
        foreach ($k in Get-ChildItem 'HKLM:\SOFTWARE\PostgreSQL\Installations') {
            $p = Get-ItemProperty $k.PSPath
            $inst += [pscustomobject]@{ Base = $p.'Base Directory'; Data = $p.'Data Directory'; Service = $p.'Service ID'; Version = [double]("0" + ($p.Version -replace '[^0-9.].*$', '')) }
        }
    }
    if ($inst.Count -eq 0 -and (Test-Path 'C:\Program Files\PostgreSQL')) {
        foreach ($d in Get-ChildItem 'C:\Program Files\PostgreSQL' -Directory) {
            if (Test-Path (Join-Path $d.FullName 'data\pg_hba.conf')) {
                $inst += [pscustomobject]@{ Base = $d.FullName; Data = (Join-Path $d.FullName 'data'); Service = "postgresql-x64-$($d.Name)"; Version = [double]("0" + $d.Name) }
            }
        }
    }
    if ($inst.Count -eq 0) { throw 'PostgreSQL не найден. Установите его с сайта postgresql.org.' }
    $pg = $inst | Sort-Object Version -Descending | Select-Object -First 1

    $hba  = Join-Path $pg.Data 'pg_hba.conf'
    $psql = Join-Path $pg.Base 'bin\psql.exe'
    if (-not (Test-Path $hba))  { throw "Не найден файл $hba" }
    if (-not (Test-Path $psql)) { throw "Не найден файл $psql" }
    if (-not (Get-Service $pg.Service -ErrorAction SilentlyContinue)) {
        $svc = Get-Service | Where-Object { $_.Name -like 'postgresql*' } | Select-Object -First 1
        if (-not $svc) { throw 'Не найдена служба PostgreSQL.' }
        $pg.Service = $svc.Name
    }
    Write-Host "Найден PostgreSQL: $($pg.Base)"
    Write-Host "Служба: $($pg.Service)"

    # --- 1. временно разрешаем вход без пароля
    $backup = "$hba.bak"
    Copy-Item $hba $backup -Force
    $lines = Get-Content $hba
    $patched = foreach ($l in $lines) {
        if ($l -notmatch '^\s*#' -and $l -match '(scram-sha-256|md5|password)\s*$') { $l -replace '(scram-sha-256|md5|password)\s*$', 'trust' } else { $l }
    }
    [IO.File]::WriteAllLines($hba, [string[]]$patched)
    Write-Host 'Перезапускаю службу...'
    Restart-Service $pg.Service -Force
    Start-Sleep -Seconds 3

    # --- 2. задаём новый пароль
    & $psql -h localhost -U postgres -d postgres -c "ALTER USER postgres PASSWORD '$NewPassword';"
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось сменить пароль.' }
} catch {
    Write-Host ''
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    if ($backup -and (Test-Path $backup)) { Copy-Item $backup $hba -Force; Restart-Service $pg.Service -Force -ErrorAction SilentlyContinue }
    Pause-End
    exit 1
}

# --- 3. возвращаем проверку пароля
Copy-Item $backup $hba -Force
Restart-Service $pg.Service -Force
Write-Host ''
Write-Host "Готово! Пароль пользователя postgres теперь: $NewPassword" -ForegroundColor Green
Write-Host 'Теперь запустите "Создать базу (Windows).bat" и введите этот пароль.'
Pause-End
