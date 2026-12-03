$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$out  = Join-Path $root 'build_out'

# ---- locate JDK ----
$javaHome = $env:JAVA_HOME
if (-not $javaHome -or -not (Test-Path (Join-Path $javaHome 'bin\javac.exe'))) {
    $candidates = @(
        'D:\Program Files\Android\Android Studio\jbr',
        'C:\Program Files\Android\Android Studio\jbr',
        "$env:LOCALAPPDATA\Programs\Android Studio\jbr"
    )
    foreach ($c in $candidates) { if (Test-Path (Join-Path $c 'bin\javac.exe')) { $javaHome = $c; break } }
}
if (-not $javaHome) {
    $javac = Get-Command javac.exe -ErrorAction SilentlyContinue
    if ($javac) { $javaHome = Split-Path (Split-Path $javac.Source -Parent) -Parent }
}
if (-not $javaHome) { throw 'JDK not found. Set JAVA_HOME.' }
$JAVA = Join-Path $javaHome 'bin'

# ---- locate Android SDK ----
$sdk = $env:ANDROID_HOME
if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
if (-not $sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
if (-not (Test-Path $sdk)) { throw "Android SDK not found: $sdk" }

$btRoot = Join-Path $sdk 'build-tools'
$bt = Get-ChildItem $btRoot -Directory | Sort-Object { [int](($_.Name -split '\.')[0]) } -Descending | Select-Object -First 1
if (-not $bt) { throw 'Android SDK Build-Tools not found.' }
$BT = $bt.FullName

$platRoot = Join-Path $sdk 'platforms'
$aj = Join-Path $platRoot 'android-30\android.jar'
if (-not (Test-Path $aj)) {
    $p = Get-ChildItem $platRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
    $aj = Join-Path $p.FullName 'android.jar'
}
if (-not (Test-Path $aj)) { throw 'android.jar not found.' }

$env:JAVA_HOME = $javaHome
$env:PATH = "$JAVA;$BT;$env:PATH"

# ---- build ----
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force -Path "$out\stubs", "$out\obj", "$out\dex" | Out-Null

Write-Host '== javac stubs'
$stubFiles = (Get-ChildItem (Join-Path $root 'stubs') -Recurse -Filter *.java).FullName
& "$JAVA\javac.exe" --release 11 -d "$out\stubs" $stubFiles
if ($LASTEXITCODE -ne 0) { throw 'javac stubs failed' }

Write-Host '== javac hook'
$hookFiles = (Get-ChildItem (Join-Path $root 'app\src\main\java') -Recurse -Filter *.java).FullName
& "$JAVA\javac.exe" --release 11 -cp "$out\stubs" -d "$out\obj" $hookFiles
if ($LASTEXITCODE -ne 0) { throw 'javac hook failed' }

Write-Host '== d8'
$classes = (Get-ChildItem "$out\obj" -Recurse -Filter *.class).FullName
& "$BT\d8.bat" --release --min-api 30 --lib $aj --classpath "$out\stubs" --output "$out\dex" $classes
if ($LASTEXITCODE -ne 0) { throw 'd8 failed' }

Write-Host '== aapt2 link'
& "$BT\aapt2.exe" link -o "$out\base.apk" -I $aj --manifest (Join-Path $root 'app\src\main\AndroidManifest.xml') -A (Join-Path $root 'app\src\main\assets') --min-sdk-version 30 --target-sdk-version 30
if ($LASTEXITCODE -ne 0) { throw 'aapt2 failed' }

Write-Host '== add classes.dex'
$py = $env:PYTHON
if (-not $py) { $py = (Get-Command python -ErrorAction SilentlyContinue).Source }
if (-not $py) { $py = (Get-Command python3 -ErrorAction SilentlyContinue).Source }
if (-not $py) { throw 'python not found (needed to add classes.dex into the APK zip).' }
& $py -c "import zipfile,shutil,sys; shutil.copy(sys.argv[1],sys.argv[2]); z=zipfile.ZipFile(sys.argv[2],'a',zipfile.ZIP_DEFLATED); z.write(sys.argv[3],'classes.dex'); z.close()" "$out\base.apk" "$out\unsigned.apk" "$out\dex\classes.dex"

Write-Host '== zipalign'
& "$BT\zipalign.exe" -f 4 "$out\unsigned.apk" "$out\aligned.apk"
if ($LASTEXITCODE -ne 0) { throw 'zipalign failed' }

Write-Host '== keystore'
$ksDir = Join-Path $root 'keystore'
New-Item -ItemType Directory -Force -Path $ksDir | Out-Null
$ks = Join-Path $ksDir 'debug.keystore'
if (-not (Test-Path $ks)) {
    $ErrorActionPreference = 'SilentlyContinue'
    & "$JAVA\keytool.exe" -genkeypair -keystore $ks -alias debug -keyalg RSA -keysize 2048 -validity 10000 `
        -storepass android -keypass android -dname "CN=Fuxi,OU=Dev,O=XTC,L=CN,ST=CN,C=CN" 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
}
if (-not (Test-Path $ks)) { throw 'keytool failed' }

Write-Host '== apksigner'
$ErrorActionPreference = 'SilentlyContinue'
& "$BT\apksigner.bat" sign --ks $ks --ks-pass pass:android --key-pass pass:android --out "$out\XTCSleepFix.apk" "$out\aligned.apk" 2>&1 | Out-Null
$rc = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($rc -ne 0 -or -not (Test-Path "$out\XTCSleepFix.apk")) { throw "apksigner failed rc=$rc" }

New-Item -ItemType Directory -Force -Path (Join-Path $root 'dist') | Out-Null
Copy-Item "$out\XTCSleepFix.apk" (Join-Path $root 'dist\XTCSleepFix.apk') -Force

Write-Host ''
Write-Host "built: $out\XTCSleepFix.apk"
Write-Host "copy : $(Join-Path $root 'dist\XTCSleepFix.apk')"
