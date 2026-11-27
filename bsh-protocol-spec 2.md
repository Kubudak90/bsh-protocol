# BSH Protocol — Bin + Singleton + Hook AMM

## Technical Specification v0.1

---

## 1. Vizyon ve Hedefler

### 1.1 Problem Tanımı

Mevcut AMM mimarileri çeşitli trade-off'larla karşı karşıya:

- **Uniswap v3**: Concentrated liquidity güçlü ama LP pozisyonları NFT (composable değil), aktif yönetim zorunlu, multi-hop swap'lar pahalı (her havuz ayrı kontrat).
- **Uniswap v4**: Singleton + hooks ile gas verimliliği ve modülerlik sağlıyor ama hâlâ tick-based (karmaşık sqrt hesaplamalar, LP deneyimi zor).
- **Trader Joe v2 (Liquidity Book)**: Bin-based model LP deneyimini iyileştiriyor (fungible pozisyonlar, sezgisel) ama factory pattern ile deploy ediliyor (singleton değil), hook/extension sistemi yok.
- **Ekubo**: Singleton + extension + safe reentrancy ile en ileri mimari ama sadece tick-based concentrated liquidity.

### 1.2 BSH Çözümü

BSH Protocol, üç temel yeniliği birleştiriyor:

1. **Bin-based Liquidity**: Trader Joe'nun Liquidity Book modelinden esinlenerek, likiditeyi discrete fiyat bin'lerine yerleştirme. Tick'lerden daha sezgisel, ERC-1155 ile fungible pozisyonlar.
2. **Singleton Architecture**: Uniswap v4'ün singleton modelinden esinlenerek, tüm havuzlar tek kontrat. Flash accounting ile multi-hop swap'larda token transferi yok.
3. **Hook System**: Uniswap v4 hook'ları ve Ekubo extension'larından esinlenerek, katmanlı yetki modeli ve safe reentrancy destekli modüler hook sistemi.

### 1.3 Tasarım İlkeleri

- **LP Öncelikli**: Pasif LP'ler bile makul getiri elde edebilmeli. Aktif yönetim opsiyonel olmalı, zorunlu değil.
- **Gas Verimliliği**: Bin içi swap'larda sqrt hesaplama yok (sabit fiyat × miktar). Singleton ile multi-hop'ta transfer yok.
- **Composability**: LP pozisyonları ERC-1155 (fungible, DeFi'de kullanılabilir). Hook'lar modüler ve bileşenleştirilebilir.
- **Güvenlik Katmanlı**: Hook'lar yetki seviyelerine göre sınırlandırılmış. Tier 0-1 permissionless, Tier 2-3 kontrollü.
- **Permissionless**: Herkes havuz oluşturabilir, Tier 0-1 hook deploy edebilir.

---

## 2. Mimari Genel Bakış

### 2.1 Sistem Topolojisi

```
┌──────────────────────────────────────────────────────────────┐
│                    BSH PoolManager (Singleton)                │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │              Flash Accounting Engine                    │  │
│  │     (Transient Storage - EIP-1153 based)               │  │
│  │     currencyDelta[token] tracks net balance changes    │  │
│  │     All deltas must net to zero at end of lock()       │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │                 Pool Registry                          │  │
│  │    mapping(PoolId => PoolState)                        │  │
│  │                                                        │  │
│  │  ┌──────────┐ ┌──────────┐ ┌──────────┐               │  │
│  │  │ Pool A   │ │ Pool B   │ │ Pool C   │  ...          │  │
│  │  │ETH/USDC  │ │WBTC/ETH  │ │ARB/USDC  │               │  │
│  │  │binStep:10│ │binStep:25│ │binStep:5 │               │  │
│  │  │hook:0xAB │ │hook:0x00 │ │hook:0xCD │               │  │
│  │  └──────────┘ └──────────┘ └──────────┘               │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │                  Bin Engine                             │  │
│  │   Per-pool bin arrays with 3-level bitmap indexing     │  │
│  │   O(1) next-occupied-bin lookup                        │  │
│  │   Zero-slippage intra-bin swaps                        │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │               Hook Dispatcher                          │  │
│  │   Tiered permission model (Tier 0-3)                   │  │
│  │   Address-based flags (Tier 0-1, permissionless)       │  │
│  │   Registry-based (Tier 2-3, governance-gated)          │  │
│  │   Gas-limited external calls with fallback behavior    │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐  │
│  │              ERC-1155 LP Token Engine                   │  │
│  │   tokenId = hash(poolId, binId)                        │  │
│  │   Fungible per-bin positions                           │  │
│  │   Composable with external DeFi protocols              │  │
│  └────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────┘

         ▲                    ▲                    ▲
         │                    │                    │
    ┌────┴─────┐       ┌─────┴──────┐      ┌─────┴──────┐
    │  Router  │       │  Hook      │      │  External  │
    │ Contract │       │ Contracts  │      │  Protocols │
    └──────────┘       └────────────┘      └────────────┘
```

### 2.2 Kontrat Hiyerarşisi

```
contracts/
├── core/
│   ├── PoolManager.sol          # Ana singleton kontrat
│   ├── BinEngine.sol            # Bin swap/mint/burn matematik
│   ├── BinBitmap.sol            # 3-seviyeli bitmap (dolu bin lookup)
│   ├── FlashAccounting.sol      # Transient storage delta tracking
│   ├── PoolId.sol               # PoolKey -> PoolId hashing
│   └── FeeCalculator.sol        # Fee hesaplama ve dağıtım
│
├── hooks/
│   ├── IHook.sol                # Hook interface tanımı
│   ├── BaseHook.sol             # Hook base kontrat (helpers)
│   ├── HookFlags.sol            # Address-based flag encoding
│   ├── HookRegistry.sol         # Tier 2-3 hook kayıt sistemi
│   └── examples/
│       ├── OracleHook.sol       # TWAP oracle
│       ├── SurgePricingHook.sol # Volatilite bazlı dinamik fee
│       ├── AutoRebalanceHook.sol# Otomatik LP rebalance
│       └── LimitOrderHook.sol   # On-chain limit order
│
├── periphery/
│   ├── Router.sol               # Kullanıcı-facing swap/mint/burn
│   ├── Quoter.sol               # Off-chain swap simülasyonu
│   └── PositionManager.sol      # Multi-bin pozisyon yönetimi
│
├── libraries/
│   ├── BinMath.sol              # Bin fiyat hesaplama
│   ├── SafeCast.sol             # Güvenli tip dönüşümleri
│   ├── FixedPoint128.sol        # Sabit nokta aritmetik
│   └── PoolKeyLib.sol           # PoolKey utilities
│
└── interfaces/
    ├── IPoolManager.sol
    ├── IBinEngine.sol
    ├── IHook.sol
    └── ILockCallback.sol
```

---

## 3. Core Data Yapıları

### 3.1 Pool Tanımlama

```solidity
/// @notice Her havuzun benzersiz kimliği
/// @dev Tüm alanlar immutable — havuz oluşturulduktan sonra değişmez
struct PoolKey {
    address tokenX;      // Daha küçük adres (sıralı)
    address tokenY;      // Daha büyük adres (sıralı)
    uint16  binStep;     // Bin genişliği, basis points cinsinden (1-200)
                         // binStep = 10 → her bin %0.10 fiyat farkı
                         // binStep = 100 → her bin %1.00 fiyat farkı
    address hook;        // Hook kontrat adresi (address(0) = hook yok)
}

/// @notice PoolKey'den türetilen 32-byte havuz kimliği
/// @dev poolId = keccak256(abi.encode(poolKey))
type PoolId is bytes32;
```

### 3.2 Bin Yapısı

```solidity
/// @notice Tekil bir fiyat bin'inin durumu
struct Bin {
    uint128 reserveX;    // Bu bin'deki token X miktarı
    uint128 reserveY;    // Bu bin'deki token Y miktarı
    uint256 totalSupply; // Bu bin için mint edilmiş LP token sayısı
    uint256 accFeeX;     // Kümülatif fee-per-liquidity (token X)
    uint256 accFeeY;     // Kümülatif fee-per-liquidity (token Y)
}
```

**Bin Fiyat Hesaplaması:**

```
price(binId) = (1 + binStep/10000) ^ (binId - OFFSET)

Örnek (binStep = 10, yani %0.10):
  binId 8388608 (OFFSET) → price = 1.0000
  binId 8388609           → price = 1.0010
  binId 8388610           → price = 1.0020
  binId 8388607           → price = 0.9990

Formül:
  price = (1 + binStep / 10_000) ^ (binId - 8_388_608)
```

### 3.3 Pool State

```solidity
/// @notice Bir havuzun tam durumu
struct PoolState {
    uint24  activeBinId;     // Aktif (mevcut fiyat) bin
    uint24  baseFee;         // Baz swap fee (basis points, örn. 30 = %0.30)
    uint24  protocolFee;     // Protokol payı (baseFee'nin %'si)
    bool    initialized;     // Havuz başlatılmış mı
    
    // Bin storage
    mapping(uint24 binId => Bin) bins;
    
    // 3-seviyeli bitmap: hangi bin'lerde likidite var
    // Level 2 (en üst): 256 bit → her bit 65536 bin'i temsil
    // Level 1 (orta):   256-word array → her bit 256 bin'i temsil  
    // Level 0 (alt):    256-word array → her bit 1 bin'i temsil
    mapping(uint16 => uint256) bitmap_level0;
    mapping(uint8  => uint256) bitmap_level1;
    uint256                    bitmap_level2;
}
```

### 3.4 Flash Accounting

```solidity
/// @notice İşlem sırasındaki geçici bakiye değişimleri
/// @dev EIP-1153 transient storage kullanır
/// @dev Lock sona erdiğinde tüm delta'lar sıfır olmalı

// Transient storage slots:
// currencyDelta[token] = net bakiye değişimi
// Pozitif = PoolManager'a borçlu (token yatırılmalı)
// Negatif = PoolManager borçlu (token çekilebilir)
```

---

## 4. Bin Mekanizması

### 4.1 Bin İçi Swap (Zero-Slippage)

Bir bin içinde fiyat sabittir. Swap hesabı basit çarpma işlemidir:

```
Aktif bin'de hem X hem Y reserve varsa:
  X → Y swap: amountOut = amountIn × price × (1 - fee)
  Y → X swap: amountOut = amountIn / price × (1 - fee)

Bin tükendiğinde (tek taraflı kaldığında):
  → Sonraki dolu bin'e geç (bitmap ile O(1) lookup)
  → Yeni bin'in fiyatında devam et
```

**Neden bu önemli:**
- Uniswap v3/v4'te her swap'ta `sqrtPriceX96` hesaplaması gerekiyor → pahalı
- Bin-based'de sadece integer çarpma/bölme → ~%40 daha az gas per-swap

### 4.2 Bin Traversal (Çoklu Bin Swap)

```
User: 10 ETH → USDC swap (binStep=10)

Aktif bin (id=8389000, price=$2000):
  reserveY = 5000 USDC
  → 2.5 ETH karşılığı 5000 USDC verilir
  → Bin tükenir (sadece X kalır)
  → Kalan: 7.5 ETH

Sonraki bin (id=8388999, price=$1999):
  reserveY = 15000 USDC  
  → 7.5 ETH karşılığı 14992.5 USDC verilir
  → Bin kısmen tükenir

Toplam: 10 ETH → 19992.5 USDC (ortalama fiyat: $1999.25)
Aktif bin güncellenir: 8388999
```

### 4.3 Bitmap İndexleme

3 seviyeli bitmap yapısı, ~16 milyon bin arasında O(1)'e yakın "sonraki dolu bin" araması sağlar:

```
Level 2 (1 word = 256 bit):
  Her bit, 65536 bin'lik bir grubu temsil eder
  Eğer bit=1 ise, o grupta en az bir dolu bin var

Level 1 (256 word, her biri 256 bit):
  Her bit, 256 bin'lik bir grubu temsil eder
  
Level 0 (65536 word, her biri 256 bit):
  Her bit, tek bir bin'i temsil eder
  bit=1 → o bin'de likidite var

Arama: findNextBin(currentBin, direction)
  1. Level 0'da mevcut word'de bak → bulursan return
  2. Level 1'e çık, sonraki dolu grubu bul
  3. Level 1 bulamazsa Level 2'ye çık
  4. Yukarıdan aşağı in, ilk dolu bin'i döndür
  
  En kötü durum: 3 storage read (çok nadir)
  Tipik durum: 1 storage read
```

### 4.4 Likidite Ekleme/Çıkarma

```
Mint (Likidite Ekleme):
  LP, bir veya birden fazla bin'e likidite ekler
  Her bin için gerekli X ve Y miktarları bin'in pozisyonuna göre değişir:
  
  - Aktif bin'in altındaki bin'ler: Sadece Y token gerekli (buy-side)
  - Aktif bin: Hem X hem Y gerekli (mevcut orana göre)
  - Aktif bin'in üstündeki bin'ler: Sadece X token gerekli (sell-side)
  
  LP tokenleri ERC-1155 olarak mint edilir:
    tokenId = uint256(keccak256(abi.encode(poolId, binId)))
    amount = LP'nin bin'deki payı (totalSupply'a oranla)

Burn (Likidite Çıkarma):
  LP, ERC-1155 tokenlerini yakar
  Oransal olarak X ve Y reserve'den pay alır
  Biriken fee'ler otomatik olarak dahil edilir
```

---

## 5. Hook Sistemi

### 5.1 Hook Yetki Katmanları

```
┌─────────────────────────────────────────────────────────┐
│ Tier 0: View-Only Hook                                  │
│   Erişim:  Pool state okuma, event emission             │
│   Kısıt:  Hiçbir state değiştiremez                     │
│   Risk:   Sıfıra yakın                                  │
│   Deploy: Permissionless (address flag)                  │
│   Örnek:  Oracle, analytics, logging                    │
├─────────────────────────────────────────────────────────┤
│ Tier 1: Fee-Modifying Hook                              │
│   Erişim:  Dinamik fee hesaplama + Tier 0               │
│   Kısıt:  Swap/mint/burn reddedemez, delta değiştiremez │
│   Risk:   Düşük (en kötü: yanlış fee)                   │
│   Deploy: Permissionless (address flag)                  │
│   Örnek:  Surge pricing, VIP discount, time-based fee   │
├─────────────────────────────────────────────────────────┤
│ Tier 2: Flow-Modifying Hook                             │
│   Erişim:  Swap/mint/burn reddedebilir + Tier 1         │
│   Kısıt:  Delta değiştiremez, fon akışına dokunamaz     │
│   Risk:   Orta (DoS mümkün, fonlar güvende)             │
│   Deploy: Registry (governance/timelock onayı)          │
│   Örnek:  Whitelist, TWAMM, KYC-gated pool             │
├─────────────────────────────────────────────────────────┤
│ Tier 3: Delta-Modifying Hook                            │
│   Erişim:  Token delta'larını değiştirebilir + Tier 2   │
│   Kısıt:  Yok (tam erişim)                              │
│   Risk:   Yüksek (fonlar risk altında)                  │
│   Deploy: Registry + timelock + audit gereksinimi       │
│   Örnek:  Custom curves, protocol-owned liquidity,      │
│           NoOp swap (hook tüm swap'ı handle eder)       │
└─────────────────────────────────────────────────────────┘
```

### 5.2 Hook Callback Noktaları (10 adet)

```
Pool Lifecycle:
  1. beforeInitialize  → Pool oluşturma öncesi validasyon
  2. afterInitialize   → Pool oluşturma sonrası setup

Swap:
  3. beforeSwap        → Fee override, swap reddi, pre-logic
  4. afterSwap         → Oracle kayıt, post-logic, analytics
  5. onBinCross        → Bin geçişi eventi (BIN-SPECIFIC, YENİ!)

Liquidity:
  6. beforeMint        → LP ekleme öncesi kontrol
  7. afterMint         → LP ekleme sonrası logic
  8. beforeBurn        → LP çıkarma öncesi kontrol
  9. afterBurn         → LP çıkarma sonrası logic

Fee:
  10. getDynamicFee    → Tier 1+ hook'lar için fee hesaplama
```

**`onBinCross` — BSH'nin Özel Hook Noktası:**
Bu, ne Uniswap v4'te ne de Ekubo'da var. Fiyat yeni bir bin'e geçtiğinde tetiklenir. Use case'ler:
- Range order/limit order tetikleme
- Bin-level oracle observation
- Volatilite ölçümü (kaç bin geçildi)
- Auto-rebalance trigger

### 5.3 Hook Konfigürasyon Modeli (Hibrit)

**Tier 0-1: Address-Based Flags (Permissionless)**

Hook kontratının adresinin son 12 biti callback konfigürasyonunu, son 13. ve 14. bit tier'ı encode eder:

```
Address son 14 bit:
  [13:12] = Tier (00=T0, 01=T1, 10=T2, 11=T3)
  [11]    = beforeInitialize
  [10]    = afterInitialize
  [9]     = beforeSwap
  [8]     = afterSwap
  [7]     = onBinCross
  [6]     = beforeMint
  [5]     = afterMint
  [4]     = beforeBurn
  [3]     = afterBurn
  [2]     = getDynamicFee
  [1]     = beforeSwapReturnDelta (Tier 3 only)
  [0]     = afterSwapReturnDelta  (Tier 3 only)
  
Tier 0-1 hook deploy:
  1. Hook kodunu yaz
  2. CREATE2 ile doğru adres mine et
  3. Deploy et
  → Kimsenin izni gerekmez
  
Tier 2-3 hook deploy:
  1. Hook kodunu yaz + audit ettir
  2. HookRegistry'ye başvur
  3. Governance/timelock onayı
  4. Registry'de tier ataması yapılır
  5. Deploy et (adres flag'leri registry ile çapraz kontrol)
```

### 5.4 Hook Interface Tanımı

```solidity
interface IHook {
    // ═══════════════ TIER 0+ (View/Analytics) ═══════════════
    
    function beforeInitialize(
        address sender,
        PoolKey calldata key,
        uint24 activeBinId
    ) external returns (bytes4);
    
    function afterInitialize(
        address sender,
        PoolKey calldata key,
        uint24 activeBinId
    ) external returns (bytes4);
    
    function afterSwap(
        address sender,
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        uint128 amountOut,
        uint24 activeBinId
    ) external returns (bytes4, int128 deltaOverride);
    // deltaOverride: Tier 3 only, aksi halde 0
    
    function onBinCross(
        PoolKey calldata key,
        uint24 fromBinId,
        uint24 toBinId,
        bool direction
    ) external returns (bytes4);
    
    function afterMint(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (bytes4);
    
    function afterBurn(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts
    ) external returns (bytes4);
    
    // ═══════════════ TIER 1+ (Fee Modification) ═══════════════
    
    function getDynamicFee(
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn
    ) external view returns (uint24 fee);
    
    // ═══════════════ TIER 2+ (Flow Control) ═══════════════
    
    function beforeSwap(
        address sender,
        PoolKey calldata key,
        bool swapForY,
        uint128 amountIn,
        bytes calldata hookData
    ) external returns (bytes4, bool proceed, uint24 feeOverride);
    // proceed=false → swap iptal
    
    function beforeMint(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (bytes4, bool proceed);
    
    function beforeBurn(
        address sender,
        PoolKey calldata key,
        uint24[] calldata binIds,
        uint256[] calldata amounts,
        bytes calldata hookData
    ) external returns (bytes4, bool proceed);
}
```

### 5.5 Hook Güvenlik Mekanizmaları

```
1. Gas Limiti:
   Her hook callback'i maksimum gas limiti ile çağrılır.
   - Tier 0-1: Hook revert/gas-out → hook atlanır, işlem devam eder
   - Tier 2-3: Hook revert → tüm işlem revert eder

2. Reentrancy Koruması:
   hookCallDepth counter ile iç içe çağrı derinliği sınırlandırılır.
   Maksimum derinlik: 2 (hook → PoolManager → hook kabul edilmez)

3. Return Value Doğrulama:
   Her callback doğru selector döndürmeli (bytes4).
   Yanlış return → callback yok sayılır (Tier 0-1) veya revert (Tier 2-3).

4. Delta Sınırları (Tier 3):
   afterSwapReturnDelta değeri sınırlı:
   |deltaOverride| <= amountOut * MAX_DELTA_RATIO (örn. %10)
   Bu, hook'un swap sonucunu makul ölçüde değiştirmesine izin verir
   ama tüm fonları çalmasını engeller.

5. Immutability:
   Hook adresi PoolKey'in parçası → havuz oluşturulduktan sonra
   hook değiştirilemez. Upgrade istiyorsan proxy pattern kullanmalısın
   ama bu durumda Tier 2-3 gerektirir.
```

### 5.6 Hook State Yönetimi

```
Kalıcı State (Hook kontratında):
  → Oracle observations
  → Kümülatif fee verileri
  → Limit order kayıtları
  → Kullanıcı pozisyon metadata'sı

Per-Transaction State (EIP-1153 Transient Storage):
  → beforeSwap'tan afterSwap'a veri geçirme
  → İşlem-spesifik flag'ler
  → Geçici hesaplama sonuçları

PoolManager Hook State Slots (opsiyonel):
  → Sık erişilen küçük state
  → mapping(PoolId => mapping(bytes32 => bytes32))
  → Hook, PoolManager aracılığıyla okur/yazar
  → External call overhead'i azaltır
```

---

## 6. Flash Accounting

### 6.1 Lock Mekanizması

```
Kullanıcı İşlem Akışı:

1. Router.swap() çağrılır
2. Router → PoolManager.lock(callbackData) çağrır
3. PoolManager:
   a. currentLocker = msg.sender
   b. Router.lockCallback(callbackData) çağrır
4. lockCallback içinde:
   a. PoolManager.swap() → currencyDelta güncellenir
   b. PoolManager.swap() (2. hop) → delta güncellenir
   c. Net pozitif delta'lar için: token transfer → PoolManager
   d. Net negatif delta'lar için: PoolManager → token transfer
5. PoolManager settlement kontrolü:
   ∀ token: currencyDelta[token] == 0 olmalı
   Aksi halde → REVERT
6. Lock serbest bırakılır

Avantaj: 3-hop swap'ta sadece net fark transfer edilir.
Örnek:
  Hop 1: 1 ETH → 2000 USDC
  Hop 2: 2000 USDC → 0.08 WBTC
  Hop 3: 0.08 WBTC → 1.02 ETH (arbitraj)
  
  Net transfer: Kullanıcıdan 1 ETH alınır, 1.02 ETH verilir
  USDC ve WBTC hiç transfer edilmez! (sadece internal delta)
```

### 6.2 Transient Storage Kullanımı

```solidity
// EIP-1153 tstore/tload ile:
// - Her lock başlangıcında otomatik sıfır
// - Transaction sonunda otomatik temizlenir
// - SSTORE'dan ~10x daha ucuz

// Slot hesaplama:
// slot = keccak256(abi.encode(CURRENCY_DELTA_SLOT, tokenAddress))
// tstore(slot, delta)
// tload(slot) → delta
```

---

## 7. Fee Mekanizması

### 7.1 Fee Yapısı

```
Total Fee = Base Fee + Dynamic Fee (hook) + Protocol Fee

Base Fee:
  Havuz oluşturulurken ayarlanır (PoolKey'in parçası DEĞİL, 
  PoolState'te tutulur)
  Aralık: 1 - 10000 basis points (%0.01 - %100)
  Değiştirilmez (immutable per pool)
  
Dynamic Fee (Hook Override):
  Tier 1+ hook'lar getDynamicFee() ile hesaplar
  Base fee'yi OVERRIDE eder (toplam değil, yerine geçer)
  Her swap'ta farklı olabilir
  
Protocol Fee:
  Base/dynamic fee'nin bir yüzdesi protokole ayrılır
  Governance tarafından ayarlanır (global)
  Aralık: 0 - 2500 (fee'nin %0 - %25'i)
```

### 7.2 Fee Dağıtımı (Bin Bazlı)

```
Fee, swap sırasında kullanılan bin'lere proportional olarak dağıtılır.

Her bin swap'ta kullanıldığında:
  feeAmount = swapAmountInBin × feeRate
  
  feePerLiquidity = feeAmount × 2^128 / bin.totalSupply
  bin.accFeeX += feePerLiquidityX  (X token fee ise)
  bin.accFeeY += feePerLiquidityY  (Y token fee ise)

LP fee claim:
  earnedFeeX = (bin.accFeeX - userLastAccFeeX) × userShare / 2^128
  earnedFeeY = (bin.accFeeY - userLastAccFeeY) × userShare / 2^128

Bu model Uniswap v3'ün feeGrowthGlobal mekanizmasına benzer
ama bin bazlı olduğu için daha granüler ve adil.
```

---

## 8. Periphery Kontratları

### 8.1 Router

```
Router, kullanıcıların PoolManager ile etkileşim kurmasını sağlayan
dış kontrat. lock() mekanizmasını abstract eder.

Fonksiyonlar:
  swap(SwapParams)         → Tek veya multi-hop swap
  addLiquidity(MintParams) → Bir veya birden fazla bin'e LP ekleme
  removeLiquidity(BurnParams) → LP çıkarma
  
SwapParams:
  PoolKey[] path;        // Swap yolu (multi-hop)
  bool[]    swapForY;    // Her hop için direction
  uint128   amountIn;    // Girdi miktarı
  uint128   minAmountOut;// Minimum çıktı (slippage koruması)
  uint256   deadline;    // İşlem son geçerlilik zamanı
  bytes     hookData;    // Hook'lara iletilecek data

MintParams:
  PoolKey   key;
  uint24[]  binIds;         // Likidite eklenecek bin'ler
  uint256[] liquidityAmts;  // Her bin için miktar
  uint128   maxAmountX;     // Maksimum X token harcaması
  uint128   maxAmountY;     // Maksimum Y token harcaması
  uint256   deadline;
  bytes     hookData;
  
Distribution Shapes (LP Stratejileri):
  Spot:    Tüm likidite aktif bin'de (maksimum fee, maksimum IL)
  Uniform: Eşit dağılım N bin'e (dengeli)
  Curve:   Normal dağılım şeklinde (ortada yoğun, kenarlarda seyrek)
  Bid-Ask: Aktif bin'in iki tarafına ağırlıklı (market-maker style)
```

### 8.2 Quoter

```
Off-chain swap simülasyonu için view fonksiyonları.
Gerçek storage'dan okur ama state değiştirmez.

quoteSwap(PoolKey, swapForY, amountIn) → (amountOut, binsCrossed, fee)
quoteMint(PoolKey, binIds, amounts)    → (requiredX, requiredY)
```

### 8.3 PositionManager

```
Multi-bin pozisyon yönetimi ve otomasyonu.

createPosition(PoolKey, strategy, totalAmount)
  → Strateji'ye göre bin'lere otomatik dağıtım
  → Tek transaction'da birden fazla bin'e mint

rebalance(positionId, newBinIds)
  → Mevcut pozisyonu burn et
  → Yeni bin'lere mint et
  → Tek transaction (flash accounting sayesinde verimli)
```

---

## 9. Gas Optimizasyonları

### 9.1 Hedef Gas Tüketimi

```
İşlem                    | Hedef Gas  | Uni v4 Karşılaştırma
─────────────────────────┼────────────┼──────────────────────
Basit swap (1 bin)       |   ~80,000  |  ~100,000
Swap (3 bin traversal)   |  ~120,000  |  ~150,000
3-hop swap               |  ~160,000  |  ~180,000
LP ekleme (1 bin)        |   ~90,000  |  ~120,000
LP ekleme (5 bin)        |  ~180,000  |  ~250,000
LP çıkarma (1 bin)       |   ~80,000  |  ~110,000
Pool oluşturma           |   ~60,000  |   ~80,000
```

### 9.2 Optimizasyon Teknikleri

```
1. Transient Storage (EIP-1153):
   Flash accounting delta'ları tstore/tload ile
   ~10x daha ucuz SSTORE/SLOAD'a göre

2. Bin İçi Swap Matematiği:
   Sabit fiyat × miktar (integer multiply)
   vs. sqrtPriceX96 hesaplama (v3/v4)
   ~%40 daha az compute per-bin

3. Bitmap Lookup:
   3-seviyeli bitmap ile O(1) sonraki dolu bin bulma
   vs. linear scan

4. Tight Packing:
   Bin state'inde reserveX ve reserveY uint128 olarak
   tek slot'a pack ediliyor

5. Minimal External Calls:
   Hook callback'ler sadece aktif flag'ler için çağrılır
   Hook yoksa → sıfır overhead
   
6. ERC-1155 Batch Operations:
   Birden fazla bin'e tek işlemde mint/burn
```

---

## 10. Güvenlik Modeli

### 10.1 Tehdit Analizi

```
T1: Singleton Riski
  Tehdit:  Tek kontrat = tek hata noktası
  Etki:    Tüm havuzların fonları risk altında
  Mitigasyon:
    - Kapsamlı audit (en az 2 bağımsız firma)
    - Formal verification (kritik fonksiyonlar için)
    - Bug bounty programı
    - Aşamalı launch (TVL cap ile başla)
    - Emergency pause mekanizması (governance multisig)

T2: Malicious Hook
  Tehdit:  Kötü niyetli hook ile havuz oluşturma
  Etki:    O havuza LP ekleyen kullanıcıların fonu risk altında
  Mitigasyon:
    - Tier sistemi: Tier 0-1 fona dokunamaz
    - Tier 2-3 için governance onayı
    - Frontend'de hook tier göstergesi
    - Delta sınırları (Tier 3)
    - Gas limiti per callback

T3: Flash Loan Attack
  Tehdit:  Flash loan ile geçici likidite manipülasyonu
  Etki:    Oracle manipülasyonu, sandwich attack
  Mitigasyon:
    - Oracle hook: block.timestamp bazlı TWAP
    - onBinCross ile anlık fiyat değişimi algılama
    - Surge pricing hook ile yüksek volatilitede fee artışı

T4: Reentrancy
  Tehdit:  Hook callback'lerinde reentrancy exploit
  Etki:    Fon kaybı, state inconsistency
  Mitigasyon:
    - hookCallDepth limiti
    - lock() mekanizması ile ordered access
    - CEI pattern (Checks-Effects-Interactions)

T5: Integer Overflow/Underflow
  Tehdit:  Bin math veya fee hesaplamada overflow
  Etki:    Yanlış swap miktarları, fon kaybı
  Mitigasyon:
    - Solidity 0.8+ default overflow check
    - SafeCast kütüphanesi
    - FixedPoint128 ile kontrollü aritmetik
    - Fuzz testing (Foundry)
```

### 10.2 Access Control

```
PoolManager:
  - initialize():    Permissionless (herkes havuz oluşturabilir)
  - swap():          Sadece lock() callback içinden
  - mint():          Sadece lock() callback içinden
  - burn():          Sadece lock() callback içinden
  - setProtocolFee(): Governance only (multisig/timelock)
  - emergencyPause(): Governance only (daha hızlı multisig)
  - collectProtocolFee(): Governance/treasury

HookRegistry:
  - registerHook():   Governance/timelock
  - setTier():        Governance/timelock
  - revokeHook():     Emergency multisig (Tier 2-3 only)
```

---

## 11. Geliştirme Planı

### Faz 1: Core Kontratlar (Hafta 1-3)

```
Hafta 1:
  □ BinMath.sol — Fiyat hesaplama kütüphanesi
  □ BinBitmap.sol — 3-seviyeli bitmap implementasyonu
  □ PoolId.sol — PoolKey hashing
  □ Birim testler (Foundry)

Hafta 2:
  □ PoolManager.sol — Singleton iskelet
    - Pool initialization
    - Lock mekanizması
    - Flash accounting (transient storage)
  □ BinEngine.sol — Swap/mint/burn core logic
  □ FeeCalculator.sol
  □ Integration testler

Hafta 3:
  □ ERC-1155 LP token entegrasyonu
  □ Multi-bin mint/burn
  □ Multi-hop swap
  □ Gas optimizasyonu (ilk pass)
  □ Kapsamlı test suite
```

### Faz 2: Hook Sistemi (Hafta 4-5)

```
Hafta 4:
  □ IHook.sol — Interface tanımı
  □ BaseHook.sol — Base kontrat
  □ HookFlags.sol — Address flag encoding/decoding
  □ PoolManager hook dispatch entegrasyonu
  □ Tier 0-1 permissionless hooks

Hafta 5:
  □ HookRegistry.sol — Tier 2-3 kayıt sistemi
  □ Hook gas limiti ve fallback mekanizması
  □ onBinCross callback implementasyonu
  □ Örnek hook'lar:
    - OracleHook (Tier 0)
    - SurgePricingHook (Tier 1)
    - LimitOrderHook (Tier 2)
  □ Hook interaction testleri
```

### Faz 3: Periphery (Hafta 6-7)

```
Hafta 6:
  □ Router.sol — Kullanıcı-facing kontrat
  □ Quoter.sol — Off-chain simülasyon
  □ PositionManager.sol — LP strateji yönetimi
  □ Multi-hop routing logic

Hafta 7:
  □ Gas optimizasyonu (ikinci pass)
  □ Fuzz testing (Foundry)
  □ Invariant testing
  □ Edge case coverage
  □ Dokümantasyon
```

### Faz 4: Audit ve Launch (Hafta 8-12)

```
Hafta 8-10:
  □ Internal security review
  □ External audit (Firma 1)
  □ Bug fixes

Hafta 10-11:
  □ External audit (Firma 2)
  □ Testnet deployment (Sepolia/Goerli)
  □ Bug bounty programı başlatma

Hafta 12:
  □ Mainnet deployment
  □ TVL cap ile aşamalı launch
  □ Hook geliştirici dokümantasyonu
  □ SDK release
```

---

## 12. Kontrat Yazım Sırası

Aşağıdaki sıra, bağımlılık grafiğine göre belirlenmiştir.
Her kontrat, kendinden önceki kontratların tamamlanmış olmasını gerektirir.

```
Sıra │ Kontrat               │ Bağımlılık          │ Satır (tahmini)
─────┼───────────────────────┼─────────────────────┼────────────────
  1  │ libraries/BinMath.sol │ Yok                 │ ~120
  2  │ libraries/PoolKeyLib  │ Yok                 │ ~30
  3  │ core/BinBitmap.sol    │ Yok                 │ ~150
  4  │ core/FeeCalculator    │ BinMath             │ ~60
  5  │ interfaces/IHook.sol  │ Yok                 │ ~80
  6  │ hooks/HookFlags.sol   │ IHook               │ ~60
  7  │ core/BinEngine.sol    │ BinMath, Bitmap,Fee │ ~300
  8  │ core/FlashAccounting  │ Yok                 │ ~80
  9  │ core/PoolManager.sol  │ Hepsi               │ ~500
 10  │ hooks/BaseHook.sol    │ IHook, HookFlags    │ ~100
 11  │ hooks/HookRegistry    │ IHook               │ ~120
 12  │ periphery/Router.sol  │ PoolManager         │ ~250
 13  │ periphery/Quoter.sol  │ PoolManager         │ ~150
─────┼───────────────────────┼─────────────────────┼────────────────
     │ TOPLAM (tahmini)      │                     │ ~2000
```

---

## 13. Test Stratejisi

### 13.1 Test Kategorileri

```
Unit Tests (her kontrat ayrı):
  - BinMath: Fiyat hesaplama doğruluğu, edge case'ler
  - BinBitmap: Bit set/unset, findNextBin her yönde
  - FeeCalculator: Fee hesaplama, overflow koruması
  - FlashAccounting: Delta tracking, settlement check

Integration Tests:
  - Basit swap (tek bin)
  - Multi-bin swap (3+ bin traversal)
  - Multi-hop swap (3 havuz)
  - Mint → swap → burn flow
  - Hook callback sıralaması

Fuzz Tests (Foundry):
  - Rastgele swap amounts ile invariant kontrolü
  - Rastgele mint/burn ile totalSupply tutarlılığı
  - Fee hesaplama ile reserve tutarlılığı

Invariant Tests:
  - ∀ pool: sum(bin.reserveX) + sum(bin.reserveY) == total deposited - fees
  - ∀ bin: bin.totalSupply > 0 ↔ bitmap bit == 1
  - ∀ swap: amountOut <= theoretical maximum
  - Flash accounting: ∀ token, delta == 0 after lock()

Gas Benchmarks:
  - Her işlem tipi için gas ölçümü
  - Bin sayısına göre gas scaling testi
  - Hook overhead ölçümü
```

---

## 14. Açık Tasarım Kararları

Aşağıdaki konular implementasyon sırasında finalize edilecek:

```
K1: Bin Step Aralığı
  Soru:  binStep min/max ne olmalı?
  Seçenek A: 1-200 bps (Trader Joe gibi)
  Seçenek B: 1-500 bps (daha geniş, exotic pair'ler için)
  Mevcut Karar: A (1-200 bps) ile başla, genişletilebilir

K2: Maksimum Bin Traversal per Swap
  Soru:  Tek swap'ta kaç bin geçilebilir?
  Seçenek A: Limit yok (gas'a bırak)
  Seçenek B: Configurable limit (örn. 100 bin)
  Mevcut Karar: B (gas koruması için)

K3: Protocol Fee Modeli
  Soru:  Protokol fee nasıl ayrılsın?
  Seçenek A: Swap fee'den yüzde (Uniswap tarzı)
  Seçenek B: Withdrawal fee (Ekubo tarzı)
  Seçenek C: İkisi birden
  Mevcut Karar: A ile başla, B opsiyonel olarak eklenebilir

K4: Hook Fee Payı
  Soru:  Hook geliştiricileri fee'den pay alabilir mi?
  Seçenek A: Hayır (hook tamamen ücretsiz çalışır)
  Seçenek B: Evet, hook Tier 1+ ise fee'nin bir kısmı hook'a)
  Mevcut Karar: B (hook ekosistemini teşvik etmek için)
  
K5: Native ETH Desteği
  Soru:  WETH yerine native ETH kabul edilsin mi?
  Seçenek A: Sadece ERC-20 (basit)
  Seçenek B: Native ETH + ERC-20 (UX daha iyi, v4 gibi)
  Mevcut Karar: B (kullanıcı deneyimi için)

K6: ERC-1155 Token ID Encoding
  Soru:  LP token ID nasıl hesaplansın?
  Seçenek A: keccak256(poolId, binId) → collision-resistant
  Seçenek B: poolId[0:20] ++ binId → readable ama collision riski
  Mevcut Karar: A (güvenlik öncelikli)
```

---

## Sonuç

BSH Protocol, mevcut AMM mimarilerinin en güçlü yönlerini birleştiren
yeni nesil bir havuz tasarımı sunuyor:

- **Trader Joe'dan**: Bin-based liquidity → sezgisel, fungible, zero-slippage
- **Uniswap v4'ten**: Singleton + flash accounting → gas verimliliği
- **Ekubo'dan**: Extension/hook modeli → modülerlik, safe reentrancy ilhamı
- **Orijinal**: onBinCross callback, katmanlı hook tier sistemi, hibrit konfigürasyon

İlk yazılacak kontrat: `libraries/BinMath.sol`
