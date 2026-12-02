# DocAlchemy

DocAlchemy is a .NET 10 Blazor Interactive Server demo of Azure AI Content Understanding. It manages analyzer definitions, submits one supported document or image for analysis, displays the returned typed fields and confidence values, and saves the normalized result JSON to Azure Blob Storage.

This repository is a controlled-environment demo, not a production-ready public service. The Web App has no sign-in or authorization: anyone who can reach it can list, create, and delete eligible analyzers and submit potentially billable analysis requests. Restrict access at the network or identity layer before exposing a deployment.

## Architecture

```mermaid
flowchart LR
    Browser --> Web["DocAlchemy.Web<br/>Blazor Interactive Server"]
    Web --> Core["DocAlchemy.Core<br/>contracts and result model"]
    Web --> CU["DocAlchemy.ContentUnderstanding<br/>analyzers and binary analysis"]
    Web --> Storage["DocAlchemy.Storage<br/>result JSON"]
    CU --> Service["Azure AI Content Understanding"]
    Storage --> Blob["Private Azure Blob container"]
    Infra["infra/main.bicep and modules"] --> Service
    Infra --> Blob
    Infra --> Web
    Infra --> Monitor["Log Analytics and Application Insights"]
```

The Web project is the only deployable service. The other projects are class libraries or tests. The `postprovision` hook configures the Content Understanding resource defaults after model deployments exist; it does not deploy the Web App.

## Repository layout

| Path | Responsibility |
| --- | --- |
| `src/DocAlchemy.Core` | Azure-independent service contracts, immutable domain models, field paths, and persisted JSON contract. |
| `src/DocAlchemy.ContentUnderstanding` | Validated SDK client, analyzer operations, binary analysis, polling, and recursive response mapping. |
| `src/DocAlchemy.Storage` | Validated Blob client and idempotent persistence of normalized analysis results. |
| `src/DocAlchemy.Web` | Interactive Server UI, configuration validation, DI composition, and Application Insights integration. |
| `tests/*` | Isolated xUnit tests for each library and the Web UI/configuration. |
| `infra` | Subscription-scope Bicep entry point, reusable modules, parameters, and deployment guide. |
| `scripts/azd` | Shared Content Understanding defaults bootstrap and its operator-credential helper. |

Each project README explains its own classes, contracts, configuration, or tests.

## Prerequisites and local execution

- .NET 10 SDK.
- A Content Understanding resource with compatible model deployments and analyzer definitions for real analysis.
- An Azure Storage account with an existing private Blob results container for real persistence.
- For local identity mode, a credential supported by `DefaultAzureCredential` with the required data-plane roles (for example, an authenticated Azure CLI developer credential).

Build and run the complete local test suite:

```powershell
dotnet restore DocAlchemy.slnx
dotnet build DocAlchemy.slnx
dotnet test DocAlchemy.slnx
dotnet run --project src\DocAlchemy.Web\DocAlchemy.Web.csproj
```

The Web host validates its required Content Understanding and Blob endpoints and container at startup. Configure them in user secrets or process/environment configuration; do not commit credentials. By default, both adapters use `ManagedIdentity` authentication mode backed by `DefaultAzureCredential`. Locally, the credential chain uses an available developer identity; in Azure, use the Web App managed identity and the scoped roles in [infra/README.md](infra/README.md).

Content Understanding API-key mode and Blob account-key mode are separate opt-ins. The key mode uses only its selected credential and never falls back between identity and key. Configure local keys with ASP.NET Core user secrets; see [the Web project configuration guide](src/DocAlchemy.Web/README.md#configuration). Never put keys in source, command output, browser-visible state, or deployment outputs.

## Configuration overview

The Web app's complete configuration table, validation rules, and user-secrets commands are in [src/DocAlchemy.Web/README.md](src/DocAlchemy.Web/README.md#configuration). Key defaults are:

| Setting | Default |
| --- | --- |
| `ContentUnderstanding:Endpoint` | Required HTTPS Content Understanding resource endpoint. |
| `ContentUnderstanding:AuthenticationMode` | `ManagedIdentity`; optionally `ApiKey`. |
| `Storage:BlobServiceEndpoint` | Required HTTPS Blob service endpoint. |
| `Storage:ContainerName` | Required existing Blob container. |
| `Storage:AuthenticationMode` | `ManagedIdentity`; optionally `AccountKey` for explicit local setup. |
| `Analysis:ConfidenceThreshold` | `0.80`; finite value in `[0, 1]`. |
| `Analysis:OperationTimeout` / `Analysis:PollInterval` | `00:10:00` / `00:00:02`. |
| `Uploads:MaxDocumentBytes` | `20,971,520` bytes (20 MiB), below the service's higher ceiling. |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | Optional; enables Application Insights when nonempty. |

## Analyzer, input, and result contracts

Analyzer creation takes a separately entered analyzer ID and an unchanged JSON object containing `baseAnalyzerId`. The ID is the request path, must meet the service's 1-64 character rule, and must not also appear as `analyzerId` in the body. Creation does not replace an existing analyzer. Analyzer JSON is not an example deliverable in this repository.

The upload UI accepts PDF, DOCX, TXT, Markdown, JPEG, PNG, BMP, TIFF, HEIF, and HEIC by extension and checks the declared MIME type against its allowlist. It sends a raw binary body using a canonical MIME type selected by the server, not a URL-based analysis request. Empty files and uploads above the configured limit are rejected. The default 20 MiB application limit is intentionally stricter than the service's asynchronous ceiling; service format-specific page/character limits and analyzer/model compatibility also apply. Images containing documents use the document-analysis path.

The normalizer preserves every returned document content item and its recursive fields. Known field types include string, date, time, number, integer, boolean, array, object, and JSON. Missing confidence stays null; unknown valid field types are retained as opaque JSON, while malformed or unsupported structures fail explicitly. A confidence warning appears only when a present numeric confidence is strictly below the threshold captured for that analysis. The service may omit confidence even when extraction succeeds, and missing confidence is not replaced with a synthetic score.

Persisted results use `schemaVersion` 1 and camel-case JSON. The snapshot includes a stable analysis ID, analyzer ID, captured threshold, UTC completion timestamp, all content items, typed values, nullable confidence, and recursive fields. The source document and complete raw service response are not persisted. A completed result is held only in the current Blazor circuit until saved; it is lost if that circuit ends. A failed save retains the same snapshot for a storage-only retry and does not resubmit analysis.

## Monitoring and operational limitations

When configured, Application Insights records operational requests and dependencies. Request trace/span IDs are added to log scopes. The application does not instrument document bodies, extracted values, or analyzer JSON, and SDK request/response content logging is disabled. Monitoring resources do not imply that alerts, dashboards, live-service readiness, or access controls have been configured.

Model/deployment compatibility, regional availability, quota, role assignments, analyzer `supportedModels`, and actual inference readiness must be checked for the approved target. No Azure resource or live deployment has been validated by this documentation step. Foundry model deployment, analysis requests, App Service, storage, and monitoring can incur charges.

## Provisioning and deployment

Infrastructure and both documented application-deployment paths are in [infra/README.md](infra/README.md). It covers AZD and Azure CLI provisioning, the shared defaults bootstrap, Web deployment, local-only validation, troubleshooting, costs, and scoped cleanup. They are documentation paths only; no provisioning, bootstrap, deployment, or paid analysis is authorized or claimed here.

The defaults bootstrap is blocking: do not deploy the Web App unless provisioning succeeded and defaults were verified. A partial bootstrap can leave resource defaults changed; follow the infrastructure guide to reconcile them before proceeding.
