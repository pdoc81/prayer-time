import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Waktu Solat for Omarchy. Times come from JAKIM e-Solat through bin/solat
// (fetched once a month per zone, cached). The bar shows the next prayer; at
// Subuh, Zohor, Asar, Maghrib and Isyak it notifies and plays the azan in a
// detached mpv. Left click opens the day's times; right click stops the azan.
Panel {
  id: root
  moduleName: "pdoc81.waktu-solat"
  ipcTarget: "waktu-solat"
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string zone: {
    var z = String(setting("zone", "WLY01")).trim().toUpperCase()
    return /^[A-Z]{3}[0-9]{2}$/.test(z) ? z : "WLY01"
  }
  readonly property bool azanEnabled: setting("azan", true) === true
  readonly property string script: Qt.resolvedUrl("bin/solat").toString().replace("file://", "")
  readonly property string iconMosque: String.fromCodePoint(0xF1827)

  readonly property var order: ["fajr", "syuruk", "dhuhr", "asr", "maghrib", "isha"]
  readonly property var azanPrayers: ["fajr", "dhuhr", "asr", "maghrib", "isha"]
  readonly property var months: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

  property var days: ({})          // "23-Nov-2026" -> { hijri, fajr: minutes, ... }
  property string loadedZone: ""
  property bool failed: false
  property date now: new Date()
  property string lastFired: ""
  property bool azanPlaying: false

  function dayKey(d) {
    return (d.getDate() < 10 ? "0" : "") + d.getDate() + "-" + months[d.getMonth()] + "-" + d.getFullYear()
  }
  function hhmm(m) { return (m < 600 ? "0" : "") + Math.floor(m / 60) + ":" + (m % 60 < 10 ? "0" : "") + (m % 60) }

  // e-Solat output is untrusted: keep only well-formed dates and HH:MM times.
  function loadDays(raw) {
    var map = {}, n = 0
    try {
      var list = JSON.parse(raw)
      for (var i = 0; Array.isArray(list) && i < list.length && i < 31; i++) {
        var e = list[i]
        if (!e || !/^[0-9]{2}-[A-Z][a-z]{2}-[0-9]{4}$/.test(e.date)) continue
        var day = { hijri: /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(e.hijri) ? e.hijri : "" }, ok = true
        for (var j = 0; j < order.length; j++) {
          var m = /^([01][0-9]|2[0-3]):([0-5][0-9])/.exec(e[order[j]])
          if (!m) { ok = false; break }
          day[order[j]] = Number(m[1]) * 60 + Number(m[2])
        }
        if (ok) { map[e.date] = day; n++ }
      }
    } catch (err) {}
    root.days = map
    root.failed = n === 0
  }

  readonly property var today: days[dayKey(now)] || null
  readonly property int nowMins: now.getHours() * 60 + now.getMinutes()
  // Next azan prayer; after Isyak it is tomorrow's Subuh.
  readonly property var next: {
    if (!today) return null
    for (var i = 0; i < azanPrayers.length; i++)
      if (today[azanPrayers[i]] > nowMins) return { id: azanPrayers[i], mins: today[azanPrayers[i]], wait: today[azanPrayers[i]] - nowMins }
    // shortcut: on the last day of the month this reuses today's Subuh; it is a minute or so off.
    var tmr = days[dayKey(new Date(now.getTime() + 86400000))] || today
    return { id: "fajr", mins: tmr.fajr, wait: tmr.fajr + 1440 - nowMins }
  }
  readonly property string waitText: next ? (next.wait >= 60 ? Math.floor(next.wait / 60) + "h " : "") + (next.wait % 60) + "m" : ""

  function tick() {
    root.now = new Date()
    if (zone !== loadedZone || (!today && !failed)) { fetchTimes(); return }
    if (!today || !azanEnabled) return
    for (var i = 0; i < azanPrayers.length; i++) {
      var id = azanPrayers[i], key = dayKey(now) + id
      if (today[id] === nowMins && lastFired !== key) { lastFired = key; fire(id) }
    }
  }

  function fetchTimes() {
    if (timesProc.running) return
    root.loadedZone = zone
    timesProc.command = [script, "times", zone]
    timesProc.running = true
  }

  function fire(id) {
    Quickshell.execDetached(["notify-send", "-a", "Waktu Solat", "-i", "appointment-soon",
      strings.t("notifyTitle").arg(strings.t(id)), strings.t("notifyBody").arg(hhmm(today[id])).arg(zone)])
    playAzan(true)
  }
  function playAzan(pauseRadio) { root.azanPlaying = true; Quickshell.execDetached([script, "azan"].concat(pauseRadio === true ? ["--pause-radio"] : [])) }
  function stopAzan() { root.azanPlaying = false; Quickshell.execDetached([script, "stop"]) }

  IpcHandler {
    target: "waktu-solat"
    function toggle() { root.toggle() }
    function azan() { root.playAzan() }
    function stop() { root.stopAzan() }
  }

  Process {
    id: timesProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.loadDays(text) }
    onExited: function(code) { if (code !== 0) root.failed = true }
  }

  // Minute precision is enough; 15 s ticks never skip a minute.
  Timer { interval: 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.tick() }
  // After a failed fetch, try again every 10 minutes.
  Timer { interval: 600000; running: root.failed; repeat: true; onTriggered: { root.failed = false; root.fetchTimes() } }

  Process {
    id: playingProc
    command: [root.script, "playing"]
    onExited: function(code) { if (code !== 0) root.azanPlaying = false }
  }
  Timer { interval: 3000; running: root.azanPlaying; repeat: true; onTriggered: if (!playingProc.running) playingProc.running = true }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconMosque
    labelText: root.next && !vertical ? strings.t(root.next.id) + " " + root.hhmm(root.next.mins) : ""
    slotSize: Style.bar.iconSlot * (labelText === "" ? 1 : 1.4 + labelText.length * 0.42)
    tooltipText: ""
    onPressed: function(b) {
      if (b === Qt.RightButton) root.stopAzan()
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
    contentWidth: panel.fittedContentWidth(Style.space(300))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        PanelHero {
          width: parent.width
          title: root.next ? strings.t(root.next.id) + "  " + root.hhmm(root.next.mins) : strings.t("title")
          meta: root.next ? strings.t("in").arg(root.waitText).toUpperCase()
            : (root.failed ? strings.t("failed").arg(root.zone) : strings.t("loading")).toUpperCase()
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: root.iconMosque
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
        }

        Column {
          width: parent.width
          visible: root.today !== null
          spacing: Style.space(4)
          Repeater {
            model: root.order
            Item {
              required property string modelData
              readonly property bool isNext: root.next !== null && root.next.id === modelData && root.next.wait < 1440 - root.nowMins
              readonly property bool past: root.today !== null && root.today[modelData] <= root.nowMins
              width: parent.width
              height: Style.space(22)
              opacity: past && !isNext ? 0.45 : 1
              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t(modelData)
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: isNext
              }
              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.today ? root.hhmm(root.today[modelData]) : ""
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: isNext
              }
            }
          }
        }

        Button {
          width: parent.width
          text: root.azanPlaying ? strings.t("stopAzan") : strings.t("testAzan")
          foreground: root.foreground
          fontFamily: root.fontFamily
          bordered: true
          onClicked: root.azanPlaying ? root.stopAzan() : root.playAzan()
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: (root.today && root.today.hijri !== "" ? root.today.hijri + " H  ·  " : "") + strings.t("hint").arg(root.zone)
          wrapMode: Text.WordWrap
          color: root.foreground
          opacity: 0.5
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
