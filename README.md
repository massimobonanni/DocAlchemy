# DocAlchemy

DocAlchemy is an interactive demo that showcases how Azure AI Content Understanding transforms unstructured documents into meaningful, structured data. Create custom analyzers from JSON definitions, upload a document, and explore extracted fields alongside their confidence scores.

## Repository structure

- `src/DocAlchemy.Core` contains service contracts and domain models.
- `src/DocAlchemy.ContentUnderstanding` contains the Content Understanding adapter.
- `src/DocAlchemy.Storage` contains the Blob Storage adapter.
- `src/DocAlchemy.Web` is the Interactive Server web application.
- `tests/DocAlchemy.Core.Tests` contains tests for Core.
- `tests/DocAlchemy.Storage.Tests` contains tests for Blob Storage.
- `tests/DocAlchemy.Web.Tests` contains tests for the web application.
- `tests/DocAlchemy.ContentUnderstanding.Tests` contains tests for Content Understanding.

The projects are scaffolds; application and Azure service behavior will be added in later implementation steps.

## Local checks

The web app requires both Azure service endpoints and the Blob container name at startup. See [the Web project README](src/DocAlchemy.Web/README.md) for all settings and credential modes. No Azure service calls are made until an operation is invoked.

```powershell
dotnet build DocAlchemy.slnx
dotnet test DocAlchemy.slnx
dotnet run --project src/DocAlchemy.Web
```

## Deployment tooling

See the [infrastructure README](infra/README.md#shared-azd--azure-cli-bootstrap)
for the single Web service's AZD packaging and the shared, idempotent
Content Understanding defaults bootstrap used by both AZD and Azure CLI.
Cloud provisioning and deployment require the later plan steps' authorization.
