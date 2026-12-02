# DocAlchemy.Core

The framework-independent domain and contract library. It has no Azure SDK or ASP.NET Core dependency.

## Contracts and models

- `IAnalyzerService` defines asynchronous analyzer list, get, create, and delete operations. Create receives the caller-supplied ID separately from the original JSON body; implementations must not replace an existing analyzer.
- `IDocumentAnalysisService` analyzes a `DocumentAnalysisRequest` and returns an immutable `AnalysisResult`. The caller owns the input stream.
- `IAnalysisResultStore` persists a completed result and returns an opaque `AnalysisStorageReference`, not a public URL.
- `AnalyzerMetadata` carries service metadata, supported operations, mutability, modality, and whether confidence may be unavailable.
- `AnalysisResult` records schema version, stable analysis ID, analyzer ID, captured confidence threshold, UTC completion time, and every `AnalysisContent`. Empty content/field collections are valid.
- `ExtractedField` preserves its service type discriminator, cloned `JsonElement` value, nullable confidence, path, and recursive children. Unknown types and explicit JSON null values remain representable.
- `ConfidenceThreshold` validates finite `[0, 1]` values and applies a strict-less-than warning rule. Missing confidence never warns.
- `FieldPath` makes nested property and array segments unambiguous and applies RFC 6901 escaping (`~` to `~0`, `/` to `~1`).
- `AnalysisJson` serializes and deserializes the camel-case schema-version-1 result contract, including null confidence values.

```mermaid
classDiagram
    class IAnalyzerService
    class IDocumentAnalysisService
    class IAnalysisResultStore
    class AnalyzerMetadata
    class DocumentAnalysisRequest
    class AnalysisResult
    class AnalysisContent
    class ExtractedField
    IDocumentAnalysisService ..> DocumentAnalysisRequest
    IDocumentAnalysisService ..> AnalysisResult
    IAnalysisResultStore ..> AnalysisResult
    AnalysisResult o-- AnalysisContent
    AnalysisContent o-- ExtractedField
    ExtractedField o-- ExtractedField
    IAnalyzerService ..> AnalyzerMetadata
```

## Usage and dependencies

This library is consumed by the Content Understanding, Storage, and Web projects. It has no service configuration or credentials. Keep service-specific clients, configuration, and transport concerns in their adapters.

Run its tests:

```powershell
dotnet test tests\DocAlchemy.Core.Tests\DocAlchemy.Core.Tests.csproj
```
