# Итог архитектурного рефакторинга MindGraph

Рефакторинг выполнен по согласованному [плану](ARCHITECTURE_PLAN.md). Публичные маршруты, форматы ответов, миграции 001–011, типы и статусы задач и границы атомарной фиксации сохранены. API и воркер по-прежнему запускаются через `cmd/api` и `cmd/worker`.

## Дерево рабочих пакетов

~~~text
cmd/{api,worker}/main.go
internal/
  bootstrap/
    api/
    config/
    postgres/
    worker/
    architecture_test.go
  modules/
    accounts/
      domain/entity/
      application/{port,profile,sessions}/
      delivery/http/{auth,profile}/
      infrastructure/postgres/
    journal/
      domain/entity/
      application/{command,contract,port,query}/
      delivery/http/
      infrastructure/postgres/
    thinking/
      domain/{entity,job,repository,semantic,valueobject}/
      application/{command,dto,port,semantics,service,thoughts}/
      delivery/{http,jobs}/
      infrastructure/{extraction,ollama,openai,postgres}/
    clustering/
      domain/entity/
      application/contract/
      delivery/http/
      infrastructure/{analysis,postgres}/
    graph/
      application/
      delivery/http/
      infrastructure/postgres/
  platform/{http,model,ollama,openai,password,postgres,workerpool}/
api/openapi.yaml
migrations/001–011
tests/integration/
~~~

Пакет модуля содержит локальную сборку в `module.go`. Дерево показывает пакеты с Go-кодом. Текущая сборка содержит 65 Go-пакетов.

## Ответственность модулей

| Модуль | Модель и ответственность |
|---|---|
| Accounts | Пользователь, настройки, пароли и сессии. Регистрация, сверка учётных данных перед выдачей сессии и смена пароля с отзывом сессий сохраняют свои транзакционные границы |
| Journal | Запись и её версия. Сценарий создания атомарно ставит извлечение через порт. Публичный контракт источника передаёт текст и версию по идентификаторам владельца и записи |
| Thinking | Мысли, ревью, источники, эмбеддинги, связи и долговечные задачи. Сценарии применяют лимиты связей, проверяют версию источника и инвалидируют производные данные при изменении текста |
| Clustering | Кластер, членство, валидация темы и правила подбора. Сценарий принимает идентификаторы, текст и вектор по контракту. Решение модели привязано к упорядоченному набору кандидатов |
| Graph | Модель чтения, раскладка, ленивое построение и хранение снимков. HTTP и JSONB имеют собственные преобразования, формат существующего снимка читается без миграции |

## Зависимости и транзакции

~~~mermaid
flowchart LR
    Cmd["cmd/api и cmd/worker"] --> Bootstrap["bootstrap"]
    Bootstrap --> Accounts["Accounts"]
    Bootstrap --> Journal["Journal"]
    Bootstrap --> Thinking["Thinking"]
    Bootstrap --> Clustering["Clustering"]
    Bootstrap --> Graph["Graph"]
    Bootstrap --> Platform["Platform"]
    Thinking --> JournalContract["Journal application/contract"]
    Thinking --> ClusterContract["Clustering application/contract"]
~~~

Внутри модуля Delivery и Infrastructure используют его Application и Domain. Прикладные порты определяют нужные операции. Bootstrap связывает их с реализациями через конструкторы и локальные функции сборки. Тест зависимостей проверяет импорты точек входа, границы Platform и модулей, доступ к публичным контрактам и циклы между модулями.

- **Создание записи.** Journal вызывает операцию записи, затем команду постановки Thinking в общей транзакции. Ошибка постановки откатывает запись.
- **Финализация.** Thinking получает версию и блокировку Journal, проверяет аренду, записывает мысли и эмбеддинги, вызывает Clustering, обновляет связи и Graph и завершает задачу одним коммитом. Адаптеры чтения кандидатов и графа собираются в bootstrap и используют ту же транзакцию.
- **Анализ кластера.** Контракт Clustering возвращает требование анализа с текущим набором кандидатов. Thinking вызывает модель после отката транзакции и передаёт решение при следующей попытке. Clustering сверяет набор и повторно применяет действующие правила подбора. SQL вычисляет центроид и веса, собственный репозиторий Clustering записывает результат.
- **Ручные мутации.** Прикладные сценарии выполняют изменение и запрашивают обновление графа. Bootstrap захватывает существующую блокировку пользователя перед любой записью. Прикладные операции сохраняют каскады и проверку версии. Удаление аккаунта использует ту же блокировку.
- **WorkerPool.** `internal/platform/workerpool` управляет goroutines, конкурентностью и остановкой. Thinking владеет PostgreSQL-очередью, захватом задач и обработчиками. Токен аренды, retry, backoff и терминальные статусы сохранены.

## Список перемещённых файлов

В строках с каталогами указаны все имена файлов, перемещённых между ними. Изменения разметки пакета и импортов выполнялись при переносе.

| Исходный каталог | Итоговый каталог | Файлы |
|---|---|---|
| `internal/app/` | `internal/bootstrap/api/` | `api.go`, `container.go`, `router_test.go`, `router.go` |
| `internal/app/` | `internal/bootstrap/` | `architecture_test.go` |
| `internal/app/postgres/` | `internal/modules/accounts/infrastructure/postgres/` | `auth_store.go` |
| `internal/app/postgres/` | `internal/bootstrap/postgres/` | `entry_store.go`, `extraction_transactions.go`, `graph_updates.go` |
| `internal/app/worker/` | `internal/bootstrap/worker/` | `worker.go` |
| `internal/config/` | `internal/bootstrap/config/` | `config.go` |
| `internal/modules/auth/application/` | `internal/modules/accounts/application/sessions/` | `constants.go`, `service.go`, `tokens.go` |
| `internal/modules/auth/delivery/http/` | `internal/modules/accounts/delivery/http/auth/` | `handler.go`, `response.go` |
| `internal/modules/auth/domain/entity/` | `internal/modules/accounts/domain/entity/` | `session.go` |
| `internal/modules/cluster/application/` | `internal/modules/clustering/application/` | `cluster_thoughts.go`, `clusters.go` |
| `internal/modules/cluster/delivery/http/` | `internal/modules/clustering/delivery/http/` | `handler.go` |
| `internal/modules/cluster/domain/entity/` | `internal/modules/clustering/domain/entity/` | `analysis.go`, `cluster_membership.go`, `cluster.go` |
| `internal/modules/cluster/domain/` | `internal/modules/clustering/domain/` | `errors.go` |
| `internal/modules/cluster/infrastructure/analysis/` | `internal/modules/clustering/infrastructure/analysis/` | `analyzer.go` |
| `internal/modules/cluster/infrastructure/postgres/` | `internal/modules/clustering/infrastructure/postgres/` | `repository.go`, `store.go` |
| `internal/modules/graph/infrastructure/persistence/postgres/` | `internal/modules/graph/infrastructure/postgres/` | `store.go` |
| `internal/modules/processing/application/command/` | `internal/modules/thinking/application/command/` | `constants.go`, `extract_thoughts.go`, `schedule_extraction.go` |
| `internal/modules/processing/application/dto/` | `internal/modules/thinking/application/dto/` | `extracted_thought.go` |
| `internal/modules/processing/application/port/` | `internal/modules/thinking/application/port/` | `entry_reader.go`, `job_handler.go`, `thought_analyzer.go`, `thought_embedder.go`, `unit_of_work.go` |
| `internal/modules/processing/application/service/` | `internal/modules/thinking/application/service/` | `extraction.go`, `job_processor.go` |
| `internal/modules/processing/delivery/worker/` | `internal/modules/thinking/delivery/jobs/` | `constants.go`, `interfaces.go`, `worker_test.go`, `worker.go` |
| `internal/modules/processing/domain/entity/` | `internal/modules/thinking/domain/job/` | `constants.go`, `job_status.go`, `job_type.go`, `processing_job.go` |
| `internal/modules/processing/infrastructure/extraction/` | `internal/modules/thinking/infrastructure/extraction/` | `analyzer_test.go`, `analyzer.go`, `prompt.go`, `response.go`, `schema.go` |
| `internal/modules/processing/infrastructure/extraction/prompts/` | `internal/modules/thinking/infrastructure/extraction/prompts/` | `extract_thoughts.txt`, `ollama_extract_thoughts.txt` |
| `internal/modules/processing/infrastructure/postgres/` | `internal/modules/thinking/infrastructure/postgres/` | `constants.go`, `job_repository.go` |
| `internal/modules/semantic/application/` | `internal/modules/thinking/application/semantics/` | `relate_embeddings.go`, `relations.go`, `thought_embedder.go` |
| `internal/modules/semantic/delivery/http/` | `internal/modules/thinking/delivery/http/` | `relation_handler.go`, `search_handler.go` |
| `internal/modules/semantic/domain/entity/` | `internal/modules/thinking/domain/semantic/entity/` | `embedding.go`, `relation_selection_test.go`, `relation_selection.go`, `relation.go`, `thought_embedding.go` |
| `internal/modules/semantic/domain/` | `internal/modules/thinking/domain/semantic/` | `errors.go` |
| `internal/modules/semantic/infrastructure/ollama/` | `internal/modules/thinking/infrastructure/ollama/` | `embedder.go` |
| `internal/modules/semantic/infrastructure/openai/` | `internal/modules/thinking/infrastructure/openai/` | `embedder_test.go`, `embedder.go` |
| `internal/modules/semantic/infrastructure/postgres/` | `internal/modules/thinking/infrastructure/postgres/` | `relation_repository.go`, `relation_store.go`, `thought_embedding_repository.go` |
| `internal/modules/thought/application/` | `internal/modules/thinking/application/thoughts/` | `create_thought.go`, `delete_thought.go`, `get_thought.go`, `list_thoughts.go`, `service.go`, `update_thought.go` |
| `internal/modules/thought/delivery/http/` | `internal/modules/thinking/delivery/http/` | `handler.go`, `request.go`, `response.go`, `routes.go` |
| `internal/modules/thought/domain/entity/` | `internal/modules/thinking/domain/entity/` | `constants.go`, `entity_origin.go`, `review_status.go`, `thought_type.go`, `thought.go` |
| `internal/modules/thought/domain/` | `internal/modules/thinking/domain/` | `errors.go` |
| `internal/modules/thought/domain/repository/` | `internal/modules/thinking/domain/repository/` | `thought_repository.go` |
| `internal/modules/thought/domain/valueobject/` | `internal/modules/thinking/domain/valueobject/` | `source_locator.go`, `source_span.go` |
| `internal/modules/thought/infrastructure/postgres/` | `internal/modules/thinking/infrastructure/postgres/` | `thought_repository.go` |
| `internal/modules/user/application/` | `internal/modules/accounts/application/profile/` | `service.go` |
| `internal/modules/user/delivery/http/` | `internal/modules/accounts/delivery/http/profile/` | `handler.go` |
| `internal/modules/user/domain/entity/` | `internal/modules/accounts/domain/entity/` | `constants.go`, `user_settings.go`, `user.go`, `validation.go` |
| `internal/modules/user/infrastructure/postgres/` | `internal/modules/accounts/infrastructure/postgres/` | `constants.go` |
| `internal/platform/worker/` | `internal/platform/workerpool/` | `pool.go` |
| `internal/shared/password/` | `internal/modules/accounts/application/port/` | `hasher.go` |

| Исходный файл | Итоговый путь или реализация, которая его заменила |
|---|---|
| `internal/app/postgres/cluster_store.go` | `internal/modules/clustering/application/clusters.go`, `internal/bootstrap/postgres/clustering.go` |
| `internal/app/postgres/relation_store.go` | `internal/modules/thinking/application/semantics/relations.go`, `internal/bootstrap/postgres/thinking.go` |
| `internal/app/postgres/thought_store.go` | `internal/modules/thinking/application/thoughts/update_thought.go`, `internal/bootstrap/postgres/thinking.go` |
| `internal/app/postgres/user_store.go` | `internal/modules/accounts/infrastructure/postgres/profile_store.go`, `internal/bootstrap/postgres/graph_updates.go` |
| `internal/modules/auth/infrastructure/postgres/repository.go` | `internal/modules/accounts/infrastructure/postgres/session_repository.go` |
| `internal/modules/processing/delivery/http/handler.go` | `internal/modules/thinking/delivery/http/retry_handler.go` |
| `internal/modules/thought/application/port/entry_reader.go` | `internal/modules/thinking/application/port/entry_reader.go` |
| `internal/modules/user/infrastructure/postgres/repository.go` | `internal/modules/accounts/infrastructure/postgres/account_repository.go` |

## Проверки

Каждый завершённый этап проверен командами `go build ./...`, `go test ./... -count=1` и `go vet ./...`. Изменённые Go-файлы отформатированы через `gofmt`. Финальный прогон выполнен на отдельной PostgreSQL 16 с pgvector 0.8.1 и миграциями 001–011.

- Существующие проверки HTTP, обработки записей, кластеризации, семантических связей и совместимости провайдеров проходят.
- Новые проверки покрывают конкурентную смену пароля, отзыв предыдущего токена, восстановление истёкшей аренды, отклонение предыдущего владельца задачи и завершение последней попытки.
- Сквозная проверка создаёт запись через API, проверяет откат при ошибке постановки, запускает реальный цикл воркера и читает сохранённые мысль и граф. HTTP-протокол Ollama воспроизводится тестовым сервером.
- Проверка кластеризации подтверждает, что изменение текста кандидата делает прежний результат анализа неприменимым.
- Четыре сценария PostgreSQL с конкурентной сменой пароля, повторным захватом задачи, запуском воркера и кластеризацией также прошли десять прогонов с перемешанным порядком.

## Текущие ограничения

- PostgreSQL остаётся общей физической схемой. Проекции используют чтение нескольких таблиц, существующие FK и триггер поддерживают каскады и центроид. Разделение физического хранения потребует отдельного решения.
- Очередь допускает повтор внешних вызовов модели при сбое до коммита. Авария на последней арендованной попытке может привести к `failed`. Строка `running` с пустой арендой, созданная вне штатного захвата, требует исправления данных.
- Тесты провайдеров используют контролируемые HTTP-ответы. В рабочем каталоге отсутствует `.git`, поэтому список путей основан на фактических операциях переноса.

## Добавление модуля или сценария

1. Определить бизнес-возможность и владельца данных. Новый модуль оправдан самостоятельной ответственностью и инвариантами.
2. Поместить правила внутрь существующей сущности или доменной политики. Для сценария определить команду или запрос и порты для используемых зависимостей.
3. Реализовать необходимые адаптеры внутри модуля. При обращении к другому модулю использовать прикладные DTO и ошибки контракта, а привязку выполнить в bootstrap.
4. Добавить HTTP-маршрут или обработчик задачи к существующей точке входа. Для долговечной задачи определить место её атомарной постановки, стратегию повтора и проверку аренды.
5. Проверить инварианты, границу транзакции и публичный контракт. Выполнить `gofmt`, `go build ./...`, `go test ./...` с тестовой БД и `go vet ./...`.
