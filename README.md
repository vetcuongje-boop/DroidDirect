# DroidDirect Native (iOS)

Launcher **Minecraft: Java Edition** viết **native iOS hoàn toàn (Hướng C)** bằng Objective-C/C (UIKit + SDL3 + Java 25 + MoltenVK 1.4.2), phát triển tiếp từ `HorizonDroid/Native` (commit `029fcad`).

Mục tiêu chính: **chạy Minecraft Java Edition 26.3 thật** trên **iPhone XS Max (Apple A12, 4 GB RAM, iOS 16.3)** với **Dopamine RootHide**, **TrollStore** và **Luros**.

---

## Kiến trúc & tính năng chính

- **Không còn Android guest / LiquidAPK**: nạp thẳng OpenJDK 25 iOS `arm64` (`libjli.dylib` -> `JLI_Launch`) ngay trong tiến trình iOS, xử lý re-entry `apple_main` trong C `main()`.
- **Minecraft 26.3 / SDL3 / Vulkan (MoltenVK 1.4.2)**:
  - Khởi tạo `SDL_SetMainReady()` + `SDL_Init(VIDEO)` trên main thread, chặn bàn phím ảo tự bật trên `SDL_uikitviewcontroller`.
  - Lồng view SDL3 dưới lớp điều khiển cảm ứng (D-pad WASD, Sprint/Sneak toggle, Jump/ATK/USE/INV/Q, thanh hotbar 1–9, ESC/CHAT/KB/F3/F5/TAB/HUD/LOG, kéo xoay camera, giữ để đào, chạm để đặt/tương tác, hỗ trợ bàn phím cứng 1:1 theo HID scancode).
  - Truyền đường dẫn tuyệt đối `-Dorg.lwjgl.{sdl,spvc,shaderc,vulkan,openal,freetype}.libname` và trỏ `SharedLibraryExtractPath` ra thư mục cache ghi được (yêu cầu của `NativeLibrariesBootstrap` trên MC 26.2+).
  - Shim JAR (`DroidDirectShims.jar`) thay thế `java-objc-bridge` và `text2speech` không chữ ký để tránh đụng JNA/AppKit mà không làm hỏng chữ ký JAR gốc của Mojang.
  - Hỗ trợ tùy chọn backend **OpenGL (MobileGlues)** nếu tự bổ sung `libmobileglues.dylib`.
- **An toàn cho XS Max 4 GB & iOS 16.3**:
  - Tự giới hạn `-Xmx` theo `os_proc_available_memory()` (để chừa headroom cho Metal/MoltenVK/Jetsam).
  - Bỏ/tự lọc các cờ gây crash trên iOS 16.3 hoặc JDK 25 (`-XX:+AlwaysPreTouch`, `-XX:+MirrorMappedCodeCache`, `-Djava.security.manager=allow`).
  - Tự đồng bộ `options.txt` (`mipmapLevels:0`, `preferredGraphicsBackend`, `pauseOnLostFocus:false`, `narrator:0`, mặc định nhẹ cho lần đầu).
  - Kiểm tra JIT bằng `csops(CS_DEBUGGED)` (không bao giờ chạy thử vùng nhớ thực thi).
  - Entitlements loại bỏ hoàn toàn các khóa bị PPL chặn trên A12+ (`dynamic-codesigning`, `com.apple.private.cs.debugger`, `com.apple.private.skip-library-validation`).
- **Tài khoản & trình tải chính thức**:
  - Đăng nhập **Microsoft OAuth2** (`WKWebView`, có sẵn nút **Mở Safari** & **Dán URL** dự phòng khi chạy `no-sandbox`), lưu session trong Keychain (có fallback file `0600` nếu Keychain trả `-34018`).
  - Hỗ trợ chế độ **`--demo` chính thức của Mojang** để test khởi chạy game ngay mà không cần nhập tài khoản.
  - Tải `version_manifest_v2.json`, client JAR, thư viện (lọc `-natives-*`, `text2speech`, `java-objc-bridge`, `netty-transport-native-kqueue`), và assets có kiểm tra SHA-1 + hỗ trợ tải tiếp (resume).
- **Giao diện tối lấy cảm hứng Zalith 2**:
  - Tự chuyển đổi **Navigation Rail** (ngang) và **Bottom Bar** (dọc), 2 bảng màu tối (Ngọc lục bảo / Xanh băng).
  - 5 tab: **Chơi** (Preflight đầy đủ, tải/chạy, JIT/RAM), **Bản** (chọn bản Mojang), **Kho** (nhập `.jar`/`.zip` vào `mods`/`resourcepacks`/`shaderpacks`), **Log** (xem log trực tiếp & phiên trước, tự ẩn Session ID/token, nút **Chẩn đoán** & **Test dylib**), **Cài đặt**.

---

## Cách build

### Cách 1: Build tự động trên GitHub Actions (khuyến nghị)

Minecraft 26.3 cần 2 thư viện biên dịch cho iOS `arm64` mà upstream chưa phát hành file rời (`libshaderc.dylib` v2026.4 có `shaderc_compile_options_set_max_id_bound` và `libspirv-cross.dylib`).

1. Mở tab **Actions** trên repo GitHub -> chọn workflow **Build iOS** -> **Run workflow** (`mode: full`).
2. Tải artifact gồm:
   - `DroidDirect-Native-trollstore.tipa` (unsandboxed, tự JIT bằng `PT_TRACE_ME`, dữ liệu ở `/var/mobile/Documents/DroidDirect`).
   - `DroidDirect-Native-sandboxed.tipa` (sandboxed, hiện trong app Tệp/Files ở `Documents/Native`, bật JIT qua `apple-magnifier://`).
   - `droiddirect-natives-ios-arm64.zip` (gói `libshaderc.dylib` + `libspirv-cross.dylib` dùng khi build trên iPhone bằng Luros).

### Cách 2: Build ngay trên iPhone bằng Luros

1. Đảm bảo đã có `droiddirect-natives-ios-arm64.zip` (từ Cách 1, hoặc tự build trên Mac bằng `Scripts/build_missing_natives.sh`) đặt tại `Native/droiddirect-natives-ios-arm64.zip` (hoặc giải nén vào `Native/natives/`).
2. Mở dự án trong Luros (hoặc terminal) và chạy:
   ```bash
   # Bản TrollStore unsandboxed (tự JIT)
   python3 Native/build.py

   # Bản sandboxed (dùng Files.app + TrollStore apple-magnifier JIT)
   python3 Native/build.py --sandboxed

   # Chỉ build shell UI + shims (không tải JRE/dylib)
   python3 Native/build.py --ui-only

   # Build khi chưa có libshaderc/libspirv-cross để test UI/JIT/JRE trước
   python3 Native/build.py --allow-incomplete
   ```
   Script sẽ tự:
   - Tìm `STUDIO_CLANG` / `clang` và `SDKs/iphoneos*` (tự bỏ tiền tố `/rootfs`), biên dịch với `-target arm64-apple-ios16.0 -mcpu=apple-a12 -O2 -fobjc-arc -fblocks`.
   - Tạo `DroidDirectShims.jar` (dùng `javac` nếu có, hoặc bộ sinh classfile thuần Python khi trên Luros).
   - Tải và kiểm tra **SHA-256** các runtime đã ghim trong `Native/runtime_manifest.json` (JRE 25.0.5, SDL3 3.4.16, LWJGL 3.4.3, MoltenVK 1.4.2, OpenAL, FreeType, LWJGL VMA).
   - Kiểm tra header Mach-O toàn bộ binary (`arm64`, platform iOS, `minos <= 16.3`, chặn binary ELF).
   - Ký bằng `ldid -S` và đóng gói `.tipa` (thêm `--format ipa` nếu muốn `.ipa`).

> **Ghi chú**: OpenJDK chỉ chạy được một lần trong mỗi tiến trình iOS. Sau khi thoát game, hãy vuốt đóng hẳn ứng dụng trước khi mở phiên mới. Log phiên trước luôn được giữ tại `logs/latestlog.prev.txt` (xem ở tab **Log -> Phiên trước**).

---

## Kiểm tra trên máy tính / CI

```bash
python3 -m unittest discover -s tests -v
python3 Native/build.py --verify-only
```

## Giấy phép

Mã nguồn DroidDirect Native phát hành theo **GNU GPL-3.0-or-later** (xem `LICENSE`). Các runtime bên thứ ba giữ nguyên giấy phép riêng (xem `NOTICE`).
