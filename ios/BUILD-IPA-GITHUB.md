# Build IPA bằng GitHub Actions — không cần Mac

Olidia không có Mac. GitHub cho dùng macOS runner **miễn phí** cho repo public,
và 2000 phút/tháng cho repo private. Runner đó có Xcode + iOS SDK. Build xong
lấy file `.ipa` từ artifact.

---

## Chuẩn bị — 5 phút

### 1. Tạo repo GitHub

Vào [github.com/new](https://github.com/new), đặt tên ví dụ `pcmxmaxgod`,
để **Private** hoặc Public đều được.

### 2. Copy thư mục ios vào repo

Cấu trúc repo phải đúng như này — workflow tìm `ios/project.yml`:

```
pcmxmaxgod/                     ← repo root
├── .github/
│   └── workflows/
│       └── build-ipa.yml       ← file workflow
└── ios/
    ├── project.yml             ← XcodeGen spec
    ├── build.sh
    ├── App/
    │   ├── PCMxMaxGodApp.swift
    │   ├── ContentView.swift
    │   ├── Compatibility.swift
    │   ├── Info.plist
    │   └── App.entitlements
    ├── BroadcastExtension/
    │   ├── SampleHandler.swift
    │   ├── Info.plist
    │   └── BroadcastExtension.entitlements
    └── Shared/
        └── WireProtocol.swift
```

Làm bằng lệnh:

```powershell
$src = "C:\Users\ASUS\Downloads\FluxOSfix\rebuild\pcmxmaxgod"
$repo = "C:\pcmxmaxgod-repo"

New-Item -ItemType Directory -Force $repo | Out-Null
Copy-Item "$src\ios" "$repo\ios" -Recurse -Force
New-Item -ItemType Directory -Force "$repo\.github\workflows" | Out-Null
Copy-Item "$src\.github\workflows\build-ipa.yml" "$repo\.github\workflows\" -Force

cd $repo
git init
git add .
git commit -m "PCMxMaxGod iOS app"
git branch -M main
git remote add origin https://github.com/<TEN-OLIVIA>/pcmxmaxgod.git
git push -u origin main
```

### 3. Chờ build

Push xong, vào tab **Actions** của repo. Workflow **Build IPA** tự chạy.
Khoảng 5–8 phút.

---

## Lấy file IPA

1. Vào **Actions** → chọn lần chạy mới nhất
2. Kéo xuống phần **Artifacts**
3. Tải **PCMxMaxGod-ipa** — một file `.zip` chứa `PCMxMaxGod.ipa`
4. Giải nén ra được `PCMxMaxGod.ipa`

Nếu build đỏ, tải luôn **xcodebuild-log** — log đầy đủ. Gửi cho tao, tao đọc.

---

## Cài lên iPhone

File `.ipa` này **chưa ký** (unsigned). Cài bằng một trong ba cách:

### AltStore / SideStore (miễn phí, cần PC)

1. Cài AltServer lên PC ([altstore.io](https://altstore.io))
2. Cắm iPhone, cài AltStore lên máy
3. Trên AltStore: **My Apps** → dấu **+** → chọn `PCMxMaxGod.ipa`
4. Nhập Apple ID — AltStore tự ký bằng chứng chỉ cá nhân

**Hạn 7 ngày**, phải refresh. AltStore tự refresh khi cùng WiFi.

### Sideloadly (miễn phí, nhanh nhất)

1. Tải [Sideloadly](https://sideloadly.io)
2. Cắm iPhone, kéo file `.ipa` vào
3. Nhập Apple ID, bấm **Start**

Cũng hạn 7 ngày.

### Apple Developer ($99/năm)

Ký 1 năm, không cần refresh. Dùng Xcode hoặc `fastlane` để ký.

---

## Lưu ý về App Group

App dùng App Group `group.com.pcmxmaxgod.cast` để extension đọc được địa chỉ
PC. Với **Apple ID miễn phí**, entitlement này có thể bị từ chối.

Nếu AltStore báo lỗi entitlement:

1. Mở `ios/App/App.entitlements` và `ios/BroadcastExtension/BroadcastExtension.entitlements`
2. Đổi thành:
   ```xml
   <key>com.apple.security.application-groups</key>
   <array>
       <string>group.<APPLE_ID_TEAM_ID>.com.pcmxmaxgod.cast</string>
   </array>
   ```
   với `<APPLE_ID_TEAM_ID>` là Team ID trong tài khoản Apple ID của olivia.
3. Push lại, build lại.

Không sửa được thì extension sẽ dùng IP mặc định `192.168.1.2` — vẫn chạy
nếu PC đúng IP đó, nhưng không đổi được trong app.

---

## Build local (nếu có Mac)

```bash
cd ios
chmod +x build.sh
./build.sh
```

Ra `ios/build/PCMxMaxGod.ipa`.

---

## Sửa lỗi build hay gặp

| Lỗi | Nguyên nhân | Sửa |
|---|---|---|
| `xcodegen: command not found` | brew chưa có | workflow tự cài, chạy lại |
| `No such module 'ReplayKit'` | sai SDK | kiểm `-sdk iphoneos` |
| `Provisioning profile required` | còn bật signing | kiểm `CODE_SIGNING_ALLOWED=NO` |
| `app bundle missing` | archive fail | tải `xcodebuild-log` |
| `cannot find target BroadcastExtension` | `project.yml` sai | kiểm đường dẫn `sources` |
| Build xanh nhưng ipa rỗng | Payload không copy | kiểm bước Package IPA trong log |

---

## Chi phí

| Repo | Phút macOS/tháng | Đủ cho |
|---|---|---|
| Public | **không giới hạn** | build bao nhiêu cũng được |
| Private | 2 000 | ~300 lần build |

Một lần build mất ~6 phút. Private repo đủ cho khoảng 300 lần.

---

## Sau khi có IPA

Cài lên máy, rồi:

1. Trên PC: chạy `pcmxmaxgod.exe`, bấm **Start engine**
2. Trên iPhone: mở **PCMxMaxGod**, nhập IP LAN của PC (`192.168.1.x`)
3. Bấm nút tròn → chọn **PCMxMaxGod Broadcast** → Start Broadcast
4. Trên PC: bấm **Open mirror**

App iOS này đẩy hình qua TCP cổng 9911 tới `receiver.py` — nhanh hơn AirPlay
và không bị giới hạn H.265 như uxplay.
