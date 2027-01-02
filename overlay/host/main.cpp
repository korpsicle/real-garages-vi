// rgvi-overlay-host.exe: transparent, click-through, topmost WebView2 overlay host
// for Real Garages VI (Rafi's Garage) using Win32 WS_EX_NOREDIRECTIONBITMAP +
// DirectComposition + CoreWebView2CompositionController.
//
// Features:
//   - WebView2 GPU hibernation via put_IsVisible(FALSE) 150ms after hiding
//   - Instant Alt+Tab focus tracking via SetWinEventHook + game exit wait via RegisterWaitForSingleObject
//   - Latest-frame batch coalescing & safe top-level JSON field extraction
//   - Virtual host mapping for UI and language packs (https://rgvi.local/)

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d11.h>
#include <dcomp.h>
#include <dxgi.h>
#include <objbase.h>
#include <shellapi.h>
#include <wrl.h>
#include <wrl/event.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>

#include "WebView2.h"
#include "WebView2EnvironmentOptions.h"

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;

namespace {

constexpr UINT WM_APP_STDIN_MSG = WM_APP + 1;
constexpr UINT WM_APP_QUIT = WM_APP + 2;
constexpr UINT_PTR kTrackTimerId = 1;
constexpr UINT_PTR kHibernateTimerId = 2;
constexpr UINT kTrackActiveMs = 100;
constexpr UINT kTrackIdleMs = 1000;
constexpr UINT kHibernateDelayMs = 150;

HWND g_hwnd = nullptr;
HWND g_game_hwnd = nullptr;
DWORD g_game_pid = 0;
HANDLE g_game_proc = nullptr;
HANDLE g_proc_wait = nullptr;
HWINEVENTHOOK g_fg_hook = nullptr;

bool g_standalone = false;
int g_standalone_w = 0;
int g_standalone_h = 0;

std::wstring g_exe_dir;
std::wstring g_ui_dir;
std::wstring g_data_dir;

ComPtr<ID3D11Device> g_d3d_device;
ComPtr<IDCompositionDevice> g_dcomp_device;
ComPtr<IDCompositionTarget> g_dcomp_target;
ComPtr<IDCompositionVisual> g_dcomp_visual;

ComPtr<ICoreWebView2Environment> g_env;
ComPtr<ICoreWebView2CompositionController> g_comp_ctrl;
ComPtr<ICoreWebView2Controller> g_ctrl;
ComPtr<ICoreWebView2> g_webview;

std::mutex g_in_mu;
std::deque<std::string> g_in_queue;
std::atomic<bool> g_stopping{false};
std::atomic<bool> g_ui_ready{false};
std::atomic<bool> g_ready_sent{false};

bool g_visible = false;
RECT g_last_rect = {0, 0, 0, 0};
bool g_is_shown = false;
bool g_wv_visible = true;
bool g_hibernate_pending = false;
UINT g_timer_interval = 0;
int g_cur_w = 0;
int g_cur_h = 0;

std::mutex g_out_mu;

void write_stdout_line(const std::string& json) {
    std::lock_guard<std::mutex> lk(g_out_mu);
    std::string line = json;
    if (line.empty() || line.back() != '\n') line.push_back('\n');
    HANDLE hOut = GetStdHandle(STD_OUTPUT_HANDLE);
    if (!hOut || hOut == INVALID_HANDLE_VALUE) return;
    const char* p = line.data();
    size_t rem = line.size();
    while (rem > 0) {
        DWORD w = 0;
        if (!WriteFile(hOut, p, static_cast<DWORD>(rem), &w, nullptr) || w == 0) break;
        p += w;
        rem -= w;
    }
}

void emit_error(const std::string& msg) {
    std::string escaped;
    escaped.reserve(msg.size() + 16);
    for (unsigned char c : msg) {
        if (c == '\\' || c == '"') {
            escaped.push_back('\\');
            escaped.push_back(static_cast<char>(c));
        } else if (c < 0x20) {
            escaped.push_back(' ');
        } else {
            escaped.push_back(static_cast<char>(c));
        }
    }
    write_stdout_line("{\"t\":\"error\",\"msg\":\"" + escaped + "\"}");
}

void emit_ready_line() {
    int w = g_cur_w > 0 ? g_cur_w : GetSystemMetrics(SM_CXSCREEN);
    int h = g_cur_h > 0 ? g_cur_h : GetSystemMetrics(SM_CYSCREEN);
    write_stdout_line("{\"t\":\"ready\",\"w\":" + std::to_string(w) + ",\"h\":" + std::to_string(h) + "}");
}

void emit_ready_once() {
    if (g_ready_sent.exchange(true)) return;
    emit_ready_line();
}

void emit_ready_if_ui_ready() {
    if (g_ui_ready.load()) {
        g_ready_sent.store(true);
        emit_ready_line();
    }
}

// Lightweight top-level JSON string field extractor (safe against nested payload strings).
std::string extract_json_str(const std::string& json, const char* key) {
    std::string needle = std::string("\"") + key + "\"";
    int depth = 0;
    bool in_str = false;
    for (size_t i = 0; i < json.size(); ++i) {
        char c = json[i];
        if (in_str) {
            if (c == '\\' && i + 1 < json.size()) { ++i; continue; }
            if (c == '"') in_str = false;
            continue;
        }
        if (c == '{') { ++depth; continue; }
        if (c == '}') { --depth; continue; }
        if (c == '"') {
            if (depth == 1 && json.compare(i, needle.size(), needle) == 0) {
                size_t j = i + needle.size();
                while (j < json.size() && (json[j] == ' ' || json[j] == '\t' || json[j] == '\r' || json[j] == '\n')) ++j;
                if (j < json.size() && json[j] == ':') {
                    ++j;
                    while (j < json.size() && (json[j] == ' ' || json[j] == '\t' || json[j] == '\r' || json[j] == '\n')) ++j;
                    if (j < json.size() && json[j] == '"') {
                        ++j;
                        std::string val;
                        while (j < json.size() && json[j] != '"') {
                            if (json[j] == '\\' && j + 1 < json.size()) ++j;
                            val.push_back(json[j++]);
                        }
                        return val;
                    }
                }
            }
            in_str = true;
        }
    }
    return {};
}

std::wstring utf8_to_wide(const std::string& s) {
    if (s.empty()) return {};
    int need = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (need <= 0) return {};
    std::wstring out(static_cast<size_t>(need), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), need);
    return out;
}

std::string wide_to_utf8(const std::wstring& s) {
    if (s.empty()) return {};
    int need = WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0, nullptr, nullptr);
    if (need <= 0) return {};
    std::string out(static_cast<size_t>(need), '\0');
    WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), need, nullptr, nullptr);
    return out;
}

void resolve_dirs() {
    wchar_t buf[MAX_PATH * 2]{};
    DWORD n = GetModuleFileNameW(nullptr, buf, static_cast<DWORD>(std::size(buf)));
    std::wstring path(buf, n);
    size_t slash = path.find_last_of(L"\\/");
    g_exe_dir = (slash == std::wstring::npos) ? L"." : path.substr(0, slash);
    g_ui_dir = g_exe_dir + L"\\ui";
    g_data_dir = g_exe_dir + L"\\EBWebView";
    CreateDirectoryW(g_data_dir.c_str(), nullptr);
}

struct FindWinCtx {
    DWORD pid;
    HWND best;
    LONG best_area;
};

BOOL CALLBACK enum_win_proc(HWND hwnd, LPARAM lparam) {
    auto* ctx = reinterpret_cast<FindWinCtx*>(lparam);
    if (hwnd == g_hwnd) return TRUE;
    if (!IsWindowVisible(hwnd)) return TRUE;
    DWORD wpid = 0;
    GetWindowThreadProcessId(hwnd, &wpid);
    if (wpid != ctx->pid) return TRUE;
    LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    if (ex & WS_EX_TOOLWINDOW) return TRUE;
    RECT rc{};
    if (!GetClientRect(hwnd, &rc)) return TRUE;
    LONG w = rc.right - rc.left;
    LONG h = rc.bottom - rc.top;
    if (w < 320 || h < 200) return TRUE;
    LONG area = w * h;
    if (area > ctx->best_area) {
        ctx->best_area = area;
        ctx->best = hwnd;
    }
    return TRUE;
}

HWND find_game_window() {
    if (g_game_hwnd && IsWindow(g_game_hwnd) && IsWindowVisible(g_game_hwnd)) {
        DWORD wpid = 0;
        GetWindowThreadProcessId(g_game_hwnd, &wpid);
        if (wpid == g_game_pid) return g_game_hwnd;
    }
    FindWinCtx ctx{g_game_pid, nullptr, 0};
    EnumWindows(enum_win_proc, reinterpret_cast<LPARAM>(&ctx));
    g_game_hwnd = ctx.best;
    return g_game_hwnd;
}

bool game_alive() {
    if (g_standalone) return true;
    if (!g_game_proc) return false;
    DWORD code = 0;
    if (!GetExitCodeProcess(g_game_proc, &code)) return false;
    return code == STILL_ACTIVE;
}

void set_track_timer(UINT ms) {
    if (!g_hwnd || g_timer_interval == ms) return;
    g_timer_interval = ms;
    SetTimer(g_hwnd, kTrackTimerId, ms, nullptr);
}

void schedule_hibernate() {
    if (!g_hwnd || !g_ctrl || !g_ui_ready.load() || !g_wv_visible) return;
    if (!g_hibernate_pending) {
        g_hibernate_pending = true;
        SetTimer(g_hwnd, kHibernateTimerId, kHibernateDelayMs, nullptr);
    }
}

void cancel_hibernate() {
    if (g_hibernate_pending && g_hwnd) {
        KillTimer(g_hwnd, kHibernateTimerId);
        g_hibernate_pending = false;
    }
}

void update_bounds_and_visibility() {
    if (!g_hwnd) return;
    if (!g_standalone && !game_alive()) {
        PostMessageW(g_hwnd, WM_APP_QUIT, 0, 0);
        return;
    }

    set_track_timer(g_visible ? kTrackActiveMs : kTrackIdleMs);

    RECT target{};
    bool should_show = g_visible && g_ui_ready.load();

    if (should_show) {
        if (g_standalone) {
            int sw = g_standalone_w > 0 ? g_standalone_w : GetSystemMetrics(SM_CXSCREEN);
            int sh = g_standalone_h > 0 ? g_standalone_h : GetSystemMetrics(SM_CYSCREEN);
            target = {0, 0, sw, sh};
        } else {
            HWND gw = find_game_window();
            if (!gw || IsIconic(gw)) {
                should_show = false;
            } else {
                HWND fg = GetForegroundWindow();
                DWORD fg_pid = 0;
                if (fg) GetWindowThreadProcessId(fg, &fg_pid);
                if (fg_pid != g_game_pid) {
                    should_show = false;
                } else {
                    RECT cr{};
                    GetClientRect(gw, &cr);
                    POINT tl{cr.left, cr.top};
                    POINT br{cr.right, cr.bottom};
                    ClientToScreen(gw, &tl);
                    ClientToScreen(gw, &br);
                    target = {tl.x, tl.y, br.x, br.y};
                    if (target.right - target.left <= 0 || target.bottom - target.top <= 0) {
                        should_show = false;
                    }
                }
            }
        }
    }

    if (!should_show) {
        if (g_is_shown) {
            ShowWindow(g_hwnd, SW_HIDE);
            g_is_shown = false;
        }
        // Hibernate WebView2 GPU surfaces shortly after hiding so idle overhead is near zero.
        schedule_hibernate();
        return;
    }

    cancel_hibernate();

    int tw = target.right - target.left;
    int th = target.bottom - target.top;
    bool need_commit = false;

    if (tw != g_cur_w || th != g_cur_h) {
        g_cur_w = tw;
        g_cur_h = th;
        if (g_ctrl) {
            RECT b{0, 0, tw, th};
            g_ctrl->put_Bounds(b);
            need_commit = true;
        }
    }
    if (g_ctrl && !g_wv_visible) {
        g_ctrl->put_IsVisible(TRUE);
        g_wv_visible = true;
        need_commit = true;
    }
    if (need_commit && g_dcomp_device) {
        g_dcomp_device->Commit();
    }

    bool moved = std::memcmp(&target, &g_last_rect, sizeof(RECT)) != 0;
    if (moved || !g_is_shown) {
        SetWindowPos(
            g_hwnd,
            HWND_TOPMOST,
            target.left, target.top, tw, th,
            SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
        g_last_rect = target;
        g_is_shown = true;
    }
}

void dispatch_to_webview(const std::string& json) {
    if (g_webview && g_ui_ready.load()) {
        std::wstring wjson = utf8_to_wide(json);
        if (!wjson.empty()) {
            g_webview->PostWebMessageAsJson(wjson.c_str());
        }
    }
}

void process_batch(const std::deque<std::string>& batch) {
    bool has_state = false;
    std::string latest_state;
    std::string latest_type;
    bool saw_hello = false;

    for (const auto& json : batch) {
        std::string t = extract_json_str(json, "t");
        if (t == "shutdown") {
            PostMessageW(g_hwnd, WM_APP_QUIT, 0, 0);
            return;
        }
        if (t == "hello" || t == "warm") {
            saw_hello = true;
            continue;
        }
        has_state = true;
        latest_state = json;
        latest_type = t;
    }

    if (saw_hello) {
        emit_ready_if_ui_ready();
    }

    if (has_state) {
        g_visible = (latest_type != "hide");
        dispatch_to_webview(latest_state);
    }

    update_bounds_and_visibility();
}

void stdin_reader_loop() {
    HANDLE hIn = GetStdHandle(STD_INPUT_HANDLE);
    if (!hIn || hIn == INVALID_HANDLE_VALUE) {
        if (!g_standalone) PostMessageW(g_hwnd, WM_APP_QUIT, 0, 0);
        return;
    }
    std::string buf;
    buf.reserve(8192);
    char chunk[2048];
    for (;;) {
        DWORD got = 0;
        if (!ReadFile(hIn, chunk, sizeof(chunk), &got, nullptr) || got == 0) {
            break;
        }
        buf.append(chunk, got);
        bool pushed = false;
        for (;;) {
            size_t nl = buf.find('\n');
            if (nl == std::string::npos) break;
            std::string line = buf.substr(0, nl);
            buf.erase(0, nl + 1);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (!line.empty()) {
                std::lock_guard<std::mutex> lk(g_in_mu);
                if (g_in_queue.size() > 32) g_in_queue.pop_front();
                g_in_queue.push_back(std::move(line));
                pushed = true;
            }
        }
        if (pushed && g_hwnd) {
            PostMessageW(g_hwnd, WM_APP_STDIN_MSG, 0, 0);
        }
        if (buf.size() > 262144) buf.clear();
    }
    if (!g_stopping.load() && g_hwnd) {
        PostMessageW(g_hwnd, WM_APP_QUIT, 0, 0);
    }
}

void CALLBACK on_win_event(
    HWINEVENTHOOK, DWORD event, HWND, LONG, LONG, DWORD, DWORD) {
    if (event == EVENT_SYSTEM_FOREGROUND && g_hwnd && !g_stopping.load()) {
        update_bounds_and_visibility();
    }
}

VOID CALLBACK on_game_exit(PVOID, BOOLEAN) {
    if (g_hwnd && !g_stopping.load()) {
        PostMessageW(g_hwnd, WM_APP_QUIT, 0, 0);
    }
}

HRESULT init_dcomp(HWND hwnd) {
    D3D_FEATURE_LEVEL levels[] = { D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0 };
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    HRESULT hr = D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags,
        levels, static_cast<UINT>(std::size(levels)), D3D11_SDK_VERSION,
        &g_d3d_device, nullptr, nullptr);
    if (FAILED(hr)) {
        hr = D3D11CreateDevice(
            nullptr, D3D_DRIVER_TYPE_WARP, nullptr, flags,
            levels, static_cast<UINT>(std::size(levels)), D3D11_SDK_VERSION,
            &g_d3d_device, nullptr, nullptr);
    }
    if (FAILED(hr)) return hr;

    ComPtr<IDXGIDevice> dxgi;
    hr = g_d3d_device.As(&dxgi);
    if (FAILED(hr)) return hr;

    hr = DCompositionCreateDevice(dxgi.Get(), IID_PPV_ARGS(&g_dcomp_device));
    if (FAILED(hr)) return hr;

    hr = g_dcomp_device->CreateTargetForHwnd(hwnd, TRUE, &g_dcomp_target);
    if (FAILED(hr)) return hr;

    hr = g_dcomp_device->CreateVisual(&g_dcomp_visual);
    if (FAILED(hr)) return hr;

    hr = g_dcomp_target->SetRoot(g_dcomp_visual.Get());
    if (FAILED(hr)) return hr;

    return g_dcomp_device->Commit();
}

HRESULT init_webview2(HWND hwnd) {
    auto opts = Make<CoreWebView2EnvironmentOptions>();
    // Keep timers responsive while window is WS_EX_NOACTIVATE, while letting DWM pace compositor vsync.
    // Never pass --disable-gpu-vsync so Chromium cannot spin uncapped against the game GPU.
    opts->put_AdditionalBrowserArguments(
        L"--disable-background-timer-throttling --disable-renderer-backgrounding");

    return CreateCoreWebView2EnvironmentWithOptions(
        nullptr,
        g_data_dir.c_str(),
        opts.Get(),
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [hwnd](HRESULT res, ICoreWebView2Environment* env) -> HRESULT {
                if (g_stopping.load() || !g_dcomp_device || !IsWindow(hwnd)) {
                    return S_OK;
                }
                if (FAILED(res) || !env) {
                    emit_error("WebView2 env failed: " + std::to_string(res));
                    PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                    return res;
                }
                g_env = env;
                ComPtr<ICoreWebView2Environment3> env3;
                HRESULT hr = env->QueryInterface(IID_PPV_ARGS(&env3));
                if (FAILED(hr) || !env3) {
                    emit_error("ICoreWebView2Environment3 unavailable");
                    PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                    return hr;
                }
                return env3->CreateCoreWebView2CompositionController(
                    hwnd,
                    Callback<ICoreWebView2CreateCoreWebView2CompositionControllerCompletedHandler>(
                        [hwnd](HRESULT cres, ICoreWebView2CompositionController* comp) -> HRESULT {
                            if (g_stopping.load() || !g_dcomp_device || !g_dcomp_visual || !IsWindow(hwnd)) {
                                if (comp) {
                                    ComPtr<ICoreWebView2Controller> tmp;
                                    if (SUCCEEDED(comp->QueryInterface(IID_PPV_ARGS(&tmp))) && tmp) tmp->Close();
                                }
                                return S_OK;
                            }
                            if (FAILED(cres) || !comp) {
                                emit_error("CompositionController failed: " + std::to_string(cres));
                                PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                                return cres;
                            }
                            g_comp_ctrl = comp;
                            if (FAILED(comp->QueryInterface(IID_PPV_ARGS(&g_ctrl)))) {
                                emit_error("Controller QI failed");
                                PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                                return E_FAIL;
                            }

                            ComPtr<ICoreWebView2Controller2> ctrl2;
                            if (SUCCEEDED(g_ctrl.As(&ctrl2))) {
                                COREWEBVIEW2_COLOR transparent = {0, 0, 0, 0};
                                ctrl2->put_DefaultBackgroundColor(transparent);
                            }

                            comp->put_RootVisualTarget(g_dcomp_visual.Get());
                            g_dcomp_device->Commit();

                            int w = g_cur_w > 0 ? g_cur_w : GetSystemMetrics(SM_CXSCREEN);
                            int h = g_cur_h > 0 ? g_cur_h : GetSystemMetrics(SM_CYSCREEN);
                            RECT bounds{0, 0, w, h};
                            g_ctrl->put_Bounds(bounds);
                            g_ctrl->put_IsVisible(TRUE);
                            g_wv_visible = true;

                            if (FAILED(g_ctrl->get_CoreWebView2(&g_webview)) || !g_webview) {
                                emit_error("get_CoreWebView2 failed");
                                PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                                return E_FAIL;
                            }

                            ComPtr<ICoreWebView2Settings> settings;
                            if (SUCCEEDED(g_webview->get_Settings(&settings)) && settings) {
                                settings->put_AreDefaultContextMenusEnabled(FALSE);
                                settings->put_AreDevToolsEnabled(FALSE);
                                settings->put_IsStatusBarEnabled(FALSE);
                                settings->put_IsZoomControlEnabled(FALSE);
                                settings->put_IsBuiltInErrorPageEnabled(FALSE);
                                settings->put_AreDefaultScriptDialogsEnabled(FALSE);
                            }

                            ComPtr<ICoreWebView2_3> wv3;
                            if (SUCCEEDED(g_webview.As(&wv3))) {
                                wv3->SetVirtualHostNameToFolderMapping(
                                    L"rgvi.local",
                                    g_ui_dir.c_str(),
                                    COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW);
                            }

                            EventRegistrationToken msg_tok{};
                            g_webview->add_WebMessageReceived(
                                Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                                    [hwnd](ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* args) -> HRESULT {
                                        if (g_stopping.load() || !IsWindow(hwnd)) return S_OK;
                                        LPWSTR raw = nullptr;
                                        if (SUCCEEDED(args->get_WebMessageAsJson(&raw)) && raw) {
                                            std::string msg = wide_to_utf8(raw);
                                            CoTaskMemFree(raw);
                                            if (extract_json_str(msg, "t") == "ui_ready") {
                                                g_ui_ready.store(true);
                                                emit_ready_once();
                                                update_bounds_and_visibility();
                                            }
                                        }
                                        return S_OK;
                                    }).Get(),
                                &msg_tok);

                            EventRegistrationToken proc_tok{};
                            g_webview->add_ProcessFailed(
                                Callback<ICoreWebView2ProcessFailedEventHandler>(
                                    [hwnd](ICoreWebView2*, ICoreWebView2ProcessFailedEventArgs* args) -> HRESULT {
                                        COREWEBVIEW2_PROCESS_FAILED_KIND kind{};
                                        if (args) args->get_ProcessFailedKind(&kind);
                                        emit_error("WebView2 process failed: " + std::to_string(static_cast<int>(kind)));
                                        if (IsWindow(hwnd)) PostMessageW(hwnd, WM_APP_QUIT, 0, 0);
                                        return S_OK;
                                    }).Get(),
                                &proc_tok);

                            EventRegistrationToken nav_tok{};
                            g_webview->add_NavigationCompleted(
                                Callback<ICoreWebView2NavigationCompletedEventHandler>(
                                    [hwnd](ICoreWebView2*, ICoreWebView2NavigationCompletedEventArgs* args) -> HRESULT {
                                        if (g_stopping.load() || !IsWindow(hwnd)) return S_OK;
                                        BOOL ok = FALSE;
                                        args->get_IsSuccess(&ok);
                                        if (!ok) {
                                            COREWEBVIEW2_WEB_ERROR_STATUS st{};
                                            args->get_WebErrorStatus(&st);
                                            emit_error("Navigation failed: " + std::to_string(static_cast<int>(st)));
                                        } else if (!g_ui_ready.load()) {
                                            g_ui_ready.store(true);
                                            emit_ready_once();
                                            update_bounds_and_visibility();
                                        }
                                        return S_OK;
                                    }).Get(),
                                &nav_tok);

                            g_webview->Navigate(L"https://rgvi.local/index.html");
                            return S_OK;
                        }).Get());
            }).Get());
}

LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_NCHITTEST:
        return HTTRANSPARENT;
    case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;
    case WM_ERASEBKGND:
        return 1;
    case WM_APP_STDIN_MSG: {
        std::deque<std::string> batch;
        {
            std::lock_guard<std::mutex> lk(g_in_mu);
            batch.swap(g_in_queue);
        }
        process_batch(batch);
        return 0;
    }
    case WM_TIMER:
        if (wp == kTrackTimerId) {
            update_bounds_and_visibility();
        } else if (wp == kHibernateTimerId) {
            cancel_hibernate();
            if (!g_is_shown && g_ctrl && g_wv_visible && g_ui_ready.load()) {
                g_ctrl->put_IsVisible(FALSE);
                g_wv_visible = false;
                if (g_dcomp_device) g_dcomp_device->Commit();
            }
        }
        return 0;
    case WM_APP_QUIT:
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        KillTimer(hwnd, kTrackTimerId);
        cancel_hibernate();
        g_stopping.store(true);
        if (g_fg_hook) {
            UnhookWinEvent(g_fg_hook);
            g_fg_hook = nullptr;
        }
        if (g_ctrl) g_ctrl->Close();
        g_webview.Reset();
        g_ctrl.Reset();
        g_comp_ctrl.Reset();
        g_env.Reset();
        g_dcomp_visual.Reset();
        g_dcomp_target.Reset();
        g_dcomp_device.Reset();
        g_d3d_device.Reset();
        PostQuitMessage(0);
        return 0;
    default:
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
}

void parse_args(LPWSTR cmdline) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(cmdline, &argc);
    if (!argv) return;
    for (int i = 1; i < argc; ++i) {
        if (std::wcscmp(argv[i], L"--pid") == 0 && i + 1 < argc) {
            g_game_pid = static_cast<DWORD>(_wtoi(argv[++i]));
        } else if (std::wcscmp(argv[i], L"--standalone") == 0) {
            g_standalone = true;
        } else if (std::wcscmp(argv[i], L"--w") == 0 && i + 1 < argc) {
            g_standalone_w = _wtoi(argv[++i]);
        } else if (std::wcscmp(argv[i], L"--h") == 0 && i + 1 < argc) {
            g_standalone_h = _wtoi(argv[++i]);
        }
    }
    LocalFree(argv);
}

} // namespace

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, LPWSTR, int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

    parse_args(GetCommandLineW());
    resolve_dirs();

    if (!g_standalone && g_game_pid != 0) {
        g_game_proc = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, g_game_pid);
    }

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hInst;
    wc.lpszClassName = L"RgviOverlayHostWindow";
    RegisterClassExW(&wc);

    int init_w = g_standalone_w > 0 ? g_standalone_w : GetSystemMetrics(SM_CXSCREEN);
    int init_h = g_standalone_h > 0 ? g_standalone_h : GetSystemMetrics(SM_CYSCREEN);
    g_cur_w = init_w;
    g_cur_h = init_h;

    g_hwnd = CreateWindowExW(
        WS_EX_NOREDIRECTIONBITMAP | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
        wc.lpszClassName,
        L"RGVI Overlay",
        WS_POPUP,
        0, 0, init_w, init_h,
        nullptr, nullptr, hInst, nullptr);
    if (!g_hwnd) {
        emit_error("CreateWindowExW failed: " + std::to_string(GetLastError()));
        CoUninitialize();
        return 1;
    }

    HRESULT hr = init_dcomp(g_hwnd);
    if (FAILED(hr)) {
        emit_error("DirectComposition init failed: " + std::to_string(hr));
        DestroyWindow(g_hwnd);
        CoUninitialize();
        return 2;
    }

    hr = init_webview2(g_hwnd);
    if (FAILED(hr)) {
        emit_error("WebView2 start failed: " + std::to_string(hr));
        DestroyWindow(g_hwnd);
        CoUninitialize();
        return 3;
    }

    if (!g_standalone) {
        g_fg_hook = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND,
            nullptr, on_win_event, 0, 0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
        if (g_game_proc) {
            RegisterWaitForSingleObject(&g_proc_wait, g_game_proc, on_game_exit, nullptr, INFINITE, WT_EXECUTEONLYONCE);
        }
    }

    set_track_timer(kTrackIdleMs);

    std::thread reader(stdin_reader_loop);
    reader.detach();

    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }

    if (g_proc_wait) {
        UnregisterWaitEx(g_proc_wait, INVALID_HANDLE_VALUE);
        g_proc_wait = nullptr;
    }
    if (g_game_proc) {
        CloseHandle(g_game_proc);
        g_game_proc = nullptr;
    }
    CoUninitialize();
    return 0;
}
