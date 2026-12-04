# stop: exit 2 until a receipt or waive covers the active item impact.
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\Invoke-NovolisWork.ps1"
try {
    [void][Console]::In.ReadToEnd()
    $code = Invoke-NovolisWork -WorkArgs @('require-covered')
    if ($code -ne 0) {
        Write-Output (@{
            followup_message = 'Impact is unevaluated. Run novolis-work receipt (or waive) before finishing.'
            user_message = 'Work item impact is not covered. Record a receipt or waive before stop.'
        } | ConvertTo-Json -Compress)
        exit 2
    }
    Write-Output '{}'
    exit 0
} catch {
    Write-Output (@{ user_message = $_.Exception.Message } | ConvertTo-Json -Compress)
    exit 2
}
