# DroidDirect Native v2.0.0

Launcher **Minecraft: Java Edition 26.3+** **thuần native iOS** (100% Objective-C/C, UIKit, không dùng LiquidAPK / giả lập Android), lấy cảm hứng giao diện **Zalith Launcher 2** (Material 3 Dark), phát triển tiếp từ `HorizonDroid/Native` (commit `029fcad` của `vetcuongje-boop/horizon-pocket-edition-ios`).

Tối ưu riêng cho **iPhone XS Max (Apple A12, 4 GB RAM, iOS 16.3)** cùng **TrollStore**, **Dopamine RootHide**, và **Luros** (`1103945342/Luros`).

---

## Tính năng nổi bật

- **Chạy Minecraft Java thật (26.3+) trên OpenJDK 25 + JIT + SDL3**:
  - Tự dò & bật JIT an toàn qua `csops(CS_DEBUGGED)`, tự kích `PT_TRACE_ME` (bản `--trollstore` `no-sandbox`) hoặc mở nhanh `apple-magnifier://enable-jit?bundle-id=...`.
  - Hỗ trợ đầy đủ cả **Tài khoản Microsoft** (`WKWebView` OAuth + dán URL fallback, lưu Keychain) lẫn **Chế độ Demo Mojang** (`--demo`).
- **2 Backend đồ họa (Dual-Renderer) — Tương thích & FPS cao**:
  - **Vulkan / MoltenVK 1.4.2** (+ `libshaderc.dylib` v2026.4 + `libspirv-cross.dylib`): nhanh, nhẹ, tiết kiệm RAM nhất cho vanilla MC 26.3+.
  - **OpenGL / MobileGlues 2.0.1 + ANGLE Metal** (`libEGL.framework` & `libGLESv2.framework`, `minos 16.0`): bật được cho **Sodium & Iris Shaders** trên MC 26.3+. Tự ghi `MG_DIR_PATH/config.json` (tắt `enableExtDirectStateAccess` để tránh mất tay/FBO trên ANGLE ES 3.0), tự xóa `glsl_cache` khi đổi `libmobileglues.dylib`, và tự kẹp `-Xmx` thấp hơn để chừa ~1.3 GB off-heap cho ANGLE.
- **4 Preset hiệu năng FPS 1 chạm**: `Siêu mượt (XS Max)`, `Cân bằng`, `Đẹp`, `Shader (MobileGlues)`.
- **Đa hồ sơ (Instances / Profiles)**: tạo, nhân bản, xóa hồ sơ độc lập (`mods/`, `saves/`, `config/`, `options.txt`, `resourcepacks/`, `shaderpacks/` riêng), **dùng chung** `libraries/` và `assets/` để tiết kiệm bộ nhớ.
- **Tải game siêu tốc**: 8 luồng song song cho libraries, 16 luồng cho assets (`HTTPMaximumConnectionsPerHost = 16`), hiển thị tốc độ `MB/s`, kiểm tra SHA-1 & kích thước từng tệp.
- **Cài Fabric Loader 1 chạm + Trình duyệt Modrinth API v2**:
  - Tải danh sách Fabric Loader theo phiên bản MC, tự cài profile JSON + toàn bộ thư viện Maven.
  - Tìm và cài **Mod**, **Shader**, **Resource Pack** thẳng từ Modrinth (tự tải dependency `required` cấp 1), kèm **Gói tối ưu FPS gợi ý** (Fabric API, Sodium, Lithium, FerriteCore, Entity Culling, ImmediatelyFast, Iris Shaders, Mod Menu).
- **Kho nội dung thông minh**:
  - Bật/tắt mod bằng công tắc (`.jar` ↔ `.jar.disabled`) không cần xóa.
  - Xem dung lượng thế giới (`saves/`), nhập `.jar`/`.zip` từ app Tệp/Safari/Filza (hỗ trợ cả `Open In / Share` qua `CFBundleDocumentTypes`), và chia sẻ nhanh resource/shader pack.
- **Điều khiển cảm ứng tùy chỉnh & Tay cầm**:
  - Chỉnh vị trí (kéo thả), kích thước, độ mờ cụm D-Pad / Nút phải / Hotbar ngay trong **Menu nhanh** khi vào game.
  - 3 bố cục: `Đầy đủ`, `Tối giản`, `Tay cầm`.
  - Hỗ trợ rung phản hồi (`UIImpactFeedbackGenerator`), bàn phím ảo/phần cứng (HID scancode), và tay cầm **MFi / Xbox / PlayStation** qua `GameController.framework`.
  - Chống co khung portrait khi SDL3 mở cửa sổ riêng trên iOS 16+.
- **Giao diện Zalith 2 với 7 bảng màu Material 3 Dark** (đổi ngay lập tức không cần thoát app): Ngọc lục bảo, Xanh băng, San hô lửa, Hoa anh đào, Chàm thiên hà, Hổ phách, Than chì.
- **Chẩn đoán & Chống văng app**:
  - Tự phân tích `latestlog.prev.txt` tìm nguyên nhân crash (`OutOfMemoryError`, `Jetsam`, `BackendCreationException`, `VK_ERROR_`, `No context is current`, `libshaderc` cũ...) và hiển thị nút **Sửa nhanh 1 chạm**.
  - Tự dọn cache khi nhận cảnh báo RAM (`UIApplicationDidReceiveMemoryWarningNotification`), xoay vòng & cắt đuôi log cũ `> 2 MB`.
  - `Test dylib` không phá hủy slot `JLI_Launch` (kiểm tra `dlopen`/`dlsym` trước khi vào game).

---

## Kiến trúc & Luros vs Rust / Horizon PE

- **Tại sao giữ Objective-C/C (không viết lại bằng Rust)?**
  - **Luros** (`1103945342/Luros`) là IDE on-device cho iOS 16+ jailbroken (RootHide/rootless), chỉ hỗ trợ `c`, `objc`, `swift` qua Apple CLT + iPhoneOS SDK (`luros-project.json` `schemaVersion: 1`), **không** đi kèm `rustc`/`cargo`. Giữ 100% Obj-C/C giúp bạn build trực tiếp trên iPhone bằng Luros không cần Mac.
- **Khác biệt với `vetcuongje-boop/horizon-pocket-edition-ios` (Horizon PE)?**
  - **Horizon PE** (`dev.horizon.pocketedition`) là bản **viết lại** Minecraft 26.3 bằng **Rust + WGSL + Metal** (không có JVM — không chạy được mod Java/Fabric chuẩn).
  - **DroidDirect Native** chạy **Minecraft Java Edition thật** trên **OpenJDK 25** (chơi được mod Fabric, shader Iris, server Java gốc).
  - Hai app hoạt động song song; có thể chia sẻ `.zip` resource pack giữa hai app qua tab **Kho**.

---

## Cài đặt & Build

### Cách 1: Tải `.tipa` build sẵn từ GitHub Actions (khuyên dùng)
1. Mở tab **Actions** → chọn workflow **Build iOS** → tải artifact `droiddirect-native-ios-full`:
   - `DroidDirect-Native-trollstore.tipa`: bản TrollStore unsandboxed (khuyên dùng, hỗ trợ tự JIT `PT_TRACE_ME`, lưu dữ liệu ở `/var/mobile/Documents/DroidDirect`).
   - `DroidDirect-Native-sandboxed.tipa`: bản sandboxed (dữ liệu hiện trong app **Tệp**, bật JIT qua nút TrollStore `apple-magnifier`).
   - `droiddirect-natives-ios-arm64.zip`: gói 3 dylib build sẵn (`libshaderc.dylib`, `libspirv-cross.dylib`, `libmobileglues.dylib`) dành cho máy tự build bằng Luros.
2. Cài `.tipa` bằng **TrollStore**.

### Cách 2: Build trên macOS
```bash
brew install cmake ninja ldid
Scripts/build_missing_natives.sh Native/natives
python3 build.py --trollstore --format tipa
```

### Cách 3: Build trực tiếp trên iPhone bằng Luros
1. Clone repo vào `~/Documents/com.fluoxetine.luros/Projects/DroidDirect`.
2. Tải `droiddirect-natives-ios-arm64.zip` từ GitHub Actions và đặt vào `Native/`.
3. Tạo `luros-project.json` khớp SDK/Toolchain trên máy (tuỳ chọn):
   ```bash
   python3 Scripts/setup_luros.py
   ```
4. Mở terminal trong Luros và chạy:
   ```bash
   python3 build.py --trollstore --format tipa
   ```

---

## Cấu trúc thư mục

```text
Native/
  include/dd_common.h        # Header chung, prefs, palette, API các module
  src/
    main.m                   # Entry point (export _main cho JLI re-entry, self-JIT child)
    dd_jit.m                 # csops(CS_DEBUGGED), PT_TRACE_ME, RAM/os_proc_available_memory
    dd_paths.m               # realpath(), data/instance dirs, dò JRE 25 & Frameworks
    dd_profiles.m            # Quản lý đa hồ sơ (profiles.json, shared assets/libs)
    dd_hooks.m               # Redirect stdout/stderr, redact token, crash analyzer, SHA-1
    dd_sdl.m                 # Cầu nối dlopen/dlsym sang libSDL3.dylib
    dd_auth.m                # Microsoft OAuth (WKWebView) + Keychain + Demo
    dd_downloader.m          # Tải song song 8/16 luồng + SHA-1 + whitelist domain HTTPS
    dd_modrinth.m            # Fabric Loader installer + Modrinth API v2 browser/installer
    dd_jvm.m                 # Preflight, dual-renderer Vulkan/MobileGlues, JLI_Launch
    dd_game_vc.m             # Host SDL3, HUD kéo thả, menu nhanh, haptics, GCController
    dd_ui.m                  # Giao diện Zalith 2 (7 theme, 5 tab) + DDAppDelegate
  shims/                     # Java 8 no-op shims (ca.weblite.objc, com.mojang.text2speech)
  resources/AppIcon.png      # Biểu tượng ứng dụng nguồn (tự resize bằng sips trên macOS)
  runtime_manifest.json      # Danh sách JRE 25, SDL3, LWJGL 3.4.3, MoltenVK, ANGLE (SHA-256)
  make_shims.py              # Tạo DroidDirectShims.jar (javac hoặc pure-Python)
  build.py                   # Script biên dịch, verify Mach-O, ký ldid/codesign, đóng .tipa
Scripts/
  build_missing_natives.sh   # Build libshaderc, libspirv-cross, libmobileglues (iOS arm64)
  setup_luros.py             # Sinh luros-project.json đúng Toolchain/SDK của Luros
tests/test_build.py          # Unit test (manifest, entitlements, shims, Mach-O, Obj-C hygiene)
```

---

## Giấy phép

Phát hành theo giấy phép **GNU GPL-3.0-or-later** (xem [LICENSE](LICENSE)). Các thư viện bên thứ ba giữ nguyên giấy phép gốc (xem [NOTICE](NOTICE)). Minecraft là thương hiệu của Mojang AB; dự án không liên kết với Mojang AB hay Microsoft.
