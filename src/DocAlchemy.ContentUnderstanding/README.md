# DocAlchemy.ContentUnderstanding

The Azure AI Content Understanding adapter. It references `DocAlchemy.Core`, registers the SDK client, and implements analyzer management and binary document analysis.

## Main components

- `ContentUnderstandingServiceCollectionExtensions.AddDocAlchemyContentUnderstanding` binds and validates options, then registers singleton `ContentUnderstandingClient`, `IAnalyzerService`, and `IDocumentAnalysisService` implementations.
- `AnalyzerService` pages through analyzer metadata; gets, creates, and deletes analyzers; prevents replacement and built-in deletion; and polls create operations with cancellation and timeout bounds.
- `DocumentAnalysisService` validates actual stream length, sends one raw binary `:analyzeBinary` submission, polls the long-running operation, and maps its completed result. It leaves the caller's stream open.
- `AnalysisResultMapper` validates the response envelope and recursive field shapes, preserves all document content items, typed values, nulls, confidence, and unknown valid field nodes, and rejects malformed/unsupported data explicitly.
- `AnalysisRetryPolicy` bounds retries and honors throttling for safe requests and polling. It does not retry or follow redirects for binary analysis POST submissions, whose outcome can be uncertain.
- `AnalysisSubmissionException` distinguishes analysis-submission failures; after an uncertain submission or polling failure, callers must not automatically resubmit paid analysis.

## Configuration

The Web host also validates the shared `Analysis` and `Uploads` settings. Values below are supplied through .NET configuration, normally from the Web project.

| Setting | Default / validation |
| --- | --- |
| `ContentUnderstanding:Endpoint` | Required absolute HTTPS resource endpoint; no user info, query, or fragment. |
| `ContentUnderstanding:AuthenticationMode` | `ManagedIdentity` or `ApiKey`; default `ManagedIdentity`. |
| `ContentUnderstanding:ApiKey` | Required only in `ApiKey` mode; rejected in identity mode. |
| Content Understanding API version | Fixed to GA `2025-11-01`. |
| `Analysis:OperationTimeout` | `00:10:00`; greater than zero and at most two hours. |
| `Analysis:PollInterval` | `00:00:02`; greater than zero and no greater than the timeout. |
| `Uploads:MaxDocumentBytes` | `20,971,520`; greater than zero and at most `200,000,000`. |

`ManagedIdentity` uses `DefaultAzureCredential` (managed identity in Azure or a supported developer identity locally). `ApiKey` uses only the configured key. Modes do not fall back to each other. Client construction does not contact Azure. SDK request/response content logging is disabled.

## Analyzer and response behavior

Analyzer creation requires a 1-64 character service-valid ID and an original JSON object containing `baseAnalyzerId`; a body-level `analyzerId` is rejected. JSON is validated but passed through unchanged, and replacement is disabled. Listing consumes every page and maps modality, status, read-only state, supported operations, and a confidence-availability warning. A missing analyzer returns `null` only for `GetAsync`; other service errors propagate.

Confidence availability is inferred from analyzer-level `estimateFieldSourceAndConfidence` and field-level overrides, including nested fields and array item definitions. Analyzer definitions are not changed. Document analysis buffers and measures the stream before submission, rejects empty/oversized input, preserves caller cancellation separately from operation timeout, and uses the server-selected MIME type.

Known service field types are string, date, time, number, integer, boolean, array, object, and JSON. Recursive array/object paths and child confidence are preserved. Missing fields are a valid empty collection; missing confidence and explicit null values remain null. Unknown valid field types are retained as opaque JSON. Malformed structures, duplicate properties, invalid confidence, and non-document content kinds fail explicitly. The mapped snapshot does not retain the complete raw service response.

## Tests

The transport-isolated xUnit tests use an in-process HTTP handler; they do not call Azure.

```powershell
dotnet test tests\DocAlchemy.ContentUnderstanding.Tests\DocAlchemy.ContentUnderstanding.Tests.csproj
```

`AnalyzerServiceTests` covers unchanged create bodies, no replacement, pagination, confidence inference, built-in protection, polling, cancellation, and surfaced errors. `DocumentAnalysisServiceTests` covers single-submission semantics, actual byte limits, recursive typed mapping, empty results, malformed responses, throttled polling, cancellation, and timeout.
