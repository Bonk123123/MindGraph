# MindGraph — Architecture Rules

## Architecture

The project follows Feature-first Clean Architecture and Domain-Driven Design.

Each feature represents a bounded context and contains four layers:

- domain
- application
- infrastructure
- presentation

## Dependency Rules

- Domain must remain pure Dart.
- Domain must not depend on Flutter, Riverpod, Dio, DTOs or infrastructure.
- Application depends on domain.
- Infrastructure implements domain repository interfaces.
- Presentation communicates with application use cases.
- Dependency injection is configured in the app layer.
- Cross-context orchestration belongs to app/workflows.

## Domain Rules

- Use entities for objects with identity.
- Use value objects for domain values and invariants.
- Keep business rules inside the domain.
- Repository interfaces must use domain models.
- Do not expose DTOs or HTTP responses outside infrastructure.

## Infrastructure Rules

- All HTTP requests belong to data sources.
- DTOs represent external API contracts.
- Use explicit mappers between DTOs and domain models.
- Convert infrastructure exceptions into application-level failures.

## Presentation Rules

- Use Riverpod for state management.
- Controllers must not call data sources directly.
- Widgets must not contain business logic.
- Graph rendering, coordinates and animations belong to presentation.

## MindGraph Specific Rules

- AI processing, embedding generation and clustering belong to the backend.
- Entry processing is asynchronous.
- The frontend consumes processing status and generated results.
- Semantic graph models must be separated from visual graph models.
- Features must not import another feature's internal presentation or infrastructure components.

## Quality Requirements

- Do not introduce circular dependencies.
- Do not create abstractions without a clear responsibility.
- Preserve existing API contracts unless explicitly instructed otherwise.
- Add tests for domain rules, use cases and controllers.
- Run dart format, flutter analyze and flutter test after implementation.