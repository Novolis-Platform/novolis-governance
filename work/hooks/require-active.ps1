# beforeSubmitPrompt: exit 2 when no active work item.
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\Invoke-NovolisWork.ps1"
try {
    [void][Console]::In.ReadToEnd()
    $code = Invoke-NovolisWork -WorkArgs @('require-active')
    if ($code -ne 0) {
        Write-Output (@{
            user_message = 'No active work item. Run novolis-work open before prompting the agent.'
            agent_message = 'Blocked: work ledger has no active item. Open one with novolis-work open.'
        } | ConvertTo-Json -Compress)
        exit 2
    }
    Write-Output '{}'
    exit 0
} catch {
    Write-Output (@{ user_message = $_.Exception.Message } | ConvertTo-Json -Compress)
    exit 2
}
