`include "ve_defines.v"
module ve_mvp_top
#(
    parameter   VC_PIC_X_NB = 12,
	parameter   VC_PIC_Y_NB = 12,
	parameter	VC_CTU_X_NB	= 7,
	parameter	VC_CTU_Y_NB	= 7,
    parameter	VC_CU_X_NB	= 9,
	parameter	VC_CU_Y_NB	= 9,
	parameter	VC_EN_BI_DIR = 0,
	parameter	NUM_REF = 2,
    parameter	MVP_SCALE_EN = 1,
	parameter	MUL_REF = (NUM_REF > 1),
	parameter	MAX_BLK_SZ = 2, // 3:blk32, 2:blk16
	parameter	VC_SATD_NB = 16, 
	parameter	VC_SSE_NB = 26, 
    parameter	VC_MRG_NB = VC_SATD_NB + VC_SSE_NB,
	parameter	MRG2MC_DW = VC_PIC_X_NB + VC_PIC_Y_NB + 39, // ypos(VC_PIC_X_NB), xpos(VC_PIC_Y_NB), vsx(2)+hsz(2)+ cand_idxp(1) +refidx(2)+mvy(16)+mvx(16) = 39
	parameter	MRG2CCU_DW 	= (8+8+46+VC_SATD_NB +1   // luma + chroma (+1),
								     +VC_SSE_NB  +1 ),// luma + chroma (+1), 
	parameter	AMVP2CCU_DW = (8+78),
    parameter	FME_BLK8_CMDQ_DEPTH =   8,
	parameter	FME_BLK16_CMDQ_DEPTH=   3
)
(
// output

// read neib
output						irpu2neib_b_req,
output[ 4:0]				irpu2neib_b_addr,
output						irpu2neib_a_req,
output[ 1:0]				irpu2neib_a_addr,
output						irpu2col_req,
output[ 4:0]				irpu2col_addr,
output						irpu2ref_req,
output[3+VC_EN_BI_DIR:0]	irpu2ref_addr,
// FME
output[1:0]					amvp2fme_cand_ack,
// MC
output[2:0]					mrg2mc_cand_rdy,
output[2:0][MRG2MC_DW-1:0]	mrg2mc_cand_data,
output[2:0]                 mrg2mc_cand_nb,
output[2:0]					mrg2mc_cost_ack,
// CCU
output[ 2:0]				irpu_amvp_rdy,
output[2:0][AMVP2CCU_DW-1:0]irpu_amvp_rd,
output[ 2:0]				irpu_mrg_rdy,
output[2:0][MRG2CCU_DW-1:0]	irpu_mrg_rd,
output[ 1:0]				irpu_amvp_dlat,
output[1:0][33:0]			irpu_amvp_mv_info,
output[2:0]					mrg2mc_cand_done,
// dbg
output reg	[31:0]			reg_mvp_dbg_out,

// input
input						clk_vc,
input						vc_rst_z,
input						reg_i_slice,
input	[31:0]				reg_cur_poc,
input	[ 2:0]				reg_ctu_sz,  //  0:4, 1:8 ... 5:128
input						reg_slice_go,
input						reg_col_l0_flag,
input	[ 3:0]				reg_col_ref_idx,
input	[VC_CTU_X_NB-1:0]	reg_pic_width_ctu_m1,
input	[VC_CU_X_NB-1:0]	reg_pic_width_cu_m1,
input	[VC_CU_Y_NB-1:0]	reg_pic_height_cu_m1,
input	[ 3:0]			    reg_num_ref_l0_act_m1,
input	[ 3:0]				reg_num_ref_l1_act_m1,
input						reg_tmp_mvp_flag,
input	[5:0]				reg_mv_gain,
input                       reg_enc_cons_mrg,
input   [3:0]               reg_enc_mrg_mvx_thr,
input   [3:0]               reg_enc_mrg_mvy_thr,
input                       reg_avc_mode,
// CCU
input	[ 2:0]				irpu_amvp_ack,
input	[ 2:0]				irpu_mrg_ack,
// mode decision
input  						cur_cu_upd,
input	[1:0]				cur_cu_upd_sz,
input	[2:0]				cur_cu_upd_x,
input	[2:0]				cur_cu_upd_y,
input	[15:0]				cur_cu_upd_mvx,
input	[15:0]				cur_cu_upd_mvy,
input	[1:0]				cur_cu_upd_refidx,
// FME
input	[ 1:0]				fme2amvp_cand_rdy,
input	[1:0][35:0] 		fme2amvp_cand_mv, // blk_sz (2) +  refidx (2) + mvxy (32)
// MC
input	[2:0]				mc2mrg_cand_ack,
input	[2:0]				mc2mrg_cost_rdy,
input	[2:0][VC_MRG_NB+2-1:0] mc2mrg_cost_data,
// CTU
input						cur_ctu_start,
input	[VC_CTU_X_NB-1:0]	cur_ctu_x,
input	[VC_CTU_Y_NB-1:0]	cur_ctu_y,
// CU
input	[ 2:0]				cur_cu_start,
input	[ 2:0]				cur_cu_x,
input	[ 2:0]				cur_cu_y,
input	[ 2:0][1:0]			cur_cu_a_avail,
input	[ 2:0][2:0]			cur_cu_b_avail,
input						cur_cu_is_skip,
input						cur_cu_is_zmv,
input						cur_cu_terminate,
// neib read
input						neib_a2irpu_gnt,
input						neib_a2irpu_rd_lat,
input	[34*2-1:0]			neib_a2irpu_rd,
input						neib_b2irpu_gnt,
input						neib_b2irpu_rd_lat,
input	[34*2-1:0]			neib_b2irpu_rd,
input						col2irpu_gnt,
input						col2irpu_rd_lat,
input	[42*2-1:0]			col2irpu_rd,
input						ref2irpu_gnt,
input						ref2irpu_rd_lat,
input	[32:0]				ref2irpu_rd,
// dbg
input						reg_vc_dbg_out_go,
input	[2:0]				reg_vc_irpu_dbg_sel,
//========================
//  AVC Decoder mode ports (merge 2026-10-26).  codec_mode=0 keeps the
//  encoder bit-identical; all dec logic below is gated by codec_mode.
//  Port reuse (2026-10-27): dec transactions enter through the encoder
//  data ports (cur_cu_x/y/a_avail/b_avail/is_skip, cur_ctu_x/y) -- the
//  gn_* muxes below steer them per codec_mode; the dec mrg2mc producer
//  folds onto mrg2mc_cand_rdy/data/nb (done stays separate: enc is 1-bit,
//  dec is 3-bit one-hot).  TB observation moved to hierarchical refs.
//========================
input                           codec_mode,
// dec command in (parsed CCU syntax)
input                           ccu2irpu_valid,
input   [1:0][15:0]             ccu2irpu_mvd,
input   [3:0]                   ccu2irpu_ref_idx,
input                           ccu2irpu_is_skip,
input                           ccu2irpu_part_mode,
input   [1:0]                   ccu2irpu_sub_idx,
// dec outputs (mrg2mc/neib SRAM reuse enc ports)
output                          irpu2ccu_rdy
);
// local parameter

// register declaration

// wire declaration
wire						neib_done_amvp;
wire						neib_done_mrg;
wire	[NUM_REF-1:0][32:0]	reflist_info;
wire						cand_blk_done;
wire						cmdq_cu_start;
wire						amvp_neib_cu_start;
wire						mrg_neib_cu_start;
wire	[ 2:0]				blk_sz;
wire	[ 2:0]				neib_b_avail;
wire	[ 1:0]				neib_a_avail;
wire	[2:0][13:0]			amvp_cmd_out;
wire	[2:0][13:0]			mrg_cmd_out;
wire						cand0_push;
wire						cand1_push;
wire	[33:0]				cand0_mv;
wire	[33:0]				cand1_mv;
wire	[2:0] [33:0]		amvp_neib_b;
wire	[1:0] [33:0]		amvp_neib_a;
wire	[1:0] [41:0]		amvp_col_c;
wire	[1:0]				amvp_col_c_avail;
wire	[2:0] [33:0]		mrg_neib_b;
wire	[1:0] [33:0]		mrg_neib_a;
wire	[1:0] [41:0]		mrg_col_c;
wire	[1:0]				mrg_col_c_avail;
reg		[VC_PIC_X_NB-1:0]   pic_x;
reg		[VC_PIC_Y_NB-1:0]   pic_y;
wire	[1:0][2:0]			cmdq_empty_n;       //0: merge, 1: AMVP
wire	[2:0]				amvp_blk_sz;
wire	[2:0]				mrg_blk_sz;
wire	[3:0][31:0]			blk32_neib_b_r;
wire	[3:0][31:0]			blk32_neib_a_r;
wire	[1:0][31:0]			blk16_neib_b_r;
wire	[1:0][31:0]			blk16_neib_a_r;
wire	[31:0]				blk8_neib_b_r;
wire	[31:0]				blk8_neib_a_r;
wire                        blk_sz_lat_mrg;
wire                        blk_sz_lat_amvp;
wire    [2:0]               n_blk_sz_mrg;
wire    [2:0]               n_blk_sz_amvp;

// dbg mrg
wire	[6:0]				dbg_fsm_mrg_mvp_cs;
wire	[2:0]				dbg_fsm_mrg_cand_cs;
wire	[3:0]				dbg_fsm_mrg_mv_gain_cs;
wire	[5:0][3:0]			dbg_fsm_mrg_flow_cs;
wire	[2:0]				dbg_cand_diff;
wire    [5:0]               dbg_cu_xy;
// dbg amvp
wire	[6:0]				dbg_fsm_amvp_mvp_cs;
wire	[4:0]				dbg_fsm_amvp_cand_cs;

wire [5:0][31:0]			dbg_mvp_out;

// AVC
wire                        g_reg_i_slice;
wire                        avc_mvp_push;
wire    [1:0]               avc_ref_idx;
wire                        avc_is_long;
wire    [7:0]               avc_pocdiff;
wire    [1:0][15:0]         avc_mvpxy;
wire    [1:0][3:0]          avc_mvd_gt4;
wire    [1:0]               is_pic_right;
wire                        is_pic_top16;
wire                        is_pic_left16;

//==============================================================================
//  vc_mvp_dec_backend_top.v / vc_mvp_dec_neib_top.v /
//  vc_mvp_dec_upd_adapter.v).  All dec logic is gated by codec_mode; the
//  encoder path above/below never reads any dec identifier.
//==============================================================================
// ---- dec internal wires
wire                            dec_ctrl_irpu2ccu_rdy;
wire                            dec_ctrl_ccu2irpu_valid;
wire                            dec_neib_done_qual;     // qualified neib done
wire                            raw_neib_done_amvp_w;   // get_neib raw idle level
reg                             dec_neib_pending_q;
reg     [VC_CTU_X_NB-1:0]       dec_ctux_q;
reg     [VC_CTU_Y_NB-1:0]       dec_ctuy_q;
reg     [3:0]                   dec_neib_a_read_pending_q;
reg     [3:0]                   dec_neib_b_read_pending_q;
wire                            dec_neib_a_req_hs;
wire                            dec_neib_b_req_hs;
wire                            dec_neib_a_read_pending;
wire                            dec_neib_b_read_pending;
wire                            dec_neib_mem_quiescent;
wire                            dec_accept;
// dec ctrl (third vc_mvp_ctrl instance, codec_mode=1)
wire    [1:0][15:0]             dec_ctrl_mvd;
wire    [3:0]                   dec_ctrl_ref_idx;
wire                            dec_ctrl_is_skip;
wire                            dec_ctrl_part_mode;
wire    [1:0]                   dec_ctrl_sub_idx;
wire    [2:0]                   dec_ctrl_cux;
wire    [2:0]                   dec_ctrl_cuy;
wire                            dec_ctrl_busy;
wire                            dec_ctrl_neib_start;
wire                            dec_ctrl_cand_start;
wire                            dec_ctrl_recon_start;
wire                            dec_ctrl_send;
wire                            dec_ctrl_amvp_cu_start;
wire    [2:0][13:0]             dec_ctrl_amvp_cmd_out;
wire    [1:0][2:0]              dec_ctrl_cmdq_empty_n;
wire    [2:0]                   dec_ctrl_amvp_blk_sz;
wire    [2:0]                   dec_ctrl_n_blk_sz_amvp;
wire                            dec_ctrl_blk_sz_lat_amvp;
wire    [16:0]                  dec_ctrl_selected_cu_cmd;
// dec cand/recon (inside U_VE_AMVP_TOP dec section); former top
// observation ports, now internal nets read hierarchically by the TB
wire                            dec_cand_busy_w;
wire    [31:0]                  dec_spatial_mvp;
wire                            cand_capture_done;
wire    [31:0]                  dec_final_mv;
wire    [3:0]                   dec_final_ref_idx;
wire                            recon_done;
// dec upd (mc_commit -> cur_cu_upd writeback)
wire                            dec_upd_cur_cu_upd;
reg     [1:0]                   dec_upd_cur_cu_upd_sz;
reg     [2:0]                   dec_upd_cur_cu_upd_x;
reg     [2:0]                   dec_upd_cur_cu_upd_y;
reg     [15:0]                  dec_upd_cur_cu_upd_mvx;
reg     [15:0]                  dec_upd_cur_cu_upd_mvy;
reg     [1:0]                   dec_upd_cur_cu_upd_refidx;
// dec mc (inside U_VE_MRG_TOP dec section)
wire                            dec_mc_commit_w;
// dec mrg2mc single-shot producer, folded onto the enc mrg2mc ports
wire [2:0]                  dec_mrg2mc_cand_rdy_w;
wire [2:0][MRG2MC_DW-1:0]   dec_mrg2mc_cand_data_w;
wire [2:0]                  dec_mrg2mc_cand_nb_w;
wire [2:0]                  dec_mrg2mc_cand_done_w;
// enc mrg2mc producer nets (top ports mux dec onto them per codec_mode)
wire [2:0]                  mrg2mc_cand_rdy_enc;
wire [2:0][MRG2MC_DW-1:0]   mrg2mc_cand_data_enc;
wire [2:0]                  mrg2mc_cand_nb_enc;
wire [2:0]                  mrg2mc_cand_done_enc;
// get_neib input muxes (dec mode ties)
wire                        gn_reg_i_slice;
wire    [3:0]               gn_reg_num_ref_l0_act_m1;
wire                        gn_reg_tmp_mvp_flag;
wire                        gn_cur_ctu_start;
wire    [VC_CTU_X_NB-1:0]   gn_ctux;
wire    [VC_CTU_Y_NB-1:0]   gn_ctuy;
wire    [VC_PIC_X_NB-1:0]   gn_pic_x;
wire    [VC_PIC_Y_NB-1:0]   gn_pic_y;
wire                        gn_cur_cu_upd;
wire    [1:0]               gn_cur_cu_upd_sz;
wire    [2:0]               gn_cur_cu_upd_x;
wire    [2:0]               gn_cur_cu_upd_y;
wire    [15:0]              gn_cur_cu_upd_mvx;
wire    [15:0]              gn_cur_cu_upd_mvy;
wire    [1:0]               gn_cur_cu_upd_refidx;
wire                        gn_amvp_cu_start;
wire    [2:0][13:0]         gn_amvp_cmd_out;
wire    [1:0][2:0]          gn_cmdq_empty_n;
wire    [2:0]               gn_amvp_blk_sz;
wire    [2:0]               gn_n_blk_sz_amvp;
wire                        gn_blk_sz_lat_amvp;
wire                        gn_neib_done_amvp;

//combinational logic

assign	dbg_mvp_out[0] = {
							1'd0,
							dbg_fsm_mrg_mvp_cs,		// 7
							dbg_fsm_mrg_flow_cs[5], // 4
							dbg_fsm_mrg_flow_cs[4], // 4
                            dbg_fsm_mrg_flow_cs[3], // 4
							dbg_fsm_mrg_flow_cs[2], // 4
							dbg_fsm_mrg_flow_cs[1], // 4
							dbg_fsm_mrg_flow_cs[0]	// 4
						};

assign	dbg_mvp_out[1] = {
							1'd0,
                            irpu_amvp_ack[1:0],     // 2
                            irpu_amvp_rdy[1:0],     // 2
                            amvp2fme_cand_ack,      // 2
                            fme2amvp_cand_rdy,      // 2
                            dbg_cand_diff, 		    // 4
							dbg_fsm_amvp_cand_cs,   // 5
							dbg_fsm_amvp_mvp_cs,    // 7
							dbg_fsm_mrg_mv_gain_cs, // 4
							dbg_fsm_mrg_cand_cs	    // 3
						};

assign  dbg_mvp_out[2]  =   {{32-VC_PIC_X_NB-VC_PIC_Y_NB-5{1'b0}},
                            mrg2mc_cand_data[0][MRG2MC_DW-1-:(VC_PIC_X_NB+VC_PIC_Y_NB+1)],
                            mrg2mc_cost_ack[0],        // bit3
                            mc2mrg_cost_rdy[0],        // bit2
                            mc2mrg_cand_ack[0],        // bit1
                            mrg2mc_cand_rdy[0]};       // bit0

assign  dbg_mvp_out[3]  =   {{32-VC_PIC_X_NB-VC_PIC_Y_NB-5{1'b0}},
                            mrg2mc_cand_data[1][MRG2MC_DW-1-:(VC_PIC_X_NB+VC_PIC_Y_NB+1)],
                            mrg2mc_cost_ack[1],        // bit3
                            mc2mrg_cost_rdy[1],        // bit2
                            mc2mrg_cand_ack[1],        // bit1
                            mrg2mc_cand_rdy[1]};       // bit0

assign  dbg_mvp_out[4]  =   {{32-VC_PIC_X_NB-VC_PIC_Y_NB-5{1'b0}},
                            mrg2mc_cand_data[2][MRG2MC_DW-1-:(VC_PIC_X_NB+VC_PIC_Y_NB+1)],
                            mrg2mc_cost_ack[2],        // bit3
                            mc2mrg_cost_rdy[2],        // bit2
                            mc2mrg_cand_ack[2],        // bit1
                            mrg2mc_cand_rdy[2]};       // bit0

assign  dbg_mvp_out[5]  =   {2'd0,                          //2bits, 31-30
                            cur_ctu_y[0+:6],                //6bits, 29-24
                            cur_cu_y,                       //3bits, 23-21
                            cur_ctu_x[0+:6],                //6bits, 20-15
                            cur_cu_x,                       //3bits, 14-12
                            irpu_mrg_ack,                   //3bots, 11-9
                            irpu_mrg_rdy,                   //3bits, 8-6
                            dbg_cu_xy};                     //6bits, 5-0                        

always@(*) begin : pic_x_y_assign_blk
    pic_x   =   {cur_ctu_x[0+:VC_PIC_X_NB-6], cur_cu_x, 3'd0};
    pic_y   =   {cur_ctu_y[0+:VC_PIC_Y_NB-6], cur_cu_y, 3'd0};
end

assign  g_reg_i_slice   =   reg_avc_mode | reg_i_slice;
assign  is_pic_right    =   {2{{cur_ctu_x[0+:VC_PIC_X_NB-6], cur_cu_x[2:1]} == reg_pic_width_cu_m1[VC_CU_X_NB-1:1]}} &
                            {1'b1, cur_cu_x[0] == reg_pic_width_cu_m1[0]}   |   {1'b0, {cur_cu_y[0], cur_cu_x[0]} == 3};

//==============================================================================
//  AVC Decoder section logic (merged 2026-10-26)
//==============================================================================
// ---- get_neib input muxes: dec mode ties the legacy Neighbor inputs the
// ---- 9-file design hardwired (i_slice=0, TMVP=0, num_ref=0, ctu_start=0,
// ---- pic_x/y=0); enc mode passes the encoder values bit-identically.
assign gn_reg_i_slice           = codec_mode ? 1'b0                : reg_i_slice;
assign gn_reg_num_ref_l0_act_m1 = codec_mode ? 4'd0                : reg_num_ref_l0_act_m1;
assign gn_reg_tmp_mvp_flag      = codec_mode ? 1'b0                : reg_tmp_mvp_flag;
assign gn_cur_ctu_start         = codec_mode ? 1'b0                : cur_ctu_start;
assign gn_ctux                  = codec_mode ? dec_ctux_q          : cur_ctu_x;
assign gn_ctuy                  = codec_mode ? dec_ctuy_q          : cur_ctu_y;
assign gn_pic_x                 = codec_mode ? {VC_PIC_X_NB{1'b0}} : pic_x;
assign gn_pic_y                 = codec_mode ? {VC_PIC_Y_NB{1'b0}} : pic_y;
assign gn_cur_cu_upd            = codec_mode ? dec_upd_cur_cu_upd        : cur_cu_upd;
assign gn_cur_cu_upd_sz         = codec_mode ? dec_upd_cur_cu_upd_sz     : cur_cu_upd_sz;
assign gn_cur_cu_upd_x          = codec_mode ? dec_upd_cur_cu_upd_x      : cur_cu_upd_x;
assign gn_cur_cu_upd_y          = codec_mode ? dec_upd_cur_cu_upd_y      : cur_cu_upd_y;
assign gn_cur_cu_upd_mvx        = codec_mode ? dec_upd_cur_cu_upd_mvx    : cur_cu_upd_mvx;
assign gn_cur_cu_upd_mvy        = codec_mode ? dec_upd_cur_cu_upd_mvy    : cur_cu_upd_mvy;
assign gn_cur_cu_upd_refidx     = codec_mode ? dec_upd_cur_cu_upd_refidx : cur_cu_upd_refidx;
assign gn_amvp_cu_start         = codec_mode ? dec_ctrl_amvp_cu_start : amvp_neib_cu_start;
assign gn_amvp_cmd_out          = codec_mode ? dec_ctrl_amvp_cmd_out  : amvp_cmd_out;
assign gn_cmdq_empty_n          = codec_mode ? dec_ctrl_cmdq_empty_n  : cmdq_empty_n;
assign gn_amvp_blk_sz           = codec_mode ? dec_ctrl_amvp_blk_sz   : amvp_blk_sz;
assign gn_n_blk_sz_amvp         = codec_mode ? dec_ctrl_n_blk_sz_amvp : n_blk_sz_amvp;
assign gn_blk_sz_lat_amvp       = codec_mode ? dec_ctrl_blk_sz_lat_amvp : blk_sz_lat_amvp;
assign gn_neib_done_amvp        = neib_done_amvp;   // same net both modes

// ---- Decoder transaction controller (third codec_mode=1 instance of
// ---- vc_mvp_ctrl; its encoder-side inputs are tied off so the legacy
// ---- encoder FSM inside stays IDLE forever).
vc_mvp_ctrl
#(
    .MAX_BLK_SZ         (2),
    .NUM_REF            (NUM_REF),
    .VC_CTU_X_NB        (VC_CTU_X_NB),
    .VC_CTU_Y_NB        (VC_CTU_Y_NB),
    .AMVP_OR_MRG        (1)
)
U_VC_DEC_CTRL
(
    // encoder-side interface: tied off for the dec instance
    .cur_ref_idx        (),
    .cu_blk_en          (),
    .cu_cmd_out         (),
    .empty_n            (),
    .blk_sz_lat         (),
    .n_blk_sz           (),
    .neib_cu_start      (),
    .cand_cu_start      (),
    .pop                (),
    .dbg_fsm_mvp_cs     (),
    .clk_vc             (clk_vc),
    .vc_rst_z           (vc_rst_z),
    .reg_avc_mode       (1'b1),
    .reg_i_slice        (1'b0),
    .reg_slice_go       (reg_slice_go),
    .reg_num_ref_l0_act_m1 (4'd0),
    .cur_ctu_start      (1'b0),
    .cur_cu_start       (3'b000),
    .cur_cu_x           (cur_cu_x),
    .cur_cu_y           (cur_cu_y),
    .cur_cu_b_avail     (cur_cu_b_avail),
    .cur_cu_a_avail     (cur_cu_a_avail),
    .cur_cu_is_zmv      (1'b0),
    .cur_cu_is_skip     (ccu2irpu_is_skip),
    .cur_cu_terminate   (1'b0),
    .is_pic_right       (3'b000),
    .neib_done_con      (dec_neib_done_qual),
    .cand_blk_done      (cand_capture_done),
    .cand_blk_idle      (1'b1),
    // dec-side interface
    .codec_mode         (codec_mode),
    .ccu2irpu_valid     (dec_ctrl_ccu2irpu_valid),
    .ccu2irpu_mvd       (ccu2irpu_mvd),
    .ccu2irpu_ref_idx   (ccu2irpu_ref_idx),
    .ccu2irpu_part_mode (ccu2irpu_part_mode),
    .ccu2irpu_sub_idx   (ccu2irpu_sub_idx),
    .dec_recon_done     (recon_done),
    .dec_mc_commit      (dec_mc_commit_w),
    .dec_mvd            (dec_ctrl_mvd),
    .dec_ref_idx        (dec_ctrl_ref_idx),
    .dec_is_skip        (dec_ctrl_is_skip),
    .dec_part_mode      (dec_ctrl_part_mode),
    .dec_sub_idx        (dec_ctrl_sub_idx),
    .dec_cux            (dec_ctrl_cux),
    .dec_cuy            (dec_ctrl_cuy),
    .dec_busy           (dec_ctrl_busy),
    .irpu2ccu_rdy_dec   (dec_ctrl_irpu2ccu_rdy),
    .dec_neib_start     (dec_ctrl_neib_start),
    .dec_cand_start     (dec_ctrl_cand_start),
    .dec_recon_start    (dec_ctrl_recon_start),
    .dec_send           (dec_ctrl_send),
    .dec_amvp_cu_start  (dec_ctrl_amvp_cu_start),
    .dec_amvp_cmd_out   (dec_ctrl_amvp_cmd_out),
    .dec_cmdq_empty_n   (dec_ctrl_cmdq_empty_n),
    .dec_amvp_blk_sz    (dec_ctrl_amvp_blk_sz),
    .dec_n_blk_sz_amvp  (dec_ctrl_n_blk_sz_amvp),
    .dec_blk_sz_lat_amvp (dec_ctrl_blk_sz_lat_amvp),
    .dec_selected_cu_cmd (dec_ctrl_selected_cu_cmd)
);

// ---- read-pending / qualified-done / admission barrier (merged from
// ---- vc_mvp_dec_neib_top.v).  Physical A/B reads survive Decoder flush
// ---- until their rd_lat responses drain.
// NOTE: irpu2neib_a/b_req are scalar in this design (single lane); the
// 9-file decoder heritage indexed them as vectors -- DC VER-194 rejects
// bit-select on a scalar, so the lane-0 select is dropped here.
assign dec_neib_a_req_hs = irpu2neib_a_req && neib_a2irpu_gnt;
assign dec_neib_b_req_hs = irpu2neib_b_req && neib_b2irpu_gnt;
assign dec_neib_a_read_pending = |dec_neib_a_read_pending_q;
assign dec_neib_b_read_pending = |dec_neib_b_read_pending_q;
assign dec_neib_mem_quiescent  = (dec_neib_a_read_pending_q == 4'd0) &&
                                (dec_neib_b_read_pending_q == 4'd0);
assign dec_ctrl_ccu2irpu_valid = ccu2irpu_valid && dec_neib_mem_quiescent;
assign irpu2ccu_rdy = dec_ctrl_irpu2ccu_rdy && dec_neib_mem_quiescent;
assign dec_accept = ccu2irpu_valid && irpu2ccu_rdy;

// Raw completion is level-sensitive idle status.  Pending is set only
// after launch; read tracking drains queued A/B responses so a transient
// rd_mem_idle pulse cannot complete before the final read.
assign raw_neib_done_amvp_w = neib_done_amvp;
assign dec_neib_done_qual = dec_neib_pending_q && raw_neib_done_amvp_w &&
                            !dec_neib_a_read_pending && !dec_neib_b_read_pending &&
                            codec_mode && !reg_slice_go;

// CTU context is transaction state, just like cux/cuy and availability.
always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z)
        dec_ctux_q <= {VC_CTU_X_NB{1'b0}};
    else if (reg_slice_go || !codec_mode)
        dec_ctux_q <= {VC_CTU_X_NB{1'b0}};
    else if (dec_accept)
        dec_ctux_q <= cur_ctu_x;
end

always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z)
        dec_ctuy_q <= {VC_CTU_Y_NB{1'b0}};
    else if (reg_slice_go || !codec_mode)
        dec_ctuy_q <= {VC_CTU_Y_NB{1'b0}};
    else if (dec_accept)
        dec_ctuy_q <= cur_ctu_y;
end

always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z)
        dec_neib_pending_q <= 1'b0;
    else if (reg_slice_go || !codec_mode)
        dec_neib_pending_q <= 1'b0;
    else if (dec_ctrl_neib_start)
        dec_neib_pending_q <= 1'b1;
    else if (dec_neib_done_qual)
        dec_neib_pending_q <= 1'b0;
end

// These are physical accepted-but-not-yet-returned Neighbor reads, not
// current-Decoder reads.  They must survive Decoder flush until rd_lat.
always @(posedge clk_vc or negedge vc_rst_z) begin
    if (!vc_rst_z) begin
        dec_neib_a_read_pending_q <= 4'd0;
        dec_neib_b_read_pending_q <= 4'd0;
    end
    else begin
        case ({dec_neib_a_req_hs, neib_a2irpu_rd_lat})
            2'b10: dec_neib_a_read_pending_q <= dec_neib_a_read_pending_q + 1'b1;
            2'b01: if (dec_neib_a_read_pending_q != 4'd0)
                       dec_neib_a_read_pending_q <= dec_neib_a_read_pending_q - 1'b1;
                   else
                       dec_neib_a_read_pending_q <= 4'd0;
            default: dec_neib_a_read_pending_q <= dec_neib_a_read_pending_q;
        endcase
        case ({dec_neib_b_req_hs, neib_b2irpu_rd_lat})
            2'b10: dec_neib_b_read_pending_q <= dec_neib_b_read_pending_q + 1'b1;
            2'b01: if (dec_neib_b_read_pending_q != 4'd0)
                       dec_neib_b_read_pending_q <= dec_neib_b_read_pending_q - 1'b1;
                   else
                       dec_neib_b_read_pending_q <= 4'd0;
            default: dec_neib_b_read_pending_q <= dec_neib_b_read_pending_q;
        endcase
    end
end

// ---- rolling-state writeback (merged from vc_mvp_dec_upd_adapter.v):
// ---- MC acceptance is the update event; combinational so get_neib
// ---- samples the retiring transaction on the edge ctrl leaves DEC_SEND.
wire dec_upd_active = vc_rst_z && codec_mode && !reg_slice_go && dec_mc_commit_w;
wire [3:0] dec_upd_p8_cux_ext = {1'b0, dec_ctrl_cux} + {3'b000, dec_ctrl_sub_idx[0]};
wire [3:0] dec_upd_p8_cuy_ext = {1'b0, dec_ctrl_cuy} + {3'b000, dec_ctrl_sub_idx[1]};

assign dec_upd_cur_cu_upd = dec_upd_active;

always @* begin
    dec_upd_cur_cu_upd_sz     = 2'd0;
    dec_upd_cur_cu_upd_x      = 3'd0;
    dec_upd_cur_cu_upd_y      = 3'd0;
    dec_upd_cur_cu_upd_mvx    = 16'd0;
    dec_upd_cur_cu_upd_mvy    = 16'd0;
    dec_upd_cur_cu_upd_refidx = 2'd0;

    if (dec_upd_active) begin
        if (dec_ctrl_part_mode) begin
            dec_upd_cur_cu_upd_sz = 2'd1;
            dec_upd_cur_cu_upd_x  = dec_upd_p8_cux_ext[2:0];
            dec_upd_cur_cu_upd_y  = dec_upd_p8_cuy_ext[2:0];
        end else begin
            dec_upd_cur_cu_upd_sz = 2'd2;
            dec_upd_cur_cu_upd_x  = {dec_ctrl_cux[2:1], 1'b0};
            dec_upd_cur_cu_upd_y  = {dec_ctrl_cuy[2:1], 1'b0};
        end

        dec_upd_cur_cu_upd_mvx    = dec_final_mv[15:0];
        dec_upd_cur_cu_upd_mvy    = dec_final_mv[31:16];
        dec_upd_cur_cu_upd_refidx = dec_final_ref_idx[1:0];
    end
end

`ifndef SYNTHESIS
always @(posedge clk_vc) begin
    if (dec_upd_active) begin
        if (dec_ctrl_part_mode) begin
            if (dec_upd_p8_cux_ext[3])
                $error("ve_mvp_top(dec): P8 X coordinate overflows 3 bits");
            if (dec_upd_p8_cuy_ext[3])
                $error("ve_mvp_top(dec): P8 Y coordinate overflows 3 bits");
        end else begin
            if (dec_ctrl_sub_idx != 2'b00)
                $error("ve_mvp_top(dec): P16/P_SKIP requires zero sub-index");
            if (dec_ctrl_cux[0] || dec_ctrl_cuy[0])
                $error("ve_mvp_top(dec): P16/P_SKIP base coordinates must be aligned");
        end
        if (dec_ctrl_is_skip && dec_ctrl_part_mode)
            $error("ve_mvp_top(dec): P_SKIP cannot use P8 partition mode");
        if (dec_final_ref_idx[3:2] != 2'b00)
            $error("ve_mvp_top(dec): active reference index must fit ref_idx[1:0]");
    end
end
`endif

// ---- dec observation ports were removed (2026-10-27 port-reuse pass):
// ---- the TB reads the internal wires hierarchically (dec_ctrl_neib_start,
// ---- dec_ctrl_cand_start, ..., dec_ctux_q, dec_mc_commit_w, amvp_neib_a/b).

// ---- dec mrg2mc single-shot producer folded onto the enc mrg2mc ports.
// ---- Note the done semantics differ per mode: enc is a per-lane FSM
// ---- level (may hold, lanes independent), dec is a strict one-cycle
// ---- one-hot pulse -- the mode mux selects the whole contract.
assign mrg2mc_cand_rdy  = codec_mode ? dec_mrg2mc_cand_rdy_w  : mrg2mc_cand_rdy_enc;
assign mrg2mc_cand_data = codec_mode ? dec_mrg2mc_cand_data_w : mrg2mc_cand_data_enc;
assign mrg2mc_cand_nb   = codec_mode ? dec_mrg2mc_cand_nb_w   : mrg2mc_cand_nb_enc;
assign mrg2mc_cand_done = codec_mode ? dec_mrg2mc_cand_done_w : mrg2mc_cand_done_enc;

assign  is_pic_top16    =   {cur_ctu_y, cur_cu_y[2:1]} == 0;
assign  is_pic_left16   =   {cur_ctu_x, cur_cu_x}      == 0;

// function/task

// instantiation

ve_mrg_top
#(
	.MVP_SCALE_EN	(MVP_SCALE_EN),
	.AMVP_OR_MRG  	(0),
	.NUM_REF		(NUM_REF),
	.MUL_REF	 	(NUM_REF > 1),
    .MAX_BLK_SZ 	(3), // 3:blk32, 2:blk16
	.VC_SATD_NB	 	(VC_SATD_NB),
	.VC_SSE_NB	 	(VC_SSE_NB),
	.VC_MRG_NB		(VC_MRG_NB),
	.VC_PIC_X_NB	(VC_PIC_X_NB),
    .VC_PIC_Y_NB	(VC_PIC_Y_NB),
	.VC_CTU_X_NB	(VC_CTU_X_NB),
	.VC_CTU_Y_NB	(VC_CTU_Y_NB),
    .MRG2CCU_DW     (MRG2CCU_DW),
	.VC_EN_BI_DIR	(0),   // 0: ref0 only, 1: bi direction
	.FSMW			(3)
)
U_VE_MRG_TOP
(
// output
.cu_blk_en				(mrg_blk_sz),
.cu_cmd_out 			(mrg_cmd_out),
.neib_cu_start      	(mrg_neib_cu_start),
.cmdq_empty_n			(cmdq_empty_n[0]),
.mrg2mc_cand_rdy    	(mrg2mc_cand_rdy_enc),
.mrg2mc_cand_nb         (mrg2mc_cand_nb_enc),
.mrg2mc_cand_data   	(mrg2mc_cand_data_enc),
.mrg2mc_cand_done		(mrg2mc_cand_done_enc),
.mrg2mc_cost_ack    	(mrg2mc_cost_ack),
.irpu_mrg_rdy       	(irpu_mrg_rdy),
.irpu_mrg_rd 			(irpu_mrg_rd),
.blk_sz_lat             (blk_sz_lat_mrg),
.n_blk_sz               (n_blk_sz_mrg),
.dbg_fsm_mvp_cs			(dbg_fsm_mrg_mvp_cs),
.dbg_fsm_cand_cs		(dbg_fsm_mrg_cand_cs),
.dbg_fsm_mv_gain_cs		(dbg_fsm_mrg_mv_gain_cs),
.dbg_fsm_mrg_flow_cs	(dbg_fsm_mrg_flow_cs),
.dbg_cand_diff			(dbg_cand_diff),
.dbg_cu_xy              (dbg_cu_xy),

// input
.clk_vc 				(clk_vc),
.vc_rst_z           	(vc_rst_z),
.reg_i_slice			(g_reg_i_slice),
.reg_ctu_sz				(reg_ctu_sz),
.reg_cur_poc        	(reg_cur_poc),
.reg_slice_go       	(reg_slice_go),
.reg_col_l0_flag    	(reg_col_l0_flag),
.reg_col_ref_idx    	(reg_col_ref_idx),
.reg_tmp_mvp_flag		(reg_tmp_mvp_flag),
.reg_num_ref_l0_act_m1	(reg_num_ref_l0_act_m1),
.reg_mv_gain			(reg_mv_gain),
.reg_enc_cons_mrg       (reg_enc_cons_mrg),
.reg_enc_mrg_mvx_thr    (reg_enc_mrg_mvx_thr),
.reg_enc_mrg_mvy_thr    (reg_enc_mrg_mvy_thr),
.reg_avc_mode           (reg_avc_mode),
.irpu_mrg_ack       	(irpu_mrg_ack),
.mc2mrg_cand_ack    	(mc2mrg_cand_ack),
.mc2mrg_cost_rdy    	(mc2mrg_cost_rdy),
.mc2mrg_cost_data   	(mc2mrg_cost_data),
.cur_ctu_start      	(cur_ctu_start),
.cur_cu_start       	(cur_cu_start),
.cur_cu_a_avail     	(cur_cu_a_avail),
.cur_cu_b_avail     	(cur_cu_b_avail),
.cur_cu_is_zmv      	(cur_cu_is_zmv),
.cur_cu_terminate   	(cur_cu_terminate),
.pic_x					(pic_x),
.pic_y					(pic_y),
.neib_done_con      	(neib_done_mrg),
.neib_b             	(mrg_neib_b),
.neib_a             	(mrg_neib_a),
.col_c              	(mrg_col_c),
.col_c_avail        	(mrg_col_c_avail),
.reflist_info       	(reflist_info),
.blk32_neib_b_r			(blk32_neib_b_r),
.blk16_neib_b_r			(blk16_neib_b_r),
.blk8_neib_b_r			(blk8_neib_b_r),
.blk32_neib_a_r			(blk32_neib_a_r),
.blk16_neib_a_r			(blk16_neib_a_r),
.blk8_neib_a_r			(blk8_neib_a_r),
// AVC
.avc_mvp_push           (avc_mvp_push),
.avc_ref_idx            (avc_ref_idx),
.avc_is_long            (avc_is_long),
.avc_pocdiff            (avc_pocdiff),
.avc_mvpxy              (avc_mvpxy),
.avc_mvd_gt4            (avc_mvd_gt4),
//  AVC Decoder section (merge 2026-10-26).  Port reuse (2026-10-27): the
//  dec MC section reads latched transaction context through the encoder
//  data ports; the top muxes dec values onto them in dec mode.
    .codec_mode         (codec_mode),
    .dec_send           (dec_ctrl_send),
    .dec_final_mv       (dec_final_mv),
    .dec_final_ref_idx  (dec_final_ref_idx),
    .dec_part_mode      (dec_ctrl_part_mode),
    .dec_sub_idx        (dec_ctrl_sub_idx),
    .cur_cu_x           (codec_mode ? dec_ctrl_cux     : cur_cu_x),
    .cur_cu_y           (codec_mode ? dec_ctrl_cuy     : cur_cu_y),
    .cur_ctu_x          (codec_mode ? dec_ctux_q       : cur_ctu_x),
    .cur_ctu_y          (codec_mode ? dec_ctuy_q       : cur_ctu_y),
    .cur_cu_is_skip     (codec_mode ? dec_ctrl_is_skip : cur_cu_is_skip),
    .dec_mrg2mc_cand_rdy   (dec_mrg2mc_cand_rdy_w),
    .dec_mrg2mc_cand_data  (dec_mrg2mc_cand_data_w),
    .dec_mrg2mc_cand_nb    (dec_mrg2mc_cand_nb_w),
    .dec_mrg2mc_cand_done  (dec_mrg2mc_cand_done_w),
    .dec_mc_commit      (dec_mc_commit_w)
);

ve_amvp_top
#(
	.MVP_SCALE_EN			(MVP_SCALE_EN),
	.NUM_REF				(NUM_REF),
	.MUL_REF				(NUM_REF > 1),
	.VC_SATD_NB	 			(VC_SATD_NB),
    .VC_SSE_NB	 			(VC_SSE_NB),
	.MAX_BLK_SZ				(MAX_BLK_SZ), // 3:blk32, 2:blk16
	.AMVP2CCU_DW			(AMVP2CCU_DW),
	.FME_BLK8_CMDQ_DEPTH 	(FME_BLK8_CMDQ_DEPTH),
	.FME_BLK16_CMDQ_DEPTH 	(FME_BLK16_CMDQ_DEPTH),
	.FSMW					(5)
)
U_VE_AMVP_TOP
(
// output
.cu_blk_en				(amvp_blk_sz),
.cu_cmd_out 			(amvp_cmd_out),
.cmdq_empty_n           (cmdq_empty_n[1]),
.neib_cu_start      	(amvp_neib_cu_start),
.amvp2fme_cand_ack		(amvp2fme_cand_ack),
.irpu_amvp_rdy			(irpu_amvp_rdy),
.irpu_amvp_rd			(irpu_amvp_rd),
.irpu_amvp_dlat			(irpu_amvp_dlat),
.irpu_amvp_mv_info		(irpu_amvp_mv_info),
.blk_sz_lat             (blk_sz_lat_amvp),
.n_blk_sz               (n_blk_sz_amvp),
.dbg_fsm_mvp_cs			(dbg_fsm_amvp_mvp_cs),
.dbg_fsm_cand_cs		(dbg_fsm_amvp_cand_cs),
// AVC
.avc_mvp_push           (avc_mvp_push),
.avc_ref_idx            (avc_ref_idx),
.avc_is_long            (avc_is_long),
.avc_pocdiff            (avc_pocdiff),
.avc_mvpxy              (avc_mvpxy),
.avc_mvd_gt4            (avc_mvd_gt4),
// input
.irpu_amvp_ack			(irpu_amvp_ack),
.clk_vc             	(clk_vc),
.vc_rst_z           	(vc_rst_z),
.reg_i_slice			(reg_i_slice),
.reg_slice_go			(reg_slice_go),
.reg_cur_poc        	(reg_cur_poc),
.reg_col_l0_flag    	(reg_col_l0_flag),
.reg_col_ref_idx    	(reg_col_ref_idx),
.reg_tmp_mvp_flag		(reg_tmp_mvp_flag),
.reg_num_ref_l0_act_m1	(reg_num_ref_l0_act_m1),
.reg_avc_mode           (reg_avc_mode),
.fme2amvp_cand_rdy		(fme2amvp_cand_rdy),
.fme2amvp_cand_mv		(fme2amvp_cand_mv),
.cur_ctu_start      	(cur_ctu_start),
.cur_cu_start       	(cur_cu_start),
.cur_cu_x           	(cur_cu_x),
.cur_cu_y           	(cur_cu_y),
.cur_cu_a_avail     	(cur_cu_a_avail),
.cur_cu_b_avail     	(cur_cu_b_avail),
.cur_cu_is_skip     	(codec_mode ? dec_ctrl_is_skip : cur_cu_is_skip),
.cur_cu_is_zmv      	(cur_cu_is_zmv),
.cur_cu_terminate   	(cur_cu_terminate),
.is_pic_right           (is_pic_right),
.is_pic_top16           (is_pic_top16),
.is_pic_left16          (is_pic_left16),
.neib_done_con      	(neib_done_amvp), 
.neib_b             	(amvp_neib_b), 
.neib_a             	(amvp_neib_a), 
.col_c              	(amvp_col_c), 
.col_c_avail        	(amvp_col_c_avail), 
.reflist_info       	(reflist_info),
.blk32_neib_b_r			(blk32_neib_b_r),
.blk16_neib_b_r			(blk16_neib_b_r),
.blk8_neib_b_r			(blk8_neib_b_r),
.blk32_neib_a_r			(blk32_neib_a_r),
.blk16_neib_a_r			(blk16_neib_a_r),
.blk8_neib_a_r			(blk8_neib_a_r),
// AVC Decoder section (merge 2026-10-26)
.codec_mode				(codec_mode),
.dec_cand_start			(dec_ctrl_cand_start),
.dec_selected_cu_cmd	(dec_ctrl_selected_cu_cmd),
.dec_spatial_mvp		(dec_spatial_mvp),
.cand_capture_done		(cand_capture_done),
.dec_cand_busy			(dec_cand_busy_w),
.dec_recon_start		(dec_ctrl_recon_start),
.dec_mvd				(dec_ctrl_mvd),
.dec_ref_idx			(dec_ctrl_ref_idx),
.dec_final_mv			(dec_final_mv),
.dec_final_ref_idx		(dec_final_ref_idx),
.dec_recon_done			(recon_done)
);


vc_mvp_get_neib
#(
    .VC_CTU_X_NB	(VC_CTU_X_NB),
	.VC_CTU_Y_NB	(VC_CTU_Y_NB),
	.NUM_REF		(NUM_REF),
	.MAX_BLK_SZ		(MAX_BLK_SZ),
	.VC_EN_BI_DIR	(VC_EN_BI_DIR)
)
U_VC_MVP_GET_NEIB
(
// otuput
.neib_done_amvp			(neib_done_amvp),
.neib_done_mrg			(neib_done_mrg),
.irpu2neib_b_req    	(irpu2neib_b_req),
.irpu2neib_b_addr   	(irpu2neib_b_addr),
.amvp_neib_b        	(amvp_neib_b),
.mrg_neib_b         	(mrg_neib_b),
.blk32_neib_b_r			(blk32_neib_b_r),
.blk16_neib_b_r			(blk16_neib_b_r),
.blk8_neib_b_r			(blk8_neib_b_r),
.irpu2neib_a_req    	(irpu2neib_a_req),
.irpu2neib_a_addr   	(irpu2neib_a_addr),
.amvp_neib_a        	(amvp_neib_a),
.mrg_neib_a         	(mrg_neib_a),
.blk32_neib_a_r			(blk32_neib_a_r),
.blk16_neib_a_r			(blk16_neib_a_r),
.blk8_neib_a_r			(blk8_neib_a_r),
.irpu2col_req       	(irpu2col_req),
.irpu2col_addr      	(irpu2col_addr),
.amvp_col_c         	(amvp_col_c),
.mrg_col_c          	(mrg_col_c),
.amvp_col_c_avail   	(amvp_col_c_avail),
.mrg_col_c_avail    	(mrg_col_c_avail),
.irpu2ref_req       	(irpu2ref_req),
.irpu2ref_addr      	(irpu2ref_addr),
.reflist_info 			(reflist_info),		
// input
.clk_vc             	(clk_vc),
.vc_rst_z           	(vc_rst_z),
.amvp_blk_sz			(gn_amvp_blk_sz),
.mrg_blk_sz				(codec_mode ? 3'b000 : mrg_blk_sz),
.cmdq_empty_n			(gn_cmdq_empty_n),
.reg_avc_mode           (codec_mode ? 1'b1 : reg_avc_mode),
.reg_slice_go			(reg_slice_go),
.reg_i_slice			(gn_reg_i_slice),
.reg_pic_width_ctu_m1	(reg_pic_width_ctu_m1),
.reg_pic_width_cu_m1	(reg_pic_width_cu_m1),
.reg_pic_height_cu_m1	(reg_pic_height_cu_m1),
.reg_num_ref_l0_act_m1 	(gn_reg_num_ref_l0_act_m1),
.reg_tmp_mvp_flag  		(gn_reg_tmp_mvp_flag),
.cur_ctu_start     		(gn_cur_ctu_start),
.ctux              		(gn_ctux),
.ctuy              		(gn_ctuy),
.pic_x             		(gn_pic_x),
.pic_y             		(gn_pic_y),
.cur_cu_upd        		(gn_cur_cu_upd),
.cur_cu_upd_sz     		(gn_cur_cu_upd_sz),
.cur_cu_upd_x      		(gn_cur_cu_upd_x),
.cur_cu_upd_y      		(gn_cur_cu_upd_y),
.cur_cu_upd_mvx    		(gn_cur_cu_upd_mvx),
.cur_cu_upd_mvy    		(gn_cur_cu_upd_mvy),
.cur_cu_upd_refidx 		(gn_cur_cu_upd_refidx),
.amvp_cu_start     		(gn_amvp_cu_start),
.mrg_cu_start      		(codec_mode ? 1'b0 : mrg_neib_cu_start),
.amvp_cmd_out      		(gn_amvp_cmd_out),
.mrg_cmd_out       		(codec_mode ? 42'd0 : mrg_cmd_out),
.neib_b2irpu_gnt    	(neib_b2irpu_gnt),
.neib_b2irpu_rd_lat 	(neib_b2irpu_rd_lat),
.neib_b2irpu_rd     	(neib_b2irpu_rd),
.neib_a2irpu_gnt    	(neib_a2irpu_gnt),
.neib_a2irpu_rd_lat 	(neib_a2irpu_rd_lat),
.neib_a2irpu_rd     	(neib_a2irpu_rd),
.col2irpu_gnt       	(col2irpu_gnt),
.col2irpu_rd_lat    	(col2irpu_rd_lat),
.col2irpu_rd        	(col2irpu_rd),
.ref2irpu_gnt       	(ref2irpu_gnt),
.ref2irpu_rd_lat    	(ref2irpu_rd_lat),
.ref2irpu_rd			(ref2irpu_rd),
.blk_sz_lat_amvp        (gn_blk_sz_lat_amvp),
.blk_sz_lat_mrg         (codec_mode ? 1'b0 : blk_sz_lat_mrg),
.n_blk_sz_amvp          (gn_n_blk_sz_amvp),
.n_blk_sz_mrg           (codec_mode ? 3'b000 : n_blk_sz_mrg)
);

// state machine

// sequence logic

always@(posedge clk_vc or negedge vc_rst_z) begin : dbg_sel
	if(~vc_rst_z) begin
		reg_mvp_dbg_out <= 0;
	end
    else if(reg_slice_go)
    reg_mvp_dbg_out <= 0;
	else if(reg_vc_dbg_out_go) begin
		reg_mvp_dbg_out <= dbg_mvp_out[reg_vc_irpu_dbg_sel];
	end
end

endmodule
