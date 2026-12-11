# XQMAC8 Specification


## 1. Overview


Xqmac8 is a custom RISC-V instruction designed to accelerate quantized neural-network inference.


The instruction performs eight signed INT8 multiplication operations and adds their sum to an independent 64-bit accumulator source.


Target architecture:
- RV64IMC
- XLEN = 64
- Signed INT8 operands
- 64-bit accumulator
- Non-destructive accumulator source


## 2. Instruction Format


Instruction name:


    xqmac8 rd, rs1, rs2, rs3


Instruction format: R4-type


Bit layout:


    31      27 26  25 24    20 19    15 14  12 11     7 6       0
    +----------+------+--------+--------+------+--------+---------+
    |   rs3    |funct2|  rs2   |  rs1   |funct3|   rd   | opcode  |
    +----------+------+--------+--------+------+--------+---------+


Encoding:
- opcode = CUSTOM-0 = 0x0B
- funct3 = 0b000
- funct2 = 0b00


Instruction encoding:


    MATCH_XQMAC8 = 0x0000000B
    MASK_XQMAC8  = 0x0600707F


## 3. Operand Definition


- rs1 contains eight packed signed INT8 activation values.
- rs2 contains eight packed signed INT8 weight values.
- rs3 contains the initial 64-bit accumulator.
- rd receives the final 64-bit result.


Each packed operand contains eight signed two's-complement INT8 lanes.


    rs1 = {A7, A6, A5, A4, A3, A2, A1, A0}
    rs2 = {W7, W6, W5, W4, W3, W2, W1, W0}


For i = 0..7:


    Ai = sign_extend(rs1[8*i +: 8])
    Wi = sign_extend(rs2[8*i +: 8])


Operand range:


    -128 <= Ai <= 127
    -128 <= Wi <= 127


## 4. Instruction Semantics


Mathematical definition:


    result = X[rs3] + SUM(Ai * Wi), for i = 0 to 7


Pseudocode:


    reg_t a = X[rs1];
    reg_t b = X[rs2];
    reg_t accumulator = X[rs3];


    for (int i = 0; i < 8; i++) {
        int8_t ai = sign_extend(a[8*i +: 8]);
        int8_t wi = sign_extend(b[8*i +: 8]);


        accumulator += (int64_t)ai * (int64_t)wi;
    }


    X[rd] = accumulator;


The instruction reads rs1, rs2, and rs3 as source operands. It writes the result only to rd.


The old value of rd is not an input to the calculation.


## 5. Signedness


All INT8 operands are signed two's-complement integers.


Each INT8 operand is sign-extended before multiplication.


Each multiplication produces a signed integer result.


The multiplication result is accumulated into a 64-bit integer accumulator.


## 6. Accumulator and Overflow Behavior


Accumulator width: 64 bits.


Overflow behavior:
- Arithmetic is performed modulo 2^64.
- Only the lower 64 bits of the final result are retained.
- No saturation is performed.
- No exception is raised due to arithmetic overflow.


## 7. Register Constraints


- rs1: Packed INT8 activation operand.
- rs2: Packed INT8 weight operand.
- rs3: Initial 64-bit accumulator source.
- rd: Independent 64-bit destination.


The instruction does not require rd to equal rs3.


The instruction supports register aliasing between rd and any source register according to normal RISC-V read-before-write semantics. However, the software interface should use a distinct destination register to preserve the non-destructive accumulator design.


## 8. Example


Initial values:


    A = {1, 2, 3, 4, 5, 6, 7, 8}
    W = {1, 1, 1, 1, 1, 1, 1, 1}
    X[rs3] = 100


Execution:


    xqmac8 rd, rs1, rs2, rs3


Calculation:


    result = 100
           + 1*1 + 2*1 + 3*1 + 4*1
           + 5*1 + 6*1 + 7*1 + 8*1


    result = 136


After execution:


    X[rd] = 136
    X[rs3] = 100


The original accumulator source is not modified by the instruction.


## 9. Implementation Scope


Initial implementation targets Spike ISA simulation.


Required implementation:
- Custom R4-type instruction encoding.
- Instruction decoding.
- Signed INT8 multiplication.
- Eight-way multiply-accumulate.
- Independent accumulator source and destination.
- Register write-back.


## 10. Compiler Integration


The software interface uses GNU inline assembly and the RISC-V `.insn r4` directive.


The output operand must be constrained as an early-clobber output (`=&r`) so that the compiler does not allocate it to the same register as an input operand.


## 11. Performance Evaluation


The instruction will be evaluated using:
- Dynamic instruction count.
- Xqmac8 execution count.
- MUL instruction reduction.
- ADD instruction reduction.
- MAC operations per retired instruction.
- Kernel-level performance improvement.
- Output correctness against the reference implementation.

