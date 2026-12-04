# Optional helper: attribute a file path to the active work item when one exists.
# Not a Cursor gate — agents and LLMs must not be forced through this.
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\Invoke-NovolisWork.ps1"
try {
    $raw = [Console]::In.ReadToEnd()
    $path = $null
    if ($raw) {
        try {
            $j = $raw | ConvertFrom-Json
            $path = $j.file_path
            if (-not $path) { $path = $j.path }
            if (-not $path) { $path = $j.filePath }
        } catch { }
    }
    if (-not $path) {
        exit 0
    }
    $code = Invoke-NovolisWork -WorkArgs @('record-edit', '--path', $path)
    exit $code
} catch {
    Write-Error $_.Exception.Message
    exit 1
}
