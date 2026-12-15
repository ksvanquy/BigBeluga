//+------------------------------------------------------------------+
//|                                                      CRT_EA.mq5  |
//|     CRT (C1->C2->C3) + CISD + Signal + Execution EA (5 Layers)   |
//+------------------------------------------------------------------+
#property copyright "CRT Blueprint v2"
#property version   "2.81"
#property strict

#include <Trade\Trade.mqh>

//+------------------------------------------------------------------+
//| [L0-CONFIG] ENUMS, STRUCTS, INPUTS & CONFIG BUILDER              |
//+------------------------------------------------------------------+
enum ENUM_INVALID_MODE
  {
   INV_BY_CLOSE = 0,   // Invalidate when a candle closes beyond the C2 extreme
   INV_BY_WICK  = 1    // Invalidate when a wick exceeds the C2 extreme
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
   RR_LINES_AND_TEXT = 0, // Draw R:R lines and labels for the configured levels
   RR_TEXT_ONLY      = 1  // Show R:R text only in the CISD label
  };

enum ENUM_SIG_REJECT
  {
   REJ_NONE = 0,
   REJ_BUSY,      // another signalled pattern is still active
   REJ_USED,      // pattern already produced a signal
   REJ_NO_CISD,   // CISD not found
   REJ_STALE,     // CISD did not trigger on the last closed LTF bar
   REJ_STATE,     // pattern not in CISD state (invalid / expired / ...)
   REJ_TP1_HIT,   // price already reached TP1 / beyond
   REJ_RR,        // real R:R below minimum
   REJ_FILTER     // operational filter rejected
  };

enum ENUM_CRT_TP_MODE
  {
   TP_MODE_TP1_ONLY    = 0, // Single order with TP at TP1 (50% EQ)
   TP_MODE_TP2_ONLY    = 1, // Single order with TP at TP2 (C1 extreme)
   TP_MODE_PARTIAL_TP1 = 2, // TP at TP2, close partial & move SL to BE at TP1
   TP_MODE_FIXED_RR    = 3  // Fixed R:R target (e.g. 2.0R) instead of CRT structural TP
  };

//--- Inputs: HTF & Scan
input group "=== [L0] HTF Timeframe & Scan Range ==="
input ENUM_TIMEFRAMES  InpHTF               = PERIOD_H4;          // HTF used to detect CRT patterns (default H4)
input int              InpLookbackBars      = 200;                // Maximum number of historical HTF bars to scan
input int              InpMaxPatterns       = 8;                  // Maximum patterns to display (newest first)

//--- Inputs: CRT Core
input group "=== [L1] CRT Core ==="
input bool             InpAllowDoubleSweep  = false;              // Allow C2 to sweep both sides (double sweep)
input double           InpMaxSweepDepth   = 0.0;                // Maximum sweep depth in C1 ranges; 0 disables
input bool             InpPremiumDiscount  = false;              // Require C2 close in discount (long) / premium (short)
input bool             InpWaitC3Closed    = false;              // Wait for C3 to close before evaluation

//--- Inputs: Lifecycle
input group "=== [L1] Pattern Lifecycle ==="
input ENUM_INVALID_MODE InpInvalidMode      = INV_BY_CLOSE;       // Invalidation rule
input int              InpExpireBars        = 4;                  // Expire after N actual HTF bars from C2 close
input bool             InpHideFinished      = true;               // Hide finished patterns (INVALID, EXPIRED, TP2)

//--- Inputs: LTF & CISD
input group "=== [L1] LTF Confirmation (CISD) & R:R ==="
input ENUM_TIMEFRAMES        InpLTF         = PERIOD_M15;         // LTF used to detect CISD / signals (default M15, < HTF)
input bool                   InpShowCISD    = true;               // Enable CISD detection on LTF
input int                    InpCISDLookback= 48;                 // Maximum LTF bars to search after the break
input double                 InpMinRR       = 0.0;                // Minimum R:R to TP1; 0 disables the filter
input bool                   InpShowRR      = true;               // Show R:R to TP1 in the CISD label
input ENUM_RR_DISPLAY_MODE   InpRRMode      = RR_LINES_AND_TEXT;  // R:R display mode
input string                 InpRRSteps     = "1,2,3";            // R levels to draw when line-and-label mode is selected
input color                  InpRRColor     = clrMediumSlateBlue; // Color for R:R lines and labels

//--- Inputs: Signal Layer
input group "=== [L2] Signal Layer ==="
input int              InpSignalScanC2      = 3;                  // Number of most recent C2 patterns scanned for fresh signals
input bool             InpLogSignals        = true;               // Print fresh signals to the Experts tab
input bool             InpPersistSignalState= true;               // Save active/used signal IDs in GlobalVariables
input int              InpMaxSpreadPoints   = 0;                  // Max spread in points (0 = disabled)
input bool             InpUseUTCHourFilter  = false;              // Enable UTC hour filter for signals
input int              InpUTCStartHour      = 0;                  // UTC start hour (0..23)
input int              InpUTCEndHour        = 23;                 // UTC end hour (0..23)

//--- Inputs: Execution Layer
input group "=== [L3] Execution & Risk Management ==="
input bool             InpEnableTrading     = false;              // Enable live/tester order execution
input ulong            InpMagicNumber       = 20261215;           // EA Magic Number
input double           InpRiskPercent       = 1.0;                // Risk per trade (% of Balance)
input double           InpFixedLot          = 0.0;                // Fixed lot (if > 0, overrides RiskPercent)
input ENUM_CRT_TP_MODE InpTPMode            = TP_MODE_FIXED_RR;   // Target management mode (default 1:2 fixed R:R)
input double           InpFixedRR           = 2.0;                // Fixed R:R ratio (e.g. 2.0 = 1:2 risk-to-reward)
input double           InpPartialClosePct   = 50.0;               // % volume to close at TP1 (for PARTIAL_TP1)
input bool             InpMoveSLToBEAtTP1   = true;               // Move SL to Break-Even when TP1 is hit (for PARTIAL_TP1)
input int              InpSlippagePoints    = 30;                 // Max deviation in points

//--- Inputs: Visual & Debug
input group "=== [L4] Visual & Debug ==="
input bool             InpEnableDraw        = true;               // Draw chart objects (auto-disabled during optimization)
input bool             InpShowLabels        = true;               // Show text labels
input bool             InpEnableDebugLog    = true;               // Log diagnostics to the Experts tab
input string           InpPrefix            = "CRT_CISD_";        // Prefix for chart objects
input color            InpBullColor         = clrDodgerBlue;      // CRT+ / CISD+ color
input color            InpBearColor         = clrTomato;          // CRT- / CISD- color
input color            InpEQColor           = clrSilver;          // 50% EQ line color
input color            InpSLColor           = clrOrange;          // Stop-loss line color (C2 extreme)
input color            InpDimColor          = clrDimGray;         // Color for INVALID / EXPIRED patterns
input int              InpLineWidth         = 1;                  // C1 and EQ line width
input int              InpFontSize          = 8;                  // Label font size
input string           InpFontName          = "Consolas";         // Label font

struct SCRTConfig
  {
   ENUM_TIMEFRAMES      htf;
   int                  lookback_bars;
   int                  max_patterns;

   bool                 allow_double_sweep;
   double               max_sweep_depth;
   bool                 premium_discount;
   bool                 wait_c3_closed;

   ENUM_INVALID_MODE    invalid_mode;
   int                  expire_bars;
   bool                 hide_finished;

   ENUM_TIMEFRAMES      ltf;
   bool                 show_cisd;
   int                  cisd_lookback;
   double               min_rr;
   bool                 show_rr;
   ENUM_RR_DISPLAY_MODE rr_mode;
   string               rr_steps;
   color                rr_color;

   int                  signal_scan_c2;
   bool                 log_signals;
   bool                 persist_signal_state;
   int                  max_spread_points;
   bool                 use_utc_hour_filter;
   int                  utc_start_hour;
   int                  utc_end_hour;

   bool                 enable_trading;
   ulong                magic_number;
   double               risk_percent;
   double               fixed_lot;
   ENUM_CRT_TP_MODE     tp_mode;
   double               fixed_rr;
   double               partial_close_pct;
   bool                 move_sl_be_tp1;
   int                  slippage_points;

   bool                 enable_draw;
   bool                 show_labels;
   bool                 enable_debug_log;
   string               prefix;
   color                bull_color;
   color                bear_color;
   color                eq_color;
   color                sl_color;
   color                dim_color;
   int                  line_width;
   int                  font_size;
   string               font_name;
  };

struct SCRTCandidate
  {
   bool           bull;
   datetime       t_c1;
   datetime       t_c2;
   double         c1_h;
   double         c1_l;
   double         c1_rng;
   double         c1_eq;
   double         c2_h;
   double         c2_l;
   double         sl;
   ENUM_CRT_STATE state;
   datetime       state_time;
  };

struct SCisd
  {
   bool     found;
   datetime t_leg;
   datetime t_trig;
   double   level;
   double   rr1;
  };

struct SPatternWindow
  {
   datetime c2_close;
   datetime c3_end;
   datetime expire_t;
  };

struct SCisdTracker
  {
   bool     done;
   int      brk;
   int      ext_idx;
   int      leg_i;
   int      since_brk;
   double   ext_ref;
   double   level;
  };

struct SPatternPalette
  {
   color main_clr;
   color eq_clr;
   color sl_clr;
   color rr_clr;
  };

struct SCRTSignal
  {
   bool     valid;
   bool     bull;
   datetime id;          // t_c1: pattern identity key
   datetime t_signal;    // open time of the closed LTF bar that confirmed CISD
   double   cisd_level;  // CISD level (reference only)
   double   entry_ref;   // close of the confirming LTF bar
   double   sl;          // C2 extreme
   double   tp1;         // 50% EQ of C1
   double   tp2;         // opposite extreme of C1
   double   rr_ref;      // R:R to TP1 measured from entry_ref
  };

//--- Global state
#define SIGNAL_MEMORY 64

datetime      g_last_htf_bar_time = 0;
datetime      g_last_ltf_bar_time = 0;
bool          g_data_incomplete   = false;
bool          g_need_redraw       = true;

datetime      g_used_ids[];
datetime      g_sig_last_bar      = 0;
datetime      g_active_id         = 0;
SCRTCandidate g_active;

CTrade        g_trade;

SCRTConfig BuildConfigFromInputs()
  {
   SCRTConfig cfg;
   cfg.htf                 = (InpHTF == PERIOD_CURRENT) ? PERIOD_H4  : InpHTF;
   cfg.lookback_bars       = InpLookbackBars;
   cfg.max_patterns        = InpMaxPatterns;

   cfg.allow_double_sweep  = InpAllowDoubleSweep;
   cfg.max_sweep_depth     = InpMaxSweepDepth;
   cfg.premium_discount    = InpPremiumDiscount;
   cfg.wait_c3_closed      = InpWaitC3Closed;

   cfg.invalid_mode        = InpInvalidMode;
   cfg.expire_bars         = InpExpireBars;
   cfg.hide_finished       = InpHideFinished;

   cfg.ltf                 = (InpLTF == PERIOD_CURRENT) ? PERIOD_M15 : InpLTF;
   cfg.show_cisd           = InpShowCISD;
   cfg.cisd_lookback       = InpCISDLookback;
   cfg.min_rr              = InpMinRR;
   cfg.show_rr             = InpShowRR;
   cfg.rr_mode             = InpRRMode;
   cfg.rr_steps            = InpRRSteps;
   cfg.rr_color            = InpRRColor;

   cfg.signal_scan_c2      = InpSignalScanC2;
   cfg.log_signals         = InpLogSignals;
   cfg.persist_signal_state= InpPersistSignalState;
   cfg.max_spread_points   = InpMaxSpreadPoints;
   cfg.use_utc_hour_filter = InpUseUTCHourFilter;
   cfg.utc_start_hour      = InpUTCStartHour;
   cfg.utc_end_hour        = InpUTCEndHour;

   cfg.enable_trading      = InpEnableTrading;
   cfg.magic_number        = InpMagicNumber;
   cfg.risk_percent        = InpRiskPercent;
   cfg.fixed_lot           = InpFixedLot;
   cfg.tp_mode             = InpTPMode;
   cfg.fixed_rr            = InpFixedRR;
   cfg.partial_close_pct   = InpPartialClosePct;
   cfg.move_sl_be_tp1      = InpMoveSLToBEAtTP1;
   cfg.slippage_points     = InpSlippagePoints;

   cfg.enable_draw         = InpEnableDraw && !MQLInfoInteger(MQL_OPTIMIZATION);
   cfg.show_labels         = InpShowLabels;
   cfg.enable_debug_log    = InpEnableDebugLog;
   cfg.prefix              = InpPrefix;
   cfg.bull_color          = InpBullColor;
   cfg.bear_color          = InpBearColor;
   cfg.eq_color            = InpEQColor;
   cfg.sl_color            = InpSLColor;
   cfg.dim_color           = InpDimColor;
   cfg.line_width          = InpLineWidth;
   cfg.font_size           = InpFontSize;
   cfg.font_name           = InpFontName;
   return(cfg);
  }

void DbgLog(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf, const string msg)
  {
   if(cfg.enable_debug_log)
      Print("[CRT_DBG | ", symbol, " | ", EnumToString(chart_tf), "] ", msg);
  }

void Reject(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
            const int idx_c2, const string why)
  {
   if(cfg.enable_debug_log && idx_c2 <= 10)
      DbgLog(cfg, symbol, chart_tf, "C2 idx=" + IntegerToString(idx_c2) + " bi loai: " + why);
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

bool IsFinishedState(const ENUM_CRT_STATE st)
  {
   return(st == ST_INVALID || st == ST_EXPIRED || st == ST_TP2);
  }

//+------------------------------------------------------------------+
//| [L1-CORE] PURE CRT & CISD ENGINE (NO DRAW, NO ORDER EXECUTION)    |
//+------------------------------------------------------------------+
bool ResolvePatternWindow(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                          const datetime c2_start, SPatternWindow &win)
  {
   win.c2_close = 0;
   win.c3_end   = 0;
   win.expire_t = 0;

   int c2_shift = iBarShift(symbol, cfg.htf, c2_start, true);
   if(c2_shift < 1)
     {
      g_data_incomplete = true;
      DbgLog(cfg, symbol, chart_tf, "Khong tim thay C2 HTF | time=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES));
      return(false);
     }

   win.c2_close = iTime(symbol, cfg.htf, c2_shift - 1);
   if(win.c2_close <= 0)
     {
      g_data_incomplete = true;
      DbgLog(cfg, symbol, chart_tf, "Khong xac dinh duoc thoi diem dong C2 | time=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES));
      return(false);
     }

   win.c3_end = (c2_shift >= 2) ? iTime(symbol, cfg.htf, c2_shift - 2) : 0;

   if(cfg.expire_bars <= 0)
      win.expire_t = win.c2_close;
   else
     {
      int expire_shift = c2_shift - cfg.expire_bars - 1;
      if(expire_shift >= 0)
         win.expire_t = iTime(symbol, cfg.htf, expire_shift);
     }

   return(true);
  }

int LoadClosedEvaluationBars(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                             const ENUM_TIMEFRAMES tf, const datetime c2_start, const datetime stop_t,
                             datetime &tt[], double &oo[], double &hh[], double &ll[], double &cc[])
  {
   ArraySetAsSeries(tt, false);
   ArraySetAsSeries(oo, false);
   ArraySetAsSeries(hh, false);
   ArraySetAsSeries(ll, false);
   ArraySetAsSeries(cc, false);

   int n = CopyTime(symbol, tf, c2_start, stop_t, tt);
   if(n <= 0)
     {
      g_data_incomplete = true;
      DbgLog(cfg, symbol, chart_tf, "Evaluate skip | CopyTime=" + IntegerToString(n) +
                                    " | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES) +
                                    " | tf=" + EnumToString(tf));
      return(0);
     }

   int cp_o = CopyOpen(symbol, tf, c2_start, stop_t, oo);
   int cp_h = CopyHigh(symbol, tf, c2_start, stop_t, hh);
   int cp_l = CopyLow(symbol, tf, c2_start, stop_t, ll);
   int cp_c = CopyClose(symbol, tf, c2_start, stop_t, cc);
   if(cp_o < n || cp_h < n || cp_l < n || cp_c < n)
     {
      g_data_incomplete = true;
      DbgLog(cfg, symbol, chart_tf, "Evaluate skip | incomplete OHLC | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES));
      return(0);
     }

   datetime cur_bar = iTime(symbol, tf, 0);
   while(n > 0 && tt[n - 1] >= cur_bar)
      n--;

   return(n);
  }

bool CheckInvalidated(const SCRTConfig &cfg, const bool bull, const double sl,
                      const double high_i, const double low_i, const double close_i)
  {
   if(bull)
      return (cfg.invalid_mode == INV_BY_WICK) ? (low_i < sl) : (close_i < sl);
   return (cfg.invalid_mode == INV_BY_WICK) ? (high_i > sl) : (close_i > sl);
  }

void UpdateCISDExtreme(const bool bull, const int i,
                       const double &oo[], const double &hh[], const double &ll[], const double &cc[],
                       SCisdTracker &tr)
  {
   bool new_ext = bull ? (ll[i] < tr.ext_ref) : (hh[i] > tr.ext_ref);
   if(!new_ext)
      return;

   tr.ext_ref = bull ? ll[i] : hh[i];
   tr.ext_idx = i;

   int k = tr.ext_idx;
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
      tr.level = oo[k];
      tr.leg_i = k;
     }
   else
     {
      tr.level = bull ? hh[tr.ext_idx] : ll[tr.ext_idx];
      tr.leg_i = tr.ext_idx;
     }
  }

bool ShouldStopCISDSearch(const SCRTConfig &cfg, const datetime bar_t, const datetime c3_end,
                          SCisdTracker &tr)
  {
   if(c3_end > 0 && bar_t >= c3_end)
     {
      tr.done = true;
      return(true);
     }
   if(tr.since_brk > cfg.cisd_lookback)
     {
      tr.done = true;
      return(true);
     }
   return(false);
  }

void UpdateCISDBreak(const bool bull, const int i, const double c1_h, const double c1_l,
                     const double &hh[], const double &ll[], SCisdTracker &tr)
  {
   if(tr.brk >= 0)
      return;

   bool broke = bull ? (ll[i] < c1_l) : (hh[i] > c1_h);
   if(broke)
      tr.brk = i;
  }

bool TryConfirmCISD(const SCRTConfig &cfg, const bool bull, const int i, const bool after_c2,
                    const double eq, const double sl, const datetime &tt[], const double &cc[],
                    SCisdTracker &tr, SCisd &cisd, ENUM_CRT_STATE &st)
  {
   if(!after_c2 || tr.ext_idx < 0 || i <= tr.ext_idx)
      return(false);

   bool trig = bull ? (cc[i] > tr.level) : (cc[i] < tr.level);
   if(!trig)
      return(false);

   double risk = bull ? (tr.level - sl) : (sl - tr.level);
   double rew  = bull ? (eq - tr.level) : (tr.level - eq);
   double rr1  = (risk > 0.0) ? rew / risk : 0.0;
   if(cfg.min_rr <= 0.0 || rr1 >= cfg.min_rr)
     {
      cisd.found  = true;
      cisd.t_leg  = tt[tr.leg_i];
      cisd.t_trig = tt[i];
      cisd.level  = tr.level;
      cisd.rr1    = rr1;
      if(st == ST_VALID)
         st = ST_CISD;
     }

   tr.done = true;
   return(true);
  }

void UpdateCISD(const SCRTConfig &cfg, const bool bull, const int i, const bool after_c2, const datetime c3_end,
                const double c1_h, const double c1_l, const double eq, const double sl,
                const datetime &tt[], const double &oo[], const double &hh[], const double &ll[], const double &cc[],
                SCisdTracker &tr, SCisd &cisd, ENUM_CRT_STATE &st)
  {
   if(tr.done)
      return;

   if(c3_end > 0 && tt[i] >= c3_end)
     {
      tr.done = true;
      return;
     }

   UpdateCISDBreak(bull, i, c1_h, c1_l, hh, ll, tr);
   if(tr.brk < 0)
      return;

   tr.since_brk++;
   if(ShouldStopCISDSearch(cfg, tt[i], c3_end, tr))
      return;

   if(TryConfirmCISD(cfg, bull, i, after_c2, eq, sl, tt, cc, tr, cisd, st))
      return;

   UpdateCISDExtreme(bull, i, oo, hh, ll, cc, tr);
  }

bool UpdateTargets(const bool bull, const datetime t, const double high_i, const double low_i,
                   const double eq, const double c1_h, const double c1_l,
                   ENUM_CRT_STATE &st, datetime &state_time)
  {
   if(st == ST_VALID || st == ST_CISD)
     {
      bool tp1 = bull ? (high_i >= eq) : (low_i <= eq);
      if(tp1)
        {
         st = ST_TP1;
         state_time = t;
        }
     }

   if(st == ST_TP1)
     {
      bool tp2 = bull ? (high_i >= c1_h) : (low_i <= c1_l);
      if(tp2)
        {
         st = ST_TP2;
         state_time = t;
         return(true);
        }
     }

   return(false);
  }

ENUM_CRT_STATE EvaluatePattern(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                               const bool bull, const datetime c2_start, const int psec,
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

   SPatternWindow win;
   if(!ResolvePatternWindow(cfg, symbol, chart_tf, c2_start, win))
      return(st);

   ENUM_TIMEFRAMES tf     = cfg.ltf;
   datetime        now_t  = TimeCurrent();
   datetime        stop_t = (win.expire_t > 0) ? win.expire_t : now_t;
   if(stop_t > now_t)
      stop_t = now_t;

   datetime tt[];
   double   oo[], hh[], ll[], cc[];
   int n = LoadClosedEvaluationBars(cfg, symbol, chart_tf, tf, c2_start, stop_t, tt, oo, hh, ll, cc);
   if(n <= 0)
      return(st);

   bool want_cisd = cfg.show_cisd;
   SCisdTracker tr;
   tr.done      = !want_cisd;
   tr.brk       = -1;
   tr.ext_idx   = -1;
   tr.leg_i     = -1;
   tr.since_brk = 0;
   tr.ext_ref   = bull ? DBL_MAX : -DBL_MAX;
   tr.level     = 0.0;

   for(int i = 0; i < n; i++)
     {
      datetime t        = tt[i];
      bool     after_c2 = (t >= win.c2_close);

      if(after_c2 && win.expire_t > 0 && t >= win.expire_t)
        {
         if(st == ST_VALID)
           {
            st = ST_EXPIRED;
            state_time = win.expire_t;
           }
         break;
        }

      if(after_c2 && (st == ST_VALID || st == ST_CISD))
        {
         if(CheckInvalidated(cfg, bull, sl, hh[i], ll[i], cc[i]))
           {
            st = ST_INVALID;
            state_time = t;
            break;
           }
        }

      UpdateCISD(cfg, bull, i, after_c2, win.c3_end, c1_h, c1_l, eq, sl, tt, oo, hh, ll, cc, tr, cisd, st);

      if(after_c2 && UpdateTargets(bull, t, hh[i], ll[i], eq, c1_h, c1_l, st, state_time))
         break;
     }

   if(st == ST_VALID && win.expire_t > 0 && iTime(symbol, cfg.htf, 0) >= win.expire_t)
     {
      st = ST_EXPIRED;
      state_time = win.expire_t;
     }

   DbgLog(cfg, symbol, chart_tf, "Eval | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES) +
                                 " | ltfBars=" + IntegerToString(n) +
                                 " | state=" + StateName(st) +
                                 " | cisd=" + (cisd.found ? "found" : "none"));

   if(want_cisd && !cisd.found)
     {
      string break_time   = (tr.brk >= 0) ? TimeToString(tt[tr.brk], TIME_DATE | TIME_MINUTES) : "none";
      string extreme_time = (tr.ext_idx >= 0) ? TimeToString(tt[tr.ext_idx], TIME_DATE | TIME_MINUTES) : "none";
      DbgLog(cfg, symbol, chart_tf, "CISD not found | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES) +
                                    " | break=" + break_time +
                                    " | extreme=" + extreme_time +
                                    " | bars_since_break=" + IntegerToString(tr.since_brk));
     }

   return(st);
  }

bool ValidateC1(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                const int idx_c2, const double c1_rng)
  {
   if(c1_rng <= 0.0)
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C1 range <= 0");
      return(false);
     }
   return(true);
  }

bool ResolveCRTDirection(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                         const int idx_c2, const double c1_h, const double c1_l,
                         const double c2_o, const double c2_h, const double c2_l, const double c2_c,
                         bool &out_bull)
  {
   bool swept_low  = (c2_l < c1_l);
   bool swept_high = (c2_h > c1_h);
   if(!swept_low && !swept_high)
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C2 khong quet C1 (inside bar)");
      return(false);
     }
   if(!(c2_c > c1_l && c2_c < c1_h))
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C2 dong cua ngoai range C1 (breakout)");
      return(false);
     }

   if(swept_low && !swept_high)
     {
      out_bull = true;
      return(true);
     }
   if(swept_high && !swept_low)
     {
      out_bull = false;
      return(true);
     }

   if(!cfg.allow_double_sweep)
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C2 quet ca hai phia");
      return(false);
     }

   out_bull = (c2_c > c2_o);
   return(true);
  }

bool PassesCRTFilters(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                      const int idx_c2, const bool bull, const double c1_h, const double c1_l,
                      const double c1_rng, const double c1_eq, const double c2_h, const double c2_l,
                      const double c2_c)
  {
   if(cfg.max_sweep_depth > 0.0)
     {
      double depth = bull ? (c1_l - c2_l) / c1_rng : (c2_h - c1_h) / c1_rng;
      if(depth > cfg.max_sweep_depth)
        {
         Reject(cfg, symbol, chart_tf, idx_c2, "quet qua sau");
         return(false);
        }
     }

   if(cfg.premium_discount)
     {
      if((bull && c2_c >= c1_eq) || (!bull && c2_c <= c1_eq))
        {
         Reject(cfg, symbol, chart_tf, idx_c2, "khong dung vung premium/discount");
         return(false);
        }
     }

   return(true);
  }

bool TryMatchCRT(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                 const int idx_c2, const datetime &htf_time[], const double &htf_open[],
                 const double &htf_high[], const double &htf_low[], const double &htf_close[],
                 SCRTCandidate &out_cand)
  {
   int idx_c1 = idx_c2 + 1;

   double c1_h   = htf_high[idx_c1];
   double c1_l   = htf_low[idx_c1];
   double c1_rng = c1_h - c1_l;
   double c1_eq  = 0.5 * (c1_h + c1_l);
   if(!ValidateC1(cfg, symbol, chart_tf, idx_c2, c1_rng))
      return(false);

   double c2_h   = htf_high[idx_c2];
   double c2_l   = htf_low[idx_c2];
   double c2_o   = htf_open[idx_c2];
   double c2_c   = htf_close[idx_c2];
   double c2_rng = c2_h - c2_l;
   if(c2_rng <= 0.0)
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C2 range <= 0");
      return(false);
     }

   bool bull = false;
   if(!ResolveCRTDirection(cfg, symbol, chart_tf, idx_c2, c1_h, c1_l, c2_o, c2_h, c2_l, c2_c, bull))
      return(false);

   if(!PassesCRTFilters(cfg, symbol, chart_tf, idx_c2, bull, c1_h, c1_l, c1_rng, c1_eq, c2_h, c2_l, c2_c))
      return(false);

   out_cand.bull       = bull;
   out_cand.t_c1       = htf_time[idx_c1];
   out_cand.t_c2       = htf_time[idx_c2];
   out_cand.c1_h       = c1_h;
   out_cand.c1_l       = c1_l;
   out_cand.c1_rng     = c1_rng;
   out_cand.c1_eq      = c1_eq;
   out_cand.c2_h       = c2_h;
   out_cand.c2_l       = c2_l;
   out_cand.sl         = bull ? c2_l : c2_h;
   out_cand.state      = ST_VALID;
   out_cand.state_time = 0;
   return(true);
  }

bool EvaluateCandidate(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                       const int psec, SCRTCandidate &cand, SCisd &out_cisd, bool &out_visible)
  {
   datetime st_time = 0;
   cand.state = EvaluatePattern(cfg, symbol, chart_tf, cand.bull, cand.t_c2, psec,
                                cand.c1_h, cand.c1_l, cand.c1_eq, cand.sl,
                                out_cisd, st_time);
   cand.state_time = st_time;
   out_visible     = !(cfg.hide_finished && IsFinishedState(cand.state));
   return(true);
  }

//+------------------------------------------------------------------+
//| [L2-SIGNAL] SIGNAL LAYER (EVENT-DRIVEN PER CLOSED LTF BAR)       |
//+------------------------------------------------------------------+
string CRTSignal_GVPrefix(const SCRTConfig &cfg, const string symbol)
  {
   return(cfg.prefix + "SIG_" + symbol + "_" + EnumToString(cfg.htf) + "_" + EnumToString(cfg.ltf) + "_");
  }

void CRTSignal_SaveState(const SCRTConfig &cfg, const string symbol)
  {
   if(!cfg.persist_signal_state)
      return;

   string pfx = CRTSignal_GVPrefix(cfg, symbol);
   GlobalVariableSet(pfx + "ACTIVE_ID", (double)g_active_id);
   GlobalVariableSet(pfx + "ACTIVE_BULL", g_active.bull ? 1.0 : 0.0);
   GlobalVariableSet(pfx + "ACTIVE_T_C1", (double)g_active.t_c1);
   GlobalVariableSet(pfx + "ACTIVE_T_C2", (double)g_active.t_c2);
   GlobalVariableSet(pfx + "ACTIVE_C1_H", g_active.c1_h);
   GlobalVariableSet(pfx + "ACTIVE_C1_L", g_active.c1_l);
   GlobalVariableSet(pfx + "ACTIVE_C1_EQ", g_active.c1_eq);
   GlobalVariableSet(pfx + "ACTIVE_SL", g_active.sl);

   int n = ArraySize(g_used_ids);
   GlobalVariableSet(pfx + "USED_CNT", (double)n);
   for(int i = 0; i < n; i++)
      GlobalVariableSet(pfx + "USED_" + IntegerToString(i), (double)g_used_ids[i]);
  }

void CRTSignal_LoadState(const SCRTConfig &cfg, const string symbol)
  {
   ArrayResize(g_used_ids, 0);
   g_active_id = 0;
   ZeroMemory(g_active);

   if(!cfg.persist_signal_state)
      return;

   string pfx = CRTSignal_GVPrefix(cfg, symbol);
   if(GlobalVariableCheck(pfx + "ACTIVE_ID"))
     {
      g_active_id     = (datetime)GlobalVariableGet(pfx + "ACTIVE_ID");
      g_active.bull   = (GlobalVariableGet(pfx + "ACTIVE_BULL") > 0.5);
      g_active.t_c1   = (datetime)GlobalVariableGet(pfx + "ACTIVE_T_C1");
      g_active.t_c2   = (datetime)GlobalVariableGet(pfx + "ACTIVE_T_C2");
      g_active.c1_h   = GlobalVariableGet(pfx + "ACTIVE_C1_H");
      g_active.c1_l   = GlobalVariableGet(pfx + "ACTIVE_C1_L");
      g_active.c1_eq  = GlobalVariableGet(pfx + "ACTIVE_C1_EQ");
      g_active.sl     = GlobalVariableGet(pfx + "ACTIVE_SL");
      g_active.c1_rng = g_active.c1_h - g_active.c1_l;
     }

   if(GlobalVariableCheck(pfx + "USED_CNT"))
     {
      int cnt = (int)GlobalVariableGet(pfx + "USED_CNT");
      if(cnt > SIGNAL_MEMORY)
         cnt = SIGNAL_MEMORY;
      for(int i = 0; i < cnt; i++)
        {
         string key = pfx + "USED_" + IntegerToString(i);
         if(GlobalVariableCheck(key))
           {
            datetime id = (datetime)GlobalVariableGet(key);
            if(id > 0)
              {
               int cur = ArraySize(g_used_ids);
               ArrayResize(g_used_ids, cur + 1);
               g_used_ids[cur] = id;
              }
           }
        }
     }
  }

void CRTSignal_CleanupGlobals(const SCRTConfig &cfg, const string symbol)
  {
   string pfx = CRTSignal_GVPrefix(cfg, symbol);
   GlobalVariablesDeleteAll(pfx);
  }

string RejectName(const ENUM_SIG_REJECT r)
  {
   switch(r)
     {
      case REJ_NONE:    return "NONE";
      case REJ_BUSY:    return "BUSY";
      case REJ_USED:    return "USED";
      case REJ_NO_CISD: return "NO_CISD";
      case REJ_STALE:   return "STALE";
      case REJ_STATE:   return "STATE";
      case REJ_TP1_HIT: return "TP1_HIT";
      case REJ_RR:      return "RR";
      case REJ_FILTER:  return "FILTER";
     }
   return "";
  }

bool CRTSignal_IsUsed(const datetime id)
  {
   int n = ArraySize(g_used_ids);
   for(int i = 0; i < n; i++)
      if(g_used_ids[i] == id)
         return(true);
   return(false);
  }

void CRTSignal_MarkUsed(const SCRTConfig &cfg, const string symbol, const datetime id)
  {
   if(CRTSignal_IsUsed(id))
      return;

   int n = ArraySize(g_used_ids);
   if(n >= SIGNAL_MEMORY)
     {
      for(int i = 1; i < n; i++)
         g_used_ids[i - 1] = g_used_ids[i];
      n--;
     }
   ArrayResize(g_used_ids, n + 1);
   g_used_ids[n] = id;
   CRTSignal_SaveState(cfg, symbol);
  }

void CRTSignal_Release(const SCRTConfig &cfg, const string symbol)
  {
   if(g_active_id == 0 && g_active.t_c1 == 0)
      return;

   string pfx = CRTSignal_GVPrefix(cfg, symbol);
   if(g_active.t_c1 > 0)
     {
      string gv_tp1 = pfx + "POS_TP1_" + IntegerToString((long)g_active.t_c1);
      GlobalVariableDel(gv_tp1);
      GlobalVariableDel(gv_tp1 + "_DONE");
     }

   g_active_id = 0;
   ZeroMemory(g_active);
   CRTSignal_SaveState(cfg, symbol);
  }

bool CRTSignal_IsWithinUTCHour(const SCRTConfig &cfg, const datetime bar_time)
  {
   if(!cfg.use_utc_hour_filter)
      return(true);

   MqlDateTime dt;
   TimeToStruct(bar_time, dt);
   int h = dt.hour;

   if(cfg.utc_start_hour <= cfg.utc_end_hour)
      return(h >= cfg.utc_start_hour && h <= cfg.utc_end_hour);

   return(h >= cfg.utc_start_hour || h <= cfg.utc_end_hour);
  }

bool CRTSignal_IsBusy(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf, const int psec)
  {
   if(g_active_id == 0 || g_active.t_c2 <= 0)
      return(false);

   SCisd          c;
   datetime       st_time = 0;
   ENUM_CRT_STATE st      = EvaluatePattern(cfg, symbol, chart_tf, g_active.bull, g_active.t_c2, psec,
                                            g_active.c1_h, g_active.c1_l, g_active.c1_eq, g_active.sl,
                                            c, st_time);
   if(g_data_incomplete)
      return(true);

   SPatternWindow win;
   bool has_win  = ResolvePatternWindow(cfg, symbol, chart_tf, g_active.t_c2, win);
   bool past_exp = (has_win && win.expire_t > 0 && iTime(symbol, cfg.htf, 0) >= win.expire_t);

   if(IsFinishedState(st) || past_exp)
     {
      CRTSignal_Release(cfg, symbol);
      return(false);
     }
   return(true);
  }

bool CRTSignal_PassesFilters(const SCRTConfig &cfg, const string symbol, const SCRTSignal &sig)
  {
   if(cfg.max_spread_points > 0)
     {
      long spread = SymbolInfoInteger(symbol, SYMBOL_SPREAD);
      if(spread > (long)cfg.max_spread_points)
         return(false);
     }

   if(!CRTSignal_IsWithinUTCHour(cfg, sig.t_signal))
      return(false);

   return(true);
  }

bool CRTSignal_BuildFromEvaluated(const SCRTConfig &cfg, const string symbol,
                                  const SCRTCandidate &cand, const ENUM_CRT_STATE st, const SCisd &cisd,
                                  const datetime bar1_t, const double bar1_close,
                                  SCRTSignal &sig, ENUM_SIG_REJECT &why)
  {
   why = REJ_NONE;

   if(g_data_incomplete)
     {
      why = REJ_STATE;
      return(false);
     }

   if(!cisd.found)
     {
      why = REJ_NO_CISD;
      return(false);
     }
   if(cisd.t_trig != bar1_t)
     {
      why = REJ_STALE;
      return(false);
     }
   if(st != ST_CISD)
     {
      why = (st == ST_TP1 || st == ST_TP2) ? REJ_TP1_HIT : REJ_STATE;
      return(false);
     }

   double tp1  = cand.c1_eq;
   double tp2  = cand.bull ? cand.c1_h : cand.c1_l;
   double risk = cand.bull ? (bar1_close - cand.sl) : (cand.sl - bar1_close);
   double rew  = (cfg.tp_mode == TP_MODE_FIXED_RR)
                 ? ((cfg.fixed_rr > 0.0 ? cfg.fixed_rr : 2.0) * risk)
                 : (cand.bull ? (tp1 - bar1_close) : (bar1_close - tp1));
   if(risk <= 0.0 || rew <= 0.0)
     {
      why = REJ_TP1_HIT;
      return(false);
     }

   double rr = rew / risk;
   if(cfg.min_rr > 0.0 && rr < cfg.min_rr)
     {
      why = REJ_RR;
      return(false);
     }

   sig.valid      = true;
   sig.bull       = cand.bull;
   sig.id         = cand.t_c1;
   sig.t_signal   = bar1_t;
   sig.cisd_level = cisd.level;
   sig.entry_ref  = bar1_close;
   sig.sl         = cand.sl;
   sig.tp1        = tp1;
   sig.tp2        = tp2;
   sig.rr_ref     = rr;

   if(!CRTSignal_PassesFilters(cfg, symbol, sig))
     {
      sig.valid = false;
      why = REJ_FILTER;
      return(false);
     }
   return(true);
  }

bool CRTSignal_PollEvaluated(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                             const int psec, const int n_eval,
                             SCRTCandidate &cands[], ENUM_CRT_STATE &states[], SCisd &cisds[],
                             SCRTSignal &sig)
  {
   sig.valid = false;

   datetime bar1_t = iTime(symbol, cfg.ltf, 1);
   if(bar1_t <= 0)
      return(false);
   if(bar1_t == g_sig_last_bar)
      return(false);

   double bar1_close = iClose(symbol, cfg.ltf, 1);
   if(bar1_close <= 0.0)
      return(false);

   if(CRTSignal_IsBusy(cfg, symbol, chart_tf, psec))
     {
      if(g_data_incomplete)
         return(false);
      g_sig_last_bar = bar1_t;
      DbgLog(cfg, symbol, chart_tf, "Signal skip | " + RejectName(REJ_BUSY) +
                                    " | active=" + TimeToString(g_active_id, TIME_DATE | TIME_MINUTES));
      return(false);
     }

   bool had_incomplete = false;
   int  limit          = MathMin(n_eval, cfg.signal_scan_c2);

   for(int k = 0; k < limit; k++)
     {
      SCRTCandidate cand = cands[k];
      if(CRTSignal_IsUsed(cand.t_c1))
        {
         DbgLog(cfg, symbol, chart_tf, "Signal skip | " + RejectName(REJ_USED) +
                                       " | id=" + TimeToString(cand.t_c1, TIME_DATE | TIME_MINUTES));
         continue;
        }

      g_data_incomplete = false;
      ENUM_SIG_REJECT why = REJ_NONE;
      if(!CRTSignal_BuildFromEvaluated(cfg, symbol, cand, states[k], cisds[k], bar1_t, bar1_close, sig, why))
        {
         if(g_data_incomplete)
            had_incomplete = true;
         if(why != REJ_NO_CISD && why != REJ_STALE)
            DbgLog(cfg, symbol, chart_tf, "Signal reject | " + RejectName(why) +
                                          " | id=" + TimeToString(cand.t_c1, TIME_DATE | TIME_MINUTES));
         continue;
        }

      CRTSignal_MarkUsed(cfg, symbol, cand.t_c1);
      g_active    = cand;
      g_active_id = cand.t_c1;
      CRTSignal_SaveState(cfg, symbol);
      g_sig_last_bar = bar1_t;
      return(true);
     }

   if(!had_incomplete)
      g_sig_last_bar = bar1_t;

   sig.valid = false;
   return(false);
  }

void CRTSignal_Log(const string symbol, const SCRTSignal &sig)
  {
   Print("[CRT_SIGNAL | ", symbol, "] ", (sig.bull ? "BUY" : "SELL"),
         " | id=", TimeToString(sig.id, TIME_DATE | TIME_MINUTES),
         " | bar=", TimeToString(sig.t_signal, TIME_DATE | TIME_MINUTES),
         " | cisd=", DoubleToString(sig.cisd_level, _Digits),
         " | entryRef=", DoubleToString(sig.entry_ref, _Digits),
         " | SL=", DoubleToString(sig.sl, _Digits),
         " | TP1=", DoubleToString(sig.tp1, _Digits),
         " | TP2=", DoubleToString(sig.tp2, _Digits),
         " | R:R=", DoubleToString(sig.rr_ref, 2));
  }

//+------------------------------------------------------------------+
//| [L3-EXEC] EXECUTION & POSITION SYNC LAYER                        |
//+------------------------------------------------------------------+
string CRTExec_BuildComment(const datetime id)
  {
   return("CRT_" + IntegerToString((long)id));
  }

datetime CRTExec_ParseIdFromComment(const string comment)
  {
   if(StringFind(comment, "CRT_") != 0)
      return(0);
   string raw = StringSubstr(comment, 4);
   return((datetime)StringToInteger(raw));
  }

bool CRTExec_HasOpenPosition(const SCRTConfig &cfg, const string symbol, ulong &out_ticket, datetime &out_id)
  {
   out_ticket = 0;
   out_id     = 0;

   int total = PositionsTotal();
   for(int i = total - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != cfg.magic_number)
         continue;

      out_ticket = ticket;
      out_id     = CRTExec_ParseIdFromComment(PositionGetString(POSITION_COMMENT));
      return(true);
     }
   return(false);
  }

void CRTExec_Sync(const SCRTConfig &cfg, const string symbol)
  {
   if(!cfg.enable_trading)
      return;

   ulong    ticket  = 0;
   datetime pos_id  = 0;
   bool     has_pos = CRTExec_HasOpenPosition(cfg, symbol, ticket, pos_id);

   if(has_pos)
     {
      if(pos_id > 0 && g_active_id != pos_id)
        {
         g_active_id = pos_id;
         CRTSignal_MarkUsed(cfg, symbol, pos_id);
        }
      return;
     }

   if(g_active_id != 0)
      CRTSignal_Release(cfg, symbol);
  }

double CRTExec_NormalizeVolume(const string symbol, double vol)
  {
   double min_vol  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double max_vol  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double step_vol = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);

   if(step_vol > 0.0)
      vol = MathFloor(vol / step_vol) * step_vol;
   if(vol < min_vol || step_vol <= 0.0)
      return(0.0);
   if(vol > max_vol)
      vol = max_vol;

   int digits = (int)MathRound(-MathLog10(step_vol));
   if(digits < 0)
      digits = 2;
   return(NormalizeDouble(vol, digits));
  }

double CRTExec_CalcLots(const SCRTConfig &cfg, const string symbol, const double entry_price, const double sl_price)
  {
   if(cfg.fixed_lot > 0.0)
      return(CRTExec_NormalizeVolume(symbol, cfg.fixed_lot));

   double sl_dist = MathAbs(entry_price - sl_price);
   if(sl_dist <= 0.0 || cfg.risk_percent <= 0.0)
      return(0.0);

   double tick_size  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   double tick_value = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tick_value <= 0.0)
      tick_value = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tick_size <= 0.0 || tick_value <= 0.0)
      return(0.0);

   double balance    = AccountInfoDouble(ACCOUNT_BALANCE);
   double risk_money = balance * (cfg.risk_percent / 100.0);
   double ticks      = sl_dist / tick_size;
   double raw_lots   = risk_money / (ticks * tick_value);

   return(CRTExec_NormalizeVolume(symbol, raw_lots));
  }

bool CRTExec_ExecuteSignal(const SCRTConfig &cfg, const string symbol, const SCRTSignal &sig)
  {
   if(!cfg.enable_trading || !sig.valid)
      return(false);

   ulong    existing_ticket = 0;
   datetime existing_id     = 0;
   if(CRTExec_HasOpenPosition(cfg, symbol, existing_ticket, existing_id))
      return(false);

   int    digits    = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double stops_lvl = (double)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL) * point;
   double ask       = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid       = SymbolInfoDouble(symbol, SYMBOL_BID);
   double entry     = sig.bull ? ask : bid;

   if(entry <= 0.0)
      return(false);

   double sl        = NormalizeDouble(sig.sl, digits);
   double risk_live = sig.bull ? (entry - sl) : (sl - entry);
   if(risk_live <= stops_lvl)
     {
      Print("[CRT_EXEC | ", symbol, "] Skip order: invalid SL distance at live price");
      return(false);
     }

   double tp = 0.0;
   if(cfg.tp_mode == TP_MODE_FIXED_RR)
     {
      double rr_mult = (cfg.fixed_rr > 0.0) ? cfg.fixed_rr : 2.0;
      double raw_tp  = sig.bull ? (entry + rr_mult * risk_live) : (entry - rr_mult * risk_live);
      tp             = NormalizeDouble(raw_tp, digits);
     }
   else if(cfg.tp_mode == TP_MODE_TP1_ONLY)
     {
      tp = NormalizeDouble(sig.tp1, digits);
     }
   else // TP_MODE_TP2_ONLY hoặc TP_MODE_PARTIAL_TP1
     {
      tp = NormalizeDouble(sig.tp2, digits);
     }

   double rew_final = sig.bull ? (tp - entry) : (entry - tp);
   if(rew_final <= stops_lvl)
     {
      Print("[CRT_EXEC | ", symbol, "] Skip order: invalid TP distance at live price");
      return(false);
     }

   double lots = CRTExec_CalcLots(cfg, symbol, entry, sl);
   if(lots <= 0.0)
     {
      Print("[CRT_EXEC | ", symbol, "] Skip order: calculated lot <= 0");
      return(false);
     }

   g_trade.SetExpertMagicNumber(cfg.magic_number);
   g_trade.SetDeviationInPoints(cfg.slippage_points);
   string comment = CRTExec_BuildComment(sig.id);

   bool ok = sig.bull ? g_trade.Buy(lots, symbol, ask, sl, tp, comment)
                      : g_trade.Sell(lots, symbol, bid, sl, tp, comment);

   if(!ok)
     {
      Print("[CRT_EXEC | ", symbol, "] OrderSend failed | retcode=", g_trade.ResultRetcode(),
            " | desc=", g_trade.ResultRetcodeDescription());
      return(false);
     }

   if(cfg.tp_mode == TP_MODE_PARTIAL_TP1)
     {
      string gv_tp1 = CRTSignal_GVPrefix(cfg, symbol) + "POS_TP1_" + IntegerToString((long)sig.id);
      GlobalVariableSet(gv_tp1, NormalizeDouble(sig.tp1, digits));
      GlobalVariableSet(gv_tp1 + "_DONE", 0.0);
     }

   Print("[CRT_EXEC | ", symbol, "] Order opened | mode=", EnumToString(cfg.tp_mode),
         " | ", (sig.bull ? "BUY " : "SELL "), DoubleToString(lots, 2),
         " | entry=", DoubleToString(entry, digits),
         " | SL=", DoubleToString(sl, digits),
         " | TP=", DoubleToString(tp, digits));
   return(true);
  }

void CRTExec_ManageOpenPosition(const SCRTConfig &cfg, const string symbol)
  {
   if(!cfg.enable_trading || cfg.tp_mode != TP_MODE_PARTIAL_TP1)
      return;

   ulong    ticket = 0;
   datetime pos_id = 0;
   if(!CRTExec_HasOpenPosition(cfg, symbol, ticket, pos_id) || pos_id == 0)
      return;

   string gv_tp1      = CRTSignal_GVPrefix(cfg, symbol) + "POS_TP1_" + IntegerToString((long)pos_id);
   string gv_tp1_done = gv_tp1 + "_DONE";
   if(!GlobalVariableCheck(gv_tp1) || GlobalVariableGet(gv_tp1_done) > 0.5)
      return;

   if(!PositionSelectByTicket(ticket))
      return;

   long   pos_type = PositionGetInteger(POSITION_TYPE);
   double open_pr  = PositionGetDouble(POSITION_PRICE_OPEN);
   double cur_sl   = PositionGetDouble(POSITION_SL);
   double cur_tp   = PositionGetDouble(POSITION_TP);
   double cur_vol  = PositionGetDouble(POSITION_VOLUME);
   double tp1      = GlobalVariableGet(gv_tp1);

   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);

   bool hit_tp1 = (pos_type == POSITION_TYPE_BUY)  ? (bid >= tp1)
                : (pos_type == POSITION_TYPE_SELL) ? (ask <= tp1)
                : false;
   if(!hit_tp1)
      return;

   g_trade.SetExpertMagicNumber(cfg.magic_number);
   g_trade.SetDeviationInPoints(cfg.slippage_points);

   if(cfg.partial_close_pct > 0.0 && cfg.partial_close_pct < 100.0)
     {
      double close_vol = CRTExec_NormalizeVolume(symbol, cur_vol * (cfg.partial_close_pct / 100.0));
      double min_vol   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      if(close_vol >= min_vol && (cur_vol - close_vol) >= min_vol)
         g_trade.PositionClosePartial(ticket, close_vol);
     }

   if(cfg.move_sl_be_tp1 && PositionSelectByTicket(ticket))
     {
      int    digits  = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      double be_sl   = NormalizeDouble(open_pr, digits);
      bool   need_be = (pos_type == POSITION_TYPE_BUY)  ? (cur_sl < be_sl)
                     : (pos_type == POSITION_TYPE_SELL) ? (cur_sl > be_sl || cur_sl == 0.0)
                     : false;
      if(need_be)
         g_trade.PositionModify(ticket, be_sl, cur_tp);
     }

   GlobalVariableSet(gv_tp1_done, 1.0);
  }

//+------------------------------------------------------------------+
//| [L4-VISUAL-LIFECYCLE] VISUAL DRAWING & EA LIFECYCLE              |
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

void DrawTextLabel(const SCRTConfig &cfg, const string name, const datetime t, const double price,
                   const string text, const color clr, const ENUM_ANCHOR_POINT anchor)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   if(!cfg.show_labels)
      return;
   if(ObjectCreate(0, name, OBJ_TEXT, 0, t, price))
     {
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, cfg.font_name);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, cfg.font_size);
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

void DrawRRLevels(const SCRTConfig &cfg, const string uid, const bool bull,
                  const datetime t_start, const datetime t_end,
                  const double entry, const double sl, const color clr)
  {
   if(cfg.rr_mode != RR_LINES_AND_TEXT || t_end <= t_start)
      return;

   double risk = bull ? (entry - sl) : (sl - entry);
   if(risk <= 0.0)
      return;

   string parts[];
   int cnt = StringSplit(cfg.rr_steps, ',', parts);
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
      string base   = cfg.prefix + "RR_" + IntegerToString(i) + "_" + uid;

      DrawSegment(base + "_L", t_start, t_end, target, clr, STYLE_DOT, 1);
      DrawTextLabel(cfg, base + "_T", t_end, target, tag, clr, ANCHOR_LEFT);
     }
  }

SPatternPalette BuildPatternPalette(const SCRTConfig &cfg, const SCRTCandidate &cand)
  {
   bool dead = (cand.state == ST_INVALID || cand.state == ST_EXPIRED);
   SPatternPalette pal;
   pal.main_clr = dead ? cfg.dim_color : (cand.bull ? cfg.bull_color : cfg.bear_color);
   pal.eq_clr   = dead ? cfg.dim_color : cfg.eq_color;
   pal.sl_clr   = dead ? cfg.dim_color : cfg.sl_color;
   pal.rr_clr   = dead ? cfg.dim_color : cfg.rr_color;
   return(pal);
  }

void DrawCRTLevelsAndLabels(const SCRTConfig &cfg, const SCRTCandidate &cand,
                            const datetime t_end, const SPatternPalette &pal)
  {
   string uid = IntegerToString((long)cand.t_c1);

   DrawSegment(cfg.prefix + "H_"  + uid, cand.t_c1, t_end, cand.c1_h,  pal.main_clr, STYLE_DASH,    cfg.line_width);
   DrawSegment(cfg.prefix + "L_"  + uid, cand.t_c1, t_end, cand.c1_l,  pal.main_clr, STYLE_DASH,    cfg.line_width);
   DrawSegment(cfg.prefix + "EQ_" + uid, cand.t_c1, t_end, cand.c1_eq, pal.eq_clr,   STYLE_DOT,     cfg.line_width);
   DrawSegment(cfg.prefix + "SL_" + uid, cand.t_c2, t_end, cand.sl,    pal.sl_clr,   STYLE_DASHDOT, 1);

   DrawTextLabel(cfg, cfg.prefix + "LBL_H_"  + uid, t_end, cand.c1_h,  cand.bull ? " C1-H (TP2)" : " C1-H", pal.main_clr, ANCHOR_LEFT);
   DrawTextLabel(cfg, cfg.prefix + "LBL_L_"  + uid, t_end, cand.c1_l,  cand.bull ? " C1-L" : " C1-L (TP2)", pal.main_clr, ANCHOR_LEFT);
   DrawTextLabel(cfg, cfg.prefix + "LBL_EQ_" + uid, t_end, cand.c1_eq, " 50% EQ (TP1)",                 pal.eq_clr,   ANCHOR_LEFT);
   DrawTextLabel(cfg, cfg.prefix + "LBL_SL_" + uid, t_end, cand.sl,    " SL",                           pal.sl_clr,   ANCHOR_LEFT);
  }

void DrawCRTSignal(const SCRTConfig &cfg, const SCRTCandidate &cand, const SPatternPalette &pal)
  {
   string uid = IntegerToString((long)cand.t_c1);
   string sig = (cand.bull ? "CRT+ | " : "CRT- | ") + StateName(cand.state);

   if(cand.bull)
     {
      DrawSignalArrow(cfg.prefix + "ARR_" + uid, cand.t_c2, cand.c2_l - 0.15 * cand.c1_rng, pal.main_clr, true);
      DrawTextLabel(cfg, cfg.prefix + "LBL_SIG_" + uid, cand.t_c2, cand.c2_l - 0.32 * cand.c1_rng, sig, pal.main_clr, ANCHOR_UPPER);
     }
   else
     {
      DrawSignalArrow(cfg.prefix + "ARR_" + uid, cand.t_c2, cand.c2_h + 0.15 * cand.c1_rng, pal.main_clr, false);
      DrawTextLabel(cfg, cfg.prefix + "LBL_SIG_" + uid, cand.t_c2, cand.c2_h + 0.32 * cand.c1_rng, sig, pal.main_clr, ANCHOR_LOWER);
     }
  }

void DrawCISDOverlay(const SCRTConfig &cfg, const SCRTCandidate &cand,
                     const datetime t_end, const SCisd &cisd, const SPatternPalette &pal)
  {
   if(!cisd.found)
      return;

   string uid = IntegerToString((long)cand.t_c1);
   DrawSegment(cfg.prefix + "CISD_L_" + uid, cisd.t_leg, cisd.t_trig, cisd.level, pal.main_clr, STYLE_DASHDOT, 1);
   string txt = cand.bull ? " CISD+ Entry" : " CISD- Entry";
   if(cfg.show_rr && cisd.rr1 > 0.0)
      txt += StringFormat(" | R:R %.1f", cisd.rr1);
   DrawTextLabel(cfg, cfg.prefix + "CISD_T_" + uid, cisd.t_trig, cisd.level, txt, pal.main_clr, ANCHOR_LEFT);
   DrawRRLevels(cfg, uid, cand.bull, cisd.t_trig, t_end, cisd.level, cand.sl, pal.rr_clr);
  }

void DrawPattern(const SCRTConfig &cfg, const SCRTCandidate &cand, const int psec, const SCisd &cisd)
  {
   datetime        t_end = cand.t_c2 + (datetime)(2 * psec);
   SPatternPalette pal   = BuildPatternPalette(cfg, cand);

   DrawCRTLevelsAndLabels(cfg, cand, t_end, pal);
   DrawCRTSignal(cfg, cand, pal);
   DrawCISDOverlay(cfg, cand, t_end, cisd, pal);
  }

int OnInit()
  {
   const string          symbol   = _Symbol;
   const ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)_Period;
   SCRTConfig cfg = BuildConfigFromInputs();

   int htf_sec = PeriodSeconds(cfg.htf);
   int ltf_sec = PeriodSeconds(cfg.ltf);
   if(htf_sec <= 0 || ltf_sec <= 0 || ltf_sec >= htf_sec)
     {
      Print("Cau hinh khung thoi gian khong hop le: LTF phai nho hon HTF | HTF=", EnumToString(cfg.htf),
            " | LTF=", EnumToString(cfg.ltf));
      return(INIT_PARAMETERS_INCORRECT);
     }

   if(cfg.wait_c3_closed)
      Print("Canh bao: InpWaitC3Closed=true khong phu hop voi lop tin hieu (CISD dien ra trong C3).");

   int ltf_per_htf = htf_sec / ltf_sec;
   int max_win_ltf = ltf_per_htf * (cfg.expire_bars > 0 ? cfg.expire_bars : 1);
   if(cfg.cisd_lookback > max_win_ltf)
      Print("Canh bao: InpCISDLookback (", cfg.cisd_lookback, ") lon hon cua so mo hinh (", max_win_ltf, ")");

   CRTSignal_LoadState(cfg, symbol);

   g_last_htf_bar_time = 0;
   g_last_ltf_bar_time = 0;
   g_need_redraw       = true;

   DbgLog(cfg, symbol, chart_tf, "EA Init | HTF=" + EnumToString(cfg.htf) +
                                 " | LTF=" + EnumToString(cfg.ltf) +
                                 " | tp_mode=" + EnumToString(cfg.tp_mode) +
                                 " | fixed_rr=" + DoubleToString(cfg.fixed_rr, 2) +
                                 " | trading=" + (cfg.enable_trading ? "true" : "false") +
                                 " | draw=" + (cfg.enable_draw ? "true" : "false"));
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   const string          symbol   = _Symbol;
   const ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)_Period;
   SCRTConfig cfg = BuildConfigFromInputs();

   DbgLog(cfg, symbol, chart_tf, "EA Deinit | reason=" + IntegerToString(reason));
   ObjectsDeleteAll(0, cfg.prefix);
   if(reason == REASON_REMOVE)
      CRTSignal_CleanupGlobals(cfg, symbol);
   ChartRedraw(0);
  }

void OnTick()
  {
   const string          symbol   = _Symbol;
   const ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)_Period;
   SCRTConfig cfg = BuildConfigFromInputs();

   // 1. Dong bo trang thai vi the mo & quan ly TP1/BE tren moi tick
   CRTExec_Sync(cfg, symbol);
   CRTExec_ManageOpenPosition(cfg, symbol);

   // 2. Kiem tra nen HTF/LTF hien tai
   datetime cur_htf_t = iTime(symbol, cfg.htf, 0);
   if(cur_htf_t <= 0)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | no current HTF bar | tf=" + EnumToString(cfg.htf));
      return;
     }
   datetime cur_ltf_t = iTime(symbol, cfg.ltf, 0);
   if(cur_ltf_t <= 0 || iBars(symbol, cfg.ltf) < 10)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | LTF data not ready | tf=" + EnumToString(cfg.ltf));
      return;
     }

   bool new_bar = (cur_htf_t != g_last_htf_bar_time) || (cur_ltf_t != g_last_ltf_bar_time);
   if(!new_bar && !g_need_redraw)
      return;

   int bars_htf = iBars(symbol, cfg.htf);
   if(bars_htf < 8)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | insufficient HTF bars | bars=" + IntegerToString(bars_htf));
      return;
     }

   int count = MathMin(cfg.lookback_bars, bars_htf - 3);
   if(count < 4)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | lookback count too small | count=" + IntegerToString(count));
      return;
     }

   datetime htf_time[];
   double   htf_open[], htf_high[], htf_low[], htf_close[];
   ArraySetAsSeries(htf_time, true);
   ArraySetAsSeries(htf_open, true);
   ArraySetAsSeries(htf_high, true);
   ArraySetAsSeries(htf_low, true);
   ArraySetAsSeries(htf_close, true);

   int cp_t = CopyTime(symbol, cfg.htf, 0, count + 1, htf_time);
   int cp_o = CopyOpen(symbol, cfg.htf, 0, count + 1, htf_open);
   int cp_h = CopyHigh(symbol, cfg.htf, 0, count + 1, htf_high);
   int cp_l = CopyLow(symbol, cfg.htf, 0, count + 1, htf_low);
   int cp_c = CopyClose(symbol, cfg.htf, 0, count + 1, htf_close);
   int avail = MathMin(MathMin(cp_t, cp_o), MathMin(MathMin(cp_h, cp_l), cp_c));
   if(avail < 4)
     {
      DbgLog(cfg, symbol, chart_tf, "Copy chua du du lieu | avail=" + IntegerToString(avail));
      return;
     }

   g_last_htf_bar_time = cur_htf_t;
   g_last_ltf_bar_time = cur_ltf_t;
   g_data_incomplete   = false;

   int psec = PeriodSeconds(cfg.htf);
   if(psec <= 0)
      psec = 14400;

   int first_c2 = cfg.wait_c3_closed ? 2 : 1;
   int max_c1   = avail - 1;
   int max_scan = MathMax(cfg.max_patterns, cfg.signal_scan_c2);

   SCRTCandidate  eval_cands[];
   ENUM_CRT_STATE eval_states[];
   SCisd          eval_cisds[];
   bool           eval_visible[];

   ArrayResize(eval_cands, max_scan);
   ArrayResize(eval_states, max_scan);
   ArrayResize(eval_cisds, max_scan);
   ArrayResize(eval_visible, max_scan);

   int n_eval          = 0;
   int accepted        = 0;
   int hidden_finished = 0;
   int drawn           = 0;

   if(cfg.enable_draw)
      ObjectsDeleteAll(0, cfg.prefix);

   for(int idx_c2 = first_c2; idx_c2 < max_c1 && n_eval < max_scan; idx_c2++)
     {
      SCRTCandidate cand;
      if(!TryMatchCRT(cfg, symbol, chart_tf, idx_c2, htf_time, htf_open, htf_high, htf_low, htf_close, cand))
         continue;

      accepted++;
      SCisd cisd;
      bool  vis = false;
      EvaluateCandidate(cfg, symbol, chart_tf, psec, cand, cisd, vis);

      eval_cands[n_eval]   = cand;
      eval_states[n_eval]  = cand.state;
      eval_cisds[n_eval]   = cisd;
      eval_visible[n_eval] = vis;
      n_eval++;

      if(vis)
        {
         if(cfg.enable_draw && drawn < cfg.max_patterns)
            DrawPattern(cfg, cand, psec, cisd);
         drawn++;
        }
      else
         hidden_finished++;
     }

   // 3. Poll tin hieu moi nhat tu ket qua da danh gia & thuc thi qua Layer 3
   SCRTSignal sig;
   if(CRTSignal_PollEvaluated(cfg, symbol, chart_tf, psec, n_eval, eval_cands, eval_states, eval_cisds, sig))
     {
      if(cfg.log_signals)
         CRTSignal_Log(symbol, sig);
      CRTExec_ExecuteSignal(cfg, symbol, sig);
     }

   DbgLog(cfg, symbol, chart_tf, "Done | bars_htf=" + IntegerToString(bars_htf) +
                                 " | avail=" + IntegerToString(avail) +
                                 " | accepted=" + IntegerToString(accepted) +
                                 " | hidden_finished=" + IntegerToString(hidden_finished) +
                                 " | drawn=" + IntegerToString(drawn));

   if(g_data_incomplete)
     {
      DbgLog(cfg, symbol, chart_tf, "Data incomplete | retry on next tick");
      g_last_htf_bar_time = 0;
      g_last_ltf_bar_time = 0;
      g_need_redraw       = true;
     }
   else
     {
      g_need_redraw = false;
      if(cfg.enable_draw)
         ChartRedraw(0);
     }
  }
//+------------------------------------------------------------------+