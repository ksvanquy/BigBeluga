//+------------------------------------------------------------------+
//|                                        CRT.mq5  |
//|   CRT chuan (C1->C2->C3) + vong doi + CISD + che do hien thi R:R |
//+------------------------------------------------------------------+
#property copyright "CRT Blueprint v2"
#property version   "2.20"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- Enums
enum ENUM_INVALID_MODE
  {
   INV_BY_CLOSE = 0,   // Vô hiệu khi nến đóng cửa vượt cực trị C2
   INV_BY_WICK  = 1    // Vô hiệu khi râu chạm cực trị C2
  };

enum ENUM_CRT_STATE
  {
   ST_VALID = 0,
   ST_CISD,
   ST_TP1,
   ST_TP2,
   ST_INVALID,
   ST_EXPIRED
  };

enum ENUM_RR_DISPLAY_MODE
  {
   RR_LINES_AND_TEXT = 0, // Vẽ đường & nhãn các mốc 1R, 2R, 3R...
   RR_TEXT_ONLY      = 1  // Thu gọn: chỉ hiện dòng chữ R:R trên nhãn CISD
  };

enum ENUM_CISD_CONFIRM_MODE
  {
   CISD_EARLY     = 0, // Cho phép CISD từ các nến đã đóng trong C2
   CISD_CONFIRMED = 1  // Chỉ xét CISD sau khi C2 đóng
  };

//--- Inputs: HTF
input group "=== Khung HTF & phạm vi quét ==="
input ENUM_TIMEFRAMES InpHTF            = PERIOD_H4;     // Khung nến HTF xét mô hình CRT
input int             InpLookbackBars   = 200;           // Số nến HTF lịch sử tối đa cần quét
input int             InpMaxPatterns    = 8;             // Số mô hình hiển thị tối đa (mới nhất trước)

//--- Inputs: Core
input group "=== Lõi CRT ==="
input bool            InpAllowDoubleSweep = false;       // Cho phép C2 quét cả hai phía (double purge)
input double          InpMaxSweepDepth  = 0.0;           // Độ sâu quét tối đa (x range C1), 0 = tắt (gợi ý 0.4)
input bool            InpPremiumDiscount = false;        // C2 đóng ở vùng discount (buy) / premium (sell)
input bool            InpWaitC3Closed   = false;         // Chờ C3 đóng cửa mới xét (làm trễ 1 nến HTF)

input group "=== Lọc ATR cho C1 (không thuộc CRT chuẩn) ==="
input bool            InpUseATRFilter   = true;          // Bật lọc biên độ C1 theo ATR
input int             InpATRPeriod      = 14;            // Chu kỳ ATR trên HTF
input double          InpMinATRMult     = 0.60;          // Biên độ C1 tối thiểu (x ATR)
input double          InpMaxATRMult     = 2.20;          // Biên độ C1 tối đa (x ATR)

//--- Inputs: Lifecycle
input group "=== Vòng đời mô hình ==="
input ENUM_INVALID_MODE InpInvalidMode  = INV_BY_CLOSE;  // Cách xác định vô hiệu
input int             InpExpireBars     = 4;             // Hết hạn sau N nến HTF kể từ lúc C2 đóng
input bool            InpHideFinished   = true;          // Ẩn mô hình đã kết thúc (INVALID, EXPIRED, TP2)

//--- Inputs: LTF
input group "=== Xác nhận LTF (CISD) & Biểu thị R:R ==="
input bool                  InpShowCISD     = true;             // Hiển thị CISD trên khung hiện tại (phải nhỏ hơn HTF)
input ENUM_CISD_CONFIRM_MODE InpCISDMode    = CISD_CONFIRMED;   // EARLY: tính trong C2; CONFIRMED: sau khi C2 đóng
input int                   InpCISDLookback = 48;               // Số nến LTF tối đa tìm CISD sau điểm phá
input double                InpMinRR        = 0.0;              // R:R tối thiểu tới TP1 để nhận CISD, 0 = tắt
input bool                  InpShowRR       = true;             // Hiện R:R tới TP1 trên nhãn CISD
input ENUM_RR_DISPLAY_MODE InpRRMode      = RR_LINES_AND_TEXT;// Chế độ hiển thị R:R
input string                InpRRSteps      = "1,2,3";          // Các mốc R cần vẽ (khi chọn vẽ đường & nhãn)
input color                 InpRRColor      = clrMediumSlateBlue;// Màu đường/nhãn mốc R:R

//--- Inputs: Labels / debug
input group "=== Nhãn, log ==="
input bool            InpShowLabels     = true;          // Hiển thị nhãn chữ
input bool            InpEnableDebugLog = false;         // In log lý do loại ra tab Experts
input string          InpPrefix         = "CRT_CISD_";   // Tiền tố đối tượng CRT

//--- Inputs: Visual
input group "=== Màu sắc & kiểu chữ ==="
input color           InpBullColor      = clrDodgerBlue; // Màu CRT+ / CISD+
input color           InpBearColor      = clrTomato;     // Màu CRT- / CISD-
input color           InpEQColor        = clrSilver;     // Màu đường 50% EQ
input color           InpSLColor        = clrOrange;     // Màu đường SL (cực trị C2)
input color           InpDimColor       = clrDimGray;    // Màu mô hình đã INVALID / EXPIRED
input int             InpLineWidth      = 1;             // Độ dày đường C1 & EQ
input int             InpFontSize       = 8;             // Cỡ chữ nhãn
input string          InpFontName       = "Consolas";    // Font chữ nhãn

//--- Types
struct SCisd
  {
   bool     found;
   datetime t_leg;
   datetime t_trig;
   double   level;
   double   rr1;
  };

//--- Global state
int      g_atr_handle        = INVALID_HANDLE;
datetime g_last_htf_bar_time = 0;
datetime g_last_ltf_bar_time = 0;

//+------------------------------------------------------------------+
void DbgLog(const string msg)
  {
   if(InpEnableDebugLog)
      Print("[CRT_DBG | ", _Symbol, " | ", EnumToString((ENUM_TIMEFRAMES)_Period), "] ", msg);
  }

void Reject(const int idx_c2, const string why)
  {
   if(InpEnableDebugLog && idx_c2 <= 10)
      DbgLog("C2 idx=" + IntegerToString(idx_c2) + " bi loai: " + why);
  }

string StateName(const ENUM_CRT_STATE st)
  {
   switch(st)
     {
      case ST_VALID:   return "VALID";
      case ST_CISD:    return "CISD";
      case ST_TP1:     return "TP1";
      case ST_TP2:     return "TP2";
      case ST_INVALID: return "INVALID";
      case ST_EXPIRED: return "EXPIRED";
     }
   return "";
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpUseATRFilter)
     {
      g_atr_handle = iATR(_Symbol, InpHTF, InpATRPeriod);
      if(g_atr_handle == INVALID_HANDLE)
        {
         Print("Khong the tao handle iATR | GetLastError=", GetLastError());
         return(INIT_FAILED);
        }
     }
   g_last_htf_bar_time = 0;
   g_last_ltf_bar_time = 0;
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   if(g_atr_handle != INVALID_HANDLE)
      IndicatorRelease(g_atr_handle);
   ObjectsDeleteAll(0, InpPrefix);
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Ve doan ngang                                                    |
//+------------------------------------------------------------------+
void DrawSegment(const string name, const datetime t1, const datetime t2,
                 const double price, const color clr, const ENUM_LINE_STYLE style, const int width)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   if(ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price))
     {
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE, style);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
      ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
  }

void DrawTextLabel(const string name, const datetime t, const double price,
                   const string text, const color clr, const ENUM_ANCHOR_POINT anchor)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   if(!InpShowLabels)
      return;
   if(ObjectCreate(0, name, OBJ_TEXT, 0, t, price))
     {
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, InpFontName);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpFontSize);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
  }

void DrawSignalArrow(const string name, const datetime t, const double price,
                     const color clr, const bool is_buy)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   ENUM_OBJECT obj_type = is_buy ? OBJ_ARROW_BUY : OBJ_ARROW_SELL;
   if(ObjectCreate(0, name, obj_type, 0, t, price))
     {
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, is_buy ? ANCHOR_TOP : ANCHOR_BOTTOM);
     }
  }

void DrawRRLevels(const string uid, const bool bull, const datetime t_start, const datetime t_end,
                  const double entry, const double sl, const color clr)
  {
   if(InpRRMode != RR_LINES_AND_TEXT || t_end <= t_start)
      return;

   double risk = bull ? (entry - sl) : (sl - entry);
   if(risk <= 0.0)
      return;

   string parts[];
   int cnt = StringSplit(InpRRSteps, ',', parts);
   if(cnt <= 0)
      return;

   for(int i = 0; i < cnt; i++)
     {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(StringLen(s) == 0)
         continue;

      double mult = StringToDouble(s);
      if(mult <= 0.0 || !MathIsValidNumber(mult))
         continue;

      double target = bull ? (entry + mult * risk) : (entry - mult * risk);
      string tag    = StringFormat(" %gR", mult);
      string base   = InpPrefix + "RR_" + IntegerToString(i) + "_" + uid;

      DrawSegment(base + "_L", t_start, t_end, target, clr, STYLE_DOT, 1);
      DrawTextLabel(base + "_T", t_end, target, tag, clr, ANCHOR_LEFT);
     }
  }

//+------------------------------------------------------------------+
//| Vong doi mo hinh + CISD (duyet tung nen dong theo thu tu thoi gian)|
//+------------------------------------------------------------------+
ENUM_CRT_STATE EvaluatePattern(const bool bull, const datetime c2_start, const int psec,
                               const double c1_h, const double c1_l, const double eq,
                               const double sl, SCisd &cisd, datetime &state_time)
  {
   cisd.found  = false;
   cisd.t_leg  = 0;
   cisd.t_trig = 0;
   cisd.level  = 0.0;
   cisd.rr1    = 0.0;
   state_time  = 0;

   ENUM_CRT_STATE st = ST_VALID;

   datetime c2_close = c2_start + (datetime)psec;
   datetime c3_end   = c2_close + (datetime)psec;
   datetime expire_t = c2_close + (datetime)((long)InpExpireBars * psec);
   datetime now_t    = TimeCurrent();

   bool             ltf_mode = (PeriodSeconds(_Period) < psec);
   ENUM_TIMEFRAMES  tf       = ltf_mode ? (ENUM_TIMEFRAMES)_Period : InpHTF;

   datetime stop_t = c2_start + (datetime)((long)(InpExpireBars + 2) * psec);
   if(stop_t > now_t)
      stop_t = now_t;

   datetime tt[];
   double   oo[], hh[], ll[], cc[];
   ArraySetAsSeries(tt, false);
   ArraySetAsSeries(oo, false);
   ArraySetAsSeries(hh, false);
   ArraySetAsSeries(ll, false);
   ArraySetAsSeries(cc, false);

   int n = CopyTime(_Symbol, tf, c2_start, stop_t, tt);
   if(n <= 0)
      return(st);
   if(CopyOpen(_Symbol, tf, c2_start, stop_t, oo) < n ||
      CopyHigh(_Symbol, tf, c2_start, stop_t, hh) < n ||
      CopyLow(_Symbol, tf, c2_start, stop_t, ll) < n ||
      CopyClose(_Symbol, tf, c2_start, stop_t, cc) < n)
      return(st);

   datetime cur_bar = iTime(_Symbol, tf, 0);
   while(n > 0 && tt[n - 1] >= cur_bar)
      n--;

   bool want_cisd  = (InpShowCISD && ltf_mode);
   bool cisd_done  = !want_cisd;
   int  brk        = -1;
   int  ext_idx    = -1;
   int  leg_i      = -1;
   int  since_brk  = 0;
   bool cisd_trigger_before_c2 = false;
   double ext_ref  = bull ? DBL_MAX : -DBL_MAX;
   double level    = 0.0;

   for(int i = 0; i < n; i++)
     {
      datetime t        = tt[i];
      bool     after_c2 = (t >= c2_close);

      //--- 1. Het han / vo hieu
      if(after_c2 && (st == ST_VALID || st == ST_CISD))
        {
         if(t >= expire_t)
           {
            st = ST_EXPIRED;
            state_time = t;
            break;
           }
         bool inv;
         if(bull)
            inv = (InpInvalidMode == INV_BY_WICK) ? (ll[i] < sl) : (cc[i] < sl);
         else
            inv = (InpInvalidMode == INV_BY_WICK) ? (hh[i] > sl) : (cc[i] > sl);
         if(inv)
           {
            st = ST_INVALID;
            state_time = t;
            break;
           }
        }

      //--- 2. CISD
      if(!cisd_done)
        {
         if(t >= c3_end)
            cisd_done = true;
         else
           {
            if(brk < 0)
              {
               bool broke = bull ? (ll[i] < c1_l) : (hh[i] > c1_h);
               if(broke)
                  brk = i;
              }
            if(brk >= 0)
              {
               since_brk++;
               if(since_brk > InpCISDLookback)
                  cisd_done = true;
               else
                 {
                  bool trig = false;
                  bool raw_trig = false;
                  if(ext_idx >= 0 && i > ext_idx)
                     raw_trig = bull ? (cc[i] > level) : (cc[i] < level);
                  trig = raw_trig && (InpCISDMode == CISD_EARLY || after_c2);
                  if(raw_trig && InpCISDMode == CISD_CONFIRMED && !after_c2)
                     cisd_trigger_before_c2 = true;

                  if(trig)
                    {
                     double risk = bull ? (level - sl) : (sl - level);
                     double rew  = bull ? (eq - level) : (level - eq);
                     double rr1  = (risk > 0.0) ? rew / risk : 0.0;
                     if(InpMinRR <= 0.0 || rr1 >= InpMinRR)
                       {
                        cisd.found  = true;
                        cisd.t_leg  = tt[leg_i];
                        cisd.t_trig = t;
                        cisd.level  = level;
                        cisd.rr1    = rr1;
                        if(st == ST_VALID)
                           st = ST_CISD;
                       }
                     cisd_done = true;
                    }
                  else
                    {
                     bool new_ext = bull ? (ll[i] < ext_ref) : (hh[i] > ext_ref);
                     if(new_ext)
                       {
                        ext_ref = bull ? ll[i] : hh[i];
                        ext_idx = i;
                        //--- Chuoi nen nguoc chieu ket thuc tai cuc tri
                        int k = ext_idx;
                        bool counter_k = bull ? (cc[k] < oo[k]) : (cc[k] > oo[k]);
                        if(!counter_k)
                          {
                           bool counter_p = (k - 1 >= 0) && (bull ? (cc[k - 1] < oo[k - 1]) : (cc[k - 1] > oo[k - 1]));
                           k = counter_p ? (k - 1) : -1;
                          }
                        if(k >= 0)
                          {
                           while(k - 1 >= 0 && (bull ? (cc[k - 1] < oo[k - 1]) : (cc[k - 1] > oo[k - 1])))
                              k--;
                           level = oo[k];
                           leg_i = k;
                          }
                        else
                          {
                           level = bull ? hh[ext_idx] : ll[ext_idx];
                           leg_i = ext_idx;
                          }
                       }
                    }
                 }
              }
           }
        }

      //--- 3. TP1 / TP2
      if(after_c2)
        {
         if(st == ST_VALID || st == ST_CISD)
           {
            bool tp1 = bull ? (hh[i] >= eq) : (ll[i] <= eq);
            if(tp1)
              {
               st = ST_TP1;
               state_time = t;
              }
           }
         if(st == ST_TP1)
           {
            bool tp2 = bull ? (hh[i] >= c1_h) : (ll[i] <= c1_l);
            if(tp2)
              {
               st = ST_TP2;
               state_time = t;
               break;
              }
           }
        }
     }

   if((st == ST_VALID || st == ST_CISD) && now_t >= expire_t)
      st = ST_EXPIRED;

   if(want_cisd && !cisd.found)
     {
      string break_time   = (brk >= 0) ? TimeToString(tt[brk], TIME_DATE | TIME_MINUTES) : "none";
      string extreme_time = (ext_idx >= 0) ? TimeToString(tt[ext_idx], TIME_DATE | TIME_MINUTES) : "none";
      DbgLog("CISD not found | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES) +
             " | mode=" + EnumToString(InpCISDMode) +
             " | break=" + break_time +
             " | extreme=" + extreme_time +
             " | trigger_before_C2_close=" + (cisd_trigger_before_c2 ? "yes" : "no") +
             " | bars_since_break=" + IntegerToString(since_brk));
     }

   return(st);
  }

//+------------------------------------------------------------------+
//| Ve mot mo hinh                                                   |
//+------------------------------------------------------------------+
void DrawPattern(const string uid, const bool bull, const datetime t_c1, const datetime t_c2,
                 const int psec, const double c1_h, const double c1_l, const double eq,
                 const double c2_h, const double c2_l, const double c1_rng,
                 const ENUM_CRT_STATE st, const SCisd &cisd)
  {
   bool     dead   = (st == ST_INVALID || st == ST_EXPIRED);
   color    clr    = dead ? InpDimColor : (bull ? InpBullColor : InpBearColor);
   color    eq_clr = dead ? InpDimColor : InpEQColor;
   color    sl_clr = dead ? InpDimColor : InpSLColor;
   color    rr_clr = dead ? InpDimColor : InpRRColor;
   datetime t_end  = t_c2 + (datetime)(2 * psec);
   double   sl     = bull ? c2_l : c2_h;

   DrawSegment(InpPrefix + "H_"  + uid, t_c1, t_end, c1_h, clr,    STYLE_DASH,    InpLineWidth);
   DrawSegment(InpPrefix + "L_"  + uid, t_c1, t_end, c1_l, clr,    STYLE_DASH,    InpLineWidth);
   DrawSegment(InpPrefix + "EQ_" + uid, t_c1, t_end, eq,   eq_clr, STYLE_DOT,     InpLineWidth);
   DrawSegment(InpPrefix + "SL_" + uid, t_c2, t_end, sl,   sl_clr, STYLE_DASHDOT, 1);

   DrawTextLabel(InpPrefix + "LBL_H_"  + uid, t_end, c1_h, bull ? " C1-H (TP2)" : " C1-H", clr,    ANCHOR_LEFT);
   DrawTextLabel(InpPrefix + "LBL_L_"  + uid, t_end, c1_l, bull ? " C1-L" : " C1-L (TP2)", clr,    ANCHOR_LEFT);
   DrawTextLabel(InpPrefix + "LBL_EQ_" + uid, t_end, eq,   " 50% EQ (TP1)",                 eq_clr, ANCHOR_LEFT);
   DrawTextLabel(InpPrefix + "LBL_SL_" + uid, t_end, sl,   " SL",                           sl_clr, ANCHOR_LEFT);

   string sig = (bull ? "CRT+ | " : "CRT- | ") + StateName(st);
   if(bull)
     {
      DrawSignalArrow(InpPrefix + "ARR_" + uid, t_c2, c2_l - 0.15 * c1_rng, clr, true);
      DrawTextLabel(InpPrefix + "LBL_SIG_" + uid, t_c2, c2_l - 0.32 * c1_rng, sig, clr, ANCHOR_UPPER);
     }
   else
     {
      DrawSignalArrow(InpPrefix + "ARR_" + uid, t_c2, c2_h + 0.15 * c1_rng, clr, false);
      DrawTextLabel(InpPrefix + "LBL_SIG_" + uid, t_c2, c2_h + 0.32 * c1_rng, sig, clr, ANCHOR_LOWER);
     }

   if(cisd.found)
     {
      DrawSegment(InpPrefix + "CISD_L_" + uid, cisd.t_leg, cisd.t_trig, cisd.level, clr, STYLE_DASHDOT, 1);
      string txt = bull ? " CISD+ Entry" : " CISD- Entry";
      if(InpShowRR && cisd.rr1 > 0.0)
         txt += StringFormat(" | R:R %.1f", cisd.rr1);
      DrawTextLabel(InpPrefix + "CISD_T_" + uid, cisd.t_trig, cisd.level, txt, clr, ANCHOR_LEFT);
      DrawRRLevels(uid, bull, cisd.t_trig, t_end, cisd.level, sl, rr_clr);
     }
  }

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const int begin,
                const double &price[])
  {
   datetime cur_htf_t = iTime(_Symbol, InpHTF, 0);
   if(cur_htf_t <= 0)
      return(0);
   datetime cur_ltf_t = iTime(_Symbol, _Period, 0);

   if(prev_calculated > 0 && cur_htf_t == g_last_htf_bar_time && cur_ltf_t == g_last_ltf_bar_time)
      return(rates_total);

   int bars_htf = iBars(_Symbol, InpHTF);
   if(bars_htf < 8)
      return(0);
   int count = MathMin(InpLookbackBars, bars_htf - 3);
   if(count < 4)
      return(0);
   if(InpUseATRFilter && BarsCalculated(g_atr_handle) < count + 1)
      return(0);

   datetime htf_time[];
   double   htf_open[], htf_high[], htf_low[], htf_close[], atr_buf[];
   ArraySetAsSeries(htf_time, true);
   ArraySetAsSeries(htf_open, true);
   ArraySetAsSeries(htf_high, true);
   ArraySetAsSeries(htf_low, true);
   ArraySetAsSeries(htf_close, true);
   ArraySetAsSeries(atr_buf, true);

   int cp_t = CopyTime(_Symbol, InpHTF, 0, count + 1, htf_time);
   int cp_o = CopyOpen(_Symbol, InpHTF, 0, count + 1, htf_open);
   int cp_h = CopyHigh(_Symbol, InpHTF, 0, count + 1, htf_high);
   int cp_l = CopyLow(_Symbol, InpHTF, 0, count + 1, htf_low);
   int cp_c = CopyClose(_Symbol, InpHTF, 0, count + 1, htf_close);
   int avail = MathMin(MathMin(cp_t, cp_o), MathMin(MathMin(cp_h, cp_l), cp_c));
   if(InpUseATRFilter)
     {
      int cp_a = CopyBuffer(g_atr_handle, 0, 0, count + 1, atr_buf);
      avail = MathMin(avail, cp_a);
     }
   if(avail < 4)
     {
      DbgLog("Copy chua du du lieu | avail=" + IntegerToString(avail));
      return(0);
     }

   g_last_htf_bar_time = cur_htf_t;
   g_last_ltf_bar_time = cur_ltf_t;
   ObjectsDeleteAll(0, InpPrefix);

   int psec = PeriodSeconds(InpHTF);
   if(psec <= 0)
      psec = 14400;

   int first_c2 = InpWaitC3Closed ? 2 : 1;
   int max_c1   = avail - 1;
   int drawn    = 0;

   for(int idx_c2 = first_c2; idx_c2 < max_c1 && drawn < InpMaxPatterns; idx_c2++)
     {
      int idx_c1 = idx_c2 + 1;

      double c1_h   = htf_high[idx_c1];
      double c1_l   = htf_low[idx_c1];
      double c1_rng = c1_h - c1_l;
      double c1_eq  = 0.5 * (c1_h + c1_l);
      if(c1_rng <= 0.0)
        {
         Reject(idx_c2, "C1 range <= 0");
         continue;
        }

      if(InpUseATRFilter)
        {
         double atr = atr_buf[idx_c1];
         if(atr <= 0.0 || !MathIsValidNumber(atr))
           {
            Reject(idx_c2, "ATR khong hop le");
            continue;
           }
         if(c1_rng < InpMinATRMult * atr || c1_rng > InpMaxATRMult * atr)
           {
            Reject(idx_c2, "C1 ngoai bien ATR");
            continue;
           }
        }

      double c2_h = htf_high[idx_c2];
      double c2_l = htf_low[idx_c2];
      double c2_o = htf_open[idx_c2];
      double c2_c = htf_close[idx_c2];
      double c2_rng = c2_h - c2_l;
      if(c2_rng <= 0.0)
        {
         Reject(idx_c2, "C2 range <= 0");
         continue;
        }

      bool swept_low  = (c2_l < c1_l);
      bool swept_high = (c2_h > c1_h);
      if(!swept_low && !swept_high)
        {
         Reject(idx_c2, "C2 khong quet C1 (inside bar)");
         continue;
        }
      if(!(c2_c > c1_l && c2_c < c1_h))
        {
         Reject(idx_c2, "C2 dong cua ngoai range C1 (breakout)");
         continue;
        }

      bool bull = false;
      if(swept_low && !swept_high)
         bull = true;
      else if(swept_high && !swept_low)
         bull = false;
      else
        {
         if(!InpAllowDoubleSweep)
           {
            Reject(idx_c2, "C2 quet ca hai phia");
            continue;
           }
         bull = (c2_c > c2_o);
        }

      if(InpMaxSweepDepth > 0.0)
        {
         double depth = bull ? (c1_l - c2_l) / c1_rng : (c2_h - c1_h) / c1_rng;
         if(depth > InpMaxSweepDepth)
           {
            Reject(idx_c2, "quet qua sau");
            continue;
           }
        }

      if(InpPremiumDiscount)
        {
         if((bull && c2_c >= c1_eq) || (!bull && c2_c <= c1_eq))
           {
            Reject(idx_c2, "khong dung vung premium/discount");
            continue;
           }
        }

      //--- Mo hinh hop le: danh gia vong doi + CISD
      double sl = bull ? c2_l : c2_h;
      SCisd cisd;
      datetime state_time = 0;
      ENUM_CRT_STATE st = EvaluatePattern(bull, htf_time[idx_c2], psec, c1_h, c1_l, c1_eq, sl, cisd, state_time);

      bool finished = (st == ST_INVALID || st == ST_EXPIRED || st == ST_TP2);
      if(!(InpHideFinished && finished))
        {
         string uid = IntegerToString((long)htf_time[idx_c1]);
         DrawPattern(uid, bull, htf_time[idx_c1], htf_time[idx_c2], psec, c1_h, c1_l, c1_eq,
                     c2_h, c2_l, c1_rng, st, cisd);
         drawn++;
        }
     }

   DbgLog("Done | bars_htf=" + IntegerToString(bars_htf) +
          " | avail=" + IntegerToString(avail) +
          " | drawn=" + IntegerToString(drawn));

   ChartRedraw(0);
   return(rates_total);
  }
//+------------------------------------------------------------------+