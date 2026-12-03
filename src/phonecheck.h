// Shared by the sign-in filter (phonelock.dll) and the after-login guard (phoneguard.exe).
#pragma once
#include <winsock2.h>
#include <ws2bth.h>
#include <bluetoothapis.h>
#include <windows.h>
#include <cstdlib>
#include <cstdio>
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "advapi32.lib")

#define PHONELOCK_KEY L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Authentication\\Credential Provider Filters\\{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}"

static DWORD ReadDword(HKEY root, const wchar_t* key, const wchar_t* name, DWORD def) {
    DWORD v = def, n = sizeof v;
    RegGetValueW(root, key, name, RRF_RT_REG_DWORD, nullptr, &v, &n);
    return v;
}

// 0 = not configured or switched off, else the phone's Bluetooth address
static ULONGLONG ConfiguredPhone() {
    wchar_t buf[64]; DWORD n = sizeof buf;
    if (RegGetValueW(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Phone", RRF_RT_REG_SZ, nullptr, buf, &n) != ERROR_SUCCESS) return 0;
    return _wcstoui64(buf, nullptr, 16);
}

// Connect to the phone's phonebook service (PBAP). Fixed channel 1 and plain SDP did not answer on an iPhone.
// Right after boot the Bluetooth stack may not be ready yet (socket fails or the connect errors out at once
// instead of timing out). Keep trying for up to ~20 s; a real absence ends after 2 timeouts (~10 s).
static bool PhoneInRange(ULONGLONG addr, int* lastErr) {
    WSADATA w; if (WSAStartup(MAKEWORD(2, 2), &w)) return false;
    bool in = false;
    *lastErr = 0;
    ULONGLONG start = GetTickCount64();
    int timeouts = 0;
    while (!in && timeouts < 2 && GetTickCount64() - start < 20000) {
        SOCKET s = socket(AF_BTH, SOCK_STREAM, BTHPROTO_RFCOMM);
        if (s == INVALID_SOCKET) { *lastErr = WSAGetLastError(); Sleep(500); continue; }
        SOCKADDR_BTH sa{}; sa.addressFamily = AF_BTH; sa.btAddr = addr; sa.serviceClassId = PhonebookAccessPseServiceClass_UUID;
        int r = connect(s, (sockaddr*)&sa, sizeof sa);
        *lastErr = r == 0 ? 0 : WSAGetLastError();
        closesocket(s);
        // These errors only come back after the phone answered the page (an iPhone answers ENOBUFS
        // to every service after a PC reboot); a phone that is away only ever times out.
        in = r == 0 || *lastErr == WSAECONNREFUSED || *lastErr == WSAENOBUFS || *lastErr == WSAECONNRESET ||
             *lastErr == WSAECONNABORTED || *lastErr == WSAESHUTDOWN;
        if (*lastErr == WSAETIMEDOUT) timeouts++;
        else if (!in) Sleep(500);
    }
    WSACleanup();
    return in;
}

// Appends one line to `path`. Restarts the file past 64 KB.
static void LogLine(const wchar_t* path, const char* what, ULONGLONG phone, bool in, int err, ULONGLONG ms) {
    WIN32_FILE_ATTRIBUTE_DATA a{};
    bool big = GetFileAttributesExW(path, GetFileExInfoStandard, &a) && a.nFileSizeLow > 65536;
    HANDLE h = CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ, nullptr, big ? CREATE_ALWAYS : OPEN_ALWAYS, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    SYSTEMTIME t; GetLocalTime(&t);
    char line[160];
    int n = sprintf_s(line, "%04d-%02d-%02d %02d:%02d:%02d %s phone=%012llx %s err=%d %llums\r\n", t.wYear, t.wMonth, t.wDay,
                      t.wHour, t.wMinute, t.wSecond, what, phone, in ? "IN " : "OUT", err, ms);
    DWORD w; if (n > 0) WriteFile(h, line, n, &w, nullptr);
    CloseHandle(h);
}
