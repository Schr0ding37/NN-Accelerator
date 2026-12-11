# Xqmac8 CV-Wally Investigation Checklist

## 1. Register File

### 1.1 Read Ports

**要釐清什麼問題**

- 目前 Register File 有幾個 read ports？
- 是否能同時讀取 rs1、rs2、rs3？
- 如果只有兩個 read ports，需要修改哪些 module？

**怎麼下指令**

```bash
cd third_party/cvw

sed -n '1,180p' src/ieu/regfile.sv
grep -n -A8 -B5 'regfile' src/ieu/datapath.sv
```

**調查結論：Completed**

### Source Code Evidence

**File: `third_party/cvw/src/ieu/regfile.sv`**

Module interface:

    module regfile #(parameter XLEN, E_SUPPORTED, LATCH_BASED) (
      input  logic             clk, reset,
      input  logic             we3,
      input  logic [4:0]       a1, a2, a3,
      input  logic [XLEN-1:0]  wd3,
      output logic [XLEN-1:0]  rd1, rd2);

Register File read logic:

    assign rd1 = (a1 != 0) ? rf[a1] : 0;
    assign rd2 = (a2 != 0) ? rf[a2] : 0;

Register File write logic:

    // Latch-based implementation
    always_latch
      for (i=1; i<NUMREGS; i++) if (WriteClk[i]) rf[i] = WriteData;

    // Flip-flop implementation
    always_ff @(negedge clk)
      if (reset) for (i=1; i<NUMREGS; i++) rf[i] <= '0;
      else       if (we3) rf[a3] <= wd3;

**File: `third_party/cvw/src/ieu/datapath.sv`**

Register File instantiation (line 86):

    regfile #(P.XLEN, P.E_SUPPORTED, P.LATCH_BASED_REGISTERFILE)
        regf(clk, reset, RegWriteW, Rs1D, Rs2D,
             RdW, ResultW, R1D, R2D);

### Analysis

1. Register File interface exposes two read addresses: `a1`, `a2`.
2. Register File interface exposes two read data outputs: `rd1`, `rd2`.
3. Both read outputs are combinational assignments.
4. `a3`, `wd3`, `we3` form the single write port.
5. Datapath connects `Rs1D` and `Rs2D` to the two read addresses.
6. No third read address or read data output exists.

Therefore, the current Register File supports:
- 2 read ports
- 1 write port

It cannot directly read rs1, rs2, and rs3 simultaneously.

### Xqmac8 Impact

Xqmac8 requires three independent source operands:

    xqmac8 rd, rs1, rs2, rs3

Expected changes:

| File | Required Change |
|---|---|
| `src/ieu/regfile.sv` | Add third read address and data port |
| `src/ieu/datapath.sv` | Connect rs3 to the third read port |

Additional pipeline and forwarding changes are investigated in their respective sections.

### Status

**Completed — No further trace required.**

---

## 2. Instruction Decode

### 2.1 Instruction Field Extraction

**要釐清什麼問題**

- Instruction fields 在哪裡擷取？
- 現有 decoder 如何處理 opcode、funct3、funct7？
- R4-type 的 rs3、funct2 是否需要特殊處理？

**怎麼下指令**

```bash
sed -n '1,180p' src/ieu/controller.sv

grep -nE 'OpD|Funct3D|Funct7D|Rs1D|Rs2D|RdD' \
    src/ieu/controller.sv
```

**調查結論：Completed**

### Source Code Evidence

**File: `third_party/cvw/src/ieu/controller.sv`**

Decoder module：

```systemverilog
module controller import cvw::*; #(parameter cvw_t P) (
  ...
  input  logic [31:0] InstrD,
  ...
  output logic [4:0] Rs1D, Rs2D, Rs2E,
  ...
);
```

目前內部欄位宣告：

```systemverilog
logic [6:0] OpD;
logic [2:0] Funct3D;
logic [6:0] Funct7D;
logic [4:0] RdD;
```

標準 instruction field extraction：

```systemverilog
assign OpD     = InstrD[6:0];
assign Funct3D = InstrD[14:12];
assign Funct7D = InstrD[31:25];
assign Rs1D    = InstrD[19:15];
assign Rs2D    = InstrD[24:20];
assign RdD     = InstrD[11:7];
```

後續 decoder 使用 `Funct7D` 判斷標準指令：

```systemverilog
assign Funct7ZeroD = (Funct7D == 7'b0000000);
assign Funct7b5D   = (Funct7D == 7'b0100000);
```

例如 R-type 與 M-type 判斷：

```systemverilog
assign RFunctD = ((Funct3D == 3'b000 | Funct3D == 3'b101) & Funct7b5D) |
                 FunctCZeroD | Funct7ZeroD;

assign MFunctD = (Funct7D == 7'b0000001) &
                 (P.M_SUPPORTED | (P.ZMMUL_SUPPORTED & ~Funct3D[2]));
```

### 實際調查結果

| 欄位 | 目前擷取位置 | 實際訊號 |
|---|---|---|
| Opcode | `InstrD[6:0]` | `OpD` |
| Funct3 | `InstrD[14:12]` | `Funct3D` |
| Funct7 | `InstrD[31:25]` | `Funct7D` |
| Rs1 | `InstrD[19:15]` | `Rs1D` |
| Rs2 | `InstrD[24:20]` | `Rs2D` |
| Rd | `InstrD[11:7]` | `RdD` |

### R4-type 欄位分析

Xqmac8 使用 R4-type encoding：

| 欄位 | Bit range | Xqmac8 所需訊號 |
|---|---|---|
| Rs3 | `[31:27]` | 尚未擷取 |
| Funct2 | `[26:25]` | 尚未擷取 |
| Rs2 | `[24:20]` | 現有 `Rs2D` |
| Rs1 | `[19:15]` | 現有 `Rs1D` |
| Funct3 | `[14:12]` | 現有 `Funct3D` |
| Rd | `[11:7]` | 現有 `RdD` |
| Opcode | `[6:0]` | 現有 `OpD` |

目前沒有獨立的 `Rs3D` 或 `Funct2D`。

此外，`Funct7D = InstrD[31:25]` 會將 R4-type 的 `rs3` 與 `funct2` 合併解讀成七位元欄位，因此不能直接拿來判斷 Xqmac8 的 R4-type encoding。

### 需要修改的檔案

**`src/ieu/controller.sv`**
- 新增 `Rs3D`，擷取 `InstrD[31:27]`。
- 新增 `Funct2D`，擷取 `InstrD[26:25]`。
- Xqmac8 decode 必須使用獨立的 R4-type 欄位判斷，避免誤用標準 `Funct7D`。

**注意：** 本區塊只確認欄位擷取方式。`Rs3D` 的 pipeline、forwarding 與 hazard dependency 尚未在本區塊調查，留待後續區塊處理。

### 2.2 Custom Opcode and Illegal Instruction

**要釐清什麼問題**

- CUSTOM-0 opcode 是否有既有處理？
- Illegal instruction 如何判斷？
- Xqmac8 應該在哪裡加入合法指令判斷？

**怎麼下指令**

```bash
grep -nE 'RFunctD|IllegalBaseInstrD|IllegalIEUFPUInstrD|OpD' \
    src/ieu/controller.sv

grep -nE "0001011|CUSTOM" src/ieu/controller.sv

# Opcode decode table and illegal instruction generation
sed -n '235,355p' src/ieu/controller.sv

# ControlsD default initialization and illegal flag assignment
sed -n '295,355p' src/ieu/controller.sv
```

**調查結論：Completed**

### Source Code Evidence

**File: `third_party/cvw/src/ieu/controller.sv`**

**1. Main Instruction Decoder**

```systemverilog
// Main Instruction Decoder
always_comb begin
  ControlsD = `CTRLW'b0_000_00_00_000_0_0_0_0_0_0_0_0_0_00_0_1;
  case(OpD)
```

`ControlsD` 預設控制訊號的最後一個欄位為 `1`，對應註解中的 `Illegal`。

目前 opcode decode table 包含：

```systemverilog
7'b0000011: // loads
7'b0000111: // floating-point loads
7'b0001111: // fence / CMO
7'b0010011: // I-type ALU
7'b0010111: // auipc
7'b0011011: // IW-type ALU
7'b0100011: // stores
7'b0100111: // floating-point stores
7'b0101111: // atomic
7'b0110011: // R-type / M-type
7'b0110111: // lui
7'b0111011: // R-type W / M-type W
7'b1100011: // branches
7'b1100111: // jalr
7'b1101111: // jal
7'b1110011: // privileged / CSR
```

沒有 `7'b0001011`，也沒有 CUSTOM-0 專用 decode。

**2. Illegal Instruction Generation**

```systemverilog
assign IllegalERegAdrD =
    P.E_SUPPORTED & P.ZICSR_SUPPORTED &
    ControlsD[`CTRLW-1] & InstrD[11];

assign {BaseRegWriteD, PreImmSrcD, ALUSrcAD, BaseALUSrcBD, MemRWD,
        ResultSrcD, BranchD, ALUOpD, JumpD, ALUResultSrcD, BaseW64D,
        CSRReadD, PrivilegedD, FenceXD, MDUD, AtomicD, CMOD, unused}
    = IllegalIEUFPUInstrD ? '0 : ControlsD;
```

沒有啟用 bit manipulation 的情況：

```systemverilog
assign IllegalBaseInstrD = ControlsD[0] | IllegalERegAdrD;
```

啟用 bit manipulation 的情況：

```systemverilog
assign IllegalBaseInstrD =
    (ControlsD[0] & IllegalBitmanipInstrD) | IllegalERegAdrD;
```

### 實際調查結果

**CUSTOM-0 handling**

- CUSTOM-0 opcode 為 `7'b0001011`。
- `controller.sv` 的 `case(OpD)` 沒有 `7'b0001011`。
- 沒有 `CUSTOM` 或 Xqmac8 專用 decode。
- 未匹配的 opcode 會保留 `ControlsD` 的預設 illegal 控制值。

**Illegal instruction logic**

- `ControlsD` 預設為 illegal instruction。
- 未匹配的 opcode 不會覆寫預設值。
- `IllegalBaseInstrD` 根據 `ControlsD[0]` 等條件產生。
- `IllegalIEUFPUInstrD` 會使送往後續控制訊號的 `ControlsD` 欄位歸零；它與 `IllegalBaseInstrD` 是不同的訊號。
- 啟用 bit manipulation 時，illegal 判斷還會受到 `IllegalBitmanipInstrD` 影響，不能只根據 `ControlsD[0]` 推論最終結果。

**Xqmac8 decode insertion point**

應在 `controller.sv` 的 `Main Instruction Decoder` 中新增：

```systemverilog
7'b0001011: begin
  // Xqmac8 decode
end
```

並在該 opcode 分支內檢查 Xqmac8 的合法 encoding：

- `Funct3 = 3'b000`
- `Funct2 = 2'b00`
- `rs3` 位於 `InstrD[31:27]`

合法 Xqmac8 必須覆寫預設的 illegal 控制值，並產生後續 datapath 所需的控制訊號。

### 需要修改的檔案

**`src/ieu/controller.sv`**
- 新增 CUSTOM-0 opcode `7'b0001011` 的 decode。
- 加入 Xqmac8 encoding 合法性判斷。
- 新增 Xqmac8 專用控制訊號，供後續 Execute stage 使用。
- 確保合法 Xqmac8 不會被 `IllegalBaseInstrD` 判定為 illegal。

**注意：** 本區塊只確認 opcode decode 與 illegal instruction 的處理位置。`ControlsD` 的具體控制位元配置，以及 Xqmac8 的 Execute / Writeback 行為，留待 Datapath and Execution Unit 區塊決定。

---

## 3. Operand Pipeline

### 3.1 Decode to Execute

**要釐清什麼問題**

- rs1、rs2 的 register data 如何從 Decode 傳遞到 Execute？
- 使用哪些 pipeline registers？
- Stall 和 Flush 如何影響 operand registers？
- rs3 需要新增哪些 pipeline signals？

**怎麼下指令**

```bash
grep -nE 'R1D|R2D|R1E|R2E|Rs1D|Rs2D|Rs1E|Rs2E' \
    src/ieu/datapath.sv src/ieu/controller.sv

grep -nE 'flopenrc|RD1EReg|RD2EReg|StallE|FlushE' \
    src/ieu/datapath.sv
```

### 3.1 Decode to Execute

**實際結果**

#### 1. Source Register Address Pipeline

`src/ieu/controller.sv`：

```systemverilog
logic [4:0] Rs1E;

assign Rs1D = InstrD[19:15];
assign Rs2D = InstrD[24:20];

flopenrc #(5) Rs1EReg(clk, reset, FlushE, ~StallE, Rs1D, Rs1E);
flopenrc #(5) Rs2EReg(clk, reset, FlushE, ~StallE, Rs2D, Rs2E);
```

Register address 傳遞路徑：

| Operand | Decode | Execute |
|---|---|---|
| rs1 | `Rs1D` | `Rs1E` |
| rs2 | `Rs2D` | `Rs2E` |

#### 2. Register Data Pipeline

`src/ieu/datapath.sv`：

```systemverilog
logic [P.XLEN-1:0] R1D, R2D;
logic [P.XLEN-1:0] R1E, R2E;

regfile #(P.XLEN, P.E_SUPPORTED, P.LATCH_BASED_REGISTERFILE)
    regf(clk, reset, RegWriteW, Rs1D, Rs2D, RdW, ResultW, R1D, R2D);

flopenrc #(P.XLEN) RD1EReg(clk, reset, FlushE, ~StallE, R1D, R1E);
flopenrc #(P.XLEN) RD2EReg(clk, reset, FlushE, ~StallE, R2D, R2E);
```

Register data 傳遞路徑：

| Operand | Decode | Execute |
|---|---|---|
| rs1 data | `R1D` | `R1E` |
| rs2 data | `R2D` | `R2E` |

#### 3. Stall / Flush Behavior

目前 address 與 data pipeline registers 都使用：

```systemverilog
flopenrc #(WIDTH) Reg(clk, reset, FlushE, ~StallE, DataIn, DataOut);
```

- `~StallE`：控制 pipeline register 是否更新；`StallE` 有效時，register 保持原值。
- `FlushE`：清除 Execute stage 的 pipeline register。
- `reset`：重置 pipeline register。

因此，rs3 的 address 與 data pipeline 必須使用相同的 stall、flush 控制，維持三個 operands 的 pipeline timing 一致。

#### 4. Xqmac8 Proposed rs3 Pipeline

新增 register address path：

```text
InstrD[31:27]
      |
     Rs3D
      |
   Rs3EReg
      |
     Rs3E
```

新增 register data path：

```text
Register File
      |
     R3D
      |
   RD3EReg
      |
     R3E
```

預計新增：

| Signal | Width | Function |
|---|---:|---|
| `Rs3D` | 5 bits | Decode-stage rs3 register address |
| `Rs3E` | 5 bits | Execute-stage rs3 register address |
| `R3D` | XLEN | Decode-stage rs3 register data |
| `R3E` | XLEN | Execute-stage rs3 register data |

Pipeline register 建議：

```systemverilog
flopenrc #(5) Rs3EReg(clk, reset, FlushE, ~StallE, Rs3D, Rs3E);

flopenrc #(P.XLEN) RD3EReg(clk, reset, FlushE, ~StallE, R3D, R3E);
```

`Rs3D` 必須在 Xqmac8 指令中取自 `InstrD[31:27]`，並確保其他 instruction format 不會將該欄位誤認為 rs3。

#### 5. Conclusion

目前 CV-Wally 的 Decode → Execute pipeline 只有兩組 source register address/data：

- `Rs1D → Rs1E`、`R1D → R1E`
- `Rs2D → Rs2E`、`R2D → R2E`

兩組 pipeline 都由 `flopenrc` 實作，並共用 `FlushE`、`~StallE`。

Xqmac8 是 R4-type instruction，需要第三組 source register，因此必須新增：

- Address pipeline：`Rs3D → Rs3E`
- Data pipeline：`R3D → R3E`

**需要修改的檔案：**

- `src/ieu/controller.sv`：新增 `Rs3D`、`Rs3E` 及 address pipeline register。
- `src/ieu/datapath.sv`：新增 `R3D`、`R3E` 及 data pipeline register，並連接 Register File 第三讀取埠。

**Status：Completed**

---

## 4. Forwarding

### 4.1 Forwarding Sources

**要釐清什麼問題**

- Forwarding logic 位於哪裡？
- Forwarding data 來自哪些 pipeline stages？
- 目前是否只有 rs1、rs2 forwarding？
- rs3 是否需要獨立 forwarding path？

**怎麼下指令**

```bash
grep -n -A35 -B10 'ForwardAE' src/ieu/controller.sv

grep -n -A12 -B8 'ForwardedSrcAE' src/ieu/datapath.sv

grep -nE 'ForwardAE|ForwardBE|ForwardedSrcAE|ForwardedSrcBE' \
    src/ieu/ieu.sv
```

### 4.1 Forwarding Sources

**實際結果**

#### 1. Forwarding Control Location

Forwarding control 位於：

`src/ieu/controller.sv`

```systemverilog
// Forwarding logic: 10 forwards IFResultM from Memory stage, 01 forwards ResultW from Writeback stage
always_comb begin
  ForwardAE = 2'b00;
  ForwardBE = 2'b00;

  if (Rs1E != 5'b0)
    if      ((Rs1E == RdM) & RegWriteM) ForwardAE = 2'b10;
    else if ((Rs1E == RdW) & RegWriteW) ForwardAE = 2'b01;

  if (Rs2E != 5'b0)
    if      ((Rs2E == RdM) & RegWriteM) ForwardBE = 2'b10;
    else if ((Rs2E == RdW) & RegWriteW) ForwardBE = 2'b01;
end
```

目前只有兩組 forwarding control：

- `ForwardAE`：rs1 forwarding
- `ForwardBE`：rs2 forwarding

#### 2. Forwarding Data Sources

`src/ieu/datapath.sv`：

```systemverilog
mux3 #(P.XLEN) faemux(
    R1E, ResultW, IFResultM, ForwardAE, ForwardedSrcAE
);

mux3 #(P.XLEN) fbemux(
    R2E, ResultW, IFResultM, ForwardBE, ForwardedSrcBE
);
```

Mux input 對應：

| Select | Data source | Pipeline stage |
|---|---|---|
| `2'b00` | `R1E` / `R2E` | 原始 Execute operand |
| `2'b01` | `ResultW` | Writeback |
| `2'b10` | `IFResultM` | Memory |

`ForwardAE`、`ForwardBE` 分別控制兩個 operand mux。

#### 3. Current Forwarding Paths

**rs1：**

```text
R1E -----------+
ResultW -------+--> faemux --> ForwardedSrcAE
IFResultM -----+
                  ^
               ForwardAE
```

**rs2：**

```text
R2E -----------+
ResultW -------+--> fbemux --> ForwardedSrcBE
IFResultM -----+
                  ^
               ForwardBE
```

**rs3：**

目前沒有 `ForwardCE`、`ForwardedSrcCE`，也沒有第三個 forwarding mux。

因此，Xqmac8 的 rs3 operand 無法直接使用現有 forwarding 架構取得最新的執行結果。

#### 4. Proposed rs3 Forwarding Path

Xqmac8 需要新增第三組 forwarding control：

```systemverilog
logic [1:0] ForwardCE;
```

在 `controller.sv` 中新增 rs3 forwarding comparison：

```systemverilog
ForwardCE = 2'b00;

if (Rs3E != 5'b0)
  if      ((Rs3E == RdM) & RegWriteM) ForwardCE = 2'b10;
  else if ((Rs3E == RdW) & RegWriteW) ForwardCE = 2'b01;
```

在 `datapath.sv` 中新增第三個 forwarding mux：

```systemverilog
logic [P.XLEN-1:0] ForwardedSrcCE;

mux3 #(P.XLEN) rs3emux(
    R3E, ResultW, IFResultM, ForwardCE, ForwardedSrcCE
);
```

上述程式碼是依照現有 rs1、rs2 forwarding 架構提出的擴充方向，尚未實作或驗證。

#### 5. Required Signals and Files

| Signal | Width | Function |
|---|---:|---|
| `ForwardCE` | 2 bits | rs3 forwarding selection |
| `ForwardedSrcCE` | XLEN | rs3 forwarding result |
| `Rs3E` | 5 bits | rs3 Execute-stage register address |
| `R3E` | XLEN | rs3 Execute-stage register data |

需要修改的檔案：

- `src/ieu/controller.sv`
  - 新增 `Rs3E`。
  - 新增 `ForwardCE`。
  - 新增 rs3 的 M/W stage dependency comparison。
- `src/ieu/datapath.sv`
  - 新增 `ForwardedSrcCE`。
  - 新增 rs3 forwarding mux。
- `src/ieu/ieu.sv`
  - 新增並連接 `ForwardCE`、`ForwardedSrcCE` 等介面訊號。

**Conclusion**

目前 forwarding 僅支援 rs1、rs2，資料來源為 Memory stage 的 `IFResultM` 和 Writeback stage 的 `ResultW`。

Xqmac8 的 rs3 是獨立 source operand，因此需要第三組 forwarding control 與 data mux，並將相關訊號透過 IEU module interface 傳遞。

**Status：Completed**

---

## 5. Hazard Detection

### 5.1 Dependency Checking

**要釐清什麼問題**

- Hazard detection 位於哪個 module？
- 現有 dependency check 比較哪些 source registers？
- Load-use hazard 如何處理？
- rs3 是否需要加入 dependency check？

**怎麼下指令**

```bash
grep -nE 'MatchDE|LoadStallD|StoreStallD|StructuralStallD|StallD|StallE|FlushE' \
    src/ieu/controller.sv

sed -n '430,490p' src/ieu/controller.sv

cat src/hazard/hazard.sv
```

### 5.1 Dependency Checking

**實際結果**

#### 1. Hazard Detection Location

Dependency comparison 位於：

`src/ieu/controller.sv`

Pipeline Stall / Flush control 位於：

`src/hazard/hazard.sv`

兩個 module 的職責不同：

- `controller.sv`：偵測 Decode-stage instruction 與 Execute-stage instruction 之間的資料相依。
- `hazard.sv`：根據 `StructuralStallD` 等訊號產生各 pipeline stages 的 Stall / Flush。

#### 2. Existing Dependency Checks

`src/ieu/controller.sv`：

```systemverilog
logic MatchDE;

assign MatchDE =
    ((Rs1D == RdE) | (Rs2D == RdE)) & (RdE != 5'b0);
```

目前只比較：

| Decode source | Execute destination |
|---|---|
| `Rs1D` | `RdE` |
| `Rs2D` | `RdE` |

沒有 `Rs3D` dependency comparison。

#### 3. Load-use Hazard Handling

```systemverilog
assign MemReadE = MemRWE[1];
assign SCE = (ResultSrcE == RESULTSRC_SC);

assign LoadStallD = (MemReadE | SCE) & MatchDE;
```

當 Execute-stage instruction 是 Load 或 Store Conditional，且 Decode-stage instruction 使用相同的 destination register 作為 source 時，產生 `LoadStallD`。

這表示目前 Load-use dependency detection 也只檢查 rs1、rs2。

#### 4. Other Dependency-based Stalls

```systemverilog
assign CSRRdStallD = CSRReadE & MatchDE;

assign MDUStallD = MDUE & MatchDE;

assign FCvtIntStallD = FCvtIntE & MatchDE;

assign StructuralStallD =
    LoadStallD |
    StoreStallD |
    CSRRdStallD |
    MDUStallD |
    FCvtIntStallD;
```

各種 stall condition：

| Signal | Condition | Dependency check |
|---|---|---|
| `LoadStallD` | Load / SC dependency | `MatchDE` |
| `StoreStallD` | Store/AMO followed by Load/AMO | 不使用 `MatchDE` |
| `CSRRdStallD` | CSR read dependency | `MatchDE` |
| `MDUStallD` | MDU dependency | `MatchDE` |
| `FCvtIntStallD` | FP-to-Integer conversion dependency | `MatchDE` |

因此，凡是使用 `MatchDE` 的 dependency-based stall，都會受到 rs3 未納入比較的影響。

#### 5. Stall / Flush Generation

`src/hazard/hazard.sv`：

```systemverilog
assign StallDCause =
    (StructuralStallD | FPUStallD) & ~FlushDCause;

assign StallECause =
    (DivBusyE | FDivBusyE) & ~FlushECause;

assign StallD = StallDCause | StallE;
assign StallE = StallECause | StallM;
assign StallM = StallMCause | StallW;
assign StallF = StallFCause | StallD;
```

Flush logic：

```systemverilog
assign FlushDCause =
    TrapM | RetM | CSRWriteFenceM | BPWrongE;

assign FlushECause =
    TrapM | RetM | CSRWriteFenceM |
    (BPWrongE & ~(DivBusyE | FDivBusyE));

assign FlushMCause = TrapM | RetM | CSRWriteFenceM;
assign FlushWCause = TrapM;

assign FlushD = LatestUnstalledD | FlushDCause | BPRedirectD;
assign FlushE = LatestUnstalledE | FlushECause;
assign FlushM = LatestUnstalledM | FlushMCause;
assign FlushW = FlushWCause;
```

結論：

- `StructuralStallD` 是 controller 偵測到的 structural/data hazard。
- `hazard.sv` 將 `StructuralStallD` 整合進 `StallD`。
- Stall 會依 pipeline stage 傳遞。
- Flush 則由 trap、return、CSR/fence、branch misprediction 等條件產生，並配合 stall 狀態決定各 stage 的 flush。

#### 6. Xqmac8 rs3 Dependency Handling

目前：

```systemverilog
assign MatchDE =
    ((Rs1D == RdE) | (Rs2D == RdE)) & (RdE != 5'b0);
```

需要擴充為：

```systemverilog
assign MatchDE =
    ((Rs1D == RdE) |
     (Rs2D == RdE) |
     (Rs3D == RdE)) & (RdE != 5'b0);
```

上述是概念性修改。實際實作時，必須確保 `Rs3D` 只在 Xqmac8 使用，避免其他 instruction format 的 `[31:27]` 被誤認為第三個 source register。

加入 rs3 後，所有使用 `MatchDE` 的 stall condition 都會一併涵蓋 rs3 dependency：

- Load-use hazard
- CSR read dependency
- MDU dependency
- FP-to-Integer conversion dependency

`StoreStallD` 不使用 `MatchDE`，因此不需要因為 rs3 而直接修改這條判斷。

#### 7. Required Changes

需要修改的檔案：

- `src/ieu/controller.sv`
  - 新增 `Rs3D`。
  - 將 `Rs3D` 納入 `MatchDE`。
- `src/hazard/hazard.sv`
  - 目前不需要直接修改；它已經接收 `StructuralStallD`，並負責產生 Stall / Flush。

**Conclusion**

目前 dependency detection 只比較 rs1、rs2 與 `RdE`。Xqmac8 的 rs3 必須加入 `MatchDE`，才能讓既有 Load-use、CSR、MDU、FCvt dependency stall 同時涵蓋第三個 source operand。

**Status：Completed**

### 5.2 Core-Level Hazard Connections

**要釐清什麼問題**

- Hazard Unit 如何與 Core、IEU、Controller 連接？
- 新增 rs3 dependency signals 是否需要經過其他 module？

**怎麼下指令**

```bash
grep -n -A30 -B10 'hazard' src/wally/wallypipelinedcore.sv
```

### 5.2 Core-Level Hazard Connections

**實際結果**

#### 1. Hazard Unit Instance

`src/wally/wallypipelinedcore.sv`：

```systemverilog
hazard hzu(
    .BPWrongE, .BPRedirectD, .CSRWriteFenceM, .RetM, .TrapM,
    .StructuralStallD,
    .LSUStallM, .IFUStallF,
    .FPUStallD, .ExternalStall,
    .DivBusyE, .FDivBusyE,
    .WaitM,
    // Stall & flush outputs
    .StallF, .StallD, .StallE, .StallM, .StallW,
    .FlushD, .FlushE, .FlushM, .FlushW
);
```

#### 2. Hazard Unit Inputs

| Input | Source / Function |
|---|---|
| `StructuralStallD` | IEU Controller 偵測到的 structural/data dependency stall |
| `BPWrongE` | Branch prediction misprediction |
| `BPRedirectD` | Decode-stage branch prediction redirect |
| `CSRWriteFenceM` | CSR write / Fence |
| `RetM` | Trap return |
| `TrapM` | Exception / Trap |
| `LSUStallM` | LSU stall |
| `IFUStallF` | IFU stall |
| `FPUStallD` | FPU stall |
| `ExternalStall` | External stall |
| `DivBusyE` / `FDivBusyE` | Division operation busy |
| `WaitM` | WFI waiting |

#### 3. Hazard Unit Outputs

| Output | Function |
|---|---|
| `StallF` | Stall Fetch |
| `StallD` | Stall Decode |
| `StallE` | Stall Execute |
| `StallM` | Stall Memory |
| `StallW` | Stall Writeback |
| `FlushD` | Flush Decode |
| `FlushE` | Flush Execute |
| `FlushM` | Flush Memory |
| `FlushW` | Flush Writeback |

這些訊號再連接到 IEU 等 pipeline modules，控制各 stage 的 pipeline registers。

#### 4. Related Module Interfaces

Core 透過 `StructuralStallD` 將 IEU Controller 的 dependency detection 結果傳入 Hazard Unit。

`src/ieu/ieu.sv` 負責整合 Controller 與 Datapath；Controller 產生 `StructuralStallD`，並接收 `StallD`、`StallE`、`FlushE` 等控制訊號。

目前的連接方式已經能支援擴充後的 dependency detection。

#### 5. Xqmac8 Impact

rs3 dependency 的修改範圍：

1. `src/ieu/controller.sv`
   - 新增 `Rs3D`。
   - 將 rs3 加入 `MatchDE`。
   - 讓既有 `LoadStallD`、`CSRRdStallD`、`MDUStallD`、`FCvtIntStallD` 自動涵蓋 rs3 dependency。

2. `src/ieu/ieu.sv`
   - 若 `Rs3D` 由 Controller 內部產生並使用，且不需要跨 module 傳遞，則不必為 dependency detection 額外增加介面。
   - 若 `Rs3D` 需要供 Datapath 使用，則需要透過 IEU interface 傳遞。

3. `src/hazard/hazard.sv`
   - 不需要修改。
   - 既有 `StructuralStallD` input 已經能接收擴充後的 dependency stall。

4. `src/wally/wallypipelinedcore.sv`
   - 不需要修改。
   - 既有 `StructuralStallD` connection 已經涵蓋新增的 dependency condition。

**Conclusion**

Core-Level Hazard Unit 不直接比較 register addresses。Dependency detection 在 IEU Controller 完成，再透過 `StructuralStallD` 傳遞至 Hazard Unit。

因此，新增 rs3 dependency comparison 不需要改變 Core-Level Hazard interface，也不需要新增 rs3 signals 到 `hazard.sv`。

**Status：Completed**

---

## 6. Datapath and Execution Unit

### 6.1 Existing ALU / MDU

**要釐清什麼問題**

- ALU 和 MDU 分別位於哪裡？
- MDU 是否有可重用的乘法架構？
- Xqmac8 適合整合在哪個位置？

**怎麼下指令**

```bash
sed -n '1,220p' src/ieu/alu.sv

find src/ieu/mdu -maxdepth 2 -type f -print

grep -RniE 'MDU|Mul|MUL' src/ieu

echo "===== MDU Files ====="
find src/mdu -maxdepth 2 -type f -print

echo
echo "===== MDU Module / Multiplier ====="
grep -RniE 'module |mul|multiplier|product' src/mdu

echo "===== Multiplier ====="
sed -n '19,100p' src/mdu/mul.sv

echo
echo "===== MDU Integration ====="
sed -n '19,80p' src/mdu/mdu.sv

echo
echo "===== Datapath MDU Instance ====="
grep -n -A12 -B8 'mdu ' src/ieu/datapath.sv

```

### 6.1 Existing ALU / MDU

**實際結果**

#### 1. ALU 位置

檔案：`src/ieu/alu.sv`

Module：
```systemverilog
module alu import cvw::*; #(parameter cvw_t P) (
```

主要功能：
- Addition / Subtraction
- Shift
- Signed / Unsigned comparison
- XOR / OR / AND
- Bit manipulation integration

ALU 使用 `ALUSelect` 選擇運算結果，沒有一般整數乘法運算路徑。

#### 2. MDU 位置

相關檔案：

```text
src/mdu/mdu.sv
src/mdu/mul.sv
src/mdu/div.sv
```

`src/mdu/mdu.sv` 是 Multiply/Divide Unit top-level，整合 multiplier 與 divider。

`src/mdu/mul.sv` 是一般整數 multiplier。

#### 3. Existing Multiplier Architecture

`src/mdu/mul.sv` 的介面：

```systemverilog
module mul #(parameter XLEN) (
  input  logic                clk, reset,
  input  logic                StallM, FlushM,
  input  logic [XLEN-1:0]     ForwardedSrcAE, ForwardedSrcBE,
  input  logic [2:0]          Funct3E,
  output logic [XLEN*2-1:0]   ProdM
);
```

Execute Stage：
```systemverilog
assign Aprime = {1'b0, ForwardedSrcAE[XLEN-2:0]};
assign Bprime = {1'b0, ForwardedSrcBE[XLEN-2:0]};
assign PP1E = Aprime * Bprime;
```

另外計算 `PA`、`PB`、`PP`，依照 `Funct3E` 處理 signed / unsigned multiplication。

Memory Stage：
```systemverilog
flopenrc #(XLEN*2) PP1Reg(clk, reset, FlushM, ~StallM, PP1E, PP1M);
flopenrc #(XLEN*2) PP2Reg(clk, reset, FlushM, ~StallM, PP2E, PP2M);
flopenrc #(XLEN*2) PP3Reg(clk, reset, FlushM, ~StallM, PP3E, PP3M);
flopenrc #(XLEN*2) PP4Reg(clk, reset, FlushM, ~StallM, PP4E, PP4M);

assign ProdM = PP1M + PP2M + PP3M + PP4M;
```

因此，現有 multiplier：
- 接收兩個 XLEN-bit operands。
- 使用 partial products 處理一般整數乘法。
- 在 E stage 計算 partial products。
- 在 M stage 暫存並加總 partial products。
- 輸出 2 × XLEN-bit product。

它不是八組 signed INT8 multiplication 的 dot-product unit，也沒有 Xqmac8 所需的第三個 accumulator operand。

#### 4. MDU Integration

`src/mdu/mdu.sv`：

```systemverilog
mul #(P.XLEN) mul(
    .clk, .reset, .StallM, .FlushM,
    .ForwardedSrcAE, .ForwardedSrcBE,
    .Funct3E, .ProdM
);
```

MDU 透過 `Funct3M` 選擇乘法結果：

```systemverilog
case (Funct3M)
  3'b000: PrelimResultM = ProdM[P.XLEN-1:0];
  3'b001: PrelimResultM = ProdM[P.XLEN*2-1:P.XLEN];
  3'b010: PrelimResultM = ProdM[P.XLEN*2-1:P.XLEN];
  3'b011: PrelimResultM = ProdM[P.XLEN*2-1:P.XLEN];
  ...
endcase
```

最後經過 `MDUResultM` 與 `MDUResultW` pipeline，輸出給 Writeback。

#### 5. Xqmac8 Integration Analysis

Xqmac8 的運算：

```text
rd = rs3 + sum(i=0..7,
    signed(rs1[i*8 +:8]) * signed(rs2[i*8 +:8]))
```

現有 multiplier 雖然具有乘法運算硬體，但其 operand、運算結構及 pipeline 都是為一般 XLEN-bit multiplication 設計。

不建議直接將 Xqmac8 當成既有 MDU multiplier 的另一種 `Funct3`：
- 現有 multiplier 只有兩個 operands。
- Xqmac8 需要三個 source operands。
- 現有 partial-product architecture 並非八個獨立 INT8 lane 的 dot product。
- 現有 MDU result selection 以 `Funct3M` 區分乘除法結果，不能直接表達 Xqmac8 的 R4-type semantics。

**Possible Xqmac8 integration point：**

建議在 IEU Execute datapath 增加獨立的 Xqmac8 execution datapath，接收 forwarding 後的三個 operands，產生 64-bit 結果，再接入適當的 result/writeback pipeline。

這樣可以保留既有 ALU 與 MDU 的運作，不必改變標準 MUL/DIV semantics。

**需要修改的檔案（依目前已確認的架構）：**

| 檔案 | 修改目的 |
|---|---|
| `src/ieu/alu.sv` | 不一定需要修改；Xqmac8 可採獨立 execution datapath |
| `src/mdu/mul.sv` | 不建議直接修改既有 multiplier 來承載 Xqmac8 |
| `src/ieu/datapath.sv` | 增加 Xqmac8 execution datapath 與結果選擇 |
| `src/ieu/controller.sv` | 增加 Xqmac8 execution control |
| `src/ieu/ieu.sv` | 視新 datapath 介面增加訊號連接 |

後續仍需在 6.2 確認 Result / Writeback pipeline 的整合方式，再決定是否需要修改 MDU 或其他共用介面。

**結論：**
- ALU：`src/ieu/alu.sv`
- MDU top-level：`src/mdu/mdu.sv`
- Multiplier：`src/mdu/mul.sv`
- Divider：`src/mdu/div.sv`
- Existing multiplier：XLEN-bit multiplication，partial-product architecture，E/M stage pipeline。
- 不存在可直接重用的八路 INT8 dot-product datapath。
- Xqmac8 建議採獨立 execution datapath，整合於 IEU Execute / Result pipeline。
- 6.1 Completed。

### 6.2 Result and Writeback

**要釐清什麼問題**

- Execute result 如何傳遞到 Writeback？
- Result mux 如何選擇不同 execution units 的結果？
- Xqmac8 result 如何進入既有 writeback path？

**怎麼下指令**

```bash
grep -nE 'IEUResultE|IEUResultM|IFResultM|IFResultW|ResultW|resultmuxW' \
    src/ieu/datapath.sv
```

### 6.2 Result and Writeback

**實際結果**

檔案：`src/ieu/datapath.sv`

#### 1. Execute result

```systemverilog
logic [P.XLEN-1:0] ALUResultE, AltResultE, IEUResultE;

mux2 #(P.XLEN) ieuresultmux(
    ALUResultE, AltResultE, ALUResultSrcE, IEUResultE
);
```

Execute stage 的 ALU result 或 alternative result 經過 `ieuresultmux`，形成 `IEUResultE`。

#### 2. Memory-stage result

```systemverilog
logic [P.XLEN-1:0] IEUResultM;

flopenrc #(P.XLEN) IEUResultMReg(
    clk, reset, FlushM, ~StallM, IEUResultE, IEUResultM
);
```

IEU result 從 Execute stage 傳遞到 Memory stage。

```systemverilog
logic [P.XLEN-1:0] IFResultM;

assign IFResultM = IEUResultM;
```

在支援 FPU 的設定下，`IFResultM` 也可能由 `resultmuxM` 選擇 FPU integer result。

#### 3. Writeback result

```systemverilog
logic [P.XLEN-1:0] IFResultW;

flopenrc #(P.XLEN) IFResultWReg(
    clk, reset, FlushW, ~StallW, IFResultM, IFResultW
);
```

接著整合 FCVT integer result：

```systemverilog
mux2 #(P.XLEN) cvtresultmuxW(
    IFResultW, FCvtIntResW, FCvtIntW, IFCvtResultW
);
```

#### 4. Result selection logic

MDU result：

```systemverilog
assign MulDivResultW = MDUResultW;
```

在支援 FPU integer division 的設定下，MDU 與 FPU divider result 會先經過 `divresultmuxW` 選擇。

最終 Writeback mux：

```systemverilog
mux5 #(P.XLEN) resultmuxW(
    IFCvtResultW,
    ReadDataW,
    CSRReadValW,
    MulDivResultW,
    SCResultW,
    ResultSrcW,
    ResultW
);
```

`ResultW` 是最終寫入 Register File 的資料。

`ResultSrcW` 編碼：

| Encoding | Result source |
|---|---|
| `000` | IEU / FPU |
| `001` | Memory |
| `010` | CSR |
| `011` | MDU |
| `100` | Store Conditional |

#### 5. Xqmac8 Integration Analysis

Xqmac8 的結果是 64-bit dot-product accumulation result。

若採用獨立 execution datapath，建議新增 Xqmac8 result pipeline，並在 Writeback 階段增加對應的 result selection。

需要注意：
- 不能直接將 Xqmac8 result 接到 `ALUResultE`，因為這會混用一般 ALU result path。
- 不能直接使用現有 MDU result selection，因為 Xqmac8 不是既有 MDU 的 MUL/DIV operation。
- `resultmuxW` 目前有五個輸入，需要增加 Xqmac8 result source，或重新安排既有 result selection。
- Xqmac8 的結果必須能正確寫回 `rd`，並作為後續指令的 forwarding source。
- RV64 的 `ResultW` 寬度為 64 bits，符合 Xqmac8 的 64-bit result。

**Xqmac8 integration point：**

建議：
1. 在 Execute stage 計算 Xqmac8 result。
2. 增加對應的 pipeline register，傳遞結果至 Writeback stage。
3. 擴充 Writeback result selection，讓 Xqmac8 result 能選入 `ResultW`。
4. 確保 `ResultW` 仍然作為 Register File write data 及既有 forwarding source。

**需要修改的檔案：**

| 檔案 | 修改目的 |
|---|---|
| `src/ieu/datapath.sv` | 增加 Xqmac8 result pipeline 與 Writeback result selection |
| `src/ieu/controller.sv` | 增加 Xqmac8 result source control |
| `src/ieu/ieu.sv` | 視新增訊號調整 Controller / Datapath 介面 |

**結論：**
- Execute result：`IEUResultE`
- Memory-stage result：`IEUResultM` / `IFResultM`
- Writeback result：`IFResultW` / `ResultW`
- Result selection：`resultmuxW`
- Xqmac8 應增加獨立 result path，並整合至 Writeback。
- 6.2 Completed。

---

## 7. Module Integration

### 7.1 IEU Interfaces

**要釐清什麼問題**

- Controller 和 Datapath 如何連接？
- 新增 rs3、第三個 operand、forwarding signals 需要經過哪些 interfaces？

**怎麼下指令**

```bash
sed -n '1,220p' src/ieu/ieu.sv

grep -nE 'Rs1D|Rs2D|ForwardAE|ForwardBE|ForwardedSrcAE|ForwardedSrcBE' \
    src/ieu/ieu.sv
```

### 7.1 IEU Interfaces

**實際結果**

檔案：`src/ieu/ieu.sv`

#### 1. Controller interface

Controller instance：

```systemverilog
controller #(P) c(
    ...
    .StructuralStallD, .LoadStallD, .StoreStallD, .Rs1D, .Rs2D, .Rs2E,
    ...
    .FCvtIntE, .ForwardAE, .ForwardBE, ...
    ...
    .RdW, .RdE, .RdM
);
```

Controller 負責：
- Decode instruction，產生 `Rs1D`、`Rs2D`。
- Pipeline source register address，產生 `Rs2E`。
- 執行 forwarding control，產生 `ForwardAE`、`ForwardBE`。
- 輸出 destination register addresses。

#### 2. Datapath interface

Datapath instance：

```systemverilog
datapath #(P) dp(
    .clk, .reset, .ImmSrcD, .InstrD, .Rs1D, .Rs2D, .Rs2E,
    .StallE, .FlushE, .ForwardAE, .ForwardBE,
    ...
    .ForwardedSrcAE, .ForwardedSrcBE,
    ...
    .CSRReadValW, .MDUResultW, .FIntDivResultW, .RdW
);
```

Datapath 負責：
- Register File read。
- Operand pipeline。
- Forwarding multiplexers。
- ALU execution。
- Result pipeline 與 Writeback。

#### 3. Existing shared signals

`ieu.sv` 內部宣告：

```systemverilog
logic [4:0] Rs1D, Rs2D;
logic [4:0] Rs2E;
logic [1:0] ForwardAE, ForwardBE;
```

Controller 與 Datapath 之間目前共享：

| Signal | Purpose |
|---|---|
| `Rs1D` | Decode-stage source register 1 |
| `Rs2D` | Decode-stage source register 2 |
| `Rs2E` | Execute-stage source register 2 |
| `ForwardAE` | Operand A forwarding selection |
| `ForwardBE` | Operand B forwarding selection |

IEU 另外將 forwarding 後的 operands 輸出：

```systemverilog
output logic [P.XLEN-1:0] ForwardedSrcAE, ForwardedSrcBE;
```

這兩個訊號提供給其他 execution units，例如 MDU。

#### 4. New signals required

Xqmac8 是 R4-type instruction，需要新增第三個 source operand 的訊號傳遞。

| Signal | Direction / Purpose |
|---|---|
| `Rs3D` | Controller → IEU → Datapath |
| `Rs3E` | Controller → IEU → Datapath |
| `ForwardCE` | Controller → IEU → Datapath |
| `ForwardedSrcCE` | Datapath → Xqmac8 execution datapath |

另外：
- `datapath.sv` 需要新增第三個 Register File read data，例如 `R3D`。
- 增加 `R3D → R3E` pipeline register。
- 增加第三個 forwarding mux，產生 `ForwardedSrcCE`。
- `controller.sv` 需要產生 `Rs3D`、`Rs3E`、`ForwardCE`。
- `ieu.sv` 需要連接 Controller 與 Datapath 的新增 signals。

**結論：**
- Controller 與 Datapath 透過 `ieu.sv` 整合。
- 現有介面支援兩個 source operands。
- Xqmac8 需要第三個 source register address、第三組 forwarding control，以及第三個 forwarded operand。
- 需要修改：
  - `src/ieu/controller.sv`
  - `src/ieu/datapath.sv`
  - `src/ieu/ieu.sv`
- 7.1 Completed。

### 7.2 Core Integration

**要釐清什麼問題**

- Core 如何 instantiate IEU？
- 是否有其他 IEU instances？
- 修改 module ports 會影響哪些地方？

**怎麼下指令**

```bash
grep -nE 'ieu|controller|datapath' \
    src/wally/wallypipelinedcore.sv

grep -Rni 'ieu #' src --include='*.sv'
```

### 7.2 Core Integration

**實際結果**

#### 1. Core IEU instance

檔案：`src/wally/wallypipelinedcore.sv`

```systemverilog
// integer execution unit: integer register file, datapath and controller
ieu #(P) ieu(.clk, .reset,
```

Core 透過 `ieu #(P) ieu(...)` instantiate Integer Execution Unit。

#### 2. Other IEU instances

執行：

```bash
grep -Rni 'ieu #' src --include='*.sv'
```

結果：

```text
src/wally/wallypipelinedcore.sv:189: ieu #(P) ieu(.clk, .reset,
```

目前 `src/` 範圍內只有一個 IEU instance。

#### 3. Affected module interfaces

目前架構：

```text
wallypipelinedcore.sv
        │
        ▼
      ieu.sv
        │
        ├── controller.sv
        │
        └── datapath.sv
```

Xqmac8 若只在 IEU 內部增加第三個 operand、forwarding 與 execution datapath，主要修改範圍為：

- `src/ieu/controller.sv`
- `src/ieu/datapath.sv`
- `src/ieu/ieu.sv`

若只修改 `ieu.sv` 的內部 Controller / Datapath connections，不一定需要修改 Core 的 IEU instance。

但若新增訊號需要從 Core 外部輸入或輸出，則必須同步修改：
- `src/ieu/ieu.sv` module ports
- `src/wally/wallypipelinedcore.sv` 的 IEU instance connections

**結論：**
- Core IEU instance：`src/wally/wallypipelinedcore.sv`
- Other IEU instances：目前 `src/` 搜尋範圍內沒有其他 instances。
- Controller / Datapath 都由 IEU 內部 instantiate。
- 若 Xqmac8 維持 IEU 內部實作，Core-level interface 預期不需要修改。
- 7.2 Completed。

---

## 8. Configuration and Instruction Legality

### 8.1 Extension Configuration

**要釐清什麼問題**

- Wally 如何控制 ISA extension enable？
- Xqmac8 是否需要獨立 configuration parameter？
- 未啟用 Xqmac8 時，是否能維持原有行為？

**怎麼下指令**

```bash
grep -RniE 'M_SUPPORTED|A_SUPPORTED|F_SUPPORTED|V_SUPPORTED|ZICSR_SUPPORTED' \
    config src --include='*.sv' --include='*.vh'

sed -n '1,45p' config/shared/parameter-defs.vh
sed -n '135,165p' config/shared/parameter-defs.vh

sed -n '65,105p' src/cvw.sv
sed -n '265,290p' src/cvw.sv

sed -n '25,42p' config/rv64imc/config.vh

```

### 8.1 Extension Configuration

**調查結果**

1. **Configuration mechanism**

   CV-Wally 使用 `config/<configuration>/config.vh` 定義 ISA extension enable parameters。

   例如 `config/rv64imc/config.vh`：

   ```systemverilog
   localparam logic M_SUPPORTED = 1;
   localparam logic ZMMUL_SUPPORTED = 1;
   localparam logic F_SUPPORTED = 0;
   localparam logic ZICSR_SUPPORTED = 0;
   ```

   設定透過以下機制傳遞：

   - `config/<configuration>/config.vh`：定義 extension localparams。
   - `config/shared/parameter-defs.vh`：將 localparams 指派至 `cvw_t P`。
   - `src/cvw.sv`：宣告 `cvw_t` struct fields。
   - RTL modules：透過 `P.<EXTENSION>_SUPPORTED` 取得設定。

2. **Extension parameters**

   以 M extension 為例：

   `src/cvw.sv`：

   ```systemverilog
   logic M_SUPPORTED;
   ```

   `config/shared/parameter-defs.vh`：

   ```systemverilog
   M_SUPPORTED : M_SUPPORTED,
   ```

   `config/rv64imc/config.vh`：

   ```systemverilog
   localparam logic M_SUPPORTED = 1;
   ```

   RTL 使用方式：

   ```systemverilog
   P.M_SUPPORTED
   ```

3. **Proposed Xqmac8 parameter**

   建議新增：

   ```systemverilog
   XQMAC8_SUPPORTED
   ```

   需要修改：

   | File | Modification |
   |---|---|
   | `src/cvw.sv` | 新增 `XQMAC8_SUPPORTED` struct field |
   | `config/shared/parameter-defs.vh` | 新增 parameter mapping |
   | `config/rv64imc/config.vh` | 設定 Xqmac8 enable |
   | 其他 configurations | 設定預設值 `0` |
   | `src/ieu/controller.sv` | 使用 `P.XQMAC8_SUPPORTED` 控制 Xqmac8 decode |

4. **Disabled behavior**

   當 `P.XQMAC8_SUPPORTED = 0`：

   - Decoder 不接受 Xqmac8 encoding。
   - Xqmac8 應維持 illegal instruction 行為。
   - 不應影響原有指令 decode、ALU、MDU 與 writeback。

**結論**

CV-Wally 已有完整的 ISA extension configuration 機制。Xqmac8 可以沿用既有的 `cvw_t` parameter system，不需要建立獨立設定機制。

新增 `XQMAC8_SUPPORTED` 後，即可透過不同 configuration 控制 Xqmac8 是否啟用。

**狀態：Completed（調查完成，尚未修改 RTL）。**

---

## 9. Verification Infrastructure

### 9.1 RTL Simulation

**要釐清什麼問題**

- CV-Wally 使用什麼方式執行 RTL simulation？
- Testbench 如何載入 ELF 或 memory image？
- 如何取得執行結果？

**怎麼下指令**

```bash
find . -maxdepth 3 -type d \
    \( -iname '*test*' -o -iname '*bench*' \) -print

find . -maxdepth 3 -type f \
    \( -name '*.do' -o -name '*.sh' -o -name 'Makefile' \) -print

echo "===== Simulation Makefile ====="
sed -n '1,220p' sim/Makefile

echo "===== Verilator Makefile ====="
sed -n '1,220p' sim/verilator/Makefile

echo "===== Testbench Makefile ====="
sed -n '1,180p' testbench/Makefile

echo "===== Questa Run ====="
sed -n '1,180p' sim/questa/wally-run.do

echo "===== Testbench Top ====="
sed -n '1,240p' testbench/testbench.sv

echo "===== Memory Loading ====="
grep -RniE 'memfile|readmemh|memfilename|loadmem|TEST=' \
    testbench sim/verilator --include='*.sv' --include='*.c'

echo "===== Test Result ====="
grep -RniE 'tohost|TEST.*PASS|TEST.*FAIL|pass|fail|signature|finish' \
    testbench --include='*.sv'
```

### 9.1 RTL Simulation

#### 1. Simulation Architecture

CV-Wally 提供以 `wsim` 為入口的 RTL simulation 流程，底層支援 Verilator、Questa 等 simulator。

Verilator 的 `sim/verilator/Makefile`：

```makefile
TESTBENCH  ?= testbench

SOURCES = ${WALLY}/src/cvw.sv ${WALLY}/testbench/${TESTBENCH}.sv ${WALLY}/testbench/common/*.sv \
          ${WALLY}/src/*/*.sv ${WALLY}/src/*/*/*.sv

compile:
	verilator \
	--Mdir $(WORKDIR) -o V${TESTBENCH} \
	--binary -j $(JOBS) \
	--top-module ${TESTBENCH} \
	$(SOURCES)
```

可確認：
- 預設 top module 為 `testbench`。
- Testbench source 為 `testbench/testbench.sv`。
- 共用 testbench modules 位於 `testbench/common/`。
- Verilator 會將 RTL 編譯成可執行的 simulation binary。

Questa 則透過 `sim/questa/wally-run.do` 執行已編譯的 design：

```tcl
vsim -lib ${WKDIR} testbenchopt +TEST=${TESTSUITE} {*}${PlusArgs} -fatal 7 {*}${SVLib} -suppress 3829 ${CoverageVsimArg}

run -all
```

#### 2. ELF Loading and Memory Initialization

`testbench/testbench.sv` 接受以下 runtime arguments：

```systemverilog
string TEST, ElfFile, ElfList;

if (!$value$plusargs("TEST=%s", TEST))
  TEST = "none";

if (!$value$plusargs("ElfFile=%s", ElfFile))
  ElfFile = "none";

if (!$value$plusargs("ElfList=%s", ElfList))
  ElfList = "none";
```

支援兩種 ELF 載入方式：

- `+ElfFile=<elf>`：執行單一 ELF。
- `+ElfList=<listfile>`：依照清單逐一執行多個 ELF。

Testbench 會讀取 ELF header，檢查 ELF 的 XLEN 是否符合 DUT：

```systemverilog
readBytes = $fread(header, elfFD);

if (header[4] == 1 & integer'(P.XLEN) == 64)
  $display("Error: You can not run a 32 bit elf ...");
else if (header[4] == 2 & integer'(P.XLEN) == 32)
  $display("Error: You can not run a 64 bit elf ...");
```

在 `STATE_LOAD_MEMORIES` 之前，testbench 會建立對應的 memory image：

```systemverilog
memfilename = {elffilename, ".memfile"};

if ($system({"make -s -f ", WALLY_DIR,
             "/testbench/Makefile WALLY=", WALLY_DIR,
             " ", memfilename, " ", ProgramAddrMapFile}) != 0)
  $display("Error: Could not build ...");
```

`testbench/Makefile` 定義 ELF 轉換規則：

```makefile
%.memfile: %
	elf2hex $< $@.tmp && mv $@.tmp $@
```

因此 ELF 會先透過 `elf2hex` 轉換成 `.memfile`，再交給 testbench 載入。

一般 memory initialization 使用：

```systemverilog
$readmemh(memfilename, dut.uncoregen.uncore.ram.ram.memory.ram.RAM);
```

若使用 DTIM，則有對應的載入路徑：

```systemverilog
$readmemh(memfilename, dut.core.lsu.dtim.dtim.ram.ram.RAM);
```

部分 memory configuration 則使用 `$fread` 載入 binary image。

#### 3. Program Symbols

Testbench 同時透過：

```makefile
%.objdump.addr %.objdump.lab: % $(WALLY)/bin/extractFunctionRadix.sh
	extractFunctionRadix.sh $< ...
```

產生 ELF symbol address 與 label map。

在 testbench 中：

```systemverilog
findSymbols(ProgramAddrMapFile, ProgramLabelMapFile,
            tohost_addr, begin_signature_addr);
```

`findSymbols()` 會搜尋 `tohost` 與 `begin_signature` 等 symbol。

這讓 testbench 不需要將測試程式的結果回報位址硬編碼在 RTL 中。

#### 4. Test Result Detection

`testbench/testbench.sv` 定義：

```systemverilog
logic [31:0] TohostValue;
```

其註解明確定義：

```systemverilog
// 1 = pass, (code << 1) | 1 = fail, 0 = never written
```

Testbench 監測 DUT 是否對 `tohost` 位址執行 store：

```systemverilog
assign TohostStore =
    (dut.core.lsu.IEUAdrM == tohost_addr & tohost_addr != 0)
    & (InstrMName == "SW" | InstrMName == "SD");

assign TohostWrite = TohostStore & ~HtifPutchar;
```

取得測試結果：

```systemverilog
else if (TohostWrite)
  TohostValue <= dut.core.WriteDataM[31:0];
```

判斷結果：

```systemverilog
if (TohostValue == 1)
  $display("%s succeeded. Brilliant!!!", elffilename);
else begin
  if (TohostValue == 0)
    $display("Error: halted without reporting a result to tohost");
  else
    $display("Error: tohost = %0d (test exit code %0d)",
             TohostValue, TohostValue >> 1);

  $display("%s failed.", elffilename);
end
```

全部測試結束後：

```systemverilog
if (totalerrors == 0)
  $display("SUCCESS! All tests ran without failures.");
else
  $display("FAIL: %d test programs had errors", totalerrors);
```

因此 CV-Wally 的標準測試結果判斷方式為：

| `tohost` value | 意義 |
|---|---|
| `1` | PASS |
| `(exit code << 1) \| 1` | FAIL |
| `0` | 未回報結果；若程式已停止則視為 FAIL |

#### 5. Conclusion

CV-Wally 的 RTL simulation infrastructure 已具備自訂指令驗證所需的基本能力：

1. 透過 `wsim` 選擇 simulator 與測試程式。
2. 將 ELF 轉換成 `.memfile`。
3. 由 testbench 將 memory image 載入 DUT 的記憶體。
4. 透過 ELF symbol map 定位測試程式的 `tohost`。
5. 透過 `tohost` store 判斷 PASS / FAIL。

對 Xqmac8 而言，可以沿用既有 infrastructure，不需要另外建立 RTL testbench 或 ELF loading mechanism。

預計新增 Xqmac8 assembly/C test cases，透過既有 `wsim` 流程執行，並利用 `tohost` 回報測試結果。

**調查範圍：**
- `sim/Makefile`
- `sim/verilator/Makefile`
- `sim/questa/wally-run.do`
- `testbench/Makefile`
- `testbench/testbench.sv`

### 9.2 Xqmac8 Test Cases

**要釐清什麼問題**

- 如何獨立測試 Xqmac8？
- 如何測試第三個 operand 的 forwarding？
- 如何測試 hazard？
- 如何確認原有指令沒有受到影響？

**怎麼下指令**

```bash
find testbench -type f 2>/dev/null | head -80
find . -type f \( -iname '*riscv*' -o -iname '*instruction*' \) | head -80

echo "===== Test Directory Structure ====="
find tests -maxdepth 3 -type d | sort | head -100

echo "===== Existing Assembly Tests ====="
find tests examples -type f \
    \( -name '*.S' -o -name '*.s' -o -name '*.c' \) \
    | head -100

echo "===== Custom Tests ====="
find tests/custom -maxdepth 3 -type f 2>/dev/null | head -100

echo "===== Test Execution References ====="
grep -RniE 'wsim|ElfFile|ElfList|TESTSUITE|riscv-arch-test' \
    tests/custom examples/C --include='Makefile' --include='*.mk' \
    --include='*.sh' 2>/dev/null | head -80

```

### 9.2 Xqmac8 Test Cases

**要釐清什麼問題**

- 如何獨立測試 Xqmac8？
- 如何測試第三個 operand 的 forwarding？
- 如何測試 hazard？
- 如何確認原有指令沒有受到影響？

**調查結果**

#### 1. CV-Wally 既有測試組織

測試目錄調查結果：

- `tests/coverage64gc/`、`tests/coverage32imc/`、`tests/coverage32gc/`：包含 RISC-V assembly coverage tests。
- `tests/custom/`：包含 CRT0、SPI、LPDDR 等自訂平台測試。
- `examples/C/`：包含獨立 C/assembly 範例及 regression tests。

`tests/coverage64gc/Makefile` 提供 assembly test 的建置流程：

1. `.S` 經 GCC preprocessing 產生 `.s`。
2. GNU assembler 產生 `.o`。
3. GCC linker 產生 `.elf`。
4. `objdump` 產生反組譯檔。
5. `elf2hex` 產生 `.memfile`。

這套流程可以作為未來整合 assembly test 的參考。

#### 2. 專案既有 MULW Regression Test

`examples/C/rv64imc_mulw_test/` 是本專案自行建立的 regression test，並非 CV-Wally 官方測試。

建立目的：驗證 IMC configuration 下，`legalcheck2` 對 MULW 的錯誤判斷及修正結果。

其測試流程：

- `mulw_test.cc`：測試程式。
- `crt_minimal.S`：初始化 stack、清除 BSS，然後呼叫 `main()`。
- `minimal.ld`：獨立 linker script。
- `Makefile`：使用 `rv64imc/lp64` 編譯並產生 ELF。
- `run_test.sh`：切換原始與修正後的 `controller.sv`，分別執行 Verilator simulation，檢查預期結果。

這個測試提供了可重用的專案自訂 regression test 模式：

- 獨立 bare-metal ELF。
- 最小化 startup 與 linker script。
- 使用 `wsim rv64imc <ELF> --sim verilator` 執行。
- 透過模擬輸出判斷 PASS/FAIL。

#### 3. Xqmac8 測試規劃

建議沿用 `examples/C/rv64imc_mulw_test/` 的獨立 ELF regression test 架構，建立 Xqmac8 專用測試目錄。

測試分成以下幾類：

| 測試類別 | 測試內容 |
|---|---|
| Arithmetic | signed INT8 lane multiplication、正負數、邊界值、rs3 accumulator、64-bit 結果 |
| Operand independence | 確認 rd 是 destination only，累加值來自 rs3，而非舊 rd |
| Forwarding | 分別測試 rs1、rs2、rs3 的相鄰指令相依 |
| Hazard | 測試 load→Xqmac8 的三個 source dependency |
| Writeback | 測試 Xqmac8 結果被後續指令立即使用 |
| Regression | 確認 ADD、MUL、LOAD、STORE、branch 等既有指令正常 |
| Illegal instruction | XQMAC8 extension 關閉時，確認指令被判定為 illegal |

其中 forwarding 測試必須涵蓋 rs3，因為 Xqmac8 新增了第三個 source operand；hazard 測試也必須涵蓋三個 source register。

**結論**

CV-Wally 已具備執行獨立 bare-metal ELF regression test 的基礎設施。本專案也已有自行建立 regression test 的經驗。

Xqmac8 初期不需要修改 RTL testbench infrastructure，可以先沿用既有 MULW regression test 的架構建立獨立測試程式。測試通過後，再執行既有 RV64IMC 測試作為 regression。

以上是測試規劃，並不代表目前 repository 已經存在這些 Xqmac8 測試案例。

---

## 10. Final Investigation Summary

所有項目完成後，整理調查結果與預計修改的 RTL 檔案。

| No. | Investigation Item | Status | Required RTL Changes |
|---|---|---|---|
| 1 | Register File | Completed | `src/ieu/regfile.sv`：新增第三個 read port；`src/ieu/datapath.sv`：連接 Rs3D 與 R3D。 |
| 2 | Instruction Decode | Completed | `src/ieu/controller.sv`：新增 Rs3D、Funct2D 欄位解析；加入 CUSTOM-0 / Xqmac8 合法指令判斷，並依 funct3、funct2 驗證 encoding。 |
| 3 | Operand Pipeline | Completed | `src/ieu/controller.sv`：新增 Rs3D → Rs3E address pipeline；`src/ieu/datapath.sv`：新增 R3D → R3E data pipeline。 |
| 4 | Forwarding | Completed | `src/ieu/controller.sv`：新增 ForwardCE；`src/ieu/datapath.sv`：新增第三個 forwarding mux 與 ForwardedSrcCE；`src/ieu/ieu.sv`：連接新增訊號。 |
| 5 | Hazard Detection | Completed | `src/ieu/controller.sv`：將 Xqmac8 的 Rs3D 納入 MatchDE，並以 Xqmac8 decode 訊號限定 source matching。`src/hazard/hazard.sv` 與 `src/wally/wallypipelinedcore.sv` 預期不需要修改。 |
| 6 | Execution Unit | Completed | `src/ieu/datapath.sv`：新增獨立 Xqmac8 execution datapath，接收三個 forwarded operands，執行八組 signed INT8 multiplication 與 64-bit accumulation。`src/ieu/controller.sv`：新增 execution control。 |
| 7 | Result / Writeback | Completed | `src/ieu/datapath.sv`：整合 Xqmac8 execution result、result pipeline 與 Writeback result selection，確保結果能寫回 rd，並支援後續指令 forwarding。 |
| 8 | Module Integration | Completed | `src/ieu/ieu.sv`：連接 Controller、Datapath 的 Rs3、ForwardCE、ForwardedSrcCE 等訊號。若維持 IEU 內部整合，`src/wally/wallypipelinedcore.sv` 預期不需要修改。 |
| 9 | Configuration | Completed | `src/cvw.sv`、`config/shared/parameter-defs.vh`、`config/rv64imc/config.vh`：新增 XQMAC8_SUPPORTED parameter；其他 configurations 設定為 disabled；`src/ieu/controller.sv`：依 parameter 控制 decode。 |
| 10 | Verification | Completed | 預計新增 Xqmac8 bare-metal regression tests，沿用既有 `wsim`、ELF loading 與 `tohost` PASS/FAIL 機制。不需要先修改 RTL testbench infrastructure。 |

### Investigation Conclusion

目前已確認 Xqmac8 需要的主要修改集中在 IEU：

1. Register File：由兩個 read ports 擴充為三個。
2. Controller：處理 R4-type instruction decode、第三個 source register、forwarding 與 hazard detection。
3. Datapath：新增第三個 operand pipeline、forwarding path 與 Xqmac8 execution datapath。
4. Result / Writeback：讓 Xqmac8 結果進入既有結果傳遞與寫回流程。
5. IEU：整合 Controller 與 Datapath 的新增介面。
6. Configuration：新增 XQMAC8_SUPPORTED。
7. Verification：沿用現有 CV-Wally bare-metal ELF regression infrastructure。

### Expected RTL Modification Scope

主要修改檔案：

```text
src/cvw.sv
config/shared/parameter-defs.vh
config/rv64imc/config.vh

src/ieu/regfile.sv
src/ieu/controller.sv
src/ieu/datapath.sv
src/ieu/ieu.sv
```

預期不需要修改：

```text
src/hazard/hazard.sv
src/wally/wallypipelinedcore.sv
src/mdu/mul.sv
src/mdu/mdu.sv
src/ieu/alu.sv
```

以上是依照目前 source code investigation 得出的預期修改範圍。實作過程若發現既有介面無法滿足需求，再依實際情況調整。

**注意：Investigation Completed 不代表 RTL Implementation Completed。**