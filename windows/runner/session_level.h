#pragma once

#include <windows.h>
#include <audiopolicy.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <atomic>
#include <chrono>
#include <thread>

// Read only this process's playback-session meter. Never open a capture
// device or an endpoint-wide meter. All COM calls stay off the UI thread.
class SessionLevel {
 public:
  SessionLevel() = default;
  SessionLevel(const SessionLevel&) = delete;
  SessionLevel& operator=(const SessionLevel&) = delete;
  ~SessionLevel() {
    stop_ = true;
    if (worker_.joinable()) worker_.join();
  }

  double Read() {
    until_ = GetTickCount64() + 550;
    if (!running_.exchange(true)) {
      if (worker_.joinable()) worker_.join();
      worker_ = std::thread([this] {
        if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
          Monitor();
          CoUninitialize();
        }
        level_ = 0.0f;
        running_ = false;
      });
    }
    return static_cast<double>(level_.load());
  }

 private:
  template <typename T>
  using Ptr = Microsoft::WRL::ComPtr<T>;

  bool Connect(Ptr<IAudioSessionControl2>& control,
               Ptr<IAudioMeterInformation>& meter) {
    Ptr<IMMDeviceEnumerator> devices;
    Ptr<IMMDevice> output;
    Ptr<IAudioSessionManager2> manager;
    Ptr<IAudioSessionEnumerator> sessions;
    int count = 0;
    if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&devices))) ||
        FAILED(devices->GetDefaultAudioEndpoint(eRender, eMultimedia,
                                                &output)) ||
        FAILED(output->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL,
                                nullptr, reinterpret_cast<void**>(
                                    manager.GetAddressOf()))) ||
        FAILED(manager->GetSessionEnumerator(&sessions)) ||
        FAILED(sessions->GetCount(&count))) {
      return false;
    }
    for (int i = 0; i < count; ++i) {
      Ptr<IAudioSessionControl> session;
      DWORD pid = 0;
      AudioSessionState state = AudioSessionStateInactive;
      if (SUCCEEDED(sessions->GetSession(i, &session)) &&
          SUCCEEDED(session.As(&control)) &&
          control->GetProcessId(&pid) == S_OK && pid == GetCurrentProcessId() &&
          SUCCEEDED(control->GetState(&state)) &&
          state == AudioSessionStateActive && SUCCEEDED(control.As(&meter))) {
        return true;
      }
    }
    return false;
  }

  void Monitor() {
    Ptr<IAudioSessionControl2> control;
    Ptr<IAudioMeterInformation> meter;
    ULONGLONG retry = 0;
    while (!stop_ && GetTickCount64() < until_) {
      if (!meter && GetTickCount64() >= retry) {
        Connect(control, meter);
        retry = GetTickCount64() + 1500;
      }
      float peak = 0.0f;
      AudioSessionState state = AudioSessionStateInactive;
      if (meter && (FAILED(control->GetState(&state)) ||
                    state != AudioSessionStateActive ||
                    FAILED(meter->GetPeakValue(&peak)))) {
        meter.Reset();
        control.Reset();
      }
      level_ = peak;
      std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
  }

  std::atomic<bool> running_{false};
  std::atomic<bool> stop_{false};
  std::atomic<ULONGLONG> until_{0};
  std::atomic<float> level_{0.0f};
  std::thread worker_;
};
