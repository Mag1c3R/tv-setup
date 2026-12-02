# Спасение Google TV: возвращает стандартный главный экран, как только телевизор появится в сети.
#   irm https://raw.githubusercontent.com/Mag1c3R/tv-setup/main/rescue.ps1 | iex
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$LauncherX = 'com.google.android.apps.tv.launcherx'

$Work = Join-Path $env:TEMP ("tv-rescue-" + [guid]::NewGuid())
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

  Write-Host 'Жду телевизор (до 15 минут). Ничего не нажимайте на нём и не выключайте из розетки.'
  Write-Host 'Если появится «Разрешить отладку?» — нажмите «Разрешить».'
  $done = $false
  for ($i = 0; $i -lt 450 -and -not $done; $i++) {
    & $Adb connect $Ip 2>&1 | Out-Null
    if (((& $Adb -s $Ip get-state 2>$null) -join '') -eq 'device') {
      $r = ((& $Adb -s $Ip shell pm enable $LauncherX 2>&1) -join ' ')
      if ($r -match 'enabled') {
        & $Adb -s $Ip shell input keyevent KEYCODE_HOME 2>&1 | Out-Null
        Write-Host "`nСтандартный экран Google TV включён: $r" -ForegroundColor Green
        $done = $true
      }
    }
    if (-not $done) { Write-Host -NoNewline '.'; Start-Sleep 2 }
  }
  if (-not $done) {
    Write-Host "`nТелевизор так и не ответил. Если на экране выбор языка или «Добро пожаловать» — он сбросился к заводским настройкам." -ForegroundColor Red
  } else {
    Start-Sleep 3
    Write-Host ((& $Adb -s $Ip shell 'dumpsys activity activities | grep -m1 mFocusedApp' 2>&1) -join '')
    Write-Host 'Телевизор в безопасном состоянии. Отладка оставлена включённой.'
  }
} finally {
  if ($Adb -and (Test-Path $Adb)) { & $Adb kill-server 2>&1 | Out-Null }
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
