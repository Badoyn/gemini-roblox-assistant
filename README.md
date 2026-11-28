# Gemini AI Roblox Assistant

Модульный AI-инструмент на Luau для Roblox (запуск через Executor/Injector), объединяющий:
- **Dex Explorer** (дерево 8 клиентских сервисов, свойства, атрибуты, поиск по `Name` и `ClassName`, обновления в реальном времени)
- **AI Context Analyzer** (интеллектуальный сборщик структуры Place, скриптов, Remote-объектов и атрибутов с бюджетом символов)
- **Script Editor** (подсветка синтаксиса Luau, нумерация строк, Find/Replace, `Ask AI` по выделенному фрагменту, сохранение/загрузка, явный ручной запуск)
- **Gemini AI Chat** (REST API `v1beta`, заголовок `x-goog-api-key`, Markdown и интерактивные блоки кода, история, регенерация)

## Структура проекта

Подробный анализ возможностей среды Roblox Luau и архитектуры модулей находится в [ARCHITECTURE.md](ARCHITECTURE.md).

- `src/core/CompatibilityLayer.luau` — пробинг API инжектора и безопасные адаптеры
- `src/core/SettingsManager.luau` — настройки, модели Gemini, маскировка и локальное хранение API-ключа
- `src/core/HistoryManager.luau` — история чата и сохранённые скрипты
- `src/ai/GeminiClient.luau` — HTTP-клиент Google Gemini `v1beta` с retry и обработкой ошибок
- `src/ai/ContextAnalyzer.luau` — анализатор Place с приоритезацией и сокращением шума
- `src/ai/CodeGenerator.luau` — генерация, исправление, оптимизация, объяснение кода
- `src/features/Explorer.luau` — дерево Instance, свойства и атрибуты
- `src/features/ScriptEditor.luau` — Luau-редактор и подсветка синтаксиса
- `src/ui/Theme.luau`, `src/ui/MarkdownRenderer.luau`, `src/ui/UIController.luau` — тёмный IDE-интерфейс (Desktop + Mobile)
- `src/init.luau` — точка входа и загрузчик модулей

## Запуск в Roblox Executor

### Вариант 1: Единый бандл (рекомендуется)
1. Соберите бандл:
   ```bash
   python3 tools/build_bundle.py
   ```
2. Скопируйте содержимое `dist/GeminiAssistant.lua` в Executor и выполните.

### Вариант 2: Модульная папка в `workspace/` инжектора
1. Скопируйте папку `src/` внутрь папки `workspace/GeminiAssistant/src/` вашего инжектора (должны поддерживаться `readfile` и `loadstring`).
2. Запустите `src/init.luau`.

## Тестирование и проверка типов

```bash
luau-analyze src/core/*.luau src/ai/*.luau src/features/*.luau src/ui/*.luau src/init.luau
luau tests/run_tests.luau
```
