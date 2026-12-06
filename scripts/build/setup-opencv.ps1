param(
    [string[]]$Abis = @('arm64-v8a', 'x86_64')
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$cache = Join-Path $root '.tool-cache/opencv-4.10.0'
$srcDir = Join-Path $cache 'opencv-4.10.0'
$version = '4.10.0'
$sha256 = 'B2171AF5BE6B26F7A06B1229948BBB2BDAA74FCF5CD097E0AF6378FCE50A6EB9'
$url = "https://github.com/opencv/opencv/archive/refs/tags/$version.tar.gz"

New-Item -ItemType Directory -Force $cache | Out-Null

if (-not (Test-Path -LiteralPath (Join-Path $srcDir 'CMakeLists.txt'))) {
    $archive = Join-Path $cache "opencv-$version.tar.gz"
    if (-not (Test-Path -LiteralPath $archive)) {
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            & curl.exe -fSL --connect-timeout 20 --max-time 240 -o $archive $url
            if ($LASTEXITCODE -ne 0) { throw "Could not download OpenCV $version." }
        } else {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $url -OutFile $archive -TimeoutSec 240
        }
    }
    $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    if ($actual -ne $sha256) {
        Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
        throw "OpenCV $version SHA-256 mismatch: expected $sha256, got $actual."
    }
    tar -xf $archive -C $cache
    if ($LASTEXITCODE -ne 0) { throw "Could not extract OpenCV $version." }
    Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
}

$sdkRoot = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } elseif ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$ndkDir = Join-Path $sdkRoot 'ndk/28.2.13676358'
if (-not (Test-Path -LiteralPath $ndkDir)) {
    throw "Android NDK 28.2.13676358 not found at $ndkDir"
}
$toolchain = Join-Path $ndkDir 'build/cmake/android.toolchain.cmake'
$cmakeBin = Join-Path $sdkRoot 'cmake/3.22.1/bin'
$cmakeExe = Join-Path $cmakeBin 'cmake.exe'
$ninjaExe = Join-Path $cmakeBin 'ninja.exe'
if (-not (Test-Path -LiteralPath $cmakeExe)) { throw "CMake 3.22.1 not found at $cmakeExe" }
if (-not (Test-Path -LiteralPath $ninjaExe)) { throw "Ninja not found at $ninjaExe" }

foreach ($abi in $Abis) {
    $installDir = Join-Path $cache "install/$abi"
    $marker = Join-Path $installDir 'sdk/native/jni/OpenCVConfig.cmake'
    if (Test-Path -LiteralPath $marker) {
        Write-Output "OpenCV ($abi) already built: $installDir"
        continue
    }
    $buildDir = Join-Path $cache "build-$abi"
    Remove-Item -LiteralPath $buildDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $buildDir | Out-Null

    & $cmakeExe `
        -G Ninja `
        "-DCMAKE_MAKE_PROGRAM=$ninjaExe" `
        "-DCMAKE_TOOLCHAIN_FILE=$toolchain" `
        "-DANDROID_ABI=$abi" `
        -DANDROID_PLATFORM=android-24 `
        -DANDROID_STL=c++_shared `
        -DCMAKE_BUILD_TYPE=Release `
        "-DCMAKE_INSTALL_PREFIX=$installDir" `
        -DBUILD_SHARED_LIBS=OFF `
        "-DBUILD_LIST=core,imgproc,photo,imgcodecs" `
        -DBUILD_TESTS=OFF `
        -DBUILD_PERF_TESTS=OFF `
        -DBUILD_EXAMPLES=OFF `
        -DBUILD_DOCS=OFF `
        -DBUILD_JAVA=OFF `
        -DBUILD_opencv_apps=OFF `
        -DBUILD_opencv_python2=OFF `
        -DBUILD_opencv_python3=OFF `
        -DBUILD_ANDROID_PROJECTS=OFF `
        -DBUILD_ANDROID_EXAMPLES=OFF `
        -DBUILD_ZLIB=ON `
        -DBUILD_JPEG=ON `
        -DBUILD_PNG=ON `
        -DWITH_PROTOBUF=OFF `
        -DWITH_TIFF=OFF `
        -DWITH_WEBP=OFF `
        -DWITH_OPENJPEG=OFF `
        -DWITH_JASPER=OFF `
        -DWITH_OPENEXR=OFF `
        -DWITH_ADE=OFF `
        -DWITH_ITT=OFF `
        -DWITH_CAROTENE=OFF `
        -DWITH_KLEIDICV=OFF `
        -DWITH_OPENCL=OFF `
        -DWITH_IPP=OFF `
        -DWITH_VULKAN=OFF `
        -DWITH_CUDA=OFF `
        -DWITH_TBB=OFF `
        -DWITH_OPENMP=OFF `
        -DWITH_PTHREADS_PF=OFF `
        -DCMAKE_C_FLAGS_RELEASE="-O2 -ffunction-sections -fdata-sections -DNDEBUG" `
        -DCMAKE_CXX_FLAGS_RELEASE="-O2 -ffunction-sections -fdata-sections -DNDEBUG" `
        -S $srcDir `
        -B $buildDir
    if ($LASTEXITCODE -ne 0) { throw "CMake configure failed for OpenCV ($abi)." }

    & $cmakeExe --build $buildDir --target install --parallel
    if ($LASTEXITCODE -ne 0) { throw "CMake build/install failed for OpenCV ($abi)." }

    Remove-Item -LiteralPath $buildDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output "Built minimal OpenCV ($abi): $installDir"
}
