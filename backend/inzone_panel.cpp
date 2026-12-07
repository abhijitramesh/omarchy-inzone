// SPDX-License-Identifier: GPL-3.0-or-later
#include "devices/protocols/sony_inzone_protocol.hpp"

#include <poll.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <iostream>
#include <map>
#include <sstream>
#include <thread>

namespace {

using namespace headsetcontrol;
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

struct Model {
  std::string_view id;
  uint16_t pid;
  bool buds;
};

constexpr std::array MODELS{
    Model{"054c:0fa8", 0x0fa8, false},
    Model{"054c:0ec2", 0x0ec2, true},
};

enum class Link { Missing, Unreadable, Unlinked, Connected };
using Values = std::map<std::string_view, int>;

struct Setting {
  std::string_view key;
  uint8_t event;
  int minimum;
  int maximum;
};

constexpr std::array SETTINGS{
    Setting{"volume", 0x21, 0, 30},      Setting{"balance", 0x22, 0, 100},
    Setting{"sidetone", 0x23, 0, 10},    Setting{"noise", 0x41, 0, 2},
    Setting{"ambient", 0x41, 1, 20},     Setting{"voiceFocus", 0x41, 0, 1},
    Setting{"bootNoise", 0x43, 0, 3},    Setting{"bootBluetooth", 0x63, 0, 2},
    Setting{"autoOff", 0x81, 0, 180},    Setting{"language", 0x83, 0, 2},
    Setting{"voicePrompts", 0x84, 0, 1},
};

bool valid(const Setting &setting, int value) {
  if (setting.key == "autoOff")
    return value == 0 || value == 5 || value == 10 || value == 15 ||
           value == 30 || value == 60 || value == 180;
  return value >= setting.minimum && value <= setting.maximum;
}

void addValue(Values &values, std::string_view key,
              std::span<const uint8_t> report, size_t index, int maximum,
              int minimum = 0) {
  if (index < report.size() && report[index] >= minimum &&
      report[index] <= maximum)
    values[key] = report[index];
}

class PanelDevice : public protocols::SonyINZONEProtocol {
public:
  explicit PanelDevice(Model model) : model_(model) {}

  std::vector<uint16_t> getProductIds() const override { return {model_.pid}; }
  std::string_view getDeviceName() const override { return model_.id; }
  int getCapabilities() const override { return 0; }

  std::string_view id() const { return model_.id; }

  void discover() {
    if (handle_)
      return;

    std::unique_ptr<hid_device_info, decltype(&hid_free_enumeration)> devices(
        hid_enumerate(VENDOR_SONY, model_.pid), hid_free_enumeration);
    const hid_device_info *selected = nullptr;
    for (auto *device = devices.get(); device; device = device->next) {
      if (device->usage_page == 0xFF04 && device->usage == 1) {
        selected = device;
        break;
      }
      if (!selected && (model_.buds || device->interface_number == 5))
        selected = device;
    }

    link_ = devices ? Link::Unreadable : Link::Missing;
    if (selected)
      handle_.reset(hid_open_path(selected->path));
    if (handle_) {
      link_ = Link::Unlinked;
      refresh();
    }
  }

  void refresh() {
    refresh_at_ = Clock::now() + 10s;
    if (!handle_)
      return;

    values_.clear();
    auto audio = request(0x06);
    if (!audio) {
      if (audio.error().code == DeviceError::Code::Timeout) {
        link_ = Link::Unlinked;
        refresh_at_ = Clock::now() + 3s;
      } else {
        handle_.reset();
        link_ = Link::Missing;
      }
      return;
    }

    // Sony's bulk audio report uses different offsets on the Buds.
    // 0xff denotes an absent or unknown battery.
    if (model_.buds) {
      addValue(values_, "left", *audio, 2, 100);
      addValue(values_, "right", *audio, 4, 100);
      addValue(values_, "case", *audio, 6, 100);
      for (auto key : {"left", "right"}) {
        if (auto level = values_.find(key); level != values_.end()) {
          auto battery = values_.find("battery");
          values_["battery"] = battery == values_.end()
                                   ? level->second
                                   : std::min(battery->second, level->second);
        }
      }
    } else {
      addValue(values_, "battery", *audio, 2, 100);
    }

    if (!values_.contains("battery")) {
      link_ = Link::Unlinked;
      refresh_at_ = Clock::now() + 3s;
      return;
    }

    link_ = Link::Connected;
    addValue(values_, "charging", *audio, 1, 1);
    addValue(values_, "volume", *audio, model_.buds ? 8 : 4, 30);
    addValue(values_, "balance", *audio, model_.buds ? 10 : 6, 100);
    addValue(values_, "sidetone", *audio, model_.buds ? 11 : 7, 10);

    if (auto noise = request(0x07)) {
      addValue(values_, "micMuted", *noise, 0, 1);
      addValue(values_, "noise", *noise, 3, 2);
      addValue(values_, "ambient", *noise, 4, 20);
      addValue(values_, "voiceFocus", *noise, 6, 1);
    }

    if (auto system = request(0x08)) {
      addValue(values_, "bootNoise", *system, 0, 3);
      addValue(values_, "bluetoothEnabled", *system, 1, 1);
      addValue(values_, "bluetoothConnected", *system, 2, 1);
      addValue(values_, "bootBluetooth", *system, 4, 2);
      addValue(values_, "autoOff", *system, 5, 180);
      addValue(values_, "language", *system, 8, 2);
      addValue(values_, "voicePrompts", *system, 9, 1);
      addValue(values_, "micAttached", *system, 11, 1);
      if (values_.contains("micAttached"))
        values_["micAttached"] = 1 - values_["micAttached"];
    }
  }

  std::string_view set(std::string_view key, int value) {
    auto setting = std::ranges::find(SETTINGS, key, &Setting::key);
    if (setting == SETTINGS.end() || !valid(*setting, value))
      return "invalid";
    if (!handle_ || link_ != Link::Connected)
      return "disconnected";

    auto current = values_.find(key);
    if (current == values_.end())
      return "unavailable";
    if (current->second == value)
      return "";

    auto result = writeSetting(*setting, static_cast<uint8_t>(value));
    // Some firmware applies a SET asynchronously, and some settings
    // don't generate an acknowledgement. Read the result before reporting
    // success, without repeating a write that might have applied.
    std::this_thread::sleep_for(180ms);
    refresh();
    if (matches(key, value))
      return "";
    if (result && link_ == Link::Connected) {
      std::this_thread::sleep_for(320ms);
      refresh();
      if (matches(key, value))
        return "";
    }
    if (!result)
      std::cerr << "INZONE " << key << ": " << result.error().fullMessage()
                << '\n';
    return link_ == Link::Connected ? "unconfirmed" : "disconnected";
  }

  void tick() {
    bool changed = false;
    if (handle_) {
      for (int i = 0; i < 24; ++i) {
        std::array<uint8_t, REPORT_SIZE> bytes{};
        auto read = readHIDTimeout(handle_.get(), bytes, 0);
        if (!read) {
          if (read.error().code != DeviceError::Code::Timeout) {
            handle_.reset();
            values_.clear();
            link_ = Link::Missing;
          }
          break;
        }
        if (auto event = parseEvent(bytes);
            event && (event->event_type == ETYPE_NTFY_ACTIVE ||
                      event->event_type == ETYPE_NTFY))
          changed = true;
      }
    }
    const auto now = Clock::now();
    // Coalesce bursts of unsolicited events into one bulk status read.
    if (changed && link_ == Link::Connected)
      refresh_at_ = std::min(refresh_at_, std::max(now, last_read_ + 300ms));
    if (handle_ && now >= refresh_at_)
      refresh();
  }

  std::string json() const {
    if (link_ == Link::Missing)
      return "";
    auto state = link_ == Link::Connected  ? "connected"
                 : link_ == Link::Unlinked ? "unlinked"
                                           : "unreadable";
    // Model ids and keys come from fixed tables. Values are bounded bytes.
    auto result = std::format(R"({{"id":"{}","status":"{}","values":{{)",
                              model_.id, state);
    auto separator = "";
    for (const auto &[key, value] : values_) {
      result += std::format(R"({}"{}":{})", separator, key, value);
      separator = ",";
    }
    result += "}}";
    return result;
  }

private:
  Result<std::vector<uint8_t>> request(uint8_t event) {
    last_read_ = Clock::now();
    auto result =
        exchange(handle_.get(), ADDR_PC_TO_RX, event, ETYPE_GET, {}, 100);
    if (!result)
      return result.error();
    return std::move(result->payload);
  }

  Result<void> writeSetting(const Setting &setting, uint8_t value) {
    std::vector<uint8_t> payload{value};
    if (setting.event == EID_AMB_SETTING ||
        setting.event == EID_AUTO_POWER_OFF_SETTING) {
      // These writes carry companion values. Preserve the device's
      // current level, focus flag and configured timer as appropriate.
      auto existing = request(setting.event);
      if (!existing)
        return existing.error();
      const size_t expected = setting.event == EID_AMB_SETTING ? 4 : 2;
      if (existing->size() < expected)
        return DeviceError::protocolError("Incomplete INZONE setting");
      payload.assign(existing->begin(), existing->begin() + expected);
      if ((setting.key == "ambient" || setting.key == "voiceFocus") &&
          payload[0] != 2)
        return DeviceError::invalidParameter("Switch to Ambient first");
      const size_t index = setting.key == "ambient"      ? 1
                           : setting.key == "voiceFocus" ? 3
                                                         : 0;
      payload[index] = value;
      if (setting.key == "ambient")
        payload[2] = 0xFF;
    } else if (setting.event == EID_HEADPHONE_VOLUME) {
      payload = {0, value, 0xFF};
    } else if (setting.event == EID_SIDETONE_VOLUME) {
      payload = {value, 0xFF};
    }

    auto result = exchange(handle_.get(), ADDR_PC_TO_RX, setting.event,
                           ETYPE_SET, payload, 100);
    if (!result)
      return result.error();
    return {};
  }

  bool matches(std::string_view key, int value) const {
    const auto current = values_.find(key);
    return current != values_.end() && current->second == value;
  }

  Model model_;
  std::unique_ptr<hid_device, decltype(&hid_close)> handle_{nullptr, hid_close};
  Link link_ = Link::Missing;
  Values values_;
  Clock::time_point refresh_at_;
  Clock::time_point last_read_;
};

class PanelSession {
public:
  void discover() {
    for (auto &device : devices_)
      device.discover();
  }

  void refresh() {
    for (auto &device : devices_)
      device.refresh();
    discover();
  }

  void publish(bool force) {
    std::string state = R"({"type":"state","devices":[)";
    auto separator = "";
    for (const auto &device : devices_) {
      auto item = device.json();
      if (!item.empty()) {
        state += separator + item;
        separator = ",";
      }
    }
    state += "]}";
    if (force || state != previous_) {
      std::cout << state << std::endl;
      previous_ = std::move(state);
    }
  }

  void watch() {
    discover();
    publish(true);
    auto scan_at = Clock::now() + 3s;
    std::string commands;
    while (true) {
      pollfd input{.fd = STDIN_FILENO, .events = POLLIN, .revents = 0};
      int ready = poll(&input, 1, 180);
      if (ready < 0 && errno != EINTR)
        break;
      if (input.revents & POLLIN) {
        std::array<char, 256> chunk{};
        const auto count = read(input.fd, chunk.data(), chunk.size());
        if (count <= 0)
          break;
        commands.append(chunk.data(), static_cast<size_t>(count));
        while (true) {
          const auto newline = commands.find('\n');
          if (newline == std::string::npos)
            break;
          handleCommand(commands.substr(0, newline));
          commands.erase(0, newline + 1);
        }
        if (commands.size() > 128)
          break;
      } else if (input.revents & (POLLHUP | POLLERR | POLLNVAL)) {
        break;
      }

      if (Clock::now() >= scan_at) {
        discover();
        scan_at = Clock::now() + 3s;
      }
      for (auto &device : devices_)
        device.tick();
      publish(false);
    }
  }

private:
  void handleCommand(const std::string &line) {
    if (line == "refresh") {
      refresh();
      publish(true);
      std::cout << R"({"type":"refreshed"})" << std::endl;
      return;
    }

    std::istringstream command(line);
    std::string verb, id, key, extra;
    int value = 0;
    std::string_view error = "invalid";
    if ((command >> verb >> id >> key >> value) && verb == "set" &&
        !(command >> extra)) {
      auto device = std::ranges::find(devices_, id, &PanelDevice::id);
      if (device != devices_.end())
        error = device->set(key, value);
    }
    publish(true);
    std::cout << std::format(R"({{"type":"result","error":"{}"}})", error)
              << std::endl;
  }

  std::array<PanelDevice, MODELS.size()> devices_{PanelDevice(MODELS[0]),
                                                  PanelDevice(MODELS[1])};
  std::string previous_;
};

} // namespace

int inzone_panel_main(bool watch) {
  if (hid_init() != 0)
    return 1;
  {
    PanelSession session;
    if (watch)
      session.watch();
    else {
      session.discover();
      session.publish(true);
    }
  }
  hid_exit();
  return 0;
}
