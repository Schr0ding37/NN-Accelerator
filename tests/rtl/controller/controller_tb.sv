// ============================================================
// Controller RTL Unit Test
// ============================================================

package test_config;
  import cvw::*;

  // Load the existing RV64IMC configuration.
  `include "config.vh"
  `include "parameter-defs.vh"
endpackage


module controller_tb;

  import test_config::*;

  // ----------------------------------------------------------
  // Clock and reset
  // ----------------------------------------------------------

  logic clk;
  logic reset;

  initial clk = 1'b0;
  always #5 clk = ~clk;

  // ----------------------------------------------------------
  // Controller inputs
  // ----------------------------------------------------------

  logic        StallD;
  logic        FlushD;
  logic [31:0] InstrD;
  logic [1:0]  STATUS_FS;
  logic [3:0]  ENVCFG_CBE;
  logic        IllegalIEUFPUInstrD;

  logic        StallE;
  logic        FlushE;
  logic [1:0]  FlagsE;
  logic        FWriteIntE;
  logic        FCvtIntE;

  logic        StallM;
  logic        FlushM;

  logic        StallW;
  logic        FlushW;

  // ----------------------------------------------------------
  // Controller outputs under test
  // ----------------------------------------------------------

  logic       IllegalBaseInstrD;
  logic [4:0] Rs3D;
  logic [4:0] Rs3E;

  logic       RegWriteW;
  logic [2:0] ResultSrcW;

  logic [1:0] ForwardCE;
  logic [4:0] RdM, RdW;

  logic StructuralStallD;
  logic LoadStallD;
  logic StoreStallD;

  // ----------------------------------------------------------
  // DUT
  //
  // Only the ports needed by this test are connected.
  // Other outputs are intentionally left unconnected.
  // ----------------------------------------------------------

  controller #(.P(P)) dut (
    .clk,
    .reset,

    .StallD,
    .FlushD,
    .InstrD,
    .STATUS_FS,
    .ENVCFG_CBE,
    .IllegalIEUFPUInstrD,

    .IllegalBaseInstrD,
    .Rs3D,
    .Rs3E,

    .StructuralStallD,
    .LoadStallD,
    .StoreStallD,

    .ForwardCE,
    .RdM,
    .RdW,

    .StallE,
    .FlushE,
    .FlagsE,
    .FWriteIntE,
    .FCvtIntE,

    .StallM,
    .FlushM,

    .StallW,
    .FlushW,

    .RegWriteW,
    .ResultSrcW
  );

  // ----------------------------------------------------------
  // Test utilities
  // ----------------------------------------------------------

  integer test_count;

  task automatic check(
    input logic condition,
    input string test_name
  );
    begin
      test_count = test_count + 1;

      if (condition !== 1'b1) begin
        $display("FAIL: %s", test_name);
        $fatal(1);
      end

      $display("PASS: %s", test_name);
    end
  endtask


  // Encode Xqmac8 R4-type instruction.
  function automatic logic [31:0] encode_xqmac8(
    input logic [4:0] rd,
    input logic [4:0] rs1,
    input logic [4:0] rs2,
    input logic [4:0] rs3,
    input logic [2:0] funct3,
    input logic [1:0] funct2
  );
    encode_xqmac8 = {
      rs3,
      funct2,
      rs2,
      rs1,
      funct3,
      rd,
      7'b0001011
    };
  endfunction

  function automatic logic [31:0] encode_lw(
      input logic [4:0] rd,
      input logic [4:0] rs1
  );
      encode_lw = {
          12'b0,
          rs1,
          3'b010,
          rd,
          7'b0000011
      };
  endfunction


  function automatic logic [31:0] encode_mul(
      input logic [4:0] rd,
      input logic [4:0] rs1,
      input logic [4:0] rs2
  );
      encode_mul = {
          7'b0000001,
          rs2,
          rs1,
          3'b000,
          rd,
          7'b0110011
      };
  endfunction


  // Advance one rising clock edge.
  task automatic tick;
    begin
      @(posedge clk);
      #1;
    end
  endtask


  // ----------------------------------------------------------
  // Test sequence
  // ----------------------------------------------------------

  initial begin
    test_count = 0;

    // Default inputs
    reset               = 1'b1;

    StallD              = 1'b0;
    FlushD              = 1'b0;
    InstrD              = 32'b0;
    STATUS_FS           = 2'b0;
    ENVCFG_CBE          = 4'b0;
    IllegalIEUFPUInstrD = 1'b0;

    StallE              = 1'b0;
    FlushE              = 1'b0;
    FlagsE              = 2'b0;
    FWriteIntE          = 1'b0;
    FCvtIntE            = 1'b0;

    StallM              = 1'b0;
    FlushM              = 1'b0;

    StallW              = 1'b0;
    FlushW              = 1'b0;

    // Reset pipeline registers.
    repeat (2) tick();
    reset = 1'b0;
    #1;

    // --------------------------------------------------------
    // Test 1: Legal Xqmac8 decode
    // --------------------------------------------------------

    InstrD = encode_xqmac8(
      5'd10,       // rd
      5'd11,       // rs1
      5'd12,       // rs2
      5'd13,       // rs3
      3'b000,      // funct3
      2'b00        // funct2
    );

    #1;

    check(
      IllegalBaseInstrD == 1'b0,
      "Legal Xqmac8 is not illegal"
    );

    // --------------------------------------------------------
    // Test 2: Rs3D extraction
    // --------------------------------------------------------

    check(
      Rs3D == 5'd13,
      "Rs3D extracts InstrD[31:27]"
    );

    // --------------------------------------------------------
    // Test 3: Wrong funct3
    // --------------------------------------------------------

    InstrD = encode_xqmac8(
      5'd10,
      5'd11,
      5'd12,
      5'd13,
      3'b001,      // Invalid funct3
      2'b00
    );

    #1;

    check(
      IllegalBaseInstrD == 1'b1,
      "Wrong funct3 is illegal"
    );

    // --------------------------------------------------------
    // Test 4: Wrong funct2
    // --------------------------------------------------------

    InstrD = encode_xqmac8(
      5'd10,
      5'd11,
      5'd12,
      5'd13,
      3'b000,
      2'b01         // Invalid funct2
    );

    #1;

    check(
      IllegalBaseInstrD == 1'b1,
      "Wrong funct2 is illegal"
    );

    // --------------------------------------------------------
    // Test 5: Normal ADDI remains legal
    // --------------------------------------------------------

    // addi x5, x1, 7
    InstrD = {
      12'd7,
      5'd1,
      3'b000,
      5'd5,
      7'b0010011
    };

    #1;

    check(
      IllegalBaseInstrD == 1'b0,
      "Normal ADDI decode remains legal"
    );

    // --------------------------------------------------------
    // Test 6 & 7: Xqmac8 control pipeline
    // --------------------------------------------------------

    // Put a legal Xqmac8 instruction into Decode.
    InstrD = encode_xqmac8(
      5'd10,
      5'd11,
      5'd12,
      5'd13,
      3'b000,
      2'b00
    );

    #1;

    check(
      IllegalBaseInstrD == 1'b0,
      "Xqmac8 is legal before pipeline test"
    );

    // D -> E
    tick();

    // E -> M
    tick();

    // M -> W
    tick();

    check(
      RegWriteW == 1'b1,
      "Xqmac8 RegWrite reaches Writeback"
    );

    check(
      ResultSrcW == 3'b101,
      "Xqmac8 ResultSrc reaches Writeback"
    );

    // ============================================================
    // Rs3E Pipeline Tests
    // ============================================================

    // 9. Normal pipeline update
    InstrD = encode_xqmac8(10, 11, 12, 13, 3'b000, 2'b00);
    StallE = 0;
    FlushE = 0;
    tick();

    check(Rs3E == 13, "Rs3E captures Rs3D");

    // 10. Stall holds previous value
    InstrD = encode_xqmac8(10, 11, 12, 17, 3'b000, 2'b00);
    StallE = 1;
    tick();

    check(Rs3E == 13, "Rs3E holds value during StallE");

    // 11. Normal update after stall
    StallE = 0;
    tick();

    check(Rs3E == 17, "Rs3E updates after StallE");

    // 12. Flush clears Rs3E
    InstrD = encode_xqmac8(10, 11, 12, 21, 3'b000, 2'b00);
    FlushE = 1;
    tick();

    check(Rs3E == 0, "Rs3E clears during FlushE");

    // 13. Normal update after flush
    FlushE = 0;
    tick();

    check(Rs3E == 21, "Rs3E updates after FlushE");

    // 14. Reset clears Rs3E
    reset = 1;
    tick();

    check(Rs3E == 0, "Rs3E clears during reset");

    reset = 0;

        // ============================================================
    // Rs3 Forwarding Tests
    // ============================================================

    // Reset pipeline before forwarding tests.
    reset = 1'b1;
    tick();
    reset = 1'b0;
    StallE = 1'b0;
    FlushE = 1'b0;
    StallM = 1'b0;
    FlushM = 1'b0;
    StallW = 1'b0;
    FlushW = 1'b0;

    // --------------------------------------------------------
    // Test 15: Forward from Memory stage
    // --------------------------------------------------------

    // addi x13, x0, 1
    InstrD = {12'd1, 5'd0, 3'b000, 5'd13, 7'b0010011};
    tick();

    // xqmac8 x10, x11, x12, x13
    InstrD = encode_xqmac8(10, 11, 12, 13, 3'b000, 2'b00);
    #1;

    tick();

    check(
      (ForwardCE == 2'b10) && (RdM == 5'd13),
      "Rs3 forwarding selects Memory stage"
    );

    // --------------------------------------------------------
    // Test 16: Forward from Writeback stage
    // --------------------------------------------------------

    // Hold Xqmac8 in Execute while producer advances M -> W.
    StallE = 1'b1;
    tick();

    check(
      (ForwardCE == 2'b01) && (RdW == 5'd13),
      "Rs3 forwarding selects Writeback stage"
    );

    StallE = 1'b0;

    // --------------------------------------------------------
    // Test 17: Memory stage has priority over Writeback
    // --------------------------------------------------------

    reset = 1'b1;
    tick();
    reset = 1'b0;

    // Producer A: addi x13, x0, 1
    InstrD = {12'd1, 5'd0, 3'b000, 5'd13, 7'b0010011};
    tick();

    // Producer B: addi x13, x0, 2
    InstrD = {12'd2, 5'd0, 3'b000, 5'd13, 7'b0010011};
    tick();

    // Consumer: xqmac8 ..., rs3=x13
    InstrD = encode_xqmac8(10, 11, 12, 13, 3'b000, 2'b00);
    tick();

    check(
      (ForwardCE == 2'b10) &&
      (RdM == 5'd13) &&
      (RdW == 5'd13),
      "Memory forwarding has priority over Writeback"
    );

    // --------------------------------------------------------
    // Test 18: Non-Xqmac8 instruction must not use Rs3 forwarding
    // --------------------------------------------------------

    reset = 1'b1;
    tick();
    reset = 1'b0;

    // Producer: addi x13, x0, 1
    InstrD = {12'd1, 5'd0, 3'b000, 5'd13, 7'b0010011};
    tick();

    // ADDI with InstrD[31:27] = 13.
    // Its immediate is 12'h680, so the upper instruction bits
    // happen to match the producer's destination register.
    InstrD = {12'h680, 5'd0, 3'b000, 5'd5, 7'b0010011};
    tick();

    check(
      ForwardCE == 2'b00,
      "Non-Xqmac8 instruction does not trigger Rs3 forwarding"
    );

        // --------------------------------------------------------
    // Phase 4.4: Rs3 Hazard Detection
    // --------------------------------------------------------

    // Reset pipeline before hazard tests.
    reset = 1'b1;
    tick();
    reset = 1'b0;

    StallE = 1'b0;
    FlushE = 1'b0;
    StallM = 1'b0;
    FlushM = 1'b0;
    StallW = 1'b0;
    FlushW = 1'b0;


    // Test 19:
    // LW x13, 0(x1) -> Xqmac8 rs3=x13
    InstrD = encode_lw(5'd13, 5'd1);
    tick();

    InstrD = encode_xqmac8(
        5'd10, 5'd11, 5'd12, 5'd13,
        3'b000, 2'b00
    );
    #1;

    check(
        LoadStallD == 1'b1,
        "Load followed by Xqmac8 Rs3 dependency triggers LoadStallD"
    );


    // Test 20:
    // MUL x13, x1, x2 -> Xqmac8 rs3=x13
    reset = 1'b1;
    tick();
    reset = 1'b0;

    InstrD = encode_mul(5'd13, 5'd1, 5'd2);
    tick();

    InstrD = encode_xqmac8(
        5'd10, 5'd11, 5'd12, 5'd13,
        3'b000, 2'b00
    );
    #1;

    check(
        StructuralStallD == 1'b1,
        "MDU followed by Xqmac8 Rs3 dependency triggers StructuralStallD"
    );


    // Test 21:
    // LW x13 -> Xqmac8 rs3=x14 (no dependency)
    reset = 1'b1;
    tick();
    reset = 1'b0;

    InstrD = encode_lw(5'd13, 5'd1);
    tick();

    InstrD = encode_xqmac8(
        5'd10, 5'd11, 5'd12, 5'd14,
        3'b000, 2'b00
    );
    #1;

    check(
        LoadStallD == 1'b0,
        "Xqmac8 without Rs3 dependency does not trigger LoadStallD"
    );


    // Test 22:
    // LW x13 -> normal instruction with InstrD[31:27]=13
    reset = 1'b1;
    tick();
    reset = 1'b0;

    InstrD = encode_lw(5'd13, 5'd1);
    tick();

    InstrD = {
        12'h680,
        5'd0,
        3'b000,
        5'd5,
        7'b0010011
    };
    #1;

    check(
        LoadStallD == 1'b0,
        "Normal instruction does not trigger Rs3 hazard detection"
    );


    // Test 23:
    // LW x0 -> Xqmac8 rs3=x0
    reset = 1'b1;
    tick();
    reset = 1'b0;

    InstrD = encode_lw(5'd0, 5'd1);
    tick();

    InstrD = encode_xqmac8(
        5'd10, 5'd11, 5'd12, 5'd0,
        3'b000, 2'b00
    );
    #1;

    check(
        LoadStallD == 1'b0,
        "Rs3=x0 does not trigger LoadStallD"
    );

    // --------------------------------------------------------
    // Summary
    // --------------------------------------------------------

    $display("");
    $display("========================================");
    $display("PASS: Controller tests (%0d checks)", test_count);
    $display("========================================");

    $finish;
  end

endmodule