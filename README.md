# SK ENTERPRISES — Complete System (Frontend + Backend)

> **Version 2 (Dec 2026).** Start with `PROJECT_CONTEXT.md` (what changed and why), then `docs/DEPLOY.md`
> (GitHub + Vercel + Supabase, free plans) and `docs/MOVE_LIVE_DATA.md` (moving today's live data).
> The new backend is `backend/v2/`; `backend/1_own_project` and `backend/2_new_client` are the OLD version,
> kept only for reference — do not run them on a v2 project. The rest of this README describes the old version.

Factory ERP: **Loom Planning · Warehouse · Cutting**, ek login portal ke saath.
Designed & Developed by: **Sharad Kumar**

Version: 15 Dec 2026

---

## 1. Folder ka naksha

```
SK_ENTERPRISES_Complete/
├── README.md                          ← ye file
├── frontend/
│   ├── index.html                     ← DEPLOY wali file (GitHub → Vercel). Isme sab kuch andar hai.
│   └── source/                        ← padhne / badalne layak code
│       ├── portal.html                ← Login, Dashboard, User Management, Licenses (apps ki jagah @@APP_..@@)
│       └── apps/
│           ├── loom-planning.html     ← Loom Planning app
│           ├── warehouse.html         ← Warehouse app (Roll Receive, QR, Stock, Issue, Packing)
│           └── cutting.html           ← Cutting app (Production Entry, Wastage, Batches, Reports)
├── backend/
│   ├── 1_own_project/                 ← AAPKA apna Supabase (sk_enterprises) — isi kram me
│   │   ├── 01_SK_ENTERPRISES_Full_Backend.sql   (Users + Loom + Warehouse + Cutting tables/functions)
│   │   ├── 02_SK_Presence_Update.sql            (Live Online/Offline + "Working in…")
│   │   ├── 03_SK_Roll_Lookup.sql                (Cutting me QR scan par Warehouse ki latest details)
│   │   └── 04_SK_License_Setup.sql              (License Control — sirf aapke project me)
│   └── 2_new_client/                  ← NAYE CLIENT ke apne Supabase project ke liye
│       ├── SK_Client_Setup_FULL.sql             (ek file me sab — laptop par)
│       ├── SK_Client_Setup_Part1.sql            (phone par: pehle ye)
│       └── SK_Client_Setup_Part2.sql            (phir ye)
└── tools/
    └── build_index.py                 ← source/ se dobara frontend/index.html banata hai
```

---

## 2. System kaise kaam karta hai

- **Frontend** = ek single file `index.html`. Isme portal (login + dashboard) hai, aur teeno apps
  base64 ke roop me andar band hain. App kholne par portal use iframe me turant chala deta hai.
- **Backend** = Supabase (PostgreSQL). Saara kaam **RPC functions** se hota hai
  (`security definer`). Tables par seedha access band hai (RLS on, anon ka access revoke).
- **Login**: password ka SHA-256 hash (`'sk-ent::' + password`) server par check hota hai.
  Wahi login teeno apps me chalta hai (ek baar login, sab jagah).
- **Rights**: User Management me har user ke tabs / edit / delete rights — teeno apps maante hain.
- **Live status**: har ~25 sec ping → User Management me Online/Offline aur "Working in <module>".
- **Block**: Block dabate hi user ~5 sec me har device se bahar.
- **License** (domain se):
  - system khulte hi central license server (aapka Supabase) se poochta hai: *is web address ka license?*
  - Owner (aap) → kabhi lock nahi · Client → modules / users limit / expiry · Demo → expiry + watermark
  - Galat address (copy) → "Unauthorized Copy" · Expired / Stop → lock · Internet na ho → 3 din tak chalta hai
  - **Client ka data uske apne Supabase me** — License panel me uska URL + anon key daalte hi
    portal aur teeno apps apne aap usi se jud jaate hain.

---

## 3. Aapka apna system — deploy

1. **Supabase (sk_enterprises)** → SQL Editor → `backend/1_own_project/` ki files **01 → 02 → 03 → 04** kram me Run.
   (Sab files dobara chalana safe hai.)
2. **GitHub** (repo `SK_ENTERPRISES`) → `frontend/index.html` upload → Commit.
3. **Vercel** apne aap deploy karta hai → https://sk-enterprises-gold.vercel.app
4. Pehla login (sirf naye database par): `admin / admin123` → turant password badlo.

> Owner license address: `sk-enterprises-gold.vercel.app`. Kisi aur address se khologe to
> "Unauthorized Copy" aayega — address badla ho to License panel → Owner → Edit.

---

## 4. Naya client (≈ 20 min)

1. supabase.com → **New project** (Region: Mumbai) → DB password private rakho.
2. Us project ke SQL Editor me `backend/2_new_client/` → **Part1 → Part2** (ya FULL) Run.
3. Project Settings → API → **Project URL** + **anon / public key** copy karo
   (⚠️ service_role / secret key **kabhi nahi**).
4. Vercel → Add New → Project → wahi `SK_ENTERPRISES` repo → naam jaise `client-erp` → Deploy.
5. Apne portal me **Licenses → + New Client**: naam, Vercel address, modules, users, valid till,
   aur Supabase URL + anon key → Save.
6. Client ka link kholo → `admin / admin123` → password badlo → client ke users banao → looms ki ginti set karo.

---

## 5. Code badalna ho to

1. `frontend/source/apps/…` ya `frontend/source/portal.html` me badlav karo.
2. Zip ke main folder se chalao:
   ```
   python3 tools/build_index.py
   ```
3. Naya `frontend/index.html` ban jaata hai → GitHub par upload.

> `portal.html` me `@@APP_LOOM@@`, `@@APP_WAREHOUSE@@`, `@@APP_CUTTING@@` jagah-daar hain — inhe mat hatana.

---

## 6. Suraksha — zaroor padhein

- File me sirf Supabase ki **anon / public key** hai — ye public hoti hai, theek hai.
- **service_role / secret key** aur **database password** kabhi kisi file, GitHub, chat ya client ko mat dena.
- Client ko kabhi **source** mat dena — sirf deploy wali file, aur woh bhi license / domain lock ke saath.
  (Client ko dene se pehle code obfuscation karna baaki hai.)
- Roz ka backup apne paas rakhein (Warehouse → Backup, Loom / Cutting → Backup & Restore,
  aur Supabase Pro ka daily backup).
- Ye zip aapka **asli source code** hai — ise private jagah (Google Drive / private GitHub) par rakhein.

---

## 7. Database — ek nazar me

| Hissa | Tables / functions (mukhya) |
|---|---|
| Users & login | `sk_users`, `sk_login`, `sk_user_*`, `_sk_app_auth`, `_sk_admin` |
| Financial year | `sk_fy_*` |
| Live status | `sk_presence`, `sk_presence_ping`, `sk_presence_list` |
| Loom Planning | `loom_*` (state, FY, login) |
| Warehouse | `wh_kv` + `wh_kv_put / since / ver / del`, `wh_roll_find` |
| Cutting | `comsyn_*` (records, state, heartbeat, FY, devices) |
| License (sirf Owner) | `sk_license`, `sk_license_check / list / save / status / extend / delete` |

---

© 2026 SK ENTERPRISES. All rights reserved. · Designed & Developed by: Sharad Kumar
