import { describe, expect, it } from "vitest";
import {
  AUTO_SAFETY_FAILURE_THRESHOLD,
  advanceAutoSafetyState,
  autoBalanceRejectionMessage,
  checkAutoAccountHealth,
  resolveTelemetryUserMode,
} from "../shared/mt5-auto-safety";

describe("AUTO account health guard", () => {
  it("allows supported accounts with positive balance and equity", () => {
    expect(checkAutoAccountHealth(100, 95, "USD", false)).toMatchObject({
      allowed: true,
      unit: "USD",
      reason: null,
    });
    expect(checkAutoAccountHealth(1000, 900, "USC", true).allowed).toBe(true);
    expect(checkAutoAccountHealth(200_000_000, 190_000_000, "IDC", true).allowed).toBe(true);
  });

  it("classifies invalid balance/equity without changing the selected mode", () => {
    for (const [balance, equity] of [[0, 100], [-1, 100], [100, 0], [100, -1]] as number[][]) {
      expect(checkAutoAccountHealth(balance, equity, "USD", false)).toMatchObject({
        allowed: false,
        reason: "unhealthy_account",
      });
    }
    expect(checkAutoAccountHealth(Number.NaN, 100, "USD", false).reason).toBe("invalid_balance");
    expect(checkAutoAccountHealth(100, Number.NaN, "USD", false).reason).toBe("invalid_balance");
    expect(autoBalanceRejectionMessage(checkAutoAccountHealth(0, 0, "USD", false), 0, 0, "USD", false)).not.toContain("MANUAL");
  });

  it("preserves the stored AUTO choice when legacy telemetry reports MANUAL with invalid data", () => {
    const invalid = checkAutoAccountHealth(Number.NaN, Number.NaN, "USD", false);
    expect(resolveTelemetryUserMode(null, "manual", "auto", invalid.allowed)).toBe("auto");
    expect(resolveTelemetryUserMode("manual", "manual", "auto", invalid.allowed)).toBe("manual");
    expect(resolveTelemetryUserMode(null, "manual", "auto", true)).toBe("manual");
  });

  it("preserves the stored mode while the EA is still syncing its remote mode", () => {
    expect(resolveTelemetryUserMode("manual", "manual", "auto", true, true)).toBe("auto");
    expect(resolveTelemetryUserMode("auto", "auto", "manual", true, true)).toBe("manual");
  });

  it("warns on early failures and blocks only after three consecutive telemetry samples", () => {
    const bad = checkAutoAccountHealth(0, 100, "USD", false);
    const first = advanceAutoSafetyState(0, bad);
    const second = advanceAutoSafetyState(first.consecutiveFailures, bad);
    const third = advanceAutoSafetyState(second.consecutiveFailures, bad);

    expect(first).toEqual({ consecutiveFailures: 1, status: "warning" });
    expect(second).toEqual({ consecutiveFailures: 2, status: "warning" });
    expect(third).toEqual({
      consecutiveFailures: AUTO_SAFETY_FAILURE_THRESHOLD,
      status: "blocked",
    });
  });

  it("resets the failure streak and permits AUTO recovery after valid telemetry", () => {
    const bad = checkAutoAccountHealth(0, 100, "USD", false);
    const warning = advanceAutoSafetyState(1, bad);
    const recovered = advanceAutoSafetyState(
      warning.consecutiveFailures,
      checkAutoAccountHealth(100, 90, "USD", false)
    );
    expect(recovered).toEqual({ consecutiveFailures: 0, status: "healthy" });
  });

  it("counts unsupported-currency telemetry toward the same consecutive-failure threshold", () => {
    const unsupported = checkAutoAccountHealth(100, 90, "EUR", false);
    const first = advanceAutoSafetyState(0, unsupported);
    const second = advanceAutoSafetyState(first.consecutiveFailures, unsupported);
    const third = advanceAutoSafetyState(second.consecutiveFailures, unsupported);
    expect(first.status).toBe("warning");
    expect(second.status).toBe("warning");
    expect(third).toEqual({
      consecutiveFailures: AUTO_SAFETY_FAILURE_THRESHOLD,
      status: "blocked",
    });
  });
});
