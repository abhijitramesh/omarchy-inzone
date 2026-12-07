import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Flickable {
  id: root
  required property var service
  required property var device
  required property var devices
  required property var preferences
  signal selected(string deviceId)
  signal alertChanged(string key, var value)
  signal closeRequested()

  property string page: "audio"
  readonly property var values: device?.values || ({})
  readonly property bool connected: device?.status === "connected"
  readonly property bool hasMicStatus: values.micAttached !== undefined || values.micMuted !== undefined
  readonly property bool hasBluetoothStatus: values.bluetoothEnabled !== undefined
  readonly property bool busy: Boolean(service?.pending || service?.refreshing)
  readonly property color foreground: Commons.Color.popups.text
  readonly property color muted: Qt.darker(foreground, 1.38)
  readonly property var modes: [
    { value: "0", label: strings.t("mode.off") },
    { value: "1", label: strings.t("mode.anc") },
    { value: "2", label: strings.t("mode.ambient") }
  ]
  readonly property var languages: [
    { value: "0", label: strings.t("language.english") },
    { value: "1", label: strings.t("language.japanese") },
    { value: "2", label: strings.t("language.chinese") }
  ]
  readonly property var timers: [0, 5, 10, 15, 30, 60, 180].map(minutes => ({
    value: String(minutes), label: minutes ? strings.t("minutes").arg(Commons.I18n.formatNumber(minutes)) : strings.t("off")
  }))

  implicitHeight: content.implicitHeight
  contentWidth: width
  contentHeight: implicitHeight
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  interactive: contentHeight > height
  Keys.onEscapePressed: closeRequested()
  onPageChanged: contentY = 0

  function display(key) {
    const pending = service?.pending
    if (pending && pending.id === device?.id && pending.key === key) return pending.value
    return values[key]
  }

  function change(key, value) { service?.change(device, key, value) }

  function percent(n) { return strings.t("percent").arg(Commons.I18n.formatNumber(n)) }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Level: ColumnLayout {
    id: levelRow
    required property string title
    required property real current
    required property int maximum
    property int minimum: 0
    property int step: 1
    property bool balance: false
    property bool percentValue: false
    signal changed(int value)

    spacing: Style.space(1)
    Layout.fillWidth: true

    RowLayout {
      Layout.fillWidth: true
      Label { text: levelRow.title; Layout.fillWidth: true }
      Label {
        color: root.muted
        text: levelRow.balance
          ? strings.t("balance.value").arg(root.percent(100 - slider.liveValue)).arg(root.percent(slider.liveValue))
          : levelRow.percentValue ? root.percent(slider.liveValue) : Commons.I18n.formatNumber(slider.liveValue)
      }
    }
    PanelSlider {
      id: slider
      Layout.fillWidth: true
      minimum: levelRow.minimum
      maximum: levelRow.maximum
      step: levelRow.step
      value: levelRow.current
      integer: true
      trackColor: Style.selectedFillFor(root.foreground, Commons.Color.accent)
      fillColor: Style.selectedStateColor(root.foreground, Commons.Color.accent)
      knobColor: root.foreground
      activeFocusOnTab: true
      Accessible.role: Accessible.Slider
      Accessible.name: levelRow.title
      onReleased: next => levelRow.changed(Math.round(next / step) * step)
      Keys.onPressed: event => {
        const key = Util.readingKey(event)
        if (key !== Qt.Key_Left && key !== Qt.Key_Right) return
        levelRow.changed(Math.max(minimum, Math.min(maximum, Math.round(
          (value + (key === Qt.Key_Right ? step : -step)) / step) * step)))
        event.accepted = true
      }
    }
  }

  component Choice: Dropdown {
    implicitWidth: Style.space(240)
    Layout.fillWidth: true
    rowHeight: Style.space(31)
    foreground: root.foreground
  }

  component Switch: Toggle {
    Layout.fillWidth: true
    implicitHeight: Style.space(36)
    titleSize: Style.font.body
    foreground: root.foreground
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: checked
  }

  ColumnLayout {
    id: content
    width: root.width
    spacing: Style.space(12)

    RowLayout {
      spacing: Style.space(10)
      Layout.fillWidth: true
      BorderSurface {
        Layout.preferredWidth: Style.space(42)
        Layout.preferredHeight: Style.space(42)
        radius: Style.cornerRadius
        color: Style.normalFillFor(root.foreground, Commons.Color.accent)
        borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)
        Label {
          anchors.centerIn: parent
          font.pixelSize: Style.font.iconLarge
          text: root.device?.id === "054c:0ec2" ? "󱡏" : "󰋋"
        }
      }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(3)
        Label {
          visible: root.devices.length < 2
          Layout.fillWidth: true
          font.pixelSize: Style.font.subtitle
          font.bold: true
          text: Model.name(root.device?.id) || strings.t("title")
        }
        Choice {
          visible: root.devices.length > 1
          showLabel: false
          options: root.devices.map(d => ({ value: d.id, label: Model.name(d.id) }))
          value: root.device?.id || ""
          onChanged: id => root.selected(id)
        }
        Label {
          Layout.fillWidth: true
          color: root.muted
          font.pixelSize: Style.font.bodySmall
          text: strings.t(root.service?.failure === "backend" ? "status.backend"
            : !root.service?.ready ? "status.scanning"
            : root.connected ? "status.connected"
            : root.device?.status === "unreadable" ? "status.unreadable"
            : root.device ? "status.unlinked" : "status.noReceiver")
        }
      }
      Button {
        iconText: "󰑐"
        foreground: root.foreground
        focusable: true
        bordered: true
        tooltipText: strings.t("refresh")
        enabled: root.service !== null && !root.busy
        onClicked: root.service.refresh()
      }
    }

    RowLayout {
      visible: root.values.battery !== undefined || root.values.case !== undefined
        || root.values.left !== undefined || root.values.right !== undefined
      Layout.fillWidth: true
      spacing: Style.space(8)
      Repeater {
        model: root.device?.id === "054c:0ec2" ? ["left", "right", "case"] : ["battery"]
        delegate: BorderSurface {
          required property string modelData
          Layout.fillWidth: true
          implicitHeight: Style.space(46)
          radius: Style.cornerRadius
          color: Style.normalFillFor(root.foreground, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(7)
            Label {
              Layout.fillWidth: true
              color: root.muted
              text: strings.t(modelData === "battery" && root.values.charging === 1
                ? "battery.charging" : "battery." + modelData)
            }
            Label {
              font.bold: true
              text: root.values[modelData] === undefined ? "—" : root.percent(root.values[modelData])
            }
          }
        }
      }
    }

    ButtonGroup {
      visible: root.device !== null
      foreground: root.foreground
      background: Commons.Color.popups.background
      options: [
        { value: "audio", label: strings.t("tab.audio") },
        { value: "startup", label: strings.t("tab.startup") },
        { value: "alerts", label: strings.t("tab.alerts") }
      ]
      value: root.page
      onChanged: next => root.page = next
    }

    Label {
      Layout.fillWidth: true
      visible: root.service?.failure === "writeFailed"
      color: Commons.Color.urgent
      wrapMode: Text.WordWrap
      elide: Text.ElideNone
      text: strings.t("status.writeFailed")
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.space(10)
      visible: root.connected && root.page === "audio"

      RowLayout {
        Layout.fillWidth: true
        visible: root.hasMicStatus || root.hasBluetoothStatus
        Label {
          Layout.fillWidth: true
          color: root.muted
          visible: root.hasMicStatus
          text: strings.t(root.values.micAttached === 0 ? "mic.detached"
            : root.values.micMuted === 1 ? "mic.muted"
            : root.values.micMuted === 0 ? "mic.active" : "mic.attached")
        }
        Label {
          color: root.muted
          visible: root.hasBluetoothStatus
          text: strings.t(root.values.bluetoothEnabled === 0 ? "bluetooth.off"
            : root.values.bluetoothConnected === 1 ? "bluetooth.connected" : "bluetooth.waiting")
        }
      }

      Repeater {
        model: [
          { key: "volume", max: 30 },
          { key: "balance", max: 100 },
          { key: "sidetone", max: 10 }
        ]
        delegate: Level {
          required property var modelData
          visible: root.values[modelData.key] !== undefined
          title: strings.t("control." + modelData.key)
          current: root.display(modelData.key) ?? 0
          maximum: modelData.max
          balance: modelData.key === "balance"
          enabled: !root.busy
          onChanged: value => root.change(modelData.key, value)
        }
      }

      Label { visible: root.values.noise !== undefined; text: strings.t("control.noise") }
      ButtonGroup {
        visible: root.values.noise !== undefined
        options: root.modes
        value: String(root.display("noise"))
        foreground: root.foreground
        background: Commons.Color.popups.background
        fontSize: Style.font.bodySmall
        enabled: !root.busy
        onChanged: value => root.change("noise", Number(value))
      }
      Level {
        visible: root.display("noise") === 2 && root.values.ambient !== undefined
        title: strings.t("control.ambient")
        minimum: 1
        maximum: 20
        current: root.display("ambient") ?? minimum
        enabled: !root.busy
        onChanged: value => root.change("ambient", value)
      }
      Switch {
        visible: root.display("noise") === 2 && root.values.voiceFocus !== undefined
        label: strings.t("control.voiceFocus")
        checked: root.display("voiceFocus") === 1
        enabled: !root.busy
        onClicked: root.change("voiceFocus", checked ? 0 : 1)
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)
      visible: root.connected && root.page === "startup"
      Repeater {
        model: [
          { key: "bootNoise", options: root.modes.concat([{ value: "3", label: strings.t("remember") }]) },
          { key: "bootBluetooth", options: [
            { value: "0", label: strings.t("off") },
            { value: "1", label: strings.t("on") },
            { value: "2", label: strings.t("remember") }
          ] },
          { key: "autoOff", options: root.timers },
          { key: "language", options: root.languages }
        ]
        delegate: Choice {
          required property var modelData
          visible: root.values[modelData.key] !== undefined
          label: strings.t("control." + modelData.key)
          value: String(root.display(modelData.key) ?? "")
          options: modelData.options
          enabled: !root.busy
          onChanged: value => root.change(modelData.key, Number(value))
        }
      }
      Switch {
        visible: root.values.voicePrompts !== undefined
        label: strings.t("control.voicePrompts")
        checked: root.display("voicePrompts") === 1
        enabled: !root.busy
        onClicked: root.change("voicePrompts", checked ? 0 : 1)
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.space(5)
      visible: root.device !== null && root.page === "alerts"
      Repeater {
        model: ["battery", "charging", "micAttached", "micMuted", "bluetoothEnabled", "bluetoothConnected", "noise"]
        delegate: Switch {
          required property string modelData
          label: strings.t("notify." + modelData)
          checked: root.preferences[modelData] === true
          onClicked: root.alertChanged(modelData, !checked)
        }
      }
      Level {
        visible: root.preferences.battery === true
        title: strings.t("alert.threshold")
        current: Model.threshold(root.preferences)
        minimum: 5
        maximum: 50
        step: 5
        percentValue: true
        onChanged: value => root.alertChanged("threshold", Math.max(minimum, Math.min(maximum, value)))
      }
      Button {
        text: strings.t("alert.test")
        foreground: root.foreground
        focusable: true
        bordered: true
        onClicked: root.service?.testNotification(root.device?.id)
      }
    }
  }
}
