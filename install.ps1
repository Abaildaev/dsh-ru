# Ставит официальный DeepSeek Harness для Windows и добавляет русский язык и модели OpenUncensored.
# -Silent: установка без окон. -NoOpen: не запускать приложение в конце.
# Файл сохранён в UTF-8 с BOM: без него Windows PowerShell 5.1 портит русский текст.
param([switch]$Silent, [switch]$NoOpen)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # с индикатором загрузка в PowerShell 5.1 идёт в разы медленнее
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 # TLS 1.2

$AppUrl = 'https://download.deepseek.com/desktop/dsh-latest-windows-x64.exe'
$ConfigUrl = 'https://raw.githubusercontent.com/Abaildaev/dsh-ru/main/cordis.patch.yml'
$Publisher = 'Hangzhou DeepSeek Artificial Intelligence Co., Ltd.'
$DataDir = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$Conf = Join-Path $DataDir 'profiles\desktop\cordis.patch.yml'
$Utf8 = New-Object Text.UTF8Encoding $false

function Stop-Install($Text) {
    Write-Host "Ошибка: $Text" -ForegroundColor Red
    exit 1
}

function Test-Publisher($File) {
    $sig = Get-AuthenticodeSignature -LiteralPath $File
    $sig.Status -eq 'Valid' -and $sig.SignerCertificate.GetNameInfo('SimpleName', $false) -eq $Publisher
}

function Find-App {
    $roots = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
             'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $roots -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like 'DeepSeek Harness*' -and $_.InstallLocation } |
        ForEach-Object { Join-Path $_.InstallLocation.Trim('"') 'DeepSeek Harness.exe' } |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

if (-not [Environment]::Is64BitOperatingSystem) { Stop-Install 'нужна 64-разрядная Windows.' }

$temp = Join-Path ([IO.Path]::GetTempPath()) ('dsh-ru-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    # Настройки берём из папки репозитория, а если скрипт скачан отдельно, то с GitHub.
    $source = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'cordis.patch.yml' }
    if (-not $source -or -not (Test-Path -LiteralPath $source)) {
        $source = Join-Path $temp 'cordis.patch.yml'
        Invoke-WebRequest -UseBasicParsing -Uri $ConfigUrl -OutFile $source
    }
    $new = [IO.File]::ReadAllText($source) -replace "`r`n", "`n"

    $app = Find-App
    $setup = $null
    if ($app) {
        Write-Host "Приложение уже установлено: $app"
    } else {
        $setup = Join-Path $temp 'dsh-setup.exe'
        Write-Host 'Скачиваю DeepSeek Harness с сайта DeepSeek (около 310 МБ), это займёт несколько минут...'
        Invoke-WebRequest -UseBasicParsing -Uri $AppUrl -OutFile $setup
        if (-not (Test-Publisher $setup)) { Stop-Install 'подпись не принадлежит DeepSeek, установка остановлена.' }
    }

    # Настройки пишем до установки, чтобы приложение сразу открылось с ними.
    New-Item -ItemType Directory -Force -Path (Split-Path $Conf) | Out-Null
    $old = if (Test-Path -LiteralPath $Conf) { [IO.File]::ReadAllText($Conf) } else { '' }
    $plain = $old -replace '(?m)#.*$', '' -replace '\s', ''
    if ($plain -eq '' -or $plain -eq '[]') {
        [IO.File]::WriteAllText($Conf, $new, $Utf8)
        Write-Host "Настройки добавлены: $Conf"
    } else {
        $add = @('locale', 'llm-pi-ai' | Where-Object { $old -notmatch "(?m)^- id: *['`"]?$_['`"]? *(#.*)?\r?$" })
        if ($add.Count) {
            $backup = "$Conf.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Copy-Item -LiteralPath $Conf -Destination $backup
            $text = $old.TrimEnd() + "`n"
            foreach ($id in $add) { $text += [regex]::Match($new, "(?ms)^- id: $id\n.*?(?=^- |\z)").Value }
            [IO.File]::WriteAllText($Conf, $text, $Utf8)
            Write-Host "Добавлено: $($add -join ', '). Прежние настройки сохранены в $backup"
        }
        if ([IO.File]::ReadAllText($Conf) -notmatch 'api\.openuncensored\.com') {
            Write-Host 'У вас уже настроены свои поставщики моделей, их я не менял.'
            Write-Host "Добавьте блок openuncensored в раздел providers файла $Conf вручную: $ConfigUrl"
        }
    }

    if ($setup) {
        Write-Host 'Запускаю установщик DeepSeek...'
        $options = @{ FilePath = $setup; PassThru = $true }
        if ($Silent) { $options.ArgumentList = '/S' }
        $process = Start-Process @options
        $null = $process.Handle # без этого PowerShell 5.1 не отдаёт код завершения
        $process.WaitForExit()
        $app = Find-App
        if ($process.ExitCode -ne 0 -or -not $app) {
            Stop-Install 'установка приложения не завершена. Настройки уже добавлены, запустите скрипт ещё раз.'
        }
        Write-Host "Установлено: $app"
    }
    # После обычной установки приложение запускает сам установщик DeepSeek.
    if (-not $NoOpen -and ($Silent -or -not $setup)) { Start-Process -FilePath $app }
    Write-Host 'Готово. Вставьте ключи: Настройки -> Модели -> Редактировать.' -ForegroundColor Green
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
