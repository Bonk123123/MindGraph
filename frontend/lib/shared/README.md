# Flutter foundation

## Feature composition

Keep each feature under `lib/features/<feature>/` with pure Dart entities,
value objects, and repository interfaces in `domain/`, use cases in
`application/`, API data sources, DTOs, mappers, and repository implementations
in `infrastructure/`, and Riverpod controllers and widgets in `presentation/`.
Keep generated Freezed models beside their sources when a feature benefits from
generated equality, unions, or copy methods.

Add one `lib/app/di/<feature>_providers.dart` file for each feature. Declare
providers there to assemble data sources, repository implementations, use cases,
and controllers. Controller classes live in the feature's presentation layer and
receive use cases through their constructors. Widgets watch the controller
provider in the feature's DI file. Keep Riverpod and DTOs out of domain and
application. Use provider overrides in a `ProviderScope` or `ProviderContainer`
for tests.

Watch `dioProvider` in the feature DI file and pass the client into the data
source constructor. Use the existing
`--dart-define=API_BASE_URL=...` setting and pass root-relative unversioned
API paths. Pass structured JSON as the body and set `authenticated: true` for
protected operations. An Android emulator debug build can reach a host-local Go
API with `--dart-define=API_BASE_URL=http://10.0.2.2:8080`. Use development
credentials and sample journal content on local HTTP.
On web, serve the unversioned API routes through the app origin or a same-origin
reverse proxy unless the deployment supplies cross-origin support for the API.

The app composition root can override
`accessTokenReaderProvider` with the session feature's token reader. Use
`CancelToken` within infrastructure and call `cancel()` without a reason.
Translate typed `Failure` values into feature failures at the repository
boundary and use localized messages for those failures. Keep credentials and
journal content in request bodies or the Bearer header as appropriate. Keep
telemetry free of request and response payloads, headers, and query strings.

Use a bounded viewport for `AppForm`, such as the body of a keyboard-resizing
`Scaffold` or an `Expanded` child, so fields and submit controls can scroll
together.

## Feature localization

Keep feature strings and a feature-specific `LocalizationsDelegate<T>` in
`lib/features/<feature>/presentation/l10n/`. Support `Locale('en')` and
`Locale('ru')` by language code. At the feature route boundary, wrap the page
with `Localizations.override(context: context, delegates: [FeatureStrings.delegate], child: ...)`.
The subtree inherits the active app locale and app/Material delegates. Its
widgets look up strings with `Localizations.of<FeatureStrings>(context, FeatureStrings)`.
Use an inner `Builder` if a route needs to read strings while constructing its
page. Put feature strings in that subtree and pass localized labels to shared
widgets. Test the subtree under both app locales.
