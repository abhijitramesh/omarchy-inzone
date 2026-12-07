.pragma library

function name(id) {
  if (id === "054c:0fa8") return "Sony INZONE H9 II"
  if (id === "054c:0ec2") return "Sony INZONE Buds"
  return ""
}

function selected(devices, id) {
  return devices.find(d => d.id === id) || devices.find(d => d.status === "connected") || devices[0] || null
}

function threshold(preferences) {
  const value = preferences?.threshold
  return Number.isInteger(value) && value >= 5 && value <= 50 ? value : 20
}

const changes = {
  micAttached: ["alert.micDetached", "alert.micAttached"],
  micMuted: ["alert.micUnmuted", "alert.micMuted"],
  bluetoothConnected: ["alert.bluetoothDisconnected", "alert.bluetoothConnected"],
  bluetoothEnabled: ["alert.bluetoothDisabled", "alert.bluetoothEnabled"],
  charging: ["alert.chargingStopped", "alert.chargingStarted"],
  noise: ["mode.off", "mode.anc", "mode.ambient"]
}

function stateAlerts(previous, current, preferences) {
  const events = []
  for (const key in changes) {
    const value = current[key]
    if (preferences[key] === true && Number.isInteger(value) && previous[key] !== undefined
        && previous[key] !== value && changes[key][value])
      events.push(changes[key][value])
  }
  return events
}
