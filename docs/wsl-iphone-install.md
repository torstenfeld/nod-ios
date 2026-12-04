# iPhone-Installation aus WSL2 (usbip) - Report

Status: FIXED (2026-12-04). `ideviceinstaller` and `xtool dev run --usb` both install over usbip.

## Root cause
usbip (usbipd-win) does not deliver zero-length packets (ZLPs). usbmuxd (1.1.1) ends every mux
packet whose total length is a multiple of the bulk max packet size (512) with a ZLP, because
USB bulk transfers are only terminated by a short packet. Full-size data packets are exactly
3*16384 bytes, so the ZLP is needed constantly. Without the ZLP the iPhone sees four+ consecutive
16 KiB transfers as one stream, fills its 65536-byte read buffer and reports
`asyncReadComplete, message was too large (65536 bytes, max = 65535)` (then `unhandled payload type 4`).
Small transfers (ideviceinfo) are unaffected, which is why only bulk transfers (AFC write) failed.
Lowering USB_MTU to 16384 does NOT help (16384 is also a multiple of 512) - tested.
Upstream master has no fix for this.

## Fix
Patched usbmuxd: when a TCP data packet's total length (mux header + tcp header + payload) is a multiple
of 512, it is sent as two packets (size-1 bytes, then 1 byte) so no ZLP is ever required.
Patch: `docs/wsl-usbmuxd-zlp.patch` (against upstream tag 1.1.1, after the enum rename below).
Binary: `/usr/local/sbin/usbmuxd`, used by a systemd drop-in.
Known limit: other packet types (control/version) hitting a 512 multiple are not split (never observed).

## Commands (run as root in WSL; re-apply if /usr/local or the drop-in is lost)
```bash
apt-get install -y git build-essential autoconf automake libtool pkg-config \
  libusb-1.0-0-dev libplist-dev libimobiledevice-dev libudev-dev
mkdir -p /opt/src && cd /opt/src && git clone https://github.com/libimobiledevice/usbmuxd.git && cd usbmuxd
git checkout 1.1.1
# 1.1.1 clashes with libplist 2.x enum names:
sed -i 's/\bplist_format_t\b/mux_plist_format_t/g; s/\bPLIST_FORMAT_XML\b/MUX_PLIST_FORMAT_XML/g; s/\bPLIST_FORMAT_BINARY\b/MUX_PLIST_FORMAT_BINARY/g' src/*.c src/*.h
patch -p1 < /mnt/<drive>/<path>/docs/wsl-usbmuxd-zlp.patch
./autogen.sh --prefix=/usr/local --without-systemd && make -j4
install -m755 src/usbmuxd /usr/local/sbin/usbmuxd
mkdir -p /etc/systemd/system/usbmuxd.service.d
printf '[Service]\nExecStart=\nExecStart=/usr/local/sbin/usbmuxd --user usbmux --foreground\n' \
  > /etc/systemd/system/usbmuxd.service.d/override.conf
systemctl daemon-reload && systemctl restart usbmuxd
```
(`--systemd` is not a valid flag in upstream 1.1.1; use `--foreground`.)
The drop-in and binary persist across WSL restarts; only `usbipd attach --wsl --busid <BUSID> --auto-attach` must be running on Windows.
A `apt upgrade` of the usbmuxd package does not override the drop-in.

## Verification
- `ideviceinstaller -i <project>/xtool/<App>.ipa` -> `Install: Complete` (previously `AFC Write error: 30`).
- As your WSL user: `cd <project> && ~/.local/bin/xtool dev run --usb` (needs a login shell for swift on PATH:
  `bash -l`) -> installs to the device, Unpack/Provision/Sign/Package/
  Connect/Install/Verify all 100%, exit code 0.
- Note: when running xtool via `wsl.exe -- bash -c` without `-l`, you get "Failed to obtain Swift version" (PATH only).
