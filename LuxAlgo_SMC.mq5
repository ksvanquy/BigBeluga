//+------------------------------------------------------------------+
//|                                          LuxAlgo SMC               |
//|            MQL5 BOS/CHoCH, Equal High/Low, Swing & Internal       |
//+------------------------------------------------------------------+
#property copyright "LuxAlgo concept / MQL5 Port (Rolling BOS/CHoCH & EQH/EQL)"
#property indicator_chart_window
#property indicator_plots   0
#property indicator_buffers 0

enum ENUM_STRUCT_FILTER
{
   STRUCT_ALL   = 0, // All
   STRUCT_BOS   = 1, // BOS
   STRUCT_CHOCH = 2  // CHoCH
};

enum ENUM_COLOR_MODE
{
   CLR_MODE_GRAY = 0, // Gray
   CLR_MODE_NORMAL  = 1  // Normal (Bull/Bear)
};

//--- Inputs
input group "General & Color"
input ENUM_COLOR_MODE    InpColorMode          = CLR_MODE_GRAY; // Color Mode (All Lines)
input int                InpMaxBars            = 3000;           // Max Bars to Scan (0 = All)
input int                InpMaxSignals         = 12;             // Recent Signals per Type (3..50)

input group "Internal Structure (iBOS / iCHoCH)"
input bool               InpShowInternals      = false;          // Show Internal Structure
input int                InpInternalLength     = 5;              // Internal Pivot Length (>=2)
input ENUM_STRUCT_FILTER InpInternalBull       = STRUCT_ALL;     // Bullish Filter
input ENUM_STRUCT_FILTER InpInternalBear       = STRUCT_ALL;     // Bearish Filter
input bool               InpInternalFilterConf = false;          // Confluence Filter

input group "Swing Structure (BOS / CHoCH)"
input bool               InpShowSwingStruct    = true;           // Show Swing Structure
input int                InpSwingsLength       = 25;             // Swing Pivot Length (>=10)
input ENUM_STRUCT_FILTER InpSwingBull          = STRUCT_ALL;     // Swing Bullish Filter
input ENUM_STRUCT_FILTER InpSwingBear          = STRUCT_ALL;     // Swing Bearish Filter

input group "EQH / EQL"
input bool               InpShowEQ             = true;           // Equal High/Low
input int                InpEQLength           = 3;              // Bars Confirmation (>=1)
input double             InpEQThreshold        = 0.1;            // Threshold (0.0..0.5)

//--- Constants & Colors
#define BULLISH_LEG        1
#define BEARISH_LEG        0
#define BULLISH            1
#define BEARISH           -1
#define LABEL_FONT_SIZE    7

#define CLR_BULL_NORM      C'8,153,129'
#define CLR_BEAR_NORM      C'242,54,69'
#define CLR_CAD_AXIS_SW    C'125,130,140'
#define CLR_CAD_AXIS_INT   C'155,160,170'
#define CLR_CAD_AXIS_EQ    C'140,145,155'

struct SPivot
{
   double   currentLevel;
   double   lastLevel;
   bool     crossed;
   datetime barTime;
   int      barIndex;
};

struct STrend
{
   int bias;
};

struct SLegCache
{
   int hq[];
   int lq[];
   int hHead;
   int hTail;
   int lHead;
   int lTail;
};

//--- State
string   gPrefix;
int      gMaxSig = 12;

int      gSeqIntLine = 0, gSeqIntLbl = 0;
int      gSeqSwLine  = 0, gSeqSwLbl  = 0;
int      gSeqEQLine  = 0, gSeqEQLbl  = 0;

SPivot   gSwingHigh, gSwingLow;
SPivot   gInternalHigh, gInternalLow;
SPivot   gEqualHigh, gEqualLow;

STrend   gSwingTrend, gInternalTrend;

int      gLegSwing = 0, gPrevLegSwing = 0;
int      gLegInternal = 0, gPrevLegInternal = 0;
int      gLegEQ = 0, gPrevLegEQ = 0;

double   gTRSum[];

SLegCache gSwingLegCache;
SLegCache gInternalLegCache;
SLegCache gEqualLegCache;

color ResolveLineColor(bool isBull, bool isInternal, bool isEQ = false)
{
   if(InpColorMode == CLR_MODE_NORMAL)
      return isBull ? CLR_BULL_NORM : CLR_BEAR_NORM;

   if(isEQ)       return CLR_CAD_AXIS_EQ;
   if(isInternal) return CLR_CAD_AXIS_INT;
   return CLR_CAD_AXIS_SW;
}

string SlotName(const string tag, int &seq)
{
   int slot = seq % gMaxSig;
   seq++;
   return gPrefix + tag + "_" + IntegerToString(slot);
}

void SetObjCommon(const string name, ENUM_OBJECT type, datetime t1, double p1, color clr)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, type, 0, t1, p1);
   else
   {
      ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
      ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void DrawTrendLine(const string name, datetime t1, double p1, datetime t2, double p2, color clr, ENUM_LINE_STYLE style, int width)
{
   SetObjCommon(name, OBJ_TREND, t1, p1, clr);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
}

void DrawTextLabel(const string name, datetime t, double price, const string text, color clr, ENUM_ANCHOR_POINT anchor)
{
   SetObjCommon(name, OBJ_TEXT, t, price, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, LABEL_FONT_SIZE);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
}

//+------------------------------------------------------------------+
void ResetAllState()
{
   gMaxSig = MathMax(3, MathMin(50, InpMaxSignals));
   gSeqIntLine = gSeqIntLbl = 0;
   gSeqSwLine  = gSeqSwLbl  = 0;
   gSeqEQLine  = gSeqEQLbl  = 0;

   ArrayResize(gSwingLegCache.hq, 0);
   ArrayResize(gSwingLegCache.lq, 0);
   gSwingLegCache.hHead = gSwingLegCache.hTail = 0;
   gSwingLegCache.lHead = gSwingLegCache.lTail = 0;

   ArrayResize(gInternalLegCache.hq, 0);
   ArrayResize(gInternalLegCache.lq, 0);
   gInternalLegCache.hHead = gInternalLegCache.hTail = 0;
   gInternalLegCache.lHead = gInternalLegCache.lTail = 0;

   ArrayResize(gEqualLegCache.hq, 0);
   ArrayResize(gEqualLegCache.lq, 0);
   gEqualLegCache.hHead = gEqualLegCache.hTail = 0;
   gEqualLegCache.lHead = gEqualLegCache.lTail = 0;

   ZeroMemory(gSwingHigh);
   ZeroMemory(gSwingLow);
   ZeroMemory(gInternalHigh);
   ZeroMemory(gInternalLow);
   ZeroMemory(gEqualHigh);
   ZeroMemory(gEqualLow);
   ZeroMemory(gSwingTrend);
   ZeroMemory(gInternalTrend);

   gLegSwing = gPrevLegSwing = 0;
   gLegInternal = gPrevLegInternal = 0;
   gLegEQ = gPrevLegEQ = 0;

   ArrayResize(gTRSum, 0);
}

int OnInit()
{
   gPrefix = "SMC_BE_" + IntegerToString((int)ChartID()) + "_";
   ObjectsDeleteAll(0, gPrefix);
   ResetAllState();
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, gPrefix);
}

//+------------------------------------------------------------------+
void EnsureDequeCapacity(int &values[], int required)
{
   int size = ArraySize(values);
   if(required >= size)
      ArrayResize(values, MathMax(required + 256, size * 2));
}

void CompactDeque(int &values[], int &head, int &tail)
{
   if(head <= 0)
      return;

   if(head >= 256 && head * 2 >= tail)
   {
      int newTail = tail - head;
      for(int i = 0; i < newTail; i++)
         values[i] = values[i + head];
      head = 0;
      tail = newTail;
   }
}

int ComputeLeg(int idx, int size, int legState, const double &highArr[], const double &lowArr[], SLegCache &cache)
{
   int minIdx = idx - size + 1;
   if(minIdx < 0)
      minIdx = 0;

   // Seed each monotonic window once, or after a full reset.
   if(cache.hTail == 0)
   {
      for(int k = minIdx; k <= idx; k++)
      {
         while(cache.hHead < cache.hTail &&
               highArr[cache.hq[cache.hTail - 1]] <= highArr[k])
            cache.hTail--;
         EnsureDequeCapacity(cache.hq, cache.hTail);
         cache.hq[cache.hTail++] = k;
      }
   }
   else
   {
      while(cache.hHead < cache.hTail && cache.hq[cache.hHead] < minIdx)
         cache.hHead++;
      while(cache.hHead < cache.hTail &&
            highArr[cache.hq[cache.hTail - 1]] <= highArr[idx])
         cache.hTail--;
      if(cache.hHead == cache.hTail)
         cache.hHead = cache.hTail = 0;
      else
         CompactDeque(cache.hq, cache.hHead, cache.hTail);

      EnsureDequeCapacity(cache.hq, cache.hTail);
      cache.hq[cache.hTail++] = idx;
   }

   if(cache.lTail == 0)
   {
      for(int k = minIdx; k <= idx; k++)
      {
         while(cache.lHead < cache.lTail &&
               lowArr[cache.lq[cache.lTail - 1]] >= lowArr[k])
            cache.lTail--;
         EnsureDequeCapacity(cache.lq, cache.lTail);
         cache.lq[cache.lTail++] = k;
      }
   }
   else
   {
      while(cache.lHead < cache.lTail && cache.lq[cache.lHead] < minIdx)
         cache.lHead++;
      while(cache.lHead < cache.lTail &&
            lowArr[cache.lq[cache.lTail - 1]] >= lowArr[idx])
         cache.lTail--;
      if(cache.lHead == cache.lTail)
         cache.lHead = cache.lTail = 0;
      else
         CompactDeque(cache.lq, cache.lHead, cache.lTail);

      EnsureDequeCapacity(cache.lq, cache.lTail);
      cache.lq[cache.lTail++] = idx;
   }

   if(idx < size * 2)
      return legState;

   int pivotIdx = idx - size;
   double pHigh = highArr[pivotIdx];
   double pLow  = lowArr[pivotIdx];
   double maxRange = highArr[cache.hq[cache.hHead]];
   double minRange = lowArr[cache.lq[cache.lHead]];

   if(pHigh > maxRange)
      return BEARISH_LEG;
   if(pLow < minRange)
      return BULLISH_LEG;

   return legState;
}

double UpdateAndGetATR200(int idx, const double &high[], const double &low[], const double &close[], const double &open[])
{
   double prevClose = (idx > 0) ? close[idx - 1] : open[idx];
   double tr = MathMax(high[idx] - low[idx], MathMax(MathAbs(high[idx] - prevClose), MathAbs(low[idx] - prevClose)));

   if(idx >= ArraySize(gTRSum))
      ArrayResize(gTRSum, idx + 1);

   gTRSum[idx] = (idx > 0 ? gTRSum[idx - 1] : 0.0) + tr;

   int period = 200;
   int winStart = MathMax(0, idx - period + 1);
   double winSum = gTRSum[idx] - (winStart > 0 ? gTRSum[winStart - 1] : 0.0);
   int cnt = idx - winStart + 1;

   return (cnt > 0) ? (winSum / cnt) : 0.0;
}

bool ShouldShowStructure(ENUM_STRUCT_FILTER filter, const string &tag)
{
   if(filter == STRUCT_ALL)   return true;
   if(filter == STRUCT_BOS)   return (tag == "BOS");
   if(filter == STRUCT_CHOCH) return (tag == "CHoCH");
   return false;
}

void UpdatePivot(SPivot &piv, double level, datetime t, int barIdx, bool crossed = false)
{
   piv.lastLevel    = piv.currentLevel;
   piv.currentLevel = level;
   piv.crossed      = crossed;
   piv.barTime      = t;
   piv.barIndex     = barIdx;
}

void DrawEqualHighLow(const SPivot &piv, double level, int barsAgo, int idx, datetime tPivot, int idxPivot, datetime tCurr, const datetime &time[], bool isHigh)
{
   if(!InpShowEQ)
      return;

   color clr = ResolveLineColor(!isHigh, false, true);
   string tag = isHigh ? "EQH" : "EQL";
   ENUM_ANCHOR_POINT anchor = isHigh ? ANCHOR_LOWER : ANCHOR_UPPER;

   string lineName = SlotName(isHigh ? "EQH_L" : "EQL_L", gSeqEQLine);
   string lblName  = SlotName(isHigh ? "EQH_T" : "EQL_T", gSeqEQLbl);

   DrawTrendLine(lineName, tPivot, piv.currentLevel, tCurr, level, clr, STYLE_DOT, 1);

   int midIdx = MathMax(0, MathMin(idx, (int)MathRound(0.5 * (idxPivot + idx - barsAgo))));
   DrawTextLabel(lblName, time[midIdx], level, tag, clr, anchor);
}

void ProcessStructurePivot(int idx, int size, int currLeg, int prevLeg, double atrVal, bool isEQ, bool isInternal,
                         const double &high[], const double &low[], const datetime &time[])
{
   int legChange = currLeg - prevLeg;
   if(legChange == 0 || idx < size)
      return;

   int pIdx = idx - size;
   datetime pTime = time[pIdx];

   if(legChange == 1) // Pivot Low
   {
      double pLow = low[pIdx];
      if(isEQ)
      {
         if(gEqualLow.currentLevel > 0.0 && MathAbs(gEqualLow.currentLevel - pLow) < InpEQThreshold * atrVal)
            DrawEqualHighLow(gEqualLow, pLow, size, idx, gEqualLow.barTime, gEqualLow.barIndex, pTime, time, false);
         UpdatePivot(gEqualLow, pLow, pTime, pIdx);
      }
      else if(isInternal)
         UpdatePivot(gInternalLow, pLow, pTime, pIdx);
      else
         UpdatePivot(gSwingLow, pLow, pTime, pIdx);
   }
   else if(legChange == -1) // Pivot High
   {
      double pHigh = high[pIdx];
      if(isEQ)
      {
         if(gEqualHigh.currentLevel > 0.0 && MathAbs(gEqualHigh.currentLevel - pHigh) < InpEQThreshold * atrVal)
            DrawEqualHighLow(gEqualHigh, pHigh, size, idx, gEqualHigh.barTime, gEqualHigh.barIndex, pTime, time, true);
         UpdatePivot(gEqualHigh, pHigh, pTime, pIdx);
      }
      else if(isInternal)
         UpdatePivot(gInternalHigh, pHigh, pTime, pIdx);
      else
         UpdatePivot(gSwingHigh, pHigh, pTime, pIdx);
   }
}

void DrawStructureBreak(int idx, datetime tCurr, const SPivot &piv, const datetime &time[], const string tag,
                        color clr, ENUM_LINE_STYLE lStyle, int width, bool isBullBreak, bool isInternal)
{
   int lblIdx = piv.barIndex + (int)MathRound(0.75 * (idx - piv.barIndex));
   lblIdx = MathMax(0, MathMin(idx, lblIdx));

   string lName = isInternal ? SlotName("STR_INT_L", gSeqIntLine) : SlotName("STR_SW_L", gSeqSwLine);
   string tName = isInternal ? SlotName("STR_INT_T", gSeqIntLbl)  : SlotName("STR_SW_T", gSeqSwLbl);
   string dispTag = isInternal ? ("i" + tag) : tag;

   DrawTrendLine(lName, piv.barTime, piv.currentLevel, tCurr, piv.currentLevel, clr, lStyle, width);
   DrawTextLabel(tName, time[lblIdx], piv.currentLevel, dispTag, clr, isBullBreak ? ANCHOR_UPPER : ANCHOR_LOWER);
}

void DisplayStructure(int idx, int ratesTotal, const double &open[], const double &high[], const double &low[], const double &close[], const datetime &time[], bool isInternal)
{
   if(idx < 1)
      return;

   bool bullBar = true;
   bool bearBar = true;

   if(InpInternalFilterConf && isInternal)
   {
      double upperWick = high[idx] - MathMax(close[idx], open[idx]);
      double lowerWick = MathMin(close[idx], open[idx]) - low[idx];
      bullBar = (upperWick > lowerWick);
      bearBar = (upperWick < lowerWick);
   }

   ENUM_LINE_STYLE lStyle = (InpColorMode == CLR_MODE_GRAY)
                            ? (isInternal ? STYLE_DOT : STYLE_DASHDOT)
                            : (isInternal ? STYLE_DASH : STYLE_SOLID);
   int width = (InpColorMode == CLR_MODE_GRAY) ? 1 : (isInternal ? 1 : 2);

   if(isInternal)
   {
      if(gInternalHigh.currentLevel > 0.0 && !gInternalHigh.crossed &&
         (gInternalHigh.currentLevel != gSwingHigh.currentLevel) && bullBar &&
         close[idx - 1] <= gInternalHigh.currentLevel && close[idx] > gInternalHigh.currentLevel)
      {
         string tag = (gInternalTrend.bias == BEARISH) ? "CHoCH" : "BOS";
         gInternalHigh.crossed = true;
         gInternalTrend.bias   = BULLISH;

         if(InpShowInternals && ShouldShowStructure(InpInternalBull, tag))
            DrawStructureBreak(idx, time[idx], gInternalHigh, time, tag, ResolveLineColor(true, true), lStyle, width, true, true);
      }

      if(gInternalLow.currentLevel > 0.0 && !gInternalLow.crossed &&
         (gInternalLow.currentLevel != gSwingLow.currentLevel) && bearBar &&
         close[idx - 1] >= gInternalLow.currentLevel && close[idx] < gInternalLow.currentLevel)
      {
         string tag = (gInternalTrend.bias == BULLISH) ? "CHoCH" : "BOS";
         gInternalLow.crossed = true;
         gInternalTrend.bias  = BEARISH;

         if(InpShowInternals && ShouldShowStructure(InpInternalBear, tag))
            DrawStructureBreak(idx, time[idx], gInternalLow, time, tag, ResolveLineColor(false, true), lStyle, width, false, true);
      }
   }
   else
   {
      if(gSwingHigh.currentLevel > 0.0 && !gSwingHigh.crossed &&
         close[idx - 1] <= gSwingHigh.currentLevel && close[idx] > gSwingHigh.currentLevel)
      {
         string tag = (gSwingTrend.bias == BEARISH) ? "CHoCH" : "BOS";
         gSwingHigh.crossed = true;
         gSwingTrend.bias   = BULLISH;

         if(InpShowSwingStruct && ShouldShowStructure(InpSwingBull, tag))
            DrawStructureBreak(idx, time[idx], gSwingHigh, time, tag, ResolveLineColor(true, false), lStyle, width, true, false);
      }

      if(gSwingLow.currentLevel > 0.0 && !gSwingLow.crossed &&
         close[idx - 1] >= gSwingLow.currentLevel && close[idx] < gSwingLow.currentLevel)
      {
         string tag = (gSwingTrend.bias == BULLISH) ? "CHoCH" : "BOS";
         gSwingLow.crossed = true;
         gSwingTrend.bias  = BEARISH;

         if(InpShowSwingStruct && ShouldShowStructure(InpSwingBear, tag))
            DrawStructureBreak(idx, time[idx], gSwingLow, time, tag, ResolveLineColor(false, false), lStyle, width, false, false);
      }
   }
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < 20)
      return 0;

   int startIdx = 0;
   if(prev_calculated <= 0 || rates_total < prev_calculated)
   {
      ObjectsDeleteAll(0, gPrefix);
      ResetAllState();
      startIdx = (InpMaxBars > 0) ? MathMax(0, rates_total - InpMaxBars) : 0;
   }
   else
   {
      startIdx = MathMax(0, prev_calculated - 1);
   }

   int swLen  = MathMax(10, InpSwingsLength);
   int intLen = MathMax(2, InpInternalLength);
   int eqLen  = MathMax(1, InpEQLength);

   for(int i = startIdx; i < rates_total; i++)
   {
      double atr200 = UpdateAndGetATR200(i, high, low, close, open);

      gPrevLegSwing = gLegSwing;
      gLegSwing = ComputeLeg(i, swLen, gLegSwing, high, low, gSwingLegCache);
      ProcessStructurePivot(i, swLen, gLegSwing, gPrevLegSwing, atr200, false, false, high, low, time);

      gPrevLegInternal = gLegInternal;
      gLegInternal = ComputeLeg(i, intLen, gLegInternal, high, low, gInternalLegCache);
      ProcessStructurePivot(i, intLen, gLegInternal, gPrevLegInternal, atr200, false, true, high, low, time);

      if(InpShowEQ)
      {
         gPrevLegEQ = gLegEQ;
         gLegEQ = ComputeLeg(i, eqLen, gLegEQ, high, low, gEqualLegCache);
         ProcessStructurePivot(i, eqLen, gLegEQ, gPrevLegEQ, atr200, true, false, high, low, time);
      }

      if(InpShowInternals)
         DisplayStructure(i, rates_total, open, high, low, close, time, true);

      if(InpShowSwingStruct)
         DisplayStructure(i, rates_total, open, high, low, close, time, false);
   }

   return(rates_total);
}
//+------------------------------------------------------------------+