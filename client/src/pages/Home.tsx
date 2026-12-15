import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { FormEvent, PointerEvent as ReactPointerEvent } from "react";
import { motion } from "framer-motion";
import {
  Activity,
  ArrowDown,
  ArrowDownRight,
  ArrowUp,
  ArrowUpRight,
  Check,
  CircleDot,
  ClipboardList,
  Copy,
  Cpu,
  KeyRound,
  List,
  LogOut,
  Menu,
  Pencil,
  Radio,
  RefreshCw,
  Search,
  ShieldCheck,
  Signal,
  UserRound,
  Users,
  Wallet,
  X,
  Zap,
} from "lucide-react";
import { toast } from "sonner";
import { useAuth } from "@/_core/hooks/useAuth";
import { getSessionAuthorizationHeaders } from "@/const";
import { API_ORIGIN, apiUrl } from "@/lib/api";
import { formatCurrency as currency } from "@/lib/format-currency";
import { supabase } from "@/lib/supabase";
import { useTheme } from "@/contexts/ThemeContext";
import {
  EA_CONFIG_CONTRACTS,
  panelConfig,
} from "../../../shared/mt5-ea-config";
import type { EaPanel } from "../../../shared/mt5-ea-config";

type Action =
  | "auto"
  | "manual"
  | "buy"
  | "sell"
  | "close_buy"
  | "close_sell"
  | "close_profit"
  | "close_all"
  | "reset";
type EaConfigValue = number | string | boolean | "";
type EaConfig = Record<string, EaConfigValue>;
type Account = {
  id: string;
  label: string;
  broker_account_name: string | null;
  mt5_login: number | null;
  server_name: string | null;
  currency: string;
  token_hint: string;
  is_cent_account: boolean;
  display_currency: DisplayCurrency;
  display_rate: number;
  telemetry_received: boolean;
  balance: number;
  equity: number;
  max_dd_buy: number;
  max_dd_sell: number;
  ea_panel: EaPanel | string;
  basket_sl_set: number;
  basket_sl_type: "money" | "percent";
  basket_tp_set: number;
  daily_target_set: number;
  max_float_buy: number;
  max_float_sell: number;
  running_float: number;
  open_positions: number;
  pending_orders: number;
  ea_status: string;
  running: boolean;
  ea_mode: "auto" | "manual";
  auto_safety_status: "unknown" | "healthy" | "warning" | "blocked";
  auto_safety_failure_count: number;
  profit: number;
  floating_profit: number;
  latency_ms: number | null;
  last_seen_at: string | null;
  connection_status: "online" | "offline";
  telemetry_interval_ms: number;
  poll_interval_ms: number;
  ea_config?: EaConfig | null;
  commands: {
    id: string;
    action: Action;
    status: string;
    result_message: string | null;
    created_at: string;
    expires_at: string;
  }[];
};
const accountPanel = (account: Account): EaPanel =>
  account.ea_panel in EA_CONFIG_CONTRACTS
    ? (account.ea_panel as EaPanel)
    : "trend-by-capik";
function eaCardTitle(account: Account) {
  if (account.ea_panel === "hedgingtrap") return "****HedgingTrap****";
  return "***BreakTrend***";
}
function isTrendAccount(account: Account) {
  return account.ea_panel === "trend-by-capik";
}
type CardMetric = Pick<
  Account,
  | "id"
  | "currency"
  | "is_cent_account"
  | "display_currency"
  | "display_rate"
  | "max_dd_buy"
  | "basket_sl_set"
  | "daily_target_set"
  | "pending_orders"
  | "ea_status"
  | "running_float"
  | "profit"
  | "telemetry_received"
>;

type ConnectionToken = {
  id: string;
  label: string;
  token: string;
  token_hint: string;
  used: boolean;
  online: boolean;
  created_at: string;
};
type TokenListItem = {
  id: string;
  label: string;
  token_hint: string;
  token: string | null;
  used: boolean;
  online: boolean;
  created_at: string;
};
type AccessRole = "owner" | "read_only" | "staff";
type ManagedUser = {
  user_id: string;
  email: string;
  access_role: "read_only" | "staff";
  created_at: string;
  account_ids?: string[];
  account_labels?: string[];
};
type BackgroundCommand = {
  accountId: string;
  label: string;
  toastId: string | number;
  lastStatus: string;
  startedAt: number;
};
type ActivityLog = {
  id: string;
  account_id: string;
  account_label: string;
  action: Action | "config";
  status: string;
  result_message: string | null;
  created_at: string;
  completed_at: string | null;
  actor_name: string;
  actor_role: string;
};
type NetworkTrafficSample = {
  at: number;
  uploadedBytes: number;
  downloadedBytes: number;
};
type CardDragSession = {
  accountId: string;
  pointerId: number;
  startX: number;
  startY: number;
  grabOffsetX: number;
  grabOffsetY: number;
  shell: HTMLElement;
  baseVisibleIds: string[];
  baseOrder: string[];
  previewOrder: string[];
  ghost: HTMLElement | null;
  timer: number;
  active: boolean;
  targetId: string | null;
  cleanup: () => void;
};
function moveAccountOrder(
  sourceId: string,
  targetId: string,
  visibleIds: string[],
  orderIds: string[],
  accountIds: string[]
) {
  const sourceIndex = visibleIds.indexOf(sourceId);
  const targetIndex = visibleIds.indexOf(targetId);
  if (sourceIndex < 0 || targetIndex < 0 || sourceIndex === targetIndex)
    return null;

  const completeOrder = [...new Set([...orderIds, ...accountIds])];
  const nextVisibleIds = [...visibleIds];
  const [movedId] = nextVisibleIds.splice(sourceIndex, 1);
  nextVisibleIds.splice(targetIndex, 0, movedId);
  const visibleSlots = visibleIds
    .map(id => completeOrder.indexOf(id))
    .filter(index => index >= 0)
    .sort((a, b) => a - b);
  visibleSlots.forEach((slot, index) => {
    completeOrder[slot] = nextVisibleIds[index];
  });
  return completeOrder;
}
const EMPTY_CARDS_REFRESH_MS = 5_000;
const CARD_ORDER_SYNC_INTERVAL_MS = 10_000;
const CARD_ORDER_LOCAL_SETTLE_MS = 5_000;
const CARD_METRICS_REFRESH_MS = 500;
const DEFAULT_TELEMETRY_INTERVAL_MS = 1_000;
const DEFAULT_POLL_INTERVAL_MS = 1_000;
const actionLabel: Record<Action, string> = {
  auto: "Auto",
  manual: "Manual",
  buy: "BUY",
  sell: "SELL",
  close_buy: "Close Buy",
  close_sell: "Close Sell",
  close_profit: "Close Profit",
  close_all: "Close All",
  reset: "Reset All",
};
type DisplayCurrency = "USD" | "CENT" | "IDR";
function finiteNumber(value: unknown): number | null {
  const parsed =
    typeof value === "number"
      ? value
      : typeof value === "string" && value.trim()
        ? Number(value)
        : Number.NaN;
  return Number.isFinite(parsed) ? parsed : null;
}
function age(value: string | null) {
  if (!value) return "belum menerima heartbeat";
  const seconds = Math.max(
    0,
    Math.floor((Date.now() - Date.parse(value)) / 1000)
  );
  return seconds < 2
    ? "baru saja"
    : seconds < 60
      ? `${seconds} dtk lalu`
      : `${Math.floor(seconds / 60)} mnt lalu`;
}
function formatNetworkSpeed(bytesPerSecond: number) {
  return `${(bytesPerSecond / 1024).toFixed(2)} KB/s`;
}

function AccountRunningProfit({
  account,
  displayMode,
  onDragStart,
}: {
  account: Account;
  displayMode: DisplayCurrency;
  onDragStart: (
    event: ReactPointerEvent<HTMLElement>,
    accountId: string
  ) => void;
}) {
  const showMoney = (value: unknown) => {
    if (!account.telemetry_received) return "—";
    const parsed = finiteNumber(value);
    return parsed === null
      ? "INVALID"
      : currency(
          parsed,
          account.currency,
          displayMode,
          account.display_rate,
          account.is_cent_account
        );
  };
  return (
    <div
      className="pilot-metrics pilot-panel-metrics pilot-card-summary pilot-card-drag-handle"
      title="Tekan lama lalu geser dari area Running, Profit, atau Status untuk memindahkan kartu"
      onPointerDown={event => onDragStart(event, account.id)}
    >
      <div
        className={`metric-running ${account.running_float >= 0 ? "positive" : "negative"}`}
      >
        <span>Running</span>
        <strong>{showMoney(account.running_float)}</strong>
      </div>
      <div
        className={`metric-profit ${account.profit >= 0 ? "profit-positive" : "profit-negative"}`}
      >
        <span>Profit</span>
        <strong>{showMoney(account.profit)}</strong>
      </div>
      <div className="metric-status">
        <span>Status</span>
        <strong>
          {account.telemetry_received
            ? account.ea_status || (account.running ? "ACTIVE" : "MANUAL")
            : "MENUNGGU EA"}
        </strong>
      </div>
    </div>
  );
}

function AccountTelemetry({
  account,
  displayMode,
}: {
  account: Account;
  displayMode: DisplayCurrency;
}) {
  const config = account.ea_config ?? {};
  const looksLikeTrendByCapik =
    config.MagicBeli !== undefined &&
    config.MagicBeli === config.MagicJual &&
    config.JarakTrailingPending === 0;
  const isTrendByCapik =
    account.ea_panel === "trend-by-capik" || looksLikeTrendByCapik;
  const isHedgingTrap = account.ea_panel === "hedgingtrap";
  const isCentAccount =
    account.is_cent_account || /USC|IDC|CENT/i.test(account.currency);
  const showMoney = (value: unknown) => {
    if (!account.telemetry_received) return "—";
    const parsed = finiteNumber(value);
    return parsed === null
      ? "INVALID"
      : currency(
          parsed,
          account.currency,
          displayMode,
          account.display_rate,
          account.is_cent_account
        );
  };
  const trendBasketSlDisplay = !account.telemetry_received
    ? "—"
    : account.basket_sl_set > 0
      ? showMoney(account.basket_sl_set)
      : "DISABLED";
  const trendMaxFloatDdDisplay = !account.telemetry_received
    ? "—"
    : finiteNumber(account.max_dd_buy) === null
      ? "INVALID"
      : showMoney(account.max_dd_buy);
  const basketSlValue = finiteNumber(account.basket_sl_set);
  const basketSlDisplay = !account.telemetry_received
    ? "Basket SL Set: —"
    : account.basket_sl_type === "percent"
      ? basketSlValue === null
        ? "INVALID"
        : `-${basketSlValue.toFixed(1)}%`
      : `-${showMoney(account.basket_sl_set)}`;
  const hedgingMaxDdBuy = finiteNumber(account.max_dd_buy);
  const hedgingMaxDdSell = finiteNumber(account.max_dd_sell);
  const hedgingMaxDd =
    hedgingMaxDdBuy === null && hedgingMaxDdSell === null
      ? null
      : Math.min(hedgingMaxDdBuy ?? 0, hedgingMaxDdSell ?? 0);
  if (isHedgingTrap) {
    return (
      <>
        <div className="pilot-metrics pilot-panel-metrics pilot-config-telemetry">
          <div className="metric-sl">
            <span>SL</span>
            <strong>
              {!account.telemetry_received
                ? "—"
                : account.basket_sl_set > 0
                  ? showMoney(account.basket_sl_set)
                  : "DISABLED"}
            </strong>
          </div>
          <div className="metric-target">
            <span>Target Harian</span>
            <strong>
              {!account.telemetry_received
                ? "—"
                : account.daily_target_set > 0
                  ? showMoney(account.daily_target_set)
                  : "DISABLED"}
            </strong>
          </div>
          <div className="metric-float-buy">
            <span>Posisi Aktiv</span>
            <strong>
              {account.telemetry_received
                ? (finiteNumber(account.open_positions) ?? "INVALID")
                : "—"}
            </strong>
          </div>
          <div className="metric-float-sell">
            <span>Max DD</span>
            <strong>
              {hedgingMaxDd === null ? "INVALID" : showMoney(hedgingMaxDd)}
            </strong>
          </div>
          <div
            className={`metric-running ${account.running_float >= 0 ? "positive" : "negative"}`}
          >
            <span>Running</span>
            <strong>{showMoney(account.running_float)}</strong>
          </div>
          <div
            className={`metric-profit ${account.profit >= 0 ? "profit-positive" : "profit-negative"}`}
          >
            <span>Profit</span>
            <strong>{showMoney(account.profit)}</strong>
          </div>
          <div className="metric-status">
            <span>Status</span>
            <strong>
              {account.telemetry_received
                ? account.ea_status || (account.running ? "ACTIVE" : "MANUAL")
                : "MENUNGGU EA"}
            </strong>
          </div>
        </div>
      </>
    );
  }
  if (isTrendByCapik) {
    return (
      <>
        <div className="pilot-metrics pilot-panel-metrics pilot-config-telemetry">
          <div className="metric-sl">
            <span>Target SL</span>
            <strong>{trendBasketSlDisplay}</strong>
          </div>
          <div className="metric-float-buy">
            <span>Max Float/DD</span>
            <strong>{trendMaxFloatDdDisplay}</strong>
          </div>
          <div className="metric-float-sell">
            <span>Pending Orders</span>
            <strong>
              {account.telemetry_received
                ? (finiteNumber(account.pending_orders) ?? "—")
                : "—"}
            </strong>
          </div>
          <div
            className={`metric-running ${account.running_float >= 0 ? "positive" : "negative"}`}
          >
            <span>Running</span>
            <strong>{showMoney(account.running_float)}</strong>
          </div>
          <div
            className={`metric-profit ${account.profit >= 0 ? "profit-positive" : "profit-negative"}`}
          >
            <span>Profit</span>
            <strong>{showMoney(account.profit)}</strong>
          </div>
          <div className="metric-status">
            <span>Status</span>
            <strong>
              {account.telemetry_received
                ? account.ea_status || (account.running ? "ACTIVE" : "MANUAL")
                : "MENUNGGU EA"}
            </strong>
          </div>
        </div>
      </>
    );
  }
  return (
    <>
      <div className="pilot-metrics pilot-panel-metrics pilot-config-telemetry">
        <div className="metric-sl">
          <span>Basket SL Set</span>
          <strong>{basketSlDisplay}</strong>
        </div>
        <div className="metric-target">
          <span>Daily Target Set</span>
          <strong>
            {account.telemetry_received
              ? showMoney(account.daily_target_set)
              : "—"}
          </strong>
        </div>
        <div className="metric-float-buy">
          <span>Max Float Buy</span>
          <strong>{showMoney(account.max_float_buy)}</strong>
        </div>
        <div className="metric-float-sell">
          <span>Max Float Sell</span>
          <strong>{showMoney(account.max_float_sell)}</strong>
        </div>
        <div
          className={`metric-running ${account.running_float >= 0 ? "positive" : "negative"}`}
        >
          <span>Running</span>
          <strong>{showMoney(account.running_float)}</strong>
        </div>
        <div
          className={`metric-profit ${account.profit >= 0 ? "profit-positive" : "profit-negative"}`}
        >
          <span>Profit</span>
          <strong>{showMoney(account.profit)}</strong>
        </div>
        <div className="metric-status">
          <span>Status</span>
          <strong>
            {account.telemetry_received
              ? account.ea_status || (account.running ? "ACTIVE" : "MANUAL")
              : "MENUNGGU EA"}
          </strong>
        </div>
      </div>
    </>
  );
}
export default function Home() {
  const { theme, setTheme } = useTheme();
  const { user, loading: authLoading, logout, refresh } = useAuth();
  const [loginEmail, setLoginEmail] = useState("");
  const [loginPassword, setLoginPassword] = useState("");
  const [loginPending, setLoginPending] = useState(false);
  const [loginError, setLoginError] = useState("");
  const [accessRole, setAccessRole] = useState<AccessRole | null>(null);
  const [accessLoading, setAccessLoading] = useState(true);
  const [accessMessage, setAccessMessage] = useState("");
  const accessCheckUserRef = useRef<string | null | undefined>(undefined);
  const [accounts, setAccounts] = useState<Account[]>([]);
  const [accountOrderIds, setAccountOrderIds] = useState<string[]>([]);
  const [dragPreviewAccountOrderIds, setDragPreviewAccountOrderIds] =
    useState<string[] | null>(null);
  const [draggingAccountId, setDraggingAccountId] = useState<string | null>(
    null
  );
  const [dropTargetAccountId, setDropTargetAccountId] = useState<string | null>(
    null
  );
  const accountOrderIdsRef = useRef<string[]>([]);
  const accountIdsRef = useRef<string[]>([]);
  const filteredAccountIdsRef = useRef<string[]>([]);
  const lastAccountOrderChangeAtRef = useRef(0);
  const accountOrderSaveChainRef = useRef(Promise.resolve());
  const pendingAccountOrderRef = useRef<string[] | null>(null);
  const userIdRef = useRef<string | null>(null);
  const cardDragSessionRef = useRef<CardDragSession | null>(null);
  const [loadingAccounts, setLoadingAccounts] = useState(false);
  const metricsRequestInFlight = useRef(false);
  const networkTraffic = useRef<NetworkTrafficSample[]>([]);
  const [networkRates, setNetworkRates] = useState({
    uploadedBytesPerSecond: 0,
    downloadedBytesPerSecond: 0,
  });
  const [showTokenGenerate, setShowTokenGenerate] = useState(false);
  const [tokenCount, setTokenCount] = useState("1");
  const [tokenModal, setTokenModal] = useState<ConnectionToken[] | null>(null);
  const [showTokenList, setShowTokenList] = useState(false);
  const [tokenList, setTokenList] = useState<TokenListItem[]>([]);
  const [loadingTokens, setLoadingTokens] = useState(false);
  const [selectedTokenIds, setSelectedTokenIds] = useState<string[]>([]);
  const [deletingTokens, setDeletingTokens] = useState(false);
  const tokenListRequestId = useRef(0);
  const [copied, setCopied] = useState(false);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [busyAccountIds, setBusyAccountIds] = useState<Set<string>>(
    () => new Set()
  );
  const backgroundCommands = useRef(new Map<string, BackgroundCommand>());
  const [currencyModes, setCurrencyModes] = useState<
    Record<string, DisplayCurrency>
  >({});
  const [accountSearch, setAccountSearch] = useState("");
  const [connectionFilter, setConnectionFilter] = useState<
    "all" | "online" | "offline"
  >("all");
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [activePage, setActivePage] = useState<"dashboard" | "logs">(
    "dashboard"
  );
  const [activityLogs, setActivityLogs] = useState<ActivityLog[]>([]);
  const [loadingLogs, setLoadingLogs] = useState(false);
  const [editingAccount, setEditingAccount] = useState<Account | null>(null);
  const [editingAccountLabel, setEditingAccountLabel] = useState("");
  const [editingConfig, setEditingConfig] = useState<EaConfig>(
    panelConfig("trend-by-capik")
  );
  const [savingConfig, setSavingConfig] = useState(false);
  const [editingTelemetryIntervalMs, setEditingTelemetryIntervalMs] = useState(
    DEFAULT_TELEMETRY_INTERVAL_MS
  );
  const [editingPollIntervalMs, setEditingPollIntervalMs] = useState(1000);
  const [savingPollInterval, setSavingPollInterval] = useState(false);
  const [savingAccountLabel, setSavingAccountLabel] = useState(false);
  const [deleteConfirmation, setDeleteConfirmation] = useState("");
  const [deletingAccount, setDeletingAccount] = useState(false);
  useEffect(() => {
    if (!editingAccount) return;
    const handleKeyDown = (event: KeyboardEvent) => {
      if (
        event.key === "Escape" &&
        !savingConfig &&
        !savingPollInterval &&
        !savingAccountLabel &&
        !deletingAccount
      ) {
        event.preventDefault();
        setEditingAccount(null);
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [
    editingAccount,
    savingConfig,
    savingPollInterval,
    savingAccountLabel,
    deletingAccount,
  ]);
  const [showUserManager, setShowUserManager] = useState(false);
  const [showProfileEditor, setShowProfileEditor] = useState(false);
  const [profileEmail, setProfileEmail] = useState("");
  const [profileName, setProfileName] = useState("");
  const [profilePassword, setProfilePassword] = useState("");
  const [savingProfile, setSavingProfile] = useState(false);
  const [managedUsers, setManagedUsers] = useState<ManagedUser[]>([]);
  const [loadingUsers, setLoadingUsers] = useState(false);
  const [newUserEmail, setNewUserEmail] = useState("");
  const [newUserRole, setNewUserRole] = useState<"read_only" | "staff">(
    "read_only"
  );
  const [selectedStaffAccountIds, setSelectedStaffAccountIds] = useState<
    string[]
  >([]);
  const [creatingUser, setCreatingUser] = useState(false);

  useEffect(() => {
    if (!user?.id) {
      accountOrderIdsRef.current = [];
      setAccountOrderIds([]);
      return;
    }
    try {
      const stored = localStorage.getItem(`pilot-account-order:${user.id}`);
      const parsed: unknown = stored ? JSON.parse(stored) : [];
      const localOrder =
        Array.isArray(parsed) && parsed.every(id => typeof id === "string")
          ? parsed
          : [];
      accountOrderIdsRef.current = localOrder;
      setAccountOrderIds(localOrder);
    } catch {
      accountOrderIdsRef.current = [];
      setAccountOrderIds([]);
    }
  }, [user?.id]);

  useEffect(
    () => () => {
      const session = cardDragSessionRef.current;
      if (!session) return;
      window.clearTimeout(session.timer);
      session.cleanup();
      cardDragSessionRef.current = null;
    },
    []
  );

  useEffect(() => {
    const updateRates = () => {
      const now = Date.now();
      const windowStart = now - 5_000;
      const recent = networkTraffic.current.filter(
        sample => sample.at >= windowStart
      );
      networkTraffic.current = recent;
      setNetworkRates({
        uploadedBytesPerSecond:
          recent.reduce((sum, sample) => sum + sample.uploadedBytes, 0) / 5,
        downloadedBytesPerSecond:
          recent.reduce((sum, sample) => sum + sample.downloadedBytes, 0) / 5,
      });
    };
    const timer = window.setInterval(updateRates, 1_000);
    return () => window.clearInterval(timer);
  }, []);

  const callApi = useCallback(
    async (
      path: string,
      method = "GET",
      body?: unknown,
      timeoutMs?: number
    ) => {
      const serializedBody =
        body === undefined ? undefined : JSON.stringify(body);
      const routeUrl = apiUrl(`/api/mt5${path}`);
      const headers: Record<string, string> =
        await getSessionAuthorizationHeaders();
      if (serializedBody !== undefined)
        headers["Content-Type"] = "application/json";
      const requestHeaderText = Object.entries(headers)
        .map(
          ([key, value]) => `${key}: ${value}
`
        )
        .join("");
      const uploadedBytes = new TextEncoder().encode(`${method} ${routeUrl}
${requestHeaderText}
${serializedBody ?? ""}`).byteLength;
      const controller = timeoutMs ? new AbortController() : null;
      const timeoutId = controller
        ? window.setTimeout(() => controller.abort(), timeoutMs)
        : null;
      try {
        const response = await fetch(routeUrl, {
          method,
          headers,
          ...(path === "/dashboard/tokens" ||
          path === "/dashboard/account-order"
            ? { cache: "no-store" as const }
            : {}),
          ...(serializedBody === undefined ? {} : { body: serializedBody }),
          ...(controller ? { signal: controller.signal } : {}),
        });
        const responseHeaderText = Array.from(response.headers.entries())
          .map(
            ([key, value]) => `${key}: ${value}
`
          )
          .join("");
        const downloadedBodyBytes = await response
          .clone()
          .arrayBuffer()
          .then(buffer => buffer.byteLength)
          .catch(() => 0);
        const downloadedBytes =
          new TextEncoder().encode(responseHeaderText).byteLength +
          downloadedBodyBytes;
        networkTraffic.current.push({
          at: Date.now(),
          uploadedBytes,
          downloadedBytes,
        });
        const result =
          response.status === 204
            ? null
            : await response.json().catch(() => null);
        if (!response.ok) {
          if (response.status === 401) void logout();
          throw new Error(
            result?.error ?? `Permintaan gagal (${response.status}).`
          );
        }
        return result;
      } catch (error) {
        if (controller?.signal.aborted) {
          const seconds = Math.round((timeoutMs ?? 0) / 1000);
          throw new Error(
            `Server tidak merespons dalam ${seconds} detik. Periksa koneksi internet, lalu coba lagi.`
          );
        }
        throw error;
      } finally {
        if (timeoutId !== null) window.clearTimeout(timeoutId);
      }
    },
    [logout]
  );

  const loadAccess = useCallback(async () => {
    if (!user) {
      setAccessRole(null);
      setAccessMessage("");
      setAccessLoading(false);
      setAccounts([]);
      return;
    }
    setAccessLoading(true);
    setAccessMessage("");
    setAccessRole(null);
    try {
      const result = await callApi(
        "/dashboard/session",
        "GET",
        undefined,
        15000
      );
      setAccessRole(result.role as AccessRole);
    } catch (error) {
      setAccessRole(null);
      setAccounts([]);
      setAccessMessage(
        error instanceof Error
          ? error.message
          : "Hak akses belum diberikan oleh owner."
      );
    } finally {
      setAccessLoading(false);
    }
  }, [callApi, user]);

  useEffect(() => {
    const openId = user?.openId ?? null;
    if (accessCheckUserRef.current === openId) return;
    accessCheckUserRef.current = openId;
    void loadAccess();
  }, [loadAccess, user?.openId]);

  const loadAccounts = useCallback(async () => {
    if (!user) return;
    setLoadingAccounts(true);
    try {
      const result = await callApi("/dashboard/accounts");
      const nextAccounts = Array.isArray(result?.accounts)
        ? result.accounts
        : [];
      setAccounts(nextAccounts);
      const availableIds = new Set(
        nextAccounts.map((account: Account) => account.id)
      );
      try {
        const orderRequestStartedAt = Date.now();
        const orderResult = await callApi("/dashboard/account-order");
        const serverOrder = Array.isArray(orderResult?.account_order)
          ? orderResult.account_order.filter(
              (id: unknown): id is string => typeof id === "string"
            )
          : [];
        const canApplyServerOrder =
          !cardDragSessionRef.current &&
          !pendingAccountOrderRef.current &&
          lastAccountOrderChangeAtRef.current <= orderRequestStartedAt &&
          Date.now() - lastAccountOrderChangeAtRef.current >=
            CARD_ORDER_LOCAL_SETTLE_MS;
        if (canApplyServerOrder) {
          if (serverOrder.length) {
            accountOrderIdsRef.current = serverOrder;
            setAccountOrderIds(serverOrder);
          } else {
            const legacyOrder = accountOrderIdsRef.current.filter(id =>
              availableIds.has(id)
            );
            accountOrderIdsRef.current = legacyOrder;
            setAccountOrderIds(legacyOrder);
            if (legacyOrder.length) {
              void callApi("/dashboard/account-order", "PATCH", {
                accountOrder: legacyOrder,
              }).catch(() => undefined);
            }
          }
        }
      } catch {
        // Card ordering is optional; it must not hide successfully loaded accounts.
        const fallbackOrder = accountOrderIdsRef.current.filter(id =>
          availableIds.has(id)
        );
        accountOrderIdsRef.current = fallbackOrder;
        setAccountOrderIds(fallbackOrder);
      }
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Data akun tidak dapat dimuat."
      );
    } finally {
      setLoadingAccounts(false);
    }
  }, [callApi, user]);

  const hasTelemetryCards = accounts.some(
    account => account.telemetry_received
  );
  const metricsRefreshIntervalMs = hasTelemetryCards
    ? Math.max(
        CARD_METRICS_REFRESH_MS,
        Math.min(
          ...accounts
            .filter(account => account.telemetry_received)
            .map(
              account =>
                account.telemetry_interval_ms ?? DEFAULT_TELEMETRY_INTERVAL_MS
            )
        )
      )
    : CARD_METRICS_REFRESH_MS;
  const accountRefreshIntervalMs = EMPTY_CARDS_REFRESH_MS;

  useEffect(() => {
    if (!user || !accessRole) {
      if (!user) setAccounts([]);
      return;
    }
    void loadAccounts();
    const fallbackTimer = window.setInterval(
      () => void loadAccounts(),
      accountRefreshIntervalMs
    );
    return () => window.clearInterval(fallbackTimer);
  }, [accessRole, accountRefreshIntervalMs, loadAccounts, user]);

  useEffect(() => {
    const userId = user?.id;
    if (!userId || !accessRole) return;

    let active = true;
    let requestInFlight = false;
    const syncAccountOrder = async () => {
      if (
        !active ||
        requestInFlight ||
        document.visibilityState !== "visible" ||
        cardDragSessionRef.current ||
        pendingAccountOrderRef.current
      )
        return;
      requestInFlight = true;
      try {
        const result = await callApi("/dashboard/account-order");
        if (
          !active ||
          cardDragSessionRef.current ||
          pendingAccountOrderRef.current ||
          Date.now() - lastAccountOrderChangeAtRef.current < 3_000
        )
          return;
        const serverOrder: string[] = Array.isArray(result?.account_order)
          ? [
              ...new Set<string>(
                result.account_order.filter(
                  (id: unknown): id is string => typeof id === "string"
                )
              ),
            ]
          : [];
        if (!serverOrder.length) return;

        const currentOrder = accountOrderIdsRef.current;
        const hasChanged =
          currentOrder.length !== serverOrder.length ||
          serverOrder.some((id, index) => currentOrder[index] !== id);
        if (!hasChanged) return;

        accountOrderIdsRef.current = serverOrder;
        setAccountOrderIds(serverOrder);
        try {
          localStorage.setItem(
            `pilot-account-order:${userId}`,
            JSON.stringify(serverOrder)
          );
        } catch {
          // Server state remains authoritative if local storage is unavailable.
        }
      } catch {
        // Retry on the next interval; this background sync should stay quiet.
      } finally {
        requestInFlight = false;
      }
    };

    const syncWhenVisible = () => {
      if (document.visibilityState === "visible") void syncAccountOrder();
    };
    void syncAccountOrder();
    const timer = window.setInterval(
      () => void syncAccountOrder(),
      CARD_ORDER_SYNC_INTERVAL_MS
    );
    document.addEventListener("visibilitychange", syncWhenVisible);
    window.addEventListener("focus", syncWhenVisible);
    return () => {
      active = false;
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", syncWhenVisible);
      window.removeEventListener("focus", syncWhenVisible);
    };
  }, [accessRole, callApi, user?.id]);

  const loadCardMetrics = useCallback(async () => {
    if (!user || metricsRequestInFlight.current) return;
    metricsRequestInFlight.current = true;
    try {
      const result = await callApi(
        "/dashboard/metrics",
        "GET",
        undefined,
        10_000
      );
      const metrics = new Map<string, CardMetric>();
      for (const item of (result.metrics ?? []) as unknown[]) {
        if (!item || typeof item !== "object") continue;
        const metric = item as Partial<CardMetric>;
        const runningFloat = finiteNumber(metric.running_float);
        const profit = finiteNumber(metric.profit);
        const maxDdBuy = finiteNumber(metric.max_dd_buy);
        const basketSlSet = finiteNumber(metric.basket_sl_set);
        const dailyTargetSet = finiteNumber(metric.daily_target_set);
        const pendingOrders = finiteNumber(metric.pending_orders);
        if (
          typeof metric.id !== "string" ||
          typeof metric.currency !== "string" ||
          typeof metric.is_cent_account !== "boolean" ||
          typeof metric.telemetry_received !== "boolean" ||
          runningFloat === null ||
          profit === null ||
          maxDdBuy === null ||
          basketSlSet === null ||
          dailyTargetSet === null ||
          pendingOrders === null ||
          typeof metric.display_currency !== "string" ||
          typeof metric.display_rate !== "number" ||
          typeof metric.ea_status !== "string"
        )
          continue;
        metrics.set(metric.id, {
          id: metric.id,
          currency: metric.currency,
          is_cent_account: metric.is_cent_account,
          display_currency: metric.display_currency as DisplayCurrency,
          display_rate: metric.display_rate,
          max_dd_buy: maxDdBuy,
          basket_sl_set: basketSlSet,
          daily_target_set: dailyTargetSet,
          pending_orders: pendingOrders,
          ea_status: metric.ea_status,
          running_float: runningFloat,
          profit,
          telemetry_received: metric.telemetry_received,
        });
      }
      setAccounts(current => {
        let changed = false;
        const next = current.map(account => {
          const metric = metrics.get(account.id);
          if (!metric) return account;
          if (
            account.currency === metric.currency &&
            account.is_cent_account === metric.is_cent_account &&
            account.display_currency === metric.display_currency &&
            account.display_rate === metric.display_rate &&
            account.max_dd_buy === metric.max_dd_buy &&
            account.basket_sl_set === metric.basket_sl_set &&
            account.daily_target_set === metric.daily_target_set &&
            account.pending_orders === metric.pending_orders &&
            account.ea_status === metric.ea_status &&
            account.running_float === metric.running_float &&
            account.profit === metric.profit &&
            account.telemetry_received === metric.telemetry_received
          )
            return account;
          changed = true;
          return {
            ...account,
            currency: metric.currency,
            is_cent_account: metric.is_cent_account,
            display_currency: metric.display_currency,
            display_rate: metric.display_rate,
            max_dd_buy: metric.max_dd_buy,
            basket_sl_set: metric.basket_sl_set,
            daily_target_set: metric.daily_target_set,
            pending_orders: metric.pending_orders,
            ea_status: metric.ea_status,
            running_float: metric.running_float,
            profit: metric.profit,
            telemetry_received: metric.telemetry_received,
          };
        });
        return changed ? next : current;
      });
    } catch {
      // Retry on the next tick without producing a toast every second.
    } finally {
      metricsRequestInFlight.current = false;
    }
  }, [callApi, user]);

  useEffect(() => {
    if (!user || !accessRole || !hasTelemetryCards) return;
    void loadCardMetrics();
    const metricsTimer = window.setInterval(
      () => void loadCardMetrics(),
      metricsRefreshIntervalMs
    );
    return () => window.clearInterval(metricsTimer);
  }, [
    accessRole,
    hasTelemetryCards,
    loadCardMetrics,
    metricsRefreshIntervalMs,
    user,
  ]);

  useEffect(() => {
    if (!backgroundCommands.current.size) return;
    for (const [commandId, pending] of backgroundCommands.current) {
      const command = accounts
        .find(account => account.id === pending.accountId)
        ?.commands.find(item => item.id === commandId);
      if (!command) {
        if (Date.now() - pending.startedAt > 65_000) {
          toast.error(
            `${pending.label}: belum ada konfirmasi hasil dari EA. Periksa koneksi dan status di MT5.`,
            { id: pending.toastId, duration: 8000 }
          );
          backgroundCommands.current.delete(commandId);
        }
        continue;
      }
      if (
        ["queued", "delivered", "accepted"].includes(command.status) &&
        Date.parse(command.expires_at) <= Date.now()
      ) {
        toast.error(
          `${pending.label}: EA belum memberi hasil sebelum batas waktu. Periksa status di MT5.`,
          { id: pending.toastId, duration: 8000 }
        );
        backgroundCommands.current.delete(commandId);
        continue;
      }
      if (command.status === "delivered" || command.status === "accepted") {
        if (pending.lastStatus !== command.status) {
          pending.lastStatus = command.status;
          toast.loading(`${pending.label}: diterima EA, sedang diproses…`, {
            id: pending.toastId,
            duration: Number.POSITIVE_INFINITY,
          });
        }
        continue;
      }
      if (command.status === "succeeded") {
        const detail = command.result_message?.trim();
        toast.success(
          `${pending.label} berhasil${detail ? ` — ${detail}` : "."}`,
          { id: pending.toastId, duration: 6000 }
        );
        backgroundCommands.current.delete(commandId);
      } else if (command.status === "failed") {
        const detail = command.result_message?.trim();
        toast.error(`${pending.label} gagal${detail ? `: ${detail}` : "."}`, {
          id: pending.toastId,
          duration: 8000,
        });
        backgroundCommands.current.delete(commandId);
      } else if (command.status === "expired") {
        toast.error(
          `${pending.label} kedaluwarsa: EA tidak mengonfirmasi perintah.`,
          { id: pending.toastId, duration: 8000 }
        );
        backgroundCommands.current.delete(commandId);
      }
    }
  }, [accounts]);

  const canWrite = accessRole === "owner";
  const canUseCardActions = accessRole === "owner" || accessRole === "staff";

  const onlineCount = useMemo(
    () =>
      accounts.filter(account => account.connection_status === "online").length,
    [accounts]
  );
  const averagePingMs = useMemo(() => {
    const values = accounts
      .filter(
        account =>
          account.connection_status === "online" &&
          account.telemetry_received &&
          account.latency_ms !== null &&
          Number.isFinite(account.latency_ms)
      )
      .map(account => account.latency_ms as number);
    return values.length
      ? Math.round(
          values.reduce((total, value) => total + value, 0) / values.length
        )
      : null;
  }, [accounts]);
  const filteredAccounts = useMemo(() => {
    const query = accountSearch.trim().toLocaleLowerCase();
    const matchingAccounts = accounts.filter(account => {
      const searchable = [
        account.label,
        account.broker_account_name,
        account.server_name,
        account.mt5_login?.toString(),
      ]
        .filter(Boolean)
        .join(" ")
        .toLocaleLowerCase();
      const matchesSearch = !query || searchable.includes(query);
      const matchesConnection =
        connectionFilter === "all" ||
        account.connection_status === connectionFilter;
      return matchesSearch && matchesConnection;
    });
    const activeOrderIds = dragPreviewAccountOrderIds ?? accountOrderIds;
    if (!activeOrderIds.length) return matchingAccounts;
    const order = new Map(activeOrderIds.map((id, index) => [id, index]));
    return matchingAccounts
      .map((account, index) => ({ account, index }))
      .sort(
        (a, b) =>
          (order.get(a.account.id) ?? Number.MAX_SAFE_INTEGER) -
            (order.get(b.account.id) ?? Number.MAX_SAFE_INTEGER) ||
          a.index - b.index
      )
      .map(({ account }) => account);
  }, [
    accounts,
    accountSearch,
    connectionFilter,
    accountOrderIds,
    dragPreviewAccountOrderIds,
  ]);

  accountOrderIdsRef.current = accountOrderIds;
  accountIdsRef.current = accounts.map(account => account.id);
  filteredAccountIdsRef.current = filteredAccounts.map(account => account.id);
  userIdRef.current = user?.id ?? null;

  const persistAccountOrder = (completeOrder: string[]) => {
    lastAccountOrderChangeAtRef.current = Date.now();
    accountOrderIdsRef.current = completeOrder;
    setAccountOrderIds(completeOrder);
    const ownerId = userIdRef.current;
    if (ownerId) {
      const queuedOrder = [...completeOrder];
      pendingAccountOrderRef.current = queuedOrder;
      try {
        localStorage.setItem(
          `pilot-account-order:${ownerId}`,
          JSON.stringify(queuedOrder)
        );
      } catch {
        toast.error("Urutan kartu tidak dapat disimpan di perangkat ini.");
      }
      accountOrderSaveChainRef.current = accountOrderSaveChainRef.current
        .catch(() => undefined)
        .then(async () => {
          if (userIdRef.current !== ownerId) {
            if (pendingAccountOrderRef.current === queuedOrder) {
              pendingAccountOrderRef.current = null;
            }
            return;
          }
          try {
            await callApi("/dashboard/account-order", "PATCH", {
              accountOrder: queuedOrder,
            });
            if (pendingAccountOrderRef.current === queuedOrder) {
              pendingAccountOrderRef.current = null;
            }
          } catch (error) {
            if (pendingAccountOrderRef.current === queuedOrder) {
              pendingAccountOrderRef.current = null;
            }
            toast.error(
              error instanceof Error
                ? error.message
                : "Urutan kartu tidak dapat disimpan ke server."
            );
          }
        });
    }
  };

  const startCardDrag = (
    event: ReactPointerEvent<HTMLElement>,
    accountId: string
  ) => {
    if (event.button !== 0 || cardDragSessionRef.current) return;
    const shell = event.currentTarget.closest<HTMLElement>(
      "[data-account-card-id]"
    );
    if (!shell) return;
    const shellRect = shell.getBoundingClientRect();
    const pointerId = event.pointerId;
    const baseVisibleIds = [...filteredAccountIdsRef.current];
    const baseOrder = [
      ...new Set([...accountOrderIdsRef.current, ...accountIdsRef.current]),
    ];
    const session: CardDragSession = {
      accountId,
      pointerId,
      startX: event.clientX,
      startY: event.clientY,
      grabOffsetX: event.clientX - shellRect.left,
      grabOffsetY: event.clientY - shellRect.top,
      shell,
      baseVisibleIds,
      baseOrder,
      previewOrder: [...baseOrder],
      ghost: null,
      timer: 0,
      active: false,
      targetId: accountId,
      cleanup: () => {},
    };

    const finish = (shouldCommit: boolean) => {
      if (cardDragSessionRef.current !== session) return;
      window.clearTimeout(session.timer);
      session.cleanup();
      cardDragSessionRef.current = null;
      setDraggingAccountId(null);
      setDropTargetAccountId(null);
      setDragPreviewAccountOrderIds(null);
      const previewChanged =
        session.previewOrder.length !== session.baseOrder.length ||
        session.previewOrder.some(
          (id, index) => session.baseOrder[index] !== id
        );
      if (shouldCommit && session.active && previewChanged) {
        persistAccountOrder(session.previewOrder);
      }
    };
    const onPointerMove = (moveEvent: PointerEvent) => {
      if (moveEvent.pointerId !== pointerId) return;
      const distance = Math.hypot(
        moveEvent.clientX - session.startX,
        moveEvent.clientY - session.startY
      );
      if (!session.active && distance > 10) {
        finish(false);
        return;
      }
      if (!session.active) return;
      moveEvent.preventDefault();
      if (session.ghost) {
        session.ghost.style.transform = `translate3d(${moveEvent.clientX - session.startX}px, ${moveEvent.clientY - session.startY}px, 0) scale(1.035)`;
      }
      const target = document
        .elementFromPoint(moveEvent.clientX, moveEvent.clientY)
        ?.closest<HTMLElement>("[data-account-card-id]");
      const targetId = target?.dataset.accountCardId ?? null;
      if (targetId && targetId !== session.targetId) {
        session.targetId = targetId;
        setDropTargetAccountId(targetId);
        const previewOrder = moveAccountOrder(
          session.accountId,
          targetId,
          session.baseVisibleIds,
          session.baseOrder,
          accountIdsRef.current
        );
        session.previewOrder = previewOrder ?? [...session.baseOrder];
        setDragPreviewAccountOrderIds(session.previewOrder);
      }
    };
    const onPointerUp = (upEvent: PointerEvent) => {
      if (upEvent.pointerId === pointerId) finish(true);
    };
    const onPointerCancel = (cancelEvent: PointerEvent) => {
      if (cancelEvent.pointerId === pointerId) finish(false);
    };
    session.cleanup = () => {
      window.removeEventListener("pointermove", onPointerMove);
      window.removeEventListener("pointerup", onPointerUp);
      window.removeEventListener("pointercancel", onPointerCancel);
      session.ghost?.remove();
      session.shell.classList.remove("is-drag-placeholder");
    };
    cardDragSessionRef.current = session;
    window.addEventListener("pointermove", onPointerMove, { passive: false });
    window.addEventListener("pointerup", onPointerUp);
    window.addEventListener("pointercancel", onPointerCancel);
    session.timer = window.setTimeout(() => {
      if (cardDragSessionRef.current !== session) return;
      session.active = true;
      const rect = session.shell.getBoundingClientRect();
      const ghost = session.shell.cloneNode(true) as HTMLElement;
      ghost.classList.remove("is-drop-target", "is-drag-placeholder");
      ghost.classList.add("is-dragging", "pilot-card-drag-ghost");
      ghost.removeAttribute("data-account-card-id");
      ghost.setAttribute("aria-hidden", "true");
      ghost.querySelectorAll("[id]").forEach(element =>
        element.removeAttribute("id")
      );
      ghost.style.left = `${rect.left}px`;
      ghost.style.top = `${rect.top}px`;
      ghost.style.width = `${rect.width}px`;
      ghost.style.height = `${rect.height}px`;
      ghost.style.transform = "scale(1.035)";
      document.body.appendChild(ghost);
      session.ghost = ghost;
      session.shell.classList.add("is-drag-placeholder");
      setDraggingAccountId(accountId);
      setDropTargetAccountId(accountId);
      setDragPreviewAccountOrderIds(session.baseOrder);
    }, 450);
  };

  const loadActivityLogs = useCallback(async () => {
    if (!user) return;
    setLoadingLogs(true);
    try {
      const result = await callApi("/dashboard/logs");
      setActivityLogs(result.logs ?? []);
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Log aktivitas gagal dimuat."
      );
    } finally {
      setLoadingLogs(false);
    }
  }, [callApi, user]);

  useEffect(() => {
    if (activePage === "logs") void loadActivityLogs();
  }, [activePage, loadActivityLogs]);

  const openUserManager = async () => {
    if (!canWrite) return;
    setShowUserManager(true);
    setLoadingUsers(true);
    try {
      const result = await callApi("/dashboard/users");
      setManagedUsers(result.users ?? []);
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Daftar pengguna gagal dimuat."
      );
    } finally {
      setLoadingUsers(false);
    }
  };
  const openProfileEditor = () => {
    if (!user) return;
    setProfileEmail(user.email);
    setProfileName(user.name === user.email ? "" : user.name);
    setProfilePassword("");
    setShowProfileEditor(true);
  };
  const saveProfile = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || !user || savingProfile) return;
    const name = profileName.trim();
    const email = profileEmail.trim().toLowerCase();
    if (!email || !/^\S+@\S+\.\S+$/.test(email)) {
      toast.error("Email login tidak valid.");
      return;
    }
    if (name.length < 1 || name.length > 200) {
      toast.error("Nama harus diisi, maksimal 200 karakter.");
      return;
    }
    if (profilePassword && profilePassword.length < 8) {
      toast.error("Kata sandi baru minimal 8 karakter.");
      return;
    }
    setSavingProfile(true);
    try {
      const updates: {
        email?: string;
        data: { name: string };
        password?: string;
      } = {
        data: { name },
      };
      if (email !== user.email.toLowerCase()) updates.email = email;
      if (profilePassword) updates.password = profilePassword;
      const { error } = await supabase.auth.updateUser(updates);
      if (error) throw error;
      const profileResponse = await fetch(
        apiUrl("/api/mt5/dashboard/profile"),
        {
          method: "PATCH",
          headers: {
            "Content-Type": "application/json",
            ...(await getSessionAuthorizationHeaders()),
          },
        }
      );
      if (!profileResponse.ok) {
        const payload = (await profileResponse.json().catch(() => null)) as {
          error?: string;
        } | null;
        throw new Error(payload?.error || "Profil aplikasi belum tersinkron.");
      }
      await refresh();
      setProfilePassword("");
      setShowProfileEditor(false);
      toast.success(
        profilePassword
          ? "Profil dan kata sandi berhasil diperbarui."
          : "Profil berhasil diperbarui."
      );
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Profil tidak dapat diperbarui."
      );
    } finally {
      setSavingProfile(false);
    }
  };

  const createReadOnlyUser = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!canWrite || creatingUser) return;
    const invitedEmail = newUserEmail.trim().toLowerCase();
    setCreatingUser(true);
    try {
      await callApi("/dashboard/users", "POST", {
        email: invitedEmail,
        accessRole: newUserRole,
        accountIds: newUserRole === "staff" ? selectedStaffAccountIds : [],
      });
      setNewUserEmail("");
      setNewUserRole("read_only");
      setSelectedStaffAccountIds([]);
      const refreshed = await callApi("/dashboard/users");
      setManagedUsers(refreshed.users ?? []);
      toast.success(
        `Undangan Supabase untuk ${invitedEmail} berhasil dikirim.`
      );
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Akses pengguna gagal diberikan."
      );
    } finally {
      setCreatingUser(false);
    }
  };

  const revokeManagedUser = async (emailToRevoke: string) => {
    if (
      !canWrite ||
      !window.confirm(`Cabut akses MT5 Pilot untuk ${emailToRevoke}?`)
    )
      return;
    try {
      await callApi(
        `/dashboard/users/${encodeURIComponent(emailToRevoke)}`,
        "DELETE"
      );
      setManagedUsers(current =>
        current.filter(item => item.email !== emailToRevoke)
      );
      toast.success(`Akses ${emailToRevoke} dicabut.`);
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Akses pengguna gagal dicabut."
      );
    }
  };

  const trackBackgroundCommand = (
    accountId: string,
    commandId: string,
    label: string
  ) => {
    const toastId = toast.loading(`${label}: dikirim, menunggu EA…`, {
      duration: Number.POSITIVE_INFINITY,
    });
    backgroundCommands.current.set(commandId, {
      accountId,
      label,
      toastId,
      lastStatus: "queued",
      startedAt: Date.now(),
    });
  };

  const loadTokens = useCallback(async () => {
    if (!user || !canWrite) return null;
    const requestId = ++tokenListRequestId.current;
    setLoadingTokens(true);
    try {
      const result = await callApi("/dashboard/tokens");
      if (requestId !== tokenListRequestId.current) return null;
      if (!Array.isArray(result?.tokens))
        throw new Error("Respons daftar token dari server tidak valid.");
      const tokens = result.tokens as TokenListItem[];
      setTokenList(tokens);
      setSelectedTokenIds(current =>
        current.filter(id => tokens.some(item => item.id === id))
      );
      return tokens;
    } catch (error) {
      if (requestId !== tokenListRequestId.current) return null;
      toast.error(
        error instanceof Error ? error.message : "Daftar token gagal dimuat."
      );
      return null;
    } finally {
      if (requestId === tokenListRequestId.current) setLoadingTokens(false);
    }
  }, [callApi, canWrite, user]);

  const copyInventoryToken = async (item: TokenListItem) => {
    if (!item.token) {
      toast.error(
        "Token lama hanya tersimpan sebagai hash dan tidak dapat dipulihkan. Generate token baru untuk EA tambahan."
      );
      return;
    }
    try {
      await navigator.clipboard.writeText(item.token);
      toast.success(`Token ${item.label} disalin.`);
    } catch {
      toast.error("Clipboard tidak tersedia. Salin token dari teks di layar.");
    }
  };

  const deleteSelectedTokens = async () => {
    if (!canWrite || deletingTokens || !selectedTokenIds.length) return;
    const selected = tokenList.filter(item =>
      selectedTokenIds.includes(item.id)
    );
    if (!selected.length) {
      setSelectedTokenIds([]);
      return;
    }
    const onlineCount = selected.filter(item => item.online).length;
    const statusWarning = onlineCount
      ? ` ${onlineCount} token sedang ONLINE menurut status terakhir.`
      : "";
    if (
      !window.confirm(
        `Hapus ${selected.length} token terpilih?${statusWarning} Tindakan ini mencabut koneksi/kontrol Pilot dan menghapus kartu EA; terminal MT5 dan EA tetap berjalan, tetapi tidak lagi terhubung ke Pilot. Tindakan ini tidak dapat dibatalkan.`
      )
    )
      return;
    setDeletingTokens(true);
    try {
      await callApi("/dashboard/tokens", "DELETE", {
        ids: selected.map(item => item.id),
      });
      const removedIds = new Set(selected.map(item => item.id));
      setTokenList(current => current.filter(item => !removedIds.has(item.id)));
      setSelectedTokenIds([]);
      await loadAccounts();
      toast.success(`${selected.length} token berhasil dihapus.`);
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Token gagal dihapus."
      );
    } finally {
      setDeletingTokens(false);
    }
  };

  const generateTokens = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const requestedCount = Number(tokenCount);
    if (
      !Number.isInteger(requestedCount) ||
      requestedCount < 1 ||
      requestedCount > 10
    ) {
      toast.error("Jumlah token harus berupa angka bulat dari 1 sampai 10.");
      return;
    }
    setBusyAction("create");
    try {
      if (!canWrite)
        throw new Error("Akun ini tidak dapat membuat token EA.");
      const result = await callApi("/dashboard/tokens", "POST", {
        count: requestedCount,
      });
      if (
        !Array.isArray(result?.tokens) ||
        result.tokens.length !== requestedCount
      )
        throw new Error("Server tidak mengembalikan token yang diminta.");
      const newTokenIds = new Set<string>(result.tokens.map((item: ConnectionToken) => item.id));
      setTokenList(current => [
        ...result.tokens.filter(
          (item: ConnectionToken) => !current.some(existing => existing.id === item.id)
        ),
        ...current,
      ]);
      setShowTokenGenerate(false);
      setTokenModal(result.tokens ?? []);
      setTokenCount("1");
      const refreshed = await loadTokens();
      if (
        !refreshed ||
        [...newTokenIds].some(
          id => !refreshed.some(item => item.id === id)
        )
      )
        throw new Error("Token dibuat, tetapi belum muncul di daftar server. Coba Refresh list.");
      await loadAccounts();
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Token gagal dibuat."
      );
    } finally {
      setBusyAction(null);
    }
  };

  const sendAction = async (account: Account, action: Action) => {
    if (!canUseCardActions) {
      toast.error("Role ini tidak dapat mengirim perintah EA.");
      return;
    }
    if (account.connection_status !== "online") {
      toast.error("EA harus online untuk menerima perintah.");
      return;
    }
    setBusyAccountIds(current => new Set(current).add(account.id));
    try {
      const result = await callApi(
        `/dashboard/accounts/${account.id}/commands`,
        "POST",
        { action }
      );
      if (!result.command?.id)
        throw new Error(
          "Perintah tersimpan, tetapi ID pemantauan tidak diterima."
        );
      trackBackgroundCommand(
        account.id,
        result.command.id,
        `Perintah ${actionLabel[action]}`
      );
      await loadAccounts();
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Perintah tidak dapat dikirim."
      );
    } finally {
      setBusyAccountIds(current => {
        const next = new Set(current);
        next.delete(account.id);
        return next;
      });
    }
  };

  const openConfigEditor = (account: Account) => {
    if (!canWrite) return;
    setEditingAccount(account);
    setEditingAccountLabel(account.label);
    setEditingTelemetryIntervalMs(
      account.telemetry_interval_ms ?? DEFAULT_TELEMETRY_INTERVAL_MS
    );
    setEditingPollIntervalMs(
      account.poll_interval_ms ?? DEFAULT_POLL_INTERVAL_MS
    );
    setDeleteConfirmation("");
    setEditingConfig(panelConfig(accountPanel(account), account.ea_config));
  };

  const saveConfig = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!canWrite) {
      toast.error("Akun read-only tidak dapat mengubah parameter EA.");
      return;
    }
    if (!editingAccount || savingPollInterval) return;
    if (Object.values(editingConfig).some(value => value === "")) {
      toast.error(
        "Parameter yang dikosongkan belum dapat dikirim. Isi nilainya kembali sebelum menyimpan."
      );
      return;
    }
    setSavingConfig(true);
    try {
      const accountId = editingAccount.id;
      const result = await callApi(
        `/dashboard/accounts/${accountId}/config`,
        "POST",
        { config: editingConfig }
      );
      if (!result.command?.id)
        throw new Error(
          "Konfigurasi tersimpan, tetapi ID pemantauan tidak diterima."
        );
      trackBackgroundCommand(
        accountId,
        result.command.id,
        "Simpan parameter EA"
      );
      setEditingAccount(null);
      await loadAccounts();
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Konfigurasi EA gagal disimpan."
      );
    } finally {
      setSavingConfig(false);
    }
  };

  const savePollingInterval = async () => {
    if (!canWrite || !editingAccount || savingPollInterval || savingConfig)
      return;
    if (![500, 1000, 2000].includes(editingTelemetryIntervalMs)) {
      toast.error("Pilih interval telemetry yang tersedia.");
      return;
    }
    if (![500, 1000, 2000].includes(editingPollIntervalMs)) {
      toast.error("Pilih interval polling yang tersedia.");
      return;
    }
    setSavingPollInterval(true);
    try {
      const accountId = editingAccount.id;
      await callApi(`/dashboard/accounts/${accountId}/polling`, "PATCH", {
        telemetryIntervalMs: editingTelemetryIntervalMs,
        pollIntervalMs: editingPollIntervalMs,
      });
      setAccounts(current =>
        current.map(account =>
          account.id === accountId
            ? {
                ...account,
                telemetry_interval_ms: editingTelemetryIntervalMs,
                poll_interval_ms: editingPollIntervalMs,
              }
            : account
        )
      );
      setEditingAccount(current =>
        current?.id === accountId
          ? {
              ...current,
              telemetry_interval_ms: editingTelemetryIntervalMs,
              poll_interval_ms: editingPollIntervalMs,
            }
          : current
      );
      toast.success(
        `Interval disimpan: telemetry ${editingTelemetryIntervalMs} ms, perintah ${editingPollIntervalMs} ms. EA menerapkannya saat polling berikutnya.`
      );
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Interval polling gagal disimpan."
      );
    } finally {
      setSavingPollInterval(false);
    }
  };

  const saveAccountLabel = async () => {
    if (!canWrite || !editingAccount || savingPollInterval) return;
    const label = editingAccountLabel.trim();
    if (!label || label.length > 80) {
      toast.error("Nama kartu harus berisi 1–80 karakter.");
      return;
    }
    setSavingAccountLabel(true);
    try {
      const result = await callApi(
        `/dashboard/accounts/${editingAccount.id}`,
        "PATCH",
        { label }
      );
      setEditingAccount(current =>
        current ? { ...current, label: result.account.label } : current
      );
      setEditingAccountLabel(result.account.label);
      toast.success("Nama kartu berhasil diperbarui.");
      void loadAccounts();
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Nama kartu gagal diperbarui."
      );
    } finally {
      setSavingAccountLabel(false);
    }
  };

  const deleteAccountFromPilot = async () => {
    if (
      !canWrite ||
      !editingAccount ||
      deleteConfirmation.trim().toUpperCase() !== "HAPUS" ||
      savingPollInterval
    )
      return;
    setDeletingAccount(true);
    try {
      const accountId = editingAccount.id;
      const result = await callApi(
        `/dashboard/accounts/${accountId}`,
        "DELETE",
        { confirm: "HAPUS" }
      );
      setAccounts(current =>
        current.filter(account => account.id !== accountId)
      );
      for (const [commandId, pending] of backgroundCommands.current) {
        if (pending.accountId === accountId) {
          toast.error(
            `${pending.label} dibatalkan karena kartu EA dihapus dari Pilot.`,
            { id: pending.toastId, duration: 8000 }
          );
          backgroundCommands.current.delete(commandId);
        }
      }
      setEditingAccount(null);
      setDeleteConfirmation("");
      toast.success(
        result?.message ??
          "EA dihapus dari Pilot. EA di terminal MT5 tidak dihentikan."
      );
    } catch (error) {
      setDeleteConfirmation("");
      toast.error(
        error instanceof Error
          ? error.message
          : "EA tidak dapat dihapus dari Pilot."
      );
    } finally {
      setDeletingAccount(false);
    }
  };

  const copyToken = async () => {
    if (!tokenModal?.length) return;
    try {
      await navigator.clipboard.writeText(
        tokenModal.map(item => `${item.label}: ${item.token}`).join("\n")
      );
      setCopied(true);
      toast.success("Token disalin.");
    } catch {
      toast.error("Clipboard tidak tersedia. Salin token secara manual.");
    }
  };

  const submitLogin = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (loginPending) return;
    setLoginPending(true);
    setLoginError("");
    try {
      if (!supabase) throw new Error("Layanan login belum dikonfigurasi.");
      const { error } = await supabase.auth.signInWithPassword({
        email: loginEmail.trim(),
        password: loginPassword,
      });
      if (error) throw new Error("Email atau kata sandi tidak valid.");
      setLoginPassword("");
      await refresh();
    } catch (error) {
      setLoginError(
        error instanceof Error
          ? error.message
          : "Email atau kata sandi tidak valid."
      );
    } finally {
      setLoginPending(false);
    }
  };

  if (authLoading)
    return (
      <main className="pilot-loading">
        <Activity size={20} />
        <span>MENYIAPKAN MT5 PILOT</span>
      </main>
    );

  if (!user)
    return (
      <main className="pilot-auth-page" data-theme={theme}>
        <a className="pilot-brand" href="/">
          <span className="pilot-brand-mark">
            <Activity size={19} />
          </span>
          <span>
            <strong>
              MT5 <i>PILOT</i>
            </strong>
            <small>PRIVATE EA WORKSPACE</small>
          </span>
        </a>
        <section className="pilot-auth-card">
          <div className="pilot-kicker">
            <span /> LOGIN AMAN · SUPABASE
          </div>
          <h1>Masuk ke MT5 Pilot</h1>
          <p>
            Masuk menggunakan akun Supabase Auth yang telah diundang owner.
            Akses dashboard dibatasi berdasarkan role dan akun.
          </p>
          <form className="pilot-auth-form" onSubmit={submitLogin}>
            <label>
              Email
              <input
                type="email"
                autoComplete="username"
                required
                maxLength={320}
                value={loginEmail}
                onChange={event => setLoginEmail(event.target.value)}
                placeholder="nama@contoh.com"
              />
            </label>
            <label>
              Kata sandi
              <input
                type="password"
                autoComplete="current-password"
                required
                value={loginPassword}
                onChange={event => setLoginPassword(event.target.value)}
                placeholder="Masukkan kata sandi"
              />
            </label>
            {loginError && (
              <p className="pilot-auth-error" role="alert">
                {loginError}
              </p>
            )}
            <button
              className="pilot-auth-submit"
              disabled={loginPending || !supabase}
            >
              {loginPending ? "Memeriksa akses…" : "Masuk"}
            </button>
          </form>
          <div className="pilot-security">
            <ShieldCheck size={15} /> Kredensial diverifikasi oleh Supabase
            Auth; aplikasi tidak menyimpan password.
          </div>
        </section>
        <footer className="pilot-auth-footer">
          MT5 PILOT <span>·</span> KONEKSI AKUN MT5
        </footer>
      </main>
    );

  if (accessLoading)
    return (
      <main className="pilot-loading">
        <Activity size={20} />
        <span>MEMERIKSA AKSES MT5 PILOT</span>
      </main>
    );
  if (!accessRole)
    return (
      <main className="pilot-auth-page" data-theme={theme}>
        <a className="pilot-brand" href="/">
          <span className="pilot-brand-mark">
            <Activity size={19} />
          </span>
          <span>
            <strong>
              MT5 <i>PILOT</i>
            </strong>
            <small>PRIVATE EA WORKSPACE</small>
          </span>
        </a>
        <section className="pilot-auth-card">
          <div className="pilot-kicker">
            <span /> AKSES BELUM DIBERIKAN
          </div>
          <h1>Hubungi owner</h1>
          <p>
            {accessMessage ||
              "Email ini belum terdaftar di MT5 Pilot. Minta owner menambahkan akses untuk email yang sama."}
          </p>
          <div className="pilot-auth-actions">
            <button
              className="pilot-primary-button"
              type="button"
              onClick={() => void loadAccess()}
              disabled={accessLoading}
            >
              Coba lagi <RefreshCw size={16} />
            </button>
            <button
              className="pilot-secondary-button"
              type="button"
              onClick={() => void logout()}
            >
              Keluar <LogOut size={16} />
            </button>
          </div>
        </section>
      </main>
    );

  return (
    <main className="pilot-dashboard" data-theme={theme}>
      <header className="pilot-topbar">
        <a className="pilot-brand" href="/">
          <span className="pilot-brand-mark">
            <Activity size={19} />
          </span>
          <span>
            <strong>
              MT5 <i>PILOT</i>
            </strong>
            <small>PRIVATE EA WORKSPACE</small>
          </span>
        </a>
        <div className="pilot-topbar-tools">
          <div
            className="pilot-link-status"
            title="Estimasi byte header dan payload request/respons Pilot API selama 5 detik terakhir. Ping adalah rata-rata RTT heartbeat dari EA yang online."
            aria-label={`Kecepatan komunikasi Pilot dan EA: unggah ${formatNetworkSpeed(networkRates.uploadedBytesPerSecond)}, unduh ${formatNetworkSpeed(networkRates.downloadedBytesPerSecond)}; ping rata-rata ${averagePingMs === null ? "belum tersedia" : `${averagePingMs} milidetik`}`}
          >
            <div className="pilot-link-speed">
              <span className="pilot-link-title">KECEPATAN PILOT ↔ EA</span>
              <div className="pilot-link-rates">
                <span className="pilot-link-rate pilot-link-upload">
                  <ArrowUp size={12} aria-hidden="true" />
                  {formatNetworkSpeed(networkRates.uploadedBytesPerSecond)}
                </span>
                <span className="pilot-link-rate pilot-link-download">
                  <ArrowDown size={12} aria-hidden="true" />
                  {formatNetworkSpeed(networkRates.downloadedBytesPerSecond)}
                </span>
              </div>
            </div>
            <span className="pilot-link-divider" aria-hidden="true" />
            <div className="pilot-link-ping">
              <Signal size={15} aria-hidden="true" />
              <span>
                <small>PING AVG</small>
                <strong>
                  {averagePingMs === null ? "—" : `${averagePingMs} ms`}
                </strong>
              </span>
            </div>
          </div>
          <button
            className="pilot-menu-button pilot-icon-button"
            title="Buka menu"
            aria-label="Buka menu"
            aria-expanded={sidebarOpen}
            onClick={() => setSidebarOpen(true)}
          >
            <Menu size={19} />
          </button>
        </div>
      </header>
      {sidebarOpen && (
        <button
          className="pilot-sidebar-backdrop"
          aria-label="Tutup menu"
          onClick={() => setSidebarOpen(false)}
        />
      )}
      <aside
        className={`pilot-sidebar ${sidebarOpen ? "open" : ""}`}
        aria-hidden={!sidebarOpen}
      >
        <div className="pilot-sidebar-head">
          <div>
            <span className="pilot-kicker">
              <span /> MENU PANEL
            </span>
            <strong>MT5 PILOT</strong>
          </div>
          <button
            className="pilot-icon-button"
            title="Tutup menu"
            aria-label="Tutup menu"
            onClick={() => setSidebarOpen(false)}
          >
            <X size={17} />
          </button>
        </div>
        <div className="pilot-sidebar-status">
          <span className={onlineCount ? "is-live" : "is-waiting"} />
          <strong>
            {onlineCount}/{accounts.length} EA ONLINE
          </strong>
          <button
            className="pilot-icon-button"
            title="Segarkan sekarang"
            aria-label="Segarkan sekarang"
            onClick={() => void loadAccounts()}
          >
            <RefreshCw
              size={14}
              className={loadingAccounts ? "pilot-spin" : ""}
            />
          </button>
        </div>
        <div className="pilot-sidebar-section">
          <label className="pilot-search-box pilot-sidebar-search">
            <Search size={14} aria-hidden="true" />
            <input
              type="search"
              value={accountSearch}
              onChange={event => setAccountSearch(event.target.value)}
              placeholder="Cari panel EA…"
              aria-label="Cari akun EA"
            />
          </label>
          <select
            className="pilot-filter-select pilot-sidebar-filter"
            value={connectionFilter}
            onChange={event =>
              setConnectionFilter(
                event.target.value as "all" | "online" | "offline"
              )
            }
            aria-label="Filter status koneksi"
          >
            <option value="all">Semua</option>
            <option value="online">Online</option>
            <option value="offline">Offline</option>
          </select>
          {canWrite && (
            <button
              className="pilot-add-button pilot-sidebar-add"
              onClick={() => {
                setShowTokenGenerate(true);
                setSidebarOpen(false);
              }}
            >
              <KeyRound size={15} /> Generate Token
            </button>
          )}
        </div>
        {canWrite && (
          <button
            type="button"
            className="pilot-add-button pilot-sidebar-add"
            onClick={() => {
              setShowTokenList(true);
              setSidebarOpen(false);
              void loadTokens();
            }}
          >
            <List size={15} /> List Token
          </button>
        )}
        <button
          type="button"
          className="pilot-add-button pilot-sidebar-add"
          onClick={() => {
            setActivePage("logs");
            setSidebarOpen(false);
          }}
        >
          <ClipboardList size={15} /> Log aktivitas
        </button>
        {accessRole !== "staff" && (
          <div className="pilot-sidebar-section pilot-settings-section">
            <span className="pilot-kicker">PREFERENSI</span>
            <label className="pilot-sidebar-setting">
              <span>Tema</span>
              <select
                value={theme}
                onChange={event => setTheme(event.target.value as typeof theme)}
              >
                <option value="dark">Gelap (default)</option>
                <option value="light">Terang</option>
                <option value="blue-black">Biru hitam</option>
                <option value="blue-white">Biru putih</option>
              </select>
            </label>
            <button
              className="pilot-add-button pilot-sidebar-add"
              disabled={!canWrite}
              title={
                canWrite
                  ? "Kelola pengguna"
                  : "Hanya owner yang dapat mengelola pengguna"
              }
              onClick={() => void openUserManager()}
            >
              <Users size={15} /> Kelola pengguna
            </button>
          </div>
        )}
        <button
          type="button"
          className="pilot-add-button pilot-sidebar-add"
          onClick={openProfileEditor}
        >
          <UserRound size={15} /> Edit akun saya
        </button>
        <div className="pilot-sidebar-account">
          <span className="pilot-owner-pill">
            <ShieldCheck size={14} />{" "}
            {accessRole === "read_only"
              ? "AKSES READ ONLY"
              : accessRole === "staff"
                ? "AKSES STAFF"
                : accessRole === "owner"
                  ? "AKSES OWNER"
                  : "MEMERIKSA AKSES"}
          </span>
          <button
            className="pilot-sidebar-logout"
            onClick={() => void logout()}
          >
            <LogOut size={15} /> Keluar
          </button>
        </div>
      </aside>
      <section className="pilot-main">
        {activePage === "logs" ? (
          <section className="pilot-log-page">
            <div className="pilot-page-heading">
              <div>
                <span className="pilot-kicker">
                  <span /> AUDIT AKTIVITAS
                </span>
                <h1>Log aktivitas</h1>
                <p>
                  Riwayat perintah yang dikirim dari Pilot dan pengguna
                  terdaftar ke EA.
                </p>
              </div>
              <button
                type="button"
                className="pilot-icon-button"
                title="Muat ulang log"
                aria-label="Muat ulang log"
                onClick={() => void loadActivityLogs()}
              >
                <RefreshCw
                  size={15}
                  className={loadingLogs ? "pilot-spin" : ""}
                />
              </button>
            </div>
            {loadingLogs && !activityLogs.length ? (
              <div className="pilot-log-empty">Memuat log aktivitas…</div>
            ) : activityLogs.length ? (
              <div className="pilot-log-list">
                {activityLogs.map(log => {
                  const date = new Date(log.created_at);
                  const action =
                    log.action === "config"
                      ? "Edit parameter EA"
                      : actionLabel[log.action];
                  const role =
                    log.actor_role === "staff"
                      ? "staff"
                      : log.actor_role === "read_only"
                        ? "read-only"
                        : log.actor_role === "operator"
                          ? "pengguna"
                          : "owner";
                  return (
                    <article className="pilot-log-entry" key={log.id}>
                      <div className="pilot-log-icon">
                        <ClipboardList size={15} />
                      </div>
                      <div className="pilot-log-content">
                        <strong>
                          {action} oleh{" "}
                          {log.actor_role === "operator"
                            ? role
                            : `${role} ${log.actor_name}`}
                        </strong>
                        <span>
                          {log.account_label} ·{" "}
                          {date.toLocaleDateString("id-ID", {
                            day: "2-digit",
                            month: "long",
                            year: "numeric",
                          })}
                          ,{" "}
                          {date.toLocaleTimeString("id-ID", {
                            hour: "2-digit",
                            minute: "2-digit",
                          })}
                        </span>
                        {log.result_message && (
                          <small>{log.result_message}</small>
                        )}
                      </div>
                      <b className={`pilot-log-status status-${log.status}`}>
                        {log.status}
                      </b>
                    </article>
                  );
                })}
              </div>
            ) : (
              <div className="pilot-log-empty">Belum ada aktivitas.</div>
            )}
          </section>
        ) : (
          <>
            {accounts.length === 0 && !loadingAccounts ? (
              <section className="pilot-empty">
                <div className="pilot-empty-icon">
                  <Radio size={24} />
                </div>
                <div className="pilot-kicker">BELUM ADA KONEKSI</div>
                <h2>Hubungkan EA_by_Capik</h2>
                <p>
                  Buat token koneksi untuk akun MT5. Setelah token dimasukkan ke
                  EA dan WebRequest diizinkan di MT5, saldo, equity, drawdown,
                  profit, dan status EA akan muncul di sini.
                </p>
                <small>
                  Belum ada data akun yang dikirim atau disimulasikan.
                </small>
              </section>
            ) : null}

            <div className="pilot-account-list">
              {filteredAccounts.map(account => {
                const online = account.connection_status === "online";
                const autoSafetyLabel =
                  account.auto_safety_status === "blocked"
                    ? `AUTO LOCKED ${account.auto_safety_failure_count}/3`
                    : account.auto_safety_status === "warning"
                      ? `AUTO CHECK ${account.auto_safety_failure_count}/3`
                      : account.auto_safety_status === "healthy"
                        ? null
                        : "ACCOUNT CHECK PENDING";
                const canEditEaConfig = canWrite;
                const disabled =
                  !canUseCardActions ||
                  !online ||
                  !account.telemetry_received ||
                  busyAccountIds.has(account.id);
                const displayMode =
                  currencyModes[account.id] ?? account.display_currency;
                return (
                  <motion.div
                    initial={false}
                    layout="position"
                    transition={{ layout: { duration: 0.22, ease: "easeOut" } }}
                    className={`pilot-account-shell${draggingAccountId === account.id ? " is-dragging" : ""}${dropTargetAccountId === account.id && draggingAccountId !== account.id ? " is-drop-target" : ""}`}
                    data-account-card-id={account.id}
                    key={account.id}
                  >
                    <div className="pilot-account-identity">
                      <span
                        className={`pilot-identity-led ${online ? "online" : "offline"}`}
                        aria-label={online ? "Online" : "Offline"}
                      />
                      <span className="pilot-account-broker-name">
                        {account.broker_account_name?.trim() ||
                          "Menunggu nama akun dari EA"}
                      </span>
                      {!online && (
                        <span className="pilot-connection-badge offline">
                          TELEMETRY OFFLINE
                        </span>
                      )}
                      {autoSafetyLabel && (
                        <span className={`pilot-safety-badge ${account.auto_safety_status}`}>
                          {autoSafetyLabel}
                        </span>
                      )}
                    </div>
                    <article className="pilot-account-card">
                      <div className="pilot-account-header">
                        {canEditEaConfig ? (
                          <button
                            type="button"
                            className="pilot-account-title pilot-edit-title"
                            onClick={() => openConfigEditor(account)}
                            title="Edit seluruh parameter EA"
                          >
                            <span>
                              <h3>{eaCardTitle(account)}</h3>
                            </span>
                          </button>
                        ) : (
                          <div className="pilot-account-title pilot-edit-title pilot-staff-card-title">
                            <span>
                              <h3>{eaCardTitle(account)}</h3>
                            </span>
                          </div>
                        )}
                      </div>
                      {!canUseCardActions && (
                        <div className="pilot-readonly-note">
                          AKSES READ ONLY · tombol aksi dinonaktifkan
                        </div>
                      )}
                      <div className="pilot-panel-buttons">
                        <div className="pilot-button-row">
                          <button
                            className={`mode ${account.ea_mode === "manual" ? "selected" : ""}`}
                            disabled={disabled}
                            onClick={() => void sendAction(account, "manual")}
                          >
                            MANUAL
                          </button>
                          <button
                            className={`mode ${account.ea_mode === "auto" ? "selected" : ""}`}
                            disabled={disabled}
                            onClick={() => void sendAction(account, "auto")}
                          >
                            AUTO
                          </button>
                        </div>
                        <div className="pilot-button-row">
                          <button
                            className="trade-sell"
                            disabled={disabled}
                            onClick={() => void sendAction(account, "sell")}
                          >
                            SELL
                          </button>
                          <button
                            className="trade-buy"
                            disabled={disabled}
                            onClick={() => void sendAction(account, "buy")}
                          >
                            BUY
                          </button>
                        </div>
                        <div className="pilot-button-row">
                          <button
                            className="close-sell"
                            disabled={disabled}
                            onClick={() =>
                              void sendAction(account, "close_sell")
                            }
                          >
                            CLOSE SELL
                          </button>
                          <button
                            className="close-buy"
                            disabled={disabled}
                            onClick={() =>
                              void sendAction(account, "close_buy")
                            }
                          >
                            CLOSE BUY
                          </button>
                        </div>
                        <div className="pilot-button-row">
                          <button
                            className="close-profit"
                            disabled={disabled}
                            onClick={() =>
                              void sendAction(account, "close_profit")
                            }
                          >
                            CLOSE PROFIT
                          </button>
                          <button
                            className="close-all"
                            disabled={disabled}
                            onClick={() =>
                              void sendAction(account, "close_all")
                            }
                          >
                            CLOSE ALL
                          </button>
                        </div>
                        <div
                          className="pilot-currency-row"
                          aria-label="Mata uang tampilan"
                        >
                          {(["USD", "IDR", "CENT"] as const).map(mode => (
                            <button
                              key={mode}
                              className={displayMode === mode ? "selected" : ""}
                              onClick={() =>
                                setCurrencyModes(current => ({
                                  ...current,
                                  [account.id]: mode,
                                }))
                              }
                            >
                              {mode}
                            </button>
                          ))}
                        </div>
                      </div>
                      <AccountRunningProfit
                        account={account}
                        displayMode={displayMode}
                        onDragStart={startCardDrag}
                      />
                      <div className="pilot-reset-row">
                        <button
                          className="reset-all"
                          disabled={disabled}
                          onClick={() => void sendAction(account, "reset")}
                        >
                          RESET ALL
                        </button>
                      </div>
                    </article>
                  </motion.div>
                );
              })}
            </div>
            {accounts.length > 0 && filteredAccounts.length === 0 && (
              <div className="pilot-search-empty">
                <span>
                  Tidak ada panel EA yang cocok dengan pencarian atau filter.
                </span>
                <button
                  onClick={() => {
                    setAccountSearch("");
                    setConnectionFilter("all");
                  }}
                >
                  Hapus filter
                </button>
              </div>
            )}
            <footer className="pilot-copyright">
              © 2026 MT5 PILOT by CapikBinGozel - PRIVATE EA WORKSPACE
            </footer>
          </>
        )}
      </section>

      {showTokenGenerate && (
        <div
          className="pilot-modal-backdrop"
          onMouseDown={event => {
            if (event.target === event.currentTarget) setShowTokenGenerate(false);
          }}
        >
          <section className="pilot-modal" role="dialog" aria-modal="true" aria-labelledby="pilot-generate-title">
            <button className="pilot-modal-x" aria-label="Tutup" onClick={() => setShowTokenGenerate(false)}>
              <X size={18} />
            </button>
            <div className="pilot-kicker">TOKEN EA</div>
            <h2 id="pilot-generate-title">Generate Token</h2>
            <p>Masukkan jumlah token yang ingin dibuat. Token hanya ditampilkan sekali setelah dibuat, jadi simpan sebelum menutup dialog.</p>
            <form onSubmit={generateTokens}>
              <label>
                Jumlah token
                <input
                  type="number"
                  min={1}
                  max={10}
                  step={1}
                  required
                  value={tokenCount}
                  onChange={event => setTokenCount(event.target.value)}
                />
              </label>
              <div className="pilot-info compact">
                <ShieldCheck size={14} />
                <span>Setiap token berstatus READY sampai digunakan oleh EA. Setelah EA terhubung, token muncul sebagai USED atau ONLINE di List Token.</span>
              </div>
              <div className="pilot-modal-actions">
                <button type="button" className="pilot-cancel" onClick={() => setShowTokenGenerate(false)}>Batal</button>
                <button className="pilot-add-button" disabled={busyAction === "create"}>
                  {busyAction === "create" ? "Generating…" : "Generate Token"}
                </button>
              </div>
            </form>
          </section>
        </div>
      )}

      {tokenModal?.length ? (
        <div className="pilot-modal-backdrop">
          <section className="pilot-modal" role="dialog" aria-modal="true" aria-labelledby="pilot-token-title">
            <div className="pilot-success"><Check size={19} /></div>
            <div className="pilot-kicker">TOKEN BERHASIL DIBUAT</div>
            <h2 id="pilot-token-title">Token EA Anda</h2>
            <p>Salin token berikut dan masukkan ke EA yang sesuai. Token hanya ditampilkan sekali.</p>
            <div className="pilot-token-list">
              {tokenModal.map(item => (
                <div className="pilot-token-box" key={item.token}>
                  <span>{item.label}</span>
                  <code>{item.token}</code>
                </div>
              ))}
            </div>
            <div className="pilot-setup">
              <strong>Pengaturan koneksi EA</strong>
              <span>PilotApiBaseUrl =</span>
              <code>{typeof window !== "undefined" ? apiUrl("/api/mt5") : "/api/mt5"}</code>
              <span>EAConnectionToken = token yang dipilih</span>
              <span>MetaTrader → Tools → Options → Expert Advisors → izinkan WebRequest untuk:</span>
              <code>{typeof window !== "undefined" ? API_ORIGIN : "HTTPS API URL"}</code>
            </div>
            <div className="pilot-modal-actions">
              <button className="pilot-cancel" onClick={() => void copyToken()}>{copied ? "Token disalin" : "Salin semua token"}</button>
              <button className="pilot-add-button" onClick={() => { setTokenModal(null); setCopied(false); }}>Saya sudah simpan</button>
            </div>
          </section>
        </div>
      ) : null}

      {showTokenList && (
        <div className="pilot-modal-backdrop" onMouseDown={event => { if (event.target === event.currentTarget) setShowTokenList(false); }}>
          <section className="pilot-modal" role="dialog" aria-modal="true" aria-labelledby="pilot-token-list-title">
            <button className="pilot-modal-x" aria-label="Tutup list token" onClick={() => setShowTokenList(false)}><X size={18} /></button>
            <div className="pilot-kicker">INVENTARIS KONEKSI</div>
            <h2 id="pilot-token-list-title">List Token</h2>
            <p>
              Token lengkap dapat disalin oleh owner. Token lama yang hanya
              tersimpan sebagai hash tidak dapat dipulihkan; generate token baru
              untuk EA tambahan.
            </p>
            {loadingTokens ? (
              <div className="pilot-sidebar-hint">Memuat token…</div>
            ) : tokenList.length ? (
              <>
                <div className="pilot-token-inventory-toolbar">
                  <label>
                    <input
                      type="checkbox"
                      aria-label="Pilih semua token"
                      checked={
                        tokenList.length > 0 &&
                        tokenList.every(item => selectedTokenIds.includes(item.id))
                      }
                      onChange={event =>
                        setSelectedTokenIds(
                          event.target.checked ? tokenList.map(item => item.id) : []
                        )
                      }
                    />
                    Pilih semua
                  </label>
                  <button
                    type="button"
                    className="pilot-token-delete"
                    disabled={!selectedTokenIds.length || deletingTokens}
                    onClick={() => void deleteSelectedTokens()}
                  >
                    {deletingTokens
                      ? "Menghapus…"
                      : `Hapus terpilih${selectedTokenIds.length ? ` (${selectedTokenIds.length})` : ""}`}
                  </button>
                </div>
                <div className="pilot-token-inventory">
                  {tokenList.map(item => (
                    <div className="pilot-token-inventory-row" key={item.id}>
                      <label className="pilot-token-select">
                        <input
                          type="checkbox"
                          aria-label={`Pilih token ${item.label} untuk dihapus`}
                          checked={selectedTokenIds.includes(item.id)}
                          onChange={event =>
                            setSelectedTokenIds(current =>
                              event.target.checked
                                ? [...current, item.id]
                                : current.filter(id => id !== item.id)
                            )
                          }
                        />
                      </label>
                      <span
                        className={`pilot-token-status-dot ${item.used ? "used" : "ready"}`}
                        aria-label={item.used ? "Token terpakai" : "Token ready"}
                      />
                      <div className="pilot-token-details">
                        <strong>{item.label}</strong>
                        {item.token ? (
                          <>
                            <code>{item.token}</code>
                            <button
                              type="button"
                              className="pilot-token-copy"
                              onClick={() => void copyInventoryToken(item)}
                            >
                              <Copy size={13} /> Salin token
                            </button>
                          </>
                        ) : (
                          <small className="pilot-token-legacy">
                            Token lama tidak dapat dipulihkan; generate token
                            baru jika perlu dipasang ke EA lain.
                          </small>
                        )}
                      </div>
                      <b className={item.used ? "is-token-used" : "is-token-ready"}>
                        {item.used ? (item.online ? "ONLINE" : "USED") : "READY"}
                      </b>
                    </div>
                  ))}
                </div>
              </>
            ) : (
              <div className="pilot-sidebar-hint">Belum ada token.</div>
            )}
            <div className="pilot-modal-actions">
              <button className="pilot-add-button" onClick={() => void loadTokens()}><RefreshCw size={14} className={loadingTokens ? "pilot-spin" : ""} /> Refresh list</button>
              <button className="pilot-cancel" onClick={() => setShowTokenList(false)}>Tutup</button>
            </div>
          </section>
        </div>
      )}
      {editingAccount && (
        <div
          className="pilot-modal-backdrop"
          onMouseDown={event => {
            if (
              event.target === event.currentTarget &&
              !savingConfig &&
              !savingPollInterval &&
              !savingAccountLabel &&
              !deletingAccount
            )
              setEditingAccount(null);
          }}
        >
          <section
            className="pilot-modal pilot-config-modal"
            role="dialog"
            aria-modal="true"
            aria-labelledby="pilot-config-title"
          >
            <button
              type="button"
              className="pilot-modal-x"
              aria-label="Tutup editor"
              disabled={
                savingConfig ||
                savingPollInterval ||
                savingAccountLabel ||
                deletingAccount
              }
              onClick={() => setEditingAccount(null)}
            >
              <X size={18} />
            </button>
            <div className="pilot-kicker">KONFIGURASI REMOTE · PILOT</div>
            <h2 id="pilot-config-title">Edit parameter EA</h2>
            {accountPanel(editingAccount) === "hedgingtrap" && (
              <section className="pilot-entry-settings" aria-label="Pengaturan entry HedgingTrap">
                <h3>Pengaturan Entry HedgingTrap</h3>
                <p>Pilih timeframe untuk entry berulang dan batas waktu siklus entry.</p>
                <div className="pilot-config-grid">
                  {EA_CONFIG_CONTRACTS.hedgingtrap.fields
                    .filter(([key]) =>
                      key === "EntryIntervalMinutes" || key === "EntryTimeoutMinutes"
                    )
                    .map(([key, label, , options]) => (
                      <label key={key}>
                        {label}
                        <select
                          aria-label={label}
                          value={Number(editingConfig[key])}
                          onChange={event =>
                            setEditingConfig(current => ({
                              ...current,
                              [key]: Number(event.target.value),
                            }))
                          }
                        >
                          {options?.map(([value, optionLabel]) => (
                            <option key={value} value={value}>
                              {optionLabel}
                            </option>
                          ))}
                        </select>
                      </label>
                    ))}
                </div>
              </section>
            )}
            <div className="pilot-card-name-editor">
              <label>
                Nama kartu EA
                <input
                  type="text"
                  required
                  maxLength={80}
                  value={editingAccountLabel}
                  onChange={event => setEditingAccountLabel(event.target.value)}
                  onKeyDown={event => {
                    if (event.key === "Enter") event.preventDefault();
                  }}
                />
              </label>
              <button
                type="button"
                className="pilot-cancel"
                disabled={
                  savingAccountLabel ||
                  savingConfig ||
                  savingPollInterval ||
                  deletingAccount ||
                  !editingAccountLabel.trim() ||
                  editingAccountLabel.trim() === editingAccount.label
                }
                onClick={() => void saveAccountLabel()}
              >
                {savingAccountLabel ? "Menyimpan…" : "Simpan nama kartu"}
              </button>
            </div>
            <div
              className="pilot-config-account"
              aria-label="Informasi akun MT5"
            >
              <span>
                <strong>Login MT5</strong>
                {editingAccount.mt5_login ?? "Belum diterima dari EA"}
              </span>
              <span>
                <strong>Server</strong>
                {editingAccount.server_name || "Belum diterima dari EA"}
              </span>
            </div>
            <AccountTelemetry
              account={editingAccount}
              displayMode={
                currencyModes[editingAccount.id] ??
                editingAccount.display_currency
              }
            />
            <div className="pilot-polling-control">
              <div>
                <strong>Pengiriman informasi ke Pilot</strong>
                <p>
                  Seberapa sering EA mengirim telemetry. Default 1000 ms; lebih
                  cepat berarti lebih banyak request.
                </p>
              </div>
              <div className="pilot-polling-row">
                <select
                  aria-label="Interval pengiriman informasi ke Pilot"
                  value={editingTelemetryIntervalMs}
                  onChange={event =>
                    setEditingTelemetryIntervalMs(Number(event.target.value))
                  }
                  disabled={savingPollInterval || savingConfig}
                >
                  <option value={500}>Cepat · 500 ms</option>
                  <option value={1000}>Normal · 1 detik (default)</option>
                  <option value={2000}>Hemat · 2 detik</option>
                </select>
              </div>
              <div>
                <strong>Pengecekan perintah dari Pilot</strong>
                <p>
                  Seberapa sering EA memeriksa tombol atau perubahan parameter.
                  Default 1000 ms.
                </p>
              </div>
              <div className="pilot-polling-row">
                <select
                  aria-label="Interval pengecekan perintah dari Pilot"
                  value={editingPollIntervalMs}
                  onChange={event =>
                    setEditingPollIntervalMs(Number(event.target.value))
                  }
                  disabled={savingPollInterval || savingConfig}
                >
                  <option value={2000}>Hemat · 2 detik</option>
                  <option value={1000}>Normal · 1 detik (default)</option>
                  <option value={500}>Cepat · 500 ms</option>
                </select>
                <button
                  type="button"
                  className="pilot-cancel"
                  disabled={
                    savingPollInterval ||
                    savingConfig ||
                    (editingPollIntervalMs ===
                      (editingAccount.poll_interval_ms ?? 1000) &&
                      editingTelemetryIntervalMs ===
                        (editingAccount.telemetry_interval_ms ??
                          DEFAULT_TELEMETRY_INTERVAL_MS))
                  }
                  onClick={() => void savePollingInterval()}
                >
                  {savingPollInterval ? "Menyimpan…" : "Simpan interval"}
                </button>
              </div>
            </div>
            <p>
              Perubahan parameter dikirim ke EA melalui antrean aman. EA harus
              online untuk menerima konfigurasi. Jam trading mengikuti waktu
              server broker MT5, bukan waktu lokal perangkat.
            </p>
            <form onSubmit={saveConfig}>
              <div className="pilot-config-grid">
                {EA_CONFIG_CONTRACTS[accountPanel(editingAccount)].fields
                  .filter(([key]) =>
                    accountPanel(editingAccount) !== "hedgingtrap" ||
                    (key !== "EntryIntervalMinutes" && key !== "EntryTimeoutMinutes")
                  )
                  .map(
                  ([key, label, kind, options]) => (
                    <label
                      key={key}
                      className={kind === "toggle" ? "pilot-config-toggle-field" : undefined}
                    >
                      {label}
                      {kind === "toggle" ? (
                        <input
                          type="checkbox"
                          checked={editingConfig[key] === true}
                          onChange={event =>
                            setEditingConfig(current => ({
                              ...current,
                              [key]: event.target.checked,
                            }))
                          }
                        />
                      ) : kind === "select" ? (
                        <select
                          value={Number(editingConfig[key])}
                          onChange={event =>
                            setEditingConfig(current => ({
                              ...current,
                              [key]: Number(event.target.value),
                            }))
                          }
                        >
                          {options?.map(([value, optionLabel]) => (
                            <option key={value} value={value}>
                              {optionLabel}
                            </option>
                          ))}
                        </select>
                      ) : (
                        <input
                          type={
                            kind === "text"
                              ? "text"
                              : kind === "time"
                                ? "time"
                                : "number"
                          }
                          step={kind === "number" ? "any" : undefined}
                          maxLength={kind === "text" ? 64 : undefined}
                          required
                          value={
                            editingConfig[key] === ""
                              ? ""
                              : kind === "text" || kind === "time"
                                ? String(editingConfig[key] ?? "")
                                : Number(editingConfig[key])
                          }
                          onChange={event =>
                            setEditingConfig(current => ({
                              ...current,
                              [key]:
                                event.target.value === ""
                                  ? ""
                                  : kind === "text" || kind === "time"
                                    ? event.target.value
                                    : Number(event.target.value),
                            }))
                          }
                        />
                      )}
                    </label>
                  )
                  )
                }
              </div>
              <div className="pilot-modal-actions">
                <button
                  type="button"
                  className="pilot-cancel"
                  disabled={
                    savingConfig ||
                    savingPollInterval ||
                    savingAccountLabel ||
                    deletingAccount
                  }
                  onClick={() => setEditingAccount(null)}
                >
                  Batal
                </button>
                <button
                  className="pilot-add-button"
                  disabled={
                    !canWrite ||
                    savingConfig ||
                    savingPollInterval ||
                    savingAccountLabel ||
                    deletingAccount ||
                    !editingAccount.connection_status ||
                    editingAccount.connection_status === "offline"
                  }
                >
                  {savingConfig ? "Mengirim…" : "Simpan & kirim ke EA"}
                </button>
              </div>
            </form>
            <div className="pilot-delete-zone">
              <strong>Hapus EA dari Pilot</strong>
              <p>
                EA tetap berjalan di terminal MT5, tetapi koneksi, telemetri,
                dan kontrol remote Pilot untuk akun ini akan dicabut.
              </p>
              <label>
                Konfirmasi (ketik HAPUS){" "}
                {user.email && <span>· {user.email}</span>}
                <input
                  type="text"
                  autoComplete="off"
                  value={deleteConfirmation}
                  onChange={event => setDeleteConfirmation(event.target.value)}
                  onKeyDown={event => {
                    if (event.key === "Enter") event.preventDefault();
                  }}
                  placeholder="HAPUS"
                />
              </label>
              <button
                type="button"
                className="pilot-delete-button"
                disabled={
                  deleteConfirmation.trim().toUpperCase() !== "HAPUS" ||
                  deletingAccount ||
                  savingConfig ||
                  savingPollInterval ||
                  savingAccountLabel
                }
                onClick={() => void deleteAccountFromPilot()}
              >
                {deletingAccount ? "Menghapus…" : "Hapus EA dari Pilot"}
              </button>
            </div>
          </section>
        </div>
      )}
      {showProfileEditor && (
        <div
          className="pilot-modal-backdrop"
          onMouseDown={event => {
            if (event.target === event.currentTarget && !savingProfile)
              setShowProfileEditor(false);
          }}
        >
          <section
            className="pilot-modal pilot-user-modal"
            role="dialog"
            aria-modal="true"
            aria-labelledby="pilot-profile-title"
          >
            <button
              type="button"
              className="pilot-modal-x"
              aria-label="Tutup edit akun"
              disabled={savingProfile}
              onClick={() => setShowProfileEditor(false)}
            >
              <X size={18} />
            </button>
            <div className="pilot-kicker">AKUN SAYA · SUPABASE AUTH</div>
            <h2 id="pilot-profile-title">Edit akun saya</h2>
            <p>
              Nama, email, dan kata sandi diperbarui melalui Supabase Auth. Jika
              konfirmasi email aktif, alamat baru mulai digunakan setelah tautan
              konfirmasi dibuka.
            </p>
            <form className="pilot-profile-form" onSubmit={saveProfile}>
              <label>
                Email login
                <input
                  type="email"
                  autoComplete="username"
                  required
                  maxLength={320}
                  value={profileEmail}
                  onChange={event => setProfileEmail(event.target.value)}
                />
              </label>
              <label>
                Nama tampilan
                <input
                  type="text"
                  autoComplete="name"
                  required
                  maxLength={200}
                  value={profileName}
                  onChange={event => setProfileName(event.target.value)}
                  placeholder="Nama Anda"
                />
              </label>
              <label>
                Kata sandi baru
                <input
                  type="password"
                  autoComplete="new-password"
                  minLength={8}
                  value={profilePassword}
                  onChange={event => setProfilePassword(event.target.value)}
                  placeholder="Kosongkan jika tidak ingin mengganti"
                />
              </label>
              <p className="pilot-sidebar-hint">
                Minimal 8 karakter. Kosongkan kolom password untuk mengubah nama
                saja.
              </p>
              <div className="pilot-modal-actions">
                <button
                  type="button"
                  className="pilot-cancel"
                  disabled={savingProfile}
                  onClick={() => setShowProfileEditor(false)}
                >
                  Batal
                </button>
                <button
                  type="submit"
                  className="pilot-add-button"
                  disabled={savingProfile || !profileName.trim()}
                >
                  {savingProfile ? "Menyimpan…" : "Simpan perubahan"}
                </button>
              </div>
            </form>
          </section>
        </div>
      )}
      {showUserManager && (
        <div
          className="pilot-modal-backdrop"
          onMouseDown={event => {
            if (event.target === event.currentTarget) setShowUserManager(false);
          }}
        >
          <section
            className="pilot-modal pilot-user-modal"
            role="dialog"
            aria-modal="true"
            aria-labelledby="pilot-users-title"
          >
            <button
              type="button"
              className="pilot-modal-x"
              aria-label="Tutup pengaturan pengguna"
              onClick={() => setShowUserManager(false)}
            >
              <X size={18} />
            </button>
            <div className="pilot-kicker">AKSES · OWNER ONLY</div>
            <h2 id="pilot-users-title">Kelola pengguna</h2>
            <p>
              Undang alamat email melalui Supabase Auth. Pengguna mengatur kata
              sandi melalui tautan undangan; Read-only hanya dapat melihat,
              sedangkan staff hanya dapat menjalankan tombol pada akun yang Anda
              pilih. Role dan assignment diperiksa di server.
            </p>
            <form
              className="pilot-user-create-form"
              onSubmit={createReadOnlyUser}
            >
              <label>
                Email akun
                <input
                  type="email"
                  autoComplete="off"
                  required
                  maxLength={320}
                  value={newUserEmail}
                  onChange={event => setNewUserEmail(event.target.value)}
                  placeholder="nama@contoh.com"
                />
              </label>
              <label>
                Role
                <select
                  value={newUserRole}
                  onChange={event =>
                    setNewUserRole(event.target.value as "read_only" | "staff")
                  }
                >
                  <option value="read_only">Read-only</option>
                  <option value="staff">Staff</option>
                </select>
              </label>
              {newUserRole === "staff" && (
                <fieldset className="pilot-staff-account-picker">
                  <legend>Akun yang boleh diakses</legend>
                  {accounts.length ? (
                    accounts.map((account, index) => (
                      <label key={account.id}>
                        <input
                          type="checkbox"
                          checked={selectedStaffAccountIds.includes(account.id)}
                          onChange={event =>
                            setSelectedStaffAccountIds(current =>
                              event.target.checked
                                ? [...current, account.id]
                                : current.filter(id => id !== account.id)
                            )
                          }
                        />
                        <span>
                          {account.label}
                          {account.broker_account_name
                            ? ` - ${account.broker_account_name}`
                            : ` · Akun ${index + 1}`}
                        </span>
                      </label>
                    ))
                  ) : (
                    <span className="pilot-sidebar-hint">
                      Belum ada akun tersedia untuk dipilih.
                    </span>
                  )}
                </fieldset>
              )}
              <button
                className="pilot-add-button"
                disabled={
                  creatingUser ||
                  !canWrite ||
                  (newUserRole === "staff" &&
                    selectedStaffAccountIds.length === 0)
                }
              >
                {creatingUser
                  ? "Membuat akun…"
                  : `Beri akses ${newUserRole === "staff" ? "staff" : "read-only"}`}
              </button>
            </form>
            <div className="pilot-managed-users">
              <strong>Pengguna terdaftar</strong>
              {loadingUsers ? (
                <span>Memuat…</span>
              ) : managedUsers.length ? (
                managedUsers.map(managedUser => (
                  <div key={managedUser.user_id}>
                    <span>
                      {managedUser.email}
                      <small className="pilot-managed-scope">
                        {managedUser.access_role === "staff"
                          ? `STAFF · ${managedUser.account_labels?.join(", ") || "Tanpa akun"}`
                          : "READ-ONLY · semua akun (lihat saja)"}
                      </small>
                    </span>
                    <small>
                      {new Date(managedUser.created_at).toLocaleDateString(
                        "id-ID"
                      )}
                    </small>
                    <button
                      type="button"
                      className="pilot-delete-button"
                      onClick={() => void revokeManagedUser(managedUser.email)}
                    >
                      Cabut akses
                    </button>
                  </div>
                ))
              ) : (
                <span>Belum ada pengguna.</span>
              )}
            </div>
          </section>
        </div>
      )}
    </main>
  );
}
