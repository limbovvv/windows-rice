# Монохром в Windhawk

Профили рассчитаны на тёмный режим Windows 11 25H2 и штатную нижнюю панель. Тёмный слой `#191919`, фон окон `#222222`, выделенные поверхности `#2C2C2C`, светлый индикатор активного приложения `#E6E6E6`.

| Мод | Импорт | Результат |
| --- | --- | --- |
| [Windows 11 Taskbar Styler](https://windhawk.net/mods/windows-11-taskbar-styler) | [taskbar.yaml](taskbar.yaml) | Раздельные блоки приложений и системного трея. Геометрию рассчитывает встроенный DockLike. Цвета, рамка, скругления и индикаторы заданы в конфиге «Монохром». |
| Windows 11 Taskbar Styler | [taskbar-native.yaml](taskbar-native.yaml) | Та же палитра со штатной шириной панели. Альтернатива, когда на конкретной сборке разделение блоков мешает работе панели. |
| [Windows 11 Start Menu Styler](https://windhawk.net/mods/windows-11-start-menu-styler) | [start-menu.yaml](start-menu.yaml) | Тёмная поверхность и поле поиска. Штатная раскладка работает по настройкам Windows. |
| [Windows 11 File Explorer Styler](https://windhawk.net/mods/windows-11-file-explorer-styler) | [file-explorer.yaml](file-explorer.yaml) | Палитра вкладок, адресной строки, команд и отдельных панелей Проводника. Область списка файлов использует системное оформление. |

1. Включите тёмный режим в «Параметры» → «Персонализация» → «Цвета». Для раздельной панели используйте нижнее положение, выравнивание значков по центру и стандартный размер панели.
2. В [Windhawk](https://windhawk.net/) откройте нужный мод и его вкладку **Settings → Textual mode**. Если в моде уже есть свои настройки, сохраните их текст отдельно.
3. Вставьте соответствующий YAML целиком и выберите **Save settings**. Для панели загружайте один профиль за раз. Оставьте настройку Click-through taskbar выключенной.
4. На своей сборке проверьте «Пуск», поиск, часы, быстрые настройки, меню скрытых значков, вид панели при максимизированном окне и при большом числе открытых приложений. Для Проводника проверьте вкладки, адресную строку, список файлов, выпадающее меню и контекстное меню.

Для отката отключите соответствующий мод в Windhawk или верните сохранённые параметры. Если предыдущие стили ещё видны, завершите сеанс Windows и войдите снова.

Целевая сборка — Windows 11 25H2 x64 `26200.9974`. Синтаксис профилей и цели XAML сверены по исходным руководствам. Внешний вид и поведение на указанной сборке требуют проверки в рабочем сеансе. Для предыдущих сборок 25H2 сообщали о регрессиях [«Пуска»](https://github.com/ramensoftware/windhawk-mods/issues/4212) и [Проводника](https://github.com/ramensoftware/windows-11-file-explorer-styling-guide/issues/79). В случае сбоя переключите соответствующий мод в Windhawk в выключенное состояние.

[Цели панели и замена style constants](https://github.com/ramensoftware/windows-11-taskbar-styling-guide#customizing-a-theme) · [DockLike](https://github.com/ramensoftware/windows-11-taskbar-styling-guide/tree/main/Themes/DockLike) · [Руководство по «Пуску»](https://github.com/ramensoftware/windows-11-start-menu-styling-guide) · [Руководство по Проводнику](https://github.com/ramensoftware/windows-11-file-explorer-styling-guide)
