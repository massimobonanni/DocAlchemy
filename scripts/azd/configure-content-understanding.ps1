#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $AccountId = $env:CONTENT_UNDERSTANDING_ACCOUNT_ID,
    [string] $Endpoint = $env:CONTENT_UNDERSTANDING_ENDPOINT,
    [string] $CompletionDeploymentName = $env:COMPLETION_DEPLOYMENT_NAME,
    [string] $CompletionModelVersion = $env:COMPLETION_MODEL_VERSION,
    [string] $EmbeddingDeploymentName = $env:EMBEDDING_DEPLOYMENT_NAME,
    [string] $EmbeddingModelVersion = $env:EMBEDDING_MODEL_VERSION,
    [ValidateSet('AzureDeveloperCliCredential', 'AzureCliCredential')]
    [string] $Credential = 'AzureDeveloperCliCredential',
    [ValidateRange(1, 20)]
    [int] $MaxAttempts = 6,
    [ValidateRange(0, 60)]
    [int] $RetryDelaySeconds = 10
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-BootstrapToken([string] $Scope) {
    $assembly = Join-Path $PSScriptRoot 'credential/bin/Release/net10.0/BootstrapCredential.dll'
    if (-not (Get-Variable BootstrapCredentialBuilt -Scope Script -ErrorAction SilentlyContinue)) {
        $project = Join-Path $PSScriptRoot 'credential/BootstrapCredential.csproj'
        $buildOutput = & dotnet build $project --configuration Release --verbosity quiet 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Credential helper build failed: $($buildOutput -join [Environment]::NewLine)"
        }
        $script:BootstrapCredentialBuilt = $true
    }
    $token = & dotnet $assembly $Credential $Scope
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
        throw 'Operator authentication failed; bootstrap did not complete.'
    }
    return $token
}

function Invoke-BootstrapRequest([string] $Method, [string] $Uri, [string] $Scope, [string] $Body = '') {
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $token = Get-BootstrapToken $Scope
        $request = @{
            Method = $Method
            Uri = $Uri
            Headers = @{ Authorization = "Bearer $token" }
            TimeoutSec = 60
            MaximumRedirection = 0
        }
        if ($Body) {
            $request.Body = $Body
            $request.ContentType = 'application/merge-patch+json'
        }
        try {
            return Invoke-RestMethod @request
        }
        catch {
            $responseProperty = $_.Exception.PSObject.Properties['Response']
            $status = if ($null -ne $responseProperty -and $null -ne $responseProperty.Value) {
                [int] $responseProperty.Value.StatusCode
            } else { 0 }
            if ($status -eq 403 -and $attempt -lt $MaxAttempts) {
                Write-Warning "Authorization pending; retry $attempt of $MaxAttempts after $RetryDelaySeconds seconds."
                Start-Sleep -Seconds $RetryDelaySeconds
                continue
            }
            # Never print a response body, request headers, or a token.
            throw "Bootstrap $Method request failed (HTTP $status, attempt $attempt of $MaxAttempts). Check operator roles and resource readiness."
        }
    }
}

function Invoke-ContentUnderstandingBootstrap {
    foreach ($value in @($AccountId, $Endpoint, $CompletionDeploymentName, $CompletionModelVersion, $EmbeddingDeploymentName, $EmbeddingModelVersion)) {
        if ([string]::IsNullOrWhiteSpace($value)) {
            throw 'Account ID, endpoint, both deployment names and both model versions are required.'
        }
    }
    if ($AccountId -notmatch '^/subscriptions/[0-9a-fA-F-]{36}/resourceGroups/[^/]+/providers/Microsoft.CognitiveServices/accounts/[^/]+$') {
        throw 'AccountId must be a Foundry account ARM resource ID.'
    }
    $endpointUri = $null
    if (-not [uri]::TryCreate($Endpoint, [UriKind]::Absolute, [ref] $endpointUri) -or
        $endpointUri.Scheme -ne 'https' -or $endpointUri.UserInfo -or $endpointUri.Query -or $endpointUri.Fragment -or
        $endpointUri.AbsolutePath -ne '/' -or
        $endpointUri.Host -notmatch '^[a-zA-Z0-9-]+\.(services\.ai\.azure\.com|cognitiveservices\.azure\.com)$') {
        throw 'Endpoint must be an HTTPS public-Azure Foundry account endpoint without a path, query or credentials.'
    }
    if ($CompletionDeploymentName -ceq $EmbeddingDeploymentName) {
        throw 'Completion and embedding deployments must be distinct.'
    }
    $armScope = 'https://management.azure.com/.default'
    $dataScope = 'https://cognitiveservices.azure.com/.default'
    $account = Invoke-BootstrapRequest GET "https://management.azure.com${AccountId}?api-version=2025-06-01" $armScope
    if ($account.kind -cne 'AIServices' -or $account.properties.provisioningState -cne 'Succeeded' -or
        $account.properties.endpoint.TrimEnd('/') -ine $Endpoint.TrimEnd('/')) {
        throw 'Foundry account is not ready or its endpoint does not match; defaults were not changed.'
    }
    $deployments = @(
        @{ Name = $CompletionDeploymentName; Model = 'gpt-5.2'; Version = $CompletionModelVersion },
        @{ Name = $EmbeddingDeploymentName; Model = 'text-embedding-3-large'; Version = $EmbeddingModelVersion }
    )
    foreach ($expected in $deployments) {
        $name = [uri]::EscapeDataString($expected.Name)
        $deployment = Invoke-BootstrapRequest GET "https://management.azure.com${AccountId}/deployments/${name}?api-version=2025-06-01" $armScope
        if ($deployment.properties.provisioningState -cne 'Succeeded' -or
            $deployment.properties.model.format -cne 'OpenAI' -or
            $deployment.properties.model.name -cne $expected.Model -or
            $deployment.properties.model.version -cne $expected.Version -or $deployment.sku.capacity -lt 1) {
            throw "Deployment '$($expected.Name)' is not ready or does not match the model/version/capacity contract; defaults were not changed."
        }
    }
    $uri = "$($Endpoint.TrimEnd('/'))/contentunderstanding/defaults?api-version=2025-11-01"
    $desired = @{
        'gpt-5.2' = $CompletionDeploymentName
        'text-embedding-3-large' = $EmbeddingDeploymentName
        'prebuilt-analyzer-completion' = $CompletionDeploymentName
        'prebuilt-analyzer-completion-mini' = $CompletionDeploymentName
        'prebuilt-analyzer-embedding' = $EmbeddingDeploymentName
    }
    $current = Invoke-BootstrapRequest GET $uri $dataScope
    $changes = @{}
    foreach ($key in $desired.Keys) {
        $property = $current.modelDeployments.PSObject.Properties[$key]
        if ($null -eq $property -or $property.Value -cne $desired[$key]) {
            $changes[$key] = $desired[$key]
        }
    }
    if ($changes.Count -eq 0) {
        Write-Host 'Content Understanding defaults already configured; no mutation.'
        return
    }
    try {
        $body = @{ modelDeployments = $changes } | ConvertTo-Json -Depth 5 -Compress
        $null = Invoke-BootstrapRequest PATCH $uri $dataScope $body
        $verified = Invoke-BootstrapRequest GET $uri $dataScope
        foreach ($key in $desired.Keys) {
            $property = $verified.modelDeployments.PSObject.Properties[$key]
            if ($null -eq $property -or $property.Value -cne $desired[$key]) {
                throw "Default '$key' did not match after PATCH."
            }
        }
    }
    catch {
        throw "Defaults update/verification failed; partial changes may exist and the environment is NOT ready. Rerun to reconcile. $($_.Exception.Message)"
    }
    Write-Host 'Content Understanding model defaults configured and verified.'
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-ContentUnderstandingBootstrap
}
