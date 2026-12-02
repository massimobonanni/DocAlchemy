# DocAlchemy.Storage.Tests

xUnit tests for `BlobAnalysisResultStore` using an in-process HTTP handler. No Azure credentials or live Storage account are used.

`BlobAnalysisResultStoreTests` verifies schema-preserving JSON upload, the private-container request contract, stable blob naming, idempotent repeated saves, recovery after a lost upload response, explicit conflicting-payload failures, and surfaced storage failures.

Run from the repository root:

```powershell
dotnet test tests\DocAlchemy.Storage.Tests\DocAlchemy.Storage.Tests.csproj
```
