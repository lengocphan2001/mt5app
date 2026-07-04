"use client";

import React, { useState, useEffect, useRef } from "react";
import {
  Activity,
  TrendingUp,
  User,
  ShieldAlert,
  DollarSign,
  Globe,
  RefreshCw,
  Sliders,
  XOctagon,
} from "lucide-react";
import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  Tooltip,
  ResponsiveContainer,
  Legend,
} from "recharts";

// TypeScript declarations for structures
interface MockTick {
  symbol: string;
  bid: number;
  ask: number;
  direction: "up" | "down" | "flat";
  spread: number;
}

interface Position {
  id: string;
  accountId: number;
  symbol: string;
  type: "BUY" | "SELL";
  volume: number;
  openPrice: number;
  currentPrice: number;
  pl: number;
}

interface AccountRisk {
  id: number;
  email: string;
  balance: number;
  equity: number;
  margin: number;
  marginLevel: number; // percentage
  status: "NORMAL" | "MARGIN_CALL" | "STOP_OUT";
}

export default function AdminDashboard() {
  const [ticks, setTicks] = useState<Record<string, MockTick>>({
    EURUSD: { symbol: "EURUSD", bid: 1.08502, ask: 1.08517, direction: "flat", spread: 1.5 },
    GBPUSD: { symbol: "GBPUSD", bid: 1.27210, ask: 1.27230, direction: "flat", spread: 2.0 },
    XAUUSD: { symbol: "XAUUSD", bid: 2330.40, ask: 2330.75, direction: "flat", spread: 35.0 },
    BTCUSD: { symbol: "BTCUSD", bid: 65020.00, ask: 65035.00, direction: "flat", spread: 15.00 },
  });

  const [positions, setPositions] = useState<Position[]>([
    { id: "100201", accountId: 100001, symbol: "XAUUSD", type: "BUY", volume: 1.5, openPrice: 2325.20, currentPrice: 2330.40, pl: 780.0 },
    { id: "100202", accountId: 100001, symbol: "EURUSD", type: "SELL", volume: 2.0, openPrice: 1.08750, currentPrice: 1.08502, pl: 496.0 },
    { id: "100203", accountId: 100005, symbol: "BTCUSD", type: "BUY", volume: 0.5, openPrice: 65500.00, currentPrice: 65020.00, pl: -240.0 },
    { id: "100204", accountId: 100008, symbol: "GBPUSD", type: "BUY", volume: 5.0, openPrice: 1.27550, currentPrice: 1.27210, pl: -1700.0 },
  ]);

  const [accounts, setAccounts] = useState<AccountRisk[]>([
    { id: 100001, email: "test@example.com", balance: 10000.00, equity: 11276.00, margin: 3450.00, marginLevel: 326.8, status: "NORMAL" },
    { id: 100005, email: "user5@example.com", balance: 5000.00, equity: 4760.00, margin: 3250.00, marginLevel: 146.4, status: "NORMAL" },
    { id: 100008, email: "risk_trader@mail.com", balance: 2500.00, equity: 800.00, margin: 2330.00, marginLevel: 34.3, status: "MARGIN_CALL" }, // Stop out is 30%
  ]);

  const [wsStatus, setWsStatus] = useState<"connecting" | "connected" | "disconnected">("disconnected");
  const wsRef = useRef<WebSocket | null>(null);

  // Fallback simulator interval ref
  const simulatorInterval = useRef<NodeJS.Timeout | null>(null);

  // 1. WebSocket connection and automatic simulation fallback
  useEffect(() => {
    connectWebSocket();

    return () => {
      if (wsRef.current) wsRef.current.close();
      if (simulatorInterval.current) clearInterval(simulatorInterval.current);
    };
  }, []);

  const connectWebSocket = () => {
    setWsStatus("connecting");
    const ws = new WebSocket("ws://127.0.0.1:8080/ws");
    wsRef.current = ws;

    ws.onopen = () => {
      setWsStatus("connected");
      // Subscribe to active symbols
      ws.send(JSON.stringify({
        action: "Subscribe",
        payload: { symbols: ["EURUSD", "GBPUSD", "XAUUSD", "BTCUSD"] }
      }));
      // Stop local simulation if running
      if (simulatorInterval.current) {
        clearInterval(simulatorInterval.current);
        simulatorInterval.current = null;
      }
    };

    ws.onmessage = (event) => {
      try {
        const data = JSON.parse(event.data);
        if (data.symbol && data.bid && data.ask) {
          handleIncomingTick(data.symbol, parseFloat(data.bid), parseFloat(data.ask));
        } else if (data.event) {
          // Handle order/position updates
          console.log("Gateway update:", data);
        }
      } catch (err) {
        console.error(err);
      }
    };

    ws.onerror = () => {
      setWsStatus("disconnected");
    };

    ws.onclose = () => {
      setWsStatus("disconnected");
      // Start fallback client-side price simulation to keep UI active
      if (!simulatorInterval.current) {
        startPriceSimulation();
      }
    };
  };

  // Helper to handle ticks and update positions/accounts in UI
  const handleIncomingTick = (symbol: string, bid: number, ask: number) => {
    setTicks((prev) => {
      const prevTick = prev[symbol];
      if (!prevTick) return prev;
      const direction = bid > prevTick.bid ? "up" : bid < prevTick.bid ? "down" : "flat";
      return {
        ...prev,
        [symbol]: {
          symbol,
          bid,
          ask,
          direction,
          spread: Math.round((ask - bid) * (symbol.includes("USD") && !symbol.startsWith("XAU") && !symbol.startsWith("BTC") ? 100000 : 100)) / 10,
        },
      };
    });

    // Update positions floating P&L based on new prices
    setPositions((prevPositions) =>
      prevPositions.map((pos) => {
        if (pos.symbol !== symbol) return pos;
        const currentPrice = pos.type === "BUY" ? bid : ask;
        const contractSize = symbol === "XAUUSD" ? 100 : symbol === "BTCUSD" ? 1 : 100000;
        const pl = pos.type === "BUY"
          ? (currentPrice - pos.openPrice) * contractSize * pos.volume
          : (pos.openPrice - currentPrice) * contractSize * pos.volume;
        return {
          ...pos,
          currentPrice,
          pl: Math.round(pl * 100) / 100,
        };
      })
    );
  };

  // Run equity calculations whenever positions P&L updates
  useEffect(() => {
    setAccounts((prevAccounts) =>
      prevAccounts.map((acc) => {
        const accPositions = positions.filter((p) => p.accountId === acc.id);
        const totalPl = accPositions.reduce((sum, p) => sum + p.pl, 0);
        const equity = acc.balance + totalPl;
        let marginLevel = acc.margin > 0 ? (equity / acc.margin) * 100 : 999;
        
        let status: "NORMAL" | "MARGIN_CALL" | "STOP_OUT" = "NORMAL";
        if (marginLevel <= 30) {
          status = "STOP_OUT";
        } else if (marginLevel <= 100) {
          status = "MARGIN_CALL";
        }

        return {
          ...acc,
          equity: Math.round(equity * 100) / 100,
          marginLevel: Math.round(marginLevel * 10) / 10,
          status,
        };
      })
    );
  }, [positions]);

  // Client-side simulation fallback
  const startPriceSimulation = () => {
    simulatorInterval.current = setInterval(() => {
      const symbols = ["EURUSD", "GBPUSD", "XAUUSD", "BTCUSD"];
      const randomSymbol = symbols[Math.floor(Math.random() * symbols.length)];
      setTicks((prev) => {
        const current = prev[randomSymbol];
        if (!current) return prev;

        let change = 0;
        if (randomSymbol === "EURUSD" || randomSymbol === "GBPUSD") {
          change = (Math.random() - 0.5) * 0.00018;
        } else if (randomSymbol === "XAUUSD") {
          change = (Math.random() - 0.5) * 0.40;
        } else {
          change = (Math.random() - 0.5) * 20.0;
        }

        const newBid = Math.max(0.0001, current.bid + change);
        const spreadOffset = randomSymbol === "EURUSD" ? 0.00015 : randomSymbol === "GBPUSD" ? 0.00020 : randomSymbol === "XAUUSD" ? 0.35 : 15.0;
        const newAsk = newBid + spreadOffset;

        handleIncomingTick(randomSymbol, newBid, newAsk);
        return prev;
      });
    }, 400);
  };

  // Exposure Chart calculations
  const getExposureData = () => {
    const data: Record<string, { symbol: string; Buy: number; Sell: number }> = {
      EURUSD: { symbol: "EURUSD", Buy: 0, Sell: 0 },
      GBPUSD: { symbol: "GBPUSD", Buy: 0, Sell: 0 },
      XAUUSD: { symbol: "XAUUSD", Buy: 0, Sell: 0 },
      BTCUSD: { symbol: "BTCUSD", Buy: 0, Sell: 0 },
    };

    positions.forEach((pos) => {
      if (data[pos.symbol]) {
        if (pos.type === "BUY") {
          data[pos.symbol].Buy += pos.volume;
        } else {
          data[pos.symbol].Sell += pos.volume;
        }
      }
    });

    return Object.values(data);
  };

  // Close a position manually
  const forceClosePosition = (id: string) => {
    setPositions((prev) => prev.filter((p) => p.id !== id));
  };

  // Summary Metrics
  const totalBalance = accounts.reduce((sum, a) => sum + a.balance, 0);
  const totalEquity = accounts.reduce((sum, a) => sum + a.equity, 0);
  const totalMargin = accounts.reduce((sum, a) => sum + a.margin, 0);
  const totalFloatingPl = positions.reduce((sum, p) => sum + p.pl, 0);

  return (
    <div className="min-h-screen bg-background text-slate-100 flex flex-col">
      {/* 1. Header */}
      <header className="px-6 py-4 glass-card border-b border-border flex items-center justify-between">
        <div className="flex items-center gap-3">
          <div className="h-10 w-10 bg-primary/20 rounded-xl flex items-center justify-center border border-primary/40">
            <TrendingUp className="text-primary h-6 w-6" />
          </div>
          <div>
            <h1 className="text-xl font-bold tracking-tight">METAQUOTES 5</h1>
            <p className="text-xs text-muted">ADMINISTRATOR CONTROL PANEL</p>
          </div>
        </div>

        {/* Microservices Status Indicator */}
        <div className="flex items-center gap-6">
          <div className="flex items-center gap-2">
            <span className="h-2 w-2 rounded-full bg-success animate-pulse" />
            <span className="text-xs font-semibold text-slate-300">Gateway API</span>
          </div>
          <div className="flex items-center gap-2">
            <span className="h-2 w-2 rounded-full bg-success animate-pulse" />
            <span className="text-xs font-semibold text-slate-300">Matching Engine</span>
          </div>
          <div className="flex items-center gap-2">
            <span className="h-2 w-2 rounded-full bg-success animate-pulse" />
            <span className="text-xs font-semibold text-slate-300">Risk Monitor</span>
          </div>
          <div className="h-4 w-[1px] bg-border" />
          <button
            onClick={() => {
              if (wsRef.current) wsRef.current.close();
              connectWebSocket();
            }}
            className="flex items-center gap-2 px-3 py-1.5 rounded-lg border border-border bg-card/60 hover:bg-card text-xs text-slate-300 transition"
          >
            <RefreshCw className={`h-3 w-3 ${wsStatus === "connecting" ? "animate-spin" : ""}`} />
            WS:{" "}
            <span
              className={
                wsStatus === "connected"
                  ? "text-success font-semibold"
                  : wsStatus === "connecting"
                  ? "text-warning font-semibold"
                  : "text-danger font-semibold"
              }
            >
              {wsStatus.toUpperCase()}
            </span>
          </button>
        </div>
      </header>

      {/* 2. Main Content Grid */}
      <main className="flex-1 p-6 grid grid-cols-1 xl:grid-cols-4 gap-6">
        
        {/* Left Column: Live Quotes Market Watch */}
        <div className="xl:col-span-1 flex flex-col gap-6">
          <div className="glass-card rounded-2xl p-5 flex-1 flex flex-col">
            <div className="flex items-center justify-between mb-4 border-b border-border pb-3">
              <h2 className="font-bold flex items-center gap-2">
                <Globe className="text-primary h-4 w-4" /> Market Watch
              </h2>
              <span className="text-[10px] bg-primary/10 text-primary px-2 py-0.5 rounded font-mono">
                LIVE TICKS
              </span>
            </div>
            
            {/* Tick grid */}
            <div className="flex-1 flex flex-col gap-2 overflow-y-auto max-h-[450px] pr-1">
              {Object.values(ticks).map((t) => (
                <div
                  key={t.symbol}
                  className={`flex items-center justify-between p-3 rounded-xl border border-border bg-card/40 transition-all duration-300 ${
                    t.direction === "up" ? "price-up" : t.direction === "down" ? "price-down" : ""
                  }`}
                >
                  <div>
                    <span className="font-bold text-sm text-slate-200">{t.symbol}</span>
                    <span className="block text-[10px] text-muted">Spread: {t.spread} pips</span>
                  </div>
                  <div className="flex gap-4 text-right">
                    <div>
                      <span className="block text-[10px] text-muted">BID</span>
                      <span className="font-mono text-sm font-semibold text-danger">
                        {t.bid.toFixed(t.symbol.includes("USD") && !t.symbol.startsWith("XAU") && !t.symbol.startsWith("BTC") ? 5 : 2)}
                      </span>
                    </div>
                    <div>
                      <span className="block text-[10px] text-muted">ASK</span>
                      <span className="font-mono text-sm font-semibold text-success">
                        {t.ask.toFixed(t.symbol.includes("USD") && !t.symbol.startsWith("XAU") && !t.symbol.startsWith("BTC") ? 5 : 2)}
                      </span>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        </div>

        {/* Center / Right Columns: Main Panels */}
        <div className="xl:col-span-3 flex flex-col gap-6">
          
          {/* Key Metrics Cards */}
          <div className="grid grid-cols-1 md:grid-cols-4 gap-4">
            <div className="glass-card rounded-2xl p-5 flex items-center justify-between">
              <div>
                <span className="text-xs text-muted block mb-1">Total Account Balance</span>
                <span className="text-2xl font-bold font-mono text-slate-100">
                  ${totalBalance.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                </span>
              </div>
              <div className="h-12 w-12 bg-primary/10 rounded-xl flex items-center justify-center border border-primary/20">
                <DollarSign className="text-primary h-6 w-6" />
              </div>
            </div>

            <div className="glass-card rounded-2xl p-5 flex items-center justify-between">
              <div>
                <span className="text-xs text-muted block mb-1">Total Active Equity</span>
                <span className="text-2xl font-bold font-mono text-slate-100">
                  ${totalEquity.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                </span>
              </div>
              <div className="h-12 w-12 bg-primary/10 rounded-xl flex items-center justify-center border border-primary/20">
                <TrendingUp className="text-primary h-6 w-6" />
              </div>
            </div>

            <div className="glass-card rounded-2xl p-5 flex items-center justify-between">
              <div>
                <span className="text-xs text-muted block mb-1">Required Margin Pool</span>
                <span className="text-2xl font-bold font-mono text-slate-100">
                  ${totalMargin.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                </span>
              </div>
              <div className="h-12 w-12 bg-warning/10 rounded-xl flex items-center justify-center border border-warning/20">
                <Activity className="text-warning h-6 w-6" />
              </div>
            </div>

            <div className="glass-card rounded-2xl p-5 flex items-center justify-between">
              <div>
                <span className="text-xs text-muted block mb-1">Active Net Floating P&L</span>
                <span
                  className={`text-2xl font-bold font-mono ${
                    totalFloatingPl >= 0 ? "text-success" : "text-danger"
                  }`}
                >
                  {totalFloatingPl >= 0 ? "+" : ""}
                  ${totalFloatingPl.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                </span>
              </div>
              <div
                className={`h-12 w-12 rounded-xl flex items-center justify-center border ${
                  totalFloatingPl >= 0 ? "bg-success/10 border-success/20" : "bg-danger/10 border-danger/20"
                }`}
              >
                <Activity className={totalFloatingPl >= 0 ? "text-success" : "text-danger"} />
              </div>
            </div>
          </div>

          {/* Exposure and Risk Monitoring */}
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
            
            {/* Chart: Exposure */}
            <div className="glass-card rounded-2xl p-5 flex flex-col">
              <h3 className="font-bold mb-4 text-sm flex items-center gap-2">
                <Sliders className="text-primary h-4 w-4" /> Market Exposure (Lots)
              </h3>
              <div className="flex-1 min-h-[220px]">
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={getExposureData()} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
                    <XAxis dataKey="symbol" stroke="#6B7280" fontSize={11} tickLine={false} />
                    <YAxis stroke="#6B7280" fontSize={11} tickLine={false} />
                    <Tooltip contentStyle={{ backgroundColor: "#121420", borderColor: "#1C1F30" }} />
                    <Legend wrapperStyle={{ fontSize: 11 }} />
                    <Bar dataKey="Buy" fill="#10B981" radius={[4, 4, 0, 0]} />
                    <Bar dataKey="Sell" fill="#EF4444" radius={[4, 4, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </div>

            {/* Risk Warnings Panel */}
            <div className="glass-card rounded-2xl p-5 flex flex-col">
              <h3 className="font-bold mb-4 text-sm flex items-center gap-2 text-danger">
                <ShieldAlert className="h-4 w-4" /> Risk & Account Margin Levels
              </h3>
              <div className="flex-1 flex flex-col gap-2 overflow-y-auto max-h-[220px]">
                {accounts.map((a) => (
                  <div
                    key={a.id}
                    className={`flex items-center justify-between p-3 rounded-xl border ${
                      a.status === "STOP_OUT"
                        ? "border-danger bg-danger/5"
                        : a.status === "MARGIN_CALL"
                        ? "border-warning bg-warning/5"
                        : "border-border bg-card/20"
                    }`}
                  >
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="font-semibold text-sm text-slate-200">Account #{a.id}</span>
                        <span className="text-[10px] text-muted">{a.email}</span>
                      </div>
                      <div className="flex gap-4 mt-1 text-xs text-muted">
                        <span>Bal: ${a.balance.toFixed(2)}</span>
                        <span>Eq: ${a.equity.toFixed(2)}</span>
                      </div>
                    </div>
                    <div className="text-right">
                      <span className="block text-xs text-muted">Margin Level</span>
                      <span
                        className={`font-mono text-sm font-bold ${
                          a.marginLevel <= 50 ? "text-danger animate-pulse" : a.marginLevel <= 100 ? "text-warning" : "text-success"
                        }`}
                      >
                        {a.marginLevel}%
                      </span>
                    </div>
                  </div>
                ))}
              </div>
            </div>
          </div>

          {/* Active Positions Table */}
          <div className="glass-card rounded-2xl p-5 flex flex-col">
            <h3 className="font-bold mb-4 text-sm flex items-center gap-2">
              <User className="text-primary h-4 w-4" /> Active Client Positions
            </h3>
            
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs border-collapse">
                <thead>
                  <tr className="border-b border-border text-muted">
                    <th className="pb-3 font-semibold">Position ID</th>
                    <th className="pb-3 font-semibold">Account ID</th>
                    <th className="pb-3 font-semibold">Symbol</th>
                    <th className="pb-3 font-semibold">Type</th>
                    <th className="pb-3 font-semibold">Lots</th>
                    <th className="pb-3 font-semibold text-right">Open Price</th>
                    <th className="pb-3 font-semibold text-right">Current Price</th>
                    <th className="pb-3 font-semibold text-right">P&L (USD)</th>
                    <th className="pb-3 font-semibold text-center">Action</th>
                  </tr>
                </thead>
                <tbody>
                  {positions.length === 0 ? (
                    <tr>
                      <td colSpan={9} className="py-8 text-center text-muted">
                        No active positions in matching engine.
                      </td>
                    </tr>
                  ) : (
                    positions.map((pos) => (
                      <tr key={pos.id} className="border-b border-border/40 hover:bg-card/20 transition">
                        <td className="py-3 font-mono font-semibold text-slate-300">#{pos.id}</td>
                        <td className="py-3 text-slate-300">{pos.accountId}</td>
                        <td className="py-3 font-semibold text-slate-200">{pos.symbol}</td>
                        <td className="py-3">
                          <span
                            className={`px-2 py-0.5 rounded text-[10px] font-bold ${
                              pos.type === "BUY"
                                ? "bg-success/10 text-success border border-success/20"
                                : "bg-danger/10 text-danger border border-danger/20"
                            }`}
                          >
                            {pos.type}
                          </span>
                        </td>
                        <td className="py-3 font-mono font-semibold">{pos.volume.toFixed(2)}</td>
                        <td className="py-3 text-right font-mono text-slate-300">{pos.openPrice.toFixed(pos.symbol.includes("USD") && !pos.symbol.startsWith("XAU") && !pos.symbol.startsWith("BTC") ? 5 : 2)}</td>
                        <td className="py-3 text-right font-mono text-slate-300">{pos.currentPrice.toFixed(pos.symbol.includes("USD") && !pos.symbol.startsWith("XAU") && !pos.symbol.startsWith("BTC") ? 5 : 2)}</td>
                        <td
                          className={`py-3 text-right font-mono font-bold ${
                            pos.pl >= 0 ? "text-success" : "text-danger"
                          }`}
                        >
                          {pos.pl >= 0 ? "+" : ""}
                          ${pos.pl.toFixed(2)}
                        </td>
                        <td className="py-3 text-center">
                          <button
                            onClick={() => forceClosePosition(pos.id)}
                            className="p-1 text-danger hover:bg-danger/10 rounded border border-transparent hover:border-danger/20 transition"
                            title="Force close trade"
                          >
                            <XOctagon className="h-4 w-4" />
                          </button>
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </div>

        </div>
      </main>
    </div>
  );
}
