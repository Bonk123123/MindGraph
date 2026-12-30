# MindGraph app integration verification

The supplied independent run resolved dependencies and reported no analysis
issues. The full Flutter test suite finished with **305 passes and 0 failures**.
The widget suite runs the shared journeys in `app_journeys.dart` through
`test/widget_test.dart`.

| Feature | Independent run |
| --- | --- |
| Identity | Registration, protected redirects and logout passed. Restoration preserved the intended search route. Local invalidation cleared Ada's saved session, and Ben signed in with a distinct session and returned to search. |
| Journal | Creation, polling via `GET /entries/{id}`, editing, processing and deletion passed. |
| Cognition | Search, review, deletion, loading generated thoughts and isolation between accounts passed. |
| Clusters | Member navigation, refresh after confirmed changes and processing, and lazy loading passed. |
| Mind map | Both node types opened their details. Graph refresh after a confirmed edit and removal after journal deletion passed. Unopened views issued zero `GET /graph` requests. |
| Profile | Password change, account deletion, session removal and a fresh `GET /users/me` after signing back in passed. |
| App shell | The Russian locale and rejection of external return URLs passed. |

Both orderings of processing and review confirmation passed. Each made one
review request, two thoughts reads and three reads per insight view. The
accepted review and newly generated thought were both visible after reload.

The revised search isolation journey passed in `test/widget_test.dart` under
the name `restoration protects search and late results stay with their owner`.
After tapping Search, the test
used `pump(Duration.zero)` to run Dio's dispatch timer and confirmed that
Ada's `herbs` request was pending. Ben started with an empty search field
and submitted `trees` using the keyboard's search action. The test verified
exactly two `POST /search` requests with the expected queries and authorization
headers. When Ada's response arrived, Ben's session remained active and
`Grow herbs` stayed hidden. The search field still contained `trees` and
the page still showed `No matching thoughts`.

The tests use the production app, controllers, repositories, data sources and
JSON transport. They substitute an in-memory session store and a controlled
HTTP adapter. Feature-level identity tests cover the authenticated client's
token rotation and replay separately.

The map composer sends an entry through `POST /entries`. The new entry appears
in the list immediately, and the two tabs share the same status updates.
The tests cover failed submission with a retained draft, keyboard insets,
processing on the first detail read, retry after a failed read, and returning
to a pending entry after viewing another entry. Only the completed entry
triggers a graph refresh. The list and graph each maintain their own controls.

Both manual refresh journeys passed in the independent run.

- `manual refresh observes completion before the next poll` checks that each
  tap reads the entry and its thoughts once. The first tap shows the generated
  thought and refreshes both open views. The second adds no insight requests.
- `retry after a failed thoughts refresh observes completion` returns a
  processed entry followed by a 503 from the thoughts endpoint. The test
  checks that the error leaves both insight request counts unchanged. Retry
  shows the generated thought and refreshes the cluster list and graph once
  each. Both views show Gardening when the user returns to them.

The follow-up review found that leaving the thoughts page during a write could
leave the cluster list and graph stale. All six journeys passed in the supplied run.

| Journey | Result | Verified checks |
| --- | --- | --- |
| Confirmed review after Back | Passed | The thoughts page closed before the response. Both views refreshed once on confirmation and showed Gardening. |
| Confirmed deletion after Back | Passed | Both views refreshed once on confirmation and showed their empty states. |
| Failed review after Back | Passed | A 503 left both views in their original state with one read each. |
| Failed deletion after Back | Passed | A 503 preserved Gardening in both views with one read each. |
| Reopening thoughts during a review | Passed | The page showed Pending before the response and Accepted afterward. There was one thoughts list read, one review request and one refresh of each insight view. |
| Late review after switching accounts | Passed | Ben's session, graph, cluster list and request counts stayed intact after Ada's response arrived. |

## First status poll after loading pending thoughts

The independent review found that a 503 on the first status poll could leave
extraction queued indefinitely. The new journey
`a 503 on the first thoughts status poll retries automatically` passed.

| Feature | Checks in the new journey |
| --- | --- |
| Journal | The source read returns pending. The separate status poll returns 503. The next poll observes completion, and the final source read brings the total to four. |
| Cognition | The queued label stays visible after the 503. The second thoughts read shows Grow herbs and clears the label without manual refresh. |
| Clusters | The list refreshes once after completion and shows Gardening on return. |
| Mind map | The graph refreshes once after completion and shows the Gardening node on return. |

The test advances the clock by two more polling intervals and checks that
entry and thoughts requests have stopped.

The widget suite runs the shared app journeys with controlled responses.
The separate device runner is `integration_test/app_journeys_test.dart`.
