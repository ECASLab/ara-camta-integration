// Stage 3D.3E: elastic handshake bridge between CAMTA operand queue,
// one-outstanding-instruction metadata generator, and camta_vfu.
// Supported: unmasked, SEW16, LMUL=1. Configuration is explicitly qualified.
// This module does NOT decode instructions or retire zero-length commands.
module camta_issue_bridge #(
  parameter int ID_W=4,
  parameter int ADDR_W=12,
  parameter int LEN_W=13,
  parameter int WORDS_PER_VREG=16
)(
  input  logic clk_i, rst_ni,
  input  logic cmd_valid_i,
  output logic cmd_ready_o,
  output logic cmd_reject_o,
  input  logic [ID_W-1:0] cmd_id_i,
  input  logic [4:0] cmd_vd_i,
  input  logic [LEN_W-1:0] cmd_vl_i,
  input  logic [LEN_W-1:0] cmd_vstart_i,
  input  logic cmd_vm_i, cmd_sew16_i, cmd_lmul1_i,
  input  logic config_committed_i,
  input  logic [238:0] config_i,
  input  logic [63:0] operand_data_i,
  input  logic operand_valid_i,
  output logic operand_ready_o,
  output logic issue_valid_o,
  input  logic issue_ready_i,
  output logic [63:0] issue_data_o,
  output logic [3:0] issue_mask_o,
  output logic [ID_W-1:0] issue_id_o,
  output logic [ADDR_W-1:0] issue_addr_o,
  output logic [7:0] issue_be_o,
  output logic issue_last_o,
  output logic [238:0] issue_cfg_o,
  input  logic engine_idle_i,
  output logic busy_o
);
  logic meta_cmd_ready, meta_cmd_reject;
  logic meta_operand_ready, meta_result_valid, meta_busy;
  logic [ID_W-1:0] meta_id;
  logic [ADDR_W-1:0] meta_addr;
  logic [7:0] meta_be;
  logic [3:0] meta_mask;
  logic meta_last;
  logic [238:0] config_q;
  logic config_allowed;
  assign config_allowed = config_committed_i && engine_idle_i;
  // Reject unsupported instructions, but do not accept commands while busy.
  assign cmd_ready_o = meta_cmd_ready && config_allowed;
  assign cmd_reject_o = cmd_valid_i && cmd_ready_o && meta_cmd_reject;

  camta_issue_metadata #(
    .ID_W(ID_W), .ADDR_W(ADDR_W), .LEN_W(LEN_W),
    .WORDS_PER_VREG(WORDS_PER_VREG)
  ) u_meta (
    .clk_i(clk_i), .rst_ni(rst_ni),
    .cmd_valid_i(cmd_valid_i && config_allowed),
    .cmd_ready_o(meta_cmd_ready),
    .cmd_id_i(cmd_id_i), .cmd_vd_i(cmd_vd_i),
    .cmd_vl_i(cmd_vl_i), .cmd_vstart_i(cmd_vstart_i),
    .cmd_vm_i(cmd_vm_i), .cmd_sew16_i(cmd_sew16_i),
    .cmd_lmul1_i(cmd_lmul1_i), .cmd_reject_o(meta_cmd_reject),
    .operand_valid_i(operand_valid_i), .operand_ready_o(meta_operand_ready),
    .result_ready_i(issue_ready_i), .result_valid_o(meta_result_valid),
    .result_id_o(meta_id), .result_addr_o(meta_addr),
    .result_be_o(meta_be), .result_mask_o(meta_mask),
    .result_last_o(meta_last), .busy_o(meta_busy)
  );
  assign issue_valid_o = meta_result_valid;
  assign issue_data_o = operand_data_i;
  assign issue_mask_o = meta_mask;
  assign issue_id_o = meta_id;
  assign issue_addr_o = meta_addr;
  assign issue_be_o = meta_be;
  assign issue_last_o = meta_last;
  assign issue_cfg_o = config_q;
  assign operand_ready_o = meta_operand_ready;
  assign busy_o = meta_busy;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) config_q <= '0;
    else if (cmd_valid_i && cmd_ready_o && !meta_cmd_reject &&
             cmd_vl_i != cmd_vstart_i)
      config_q <= config_i;
  end
`ifndef SYNTHESIS
  always_ff @(posedge clk_i) if (rst_ni) begin
    assert (!(operand_ready_o && !issue_ready_i));
    assert (!(issue_valid_o && !meta_busy));
  end
`endif
endmodule
