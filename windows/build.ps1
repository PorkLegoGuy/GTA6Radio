$ErrorActionPreference = 'Stop'
$winRoot   = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $winRoot
$sharedRes = Join-Path $repoRoot 'GTA6Radio\Resources'
$vendor    = Join-Path $winRoot 'vendor\webview2'
$app       = Join-Path $winRoot 'app'
$dist      = Join-Path $winRoot 'dist'
$csc       = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'

if (!(Test-Path $csc)) {
    throw "Windows .NET Framework 4.8 csc.exe not found at $csc"
}

Write-Host '[1/5] Preparing WebView2 NuGet binaries...'
$wv2CoreDll = Join-Path $vendor 'extracted\lib\net462\Microsoft.Web.WebView2.Core.dll'
if (!(Test-Path $wv2CoreDll)) {
    New-Item -ItemType Directory -Force -Path $vendor | Out-Null
    $nupkg = Join-Path $vendor 'webview2.zip'
    Invoke-WebRequest -Uri 'https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/1.0.2903.40' -OutFile $nupkg -UseBasicParsing
    Expand-Archive -Path $nupkg -DestinationPath (Join-Path $vendor 'extracted') -Force
    Remove-Item -Force $nupkg
}

Write-Host '[2/5] Syncing shared GTA VI logos, catalog data, UI, dual-arch WebView2 loaders, and icon...'
New-Item -ItemType Directory -Force -Path "$app\assets\StationLogos", "$app\runtimes\win-x64\native", "$app\runtimes\win-arm64\native", $dist | Out-Null
Copy-Item "$vendor\extracted\lib\net462\Microsoft.Web.WebView2.Core.dll" $app -Force
Copy-Item "$vendor\extracted\lib\net462\Microsoft.Web.WebView2.WinForms.dll" $app -Force
Copy-Item "$vendor\extracted\runtimes\win-x64\native\WebView2Loader.dll" "$app\runtimes\win-x64\native\WebView2Loader.dll" -Force
Copy-Item "$vendor\extracted\runtimes\win-arm64\native\WebView2Loader.dll" "$app\runtimes\win-arm64\native\WebView2Loader.dll" -Force
# Remove legacy single-arch flat WebView2Loader.dll so ARM64 never loads an x64 binary
if (Test-Path "$app\WebView2Loader.dll") { Remove-Item -Force "$app\WebView2Loader.dll" }

Copy-Item "$sharedRes\StationLogos\*.png" "$app\assets\StationLogos\" -Force
Copy-Item "$sharedRes\gtavi_data.json" "$app\assets\gtavi_data.json" -Force
Copy-Item "$sharedRes\Assets.xcassets\AppIcon.appiconset\AppIcon.png" "$app\assets\AppIcon.png" -Force

if (Test-Path "$app\ui") { Remove-Item -Recurse -Force "$app\ui" }
Copy-Item -Recurse -Force "$winRoot\src\ui" "$app\ui"

# Generate multi-resolution Windows .ico from shared AppIcon.png
Add-Type -AssemblyName System.Drawing
$icoPath = "$app\assets\ViceRadio.ico"
$srcImg = [System.Drawing.Image]::FromFile("$app\assets\AppIcon.png")
$sizes = @(16, 32, 48, 64, 128, 256)
$pngBuffers = @()
foreach ($sz in $sizes) {
    $bmp = New-Object System.Drawing.Bitmap($sz, $sz, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.DrawImage($srcImg, 0, 0, $sz, $sz)
    $g.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $pngBuffers += ,($ms.ToArray())
    $ms.Dispose()
    $bmp.Dispose()
}
$srcImg.Dispose()

$fs = [System.IO.File]::Create($icoPath)
$bw = New-Object System.IO.BinaryWriter($fs)
$bw.Write([uint16]0)
$bw.Write([uint16]1)
$bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $sz = $sizes[$i]
    $buf = $pngBuffers[$i]
    $bw.Write([byte]($(if ($sz -eq 256) { 0 } else { $sz })))
    $bw.Write([byte]($(if ($sz -eq 256) { 0 } else { $sz })))
    $bw.Write([byte]0)
    $bw.Write([byte]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]32)
    $bw.Write([uint32]$buf.Length)
    $bw.Write([uint32]$offset)
    $offset += $buf.Length
}
foreach ($buf in $pngBuffers) { $bw.Write($buf) }
$bw.Close()
$fs.Close()

Write-Host '[3/5] Compiling ViceRadio.exe (Universal AnyCPU: Native x64 + Native ARM64)...'
& $csc /nologo /target:winexe /platform:anycpu /optimize+ `
  /win32icon:"$icoPath" `
  /win32manifest:"$winRoot\src\app.manifest" `
  /out:"$app\ViceRadio.exe" `
  /r:"$app\Microsoft.Web.WebView2.Core.dll" `
  /r:"$app\Microsoft.Web.WebView2.WinForms.dll" `
  /r:System.Windows.Forms.dll `
  /r:System.Drawing.dll `
  /r:System.Web.Extensions.dll `
  "$winRoot\src\host\AppConfig.cs" `
  "$winRoot\src\host\AudioDurationProber.cs" `
  "$winRoot\src\host\OggPackScanner.cs" `
  "$winRoot\src\host\LocalMediaServer.cs" `
  "$winRoot\src\host\NativeShell.cs" `
  "$winRoot\src\host\SettingsForm.cs" `
  "$winRoot\src\host\OverlayForm.cs" `
  "$winRoot\src\host\Program.cs"

if ($LASTEXITCODE -ne 0) { throw "ViceRadio.exe compilation failed!" }

Write-Host '[4/5] Packing payload.zip...'
$payloadZip = Join-Path $dist 'payload.zip'
if (Test-Path $payloadZip) { Remove-Item -Force $payloadZip }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($app, $payloadZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)

Write-Host '[5/5] Building universal x64+ARM64 installer ViceRadio-Setup.exe...'
$setupExe = Join-Path $dist 'ViceRadio-Setup.exe'
& $csc /nologo /target:winexe /platform:anycpu /optimize+ `
  /win32icon:"$icoPath" `
  /win32manifest:"$winRoot\src\app.manifest" `
  /resource:"$payloadZip,payload.zip" `
  /resource:"$icoPath,ViceRadio.ico" `
  /resource:"$app\assets\AppIcon.png,AppIcon.png" `
  /out:"$setupExe" `
  /r:System.Windows.Forms.dll `
  /r:System.Drawing.dll `
  /r:System.IO.Compression.dll `
  /r:System.IO.Compression.FileSystem.dll `
  "$winRoot\src\installer\SetupProgram.cs"

if ($LASTEXITCODE -ne 0) { throw "ViceRadio-Setup.exe compilation failed!" }
Remove-Item -Force $payloadZip

$info = Get-Item $setupExe
Write-Host ("SUCCESS! Built Universal x64+ARM64 {0} ({1:N2} MB)" -f $info.FullName, ($info.Length / 1MB))
