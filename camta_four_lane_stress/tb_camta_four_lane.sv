`timescale 1ns/1ps
module tb_camta_four_lane;
  localparam int LANES=4;
  localparam int NWORDS=12;
  localparam logic [3:0] TEST_ID=4'd5;
  logic clk=1'b0;
  always #5 clk=~clk;
  logic rst_n;
  logic [LANES-1:0] issue_valid, issue_ready, wb_req, wb_gnt, done_valid, idle;
  logic [LANES-1:0][63:0] issue_data, wb_data;
  logic [LANES-1:0][3:0] issue_mask, issue_id, wb_id, done_id;
  logic [LANES-1:0][11:0] issue_addr, wb_addr;
  logic [LANES-1:0][7:0] issue_be, wb_be;
  logic [LANES-1:0] issue_last;
  logic [238:0] cfg;
  int sent[LANES], received[LANES], grant_stalls[LANES];
  int done_cycle[LANES];
  int cycle_count=0, completed_lanes=0;
  logic [LANES-1:0] lanes_done;
  logic [63:0] exp_data [LANES][NWORDS];
  logic [11:0] exp_addr[LANES][NWORDS];
  logic [7:0] exp_be[LANES][NWORDS];

  function automatic logic [238:0] cfg_const(input logic [15:0] c);
    return {3'd0,16'shF000,16'sh1000,
            2'd0,2'd0,2'd0,2'd1,2'd1,2'd1,
            16'd0,16'd0,16'd0,c,
            16'd0,16'd0,16'd0,c,
            16'd0,16'd0,16'd0,c};
  endfunction
  function automatic logic [63:0] datum(input int l, input int w);
    return {16'(w*37+l*11+17), 16'(w*13-l*9-1500),
            16'(-w*21-l*7), 16'(w*9+l*31+177)};
  endfunction
  function automatic logic [63:0] expected(input logic [63:0] d,
                                           input logic [3:0] m);
    logic [63:0] v;
    v=d;
    for (int j=0; j<4; j++) if (m[j]) v[j*16 +: 16] = 16'hF123;
    return v;
  endfunction

  for(genvar g=0;g<LANES;g++) begin : gen_lanes
    camta_vfu #(.ID_W(4),.ADDR_W(12),.META_DEPTH(8)) dut (
      .clk_i(clk),.rst_ni(rst_n),
      .issue_valid_i(issue_valid[g]),.issue_ready_o(issue_ready[g]),
      .issue_data_i(issue_data[g]),.issue_mask_i(issue_mask[g]),
      .issue_id_i(issue_id[g]),.issue_addr_i(issue_addr[g]),
      .issue_be_i(issue_be[g]),.issue_last_i(issue_last[g]),
      .cfg_i(cfg),.wb_req_o(wb_req[g]),.wb_gnt_i(wb_gnt[g]),
      .wb_id_o(wb_id[g]),.wb_addr_o(wb_addr[g]),
      .wb_be_o(wb_be[g]),.wb_data_o(wb_data[g]),
      .done_id_o(done_id[g]),.done_valid_o(done_valid[g]),
      .idle_o(idle[g]));
  end

  initial begin : run_test
    rst_n=0;
    issue_valid='0; wb_gnt='0;
    issue_data='0; issue_mask='0; issue_id='0; issue_addr='0;
    issue_be='0; issue_last='0; lanes_done='0;
    cfg=cfg_const(16'hF123);
    for(int l=0;l<LANES;l++) begin
      sent[l]=0; received[l]=0; grant_stalls[l]=0; done_cycle[l]=-1;
    end
    repeat(5) @(negedge clk);
    rst_n=1;
    repeat(2) @(negedge clk);

    while (!(&lanes_done)) begin
      for(int l=0;l<LANES;l++) begin
        issue_valid[l] = sent[l]<NWORDS;
        issue_data[l]  = datum(l,sent[l]);
        issue_mask[l]  = 4'hF;
        issue_id[l]    = TEST_ID;
        issue_addr[l]  = 12'(l*256+sent[l]);
        issue_be[l]    = 8'hFF;
        issue_last[l]  = sent[l]==NWORDS-1;
        // Distinct per-lane grant schedules, with long targeted pauses.
        wb_gnt[l] = (cycle_count > 70+l*45) &&
                    ((cycle_count+7*l)% (13+3*l) > (5+l));
      end
      // Scoreboard captures requests and responses on the same rising edge.
      @(posedge clk);
      for(int l=0;l<LANES;l++) begin
        if(issue_valid[l] && issue_ready[l]) begin
          exp_data[l][sent[l]]=expected(issue_data[l],issue_mask[l]);
          exp_addr[l][sent[l]]=issue_addr[l];
          exp_be[l][sent[l]]=issue_be[l];
          sent[l]++;
        end
        if(wb_req[l] && !wb_gnt[l]) begin
          grant_stalls[l]++;
        end
        if(done_valid[l] && !(wb_req[l] && wb_gnt[l]))
          $fatal(1,"Lane %0d done before granted write",l);
        if(wb_req[l] && wb_gnt[l]) begin
          if(received[l] >= sent[l])
            $fatal(1,"Lane %0d unexpected writeback",l);
          if(wb_data[l] !== exp_data[l][received[l]] ||
             wb_addr[l] !== exp_addr[l][received[l]] ||
             wb_be[l] !== exp_be[l][received[l]] ||
             wb_id[l] !== TEST_ID)
            $fatal(1,"Lane %0d mismatch on word %0d",l,received[l]);
          if(done_valid[l] !== (received[l]==NWORDS-1))
            $fatal(1,"Lane %0d premature/missing last-word completion",l);
          if(done_valid[l]) begin
            if(done_id[l] !== TEST_ID || lanes_done[l])
              $fatal(1,"Lane %0d duplicate/wrong completion",l);
            lanes_done[l]=1'b1;
            done_cycle[l]=cycle_count;
            completed_lanes++;
            $display("Lane %0d completed cycle=%0d stalls=%0d",l,cycle_count,grant_stalls[l]);
          end
          received[l]++;
        end
      end
      cycle_count++;
      if(cycle_count>20000) $fatal(1,"Stress timeout");
      @(negedge clk);
    end
    issue_valid='0;
    wb_gnt='0;
    for(int l=0;l<LANES;l++) begin
      if(received[l]!=NWORDS || sent[l]!=NWORDS || grant_stalls[l]==0 || !idle[l])
        $fatal(1,"Lane %0d incomplete or no backpressure",l);
    end
    if(completed_lanes!=LANES)
      $fatal(1,"Expected all 4 completions");
    if(done_cycle[0]==done_cycle[1] && done_cycle[1]==done_cycle[2] &&
       done_cycle[2]==done_cycle[3])
      $fatal(1,"Completion not staggered: check stall schedules");
    $display("PASS: four CAMTA VFU lanes; %0d words/lane; all results, grants and staggered completions verified",NWORDS);
    $finish;
  end
endmodule
