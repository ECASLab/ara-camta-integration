`timescale 1ns/1ps
module tb_camta_cfg_gather;
  logic clk=0; always #5 clk=~clk;
  logic rst_n=0;
  logic start_valid,start_ready;
  logic [3:0] word_valid,word_ready;
  logic [3:0][63:0] word_data;
  logic stage_we,commit_valid,commit_ready,commit_ack,completion_valid,completion_ready,busy;
  logic [238:0] stage_data,active_cfg;
  logic pending,issue_enable;
  logic [238:0] expected;
  int stage_count=0,complete_count=0;
  camta_cfg_gather u_gather(
    .clk_i(clk),.rst_ni(rst_n),.start_valid_i(start_valid),.start_ready_o(start_ready),
    .word_valid_i(word_valid),.word_ready_o(word_ready),.word_data_i(word_data),
    .stage_we_o(stage_we),.stage_data_o(stage_data),.commit_valid_o(commit_valid),
    .commit_ready_i(commit_ready),.commit_ack_i(commit_ack),
    .completion_valid_o(completion_valid),.completion_ready_i(completion_ready),.busy_o(busy)
  );
  camta_shared_config #(.N_INST(4)) u_shared(
    .clk_i(clk),.rst_ni(rst_n),.stage_we_i(stage_we),.stage_data_i(stage_data),
    .commit_i(commit_valid && commit_ready),.idle_i(4'b1111),
    .active_cfg_o(active_cfg),.commit_ack_o(commit_ack),
    .commit_pending_o(pending),.issue_enable_o(issue_enable)
  );
  assign commit_ready = !pending && !stage_we;
  always @(posedge clk) if(rst_n) begin
    if(stage_we) stage_count <= stage_count+1;
    if(completion_valid && completion_ready) complete_count <= complete_count+1;
  end
  task automatic offer(input integer lane, input logic [63:0] data);
    @(negedge clk);
    word_data[lane]=data;
    word_valid[lane]=1'b1;
    do @(posedge clk); while(!word_ready[lane]);
    @(negedge clk);
    word_valid[lane]=1'b0;
  endtask
  initial begin
    start_valid=0; word_valid='0; word_data='0; completion_ready=0;
    repeat(4) @(negedge clk);
    rst_n=1;
    @(negedge clk); start_valid=1;
    @(negedge clk); start_valid=0;
    offer(2,64'hfedcba9876543210);
    offer(0,64'h0123456789abcdef);
    offer(3,64'hff00112233445566);
    offer(1,64'h8899aabbccddeeff);
    expected=239'({64'hff00112233445566,64'hfedcba9876543210,
                    64'h8899aabbccddeeff,64'h0123456789abcdef});
    wait(completion_valid);
    if(active_cfg !== expected) $fatal(1,"configuration mismatch: %h != %h", active_cfg, expected);
    if(stage_count != 1) $fatal(1,"stage count %0d",stage_count);
    repeat(3) @(negedge clk);
    if(!completion_valid) $fatal(1,"completion not held under stall");
    completion_ready=1;
    @(negedge clk); completion_ready=0;
    repeat(2) @(negedge clk);
    if(busy || complete_count != 1) $fatal(1,"completion handshake failed");
    $display("PASS camta_cfg_gather out-of-order arrivals, exact pack, stage/commit/ack, completion stall");
    $finish;
  end
  initial begin #10000; $fatal(1,"timeout"); end
endmodule
