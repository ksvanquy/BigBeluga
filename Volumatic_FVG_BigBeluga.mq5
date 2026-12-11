//+------------------------------------------------------------------+
//|                                              Volumatic_FVG.mq5   |
//|  MT5 port of "Volumatic Fair Value Gaps [BigBeluga]" (TradingView)|
//|  Original work (c) BigBeluga                                      |
//|  License: CC BY-NC-SA 4.0                                         |
//|  https://creativecommons.org/licenses/by-nc-sa/4.0/               |
//|  This port is a derivative work: credit BigBeluga, non-commercial |
//|  use only, share under the same license.                          |
//+------------------------------------------------------------------+
#property copyright "Port of BigBeluga's Volumatic FVG (CC BY-NC-SA 4.0)"
#property link      "https://creativecommons.org/licenses/by-nc-sa/4.0/"
#property version   "1.05"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- inputs
enum ENUM_MIT_SRC { MIT_CLOSE = 0, MIT_HIGHLOW = 1 };

input ENUM_MIT_SRC    InpMitigation = MIT_CLOSE;     // FVGs Mitigation Source
input bool            InpBull       = true;          // Bullish FVG
input bool            InpBear       = true;          // Bearish FVG
input bool            InpVolBars    = true;          // Volume Bars
input color           InpBullColor  = C'26,194,216'; // Bullish color
input color           InpBearColor  = C'216,118,26'; // Bearish color
input color           InpBullBarClr = C'50,120,117';    // Bull volume bar color
input color           InpBearBarClr = C'145,82,22';   // Bear volume bar color
input int             InpBarScale   = 100;           // Volume bar length % (100 = original: 100% vol = half the box)
input int             InpBodyAlpha  = 77;            // FVG body opacity (0-255)
input bool            InpDash       = true;          // Show dashboard
input int             InpMaxFVG     = 10;            // Max FVGs on chart
input int             InpExtend     = 25;            // Extend right (bars)
input int             InpMaxBars    = 5000;          // Max bars to scan on load
input ENUM_TIMEFRAMES InpLTF        = PERIOD_CURRENT;// Lower TF for volume split (current = auto)
input bool            InpRealVol    = false;         // Use real volume if available (else tick volume)

#define PFX "VFVG_"
#define DASH "VFVG_DASH_"
#define PCTL_LOOKBACK 1000
#define FILTER_MIN    10.0

struct SFVG
{
   int      idxLeft;
   int      createIdx;
   datetime tLeft;
   double   top;
   double   bottom;
   bool     isBull;
   int      bull;      // % bullish volume
   int      bear;      // % bearish volume
   double   totalVol;
};

SFVG            g_fvgs[];
int             g_last = -1;
ENUM_TIMEFRAMES g_ltf  = PERIOD_M1;

//+------------------------------------------------------------------+
ENUM_TIMEFRAMES PickLTF()
{
   int mins = PeriodSeconds(_Period) / 60;
   if(mins <= 1) return PERIOD_M1;
   int target = (int)MathCeil(mins / 10.0);
   ENUM_TIMEFRAMES tfs[] = {PERIOD_M1, PERIOD_M2, PERIOD_M3, PERIOD_M4, PERIOD_M5, PERIOD_M6,
                            PERIOD_M10, PERIOD_M12, PERIOD_M15, PERIOD_M20, PERIOD_M30,
                            PERIOD_H1, PERIOD_H2, PERIOD_H3, PERIOD_H4, PERIOD_H6, PERIOD_H8,
                            PERIOD_H12, PERIOD_D1};
   ENUM_TIMEFRAMES best = PERIOD_M1;
   for(int k = 0; k < ArraySize(tfs); k++)
      if(PeriodSeconds(tfs[k]) / 60 <= target) best = tfs[k];
   return best;
}

//+------------------------------------------------------------------+
int OnInit()
{
   g_ltf = (InpLTF == PERIOD_CURRENT) ? PickLTF() : InpLTF;
   IndicatorSetString(INDICATOR_SHORTNAME, "Volumatic FVG");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

//+------------------------------------------------------------------+
string Base(const datetime t)
{
   return PFX + (string)(long)t + "_";
}

datetime IdxTime(const int idx, const int total, const datetime &time[])
{
   if(idx <= total - 1) return time[MathMax(idx, 0)];
   return time[total - 1] + (datetime)((long)(idx - (total - 1)) * PeriodSeconds(_Period));
}

string FmtVol(const double v)
{
   double a = MathAbs(v);
   if(a >= 1e9) return DoubleToString(v / 1e9, 2) + "B";
   if(a >= 1e6) return DoubleToString(v / 1e6, 2) + "M";
   if(a >= 1e3) return DoubleToString(v / 1e3, 2) + "K";
   return DoubleToString(v, 0);
}

double CalcDiff(const int k, const double &open[], const double &high[],
                const double &low[], const double &close[])
{
   if(close[k - 1] > open[k - 1])
      return (low[k] - high[k - 2]) / low[k] * 100.0;
   return (low[k - 2] - high[k]) / high[k] * 100.0;
}

//+------------------------------------------------------------------+
//| Split volume of candle i-1 into bull/bear using lower timeframe   |
//+------------------------------------------------------------------+
void GetSplit(const int i, const datetime &time[], const double &open[], const double &close[],
              const long &tickv[], const long &realv[], double &bullV, double &bearV)
{
   bullV = 0; bearV = 0;
   MqlRates r[];
   int n = CopyRates(_Symbol, g_ltf, time[i - 1], time[i - 1] + PeriodSeconds(_Period) - 1, r);
   if(n > 0)
   {
      for(int k = 0; k < n; k++)
      {
         double v = (InpRealVol && r[k].real_volume > 0) ? (double)r[k].real_volume : (double)r[k].tick_volume;
         if(r[k].close > r[k].open)      bullV += v;
         else if(r[k].close < r[k].open) bearV += v;
      }
   }
   else
   {
      double v = (InpRealVol && realv[i - 1] > 0) ? (double)realv[i - 1] : (double)tickv[i - 1];
      if(close[i - 1] > open[i - 1])      bullV = v;
      else if(close[i - 1] < open[i - 1]) bearV = v;
   }
}

//+------------------------------------------------------------------+
void RemoveAt(const int k)
{
   int n = ArraySize(g_fvgs);
   if(k < 0 || k >= n) return;
   ObjectsDeleteAll(0, Base(g_fvgs[k].tLeft));
   for(int m = k; m < n - 1; m++) g_fvgs[m] = g_fvgs[m + 1];
   ArrayResize(g_fvgs, n - 1);
}

//+------------------------------------------------------------------+
//| Process one CLOSED bar i (Pine's "current bar")                   |
//+------------------------------------------------------------------+
void ProcessBar(const int i, const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tickv[], const long &realv[])
{
   bool bullGap = (high[i - 2] < low[i] && high[i - 2] < high[i - 1] && low[i - 2] < low[i]);
   bool bearGap = (low[i - 2] > high[i] && low[i - 2] > low[i - 1] && high[i - 2] > high[i]);

   if((bullGap && InpBull) || (bearGap && InpBear))
   {
      // gap size filter: diff vs max diff of last 1000 bars
      double d  = CalcDiff(i, open, high, low, close);
      double mx = -DBL_MAX;
      for(int k = MathMax(2, i - PCTL_LOOKBACK + 1); k <= i; k++)
         mx = MathMax(mx, CalcDiff(k, open, high, low, close));

      if(mx > 0 && d / mx * 100.0 > FILTER_MIN)
      {
         SFVG f;
         f.idxLeft   = i - 1;
         f.createIdx = i;
         f.tLeft     = time[i - 1];
         f.isBull    = bullGap;
         if(bullGap) { f.top = low[i];     f.bottom = high[i - 2]; }
         else        { f.top = low[i - 2]; f.bottom = high[i];     }

         double bv, sv;
         GetSplit(i, time, open, close, tickv, realv, bv, sv);
         double tot = bv + sv;
         f.totalVol = tot;
         f.bull = (tot > 0) ? (int)(bv / tot * 100.0) : 0;
         f.bear = (tot > 0) ? (int)(sv / tot * 100.0) : 0;

         int n = ArraySize(g_fvgs);
         ArrayResize(g_fvgs, n + 1);
         g_fvgs[n] = f;
      }
   }

   // remove mitigated FVGs
   for(int k = ArraySize(g_fvgs) - 1; k >= 0; k--)
   {
      double s1 = (InpMitigation == MIT_CLOSE) ? close[i] : low[i];
      double s2 = (InpMitigation == MIT_CLOSE) ? close[i] : high[i];
      if(g_fvgs[k].isBull) { if(s1 < g_fvgs[k].bottom) RemoveAt(k); }
      else                 { if(s2 > g_fvgs[k].top)    RemoveAt(k); }
   }

   // remove overlapped FVGs
   int n = ArraySize(g_fvgs);
   if(n > 1)
   {
      bool dead[];
      ArrayResize(dead, n);
      ArrayInitialize(dead, false);
      for(int a = 0; a < n; a++)
      {
         for(int b = 0; b < n; b++)
         {
            if(a == b || dead[b]) continue;
            double top1 = g_fvgs[b].top;
            if(top1 < g_fvgs[a].top && top1 > g_fvgs[a].bottom) { dead[a] = true; break; }
         }
      }
      for(int a = n - 1; a >= 0; a--)
         if(dead[a]) RemoveAt(a);
   }

   // limit count
   if(ArraySize(g_fvgs) > InpMaxFVG) RemoveAt(0);
}

//+------------------------------------------------------------------+
// Blend color with chart background (rectangles ignore ARGB alpha on many builds
// and ColorToARGB swaps R/B there, so we pre-blend into a plain opaque color)
color BlendBg(const color c, const int alpha)
{
   color bg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   double a = MathMax(0, MathMin(255, alpha)) / 255.0;
   int cr = (int)(c & 0xFF),        cg = (int)((c >> 8) & 0xFF),  cb = (int)((c >> 16) & 0xFF);
   int br = (int)(bg & 0xFF),       bgg = (int)((bg >> 8) & 0xFF), bb = (int)((bg >> 16) & 0xFF);
   int r = (int)MathRound(cr * a + br * (1.0 - a));
   int g = (int)MathRound(cg * a + bgg * (1.0 - a));
   int b = (int)MathRound(cb * a + bb * (1.0 - a));
   return (color)(r | (g << 8) | (b << 16));
}

void SetRect(const string n, const datetime t1, const double p1, const datetime t2, const double p2,
             const color c, const int alpha)
{
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, n, OBJPROP_FILL, true);
      ObjectSetInteger(0, n, OBJPROP_BACK, true);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   }
   else
   {
      ObjectSetInteger(0, n, OBJPROP_TIME, 0, t1);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 0, p1);
      ObjectSetInteger(0, n, OBJPROP_TIME, 1, t2);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 1, p2);
   }
   ObjectSetInteger(0, n, OBJPROP_COLOR, BlendBg(c, alpha));
}

void SetText(const string n, const datetime t, const double p, const string txt, const color c,
             const ENUM_ANCHOR_POINT anchor = ANCHOR_RIGHT)
{
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_TEXT, 0, t, p);
      ObjectSetInteger(0, n, OBJPROP_ANCHOR, anchor);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   }
   else
   {
      ObjectSetInteger(0, n, OBJPROP_TIME, 0, t);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 0, p);
   }
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
}

void SetLabel(const string n, const int x, const int y, const string txt, const color c)
{
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
}

//+------------------------------------------------------------------+
void DrawAll(const int total, const datetime &time[])
{
   color fg = (color)ChartGetInteger(0, CHART_COLOR_FOREGROUND);
   datetime tR = IdxTime(total - 1 + InpExtend, total, time);

   int    bullCnt = 0, bearCnt = 0;
   double bullVol = 0, bearVol = 0;

   for(int k = 0; k < ArraySize(g_fvgs); k++)
   {
      SFVG f = g_fvgs[k];
      string b = Base(f.tLeft);
      double mid = (f.top + f.bottom) / 2.0;

      SetRect(b + "body", f.tLeft, f.top, tR, f.bottom, f.isBull ? InpBullColor : InpBearColor, InpBodyAlpha);
      SetText(b + "vol", tR, mid, FmtVol(f.totalVol), fg);

      if(InpVolBars)
      {
         int rp = (f.createIdx == g_last) ? g_last + 5 : g_last + 24;
         double size = (double)(rp - f.idxLeft) / 200.0 * InpBarScale / 100.0;
         datetime tBu = IdxTime(f.idxLeft + (int)(size * f.bull), total, time);
         datetime tBe = IdxTime(f.idxLeft + (int)(size * f.bear), total, time);

         // MT5 draws a filled rectangle XOR-ed with whatever lies under it (here: the FVG body),
         // so we pre-XOR the wanted bar color with the body's displayed color to get the exact result
         color dBody = BlendBg(f.isBull ? InpBullColor : InpBearColor, InpBodyAlpha);
         color cBear = (color)((uint)InpBearBarClr ^ (uint)dBody);
         color cBull = (color)((uint)InpBullBarClr ^ (uint)dBody);
         SetRect(b + "bear", f.tLeft, f.top, tBe, mid, cBear, 255);
         SetRect(b + "bull", f.tLeft, mid, tBu, f.bottom, cBull, 255);
         SetText(b + "bearp", tBe, (f.top + mid) / 2.0, IntegerToString(f.bear) + "%", fg);
         SetText(b + "bullp", tBu, (mid + f.bottom) / 2.0, IntegerToString(f.bull) + "%", fg);
      }
      else
      {
         ObjectDelete(0, b + "bear");
         ObjectDelete(0, b + "bull");
         ObjectDelete(0, b + "bearp");
         ObjectDelete(0, b + "bullp");
      }

      if(f.isBull) { bullCnt++; bullVol += f.totalVol; }
      else         { bearCnt++; bearVol += f.totalVol; }
   }

   // dashboard (3 columns x 3 rows, top-right)
   if(InpDash)
   {
      int x0 = 215, x1 = 120, x2 = 10;
      SetLabel(DASH + "00", x0, 15, "FVG Type",     fg);
      SetLabel(DASH + "10", x1, 15, "On Chart",     fg);
      SetLabel(DASH + "20", x2, 15, "Total Volume", fg);

      SetLabel(DASH + "01", x0, 35, "Bullish FVG", InpBullColor);
      SetLabel(DASH + "11", x1, 35, IntegerToString(bullCnt), fg);
      SetLabel(DASH + "21", x2, 35, FmtVol(bullVol), fg);

      SetLabel(DASH + "02", x0, 55, "Bearish FVG", InpBearColor);
      SetLabel(DASH + "12", x1, 55, IntegerToString(bearCnt), fg);
      SetLabel(DASH + "22", x2, 55, FmtVol(bearVol), fg);
      SetLabel(DASH + "ver", x2, 75, "Volumatic_FVG v1.05", fg);
   }
   else
      ObjectsDeleteAll(0, DASH);

   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated,
                const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   if(rates_total < 120) return 0;

   if(prev_calculated == 0 || prev_calculated > rates_total || g_last > rates_total - 2)
   {
      ObjectsDeleteAll(0, PFX);
      ArrayResize(g_fvgs, 0);
      g_last = MathMax(100, rates_total - InpMaxBars) - 1;
   }

   bool changed = false;
   for(int i = g_last + 1; i <= rates_total - 2; i++)
   {
      ProcessBar(i, time, open, high, low, close, tick_volume, volume);
      changed = true;
   }
   if(rates_total - 2 > g_last) g_last = rates_total - 2;

   if(changed) DrawAll(rates_total, time);
   return rates_total;
}
//+------------------------------------------------------------------+