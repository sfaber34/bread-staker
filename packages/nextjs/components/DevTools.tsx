"use client";

import { useState } from "react";
import { hardhat } from "viem/chains";
import { usePublicClient } from "wagmi";
import { ArrowPathIcon, ClockIcon } from "@heroicons/react/24/outline";
import { useTargetNetwork } from "~~/hooks/scaffold-eth";

export const DevTools = () => {
  const { targetNetwork } = useTargetNetwork();
  const publicClient = usePublicClient({ chainId: targetNetwork.id });
  const [isAdvancing, setIsAdvancing] = useState(false);
  const [blockNumber, setBlockNumber] = useState<bigint | null>(null);
  const [blockTimestamp, setBlockTimestamp] = useState<bigint | null>(null);

  // Only show on local hardhat network
  if (targetNetwork.id !== hardhat.id) {
    return null;
  }

  const refreshBlockInfo = async () => {
    if (!publicClient) return;

    const block = await publicClient.getBlock();
    setBlockNumber(block.number);
    setBlockTimestamp(block.timestamp);
  };

  const advanceTime = async (seconds: number) => {
    if (!publicClient) return;

    setIsAdvancing(true);
    try {
      // Increase time on the local chain (using Hardhat-specific RPC method)
      await (publicClient as any).request({
        method: "evm_increaseTime",
        params: [seconds],
      });

      // Mine a new block to apply the time change (using Hardhat-specific RPC method)
      await (publicClient as any).request({
        method: "evm_mine",
        params: [],
      });

      // Refresh block info
      await refreshBlockInfo();
    } catch (error) {
      console.error("Error advancing time:", error);
    } finally {
      setIsAdvancing(false);
    }
  };

  const timeButtons = [
    { label: "30s", seconds: 30 },
    { label: "1m", seconds: 60 },
    { label: "5m", seconds: 300 },
    { label: "1h", seconds: 3600 },
    { label: "1d", seconds: 86400 },
  ];

  return (
    <div className="flex flex-col bg-base-100 px-6 py-6 text-center items-center max-w-lg rounded-3xl border-2 border-primary">
      <div className="flex items-center gap-2 mb-4">
        <ClockIcon className="h-8 w-8 text-primary" />
        <h3 className="text-xl font-bold">⚡ Dev Tools</h3>
      </div>

      <div className="w-full space-y-4">
        {/* Block Info */}
        <div className="bg-base-200 rounded-lg p-4 text-left">
          <div className="flex justify-between items-center mb-2">
            <span className="text-sm font-semibold">Block Info</span>
            <button onClick={refreshBlockInfo} className="btn btn-ghost btn-xs" disabled={isAdvancing}>
              <ArrowPathIcon className="h-4 w-4" />
            </button>
          </div>

          {blockNumber !== null && blockTimestamp !== null ? (
            <>
              <p className="text-xs">
                <span className="font-semibold">Block:</span> #{blockNumber.toString()}
              </p>
              <p className="text-xs">
                <span className="font-semibold">Time:</span> {new Date(Number(blockTimestamp) * 1000).toLocaleString()}
              </p>
            </>
          ) : (
            <button onClick={refreshBlockInfo} className="btn btn-primary btn-sm w-full">
              Load Block Info
            </button>
          )}
        </div>

        {/* Time Advance Buttons */}
        <div className="space-y-2">
          <p className="text-sm font-semibold">Advance Chain Time</p>
          <div className="flex flex-wrap gap-2 justify-center">
            {timeButtons.map(({ label, seconds }) => (
              <button
                key={label}
                onClick={() => advanceTime(seconds)}
                disabled={isAdvancing}
                className="btn btn-primary btn-sm"
              >
                {isAdvancing ? <span className="loading loading-spinner loading-xs"></span> : `+${label}`}
              </button>
            ))}
          </div>
          <p className="text-xs text-base-content/60 mt-2">
            Useful for testing withdrawal delays and time-locked functions
          </p>
        </div>
      </div>
    </div>
  );
};
