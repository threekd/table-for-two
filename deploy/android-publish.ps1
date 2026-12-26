# Upload only the verified release APK and public metadata. No signing secrets.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Remote,
    [string]$Identity,
    [string[]]$Notes,
    [int]$Withdraw,
    [string]$JavaHome = 'D:\Android Studio\jbr',
    [string]$BuildTools = '36.0.0',
    [switch]$LocalOnly
)
$ErrorActionPreference='Stop'
if ($Remote -notmatch '^[a-zA-Z0-9_]+@[a-zA-Z0-9.-]+$') { throw 'Expected user@host' }
$root=Split-Path -Parent $PSScriptRoot
$base='/opt/table-for-two'
$options=@('-o','BatchMode=yes','-o','StrictHostKeyChecking=yes')
if ($Identity) { $options+=@('-i',$Identity) }
$stage=Join-Path $root ('.local/channel-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
Copy-Item -LiteralPath "$PSScriptRoot/android_channel.py" -Destination $stage
$files=@("$stage/android_channel.py")
if ($Withdraw -gt 0) {
    $action="--withdraw $Withdraw"
} else {
    if (!$Notes -or $Notes.Count -gt 20) {throw 'Provide release notes'}
    $line=(Select-String -Path "$root/mobile/pubspec.yaml" -Pattern '^version: (\d+\.\d+\.\d+)\+(\d+)$').Matches
    if ($line.Count -ne 1) {throw 'Invalid version'}
    $name=$line[0].Groups[1].Value
    $code=[int]$line[0].Groups[2].Value
    $apk="$root/.local/android-release/$name+$code/Table-for-Two-$name-$code.apk"
    $tools="$env:LOCALAPPDATA/Android/Sdk/build-tools/$BuildTools"
    $apks = Split-Path -Parent $apk
    $variants = @{}
    foreach ($abi in 'app','arm64-v8a','armeabi-v7a','x86_64') {
        $src = if ($abi -eq 'app') { $apk } else { "$apks/$abi.apk" }
        Copy-Item -LiteralPath $src -Destination "$stage/$abi.apk"
        $apk="$stage/$abi.apk"
        $info=& "$tools/aapt.exe" dump badging $apk
        if ($LASTEXITCODE -or !($info -match "^package: name='dev\.tablefortwo\.table_for_two' versionCode='$code' versionName='$([regex]::Escape($name))'") -or ($info -match 'application-debuggable')) {throw 'Unexpected package or version'}
        $cert=& "$JavaHome/bin/java.exe" -jar "$tools/lib/apksigner.jar" verify --verbose --print-certs $apk
        $pin=(Get-Content -LiteralPath "$HOME/.android/table-for-two-release/certificate.sha256" -Raw).Trim()
        if ($LASTEXITCODE -or $pin -notmatch '^[0-9a-f]{64}$' -or !($cert -contains "Signer #1 certificate SHA-256 digest: $pin") -or !($cert -match '^Verified using v2 scheme .*true$')) {throw 'Signature mismatch'}
        if ($abi -ne 'app') {
            if (!($info -contains "native-code: '$abi'")) {throw "Wrong ABI: $abi"}
            $variants[$abi]=(Get-FileHash $apk).Hash.ToLower()
        }
        $files+=@($apk)
    }
    @{version_code=$code;version_name=$name;sha256=(Get-FileHash "$stage/app.apk").Hash.ToLower();release_notes=@($Notes);variants=$variants} | ConvertTo-Json | Set-Content -Encoding utf8 "$stage/release.json"
    $files+=@("$stage/release.json")
    $action='--publish .'
}
if ($LocalOnly) {Write-Output $stage;return}
$dest="$base/"+(Split-Path -Leaf $stage)
& ssh @options $Remote "cd $base && test -f state.json && mkdir -m 700 $dest"
if ($LASTEXITCODE) {throw 'Cannot create staging directory'}
& scp @options @files "${Remote}:$dest/"
if ($LASTEXITCODE) {throw 'Upload failed, current version unchanged'}
$digest=(Get-FileHash "$stage/android_channel.py").Hash.ToLower()
& ssh @options $Remote "cd $dest && echo '$digest  android_channel.py' | sha256sum -c - && python3 android_channel.py $action"
if ($LASTEXITCODE) {throw 'Check remote channel state before retrying'}
if (!$Withdraw) {
    & ssh @options $Remote "cd $dest && unlink app.apk"
    if ($LASTEXITCODE) {Write-Warning 'Published. Staged APK still exists.'}
}
