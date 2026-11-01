`timescale 1ns/1ps
module tb_camta_config;
  localparam int N=4;
  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;
  // Reset is asynchronously consumed by DUT and sampled by the TB monitor.
  /* verilator lint_off SYNCASYNCNET */
  logic rst_n=0, stage_we=0, commit=0;
  /* verilator lint_on SYNCASYNCNET */
  logic [238:0] stage_data='0;
  wire [238:0] active;
  wire ack, pending, issue_enable;
  logic [N-1:0] in_valid='0, out_ready='0;
  wire [N-1:0] in_ready, out_valid, idle;
  logic signed [15:0] x[N];
  wire signed [15:0] y[N];
  int expected[N][$];
  int sent[N], received[N];
  int cycle, accepted_at_commit, commits, pending_cycles;
  logic [238:0] cfg_identity, cfg_zero, cfg_const, cfg_later;
  logic [31:0] rng=32'h137ac01f;

  // Configuration layout matches camta_stream_adapter.
  // Region thresholds cover the complete input range in region 1.
  function automatic logic [238:0] mk_cfg(input logic [1:0] mode, input logic signed [15:0] c);
    logic [238:0] v;
    v = {3'd0,16'sh8000,16'sh7fff,
         2'd1,2'd1,2'd1, mode,mode,mode,
         16'sd0,16'sd0,16'sd0,c,
         16'sd0,16'sd0,16'sd0,c,
         16'sd0,16'sd0,16'sd0,c};
    return v;
  endfunction
  // Mode values match CAMTA's mode bypass RTL (verified below at test startup).
  camta_shared_config #(.N_INST(N)) bank (
    .clk_i(clk),.rst_ni(rst_n),.stage_we_i(stage_we),.stage_data_i(stage_data),
    .commit_i(commit),.idle_i(idle),.active_cfg_o(active),
    .commit_ack_o(ack),.commit_pending_o(pending),.issue_enable_o(issue_enable)
  );
  for (genvar g=0;g<N;g++) begin: lanes
    camta_stream_adapter #(.FIFO_DEPTH(8)) u_stream (
      .clk_i(clk),.rst_ni(rst_n),.in_valid_i(in_valid[g] && issue_enable),
      .in_ready_o(in_ready[g]),.in_data_i(x[g]),
      .out_valid_o(out_valid[g]),.out_ready_i(out_ready[g]),.out_data_o(y[g]),
      .cfg_i(active),.idle_o(idle[g])
    );
  end

  // All accounting occurs at posedge; drive stimulus at negedge only.
  // Blocking assignments are intentional for the testbench scoreboard:
  // accept, expected queue push, and output pop are checked in one sampled event.
  /* verilator lint_off BLKSEQ */
  always @(posedge clk) if (rst_n) begin : monitor
    int want;
    cycle++;
    if (pending) pending_cycles++;
    if (commit && issue_enable) $fatal(1,"Issue not blocked during commit");
    if (ack) commits++;
    for (int j=0;j<N;j++) begin
      if (in_valid[j] && issue_enable && in_ready[j]) begin
        if (commit) accepted_at_commit++;
        if (active == cfg_identity) expected[j].push_back(int'($signed(x[j])));
        else if (active == cfg_zero) expected[j].push_back(0);
        else if (active == cfg_const) expected[j].push_back(1234);
        else if (active == cfg_later) expected[j].push_back(-777);
        else $fatal(1,"Unknown active configuration");
        sent[j]++;
      end
      if (out_valid[j] && out_ready[j]) begin
        if (expected[j].size()==0) $fatal(1,"Unexpected output lane=%0d",j);
        want=expected[j].pop_front();
        if (int'($signed(y[j])) !== want)
          $fatal(1,"Mismatch lane=%0d got=%0d expected=%0d",j,$signed(y[j]),want);
        received[j]++;
      end
    end
  end

  /* verilator lint_on BLKSEQ */

  task automatic stage(input logic [238:0] v);
    @(negedge clk); stage_we=1; stage_data=v;
    @(negedge clk); stage_we=0;
  endtask
  task automatic request_commit();
    @(negedge clk); commit=1;
    @(negedge clk); commit=0;
  endtask
  task automatic wait_ack(input int max_cycles);
    int elapsed=0;
    // ack can be high immediately after the commit rising edge.
    while (!ack && elapsed<max_cycles) begin @(negedge clk); elapsed++; end
    if (!ack) $fatal(1,"Commit timeout");
  endtask
  task automatic drive_samples(input int count_per_lane);
    int baseline[N];
    for(int i=0;i<N;i++) baseline[i]=sent[i];
    for (int t=0;t<count_per_lane*35+100;t++) begin
      bit done=1;
      @(negedge clk);
      rng ^= rng<<13; rng ^= rng>>17; rng ^= rng<<5;
      for(int j=0;j<N;j++) begin
        // 'sent' updates at posedge only, so data remains stable until accepted.
        in_valid[j]=(sent[j]-baseline[j]<count_per_lane);
        x[j]=16'(sent[j]*53 - 2000 + j*197);
        out_ready[j]= (t<24) ? 1'b0 : ((t%41)<12) ? 1'b0 : rng[j+4];
        if (sent[j]-baseline[j]<count_per_lane) done=0;
      end
      if(done) begin
        in_valid='0;
        return;
      end
    end
    $fatal(1,"Drive timeout");
  endtask
  task automatic drain();
    @(negedge clk); in_valid='0;out_ready='1;
    for(int t=0;t<200;t++) begin
      @(negedge clk);
      if (&idle) begin
        for(int i=0;i<N;i++) if (expected[i].size()!=0) $fatal(1,"Scoreboard not drained");
        return;
      end
    end
    $fatal(1,"Drain timeout");
  endtask

  initial begin : stimulus
    cycle=0; accepted_at_commit=0; commits=0; pending_cycles=0;
    cfg_identity=mk_cfg(2'd3,16'sd0);
    cfg_zero=mk_cfg(2'd2,16'sd0);
    cfg_const=mk_cfg(2'd1,16'sd1234);
    cfg_later=mk_cfg(2'd1,-16'sd777);
    for(int i=0;i<N;i++) begin sent[i]=0;received[i]=0;x[i]=0;end
    repeat(5) @(negedge clk);
    rst_n=1;
    stage(cfg_identity);
    request_commit(); wait_ack(20);
    if(active !== cfg_identity) $fatal(1,"Initial commit wrong");
    // Run active traffic while requesting new config. Block output first,
    // guaranteeing that commit must wait for all lanes to become idle.
    @(negedge clk);
    for(int j=0;j<N;j++) begin in_valid[j]=1;x[j]=16'(j*91-330);out_ready[j]=0;end
    repeat(5) @(negedge clk);
    in_valid='0;
    stage(cfg_zero);
    request_commit();
    if (!pending || ack) $fatal(1,"Expected deferred commit");
    // Stage a different image AFTER request. Pending must retain cfg_zero.
    stage(cfg_later);
    repeat(4) @(negedge clk);
    if (active !== cfg_identity || !pending || issue_enable)
      $fatal(1,"Bank switched before draining");
    out_ready='1;
    wait_ack(100);
    @(negedge clk);
    if (active !== cfg_zero || pending) $fatal(1,"Pending snapshot corrupted");
    // Stage 'later' was not committed. Check it cannot leak into execution.
    drive_samples(48);drain();
    stage(cfg_const);request_commit();wait_ack(20);
    if(active !== cfg_const) $fatal(1,"CONST commit wrong");
    drive_samples(48);drain();
    stage(cfg_later);request_commit();wait_ack(20);
    if(active !== cfg_later) $fatal(1,"Final commit wrong");
    drive_samples(32);drain();
    if (accepted_at_commit!=0) $fatal(1,"Accepted during commit");
    if(pending_cycles<4) $fatal(1,"Deferred commit not exercised");
    for (int j=0;j<N;j++) if(sent[j] != received[j]) $fatal(1,"Unmatched output lane=%0d",j);
    $display("PASS Stage 1.3: 4 lanes, shared snapshot commits, pending=%0d cycles, total accepted=%0d",pending_cycles,sent[0]+sent[1]+sent[2]+sent[3]);
    $finish;
  end
endmodule
