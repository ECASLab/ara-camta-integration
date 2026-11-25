`timescale 1ns/1ps
module tb_camta_bridge;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0;
  logic cmd_valid=0, cmd_ready, cmd_reject;
  logic [3:0] cmd_id=4'h5;
  logic [4:0] cmd_vd=5'd3;
  logic [12:0] cmd_vl=13'd7, cmd_vstart=0;
  logic vm=1, sew16=1, lmul1=1, committed=1, engine_idle=1;
  logic [238:0] cfg=239'h123456789;
  logic [63:0] operand_data=64'h0004_0003_0002_0001;
  logic operand_valid=0, operand_ready;
  logic issue_valid, issue_ready=0;
  logic [63:0] issue_data;
  logic [3:0] issue_mask;
  logic [3:0] issue_id;
  logic [11:0] issue_addr;
  logic [7:0] issue_be;
  logic issue_last;
  logic [238:0] issue_cfg;
  logic busy;
  int issued=0;
  camta_issue_bridge dut (
    .clk_i(clk),.rst_ni(rst_n),.cmd_valid_i(cmd_valid),.cmd_ready_o(cmd_ready),
    .cmd_reject_o(cmd_reject),.cmd_id_i(cmd_id),.cmd_vd_i(cmd_vd),
    .cmd_vl_i(cmd_vl),.cmd_vstart_i(cmd_vstart),.cmd_vm_i(vm),
    .cmd_sew16_i(sew16),.cmd_lmul1_i(lmul1),.config_committed_i(committed),
    .config_i(cfg),.operand_data_i(operand_data),.operand_valid_i(operand_valid),
    .operand_ready_o(operand_ready),.issue_valid_o(issue_valid),
    .issue_ready_i(issue_ready),.issue_data_o(issue_data),.issue_mask_o(issue_mask),
    .issue_id_o(issue_id),.issue_addr_o(issue_addr),.issue_be_o(issue_be),
    .issue_last_o(issue_last),.issue_cfg_o(issue_cfg),
    .engine_idle_i(engine_idle),.busy_o(busy)
  );
  initial begin
    repeat (3) @(negedge clk);
    rst_n=1;
    // Uncommitted configuration must block admission.
    committed=0; cmd_valid=1;
    #1; if(cmd_ready) $fatal(1,"accepted without committed configuration");
    @(negedge clk); committed=1;
    #1; if(!cmd_ready || cmd_reject) $fatal(1,"legal command not ready");
    @(negedge clk); cmd_valid=0;
    operand_valid=1;
    // Exercise output stall: cursor/address/config must stay constant.
    repeat (3) begin
      #1; if(!issue_valid || operand_ready || issue_addr!=12'd48 || issue_be!=8'hff || issue_last) $fatal(1,"stall metadata incorrect");
      if(issue_cfg!=cfg) $fatal(1,"configuration not captured");
      @(negedge clk);
    end
    // Consume first 4 elements.
    issue_ready=1;
    #1; if(!issue_valid || issue_mask!=4'hf || issue_last || issue_id!=4'h5) $fatal(1,"first issue wrong");
    @(negedge clk); issued=issued+1;
    issue_ready=0;
    #1; if(issue_addr!=12'd49 || issue_be!=8'h3f || issue_mask!=4'h7 || !issue_last) $fatal(1,"tail metadata incorrect");
    // Stall tail and change live cfg: latched config must stay stable.
    cfg=239'habcdef; engine_idle=0;
    repeat (2) begin
      @(negedge clk);
      #1; if(issue_cfg!=239'h123456789 || operand_ready) $fatal(1,"tail stall/config unstable");
    end
    issue_ready=1;
    @(negedge clk); issued=issued+1;
    issue_ready=0;
    #1; if(busy || issue_valid || issued!=2) $fatal(1,"completion of issue stream incorrect");
    // A busy engine must block command admission even if metadata is free.
    cmd_valid=1;
    #1; if(cmd_ready) $fatal(1,"accepted while engine non-idle");
    cmd_valid=0;
    $display("PASS: bridge config admission, stalls, address, tail, issue count");
    $finish;
  end
endmodule
