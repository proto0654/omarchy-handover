# omarchy-handover — твики бара и системного меню Omarchy

Перенос кода и настроек, которые у меня живут поверх Omarchy (Arch + Hyprland,
Lua-конфиг): виджеты и плагины бара, внешний вид панели, пункты системного
меню, обзор воркспейсов и полосы заголовков окон.

Это вторая половина передачи. Первая — публичные репозитории:

- [proto0654/omarchy-tweaks](https://github.com/proto0654/omarchy-tweaks) —
  16 частей твиков (lang-auto, scrolling, switcher, devices, apps-by-usage,
  telegram-webview, voice-duck, herdr-keys, herdr-agent-detection,
  keymap-window, text-keys, terminal-keys, agent-terminals, bar-icons,
  folio-copy-path и др.), у каждой свой `install.sh`/`verify.sh`.
- [proto0654/text-conv](https://github.com/proto0654/text-conv) — смена
  раскладки/регистра выделенного текста (Shift+Pause, Ctrl+Pause; в TUI
  Ctrl+F2/F1/F4/F5, в панели herdr Ctrl+Shift+F4/F3).
- [proto0654/hermes-local-patches](https://github.com/proto0654/hermes-local-patches) —
  патчи к локальному клону Hermes Agent (база v0.21.1) и скрипты `oc-*`.

## Что внутри

```
plugins/                     плагины Quickshell для ~/.config/omarchy/plugins
  proto.agents/              клон штатного omarchy.agents: вкладки по провайдерам,
                             плитки «сегодня» (токены/промпты/сессии), даты
                             окончания подписок, скрыт блок «Сделай что-то крутое»
  proto.herdr-agents/        панель состояния агентов Herdr (работает / ждёт /
                             готово / простой), данные из `herdr api snapshot`
  proto.dock/                клон omarchy.dock (сортировка сетки «Приложения» по
                             частоте запусков ставится частью apps-by-usage)
  proto.body-debugger/       кольцо-обратный отсчёт Body Debugger в баре
  io.github.antoniowav.workspace-switcher/  плагин обзора воркспейсов
                             (Super+Tab — предыдущий, удержание Super — обзор,
                             трёхпальцевый свайп)
bar/shell.json               пример раскладки бара: часы, погода, часы городов
                             (Yalta/New York/Rome/Krasnoyarsk), пины трея
                             (incy-vpn, TelegramDesktop), скрытая иконка
                             chrome_status_icon_1, порядок виджетов
bar/shell.toml               [font] base-size = 18 (150% панели) + scale-with-font
bar/omarchy-menu.jsonc       пункты системного меню: «Масштаб панели»
                             100–200%, «Шпаргалки заново», «Воркспейсы»,
                             «Туннель INCY»
bar/workspace-switcher.json  настройки обзора (жесты, accentTint, numericOrder)
config/toggles/workspace-switcher.lua  файл-флаг проводки Hyprland для обзора
bin/omarchy-bar-scale        масштаб панели через base-size (60–300%)
bin/omarchy-toggle-workspace-switcher  вкл/выкл обзора воркспейсов
bin/keys-window              шпаргалка шорткатов Omarchy окном в Quake-консоли
bin/herdr-keys-window        живая карта клавиш herdr вторым окном в той же консоли
bin/incy-tunnel-restart      перезапуск VPN INCY (снять зависший tun_incy, поднять
                             клиент и нажать «Connect»; нужен только для INCY)
hypr/keys-window-snippets.lua  сниппеты autostart.lua/bindings.lua для шпаргалок
titlebars/                   утилита полос заголовков окон: исходник (Qt6/QML),
                             lua-конфиг и preload для Hyprland, .desktop, выбор
                             приложений apps.json
```

Панель `superwhisper-panel` не копируется: это симлинк на
`/opt/superwhisper/assets/omarchy-plugin/superwhisper-panel`, который создаётся
установленным Superwhisper. `./install.sh` сам делает симлинк, если
`/opt/superwhisper` есть на машине.

## Установка

Всё ставится обычными файлами, скрипт не трогает `shell.json`/`shell.toml`
без отдельного флага. Сначала проверь, что Omarchy обновлена: `omarchy version`,
`omarchy-update-available`; если нет — `omarchy update` в видимом терминале (см.
AGENTS.md), потом ставь твики.

```bash
git clone https://github.com/proto0654/omarchy-handover.git ~/Work/omarchy-handover
cd ~/Work/omarchy-handover
./install.sh --dry-run      # посмотреть, что будет скопировано
./install.sh                # плагины + скрипты + workspace-switcher.json + toggle-флаг
./install.sh --with-menu    # + omarchy-menu.jsonc (с бэкапом существующего)
```

Дальше вручную (или агентом — см. `AGENTS.md`):

1. `bar/shell.json` — это мой пример. Не копируй целиком, если у тебя уже
   настроен свой бар: добавь нужные виджеты (`{"id": "proto.agents"}`,
   `{"id": "proto.herdr-agents"}`, `{"id": "proto.body-debugger"}`) в секцию
   `right`, а штатные `omarchy.agents`/`omarchy.dock` — в `disabledPlugins`
   (либо замени свой `shell.json` на пример с бэкапом).
2. `bar/shell.toml` — `base-size = 18` (150% панели). Меняется и командой
   `omarchy-bar-scale 150`; `scale-with-font = true` в `[bar]` и `[spacing]`.
3. `bar/omarchy-menu.jsonc` кладётся в `~/.config/omarchy/extensions/omarchy-menu.jsonc`.
   Пункты «Шпаргалки заново» и «Туннель INCY» требуют `keys-window`,
   `herdr-keys-window`, `incy-tunnel-restart` (ставятся `./install.sh` в
   `~/.local/bin`; для шпаргалок ещё нужны `jq`, `foot` и часть `herdr-keys` из
   `omarchy-tweaks`). Чтобы окна шпаргалок поднимались при логине и по клавишам,
   добавь сниппеты из `hypr/keys-window-snippets.lua` в
   `~/.config/hypr/autostart.lua` и `bindings.lua`, затем
   `hyprctl reload && hyprctl configerrors`. «Туннель INCY» нужен только если
   установлен клиент INCY — иначе удали эту строку.
4. Плагин `lucasjr76.workspace-icons` ставится из upstream
   (`omarchy plugin add https://github.com/lucasjr76/omarchy-workspace-icons.git --enable --yes`),
   затем к нему применяется локальный патч размера иконок — см.
   `bar/workspace-icons-patch.md`.
5. Полосы заголовков окон (`titlebars/`): нужен пакет `omarchy-hyprland-titlebars`
   (ставит `/usr/lib/omarchy-hyprland-titlebars/titlebars.so`), сборка утилиты
   `qmake6 titlebars/app/titlebars.pro && make -j$(nproc)`, установка бинарника в
   `~/.local/bin/titlebars`, `titlebars.desktop` в `~/.local/share/applications/`,
   `apps.json` в `~/.local/state/titlebars/apps.json`; в `~/.config/hypr/hyprland.lua`
   подключить `require("hypr.window-titlebars-preload")` и
   `require("hypr.window-titlebars-config")` (файлы положить в `~/.config/hypr/`).

## Зависимости частей

- `proto.agents` — читает локальные сессии Claude Code, Codex, OpenCode, pi/omp
  и др. в `$HOME`; без них просто пустой. Никаких токенов в репо не хранит.
- `proto.herdr-agents` — нужен установленный `herdr`; вызывает `herdr api snapshot`.
- `proto.body-debugger` — нужен установленный Body Debugger
  (`~/Applications/Body Debugger.AppImage`, путь меняется в `Ring.qml`).
- `workspace-switcher` — нужен Hyprland и плагин, установленный через
  `./install.sh`; включение/выключение — `omarchy-toggle-workspace-switcher`
  (или пункт меню «Воркспейсы»).
- `proto.dock` — клон дока; связан с частью `apps-by-usage` из `omarchy-tweaks`.
- `keys-window` — нужны `jq`, `foot`, Hyprland и Quake-консоль `special:qconsole`
  (сниппеты в `hypr/`); `herdr-keys-window` дополнительно вызывает `herdr-keys`
  из `omarchy-tweaks`.
- `incy-tunnel-restart` — только для VPN-клиента INCY; на другой машине не нужен.
- `superwhisper-panel` — появляется при установленном Superwhisper
  (`/opt/superwhisper/assets/omarchy-plugin/superwhisper-panel`).

## Проверка

```bash
bash verify.sh
```

Скрипт проверяет наличие плагинов, скриптов и примеров; живой бар смотри
глазами (`omarchy plugin list`, `omarchy-bar-scale`).

## Что не входит

Токены, ключи, ssh-конфиг, личные заметки, `~/.config/hermes` и приватный
снимок машины. В `bar/shell.json` остались мои города и пины трея — поменяй под
себя.

