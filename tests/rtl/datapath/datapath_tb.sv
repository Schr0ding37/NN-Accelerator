// ============================================================
// Datapath RTL Test
//
// Test scope:
//   Rs3D -> Register File rd3 -> R3D -> R3E
// ============================================================

package datapath_test_config;
  import cvw::*;

  `include "config.vh"
  `include "parameter-defs.vh"
endpackage


module datapath_tb;

  import datapath_test_config::*;

  logic clk;
  logic reset;

  initial clk = 1'b0;
  always #5 clk = ~clk;

  // ----------------------------------------------------------
  // Decode stage
  // ----------------------------------------------------------

  logic [2:0]  ImmSrcD;
  logic [31:0] InstrD;
  logic [4:0]  Rs1D, Rs2D, Rs3D, Rs2E;

  // ----------------------------------------------------------
  // Execute stage
  // ----------------------------------------------------------

  logic [P.XLEN-1:0] PCE;
  logic [P.XLEN-1:0] PCLinkE;

  logic [2:0] Funct3E;
  logic [6:0] Funct7E;

  logic StallE, FlushE;

  logic [1:0] ForwardAE, ForwardBE, ForwardCE;

  logic W64E, UW64E;
  logic SubArithE;

  logic ALUSrcAE, ALUSrcBE;
  logic ALUResultSrcE;

  logic [2:0] ALUSelectE;

  logic JumpE;
  logic BranchSignedE;

  logic [3:0] BSelectE;
  logic [3:0] ZBBSelectE;

  logic [2:0] BALUControlE;
  logic BMUActiveE;

  logic [1:0] CZeroE;

  // ----------------------------------------------------------
  // Memory stage
  // ----------------------------------------------------------

  logic StallM, FlushM;
  logic FWriteIntM, FCvtIntW;
  logic Xqmac8ActiveM;

  logic [P.XLEN-1:0] FIntResM;

  // ----------------------------------------------------------
  // Writeback stage
  // ----------------------------------------------------------

  logic StallW, FlushW;

  logic RegWriteW;
  logic IntDivW;
  logic SquashSCW;

  logic [2:0] ResultSrcW;

  logic [P.XLEN-1:0] FCvtIntResW;
  logic [P.XLEN-1:0] ReadDataW;
  logic [P.XLEN-1:0] CSRReadValW;
  logic [P.XLEN-1:0] MDUResultW;
  logic [P.XLEN-1:0] FIntDivResultW;

  logic [4:0] RdW;

  // ----------------------------------------------------------
  // Outputs (unused outputs may remain unconnected)
  // ----------------------------------------------------------

  logic [1:0] FlagsE;

  logic [P.XLEN-1:0] IEUAdrE;
  logic [P.XLEN-1:0] ForwardedSrcAE;
  logic [P.XLEN-1:0] ForwardedSrcBE;
  logic [P.XLEN-1:0] ForwardedSrcCE;

  logic [P.XLEN-1:0] SrcAM;
  logic [P.XLEN-1:0] WriteDataM;

  // ----------------------------------------------------------
  // DUT
  // ----------------------------------------------------------

  datapath #(.P(P)) dut (
    .clk,
    .reset,

    .ImmSrcD,
    .InstrD,
    .Rs1D,
    .Rs2D,
    .Rs3D,
    .Rs2E,

    .PCE,
    .PCLinkE,
    .Funct3E,
    .Funct7E,

    .StallE,
    .FlushE,

    .ForwardAE,
    .ForwardBE,
    .ForwardCE,

    .W64E,
    .UW64E,
    .SubArithE,

    .ALUSrcAE,
    .ALUSrcBE,
    .ALUResultSrcE,
    .ALUSelectE,

    .JumpE,
    .BranchSignedE,

    .BSelectE,
    .ZBBSelectE,
    .BALUControlE,
    .BMUActiveE,
    .CZeroE,

    .FlagsE,
    .IEUAdrE,
    .ForwardedSrcAE,
    .ForwardedSrcBE,
    .ForwardedSrcCE,
    .Xqmac8ActiveM,

    .StallM,
    .FlushM,

    .FWriteIntM,
    .FCvtIntW,
    .FIntResM,

    .SrcAM,
    .WriteDataM,

    .StallW,
    .FlushW,

    .RegWriteW,
    .IntDivW,
    .SquashSCW,

    .ResultSrcW,

    .FCvtIntResW,
    .ReadDataW,
    .CSRReadValW,
    .MDUResultW,
    .FIntDivResultW,

    .RdW
  );

  // ----------------------------------------------------------
  // Test utilities
  // ----------------------------------------------------------

  integer checks;

  task automatic check(
    input logic condition,
    input string description
  );
    begin
      checks = checks + 1;

      if (condition !== 1'b1) begin
        $error("FAIL: %s", description);
        $fatal(1);
      end

      $display("PASS: %s", description);
    end
  endtask


  // Write a register through the actual Datapath Writeback path.
  //
  // ResultSrcW = 001 selects ReadDataW.
  // The register file supports both latch-based and FF-based
  // implementations. Driving before negedge supports both.
  task automatic write_register(
    input logic [4:0] address,
    input logic [P.XLEN-1:0] value
  );
    begin
      @(posedge clk);
      #1;

      RdW       = address;
      ReadDataW = value;
      RegWriteW = 1'b1;

      @(negedge clk);
      #1;

      RegWriteW = 1'b0;
    end
  endtask


  // ----------------------------------------------------------
  // Main test
  // ----------------------------------------------------------

  initial begin
    checks = 0;

    reset = 1'b1;

    ImmSrcD = '0;
    InstrD  = '0;

    Rs1D = '0;
    Rs2D = '0;
    Rs3D = '0;
    Rs2E = '0;

    PCE     = '0;
    PCLinkE = '0;

    Funct3E = '0;
    Funct7E = '0;

    StallE = 1'b0;
    FlushE = 1'b0;

    ForwardAE = '0;
    ForwardBE = '0;
    ForwardCE = '0;

    W64E = 1'b0;
    UW64E = 1'b0;
    SubArithE = 1'b0;

    ALUSrcAE = 1'b0;
    ALUSrcBE = 1'b0;
    ALUResultSrcE = 1'b0;
    ALUSelectE = '0;

    JumpE = 1'b0;
    BranchSignedE = 1'b0;

    BSelectE = '0;
    ZBBSelectE = '0;
    BALUControlE = '0;
    BMUActiveE = 1'b0;
    CZeroE = '0;
    Xqmac8ActiveM = 1'b0;

    StallM = 1'b0;
    FlushM = 1'b0;

    FWriteIntM = 1'b0;
    FCvtIntW = 1'b0;
    FIntResM = '0;

    StallW = 1'b0;
    FlushW = 1'b0;

    RegWriteW = 1'b0;
    IntDivW = 1'b0;
    SquashSCW = 1'b0;

    // Select ReadDataW as the register-file writeback value.
    ResultSrcW = 3'b001;

    FCvtIntResW = '0;
    ReadDataW = '0;
    CSRReadValW = '0;
    MDUResultW = '0;
    FIntDivResultW = '0;

    RdW = '0;

    repeat (2) @(posedge clk);
    #1;
    reset = 1'b0;

    // --------------------------------------------------------
    // 1. Populate registers through the Writeback interface.
    // --------------------------------------------------------

    write_register(5'd5,  64'h1234_5678_9ABC_DEF0);
    write_register(5'd9,  64'hFEDC_BA98_7654_3210);
    write_register(5'd13, 64'hA5A5_5A5A_1122_3344);

    // --------------------------------------------------------
    // 2. Verify Rs3D selects the third Register File read port.
    // --------------------------------------------------------

    Rs3D = 5'd5;
    #1;

    check(
      dut.R3D === 64'h1234_5678_9ABC_DEF0,
      "Rs3D selects register 5 through the third read port"
    );

    Rs3D = 5'd9;
    #1;

    check(
      dut.R3D === 64'hFEDC_BA98_7654_3210,
      "Rs3D selects register 9 through the third read port"
    );

    // --------------------------------------------------------
    // 3. Verify R3D -> R3E pipeline capture.
    // --------------------------------------------------------

    @(posedge clk);
    #1;

    check(
      dut.R3E === 64'hFEDC_BA98_7654_3210,
      "R3E captures R3D"
    );

    // --------------------------------------------------------
    // 4. Verify StallE holds R3E.
    // --------------------------------------------------------

    Rs3D = 5'd13;
    StallE = 1'b1;

    @(posedge clk);
    #1;

    check(
      dut.R3E === 64'hFEDC_BA98_7654_3210,
      "R3E holds its value during StallE"
    );

    // --------------------------------------------------------
    // 5. Verify pipeline resumes after StallE.
    // --------------------------------------------------------

    StallE = 1'b0;

    @(posedge clk);
    #1;

    check(
      dut.R3E === 64'hA5A5_5A5A_1122_3344,
      "R3E updates after StallE is released"
    );

    // --------------------------------------------------------
    // 6. Verify FlushE clears R3E.
    // --------------------------------------------------------

    FlushE = 1'b1;

    @(posedge clk);
    #1;

    check(
      dut.R3E === '0,
      "R3E clears during FlushE"
    );

    // --------------------------------------------------------
    // 7. Verify pipeline resumes after FlushE.
    // --------------------------------------------------------

    FlushE = 1'b0;
    Rs3D = 5'd5;

    @(posedge clk);
    #1;

    check(
      dut.R3E === 64'h1234_5678_9ABC_DEF0,
      "R3E captures new data after FlushE"
    );

        // ============================================================
    // Rs3 Forwarding Mux Tests
    // ============================================================

    // --------------------------------------------------------
    // Test 8: ForwardCE = 00 selects original R3E
    // --------------------------------------------------------

    ForwardCE = 2'b00;
    #1;

    check(
      ForwardedSrcCE === 64'h1234_5678_9ABC_DEF0,
      "ForwardCE=00 selects original R3E"
    );

    // --------------------------------------------------------
    // Test 9: ForwardCE = 01 selects ResultW
    // --------------------------------------------------------

    ResultSrcW = 3'b001;
    ReadDataW = 64'hDEAD_BEEF_1234_5678;
    ForwardCE = 2'b01;
    #1;

    check(
      ForwardedSrcCE === 64'hDEAD_BEEF_1234_5678,
      "ForwardCE=01 selects ResultW"
    );

    // --------------------------------------------------------
    // Test 10: ForwardCE = 10 selects IFResultM
    //
    // Generate IFResultM through the actual ALU and
    // Execute -> Memory pipeline.
    // --------------------------------------------------------

    // Select x5 and x9 as ALU operands.
    Rs1D = 5'd5;
    Rs2D = 5'd9;

    // ALU = R1E + R2E
    ALUSrcAE = 1'b0;
    ALUSrcBE = 1'b0;
    ALUResultSrcE = 1'b0;
    ALUSelectE = 3'b000;
    SubArithE = 1'b0;

    // Capture R1D and R2D into Execute stage.
    @(posedge clk);
    #1;

    // Capture ALU result into Memory stage.
    @(posedge clk);
    #1;

    ForwardCE = 2'b10;
    #1;

    check(
      ForwardedSrcCE ===
        (64'h1234_5678_9ABC_DEF0 + 64'hFEDC_BA98_7654_3210),
      "ForwardCE=10 selects IFResultM"
    );

    // ============================================================
    // Phase 5.1: Xqmac8 Execute Integration Tests
    // ============================================================

    // --------------------------------------------------------
    // Prepare Xqmac8 operands:
    //
    // A = [8,7,6,5,4,3,2,1]
    // B = [1,1,1,1,1,1,1,1]
    // Accumulator = 100
    //
    // Expected:
    //   100 + (1+2+3+4+5+6+7+8) = 136
    // --------------------------------------------------------

    write_register(5'd15, 64'h0807_0605_0403_0201);
    write_register(5'd16, 64'h0101_0101_0101_0101);
    write_register(5'd17, 64'd100);

    Rs1D = 5'd15;
    Rs2D = 5'd16;
    Rs3D = 5'd17;

    ForwardAE = 2'b00;
    ForwardBE = 2'b00;
    ForwardCE = 2'b00;

    @(posedge clk);
    #1;

    check(
      dut.Xqmac8ResultE === 64'd136,
      "Xqmac8 computes dot product using original Execute operands"
    );

    // --------------------------------------------------------
    // Test forwarding from ResultW to operand A.
    //
    // A = 2, B = [1,1,1,1,1,1,1,1], Acc = 100
    // Expected = 102
    // --------------------------------------------------------

    ResultSrcW = 3'b001;
    ReadDataW = 64'd2;

    ForwardAE = 2'b01;
    #1;

    check(
      dut.Xqmac8ResultE === 64'd102,
      "Xqmac8 uses forwarded ResultW as operand A"
    );

    // --------------------------------------------------------
    // Test forwarding from ResultW to operand B.
    //
    // A = [8,7,6,5,4,3,2,1], B = 1, Acc = 100
    // Expected = 101
    // --------------------------------------------------------

    ReadDataW = 64'd1;

    ForwardAE = 2'b00;
    ForwardBE = 2'b01;
    #1;

    check(
      dut.Xqmac8ResultE === 64'd101,
      "Xqmac8 uses forwarded ResultW as operand B"
    );

    // --------------------------------------------------------
    // Test forwarding from ResultW to accumulator.
    //
    // A dot B = 36, Acc = 2
    // Expected = 38
    // --------------------------------------------------------

    ReadDataW = 64'd2;

    ForwardBE = 2'b00;
    ForwardCE = 2'b01;
    #1;

    check(
      dut.Xqmac8ResultE === 64'd38,
      "Xqmac8 uses forwarded ResultW as accumulator"
    );

    // ============================================================
    // Phase 5.2: Xqmac8 Execute-to-Memory Pipeline Tests
    // ============================================================

    // Restore original operands:
    // A = [1,2,3,4,5,6,7,8]
    // B = [1,1,1,1,1,1,1,1]
    // Accumulator = 100
    // Expected = 136

    ForwardAE = 2'b00;
    ForwardBE = 2'b00;
    ForwardCE = 2'b00;
    StallM = 1'b0;
    FlushM = 1'b0;

    #1;
    check(
      dut.Xqmac8ResultE === 64'd136,
      "Xqmac8 Execute result is 136 before pipeline capture"
    );

    @(posedge clk);
    #1;
    check(
      dut.Xqmac8ResultM === 64'd136,
      "Xqmac8ResultM captures Xqmac8ResultE"
    );

    // StallM: retain previous result.
    StallM = 1'b1;
    FlushM = 1'b0;

    // Change accumulator to 200, expected Execute result = 236.
    write_register(5'd17, 64'd200);
    @(posedge clk);
    #1;

    check(
      dut.Xqmac8ResultE === 64'd236,
      "Xqmac8 Execute result changes while Memory stage stalls"
    );

    check(
      dut.Xqmac8ResultM === 64'd136,
      "Xqmac8ResultM holds its value during StallM"
    );

    // Release stall and capture new result.
    StallM = 1'b0;
    @(posedge clk);
    #1;

    check(
      dut.Xqmac8ResultM === 64'd236,
      "Xqmac8ResultM updates after StallM is released"
    );

    // FlushM: clear the pipeline register.
    FlushM = 1'b1;
    @(posedge clk);
    #1;

    check(
      dut.Xqmac8ResultM === '0,
      "Xqmac8ResultM clears during FlushM"
    );

    FlushM = 1'b0;

        // ============================================================
    // Phase 5.3: Xqmac8 Memory Stage Result Selection
    // ============================================================

    // ------------------------------------------------------------
    // Test 21: Normal instruction selects original IEU result
    // ------------------------------------------------------------

    Xqmac8ActiveM = 1'b0;
    FWriteIntM = 1'b0;
    FIntResM = 64'hDEAD_BEEF_DEAD_BEEF;

    @(posedge clk);
    #1;

    check(
      dut.IFResultM === dut.IEUResultM,
      "Memory stage selects IEU result for normal instructions"
    );

    // ------------------------------------------------------------
    // Test 22: Xqmac8 selects Xqmac8ResultM
    // ------------------------------------------------------------

    Xqmac8ActiveM = 1'b1;
    #1;

    check(
      dut.IFResultM === dut.Xqmac8ResultM,
      "Memory stage selects Xqmac8ResultM for Xqmac8"
    );

    check(
      dut.IFResultM === 64'd236,
      "Memory stage forwards the correct Xqmac8 result"
    );

    // ------------------------------------------------------------
    // Test 23: RV64IMC without FPU keeps the normal IEU path
    // ------------------------------------------------------------

    Xqmac8ActiveM = 1'b0;
    FWriteIntM = 1'b0;
    FIntResM = 64'h1234_5678_9ABC_DEF0;
    #1;

    check(
      dut.IFResultM === dut.IEUResultM,
      "RV64IMC without FPU preserves the IEU result path"
    );

    // Restore control signal.
    Xqmac8ActiveM = 1'b0;

        // ============================================================
    // Phase 5.4: Xqmac8 Memory-to-Writeback Pipeline Tests
    // ============================================================

    // ------------------------------------------------------------
    // Test 25: Xqmac8 result enters Writeback stage
    // ------------------------------------------------------------

    Xqmac8ActiveM = 1'b1;
    StallW = 1'b0;
    FlushW = 1'b0;
    #1;

    check(
      dut.IFResultM === 64'd236,
      "Xqmac8 result is present at Memory stage"
    );

    @(posedge clk);
    #1;

    check(
      dut.IFResultW === 64'd236,
      "IFResultW captures Xqmac8 result from Memory stage"
    );

    // ------------------------------------------------------------
    // Test 26: StallW holds Xqmac8 result
    // ------------------------------------------------------------

    StallW = 1'b1;
    Xqmac8ActiveM = 1'b0;
    #1;

    @(posedge clk);
    #1;

    check(
      dut.IFResultW === 64'd236,
      "IFResultW holds Xqmac8 result during StallW"
    );

    // ------------------------------------------------------------
    // Test 27: Release StallW
    // ------------------------------------------------------------

    StallW = 1'b0;
    @(posedge clk);
    #1;

    check(
      dut.IFResultW === dut.IFResultM,
      "IFResultW updates after StallW is released"
    );

    // ------------------------------------------------------------
    // Test 28: FlushW clears Writeback result
    // ------------------------------------------------------------

    FlushW = 1'b1;
    @(posedge clk);
    #1;

    check(
      dut.IFResultW === '0,
      "IFResultW clears during FlushW"
    );

    FlushW = 1'b0;

        // ============================================================
    // Phase 5.5: Xqmac8 Writeback Result Selection Tests
    // ============================================================

    // Test 30: Capture Xqmac8 result into Writeback stage
    Xqmac8ActiveM = 1'b1;
    StallW = 1'b0;
    FlushW = 1'b0;

    @(posedge clk);
    #1;

    check(
      dut.IFResultW === 64'd236,
      "Writeback stage contains the Xqmac8 result"
    );

    // Test 31: ResultSrcW=101 selects IFResultW
    ResultSrcW = 3'b101;
    #1;

    check(
      dut.ResultW === 64'd236,
      "ResultSrcW=101 selects IFResultW for Xqmac8"
    );

    // Test 32: Existing ReadDataW selection remains unchanged
    ResultSrcW = 3'b001;
    ReadDataW = 64'h1234_5678_9ABC_DEF0;
    #1;

    check(
      dut.ResultW === ReadDataW,
      "ResultSrcW=001 still selects ReadDataW"
    );

    // Test 33: Write Xqmac8 result through the actual Register File path
    ResultSrcW = 3'b101;

    write_register(5'd17, 64'd0);

    Rs3D = 5'd17;
    #1;

    check(
      dut.R3D === 64'd236,
      "Xqmac8 result is written back to the destination register"
    );

    $display("");
    $display("PASS: Datapath tests (%0d checks)", checks);
    $finish;
  end

endmodule