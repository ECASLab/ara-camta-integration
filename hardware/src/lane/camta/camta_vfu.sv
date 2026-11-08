// CAMTA dedicated-VFU execution boundary, standalone Ara-facing prototype.
// Input is a tagged, already-addressed 64-bit VRF word. The lane sequencer,
// operand queues, mask ownership and address generation remain external.
// In-order metadata FIFO follows the in-order buffered CAMTA datapath.
// A word marked last generates a done pulse ONLY upon VRF writeback grant.
// CONFIGURATION MUST REMAIN STABLE from first issue until idle_o.
module camta_vfu #(
  parameter int ID_W = 4,
  parameter int ADDR_W = 12,
  parameter int META_DEPTH = 8,
  parameter bit CAMTA_PARALLEL = 1'b0,
  parameter int PTR_W = $clog2(META_DEPTH),
  parameter int CNT_W = $clog2(META_DEPTH+1)
)(
  input  logic clk_i, rst_ni,
  input  logic issue_valid_i,
  output logic issue_ready_o,
  input  logic [63:0] issue_data_i,
  input  logic [3:0] issue_mask_i,
  input  logic [ID_W-1:0] issue_id_i,
  input  logic [ADDR_W-1:0] issue_addr_i,
  input  logic [7:0] issue_be_i,
  input  logic issue_last_i,
  input  logic [238:0] cfg_i,
  output logic wb_req_o,
  input  logic wb_gnt_i,
  output logic [ID_W-1:0] wb_id_o,
  output logic [ADDR_W-1:0] wb_addr_o,
  output logic [7:0] wb_be_o,
  output logic [63:0] wb_data_o,
  output logic [ID_W-1:0] done_id_o,
  output logic done_valid_o,
  output logic idle_o
);
  localparam logic [CNT_W-1:0] META_LIMIT = CNT_W'(META_DEPTH);
  typedef struct packed {
    logic [ID_W-1:0] id;
    logic [ADDR_W-1:0] addr;
    logic [7:0] be;
    logic last;
  } meta_t;
  meta_t meta_q [0:META_DEPTH-1];
  logic [PTR_W-1:0] rd_q, wr_q;
  logic [CNT_W-1:0] count_q;
  logic data_in_ready, data_out_valid, data_idle;
  logic [63:0] data_out;
  logic push, pop;

  initial assert (META_DEPTH >= 2 && ((META_DEPTH & (META_DEPTH-1)) == 0))
    else $fatal(1,"META_DEPTH must be a power of two >= 2");

  assign issue_ready_o = data_in_ready && (count_q < META_LIMIT);
  assign push = issue_valid_i && issue_ready_o;
  assign wb_req_o = data_out_valid && (count_q != 0);
  assign pop = wb_req_o && wb_gnt_i;
  assign wb_data_o = data_out;
  assign wb_id_o = meta_q[rd_q].id;
  assign wb_addr_o = meta_q[rd_q].addr;
  assign wb_be_o = meta_q[rd_q].be;
  assign done_valid_o = pop && meta_q[rd_q].last;
  assign done_id_o = meta_q[rd_q].id;
  assign idle_o = data_idle && (count_q == 0);

  generate if (CAMTA_PARALLEL) begin : gen_parallel
    camta_lane64_parallel #(.INPUT_DEPTH(4), .OUTPUT_DEPTH(8)) u_engine (
      .clk_i(clk_i), .rst_ni(rst_ni),
      .word_valid_i(push), .word_ready_o(data_in_ready),
      .word_data_i(issue_data_i), .word_mask_i(issue_mask_i),
      .result_valid_o(data_out_valid), .result_ready_i(pop),
      .result_data_o(data_out), .cfg_i(cfg_i), .idle_o(data_idle)
    );
  end else begin : gen_serial
  camta_lane64_buffered #(.WORD_DEPTH(4)) u_engine (
    .clk_i(clk_i), .rst_ni(rst_ni),
    .word_valid_i(push), .word_ready_o(data_in_ready),
    .word_data_i(issue_data_i), .word_mask_i(issue_mask_i),
    .result_valid_o(data_out_valid), .result_ready_i(pop),
    .result_data_o(data_out), .cfg_i(cfg_i), .idle_o(data_idle)
  );

  end endgenerate

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      wr_q <= '0;
      rd_q <= '0;
      count_q <= '0;
    end else begin
      if (push) begin
        meta_q[wr_q] <= '{id:issue_id_i, addr:issue_addr_i,
                          be:issue_be_i, last:issue_last_i};
        wr_q <= wr_q + 1'b1;
      end
      if (pop) rd_q <= rd_q + 1'b1;
      case ({push,pop})
        2'b10: count_q <= count_q + 1'b1;
        2'b01: count_q <= count_q - 1'b1;
        default: ;
      endcase
      assert (count_q <= META_LIMIT) else $fatal(1,"CAMTA metadata overflow");
      assert (!(data_out_valid && count_q == 0))
        else $fatal(1,"CAMTA result without metadata");
    end
  end
endmodule
