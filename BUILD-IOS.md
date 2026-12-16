# NRO offline cho iPhone

Bản này có hiệu ứng chậm 0,5 giây khi né hoàn hảo. Dự án dùng Unity 2022.3.62f2.

## Mở source

Tải ZIP của nhánh này và giải nén. Trong thư mục chứa `.build-input`, chạy lệnh sau trên macOS hoặc Linux.

```sh
cat .build-input/project.part-* > NRO.zip
echo "dcd4684e7ee33c30549199bc3b717090918630d747486a2e11ccfe2264bda691  NRO.zip" | shasum -a 256 -c -
unzip -q NRO.zip -d unity
```

Mở thư mục `unity` trong Unity Hub.

## Xuất IPA

Workflow **Build iPhone IPA** ghép và kiểm tra 50 phần của source trước khi chạy bước biên dịch iOS trên macOS. Cấu hình `UNITY_EMAIL`, `UNITY_PASSWORD` và `UNITY_LICENSE` (hoặc `UNITY_SERIAL` cho giấy phép phù hợp) trong GitHub Actions Secrets. Giữ thông tin đăng nhập ngoài mã nguồn.

Chọn nhánh `codex/ios-focus` khi chạy workflow. Khi build thành công, mở Artifacts và tải `NRO-unsigned`. Giải nén để lấy `NRO-unsigned.ipa` rồi ký trước khi cài.
