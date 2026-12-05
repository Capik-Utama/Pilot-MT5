import { describe, expect, it } from "vitest";
import {
  EA_CONFIG_CONTRACTS,
  isLegacyTrendConfig,
  panelConfig,
  validateEaConfig,
} from "../shared/mt5-ea-config";

describe("MT5 EA configuration contracts", () => {
  it("keeps the Fast-Grid key contract and its original defaults", () => {
    const config = panelConfig("grid-by-capik");
    expect(config).toMatchObject({
      ModePerdagangan: 0,
      MataUangTampilan: 2,
      MagicBeli: 2864384,
      MagicJual: 2864385,
      LotAwal: 0.01,
      MinimumAutoBalanceUSD: 10,
    });
    expect(validateEaConfig("grid-by-capik", config, true)).toBe(true);
    expect(
      validateEaConfig("grid-by-capik", { ...config, GridDistance: 150 }, true)
    ).toBe(false);
  });

  it("accepts a complete Break-Trend contract and rejects invalid timer fields", () => {
    const config = panelConfig("trend-by-capik");
    expect(validateEaConfig("trend-by-capik", config, true)).toBe(true);
    expect(
      validateEaConfig("trend-by-capik", { ...config, StartMinute: 60 }, true)
    ).toBe(false);
    expect(
      validateEaConfig("trend-by-capik", { ...config, UseTimer: 0.5 }, true)
    ).toBe(false);
  });

  it("exposes the requested Break-Trend money and point units", () => {
    const fields = EA_CONFIG_CONTRACTS["trend-by-capik"].fields;
    expect(fields).toEqual(
      expect.arrayContaining([
        ["MinimumAutoBalanceUSD", "Saldo minimum (mata uang)", "number"],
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
      MinimumAutoBalanceUSD: 120,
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
      MinimumAutoBalanceUSD: 120,
    });
    expect(isLegacyTrendConfig(legacy)).toBe(true);
    expect(isLegacyTrendConfig({ ...legacy, JarakTrailingPending: 1 })).toBe(
      false
    );
  });

  it("accepts legacy Fast-Grid telemetry without a minimum-balance key", () => {
    const { MinimumAutoBalanceUSD: _minimum, ...legacyConfig } =
      panelConfig("grid-by-capik");
    expect(validateEaConfig("grid-by-capik", legacyConfig, false)).toBe(true);
    expect(validateEaConfig("grid-by-capik", legacyConfig, true)).toBe(false);
  });

  it("accepts HedgingTrap text fields and validates the rest as bounded numbers", () => {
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
      validateEaConfig(
        "hedgingtrap",
        { ...config, MinimumAutoBalanceUSD: 0 },
        true
      )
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
