# Đặt ảnh đại diện cho app

## Cách nhanh nhất — thay một file

Olidia có ảnh muốn dùng (ảnh Roblox screenshot đó). Làm đúng ba bước:

**Bước 1** — copy ảnh vào đây, đổi tên thành `icon_1024.png`:

```
ios\App\Assets.xcassets\AppIcon.appiconset\icon_1024.png
```

Yêu cầu của Apple: **1024×1024 pixel, PNG, không trong suốt, không có góc bo**. Ảnh screenshot 1366×705 thì phải crop vuông trước.

**Bước 2** — nhờ tao resize, hoặc tự làm bằng PowerShell:

```powershell
Add-Type -AssemblyName System.Drawing
$src = "đường-dẫn-ảnh-của-olivia.png"
$dst = "ios\App\Assets.xcassets\AppIcon.appiconset"

$img = [System.Drawing.Image]::FromFile($src)

# crop vuông ở giữa
$side = [Math]::Min($img.Width, $img.Height)
$x = [int](($img.Width - $side) / 2)
$y = [int](($img.Height - $side) / 2)

$sizes = @(20,29,40,58,60,76,80,87,120,152,167,180,1024)
foreach ($sz in $sizes) {
    $bmp = New-Object System.Drawing.Bitmap($sz, $sz)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.DrawImage($img, (New-Object System.Drawing.Rectangle(0,0,$sz,$sz)),
                 (New-Object System.Drawing.Rectangle($x,$y,$side,$side)),
                 [System.Drawing.GraphicsUnit]::Pixel)
    $bmp.Save("$dst\icon_$sz.png", [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
$img.Dispose()
```

**Bước 3** — push lên GitHub, build lại. Icon tự vào app.

## Vì sao tao không tự làm được

Ảnh olivia gửi hiện trong khung chat nhưng **không được lưu ra file** trên đĩa. Tao đã tìm khắp:

```
C:\Users\ASUS\.dsh\attachments\   → không có
toàn ổ C:                          → không có
```

Nên tao không có byte nào của ảnh để copy. Olidia cần đưa file thật — kéo vào đây, hoặc nói đường dẫn trên máy.

## Icon hiện tại là placeholder

Tao đã tạo 13 file PNG với chữ **M** trên nền tối, màu xanh accent. Đó là chỗ giữ chỗ — app vẫn cài được, chỉ là icon chưa phải ảnh olivia muốn.

```
ios\App\Assets.xcassets\AppIcon.appiconset\
  icon_20.png    icon_29.png    icon_40.png
  icon_58.png    icon_60.png    icon_76.png
  icon_80.png    icon_87.png    icon_120.png
  icon_152.png   icon_167.png   icon_180.png
  icon_1024.png
  Contents.json
```

## Tên app đã đổi thành `maxgod`

| Chỗ | Trước | Sau |
|---|---|---|
| `CFBundleDisplayName` | PCMxMaxGod | **maxgod** |
| `CFBundleName` | $(PRODUCT_NAME) | **maxgod** |
| `PRODUCT_NAME` | PCMxMaxGod | **maxgod** |
| Scheme Xcode | PCMxMaxGod | **maxgod** |
| Tên file IPA | PCMxMaxGod.ipa | **maxgod.ipa** |
| Artifact GitHub | PCMxMaxGod-ipa | **maxgod-ipa** |

Tên hiện trên màn hình iPhone sẽ là **maxgod**.

## Muốn tao làm hộ phần resize

Nói một trong hai:

- **Đưa đường dẫn file ảnh** trên máy olivia (ví dụ `C:\Users\ASUS\Pictures\anh.png`) — tao đọc, crop vuông, resize 13 kích thước, push lên repo
- **Hoặc kéo ảnh vào chat lại** — nếu lần này nó lưu ra file thì tao làm luôn

## Lưu ý về ảnh Roblox

Ảnh đó là screenshot game Roblox — có nhân vật, có UI game, có chữ tiếng Việt. Dùng làm icon app cá nhân thì không sao. Nhưng nếu olivia định phát hành công khai lên App Store thì Apple có thể từ chối vì lý do bản quyền hình ảnh. Với sideload cá nhân thì không ai kiểm.
