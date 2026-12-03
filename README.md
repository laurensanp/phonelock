# PhoneLock

**Your Windows PIN only works while your phone is near.**

PhoneLock ties the Windows sign-in to your phone over Bluetooth. With the phone nearby, you sign in with your PIN as usual. Without it, Windows only offers your account **password**, which works as the master key.

- **Lock screen:** PIN, face and fingerprint are hidden while your phone is out of Bluetooth range. The password always stays.
- **After a restart** the PIN works right away. Right after you sign in, PhoneLock looks for the phone and locks the PC again if it is not found within about 20 seconds.
- **Phone buttons:** one tap on your phone allows a single sign-in with the PIN while you are away (say, a sibling who knows the PIN may play). A second button locks the PC from anywhere.
- **Watch (optional, off by default):** locks the PC as soon as the phone has been gone for about 30 seconds, not only after sign-in.
- Only your phone counts, identified by its Bluetooth address. It does not need to show as "connected"; it just has to be paired and have Bluetooth on.

## Requirements

- Windows 10 or 11 with Bluetooth
- Your phone paired with the PC (Settings > Bluetooth & devices > Add device)
- An administrator account, and **you must know its password**: without the phone it is the only way in
- Nothing else to install

## Install

Paste this into PowerShell:

```powershell
irm https://raw.githubusercontent.com/laurensanp/phonelock/main/install.ps1 | iex
```

It asks for admin rights, lets you pick your phone from the paired devices, installs to `%ProgramFiles%\PhoneLock` and prints your two phone links. If Windows is set to "only allow Windows Hello sign-in" (which hides the password), it offers to turn that off.

Run the same line again for a menu: **Update** (keeps your settings and links), **Settings** (opens `settings.json`, then shows the links again), **Uninstall**.

## Phone buttons

The installer prints two secret links. Opening one is all it takes:

| Link | Does |
|---|---|
| Allow one sign-in | The lock screen reloads and offers the PIN once. Used up at the next lock; unused, it expires after 30 minutes. |
| Lock the PC | Locks the PC right away and ends an active pass. |

To make a button on an iPhone: **Shortcuts** app > **+** > action **Get Contents of URL** > paste the link > name it > Share > **Add to Home Screen**. On Android, any home-screen bookmark or an app like HTTP Shortcuts works.

The links go through [ntfy.sh](https://ntfy.sh), a free push service, on a random topic only your PC listens to. **Keep them secret:** whoever has the first link can switch off the phone check once (they still need the PIN). Run **Settings** to see them again.

## Settings

Run the install command and choose **Settings**. Changes apply when you close Notepad.

| Setting | Meaning |
|---|---|
| `Phone` | Bluetooth address of your phone, 12 hex digits. |
| `Enabled` | `false`: PhoneLock is off and the PIN works without the phone. |
| `Watch` | `true`: lock as soon as the phone is gone (checked every 30 s). Applies from the next unlock. |

The desktop shortcuts **PhoneLock on-off** and **PhoneLock watch on-off** switch the same two settings with one click.

## Good to know

- **Bluetooth off in the iPhone Control Center does not count as gone.** It only disconnects; the radio stays on and the PC still finds the phone. Switch it off in Settings, or walk away.
- Without the phone the lock screen takes up to ~10 seconds before it shows the password.
- **It is a convenience lock, not a vault.** Someone who knows your PIN has ~20 seconds after a restart before the PC locks again. Bluetooth addresses can be faked with the right gear. An admin can uninstall it.
- Logs: `C:\Windows\Temp\phonelock.log` (sign-in screen, phone buttons) and `%LOCALAPPDATA%\PhoneLock\guard.log` (checks after sign-in).

### If you are ever locked out

The password tile is never hidden, so first try your account password. If the sign-in screen shows nothing usable: hold **Shift** and choose **Restart** from the power menu, then Troubleshoot > Advanced options > Command Prompt, and run:

```
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\Credential Provider Filters\{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}" /f
```

If it reports the key isn't there, the recovery prompt is looking at its own registry: load yours with `reg load HKLM\OS C:\Windows\System32\config\SOFTWARE`, delete `HKLM\OS\Microsoft\Windows\CurrentVersion\Authentication\Credential Provider Filters\{7a0a3d49-377b-4f70-ac90-1b53a9aa8064}`, then `reg unload HKLM\OS` (the drive letter may differ there).

## How it works

- `phonelock.dll` is a Windows [credential provider filter](https://learn.microsoft.com/windows/win32/api/credentialprovider/nn-credentialprovider-icredentialproviderfilter). Each time the sign-in screen appears, it asks the phone for its phonebook service (PBAP) over Bluetooth: an answer or a refusal means the phone is near, silence until timeout means it is gone.
- `phoneguard.exe` runs after each sign-in and unlock (scheduled task, as you) and locks the PC if the phone isn't found.
- `phonepass.ps1` runs as SYSTEM and listens on your ntfy.sh topic for the two phone buttons.

## Build from source

Needs Visual Studio with the C++ workload. `build.cmd` puts the binaries in `out\`; `Setup.ps1` (run as admin) installs from there. `out\selftest.exe` loads the filter and prints which sign-in tiles it would hide right now.

## License

MIT
