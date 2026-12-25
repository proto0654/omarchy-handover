# Локальный патч плагина `lucasjr76.workspace-icons`

Плагин ставится из upstream:

```bash
omarchy plugin add https://github.com/lucasjr76/omarchy-workspace-icons.git --enable --yes
```

Зачем патч: в upstream `iconSize` (15 px) умножается на настройку как есть, а
после увеличения масштаба панели (Appearance → Bar scale / `base-size`) цифры
воркспейсов растут, а иконки приложений рядом с ними остаются 15 px. Патч
умножает размер на `Style.fontScale` (clamp 0.5–4, результат 8–96 px), так что
`iconSize` означает «px при 100%».

В `~/.config/omarchy/plugins/lucasjr76.workspace-icons/Widget.qml` заменить
чтение `iconSize` на:

```qml
readonly property real uiScale: {
  var s = Number(Style.fontScale)
  if (!isFinite(s) || s <= 0) s = 1
  return Math.max(0.5, Math.min(4, s))
}
readonly property int iconSize: Math.max(8, Math.min(96, Math.round(Number(root.setting("iconSize", 15)) * root.uiScale)))
```

Проверка: при 150% (base-size 18) иконки ~19×19 px, при 175% ~21×21 px; если
после обновления плагина иконки снова 12–13 px — патч пропал, применить заново.
