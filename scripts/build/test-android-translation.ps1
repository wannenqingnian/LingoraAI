param(
    [Parameter(Mandatory)] [string] $AdbPath,
    [Parameter(Mandatory)] [string] $Serial,
    [Parameter(Mandatory)] [string] $NativeBuild,
    [Parameter(Mandatory)] [string] $ModelPath
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$registry = Get-Content -Raw -Encoding UTF8 -LiteralPath (
    Join-Path $root 'apps/translator_app/assets/hy_mt3.json'
) | ConvertFrom-Json

if ((Get-FileHash -LiteralPath $ModelPath).Hash -ne $registry.sha256) {
    throw 'The model must match the bundled SHA-256.'
}

function Invoke-Adb {
    & $AdbPath -s $Serial @args
    if ($LASTEXITCODE -ne 0) { throw "adb exited with code $LASTEXITCODE." }
}

$remote = '/data/local/tmp/lingora-mt3-smoke'
$cases = @(
    @{ Name = 'en-zh'; Target = 'zh'; Text = 'Hello, the weather is nice today.'; Expected = '天气|天氣' },
    @{ Name = 'zh-en'; Target = 'en'; Text = '请问最近的地铁站在哪里？'; Expected = 'subway|metro|underground' }
)
$temporary = [IO.Directory]::CreateTempSubdirectory('lingora-smoke-')
try {
    Invoke-Adb shell mkdir -p $remote
    foreach ($file in @('lingora_smoke', 'liblingora_ai.so')) {
        Invoke-Adb push --sync (Join-Path $NativeBuild $file) "$remote/$file"
    }
    Invoke-Adb push --sync $ModelPath "$remote/model.gguf"
    Invoke-Adb shell chmod 755 "$remote/lingora_smoke"
    foreach ($case in $cases) {
        $prompt = $registry.template.Replace('{target}', $registry.languages.($case.Target))
        $prompt = $registry.chat.prefix + $prompt.Replace('{text}', $case.Text) + $registry.chat.suffix
        $local = Join-Path $temporary.FullName "$($case.Name).txt"
        [IO.File]::WriteAllText($local, $prompt)
        Invoke-Adb push $local "$remote/$($case.Name).txt"
    }

    $prior = (Invoke-Adb shell cmd connectivity airplane-mode).Trim()
    if ($prior -notin @('enabled', 'disabled')) { throw "Unexpected airplane mode status: $prior" }
    try {
        Invoke-Adb shell cmd connectivity airplane-mode enable
        if ((Invoke-Adb shell cmd connectivity airplane-mode).Trim() -ne 'enabled') {
            throw 'Airplane mode did not activate.'
        }
        $files = ($cases | ForEach-Object { "$($_.Name).txt" }) -join ' '
        $results = @(Invoke-Adb shell "cd $remote && LD_LIBRARY_PATH=. ./lingora_smoke model.gguf $files 2>engine.log")
        if ($results.Count -ne $cases.Count) {
            throw "Expected $($cases.Count) translations from one session, received $($results.Count)."
        }
        for ($index = 0; $index -lt $cases.Count; $index++) {
            $case = $cases[$index]
            if ($results[$index] -notmatch $case.Expected) {
                throw "Unexpected $($case.Name) result: $($results[$index])"
            }
            Write-Output "$($case.Name) => $($results[$index])"
        }
    } catch {
        & $AdbPath -s $Serial shell tail -n 40 "$remote/engine.log"
        throw
    } finally {
        if ($prior -eq 'disabled') { Invoke-Adb shell cmd connectivity airplane-mode disable }
    }
} finally {
    foreach ($case in $cases) {
        $local = Join-Path $temporary.FullName "$($case.Name).txt"
        if (Test-Path -LiteralPath $local) { Remove-Item -LiteralPath $local }
    }
    $temporary.Delete()
}
