`include "ve_defines.v"
module  vc_mvp_ctrl
#(  parameter MAX_BLK_SZ = 2, // 3:(blk32, blk16, blk8), 2:(blk16, blk8), 1:blk8
    parameter NUM_REF = 2,
    parameter VC_CTU_X_NB = 7,
    parameter VC_CTU_Y_NB = 7,
    parameter AMVP_OR_MRG = 1   // 1:amvp, 0:merge
)
(
// output

output      [3:0]           cur_ref_idx,
output      [2:0]           cu_blk_en,
output      [2:0][13:0]     cu_cmd_out,
output      [2:0]           empty_n,
output                      blk_sz_lat,
output      [2:0]           n_blk_sz,
// neib
output                      neib_cu_start,
// cand
output                      cand_cu_start,
// mode
output  reg [MAX_BLK_SZ-1:0]pop,
// dbg
output  [6:0]               dbg_fsm_mvp_cs,

// input

input                       clk_vc,
input                       vc_rst_z,
input                       reg_avc_mode,
input                       reg_i_slice,
input                       reg_slice_go,
input   [ 3:0]              reg_num_ref_l0_act_m1,
// CTU Layer
input                       cur_ctu_start,
// CU Layer
input   [ 2:0]              cur_cu_start,
input   [ 2:0]              cur_cu_x,
input   [ 2:0]              cur_cu_y,
input   [ 2:0][ 2:0]        cur_cu_b_avail,
input   [ 2:0][ 1:0]        cur_cu_a_avail,
input                       cur_cu_is_zmv,
input                       cur_cu_is_skip,
input                       cur_cu_terminate,
input   [2:0]               is_pic_right,
// neib
input                       neib_done_con,
// cand
input                       cand_blk_done,
input                       cand_blk_idle,
//============================================================
//  AVC Decoder mode ports (codec_mode=1 instance; merge 2026-10-26).
//  Port reuse (2026-10-27): the dec instance receives its transaction
//  coordinates/availability/skip through the encoder data ports
//  (cur_cu_x/y/a_avail/b_avail/is_skip) -- the top muxes dec values onto
//  them; completion comes back on neib_done_con/cand_blk_done.  Enc
//  instances leave the dec-only ports unconnected; enc logic never
//  reads them.
//============================================================
input                           codec_mode,
// dec command in (parsed CCU syntax)
input                           ccu2irpu_valid,
input       [1:0][15:0]         ccu2irpu_mvd,
input       [3:0]               ccu2irpu_ref_idx,
input                           ccu2irpu_part_mode,
input       [1:0]               ccu2irpu_sub_idx,
// dec completion in (qualified neib_done is composed at top)
input                           dec_recon_done,
input                           dec_mc_commit,
// dec context out
output      [1:0][15:0]         dec_mvd,
output      [3:0]               dec_ref_idx,
output                          dec_is_skip,
output                          dec_part_mode,
output      [1:0]               dec_sub_idx,
output      [2:0]               dec_cux,
output      [2:0]               dec_cuy,
output                          dec_busy,
output                          irpu2ccu_rdy_dec,
// dec stage pulses out
output                          dec_neib_start,
output                          dec_cand_start,
output                          dec_recon_start,
output                          dec_send,
// dec AMVP-side adapter outputs (muxed into vc_mvp_get_neib at top)
output                          dec_amvp_cu_start,
output      [2:0][13:0]         dec_amvp_cmd_out,
output      [1:0][2:0]          dec_cmdq_empty_n,
output      [2:0]               dec_amvp_blk_sz,
output      [2:0]               dec_n_blk_sz_amvp,
output                          dec_blk_sz_lat_amvp,
output      [16:0]              dec_selected_cu_cmd
);

// local parameter

localparam  AMVP_IDLE = 0,
            AMVP_WAIT_CU_START = 1,
            AMVP_WAIT_NEIB_DONE= 2,
            AMVP_CAND_BLK8= 3,
            AMVP_CAND_BLK16= 4,
            AMVP_CAND_BLK32= 5,
            AMVP_BLK_DONE = 6;

// register declaration

reg     [ 3:0]  ref_idx [0:MAX_BLK_SZ-1] ;
reg     [ 6:0]  fsm_mvp_cs;
reg             blk_sz_smallest_only;

// wire declaration

reg     [ 6:0]  fsm_mvp_ns;
reg     [MAX_BLK_SZ-1:0]        push;
//reg   [MAX_BLK_SZ-1:0]        pop;
wire    [MAX_BLK_SZ-1:0]        full_n;
//wire  [MAX_BLK_SZ-1:0]        empty_n;
wire    [MAX_BLK_SZ-1:0]        n_empty_n;
reg     [MAX_BLK_SZ-1:0][13:0]  cu_cmdq_in; 
wire    [MAX_BLK_SZ-1:0][13:0]  cu_cmdq_out; 
//reg   [13+2:0]    cu_cmd_out; // cu_cmdq_out, with blk_sz
reg     [MAX_BLK_SZ-1:0]        chk_ref_done;
reg     [MAX_BLK_SZ-1:0]        cur_ref_upd;
reg     [MAX_BLK_SZ-1:0]        chk_ref_equal;
wire    [2:0]       cux;
wire    [2:0]       cuy;
wire    [2:0]       cand_blk_sz;
wire    [2:0]       cmdq_cu_start;
wire    [3:0]       num_ref;
wire    [3:0]       num_ref_m1;
wire    [3:0]       ref_idx_sel;
wire                neib_cu_start_w;

genvar              sz;

// combinational logic

assign dbg_fsm_mvp_cs = fsm_mvp_cs;

assign cu_blk_en[0] =  fsm_mvp_cs[AMVP_CAND_BLK8];
assign cu_blk_en[1] =  fsm_mvp_cs[AMVP_CAND_BLK16];
assign cu_blk_en[2] =  fsm_mvp_cs[AMVP_CAND_BLK32];

assign num_ref = reg_num_ref_l0_act_m1 + 1;
assign num_ref_m1 = reg_num_ref_l0_act_m1;

// cux[0+:3], cuy[3+:3], avail_b[6+:3], avail_a[9+:2], zmv[11], skip[12], term[13]
always@(*) begin : ccu_cmd_queue_blk
    integer i;
    for( i=0 ; i<MAX_BLK_SZ ; i=i+1 ) begin
        // cu_cmdq_in
        cu_cmdq_in[i] = {   
                            cur_cu_terminate,       // 13
                            cur_cu_is_skip,         // 12
                            cur_cu_is_zmv,          // 11       
                            cur_cu_a_avail[i][1:0], // 10:9
                            {reg_avc_mode & (AMVP_OR_MRG == 1) & ~is_pic_right[i] ? 1'b0 : cur_cu_b_avail[i][2], cur_cu_b_avail[i][1:0]},   // 8:6
                            cur_cu_y,               // 5:3
                            cur_cu_x                // 2:0
                        };
    end
end

generate
    if(AMVP_OR_MRG==1) begin : gen_amvp_ccu_cmd_push_pop_blk

        always@(*) begin : for_amvp_ccu_cmd_push_pop_blk
            integer i;
            for( i=0 ; i<MAX_BLK_SZ ; i=i+1 ) begin
                // push
                push[i] = cur_cu_start[i] & ~reg_i_slice & !cur_cu_is_skip & !cur_cu_terminate;

                // pop
                if( cand_blk_sz[i] & cand_blk_done )
                    pop[i] = ref_idx[i] == num_ref_m1;
                else
                    pop[i] = 0;

                // chk_ref_done
                chk_ref_done[i] = ref_idx[i] == (num_ref);

                // cur_ref_upd
                if(i==0 )
                    cur_ref_upd[i] = ref_idx[i] == cur_ref_idx;
                else
                    cur_ref_upd[i] = ref_idx[i] > cur_ref_idx;

                // chk_ref_equal
                chk_ref_equal[i] = (ref_idx[i] == cur_ref_idx);
            end // for
        end // always
    end // if parameter

    else begin : gen_mrg_ccu_cmd_push_pop_blk

        always@(*) begin : for_mrg_ccu_cmd_push_pop_blk
            integer i;
            for( i=0 ; i<MAX_BLK_SZ ; i=i+1 ) begin
                // push
                push[i] = cur_cu_start[i] & ~reg_i_slice & !cur_cu_is_zmv & !cur_cu_terminate;

                // pop
                if( cand_blk_sz[i] & cand_blk_done )
                    pop[i] = 1;
                else
                    pop[i] = 0;
            end
        end // always
    end // if parameter
endgenerate
        
generate
    if( MAX_BLK_SZ == 2 & AMVP_OR_MRG==1) begin : cu_cmd_out_amvp_max_16_blk
        assign cu_cmd_out[2] = 0;
        assign cu_cmd_out[1:0] = cu_cmdq_out[1:0];
        assign empty_n[2] = 0;
        assign cmdq_cu_start[2] = 0;
        assign cmdq_cu_start[1] = fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[1];
        assign cmdq_cu_start[0] = fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[0];
        assign ref_idx_sel = cand_blk_sz[1] ? ref_idx[1] : ref_idx[0];
        /*
        assign cand_cu_start = (fsm_mvp_cs[AMVP_WAIT_NEIB_DONE] & neib_done_con) |
                                (fsm_mvp_cs[AMVP_CAND_BLK8]    & cand_blk_idle);
        */
        assign cand_cu_start = (fsm_mvp_cs[AMVP_CAND_BLK8]   & !cand_blk_done) |
                               (fsm_mvp_cs[AMVP_CAND_BLK16]  & !cand_blk_done);
    end
    else if(MAX_BLK_SZ == 3 & AMVP_OR_MRG==1)begin : cu_cmd_out_amvp_max_32_blk
        assign cu_cmd_out[2:0] = cu_cmdq_out[2:0];
        assign cmdq_cu_start[2] = fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[2];
        assign cmdq_cu_start[1] = fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[1];
        assign cmdq_cu_start[0] = fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[0];
        assign ref_idx_sel = cand_blk_sz[1] ? ref_idx[1] :
                                                 ref_idx[0];
        assign cand_cu_start = (fsm_mvp_cs[AMVP_CAND_BLK8]  & !cand_blk_done) |
                               (fsm_mvp_cs[AMVP_CAND_BLK16] & !cand_blk_done) |
                               (fsm_mvp_cs[AMVP_CAND_BLK32] & !cand_blk_done);
    end
    else if( AMVP_OR_MRG==0 ) begin : cu_cmd_out_merge_blk
        assign cu_cmd_out[2:0] = cu_cmdq_out[2:0];
        assign cmdq_cu_start[2] =0;// fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[2];
        assign cmdq_cu_start[1] =0;// fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[1];
        assign cmdq_cu_start[0] =0;// fsm_mvp_cs[AMVP_WAIT_CU_START] & empty_n[0];
        assign cand_cu_start = (fsm_mvp_cs[AMVP_CAND_BLK8]  & !cand_blk_done) |
                               (fsm_mvp_cs[AMVP_CAND_BLK16] & !cand_blk_done) |
                               (fsm_mvp_cs[AMVP_CAND_BLK32] & !cand_blk_done);
    end
endgenerate

assign  cand_blk_sz = cu_blk_en;
assign  cux = cu_cmd_out[0][0+:3];
assign  cuy = cu_cmd_out[0][3+:3];    
assign  neib_cu_start_w = fsm_mvp_cs[AMVP_WAIT_CU_START] & (|empty_n) |
                          fsm_mvp_cs[AMVP_BLK_DONE] & (|empty_n);

assign  neib_cu_start = neib_cu_start_w;

assign  n_blk_sz   =  {fsm_mvp_ns[AMVP_CAND_BLK32], fsm_mvp_ns[AMVP_CAND_BLK16], fsm_mvp_ns[AMVP_CAND_BLK8]};
assign  blk_sz_lat =  !fsm_mvp_cs[AMVP_CAND_BLK8]   & fsm_mvp_ns[AMVP_CAND_BLK8]  |
                      !fsm_mvp_cs[AMVP_CAND_BLK16]  & fsm_mvp_ns[AMVP_CAND_BLK16] |
                      !fsm_mvp_cs[AMVP_CAND_BLK32]  & fsm_mvp_ns[AMVP_CAND_BLK32];

// function/task



// instantiation

generate
    for(sz=0; sz< MAX_BLK_SZ ; sz=sz+1) begin : ccu_cmdq_blk
        sht_mdl
        #(
            //.DEPTH       (2**(2-sz)),
            .DEPTH       (1),
            //.ADDR_LG2_W  (sz), // 2:32, 1:16, 0:8
            .DATA_W      (14),
            .RST_EN      (1)
        )
        ccu_cmdq(
        // output
            .full_n      (full_n[sz]),
            .n_full_n    (),
            .empty_n     (empty_n[sz]),
            .n_empty_n   (n_empty_n[sz]),
            .q           (cu_cmdq_out[sz]),
        // input
            .clk         (clk_vc),
            .rstz        (vc_rst_z),
            .push        (push[sz]),
            .pop         (pop[sz]),
            .d           (cu_cmdq_in[sz])
        );
    end
endgenerate

// state machine

generate
if(AMVP_OR_MRG) begin : fsm_amvp_ctrl

    always@(*) begin : fsm_mvp_ctrl
        fsm_mvp_ns = 0;
        case(1) //synopsys parallel_case
            fsm_mvp_cs[AMVP_IDLE]: begin
                if( cur_ctu_start & ~reg_i_slice )
                    fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
                else
                    fsm_mvp_ns[AMVP_IDLE] = 1;
            end
            fsm_mvp_cs[AMVP_WAIT_CU_START] : begin
                if( |empty_n)
                    fsm_mvp_ns[AMVP_WAIT_NEIB_DONE] = 1;
                else
                    fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
            end
            fsm_mvp_cs[AMVP_WAIT_NEIB_DONE] : begin
                if( neib_done_con )
                    fsm_mvp_ns[AMVP_CAND_BLK8] = 1;
                else
                    fsm_mvp_ns[AMVP_WAIT_NEIB_DONE] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK8] : begin
                if( cand_blk_done ) begin
                    if(empty_n[1])
                        fsm_mvp_ns[AMVP_CAND_BLK16] = 1;
                    else if(empty_n[2])
                        fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
                    else
                        fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                end
                else
                    fsm_mvp_ns[AMVP_CAND_BLK8] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK16] : begin
                if( cand_blk_done ) begin
                    if(empty_n[2])
                        fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
                    else// if(empty_n[2])
                        fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                end
                else
                    fsm_mvp_ns[AMVP_CAND_BLK16] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK32] : begin
                if( cand_blk_done )
                    fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                else
                    fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
            end
            fsm_mvp_cs[AMVP_BLK_DONE] : begin // amvp diff to mrg
                if( &chk_ref_done ) begin
                    if(cux==7 & cuy==7)
                        fsm_mvp_ns[AMVP_IDLE] = 1;
                    else
                        fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
                end
                else
                    fsm_mvp_ns[AMVP_WAIT_NEIB_DONE] = 1;
            end
        endcase
    end
end // if parameter

else begin : fsm_merge_ctrl

    always@(*) begin : fsm_mvp_ctrl
        fsm_mvp_ns = 0;
        case(1) //synopsys parallel_case
            fsm_mvp_cs[AMVP_IDLE]: begin
                if( cur_ctu_start & ~reg_i_slice)
                    fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
                else
                    fsm_mvp_ns[AMVP_IDLE] = 1;
            end
            fsm_mvp_cs[AMVP_WAIT_CU_START] : begin
                if( |empty_n )
                    fsm_mvp_ns[AMVP_WAIT_NEIB_DONE] = 1;
                else
                    fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
            end
            fsm_mvp_cs[AMVP_WAIT_NEIB_DONE] : begin
                if( neib_done_con )
                    fsm_mvp_ns[AMVP_CAND_BLK8] = 1;
                else
                    fsm_mvp_ns[AMVP_WAIT_NEIB_DONE] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK8] : begin
                if( cand_blk_done ) begin
                    if(empty_n[1])
                        fsm_mvp_ns[AMVP_CAND_BLK16] = 1;
                    else if(empty_n[2])
                        fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
                    else
                        fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                end
                else
                    fsm_mvp_ns[AMVP_CAND_BLK8] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK16] : begin
                if( cand_blk_done ) begin
                    if(empty_n[2])
                        fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
                    else// if(empty_n[2])
                        fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                end
                else
                    fsm_mvp_ns[AMVP_CAND_BLK16] = 1;
            end
            fsm_mvp_cs[AMVP_CAND_BLK32] : begin
                if( cand_blk_done )
                    fsm_mvp_ns[AMVP_BLK_DONE] = 1;
                else
                    fsm_mvp_ns[AMVP_CAND_BLK32] = 1;
            end
            fsm_mvp_cs[AMVP_BLK_DONE] : begin // mrg diff to amvp
                if(cux==7 & cuy==7)
                    fsm_mvp_ns[AMVP_IDLE] = 1;
                else
                    fsm_mvp_ns[AMVP_WAIT_CU_START] = 1;
            end
        endcase
    end
end // if parameter
endgenerate

// sequence logic

generate
    if(AMVP_OR_MRG==1) begin : amvp_ref_idx_blk

        always@( posedge clk_vc or negedge vc_rst_z ) begin
            if( ~vc_rst_z ) begin
                blk_sz_smallest_only <= 0;
            end
            else if( |cmdq_cu_start ) begin
                if( reg_num_ref_l0_act_m1 >= 1 & cmdq_cu_start == 3'b001 )begin
                    blk_sz_smallest_only <= 1;
                end
                else begin
                    blk_sz_smallest_only <= 0;
                end
            end
        end

        always@(posedge clk_vc or negedge vc_rst_z)begin : ref_idx_seq_blk
            integer i;
            if(~vc_rst_z) begin
                for(i=0 ; i<MAX_BLK_SZ ; i=i+1) begin
                    ref_idx[i] <= 0;
                end
            end
            else if( |cmdq_cu_start ) begin
                for(i=0 ; i<MAX_BLK_SZ ; i=i+1) begin
                    if(cmdq_cu_start[i])
                        ref_idx[i] <= 0;
                    else
                        ref_idx[i] <= num_ref;
                end
            end
            else if( &chk_ref_done & fsm_mvp_cs[AMVP_BLK_DONE] ) begin
                for(i=0 ; i<MAX_BLK_SZ ; i=i+1) begin
                    ref_idx[i] <= 0;
                end
            end
            else if( cand_blk_done ) begin
                for(i=0 ; i<MAX_BLK_SZ ; i=i+1) begin
                    if( cand_blk_sz[i] )
                        ref_idx[i] <= ref_idx[i] + 1;
                end
            end
        end

        reg [3:0] cur_ref_idx_r;
        assign cur_ref_idx = cur_ref_idx_r;
        always@(posedge clk_vc or negedge vc_rst_z)begin
            if(~vc_rst_z) begin
                cur_ref_idx_r <= 0;
            end
            else if( cand_blk_done & (&cur_ref_upd) ) begin
                if(cur_ref_idx_r == num_ref_m1 )
                    cur_ref_idx_r <= 0;
                else
                    cur_ref_idx_r <= cur_ref_idx_r +1;
            end
        end
    end
    else begin : merge_ref_idx_blk
        assign cur_ref_idx = 0;
    end
endgenerate

always@(posedge clk_vc or negedge vc_rst_z)begin 
    if(~vc_rst_z) begin
        fsm_mvp_cs <= 1;
    end
    else if(reg_slice_go) begin
        fsm_mvp_cs <= 1;
    end
    else if( fsm_mvp_cs != fsm_mvp_ns )begin
        fsm_mvp_cs <= fsm_mvp_ns;
    end
end 

//==================================================================================
//  AVC Decoder section (merged 2026-10-26 from vc_mvp_dec_ctrl.v +
//  vc_mvp_dec_neib_adapter.v).  All dec logic is gated by codec_mode; enc
//  logic above never reads any dec identifier, so codec_mode=0 instances
//  are bit-identical to the original encoder.
//==================================================================================

// ---- dec one-hot pipeline ownership (DEC_SEND holds the final-MV
// ---- transaction until the downstream MC/result-hold path commits it).
localparam [5:0] DEC_IDLE   = 6'b000001;
localparam [5:0] DEC_NEIB   = 6'b000010;
localparam [5:0] DEC_MVP    = 6'b000100;
localparam [5:0] DEC_RECON  = 6'b001000;
localparam [5:0] DEC_SEND   = 6'b010000;

// Registered transaction context: downstream stages use these fields,
// never the raw CCU payload after the acceptance cycle.
reg [5:0]       dec_fsm_cs;
reg [5:0]       dec_fsm_ns;

reg [1:0][15:0] dec_mvd_q;
reg [3:0]       dec_ref_idx_q;
reg             dec_is_skip_q;
reg             dec_part_mode_q;
reg [1:0]       dec_sub_idx_q;
reg [2:0]       dec_cux_q;
reg [2:0]       dec_cuy_q;
reg [1:0]       dec_a_avail_q;
reg [2:0]       dec_b_avail_q;
reg [1:0]       dec_expected_sub_idx_q;

// One-cycle handoff pulses: Neighbor -> candidate/MVP -> reconstruction.
reg             dec_neib_start_q;
reg             dec_cand_start_q;
reg             dec_recon_start_q;

wire            dec_accept_w;
wire [1:0]      expected_sub_idx_next;

// Admission is resource-only.  Ordering violations are simulation errors;
// they must not suppress ready and create a protocol deadlock.
assign irpu2ccu_rdy_dec = codec_mode && (dec_fsm_cs == DEC_IDLE);
assign dec_accept_w     = ccu2irpu_valid && irpu2ccu_rdy_dec;

assign dec_neib_start   = dec_neib_start_q;
assign dec_cand_start   = dec_cand_start_q;
assign dec_recon_start  = dec_recon_start_q;
assign dec_send         = (dec_fsm_cs == DEC_SEND);

assign dec_mvd          = dec_mvd_q;
assign dec_ref_idx      = dec_ref_idx_q;
assign dec_is_skip      = dec_is_skip_q;
assign dec_part_mode    = dec_part_mode_q;
assign dec_sub_idx      = dec_sub_idx_q;
assign dec_cux          = dec_cux_q;
assign dec_cuy          = dec_cuy_q;
assign dec_busy         = (dec_fsm_cs != DEC_IDLE);

// P8 order is committed from the registered sub-index.  This tracker is
// deliberately not part of ready generation (see admission above).
assign expected_sub_idx_next =
    (dec_sub_idx_q == 2'd3) ? 2'd0 : (dec_sub_idx_q + 2'd1);

// FSM handoffs: each completion advances one stage; final-MV delivery is
// complete only when MC accepts the externally held result.
always @(*) begin
    dec_fsm_ns = dec_fsm_cs;
    case (dec_fsm_cs)
        DEC_IDLE: begin
            // CCU syntax is latched before the Neighbor request pulse.
            if (dec_accept_w)
                dec_fsm_ns = DEC_NEIB;
        end

        DEC_NEIB: begin
            // Neighbor has returned the spatial A/B/C view for MVP.
            if (neib_done_con)
                dec_fsm_ns = DEC_MVP;
        end

        DEC_MVP: begin
            // Candidate/MVP stage has captured its predictor inputs.
            if (cand_blk_done)
                dec_fsm_ns = DEC_RECON;
        end

        DEC_RECON: begin
            // Reconstruction has produced the final MV for the MC hold.
            if (dec_recon_done)
                dec_fsm_ns = DEC_SEND;
        end

        DEC_SEND: begin
            // mc_commit is the architectural transaction retirement point.
            if (dec_mc_commit)
                dec_fsm_ns = DEC_IDLE;
        end

        default: dec_fsm_ns = DEC_IDLE;
    endcase
end

always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z) begin
        dec_fsm_cs          <= DEC_IDLE;
        dec_mvd_q           <= 32'd0;
        dec_ref_idx_q       <= 4'd0;
        dec_is_skip_q       <= 1'b0;
        dec_part_mode_q     <= 1'b0;
        dec_sub_idx_q       <= 2'd0;
        dec_cux_q           <= 3'd0;
        dec_cuy_q           <= 3'd0;
        dec_a_avail_q       <= 2'd0;
        dec_b_avail_q       <= 3'd0;
        dec_expected_sub_idx_q <= 2'd0;
        dec_neib_start_q    <= 1'b0;
        dec_cand_start_q    <= 1'b0;
        dec_recon_start_q   <= 1'b0;
    end
    // Synchronous slice/mode flush drops pending work and all context.
    else if (reg_slice_go || !codec_mode) begin
        dec_fsm_cs          <= DEC_IDLE;
        dec_mvd_q           <= 32'd0;
        dec_ref_idx_q       <= 4'd0;
        dec_is_skip_q       <= 1'b0;
        dec_part_mode_q     <= 1'b0;
        dec_sub_idx_q       <= 2'd0;
        dec_cux_q           <= 3'd0;
        dec_cuy_q           <= 3'd0;
        dec_a_avail_q       <= 2'd0;
        dec_b_avail_q       <= 3'd0;
        dec_expected_sub_idx_q <= 2'd0;
        dec_neib_start_q    <= 1'b0;
        dec_cand_start_q    <= 1'b0;
        dec_recon_start_q   <= 1'b0;
    end
    else begin
        dec_fsm_cs          <= dec_fsm_ns;

        // Clear handoff pulses by default; each is asserted only for the
        // completion event that launches the next downstream stage.
        dec_neib_start_q  <= 1'b0;
        dec_cand_start_q  <= 1'b0;
        dec_recon_start_q <= 1'b0;

        // Capture the complete CCU transaction at the one accepted beat.
        if (dec_accept_w) begin
            dec_mvd_q       <= ccu2irpu_mvd;
            dec_ref_idx_q   <= ccu2irpu_ref_idx;
            dec_is_skip_q   <= cur_cu_is_skip;
            dec_part_mode_q <= ccu2irpu_part_mode;
            dec_sub_idx_q   <= ccu2irpu_sub_idx;
            dec_cux_q       <= cur_cu_x;
            dec_cuy_q       <= cur_cu_y;
            // Availability is transaction context; hold it through all
            // downstream stages instead of rereading the raw CCU inputs.
            dec_a_avail_q   <= cur_cu_a_avail[0];
            dec_b_avail_q   <= cur_cu_b_avail[0];

            // Neighbor sees the registered context in this following cycle.
            dec_neib_start_q <= 1'b1;
        end
        else begin
            // These pulses mark the Neighbor -> MVP and MVP -> final-MV
            // reconstruction handoff points; arithmetic is external.
            if ((dec_fsm_cs == DEC_NEIB) && neib_done_con)
                dec_cand_start_q <= 1'b1;

            if ((dec_fsm_cs == DEC_MVP) && cand_blk_done)
                dec_recon_start_q <= 1'b1;
            // AVC DEC: advance P8 only after MC commit so the prior final
            // MV is visible to the next sub-block's rolling-neighbor lookup.
            // P16 and P_SKIP are complete macroblock transactions.
            if ((dec_fsm_cs == DEC_SEND) && dec_mc_commit) begin
                if (dec_part_mode_q)
                    dec_expected_sub_idx_q <= expected_sub_idx_next;
                else
                    dec_expected_sub_idx_q <= 2'd0;
            end
        end
    end
end

// ---- dec AMVP-side command adapter (merged from vc_mvp_dec_neib_adapter.v):
// ---- packs one registered Decoder transaction onto the legacy AMVP lane
// ---- interface consumed by vc_mvp_get_neib.
reg [2:0]       dec_cmd_cux;
reg [2:0]       dec_cmd_cuy;
reg [13:0]      dec_cmd;
reg [2:0]       dec_blk_onehot;
reg [2:0][13:0] dec_amvp_cmd_out_q;
reg [1:0][2:0]  dec_cmdq_empty_n_q;

wire [3:0]      p8_cux_ext;
wire [3:0]      p8_cuy_ext;
wire            dec_invalid_p8_coord;

assign p8_cux_ext = {1'b0, dec_cux_q} + {3'b000, dec_sub_idx_q[0]};
assign p8_cuy_ext = {1'b0, dec_cuy_q} + {3'b000, dec_sub_idx_q[1]};

// P8 coordinates are base 8x8 slots plus the sub-block bits; P16 and
// P_SKIP retain the accepted base coordinate.
assign dec_invalid_p8_coord = codec_mode && dec_neib_start_q && dec_part_mode_q &&
                              (p8_cux_ext[3] || p8_cuy_ext[3]);

always @(*) begin
    dec_cmd_cux = dec_cux_q;
    dec_cmd_cuy = dec_cuy_q;
    dec_blk_onehot = 3'b010;

    if (dec_part_mode_q) begin
        dec_cmd_cux = p8_cux_ext[2:0];
        dec_cmd_cuy = p8_cuy_ext[2:0];
        dec_blk_onehot = 3'b001;
    end

    // Decoder owns the resolved A/B availability; this block only packs it.
    dec_cmd = {1'b0, dec_is_skip_q, 1'b0, dec_a_avail_q, dec_b_avail_q,
               dec_cmd_cuy, dec_cmd_cux};

    dec_amvp_cmd_out_q = 42'd0;
    dec_cmdq_empty_n_q = 6'd0;

    if (codec_mode) begin
        dec_amvp_cmd_out_q[0] = dec_cmd;
        if (!dec_part_mode_q)
            // vc_mvp_get_neib reads coordinates from lane 0 while its
            // AVC blk16 availability path separately reads lane 1.
            dec_amvp_cmd_out_q[1] = dec_cmd;

        // Only the selected block-size lane is active; lane 0 duplication
        // for P16/P_SKIP is a context mirror, not a second transaction.
        dec_cmdq_empty_n_q[1] = dec_blk_onehot;
    end
end

assign dec_amvp_cu_start    = codec_mode && dec_neib_start_q;
// The legacy Neighbor block captures selected A/B views on this size pulse.
assign dec_blk_sz_lat_amvp = codec_mode && dec_neib_start_q;
assign dec_amvp_cmd_out    = dec_amvp_cmd_out_q;
assign dec_cmdq_empty_n    = dec_cmdq_empty_n_q;
assign dec_amvp_blk_sz     = codec_mode ? dec_blk_onehot : 3'b000;
assign dec_n_blk_sz_amvp   = codec_mode ? dec_blk_onehot : 3'b000;

// Export the exact lane command already formed by the Decoder adapter.
// P8 uses lane 0; P16/P_SKIP use the selected blk16 lane 1.
assign dec_selected_cu_cmd = {dec_amvp_blk_sz,
                            dec_part_mode_q ? dec_amvp_cmd_out_q[0]
                                            : dec_amvp_cmd_out_q[1]};

`ifndef SYNTHESIS
// Portable simulation-only dec protocol checks (ported verbatim).
reg dec_neib_start_d;
reg dec_cand_start_d;
reg dec_recon_start_d;

always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z) begin
        dec_neib_start_d  <= 1'b0;
        dec_cand_start_d  <= 1'b0;
        dec_recon_start_d <= 1'b0;
    end
    else begin
        if (dec_neib_start_q && dec_neib_start_d)
            $error("vc_mvp_ctrl(dec): dec_neib_start is not a pulse");
        if (dec_cand_start_q && dec_cand_start_d)
            $error("vc_mvp_ctrl(dec): dec_cand_start is not a pulse");
        if (dec_recon_start_q && dec_recon_start_d)
            $error("vc_mvp_ctrl(dec): dec_recon_start is not a pulse");

        if (dec_accept_w && (dec_fsm_cs != DEC_IDLE))
            $error("vc_mvp_ctrl(dec): accepted transaction while busy");
        if (dec_accept_w && ccu2irpu_ref_idx != 4'd0)
            $error("vc_mvp_ctrl(dec): phase-1 Decoder requires ref_idx 0");
        if (dec_accept_w && ccu2irpu_part_mode &&
            (ccu2irpu_sub_idx != dec_expected_sub_idx_q))
            $error("vc_mvp_ctrl(dec): P8 sub_idx is out of order");
        if (dec_accept_w && !ccu2irpu_part_mode && (ccu2irpu_sub_idx != 2'd0))
            $error("vc_mvp_ctrl(dec): P16 transaction must use sub_idx 0");
        if (dec_accept_w && cur_cu_is_skip &&
            (ccu2irpu_part_mode || (ccu2irpu_sub_idx != 2'd0)))
            $error("vc_mvp_ctrl(dec): P_SKIP must be P16/sub_idx 0");
        if (dec_mc_commit && (dec_fsm_cs != DEC_SEND))
            $error("vc_mvp_ctrl(dec): mc_commit acted on outside DEC_SEND");
        if (dec_send && irpu2ccu_rdy_dec)
            $error("vc_mvp_ctrl(dec): dec_send overlaps irpu2ccu_rdy");
        if (dec_invalid_p8_coord)
            $error("vc_mvp_ctrl(dec): P8 coordinate overflows 3-bit slot space");

        dec_neib_start_d  <= dec_neib_start_q;
        dec_cand_start_d  <= dec_cand_start_q;
        dec_recon_start_d <= dec_recon_start_q;
    end
end
`endif

endmodule
