import { Navbar } from "@/components/navbar";
import { PoolList } from "@/components/pool-list";
import { CreatePool } from "@/components/create-pool";

export default function PoolsPage() {
  return (
    <main className="min-h-screen bg-surface-900">
      <Navbar />
      <div className="px-4 py-12">
        <div className="mx-auto max-w-4xl space-y-8">
          <CreatePool />
          <PoolList />
        </div>
      </div>
    </main>
  );
}
