$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$target = Join-Path $root '.tool-cache/vulkan-hpp-1.3.275'
$includeVulkan = Join-Path $target 'include/vulkan'
$header = Join-Path $includeVulkan 'vulkan.hpp'
$version = 'v1.3.275'
$sha256 = 'F5E67D90979296664A733E14EFDEDAE2198DC11F888F7569B84BF71775D79909'
$url = "https://github.com/KhronosGroup/Vulkan-Hpp/archive/refs/tags/$version.tar.gz"

if (Test-Path -LiteralPath $header) {
    Write-Output $includeVulkan
    exit 0
}

$archive = Join-Path $target "Vulkan-Hpp-$version.tar.gz"
New-Item -ItemType Directory -Force $target | Out-Null
Invoke-WebRequest -Uri $url -OutFile $archive -TimeoutSec 60
$actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($actual -ne $sha256) {
    Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
    throw "Vulkan-Hpp $version SHA-256 mismatch: expected $sha256, got $actual."
}

tar -xf $archive -C $target 'Vulkan-Hpp-1.3.275/vulkan'
if ($LASTEXITCODE -ne 0) {
    throw "Could not extract Vulkan-Hpp $version headers."
}
New-Item -ItemType Directory -Force $includeVulkan | Out-Null
Copy-Item (Join-Path $target 'Vulkan-Hpp-1.3.275/vulkan/*') $includeVulkan -Force
Remove-Item (Join-Path $target 'Vulkan-Hpp-1.3.275'), $archive -Recurse -Force
$includeVulkan
