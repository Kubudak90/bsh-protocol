"use client";

import { useState } from "react";
import { Modal } from "@/components/ui/modal";
import { useSwapStore } from "@/stores/swapStore";

const SLIPPAGE_OPTIONS = [0.1, 0.5, 1.0];

export function SwapSettings() {
  const [open, setOpen] = useState(false);
  const { slippage, deadline, setSlippage, setDeadline } = useSwapStore();
  const [customSlippage, setCustomSlippage] = useState("");

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="text-text-muted hover:text-text-primary transition-colors text-lg"
        title="swap_settings"
      >
        ⚙
      </button>

      <Modal open={open} onClose={() => setOpen(false)} title="swap_settings">
        <div className="flex flex-col gap-4">
          <div>
            <p className="text-xs text-text-muted uppercase tracking-wider mb-2">
              slippage_tolerance
            </p>
            <div className="flex gap-2">
              {SLIPPAGE_OPTIONS.map((opt) => (
                <button
                  key={opt}
                  onClick={() => {
                    setSlippage(opt);
                    setCustomSlippage("");
                  }}
                  className={`px-3 py-1.5 text-xs rounded-[16px] transition-colors ${
                    slippage === opt && !customSlippage
                      ? "bg-accent text-bg-base"
                      : "bg-bg-card text-text-secondary hover:text-text-primary"
                  }`}
                >
                  {opt}%
                </button>
              ))}
              <input
                type="number"
                placeholder="custom"
                value={customSlippage}
                onChange={(e) => {
                  setCustomSlippage(e.target.value);
                  const val = parseFloat(e.target.value);
                  if (!isNaN(val) && val > 0) setSlippage(val);
                }}
                className="w-20 bg-bg-card text-text-primary text-xs px-2 py-1.5 rounded-[16px] text-right focus:outline-none focus:border-b-accent border-b-2 border-transparent"
              />
            </div>
          </div>

          <div>
            <p className="text-xs text-text-muted uppercase tracking-wider mb-2">
              deadline_minutes
            </p>
            <input
              type="number"
              value={deadline}
              onChange={(e) => setDeadline(parseInt(e.target.value) || 5)}
              className="w-20 bg-bg-card text-text-primary text-xs px-2 py-1.5 rounded-[16px] text-right focus:outline-none focus:border-b-accent border-b-2 border-transparent"
            />
          </div>
        </div>
      </Modal>
    </>
  );
}
