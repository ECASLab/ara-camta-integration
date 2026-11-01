// CAMTA Stage 3D.3D: lane-local metadata generator.
// One outstanding CAMTA instruction per lane. Supports vm=1, SEW16,
// aligned vstart, LMUL=1; other cases MUST be rejected upstream.
// Destination address is Ara's word-indexed vaddr(vd,NrLanes,VLEN).
module camta_issue_metadata #(
  parameter int ID_W=4,
  parameter int ADDR_W=12,
  parameter int LEN_W=13,
  parameter int WORDS_PER_VREG=16
)(
  input logic clk_i, rst_ni,
  input logic cmd_valid_i,
  output logic cmd_ready_o,
  input logic [ID_W-1:0] cmd_id_i,
  input logic [4:0] cmd_vd_i,
  input logic [LEN_W-1:0] cmd_vl_i, // lane-local element count
  input logic [LEN_W-1:0] cmd_vstart_i, // lane-local element start
  input logic cmd_vm_i,
  input logic cmd_sew16_i,
  input logic cmd_lmul1_i,
  output logic cmd_reject_o,
  input logic operand_valid_i,
  output logic operand_ready_o,
  input logic result_ready_i,
  output logic result_valid_o,
  output logic [ID_W-1:0] result_id_o,
  output logic [ADDR_W-1:0] result_addr_o,
  output logic [7:0] result_be_o,
  output logic [3:0] result_mask_o,
  output logic result_last_o,
  output logic busy_o
);
  logic busy_q;
  logic [ID_W-1:0] id_q;
  logic [4:0] vd_q;
  logic [LEN_W-1:0] vl_q, cursor_q;
  logic [3:0] active_mask;
  logic [LEN_W:0] remaining;
  logic [ADDR_W-1:0] address_word;
  logic legal;

  assign legal = cmd_vm_i && cmd_sew16_i && cmd_lmul1_i &&
                 (cmd_vstart_i[1:0] == 2'b00) &&
                 (cmd_vl_i > cmd_vstart_i) &&
                 (cmd_vl_i <= LEN_W'(WORDS_PER_VREG*4));
  assign cmd_ready_o = !busy_q;
  assign cmd_reject_o = cmd_valid_i && cmd_ready_o && !legal;
  assign remaining = {1'b0,vl_q} - {1'b0,cursor_q};
  always_comb begin
    active_mask = 4'b0000;
    for (int n=0; n<4; n++)
      active_mask[n] = remaining > (LEN_W+1)'(n);
  end
  assign address_word = ADDR_W'(vd_q * WORDS_PER_VREG) + ADDR_W'(cursor_q >> 2);
  assign result_valid_o = busy_q && operand_valid_i;
  assign operand_ready_o = busy_q && result_ready_i;
  assign result_id_o = id_q;
  assign result_addr_o = address_word;
  assign result_mask_o = active_mask;
  assign result_be_o = {{2{active_mask[3]}},{2{active_mask[2]}},
                        {2{active_mask[1]}},{2{active_mask[0]}}};
  assign result_last_o = remaining <= (LEN_W+1)'(4);
  assign busy_o = busy_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      busy_q <= 1'b0;
      id_q <= '0;
      vd_q <= '0;
      vl_q <= '0;
      cursor_q <= '0;
    end else begin
      if (cmd_valid_i && cmd_ready_o && legal && (cmd_vl_i != cmd_vstart_i)) begin
        busy_q <= 1'b1;
        id_q <= cmd_id_i;
        vd_q <= cmd_vd_i;
        vl_q <= cmd_vl_i;
        cursor_q <= cmd_vstart_i;
      end
      if (result_valid_o && result_ready_i) begin
        if (result_last_o) busy_q <= 1'b0;
        else cursor_q <= cursor_q + LEN_W'(4);
      end
    end
  end
endmodule
