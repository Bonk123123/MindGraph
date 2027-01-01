# MindGraph

## Архитектура

- `cmd/api` и `cmd/worker` запускают процессы. `internal/bootstrap` собирает зависимости, настраивает маршруты и связывает сценарии в транзакциях PostgreSQL.
- `internal/modules` содержит Accounts, Journal, Thinking, Clustering и модуль чтения Graph. Между модулями передаются прикладные контракты. Доменные модели и реализации репозиториев принадлежат своим модулям.
- `internal/platform` содержит общие технические клиенты и `workerpool`. Thinking владеет долговечной очередью и вызывает сценарий Clustering через контракт. Graph формирует модель чтения для HTTP и сохранённых снимков.
- `go test ./...` проверяет границы слоёв, зависимости модулей и API. Для запуска тестов с PostgreSQL задайте `MINDGRAPH_TEST_DATABASE_URL` с адресом отдельной тестовой базы с pgvector и применёнными миграциями.

## Извлечение мыслей из записей

Для воркера нужны Go 1.26 или новее, PostgreSQL с миграциями проекта и доступ к Gemini API. Docker Compose применяет миграции при создании пустого тома. Для существующей базы примените оставшиеся миграции до `015_use_gemini.sql` включительно.

По умолчанию воркер использует Gemini. Модель `gemini-3.5-flash-lite` извлекает мысли и анализирует темы кластеров. Модель `gemini-embedding-2` создаёт векторы из 768 чисел для мыслей и поисковых запросов. Воркер передаёт Google тексты записей и мыслей, API передаёт запросы гибридного поиска.

Задайте `GEMINI_API_KEY` в окружении обоих процессов. Приложение читает переменные из окружения процесса. Для локального запуска в PowerShell из каталога `backend` задайте параметры в каждом терминале.

```powershell
$env:DATABASE_URL = 'postgres://mindgraph:mindgraph@127.0.0.1:5432/mindgraph?sslmode=disable'
$env:GEMINI_API_KEY = Read-Host 'Gemini API key' -MaskInput
```

Запустите `go run ./cmd/api` в одном терминале и `go run ./cmd/worker` в другом. На сервере передайте ключ через настройки окружения сервисов.

При развёртывании одного сервиса из `backend/Dockerfile` контейнер запускает API и обработчик очереди в одном процессе. Укажите `DATABASE_URL` и `GEMINI_API_KEY` в окружении контейнера. Для отдельного воркера задайте `RUN_WORKER=false` в контейнере API и запустите `cmd/worker` с тем же адресом базы и ключом.

После запуска проверьте в логах строку `worker config loaded` с `provider=gemini`. Если задачи остаются в `pending` с `attempts=0`, проверьте запуск воркера, ошибки загрузки конфигурации и наличие миграции 015. Воркер забирает ожидающие задачи автоматически.

Воркер создаёт один эмбеддинг из заголовка и текста каждой извлечённой мысли. Мысли со статусом `pending` и их векторы в таблице `thought_embeddings` сохраняются одной транзакцией. Эмбеддинги создаются при обработке задач извлечения.

При смене провайдера старые векторы сохраняются. Гибридный поиск находит такие мысли по совпадениям в заголовке и тексте. Для семантического сравнения с новыми мыслями требуется пересчёт старых векторов той же моделью.

Для новых эмбеддингов воркер ищет мысли того же пользователя с эмбеддингами той же модели и размерности. При косинусном сходстве от `0.75` по умолчанию он сохраняет связи в таблице `relations` в той же транзакции. Связи двусторонние, по умолчанию до 12 на мысль. Более сильная связь может вытеснить более слабую.

Воркер сравнивает эмбеддинг мысли с центроидами кластеров того же пользователя, модели и размерности. При сходстве от `0.75` по умолчанию мысль попадает в ближайший кластер, и его центроид пересчитывается. В остальных случаях воркер ищет мысли без кластера со сходством от `0.70` по умолчанию. Если набралось достаточно мыслей вместе с текущей (три по умолчанию), модель оценивает их общую тему вне транзакции. При сохранении прикладной сценарий сверяет версию записи, аренду задачи и состав кандидатов. При ошибке воркер планирует повтор с задержкой либо отмечает задачу как исчерпавшую попытки. Статус записи обновляется в PostgreSQL в той же транзакции, что и статус задачи её текущей версии.

После кластеризации воркер сохраняет снимок графа пользователя в `graph_snapshots` в той же транзакции. `GET /graph` возвращает узлы мыслей и кластеров с координатами `position.x` и `position.y`, а также рёбра семантических связей и принадлежности к кластеру. Ручные изменения мыслей, кластеров и связей через API тоже обновляют снимок. Для существующего аккаунта без снимка первый запрос графа построит и сохранит его из уже обработанных данных.

При изменении заголовка или текста мысли API удаляет устаревший эмбеддинг, принадлежность к кластеру и автоматически созданные связи. Ручные связи и связи, созданные до миграции учёта происхождения, сохраняются.

## Версионируемый конфиг

В `runtime_configs` каждая строка хранит полный документ `config` типа JSONB, автоматически назначаемую `version` и `created_at`. [Миграция 013](migrations/013_create_runtime_configs.sql) создаёт начальный документ. [Миграция 014](migrations/014_add_graph_position_jitter.sql) добавляет настройку смещения мыслей.

- `graph` управляет расстояниями на карте. Сервер размещает мысли рядом с ближайшими по смыслу соседями, учитывая косинусное сходство эмбеддингов, связи и принадлежность к кластеру. Для мыслей без эмбеддинга он также учитывает общие слова в заголовке и тексте. `node_spacing` задаёт базовое расстояние, `group_gap` увеличивает его для менее похожих мыслей, а `row_width` ограничивает ширину размещения отдельных групп. `position_jitter` задаёт дополнительное смещение по каждой оси в долях от `node_spacing`. По умолчанию это `0.12`, допустимы значения от `0` до `0.25`. При изменении настроек следующий `GET /graph` пересчитает автоматические координаты и сохранит закреплённые позиции.
- `clustering` и `relations` задают пороги сходства, минимальный размер кластера и лимит связей. Правила применяются к последующей обработке и операциям со связями. Публикация конфига сама по себе не запускает обработку исторических записей.
- `analysis` задаёт провайдера, модели, максимальное число извлечённых мыслей и лимиты генерации. [Миграция 015](migrations/015_use_gemini.sql) публикует новую версию с `provider: gemini` для установок с Ollama. Идентификаторы моделей задают поля `gemini_model` и `gemini_embedding_model`. Для установки с OpenAI сменить провайдера можно публикацией новой версии конфига.
- `worker` задаёт параллелизм, частоту опроса, таймауты, аренду задания и повторы. Воркер применяет изменения при следующем опросе очереди. Максимум попыток фиксируется при создании задания.
- `sessions` задаёт сроки действия новых и обновляемых токенов в секундах.

Чтобы изменить параметр без перезапуска, вставьте новую версию. Например, увеличьте расстояние между узлами с 180 до 240:

```sql
INSERT INTO runtime_configs (config)
SELECT jsonb_set(config, '{graph,node_spacing}', '240'::jsonb)
FROM runtime_configs
ORDER BY version DESC
LIMIT 1
RETURNING version;
```

Для отката скопируйте документ нужной версии в новую строку. API и воркер выбирают конфиг с наибольшей корректной версией. Если документ не проходит проверку полей и диапазонов, используется предыдущая корректная версия, а воркер пишет причину в журнал.

Для PostgreSQL и HTTP используются `DATABASE_URL` и `HTTP_ADDR`. Для переключения на OpenAI задайте `OPENAI_API_KEY` в окружении API и воркера и опубликуйте конфиг с `analysis.provider` равным `openai`. Для Ollama выберите `ollama` и укажите адрес и модели в разделе `analysis`.


## Регистрация и тестовая запись через API

Для существующей базы выполните только команды для ещё не применённых миграций.

```powershell
Get-Content migrations/005_create_users_and_sessions.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/006_create_user_settings.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/007_create_thought_embeddings.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/008_create_relations.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/009_create_clusters.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/010_create_graph_snapshots.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/011_track_generated_relations.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/012_sync_entry_processing_status.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/013_create_runtime_configs.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/014_add_graph_position_jitter.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
Get-Content migrations/015_use_gemini.sql -Raw |
  docker compose exec -T postgres psql -U mindgraph -d mindgraph -v ON_ERROR_STOP=1
```

Запустите API и воркер с одним `DATABASE_URL`. Зарегистрируйте тестового пользователя и отправьте запись.

```powershell
$api = 'http://127.0.0.1:8080'
$email = "tester-$([guid]::NewGuid())@example.com"
$password = 'LocalTest!' + [guid]::NewGuid()
$registration = @{ username = 'Tester'; email = $email; password = $password } | ConvertTo-Json
$session = Invoke-RestMethod -Method Post -Uri "$api/auth/register" -ContentType 'application/json' -Body $registration
$headers = @{ Authorization = "Bearer $($session.access_token)" }
$entry = Invoke-RestMethod -Method Post -Uri "$api/entries" -Headers $headers -ContentType 'application/json' -Body '{"content":"I plan to start learning Go tomorrow."}'
Invoke-RestMethod -Uri "$api/entries/$($entry.id)/thoughts" -Headers $headers
```

Если список мыслей пуст сразу после создания записи, повторите GET после того, как воркер завершит обработку.

### Записи, граф и поиск

| Метод и путь | Действие |
|---|---|
| `GET /entries?limit=50&offset=0` | Возвращает записи пользователя от новых к старым |
| `GET /entries/{id}` | Возвращает запись и статус обработки её текущей версии |
| `PATCH /entries/{id}` | Принимает `{"content":"Новый текст"}`. Изменённый текст ставится в очередь как новая версия. При этом удаляются нетронутые черновики ИИ прежних версий. Ручные, отредактированные и проверенные мысли сохраняют свою исходную версию |
| `DELETE /entries/{id}` | Удаляет запись, её мысли и задачи и обновляет граф |
| `POST /entries/{id}/retry` | Повторно ставит в очередь упавшую задачу текущей версии. Для остальных состояний возвращает `409` |
| `PUT /graph/positions` | Принимает `{"positions":[{"id":"UUID узла","x":120,"y":240}]}` и возвращает граф. Укажите `"pinned": false`, чтобы вернуть узел в автоматическую раскладку |
| `POST /search` | Принимает `{"query":"уход за базиликом","limit":20}` и возвращает мысли по текстовому и семантическому сходству. Режим `"mode":"text"` ищет по тексту без обращения к модели |

`POST /auth/login` принимает `email` и `password`. По умолчанию access-токен действует 15 минут, refresh-токен — 30 дней. `POST /auth/refresh` принимает `refresh_token` и заменяет оба токена. `POST /auth/logout` принимает `refresh_token` и закрывает эту сессию. `GET /users/me` возвращает профиль по access-токену.

### Профиль и настройки

Все ручки `/users/me` используют заголовок Bearer.

| Метод и путь | Действие |
|---|---|
| `PATCH /users/me` | Обновляет переданные поля `username` и `email` |
| `PUT /users/me/password` | Принимает `current_password` и `new_password`, меняет пароль и завершает все сессии |
| `GET /users/me/settings` | Возвращает настройки, начальные значения — `en` и `UTC` |
| `PATCH /users/me/settings` | Обновляет переданные поля `language` (например, `ru-RU`) и `timezone` (например, `Europe/Moscow`) |
| `DELETE /users/me` | Удаляет аккаунт, его сессии, настройки и записи вместе с мыслями и задачами обработки |

## Локальный PostgreSQL с pgvector

Из папки проекта запустите PostgreSQL и задайте строку подключения в PowerShell.

```powershell
docker compose up -d postgres
$env:DATABASE_URL = 'postgres://mindgraph:mindgraph@127.0.0.1:5432/mindgraph?sslmode=disable'
go run ./cmd/api
```

Docker применяет миграцию при первом запуске с пустым томом. Для существующей базы установите pgvector на сервере и выполните `migrations/001_enable_vector.sql` в целевой базе от роли с нужными правами.

При заданном `DATABASE_URL` сервер проверяет подключение и выполнение операции косинусного расстояния при запуске. При пустом `DATABASE_URL` сервер доступен в режиме API-заглушек. Учётные данные и отключение TLS в примере предназначены для локального запуска.

Проверка через PostgreSQL:

```sql
SELECT '[1,0]'::vector <=> '[0,1]'::vector AS cosine_distance;
```

Ожидаемый результат — `1`.
