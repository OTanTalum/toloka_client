# Перевіряє зібраний застосунок так, як його закриває й замінює оновлення:
#   windows/test_update.ps1 -App <тека із застосунком> [-Setup <toloka-setup.exe>]
param([Parameter(Mandatory)][string]$App, [string]$Setup)
$ErrorActionPreference = 'Stop'

Add-Type -Namespace Native -Name User32 -MemberDefinition @'
[DllImport("user32.dll")]
public static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr process);
[DllImport("user32.dll", SetLastError = true)]
public static extern bool PostThreadMessage(uint thread, uint message, IntPtr w, IntPtr l);
'@

function Start-App([string]$Directory) {
  $process = Start-Process "$Directory\toloka_client.exe" -PassThru
  $null = $process.Handle # Інакше ExitCode лишиться порожнім.
  foreach ($i in 1..60) {
    Start-Sleep 1
    $process.Refresh()
    if ($process.HasExited) { throw "Застосунок не запустився: $($process.ExitCode)" }
    if ($process.MainWindowHandle -ne 0) { Start-Sleep 5; return $process }
  }
  throw 'Вікно не відкрилося'
}

# exitApplication(AppExitType.required) теж завершує цикл повідомлень
# через WM_QUIT, поки вікно ще відкрите.
foreach ($i in 1..3) {
  $process = Start-App $App
  $thread = [Native.User32]::GetWindowThreadProcessId($process.MainWindowHandle, [IntPtr]::Zero)
  if (-not [Native.User32]::PostThreadMessage($thread, 0x12, [IntPtr]::Zero, [IntPtr]::Zero)) {
    throw 'WM_QUIT не надіслано'
  }
  if (-not $process.WaitForExit(30000)) { $process.Kill(); throw 'Застосунок не закрився' }
  if ($process.ExitCode -ne 0) { throw ('Збій під час закриття: 0x{0:x8}' -f $process.ExitCode) }
}
Write-Host 'Застосунок закривається без збою'

if (-not $Setup) { return }

# Процес, що тримає файли, не заважає оновленню.
$target = Join-Path ([IO.Path]::GetTempPath()) 'toloka update (2)'
Copy-Item $App $target -Recurse
$process = Start-App $target
$env:TOLOKA_UPDATE = $target
$installer = Start-Process $Setup '/S' -PassThru
$null = $installer.Handle
if (-not $installer.WaitForExit(180000)) { $installer.Kill(); throw 'Інсталятор завис' }
if ($installer.ExitCode -ne 0) { throw "Інсталятор: $($installer.ExitCode)" }
if ($process.HasExited) { throw 'Старий процес мав працювати до кінця перевірки' }
foreach ($file in Get-ChildItem $App -Recurse -File) {
  $path = $target + $file.FullName.Substring((Get-Item $App).FullName.Length)
  if ((Get-FileHash $path).Hash -ne (Get-FileHash $file.FullName).Hash) { throw "Не оновлено: $path" }
  # Старий файл відсунуто, тож новий ніхто не тримає.
  if ($file.Name -eq 'toloka_client.exe') { [IO.File]::Open($path, 'Open', 'ReadWrite').Close() }
}
if (-not (Test-Path "$target\.toloka_old\1\toloka_client.exe")) { throw 'Старі файли не відсунуто' }
$process.Kill()
Write-Host 'Оновлення замінює файли запущеного застосунку'
