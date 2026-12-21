// rgvi-trunklab (dev only, 0.2.0): which engine code reads given memory, game build 1.0.2.1.
// docs/research/trunk-stash.md, labs 14-20.
//
// Hardware read/write watch on up to four 8-byte-aligned addresses (debug registers, every game thread, re-applied
// every 2 s for new threads). Files in the game's traces\ folder, checked twice a second:
//   watch.txt          "ADDR [ADDR ...]" (hex, up to 4): watch them (the file is consumed)
//   watch.off          stop watching
//   watch.mark.<name>  start a new phase called <name>: code seen before is counted, code new in this phase is logged
// Output: traces\watch.log, one line per new (address, code, call stack) in a phase, and a summary on each mark/off.
#include <vise.hpp>
#include <vise/core_runtime.h>

#include <windows.h>
#include <tlhelp32.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>
#include <tuple>
#include <mutex>
#include <utility>
#include <set>

namespace {

constexpr const char* kVersion = "0.6.0";

vise::Host g_api(nullptr);
uintptr_t g_image = 0;
std::string g_dir;

void say(const char* t) { g_api.log(VISE_LOG_INFO, t); }

// ---- the exception side: a ring of hits, filled by the vectored handler ----
struct Hit { uint8_t slot; uint64_t rip; uint64_t frames[5]; };
constexpr uint32_t kRing = 1024;
Hit g_ring[kRing];
std::atomic<uint32_t> g_head{0}, g_tail{0};
std::atomic<uint32_t> g_overflow{0};
uintptr_t g_addr[4]{};
int g_count = 0;
PVOID g_veh = nullptr;
std::atomic<bool> g_force{false};
std::mutex g_imu;
std::set<std::string> g_iseen;
FILE* g_ilog = nullptr;

LONG CALLBACK on_exception(EXCEPTION_POINTERS* ep)
{
    if (ep->ExceptionRecord->ExceptionCode != EXCEPTION_SINGLE_STEP) return EXCEPTION_CONTINUE_SEARCH;
    CONTEXT* c = ep->ContextRecord;
    const DWORD64 which = c->Dr6 & 0xF;
    if (!which) return EXCEPTION_CONTINUE_SEARCH;
    c->Dr6 = 0;
    for (uint8_t s = 0; s < 4; ++s) {
        if (!(which & (1ull << s))) continue;
        uint32_t h = g_head.load(std::memory_order_relaxed);
        for (;;) {
            if (h - g_tail.load(std::memory_order_acquire) >= kRing) { g_overflow.fetch_add(1); h = UINT32_MAX; break; }
            if (g_head.compare_exchange_weak(h, h + 1)) break;
        }
        if (h == UINT32_MAX) continue;
        Hit& hit = g_ring[h % kRing];
        hit.slot = s;
        hit.rip = c->Rip;
        CONTEXT u = *c;
        for (int i = 0; i < 5; ++i) {
            hit.frames[i] = 0;
            DWORD64 base = 0;
            PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(u.Rip, &base, nullptr);
            if (!fn) break;
            PVOID hd = nullptr;
            DWORD64 est = 0;
            RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, u.Rip, fn, &u, &hd, &est, nullptr);
            if (!u.Rip) break;
            hit.frames[i] = u.Rip;
        }
    }
    return EXCEPTION_CONTINUE_EXECUTION;
}

DWORD WINAPI apply_all(LPVOID)
{
    const DWORD me = GetCurrentThreadId(), pid = GetCurrentProcessId();
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    THREADENTRY32 te{};
    te.dwSize = sizeof te;
    for (BOOL ok = Thread32First(snap, &te); ok; ok = Thread32Next(snap, &te)) {
        if (te.th32OwnerProcessID != pid || te.th32ThreadID == me) continue;
        HANDLE th = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_SET_CONTEXT, FALSE, te.th32ThreadID);
        if (!th) continue;
        if (SuspendThread(th) != static_cast<DWORD>(-1)) {
            CONTEXT c{};
            c.ContextFlags = CONTEXT_DEBUG_REGISTERS;
            if (GetThreadContext(th, &c)) {
                c.Dr7 &= ~0xFFFF00FFull;
                DWORD64* regs[4] = {&c.Dr0, &c.Dr1, &c.Dr2, &c.Dr3};
                for (int i = 0; i < 4; ++i) {
                    *regs[i] = i < g_count ? g_addr[i] : 0;
                    if (i < g_count)
                        c.Dr7 |= (1ull << (2 * i)) | (3ull << (16 + 4 * i)) | (2ull << (18 + 4 * i)); // L, read/write, 8 bytes
                }
                SetThreadContext(th, &c);
            }
            ResumeThread(th);
        }
        CloseHandle(th);
    }
    CloseHandle(snap);
    return 0;
}

void apply_async()
{
    if (HANDLE t = CreateThread(nullptr, 0, apply_all, nullptr, 0, nullptr)) CloseHandle(t);
}

// ---- the tick side: aggregate, log ----
using Key = std::tuple<uint8_t, uint64_t, uint64_t, uint64_t, uint64_t>;
struct Seen { uint32_t total = 0; uint32_t phase = 0; };
std::map<Key, Seen> g_seen;
std::string g_phase = "start";
FILE* g_log = nullptr;

std::string rel(uint64_t a)
{
    char b[32];
    if (g_image && a >= g_image && a < g_image + 0x10000000ull) std::snprintf(b, sizeof b, "game+%07llX", (unsigned long long)(a - g_image));
    else std::snprintf(b, sizeof b, "%llX", (unsigned long long)a);
    return b;
}

void drain()
{
    const uint32_t head = g_head.load(std::memory_order_acquire);
    uint32_t t = g_tail.load();
    for (; t != head; ++t) {
        const Hit& h = g_ring[t % kRing];
        const Key k{h.slot, h.rip, h.frames[0], h.frames[1], h.frames[2]};
        Seen& s = g_seen[k];
        if (s.total == 0 && g_log) {
            std::fprintf(g_log, "[%s] NEW addr%d %s  stack %s < %s < %s < %s\n", g_phase.c_str(), h.slot, rel(h.rip).c_str(),
                         rel(h.frames[0]).c_str(), rel(h.frames[1]).c_str(), rel(h.frames[2]).c_str(), rel(h.frames[3]).c_str());
        } else if (s.phase == 0 && s.total && g_log) {
            std::fprintf(g_log, "[%s] again (first this phase) addr%d %s  stack %s < %s\n", g_phase.c_str(), h.slot,
                         rel(h.rip).c_str(), rel(h.frames[0]).c_str(), rel(h.frames[1]).c_str());
        }
        ++s.total;
        ++s.phase;
    }
    g_tail.store(t, std::memory_order_release);
    if (g_log) std::fflush(g_log);
}

void summary(const char* why)
{
    if (!g_log) return;
    std::fprintf(g_log, "---- summary of phase '%s' (%s), overflow %u ----\n", g_phase.c_str(), why, g_overflow.load());
    for (const auto& [k, s] : g_seen)
        if (s.phase)
            std::fprintf(g_log, "  addr%d %s < %s < %s  x%u (total %u)\n", std::get<0>(k), rel(std::get<1>(k)).c_str(),
                         rel(std::get<2>(k)).c_str(), rel(std::get<3>(k)).c_str(), s.phase, s.total);
    std::fflush(g_log);
}

void start_watch(const std::string& text)
{
    g_count = 0;
    size_t i = 0;
    while (g_count < 4 && i < text.size()) {
        while (i < text.size() && !isxdigit((unsigned char)text[i])) ++i;
        size_t j = i;
        while (j < text.size() && (isxdigit((unsigned char)text[j]) || text[j] == 'x' || text[j] == 'X')) ++j;
        if (j > i) {
            const uintptr_t a = std::strtoull(text.substr(i, j - i).c_str(), nullptr, 16);
            if (a > 0x10000) g_addr[g_count++] = a & ~7ull;
        }
        i = j;
    }
    if (!g_log) g_log = std::fopen((g_dir + "\\watch.log").c_str(), "a");
    g_seen.clear();
    g_phase = "start";
    if (g_log) {
        std::fprintf(g_log, "==== watch on (%s):", kVersion);
        for (int k = 0; k < g_count; ++k) std::fprintf(g_log, " addr%d=%llX", k, (unsigned long long)g_addr[k]);
        std::fprintf(g_log, "\n");
        std::fflush(g_log);
    }
    if (!g_veh) g_veh = AddVectoredExceptionHandler(1, on_exception);
    apply_async();
    char line[160];
    std::snprintf(line, sizeof line, "rgvi-trunklab: watching %d address(es); traces\\watch.log", g_count);
    say(line);
}

void stop_watch()
{
    drain();
    summary("off");
    g_count = 0;
    apply_async();
    say("rgvi-trunklab: watch off");
}

void mark(const std::string& name)
{
    drain();
    summary("next phase");
    for (auto& [k, s] : g_seen) s.phase = 0;
    g_phase = name;
    if (g_log) { std::fprintf(g_log, "==== phase '%s'\n", name.c_str()); std::fflush(g_log); }
    std::string line = "rgvi-trunklab: phase " + name;
    say(line.c_str());
}

std::string read_and_delete(const std::string& path)
{
    std::string text;
    if (FILE* f = std::fopen(path.c_str(), "rb")) {
        char buf[512];
        const size_t n = std::fread(buf, 1, sizeof buf, f);
        text.assign(buf, n);
        std::fclose(f);
        DeleteFileA(path.c_str());
    }
    return text;
}

void patch_all();
void VISE_CALL on_tick(void*, double)
{
    if (!g_image) {
        vise_core_status_info_t st{};
        st.size = sizeof st;
        using Status = int(VISE_CALL*)(vise_core_status_info_t*);
        if (HMODULE core = GetModuleHandleA("vise_core.dll"))
            if (auto get = reinterpret_cast<Status>(GetProcAddress(core, "vise_core_get_status"))) get(&st);
        g_image = static_cast<uintptr_t>(st.matched_image_base);
        if (g_image) {
            patch_all();
            char line[160];
            std::snprintf(line, sizeof line, "rgvi-trunklab %s: image %llX; files traces\\watch.txt / watch.off / watch.mark.<name>",
                          kVersion, (unsigned long long)g_image);
            say(line);
        }
        return;
    }
    static uint32_t poll = 0;
    ++poll;
    if (g_count) drain();
    if (poll % 30) return;
    if (g_count && poll % 120 == 0) apply_async(); // threads made since
    {
        const bool f = GetFileAttributesA((g_dir + "\\loadout.force").c_str()) != INVALID_FILE_ATTRIBUTES;
        if (DeleteFileA((g_dir + "\\interact.mark").c_str())) {
            std::lock_guard<std::mutex> lk(g_imu);
            g_iseen.clear();
            if (g_ilog) { std::fprintf(g_ilog, "==== mark\n"); std::fflush(g_ilog); }
        }
        if (f != g_force.exchange(f)) say(f ? "rgvi-trunklab: Loadout forced on every car" : "rgvi-trunklab: Loadout force off");
    }
    if (GetFileAttributesA((g_dir + "\\watch.txt").c_str()) != INVALID_FILE_ATTRIBUTES)
        start_watch(read_and_delete(g_dir + "\\watch.txt"));
    if (DeleteFileA((g_dir + "\\watch.off").c_str()) && g_count) stop_watch();
    WIN32_FIND_DATAA fd;
    HANDLE h = FindFirstFileA((g_dir + "\\watch.mark.*").c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE) {
        std::string name = fd.cFileName + 11;
        FindClose(h);
        DeleteFileA((g_dir + "\\" + fd.cFileName).c_str());
        if (g_count) mark(name.empty() ? "x" : name);
    }
}


// ---- 0.3.0: trunk interaction logging (traces\interact.log, one line per new combination) ----
// fn 0x140D24010 (p1, id, int* inv, vehicle) -> item: the item an interaction acts on (0x021BBFDF one of them)
// fn 0x1437042B0 (interaction, p2) -> code: availability (sets interaction +0xBC8 to a reason)
// fn 0x142043360 (interaction, prompt, p3): prompt text (writes prompt +0x78)
using FindItem = void*(void*, int, uint32_t*, void*);
using Avail = uint64_t(void*, void*);
using Prompt = void(void*, void*, void*);
FindItem* g_find = nullptr;
Avail* g_avail = nullptr;
Prompt* g_prompt = nullptr;

bool ent_raw(const void* e, uint8_t* type, uint32_t* ecs, uint64_t* model)
{
    __try {
        const auto* p = static_cast<const uint8_t*>(e);
        *type = p[0x30];
        *ecs = *reinterpret_cast<const uint32_t*>(p + 0x9C);
        *model = 0;
        if (const auto* arch = *reinterpret_cast<const uint8_t* const*>(p + 0x20)) *model = *reinterpret_cast<const uint64_t*>(arch + 0x60);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

std::string ent(const void* e)
{
    char b[96];
    if (!e) return "null";
    uint8_t type = 0;
    uint32_t ecs = 0;
    uint64_t model = 0;
    if (ent_raw(e, &type, &ecs, &model))
        std::snprintf(b, sizeof b, "%llX(t%u ecs %08X model %016llX)", (unsigned long long)(uintptr_t)e, type, ecs,
                      (unsigned long long)model);
    else
        std::snprintf(b, sizeof b, "%llX(?)", (unsigned long long)(uintptr_t)e);
    return b;
}

void ilog(const std::string& line)
{
    std::lock_guard<std::mutex> lk(g_imu);
    if (!g_iseen.insert(line).second || g_iseen.size() > 4000) return;
    if (!g_ilog) g_ilog = std::fopen((g_dir + "\\interact.log").c_str(), "a");
    if (g_ilog) { std::fprintf(g_ilog, "%s\n", line.c_str()); std::fflush(g_ilog); }
}

void* on_find(void* p1, int id, uint32_t* inv, void* veh)
{
    void* r = g_find(p1, id, inv, veh);
    char b[96];
    std::snprintf(b, sizeof b, "find id %08X inv %08X -> %s  p1 ", (uint32_t)id, inv ? *inv : 0u, r ? "item" : "NULL");
    ilog(std::string(b) + ent(p1) + " veh " + ent(veh));
    return r;
}

uint64_t on_avail(void* it, void* p2)
{
    const auto* p = static_cast<uint8_t*>(it);
    const uint32_t before = *reinterpret_cast<const uint32_t*>(p + 0xBC8);
    const uint64_t r = g_avail(it, p2);
    char b[128];
    std::snprintf(b, sizeof b, "avail id %08X -> %llX reason %X->%X  veh ", *reinterpret_cast<const uint32_t*>(p + 0x24),
                  (unsigned long long)r, before, *reinterpret_cast<const uint32_t*>(p + 0xBC8));
    ilog(std::string(b) + ent(*reinterpret_cast<void* const*>(p + 0xEE0)));
    return r;
}

void on_prompt(void* it, void* pr, void* p3)
{
    g_prompt(it, pr, p3);
    const auto* p = static_cast<uint8_t*>(it);
    char b[128];
    std::snprintf(b, sizeof b, "prompt id %08X text %08X  veh ", *reinterpret_cast<const uint32_t*>(p + 0x24),
                  pr ? *reinterpret_cast<const uint32_t*>(static_cast<uint8_t*>(pr) + 0x78) : 0u);
    ilog(std::string(b) + ent(*reinterpret_cast<void* const*>(p + 0xEE0)));
}

constexpr uint8_t kFindStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x10, 0x02, 0x00, 0x00};
constexpr uint8_t kAvailStart[] = {0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x50, 0x8B, 0x59, 0x24};
constexpr uint8_t kPromptStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xF0, 0x02, 0x00, 0x00};

// ---- 0.6.0: the Loadout condition's leaf tests (vtable +0x20 eval of each leaf class), logged while Loadout's
// condition is evaluated. The tree (id 0xE7298C29) is AND/OR/NOT over these 15 leaf classes.
constexpr uint64_t kLeafVtbl[] = {0x064F3110, 0x064F6FB0, 0x0660F8F0, 0x064F7070, 0x064F73D0, 0x064F70D0, 0x064FB030,
                                  0x064FA9D0, 0x064F79D0, 0x064F75B0, 0x064F74F0, 0x06616650, 0x064FB090, 0x066120B0,
                                  0x06612650};
constexpr int kLeaves = sizeof kLeafVtbl / sizeof kLeafVtbl[0];
using LeafEval = uint64_t(void*, void*);
LeafEval* g_leaf[kLeaves]{};
thread_local int t_loadout = 0;
thread_local void* t_veh = nullptr;
template <int N>
uint64_t leaf_thunk(void* node, void* ctx)
{
    const uint64_t r = g_leaf[N](node, ctx);
    if (t_loadout) {
        char b[128];
        std::snprintf(b, sizeof b, "  leaf %d (vtbl game+%07llX) node %llX -> %u  veh ", N, (unsigned long long)kLeafVtbl[N],
                      (unsigned long long)(uintptr_t)node, (unsigned)(r & 0xFF));
        ilog(std::string(b) + ent(t_veh));
    }
    return r;
}
template <int... I>
void patch_leaves(std::integer_sequence<int, I...>)
{
    void* thunks[] = {reinterpret_cast<void*>(&leaf_thunk<I>)...};
    for (int i = 0; i < kLeaves; ++i) {
        void** slot = reinterpret_cast<void**>(g_image + kLeafVtbl[i] + 0x20);
        DWORD old = 0;
        if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &old)) continue;
        g_leaf[i] = reinterpret_cast<LeafEval*>(*slot);
        *slot = thunks[i];
        VirtualProtect(slot, sizeof(void*), old, &old);
    }
}

void patch_all() { patch_leaves(std::make_integer_sequence<int, kLeaves>{}); }

// ---- 0.4.0: the interaction condition (fn 0x140D229F0 (table, id, ped, vehicle, p5, p6) -> bool, data-driven) ----
// Logged per (id, vehicle, result). With traces\loadout.force present, Loadout (0xE7298C29) passes on any car.
using Cond = uint64_t(void*, int, void*, void*, void*, void*);
Cond* g_cond = nullptr;
uint64_t on_cond(void* t, int id, void* ped, void* veh, void* p5, void* p6)
{
    const bool lo = static_cast<uint32_t>(id) == 0xE7298C29u;
    if (lo) { ++t_loadout; t_veh = veh; }
    uint64_t r = g_cond(t, id, ped, veh, p5, p6);
    if (lo) --t_loadout;
    char b[96];
    std::snprintf(b, sizeof b, "cond id %08X -> %u  veh ", (uint32_t)id, (unsigned)(r & 0xFF));
    ilog(std::string(b) + ent(veh));
    if (static_cast<uint32_t>(id) == 0xE7298C29u && !(r & 0xFF) && g_force.load()) {
        ilog(std::string("cond FORCED loadout on veh ") + ent(veh));
        r = (r & ~0xFFull) | 1;
    }
    return r;
}
constexpr uint8_t kCondStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x30, 0x01, 0x00, 0x00};

// ---- 0.5.0: the loadout task's end (fn 0x1436E2860 (task, ped)) and its animation lookups ----
using TaskEnd = void(void*, void*);
using AnimA = void*(void*, void*, void*);
using AnimB = void*(void*, void*, uint32_t, void*, uint64_t, uint64_t);
TaskEnd* g_tend = nullptr;
AnimA* g_anima = nullptr;
AnimB* g_animb = nullptr;
std::string byte_at(const void* base, size_t off)
{
    char b[16];
    uint8_t type = 0; uint32_t e = 0; uint64_t m = 0;
    if (!base || !ent_raw(base, &type, &e, &m)) return "?";
    std::snprintf(b, sizeof b, "%02X", static_cast<const uint8_t*>(base)[off]);
    return b;
}
void on_tend(void* t, void* ped)
{
    const auto* p = static_cast<uint8_t*>(t);
    const void* def = *reinterpret_cast<void* const*>(p + 0x145 * 8);
    char b[160];
    std::snprintf(b, sizeof b, "taskend id %08X def %s flags93 %s flag981 %02X +B0 %08X +B4 %08X veh ", *reinterpret_cast<const uint32_t*>(p + 0x24),
                  def ? "yes" : "null", def ? byte_at(def, 0x93).c_str() : "-", p[0x981],
                  *reinterpret_cast<const uint32_t*>(p + 0x130 * 8 + 0xB0), *reinterpret_cast<const uint32_t*>(p + 0x130 * 8 + 0xB4));
    ilog(std::string(b) + ent(*reinterpret_cast<void* const*>(p + 0xEE0)));
    g_tend(t, ped);
}
void* on_anima(void* sub, void* veh, void* ped)
{
    void* r = g_anima(sub, veh, ped);
    ilog(std::string("animA (") + (r ? "found" : "NULL") + ") veh " + ent(veh));
    return r;
}
void* on_animb(void* ped, void* veh, uint32_t id, void* obj, uint64_t a5, uint64_t a6)
{
    void* r = g_animb(ped, veh, id, obj, a5, a6);
    char b[96];
    std::snprintf(b, sizeof b, "animB id %08X -> %s obj ", id, r ? "found" : "NULL");
    ilog(std::string(b) + ent(obj) + " veh " + ent(veh));
    return r;
}
constexpr uint8_t kTendStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xC8, 0x01, 0x00, 0x00};
constexpr uint8_t kAnimAStart[] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x40, 0x8B, 0x99, 0xB0, 0x00, 0x00, 0x00};
constexpr uint8_t kAnimBStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x40};

std::string traces_dir();

std::string traces_dir()
{
    char path[MAX_PATH]{};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&traces_dir), &self);
    GetModuleFileNameA(self, path, MAX_PATH);
    std::string dir(path);
    dir = dir.substr(0, dir.find_last_of("\\/"));
    dir = dir.substr(0, dir.find_last_of("\\/"));
    dir += "\\traces";
    CreateDirectoryA(dir.c_str(), nullptr);
    return dir;
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK) return st;
    if (const auto st = vise::fill_info(info, "rgvi-trunklab", kVersion, "Real Garages VI: trunk lab (dev)"); st != VISE_OK)
        return st;
    g_api = api;
    g_dir = traces_dir();
    vise_handle_t h{};
    api.register_tick(&on_tick, nullptr, &h);
    vise_handle_t hk{};
    int ok = 0;
    ok += api.register_hook(0x00D24010, &on_find, &g_find, &hk, kFindStart) == VISE_OK;
    ok += api.register_hook(0x037042B0, &on_avail, &g_avail, &hk, kAvailStart) == VISE_OK;
    ok += api.register_hook(0x00D229F0, &on_cond, &g_cond, &hk, kCondStart) == VISE_OK;
    ok += api.register_hook(0x036E2860, &on_tend, &g_tend, &hk, kTendStart) == VISE_OK;
    ok += api.register_hook(0x036E01D0, &on_anima, &g_anima, &hk, kAnimAStart) == VISE_OK;
    ok += api.register_hook(0x018BC600, &on_animb, &g_animb, &hk, kAnimBStart) == VISE_OK;
    ok += api.register_hook(0x02043360, &on_prompt, &g_prompt, &hk, kPromptStart) == VISE_OK;
    char line[96];
    std::snprintf(line, sizeof line, "rgvi-trunklab: %d of 7 interaction hooks on (traces\\interact.log)", ok);
    api.log(VISE_LOG_INFO, line);
    return VISE_OK;
}
