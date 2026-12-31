# RIZZ Notch + ERP 녹음 설치. 다시 실행하면 업데이트(복구)된다. 관리자 권한이 필요 없다.
#   설치:  irm https://raw.githubusercontent.com/glowup-rizz-tools/rizz-notch/main/install.ps1 | iex
#   제거:  설정 > 앱 > 설치된 앱 > RIZZ Notch > 제거
# 이 파일은 BOM 없는 UTF-8로, raw.githubusercontent.com에서 받는다.
# Releases에 올려 받으면 글자표가 빠져 윈도우 기본 PowerShell 5.1에서 한글이 깨질 수 있다.

& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue' # 5.1은 진행 막대를 그리느라 큰 파일을 아주 느리게 받는다

  # 노치의 업데이트 버튼도 이 파일을 쓴다. 버전과 체크섬은 make.js가 넣는다
  $Version   = '0.19.1'
  $Repo      = 'glowup-rizz-tools/rizz-notch'
  $AppSha    = '63c35c1bd435bef7fab3d1d228ead630cac369ca75e0e792a90c88ae701667e4'
  $RecordSha = 'f71ab7b65ab1922b54283b05a996756b6a402c5cf63c5a7bb506d0cad0887724'

  $From    = "https://github.com/$Repo/releases/download/v0.19.1"
  $Root    = Join-Path $env:LOCALAPPDATA 'Programs'
  $Dir     = Join-Path $Root 'RIZZ Notch'
  $New     = Join-Path $Root 'RIZZ Notch.new'
  $Old     = Join-Path $Root 'RIZZ Notch.old'
  $Exe     = Join-Path $Dir 'RIZZ Notch.exe'
  $Record  = Join-Path $Dir 'ERP-Record.exe'
  $Work    = Join-Path $Root 'RIZZ Notch.download'
  $RegKey  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\RIZZ Notch'
  $step    = '준비'
  $smart   = $false

  # 노치의 업데이트 버튼이 진행 막대와 실패한 이유를 보여 줄 수 있게 적어 둔다. 적지 못해도 설치는 계속한다
  function Set-Progress($text) {
    if ($env:RIZZ_PROGRESS) { try { [IO.File]::WriteAllText($env:RIZZ_PROGRESS, "$text") } catch {} }
  }

  # 조금씩 받으면서 어디까지 받았는지 알린다. 받기는 전체의 85%로 친다
  function Get-File($url, $file, $show) {
    $res = [Net.WebRequest]::Create($url).GetResponse()
    try {
      $all = $res.ContentLength
      $in = $res.GetResponseStream()
      $out = [IO.File]::Create($file)
      try {
        $buffer = New-Object byte[] 1048576
        $sum = [long]0; $last = -1
        while (($n = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
          $out.Write($buffer, 0, $n)
          $sum += $n
          if ($show -and $all -gt 0) {
            $now = [int][Math]::Floor($sum * 85 / $all)
            if ($now -ne $last) { Set-Progress $now; $last = $now }
          }
        }
      } finally { $out.Dispose(); $in.Dispose() }
      if ($all -gt 0 -and $sum -ne $all) { throw '받다가 끊겼어요' }
    } finally { $res.Dispose() }
  }

  function Get-Checked($name, $sha, $show) {
    $file = Join-Path $Work $name
    for ($i = 1; ; $i++) {
      try {
        # 마지막 한 번은 윈도우 기본 방식으로 받아 본다
        if ($i -lt 3) { Get-File "$From/$name" $file $show } else { Invoke-WebRequest -Uri "$From/$name" -OutFile $file -UseBasicParsing }
        break
      }
      catch { if ($i -ge 3) { throw }; Start-Sleep -Seconds 3 }
    }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $sha) { throw '받은 파일이 원본과 달라요' }
    $file
  }

  function Remove-Folder($path) {
    for ($i = 0; (Test-Path -LiteralPath $path) -and $i -lt 10; $i++) {
      Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
      if (Test-Path -LiteralPath $path) { Start-Sleep -Milliseconds 500 }
    }
  }

  # 백신이 새 파일을 검사하는 동안에는 폴더 이름을 바꾸지 못할 수 있다
  function Move-Folder($a, $b) {
    for ($i = 1; ; $i++) {
      try { [IO.Directory]::Move($a, $b); return } catch { if ($i -ge 20) { throw }; Start-Sleep -Milliseconds 500 }
    }
  }

  # 켜져 있는 노치에 끄라고 하고, 안 꺼지면 강제로 끈다. 예전 압축 폴더에서 켠 것도 꺼진다
  function Stop-Notch($program) {
    if (-not (Get-Process -Name 'RIZZ Notch' -ErrorAction SilentlyContinue)) { return }
    Start-Process -FilePath $program -ArgumentList '--quit'
    for ($i = 0; $i -lt 20; $i++) {
      Start-Sleep -Milliseconds 500
      if (-not (Get-Process -Name 'RIZZ Notch' -ErrorAction SilentlyContinue)) { return }
    }
    Get-Process -Name 'RIZZ Notch' -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 1
  }

  # 스마트 앱 컨트롤이 켜져 있으면 1이다. 2는 지켜보기만 하는 상태라 막지 않는다. 읽지 못하면 켜져 있다고 하지 않는다
  function Test-SmartControl {
    try { (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction Stop).VerifiedAndReputablePolicyState -eq 1 } catch { $false }
  }

  # 끌지는 쓰는 사람이 정한다. 여기서는 설정 창을 열고 방법만 알려 준다
  function Show-SmartHelp {
    try { Start-Process 'windowsdefender://smartapp/' } catch {}
    Write-Host ''
    Write-Host '설치는 됐는데, 윈도우의 "스마트 앱 컨트롤"이 RIZZ Notch를 막고 있어요.' -ForegroundColor Yellow
    Write-Host 'RIZZ Notch에 아직 회사 서명이 없어서 그래요. 아래처럼 하면 열려요.'
    Write-Host ''
    Write-Host '  1. 지금 열린 "스마트 앱 컨트롤" 창에서 [끄기]를 눌러요.' -ForegroundColor Cyan
    Write-Host '     창이 안 보이면: Windows 보안 > 앱 및 브라우저 컨트롤 > 스마트 앱 컨트롤 설정'
    Write-Host '  2. 바탕화면의 RIZZ Notch를 두 번 눌러요. 다시 설치하지 않아도 돼요.' -ForegroundColor Cyan
    Write-Host '     안 열리면 컴퓨터를 다시 시작한 뒤 눌러 보세요.'
    Write-Host ''
    Write-Host '끄면 서명이 없는 다른 앱도 막지 않으니, 모르는 앱은 열지 마세요. 백신은 그대로 켜져 있어요.'
    Write-Host '끄기 어렵거나 그래도 안 열리면 이 화면을 찍어 AI팀에 보내 주세요.'
  }

  # 한국어가 아닌 윈도우에서는 한글 이름으로 바로 저장이 안 될 수 있어, 영어로 만들고 이름을 바꾼다
  function New-Shortcut($folder, $name, $target) {
    $temp = Join-Path $folder 'rizz-setup.lnk'
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($temp)
    $s.TargetPath = $target
    $s.WorkingDirectory = Split-Path $target
    $s.IconLocation = "$target,0"
    $s.Save()
    Move-Item -LiteralPath $temp -Destination (Join-Path $folder "$name.lnk") -Force
  }

  try {
    if ('녹음'.Length -ne 2) { throw 'Encoding error: load this script from raw.githubusercontent.com' }
    if (-not [Environment]::Is64BitOperatingSystem) { throw '64비트 윈도우가 필요해요' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($env:LOCALAPPDATA))
    if ($drive.AvailableFreeSpace -lt 1GB) { throw 'C 드라이브에 1GB 이상 빈 공간이 필요해요' }
    # 지난번에 바꾸다 멈췄으면 예전 폴더를 되돌린다
    if ((Test-Path -LiteralPath $Old) -and -not (Test-Path -LiteralPath $Exe)) { Remove-Folder $Dir; Move-Folder $Old $Dir }
    foreach ($p in $New, $Old, $Work) { Remove-Folder $p }
    New-Item -ItemType Directory -Path $Work -Force | Out-Null

    $step = '내려받기'
    Write-Host "RIZZ Notch $Version 을 받고 있어요. 몇 분 걸릴 수 있어요."
    $zip = Get-Checked "RIZZ-Notch-Windows-$Version.zip" $AppSha $true
    $rec = Get-Checked 'ERP-Record.exe' $RecordSha

    $step = '압축 풀기'
    Set-Progress 90
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $New, [Text.Encoding]::UTF8)
    $made = Join-Path $New 'RIZZ Notch' # 압축 파일 맨 위에 있는 폴더
    if (-not (Test-Path -LiteralPath (Join-Path $made 'RIZZ Notch.exe'))) { throw '압축 파일 안에 앱이 없어요' }
    Copy-Item -LiteralPath $rec -Destination (Join-Path $made 'ERP-Record.exe')

    # 패치노트가 없던 버전에서 처음 올릴 때도 이전 버전을 확인한다.
    if (Test-Path -LiteralPath $Exe) {
      $prev = (Get-ItemProperty -LiteralPath $RegKey -Name DisplayVersion -ErrorAction SilentlyContinue).DisplayVersion
      if ($prev -match '^\d+\.\d+\.\d+$') { [IO.File]::WriteAllText((Join-Path $made 'previous-version.txt'), $prev) }
    }
    $step = '앱 바꾸기'
    Set-Progress 98
    Start-Sleep -Milliseconds 800 # 막대가 다 찬 것을 보고 꺼지게 한다
    Stop-Notch (Join-Path $made 'RIZZ Notch.exe')
    if (Test-Path -LiteralPath $Dir) { Move-Folder $Dir $Old }
    try { Move-Folder $made $Dir }
    catch { if (Test-Path -LiteralPath $Old) { Move-Folder $Old $Dir }; throw }

    $step = '아이콘 만들기'
    $desktop = [Environment]::GetFolderPath('Desktop') # OneDrive로 옮겨진 바탕화면도 찾는다
    $start = [Environment]::GetFolderPath('Programs')
    foreach ($place in $desktop, $start) {
      New-Shortcut $place 'ERP 녹음' $Record
      New-Shortcut $place 'RIZZ Notch' $Exe
    }

    $step = '제거 방법 등록'
    $bye = @'
$ErrorActionPreference = 'SilentlyContinue'
$dir = Join-Path $env:LOCALAPPDATA 'Programs\RIZZ Notch'
Start-Process (Join-Path $dir 'RIZZ Notch.exe') '--quit'
Start-Sleep 4
Get-Process 'RIZZ Notch' | Stop-Process -Force
Start-Sleep 1
foreach ($p in [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs')) {
  foreach ($n in 'ERP 녹음.lnk', 'RIZZ Notch.lnk') { Remove-Item -LiteralPath (Join-Path $p $n) -Force }
}
# 컴퓨터를 켤 때 자동 실행되던 것도 지운다. 이름 대신 이 폴더를 가리키는지로 찾는다
$run = Get-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
foreach ($n in $run.GetValueNames()) {
  if ("$($run.GetValue($n))" -like "*$dir\*") { Remove-ItemProperty -LiteralPath $run.PSPath -Name $n }
}
# ERP와 슬랙 로그인 기록까지 지운다
Remove-Item -LiteralPath (Join-Path $env:APPDATA 'RIZZ Notch') -Recurse -Force
Remove-Item -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\RIZZ Notch' -Recurse -Force
Set-Location $env:SystemRoot
Remove-Item -LiteralPath $dir -Recurse -Force
'@
    $byeFile = Join-Path $Dir 'uninstall.ps1'
    [IO.File]::WriteAllText($byeFile, $bye, (New-Object Text.UTF8Encoding $true)) # 5.1이 한글을 읽으려면 BOM이 필요하다
    New-Item -Path $RegKey -Force | Out-Null
    $values = @{
      DisplayName = 'RIZZ Notch'; DisplayVersion = $Version; Publisher = 'GLOWUP RIZZ'; DisplayIcon = $Exe; InstallLocation = $Dir
      UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$byeFile`""
    }
    foreach ($k in $values.Keys) { New-ItemProperty -LiteralPath $RegKey -Name $k -Value $values[$k] -Force | Out-Null }
    foreach ($k in 'NoModify', 'NoRepair') { New-ItemProperty -LiteralPath $RegKey -Name $k -Value 1 -PropertyType DWord -Force | Out-Null }

    $step = '실행'
    # 탐색기를 거쳐 켜면, 관리자 창에서 설치했어도 앱은 보통 권한으로 켜진다. 자동 실행 등록은 앱이 스스로 한다
    Start-Process explorer.exe -ArgumentList "`"$Exe`""
    $on = $false
    for ($i = 0; $i -lt 30 -and -not $on; $i++) {
      Start-Sleep -Milliseconds 500
      $on = [bool](Get-Process -Name 'RIZZ Notch' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe })
    }
    if (-not $on -and (Test-SmartControl)) { $smart = $true; throw '스마트 앱 컨트롤이 앱을 막았어요' }
    if (-not $on) { throw '설치는 됐지만 앱이 켜지지 않았어요. 윈도우 보안이 막았을 수 있어요' }

    foreach ($p in $New, $Old, $Work) { Remove-Folder $p }
    Write-Host '설치가 끝났어요. 화면 맨 위 가운데의 RIZZ Notch와 바탕화면의 ERP 녹음을 쓰면 돼요.' -ForegroundColor Green
  } catch {
    foreach ($p in $New, $Work) { Remove-Folder $p }
    Set-Progress "실패 [$step] $($_.Exception.Message)"
    if ($smart -and -not $env:RIZZ_UPDATE) { Show-SmartHelp; return } # 다시 켜면 막혔다는 창만 또 뜬다
    Write-Host "설치하지 못했어요 [$step] $($_.Exception.Message) 이 줄을 AI팀에 보내 주세요." -ForegroundColor Red
    # 앱을 끈 뒤에 실패했으면 다시 켠다
    if ((Test-Path -LiteralPath $Exe) -and -not (Get-Process -Name 'RIZZ Notch' -ErrorAction SilentlyContinue)) { Start-Process explorer.exe -ArgumentList "`"$Exe`"" }
    if ($env:RIZZ_UPDATE) { exit 1 } # 업데이트 버튼이 실패를 알 수 있게 한다. 직접 붙여 넣은 창은 닫지 않는다
  }
}
