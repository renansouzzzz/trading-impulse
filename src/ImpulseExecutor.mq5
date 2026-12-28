//+------------------------------------------------------------------+
//| ImpulseExecutor.mq5  -  v2.30                                    |
//|                                                                  |
//| MetaTrader 5 Expert Advisor. Detects a bullish impulse in an     |
//| uptrend, waits for a pullback and buys with a limit order (or    |
//| at market).                                                      |
//| Position size comes from a fixed risk per trade.                 |
//|                                                                  |
//| This EA SENDS ORDERS. Use the Strategy Tester and a demo account.|
//+------------------------------------------------------------------+
#property copyright "Renan Oliveira"
#property version   "2.30"
#property description "Buys bullish impulses with a limit or market entry. SENDS ORDERS."

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

enum ENUM_CTX_MODE
  {
   CTX_STRICT = 0,                                   // strict: close above both averages
   CTX_FLEX   = 1                                    // flexible: the fast average may cross the candle
  };

enum ENUM_SLOPE_NORM
  {
   SLOPE_ATR_FAST = 0,                               // by the short ATR
   SLOPE_ATR_SLOW = 1                                // by the long ATR
  };

enum ENUM_ENTRY_MODE
  {
   ENTRY_LIMIT  = 0,                                 // limit order on the retracement
   ENTRY_MARKET = 1                                  // market order at the end of the impulse
  };

enum ENUM_STOP_MODE
  {
   STOP_ORIGIN  = 0,                                 // below the origin of the impulse
   STOP_ATR     = 1,                                 // fixed ATR distance below the entry
   STOP_LASTBAR = 2                                  // below the last candle (market entry only)
  };

enum ENUM_TRAIL_MODE
  {
   TRAIL_ATR    = 0,                                 // chandelier: highest high - k x ATR
   TRAIL_STRUCT = 1                                  // below the low of the last N candles
  };

input group "======== ENTRY MODE ========"
input ENUM_ENTRY_MODE InpEntryMode      = ENTRY_LIMIT; // How to open the position
input double          InpEntryRetrace   = 0.382;     // [Limit] impulse retracement
input double          InpMaxPullbackATR = 1.20;      // [Limit] cap: max ATRs below the top
input int             InpLimitExpireBars= 6;         // [Limit] candles until the order is cancelled

input group "======== RISK AND EXECUTION ========"
input double  InpRiskPercent  = 1.0;                 // Risk per trade (% of balance)
input double  InpTargetR      = 2.0;                 // Target in multiples of risk (0 = none)
input long    InpMagic        = 20260906;            // Magic number
input int     InpSlippage     = 20;                  // Max deviation (points)
input double  InpMaxSpreadATR = 0.15;                // Max spread (fraction of ATR)
input bool    InpAllowMinLot  = true;                // Use the minimum lot if the calculated one is smaller
input int     InpCooldownBars = 5;                   // Bars to wait after closing a trade

input group "======== STOP ========"
input ENUM_STOP_MODE InpStopMode  = STOP_ORIGIN;     // Where to anchor the stop
input double  InpStopBufATR   = 0.20;                // Stop buffer (ATR)
input double  InpStopFixedATR = 1.20;                // [Fixed ATR] distance in ATR
input double  InpMinRiskATR   = 0.30;                // Minimum risk accepted (ATR)
input double  InpMaxRiskATR   = 3.00;                // Maximum risk accepted (ATR)

input group "======== BREAKEVEN ========"
input bool    InpUseBreakeven = true;                // Move the stop to breakeven
input double  InpBeTriggerR   = 1.0;                 // Profit in R that triggers breakeven
input double  InpBeOffsetATR  = 0.05;                // Buffer above entry (covers the spread)

input group "======== TRAILING STOP ========"
input bool            InpUseTrailing   = false;      // Enable trailing stop
input ENUM_TRAIL_MODE InpTrailMode     = TRAIL_ATR;  // How the stop follows price
input double          InpTrailStartR   = 1.00;       // Start trailing after X R
input double          InpTrailDistATR  = 1.50;       // [ATR] distance from the high
input int             InpTrailStructN  = 3;          // [Structure] candles used for the low
input double          InpTrailStructBuf= 0.15;       // [Structure] buffer below the low (ATR)
input double          InpTrailStepATR  = 0.10;       // Minimum step to move the stop (ATR)

input group "======== MOVING AVERAGES ========"
input int                InpFastPeriod   = 20;
input ENUM_MA_METHOD     InpFastMethod   = MODE_EMA;
input int                InpSlowPeriod   = 200;
input ENUM_MA_METHOD     InpSlowMethod   = MODE_SMA;
input ENUM_APPLIED_PRICE InpMaPrice      = PRICE_CLOSE;

input group "======== CONTEXT: bullish trend ========"
input bool               InpRequireContext = true;
input ENUM_CTX_MODE      InpCtxMode      = CTX_FLEX;
input bool               InpUseSlope     = true;
input int                InpSlopeBars    = 5;
input ENUM_SLOPE_NORM    InpSlopeNorm    = SLOPE_ATR_SLOW;
input double             InpMinSlopeATR  = 0.20;

input group "======== IMPULSE: the sequence ========"
input int                InpMinImpBars   = 3;
input int                InpMaxImpBars   = 6;
input int                InpMaxWeak      = 1;

input group "======== IMPULSE: each candle ========"
input double             InpMinCandleBody= 0.55;
input double             InpMinCandleATR = 0.60;

input group "======== IMPULSE: the whole move ========"
input double             InpMinImpHeight = 1.80;
input bool               InpTopAtLast    = true;
input double             InpMaxOverlap   = 0.50;

input group "======== OPTIONAL FILTERS ========"
input bool               InpUseVolume    = false;
input double             InpMinVolRatio  = 1.10;
input int                InpVolLongBars  = 50;
input bool               InpUseMaturity  = true;
input int                InpDensityWindow= 12;
input double             InpMaxDensity   = 0.60;

input group "======== ATR ========"
input int                InpAtrPeriod    = 14;
input int                InpAtrSlowPeriod= 50;

input group "======== DIAGNOSTICS / DRAWING ========"
input bool               InpScanHistory  = true;
input int                InpHistoryBars  = 800;
input bool               InpDrawImpulse  = true;
input bool               InpShowPanel    = true;
input bool               InpLogTrailing  = true;
input color              InpImpColor     = clrLimeGreen;
input color              InpLimitColor   = clrDodgerBlue;

input group "======== RISK RULER (drawing only) ========"
input bool   InpDrawRRuler    = true;                // Draw the R ruler during a trade
input string InpRLevels       = "1.0;1.5;2.0;3.0";   // R levels to draw (semicolon separated)
input bool   InpRRulerPend    = true;                // Also draw while the limit order is pending
input int    InpRRulerAhead   = 12;                  // Candles the lines extend to the right
input bool   InpRRulerLabels  = true;                // Show the name and price of each level
input color  InpRColorEntry   = clrSilver;           // Entry colour (0R)
input color  InpRColorStop    = clrTomato;           // Initial stop colour (-1R)
input color  InpRColorTarget  = clrMediumSeaGreen;   // Profit level colour
input color  InpRColorCurStop = clrGold;             // Current stop colour

input group "======== LAB (records and simulates, never trades) ========"
input bool   InpLabEnable      = true;               // Record every impulse and simulate the outcome
input bool   InpLabAllImpulses = true;               // Also record impulses blocked by the context filter
input string InpLabBeList      = "0;0.5;1.0;1.5";    // Breakevens to compare, in R (0 = none, max 6)
input int    InpLabBreakoutBars= 6;                  // [Breakout] candles allowed for the breakout
input int    InpLabMaxBars     = 300;                // Maximum length of a simulated trade (candles)
input string InpLabFilePrefix  = "impulse_lab";      // CSV base name (Common\Files folder)

CTrade        g_trade;
CPositionInfo g_pos;

int      g_hFast    = INVALID_HANDLE;
int      g_hSlow    = INVALID_HANDLE;
int      g_hAtr     = INVALID_HANDLE;
int      g_hAtrSlow = INVALID_HANDLE;

datetime g_lastBarTime = 0;
bool     g_historyDone = false;

bool     g_baseWin[];
int      g_winSize = 0;

int      g_impulseCount = 0;
int      g_cooldown     = 0;

const string PREFIX  = "IMPULSE_";
const string GV_PREF = "IMPULSE_ST_";

//--- State of the open trade, persisted in terminal global variables
ulong    g_ticket     = 0;
double   g_entryPrice = 0.0;
double   g_riskPoints = 0.0;
double   g_maxHigh    = 0.0;
bool     g_beDone     = false;

//--- Pending limit order
ulong    g_pendTicket = 0;
int      g_pendBars   = 0;
double   g_pendPrice  = 0.0;
double   g_pendStop   = 0.0;

const string R_PREF = "IMPULSE_R_";
//--- Risk ruler
double   g_rLevels[];
int      g_nRLevels  = 0;
datetime g_rulerT0   = 0;
bool     g_rulerOn   = false;

//--- Statistics
int      g_nSignal = 0, g_nSent = 0, g_nRejected = 0, g_nClosed = 0;
int      g_nPlaced = 0, g_nExpired = 0;
double   g_sumR = 0.0;

string   g_lastReject = "";

struct ContextInfo
  {
   bool     valid;
   double   fast, slow, atr, atrSlow;
   double   slopeAtr;
   bool     aligned, rising, priceOk;
   bool     baseOk;
   double   densityPrev;
   bool     freshOk;
  };

struct ImpulseInfo
  {
   bool     found;
   int      bars, startShift, endShift;
   datetime startTime, endTime;
   double   origin, top, lastLow;
   double   height, heightAtr;
   double   level50;
   double   minBody, minRangeAtr;
   double   volRatio;
   int      weak;
  };

#define LAB_MAXBE   6
#define LEG_LIMIT   0
#define LEG_MARKET  1
#define LEG_BREAK   2
#define LS_WAIT     0
#define LS_IN       1
#define LS_DONE     2

//--- Lab state
double   g_labBe[];
int      g_labNBe       = 0;
bool     g_labOn        = false;
datetime g_labLastStep  = 0;
datetime g_labLastImpEnd= 0;
string   g_labRun       = "";
string   g_labCfg       = "";
int      g_labRows      = 0;

//+------------------------------------------------------------------+
//| One simulated way of entering an impulse. Results are in R.      |
//| MT5 candles are bid prices, so the spread is added to entries.   |
//+------------------------------------------------------------------+
class CLeg
  {
public:
   int      kind;
   int      state;
   string   status;
   int      waitBars;
   int      tradeBars;
   double   atr;
   double   entry, stop0, risk, target;
   bool     riskOk;

   double   stopAnchor;
   bool     stopIsAtr;

   double   refHigh, trigger, pbLow, floorPx;
   bool     pbStarted;

   //--- Excursions in R: mfe/mae up to stop or target, mfeFull ignores the target
   double   mfe;
   double   mae;
   double   mfeFull;
   bool     baseOpen, fullOpen;

   //--- One exit per breakeven variant
   double   curStop[LAB_MAXBE];
   bool     beOn[LAB_MAXBE];
   bool     closed[LAB_MAXBE];
   double   res[LAB_MAXBE];
   string   why[LAB_MAXBE];
   int      exitBars[LAB_MAXBE];

            CLeg(void) { Reset(); }

   void     Reset(void)
     {
      kind = 0; state = LS_WAIT; status = "";
      waitBars = 0; tradeBars = 0; atr = 0.0;
      entry = 0.0; stop0 = 0.0; risk = 0.0; target = 0.0; riskOk = false;
      stopAnchor = 0.0; stopIsAtr = false;
      refHigh = 0.0; trigger = 0.0; pbLow = 0.0; floorPx = 0.0; pbStarted = false;
      mfe = 0.0; mae = 0.0; mfeFull = 0.0; baseOpen = false; fullOpen = false;
      for(int j = 0; j < LAB_MAXBE; j++)
        {
         curStop[j] = 0.0; beOn[j] = false; closed[j] = false;
         res[j] = 0.0; why[j] = ""; exitBars[j] = 0;
        }
     }

   void     Finish(const string st) { state = LS_DONE; status = st; }

   bool     Fill(const double px, const double stp)
     {
      entry = px;
      stop0 = stp;
      risk  = entry - stop0;
      if(risk <= 0.0 || atr <= 0.0) { Finish("invalid_risk"); return(false); }

      const double riskAtr = risk / atr;
      riskOk = (riskAtr >= InpMinRiskATR && riskAtr <= InpMaxRiskATR);
      target = (InpTargetR > 0.0) ? entry + InpTargetR * risk : 0.0;

      state = LS_IN; status = "filled";
      tradeBars = 0;
      mfe = 0.0; mae = 0.0; mfeFull = 0.0;
      baseOpen = true; fullOpen = true;
      for(int j = 0; j < g_labNBe; j++)
        { curStop[j] = stop0; beOn[j] = false; closed[j] = false; }
      return(true);
     }

   void     CloseVar(const int j, const double r, const string w)
     {
      closed[j] = true; res[j] = r; why[j] = w; exitBars[j] = tradeBars;
     }

   void     StepTrade(const double o, const double h, const double l, const double c,
                      const bool entryBar)
     {
      if(state != LS_IN) return;
      if(!entryBar) tradeBars++;

      const double rLow   = (l - entry) / risk;
      const double rClose = (c - entry) / risk;
      const double favor  = entryBar ? rClose : (h - entry) / risk;
      const bool   timeUp = (tradeBars >= InpLabMaxBars);

      //--- Base path: initial stop and target, no breakeven
      if(baseOpen)
        {
         if(rLow < mae) mae = rLow;
         if(l <= stop0) baseOpen = false;
         else
           {
            if(favor > mfe) mfe = favor;
            if(!entryBar && target > 0.0 && h >= target) baseOpen = false;
           }
        }

      //--- Long path: initial stop only, measures how far the move went
      if(fullOpen)
        {
         if(l <= stop0) fullOpen = false;
         else if(favor > mfeFull) mfeFull = favor;
        }

      for(int j = 0; j < g_labNBe; j++)
        {
         if(closed[j]) continue;

         //--- Stop first: if one candle touches both stop and target, count the stop
         if(l <= curStop[j])
           {
            const double px = (!entryBar && o < curStop[j]) ? o : curStop[j];
            CloseVar(j, (px - entry) / risk, (beOn[j] ? "be" : "stop"));
            continue;
           }
         if(!entryBar && target > 0.0 && h >= target)
           {
            const double px = (o > target) ? o : target;
            CloseVar(j, (px - entry) / risk, "target");
            continue;
           }
         if(timeUp) { CloseVar(j, rClose, "timeout"); continue; }

         //--- Breakeven applies from the next candle, since the order of prices inside this one is unknown
         if(!beOn[j] && g_labBe[j] > 0.0 && favor >= g_labBe[j])
           {
            const double be = entry + InpBeOffsetATR * atr;
            if(be > curStop[j]) curStop[j] = be;
            beOn[j] = true;
           }
        }

      if(timeUp) { baseOpen = false; fullOpen = false; }

      bool allClosed = true;
      for(int j = 0; j < g_labNBe; j++) if(!closed[j]) { allClosed = false; break; }
      if(allClosed && !baseOpen && !fullOpen) state = LS_DONE;
     }

   void     StepWait(const double o, const double h, const double l, const double c,
                     const double spr)
     {
      if(state != LS_WAIT) return;
      waitBars++;

      //--- Limit: filled when the ask reaches the level
      if(kind == LEG_LIMIT)
        {
         if(l + spr <= entry)
           {
            if(Fill(entry, stop0)) StepTrade(o, h, l, c, true);
            return;
           }
         if(waitBars >= InpLimitExpireBars) Finish("expired");
         return;
        }

      //--- Market: buys at the open of the candle after the impulse
      if(kind == LEG_MARKET)
        {
         const double px  = o + spr;
         const double stp = stopIsAtr ? px - InpStopFixedATR * atr : stopAnchor;
         if(Fill(px, stp)) StepTrade(o, h, l, c, false);
         return;
        }

      //--- Breakout: wait for a candle without a new high, then buy above the previous high
      if(!pbStarted)
        {
         if(h > refHigh) refHigh = h;
         else { pbStarted = true; trigger = h; pbLow = l; }
        }
      else
        {
         const double tick = (SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) > 0.0)
                             ? SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) : _Point;
         if(h + spr >= trigger + tick)
           {
            const double px = MathMax(trigger + tick, o + spr);
            if(Fill(px, pbLow - InpStopBufATR * atr)) StepTrade(o, h, l, c, true);
            return;
           }
         trigger = h;
         if(l < pbLow) pbLow = l;
        }

      if(pbStarted && pbLow <= floorPx)   { Finish("deep_pullback"); return; }
      if(waitBars >= InpLabBreakoutBars)  { Finish("no_breakout");    return; }
     }
  };

//+------------------------------------------------------------------+
//| One recorded impulse with everything known at signal time        |
//+------------------------------------------------------------------+
class CShadow
  {
public:
   string   source;
   string   action;
   datetime endTime;
   datetime signalTime;
   int      bars, weak, hour, dow;
   double   heightAtr, minBody, minRangeAtr, overlap, volRatio;
   double   slopeAtr, distFast, distSlow, density;
   bool     ctxOk, freshOk;
   double   atr, spread;
   CLeg     leg[3];

            CShadow(void)
     {
      source = ""; action = ""; endTime = 0; signalTime = 0;
      bars = 0; weak = 0; hour = 0; dow = 0;
      heightAtr = 0.0; minBody = 0.0; minRangeAtr = 0.0; overlap = 0.0; volRatio = 0.0;
      slopeAtr = 0.0; distFast = 0.0; distSlow = 0.0; density = 0.0;
      ctxOk = false; freshOk = false; atr = 0.0; spread = 0.0;
     }

   void     Step(const double o, const double h, const double l, const double c,
                 const double spr)
     {
      for(int k = 0; k < 3; k++)
        {
         if(leg[k].state == LS_WAIT)    leg[k].StepWait(o, h, l, c, spr);
         else if(leg[k].state == LS_IN) leg[k].StepTrade(o, h, l, c, false);
        }
     }

   bool     Done(void)
     {
      for(int k = 0; k < 3; k++) if(leg[k].state != LS_DONE) return(false);
      return(true);
     }
  };

CShadow *g_lab[];
int      g_labN = 0;

//+------------------------------------------------------------------+
//| Validates inputs, creates indicators and restores state          |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpFastPeriod <= 0 || InpSlowPeriod <= 0 || InpAtrPeriod <= 0 || InpAtrSlowPeriod <= 0)
     { Print("[Impulse] ERROR: periods must be greater than zero."); return(INIT_PARAMETERS_INCORRECT); }
   if(InpFastPeriod >= InpSlowPeriod)
     { Print("[Impulse] ERROR: fast MA period must be smaller than the slow one."); return(INIT_PARAMETERS_INCORRECT); }
   if(InpAtrPeriod >= InpAtrSlowPeriod)
     { Print("[Impulse] ERROR: short ATR period must be smaller than the long one."); return(INIT_PARAMETERS_INCORRECT); }

   if(InpMinImpBars < 1 || InpMaxImpBars < InpMinImpBars)
     { Print("[Impulse] ERROR: invalid impulse candle range."); return(INIT_PARAMETERS_INCORRECT); }

   if(InpMaxWeak < 0)
     { Print("[Impulse] ERROR: InpMaxWeak cannot be negative."); return(INIT_PARAMETERS_INCORRECT); }

   if(InpRiskPercent <= 0.0 || InpRiskPercent > 10.0)
     { Print("[Impulse] ERROR: risk must be between 0 and 10%."); return(INIT_PARAMETERS_INCORRECT); }
   if(InpEntryRetrace <= 0.0 || InpEntryRetrace >= 1.0)
     { Print("[Impulse] ERROR: InpEntryRetrace must be between 0 and 1."); return(INIT_PARAMETERS_INCORRECT); }
   if(InpMaxPullbackATR <= 0.0)
     { Print("[Impulse] ERROR: InpMaxPullbackATR must be > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(InpLimitExpireBars < 1 || InpTrailStructN < 1)
     { Print("[Impulse] ERROR: invalid window sizes."); return(INIT_PARAMETERS_INCORRECT); }

   if(InpEntryMode == ENTRY_LIMIT && InpStopMode == STOP_LASTBAR)
      Print("[Impulse] WARNING: STOP_LASTBAR does not work with a limit entry "
            "(the last candle's low is above the entry level). "
            "Using a fixed ATR stop in this mode.");

   g_hFast    = iMA (_Symbol, _Period, InpFastPeriod, 0, InpFastMethod, InpMaPrice);
   g_hSlow    = iMA (_Symbol, _Period, InpSlowPeriod, 0, InpSlowMethod, InpMaPrice);
   g_hAtr     = iATR(_Symbol, _Period, InpAtrPeriod);
   g_hAtrSlow = iATR(_Symbol, _Period, InpAtrSlowPeriod);

   if(g_hFast == INVALID_HANDLE || g_hSlow == INVALID_HANDLE ||
      g_hAtr  == INVALID_HANDLE || g_hAtrSlow == INVALID_HANDLE)
     { Print("[Impulse] ERROR creating indicators: ", GetLastError()); return(INIT_FAILED); }

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippage);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   g_winSize = MathMax(1, InpDensityWindow);
   ArrayResize(g_baseWin, g_winSize);
   ArrayInitialize(g_baseWin, false);

   g_lastBarTime = 0; g_historyDone = false;
   g_impulseCount = 0; g_cooldown = 0;
   g_pendTicket = 0; g_pendBars = 0; g_pendPrice = 0.0; g_pendStop = 0.0;

   ParseRLevels();
   LabInit();

   RecoverPositionState();

   const bool isDemo = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO);
   PrintFormat("[Impulse v2.30] %s %s | account %s | entry %s",
               _Symbol, EnumToString((ENUM_TIMEFRAMES)_Period),
               (isDemo ? "DEMO" : "REAL <<< WARNING"),
               (InpEntryMode == ENTRY_LIMIT ? "LIMIT on the retracement" : "MARKET at the top"));
   if(InpEntryMode == ENTRY_LIMIT)
      PrintFormat("[Impulse] Level = higher of (top - %.1f%% of height) and (top - %.2f ATR) "
                  "| expires in %d candles",
                  InpEntryRetrace*100.0, InpMaxPullbackATR, InpLimitExpireBars);
   PrintFormat("[Impulse] Stop %s | risk %.2f%% | target %.1fR | BE %s | trailing %s",
               StopModeName(), InpRiskPercent, InpTargetR,
               (InpUseBreakeven ? "ON" : "OFF"), (InpUseTrailing ? "ON" : "OFF"));

   if(InpDrawRRuler)
     {
      if(g_nRLevels <= 0)
         Print("[Impulse] WARNING: no R level could be read from InpRLevels. "
               "Use a dot for decimals and semicolons between values: 1.0;1.5;2.0");
      else
        {
         string lst = "";
         for(int i = 0; i < g_nRLevels; i++)
            lst += StringFormat("%s%.2fR", (i > 0 ? ", " : ""), g_rLevels[i]);
         PrintFormat("[Impulse] Risk ruler ON | levels: %s", lst);
        }
     }

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Releases indicators and chart objects                            |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   LabDeinit();
   if(g_hFast    != INVALID_HANDLE) IndicatorRelease(g_hFast);
   if(g_hSlow    != INVALID_HANDLE) IndicatorRelease(g_hSlow);
   if(g_hAtr     != INVALID_HANDLE) IndicatorRelease(g_hAtr);
   if(g_hAtrSlow != INVALID_HANDLE) IndicatorRelease(g_hAtrSlow);
   ObjectsDeleteAll(0, PREFIX);
   Comment("");
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Tick handler                                                     |
//+------------------------------------------------------------------+
void OnTick()
  {
   const bool hasPos = HasPosition();

   if(hasPos && g_ticket == 0)
      InitStateFromPosition();

   if(!hasPos && g_ticket != 0)
     {
      ReportClosedTrade(g_ticket);
      ClearState(g_ticket);
      g_ticket = 0; g_riskPoints = 0.0; g_maxHigh = 0.0; g_beDone = false;
      g_cooldown = InpCooldownBars;
      ClearRRuler();
     }

   if(hasPos)
     {
      //--- A pending order is no longer valid once a position is open
      CancelPending("position open");
      ManagePosition();
     }

   if(!g_historyDone)
     {
      if(!IndicatorsReady()) { FinishTick(); return; }
      if(InpScanHistory && !MQLInfoInteger(MQL_TESTER)) ScanHistory();
      g_historyDone = true;
     }

   //--- Every new candle is processed, so context and lab stay current during a trade
   if(IsNewBar() && IndicatorsReady())
      OnNewBar(hasPos);

   FinishTick();
  }

void FinishTick()
  {
   UpdateRRuler();
   if(InpShowPanel) UpdatePanel();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Runs once per closed candle: context, lab, pending order, new impulse|
//+------------------------------------------------------------------+
void OnNewBar(const bool hasPos)
  {
   if(g_cooldown > 0) g_cooldown--;

   ContextInfo ctx;
   ZeroMemory(ctx);
   const bool ctxRead = ReadContext(1, ctx);
   if(ctxRead)
     {
      ctx.densityPrev = Density();
      ctx.freshOk = (!InpUseMaturity) ? true : (ctx.densityPrev <= InpMaxDensity);
      PushBase(ctx.baseOk);
     }

   //--- Advance the open simulations with the candle that just closed
   LabStep(1);

   bool pendBusy = false;
   if(!hasPos && PendingAlive())
     {
      pendBusy = true;
      g_pendBars++;
      if(g_pendBars >= InpLimitExpireBars)
        {
         g_nExpired++;
         CancelPending(StringFormat("not filled within %d candles", InpLimitExpireBars));
        }
     }

   if(!ctxRead) return;

   ImpulseInfo imp;
   ZeroMemory(imp);
   if(!(DetectImpulse(1, ctx.atrSlow, imp) && imp.found)) return;

   //--- Reason the EA would skip this impulse (empty = trade it)
   const bool ctxPass = (!InpRequireContext || ctx.baseOk);
   string why = "";
   if(!ctxPass)              why = "context";
   else if(!ctx.freshOk)     why = "maturity";
   else if(hasPos)           why = "position_open";
   else if(pendBusy)         why = "order_pending";
   else if(g_cooldown > 0)   why = "cooldown";

   bool traded = false;
   if(why == "")
     {
      g_impulseCount++;
      if(InpDrawImpulse) DrawImpulse(imp);

      const int placed0 = g_nPlaced, sent0 = g_nSent;
      g_lastReject = "";
      if(InpEntryMode == ENTRY_LIMIT) PlaceLimitOrder(ctx, imp);
      else                            OpenMarket(ctx, imp);

      if(g_nPlaced > placed0)    { why = "traded_limit"; traded = true; }
      else if(g_nSent > sent0)   { why = "traded_market";  traded = true; }
      else                         why = "rejected: " + g_lastReject;
     }

   if((ctxPass && ctx.freshOk) || InpLabAllImpulses || traded)
      LabCreate(ctx, imp, (MQLInfoInteger(MQL_TESTER) ? "tester" : "live"), why, traded);
  }

//+------------------------------------------------------------------+
//| Limit entry on the retracement. Level = higher of:               |
//|   A) top - InpEntryRetrace x impulse height                      |
//|   B) top - InpMaxPullbackATR x ATR                               |
//+------------------------------------------------------------------+
void PlaceLimitOrder(const ContextInfo &ctx, const ImpulseInfo &imp)
  {
   g_nSignal++;

   if(!TradingAllowed()) { Reject("automated trading not allowed"); return; }

   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) { Reject("prices unavailable"); return; }

   if(ctx.atrSlow > 0.0 && (ask - bid) > InpMaxSpreadATR * ctx.atrSlow)
     { Reject("spread too high"); return; }

   const double byPercent = imp.top - InpEntryRetrace   * imp.height;
   const double byAtr     = imp.top - InpMaxPullbackATR * ctx.atrSlow;
   //--- Small impulses use the percentage; large ones are capped in ATR so the order stays reachable
   double entry = MathMax(byPercent, byAtr);

   const double minDist = MinStopDistance();
   //--- A buy limit has to sit below the current price
   if(entry >= ask - minDist)
     { Reject("entry level too close to the current price"); return; }

   double stop = 0.0;
   if(InpStopMode == STOP_ORIGIN) stop = imp.origin - InpStopBufATR * ctx.atrSlow;
   else                           stop = entry - InpStopFixedATR * ctx.atrSlow;

   double risk = entry - stop;
   if(risk <= 0.0) { Reject("stop above entry"); return; }

   const double riskAtr = risk / ctx.atrSlow;
   if(riskAtr < InpMinRiskATR || riskAtr > InpMaxRiskATR)
     { Reject(StringFormat("risk out of range (%.2f ATR)", riskAtr)); return; }

   if(entry - stop < minDist) { stop = entry - minDist; risk = entry - stop; }

   const double target = (InpTargetR > 0.0) ? entry + InpTargetR * risk : 0.0;

   entry = NormalizeDouble(entry, _Digits);
   stop  = NormalizeDouble(stop,  _Digits);
   const double tgt = (target > 0.0) ? NormalizeDouble(target, _Digits) : 0.0;

   const double lot = CalcLot(risk);
   if(lot <= 0.0) { Reject("invalid lot size"); return; }

   if(!g_trade.BuyLimit(lot, entry, _Symbol, stop, tgt, ORDER_TIME_GTC, 0, "Impulse_Limit"))
     {
      PrintFormat("[Impulse] FAILED to place the limit order: %d %s",
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      g_lastReject = "broker error " + IntegerToString((int)g_trade.ResultRetcode());
      g_nRejected++;
      return;
     }

   g_pendTicket = g_trade.ResultOrder();
   g_pendBars   = 0;
   g_pendPrice  = entry;
   g_pendStop   = stop;
   g_nPlaced++;

   DrawLimitLevel(imp, entry);

   PrintFormat("[Impulse] LIMIT #%d at %s | impulse %d candles %.2f ATR | "
               "%.1f%% of height vs %.2f ATR cap -> used %s | stop %s | risk %.2f ATR",
               g_nPlaced, DoubleToString(entry,_Digits), imp.bars, imp.heightAtr,
               InpEntryRetrace*100.0, InpMaxPullbackATR,
               (byPercent >= byAtr ? "the percentage" : "the ATR cap"),
               DoubleToString(stop,_Digits), riskAtr);
  }

//+------------------------------------------------------------------+
//| Market entry at the end of the impulse                           |
//+------------------------------------------------------------------+
void OpenMarket(const ContextInfo &ctx, const ImpulseInfo &imp)
  {
   g_nSignal++;

   if(!TradingAllowed()) { Reject("automated trading not allowed"); return; }

   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) { Reject("prices unavailable"); return; }

   if(ctx.atrSlow > 0.0 && (ask - bid) > InpMaxSpreadATR * ctx.atrSlow)
     { Reject("spread too high"); return; }

   double entry = ask;
   double stop  = 0.0;
   switch(InpStopMode)
     {
      case STOP_ORIGIN: stop = imp.origin  - InpStopBufATR   * ctx.atrSlow; break;
      case STOP_ATR:    stop = entry       - InpStopFixedATR * ctx.atrSlow; break;
      default:          stop = imp.lastLow - InpStopBufATR   * ctx.atrSlow; break;
     }

   double risk = entry - stop;
   if(risk <= 0.0) { Reject("stop above entry"); return; }

   const double riskAtr = risk / ctx.atrSlow;
   if(riskAtr < InpMinRiskATR || riskAtr > InpMaxRiskATR)
     { Reject(StringFormat("risk out of range (%.2f ATR)", riskAtr)); return; }

   const double minDist = MinStopDistance();
   if(entry - stop < minDist) { stop = entry - minDist; risk = entry - stop; }

   const double target = (InpTargetR > 0.0) ? entry + InpTargetR * risk : 0.0;

   entry = NormalizeDouble(entry, _Digits);
   stop  = NormalizeDouble(stop,  _Digits);
   const double tgt = (target > 0.0) ? NormalizeDouble(target, _Digits) : 0.0;

   const double lot = CalcLot(risk);
   if(lot <= 0.0) { Reject("invalid lot size"); return; }

   if(!g_trade.Buy(lot, _Symbol, 0.0, stop, tgt, "Impulse_Market"))
     {
      PrintFormat("[Impulse] Order FAILED: %d %s",
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      g_lastReject = "broker error " + IntegerToString((int)g_trade.ResultRetcode());
      g_nRejected++;
      return;
     }

   g_nSent++;
   PrintFormat("[Impulse] MARKET BUY #%d | impulse %d candles %.2f ATR | lot %.2f | "
               "entry %s | stop %s | risk %.2f ATR",
               g_nSent, imp.bars, imp.heightAtr, lot,
               DoubleToString(entry,_Digits), DoubleToString(stop,_Digits), riskAtr);
  }

//+------------------------------------------------------------------+
//| Pending order: lookup and cancellation                           |
//+------------------------------------------------------------------+
bool PendingAlive()
  {
   if(g_pendTicket == 0) return(false);
   if(OrderSelect(g_pendTicket)) return(true);
   g_pendTicket = 0; g_pendBars = 0; g_pendPrice = 0.0; g_pendStop = 0.0;
   g_rulerT0 = 0;
   return(false);
  }

void CancelPending(const string reason)
  {
   if(g_pendTicket == 0) return;
   if(OrderSelect(g_pendTicket))
     {
      if(g_trade.OrderDelete(g_pendTicket))
         PrintFormat("[Impulse] Limit order cancelled: %s", reason);
      else
         PrintFormat("[Impulse] Failed to cancel the limit order: %d %s",
                     g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
     }
   g_pendTicket = 0; g_pendBars = 0; g_pendPrice = 0.0; g_pendStop = 0.0;
   g_rulerT0 = 0;
  }

//+------------------------------------------------------------------+
//| Initialises the trade state from a newly opened position         |
//+------------------------------------------------------------------+
void InitStateFromPosition()
  {
   if(!g_pos.SelectByMagic(_Symbol, InpMagic)) return;
   if(g_pos.PositionType() != POSITION_TYPE_BUY) return;

   g_ticket     = g_pos.Ticket();
   g_entryPrice = g_pos.PriceOpen();
   g_maxHigh    = g_entryPrice;
   g_beDone     = false;

   const double sl = g_pos.StopLoss();
   if(sl > 0.0 && g_entryPrice > sl) g_riskPoints = g_entryPrice - sl;
   else
     {
      g_riskPoints = 0.0;
      Print("[Impulse] WARNING: position has no valid stop. Management disabled for this trade.");
      return;
     }

   g_pendTicket = 0; g_pendBars = 0; g_pendPrice = 0.0; g_pendStop = 0.0;
   ClearRRuler();
   SaveState();

   PrintFormat("[Impulse] Position opened #%I64u | entry %s | stop %s | risk %s",
               g_ticket, DoubleToString(g_entryPrice,_Digits),
               DoubleToString(sl,_Digits), DoubleToString(g_riskPoints,_Digits));
  }

//+------------------------------------------------------------------+
//| Stop management: breakeven and trailing                          |
//+------------------------------------------------------------------+
void ManagePosition()
  {
   if(!g_pos.SelectByMagic(_Symbol, InpMagic)) return;
   if(g_pos.PositionType() != POSITION_TYPE_BUY) return;
   if(g_riskPoints <= 0.0) return;

   const double entry = g_pos.PriceOpen();
   const double curSL = g_pos.StopLoss();
   const double curTP = g_pos.TakeProfit();
   const double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double atr   = GetAtrSlow();
   if(atr <= 0.0) return;

   if(bid > g_maxHigh) g_maxHigh = bid;
   const double barHigh = iHigh(_Symbol, _Period, 0);
   if(barHigh > g_maxHigh) g_maxHigh = barHigh;

   const double profitR = (bid - entry) / g_riskPoints;

   double newSL  = curSL;
   string motive = "";

   //--- Breakeven: the buffer above entry covers the exit spread
   if(InpUseBreakeven && !g_beDone && profitR >= InpBeTriggerR)
     {
      const double be = entry + InpBeOffsetATR * atr;
      if(be > newSL) { newSL = be; motive = "breakeven"; }
     }

   //--- Trailing: anchored to the highest high, or to recent lows
   if(InpUseTrailing && profitR >= InpTrailStartR)
     {
      double trail = 0.0;
      if(InpTrailMode == TRAIL_ATR)
         trail = g_maxHigh - InpTrailDistATR * atr;
      else
        {
         double lowest = DBL_MAX;
         for(int s = 1; s <= InpTrailStructN; s++)
           {
            const double lo = iLow(_Symbol, _Period, s);
            if(lo < lowest) lowest = lo;
           }
         if(lowest < DBL_MAX) trail = lowest - InpTrailStructBuf * atr;
        }

      if(trail > newSL + InpTrailStepATR * atr)
        {
         newSL  = trail;
         motive = (InpTrailMode == TRAIL_ATR ? "trailing ATR" : "trailing structure");
        }
     }

   if(newSL <= curSL || newSL >= bid) return;

   newSL = NormalizeDouble(newSL, _Digits);
   if(!RespectsStopLevel(newSL, bid)) return;

   if(g_trade.PositionModify(g_pos.Ticket(), newSL, curTP))
     {
      if(motive == "breakeven") { g_beDone = true; SaveState(); }
      if(InpLogTrailing)
         PrintFormat("[Impulse] Stop -> %s (%s) | profit %.2fR",
                     DoubleToString(newSL,_Digits), motive, profitR);
     }
  }

//+------------------------------------------------------------------+
//| Restores the trade state after a restart or parameter change     |
//+------------------------------------------------------------------+
void RecoverPositionState()
  {
   g_ticket = 0; g_entryPrice = 0.0; g_riskPoints = 0.0;
   g_maxHigh = 0.0; g_beDone = false;

   if(!g_pos.SelectByMagic(_Symbol, InpMagic)) return;
   if(g_pos.PositionType() != POSITION_TYPE_BUY) return;

   g_ticket     = g_pos.Ticket();
   g_entryPrice = g_pos.PriceOpen();

   const string keyRisk = GV_PREF + "RISK_" + IntegerToString((long)g_ticket);
   const string keyBe   = GV_PREF + "BE_"   + IntegerToString((long)g_ticket);

   if(GlobalVariableCheck(keyRisk))
     {
      g_riskPoints = GlobalVariableGet(keyRisk);
      g_beDone     = (GlobalVariableCheck(keyBe) && GlobalVariableGet(keyBe) > 0.5);
      PrintFormat("[Impulse] State restored for ticket %I64u: risk %s | BE %s",
                  g_ticket, DoubleToString(g_riskPoints,_Digits), (g_beDone ? "done" : "pending"));
     }
   else
     {
      const double sl = g_pos.StopLoss();
      if(sl > 0.0 && g_entryPrice > sl)
        {
         g_riskPoints = g_entryPrice - sl;
         Print("[Impulse] WARNING: state not found. Risk estimated from the current stop - "
               "if the stop had already moved, management of this trade is imprecise.");
        }
      else
        { Print("[Impulse] WARNING: position has no stop. Management disabled."); return; }
     }

   const datetime openTime = (datetime)g_pos.Time();
   g_maxHigh = g_entryPrice;
   for(int s = 0; s < Bars(_Symbol, _Period); s++)
     {
      if(iTime(_Symbol, _Period, s) < openTime) break;
      const double hi = iHigh(_Symbol, _Period, s);
      if(hi > g_maxHigh) g_maxHigh = hi;
     }
  }

void SaveState()
  {
   if(g_ticket == 0) return;
   GlobalVariableSet(GV_PREF + "RISK_" + IntegerToString((long)g_ticket), g_riskPoints);
   GlobalVariableSet(GV_PREF + "BE_"   + IntegerToString((long)g_ticket), (g_beDone ? 1.0 : 0.0));
  }

void ClearState(const ulong ticket)
  {
   GlobalVariableDel(GV_PREF + "RISK_" + IntegerToString((long)ticket));
   GlobalVariableDel(GV_PREF + "BE_"   + IntegerToString((long)ticket));
  }

//+------------------------------------------------------------------+
//| Logs the result of a closed trade in R and in money              |
//+------------------------------------------------------------------+
void ReportClosedTrade(const ulong ticket)
  {
   if(!HistorySelect(TimeCurrent() - 7*24*60*60, TimeCurrent() + 60)) return;

   double profit = 0.0, exitPrice = 0.0;
   bool found = false;

   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetInteger(deal, DEAL_POSITION_ID) != (long)ticket) continue;
      if(HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_OUT)     continue;

      profit = HistoryDealGetDouble(deal, DEAL_PROFIT)
             + HistoryDealGetDouble(deal, DEAL_SWAP)
             + HistoryDealGetDouble(deal, DEAL_COMMISSION);
      exitPrice = HistoryDealGetDouble(deal, DEAL_PRICE);
      found = true;
      break;
     }
   if(!found) return;

   g_nClosed++;
   double resultR = 0.0;
   if(g_riskPoints > 0.0 && g_entryPrice > 0.0)
     {
      resultR = (exitPrice - g_entryPrice) / g_riskPoints;
      g_sumR += resultR;
     }

   PrintFormat("[Impulse] TRADE CLOSED #%d | exit %s | %+.2fR (%+.2f %s) | total %+.2fR",
               g_nClosed, DoubleToString(exitPrice,_Digits), resultR,
               profit, AccountInfoString(ACCOUNT_CURRENCY), g_sumR);
  }

//+------------------------------------------------------------------+
//| Position size, so that hitting the stop costs InpRiskPercent of balance|
//+------------------------------------------------------------------+
double CalcLot(const double stopDistance)
  {
   if(stopDistance <= 0.0) return(0.0);

   const double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0;
   if(riskMoney <= 0.0) return(0.0);

   const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickValue <= 0.0 || tickSize <= 0.0)
     { Print("[Impulse] ERROR: tick value/size unavailable."); return(0.0); }

   const double lossPerLot = (stopDistance / tickSize) * tickValue;
   if(lossPerLot <= 0.0) return(0.0);

   double lot = riskMoney / lossPerLot;

   const double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   const double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(step > 0.0) lot = MathFloor(lot / step) * step;
   const int lotDigits = (step >= 1.0) ? 0 : (int)MathRound(-MathLog10(step));
   lot = NormalizeDouble(lot, lotDigits);

   if(lot < minLot)
     {
      if(!InpAllowMinLot)
        {
         PrintFormat("[Impulse] Trade refused: lot %.4f < minimum %.4f.", lot, minLot);
         return(0.0);
        }
      lot = minLot;
     }
   if(lot > maxLot) lot = maxLot;
   return(lot);
  }

double MinStopDistance()
  {
   const long lvl = MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                            SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   const double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   return((double)lvl * _Point + spread);
  }

bool RespectsStopLevel(const double sl, const double bid)
  { return((bid - sl) >= MinStopDistance()); }

double GetAtrSlow()
  {
   double buf[];
   ArraySetAsSeries(buf, false);
   if(CopyBuffer(g_hAtrSlow, 0, 0, 1, buf) < 1) return(0.0);
   return(buf[0]);
  }

bool HasPosition() { return(g_pos.SelectByMagic(_Symbol, InpMagic)); }

bool TradingAllowed()
  {
   return(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
          MQLInfoInteger(MQL_TRADE_ALLOWED) &&
          AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
  }

void Reject(const string reason)
  {
   g_nRejected++;
   g_lastReject = reason;
   PrintFormat("[Impulse] Signal discarded: %s", reason);
  }

string StopModeName()
  {
   if(InpEntryMode == ENTRY_LIMIT && InpStopMode == STOP_LASTBAR) return("fixed ATR (fallback)");
   switch(InpStopMode)
     {
      case STOP_ORIGIN: return("impulse origin");
      case STOP_ATR:    return("fixed ATR");
     }
   return("last candle low");
  }

//+------------------------------------------------------------------+
//| Impulse detection: tries the longest sequence first              |
//+------------------------------------------------------------------+
bool DetectImpulse(const int endShift, const double atrRef, ImpulseInfo &imp)
  {
   ZeroMemory(imp);
   imp.found = false;
   if(atrRef <= 0.0) return(false);

   const int totalBars = Bars(_Symbol, _Period);

   for(int k = InpMaxImpBars; k >= InpMinImpBars; k--)
     {
      const int startShift = endShift + k - 1;
      if(startShift >= totalBars - 2) continue;

      //--- First and last candles must be strong, so only the middle ones can be weak
      const int maxWeakAllowed = (int)MathMin((double)InpMaxWeak, (double)MathMax(0, k - 2));

      int    weak = 0;
      bool   sequenceOk = true;
      double minBody = DBL_MAX, minRangeAtr = DBL_MAX;
      double origin  = DBL_MAX, top = -DBL_MAX;

      for(int s = startShift; s >= endShift; s--)
        {
         double bodyRatio = 0.0, rangeAtr = 0.0;
         const bool strong = CandleIsStrong(s, atrRef, bodyRatio, rangeAtr);

         const double lo = iLow (_Symbol, _Period, s);
         const double hi = iHigh(_Symbol, _Period, s);
         if(lo < origin) origin = lo;
         if(hi > top)    top    = hi;

         if(strong)
           {
            if(bodyRatio < minBody)     minBody     = bodyRatio;
            if(rangeAtr  < minRangeAtr) minRangeAtr = rangeAtr;
           }
         else
           {
            if(s == startShift || s == endShift) { sequenceOk = false; break; }
            const double op = iOpen (_Symbol, _Period, s);
            const double cl = iClose(_Symbol, _Period, s);
            const double rg = hi - lo;
            if(rg > 0.0 && (op - cl) / rg > 0.5) { sequenceOk = false; break; }
            weak++;
            if(weak > maxWeakAllowed) { sequenceOk = false; break; }
           }
        }

      if(!sequenceOk || origin >= top) continue;

      //--- With a single candle there is no first/last close to compare
      if(k >= 2 && iClose(_Symbol,_Period,endShift) <= iClose(_Symbol,_Period,startShift)) continue;

      const double height    = top - origin;
      const double heightAtr = height / atrRef;
      if(heightAtr < InpMinImpHeight) continue;
      if(InpTopAtLast && iHigh(_Symbol,_Period,endShift) < top - _Point) continue;
      if(!OverlapOk(startShift, endShift)) continue;

      double volRatio = 1.0;
      if(InpUseVolume)
        {
         if(!ReadVolRatio(endShift, k, volRatio)) continue;
         if(volRatio < InpMinVolRatio) continue;
        }

      imp.found       = true;
      imp.bars        = k;
      imp.startShift  = startShift;
      imp.endShift    = endShift;
      imp.startTime   = iTime(_Symbol, _Period, startShift);
      imp.endTime     = iTime(_Symbol, _Period, endShift);
      imp.origin      = origin;
      imp.top         = top;
      imp.lastLow     = iLow(_Symbol, _Period, endShift);
      imp.height      = height;
      imp.heightAtr   = heightAtr;
      imp.level50     = origin + 0.5 * height;
      imp.minBody     = (minBody     == DBL_MAX) ? 0.0 : minBody;
      imp.minRangeAtr = (minRangeAtr == DBL_MAX) ? 0.0 : minRangeAtr;
      imp.volRatio    = volRatio;
      imp.weak        = weak;
      return(true);
     }
   return(false);
  }

bool CandleIsStrong(const int shift, const double atrRef, double &bodyRatio, double &rangeAtr)
  {
   bodyRatio = 0.0; rangeAtr = 0.0;

   const double op = iOpen (_Symbol, _Period, shift);
   const double hi = iHigh (_Symbol, _Period, shift);
   const double lo = iLow  (_Symbol, _Period, shift);
   const double cl = iClose(_Symbol, _Period, shift);

   const double range = hi - lo;
   if(range <= 0.0 || atrRef <= 0.0) return(false);

   const double body = cl - op;
   rangeAtr  = range / atrRef;
   bodyRatio = MathAbs(body) / range;

   if(body <= 0.0)                  return(false);
   if(bodyRatio < InpMinCandleBody) return(false);
   if(rangeAtr  < InpMinCandleATR)  return(false);
   return(true);
  }

bool OverlapOk(const int startShift, const int endShift)
  {
   if(InpMaxOverlap >= 1.0) return(true);
   double sum = 0.0; int n = 0;
   for(int s = startShift; s > endShift; s--)
     {
      const double pHi = iHigh(_Symbol,_Period,s),   pLo = iLow(_Symbol,_Period,s);
      const double cHi = iHigh(_Symbol,_Period,s-1), cLo = iLow(_Symbol,_Period,s-1);
      const double inter  = MathMax(0.0, MathMin(pHi,cHi) - MathMax(pLo,cLo));
      const double cRange = cHi - cLo;
      if(cRange <= 0.0) continue;
      sum += inter / cRange; n++;
     }
   if(n <= 0) return(true);
   return((sum / n) <= InpMaxOverlap);
  }

bool ReadVolRatio(const int endShift, const int k, double &ratio)
  {
   ratio = 1.0;
   if(InpVolLongBars <= k) return(false);

   long volBuf[];
   ArraySetAsSeries(volBuf, false);
   if(CopyTickVolume(_Symbol, _Period, endShift, InpVolLongBars, volBuf) < InpVolLongBars)
      return(false);

   double sumLong = 0.0, sumShort = 0.0;
   for(int i = 0; i < InpVolLongBars; i++) sumLong += (double)volBuf[i];
   for(int i = InpVolLongBars - k; i < InpVolLongBars; i++) sumShort += (double)volBuf[i];

   const double avgLong = sumLong / InpVolLongBars;
   if(avgLong <= 0.0) return(false);
   ratio = (sumShort / k) / avgLong;
   return(true);
  }

//+------------------------------------------------------------------+
//| Trend context: moving averages, slope and price position         |
//+------------------------------------------------------------------+
bool ReadContext(const int shift, ContextInfo &c)
  {
   ZeroMemory(c);
   c.valid = false;

   const int need = InpSlopeBars + 1;
   double fastBuf[], slowBuf[], atrBuf[], atrSlowBuf[];
   ArraySetAsSeries(fastBuf,false); ArraySetAsSeries(slowBuf,false);
   ArraySetAsSeries(atrBuf,false);  ArraySetAsSeries(atrSlowBuf,false);

   if(CopyBuffer(g_hFast,    0, shift, need, fastBuf)    < need) return(false);
   if(CopyBuffer(g_hSlow,    0, shift, 1,    slowBuf)    < 1)    return(false);
   if(CopyBuffer(g_hAtr,     0, shift, 1,    atrBuf)     < 1)    return(false);
   if(CopyBuffer(g_hAtrSlow, 0, shift, 1,    atrSlowBuf) < 1)    return(false);

   c.fast = fastBuf[need-1]; c.slow = slowBuf[0];
   c.atr  = atrBuf[0];       c.atrSlow = atrSlowBuf[0];
   if(c.atr <= 0.0 || c.atrSlow <= 0.0) return(false);

   const double close = iClose(_Symbol,_Period,shift);
   const double high  = iHigh (_Symbol,_Period,shift);
   const double low   = iLow  (_Symbol,_Period,shift);
   if(close <= 0.0) return(false);

   c.aligned = (c.fast > c.slow);
   const double norm = (InpSlopeNorm == SLOPE_ATR_FAST) ? c.atr : c.atrSlow;
   c.slopeAtr = (c.fast - fastBuf[0]) / norm;
   c.rising   = (!InpUseSlope) ? true : (c.slopeAtr >= InpMinSlopeATR);

   if(InpCtxMode == CTX_STRICT)
      c.priceOk = (close > c.fast && close > c.slow);
   else
      c.priceOk = (close > c.slow) && ((close > c.fast) || (c.fast >= low && c.fast <= high));

   c.baseOk = (c.aligned && c.rising && c.priceOk);
   c.valid  = true;
   return(true);
  }

void PushBase(const bool v)
  {
   if(g_winSize <= 0) return;
   for(int k = 0; k < g_winSize-1; k++) g_baseWin[k] = g_baseWin[k+1];
   g_baseWin[g_winSize-1] = v;
  }

double Density()
  {
   if(g_winSize <= 0) return(0.0);
   int n = 0;
   for(int k = 0; k < g_winSize; k++) if(g_baseWin[k]) n++;
   return((double)n / (double)g_winSize);
  }

//+------------------------------------------------------------------+
//| Scans past candles to draw impulses and feed the lab             |
//+------------------------------------------------------------------+
void ScanHistory()
  {
   const int available = Bars(_Symbol, _Period);
   const int minBars   = MathMax(InpSlowPeriod, MathMax(InpAtrSlowPeriod, InpVolLongBars))
                         + InpMaxImpBars + InpSlopeBars + 5;
   if(available <= minBars) return;

   int last = MathMin(InpHistoryBars, available - minBars);
   if(last < 1) return;

   ArrayInitialize(g_baseWin, false);
   int nRead = 0, nCtx = 0, nImp = 0, skipUntil = -1;
   const int rows0 = g_labRows;

   for(int i = last; i >= 1; i--)
     {
      LabStep(i);

      ContextInfo ctx;
      if(!ReadContext(i, ctx)) continue;

      ctx.densityPrev = Density();
      ctx.freshOk = (!InpUseMaturity) ? true : (ctx.densityPrev <= InpMaxDensity);
      PushBase(ctx.baseOk);

      nRead++;

      const bool ctxPass = (!InpRequireContext || ctx.baseOk);
      const bool gate    = ctxPass && ctx.freshOk;
      if(gate) nCtx++;

      const bool wantDraw = gate && !(skipUntil > 0 && i > skipUntil);
      const bool wantLab  = g_labOn && (gate || InpLabAllImpulses);
      if(!wantDraw && !wantLab) continue;

      ImpulseInfo imp;
      if(!DetectImpulse(i, ctx.atrSlow, imp)) continue;
      if(!imp.found) continue;

      if(wantDraw)
        {
         nImp++;
         if(InpDrawImpulse) DrawImpulse(imp);

         skipUntil = i - InpMinImpBars;
         if(skipUntil < 1) skipUntil = 1;
        }

      if(wantLab)
         LabCreate(ctx, imp, "hist",
                   (!ctxPass ? "context" : (!ctx.freshOk ? "maturity" : "history")),
                   false);
     }

   PrintFormat("[Impulse] ==== HISTORY (%d bars) ====", nRead);
   PrintFormat("[Impulse] context allowed .... %4d (%5.1f%%)", nCtx, (nRead>0?100.0*nCtx/nRead:0.0));
   PrintFormat("[Impulse] impulses ........... %4d", nImp);
   if(nImp > 0)
      PrintFormat("[Impulse] 1 impulse every %.1f bars.", (double)nRead / nImp);
   if(g_labOn)
      PrintFormat("[Impulse] Lab: %d rows written from history, %d impulses still being simulated",
                  g_labRows - rows0, g_labN);

   ChartRedraw();
  }

void DrawImpulse(const ImpulseInfo &imp)
  {
   const string n = PREFIX + "imp_" + IntegerToString((long)imp.endTime);
   if(ObjectFind(0, n) >= 0) return;
   if(!ObjectCreate(0, n, OBJ_RECTANGLE, 0, imp.startTime, imp.origin, imp.endTime, imp.top)) return;

   ObjectSetInteger(0,n,OBJPROP_COLOR,InpImpColor);
   ObjectSetInteger(0,n,OBJPROP_FILL,true);
   ObjectSetInteger(0,n,OBJPROP_BACK,true);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetString (0,n,OBJPROP_TOOLTIP,
                    StringFormat("IMPULSE | %d candles | %.2f ATR", imp.bars, imp.heightAtr));
  }

void DrawLimitLevel(const ImpulseInfo &imp, const double level)
  {
   const datetime t0 = imp.endTime;
   const datetime t1 = t0 + (datetime)(PeriodSeconds(_Period) * InpLimitExpireBars);
   const string   n  = PREFIX + "lim_" + IntegerToString((long)t0);
   if(ObjectFind(0, n) >= 0) return;
   if(!ObjectCreate(0, n, OBJ_TREND, 0, t0, level, t1, level)) return;

   ObjectSetInteger(0,n,OBJPROP_COLOR,InpLimitColor);
   ObjectSetInteger(0,n,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,n,OBJPROP_WIDTH,2);
   ObjectSetInteger(0,n,OBJPROP_RAY_RIGHT,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetString (0,n,OBJPROP_TOOLTIP,
                    StringFormat("LIMIT ORDER at %s", DoubleToString(level,_Digits)));
  }

//+------------------------------------------------------------------+
//| Risk ruler (drawing only). 1R = distance from entry to the INITIAL stop,|
//| so the ruler stays fixed when the stop moves                     |
//+------------------------------------------------------------------+
void ParseRLevels()
  {
   g_nRLevels = 0;
   ArrayResize(g_rLevels, 0);

   string parts[];
   const int n = StringSplit(InpRLevels, ';', parts);
   for(int i = 0; i < n; i++)
     {
      string p = parts[i];
      StringTrimLeft(p); StringTrimRight(p);
      StringReplace(p, ",", ".");
      if(StringLen(p) == 0) continue;

      const double v = StringToDouble(p);
      if(v <= 0.0) continue;

      ArrayResize(g_rLevels, g_nRLevels + 1);
      g_rLevels[g_nRLevels] = v;
      g_nRLevels++;
     }
  }

void RLine(const string key, const datetime t0, const datetime t1, const double price,
           const color clr, const ENUM_LINE_STYLE style, const int width)
  {
   const string n = R_PREF + key;
   if(ObjectFind(0, n) < 0)
     {
      if(!ObjectCreate(0, n, OBJ_TREND, 0, t0, price, t1, price)) return;
      ObjectSetInteger(0,n,OBJPROP_RAY_RIGHT,false);
      ObjectSetInteger(0,n,OBJPROP_RAY_LEFT,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_BACK,true);
     }
   ObjectMove(0, n, 0, t0, price);
   ObjectMove(0, n, 1, t1, price);
   ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,n,OBJPROP_STYLE,style);
   ObjectSetInteger(0,n,OBJPROP_WIDTH,width);
  }

void RLabel(const string key, const datetime t, const double price,
            const string text, const color clr)
  {
   const string n = R_PREF + "txt_" + key;
   if(!InpRRulerLabels)
     { if(ObjectFind(0, n) >= 0) ObjectDelete(0, n); return; }

   if(ObjectFind(0, n) < 0)
     {
      if(!ObjectCreate(0, n, OBJ_TEXT, 0, t, price)) return;
      ObjectSetInteger(0,n,OBJPROP_ANCHOR,ANCHOR_LEFT);
      ObjectSetInteger(0,n,OBJPROP_FONTSIZE,8);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
     }
   ObjectMove(0, n, 0, t, price);
   ObjectSetString (0,n,OBJPROP_TEXT,text);
   ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
  }

void ClearRRuler()
  {
   if(!g_rulerOn) return;
   ObjectsDeleteAll(0, R_PREF);
   g_rulerOn = false;
   g_rulerT0 = 0;
  }

void PaintRRuler(const datetime t0, const double entry, const double risk,
                 const double curStop, const bool pendente)
  {
   if(risk <= 0.0 || entry <= 0.0) { ClearRRuler(); return; }

   const datetime t1 = iTime(_Symbol, _Period, 0)
                       + (datetime)(PeriodSeconds(_Period) * MathMax(1, InpRRulerAhead));

   const int    style = (pendente ? STYLE_DOT : STYLE_SOLID);
   const string tag   = (pendente ? " (planned)" : "");

   RLine("entry", t0, t1, entry, InpRColorEntry, (ENUM_LINE_STYLE)style, 1);
   RLabel("entry", t1, entry,
          StringFormat("  0R  %s%s", DoubleToString(entry,_Digits), tag), InpRColorEntry);

   const double stop0 = entry - risk;
   RLine("stop", t0, t1, stop0, InpRColorStop, (ENUM_LINE_STYLE)style, 2);
   RLabel("stop", t1, stop0,
          StringFormat("  -1R  %s  (risk %s pts)",
                       DoubleToString(stop0,_Digits), DoubleToString(risk,_Digits)),
          InpRColorStop);

   for(int i = 0; i < g_nRLevels; i++)
     {
      const double price = entry + g_rLevels[i] * risk;
      const string key   = "lv" + IntegerToString(i);
      RLine(key, t0, t1, price, InpRColorTarget, (ENUM_LINE_STYLE)style, 1);
      RLabel(key, t1, price,
             StringFormat("  +%.2fR  %s", g_rLevels[i], DoubleToString(price,_Digits)),
             InpRColorTarget);
     }

   const string nCur = R_PREF + "cur";
   if(!pendente && curStop > 0.0 && MathAbs(curStop - stop0) > _Point)
     {
      double rNow = (curStop - entry) / risk;
      RLine("cur", t0, t1, curStop, InpRColorCurStop, STYLE_DASH, 2);
      RLabel("cur", t1, curStop,
             StringFormat("  current stop  %s  (%+.2fR locked)",
                          DoubleToString(curStop,_Digits), rNow),
             InpRColorCurStop);
     }
   else
     {
      if(ObjectFind(0, nCur) >= 0) ObjectDelete(0, nCur);
      const string nCurTxt = R_PREF + "txt_cur";
      if(ObjectFind(0, nCurTxt) >= 0) ObjectDelete(0, nCurTxt);
     }

   g_rulerOn = true;
  }

//+------------------------------------------------------------------+
//| Chooses what to draw: open position, pending order or nothing    |
//+------------------------------------------------------------------+
void UpdateRRuler()
  {
   if(!InpDrawRRuler) { ClearRRuler(); return; }

   if(HasPosition() && g_pos.SelectByMagic(_Symbol, InpMagic))
     {
      if(g_riskPoints <= 0.0) { ClearRRuler(); return; }
      if(g_rulerT0 == 0) g_rulerT0 = (datetime)g_pos.Time();
      PaintRRuler(g_rulerT0, g_pos.PriceOpen(), g_riskPoints, g_pos.StopLoss(), false);
      return;
     }

   if(InpRRulerPend && g_pendTicket != 0 && g_pendPrice > 0.0 && g_pendStop > 0.0)
     {
      if(g_rulerT0 == 0) g_rulerT0 = iTime(_Symbol, _Period, 0);
      PaintRRuler(g_rulerT0, g_pendPrice, g_pendPrice - g_pendStop, 0.0, true);
      return;
     }

   ClearRRuler();
  }

//+------------------------------------------------------------------+
//| Status panel on the chart                                        |
//+------------------------------------------------------------------+
void UpdatePanel()
  {
   string txt = "\n";
   txt += "===== IMPULSE EXECUTOR v2.30 =====\n";
   txt += StringFormat("   ENTRY %s\n",
                       (InpEntryMode == ENTRY_LIMIT ? "LIMIT ON THE RETRACEMENT" : "MARKET AT THE TOP"));
   txt += StringFormat(" %s %s   %s\n", _Symbol, EnumToString((ENUM_TIMEFRAMES)_Period),
                       (AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO
                        ? "DEMO account" : "*** REAL ACCOUNT ***"));
   txt += StringFormat(" Balance %.2f %s | risk %.2f%%\n",
                       AccountInfoDouble(ACCOUNT_BALANCE),
                       AccountInfoString(ACCOUNT_CURRENCY), InpRiskPercent);
   txt += "-----------------------------------------------\n";

   if(HasPosition() && g_pos.SelectByMagic(_Symbol, InpMagic))
     {
      const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      const double pr  = (g_riskPoints > 0.0) ? (bid - g_pos.PriceOpen())/g_riskPoints : 0.0;

      string stage = "initial stop";
      if(InpUseTrailing && pr >= InpTrailStartR) stage = "trailing";
      else if(g_beDone)                          stage = "breakeven";

      txt += " POSITION OPEN\n";
      txt += StringFormat(" Volume ....... %.2f\n", g_pos.Volume());
      txt += StringFormat(" Entry ........ %s\n", DoubleToString(g_pos.PriceOpen(), _Digits));
      txt += StringFormat(" Stop ......... %s   [%s]\n",
                          DoubleToString(g_pos.StopLoss(), _Digits), stage);
      txt += StringFormat(" Target ....... %s\n",
                          (g_pos.TakeProfit() > 0.0
                           ? DoubleToString(g_pos.TakeProfit(), _Digits) : "no target"));
      txt += StringFormat(" Result ....... %+.2f R  (%+.2f %s)\n", pr,
                          g_pos.Profit(), AccountInfoString(ACCOUNT_CURRENCY));
     }
   else if(g_pendTicket != 0)
     {
      txt += " LIMIT ORDER WAITING\n";
      txt += StringFormat(" Level ........ %s\n", DoubleToString(g_pendPrice, _Digits));
      txt += StringFormat(" Current price  %s\n",
                          DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits));
      txt += StringFormat(" Expiry ....... candle %d of %d\n",
                          g_pendBars, InpLimitExpireBars);
     }
   else
     {
      txt += " STATE ........ looking for an impulse\n";
      if(g_cooldown > 0) txt += StringFormat(" Cooldown ..... %d bars\n", g_cooldown);
     }

   txt += "-----------------------------------------------\n";
   txt += StringFormat(" Stop ......... %s\n", StopModeName());
   txt += StringFormat(" Impulses %d | limits %d | expired %d\n",
                       g_impulseCount, g_nPlaced, g_nExpired);
   if(g_nPlaced > 0)
      txt += StringFormat(" Fill rate ............ %.0f%%\n",
                          100.0 * (g_nPlaced - g_nExpired) / g_nPlaced);
   if(g_nClosed > 0)
      txt += StringFormat(" Closed %d | total %+.2f R\n", g_nClosed, g_sumR);
   txt += StringFormat(" Breakeven .... %s\n",
                       (InpUseBreakeven ? StringFormat("at %.2fR", InpBeTriggerR) : "off"));
   if(g_labOn)
      txt += StringFormat(" Lab .......... %d simulating | %d CSV rows\n", g_labN, g_labRows);
   else
      txt += " Lab .......... off\n";
   txt += "===============================================\n";

   Comment(txt);
  }

bool IndicatorsReady()
  {
   if(BarsCalculated(g_hFast)    < InpFastPeriod + InpSlopeBars + 2) return(false);
   if(BarsCalculated(g_hSlow)    < InpSlowPeriod + 2)                return(false);
   if(BarsCalculated(g_hAtr)     < InpAtrPeriod  + 2)                return(false);
   if(BarsCalculated(g_hAtrSlow) < InpAtrSlowPeriod + 2)             return(false);
   return(true);
  }

bool IsNewBar()
  {
   datetime t = iTime(_Symbol, _Period, 0);
   if(t == 0 || t == g_lastBarTime) return(false);
   g_lastBarTime = t;
   return(true);
  }

//+------------------------------------------------------------------+
//| Lab: records impulses and simulates entries. Never sends orders. |
//| One CSV row per impulse x entry type x breakeven.                |
//| Sources: hist (scan at start), live (chart), tester (Strategy Tester)|
//+------------------------------------------------------------------+
void LabInit()
  {
   for(int i = 0; i < g_labN; i++)
      if(CheckPointer(g_lab[i]) == POINTER_DYNAMIC) delete g_lab[i];
   ArrayResize(g_lab, 0);
   g_labN = 0;
   g_labLastStep = 0;
   g_labLastImpEnd = 0;
   g_labRows = 0;

   //--- Disabled during optimisation: many passes would write to the same file
   g_labOn = InpLabEnable && !MQLInfoInteger(MQL_OPTIMIZATION);
   if(!g_labOn) return;

   ParseLabBe();

   g_labRun = TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS);
   g_labCfg = StringFormat("v230 ret%.3f cap%.2f exp%d stop%d buf%.2f fix%.2f tgt%.2f beoff%.2f brk%d imp%d-%d",
                           InpEntryRetrace, InpMaxPullbackATR, InpLimitExpireBars, (int)InpStopMode,
                           InpStopBufATR, InpStopFixedATR, InpTargetR, InpBeOffsetATR,
                           InpLabBreakoutBars, InpMinImpBars, InpMaxImpBars);

   string lst = "";
   for(int j = 0; j < g_labNBe; j++)
      lst += StringFormat("%s%.2fR", (j > 0 ? ", " : ""), g_labBe[j]);
   PrintFormat("[Impulse] Lab ON | breakevens compared: %s", lst);
   PrintFormat("[Impulse] Lab writes to %s\\Files\\%s",
               TerminalInfoString(TERMINAL_COMMONDATA_PATH), LabFileName());
  }

void LabDeinit()
  {
   for(int i = 0; i < g_labN; i++)
     {
      if(CheckPointer(g_lab[i]) != POINTER_DYNAMIC) continue;
      if(g_labOn) LabWrite(g_lab[i], true);
      delete g_lab[i];
     }
   ArrayResize(g_lab, 0);
   g_labN = 0;
   if(g_labOn && g_labRows > 0)
      PrintFormat("[Impulse] Lab: %d rows written in this session.", g_labRows);
  }

void ParseLabBe()
  {
   g_labNBe = 0;
   ArrayResize(g_labBe, 0);

   string parts[];
   const int n = StringSplit(InpLabBeList, ';', parts);
   for(int i = 0; i < n && g_labNBe < LAB_MAXBE; i++)
     {
      string p = parts[i];
      StringTrimLeft(p); StringTrimRight(p);
      StringReplace(p, ",", ".");
      if(StringLen(p) == 0) continue;
      const double v = StringToDouble(p);
      if(v < 0.0) continue;
      ArrayResize(g_labBe, g_labNBe + 1);
      g_labBe[g_labNBe] = v;
      g_labNBe++;
     }
   if(g_labNBe == 0)
     {
      ArrayResize(g_labBe, 1);
      g_labBe[0] = 0.0;
      g_labNBe = 1;
     }
  }

string LabTfName()
  {
   string tf = EnumToString((ENUM_TIMEFRAMES)_Period);
   StringReplace(tf, "PERIOD_", "");
   return(tf);
  }

string LabFileName()
  {
   string sym = _Symbol;
   StringReplace(sym, "/", "_");
   StringReplace(sym, "\\", "_");
   return(InpLabFilePrefix + "_" + sym + "_" + LabTfName() + ".csv");
  }

string LabLegName(const int k)
  {
   if(k == LEG_LIMIT)  return("limit");
   if(k == LEG_MARKET) return("market");
   return("breakout");
  }

double OverlapValue(const int startShift, const int endShift)
  {
   double sum = 0.0; int n = 0;
   for(int s = startShift; s > endShift; s--)
     {
      const double pHi = iHigh(_Symbol,_Period,s),   pLo = iLow(_Symbol,_Period,s);
      const double cHi = iHigh(_Symbol,_Period,s-1), cLo = iLow(_Symbol,_Period,s-1);
      const double inter  = MathMax(0.0, MathMin(pHi,cHi) - MathMax(pLo,cLo));
      const double cRange = cHi - cLo;
      if(cRange <= 0.0) continue;
      sum += inter / cRange; n++;
     }
   return(n > 0 ? sum / n : 0.0);
  }

//+------------------------------------------------------------------+
//| Records a new impulse and sets up its three simulated entries    |
//+------------------------------------------------------------------+
CShadow *LabCreate(const ContextInfo &ctx, const ImpulseInfo &imp, const string source,
                   const string action, const bool force)
  {
   if(!g_labOn) return(NULL);
   if(ctx.atrSlow <= 0.0) return(NULL);

   for(int i = 0; i < g_labN; i++)
      if(g_lab[i].endTime == imp.endTime)
        {
         if(source != "hist") g_lab[i].action = action;
         return(g_lab[i]);
        }
   if(imp.endTime <= g_labLastImpEnd) return(NULL);

   //--- Skip an impulse that overlaps the previous one, so the same move is not counted twice
   if(!force && g_labLastImpEnd > 0)
     {
      const int sh = iBarShift(_Symbol, _Period, g_labLastImpEnd, true);
      if(sh >= 0 && sh - imp.endShift < InpMinImpBars) return(NULL);
     }

   const double atr = ctx.atrSlow;

   double spr = 0.0;
   if(source == "hist") spr = (double)iSpread(_Symbol, _Period, imp.endShift) * _Point;
   if(spr <= 0.0) spr = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(spr < 0.0)  spr = 0.0;

   CShadow *r = new CShadow;
   if(CheckPointer(r) == POINTER_INVALID) return(NULL);

   const double c = iClose(_Symbol, _Period, imp.endShift);

   r.source      = source;
   r.action      = action;
   r.endTime     = imp.endTime;
   r.signalTime  = imp.endTime + PeriodSeconds(_Period);
   MqlDateTime dt;
   TimeToStruct(r.signalTime, dt);
   r.hour        = dt.hour;
   r.dow         = dt.day_of_week;
   r.bars        = imp.bars;
   r.weak        = imp.weak;
   r.heightAtr   = imp.heightAtr;
   r.minBody     = imp.minBody;
   r.minRangeAtr = imp.minRangeAtr;
   r.overlap     = OverlapValue(imp.startShift, imp.endShift);
   double vr = -1.0;
   if(!ReadVolRatio(imp.endShift, imp.bars, vr)) vr = -1.0;
   r.volRatio    = vr;
   r.slopeAtr    = ctx.slopeAtr;
   r.distFast    = (c - ctx.fast) / atr;
   r.distSlow    = (c - ctx.slow) / atr;
   r.density     = ctx.densityPrev;
   r.ctxOk       = (!InpRequireContext || ctx.baseOk);
   r.freshOk     = ctx.freshOk;
   r.atr         = atr;
   r.spread      = spr;

   for(int k = 0; k < 3; k++) { r.leg[k].kind = k; r.leg[k].atr = atr; }

   //--- Limit entry: same calculation as PlaceLimitOrder
   const double byPct  = imp.top - InpEntryRetrace   * imp.height;
   const double byAtr  = imp.top - InpMaxPullbackATR * atr;
   const double limEnt = MathMax(byPct, byAtr);
   const double limStp = (InpStopMode == STOP_ORIGIN) ? imp.origin - InpStopBufATR * atr
                                                      : limEnt - InpStopFixedATR * atr;
   const double ask    = c + spr;
   const double minDist= (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point + spr;
   r.leg[LEG_LIMIT].entry = limEnt;
   r.leg[LEG_LIMIT].stop0 = limStp;
   r.leg[LEG_LIMIT].risk  = limEnt - limStp;
   if(r.leg[LEG_LIMIT].risk > 0.0)
     {
      const double ra = r.leg[LEG_LIMIT].risk / atr;
      r.leg[LEG_LIMIT].riskOk = (ra >= InpMinRiskATR && ra <= InpMaxRiskATR);
     }
   if(limEnt >= ask - minDist)            r.leg[LEG_LIMIT].Finish("too_close");
   else if(r.leg[LEG_LIMIT].risk <= 0.0)  r.leg[LEG_LIMIT].Finish("invalid_risk");

   //--- Market entry
   r.leg[LEG_MARKET].stopIsAtr = (InpStopMode == STOP_ATR);
   if(InpStopMode == STOP_ORIGIN)       r.leg[LEG_MARKET].stopAnchor = imp.origin  - InpStopBufATR * atr;
   else if(InpStopMode == STOP_LASTBAR) r.leg[LEG_MARKET].stopAnchor = imp.lastLow - InpStopBufATR * atr;

   //--- Breakout entry: a pullback below the origin invalidates it
   r.leg[LEG_BREAK].refHigh = imp.top;
   r.leg[LEG_BREAK].floorPx = imp.origin;

   ArrayResize(g_lab, g_labN + 1);
   g_lab[g_labN] = r;
   g_labN++;
   g_labLastImpEnd = imp.endTime;
   return(r);
  }

//+------------------------------------------------------------------+
//| Advances every open simulation by one candle                     |
//+------------------------------------------------------------------+
void LabStep(const int shift)
  {
   if(!g_labOn) return;
   const datetime t = iTime(_Symbol, _Period, shift);
   if(t == 0 || t <= g_labLastStep) return;
   g_labLastStep = t;
   if(g_labN <= 0) return;

   const double o = iOpen (_Symbol, _Period, shift);
   const double h = iHigh (_Symbol, _Period, shift);
   const double l = iLow  (_Symbol, _Period, shift);
   const double c = iClose(_Symbol, _Period, shift);
   if(o <= 0.0 || h <= 0.0 || l <= 0.0 || c <= 0.0) return;
   const double barSpr = (double)iSpread(_Symbol, _Period, shift) * _Point;

   for(int i = g_labN - 1; i >= 0; i--)
     {
      CShadow *r = g_lab[i];
      if(t <= r.endTime) continue;
      r.Step(o, h, l, c, (barSpr > 0.0 ? barSpr : r.spread));
      if(!r.Done()) continue;

      LabWrite(r, false);
      delete r;
      for(int k = i; k < g_labN - 1; k++) g_lab[k] = g_lab[k + 1];
      g_labN--;
      ArrayResize(g_lab, g_labN);
     }
  }

//+------------------------------------------------------------------+
//| CSV output                                                       |
//+------------------------------------------------------------------+
string LabHeader()
  {
   return("run;source;symbol;tf;cfg;imp_end;signal_time;hour;dow;bars;weak;"
          "height_atr;min_body;min_range_atr;overlap;vol_ratio;slope_atr;"
          "dist_fast_atr;dist_slow_atr;density;ctx_ok;fresh_ok;action;atr;spread_atr;"
          "leg;leg_status;wait_bars;entry;stop;risk_atr;risk_ok;"
          "mfe_r;mae_r;mfe_full_r;be_r;result_r;exit_why;exit_bars");
  }

void LabWrite(CShadow *r, const bool incomplete)
  {
   static bool warned = false;
   const string fname = LabFileName();
   const int fh = FileOpen(fname, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI |
                                  FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(fh == INVALID_HANDLE)
     {
      if(!warned)
        {
         PrintFormat("[Impulse] Lab: could not open %s (error %d). "
                     "Is the file open in Excel?", fname, GetLastError());
         warned = true;
        }
      return;
     }
   if(FileSize(fh) == 0) FileWriteString(fh, LabHeader() + "\r\n");
   FileSeek(fh, 0, SEEK_END);

   string act = r.action;
   StringReplace(act, ";", ",");

   //--- Impulse columns, identical for all of its rows
   string head = g_labRun + ";" + r.source + ";" + _Symbol + ";" + LabTfName() + ";" + g_labCfg + ";";
   head += TimeToString(r.endTime, TIME_DATE | TIME_MINUTES) + ";";
   head += TimeToString(r.signalTime, TIME_DATE | TIME_MINUTES) + ";";
   head += StringFormat("%d;%d;%d;%d;", r.hour, r.dow, r.bars, r.weak);
   head += StringFormat("%.3f;%.3f;%.3f;%.3f;%.3f;%.3f;",
                        r.heightAtr, r.minBody, r.minRangeAtr, r.overlap, r.volRatio, r.slopeAtr);
   head += StringFormat("%.3f;%.3f;%.3f;%d;%d;",
                        r.distFast, r.distSlow, r.density, (r.ctxOk ? 1 : 0), (r.freshOk ? 1 : 0));
   head += act + ";" + DoubleToString(r.atr, _Digits) + ";";
   head += StringFormat("%.3f;", (r.atr > 0.0 ? r.spread / r.atr : 0.0));

   for(int k = 0; k < 3; k++)
     {
      const bool   filled = (r.leg[k].status == "filled");
      string       st     = r.leg[k].status;
      if(incomplete && r.leg[k].state != LS_DONE) st = "incomplete";
      if(st == "") st = "incomplete";

      string legPart = LabLegName(k) + ";" + st + ";" + IntegerToString(r.leg[k].waitBars) + ";";
      legPart += (r.leg[k].entry > 0.0 ? DoubleToString(r.leg[k].entry, _Digits) : "") + ";";
      legPart += (r.leg[k].stop0 > 0.0 ? DoubleToString(r.leg[k].stop0, _Digits) : "") + ";";
      if(r.leg[k].risk > 0.0)
         legPart += StringFormat("%.3f;%d;", r.leg[k].risk / r.atr, (r.leg[k].riskOk ? 1 : 0));
      else
         legPart += ";;";
      if(filled)
         legPart += StringFormat("%.3f;%.3f;%.3f;", r.leg[k].mfe, r.leg[k].mae, r.leg[k].mfeFull);
      else
         legPart += ";;;";

      for(int j = 0; j < g_labNBe; j++)
        {
         string tail = StringFormat("%.2f;", g_labBe[j]);
         if(filled && r.leg[k].closed[j])
            tail += StringFormat("%.3f;%s;%d", r.leg[k].res[j], r.leg[k].why[j], r.leg[k].exitBars[j]);
         else
            tail += ";;";
         FileWriteString(fh, head + legPart + tail + "\r\n");
         g_labRows++;
        }
     }
   FileClose(fh);
  }
