import { describe, expect, it } from "vitest";
import {
  EA_CONFIG_CONTRACTS,
  isLegacyTrendConfig,
  panelConfig,
  validateEaConfig,
} from "../shared/mt5-ea-config";

const tradingHoursFields = [
  ["JamTrading", "Jam trading", "toggle"],
  ["JamMulai", "Jam mulai", "time"],
  ["JamSelesai", "Jam selesai", "time"],
] as const;
const activePanels = [
  "grid-by-capik",
  "trend-by-capik",
  "hedgingtrap",
] as const;

describe("MT5 EA configuration contracts", () => {
  it("keeps the Fast-Grid key contract and its original defaults", () => {
    const config = panelConfig("grid-by-capik");
    expect(config).toMatchObject({
      ModePerdagangan: 0,
      MataUangTampilan: 2,
      MagicBeli: 2864384,
      MagicJual: 2864385,
      LotAwal: 0.01,
      JamTrading: true,
      JamMulai: "01:00",
      JamSelesai: "23:00",
    });
    expect(validateEaConfig("grid-by-capik", config, true)).toBe(true);
    expect(
      validateEaConfig("grid-by-capik", { ...config, GridDistance: 150 }, true)
    ).toBe(false);
  });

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

  it("accepts legal server-time boundaries", () => {
    const config = panelConfig("grid-by-capik");
    expect(
      validateEaConfig(
        "grid-by-capik",
        { ...config, JamMulai: "00:00", JamSelesai: "23:59" },
        true
      )
    ).toBe(true);
    expect(
      validateEaConfig(
        "grid-by-capik",
        { ...config, JamMulai: "23:59", JamSelesai: "00:00" },
        true
      )
    ).toBe(true);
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
    expect(isLegacyTrendConfig(legacy)).toBe(true);
    expect(isLegacyTrendConfig({ ...legacy, JarakTrailingPending: 1 })).toBe(
      false
    );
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

  it("accepts Fast-Grid telemetry without a minimum-balance key", () => {
    const legacyConfig = panelConfig("grid-by-capik");
    expect(validateEaConfig("grid-by-capik", legacyConfig, false)).toBe(true);
    expect(validateEaConfig("grid-by-capik", legacyConfig, true)).toBe(true);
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

  it("exposes strategy fields for all active EA panels", () => {
    expect(Object.keys(EA_CONFIG_CONTRACTS)).toEqual([
      "grid-by-capik",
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
});
