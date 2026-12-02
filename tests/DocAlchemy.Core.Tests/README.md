# DocAlchemy.Core.Tests

xUnit tests for the Azure-independent domain contracts.

- `ArchitectureTests` ensures the Core assembly does not reference Azure SDK or ASP.NET Core assemblies.
- `AnalysisContractTests` verifies strict confidence threshold boundaries and invalid values, RFC 6901 field path escaping, typed/nested result JSON round trips, null confidence, unknown field types, and result timestamp/index invariants.

Run from the repository root:

```powershell
dotnet test tests\DocAlchemy.Core.Tests\DocAlchemy.Core.Tests.csproj
```
