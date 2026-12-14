$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'MsDeploy.ps1')
. (Join-Path $PSScriptRoot 'DeploymentFiles.ps1')
. (Join-Path $PSScriptRoot 'PackageBatches.ps1')

$files = Get-DeploymentFiles
$options = Get-DeploymentOption
$destination = Get-MsDeployDestination

$sync = @(
    '-verb:sync'
    "-source:package=$(Format-MsDeployValue 'source-fileName' $files.Package)"
    "-dest:auto,$($destination.Connection),includeAcls=`"False`""
    "-setParam:'IIS Web Application Name'=$($destination.Site)"
    '-enableRule:DoNotDeleteRule'
)
if ($files.Parameters) { $sync += "-setParamFile:$(Format-MsDeployValue 'source-paramFile' $files.Parameters)" }

$incomplete = 'Deployment incomplete, so the site has been left offline to avoid running a mix of old and new files. Re-run the deployment.'

# One sync, as before: the AppOffline rule takes the site offline only while it runs.
if ($options.BatchSizeMb -eq 0 -and $options.StopAppPool) {
    if (Invoke-MsDeployWithRetry ($sync + '-enableRule:AppOffline') 'Deploy') { return }
    throw $incomplete
}

# Otherwise the site is taken offline once, with app_offline.htm, for every sync, and put back online at the end.
# ASP.NET unloads the site as soon as the file appears, without the server waiting for it, as stopping the pool does.
$offlinePath = Format-MsDeployValue 'website-name' "$($destination.SiteName)/app_offline.htm"
$offlineFile = Join-Path ([IO.Path]::GetTempPath()) 'app_offline.htm'
Set-Content -LiteralPath $offlineFile -Encoding utf8 -Value '<!DOCTYPE html><html><head><title>Updating</title></head><body><p>This site is being updated. Please try again in a minute.</p></body></html>'

$offline = @(
    '-verb:sync'
    "-source:contentPath=$(Format-MsDeployValue 'app_offline.htm' $offlineFile)"
    "-dest:contentPath=$offlinePath,$($destination.Connection)"
)
if (-not (Invoke-MsDeployWithRetry $offline 'Take the site offline')) { throw 'The site could not be taken offline, so nothing was deployed.' }

if ($options.BatchSizeMb -gt 0) {
    $plan = Get-PackageBatchPlan $files.Package $options.BatchSizeMb
    $count = $plan.Batches.Count
    Write-Host ('Deploying {0:N1} MB in {1} batches of up to {2} MB, then a final sync.' -f ($plan.TotalSize / 1MB), $count, $options.BatchSizeMb)

    for ($index = 0; $index -lt $count; $index++) {
        $batch = $plan.Batches[$index]
        $label = 'Batch {0} of {1}, {2:N1} MB: {3}' -f ($index + 1), $count, ($batch.Size / 1MB), (($batch.Items | ForEach-Object Path) -join ', ')
        if (-not (Invoke-MsDeployWithRetry ($sync + (Get-BatchSkipArgument $plan.RootPath $batch)) $label)) { throw $incomplete }
    }
}

# Skips nothing: deploys the files in the root last, and anything the batches missed.
if (-not (Invoke-MsDeployWithRetry $sync 'Final sync')) { throw $incomplete }

$online = @(
    '-verb:delete'
    "-dest:contentPath=$offlinePath,$($destination.Connection)"
)
if (-not (Invoke-MsDeployWithRetry $online 'Put the site back online')) {
    throw 'Deployed, but app_offline.htm could not be removed, so the site is still offline. Delete app_offline.htm from the site, or re-run the deployment.'
}
