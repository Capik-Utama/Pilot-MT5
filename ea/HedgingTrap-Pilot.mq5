//+------------------------------------------------------------------+
//|                                     Hedging_By_Capik.mq5         |
//|                                  Copyright 2026, Gemini AI Labs  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property link      "https://www.mql5.com"
#property version   "9.19"
#property description "HedgingTrap EA - Auto USD/USC Basket SL & TP with Always-White Status (Running, TS Buy, TS Sell, TARGET HIT)"
#property strict

#include <Trade/Trade.mqh>

const string PilotApiBaseUrl = "https://personal-database.my.id/api/mt5";

input group "=== Koneksi MT5 Pilot ==="
input bool   EnablePilotRemote = true;
input string EAConnectionToken = ""; // Tempel token koneksi dari dashboard Pilot.

input group "=== Interval Komunikasi MT5 Pilot ==="
input int InputPengirimanInfoKePilotMs = 1000;
input int InputPengecekanPerintahPilotMs = 1000;

// --- ENUMERATIONS ---
enum ENUM_DISPLAY_CURRENCY { CURR_USD, CURR_USC, CURR_IDR };
enum ENUM_HT_ENTRY_INTERVAL
{
   ENTRY_ALWAYS = 0,
   ENTRY_M1 = 1, ENTRY_M2 = 2, ENTRY_M3 = 3, ENTRY_M5 = 5,
   ENTRY_M10 = 10, ENTRY_M15 = 15, ENTRY_M30 = 30,
   ENTRY_H1 = 60, ENTRY_H2 = 120, ENTRY_H4 = 240,
   ENTRY_H6 = 360, ENTRY_H8 = 480, ENTRY_H12 = 720, ENTRY_D1 = 1440
};
enum ENUM_HT_ENTRY_TIMEOUT
{
   TIMEOUT_NO_LIMIT = 0,
   TIMEOUT_M1 = 1, TIMEOUT_M2 = 2, TIMEOUT_M3 = 3, TIMEOUT_M5 = 5,
   TIMEOUT_M10 = 10, TIMEOUT_M15 = 15, TIMEOUT_M30 = 30,
   TIMEOUT_H1 = 60, TIMEOUT_H2 = 120, TIMEOUT_H4 = 240,
   TIMEOUT_H6 = 360, TIMEOUT_H8 = 480, TIMEOUT_H12 = 720, TIMEOUT_D1 = 1440
};

// --- INPUT PARAMETERS ---
input group "=== General Settings ==="
input string   InpTradeComment             = "HedgingTrap"; // Comment Order
input ulong    InpMagicNumber              = 888123;        // Magic Number

input group "=== Distance & Lot Settings ==="
input int      InpInitialPendingDistance = 250;              // Jarak Trigger Awal Virtual (poin)
input double   InpStartLot               = 0.01;            // Lot Awal
input double   InpLotMultiplier          = 2.5;             // Kelipatan lot Hedging
input int      InpHedgingDistance        = 5000;             // Jarak hedging antar-level (point; 0 = disabled)

input group "=== Pengaturan Entry HedgingTrap ==="
input ENUM_HT_ENTRY_INTERVAL InpEntryIntervalMinutes = ENTRY_ALWAYS; // Jeda candle antar-siklus awal; hedging aktif tidak ditunda
input ENUM_HT_ENTRY_TIMEOUT  InpEntryTimeoutMinutes  = TIMEOUT_NO_LIMIT; // 0 = Tanpa batas

input group "=== Trailing Settings ==="
input int      InpTrailingStartPoints    = 1250;          // TP/aktivasi trailing dari BEP basket (point)
input int      InpTrailingLockPoints     = 250;           // Jarak lock dari puncak trailing (point; 0 = TP)

input group "=== Risk Settings (USD/USC) ==="
input double   InpBasketSL_USD           = 10000;          // Basket SL (USD/USC, 0 = Disabled)

input group "=== AUTO Safety ==="

input group "=== Panel Display Settings ==="
input ENUM_DISPLAY_CURRENCY InpDisplayCurrency = CURR_IDR; // Default Currency Display
input double   InpUSDIDRRate             = 18000;         // Kurs USD ke IDR

input group "=== Trading Hours (Broker Server Time) ==="
input bool   JamTrading = false;
input string JamMulai = "01:00";
input string JamSelesai = "23:00";

// --- GLOBAL VARIABLES ---
CTrade         trade;
string         UIPrefix = "HT_UI_";
string         LinePrefix = "HT_Line_";
int            CurrentCurrencyMode = 0; 
double         InpUsdToIdr = 18000.0;
bool           isAutoTradingActive = true;
bool           PilotUserSelectedAuto = true;
int            PilotAutoSafetyFailureCount = 0;
bool           PilotAutoSafetyBlocked = false;
const int      PILOT_AUTO_SAFETY_FAILURE_THRESHOLD = 3;
bool           PilotRemoteActive = false;
bool           PilotModeSynced = false;
string         PilotConnectionToken = "";
string         PilotInputConfigSnapshot = "";
bool           PilotLocalInputsPending = false;
bool           PilotInputIntervalsPending = false;
int            PilotTelemetryIntervalMs = 1000;
int            PilotPollingIntervalMs = 1000;
uint           LastPilotTelemetryAt = 0;
uint           LastPilotPollAt = 0;
int            LastPilotLatencyMs = 0;
string         HTTradeComment = "HedgingTrap";
ulong          HTMagicNumber = 888123;
int            HTInitialPendingDistance = 250;
double         HTStartLot = 0.01;
double         HTLotMultiplier = 1.5;
int            HTHedgingDistance = 500;
int            HTEntryIntervalMinutes = 0;
int            HTEntryTimeoutMinutes = 0;
datetime       entryCycleStartTime = 0;
datetime       lastEntryBarTime = 0;
int            lastEntryIntervalMinutes = -1;
datetime       lastCompletedEntryBarTime = 0;
string         lastCompletedEntryStateKey = "";
int            HTTrailingStartPoints = 1250;
int            HTTrailingLockPoints = 250;
double         HTBasketSL_USD = 10000;
double         HTUSDIDRRate = 18000;
bool           HTJamTrading = true;
string         HTJamMulai = "01:00";
string         HTJamSelesai = "23:00";
double         PilotMaxFloatBuy = 0.0;
double         PilotMaxFloatSell = 0.0;
double         PilotMaxDrawdownBuy = 0.0;
double         PilotMaxDrawdownSell = 0.0;
datetime       resetHistoryTime = 0;
uint           globalFillingMode = ORDER_FILLING_FOK;

// Max Drawdown / Float Minus Tracking
double         maxDrawdownToday = 0.0;
datetime       lastD1ResetCandleTime = 0;
bool           isAutoResetD1 = true; // Fungsi Auto Reset D1 tetap aktif di background

// Status Target Hit Indicator & Hari Blokir Entry
bool           isTargetHitStatus = false;

// Virtual Trigger Levels
double         virtualBuyTriggerPrice     = 0.0;
double         virtualSellTriggerPrice    = 0.0;
double         virtualHedgingTriggerPrice = 0.0;
double         virtualTrailingPeakPoints = 0.0;
bool           virtualTrailingActive = false;
int            virtualTrailingPositionCount = 0;
double         virtualTrailingBasketVolume = 0.0;
double         virtualTrailingSignedOpenNotional = 0.0;

// Forward Declarations
void CreateDashboard();
void RefreshDashboardUI();
void CheckFillingMode();
void CheckVirtualInitialTrigger();
void ManageVirtualHedging();
void ManageVirtualTrailingLock();
void ResetVirtualTrailingState();
double GetBasketPointsFromBEP(double &basketVolume, double &signedOpenNotional, int &positionCount);
void CheckBasketTargets();
void DrawVirtualLines();
void DeleteVirtualLines();
bool CloseAllAndReset();
void ClosePositionsByDirection(ENUM_POSITION_TYPE posType);
void ClosePositionBulk(ulong ticket);
bool PilotClosePositionsMatching(const int direction, const bool profitableOnly, string &result);
bool PilotCloseProfitablePositions(string &result);
string FormatCurrency(double amountBase);
bool IsCentAccount();
double GetTotalPositionsProfitInBase();
double GetClosedProfitInBase();
int GetActivePositionCount();
bool HasManagedCycle();
void PilotOnTimer();
void PilotSendTelemetry();
void PilotPollCommands();
int PilotHttp(const string method, const string route, const string body, string &response);
bool PilotAck(const string commandId, const string status, const string message);
string PilotJsonEscape(const string value);
string PilotJsonString(const string json, const string key);
double PilotJsonNumber(const string json, const string key, const double fallback);
string PilotJsonObject(const string json, const string key);
bool PilotJsonBool(const string json, const string key, const bool fallback);
int PilotNormalizeInterval(const int value);
string PilotIntervalInputKey();
bool PilotIntervalsChanged();
void PilotRememberIntervals();
bool PilotAutoBalanceAllows(string &reason);
bool PilotTryEnableAuto(string &reason);
void PilotEnforceAutoBalance();
void PilotSampleAutoSafety();
void PilotApplyServerMode(const string response);
string PilotNumberJson(const double value, const int decimals);
string PilotConfigJson();
string PilotConfigStateFile();
void PilotSaveConfigState();
void PilotRestoreConfigState();
bool PilotApplyConfig(const string json);
bool PilotOpenMarketOrder(const bool isBuy, string &result);
bool PilotTradingHoursAllow(string &reason);
bool PilotParseTime(const string value, int &minutes);
bool PilotJsonHasKey(const string json, const string key);
bool PilotJsonBoolStrict(const string json, const string key, bool &value);
bool PilotClosePositions(const int direction, string &result);
void PilotResetStatistics();
ENUM_TIMEFRAMES EntryIntervalTimeframe();
bool EntryIntervalAllows();
ENUM_TIMEFRAMES EntryTimeoutTimeframe();
void RestoreEntryCycleState();
string EntryCompletionStateKey();
void MarkEntryCycleCompleted();
bool MarketEntryExecuted(const bool requestAccepted);
void MarkEntryOpened();
bool EntryWindowExpired();

//+------------------------------------------------------------------+
//| DETEKSI FILLING MODE BROKER                                      |
//+------------------------------------------------------------------+
void CheckFillingMode()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) globalFillingMode = ORDER_FILLING_FOK;
   else if((filling & SYMBOL_FILLING_IOC) != 0) globalFillingMode = ORDER_FILLING_IOC;
   else globalFillingMode = ORDER_FILLING_RETURN;
   
   trade.SetTypeFilling((ENUM_ORDER_TYPE_FILLING)globalFillingMode);
}

//+------------------------------------------------------------------+
//| EXPERT INITIALIZATION FUNCTION                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   HTTradeComment = InpTradeComment;
   HTMagicNumber = InpMagicNumber;
   HTInitialPendingDistance = InpInitialPendingDistance;
   HTStartLot = InpStartLot;
   HTLotMultiplier = InpLotMultiplier;
   HTHedgingDistance = InpHedgingDistance;
   HTEntryIntervalMinutes = (int)InpEntryIntervalMinutes;
   HTEntryTimeoutMinutes = (int)InpEntryTimeoutMinutes;
   HTTrailingStartPoints = InpTrailingStartPoints;
   HTTrailingLockPoints = InpTrailingLockPoints;
   HTBasketSL_USD = InpBasketSL_USD;
   HTUSDIDRRate = InpUSDIDRRate;
   HTJamTrading = JamTrading;
   HTJamMulai = JamMulai;
   HTJamSelesai = JamSelesai;
   trade.SetExpertMagicNumber(HTMagicNumber);
   CheckFillingMode();
   
   datetime currentD1Open = iTime(_Symbol, PERIOD_D1, 0);
   if(currentD1Open <= 0)
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      currentD1Open = StructToTime(dt);
   }
   resetHistoryTime = currentD1Open;
   lastD1ResetCandleTime = currentD1Open;
   maxDrawdownToday = 0.0;
   isTargetHitStatus = false;

   CurrentCurrencyMode = (int)InpDisplayCurrency;
   InpUsdToIdr = HTUSDIDRRate;

   PilotConnectionToken = EAConnectionToken;
   StringTrimLeft(PilotConnectionToken);
   StringTrimRight(PilotConnectionToken);
   PilotRemoteActive = EnablePilotRemote && PilotConnectionToken != "" && !MQLInfoInteger(MQL_TESTER);
   // Capture the MT5 inputs before restoring persisted Pilot config so changed
   // inputs can take precedence and be reflected in the next telemetry update.
   PilotInputConfigSnapshot = PilotConfigJson();
   PilotLocalInputsPending = false;
   PilotRestoreConfigState();
   trade.SetExpertMagicNumber(HTMagicNumber);
   RestoreEntryCycleState();
   PilotModeSynced = !PilotRemoteActive;
   PilotUserSelectedAuto = !PilotRemoteActive;
   isAutoTradingActive = false; // Mode remote menunggu server; mode lokal harus lolos guard kesehatan akun.
   if(!PilotRemoteActive)
   {
      string localAutoReason = "";
      if(!PilotTryEnableAuto(localAutoReason))
         Print("MT5 Pilot: AUTO lokal tidak diaktifkan. ", localAutoReason);
   }
   PilotTelemetryIntervalMs = PilotNormalizeInterval(InputPengirimanInfoKePilotMs);
   PilotPollingIntervalMs = PilotNormalizeInterval(InputPengecekanPerintahPilotMs);
   PilotInputIntervalsPending = PilotIntervalsChanged();
   PilotMaxFloatBuy = 0.0;
   PilotMaxFloatSell = 0.0;
   PilotMaxDrawdownBuy = 0.0;
   PilotMaxDrawdownSell = 0.0;

   virtualBuyTriggerPrice     = 0.0;
   virtualSellTriggerPrice    = 0.0;
   virtualHedgingTriggerPrice = 0.0;
   ResetVirtualTrailingState();

   CreateDashboard();
   RefreshDashboardUI();
   if(PilotRemoteActive) EventSetMillisecondTimer(100);
   else if(EnablePilotRemote && PilotConnectionToken == "")
      Print("MT5 Pilot: isi EAConnectionToken dan izinkan https://personal-database.my.id di Options > Expert Advisors agar telemetri aktif.");
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| EXPERT DEINITIALIZATION FUNCTION                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0, UIPrefix);
   DeleteVirtualLines();
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| EXPERT TICK FUNCTION                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   PilotEnforceAutoBalance();
   datetime currentD1Open = iTime(_Symbol, PERIOD_D1, 0);

   // Statistik harian hanya berpindah saat candle D1 simbol ini berganti.
   if(currentD1Open > 0 && currentD1Open != lastD1ResetCandleTime)
   {
      lastD1ResetCandleTime = currentD1Open;
      if(isAutoResetD1)
      {
         resetHistoryTime = currentD1Open;
         maxDrawdownToday = 0.0;
         PilotResetStatistics();
         isTargetHitStatus = false;
      }
   }

   // Jika target sudah tercapai pada candle D1 ini, jangan entry lagi.
   if(isTargetHitStatus)
   {
      RefreshDashboardUI();
      return;
   }

   int activeCount = GetActivePositionCount();

   if(isAutoTradingActive && activeCount == 0 && !HasManagedCycle() && !isTargetHitStatus)
   {
      CheckVirtualInitialTrigger();
   }

   if(activeCount > 0)
   {
      // TP/SL diperiksa dahulu agar hedging atau trailing tidak mendahului target basket.
      CheckBasketTargets();

      if(GetActivePositionCount() > 0)
      {
         // Hormati lock trailing yang sudah aktif sebelum level hedge baru
         // sempat mengubah BEP basket pada tick retrace yang sama.
         ManageVirtualTrailingLock();
      }

      if(GetActivePositionCount() > 0)
      {
         // Jika TP atau Trailing aktif, timeout entry tidak boleh menutup basket sebelum target/trailing tercapai.
         if(EntryWindowExpired())
         {
            double basketProfit = GetTotalPositionsProfitInBase();
            if(HTTrailingStartPoints <= 0 && basketProfit > 0.0)
               CloseAllAndReset();
            else
            {
               // Timeout mengakhiri jendela siklus awal, bukan basket yang
               // sedang berjalan: teruskan hedging sampai trailing/TP point menutupnya.
               ManageVirtualHedging();
            }
         }
         else
            ManageVirtualHedging();

         // Periksa lagi setelah hedging mungkin menambah layer, sebelum trailing.
         if(GetActivePositionCount() > 0)
         {
            CheckBasketTargets();
            if(GetActivePositionCount() > 0)
               ManageVirtualTrailingLock();
         }
      }
   }
   else
   {
      ResetVirtualTrailingState();
      virtualHedgingTriggerPrice = 0.0;
   }

   DrawVirtualLines();

   double totalProfit = GetTotalPositionsProfitInBase();
   if(totalProfit < maxDrawdownToday)
   {
      maxDrawdownToday = totalProfit; 
   }

   RefreshDashboardUI();
}

//+------------------------------------------------------------------+
//| KOREKSI PRESISI BASKET SL & TARGET PROFIT                        |
//+------------------------------------------------------------------+
ENUM_TIMEFRAMES EntryIntervalTimeframe()
{
   switch(HTEntryIntervalMinutes)
   {
      case 1: return PERIOD_M1;
      case 2: return PERIOD_M2;
      case 3: return PERIOD_M3;
      case 5: return PERIOD_M5;
      case 10: return PERIOD_M10;
      case 15: return PERIOD_M15;
      case 30: return PERIOD_M30;
      case 60: return PERIOD_H1;
      case 120: return PERIOD_H2;
      case 240: return PERIOD_H4;
      case 360: return PERIOD_H6;
      case 480: return PERIOD_H8;
      case 720: return PERIOD_H12;
      case 1440: return PERIOD_D1;
   }
   return PERIOD_CURRENT;
}

ENUM_TIMEFRAMES EntryTimeoutTimeframe()
{
   switch(HTEntryTimeoutMinutes)
   {
      case 1: return PERIOD_M1;
      case 2: return PERIOD_M2;
      case 3: return PERIOD_M3;
      case 5: return PERIOD_M5;
      case 10: return PERIOD_M10;
      case 15: return PERIOD_M15;
      case 30: return PERIOD_M30;
      case 60: return PERIOD_H1;
      case 120: return PERIOD_H2;
      case 240: return PERIOD_H4;
      case 360: return PERIOD_H6;
      case 480: return PERIOD_H8;
      case 720: return PERIOD_H12;
      case 1440: return PERIOD_D1;
   }
   return PERIOD_CURRENT;
}

void RestoreEntryCycleState()
{
   lastCompletedEntryStateKey = EntryCompletionStateKey();
   lastCompletedEntryBarTime = GlobalVariableCheck(lastCompletedEntryStateKey)
      ? (datetime)GlobalVariableGet(lastCompletedEntryStateKey)
      : 0;

   datetime earliestPositionTime = 0;
   datetime latestPositionTime = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;
      datetime positionTime = (datetime)PositionGetInteger(POSITION_TIME);
      if(earliestPositionTime == 0 || positionTime < earliestPositionTime)
         earliestPositionTime = positionTime;
      if(positionTime > latestPositionTime)
         latestPositionTime = positionTime;
   }
   if(earliestPositionTime == 0) return;

   entryCycleStartTime = earliestPositionTime;
   if(HTEntryIntervalMinutes > 0)
   {
      int intervalShift = iBarShift(_Symbol, EntryIntervalTimeframe(), latestPositionTime, false);
      if(intervalShift >= 0)
      {
         lastEntryBarTime = iTime(_Symbol, EntryIntervalTimeframe(), intervalShift);
         lastEntryIntervalMinutes = HTEntryIntervalMinutes;
      }
   }
}

bool MarketEntryExecuted(const bool requestAccepted)
{
   uint retcode = trade.ResultRetcode();
   return requestAccepted &&
      (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_DONE_PARTIAL) &&
      trade.ResultDeal() > 0;
}

bool EntryIntervalAllows()
{
   if(HTEntryIntervalMinutes <= 0) return true;
   if(lastEntryIntervalMinutes != HTEntryIntervalMinutes)
   {
      lastEntryBarTime = 0;
      lastEntryIntervalMinutes = HTEntryIntervalMinutes;
   }
   ENUM_TIMEFRAMES timeframe = EntryIntervalTimeframe();
   datetime currentBar = iTime(_Symbol, timeframe, 0);
   if(currentBar <= 0) return false;
   string completionStateKey = EntryCompletionStateKey();
   if(completionStateKey != lastCompletedEntryStateKey)
   {
      lastCompletedEntryStateKey = completionStateKey;
      lastCompletedEntryBarTime = GlobalVariableCheck(completionStateKey)
         ? (datetime)GlobalVariableGet(completionStateKey)
         : 0;
   }
   if(currentBar == lastEntryBarTime) return false;
   if(GetActivePositionCount() == 0 && currentBar == lastCompletedEntryBarTime)
      return false;
   return true;
}

string EntryCompletionStateKey()
{
   ulong symbolHash = 0;
   for(int i = 0; i < StringLen(_Symbol); i++)
      symbolHash = (symbolHash * 131 + (ulong)StringGetCharacter(_Symbol, i)) % 1000000007;
   return "HTEC_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) +
      "_" + IntegerToString((long)HTMagicNumber) + "_" + IntegerToString((long)symbolHash) +
      "_" + IntegerToString(HTEntryIntervalMinutes);
}

void MarkEntryCycleCompleted()
{
   if(HTEntryIntervalMinutes <= 0) return;
   datetime currentBar = iTime(_Symbol, EntryIntervalTimeframe(), 0);
   if(currentBar <= 0) return;
   lastCompletedEntryBarTime = currentBar;
   lastCompletedEntryStateKey = EntryCompletionStateKey();
   GlobalVariableSet(lastCompletedEntryStateKey, (double)currentBar);
}

void MarkEntryOpened()
{
   if(entryCycleStartTime == 0)
      entryCycleStartTime = TimeCurrent();
   if(HTEntryIntervalMinutes > 0)
   {
      lastEntryBarTime = iTime(_Symbol, EntryIntervalTimeframe(), 0);
      lastEntryIntervalMinutes = HTEntryIntervalMinutes;
   }
}

bool EntryWindowExpired()
{
   if(HTEntryTimeoutMinutes <= 0 || entryCycleStartTime <= 0) return false;
   ENUM_TIMEFRAMES timeframe = EntryTimeoutTimeframe();
   int entryShift = iBarShift(_Symbol, timeframe, entryCycleStartTime, false);
   if(entryShift < 0) return false;
   datetime candleStart = iTime(_Symbol, timeframe, entryShift);
   if(candleStart <= 0) return false;
   return TimeCurrent() >= candleStart + (datetime)(HTEntryTimeoutMinutes * 60);
}

void CheckBasketTargets()
{
   double openProfitBase = GetTotalPositionsProfitInBase();

   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   bool isCent = IsCentAccount();

   double slLimit     = HTBasketSL_USD;

   if(isCent && StringFind(accCurrency, "USD") >= 0)
   {
      slLimit     *= 100.0;
   }
   else if(!isCent && (StringFind(accCurrency, "USC") >= 0 || StringFind(accCurrency, "Cent") >= 0))
   {
      slLimit     /= 100.0;
   }

   // Basket Stop Loss tetap menggunakan nominal mata uang akun.
   if(HTBasketSL_USD > 0 && openProfitBase <= -MathAbs(slLimit))
   {
      CloseAllAndReset();
      return;
   }
}

//+------------------------------------------------------------------+
//| INISIALISASI TRIGGER VIRTUAL PERTAMA KALI                        |
//+------------------------------------------------------------------+
void CheckVirtualInitialTrigger()
{
   // Entry awal hanya boleh membentuk siklus baru jika siklus lama benar-benar kosong.
   if(isTargetHitStatus || HasManagedCycle()) return;
   string tradingHoursReason = "";
   if(!PilotTradingHoursAllow(tradingHoursReason)) return;

   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   
   if(ask <= 0 || bid <= 0) return;

   if(virtualBuyTriggerPrice == 0.0 || virtualSellTriggerPrice == 0.0)
   {
      virtualBuyTriggerPrice  = NormalizeDouble(ask + HTInitialPendingDistance * point, _Digits);
      virtualSellTriggerPrice = NormalizeDouble(bid - HTInitialPendingDistance * point, _Digits);
   }

   if(ask >= virtualBuyTriggerPrice)
   {
      bool sent = EntryIntervalAllows() && trade.Buy(HTStartLot, _Symbol, ask, 0, 0, HTTradeComment);
      if(MarketEntryExecuted(sent))
      {
         MarkEntryOpened();
         virtualBuyTriggerPrice  = 0.0;
         virtualSellTriggerPrice = 0.0;
      }
   }
   else if(bid <= virtualSellTriggerPrice)
   {
      bool sent = EntryIntervalAllows() && trade.Sell(HTStartLot, _Symbol, bid, 0, 0, HTTradeComment);
      if(MarketEntryExecuted(sent))
      {
         MarkEntryOpened();
         virtualBuyTriggerPrice  = 0.0;
         virtualSellTriggerPrice = 0.0;
      }
   }
}

//+------------------------------------------------------------------+
//| MANAJEMEN HEDGING BERKELANJUTAN                                  |
//+------------------------------------------------------------------+
void ManageVirtualHedging()
{
   if(isTargetHitStatus) return;
   string tradingHoursReason = "";
   if(!PilotTradingHoursAllow(tradingHoursReason)) return;
   string minimumReason = "";
   if(!PilotAutoBalanceAllows(minimumReason)) return;

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   // Jarak hedge adalah point harga; eksekusi tidak ditunda sampai candle entry berikutnya.
   if(point <= 0.0 || ask <= 0.0 || bid <= 0.0 || HTHedgingDistance <= 0) return;

   double lastActiveLot = HTStartLot;
   double lastActivePrice = 0.0;
   ENUM_POSITION_TYPE lastActiveType = POSITION_TYPE_BUY;
   long latestPositionTimeMsc = 0;
   ulong latestPositionTicket = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == HTMagicNumber)
      {
         long positionTimeMsc = PositionGetInteger(POSITION_TIME_MSC);
         if(positionTimeMsc > latestPositionTimeMsc ||
            (positionTimeMsc == latestPositionTimeMsc && ticket > latestPositionTicket))
         {
            latestPositionTimeMsc = positionTimeMsc;
            latestPositionTicket = ticket;
            lastActiveLot = PositionGetDouble(POSITION_VOLUME);
            lastActivePrice = PositionGetDouble(POSITION_PRICE_OPEN);
            lastActiveType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         }
      }
   }

   if(latestPositionTicket == 0 || lastActivePrice <= 0.0)
   {
      virtualHedgingTriggerPrice = 0.0;
      return;
   }

   double nextLot = NormalizeDouble(lastActiveLot * HTLotMultiplier, 2);
   double hedgeDistancePrice = HTHedgingDistance * point;

   // Setiap level dihitung dari fill terbaru dan membuka arah berlawanan.
   if(lastActiveType == POSITION_TYPE_BUY)
   {
      virtualHedgingTriggerPrice = NormalizeDouble(lastActivePrice - hedgeDistancePrice, _Digits);
      if(bid <= virtualHedgingTriggerPrice)
      {
         bool sent = trade.Sell(nextLot, _Symbol, bid, 0, 0, HTTradeComment);
         if(MarketEntryExecuted(sent))
         {
            MarkEntryOpened();
            virtualHedgingTriggerPrice = 0.0;
         }
      }
   }
   else if(lastActiveType == POSITION_TYPE_SELL)
   {
      virtualHedgingTriggerPrice = NormalizeDouble(lastActivePrice + hedgeDistancePrice, _Digits);
      if(ask >= virtualHedgingTriggerPrice)
      {
         bool sent = trade.Buy(nextLot, _Symbol, ask, 0, 0, HTTradeComment);
         if(MarketEntryExecuted(sent))
         {
            MarkEntryOpened();
            virtualHedgingTriggerPrice = 0.0;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| MANAJEMEN TRAILING LOCK VIRTUAL                                  |
//+------------------------------------------------------------------+
double GetBasketPointsFromBEP(double &basketVolume, double &signedOpenNotional, int &positionCount)
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   basketVolume = 0.0;
   signedOpenNotional = 0.0;
   positionCount = 0;
   if(point <= 0.0 || bid <= 0.0 || ask <= 0.0) return 0.0;

   // Satu arah: hasil ini sama dengan jarak point dari harga BEP weighted-average.
   // BUY/SELL campuran: gunakan signed movement per posisi; tidak ada satu BEP
   // harga yang valid untuk kedua arah, jadi hasilnya point basket ternormalisasi lot.
   double weightedPoints = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double volume = PositionGetDouble(POSITION_VOLUME);
      long positionType = PositionGetInteger(POSITION_TYPE);
      if(volume <= 0.0) continue;

      double movement = positionType == POSITION_TYPE_BUY
         ? (bid - openPrice)
         : (openPrice - ask);
      weightedPoints += (movement / point) * volume;
      basketVolume += volume;
      signedOpenNotional += (positionType == POSITION_TYPE_BUY ? 1.0 : -1.0) * openPrice * volume;
      positionCount++;
   }
   if(basketVolume <= 0.0) return 0.0;
   return weightedPoints / basketVolume;
}

void ResetVirtualTrailingState()
{
   virtualTrailingPeakPoints = 0.0;
   virtualTrailingActive = false;
   virtualTrailingPositionCount = 0;
   virtualTrailingBasketVolume = 0.0;
   virtualTrailingSignedOpenNotional = 0.0;
}

void ManageVirtualTrailingLock()
{
   if(GetActivePositionCount() <= 0)
   {
      ResetVirtualTrailingState();
      return;
   }

   if(HTTrailingStartPoints <= 0)
   {
      ResetVirtualTrailingState();
      return;
   }

   double basketVolume = 0.0;
   double signedOpenNotional = 0.0;
   int positionCount = 0;
   double basketPoints = GetBasketPointsFromBEP(basketVolume, signedOpenNotional, positionCount);
   if(basketVolume <= 0.0 || positionCount <= 0) return;

   double volumeTolerance = MathMax(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP) * 0.1, 0.00000001);
   double notionalTolerance = MathMax(SymbolInfoDouble(_Symbol, SYMBOL_POINT) * basketVolume * 0.1, 0.00000001);
   bool basketChanged = positionCount != virtualTrailingPositionCount ||
      MathAbs(basketVolume - virtualTrailingBasketVolume) > volumeTolerance ||
      MathAbs(signedOpenNotional - virtualTrailingSignedOpenNotional) > notionalTolerance;
   if(basketChanged)
   {
      virtualTrailingPositionCount = positionCount;
      virtualTrailingBasketVolume = basketVolume;
      virtualTrailingSignedOpenNotional = signedOpenNotional;
      virtualTrailingActive = false;
      virtualTrailingPeakPoints = basketPoints;
   }

   if(!virtualTrailingActive && basketPoints >= HTTrailingStartPoints)
   {
      virtualTrailingActive = true;
      virtualTrailingPeakPoints = basketPoints;
   }
   if(!virtualTrailingActive) return;

   if(basketPoints > virtualTrailingPeakPoints)
      virtualTrailingPeakPoints = basketPoints;

   if(HTTrailingLockPoints <= 0)
   {
      // Lock 0 berarti TP langsung di ambang point dari BEP.
      if(basketPoints >= HTTrailingStartPoints) CloseAllAndReset();
      return;
   }

   // Tutup basket setelah retrace point dari puncak basket sejak trailing aktif.
   double lockedPoints = virtualTrailingPeakPoints - HTTrailingLockPoints;
   if(basketPoints <= lockedPoints)
      CloseAllAndReset();
}

//+------------------------------------------------------------------+
//| PENGGAMBARAN GARIS VIRTUAL DI CHART                              |
//+------------------------------------------------------------------+
void DrawHLine(string name, double price, color clr, ENUM_LINE_STYLE style)
{
   string objName = LinePrefix + name;
   if(ObjectFind(0, objName) < 0)
   {
      ObjectCreate(0, objName, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, objName, OBJPROP_STYLE, style);
      ObjectSetInteger(0, objName, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, objName, OBJPROP_BACK, true);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
   }
   else
   {
      ObjectSetDouble(0, objName, OBJPROP_PRICE, price);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
   }
}

void DrawVirtualLines()
{
   if(GetActivePositionCount() == 0)
   {
      if(virtualBuyTriggerPrice > 0) DrawHLine("BuyTrigger", virtualBuyTriggerPrice, clrDodgerBlue, STYLE_DOT);
      if(virtualSellTriggerPrice > 0) DrawHLine("SellTrigger", virtualSellTriggerPrice, clrCrimson, STYLE_DOT);
      ObjectDelete(0, LinePrefix + "HedgingTrigger");
      ObjectDelete(0, LinePrefix + "TrailingLock");
   }
   else
   {
      ObjectDelete(0, LinePrefix + "BuyTrigger");
      ObjectDelete(0, LinePrefix + "SellTrigger");

      if(virtualHedgingTriggerPrice > 0)
      {
         DrawHLine("HedgingTrigger", virtualHedgingTriggerPrice, clrOrange, STYLE_DASH);
      }

      ObjectDelete(0, LinePrefix + "TrailingLock");
   }
   ChartRedraw(0);
}

void DeleteVirtualLines()
{
   ObjectsDeleteAll(0, LinePrefix);
}

//+------------------------------------------------------------------+
//| FUNGSI ASYNC CLOSE UNTUK EKSEKUSI SERENTAK (BULK)                |
//+------------------------------------------------------------------+
void ClosePositionBulk(ulong ticket)
{
   if(PositionSelectByTicket(ticket))
   {
      MqlTradeRequest request;
      MqlTradeResult  result;
      
      // Menggunakan ZeroMemory untuk inisialisasi yang aman
      ZeroMemory(request);
      ZeroMemory(result);

      request.action       = TRADE_ACTION_DEAL;
      request.position     = ticket;
      request.symbol       = PositionGetString(POSITION_SYMBOL);
      request.volume       = PositionGetDouble(POSITION_VOLUME);
      request.deviation    = 50; 
      request.magic        = PositionGetInteger(POSITION_MAGIC);
      request.type_filling = (ENUM_ORDER_TYPE_FILLING)globalFillingMode;

      ENUM_POSITION_TYPE pType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(pType == POSITION_TYPE_BUY)
      {
         request.price = SymbolInfoDouble(request.symbol, SYMBOL_BID);
         request.type  = ORDER_TYPE_SELL;
      }
      else if(pType == POSITION_TYPE_SELL)
      {
         request.price = SymbolInfoDouble(request.symbol, SYMBOL_ASK);
         request.type  = ORDER_TYPE_BUY;
      }

      // Mengirimkan perintah close asinkron dan mengecek statusnya
      bool async_sent = OrderSendAsync(request, result);

      if(!async_sent)
      {
         int asyncError = GetLastError();
         Print("Gagal OrderSendAsync Bulk Close. Ticket: ", ticket,
               " Error: ", asyncError, ". Mencoba OrderSend sinkron.");
         ZeroMemory(result);
         ResetLastError();
         bool sync_sent = OrderSend(request, result);
         if(!sync_sent ||
            (result.retcode != TRADE_RETCODE_DONE &&
             result.retcode != TRADE_RETCODE_DONE_PARTIAL))
         {
            PrintFormat("Gagal OrderSend sinkron Bulk Close. Ticket=%I64u retcode=%u error=%d",
               ticket, result.retcode, GetLastError());
         }
      }
   }
}

//+------------------------------------------------------------------+
//| TUTUP SEMUA POSISI/PENDING ORDER, LALU MULAI SIKLUS BARU          |
//+------------------------------------------------------------------+
void DeleteOrderBulk(ulong ticket)
{
   if(!OrderSelect(ticket)) return;

   MqlTradeRequest request;
   MqlTradeResult  result;
   ZeroMemory(request);
   ZeroMemory(result);

   request.action       = TRADE_ACTION_REMOVE;
   request.order        = ticket;
   request.symbol       = OrderGetString(ORDER_SYMBOL);
   request.magic        = (ulong)OrderGetInteger(ORDER_MAGIC);
   request.type_filling = (ENUM_ORDER_TYPE_FILLING)globalFillingMode;

   if(!OrderSendAsync(request, result))
      Print("Gagal OrderSendAsync Bulk Delete. Ticket: ", ticket, " Error: ", GetLastError());
}

bool CloseAllAndReset()
{
   // Kirim semua request close dalam satu batch terlebih dahulu. Jangan
   // menunggu satu posisi selesai sebelum request posisi berikutnya dikirim.
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;
      ClosePositionBulk(ticket);
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket)) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol ||
         (ulong)OrderGetInteger(ORDER_MAGIC) != HTMagicNumber) continue;
      DeleteOrderBulk(ticket);
   }

   // Request async bisa selesai setelah fungsi kembali. Tunggu sebentar, lalu
   // kirim ulang hanya item yang masih tersisa sebagai batch baru.
   for(int attempt = 0; attempt < 10; attempt++)
   {
      Sleep(100);

      bool managedOrderRemains = false;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket > 0 && OrderSelect(ticket) &&
            OrderGetString(ORDER_SYMBOL) == _Symbol &&
            (ulong)OrderGetInteger(ORDER_MAGIC) == HTMagicNumber)
         {
            managedOrderRemains = true;
            DeleteOrderBulk(ticket);
         }
      }
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;
         ClosePositionBulk(ticket);
      }

      if(GetActivePositionCount() == 0 && !managedOrderRemains)
      {
         bool orderStillRemains = false;
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            ulong ticket = OrderGetTicket(i);
            if(ticket > 0 && OrderSelect(ticket) &&
               OrderGetString(ORDER_SYMBOL) == _Symbol &&
               (ulong)OrderGetInteger(ORDER_MAGIC) == HTMagicNumber)
            {
               orderStillRemains = true;
               break;
            }
         }
         if(!orderStillRemains) break;
      }
   }

   if(GetActivePositionCount() > 0)
   {
      Print("HedgingTrap Close All dibatalkan: masih ada posisi lama yang belum tertutup.");
      return false;
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0 && OrderSelect(ticket) &&
         OrderGetString(ORDER_SYMBOL) == _Symbol &&
         (ulong)OrderGetInteger(ORDER_MAGIC) == HTMagicNumber)
      {
         Print("HedgingTrap Close All dibatalkan: masih ada pending order lama.");
         return false;
      }
   }

   virtualBuyTriggerPrice     = 0.0;
   virtualSellTriggerPrice    = 0.0;
   virtualHedgingTriggerPrice = 0.0;
   ResetVirtualTrailingState();
   entryCycleStartTime          = 0;
   lastEntryBarTime             = 0;
   // TP/trailing, timeout, SL, dan penutupan basket lain semuanya mengakhiri
   // satu siklus. Jangan mulai siklus kedua pada candle Entry tiap yang sama.
   MarkEntryCycleCompleted();
   DeleteVirtualLines();
   return true;
}

void ClosePositionsByDirection(ENUM_POSITION_TYPE posType)
{
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == HTMagicNumber)
      {
         if(PositionGetInteger(POSITION_TYPE) == posType)
         {
            ClosePositionBulk(ticket); // Eksekusi serentak
         }
      }
   }
   ResetVirtualTrailingState();
   virtualHedgingTriggerPrice = 0.0;
}

//+------------------------------------------------------------------+
//| EVENT HANDLER PANEL INTERACTION                                  |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK) {
      if(sparam == UIPrefix + "BtnAuto") {
         string reason = "";
         if(!PilotTryEnableAuto(reason)) Print("MT5 Pilot: AUTO lokal ditolak. ", reason);
      }
      else if(sparam == UIPrefix + "BtnManual") { PilotUserSelectedAuto = false; isAutoTradingActive = false; PilotModeSynced = true; }
      else if(sparam == UIPrefix + "BtnSell")
      {
         string result = "";
         PilotOpenMarketOrder(false, result);
         Print("MT5 Pilot: ", result);
      }
      else if(sparam == UIPrefix + "BtnBuy")
      {
         string result = "";
         PilotOpenMarketOrder(true, result);
         Print("MT5 Pilot: ", result);
      }
      else if(sparam == UIPrefix + "BtnUsd") CurrentCurrencyMode = 0;
      else if(sparam == UIPrefix + "BtnCent") CurrentCurrencyMode = 1;
      else if(sparam == UIPrefix + "BtnIdr") CurrentCurrencyMode = 2;
      else if(sparam == UIPrefix + "BtnCloseAll") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         CloseAllAndReset();
      }
      else if(sparam == UIPrefix + "BtnCloseProfit")
      {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         string result = "";
         PilotCloseProfitablePositions(result);
         Print("MT5 Pilot: ", result);
      }
      else if(sparam == UIPrefix + "BtnCloseSell") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         ClosePositionsByDirection(POSITION_TYPE_SELL);
      }
      else if(sparam == UIPrefix + "BtnCloseBuy") {
         PilotUserSelectedAuto = false;
         isAutoTradingActive = false;
         PilotModeSynced = true;
         ClosePositionsByDirection(POSITION_TYPE_BUY);
      }
      else if(sparam == UIPrefix + "BtnReset") 
      {
         resetHistoryTime = TimeCurrent();
         maxDrawdownToday = 0.0;
         isTargetHitStatus = false;
      }
      
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      RefreshDashboardUI();
   }
}

void OnTimer()
{
   PilotOnTimer();
}

//+------------------------------------------------------------------+
//| FORMATTING & ACCOUNT UTILITIES                                   |
//+------------------------------------------------------------------+
bool IsCentAccount()
{
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   string symbol = _Symbol;
   
   if(StringFind(accCurrency, "USC") >= 0 || StringFind(accCurrency, "IDC") >= 0 || StringFind(accCurrency, "IDR") >= 0 || StringFind(accCurrency, "Cent") >= 0 ||
      StringFind(accCurrency, "cent") >= 0 || StringFind(symbol, ".sc") >= 0 || StringFind(symbol, "USC") >= 0) {
      return true;
   }
   return false;
}

string FormatNumberWithThousands(double value, int decimals)
{
   if(!MathIsValidNumber(value)) return "-";
   int safeDecimals = (int)MathMax(0, MathMin(decimals, 8));
   string formatted = DoubleToString(MathAbs(value), safeDecimals);
   int decimalPoint = StringFind(formatted, ".");
   string whole = decimalPoint >= 0 ? StringSubstr(formatted, 0, decimalPoint) : formatted;
   string fraction = decimalPoint >= 0 ? StringSubstr(formatted, decimalPoint + 1) : "";
   while(StringLen(fraction) > 0 && StringGetCharacter(fraction, StringLen(fraction) - 1) == '0')
      fraction = StringSubstr(fraction, 0, StringLen(fraction) - 1);

   string grouped = "";
   int wholeLength = StringLen(whole);
   for(int i = 0; i < wholeLength; i++)
   {
      if(i > 0 && (wholeLength - i) % 3 == 0) grouped += ".";
      grouped += StringSubstr(whole, i, 1);
   }
   if(fraction != "") grouped += "," + fraction;
   if(value < 0) grouped = "-" + grouped;
   return grouped;
}

string FormatCurrency(double amountBase)
{
   if(CurrentCurrencyMode == 1)
   {
      double uscVal = IsCentAccount() ? amountBase : (amountBase * 100.0);
      return FormatNumberWithThousands(uscVal, 2) + " USC";
   }
   else if(CurrentCurrencyMode == 2)
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return FormatNumberWithThousands(usdVal * InpUsdToIdr, 0) + " IDR";
   }
   else
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return FormatNumberWithThousands(usdVal, 2) + " USD";
   }
}

double GetTotalPositionsProfitInBase()
{
   double rawProfit = 0.0;
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if (PositionGetString(POSITION_SYMBOL) == _Symbol &&
          (ulong)PositionGetInteger(POSITION_MAGIC) == HTMagicNumber)
      {
         rawProfit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      }
   }
   return rawProfit;
}

double GetClosedProfitInBase()
{
   double closedProfit = 0.0;
   if(!HistorySelect(resetHistoryTime, TimeCurrent() + 86400)) return 0.0;
   
   int totalDeals = HistoryDealsTotal();
   for(int i = 0; i < totalDeals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket > 0)
      {
         if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) == _Symbol &&
            HistoryDealGetInteger(dealTicket, DEAL_MAGIC) == HTMagicNumber)
         {
            long entry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
            if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
            {
               closedProfit += HistoryDealGetDouble(dealTicket, DEAL_PROFIT) + 
                              HistoryDealGetDouble(dealTicket, DEAL_SWAP) + 
                              HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
            }
         }
      }
   }
   return closedProfit;
}

int GetActivePositionCount()
{
   int count = 0;
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == HTMagicNumber) count++;
   }
   return count;
}

bool HasManagedCycle()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == HTMagicNumber)
         return true;
   }

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0 && OrderSelect(ticket) && OrderGetString(ORDER_SYMBOL) == _Symbol &&
         (ulong)OrderGetInteger(ORDER_MAGIC) == HTMagicNumber)
         return true;
   }

   return false;
}

//+------------------------------------------------------------------+
//| PANEL GUI CREATION & BUILDER                                     |
//+------------------------------------------------------------------+
void CreateUIButton(string name, string text, int x, int y, int xSize, int ySize, color bgColor, color txtColor=clrWhite, int fontSize=9)
{
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, fullName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, fullName, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, fullName, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, fullName, OBJPROP_XSIZE, xSize);
      ObjectSetInteger(0, fullName, OBJPROP_YSIZE, ySize);
      ObjectSetString(0, fullName, OBJPROP_TEXT, text);
      ObjectSetInteger(0, fullName, OBJPROP_BGCOLOR, bgColor);
      ObjectSetInteger(0, fullName, OBJPROP_COLOR, txtColor);
      ObjectSetInteger(0, fullName, OBJPROP_FONTSIZE, fontSize);
      ObjectSetString(0, fullName, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, fullName, OBJPROP_BACK, false);
      ObjectSetInteger(0, fullName, OBJPROP_SELECTABLE, false);
   }
}

void CreateUILabel(string name, string text, int x, int y, color txtColor, int fontSize=9, bool bold=false)
{
   string fullName = UIPrefix + name;
   if(ObjectFind(0, fullName) < 0) {
      ObjectCreate(0, fullName, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, fullName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, fullName, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, fullName, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, fullName, OBJPROP_TEXT, text);
      ObjectSetInteger(0, fullName, OBJPROP_COLOR, txtColor);
      ObjectSetInteger(0, fullName, OBJPROP_FONTSIZE, fontSize);
      ObjectSetString(0, fullName, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
      ObjectSetInteger(0, fullName, OBJPROP_BACK, false);
      ObjectSetInteger(0, fullName, OBJPROP_SELECTABLE, false);
   }
}

void UpdateCurrencyButtonsUI()
{
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 0 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnUsd", OBJPROP_COLOR, (CurrentCurrencyMode == 0 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 1 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnCent", OBJPROP_COLOR, (CurrentCurrencyMode == 1 ? clrBlack : clrWhite));

   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_BGCOLOR, (CurrentCurrencyMode == 2 ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnIdr", OBJPROP_COLOR, (CurrentCurrencyMode == 2 ? clrBlack : clrWhite));
}

void CreateDashboard()
{
   string bgName = UIPrefix + "BgPanel";
   
   if(ObjectFind(0, bgName) < 0) {
      ObjectCreate(0, bgName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, 250); 
      ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, 15);  
      ObjectSetInteger(0, bgName, OBJPROP_XSIZE, 310);     
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 345);
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack); 
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDarkGray); 
      ObjectSetInteger(0, bgName, OBJPROP_STATE, false);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, bgName, OBJPROP_TEXT, ""); 
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false); 
   }

   CreateUILabel("Header", "****HedgingTrap****", 240, 16, clrLime, 18, true);

   CreateUIButton("BtnManual", "MANUAL", 240, 50, 105, 22, (!PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 12);
   CreateUIButton("BtnAuto", "AUTO", 115, 50, 105, 22, (PilotUserSelectedAuto ? clrLime : clrGray), clrWhite, 12);

   CreateUIButton("BtnSell", "SELL", 240, 76, 105, 25, C'150,0,0', clrWhite, 12);
   CreateUIButton("BtnBuy", "BUY", 115, 76, 105, 25, C'0,0,150', clrWhite, 12);

   CreateUIButton("BtnCloseSell", "CLOSE SELL", 240, 107, 105, 25, C'150,0,0', clrWhite, 12);
   CreateUIButton("BtnCloseBuy", "CLOSE BUY", 115, 107, 105, 25, C'0,0,150', clrWhite, 12);

   CreateUIButton("BtnCloseProfit", "CLOSE PROFIT", 240, 138, 105, 26, C'0,120,0', clrWhite, 11);
   CreateUIButton("BtnCloseAll", "CLOSE ALL", 115, 138, 105, 26, C'0,120,0', clrWhite, 12);

   CreateUIButton("BtnUsd", "USD", 240, 170, 68, 22, clrLime, clrBlack, 12);
   CreateUIButton("BtnIdr", "IDR", 160, 170, 68, 22, clrGray, clrWhite, 12);
   CreateUIButton("BtnCent", "CENT", 80, 170, 68, 22, clrGray, clrWhite, 12);

   CreateUILabel("BasketSLSet", "SL: 0", 235, 198, clrOrange, 10, true);
   CreateUILabel("TargetProfitSet", "TP/Trail: 1250 pt | Lock: 250 pt", 235, 214, clrLime, 10, true);
   CreateUILabel("PendingOrders", "Posisi Aktiv: 0", 235, 230, clrWhite, 10, true);
   CreateUILabel("MaxFloat", "Max DD: 0", 235, 246, clrDeepSkyBlue, 11, true);
   CreateUILabel("Running", "Running: 0", 235, 266, clrLime, 11, true);
   CreateUILabel("Profit", "Closed Profit: 0", 235, 286, clrLime, 12, true);
   
   // Label Status (Warna Putih)
   CreateUILabel("StatusText", "Status: Running", 235, 306, clrWhite, 11, true);

   CreateUIButton("BtnReset", "RESET HISTORY PROFIT", 235, 326, 220, 24, clrBlue, clrWhite, 12);

   UpdateCurrencyButtonsUI();
}

int PilotNormalizeInterval(const int value)
{
   if(value == 500 || value == 1000 || value == 2000) return value;
   return 1000;
}

string PilotIntervalInputKey()
{
   string tokenHint = StringSubstr(PilotConnectionToken, 0, (int)MathMin(8, StringLen(PilotConnectionToken)));
   StringReplace(tokenHint, "-", "X");
   StringReplace(tokenHint, "_", "Y");
   return "MTPH_I_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + tokenHint;
}

bool PilotIntervalsChanged()
{
   string key = PilotIntervalInputKey();
   if(!GlobalVariableCheck(key + "_T") || !GlobalVariableCheck(key + "_P")) return true;
   return (int)GlobalVariableGet(key + "_T") != PilotNormalizeInterval(InputPengirimanInfoKePilotMs) ||
      (int)GlobalVariableGet(key + "_P") != PilotNormalizeInterval(InputPengecekanPerintahPilotMs);
}

void PilotRememberIntervals()
{
   string key = PilotIntervalInputKey();
   GlobalVariableSet(key + "_T", (double)PilotNormalizeInterval(InputPengirimanInfoKePilotMs));
   GlobalVariableSet(key + "_P", (double)PilotNormalizeInterval(InputPengecekanPerintahPilotMs));
   GlobalVariablesFlush();
}

void PilotOnTimer()
{
   if(!PilotRemoteActive || MQLInfoInteger(MQL_TESTER)) return;
   // Send changed MT5 inputs before polling commands so an older queued Pilot
   // config cannot overwrite the user's newly edited EA parameters.
   if(PilotLocalInputsPending)
   {
      uint pendingNow = GetTickCount();
      if(pendingNow - LastPilotTelemetryAt >= (uint)PilotTelemetryIntervalMs)
      {
         LastPilotTelemetryAt = pendingNow;
         PilotSendTelemetry();
      }
      return;
   }
   uint now = GetTickCount();
   bool pollAttempted = false;
   if(!PilotModeSynced && now - LastPilotPollAt >= (uint)PilotPollingIntervalMs) {
      LastPilotPollAt = now;
      PilotPollCommands();
      pollAttempted = true;
   }
   now = GetTickCount();
   if(now - LastPilotTelemetryAt >= (uint)PilotTelemetryIntervalMs) {
      LastPilotTelemetryAt = now;
      PilotSendTelemetry();
   }
   now = GetTickCount();
   if(!pollAttempted && now - LastPilotPollAt >= (uint)PilotPollingIntervalMs) {
      LastPilotPollAt = now;
      PilotPollCommands();
   }
}

bool PilotAutoBalanceAllows(string &reason)
{
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   StringToUpper(currency);
   bool cent = IsCentAccount();
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   bool supportedCent = StringFind(currency, "USC") >= 0 || StringFind(currency, "CENT") >= 0 || currency == "IDC" || (currency == "IDR" && cent);
   if(currency == "USD" && cent) {
      reason = "Mata uang USD bertentangan dengan deteksi akun cent.";
      return false;
   }
   if(!supportedCent && !(currency == "USD" && !cent)) {
      reason = "AUTO hanya diizinkan untuk akun USD atau USC/IDC yang terdeteksi dengan benar.";
      return false;
   }
   if(!MathIsValidNumber(balance) || !MathIsValidNumber(equity) || balance <= 0.0 || equity <= 0.0) {
      reason = "Saldo/equity tidak valid; entry AUTO ditahan.";
      return false;
   }
   reason = "";
   return true;
}

string PilotNumberJson(const double value, const int decimals)
{
   return MathIsValidNumber(value) ? DoubleToString(value, decimals) : "0";
}

void PilotUpdateEffectiveMode()
{
   string reason = "";
   isAutoTradingActive = PilotUserSelectedAuto && !PilotAutoSafetyBlocked && !isTargetHitStatus && PilotAutoBalanceAllows(reason);
}

void PilotSampleAutoSafety()
{
   string reason = "";
   if(PilotAutoBalanceAllows(reason)) {
      PilotAutoSafetyFailureCount = 0;
      PilotAutoSafetyBlocked = false;
   } else {
      PilotAutoSafetyFailureCount++;
      if(PilotAutoSafetyFailureCount >= PILOT_AUTO_SAFETY_FAILURE_THRESHOLD) {
         PilotAutoSafetyBlocked = true;
         if(GetActivePositionCount() == 0) {
            virtualBuyTriggerPrice = 0.0;
            virtualSellTriggerPrice = 0.0;
            DeleteVirtualLines();
         }
      }
   }
   PilotUpdateEffectiveMode();
}

void PilotApplyServerMode(const string response)
{
   string mode = PilotJsonString(response, "eaMode");
   string status = PilotJsonString(response, "autoSafetyStatus");
   int failures = (int)PilotJsonNumber(response, "autoSafetyFailureCount", PilotAutoSafetyFailureCount);
   if(mode == "auto" || mode == "manual") PilotUserSelectedAuto = (mode == "auto");
   if(failures >= 0) PilotAutoSafetyFailureCount = failures;
   if(status == "healthy") PilotAutoSafetyBlocked = false;
   else if(status == "blocked") PilotAutoSafetyBlocked = true;
   PilotUpdateEffectiveMode();
}

bool PilotTryEnableAuto(string &reason)
{
   PilotUserSelectedAuto = true;
   PilotModeSynced = true;
   PilotUpdateEffectiveMode();
   if(!isAutoTradingActive) {
      if(isTargetHitStatus) reason = "AUTO dipilih, tetapi target harian tercapai.";
      else if(PilotAutoSafetyBlocked) reason = "AUTO dipilih tetapi dikunci pengaman; menunggu sampel sehat.";
      else PilotAutoBalanceAllows(reason);
      return true;
   }
   reason = "";
   return true;
}

void PilotEnforceAutoBalance()
{
   bool wasActive = isAutoTradingActive;
   PilotUpdateEffectiveMode();
   if(wasActive != isAutoTradingActive) RefreshDashboardUI();
}

int PilotHttp(const string method, const string route, const string body, string &response)
{
   if(StringLen(PilotConnectionToken) < 40 || StringLen(PilotConnectionToken) > 128) {
      PrintFormat("MT5 Pilot: token tidak valid setelah trim (panjang %d; harus 40-128 karakter).", StringLen(PilotConnectionToken));
      return -1;
   }
   char data[];
   if(body != "") {
      int copied = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
      if(copied > 0) ArrayResize(data, copied - 1);
   }
   char result[];
   string resultHeaders;
   string headers = "Content-Type: application/json\r\nAuthorization: Bearer " + PilotConnectionToken + "\r\n";
   ResetLastError();
   int code = WebRequest(method, PilotApiBaseUrl + route, headers, 3000, data, result, resultHeaders);
   response = CharArrayToString(result, 0, -1, CP_UTF8);
   if(code < 0) {
      int err = GetLastError();
      if(err == 4014)
         Print("MT5 Pilot: WebRequest diblokir. Tambahkan URL persis https://personal-database.my.id ke Tools > Options > Expert Advisors > Allow WebRequest for listed URL.");
      else
         PrintFormat("MT5 Pilot: WebRequest gagal, error=%d, route=%s.", err, route);
   }
   return code;
}

string PilotJsonEscape(const string value)
{
   string out = "";
   for(int i = 0; i < StringLen(value); i++) {
      ushort c = (ushort)StringGetCharacter(value, i);
      if(c == 34) out += "\\\"";
      else if(c == 92) out += "\\\\";
      else if(c == 10) out += "\\n";
      else if(c == 13) out += "\\r";
      else if(c == 9) out += "\\t";
      else if(c >= 32) out += ShortToString(c);
   }
   return out;
}

string PilotJsonString(const string json, const string key)
{
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return "";
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return "";
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9 || StringGetCharacter(json, p) == 10 || StringGetCharacter(json, p) == 13)) p++;
   if(p >= StringLen(json) || StringGetCharacter(json, p) != 34) return "";
   p++;
   string value = "";
   bool escaped = false;
   for(int i = p; i < StringLen(json); i++) {
      ushort c = (ushort)StringGetCharacter(json, i);
      if(escaped) {
         if(c == 34 || c == 92 || c == 47) value += ShortToString(c);
         else if(c == 110) value += "\n";
         else if(c == 114) value += "\r";
         else if(c == 116) value += "\t";
         escaped = false;
      } else if(c == 92) escaped = true;
      else if(c == 34) return value;
      else value += ShortToString(c);
   }
   return "";
}

double PilotJsonNumber(const string json, const string key, const double fallback)
{
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return fallback;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return fallback;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9)) p++;
   int end = StringFind(json, ",", p);
   if(end < 0) end = StringFind(json, "}", p);
   if(end < 0) return fallback;
   return StringToDouble(StringSubstr(json, p, end - p));
}

string PilotJsonObject(const string json, const string key)
{
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return "";
   p = StringFind(json, "{", p + StringLen(needle));
   if(p < 0) return "";

   int depth = 0;
   bool inString = false;
   bool escaped = false;
   for(int i = p; i < StringLen(json); i++) {
      ushort c = (ushort)StringGetCharacter(json, i);
      if(inString) {
         if(escaped) escaped = false;
         else if(c == 92) escaped = true;
         else if(c == 34) inString = false;
         continue;
      }
      if(c == 34) inString = true;
      else if(c == 123) depth++;
      else if(c == 125) {
         depth--;
         if(depth == 0) return StringSubstr(json, p, i - p + 1);
      }
   }
   return "";
}

bool PilotJsonBool(const string json, const string key, const bool fallback)
{
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return fallback;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return fallback;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9)) p++;
   if(StringSubstr(json, p, 4) == "true") return true;
   if(StringSubstr(json, p, 5) == "false") return false;
   return fallback;
}

bool PilotJsonHasKey(const string json, const string key)
{
   return StringFind(json, "\"" + key + "\"") >= 0;
}

bool PilotJsonBoolStrict(const string json, const string key, bool &value)
{
   string needle = "\"" + key + "\"";
   int p = StringFind(json, needle);
   if(p < 0) return false;
   p = StringFind(json, ":", p + StringLen(needle));
   if(p < 0) return false;
   p++;
   while(p < StringLen(json) && (StringGetCharacter(json, p) == 32 || StringGetCharacter(json, p) == 9 ||
         StringGetCharacter(json, p) == 10 || StringGetCharacter(json, p) == 13)) p++;
   string token = "";
   if(StringSubstr(json, p, 4) == "true") token = "true";
   else if(StringSubstr(json, p, 5) == "false") token = "false";
   else return false;
   int end = p + StringLen(token);
   while(end < StringLen(json) && (StringGetCharacter(json, end) == 32 || StringGetCharacter(json, end) == 9 ||
         StringGetCharacter(json, end) == 10 || StringGetCharacter(json, end) == 13)) end++;
   if(end < StringLen(json) && StringGetCharacter(json, end) != ',' && StringGetCharacter(json, end) != '}' && StringGetCharacter(json, end) != ']')
      return false;
   value = (token == "true");
   return true;
}

bool PilotParseTime(const string value, int &minutes)
{
   if(StringLen(value) != 5 || StringGetCharacter(value, 2) != ':') return false;
   for(int i = 0; i < 5; i++) {
      if(i == 2) continue;
      ushort c = (ushort)StringGetCharacter(value, i);
      if(c < '0' || c > '9') return false;
   }
   int hour = (int)StringToInteger(StringSubstr(value, 0, 2));
   int minute = (int)StringToInteger(StringSubstr(value, 3, 2));
   if(hour < 0 || hour > 23 || minute < 0 || minute > 59) return false;
   minutes = hour * 60 + minute;
   return true;
}

bool PilotTradingHoursAllow(string &reason)
{
   reason = "";
   if(!HTJamTrading) return true;
   int startMinute = 0;
   int endMinute = 0;
   if(!PilotParseTime(HTJamMulai, startMinute) || !PilotParseTime(HTJamSelesai, endMinute)) {
      reason = "Entry diblokir: konfigurasi jam trading tidak valid (gunakan HH:MM).";
      return false;
   }
   if(startMinute == endMinute) return true;
   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   int currentMinute = now.hour * 60 + now.min;
   bool allowed = startMinute < endMinute ?
      (currentMinute >= startMinute && currentMinute < endMinute) :
      (currentMinute >= startMinute || currentMinute < endMinute);
   if(!allowed)
      reason = "Entry diblokir: di luar jam trading broker " + HTJamMulai + "-" + HTJamSelesai + ".";
   return allowed;
}

string PilotConfigJson()
{
   return "{\"TradeComment\":\"" + PilotJsonEscape(HTTradeComment) + "\",\"MagicNumber\":" + IntegerToString((int)HTMagicNumber) +
      ",\"InitialPendingDistance\":" + IntegerToString(HTInitialPendingDistance) +
      ",\"StartLot\":" + DoubleToString(HTStartLot, 8) +
      ",\"LotMultiplier\":" + DoubleToString(HTLotMultiplier, 8) +
      ",\"HedgingDistance\":" + IntegerToString(HTHedgingDistance) +
         ",\"EntryIntervalMinutes\":" + IntegerToString(HTEntryIntervalMinutes) +
         ",\"EntryTimeoutMinutes\":" + IntegerToString(HTEntryTimeoutMinutes) +
      ",\"TrailingStartPoints\":" + IntegerToString(HTTrailingStartPoints) +
      ",\"TrailingLockPoints\":" + IntegerToString(HTTrailingLockPoints) +
      ",\"BasketSL_USD\":" + DoubleToString(HTBasketSL_USD, 8) +
      ",\"DisplayCurrency\":" + IntegerToString(CurrentCurrencyMode) +
      ",\"USDIDRRate\":" + DoubleToString(HTUSDIDRRate, 8) +
      ",\"JamTrading\":" + (HTJamTrading ? "true" : "false") +
      ",\"JamMulai\":\"" + PilotJsonEscape(HTJamMulai) +
      "\",\"JamSelesai\":\"" + PilotJsonEscape(HTJamSelesai) + "\"}";
}
string PilotConfigStateFile()
{
   string suffix = StringSubstr(PilotConnectionToken, MathMax(0, StringLen(PilotConnectionToken) - 8));
   if(suffix == "") suffix = "LOCAL";
   return "HedgingTrapPilot_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + suffix + ".json";
}
void PilotSaveConfigState()
{
   if(!PilotRemoteActive || MQLInfoInteger(MQL_TESTER)) return;
   int handle = FileOpen(PilotConfigStateFile(), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(handle == INVALID_HANDLE) return;
   string state = PilotConfigJson();
   if(PilotInputConfigSnapshot != "" && StringLen(state) > 1)
      state = StringSubstr(state, 0, StringLen(state) - 1) +
         ",\"PilotInputSnapshot\":" + PilotInputConfigSnapshot + "}";
   FileWriteString(handle, state); FileFlush(handle); FileClose(handle);
}
void PilotRestoreConfigState()
{
   if(!PilotRemoteActive || MQLInfoInteger(MQL_TESTER)) return;
   int handle = FileOpen(PilotConfigStateFile(), FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(handle == INVALID_HANDLE)
   {
      PilotLocalInputsPending = true;
      return;
   }
   string state = FileReadString(handle); FileClose(handle);
   if(state == "")
   {
      PilotLocalInputsPending = true;
      return;
   }
   string savedInputSnapshot = PilotJsonObject(state, "PilotInputSnapshot");
   if(savedInputSnapshot == "" || savedInputSnapshot != PilotInputConfigSnapshot)
   {
      // The terminal inputs changed (or this is an older state file). Keep the
      // current EA inputs and persist them instead of silently restoring stale values.
      PilotLocalInputsPending = true;
      PilotSaveConfigState();
      Print("MT5 Pilot: input EA HedgingTrap berubah; memakai nilai input terbaru untuk sinkronisasi telemetry.");
      return;
   }
   PilotApplyConfig(state);
}
bool PilotApplyConfig(const string json)
{
   bool jamTrading = HTJamTrading;
   string jamMulai = HTJamMulai;
   string jamSelesai = HTJamSelesai;
   bool hasJamTrading = PilotJsonHasKey(json, "JamTrading");
   bool hasJamMulai = PilotJsonHasKey(json, "JamMulai");
   bool hasJamSelesai = PilotJsonHasKey(json, "JamSelesai");
   if(hasJamTrading && !PilotJsonBoolStrict(json, "JamTrading", jamTrading)) {
      HTJamTrading = true;
      HTJamMulai = "";
      return false;
   }
   if(hasJamMulai) jamMulai = PilotJsonString(json, "JamMulai");
   if(hasJamSelesai) jamSelesai = PilotJsonString(json, "JamSelesai");
   int parsedStart = 0;
   int parsedEnd = 0;
   if(!PilotParseTime(jamMulai, parsedStart) || !PilotParseTime(jamSelesai, parsedEnd)) {
      HTJamTrading = true;
      HTJamMulai = jamMulai;
      HTJamSelesai = jamSelesai;
      return false;
   }
   string comment = PilotJsonString(json, "TradeComment");
   if(comment == "") comment = HTTradeComment;
   ulong magic = (ulong)PilotJsonNumber(json, "MagicNumber", HTMagicNumber);
   int initialDistance = (int)PilotJsonNumber(json, "InitialPendingDistance", HTInitialPendingDistance);
   double startLot = PilotJsonNumber(json, "StartLot", HTStartLot);
   double multiplier = PilotJsonNumber(json, "LotMultiplier", HTLotMultiplier);
   int hedgeDistance = (int)PilotJsonNumber(json, "HedgingDistance", HTHedgingDistance);
   int entryInterval = (int)PilotJsonNumber(json, "EntryIntervalMinutes", HTEntryIntervalMinutes);
   int entryTimeout = (int)PilotJsonNumber(json, "EntryTimeoutMinutes", HTEntryTimeoutMinutes);
   double trailingStartPoints = PilotJsonNumber(json, "TrailingStartPoints", HTTrailingStartPoints);
   double trailingLockPoints = PilotJsonNumber(json, "TrailingLockPoints", HTTrailingLockPoints);
   double basketSL = PilotJsonNumber(json, "BasketSL_USD", HTBasketSL_USD);
   int displayCurrency = (int)PilotJsonNumber(json, "DisplayCurrency", CurrentCurrencyMode);
   double rate = PilotJsonNumber(json, "USDIDRRate", HTUSDIDRRate);
   if(StringLen(comment) < 1 || StringLen(comment) > 64 || magic > 2147483647 ||
      initialDistance < 0 || initialDistance > 1000000 || startLot < 0.000001 || startLot > 1000 ||
      multiplier < 0.000001 || multiplier > 100 || hedgeDistance < 0 || hedgeDistance > 1000000 ||
      (entryInterval != 0 && entryInterval != 1 && entryInterval != 2 && entryInterval != 3 && entryInterval != 5 && entryInterval != 10 && entryInterval != 15 && entryInterval != 30 && entryInterval != 60 && entryInterval != 120 && entryInterval != 240 && entryInterval != 360 && entryInterval != 480 && entryInterval != 720 && entryInterval != 1440) ||
      (entryTimeout != 0 && entryTimeout != 1 && entryTimeout != 2 && entryTimeout != 3 && entryTimeout != 5 && entryTimeout != 10 && entryTimeout != 15 && entryTimeout != 30 && entryTimeout != 60 && entryTimeout != 120 && entryTimeout != 240 && entryTimeout != 360 && entryTimeout != 480 && entryTimeout != 720 && entryTimeout != 1440) ||
      trailingStartPoints < 0 || trailingStartPoints > 1000000 || MathAbs(trailingStartPoints - MathRound(trailingStartPoints)) > 0.000001 ||
      trailingLockPoints < 0 || trailingLockPoints > 1000000 || MathAbs(trailingLockPoints - MathRound(trailingLockPoints)) > 0.000001 ||
      basketSL < 0 || basketSL > 1e12 ||
      displayCurrency < 0 || displayCurrency > 2 || rate < 0.0001 || rate > 1e9)
      return false;
   if(magic != HTMagicNumber && (PositionsTotal() > 0 || OrdersTotal() > 0)) {
      Print("MT5 Pilot: Magic Number tidak dapat diubah selama masih ada posisi atau order aktif.");
      return false;
   }
   HTTradeComment = comment; HTMagicNumber = magic; HTInitialPendingDistance = initialDistance;
   HTStartLot = startLot; HTLotMultiplier = multiplier; HTHedgingDistance = hedgeDistance;
   HTEntryIntervalMinutes = entryInterval; HTEntryTimeoutMinutes = entryTimeout;
   bool trailingConfigChanged = HTTrailingStartPoints != (int)MathRound(trailingStartPoints) ||
      HTTrailingLockPoints != (int)MathRound(trailingLockPoints);
   HTTrailingStartPoints = (int)MathRound(trailingStartPoints);
   HTTrailingLockPoints = (int)MathRound(trailingLockPoints);
   HTBasketSL_USD = basketSL;
   if(trailingConfigChanged) ResetVirtualTrailingState();
   HTUSDIDRRate = rate; InpUsdToIdr = rate;
   HTJamTrading = jamTrading; HTJamMulai = jamMulai; HTJamSelesai = jamSelesai;
   trade.SetExpertMagicNumber(HTMagicNumber);
   PilotSaveConfigState(); RefreshDashboardUI();
   return true;
}

bool PilotAck(const string commandId, const string status, const string message)
{
   string response = "";
   string payload = "{\"status\":\"" + status + "\",\"message\":\"" + PilotJsonEscape(message) + "\"}";
   int code = PilotHttp("POST", "/commands/" + commandId + "/ack", payload, response);
   if(code < 200 || code >= 300) return false;
   if(PilotJsonString(response, "status") != status) return false;
   return true;
}

bool PilotOpenMarketOrder(const bool isBuy, string &result)
{
   string tradingHoursReason = "";
   if(!PilotTradingHoursAllow(tradingHoursReason)) {
      result = tradingHoursReason;
      return false;
   }
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0) step = 0.01;
   double volume = MathFloor(HTStartLot / step + 1e-8) * step;
   volume = MathMin(volume, maxVolume);
   volume = NormalizeDouble(volume, 8);
   if(volume < minVolume) {
      result = StringFormat("Lot awal %.4f lebih kecil dari minimum broker %.4f.", HTStartLot, minVolume);
      return false;
   }
   trade.SetAsyncMode(false);
   bool sent = isBuy ? trade.Buy(volume, _Symbol, 0, 0, 0, HTTradeComment) : trade.Sell(volume, _Symbol, 0, 0, 0, HTTradeComment);
   uint code = trade.ResultRetcode();
   bool ok = sent && (code == TRADE_RETCODE_DONE || code == TRADE_RETCODE_PLACED);
   result = ok ? StringFormat("Order %s dikirim dengan lot %.4f.", isBuy ? "BUY" : "SELL", volume) :
      StringFormat("Order ditolak broker: %u %s", code, trade.ResultRetcodeDescription());
   return ok;
}

bool PilotClosePositions(const int direction, string &result)
{
   return PilotClosePositionsMatching(direction, false, result);
}

bool PilotCloseProfitablePositions(string &result)
{
   return PilotClosePositionsMatching(-1, true, result);
}

bool PilotClosePositionsMatching(const int direction, const bool profitableOnly, string &result)
{
   int closed = 0;
   int failures = 0;
   trade.SetAsyncMode(false);
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;
      long type = PositionGetInteger(POSITION_TYPE);
      if(direction >= 0 && type != direction) continue;
      if(profitableOnly && PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) <= 0.0) continue;
      bool sent = trade.PositionClose(ticket);
      uint code = trade.ResultRetcode();
      if(sent && code == TRADE_RETCODE_DONE) closed++;
      else {
         failures++;
         PrintFormat("MT5 Pilot: close ticket %I64u gagal: %u %s", ticket, code, trade.ResultRetcodeDescription());
      }
   }
   if(!profitableOnly) {
      virtualBuyTriggerPrice = 0.0;
      virtualSellTriggerPrice = 0.0;
      virtualHedgingTriggerPrice = 0.0;
      ResetVirtualTrailingState();
      DeleteVirtualLines();
   }
   result = profitableOnly ? StringFormat("Posisi profit ditutup: %d; gagal: %d.", closed, failures) :
      StringFormat("Posisi ditutup: %d; gagal: %d.", closed, failures);
   return failures == 0;
}

void PilotResetStatistics()
{
   PilotMaxFloatBuy = 0.0;
   PilotMaxFloatSell = 0.0;
   PilotMaxDrawdownBuy = 0.0;
   PilotMaxDrawdownSell = 0.0;
}

void PilotSendTelemetry()
{
   PilotSampleAutoSafety();
   double buyFloat = 0.0, sellFloat = 0.0;
   int openPositions = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || (ulong)PositionGetInteger(POSITION_MAGIC) != HTMagicNumber) continue;
      double value = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) buyFloat += value;
      else sellFloat += value;
      openPositions++;
   }
   // Max DD menyimpan floating paling negatif (drawdown terdalam) per arah.
   PilotMaxFloatBuy = MathMax(PilotMaxFloatBuy, buyFloat);
   PilotMaxFloatSell = MathMax(PilotMaxFloatSell, sellFloat);
   PilotMaxDrawdownBuy = MathMin(PilotMaxDrawdownBuy, buyFloat);
   PilotMaxDrawdownSell = MathMin(PilotMaxDrawdownSell, sellFloat);
   double floating = buyFloat + sellFloat;
   string status = isTargetHitStatus ? "TARGET HIT" : (PilotAutoSafetyBlocked ? "AUTO SAFETY LOCKED" : (PilotAutoSafetyFailureCount > 0 ? "AUTO SAFETY WARNING" : (isAutoTradingActive ? "ACTIVE" : "MANUAL / PAUSED")));
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   StringToUpper(currency);
   if(StringLen(currency) < 3 || StringLen(currency) > 8) currency = "USD";
   double rate = MathMax(HTUSDIDRRate, 0.0001);
   string mode = PilotUserSelectedAuto ? "auto" : "manual";
   string displayCurrency = CurrentCurrencyMode == 1 ? "CENT" : (CurrentCurrencyMode == 2 ? "IDR" : "USD");
   string body = "{\"accountName\":\"" + PilotJsonEscape(AccountInfoString(ACCOUNT_NAME)) +
      "\",\"login\":" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) +
      ",\"serverName\":\"" + PilotJsonEscape(AccountInfoString(ACCOUNT_SERVER)) +
      "\",\"balance\":" + PilotNumberJson(AccountInfoDouble(ACCOUNT_BALANCE), 2) +
      ",\"equity\":" + PilotNumberJson(AccountInfoDouble(ACCOUNT_EQUITY), 2) +
      ",\"maxDdBuy\":" + DoubleToString(maxDrawdownToday, 2) +
      ",\"maxDdSell\":" + DoubleToString(maxDrawdownToday, 2) +
      ",\"basketSlSet\":" + DoubleToString(HTBasketSL_USD, 2) +
      ",\"basketSlType\":\"money\",\"dailyTargetSet\":0" +
      ",\"basketTpSet\":0" +
      ",\"maxFloatBuy\":" + DoubleToString(PilotMaxFloatBuy, 2) +
      ",\"maxFloatSell\":" + DoubleToString(PilotMaxFloatSell, 2) +
      ",\"runningFloat\":" + DoubleToString(floating, 2) +
      ",\"openPositions\":" + IntegerToString(openPositions) +
      ",\"pendingOrders\":0,\"eaPanel\":\"hedgingtrap\"" +
      ",\"eaStatus\":\"" + PilotJsonEscape(status) + "\",\"profit\":" + DoubleToString(GetClosedProfitInBase(), 2) +
      ",\"floatingProfit\":" + DoubleToString(floating, 2) +
      ",\"running\":" + (isAutoTradingActive && !isTargetHitStatus ? "true" : "false") +
      ",\"isCentAccount\":" + (IsCentAccount() ? "true" : "false") +
      ",\"displayCurrency\":\"" + displayCurrency + "\",\"displayRate\":" + DoubleToString(rate, 4) +
      ",\"eaMode\":\"" + mode + "\",\"userSelectedMode\":\"" + mode + "\",\"remoteModePending\":" + (!PilotModeSynced ? "true" : "false") + ",\"autoSafetyStatus\":\"" + (PilotAutoSafetyBlocked ? "blocked" : (PilotAutoSafetyFailureCount > 0 ? "warning" : "healthy")) + "\",\"autoSafetyFailureCount\":" + IntegerToString(PilotAutoSafetyFailureCount) + ",\"currency\":\"" + currency + "\",\"latencyMs\":" + IntegerToString(LastPilotLatencyMs) +
      ",\"inputConfigChanged\":" + (PilotLocalInputsPending ? "true" : "false") +
      ",\"eaConfig\":" + PilotConfigJson() + "}";
   string response = "";
   uint started = GetTickCount();
   int code = PilotHttp("POST", "/telemetry", body, response);
   uint elapsed = GetTickCount() - started;
   if(code >= 200 && code < 300) {
      LastPilotLatencyMs = (int)MathMin(elapsed, 60000);
      if(PilotLocalInputsPending && PilotJsonBool(response, "eaConfigSynced", false))
      {
         PilotLocalInputsPending = false;
         PilotSaveConfigState();
      }
      PilotApplyServerMode(response);
      RefreshDashboardUI();
   } else if(code >= 400) PrintFormat("MT5 Pilot: telemetry ditolak (HTTP %d): %s", code, StringSubstr(response, 0, 240));
}

void PilotPollCommands()
{
   string response = "";
   int inputTelemetry = PilotNormalizeInterval(InputPengirimanInfoKePilotMs);
   int inputPolling = PilotNormalizeInterval(InputPengecekanPerintahPilotMs);
   string body = "{\"telemetryIntervalMs\":" + IntegerToString(inputTelemetry) +
      ",\"pollIntervalMs\":" + IntegerToString(inputPolling) +
      ",\"applyInputIntervals\":" + (PilotInputIntervalsPending ? "true" : "false") + "}";
   int code = PilotHttp("POST", "/commands/next", body, response);
   if(code != 200) {
      if(code >= 400) PrintFormat("MT5 Pilot: polling command gagal (HTTP %d): %s", code, StringSubstr(response, 0, 240));
      return;
   }
   PilotApplyServerMode(response);
   int requestedTelemetry = (int)PilotJsonNumber(response, "telemetryIntervalMs", PilotTelemetryIntervalMs);
   int requestedPolling = (int)PilotJsonNumber(response, "pollIntervalMs", PilotPollingIntervalMs);
   if(requestedTelemetry == 500 || requestedTelemetry == 1000 || requestedTelemetry == 2000) PilotTelemetryIntervalMs = requestedTelemetry;
   if(requestedPolling == 500 || requestedPolling == 1000 || requestedPolling == 2000) PilotPollingIntervalMs = requestedPolling;
   if(PilotInputIntervalsPending && requestedTelemetry == inputTelemetry && requestedPolling == inputPolling) {
      PilotRememberIntervals();
      PilotInputIntervalsPending = false;
   }
   PilotApplyServerMode(response);
   if(!PilotModeSynced) {
      string serverMode = PilotJsonString(response, "eaMode");
      if(serverMode != "auto" && serverMode != "manual") return;
      PilotModeSynced = true;
      RefreshDashboardUI();
   }
   string commandId = PilotJsonString(response, "commandId");
   string action = PilotJsonString(response, "action");
   if(commandId == "" || action == "") return;
   string dedupeKey = "MTPH_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + StringSubstr(commandId, MathMax(0, StringLen(commandId) - 12));
   if(GlobalVariableCheck(dedupeKey)) {
      PilotAck(commandId, "failed", "Perintah duplikat ditahan setelah EA dimulai ulang.");
      return;
   }
   if(!PilotAck(commandId, "accepted", "Perintah diterima HedgingTrap-Pilot.")) return;
   GlobalVariableSet(dedupeKey, (double)TimeCurrent());
   string result = "";
   bool success = false;
   if(action == "manual") {
      PilotUserSelectedAuto = false;
      isAutoTradingActive = false;
      PilotModeSynced = true;
      success = true;
      result = "Mode Manual aktif. Manajemen posisi dan pengaman strategi tetap berjalan.";
   } else if(action == "auto") {
      string reason = "";
      success = PilotTryEnableAuto(reason);
      result = success ? "Mode Auto aktif." : "Mode Auto ditolak: " + reason;
   } else if(action == "buy" || action == "sell") {
      success = PilotOpenMarketOrder(action == "buy", result);
   } else if(action == "close_buy" || action == "close_sell" || action == "close_all" || action == "close_profit") {
      PilotUserSelectedAuto = false;
      isAutoTradingActive = false;
      PilotModeSynced = true;
      int direction = action == "close_buy" ? POSITION_TYPE_BUY : (action == "close_sell" ? POSITION_TYPE_SELL : -1);
      success = action == "close_profit" ? PilotCloseProfitablePositions(result) : PilotClosePositions(direction, result);
   } else if(action == "reset") {
      resetHistoryTime = TimeCurrent();
      maxDrawdownToday = 0.0;
      isTargetHitStatus = false;
      PilotResetStatistics();
      success = true;
      result = "Statistik profit dan state HedgingTrap direset.";
   } else if(action == "config") {
      string payload = PilotJsonObject(response, "payload");
      success = payload != "" && PilotApplyConfig(payload);
      result = success ? "Konfigurasi remote HedgingTrap diterapkan." : "Payload konfigurasi HedgingTrap tidak valid atau tidak dapat diterapkan.";
   } else result = "Aksi tidak dikenal; tidak ada order dikirim.";
   RefreshDashboardUI();
   bool ackConfirmed = PilotAck(commandId, success ? "succeeded" : "failed", result);
   if(action == "auto" && success && !ackConfirmed) {
      PilotUpdateEffectiveMode();
      result = "Mode AUTO tetap dipilih; server belum mengonfirmasi hasil perintah.";
      RefreshDashboardUI();
   }
   Print("MT5 Pilot: ", result);
}

void RefreshDashboardUI()
{
   if(ObjectFind(0, UIPrefix + "BgPanel") < 0) CreateDashboard();

   UpdateCurrencyButtonsUI();

   string slText = "SL: " + (HTBasketSL_USD > 0 ? FormatCurrency(HTBasketSL_USD) : "DISABLED");
   string tpText = "TP/Trail: " + IntegerToString(HTTrailingStartPoints) + " pt | Lock: " + IntegerToString(HTTrailingLockPoints) + " pt";

   ObjectSetString(0, UIPrefix + "BasketSLSet", OBJPROP_TEXT, slText);
   ObjectSetString(0, UIPrefix + "TargetProfitSet", OBJPROP_TEXT, tpText);

   int totalActivePositions = GetActivePositionCount();
   ObjectSetString(0, UIPrefix + "PendingOrders", OBJPROP_TEXT, "Posisi Aktiv: " + IntegerToString(totalActivePositions));

   double maxDd = maxDrawdownToday;
   ObjectSetString(0, UIPrefix + "MaxFloat", OBJPROP_TEXT, "Max DD: " + FormatCurrency(maxDd));

   double curProfBase = GetTotalPositionsProfitInBase();
   ObjectSetString(0, UIPrefix + "Running", OBJPROP_TEXT, "Running: " + FormatCurrency(curProfBase));
   ObjectSetInteger(0, UIPrefix + "Running", OBJPROP_COLOR, (curProfBase >= 0 ? clrLime : clrYellow));

   double closedProfBase = GetClosedProfitInBase();
   ObjectSetString(0, UIPrefix + "Profit", OBJPROP_TEXT, "Closed Profit: " + FormatCurrency(closedProfBase));
   ObjectSetInteger(0, UIPrefix + "Profit", OBJPROP_COLOR, (closedProfBase >= 0 ? clrLime : clrRed));

   // Logika Teks Status & Selalu Berwarna Putih
   string statusStr = "Status: Running";
   
   if(isTargetHitStatus)
   {
      statusStr = "Status: TARGET HIT";
   }
   else if(virtualTrailingActive)
      statusStr = "Status: Trailing Aktif";
   else
   {
      statusStr = "Status: Running";
   }

   string safetyReason = "";
   if(PilotAutoSafetyBlocked) statusStr = "Status: AUTO SAFETY LOCKED (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(PilotAutoSafetyFailureCount > 0) statusStr = "Status: AUTO CHECK (" + IntegerToString(PilotAutoSafetyFailureCount) + "/3)";
   else if(!PilotUserSelectedAuto) statusStr = "Status: MANUAL / PAUSED";
   else if(!PilotAutoBalanceAllows(safetyReason)) statusStr = "Status: WAITING FOR VALID BALANCE";
   ObjectSetString(0, UIPrefix + "StatusText", OBJPROP_TEXT, statusStr);
   ObjectSetInteger(0, UIPrefix + "StatusText", OBJPROP_COLOR, clrWhite); // Wajib Selalu Putih

   ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_BGCOLOR, (PilotUserSelectedAuto ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_BGCOLOR, (!PilotUserSelectedAuto ? clrLime : clrGray));

   ChartRedraw(0);
}
