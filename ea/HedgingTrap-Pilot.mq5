//+------------------------------------------------------------------+
//|                                     Hedging_By_Capik.mq5         |
//|                                  Copyright 2026, Gemini AI Labs  |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026"
#property link      "https://www.mql5.com"
#property version   "9.18"
#property description "HedgingTrap EA - Auto USD/USC Basket SL & TP with Always-White Status (Running, TS Buy, TS Sell, TARGET HIT)"
#property strict

#include <Trade/Trade.mqh>     

// --- ENUMERATIONS ---
enum ENUM_DISPLAY_CURRENCY { CURR_USD, CURR_USC, CURR_IDR };

// --- INPUT PARAMETERS ---
input group "=== General Settings ==="
input string   InpTradeComment             = "HedgingTrap"; // Comment Order
input ulong    InpMagicNumber              = 888123;        // Magic Number

input group "=== Distance & Lot Settings ==="
input int      InpInitialPendingDistance = 250;              // Jarak Trigger Awal Virtual (poin)
input double   InpStartLot               = 0.01;            // Lot Awal
input double   InpLotMultiplier          = 2.5;             // Kelipatan lot Hedging
input int      InpHedgingDistance        = 2500;             // Jarak Hedging Virtual (poin)

input group "=== Trailing / SL+ Settings ==="
input int      InpTrailingAwal           = 1000;             // Trailing Awal (jika tidak ada hedging)
input int      InpTrailingAwalLock       = 0;              // Trailing Awal Lock (jarak kunci dari harga)
input int      InpTrailingHedging        = 500;              // Trailing Hedging (jika ada hedging, dari BEP)
input int      InpTrailingHedgingLock    = 0;              // Trailing Hedging Lock (jarak kunci dari BEP)

input group "=== Risk & Target Settings (USD/USC) ==="
input double   InpBasketSL_USD           = 10000;          // Basket SL (USD/USC, 0 = Disabled)
input double   InpTargetProfitUSD        = 0;          // Target Profit Basket (USD/USC, 0 = Disabled)

input group "=== Panel Display Settings ==="
input ENUM_DISPLAY_CURRENCY InpDisplayCurrency = CURR_IDR; // Default Currency Display
input double   InpUSDIDRRate             = 18000;         // Kurs USD ke IDR

// --- GLOBAL VARIABLES ---
CTrade         trade;
string         UIPrefix = "HT_UI_";
string         LinePrefix = "HT_Line_";
int            CurrentCurrencyMode = 0; 
double         InpUsdToIdr = 17000.0;
bool           isAutoTradingActive = true;
datetime       resetHistoryTime = 0;
uint           globalFillingMode = ORDER_FILLING_FOK;

// Max Drawdown / Float Minus Tracking
double         maxDrawdownToday = 0.0;
datetime       lastMaxDDResetDay = 0;
bool           isAutoResetD1 = true; // Fungsi Auto Reset D1 tetap aktif di background

// Status Target Hit Indicator & Hari Blokir Entry
bool           isTargetHitStatus = false;
int            targetHitDay = -1;

// Virtual Trigger Levels
double         virtualBuyTriggerPrice     = 0.0;
double         virtualSellTriggerPrice    = 0.0;
double         virtualHedgingTriggerPrice = 0.0;
double         virtualTrailingLockPrice   = 0.0;

// Forward Declarations
void CreateDashboard();
void RefreshDashboardUI();
void CheckFillingMode();
void CheckVirtualInitialTrigger();
void ManageVirtualHedging();
void ManageVirtualTrailingLock();
void CheckBasketTargets();
void DrawVirtualLines();
void DeleteVirtualLines();
void CloseAllAndReset();
void ClosePositionsByDirection(ENUM_POSITION_TYPE posType);
void ClosePositionBulk(ulong ticket); 
string FormatCurrency(double amountBase);
bool IsCentAccount();
double GetTotalPositionsProfitInBase();
double GetClosedProfitInBase();
int GetActivePositionCount();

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
   trade.SetExpertMagicNumber(InpMagicNumber);
   CheckFillingMode();
   
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   resetHistoryTime = StructToTime(dt);
   lastMaxDDResetDay = dt.day;
   maxDrawdownToday = 0.0;
   isTargetHitStatus = false;
   targetHitDay = -1;
   
   // Default UI selalu IDR saat EA pertama kali load
   CurrentCurrencyMode = 2;
   
   InpUsdToIdr = InpUSDIDRRate;
   
   virtualBuyTriggerPrice     = 0.0;
   virtualSellTriggerPrice    = 0.0;
   virtualHedgingTriggerPrice = 0.0;
   virtualTrailingLockPrice   = 0.0;

   CreateDashboard();
   RefreshDashboardUI();
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| EXPERT DEINITIALIZATION FUNCTION                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, UIPrefix);
   DeleteVirtualLines();
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| EXPERT TICK FUNCTION                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   
   // Reset status otomatis saat berpindah hari (hari baru)
   if(dt.day != lastMaxDDResetDay)
   {
      lastMaxDDResetDay = dt.day;
      if(isAutoResetD1)
      {
         dt.hour = 0; dt.min = 0; dt.sec = 0;
         resetHistoryTime = StructToTime(dt);
         maxDrawdownToday = 0.0;
         isTargetHitStatus = false;
         targetHitDay = -1; 
      }
   }

   // Jika hari ini sudah target hit, jangan lakukan entry baru sama sekali
   if(isTargetHitStatus && dt.day == targetHitDay)
   {
      RefreshDashboardUI();
      return;
   }

   int activeCount = GetActivePositionCount();

   if(isAutoTradingActive && activeCount == 0 && !isTargetHitStatus)
   {
      CheckVirtualInitialTrigger();
   }

   if(activeCount > 0)
   {
      ManageVirtualHedging();
      ManageVirtualTrailingLock();
      CheckBasketTargets(); 
   }
   else
   {
      virtualTrailingLockPrice   = 0.0;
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
void CheckBasketTargets()
{
   double openProfitBase = GetTotalPositionsProfitInBase(); 
   double closedProfitBase = GetClosedProfitInBase();       
   double totalDailyProfit = openProfitBase + closedProfitBase;

   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   bool isCent = IsCentAccount();

   double targetLimit = InpTargetProfitUSD;
   double slLimit     = InpBasketSL_USD;

   if(isCent && StringFind(accCurrency, "USD") >= 0)
   {
      targetLimit *= 100.0;
      slLimit     *= 100.0;
   }
   else if(!isCent && (StringFind(accCurrency, "USC") >= 0 || StringFind(accCurrency, "Cent") >= 0))
   {
      targetLimit /= 100.0;
      slLimit     /= 100.0;
   }

   // 1. Eksekusi Target Profit Harian
   if(InpTargetProfitUSD > 0 && totalDailyProfit >= targetLimit)
   {
      isTargetHitStatus = true;
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      targetHitDay = dt.day; 
      CloseAllAndReset();
      return;
   }

   // 2. Eksekusi Basket Stop Loss
   if(InpBasketSL_USD > 0 && openProfitBase <= -MathAbs(slLimit))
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
   if(isTargetHitStatus) return; 

   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   
   if(ask <= 0 || bid <= 0) return;

   if(virtualBuyTriggerPrice == 0.0 || virtualSellTriggerPrice == 0.0)
   {
      virtualBuyTriggerPrice  = NormalizeDouble(ask + InpInitialPendingDistance * point, _Digits);
      virtualSellTriggerPrice = NormalizeDouble(bid - InpInitialPendingDistance * point, _Digits);
   }

   if(ask >= virtualBuyTriggerPrice)
   {
      if(trade.Buy(InpStartLot, _Symbol, ask, 0, 0, InpTradeComment))
      {
         virtualBuyTriggerPrice  = 0.0;
         virtualSellTriggerPrice = 0.0;
      }
   }
   else if(bid <= virtualSellTriggerPrice)
   {
      if(trade.Sell(InpStartLot, _Symbol, bid, 0, 0, InpTradeComment))
      {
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

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   if(ask <= 0 || bid <= 0) return;

   double highestBuyPrice  = 0.0;
   double lowestBuyPrice   = 999999.0;
   double highestSellPrice = 0.0;
   double lowestSellPrice  = 999999.0;
   
   double totalBuyVol      = 0.0;
   double totalSellVol     = 0.0;
   int buyCount            = 0;
   int sellCount           = 0;
   
   double lastActiveLot    = InpStartLot;
   datetime latestTime     = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
      {
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double vol       = PositionGetDouble(POSITION_VOLUME);
         ENUM_POSITION_TYPE pType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         datetime posTime = (datetime)PositionGetInteger(POSITION_TIME);
         
         if(posTime >= latestTime)
         {
            latestTime = posTime;
            lastActiveLot = vol;
         }
         
         if(pType == POSITION_TYPE_BUY)
         {
            buyCount++;
            totalBuyVol += vol;
            if(openPrice > highestBuyPrice) highestBuyPrice = openPrice;
            if(openPrice < lowestBuyPrice) lowestBuyPrice = openPrice;
         }
         else if(pType == POSITION_TYPE_SELL)
         {
            sellCount++;
            totalSellVol += vol;
            if(openPrice > highestSellPrice) highestSellPrice = openPrice;
            if(openPrice < lowestSellPrice) lowestSellPrice = openPrice;
         }
      }
   }

   double nextLot = NormalizeDouble(lastActiveLot * InpLotMultiplier, 2);

   if(totalBuyVol > totalSellVol)
   {
      virtualHedgingTriggerPrice = NormalizeDouble(lowestBuyPrice - InpHedgingDistance * point, _Digits);
      if(bid <= virtualHedgingTriggerPrice)
      {
         trade.Sell(nextLot, _Symbol, bid, 0, 0, InpTradeComment);
         virtualHedgingTriggerPrice = 0.0;
      }
   }
   else if(totalSellVol > totalBuyVol)
   {
      virtualHedgingTriggerPrice = NormalizeDouble(highestSellPrice + InpHedgingDistance * point, _Digits);
      if(ask >= virtualHedgingTriggerPrice)
      {
         trade.Buy(nextLot, _Symbol, ask, 0, 0, InpTradeComment);
         virtualHedgingTriggerPrice = 0.0;
      }
   }
   else if(buyCount > 0 && sellCount > 0 && totalBuyVol == totalSellVol)
   {
      if(bid < lowestBuyPrice - InpHedgingDistance * point)
      {
         trade.Sell(nextLot, _Symbol, bid, 0, 0, InpTradeComment);
      }
      else if(ask > highestSellPrice + InpHedgingDistance * point)
      {
         trade.Buy(nextLot, _Symbol, ask, 0, 0, InpTradeComment);
      }
   }
}

//+------------------------------------------------------------------+
//| MANAJEMEN TRAILING LOCK VIRTUAL                                  |
//+------------------------------------------------------------------+
void ManageVirtualTrailingLock()
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   int buyCount  = 0;
   int sellCount = 0;
   double buyPriceVolume  = 0.0;
   double buyTotalVol     = 0.0;
   double sellPriceVolume = 0.0;
   double sellTotalVol    = 0.0;
   
   datetime latestTime      = 0;
   ENUM_POSITION_TYPE latestType = POSITION_TYPE_BUY;
   double latestOpenPrice   = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
      {
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double vol       = PositionGetDouble(POSITION_VOLUME);
         ENUM_POSITION_TYPE pType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         
         if(pType == POSITION_TYPE_BUY)
         {
            buyPriceVolume += (openPrice * vol);
            buyTotalVol    += vol;
            buyCount++;
         }
         else if(pType == POSITION_TYPE_SELL)
         {
            sellPriceVolume += (openPrice * vol);
            sellTotalVol    += vol;
            sellCount++;
         }

         datetime posTime = (datetime)PositionGetInteger(POSITION_TIME);
         if(posTime >= latestTime)
         {
            latestTime       = posTime;
            latestType       = pType;
            latestOpenPrice  = openPrice;
         }
      }
   }

   double totalVolume = buyTotalVol + sellTotalVol;
   if(totalVolume <= 0) return;

   bool hasHedging = (buyCount > 0 && sellCount > 0);
   double bepPrice = 0.0;
   bool isNetBuy   = false;

   if(!hasHedging)
   {
      bepPrice = (buyTotalVol > 0) ? (buyPriceVolume / buyTotalVol) : (sellPriceVolume / sellTotalVol);
      isNetBuy = (buyTotalVol > 0);
   }
   else
   {
      double netVol = buyTotalVol - sellTotalVol;
      if(netVol > 0)
      {
         isNetBuy = true;
         bepPrice = (buyPriceVolume - sellPriceVolume) / netVol;
      }
      else if(netVol < 0)
      {
         isNetBuy = false;
         bepPrice = (sellPriceVolume - buyPriceVolume) / MathAbs(netVol);
      }
      else
      {
         bepPrice = (buyPriceVolume + sellPriceVolume) / totalVolume;
         isNetBuy = true;
      }
   }

   if(!hasHedging)
   {
      double triggerDist = InpTrailingAwal * point;
      double lockDist    = InpTrailingAwalLock * point;

      if(latestType == POSITION_TYPE_BUY)
      {
         if(bid >= latestOpenPrice + triggerDist)
         {
            double targetLock = NormalizeDouble(bid - lockDist, _Digits);
            if(virtualTrailingLockPrice == 0.0 || targetLock > virtualTrailingLockPrice)
            {
               virtualTrailingLockPrice = targetLock;
            }
         }
         if(virtualTrailingLockPrice > 0.0 && bid <= virtualTrailingLockPrice) CloseAllAndReset();
      }
      else if(latestType == POSITION_TYPE_SELL)
      {
         if(ask <= latestOpenPrice - triggerDist)
         {
            double targetLock = NormalizeDouble(ask + lockDist, _Digits);
            if(virtualTrailingLockPrice == 0.0 || targetLock < virtualTrailingLockPrice)
            {
               virtualTrailingLockPrice = targetLock;
            }
         }
         if(virtualTrailingLockPrice > 0.0 && ask >= virtualTrailingLockPrice) CloseAllAndReset();
      }
   }
   else
   {
      double triggerDist = InpTrailingHedging * point;
      double lockDist    = InpTrailingHedgingLock * point;

      if(isNetBuy)
      {
         if(bid >= (bepPrice + triggerDist))
         {
            double targetLock = NormalizeDouble(bid - lockDist, _Digits);
            if(targetLock > bepPrice)
            {
               if(virtualTrailingLockPrice == 0.0 || targetLock > virtualTrailingLockPrice)
               {
                  virtualTrailingLockPrice = targetLock;
               }
            }
         }

         if(virtualTrailingLockPrice > 0.0 && bid <= virtualTrailingLockPrice)
         {
            CloseAllAndReset();
         }
      }
      else
      {
         if(ask <= (bepPrice - triggerDist))
         {
            double targetLock = NormalizeDouble(ask + lockDist, _Digits);
            if(targetLock < bepPrice)
            {
               if(virtualTrailingLockPrice == 0.0 || targetLock < virtualTrailingLockPrice)
               {
                  virtualTrailingLockPrice = targetLock;
               }
            }
         }

         if(virtualTrailingLockPrice > 0.0 && ask >= virtualTrailingLockPrice)
         {
            CloseAllAndReset();
         }
      }
   }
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

      if(virtualTrailingLockPrice > 0)
      {
         DrawHLine("TrailingLock", virtualTrailingLockPrice, clrLime, STYLE_SOLID);
      }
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
         Print("Gagal OrderSendAsync Bulk Close. Ticket: ", ticket, " Error: ", GetLastError());
      }
   }
}

//+------------------------------------------------------------------+
//| FUNGSI KONTROL & RESET KELOMPOK                                  |
//+------------------------------------------------------------------+
void CloseAllAndReset()
{
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
      {
         ClosePositionBulk(ticket); // Eksekusi serentak
      }
   }
   virtualBuyTriggerPrice     = 0.0;
   virtualSellTriggerPrice    = 0.0;
   virtualHedgingTriggerPrice = 0.0;
   virtualTrailingLockPrice   = 0.0;
   DeleteVirtualLines();
}

void ClosePositionsByDirection(ENUM_POSITION_TYPE posType)
{
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
      {
         if(PositionGetInteger(POSITION_TYPE) == posType)
         {
            ClosePositionBulk(ticket); // Eksekusi serentak
         }
      }
   }
   virtualTrailingLockPrice   = 0.0;
   virtualHedgingTriggerPrice = 0.0;
}

//+------------------------------------------------------------------+
//| EVENT HANDLER PANEL INTERACTION                                  |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK) {
      if(sparam == UIPrefix + "BtnAuto") isAutoTradingActive = true;
      else if(sparam == UIPrefix + "BtnManual") isAutoTradingActive = false;
      else if(sparam == UIPrefix + "BtnUsd") CurrentCurrencyMode = 0;
      else if(sparam == UIPrefix + "BtnCent") CurrentCurrencyMode = 1;
      else if(sparam == UIPrefix + "BtnIdr") CurrentCurrencyMode = 2;
      else if(sparam == UIPrefix + "BtnCloseAll") CloseAllAndReset();
      else if(sparam == UIPrefix + "BtnCloseSell") ClosePositionsByDirection(POSITION_TYPE_SELL);
      else if(sparam == UIPrefix + "BtnCloseBuy") ClosePositionsByDirection(POSITION_TYPE_BUY);
      else if(sparam == UIPrefix + "BtnReset") 
      {
         resetHistoryTime = TimeCurrent();
         maxDrawdownToday = GetTotalPositionsProfitInBase(); 
         isTargetHitStatus = false;
         targetHitDay = -1;
      }
      
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      RefreshDashboardUI();
   }
}

//+------------------------------------------------------------------+
//| FORMATTING & ACCOUNT UTILITIES                                   |
//+------------------------------------------------------------------+
bool IsCentAccount()
{
   string accCurrency = AccountInfoString(ACCOUNT_CURRENCY);
   string symbol = _Symbol;
   
   if(StringFind(accCurrency, "USC") >= 0 || StringFind(accCurrency, "Cent") >= 0 || 
      StringFind(accCurrency, "cent") >= 0 || StringFind(symbol, ".sc") >= 0 || StringFind(symbol, "USC") >= 0) {
      return true;
   }
   return false;
}

string FormatCurrency(double amountBase)
{
   if(CurrentCurrencyMode == 1) 
   {
      double uscVal = IsCentAccount() ? amountBase : (amountBase * 100.0);
      return StringFormat("%.2f USC", uscVal);
   }
   else if(CurrentCurrencyMode == 2) 
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return StringFormat("%.0f IDR", usdVal * InpUsdToIdr);
   }
   else 
   {
      double usdVal = IsCentAccount() ? (amountBase / 100.0) : amountBase;
      return StringFormat("%.2f USD", usdVal);
   }
}

double GetTotalPositionsProfitInBase()
{
   double rawProfit = 0.0;
   for (int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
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
            HistoryDealGetInteger(dealTicket, DEAL_MAGIC) == InpMagicNumber)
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
      if (ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber) count++;
   }
   return count;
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
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, 345); // Dikembalikan ke ukuran semula (tanpa tombol Auto Reset)
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack); 
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDarkGray); 
      ObjectSetInteger(0, bgName, OBJPROP_STATE, false);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, bgName, OBJPROP_TEXT, ""); 
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false); 
   }

   CreateUILabel("Header", "*Hedging_By_Capik*", 240, 16, clrLime, 18, true);

   CreateUIButton("BtnManual", "MANUAL", 240, 50, 105, 22, (!isAutoTradingActive ? clrLime : clrGray), clrWhite, 12);
   CreateUIButton("BtnAuto", "AUTO", 115, 50, 105, 22, (isAutoTradingActive ? clrLime : clrGray), clrWhite, 12);

   CreateUIButton("BtnCloseSell", "Close Sell", 240, 76, 105, 25, C'150,0,0', clrWhite, 12);
   CreateUIButton("BtnCloseBuy", "Close Buy", 115, 76, 105, 25, C'0,0,150', clrWhite, 12);

   CreateUIButton("BtnCloseAll", "CLOSE ALL & RESET", 240, 107, 230, 26, C'0,120,0', clrWhite, 12);

   CreateUIButton("BtnUsd", "USD", 240, 140, 68, 22, clrLime, clrBlack, 12);
   CreateUIButton("BtnIdr", "IDR", 160, 140, 68, 22, clrGray, clrWhite, 12);
   CreateUIButton("BtnCent", "CENT", 80, 140, 68, 22, clrGray, clrWhite, 12);

   CreateUILabel("BasketSLSet", "SL: 0", 235, 170, clrOrange, 10, true);
   CreateUILabel("TargetProfitSet", "Target Harian: 0", 235, 190, clrLime, 10, true);
   CreateUILabel("PendingOrders", "Posisi Aktiv: 0", 235, 210, clrWhite, 10, true);
   CreateUILabel("MaxFloat", "Max Float-: 0", 235, 230, clrDeepSkyBlue, 11, true); 
   CreateUILabel("Running", "Running: 0", 235, 250, clrYellow, 11, true);
   CreateUILabel("Profit", "Profit Harian: 0", 235, 270, clrLime, 12, true);
   
   // Label Status (Warna Putih)
   CreateUILabel("StatusText", "Status: Running", 235, 292, clrWhite, 11, true);

   CreateUIButton("BtnReset", "RESET HISTORY PROFIT", 235, 320, 220, 24, clrBlue, clrWhite, 12);

   UpdateCurrencyButtonsUI();
}

void RefreshDashboardUI()
{
   if(ObjectFind(0, UIPrefix + "BgPanel") < 0) CreateDashboard();

   UpdateCurrencyButtonsUI();

   string slText = "SL: " + (InpBasketSL_USD > 0 ? FormatCurrency(InpBasketSL_USD) : "DISABLED");
   string tpText = "Target Harian: " + (InpTargetProfitUSD > 0 ? FormatCurrency(InpTargetProfitUSD) : "DISABLED");

   ObjectSetString(0, UIPrefix + "BasketSLSet", OBJPROP_TEXT, slText);
   ObjectSetString(0, UIPrefix + "TargetProfitSet", OBJPROP_TEXT, tpText);

   int totalActivePositions = GetActivePositionCount();
   ObjectSetString(0, UIPrefix + "PendingOrders", OBJPROP_TEXT, "Posisi Aktiv: " + IntegerToString(totalActivePositions));

   ObjectSetString(0, UIPrefix + "MaxFloat", OBJPROP_TEXT, "Max Float-: " + FormatCurrency(maxDrawdownToday));

   double curProfBase = GetTotalPositionsProfitInBase();
   ObjectSetString(0, UIPrefix + "Running", OBJPROP_TEXT, "Running: " + FormatCurrency(curProfBase));
   ObjectSetInteger(0, UIPrefix + "Running", OBJPROP_COLOR, (curProfBase >= 0 ? clrLime : clrYellow));

   double closedProfBase = GetClosedProfitInBase();
   ObjectSetString(0, UIPrefix + "Profit", OBJPROP_TEXT, "Profit Harian: " + FormatCurrency(closedProfBase));
   ObjectSetInteger(0, UIPrefix + "Profit", OBJPROP_COLOR, (closedProfBase >= 0 ? clrLime : clrRed));

   // Logika Teks Status & Selalu Berwarna Putih
   string statusStr = "Status: Running";
   
   if(isTargetHitStatus)
   {
      statusStr = "Status: TARGET HIT";
   }
   else if(virtualTrailingLockPrice > 0.0)
   {
      // Cek apakah net posisi atau posisi terakhir adalah Buy/Sell saat trailing lock aktif
      double buyVol = 0.0, sellVol = 0.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         {
            if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) buyVol += PositionGetDouble(POSITION_VOLUME);
            else if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL) sellVol += PositionGetDouble(POSITION_VOLUME);
         }
      }
      
      if(buyVol >= sellVol) statusStr = "Status: TS Buy";
      else statusStr = "Status: TS Sell";
   }
   else
   {
      statusStr = "Status: Running";
   }

   ObjectSetString(0, UIPrefix + "StatusText", OBJPROP_TEXT, statusStr);
   ObjectSetInteger(0, UIPrefix + "StatusText", OBJPROP_COLOR, clrWhite); // Wajib Selalu Putih

   ObjectSetInteger(0, UIPrefix + "BtnAuto", OBJPROP_BGCOLOR, (isAutoTradingActive ? clrLime : clrGray));
   ObjectSetInteger(0, UIPrefix + "BtnManual", OBJPROP_BGCOLOR, (!isAutoTradingActive ? clrLime : clrGray));

   ChartRedraw(0);
}
