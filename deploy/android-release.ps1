# Windows personal distribution. Only the final signed APK is for sharing.
[CmdletBinding()]
param(
    [string]$Server = '',
    [switch]$CreateKey,
    [string]$JavaHome = 'D:\Android Studio\jbr',
    [string]$BuildTools = '36.0.0'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$sdk = Join-Path $env:LOCALAPPDATA "Android\Sdk\build-tools\$BuildTools"
$java = Join-Path $JavaHome 'bin\java.exe'
$keytool = Join-Path $JavaHome 'bin\keytool.exe'
$signer = Join-Path $sdk 'lib\apksigner.jar'
$aapt = Join-Path $sdk 'aapt.exe'
$align = Join-Path $sdk 'zipalign.exe'
$flutter = Join-Path $root '.tools\flutter\bin\flutter.bat'
$homeDir = Join-Path $HOME '.android\table-for-two-release'
$store = Join-Path $homeDir 'table-for-two.p12'
$secret = Join-Path $homeDir 'password.dpapi'
$pin = Join-Path $homeDir 'certificate.sha256'
$aliasName = 'table-for-two'
foreach ($file in @($java,$keytool,$signer,$aapt,$align,$flutter)) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) {throw "Missing tool: $file"}
}
if ($Server -and $Server -notmatch '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?$') {
    throw 'Use an HTTPS origin without credentials, path, query or fragment.'
}
$line = (Select-String -Path "$root\mobile\pubspec.yaml" -Pattern '^version: (\d+\.\d+\.\d+)\+(\d+)$').Matches
if ($line.Count -ne 1) { throw 'Expected one version: X.Y.Z+N in pubspec.yaml' }
$name = $line[0].Groups[1].Value
$number = $line[0].Groups[2].Value
$target = Join-Path $root ".local\android-release\$name+$number"
$apk = Join-Path $target "Table-for-Two-$name-$number.apk"
if (Test-Path -LiteralPath $apk) {throw 'Release exists. Increment build number before publishing a new APK.'}
if ($CreateKey) {
    if (Test-Path -LiteralPath $homeDir) {throw 'Existing signing directory. Never replace the release key.'}
    New-Item -ItemType Directory -Path $homeDir | Out-Null
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $homeDir '/inheritance:r' '/grant:r' ("*" + $sid + ':(OI)(CI)F') | Out-Null
    if ($LASTEXITCODE) { throw 'Cannot protect key directory.' }
    $bytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $env:TFT_RELEASE_SECRET = [Convert]::ToBase64String($bytes)
    try {
        ConvertTo-SecureString $env:TFT_RELEASE_SECRET -AsPlainText -Force |
            ConvertFrom-SecureString | Set-Content -Encoding ascii -LiteralPath $secret
        & $keytool -genkeypair -storetype PKCS12 -keystore $store -alias $aliasName -keyalg RSA -keysize 3072 -validity 12000 -dname 'CN=Table for Two' -storepass:env TFT_RELEASE_SECRET
        if ($LASTEXITCODE) {throw 'Key creation failed. Inspect signing directory before retrying.'}
    } finally { $env:TFT_RELEASE_SECRET = $null }
}
if (!(Test-Path -LiteralPath $store) -or !(Test-Path -LiteralPath $secret)) {
    throw 'Signing files missing. Restore original files. Only use -CreateKey for a first release.'
}
$env:JAVA_HOME = $JavaHome
$env:Path = "$JavaHome\bin;$env:Path"
$env:TFT_PAIR_TEST = '0'
Push-Location "$root\mobile"
try {
    & $flutter build apk --release --no-pub "--build-name=$name" "--build-number=$number" "--dart-define=TFT_APP_VERSION=$name+$number" "--dart-define=TFT_SERVER_URL=$Server"
    if ($LASTEXITCODE) { throw 'Release build failed.' }
} finally { Pop-Location }
function Write-SignedAndroidPackage($unsigned, $apk, $abi) {
    $info = & $aapt dump badging $unsigned
    if ($LASTEXITCODE -or !($info -match "^package: name='dev\.tablefortwo\.table_for_two' versionCode='$number' versionName='$([regex]::Escape($name))'") -or ($info -match 'application-debuggable')) {
        throw 'Unexpected application ID, version or debug mode.'
    }
    if ($abi -and !($info -contains "native-code: '$abi'")) { throw "Unexpected native libraries for $abi" }
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    $temp = Join-Path $target ("check-" + [guid]::NewGuid().ToString('N') + '.apk')
    $protected = ConvertTo-SecureString (Get-Content -LiteralPath $secret -Raw).Trim()
    ([Net.NetworkCredential]::new('signer',$protected)).Password | & $java -jar $signer sign --ks $store --ks-key-alias $aliasName --ks-pass stdin --v4-signing-enabled false --out $temp $unsigned
    if ($LASTEXITCODE) {throw 'Signing failed.'}
    $cert = & $java -jar $signer verify --verbose --print-certs $temp
    if ($LASTEXITCODE -or !($cert -match '^Verified using v2 scheme .*true$')) {throw 'Signature verification failed.'}
    $cert | Write-Output
    $digest = ($cert | Select-String '^Signer #1 certificate SHA-256 digest: ([a-fA-F0-9]{64})$').Matches[0].Groups[1].Value
    if (!$digest) {throw 'Missing signer fingerprint.'}
    if ((Test-Path -LiteralPath $pin) -and (Get-Content -LiteralPath $pin) -ne $digest) {throw 'Release signing certificate changed.'}
    & $align -c -P 16 4 $temp
    if ($LASTEXITCODE) {throw 'APK alignment check failed.'}
    Set-Content -LiteralPath $pin -Value $digest -Encoding ascii
    Move-Item -LiteralPath $temp -Destination $apk
    $hash = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLower()
    Set-Content -LiteralPath "$apk.sha256" -Value "$hash  $([IO.Path]::GetFileName($apk))" -Encoding ascii
    Write-Output "Signed APK: $apk"
    Write-Output "SHA256 $hash"

}
$output = Join-Path $root 'mobile/build/app/outputs/flutter-apk'
Write-SignedAndroidPackage "$output/app-release.apk" $apk ''
Push-Location "$root/mobile"
try {
    & $flutter build apk --release --split-per-abi --no-pub "--build-name=$name" "--build-number=$number" "--dart-define=TFT_APP_VERSION=$name+$number" "--dart-define=TFT_SERVER_URL=$Server"
    if ($LASTEXITCODE) { throw 'ABI build failed.' }
} finally {
    Pop-Location
}
foreach ($abi in 'arm64-v8a','armeabi-v7a','x86_64') {
    Write-SignedAndroidPackage "$output/app-$abi-release.apk" "$target/$abi.apk" $abi
}
