# Privacy and data

*Template — not legal advice. Review it with a lawyer before May 2027, when most duties under India's Digital Personal Data Protection Act, 2023 and Rules, 2025 begin to apply.*

## Who is responsible

* **[Client company]** decides why and how its staff's personal data is used. Under the DPDP Act it is the **Data Fiduciary**.
* **Sharad Kumar**, who provides **[product name]**, handles that data only on the client's behalf and on its instructions. He is the **Data Processor**.

## What personal data the software holds

| Data | Why | How long |
|---|---|---|
| Name, User ID, role and rights of each user | To let people sign in and to control what they can do | While the account exists; removed when the client deletes the user or ends the service |
| Activity log (who added, changed or deleted which record, and when) | So the company can check its records and correct mistakes | As long as the service runs; entries older than [__] year(s) removed on the client's request |
| Sign-in time, device type, browser | Security and support | With the account; removed with it |
| Approximate place at sign-in | Only if the person agrees on screen; helps the company spot sign-ins from unexpected places | 30 days (deleted automatically); the person can turn it off at any time under *their name → My account* |
| Error reports from screens | To find and fix faults | 60 days (deleted automatically) |
| Business records (orders, rolls, production, cutting) — mostly not personal data, except operator names | To run the business | As long as the client keeps using the service |

No payment-card data, ID numbers or health data are collected.

## How it is protected

* Every connection is encrypted (HTTPS).
* Each company's data is kept separate by the database itself (row-level security); every request is checked on the server.
* Passwords are never stored in readable form and are never seen by the Provider.
* Daily backups are encrypted before they are stored.
* Only the Provider has administrative access to the servers, protected by two-step sign-in.

## Where it is stored

The database is hosted by Supabase in the **[region, e.g. Mumbai (ap-south-1)]** region, and the website by Vercel. These companies act as sub-processors and are bound by their own data-protection terms.

## Breaches

If the Provider learns that client data may have been seen or changed by someone who should not have access, he will tell the client **without delay and within 24 hours**, with what is known, so that the client can meet its own reporting duties.

## People's rights

A person who wants to see, correct or delete their data asks their **company's admin**. The Provider helps the client answer such requests within **7 days**.

## When the service ends

See *Data export and exit*: the client can download everything; the data is deleted 60 days after the end, and from backups within a further [30] days.

## Contact

Sharad Kumar · [phone] · [email]
