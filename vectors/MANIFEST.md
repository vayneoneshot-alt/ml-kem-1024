# Manifest vector kiểm thử (D36, spec tổng mục 10.3)

File trong `upstream/` là bản gốc, **không sửa tay**. `upstream/nist-cavp/extracted/` là bản giải nén, không đưa vào git.

| File (trong `upstream/`) | Nguồn | Nội dung (số bài) | Bộ | SHA-256 |
| :--- | :--- | :--- | :--- | :--- |
| `acvp/ML-KEM-keyGen-FIPS203/internalProjection.json` | usnistgov/ACVP-Server @ `c719d09ba78c58c8a2083f0967c23fafb2e088bc` | ML-KEM-1024: KeyGen 25 | basic | `1708c2d54d17a53577cd56694c002ef7a6687baaf05d567a077fee770a56d713` |
| `acvp/ML-KEM-encapDecap-FIPS203/internalProjection.json` | usnistgov/ACVP-Server @ `c719d09ba78c58c8a2083f0967c23fafb2e088bc` | Encaps 25, Decaps 10; kiểm dk 10, kiểm ek 10 | basic, edge | `42d4cf0816c9998fd43259ffd28773944be096a94dff2140346fa3f6de75f055` |
| `cctv/intermediate/ML-KEM-1024.txt` | C2SP/CCTV @ `b88c4b206254ac543df240097e0f1fcc6a664821` (CC0 1.0) | 1 bộ giá trị trung gian (xem hạn chế 1) | block | `af15ceb9c7129a152e0a9d66caabe0567b566b949bacfe8349c6a3c4b46cb64a` |
| `cctv/strcmp/ML-KEM-1024.txt` | C2SP/CCTV @ `b88c4b206254ac543df240097e0f1fcc6a664821` (CC0 1.0) | 1 Decaps | edge | `5059fcb4d5912c37bef560e92608799b576cf785bc20708688f65ffcfca4adfb` |
| `cctv/unluckysample/ML-KEM-1024.txt` | C2SP/CCTV @ `b88c4b206254ac543df240097e0f1fcc6a664821` (CC0 1.0) | 1 bộ (xem hạn chế 1) | edge | `8da6cdb2fb0d4e2223dfa5229ec97d4ded7b93bd8b2202e9a7533850c817b8cd` |
| `cctv/modulus/ML-KEM-1024.txt.gz` | C2SP/CCTV @ `b88c4b206254ac543df240097e0f1fcc6a664821` (CC0 1.0) | 1040 ek sai modulus | edge | `5792e788280ecdf5be7bfd2d8b66e18a0f9b9c80f4beb1d801fd27d20e882bf7` |
| `kat1000/core_kat1000_vectors.txt.gz` | Bản cục bộ ngoài repo (SHA-256 bản chưa nén `bf8c90711cef23275b3f63181369291374a7efa5c4297d016c00af0b4e928840`), nén gzip, chép 2026-12-05; **nguồn gốc chưa rõ**, đáp án đã đối chiếu kyber-py 4000/4000 | KeyGen 1000, Encaps 1000, Decaps 2000 (1000 bài `c` bị sửa) | kat1000 | `2f3cb1f4d92b813b06592f95761d9f746dbc2ecf7274e2b72b5291d45f1efc25` |
| `nist-cavp/sha-3bytetestvectors.zip` | NIST CAVP, csrc.nist.gov (tải 2026-12-04) | SHA3-256: 137 + 100; SHA3-512: 73 + 100; Monte 100 mỗi hàm | block/keccak | `cd07701af2e47f5cc889d642528b4bf11f8b6eb55797c7307a96828ed8d8fc8c` |
| `nist-cavp/shakebytetestvectors.zip` | NIST CAVP, csrc.nist.gov (tải 2026-12-04) | SHAKE128: 337 + 100 + 1126; SHAKE256: 273 + 100 + 1246; Monte 100 mỗi hàm | block/keccak | `debfebc3157b3ceea002b84ca38476420389a3bf7e97dc5f53ea4689a16de4c7` |
| `wycheproof/mlkem_1024_test.json` | C2SP/wycheproof @ `65ca494727a52944c204441c860b039e6786b99b` (Apache-2.0), chép từ kyber-py | 202 | edge | `4855719af1780c20b5cc3627cb433890c51e4505a629deaa61b4ffd72572c1f7` |
| `wycheproof/mlkem_1024_keygen_seed_test.json` | C2SP/wycheproof @ `65ca494727a52944c204441c860b039e6786b99b` (Apache-2.0), chép từ kyber-py | 100 | edge | `6366653836bff35eb5cb56b96dcbb82b4024b217005a503ee96ff79fcb08de69` |
| `wycheproof/mlkem_1024_encaps_test.json` | C2SP/wycheproof @ `65ca494727a52944c204441c860b039e6786b99b` (Apache-2.0), chép từ kyber-py | 269 | edge | `93829243f52a87f9b2cfd3f35a441c7f143e4126c2502310d6827ca5132e5179` |
| `wycheproof/mlkem_1024_semi_expanded_decaps_test.json` | C2SP/wycheproof @ `65ca494727a52944c204441c860b039e6786b99b` (Apache-2.0), chép từ kyber-py | 9 | edge | `1444097a4e70daf999cf19efdcd96d23e717201da1ada05f2c9fc6134bc059e8` |
| `wycheproof/LICENSE` | C2SP/wycheproof @ `65ca494727a52944c204441c860b039e6786b99b` (Apache-2.0), chép từ kyber-py | Giấy phép | — | `49bbe9114e49214df2ccc324cb3ac8d1d1aa1c3a0947f94c286765e86647b32e` |

## Hạn chế đã kiểm
1. **CCTV `intermediate` và `unluckysample` theo bản nháp FIPS 203 ở phần KeyGen:** `(ek, dk)` được sinh từ `G(d)`, không phải `G(d ‖ 0x04)` của bản chính thức. Từ `ek`, `dk` trong file thì Encaps và Decaps **đúng** với bản chính thức. Chỉ dùng phần Encaps/Decaps (và K-PKE.Encrypt/Decrypt); **không** dùng `d → (ek, dk)` và các giá trị trung gian của KeyGen.
2. `PQCkemKAT_*.rsp` (Kyber vòng 3) không được đưa vào.

## Kết quả kiểm khi nhận (2026-12-04)
| Bộ | kyber-py | Mô hình vi kiến trúc (lúc đó là `model/uarch_model.py`) |
| :--- | :--- | :--- |
| ACVP KeyGen / Encaps / Decaps | 25/25, 25/25, 10/10 | 25/25, 25/25, 10/10 |
| ACVP kiểm `dk` / `ek` | 10/10, 10/10 | 10/10, 10/10 |
| CCTV `strcmp`; `unluckysample` (Decaps) | Đạt | Đạt |
| CCTV `modulus` | Từ chối 1040/1040 | Từ chối 104/104 (mỗi bài thứ 10) |
| Wycheproof | `test_ml_kem.py` đạt (bản trong kyber-py) | Chạy ở P1.4 (bảng dưới) |
| NIST CAVP SHA3/SHAKE | Đối chiếu `hashlib` ở P1.4 | Kiểm thật ở RTL (P2.5) |

## Bộ vector đã sinh (P1.4)

Sinh bằng `python scripts/gen_vectors.py` (hoặc `.\scripts\run.ps1 gen`) từ `upstream/` và kyber-py, seed cố định. File `cases.vec`, `skipped.txt` **không đưa vào git** (khoảng 21 MB); bảng dưới ghi SHA-256 để kiểm sinh lại bằng `python scripts/gen_vectors.py --check`. Nguồn của bộ `regression` là `regression/cases.json` (có trong git). Định dạng file: `model/vecio.py`. Chạy mô hình: `python model/check_model.py [bộ...]`.

| Bộ | Thành phần |
| :--- | :--- |
| `smoke` | Bài đầu của: ACVP KeyGen, ACVP Encaps, ACVP Decaps hợp lệ, `fault` c bị sửa |
| `basic` | ACVP 25 + 25 + 10 |
| `edge` | Wycheproof 678 (KeyGen từ seed + Decaps 324, KeyGen 100, Encaps 249, Decaps semi-expanded 5); ACVP kiểm `dk` 10, `ek` 10; CCTV `strcmp` 1, `unluckysample` 2 (chỉ Encaps/Decaps), `modulus` 1040. Bỏ 64 bài Wycheproof sai độ dài (`edge/skipped.txt`) |
| `fault` | `c` sửa 1 bit ở 9 vị trí của `c1`, `c2` và `c` toàn 0/0xFF (2 khóa, 22); `ek` có hệ số ≥ q ở 8 vị trí + 2 bài biên `q − 1`; `dk` sai hash 5; `z` bị sửa 1; `dk_PKE` có hệ số ≥ q 2; `ek` trong `dk` có hệ số ≥ q với `h` tính lại 2; `op` 3..7: 5 |
| `random` | 100 KeyGen, 100 Encaps (khóa từ KeyGen trước), 100 Decaps (50 `c` hợp lệ, 50 `c` ngẫu nhiên) |
| `kat1000` | 1000 bộ, mỗi bộ: KeyGen, Encaps, Decaps `c` đúng, Decaps `c` bị sửa (tên bài `kat<i>-<loại>`) |
| `regression` | Trống (chưa gặp lỗi nào) |
| `block/keccak` | CAVP SHA3-256/512, SHAKE128/256 (Short, Long, VariableOut; bỏ Monte Carlo và 4 file SHA3-224/384) + 10 bài theo cách core dùng |
| `block/sampler` | SampleNTT 40 (ρ từ CCTV, ACVP, Wycheproof "nhiều lần từ chối"), CBD2 36 + 4 biên; đối chiếu CCTV `A[0,0]`, `s[0]` |
| `block/ntt_alu` | NTT, NTT⁻¹, BMS, BMM (acc 0/1), ADD, SUB trên 13 đa thức (biên, ngẫu nhiên, CCTV `s[0]`); đối chiếu CCTV `NTT(s[0])` |
| `block/codec` | Vét cạn 4096 giá trị `DEC12` (chk 0/1), 2048 giá trị `DD11`, mọi giá trị `DD5`/`DD1`, mọi x < q cho `ENC12`/`CE11`/`CE5`/`CE1`; ngẫu nhiên, biên; đối chiếu CCTV `compress(u[0])`, `compress(v)` |

**Đáp án:** mọi bài cấp core được đối chiếu với kyber-py; bài có đáp án trong nguồn phải khớp cả nguồn lẫn kyber-py. Bài cấp khối lấy đáp án từ kyber-py/`hashlib`, rồi kiểm thêm với hàm tương ứng trong `model/`.

**Một chỗ kyber-py khác FIPS 203 (đã xử lý):** khi `ek` nằm trong `dk` có hệ số ≥ q nhưng `h` được tính lại cho khớp, `kyber-py` báo lỗi (hàm mã hóa lại của nó kiểm modulus). FIPS 203 mục 7.3 chỉ kiểm độ dài và hash; K-PKE.Encrypt dùng `ByteDecode_12` (lấy mod q) nên Decaps vẫn chạy và trả khóa. Đáp án của hai bài `fault-dkek-*` được tính theo FIPS 203 (`model/golden.py`, `decaps_fips`); với `dk` hợp lệ, hàm này được kiểm bằng kyber-py ở mọi bài.

**Vết từng lệnh (P1.5):** `python model/trace.py` ghi `trace/<tên bài>.trace` cho các bài `smoke` (không đưa vào git).

### Kết quả mô hình trên các bộ (2026-12-04)
| Bộ | Từ `rom.hex`, ALU chức năng | ALU theo chu kỳ (`--cycle`, luồng sampler ngắt quãng ngẫu nhiên) |
| :--- | :--- | :--- |
| `smoke`, `basic`, `fault` | 4/4, 60/60, 47/47 | 4/4, 60/60, 47/47 |
| `edge`, `random` | 1741/1741, 300/300 | Chưa chạy (chậm, không cần) |
| `block/*` | 3602/3602, 76/76, 104/104, 131/131 | — |

<!-- BANG BO VECTOR: sinh boi scripts/gen_vectors.py -->
| Bo | File | So bai | Bo qua | SHA-256 |
| :--- | :--- | ---: | ---: | :--- |
| `smoke` | `smoke/cases.vec` | 4 | 0 | `c7c77344ad2aa83d49e5989564b80c0be9afade4da02afd7539310d30850358d` |
| `basic` | `basic/cases.vec` | 60 | 0 | `dff0dbf51a89cc5b20719de5af223657938770d9faf22ab6e88c032852781ef6` |
| `edge` | `edge/cases.vec` | 1741 | 64 | `0130d2e3a09d7fb1e68d8c22293636845bacb07d7dc8cbca6846fb8ea2231b8e` |
| `fault` | `fault/cases.vec` | 47 | 0 | `cffa0e471b3ce799144d9751ee60ee78d61fadb6c0039ccafea2cd962af78941` |
| `random` | `random/cases.vec` | 300 | 0 | `0896a8203b1db72414c9ed78e825049f0e1d3100492c70298aba6c1aca884dc4` |
| `kat1000` | `kat1000/cases.vec` | 4000 | 0 | `4a3e69c154a1936e053a2230e4e473de2a176a4922b90198953c3b542ef4dff9` |
| `regression` | `regression/cases.vec` | 0 | 0 | `86194afafab5fbd3b27e7f244f04eb74a7ed447334ebf07971281874bbfb2834` |
| `block/keccak` | `block/keccak/cases.vec` | 3602 | 4 | `04ab9fa38d8db7dac34ebc1238350567a2ee585721985a461dc20e12b02aafbc` |
| `block/sampler` | `block/sampler/cases.vec` | 76 | 0 | `cfa9f1c9173a8bdf2fe2876b44de992c533a590a14ecf93c704cd25d62c7652b` |
| `block/ntt_alu` | `block/ntt_alu/cases.vec` | 104 | 0 | `173158ff56f1d8d1ea94de95881c3ffe7ae47390eb24370e754ee13e80f8fbb7` |
| `block/codec` | `block/codec/cases.vec` | 131 | 0 | `ba012dc813772d06047681a6a94e03d6d16f2d7905680b0289ce1c01f4858b6f` |
<!-- HET BANG BO VECTOR -->
