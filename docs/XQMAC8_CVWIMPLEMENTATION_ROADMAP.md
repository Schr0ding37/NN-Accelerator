# Xqmac8 CV-Wally Implementation Roadmap

## Implementation Strategy

Xqmac8 採用獨立 execution datapath，整合至既有 IEU。

設計原則：

- 不改變既有 ALU、MUL、DIV 的運作方式。
- 保留原有兩個 source operands 的 forwarding 與 hazard 行為。
- 新增第三個 source operand（rs3）。
- 沿用既有 pipeline stall、flush 與 Writeback infrastructure。
- 使用 XQMAC8_SUPPORTED 控制指令是否啟用。
- 每完成一個階段，就執行對應的 regression test。

---

## Phase 0：確認 ISA Specification 與 RTL 修改範圍

### 工作項目

1. 確認 Xqmac8 R4-type instruction encoding。
2. 確認 rs1、rs2、rs3、rd 的欄位位置。
3. 確認 signed INT8 multiplication semantics。
4. 確認 64-bit accumulator 的 overflow 行為。
5. 確認 Xqmac8 的 extension configuration。
6. 確認預計修改的 RTL modules。

### 主要檢查

```text
Instruction format
Register File
Instruction Decode
Operand Pipeline
Forwarding
Hazard Detection
Execution Unit
Result / Writeback
Configuration
```

### 驗證方式

- RTL source inspection
- ISA specification review
- 確認 Spike 與 assembler 使用相同 instruction encoding

### 完成條件

Xqmac8 的 ISA semantics、encoding 與 RTL 修改範圍已確定。

---

## Phase 1：建立 Xqmac8 Standalone Test

### 工作項目

建立獨立的 Xqmac8 bare-metal regression test。

建議沿用：

```text
examples/C/rv64imc_mulw_test/
```

建立類似的測試目錄：

```text
examples/C/rv64imc_xqmac8_test/
```

測試內容：

- 八組 INT8 lane multiplication。
- Signed positive / negative operands。
- INT8 boundary values。
- rs3 accumulator。
- 64-bit result。
- rd 與 rs3 的獨立性。
- Xqmac8 extension disabled 時的 illegal instruction behavior。

### 驗證方式

- 使用 Spike 驗證 instruction semantics。
- 使用 bare-metal ELF 執行測試。
- 使用既有 `wsim` 流程執行 RTL simulation。
- 透過 `tohost` 判斷 PASS / FAIL。

### 完成條件

建立可重複執行的 Xqmac8 standalone regression test，並確認測試程式的預期結果。

---

## Phase 2：實作 Xqmac8 MAC Datapath

### 工作項目

新增獨立的 Xqmac8 execution datapath。

輸入：

```text
ForwardedSrcAE
ForwardedSrcBE
ForwardedSrcCE
```

運算：

```text
rd = rs3 + sum(i=0..7,
    signed(rs1[i*8 +:8]) *
    signed(rs2[i*8 +:8]))
```

輸出：

```text
Xqmac8ResultE[63:0]
```

建議將 execution logic 獨立於既有 ALU 與 MDU。

### 預計修改

```text
src/ieu/datapath.sv
```

必要時可新增獨立 RTL module，例如：

```text
src/ieu/xqmac8.sv
```

### 驗證方式

- Directed arithmetic tests。
- Signed INT8 lane tests。
- Accumulator tests。
- 64-bit result tests。
- 與 Spike reference result 比較。

### 完成條件

Xqmac8 execution datapath 能正確計算所有基本測試案例。

---

## Phase 3：整合 Register File、Decoder 與 Control

### 工作項目

1. Register File 增加第三個 read port。
2. Decoder 增加 Rs3D、Funct2D。
3. 新增 CUSTOM-0 Xqmac8 instruction decode。
4. 驗證 funct3、funct2。
5. 新增 XQMAC8_SUPPORTED configuration。
6. 建立 Rs3D → Rs3E pipeline。
7. 建立 R3D → R3E pipeline。

### 預計修改

```text
src/ieu/regfile.sv
src/ieu/controller.sv
src/ieu/datapath.sv
src/cvw.sv
config/shared/parameter-defs.vh
config/rv64imc/config.vh
```

### 驗證方式

- Decoder regression。
- Register File third-read-port test。
- Xqmac8 enabled / disabled test。
- Illegal instruction test。
- 原有 RV64IMC instruction regression。

### 完成條件

Xqmac8 能正確 decode，並取得三個 source operands。

---

## Phase 4：整合 Forwarding、Hazard 與 Pipeline

### 工作項目

1. 新增 ForwardCE。
2. 新增 ForwardedSrcCE。
3. 新增第三個 forwarding mux。
4. 將 Rs3D 納入 MatchDE。
5. 確認 rs3 dependency 能觸發既有 StructuralStallD。
6. 確認 Xqmac8 execution result 能正確進入既有 pipeline。

### 預計修改

```text
src/ieu/controller.sv
src/ieu/datapath.sv
src/ieu/ieu.sv
```

預期不需要修改：

```text
src/hazard/hazard.sv
src/wally/wallypipelinedcore.sv
```

### 驗證方式

- rs1 forwarding test。
- rs2 forwarding test。
- rs3 forwarding test。
- Load → Xqmac8 dependency test。
- Xqmac8 → dependent instruction test。
- Stall / Flush behavior test。

### 完成條件

三個 source operands 都能正確 forwarding，且 dependency 不會造成錯誤執行。

---

## Phase 5：整合 Result Pipeline 與 Writeback

### 工作項目

1. 將 Xqmac8 result 接入 IEU result pipeline。
2. 確認 Memory-stage result 正確。
3. 確認 Writeback result 正確選擇。
4. 確認 Register File 能正確寫回 rd。
5. 確認 Xqmac8 result 能被後續指令 forwarding。

### 預計修改

```text
src/ieu/datapath.sv
src/ieu/controller.sv
src/ieu/ieu.sv
```

### 驗證方式

- Xqmac8 register writeback test。
- Xqmac8 → ADD dependency test。
- Xqmac8 → Xqmac8 dependency test。
- Writeback forwarding test。
- 與 Spike 執行結果比較。

### 完成條件

Xqmac8 結果能正確寫回 rd，且後續指令能正確使用結果。

---

## Phase 6：完整 Xqmac8 Bare-metal Regression

### 工作項目

整合前面所有測試案例，建立完整 regression suite。

測試範圍：

| Category | Test |
|---|---|
| Arithmetic | Signed INT8 multiplication |
| Accumulation | rs3 accumulator |
| Operand | rs1 / rs2 / rs3 independence |
| Forwarding | 三個 source operands |
| Hazard | Load dependency |
| Pipeline | Stall / Flush |
| Writeback | rd writeback |
| Illegal | Extension disabled |
| Regression | ADD / MUL / LOAD / STORE / Branch |

### 驗證方式

- Spike execution。
- CV-Wally Verilator simulation。
- 比較 Spike 與 Wally 的 architectural results。
- 執行既有 RV64IMC regression tests。

### 完成條件

所有 Xqmac8 directed tests 通過，且既有 RV64IMC regression 沒有新增失敗。

---

## Phase 7：整合 TFLM X1 Inference

### 工作項目

1. 將 Xqmac8 assembly integration 到 TFLM。
2. 建立 Xqmac8 inference ELF。
3. 確認 inference 使用正確的 instruction encoding。
4. 執行 CV-Wally Verilator inference。
5. 比較 Spike 與 Wally inference results。
6. 評估 inference correctness 與 performance。

### 驗證方式

- TFLM X1 inference。
- Spike vs Wally output comparison。
- Debug mailbox。
- Performance counters。
- Inference execution statistics。

### 完成條件

Xqmac8 能在 CV-Wally 上正確執行完整 ResNet-18 INT8 inference，且結果符合預期。

---

## Implementation Summary

| Phase | 工作項目 | 主要驗證方式 |
|---|---|---|
| 0 | 確認 ISA Specification 與 RTL 修改範圍 | RTL source inspection |
| 1 | 建立 Xqmac8 standalone test | Spike / bare-metal ELF |
| 2 | 實作 Xqmac8 MAC datapath | Directed arithmetic tests |
| 3 | 整合 Register File、Decoder 與 Control | Decoder / Register File regression |
| 4 | 整合 Forwarding、Hazard 與 Pipeline | Processor-level dependency tests |
| 5 | 整合 Result Pipeline 與 Writeback | Writeback / forwarding tests |
| 6 | 完整 Xqmac8 regression | Spike vs Wally comparison |
| 7 | 整合 TFLM X1 inference | Full inference regression |

**Implementation Principle：**

每個 Phase 完成後先執行對應測試，確認功能正確再進入下一個 Phase。不要一次修改所有 RTL modules，否則發生錯誤時會難以定位問題。