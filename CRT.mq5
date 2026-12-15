//+------------------------------------------------------------------+
//|                                        CRT.mq5  |
//|   CRT chuan (C1->C2->C3) + vong doi + CISD + che do hien thi R:R |
//+------------------------------------------------------------------+
#property copyright "CRT Blueprint v2"
#property version   "2.73"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- Enums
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

//--- Inputs: HTF
input group "=== HTF Timeframe & Scan Range ==="
input ENUM_TIMEFRAMES InpHTF            = PERIOD_H4;     // HTF used to detect CRT patterns
input int             InpLookbackBars   = 200;           // Maximum number of historical HTF bars to scan
input int             InpMaxPatterns    = 8;             // Maximum patterns to display (newest first)

//--- Inputs: Core
input group "=== CRT Core ==="
input bool            InpAllowDoubleSweep = false;       // Allow C2 to sweep both sides (double sweep)
input double          InpMaxSweepDepth  = 0.0;           // Maximum sweep depth in C1 ranges; 0 disables (suggested: 0.4)
input bool            InpPremiumDiscount = false;        // Require C2 close in discount (long) / premium (short)
input bool            InpWaitC3Closed   = false;         // Wait for C3 to close before evaluation (one HTF bar later)

input group "=== C1 ATR Filter (Non-standard) ==="
input bool            InpUseATRFilter   = true;          // Filter C1 range using ATR
input int             InpATRPeriod      = 14;            // ATR period on the HTF
input double          InpMinATRMult     = 0.60;          // Minimum C1 range (ATR multiple)
input double          InpMaxATRMult     = 2.20;          // Maximum C1 range (ATR multiple)

//--- Inputs: Lifecycle
input group "=== Pattern Lifecycle ==="
input ENUM_INVALID_MODE InpInvalidMode  = INV_BY_CLOSE;  // Invalidation rule
input int             InpExpireBars     = 4;             // Expire after N actual HTF bars from C2 close
input bool            InpHideFinished   = true;          // Hide finished patterns (INVALID, EXPIRED, TP2)

//--- Inputs: LTF
input group "=== LTF Confirmation (CISD) & R:R Display ==="
input ENUM_TIMEFRAMES       InpLTF          = PERIOD_M15;       // LTF used to detect CISD / signals (must be below HTF)
input bool                  InpShowCISD     = true;             // Show CISD (detected on LTF); confirmed only after C2 closes
input int                   InpCISDLookback = 48;               // Maximum LTF bars to search after the break
input double                InpMinRR        = 0.0;              // Minimum R:R to TP1; 0 disables the filter
input bool                  InpShowRR       = true;             // Show R:R to TP1 in the CISD label
input ENUM_RR_DISPLAY_MODE InpRRMode      = RR_LINES_AND_TEXT;// R:R display mode
input string                InpRRSteps      = "1,2,3";          // R levels to draw when line-and-label mode is selected
input color                 InpRRColor      = clrMediumSlateBlue;// Color for R:R lines and labels

//--- Inputs: Signal layer
input group "=== Signal Layer (for EA) ==="
input int             InpSignalScanC2   = 3;             // Number of most recent C2 patterns scanned for fresh signals
input bool            InpLogSignals     = true;          // Print fresh signals to the Experts tab

//--- Inputs: Labels / debug
input group "=== Labels & Debug ==="
input bool            InpShowLabels     = true;          // Show text labels
input bool            InpEnableDebugLog = false;         // Log diagnostics to the Experts tab
input string          InpPrefix         = "CRT_CISD_";   // Prefix for chart objects

//--- Inputs: Visual
input group "=== Colors & Fonts ==="
input color           InpBullColor      = clrDodgerBlue; // CRT+ / CISD+ color
input color           InpBearColor      = clrTomato;     // CRT- / CISD- color
input color           InpEQColor        = clrSilver;     // 50% EQ line color
input color           InpSLColor        = clrOrange;     // Stop-loss line color (C2 extreme)
input color           InpDimColor       = clrDimGray;    // Color for INVALID / EXPIRED patterns
input int             InpLineWidth      = 1;             // C1 and EQ line width
input int             InpFontSize       = 8;             // Label font size
input string          InpFontName       = "Consolas";    // Label font

//--- Config & Data Types
struct SCRTConfig
  {
   ENUM_TIMEFRAMES        htf;
   int                    lookback_bars;
   int                    max_patterns;

   bool                   allow_double_sweep;
   double                 max_sweep_depth;
   bool                   premium_discount;
   bool                   wait_c3_closed;

   bool                   use_atr_filter;
   int                    atr_period;
   double                 min_atr_mult;
   double                 max_atr_mult;

   ENUM_INVALID_MODE      invalid_mode;
   int                    expire_bars;
   bool                   hide_finished;

   ENUM_TIMEFRAMES        ltf;
   bool                   show_cisd;
   int                    cisd_lookback;
   double                 min_rr;
   bool                   show_rr;
   ENUM_RR_DISPLAY_MODE   rr_mode;
   string                 rr_steps;
   color                  rr_color;

   int                    signal_scan_c2;
   bool                   log_signals;

   bool                   show_labels;
   bool                   enable_debug_log;
   string                 prefix;
   color                  bull_color;
   color                  bear_color;
   color                  eq_color;
   color                  sl_color;
   color                  dim_color;
   int                    line_width;
   int                    font_size;
   string                 font_name;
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
   double   cisd_level;  // CISD level (reference only, not the entry price)
   double   entry_ref;   // close of the confirming LTF bar (reference entry)
   double   sl;          // C2 extreme
   double   tp1;         // 50% EQ of C1
   double   tp2;         // opposite extreme of C1
   double   rr_ref;      // R:R to TP1 measured from entry_ref
  };

//--- Global state
int      g_atr_handle        = INVALID_HANDLE;
datetime g_last_htf_bar_time = 0;
datetime g_last_ltf_bar_time = 0;

//--- Signal layer state
#define SIGNAL_MEMORY 64
datetime      g_used_ids[];             // pattern ids that already produced a signal
datetime      g_sig_last_bar = 0;       // last closed LTF bar already polled
datetime      g_active_id    = 0;       // pattern currently held as "active" (0 = none)
SCRTCandidate g_active;

//+------------------------------------------------------------------+
//| NHOM HAM THUAN LOGIC (KHONG VE CHART, TRUYEN RO SYMBOL)          |
//+------------------------------------------------------------------+
SCRTConfig BuildConfigFromInputs()
  {
   SCRTConfig cfg;
   cfg.htf                = InpHTF;
   cfg.lookback_bars      = InpLookbackBars;
   cfg.max_patterns       = InpMaxPatterns;

   cfg.allow_double_sweep = InpAllowDoubleSweep;
   cfg.max_sweep_depth    = InpMaxSweepDepth;
   cfg.premium_discount   = InpPremiumDiscount;
   cfg.wait_c3_closed     = InpWaitC3Closed;

   cfg.use_atr_filter     = InpUseATRFilter;
   cfg.atr_period         = InpATRPeriod;
   cfg.min_atr_mult       = InpMinATRMult;
   cfg.max_atr_mult       = InpMaxATRMult;

   cfg.invalid_mode       = InpInvalidMode;
   cfg.expire_bars        = InpExpireBars;
   cfg.hide_finished      = InpHideFinished;

   cfg.ltf                = InpLTF;
   cfg.show_cisd          = InpShowCISD;
   cfg.cisd_lookback      = InpCISDLookback;
   cfg.min_rr             = InpMinRR;
   cfg.show_rr            = InpShowRR;
   cfg.rr_mode            = InpRRMode;
   cfg.rr_steps           = InpRRSteps;
   cfg.rr_color           = InpRRColor;

   cfg.signal_scan_c2     = InpSignalScanC2;
   cfg.log_signals        = InpLogSignals;

   cfg.show_labels        = InpShowLabels;
   cfg.enable_debug_log   = InpEnableDebugLog;
   cfg.prefix             = InpPrefix;
   cfg.bull_color         = InpBullColor;
   cfg.bear_color         = InpBearColor;
   cfg.eq_color           = InpEQColor;
   cfg.sl_color           = InpSLColor;
   cfg.dim_color          = InpDimColor;
   cfg.line_width         = InpLineWidth;
   cfg.font_size          = InpFontSize;
   cfg.font_name          = InpFontName;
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

bool ResolvePatternWindow(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                          const datetime c2_start, SPatternWindow &win)
  {
   win.c2_close = 0;
   win.c3_end   = 0;
   win.expire_t = 0;

   int c2_shift = iBarShift(symbol, cfg.htf, c2_start, true);
   if(c2_shift < 1)
     {
      DbgLog(cfg, symbol, chart_tf, "Khong tim thay C2 HTF | time=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES));
      return(false);
     }

   win.c2_close = iTime(symbol, cfg.htf, c2_shift - 1);
   if(win.c2_close <= 0)
     {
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
      DbgLog(cfg, symbol, chart_tf, "Evaluate skip | incomplete OHLC | C2=" + TimeToString(c2_start, TIME_DATE | TIME_MINUTES) +
                                    " | need=" + IntegerToString(n) +
                                    " | copied=" + IntegerToString(cp_o) + "," + IntegerToString(cp_h) + "," +
                                    IntegerToString(cp_l) + "," + IntegerToString(cp_c));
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

// CISD chi duoc xac nhan sau khi C2 dong (after_c2 == true)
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

   ENUM_TIMEFRAMES  tf       = cfg.ltf;

   datetime now_t  = TimeCurrent();
   datetime stop_t = (win.expire_t > 0) ? win.expire_t : now_t;
   if(stop_t > now_t)
      stop_t = now_t;

   datetime tt[];
   double   oo[], hh[], ll[], cc[];
   int n = LoadClosedEvaluationBars(cfg, symbol, chart_tf, tf, c2_start, stop_t, tt, oo, hh, ll, cc);
   if(n <= 0)
      return(st);

   bool want_cisd = cfg.show_cisd;
   SCisdTracker tr;
   tr.done              = !want_cisd;
   tr.brk               = -1;
   tr.ext_idx           = -1;
   tr.leg_i             = -1;
   tr.since_brk         = 0;
   tr.ext_ref           = bull ? DBL_MAX : -DBL_MAX;
   tr.level             = 0.0;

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

//--- Nhan dien & khop mau CRT (tach don trach nhiem)
bool ValidateC1AndATR(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                      const int idx_c2, const double c1_rng, const double atr)
  {
   if(c1_rng <= 0.0)
     {
      Reject(cfg, symbol, chart_tf, idx_c2, "C1 range <= 0");
      return(false);
     }

   if(cfg.use_atr_filter)
     {
      if(atr <= 0.0 || !MathIsValidNumber(atr))
        {
         Reject(cfg, symbol, chart_tf, idx_c2, "ATR khong hop le");
         return(false);
        }
      if(c1_rng < cfg.min_atr_mult * atr || c1_rng > cfg.max_atr_mult * atr)
        {
         Reject(cfg, symbol, chart_tf, idx_c2, "C1 ngoai bien ATR");
         return(false);
        }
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
                 const double &atr_buf[], SCRTCandidate &out_cand)
  {
   int idx_c1 = idx_c2 + 1;

   double c1_h   = htf_high[idx_c1];
   double c1_l   = htf_low[idx_c1];
   double c1_rng = c1_h - c1_l;
   double c1_eq  = 0.5 * (c1_h + c1_l);
   double atr    = cfg.use_atr_filter ? atr_buf[idx_c1] : 0.0;
   if(!ValidateC1AndATR(cfg, symbol, chart_tf, idx_c2, c1_rng, atr))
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
                       const int psec, SCRTCandidate &cand, SCisd &out_cisd)
  {
   datetime st_time = 0;
   cand.state = EvaluatePattern(cfg, symbol, chart_tf, cand.bull, cand.t_c2, psec,
                                cand.c1_h, cand.c1_l, cand.c1_eq, cand.sl,
                                out_cisd, st_time);
   cand.state_time = st_time;
   return(!(cfg.hide_finished && IsFinishedState(cand.state)));
  }

//+------------------------------------------------------------------+
//| NHOM HAM VE BIEU DO (TACH DON TRACH NHIEM)                       |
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

//+------------------------------------------------------------------+
//| LOP TIN HIEU (SIGNAL LAYER) - KHONG VE, KHONG DAT LENH           |
//| Moi nen LTF dong -> toi da 1 tin hieu moi (su kien, khong phai   |
//| trang thai). Moi mo hinh (t_c1) chi phat 1 lan. Mot mo hinh hoat |
//| dong tai mot thoi diem cho den khi no ket thuc hoac duoc Release |
//+------------------------------------------------------------------+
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

void CRTSignal_MarkUsed(const datetime id)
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
  }

// Goi khi lenh da dong / EA muon cho phep tin hieu ke tiep
void CRTSignal_Release()
  {
   g_active_id = 0;
  }

// true neu mo hinh da phat tin hieu truoc do van chua ket thuc
bool CRTSignal_IsBusy(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf, const int psec)
  {
   if(g_active_id == 0)
      return(false);

   SCisd    c;
   datetime st_time = 0;
   ENUM_CRT_STATE st = EvaluatePattern(cfg, symbol, chart_tf, g_active.bull, g_active.t_c2, psec,
                                       g_active.c1_h, g_active.c1_l, g_active.c1_eq, g_active.sl,
                                       c, st_time);
   if(IsFinishedState(st))
     {
      g_active_id = 0;
      return(false);
     }
   return(true);
  }

// Cho gan bo loc van hanh (phien, spread, bias HTF...) - hien tai luon cho qua
bool CRTSignal_PassesFilters(const SCRTConfig &cfg, const SCRTSignal &sig)
  {
   return(true);
  }

bool CRTSignal_Build(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf, const int psec,
                     const SCRTCandidate &cand, const datetime bar1_t, const double bar1_close,
                     SCRTSignal &sig, ENUM_SIG_REJECT &why)
  {
   why = REJ_NONE;

   SCisd    cisd;
   datetime st_time = 0;
   ENUM_CRT_STATE st = EvaluatePattern(cfg, symbol, chart_tf, cand.bull, cand.t_c2, psec,
                                       cand.c1_h, cand.c1_l, cand.c1_eq, cand.sl, cisd, st_time);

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
   double rew  = cand.bull ? (tp1 - bar1_close)     : (bar1_close - tp1);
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

   if(!CRTSignal_PassesFilters(cfg, sig))
     {
      sig.valid = false;
      why = REJ_FILTER;
      return(false);
     }
   return(true);
  }

// Goi moi lan co nen LTF moi. Tra ve true neu co tin hieu moi (chi lay cai moi nhat).
bool CRTSignal_Poll(const SCRTConfig &cfg, const string symbol, const ENUM_TIMEFRAMES chart_tf,
                    const int psec, const int avail, const datetime &htf_time[], const double &htf_open[],
                    const double &htf_high[], const double &htf_low[], const double &htf_close[],
                    const double &atr_buf[], SCRTSignal &sig)
  {
   sig.valid = false;

   datetime bar1_t = iTime(symbol, cfg.ltf, 1);
   if(bar1_t <= 0)
      return(false);
   if(bar1_t == g_sig_last_bar)
      return(false);
   g_sig_last_bar = bar1_t;

   if(CRTSignal_IsBusy(cfg, symbol, chart_tf, psec))
     {
      DbgLog(cfg, symbol, chart_tf, "Signal skip | " + RejectName(REJ_BUSY) +
                                    " | active=" + TimeToString(g_active_id, TIME_DATE | TIME_MINUTES));
      return(false);
     }

   double bar1_close = iClose(symbol, cfg.ltf, 1);
   int    max_c1     = avail - 1;
   int    last_c2    = MathMin(cfg.signal_scan_c2, max_c1 - 1);

   for(int idx_c2 = 1; idx_c2 <= last_c2; idx_c2++)
     {
      SCRTCandidate cand;
      if(!TryMatchCRT(cfg, symbol, chart_tf, idx_c2, htf_time, htf_open, htf_high, htf_low, htf_close, atr_buf, cand))
         continue;

      if(CRTSignal_IsUsed(cand.t_c1))
        {
         DbgLog(cfg, symbol, chart_tf, "Signal skip | " + RejectName(REJ_USED) +
                                       " | id=" + TimeToString(cand.t_c1, TIME_DATE | TIME_MINUTES));
         continue;
        }

      ENUM_SIG_REJECT why = REJ_NONE;
      if(!CRTSignal_Build(cfg, symbol, chart_tf, psec, cand, bar1_t, bar1_close, sig, why))
        {
         if(why != REJ_NO_CISD && why != REJ_STALE)
            DbgLog(cfg, symbol, chart_tf, "Signal reject | " + RejectName(why) +
                                          " | id=" + TimeToString(cand.t_c1, TIME_DATE | TIME_MINUTES));
         continue;
        }

      CRTSignal_MarkUsed(cand.t_c1);
      g_active    = cand;
      g_active_id = cand.t_c1;
      return(true);
     }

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
//| VONG DOI MQL5                                                    |
//+------------------------------------------------------------------+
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
      Print("Canh bao: InpWaitC3Closed=true khong phu hop voi lop tin hieu (CISD dien ra trong C3). Lop tin hieu van quet C2 tu nen HTF da dong gan nhat.");
   int ltf_per_htf = htf_sec / ltf_sec;
   if(cfg.cisd_lookback > ltf_per_htf * (cfg.expire_bars > 0 ? cfg.expire_bars : 1))
      Print("Canh bao: InpCISDLookback (", cfg.cisd_lookback, ") lon hon so nen LTF trong cua so mo hinh (",
            ltf_per_htf * (cfg.expire_bars > 0 ? cfg.expire_bars : 1), ")");

   if(cfg.use_atr_filter)
     {
      g_atr_handle = iATR(symbol, cfg.htf, cfg.atr_period);
      if(g_atr_handle == INVALID_HANDLE)
        {
         Print("Khong the tao handle iATR | GetLastError=", GetLastError());
         return(INIT_FAILED);
        }
     }
   g_last_htf_bar_time = 0;
   g_last_ltf_bar_time = 0;
   DbgLog(cfg, symbol, chart_tf, "Init | HTF=" + EnumToString(cfg.htf) +
                                 " | LTF=" + EnumToString(cfg.ltf) +
                                 " | chartTF=" + EnumToString(chart_tf) +
                                 " | expireBars=" + IntegerToString(cfg.expire_bars) +
                                 " | hideFinished=" + (cfg.hide_finished ? "true" : "false"));
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   const string          symbol   = _Symbol;
   const ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)_Period;
   SCRTConfig cfg = BuildConfigFromInputs();

   DbgLog(cfg, symbol, chart_tf, "Deinit | reason=" + IntegerToString(reason));
   if(g_atr_handle != INVALID_HANDLE)
      IndicatorRelease(g_atr_handle);
   ObjectsDeleteAll(0, cfg.prefix);
   ChartRedraw(0);
  }

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const int begin,
                const double &price[])
  {
   const string          symbol   = _Symbol;
   const ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)_Period;
   SCRTConfig cfg = BuildConfigFromInputs();

   datetime cur_htf_t = iTime(symbol, cfg.htf, 0);
   if(cur_htf_t <= 0)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | no current HTF bar | tf=" + EnumToString(cfg.htf));
      return(0);
     }
   datetime cur_ltf_t = iTime(symbol, cfg.ltf, 0);
   if(cur_ltf_t <= 0 || iBars(symbol, cfg.ltf) < 10)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | LTF data not ready | tf=" + EnumToString(cfg.ltf));
      return(0);
     }

   if(prev_calculated > 0 && cur_htf_t == g_last_htf_bar_time && cur_ltf_t == g_last_ltf_bar_time)
      return(rates_total);

   int bars_htf = iBars(symbol, cfg.htf);
   if(bars_htf < 8)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | insufficient HTF bars | bars=" + IntegerToString(bars_htf));
      return(0);
     }
   int count = MathMin(cfg.lookback_bars, bars_htf - 3);
   if(count < 4)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | lookback count too small | count=" + IntegerToString(count));
      return(0);
     }
   if(cfg.use_atr_filter && BarsCalculated(g_atr_handle) < count + 1)
     {
      DbgLog(cfg, symbol, chart_tf, "Skip | ATR not ready | calculated=" + IntegerToString(BarsCalculated(g_atr_handle)) +
                                    " | required=" + IntegerToString(count + 1));
      return(0);
     }

   datetime htf_time[];
   double   htf_open[], htf_high[], htf_low[], htf_close[], atr_buf[];
   ArraySetAsSeries(htf_time, true);
   ArraySetAsSeries(htf_open, true);
   ArraySetAsSeries(htf_high, true);
   ArraySetAsSeries(htf_low, true);
   ArraySetAsSeries(htf_close, true);
   ArraySetAsSeries(atr_buf, true);

   int cp_t = CopyTime(symbol, cfg.htf, 0, count + 1, htf_time);
   int cp_o = CopyOpen(symbol, cfg.htf, 0, count + 1, htf_open);
   int cp_h = CopyHigh(symbol, cfg.htf, 0, count + 1, htf_high);
   int cp_l = CopyLow(symbol, cfg.htf, 0, count + 1, htf_low);
   int cp_c = CopyClose(symbol, cfg.htf, 0, count + 1, htf_close);
   int avail = MathMin(MathMin(cp_t, cp_o), MathMin(MathMin(cp_h, cp_l), cp_c));
   if(cfg.use_atr_filter)
     {
      int cp_a = CopyBuffer(g_atr_handle, 0, 0, count + 1, atr_buf);
      avail = MathMin(avail, cp_a);
     }
   if(avail < 4)
     {
      DbgLog(cfg, symbol, chart_tf, "Copy chua du du lieu | avail=" + IntegerToString(avail));
      return(0);
     }

   g_last_htf_bar_time = cur_htf_t;
   g_last_ltf_bar_time = cur_ltf_t;
   ObjectsDeleteAll(0, cfg.prefix);

   int psec = PeriodSeconds(cfg.htf);
   if(psec <= 0)
      psec = 14400;

   int first_c2        = cfg.wait_c3_closed ? 2 : 1;
   int max_c1          = avail - 1;
   int drawn           = 0;
   int accepted        = 0;
   int hidden_finished = 0;

   for(int idx_c2 = first_c2; idx_c2 < max_c1 && drawn < cfg.max_patterns; idx_c2++)
     {
      SCRTCandidate cand;
      if(!TryMatchCRT(cfg, symbol, chart_tf, idx_c2, htf_time, htf_open, htf_high, htf_low, htf_close, atr_buf, cand))
         continue;

      accepted++;
      SCisd cisd;
      if(EvaluateCandidate(cfg, symbol, chart_tf, psec, cand, cisd))
        {
         DrawPattern(cfg, cand, psec, cisd);
         drawn++;
        }
      else
         hidden_finished++;
     }

   SCRTSignal sig;
   if(CRTSignal_Poll(cfg, symbol, chart_tf, psec, avail, htf_time, htf_open, htf_high, htf_low, htf_close, atr_buf, sig)
      && cfg.log_signals)
      CRTSignal_Log(symbol, sig);

   DbgLog(cfg, symbol, chart_tf, "Done | bars_htf=" + IntegerToString(bars_htf) +
                                 " | avail=" + IntegerToString(avail) +
                                 " | accepted=" + IntegerToString(accepted) +
                                 " | hidden_finished=" + IntegerToString(hidden_finished) +
                                 " | drawn=" + IntegerToString(drawn));

   ChartRedraw(0);
   return(rates_total);
  }
//+------------------------------------------------------------------+

