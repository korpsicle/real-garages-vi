// rgvi-overlay.asi: opt-in C++ event bridge between Real Garages VI (VISE Luau)
// and the external transparent WebView2 overlay host (rgvi-overlay-host.exe).
//
// Architecture: anonymous pipes + Job Object + zero game hooks + latest-frame coalescing.
// Events (VISE event bus, JSON payloads):
//   rgvi_overlay.to_host  in   JSON messages from real_garages_shop_draw.luau
//   rgvi_overlay.host     out  {"t":"ready","w":..,"h":..} | {"t":"gone",...} | {"t":"error","msg":"..."}

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <atomic>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>

#include <vise.h>

namespace {

constexpr const char* kVersion = "1.0.0";
constexpr int kMaxRestarts = 3;
constexpr size_t kMaxCtrlQueue = 16;
constexpr uint64_t kRestartResetMs = 15000;

HMODULE g_module = nullptr;
const vise_host_api_v1* g_host = nullptr;
vise_handle_t g_sub_handle = {0, 0};

std::mutex g_mu;
std::condition_variable g_cv;
std::deque<std::string> g_ctrl_queue;
std::string g_latest_state;
bool g_has_latest_state = false;
bool g_drain_and_stop = false;
bool g_tearing_down = false;

HANDLE g_job = nullptr;
HANDLE g_proc = nullptr;
HANDLE g_stdin_wr = nullptr;
HANDLE g_stdout_rd = nullptr;
std::thread g_writer;
std::thread g_reader;

std::atomic<bool> g_running{false};
std::atomic<bool> g_stopping{false};
std::atomic<int> g_restarts{0};
std::atomic<uint64_t> g_last_fail_ms{0};

std::wstring g_host_exe;
std::wstring g_host_dir;

vise_str_view_t sv(const char* s) {
    return { s, s ? std::strlen(s) : 0 };
}

void log_msg(vise_log_level_t level, const std::string& msg) {
    if (g_host && g_host->log) {
        g_host->log(g_host->ctx, level, { msg.data(), msg.size() });
    }
}

void emit_luau(const std::string& json) {
    if (!g_host || !g_host->emit_event) return;
    if (json.size() > VISE_EVENT_MAX_PAYLOAD_BYTES) return;
    g_host->emit_event(
        g_host->ctx,
        sv("rgvi_overlay.host"),
        { json.data(), json.size() },
        VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

// Lightweight top-level JSON string extractor: finds `"key" : "value"` safely.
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

// Resolve plugins\rgvi-overlay\rgvi-overlay-host.exe.
// Handles hot-reload copies running from plugins\.vise-hot\.
void resolve_paths() {
    wchar_t buf[MAX_PATH * 2]{};
    DWORD n = GetModuleFileNameW(g_module, buf, static_cast<DWORD>(std::size(buf)));
    if (n == 0 || n >= std::size(buf)) return;
    std::wstring path(buf, n);
    size_t slash = path.find_last_of(L"\\/");
    if (slash == std::wstring::npos) return;
    std::wstring plugins_dir = path.substr(0, slash);
    size_t parent_slash = plugins_dir.find_last_of(L"\\/");
    if (parent_slash != std::wstring::npos && _wcsicmp(plugins_dir.c_str() + parent_slash + 1, L".vise-hot") == 0) {
        plugins_dir = plugins_dir.substr(0, parent_slash);
    }
    g_host_dir = plugins_dir + L"\\rgvi-overlay";
    g_host_exe = g_host_dir + L"\\rgvi-overlay-host.exe";
}

bool ensure_job() {
    if (g_job) return true;
    g_job = CreateJobObjectW(nullptr, nullptr);
    if (!g_job) return false;
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!SetInformationJobObject(g_job, JobObjectExtendedLimitInformation, &info, sizeof(info))) {
        CloseHandle(g_job);
        g_job = nullptr;
        return false;
    }
    return true;
}

bool has_pending_locked() {
    return !g_ctrl_queue.empty() || g_has_latest_state;
}

bool pop_next_locked(std::string& out) {
    if (!g_ctrl_queue.empty()) {
        out = std::move(g_ctrl_queue.front());
        g_ctrl_queue.pop_front();
        return true;
    }
    if (g_has_latest_state) {
        out = std::move(g_latest_state);
        g_latest_state.clear();
        g_has_latest_state = false;
        return true;
    }
    return false;
}

void clear_queues_locked() {
    g_ctrl_queue.clear();
    g_latest_state.clear();
    g_has_latest_state = false;
}

void stop_host_locked(bool wait_threads, bool graceful_shutdown) {
    if (g_tearing_down) return;
    g_tearing_down = true;
    if (graceful_shutdown && g_running.load() && g_stdin_wr) {
        g_latest_state.clear();
        g_has_latest_state = false;
        g_ctrl_queue.push_back("{\"t\":\"shutdown\"}");
        g_drain_and_stop = true;
    } else {
        clear_queues_locked();
        g_drain_and_stop = true;
        g_running.store(false);
    }
    g_cv.notify_all();

    HANDLE wr = g_stdin_wr;
    g_stdin_wr = nullptr;
    HANDLE rd = g_stdout_rd;
    g_stdout_rd = nullptr;
    HANDLE proc = g_proc;
    g_proc = nullptr;
    std::thread wt = std::move(g_writer);
    std::thread rt = std::move(g_reader);
    g_mu.unlock();

    // Give host a bounded window to process shutdown and exit cleanly before forcing termination.
    // Terminating a stalled host BEFORE joining wt/rt guarantees WriteFile/ReadFile cannot deadlock shutdown.
    if (proc) {
        DWORD wait_ms = graceful_shutdown ? 400 : 150;
        if (WaitForSingleObject(proc, wait_ms) != WAIT_OBJECT_0) {
            TerminateProcess(proc, 0);
            WaitForSingleObject(proc, 300);
        }
    }

    if (wait_threads) {
        if (wt.joinable()) {
            CancelSynchronousIo(reinterpret_cast<HANDLE>(wt.native_handle()));
            wt.join();
        }
        if (rt.joinable()) {
            CancelSynchronousIo(reinterpret_cast<HANDLE>(rt.native_handle()));
            rt.join();
        }
    } else {
        if (wt.joinable()) wt.detach();
        if (rt.joinable()) rt.detach();
    }

    // Close pipe handles strictly AFTER worker threads have exited (or been detached on non-blocking teardown).
    if (wr && wr != INVALID_HANDLE_VALUE) {
        CloseHandle(wr);
    }
    if (rd && rd != INVALID_HANDLE_VALUE) {
        CloseHandle(rd);
    }
    if (proc) {
        CloseHandle(proc);
    }

    g_mu.lock();
    g_running.store(false);
    g_drain_and_stop = false;
    g_tearing_down = false;
    clear_queues_locked();
    g_cv.notify_all();
}

void writer_loop(HANDLE stdin_wr) {
    for (;;) {
        std::string line;
        {
            std::unique_lock<std::mutex> lk(g_mu);
            g_cv.wait(lk, [] { return has_pending_locked() || g_drain_and_stop || !g_running.load(); });
            if (!pop_next_locked(line)) {
                if (g_drain_and_stop || !g_running.load()) break;
                continue;
            }
        }
        if (line.empty() || line.back() != '\n') line.push_back('\n');
        const char* p = line.data();
        size_t rem = line.size();
        while (rem > 0) {
            DWORD written = 0;
            if (!WriteFile(stdin_wr, p, static_cast<DWORD>(rem), &written, nullptr) || written == 0) {
                g_running.store(false);
                return;
            }
            p += written;
            rem -= written;
        }
        {
            std::lock_guard<std::mutex> lk(g_mu);
            if (g_drain_and_stop && !has_pending_locked()) break;
        }
    }
}

void reader_loop(HANDLE stdout_rd) {
    std::string buf;
    buf.reserve(4096);
    char chunk[1024];
    for (;;) {
        DWORD got = 0;
        if (!ReadFile(stdout_rd, chunk, sizeof(chunk), &got, nullptr) || got == 0) {
            break;
        }
        buf.append(chunk, got);
        for (;;) {
            size_t nl = buf.find('\n');
            if (nl == std::string::npos) break;
            std::string line = buf.substr(0, nl);
            buf.erase(0, nl + 1);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            // Strictly forward JSON objects only (guards against any accidental non-JSON output).
            if (!line.empty() && line.front() == '{') {
                std::string t = extract_json_str(line, "t");
                if (t == "ready") {
                    g_restarts.store(0);
                }
                emit_luau(line);
            }
        }
        if (buf.size() > 65536) buf.clear();
    }

    bool was_stopping = g_stopping.load();
    g_running.store(false);
    g_last_fail_ms.store(GetTickCount64());
    if (!was_stopping) {
        log_msg(VISE_LOG_WARN, "[rgvi-overlay] overlay host stopped");
        emit_luau("{\"t\":\"gone\"}");
    }
}

bool start_host_locked() {
    if (g_running.load()) return true;
    if (g_stopping.load()) return false;
    uint64_t now = GetTickCount64();
    uint64_t last_fail = g_last_fail_ms.load();
    if (last_fail != 0 && now - last_fail < 3000) return false;
    if (g_restarts.load() >= kMaxRestarts) {
        if (last_fail != 0 && now - last_fail >= kRestartResetMs) {
            g_restarts.store(0);
        } else {
            return false;
        }
    }

    if (g_proc || g_writer.joinable() || g_reader.joinable()) {
        stop_host_locked(true, false);
    }

    if (g_host_exe.empty() || GetFileAttributesW(g_host_exe.c_str()) == INVALID_FILE_ATTRIBUTES) {
        g_last_fail_ms.store(GetTickCount64());
        log_msg(VISE_LOG_WARN, "[rgvi-overlay] host exe not found; falling back to native drawer");
        emit_luau("{\"t\":\"gone\",\"why\":\"missing_host\"}");
        return false;
    }

    ensure_job();

    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE in_rd = nullptr, in_wr = nullptr;
    HANDLE out_rd = nullptr, out_wr = nullptr;
    if (!CreatePipe(&in_rd, &in_wr, &sa, 0)) return false;
    if (!CreatePipe(&out_rd, &out_wr, &sa, 0)) {
        CloseHandle(in_rd);
        CloseHandle(in_wr);
        return false;
    }
    SetHandleInformation(in_wr, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(out_rd, HANDLE_FLAG_INHERIT, 0);

    // Redirect stderr to NUL so Chromium/CRT warnings never pollute the stdout JSON stream.
    HANDLE nul_wr = CreateFileW(
        L"NUL",
        GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        &sa,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdInput = in_rd;
    si.hStdOutput = out_wr;
    si.hStdError = (nul_wr && nul_wr != INVALID_HANDLE_VALUE) ? nul_wr : nullptr;

    PROCESS_INFORMATION pi{};
    std::wstring cmd = L"\"" + g_host_exe + L"\" --pid " + std::to_wstring(GetCurrentProcessId());
    BOOL ok = CreateProcessW(
        g_host_exe.c_str(),
        cmd.data(),
        nullptr, nullptr,
        TRUE,
        CREATE_NO_WINDOW,
        nullptr,
        g_host_dir.c_str(),
        &si, &pi);

    CloseHandle(in_rd);
    CloseHandle(out_wr);
    if (nul_wr && nul_wr != INVALID_HANDLE_VALUE) CloseHandle(nul_wr);

    if (!ok) {
        CloseHandle(in_wr);
        CloseHandle(out_rd);
        g_restarts.fetch_add(1);
        g_last_fail_ms.store(GetTickCount64());
        log_msg(VISE_LOG_ERROR, "[rgvi-overlay] CreateProcessW failed: " + std::to_string(GetLastError()));
        emit_luau("{\"t\":\"gone\",\"why\":\"spawn_failed\"}");
        return false;
    }

    if (g_job) {
        AssignProcessToJobObject(g_job, pi.hProcess);
    }
    CloseHandle(pi.hThread);

    g_proc = pi.hProcess;
    g_stdin_wr = in_wr;
    g_stdout_rd = out_rd;
    g_drain_and_stop = false;
    g_running.store(true);
    g_restarts.fetch_add(1);

    g_writer = std::thread(writer_loop, in_wr);
    g_reader = std::thread(reader_loop, out_rd);

    log_msg(VISE_LOG_INFO, "[rgvi-overlay] overlay host started (pid " + std::to_string(pi.dwProcessId) + ")");
    return true;
}

void enqueue_line(std::string line) {
    std::string t = extract_json_str(line, "t");

    std::lock_guard<std::mutex> lk(g_mu);
    if (g_tearing_down || g_stopping.load()) return;
    if (!g_running.load()) {
        // Don't spawn host just to deliver a hide/shutdown message.
        if (t == "hide" || t == "shutdown") return;
        if (!start_host_locked()) return;
    }

    if (t == "hello" || t == "warm" || t == "shutdown") {
        if (g_ctrl_queue.size() >= kMaxCtrlQueue) g_ctrl_queue.pop_front();
        g_ctrl_queue.push_back(std::move(line));
    } else {
        // Latest-frame coalescing: keep only the newest UI state frame.
        g_latest_state = std::move(line);
        g_has_latest_state = true;
    }
    g_cv.notify_one();
}

void VISE_CALL on_to_host(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    if (!payload.data || payload.len == 0) return;
    enqueue_line(std::string(payload.data, payload.len));
}

} // namespace

BOOL APIENTRY DllMain(HMODULE hMod, DWORD reason, LPVOID /*reserved*/) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = hMod;
        DisableThreadLibraryCalls(hMod);
    }
    return TRUE;
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    // Requires VISE ABI 1.3+ (subscribe_event / emit_event).
    constexpr uint32_t kMinSize = static_cast<uint32_t>(offsetof(vise_host_api_v1, emit_event) + sizeof(void*));
    if (!host || !info || host->abi_major != 1 || host->abi_minor < 3 || host->size < kMinSize) {
        return VISE_ERR_ABI_MISMATCH;
    }
    if (!host->subscribe_event || !host->unsubscribe_event || !host->emit_event) {
        return VISE_ERR_NOT_SUPPORTED;
    }

    g_host = host;
    g_stopping.store(false);
    g_restarts.store(0);
    g_last_fail_ms.store(0);
    resolve_paths();

    info->size = sizeof(vise_plugin_info_v1);
    info->abi_major = 1;
    info->abi_minor = 3;
    info->name = sv("rgvi-overlay");
    info->version = sv(kVersion);
    info->author = sv("Real Garages VI");

    vise_status_t st = host->subscribe_event(host->ctx, sv("rgvi_overlay.to_host"), on_to_host, nullptr, &g_sub_handle);
    if (st != VISE_OK) {
        log_msg(VISE_LOG_ERROR, "[rgvi-overlay] subscribe_event failed: " + std::string(vise_status_name(st)));
        return st;
    }

    log_msg(VISE_LOG_INFO, std::string("[rgvi-overlay] plugin v") + kVersion + " ready; host starts on first message");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    g_stopping.store(true);
    if (host && vise_handle_valid(g_sub_handle) && host->unsubscribe_event) {
        host->unsubscribe_event(host->ctx, g_sub_handle);
        g_sub_handle = {0, 0};
    }
    {
        std::lock_guard<std::mutex> lk(g_mu);
        stop_host_locked(true, true);
        if (g_job) {
            CloseHandle(g_job);
            g_job = nullptr;
        }
    }
    g_host = nullptr;
}
