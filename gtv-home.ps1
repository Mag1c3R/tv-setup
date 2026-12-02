# Google TV: новый лаунчер на кнопке «Домой», без отключения системных приложений.
# Стандартный экран Google остаётся включённым (отключать его на Google TV опасно: перезагрузки, сброс). Помощник
# лаунчера (HomeKeyService, служба спец. возможностей) открывает новый лаунчер по «Домой» и уводит с экрана Google.
#   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/gtv-home.ps1 | iex
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Launcher  = 'com.gathin.tvhome'
$LauncherX = 'com.google.android.apps.tv.launcherx'
$Wraith    = 'com.google.android.tungsten.setupwraith'
$Svc       = "$Launcher/.HomeKeyService"

$Work = Join-Path $env:TEMP ("tv-gtv-" + [guid]::NewGuid())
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

  if (-not (S pm list packages $Launcher)) { Write-Host 'Лаунчер не установлен: запустите install.ps1.' -ForegroundColor Red; return }

  # 1. Системное — включено, как было с завода.
  foreach ($p in $LauncherX, $Wraith) { if (S pm list packages -d $p) { S pm enable $p | Out-Null; Write-Host "  включено обратно: $p" } }

  # 2. config.json лаунчера: stock_home_redirect, город (если был) сохраняется.
  $cfgPath = "/sdcard/Android/data/$Launcher/files/config.json"
  $old = S cat $cfgPath
  $cfg = $null
  try { if ($old -and $old.Trim().StartsWith('{')) { $cfg = $old | ConvertFrom-Json } } catch { }
  if (-not $cfg) { $cfg = New-Object PSObject }
  $cfg | Add-Member -NotePropertyName stock_home_redirect -NotePropertyValue $LauncherX -Force
  [IO.File]::WriteAllText("$Work\config.json", ($cfg | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding $false))
  & $Adb -s $Ip push "$Work\config.json" /data/local/tmp/tvsetup-config.json 2>&1 | Out-Null
  S "rm -f $cfgPath; o=`$(content write --uri content://$Launcher.theme/config.json < /data/local/tmp/tvsetup-config.json 2>&1); case `"`$o`" in *rror*|*nsupported*) mkdir -p /sdcard/Android/data/$Launcher/files; cp /data/local/tmp/tvsetup-config.json $cfgPath;; esac; rm -f /data/local/tmp/tvsetup-config.json" | Out-Null

  # 3. Помощник «Домой» — рядом с уже включёнными службами (AirPlay-помощник остаётся).
  $cur = (S settings get secure enabled_accessibility_services).Trim()
  if ($cur -notlike "*$Svc*") {
    if (-not $cur -or $cur -eq 'null') { S settings put secure enabled_accessibility_services $Svc | Out-Null }
    else { S settings put secure enabled_accessibility_services "${cur}:$Svc" | Out-Null }
  }
  S settings put secure accessibility_enabled 1 | Out-Null

  # 4. Перезапуск лаунчера и проверка.
  S am force-stop $Launcher | Out-Null
  S am start -n "$Launcher/.MainActivity" | Out-Null
  Start-Sleep 3
  S input keyevent KEYCODE_HOME | Out-Null
  Start-Sleep 3
  $f = (S dumpsys activity activities | Select-String 'mFocusedApp' | Select-Object -First 1).ToString()
  if ($f -match [regex]::Escape($Launcher)) {
    Write-Host "`nГотово: по «Домой» открывается новый лаунчер. Системный экран Google не отключён." -ForegroundColor Green
    Write-Host 'Если громкость с пульта стала прибавляться рывками или «Домой» ведёт себя странно — скажите, это откатывается.'
  } else {
    Write-Host "`nНа экране: $f. Нажмите «Домой» на пульте пару раз и проверьте." -ForegroundColor Yellow
  }
  Write-Host 'Отладка по сети оставлена включённой.'
  & $Adb disconnect $Ip 2>&1 | Out-Null
} finally {
  if ($Adb -and (Test-Path $Adb)) { & $Adb kill-server 2>&1 | Out-Null }
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
