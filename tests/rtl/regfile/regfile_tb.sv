module regfile_tb;

  localparam XLEN = 64;
  localparam E_SUPPORTED = 0;

  logic clk;
  logic reset;
  logic we3;

  logic [4:0] a1, a2, a3, a4;
  logic [XLEN-1:0] wd3;

  logic [XLEN-1:0] latch_rd1, latch_rd2, latch_rd3;
  logic [XLEN-1:0] ff_rd1, ff_rd2, ff_rd3;

  integer tests;
  integer errors;

  // ----------------------------------------------------------
  // Clock
  // ----------------------------------------------------------

  initial clk = 0;
  always #5 clk = ~clk;

  // ----------------------------------------------------------
  // DUT: Latch-based Register File
  // ----------------------------------------------------------

  regfile #(
    .XLEN(XLEN),
    .E_SUPPORTED(E_SUPPORTED),
    .LATCH_BASED(1)
  ) latch_rf (
    .clk,
    .reset,
    .we3,
    .a1,
    .a2,
    .a3,
    .a4,
    .wd3,
    .rd1(latch_rd1),
    .rd2(latch_rd2),
    .rd3(latch_rd3)
  );

  // ----------------------------------------------------------
  // DUT: Flip-flop-based Register File
  // ----------------------------------------------------------

  regfile #(
    .XLEN(XLEN),
    .E_SUPPORTED(E_SUPPORTED),
    .LATCH_BASED(0)
  ) ff_rf (
    .clk,
    .reset,
    .we3,
    .a1,
    .a2,
    .a3,
    .a4,
    .wd3,
    .rd1(ff_rd1),
    .rd2(ff_rd2),
    .rd3(ff_rd3)
  );

  // ----------------------------------------------------------
  // Check outputs
  // ----------------------------------------------------------

  task automatic check(
    input logic [XLEN-1:0] expected1,
    input logic [XLEN-1:0] expected2,
    input logic [XLEN-1:0] expected3
  );
    begin
      #1;
      tests++;

      if (latch_rd1 !== expected1 ||
          latch_rd2 !== expected2 ||
          latch_rd3 !== expected3 ||
          ff_rd1 !== expected1 ||
          ff_rd2 !== expected2 ||
          ff_rd3 !== expected3) begin

        errors++;

        $display("FAIL: Test %0d", tests);
        $display("Expected: rd1=%h rd2=%h rd3=%h",
                 expected1, expected2, expected3);

        $display("Latch:    rd1=%h rd2=%h rd3=%h",
                 latch_rd1, latch_rd2, latch_rd3);

        $display("FF:       rd1=%h rd2=%h rd3=%h",
                 ff_rd1, ff_rd2, ff_rd3);
      end
    end
  endtask

  // ----------------------------------------------------------
  // Write register
  // ----------------------------------------------------------

  task automatic write_reg(
    input logic [4:0] addr,
    input logic [XLEN-1:0] data
  );
    begin
      @(posedge clk);
      #1;

      we3 = 1;
      a3  = addr;
      wd3 = data;

      @(negedge clk);
      #1;

      we3 = 0;
    end
  endtask

  // ----------------------------------------------------------
  // Main test
  // ----------------------------------------------------------

  initial begin

    tests  = 0;
    errors = 0;

    reset = 1;
    we3   = 0;

    a1 = 0;
    a2 = 0;
    a3 = 0;
    a4 = 0;

    wd3 = 0;

    // --------------------------------------------------------
    // Reset
    // --------------------------------------------------------

    repeat (2) @(negedge clk);
    #1;
    reset = 0;

    // --------------------------------------------------------
    // Test 1: x0 is always zero
    // --------------------------------------------------------

    a1 = 0;
    a2 = 0;
    a4 = 0;

    check(64'd0, 64'd0, 64'd0);

    // --------------------------------------------------------
    // Test 2: Write different values
    // --------------------------------------------------------

    write_reg(5'd1, 64'h1111111111111111);
    write_reg(5'd2, 64'h2222222222222222);
    write_reg(5'd3, 64'h3333333333333333);

    // --------------------------------------------------------
    // Test 3: Read three different registers simultaneously
    // --------------------------------------------------------

    a1 = 5'd1;
    a2 = 5'd2;
    a4 = 5'd3;

    check(
      64'h1111111111111111,
      64'h2222222222222222,
      64'h3333333333333333
    );

    // --------------------------------------------------------
    // Test 4: Third read port reads x0
    // --------------------------------------------------------

    a1 = 5'd1;
    a2 = 5'd2;
    a4 = 5'd0;

    check(
      64'h1111111111111111,
      64'h2222222222222222,
      64'd0
    );

    // --------------------------------------------------------
    // Test 5: Change read addresses
    // --------------------------------------------------------

    a1 = 5'd3;
    a2 = 5'd1;
    a4 = 5'd2;

    check(
      64'h3333333333333333,
      64'h1111111111111111,
      64'h2222222222222222
    );

    // --------------------------------------------------------
    // Test 6: Overwrite register and read new value
    // --------------------------------------------------------

    write_reg(5'd2, 64'hAAAAAAAA55555555);

    a1 = 5'd1;
    a2 = 5'd2;
    a4 = 5'd3;

    check(
      64'h1111111111111111,
      64'hAAAAAAAA55555555,
      64'h3333333333333333
    );

    // --------------------------------------------------------
    // Test 7: Write to x0 must not affect x0
    // --------------------------------------------------------

    write_reg(5'd0, 64'hFFFFFFFFFFFFFFFF);

    a1 = 5'd0;
    a2 = 5'd1;
    a4 = 5'd2;

    check(
      64'd0,
      64'h1111111111111111,
      64'hAAAAAAAA55555555
    );

    // --------------------------------------------------------
    // Test result
    // --------------------------------------------------------

    if (errors == 0) begin
      $display("PASS: Register File tests (%0d checks)", tests);
      $finish;
    end else begin
      $display("FAIL: %0d errors out of %0d checks", errors, tests);
      $fatal(1);
    end

  end

endmodule