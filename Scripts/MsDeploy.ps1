# Shared by the other scripts. Runs Web Deploy without going through cmd.exe, which would expand %NAME% in a value, and
# never prints the password.

$script:MsDeployPath = 'C:\Program Files (x86)\IIS\Microsoft Web Deploy V3\msdeploy.exe'

# msdeploy reads the quotes itself and has no way to escape one, so a value cannot contain either kind.
function Format-MsDeployValue([string]$name, [string]$value) {
    if ([string]::IsNullOrWhiteSpace($value)) { throw "$name is required." }
    if ($value -match '["''\r\n]') { throw "$name cannot contain a quote or a line break." }
    return '"' + $value + '"'
}

function Get-MsDeployDestination {
    # Web Deploy checks the server's certificate, and only https has one.
    if ("$env:WEB_DEPLOY_COMPUTER" -notmatch '^https://') { throw 'server-computer-name must start with https://.' }

    $site = Format-MsDeployValue 'website-name' $env:WEB_DEPLOY_SITE
    $computer = Format-MsDeployValue 'server-computer-name' ($env:WEB_DEPLOY_COMPUTER + '/MsDeploy.axd?site=' + $env:WEB_DEPLOY_SITE)
    $user = Format-MsDeployValue 'server-username' $env:WEB_DEPLOY_USERNAME
    $password = Format-MsDeployValue 'server-password' $env:WEB_DEPLOY_PASSWORD

    # Hides it in the log even when it did not come from a secret.
    Write-Host "::add-mask::$env:WEB_DEPLOY_PASSWORD"

    return [pscustomobject]@{
        SiteName   = $env:WEB_DEPLOY_SITE
        Site       = $site
        Connection = "computerName=$computer,userName=$user,password=$password,authType=`"Basic`""
    }
}

function Invoke-MsDeployProcess([string[]]$arguments, [switch]$captureOutput) {
    if (-not (Test-Path -LiteralPath $script:MsDeployPath)) { throw 'Web Deploy is not installed on this runner. Use a Windows runner.' }

    $start = [Diagnostics.ProcessStartInfo]::new($script:MsDeployPath, ($arguments -join ' '))
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = [bool]$captureOutput
    return [Diagnostics.Process]::Start($start)
}

# The command as it can be shown in the log, with the password replaced.
function Get-MsDeployCommandText([string[]]$arguments) {
    return 'msdeploy ' + (($arguments -join ' ') -replace 'password="[^"]*"', 'password="***"')
}

# Runs msdeploy with its output going straight to the log, times it, and returns its exit code.
function Invoke-MsDeploy([string[]]$arguments, [string]$label = 'Web Deploy') {
    if ($env:WEB_DEPLOY_VERBOSE -eq 'true') { $arguments += '-verbose' }

    Write-Host "--- $label"
    Write-Host (Get-MsDeployCommandText $arguments)

    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = Invoke-MsDeployProcess $arguments
    $process.WaitForExit()
    $timer.Stop()

    Write-Host ('--- {0}: exit code {1} after {2:N1} seconds' -f $label, $process.ExitCode, $timer.Elapsed.TotalSeconds)
    return $process.ExitCode
}

# Runs a command that only reads, such as -verb:dump, and returns what it printed.
function Get-MsDeployOutput([string[]]$arguments) {
    $process = Invoke-MsDeployProcess $arguments -captureOutput
    $output = $process.StandardOutput.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "msdeploy failed with exit code $($process.ExitCode): $(Get-MsDeployCommandText $arguments)" }
    return $output
}

# Runs msdeploy up to three times and returns whether it succeeded. A sync is safe to repeat: only what still differs is
# copied.
function Invoke-MsDeployWithRetry([string[]]$arguments, [string]$label) {
    $attempts = 3
    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        $exitCode = Invoke-MsDeploy $arguments "$label (attempt $attempt of $attempts)"
        if ($exitCode -eq 0) { return $true }
        if ($attempt -lt $attempts) { Start-Sleep -Seconds 10 }
    }
    return $false
}
