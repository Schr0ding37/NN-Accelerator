# Experimental Methodology and Results

## 1. Workload

| Item | Description |
|---|---|
| Model | ResNet-18 |
| Framework | TensorFlow Lite for Microcontrollers |
| Quantization | INT8 |
| Target ISA | RV64IMC |
| Hardware | CV-Wally |
| ISA Simulator | Spike |
| Input | Fixed test image |

The same model and input image must be used across all experimental variants.

## 2. Experimental Variants

| Variant | Convolution Kernel | Custom Instructions |
|---|---|---|
| B0 | Original scalar implementation | None |
| B1 | Four-way loop unrolling | None |
| X1 | Four-way loop unrolling with INT8 MAC acceleration | Xqmac8 |
| X2 | X1 with hardware requantization | Xqmac8, Xrequant |

## 3. Evaluation Metrics

### 3.1 Spike

Record:

- Dynamic instruction count.
- Instruction distribution.
- Custom instruction count.
- Custom instruction utilization.
- Functional correctness and inference output.

### 3.2 CV-Wally

Record:

- Retired instruction count.
- Total cycle count.
- CPI.
- Functional correctness and inference output.

### 3.3 Hardware PPA

When synthesis results are available, record:

- Cell area.
- Critical path delay.
- Maximum operating frequency.
- Other relevant synthesis metrics.

## 4. Result Comparison

Use B0 as the original baseline and B1 as the software-optimized baseline.

Report the following comparisons:

| Comparison | Purpose |
|---|---|
| B1 vs B0 | Effect of software optimization |
| X1 vs B1 | Effect of Xqmac8 |
| X2 vs X1 | Effect of Xrequant |
| X1 vs B0 | Overall improvement over original baseline |
| X2 vs B0 | Overall improvement over original baseline |

Dynamic instruction reduction does not necessarily imply proportional cycle reduction. Instruction count, cycle count, and CPI must be analyzed independently.

## 5. Reproducibility Metadata

Every experiment should record:

| Field | Description |
|---|---|
| Variant | B0, B1, X1, or X2 |
| Model SHA256 | Hash of the TFLite model |
| Input SHA256 | Hash of the input image |
| NN-accelerator commit | Main repository revision |
| TFLM commit | TFLM submodule revision |
| CV-Wally commit | CV-Wally submodule revision |
| Spike patch revision | Custom Spike patch version |
| ELF SHA256 | Hash of the executable |
| Compiler flags | Complete compilation options |
| Simulator configuration | Relevant Spike or CV-Wally configuration |

## 6. Result Directory Convention

```text
results/
├── B0/
│   ├── spike/
│   ├── wally/
│   └── metadata/
├── B1/
│   ├── spike/
│   ├── wally/
│   └── metadata/
├── X1/
│   ├── spike/
│   ├── wally/
│   └── metadata/
└── X2/
    ├── spike/
    ├── wally/
    └── metadata/
```

Keep raw simulator outputs and summarized metrics separately where practical.

Do not treat intermediate simulation output as a final result. Record whether each measurement is complete or still in progress.

## 7. Correctness Requirements

All variants must use the same model and input.

Inference outputs must be checked for consistency. Any output difference introduced by a custom instruction or optimization must be investigated and documented.

Performance comparisons are valid only when the tested binaries and configurations are identified.