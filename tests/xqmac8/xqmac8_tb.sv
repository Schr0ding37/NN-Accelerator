module xqmac8_tb;

  logic [63:0] A;
  logic [63:0] B;
  logic [63:0] Accumulator;
  logic [63:0] Result;

  integer TestCount;

  xqmac8 dut (
    .A,
    .B,
    .Accumulator,
    .Result
  );

  // Independent scalar reference implementation.
  function automatic logic [63:0] reference_model (
    input logic [63:0] a,
    input logic [63:0] b,
    input logic [63:0] acc
  );
    integer i;
    integer signed ai;
    integer signed bi;
    integer signed product;
    logic [63:0] expected;

    begin
      expected = acc;

      for (i = 0; i < 8; i = i + 1) begin
        ai = $signed({{24{a[i*8+7]}}, a[i*8 +: 8]});
        bi = $signed({{24{b[i*8+7]}}, b[i*8 +: 8]});

        product = ai * bi;

        expected = expected + {{32{product[31]}}, product};
      end

      reference_model = expected;
    end
  endfunction

  task automatic check_case (
    input logic [63:0] a,
    input logic [63:0] b,
    input logic [63:0] acc,
    input string test_name
  );
    logic [63:0] expected;

    begin
      A = a;
      B = b;
      Accumulator = acc;

      #1;

      expected = reference_model(a, b, acc);
      TestCount = TestCount + 1;

      if (Result !== expected) begin
        $display("FAIL: %s", test_name);
        $display("  A        = 0x%016h", a);
        $display("  B        = 0x%016h", b);
        $display("  Acc      = 0x%016h", acc);
        $display("  Expected = 0x%016h", expected);
        $display("  Actual   = 0x%016h", Result);
        $fatal(1);
      end
    end
  endtask

  integer i;

  logic [63:0] RandomA;
  logic [63:0] RandomB;
  logic [63:0] RandomAcc;

  initial begin
    TestCount = 0;

    // Test 1: Basic positive multiplication.
    check_case(
      64'h0101010101010101,
      64'h0101010101010101,
      64'h0000000000000000,
      "Basic positive multiplication"
    );

    // Test 2: All lanes are INT8 maximum (127).
    check_case(
      64'h7F7F7F7F7F7F7F7F,
      64'h7F7F7F7F7F7F7F7F,
      64'h0000000000000000,
      "INT8 maximum"
    );

    // Test 3: All lanes are INT8 minimum (-128).
    check_case(
      64'h8080808080808080,
      64'h8080808080808080,
      64'h0000000000000000,
      "INT8 minimum"
    );

    // Test 4: Mixed positive and negative lanes.
    check_case(
      64'h7F80FF010203FE04,
      64'h0203040506070809,
      64'h0000000000000000,
      "Mixed signed values"
    );

    // Test 5: Non-zero accumulator.
    check_case(
      64'h0102030405060708,
      64'h0807060504030201,
      64'h123456789ABCDEF0,
      "Non-zero accumulator"
    );

    // Test 6: Zero activation.
    check_case(
      64'h0000000000000000,
      64'h7F80807F0101FFFF,
      64'h123456789ABCDEF0,
      "Zero activation"
    );

    // Test 7: Zero weights.
    check_case(
      64'h7F80807F0101FFFF,
      64'h0000000000000000,
      64'hFEDCBA9876543210,
      "Zero weights"
    );

    // Test 8: 64-bit unsigned wraparound.
    check_case(
      64'h0101010101010101,
      64'h0101010101010101,
      64'hFFFFFFFFFFFFFFFF,
      "64-bit overflow"
    );

    // Test 9: Negative accumulation.
    check_case(
      64'h0101010101010101,
      64'h0101010101010101,
      64'hFFFFFFFFFFFFFFF0,
      "Negative accumulator"
    );

    // Test 10: Randomized testing.
    for (i = 0; i < 1000; i = i + 1) begin
      RandomA = {$urandom, $urandom};
      RandomB = {$urandom, $urandom};
      RandomAcc = {$urandom, $urandom};

      check_case(
        RandomA,
        RandomB,
        RandomAcc,
        "Random test"
      );
    end

    $display("--------------------------------");
    $display("PASS: %0d tests", TestCount);
    $display("--------------------------------");

    $finish;
  end

endmodule

/*

Build command:
verilator --binary --timing \
  --top-module xqmac8_tb \
  --Mdir build/tests/xqmac8/rtl_obj \
  third_party/cvw/src/ieu/xqmac8.sv \
  tests/xqmac8/xqmac8_tb.sv

Run command:
./build/tests/xqmac8/rtl_obj/Vxqmac8_tb

*/
