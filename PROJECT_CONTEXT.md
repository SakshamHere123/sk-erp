# SK Enterprises ERP — project context

Give this file to Claude at the start of a new chat (attach it, or paste it), together with the latest
project zip. It says what the system is, what was decided, what is done and what is next.

Last updated: 22 Dec 2026 (Parts A–E done; Part F next). Free plans for now (decision 22 Dec).

---

## 1. What this is

A factory ERP for woven-sack / FIBC makers: **Loom Planning** (weaving), **Warehouse** (roll stores) and
**Cutting** (converting), behind one login **portal**. Built by Sharad Kumar with Claude; deployed on
Vercel (https://sk-enterprises-gold.vercel.app) with Supabase as the database. The goal is to sell it to
other companies that do similar work, so it is being brought to industry level.

People: **Sharad Kumar** (developer, owns Vercel / Supabase / GitHub), **Sparsh Shrivastava** (reviewing
and driving the changes with Claude; Administrator user `sparsh` on the live site).

Live data must never be touched by tests. All testing happens on a **separate test Supabase project**.

## 2. How the code is laid out (zip: SK_ENTERPRISES_Complete)

```
PROJECT_CONTEXT.md            ← this file
README.md                     ← original README (Hinglish) — deploy + new-client steps
frontend/
  index.html                  ← the ONE file that is deployed (built, do not edit by hand)
  source/
    portal.html               ← login, dashboard, User Management, Licenses; apps go in @@APP_LOOM@@ etc.
    shared/sk-guard.html      ← shared safety layer (Part A), added to every app by the build
    shared/sk-bridge.js       ← routes every app call to the configured project with the portal's session (B)
    shared/sk-auth.js         ← portal sign-in, session, live-update channel (B, C8)
    shared/sk-apps.js         ← app helpers: skCall, skRollLookup, skOrders, skMasters, skOnChange (C)
    shared/loom-merge.js      ← Loom 3-way merge (C6)
    shared/config.test.json   ← test project URL + publishable key (live build needs config.json)
    apps/loom-planning.html   ← Loom Planning (~10,300 lines)
    apps/warehouse.html       ← Warehouse (~5,500 lines)
    apps/cutting.html         ← Cutting (~13,900 lines)
backend/
  1_own_project/01..04_*.sql  ← SQL for the owner's Supabase (users, apps, presence, roll lookup, licences)
  2_new_client/*.sql          ← SQL for a new client's own Supabase project (old per-client model)
backend/v2/                   ← THE NEW BACKEND (01 core+auth, 02 apps, 03 tables, 04 move old data, 05 audit,
                                 functions/admin-users, functions/ai-scan, tests/)
docs/MOVE_LIVE_DATA.md        ← how to move the live data to a new v2 project
tools/build_index.py          ← python3 tools/build_index.py [--config test] → rebuilds frontend/index.html
tools/move_old_data.sh        ← copies the old project's tables into the new project's legacy schema
tools/backup_db.sh / restore_db.sh ← encrypted backup / restore (used nightly by GitHub Actions)
vercel.json, .github/workflows ← Vercel build + security headers; checks, nightly backup, hourly alert
docs/DEPLOY.md                ← GitHub + Vercel + Supabase setup on free plans, domain, backups, alerts
tools/tests/                  ← all automated tests
```

How it runs today: the portal unpacks each app (base64) into an iframe from a blob URL (same origin).
Each app talks to Supabase through `security definer` RPC functions; tables have RLS on and no direct
access. Login today = username + SHA-256('sk-ent::'+password) sent with every RPC call (to be replaced in
Part B). App data is stored mostly as large JSON blobs: `loom_state` (Loom), `wh_kv` (Warehouse),
`comsyn_state` / `comsyn_records` (Cutting). Apps poll the server every ~1.5 s.

Live Supabase project refs seen in the code: portal `chvbhjaiezeoxqwzewpg`; Cutting default
`ennxqzqtnwsfeazjvspz`; Loom default `inkeprtnqlkoxsesmktg` (Loom/Warehouse can be pointed at another
project from their settings).

## 3. Decisions made

| Date | Decision |
|---|---|
| 22 Dec 2026 | Fix in parts A → H (list below), test each part, hand the finished project to Sharad to deploy. |
| 22 Dec 2026 | **One shared database for all client companies** (multi-tenant): every row carries `company_id`, locked by Row Level Security. Replaces "one Supabase project per client". |
| 22 Dec 2026 | **Login = Company code + User ID + password** (no email needed). Built on Supabase Auth; admins create users and reset passwords. |
| 22 Dec 2026 | Sell as a **hosted service** (clients get a link, never the files); licence enforced on the server. |
| 22 Dec 2026 | Keep the current single-file frontend for now and improve it part by part; a full rewrite is not planned yet. |

## 4. The fix list and status

Full list with details: the Claude Doc "SK Enterprises ERP: review and fix list"
(https://claude.ai/artifact/XU5EDpjqQ8knM7fNqdFdzD).

**A. Bugs — DONE (22 Dec 2026)**
- A1 stored XSS → shared guard (`shared/sk-guard.html`): `<` `>` typed become ‹ ›, `"` becomes ″; every
  `JSON.parse` and `fetch().json()` result is cleaned the same way.
- A2 deleting a planned Loom entry now removes its order and loom job (`eDel` → `eUnplan`).
- A3 Cutting "Add row" crash fixed (`reconcileDraft`); unsaved entry kept on device (`comsyn_entry_draft_v1`).
- A4 Cutting orders with orphaned field ids healed (`ordHeal`: by saved label, then by position; original in
  `valsOrig`); default form ids are now fixed (`of_order_no`…, `d0001`…); orders store `labels`.
- A5 negative numbers blocked in all number boxes (guard) + Loom planning/production checks (`eCheck`).
- A6 Cutting weight check: cut + wastage ≤ roll × 1.02 + 0.5 kg (`massCheck`).
- A7 Loom production entries from the last 24 h can be removed (✕ → `prodUndo`); log kept to 600 entries.
- A8 Cutting used UTC dates (`toISOString().slice(0,10)`) → now local `todayISO()`.
- A9 Cutting dashboard shows "—" instead of 100% efficiency when there is no production.
- A10 Cutting New Order form kept across tabs/reloads (`comsyn_order_form_v1`); missing boxes marked red.
- A11, A12 were not bugs (test artefacts).
- A13 Loom roll numbers reused only if the roll's QR was never printed/saved (`r.qrAt`).
- Friendlier errors: `.fld-bad` marks the exact box in red; it clears when the person types.
- Checks: 25 automated headless-browser checks, all passing (network blocked, no live data touched).

**B. Login and security — DONE (22 Dec 2026)** (design in section 5)
- Test Supabase project: `sk-erp-test` (ref `yssytvxbjyziwoefawsx`, eu-west-1), reached through the Supabase
  connector. Publishable key: `sb_publishable_TXbP-3e7h_U85zo8gAL_WA_wwczFDMq`. Live project is NOT in this account.
- DONE on the test project: `backend/v2/01_core_auth.sql` (companies, profiles, user_rights, RLS, helpers in a
  private schema, session + user-management functions) and `backend/v2/02_apps.sql` (all Loom / Warehouse /
  Cutting / shared functions rewritten: no username/password, company_id everywhere, server-side permissions,
  Loom/Warehouse save-conflict check, FY rules, location only with consent, agent token for live machine data).
- DONE: Edge Function `admin-users` deployed (create user / reset password / delete) — `backend/v2/functions/`.
- Tests: `backend/v2/tests/` — 33 core + 44 app checks pass on local Postgres; 9-check smoke test passed on
  Supabase (rolled back). Supabase security advisor: only the intended API functions remain flagged.
- DONE: owner account linked — company `skent` "SK Enterprises" (kind owner), user `sparsh` (owner), FY 2026-27.
- DONE (frontend, built with `python3 tools/build_index.py --config test`):
  * `shared/config.test.json` (test project URL + publishable key); live needs `shared/config.json`.
  * `shared/vendor/supabase-js-2.121.0.umd.js` bundled (no CDN); `shared/sk-auth.js` (portal only: sign-in,
    session, `SK.call` / `SK.fn`, plain-language errors, change password with current-password check).
  * `shared/sk-bridge.js` (every page): rewrites any *.supabase.co REST/functions call to the configured
    project, drops u/p/p_u/p_p, adds the portal's session token. Apps keep their old code paths.
  * Portal: Company code field, "Keep me signed in", no saved passwords/user lists (old ones wiped on start),
    session resume, guard every 20 s (blocked / stopped / expired → signed out), User Management on
    `sk_users_list` / `sk_user_update` / `sk_user_block` + Edge Function create / reset / delete, password
    rule 8+ chars with letters and numbers, typed confirmation to delete a user, FY never locks anyone out.
  * Loom: user screens and own-database card disabled, server `_tabs` rights honoured, domain lock off
    inside the portal. Warehouse: AI-key and database fields hidden, Print Bridge uses the configured project.
- DONE: B8 Connect/Live admin-only, secrets (DB password, API key, push token) kept on the admin's device
  only (`sk_conn_secret_v1`), agent push secret registered with `loom_conn_set_token` (bcrypt in DB).
- DONE: B9 `skDanger()` in the shared guard — owner/admin + typed DELETE for: Loom reset / clear jobs /
  sample orders / Machine Master reset / clear queue / empty trash / full restore; Warehouse delete all /
  restore file; Cutting full restore / empty trash. Dangerous Loom buttons hidden for non-admins.
- DONE: B11 consent dialog on first sign-in + "My account" menu (name in top bar) to change password or consent.
- DONE: B7 Edge Function `ai-scan` (key = Supabase secret ANTHROPIC_API_KEY, not set yet; model fixed,
  Warehouse access checked); Warehouse scan always uses it.
- DONE: `comsyn_user_list` (read-only); Cutting user/device actions point to the portal.
- Tests (all pass): `tools/tests/test_part_b_e2e.py` 43 end-to-end checks against the test project using QA
  companies `qa-test` (qaowner / qaworker / qaadmin) and `qa-other` (qaother); QA passwords live only in
  Claude's workspace (`qa_creds.json`), not in the project. Part A checks still 25/25.
- Manual settings still to do in Supabase (test and later live): Authentication → Sign In / Providers →
  turn OFF "Allow new users to sign up"; turn ON leaked-password protection (needs Pro); set minimum
  password length 8. Optional: add secret ANTHROPIC_API_KEY for the AI scan.
- The external SK Connect agent program (not in the zip) must send p_company + p_token to loom_conn_push.
**C. Database and data design — DONE (22 Dec 2026)** — `backend/v2/03_tables.sql`, `04_move_old_data.sql`
- Approach: the apps keep saving into their working stores (loom_state / wh_kv / comsyn_*); database
  triggers keep REAL tables in step on every save: `orders` (one Order Master: Loom planning entries,
  Warehouse orders, Cutting orders), `rolls` (one row per roll number: made on loom → in stock → issued → cut),
  `loom_production`, `cutting_entries`. A sync problem never blocks a save (logged to app_errors 'table sync').
  Rewriting the 2 MB of app screens onto direct table writes is not needed for this and was not done.
- C1 tables above. C2 Cutting New Order has "Fill from Order Master" (sk_orders_search). C3 typing a roll
  number fills its details in Warehouse Manual Receive and in Cutting (sk_roll_lookup; Cutting weight = WH net).
  C4 Warehouse loom must be in Loom Planning's machine list (sk_masters); Cutting empty Operator list = company
  people, empty Shift list = A/B/C. C5 one roll series per company: Loom reserves numbers (sk_roll_next),
  Warehouse takes one on save (sk_roll_take), admin can move it up (sk_roll_series_set); series never goes
  below a used number. C6 Loom saves send base_ver; on CONFLICT the device does a 3-way merge
  (`frontend/source/shared/loom-merge.js`: edits on both sides kept, same-new-id clash renumbered, production
  logs on the same loom joined) and sends again. Loom delete right now checked by the server (removing
  ENTRIES/ROLLS needs Delete). C7 sign-out (and sign-in as another company/person, and the first sign-in after
  the move from v1) removes company data from the device; before sign-out each app reports unsent changes,
  gets 8 s to send, then the person is asked. Warehouse AI keys are device-only. C8 portal holds one Realtime
  channel on `change_feed`; apps refresh on a change; polling is only a 20 s safety check while live works;
  a rights/block change re-checks the session at once. C9 already fixed in Part B.
- Cutting entries carry a small `meta` summary (roll no, order, machine, operator, shift); an admin's device
  adds it once to entries saved before Part C.
- Moving live data: NEW Supabase project (do not run v2 SQL on the old project — same table names, different
  layout). Steps in `docs/MOVE_LIVE_DATA.md`; `tools/move_old_data.sh` copies old tables into schema `legacy`
  (read-only on the old project); `select private.sk_move_old_data('skent');` moves them under the company,
  strips secrets, fills the new tables, lists people to re-create (old passwords cannot be moved).
  Rehearsed locally on the brother's original v1 SQL with sample data.
- Tests (all pass): SQL `backend/v2/tests/t03_tables.sql` 41 checks (plus t01 33, t02 44) via
  `tools/tests/run_sql_tests_local.sh`; `tools/tests/test_loom_merge.js` 13; browser
  `tools/tests/test_part_c_e2e.py` 28 against the test project (two devices saving at once, live update,
  roll series, lookups, Order Master, delete right, sign-out cleanup); Part A 25 and Part B 43 still pass.
**D. Audit log — DONE (22 Dec 2026)** — `backend/v2/05_audit.sql`
- D1 `audit_log` written only by database triggers on orders, rolls, cutting_entries, loom_production, profiles,
  user_rights, fin_years, plus settings changes in the app stores (Loom masters LOOMS/MODELS/FTYPES/ECFG/GSMM/LEAD/
  RLCFG/CFG/AUTO, Warehouse settings keys, Cutting settings). Who (auth.uid, or `sk.actor` for the admin-users
  function), when, module, record label, add/edit/delete/restore/password, and old → new values of changed fields
  only. Saves that change nothing important add nothing. Rows cannot be updated, deleted or truncated (trigger);
  only `sk_audit_purge` (owner, rows over 1 year old) can remove, and that is logged. admin-users function calls
  `sk_admin_log` for password resets and deletions (deployed to the test project).
- D2 portal: "Activity" button (owner/admin) → User Management tab "Activity Log": filters from/to/person/area/
  search, details per entry, "Show older", export CSV (Excel). Read via `sk_audit_list` (admins only).
- D3 Warehouse Trash: delete moves the roll to `trash_v1` (synced, 3-way merged) with who/when; "Trash" button on
  Received; Put back (edit right), Delete for good / Empty (admin + typed DELETE); auto-removed after 30 days.
- D4 `loom_versions`: copy of Loom data at most every 10 min (all kept 7 days, then one a day to 90 days);
  tab "Loom History" lists them; Restore (admin + typed DELETE) saves the current data first ("before restore"),
  so a restore can be undone; open Loom pages update through live updates.
- Fixed on the way: Warehouse sync race (from the original code) — a change made while an earlier save was being
  sent was marked as sent and never reached the server; a save asked for during a send was skipped. Now it stays
  waiting and is sent next (with 5 s back-off after errors).
- Tests: `backend/v2/tests/t04_audit.sql` 31 checks; `tools/tests/test_part_d_e2e.py` 23 checks on the test
  project; A 25, B 43, C 28, SQL 33/44/41, merge 13 all still pass.
**E. Deployment — DONE on free plans (22 Dec 2026)** — guide `docs/DEPLOY.md`
- Decision: GitHub Free + Vercel Hobby + Supabase Free until a buyer pays; then Supabase Pro + Vercel Pro
  (Hobby is non-commercial). Supabase Free = 2 active projects per person: test stays in Sparsh's account,
  Sharad owns live. Project hand-over = invite to target org + Project Settings → General → Transfer project.
- E2/E3: `vercel.json` (build `python3 tools/build_index.py --config env`, output `frontend/dist` only, security
  headers incl. CSP allowing supabase.co, cdnjs, Google Fonts, ipapi.co, ipwho.is, bigdatacloud, nominatim).
  Two Vercel projects from one repo: env SK_ENV (test/live), SK_SUPABASE_URL, SK_SUPABASE_KEY; production branch
  `test` / `main`. Test builds show a red TEST SITE ribbon. Build refuses secret keys (incl. old JWT service_role).
  `frontend/index.html` is no longer kept (built by Vercel); local tests build with --config test.
- E4: `.gitignore`; `.github/workflows/checks.yml` on every push (syntax, merge rules, SQL tests on Postgres 17,
  build, secret-key scan). Validated with actionlint.
- E5: sk-guard sends portal + Warehouse errors to `sk_err_add` (Loom/Cutting already did); portal Users →
  "Problems" tab (sk_err_list / sk_err_clear); `.github/workflows/alert.yml` hourly → GitHub issue "alert".
- E6: `tools/backup_db.sh` (data of public+private schemas + auth.users/identities, gpg AES256 with
  BACKUP_PASSPHRASE) and `tools/restore_db.sh` (only into a fresh v2 project, triggers off while loading, prints
  counts); `.github/workflows/backup.yml` nightly 02:07 IST, artifact kept 30 days. Rehearsed locally: counts match,
  wrong passphrase refused, restore over data refused, restored DB keeps working.
- Tests: `tools/tests/test_part_e.py` 11 checks (site under the real headers: nothing blocked, sign-in, live
  updates, all apps, error reporting) with `tools/tests/serve_with_headers.py`; all earlier tests pass.
  CI runners: `tools/tests/check_syntax.py`, `tools/tests/run_sql_tests_local.sh` (PG* env vars).
**F. Selling — DONE (22 Dec 2026)** — `backend/v2/06_platform.sql`, `frontend/source/shared/sk-portal-extra.js`,
  `docs/paperwork/`
- Decisions: each buyer sees its OWN name and logo; the product name ("Powered by …") defaults to "SK Enterprises"
  and is set under Clients → Your seller details. Seller = Sharad Kumar, not GST-registered (bills say so; the
  printout is titled BILL until a GSTIN is entered, then INVOICE). Monthly plan per company; prices left blank.
- Platform admin = owner of the company with `kind = 'owner'` (set once by SQL, see DEPLOY). Top-bar **Clients**:
  list (users, last use, data size, days left, last bill and paid/unpaid), new/edit licence (code, modules, users,
  valid till, stop/active, monthly fee, contact), **Add first owner** (admin-users action `create_owner`),
  **New invoice** (numbered SK/2026-27/0001, extends the licence, printable/PDF), Invoices + paid tick,
  seller details, **Reset demo data** for `kind = 'demo'` companies (sample DEMO WEAVERS data, DEMO ribbon).
- Every company: Users → **Company** tab (name, logo → resized to PNG ≤256 px, colour, units, address, phone,
  GSTIN; storage used; **Download all our data** JSON + CSVs). Header, footer, sign-in page (remembered per device)
  and the apps (`skBrandName()`, `skBrandUnit()`) use it. First-time **setup wizard** for a new client's admin.
- Paperwork templates (not legal advice): service agreement, terms of use, privacy & data (DPDP Act model:
  client = Data Fiduciary, Sharad = Data Processor; most duties from 13 May 2027), monthly plan, data export &
  exit, billing & GST (₹20 lakh services threshold), onboarding checklist.
- Tests: `backend/v2/tests/t05_platform.sql` 30 checks; `tools/tests/test_part_fgh.py` 41 checks on the test project
  (06 applied 22 Dec 2026, admin-users v3 with create_owner; qa-test marked kind='owner'; demo company qa-demo
  with owner qademoowner). A 25, B 43, C 28, D 23, E 11, merge 13, SQL t01–t05 all pass.
- Note: the request filter (sk-bridge) drops any RPC argument named `p`, so RPC parameters must never be named `p`
  (company_save / seller_save use `p_data`).
**G. Ease of use — DONE** — G1 Operator/Supervisor/Manager quick choices; G2 Company tab; G4 roll issue by typed
  number and live camera; G5 bigger tap targets, 16 px inputs, rare Loom fields under "More details"; G6 phone
  tables (key columns + tap for details); G8 Webbing/Printing/remarks optional in Cutting; G9 one font; sync
  controls only behind the danger confirmation.
**H. Language — DONE** — all screens in clean English (Hinglish and typos rewritten); `shared/sk-i18n.js`:
  display fixes for old stored spellings (Tubulor, GsM, Bage Type, ACHIVED) and an **English / हिंदी** switch
  (sign-in page link, My account → Language) for menus, buttons, daily screens and common messages; per device,
  portal and apps switch together; typed values, options without a value, codes and printouts are never changed.
  H4 `backend/v2/find_test_data.sql` lists junk entries (read-only); delete them from the app screens.

## 5. Part B plan (login and security)

1. New tables: `companies`, `profiles` (user ↔ company, login id, name, role, blocked),
   `user_rights` (per module: tabs, can_edit, can_delete). Roles: `owner`, `admin`, `user`.
2. Supabase Auth with User ID + password: the login email is generated as
   `<userid>.<companycode>@users.skerp.app` (never shown, no emails sent; email confirmation off).
3. Edge Function `admin-users` (create user, reset password, block, delete) using the service role on
   the server only; checks the caller is an admin of the same company and the plan's user limit.
4. Every existing RPC switches from (username, hash) to the signed-in session (`auth.uid()`), gets
   `company_id`, and checks the user's module rights on the server (B3).
5. Portal + apps share one Supabase session (same origin); no password or hash stored on devices (B2).
6. New users start with no rights (B4); only the owner can block/delete admins (B5); database
   switching removed from screens (B6); AI scan through an Edge Function with a server secret (B7);
   MySQL/connect settings admin-only (B8); Danger zone with typed confirmation (B9); no default
   admin/admin123 (B10); location tracking off by default with consent (B11).

## 6. Working rules for Claude

- Never run tests against the live Supabase project; block all non-test network in automated checks.
- Edit `frontend/source/...`, then run `python3 tools/build_index.py`; never hand-edit `frontend/index.html`.
- Keep a git history inside the working copy; deliver the whole project as a zip.
- Never ask for or store the Supabase service_role key or database password in chat or files.
- Update this file and the Claude Doc after each part.
