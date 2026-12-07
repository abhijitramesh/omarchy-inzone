import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Model.js" as Model

Item {
  id: root

  property var alertSettings: ({})
  property var devices: []
  property var pending: null
  property bool ready: false
  property bool refreshing: false
  property string failure: ""
  property var warned: ({})
  readonly property string executable: decodeURIComponent(String(Qt.resolvedUrl("bin/headsetcontrol")).slice(7))

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function refresh() {
    if (pending || refreshing) return
    failure = ""
    if (!watcher.running) {
      watcher.running = true
      startupCheck.restart()
      return
    }
    refreshing = true
    watchdog.restart()
    watcher.write("refresh\n")
  }

  function change(device, key, value) {
    if (!watcher.running || refreshing || pending || device?.status !== "connected"
        || !Model.name(device.id) || !/^[a-zA-Z]+$/.test(key) || !Number.isInteger(value)
        || device.values[key] === undefined || device.values[key] === value)
      return
    failure = ""
    pending = { id: device.id, key: key, value: value }
    watchdog.restart()
    watcher.write(["set", device.id, key, value].join(" ") + "\n")
  }

  // Titles use a fixed model name and bodies use only catalog text or a
  // formatted battery value. No HID strings enter the notification renderer.
  function notify(id, text, urgent) {
    Quickshell.execDetached(["notify-send", "--app-name=INZONE", "--icon=audio-headphones",
      urgent ? "--urgency=critical" : "--urgency=normal", "--", Model.name(id) || "INZONE", text])
  }

  function testNotification(id) {
    notify(id, strings.t("alert.testMessage"), false)
  }

  onAlertSettingsChanged: if (ready) updateAlerts(devices)

  function updateAlerts(snapshot) {
    const nextWarned = {}
    for (const device of snapshot) {
      if (device.status !== "connected") continue
      const preferences = alertSettings?.[device.id] || {}
      const old = devices.find(d => d.id === device.id && d.status === "connected")
      if (old) {
        for (const key of Model.stateAlerts(old.values, device.values, preferences))
          notify(device.id, strings.t(key), false)
      }

      const battery = device.values.battery
      if (preferences.battery === true && Number.isInteger(battery)
          && battery <= Model.threshold(preferences) && device.values.charging === 0) {
        nextWarned[device.id] = true
        if (!warned[device.id])
          notify(device.id, strings.t("alert.lowBattery").arg(Commons.I18n.formatNumber(battery)), true)
      }
    }
    warned = nextWarned
  }

  function readLine(line) {
    if (line.length > 8192) return
    let reply
    try { reply = JSON.parse(line) } catch (e) { return }
    if (reply?.type === "state" && Array.isArray(reply.devices)) {
      const snapshot = reply.devices.slice(0, 2).filter(d => d && Model.name(d.id)
        && ["connected", "unlinked", "unreadable"].includes(d.status) && d.values && typeof d.values === "object")
      updateAlerts(snapshot)
      devices = snapshot
      ready = true
    } else if (reply?.type === "refreshed" && refreshing) {
      refreshing = false
      watchdog.stop()
    } else if (reply?.type === "result" && pending) {
      watchdog.stop()
      pending = null
      failure = reply.error ? "writeFailed" : ""
    }
  }

  Process {
    id: watcher
    command: [root.executable, "--inzone-watch"]
    stdinEnabled: true

    stdout: SplitParser { onRead: line => root.readLine(line) }
    stderr: SplitParser { onRead: line => console.warn("INZONE:", line.slice(0, 400)) }

    onExited: {
      watchdog.stop()
      root.pending = null
      root.refreshing = false
      root.ready = false
      root.devices = []
      root.failure = "backend"
      retry.restart()
    }
  }

  Timer {
    id: retry
    interval: 5000
    onTriggered: if (!watcher.running) watcher.running = true
  }
  Timer {
    id: watchdog
    interval: 8000
    onTriggered: {
      root.failure = "backend"
      watcher.running = false
    }
  }

  Component.onCompleted: {
    watcher.running = true
    startupCheck.start()
  }

  Timer {
    id: startupCheck
    interval: 4500
    onTriggered: {
      if (!watcher.running && !root.ready) root.failure = "backend"
    }
  }

  IpcHandler {
    target: "abhijit.inzone"
    function status(): string { return JSON.stringify(root.devices) }
    function refresh(): void { root.refresh() }
  }
}
