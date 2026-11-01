// Shared *logical* configuration for N CAMTA stream adapters.
// Interface protocol:
//  - stage_we writes a complete next configuration image.
//  - commit captures staging into pending_snapshot (not later stage writes).
//  - new launches are blocked from the commit edge through acknowledgment.
//  - switch is atomic and only after ALL adapters are idle.
//  - commit while pending and simultaneous stage_we+commit are forbidden.
//  - reset active configuration is zero; software must commit before evaluation.
module camta_shared_config #(
  parameter int N_INST = 4
)(
  input  logic clk_i,
  input  logic rst_ni,
  input  logic stage_we_i,
  input  logic [238:0] stage_data_i,
  input  logic commit_i,
  input  logic [N_INST-1:0] idle_i,
  output logic [238:0] active_cfg_o,
  output logic commit_ack_o,
  output logic commit_pending_o,
  output logic issue_enable_o
);
  logic [238:0] staging_q;
  logic [238:0] pending_snapshot_q;
  logic pending_q;

  // The data source MUST qualify input valid with issue_enable_o.
  // This prevents new accepts on the same rising edge as commit_i.
  assign issue_enable_o = !(pending_q || commit_i);
  assign commit_pending_o = pending_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      staging_q          <= '0;
      pending_snapshot_q <= '0;
      active_cfg_o       <= '0;
      pending_q          <= 1'b0;
      commit_ack_o       <= 1'b0;
    end else begin
      commit_ack_o <= 1'b0;
      if (stage_we_i) staging_q <= stage_data_i;
      if (commit_i) begin
        assert (!pending_q) else $fatal(1, "Overlapping CAMTA commits");
        assert (!stage_we_i) else $fatal(1, "Simultaneous stage write and commit");
        if (&idle_i) begin
          active_cfg_o <= staging_q;
          commit_ack_o <= 1'b1;
        end else begin
          pending_snapshot_q <= staging_q;
          pending_q <= 1'b1;
        end
      end else if (pending_q && (&idle_i)) begin
        active_cfg_o <= pending_snapshot_q;
        commit_ack_o <= 1'b1;
        pending_q <= 1'b0;
      end
    end
  end
endmodule
