// PhoneLock guard: runs in the user's session at logon and unlock (scheduled task).
// If the PIN was offered at this sign-in but the phone is not found within ~20 s, lock the PC again.
// If the sign-in screen showed only the password (LastCheck = 0), the master password was used: leave it.
// Watch = 1 (off by default): keep checking every 30 s and lock as soon as the phone is gone.
// Log: %LOCALAPPDATA%\PhoneLock\guard.log
#include "phonecheck.h"
#pragma comment(lib, "user32.lib")

static bool Locked() {
    HDESK d = OpenInputDesktop(0, FALSE, DESKTOP_SWITCHDESKTOP);
    if (!d) return true;
    bool locked = !SwitchDesktop(d);  // fails while the lock screen owns the input desktop
    CloseDesktop(d);
    return locked;
}

static void Log(ULONGLONG phone, bool in, int err, ULONGLONG ms) {
    wchar_t path[MAX_PATH];
    if (!GetEnvironmentVariableW(L"LOCALAPPDATA", path, MAX_PATH) || wcscat_s(path, L"\\PhoneLock")) return;
    CreateDirectoryW(path, nullptr);
    if (!wcscat_s(path, L"\\guard.log")) LogLine(path, "guard ", phone, in, err, ms);
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, LPWSTR, int) {
    // Started at logon/unlock, the sign-in screen may still own the input desktop for a few seconds.
    for (int i = 0; i < 60 && Locked(); i++) Sleep(1000);
    for (bool first = true;; first = false) {
        ULONGLONG phone = ConfiguredPhone();
        if (!phone) return 0;  // switched off or not installed
        // Re-read every round: after a master-password sign-in the filter sets LastCheck = 0.
        // Pass != 0: signed in with a one-time pass from the phone, so the phone is away on purpose.
        if (ReadDword(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"LastCheck", 1) != 0 && !Locked() &&
            ReadDword(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Pass", 0) == 0) {
            ULONGLONG t0 = GetTickCount64();
            int err;
            bool in = PhoneInRange(phone, &err);
            if (first || !in) Log(phone, in, err, GetTickCount64() - t0);
            if (!in) LockWorkStation();
        }
        if (ReadDword(HKEY_LOCAL_MACHINE, PHONELOCK_KEY, L"Watch", 0) != 1) return 0;
        Sleep(30000);
    }
}
