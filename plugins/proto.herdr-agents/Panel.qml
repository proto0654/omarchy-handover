import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Виджет состояния агентов Herdr: значок в баре + панель со списком.
// Данные читает herdr-agents-status.sh (одна JSON-строка, всегда код 0);
// сам виджет ничего не знает про сокет Herdr и живёт, когда клиент закрыт.
// Ошибка чтения НЕ превращается в «всё тихо»: показывается «?» и последний
// удачный снимок остаётся на экране.
//
// Панель двухступенчатая: компактный список и разбор выбранного агента
// (провайдер, воркспейс, вкладка, каталог, панель). Клавиатура:
// j/k — выбор, h/l — фильтр, Enter — разбор, o — перейти в Herdr,
// r — обновить, Esc — закрыть.
Panel {
  id: root
  moduleName: "proto.herdr-agents"
  ipcTarget: "proto.herdr-agents"
  manageIpc: false

  readonly property string statusScript: decodeURIComponent(
    String(Qt.resolvedUrl("herdr-agents-status.sh")).replace(/^file:\/\//, ""))
  readonly property string focusScript: decodeURIComponent(
    String(Qt.resolvedUrl("herdr-focus.sh")).replace(/^file:\/\//, ""))

  property string state: "none"
  property int working: 0
  property int waiting: 0
  property int done: 0
  property int doneMine: 0
  property int unknownCount: 0
  property int idleCount: 0
  property int total: 0
  property int shown: 0
  property var items: []
  property var others: []
  property int othersTotal: 0
  property string othersError: ""
  property string herdrVersion: ""
  property string lastError: ""
  property bool hasSnapshot: false
  property string snapshotAt: ""
  // Локальное время последнего успешного чтения — для строки «обновлено …».
  property double fetchedAt: 0
  // Тикает раз в секунду, чтобы относительное время не застывало.
  property int clockTick: 0

  // Состояние панели: фильтр по состояниям, выбранный агент, открыт ли разбор.
  property string filterId: "all"
  property string selectedKey: ""
  property bool detailOpen: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color warningColor: {
    var value = String(setting("warningColor", "#F5A524"))
    return /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(value) ? value : "#F5A524"
  }
  // Ошибка — свой фиксированный оттенок: в этой теме red совпадает с accent.
  readonly property color alarmColor: {
    var value = String(setting("alarmColor", "#E5484D"))
    return /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(value) ? value : "#E5484D"
  }
  readonly property color accent: Commons.Color.accent
  readonly property color tileIdle: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.05)
  readonly property color rowSelected: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  readonly property color detailBg: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.06)

  // Данные не прочитаны — отдельное состояние, а не «агентов нет».
  readonly property bool stale: !root.hasSnapshot || root.state === "unavailable"

  // Тема может отдать red тем же оттенком, что accent, поэтому каждое
  // состояние помечается и цветом, и своим глифом. База — терминал `>_`:
  // робот и речевой пузырь в этом баре уже заняты чужими виджетами.
  readonly property string stateGlyph: root.glyphFor(root.stale ? "" : root.state)
  readonly property color lampColor: {
    if (stale) return warningColor
    if (state === "waiting") return warningColor
    if (state === "working" || state === "done") return accent
    return dim
  }

  readonly property int refreshIntervalSec: {
    var raw = parseInt(String(setting("refreshIntervalSec", 8)), 10)
    if (!isFinite(raw)) raw = 8
    return Math.max(3, Math.min(120, raw))
  }

  readonly property string summary: {
    if (stale) return lastError !== "" ? "Состояние не прочитано: " + lastError : "Состояние не прочитано"
    if (state === "waiting") return "Ждут ответа: " + waiting + (working > 0 ? " · работают: " + working : "")
    if (state === "working") return "Работают: " + working
    if (state === "done") return "Готово, не смотрено: " + done + (doneMine > 0 ? " · из Hermes: " + doneMine : "")
    if (doneMine > 0) return "Активных агентов нет · запущено из Hermes: " + doneMine
    if (idleCount > 0) return "Простаивают: " + idleCount
    return "Агентов Herdr нет"
  }

  // Плитки-счётчики: крупное число и подпись, как в штатном виджете.
  readonly property var statPlates: [
    { value: String(root.total), caption: "всего" },
    { value: String(root.working), caption: "работают" },
    { value: String(root.waiting), caption: "ждут ответа" }
  ]

  // Плитки-фильтры: числа считаем по items, чтобы совпадали со списком.
  readonly property var filterTiles: {
    var counts = { all: 0, working: 0, waiting: 0, done: 0, unknown: 0, idle: 0 }
    for (var i = 0; i < items.length; i++) {
      var s = String(items[i].state || "")
      counts.all += 1
      if (counts[s] !== undefined) counts[s] += 1
    }
    var tiles = [{ id: "all", label: "Все", count: counts.all }]
    var order = [
      ["waiting", "Ждут"],
      ["working", "Работают"],
      ["done", "Готово"],
      ["unknown", "Неясно"],
      ["idle", "Простой"]
    ]
    for (var k = 0; k < order.length; k++) {
      var id = order[k][0]
      if (counts[id] > 0) tiles.push({ id: id, label: order[k][1], count: counts[id] })
    }
    return tiles
  }

  readonly property var visibleItems: {
    if (root.filterId === "all") return root.items
    var out = []
    for (var i = 0; i < root.items.length; i++) {
      if (String(root.items[i].state) === root.filterId) out.push(root.items[i])
    }
    return out
  }

  readonly property var selectedItem: {
    for (var i = 0; i < root.visibleItems.length; i++) {
      if (root.itemKey(root.visibleItems[i]) === root.selectedKey) return root.visibleItems[i]
    }
    return null
  }

  // Строки разбора: собираем массивом, чтобы не плодить условия в разметке.
  readonly property var detailLines: {
    var tick = root.clockTick
    var item = root.selectedItem
    var out = []
    if (!item) return out
    var head = []
    if (item.label) head.push(String(item.label))
    if (item.provider) head.push(String(item.provider))
    if (item.model) head.push(String(item.model))
    if (item.mine) head.push("это сам Hermes")
    out.push({ text: head.join(" · "), color: root.stateColor(String(item.state)) })
    if (item.project) out.push({
      text: "воркспейс " + item.project
        + (item.tab ? ", вкладка " + item.tab : "")
        + (item.pane_id ? ", панель " + item.pane_id : ""),
      color: root.dim
    })
    if (item.dir) out.push({ text: item.dir, color: root.dim })
    if (Number(item.approvals) > 0) out.push({
      text: "Herdr видит запрос подтверждения или вопрос",
      color: root.warningColor
    })
    if (item.since) out.push({
      text: String(item.label || "обновлено") + " " + root.relTime(item.since) + " назад",
      color: root.dim
    })
    if (root.canOpen(item)) out.push({
      text: "→ o или двойной клик: перейти к агенту в Herdr",
      color: root.dim
    })
    return out
  }

  readonly property string freshness: {
    var tick = root.clockTick
    if (stale) return "Данные не прочитаны"
    if (root.fetchedAt <= 0) return ""
    var sec = Math.max(0, Math.floor((Date.now() - root.fetchedAt) / 1000))
    if (sec < 3) return "обновлено только что"
    if (sec < 60) return "обновлено " + sec + " с назад"
    var min = Math.floor(sec / 60)
    if (min < 60) return "обновлено " + min + " мин назад"
    return "обновлено " + Math.floor(min / 60) + " ч назад"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: bar ? bar.barSize : Style.bar.sizeHorizontal

  function glyphFor(itemState): string {
    if (itemState === "") return "\u{F128}"
    if (itemState === "waiting") return "\u{F0F3}"
    if (itemState === "working") return "\u{F013}"
    if (itemState === "done") return "\u{F00C}"
    if (itemState === "unknown") return "\u{F059}"
    return "\u{F120}"
  }

  function stateColor(itemState): color {
    if (itemState === "waiting") return warningColor
    if (itemState === "working" || itemState === "done") return accent
    return dim
  }

  function itemKey(item): string {
    if (!item) return ""
    return String(item.pane_id || "") + "|" + String(item.title || "")
  }

  // Работа, которую ведёт сам Hermes, не должна выглядеть как задача,
  // которую ждёт человек: заголовок чуть приглушён, но не настолько, чтобы пропасть.
  function titleColor(item): color {
    if (item && item.mine) return Qt.darker(foreground, 1.25)
    return foreground
  }

  function relTime(iso): string {
    var tick = root.clockTick
    if (!iso) return ""
    var parsed = Date.parse(String(iso))
    if (isNaN(parsed)) return ""
    var sec = Math.max(0, Math.floor((Date.now() - parsed) / 1000))
    if (sec < 60) return "сейчас"
    var min = Math.floor(sec / 60)
    if (min < 60) return min + " мин"
    var hours = Math.floor(min / 60)
    if (hours < 24) return hours + " ч"
    return Math.floor(hours / 24) + " дн"
  }

  // Короткая цифра токенов для строки списка: вход+выход, без кеша,
  // иначе число раздувается и перестаёт читаться. У Herdr токенов нет —
  // строки «Другие агенты» берут их из базы самого харнеса.
  function rowTokensText(item): string {
    var t = item && item.tokens ? item.tokens : null
    if (!t) return ""
    var total = (Number(t.input) || 0) + (Number(t.output) || 0)
    if (total <= 0) return ""
    return fmtTokens(total)
  }

  function fmtTokens(value): string {
    var v = Number(value) || 0
    if (v >= 1000000000) return (v / 1000000000).toFixed(1).replace(".", ",") + " млрд"
    if (v >= 1000000) return (v / 1000000).toFixed(1).replace(".", ",") + "М"
    if (v >= 1000) return Math.round(v / 1000) + "K"
    return String(v)
  }

  function refresh(): void {
    if (statusProcess.running) return
    statusProcess.running = true
  }

  // Переход возможен для любого агента Herdr: у панели есть идентификатор,
  // по нему сервер переключает воркспейс и вкладку.
  function canOpen(item): bool {
    if (!item) return false
    return String(item.pane_id || "") !== ""
  }

  function openInHerdr(item): void {
    if (!root.canOpen(item)) return
    if (focusProcess.running) return
    focusProcess.command = [root.focusScript, String(item.pane_id)]
    focusProcess.running = true
  }

  function applyFocusResult(raw): void {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!parsed || typeof parsed !== "object") return
    if (parsed.ok === true) {
      root.close()
      return
    }
    lastError = String(parsed.error || "переход в Herdr не удался")
    // Панель могла исчезнуть в Herdr — перечитываем список, чтобы строка
    // не осталась в панели мёртвой.
    root.refresh()
  }

  function isKnownState(value): bool {
    return ["none", "working", "waiting", "done", "unknown", "idle", "unavailable"].indexOf(value) >= 0
  }

  function applyStatus(raw): void {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!parsed || typeof parsed !== "object") {
      lastError = "Скрипт вернул не JSON"
      return
    }
    var nextState = String(parsed.state || "")
    if (!isKnownState(nextState)) {
      lastError = "Неизвестное состояние: " + nextState
      return
    }
    var nextItems = Array.isArray(parsed.items) ? parsed.items : []
    var clean = []
    for (var i = 0; i < nextItems.length; i++) {
      var item = nextItems[i]
      if (!item || typeof item !== "object" || typeof item.title !== "string") continue
      clean.push(item)
    }
    state = nextState
    working = parseInt(parsed.working || 0, 10) || 0
    waiting = parseInt(parsed.waiting || 0, 10) || 0
    done = parseInt(parsed.done || 0, 10) || 0
    doneMine = parseInt(parsed.done_mine || 0, 10) || 0
    unknownCount = parseInt(parsed.unknown || 0, 10) || 0
    idleCount = parseInt(parsed.idle || 0, 10) || 0
    total = parseInt(parsed.total || clean.length, 10) || clean.length
    shown = clean.length
    items = clean
    var rawOthers = Array.isArray(parsed.others) ? parsed.others : []
    var cleanOthers = []
    for (var k = 0; k < rawOthers.length; k++) {
      var other = rawOthers[k]
      if (!other || typeof other !== "object" || typeof other.title !== "string") continue
      cleanOthers.push(other)
    }
    others = cleanOthers
    othersTotal = parseInt(parsed.others_total || cleanOthers.length, 10) || cleanOthers.length
    othersError = String(parsed.others_error || "")
    herdrVersion = String(parsed.herdr_version || "")
    snapshotAt = String(parsed.snapshot || "")
    lastError = String(parsed.error || "")
    if (state !== "unavailable") {
      hasSnapshot = true
      fetchedAt = Date.now()
    }
    // Выбранный фильтр мог обнулиться — возвращаемся ко «всем».
    var alive = false
    for (var f = 0; f < filterTiles.length; f++) {
      if (filterTiles[f].id === filterId) alive = true
    }
    if (!alive) {
      filterId = "all"
      detailOpen = false
    }
  }

  function moveSelection(dy): void {
    var list = visibleItems
    if (list.length === 0) return
    var pos = -1
    for (var i = 0; i < list.length; i++) {
      if (itemKey(list[i]) === selectedKey) { pos = i; break }
    }
    var next = pos < 0 ? (dy > 0 ? 0 : list.length - 1) : Math.max(0, Math.min(list.length - 1, pos + dy))
    selectedKey = itemKey(list[next])
  }

  function switchFilter(dx): void {
    var tiles = filterTiles
    if (tiles.length < 2) return
    var pos = 0
    for (var i = 0; i < tiles.length; i++) {
      if (tiles[i].id === filterId) { pos = i; break }
    }
    var next = Math.max(0, Math.min(tiles.length - 1, pos + dx))
    if (tiles[next].id !== filterId) {
      filterId = tiles[next].id
      detailOpen = false
    }
  }

  function toggleDetail(): void {
    if (selectedItem === null) {
      if (visibleItems.length > 0) {
        selectedKey = itemKey(visibleItems[0])
        detailOpen = true
      }
      return
    }
    detailOpen = !detailOpen
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refresh(); return "ok" }
    function status(): string {
      return (root.stale ? "unavailable" : root.state) + "|" + root.working + "|" + root.waiting
        + "|" + root.done + "|" + root.unknownCount + "|" + root.idleCount + "|" + root.total
        + "|" + (root.lastError !== "" ? "error" : "ok")
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.stateGlyph
    foreground: root.lampColor
    tooltipText: root.summary
    onPressed: function(code) {
      if (code === Qt.RightButton) root.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(600))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveSelection(dy)
        else if (dx !== 0) root.switchFilter(dx)
      }
      onReturnRequested: root.toggleDetail()
      onTextKey: function(text, modifiers) {
        // В русской раскладке те же физические клавиши дают кириллицу,
        // поэтому обе карты: j/о, k/л, l/д, h/р, r/к, o/щ.
        var key = String(text).toLowerCase()
        if (key === "j" || key === "о") root.moveSelection(1)
        else if (key === "k" || key === "л") root.moveSelection(-1)
        else if (key === "l" || key === "д") root.switchFilter(1)
        else if (key === "h" || key === "р") root.switchFilter(-1)
        else if (key === "r" || key === "к") root.refresh()
        else if (key === "o" || key === "щ") root.openInHerdr(root.selectedItem)
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: root.herdrVersion !== "" ? "Агенты Herdr " + root.herdrVersion : "Агенты Herdr"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: root.summary
          color: root.stale || root.state === "waiting" ? root.warningColor : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Row {
          id: platesRow
          width: parent.width
          spacing: Style.space(6)
          visible: !root.stale

          Repeater {
            model: root.statPlates

            Rectangle {
              width: (platesRow.width - platesRow.spacing * 2) / 3
              height: Style.space(40)
              radius: Style.space(5)
              color: root.tileIdle
              border.width: 1
              border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)

              Column {
                anchors.centerIn: parent
                spacing: 1

                Text {
                  textFormat: Text.PlainText
                  width: parent.parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.value
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.caption
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }
              }
            }
          }
        }

        // Плитки-фильтры: числа по состояниям, клик = фильтр.
        Flow {
          width: parent.width
          spacing: Style.space(4)
          visible: !root.stale && root.filterTiles.length > 1

          Repeater {
            model: root.filterTiles

            Rectangle {
              height: Style.space(22)
              width: tileText.implicitWidth + Style.space(14)
              radius: Style.space(4)
              color: root.filterId === modelData.id ? root.rowSelected : root.tileIdle
              border.width: 1
              border.color: root.filterId === modelData.id
                ? root.accent
                : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)

              Text {
                id: tileText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label + " " + modelData.count
                color: root.filterId === modelData.id ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.filterId = modelData.id
                  root.detailOpen = false
                }
              }
            }
          }
        }

        PanelSeparator { foreground: root.foreground }

        Flickable {
          id: listView
          width: parent.width
          height: Math.min(listColumn.implicitHeight, Style.space(100))
          contentHeight: listColumn.implicitHeight
          contentWidth: width
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          visible: root.visibleItems.length > 0

          Column {
            id: listColumn
            width: listView.width
            spacing: Style.space(2)

            Repeater {
              model: root.visibleItems

              Rectangle {
                width: listColumn.width
                height: Style.space(20)
                radius: Style.space(3)
                color: root.selectedKey === root.itemKey(modelData) ? root.rowSelected : "transparent"

                Text {
                  id: rowGlyph
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(16)
                  textFormat: Text.PlainText
                  text: root.glyphFor(String(modelData.state))
                  color: root.stateColor(String(modelData.state))
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  id: rowTime
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.relTime(modelData.since)
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.left: rowGlyph.right
                  anchors.right: rowTime.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  text: (modelData.project ? modelData.project + " · " : "") + modelData.title
                  color: root.titleColor(modelData)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.selectedKey = root.itemKey(modelData)
                    root.detailOpen = true
                  }
                  onDoubleClicked: root.openInHerdr(modelData)
                }
              }
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.visibleItems.length === 0 && !root.stale
          text: root.items.length === 0 ? "Агентов в Herdr нет" : "В этом фильтре пусто"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.total > root.shown
          text: "Показано " + root.shown + " из " + root.total + " · ещё " + (root.total - root.shown)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        // Разбор выбранного агента: то, чего нет в компактной строке.
        Rectangle {
          width: parent.width
          visible: root.detailOpen && root.selectedItem !== null
          height: detailColumn.implicitHeight + Style.space(12)
          radius: Style.space(4)
          color: root.detailBg

          Column {
            id: detailColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(2)

            Repeater {
              model: root.detailLines

              Text {
                textFormat: Text.PlainText
                width: detailColumn.width
                text: modelData.text
                color: modelData.color
                wrapMode: Text.WordWrap
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
        }

        PanelSeparator {
          foreground: root.foreground
          visible: root.others.length > 0 || root.othersError !== ""
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.others.length > 0 || root.othersError !== ""
          text: "Другие агенты (вне Herdr)"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          model: root.others

          Text {
            textFormat: Text.PlainText
            width: column.width
            text: (modelData.label || "")
              + (modelData.project ? " · " + modelData.project : "")
              + " · " + modelData.title
              + (root.rowTokensText(modelData) !== "" ? " · " + root.rowTokensText(modelData) : "")
            color: modelData.state === "failed" ? root.alarmColor
              : (modelData.state === "working" ? root.accent : root.dim)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.othersTotal > root.others.length
          text: "…ещё " + (root.othersTotal - root.others.length) + " вне Herdr"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: root.othersError !== ""
          text: root.othersError
          color: root.warningColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Text {
          textFormat: Text.PlainText
          visible: root.lastError !== ""
          width: parent.width
          text: root.lastError
          color: root.warningColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        PanelSeparator { foreground: root.foreground }

        // Свежесть и обновление — в одной строке.
        Item {
          width: parent.width
          height: refreshButton.height

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: refreshButton.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.freshness
            color: root.stale ? root.warningColor : root.dim
            elide: Text.ElideRight
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Button {
            id: refreshButton
            anchors.right: parent.right
            width: Math.min(implicitWidth, Style.space(120))
            text: "Обновить"
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.refresh()
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: "j/k — выбор · h/l — фильтр · Enter — детали\no — к агенту в Herdr · r — обновить · Esc — закрыть"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }
      }
    }
  }

  // Тикаем раз в секунду, чтобы «12 мин» и «обновлено N назад» не застывали.
  // Процесс не запускает — только пересчёт строк.
  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: root.clockTick = (root.clockTick + 1) % 1000000
  }

  Timer {
    interval: root.refreshIntervalSec * 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: statusProcess
    running: false
    command: [root.statusScript]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyStatus(text) }
    stderr: StdioCollector { id: errCollector; waitForEnd: true }
    onExited: function(code) {
      // Ненулевой код без разобранного JSON — это ошибка чтения, а не «тихо».
      if (code !== 0 && root.lastError === "") {
        root.lastError = "Скрипт состояния завершился с кодом " + code
      }
    }
  }

  Process {
    id: focusProcess
    running: false
    command: []
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyFocusResult(text) }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && root.lastError === "") {
        root.lastError = "Переход в Herdr завершился с кодом " + code
      }
    }
  }
}
