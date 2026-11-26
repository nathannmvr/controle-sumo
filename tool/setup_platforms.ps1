# Gera as pastas android/ e ios/ com o template do Flutter instalado e aplica
# as permissões BLE exigidas pelo app. Pode ser executado mais de uma vez.
#
#   powershell -ExecutionPolicy Bypass -File tool\setup_platforms.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter não encontrado no PATH. Instale o Flutter SDK (canal stable) primeiro.'
}

# `flutter create .` só cria arquivos ausentes; lib/, test/ e pubspec.yaml são mantidos.
flutter create --org br.com.sumo --project-name controle_sumo --platforms android,ios .

# ---------------- Android ----------------
$manifest = Join-Path $root 'android/app/src/main/AndroidManifest.xml'
$content = [IO.File]::ReadAllText($manifest)
if ($content -notmatch 'BLUETOOTH_SCAN') {
    $perms = @'

    <!-- BLE: Android 12+ -->
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <!-- BLE: Android 11 ou anterior -->
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
'@
    $rx = [regex]'<manifest[^>]*>'
    $content = $rx.Replace($content, { param($m) $m.Value + $perms }, 1)
    [IO.File]::WriteAllText($manifest, $content)
    Write-Host 'AndroidManifest.xml: permissões BLE adicionadas.'
} else {
    Write-Host 'AndroidManifest.xml: permissões BLE já presentes.'
}

# ---------------- iOS ----------------
# Apenas Bluetooth: o app não pede localização no iOS.
$plist = Join-Path $root 'ios/Runner/Info.plist'
$content = [IO.File]::ReadAllText($plist)
if ($content -notmatch 'NSBluetoothAlwaysUsageDescription') {
    $keys = @'
	<key>NSBluetoothAlwaysUsageDescription</key>
	<string>O Bluetooth é usado para controlar o robô de sumô e receber a telemetria.</string>
	<key>NSBluetoothPeripheralUsageDescription</key>
	<string>O Bluetooth é usado para controlar o robô de sumô e receber a telemetria.</string>
'@
    $idx = $content.LastIndexOf('</dict>')
    if ($idx -lt 0) { throw 'Info.plist inesperado: </dict> não encontrado.' }
    $content = $content.Insert($idx, $keys)
    [IO.File]::WriteAllText($plist, $content)
    Write-Host 'Info.plist: descrição de uso do Bluetooth adicionada.'
} else {
    Write-Host 'Info.plist: descrição de Bluetooth já presente.'
}

flutter pub get
Write-Host ''
Write-Host 'Pronto. Rode: flutter test   e depois   flutter run'
