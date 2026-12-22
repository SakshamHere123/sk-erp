# Moving the live data to the new version (v2)

The new version uses one shared database for every client company. Its tables have the same names as the old
ones but a different layout, so **do not run the new SQL on the old live project**. Make a new project, copy
the old data into it, check it, and only then point the website at it. The old site keeps working the whole time.

Time needed: about 1 hour. Pick a quiet time (no one making entries) for steps 5–8.

## 1. Make the new project
1. Supabase → New project (Pro plan, region closest to the factory, e.g. Mumbai `ap-south-1`).
2. SQL editor → run these files from `backend/v2/` in order:
   `01_core_auth.sql`, `02_apps.sql`, `03_tables.sql`, `04_move_old_data.sql`, `05_audit.sql`, `06_platform.sql`.
3. Edge Functions: deploy `backend/v2/functions/admin-users` and `backend/v2/functions/ai-scan`
   (`supabase functions deploy admin-users` / `ai-scan`).
4. Authentication → Sign In / Providers: turn **off** "Allow new users to sign up"; set minimum password length 8;
   turn **on** leaked-password protection.

## 2. Create the company and its owner
1. Authentication → Users → Add user: email `<your user id>.skent@users.skerp.app`, a strong password,
   "Auto confirm" on.
2. SQL editor (replace the email):
   ```sql
   insert into companies(code, name, kind, users_limit) values ('skent', 'SK Enterprises', 'owner', 1000);
   insert into profiles(id, company_id, login_id, name, role)
   select u.id, c.id, split_part(u.email, '.', 1), 'Your Name', 'owner'
     from auth.users u, companies c where u.email = 'sparsh.skent@users.skerp.app' and c.code = 'skent';
   ```

## 3. Website for the new project
Set up the GitHub repo and the Vercel **test** and **live** websites as in `docs/DEPLOY.md` (steps 1 and 3),
with the **new** project's URL and publishable key in the live website's Environment Variables.
Until step 8, keep the live domain on the old site and open the new one by its `*.vercel.app` address.

## 4. Tell everyone
Ask all users to open the old site once while online so nothing is left unsent, then stop making entries
until you say it is done.

## 5. Copy the old data (read-only on the old project)
Needs `psql` (PostgreSQL client). The connection strings are in each project → Connect → Session pooler.
```bash
export OLD_DB="postgresql://postgres.<old-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres"
export NEW_DB="postgresql://postgres.<new-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres"
bash tools/move_old_data.sh
```
It prints how many rows it copied into the new project's `legacy` schema. Keep these strings private.

## 6. Put the data under the company
New project → SQL editor:
```sql
select private.sk_move_old_data('skent');
```
The answer shows what was moved, the counts in the new tables (orders, rolls, production, cutting entries),
the next roll number of the one shared series, `sync_problems` (must be 0), and **people_to_create**.
Running it again refuses if data is already there; `select private.sk_move_old_data('skent', true);` replaces it.

What it also does: removes the Connect screen's database password / API key / token and Warehouse's AI keys
from the shared data (they now live only on the admin's device or as a Supabase secret).

## 7. Re-create the people
Old passwords cannot be moved (they were made by the app, not by a sign-in system). Sign in to the test URL as
the owner → Users → add each person from `people_to_create` with a new password and their modules.
Admins can then change rights; everyone can change their own password under their name → My account.

## 8. Check, then switch
On the test URL: open Loom, Warehouse and Cutting; check a few orders, rolls and cutting entries; generate one
roll number and receive it in Warehouse. When it is right, deploy the same build to the live domain.
Each phone or PC removes the old version's saved data on its first sign-in and downloads everything fresh.

## 9. Afterwards
* SK Connect agent: an admin sets a new secret token in Loom → Connect, and the agent is given the company code
  and that token (the old agent settings do not work with v2).
* Warehouse AI scan: add the `ANTHROPIC_API_KEY` secret in Edge Functions → Secrets.
* After a week without problems: `drop schema legacy cascade;` in the new project, and pause the old project.

## After the move: clear out old test entries (H4)

During the first months, people tried things out with entries such as an order with no party, a party called "Avs", or rolls with no weight. To find them:

1. Open `backend/v2/find_test_data.sql` in the Supabase SQL editor, put your company code in the first line, and run it. It **only lists** suspicious orders, rolls and cutting entries with the reason each was flagged; it changes nothing.
2. Check each line with the person who entered it.
3. Delete the real junk **from the app screens** (Loom Planning → Planning entry, Warehouse → Order Master / Roll Stock, Cutting → Records). The screens keep the working data and the tables in step and the Activity Log records who removed what. Deleting rows with SQL would be undone at the next save.
