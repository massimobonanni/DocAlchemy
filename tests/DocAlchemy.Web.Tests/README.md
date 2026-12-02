# DocAlchemy.Web.Tests

xUnit and bUnit tests for Web configuration, component behavior, and adapter composition. They use synthetic configuration and in-memory service doubles; they do not make Azure requests.

- `AzureClientCompositionTests` checks validated defaults, independent identity/key modes, required endpoints, endpoint/container validation, fixed GA API version, upload and operation bounds, and that failures do not expose credentials.
- `AnalyzerManagementTests` checks loading/empty/error states, metadata, unchanged JSON import, ID/JSON/size validation, confidence warnings, duplicate-submission protection, delete confirmation/protection, refresh, and service failures.
- `AnalysisWorkflowTests` checks analyzer filtering, the configured exact upload boundary, rejection before analysis, same-snapshot storage retry without repeating analysis, and cancellation on circuit disposal.
- `AnalysisResultsTests` checks strict confidence boundaries, missing confidence, recursive/multiple/empty results, null values, and encoded content.
- `StatusMessageTests` checks accessible status announcements, visible labels, and encoded error text.

Run from the repository root:

```powershell
dotnet test tests\DocAlchemy.Web.Tests\DocAlchemy.Web.Tests.csproj
```
