# Google TV: новый лаунчер — главным экраном по-настоящему. Порядок важен: сначала мастер первой настройки
# (setupwraith), потом экран Google TV (launcherx). Иначе главным становится экран восстановления мастера, и
# телевизор уходит в перезагрузки. Перед этим — проверка, не пропадёт ли Wi-Fi; в конце — проверка, и откат, если
# новый лаунчер не на экране.
#   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/gtv-replace.ps1 | iex
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Launcher  = 'com.gathin.tvhome'
$LauncherX = 'com.google.android.apps.tv.launcherx'
$Wraith    = 'com.google.android.tungsten.setupwraith'

$Work = Join-Path $env:TEMP ("tv-gtvr-" + [guid]::NewGuid())
New-Item -ItemType Directory $Work | Out-Null
try {
  Write-Host 'Скачиваю adb…'
  try {
    Invoke-WebRequest 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile "$Work\pt.zip" -UseBasicParsing -ErrorAction Stop
    Expand-Archive "$Work\pt.zip" $Work -Force -ErrorAction Stop
  } catch { Write-Host "Не удалось скачать adb: $($_.Exception.Message)" -ForegroundColor Red; return }
  $Adb = "$Work\platform-tools\adb.exe"
  & $Adb start-server 2>&1 | Out-Null
  $Ip = (Read-Host 'IP-адрес телевизора').Trim()
  if ($Ip -notmatch ':') { $Ip = "${Ip}:5555" }
  Write-Host 'Подключаюсь. Если на телевизоре «Разрешить отладку?» — нажмите «Разрешить».'
  $state = ''
  for ($i = 0; $i -lt 30; $i++) {
    & $Adb connect $Ip 2>&1 | Out-Null
    $state = (& $Adb -s $Ip get-state 2>$null) -join ''
    if ($state -eq 'device') { break }
    Start-Sleep 2
  }
  if ($state -ne 'device') { Write-Host 'Телевизор не отвечает: включите «Отладку по сети».' -ForegroundColor Red; return }
  function S { ((& $Adb -s $Ip shell @args 2>&1) -join "`n").Replace("`r", '') }
  function Focused { (S dumpsys activity activities | Select-String 'mFocusedApp' | Select-Object -First 1).ToString() }

  if (-not (S pm list packages $Launcher)) { Write-Host 'Лаунчер не установлен: запустите install.ps1.' -ForegroundColor Red; return }
  if (-not (S pm list packages $LauncherX) -or -not (S pm list packages $Wraith)) { Write-Host 'Это не Google TV: используйте fix-home.ps1.' -ForegroundColor Yellow; return }

  # 0. Безопасный старт: экран Google включён.
  if (S pm list packages -d $LauncherX) { S pm enable $LauncherX | Out-Null; S input keyevent KEYCODE_HOME | Out-Null; Start-Sleep 3 }

  # 1. Сеть: сохранённая при первой настройке Wi-Fi принадлежит мастеру и удалится вместе с ним.
  $onWifi = [bool](S dumpsys connectivity | Select-String 'NetworkAgentInfo.*WIFI.*CONNECTED')
  $owner  = (S dumpsys wifi | Select-String -Pattern 'cname=[^ ]*' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Unique) -join ' '
  if (-not (S pm list packages -d $Wraith) -and $owner -match 'setupwraith') {
    if ($onWifi) {
      Write-Host "`nТелевизор подключён к Wi-Fi, сохранённой мастером настройки: если отключить мастер, Wi-Fi пропадёт." -ForegroundColor Yellow
      Write-Host 'Сделайте на телевизоре: Настройки → Сеть и Интернет → ваша сеть → «Удалить сеть», подключитесь к ней снова'
      Write-Host '(отладка по сети может выключиться — включите её снова) и запустите эту команду ещё раз.'
      Write-Host 'Сейчас ничего не изменено.'
      return
    }
    Write-Host 'Телевизор на кабеле; сохранённая мастером Wi-Fi удалится (на кабель это не влияет).'
  }

  # 2. Мастер первой настройки — первым, пока экран Google ещё включён.
  if (-not (S pm list packages -d $Wraith)) {
    Write-Host "Отключаю мастер первой настройки ($Wraith)…"
    S pm disable-user --user 0 $Wraith | Out-Null
    Start-Sleep 3
    if (-not (((& $Adb -s $Ip get-state 2>$null) -join '') -eq 'device')) {
      Write-Host 'Связь с телевизором пропала. Подключите его к сети заново на самом телевизоре.' -ForegroundColor Red; return
    }
  }

  # 3. Экран Google TV, затем новый лаунчер главным.
  Write-Host "Отключаю экран Google TV ($LauncherX)…"
  S pm disable-user --user 0 $LauncherX | Out-Null
  S cmd package set-home-activity --user 0 "$Launcher/.MainActivity" | Out-Null
  S input keyevent KEYCODE_HOME | Out-Null
  Start-Sleep 4
  $f = Focused
  if ($f -match [regex]::Escape($Launcher)) {
    Write-Host "`nГотово: новый лаунчер — главный экран." -ForegroundColor Green
    Write-Host 'Важно:'
    Write-Host ' • Если после отключения света телевизор начнёт перезагружаться, запустите rescue.ps1:'
    Write-Host '   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/rescue.ps1 | iex'
    Write-Host ' • Перед сбросом к заводским настройкам включите обратно «Android Setup» и «Google TV Home»'
    Write-Host '   (Настройки → Приложения → Показать системные).'
  } else {
    Write-Host "`nНовый лаунчер не вышел на экран ($f). Возвращаю экран Google TV." -ForegroundColor Yellow
    S pm enable $LauncherX | Out-Null
    S input keyevent KEYCODE_HOME | Out-Null
  }
  Write-Host 'Отладка по сети оставлена включённой.'
  & $Adb disconnect $Ip 2>&1 | Out-Null
} finally {
  if ($Adb -and (Test-Path $Adb)) { & $Adb kill-server 2>&1 | Out-Null }
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
