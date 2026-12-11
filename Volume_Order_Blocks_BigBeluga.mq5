//+------------------------------------------------------------------+
//|                                         Volume_Order_Blocks.mq5  |
//|  MT5 port of "Volume Order Blocks [BigBeluga]" (TradingView)     |
//|  Original work (c) BigBeluga                                      |
//|  License: CC BY-NC-SA 4.0                                         |
//|  https://creativecommons.org/licenses/by-nc-sa/4.0/               |
//|  This port is a derivative work: credit BigBeluga, non-commercial |
//|  use only, share under the same license.                          |
//+------------------------------------------------------------------+
#property copyright "Port of BigBeluga's Volume Order Blocks (CC BY-NC-SA 4.0)"
#property link      "https://creativecommons.org/licenses/by-nc-sa/4.0/"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   1
#property indicator_label1  "Trend Shadow"
#property indicator_type1   DRAW_COLOR_HISTOGRAM2

//--- inputs
input int   InpSens        = 5;              // Sensitivity Detection
input bool  InpMid         = true;           // Mid Line
input bool  InpShadow      = true;           // Trend Shadow
input color InpCol1        = C'38,186,159';  // Bullish OB color
input color InpCol2        = C'102,38,186';  // Bearish OB color
input int   InpShadowWidth = 4;              // Trend Shadow width (px, depends on zoom)
input bool  InpRealVol     = false;          // Use real volume if available (else tick volume)
input int   InpMaxBars     = 20000;          // Max bars to calculate

#define PFX   "VOB_"
#define NSH   31          // gradient shades per side
#define MAXLV 15

struct SLevel
{
   int      idx;
   datetime t;
   double   upper;
   double   lower;
   double   mid;
   double   vol;
   bool     valid;
};

double g_bufA[], g_bufB[], g_bufC[];          // plot buffers (ema1, ema2, color index)
double g_e1[], g_e2[], g_tr[], g_atr[], g_atrHi[], g_diff[];
SLevel g_lo[], g_up[];
int    g_len2  = 18;
int    g_start = 0;     // first bar used in calculations
int    g_done  = -1;    // last closed bar with indicators computed
int    g_proc  = -1;    // last closed bar processed for OB logic

//+------------------------------------------------------------------+
color Mix(const color c, const color bg, const double t)   // t=1 -> c, t=0 -> bg
{
   double a = MathMax(0.0, MathMin(1.0, t));
   int cr = (int)(c & 0xFF),  cg = (int)((c >> 8) & 0xFF),  cb = (int)((c >> 16) & 0xFF);
   int br = (int)(bg & 0xFF), bg2 = (int)((bg >> 8) & 0xFF), bb = (int)((bg >> 16) & 0xFF);
   int r = (int)MathRound(cr * a + br * (1.0 - a));
   int g = (int)MathRound(cg * a + bg2 * (1.0 - a));
   int b = (int)MathRound(cb * a + bb * (1.0 - a));
   return (color)(r | (g << 8) | (b << 16));
}

string FmtVol(const double v)
{
   double a = MathAbs(v);
   if(a >= 1e9) return DoubleToString(v / 1e9, 2) + "B";
   if(a >= 1e6) return DoubleToString(v / 1e6, 2) + "M";
   if(a >= 1e3) return DoubleToString(v / 1e3, 2) + "K";
   return DoubleToString(v, 0);
}

//+------------------------------------------------------------------+
int OnInit()
{
   g_len2 = InpSens + 13;

   SetIndexBuffer(0, g_bufA, INDICATOR_DATA);
   SetIndexBuffer(1, g_bufB, INDICATOR_DATA);
   SetIndexBuffer(2, g_bufC, INDICATOR_COLOR_INDEX);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, InpShadow ? DRAW_COLOR_HISTOGRAM2 : DRAW_NONE);
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, MathMax(1, InpShadowWidth));
   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 2 * NSH);

   color bg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   for(int s = 0; s < NSH; s++)
   {
      double t = (double)s / (NSH - 1);
      PlotIndexSetInteger(0, PLOT_LINE_COLOR, s,       Mix(InpCol1, bg, t));   // bullish shadow
      PlotIndexSetInteger(0, PLOT_LINE_COLOR, NSH + s, Mix(InpCol2, bg, t));   // bearish shadow
   }
   IndicatorSetString(INDICATOR_SHORTNAME, "Volume Order Blocks");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Indicators on bar k: EMAs, ATR(200), highest ATR, shadow buffers  |
//+------------------------------------------------------------------+
void ComputeAt(const int k, const double &high[], const double &low[], const double &close[])
{
   double a1 = 2.0 / (InpSens + 1.0);
   double a2 = 2.0 / (g_len2 + 1.0);

   if(k == g_start)
   {
      g_e1[k] = close[k];
      g_e2[k] = close[k];
   }
   else
   {
      g_e1[k] = a1 * close[k] + (1.0 - a1) * g_e1[k - 1];
      g_e2[k] = a2 * close[k] + (1.0 - a2) * g_e2[k - 1];
   }
   g_diff[k] = g_e2[k] - g_e1[k];

   // true range / ATR(200) (Wilder RMA, 0 = not available)
   double tr = high[k] - low[k];
   if(k > 0)
      tr = MathMax(tr, MathMax(MathAbs(high[k] - close[k - 1]), MathAbs(low[k] - close[k - 1])));
   g_tr[k] = tr;

   int n = k - g_start;
   if(n < 199)       g_atr[k] = 0.0;
   else if(n == 199)
   {
      double s = 0;
      for(int j = g_start; j <= k; j++) s += g_tr[j];
      g_atr[k] = s / 200.0;
   }
   else              g_atr[k] = (g_atr[k - 1] * 199.0 + tr) / 200.0;

   double hi = 0.0;
   for(int j = MathMax(g_start, k - 199); j <= k; j++)
      if(g_atr[j] > hi) hi = g_atr[j];
   g_atrHi[k] = hi;

   // trend shadow
   g_bufA[k] = EMPTY_VALUE;
   g_bufB[k] = EMPTY_VALUE;
   g_bufC[k] = 0;
   if(!InpShadow) return;

   double d = g_diff[k];
   if(d > 0)
   {
      double mx = d;
      for(int j = MathMax(g_start, k - 99); j <= k; j++) mx = MathMax(mx, g_diff[j]);
      double t = (mx > 0) ? d / mx : 0;
      g_bufA[k] = g_e1[k];
      g_bufB[k] = g_e2[k];
      g_bufC[k] = NSH + (int)MathRound(t * (NSH - 1));
   }
   else if(d < 0)
   {
      double mn = d;
      for(int j = MathMax(g_start, k - 99); j <= k; j++) mn = MathMin(mn, g_diff[j]);
      double t = (mn < 0) ? d / mn : 0;
      g_bufA[k] = g_e1[k];
      g_bufB[k] = g_e2[k];
      g_bufC[k] = (int)MathRound(t * (NSH - 1));
   }
}

//+------------------------------------------------------------------+
void PushLvl(SLevel &arr[], const SLevel &l)
{
   int n = ArraySize(arr);
   ArrayResize(arr, n + 1);
   arr[n] = l;
}

void ShiftFirst(SLevel &arr[])
{
   int n = ArraySize(arr);
   if(n <= 0) return;
   for(int m = 0; m < n - 1; m++) arr[m] = arr[m + 1];
   ArrayResize(arr, n - 1);
}

// remove crossed / overlapped levels (same sequential logic as the original,
// including its wrap-around access of element i-1 for i = 0)
void Prune(SLevel &arr[], const bool bull, const double closeI, const double atr, const bool atrOk)
{
   int n = ArraySize(arr);
   if(n <= 0) return;
   for(int ii = 0; ii < n; ii++)
   {
      SLevel l  = arr[ii];
      int    p  = ((ii - 1) % n + n) % n;
      SLevel l1 = arr[p];

      if(atrOk && l.valid && l1.valid && MathAbs(l.mid - l1.mid) < atr)
         arr[p].valid = false;

      if(l.valid)
      {
         if(bull) { if(closeI < l.lower) arr[ii].valid = false; }
         else     { if(closeI > l.upper) arr[ii].valid = false; }
      }
   }
   if(ArraySize(arr) > MAXLV) ShiftFirst(arr);
}

double Vol(const int k, const long &tickv[], const long &realv[])
{
   return (InpRealVol && realv[k] > 0) ? (double)realv[k] : (double)tickv[k];
}

//+------------------------------------------------------------------+
//| OB logic on a CLOSED bar i                                        |
//+------------------------------------------------------------------+
void ProcessBar(const int i, const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tickv[], const long &realv[])
{
   double atr1  = g_atrHi[i] * 2.0;
   double atr3  = g_atrHi[i] * 3.0;
   bool   atrOk = g_atrHi[i] > 0;

   bool crossUp = (g_e1[i] > g_e2[i] && g_e1[i - 1] <= g_e2[i - 1]);
   bool crossDn = (g_e1[i] < g_e2[i] && g_e1[i - 1] >= g_e2[i - 1]);

   if(crossUp || crossDn)
   {
      double lowest = low[i], highest = high[i];
      for(int k = 1; k < g_len2; k++)
      {
         lowest  = MathMin(lowest,  low[i - k]);
         highest = MathMax(highest, high[i - k]);
      }

      if(crossUp)
      {
         double vol = 0;
         for(int j = 1; j <= g_len2; j++)
         {
            if(low[i - j] != lowest) continue;
            for(int k = 0; k <= j; k++) vol += Vol(i - k, tickv, realv);

            double src = MathMin(open[i - j], close[i - j]);
            if(atrOk && (src - lowest) < atr1 * 0.5) src = lowest + atr1 * 0.5;

            SLevel l;
            l.idx = i - j; l.t = time[i - j];
            l.upper = src; l.lower = lowest; l.mid = (src + lowest) / 2.0;
            l.vol = vol; l.valid = true;
            PushLvl(g_lo, l);
         }
      }
      if(crossDn)
      {
         double vol = 0;
         for(int j = 1; j <= g_len2; j++)
         {
            if(high[i - j] != highest) continue;
            for(int k = 0; k <= j; k++) vol += Vol(i - k, tickv, realv);

            double src = MathMax(open[i - j], close[i - j]);
            if(atrOk && (highest - src) < atr1 * 0.5) src = highest - atr1 * 0.5;

            SLevel l;
            l.idx = i - j; l.t = time[i - j];
            l.upper = highest; l.lower = src; l.mid = (src + highest) / 2.0;
            l.vol = vol; l.valid = true;
            PushLvl(g_up, l);
         }
      }
   }

   Prune(g_lo, true,  close[i], atr3, atrOk);
   Prune(g_up, false, close[i], atr3, atrOk);
}

//+------------------------------------------------------------------+
void MkTrend(const string n, const datetime t1, const double p1, const datetime t2, const double p2,
             const color c, const int width, const ENUM_LINE_STYLE style)
{
   ObjectCreate(0, n, OBJ_TREND, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, n, OBJPROP_STYLE, style);
   ObjectSetInteger(0, n, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}

void DrawSide(const SLevel &arr[], const color col, const string tag, const int total, const datetime &time[])
{
   int n = ArraySize(arr);
   double sum = 0;
   for(int k = 0; k < n; k++) if(arr[k].valid) sum += arr[k].vol;

   color    fg   = (color)ChartGetInteger(0, CHART_COLOR_FOREGROUND);
   color    bg   = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   datetime tR   = time[total - 1];
   datetime tTxt = tR + PeriodSeconds(_Period);
   string   arrow = ShortToString(0x25C4) + " ";

   for(int k = 0; k < n; k++)
   {
      if(!arr[k].valid) continue;
      SLevel l = arr[k];
      string b = PFX + tag + IntegerToString(k) + "_";

      // fill (10% opacity, pre-blended with the chart background)
      string r = b + "fill";
      ObjectCreate(0, r, OBJ_RECTANGLE, 0, l.t, l.upper, tR, l.lower);
      ObjectSetInteger(0, r, OBJPROP_COLOR, Mix(col, bg, 0.10));
      ObjectSetInteger(0, r, OBJPROP_FILL, true);
      ObjectSetInteger(0, r, OBJPROP_BACK, true);
      ObjectSetInteger(0, r, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, r, OBJPROP_HIDDEN, true);

      MkTrend(b + "up",  l.t, l.upper, tR, l.upper, col, 2, STYLE_SOLID);
      MkTrend(b + "low", l.t, l.lower, tR, l.lower, col, 2, STYLE_SOLID);
      if(InpMid) MkTrend(b + "mid", l.t, l.mid, tR, l.mid, col, 1, STYLE_DASH);

      double pct = (sum > 0) ? l.vol / sum * 100.0 : 0;
      string txt = arrow + DoubleToString(pct, 2) + "% (" + FmtVol(l.vol) + ")";
      string tn = b + "txt";
      ObjectCreate(0, tn, OBJ_TEXT, 0, tTxt, l.mid);
      ObjectSetString(0, tn, OBJPROP_TEXT, txt);
      ObjectSetInteger(0, tn, OBJPROP_COLOR, fg);
      ObjectSetInteger(0, tn, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, tn, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, tn, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, tn, OBJPROP_HIDDEN, true);
   }
}

void DrawAll(const int total, const datetime &time[])
{
   ObjectsDeleteAll(0, PFX);
   DrawSide(g_lo, InpCol1, "B", total, time);   // bullish OBs
   DrawSide(g_up, InpCol2, "S", total, time);   // bearish OBs
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   if(rates_total < 400) return 0;

   ArrayResize(g_e1,    rates_total, 4096);
   ArrayResize(g_e2,    rates_total, 4096);
   ArrayResize(g_tr,    rates_total, 4096);
   ArrayResize(g_atr,   rates_total, 4096);
   ArrayResize(g_atrHi, rates_total, 4096);
   ArrayResize(g_diff,  rates_total, 4096);

   if(prev_calculated == 0 || prev_calculated > rates_total || g_done > rates_total - 2)
   {
      ObjectsDeleteAll(0, PFX);
      ArrayResize(g_lo, 0);
      ArrayResize(g_up, 0);
      g_start = MathMax(0, rates_total - InpMaxBars - 500);
      g_done  = g_start - 1;
      g_proc  = g_start + g_len2 + 1;
      for(int k = 0; k < rates_total; k++)
      {
         g_bufA[k] = EMPTY_VALUE;
         g_bufB[k] = EMPTY_VALUE;
         g_bufC[k] = 0;
      }
   }

   // closed bars: calculate once
   for(int k = g_done + 1; k <= rates_total - 2; k++)
      ComputeAt(k, high, low, close);
   if(rates_total - 2 > g_done) g_done = rates_total - 2;

   // forming bar: recompute every tick (shadow only)
   ComputeAt(rates_total - 1, high, low, close);

   // order block logic on closed bars
   bool changed = false;
   for(int i = g_proc + 1; i <= rates_total - 2; i++)
   {
      ProcessBar(i, time, open, high, low, close, tick_volume, volume);
      changed = true;
   }
   if(rates_total - 2 > g_proc) g_proc = rates_total - 2;

   if(changed) DrawAll(rates_total, time);
   return rates_total;
}
//+------------------------------------------------------------------+
