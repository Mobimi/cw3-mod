# CW3Client (Cartoon Wars 3 v201 — arm64 iOS Tweak)

Client-side QoL, Combat Mod, và Debug/Crash Logger cho `com.gamevil.cartoonwars3.ios.apple.global.normal` (`CW3.ipa`, v201).

## Tính năng
- **Engine & Combat**: Game Speed (`1x–5x`), Skip Animation, Damage Multiplier (`1x–100x`), Ally HP Multiplier, Tower/Ally God Mode, Move Speed Multiplier, No Cooldown (Skill & Gunner), Gunner Overdrive, Free Mana Spawn.
- **QoL & An Toàn Kho**: Unit/Skill Lock (lưu bền trong JSON), Multi-Sell hàng đợi có lọc né đồ khóa, Nhận Mail & Daily Quest 1 chạm, Quick Enhance, Team Presets.
- **Debug & Crash Reporting**:
  - Tự tạo thư mục `Documents/logs/` trên máy iOS.
  - Ghi log theo phiên: `logs/cw3client_YYYYMMDD_HHMMSS.log` (tự dọn giữ 10 file gần nhất).
  - Bắt `NSException` + POSIX signals (`SIGSEGV`/`SIGBUS`/`SIGABRT`/`SIGILL`) kèm backtrace ra `logs/crash_YYYYMMDD_HHMMSS.log`.
  - Tab **Debug** ngay trong menu nổi: xem `GameState*`, `Scene ID`, số lượng Entity (`Ally`/`Enemy`), trạng thái từng hook (`OK`/`FAIL`), nút **Copy Report** và **Save logs/** (`logs/report_*.txt`).

## Build (Theos)
```bash
export THEOS=/path/to/theos
make package          # Tạo .deb (Jailbreak)
# Hoặc lấy .dylib tại .theos/obj/CW3Client.dylib để inject vào CW3.ipa (Sideloadly / Cyan / Azule)
# (Build FINALPACKAGE=1 / release: .theos/obj/CW3Client.dylib — khớp với đường dẫn CI dùng trong build.yml)
```
