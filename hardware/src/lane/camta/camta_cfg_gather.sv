// Experimental CAMTA configuration gather engine.
// IMPORTANT: This is an integration candidate, NOT connected to Ara's VRF.
// Inputs must be delivered in architectural order: lane 0 = bits 63:0,
// lane 1 = bits 127:64, lane 2 = bits 191:128, lane 3 = bits 255:192.
// Ara's physical VRF shuffling must be checked before driving these ports.
module camta_cfg_gather #(
  parameter int unsigned LANES = 4,
  parameter int unsigned WORD_W = 64,
  parameter int unsigned CFG_W = 239
)(
  input  logic clk_i,
  input  logic rst_ni,
  input  logic start_valid_i,
  output logic start_ready_o,
  input  logic [LANES-1:0] word_valid_i,
  output logic [LANES-1:0] word_ready_o,
  input  logic [LANES-1:0][WORD_W-1:0] word_data_i,
  output logic stage_we_o,
  output logic [CFG_W-1:0] stage_data_o,
  output logic commit_valid_o,
  input  logic commit_ready_i,
  input  logic commit_ack_i,
  output logic completion_valid_o,
  input  logic completion_ready_i,
  output logic busy_o
);
  // Collect each VRF word exactly once; stall the source after acceptance.
  typedef enum logic [1:0] {IDLE, COLLECT, COMMIT, COMPLETE} state_t;
  state_t state_q;
  logic [LANES-1:0] seen_q;
  logic [LANES-1:0][WORD_W-1:0] words_q;
  logic committed_q;
  logic [LANES-1:0] fire;
  logic [LANES-1:0] seen_next;
  logic [LANES-1:0][WORD_W-1:0] words_next;

  initial begin
    assert (LANES * WORD_W >= CFG_W);
  end
  assign start_ready_o = (state_q == IDLE);
  assign word_ready_o = (state_q == COLLECT) ? ~seen_q : '0;
  assign fire = word_valid_i & word_ready_o;
  assign seen_next = seen_q | fire;
  always_comb begin
    words_next = words_q;
    for (int k = 0; k < LANES; k++)
      if (fire[k]) words_next[k] = word_data_i[k];
  end
  // Feed the staging register on the edge that accepts the last missing
  // word. The staging register sees the fully assembled NEXT values.
  assign stage_we_o = (state_q == COLLECT) && (&seen_next) && !( &seen_q );
  assign stage_data_o = CFG_W'(words_next);
  assign commit_valid_o = (state_q == COMMIT) && !committed_q;
  assign completion_valid_o = (state_q == COMPLETE);
  assign busy_o = (state_q != IDLE);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= IDLE;
      seen_q <= '0;
      words_q <= '0;
      committed_q <= 1'b0;
    end else begin
      case (state_q)
        IDLE: if (start_valid_i && start_ready_o) begin
          seen_q <= '0;
          words_q <= '0;
          committed_q <= 1'b0;
          state_q <= COLLECT;
        end
        COLLECT: begin
          seen_q <= seen_next;
          words_q <= words_next;
          if (&seen_next) state_q <= COMMIT;
        end
        COMMIT: begin
          if (commit_valid_o && commit_ready_i) committed_q <= 1'b1;
          // Acknowledge is allowed in the same cycle as commit acceptance
          // or later, depending on the shared config interface.
          if (commit_ack_i && (committed_q || (commit_valid_o && commit_ready_i)))
            state_q <= COMPLETE;
        end
        COMPLETE: if (completion_valid_o && completion_ready_i)
          state_q <= IDLE;
        default: state_q <= IDLE;
      endcase
    end
  end
`ifndef SYNTHESIS
  always_ff @(posedge clk_i) if (rst_ni) begin
    assert (!(stage_we_o && commit_valid_o));
    assert (!(commit_ack_i && !committed_q && !(commit_valid_o && commit_ready_i)));
  end
`endif
endmodule
