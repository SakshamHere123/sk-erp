# Paperwork for selling the ERP

These are **starting templates**, written in plain English for a small, local sale by **Sharad Kumar** (an individual, not GST-registered) to nearby companies. They are **not legal advice**. Before the first real sale, have a local lawyer or CA read them once — it is a small, one-time cost, and they can adjust the wording for your state.

Fill every `[____]` blank. Keep one signed copy for yourself and give one to the client.

| File | What it is | When to use it |
|---|---|---|
| `01_service_agreement.md` | The main contract: what you provide, the monthly fee, what happens on non-payment, who owns the data | Signed once, when a company buys |
| `02_terms_of_use.md` | Short rules for everyone who signs in | Attach to the agreement; also give to the client's admin |
| `03_privacy_and_data.md` | How you handle the client's data (people's names, sign-in records, locations) | Attach to the agreement |
| `04_monthly_plan.md` | What the monthly fee includes, support hours, response times, the price table | Give with the quotation |
| `05_data_export_and_exit.md` | How a client gets all their data and how an account is closed | Attach to the agreement |
| `06_invoice_and_gst.md` | How to raise the monthly bill from the app, and when GST registration becomes necessary | For you |
| `07_onboarding_checklist.md` | The steps to set up a new client in the app | For you, at every new sale |

## Facts these templates rely on (checked December 2026)

* **GST:** a service provider has to register once yearly turnover crosses **₹20 lakh** (₹10 lakh in Manipur, Mizoram, Nagaland and Tripura). Below that, you cannot charge GST; the app then prints a plain **BILL** with "no GST charged". After registering, add your GSTIN under *Clients → Your seller details* and talk to your CA about the tax invoice format (software services are usually 18%).
* **Data protection:** India's Digital Personal Data Protection Act, 2023 and its Rules (notified 13–14 November 2025) come into force in phases. Most duties of businesses — notices, consent, security safeguards, breach reporting, deletion — apply from **13 May 2027**. The client company is the "Data Fiduciary" for its own workers' data; you are its "Data Processor". The privacy template is written to that model now, so nothing needs to change in 2027 except a review.

## Before you sign the first one

* Periods written as `[__]` in *Privacy and data* are your choice. Today the software deletes only error reports (after 60 days), sign-in locations (after 30 days) and old Loom Planning copies (after 90 days) by itself; anything else you promise to delete, you delete by hand (or ask for a clean-up script).
* Fill the Supabase region in *Privacy and data* from the Supabase dashboard (Project Settings → General).
