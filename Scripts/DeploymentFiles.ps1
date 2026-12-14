# Finds the files to deploy, and fails if one is missing.
function Get-DeploymentFiles {
    $folder = Join-Path (Get-Location) $env:WEB_DEPLOY_SOURCE

    $package = Join-Path $folder $env:WEB_DEPLOY_PACKAGE
    if (-not (Test-Path -LiteralPath $package -PathType Leaf)) { throw "The package was not found: $package" }

    # The default is a pair of quotes, meaning none.
    $name = "$env:WEB_DEPLOY_PARAMETERS".Trim('"', ' ')
    $parameters = $null
    if ($name) {
        $parameters = Join-Path $folder $name
        if (-not (Test-Path -LiteralPath $parameters -PathType Leaf)) { throw "The parameters file was not found: $parameters" }
    }

    return [pscustomobject]@{ Package = $package; Parameters = $parameters }
}

# Reads the inputs that choose how to deploy, and fails on a value that is not allowed.
function Get-DeploymentOption {
    $stopAppPool = "$env:WEB_DEPLOY_STOP_APP_POOL".Trim()
    if (-not $stopAppPool) { $stopAppPool = 'true' }
    if ($stopAppPool -notin 'true', 'false') { throw "stop-app-pool must be true or false, not '$stopAppPool'." }

    $batchText = "$env:WEB_DEPLOY_BATCH_SIZE_MB".Trim()
    if (-not $batchText) { $batchText = '0' }
    $batchSizeMb = 0
    if (-not [int]::TryParse($batchText, [ref]$batchSizeMb) -or $batchSizeMb -lt 0) {
        throw "batch-size-mb must be a whole number of megabytes, 0 or more, not '$batchText'."
    }

    return [pscustomobject]@{ StopAppPool = ($stopAppPool -eq 'true'); BatchSizeMb = $batchSizeMb }
}
