# Трансляция экрана телефона не работает: включить обратно всё, что для неё нужно.
#   Android-телефон -> Chromecast (com.google.android.apps.mediashell), его мог отключить install.ps1 по вопросу
#   «Отключить голосового ассистента Google и Chromecast?». iPhone -> приложение AirPlay.
# Ничего не удаляет и не отключает. Отладка по сети остаётся включённой.
#   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/cast-fix.ps1 | iex
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Cast    = 'com.google.android.apps.mediashell'
$AirPlay = 'io.github.jqssun.airplay'

$Work = Join-Path $env:TEMP ("tv-cast-" + [guid]::NewGuid())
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

  Write-Host "`nТелевизор: $((S getprop ro.product.model).Trim()), Android $((S getprop ro.build.version.release).Trim())"
  $disabled = (S pm list packages -d) -split "`n" | ForEach-Object { $_ -replace '^package:', '' } | Where-Object { $_ }
  Write-Host "Отключённые приложения ($($disabled.Count)):"
  $disabled | ForEach-Object { Write-Host "  $_" }

  # 1. Chromecast и всё, что похоже на трансляцию (Miracast, DLNA, «screen share» производителя).
  $want = @($Cast, 'com.google.android.gms') + ($disabled | Where-Object { $_ -match 'cast|miracast|mirror|screen|dlna|dmr|projection|wfd|display|multiscreen' })
  foreach ($p in ($want | Select-Object -Unique)) {
    if ($disabled -contains $p) { $r = S pm enable $p; Write-Host "  включено: $p  ($($r.Trim()))" -ForegroundColor Green }
  }
  if (-not (S pm list packages $Cast)) { Write-Host "  На телевизоре нет $Cast (Chromecast встроенный)." -ForegroundColor Yellow }
  # TCL/iFFalcon: разрешить автозапуск, иначе система может не поднимать службы в фоне.
  foreach ($p in $Cast, $AirPlay) {
    foreach ($op in 'AUTO_START', 'APP_AUTO_START', 'RUN_ANY_IN_BACKGROUND', 'RUN_IN_BACKGROUND') { S appops set $p $op allow 2>$null | Out-Null }
    S cmd deviceidle whitelist "+$p" 2>$null | Out-Null
  }
  S am force-stop $Cast | Out-Null
  S am startservice -n "$Cast/com.google.android.apps.mediashell.MediaShellCastReceiverService" 2>$null | Out-Null

  # 2. AirPlay для iPhone: запустить и оставить открытым на главной вкладке.
  if (S pm list packages $AirPlay) {
    S am force-stop $AirPlay | Out-Null
    S monkey -p $AirPlay -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    Start-Sleep 4
    S input keyevent KEYCODE_HOME | Out-Null
    $apid = (S pidof $AirPlay).Trim()
    if ($apid) { Write-Host '  AirPlay запущен (для iPhone).' -ForegroundColor Green } else { Write-Host '  AirPlay не запустился: откройте его на телевизоре вручную.' -ForegroundColor Yellow }
  }

  Write-Host "`nПопробуйте трансляцию заново:"
  Write-Host '  Android: шторка -> «Трансляция экрана» (или Google Home -> телевизор). Телефон и ТВ в одной Wi-Fi сети.'
  Write-Host '  iPhone: Пункт управления -> «Повтор экрана» -> телевизор.'
  Write-Host '  Если включён VPN (Happ) на телефоне — выключите его на время трансляции.'
  Write-Host 'Не заработало — пришлите скрин этого окна целиком.'
  Write-Host 'Отладка по сети оставлена включённой.'
  & $Adb disconnect $Ip 2>&1 | Out-Null
} finally {
  if ($Adb -and (Test-Path $Adb)) { & $Adb kill-server 2>&1 | Out-Null }
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
