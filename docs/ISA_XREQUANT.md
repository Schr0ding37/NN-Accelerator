

# XREQUANT ISA Specification


## 1. Overview


XREQUANT is a custom RISC-V instruction designed to accelerate
TensorFlow Lite Micro (TFLM) INT8 per-channel requantization.


The instruction implements the behavior of:


```cpp
int32_t MultiplyByQuantizedMultiplier(
    int32_t x,
    int32_t quantized_multiplier,
    int shift);
```


The instruction is designed for the RV64IMC architecture and uses
the CUSTOM-0 opcode space.


Unlike the previous implementation, XREQUANT targets the **int32_t
overload**, not the int64_t overload.


## 2. Instruction Format


### 2.1 Assembly Syntax


```asm
xrequant rd, rs1, rs2, rs3
```


### 2.2 Instruction Encoding


| Field | Value | Description |
|---|---|---|
| opcode | `0x0B` | CUSTOM-0 |
| funct3 | `0b000` | XREQUANT |
| funct2 | `0b01` | XREQUANT operation |
| format | R4-type | Four register operands |


GNU assembler encoding:


```asm
.insn r4 0x0B, 0, 1, rd, rs1, rs2, rs3
```


Spike decoder constants:


```cpp
#define MATCH_XREQUANT 0x0200000B
#define MASK_XREQUANT  0x0600707F
```


### 2.3 Encoding Compatibility


| Instruction | funct2 | funct3 | opcode |
|---|---|---|---|
| XQMAC8 | `00` | `000` | `0x0B` |
| XREQUANT | `01` | `000` | `0x0B` |


XREQUANT and XQMAC8 use different funct2 values and therefore
have distinct instruction encodings.


## 3. Operand Definition


| Operand | Width | Signedness | Description |
|---|---:|---|---|
| `rs1` | 32 bits | Signed | Input accumulator |
| `rs2` | 32 bits | Signed | Quantized multiplier |
| `rs3` | 32 bits | Signed | Quantization shift |
| `rd` | 32 bits | Signed | Requantized output |


Although the architectural registers are 64 bits on RV64,
XREQUANT uses only the lower 32 bits of each source register.


The 32-bit signed result is sign-extended to XLEN when written
to the destination register.


## 4. Functional Specification


### 4.1 Mathematical Operation


XREQUANT performs:


\[
rd = MultiplyByQuantizedMultiplier(rs1, rs2, rs3)
\]


where:


- \(x = signed(rs1[31:0])\)
- \(Q = signed(rs2[31:0])\)
- \(s = signed(rs3[31:0])\)


The operation must match the TFLM `int32_t` overload.


### 4.2 Supported Rounding Modes


TFLM provides two implementations controlled by
`TFLITE_SINGLE_ROUNDING`.


XREQUANT must implement the same mode used when compiling TFLM.


#### Mode A: Double-Rounding


Selected when `TFLITE_SINGLE_ROUNDING` is disabled.


First, calculate the shift amounts:


\[
L = \max(s,0)
\]


\[
R = \max(-s,0)
\]


Then calculate:


\[
x' = x \times 2^L
\]


Next, perform Saturating Rounding Doubling High Multiply:


\[
h = SRDHM(x',Q)
\]


Finally:


\[
result = RDBPOT(h,R)
\]


Where:


- `SRDHM` follows gemmlowp's
  `SaturatingRoundingDoublingHighMul`.
- `RDBPOT` follows gemmlowp's
  `RoundingDivideByPOT`.


These operations must follow gemmlowp rounding semantics.
They must not be replaced by a generic multiply, rounding
addition, and arithmetic right shift.


#### Mode B: Single-Rounding


Selected when `TFLITE_SINGLE_ROUNDING` is enabled.


Calculate:


\[
T = 31-s
\]


\[
round = 2^{T-1}
\]


\[
result =
(x \times Q + round) \gg T
\]


The multiplication and rounding addition use signed 64-bit
intermediate arithmetic, followed by arithmetic right shift.


## 5. Input Constraints


The supported input constraints are:


| Parameter | Constraint |
|---|---|
| \(x\) | Signed 32-bit integer |
| \(Q\) | \(0 \leq Q \leq 2^{31}-1\) |
| \(s\) | \(-31 \leq s \leq 30\) |
| Result | Must fit in signed 32-bit integer |


The quantization multiplier is non-negative.


The shift range above is the instruction's supported domain.
The implementation must also respect the arithmetic assumptions
of the selected TFLM rounding mode.


## 6. Architectural Semantics


```text
xrequant rd, rs1, rs2, rs3


x = signed(rs1[31:0])
Q = signed(rs2[31:0])
s = signed(rs3[31:0])


result = TFLM_MultiplyByQuantizedMultiplier(x, Q, s)


rd = sign_extend(result)
```


### 6.1 Register Behavior


- `rs1`, `rs2`, and `rs3` are read-only source operands.
- `rd` is an independent destination operand.
- The instruction does not modify any source register.
- The result is sign-extended to 64 bits on RV64.


### 6.2 Exception and Illegal Input Behavior


The instruction is defined for inputs satisfying Section 5.


Behavior for inputs outside the supported domain is
implementation-defined and is not required to match TFLM.


## 7. Software Interface


The corresponding C/C++ wrapper is:


```cpp
static inline int32_t xrequant(
    int32_t x,
    int32_t quantized_multiplier,
    int32_t shift) {


  int64_t result;


  asm volatile (
      ".insn r4 0x0B, 0, 1, %0, %1, %2, %3"
      : "=&r"(result)
      : "r"(static_cast<int64_t>(x)),
        "r"(static_cast<int64_t>(quantized_multiplier)),
        "r"(static_cast<int64_t>(shift))
  );


  return static_cast<int32_t>(result);
}
```


The output constraint uses an independent destination register.
The accumulator is not tied to the destination.


## 8. Spike Implementation Configuration


The Spike implementation must use the same rounding mode
as the TFLM build.


| TFLM configuration | Spike configuration |
|---|---|
| `TFLITE_SINGLE_ROUNDING` disabled | `XREQUANT_SINGLE_ROUNDING` undefined |
| `TFLITE_SINGLE_ROUNDING` enabled | `XREQUANT_SINGLE_ROUNDING` defined |


The Spike implementation must not use the Q31-to-Q15
reduction algorithm from the `int64_t` overload.


## 9. Verification Requirements


Before integrating XREQUANT into the complete inference
workload, verify the instruction against the software reference.


For every test case:


```cpp
int32_t sw_result = MultiplyByQuantizedMultiplier(
    x, quantized_multiplier, shift);


int32_t hw_result = xrequant(
    x, quantized_multiplier, shift);
```


The verification condition is:


```cpp
assert(sw_result == hw_result);
```


Test cases should cover:


- Positive and negative accumulator values.
- Zero accumulator.
- Positive and negative shifts.
- Shift boundary values.
- Small and large quantized multipliers.
- Rounding boundary cases.
- Positive and negative output values.


After all unit tests pass, integrate XREQUANT into
the INT8 `ConvPerChannel` implementation and compare
the resulting output tensor against the X1.3 baseline.


## 10. Design Constraints


1. XREQUANT implements the TFLM `int32_t` overload.
2. XREQUANT must not use the `int64_t` Q31-to-Q15 algorithm.
3. Rounding behavior must match the active TFLM build configuration.
4. The destination register must be independent of source operands.
5. The output must be sign-extended to RV64 XLEN.
6. XREQUANT must preserve the original software result exactly
   for all supported input combinations.



