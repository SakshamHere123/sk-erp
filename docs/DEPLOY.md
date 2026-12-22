# Deploying SK ERP (free plans now, paid later)

Everything here works on free plans: **GitHub Free**, **Vercel Hobby**, **Supabase Free**.
When a buyer starts paying, follow "Going paid" at the end.

## 0. Who owns what

| Thing | Owner | Why |
|---|---|---|
| GitHub repo (private) | Sharad (brother) | the code and its history |
| Supabase **live** project | Sharad | real company data |
| Supabase **test** project | whoever tests (now: Sparsh's `sk-erp-test`) | trying changes without touching real data |
| Vercel projects (test + live) | Sharad | the two websites |
| Domain | Sharad | e.g. `app.yourbrand.in`, `test.yourbrand.in` |

Supabase Free allows **2 active projects per person** (counted for every Owner/Administrator).
So the test project can stay in Sparsh's account, and Sharad keeps his old live project + the new v2 live
project during the move. After the move he pauses the old one.

### Handing a Supabase project to someone else (e.g. the test project to Sharad)
1. Sharad (logged in to Supabase) → his organization → **Team** → invite Sparsh's email as **Developer**.
2. Sparsh accepts, then opens the project → **Project Settings → General → Transfer project** → choose
   Sharad's organization. (Only an Owner of the project's current organization can do this.)
3. Data, URL and keys stay the same; nothing needs to be rebuilt.
4. Sharad removes Sparsh from his organization afterwards (or keeps him as Developer).
Blocked? Supabase shows the reason, e.g. Sharad already has 2 active free projects (pause one first) or the
project is connected to GitHub (disconnect first). Docs: https://supabase.com/docs/guides/platform/project-transfer

## 1. GitHub (E4)
1. github.com → New repository → **Private** → name `sk-erp`.
2. Upload this whole folder (or `git init && git add . && git commit -m "v2" && git push`).
   `.gitignore` keeps the live settings, built files and backups out of the repo.
3. Create a branch **`test`** (Branches → New branch). Work goes to `test` first, then is merged to `main`.
4. Every push runs **Checks** (Actions tab): script syntax, Loom merge rules, all database tests, a build and a
   scan for secret keys. **Do not merge to `main` while it shows a red ✗.**

## 2. Supabase (both projects: test and live)
1. New project (region closest to the factory, e.g. Mumbai). Save the database password in a password manager.
2. SQL Editor → run `backend/v2/01_core_auth.sql`, `02_apps.sql`, `03_tables.sql`, `04_move_old_data.sql`,
   `05_audit.sql`, `06_platform.sql` (in this order).
3. Edge Functions → deploy `admin-users` and `ai-scan` from `backend/v2/functions/`.
4. Authentication → Sign In / Providers: **turn off "Allow new users to sign up"**; minimum password length 8.
5. Create the company and its owner (see `docs/MOVE_LIVE_DATA.md` step 2), or move the old data (same file).
   Then mark **your own** company as the seller, once (this turns on the *Clients* screen for its owner):
   `update public.companies set kind = 'owner' where code = 'your-company-code';`
   New client companies are then made from the app (*Clients → + New client company*), not with SQL.
6. Settings → API Keys: note the **Project URL** and the **publishable key** (`sb_publishable_…`).
   Never use the secret / service_role key in the website — the build stops if you try.

## 3. Vercel: two websites from one repo (E3)
For each of **test** and **live**: Vercel → Add New → Project → import the GitHub repo, then
* Framework preset: **Other**. Build/output settings come from `vercel.json` (leave them empty).
* Settings → Environment Variables (Production):
  * `SK_ENV` = `test` or `live`
  * `SK_SUPABASE_URL` = that Supabase project's URL
  * `SK_SUPABASE_KEY` = that project's publishable key
* Settings → Git → Production Branch: **`test`** for the test website, **`main`** for the live website.

The build (`python3 tools/build_index.py --config env`) makes `frontend/dist/index.html`, the only file served —
the source files are not published. The test website shows a red **TEST SITE** ribbon.
`vercel.json` also sends security headers (what the page may load and talk to, no framing by other sites).
If you add a new outside service to the code, add its address to `connect-src` in `vercel.json`
(`tools/tests/test_part_e.py` finds anything that gets blocked).

## 4. Domain (E2)
Buy a domain (a `.in` is about ₹600–900 a year at any registrar, or in Vercel → Domains).
Live project → Settings → Domains → add `app.yourbrand.in`; test project → add `test.yourbrand.in`.
Vercel shows the DNS record to add at the registrar (usually a CNAME to `cname.vercel-dns.com`); HTTPS is automatic.
For each client you can add `clientname.yourbrand.in` to the live project (Hobby allows 50 domains per project).

## 5. Nightly backups (E6)
GitHub repo → Settings → Secrets and variables → Actions → **New repository secret**:
* `SUPABASE_DB_URL` — **live** project → Connect → Session pooler connection string (with the DB password)
* `BACKUP_PASSPHRASE` — a long new password. **Keep it in a password manager: without it no backup can be opened.**

Then Actions → **Nightly backup** → Run workflow once to check. Every night at 02:07 (India time) it saves an
encrypted file (company data + sign-in accounts) for 30 days: Actions → the run → Artifacts.
The nightly database access also helps keep a free project from pausing (check the dashboard weekly anyway).

**Restore** (into a NEW Supabase project with steps 2.1–2.4 done, nothing else added):
```bash
export SUPABASE_DB_URL="<new project's session pooler string>"; export BACKUP_PASSPHRASE="..."
bash tools/restore_db.sh sk-backup-YYYYMMDD-HHMM.tgz.gpg
```
It prints the counts in the backup and after the restore; they must match. Everyone keeps their password.
Practise this once on a spare project so it is not the first time on a bad day.

## 6. Problem alerts (E5)
* Every screen (portal, Loom, Warehouse, Cutting) sends errors to the server. Admins see them in
  **Users → Problems**.
* The **Problem alert** workflow checks every hour; if there were errors, or the site did not answer, it opens a
  GitHub issue labelled `alert` (later problems are added to the same issue). Watch the repo (top right →
  Watch → All activity) to get emails, and use the GitHub phone app for notifications. Close the issue when
  handled. Optional: repository **variable** `SITE_URL` = `https://app.yourbrand.in` to also check the site.

## 7. Making a change safely
1. Change `frontend/source/...` or `backend/v2/...` on the `test` branch → Checks must be green.
2. New SQL? Run it on the **test** Supabase project first. The test website rebuilds by itself — try it there.
3. Merge `test` → `main`; run the same SQL on the **live** project; the live website rebuilds by itself.

## Free-plan limits to keep in mind
* **Vercel Hobby is for non-commercial use.** It is fine for building, testing and demos; as soon as a client pays,
  the live website must move to **Vercel Pro** (Vercel's fair-use rules).
* **Supabase Free:** 500 MB database per project, 2 active projects per person, projects can pause after a week
  without activity, **no automatic backups** (our nightly backup covers that).
* **GitHub Free:** private repos get a monthly allowance of Actions minutes and artifact storage — these
  workflows use only a little; check Settings → Billing if many clients are added.

## Going paid (when a buyer signs)
1. Supabase: upgrade the live project's organization to **Pro** — no pausing, daily backups (keep ours too),
   more space. Turn on **leaked-password protection** (Authentication → Passwords).
2. Vercel: upgrade the team that has the live project to **Pro**.
3. Optional: point-in-time recovery add-on in Supabase if clients need restores to the minute.
