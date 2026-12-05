# Nguồn tham khảo (O14)

Quy ước: file mã có chuyển thể từ một nguồn cụ thể phải ghi một dòng nguồn ở đầu file. Không chép mã từ nguồn chưa rõ giấy phép.

| Nguồn | Vị trí | Giấy phép | Dùng cho |
| :--- | :--- | :--- | :--- |
| NIST FIPS 203 (ML-KEM) | `01_NIST_FIPS203.pdf` | Ấn phẩm NIST | Chuẩn của thuật toán |
| NIST FIPS 202 (SHA-3) | Ấn phẩm NIST (không lưu trong repo) | Ấn phẩm NIST | Keccak, SHA3, SHAKE |
| kyber-py (Giacomo Pope) | https://github.com/GiacomoPope/kyber-py, commit `5779f56a3cbb4736498bf7241a609b15e627423e`; bản cục bộ `../golden_model/kyber-py` (ngoài repo) | MIT | Golden model, vector ACVP trong `assets/` |
| Wycheproof (vector) | `assets/wycheproof/` của bản kyber-py trên | Xem `assets/wycheproof/LICENSE` | Vector kiểm thử |
| Vector ACVP, CAVP (NIST), CCTV (C2SP), Wycheproof | `vectors/upstream/`; chi tiết ở `vectors/MANIFEST.md` | Theo từng nguồn, ghi trong manifest | Kiểm thử |
| Adams Bridge (CHIPS Alliance) | https://github.com/chipsalliance/adams-bridge, commit `753d4d4c8f7df58480237f978df132892e614668`; bản cục bộ ngoài repo | Apache-2.0 | Tham khảo kiến trúc |
