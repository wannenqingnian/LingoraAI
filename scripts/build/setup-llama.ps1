$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$target = Join-Path $root 'third_party/llama.cpp'
$revision = '171527522610996f5f0acf12334e185156ca8f44'
if (-not (Test-Path -LiteralPath $target)) {
    git clone --depth 1 --branch v1.1.0 https://github.com/ggml-org/llama.cpp.git $target
    if ($LASTEXITCODE -ne 0) { throw 'Could not fetch the pinned llama.cpp release.' }
}
$actual = git -C $target rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $actual -ne $revision) {
    throw "Expected llama.cpp commit $revision at $target."
}
$actual

