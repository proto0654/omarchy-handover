# Инструкция агенту (Hermes): поставить твики бара и меню Omarchy

Ты настраиваешь Omarchy на моей машине по набору от protodesign. Этот репозиторий —
вторая часть: виджеты и плагины бара, внешний вид панели, пункты системного меню,
обзор воркспейсов и полосы заголовков окон. Первая часть — публичные репозитории
`proto0654/omarchy-tweaks`, `proto0654/text-conv`, `proto0654/hermes-local-patches`.

Работай по шагам, ничего не делай молча: после каждого шага показывай, что установлено,
что пропущено и почему. Не перезаписывай мои `shell.json`, `shell.toml`, `bindings.lua`
целиком без бэкапа и без моего подтверждения.

Сначала проверь систему и, если нужно, обнови её до установки твиков:
`omarchy version` и `omarchy-update-available`. Обновление запускаю я сам в видимом
терминале командой `omarchy update` (не `-y`, не `pacman -Syu`); оно делает снапшот,
обновляет keyring, системные пакеты, миграции, перезапускает оболочку (окно может
мигнуть) и проверяет загрузку. После обновления — перезайти/перезапустить оболочку,
затем проверить, что твики живы: `bash ~/Work/omarchy-tweaks/verify.sh` и
`bash ~/Work/omarchy-tweaks/apps-by-usage/stock-drift.sh check` (обновление могло
сдвинуть сток). Если обновление не требуется — так и скажи.

Сначала выясни и покажи мне:
1. Версию Omarchy (`omarchy version`), запущен ли Hyprland
   (`echo $HYPRLAND_INSTANCE_SIGNATURE`).
2. Что уже стоит в `~/.config/omarchy/plugins/` (`ls`), есть ли `herdr`
   (`command -v herdr`), `Superwhisper`, `Body Debugger`, `omarchy plugin list`.
3. Открой `~/.config/omarchy/shell.json` и покажи, какие виджеты сейчас в баре
   (секции `bar.layout.left/center/right`).

Потом:

1. Склонируй и установи:
```
git clone https://github.com/proto0654/omarchy-handover.git ~/Work/omarchy-handover
cd ~/Work/omarchy-handover
./install.sh --dry-run
./install.sh
```
Если существующие плагины с теми же именами уже есть — скрипт сделает `.bak.<ts>`;
не удаляй бэкапы без спроса.

2. Реши по виджетам, глядя на что установлено у меня:
- `proto.agents` — клон штатного виджета агентов; включай, если я пользуюсь хотя бы
  Claude Code / Codex / OpenCode (он читает локальные сессии, токенов не просит);
- `proto.herdr-agents` — только если установлен `herdr`;
- `proto.body-debugger` — только если у меня есть Body Debugger; путь к AppImage
  поправь в `~/.config/omarchy/plugins/proto.body-debugger/Ring.qml` (`appPath`);
- `io.github.antoniowav.workspace-switcher` — обзор воркспейсов, работает в Hyprland
  (включается `omarchy-toggle-workspace-switcher on`, выключается `off`);
- `proto.dock` — клон дока; его же использует `apps-by-usage` из omarchy-tweaks.
Добавь выбранные id в `~/.config/omarchy/shell.json` → `bar.layout.right` (или куда
нравится), а штатные `omarchy.agents`/`omarchy.dock` — в `disabledPlugins`.
Покажи мне diff перед перезапуском.

3. Масштаб панели: `~/.config/omarchy/shell.toml` — `[font] base-size = 18` (150%),
`[bar] scale-with-font = true`, `[spacing] scale-with-font = true`. Пример — `bar/shell.toml`.
Меняй через `omarchy-bar-scale 150` (или попроси меня выбрать 100–200%).
`bar/shell.json` — мой пример бара (часы, погода, города, пины трея, скрытая иконка
хрома); НЕ копируй его поверх моего, только предложи отдельные блоки.

4. Меню: `./install.sh --with-menu` кладёт `omarchy-menu.jsonc` в
`~/.config/omarchy/extensions/` (с бэкапом). Скрипты пунктов «Шпаргалки заново» и
«Туннель INCY» (`keys-window`, `herdr-keys-window`, `incy-tunnel-restart`) уже
ставятся `./install.sh` в `~/.local/bin`. Для окон шпаргалок добавь сниппеты из
`hypr/keys-window-snippets.lua` в `~/.config/hypr/autostart.lua` и `bindings.lua`
(нужны `jq`, `foot`, Quake-консоль `special:qconsole`, часть `herdr-keys` из
`omarchy-tweaks`), затем `hyprctl reload && hyprctl configerrors`. Если INCY у меня
нет — предложи убрать пункт «Туннель INCY» из `omarchy-menu.jsonc`.
`superwhisper-panel` — не файлы репо: `./install.sh` делает симлинк на
`/opt/superwhisper/assets/omarchy-plugin/superwhisper-panel`, если Superwhisper
установлен; иначе пропустить.

5. Плагин значков в баре: `lucasjr76.workspace-icons` ставится из upstream
(`omarchy plugin add https://github.com/lucasjr76/omarchy-workspace-icons.git --enable --yes`),
после чего примени патч размера иконок из `bar/workspace-icons-patch.md` (правка
`Widget.qml`), потому что мой бар масштабируется.

6. Полосы заголовков окон (`titlebars/`) — только по моему подтверждению: нужен
пакет `omarchy-hyprland-titlebars` (`/usr/lib/omarchy-hyprland-titlebars/titlebars.so`),
сборка `qmake6 titlebars/app/titlebars.pro && make -j$(nproc)`, установка бинарника в
`~/.local/bin/titlebars`, `titlebars.desktop` в `~/.local/share/applications/`,
`apps.json` в `~/.local/state/titlebars/apps.json`, lua-файлы в `~/.config/hypr/` и
`require("hypr.window-titlebars-preload")` + `require("hypr.window-titlebars-config")`
в `~/.config/hypr/hyprland.lua`. Покажи diff и спроси перед изменением hypr-конфига.

7. Перезапусти оболочку (`omarchy shell restart` или перелогин) и проверь:
```
bash ~/Work/omarchy-handover/verify.sh
omarchy plugin list
```
Покажи вывод. Если что-то не поднялось — покажи ошибку, не скрывай.

Веди короткий журнал: что поставил, что пропустил (и почему), что осталось проверить руками.
