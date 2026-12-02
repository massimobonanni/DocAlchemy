#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../scripts/azd/configure-content-understanding.ps1') `
    -AccountId '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.CognitiveServices/accounts/test' `
    -Endpoint 'https://test.cognitiveservices.azure.com/' `
    -CompletionDeploymentName 'completion' -CompletionModelVersion '2025-12-11' `
    -EmbeddingDeploymentName 'embedding' -EmbeddingModelVersion '1' -RetryDelaySeconds 0 -MaxAttempts 3

function Assert-True([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw $Message }
}

function Get-BootstrapToken([string] $Scope) { return 'mock-token' }
function Start-Sleep { param($Seconds) }

function Invoke-RestMethod {
    param($Method, $Uri, $Headers, $TimeoutSec, $MaximumRedirection, $Body, $ContentType)
    $script:Requests.Add(@{ Method = $Method; Uri = $Uri; Body = $Body; ContentType = $ContentType })
    if ($Method -eq $script:NetworkFailureMethod) {
        throw [System.IO.IOException]::new('Mock lost response.')
    }
    if ($Method -eq $script:HttpFailureMethod) {
        $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::InternalServerError)
        throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Mock service failure', $response)
    }
    if ($script:FailuresRemaining -gt 0) {
        $script:FailuresRemaining--
        $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode] $script:FailureStatus)
        throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Mock HTTP failure', $response)
    }
    if ($Uri -like '*deployments/*') {
        $isCompletion = $Uri -like '*deployments/completion?*'
        return @{
            properties = @{
                provisioningState = $script:DeploymentState
                model = @{
                    format = 'OpenAI'
                    name = if ($isCompletion) { 'gpt-5.2' } else { 'text-embedding-3-large' }
                    version = if ($isCompletion) { $script:CompletionVersion } else { '1' }
                }
            }
            sku = @{ capacity = 1 }
        }
    }
    if ($Uri -like 'https://management.azure.com/*') {
        return @{ kind = 'AIServices'; properties = @{ provisioningState = 'Succeeded'; endpoint = $script:AccountEndpoint } }
    }
    if ($Method -eq 'PATCH') {
        $patch = $Body | ConvertFrom-Json -AsHashtable
        Assert-True ($ContentType -eq 'application/merge-patch+json') 'Incorrect PATCH media type.'
        if (-not $script:IgnorePatch) {
            foreach ($key in $patch.modelDeployments.Keys) { $script:Defaults[$key] = $patch.modelDeployments[$key] }
        }
    }
    return @{ modelDeployments = [pscustomobject] $script:Defaults }
}

function Reset-Mocks {
    $script:Requests = [Collections.Generic.List[hashtable]]::new()
    $script:Defaults = @{ unrelated = 'keep-me' }
    $script:DeploymentState = 'Succeeded'
    $script:CompletionVersion = '2025-12-11'
    $script:AccountEndpoint = 'https://test.cognitiveservices.azure.com/'
    $script:FailuresRemaining = 0
    $script:FailureStatus = 403
    $script:IgnorePatch = $false
    $script:NetworkFailureMethod = ''
    $script:HttpFailureMethod = ''
}

function Assert-Fails([string] $Pattern) {
    try { Invoke-ContentUnderstandingBootstrap }
    catch {
        Assert-True ($_.Exception.Message -like $Pattern) "Unexpected failure: $($_.Exception.Message)"
        return
    }
    throw 'Expected bootstrap to fail.'
}

Reset-Mocks
Invoke-ContentUnderstandingBootstrap
Assert-True ($script:Requests.Count -eq 6) 'Expected account + two deployments + GET/PATCH/GET.'
Assert-True ($script:Defaults.Count -eq 6 -and $script:Defaults.unrelated -eq 'keep-me') 'Mappings lost or incomplete.'
Assert-True ($script:Defaults.'prebuilt-analyzer-completion-mini' -eq 'completion') 'Mini alias missing.'
$script:Requests.Clear()
Invoke-ContentUnderstandingBootstrap
Assert-True ($script:Requests.Count -eq 4 -and @($script:Requests | Where-Object Method -eq PATCH).Count -eq 0) 'Already-configured path mutated defaults.'

Reset-Mocks
$script:Defaults['gpt-5.2'] = 'completion'
Invoke-ContentUnderstandingBootstrap
$patch = ($script:Requests | Where-Object Method -eq PATCH).Body | ConvertFrom-Json -AsHashtable
Assert-True (-not $patch.modelDeployments.ContainsKey('gpt-5.2') -and $patch.modelDeployments.Count -eq 4) 'PATCH should contain only changed mappings.'

foreach ($state in @('Creating', 'Failed')) {
    Reset-Mocks
    $script:DeploymentState = $state
    Assert-Fails '*not ready*'
    Assert-True (@($script:Requests | Where-Object Method -eq PATCH).Count -eq 0) 'Unready deployment mutated defaults.'
}
Reset-Mocks
$script:CompletionVersion = 'wrong'
Assert-Fails '*model/version/capacity*'
Reset-Mocks
$script:AccountEndpoint = 'https://other.cognitiveservices.azure.com/'
Assert-Fails '*endpoint does not match*'

Reset-Mocks
$script:FailuresRemaining = 2
Invoke-ContentUnderstandingBootstrap
Assert-True ($script:Requests.Count -eq 8) '403 propagation should retry twice.'
Reset-Mocks
$script:FailuresRemaining = 10
Assert-Fails '*HTTP 403, attempt 3 of 3*'
Assert-True ($script:Requests.Count -eq 3) '403 retries must be bounded.'
Reset-Mocks
$script:FailuresRemaining = 10
$script:FailureStatus = 401
Assert-Fails '*HTTP 401, attempt 1 of 3*'
Assert-True ($script:Requests.Count -eq 1) '401 should not be retried.'

Reset-Mocks
$script:IgnorePatch = $true
Assert-Fails '*partial changes may exist*NOT ready*'
Reset-Mocks
$script:HttpFailureMethod = 'PATCH'
Assert-Fails '*partial changes may exist*HTTP 500, attempt 1 of 3*'
Assert-True (@($script:Requests | Where-Object Method -eq PATCH).Count -eq 1) 'Service failure must not blindly repeat PATCH.'
Reset-Mocks
$script:NetworkFailureMethod = 'PATCH'
Assert-Fails '*partial changes may exist*HTTP 0*'
Assert-True (@($script:Requests | Where-Object Method -eq PATCH).Count -eq 1) 'Lost response must not blindly repeat PATCH.'

Reset-Mocks
$Endpoint = 'https://untrusted.example/'
Assert-Fails '*HTTPS public-Azure*'
Assert-True ($script:Requests.Count -eq 0) 'Invalid endpoint must not acquire tokens or issue HTTP.'
$Endpoint = 'https://test.cognitiveservices.azure.com/'
$CompletionModelVersion = ''
Assert-Fails '*required*'
Assert-True ($script:Requests.Count -eq 0) 'Missing configuration issued HTTP.'

Write-Host 'PASS: bootstrap success, no-op, minimal patch, readiness, endpoint binding, bounded RBAC, authorization, partial failure and invalid-input checks (mocked HTTP/identity only).'
