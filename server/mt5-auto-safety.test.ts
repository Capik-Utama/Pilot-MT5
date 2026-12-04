import { describe, expect, it } from "vitest";
import {
  checkMinimumAutoBalance,
  DEFAULT_MINIMUM_AUTO_BALANCE,
  hedgingTrapMinimumAutoBalance,
} from "../shared/mt5-auto-safety";

describe("minimum AUTO balance", () => {
  it("defaults to 10 account units", () => {
    expect(DEFAULT_MINIMUM_AUTO_BALANCE).toBe(10);
    expect(checkMinimumAutoBalance(9.99, "USD", false).allowed).toBe(false);
    expect(checkMinimumAutoBalance(10, "USD", false).allowed).toBe(true);
    expect(checkMinimumAutoBalance(10.01, "USD", false).allowed).toBe(true);
  });

  it("converts the HedgingTrap default to 10 USD or 1000 USC raw units", () => {
    expect(hedgingTrapMinimumAutoBalance(10, "USD", false)).toBe(10);
    expect(hedgingTrapMinimumAutoBalance(10, "USC", true)).toBe(1000);
    expect(hedgingTrapMinimumAutoBalance(10, "IDC", true, 18000)).toBe(
      18_000_000
    );
    expect(hedgingTrapMinimumAutoBalance(10, "IDR", true, 18000)).toBe(
      18_000_000
    );
    expect(hedgingTrapMinimumAutoBalance(10, "USD", true)).toBeNull();
    expect(hedgingTrapMinimumAutoBalance(10, "EUR", false)).toBeNull();
    expect(hedgingTrapMinimumAutoBalance(1e12, "USC", true)).toBeNull();
    expect(hedgingTrapMinimumAutoBalance(1e12, "IDC", true)).toBeNull();
  });

  it("converts a user-configured HedgingTrap minimum using the account unit", () => {
    expect(hedgingTrapMinimumAutoBalance(25, "USD", false)).toBe(25);
    expect(hedgingTrapMinimumAutoBalance(25, "USC", true)).toBe(2500);
    expect(hedgingTrapMinimumAutoBalance(0, "USD", false)).toBeNull();
  });

  it("compares USC values directly without multiplying by 100", () => {
    expect(checkMinimumAutoBalance(9.99, "USC", true).allowed).toBe(false);
    expect(checkMinimumAutoBalance(10, "USC", true)).toMatchObject({
      allowed: true,
      unit: "USC",
      requiredBalance: 10,
    });
    expect(
      checkMinimumAutoBalance(18_000_000, "IDR", true, 18_000_000)
    ).toMatchObject({
      allowed: true,
      unit: "IDC",
      requiredBalance: 18_000_000,
    });
  });

  it("compares IDC values directly without multiplying by 100", () => {
    expect(checkMinimumAutoBalance(199_999_999, "IDC", true, 200_000_000).allowed).toBe(false);
    expect(checkMinimumAutoBalance(200_000_000, "IDC", true, 200_000_000)).toMatchObject({
      allowed: true,
      unit: "IDC",
      requiredBalance: 200_000_000,
    });
  });

  it("applies the configured raw account-unit minimum to every supported account", () => {
    expect(checkMinimumAutoBalance(24.99, "USD", false, 25).allowed).toBe(false);
    expect(checkMinimumAutoBalance(25, "USD", false, 25).allowed).toBe(true);
    expect(checkMinimumAutoBalance(24.99, "USC", true, 25).allowed).toBe(false);
    expect(checkMinimumAutoBalance(25, "USC", true, 25).allowed).toBe(true);
    expect(checkMinimumAutoBalance(199_999_999, "IDC", false, 200_000_000).allowed).toBe(false);
    expect(checkMinimumAutoBalance(200_000_000, "IDC", false, 200_000_000).allowed).toBe(true);
  });

  it("fails closed for unsupported or contradictory account currency metadata", () => {
    expect(checkMinimumAutoBalance(1000, "EUR", false).reason).toBe(
      "unsupported_currency"
    );
    expect(checkMinimumAutoBalance(10, "USD", true).allowed).toBe(false);
    expect(checkMinimumAutoBalance(Number.NaN, "USD", false).reason).toBe(
      "invalid_balance"
    );
  });
});
