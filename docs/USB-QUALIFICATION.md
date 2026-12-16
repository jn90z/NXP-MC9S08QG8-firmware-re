# USB qualification — original RP2040 Pico

This procedure tests the programmer only. Disconnect all target wires, including BKGD, before connecting USB. Do not use an original target to qualify the transport.

## Descriptor audit (source review)

| Field | Current source value |
| --- | --- |
| VID/PID | 16D0:0567 (upstream compatibility identity) |
| Class | Vendor specific |
| Bulk OUT | 0x01 |
| Bulk IN | 0x82 |
| EP0 maximum packet | 32 bytes |
| Bulk packet size | SDK CFG_TUD_VENDOR_EPSIZE |
| CDC interface | Disabled |
| Product string | USBDM ARM-SWD for OpenSDAv2.1 (inconsistent with HCS08 implementation) |
| Serial string | Fixed, not unique between devices |
| MS OS string | Index 0xEE; vendor code 0x30 |
| Power attributes | Self-powered, 500 mA declared |

The firmware implements the Microsoft OS 1.0 compatible-ID request (0x30, index 4), advertising WINUSB. Host regression tests pass; actual automatic Windows driver binding remains unverified. Do not infer driver compatibility from VID/PID alone. Preserve the upstream identity and endpoint addresses during baseline testing; review authorization to use the assigned USB identity before distribution. Do not install arbitrary drivers or replace a working driver on a managed computer.

## Install an experimental build

1. Open https://github.com/jn90z/NXP-MC9S08QG8-firmware-re/actions and choose a successful run for the intended commit.
2. Download and unzip the combined artifact. Compare `Get-FileHash .\firmware\usbdm-pi.uf2 -Algorithm SHA256` against SHA256SUMS.txt.
3. With all target wires removed, hold BOOTSEL while plugging in a USB data cable. Release BOOTSEL when RPI-RP2 appears.
4. Copy usbdm-pi.uf2 to the RPI-RP2 drive. The Pico should reboot.
5. Check Windows Device Manager for new devices and hardware IDs. This is not a COM-port device.

PowerShell inventory (read-only):

```powershell
Get-PnpDevice -PresentOnly | Where-Object InstanceId -like '*VID_16D0&PID_0567*' |
    Format-List Status,Class,FriendlyName,InstanceId
```

Launch `powershell.exe -NoProfile -STA -File .\gui\USBDM-Pi.ps1` from the combined package. Click USB driver status first; this requires no vendor DLL. If approved local runtime DLLs are present, click Detect USB probe. Do not open any target utilities. Record Windows version, device status, driver provider/version, and enumeration results. Do not click program, erase, unlock or connect to target. If Windows shows a driver error, ask IT for an approved USBDM driver installation; do not bypass administrative policy.

## Pass criteria

- BOOTSEL installation completes and device re-enumerates consistently.
- Windows reports the expected VID/PID and a usable driver.
- USBDM host utility can list the device and query version/capabilities without a target.
- Repeated disconnect/reconnect does not leave stale responses or crash the host.
- No target is attached throughout this phase.

If a check fails, record the exact status/error and build commit. Return to BOOTSEL to replace experimental firmware. USB enumeration is not proof of BDM timing, voltage compatibility, target security behavior or reliable firmware readback.
