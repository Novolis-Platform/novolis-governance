# Optional helper: exit 2 when active-item impact is unevaluated.
# Not a Cursor gate — agents and LLMs must not be forced through this.
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\Invoke-NovolisWork.ps1"
try {
    [void][Console]::In.ReadToEnd()
    $code = Invoke-NovolisWork -WorkArgs @('require-covered')
    exit $code
} catch {
    Write-Error $_.Exception.Message
    exit 1
}
