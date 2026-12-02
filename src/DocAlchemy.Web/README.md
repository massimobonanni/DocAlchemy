# DocAlchemy.Web

The .NET 10 Blazor Web App using Interactive Server rendering. It composes Core contracts, Content Understanding and Blob adapters, validated options, and optional Application Insights telemetry.

## Pages and workflow

- `/` introduces the demo.
- `/analyzers` lists analyzer metadata and supports refresh, analyzer creation from JSON, and deletion only for mutable analyzers that advertise the `delete` operation. Creation takes an ID separately from a JSON object containing `baseAnalyzerId`; the JSON is validated and sent unchanged. The UI confirms deletion by requiring the exact analyzer ID.
- `/analyze` filters to document/image analyzers that support analysis, validates one upload, submits it to Content Understanding, renders the normalized response, and saves the result. It does not save the source document.

The allowed extensions are PDF, DOCX, TXT, MD, JPG/JPEG, PNG, BMP, TIF/TIFF, HEIF, and HEIC. The page maps these to server-selected canonical MIME types and validates declared types, nonempty content, and the configured upload limit. The adapter independently measures actual bytes. The default is 20 MiB; service format-specific limits and analyzer/model compatibility still apply.

`AnalysisResults`, `FieldResult`, and `ConfidenceIndicator` render recursive typed values and their confidence without interpreting extracted text as HTML. A warning appears only for confidence strictly below the captured threshold; absent confidence displays “Not available.” Missing confidence is possible on successful service results. Empty results and empty field sets are valid.

After analysis, the selected analyzer and threshold remain part of the immutable `AnalysisResult`. A successful save stores only normalized result JSON. On save failure, the exact snapshot remains in the current circuit for a storage-only retry; another analysis is disabled until saved. If the circuit ends or reconnects as a new circuit before saving, the in-memory result is lost.

The UI has status/empty/error states, keyboard focus, a skip link, visible labels (not color alone), and encoded dynamic content. It has no authentication or authorization. If deployed without an external access control, any reachable user can manage analyzers and trigger billable requests; restrict the demo before public exposure.

## Composition

`Program.cs` registers `AddDocAlchemyConfiguration`, `AddDocAlchemyContentUnderstanding`, and `AddDocAlchemyStorage`, then maps the interactive Razor components. The Azure client registrations are singletons and client construction itself makes no service request. `DocAlchemyOptionsValidator` rejects invalid analysis/upload values at startup. Application Insights is registered only when `APPLICATIONINSIGHTS_CONNECTION_STRING` is nonempty.

```mermaid
classDiagram
    class Program
    class IAnalyzerService
    class IDocumentAnalysisService
    class IAnalysisResultStore
    class AnalyzersPage
    class AnalyzePage
    class AnalysisResults
    class ConfidenceIndicator
    Program ..> IAnalyzerService
    Program ..> IDocumentAnalysisService
    Program ..> IAnalysisResultStore
    AnalyzersPage ..> IAnalyzerService
    AnalyzePage ..> IAnalyzerService
    AnalyzePage ..> IDocumentAnalysisService
    AnalyzePage ..> IAnalysisResultStore
    AnalyzePage ..> AnalysisResults
    AnalysisResults ..> ConfidenceIndicator
```

## Configuration

All settings are validated at startup. Endpoint validation is syntactic; it does not prove service reachability, authorization, model readiness, or resource compatibility. App Service settings use `__` in place of `:` for nested configuration keys.

| Setting | Required | Default / validation |
| --- | --- | --- |
| `ContentUnderstanding:Endpoint` | Yes | Absolute HTTPS endpoint; no user info, query, or fragment. |
| `ContentUnderstanding:AuthenticationMode` | No | `ManagedIdentity`; alternatively `ApiKey`. |
| `ContentUnderstanding:ApiKey` | API-key mode only | Required for `ApiKey`; rejected in identity mode. |
| Content Understanding API version | Fixed | GA `2025-11-01`. |
| `Storage:BlobServiceEndpoint` | Yes | Absolute HTTPS Blob service endpoint. |
| `Storage:ContainerName` | Yes | Valid lowercase Azure Blob container name. |
| `Storage:AuthenticationMode` | No | `ManagedIdentity`; alternatively `AccountKey`. |
| `Storage:AccountName` / `Storage:AccountKey` | Account-key mode only | Both required for `AccountKey`; rejected in identity mode. |
| `Analysis:ConfidenceThreshold` | No | `0.80`; finite and in `[0, 1]`. |
| `Analysis:OperationTimeout` | No | `00:10:00`; positive and at most `02:00:00`. |
| `Analysis:PollInterval` | No | `00:00:02`; positive and no greater than the timeout. |
| `Uploads:MaxDocumentBytes` | No | `20971520`; positive and at most `200000000`. |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | No | Enables Application Insights when nonempty. |

`ManagedIdentity` uses `DefaultAzureCredential` (managed identity in Azure and the configured developer credential chain locally). `ApiKey` and `AccountKey` are separate explicit modes. The selected mode never falls back to another credential type.

For local key-mode development, set secrets in the Web project's user-secrets store, never in source control:

```powershell
dotnet user-secrets set "ContentUnderstanding:Endpoint" "https://<resource>.services.ai.azure.com" --project src\DocAlchemy.Web
dotnet user-secrets set "ContentUnderstanding:AuthenticationMode" "ApiKey" --project src\DocAlchemy.Web
dotnet user-secrets set "ContentUnderstanding:ApiKey" "<content-understanding-key>" --project src\DocAlchemy.Web
```

For Blob `AccountKey` mode, set `Storage:BlobServiceEndpoint`, `Storage:ContainerName`, `Storage:AuthenticationMode` to `AccountKey`, `Storage:AccountName`, and `Storage:AccountKey` using the same user-secrets command. Do not configure unused key settings in identity mode. For local identity mode, use a supported developer credential with the required data-plane roles.

## Run and test

From the repository root:

```powershell
dotnet build src\DocAlchemy.Web\DocAlchemy.Web.csproj
dotnet test tests\DocAlchemy.Web.Tests\DocAlchemy.Web.Tests.csproj
dotnet run --project src\DocAlchemy.Web\DocAlchemy.Web.csproj
```

The host requires syntactically valid Content Understanding and Blob endpoints plus a container name even for a UI-only run. The home shell makes no service call; opening `/analyzers` and `/analyze` loads analyzer metadata. Use synthetic noncredential settings for shell-only visual checks, and do not submit real requests unless the configured services and authorization are intentional.

`AzureClientCompositionTests` checks startup validation and credential selection. bUnit tests cover analyzer management, upload limits and rejection, save retry without a second analysis, recursive result rendering, confidence boundaries, accessible status, and circuit cancellation. Tests use in-memory services and do not call Azure.

## Telemetry and safe operation

When configured, Application Insights records operational requests and dependencies. Trace and span IDs are included in logging scopes. SDK content logging is disabled; the application does not instrument document bodies, analyzer JSON, or extracted values. Do not log keys, raw service payloads, or sensitive configuration.

The infrastructure guide at [infra/README.md](../../infra/README.md) documents the Web App settings, scoped roles, AZD and Azure CLI provisioning/bootstrap/application-deployment paths, validation, and operational caveats. Local configuration does not prove live role assignments, service availability, quota, analyzer compatibility, or inference readiness.
