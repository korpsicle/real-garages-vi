// rgvi-perf: the game's own performance ratings of a vehicle, for Rafi's Garage in Real Garages VI (a VISE plugin, game
// build 1.0.2.1). It only reads: nothing on the vehicle or in the game's own requests is changed.
//
// The game's mod shop asks for these numbers through a native that answers a script callback, which VISE scripts can't
// give (docs/research/controls.md, "stats panel"). Underneath, the game keeps a small job record per request and steps
// it a little at a time from its own update until it's done: a simulated drive with the parts the vehicle has on. This
// plugin keeps job records of its own, set up by the game's function for that, and steps them right after the game has
// stepped its own, in the same place. A job holds the vehicle's id, never a pointer, and the game looks it up each step.
//
// Events (VISE event bus, JSON payloads):
//   rgvi.perf.hello  in   any: answered with rgvi.perf.ready
//   rgvi.perf.ready  out  {"version":"..","on":true|false}
//   rgvi.perf.ask    in   {"car":"<32 hex>","id":n}  measure this vehicle; one at a time, a new ask replaces the last
//   rgvi.perf.done   out  {"id":n,"ok":true,"now":[..6],"off":[..6],"stock":[..6],"stock_off":[..6]}: road and off-road, as
//                         it is and as the model comes: overall, speed, handling, acceleration, braking (points), armor (0..1).
//                         {"id":n,"ok":false} when it can't be measured
#include <vise.hpp>

#include <windows.h>

#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <string_view>

namespace {

constexpr const char* kVersion = "1.0.0";

constexpr uint64_t kStepperRva = 0x00D95330;  // void (): steps the first of the game's waiting jobs once
constexpr uint8_t kStepperStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53,
                                     0x48, 0x81, 0xEC, 0x48, 0x01, 0x00, 0x00, 0x48, 0x8D, 0x4C, 0x24, 0x28};
constexpr uint64_t kStepRva = 0x00D95960;     // bool (job*): one step; true when done
constexpr uint8_t kStepStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53,
                                  0x48, 0x81, 0xEC, 0xB8, 0x02, 0x00, 0x00, 0xC5, 0x78, 0x29, 0xBC, 0x24};
constexpr uint64_t kSetupRva = 0x0582FD40;    // job* (job*, vehicle*, u32 set, u8 stock, char boost)
constexpr uint8_t kSetupStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE, 0x41, 0xBA, 0xFF, 0xFF,
                                   0x01, 0x00, 0x48, 0x89, 0xD0, 0x31, 0xD2, 0xC5, 0xF8, 0x57, 0xC0, 0x44};
constexpr uint64_t kVehicleRva = 0x00D35050;  // vehicle* (const u8 handle[16]), null for anything else
constexpr uint8_t kVehicleStart[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x76, 0x22, 0x70, 0xFF, 0x48, 0x85,
                                     0xC0, 0x74, 0x1E, 0x48, 0x89, 0xC6, 0x48, 0x8B, 0x00, 0xBA, 0xA9, 0xAA};

using StepperFn = void();
using StepFn = uint8_t(void* job);
using SetupFn = void*(void* job, void* vehicle, uint32_t set, uint8_t stock, char boost);
using VehicleFn = void*(const uint8_t* handle);

// 0x8C bytes in the game; room to spare
struct alignas(32) Job {
    uint8_t raw[0xC0];
    float f(size_t at) const { float v; std::memcpy(&v, raw + at, 4); return v; }
};
constexpr size_t kRatings = 0x08, kRawSpeed = 0x20;
constexpr int kJobs = 4; // road, off-road, stock road, stock off-road
constexpr int kMaxSteps = 400; // per job: a vehicle that goes away never finishes
constexpr ULONGLONG kTimeoutMs = 4000;

vise::Host g_api(nullptr);
StepperFn* g_original = nullptr;
StepFn* g_step = nullptr;
SetupFn* g_setup = nullptr;
VehicleFn* g_vehicle = nullptr;
bool g_on = false;

Job g_jobs[kJobs];
// Who may touch g_jobs: whoever moved this out of its state. The script thread owns IDLE and DONE, the game's threads READY.
enum : int { IDLE, READY, STEPPING, DONE, FAILED, BROKEN };
std::atomic<int> g_state{IDLE};
int g_at = 0, g_steps = 0; // guarded by STEPPING
double g_id = 0;           // script thread only, as the rest here
ULONGLONG g_asked = 0;
bool g_waiting = false;    // an ask that came while a step was under way
uint8_t g_next[16]{};
double g_next_id = 0;
bool g_told_broken = false;

// 1 done, 0 again, -1 the game's code failed
int step_once(Job* job)
{
    __try {
        return g_step(job) ? 1 : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
}

// The game may run its stepper on several threads at once: only one of them takes ours, the others go on.
void on_stepper()
{
    g_original();
    int ready = READY;
    if (!g_state.compare_exchange_strong(ready, STEPPING, std::memory_order_acquire)) return;
    const int r = step_once(&g_jobs[g_at]);
    int next = READY;
    if (r < 0) next = BROKEN;
    else if (r == 1) {
        g_steps = 0;
        if (++g_at == kJobs) next = DONE;
    } else if (++g_steps > kMaxSteps) next = FAILED;
    g_state.store(next, std::memory_order_release);
}

bool set_up(const uint8_t handle[16])
{
    __try {
        void* car = g_vehicle(handle);
        if (!car) return false;
        for (int i = 0; i < kJobs; ++i) {
            std::memset(&g_jobs[i], 0, sizeof(Job));
            g_setup(&g_jobs[i], car, uint32_t(i & 1), uint8_t(i >> 1), 0);
        }
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

void answer_failed(double id)
{
    char line[80];
    std::snprintf(line, sizeof line, "{\"id\":%.0f,\"ok\":false}", id);
    g_api.emit_event("rgvi.perf.done", line, VISE_EVENT_EMIT_DEFERRED);
}

// Script thread, the jobs ours (nothing READY or STEPPING).
void begin(const uint8_t handle[16], double id)
{
    g_id = id;
    if (!set_up(handle)) { answer_failed(id); return; }
    g_at = 0;
    g_steps = 0;
    g_asked = GetTickCount64();
    g_state.store(READY, std::memory_order_release);
}

void numbers(std::string& out, const char* name, const Job& j)
{
    char part[24];
    out += ",\"";
    out += name;
    out += "\":[";
    for (size_t i = 0; i < 6; ++i) {
        const float v = j.f(kRatings + i * 4);
        std::snprintf(part, sizeof part, i ? ",%.3f" : "%.3f", std::isfinite(v) ? v : 0.0f);
        out += part;
    }
    out += "]";
}

// Take the jobs back from the game's threads. False while one is in the middle of a step.
bool take_back()
{
    int s = g_state.load(std::memory_order_acquire);
    if (s == STEPPING || s == BROKEN) return false;
    return g_state.compare_exchange_strong(s, IDLE, std::memory_order_acquire);
}

void VISE_CALL on_tick(void*, double)
{
    const int s = g_state.load(std::memory_order_acquire);
    if (s == BROKEN) {
        if (!g_told_broken) {
            g_told_broken = true;
            g_on = false;
            g_api.log(VISE_LOG_WARN, "rgvi-perf: the game's performance test failed; no performance at Rafi's until a restart");
            answer_failed(g_id);
            g_api.emit_event("rgvi.perf.ready", std::string("{\"version\":\"") + kVersion + "\",\"on\":false}", VISE_EVENT_EMIT_DEFERRED);
        }
        return;
    }
    if (g_waiting) {
        if (take_back()) {
            g_waiting = false;
            begin(g_next, g_next_id);
        }
        return;
    }
    if (s == DONE) {
        // a vehicle that isn't fully there "finishes" with nothing measured
        const bool real = g_jobs[0].f(kRawSpeed) > 0 && g_jobs[1].f(kRawSpeed) > 0;
        if (real) {
            char head[48];
            std::snprintf(head, sizeof head, "{\"id\":%.0f,\"ok\":true", g_id);
            std::string out = head;
            numbers(out, "now", g_jobs[0]);
            numbers(out, "off", g_jobs[1]);
            if (g_jobs[2].f(kRawSpeed) > 0) numbers(out, "stock", g_jobs[2]);
            if (g_jobs[3].f(kRawSpeed) > 0) numbers(out, "stock_off", g_jobs[3]);
            out += "}";
            g_api.emit_event("rgvi.perf.done", out, VISE_EVENT_EMIT_DEFERRED);
        } else {
            answer_failed(g_id);
        }
        g_state.store(IDLE, std::memory_order_release);
    } else if (s == FAILED || (s == READY && GetTickCount64() - g_asked > kTimeoutMs)) {
        if (take_back()) answer_failed(g_id);
    }
}

bool parse_hex(std::string_view s, uint8_t* out, size_t n)
{
    if (s.size() != n * 2) return false;
    const auto digit = [](char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; };
    for (size_t i = 0; i < n; ++i) {
        const int a = digit(s[i * 2]), b = digit(s[i * 2 + 1]);
        if (a < 0 || b < 0) return false;
        out[i] = uint8_t(a << 4 | b);
    }
    return true;
}

void VISE_CALL on_ask(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string j(payload.data ? payload.data : "", payload.data ? payload.len : 0);
    double id = 0;
    if (const size_t at = j.find("\"id\""); at != std::string::npos) {
        const size_t c = j.find(':', at);
        if (c != std::string::npos) id = std::strtod(j.c_str() + c + 1, nullptr);
    }
    uint8_t handle[16]{};
    size_t at = j.find("\"car\"");
    at = at == std::string::npos ? at : j.find('"', at + 5);
    const size_t q = at == std::string::npos ? at : j.find('"', at + 1);
    if (!g_on || q == std::string::npos || !parse_hex(std::string_view(j).substr(at + 1, q - at - 1), handle, 16)) {
        answer_failed(id);
        return;
    }
    if (take_back()) {
        g_waiting = false;
        begin(handle, id);
    } else {
        std::memcpy(g_next, handle, sizeof g_next);
        g_next_id = id;
        g_waiting = true;
    }
}

void VISE_CALL on_hello(void*, vise_str_view_t, vise_str_view_t)
{
    g_api.emit_event("rgvi.perf.ready", std::string("{\"version\":\"") + kVersion + (g_on ? "\",\"on\":true}" : "\",\"on\":false}"),
                     VISE_EVENT_EMIT_DEFERRED);
}

bool matches(uintptr_t at, const uint8_t* bytes, size_t n)
{
    __try {
        return std::memcmp(reinterpret_cast<const void*>(at), bytes, n) == 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK) return st;
    if (const auto st = vise::fill_info(info, "rgvi-perf", kVersion, "Real Garages VI: performance at Rafi's"); st != VISE_OK)
        return st;
    g_api = api;
    if (!api.has_hooks() || !api.has_events()) {
        api.log(VISE_LOG_WARN, "rgvi-perf: this VISE has no hooks or events; no performance at Rafi's");
        return VISE_OK;
    }
    vise_target_image_info_v1 image{};
    image.size = sizeof image;
    if (api.target_image(&image) == VISE_OK && image.base_address) {
        const auto base = static_cast<uintptr_t>(image.base_address);
        if (matches(base + kStepRva, kStepStart, sizeof kStepStart) && matches(base + kSetupRva, kSetupStart, sizeof kSetupStart) &&
            matches(base + kVehicleRva, kVehicleStart, sizeof kVehicleStart)) {
            g_step = reinterpret_cast<StepFn*>(base + kStepRva);
            g_setup = reinterpret_cast<SetupFn*>(base + kSetupRva);
            g_vehicle = reinterpret_cast<VehicleFn*>(base + kVehicleRva);
            vise_handle_t hook{};
            g_on = api.register_hook(kStepperRva, &on_stepper, &g_original, &hook, kStepperStart) == VISE_OK;
        }
    }
    vise_handle_t h{};
    api.subscribe_event("rgvi.perf.ask", &on_ask, nullptr, &h);
    api.subscribe_event("rgvi.perf.hello", &on_hello, nullptr, &h);
    if (g_on) api.register_tick(&on_tick, nullptr, &h);
    else api.log(VISE_LOG_WARN, "rgvi-perf: the game's performance test isn't where this build expects it (another game "
                                "version?); no performance at Rafi's");
    on_hello(nullptr, {}, {});
    api.log(VISE_LOG_INFO, g_on ? "rgvi-perf 1.0.0 loaded" : "rgvi-perf 1.0.0 loaded, off");
    return VISE_OK;
}
