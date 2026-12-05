// Tu sinh boi scripts/gen_consts.py -- KHONG SUA TAY.
// Nguon: model/arith.py; da doi chieu spec NTT/ALU 3.4, Codec, Keccak 4.
// `include ben trong package mk_pkg.

localparam int unsigned Q          = 3329;
localparam int unsigned BARRETT_M  = 5039;   // floor(2^24 / q)
localparam int unsigned BARRETT_S  = 24;
localparam int unsigned DIV_M      = 2580335;  // floor(N/q) = (N*DIV_M) >> DIV_S, N <= 6817408
localparam int unsigned DIV_S      = 33;
localparam int unsigned INV128     = 3303;   // 128^-1 mod q

// ZETA[k] = 17^BitRev7(k) mod q. gamma_{2w} = ZETA[64+w], gamma_{2w+1} = q - ZETA[64+w].
function automatic logic [11:0] zeta_rom(input logic [6:0] k);
  case (k)
    7'd0: zeta_rom = 12'd1;
    7'd1: zeta_rom = 12'd1729;
    7'd2: zeta_rom = 12'd2580;
    7'd3: zeta_rom = 12'd3289;
    7'd4: zeta_rom = 12'd2642;
    7'd5: zeta_rom = 12'd630;
    7'd6: zeta_rom = 12'd1897;
    7'd7: zeta_rom = 12'd848;
    7'd8: zeta_rom = 12'd1062;
    7'd9: zeta_rom = 12'd1919;
    7'd10: zeta_rom = 12'd193;
    7'd11: zeta_rom = 12'd797;
    7'd12: zeta_rom = 12'd2786;
    7'd13: zeta_rom = 12'd3260;
    7'd14: zeta_rom = 12'd569;
    7'd15: zeta_rom = 12'd1746;
    7'd16: zeta_rom = 12'd296;
    7'd17: zeta_rom = 12'd2447;
    7'd18: zeta_rom = 12'd1339;
    7'd19: zeta_rom = 12'd1476;
    7'd20: zeta_rom = 12'd3046;
    7'd21: zeta_rom = 12'd56;
    7'd22: zeta_rom = 12'd2240;
    7'd23: zeta_rom = 12'd1333;
    7'd24: zeta_rom = 12'd1426;
    7'd25: zeta_rom = 12'd2094;
    7'd26: zeta_rom = 12'd535;
    7'd27: zeta_rom = 12'd2882;
    7'd28: zeta_rom = 12'd2393;
    7'd29: zeta_rom = 12'd2879;
    7'd30: zeta_rom = 12'd1974;
    7'd31: zeta_rom = 12'd821;
    7'd32: zeta_rom = 12'd289;
    7'd33: zeta_rom = 12'd331;
    7'd34: zeta_rom = 12'd3253;
    7'd35: zeta_rom = 12'd1756;
    7'd36: zeta_rom = 12'd1197;
    7'd37: zeta_rom = 12'd2304;
    7'd38: zeta_rom = 12'd2277;
    7'd39: zeta_rom = 12'd2055;
    7'd40: zeta_rom = 12'd650;
    7'd41: zeta_rom = 12'd1977;
    7'd42: zeta_rom = 12'd2513;
    7'd43: zeta_rom = 12'd632;
    7'd44: zeta_rom = 12'd2865;
    7'd45: zeta_rom = 12'd33;
    7'd46: zeta_rom = 12'd1320;
    7'd47: zeta_rom = 12'd1915;
    7'd48: zeta_rom = 12'd2319;
    7'd49: zeta_rom = 12'd1435;
    7'd50: zeta_rom = 12'd807;
    7'd51: zeta_rom = 12'd452;
    7'd52: zeta_rom = 12'd1438;
    7'd53: zeta_rom = 12'd2868;
    7'd54: zeta_rom = 12'd1534;
    7'd55: zeta_rom = 12'd2402;
    7'd56: zeta_rom = 12'd2647;
    7'd57: zeta_rom = 12'd2617;
    7'd58: zeta_rom = 12'd1481;
    7'd59: zeta_rom = 12'd648;
    7'd60: zeta_rom = 12'd2474;
    7'd61: zeta_rom = 12'd3110;
    7'd62: zeta_rom = 12'd1227;
    7'd63: zeta_rom = 12'd910;
    7'd64: zeta_rom = 12'd17;
    7'd65: zeta_rom = 12'd2761;
    7'd66: zeta_rom = 12'd583;
    7'd67: zeta_rom = 12'd2649;
    7'd68: zeta_rom = 12'd1637;
    7'd69: zeta_rom = 12'd723;
    7'd70: zeta_rom = 12'd2288;
    7'd71: zeta_rom = 12'd1100;
    7'd72: zeta_rom = 12'd1409;
    7'd73: zeta_rom = 12'd2662;
    7'd74: zeta_rom = 12'd3281;
    7'd75: zeta_rom = 12'd233;
    7'd76: zeta_rom = 12'd756;
    7'd77: zeta_rom = 12'd2156;
    7'd78: zeta_rom = 12'd3015;
    7'd79: zeta_rom = 12'd3050;
    7'd80: zeta_rom = 12'd1703;
    7'd81: zeta_rom = 12'd1651;
    7'd82: zeta_rom = 12'd2789;
    7'd83: zeta_rom = 12'd1789;
    7'd84: zeta_rom = 12'd1847;
    7'd85: zeta_rom = 12'd952;
    7'd86: zeta_rom = 12'd1461;
    7'd87: zeta_rom = 12'd2687;
    7'd88: zeta_rom = 12'd939;
    7'd89: zeta_rom = 12'd2308;
    7'd90: zeta_rom = 12'd2437;
    7'd91: zeta_rom = 12'd2388;
    7'd92: zeta_rom = 12'd733;
    7'd93: zeta_rom = 12'd2337;
    7'd94: zeta_rom = 12'd268;
    7'd95: zeta_rom = 12'd641;
    7'd96: zeta_rom = 12'd1584;
    7'd97: zeta_rom = 12'd2298;
    7'd98: zeta_rom = 12'd2037;
    7'd99: zeta_rom = 12'd3220;
    7'd100: zeta_rom = 12'd375;
    7'd101: zeta_rom = 12'd2549;
    7'd102: zeta_rom = 12'd2090;
    7'd103: zeta_rom = 12'd1645;
    7'd104: zeta_rom = 12'd1063;
    7'd105: zeta_rom = 12'd319;
    7'd106: zeta_rom = 12'd2773;
    7'd107: zeta_rom = 12'd757;
    7'd108: zeta_rom = 12'd2099;
    7'd109: zeta_rom = 12'd561;
    7'd110: zeta_rom = 12'd2466;
    7'd111: zeta_rom = 12'd2594;
    7'd112: zeta_rom = 12'd2804;
    7'd113: zeta_rom = 12'd1092;
    7'd114: zeta_rom = 12'd403;
    7'd115: zeta_rom = 12'd1026;
    7'd116: zeta_rom = 12'd1143;
    7'd117: zeta_rom = 12'd2150;
    7'd118: zeta_rom = 12'd2775;
    7'd119: zeta_rom = 12'd886;
    7'd120: zeta_rom = 12'd1722;
    7'd121: zeta_rom = 12'd1212;
    7'd122: zeta_rom = 12'd1874;
    7'd123: zeta_rom = 12'd1029;
    7'd124: zeta_rom = 12'd2110;
    7'd125: zeta_rom = 12'd2935;
    7'd126: zeta_rom = 12'd885;
    7'd127: zeta_rom = 12'd2154;
    default: zeta_rom = 12'd0;
  endcase
endfunction

// Hang vong Keccak-f[1600] (FIPS 202 Alg. 5).
function automatic logic [63:0] keccak_rc(input logic [4:0] rnd);
  case (rnd)
    5'd0: keccak_rc = 64'h0000000000000001;
    5'd1: keccak_rc = 64'h0000000000008082;
    5'd2: keccak_rc = 64'h800000000000808A;
    5'd3: keccak_rc = 64'h8000000080008000;
    5'd4: keccak_rc = 64'h000000000000808B;
    5'd5: keccak_rc = 64'h0000000080000001;
    5'd6: keccak_rc = 64'h8000000080008081;
    5'd7: keccak_rc = 64'h8000000000008009;
    5'd8: keccak_rc = 64'h000000000000008A;
    5'd9: keccak_rc = 64'h0000000000000088;
    5'd10: keccak_rc = 64'h0000000080008009;
    5'd11: keccak_rc = 64'h000000008000000A;
    5'd12: keccak_rc = 64'h000000008000808B;
    5'd13: keccak_rc = 64'h800000000000008B;
    5'd14: keccak_rc = 64'h8000000000008089;
    5'd15: keccak_rc = 64'h8000000000008003;
    5'd16: keccak_rc = 64'h8000000000008002;
    5'd17: keccak_rc = 64'h8000000000000080;
    5'd18: keccak_rc = 64'h000000000000800A;
    5'd19: keccak_rc = 64'h800000008000000A;
    5'd20: keccak_rc = 64'h8000000080008081;
    5'd21: keccak_rc = 64'h8000000000008080;
    5'd22: keccak_rc = 64'h0000000080000001;
    5'd23: keccak_rc = 64'h8000000080008008;
    default: keccak_rc = 64'h0;
  endcase
endfunction

// Do quay rho r[x][y] (FIPS 202 Alg. 2), lane A[x][y].
function automatic int unsigned keccak_rho(input int unsigned x, input int unsigned y);
  case (5 * y + x)
    0: keccak_rho = 0;
    1: keccak_rho = 1;
    2: keccak_rho = 62;
    3: keccak_rho = 28;
    4: keccak_rho = 27;
    5: keccak_rho = 36;
    6: keccak_rho = 44;
    7: keccak_rho = 6;
    8: keccak_rho = 55;
    9: keccak_rho = 20;
    10: keccak_rho = 3;
    11: keccak_rho = 10;
    12: keccak_rho = 43;
    13: keccak_rho = 25;
    14: keccak_rho = 39;
    15: keccak_rho = 41;
    16: keccak_rho = 45;
    17: keccak_rho = 15;
    18: keccak_rho = 21;
    19: keccak_rho = 8;
    20: keccak_rho = 18;
    21: keccak_rho = 2;
    22: keccak_rho = 61;
    23: keccak_rho = 56;
    24: keccak_rho = 14;
    default: keccak_rho = 0;
  endcase
endfunction
