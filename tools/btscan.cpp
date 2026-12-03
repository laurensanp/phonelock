// Lists the Bluetooth devices paired with this PC, one per line: "<address> <name>". Used by Setup.ps1.
#include <winsock2.h>
#include <windows.h>
#include <bluetoothapis.h>
#include <cstdio>
#include <fcntl.h>
#include <io.h>
#pragma comment(lib, "bthprops.lib")

int main() {
    _setmode(_fileno(stdout), _O_U8TEXT);  // device names can be any Unicode
    BLUETOOTH_DEVICE_SEARCH_PARAMS p{sizeof p, TRUE, TRUE, FALSE, FALSE, FALSE, 0, nullptr};  // paired + remembered, no scan
    BLUETOOTH_DEVICE_INFO d{sizeof d};
    HBLUETOOTH_DEVICE_FIND f = BluetoothFindFirstDevice(&p, &d);
    if (!f) return 0;
    do {
        wprintf(L"%012llx %s\n", d.Address.ullLong, d.szName);
        d.dwSize = sizeof d;
    } while (BluetoothFindNextDevice(f, &d));
    BluetoothFindDeviceClose(f);
}
