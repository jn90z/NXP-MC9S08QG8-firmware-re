# HCS08 Firmware Utility

Version 0.2.0 — experimental, hardware validation pending.

Generic Windows PowerShell 5.1 WinForms frontend for authorized HCS08 firmware preservation and replacement programming using installed USBDM 4.12 utilities. Currently restricted to MC9S08QG8 (8 KiB, E000–FFFF).

## Setup

Install USBDM and its USB driver from https://usbdm.sourceforge.io/ (driver installation may require administrator permission). Connect one compatible HCS08 probe. Run:

```powershell
powershell.exe -NoProfile -STA -File .\HCS08-Gui.ps1
```

Browse to the installed Memory Dump and Flash Programmer executables if detection fails. Verify the actual probe pinout and target VDD against the datasheet; power the target externally and disable probe-supplied power. Never connect a 5 V supply to the MCU. Debug attachment may interrupt execution.

## Preserve an original target

1. Verify authorization, wiring, voltage and probe power setting.
2. Use **Open read utility** only. In the native USBDM Memory Dump application select HCS08 and read E000–FFFF inclusive. Save locally as a raw 8192-byte BIN or full Motorola S-record.
3. Stop if secured or communication fails. Never erase, unsecure, program or trim an original device.
4. Repeat the read independently. Use Validate / hash and Compare two reads to check completeness and matching normalized bytes. Matching files do not alone establish successful hardware readout.

## Replacement targets only

Disconnect the original physically. Connect an authorized replacement MCU. Select a complete BIN or S-record image; sparse images and non-unsecured security bytes are rejected in this version. Select the replacement confirmation and Program replacement. This requests mass erase followed by program and verify using the image security settings. No automatic clock trim requested. Confirm independent readback and application behavior before production. Calibration requirements must be reviewed for each replacement MCU. Verify replacement uses the vendor verify command and no requested erase. Do not use either flash programmer action with an original device.

## Privacy

No firmware, customer data, hardware photos, local machine paths or logs belong in this repository. The allowlist .gitignore is deliberately restrictive. Local working files and optional logs are under the current user's LocalApplicationData/HCS08-Gui directory; exported images should be stored in a private folder outside the checkout. Do not force-add local files. Temporary converted S-records are deleted after the operation; this is not secure deletion.

## Validation and limitations

```powershell
powershell.exe -NoProfile -File .\HCS08-Gui.ps1 -SelfTest
```

The synthetic self-test checks BIN-to-S19 normalization without hardware. Windows execution and real probe operation have not yet been validated. Readout is an assisted native-tool workflow, not automated BDM extraction. Native tool settings must be checked by the operator. Flash operations wait for the native process exit code; no success is claimed on nonzero exit. The form is disabled during operations. Only one probe should be attached. No automatic security bypass. Do not use in production until a sacrificial target passes a full read/program/verify round trip.

## References

- [NXP MC9S08QG8 datasheet](https://www.nxp.com/docs/en/data-sheet/MC9S08QG8.pdf)
- [USBDM flash programmer CLI](https://usbdm.sourceforge.io/USBDM_V4.12/USBDM_FlashProgrammers/html/index.html)
- [USBDM downloads](https://sourceforge.net/projects/usbdm/files/)

## Hardware

| Item | Link | Notes |
| --- | --- | --- |
| USBDM JS16 HCS08 probe | [eBay option 1](https://www.ebay.com/itm/227275223531), [option 2](https://www.ebay.com/itm/173869657516) | Budget candidate; verify clone firmware, cable pinout and external target voltage support. |
| Four-pin 1.27 mm pogo clip | [Vimdrones](https://shop.vimdrones.com/products/vimdrones-programming-clip) | Only if target pad pitch matches. |
| Six-pin 2.54 mm pogo clip | [Adafruit 5433](https://www.adafruit.com/product/5433) | Use only if pitch and unused contact clearance match. |
| Adjustable pitch fixture options | [Marketplace fixture](https://www.walmart.com/ip/15132066391) | Select actual measured pitch and number of contacts. |
| Commercial alternative | [PEmicro Multilink Universal](https://www.pemicro.com/products/product_viewDetails.cfm?product_id=15320180) | Separate vendor software/backend; not supported by this USBDM GUI. |
| USBDM software and drivers | [Downloads](https://sourceforge.net/projects/usbdm/files/) | Install matching Windows architecture; USB driver setup may require admin. |

The standard HCS08 six-pin connector generally uses pin 1 BKGD, pin 2 GND, pin 4 RESET, pin 6 target VDD. Confirm against the exact probe documentation. No assumptions about a particular target pad order. Measure external target VDD and disable physical probe power jumpers before connecting. USB UART, UPDI and ordinary SWD probes are not interchangeable with HCS08 BDM.

## Native diagnostics (v0.2.0 experimental)

Select the installed USBDM 4.12 native library using Browse. Match the DLL architecture to Windows PowerShell (32-bit or 64-bit). Keep its installed dependencies available. Detect USB probe enumerates devices without opening the target. Native read (test) requires exactly one probe, external power confirmation and an explicit warning acknowledgement. It attempts a normal attach and reads 128-byte chunks from E000–FFFF. It stops at the first error, rejects uniform images and non-unsecured security bytes, and saves a candidate BIN only after the full read succeeds. Repeat and compare with a separately obtained vendor-tool dump. There is no automatic reset, security bypass, erase or target-memory write in the native adapter. Some targets require a special-mode reset to attach; this version intentionally stops rather than attempting recovery. Probe enumeration does not identify the MCU. The security byte check is not an independent hardware security-status test.

Native read, DLL loading and hardware operations are not yet validated on Windows or physical hardware. Test on a sacrificial target first. Continue using the established vendor Memory Dump workflow for irreplaceable original targets until qualification. Replacement programming remains a separate experimental vendor CLI workflow.

API references: [USBDM API header](https://usbdm.sourceforge.io/USBDM_V4.12/USBDM_JS16/html/_u_s_b_d_m___a_p_i_8h_source.html), [USBDM API example](https://usbdm.sourceforge.io/USBDM_V4.12/USBDM_JS16/html/usbdm_programming.html).
