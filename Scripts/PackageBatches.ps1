# Splits a Web Deploy package into batches, so that no single request to the server runs for long. A request that runs
# too long can be cut off by a proxy in front of the server, such as Cloudflare.
#
# A batch is a list of folders and files, relative to the site's root. Each is deployed by a sync that skips every
# file outside the batch. Files directly in the root, such as web.config, are in no batch: the final sync, which skips
# nothing, deploys them last, after everything they depend on.

# Reads the package's content as a tree of folders and files with their sizes.
function Get-PackageTree([string]$package) {
    [xml]$dump = Get-MsDeployOutput @('-verb:dump', "-source:package=$(Format-MsDeployValue 'source-fileName' $package)", '-xml')

    $content = $dump.SelectSingleNode('//contentPath')
    $root = $dump.SelectSingleNode('//contentPath/dirPath')
    if (-not $content -or -not $root) { throw 'batch-size-mb needs a package of a website folder (iisApp or contentPath), and this package has none.' }

    return [pscustomobject]@{
        RootPath = $content.GetAttribute('path')
        Root     = ConvertTo-PackageNode $root ''
    }
}

function ConvertTo-PackageNode([Xml.XmlElement]$element, [string]$path) {
    $children = [Collections.Generic.List[object]]::new()
    $size = [long]0
    foreach ($child in $element.ChildNodes) {
        if ($child -isnot [Xml.XmlElement]) { continue }
        $childPath = if ($path) { "$path\$($child.GetAttribute('path'))" } else { $child.GetAttribute('path') }
        if ($child.Name -eq 'dirPath') {
            $node = ConvertTo-PackageNode $child $childPath
        }
        elseif ($child.Name -eq 'filePath') {
            $node = [pscustomobject]@{ Path = $childPath; Size = [long]$child.GetAttribute('size'); IsFolder = $false; Children = $null }
        }
        else { continue }
        $children.Add($node)
        $size += $node.Size
    }
    return [pscustomobject]@{ Path = $path; Size = $size; IsFolder = $true; Children = $children }
}

# A folder that fits in a batch stays whole; a larger one is split into its folders and files.
function Split-PackageNode($node, [long]$limit) {
    if (-not $node.IsFolder -or $node.Size -le $limit) { return , $node }
    foreach ($child in $node.Children) { Split-PackageNode $child $limit }
}

function Get-PackageBatchPlan([string]$package, [int]$batchSizeMb) {
    $tree = Get-PackageTree $package
    $limit = [long]$batchSizeMb * 1MB

    # Keeps the -skip rule of one batch well inside the length of a command line.
    $maxPatternLength = 8000

    $items = foreach ($child in $tree.Root.Children) {
        if ($child.IsFolder) { Split-PackageNode $child $limit }
    }

    $batches = [Collections.Generic.List[object]]::new()
    $current = [Collections.Generic.List[object]]::new()
    $size = [long]0
    $patternLength = 0
    foreach ($item in $items) {
        $pattern = [regex]::Escape($item.Path)
        if ($current.Count -gt 0 -and ($size + $item.Size -gt $limit -or $patternLength + $pattern.Length -gt $maxPatternLength)) {
            $batches.Add([pscustomobject]@{ Items = $current; Size = $size })
            $current = [Collections.Generic.List[object]]::new()
            $size = 0
            $patternLength = 0
        }
        $current.Add($item)
        $size += $item.Size
        $patternLength += $pattern.Length + 1
    }
    if ($current.Count -gt 0) { $batches.Add([pscustomobject]@{ Items = $current; Size = $size }) }

    return [pscustomobject]@{ RootPath = $tree.RootPath; TotalSize = $tree.Root.Size; Batches = $batches }
}

# The rule that skips every file in the package that is outside the batch. It matches only paths in the package, so
# files already on the server are never matched; DoNotDeleteRule keeps them.
function Get-BatchSkipArgument([string]$rootPath, $batch) {
    $names = ($batch.Items | ForEach-Object { [regex]::Escape($_.Path) }) -join '|'
    $pattern = '^' + [regex]::Escape($rootPath) + '\\(?!(?:' + $names + ')(?:\\|$))'
    return "-skip:objectName=filePath,absolutePath=`"$pattern`""
}
