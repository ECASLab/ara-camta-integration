`timescale 1ns/1ps
module tb_camta_stress;
  // Testbench-only declaration initialization; all stimulus is non-synthesizable.
  /* verilator lint_off PROCASSINIT */
  localparam int N_PER_CASE=256;
  logic clk=0;
  always #5 clk=~clk;
  /* verilator lint_off SYNCASYNCNET */
  logic rst_n=0, in_valid=0, out_ready=0;
  /* verilator lint_on SYNCASYNCNET */
  logic signed [15:0] x=0;
  logic [238:0] cfg='0;
  wire in_ready, out_valid, idle;
  wire signed [15:0] y;
  int sent=0, received=0, cycles=0, case_id=0;
  int expected_q[$];
  int accepted_cycle_q[$];
  int max_outstanding=0, max_contiguous=0, contiguous=0;

  camta_stream_adapter #(.FIFO_DEPTH(8)) dut (
    .clk_i(clk), .rst_ni(rst_n), .in_valid_i(in_valid), .in_ready_o(in_ready),
    .in_data_i(x), .out_valid_o(out_valid), .out_ready_i(out_ready),
    .out_data_o(y), .cfg_i(cfg), .idle_o(idle)
  );

  function automatic logic [238:0] mk_cfg(input logic [2:0] sym, input logic [1:0] mode, input logic [1:0] degree,
                                          input logic signed [15:0] c0);
    logic [191:0] coeffs;
    begin
      coeffs='0;
      // Each region carries a3,a2,a1,a0. Only a0 is used here.
      coeffs[0 +: 16] = 16'(c0);
      coeffs[64 +: 16] = 16'(c0);
      coeffs[128 +: 16] = 16'(c0);
      mk_cfg={3'(sym),16'shF000,16'sh1000,
              2'(degree),2'(degree),2'(degree),
              2'(mode),2'(mode),2'(mode),coeffs};
    end
  endfunction

  function automatic int signed sample(input int n, input int which);
    int signed v;
    begin
      v=((n*73 + which*149) % 4001)-2000;
      // Include zero and region boundaries in every case.
      if (n%43==0) v=0;
      if (n%43==1) v=-2048;
      if (n%43==2) v=2048;
      return v;
    end
  endfunction

  function automatic int signed golden(input int signed v, input int which);
    int signed mag;
    begin
      mag=(v<0) ? -v : v;
      case (which)
        0: return v;              // NONE, IDENTITY
        1: return 0;              // NONE, ZERO
        2: return 321;            // NONE, CONST
        3: return -789;           // NONE, HORNER degree 0 (a0)
        4: return v;              // ODD, IDENTITY
        5: return mag;            // EVEN, IDENTITY
        6: return v<0 ? 2048-mag : v; // COMPLEMENT, IDENTITY
        7: return v<0 ? 0 : v;    // RESIDUAL, IDENTITY
        default: return 0;
      endcase
    end
  endfunction

  task automatic configure_case(input int which);
    begin
      case (which)
        0: cfg=mk_cfg(0,3,0,0);
        1: cfg=mk_cfg(0,2,0,0);
        2: cfg=mk_cfg(0,1,0,321);
        3: cfg=mk_cfg(0,0,0,-789);
        4: cfg=mk_cfg(1,3,0,0);
        5: cfg=mk_cfg(4,3,0,0);
        6: cfg=mk_cfg(2,3,0,0);
        7: cfg=mk_cfg(3,3,0,0);
      endcase
    end
  endtask

  /* verilator lint_on PROCASSINIT */
  // One scoreboard / traffic accountant: samples at active clock edge.
  // Testbench scoreboard intentionally updates counters and queues in sampled order.
  // These are not synthesizable datapath registers.
  /* verilator lint_off BLKSEQ */
  always @(posedge clk) if (rst_n) begin : monitor
    int exp_value;
    int issue_cycle;
    if (in_valid && in_ready) begin
      expected_q.push_back(golden(int'($signed(x)),case_id));
      accepted_cycle_q.push_back(cycles);
      sent = sent + 1;
      contiguous++;
      if (contiguous > max_contiguous) max_contiguous=contiguous;
    end else contiguous=0;
    if (out_valid && out_ready) begin
      if (expected_q.size()==0) $fatal(1,"unexpected output with empty scoreboard");
      exp_value=expected_q.pop_front();
      issue_cycle=accepted_cycle_q.pop_front();
      if (int'($signed(y)) !== exp_value)
        $fatal(1,"case %0d result %0d: got %0d expected %0d, issue_cycle=%0d",
                case_id,received,$signed(y),exp_value,issue_cycle);
      received=received+1;
    end
    if (expected_q.size()>max_outstanding) max_outstanding=expected_q.size();
    cycles=cycles+1;
  end

  /* verilator lint_on BLKSEQ */

  task automatic run_case(input int which);
    int unsigned local_rng;
    int run_cycles;
    begin
      @(negedge clk);
      if (!idle || expected_q.size()!=0) $fatal(1,"configuration changed before drain");
      in_valid=0;
      out_ready=0;
      configure_case(which);
      case_id=which;
      sent=0;
      received=0;
      run_cycles=0;
      local_rng=32'hD00D1234 ^ (32'(which)*32'h9E3779B9);
      while (received<N_PER_CASE) begin
        @(negedge clk);
        local_rng = local_rng ^ (local_rng << 13);
        local_rng = local_rng ^ (local_rng >> 17);
        local_rng = local_rng ^ (local_rng << 5);
        // For initial part deliberately block outputs to saturate credits.
        // Later mix burst stalls, free-flow, and pseudorandom readiness.
        out_ready = run_cycles < 35 ? 0 :
                    (run_cycles % 127 < 16) ? 0 :
                    (run_cycles % 127 < 48) ? 1 : local_rng[2];
        in_valid=(sent<N_PER_CASE);
        x=16'(sample(sent,which));
        run_cycles++;
        if (run_cycles>20000) $fatal(1,"timeout in case %0d sent=%0d received=%0d",which,sent,received);
      end
      @(negedge clk);
      in_valid=0;
      out_ready=1;
      if (!idle || expected_q.size()!=0) $fatal(1,"case %0d did not drain",which);
      $display("PASS case=%0d sent=%0d received=%0d cycles=%0d",which,sent,received,run_cycles);
    end
  endtask

  initial begin
    repeat (4) @(negedge clk);
    rst_n=1;
    for (int k=0;k<8;k++) run_case(k);
    if (max_outstanding<8) $fatal(1,"FIFO saturation not exercised: outstanding=%0d",max_outstanding);
    if (max_contiguous<8) $fatal(1,"insufficient consecutive accepts: %0d",max_contiguous);
    $display("PASS Stage 1.1: %0d cases x %0d samples; max_outstanding=%0d contiguous=%0d",
             8,N_PER_CASE,max_outstanding,max_contiguous);
    $finish;
  end
endmodule
