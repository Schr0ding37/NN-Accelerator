# Profiling Instrumentation


## 1. Motivation


本專案的目標是在 RV64IMC RISC-V processor 上，透過軟體最佳化與自訂 ISA extension 加速量化神經網路 inference。


在完成 B0、B1、X1、X2 等不同版本的設計後，除了確認 inference correctness 之外，還需要進一步回答幾個重要問題：


- 哪些 operator 消耗最多的執行時間？
- 軟體最佳化究竟減少了多少指令？
- Xqmac8 是否有效降低了 convolution 的計算成本？
- 自訂指令帶來的效能提升，是否足以抵銷額外的硬體成本？
- 整體 inference 的瓶頸是否因為硬體加速而轉移到其他 operator？


單純取得整個程式的總執行時間或總指令數，無法充分回答這些問題。


因此，本次 commit 的目的，是建立一套完整且一致的 Profiling Instrumentation，讓後續的效能分析能夠從整體 inference 深入到個別 operator，並且能夠將軟體執行行為與處理器硬體效能連結起來。


---


## 2. Limitations of Existing Profiling


目前已經具備部分 profiling 能力，但仍存在幾項限制。


### 2.1 Insufficient Operator-level Visibility


整體 inference 的 cycle count 與 instruction count，只能反映整個程式的執行成本。


然而，ResNet-18 包含多種不同的運算，例如：


- CONV_2D
- DEPTHWISE_CONV_2D
- ADD
- RELU
- MAX_POOL_2D
- FULLY_CONNECTED


不同 operator 的計算特性與執行成本並不相同。


如果只能觀察整體數據，就無法準確判斷：


- 哪些 operator 是主要效能瓶頸。
- 哪些 operator 最適合導入自訂指令。
- 加速某個 operator 後，是否會使其他 operator 成為新的瓶頸。


因此，需要進一步取得 operator-level profiling data。


### 2.2 Static Instruction Address Cannot Identify Dynamic Operators


透過 assembly symbols 標記 TFLM 的 operator execution boundaries，可以協助確認程式執行位置。


但 TFLM 使用共用的 operator dispatch loop 執行不同 operator。


這代表不同的 operator invocation 可能經過相同的靜態 instruction address。


例如：


- CONV_2D #0
- CONV_2D #1
- CONV_2D #2
- DEPTHWISE_CONV_2D #0


即使它們經過相同的 dispatch code，也代表不同的動態執行工作。


因此，僅依靠靜態 assembly symbols，無法完整識別每一次 operator invocation。


需要額外的 dynamic operator identification，才能將處理器執行期間的統計數據正確歸屬到對應的 operator。


### 2.3 Different Profiling Capabilities Between Simulators


本專案使用兩種不同的執行環境：


**Spike**


主要用於 ISA-level profiling，可以取得 dynamic instruction histogram，分析不同指令類型的使用情況，以及自訂指令的實際使用量。


**CV-Wally / Verilator**


主要用於 microarchitectural profiling，可以取得處理器的 cycle count、retired instruction count，進一步計算 CPI 與 operator execution cost。


兩者觀察的是不同層次的執行行為。


如果沒有統一的 operator identification 與 metadata，即使兩邊都取得 profiling data，也可能無法確認它們是否對應到相同的運算工作。


因此，需要建立跨 simulator 共用的 profiling interface，使兩種環境產生的數據可以互相對照。


---


## 3. Objectives of Profiling Instrumentation


本次 commit 將建立三個相互配合的 profiling 能力。


### 3.1 Inference Result Verification


除了效能數據，還必須確保不同 simulator 與不同硬體版本執行的是相同的 inference workload。


因此，需要統一取得：


- Inference execution status。
- Error stage 與 error code。
- Output tensor size。
- 完整的 INT8 output values。
- Top-1 prediction index。
- Top-1 quantized value。


這些資料可以用來驗證 Spike 與 Verilator 的 inference correctness，也能確保後續效能比較建立在相同的運算結果上。


### 3.2 ISA-level Profiling


透過 Spike 取得程式的動態指令使用情況。


主要分析項目：


- Total dynamic instruction count。
- Instruction histogram。
- Load / Store instruction distribution。
- Integer ALU instruction distribution。
- Multiply instruction distribution。
- Branch instruction distribution。
- Custom instruction utilization。
- 各 operator 的 instruction contribution（在具備可靠的動態識別與統計資料時）。


這些數據可以用來評估軟體最佳化與 ISA extension 對指令執行行為的影響。


例如，Xqmac8 的導入是否有效降低 convolution 所需的指令數量，以及自訂指令在整體 inference 中實際被使用的程度。


### 3.3 Microarchitectural Profiling


透過 CV-Wally / Verilator 取得處理器執行期間的硬體效能數據。


主要分析項目：


- Total cycle count。
- Total retired instruction count。
- Overall CPI。
- Per-operator cycle count。
- Per-operator retired instruction count。
- Per-operator CPI。
- 各 operator 對整體執行成本的貢獻比例。


其中：


\[
CPI = \frac{Total\ Cycles}{Total\ Retired\ Instructions}
\]


透過 operator-level 的 cycle 與 instruction statistics，可以進一步判斷自訂指令是否真正改善了處理器執行效率，而不只是改變了指令組成。


---


## 4. Unified Operator Identification


本次 commit 的核心之一，是讓 Spike 與 Verilator 使用一致的 operator identification。


每個 operator invocation 都必須能夠對應到明確的識別資訊，例如：


- Subgraph ID。
- Operator ID。
- Builtin operator type。
- Invocation sequence。


此外，還需要識別 operator execution 的開始與結束。


如此一來，處理器在執行期間取得的 profiling data，才能正確對應到實際的 TFLM operator。


這項能力也能避免將靜態程式位置誤認為動態 operator identity。


最終，不同 simulator 產生的 profiling data 將使用相同的 operator metadata，讓 ISA-level 與 microarchitectural-level 的結果能夠互相對照。


---


## 5. Expected Profiling Results


完成本次 instrumentation 後，預期能夠取得以下三類結果。


### 5.1 Inference Result


確認不同執行環境與硬體版本的 inference correctness。


```text
Inference Result
================
Status          : PASS
Output Count    : 1000
Top-1 Index     : ...
Top-1 Value     : ...
```


### 5.2 Operator-level Profiling


分析各個 operator 的執行成本。


```text
Operator Profiling
==================


Operator 0: CONV_2D
    Instructions : ...
    Cycles       : ...


Operator 1: DEPTHWISE_CONV_2D
    Instructions : ...
    Cycles       : ...


Operator 2: RELU
    Instructions : ...
    Cycles       : ...


...
```


### 5.3 Overall Performance


評估整體 inference 的執行效率。


```text
Total Performance
=================


Instructions : ...
Cycles       : ...
CPI          : ...
```


以上數值僅為預期輸出格式示意，並非目前已測得的結果。


---


## 6. Impact on Project Evaluation


這次 instrumentation 不只是為了增加 profiling log，而是為後續的架構效能評估建立必要的觀測能力。


完成後，可以從不同層次分析 B0、B1、X1、X2 的差異。


| Evaluation Level | Main Question |
|---|---|
| Inference correctness | 不同版本是否產生一致的 inference output？ |
| ISA-level | 軟體最佳化與自訂指令減少了多少動態指令？ |
| Operator-level | 哪些 operator 對整體執行成本貢獻最大？ |
| Microarchitectural-level | 自訂指令是否真正降低 cycle count？ |
| Overall performance | 最終 inference 是否獲得實際加速？ |


這些數據也能支援後續的硬體成本與效能分析，例如：


- 自訂指令的使用比例。
- Convolution 的指令與 cycle reduction。
- 不同 operator 的效能改善幅度。
- 整體 inference speedup。
- 加速後的新瓶頸。


如此才能完整呈現從 workload characterization、ISA design、software optimization 到 RTL implementation 的設計與評估過程。


---


## 7. Expected Outcome


本次 Profiling Instrumentation 的最終目標，是建立一套跨 Spike 與 CV-Wally / Verilator 的一致性分析基礎。


完成後，專案將不再只能回答：


「整個 inference 執行了多少指令、花了多少 cycles？」


而是能進一步回答：


- 哪個 operator 消耗最多指令？
- 哪個 operator 消耗最多 cycles？
- Xqmac8 實際改善了哪些運算？
- 指令數減少是否轉化成 cycle reduction？
- 硬體加速後，整體 workload 的瓶頸發生了什麼變化？


這些資訊將成為後續 B0、B1、X1、X2 效能比較，以及最終架構設計評估的重要依據。



