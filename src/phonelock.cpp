// PhoneLock: credential provider filter.
// Phone in Bluetooth range -> all sign-in tiles as usual.
// Phone missing -> PIN/face/fingerprint tiles hidden, only the Windows password (the "master") remains.
// First sign-in after boot, or a one-time pass from the phone buttons -> PIN allowed without the phone
// (phoneguard.exe checks right after boot sign-in).
// Fail-open: no config, or passwordless mode on (password tile hidden by Windows), -> hide nothing.
#include "phonecheck.h"
#include <credentialprovider.h>
#include <wtsapi32.h>
#include <new>
#pragma comment(lib, "wtsapi32.lib")

// {7a0a3d49-377b-4f70-ac90-1b53a9aa8064}
static const CLSID CLSID_PhoneLock = {0x7a0a3d49, 0x377b, 0x4f70, {0xac, 0x90, 0x1b, 0x53, 0xa9, 0xaa, 0x80, 0x64}};

static bool Same(const GUID& a, const wchar_t* s) {
    GUID g; return SUCCEEDED(CLSIDFromString(s, &g)) && IsEqualGUID(a, g);
}

static bool IsHiddenWhenAway(const GUID& g) {
    static const wchar_t* ids[] = {
        L"{cb82ea12-9f71-446d-89e1-8d0924e1256e}", // PINLogonProvider
        L"{D6886603-9D2F-4EB2-B667-1971041FA96B}", // NGC (Windows Hello PIN)
        L"{8AF662BF-65A0-4D0A-A540-A338A999D36F}", // Face
        L"{BEC09223-B018-416D-A0AC-523971B639F5}", // Fingerprint
        L"{2135f72a-90b5-4ed3-a7f1-8bb705ac276a}", // Picture password
    };
    for (auto id : ids) if (Same(g, id)) return true;
    return false;
}

// One line per check in C:\Windows\Temp\phonelock.log (LogonUI runs as SYSTEM).
static void Log(int cpus, ULONGLONG phone, bool in, int err, ULONGLONG ms) {
    wchar_t path[MAX_PATH];
    if (!GetWindowsDirectoryW(path, MAX_PATH) || wcscat_s(path, L"\\Temp\\phonelock.log")) return;
    LogLine(path, cpus == -2 ? "pass  " : cpus == -1 ? "boot  " : cpus == CPUS_LOGON ? "logon " : "unlock", phone, in, err, ms);
}

// Is any user signed in (session active, locked or disconnected)? Not the case at the first sign-in after
// boot or after signing out. The lock screen can use the logon scenario too, so cpus alone can't tell.
static bool AnyUserSignedIn() {
    WTS_SESSION_INFOW* s; DWORD n;
    if (!WTSEnumerateSessionsW(WTS_CURRENT_SERVER_HANDLE, 0, 1, &s, &n)) return true;  // unknown: stay strict
    bool any = false;
    for (DWORD i = 0; i < n && !any; i++) {
        if (s[i].State != WTSActive && s[i].State != WTSDisconnected) continue;
        LPWSTR user; DWORD bytes;
        if (WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE, s[i].SessionId, WTSUserName, &user, &bytes)) {
            any = user[0] != 0;
            WTSFreeMemory(user);
        }
    }
    WTSFreeMemory(s);
    return any;
}

// Windows preselects the last used sign-in tile; after a master-password sign-in that is the password.
// When the PIN is allowed, make it the preselected tile again (takes effect now or at the next sign-in).
static void PreselectPin() {
    static const wchar_t ngc[] = L"{D6886603-9D2F-4EB2-B667-1971041FA96B}";
    const wchar_t* ui = L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Authentication\\LogonUI";
    wchar_t sid[128]; DWORD n = sizeof sid;
    if (RegGetValueW(HKEY_LOCAL_MACHINE, ui, L"LastLoggedOnUserSID", RRF_RT_REG_SZ, nullptr, sid, &n) != ERROR_SUCCESS) return;
    RegSetKeyValueW(HKEY_LOCAL_MACHINE, ui, L"LastLoggedOnProvider", REG_SZ, ngc, sizeof ngc);
    RegSetKeyValueW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Authentication\\LogonUI\\UserTile",
                    sid, REG_SZ, ngc, sizeof ngc);
}

static LONG g_refs = 0;

class PhoneFilter : public ICredentialProviderFilter {
    LONG ref = 1;
public:
    PhoneFilter() { InterlockedIncrement(&g_refs); }
    virtual ~PhoneFilter() { InterlockedDecrement(&g_refs); }
    IFACEMETHODIMP QueryInterface(REFIID iid, void** pp) override {
        if (iid == IID_IUnknown || iid == IID_ICredentialProviderFilter) { *pp = this; AddRef(); return S_OK; }
        *pp = nullptr; return E_NOINTERFACE;
    }
    IFACEMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&ref); }
    IFACEMETHODIMP_(ULONG) Release() override { LONG r = InterlockedDecrement(&ref); if (!r) delete this; return r; }

    IFACEMETHODIMP Filter(CREDENTIAL_PROVIDER_USAGE_SCENARIO cpus, DWORD, GUID* clsids, BOOL* allow, DWORD count) override {
        if (cpus != CPUS_LOGON && cpus != CPUS_UNLOCK_WORKSTATION) return S_OK;
        ULONGLONG phone = ConfiguredPhone();
        if (!phone) return S_OK;
        // Passwordless mode hides the password tile; hiding PIN too would leave no way in.
        if (ReadDword(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\PasswordLess\\Device",
                      L"DevicePasswordLessBuildVersion", 0) == 2) return S_OK;
        // First sign-in after boot (no user signed in yet): PIN allowed without a check. phoneguard.exe
        // checks right after sign-in and locks if the phone is missing; from then on the normal rule applies.
        bool boot = !AnyUserSignedIn();
        // One-time pass from the phone (set by phonepass.ps1 via ntfy): 1 = granted, 2 = sign-in screen shown
        // with the pass, 3 = signed in with it. 3 means this is the next lock: the pass is used up.
        DWORD pass = ReadDword(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Pass", 0);
        if (pass == 3) { DWORD z = 0; RegSetKeyValueW(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Pass", REG_DWORD, &z, sizeof z); }
        bool passed = pass == 1 || pass == 2;
        if (passed) { DWORD two = 2; RegSetKeyValueW(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Pass", REG_DWORD, &two, sizeof two); }
        ULONGLONG t0 = GetTickCount64();
        int err = 0;
        bool in = boot || passed || PhoneInRange(phone, &err);
        Log(passed ? -2 : boot ? -1 : cpus, phone, in, err, GetTickCount64() - t0);
        // Tells phoneguard.exe whether the PIN was offered (1) or only the password (0) at this sign-in.
        DWORD v = in; RegSetKeyValueW(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"LastCheck", REG_DWORD, &v, sizeof v);
        if (in) { PreselectPin(); return S_OK; }
        for (DWORD i = 0; i < count; i++) if (IsHiddenWhenAway(clsids[i])) allow[i] = FALSE;
        return S_OK;
    }
    IFACEMETHODIMP UpdateRemoteCredential(const CREDENTIAL_PROVIDER_CREDENTIAL_SERIALIZATION*, CREDENTIAL_PROVIDER_CREDENTIAL_SERIALIZATION*) override {
        return E_NOTIMPL;
    }
};

class Factory : public IClassFactory {
public:
    IFACEMETHODIMP QueryInterface(REFIID iid, void** pp) override {
        if (iid == IID_IUnknown || iid == IID_IClassFactory) { *pp = this; return S_OK; }
        *pp = nullptr; return E_NOINTERFACE;
    }
    IFACEMETHODIMP_(ULONG) AddRef() override { return 2; }
    IFACEMETHODIMP_(ULONG) Release() override { return 1; }
    IFACEMETHODIMP CreateInstance(IUnknown* outer, REFIID iid, void** pp) override {
        if (outer) return CLASS_E_NOAGGREGATION;
        auto f = new (std::nothrow) PhoneFilter();
        if (!f) return E_OUTOFMEMORY;
        HRESULT hr = f->QueryInterface(iid, pp);
        f->Release();
        return hr;
    }
    IFACEMETHODIMP LockServer(BOOL lock) override { lock ? InterlockedIncrement(&g_refs) : InterlockedDecrement(&g_refs); return S_OK; }
};
static Factory g_factory;

STDAPI DllGetClassObject(REFCLSID clsid, REFIID iid, void** pp) {
    if (clsid != CLSID_PhoneLock) { *pp = nullptr; return CLASS_E_CLASSNOTAVAILABLE; }
    return g_factory.QueryInterface(iid, pp);
}
STDAPI DllCanUnloadNow() { return g_refs ? S_FALSE : S_OK; }


