// rgvi-tracer: a dev-only VISE plugin that drives VISE's native call tracer from two hotkeys, to see which calls the
// game's own scripts make during one action (e.g. summoning a registered car). Never part of a release.
//   Ctrl+F9   clear and start tracing the game's calls (named and unnamed)
//   Script watch, always on: every game script thread that starts or ends, logged with its hash (read from the
//             game's thread table, per VISE's notes: re-deep/reverse-engineering-methods-1.0.2.1.md section 6). No
//             key: every function key is taken (Kerosene, the mouse-and-keyboard plugin); mark moments from a script.
//   Ctrl+F10  stop, and write traces\trace-<n>-summary.tsv (every distinct call, hit count, last args) and
//             traces\trace-<n>-events.jsonl (the most recent calls, in order) next to the game's plugins folder
//   Item-link watch, always on: every INVENTORY::_SET_ITEM_FOR_ENTITY link (entity -> inventory item), with the
//             item's bytes, to traces\links.log.
//   Create watch, always on: every request to the game's vehicle create queue (the game's own, e.g. a summoned
//             registered car, and VISE::_CREATE_VEHICLE's), dumped whole to traces\creates.log: the 0xC0-byte
//             request, the setup it points to, its mod list, and the calling code. Chained in front of VISE's own
//             detour on the queue (VISE's spawn intercept), which still runs for every request.
#include <vise.hpp>
#include <vise/native_tracer.hpp>
#include <vise/core_runtime.h>

#include <windows.h>
#include <intrin.h>
#include <tlhelp32.h>
#include <cstring>

#include <atomic>
#include <mutex>
#include <cstdio>
#include <algorithm>
#include <map>
#include <vector>
#include <string>
#include <vector>

namespace {

const vise_host_api_v1* g_host = nullptr;
vise_native_tracer_api_v1 g_tracer{};
bool g_have_tracer = false;
std::atomic<int> g_run{0};
std::atomic<bool> g_tracing{false};
void reset_native_log(int run); // native watch, below

void say(const char* text)
{
    if (g_host) vise::Host(g_host).log(VISE_LOG_INFO, text);
}

std::string traces_dir()
{
    char path[MAX_PATH]{};
    HMODULE self = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&say), &self);
    GetModuleFileNameA(self, path, MAX_PATH);
    std::string dir(path);
    dir = dir.substr(0, dir.find_last_of("\\/"));      // ...\plugins
    dir = dir.substr(0, dir.find_last_of("\\/"));      // the game's folder
    dir += "\\traces";
    CreateDirectoryA(dir.c_str(), nullptr);
    return dir;
}

void start()
{
    if (!g_have_tracer || g_tracing.load()) return;
    g_tracer.set_enabled(g_tracer.ctx, 0);
    g_tracer.clear_filters(g_tracer.ctx);
    g_tracer.clear_records(g_tracer.ctx);
    // each distinct call kept in the ordered events at most once a second, so the 4096-event ring covers the
    // action in order (the summary still counts every call)
    // 0.10.0: traces\block.txt (a native's hash a line) leaves the busiest ones out, and then every call of the rest is
    // kept: once a second hid calls of one native with different arguments
    uint32_t blocked = 0;
    if (FILE* f = std::fopen((traces_dir() + "\\block.txt").c_str(), "r")) {
        unsigned long long h = 0;
        while (std::fscanf(f, "%llx", &h) == 1)
            if (g_tracer.add_block(g_tracer.ctx, h) == VISE_OK) ++blocked;
        std::fclose(f);
    }
    g_tracer.set_flags(g_tracer.ctx, 0 /*named too*/, 1 /*game*/, 0 /*not mods*/, blocked ? 0 : 1000);
    g_tracer.set_enabled(g_tracer.ctx, 1);
    reset_native_log(g_run.load() + 1);
    g_tracing = true;
    vise_native_trace_stats_v1 st{};
    g_tracer.stats(g_tracer.ctx, &st);
    char line[160];
    std::snprintf(line, sizeof line, "rgvi-tracer: trace %d started (game hook %s)", g_run.load() + 1,
                  st.game_hook_active ? "active" : "NOT active");
    say(line);
}

void stop()
{
    if (!g_have_tracer || !g_tracing.load()) return;
    g_tracer.set_enabled(g_tracer.ctx, 0);
    g_tracing = false;
    const int n = ++g_run;
    vise_native_trace_stats_v1 st{};
    g_tracer.stats(g_tracer.ctx, &st);
    const std::string dir = traces_dir();
    std::vector<vise_native_trace_summary_v1> rows(static_cast<size_t>(st.unique_hashes) + 64);
    const uint32_t got = g_tracer.snapshot_summary(g_tracer.ctx, rows.data(), static_cast<uint32_t>(rows.size()));
    char name[MAX_PATH];
    std::snprintf(name, sizeof name, "%s\\trace-%d-summary.tsv", dir.c_str(), n);
    if (FILE* f = std::fopen(name, "w")) {
        std::fprintf(f, "hash\tname\thits\targs\targ0\targ1\targ2\targ3\tresult\n");
        for (uint32_t i = 0; i < got; ++i) {
            const auto& r = rows[i];
            std::fprintf(f, "0x%016llX\t%s\t%llu\t%u\t0x%llX\t0x%llX\t0x%llX\t0x%llX\t0x%llX\n",
                         static_cast<unsigned long long>(r.hash), r.name[0] ? r.name : "?",
                         static_cast<unsigned long long>(r.hit_count), r.arg_count,
                         static_cast<unsigned long long>(r.last_args[0]), static_cast<unsigned long long>(r.last_args[1]),
                         static_cast<unsigned long long>(r.last_args[2]), static_cast<unsigned long long>(r.last_args[3]),
                         static_cast<unsigned long long>(r.last_result));
        }
        std::fclose(f);
    }
    std::snprintf(name, sizeof name, "%s\\trace-%d-events.jsonl", dir.c_str(), n);
    g_tracer.dump_to_file(g_tracer.ctx, name, VISE_NATIVE_TRACE_JSONL);
    char line[256];
    std::snprintf(line, sizeof line, "rgvi-tracer: trace %d written: %u distinct calls, %llu hits (traces\\trace-%d-*)",
                  n, got, static_cast<unsigned long long>(st.total_hits), n);
    say(line);
}

// ---- script watch ----
constexpr uintptr_t kThreadArrayRva = 0x9DF7858; // GtaThread** array; u16 count at +8
std::atomic<bool> g_watch{false};
std::atomic<bool> g_watch_toggle{true}; // on from the first tick
uintptr_t g_image = 0;
std::map<uint32_t, uint32_t> g_threads; // thread id -> script hash
FILE* g_watch_file = nullptr;
uint64_t g_watch_ticks = 0;

template <typename T> bool peek(uintptr_t addr, T& out)
{
    SIZE_T got = 0;
    return addr && ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<LPCVOID>(addr), &out, sizeof(T), &got) &&
           got == sizeof(T);
}

std::map<uint32_t, uint32_t> read_threads()
{
    std::map<uint32_t, uint32_t> out;
    uintptr_t arr = 0;
    uint16_t count = 0;
    if (!peek(g_image + kThreadArrayRva, arr) || !peek(g_image + kThreadArrayRva + 8, count)) return out;
    for (uint16_t i = 0; i < count && i < 1024; ++i) {
        uintptr_t th = 0;
        if (!peek(arr + i * 8u, th) || !th) continue;
        uint8_t state = 0;
        uint32_t hash = 0, id = 0;
        if (!peek(th + 0x344, state) || !peek(th + 0x2B8, hash) || !peek(th + 0x348, id)) continue;
        if (id == 0 || (state >= 4 && state <= 7)) continue;
        out[id] = hash;
    }
    return out;
}

void watch_line(const char* what, uint32_t id, uint32_t hash)
{
    char line[160];
    std::snprintf(line, sizeof line, "rgvi-tracer: script %s: thread %u, script 0x%08X (frame %llu)", what, id, hash,
                  static_cast<unsigned long long>(g_watch_ticks));
    say(line);
    if (g_watch_file) { std::fprintf(g_watch_file, "%s\n", line); std::fflush(g_watch_file); }
}


// ---- create watch ----
// VISE patches the first 21 bytes of the game's create-queue submit with FF 25 00 00 00 00 <detour u64> (+ NOPs).
// Found by the untouched bytes that follow (VISE profile 1.0.2.1, hooks.vehicle_create "submit", from byte 21 on);
// the u64 is swapped for ours, and ours calls VISE's.
using SubmitFn = uint32_t (*)(uint8_t* req, const void* callbacks, int32_t* status);
std::atomic<SubmitFn> g_next_submit{nullptr};
uint8_t* g_submit = nullptr;
bool g_create_tried = false;
std::mutex g_create_mu;
FILE* g_create_file = nullptr;
uint32_t g_creates = 0;
constexpr uint32_t kMaxCreates = 3000;

const int kSubmitTail[] = { // -1 = any byte
    0xC5, 0x78, 0x29, 0xB4, 0x24, 0x40, 0x08, 0x00, 0x00, 0xC5, 0x78, 0x29, 0xAC, 0x24, 0x30, 0x08, 0x00, 0x00,
    0xC5, 0x78, 0x29, 0xA4, 0x24, 0x20, 0x08, 0x00, 0x00, 0xC5, 0x78, 0x29, 0x9C, 0x24, 0x10, 0x08, 0x00, 0x00,
    0xC5, 0x78, 0x29, 0x94, 0x24, 0x00, 0x08, 0x00, 0x00, 0xC5, 0x78, 0x29, 0x8C, 0x24, 0xF0, 0x07, 0x00, 0x00,
    0xC5, 0x78, 0x29, 0x84, 0x24, 0xE0, 0x07, 0x00, 0x00, 0xC5, 0xF8, 0x29, 0xBC, 0x24, 0xD0, 0x07, 0x00, 0x00,
    0xC5, 0xF8, 0x29, 0xB4, 0x24, 0xC0, 0x07, 0x00, 0x00, 0x48, 0x89, 0xCB, 0x31, 0xC9, 0x4C, 0x89, 0xC6, 0x48,
    0x89, 0xD7, 0x41, 0xC7, 0x00, 0x00, 0x00, 0x00, 0x00, 0xE8, -1, -1, -1, -1, 0x84, 0xC0, 0x0F, 0x84,
};
constexpr size_t kSubmitHead = 21;

void hex_line(FILE* f, const char* label, uintptr_t addr, size_t len)
{
    std::vector<uint8_t> b(len);
    SIZE_T got = 0;
    if (!addr || !ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<LPCVOID>(addr), b.data(), len, &got) || got != len) {
        std::fprintf(f, "  %s @%016llX: unreadable\n", label, static_cast<unsigned long long>(addr));
        return;
    }
    std::fprintf(f, "  %s @%016llX:\n", label, static_cast<unsigned long long>(addr));
    for (size_t i = 0; i < len; i += 16) {
        std::fprintf(f, "    +%03zX:", i);
        for (size_t j = i; j < i + 16 && j < len; ++j) std::fprintf(f, " %02X", b[j]);
        std::fprintf(f, "\n");
    }
}

uint32_t create_detour(uint8_t* req, const void* callbacks, int32_t* status)
{
    void* const caller = _ReturnAddress();
    SubmitFn next = g_next_submit.load(std::memory_order_acquire);
    {
        std::lock_guard<std::mutex> lock(g_create_mu);
        if (g_create_file && req && g_creates < kMaxCreates) {
            ++g_creates;
            uint64_t model = 0, variation = 0, mods = 0;
            uint32_t mod_count = 0;
            peek(reinterpret_cast<uintptr_t>(req), model);
            peek(reinterpret_cast<uintptr_t>(req) + 0x10, variation);
            peek(reinterpret_cast<uintptr_t>(req) + 0x64, mod_count);
            peek(reinterpret_cast<uintptr_t>(req) + 0x68, mods);
            const uintptr_t c = reinterpret_cast<uintptr_t>(caller);
            SYSTEMTIME t{};
            GetLocalTime(&t);
            std::fprintf(g_create_file, "create #%u %02d:%02d:%02d.%03d model 0x%016llX, caller %s+0x%llX, thread %lu\n",
                         g_creates, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds, static_cast<unsigned long long>(model),
                         (c >= g_image && c < g_image + 0x20000000) ? "game" : "other",
                         static_cast<unsigned long long>((c >= g_image && c < g_image + 0x20000000) ? c - g_image : c),
                         GetCurrentThreadId());
            hex_line(g_create_file, "request", reinterpret_cast<uintptr_t>(req), 0xC0);
            if (variation) hex_line(g_create_file, "variation", static_cast<uintptr_t>(variation), 0x100);
            const uintptr_t inline_mods = reinterpret_cast<uintptr_t>(req) + 0x70;
            if (mods && mods != inline_mods && mod_count && mod_count < 256)
                hex_line(g_create_file, "mods", static_cast<uintptr_t>(mods), mod_count * 4u);
            if (callbacks) hex_line(g_create_file, "callbacks", reinterpret_cast<uintptr_t>(callbacks), 0x40);
            std::fflush(g_create_file);
        }
    }
    const uint32_t id = next ? next(req, callbacks, status) : 0xFFFFFFFFu;
    {
        std::lock_guard<std::mutex> lock(g_create_mu);
        if (g_create_file && g_creates <= kMaxCreates) {
            int32_t st = 0;
            if (status) peek(reinterpret_cast<uintptr_t>(status), st);
            std::fprintf(g_create_file, "  -> request id 0x%08X, status %d\n", id, st);
            std::fflush(g_create_file);
        }
    }
    return id;
}

void install_create_watch()
{
    g_create_tried = true;
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(g_image);
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(g_image + dos->e_lfanew);
    const size_t size = nt->OptionalHeader.SizeOfImage;
    const size_t n = sizeof kSubmitTail / sizeof kSubmitTail[0];
    uint8_t* found = nullptr;
    int hits = 0;
    MEMORY_BASIC_INFORMATION mbi{};
    for (uintptr_t a = g_image; a < g_image + size; a = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize) {
        if (!VirtualQuery(reinterpret_cast<LPCVOID>(a), &mbi, sizeof mbi)) break;
        const DWORD p = mbi.Protect & 0xFF;
        if (mbi.State != MEM_COMMIT || (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || !(p == PAGE_EXECUTE_READ || p == PAGE_EXECUTE_READWRITE || p == PAGE_EXECUTE_WRITECOPY)) continue;
        auto* b = static_cast<uint8_t*>(mbi.BaseAddress);
        for (size_t i = kSubmitHead; i + n <= mbi.RegionSize; ++i) {
            if (b[i] != 0xC5) continue;
            size_t k = 0;
            while (k < n && (kSubmitTail[k] < 0 || b[i + k] == kSubmitTail[k])) ++k;
            if (k == n) { found = b + i - kSubmitHead; ++hits; }
        }
    }
    char line[256];
    if (hits != 1) {
        std::snprintf(line, sizeof line, "rgvi-tracer: create watch off: the create queue was found %d times", hits);
        say(line);
        return;
    }
    static const uint8_t kJmp[6] = {0xFF, 0x25, 0x00, 0x00, 0x00, 0x00};
    if (std::memcmp(found, kJmp, 6) != 0) {
        std::snprintf(line, sizeof line, "rgvi-tracer: create watch off: the queue at +0x%llX isn't hooked by VISE (%02X %02X)",
                      static_cast<unsigned long long>(found - reinterpret_cast<uint8_t*>(g_image)), found[0], found[1]);
        say(line);
        return;
    }
    HMODULE self = nullptr; // pinned: the queue jumps into this DLL from now on, so it must never unload
    if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                            reinterpret_cast<LPCSTR>(&create_detour), &self)) { say("rgvi-tracer: create watch off: can't pin the plugin"); return; }
    uint64_t vise_detour = 0;
    std::memcpy(&vise_detour, found + 6, 8);
    g_next_submit.store(reinterpret_cast<SubmitFn>(vise_detour), std::memory_order_release);
    const std::string path = traces_dir() + "\\creates.log";
    g_create_file = std::fopen(path.c_str(), "a");
    if (g_create_file) std::fprintf(g_create_file, "---- create watch on (queue at game+0x%llX)\n",
                                    static_cast<unsigned long long>(found - reinterpret_cast<uint8_t*>(g_image)));
    DWORD old = 0;
    if (!VirtualProtect(found + 6, 8, PAGE_EXECUTE_READWRITE, &old)) { say("rgvi-tracer: create watch off: can't write the jump"); return; }
    const uint64_t mine = reinterpret_cast<uint64_t>(&create_detour);
    if ((reinterpret_cast<uintptr_t>(found + 6) & 7) == 0)
        InterlockedExchange64(reinterpret_cast<volatile LONG64*>(found + 6), static_cast<LONG64>(mine));
    else
        std::memcpy(found + 6, &mine, 8);
    DWORD tmp = 0;
    VirtualProtect(found + 6, 8, old, &tmp);
    FlushInstructionCache(GetCurrentProcess(), found, 14);
    g_submit = found;
    std::snprintf(line, sizeof line, "rgvi-tracer: create watch on (queue at game+0x%llX, in front of VISE's detour); traces\\creates.log",
                  static_cast<unsigned long long>(found - reinterpret_cast<uint8_t*>(g_image)));
    say(line);
}


// ---- item-link watch ----
// INVENTORY::_SET_ITEM_FOR_ENTITY's handler calls game+0x3E96110(inventory id, scrGuid* entity, item*): it links
// the entity to an item of that inventory (a registered car to its vehicle item). Hooked at its prologue (16 bytes,
// no relative instructions) to log every link with the item bytes, so the item id can be copied into a lab.
constexpr uintptr_t kItemLinkRva = 0x03E96110;
const uint8_t kItemLinkPrologue[16] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x70, 0x89, 0xCE,
                                       0x48, 0x8B, 0x02, 0x48, 0x8B, 0x4A, 0x08};
using ItemLinkFn = void (*)(uint32_t inv, const uint64_t* entity, const void* item);
ItemLinkFn g_item_link_tramp = nullptr;
FILE* g_link_file = nullptr;
uint32_t g_links = 0;

void item_link_detour(uint32_t inv, const uint64_t* entity, const void* item)
{
    void* const caller = _ReturnAddress();
    {
        std::lock_guard<std::mutex> lock(g_create_mu);
        if (g_link_file && g_links < 2000) {
            ++g_links;
            uint64_t e0 = 0, e1 = 0;
            peek(reinterpret_cast<uintptr_t>(entity), e0);
            peek(reinterpret_cast<uintptr_t>(entity) + 8, e1);
            const uintptr_t c = reinterpret_cast<uintptr_t>(caller);
            SYSTEMTIME t{};
            GetLocalTime(&t);
            std::fprintf(g_link_file, "link #%u %02d:%02d:%02d.%03d inventory 0x%08X, entity %016llX %016llX, caller game+0x%llX\n",
                         g_links, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds, inv, static_cast<unsigned long long>(e0),
                         static_cast<unsigned long long>(e1), static_cast<unsigned long long>(c - g_image));
            if (item) hex_line(g_link_file, "item", reinterpret_cast<uintptr_t>(item), 0x40);
            else std::fprintf(g_link_file, "  item: null\n");
            std::fflush(g_link_file);
        }
    }
    g_item_link_tramp(inv, entity, item);
}

void install_item_link_watch()
{
    auto* target = reinterpret_cast<uint8_t*>(g_image + kItemLinkRva);
    char line[200];
    if (std::memcmp(target, kItemLinkPrologue, sizeof kItemLinkPrologue) != 0) {
        std::snprintf(line, sizeof line, "rgvi-tracer: item-link watch off: unexpected bytes at game+0x%llX (%02X %02X %02X)",
                      static_cast<unsigned long long>(kItemLinkRva), target[0], target[1], target[2]);
        say(line);
        return;
    }
    // trampoline: the 16 original bytes, then jmp back to target+16
    auto* tramp = static_cast<uint8_t*>(VirtualAlloc(nullptr, 64, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    if (!tramp) { say("rgvi-tracer: item-link watch off: no trampoline memory"); return; }
    std::memcpy(tramp, target, 16);
    const uint8_t jmp[6] = {0xFF, 0x25, 0, 0, 0, 0};
    std::memcpy(tramp + 16, jmp, 6);
    const uint64_t back = reinterpret_cast<uint64_t>(target + 16);
    std::memcpy(tramp + 22, &back, 8);
    DWORD old = 0;
    VirtualProtect(tramp, 64, PAGE_EXECUTE_READ, &old);
    FlushInstructionCache(GetCurrentProcess(), tramp, 64);
    g_item_link_tramp = reinterpret_cast<ItemLinkFn>(tramp);
    const std::string path = traces_dir() + "\\links.log";
    g_link_file = std::fopen(path.c_str(), "a");
    if (g_link_file) std::fprintf(g_link_file, "---- item-link watch on\n");
    uint8_t patch[16];
    std::memcpy(patch, jmp, 6);
    const uint64_t mine = reinterpret_cast<uint64_t>(&item_link_detour);
    std::memcpy(patch + 6, &mine, 8);
    patch[14] = 0x90;
    patch[15] = 0x90;
    if (!VirtualProtect(target, 16, PAGE_EXECUTE_READWRITE, &old)) { say("rgvi-tracer: item-link watch off: can't write"); return; }
    std::memcpy(target, patch, 16);
    DWORD tmp = 0;
    VirtualProtect(target, 16, old, &tmp);
    FlushInstructionCache(GetCurrentProcess(), target, 16);
    say("rgvi-tracer: item-link watch on (_SET_ITEM_FOR_ENTITY); traces\\links.log");
}


// ---- native watch ----
// A few native handlers hooked at their entry, logging every argument cell and 0x80 bytes behind each cell that
// points at readable memory (traces\natives.log). Every handler here opens with
//   push rsi; [push rdi;] sub rsp, imm8; cmp dword [rcx+10h], 0; mov rsi, rcx; js <err>
// and its error path jumps back to just after the js. The opening is copied to a trampoline with the js rebuilt.
struct NativeWatch {
    const char* name;
    uintptr_t rva;
    uint32_t cells;
    void* tramp = nullptr;
};
// 0.7.0: the mod shop door test (which check turns an unregisterable car away). The trunk set (0.6.0) was
// _SET_ENTITY_OWNER, the area trigger, the three inventory transaction natives and _REGISTER_VEHICLE_AI_FLAG.
NativeWatch g_natives[] = {
    {"VEHICLE::_GET_SHOP_TYPES_FOR_VEHICLE_ITEM", 0x04A85D10, 2},
    {"VEHICLE::_GET_SHOP_TYPES_FOR_MOD_ITEM", 0x04A85CC0, 2},
    {"VEHICLE::_DOES_VEHICLE_MODEL_HAVE_ANY_TAG", 0x04A810D0, 3},
    {"VEHICLE::_DOES_VEHICLE_MODEL_HAVE_ALL_TAGS", 0x04A81070, 3},
    {"VEHICLE::_GET_ALL_VEHICLE_MODEL_TAGS", 0x04A81B90, 2},
    {"VEHICLE::_GET_CURRENT_VEHICLE_ITEM", 0x04A829C0, 2},
    {"VEHICLE::_GET_VEHICLE_MARKET_CATEGORY_FROM_MODEL", 0x04A86AC0, 2},
    // the door trace: the Blista's door opened after _GET_ENTITY_ITEM_HAS_FLAGS(car, 0x4000000); at the Patriot's the
    // shop asked _GET_ITEM_CATEGORY of its Camo Desert part (737343C2) and filled out that category's item info
    {"ITEMDATABASE::_GET_ITEM_CATEGORY", 0x04A83C50, 2},
    {"ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_INFO", 0x03E8CF10, 2},
    {"ENTITY::_GET_ENTITY_ITEM_HAS_FLAGS", 0x03C0A1E0, 3},
    // only the Patriot's door asked this (unlock 0x35FBEA7B: valid, not unlocked); see kForceUnlock
    {"UNLOCK::UNLOCK_IS_UNLOCKED", 0x044CB870, 2},
    // 0.8.0: the tracker jammer (docs/research/tracker-jammer.md). Randy's compound script made a script area and
    // applied a preset to it as the player drove up; a tracker's call-in read the current script area of type 4.
    {"MISC::_CREATE_SCRIPT_AREA", 0x03C18BB0, 3},
    {"MISC::_APPLY_PRESET_TO_SCRIPT_AREA", 0x03C18850, 2},
    {"PLAYER::_GET_CURRENT_PLAYER_SCRIPT_AREA_OF_TYPE", 0x044FF020, 2},
    {"MISC::_GET_SCRIPT_AREA_INFO", 0x02F1F550, 2},
    {"MISC::_SET_SCRIPT_AREA_EVENT_TRIGGER", 0x03C1A810, 2},
    {"MISC::_REGISTER_SCRIPT_AREA_EVENT_TRIGGER_FOR_ENTITY", 0x03C1A2C0, 8},
    {"VOLUME::_SET_VOLUME_RESTRICTION_FLAG", 0x0446A4C0, 4},
    {"VOLUME::REQUEST_VOLUME_LOCK_WITH_ARGS", 0x04A8D6F0, 1},
    {"POPULATION::ADD_AMBIENT_SPAWN_RESTRICTION", 0x044FBC70, 7},
    {"DECORATOR::DECOR_SET_INT", 0x03CDA220, 4},
    {"LAW::_GET_CRIME_SEVERITY", 0x03E931A0, 7},
    {"LAW::SUPPRESS_CRIME_THIS_FRAME", 0x03E926E0, 5},
};
constexpr int kUnlockWatch = 10;               // index of UNLOCK_IS_UNLOCKED above
constexpr uint32_t kForceUnlock = 0x35FBEA7Bu; // answered "unlocked" while traces\force-unlock.on exists (memory only)
std::atomic<bool> g_force_unlock{false};
// traces\fake-item.txt "FROM TO" (hex): _GET_CURRENT_VEHICLE_ITEM answers TO wherever the game's answer is FROM
// (e.g. "D62C3613 1456E9C9": the Patriot (1992) answers as the Blista did). Memory only; delete the file to stop.
constexpr int kItemWatch = 5;                  // index of _GET_CURRENT_VEHICLE_ITEM above
std::atomic<uint64_t> g_fake_item{0};          // (from << 32) | to, 0 = off
std::atomic<uint32_t> g_faked{0};
std::atomic<uint32_t> g_forced{0};
FILE* g_native_file = nullptr;
uint32_t g_native_hits = 0;

bool readable(uint64_t a)
{
    if (a < 0x10000 || a > 0x7FFFFFFFFFFFull) return false;
    uint8_t b = 0;
    return peek(static_cast<uintptr_t>(a), b);
}

void native_log(int idx, uint64_t* ctx, bool after)
{
    std::lock_guard<std::mutex> lock(g_create_mu);
    if (!g_native_file || g_native_hits >= 20000) return;
    const NativeWatch& w = g_natives[idx];
    uint64_t args = 0;
    peek(reinterpret_cast<uintptr_t>(ctx), args);
    if (after) {
        uint64_t res_ptr = 0, res = 0;
        peek(reinterpret_cast<uintptr_t>(ctx) + 8, res_ptr);
        if (res_ptr) peek(static_cast<uintptr_t>(res_ptr), res);
        std::fprintf(g_native_file, "  after: result %016llX\n", static_cast<unsigned long long>(res));
        for (uint32_t i = 0; i < w.cells; ++i) {
            uint64_t v = 0;
            peek(static_cast<uintptr_t>(args) + i * 8u, v);
            if (readable(v)) {
                char label[32];
                std::snprintf(label, sizeof label, "cell %u after", i);
                hex_line(g_native_file, label, static_cast<uintptr_t>(v), 0x80);
            }
        }
        std::fflush(g_native_file);
        return;
    }
    ++g_native_hits;
    SYSTEMTIME t{};
    GetLocalTime(&t);
    std::fprintf(g_native_file, "%s #%u %02d:%02d:%02d.%03d\n", w.name, g_native_hits, t.wHour, t.wMinute, t.wSecond,
                 t.wMilliseconds);
    for (uint32_t i = 0; i < w.cells; ++i) {
        uint64_t v = 0;
        peek(static_cast<uintptr_t>(args) + i * 8u, v);
        std::fprintf(g_native_file, "  cell %u: %016llX\n", i, static_cast<unsigned long long>(v));
        if (readable(v)) {
            char label[32];
            std::snprintf(label, sizeof label, "cell %u ->", i);
            hex_line(g_native_file, label, static_cast<uintptr_t>(v), 0x80);
        }
    }
    std::fflush(g_native_file);
}

template <int I> void native_detour(uint64_t* ctx)
{
    // only between start and stop (0.7.0): model tag checks run all the time and would fill the log first
    const bool on = g_tracing.load();
    if (on) native_log(I, ctx, false);
    reinterpret_cast<void (*)(uint64_t*)>(g_natives[I].tramp)(ctx);
    if constexpr (I == kUnlockWatch) {
        if (g_force_unlock.load()) {
            uint64_t args = 0, a0 = 0, res_ptr = 0;
            peek(reinterpret_cast<uintptr_t>(ctx), args);
            if (args) peek(static_cast<uintptr_t>(args), a0);
            peek(reinterpret_cast<uintptr_t>(ctx) + 8, res_ptr);
            if (static_cast<uint32_t>(a0) == kForceUnlock && readable(res_ptr)) {
                *reinterpret_cast<uint64_t*>(res_ptr) = 1;
                ++g_forced;
            }
        }
    }
    if constexpr (I == kItemWatch) {
        if (const uint64_t fk = g_fake_item.load()) {
            uint64_t res_ptr = 0, res = 0;
            peek(reinterpret_cast<uintptr_t>(ctx) + 8, res_ptr);
            if (readable(res_ptr) && peek(static_cast<uintptr_t>(res_ptr), res) &&
                static_cast<uint32_t>(res) == static_cast<uint32_t>(fk >> 32)) {
                *reinterpret_cast<int64_t*>(res_ptr) = static_cast<int32_t>(static_cast<uint32_t>(fk));
                ++g_faked;
            }
        }
    }
    if (on) native_log(I, ctx, true);
}
using NativeDetour = void (*)(uint64_t*);
const NativeDetour g_native_detours[] = {&native_detour<0>, &native_detour<1>, &native_detour<2>, &native_detour<3>,
                                         &native_detour<4>, &native_detour<5>, &native_detour<6>, &native_detour<7>,
                                         &native_detour<8>, &native_detour<9>, &native_detour<10>, &native_detour<11>,
                                         &native_detour<12>, &native_detour<13>, &native_detour<14>, &native_detour<15>,
                                         &native_detour<16>, &native_detour<17>, &native_detour<18>, &native_detour<19>,
                                         &native_detour<20>, &native_detour<21>, &native_detour<22>};
static_assert(sizeof g_native_detours / sizeof g_native_detours[0] == sizeof g_natives / sizeof g_natives[0]);

void write_abs_jmp(uint8_t* at, uint64_t to)
{
    at[0] = 0xFF; at[1] = 0x25; at[2] = at[3] = at[4] = at[5] = 0;
    std::memcpy(at + 6, &to, 8);
}

bool install_native_hook(int idx)
{
    NativeWatch& w = g_natives[idx];
    auto* t = reinterpret_cast<uint8_t*>(g_image + w.rva);
    size_t k = 0;
    if (t[k] != 0x56) return false;
    ++k;
    if (t[k] == 0x57) ++k;
    if (!(t[k] == 0x48 && t[k + 1] == 0x83 && t[k + 2] == 0xEC)) return false;
    k += 4;
    static const uint8_t cmp_mov[7] = {0x83, 0x79, 0x10, 0x00, 0x48, 0x89, 0xCE};
    if (std::memcmp(t + k, cmp_mov, 7) != 0) return false;
    k += 7;
    const size_t prefix = k;
    uint64_t js_target = 0;
    size_t js_len = 0;
    if (t[k] == 0x78) { js_len = 2; js_target = reinterpret_cast<uint64_t>(t + k + 2) + static_cast<int8_t>(t[k + 1]); }
    else if (t[k] == 0x0F && t[k + 1] == 0x88) {
        int32_t rel = 0;
        std::memcpy(&rel, t + k + 2, 4);
        js_len = 6;
        js_target = reinterpret_cast<uint64_t>(t + k + 6) + rel;
    } else return false;
    const size_t patch_len = prefix + js_len;
    if (patch_len < 14) return false;
    // trampoline: prefix | js +14 (to the error stub) | jmp abs back | error stub: jmp abs js_target
    auto* tr = static_cast<uint8_t*>(VirtualAlloc(nullptr, 96, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    if (!tr) return false;
    std::memcpy(tr, t, prefix);
    size_t o = prefix;
    tr[o++] = 0x0F; tr[o++] = 0x88;
    const int32_t skip = 14; // over the jmp back
    std::memcpy(tr + o, &skip, 4);
    o += 4;
    write_abs_jmp(tr + o, reinterpret_cast<uint64_t>(t + patch_len));
    o += 14;
    write_abs_jmp(tr + o, js_target);
    DWORD old = 0;
    VirtualProtect(tr, 96, PAGE_EXECUTE_READ, &old);
    FlushInstructionCache(GetCurrentProcess(), tr, 96);
    w.tramp = tr;
    uint8_t patch[32];
    write_abs_jmp(patch, reinterpret_cast<uint64_t>(g_native_detours[idx]));
    for (size_t i = 14; i < patch_len; ++i) patch[i] = 0x90;
    if (!VirtualProtect(t, patch_len, PAGE_EXECUTE_READWRITE, &old)) return false;
    std::memcpy(t, patch, patch_len);
    DWORD tmp = 0;
    VirtualProtect(t, patch_len, old, &tmp);
    FlushInstructionCache(GetCurrentProcess(), t, patch_len);
    return true;
}

void reset_native_log(int run)
{
    std::lock_guard<std::mutex> lock(g_create_mu);
    g_native_hits = 0;
    if (g_native_file) std::fprintf(g_native_file, "---- trace %d\n", run);
}

void install_native_watch()
{
    const std::string path = traces_dir() + "\\natives.log";
    g_native_file = std::fopen(path.c_str(), "a");
    if (g_native_file) std::fprintf(g_native_file, "---- native watch on\n");
    std::string on = "rgvi-tracer: native watch on:", off;
    for (int i = 0; i < static_cast<int>(sizeof g_natives / sizeof g_natives[0]); ++i) {
        if (install_native_hook(i)) on += std::string(" ") + g_natives[i].name;
        else off += std::string(" ") + g_natives[i].name;
    }
    say(on.c_str());
    if (!off.empty()) say((std::string("rgvi-tracer: native watch skipped (unexpected code):") + off).c_str());
}

// ---- 0.9.0 snapshot: traces\snap.<label> dumps every live script thread (struct, program, pointed-to memory) ----
void dump_region(FILE* f, uintptr_t addr, size_t len)
{
    std::vector<uint8_t> page(0x1000);
    for (size_t off = 0; off < len; off += 0x1000) {
        const size_t n = (len - off < 0x1000) ? len - off : 0x1000;
        SIZE_T got = 0;
        if (!ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<LPCVOID>(addr + off), page.data(), n, &got) || got != n)
            std::fill(page.begin(), page.begin() + n, 0xEE);
        std::fwrite(page.data(), 1, n, f);
    }
}

void snapshot(const std::string& label)
{
    if (!g_image) { say("rgvi-tracer: snapshot skipped, image not matched yet"); return; }
    const std::string dir = traces_dir() + "\\snap-" + label;
    CreateDirectoryA(dir.c_str(), nullptr);
    FILE* idx = std::fopen((dir + "\\index.tsv").c_str(), "w");
    if (!idx) return;
    std::fprintf(idx, "image\t0x%llX\n", static_cast<unsigned long long>(g_image));
    uintptr_t arr = 0;
    uint16_t count = 0;
    peek(g_image + kThreadArrayRva, arr);
    peek(g_image + kThreadArrayRva + 8, count);
    int n = 0;
    for (uint16_t i = 0; i < count && i < 1024; ++i) {
        uintptr_t th = 0;
        if (!peek(arr + i * 8u, th) || !th) continue;
        uint8_t state = 0;
        uint32_t hash = 0, id = 0;
        uintptr_t prog = 0;
        if (!peek(th + 0x344, state) || !peek(th + 0x2B8, hash) || !peek(th + 0x348, id)) continue;
        if (id == 0 || (state >= 4 && state <= 7)) continue;
        peek(th + 0x270, prog);
        char name[MAX_PATH];
        std::snprintf(name, sizeof name, "%s\\t%u-%08X", dir.c_str(), id, hash);
        CreateDirectoryA(name, nullptr);
        std::string base = name;
        if (FILE* f = std::fopen((base + "\\thread.bin").c_str(), "wb")) { dump_region(f, th, 0x800); std::fclose(f); }
        uint64_t code_len = 0;
        if (prog && peek(prog + 0xF8, code_len)) {
            if (code_len > 0x800000) code_len = 0x800000;
            if (FILE* f = std::fopen((base + "\\program.bin").c_str(), "wb")) { dump_region(f, prog, 0x180 + code_len); std::fclose(f); }
        }
        // every heap pointer in the thread struct: 0x4000 bytes from it (stacks, statics, data sources)
        FILE* pl = std::fopen((base + "\\ptrs.tsv").c_str(), "w");
        for (uint32_t off = 0; off < 0x800; off += 8) {
            uint64_t v = 0;
            if (!peek(th + off, v) || !readable(v) || (v >= g_image && v < g_image + 0x10000000)) continue;
            char pn[MAX_PATH];
            std::snprintf(pn, sizeof pn, "%s\\p%03X.bin", base.c_str(), off);
            if (FILE* f = std::fopen(pn, "wb")) { dump_region(f, static_cast<uintptr_t>(v), 0x4000); std::fclose(f); }
            if (pl) std::fprintf(pl, "%03X\t0x%llX\n", off, static_cast<unsigned long long>(v));
        }
        if (pl) std::fclose(pl);
        std::fprintf(idx, "%u\t%08X\t%u\t0x%llX\t0x%llX\t%llu\n", id, hash, state, static_cast<unsigned long long>(th),
                     static_cast<unsigned long long>(prog), static_cast<unsigned long long>(code_len));
        ++n;
    }
    std::fclose(idx);
    char line[200];
    std::snprintf(line, sizeof line, "rgvi-tracer: snapshot '%s' written: %d threads (traces\\snap-%s)", label.c_str(), n, label.c_str());
    say(line);
}

// ---- 0.10.0 tracker jam research (docs/research/tracker-jammer.md) ----
// The tracker HUD (fn 0x14038a330) reads the car's theft component (ECS GlobalECS_G1E, getter 0x04FC0920 by the
// entity's ECS id at +0x9C) and shows the "blocked" icon when byte +0x168 has bit 0x40. The car comes from the global
// at 0x0AB760C8 (fn 0x141b32940 reads the player's vehicle there). This logs the component's tracker fields when they
// change (traces\jam.log), can force the bit (file traces\jam.force), and can put a hardware write watch on +0x168
// (file traces\jam.watch) that logs the writing code.
constexpr uintptr_t kPlayerVehicleRva = 0x0AB760C8;
constexpr uintptr_t kTheftCompGetterRva = 0x04FC0920;
FILE* g_jam_file = nullptr;
uintptr_t g_jam_veh = 0, g_jam_comp = 0;
uint8_t g_jam_last[0x60]{};
bool g_jam_have = false;

uintptr_t theft_component(uintptr_t veh)
{
    uint32_t ecs = 0;
    if (!veh || !peek(veh + 0x9C, ecs) || !ecs) return 0;
    using Get = uintptr_t(*)(uint32_t);
    return reinterpret_cast<Get>(g_image + kTheftCompGetterRva)(ecs);
}

void jam_say(const char* line)
{
    if (!g_jam_file) g_jam_file = std::fopen((traces_dir() + "\\jam.log").c_str(), "a");
    if (!g_jam_file) return;
    SYSTEMTIME t;
    GetLocalTime(&t);
    std::fprintf(g_jam_file, "%02d:%02d:%02d.%03d %s\n", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds, line);
    std::fflush(g_jam_file);
}

// hardware write watch
struct HwHit { uint64_t rip; uint64_t frames[6]; uint8_t value; };
constexpr int kHwRing = 64;
HwHit g_hw_ring[kHwRing];
std::atomic<uint32_t> g_hw_head{0}, g_hw_tail{0};
std::atomic<uintptr_t> g_hw_addr{0};
PVOID g_hw_veh = nullptr;

LONG CALLBACK hw_handler(EXCEPTION_POINTERS* ep)
{
    if (ep->ExceptionRecord->ExceptionCode != EXCEPTION_SINGLE_STEP) return EXCEPTION_CONTINUE_SEARCH;
    CONTEXT* c = ep->ContextRecord;
    if (!(c->Dr6 & 1)) return EXCEPTION_CONTINUE_SEARCH;
    c->Dr6 = 0;
    const uint32_t h = g_hw_head.load();
    if (h - g_hw_tail.load() < kHwRing) {
        HwHit& hit = g_hw_ring[h % kHwRing];
        hit.rip = c->Rip;
        hit.value = 0;
        if (const uintptr_t a = g_hw_addr.load()) hit.value = *reinterpret_cast<volatile uint8_t*>(a);
        CONTEXT u = *c;
        for (int i = 0; i < 6; ++i) {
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
        g_hw_head.store(h + 1);
    }
    return EXCEPTION_CONTINUE_EXECUTION;
}

DWORD WINAPI hw_apply(LPVOID param)
{
    const uintptr_t addr = reinterpret_cast<uintptr_t>(param);
    const DWORD me = GetCurrentThreadId(), pid = GetCurrentProcessId();
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    THREADENTRY32 te{};
    te.dwSize = sizeof te;
    int n = 0;
    for (BOOL ok = Thread32First(snap, &te); ok; ok = Thread32Next(snap, &te)) {
        if (te.th32OwnerProcessID != pid || te.th32ThreadID == me) continue;
        HANDLE th = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_SET_CONTEXT, FALSE, te.th32ThreadID);
        if (!th) continue;
        if (SuspendThread(th) != static_cast<DWORD>(-1)) {
            CONTEXT c{};
            c.ContextFlags = CONTEXT_DEBUG_REGISTERS;
            if (GetThreadContext(th, &c)) {
                if (addr) {
                    c.Dr0 = addr;
                    c.Dr7 = (c.Dr7 & ~0xF0003ull) | 1ull | (1ull << 16); // L0, write, 1 byte
                } else {
                    c.Dr0 = 0;
                    c.Dr7 &= ~0xF0003ull;
                }
                if (SetThreadContext(th, &c)) ++n;
            }
            ResumeThread(th);
        }
        CloseHandle(th);
    }
    CloseHandle(snap);
    char line[128];
    std::snprintf(line, sizeof line, "hw watch %s 0x%llX on %d threads", addr ? "set" : "cleared",
                  static_cast<unsigned long long>(addr), n);
    jam_say(line);
    return 0;
}

void hw_watch(uintptr_t addr)
{
    if (!g_hw_veh) g_hw_veh = AddVectoredExceptionHandler(1, hw_handler);
    g_hw_addr = addr;
    if (HANDLE t = CreateThread(nullptr, 0, hw_apply, reinterpret_cast<LPVOID>(addr), 0, nullptr)) CloseHandle(t);
}

// ---- 0.10.2 script-area settings dump (file traces\areas.dump) ----
// Script area = object found by name (fn 0x14019bad0); settings array at +0x28 (count +0x24), type bitset at +0x54.
// A setting's vtable +0x20 returns its type id; the tracker jam asks for type 0x4D (fn 0x14301d550 -> 0x145289370).
// Presets (_APPLY_PRESET_TO_SCRIPT_AREA -> fn 0x142b08de0): open hash table, base qword at 0x0AB5D200 (sic below),
// capacity dword at 0x0AB5D1F8, entries 0x18 bytes {u32 hash, _, setting** list +8, u16 count +0x10}.
int setting_type_raw(uintptr_t st)
{
    __try {
        uintptr_t vt = *reinterpret_cast<uintptr_t*>(st);
        using F = int(*)(uintptr_t);
        return reinterpret_cast<F>(*reinterpret_cast<uintptr_t*>(vt + 0x20))(st);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return -2; }
}

uintptr_t area_by_name_raw(uint32_t name)
{
    __try {
        using F = uintptr_t(*)(uint32_t);
        return reinterpret_cast<F>(g_image + 0x0019BAD0)(name);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

void dump_settings(FILE* f, uintptr_t list, uint32_t count)
{
    for (uint32_t i = 0; i < count && i < 128; ++i) {
        uintptr_t st = 0, vt = 0;
        if (!peek(list + i * 8u, st) || !st || !peek(st, vt)) continue;
        std::fprintf(f, "    setting %u obj 0x%llX vt img+0x%llX type %d\n", i, static_cast<unsigned long long>(st),
                     static_cast<unsigned long long>(vt - g_image), setting_type_raw(st));
    }
}

void dump_areas()
{
    FILE* f = std::fopen((traces_dir() + "\\areas.txt").c_str(), "w");
    if (!f) return;
    for (uint32_t name : {0x3EF9C21Du, 0x3F0A45ACu, 0x823D6945u, 0x53D45990u}) {
        const uintptr_t a = area_by_name_raw(name);
        std::fprintf(f, "area %08X obj 0x%llX\n", name, static_cast<unsigned long long>(a));
        if (!a) continue;
        uint32_t m[4]{}, cnt = 0;
        uintptr_t list = 0;
        for (int i = 0; i < 4; ++i) peek(a + 0x54 + i * 4, m[i]);
        peek(a + 0x24, cnt);
        peek(a + 0x28, list);
        std::fprintf(f, "  mask %08X %08X %08X %08X  (type 77 %s)  settings %u\n", m[0], m[1], m[2], m[3],
                     (m[2] >> 13) & 1 ? "YES" : "no", cnt);
        dump_settings(f, list, cnt);
        std::string hex;
        char h[4];
        for (int i = 0; i < 0xE0; ++i) {
            uint8_t b = 0;
            peek(a + i, b);
            if (i % 32 == 0) hex += "\n   ";
            std::snprintf(h, sizeof h, " %02X", b);
            hex += h;
        }
        std::fprintf(f, "  raw:%s\n", hex.c_str());
    }
    uint32_t cap = 0;
    uintptr_t base = 0;
    peek(g_image + 0x0AB5D1F8, cap);
    peek(g_image + 0x0AB5D200, base);
    std::fprintf(f, "presets cap %u base 0x%llX\n", cap, static_cast<unsigned long long>(base));
    int listed = 0;
    for (uint32_t i = 0; i < cap && i < 65536 && base; ++i) {
        uint32_t hash = 0;
        uintptr_t list = 0;
        uint16_t cnt = 0;
        if (!peek(base + i * 0x18u, hash) || !hash) continue;
        peek(base + i * 0x18u + 8, list);
        peek(base + i * 0x18u + 0x10, cnt);
        std::string types;
        bool has77 = false;
        for (uint16_t k = 0; k < cnt && k < 64; ++k) {
            uintptr_t st = 0;
            if (!peek(list + k * 8u, st) || !st) continue;
            const int t = setting_type_raw(st);
            if (t == 77) has77 = true;
            types += " " + std::to_string(t);
        }
        std::fprintf(f, "preset %08X n=%u%s:%s\n", hash, cnt, has77 ? " [77]" : "", types.c_str());
        ++listed;
    }
    std::fprintf(f, "presets listed %d\n", listed);
    std::fclose(f);
    jam_say("areas dumped (traces\\areas.txt)");
}

void jam_tick()
{
    static uint32_t n = 0;
    ++n;
    // drain hardware watch hits
    while (g_hw_tail.load() != g_hw_head.load()) {
        const HwHit& h = g_hw_ring[g_hw_tail.load() % kHwRing];
        char line[400];
        int k = std::snprintf(line, sizeof line, "write +0x168 = %02X at img+0x%llX <-", h.value,
                              static_cast<unsigned long long>(h.rip - g_image));
        for (int i = 0; i < 6 && h.frames[i]; ++i)
            k += std::snprintf(line + k, sizeof line - k, " img+0x%llX", static_cast<unsigned long long>(h.frames[i] - g_image));
        jam_say(line);
        g_hw_tail.fetch_add(1);
    }
    if (n % 15) return;
    static const std::string dir = traces_dir();
    if (DeleteFileA((dir + "\\areas.dump").c_str())) dump_areas();
    uintptr_t veh = 0;
    peek(g_image + kPlayerVehicleRva, veh);
    const uintptr_t comp = theft_component(veh);
    if (veh != g_jam_veh || comp != g_jam_comp) {
        char line[160];
        std::snprintf(line, sizeof line, "vehicle 0x%llX theft component 0x%llX", static_cast<unsigned long long>(veh),
                      static_cast<unsigned long long>(comp));
        jam_say(line);
        g_jam_veh = veh;
        g_jam_comp = comp;
        g_jam_have = false;
        if (g_hw_addr.load()) hw_watch(comp ? comp + 0x168 : 0);
    }
    if (!comp) return;
    const bool watch = GetFileAttributesA((dir + "\\jam.watch").c_str()) != INVALID_FILE_ATTRIBUTES;
    if (watch != (g_hw_addr.load() != 0)) hw_watch(watch ? comp + 0x168 : 0);
    if (GetFileAttributesA((dir + "\\jam.force").c_str()) != INVALID_FILE_ATTRIBUTES) {
        uint8_t b = 0;
        if (peek(comp + 0x168, b) && !(b & 0x40)) {
            *reinterpret_cast<volatile uint8_t*>(comp + 0x168) = b | 0x40;
            jam_say("forced bit 0x40 on");
        }
    }
    {
        // which jam condition (fn 0x14301d550): area type 0x4D at the car, or entity bitset bit 15 (0x144e24610)
        static int last = -1;
        uint32_t ecs = 0;
        int c2 = -1;
        if (peek(veh + 0x9C, ecs) && ecs) {
            using Get = uintptr_t(*)(uint32_t);
            const uintptr_t o = reinterpret_cast<Get>(g_image + 0x04E24640)(ecs);
            uint32_t w = 0;
            if (o && peek(o + 0x78C, w)) c2 = (w >> 15) & 1;
        }
        uint8_t b = 0;
        peek(comp + 0x168, b);
        const int now = ((b & 0x40) ? 1 : 0) | ((c2 + 1) << 1);
        if (now != last) {
            char line[128];
            std::snprintf(line, sizeof line, "JAM bit40=%d  entity-bit15=%d", (b & 0x40) ? 1 : 0, c2);
            jam_say(line);
            last = now;
        }
    }
    uint8_t cur[0x60]{};
    SIZE_T got = 0;
    if (!ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<LPCVOID>(comp + 0x130), cur, sizeof cur, &got)) return;
    if (!g_jam_have || std::memcmp(cur, g_jam_last, sizeof cur)) {
        std::string line = "comp+130:";
        char h[4];
        for (int i = 0; i < 0x60; ++i) {
            if (i % 16 == 0) line += " |";
            std::snprintf(h, sizeof h, "%s%02X", (g_jam_have && cur[i] != g_jam_last[i]) ? "*" : " ", cur[i]);
            line += h;
        }
        jam_say(line.c_str());
        std::memcpy(g_jam_last, cur, sizeof cur);
        g_jam_have = true;
    }
}

void VISE_CALL on_tick(void* /*user*/, double /*dt*/)
{
    // File triggers (keys clash on this setup): traces\trace.start / traces\trace.stop, checked twice a second
    static uint32_t poll = 0;
    if (++poll % 30 == 0) {
        static const std::string dir = traces_dir();
        if (DeleteFileA((dir + "\\trace.start").c_str())) start();
        if (DeleteFileA((dir + "\\trace.stop").c_str())) stop();
        // traces\trace.roll there: one trace after another, cut every 4 s, as the event ring only holds 4096 calls
        static ULONGLONG cut = 0;
        static bool rolling = false;
        const bool roll = GetFileAttributesA((dir + "\\trace.roll").c_str()) != INVALID_FILE_ATTRIBUTES;
        if (roll != rolling || (roll && GetTickCount64() - cut > 4000)) {
            stop();
            if (roll) start();
            rolling = roll;
            cut = GetTickCount64();
        }
        {
            WIN32_FIND_DATAA fd;
            HANDLE h = FindFirstFileA((dir + "\\snap.*").c_str(), &fd);
            if (h != INVALID_HANDLE_VALUE) {
                std::string label = fd.cFileName + 5;
                FindClose(h);
                DeleteFileA((dir + "\\" + fd.cFileName).c_str());
                if (label.empty()) label = "x";
                snapshot(label);
            }
        }
        const bool force = GetFileAttributesA((dir + "\\force-unlock.on").c_str()) != INVALID_FILE_ATTRIBUTES;
        if (force != g_force_unlock.exchange(force)) {
            char line[160];
            std::snprintf(line, sizeof line, "rgvi-tracer: force unlock 0x%08X %s (%u answers changed so far)", kForceUnlock,
                          force ? "ON" : "off", g_forced.load());
            say(line);
        }
        {
            uint64_t fk = 0;
            if (FILE* f = std::fopen((dir + "\\fake-item.txt").c_str(), "r")) {
                unsigned from = 0, to = 0;
                if (std::fscanf(f, "%x %x", &from, &to) == 2 && from) fk = (static_cast<uint64_t>(from) << 32) | to;
                std::fclose(f);
            }
            if (fk != g_fake_item.exchange(fk)) {
                char line[160];
                if (fk) std::snprintf(line, sizeof line, "rgvi-tracer: fake vehicle item ON: %08X answers as %08X",
                                      static_cast<unsigned>(fk >> 32), static_cast<unsigned>(fk));
                else std::snprintf(line, sizeof line, "rgvi-tracer: fake vehicle item off (%u answers changed)", g_faked.load());
                say(line);
            }
            static uint32_t last_faked = 0;
            if (const uint32_t n = g_faked.load(); n != last_faked) {
                char line[96];
                std::snprintf(line, sizeof line, "rgvi-tracer: vehicle item answered fake (%u so far)", n);
                say(line);
                last_faked = n;
            }
        }
        static uint32_t last_forced = 0;
        if (const uint32_t f = g_forced.load(); f != last_forced) {
            last_forced = f;
            char line[96];
            std::snprintf(line, sizeof line, "rgvi-tracer: unlock 0x%08X answered unlocked (%u)", kForceUnlock, f);
            say(line);
        }
    }
    if (g_watch_toggle.exchange(false)) {
        if (g_watch) {
            g_watch = false;
            say("rgvi-tracer: script watch off");
            if (g_watch_file) { std::fclose(g_watch_file); g_watch_file = nullptr; }
        } else {
            vise_core_status_info_t st{};
            st.size = sizeof st;
            using Status = int(VISE_CALL*)(vise_core_status_info_t*);
            if (HMODULE core = GetModuleHandleA("vise_core.dll"))
                if (auto get = reinterpret_cast<Status>(GetProcAddress(core, "vise_core_get_status"))) get(&st);
            g_image = static_cast<uintptr_t>(st.matched_image_base);
            if (!g_image) { g_watch_toggle = true; return; } // not matched yet: try again next tick
            if (!g_create_tried) install_create_watch();
            if (g_create_file && !g_item_link_tramp) install_item_link_watch(); // after the pin in install_create_watch
            // 0.10.0: only with traces\natives.on there: it writes to disk on every call and took a mod shop to 1 fps
            if (!g_native_file && GetFileAttributesA((traces_dir() + "\\natives.on").c_str()) != INVALID_FILE_ATTRIBUTES)
                install_native_watch();
            {
                constexpr uintptr_t kSetupCreateRva = 0x04A80260; // VEHICLE::_CREATE_VEHICLE_FROM_SETUP_ASYNC handler
                uint8_t b[48]{};
                SIZE_T got = 0;
                ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<LPCVOID>(g_image + kSetupCreateRva), b, sizeof b, &got);
                std::string hex = "rgvi-tracer: _CREATE_VEHICLE_FROM_SETUP_ASYNC handler starts:";
                char h[4];
                for (SIZE_T i = 0; i < got; ++i) { std::snprintf(h, sizeof h, " %02X", b[i]); hex += h; }
                say(hex.c_str());
            }
            g_threads = read_threads();
            g_watch_ticks = 0;
            const std::string path = traces_dir() + "\\scripts.log";
            g_watch_file = std::fopen(path.c_str(), "a");
            char line[160];
            std::snprintf(line, sizeof line, "rgvi-tracer: script watch on, %zu running (image 0x%llX)", g_threads.size(),
                          static_cast<unsigned long long>(g_image));
            say(line);
            for (const auto& [id, hash] : g_threads) watch_line("running", id, hash);
            g_watch = true;
        }
    }
    if (g_image) jam_tick();
    if (!g_watch) return;
    ++g_watch_ticks;
    auto now = read_threads();
    for (const auto& [id, hash] : now) {
        auto it = g_threads.find(id);
        if (it == g_threads.end() || it->second != hash) watch_line("started", id, hash);
    }
    for (const auto& [id, hash] : g_threads)
        if (!now.count(id)) watch_line("ended", id, hash);
    g_threads = std::move(now);
}

void VISE_CALL on_key(void* /*user*/, uint32_t vk, int32_t down, uint32_t mods)
{
    if (!down || (mods & VISE_KEY_MOD_REPEAT) || !(mods & VISE_KEY_MOD_CTRL)) return;
    if (vk == VK_F9) start();
    else if (vk == VK_F10) stop();
    else if (vk == VK_F11) {
        static int k = 0;
        snapshot("key" + std::to_string(++k));
    }
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    vise::Host api(host);
    if (const auto checked = api.check(); checked != VISE_OK) return checked;
    if (const auto filled = vise::fill_info(info, "rgvi-tracer", "0.10.2", "Real Garages VI dev tracer"); filled != VISE_OK)
        return filled;
    g_host = host;
    using Bridge = int(VISE_CALL*)(void*, uint32_t);
    if (HMODULE core = GetModuleHandleA("vise_core.dll")) {
        if (auto get = reinterpret_cast<Bridge>(GetProcAddress(core, "vise_core_get_native_tracer_bridge"))) {
            g_have_tracer = get(&g_tracer, sizeof g_tracer) && g_tracer.version == VISE_NATIVE_TRACER_API_VERSION &&
                            g_tracer.size >= sizeof g_tracer;
        }
    }
    api.log(VISE_LOG_INFO, g_have_tracer ? "rgvi-tracer loaded: Ctrl+F9 start, Ctrl+F10 stop and write (or files traces\\trace.start / trace.stop), script and create watch always on"
                                         : "rgvi-tracer loaded, but VISE's tracer isn't available");
    if (!api.has_keyboard()) { api.log(VISE_LOG_WARN, "rgvi-tracer: no keyboard capability"); return VISE_OK; }
    vise_handle_t tick{};
    api.register_tick(&on_tick, nullptr, &tick);
    vise_handle_t key{};
    return api.register_key(&on_key, nullptr, &key);
}
