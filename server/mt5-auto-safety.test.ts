import { describe, expect, it } from "vitest";
import { autoBalanceRejectionMessage, checkAutoAccountHealth } from "../shared/mt5-auto-safety";

describe("AUTO account health guard", () => {
  it("allows supported accounts with positive balance and equity", () => {
    expect(checkAutoAccountHealth(100, 95, "USD", false)).toMatchObject({ allowed: true, unit: "USD", reason: null });
    expect(checkAutoAccountHealth(1000, 900, "USC", true).allowed).toBe(true);
    expect(checkAutoAccountHealth(200_000_000, 190_000_000, "IDC", true).allowed).toBe(true);
  });

  it("locks AUTO when balance or equity is zero, negative, or invalid", () => {
    for (const [balance, equity] of [[0, 100], [-1, 100], [100, 0], [100, -1]] as number[][]) {
      expect(checkAutoAccountHealth(balance, equity, "USD", false)).toMatchObject({ allowed: false, reason: "unhealthy_account" });
    }
    expect(checkAutoAccountHealth(Number.NaN, 100, "USD", false).reason).toBe("invalid_balance");
    expect(checkAutoAccountHealth(100, Number.NaN, "USD", false).reason).toBe("invalid_balance");
  });

  it("keeps currency compatibility and contradictory metadata checks", () => {
    expect(checkAutoAccountHealth(100, 100, "EUR", false).reason).toBe("unsupported_currency");
    expect(checkAutoAccountHealth(100, 100, "USD", true).allowed).toBe(false);
    expect(autoBalanceRejectionMessage(checkAutoAccountHealth(0, 0, "USD", false), 0, 0, "USD", false)).toContain("MANUAL");
  });
});
