`timescale 1ns/1ps
module tb_camta_numerical;
  // Testbench-only declaration initialization; all stimulus is non-synthesizable.
  /* verilator lint_off PROCASSINIT */
  parameter int MAX_SAMPLES=8192;
  logic clk=0;
  always #5 clk=~clk;
  /* verilator lint_off SYNCASYNCNET */
  logic rst_n=0, in_valid=0, out_ready=0;
  /* verilator lint_on SYNCASYNCNET */
  logic signed [15:0] x=0;
  logic [238:0] cfg='0;
  wire in_ready, out_valid, idle;
  wire signed [15:0] y;
  logic [15:0] vec_x[0:MAX_SAMPLES-1];
  logic [238:0] vec_cfg[0:MAX_SAMPLES-1];
  logic [15:0] vec_y[0:MAX_SAMPLES-1];
  integer total=0, sent=0, received=0, cycles=0;
  int expected_q[$];
  logic [31:0] rng=32'hbc1a_0042;
  int max_pending=0, max_contiguous=0, contiguous=0;
  integer file, rc;
  camta_stream_adapter #(.FIFO_DEPTH(8)) dut (
    .clk_i(clk), .rst_ni(rst_n), .in_valid_i(in_valid), .in_ready_o(in_ready),
    .in_data_i(x), .out_valid_o(out_valid), .out_ready_i(out_ready),
    .out_data_o(y), .cfg_i(cfg), .idle_o(idle)
  );
  /* verilator lint_on PROCASSINIT */
  // One scoreboard process, sampled exclusively at positive clock edges.
  // Testbench scoreboard intentionally updates counters and queues in sampled order.
  // These are not synthesizable datapath registers.
  /* verilator lint_off BLKSEQ */
  always @(posedge clk) if (rst_n) begin : monitor
    int want;
    if (in_valid && in_ready) begin
      expected_q.push_back(int'($signed(vec_y[sent])));
      sent=sent+1;
      contiguous++;
      if (contiguous>max_contiguous) max_contiguous=contiguous;
    end else contiguous=0;
    if (out_valid && out_ready) begin
      if (expected_q.size()==0) $fatal(1,"Unexpected output");
      want=expected_q.pop_front();
      if (int'($signed(y)) !== want)
        $fatal(1,"Mismatch index=%0d got=%0d expected=%0d",received,$signed(y),want);
      received++;
    end
    if (expected_q.size()>max_pending) max_pending=expected_q.size();
    cycles++;
  end
  /* verilator lint_on BLKSEQ */

  initial begin : test
    file=$fopen("tb/vectors.txt","r");
    if (file == 0) $fatal(1,"Unable to read tb/vectors.txt; run from package root");
    while (!$feof(file)) begin
      if (total>=MAX_SAMPLES) $fatal(1,"Increase MAX_SAMPLES");
      rc=$fscanf(file,"%h %h %h\n",vec_x[total],vec_cfg[total],vec_y[total]);
      if (rc==3) total++;
      else if (!$feof(file)) $fatal(1,"Invalid vector file at line %0d",total+1);
    end
    $fclose(file);
    if (total<300) $fatal(1,"Too few test vectors: %0d",total);
    repeat(4) @(negedge clk);
    rst_n=1;
    while (received<total) begin
      @(negedge clk);
      rng ^= rng<<13; rng ^= rng>>17; rng ^= rng<<5;
      // Force an initial full stop, later random stalls and free-running periods.
      out_ready=(cycles<38) ? 0 : ((cycles%113)<18) ? 0 : ((cycles%113)<50) ? 1 : rng[4];
      in_valid=(sent<total);
      if (sent<total) begin
        x=$signed(vec_x[sent]);
        cfg=vec_cfg[sent]; // snapshot per accepted sample; tests config updates in flight
      end
      if (cycles>total*40+1000) $fatal(1,"Timeout sent=%0d received=%0d",sent,received);
    end
    @(negedge clk);
    in_valid=0;
    out_ready=1;
    if (sent!=total || !idle || expected_q.size()!=0)
      $fatal(1,"Not drained: sent=%0d received=%0d idle=%b pending=%0d",sent,received,idle,expected_q.size());
    if (max_pending<8 || max_contiguous<8)
      $fatal(1,"Insufficient stress coverage pending=%0d consecutive=%0d",max_pending,max_contiguous);
    $display("PASS Stage 1.2: %0d samples, max_pending=%0d, max_contiguous=%0d",total,max_pending,max_contiguous);
    $finish;
  end
endmodule
