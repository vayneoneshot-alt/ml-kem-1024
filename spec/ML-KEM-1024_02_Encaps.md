# ML-KEM-1024 (FIPS 203) — Phần 2: `Encaps` (Đóng gói khóa)

> **Tài liệu này thuộc bộ 3 file học ML-KEM-1024:**  
> [01 - KeyGen](ML-KEM-1024_01_KeyGen.md) | [02 - Encaps](ML-KEM-1024_02_Encaps.md) | [03 - Decaps](ML-KEM-1024_03_Decaps.md)  
> *Nguồn đối chiếu: FIPS 203 — Algorithm 14 (`K-PKE.Encrypt`), Algorithm 17 (`ML-KEM.Encaps_internal`), Algorithm 20 (`ML-KEM.Encaps`), Mục 7.2 (kiểm tra `ek`).*

---

## Tổng quan ML-KEM-1024 (FIPS 203)

### 0.1. Tham số cố định (FIPS 203 - ML-KEM-1024)
| Tham số | Giá trị | Ý nghĩa |
| :--- | :---: | :--- |
| n | 256 | Bậc đa thức trong vành R_q = ℤ_q[X]/(X²⁵⁶+1) |
| q | 3329 | Modulo số nguyên tố (q = 2⁸ · 13 + 1) |
| k | 4 | Kích thước ma trận A ∈ R_q⁴ˣ⁴ và vector s, e, t ∈ R_q⁴ |
| η₁, η₂ | 2, 2 | Tham số phân phối nhị thức tâm (`CBD`) cho nhiễu |
| dᵤ, dᵥ | 11, 5 | Số bit nén cho ciphertext u và v |
| `ek` size | 1568 bytes | 384 · k + 32 = 1536 + 32 |
| `dk` size | 3168 bytes | 768 · k + 96 = 3072 + 96 |
| `c` size | 1568 bytes | 32 · (dᵤ · k + dᵥ) = 32 · (44 + 5) |
| Shared key `K` | 32 bytes | Khóa chung 256-bit |

### 0.2. Kiến trúc 2 lớp
1. **K-PKE (CPA-secure Public Key Encryption):** Gồm `K-PKE.KeyGen`, `K-PKE.Encrypt`, `K-PKE.Decrypt`.
2. **ML-KEM (CCA-secure KEM):** Bọc quanh K-PKE bằng biến đổi **Fujisaki-Okamoto (FO)** với cơ chế *implicit rejection* (từ chối ngầm).

### 0.3. Các hàm mật mã nền (Symmetric Primitives)
- `G(x)` = `SHA3-512(x)` → 64 bytes (thường tách thành 2 nửa 32 bytes).
- `H(x)` = `SHA3-256(x)` → 32 bytes.
- `J(x)` = `SHAKE256(x, 32 bytes)` → 32 bytes (dùng cho khóa dự phòng khi giải mã lỗi).
- `PRF_eta(s, b)` = `SHAKE256(s || b, 64 * eta bytes)`.
- `XOF` = `SHAKE128`. Ô Â[i][j] ← `SampleNTT(ρ ‖ j ‖ i)`: byte 33 là cột `j`, byte 34 là hàng `i`.

### 0.4. Các thuật toán phụ trợ (Auxiliary Algorithms)
- `NTT` / `NTT^-1`: Biến đổi số học (Number Theoretic Transform) giúp nhân đa thức từ O(n²) xuống O(n log n).
- `MultiplyNTTs`: Nhân từng cặp bậc 1 trong miền NTT (vì X²⁵⁶+1 chỉ tách được đến 128 đa thức bậc 2 trên ℤ₃₃₂₉).
- `SampleNTT`: Lấy mẫu phân phối đều trên ℤ_q từ luồng byte của `XOF` (Rejection Sampling).
- `SamplePolyCBD_eta`: Lấy mẫu nhiễu theo phân phối nhị thức tâm (Centered Binomial Distribution) từ `PRF`.
- `Compress_d` / `Decompress_d`: Nén hệ số từ [0, q-1] về [0, 2ᵈ-1] và ngược lại (loại bỏ bit thấp ít quan trọng).
- `ByteEncode_d` / `ByteDecode_d`: Đóng gói/giải nén mảng 256 hệ số d-bit thành mảng 32d bytes.

---

## Phần 2: `Encaps` (Tạo shared key `K` và ciphertext `c` từ `ek`)

> **Đầu vào:** Khóa công khai `ek` (1568 bytes) — `Encaps` tự sinh ngẫu nhiên m ∈ 𝔹³²  
> **Đầu ra:** Shared key `K` (32 bytes), Ciphertext `c` (1568 bytes)

### Hai tầng hàm
| Hàm | Vai trò | Có dùng ngẫu nhiên? |
| :--- | :--- | :---: |
| `ML-KEM.Encaps(ek)` (Alg. 20) | Kiểm tra `ek`, sinh m từ bộ sinh bit ngẫu nhiên, gọi hàm nội bộ | Có |
| `ML-KEM.Encaps_internal(ek, m)` (Alg. 17) | Tất định hoàn toàn: (K, r) ← G(m ‖ H(ek)), c ← `K-PKE.Encrypt(ek, m, r)` | Không |

> Theo FIPS 203 (Mục 3.3, 6), các hàm `*_internal` chỉ dành cho kiểm thử (CAVP); ứng dụng chỉ được gọi `ML-KEM.Encaps`, và m phải do module mật mã tự sinh.

### Các hành động nhỏ bên trong `ML-KEM.Encaps`:
1. **Kiểm tra đầu vào `ek` (Mục 7.2):**
   - *Type check:* `ek` phải là mảng byte dài đúng 384k + 32 = 1568 bytes.
   - *Modulus check:* tính test ← ByteEncode₁₂(ByteDecode₁₂(ek[0:1536])); nếu test ≠ ek[0:1536] thì từ chối (đảm bảo mọi hệ số trong `ek` thuộc [0, q-1], vì `ByteDecode_12` tự rút gọn mod q).
   - Việc kiểm tra không cần lặp ở mỗi lần `Encaps` nếu đã có đảm bảo từ nơi khác (SP 800-227), nhưng **không được chạy `Encaps` với `ek` chưa qua kiểm tra**.
2. **Sinh thông điệp ngẫu nhiên:** m ← 𝔹³² (32 byte từ RBG được phê duyệt). Nếu RBG lỗi thì trả về lỗi.
3. **Dẫn xuất khóa chung và seed mã hóa:**
   - (K, r) ← G(m ‖ H(ek)) — 64 bytes: K = out[0:32] (shared key), r = out[32:64] (randomness cho K-PKE.Encrypt).
4. **Mã hóa m bằng `K-PKE.Encrypt(ek, m, r)` (Alg. 14):**
   - **4.1. Tách `ek`:** t̂ ← ByteDecode₁₂(ek[0:1536]) (chạy 4 lần, mỗi lần 384 bytes), ρ ← ek[1536:1568].
   - **4.2. Tái tạo ma trận Â:** giống hệt KeyGen: Â[i][j] ← SampleNTT(ρ ‖ j ‖ i) với i, j ∈ {0..3}. *(Không đảo chỉ số khi sinh; phần chuyển vị Âᵀ nằm ở bước nhân 4.5.)*
   - **4.3. Sinh nhiễu từ r (bộ đếm N chạy liên tục từ 0):**
     - y[i] ← SamplePolyCBD_η₁(PRF_η₁(r, N)), N = 0..3.
     - e₁[i] ← SamplePolyCBD_η₂(PRF_η₂(r, N)), N = 4..7.
     - e₂ ← SamplePolyCBD_η₂(PRF_η₂(r, 8)) (1 đa thức, N = 8).
     - Với ML-KEM-1024 vì η₁ = η₂ = 2 nên mỗi lần `PRF` đều ra 128 bytes. Tổng cộng 9 lần `PRF`.
   - **4.4. NTT cho y:** ŷ ← NTT(y) (4 lần `NTT`; e₁, e₂ **không** qua NTT).
   - **4.5. Tính u:** u ← NTT⁻¹(Âᵀ ∘ ŷ) + e₁ (4 lần `NTT^-1`).
   - **4.6. Mã hóa m thành đa thức μ:** μ ← Decompress₁(ByteDecode₁(m)) — bit 0 → hệ số 0, bit 1 → hệ số ⌈ q/2 ⌋ = 1665.
   - **4.7. Tính v:** v ← NTT⁻¹(t̂ᵀ ∘ ŷ) + e₂ + μ (1 lần `NTT^-1`; t̂ᵀ ∘ ŷ là tích vô hướng 4 cặp đa thức, cộng lại).
   - **4.8. Nén và đóng gói:**
     - c₁ ← ByteEncode_dᵤ(Compress_dᵤ(u)) — dᵤ = 11: 4 × 32 × 11 = 1408 bytes.
     - c₂ ← ByteEncode_dᵥ(Compress_dᵥ(v)) — dᵥ = 5: 32 × 5 = 160 bytes.
     - c ← c₁ ‖ c₂ (1408 + 160 = 1568 bytes).
5. **Trả về** (K, c).

### Giải thích chi tiết từng bước trong `Encaps`

#### Bước 1: Kiểm tra đầu vào `ek`

##### Hỏi: Modulus check của `ek` liên hệ với đoạn nào ở `KeyGen`?
- **Liên hệ trực tiếp với KeyGen Bước 7 (đóng gói khóa K-PKE)**, và gián tiếp với Bước 6, Bước 8:

  | KeyGen (xem file 01) | Làm gì | Liên quan tới modulus check |
  | :--- | :--- | :--- |
  | Bước 6 | t̂ = Â ∘ ŝ + ê (mod 3329) | Mọi hệ số của t̂ nằm trong [0, 3328] |
  | Bước 7 | `ek_PKE` = `ByteEncode_12(t̂)` ‖ ρ | Ghi mỗi hệ số thành đúng 12 bit |
  | Bước 8 | `ek` = `ek_PKE` | `Encaps` nhận đúng 1568 bytes này |

- **Tại sao cần kiểm tra?**
  - 12 bit chứa được giá trị từ 0 đến 4095, nhưng hệ số hợp lệ chỉ từ 0 đến 3328.
  - `ek` do `KeyGen` đúng chuẩn tạo ra **không bao giờ** chứa giá trị 3329..4095, vì Bước 6 đã mod 3329.
  - `ek` nhận qua mạng có thể bị lỗi truyền hoặc bị cố ý sửa, nên `Encaps` phải tự kiểm tra.
- **Kiểm tra hoạt động thế nào?**
  - `ByteDecode_12` đọc từng số 12 bit rồi lấy mod 3329.
  - `ByteEncode_12` đóng gói lại, sau đó so với 1536 bytes ban đầu.
  - Nếu mọi số đều < 3329: mod không đổi gì, hai chuỗi byte giống hệt nhau → **chấp nhận**.
  - Nếu có số ≥ 3329: số đó bị đổi giá trị, hai chuỗi khác nhau → **từ chối**.
- **Ví dụ** (một cặp hệ số = 3 bytes, cách đóng gói ở KeyGen Bước 7):

  | | Cặp hệ số (a, b) | 3 bytes (B₀, B₁, B₂) |
  | :--- | :--- | :--- |
  | `ek` nhận được | (3329, 5) | `01 5D 00` |
  | Sau `ByteDecode_12` (mod 3329) | (0, 5) | |
  | Sau `ByteEncode_12` | (0, 5) | `00 50 00` |

  `01 5D 00` ≠ `00 50 00` → từ chối.
- **Hỏi thêm: lúc encode, `ek` đã mod 3329 rồi, sao decode còn mod nữa?**
  - Đúng là `KeyGen` đã mod 3329 từ Bước 6 (phép tính t̂). `ByteEncode_12` chỉ đóng gói bit, nó **giả định** đầu vào đã nằm trong [0, 3328].
  - Nhưng bên `Encaps` chỉ nhận được một chuỗi bytes. Nó **không biết** chuỗi đó có thật sự do `KeyGen` đúng chuẩn tạo ra hay không.
  - Với `ek` hợp lệ: phép mod khi decode **không làm gì cả** (số < 3329 thì mod ra chính nó).
  - Với `ek` sai: phép mod đổi giá trị, nhờ đó so sánh sau khi encode lại phát hiện được.
  - Ngoài ra, FIPS 203 định nghĩa đầu ra của `ByteDecode_12` thuộc ℤ_q, để mọi chuỗi bytes bất kỳ đều cho ra hệ số hợp lệ cho các phép tính phía sau (`MultiplyNTTs`).
  - Với d < 12 (ví dụ 11, 5, 1) không có vấn đề này: d bit tối đa là 2ᵈ - 1, và `ByteDecode_d` lấy mod 2ᵈ, nên mọi giá trị đọc ra đều hợp lệ.

- **Giới hạn của phép kiểm tra:**
  - Chỉ kiểm tra **miền giá trị** của 1536 bytes đầu (phần t̂).
  - **Không** chứng minh được t̂ thật sự được tính theo công thức ở Bước 6.
  - **Không** kiểm tra 32 bytes ρ: giá trị ρ nào cũng là seed hợp lệ.
- **Gợi ý khi làm phần cứng:** không cần đóng gói lại rồi so sánh. Chỉ cần so từng số 12 bit với 3329 lúc giải mã: có bất kỳ số nào ≥ 3329 thì bật cờ lỗi. Kết quả tương đương.

#### Bước 2: Sinh thông điệp ngẫu nhiên m ← 𝔹³²

##### Hỏi: m lấy từ đâu và sinh như thế nào?
- m là **32 bytes (256 bit) ngẫu nhiên** do chính bên chạy `Encaps` sinh ra. Nó không nằm trong `ek` và không do người dùng nhập.
- Nguồn là **bộ sinh bit ngẫu nhiên được phê duyệt (RBG)**, theo bộ chuẩn NIST SP 800-90A/B/C. Với ML-KEM-1024, FIPS 203 yêu cầu RBG có mức an toàn ít nhất 256 bit.
- Chuỗi thực hiện điển hình:

  ```text
  Nguồn nhiễu vật lý ─► Kiểm tra sức khỏe + xử lý ─► Seed ─► DRBG ─► m (32 bytes)
  (jitter, nhiễu nhiệt)   (SP 800-90B)                       (SP 800-90A)
  ```

  1. **Nguồn entropy:** lấy nhiễu vật lý khó đoán, ví dụ jitter của các vòng dao động (ring oscillator).
  2. **Kiểm tra sức khỏe và xử lý:** phát hiện nguồn bị kẹt hoặc lệch, rồi cô đặc entropy.
  3. **DRBG:** dùng seed đó để sinh bit (ví dụ `Hash_DRBG`, `HMAC_DRBG`, `CTR_DRBG`), được nạp lại seed định kỳ.
- **Phần mềm:** gọi bộ sinh ngẫu nhiên mật mã của hệ điều hành (`BCryptGenRandom` trên Windows, `getrandom` trên Linux). Không dùng `rand()`.
- **Phần cứng:** khối `Encaps` thường nhận m từ khối RBG qua một cổng đầu vào. LFSR hay bộ đếm **không** đủ làm nguồn ngẫu nhiên.
- **Khi kiểm thử:** dùng `Encaps_internal(ek, m)` với m cố định từ bộ vector kiểm thử, để kết quả lặp lại được và so sánh được.
- Nếu RBG báo lỗi: `Encaps` dừng và trả về lỗi, không được dùng giá trị thay thế.

##### Hỏi: Tại sao cần thông điệp ngẫu nhiên?
- **m là gốc bí mật của khóa chung.** (K, r) ← G(m ‖ H(ek)). `ek` là công khai nên H(ek) ai cũng tính được. Thứ duy nhất kẻ tấn công không biết là m. Đoán được m là tính được K.
- **Mỗi lần một khóa mới.** Phần còn lại của `Encaps` là tất định. Nếu m cố định thì cùng một `ek` luôn cho ra cùng c và cùng K.
- **Che giấu khi mã hóa.** r sinh ra từ m, rồi r sinh ra nhiễu y, e₁, e₂ (Bước 4.3). Nhiễu thay đổi và bí mật thì ciphertext mới không bị giải ngược.
- **m đi đâu?** m được mã hóa vào c (Bước 4.6, 4.7). Bên `Decaps` giải ra m' rồi tính lại đúng K. Hai bên có chung khóa mà K không cần truyền đi.
- **Vì sao không dùng luôn m làm K?** Băm qua G cùng H(ek) giúp K gắn với đúng khóa công khai, đồng thời sinh được r để `Decaps` mã hóa lại và kiểm tra c.

#### Bước 3: Dẫn xuất khóa chung K và seed mã hóa r

```text
H(ek)  = SHA3-256(ek)            32 bytes
(K, r) = SHA3-512(m ‖ H(ek))     64 bytes
         K = out[0:32]
         r = out[32:64]
```

- **Làm như thế nào?**
  1. Băm toàn bộ `ek` (1568 bytes) bằng `SHA3-256`. Rate là 136 bytes nên cần 12 block.
  2. Nối m (32 bytes) với H(ek) (32 bytes) thành 64 bytes.
  3. Băm bằng `SHA3-512`. Rate là 72 bytes nên 64 bytes cùng phần đệm nằm gọn trong 1 block.
  4. Cắt đôi 64 bytes đầu ra: nửa đầu là K, nửa sau là r.
- **K dùng làm gì?** Là khóa chung 256 bit, trả về cho bên gọi. K không tham gia vào phép mã hóa ở Bước 4.
- **r dùng làm gì?** Là seed sinh toàn bộ nhiễu ở Bước 4.3. Nhờ đó Bước 4 tất định: cùng (`ek`, m, r) luôn cho cùng c.
- **Tại sao cần tất định?** `Decaps` giải ra m', tính lại r', mã hóa lại và so với c. Nếu nhiễu lấy ngẫu nhiên tự do thì không thể so sánh được.
- **Tại sao đưa H(ek) vào?** Để K và r gắn với đúng khóa công khai: cùng một m nhưng khác `ek` thì ra K, r khác.
- **Khác với G ở KeyGen:** KeyGen băm d ‖ k (33 bytes), còn ở đây băm m ‖ H(ek) (64 bytes), không có byte k.

#### Bước 4: Mã hóa m bằng `K-PKE.Encrypt(ek, m, r)`

Bước này biến m thành ciphertext c = (c₁, c₂), dựa trên hai phương trình:

```text
u = Aᵀ y + e₁              (giúp người có s khử được phần che)
v = tᵀ y + e₂ + μ          (chứa thông điệp, bị che bởi tᵀ y)
```

##### Bước 4.1: Tách `ek` thành t̂ và ρ

- `ek[0:1536]` là t̂: 4 đa thức, mỗi đa thức 384 bytes.
- `ek[1536:1568]` là ρ: 32 bytes seed của ma trận Â.
- `ByteDecode_12` đọc mỗi 3 bytes (B₀, B₁, B₂) ra 2 hệ số:

  ```text
  a = (B₀ + 256 · (B₁ mod 16))  mod 3329
  b = (⌊B₁ / 16⌋ + 16 · B₂)     mod 3329
  ```

- t̂ **đã ở miền NTT** (KeyGen Bước 6), nên không chạy NTT cho nó.

##### Bước 4.2: Tái tạo ma trận Â

**Hỏi: Tại sao cần tái tạo ma trận A?**

- **Vì phép mã hóa cần A.** u = Aᵀ y + e₁ (Bước 4.5) không tính được nếu không có A.
- **Vì `ek` không chứa A.** `ek` chỉ có t̂ và ρ. Gửi cả A tốn 16 × 384 = 6144 bytes, gửi seed ρ chỉ tốn 32 bytes.
- **Phải đúng là A mà KeyGen đã dùng.** t = As + e được tạo từ A đó. Khi giải mã:

  ```text
  v      = tᵀ y + e₂ + μ  = sᵀ Aᵀ y + eᵀ y + e₂ + μ
  sᵀ u   = sᵀ A'ᵀ y + sᵀ e₁            (A' là ma trận bên Encaps dùng)
  ```

  Chỉ khi A' = A thì hai số hạng sᵀ Aᵀ y mới triệt tiêu, còn lại μ cộng nhiễu nhỏ. Nếu A' khác A, phần dư là một giá trị lớn trông như ngẫu nhiên và m không khôi phục được.
- **A không phải bí mật.** ρ nằm công khai trong `ek`, ai cũng dựng được A. Độ an toàn nằm ở s, e (bên nhận) và y, e₁, e₂ (bên gửi).

**Cách làm:**

- Chạy 16 lần, mỗi lần một ô: Â[i][j] ← `SampleNTT(SHAKE128(ρ ‖ j ‖ i))`.
- Giống hệt KeyGen Bước 3, nên hai bên có cùng Â mà chỉ cần truyền 32 bytes ρ.
- Chỉ số j đứng trước i khi đưa vào `SHAKE128`. Không đổi thứ tự này để "chuyển vị": phép chuyển vị làm ở Bước 4.5.
- **Gợi ý phần cứng:** không cần lưu cả 16 đa thức. Có thể sinh từng ô rồi nhân ngay.

##### Bước 4.3: Sinh nhiễu y, e₁, e₂ từ r

**Hỏi: N là gì, `SamplePolyCBD_2` là hàm gì, y, e₁, e₂ từ đâu ra?**

**y, e₁, e₂ từ đâu ra?** Chúng không có sẵn ở đâu cả. Đó là **tên đặt cho kết quả** của 9 lần chạy cùng một dây chuyền, tất cả bắt đầu từ seed r (Bước 3):

```text
r (32 bytes) ‖ N (1 byte) ─► SHAKE256 ─► 128 bytes ─► SamplePolyCBD_2 ─► 1 đa thức 256 hệ số
```

**N là gì?** Là bộ đếm 1 byte. Vì r không đổi, nếu không có N thì 9 lần chạy sẽ ra 9 đa thức giống hệt nhau. Mỗi giá trị N cho một đầu ra `SHAKE256` hoàn toàn khác.

| N | Đầu vào `SHAKE256` (33 bytes) | Kết quả được đặt tên là |
| :---: | :--- | :--- |
| 0 | r ‖ `0x00` | y[0] |
| 1 | r ‖ `0x01` | y[1] |
| 2 | r ‖ `0x02` | y[2] |
| 3 | r ‖ `0x03` | y[3] |
| 4 | r ‖ `0x04` | e₁[0] |
| 5 | r ‖ `0x05` | e₁[1] |
| 6 | r ‖ `0x06` | e₁[2] |
| 7 | r ‖ `0x07` | e₁[3] |
| 8 | r ‖ `0x08` | e₂ |

**`SamplePolyCBD_2` là hàm gì?** (FIPS 203, Algorithm 8) Là hàm đổi 128 bytes ngẫu nhiên đều thành 256 hệ số **nhỏ**. CBD = *Centered Binomial Distribution* (phân phối nhị thức tâm), số 2 là η.

- 128 bytes = 1024 bit, chia cho 256 hệ số được **4 bit mỗi hệ số**.
- Với 4 bit (b₀, b₁, b₂, b₃): hệ số = (b₀ + b₁) - (b₂ + b₃), rồi mod 3329.
- Mỗi byte cho 2 hệ số: 4 bit thấp trước, 4 bit cao sau.

**Ví dụ:** byte đầu tiên là `0x4B` = 01001011₂. Đọc từ bit thấp: 1, 1, 0, 1, 0, 0, 1, 0.

| Hệ số | 4 bit | Tính | Lưu mod 3329 |
| :---: | :---: | :--- | :---: |
| thứ 0 | 1, 1, 0, 1 | (1+1) - (0+1) = 1 | 1 |
| thứ 1 | 0, 0, 1, 0 | (0+0) - (1+0) = -1 | 3328 |

Làm tiếp với 127 byte còn lại là đủ 256 hệ số.

**Vì sao ra số nhỏ quanh 0?** Trong 16 tổ hợp của 4 bit:

| Giá trị | -2 | -1 | 0 | 1 | 2 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Số tổ hợp | 1 | 4 | 6 | 4 | 1 |

**Hỏi: 9 kết quả rộng bao nhiêu bytes?**

Mỗi kết quả là một đa thức **256 hệ số**. Số bytes tùy cách lưu, vì FIPS 203 không đóng gói y, e₁, e₂ thành bytes (chúng không được gửi đi):

| Dạng | 1 đa thức | 9 đa thức |
| :--- | :---: | :---: |
| Đầu ra `SHAKE256` (đầu vào của CBD) | 128 bytes | 1152 bytes |
| Hệ số mod q, 12 bit sát nhau | 384 bytes | 3456 bytes |
| Mỗi hệ số một ô 16 bit (phần mềm) | 512 bytes | 4608 bytes |
| Chỉ lưu giá trị có dấu -2..2, 3 bit | 96 bytes | 864 bytes |

- y được đưa qua NTT (Bước 4.4). Sau đó ŷ có giá trị bất kỳ trong 0..3328, nên **bắt buộc 12 bit** mỗi hệ số.
- e₁, e₂ giữ nguyên giá trị nhỏ, có thể lưu gọn hoặc sinh đến đâu cộng đến đó.

**Tóm tắt vai trò:**

| Đa thức | Số lượng | Bộ đếm N | Vai trò |
| :--- | :---: | :---: | :--- |
| y[0..3] | 4 | 0..3 | Bí mật tạm thời của bên gửi |
| e₁[0..3] | 4 | 4..7 | Nhiễu cộng vào u |
| e₂ | 1 | 8 | Nhiễu cộng vào v |

- Hệ số thuộc {-2, -1, 0, 1, 2}, tức {3327, 3328, 0, 1, 2} khi biểu diễn mod 3329.
- N tăng liên tục, không đặt lại về 0 giữa y, e₁, e₂.
- Đây cũng là dây chuyền KeyGen Bước 4 dùng để sinh s, e, chỉ khác seed (σ thay vì r).
- **Tại sao cần nhiễu?** Nếu không có e₁, e₂ thì u và v là các phương trình tuyến tính chính xác, giải ra được y và μ.

##### Bước 4.4: NTT cho y

- ŷ[i] ← `NTT(y[i])`, i = 0..3. Thuật toán giống KeyGen Bước 5 (7 tầng).
- Chỉ y cần sang miền NTT vì nó tham gia phép **nhân** (với Âᵀ và t̂ᵀ).
- e₁, e₂, μ chỉ tham gia phép **cộng** sau khi đã đưa tích về miền thường.
- ŷ được dùng lại ở cả Bước 4.5 và 4.7.

##### Bước 4.5: Tính u

Với mỗi i = 0..3:

```text
u[i] = NTT⁻¹( Â[0][i]∘ŷ[0] + Â[1][i]∘ŷ[1] + Â[2][i]∘ŷ[2] + Â[3][i]∘ŷ[3] ) + e₁[i]
```

- **Chuyển vị:** chỉ số là Â[j][i] (đi dọc **cột** i của Â). KeyGen thì dùng Â[i][j] (đi dọc hàng).

**Phép ∘ (`MultiplyNTTs`) làm gì ở đây?**

Nó nhân **một đa thức Â[j][i]** với **một đa thức ŷ[j]** (cả hai đang ở miền NTT), cho ra một đa thức 256 hệ số. Chia 256 hệ số thành 128 cặp, cặp nào chỉ nhân với cặp đó (k = 0..127):

```text
a₀ = Â[j][i][2k]     a₁ = Â[j][i][2k+1]
b₀ = ŷ[j][2k]        b₁ = ŷ[j][2k+1]

h[2k]   = (a₀·b₀ + a₁·b₁·γₖ) mod 3329
h[2k+1] = (a₀·b₁ + a₁·b₀)    mod 3329
```

γₖ là hằng số tra bảng (xem KeyGen Bước 6, cấp độ 2).

Tổng cộng 4 × 4 = **16 phép ∘**, mỗi phép gồm 128 lần nhân cặp:

| Kết quả | 4 phép ∘ rồi cộng dồn (theo cột i của Â) |
| :---: | :--- |
| u[0] | Â[0][0]∘ŷ[0] + Â[1][0]∘ŷ[1] + Â[2][0]∘ŷ[2] + Â[3][0]∘ŷ[3] |
| u[1] | Â[0][1]∘ŷ[0] + Â[1][1]∘ŷ[1] + Â[2][1]∘ŷ[2] + Â[3][1]∘ŷ[3] |
| u[2] | Â[0][2]∘ŷ[0] + Â[1][2]∘ŷ[1] + Â[2][2]∘ŷ[2] + Â[3][2]∘ŷ[3] |
| u[3] | Â[0][3]∘ŷ[0] + Â[1][3]∘ŷ[1] + Â[2][3]∘ŷ[2] + Â[3][3]∘ŷ[3] |

Cộng 4 tích ngay trong miền NTT (cộng từng hệ số mod 3329), nên mỗi u[i] chỉ cần 1 lần `NTT⁻¹`. Sau đó cộng e₁[i].

**Hỏi: `NTT⁻¹` có phải giống NTT ở KeyGen Bước 5, chỉ thêm nhân 3303?**

Không. Nó là phép **ngược**, khác 4 điểm:

| | `NTT` (KeyGen Bước 5) | `NTT⁻¹` (Encaps Bước 4.5, 4.7) |
| :--- | :--- | :--- |
| Chiều biến đổi | miền thường → miền NTT | miền NTT → miền thường |
| Khoảng cách `len` | 128 → 64 → ... → 2 | 2 → 4 → ... → 128 |
| Thứ tự đọc `zetas[k]` | k = 1 tăng đến 127 | k = 127 giảm về 1 |
| Cánh bướm | nhân **trước**, cộng/trừ sau | cộng/trừ **trước**, nhân sau |
| Bước cuối | không có | nhân mọi hệ số với 3303 |

Hai kiểu cánh bướm, với a = f[j], b = f[j + len], z = zetas[k]:

```text
NTT (Cooley-Tukey)          NTT⁻¹ (Gentleman-Sande)
t = z · b                   a' = a + b
a' = a + t                  b' = z · (b - a)
b' = a - t
(tất cả mod 3329)
```

- **Vì sao nhân 3303?** Mỗi tầng ngược làm giá trị bị gấp đôi. Sau 7 tầng bị gấp 2⁷ = 128 lần, nên nhân với 128⁻¹ mod 3329 = 3303 để trả về đúng.
- **Gợi ý phần cứng:** dùng chung một khối cánh bướm cho cả hai chiều được, nhưng cần bộ chọn (mux) để đổi vị trí phép nhân, và đổi thứ tự địa chỉ cùng thứ tự đọc bảng zeta.
- Kết quả u gồm 4 đa thức ở **miền thường**.

##### Bước 4.6: Mã hóa m thành đa thức μ

- m có 32 bytes = 256 bit, vừa đúng 256 hệ số của một đa thức.
- `ByteDecode_1` lấy từng bit, trong mỗi byte đọc từ bit thấp đến bit cao.
- `Decompress_1`: bit 0 → 0, bit 1 → 1665.
- **Ví dụ:** m[0] = `0x05` = 00000101₂ → các bit theo thứ tự 1, 0, 1, 0, 0, 0, 0, 0 → μ[0..7] = 1665, 0, 1665, 0, 0, 0, 0, 0.
- **Tại sao là 1665?** Đó là khoảng nửa q, cách xa 0 nhất trên vòng mod 3329. Khi giải mã, nhiễu nhỏ hơn khoảng q/4 ≈ 832 thì vẫn phân biệt được bit 0 và bit 1.

##### Bước 4.7: Tính v

```text
v = NTT⁻¹( t̂[0]∘ŷ[0] + t̂[1]∘ŷ[1] + t̂[2]∘ŷ[2] + t̂[3]∘ŷ[3] ) + e₂ + μ
```

- 4 phép `MultiplyNTTs`, cộng lại, rồi 1 lần `NTT^-1`.
- v là **1 đa thức**, còn u là vector 4 đa thức.
- **Vì sao bên nhận giải được?** Vì t = As + e nên:

  ```text
  tᵀ y  = sᵀ Aᵀ y + eᵀ y
  sᵀ u  = sᵀ Aᵀ y + sᵀ e₁
  v - sᵀ u = μ + (eᵀ y + e₂ - sᵀ e₁)      phần trong ngoặc là nhiễu nhỏ
  ```

##### Bước 4.8: Nén và đóng gói thành c

**Hỏi: Nén cái gì? d từ đâu ra? c₁, c₂ là gì?**

**Đầu vào của bước này** là hai kết quả vừa tính:

- u (Bước 4.5): 4 đa thức = 1024 hệ số.
- v (Bước 4.7): 1 đa thức = 256 hệ số.

**x là gì?** Là **một hệ số** của u hoặc v, một số nguyên từ 0 đến 3328. Nén được làm riêng cho từng hệ số, tổng cộng 1280 lần.

**d từ đâu ra?** d là **số bit giữ lại** sau khi nén. Đây là tham số cố định của ML-KEM-1024 (FIPS 203, Bảng 2), không tính ra lúc chạy:

- dᵤ = 11: dùng cho các hệ số của u.
- dᵥ = 5: dùng cho các hệ số của v.

2ᵈ là số mức biểu diễn được: 2¹¹ = 2048 mức, 2⁵ = 32 mức.

**Nén làm gì?** Hệ số gốc cần 12 bit. Nén là co thang 0..3328 xuống thang 0..2ᵈ-1 rồi làm tròn:

```text
Compress_d(x) = round(x · 2ᵈ / 3329) mod 2ᵈ
              = ⌊(x · 2ᵈ + 1664) / 3329⌋ mod 2ᵈ      (chỉ dùng số nguyên)
```

**Ví dụ với x = 1000:**

| d | Tính | Giá trị nén | Giải nén lại | Sai số |
| :---: | :--- | :---: | :---: | :---: |
| 11 | 1000 · 2048 / 3329 = 615,2 | 615 | 1000 | 0 |
| 5 | 1000 · 32 / 3329 = 9,6 | 10 | 1040 | 40 |

d càng nhỏ thì càng gọn nhưng sai số càng lớn. `mod 2ᵈ` xử lý trường hợp x gần 3329 bị làm tròn lên đúng 2ᵈ, khi đó kết quả là 0.

**Đóng gói (`ByteEncode_d`):** nối các giá trị d bit lại thành chuỗi bit, bit thấp trước, rồi cắt thành bytes. Ví dụ d = 5, hai giá trị đầu là 10 và 1:

```text
giá trị 0 = 10 = 01010₂
giá trị 1 =  1 = 00001₂
byte 0 = (3 bit thấp của giá trị 1) ‖ (5 bit của giá trị 0) = 001 01010₂ = 0x2A
2 bit còn lại của giá trị 1 nằm ở đầu byte 1
```

**c₁, c₂ là gì?** Là hai nửa của ciphertext, tức u và v sau khi nén và đóng gói:

| Phần | Lấy từ | Phép làm | Kích thước |
| :--- | :--- | :--- | :--- |
| c₁ | u | `ByteEncode_11(Compress_11(u))` | 4 × 256 × 11 / 8 = 1408 bytes |
| c₂ | v | `ByteEncode_5(Compress_5(v))` | 256 × 5 / 8 = 160 bytes |
| c = c₁ ‖ c₂ | | nối c₂ ngay sau c₁ | 1568 bytes |

```text
u (4 đa thức) ─► Compress_11 ─► ByteEncode_11 ─► c₁ (1408 B) ┐
                                                             ├─► c (1568 B)
v (1 đa thức) ─► Compress_5  ─► ByteEncode_5  ─► c₂ (160 B)  ┘
```

**Hỏi: u có 4 đa thức thì lần lượt đưa u[0] đến u[3] vào nén và đóng gói à?**

Đúng. Mỗi đa thức được xử lý **độc lập**, theo thứ tự từ u[0] đến u[3], rồi nối kết quả lại:

| Đa thức | Xử lý | Vị trí trong c |
| :---: | :--- | :--- |
| u[0] | nén 256 hệ số, đóng gói 11 bit | `c[0:352]` |
| u[1] | như trên | `c[352:704]` |
| u[2] | như trên | `c[704:1056]` |
| u[3] | như trên | `c[1056:1408]` |
| v | nén 256 hệ số, đóng gói 5 bit | `c[1408:1568]` |

```text
for i = 0..3:
    for j = 0..255:
        z[j] = Compress_11(u[i][j])
    c₁[352·i : 352·(i+1)] = ByteEncode_11(z)
```

- Một đa thức cho 256 × 11 = 2816 bit = **đúng 352 bytes**, không dư bit nào. Vì vậy bit của u[i] không tràn sang u[i+1].
- **Thứ tự phải giữ đúng**, vì `Decaps` cắt c theo đúng các vị trí trên.
- **Gợi ý phần cứng:** chỉ cần một khối nén và đóng gói, dùng lần lượt cho 4 đa thức. Cũng có thể xuất luôn u[i] ngay khi tính xong ở Bước 4.5, không cần lưu cả 4.

- **Tại sao nén?** Để ciphertext nhỏ hơn. Không nén thì cần 5 × 384 = 1920 bytes, nén còn 1568 bytes. Sai số do nén được tính vào ngân sách nhiễu khi giải mã.
- **Tại sao u giữ 11 bit, v chỉ 5 bit?** Khi giải mã, sai số của u bị nhân với s nên bị khuếch đại, còn sai số của v chỉ cộng thẳng vào.
- **Gợi ý phần cứng:** không dùng bộ chia có thời gian phụ thuộc dữ liệu. Thay phép chia cho 3329 bằng nhân với hằng số rồi dịch phải, và phải kiểm tra đúng với mọi x từ 0 đến 3328.

#### Bước 5: Trả về (K, c)

| Đầu ra | Kích thước | Xử lý |
| :--- | :---: | :--- |
| K | 32 bytes | **Giữ bí mật**, dùng làm khóa (ví dụ cho AES-256), không gửi đi |
| c | 1568 bytes | Gửi cho chủ sở hữu `dk` |

- Chủ sở hữu `dk` chạy `Decaps(dk, c)` để tính ra cùng K (xem file 03).
- **Xóa dữ liệu trung gian:** m, r, y, e₁, e₂, μ phải được hủy khi `Encaps` kết thúc. Lộ m là tính được K.
- `Encaps` không cho biết bên kia đã nhận đúng K hay chưa, cũng không xác thực ai là người gửi. Việc đó do giao thức bên ngoài đảm nhiệm.

### Các công thức cần nhớ
- **Compress / Decompress** (làm tròn tới số nguyên gần nhất):
  ```text
  Compress_d(x) = ⌈ (2ᵈ / q) · x ⌋ mod 2ᵈ,        Decompress_d(y) = ⌈ (q / 2ᵈ) · y ⌋
  ```
  Nén là **mất mát** (lossy): Decompress(Compress(x)) ≈ x với sai số nhỏ, còn Compress(Decompress(y)) = y chính xác.
- **Quan hệ với KeyGen:** t = As + e, nên:
  - u = Aᵀ y + e₁
  - v = tᵀ y + e₂ + μ = sᵀ Aᵀ y + eᵀ y + e₂ + μ
- **Số phép biến đổi trong `K-PKE.Encrypt`:** 4 `NTT` (cho y) và 5 `NTT^-1` (4 cho u, 1 cho v).

### Tóm tắt luồng dữ liệu
```text
m (32B, ngẫu nhiên) ─┐
                     ├─► G(m ‖ H(ek)) ─► K (32B) ──────────────────────────────► shared key
H(ek) (32B) ─────────┘               └─► r (32B) ─► PRF ─► y, e1, e2
ek ─► t̂, ρ ─► Â ─► u = NTT⁻¹(Âᵀ∘ŷ)+e1 ─► Compress11 ─► c1 (1408B) ┐
                   v = NTT⁻¹(t̂ᵀ∘ŷ)+e2+μ(m) ─► Compress5 ─► c2 (160B) ┴─► c (1568B)
```
