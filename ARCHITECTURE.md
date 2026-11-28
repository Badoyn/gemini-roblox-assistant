# Архитектура: Gemini AI Roblox Assistant

## 1. Технический анализ среды исполнения

Проект работает в клиентском окружении Roblox Luau под управлением Executor/Injector. Возможности разных инжекторов несовместимы по умолчанию, поэтому система строго разделяет три уровня API и проверяет каждую функцию перед вызовом.

### 1.1 Стандартные Roblox Client API (доступны везде)
- **Сервисы и дерево объектов**: `game:GetService(...)` для `Workspace`, `Players`, `ReplicatedStorage`, `ReplicatedFirst`, `StarterGui`, `StarterPlayer`, `Lighting`, `SoundService`, `HttpService`, `TweenService`, `UserInputService`, `RunService`.
- **Инспекция и события**: `GetChildren`, `GetDescendants`, `GetAttributes`, `GetAttributeChangedSignal`, `ChildAdded`, `ChildRemoved`, `GetPropertyChangedSignal`, `IsA`, `FindFirstChild`.
- **JSON-сериализация**: `HttpService:JSONEncode` / `HttpService:JSONDecode` (работают на клиенте без сетевых прав, но с fallback на чистый Luau JSON-парсер при тестировании вне Roblox).
- **UI и ввод**: `ScreenGui`, `Frame`, `ScrollingFrame`, `TextBox` (`MultiLine`, `CursorPosition`, `SelectionStart`), `TextLabel` (`RichText`), `TextButton`, `TweenService`, `UserInputService` (мышь и touch).
- **Исполнение**: `pcall`, `xpcall`, `task.spawn`, `task.wait`, `task.delay`, `coroutine`, `os.clock`.

### 1.2 Executor-зависимые API (определяются через `CompatibilityLayer`)
Ни одна из этих функций не предполагается доступной заранее; каждая проверяется через `typeof(fn) == "function"` (или таблицу среды) и защищается `pcall`:

| Категория | Проверяемые кандидаты (UNC / Legacy) | Назначение | Fallback при отсутствии |
|---|---|---|---|
| **HTTP** | `request`, `http_request`, `http.request`, `syn.request` | Запросы к Google Gemini REST API (`POST`/`GET`) | Явная ошибка с перечнем проверенных функций; Explorer и Editor работают оффлайн |
| **Filesystem** | `readfile`, `writefile`, `appendfile`, `isfile`, `isfolder`, `makefolder`, `listfiles`, `delfile` | Сохранение настроек, истории чата, пользовательских скриптов | Хранение в памяти сессии + экспорт/импорт через копируемый JSON |
| **GUI Parent & Protect** | `gethui`, `protectgui` / `syn.protect_gui`, `CoreGui` (через `pcall`) | Безопасное размещение `ScreenGui` | Fallback в `Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")` |
| **Clipboard** | `setclipboard`, `toclipboard`, `Clipboard.set` | Копирование кода и ответов AI | Модальное окно с выделенным `TextBox` для ручного копирования |
| **Script Inspection** | `decompile`, `getscriptbytecode` | Чтение клиентского кода `LocalScript`/`ModuleScript` | Чтение `.Source` (если доступно), иначе честная пометка `[Source unavailable]` |
| **Reflection / Env** | `getproperties`, `gethiddenproperty`, `identifyexecutor`, `getexecutorname`, `cloneref`, `loadstring` | Инспекция свойств, имя инжектора, проверка синтаксиса/ручной запуск | Реестр свойств по `ClassName` + `pcall`; отключение кнопки Run при отсутствии `loadstring` |

### 1.3 Невозможные в клиентском Roblox ограничения (и честные альтернативы)
1. **Чтение серверных `Script` и серверных сервисов (`ServerScriptService`, `ServerStorage`)**:
   - *Почему невозможно*: Roblox не реплицирует серверный байткод и содержимое `ServerScriptService`/`ServerStorage` на клиент.
   - *Альтернатива*: `ContextAnalyzer` и `Explorer` работают только с доступными клиенту сервисами и явно сообщают Gemini, что серверная логика недоступна клиенту.
2. **Универсальное получение всех свойств любого `Instance` в ванильном Luau**:
   - *Почему невозможно*: У `Instance` нет встроенного метода `:GetProperties()`, а `ReflectionService` и `getproperties()` доступны не везде.
   - *Альтернатива*: Комбинированный подход: сначала попытка `getproperties` / `ReflectionService`, затем безопасный опрос курируемого словаря свойств по иерархии классов (`IsA`) через `pcall`.
3. **Прямой HTTP из клиентского `HttpService`**:
   - *Почему невозможно*: `HttpService:RequestAsync` и `HttpGet` внутри обычных клиентских скриптов заблокированы движком.
   - *Альтернатива*: Строго через `CompatibilityLayer.HttpRequest`, абстрагирующий executor-функции `request` / `http_request` / `syn.request` / `http.request`.
4. **Автоматическое выполнение AI-кода**:
   - *Почему запрещено*: Риск выполнения некорректного или опасного кода.
   - *Альтернатива*: Только предварительная проверка синтаксиса через `loadstring` без вызова, а запуск — только по явному нажатию пользователя и с подтверждением.

---

## 2. Модульная структура проекта

```text
gemini-roblox-assistant/
├── ARCHITECTURE.md                 # Этот документ
├── README.md                       # Инструкция по установке и запуску
├── src/
│   ├── init.luau                   # Точка входа, виртуальный загрузчик модулей и DI
│   ├── core/
│   │   ├── CompatibilityLayer.luau # Пробинг executor API и адаптеры совместимости
│   │   ├── SettingsManager.luau    # Настройки, модель, бюджет контекста, безопасный API Key
│   │   └── HistoryManager.luau     # История чатов и сохранённые скрипты
│   ├── ai/
│   │   ├── GeminiClient.luau       # REST-клиент v1beta (x-goog-api-key, retry, ошибки)
│   │   ├── ContextAnalyzer.luau    # Интеллектуальный сборщик контекста Place с бюджетом
│   │   └── CodeGenerator.luau      # Оркестратор AI-операций и синтаксис-чек Luau
│   ├── features/
│   │   ├── Explorer.luau           # Дерево 8 сервисов, поиск, свойства, атрибуты, realtime
│   │   └── ScriptEditor.luau       # Подсветка Luau, строки, Find/Replace, Ask AI, Run
│   └── ui/
│       ├── Theme.luau              # Тёмная тема IDE, отступы, адаптивность и анимации
│       ├── MarkdownRenderer.luau   # Парсер Markdown и блоков кода с Copy/Insert
│       └── UIController.luau       # Главное окно, вкладки, drag/collapse, mobile layout
├── tools/
│   └── build_bundle.py             # Сборщик модулей в единый дистрибутив dist/GeminiAssistant.lua
└── tests/
    ├── mocks/
    │   └── RobloxMock.luau         # Мок Roblox Engine и 3 профилей Executor
    └── run_tests.luau              # Автотесты всех модулей под CLI Luau
```

---

## 3. Схема зависимостей модулей

```text
                       [ init.luau ]
                             |
                             v
                  [ CompatibilityLayer ]
                    /        |        \
                   v         v         v
        [SettingsManager] [HistoryManager] [GeminiClient]
               \             |               /
                \            v              /
                 +---> [ ContextAnalyzer ] <+
                             |
                             v
                      [ CodeGenerator ]
                        /           \
                       v             v
               [ Explorer ]    [ ScriptEditor ]
                       \             /
                        v           v
              [ Theme ] -> [ UIController ] <- [ MarkdownRenderer ]
```

---

## 4. Алгоритм интеллектуального сокращения контекста (`ContextAnalyzer`)

1. **Метаданные Place и среды**: `PlaceId`, `GameId`, имя места, клиентские возможности Executor (есть ли `decompile`, какая глубина анализа).
2. **Приоритизация узлов**:
   - Высокий приоритет: `LocalScript`, `ModuleScript`, `RemoteEvent`, `RemoteFunction`, `BindableEvent`, `BindableFunction`, `ScreenGui`, `Folder`, `Model`, `Configuration`, `*Value`.
   - Схлопывание декоративного шума: одинаковые повторяющиеся leaf-объекты (например, 120 `Part` или `MeshPart` без скриптов/атрибутов) агрегируются как `[Part x120]` с примерами имён.
3. **Жёсткий бюджет символов (`maxContextChars`)**:
   - Пропорциональное распределение между деревом иерархии (~55%) и исходниками/свойствами приоритетных скриптов (~45%).
   - Ограничение глубины дерева (`maxDepth`) и числа детей на узел (`maxChildrenPerNode`).
   - Отслеживание статистики (`includedNodes`, `collapsedGroups`, `omittedNodes`, `truncatedScripts`) в итоговом отчёте для пользователя и модели.

---

## 5. Безопасность

- API-ключ передаётся строго в HTTP-заголовке `x-goog-api-key`, никогда в URL-параметрах и никогда не логируется.
- В файловой системе настройки хранятся только локально в приватной папке `GeminiAssistant/` при наличии `writefile`, в коде ключ отсутствует.
- Перед отправкой контекста в Gemini из строковых значений и исходников редактируются паттерны вроде `AIza[0-9A-Za-z_-]{20,}` или явных токенов.
- Код AI не запускается автоматически; перед ручным выполнением проводится `loadstring` синтаксическая проверка и запрос подтверждения.
