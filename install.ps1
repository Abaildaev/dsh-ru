# Ставит официальный DeepSeek Harness для Windows и добавляет русский язык, модели OpenUncensored,
# картинки и видео. Спрашивает ключи, чтобы не нужно было входить в аккаунт DeepSeek.
# -Silent: установка без окон. -NoOpen: не запускать приложение в конце. -Branch: ветка репозитория.
# Файл сохранён в UTF-8 с BOM: без него Windows PowerShell 5.1 портит русский текст.
param([switch]$Silent, [switch]$NoOpen, [string]$Branch = 'main')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # с индикатором загрузка в PowerShell 5.1 идёт в разы медленнее
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 # TLS 1.2

$AppUrl = 'https://download.deepseek.com/desktop/dsh-latest-windows-x64.exe'
$RepoUrl = "https://raw.githubusercontent.com/Abaildaev/dsh-ru/$Branch"
$Files = 'cordis.patch.yml', 'dsh-ru-media/package.json', 'dsh-ru-media/index.js', 'dsh-ru-media/client.js'
$Publisher = 'Hangzhou DeepSeek Artificial Intelligence Co., Ltd.'
$DataDir = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$ProfileDir = Join-Path $DataDir 'profiles\desktop'
$Conf = Join-Path $ProfileDir 'cordis.patch.yml'
$Keys = Join-Path $DataDir '.credentials.yaml'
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

function Test-Entry($Text, $Id) { $Text -match "(?m)^ *- id: *['`"]?$Id['`"]? *(#.*)?\r?$" }

# Обновляем запись из прежней сборки, сохраняя пользовательские параметры.
function Update-DeepSeekProfile([string]$Text, [string]$Template) {
    $options = [regex]::Match($Template, '(?m)^            compat:\n              thinkingFormat: deepseek\n            reasoningEfforts:\n(?:              [^\n]+\n)+')
    if (-not $options.Success) { throw 'В шаблоне отсутствуют уровни рассуждения DeepSeek.' }
    $route = [regex]::Match($Text, '(?m)^      openuncensored: *\n(?: {8}[^\n]*\n| *\n| *#[^\n]*\n)+')
    if (-not $route.Success -or $route.Value -cnotmatch '(?m)^        models: *$' -or
        $route.Value -cnotmatch '(?m)^        api: ["\x27]?openai-completions["\x27]? *$' -or
        $route.Value -cnotmatch '(?m)^        baseURL: ["\x27]?https://api\.openuncensored\.com/v1/?["\x27]? *$' -or
        $route.Value -cmatch '(?m)^(?:        (?:reasoning|modelOverrides)|          thinkingFormat):') { return $Text }
    $model = [regex]::Match($route.Value, '(?m)^          - id: ["\x27]?deepseek-v4\.1-flash-1214-uncensored["\x27]? *\n(?: {12}[^\n]*\n| *\n| *#[^\n]*\n)*')
    if (-not $model.Success -or $model.Value -cmatch '(?m)^            (?:compat|reasoningEfforts):') { return $Text }
    $Text = $Text.Insert($route.Index + $model.Index + $model.Length, $options.Value)
    if ($Text -cmatch '(?m)^    - id: ru-media *$') {
        $Text = $Text -creplace '(?m)^(- id: locale *\n(?:  [^\n]*\n)*?    preference: )ru *$', '${1}ru-x-dsh'
    }
    return $Text
}

function Test-Key($Name) {
    (Test-Path -LiteralPath $Keys) -and [IO.File]::ReadAllText($Keys) -match "(?m)^ +['`"]?$Name['`"]? *:"
}

# Записывает ключ в хранилище приложения. Папка пользователя закрыта от других учётных записей.
function Save-Key($Name, $Value) {
    $text = if (Test-Path -LiteralPath $Keys) { [IO.File]::ReadAllText($Keys) -replace "`r`n", "`n" } else { "version: 1`n" }
    $text = $text.TrimEnd("`n") + "`n"
    $refs = [regex]::Match($text, '(?m)^refs:[ \t]*(\{\}[ \t]*)?(#.*)?\n(?=(?:[ \t]*(?:#.*)?\n)*(?<pad> *))')
    if ($refs.Success) {
        $pad = if ($refs.Groups['pad'].Value) { $refs.Groups['pad'].Value } else { '  ' }
        $text = $text.Remove($refs.Index, $refs.Length).Insert($refs.Index, "refs:`n$pad${Name}: `"$Value`"`n")
    } else {
        $text += "refs:`n  ${Name}: `"$Value`"`n"
    }
    [IO.File]::WriteAllText($Keys, $text, $Utf8)
}

function Read-Key($Name, $Title) {
    if (Test-Key $Name) { return }
    $question = "Ключ $Title (вставьте и нажмите Enter; если его нет, просто Enter)"
    $value = if ([Console]::IsInputRedirected) {
        [Console]::In.ReadLine()
    } else {
        (New-Object Net.NetworkCredential '', (Read-Host $question -AsSecureString)).Password
    }
    $value = "$value" -replace '\s', ''
    if (-not $value) { return }
    if ($value -notmatch '^[A-Za-z0-9._-]+$') {
        Write-Host 'Это не похоже на ключ, пропускаю. Его можно добавить в приложении.'
        return
    }
    Save-Key $Name $value
    Write-Host "Ключ $Title сохранён."
}

if (-not [Environment]::Is64BitOperatingSystem) { Stop-Install 'нужна 64-разрядная Windows.' }

$temp = Join-Path ([IO.Path]::GetTempPath()) ('dsh-ru-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    # Файлы берём из папки репозитория, а если скрипт скачан отдельно, то с GitHub.
    $source = $PSScriptRoot
    if (-not $source -or -not (Test-Path -LiteralPath (Join-Path $source 'dsh-ru-media\index.js'))) {
        $source = Join-Path $temp 'repo'
        New-Item -ItemType Directory -Path (Join-Path $source 'dsh-ru-media') | Out-Null
        foreach ($file in $Files) {
            Invoke-WebRequest -UseBasicParsing -Uri "$RepoUrl/$file" -OutFile (Join-Path $source $file)
        }
    }
    # С коротким путём к плагину приложение не сохраняет выбор модели для картинок, поэтому пишем полный адрес.
    $short = 'name: ./dsh-ru-media/index.js'
    $full = 'name: ' + [Uri]::new((Join-Path $ProfileDir 'dsh-ru-media\index.js'), [UriKind]::Absolute).AbsoluteUri
    $new = ([IO.File]::ReadAllText((Join-Path $source 'cordis.patch.yml')) -replace "`r`n", "`n").Replace($short, $full)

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
    $media = Join-Path $ProfileDir 'dsh-ru-media'
    New-Item -ItemType Directory -Force -Path $media | Out-Null
    Copy-Item -Path (Join-Path $source 'dsh-ru-media\*') -Destination $media -Force
    $old = if (Test-Path -LiteralPath $Conf) { [IO.File]::ReadAllText($Conf) } else { '' }
    $plain = $old -replace '(?m)#.*$', '' -replace '\s', ''
    if ($plain -eq '' -or $plain -eq '[]') {
        [IO.File]::WriteAllText($Conf, $new, $Utf8)
        Write-Host "Настройки добавлены: $Conf"
    } else {
        $add = @('locale', 'llm-pi-ai', 'ru-media' | Where-Object { -not (Test-Entry $old $_) })
        $text = ($old.Replace($short, $full) -replace "`r`n", "`n").TrimEnd("`n") + "`n"
        foreach ($id in $add) {
            $head = if ($id -eq 'ru-media') { '- insert:' } else { "- id: $id" }
            $text += [regex]::Match($new, "(?ms)^$head\n.*?(?=^[-#]|\z)").Value
        }
        $text = Update-DeepSeekProfile $text $new
        if ($text -cne ($old -replace "`r`n", "`n")) {
            $backup = "$Conf.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Copy-Item -LiteralPath $Conf -Destination $backup
            [IO.File]::WriteAllText($Conf, $text, $Utf8)
            if ($add.Count) { Write-Host "Добавлено: $($add -join ', ')." }
            Write-Host "Настройки обновлены, прежние сохранены в $backup"
        }
        if ([IO.File]::ReadAllText($Conf) -notmatch 'api\.openuncensored\.com') {
            Write-Host 'У вас уже настроены свои поставщики моделей, их я не менял.'
            Write-Host "Добавьте блок openuncensored в раздел providers файла $Conf вручную: $RepoUrl/cordis.patch.yml"
        }
    }

    Read-Key 'OPENUNCENSORED_API_KEY' 'OpenUncensored'
    Read-Key 'DEEPSEEK_API_KEY' 'DeepSeek'

    # Без DeepSeek приложение по умолчанию всё равно обращалось бы к нему, поэтому выбираем модель OpenUncensored.
    $text = [IO.File]::ReadAllText($Conf)
    if ((Test-Key 'OPENUNCENSORED_API_KEY') -and [IO.File]::ReadAllText($Keys) -notmatch 'deepseek' -and
        -not (Test-Entry $text 'agent-default-model') -and $text -match 'api\.openuncensored\.com') {
        $text = $text.TrimEnd() + "`n" + (@(
            '- id: agent-default-model'
            "  name: '@deepseek-ai/dsh-agent-default-model'"
            '  config:'
            '    provider: openuncensored'
            '    model: deepseek-v4.1-flash-1214-uncensored'
        ) -join "`n") + "`n"
        [IO.File]::WriteAllText($Conf, $text, $Utf8)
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
    if ((Test-Key 'OPENUNCENSORED_API_KEY') -or (Test-Key 'DEEPSEEK_API_KEY')) {
        Write-Host 'Готово. Если приложение уже было открыто, перезапустите его.' -ForegroundColor Green
    } else {
        Write-Host 'Готово. Ключи не введены: добавьте их в приложении или запустите скрипт ещё раз.' -ForegroundColor Green
    }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
