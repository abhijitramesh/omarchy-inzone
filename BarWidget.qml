import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "abhijit.inzone"

  property var service: bar?.shell?.serviceFor(moduleName) ?? null
  property bool popupOpen: false
  property string selectedId: ""
  readonly property var devices: service?.devices ?? []
  readonly property var device: Model.selected(devices, selectedId)
  readonly property int battery: device?.values?.battery ?? -1
  readonly property bool charging: device?.values?.charging === 1
  readonly property var alertSettings: setting("alerts", ({}))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function close() { popupOpen = false }

  function saveAlert(key, value) {
    if (!device) return
    const all = Object.assign({}, alertSettings)
    all[device.id] = Object.assign({}, all[device.id], { [key]: value })
    bar?.shell?.updateEntryInline(moduleName, Object.assign({}, settings, { alerts: all }))
  }

  Binding {
    target: root.service
    when: root.service !== null
    property: "alertSettings"
    value: root.alertSettings
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    readonly property string icon: root.charging ? "󱐋" : root.battery >= 0 ? "󰋋" : "󰟎"
    readonly property string percentage: strings.t("percent").arg(Commons.I18n.formatNumber(root.battery))
    text: root.vertical || root.battery < 0 ? icon : strings.t("bar.battery").arg(icon).arg(percentage)
    tooltipText: root.battery >= 0 ? strings.t("bar.tooltip").arg(Model.name(root.device.id)).arg(percentage) : strings.t("title")
    dimmed: root.device?.status !== "connected"
    active: root.battery >= 0 && !root.charging && root.battery <= Model.threshold(root.alertSettings?.[root.device.id])
    onPressed: mouseButton => {
      if (mouseButton !== Qt.LeftButton) return
      root.popupOpen = !root.popupOpen
      if (root.popupOpen) root.service?.refresh()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: fittedContentWidth(Style.space(440))
    contentHeight: fittedContentHeight(card.implicitHeight)

    ControlCard {
      id: card
      anchors.fill: parent
      service: root.service
      devices: root.devices
      device: root.device
      preferences: root.alertSettings?.[root.device?.id] || ({})
      onSelected: deviceId => root.selectedId = deviceId
      onAlertChanged: (key, value) => root.saveAlert(key, value)
      onCloseRequested: root.close()
    }
  }
}
