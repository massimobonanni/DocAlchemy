# DocAlchemy.ContentUnderstanding.Tests

xUnit tests for the Content Understanding adapter. Tests use in-process HTTP handlers and synthetic service responses; they do not authenticate to or call Azure.

- `AnalyzerServiceTests` covers unchanged analyzer create bodies, replacement prevention, request validation, duplicate conflicts, pagination, confidence inheritance/overrides, missing analyzers, built-in delete protection, long-running operations, cancellation, and surfaced errors.
- `DocumentAnalysisServiceTests` covers raw binary submission exactly once, actual stream/upload boundaries, recursive field mapping, all typed values, multiple and empty content items, nulls, malformed output, polling/throttling, timeout, cancellation, and non-retry/non-redirect behavior for submissions.

Run from the repository root:

```powershell
dotnet test tests\DocAlchemy.ContentUnderstanding.Tests\DocAlchemy.ContentUnderstanding.Tests.csproj
```
