// Self-check: loads phonelock.dll like LogonUI does and prints which tiles the filter would hide right now.
#include <windows.h>
#include <credentialprovider.h>
#include <cstdio>
#pragma comment(lib, "ole32.lib")

int main(int argc, char** argv) {
    HMODULE m = LoadLibraryA(argc > 1 ? argv[1] : "phonelock.dll");
    if (!m) { printf("LoadLibrary failed %lu\n", GetLastError()); return 1; }
    auto get = (HRESULT(WINAPI*)(REFCLSID, REFIID, void**))GetProcAddress(m, "DllGetClassObject");
    CLSID me; CLSIDFromString(L"{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}", &me);
    IClassFactory* cf = nullptr; ICredentialProviderFilter* f = nullptr;
    if (FAILED(get(me, IID_IClassFactory, (void**)&cf)) || FAILED(cf->CreateInstance(nullptr, IID_ICredentialProviderFilter, (void**)&f))) {
        printf("COM create failed\n"); return 1;
    }
    const wchar_t* names[] = {L"PasswordProvider", L"NGC (Hello PIN)", L"PINLogonProvider", L"Face", L"Fingerprint"};
    const wchar_t* ids[] = {L"{60b78e88-ead8-445c-9cfd-0b87f74ea6cd}", L"{D6886603-9D2F-4EB2-B667-1971041FA96B}",
                            L"{cb82ea12-9f71-446d-89e1-8d0924e1256e}", L"{8AF662BF-65A0-4D0A-A540-A338A999D36F}",
                            L"{BEC09223-B018-416D-A0AC-523971B639F5}"};
    GUID g[5]; BOOL allow[5];
    for (int i = 0; i < 5; i++) { CLSIDFromString(ids[i], &g[i]); allow[i] = TRUE; }
    f->Filter(CPUS_UNLOCK_WORKSTATION, 0, g, allow, 5);
    for (int i = 0; i < 5; i++) wprintf(L"%-18s %s\n", names[i], allow[i] ? L"shown" : L"HIDDEN");
    if (!allow[0]) { printf("FAIL: password tile hidden\n"); return 1; }
    return 0;
}
