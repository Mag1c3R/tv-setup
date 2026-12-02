# Делает лаунчер главным экраном, если после install.ps1 остался прежний (в том числе на Google TV).
#   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/fix-home.ps1 | iex
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Launcher = 'com.gathin.tvhome'
$LauncherX = 'com.google.android.apps.tv.launcherx'
$Wraith = 'com.google.android.tungsten.setupwraith'

$Work = Join-Path $env:TEMP ("tv-fix-" + [guid]::NewGuid())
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
  if ($state -ne 'device') { Write-Host 'Телевизор не отвечает: включите «Отладку по сети» (Настройки → Для разработчиков).' -ForegroundColor Red; return }
  function S { ((& $Adb -s $Ip shell @args 2>&1) -join "`n").Replace("`r", '') }
  function Focused { (S dumpsys activity activities | Select-String 'mFocusedApp' | Select-Object -First 1).ToString() }
  function GoHome { S cmd package set-home-activity --user 0 "$Launcher/.MainActivity" | Out-Null; S input keyevent KEYCODE_HOME | Out-Null; Start-Sleep 3 }

  Write-Host ("`nТелевизор: " + (S getprop ro.product.model) + ", Android " + (S getprop ro.build.version.release))
  if (-not (S pm list packages $Launcher)) { Write-Host 'Лаунчер не установлен: запустите install.ps1 ещё раз.' -ForegroundColor Red; return }

  $isGtv = [bool](S pm list packages $LauncherX)
  $hasWraith = [bool](S pm list packages $Wraith)
  if ($isGtv -and $hasWraith) {
    # Google TV: системный экран не отключается (после этого бывают перезагрузки и сброс). Новый лаунчер ставится
    # на кнопку «Домой» командой gtv-home.ps1.
    foreach ($p in $LauncherX, $Wraith) { if (S pm list packages -d $p) { S pm enable $p | Out-Null; Write-Host "  включено обратно: $p" } }
    Write-Host "`
Это Google TV. Запустите: irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/gtv-home.ps1 | iex" -ForegroundColor Yellow
  } else {
    S cmd role add-role-holder android.app.role.HOME $Launcher | Out-Null
    GoHome
    $f = Focused
    if ($f -match [regex]::Escape($Launcher)) { Write-Host "`nГотово: новый лаунчер — главный экран." -ForegroundColor Green }
    else { Write-Host "`nГлавным экраном остался другой ($f). Нажмите «Домой» на пульте и выберите Clean Your TV, «Всегда»." -ForegroundColor Yellow }
  }
  Write-Host 'Отладка по сети оставлена включённой.'
  & $Adb disconnect $Ip 2>&1 | Out-Null
} finally {
  if ($Adb -and (Test-Path $Adb)) { & $Adb kill-server 2>&1 | Out-Null }
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
