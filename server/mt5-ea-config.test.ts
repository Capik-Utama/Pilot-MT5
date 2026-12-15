import { describe, expect, it } from "vitest";
import {
  EA_CONFIG_CONTRACTS,
  panelConfig,
  validateEaConfig,
} from "../shared/mt5-ea-config";

const tradingHoursFields = [
  ["JamTrading", "Jam trading", "toggle"],
  ["JamMulai", "Jam mulai", "time"],
  ["JamSelesai", "Jam selesai", "time"],
] as const;
const activePanels = ["trend-by-capik", "hedgingtrap"] as const;

describe("MT5 EA configuration contracts", () => {
  it("puts the same trading-hours controls last on every active EA panel", () => {
    for (const panel of activePanels) {
      expect(EA_CONFIG_CONTRACTS[panel].fields.slice(-3)).toEqual(
        tradingHoursFields
      );
      expect(panelConfig(panel)).toMatchObject({
        JamTrading: true,
        JamMulai: "01:00",
        JamSelesai: "23:00",
      });
      expect(validateEaConfig(panel, panelConfig(panel), true)).toBe(true);
    }
  });

  it("accepts a complete Break-Trend contract and rejects invalid time fields", () => {
    const config = panelConfig("trend-by-capik");
    expect(validateEaConfig("trend-by-capik", config, true)).toBe(true);
    expect(
      validateEaConfig("trend-by-capik", { ...config, JamMulai: "24:00" }, true)
    ).toBe(false);
    expect(
      validateEaConfig(
        "trend-by-capik",
        { ...config, JamSelesai: "23:60" },
        true
      )
    ).toBe(false);
    expect(
      validateEaConfig("trend-by-capik", { ...config, JamMulai: "1:00" }, true)
    ).toBe(false);
    expect(
      validateEaConfig(
        "trend-by-capik",
        { ...config, JamTrading: "true" },
        true
      )
    ).toBe(false);
    expect(
      validateEaConfig("trend-by-capik", { ...config, JamTrading: 1 }, true)
    ).toBe(false);
  });

  it("exposes the requested Break-Trend money and point units", () => {
    const fields = EA_CONFIG_CONTRACTS["trend-by-capik"].fields;
    expect(fields).toEqual(
      expect.arrayContaining([
        ["BasketSL_USD", "Target SL (mata uang)", "number"],
        ["TargetProfitUSD", "Target profit (mata uang)", "number"],
        ["TrailingStartUSD", "Trailing basket (point)", "number"],
        ["TrailingStepUSD", "Jarak trailing (point; 0 = TP global)", "number"],
      ])
    );
    expect(fields.map(([key]) => key)).not.toContain("BasketTP_USD");
  });

  it("migrates saved legacy Trend keys and recognizes its telemetry signature", () => {
    const legacy = {
      MagicBeli: 77123,
      MagicJual: 77123,
      LotAwal: 0.05,
      PenggandaLot: 1.3,
      JarakGrid: 1200,
      JarakTrailingPending: 0,
      BatasKerugian: 7500,
      TargetHarian: 900,
      ModeTrailing: 1,
      MataUangTampilan: 2,
      KursUSD_IDR: 17000,
    };
    const migrated = panelConfig("trend-by-capik", legacy);
    expect(migrated).toMatchObject({
      MagicNumber: 77123,
      StartLot: 0.05,
      LotMultiplier: 1.3,
      GridDistance: 1200,
      BasketSL_USD: 7500,
      TargetProfitUSD: 900,
      UseTrailing: 1,
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    });
  });

  it("accepts telemetry and migrates config from the older Break-Trend timer keys", () => {
    const oldBreakTrendConfig = {
      GridDistance: 1000,
      MaxLevels: 50,
      StartLot: 0.03,
      LotMultiplier: 1.2,
      MagicNumber: 888123,
      BasketSL_USD: 10000,
      TargetProfitUSD: 2000,
      UseTrailing: 1,
      TrailingStartUSD: 2,
      TrailingStepUSD: 1,
      DisplayCurrency: 2,
      USDIDRRate: 18000,
      UseTimer: 1,
      StartHour: 1,
      StartMinute: 0,
      EndHour: 23,
      EndMinute: 0,
    };
    expect(validateEaConfig("trend-by-capik", oldBreakTrendConfig)).toBe(true);
    expect(validateEaConfig("trend-by-capik", oldBreakTrendConfig, true)).toBe(
      false
    );
    expect(panelConfig("trend-by-capik", oldBreakTrendConfig)).toMatchObject({
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    });
    expect(
      panelConfig("trend-by-capik", { ...oldBreakTrendConfig, UseTimer: 0 })
    ).toMatchObject({ JamTrading: false });
  });

  it("accepts HedgingTrap text fields and validates the rest as bounded values", () => {
    const config = panelConfig("hedgingtrap");
    expect(validateEaConfig("hedgingtrap", config, true)).toBe(true);
    expect(
      validateEaConfig("hedgingtrap", { ...config, TradeComment: "" }, true)
    ).toBe(false);
    expect(
      validateEaConfig(
        "hedgingtrap",
        { ...config, TradeComment: "x".repeat(65) },
        true
      )
    ).toBe(false);
    expect(
      validateEaConfig("hedgingtrap", { ...config, MagicNumber: 1.5 }, true)
    ).toBe(false);
    expect(
      validateEaConfig("hedgingtrap", { ...config, JamSelesai: "25:00" }, true)
    ).toBe(false);
  });

  it("uses decimal USD/USC trailing values and accepts hidden legacy aliases", () => {
    const config = panelConfig("hedgingtrap");
    expect(config).toMatchObject({ TrailingAwal: 1250, TrailingAwalLock: 250 });
    const fields = EA_CONFIG_CONTRACTS.hedgingtrap.fields;
    expect(fields).toEqual(
      expect.arrayContaining([
        ["TrailingAwal", "Trailing awal (USD/USC)", "number"],
        [
          "TrailingAwalLock",
          "Trailing awal lock dari puncak profit (USD/USC; 0 = TP)",
          "number",
        ],
      ])
    );
    expect(fields.map(([key]) => key)).not.toContain("TrailingHedging");
    expect(fields.map(([key]) => key)).not.toContain("TrailingHedgingLock");

    const decimalConfig = {
      ...config,
      TrailingAwal: 5.5,
      TrailingAwalLock: 1.25,
      TrailingHedging: 5.5,
      TrailingHedgingLock: 1.25,
    };
    expect(validateEaConfig("hedgingtrap", decimalConfig, true)).toBe(true);
    expect(
      validateEaConfig(
        "hedgingtrap",
        { ...decimalConfig, TrailingHedging: -0.01 },
        true
      )
    ).toBe(false);
    expect(
      panelConfig("hedgingtrap", {
        TrailingHedging: 7.5,
        TrailingHedgingLock: 2.25,
      })
    ).toMatchObject({ TrailingAwal: 7.5, TrailingAwalLock: 2.25 });
  });

  it("exposes strategy fields for all active EA panels", () => {
    expect(Object.keys(EA_CONFIG_CONTRACTS)).toEqual([
      "trend-by-capik",
      "hedgingtrap",
    ]);
    expect(
      EA_CONFIG_CONTRACTS["trend-by-capik"].fields.map(([key]) => key)
    ).toContain("MaxLevels");
    expect(
      EA_CONFIG_CONTRACTS.hedgingtrap.fields.map(([key]) => key)
    ).toContain("HedgingDistance");
  });

  it("exposes all requested HedgingTrap entry and candle-timeout choices", () => {
    const fields = EA_CONFIG_CONTRACTS.hedgingtrap.fields;
    expect(fields.slice(0, 3).map(([key]) => key)).toEqual([
      "TradeComment",
      "EntryIntervalMinutes",
      "EntryTimeoutMinutes",
    ]);
    const intervals = fields.find(([key]) => key === "EntryIntervalMinutes");
    const timeouts = fields.find(([key]) => key === "EntryTimeoutMinutes");
    const expected = [
      [0, "Selalu"], [1, "M1"], [2, "M2"], [3, "M3"], [5, "M5"],
      [10, "M10"], [15, "M15"], [30, "M30"], [60, "H1"], [120, "H2"],
      [240, "H4"], [360, "H6"], [480, "H8"], [720, "H12"], [1440, "D1"],
    ];
    expect(intervals).toEqual(["EntryIntervalMinutes", "Entry tiap", "select", expected]);
    expect(timeouts).toEqual(["EntryTimeoutMinutes", "Batas waktu entry", "select", [
      [0, "Tanpa batas"], ...expected.slice(1),
    ]]);
    expect(panelConfig("hedgingtrap")).toMatchObject({
      EntryIntervalMinutes: 0,
      EntryTimeoutMinutes: 0,
    });
    expect(validateEaConfig("hedgingtrap", {
      ...panelConfig("hedgingtrap"), EntryIntervalMinutes: 4,
    }, true)).toBe(false);
    expect(validateEaConfig("hedgingtrap", {
      ...panelConfig("hedgingtrap"), EntryTimeoutMinutes: 4,
    }, true)).toBe(false);
  });
});
