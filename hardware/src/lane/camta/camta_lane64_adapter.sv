// Standalone Ara-lane proof of concept: one 16-bit CAMTA per 64-bit word.
// Exactly one word can be outstanding. Mask=0 preserves the original 16-bit
// element (undisturbed policy). This is NOT yet an Ara VALU integration.
module camta_lane64_adapter #(
  parameter int FIFO_DEPTH = 8
)(
  input  logic clk_i,
  input  logic rst_ni,
  input  logic word_valid_i,
  output logic word_ready_o,
  input  logic [63:0] word_data_i,
  input  logic [3:0] word_mask_i,
  output logic result_valid_o,
  input  logic result_ready_i,
  output logic [63:0] result_data_o,
  input  logic [238:0] cfg_i,
  output logic idle_o
);
  typedef enum logic [1:0] {IDLE, RUN, OUTPUT} state_e;
  state_e state_q;
  logic [63:0] original_q, assembled_q;
  logic [3:0] mask_q;
  logic [2:0] sent_q, received_q; // range 0..4
  logic stream_in_valid, stream_in_ready;
  logic stream_out_valid, stream_out_ready;
  logic signed [15:0] stream_in_data, stream_out_data;
  logic stream_idle;
  logic [63:0] result_after_pop;

  assign word_ready_o = (state_q == IDLE);
  assign result_valid_o = (state_q == OUTPUT);
  assign result_data_o = assembled_q;
  assign idle_o = (state_q == IDLE) && stream_idle;

  assign stream_in_valid = (state_q == RUN) && (sent_q < 3'd4);
  // Each of four elements is issued, even if masked off. Doing so simplifies
  // ordering and keeps CAMTA's four-cycle stream pipeline uninterrupted.
  assign stream_in_data = original_q[16*sent_q[1:0] +: 16];
  assign stream_out_ready = (state_q == RUN) && (received_q < 3'd4);

  always_comb begin
    result_after_pop = assembled_q;
    if (stream_out_valid && stream_out_ready) begin
      result_after_pop[16*received_q[1:0] +: 16] =
        mask_q[received_q[1:0]] ? stream_out_data :
        original_q[16*received_q[1:0] +: 16];
    end
  end

  camta_stream_adapter #(.FIFO_DEPTH(FIFO_DEPTH)) u_stream (
    .clk_i(clk_i), .rst_ni(rst_ni),
    .in_valid_i(stream_in_valid), .in_ready_o(stream_in_ready),
    .in_data_i(stream_in_data),
    .out_valid_o(stream_out_valid), .out_ready_i(stream_out_ready),
    .out_data_o(stream_out_data), .cfg_i(cfg_i), .idle_o(stream_idle)
  );

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= IDLE;
      original_q <= '0;
      assembled_q <= '0;
      mask_q <= '0;
      sent_q <= '0;
      received_q <= '0;
    end else begin
      case (state_q)
        IDLE: begin
          if (word_valid_i && word_ready_o) begin
            original_q <= word_data_i;
            assembled_q <= word_data_i;
            mask_q <= word_mask_i;
            sent_q <= '0;
            received_q <= '0;
            state_q <= RUN;
          end
        end
        RUN: begin
          if (stream_in_valid && stream_in_ready)
            sent_q <= sent_q + 3'd1;
          if (stream_out_valid && stream_out_ready) begin
            assembled_q <= result_after_pop;
            received_q <= received_q + 3'd1;
            if (received_q == 3'd3) begin
              assert (sent_q == 3'd4)
                else $fatal(1,"CAMTA lane output arrived before all four inputs launched");
              state_q <= OUTPUT;
            end
          end
        end
        OUTPUT: begin
          if (result_valid_o && result_ready_i)
            state_q <= IDLE;
        end
        default: state_q <= IDLE;
      endcase
    end
  end
endmodule
