import { Navbar } from "@/components/navbar";
import { PositionList } from "@/components/position-list";

export default function PortfolioPage() {
  return (
    <main className="min-h-screen bg-surface-900">
      <Navbar />
      <div className="px-4 py-12">
        <PositionList />
      </div>
    </main>
  );
}
