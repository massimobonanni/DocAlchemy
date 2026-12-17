# Infrastructure composition

The subscription-scope Bicep entry point creates a resource group containing
monitoring, private results storage, a Foundry `AIServices` account with
Content Understanding model deployments, an RBAC-enabled Key Vault, and a
Linux App Service Web App with scoped access assignments. The root
[`azure.yaml`](../azure.yaml) wires the single `web` C# service to
`src/DocAlchemy.Web`, the Bicep entry point, `WEB_APP_NAME`, and the
`azd-service-name: web` resource tag. No Azure
resource or live access has been validated.

## Entry point and naming

`main.bicep` accepts:

| Parameter | Contract |
| --- | --- |
| `environmentName` | Required AZD environment name, 1-64 characters; also used in the `azd-env-name` tag. |
| `location` | Required Azure region for the resource group, monitoring, storage, and Key Vault. |
| `foundryLocation` | Foundry region. It must be one of the [Content Understanding regions](https://learn.microsoft.com/azure/ai-services/content-understanding/language-region-support) (enforced with `@allowed`); in other regions, such as `italynorth`, the `/contentunderstanding/*` data-plane API returns HTTP 404. AZD maps it from `AZURE_FOUNDRY_LOCATION`, default `swedencentral`. A direct Bicep deployment without this parameter uses `location`. |
| `resultsContainerName` | Blob container name, 3-63 characters; default `analysis-results`. Use lowercase letters, digits and single hyphens, beginning and ending with a letter or digit. |
| `foundrySkuName` | Foundry account SKU; defaults to `S0`. |
| `completionDeploymentName`, `completionModelVersion`, `completionDeploymentSkuName`, `completionDeploymentCapacity` | GPT-5.2 deployment; defaults to `gpt-52`, `2025-12-11`, `GlobalStandard`, and `1`. |
| `embeddingDeploymentName`, `embeddingModelVersion`, `embeddingDeploymentSkuName`, `embeddingDeploymentCapacity` | Text Embedding 3 Large deployment; defaults to `text-embedding-3-large`, `1`, `GlobalStandard`, and `1`. |
| `appServicePlanSkuName` | App Service plan SKU; defaults to the single-instance `B1` Basic plan. Supported values are `B1`, `B2`, `B3`, `P0v3`, `P1v3`, and `P2v3`. |
| `contentUnderstandingAuthenticationMode` | Web App Content Understanding auth mode: `ManagedIdentity` (default) or `ApiKey`. API-key mode uses the Key Vault reference; no key value is a parameter. |
| `bootstrapPrincipalId` | Optional Entra principal object ID receiving the scoped `Cognitive Services User` role for step 15 defaults setup. Leave empty when an existing assignment will be used. |
| `confidenceThreshold` | Application threshold, default `0.8`, inclusive range `[0, 1]`. |
| `maxDocumentBytes` | Application upload limit, default `20,971,520`, range `1`-`200,000,000`. |

Bicep parameters support integer rather than decimal primitive types, so
`confidenceThreshold` is a bounded string (default `0.80`). The Web
application's startup options validation enforces that the value is finite and
within `[0, 1]`.

`main.parameters.json` maps `AZURE_ENV_NAME` and `AZURE_LOCATION` to the
required parameters, optional `AZURE_FOUNDRY_LOCATION` (default
`swedencentral`) to `foundryLocation`, and optional `BOOTSTRAP_PRINCIPAL_ID`
(default empty) to `bootstrapPrincipalId`. Select a different supported
Foundry region with `azd env set AZURE_FOUNDRY_LOCATION <region> -e <environment>`.
The Foundry account name does not include the region and an account's
location cannot be changed. To move an existing account, delete and purge it
first; this also deletes its model deployments and Content Understanding
defaults. The container uses its Bicep default; the parameter can
be overridden by an ARM deployment parameter when the deployment is
authorized. The Bicep length decorators do not check the full container naming
rules; Azure rejects an invalid name.

The checked-in `abbreviations.json` is the
[canonical AZD abbreviation list](https://github.com/Azure/azure-dev/blob/main/cli/azd/resources/scaffold/base/abbreviations.json).
Resource names use its prefixes, a lowercase alphanumeric portion of the
environment name, and a 13-character `uniqueString` token derived from the
subscription ID and original environment name. Non-alphanumeric characters
are removed from the name portion, but remain part of the token and tag. The
storage name limits that portion to nine characters so the entire name is at
most 24 characters. The Foundry name portion is limited to 32 characters; the
Key Vault portion is limited to eight so its `kv-` prefix and uniqueness token
fit the 24-character vault-name limit. Keep
the subscription and environment name stable to retain resource names.
Changing the environment name or subscription produces different names; the
resource group location is fixed when the group is created.

Resources that support tags receive `project: DocAlchemy` and
`azd-env-name: <environmentName>`. The Blob service and container do not have
resource tags.

## Module contracts

| Module | Inputs | Nonsecret outputs |
| --- | --- | --- |
| `modules/monitoring.bicep` | `location`, `workspaceName`, `applicationInsightsName`, `tags` | `workspaceId`, `applicationInsightsId`, internal `applicationInsightsConnectionString` |
| `modules/storage.bicep` | `location`, `storageAccountName`, `containerName`, `tags` | `storageAccountId`, `storageAccountName`, `blobServiceEndpoint`, `containerId`, `containerName` |
| `modules/foundry.bicep` | Foundry `location`, account SKU/name, pinned model versions, deployment names/SKUs/capacities, `tags` | Foundry account ID/name/endpoint and nonsecret model/deployment metadata |
| `modules/keyvault.bicep` | Primary `location`, vault name, Foundry account name, `tags` | Vault ID/name/URI and versionless secret name/URI |
| `modules/frontend.bicep` | `location`, plan/Web App names and SKU, tags, monitoring connection string, service endpoints, container, versionless API-key secret URI, threshold, upload limit | Web App ID/name/URL and system-assigned principal ID |
| `modules/access.bicep` | Foundry/storage/container/Key Vault names, Web App principal ID, auth mode, optional bootstrap principal ID | No outputs |

The monitoring module uses a 30-day Log Analytics retention period and
connects Application Insights to that workspace. It passes the connection
string internally to the frontend module, which sets
`APPLICATIONINSIGHTS_CONNECTION_STRING`; it is not a top-level deployment
output.

The storage module creates a Standard_LRS StorageV2 account, requires HTTPS
and TLS 1.2 or newer, disables anonymous Blob access at account level, and
sets container access to `None`. It permits shared-key authorization only to
preserve the explicitly supported `AccountKey` mode; no account key is
returned. Managed identity is the application default; the access module
assigns `Storage Blob Data Contributor` at the results-container scope.
Private means no anonymous Blob access, **not** a private endpoint or a
network-isolated account. Public network access remains enabled for this demo.

The Foundry module creates an `AIServices` Cognitive Services account with
local key authentication enabled, a custom subdomain, and two pinned OpenAI
format deployments: GPT-5.2 version `2025-12-11` and
`text-embedding-3-large` version `1`. Deployment names, model versions, SKU
names, capacities, the account SKU, and the Foundry region are Bicep parameters.
The embedding deployment waits for GPT-5.2 to finish to avoid concurrent
updates to the same Foundry account (`RequestConflict`).
The defaults bootstrap maps the model/alias contract from step 01
to the emitted deployment names. Model support in Content Understanding is not
proof that a specific deployment is available in the selected region.

The Key Vault module enables Azure RBAC and soft delete (90-day retention).
`enablePurgeProtection` is intentionally omitted: new vaults are created
without purge protection so that `azd down --purge` can permanently delete the
vault and reuse its deterministic name. Enabling purge protection is
irreversible and ARM rejects `false` for a vault that already has it, so an
existing protected vault keeps it and cannot be purged before its retention
period ends. It
retrieves Foundry key 1 through the account `listKeys()` function and writes it
directly as the `ContentUnderstandingApiKey` secret. The key is not passed
through a Bicep parameter or output. The module outputs only nonsecret vault
and secret-reference metadata. In `ApiKey` mode only, App Service receives a
versionless `@Microsoft.KeyVault(SecretUri=...)` setting and its identity gets
`Key Vault Secrets User` at the vault scope. In the default
`ManagedIdentity` mode, the API-key setting and Key Vault role are omitted.
The deployment operator must be authorized to write the secret.

The dependency graph is one-way: the Key Vault module receives the Foundry
account name from the Foundry module; the frontend consumes monitoring,
Foundry, storage, and Key Vault outputs; and the access module consumes the
frontend principal and target resource names. The Foundry module does not
depend on Key Vault or the Web App, so the secret reference and role
assignments do not create a deployment cycle.

## App Service configuration and access

The frontend module creates a Linux App Service plan and a .NET 10 Web App
with a system-assigned identity. The default B1 Basic SKU supports Always On.
The app requires HTTPS, TLS 1.2 or newer for both the app and SCM site,
WebSockets, HTTP/2, Always On, and session affinity for Interactive Server.
FTPS is disabled. The Web App is tagged `azd-service-name: web` for the
subsequent AZD service declaration.

The module maps the application options directly to App Service settings:

| App setting | Value |
| --- | --- |
| `ContentUnderstanding__Endpoint` | Foundry account endpoint |
| `ContentUnderstanding__ApiVersion` | `2025-11-01` |
| `ContentUnderstanding__AuthenticationMode` | `ManagedIdentity` by default; `ApiKey` only when explicitly selected |
| `ContentUnderstanding__ApiKey` | Omitted in identity mode; versionless Key Vault reference in API-key mode |
| `Storage__BlobServiceEndpoint` | Storage Blob service endpoint |
| `Storage__ContainerName` | Private results container name |
| `Storage__AuthenticationMode` | `ManagedIdentity` |
| `Analysis__ConfidenceThreshold` | `0.8` by default |
| `Analysis__OperationTimeout` | `00:10:00` |
| `Analysis__PollInterval` | `00:00:02` |
| `Uploads__MaxDocumentBytes` | `20971520` by default |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | Workspace-based Application Insights connection string |

`Storage__AccountName` and `Storage__AccountKey` are omitted. Account-key
storage auth remains available only for explicit local configuration; no
storage or Foundry key is emitted in a setting value, parameter, or output.

The access module assigns only the roles needed by the selected runtime mode:

| Principal | Scope | Role | Condition |
| --- | --- | --- | --- |
| Web App system identity | Foundry account | `Cognitive Services Content Understanding Owner` (`4b42bd01-da42-4c92-9b07-15ea5bd6a602`) | `ManagedIdentity` mode |
| Web App system identity | Results container | `Storage Blob Data Contributor` (`ba92f5b4-2d11-453d-a403-e96b0029c9fe`) | Always; Blob auth is managed identity |
| Web App system identity | Key Vault | `Key Vault Secrets User` (`4633458b-17de-408a-b874-0445c86b69e6`) | `ApiKey` mode |
| Optional bootstrap principal | Foundry account | `Cognitive Services User` (`a97b65f3-24c7-4388-baec-2e87135dc908`) | Only when `bootstrapPrincipalId` is nonempty |

Role assignments use deterministic GUIDs and resource-specific scopes, not
subscription/resource-group-wide grants. The Web App's Foundry role includes
analyzer deletion, unlike Content Understanding Contributor. The optional
bootstrap role is for step 15's Entra-authenticated defaults operation; it
does not grant deployment control-plane rights. If no bootstrap principal ID
is supplied, that operator must already have the required data-plane role.
Confirm role availability, assignment permissions, and live authorization
during the approved environment preflight; local compilation does not validate
them.

The public outputs `WEB_APP_ID`, `WEB_APP_NAME`, and `WEB_APP_URL` are
nonsecret deployment metadata for step 15. The app URL is HTTPS.

## Composition outputs and application mapping

| Output | Later consumer |
| --- | --- |
| `AZURE_RESOURCE_GROUP_NAME` | Resource group for later modules and deployment. |
| `LOG_ANALYTICS_WORKSPACE_ID` | Monitoring workspace resource ID. |
| `APPLICATION_INSIGHTS_ID` | Application Insights component resource ID. |
| `STORAGE_ACCOUNT_ID`, `STORAGE_ACCOUNT_NAME` | Storage resource identity; account name is needed only for explicit application key mode. |
| `STORAGE_BLOB_SERVICE_ENDPOINT` | `Storage__BlobServiceEndpoint`. |
| `STORAGE_RESULTS_CONTAINER_ID` | Container-scoped role assignment. |
| `STORAGE_RESULTS_CONTAINER_NAME` | `Storage__ContainerName`. |
| `CONTENT_UNDERSTANDING_ENDPOINT` | `ContentUnderstanding__Endpoint`; resource URL uses `https://<account-name>.services.ai.azure.com/`; GA API version remains `2025-11-01`. |
| `CONTENT_UNDERSTANDING_ACCOUNT_ID`, `CONTENT_UNDERSTANDING_ACCOUNT_NAME` | Foundry identity and account scope for step 14 role assignment. |
| `COMPLETION_MODEL_NAME`, `COMPLETION_MODEL_VERSION`, `COMPLETION_DEPLOYMENT_NAME`, `COMPLETION_DEPLOYMENT_CAPACITY` | Step 15 defaults bootstrap inputs; model name is distinct from deployment name. |
| `EMBEDDING_MODEL_NAME`, `EMBEDDING_MODEL_VERSION`, `EMBEDDING_DEPLOYMENT_NAME`, `EMBEDDING_DEPLOYMENT_CAPACITY` | Step 15 defaults bootstrap inputs. |
| `KEY_VAULT_ID`, `KEY_VAULT_NAME`, `KEY_VAULT_URI` | Vault identity and App Service reference metadata. |
| `CONTENT_UNDERSTANDING_API_KEY_SECRET_NAME`, `CONTENT_UNDERSTANDING_API_KEY_SECRET_URI` | Versionless secret reference metadata for the step 14 App Service key setting. |

The frontend module maps these values to app settings, keeps
`Storage__AuthenticationMode` as `ManagedIdentity`, and omits
`Storage__AccountName` and `Storage__AccountKey`. Explicit storage account-key
mode remains available for local configuration only; do not emit a key as an
output. The output names above are infrastructure contracts, not app settings
that are automatically bound.

In Foundry API-key mode, App Service uses a Key Vault reference to
`CONTENT_UNDERSTANDING_API_KEY_SECRET_URI`; in managed-identity mode it omits
`ContentUnderstanding__ApiKey`. Managed identity remains the default.

## Local validation

With the Bicep CLI installed, compile and lint without connecting to Azure:

```powershell
az bicep build --file .\infra\main.bicep --outfile <temporary-file>
az bicep lint --file .\infra\main.bicep
pwsh -NoProfile -File .\tests\scripts\ConfigureContentUnderstanding.Tests.ps1
dotnet build .\scripts\azd\credential\BootstrapCredential.csproj -c Release
azd package web -e <local-environment> --no-prompt --output-path <local-package.zip>
```

Packaging publishes the Web project; it does not run the `postprovision`
hook, provision resources, deploy code, or establish live readiness.

## Shared AZD / Azure CLI bootstrap

### Purpose and lifecycle

Bicep creates the Foundry account and the two model deployments, but this
template does not configure Content Understanding's resource-level model
defaults. Those defaults associate model names and prebuilt-analyzer aliases
with deployment names so analyze requests can use them without supplying
`modelDeployments` on every request.

The root [`azure.yaml`](../azure.yaml) registers
[`configure-content-understanding.ps1`](../scripts/azd/configure-content-understanding.ps1)
as a noninteractive `postprovision` hook. After `azd provision` completes,
including during `azd up`, the hook uses the Bicep outputs to verify the
account and deployments, read the current defaults, update the managed
mappings through the Content Understanding data-plane API when needed, and
verify the result. It does not create the model deployments. With
`continueOnError: false`, a hook failure stops `azd up` before the web app
deployment; successful infrastructure provisioning alone does not mean the
bootstrap or app deployment succeeded.

The PowerShell script is this project's automation choice, not a requirement
of Content Understanding. Defaults can also be configured in Content
Understanding Studio or via its REST API; alternatively, callers can supply
model deployments in each analyze request. If configuring defaults manually,
retain or change the hook deliberately: while enabled, it verifies and
reconciles this project's mappings on subsequent provisioning.

Microsoft documentation:

- [Azure Developer CLI command and event hooks](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/azd-extensibility)
- [AZD environment variables and infrastructure outputs](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/manage-environment-variables)
- [Content Understanding model deployments and defaults](https://learn.microsoft.com/en-us/azure/ai-services/content-understanding/concepts/models-deployments)
- [Content Understanding get defaults REST API](https://learn.microsoft.com/en-us/rest/api/contentunderstanding/content-analyzers/get-defaults?view=rest-contentunderstanding-2025-11-01)
- [Content Understanding update defaults REST API](https://learn.microsoft.com/en-us/rest/api/contentunderstanding/content-analyzers/update-defaults?view=rest-contentunderstanding-2025-11-01)

### Prerequisites and authentication

Prerequisites: PowerShell Core 7.4+ (`pwsh`), .NET 10 SDK, package restore
access, and the chosen operator CLI installed and authenticated. The same
PowerShell script runs on Windows, Linux, and macOS; no platform wrapper is
needed. Local execution was verified on Windows only. The small
[`BootstrapCredential`](../scripts/azd/credential/Program.cs) console helper
uses pinned Azure.Identity 1.21.0 so PowerShell need not load .NET 10 SDK
assemblies into its own runtime. It builds once per script process.
On the shared Windows host, the existing Azure CLI executable is
`C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd`; make its `wbin`
directory available on the current process's `PATH` for `AzureCliCredential`.
Do not replace the shared CLI installation or change machine-wide settings.
The AZD and Azure CLI paths use their respective operator logins, not
interchangeable authentication caches.

[`configure-content-understanding.ps1`](../scripts/azd/configure-content-understanding.ps1)
uses `DefaultAzureCredential`, constrained to `AzureDeveloperCliCredential`
by default (the AZD operator login), or explicitly `AzureCliCredential`
for the Azure CLI operator. It never falls back to the Web App identity or
an API key. No token, key, or full HTTP response is logged or persisted.
Do not run the helper directly to display a token.

The operator needs account/deployment **control-plane read** access, and
`Cognitive Services User` at the Foundry account for defaults read/update.
Provisioning, role assignment, and Key Vault secret-write permissions remain
separate. Supply the operator's Entra **object ID**, not application/client ID,
as `BOOTSTRAP_PRINCIPAL_ID` before authorized AZD provisioning to request the
existing Bicep-scoped assignment. Leave it unset only when the operator already
has that role. The script does not grant roles or create model deployments.

The script verifies the ARM account is `AIServices`, succeeded, and matches
the supplied endpoint, then verifies both deployment states, OpenAI model
names, emitted versions, and positive capacities before reading defaults.
It manages these five mappings:

| Default key | Deployment output |
| --- | --- |
| `gpt-5.2` | `COMPLETION_DEPLOYMENT_NAME` |
| `prebuilt-analyzer-completion` | `COMPLETION_DEPLOYMENT_NAME` |
| `prebuilt-analyzer-completion-mini` | `COMPLETION_DEPLOYMENT_NAME` |
| `text-embedding-3-large` | `EMBEDDING_DEPLOYMENT_NAME` |
| `prebuilt-analyzer-embedding` | `EMBEDDING_DEPLOYMENT_NAME` |

The first GET of the GA defaults API can return HTTP 400 with
`error.code = InvalidRequest` and `error.innererror.code = DefaultsNotSet`
when no defaults have been configured. Only this response on that initial
GET triggers initialization of all five mappings. Otherwise, a successful
read skips the write if all managed mappings match, or PATCHes **only
changed keys**. Both paths that write use `application/merge-patch+json`
to preserve unrelated mappings and require a successful GET to verify every
managed key. An unset response during verification is a failure.

Errors identify the failing operation and include Azure error codes when
available, without logging response bodies or credentials. HTTP 403
is retried at most six attempts, ten seconds apart, for role propagation.
A GET that receives no response (reported as HTTP 0, for example while DNS
for a just-created `*.services.ai.azure.com` endpoint is not yet resolvable)
is retried with the same bounds; a PATCH without a response is never
repeated. Each HTTP request and token acquisition has a 60-second timeout.
Other errors fail immediately. A PATCH/verification failure explicitly reports
possible partial changes and **NOT ready**; rerunning reconciles rather than
blindly assuming success. Do not run concurrent defaults writers.

This verifies configuration, not paid analysis, model inference availability,
quota, or each analyzer's `supportedModels`; those live compatibility and
readiness checks remain the separately authorized later steps. Only public
Azure Foundry account endpoints are supported; sovereign clouds are not
configured by this infrastructure.

### AZD path (documentation only; requires later authorization)

```powershell
azd auth login
azd env new <environment>
azd env set AZURE_SUBSCRIPTION_ID <approved-subscription> -e <environment>
azd env set AZURE_LOCATION <approved-region> -e <environment>
azd env set BOOTSTRAP_PRINCIPAL_ID <operator-object-id> -e <environment>
azd provision -e <environment> --no-prompt
# postprovision automatically runs the shared script with Bicep outputs.
# Only after successful bootstrap:
azd deploy web -e <environment> --no-prompt
```

The hook is noninteractive and blocking on failure on all supported hosts.
It consumes `CONTENT_UNDERSTANDING_ACCOUNT_ID`, `CONTENT_UNDERSTANDING_ENDPOINT`,
`COMPLETION_DEPLOYMENT_NAME`, `COMPLETION_MODEL_VERSION`,
`EMBEDDING_DEPLOYMENT_NAME`, and `EMBEDDING_MODEL_VERSION` from provisioning
outputs. For an explicitly authorized rerun, use
`azd hooks run postprovision -e <environment>` with current environment outputs;
do not run that hook as a local-only check.

### Azure CLI path (documentation only; requires later authorization)

Use the **same** subscription-scope template and actual returned nonsecret
outputs; do not hardcode deployment names when overriding Bicep parameters.
The AZD substitution parameter file is not a raw Azure CLI parameter file.

```powershell
azd package web -e <environment> --no-prompt --output-path <local-package.zip>
az login
az account set --subscription <approved-subscription>
$deployment = az deployment sub create --name <deployment-name> `
    --location <approved-region> --template-file .\infra\main.bicep `
    --parameters environmentName=<environment> location=<approved-region> `
    bootstrapPrincipalId=<operator-object-id> --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Provisioning failed; do not bootstrap or deploy.' }
$outputs = $deployment.properties.outputs
pwsh -NoProfile -File .\scripts\azd\configure-content-understanding.ps1 `
    -Credential AzureCliCredential `
    -AccountId $outputs.CONTENT_UNDERSTANDING_ACCOUNT_ID.value `
    -Endpoint $outputs.CONTENT_UNDERSTANDING_ENDPOINT.value `
    -CompletionDeploymentName $outputs.COMPLETION_DEPLOYMENT_NAME.value `
    -CompletionModelVersion $outputs.COMPLETION_MODEL_VERSION.value `
    -EmbeddingDeploymentName $outputs.EMBEDDING_DEPLOYMENT_NAME.value `
    -EmbeddingModelVersion $outputs.EMBEDDING_MODEL_VERSION.value
if ($LASTEXITCODE -ne 0) { throw 'Bootstrap failed; do not deploy the Web app.' }
# Deploy the same locally packaged ZIP only after successful bootstrap:
az webapp deploy --resource-group $outputs.AZURE_RESOURCE_GROUP_NAME.value `
    --name $outputs.WEB_APP_NAME.value --src-path <local-package.zip> --type zip
if ($LASTEXITCODE -ne 0) { throw 'Web deployment failed.' }
```

Neither provisioning path is considered ready on a partial bootstrap. These
commands have **not** been executed as part of local step 15 validation.
Costs and deletion remain subject to the later approved environment scope.
The defaults API is GA `2025-11-01`; AZD 1.40 labels `azd package` Beta.
Sources: [defaults API](https://learn.microsoft.com/en-us/rest/api/contentunderstanding/content-analyzers/update-defaults?view=rest-contentunderstanding-2025-11-01)
and [model/alias mappings](https://learn.microsoft.com/en-us/azure/ai-services/content-understanding/concepts/models-deployments).

Compilation validates the local template, not region availability, resource
names' global availability, model/version/SKU support, quota/capacity,
permissions, deployment, or application readiness. Specifically defer Foundry
region support and capacity for both pinned deployments, model catalog state,
subscription quota, resource-name availability, provider registration, and
operator permissions to step 18. Do not infer deployability from Bicep
compilation and do not provision this composition before the authorized
deployment step. Cloud preflight
and provisioning require later plan steps and explicit authorization. Foundry
model tokens, Content Understanding use, Log Analytics, Application Insights,
Key Vault, and Storage can incur charges once deployed.

## Troubleshooting, cost, and cleanup

### Troubleshooting

- **AZD cannot discover or package `web`:** confirm the repository-root `azure.yaml`, `src/DocAlchemy.Web` path, Bicep entry point, `azd-service-name: web` tag, and `WEB_APP_NAME` output contract. `azd package` is local packaging only; it does not run the defaults hook or prove Azure readiness.
- **Provisioning fails:** verify the explicitly selected subscription, tenant, approved regions, resource-provider registration, global name availability, model/version/SKU support, quota, and the operator's control-plane/role-assignment permissions. A successful local Bicep compile does not check these.
- **Defaults bootstrap fails before mutation:** check the account ARM ID and endpoint, account kind/state, exact model deployment names/versions/states, positive capacities, selected operator identity, and its control-plane read plus account-scoped `Cognitive Services User` access. A bounded HTTP 403 retry only accommodates role propagation; exhaustion is a failure, not readiness.
- **Defaults bootstrap reports possible partial changes or `NOT ready`:** do not deploy the Web App. Inspect the approved resource and current deployment outputs, confirm there is no concurrent defaults writer, then rerun the same idempotent script to reconcile and verify the managed keys. It preserves unrelated mappings but may update the five managed defaults.
- **Web App cannot start or reach services:** verify every required app setting and HTTPS endpoint, app/API-key mode alignment, the Key Vault reference resolution if API-key mode is selected, the managed identity's scoped data-plane roles, and storage-container existence. A successful settings bind or client construction does not prove access.
- **Interactive Server circuit disconnects:** confirm WebSockets are enabled, session affinity remains enabled, and the plan supports Always On. The composition is single-instance and has no Azure SignalR. Results not yet saved are in-memory only and are lost with the circuit.
- **Analysis or storage request fails:** distinguish submission from polling and persistence errors. Never automatically resubmit after an uncertain analysis submission. For storage, verify the existing private container and container-scoped `Storage Blob Data Contributor` role; the application does not create containers or change access policies.
- **Unexpected bill or throttling:** check model deployment capacity/usage, Content Understanding analysis traffic, and monitoring/storage usage. The anonymous UI has no application-level request authorization or rate limit.

### Cost-bearing resources and access risk

No cost estimate is asserted. Once provisioned, the App Service plan, Foundry model deployments and tokens, Content Understanding analysis operations, Blob capacity/transactions/egress, Log Analytics ingestion/retention, Application Insights telemetry, and Key Vault operations can incur charges. Validate current regional pricing, quotas, and budget controls for the approved subscription before provisioning.

The Web App has no built-in authentication or authorization. If reachable, anonymous users can manage analyzers and invoke billable service operations. Apply an approved external access restriction before exposing it beyond a controlled demo. The results container disables anonymous Blob access, but public network access remains enabled; there is no private endpoint or network isolation in this composition. Do not treat a private container as private networking.

### Scoped cleanup

Cleanup is destructive and must be explicitly authorized for the exact demo environment.

With AZD, delete the environment's resources and permanently purge
soft-deleted Key Vault and Foundry (Cognitive Services) accounts:

```powershell
azd down -e <environment> --purge
```

Without `--purge`, the vault and Foundry account remain soft-deleted for the
retention period. Their deterministic names then block the next `azd up` until
they are recovered or purged. `azd down` has no `azure.yaml` setting for
purging, so pass the flag each time; add `--force` to skip the confirmation
prompt. Purge is irreversible: secrets and model deployments cannot be
recovered. See
[azd down](https://learn.microsoft.com/azure/developer/azure-developer-cli/reference#azd-down)
and [Key Vault soft delete](https://learn.microsoft.com/azure/key-vault/general/soft-delete-overview).

For Azure CLI cleanup, first confirm the environment name, subscription, and the exact `AZURE_RESOURCE_GROUP_NAME` output; inspect that group and its contents, verify ownership, and export any result data that must be retained. Do not target a subscription, shared resource group, or resources outside this deployment.

After approval, delete only the resource group created by this Bicep deployment:

```powershell
az account set --subscription <approved-subscription>
az group show --name <exact-AZURE_RESOURCE_GROUP_NAME>
# After reviewing the exact group and receiving cleanup authorization:
az group delete --name <exact-AZURE_RESOURCE_GROUP_NAME> --yes
az group exists --name <exact-AZURE_RESOURCE_GROUP_NAME>
```

Verify the final `az group exists` result is `false`; do not infer deletion solely from command submission. Deleting the group removes its App Service, model deployments, storage and results, monitoring, and Key Vault resources. Deleting the group leaves the Key Vault and Foundry account soft-deleted; purge them with `az keyvault purge --name <vault-name> --location <location>` and `az cognitiveservices account purge --name <account-name> --resource-group <group> --location <foundry-location>` when permanent deletion is approved.
