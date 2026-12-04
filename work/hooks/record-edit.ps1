# afterFileEdit: attribute the edited path to the active work item.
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
        Write-Output '{}'
        exit 0
    }
    $code = Invoke-NovolisWork -WorkArgs @('record-edit', '--path', $path)
    if ($code -ne 0) {
        Write-Output (@{
            user_message = "Failed to record edit for $path on the active work item."
        } | ConvertTo-Json -Compress)
        exit 2
    }
    Write-Output '{}'
    exit 0
} catch {
    Write-Output (@{ user_message = $_.Exception.Message } | ConvertTo-Json -Compress)
    exit 2
}
