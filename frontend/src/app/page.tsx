import { Navbar } from "@/components/navbar";
import { SwapCard } from "@/components/swap-card";

export default function Home() {
  return (
    <main className="min-h-screen bg-surface-900">
      <Navbar />
      <div className="px-4 py-12">
        <SwapCard />
      </div>
    </main>
  );
}
