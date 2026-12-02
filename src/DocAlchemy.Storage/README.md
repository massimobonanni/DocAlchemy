# DocAlchemy.Storage

The Azure Blob Storage adapter for `IAnalysisResultStore`. It references `DocAlchemy.Core` and owns the validated Blob client registration.

## Components and behavior

- `StorageServiceCollectionExtensions.AddDocAlchemyStorage` binds and validates storage settings and registers a singleton `BlobServiceClient` and `IAnalysisResultStore`.
- `BlobAnalysisResultStore` serializes the immutable Core snapshot with `AnalysisJson`, uploads UTF-8 JSON with `application/json`, and names each blob `<analysis-id>.json`.
- Uploads use conditional creation. If a retry finds an existing blob with the same analysis ID, the stored bytes are compared with the requested payload. Matching content succeeds (including a lost prior response); conflicting content fails explicitly.
- `AnalysisStorageReference` contains only the opaque blob name; it is not a URL or SAS token.

The configured results container must already exist and must not allow anonymous access. The adapter does not create containers or change access policies. Authorization, missing-container, and other storage errors propagate to the caller.

## Configuration and credentials

| Setting | Contract |
| --- | --- |
| `Storage:BlobServiceEndpoint` | Required absolute HTTPS Blob service endpoint. |
| `Storage:ContainerName` | Required valid lowercase container name; container already exists. |
| `Storage:AuthenticationMode` | `ManagedIdentity` (default) or `AccountKey`. |
| `Storage:AccountName` | Required only in `AccountKey` mode. |
| `Storage:AccountKey` | Required only in `AccountKey` mode; valid base64 key. |

`ManagedIdentity` uses `DefaultAzureCredential`; assign `Storage Blob Data Contributor` at the results-container scope in Azure. `AccountKey` uses only the supplied account name and key. Credentials are not fallback alternatives. The Bicep deployment uses managed identity for the Web App; account-key mode is available for explicitly configured local use. Client construction does not contact Azure. SDK retries are bounded and request/response content logging is disabled.

## Tests

The in-process HTTP-handler tests make no Azure requests:

```powershell
dotnet test tests\DocAlchemy.Storage.Tests\DocAlchemy.Storage.Tests.csproj
```

`BlobAnalysisResultStoreTests` checks full-snapshot JSON, private-container request semantics, idempotent saves, lost upload responses, retries, surfaced storage failures, and conflicting payloads for a reused ID.
